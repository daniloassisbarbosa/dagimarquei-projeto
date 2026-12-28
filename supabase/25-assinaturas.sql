-- ============================================================
-- DAGIMARQUEI — 25-assinaturas.sql
-- MÓDULO 3 — Assinaturas e planos recorrentes (Planejamento cap. 6)
-- Decisões do dono (11/12/2026, cap. 13.3 — Tabela 7):
--   • mensalidade cobrada MANUALMENTE no caixa na v1 (sem PSP);
--   • crédito NÃO acumula: a janela é recalculada a cada renovação;
--   • UMA assinatura ativa por cliente (garantia de índice parcial);
--   • uso acima da cotação paga PREÇO NORMAL;
--   • assinatura sempre atrelada ao cadastro do cliente (nunca solta)
--     e o cadastro ganha a classificação assinante/avulso.
-- Regras do modelo de dados: dinheiro em centavos, barbearia_id em
-- todas as tabelas + RLS, servidor como autoridade, trilha imutável.
--
-- O que entra:
--   1) pagamentos relaxado: agendamento_id passa a aceitar NULL
--      (mensalidade não tem atendimento) + valor >= 0 (item do plano
--      entra ZERO no caixa) + cliente_id opcional (rótulo do caixa);
--   2) 5 tabelas: planos_assinatura, plano_itens, assinaturas_clientes
--      (com SNAPSHOT do plano — assinatura vendida não muda com o
--      plano), assinatura_creditos (janela) e assinatura_usos (quem
--      consumiu — para DEVOLVER o crédito no cancelamento);
--   3) RPCs do painel: planos (listar/salvar — criar, editar,
--      duplicar, desativar), assinaturas (listar/criar/cancelar/
--      cobrar/sino) e clientes da casa com classificação;
--   4) integrações transacionais: consumir crédito ao MARCAR o
--      agendamento, pagamento ZERO automático no item coberto,
--      devolver crédito ao cancelar (se não foi atendido),
--      re-consumir ao restaurar e o caixa do dia mostrando
--      mensalidades e itens do plano sem quebrar nada.
-- ============================================================

begin;

-- ------------------------------------------------------------
-- 1) CAIXA RELAXADO (mensalidade + item do plano a zero)
-- ------------------------------------------------------------
-- mensalidade não tem atendimento: agendamento_id passa a ser nulo
alter table public.pagamentos
  alter column agendamento_id drop not null;

-- item coberto pelo plano entra com valor ZERO (a receita do plano
-- já entrou quando a mensalidade foi paga — cap. 6.2)
alter table public.pagamentos drop constraint if exists pagamentos_valor_centavos_check;
alter table public.pagamentos drop constraint if exists pagamentos_valor_check;
alter table public.pagamentos
  add constraint pagamentos_valor_check check (valor_centavos >= 0);

-- rótulo do cliente no caixa (mensalidade e futuras receitas sem agenda)
alter table public.pagamentos
  add column if not exists cliente_id uuid references public.clientes(id);

-- ------------------------------------------------------------
-- 2) TABELAS NOVAS
-- ------------------------------------------------------------
create table if not exists public.planos_assinatura (
  id                   uuid primary key default gen_random_uuid(),
  barbearia_id         uuid not null references public.barbearias(id) on delete cascade,
  nome                 text not null check (btrim(nome) <> ''),
  mensalidade_centavos integer not null check (mensalidade_centavos >= 0),
  ativo                boolean not null default true,
  ordem_exibicao       integer not null default 0,
  criado_em            timestamptz not null default now(),
  atualizado_em        timestamptz not null default now()
);

create table if not exists public.plano_itens (
  id           uuid primary key default gen_random_uuid(),
  barbearia_id uuid not null references public.barbearias(id) on delete cascade,
  plano_id     uuid not null references public.planos_assinatura(id) on delete cascade,
  servico_id   uuid not null references public.servicos(id),
  qtd          integer not null check (qtd > 0 and qtd <= 99),
  periodo      text not null check (periodo in ('semana','mes')),
  unique (plano_id, servico_id)
);

create table if not exists public.assinaturas_clientes (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  cliente_id      uuid not null references public.clientes(id) on delete cascade,
  plano_id        uuid references public.planos_assinatura(id),   -- null se o plano for apagado
  plano_nome      text not null,                                  -- rótulo estável (histórico)
  plano_snapshot  jsonb not null default '{}'::jsonb,             -- regras com que nasceu (cap. 6.1)
  dia_renovacao   integer not null check (dia_renovacao between 1 and 28),
  mensalidade_centavos integer not null check (mensalidade_centavos >= 0),
  status          text not null default 'ativa' check (status in ('ativa','cancelada')),
  iniciada_em     date not null,
  cancelada_em    timestamptz,
  cancelada_motivo text,
  criado_em       timestamptz not null default now(),
  atualizado_em   timestamptz not null default now()
);

-- DECISÃO 3: UMA assinatura ATIVA por cliente (o banco garante)
create unique index if not exists uma_assinatura_ativa_por_cliente
  on public.assinaturas_clientes (barbearia_id, cliente_id)
  where status = 'ativa';

create table if not exists public.assinatura_creditos (
  id             uuid primary key default gen_random_uuid(),
  barbearia_id   uuid not null references public.barbearias(id) on delete cascade,
  assinatura_id  uuid not null references public.assinaturas_clientes(id) on delete cascade,
  servico_id     uuid references public.servicos(id),
  servico_nome   text not null,
  total_periodo  integer not null check (total_periodo > 0),
  usados         integer not null default 0 check (usados >= 0),
  janela_inicio  date not null,
  janela_fim     date not null,
  criado_em      timestamptz not null default now(),
  check (janela_fim >= janela_inicio)
);

create table if not exists public.assinatura_usos (
  id             uuid primary key default gen_random_uuid(),
  barbearia_id   uuid not null references public.barbearias(id) on delete cascade,
  assinatura_id  uuid not null references public.assinaturas_clientes(id) on delete cascade,
  credito_id     uuid not null references public.assinatura_creditos(id) on delete cascade,
  agendamento_id uuid not null references public.agendamentos(id) on delete cascade,
  devolvido_em   timestamptz,        -- preenchido quando o agendamento é cancelado (crédito volta)
  criado_em      timestamptz not null default now(),
  unique (agendamento_id)
);

create index if not exists idx_planos_casa        on public.planos_assinatura (barbearia_id, ativo, ordem_exibicao);
create index if not exists idx_plano_itens_plano  on public.plano_itens (plano_id);
create index if not exists idx_assin_cli          on public.assinaturas_clientes (barbearia_id, status, cliente_id);
create index if not exists idx_assin_cred_janela  on public.assinatura_creditos (assinatura_id, janela_inicio, janela_fim);
create index if not exists idx_assin_usos_ag      on public.assinatura_usos (agendamento_id);

drop trigger if exists trg_planos_atualizado on public.planos_assinatura;
create trigger trg_planos_atualizado before update on public.planos_assinatura
  for each row execute function public.set_atualizado_em();
drop trigger if exists trg_assin_atualizado on public.assinaturas_clientes;
create trigger trg_assin_atualizado before update on public.assinaturas_clientes
  for each row execute function public.set_atualizado_em();

-- RLS: mesmo padrão das demais tabelas da casa
alter table public.planos_assinatura      enable row level security;
alter table public.plano_itens            enable row level security;
alter table public.assinaturas_clientes   enable row level security;
alter table public.assinatura_creditos    enable row level security;
alter table public.assinatura_usos        enable row level security;

do $$
declare t text;
begin
  foreach t in array array[
    'planos_assinatura','plano_itens','assinaturas_clientes',
    'assinatura_creditos','assinatura_usos'
  ] loop
    execute format($f$
      create policy dono_total_%s on public.%I
        for all to authenticated
        using (barbearia_id = public.usuario_barbearia_id())
        with check (barbearia_id = public.usuario_barbearia_id())
    $f$, t, t);
  end loop;
end $$;

-- TRAVA DO CONTRATO: casa suspensa não grava nada (mesma régua do 09)
create trigger trg_contrato_planos      before insert or update or delete on public.planos_assinatura
  for each row execute function public.trava_contrato();
create trigger trg_contrato_plano_itens before insert or update or delete on public.plano_itens
  for each row execute function public.trava_contrato();
create trigger trg_contrato_assinaturas before insert or update or delete on public.assinaturas_clientes
  for each row execute function public.trava_contrato();
create trigger trg_contrato_creditos    before insert or update or delete on public.assinatura_creditos
  for each row execute function public.trava_contrato();
create trigger trg_contrato_usos        before insert or update or delete on public.assinatura_usos
  for each row execute function public.trava_contrato();

