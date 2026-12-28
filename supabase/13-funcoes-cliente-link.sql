-- ============================================================
-- DAGIMARQUEI — 13-funcoes-cliente-link.sql
-- Fase 4 (parte 4B): O LINK DO AGENDAMENTO GANHA VIDA
--   consultar · cancelar · remarcar — tudo pelo token individual
--   (D1.3), sem conta e sem senha.
--
-- Aprovações do dono (18/11/2026): 4B liberada junto com a 4A.
--
-- O que este arquivo entrega (3 funções):
--
--   1. cliente_consultar_agendamento(token) — o cliente abre o link
--      (?ag=token) e vê o próprio agendamento: barbearia, serviço,
--      profissional, quando, valor, situação (confirmado/cancelado/
--      atendido/pago) e se ainda pode cancelar ou remarcar.
--      Consulta é leitura: funciona mesmo com contrato bloqueado.
--   2. cliente_cancelar_agendamento(token) — o cliente cancela SOZINHO
--      respeitando o prazo da casa (prazo_cancelamento_horas). Fora
--      do prazo: recusa com a mensagem da barbearia (WhatsApp à vista).
--      RN3: histórico com origem 'cliente'.
--   3. cliente_remarcar_agendamento(token, novo_inicio) — o MESMO
--      agendamento muda de horário (não é cancelar + criar novo);
--      o link continua o mesmo; mesmo prazo do cancelamento; revalida
--      TUDO (abertura + escala + bloqueios + agenda — RN1) exceto o
--      próprio agendamento, que está "saindo" do horário antigo.
--
-- Como o app chama (PostgREST, com a publishable key):
--   POST {URL}/rest/v1/rpc/cliente_consultar_agendamento
--   POST {URL}/rest/v1/rpc/cliente_cancelar_agendamento
--   POST {URL}/rest/v1/rpc/cliente_remarcar_agendamento
--
-- Regras atendidas:
--   • D1.3: o banco guarda só o hash do token (sha256); o token real
--     só existe no link. O hash lookup usa digest().
--   • RN1: remarcar só aceita horário que o motor aprovaria.
--   • RN3: todo evento vai para o histórico imutável.
--   • Contrato bloqueado: cancelar/remarcar recusados ('contrato_suspenso');
--     a consulta continua (o cliente vê o que já tem marcado).
--   • Token expirado (passou 30 dias do horário) ou revogado: recusado.
--
-- Ordem: rodar DEPOIS do 01/03 (schema + motor) e do 09 (operante).
-- Idempotente: pode rodar mais de uma vez.
-- ============================================================

-- ------------------------------------------------------------
-- auxiliar interno: abre o token e devolve o contexto
-- (não exposto; as funções públicas chamam esta)
-- ------------------------------------------------------------
create or replace function public._link_abrir(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_hash text;
  v_la   public.links_acesso%rowtype;
  v_ag   public.agendamentos%rowtype;
begin
  p_token := btrim(coalesce(p_token, ''));
  if p_token !~ '^[a-f0-9]{48}$' then
    return jsonb_build_object('ok', false, 'erro', 'link_invalido');
  end if;

  v_hash := encode(digest(p_token, 'sha256'), 'hex');
  select * into v_la from public.links_acesso
    where token_hash = v_hash
    limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'link_invalido');
  end if;
  if v_la.revogado_em is not null
     or (v_la.expira_em is not null and v_la.expira_em <= now()) then
    return jsonb_build_object('ok', false, 'erro', 'link_invalido');
  end if;

  select * into v_ag from public.agendamentos
    where id = v_la.agendamento_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'link_invalido');
  end if;

  return jsonb_build_object('ok', true,
    'link_id', v_la.id,
    'agendamento_id', v_ag.id,
    'barbearia_id', v_ag.barbearia_id);
end $$;

