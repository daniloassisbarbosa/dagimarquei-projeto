-- ============================================================
-- DAGIMARQUEI — 16-admin-mfa-interruptor.sql
-- Fase 5A · ajuste pedido pelo dono em 20/11/2026: "testei o acesso
-- ao admin ainda está pedindo 2FA, podemos tirar por enquanto".
--
-- Causa raiz (ticket aberto no suporte do Supabase em 18/11): o
-- GoTrue em execução não registra as rotas /auth/v1/mfa/* (404),
-- então NINGUÉM consegue completar o segundo fator — e o
-- admin_guard() do SQL 09 recusa todo token sem aal2
-- ('mfa_necessaria'). O admin fica travado na tela de login.
--
-- O que este arquivo entrega:
--
--   1) Tabela admin_flags (só o servidor lê) com a chave
--      'mfa_exigido' = 'false'  → o guard para de exigir o 2º fator
--      POR ENQUANTO (entrada só com e-mail + senha).
--
--   2) admin_guard() reescrita: MESMAS checagens de sempre (jwt,
--      conta admin, tabela admins_plataforma) e a exigência de aal2
--      passa a depender da flag. Sem a flag (ou valor qualquer que
--      não seja 'false') o comportamento é o antigo: exige aal2 —
--      default SEGURO.
--
-- Para RELIGAR o 2FA quando o suporte do Supabase consertar as
-- rotas MFA (o admin.html volta a pedir o código sozinho — a tela
-- detecta), basta rodar UMA linha no SQL Editor:
--
--   update public.admin_flags set valor = 'true'
--     where chave = 'mfa_exigido';
--
-- Ordem: rodar DEPOIS do 09. Idempotente (rodar de novo volta a
-- deixar o acesso só com senha — é o propósito do arquivo).
-- ============================================================

-- ------------------------------------------------------------
-- 1) INTERRUPTOR (RLS ligada; só as funções security definer leem)
-- ------------------------------------------------------------
create table if not exists public.admin_flags (
  chave         text primary key,
  valor         text not null,
  atualizado_em timestamptz not null default now()
);
alter table public.admin_flags enable row level security;
revoke all on public.admin_flags from anon, authenticated;

insert into public.admin_flags (chave, valor)
values ('mfa_exigido', 'false')
on conflict (chave) do update
  set valor = excluded.valor, atualizado_em = now();

-- ------------------------------------------------------------
-- 2) admin_guard() — mesmo guard do SQL 09, agora com interruptor
-- ------------------------------------------------------------
create or replace function public.admin_guard()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid   uuid;
  v_exigir text;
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
  -- 2FA no servidor: só se o interruptor pedir. Sem a flag ou com
  -- qualquer valor diferente de 'false', EXIGE aal2 (como antes).
  v_exigir := coalesce(
    (select f.valor from public.admin_flags f where f.chave = 'mfa_exigido'),
    'true');
  if v_exigir <> 'false' and coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then
    return jsonb_build_object('ok', false, 'erro', 'mfa_necessaria');
  end if;
  return jsonb_build_object('ok', true, 'admin_id', v_uid);
end $$;

-- ============================================================
-- FIM — 16-admin-mfa-interruptor.sql
-- ============================================================