-- ------------------------------------------------------------
-- 3) HELPER — próxima renovação alinhada ao dia (1–28: nunca estoura
--    mês curto). Se p_de já passou do dia no mês atual, cai no mês
--    seguinte; senão usa o mês corrente.
-- ------------------------------------------------------------
create or replace function public.assinatura_proxima_renovacao(
  p_de  date,
  p_dia integer
)
returns date
language sql
immutable
as $$
  select case
    when p_de < (date_trunc('month', p_de)::date + (p_dia - 1))
      then (date_trunc('month', p_de)::date + (p_dia - 1))
    else ((date_trunc('month', p_de) + interval '1 month')::date + (p_dia - 1))
  end;
$$;

revoke all on function public.assinatura_proxima_renovacao(date, integer) from public, anon;

-- gera os créditos de UMA janela a partir do snapshot da assinatura
-- ('semana' concede qtd × 4 na janela mensal — nunca acumula)
create or replace function public.assinatura_abrir_janela(
  p_assinatura public.assinaturas_clientes,
  p_ini date
)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_fim date;
  v_item jsonb;
  v_total integer;
begin
  v_fim := public.assinatura_proxima_renovacao(p_ini, p_assinatura.dia_renovacao) - 1;
  for v_item in select * from jsonb_array_elements(coalesce(p_assinatura.plano_snapshot->'itens', '[]'::jsonb)) loop
    v_total := coalesce((v_item->>'qtd')::int, 0)
             * case when v_item->>'periodo' = 'semana' then 4 else 1 end;
    if v_total > 0 then
      insert into public.assinatura_creditos
        (barbearia_id, assinatura_id, servico_id, servico_nome,
         total_periodo, usados, janela_inicio, janela_fim)
      values
        (p_assinatura.barbearia_id, p_assinatura.id,
         (v_item->>'servico_id')::uuid,
         coalesce(v_item->>'servico_nome', '?'),
         v_total, 0, p_ini, v_fim);
    end if;
  end loop;
end $$;

revoke all on function public.assinatura_abrir_janela(public.assinaturas_clientes, date) from public, anon;

-- ------------------------------------------------------------
-- 4) RPCs — PLANOS (aba Planos de Cadastros)
-- ------------------------------------------------------------
-- 4a) Lista de planos da casa com itens, nº de assinantes ativos e
--     o "equivale a R$ X por atendimento" (preview, cap. 6.1)
create or replace function public.painel_planos_listar()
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
  return jsonb_build_object('ok', true, 'planos',
    coalesce((
      select jsonb_agg(to_jsonb(x) order by x.ativo desc, x.ordem_exibicao, x.nome)
        from (
          select p.id, p.nome, p.mensalidade_centavos, p.ativo, p.ordem_exibicao,
            (select count(*)::int from public.assinaturas_clientes a
              where a.plano_id = p.id and a.status = 'ativa') as assinantes_ativos,
            (select coalesce(jsonb_agg(to_jsonb(i) order by i.nome), '[]'::jsonb)
               from (select pi.id, pi.servico_id, s.nome, pi.qtd, pi.periodo,
                            s.preco_centavos
                       from public.plano_itens pi
                       join public.servicos s on s.id = pi.servico_id
                      where pi.plano_id = p.id) i) as itens,
            (select case when coalesce(sum(pi.qtd * case when pi.periodo = 'semana'
                                                        then 4 else 1 end), 0) > 0
                  then round(p.mensalidade_centavos
                             / sum(pi.qtd * case when pi.periodo = 'semana'
                                                 then 4 else 1 end))
                  else null end
               from public.plano_itens pi
              where pi.plano_id = p.id) as por_atendimento_centavos
          from public.planos_assinatura p
         where p.barbearia_id = v_bar
        ) x
    ), '[]'::jsonb));
end $$;

-- 4b) Salvar plano — SÓ DONO. p_id vazio = criar; p_duplicar_de =
--     copia os itens de outro plano (variações, cap. 6.1). Editar um
--     plano NÃO mexe nas assinaturas já vendidas (snapshot).
create or replace function public.painel_plano_salvar(
  p_nome                 text,
  p_mensalidade_centavos integer,
  p_itens                jsonb default null,   -- [{"servico_id":"<uuid>","qtd":4,"periodo":"mes"}, ...]
  p_ativo                boolean default true,
  p_id                   uuid default null,    -- presente = editar
  p_duplicar_de          uuid default null     -- presente = copiar itens deste plano
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar   uuid;
  v_papel text;
  v_id    uuid;
  v_nome  text;
  v_item  jsonb;
  v_sid   uuid;
  v_qtd   integer;
  v_per   text;
  v_n     integer := 0;
  v_fonte jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_papel := coalesce(public.usuario_painel_papel(), '');
  if v_papel <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'so_dono');
  end if;
  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  v_nome := btrim(coalesce(p_nome, ''));
  if v_nome = '' or char_length(v_nome) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  if p_mensalidade_centavos is null or p_mensalidade_centavos < 0 then
    return jsonb_build_object('ok', false, 'erro', 'mensalidade_invalida');
  end if;

  -- nome repetido na mesma casa (mesma grafia, ignorando caixa)?
  if exists (select 1 from public.planos_assinatura
              where barbearia_id = v_bar
                and lower(btrim(nome)) = lower(v_nome)
                and (p_id is null or id <> p_id)) then
    return jsonb_build_object('ok', false, 'erro', 'nome_repetido');
  end if;

  if p_id is null then
    insert into public.planos_assinatura
      (barbearia_id, nome, mensalidade_centavos, ativo)
    values
      (v_bar, v_nome, p_mensalidade_centavos, coalesce(p_ativo, true))
    returning id into v_id;
  else
    update public.planos_assinatura
       set nome                 = v_nome,
           mensalidade_centavos = p_mensalidade_centavos,
           ativo                = coalesce(p_ativo, ativo)
     where id = p_id and barbearia_id = v_bar;
    if not found then
      return jsonb_build_object('ok', false, 'erro', 'plano_nao_encontrado');
    end if;
    v_id := p_id;
    -- itens só são reescritos quando a chamada manda a lista
    if p_itens is not null then
      delete from public.plano_itens where plano_id = v_id;
    end if;
  end if;

  -- itens: lista explícita OU cópia de outro plano (duplicar)
  if p_itens is not null then
    v_fonte := p_itens;
  elsif p_duplicar_de is not null then
    v_fonte := (select coalesce(jsonb_agg(jsonb_build_object(
                  'servico_id', pi.servico_id,
                  'qtd', pi.qtd,
                  'periodo', pi.periodo) order by pi.qtd), '[]'::jsonb)
                  from public.plano_itens pi
                 where pi.plano_id = p_duplicar_de
                   and pi.plano_id in (select id from public.planos_assinatura
                                        where barbearia_id = v_bar));
  else
    v_fonte := null;   -- edição sem trocar itens
  end if;

  if v_fonte is not null then
    if jsonb_typeof(v_fonte) <> 'array' or jsonb_array_length(v_fonte) = 0
       or jsonb_array_length(v_fonte) > 30 then
      -- plano novo sem itens válidos: não deixa lixo
      if p_id is null then
        delete from public.planos_assinatura where id = v_id;
      end if;
      return jsonb_build_object('ok', false, 'erro', 'itens_invalidos');
    end if;
    for v_item in select * from jsonb_array_elements(v_fonte) loop
      v_sid := (v_item->>'servico_id')::uuid;
      v_qtd := coalesce((v_item->>'qtd')::int, 0);
      v_per := v_item->>'periodo';
      if v_sid is null or v_qtd <= 0 or v_qtd > 99
         or v_per not in ('semana','mes') then
        if p_id is null then
          delete from public.planos_assinatura where id = v_id;
        end if;
        return jsonb_build_object('ok', false, 'erro', 'item_invalido');
      end if;
      if not exists (select 1 from public.servicos s
                      where s.id = v_sid and s.barbearia_id = v_bar) then
        if p_id is null then
          delete from public.planos_assinatura where id = v_id;
        end if;
        return jsonb_build_object('ok', false, 'erro', 'servico_nao_encontrado');
      end if;
      insert into public.plano_itens
        (barbearia_id, plano_id, servico_id, qtd, periodo)
      values
        (v_bar, v_id, v_sid, v_qtd, v_per)
      on conflict (plano_id, servico_id) do update
        set qtd = excluded.qtd, periodo = excluded.periodo;
      v_n := v_n + 1;
    end loop;
    if v_n = 0 then
      if p_id is null then
        delete from public.planos_assinatura where id = v_id;
      end if;
      return jsonb_build_object('ok', false, 'erro', 'itens_invalidos');
    end if;
  end if;

  return jsonb_build_object('ok', true, 'plano_id', v_id);
end $$;