-- ------------------------------------------------------------
-- 1) CONSULTAR (leitura — sempre funciona, contrato ou não)
-- ------------------------------------------------------------
create or replace function public.cliente_consultar_agendamento(
  p_token text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_ab   jsonb;
  v_ag   public.agendamentos%rowtype;
  v_bar  public.barbearias%rowtype;
  v_serv public.servicos%rowtype;
  v_prof public.profissionais%rowtype;
  v_cli  public.clientes%rowtype;
  v_pago boolean;
  v_pode boolean;
begin
  v_ab := public._link_abrir(p_token);
  if coalesce(v_ab->>'ok', 'false') <> 'true' then
    return v_ab;
  end if;

  select * into v_ag   from public.agendamentos  where id = (v_ab->>'agendamento_id')::uuid;
  select * into v_bar  from public.barbearias    where id = v_ag.barbearia_id;
  select * into v_serv from public.servicos      where id = v_ag.servico_id;
  select * into v_prof from public.profissionais where id = v_ag.profissional_id;
  select * into v_cli  from public.clientes      where id = v_ag.cliente_id;

  select exists (select 1 from public.pagamentos pg
                  where pg.agendamento_id = v_ag.id
                    and pg.estornado_em is null) into v_pago;

  -- ainda pode cancelar/remarcar?
  v_pode := v_ag.status = 'agendado'
            and v_ag.inicio > now()
            and (v_bar.prazo_cancelamento_horas is null
                 or now() <= v_ag.inicio - (v_bar.prazo_cancelamento_horas || ' hours')::interval);

  return jsonb_build_object(
    'ok', true,
    'ag', jsonb_build_object(
      'id',                v_ag.id,
      'barbearia',         v_bar.nome,
      'slug',              v_bar.slug,
      'cor_primaria',      v_bar.cor_primaria,
      'whatsapp',          v_bar.whatsapp,
      'cliente',           v_cli.nome,
      'servico',           v_serv.nome,
      'servico_id',        v_serv.id,
      'profissional',      v_prof.nome,
      'profissional_id',   v_prof.id,
      'data_local',        to_char((v_ag.inicio at time zone v_bar.fuso)::date, 'DD/MM/YYYY'),
      'hora_local',        to_char(v_ag.inicio at time zone v_bar.fuso, 'HH24:MI'),
      'duracao_minutos',   v_ag.duracao_minutos_snapshot,
      'preco_centavos',    v_ag.preco_centavos_snapshot,
      'status',            v_ag.status,
      'cancelado_em',      v_ag.cancelado_em,
      'atendido',          (v_ag.atendido_em is not null),
      'pago',              v_pago,
      'operante',          public.barbearia_operante(v_ag.barbearia_id),
      'prazo_horas',       v_bar.prazo_cancelamento_horas,
      'pode_cancelar',     v_pode,
      'pode_remarcar',     v_pode,
      'mensagem_apos_prazo', v_bar.mensagem_apos_prazo));
end $$;

-- ------------------------------------------------------------
-- 2) CANCELAR (prazo da casa; RN3 no histórico)
-- ------------------------------------------------------------
create or replace function public.cliente_cancelar_agendamento(
  p_token text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_ab  jsonb;
  v_ag  public.agendamentos%rowtype;
  v_bar public.barbearias%rowtype;
begin
  v_ab := public._link_abrir(p_token);
  if coalesce(v_ab->>'ok', 'false') <> 'true' then
    return v_ab;
  end if;

  select * into v_ag  from public.agendamentos where id = (v_ab->>'agendamento_id')::uuid;
  select * into v_bar from public.barbearias   where id = v_ag.barbearia_id;

  if not public.barbearia_operante(v_bar.id) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  if v_ag.status = 'cancelado' then
    return jsonb_build_object('ok', false, 'erro', 'ja_cancelado');
  end if;
  if v_ag.inicio <= now() then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_no_passado');
  end if;
  if v_bar.prazo_cancelamento_horas is not null
     and now() > v_ag.inicio - (v_bar.prazo_cancelamento_horas || ' hours')::interval then
    return jsonb_build_object('ok', false, 'erro', 'prazo_excedido',
      'mensagem', v_bar.mensagem_apos_prazo);
  end if;

  update public.agendamentos
     set status = 'cancelado',
         cancelado_em = now()
   where id = v_ag.id;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem)
  values
    (v_bar.id, v_ag.id, 'cancelado',
     jsonb_build_object('motivo', 'cancelado pelo cliente pelo link'),
     'cliente');

  return jsonb_build_object('ok', true,
    'agendamento_id', v_ag.id, 'status', 'cancelado');
end $$;

