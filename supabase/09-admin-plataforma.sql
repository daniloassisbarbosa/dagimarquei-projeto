-- ============================================================
-- DAGIMARQUEI — 09-admin-plataforma.sql
-- Fase 5 · etapa A — administrador da plataforma ("modo Deus")
-- Aprovado pelo dono em 17/11/2026 (registro v2.6/v2.7).
--
-- O que cria:
--   1. admins_plataforma — quem é admin (NADIE lê via API; só funções).
--   2. admin_log — histórico de TODA ação do admin (auditoria).
--   3. Campos de contrato nas barbearias: contrato_status
--      ('ativo'/'bloqueado') e contrato_validade (data; vazio = sem prazo).
--   4. barbearia_operante() — ativo + contrato em dia? (checagem no
--      servidor, no fuso da casa; expira SOZINHO na data).
--   5. Trava de contrato: com a barbearia suspensa, NADA é gravado
--      (agendamentos, pagamentos, despesas, cadastros) — gatilho único.
--      O app do cliente também recebe 'contrato_suspenso'.
--   6. Proteção do contrato: só o admin (ou o SQL Editor) muda
--      contrato_status/contrato_validade — o dono da barbearia não.
--   7. Funções do admin — TODAS exigem login de admin COM 2FA
--      (segundo fator TOTP; o token precisa vir com aal2):
--        admin_eu_sou()                  — "sou admin?" (sem aal2)
--        admin_listar_estabelecimentos() — lista + uso dos últimos 30 dias
--        admin_criar_estabelecimento()   — cria barbearia + acesso do dono
--        admin_alterar_contrato()        — bloquear/liberar/validade/renovar
--        admin_ver_log()                 — auditoria
--
-- Segurança: funções security definer; anon SEM concessão; RLS nas
-- tabelas novas sem nenhuma policy (ninguém lê direto); 2FA exigido
-- no servidor (não adianta burlar a tela).
--
-- O que NÃO toca: nada das fases 1–4 é recriado aqui, exceto as duas
-- funções do app do cliente (03), que ganham UMA checagem nova no
-- início (contrato suspenso). Corpos idênticos ao 03 vigente.
--
-- Idempotente: pode rodar mais de uma vez.
-- Rodar DEPOIS de 01, 02, 03, 05, 06, 07.
-- ============================================================

create extension if not exists pgcrypto with schema extensions;

-- ============================================================
-- 1) TABELAS DO ADMIN
-- ============================================================

create table if not exists public.admins_plataforma (
  user_id   uuid primary key references auth.users(id) on delete cascade,
  criado_em timestamptz not null default now()
);

create table if not exists public.admin_log (
  id       bigserial primary key,
  admin_id uuid not null,                 -- auth.users.id do admin
  acao     text not null,
  detalhe  jsonb not null default '{}'::jsonb,
  criado_em timestamptz not null default now()
);

create index if not exists idx_admin_log_recente
  on public.admin_log (id desc);

-- RLS SEM nenhuma policy: ninguém lê/gravam por API. Só as funções
-- security definer (que rodam como postgres) tocam nelas.
alter table public.admins_plataforma enable row level security;
alter table public.admin_log         enable row level security;

-- ============================================================
-- 2) CONTRATO NAS BARBEARIAS
-- ============================================================

alter table public.barbearias
  add column if not exists contrato_status text not null default 'ativo';
alter table public.barbearias
  add column if not exists contrato_validade date;

alter table public.barbearias drop constraint if exists contrato_status_valido;
alter table public.barbearias
  add constraint contrato_status_valido
  check (contrato_status in ('ativo','bloqueado'));

-- Quem está operante? (ativo + contrato liberado + dentro da validade,
-- tudo conferido no fuso da própria barbearia)
create or replace function public.barbearia_operante(p_barbearia_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select b.ativo
       and b.contrato_status = 'ativo'
       and (b.contrato_validade is null
            or b.contrato_validade >= (now() at time zone b.fuso)::date)
      from public.barbearias b
     where b.id = p_barbearia_id
  ), false);