-- ------------------------------------------------------------
-- 5) RPCs — ASSINATURAS
-- ------------------------------------------------------------
-- 5a) Lista de assinaturas da casa (ativas + canceladas recentes)
--     com o uso da janela corrente de cada serviço coberto
create or replace function public.painel_assinaturas_da_casa()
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
  return jsonb_build_object('ok', true, 'assinaturas',
    coalesce((
      select jsonb_agg(to_jsonb(x) order by x.status, x.cliente_nome)
        from (
          select a.id, a.cliente_id, c.nome as cliente_nome, c.telefone,
                 a.plano_id, a.plano_nome, a.mensalidade_centavos,
                 a.dia_renovacao, a.status, a.iniciada_em, a.cancelada_em,
                 a.cancelada_motivo, a.plano_snapshot,
                 (select coalesce(jsonb_agg(to_jsonb(cr) order by cr.servico_nome), '[]'::jsonb)
                    from (select cr.servico_id, cr.servico_nome, cr.total_periodo,
                                 cr.usados, cr.janela_inicio, cr.janela_fim,
                                 (cr.total_periodo - cr.usados) as restam
                            from public.assinatura_creditos cr
                           where cr.assinatura_id = a.id
                             and cr.janela_fim = (select max(c2.janela_fim)
                                                    from public.assinatura_creditos c2
                                                   where c2.assinatura_id = a.id)) cr) as creditos
          from public.assinaturas_clientes a
          join public.clientes c on c.id = a.cliente_id
         where a.barbearia_id = v_bar
        ) x
    ), '[]'::jsonb));
end $$;

-- 5b) Criar assinatura — SÓ DONO. Nasce DENTRO do cadastro do cliente
--     (decisão cap. 13.3) e a 1ª janela de créditos abre na hora.
create or replace function public.painel_assinatura_criar(
  p_cliente_id     uuid,
  p_plano_id       uuid,
  p_dia_renovacao  integer
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar   uuid;
  v_papel text;
  v_cli   public.clientes%rowtype;
  v_plano public.planos_assinatura%rowtype;
  v_itens jsonb;
  v_snap  jsonb;
  v_id    uuid;
  v_hoje  date;
  v_fuso  text;
  v_row   public.assinaturas_clientes%rowtype;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_papel := coalesce(public.usuario_painel_papel(), '');
  if v_papel <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'so_dono');
  end if;
  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  if p_cliente_id is null then
    return jsonb_build_object('ok', false, 'erro', 'cliente_obrigatorio');
  end if;
  select * into v_cli from public.clientes
    where id = p_cliente_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'cliente_nao_encontrado');
  end if;

  -- DECISÃO 3: uma assinatura ativa por cliente
  if exists (select 1 from public.assinaturas_clientes
              where barbearia_id = v_bar and cliente_id = v_cli.id
                and status = 'ativa') then
    return jsonb_build_object('ok', false, 'erro', 'ja_tem_assinatura_ativa');
  end if;

  select * into v_plano from public.planos_assinatura
    where id = p_plano_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'plano_nao_encontrado');
  end if;
  if not v_plano.ativo then
    return jsonb_build_object('ok', false, 'erro', 'plano_inativo');
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
            'servico_id', pi.servico_id,
            'servico_nome', s.nome,
            'qtd', pi.qtd,
            'periodo', pi.periodo) order by s.nome), '[]'::jsonb)
    into v_itens
    from public.plano_itens pi
    join public.servicos s on s.id = pi.servico_id
   where pi.plano_id = v_plano.id;
  if coalesce(jsonb_array_length(v_itens), 0) = 0 then
    return jsonb_build_object('ok', false, 'erro', 'plano_sem_itens');
  end if;

  if p_dia_renovacao is null or p_dia_renovacao < 1 or p_dia_renovacao > 28 then
    return jsonb_build_object('ok', false, 'erro', 'dia_renovacao_invalido');
  end if;

  v_snap := jsonb_build_object(
    'plano_id', v_plano.id,
    'nome', v_plano.nome,
    'mensalidade_centavos', v_plano.mensalidade_centavos,
    'itens', v_itens,
    'vendido_em', to_char(now(), 'YYYY-MM-DD'));

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_hoje := (now() at time zone v_fuso)::date;

  insert into public.assinaturas_clientes
    (barbearia_id, cliente_id, plano_id, plano_nome, plano_snapshot,
     dia_renovacao, mensalidade_centavos, status, iniciada_em)
  values
    (v_bar, v_cli.id, v_plano.id, v_plano.nome, v_snap,
     p_dia_renovacao, v_plano.mensalidade_centavos, 'ativa', v_hoje)
  returning * into v_row;

  perform public.assinatura_abrir_janela(v_row, v_hoje);

  return jsonb_build_object('ok', true, 'assinatura_id', v_row.id,
    'janela', jsonb_build_object(
      'inicio', v_hoje,
      'fim', public.assinatura_proxima_renovacao(v_hoje, p_dia_renovacao) - 1));
end $$;

-- 5c) Cancelar assinatura — SÓ DONO. Crédito não usado MORRE (não
--     acumula); o cliente volta à classificação avulso.
create or replace function public.painel_assinatura_cancelar(
  p_id     uuid,
  p_motivo text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar   uuid;
  v_papel text;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_papel := coalesce(public.usuario_painel_papel(), '');
  if v_papel <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'so_dono');
  end if;
  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  update public.assinaturas_clientes
     set status = 'cancelada',
         cancelada_em = now(),
         cancelada_motivo = nullif(btrim(coalesce(p_motivo, '')), '')
   where id = p_id and barbearia_id = v_bar
     and status = 'ativa';
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'assinatura_nao_encontrada');
  end if;
  return jsonb_build_object('ok', true, 'cancelada', true);
end $$;

-- 5d) COBRAR mensalidade (decisão 1: cobrança MANUAL no caixa).
--     Registra o pagamento da mensalidade no caixa (como qualquer
--     receita da casa) e ABRE A JANELA NOVA de créditos — o que não
--     foi usado na janela anterior NÃO acumula (decisão 2).
--     Dono sempre; funcionário só com o interruptor do caixa ligado
--     (mesma régua do PDV). Não permite cobrar antes da vencer.
create or replace function public.painel_assinatura_cobrar(
  p_id   uuid,
  p_forma text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar    uuid;
  v_papel  text;
  v_ator   uuid;
  v_ligado boolean;
  v_ass    public.assinaturas_clientes%rowtype;
  v_fuso   text;
  v_hoje   date;
  v_novo_i date;
  v_novo_f date;
  v_pg_id  uuid;
  v_autor  text;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_papel := coalesce(public.usuario_painel_papel(), '');
  if v_papel not in ('dono','funcionario') then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if v_papel = 'funcionario' then
    select b.caixa_funcionario_ligado into v_ligado
      from public.barbearias b where b.id = v_bar;
    if not v_ligado then
      return jsonb_build_object('ok', false, 'erro', 'caixa_funcionario_bloqueado');
    end if;
  end if;
  v_ator := auth.uid();

  p_forma := btrim(coalesce(p_forma, ''));
  if p_forma not in ('dinheiro','pix','cartao','outro') then
    return jsonb_build_object('ok', false, 'erro', 'forma_invalida');
  end if;

  select * into v_ass from public.assinaturas_clientes
    where id = p_id and barbearia_id = v_bar
    for update;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'assinatura_nao_encontrada');
  end if;
  if v_ass.status <> 'ativa' then
    return jsonb_build_object('ok', false, 'erro', 'assinatura_cancelada');
  end if;
  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_hoje := (now() at time zone v_fuso)::date;

  -- só cobra quando a janela atual venceu (o sino avisa no dia)
  select max(c2.janela_fim) into v_novo_f
    from public.assinatura_creditos c2
   where c2.assinatura_id = v_ass.id;
  if v_novo_f is null then
    -- assinatura sem janela (caso antigo/raro): abre de hoje
    v_novo_f := public.assinatura_proxima_renovacao(v_hoje, v_ass.dia_renovacao) - 1;
  elsif v_hoje < v_novo_f then
    return jsonb_build_object('ok', false, 'erro', 'renovacao_ainda_nao_venceu',
      'janela_fim', v_novo_f);
  end if;

  v_novo_i := v_novo_f + 1;
  v_novo_f := public.assinatura_proxima_renovacao(v_novo_i, v_ass.dia_renovacao) - 1;

  v_autor := case when v_papel = 'dono' then 'dono' else 'funcionário' end;

  insert into public.pagamentos
    (barbearia_id, cliente_id, valor_centavos, forma,
     registrado_por, observacao)
  values
    (v_bar, v_ass.cliente_id, v_ass.mensalidade_centavos, p_forma,
     v_autor,
     'Mensalidade — ' || v_ass.plano_nome || ' (renovação dia ' || v_ass.dia_renovacao || ')')
  returning id into v_pg_id;

  perform public.assinatura_abrir_janela(v_ass, v_novo_i);

  return jsonb_build_object('ok', true,
    'pagamento_id', v_pg_id,
    'valor_centavos', v_ass.mensalidade_centavos,
    'forma', p_forma,
    'janela', jsonb_build_object('inicio', v_novo_i, 'fim', v_novo_f));
end $$;