-- ------------------------------------------------------------
-- 3) REMARCAR (o MESMO agendamento muda de horário; mesmo prazo)
--    Revalida TUDO como o criar_agendamento_publico, mas exclui o
--    próprio agendamento do teste de conflito (ele está saindo).
-- ------------------------------------------------------------
create or replace function public.cliente_remarcar_agendamento(
  p_token  text,
  p_inicio timestamptz
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_ab     jsonb;
  v_ag     public.agendamentos%rowtype;
  v_bar    public.barbearias%rowtype;
  v_serv   public.servicos%rowtype;
  v_prof   public.profissionais%rowtype;
  v_escala record;
  v_dia    integer;
  v_abre   time;
  v_fecha  time;
  v_janela_ini  timestamptz;
  v_janela_fim  timestamptz;
  v_fim    timestamptz;
  v_limite_dias integer := 30;
  v_agora  timestamptz := now();
begin
  v_ab := public._link_abrir(p_token);
  if coalesce(v_ab->>'ok', 'false') <> 'true' then
    return v_ab;
  end if;

  select * into v_ag  from public.agendamentos where id = (v_ab->>'agendamento_id')::uuid;
  select * into v_bar from public.barbearias   where id = v_ag.barbearia_id;
  select * into v_serv from public.servicos    where id = v_ag.servico_id;
  select * into v_prof from public.profissionais where id = v_ag.profissional_id;

  if not public.barbearia_operante(v_bar.id) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  if v_ag.status = 'cancelado' then
    return jsonb_build_object('ok', false, 'erro', 'ja_cancelado');
  end if;
  if v_ag.inicio <= now() then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_no_passado');
  end if;
  if v_bar.prazo_cancelamento_horas is not null
     and now() > v_ag.inicio - (v_bar.prazo_cancelamento_horas || ' hours')::interval then
    return jsonb_build_object('ok', false, 'erro', 'prazo_excedido',
      'mensagem', v_bar.mensagem_apos_prazo);
  end if;

  -- ===== RN1: revalida o NOVO horário (nunca confia no navegador) ==
  if (p_inicio at time zone v_bar.fuso)::date
       < (v_agora at time zone v_bar.fuso)::date
     or (p_inicio at time zone v_bar.fuso)::date
       > ((v_agora at time zone v_bar.fuso)::date + v_limite_dias) then
    return jsonb_build_object('ok', false, 'erro', 'data_fora_da_janela');
  end if;
  if p_inicio <= v_agora then
    return jsonb_build_object('ok', false, 'erro', 'horario_no_passado');
  end if;

  v_dia := extract(dow from (p_inicio at time zone v_bar.fuso)::date)::integer;

  select (e->>'abre')::time, (e->>'fecha')::time
    into v_abre, v_fecha
    from jsonb_array_elements(v_bar.horarios_funcionamento) e
   where (e->>'dia')::integer = v_dia
   order by (e->>'abre')::time
   limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'casa_fechada');
  end if;

  select * into v_escala from public.escalas
    where profissional_id = v_ag.profissional_id and dia_semana = v_dia and ativo
    limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_fora_da_escala');
  end if;

  v_janela_ini := greatest((p_inicio at time zone v_bar.fuso)::date + v_escala.hora_inicio,
                           (p_inicio at time zone v_bar.fuso)::date + v_abre)
                  at time zone v_bar.fuso;
  v_janela_fim := least   ((p_inicio at time zone v_bar.fuso)::date + v_escala.hora_fim,
                           (p_inicio at time zone v_bar.fuso)::date + v_fecha)
                  at time zone v_bar.fuso;
  v_fim := p_inicio + make_interval(mins => v_serv.duracao_minutos);

  if p_inicio < v_janela_ini or v_fim > v_janela_fim then
    return jsonb_build_object('ok', false, 'erro', 'fora_do_horario');
  end if;

  -- o horário precisa estar NA GRADE (de 15 em 15 minutos a partir
  -- da abertura da janela — mesma régua do motor)
  if (extract(epoch from (p_inicio - v_janela_ini))::bigint % 900) <> 0 then
    return jsonb_build_object('ok', false, 'erro', 'horario_indisponivel');
  end if;

  begin
    -- bloqueios/folgas
    if exists (select 1 from public.bloqueios b
                where (b.profissional_id = v_ag.profissional_id or b.profissional_id is null)
                  and p_inicio < b.fim and v_fim > b.inicio) then
      return jsonb_build_object('ok', false, 'erro', 'horario_bloqueado');
    end if;

    -- conflito com agendamentos existentes, EXCETO o próprio
    -- (ele está saindo do horário antigo)
    if exists (select 1 from public.agendamentos a
                where a.profissional_id = v_ag.profissional_id
                  and a.status <> 'cancelado'
                  and a.id <> v_ag.id
                  and p_inicio < a.fim and v_fim > a.inicio) then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
    end if;

    update public.agendamentos
       set inicio = p_inicio,
           fim    = v_fim
     where id = v_ag.id;

    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem)
    values
      (v_bar.id, v_ag.id, 'remarcado',
       jsonb_build_object('antes', v_ag.inicio,
                          'depois', p_inicio,
                          'por', 'cliente pelo link'),
       'cliente');

    -- o link acompanha: expiração conta a partir do horário NOVO
    update public.links_acesso
       set expira_em = v_fim + interval '30 days'
     where agendamento_id = v_ag.id and revogado_em is null;

  exception
    when exclusion_violation then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
  end;

  return jsonb_build_object('ok', true,
    'agendamento_id', v_ag.id,
    'status', v_ag.status,
    'data_local',  to_char((p_inicio at time zone v_bar.fuso)::date, 'DD/MM/YYYY'),
    'hora_local',  to_char(p_inicio at time zone v_bar.fuso, 'HH24:MI'));
end $$;

-- ------------------------------------------------------------
-- QUEM PODE CHAMAR: o app do cliente (anon) e quem estiver logado
-- ------------------------------------------------------------
revoke execute on function public.cliente_consultar_agendamento(text) from public;
revoke execute on function public.cliente_cancelar_agendamento(text) from public;
revoke execute on function public.cliente_remarcar_agendamento(text, timestamptz) from public;

grant execute on function public.cliente_consultar_agendamento(text) to anon, authenticated;
grant execute on function public.cliente_cancelar_agendamento(text) to anon, authenticated;
grant execute on function public.cliente_remarcar_agendamento(text, timestamptz) to anon, authenticated;

-- ============================================================
-- FIM — 13-funcoes-cliente-link.sql
-- ============================================================
