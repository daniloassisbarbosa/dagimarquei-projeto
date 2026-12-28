-- ============================================================
-- 28-SINAL-AGENDAMENTO.sql
-- BLOCO 1 da fila aprovada (docs/26 §2.1) — SINAL NO AGENDAMENTO
-- (anti no-show, versão SEM WhatsApp, R$ 0).
--
-- O que faz (tudo idempotente — pode rodar de novo sem quebrar):
--   1) barbearias ganha sinal_antecedencia_min (padrão 120) e
--      sinal_prazo_min (padrão 30) — prazos editáveis pelo dono
--      na Configuração (cap. 13: valores iniciais editáveis por casa);
--   2) agendamentos ganha sinal_status (pendente/confirmado/recusado)
--      e sinal_resposta_em;
--   3) TRIGGER: todo agendamento NASCE CONFIRMADO se faltar menos que
--      a antecedência da casa (cap. 13: última hora nasce confirmado);
--      se o horário é remarcado, o sinal recalcula sozinho;
--   4) EXPIRAÇÃO CALCULADA NA LEITURA — sem pg_cron, sem job;
--   5) RPC do cliente cliente_sinal_responder(p_token, p_acao) —
--      o cartaz «Confirmar / Não posso ir» no link-comprovante,
--      mesmo padrão de token do SQL 13; resposta registrada no
--      histórico (RN3) com eventos sinal_confirmado/sinal_recusado;
--   6) cliente_consultar_agendamento recriada devolvendo o sinal;
--   7) painel_config_casa_obter/salvar ampliados (dono ajusta os
--      prazos na Configuração) — assinatura antiga do salvar aposentada.
--
-- O envio automático do sinal por WhatsApp segue NO BLOCO 4 (standby,
-- decisão do dono em 14/12: aguardar o primeiro cliente pagante).
-- ============================================================

-- ------------------------------------------------------------
-- 1) COLUNAS NOVAS
-- ------------------------------------------------------------
alter table public.barbearias
  add column if not exists sinal_antecedencia_min
    integer not null default 120 check (sinal_antecedencia_min between 0 and 4320);
alter table public.barbearias
  add column if not exists sinal_prazo_min
    integer not null default 30 check (sinal_prazo_min between 0 and 720);

alter table public.agendamentos
  add column if not exists sinal_status
    text not null default 'pendente'
    check (sinal_status in ('pendente','confirmado','recusado'));
alter table public.agendamentos
  add column if not exists sinal_resposta_em timestamptz;

-- ------------------------------------------------------------
-- 2) HISTÓRICO (RN3) — eventos novos do sinal
-- ------------------------------------------------------------
alter table public.agendamento_historico
  drop constraint if exists agendamento_historico_evento_check;
alter table public.agendamento_historico
  add constraint agendamento_historico_evento_check
  check (evento in ('criado','alterado','remarcado','cancelado','atendido',
                    'pagamento','restaurado','sinal_confirmado','sinal_recusado'));

-- ------------------------------------------------------------
-- 3) TRIGGER — nasce-confirmado + recálculo na remarcação
-- ------------------------------------------------------------
create or replace function public.ag_sinal_calcular(
  p_inicio           timestamptz,
  p_antecedencia_min integer
)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when p_inicio <= now() + make_interval(mins => coalesce(p_antecedencia_min, 120))
      then 'confirmado'
    else 'pendente'
  end;
$$;

create or replace function public.ag_sinal_trigger()
returns trigger
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_ant integer;
begin
  select sinal_antecedencia_min into v_ant
    from public.barbearias where id = new.barbearia_id;

  if tg_op = 'INSERT'
     or (tg_op = 'UPDATE' and (
           new.inicio      is distinct from old.inicio
        or new.barbearia_id is distinct from old.barbearia_id))
  then
    new.sinal_status      := public.ag_sinal_calcular(new.inicio, v_ant);
    new.sinal_resposta_em := null;
  end if;
  return new;
end $$;

drop trigger if exists ag_sinal_calcular on public.agendamentos;
create trigger ag_sinal_calcular
  before insert or update of inicio, barbearia_id on public.agendamentos
  for each row execute function public.ag_sinal_trigger();

-- ------------------------------------------------------------
-- 4) RPC DO CLIENTE — responder o sinal pelo link (mesma régua do 13)
-- ------------------------------------------------------------
create or replace function public.cliente_sinal_responder(
  p_token text,
  p_acao  text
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
  p_acao := lower(btrim(coalesce(p_acao, '')));
  if p_acao not in ('confirmado','recusado') then
    return jsonb_build_object('ok', false, 'erro', 'acao_invalida');
  end if;

  v_ab := public._link_abrir(p_token);
  if coalesce(v_ab->>'ok', 'false') <> 'true' then
    return v_ab;
  end if;

  select * into v_ag  from public.agendamentos where id = (v_ab->>'agendamento_id')::uuid;
  select * into v_bar from public.barbearias    where id = v_ag.barbearia_id;

  if v_ag.status <> 'agendado' then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_cancelado');
  end if;
  if v_ag.atendido_em is not null then
    return jsonb_build_object('ok', false, 'erro', 'ja_atendido');
  end if;
  if v_ag.inicio <= now() then
    return jsonb_build_object('ok', false, 'erro', 'sinal_expirado');
  end if;
  if now() > v_ag.inicio - make_interval(mins => coalesce(v_bar.sinal_prazo_min, 30)) then
    return jsonb_build_object('ok', false, 'erro', 'sinal_prazo_encerrado');
  end if;

  update public.agendamentos
     set sinal_status      = p_acao,
         sinal_resposta_em = now()
   where id = v_ag.id;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem)
  values
    (v_ag.barbearia_id, v_ag.id,
     case when p_acao = 'confirmado' then 'sinal_confirmado' else 'sinal_recusado' end,
     jsonb_build_object('resposta', p_acao, 'via', 'link-comprovante'),
     'cliente');

  return jsonb_build_object('ok', true, 'sinal_status', p_acao,
    'mensagem', case when p_acao = 'confirmado'
      then 'Horário confirmado! Até logo.'
      else 'Aviso enviado — a casa já sabe.' end);
