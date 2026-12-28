-- ============================================================
-- DAGIMARQUEI — 36-religar-2fa-admin.sql
-- Rodada docs/40 (auditoria de 28/12/2026):
--
--   RELIGA a exigência de 2FA no servidor para o admin (aal2).
--   A causa do "2FA não funcionava" era o admin.html chamando rotas
--   antigas (/auth/v1/mfa/*); o GoTrue v2.200 usa /auth/v1/factors.
--   O admin.html corrigido (mesma rodada) faz o cadastro e o desafio
--   TOTP corretos.
--
--   ORDEM OBRIGATÓRIA:
--     1) publicar o admin.html corrigido na Vercel e esperar Ready;
--     2) entrar em /admin UMA vez (senha → cadastrar Google
--        Authenticator se ainda não tiver → confirmar código);
--     3) SÓ ENTÃO rodar este arquivo inteiro no SQL Editor.
--
--   Se precisar voltar atrás (emergência), rode uma linha:
--     update public.admin_flags set valor = 'false' where chave = 'mfa_exigido';
-- ============================================================

insert into public.admin_flags (chave, valor, atualizado_em)
values ('mfa_exigido', 'true', now())
on conflict (chave) do update
  set valor = excluded.valor, atualizado_em = now();

-- conferência
select case
  when exists (select 1 from public.admin_flags
                where chave = 'mfa_exigido' and valor = 'true')
  then 'OK: 2FA do admin EXIGIDO no servidor (aal2)'
  else 'ATENCAO: interruptor nao ficou true'
end as conferencia;

-- ============================================================
-- FIM — 36-religar-2fa-admin.sql
-- ============================================================
