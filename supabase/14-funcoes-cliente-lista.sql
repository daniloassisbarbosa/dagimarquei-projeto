-- ============================================================
-- DAGIMARQUEI — 14-funcoes-cliente-lista.sql
-- Fase 4C: "MEUS AGENDAMENTOS" do cliente pelo WhatsApp
-- (decisões do dono em 20/11/2026:
--   1-a  a lista fica no PRÓPRIO SITE, aberta pelo WhatsApp que o
--        cliente usou para agendar — sem PIN, sem código;
--   2    a lista SÓ MOSTRA: ver + histórico. Remarcar e CANCELAR
--        continuam PELO LINK individual de cada agendamento (o
--        WhatsApp é cobrado por mensagem — edições seguem no link);
--   3-a  histórico = os últimos 10, com data/serviço/profissional/
--        status e SEM valores.)
--
-- O que este arquivo entrega:
--
--   cliente_meus_agendamentos(p_slug, p_whatsapp) — a lista:
--     • barbearia presa ao slug do endereço visitado (nada vaza entre casas);
--     • aceita o número com máscara, espaços e com/sem o "55" do país
--       (mesma normalização do motor: só dígitos; o 55 inicial é
--       ignorado na comparação);
--     • PRÓXIMOS: futuros não cancelados, com valor e a situação
--       pode_alterar (mesma regra de prazo do link: em até 4h antes,
--       conforme o cadastro da casa);
--     • HISTÓRICO: os últimos 10 que não são próximos (passaram,
--       atendidos ou cancelados) — data, serviço, profissional e
--       status, SEM valores (decisão 3-a);
--     • NUNCA devolve token/link — o link individual continua sendo a
--       única chave para remarcar/cancelar (D1.3).
--
-- Ordem: rodar DEPOIS do 01/03 (schema + motor) e do 13 (link).
-- Idempotente: pode rodar mais de uma vez.
-- ============================================================

-- ------------------------------------------------------------
-- A LISTA DO CLIENTE (anônima — é a tela pública do site)
-- ------------------------------------------------------------
create or replace function public.cliente_meus_agendamentos(
  p_slug      text,
  p_whatsapp  text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_slug   text;
  v_fone   text;            -- dígitos do WhatsApp, sem máscara e sem "55" do país
  v_bar    public.barbearias%rowtype;
  v_ids    uuid[];          -- os vínculos de cliente daquele número naquela casa
  v_nome   text;
  v_prazo  integer;
  v_prox   jsonb;
  v_hist   jsonb;
begin
  -- ---- casa: o slug do endereço --------------------------------------
  v_slug := lower(btrim(coalesce(p_slug, '')));
  if v_slug = '' then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  -- ---- número: mesma normalização do motor (só dígitos) --------------
  -- o "55" inicial (código do país) não participa da comparação — o
  -- cliente pode ter agendado com ou sem ele
  v_fone := regexp_replace(coalesce(p_whatsapp, ''), '\D', '', 'g');
  v_fone := regexp_replace(v_fone, '^55', '');
  if length(v_fone) < 10 or length(v_fone) > 11 then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;

  select * into v_bar from public.barbearias
    where slug = v_slug and ativo
    limit 1;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  -- ---- cliente(s) daquele número naquela casa ------------------------
  select array_agg(c.id), min(c.nome) into v_ids, v_nome
    from public.clientes c
   where c.barbearia_id = v_bar.id
     and regexp_replace(c.telefone, '^55', '') = v_fone;

  if v_ids is null then
    -- número ainda não usado nesta casa: resposta vazia e amigável
    return jsonb_build_object(
      'ok', true,
      'barbearia', jsonb_build_object(
        'nome', v_bar.nome, 'slug', v_bar.slug,
        'cor_primaria', v_bar.cor_primaria, 'whatsapp', v_bar.whatsapp),
      'prazo_horas', v_bar.prazo_cancelamento_horas,
      'cliente', null,
      'proximos', '[]'::jsonb,
      'historico', '[]'::jsonb);
  end if;

  v_prazo := v_bar.prazo_cancelamento_horas;

  -- ---- PRÓXIMOS: futuros não cancelados (consulta funciona mesmo
  -- ---- com o contrato suspenso — é leitura, igual ao link) -----------
  select coalesce(jsonb_agg(to_jsonb(x) order by x.inicio), '[]'::jsonb)
    into v_prox
    from (
      select a.id,
             a.inicio,
             a.status,
             a.duracao_minutos_snapshot as duracao_minutos,
             a.preco_centavos_snapshot  as preco_centavos,
             to_char((a.inicio at time zone v_bar.fuso)::date, 'DD/MM/YYYY')
               as data_local,
             to_char(a.inicio at time zone v_bar.fuso, 'HH24:MI')
               as hora_local,
             s.nome  as servico,
             pr.nome as profissional,
             -- mesma regra do link (SQL 13): dentro do prazo a alteração
             -- é pelo link; fora do prazo, direto com a barbearia
             (a.inicio > now()
              and (v_prazo is null
                   or now() <= a.inicio - (v_prazo || ' hours')::interval))
               as pode_alterar
        from public.agendamentos a
        join public.servicos s        on s.id  = a.servico_id
        join public.profissionais pr  on pr.id = a.profissional_id
       where a.barbearia_id = v_bar.id
         and a.cliente_id   = any(v_ids)
         and a.status = 'agendado'
         and a.inicio > now()
    ) x;

  -- ---- HISTÓRICO: últimos 10 que não são próximos (passaram,
  -- ---- atendidos ou cancelados) — SEM valores (decisão 3-a) ----------
  select coalesce(jsonb_agg(to_jsonb(x) order by x.inicio desc), '[]'::jsonb)
    into v_hist
    from (
      select a.inicio,
             case when a.status = 'cancelado'          then 'cancelado'
                  when a.atendido_em is not null        then 'atendido'
                  else                                       'passou'
             end as situacao,
             to_char((a.inicio at time zone v_bar.fuso)::date, 'DD/MM/YYYY')
               as data_local,
             to_char(a.inicio at time zone v_bar.fuso, 'HH24:MI')
               as hora_local,
             s.nome  as servico,
             pr.nome as profissional
        from public.agendamentos a
        join public.servicos s        on s.id  = a.servico_id
        join public.profissionais pr  on pr.id = a.profissional_id
       where a.barbearia_id = v_bar.id
         and a.cliente_id   = any(v_ids)
         and (a.status <> 'agendado' or a.inicio <= now())
       order by a.inicio desc
       limit 10
    ) x;

  return jsonb_build_object(
    'ok', true,
    'barbearia', jsonb_build_object(
      'nome', v_bar.nome, 'slug', v_bar.slug,
      'cor_primaria', v_bar.cor_primaria, 'whatsapp', v_bar.whatsapp),
    'prazo_horas', v_prazo,
    'cliente', v_nome,
    'proximos', v_prox,
    'historico', v_hist);
end $$;

-- ------------------------------------------------------------
-- QUEM PODE CHAMAR
-- (anônimo — é a tela pública do site, no mesmo padrão do SQL 13)
-- ------------------------------------------------------------
revoke execute on function public.cliente_meus_agendamentos(text, text) from public;
grant execute on function public.cliente_meus_agendamentos(text, text) to anon, authenticated;

-- ============================================================
-- FIM — 14-funcoes-cliente-lista.sql
-- ============================================================