-- 5e) SINO — renovações da semana: vence hoje, vence em até 7 dias e
--     as que já passaram sem cobrança (pendente). Só dono vê o sino.
create or replace function public.painel_assinaturas_sino()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_papel text;
  v_fuso text;
  v_hoje date;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_papel := coalesce(public.usuario_painel_papel(), '');
  if v_papel <> 'dono' then
    return jsonb_build_object('ok', true, 'renovacoes', '[]'::jsonb);
  end if;
  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_hoje := (now() at time zone v_fuso)::date;

  return jsonb_build_object('ok', true, 'renovacoes',
    coalesce((
      select jsonb_agg(to_jsonb(x) order by x.janela_fim)
        from (
          select a.id, c.nome as cliente, a.plano_nome,
                 a.mensalidade_centavos,
                 a.dia_renovacao,
                 (select max(c2.janela_fim) from public.assinatura_creditos c2
                   where c2.assinatura_id = a.id) as janela_fim,
                 ((select max(c2.janela_fim) from public.assinatura_creditos c2
                    where c2.assinatura_id = a.id) - v_hoje) as dias_restantes
          from public.assinaturas_clientes a
          join public.clientes c on c.id = a.cliente_id
         where a.barbearia_id = v_bar
           and a.status = 'ativa'
           and (select max(c2.janela_fim) from public.assinatura_creditos c2
                 where c2.assinatura_id = a.id) - v_hoje <= 7
        ) x
    ), '[]'::jsonb));
end $$;

-- 5f) Consulta de crédito (o painel mostra o selo "Incluído no seu
--     plano" ao marcar). Aceita cliente_id OU telefone.
create or replace function public.painel_credito_cliente(
  p_telefone   text default null,
  p_servico_id uuid default null,
  p_cliente_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_cli  public.clientes%rowtype;
  v_fuso text;
  v_hoje date;
  v_sid  uuid;
  v_tel  text;
  v_cr   public.assinatura_creditos%rowtype;
  v_ass  public.assinaturas_clientes%rowtype;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_hoje := (now() at time zone v_fuso)::date;

  v_tel := regexp_replace(coalesce(p_telefone, ''), '\D', '', 'g');
  if p_cliente_id is not null then
    select * into v_cli from public.clientes
      where id = p_cliente_id and barbearia_id = v_bar;
  elsif v_tel <> '' then
    select * into v_cli from public.clientes
      where barbearia_id = v_bar and telefone = v_tel;
  else
    return jsonb_build_object('ok', false, 'erro', 'cliente_nao_informado');
  end if;
  if not found then
    return jsonb_build_object('ok', true, 'tem_assinatura', false);
  end if;

  select * into v_ass from public.assinaturas_clientes
    where barbearia_id = v_bar and cliente_id = v_cli.id and status = 'ativa';
  if not found then
    return jsonb_build_object('ok', true, 'tem_assinatura', false);
  end if;

  if p_servico_id is null then
    return jsonb_build_object('ok', true, 'tem_assinatura', true,
      'assinatura_id', v_ass.id, 'plano', v_ass.plano_nome,
      'dia_renovacao', v_ass.dia_renovacao,
      'mensalidade_centavos', v_ass.mensalidade_centavos,
      'classificacao', 'assinante');
  end if;

  select * into v_cr from public.assinatura_creditos
    where assinatura_id = v_ass.id
      and servico_id = p_servico_id
      and janela_inicio <= v_hoje and janela_fim >= v_hoje
    order by janela_fim desc limit 1;
  if not found then
    return jsonb_build_object('ok', true, 'tem_assinatura', true,
      'disponivel', false, 'plano', v_ass.plano_nome);
  end if;

  return jsonb_build_object('ok', true, 'tem_assinatura', true,
    'disponivel', (v_cr.usados < v_cr.total_periodo),
    'plano', v_ass.plano_nome,
    'servico', v_cr.servico_nome,
    'restam', (v_cr.total_periodo - v_cr.usados),
    'total', v_cr.total_periodo,
    'janela_fim', v_cr.janela_fim);
end $$;

-- ------------------------------------------------------------
-- 6) CLIENTES DA CASA — com a classificação assinante/avulso
--    (decisão cap. 13.3: a ficha mostra a classificação e o plano)
-- ------------------------------------------------------------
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

-- ------------------------------------------------------------
-- 7) CONSUMO DE CRÉDITO AO MARCAR (cap. 6.2)
--    Versão nova do painel_criar_agendamento (corpo do SQL 12 +
--    crédito). Regras:
--    • crédito do cliente para o serviço, na janela que cobre a DATA
--      DO AGENDAMENTO → consome 1 e devolve o selo na resposta;
--    • sem crédito ou cota estourada → marca NORMAL e paga preço
--      normal (decisão 4: excedente nunca bloqueia a marcação);
--    • corrida: o update só passa com usados < total (trava no banco).
-- ------------------------------------------------------------
create or replace function public.painel_criar_agendamento(
  p_servico_id      uuid,
  p_profissional_id uuid,
  p_inicio          timestamptz,
  p_nome            text,
  p_telefone        text,
  p_observacao      text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id      uuid;
  v_bar         public.barbearias%rowtype;
  v_ator        uuid;
  v_papel       text;
  v_meu         uuid;
  v_serv        public.servicos%rowtype;
  v_prof        public.profissionais%rowtype;
  v_data_local  date;
  v_grade       jsonb;
  v_ok_grade    boolean := false;
  v_slot        jsonb;
  v_fim         timestamptz;
  v_limite_dias integer := 30;
  v_agora       timestamptz := now();
  v_cliente_id  uuid;
  v_ag_id       uuid;
  v_token       text;
  v_cred_id     uuid;   -- MÓDULO 3
  v_ass_id      uuid;
  v_plano_nome  text;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator  := auth.uid();
  v_papel := public.usuario_painel_papel();
  v_meu   := public.usuario_profissional_id();

  -- decisão 2: funcionário só agenda para si mesmo
  if v_papel = 'funcionario' and p_profissional_id <> v_meu then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select * into v_bar from public.barbearias where id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  p_nome       := btrim(coalesce(p_nome, ''));
  p_telefone   := regexp_replace(coalesce(p_telefone, ''), '\D', '', 'g');
  p_observacao := nullif(btrim(coalesce(p_observacao, '')), '');

  if length(p_nome) < 2 or length(p_nome) > 100 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  if length(p_telefone) < 10 or length(p_telefone) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;

  v_data_local := (p_inicio at time zone v_bar.fuso)::date;
  if v_data_local < (v_agora at time zone v_bar.fuso)::date
     or v_data_local > ((v_agora at time zone v_bar.fuso)::date + v_limite_dias) then
    return jsonb_build_object('ok', false, 'erro', 'data_fora_da_janela');
  end if;
  if p_inicio <= v_agora then
    return jsonb_build_object('ok', false, 'erro', 'horario_no_passado');
  end if;

  select * into v_serv from public.servicos
    where id = p_servico_id and barbearia_id = v_bar_id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'servico_invalido');
  end if;

  select * into v_prof from public.profissionais
    where id = p_profissional_id and barbearia_id = v_bar_id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
  end if;

  if not exists (select 1 from public.profissional_servicos ps
                  where ps.profissional_id = p_profissional_id
                    and ps.servico_id      = p_servico_id
                    and ps.ativo) then
    return jsonb_build_object('ok', false, 'erro', 'servico_nao_executado');
  end if;

  -- RN1: o horário precisa estar NA GRADE do motor
  v_grade := public.calcular_horarios_livres(v_bar.slug, v_data_local, p_servico_id, p_profissional_id);
  if coalesce(v_grade->>'ok', 'false') <> 'true' then
    return jsonb_build_object('ok', false, 'erro',
      coalesce(v_grade->>'erro', 'horario_indisponivel'));
  end if;
  for v_slot in select * from jsonb_array_elements(coalesce(v_grade->'slots', '[]'::jsonb))
  loop
    if (v_slot->>'inicio')::timestamptz = p_inicio then
      v_ok_grade := true;
      exit;
    end if;
  end loop;
  if not v_ok_grade then
    return jsonb_build_object('ok', false, 'erro',
      case coalesce(v_grade->>'motivo', '')
        when 'fechado'          then 'casa_fechada'
        when 'fora_da_escala'   then 'profissional_fora_da_escala'
        else 'horario_indisponivel'
      end);
  end if;

  begin
    v_fim := p_inicio + make_interval(mins => v_serv.duracao_minutos);
    if exists (select 1 from public.bloqueios b
                where (b.profissional_id = p_profissional_id or b.profissional_id is null)
                  and p_inicio < b.fim and v_fim > b.inicio) then
      return jsonb_build_object('ok', false, 'erro', 'horario_bloqueado');
    end if;

    -- decisão 3: cliente novo pode (grava ou encontra pelo telefone)
    insert into public.clientes (barbearia_id, nome, telefone)
    values (v_bar_id, p_nome, p_telefone)
    on conflict (barbearia_id, telefone) do nothing
    returning id into v_cliente_id;
    if v_cliente_id is null then
      select id into v_cliente_id
        from public.clientes
       where barbearia_id = v_bar_id and telefone = p_telefone;
    end if;

    -- MÓDULO 3: crédito do cliente para ESTE serviço cobrindo a data?
    select cr.id, ac.id, ac.plano_nome
      into v_cred_id, v_ass_id, v_plano_nome
      from public.assinatura_creditos cr
      join public.assinaturas_clientes ac on ac.id = cr.assinatura_id
     where ac.barbearia_id = v_bar_id
       and ac.cliente_id   = v_cliente_id
       and ac.status       = 'ativa'
       and cr.servico_id   = p_servico_id
       and cr.janela_inicio <= v_data_local
       and cr.janela_fim   >= v_data_local
       and cr.usados < cr.total_periodo
     order by cr.janela_fim
     limit 1
     for update of cr;
    if v_cred_id is not null then
      -- consome AGORA (dentro da mesma transação do agendamento)
      update public.assinatura_creditos
         set usados = usados + 1
       where id = v_cred_id and usados < total_periodo;
      if not found then
        v_cred_id := null;   -- corrida perdida: vira marcação normal
        v_plano_nome := null;
      end if;
    end if;

    insert into public.agendamentos
      (barbearia_id, cliente_id, profissional_id, servico_id,
       inicio, fim, duracao_minutos_snapshot, preco_centavos_snapshot,
       status, origem, observacao)
    values
      (v_bar_id, v_cliente_id, p_profissional_id, p_servico_id,
       p_inicio, v_fim, v_serv.duracao_minutos, v_serv.preco_centavos,
       'agendado', 'painel', left(p_observacao, 300))
    returning id into v_ag_id;

    if v_cred_id is not null then
      insert into public.assinatura_usos
        (barbearia_id, assinatura_id, credito_id, agendamento_id)
      values
        (v_bar_id, v_ass_id, v_cred_id, v_ag_id);
    end if;

    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem,
       ator_usuario_id, ator_profissional_id)
    values
      (v_bar_id, v_ag_id, 'criado',
       jsonb_build_object('servico', v_serv.nome,
                          'profissional', v_prof.nome,
                          'inicio', p_inicio,
                          'duracao_minutos', v_serv.duracao_minutos,
                          'via', 'painel',
                          'plano', v_plano_nome),
       v_papel, v_ator,
       case when v_papel = 'funcionario' then v_meu end);

    v_token := encode(gen_random_bytes(24), 'hex');
    insert into public.links_acesso (barbearia_id, agendamento_id, token_hash, expira_em)
    values (v_bar_id, v_ag_id,
            encode(digest(v_token, 'sha256'), 'hex'),
            v_fim + interval '30 days');

  exception
    when exclusion_violation then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
  end;

  return jsonb_build_object(
    'ok', true,
    'agendamento', jsonb_build_object(
      'id',               v_ag_id,
      'barbearia',        v_bar.nome,
      'cliente_nome',     p_nome,
      'servico',          v_serv.nome,
      'profissional',     v_prof.nome,
      'inicio',           p_inicio,
      'data_local',       to_char(v_data_local, 'DD/MM/YYYY'),
      'hora_local',       to_char(p_inicio at time zone v_bar.fuso, 'HH24:MI'),
      'duracao_minutos',  v_serv.duracao_minutos,
      'preco_centavos',   v_serv.preco_centavos,
      'status',           'agendado',
      'token',            v_token,
      'link_path',        '/b/' || v_bar.slug || '?ag=' || v_token,
      'plano_incluido',   v_plano_nome));
