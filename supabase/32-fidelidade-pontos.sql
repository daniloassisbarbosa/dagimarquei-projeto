-- ============================================================================
-- 32-fidelidade-pontos.sql — DagiMarquei (22/12/2026) — docs/34 (docs/26 §3)
-- FIDELIDADE COM PONTOS — os 5 diferenciais aprovados:
--   D1 pontos por REAL pago (dono define: 1 ponto a cada R$ X)
--   D2 pontua em TUDO que paga: serviço (agenda), produto/avulso (PDV)
--      e mensalidade da assinatura — tudo passa por pagamentos/pdv_vendas
--   D3 selo visível no link do cliente («faltam N selos para seu prêmio»)
--   D4 prêmio 100% do dono: serviço do catálogo + custo em pontos
--   D5 bônus de aniversário: multiplicador no mês do nascimento
--      (exige clientes.data_nascimento — campo opcional criado aqui)
-- Regras: resgate = débito de pontos + pagamento valor 0 forma 'premio'
-- (fora das entradas por valor — RN2 preservada) + histórico (RN3).
-- Pontos NASCEM DE TRIGGER: nenhum RPC de caixa precisou mudar.
-- Régua: revoke do anon/public + grant authenticated (401/42501 = fechado).
-- ============================================================================

-- ============================================================
-- D5) ANIVERSÁRIO do cliente (opcional)
-- ============================================================
alter table public.clientes
  add column if not exists data_nascimento date;

-- forma 'premio' entra no catálogo do caixa (resgate = pagamento R$ 0)
alter table public.pagamentos drop constraint if exists pagamentos_forma_check;
alter table public.pagamentos
  add constraint pagamentos_forma_check
  check (forma in ('dinheiro','pix','cartao','outro','premio'));

-- ============================================================
-- TABELAS
-- ============================================================
create table if not exists public.fidelidade_config (
  barbearia_id             uuid primary key references public.barbearias(id) on delete cascade,
  ativo                    boolean not null default false,
  centavos_por_ponto       integer check (centavos_por_ponto is null or centavos_por_ponto > 0),
  multiplicador_aniversario integer not null default 2 check (multiplicador_aniversario between 1 and 5),
  atualizado_em            timestamptz not null default now()
);

create table if not exists public.fidelidade_premios (
  id            uuid primary key default gen_random_uuid(),
  barbearia_id  uuid not null references public.barbearias(id) on delete cascade,
  servico_id    uuid not null references public.servicos(id) on delete cascade,
  pontos_custo  integer not null check (pontos_custo > 0 and pontos_custo <= 1000000),
  ativo         boolean not null default true,
  criado_em     timestamptz not null default now(),
  unique (barbearia_id, servico_id)
);

create table if not exists public.fidelidade_saldos (
  barbearia_id   uuid not null references public.barbearias(id) on delete cascade,
  cliente_id     uuid not null references public.clientes(id) on delete cascade,
  saldo          integer not null default 0,
  atualizado_em  timestamptz not null default now(),
  primary key (barbearia_id, cliente_id)
);

create table if not exists public.fidelidade_movimentos (
  id            uuid primary key default gen_random_uuid(),
  barbearia_id  uuid not null references public.barbearias(id) on delete cascade,
  cliente_id    uuid not null references public.clientes(id) on delete cascade,
  pontos        integer not null,
  origem        text not null check (origem in
                  ('pagamento','pdv','aniversario','estorno','resgate','ajuste')),
  pagamento_id  uuid,
  pdv_venda_id  uuid,
  premio_id     uuid,
  observacao    text,
  criado_em     timestamptz not null default now()
);

create index if not exists idx_fidmov_casa_cli
  on public.fidelidade_movimentos (barbearia_id, cliente_id, criado_em desc);

-- RLS: tudo SÓ DONO da casa (o site usa RPC security definer, não a tabela)
alter table public.fidelidade_config    enable row level security;
alter table public.fidelidade_premios   enable row level security;
alter table public.fidelidade_saldos    enable row level security;
alter table public.fidelidade_movimentos enable row level security;

drop policy if exists dono_fid_config on public.fidelidade_config;
create policy dono_fid_config on public.fidelidade_config
  for all to authenticated
  using (barbearia_id = public.usuario_barbearia_id())
  with check (barbearia_id = public.usuario_barbearia_id());
