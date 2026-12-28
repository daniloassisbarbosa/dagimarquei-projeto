-- ============================================================
-- DAGIMARQUEI — 23-estoque-pdv.sql
-- MÓDULO 1 — Estoque e venda de produtos (PDV) — Planejamento cap. 4
-- Decisões do dono (11/12/2026, cap. 13):
--   • venda com estoque zerado = ITEM BLOQUEADO com aviso claro
--     (o estoque nunca fica negativo — a venda inteira é recusada);
--   • caixa ao FUNCIONÁRIO = interruptor da casa, DESLIGADO por padrão;
--     mesmo ligado: fechamento do dia, estorno e despesa continuam
--     exclusivos do dono — o funcionário registra venda e recebe;
--   • cadastro de produtos pelo PARCEIRO no painel;
--   • comissão sobre produto vendido FORA da v1;
--   • nota fiscal FORA da v1 (cap. 13.2).
-- Regras do modelo de dados: dinheiro em centavos, barbearia_id em
-- todas as tabelas + RLS, servidor como autoridade, trilha imutável.
--
-- O que entra:
--   1) produtos + produto_movimentacoes + pdv_vendas + pdv_venda_itens
--   2) interruptor barbearias.caixa_funcionario_ligado (protegido)
--   3) RPCs: catálogo/movimentação, alerta de estoque mínimo,
--      pdv_finalizar_venda (transacional — tudo ou nada, RN1) e
--      painel_caixa_do_dia que passa a somar as vendas do PDV.
--   4) pagamento de atendimento incluído na venda = mesmo caminho de
--      sempre (tabela pagamentos) — nada duplica no fechamento.
-- ============================================================

begin;

-- ------------------------------------------------------------
-- 1) INTERRUPTOR DO CAIXA AO FUNCIONÁRIO (padrão: DESLIGADO)
-- ------------------------------------------------------------
alter table public.barbearias
  add column if not exists caixa_funcionario_ligado boolean not null default false;

-- só o DONO liga/desliga (funcionário não muda configuração da casa;
-- SQL Editor continua podendo — sem contexto de requisição)
create or replace function public.protege_caixa_funcionario()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.caixa_funcionario_ligado is not distinct from old.caixa_funcionario_ligado then
    return new;
  end if;
  if coalesce(current_setting('request.jwt.claims', true), '') = '' then
    return new;                                   -- SQL Editor do projeto
  end if;
  if public.usuario_painel_papel() = 'dono' then
    return new;                                   -- dono da casa
  end if;
  raise exception 'configuracao_protegida';
end $$;

drop trigger if exists trg_protege_caixa_funcionario on public.barbearias;
create trigger trg_protege_caixa_funcionario before update on public.barbearias
  for each row execute function public.protege_caixa_funcionario();

-- ------------------------------------------------------------
-- 2) TABELAS NOVAS
-- ------------------------------------------------------------
create table if not exists public.produtos (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  nome            text not null check (btrim(nome) <> ''),
  preco_centavos  integer not null check (preco_centavos >= 0),
  custo_centavos  integer check (custo_centavos is null or custo_centavos >= 0),
  estoque_qtd     integer not null default 0 check (estoque_qtd >= 0),   -- nunca negativo
  estoque_minimo  integer not null default 2 check (estoque_minimo >= 0),
  ativo           boolean not null default true,
  ordem_exibicao  integer not null default 0,
  criado_em       timestamptz not null default now(),
  atualizado_em   timestamptz not null default now()
);

create table if not exists public.produto_movimentacoes (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  produto_id      uuid not null references public.produtos(id) on delete cascade,
  tipo            text not null check (tipo in ('entrada','ajuste','perda','venda')),
  qtd             integer not null check (qtd <> 0),   -- + entra / − sai
  estoque_depois  integer not null check (estoque_depois >= 0),
  motivo          text,
  venda_id        uuid,                                 -- preenchido quando tipo='venda'
  origem          text not null check (origem in ('dono','funcionario','sistema')),
  ator_usuario_id uuid,
  criado_em       timestamptz not null default now()
);

