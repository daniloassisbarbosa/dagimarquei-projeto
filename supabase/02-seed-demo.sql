-- ============================================================
-- DAGIMARQUEI — 02-seed-demo.sql
-- Dados de demonstração: barbearia "Navalha Nobre"
-- Rode DEPOIS do 01-schema.sql, uma única vez.
-- ============================================================

-- ---------- Barbearia ----------
insert into public.barbearias (id, nome, slug, cor_primaria, whatsapp, endereco, instagram, horarios_funcionamento, comissao_padrao_pct, prazo_cancelamento_horas, mensagem_apos_prazo)
values (
  '11111111-1111-1111-1111-111111111111',
  'Navalha Nobre',
  'navalha-nobre',
  '#D4AF37',
  '5511999990000',
  'Rua das Giletes, 123 — São Paulo/SP',
  'navalhanobre',
  '[{"dia":2,"abre":"09:00","fecha":"19:00"},{"dia":3,"abre":"09:00","fecha":"19:00"},{"dia":4,"abre":"09:00","fecha":"19:00"},{"dia":5,"abre":"09:00","fecha":"19:00"},{"dia":6,"abre":"08:00","fecha":"18:00"}]'::jsonb,
  40.00,
  4,
  'Fora do prazo de cancelamento pelo app. Fale com a gente no WhatsApp: (11) 99999-0000.'
) on conflict (id) do nothing;

-- ---------- Profissionais ----------
insert into public.profissionais (id, barbearia_id, nome, cargo, whatsapp, ordem_exibicao) values
  ('21111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111', 'Rafael Souza', 'Barbeiro Sênior', '5511988880001', 1),
  ('21111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111111', 'Lucas Prado',  'Barbeiro',        '5511988880002', 2),
  ('21111111-1111-1111-1111-111111111113', '11111111-1111-1111-1111-111111111111', 'Camila Rios',  'Barbeira',        '5511988880003', 3)
on conflict (id) do nothing;

-- ---------- Serviços ----------
insert into public.servicos (id, barbearia_id, nome, descricao, preco_centavos, duracao_minutos, ordem_exibicao) values
  ('31111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111', 'Corte',           'Máquina, tesoura e finalização', 4000, 30, 1),
  ('31111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111111', 'Corte + Barba',   'Combo completo com toalha quente', 6000, 50, 2),
  ('31111111-1111-1111-1111-111111111113', '11111111-1111-1111-1111-111111111111', 'Barba',           'Modelagem e acabamento na navalha', 2500, 20, 3),
  ('31111111-1111-1111-1111-111111111114', '11111111-1111-1111-1111-111111111111', 'Corte Infantil',  'Até 10 anos', 3500, 30, 4),
  ('31111111-1111-1111-1111-111111111115', '11111111-1111-1111-1111-111111111111', 'Pigmentação',     'Disfarce de fios brancos', 5000, 40, 5)
on conflict (id) do nothing;

-- ---------- Quem executa o quê (comissão por serviço) ----------
insert into public.profissional_servicos (profissional_id, servico_id, barbearia_id, comissao_pct)
select p.id, s.id, '11111111-1111-1111-1111-111111111111',
       case p.nome when 'Lucas Prado' then 35.00 else null end   -- null = usa o padrão da casa (40%)
from public.profissionais p
cross join public.servicos s
where p.barbearia_id = '11111111-1111-1111-1111-111111111111'
  and s.barbearia_id = '11111111-1111-1111-1111-111111111111'
on conflict do nothing;

-- ---------- Escalas ----------
-- Rafael: ter–sáb 09:00–19:00 | Lucas: ter–sáb 10:00–19:00 | Camila: qua–sex 09:00–19:00 e sáb 08:00–16:00
insert into public.escalas (barbearia_id, profissional_id, dia_semana, hora_inicio, hora_fim) values
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', 2, '09:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', 3, '09:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', 4, '09:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', 5, '09:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', 6, '08:00', '18:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111112', 2, '10:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111112', 3, '10:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111112', 4, '10:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111112', 5, '10:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111112', 6, '08:00', '18:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111113', 3, '09:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111113', 4, '09:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111113', 5, '09:00', '19:00'),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111113', 6, '08:00', '16:00');