$$;

-- ============================================================
-- 3) TRAVA DO CONTRATO — barbearia suspensa não grava NADA
--    (uma função só, aplicada como gatilho nas tabelas de trabalho;
--     vale para qualquer caminho: app, painel ou SQL do dia a dia)
-- ============================================================

create or replace function public.trava_contrato()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_bar uuid;
begin
  v_bar := coalesce(new.barbearia_id, old.barbearia_id);
  if v_bar is not null and not public.barbearia_operante(v_bar) then
    raise exception 'contrato_suspenso';
  end if;
  return coalesce(new, old);
end $$;

drop trigger if exists trg_contrato_agendamentos        on public.agendamentos;
drop trigger if exists trg_contrato_pagamentos          on public.pagamentos;
drop trigger if exists trg_contrato_despesas            on public.despesas;
drop trigger if exists trg_contrato_clientes            on public.clientes;
drop trigger if exists trg_contrato_profissionais       on public.profissionais;
drop trigger if exists trg_contrato_servicos            on public.servicos;
drop trigger if exists trg_contrato_prof_servicos       on public.profissional_servicos;
drop trigger if exists trg_contrato_escalas             on public.escalas;
drop trigger if exists trg_contrato_bloqueios           on public.bloqueios;
drop trigger if exists trg_contrato_acessos             on public.acessos_funcionarios;
drop trigger if exists trg_contrato_links               on public.links_acesso;

create trigger trg_contrato_agendamentos  before insert or update or delete on public.agendamentos
  for each row execute function public.trava_contrato();
create trigger trg_contrato_pagamentos    before insert or delete on public.pagamentos
  for each row execute function public.trava_contrato();
create trigger trg_contrato_despesas      before insert or delete on public.despesas
  for each row execute function public.trava_contrato();
create trigger trg_contrato_clientes      before insert or update or delete on public.clientes
  for each row execute function public.trava_contrato();
create trigger trg_contrato_profissionais before insert or update or delete on public.profissionais
  for each row execute function public.trava_contrato();
create trigger trg_contrato_servicos      before insert or update or delete on public.servicos
  for each row execute function public.trava_contrato();
create trigger trg_contrato_prof_servicos before insert or update or delete on public.profissional_servicos
  for each row execute function public.trava_contrato();
create trigger trg_contrato_escalas       before insert or update or delete on public.escalas
  for each row execute function public.trava_contrato();
create trigger trg_contrato_bloqueios     before insert or update or delete on public.bloqueios
  for each row execute function public.trava_contrato();
create trigger trg_contrato_acessos       before insert or update or delete on public.acessos_funcionarios
  for each row execute function public.trava_contrato();
create trigger trg_contrato_links         before insert or update or delete on public.links_acesso
  for each row execute function public.trava_contrato();

-- ============================================================
-- 4) PROTEÇÃO DO CONTRATO — só admin (ou SQL Editor, sem
--    contexto de requisição) muda contrato_status/validade
-- ============================================================

create or replace function public.protege_contrato_barbearia()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_g jsonb;
begin
  if new.contrato_status  is not distinct from old.contrato_status
     and new.contrato_validade is not distinct from old.contrato_validade then
    return new;                        -- contrato não foi tocado
  end if;
  if coalesce(current_setting('request.jwt.claims', true), '') = '' then
    return new;                        -- SQL Editor do dono do projeto
  end if;
  v_g := public.admin_guard();
  if coalesce((v_g->>'ok')::boolean, false) then
    return new;                        -- admin autenticado com 2FA
  end if;
  raise exception 'contrato_protegido';
end $$;

drop trigger if exists trg_protege_contrato on public.barbearias;
create trigger trg_protege_contrato before update on public.barbearias
  for each row execute function public.protege_contrato_barbearia();

-- A tela do dono não precisa (nem deve) poder editar a linha da
-- barbearia por API — o painel não usa isso e o contrato fica fora
-- do alcance do dono por camada extra.
revoke update on public.barbearias from authenticated;

