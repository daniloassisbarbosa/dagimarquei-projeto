-- ============================================================
-- DAGIMARQUEI — 03-funcoes-cliente.sql
-- Fase 2 (parte 1): motor do servidor para o app do cliente
--
-- O que este arquivo cria:
--   1. calcular_horarios_livres()  — horários realmente vagos de um
--      profissional num dia, cruzando abertura da casa + escala +
--      bloqueios/folgas + agendamentos existentes (RN1, passo 2).
--   2. criar_agendamento_publico() — cria o agendamento do cliente em
--      UMA ÚNICA transação no servidor: revalida tudo, grava/encontra
--      o cliente, grava o agendamento, registra o histórico e gera o
--      token do link individual (RN1, passos 3–5; D1.3; RN2; RN3).
--
-- Como o app chama (PostgREST, com a publishable key):
--   POST {URL}/rest/v1/rpc/calcular_horarios_livres
--   POST {URL}/rest/v1/rpc/criar_agendamento_publico
--
-- Princípio D2.6-3: o servidor é a autoridade — o navegador nunca
-- decide disponibilidade nem pode gravar por conta própria.
-- Idempotente: pode rodar mais de uma vez sem duplicar nada.
-- Rodar DEPOIS do 01-schema.sql.
-- ============================================================

-- pgcrypto: sha256 do token (se já instalado em outro schema, é ignorado)
create extension if not exists pgcrypto with schema extensions;

-- ------------------------------------------------------------
-- 1) HORÁRIOS LIVRES
-- ------------------------------------------------------------
create or replace function public.calcular_horarios_livres(
  p_slug            text,
  p_data            date,
  p_servico_id      uuid,
  p_profissional_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_bar         public.barbearias%rowtype;
  v_serv        public.servicos%rowtype;
  v_prof        public.profissionais%rowtype;
  v_escala      record;
  v_dia         integer;          -- 0=dom … 6=sáb
  v_abre        time;
  v_fecha       time;
  v_janela_ini  timestamptz;
  v_janela_fim  timestamptz;
  v_dur         interval;
  v_passo       interval := interval '15 minutes';
  v_limite_dias integer := 30;    -- janela máxima de agendamento futuro
  v_agora       timestamptz := now();
  v_slot_ini    timestamptz;
  v_slot_fim    timestamptz;
  v_livre       boolean;
  v_slots       jsonb := '[]'::jsonb;
begin
  -- barbearia ativa pelo slug
  select * into v_bar from public.barbearias where slug = p_slug and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  -- janela de datas (hoje … hoje+30 no fuso da casa)
  if p_data < (v_agora at time zone v_bar.fuso)::date
     or p_data > ((v_agora at time zone v_bar.fuso)::date + v_limite_dias) then
    return jsonb_build_object('ok', false, 'erro', 'data_fora_da_janela');
  end if;

  -- serviço ativo da casa
  select * into v_serv from public.servicos
    where id = p_servico_id and barbearia_id = v_bar.id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'servico_invalido');
  end if;

  -- profissional ativo da casa
  select * into v_prof from public.profissionais
    where id = p_profissional_id and barbearia_id = v_bar.id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
  end if;

  -- o profissional executa este serviço?
  if not exists (select 1 from public.profissional_servicos ps
                  where ps.profissional_id = p_profissional_id
                    and ps.servico_id     = p_servico_id
                    and ps.ativo) then
    return jsonb_build_object('ok', false, 'erro', 'servico_nao_executado');
  end if;

  v_dia := extract(dow from p_data)::integer;

  -- abertura da casa no dia (jsonb: {"dia":2,"abre":"09:00","fecha":"19:00"})
  select (e->>'abre')::time, (e->>'fecha')::time
    into v_abre, v_fecha
    from jsonb_array_elements(v_bar.horarios_funcionamento) e
   where (e->>'dia')::integer = v_dia
   order by (e->>'abre')::time
   limit 1;
  if not found then
    return jsonb_build_object('ok', true, 'data', p_data, 'slots', '[]'::jsonb,
                              'motivo', 'fechado');
  end if;

  -- escala ativa do profissional no dia
  select * into v_escala from public.escalas
    where profissional_id = p_profissional_id and dia_semana = v_dia and ativo
    limit 1;
  if not found then
    return jsonb_build_object('ok', true, 'data', p_data, 'slots', '[]'::jsonb,
                              'motivo', 'fora_da_escala');
  end if;

  -- janela de trabalho = escala ∩ abertura da casa
  v_janela_ini := greatest((p_data + v_escala.hora_inicio) at time zone v_bar.fuso,
                           (p_data + v_abre)             at time zone v_bar.fuso);
  v_janela_fim := least   ((p_data + v_escala.hora_fim)   at time zone v_bar.fuso,
                           (p_data + v_fecha)             at time zone v_bar.fuso);

  if v_janela_fim <= v_janela_ini then
    return jsonb_build_object('ok', true, 'data', p_data, 'slots', '[]'::jsonb,
                              'motivo', 'fora_do_horario');
  end if;

  v_dur := make_interval(mins => v_serv.duracao_minutos);

  -- varre candidatos de 15 em 15 minutos
  v_slot_ini := v_janela_ini;
  while v_slot_ini + v_dur <= v_janela_fim loop
    v_slot_fim := v_slot_ini + v_dur;

    v_livre := v_slot_ini > v_agora
      -- bloqueios/folgas do profissional OU da casa inteira
      and not exists (
        select 1 from public.bloqueios b
         where (b.profissional_id = p_profissional_id or b.profissional_id is null)
           and b.inicio < v_slot_fim and b.fim > v_slot_ini)
      -- agendamentos não cancelados (RN1: novo.ini < existente.fim e novo.fim > existente.ini)
      and not exists (
        select 1 from public.agendamentos a
         where a.profissional_id = p_profissional_id
           and a.status <> 'cancelado'
           and a.inicio < v_slot_fim and a.fim > v_slot_ini);

    if v_livre then
      v_slots := v_slots || jsonb_build_object(
        'inicio',       v_slot_ini,   -- instante exato (UTC) para reenviar ao criar
        'inicio_local', to_char(v_slot_ini at time zone v_bar.fuso, 'HH24:MI'));
    end if;

    v_slot_ini := v_slot_ini + v_passo;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'data', p_data,
    'servico', jsonb_build_object('nome', v_serv.nome,
                                  'duracao_minutos', v_serv.duracao_minutos,
                                  'preco_centavos', v_serv.preco_centavos),
    'profissional', v_prof.nome,
    'slots', v_slots);
