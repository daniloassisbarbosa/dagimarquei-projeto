-- ============================================================
-- DAGIMARQUEI — 07-funcoes-painel-agendar.sql
-- Fase 3 (parte 2a): o dono cria agendamento pelo painel
-- (cliente marcou por WhatsApp/telefone → dono anota na hora)
--
-- O que este arquivo cria:
--   painel_criar_agendamento() — cria o agendamento em UMA
--   transação, com as MESMAS regras do app do cliente:
--     • RN1: valida o horário contra o MOTOR do servidor
--       (calcular_horarios_livres — abertura da casa + escala +
--       bloqueios + agenda existente, grade de 15 min). Só aceita
--       horário que a própria grade oferece; na disputa de última
--       hora, a trava do banco (agendamentos_sem_conflito) decide.
--     • RN2: congela preço e duração do serviço no momento.
--     • RN3: histórico imutável com origem 'dono' e o seu usuário
--       identificado (ator_usuario_id).
--     • LGPD: cliente gravado só com nome + telefone; se o telefone
--       já existe, reutiliza o cadastro.
--     • Gera o token do link individual (192 bits, banco guarda só
--       o hash) — mesmo mecanismo do agendamento pelo link.
--
-- Como o painel chama (PostgREST, autenticado como dono):
--   POST {URL}/rest/v1/rpc/painel_criar_agendamento
--   Headers: apikey + Authorization: Bearer <access_token>
--   Body: { p_servico_id, p_profissional_id, p_inicio (ISO),
--           p_nome, p_telefone, p_observacao }
--
-- Idempotente: pode rodar mais de uma vez.
-- Rodar DEPOIS do 01/02 (schema+seed) e do 03 (motor do cliente).
-- ============================================================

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
begin
  -- quem está chamando é dono de alguma barbearia?
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator := auth.uid();

  select * into v_bar from public.barbearias where id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  -- saneamento (mesmo padrão do app do cliente)
  p_nome       := btrim(coalesce(p_nome, ''));
  p_telefone   := regexp_replace(coalesce(p_telefone, ''), '\D', '', 'g');
  p_observacao := nullif(btrim(coalesce(p_observacao, '')), '');

  if length(p_nome) < 2 or length(p_nome) > 100 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  if length(p_telefone) < 10 or length(p_telefone) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;

  -- janela de datas e horário no passado (fuso da casa)
  v_data_local := (p_inicio at time zone v_bar.fuso)::date;
  if v_data_local < (v_agora at time zone v_bar.fuso)::date
     or v_data_local > ((v_agora at time zone v_bar.fuso)::date + v_limite_dias) then
    return jsonb_build_object('ok', false, 'erro', 'data_fora_da_janela');
  end if;
  if p_inicio <= v_agora then
    return jsonb_build_object('ok', false, 'erro', 'horario_no_passado');
  end if;

  -- serviço ativo da casa
  select * into v_serv from public.servicos
    where id = p_servico_id and barbearia_id = v_bar_id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'servico_invalido');
  end if;

  -- profissional ativo da casa
  select * into v_prof from public.profissionais
    where id = p_profissional_id and barbearia_id = v_bar_id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
  end if;

  -- o profissional executa este serviço?
  if not exists (select 1 from public.profissional_servicos ps
                  where ps.profissional_id = p_profissional_id
                    and ps.servico_id      = p_servico_id
                    and ps.ativo) then
    return jsonb_build_object('ok', false, 'erro', 'servico_nao_executado');
  end if;

  -- ===== RN1: o horário precisa estar NA GRADE do motor =====
  -- (uma única fonte de verdade: abertura + escala + bloqueios +
  --  agenda, igual ao que o app do cliente vê)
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

  -- ===== transação única: tudo gravado ou nada gravado =====
  begin
    -- bloqueio criado entre a consulta da grade e agora? (corrida rara)
    v_fim := p_inicio + make_interval(mins => v_serv.duracao_minutos);
    if exists (select 1 from public.bloqueios b
                where (b.profissional_id = p_profissional_id or b.profissional_id is null)
                  and p_inicio < b.fim and v_fim > b.inicio) then
      return jsonb_build_object('ok', false, 'erro', 'horario_bloqueado');
    end if;

    -- cliente: grava ou encontra pelo telefone (mínimo — LGPD)
    insert into public.clientes (barbearia_id, nome, telefone)
    values (v_bar_id, p_nome, p_telefone)
    on conflict (barbearia_id, telefone) do nothing
    returning id into v_cliente_id;
    if v_cliente_id is null then
      select id into v_cliente_id
        from public.clientes
       where barbearia_id = v_bar_id and telefone = p_telefone;
    end if;

    -- agendamento com snapshots (RN2) e origem do painel
    insert into public.agendamentos
      (barbearia_id, cliente_id, profissional_id, servico_id,
       inicio, fim, duracao_minutos_snapshot, preco_centavos_snapshot,
       status, origem, observacao)
    values
      (v_bar_id, v_cliente_id, p_profissional_id, p_servico_id,
       p_inicio, v_fim, v_serv.duracao_minutos, v_serv.preco_centavos,
       'agendado', 'painel', left(p_observacao, 300))
    returning id into v_ag_id;

    -- histórico imutável (RN3): origem 'dono', ator identificado
    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
    values
      (v_bar_id, v_ag_id, 'criado',
       jsonb_build_object('servico', v_serv.nome,
                          'profissional', v_prof.nome,
                          'inicio', p_inicio,
                          'duracao_minutos', v_serv.duracao_minutos,
                          'via', 'painel'),
       'dono', v_ator);

    -- link individual seguro (D1.3): token de 192 bits, banco guarda só o hash
    v_token := encode(gen_random_bytes(24), 'hex');
    insert into public.links_acesso (barbearia_id, agendamento_id, token_hash, expira_em)
    values (v_bar_id, v_ag_id,
            encode(digest(v_token, 'sha256'), 'hex'),
            v_fim + interval '30 days');

  exception
    -- disputa de última hora: a trava do banco decide; nada é gravado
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
      'link_path',        '/b/' || v_bar.slug || '?ag=' || v_token));
end $$;

-- ------------------------------------------------------------
-- QUEM PODE CHAMAR: só o dono logado. O Supabase concede EXECUTE
-- ao anon por padrão, então a retirada tem de ser explícita
-- (mesma lição do 06).
-- ------------------------------------------------------------
revoke execute on function public.painel_criar_agendamento(uuid, uuid, timestamptz, text, text, text)
  from public, anon;
grant execute on function public.painel_criar_agendamento(uuid, uuid, timestamptz, text, text, text)
  to authenticated;

-- ============================================================
-- FIM — 07-funcoes-painel-agendar.sql
-- ============================================================