-- ---------- Bloqueio de exemplo (folga) ----------
insert into public.bloqueios (barbearia_id, profissional_id, tipo, inicio, fim, motivo, criado_por)
values (
  '11111111-1111-1111-1111-111111111111',
  '21111111-1111-1111-1111-111111111113',
  'folga',
  (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 9 hours',
  (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 18 hours',
  'Folga programada',
  'seed'
);

-- ---------- Clientes ----------
insert into public.clientes (id, barbearia_id, nome, telefone) values
  ('41111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111', 'Carlos Mendes', '5511988887777'),
  ('41111111-1111-1111-1111-111111111112', '11111111-1111-1111-1111-111111111111', 'Pedro Alves',   '5511977776666'),
  ('41111111-1111-1111-1111-111111111113', '11111111-1111-1111-1111-111111111111', 'João Vitor',    '5511966665555')
on conflict do nothing;

-- ---------- Agendamentos (relativos a "hoje", para o demo sempre ter agenda) ----------
insert into public.agendamentos
  (barbearia_id, cliente_id, profissional_id, servico_id, inicio, fim, duracao_minutos_snapshot, preco_centavos_snapshot, status, atendido_em, origem)
values
  ('11111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111111',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '9 hours',  (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '9 hours 30 minutes',  30, 4000, 'agendado', now(), 'painel'),
  ('11111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111112', '21111111-1111-1111-1111-111111111111', '31111111-1111-1111-1111-111111111112',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '10 hours', (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '10 hours 50 minutes', 50, 6000, 'agendado', null, 'painel'),
  ('11111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111113', '21111111-1111-1111-1111-111111111112', '31111111-1111-1111-1111-111111111113',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '11 hours', (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '11 hours 20 minutes', 20, 2500, 'agendado', null, 'painel'),
  ('11111111-1111-1111-1111-111111111111', '41111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111113', '31111111-1111-1111-1111-111111111114',
   (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 14 hours', (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 14 hours 30 minutes', 30, 3500, 'agendado', null, 'link');

-- ---------- Pagamento de exemplo (RN2: atendido ≠ pago) ----------
insert into public.pagamentos (barbearia_id, agendamento_id, valor_centavos, forma, recebido_em, registrado_por)
select '11111111-1111-1111-1111-111111111111', a.id, a.preco_centavos_snapshot, 'dinheiro',
       (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '9 hours 35 minutes', 'dono (seed)'
from public.agendamentos a
where a.barbearia_id = '11111111-1111-1111-1111-111111111111'
  and a.inicio = (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '9 hours'
on conflict do nothing;

-- ---------- Link de acesso de exemplo ----------
-- Token de teste (guarde este valor para testar a consulta do cliente):
--   demo-link-navalha-01
insert into public.links_acesso (barbearia_id, agendamento_id, token_hash, expira_em)
select '11111111-1111-1111-1111-111111111111', a.id,
       encode(digest('demo-link-navalha-01','sha256'),'hex'),
       a.fim + interval '30 days'
from public.agendamentos a
where a.barbearia_id = '11111111-1111-1111-1111-111111111111'
  and a.inicio = (date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo') + interval '1 day 14 hours'
on conflict do nothing;

-- ---------- Histórico dos eventos de exemplo ----------
insert into public.agendamento_historico (barbearia_id, agendamento_id, evento, detalhe, origem)
select '11111111-1111-1111-1111-111111111111', a.id, 'criado',
       jsonb_build_object('por', 'seed de demonstração'), 'sistema'
from public.agendamentos a
where a.barbearia_id = '11111111-1111-1111-1111-111111111111';

-- ---------- PINs de exemplo (Bloco 3/D3.1) — trocar no uso real ----------
-- Rafael 1234 · Lucas 2345 · Camila 3456 (guardados como bcrypt)
insert into public.acessos_funcionarios (barbearia_id, profissional_id, pin_hash) values
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111111', crypt('1234', gen_salt('bf', 8))),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111112', crypt('2345', gen_salt('bf', 8))),
  ('11111111-1111-1111-1111-111111111111', '21111111-1111-1111-1111-111111111113', crypt('3456', gen_salt('bf', 8)));

-- ============================================================
-- FIM — 02-seed-demo.sql
-- ============================================================
