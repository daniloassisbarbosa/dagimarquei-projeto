-- ============================================================
-- DAGIMARQUEI — 21-consertar-acesso.sql
-- O «Consertar acesso» do guia docs/17 (23/11/2026).
--
-- Serve para os 3 travamentos de login de uma vez:
--   A) o e-mail EXISTE mas ficou SEM CONFIRMAR (o login recusa e
--      fala em confirmação — causa do SQL 08 em 17/11);
--   B) SENHA ESQUECIDA (troca a senha aqui, sem depender de e-mail);
--   C) o login existe mas está SEM VÍNCULO com a barbearia (a tela
--      diz "Este acesso não está ligado a nenhuma barbearia").
--
-- COMO USAR (2 passos):
--   1) No Supabase → SQL Editor: EDITE AS 3 LINHAS do bloco AJUSTES
--      abaixo — o e-mail da conta, a senha nova e o slug da
--      barbearia (o mesmo do endereço do cliente: /b/<slug>).
--   2) Rode (Run). No final o aviso deve dizer:
--      "OK: acesso consertado — entre no painel com ...".
--
-- Pode rodar quantas vezes quiser (idempotente).
-- ============================================================

do $$
declare
  ------------------- AJUSTES — EDITE ESTAS 3 LINHAS -------------------
  v_email text := 'COLOQUE-O-EMAIL-DA-CONTA-AQUI';
  v_senha text := 'COLOQUE-A-SENHA-NOVA-AQUI';
  v_slug  text := 'COLOQUE-O-SLUG-DA-BARBEARIA-AQUI';
  -----------------------------------------------------------------------
  v_id  uuid;
  v_bar uuid;
begin
  select id into v_id from auth.users where lower(email) = lower(v_email);

  if v_id is null then
    raise notice 'FALHOU: o usuario % NAO existe no Supabase. Crie em Authentication → Users → Add user → Create new user (marque Auto Confirm User) e rode este SQL de novo.', v_email;
  else
    select id into v_bar from public.barbearias where slug = lower(v_slug);
    if v_bar is null then
      raise notice 'FALHOU: nao achei barbearia com slug % — confira o slug (o mesmo do site do cliente: /b/<slug>).', v_slug;
    else
      -- A) confirma o e-mail + B) troca a senha
      update auth.users
         set email_confirmed_at = coalesce(email_confirmed_at, now()),
             encrypted_password = crypt(v_senha, gen_salt('bf', 10)),
             updated_at         = now()
       where id = v_id;

      -- C) garante o vínculo de dono com a casa
      insert into public.usuarios_painel (barbearia_id, user_id, papel)
      values (v_bar, v_id, 'dono')
      on conflict (user_id) do update
        set barbearia_id = excluded.barbearia_id,
            papel        = 'dono',
            ativo        = true;

      if exists (select 1 from public.usuarios_painel
                  where user_id = v_id and barbearia_id = v_bar
                    and papel = 'dono' and ativo) then
        raise notice 'OK: acesso consertado — entre no painel com % e a senha nova.', v_email;
      else
        raise notice 'FALHOU: vinculo nao gravado — rode de novo.';
      end if;
    end if;
  end if;
end $$;

-- ============================================================
-- FIM — 21-consertar-acesso.sql
-- ============================================================
