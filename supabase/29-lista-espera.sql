-- ============================================================
-- 29-LISTA-ESPERA.sql
-- BLOCO 2 da fila aprovada (docs/26 §2.2) — LISTA DE ESPERA
-- (versão SEM WhatsApp — R$ 0; o «sino» do painel abre o wa.me MANUAL,
--  nada é enviado automaticamente; decisão do dono em 14/12).
--
-- O que faz (idempotente — pode rodar de novo sem quebrar):
--   1) tabela public.lista_espera: casa, data, profissional (preferência
--      opcional), nome, telefone (só dígitos), observação, posicao,
--      status (esperando → chamado → atendido/fora), origem (site/painel)
--      e marcações de tempo; RLS LIGADA — só o painel da própria casa
--      lê/escreve; o anon não vê nada (não há política para anon);
--      2 travas UNIQUE parciais: 1 telefone por casa+data na fila ATIVA
--      (anti-duplicado) e posicao única na fila de espera do dia;
--      trava do contrato (casa suspensa não grava nada — régua do 23).
--   2) RPC do cliente cliente_lista_entrar — entrada pelo site quando
--      não há horário livre no dia escolhido; devolve a posição;
--      guardas: casa operante, data dentro de 30 dias, nome/telefone
--      válidos, profissional pertence à casa, fila com teto de 30
--      esperando, mesmo telefone não entra 2×.
--   3) RPCs do painel (dono E funcionário — mesma régua da agenda):
--      painel_lista_adicionar (anota quem ligou), painel_lista_acao
--      (chamar / atendido / fora / voltar) e painel_lista_mover (↑/↓).
--      «chamar» NÃO envia nada: só marca o status — o WhatsApp é o
--      atalho MANUAL do painel (wa.me com a mensagem pronta).
--   4) EXPIRAÇÃO NADA DE JOB: a fila é por DIA — amanhã é uma fila nova.
-- ============================================================

-- ------------------------------------------------------------
-- 1) TABELA + ÍNDICES + RLS + TRAVA DO CONTRATO
-- ------------------------------------------------------------
create table if not exists public.lista_espera (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  data            date not null,
  profissional_id uuid references public.profissionais(id) on delete set null,
  nome            text not null,
  telefone        text not null,
  observacao      text,
  posicao         integer not null,
  status          text not null default 'esperando'
                  check (status in ('esperando','chamado','atendido','fora')),
  origem          text not null default 'site'
                  check (origem in ('site','painel')),
  criado_em       timestamptz not null default now(),
  chamado_em      timestamptz,
  resolvido_em    timestamptz
);

create index if not exists lista_espera_casa_data
  on public.lista_espera (barbearia_id, data, status, posicao);

-- anti-duplicado: o MESMO telefone só ocupa 1 lugar na fila ATIVA do dia
create unique index if not exists lista_espera_telefone_unico
  on public.lista_espera (barbearia_id, data, telefone)
  where status in ('esperando','chamado');

-- posição única na fila de espera (recorte/adição usam transação curta)
create unique index if not exists lista_espera_posicao_unica
  on public.lista_espera (barbearia_id, data, posicao)
  where status = 'esperando';

alter table public.lista_espera enable row level security;

drop policy if exists dono_total_lista_espera on public.lista_espera;
create policy dono_total_lista_espera on public.lista_espera
  for all to authenticated
  using (barbearia_id = public.usuario_barbearia_id())
  with check (barbearia_id = public.usuario_barbearia_id());

-- casa suspensa não grava nada (mesma régua do SQL 23)
create trigger trg_contrato_lista_espera
  before insert or update or delete on public.lista_espera
  for each row execute function public.trava_contrato();