end $$;

-- ------------------------------------------------------------
-- 8) PAGAMENTO — agendamento coberto pelo plano entra ZERO
--    (corpo do SQL 12 + regra do Módulo 3, cap. 6.2: "no caixa, o
--    item coberto pelo plano entra com valor zero e o uso é
--    registrado — o fechamento segue correto porque a receita do
--    plano já entrou quando a mensalidade foi paga")
-- ------------------------------------------------------------
create or replace function public.painel_registrar_pagamento(
  p_agendamento_id uuid,
  p_valor_centavos integer default null,
  p_forma          text    default 'pix',
  p_observacao     text    default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id uuid;
  v_ator   uuid;
  v_papel  text;
  v_meu    uuid;
  v_ag     public.agendamentos%rowtype;
  v_valor  integer;
  v_pag_id        uuid;
  v_recebido_em   timestamptz;
  v_uso_id        uuid;   -- MÓDULO 3
  v_plano_nome    text;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator  := auth.uid();
  v_papel := public.usuario_painel_papel();
  v_meu   := public.usuario_profissional_id();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  if v_papel = 'funcionario' and v_ag.profissional_id <> v_meu then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  p_forma := btrim(coalesce(p_forma, ''));
  if p_forma not in ('dinheiro','pix','cartao','outro') then
    return jsonb_build_object('ok', false, 'erro', 'forma_invalida');
  end if;

  -- MÓDULO 3: uso de plano ATIVO para este agendamento → valor ZERO
  select u.id, ac.plano_nome into v_uso_id, v_plano_nome
    from public.assinatura_usos u
    join public.assinaturas_clientes ac on ac.id = u.assinatura_id
   where u.agendamento_id = v_ag.id
     and u.devolvido_em is null
   limit 1;

  if v_uso_id is not null then
    v_valor := 0;   -- o servidor decide: plano manda (cap. 6.2)
  else
    v_valor := coalesce(p_valor_centavos, v_ag.preco_centavos_snapshot);
    if v_valor is null then
      return jsonb_build_object('ok', false, 'erro', 'sem_preco_referencia');
    end if;
    if v_valor <= 0 then
      return jsonb_build_object('ok', false, 'erro', 'valor_invalido');
    end if;
  end if;

  p_observacao := nullif(btrim(coalesce(p_observacao, '')), '');

  begin
    insert into public.pagamentos
      (barbearia_id, agendamento_id, cliente_id, valor_centavos, forma,
       registrado_por, observacao)
    values
      (v_bar_id, v_ag.id, v_ag.cliente_id, v_valor, p_forma,
       case when v_papel = 'funcionario' then 'funcionario' else 'dono' end,
       coalesce(left(p_observacao, 300),
                case when v_uso_id is not null
                     then 'Incluído no plano ' || v_plano_nome end))
    returning id, recebido_em into v_pag_id, v_recebido_em;
  exception
    when unique_violation then
      return jsonb_build_object('ok', false, 'erro', 'pagamento_ja_registrado');
  end;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem,
     ator_usuario_id, ator_profissional_id)
  values
    (v_bar_id, v_ag.id, 'pagamento',
     jsonb_build_object('valor_centavos', v_valor, 'forma', p_forma,
                        'plano', v_plano_nome),
     v_papel, v_ator,
     case when v_papel = 'funcionario' then v_meu end);

  return jsonb_build_object('ok', true, 'pagamento', jsonb_build_object(
    'id', v_pag_id, 'agendamento_id', v_ag.id,
    'valor_centavos', v_valor, 'forma', p_forma,
    'recebido_em', v_recebido_em,
    'plano_incluido', v_plano_nome));
end $$;

-- ------------------------------------------------------------
-- 9) PDV — atendimento coberto pelo plano também entra ZERO
--    (corpo do SQL 23 + regra do Módulo 3)
-- ------------------------------------------------------------
create or replace function public.pdv_finalizar_venda(
  p_itens          jsonb,
  p_forma          text,
  p_agendamento_id uuid default null,
  p_cliente_id     uuid default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar    uuid;
  v_papel  text;
  v_ator   uuid;
  v_ligado boolean;
  v_fuso   text;
  v_ag     public.agendamentos%rowtype;
  v_venda  uuid;
  v_itens  jsonb;
  v_item   jsonb;
  v_tipo   text;
  v_qtd    integer;
  v_pid    uuid;
  v_prod   public.produtos%rowtype;
  v_serv   public.servicos%rowtype;
  v_prod_tot  integer := 0;
  v_serv_avu  integer := 0;
  v_serv_agd  integer := 0;
  v_avisos    jsonb := '[]'::jsonb;
  v_pg_id     uuid;
  v_autor     text;
  v_uso_plano  uuid;    -- MÓDULO 3
  v_plano_nome text;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_papel := coalesce(public.usuario_painel_papel(), '');
  if v_papel not in ('dono','funcionario') then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator := auth.uid();

  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  -- permissão: dono sempre; funcionário só com o interruptor ligado
  if v_papel = 'funcionario' then
    select b.caixa_funcionario_ligado into v_ligado
      from public.barbearias b where b.id = v_bar;
    if not v_ligado then
      return jsonb_build_object('ok', false, 'erro', 'caixa_funcionario_bloqueado');
    end if;
  end if;

  p_forma := btrim(coalesce(p_forma, ''));
  if p_forma not in ('dinheiro','pix','cartao','outro') then
    return jsonb_build_object('ok', false, 'erro', 'forma_invalida');
  end if;

  if p_itens is null or jsonb_typeof(p_itens) <> 'array'
     or jsonb_array_length(p_itens) = 0
     or jsonb_array_length(p_itens) > 40 then
    return jsonb_build_object('ok', false, 'erro', 'itens_invalidos');
  end if;

  select fuso into v_fuso from public.barbearias where id = v_bar;

  -- atendimento incluído (opcional, 1 por venda): precisa ser da casa
  -- e NÃO ter pagamento ainda (1 pagamento por agendamento)
  if p_agendamento_id is not null then
    select * into v_ag from public.agendamentos
      where id = p_agendamento_id and barbearia_id = v_bar;
    if not found then
      return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
    end if;
    if exists (select 1 from public.pagamentos pg where pg.agendamento_id = v_ag.id) then
      return jsonb_build_object('ok', false, 'erro', 'agendamento_ja_pago');
    end if;
    if v_ag.preco_centavos_snapshot is null then
      return jsonb_build_object('ok', false, 'erro', 'sem_preco_referencia');
    end if;
    -- MÓDULO 3: cobertura do plano para este atendimento?
    select u.id, ac.plano_nome into v_uso_plano, v_plano_nome
      from public.assinatura_usos u
      join public.assinaturas_clientes ac on ac.id = u.assinatura_id
     where u.agendamento_id = v_ag.id
       and u.devolvido_em is null
     limit 1;
  end if;

  -- cliente opcional, mas precisa ser da casa
  if p_cliente_id is not null and not exists (
       select 1 from public.clientes c
        where c.id = p_cliente_id and c.barbearia_id = v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'cliente_nao_encontrado');
  end if;

  v_autor := case when v_papel = 'dono' then 'dono'
                  else 'funcionário' end;

  -- ---------- 1ª passada: valida serviços (sem travar linhas) ----------
  for v_item in select * from jsonb_array_elements(p_itens) loop
    v_tipo := v_item->>'tipo';
    v_qtd  := coalesce((v_item->>'qtd')::int, 0);
    v_pid  := (v_item->>'id')::uuid;
    if v_tipo not in ('servico','produto') then
      return jsonb_build_object('ok', false, 'erro', 'item_invalido');
    end if;
    if v_qtd is null or v_qtd <= 0 or v_qtd > 99 then
      return jsonb_build_object('ok', false, 'erro', 'qtd_invalida');
    end if;
    if v_pid is null then
      return jsonb_build_object('ok', false, 'erro', 'item_invalido');
    end if;
    if v_tipo = 'servico' then
      select * into v_serv from public.servicos
        where id = v_pid and barbearia_id = v_bar and ativo;
      if not found then
        return jsonb_build_object('ok', false, 'erro', 'servico_nao_encontrado');
      end if;
      v_serv_avu := v_serv_avu + v_serv.preco_centavos * v_qtd;
    end if;
  end loop;

  -- ---------- 2ª passada: produtos com TRAVA DE LINHA ----------
  v_itens := (
    select jsonb_agg(j order by j->>'id', j->>'tipo')
      from jsonb_array_elements(p_itens) j
  );
  for v_item in select * from jsonb_array_elements(v_itens) loop
    if v_item->>'tipo' = 'produto' then
      v_pid := (v_item->>'id')::uuid;
      v_qtd := (v_item->>'qtd')::int;
      select * into v_prod from public.produtos
        where id = v_pid and barbearia_id = v_bar and ativo
        for update;
      if not found then
        return jsonb_build_object('ok', false, 'erro', 'produto_nao_encontrado');
      end if;
      if v_prod.estoque_qtd < v_qtd then
        return jsonb_build_object('ok', false, 'erro', 'estoque_insuficiente',
          'produto', v_prod.nome,
          'estoque_atual', v_prod.estoque_qtd,
          'mensagem', 'Estoque insuficiente: ' || v_prod.nome ||
                      ' (tem ' || v_prod.estoque_qtd ||
                      ', pedido ' || v_qtd || '). A venda não foi registrada.');
      end if;
      v_prod_tot := v_prod_tot + v_prod.preco_centavos * v_qtd;
    end if;
  end loop;

  if v_prod_tot + v_serv_avu = 0 and p_agendamento_id is null then
    return jsonb_build_object('ok', false, 'erro', 'venda_vazia');
  end if;

  -- ---------- grava a venda (a transação garante tudo ou nada) ----------
  if v_uso_plano is not null then
    v_serv_agd := 0;   -- item do plano entra zero (cap. 6.2)
  else
    v_serv_agd := coalesce(v_ag.preco_centavos_snapshot, 0);
  end if;
  insert into public.pdv_vendas
    (barbearia_id, agendamento_id, cliente_id, profissional_id,
     produtos_centavos, servicos_avulsos_centavos,
     servicos_agendamento_centavos, total_centavos, forma,
     registrado_por, origem_papel, ator_usuario_id)
  values
    (v_bar, p_agendamento_id, p_cliente_id, v_ag.profissional_id,
     v_prod_tot, v_serv_avu, v_serv_agd,
     v_prod_tot + v_serv_avu + v_serv_agd, p_forma,
     v_autor, v_papel, v_ator)
  returning id into v_venda;

  -- itens (para o recibo e o histórico do caixa)
  for v_item in select * from jsonb_array_elements(v_itens) loop
    v_tipo := v_item->>'tipo';
    v_qtd := (v_item->>'qtd')::int;
    v_pid := (v_item->>'id')::uuid;
    if v_tipo = 'produto' then
      select * into v_prod from public.produtos where id = v_pid;
      insert into public.pdv_venda_itens
        (barbearia_id, venda_id, produto_id, nome_snapshot, qtd,
         preco_unit_centavos, total_centavos)
      values
        (v_bar, v_venda, v_prod.id, v_prod.nome, v_qtd,
         v_prod.preco_centavos, v_prod.preco_centavos * v_qtd);
    else
      select * into v_serv from public.servicos where id = v_pid;
      insert into public.pdv_venda_itens
        (barbearia_id, venda_id, servico_id, nome_snapshot, qtd,
         preco_unit_centavos, total_centavos)
      values
        (v_bar, v_venda, v_serv.id, v_serv.nome, v_qtd,
         v_serv.preco_centavos, v_serv.preco_centavos * v_qtd);
    end if;
  end loop;

  -- ---------- baixa do estoque + trilha de movimentações ----------
  for v_item in select * from jsonb_array_elements(v_itens) loop
    if v_item->>'tipo' = 'produto' then
      v_pid := (v_item->>'id')::uuid;
      v_qtd := (v_item->>'qtd')::int;
      select * into v_prod from public.produtos
        where id = v_pid and barbearia_id = v_bar
        for update;
      update public.produtos
         set estoque_qtd = v_prod.estoque_qtd - v_qtd
       where id = v_prod.id;
      insert into public.produto_movimentacoes
        (barbearia_id, produto_id, tipo, qtd, estoque_depois,
         motivo, venda_id, origem, ator_usuario_id)
      values
        (v_bar, v_prod.id, 'venda', -v_qtd,
         v_prod.estoque_qtd - v_qtd, 'Venda no PDV', v_venda, v_papel, v_ator);
      if v_prod.estoque_qtd - v_qtd <= v_prod.estoque_minimo then
        v_avisos := v_avisos || to_jsonb(
          v_prod.nome || ': restam ' || (v_prod.estoque_qtd - v_qtd) ||
          case when v_prod.estoque_qtd - v_qtd = 1 then ' unidade' else ' unidades' end);
      end if;
    end if;
  end loop;

  -- ---------- atendimento incluído: pagamento no caminho de sempre ----------
  if p_agendamento_id is not null then
    insert into public.pagamentos
      (barbearia_id, agendamento_id, cliente_id, valor_centavos, forma,
       registrado_por, observacao)
    values
      (v_bar, v_ag.id, v_ag.cliente_id, v_serv_agd, p_forma, v_autor,
       case when v_uso_plano is not null
            then 'Incluído no plano ' || v_plano_nome || ' (PDV)'
            else 'Venda no PDV' end)
    returning id into v_pg_id;
    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
    values
      (v_bar, v_ag.id, 'pagamento',
       jsonb_build_object('valor_centavos', v_serv_agd, 'forma', p_forma,
                          'via', 'pdv', 'plano', v_plano_nome),
       v_papel, v_ator);
  end if;

  return jsonb_build_object('ok', true, 'venda', jsonb_build_object(
      'id', v_venda,
      'total_centavos', v_prod_tot + v_serv_avu + v_serv_agd,
      'produtos_centavos', v_prod_tot,
      'servicos_avulsos_centavos', v_serv_avu,
      'servicos_agendamento_centavos', v_serv_agd,
      'forma', p_forma, 'registrado_por', v_autor,
      'plano_incluido', v_plano_nome),
    'agendamento_id', p_agendamento_id,
    'pagamento_agendamento_id', v_pg_id,
    'avisos_estoque', v_avisos);
end $$;

-- ------------------------------------------------------------
-- 10) CANCELAR — devolve o crédito se o atendimento não ocorreu
--     (cap. 6.2: "se ele cancelar dentro do prazo, o crédito volta
--     automaticamente"). v1: devolve quando o atendimento NÃO foi
--     realizado (atendido_em vazio).
-- ------------------------------------------------------------
create or replace function public.painel_cancelar_agendamento(
  p_agendamento_id uuid,
  p_motivo text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id uuid;
  v_ator   uuid;
  v_papel  text;
  v_meu    uuid;
  v_ag     public.agendamentos%rowtype;
  v_dev    timestamptz;
  v_devolvido boolean := false;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator  := auth.uid();
  v_papel := public.usuario_painel_papel();
  v_meu   := public.usuario_profissional_id();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  if v_papel = 'funcionario' and v_ag.profissional_id <> v_meu then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  if v_ag.status = 'cancelado' then
    return jsonb_build_object('ok', false, 'erro', 'ja_cancelado');
  end if;

  p_motivo := nullif(btrim(coalesce(p_motivo, '')), '');

  update public.agendamentos
     set status = 'cancelado',
         cancelado_em = now()
   where id = v_ag.id;

  -- MÓDULO 3: crédito volta (marcado no uso, somado de volta à cota)
  if v_ag.atendido_em is null then
    v_dev := now();
    update public.assinatura_usos u
       set devolvido_em = v_dev
     where u.agendamento_id = v_ag.id
       and u.devolvido_em is null
       and u.barbearia_id = v_bar_id;
    if found then
      update public.assinatura_creditos cr
         set usados = greatest(cr.usados - 1, 0)
        from public.assinatura_usos u2
       where u2.credito_id = cr.id
         and u2.agendamento_id = v_ag.id
         and u2.devolvido_em = v_dev;
      v_devolvido := true;
    end if;
  end if;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem,
     ator_usuario_id, ator_profissional_id)
  values
    (v_bar_id, v_ag.id, 'cancelado',
     jsonb_build_object('motivo', p_motivo,
                        'credito_devolvido', v_devolvido),
     v_papel, v_ator,
     case when v_papel = 'funcionario' then v_meu end);

  return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
    'id', v_ag.id, 'status', 'cancelado', 'cancelado_em', now()),
    'credito_devolvido', v_devolvido);
