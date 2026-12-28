-- ============================================================
-- DAGIMARQUEI — 06-reforco-seguranca.sql
-- Fase 3 (parte 1) · delta de segurança para o projeto JÁ instalado
--
-- Por que existe: a validação por API descobriu 2 furos pequenos
-- mas reais. Rodar este arquivo UMA vez fecha os dois.
--
--   FURO 1 — o Supabase concede EXECUTE das funções ao papel `anon`
--     POR PADRÃO. O revoke "from public" (no 05) não desfaz isso.
--    Resultado: o anônimo executava a função — que se recusava com
--     'nao_autenticado', então nenhum dado vazava; mas o correto é
--     o PostgREST nem deixar chegar. Aqui tiramos a concessão.
--
--   FURO 2 — a policy `dono_cria_proprio_vinculo` (do 01) deixava
--     QUALQUER usuário autenticado se cadastrar como dono de
--     qualquer barbearia cujo UUID ele conhecesse (self-insert).
--     Aqui removemos a policy. O vínculo de dono passa a nascer
--     só pelo SQL Editor (como você já fez no Passo 4 da Fase 1).
--     O 01-schema.sql novo já nasce sem essa policy.
--
-- Idempotente: pode rodar mais de uma vez.
-- ============================================================

-- FURO 2: ninguém se auto-vincula mais como dono de nada
drop policy if exists dono_cria_proprio_vinculo on public.usuarios_painel;

-- FURO 1: anônimo perde a concessão de executar as funções do painel
revoke execute on function public.painel_marcar_atendimento(uuid, boolean)
  from public, anon;
revoke execute on function public.painel_registrar_pagamento(uuid, integer, text, text)
  from public, anon;
revoke execute on function public.painel_cancelar_agendamento(uuid, text)
  from public, anon;
revoke execute on function public.painel_restaurar_agendamento(uuid)
  from public, anon;

-- (as concessões ao authenticated continuam de pé — quem está
--  logado como dono continua chamando tudo normalmente)

-- ============================================================
-- OPCIONAL — vínculo de um dono de TESTE (só se for pedir para o
-- agente completar a suíte de validação autenticada):
--   1. Authentication → Users → Add user:
--      e-mail: dono-teste@example.com  (marque Auto Confirm User)
--   2. Rode a linha abaixo (nada precisa ser digitado à mão):
--
-- insert into public.usuarios_painel (barbearia_id, user_id, papel)
-- select '11111111-1111-1111-1111-111111111111', id, 'dono'
--   from auth.users where email = 'dono-teste@example.com';
--
-- Para remover o teste depois: Authentication → Users → apague o
-- usuário dono-teste (o vínculo some sozinho, por cascade).
-- ============================================================

-- Conferência (opcional): deve listar as 4 funções com quem pode
-- executar; o anon NÃO deve aparecer.
-- select p.proname, has_function_privilege('anon', p.oid, 'execute') as anon_pode
--   from pg_proc p join pg_namespace n on n.oid = p.pronamespace
--  where n.nspname = 'public' and p.proname like 'painel_%';

-- ============================================================
-- FIM — 06-reforco-seguranca.sql
-- ============================================================
