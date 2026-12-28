-- ============================================================
-- DAGIMARQUEI — 04-ajuste-fuso-demo.sql
-- Correção única dos dados de demonstração: os horários "relativos a
-- hoje/amanhã" do seed tinham ficado em UTC (−3h). Este script remove
-- só as linhas do seed e as recria no fuso de São Paulo.
--
-- Seguro: é idempotente (pode rodar de novo) e NÃO toca em agendamentos
-- reais nem nos criados pelos testes do motor (origem diferente).
-- ============================================================

begin;

-- ---------- 1) remove as linhas de demonstração antigas ----------
delete from public.pagamentos where registrado_por = 'dono (seed)';
delete from public.bloqueios   where criado_por = 'seed';
delete from public.agendamentos
 where barbearia_id = '11111111-1111-1111-1111-111111111111'
   and ( origem = 'painel'
      or (origem = 'link'
          and servico_id      = '31111111-1111-1111-1111-111111111114'  -- Corte Infantil
          and profissional_id = '21111111-1111-1111-1111-111111111113') ); -- Camila
-- (histórico e link de acesso dessas linhas caem junto — on delete cascade)

-- ---------- 2) recria tudo no fuso correto ----------

-- Agendamentos (mesmos dados do 02-seed-demo.sql, agora em SP)
insert into public.agendamentos
  (barbearia_id, cliente_id, profissional_id, servico_id, inicio, fim,
   duracao_minutos_snapshot, preco_centavos_snapshot, status, atendido_em, origem)
values
  -- hoje 09:00 — Rafael — Corte — já atendido (exemplo RN2)
  ('11111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111111',
   '21111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111111',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '9 hours',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '9 hours 30 minutes',
   30, 4000, 'agendado', now(), 'painel'),
  -- hoje 10:00 — Rafael — Corte + Barba
  ('11111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111112',
   '21111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111112',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '10 hours',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '10 hours 50 minutes',
   50, 6000, 'agendado', null, 'painel'),
  -- hoje 11:00 — Lucas — Barba
  ('11111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111113',
   '21111111-1111-1111-1111-111111111112', '31111111-1111-1111-1111-111111111113',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '11 hours',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '11 hours 20 minutes',
   20, 2500, 'agendado', null, 'painel'),
  -- amanhã 14:00 — Camila — Corte Infantil (via link)
  ('11111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111111',
   '21111111-1111-1111-1111-111111111113', '31111111-1111-1111-1111-111111111114',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 14 hours',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 14 hours 30 minutes',
   30, 3500, 'agendado', null, 'link');

-- Histórico dos agendamentos recriados (RN3)
insert into public.agendamento_historico (barbearia_id, agendamento_id, evento, detalhe, origem)
select '11111111-1111-1111-1111-111111111111', a.id, 'criado',
       jsonb_build_object('por', 'seed de demonstração (fuso corrigido)'), 'sistema'
from public.agendamentos a
where a.barbearia_id = '11111111-1111-1111-1111-111111111111'
  and ( a.origem = 'painel'
     or (a.origem = 'link'
         and a.servico_id      = '31111111-1111-1111-1111-111111111114'
         and a.profissional_id = '21111111-1111-1111-1111-111111111113'));

-- Pagamento do atendimento de hoje (RN2: atendido ≠ pago — aqui os dois)
insert into public.pagamentos (barbearia_id, agendamento_id, valor_centavos, forma, recebido_em, registrado_por)
select '11111111-1111-1111-1111-111111111111', a.id, a.preco_centavos_snapshot, 'dinheiro',
       (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '9 hours 35 minutes',
       'dono (seed)'
from public.agendamentos a
where a.barbearia_id = '11111111-1111-1111-1111-111111111111'
  and a.profissional_id = '21111111-1111-1111-1111-111111111111'
  and a.servico_id      = '31111111-1111-1111-1111-111111111111'
  and a.inicio = (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '9 hours'
on conflict do nothing;

-- Link de acesso de exemplo (token de teste: demo-link-navalha-01)
insert into public.links_acesso (barbearia_id, agendamento_id, token_hash, expira_em)
select '11111111-1111-1111-1111-111111111111', a.id,
       encode(digest('demo-link-navalha-01','sha256'),'hex'),
       a.fim + interval '30 days'
from public.agendamentos a
where a.barbearia_id = '11111111-1111-1111-1111-111111111111'
  and a.profissional_id = '21111111-1111-1111-1111-111111111113'
  and a.servico_id      = '31111111-1111-1111-1111-111111111114'
  and a.inicio = (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 14 hours'
on conflict do nothing;

-- Folga da Camila amanhã 09:00–18:00 (agora no fuso certo)
insert into public.bloqueios (barbearia_id, profissional_id, tipo, inicio, fim, motivo, criado_por)
values (
  '11111111-1111-1111-1111-111111111111',
  '21111111-1111-1111-1111-111111111113',
  'folga',
  (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 9 hours',
  (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 18 hours',
  'Folga programada',
  'seed');

commit;

-- ============================================================
-- FIM — 04-ajuste-fuso-demo.sql
-- ============================================================
