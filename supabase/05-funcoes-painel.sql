-- ============================================================
-- DAGIMARQUEI — 05-funcoes-painel.sql
-- Fase 3 (parte 1): funções do servidor para as ações do dono no painel
--
-- O que este arquivo cria (4 funções):
--   1. painel_marcar_atendimento()     — marca/desfaz "atendimento
--      realizado" e congela o % de comissão do momento (RN2-2 e RN2-4).
--   2. painel_registrar_pagamento()    — registra o pagamento recebido
--      com valor e forma, independente do atendimento (RN2-3).
--   3. painel_cancelar_agendamento()   — cancela com motivo (RN3:
--      dono pode a qualquer momento, sempre com histórico).
--   4. painel_restaurar_agendamento()  — desfaz um cancelamento por
--      engano; o banco recusa se o horário já foi ocupado de novo.
--
-- Como o painel chama (PostgREST, autenticado como dono):
--   POST {URL}/rest/v1/rpc/painel_marcar_atendimento
--   POST {URL}/rest/v1/rpc/painel_registrar_pagamento
--   POST {URL}/rest/v1/rpc/painel_cancelar_agendamento
--   POST {URL}/rest/v1/rpc/painel_restaurar_agendamento
--   Headers: apikey + Authorization: Bearer <access_token do login>
--
-- Princípios atendidos:
--   • D2.6-3: o servidor é a autoridade — a tela nunca grava status,
--     pagamento ou cancelamento por conta própria; sempre via função.
--   • RN3: toda ação grava um evento no histórico imutável, com origem
--     'dono' e o usuário identificado (ator_usuario_id) — rastreabilidade
--     desde o primeiro dia (D2.6-5).
--   • RN2: os 4 estados ficam independentes — atender não cobra,
--     cancelar não apaga pagamento, pagar não marca atendimento.
--   • Executáveis SOMENTE por autenticado (o anon não tem concessão):
--     quem chama precisa estar logado; a função ainda confere, na
--     própria transação, se o registro pertence à barbearia do dono.
--
-- Idempotente: pode rodar mais de uma vez sem duplicar nada.
-- Rodar DEPOIS do 01-schema.sql (e do 02-seed-demo.sql no projeto real).
-- ============================================================

-- ------------------------------------------------------------
-- 1) MARCAR / DESFAZER ATENDIMENTO (RN2-2 e RN2-4)
-- ------------------------------------------------------------
create or replace function public.painel_marcar_atendimento(
  p_agendamento_id uuid,
  p_realizado     boolean default true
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
  v_pct        numeric(5,2);
  v_pct_padrao numeric(5,2);
begin
  -- quem está chamando é dono de alguma barbearia?
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator := auth.uid();

  -- o agendamento pertence à barbearia do dono?
  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  if p_realizado then
    -- não se atende um agendamento cancelado
    if v_ag.status <> 'agendado' then
      return jsonb_build_object('ok', false, 'erro', 'estado_invalido');
    end if;
    if v_ag.atendido_em is not null then
      return jsonb_build_object('ok', false, 'erro', 'atendimento_ja_marcado');
    end if;

    -- comissão devida = % congelado NO MOMENTO do atendimento (modelo E1):
    -- primeiro o % do vínculo profissional×serviço; se não houver, o padrão da casa
    select ps.comissao_pct into v_pct
      from public.profissional_servicos ps
     where ps.profissional_id = v_ag.profissional_id
       and ps.servico_id      = v_ag.servico_id
       and ps.ativo;
    select b.comissao_padrao_pct into v_pct_padrao
      from public.barbearias b where b.id = v_bar_id;
    v_pct := coalesce(v_pct, v_pct_padrao);

    update public.agendamentos
       set atendido_em = now(),
           comissao_pct_snapshot = v_pct
     where id = v_ag.id;

    -- histórico imutável (RN3)
    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
    values
      (v_bar_id, v_ag.id, 'atendido',
       jsonb_build_object('comissao_pct', v_pct),
       'dono', v_ator);

    return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
      'id', v_ag.id, 'atendido_em', now(), 'comissao_pct_snapshot', v_pct));

  else
    -- desfazer marcação por engano (histórico como 'alterado')
    if v_ag.atendido_em is null then
      return jsonb_build_object('ok', false, 'erro', 'atendimento_nao_marcado');
    end if;

    update public.agendamentos
       set atendido_em = null,
           comissao_pct_snapshot = null
     where id = v_ag.id;

    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
    values
      (v_bar_id, v_ag.id, 'alterado',
       jsonb_build_object('campo', 'atendido_em',
                          'antes', v_ag.atendido_em,
                          'depois', null,
                          'motivo', 'marcação de atendimento desfeita pelo dono'),
       'dono', v_ator);

    return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
      'id', v_ag.id, 'atendido_em', null));
  end if;
end $$;