drop policy if exists dono_fid_premios on public.fidelidade_premios;
create policy dono_fid_premios on public.fidelidade_premios
  for all to authenticated
  using (barbearia_id = public.usuario_barbearia_id())
  with check (barbearia_id = public.usuario_barbearia_id());
drop policy if exists dono_fid_saldos on public.fidelidade_saldos;
create policy dono_fid_saldos on public.fidelidade_saldos
  for all to authenticated
  using (barbearia_id = public.usuario_barbearia_id())
  with check (barbearia_id = public.usuario_barbearia_id());
drop policy if exists dono_fid_mov on public.fidelidade_movimentos;
create policy dono_fid_mov on public.fidelidade_movimentos
  for all to authenticated
  using (barbearia_id = public.usuario_barbearia_id())
  with check (barbearia_id = public.usuario_barbearia_id());

-- ============================================================
-- NÚCLEO — registrar pontos (upsert de saldo + movimento, RN3)
-- ============================================================
create or replace function public.fidelidade_registrar(
  p_casa        uuid,
  p_cliente     uuid,
  p_pontos      integer,
  p_origem      text,
  p_pagamento   uuid default null,
  p_venda       uuid default null,
  p_premio      uuid default null,
  p_obs         text default null
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
begin
  if p_pontos = 0 or p_cliente is null or p_casa is null then
    return;
  end if;
  insert into public.fidelidade_saldos (barbearia_id, cliente_id, saldo)
  values (p_casa, p_cliente, p_pontos)
  on conflict (barbearia_id, cliente_id)
  do update set saldo = fidelidade_saldos.saldo + p_pontos,
                atualizado_em = now();
  insert into public.fidelidade_movimentos
    (barbearia_id, cliente_id, pontos, origem,
     pagamento_id, pdv_venda_id, premio_id, observacao)
  values
    (p_casa, p_cliente, p_pontos, p_origem,
     p_pagamento, p_venda, p_premio, p_obs);
end $$;

-- ============================================================
-- D2) TRIGGER DE PAGAMENTO — ganho de pontos (agenda + mensalidade)
-- ============================================================
create or replace function public.fidelidade_pg_ganho()
returns trigger
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_cfg   public.fidelidade_config%rowtype;
  v_cli   uuid;
  v_casa  uuid;
  v_pts   integer;
  v_mult  integer;
begin
  if new.valor_centavos is null or new.valor_centavos <= 0 then
    return new;                                  -- prêmio (R$ 0) não pontua
  end if;
  if new.forma = 'premio' then
    return new;                                  -- defesa extra
  end if;
  select * into v_cfg from public.fidelidade_config
   where barbearia_id = new.barbearia_id and ativo = true;
  if not found or v_cfg.centavos_por_ponto is null then
    return new;                                  -- programa desligado
  end if;

  v_cli := new.cliente_id;
  if v_cli is null and new.agendamento_id is not null then
    select cliente_id into v_cli from public.agendamentos
     where id = new.agendamento_id;
  end if;
  if v_cli is null then
    return new;                                  -- venda informal
  end if;

  -- D5: mês do nascimento = mês do pagamento (fuso da casa) → multiplicador
  v_mult := coalesce(v_cfg.multiplicador_aniversario, 1);
  if not exists (
    select 1 from public.clientes c, public.barbearias b
     where c.id = v_cli and b.id = c.barbearia_id
       and c.data_nascimento is not null
       and extract(month from c.data_nascimento) =
           extract(month from (new.recebido_em at time zone b.fuso))
  ) then
    v_mult := 1;
  end if;

  v_pts := floor(new.valor_centavos / v_cfg.centavos_por_ponto) * v_mult;
  perform public.fidelidade_registrar(new.barbearia_id, v_cli, v_pts, 'pagamento',
                                       new.id, null, null,
                                       case when v_mult > 1
                                            then 'Bônus de aniversário ×' || v_mult
                                            else null end);
  return new;
end $$;

drop trigger if exists trg_fid_pg_ganho on public.pagamentos;
create trigger trg_fid_pg_ganho after insert on public.pagamentos
  for each row execute function public.fidelidade_pg_ganho();

-- ============================================================
-- D2) ESTORNO DO PAGAMENTO → devolve EXATAMENTE os pontos que
--     o pagamento ganhou (movimento original — nunca quebra o
--     estorno do caixa, mesmo se a regra mudou no meio do caminho)
-- ============================================================
create or replace function public.fidelidade_pg_estorno()
returns trigger
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_cli   uuid;
  v_pts   integer;