end $$;

-- ------------------------------------------------------------
-- 5) CONSULTA DO CLIENTE — agora devolve o sinal
--    (mesmo corpo do SQL 13 + campos sinal_status/sinal_pode_responder/
--     sinal_prazo_min)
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
      'sinal_status',      v_ag.sinal_status,
      'sinal_prazo_min',   coalesce(v_bar.sinal_prazo_min, 30),
      'sinal_pode_responder',
        (v_ag.status = 'agendado'
         and v_ag.atendido_em is null
         and v_ag.inicio > now()
         and now() <= v_ag.inicio - make_interval(mins => coalesce(v_bar.sinal_prazo_min, 30))),
      'mensagem_apos_prazo', v_bar.mensagem_apos_prazo));
end $$;

-- ------------------------------------------------------------
-- 6) CONFIG DA CASA — prazos do sinal editáveis pelo dono
--    (obter ampliada; salvar ganha assinatura nova e aposenta a antiga)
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
    else jsonb_build_object('ok', true,
           'caixa_funcionario_ligado',
             (select b.caixa_funcionario_ligado
                from public.barbearias b
               where b.id = public.usuario_barbearia_id()),
           'sinal_antecedencia_min',
             (select b.sinal_antecedencia_min
                from public.barbearias b
               where b.id = public.usuario_barbearia_id()),
           'sinal_prazo_min',
             (select b.sinal_prazo_min
                from public.barbearias b
               where b.id = public.usuario_barbearia_id()))
    end;
$$;

create or replace function public.painel_config_casa_salvar(
  p_caixa_funcionario_ligado boolean,
  p_sinal_antecedencia_min   integer default null,
  p_sinal_prazo_min          integer default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_ant integer;
  v_pz  integer;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if coalesce(public.usuario_painel_papel(), '') <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'so_dono');
  end if;

  select b.sinal_antecedencia_min, b.sinal_prazo_min
    into v_ant, v_pz
    from public.barbearias b where b.id = v_bar;

  if p_sinal_antecedencia_min is not null
     and (p_sinal_antecedencia_min < 0 or p_sinal_antecedencia_min > 4320) then
    return jsonb_build_object('ok', false, 'erro', 'antecedencia_invalida');
  end if;
  if p_sinal_prazo_min is not null
     and (p_sinal_prazo_min < 0 or p_sinal_prazo_min > 720) then
    return jsonb_build_object('ok', false, 'erro', 'prazo_invalido');
  end if;

  update public.barbearias
     set caixa_funcionario_ligado = coalesce(p_caixa_funcionario_ligado, false),
         sinal_antecedencia_min   = coalesce(p_sinal_antecedencia_min, v_ant),
         sinal_prazo_min          = coalesce(p_sinal_prazo_min, v_pz)
   where id = v_bar;

  return jsonb_build_object('ok', true,
    'caixa_funcionario_ligado', coalesce(p_caixa_funcionario_ligado, false),
    'sinal_antecedencia_min',   coalesce(p_sinal_antecedencia_min, v_ant),
    'sinal_prazo_min',          coalesce(p_sinal_prazo_min, v_pz));
end $$;

-- assinatura antiga do salvar (só o interruptor) aposenta:
drop function if exists public.painel_config_casa_salvar(boolean);

-- ------------------------------------------------------------
-- 7) RÉGUA DE ACESSO (mesma do projeto)
-- ------------------------------------------------------------
revoke execute on function public.ag_sinal_calcular(timestamptz,integer)    from public, anon, authenticated;
revoke execute on function public.cliente_sinal_responder(text,text)        from public;
revoke execute on function public.cliente_consultar_agendamento(text)       from public;
revoke execute on function public.painel_config_casa_obter()                from public, anon;
revoke execute on function public.painel_config_casa_salvar(boolean,integer,integer) from public, anon;

grant execute on function public.cliente_sinal_responder(text,text)        to anon, authenticated;
grant execute on function public.cliente_consultar_agendamento(text)       to anon, authenticated;
grant execute on function public.painel_config_casa_obter()                to authenticated;
grant execute on function public.painel_config_casa_salvar(boolean,integer,integer) to authenticated;

-- ============================================================
-- FIM — 28-sinal-agendamento.sql
-- ============================================================