end $$;

-- 11) RESTAURAR — SÓ DONO; re-consume o crédito se a janela ainda
--     vale e há cota (senão o agendamento segue e se paga normal).
create or replace function public.painel_restaurar_agendamento(
  p_agendamento_id uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id uuid;
  v_ator   uuid;
  v_ag     public.agendamentos%rowtype;
  v_fuso   text;
  v_hoje   date;
  v_ok     boolean := false;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  v_ator := auth.uid();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  if v_ag.status <> 'cancelado' then
    return jsonb_build_object('ok', false, 'erro', 'nao_cancelado');
  end if;

  begin
    update public.agendamentos
       set status = 'agendado',
           cancelado_em = null
     where id = v_ag.id;
  exception
    when exclusion_violation then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
  end;

  -- MÓDULO 3: o uso devolvido pode voltar à ativa (mesma janela + cota)
  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar_id;
  v_hoje := (now() at time zone v_fuso)::date;

  update public.assinatura_usos u
     set devolvido_em = null
   where u.agendamento_id = v_ag.id
     and u.devolvido_em is not null
     and u.barbearia_id = v_bar_id
     and exists (select 1 from public.assinatura_creditos cr
                  where cr.id = u.credito_id
                    and cr.janela_inicio <= v_hoje
                    and cr.janela_fim >= v_hoje
                    and cr.usados < cr.total_periodo);
  if found then
    update public.assinatura_creditos cr
       set usados = cr.usados + 1
      from public.assinatura_usos u2
     where u2.credito_id = cr.id
       and u2.agendamento_id = v_ag.id
       and u2.devolvido_em is null;
    v_ok := true;
  end if;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
  values
    (v_bar_id, v_ag.id, 'restaurado',
     jsonb_build_object('por', 'dono', 'credito_reaplicado', v_ok),
     'dono', v_ator);

  return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
    'id', v_ag.id, 'status', 'agendado'),
    'credito_reaplicado', v_ok);
