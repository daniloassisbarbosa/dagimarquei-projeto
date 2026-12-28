-- ============================================================
-- DAGIMARQUEI — 26-financeiro-consolidado.sql
-- VISÃO FINANCEIRA CONSOLIDADA no painel do parceiro (Relatórios
-- → guia «Financeiro consolidado») — autorizado pelo dono em
-- 12/12/2026 ("pode criar visão financeira consolidada").
--
-- Decisões registradas (12/12/2026):
--   D1. A visão mora DENTRO de Relatórios (sub-guia), não vira aba
--       nova — Relatórios já é a casa dos números do parceiro.
--   D2. Mês navegável (a mesma navegação ‹ › do Relatórios comanda
--       os dois modos).
--   D3. Gráfico = ÚLTIMOS 6 MESES terminando no mês selecionado
--       (entradas × despesas, barras verde × vermelho).
--   D4. Resumo do ANO = os 12 meses do ano do mês selecionado +
--       totais do ano (entradas, despesas, comissões, saldo).
--   D5. MESMAS FONTES DO CAIXA (uma verdade só):
--         entradas  = pagamentos (agenda + mensalidades) NÃO
--                     estornados + vendas PDV (produtos + serviços
--                     avulsos — o atendimento pago na venda já está
--                     nos pagamentos, nunca conta duas vezes);
--         despesas  = tabela despesas (data da casa);
--         comissões = % congelado no atendimento (RN2-4), só agenda;
--         saldo     = entradas − despesas.
--   D6. SÓ O PARCEIRO vê — o servidor recusa funcionário (mesma
--       régua da decisão 4 de 20/11). Dinheiro em centavos, tudo no
--       FUSO da casa, servidor como autoridade.
--
-- Uma chamada devolve TUDO que a tela precisa (1 RPC por abertura):
--   mes          — cards do mês + composição das entradas + ticket +
--                  por_forma + despesas_por_categoria;
--   ultimos      — 6 meses (entradas, despesas, comissões, saldo);
--   meses        — os 12 meses do ano selecionado;
--   totais_ano   — somas do ano.
--
-- Ordem: rodar DEPOIS do 23 (pdv_vendas) e do 25 (mensalidades).
-- Idempotente: pode rodar mais de uma vez.
-- ============================================================

