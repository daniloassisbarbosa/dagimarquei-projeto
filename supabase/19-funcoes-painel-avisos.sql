-- ============================================================
-- DAGIMARQUEI — 19-funcoes-painel-avisos.sql
-- Fase AVISOS (pedidos do dono em 20/11/2026):
--   "quando o cliente fazer um agendamento/cancelamento/remarcar,
--    enviar uma notificação… para o parceiro precisa receber uma
--    notificação também" — decisões aprovadas:
--     1. Sino de avisos no painel do parceiro (R$ 0, sem serviço externo);
--     2. SÓ ação do CLIENTE gera aviso (o painel não notifica ninguém
--        da própria casa);
--     3. Cliente ganha "Avisar no WhatsApp" (wa.me, mensagem pronta —
--        o sistema NÃO envia nada sozinho) e "Adicionar ao calendário".
--
-- Como funciona (o servidor é quem manda — D2.6-3):
--   TODA ação do cliente já escreve no histórico imutável (RN3) com
--   origem='cliente': 'criado' (SQL 03), 'cancelado' e 'remarcado'
--   (SQL 13). Um GATILHO nessa tabela grava o aviso — nenhuma função
--   antiga precisa saber que os avisos existem. Ações do dono, do
--   funcionário, do admin e do seed (origem dono/funcionario/sistema)
--   e eventos do caixa ('atendido', 'pagamento') NÃO geram aviso.
--
-- O que este arquivo entrega:
--   1) tabela avisos_painel — trancada como as demais (RLS ligada,
--      nenhuma policy; ninguém lê direto pela API);
--   2) gatilho avisos_apos_historico — cria o aviso com os dados da
--      hora (cliente, telefone, serviço, profissional, horário);
--   3) painel_avisos(limite) — sino: nº de não lidos + lista recente;
--      SÓ O PARCEIRO (dono) — o funcionário é recusado no servidor
--      (o aviso mostra nome de cliente da casa inteira);
--   4) painel_avisos_marcar_lidas() — "marcar todas como lidas";
--   5) cliente_consultar_agendamento ganha 'inicio' e 'fuso' na
--      resposta — o botão "Adicionar ao calendário" (.ics) do site
--      precisa do horário exato (mesma função, só a resposta cresce).
--
-- Ordem: rodar DEPOIS do 01/03 (schema + motor), do 12 (papéis do
-- painel) e do 13 (cancelar/remarcar pelo link). Idempotente.
-- ============================================================

-- ------------------------------------------------------------
-- 1) TABELA DOS AVISOS (só o servidor acessa)
-- ------------------------------------------------------------
create table if not exists public.avisos_painel (
  id                 uuid primary key default gen_random_uuid(),
  barbearia_id       uuid not null references public.barbearias(id) on delete cascade,
  agendamento_id     uuid references public.agendamentos(id) on delete cascade,
  tipo               text not null check (tipo in ('agendou','cancelou','remeu')),
  cliente_nome       text,
  cliente_telefone   text,
  servico_nome       text,
  profissional_nome  text,
  inicio             timestamptz,
  criado_em          timestamptz not null default now(),
  lido_em            timestamptz
);
alter table public.avisos_painel enable row level security;
revoke all on public.avisos_painel from anon, authenticated;
create index if not exists idx_avisos_bar
  on public.avisos_painel (barbearia_id, criado_em desc);
create index if not exists idx_avisos_nao_lidos
  on public.avisos_painel (barbearia_id)
  where lido_em is null;

-- ------------------------------------------------------------
-- 2) GATILHO: histórico do cliente -> aviso
-- ------------------------------------------------------------
create or replace function public.avisos_apos_historico()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_tipo  text;
  v_bar   uuid;
  v_cli   text;
  v_fone  text;
  v_srv   text;
  v_pro   text;
  v_ini   timestamptz;