end $$;

-- ------------------------------------------------------------
-- 12) ESTORNO — passa a aceitar MENSALIDADE (pagamento sem
--     agendamento). RN3 mantida: estorno é definitivo. O histórico
--     de agendamento só existe para pagamento DE agendamento; na
--     mensalidade a trilha fica no próprio pagamento (estornado_em).
--     Estornar a mensalidade NÃO devolve a janela de créditos.
-- ------------------------------------------------------------
create or replace function public.painel_estornar_pagamento(
  p_pagamento_id uuid,
  p_motivo text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_ator uuid;
  v_pg   public.pagamentos%rowtype;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator := auth.uid();

  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  select * into v_pg from public.pagamentos
    where id = p_pagamento_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'pagamento_nao_encontrado');
  end if;

  if v_pg.estornado_em is not null then
    return jsonb_build_object('ok', false, 'erro', 'ja_estornado');
  end if;

  p_motivo := nullif(btrim(coalesce(p_motivo, '')), '');

  update public.pagamentos
     set estornado_em   = now(),
         estorno_motivo = left(p_motivo, 300)
   where id = v_pg.id;

  if v_pg.agendamento_id is not null then
    -- histórico imutável (RN3): evento 'pagamento' com acao 'estorno'
    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
    values
      (v_bar, v_pg.agendamento_id, 'pagamento',
       jsonb_build_object('acao', 'estorno',
                          'valor_centavos', v_pg.valor_centavos,
                          'forma', v_pg.forma,
                          'motivo', p_motivo),
       'dono', v_ator);
  end if;

  return jsonb_build_object('ok', true, 'pagamento', jsonb_build_object(
    'id', v_pg.id, 'agendamento_id', v_pg.agendamento_id,
    'valor_centavos', v_pg.valor_centavos, 'forma', v_pg.forma,
    'estornado_em', now(), 'estorno_motivo', p_motivo,
    'mensalidade', (v_pg.agendamento_id is null)));
end $$;