-- ============================================================
-- 5) PORTA DO ADMIN — guarda comum (admin + 2FA no token)
-- ============================================================

create or replace function public.admin_guard()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid;
begin
  if coalesce(current_setting('request.jwt.claims', true), '') = '' then
    return jsonb_build_object('ok', false, 'erro', 'sem_jwt');
  end if;
  v_uid := auth.uid();
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_eh_admin');
  end if;
  if not exists (select 1 from public.admins_plataforma a where a.user_id = v_uid) then
    return jsonb_build_object('ok', false, 'erro', 'nao_eh_admin');
  end if;
  -- 2FA no servidor: o token precisa ter passado pelo segundo fator
  if coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then
    return jsonb_build_object('ok', false, 'erro', 'mfa_necessaria');
  end if;
  return jsonb_build_object('ok', true, 'admin_id', v_uid);
end $$;

-- "Sou admin?" — SEM exigir 2FA (a tela usa antes de oferecer o
-- cadastro do segundo fator; não devolve nenhum dado além do sim/não)
create or replace function public.admin_eu_sou()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid;
begin
  if coalesce(current_setting('request.jwt.claims', true), '') = '' then
    return jsonb_build_object('ok', false, 'erro', 'sem_jwt');
  end if;
  v_uid := auth.uid();
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  return jsonb_build_object('ok', true, 'eh_admin',
    exists (select 1 from public.admins_plataforma a where a.user_id = v_uid));
end $$;

-- ============================================================
-- 6) LISTAR ESTABELECIMENTOS (com uso dos últimos 30 dias)
-- ============================================================

create or replace function public.admin_listar_estabelecimentos()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_g jsonb;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;

  return jsonb_build_object('ok', true, 'estabelecimentos', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',                 b.id,
      'nome',               b.nome,
      'slug',               b.slug,
      'whatsapp',           b.whatsapp,
      'ativo',              b.ativo,
      'contrato_status',    b.contrato_status,
      'contrato_validade',  to_char(b.contrato_validade, 'YYYY-MM-DD'),
      'operante',           public.barbearia_operante(b.id),
      'dono_email', (select u.email
                       from public.usuarios_painel vp
                       join auth.users u on u.id = vp.user_id
                      where vp.barbearia_id = b.id and vp.ativo
                      limit 1),
      'profissionais_ativos', (select count(*) from public.profissionais p
                                where p.barbearia_id = b.id and p.ativo),
      'servicos_ativos',      (select count(*) from public.servicos s
                                where s.barbearia_id = b.id and s.ativo),
      'agendamentos_30d',     (select count(*) from public.agendamentos a
                                where a.barbearia_id = b.id
                                  and a.criado_em >= now() - interval '30 days'),
      'criado_em',          b.criado_em
    ) order by b.criado_em)
    from public.barbearias b), '[]'::jsonb));
end $$;

-- ============================================================
-- 7) CRIAR ESTABELECIMENTO (barbearia + acesso do dono de uma vez)
-- ============================================================