create table if not exists public.pdv_vendas (
  id                           uuid primary key default gen_random_uuid(),
  barbearia_id                 uuid not null references public.barbearias(id) on delete cascade,
  agendamento_id               uuid references public.agendamentos(id),  -- venda no balcão pode não ter
  cliente_id                   uuid references public.clientes(id),
  profissional_id              uuid references public.profissionais(id),
  produtos_centavos            integer not null default 0 check (produtos_centavos >= 0),
  servicos_avulsos_centavos    integer not null default 0 check (servicos_avulsos_centavos >= 0),
  servicos_agendamento_centavos integer not null default 0 check (servicos_agendamento_centavos >= 0),
  total_centavos               integer not null check (total_centavos >= 0),
  forma                        text not null check (forma in ('dinheiro','pix','cartao','outro')),
  registrado_por               text not null,          -- rótulo legível no fechamento
  origem_papel                 text not null check (origem_papel in ('dono','funcionario')),
  ator_usuario_id              uuid,
  criado_em                    timestamptz not null default now(),
  check (total_centavos = produtos_centavos + servicos_avulsos_centavos
                            + servicos_agendamento_centavos)
);

create table if not exists public.pdv_venda_itens (
  id                  uuid primary key default gen_random_uuid(),
  barbearia_id        uuid not null references public.barbearias(id) on delete cascade,
  venda_id            uuid not null references public.pdv_vendas(id) on delete cascade,
  produto_id          uuid references public.produtos(id),   -- null = item de serviço
  servico_id          uuid references public.servicos(id),   -- null = item de produto
  agendamento_id      uuid references public.agendamentos(id), -- serviço vindo de atendimento
  nome_snapshot       text not null,
  qtd                 integer not null check (qtd > 0),
  preco_unit_centavos integer not null check (preco_unit_centavos >= 0),
  total_centavos      integer not null check (total_centavos >= 0),
  check ((produto_id is null) <> (servico_id is null))       -- exatamente um dos dois
);

create index if not exists idx_produtos_casa     on public.produtos (barbearia_id, ativo, ordem_exibicao);
create index if not exists idx_mov_produto       on public.produto_movimentacoes (produto_id, criado_em);
create index if not exists idx_pdv_vendas_casa   on public.pdv_vendas (barbearia_id, criado_em);
create index if not exists idx_pdv_itens_venda   on public.pdv_venda_itens (venda_id);

drop trigger if exists trg_produtos_atualizado on public.produtos;
create trigger trg_produtos_atualizado before update on public.produtos
  for each row execute function public.set_atualizado_em();

-- RLS: mesmo padrão das demais tabelas da casa
alter table public.produtos              enable row level security;
alter table public.produto_movimentacoes enable row level security;
alter table public.pdv_vendas            enable row level security;
alter table public.pdv_venda_itens       enable row level security;