-- ------------------------------------------------------------
-- 13) CAIXA DO DIA — mesma assinatura; agora mostra MENSALIDADES
--     (pagamento sem agendamento) e marca itens do plano a zero.
--     Nenhuma dupla contagem: mensalidade entra uma vez em entradas;
--     itens do plano valem 0 e aparecem com observacao do plano.
-- ------------------------------------------------------------
create or replace function public.painel_caixa_do_dia(
  p_data date default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_fuso text;
  v_data date;
  v_pgs_tot    integer := 0;
  v_pdv_tot    integer := 0;
  v_entradas   integer := 0;
  v_forms      jsonb := '[]'::jsonb;
  v_pgs        jsonb := '[]'::jsonb;
  v_est_dia    jsonb := '[]'::jsonb;
  v_desp       jsonb := '[]'::jsonb;
  v_desp_tot   integer := 0;
  v_comis      jsonb := '[]'::jsonb;
  v_comis_tot  integer := 0;
  v_indef      jsonb := '[]'::jsonb;
  v_pdv        jsonb := '[]'::jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_data := coalesce(p_data, (now() at time zone v_fuso)::date);

  -- entradas do dia: pagamentos de agenda NÃO estornados + vendas PDV
  select coalesce(sum(p.valor_centavos), 0) into v_pgs_tot
    from public.pagamentos p
   where p.barbearia_id = v_bar
     and p.estornado_em is null
     and (p.recebido_em at time zone v_fuso)::date = v_data;

  select coalesce(sum(v.produtos_centavos + v.servicos_avulsos_centavos), 0) into v_pdv_tot
    from public.pdv_vendas v
   where v.barbearia_id = v_bar
     and (v.criado_em at time zone v_fuso)::date = v_data;

  v_entradas := v_pgs_tot + v_pdv_tot;

  -- recebido por forma: agenda + PDV na mesma lista
  select coalesce(jsonb_agg(to_jsonb(x) order by x.valor_centavos desc), '[]'::jsonb)
    into v_forms
    from (select f.forma,
                 sum(f.qtde)::int          as qtde,
                 sum(f.valor_centavos)::int as valor_centavos
            from (
              select p.forma,
                     count(*)::int              as qtde,
                     sum(p.valor_centavos)::int as valor_centavos
                from public.pagamentos p
               where p.barbearia_id = v_bar
                 and p.estornado_em is null
                 and (p.recebido_em at time zone v_fuso)::date = v_data
               group by p.forma
              union all
              select v.forma,
                     count(*)::int              as qtde,
                     sum(v.produtos_centavos + v.servicos_avulsos_centavos)::int as valor_centavos
                from public.pdv_vendas v
               where v.barbearia_id = v_bar
                 and (v.criado_em at time zone v_fuso)::date = v_data
               group by v.forma
            ) f
           group by f.forma) x;

  -- movimentos de agenda do dia + MENSALIDADES (agendamento vazio);
  -- itens do plano aparecem com valor 0 e a observacao do plano
  select coalesce(jsonb_agg(to_jsonb(x) order by x.recebido_em), '[]'::jsonb)
    into v_pgs
    from (select p.id, p.agendamento_id,
                 (p.agendamento_id is null) as eh_mensalidade,
                 p.valor_centavos, p.forma,
                 p.recebido_em, p.estornado_em, p.estorno_motivo,
                 p.observacao,
                 a.comissao_pct_snapshot,
                 round(p.valor_centavos * coalesce(a.comissao_pct_snapshot, 0)
                       / 100.0)::int as comissao_centavos,
                 coalesce(c1.nome, c2.nome) as cliente,
                 pr.nome as profissional,
                 s.nome  as servico
            from public.pagamentos p
            left join public.agendamentos a  on a.id  = p.agendamento_id
            left join public.clientes    c1  on c1.id = a.cliente_id
            left join public.clientes    c2  on c2.id = p.cliente_id
            left join public.profissionais pr on pr.id = a.profissional_id
            left join public.servicos s  on s.id  = a.servico_id
           where p.barbearia_id = v_bar
             and (p.recebido_em at time zone v_fuso)::date = v_data) x;

  -- VENDAS PDV do dia (com os itens de cada venda para o recibo)
  select coalesce(jsonb_agg(to_jsonb(x) order by x.criado_em), '[]'::jsonb)
    into v_pdv
    from (select v.id, v.total_centavos,
                 v.produtos_centavos, v.servicos_avulsos_centavos,
                 v.servicos_agendamento_centavos, v.forma,
                 v.criado_em, v.registrado_por, v.origem_papel,
                 v.agendamento_id, v.cliente_id,
                 c.nome as cliente,
                 (select coalesce(jsonb_agg(to_jsonb(i2) order by i2.nome_snapshot), '[]'::jsonb)
                    from (select i.nome_snapshot, i.qtd, i.total_centavos,
                                  (i.produto_id is not null) as eh_produto,
                                  (i.agendamento_id is not null) as via_agendamento
                             from public.pdv_venda_itens i
                            where i.venda_id = v.id) i2) as itens
            from public.pdv_vendas v
            left join public.clientes c on c.id = v.cliente_id
           where v.barbearia_id = v_bar
             and (v.criado_em at time zone v_fuso)::date = v_data) x;

  -- estornos feitos neste dia (agora também os de mensalidade)
  select coalesce(jsonb_agg(to_jsonb(x) order by x.estornado_em), '[]'::jsonb)
    into v_est_dia
    from (select p.id, p.agendamento_id,
                 (p.agendamento_id is null) as eh_mensalidade,
                 p.valor_centavos, p.forma,
                 p.recebido_em, p.estornado_em, p.estorno_motivo,
                 p.observacao,
                 coalesce(c1.nome, c2.nome) as cliente
            from public.pagamentos p
            left join public.agendamentos a on a.id = p.agendamento_id
            left join public.clientes    c1 on c1.id = a.cliente_id
            left join public.clientes    c2 on c2.id = p.cliente_id
           where p.barbearia_id = v_bar
             and p.estornado_em is not null
             and (p.estornado_em at time zone v_fuso)::date = v_data) x;

  -- despesas do dia
  select coalesce(jsonb_agg(to_jsonb(x) order by x.criado_em), '[]'::jsonb)
    into v_desp
    from (select d.id, d.data, d.descricao, d.categoria,
                 d.valor_centavos, d.criado_em
            from public.despesas d
           where d.barbearia_id = v_bar
             and d.data = v_data) x;
  select coalesce(sum(d.valor_centavos), 0) into v_desp_tot
    from public.despesas d
   where d.barbearia_id = v_bar and d.data = v_data;

  -- comissões: seguem sobre pagamentos de AGENDA (produto fica p/ depois)
  select coalesce(jsonb_agg(to_jsonb(x) order by x.comissao_centavos desc), '[]'::jsonb)
    into v_comis
    from (select pr.id   as profissional_id,
                 pr.nome as profissional,
                 count(*)::int as qtde,
                 sum(p.valor_centavos)::int as base_centavos,
                 sum(round(p.valor_centavos * a.comissao_pct_snapshot
                           / 100.0))::int as comissao_centavos
            from public.pagamentos p
            join public.agendamentos  a  on a.id  = p.agendamento_id
            left join public.profissionais pr on pr.id = a.profissional_id
           where p.barbearia_id = v_bar
             and p.estornado_em is null
             and a.comissao_pct_snapshot is not null
             and (p.recebido_em at time zone v_fuso)::date = v_data
           group by pr.id, pr.nome) x;

  select coalesce(sum(round(p.valor_centavos * a.comissao_pct_snapshot
                            / 100.0))::int, 0) into v_comis_tot
    from public.pagamentos p
    join public.agendamentos a on a.id = p.agendamento_id
   where p.barbearia_id = v_bar
     and p.estornado_em is null
     and a.comissao_pct_snapshot is not null
     and (p.recebido_em at time zone v_fuso)::date = v_data;

  -- comissão indefinida: só pagamentos DE agendamento sem comissão
  -- (a mensalidade não tem comissão por desenho — cap. 6.2)
  select coalesce(jsonb_agg(to_jsonb(x) order by x.recebido_em), '[]'::jsonb)
    into v_indef
    from (select p.agendamento_id, p.valor_centavos, p.forma,
                 p.recebido_em, p.observacao,
                 c.nome  as cliente,
                 pr.nome as profissional
            from public.pagamentos p
            join public.agendamentos  a  on a.id  = p.agendamento_id
            left join public.clientes c  on c.id  = a.cliente_id
            left join public.profissionais pr on pr.id = a.profissional_id
           where p.barbearia_id = v_bar
             and p.estornado_em is null
             and a.comissao_pct_snapshot is null
             and (p.recebido_em at time zone v_fuso)::date = v_data) x;

  return jsonb_build_object(
    'ok',   true,
    'data', v_data,
    'entradas', jsonb_build_object('total_centavos', v_entradas,
                                   'por_forma', v_forms),
    'despesas', jsonb_build_object('total_centavos', v_desp_tot,
                                   'itens', v_desp),
    'comissoes', jsonb_build_object('total_centavos', v_comis_tot,
                                    'por_profissional', v_comis,
                                    'indefinidas', v_indef),
    'pagamentos', v_pgs,
    'vendas_pdv', jsonb_build_object('total_centavos', v_pdv_tot,
                                     'itens', v_pdv),
    'estornos_no_dia', v_est_dia,
    'saldo_caixa_centavos', v_entradas - v_desp_tot);
end $$;

-- ------------------------------------------------------------
-- 14) QUEM PODE CHAMAR (mesma régua: revoke de public/anon explícito)
-- ------------------------------------------------------------
revoke all on function public.painel_planos_listar() from public, anon;
revoke all on function public.painel_plano_salvar(text, integer, jsonb, boolean, uuid, uuid) from public, anon;
revoke all on function public.painel_assinaturas_da_casa() from public, anon;
revoke all on function public.painel_assinatura_criar(uuid, uuid, integer) from public, anon;
revoke all on function public.painel_assinatura_cancelar(uuid, text) from public, anon;
revoke all on function public.painel_assinatura_cobrar(uuid, text) from public, anon;
revoke all on function public.painel_assinaturas_sino() from public, anon;
revoke all on function public.painel_credito_cliente(text, uuid, uuid) from public, anon;
revoke all on function public.painel_clientes_da_casa() from public, anon;

grant execute on function public.painel_planos_listar() to authenticated;
grant execute on function public.painel_plano_salvar(text, integer, jsonb, boolean, uuid, uuid) to authenticated;
grant execute on function public.painel_assinaturas_da_casa() to authenticated;
grant execute on function public.painel_assinatura_criar(uuid, uuid, integer) to authenticated;
grant execute on function public.painel_assinatura_cancelar(uuid, text) to authenticated;
grant execute on function public.painel_assinatura_cobrar(uuid, text) to authenticated;
grant execute on function public.painel_assinaturas_sino() to authenticated;
grant execute on function public.painel_credito_cliente(text, uuid, uuid) to authenticated;
grant execute on function public.painel_clientes_da_casa() to authenticated;

commit;

-- ============================================================
-- FIM — 25-assinaturas.sql
-- Notas de operação (docs/22):
--   • estorno de MENSALIDADE não devolve a janela de créditos;
--   • item 'por semana' concede qtd × 4 por janela mensal;
--   • consumo no SITE do cliente (selo na vitrine + cartão Meu plano)
--     é a ETAPA 2 do módulo — nada muda para o cliente hoje.
-- ============================================================