-- ------------------------------------------------------------
-- 2) RPC DO CLIENTE — entrar na fila pelo site (anon)
-- ------------------------------------------------------------
-- Ordem correta (42P13): obrigatórios primeiro, opcionais (DEFAULT) no fim.
-- As telas chamam por NOME (PostgREST), então a ordem não muda nada para elas.
create or replace function public.cliente_lista_entrar(
  p_slug            text,
  p_data            date,
  p_nome            text,
  p_telefone        text,
  p_profissional_id uuid default null,
  p_observacao      text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar  public.barbearias%rowtype;
  v_nome text;
  v_tel  text;
  v_obs  text;
  v_hoje date;
  v_pos  integer;
begin
  select * into v_bar from public.barbearias
    where slug = lower(btrim(coalesce(p_slug, '')))
    limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'casa_invalida');
  end if;
  if not public.barbearia_operante(v_bar.id) then
    return jsonb_build_object('ok', false, 'erro', 'casa_invalida');
  end if;

  v_hoje := (now() at time zone v_bar.fuso)::date;
  if p_data is null or p_data < v_hoje or p_data > v_hoje + 30 then
    return jsonb_build_object('ok', false, 'erro', 'data_invalida');
  end if;

  v_nome := btrim(coalesce(p_nome, ''));
  if length(v_nome) < 2 or length(v_nome) > 60 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;

  v_tel := regexp_replace(coalesce(p_telefone, ''), '[^0-9]', '', 'g');
  if v_tel !~ '^[0-9]{10,13}$' then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;

  v_obs := left(btrim(coalesce(p_observacao, '')), 200);
  if coalesce(v_obs, '') = '' then v_obs := null; end if;

  if p_profissional_id is not null then
    if not exists (select 1 from public.profissionais pr
                    where pr.id = p_profissional_id
                      and pr.barbearia_id = v_bar.id
                      and pr.ativo) then
      return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
    end if;
  end if;

  if exists (select 1 from public.lista_espera le
              where le.barbearia_id = v_bar.id
                and le.data = p_data
                and le.telefone = v_tel
                and le.status in ('esperando','chamado')) then
    return jsonb_build_object('ok', false, 'erro', 'ja_na_fila');
  end if;

  if (select count(*) from public.lista_espera le
       where le.barbearia_id = v_bar.id
         and le.data = p_data
         and le.status = 'esperando') >= 30 then
    return jsonb_build_object('ok', false, 'erro', 'fila_cheia');
  end if;

  select coalesce(max(le.posicao), 0) + 1 into v_pos
    from public.lista_espera le
   where le.barbearia_id = v_bar.id
     and le.data = p_data
     and le.status = 'esperando';

  insert into public.lista_espera
    (barbearia_id, data, profissional_id, nome, telefone, observacao,
     posicao, status, origem)
  values
    (v_bar.id, p_data, p_profissional_id, v_nome, v_tel, v_obs,
     v_pos, 'esperando', 'site');

  return jsonb_build_object('ok', true, 'posicao', v_pos,
    'mensagem', 'Você entrou na lista de espera deste dia. A casa entra em ' ||
                'contato se abrir uma vaga.');
exception
  when unique_violation then
    if sqlerrm like '%lista_espera_telefone_unico%' then
      return jsonb_build_object('ok', false, 'erro', 'ja_na_fila');
    end if;
    return jsonb_build_object('ok', false, 'erro', 'tente_novamente');
end $$;

-- ------------------------------------------------------------
-- 3) RPC DO PAINEL — anotar na fila quem ligou (dono e funcionário)
-- ------------------------------------------------------------
-- Ordem correta (42P13): obrigatórios primeiro, opcionais (DEFAULT) no fim.
create or replace function public.painel_lista_adicionar(
  p_data            date,
  p_nome            text,
  p_telefone        text,
  p_profissional_id uuid default null,
  p_observacao      text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_nome text;
  v_tel  text;
  v_obs  text;
  v_hoje date;
  v_pos  integer;
  v_id   uuid;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  v_hoje := (select (now() at time zone b.fuso)::date
               from public.barbearias b where b.id = v_bar);
  if p_data is null or p_data < v_hoje or p_data > v_hoje + 30 then
    return jsonb_build_object('ok', false, 'erro', 'data_invalida');
  end if;

  v_nome := btrim(coalesce(p_nome, ''));
  if length(v_nome) < 2 or length(v_nome) > 60 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;

  v_tel := regexp_replace(coalesce(p_telefone, ''), '[^0-9]', '', 'g');
  if v_tel !~ '^[0-9]{10,13}$' then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;

  v_obs := left(btrim(coalesce(p_observacao, '')), 200);
  if coalesce(v_obs, '') = '' then v_obs := null; end if;

  if p_profissional_id is not null then
    if not exists (select 1 from public.profissionais pr
                    where pr.id = p_profissional_id
                      and pr.barbearia_id = v_bar
                      and pr.ativo) then
      return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
    end if;
  end if;

  if exists (select 1 from public.lista_espera le
              where le.barbearia_id = v_bar
                and le.data = p_data
                and le.telefone = v_tel
                and le.status in ('esperando','chamado')) then
    return jsonb_build_object('ok', false, 'erro', 'ja_na_fila');
  end if;

  select coalesce(max(le.posicao), 0) + 1 into v_pos
    from public.lista_espera le
   where le.barbearia_id = v_bar
     and le.data = p_data
     and le.status = 'esperando';

  insert into public.lista_espera
    (barbearia_id, data, profissional_id, nome, telefone, observacao,
     posicao, status, origem)
  values
    (v_bar, p_data, p_profissional_id, v_nome, v_tel, v_obs,
     v_pos, 'esperando', 'painel')
  returning id into v_id;

  return jsonb_build_object('ok', true, 'id', v_id, 'posicao', v_pos);
exception
  when unique_violation then
    if sqlerrm like '%lista_espera_telefone_unico%' then
      return jsonb_build_object('ok', false, 'erro', 'ja_na_fila');
    end if;
    return jsonb_build_object('ok', false, 'erro', 'tente_novamente');
end $$;

-- ------------------------------------------------------------
-- 4) RPC DO PAINEL — acoes da fila
--    chamar   = esperando → chamado (NÃO envia nada; wa.me é manual)
--    atendido = chamado/esperando → atendido
--    fora     = chamado/esperando → fora (não veio / desistiu)
--    voltar   = chamado/fora → fim da fila de novo (nova posição)
-- ------------------------------------------------------------
create or replace function public.painel_lista_acao(
  p_id   uuid,
  p_acao text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_le  public.lista_espera%rowtype;
  v_pos integer;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  p_acao := lower(btrim(coalesce(p_acao, '')));
  if p_acao not in ('chamar','atendido','fora','voltar') then
    return jsonb_build_object('ok', false, 'erro', 'acao_invalida');
  end if;

  select * into v_le from public.lista_espera
    where id = p_id and barbearia_id = v_bar
    limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'fila_item_invalido');
  end if;

  if p_acao = 'chamar' then
    if v_le.status = 'chamado' then
      return jsonb_build_object('ok', true, 'status', 'chamado');
    end if;
    if v_le.status <> 'esperando' then
      return jsonb_build_object('ok', false, 'erro', 'status_invalido');
    end if;
    update public.lista_espera
       set status = 'chamado', chamado_em = now()
     where id = v_le.id;
    return jsonb_build_object('ok', true, 'status', 'chamado');
  end if;

  if p_acao = 'atendido' then
    if v_le.status in ('esperando','chamado') then
      update public.lista_espera
         set status = 'atendido', resolvido_em = now()
       where id = v_le.id;
    end if;
    return jsonb_build_object('ok', true, 'status', 'atendido');
  end if;

  if p_acao = 'fora' then
    if v_le.status in ('esperando','chamado') then
      update public.lista_espera
         set status = 'fora', resolvido_em = now()
       where id = v_le.id;
    end if;
    return jsonb_build_object('ok', true, 'status', 'fora');
  end if;

  -- voltar para a fila (fim da fila, nova posição)
  if v_le.status = 'esperando' then
    return jsonb_build_object('ok', true, 'status', 'esperando');
  end if;

  select coalesce(max(le.posicao), 0) + 1 into v_pos
    from public.lista_espera le
   where le.barbearia_id = v_bar
     and le.data = v_le.data
     and le.status = 'esperando';

  update public.lista_espera
     set status = 'esperando', posicao = v_pos,
         chamado_em = null, resolvido_em = null
   where id = v_le.id;
  return jsonb_build_object('ok', true, 'status', 'esperando', 'posicao', v_pos);