-- ------------------------------------------------------------
-- 2) REGISTRAR PAGAMENTO (RN2-3 — independe do atendimento)
-- ------------------------------------------------------------
create or replace function public.painel_registrar_pagamento(
  p_agendamento_id uuid,
  p_valor_centavos integer default null,   -- vazio = usa o preço congelado do serviço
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
  v_ag     public.agendamentos%rowtype;
  v_valor  integer;
  v_pag_id        uuid;
  v_recebido_em   timestamptz;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator := auth.uid();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  p_forma := btrim(coalesce(p_forma, ''));
  if p_forma not in ('dinheiro','pix','cartao','outro') then
    return jsonb_build_object('ok', false, 'erro', 'forma_invalida');
  end if;

  -- valor: o informado; senão o preço congelado do agendamento (RN2 snapshots)
  v_valor := coalesce(p_valor_centavos, v_ag.preco_centavos_snapshot);
  if v_valor is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_preco_referencia');
  end if;
  if v_valor <= 0 then
    return jsonb_build_object('ok', false, 'erro', 'valor_invalido');
  end if;

  p_observacao := nullif(btrim(coalesce(p_observacao, '')), '');

  -- RN2: registrar pagamento não exige atendimento marcado e vale
  -- mesmo em agendamento já cancelado (dinheiro recebido é fato real).
  begin
    insert into public.pagamentos
      (barbearia_id, agendamento_id, valor_centavos, forma, registrado_por, observacao)
    values
      (v_bar_id, v_ag.id, v_valor, p_forma, 'dono', left(p_observacao, 300))
    returning id, recebido_em into v_pag_id, v_recebido_em;
  exception
    when unique_violation then   -- já existe pagamento para este agendamento
      return jsonb_build_object('ok', false, 'erro', 'pagamento_ja_registrado');
  end;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
  values
    (v_bar_id, v_ag.id, 'pagamento',
     jsonb_build_object('valor_centavos', v_valor, 'forma', p_forma),
     'dono', v_ator);

  return jsonb_build_object('ok', true, 'pagamento', jsonb_build_object(
    'id', v_pag_id, 'agendamento_id', v_ag.id,
    'valor_centavos', v_valor, 'forma', p_forma,
    'recebido_em', v_recebido_em));
end $$;

-- ------------------------------------------------------------
-- 3) CANCELAR (RN3 — dono, a qualquer momento, com histórico)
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
  v_ag     public.agendamentos%rowtype;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator := auth.uid();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  if v_ag.status = 'cancelado' then
    return jsonb_build_object('ok', false, 'erro', 'ja_cancelado');
  end if;

  p_motivo := nullif(btrim(coalesce(p_motivo, '')), '');

  update public.agendamentos
     set status = 'cancelado',
         cancelado_em = now()
   where id = v_ag.id;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
  values
    (v_bar_id, v_ag.id, 'cancelado',
     jsonb_build_object('motivo', p_motivo),
     'dono', v_ator);

  return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
    'id', v_ag.id, 'status', 'cancelado', 'cancelado_em', now()));
end $$;

-- ------------------------------------------------------------
-- 4) RESTAURAR cancelamento (desfaz por engano; banco recusa
--    se o horário já foi ocupado por outro agendamento)
-- ------------------------------------------------------------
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
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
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
    -- o banco tem a última palavra: se outro cliente ocupou o horário
    -- enquanto estava cancelado, a trava anti-conflito (RN1) decide
    when exclusion_violation then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
  end;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
  values
    (v_bar_id, v_ag.id, 'restaurado',
     jsonb_build_object('por', 'dono'),
     'dono', v_ator);

  return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
    'id', v_ag.id, 'status', 'agendado'));
end $$;

-- ------------------------------------------------------------
-- 5) QUEM PODE CHAMAR: só autenticados (dono logado).
--    O Supabase concede EXECUTE ao anon POR PADRÃO (default
--    privileges), então o revoke de "public" não basta — tiramos
--    a concessão do anon explicitamente. Sem isso, o anônimo até
--    executa a função (que se recusa com 'nao_autenticado'),
--    mas o certo é o PostgREST nem deixá-lo chegar lá.
-- ------------------------------------------------------------
revoke execute on function public.painel_marcar_atendimento(uuid, boolean) from public, anon;
revoke execute on function public.painel_registrar_pagamento(uuid, integer, text, text) from public, anon;
revoke execute on function public.painel_cancelar_agendamento(uuid, text) from public, anon;
revoke execute on function public.painel_restaurar_agendamento(uuid) from public, anon;

grant execute on function public.painel_marcar_atendimento(uuid, boolean) to authenticated;
grant execute on function public.painel_registrar_pagamento(uuid, integer, text, text) to authenticated;
grant execute on function public.painel_cancelar_agendamento(uuid, text) to authenticated;
grant execute on function public.painel_restaurar_agendamento(uuid) to authenticated;

-- ============================================================
-- FIM — 05-funcoes-painel.sql
-- ============================================================