begin
  if old.estornado_em is not null or new.estornado_em is null then
    return new;                                  -- só o momento do estorno
  end if;
  v_cli := new.cliente_id;
  if v_cli is null and new.agendamento_id is not null then
    select cliente_id into v_cli from public.agendamentos
     where id = new.agendamento_id;
  end if;
  if v_cli is null then
    return new;
  end if;

  select coalesce(sum(m.pontos), 0) into v_pts
    from public.fidelidade_movimentos m
   where m.pagamento_id = new.id
     and m.cliente_id = v_cli
     and m.pontos > 0;
  if v_pts <= 0 then
    return new;                                  -- pagamento não ganhou pontos
  end if;

  perform public.fidelidade_registrar(new.barbearia_id, v_cli, -v_pts, 'estorno',
                                       new.id, null, null,
                                       'Estorno do pagamento — pontos devolvidos');
  return new;
end $$;

drop trigger if exists trg_fid_pg_estorno on public.pagamentos;
create trigger trg_fid_pg_estorno after update of estornado_em on public.pagamentos
  for each row execute function public.fidelidade_pg_estorno();

-- ============================================================
-- D2) TRIGGER DO PDV — produto/avulso também pontua (quando tem cliente)
-- ============================================================
create or replace function public.fidelidade_pdv_ganho()
returns trigger
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_cfg  public.fidelidade_config%rowtype;
  v_pts  integer;
  v_mult integer;
begin
  if new.total_centavos is null or new.total_centavos <= 0 then
    return new;
  end if;
  if new.cliente_id is null then
    return new;                                  -- venda informal não pontua
  end if;
  select * into v_cfg from public.fidelidade_config
   where barbearia_id = new.barbearia_id and ativo = true;
  if not found or v_cfg.centavos_por_ponto is null then
    return new;
  end if;

  v_mult := coalesce(v_cfg.multiplicador_aniversario, 1);
  if not exists (
    select 1 from public.clientes c, public.barbearias b
     where c.id = new.cliente_id and b.id = c.barbearia_id
       and c.data_nascimento is not null
       and extract(month from c.data_nascimento) =
           extract(month from (new.criado_em at time zone b.fuso))
  ) then
    v_mult := 1;
  end if;
  v_pts := floor(new.total_centavos / v_cfg.centavos_por_ponto) * v_mult;

  perform public.fidelidade_registrar(new.barbearia_id, new.cliente_id, v_pts, 'pdv',
                                       null, new.id, null,
                                       case when v_mult > 1
                                            then 'Bônus de aniversário ×' || v_mult
                                            else null end);
  return new;
end $$;

drop trigger if exists trg_fid_pdv on public.pdv_vendas;
create trigger trg_fid_pdv after insert on public.pdv_vendas
  for each row execute function public.fidelidade_pdv_ganho();

-- ============================================================
-- CONFIG DO PROGRAMA — SÓ DONO
-- ============================================================
create or replace function public.painel_fidelidade_config_obter()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar uuid;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  return jsonb_build_object('ok', true,
    'ativo', coalesce((select ativo from public.fidelidade_config
                        where barbearia_id = v_bar), false),
    'centavos_por_ponto', (select centavos_por_ponto from public.fidelidade_config
                            where barbearia_id = v_bar),
    'multiplicador_aniversario', coalesce((select multiplicador_aniversario
                            from public.fidelidade_config
                            where barbearia_id = v_bar), 2),
    'premios', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.pontos_custo)
        from (
          select p.id, p.servico_id, s.nome as servico_nome,
                 p.pontos_custo, p.ativo
            from public.fidelidade_premios p
            join public.servicos s on s.id = p.servico_id
           where p.barbearia_id = v_bar
        ) x
    ), '[]'::jsonb));
end $$;