begin
  -- decisão 2: só ação do CLIENTE vira aviso
  if NEW.origem <> 'cliente' then
    return NEW;
  end if;

  v_tipo := case NEW.evento
              when 'criado'    then 'agendou'
              when 'cancelado' then 'cancelou'
              when 'remarcado' then 'remeu'
            end;
  if v_tipo is null then
    return NEW;   -- atendido/pagamento/alterado/restaurado: sem aviso
  end if;

  select a.barbearia_id, c.nome, c.telefone,
         coalesce(s.nome, '(serviço removido)'),
         coalesce(pr.nome, '(profissional removido)'),
         a.inicio
    into v_bar, v_cli, v_fone, v_srv, v_pro, v_ini
    from public.agendamentos a
    join public.clientes c           on c.id  = a.cliente_id
    left join public.servicos s      on s.id  = a.servico_id
    left join public.profissionais pr on pr.id = a.profissional_id
   where a.id = NEW.agendamento_id;

  if v_bar is null then
    return NEW;   -- agendamento de outra casa / dado órfão: ignora
  end if;

  insert into public.avisos_painel
    (barbearia_id, agendamento_id, tipo,
     cliente_nome, cliente_telefone, servico_nome, profissional_nome, inicio)
  values
    (v_bar, NEW.agendamento_id, v_tipo, v_cli, v_fone, v_srv, v_pro, v_ini);

  return NEW;
end $$;

drop trigger if exists trg_historico_para_avisos on public.agendamento_historico;
create trigger trg_historico_para_avisos
  after insert on public.agendamento_historico
  for each row execute function public.avisos_apos_historico();

-- ------------------------------------------------------------
-- 3) O SINO — não lidos + lista recente (SÓ o parceiro)
-- ------------------------------------------------------------
create or replace function public.painel_avisos(
  p_limite integer default 50
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar   uuid;
  v_lim   integer;
  v_n     integer := 0;
  v_lista jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  -- o aviso mostra nome de cliente da casa inteira — só o PARCEIRO
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  v_lim := coalesce(p_limite, 50);
  if v_lim < 1 then v_lim := 1; end if;
  if v_lim > 100 then v_lim := 100; end if;

  select count(*)::int into v_n
    from public.avisos_painel a
   where a.barbearia_id = v_bar and a.lido_em is null;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.quando desc), '[]'::jsonb)
    into v_lista
    from (
      select a.id, a.tipo, a.agendamento_id,
             a.cliente_nome, a.cliente_telefone,
             a.servico_nome, a.profissional_nome,
             a.inicio, a.criado_em as quando,
             (a.lido_em is not null) as lido
        from public.avisos_painel a
       where a.barbearia_id = v_bar
       order by a.criado_em desc
       limit v_lim
    ) x;

  return jsonb_build_object('ok', true,
    'nao_lidos', v_n, 'lista', v_lista);
end $$;

-- ------------------------------------------------------------
-- 4) MARCAR TODAS COMO LIDAS
-- ------------------------------------------------------------
create or replace function public.painel_avisos_marcar_lidas()
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar     uuid;
  v_marcadas integer := 0;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  update public.avisos_painel
     set lido_em = now()
   where barbearia_id = v_bar and lido_em is null;

  get diagnostics v_marcadas = row_count;

  return jsonb_build_object('ok', true, 'marcadas', v_marcadas);
end $$;

-- ------------------------------------------------------------
-- 5) CONSULTA DO CLIENTE ganha 'inicio' e 'fuso' (o .ics precisa
--    do horário exato; mesma função do SQL 13, resposta cresce)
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
      'fuso',              v_bar.fuso,
      'cliente',           v_cli.nome,
      'servico',           v_serv.nome,
      'servico_id',        v_serv.id,
      'profissional',      v_prof.nome,
      'profissional_id',   v_prof.id,
      'inicio',            v_ag.inicio,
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
-- 6) QUEM PODE CHAMAR
-- ------------------------------------------------------------
revoke execute on function public.painel_avisos(integer)             from public, anon, authenticated;
revoke execute on function public.painel_avisos_marcar_lidas()       from public, anon, authenticated;
revoke execute on function public.cliente_consultar_agendamento(text) from public, anon, authenticated;

grant execute on function public.painel_avisos(integer)              to authenticated;
grant execute on function public.painel_avisos_marcar_lidas()        to authenticated;
grant execute on function public.cliente_consultar_agendamento(text) to anon, authenticated;

-- ============================================================
-- FIM — 19-funcoes-painel-avisos.sql
-- ============================================================
