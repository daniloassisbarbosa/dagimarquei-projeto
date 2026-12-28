-- ============================================================
-- DAGIMARQUEI — 35-auditoria-colunas.sql
-- Rodada docs/40 (auditoria de segurança de 28/12/2026):
--
--   A) anon NÃO lê mais tabelas internas direto pela API — só as
--      colunas públicas da vitrine. As funções security definer do
--      painel/admin/site continuam funcionando (rodam como postgres).
--   B) barbearias deixa de expor a colunas internas de contrato/
--      cobrança (mensalidade_valor_centavos, mensalidade_dia,
--      comissao_padrao_pct, caixa_funcionario_ligado, sinal prazo)
--      tanto para o anon quanto para authenticated (o painel usa
--      as RPCs; o admin usa as RPCs admin_* — nada muda nas telas).
--   C) profissionais sem a meta mensal; profissional_servicos sem
--      comissao_pct; antes_depois só pela RPC curada (sem cliente_id/
--      observação/consentimento no REST anônimo).
--
-- Nada de estrutura nova; idempotente. Rodar depois do SQL 34.
-- ============================================================

-- 1) Tira do anon TODOS os privilégios em TODAS as tabelas de public.
--    (o anon continua com EXECUTE nas RPCs públicas, que é o canal
--     legítimo de leitura; grants de função não são tocados aqui)
do $$
declare
  t text;
begin
  for t in
    select tablename from pg_tables where schemaname = 'public'
  loop
    execute format('revoke all on table public.%I from anon', t);
  end loop;
end $$;

-- 2) FUNÇÕES de coluna: o que o site do cliente lê direto (vitrine)
--    barbearias — sem contrato/cobrança/comissão/caixa interno/prazos do sinal
revoke select on table public.barbearias from anon, authenticated;
grant select (
  id, nome, slug, logo_url, capa_url, cor_primaria, whatsapp, endereco,
  instagram, facebook, horarios_funcionamento, prazo_cancelamento_horas,
  mensagem_apos_prazo, fuso, ativo, criado_em, contrato_status,
  contrato_validade, tipo_negocio, pix_chave, sinal_valor_centavos
) on table public.barbearias to anon, authenticated;

--    profissionais — vitrine (sem meta_mensal_centavos)
grant select (
  id, barbearia_id, nome, cargo, foto_url, whatsapp, ordem_exibicao,
  ativo, criado_em
) on table public.profissionais to anon;

--    servicos — vitrine
grant select (
  id, barbearia_id, nome, descricao, preco_centavos, duracao_minutos,
  ordem_exibicao, ativo, criado_em, foto_url
) on table public.servicos to anon;

--    profissional_servicos — vitrine (sem comissao_pct)
grant select (
  profissional_id, servico_id, barbearia_id, ativo
) on table public.profissional_servicos to anon;

--    galeria_fotos — vitrine
grant select (
  id, barbearia_id, foto_url, legenda, ordem, ativo, criado_em, atualizado_em
) on table public.galeria_fotos to anon;

--    antes_depois: o site lê pela RPC cliente_antesdepois_casa (security definer);
--    o anon NÃO lê a tabela direto (ficam fora cliente_id, observacao,
--    consentimento_em e os registros não publicados).

-- ============================================================
-- FIM — 35-auditoria-colunas.sql
-- ============================================================