do $$
declare t text;
begin
  foreach t in array array[
    'produtos','produto_movimentacoes','pdv_vendas','pdv_venda_itens'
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
create trigger trg_contrato_produtos       before insert or update or delete on public.produtos
  for each row execute function public.trava_contrato();
create trigger trg_contrato_pdv_vendas     before insert or update or delete on public.pdv_vendas
  for each row execute function public.trava_contrato();
create trigger trg_contrato_pdv_venda_itens before insert or delete on public.pdv_venda_itens
  for each row execute function public.trava_contrato();
create trigger trg_contrato_mov_estoque    before insert or update or delete on public.produto_movimentacoes
  for each row execute function public.trava_contrato();

-- ------------------------------------------------------------
-- 3) RPCs — CATÁLOGO E ESTOQUE
-- ------------------------------------------------------------
-- 3a) Lista de produtos da casa (dono E funcionário — o PDV precisa ver)
create or replace function public.painel_produtos_da_casa(
  p_so_ativos boolean default true
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.usuario_barbearia_id() is null
    then jsonb_build_object('ok', false, 'erro', 'nao_autenticado')
    else jsonb_build_object('ok', true, 'produtos',
      coalesce(jsonb_agg(to_jsonb(x) order by x.ordem_exibicao, x.nome), '[]'::jsonb))
    end
  from (
    select p.id, p.nome, p.preco_centavos, p.custo_centavos,
           p.estoque_qtd, p.estoque_minimo, p.ativo, p.ordem_exibicao,
           (p.ativo and p.estoque_qtd <= p.estoque_minimo) as alerta_minimo
      from public.produtos p
     where p.barbearia_id = public.usuario_barbearia_id()
       and (not p_so_ativos or p.ativo)
  ) x;
$$;

-- 3b) Salvar produto (criar/editar) — SÓ DONO (decisão cap. 13.5)
create or replace function public.painel_salvar_produto(
  p_nome            text,
  p_preco_centavos  integer,
  p_custo_centavos  integer default null,
  p_estoque_minimo  integer default 2,
  p_estoque_inicial integer default null,   -- só no CRIAR: entrada inicial
  p_ativo           boolean default true,
  p_id              uuid default null       -- presente = editar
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
  v_ator  uuid;
  v_id    uuid;
  v_nome  text;
  v_inic  integer;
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
  v_ator := auth.uid();

  v_nome := btrim(coalesce(p_nome, ''));
  if v_nome = '' or char_length(v_nome) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  if p_preco_centavos is null or p_preco_centavos < 0 then
    return jsonb_build_object('ok', false, 'erro', 'preco_invalido');
  end if;
  if coalesce(p_estoque_minimo, 0) < 0 or p_estoque_minimo > 999 then
    return jsonb_build_object('ok', false, 'erro', 'minimo_invalido');
  end if;
  if p_custo_centavos is not null and p_custo_centavos < 0 then
    return jsonb_build_object('ok', false, 'erro', 'custo_invalido');
  end if;

  -- nome repetido na mesma casa (mesma grafia, ignorando caixa)?
  if p_id is null or p_id is distinct from (
      select id from public.produtos
       where barbearia_id = v_bar
         and lower(btrim(nome)) = lower(v_nome)
       limit 1) then
    if exists (select 1 from public.produtos
                where barbearia_id = v_bar
                  and lower(btrim(nome)) = lower(v_nome)
                  and (p_id is null or id <> p_id)) then
      return jsonb_build_object('ok', false, 'erro', 'nome_repetido');
    end if;
  end if;

  if p_id is null then
    -- CRIAR — estoque inicial entra como movimentação de ENTRADA
    v_inic := coalesce(p_estoque_inicial, 0);
    if v_inic < 0 or v_inic > 9999 then
      return jsonb_build_object('ok', false, 'erro', 'estoque_invalido');
    end if;
    insert into public.produtos
      (barbearia_id, nome, preco_centavos, custo_centavos,
       estoque_qtd, estoque_minimo, ativo)
    values
      (v_bar, v_nome, p_preco_centavos, p_custo_centavos,
       v_inic, coalesce(p_estoque_minimo, 2), coalesce(p_ativo, true))
    returning id into v_id;
    if v_inic > 0 then
      insert into public.produto_movimentacoes
        (barbearia_id, produto_id, tipo, qtd, estoque_depois,
         motivo, origem, ator_usuario_id)
      values
        (v_bar, v_id, 'entrada', v_inic, v_inic,
         'Estoque inicial do cadastro', 'dono', v_ator);
    end if;
    return jsonb_build_object('ok', true, 'produto_id', v_id, 'criado', true);
  else
    -- EDITAR — estoque atual NÃO muda aqui (só por movimentação)
    update public.produtos
       set nome            = v_nome,
           preco_centavos  = p_preco_centavos,
           custo_centavos  = p_custo_centavos,
           estoque_minimo  = coalesce(p_estoque_minimo, estoque_minimo),
           ativo           = coalesce(p_ativo, ativo)
     where id = p_id and barbearia_id = v_bar;
    if not found then
      return jsonb_build_object('ok', false, 'erro', 'produto_nao_encontrado');
    end if;
    return jsonb_build_object('ok', true, 'produto_id', p_id, 'criado', false);
  end if;
end $$;

-- 3c) Movimentar estoque (entrada / ajuste / perda) — SÓ DONO
create or replace function public.painel_movimentar_estoque(
  p_produto_id uuid,
  p_tipo       text,
  p_qtd        integer,
  p_motivo     text default null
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
  v_ator  uuid;
  v_prod  public.produtos%rowtype;
  v_depois integer;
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
  v_ator := auth.uid();

  if p_tipo not in ('entrada','ajuste','perda') then
    return jsonb_build_object('ok', false, 'erro', 'tipo_invalido');
  end if;
  if p_qtd is null or p_qtd = 0 or p_qtd > 9999 then
    return jsonb_build_object('ok', false, 'erro', 'qtd_invalida');
  end if;

  select * into v_prod from public.produtos
    where id = p_produto_id and barbearia_id = v_bar
    for update;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'produto_nao_encontrado');
  end if;

  v_depois := case
    when p_tipo = 'entrada' then v_prod.estoque_qtd + p_qtd        -- p_qtd > 0
    when p_tipo = 'perda'   then v_prod.estoque_qtd - p_qtd        -- p_qtd > 0
    else                            v_prod.estoque_qtd + p_qtd     -- ajuste: delta (±)
  end;
  if p_tipo in ('entrada','perda') and p_qtd < 0 then
    return jsonb_build_object('ok', false, 'erro', 'qtd_invalida');
  end if;
  if v_depois < 0 then
    return jsonb_build_object('ok', false, 'erro', 'estoque_insuficiente',
      'produto', v_prod.nome, 'estoque_atual', v_prod.estoque_qtd);
  end if;

  update public.produtos set estoque_qtd = v_depois where id = v_prod.id;
  insert into public.produto_movimentacoes
    (barbearia_id, produto_id, tipo, qtd, estoque_depois, motivo,
     origem, ator_usuario_id)
  values
    (v_bar, v_prod.id, p_tipo,
     case when p_tipo = 'perda' then -p_qtd else p_qtd end,
     v_depois, nullif(btrim(coalesce(p_motivo, '')), ''), v_papel, v_ator);

  return jsonb_build_object('ok', true, 'estoque_qtd', v_depois,
    'alerta_minimo', (v_prod.ativo and v_depois <= v_prod.estoque_minimo));
