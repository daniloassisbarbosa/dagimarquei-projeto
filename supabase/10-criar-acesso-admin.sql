-- ============================================================
-- DAGIMARQUEI — 10-criar-acesso-admin.sql (v2 — 17/11/2026)
-- Cria (ou ajusta) o SEU acesso de administrador da plataforma.
--
-- v2: a conferência final NÃO depende mais do e-mail que você digitou.
--     (Na v1 ela procurava pelo e-mail de exemplo e dava "FALHOU: conta
--     do e-mail nao encontrada" MESMO quando a conta tinha sido criada
--     com sucesso. Agora ela lista quem é admin — nada para editar.)
--
-- ANTES DE RODAR: edite as 2 linhas marcadas no início do bloco
-- (e-mail e senha que você quer usar no /admin.html).
--
-- O que faz:
--   1. Se o e-mail NÃO existe no Supabase: cria a conta de acesso
--      (já confirmada — sem pegadinha de "Auto Confirm").
--   2. Se o e-mail JÁ existe: padroniza a senha e confirma o e-mail.
--   3. Marca a conta como ADMIN da plataforma (admins_plataforma).
--   4. Devolve uma linha de conferência — deve dizer "OK: admin pronto".
--
-- O 2FA (Google Authenticator) você cadastra no primeiro acesso à
-- tela /admin.html — a tela guia (QR code). Plano B no docs/08.
--
-- Pode rodar mais de uma vez (idempotente).
-- ============================================================

do $$
declare
  -- ======= EDITE AS 2 LINHAS ABAIXO ANTES DE RODAR =======
  v_email text := 'SEU-EMAIL@SEU-DOMINIO.com';
  v_senha text := 'ESCOLHA-UMA-SENHA-DE-PELO-MENOS-8-CARACTERES';
  -- =======================================================
  v_id    uuid;
begin
  if v_email like 'SEU-EMAIL%' or v_senha like 'ESCOLHA%' then
    raise notice 'PARE: edite o e-mail e a senha no inicio do script antes de rodar.';
    return;
  end if;
  if length(v_senha) < 8 then
    raise notice 'PARE: a senha precisa ter pelo menos 8 caracteres.';
    return;
  end if;

  select id into v_id from auth.users where lower(email) = lower(v_email);

  if v_id is null then
    -- cria a conta de acesso (igual ao 08, já validado no projeto)
    v_id := gen_random_uuid();
    insert into auth.users
      (instance_id, id, aud, role, email, encrypted_password,
       email_confirmed_at, confirmation_token, recovery_token,
       email_change, email_change_token_new,
       phone_change, phone_change_token,
       raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values
      ('00000000000000000000000000000000', v_id, 'authenticated', 'authenticated',
       lower(btrim(v_email)), crypt(v_senha, gen_salt('bf', 10)),
       now(), encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now());

    -- identidade "email" (se o schema não aceitar, o login por senha segue ok)
    begin
      insert into auth.identities
        (user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
      values
        (v_id, 'email', 'email',
         jsonb_build_object('sub', v_id::text, 'email', lower(btrim(v_email))),
         now(), now(), now());
    exception when others then
      null;
    end;
  else
    -- conta já existia: padroniza senha e confirma e-mail
    update auth.users
       set encrypted_password = crypt(v_senha, gen_salt('bf', 10)),
           email_confirmed_at = coalesce(email_confirmed_at, now()),
           updated_at         = now()
     where id = v_id;
  end if;

  -- marca como ADMIN da plataforma
  insert into public.admins_plataforma (user_id)
  values (v_id)
  on conflict (user_id) do nothing;
end $$;

-- Conferência — deve devolver UMA linha com resultado = OK
-- (v2: não precisa editar nada aqui — ela mostra o e-mail de cada admin)
select case
         when count(*) = 0
           then 'FALHOU: nenhuma conta de admin encontrada — rode o script de novo'
         when count(*) filter (where u.email_confirmed_at is null) > 0
           then 'FALHOU: e-mail de admin sem confirmar — rode o script de novo'
         else 'OK: admin pronto (' || string_agg(u.email, ', ' order by u.email)
              || ') — entre em /admin.html com esse e-mail e senha e cadastre o 2FA'
       end as resultado
  from public.admins_plataforma a
  join auth.users u on u.id = a.user_id;

-- ============================================================
-- FIM — 10-criar-acesso-admin.sql
-- ============================================================
