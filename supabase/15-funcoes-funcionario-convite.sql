-- ============================================================
-- DAGIMARQUEI — 15-funcoes-funcionario-convite.sql
-- Fase 4F: o PARCEIRO gera um LINK DE CONVITE e o FUNCIONÁRIO
-- cria o PRÓPRIO PIN no primeiro acesso (pedido do dono em
-- 20/11/2026: "parceiro geraria um link de acesso ao funcionário,
-- no primeiro acesso ele cria um pin que fica gravado, caso
-- esquecer a senha o parceiro consegue redefinir").
--
-- O que este arquivo entrega:
--
--   painel_gerar_convite_pin(p_profissional_id) — o dono gera o
--     convite na Equipe: cria um token de 64 caracteres, guarda
--     SÓ O HASH no banco (mesmo padrão D1.3 dos links do cliente)
--     e devolve o token em texto UMA VEZ para a tela montar o link
--     (o dono manda por WhatsApp). Vale 24 horas e só pode ser
--     usado 1 vez. Gerar um convite novo anula os anteriores
--     pendentes do mesmo profissional (o último link é o válido).
--
--   prof_ver_convite(p_token) — o site do PAINEL mostra "Olá, Fulano,
--     crie seu PIN para a Barbearia X" com o prazo. Anônima: o
--     funcionário abre o link sem estar logado. Não devolve nada
--     além dos nomes e do prazo.
--
--   prof_criar_pin_por_convite(p_token, p_pin) — cria o PIN do
--     funcionário: MESMA mecânica do SQL 12 (login oculto no auth,
--     vínculo de painel, pin_hash bcrypt + pin_sha256 de busca,
--     PIN único entre todas as casas, destrava a guarda de erros)
--     e marca o convite como usado. Se a pessoa já tinha PIN, o
--     convite SUBSTITUI (é o caminho do "esqueceu a senha").
--
-- Ordem: rodar DEPOIS do 12 (PIN do profissional). Idempotente.
-- ============================================================

-- ------------------------------------------------------------
-- TABELA DOS CONVITES (só o servidor acessa — RLS ligada)
-- ------------------------------------------------------------
create table if not exists public.convites_pin (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  profissional_id uuid not null references public.profissionais(id) on delete cascade,
  token_hash      text not null unique check (char_length(token_hash) = 64),
  expira_em       timestamptz not null,
  usado_em        timestamptz,
  criado_em       timestamptz not null default now()
);
alter table public.convites_pin enable row level security;
revoke all on public.convites_pin from anon, authenticated;

-- ------------------------------------------------------------
-- GERAR CONVITE (dono, Equipe → "Gerar convite")
-- ------------------------------------------------------------
create or replace function public.painel_gerar_convite_pin(
  p_profissional_id uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions, auth
as $$
declare
  v_bar     uuid;
  v_prof    public.profissionais%rowtype;
  v_token   text;
  v_sha     text;
  v_exp     timestamptz;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null or public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select * into v_prof from public.profissionais
    where id = p_profissional_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
  end if;
  if not v_prof.ativo then
    return jsonb_build_object('ok', false, 'erro', 'profissional_inativo');
  end if;

  -- token novo (o texto existe SÓ nesta resposta — o banco guarda o hash)
  v_token := encode(gen_random_bytes(32), 'hex');
  v_sha   := encode(digest(v_token, 'sha256'), 'hex');
  v_exp   := now() + interval '24 hours';

  -- convites anteriores pendentes deste profissional expiram na hora:
  -- o último link gerado é o único válido (quem gerou de novo autorizou)
  update public.convites_pin
     set expira_em = now()
   where profissional_id = p_profissional_id
     and usado_em is null
     and expira_em > now();

  insert into public.convites_pin
    (barbearia_id, profissional_id, token_hash, expira_em)
  values
    (v_bar, p_profissional_id, v_sha, v_exp);

  return jsonb_build_object(
    'ok', true,
    'profissional', v_prof.nome,
    'token', v_token,
    'expira_em', to_char(v_exp at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
end $$;

-- ------------------------------------------------------------
-- VER O CONVITE (a tela "?convite=…" do painel — anônima)
-- devolve só o necessário: nomes e prazo. Nada mais.
-- ------------------------------------------------------------
create or replace function public.prof_ver_convite(
  p_token text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_hash  text;
  v_c     public.convites_pin%rowtype;
  v_prof  public.profissionais%rowtype;
  v_bar   public.barbearias%rowtype;
begin
  -- token nulo/vazio: recusa ANTES de tocar no banco
  if btrim(coalesce(p_token, '')) = '' then
    return jsonb_build_object('ok', false, 'erro', 'convite_invalido');
  end if;

  v_hash := encode(digest(btrim(p_token), 'sha256'), 'hex');
  select * into v_c from public.convites_pin where token_hash = v_hash limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'convite_invalido');
  end if;
  if v_c.usado_em is not null then
    return jsonb_build_object('ok', false, 'erro', 'convite_usado');
  end if;
  if v_c.expira_em <= now() then
    return jsonb_build_object('ok', false, 'erro', 'convite_expirado');
  end if;

  select * into v_prof from public.profissionais where id = v_c.profissional_id;
  select * into v_bar  from public.barbearias   where id = v_c.barbearia_id;
  if v_prof.id is null or not v_prof.ativo or v_bar.id is null then
    return jsonb_build_object('ok', false, 'erro', 'convite_invalido');
  end if;

  return jsonb_build_object(
    'ok', true,
    'profissional', v_prof.nome,
    'barbearia', v_bar.nome,
    'expira_em', to_char(v_c.expira_em at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'));
end $$;

-- ------------------------------------------------------------
-- CRIAR O PIN PELO CONVITE (o funcionário, no link — anônima)
-- MESMA mecânica do SQL 12 (B1): login oculto + vínculo + bcrypt +
-- sha de busca + PIN único + destrava a guarda. Convite vira "usado".
-- ------------------------------------------------------------
create or replace function public.prof_criar_pin_por_convite(
  p_token text,
  p_pin   text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions, auth
as $$
declare
  v_hash  text;
  v_c     public.convites_pin%rowtype;
  v_prof  public.profissionais%rowtype;
  v_bar   public.barbearias%rowtype;
  v_sha   text;
  v_outro uuid;
  v_uid   uuid;
  v_email text;
  v_pepper constant text := 'dpf::v1::DagiMarquei::pin';
begin
  -- validações ANTES de tocar no banco
  if btrim(coalesce(p_token, '')) = '' then
    return jsonb_build_object('ok', false, 'erro', 'convite_invalido');
  end if;
  p_pin := btrim(coalesce(p_pin, ''));
  if p_pin !~ '^\d{6}$' then
    return jsonb_build_object('ok', false, 'erro', 'pin_invalido');
  end if;

  v_hash := encode(digest(btrim(p_token), 'sha256'), 'hex');
  select * into v_c from public.convites_pin where token_hash = v_hash limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'convite_invalido');
  end if;
  if v_c.usado_em is not null then
    return jsonb_build_object('ok', false, 'erro', 'convite_usado');
  end if;
  if v_c.expira_em <= now() then
    return jsonb_build_object('ok', false, 'erro', 'convite_expirado');
  end if;

  select * into v_prof from public.profissionais where id = v_c.profissional_id;
  select * into v_bar  from public.barbearias   where id = v_c.barbearia_id;
  if v_prof.id is null or not v_prof.ativo or v_bar.id is null then
    return jsonb_build_object('ok', false, 'erro', 'convite_invalido');
  end if;

  v_sha := encode(digest(p_pin || v_pepper, 'sha256'), 'hex');

  -- PIN precisa ser único entre os acessos ativos (qualquer casa)
  select af.profissional_id into v_outro
    from public.acessos_funcionarios af
   where af.pin_sha256 = v_sha and af.ativo
     and af.profissional_id <> v_prof.id
   limit 1;
  if v_outro is not null then
    return jsonb_build_object('ok', false, 'erro', 'pin_em_uso');
  end if;

  -- usuário oculto do profissional no auth (senha = PIN) — padrão do SQL 12
  v_email := 'prof-' || v_prof.id || '@painel.dagimarquei.app';

  select id into v_uid from auth.users where lower(email) = lower(v_email) limit 1;
  if v_uid is null then
    v_uid := gen_random_uuid();
    insert into auth.users
      (instance_id, id, aud, role, email, encrypted_password,
       email_confirmed_at, confirmation_token, recovery_token,
       email_change, email_change_token_new,
       phone_change, phone_change_token,
       raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values
      ('00000000000000000000000000000000', v_uid, 'authenticated', 'authenticated',
       lower(v_email), crypt(p_pin, gen_salt('bf', 10)),
       now(), encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       '{"provider":"email","providers":["email"]}'::jsonb,
       '{"painel":"funcionario"}'::jsonb, now(), now());
    begin
      insert into auth.identities
        (user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
      values
        (v_uid, 'email', 'email',
         jsonb_build_object('sub', v_uid::text, 'email', lower(v_email)),
         now(), now(), now());
    exception when others then
      null;
    end;
  else
    update auth.users set
      encrypted_password   = crypt(p_pin, gen_salt('bf', 10)),
      email_confirmed_at   = coalesce(email_confirmed_at, now()),
      raw_user_meta_data   = '{"painel":"funcionario"}'::jsonb,
      updated_at           = now()
     where id = v_uid;
  end if;

  -- vínculo de painel (security definer: o servidor cria, como no 12)
  insert into public.usuarios_painel
    (barbearia_id, user_id, papel, profissional_id, ativo)
  values
    (v_c.barbearia_id, v_uid, 'funcionario', v_prof.id, true)
  on conflict (user_id) do update
    set papel           = 'funcionario',
        profissional_id = excluded.profissional_id,
        barbearia_id    = excluded.barbearia_id,
        ativo           = true;

  -- acesso (bcrypt real + sha de busca), zerando travas antigas
  insert into public.acessos_funcionarios
    (barbearia_id, profissional_id, pin_hash, pin_sha256,
     tentativas_erradas, bloqueado_ate, ativo)
  values
    (v_c.barbearia_id, v_prof.id,
     crypt(p_pin, gen_salt('bf')), v_sha, 0, null, true)
  on conflict (profissional_id) do update
    set pin_hash           = excluded.pin_hash,
        pin_sha256         = excluded.pin_sha256,
        tentativas_erradas = 0,
        bloqueado_ate      = null,
        ativo              = true,
        atualizado_em      = now();

  -- criar PIN também destrava a guarda global (mesmo efeito do SQL 12)
  update public.acessos_pin_guard
     set erros = 0, janela_inicio = null, bloqueado_ate = null, atualizado_em = now()
   where id = 1;

  -- o convite só pode ser usado 1 vez
  update public.convites_pin
     set usado_em = now()
   where id = v_c.id and usado_em is null;

  return jsonb_build_object(
    'ok', true,
    'barbearia', v_bar.nome,
    'profissional', v_prof.nome);
end $$;

-- ------------------------------------------------------------
-- QUEM PODE CHAMAR
-- ------------------------------------------------------------
revoke execute on function public.painel_gerar_convite_pin(uuid) from public, anon;
revoke execute on function public.prof_ver_convite(text) from public;
revoke execute on function public.prof_criar_pin_por_convite(text, text) from public;
grant execute on function public.painel_gerar_convite_pin(uuid) to authenticated;
grant execute on function public.prof_ver_convite(text) to anon, authenticated;
grant execute on function public.prof_criar_pin_por_convite(text, text) to anon, authenticated;

-- ============================================================
-- FIM — 15-funcoes-funcionario-convite.sql
-- ============================================================