end $$;

-- 3d) Produtos no estoque mínimo (seção do sino)
create or replace function public.painel_produtos_em_alerta()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.usuario_barbearia_id() is null
    then jsonb_build_object('ok', false, 'erro', 'nao_autenticado')
    else jsonb_build_object('ok', true, 'alertas',
      coalesce(jsonb_agg(to_jsonb(x) order by x.estoque_qtd, x.nome), '[]'::jsonb))
    end
  from (
    select p.id, p.nome, p.estoque_qtd, p.estoque_minimo
      from public.produtos p
     where p.barbearia_id = public.usuario_barbearia_id()
       and p.ativo
       and p.estoque_qtd <= p.estoque_minimo
  ) x;
$$;

-- ------------------------------------------------------------
-- 4) RPCs — INTERRUPTOR DO CAIXA AO FUNCIONÁRIO
-- ------------------------------------------------------------
create or replace function public.painel_config_casa_obter()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case when public.usuario_barbearia_id() is null
    then jsonb_build_object('ok', false, 'erro', 'nao_autenticado')
    else jsonb_build_object('ok', true, 'caixa_funcionario_ligado',
           (select b.caixa_funcionario_ligado
              from public.barbearias b
             where b.id = public.usuario_barbearia_id()))
    end;
$$;

create or replace function public.painel_config_casa_salvar(
  p_caixa_funcionario_ligado boolean
)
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
  if coalesce(public.usuario_painel_papel(), '') <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'so_dono');
  end if;
  update public.barbearias
     set caixa_funcionario_ligado = coalesce(p_caixa_funcionario_ligado, false)
   where id = v_bar;
  return jsonb_build_object('ok', true,
    'caixa_funcionario_ligado', coalesce(p_caixa_funcionario_ligado, false));
end $$;

-- ------------------------------------------------------------
-- 5) RPC TRANSACIONAL — PDV: FINALIZAR VENDA (RN1: tudo ou nada)
--    p_itens: [{"tipo":"produto","id":"<uuid>","qtd":2},
--              {"tipo":"servico","id":"<uuid>","qtd":1}, ...]
--    Serviço de ATENDIMENTO entra por p_agendamento_id (1 por venda):
--    cai na tabela pagamentos igual ao + Pagamento de sempre — o
--    fechamento, as comissões e a agenda seguem uma fonte só.
--    Estoque insuficiente = venda INTEIRA recusada com o nome do item.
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
  -- (ordenados por id: ordem constante evita deadlock entre caixas)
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
        -- DECISÃO DO DONO: estoque zerado BLOQUEIA o item com aviso claro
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
  v_serv_agd := coalesce(v_ag.preco_centavos_snapshot, 0);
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
    v_qtd  := (v_item->>'qtd')::int;
    v_pid  := (v_item->>'id')::uuid;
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
      -- aviso discreto de efeito no inventário (cap. 4.1)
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
      (barbearia_id, agendamento_id, valor_centavos, forma,
       registrado_por, observacao)
    values
      (v_bar, v_ag.id, v_serv_agd, p_forma, v_autor, 'Venda no PDV')
    returning id into v_pg_id;
    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
    values
      (v_bar, v_ag.id, 'pagamento',
       jsonb_build_object('valor_centavos', v_serv_agd, 'forma', p_forma,
                          'via', 'pdv'),
       v_papel, v_ator);
  end if;

  return jsonb_build_object('ok', true, 'venda', jsonb_build_object(
      'id', v_venda,
      'total_centavos', v_prod_tot + v_serv_avu + v_serv_agd,
      'produtos_centavos', v_prod_tot,
      'servicos_avulsos_centavos', v_serv_avu,
      'servicos_agendamento_centavos', v_serv_agd,
      'forma', p_forma, 'registrado_por', v_autor),
    'agendamento_id', p_agendamento_id,
    'pagamento_agendamento_id', v_pg_id,
    'avisos_estoque', v_avisos);
