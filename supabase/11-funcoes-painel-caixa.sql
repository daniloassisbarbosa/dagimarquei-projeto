-- ============================================================
-- DAGIMARQUEI — 11-funcoes-painel-caixa.sql
-- Fase 3 (parte 3): CAIXA — estorno de pagamento, despesas,
-- comissões e fechamento do dia
--
-- O que este arquivo entrega (4 funções novas + 3 ajustes):
--
--   1. painel_estornar_pagamento()  — estorna um pagamento registrado
--      por engano. NADA é apagado (RN3): o pagamento fica marcado com
--      estornado_em/motivo e sai das somas; o agendamento volta a
--      poder receber um novo pagamento.
--   2. painel_registrar_despesa()   — anota uma saída do dia
--      (produtos, aluguel, energia…) com valor, data e categoria.
--   3. painel_excluir_despesa()     — apaga uma despesa anotada por
--      engano (despesa é cadastro, não tem histórico imutável).
--   4. painel_caixa_do_dia()        — o FECHAMENTO DO DIA: um só
--      relatório com entradas por forma, despesas, comissões por
--      profissional e saldo em caixa, tudo no FUSO da barbearia.
--
--   Ajustes de segurança:
--   A. pagamentos ganha estornado_em / estorno_motivo.
--   B. O índice "um pagamento por agendamento" passa a contar só
--      pagamentos NÃO estornados — estornou, pode registrar de novo.
--   C. Trava de contrato agora vale também para UPDATE em pagamentos
--      (nada é gravado com contrato bloqueado), e o papel
--      authenticated perde UPDATE/DELETE diretos em pagamentos —
--      o caixa só muda pelas funções acima (D2.6-3: servidor é a
--      autoridade; a tela nunca grava por conta própria).
--
-- Regras de negócio registradas (Registro Oficial, Fase 3 parte 3):
--   • Comissão do dia = calculada sobre o que ENTROU no dia
--     (pagamento recebido), usando o % congelado no momento do
--     atendimento (RN2-4). Pagamento de agendamento ainda não
--     atendido aparece como "comissão não definida" na tela.
--   • Saldo em caixa = entradas − despesas (a comissão é "a pagar",
--     repasse feito fora do sistema).
--   • Fechamento do dia = relatório sempre verdadeiro (pagamentos e
--     despesas nunca são apagados; estorno é anotado, não removido).
--   • Contrato bloqueado: caixa inteiro só leitura (estorno e
--     despesas recusados com 'contrato_suspenso').
--
-- Como o painel chama (PostgREST, autenticado como dono):
--   POST {URL}/rest/v1/rpc/painel_estornar_pagamento
--   POST {URL}/rest/v1/rpc/painel_registrar_despesa
--   POST {URL}/rest/v1/rpc/painel_excluir_despesa
--   POST {URL}/rest/v1/rpc/painel_caixa_do_dia
--   Headers: apikey + Authorization: Bearer <access_token do login>
--
-- Ordem: rodar DEPOIS do 09-admin-plataforma.sql (usa barbearia_operante
-- e atualiza o gatilho trg_contrato_pagamentos criado lá).
-- Idempotente: pode rodar mais de uma vez sem duplicar nada.
-- ============================================================

-- ------------------------------------------------------------
-- A) ESTORNO — colunas novas em pagamentos
-- ------------------------------------------------------------
alter table public.pagamentos
  add column if not exists estornado_em  timestamptz;
alter table public.pagamentos
  add column if not exists estorno_motivo text;

-- B) o índice passa a ignorar pagamentos estornados:
--    estornou → o mesmo agendamento aceita um pagamento novo
drop index if exists um_pagamento_por_agendamento;
create unique index if not exists um_pagamento_por_agendamento
  on public.pagamentos (agendamento_id) where estornado_em is null;

-- ------------------------------------------------------------
-- C) HARDENING — o caixa muda só pelas funções
--    (o dono logado podia, pela API, alterar/apagar um pagamento
--     direto — o servidor é que decide, D2.6-3. A leitura continua
--     liberada e o INSERT segue aberto, como nos cadastros.)
-- ------------------------------------------------------------
revoke update, delete on public.pagamentos from anon, authenticated;

-- a trava de contrato também alcança UPDATE em pagamentos
-- (estorno por qualquer caminho com contrato bloqueado = recusado)
drop trigger if exists trg_contrato_pagamentos on public.pagamentos;
create trigger trg_contrato_pagamentos
  before insert or update or delete on public.pagamentos
  for each row execute function public.trava_contrato();

-- ------------------------------------------------------------
-- 1) ESTORNAR PAGAMENTO (RN3 — anota, nunca apaga)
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

  return jsonb_build_object('ok', true, 'pagamento', jsonb_build_object(
    'id', v_pg.id, 'agendamento_id', v_pg.agendamento_id,
    'valor_centavos', v_pg.valor_centavos, 'forma', v_pg.forma,
    'estornado_em', now(), 'estorno_motivo', p_motivo));
end $$;

