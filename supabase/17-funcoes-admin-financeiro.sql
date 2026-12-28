-- ============================================================
-- DAGIMARQUEI — 17-funcoes-admin-financeiro.sql
-- Fase 5 · etapa C: FINANCEIRO DA PLATAFORMA (mensalidades dos
-- parceiros) + RESUMO POR PARCEIRO — pedidos do dono em 20/11/2026
-- ("na pagina admin, podia ter uma parte para controlar o financeiro,
-- gerenciar as mensalidades dos parceiros… resumo por parceiro,
-- quantos agendamentos, quantos clientes, alguns relatórios").
--
-- Decisões aprovadas pelo dono (20/11/2026):
--   1. Mensalidade anotada À MÃO (o dinheiro chega por Pix/transferência
--      fora do sistema — NADA de cobrança online agora).
--   2. Mensalidade atrasada NÃO bloqueia a casa sozinha — o admin
--      bloqueia à mão na aba Estabelecimentos.
--
-- O que este arquivo entrega:
--
--   1) barbearias ganha mensalidade_valor_centavos + mensalidade_dia
--      (dia 1 a 28, para não depender do tamanho do mês).
--   2) tabela MENSALIDADES — uma linha por barbearia × mês
--      (pendente / pago / cancelado), trancada como as demais
--      (RLS ligada, ninguém lê direto pela API).
--   3) Funções (todas security definer + admin_guard + admin_log):
--      admin_financeiro_salvar_mensalidade(slug, centavos, dia)
--      admin_financeiro_gerar_mes(ano, mes)          — idempotente
--      admin_financeiro_marcar_pago(id, forma, data, obs)
--      admin_financeiro_reabrir(id)
--      admin_financeiro_do_mes(ano, mes)             — a tela do mês
--      admin_resumo_parceiro(slug)                   — números da casa
--
-- Regras:
--   • "Atrasada" é calculada na leitura (pendente e vencido) — nada
--     é reclassificado por baixo; o histórico do mês é sempre fiel.
--   • gerar_mes só cria para casas ATIVAS com mensalidade > 0 e dia
--     definido; rodar de novo NÃO duplica (chave barbearia × mês).
--   • resumo_parceiro devolve SÓ NÚMEROS agregados — nenhum dado
--     pessoal de cliente sai daqui (LGPD/D2.6).
--
-- Ordem: rodar DEPOIS do 09 e do 16 (usa admin_guard).
-- Idempotente: pode rodar mais de uma vez.
-- ============================================================

-- ------------------------------------------------------------
-- 1) MENSALIDADE NAS BARBEARIAS
-- ------------------------------------------------------------
alter table public.barbearias
  add column if not exists mensalidade_valor_centavos integer;
alter table public.barbearias
  add column if not exists mensalidade_dia smallint;

alter table public.barbearias drop constraint if exists mensalidade_dia_valido;
alter table public.barbearias
  add constraint mensalidade_dia_valido
  check (mensalidade_dia is null or mensalidade_dia between 1 and 28);

alter table public.barbearias drop constraint if exists mensalidade_valor_valido;
alter table public.barbearias
  add constraint mensalidade_valor_valido
  check (mensalidade_valor_centavos is null or mensalidade_valor_centavos >= 0);

-- ------------------------------------------------------------
-- 2) TABELA DAS COBRANÇAS DO MÊS (só o servidor acessa)
-- ------------------------------------------------------------
create table if not exists public.mensalidades (
  id             uuid primary key default gen_random_uuid(),
  barbearia_id   uuid not null references public.barbearias(id) on delete cascade,
  ano            integer not null check (ano between 2020 and 2100),
  mes            integer not null check (mes between 1 and 12),
  valor_centavos integer not null check (valor_centavos >= 0),
  status         text not null default 'pendente'
                 check (status in ('pendente','pago','cancelado')),
  forma          text check (forma is null or forma in
                 ('dinheiro','pix','cartao','transferencia','outro')),
  pago_em        date,
  observacao     text,
  criado_em      timestamptz not null default now(),
  atualizado_em  timestamptz not null default now(),
  unique (barbearia_id, ano, mes)
);
alter table public.mensalidades enable row level security;
revoke all on public.mensalidades from anon, authenticated;
create index if not exists idx_mensalidades_mes
  on public.mensalidades (ano, mes);