end $$;

-- ------------------------------------------------------------
-- 6) CAIXA DO DIA — VERSÃO NOVA que soma o PDV
--    (mesma assinatura de sempre: o painel nem percebe a troca)
--    ARITMÉTICA SEM DUPLA CONTAGEM: o serviço do ATENDIMENTO
--    incluído numa venda entra pelo caminho de sempre (tabela
--    pagamentos — com comissão e tudo); o balcão do PDV soma apenas
--    PRODUTOS + SERVIÇOS AVULSOS. O total_centavos da venda segue
--    completo (recibo); a parte do atendimento fica marcada na coluna
--    servicos_agendamento_centavos.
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

  -- movimentos de agenda do dia (igual antes)
  select coalesce(jsonb_agg(to_jsonb(x) order by x.recebido_em), '[]'::jsonb)
    into v_pgs
    from (select p.id, p.agendamento_id, p.valor_centavos, p.forma,
                 p.recebido_em, p.estornado_em, p.estorno_motivo,
                 a.comissao_pct_snapshot,
                 round(p.valor_centavos * coalesce(a.comissao_pct_snapshot, 0)
                       / 100.0)::int as comissao_centavos,
                 c.nome  as cliente,
                 pr.nome as profissional,
                 s.nome  as servico
            from public.pagamentos p
            join public.agendamentos  a  on a.id  = p.agendamento_id
            left join public.clientes c  on c.id  = a.cliente_id
            left join public.profissionais pr on pr.id = a.profissional_id
            left join public.servicos s  on s.id  = a.servico_id
           where p.barbearia_id = v_bar
             and (p.recebido_em at time zone v_fuso)::date = v_data) x;

  -- VENDAS PDV do dia (com os itens de cada venda para o recibo;
  -- total da venda é completo — a parte do atendimento conta no
  -- caixa via pagamentos, marcada por servicos_agendamento_centavos)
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

  -- estornos feitos neste dia
  select coalesce(jsonb_agg(to_jsonb(x) order by x.estornado_em), '[]'::jsonb)
    into v_est_dia
    from (select p.id, p.agendamento_id, p.valor_centavos, p.forma,
                 p.recebido_em, p.estornado_em, p.estorno_motivo,
                 c.nome as cliente
            from public.pagamentos p
            join public.agendamentos  a on a.id = p.agendamento_id
            left join public.clientes c on c.id = a.cliente_id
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

  select coalesce(jsonb_agg(to_jsonb(x) order by x.recebido_em), '[]'::jsonb)
    into v_indef
    from (select p.agendamento_id, p.valor_centavos, p.forma,
                 p.recebido_em,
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
-- 7) QUEM PODE CHAMAR: só autenticados da casa (RPCs do painel)
-- ------------------------------------------------------------
revoke all on function public.painel_produtos_da_casa(boolean)              from public, anon;
revoke all on function public.painel_salvar_produto(text, integer, integer, integer, integer, boolean, uuid) from public, anon;
revoke all on function public.painel_movimentar_estoque(uuid, text, integer, text) from public, anon;
revoke all on function public.painel_produtos_em_alerta()                   from public, anon;
revoke all on function public.painel_config_casa_obter()                    from public, anon;
revoke all on function public.painel_config_casa_salvar(boolean)            from public, anon;
revoke all on function public.pdv_finalizar_venda(jsonb, text, uuid, uuid)  from public, anon;
revoke all on function public.painel_caixa_do_dia(date)                     from public, anon;

grant execute on function public.painel_produtos_da_casa(boolean)              to authenticated;
grant execute on function public.painel_salvar_produto(text, integer, integer, integer, integer, boolean, uuid) to authenticated;
grant execute on function public.painel_movimentar_estoque(uuid, text, integer, text) to authenticated;
grant execute on function public.painel_produtos_em_alerta()                   to authenticated;
grant execute on function public.painel_config_casa_obter()                    to authenticated;
grant execute on function public.painel_config_casa_salvar(boolean)            to authenticated;
grant execute on function public.pdv_finalizar_venda(jsonb, text, uuid, uuid)  to authenticated;
grant execute on function public.painel_caixa_do_dia(date)                     to authenticated;

commit;

-- ============================================================
-- Como testar rápido (SQL Editor, logado não é possível — use o
-- painel; abaixo é só estrutura):
--   select * from public.produtos limit 5;
-- ============================================================