-- ------------------------------------------------------------
-- 2) REGISTRAR DESPESA (saída do dia)
-- ------------------------------------------------------------
create or replace function public.painel_registrar_despesa(
  p_descricao      text,
  p_valor_centavos integer,
  p_data           date default null,   -- vazio = hoje no fuso da casa
  p_categoria      text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_ator uuid;
  v_fuso text;
  v_data date;
  v_desc text;
  v_id   uuid;
  v_cri  timestamptz;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator := auth.uid();

  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_data := coalesce(p_data, (now() at time zone v_fuso)::date);

  -- despesa datada no futuro é erro de digitação
  if v_data > (now() at time zone v_fuso)::date then
    return jsonb_build_object('ok', false, 'erro', 'data_invalida');
  end if;

  v_desc := btrim(coalesce(p_descricao, ''));
  if char_length(v_desc) < 2 or char_length(v_desc) > 200 then
    return jsonb_build_object('ok', false, 'erro', 'descricao_invalido');
  end if;

  if p_valor_centavos is null or p_valor_centavos <= 0 then
    return jsonb_build_object('ok', false, 'erro', 'valor_invalido');
  end if;

  insert into public.despesas
    (barbearia_id, data, descricao, valor_centavos, categoria, registrado_por)
  values
    (v_bar, v_data, v_desc, p_valor_centavos,
     nullif(left(btrim(coalesce(p_categoria, '')), 60), ''), 'dono')
  returning id, criado_em into v_id, v_cri;

  return jsonb_build_object('ok', true, 'despesa', jsonb_build_object(
    'id', v_id, 'data', v_data, 'descricao', v_desc,
    'valor_centavos', p_valor_centavos, 'criado_em', v_cri));
end $$;

-- ------------------------------------------------------------
-- 3) EXCLUIR DESPESA (anotada por engano)
-- ------------------------------------------------------------
create or replace function public.painel_excluir_despesa(
  p_despesa_id uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_d   public.despesas%rowtype;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  select * into v_d from public.despesas
    where id = p_despesa_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'despesa_nao_encontrada');
  end if;

  delete from public.despesas where id = v_d.id;

  return jsonb_build_object('ok', true);
end $$;

-- ------------------------------------------------------------
-- 4) FECHAMENTO DO DIA — o relatório do caixa
--    Tudo é calculado no FUSO da barbearia (o mesmo dia local).
--    Devolve de uma vez tudo que a tela precisa.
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
  v_entradas integer := 0;
  v_forms    jsonb := '[]'::jsonb;
  v_pgs      jsonb := '[]'::jsonb;
  v_est_dia  jsonb := '[]'::jsonb;
  v_desp     jsonb := '[]'::jsonb;
  v_desp_tot integer := 0;
  v_comis    jsonb := '[]'::jsonb;
  v_comis_tot integer := 0;
  v_indef    jsonb := '[]'::jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_data := coalesce(p_data, (now() at time zone v_fuso)::date);

  -- entradas do dia (só pagamentos NÃO estornados)
  select coalesce(sum(p.valor_centavos), 0) into v_entradas
    from public.pagamentos p
   where p.barbearia_id = v_bar
     and p.estornado_em is null
     and (p.recebido_em at time zone v_fuso)::date = v_data;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.valor_centavos desc), '[]'::jsonb)
    into v_forms
    from (select p.forma,
                 count(*)::int            as qtde,
                 sum(p.valor_centavos)::int as valor_centavos
            from public.pagamentos p
           where p.barbearia_id = v_bar
             and p.estornado_em is null
             and (p.recebido_em at time zone v_fuso)::date = v_data
           group by p.forma) x;

  -- movimentos do dia: pagamentos RECEBIDOS neste dia (com contexto)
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

  -- estornos FEITOS neste dia (o pagamento pode ser de outro dia)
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

  -- comissões do dia: por profissional, sobre o que entrou,
  -- com o % congelado no atendimento (RN2-4); centavo a centavo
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

  -- pagamentos do dia SEM % definido (atendimento ainda não marcado)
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
    'estornos_no_dia', v_est_dia,
    'saldo_caixa_centavos', v_entradas - v_desp_tot);
end $$;

-- ------------------------------------------------------------
-- 5) QUEM PODE CHAMAR: só autenticados (dono logado)
-- ------------------------------------------------------------
revoke execute on function public.painel_estornar_pagamento(uuid, text) from public, anon;
revoke execute on function public.painel_registrar_despesa(text, integer, date, text) from public, anon;
revoke execute on function public.painel_excluir_despesa(uuid) from public, anon;
revoke execute on function public.painel_caixa_do_dia(date) from public, anon;

grant execute on function public.painel_estornar_pagamento(uuid, text) to authenticated;
grant execute on function public.painel_registrar_despesa(text, integer, date, text) to authenticated;
grant execute on function public.painel_excluir_despesa(uuid) to authenticated;
grant execute on function public.painel_caixa_do_dia(date) to authenticated;

-- Conferência (opcional): as 4 funções novas — anon deve aparecer como false
-- select p.proname, has_function_privilege('anon', p.oid, 'execute') as anon_pode
--   from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname = 'public'
--    and p.proname in ('painel_estornar_pagamento','painel_registrar_despesa',
--                      'painel_excluir_despesa','painel_caixa_do_dia');

-- ============================================================
-- FIM — 11-funcoes-painel-caixa.sql
-- ============================================================