-- ------------------------------------------------------------
-- 3) DEFINIR / TIRAR A MENSALIDADE DE UMA CASA
--    p_valor_centavos null = REMOVER a mensalidade da casa.
--    p_dia null = sem dia de vencimento (nunca marca atrasada).
-- ------------------------------------------------------------
create or replace function public.admin_financeiro_salvar_mensalidade(
  p_slug           text,
  p_valor_centavos integer default null,
  p_dia            integer default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_g     jsonb;
  v_admin uuid;
  v_bar   public.barbearias%rowtype;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  select * into v_bar from public.barbearias
    where slug = lower(btrim(coalesce(p_slug, '')));
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  if p_valor_centavos is not null then
    if p_valor_centavos < 0 or p_valor_centavos > 1000000000 then
      return jsonb_build_object('ok', false, 'erro', 'valor_invalido');
    end if;
  end if;
  if p_dia is not null and (p_dia < 1 or p_dia > 28) then
    return jsonb_build_object('ok', false, 'erro', 'dia_invalido');
  end if;

  update public.barbearias
     set mensalidade_valor_centavos = p_valor_centavos,
         mensalidade_dia            = p_dia
   where id = v_bar.id;

  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'fin_mensalidade',
          jsonb_build_object('slug', v_bar.slug,
                             'valor_centavos', p_valor_centavos,
                             'dia', p_dia));

  return jsonb_build_object('ok', true, 'barbearia', jsonb_build_object(
    'slug', v_bar.slug, 'nome', v_bar.nome,
    'mensalidade_valor_centavos', p_valor_centavos,
    'mensalidade_dia', p_dia));
end $$;

-- ------------------------------------------------------------
-- 4) GERAR AS COBRANÇAS DO MÊS (idempotente)
--    Casas ATIVAS com mensalidade > 0 e dia definido ganham a linha
--    "pendente" do mês; quem já tem linha no mês não é tocado.
-- ------------------------------------------------------------
create or replace function public.admin_financeiro_gerar_mes(
  p_ano integer,
  p_mes integer
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_g       jsonb;
  v_admin   uuid;
  v_criadas integer := 0;
  v_ja      integer := 0;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  if p_ano is null or p_ano < 2020 or p_ano > 2100
     or p_mes is null or p_mes < 1 or p_mes > 12 then
    return jsonb_build_object('ok', false, 'erro', 'mes_invalido');
  end if;

  with novas as (
    insert into public.mensalidades (barbearia_id, ano, mes, valor_centavos)
    select b.id, p_ano, p_mes, b.mensalidade_valor_centavos
      from public.barbearias b
     where b.ativo
       and b.contrato_status = 'ativo'
       and b.mensalidade_valor_centavos > 0
       and b.mensalidade_dia is not null
    on conflict (barbearia_id, ano, mes) do nothing
    returning 1
  )
  select count(*) into v_criadas from novas;

  select count(*) into v_ja
    from public.barbearias b
    join public.mensalidades m on m.barbearia_id = b.id
   where b.ativo and b.contrato_status = 'ativo'
     and b.mensalidade_valor_centavos > 0 and b.mensalidade_dia is not null
     and m.ano = p_ano and m.mes = p_mes;

  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'fin_gerar_mes',
          jsonb_build_object('ano', p_ano, 'mes', p_mes,
                             'criadas', v_criadas, 'ja_existiam', v_ja));

  return jsonb_build_object('ok', true, 'criadas', v_criadas, 'ja_existiam', v_ja,
    'ano', p_ano, 'mes', p_mes);
end $$;

