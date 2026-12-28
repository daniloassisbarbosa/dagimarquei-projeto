-- ============================================================
-- DAGIMARQUEI — 08-consertar-login-dono.sql
-- Conserta o acesso ao painel em 1 execução (nada mais é tocado).
--
-- Causa descoberta em 17/11/2026: o usuário dono-teste@example.com
-- EXISTE no Supabase e a senha está CERTA — mas o e-mail ficou
-- SEM CONFIRMAR (na criação em Authentication → Users o
-- "Auto Confirm User" não foi marcado). O Supabase recusa o login
-- ("Email not confirmed") e o painel diz "E-mail ou senha
-- incorretos". Já o dono@navalhanobre.com NUNCA existiu — era só o
-- e-mail de EXEMPLO do guia (docs/01, Passo 4).
--
-- O que este script faz, de uma vez:
--   1. CONFIRMA o e-mail do usuário (era o bloqueio real);
--   2. PADRONIZA a senha para DagiTeste#2026kQ (fim de qualquer dúvida);
--   3. GARANTE o vínculo dono ↔ barbearia Navalha Nobre (sem ele o
--      painel abriria com "Usuário sem barbearia vinculada");
--   4. Devolve no final uma linha de conferência — deve dizer:
--      "OK: login pronto".
--
-- Pode rodar quantas vezes quiser (idempotente).
-- ============================================================

do $$
declare
  v_email  text := 'dono-teste@example.com';
  v_senha  text := 'DagiTeste#2026kQ';
  v_bar    uuid := '11111111-1111-1111-1111-111111111111';   -- Navalha Nobre
  v_id     uuid;
begin
  select id into v_id from auth.users where lower(email) = v_email;

  if v_id is null then
    raise notice 'NAO ACHEI o usuario % no Supabase — nada foi mudado.', v_email;
  else
    -- 1) Confirma o e-mail  +  2) Padroniza a senha (bcrypt via pgcrypto)
    update auth.users
       set email_confirmed_at = coalesce(email_confirmed_at, now()),
           encrypted_password = crypt(v_senha, gen_salt('bf', 10)),
           updated_at         = now()
     where id = v_id;

    -- 3) Vínculo de dono (se já existir para este usuário, ajusta)
    insert into public.usuarios_painel (barbearia_id, user_id, papel)
    values (v_bar, v_id, 'dono')
    on conflict (user_id) do update
      set barbearia_id = excluded.barbearia_id,
          papel        = 'dono',
          ativo        = true;
  end if;
end $$;

-- 4) Conferência — deve devolver UMA linha com resultado = OK
select case
         when u.id is null
           then 'FALHOU: usuario nao existe no Supabase — me avise'
         when u.email_confirmed_at is null
           then 'FALHOU: e-mail ainda sem confirmar — rode de novo'
         when v.user_id is null
           then 'FALHOU: vinculo nao criado — rode de novo'
         else 'OK: login pronto — dono-teste@example.com / DagiTeste#2026kQ'
       end as resultado
  from auth.users u
  left join public.usuarios_painel v on v.user_id = u.id
 where lower(u.email) = 'dono-teste@example.com'
union all
select 'FALHOU: usuario nao existe no Supabase — me avise'
  where not exists (select 1 from auth.users where lower(email) = 'dono-teste@example.com');

-- ============================================================
-- FIM — 08-consertar-login-dono.sql
-- ============================================================
