-- ============================================================
-- DAGIMARQUEI — 99-limpar-testes.sql
-- Remove os agendamentos de teste criados durante a validação
-- da Fase 2 (suíte de API + navegador), identificáveis pelos
-- telefones 11900000001, 11900000002, 11900000003 e 11900000004
-- e pelos nomes "Cliente Teste …".
--
-- Rodar no SQL Editor do Supabase, uma única vez, DEPOIS dos
-- testes. A ordem importa: primeiro o que APONTA para o
-- agendamento (histórico, links, pagamentos), depois ele, depois
-- o cliente de teste. RLS não se aplica no SQL Editor (você é
-- o dono do projeto).
-- ============================================================

-- 1) histórico imutável (RN3) apontando para agendamentos de teste
delete from public.agendamento_historico h
using public.agendamentos a
join public.clientes c on c.id = a.cliente_id
where h.agendamento_id = a.id
  and c.telefone in ('11900000001','11900000002','11900000003','11900000004');

-- 2) links individuais dos agendamentos de teste
delete from public.links_acesso l
using public.agendamentos a
join public.clientes c on c.id = a.cliente_id
where l.agendamento_id = a.id
  and c.telefone in ('11900000001','11900000002','11900000003','11900000004');

-- 3) pagamentos (por segurança; testes não registram pagamento)
delete from public.pagamentos p
using public.agendamentos a
join public.clientes c on c.id = a.cliente_id
where p.agendamento_id = a.id
  and c.telefone in ('11900000001','11900000002','11900000003','11900000004');

-- 4) os agendamentos de teste
delete from public.agendamentos a
using public.clientes c
where a.cliente_id = c.id
  and c.telefone in ('11900000001','11900000002','11900000003','11900000004');

-- 5) os clientes de teste
delete from public.clientes c
where c.telefone in ('11900000001','11900000002','11900000003','11900000004');

-- conferência: deve retornar 0 em todas as linhas
select
  (select count(*) from public.agendamentos where origem = 'link' and observacao like '%teste%') as ag_teste,
  (select count(*) from public.clientes where telefone like '119000000%') as cli_teste,
  (select count(*) from public.agendamentos) as total_agendamentos;

-- ============================================================
-- FIM — 99-limpar-testes.sql
-- ============================================================