-- ------------------------------------------------------------
-- 5) MARCAR COMO PAGO (anotação manual — decisão 1)
-- ------------------------------------------------------------
create or replace function public.admin_financeiro_marcar_pago(
  p_mensalidade_id uuid,
  p_forma          text,
  p_data           date default null,
  p_observacao     text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_g     jsonb;
  v_admin uuid;
  v_m     public.mensalidades%rowtype;
  v_bar   public.barbearias%rowtype;
  v_data  date;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  if btrim(coalesce(p_forma, '')) not in ('dinheiro','pix','cartao','transferencia','outro') then
    return jsonb_build_object('ok', false, 'erro', 'forma_invalida');
  end if;

  select * into v_m from public.mensalidades where id = p_mensalidade_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'mensalidade_nao_encontrada');
  end if;
  if v_m.status = 'pago' then
    return jsonb_build_object('ok', false, 'erro', 'ja_pago');
  end if;
  if v_m.status <> 'pendente' then
    return jsonb_build_object('ok', false, 'erro', 'estado_invalido');
  end if;

  v_data := coalesce(p_data, (now() at time zone 'America/Sao_Paulo')::date);

  update public.mensalidades
     set status       = 'pago',
         forma        = btrim(p_forma),
         pago_em      = v_data,
         observacao   = nullif(left(btrim(coalesce(p_observacao, '')), 300), ''),
         atualizado_em = now()
   where id = v_m.id;

  select * into v_bar from public.barbearias where id = v_m.barbearia_id;

  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'fin_marcar_pago',
          jsonb_build_object('slug', v_bar.slug, 'ano', v_m.ano, 'mes', v_m.mes,
                             'valor_centavos', v_m.valor_centavos,
                             'forma', v_m.forma, 'pago_em', v_data));

  return jsonb_build_object('ok', true, 'cobranca', jsonb_build_object(
    'id', v_m.id, 'ano', v_m.ano, 'mes', v_m.mes,
    'valor_centavos', v_m.valor_centavos,
    'status', 'pago', 'forma', v_m.forma, 'pago_em', v_data));
end $$;

-- ------------------------------------------------------------
-- 6) REABRIR (marcou pago por engano)
-- ------------------------------------------------------------
create or replace function public.admin_financeiro_reabrir(
  p_mensalidade_id uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_g     jsonb;
  v_admin uuid;
  v_m     public.mensalidades%rowtype;
  v_bar   public.barbearias%rowtype;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  select * into v_m from public.mensalidades where id = p_mensalidade_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'mensalidade_nao_encontrada');
  end if;
  if v_m.status <> 'pago' then
    return jsonb_build_object('ok', false, 'erro', 'nao_pago');
  end if;

  update public.mensalidades
     set status = 'pendente', forma = null, pago_em = null,
         observacao = null, atualizado_em = now()
   where id = v_m.id;

  select * into v_bar from public.barbearias where id = v_m.barbearia_id;

  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'fin_reabrir',
          jsonb_build_object('slug', v_bar.slug, 'ano', v_m.ano, 'mes', v_m.mes));

  return jsonb_build_object('ok', true);
end $$;