end $$;

-- ------------------------------------------------------------
-- 2) CRIAR AGENDAMENTO (RN1 em transação única)
-- ------------------------------------------------------------
create or replace function public.criar_agendamento_publico(
  p_slug            text,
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
  v_bar         public.barbearias%rowtype;
  v_serv        public.servicos%rowtype;
  v_prof        public.profissionais%rowtype;
  v_escala      record;
  v_dia         integer;
  v_abre        time;
  v_fecha       time;
  v_janela_ini  timestamptz;
  v_janela_fim  timestamptz;
  v_fim         timestamptz;
  v_limite_dias integer := 30;
  v_agora       timestamptz := now();
  v_cliente_id  uuid;
  v_ag_id       uuid;
  v_token       text;
begin
  -- saneamento mínimo
  p_nome      := btrim(coalesce(p_nome, ''));
  p_telefone  := regexp_replace(coalesce(p_telefone, ''), '\D', '', 'g');
  p_observacao := nullif(btrim(coalesce(p_observacao, '')), '');

  if length(p_nome) < 2 or length(p_nome) > 100 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  if length(p_telefone) < 10 or length(p_telefone) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;

  -- ===== RN1 passo 4: REVALIDA TUDO DE NOVO (nunca confia no navegador) =====

  select * into v_bar from public.barbearias where slug = p_slug and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  if (p_inicio at time zone v_bar.fuso)::date
       < (v_agora at time zone v_bar.fuso)::date
     or (p_inicio at time zone v_bar.fuso)::date
       > ((v_agora at time zone v_bar.fuso)::date + v_limite_dias) then
    return jsonb_build_object('ok', false, 'erro', 'data_fora_da_janela');
  end if;

  if p_inicio <= v_agora then
    return jsonb_build_object('ok', false, 'erro', 'horario_no_passado');
  end if;

  select * into v_serv from public.servicos
    where id = p_servico_id and barbearia_id = v_bar.id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'servico_invalido');
  end if;

  select * into v_prof from public.profissionais
    where id = p_profissional_id and barbearia_id = v_bar.id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
  end if;

  if not exists (select 1 from public.profissional_servicos ps
                  where ps.profissional_id = p_profissional_id
                    and ps.servico_id     = p_servico_id
                    and ps.ativo) then
    return jsonb_build_object('ok', false, 'erro', 'servico_nao_executado');
  end if;

  v_fim := p_inicio + make_interval(mins => v_serv.duracao_minutos);

  -- dentro do horário de funcionamento + escala?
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
    where profissional_id = p_profissional_id and dia_semana = v_dia and ativo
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

  if p_inicio < v_janela_ini or v_fim > v_janela_fim then
    return jsonb_build_object('ok', false, 'erro', 'fora_do_horario');
  end if;

  -- ===== transação única: tudo gravado ou nada gravado =====
  begin
    -- bloqueios/folgas
    if exists (select 1 from public.bloqueios b
                where (b.profissional_id = p_profissional_id or b.profissional_id is null)
                  and p_inicio < b.fim and v_fim > b.inicio) then
      return jsonb_build_object('ok', false, 'erro', 'horario_bloqueado');
    end if;

    -- conflito com agendamentos existentes (RN1)
    if exists (select 1 from public.agendamentos a
                where a.profissional_id = p_profissional_id
                  and a.status <> 'cancelado'
                  and p_inicio < a.fim and v_fim > a.inicio) then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
    end if;

    -- cliente: grava ou encontra pelo telefone (mínimo necessário — LGPD)
    insert into public.clientes (barbearia_id, nome, telefone)
    values (v_bar.id, p_nome, p_telefone)
    on conflict (barbearia_id, telefone) do nothing
    returning id into v_cliente_id;
    if v_cliente_id is null then
      select id into v_cliente_id
        from public.clientes
       where barbearia_id = v_bar.id and telefone = p_telefone;
    end if;

    -- agendamento com snapshots (RN2: o que foi combinado fica congelado)
    insert into public.agendamentos
      (barbearia_id, cliente_id, profissional_id, servico_id,
       inicio, fim, duracao_minutos_snapshot, preco_centavos_snapshot,
       status, origem, observacao)
    values
      (v_bar.id, v_cliente_id, p_profissional_id, p_servico_id,
       p_inicio, v_fim, v_serv.duracao_minutos, v_serv.preco_centavos,
       'agendado', 'link', left(p_observacao, 300))
    returning id into v_ag_id;

    -- histórico imutável (RN3)
    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem)
    values
      (v_bar.id, v_ag_id, 'criado',
       jsonb_build_object('servico', v_serv.nome,
                          'profissional', v_prof.nome,
                          'inicio', p_inicio,
                          'duracao_minutos', v_serv.duracao_minutos),
       'cliente');

    -- link individual seguro (D1.3): token de 192 bits, banco guarda só o hash
    v_token := encode(gen_random_bytes(24), 'hex');
    insert into public.links_acesso (barbearia_id, agendamento_id, token_hash, expira_em)
    values (v_bar.id, v_ag_id,
            encode(digest(v_token, 'sha256'), 'hex'),
            v_fim + interval '30 days');

  exception
    -- dois clientes disputando o mesmo horário ao mesmo tempo:
    -- a trava do banco (agendamentos_sem_conflito) decide; nada é gravado
    when exclusion_violation then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
  end;

  -- resposta: apenas os dados daquele agendamento
  return jsonb_build_object(
    'ok', true,
    'agendamento', jsonb_build_object(
      'id',             v_ag_id,
      'barbearia',      v_bar.nome,
      'servico',        v_serv.nome,
      'profissional',   v_prof.nome,
      'inicio',         p_inicio,
      'data_local',     to_char((p_inicio at time zone v_bar.fuso)::date, 'DD/MM/YYYY'),
      'hora_local',     to_char(p_inicio at time zone v_bar.fuso, 'HH24:MI'),
      'duracao_minutos', v_serv.duracao_minutos,
      'preco_centavos', v_serv.preco_centavos,
      'status',         'agendado',
      'token',          v_token,
      'link_path',      '/b/' || v_bar.slug || '?ag=' || v_token));
end $$;

-- ------------------------------------------------------------
-- 3) QUEM PODE CHAMAR
-- ------------------------------------------------------------
revoke execute on function public.calcular_horarios_livres(text, date, uuid, uuid) from public;
revoke execute on function public.criar_agendamento_publico(text, uuid, uuid, timestamptz, text, text, text) from public;
grant execute on function public.calcular_horarios_livres(text, date, uuid, uuid) to anon, authenticated;
grant execute on function public.criar_agendamento_publico(text, uuid, uuid, timestamptz, text, text, text) to anon, authenticated;

-- ============================================================
-- FIM — 03-funcoes-cliente.sql
-- ============================================================