create or replace function public.admin_criar_estabelecimento(
  p_nome                    text,
  p_slug                    text,
  p_whatsapp                text,
  p_email_dono              text,
  p_senha_dono              text,
  p_cor                     text    default null,
  p_endereco                text    default null,
  p_instagram               text    default null,
  p_mensagem                text    default null,
  p_prazo_cancelamento_horas integer default 4,
  p_comissao_padrao_pct     numeric default 40,
  p_horarios                jsonb   default null,   -- [{"dia":2,"abre":"09:00","fecha":"19:00"}]
  p_dias_contrato           integer default null    -- null = sem prazo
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
  v_user_id uuid;
  v_bar_id  uuid;
  v_email   text;
  v_slug    text;
  v_zap     text;
  v_validade date;
  v_passo   text;
  e         jsonb;
  v_dia     integer;
  v_abre    time;
  v_fecha   time;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  -- ---------- validações (o servidor não confia na tela) ----------
  p_nome := btrim(coalesce(p_nome, ''));
  if length(p_nome) < 2 or length(p_nome) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;

  v_slug := lower(btrim(coalesce(p_slug, '')));
  if v_slug !~ '^[a-z0-9]([a-z0-9-]{0,38}[a-z0-9])?$'
     or v_slug in ('admin','painel','api','auth') then
    return jsonb_build_object('ok', false, 'erro', 'slug_invalido');
  end if;

  v_zap := coalesce(regexp_replace(coalesce(p_whatsapp, ''), '\D', '', 'g'), '');
  if length(v_zap) < 10 or length(v_zap) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'whatsapp_invalido');
  end if;

  v_email := lower(btrim(coalesce(p_email_dono, '')));
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(v_email) > 120 then
    return jsonb_build_object('ok', false, 'erro', 'email_invalido');
  end if;

  if length(coalesce(p_senha_dono, '')) < 8 or length(p_senha_dono) > 72 then
    return jsonb_build_object('ok', false, 'erro', 'senha_curta');
  end if;

  if p_comissao_padrao_pct is not null
     and (p_comissao_padrao_pct < 0 or p_comissao_padrao_pct > 100) then
    return jsonb_build_object('ok', false, 'erro', 'comissao_invalida');
  end if;

  if p_prazo_cancelamento_horas is null or p_prazo_cancelamento_horas < 0
     or p_prazo_cancelamento_horas > 720 then
    return jsonb_build_object('ok', false, 'erro', 'prazo_invalido');
  end if;

  if p_dias_contrato is not null
     and (p_dias_contrato < 1 or p_dias_contrato > 3660) then
    return jsonb_build_object('ok', false, 'erro', 'prazo_invalido');
  end if;

  -- horários: array [{"dia":0-6,"abre":"HH:MI","fecha":"HH:MI"}]
  if p_horarios is not null then
    if jsonb_typeof(p_horarios) <> 'array' then
      return jsonb_build_object('ok', false, 'erro', 'horarios_invalidos');
    end if;
    for e in select * from jsonb_array_elements(p_horarios) loop
      begin
        v_dia   := (e->>'dia')::integer;
        v_abre  := (e->>'abre')::time;
        v_fecha := (e->>'fecha')::time;
      exception when others then
        return jsonb_build_object('ok', false, 'erro', 'horarios_invalidos');
      end;
      if v_dia not between 0 and 6 or v_fecha <= v_abre then
        return jsonb_build_object('ok', false, 'erro', 'horarios_invalidos');
      end if;
    end loop;
  end if;

  if p_dias_contrato is not null then
    v_validade := (now() at time zone 'America/Sao_Paulo')::date + p_dias_contrato;
  end if;

  -- ---------- pré-checagens (nada criado ainda; mensagens claras) ----------
  if exists (select 1 from public.barbearias where slug = v_slug) then
    return jsonb_build_object('ok', false, 'erro', 'slug_em_uso');
  end if;
  if exists (select 1 from auth.users where lower(email) = v_email) then
    return jsonb_build_object('ok', false, 'erro', 'email_em_uso');
  end if;

  -- ---------- criação (TUDO ou NADA: se algo conflitar, o bloco
  -- reverte o que já foi gravado — nenhum usuário órfão) ----------
  v_user_id := gen_random_uuid();
  v_passo := 'usuario';
  begin
    insert into auth.users
      (instance_id, id, aud, role, email, encrypted_password,
       email_confirmed_at, confirmation_token, recovery_token,
       email_change, email_change_token_new,
       phone_change, phone_change_token,
       raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values
      ('00000000000000000000000000000000', v_user_id, 'authenticated', 'authenticated',
       v_email, crypt(p_senha_dono, gen_salt('bf', 10)),
       now(), encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now());

    -- identidade "email" (se o schema do projeto não aceitar o INSERT,
    -- segue sem ela — o login por e-mail+senha não depende disso)
    v_passo := 'identidade';
    begin
      insert into auth.identities
        (user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
      values
        (v_user_id, 'email', 'email',
         jsonb_build_object('sub', v_user_id::text, 'email', v_email),
         now(), now(), now());
    exception when others then
      null;
    end;

    v_passo := 'barbearia';
    insert into public.barbearias
      (nome, slug, cor_primaria, whatsapp, endereco, instagram,
       horarios_funcionamento, comissao_padrao_pct, prazo_cancelamento_horas,
       mensagem_apos_prazo, contrato_validade)
    values
      (p_nome, v_slug,
       coalesce(nullif(btrim(coalesce(p_cor, '')), ''), '#D4AF37'),
       v_zap,
       nullif(btrim(coalesce(p_endereco, '')), ''),
       nullif(btrim(coalesce(p_instagram, '')), ''),
       coalesce(p_horarios, '[]'::jsonb),
       p_comissao_padrao_pct,
       p_prazo_cancelamento_horas,
       nullif(btrim(coalesce(p_mensagem, '')), ''),
       v_validade)
    returning id into v_bar_id;

    v_passo := 'vinculo';
    insert into public.usuarios_painel (barbearia_id, user_id, papel)
    values (v_bar_id, v_user_id, 'dono');
  exception
    when unique_violation then
      -- capturar REVERTE tudo o que este bloco gravou (usuário incluído)
      return jsonb_build_object('ok', false, 'erro',
        case v_passo when 'usuario' then 'email_em_uso' else 'slug_em_uso' end);
  end;

  -- ---------- 4) auditoria (a senha NUNCA vai para o log) ----------
  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'criar_estabelecimento',
          jsonb_build_object('slug', v_slug, 'email_dono', v_email,
                             'dias_contrato', p_dias_contrato));

  return jsonb_build_object('ok', true, 'barbearia', jsonb_build_object(
    'id', v_bar_id, 'slug', v_slug, 'email_dono', v_email,
    'contrato_validade', to_char(v_validade, 'YYYY-MM-DD')));