create or replace function public.painel_fidelidade_config_salvar(
  p_ativo             boolean,
  p_centavos_por_ponto integer default null,
  p_mult_aniversario  integer default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_c   integer;
  v_m   integer;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  if p_ativo is null then
    return jsonb_build_object('ok', false, 'erro', 'ativo_invalido');
  end if;
  v_c := p_centavos_por_ponto;
  if v_c is not null and (v_c < 100 or v_c > 1000000) then
    return jsonb_build_object('ok', false, 'erro', 'regra_invalida');
  end if;
  v_m := coalesce(p_mult_aniversario, 2);
  if v_m < 1 or v_m > 5 then
    return jsonb_build_object('ok', false, 'erro', 'mult_invalido');
  end if;
  if p_ativo and v_c is null then
    return jsonb_build_object('ok', false, 'erro', 'regra_obrigatoria');
  end if;

  insert into public.fidelidade_config
    (barbearia_id, ativo, centavos_por_ponto, multiplicador_aniversario, atualizado_em)
  values (v_bar, p_ativo, v_c, v_m, now())
  on conflict (barbearia_id) do update
    set ativo = excluded.ativo,
        centavos_por_ponto = excluded.centavos_por_ponto,
        multiplicador_aniversario = excluded.multiplicador_aniversario,
        atualizado_em = now();

  return jsonb_build_object('ok', true, 'ativo', p_ativo,
    'centavos_por_ponto', v_c, 'multiplicador_aniversario', v_m);
end $$;

-- ============================================================
-- D4) PRÊMIOS — SÓ DONO
-- ============================================================
create or replace function public.painel_fidelidade_premio_salvar(
  p_id           uuid default null,
  p_servico_id   uuid default null,
  p_pontos_custo integer default null,
  p_ativo        boolean default true
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_sid uuid;
  v_pts integer;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select id into v_sid from public.servicos
   where id = p_servico_id and barbearia_id = v_bar;
  if v_sid is null then
    return jsonb_build_object('ok', false, 'erro', 'servico_invalido');
  end if;
  v_pts := p_pontos_custo;
  if v_pts is null or v_pts < 1 or v_pts > 1000000 then
    return jsonb_build_object('ok', false, 'erro', 'pontos_invalidos');
  end if;

  if p_id is not null then
    update public.fidelidade_premios
       set servico_id = v_sid, pontos_custo = v_pts, ativo = coalesce(p_ativo, true)
     where id = p_id and barbearia_id = v_bar;
    if not found then
      return jsonb_build_object('ok', false, 'erro', 'premio_nao_encontrado');
    end if;
    return jsonb_build_object('ok', true, 'id', p_id);
  end if;

  insert into public.fidelidade_premios
    (barbearia_id, servico_id, pontos_custo, ativo)
  values (v_bar, v_sid, v_pts, coalesce(p_ativo, true))
  on conflict (barbearia_id, servico_id) do update
    set pontos_custo = excluded.pontos_custo,
        ativo = excluded.ativo;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.painel_fidelidade_premio_excluir(p_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  delete from public.fidelidade_premios
   where id = p_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'premio_nao_encontrado');
  end if;
  return jsonb_build_object('ok', true);
end $$;

-- ============================================================
-- CARTÃO DO CLIENTE (ficha) — SÓ DONO
-- ============================================================
create or replace function public.painel_fidelidade_cliente(p_cliente_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_cfg public.fidelidade_config%rowtype;
  v_saldo integer := 0;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  if not exists (select 1 from public.clientes c
                  where c.id = p_cliente_id and c.barbearia_id = v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'cliente_nao_encontrado');
  end if;

  select * into v_cfg from public.fidelidade_config
   where barbearia_id = v_bar and ativo = true;
  if not found then
    return jsonb_build_object('ok', true, 'ativo', false);
  end if;

  select saldo into v_saldo from public.fidelidade_saldos
   where barbearia_id = v_bar and cliente_id = p_cliente_id;

  return jsonb_build_object('ok', true, 'ativo', true,
    'centavos_por_ponto', v_cfg.centavos_por_ponto,
    'saldo', coalesce(v_saldo, 0),
    'premios', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.pontos_custo)
        from (
          select p.id, s.nome as servico_nome, p.pontos_custo,
                 (coalesce(v_saldo, 0) >= p.pontos_custo) as pode_resgatar
            from public.fidelidade_premios p
            join public.servicos s on s.id = p.servico_id
           where p.barbearia_id = v_bar and p.ativo = true
        ) x
    ), '[]'::jsonb),
    'movimentos', coalesce((
      select jsonb_agg(to_jsonb(m) order by m.criado_em desc)
        from (
          select pontos, origem, observacao, criado_em
            from public.fidelidade_movimentos
           where barbearia_id = v_bar and cliente_id = p_cliente_id
           order by criado_em desc
           limit 12
        ) m
    ), '[]'::jsonb));
end $$;

