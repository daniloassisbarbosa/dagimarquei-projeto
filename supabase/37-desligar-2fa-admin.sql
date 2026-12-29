-- ============================================================
-- DAGIMARQUEI — 37-desligar-2fa-admin.sql
-- Pedido do dono em 28/12/2026: «remova o 2fa, por enquanto,
-- não acessa». Este arquivo DESLIGA a exigência de 2FA no
-- servidor para o admin (volta a entrar só com e-mail + senha).
--
-- Rodar inteiro no SQL Editor (idempotente). O admin.html novo
-- (login só com senha) precisa estar publicado — já está.
-- Para religar no futuro: rodar o 36 depois de cadastrar o TOTP.
-- ============================================================

insert into public.admin_flags (chave, valor, atualizado_em)
values ('mfa_exigido', 'false', now())
on conflict (chave) do update
  set valor = excluded.valor, atualizado_em = now();

select case
  when exists (select 1 from public.admin_flags
                where chave = 'mfa_exigido' and valor = 'false')
  then 'OK: 2FA do admin DESLIGADO — entrada só com e-mail e senha'
  else 'ATENCAO: interruptor nao ficou false'
end as conferencia;

-- ============================================================
-- FIM — 37-desligar-2fa-admin.sql
-- ============================================================