end $$;

-- ============================================================
-- 8) ALTERAR CONTRATO — bloquear / liberar / validade / renovar
--    p_acao: 'bloquear' | 'liberar' | 'definir_validade' | 'renovar_dias'
--    p_valor: p/ definir_validade: 'YYYY-MM-DD' ou 'nunca';
--             p/ renovar_dias: '30','60','90','180','365',...
-- ============================================================

create or replace function public.admin_alterar_contrato(
  p_slug  text,
  p_acao  text,
  p_valor text default null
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
  v_bar     public.barbearias%rowtype;
  v_status  text;
  v_validade date;
  v_valor   text;
  v_dias    integer;
  v_hoje    date;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  select * into v_bar from public.barbearias where slug = lower(btrim(coalesce(p_slug, '')));
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  v_hoje := (now() at time zone v_bar.fuso)::date;
  v_status := v_bar.contrato_status;
  v_validade := v_bar.contrato_validade;

  case btrim(coalesce(p_acao, ''))
    when 'bloquear' then
      v_status := 'bloqueado';
    when 'liberar' then
      v_status := 'ativo';
    when 'definir_validade' then
      v_valor := lower(btrim(coalesce(p_valor, '')));
      if v_valor in ('', 'nunca', 'sem-prazo', 'sem prazo') then
        v_validade := null;
      else
        begin
          v_validade := v_valor::date;
        exception when others then
          return jsonb_build_object('ok', false, 'erro', 'data_invalida');
        end;
        if v_validade < v_hoje then
          return jsonb_build_object('ok', false, 'erro', 'data_invalida');
        end if;
      end if;
    when 'renovar_dias' then
      begin
        v_dias := btrim(coalesce(p_valor, ''))::integer;
      exception when others then
        return jsonb_build_object('ok', false, 'erro', 'prazo_invalido');
      end;
      if v_dias < 1 or v_dias > 3660 then
        return jsonb_build_object('ok', false, 'erro', 'prazo_invalido');
      end if;
      -- renova a partir de hoje (ou da validade futura, o que for maior)
      v_validade := greatest(coalesce(v_bar.contrato_validade, v_hoje), v_hoje) + v_dias;
    else
      return jsonb_build_object('ok', false, 'erro', 'acao_invalida');
  end case;

  update public.barbearias
     set contrato_status  = v_status,
         contrato_validade = v_validade
   where id = v_bar.id;

  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'contrato_' || btrim(p_acao),
          jsonb_build_object('slug', v_bar.slug, 'valor', p_valor,
                             'resultado', jsonb_build_object(
                               'status', v_status, 'validade', v_validade)));

  return jsonb_build_object('ok', true, 'barbearia', jsonb_build_object(
    'slug', v_bar.slug, 'contrato_status', v_status,
    'contrato_validade', to_char(v_validade, 'YYYY-MM-DD'),
    'operante', public.barbearia_operante(v_bar.id)));