create or replace function public.painel_financeiro_consolidado(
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
  v_d1    date;          -- 1º dia do mês selecionado
  v_de    timestamptz;   -- mês selecionado (limites no fuso da casa)
  v_ate   timestamptz;
  v_d2    date;          -- último dia do mês selecionado
  v_ini   timestamp;     -- janela dos meses (6 últimos ∪ ano)
  v_fim   timestamp;

  v_pg_total     integer := 0;  -- pagamentos não estornados (agenda+mensal.)
  v_pg_agenda    integer := 0;
  v_pg_mensal    integer := 0;
  v_pg_qtde      integer := 0;
  v_pdv_total    integer := 0;
  v_pdv_qtde     integer := 0;
  v_entradas     integer := 0;
  v_despesas     integer := 0;
  v_comissoes    integer := 0;
  v_movimentos   integer := 0;
  v_ag           integer := 0;
  v_at           integer := 0;
  v_can          integer := 0;
  v_forms        jsonb := '[]'::jsonb;
  v_categorias   jsonb := '[]'::jsonb;
  v_meses        jsonb := '[]'::jsonb;
  v_ultimos      jsonb := '[]'::jsonb;
  v_tot_entr     integer := 0;
  v_tot_desp     integer := 0;
  v_tot_comis    integer := 0;
  v_tot_saldo    integer := 0;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  -- D6: consolidado é do PARCEIRO — funcionário não vê
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_hoje := (now() at time zone v_fuso)::date;
  v_ano  := coalesce(p_ano, extract(year  from v_hoje)::int);
  v_mes  := coalesce(p_mes, extract(month from v_hoje)::int);
  if v_ano < 2020 or v_ano > 2100 or v_mes < 1 or v_mes > 12 then
    return jsonb_build_object('ok', false, 'erro', 'mes_invalido');
  end if;

  v_d1  := make_date(v_ano, v_mes, 1);
  v_d2  := (v_d1 + interval '1 month' - interval '1 day')::date;
  v_de  := v_d1::timestamp at time zone v_fuso;
  v_ate := (v_d1 + interval '1 month')::timestamp at time zone v_fuso;
  -- janela dos meses = (6 últimos ∪ os 12 meses do ano)
  v_ini := least((v_d1 - interval '5 months'), make_date(v_ano, 1, 1)::timestamp);
  v_fim := greatest(v_d1::timestamp, (make_date(v_ano + 1, 1, 1) - interval '1 month'));

  -- ---------- 1) mês selecionado: dinheiro que ENTROU ----------
  -- pagamentos recebidos no mês (agenda + mensalidades), estornos fora
  select coalesce(sum(p.valor_centavos) filter (where p.estornado_em is null), 0)::int,
         coalesce(sum(p.valor_centavos) filter (where p.estornado_em is null and p.agendamento_id is not null), 0)::int,
         coalesce(sum(p.valor_centavos) filter (where p.estornado_em is null and p.agendamento_id is null), 0)::int,
         count(*) filter (where p.estornado_em is null)::int
    into v_pg_total, v_pg_agenda, v_pg_mensal, v_pg_qtde
    from public.pagamentos p
   where p.barbearia_id = v_bar
     and (p.recebido_em at time zone v_fuso)::date between v_d1 and v_d2;

  -- vendas PDV do mês (produtos + serviços avulsos — o atendimento
  -- pago na venda já está nos pagamentos: uma fonte só, D5)
  select coalesce(sum(v.produtos_centavos + v.servicos_avulsos_centavos), 0)::int,
         count(*)::int
    into v_pdv_total, v_pdv_qtde
    from public.pdv_vendas v
   where v.barbearia_id = v_bar
     and (v.criado_em at time zone v_fuso)::date between v_d1 and v_d2;

  v_entradas   := v_pg_total + v_pdv_total;
  v_movimentos := v_pg_qtde + v_pdv_qtde;

  -- ---------- 2) despesas do mês (data da casa) ----------
  select coalesce(sum(d.valor_centavos), 0)::int
    into v_despesas
    from public.despesas d
   where d.barbearia_id = v_bar
     and d.data between v_d1 and v_d2;

  -- ---------- 3) comissões do mês (só agenda, % congelado RN2-4) ----------
  select coalesce(sum(round(p.valor_centavos * a.comissao_pct_snapshot / 100.0))::int, 0)
    into v_comissoes
    from public.pagamentos p
    join public.agendamentos a on a.id = p.agendamento_id
   where p.barbearia_id = v_bar
     and p.estornado_em is null
     and a.comissao_pct_snapshot is not null
     and (p.recebido_em at time zone v_fuso)::date between v_d1 and v_d2;

  -- ---------- 4) agenda do mês (atendidos × cancelados) ----------
  select count(*)::int,
         count(*) filter (where a.atendido_em is not null)::int,
         count(*) filter (where a.status = 'cancelado')::int
    into v_ag, v_at, v_can
    from public.agendamentos a
   where a.barbearia_id = v_bar
     and a.inicio >= v_de and a.inicio < v_ate;

  -- ---------- 5) recebido por forma no mês (agenda + PDV na mesma lista) ----------
  select coalesce(jsonb_agg(to_jsonb(x) order by x.valor_centavos desc), '[]'::jsonb)
    into v_forms
    from (select f.forma,
                 sum(f.qtde)::int           as qtde,
                 sum(f.valor_centavos)::int as valor_centavos
            from (
              select p.forma,
                     count(*)::int              as qtde,
                     sum(p.valor_centavos)::int as valor_centavos
                from public.pagamentos p
               where p.barbearia_id = v_bar
                 and p.estornado_em is null
                 and (p.recebido_em at time zone v_fuso)::date between v_d1 and v_d2
               group by p.forma
              union all
              select v.forma,
                     count(*)::int as qtde,
                     sum(v.produtos_centavos + v.servicos_avulsos_centavos)::int as valor_centavos
                from public.pdv_vendas v
               where v.barbearia_id = v_bar
                 and (v.criado_em at time zone v_fuso)::date between v_d1 and v_d2
               group by v.forma
            ) f
           group by f.forma) x;

  -- ---------- 6) despesas por categoria no mês ----------
  select coalesce(jsonb_agg(to_jsonb(x) order by x.valor_centavos desc), '[]'::jsonb)
    into v_categorias
    from (select coalesce(nullif(btrim(d.categoria), ''), '(sem categoria)') as categoria,
                 count(*)::int              as qtde,
                 sum(d.valor_centavos)::int as valor_centavos
            from public.despesas d
           where d.barbearia_id = v_bar
             and d.data between v_d1 and v_d2
           group by 1) x;

  -- ---------- 7) meses: 6 últimos + os 12 do ano + totais ----------
  -- mesma contabilidade, agregada por mês (mês do DINHEIRO: recebido_em /
  -- criado_em no fuso da casa; despesas pela data da casa)
  with pg as (
    select date_trunc('month', (p.recebido_em at time zone v_fuso))::date as mes_ini,
           coalesce(sum(p.valor_centavos) filter (where p.estornado_em is null), 0)::int as receita,
           coalesce(sum(round(p.valor_centavos * a.comissao_pct_snapshot / 100.0))
                    filter (where p.estornado_em is null
                            and a.comissao_pct_snapshot is not null), 0)::int as comissao
      from public.pagamentos p
      left join public.agendamentos a on a.id = p.agendamento_id
     where p.barbearia_id = v_bar
       and date_trunc('month', (p.recebido_em at time zone v_fuso)) >= v_ini
       and date_trunc('month', (p.recebido_em at time zone v_fuso)) <= v_fim
     group by 1
  ),
  pdv as (
    select date_trunc('month', (v.criado_em at time zone v_fuso))::date as mes_ini,
           coalesce(sum(v.produtos_centavos + v.servicos_avulsos_centavos), 0)::int as pdv
      from public.pdv_vendas v
     where v.barbearia_id = v_bar
       and date_trunc('month', (v.criado_em at time zone v_fuso)) >= v_ini
       and date_trunc('month', (v.criado_em at time zone v_fuso)) <= v_fim
     group by 1
  ),
  desp as (
    select date_trunc('month', d.data)::date as mes_ini,
           coalesce(sum(d.valor_centavos), 0)::int as despesas
      from public.despesas d
     where d.barbearia_id = v_bar
       and d.data >= v_ini::date
       and d.data < (v_fim::date + interval '1 month')
     group by 1
  ),
  cons as (
    select g.mes_ini,
           extract(year  from g.mes_ini)::int as ano,
           extract(month from g.mes_ini)::int as mes,
           coalesce(pg.receita, 0) + coalesce(pdv.pdv, 0)   as entradas_centavos,
           coalesce(desp.despesas, 0)                       as despesas_centavos,
           coalesce(pg.comissao, 0)                         as comissoes_centavos,
           coalesce(pg.receita, 0) + coalesce(pdv.pdv, 0)
             - coalesce(desp.despesas, 0)                   as saldo_centavos
      from generate_series(v_ini, v_fim, interval '1 month') as g(mes_ini)
      left join pg   on pg.mes_ini   = g.mes_ini
      left join pdv  on pdv.mes_ini  = g.mes_ini
      left join desp on desp.mes_ini = g.mes_ini
  )
  select
    coalesce(jsonb_agg(to_jsonb(r) - 'mes_ini' order by r.mes_ini)
             filter (where r.ano = v_ano), '[]'::jsonb),
    coalesce(jsonb_agg(to_jsonb(r) - 'mes_ini' order by r.mes_ini)
             filter (where r.mes_ini >= (v_d1 - interval '5 months')::date
                     and r.mes_ini <= v_d1), '[]'::jsonb),
    coalesce(sum(r.entradas_centavos) filter (where r.ano = v_ano), 0)::int,
    coalesce(sum(r.despesas_centavos) filter (where r.ano = v_ano), 0)::int,
    coalesce(sum(r.comissoes_centavos) filter (where r.ano = v_ano), 0)::int,
    coalesce(sum(r.saldo_centavos) filter (where r.ano = v_ano), 0)::int
    into v_meses, v_ultimos, v_tot_entr, v_tot_desp, v_tot_comis, v_tot_saldo
    from cons r;

  return jsonb_build_object('ok', true,
    'ano', v_ano, 'fuso', v_fuso,
    'mes', jsonb_build_object(
      'numero_mes',              v_mes,
      'entradas_centavos',       v_entradas,
      'agenda_centavos',         v_pg_agenda,
      'mensalidades_centavos',   v_pg_mensal,
      'pdv_centavos',            v_pdv_total,
      'despesas_centavos',       v_despesas,
      'comissoes_centavos',      v_comissoes,
      'saldo_centavos',          v_entradas - v_despesas,
      'agendados',               v_ag,
      'atendidos',               v_at,
      'cancelados',              v_can,
      'qtde_movimentos',         v_movimentos,
      'ticket_medio_centavos',   case when v_movimentos = 0 then null
                                   else round(v_entradas::numeric / v_movimentos)::int end,
      'por_forma',               v_forms,
      'despesas_por_categoria',  v_categorias),
    'ultimos', v_ultimos,
    'meses', v_meses,
    'totais_ano', jsonb_build_object(
      'entradas_centavos',  v_tot_entr,
      'despesas_centavos',  v_tot_desp,
      'comissoes_centavos', v_tot_comis,
      'saldo_centavos',     v_tot_saldo));
end $$;

-- ------------------------------------------------------------
-- QUEM PODE CHAMAR — só autenticados (a função recusa o funcionário)
-- ------------------------------------------------------------
revoke execute on function public.painel_financeiro_consolidado(integer,integer) from public, anon;
grant execute on function public.painel_financeiro_consolidado(integer,integer) to authenticated;

-- ============================================================
-- FIM — 26-financeiro-consolidado.sql
-- ============================================================