-- ------------------------------------------------------------
-- 7) A TELA DO MÊS — cards + lista por casa
--    estado por casa: pago / atrasada / pendente / nao_gerada /
--    sem_mensalidade (valor não definido)
-- ------------------------------------------------------------
create or replace function public.admin_financeiro_do_mes(
  p_ano integer default null,
  p_mes integer default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_g       jsonb;
  v_ano     integer;
  v_mes     integer;
  v_hoje    date;
  v_total   integer := 0;
  v_receb   integer := 0;
  v_pend    integer := 0;
  v_atras   integer := 0;
  v_lista   jsonb := '[]'::jsonb;
  r         record;
  v_venc    date;
  v_estado  text;
  v_atrasada boolean;
  v_rank    integer;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;

  v_hoje := (now() at time zone 'America/Sao_Paulo')::date;
  v_ano  := coalesce(p_ano, extract(year from v_hoje)::int);
  v_mes  := coalesce(p_mes, extract(month from v_hoje)::int);
  if v_ano < 2020 or v_ano > 2100 or v_mes < 1 or v_mes > 12 then
    return jsonb_build_object('ok', false, 'erro', 'mes_invalido');
  end if;

  for r in
    select b.id, b.nome, b.slug, b.contrato_status, b.contrato_validade,
           b.mensalidade_valor_centavos, b.mensalidade_dia,
           public.barbearia_operante(b.id) as operante,
           m.id as cob_id, m.status as cob_status, m.forma as cob_forma,
           m.pago_em as cob_pago_em, m.observacao as cob_obs,
           m.valor_centavos as cob_valor
      from public.barbearias b
      left join public.mensalidades m
             on m.barbearia_id = b.id and m.ano = v_ano and m.mes = v_mes
     where b.ativo
     order by b.nome
  loop
    v_estado  := null;
    v_atrasada := false;
    v_venc := case when r.mensalidade_dia is not null
                   then make_date(v_ano, v_mes, r.mensalidade_dia) end;

    if r.mensalidade_valor_centavos is null then
      v_estado := 'sem_mensalidade';
    elsif r.cob_id is null then
      v_estado := 'nao_gerada';
    elsif r.cob_status = 'pago' then
      v_estado := 'pago';
    else
      if r.mensalidade_dia is not null and v_venc < v_hoje then
        v_estado := 'atrasada'; v_atrasada := true;
      else
        v_estado := 'pendente';
      end if;
    end if;

    v_rank := case v_estado when 'atrasada' then 0 when 'pendente' then 1
                            when 'nao_gerada' then 2 when 'sem_mensalidade' then 3
                            else 4 end;

    v_lista := v_lista || jsonb_build_object(
      'barbearia_id', r.id, 'nome', r.nome, 'slug', r.slug,
      'contrato_status', r.contrato_status,
      'contrato_validade', to_char(r.contrato_validade, 'YYYY-MM-DD'),
      'operante', r.operante,
      'mensalidade_valor_centavos', r.mensalidade_valor_centavos,
      'mensalidade_dia', r.mensalidade_dia,
      'estado', v_estado,
      'atrasada', v_atrasada,
      'vencimento', to_char(v_venc, 'YYYY-MM-DD'),
      'cobranca', case when r.cob_id is null then null else jsonb_build_object(
        'id', r.cob_id, 'status', r.cob_status, 'forma', r.cob_forma,
        'pago_em', to_char(r.cob_pago_em, 'YYYY-MM-DD'),
        'observacao', r.cob_obs,
        'valor_centavos', r.cob_valor) end,
      'ordem', v_rank);

    if r.cob_id is not null then
      v_total := v_total + r.cob_valor;
      if r.cob_status = 'pago' then
        v_receb := v_receb + r.cob_valor;
      elsif v_atrasada then
        v_atras := v_atras + r.cob_valor;
      else
        v_pend := v_pend + r.cob_valor;
      end if;
    end if;
  end loop;

  return jsonb_build_object('ok', true, 'ano', v_ano, 'mes', v_mes,
    'hoje', to_char(v_hoje, 'YYYY-MM-DD'),
    'cards', jsonb_build_object(
      'total_centavos', v_total, 'recebido_centavos', v_receb,
      'pendente_centavos', v_pend, 'atrasado_centavos', v_atras),
    'parceiros', v_lista);
end $$;

-- ------------------------------------------------------------
-- 8) RESUMO POR PARCEIRO — só números agregados (LGPD/D2.6)
--    "Mês" = mês corrente NO FUSO da casa.
-- ------------------------------------------------------------
create or replace function public.admin_resumo_parceiro(
  p_slug text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_g       jsonb;
  v_bar     public.barbearias%rowtype;
  v_fuso    text;
  v_hoje    date;
  v_ano     integer;
  v_mes     integer;
  v_de      timestamptz;
  v_ate     timestamptz;
  v_ag_tot  integer; v_ag_at  integer; v_ag_can integer;
  v_ag_mes  integer; v_at_mes  integer; v_can_mes integer;
  v_ultimo  timestamptz;
  v_rec_mes integer; v_rec_tot integer;
  v_cli_tot integer; v_cli_mes integer;
  v_srv     integer; v_pro     integer;
  v_mens    record;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;

  select * into v_bar from public.barbearias
    where slug = lower(btrim(coalesce(p_slug, '')));
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  v_fuso := v_bar.fuso;
  v_hoje := (now() at time zone v_fuso)::date;
  v_ano  := extract(year from v_hoje)::int;
  v_mes  := extract(month from v_hoje)::int;
  v_de   := make_date(v_ano, v_mes, 1)::timestamp at time zone v_fuso;
  v_ate  := (make_date(v_ano, v_mes, 1) + interval '1 month')::timestamp at time zone v_fuso;

  select count(*)::int,
         count(*) filter (where atendido_em is not null)::int,
         count(*) filter (where status = 'cancelado')::int,
         count(*) filter (where inicio >= v_de and inicio < v_ate)::int,
         count(*) filter (where atendido_em is not null and inicio >= v_de and inicio < v_ate)::int,
         count(*) filter (where status = 'cancelado' and inicio >= v_de and inicio < v_ate)::int,
         max(inicio)
    into v_ag_tot, v_ag_at, v_ag_can, v_ag_mes, v_at_mes, v_can_mes, v_ultimo
    from public.agendamentos a where a.barbearia_id = v_bar.id;

  select coalesce(sum(p.valor_centavos) filter (where p.estornado_em is null
              and (p.recebido_em at time zone v_fuso)::date between
                  make_date(v_ano, v_mes, 1) and
                  (make_date(v_ano, v_mes, 1) + interval '1 month' - interval '1 day')::date), 0)::int,
         coalesce(sum(p.valor_centavos) filter (where p.estornado_em is null), 0)::int
    into v_rec_mes, v_rec_tot
    from public.pagamentos p where p.barbearia_id = v_bar.id;

  select count(*)::int,
         count(*) filter (where criado_em >= v_de and criado_em < v_ate)::int
    into v_cli_tot, v_cli_mes
    from public.clientes c where c.barbearia_id = v_bar.id;

  select count(*) filter (where ativo)::int into v_srv from public.servicos s
    where s.barbearia_id = v_bar.id;
  select count(*) filter (where ativo)::int into v_pro from public.profissionais pr
    where pr.barbearia_id = v_bar.id;

  select m.status, m.forma, m.valor_centavos,
         to_char(m.pago_em, 'YYYY-MM-DD') as pago_em
    into v_mens
    from public.mensalidades m
   where m.barbearia_id = v_bar.id and m.ano = v_ano and m.mes = v_mes;

  return jsonb_build_object('ok', true,
    'barbearia', jsonb_build_object(
      'nome', v_bar.nome, 'slug', v_bar.slug,
      'criado_em', to_char(v_bar.criado_em, 'YYYY-MM-DD'),
      'contrato_status', v_bar.contrato_status,
      'contrato_validade', to_char(v_bar.contrato_validade, 'YYYY-MM-DD'),
      'operante', public.barbearia_operante(v_bar.id),
      'fuso', v_fuso),
    'mes', jsonb_build_object('ano', v_ano, 'mes', v_mes),
    'mensalidade', jsonb_build_object(
      'valor_centavos', v_bar.mensalidade_valor_centavos,
      'dia', v_bar.mensalidade_dia,
      'cobranca_status', v_mens.status,
      'cobranca_forma', v_mens.forma,
      'cobranca_pago_em', v_mens.pago_em),
    'agendamentos', jsonb_build_object(
      'total', v_ag_tot, 'atendidos', v_ag_at, 'cancelados', v_ag_can,
      'mes', v_ag_mes, 'atendidos_mes', v_at_mes, 'cancelados_mes', v_can_mes,
      'ultimo', to_char(v_ultimo at time zone v_fuso, 'YYYY-MM-DD"T"HH24:MI:SS')),
    'receita', jsonb_build_object(
      'mes_centavos', v_rec_mes, 'total_centavos', v_rec_tot),
    'clientes', jsonb_build_object(
      'cadastrados', v_cli_tot, 'novos_no_mes', v_cli_mes),
    'cadastros', jsonb_build_object(
      'servicos_ativos', v_srv, 'profissionais_ativos', v_pro));
end $$;

-- ------------------------------------------------------------
-- 9) QUEM PODE CHAMAR — só o admin autenticado (guard confere dentro)
-- ------------------------------------------------------------
revoke execute on function public.admin_financeiro_salvar_mensalidade(text,integer,integer) from public, anon, authenticated;
revoke execute on function public.admin_financeiro_gerar_mes(integer,integer) from public, anon, authenticated;
revoke execute on function public.admin_financeiro_marcar_pago(uuid,text,date,text) from public, anon, authenticated;
revoke execute on function public.admin_financeiro_reabrir(uuid) from public, anon, authenticated;
revoke execute on function public.admin_financeiro_do_mes(integer,integer) from public, anon, authenticated;
revoke execute on function public.admin_resumo_parceiro(text) from public, anon, authenticated;

grant execute on function public.admin_financeiro_salvar_mensalidade(text,integer,integer) to authenticated;
grant execute on function public.admin_financeiro_gerar_mes(integer,integer) to authenticated;
grant execute on function public.admin_financeiro_marcar_pago(uuid,text,date,text) to authenticated;
grant execute on function public.admin_financeiro_reabrir(uuid) to authenticated;
grant execute on function public.admin_financeiro_do_mes(integer,integer) to authenticated;
grant execute on function public.admin_resumo_parceiro(text) to authenticated;

-- ============================================================
-- FIM — 17-funcoes-admin-financeiro.sql
-- ============================================================