-- ============================================================
-- RESGATE — débito + pagamento R$ 0 forma 'premio' (RN2) + histórico
-- ============================================================
create or replace function public.painel_fidelidade_resgatar(
  p_cliente_id     uuid,
  p_premio_id      uuid,
  p_agendamento_id uuid default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_autor uuid;
  v_papel text;
  v_cfg  public.fidelidade_config%rowtype;
  v_saldo integer := 0;
  v_prem record;
  v_pg   uuid;
  v_ag   record;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  v_autor := auth.uid();
  v_papel := 'dono';

  select * into v_cfg from public.fidelidade_config
   where barbearia_id = v_bar and ativo = true;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'programa_inativo');
  end if;

  select p.id, p.pontos_custo, s.nome as servico_nome
    into v_prem
    from public.fidelidade_premios p
    join public.servicos s on s.id = p.servico_id
   where p.id = p_premio_id and p.barbearia_id = v_bar and p.ativo = true;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'premio_invalido');
  end if;

  select saldo into v_saldo from public.fidelidade_saldos
   where barbearia_id = v_bar and cliente_id = p_cliente_id;
  v_saldo := coalesce(v_saldo, 0);
  if v_saldo < v_prem.pontos_custo then
    return jsonb_build_object('ok', false, 'erro', 'saldo_insuficiente',
      'saldo', v_saldo, 'custo', v_prem.pontos_custo);
  end if;

  if p_agendamento_id is not null then
    select * into v_ag from public.agendamentos
     where id = p_agendamento_id and barbearia_id = v_bar
       and cliente_id = p_cliente_id;
    if not found then
      return jsonb_build_object('ok', false, 'erro', 'agendamento_invalido');
    end if;
    if exists (select 1 from public.pagamentos pg
                where pg.agendamento_id = p_agendamento_id
                  and pg.estornado_em is null) then
      return jsonb_build_object('ok', false, 'erro', 'agendamento_ja_pago');
    end if;
    insert into public.pagamentos
      (barbearia_id, agendamento_id, cliente_id, valor_centavos, forma,
       registrado_por, observacao)
    values
      (v_bar, p_agendamento_id, p_cliente_id, 0, 'premio', 'dono',
       'Prêmio de fidelidade — ' || v_prem.servico_nome)
    returning id into v_pg;
    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
    values
      (v_bar, p_agendamento_id, 'pagamento',
       jsonb_build_object('valor_centavos', 0, 'forma', 'premio',
         'obs', 'Prêmio de fidelidade — ' || v_prem.servico_nome,
         'pontos_debitados', v_prem.pontos_custo),
       'dono', v_autor);
  end if;

  perform public.fidelidade_registrar(v_bar, p_cliente_id, -v_prem.pontos_custo,
                                       'resgate', null, null, v_prem.id,
                                       'Resgate: ' || v_prem.servico_nome);

  return jsonb_build_object('ok', true,
    'servico', v_prem.servico_nome,
    'pontos_debitados', v_prem.pontos_custo,
    'saldo', v_saldo - v_prem.pontos_custo,
    'pagamento_id', v_pg);
end $$;

-- ============================================================
-- ANIVERSARIANTES do dia / do mês — SÓ DONO
-- ============================================================
create or replace function public.painel_aniversariantes()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_fuso text;
  v_dia  integer;
  v_mes  integer;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_dia := extract(day   from (now() at time zone coalesce(v_fuso, 'America/Sao_Paulo')))::int;
  v_mes := extract(month from (now() at time zone coalesce(v_fuso, 'America/Sao_Paulo')))::int;

  return jsonb_build_object('ok', true,
    'hoje', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.nome)
        from (
          select nome, telefone from public.clientes
           where barbearia_id = v_bar and data_nascimento is not null
             and extract(month from data_nascimento) = v_mes
             and extract(day   from data_nascimento) = v_dia
        ) x
    ), '[]'::jsonb),
    'mes', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.dia, x.nome)
        from (
          select nome, telefone,
                 extract(day from data_nascimento)::int as dia
            from public.clientes
           where barbearia_id = v_bar and data_nascimento is not null
             and extract(month from data_nascimento) = v_mes
        ) x
    ), '[]'::jsonb));
end $$;

