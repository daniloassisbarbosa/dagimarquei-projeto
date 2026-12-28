-- ============================================================
-- DAGIMARQUEI — 18-funcoes-painel-relatorios.sql
-- Fase 5 · etapa C (parte do parceiro): RELATÓRIOS no painel —
-- pedido do dono em 20/11/2026 ("inclusive seria bom ter relatórios
-- para os parceiros"), aprovado nos 5 blocos:
--   cards do mês · recebido por forma · por serviço ·
--   por profissional (comissão) · clientes novos × recorrentes.
--
-- Decisões aprovadas pelo dono (20/11/2026):
--   4. Relatório é SÓ DO PARCEIRO — funcionário não vê (comissão é
--      informação dele; o servidor recusa o funcionário).
--   5. Período = MÊS NAVIGÁVEL (‹ ›), sem período livre.
--
-- Como funciona:
--   painel_relatorios(p_ano, p_mes) — nulos = mês corrente NO FUSO
--   da casa. Devolve, de uma vez, tudo que a tela precisa:
--     cards        — atendidos, cancelados, taxa de conclusão,
--                    faturamento recebido, qtde de pagamentos e
--                    ticket médio do mês;
--     por_forma    — dinheiro/pix/cartão/outro (pagamentos recebidos
--                    no mês, já descontando estornos);
--     por_servico  — o que vendeu no mês (por pagamento recebido);
--     por_profissional — atendimentos do mês, faturado e comissão
--                    (o % congelado no atendimento, RN2-4);
--     clientes     — movimentos de clientes novos (cadastrados no
--                    próprio mês) × recorrentes, e quantos clientes
--                    foram cadastrados no mês.
--   Base de cada bloco: "atendido" = o dia do atendimento na agenda
--   (inicio); "faturamento" = o dia que o dinheiro ENTROU
--   (recebido_em) — a mesma regra do caixa (SQL 11).
--
-- Ordem: rodar DEPOIS do 11 (mesmas funções de papel do SQL 12/15).
-- Idempotente: pode rodar mais de uma vez.
-- ============================================================

create or replace function public.painel_relatorios(
  p_ano integer default null,
  p_mes integer default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar   uuid;
  v_fuso  text;
  v_hoje  date;
  v_ano   integer;
  v_mes   integer;
  v_d1    date;
  v_d2    date;
  v_de    timestamptz;
  v_ate   timestamptz;
  v_ag    integer; v_at  integer; v_can integer;
  v_rec   integer; v_qt  integer;
  v_forms jsonb := '[]'::jsonb;
  v_srv   jsonb := '[]'::jsonb;
  v_pro   jsonb := '[]'::jsonb;
  v_cli_n integer; v_cli_r integer; v_cli_c integer;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  -- decisão 4: relatório é do PARCEIRO — funcionário não vê
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_hoje := (now() at time zone v_fuso)::date;
  v_ano  := coalesce(p_ano, extract(year from v_hoje)::int);
  v_mes  := coalesce(p_mes, extract(month from v_hoje)::int);
  if v_ano < 2020 or v_ano > 2100 or v_mes < 1 or v_mes > 12 then
    return jsonb_build_object('ok', false, 'erro', 'mes_invalido');
  end if;

  v_d1 := make_date(v_ano, v_mes, 1);
  v_d2 := (v_d1 + interval '1 month' - interval '1 day')::date;
  v_de := v_d1::timestamp at time zone v_fuso;
  v_ate := (v_d1 + interval '1 month')::timestamp at time zone v_fuso;

  -- cards: o que ACONTECEU na agenda do mês
  select count(*)::int,
         count(*) filter (where a.atendido_em is not null)::int,
         count(*) filter (where a.status = 'cancelado')::int
    into v_ag, v_at, v_can
    from public.agendamentos a
   where a.barbearia_id = v_bar
     and a.inicio >= v_de and a.inicio < v_ate;

  -- faturamento RECEBIDO no mês (mesma regra do caixa: desconta estorno)
  select coalesce(sum(p.valor_centavos) filter (where p.estornado_em is null), 0)::int,
         count(*) filter (where p.estornado_em is null)::int
    into v_rec, v_qt
    from public.pagamentos p
   where p.barbearia_id = v_bar
     and (p.recebido_em at time zone v_fuso)::date between v_d1 and v_d2;

  -- recebido por forma
  select coalesce(jsonb_agg(to_jsonb(x) order by x.valor_centavos desc), '[]'::jsonb)
    into v_forms
    from (select p.forma,
                 count(*)::int                as qtde,
                 sum(p.valor_centavos)::int   as valor_centavos
            from public.pagamentos p
           where p.barbearia_id = v_bar
             and p.estornado_em is null
             and (p.recebido_em at time zone v_fuso)::date between v_d1 and v_d2
           group by p.forma) x;

  -- serviços que venderam no mês (base = pagamento recebido)
  select coalesce(jsonb_agg(to_jsonb(x) order by x.valor_centavos desc), '[]'::jsonb)
    into v_srv
    from (select coalesce(s.nome, '(serviço removido)') as servico,
                 count(*)::int                as qtde,
                 sum(p.valor_centavos)::int   as valor_centavos
            from public.pagamentos p
            join public.agendamentos a on a.id = p.agendamento_id
            left join public.servicos s on s.id = a.servico_id
           where p.barbearia_id = v_bar
             and p.estornado_em is null
             and (p.recebido_em at time zone v_fuso)::date between v_d1 and v_d2
           group by s.nome) x;

  -- por profissional: o que cada um PRODUZIU no mês
  -- (atendimentos da agenda + faturado/ comissão ligados a esses atendimentos)
  select coalesce(jsonb_agg(to_jsonb(x)
              order by x.faturado_centavos desc, x.atendidos desc), '[]'::jsonb)
    into v_pro
    from (select pr.nome as profissional,
                 count(distinct a.id) filter (where a.atendido_em is not null)::int as atendidos,
                 coalesce(sum(pg.valor_centavos)
                          filter (where pg.estornado_em is null
                                  and a.atendido_em is not null), 0)::int as faturado_centavos,
                 coalesce(sum(round(pg.valor_centavos * a.comissao_pct_snapshot / 100.0))
                          filter (where pg.estornado_em is null
                                  and a.atendido_em is not null
                                  and a.comissao_pct_snapshot is not null), 0)::int as comissao_centavos
            from public.profissionais pr
            left join public.agendamentos a
                   on a.profissional_id = pr.id
                  and a.inicio >= v_de and a.inicio < v_ate
            left join public.pagamentos pg on pg.agendamento_id = a.id
           where pr.barbearia_id = v_bar
           group by pr.id, pr.nome
          having count(distinct a.id) filter (where a.atendido_em is not null) > 0) x;

  -- clientes: movimento de novos × recorrentes + cadastros do mês
  select count(*) filter (where c.criado_em >= v_de)::int,
         count(*) filter (where c.criado_em <  v_de)::int
    into v_cli_n, v_cli_r
    from public.agendamentos a
    join public.clientes c on c.id = a.cliente_id
   where a.barbearia_id = v_bar
     and a.status <> 'cancelado'
     and a.inicio >= v_de and a.inicio < v_ate;

  select count(*)::int into v_cli_c
    from public.clientes c
   where c.barbearia_id = v_bar
     and c.criado_em >= v_de and c.criado_em < v_ate;

  return jsonb_build_object('ok', true,
    'ano', v_ano, 'mes', v_mes, 'fuso', v_fuso,
    'cards', jsonb_build_object(
      'agendados', v_ag,
      'atendidos', v_at,
      'cancelados', v_can,
      'taxa_conclusao', case when (v_at + v_can) = 0 then null
                             else round(v_at * 100.0 / (v_at + v_can))::int end,
      'faturamento_centavos', v_rec,
      'qtde_pagamentos', v_qt,
      'ticket_medio_centavos', case when v_qt = 0 then null
                                    else round(v_rec::numeric / v_qt)::int end),
    'por_forma', v_forms,
    'por_servico', v_srv,
    'por_profissional', v_pro,
    'clientes', jsonb_build_object(
      'novos', v_cli_n, 'recorrentes', v_cli_r, 'cadastrados_mes', v_cli_c));
end $$;

-- ------------------------------------------------------------
-- QUEM PODE CHAMAR — só autenticados (a função recusa o funcionário)
-- ------------------------------------------------------------
revoke execute on function public.painel_relatorios(integer,integer) from public, anon;
grant execute on function public.painel_relatorios(integer,integer) to authenticated;

-- ============================================================
-- FIM — 18-funcoes-painel-relatorios.sql
-- ============================================================