exception
  when unique_violation then
    if sqlerrm like '%lista_espera_telefone_unico%' then
      return jsonb_build_object('ok', false, 'erro', 'ja_na_fila');
    end if;
    return jsonb_build_object('ok', false, 'erro', 'tente_novamente');
end $$;

-- ------------------------------------------------------------
-- 5) RPC DO PAINEL — mover na fila (↑ / ↓, só quem está esperando)
-- ------------------------------------------------------------
create or replace function public.painel_lista_mover(
  p_id     uuid,
  p_direcao text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_le  public.lista_espera%rowtype;
  v_viz public.lista_espera%rowtype;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  p_direcao := lower(btrim(coalesce(p_direcao, '')));
  if p_direcao not in ('cima','baixo') then
    return jsonb_build_object('ok', false, 'erro', 'direcao_invalida');
  end if;

  select * into v_le from public.lista_espera
    where id = p_id and barbearia_id = v_bar
    limit 1;
  if not found or v_le.status <> 'esperando' then
    return jsonb_build_object('ok', false, 'erro', 'fila_item_invalido');
  end if;

  if p_direcao = 'cima' then
    select * into v_viz from public.lista_espera
      where barbearia_id = v_bar and data = v_le.data
        and status = 'esperando' and posicao < v_le.posicao
      order by posicao desc limit 1;
  else
    select * into v_viz from public.lista_espera
      where barbearia_id = v_bar and data = v_le.data
        and status = 'esperando' and posicao > v_le.posicao
      order by posicao asc limit 1;
  end if;

  if not found then
    return jsonb_build_object('ok', true, 'movido', false);
  end if;

  -- truque do sinal invertido para trocar as posições sem bater no UNIQUE
  update public.lista_espera set posicao = -posicao where id = v_le.id;
  update public.lista_espera set posicao = v_le.posicao where id = v_viz.id;
  update public.lista_espera set posicao = v_viz.posicao where id = v_le.id;

  return jsonb_build_object('ok', true, 'movido', true);
end $$;

-- ------------------------------------------------------------
-- 6) RÉGUA DE ACESSO (mesma do projeto)
-- ------------------------------------------------------------
revoke execute on function public.cliente_lista_entrar(text,date,text,text,uuid,text) from public;
revoke execute on function public.painel_lista_adicionar(date,text,text,uuid,text) from public, anon;
revoke execute on function public.painel_lista_acao(uuid,text) from public, anon;
revoke execute on function public.painel_lista_mover(uuid,text) from public, anon;

grant execute on function public.cliente_lista_entrar(text,date,text,text,uuid,text) to anon, authenticated;
grant execute on function public.painel_lista_adicionar(date,text,text,uuid,text) to authenticated;
grant execute on function public.painel_lista_acao(uuid,text) to authenticated;
grant execute on function public.painel_lista_mover(uuid,text) to authenticated;

-- ============================================================
-- FIM — 29-lista-espera.sql
-- ============================================================