end $$;

-- ============================================================
-- 9) VER LOG DE AUDITORIA
-- ============================================================

create or replace function public.admin_ver_log(p_limite integer default 100)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_g    jsonb;
  v_max  integer;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;

  v_max := greatest(1, least(coalesce(p_limite, 100), 500));

  return jsonb_build_object('ok', true, 'log', coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', l.id, 'acao', l.acao, 'detalhe', l.detalhe,
             'criado_em', l.criado_em)
             order by l.id desc)
      from (select * from public.admin_log order by id desc limit v_max) l
  ), '[]'::jsonb));
end $$;

-- ============================================================
-- 10) QUEM PODE CHAMAR O QUÊ
--     (o Supabase concede EXECUTE ao anon por default — revogar!
--      lição registrada no 05/06)
-- ============================================================

revoke execute on function public.barbearia_operante(uuid)         from public, anon, authenticated;
revoke execute on function public.admin_guard()                   from public, anon, authenticated;
revoke execute on function public.admin_eu_sou()                  from public, anon;
revoke execute on function public.admin_listar_estabelecimentos() from public, anon;
revoke execute on function public.admin_criar_estabelecimento(text,text,text,text,text,text,text,text,text,integer,numeric,jsonb,integer) from public, anon;
revoke execute on function public.admin_alterar_contrato(text,text,text) from public, anon;
revoke execute on function public.admin_ver_log(integer)          from public, anon;

grant execute on function public.admin_eu_sou()                  to authenticated;
grant execute on function public.admin_listar_estabelecimentos() to authenticated;
grant execute on function public.admin_criar_estabelecimento(text,text,text,text,text,text,text,text,text,integer,numeric,jsonb,integer) to authenticated;
grant execute on function public.admin_alterar_contrato(text,text,text) to authenticated;
grant execute on function public.admin_ver_log(integer)          to authenticated;

-- ============================================================
-- 11) APP DO CLIENTE — as 2 funções do 03 ganham a checagem de
--     contrato no início (corpos idênticos + 3 linhas novas)
-- ============================================================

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

  -- NOVO (09): contrato suspenso ou fora da validade → sem grade
  if not public.barbearia_operante(v_bar.id) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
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

  -- NOVO (09): contrato suspenso ou fora da validade → não agenda
  if not public.barbearia_operante(v_bar.id) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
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

-- concessões dessas duas: iguais às do 03 (anon + authenticated)
revoke execute on function public.calcular_horarios_livres(text, date, uuid, uuid) from public;
revoke execute on function public.criar_agendamento_publico(text, uuid, uuid, timestamptz, text, text, text) from public;
grant execute on function public.calcular_horarios_livres(text, date, uuid, uuid) to anon, authenticated;
grant execute on function public.criar_agendamento_publico(text, uuid, uuid, timestamptz, text, text, text) to anon, authenticated;

-- ============================================================
-- FIM — 09-admin-plataforma.sql
-- Etapa B (ver como parceiro) e Etapa C (financeiro da plataforma)
-- serão arquivos 10/11 — nunca misture nesta fundação.
-- ============================================================