-- ============================================================
-- D3) SELO NO LINK DO CLIENTE — anon (comprovante do agendamento)
-- ============================================================
create or replace function public.cliente_fidelidade_selo(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_hash text;
  v_ag   record;
  v_cfg  public.fidelidade_config%rowtype;
  v_saldo integer := 0;
  v_prem record;
begin
  v_hash := encode(extensions.digest(coalesce(p_token, ''), 'sha256'), 'hex');
  select l.barbearia_id, a.cliente_id
    into v_ag
    from public.links_acesso l
    join public.agendamentos a on a.id = l.agendamento_id
   where l.token_hash = v_hash
     and l.revogado_em is null
     and (l.expira_em is null or l.expira_em > now());
  if not found or v_ag.cliente_id is null then
    return jsonb_build_object('ok', false, 'erro', 'link_invalido');
  end if;

  select * into v_cfg from public.fidelidade_config
   where barbearia_id = v_ag.barbearia_id and ativo = true;
  if not found then
    return jsonb_build_object('ok', true, 'ativo', false);
  end if;

  select saldo into v_saldo from public.fidelidade_saldos
   where barbearia_id = v_ag.barbearia_id and cliente_id = v_ag.cliente_id;
  v_saldo := coalesce(v_saldo, 0);

  select p.pontos_custo, s.nome as servico_nome into v_prem
    from public.fidelidade_premios p
    join public.servicos s on s.id = p.servico_id
   where p.barbearia_id = v_ag.barbearia_id and p.ativo = true
   order by p.pontos_custo
   limit 1;

  return jsonb_build_object('ok', true, 'ativo', true,
    'saldo', v_saldo,
    'centavos_por_ponto', v_cfg.centavos_por_ponto,
    'premio_nome', v_prem.servico_nome,
    'premio_pontos', v_prem.pontos_custo,
    'faltam', case when v_prem.pontos_custo is null then null
                   else greatest(v_prem.pontos_custo - v_saldo, 0) end);
end $$;

-- ============================================================
-- CLIENTES DA CASA ganha data_nascimento (mesma assinatura, 0 args)
-- ============================================================
create or replace function public.painel_clientes_da_casa()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar uuid;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  return jsonb_build_object('ok', true, 'clientes',
    coalesce((
      select jsonb_agg(to_jsonb(x) order by x.criado_em desc)
        from (
          select c.id, c.nome, c.telefone, c.observacao, c.criado_em,
                 c.data_nascimento,
                 case when a.id is not null then 'assinante' else 'avulso' end as classificacao,
                 a.id as assinatura_id, a.plano_nome, a.dia_renovacao,
                 a.mensalidade_centavos,
                 (select max(c2.janela_fim) from public.assinatura_creditos c2
                   where c2.assinatura_id = a.id) as janela_fim
          from public.clientes c
          left join public.assinaturas_clientes a
                 on a.cliente_id = c.id and a.status = 'ativa'
                and a.barbearia_id = c.barbearia_id
         where c.barbearia_id = v_bar
        ) x
    ), '[]'::jsonb));
end $$;

-- ============================================================
-- RÉGUAS DE ACESSO (padrão do projeto)
-- ============================================================
revoke all on function public.painel_fidelidade_config_obter()
  from public, anon, authenticated;
revoke all on function public.painel_fidelidade_config_salvar(boolean,integer,integer)
  from public, anon, authenticated;
revoke all on function public.painel_fidelidade_premio_salvar(uuid,uuid,integer,boolean)
  from public, anon, authenticated;
revoke all on function public.painel_fidelidade_premio_excluir(uuid)
  from public, anon, authenticated;
revoke all on function public.painel_fidelidade_cliente(uuid)
  from public, anon, authenticated;
revoke all on function public.painel_fidelidade_resgatar(uuid,uuid,uuid)
  from public, anon, authenticated;
revoke all on function public.painel_aniversariantes()
  from public, anon, authenticated;
revoke all on function public.cliente_fidelidade_selo(text)
  from public, anon, authenticated;

grant execute on function public.painel_fidelidade_config_obter()    to authenticated;
grant execute on function public.painel_fidelidade_config_salvar(boolean,integer,integer) to authenticated;
grant execute on function public.painel_fidelidade_premio_salvar(uuid,uuid,integer,boolean) to authenticated;
grant execute on function public.painel_fidelidade_premio_excluir(uuid) to authenticated;
grant execute on function public.painel_fidelidade_cliente(uuid)     to authenticated;
grant execute on function public.painel_fidelidade_resgatar(uuid,uuid,uuid) to authenticated;
grant execute on function public.painel_aniversariantes()            to authenticated;
grant execute on function public.cliente_fidelidade_selo(text)       to anon, authenticated;

-- ============================================================================
-- FIM — 32-fidelidade-pontos.sql
-- ============================================================================
