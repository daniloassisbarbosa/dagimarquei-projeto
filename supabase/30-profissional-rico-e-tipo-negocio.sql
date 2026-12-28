-- ============================================================================
-- 30-profissional-rico-e-tipo-negocio.sql — DagiMarquei (17/12/2026)
-- BLOCO 3 — Painel do profissional rico (docs/26 §2.3):
--   A) extrato de comissão do mês dia a dia, SÓ-DO-PRÓPRIO (régua do SQL 12)
--   B) meta do mês definida pelo dono na ficha do profissional
-- M1 — Tipo de negócio (docs/32):
--   C) barbearias.tipo_negocio (barbearia | salao | manicure | estetica)
--   D) painel_salvar_estabelecimento ganha p_tipo_negocio (7 → 8 args)
-- Fonte única da comissão: pagamentos (valor) × agendamentos.comissao_pct_snapshot
-- (mesma conta do caixa SQL 11 e do resumo SQL 12) — RN2 preservada.
-- Régua: revoke do anon/public + grant authenticated (401/42501 = existe e é fechado).
-- ============================================================================

-- ============================================================
-- A) META DO MÊS na ficha do profissional (dono define)
-- ============================================================
alter table public.profissionais
  add column if not exists meta_mensal_centavos integer
  check (meta_mensal_centavos is null or meta_mensal_centavos >= 0);

-- ============================================================
-- B) EXTRATO DO MÊS do profissional — SÓ-DO-PRÓPRIO
--    (papel 'funcionario' vê o dele; dono NÃO usa esta RPC —
--     o dono já vê comissão no caixa/relatórios)
-- ============================================================
create or replace function public.painel_prof_extrato(
  p_ano integer default null,
  p_mes integer default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_bar       uuid;
  v_prof      uuid;
  v_fuso      text;
  v_ano       integer;
  v_mes       integer;
  v_primeiro  date;
  v_ultimo    date;
  v_meta      integer;
  v_dias      jsonb;
  v_qtde      integer;
  v_base      integer;
  v_comissao  integer;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_prof := public.usuario_profissional_id();
  if v_prof is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;

  -- mês corrente no fuso da casa quando não informado
  if p_ano is null and p_mes is null then
    v_ano := extract(year  from (now() at time zone v_fuso))::int;
    v_mes := extract(month from (now() at time zone v_fuso))::int;
  elsif p_ano is null or p_mes is null then
    return jsonb_build_object('ok', false, 'erro', 'mes_incompleto');
  else
    if p_ano < 2000 or p_ano > 2100 then
      return jsonb_build_object('ok', false, 'erro', 'ano_invalido');
    end if;
    if p_mes < 1 or p_mes > 12 then
      return jsonb_build_object('ok', false, 'erro', 'mes_invalido');
    end if;
    v_ano := p_ano;
    v_mes := p_mes;
  end if;

  v_primeiro := make_date(v_ano, v_mes, 1);
  v_ultimo   := (date_trunc('month', v_primeiro) + interval '1 month - 1 day')::date;

  select p.meta_mensal_centavos into v_meta
    from public.profissionais p
   where p.id = v_prof
     and p.barbearia_id = v_bar
     and p.ativo;

  -- dias com movimento (mesma fonte e mesma conta do caixa — SQL 11)
  select coalesce(jsonb_agg(to_jsonb(x) order by x.data), '[]'::jsonb)
    into v_dias
    from (
      select (pg.recebido_em at time zone v_fuso)::date as data,
             count(*)::int as qtde,
             coalesce(sum(pg.valor_centavos), 0)::int as base_centavos,
             coalesce(sum(round(pg.valor_centavos * a.comissao_pct_snapshot / 100.0)), 0)::int as comissao_centavos
        from public.pagamentos pg
        join public.agendamentos a on a.id = pg.agendamento_id
       where a.barbearia_id = v_bar
         and a.profissional_id = v_prof
         and pg.estornado_em is null
         and a.comissao_pct_snapshot is not null
         and (pg.recebido_em at time zone v_fuso)::date between v_primeiro and v_ultimo
       group by 1
    ) x;

  select coalesce(count(*), 0)::int,
         coalesce(sum(pg.valor_centavos), 0)::int,
         coalesce(sum(round(pg.valor_centavos * a.comissao_pct_snapshot / 100.0)), 0)::int
    into v_qtde, v_base, v_comissao
    from public.pagamentos pg
    join public.agendamentos a on a.id = pg.agendamento_id
   where a.barbearia_id = v_bar
     and a.profissional_id = v_prof
     and pg.estornado_em is null
     and a.comissao_pct_snapshot is not null
     and (pg.recebido_em at time zone v_fuso)::date between v_primeiro and v_ultimo;

  return jsonb_build_object(
    'ok', true,
    'ano', v_ano,
    'mes', v_mes,
    'meta_mensal_centavos', v_meta,
    'total', jsonb_build_object(
      'qtde', v_qtde,
      'base_centavos', v_base,
      'comissao_centavos', v_comissao),
    'dias', v_dias);
end $$;

-- ============================================================
-- B2) META SALVAR — dono define/limpa a meta de um profissional da casa
-- ============================================================
create or replace function public.painel_prof_meta_salvar(
  p_profissional_id uuid,
  p_meta_centavos   integer default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar uuid;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;
  if p_meta_centavos is not null and p_meta_centavos < 0 then
    return jsonb_build_object('ok', false, 'erro', 'meta_invalida');
  end if;

  update public.profissionais
     set meta_mensal_centavos = p_meta_centavos
   where id = p_profissional_id
     and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_nao_encontrado');
  end if;

  return jsonb_build_object('ok', true,
    'profissional_id', p_profissional_id,
    'meta_mensal_centavos', p_meta_centavos);
end $$;

-- ============================================================
-- C) TIPO DE NEGÓCIO na casa (M1 — docs/32)
-- ============================================================
alter table public.barbearias
  add column if not exists tipo_negocio text not null default 'barbearia'
  check (tipo_negocio in ('barbearia','salao','manicure','estetica'));

-- ============================================================
-- D) SALVAR ESTABELECIMENTO ganha p_tipo_negocio (7 → 8 args)
--    (assim como o SQL 27 fez com a capa: dropa a velha, cria a nova)
-- ============================================================
drop function if exists public.painel_salvar_estabelecimento(text,text,text,text,text,text,text);

create or replace function public.painel_salvar_estabelecimento(
  p_nome       text,
  p_whatsapp   text,
  p_endereco   text,
  p_instagram  text,
  p_facebook   text,
  p_logo_url   text default null,
  p_capa_url   text default null,
  p_tipo_negocio text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar   uuid;
  v_nome  text;
  v_zap   text;
  v_end   text;
  v_ig    text;
  v_fb    text;
  v_logo  text;
  v_capa  text;
  v_tipo  text;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  -- nome: 2 a 60 caracteres
  v_nome := btrim(coalesce(p_nome, ''));
  if length(v_nome) < 2 or length(v_nome) > 60 then
    return jsonb_build_object('ok', false, 'erro', 'nome_casa_invalido');
  end if;

  -- whatsapp: opcional; só dígitos; 10-13 dígitos; sem o 55, completa
  v_zap := regexp_replace(coalesce(p_whatsapp, ''), '\D', '', 'g');
  if v_zap = '' then
    v_zap := null;
  elsif length(v_zap) < 10 or length(v_zap) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'whatsapp_invalido');
  elsif length(v_zap) < 12 then
    v_zap := '55' || v_zap;
  end if;

  -- textos livres: vazio vira nulo
  v_end := nullif(btrim(coalesce(p_endereco, '')), '');
  v_ig  := nullif(btrim(coalesce(p_instagram, '')), '');
  v_fb  := nullif(btrim(coalesce(p_facebook, '')), '');
  if v_end is not null and length(v_end) > 200 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_ig is not null and length(v_ig) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_fb is not null and length(v_fb) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_ig is not null then
    v_ig := regexp_replace(v_ig, '^@+', '');
  end if;

  -- logo e capa: só do próprio bucket, na pasta da própria casa
  v_logo := nullif(btrim(coalesce(p_logo_url, '')), '');
  if v_logo is not null then
    if length(v_logo) > 400
       or left(v_logo, 8) <> 'https://'
       or strpos(v_logo, '/storage/v1/object/public/logos/' || v_bar::text || '/') = 0 then
      return jsonb_build_object('ok', false, 'erro', 'logo_invalido');
    end if;
  end if;
  v_capa := nullif(btrim(coalesce(p_capa_url, '')), '');
  if v_capa is not null then
    if length(v_capa) > 400
       or left(v_capa, 8) <> 'https://'
       or strpos(v_capa, '/storage/v1/object/public/logos/' || v_bar::text || '/') = 0 then
      return jsonb_build_object('ok', false, 'erro', 'capa_invalida');
    end if;
  end if;

  -- tipo de negócio: null = mantém o atual; senão só valores do catálogo
  if p_tipo_negocio is null then
    select tipo_negocio into v_tipo from public.barbearias where id = v_bar;
  elsif p_tipo_negocio in ('barbearia','salao','manicure','estetica') then
    v_tipo := p_tipo_negocio;
  else
    return jsonb_build_object('ok', false, 'erro', 'tipo_invalido');
  end if;

  update public.barbearias
     set nome         = v_nome,
         whatsapp     = v_zap,
         endereco     = v_end,
         instagram    = v_ig,
         facebook     = v_fb,
         logo_url     = v_logo,
         capa_url     = v_capa,
         tipo_negocio = v_tipo
   where id = v_bar;

  return jsonb_build_object('ok', true, 'estabelecimento', jsonb_build_object(
    'nome', v_nome, 'whatsapp', v_zap, 'endereco', v_end,
    'instagram', v_ig, 'facebook', v_fb,
    'logo_url', v_logo, 'capa_url', v_capa,
    'tipo_negocio', v_tipo));
end $$;

-- ============================================================
-- RÉGUAS DE ACESSO (padrão do projeto)
-- ============================================================
revoke all on function public.painel_prof_extrato(integer, integer)
  from public, anon, authenticated;
revoke all on function public.painel_prof_meta_salvar(uuid, integer)
  from public, anon, authenticated;
revoke all on function public.painel_salvar_estabelecimento(text,text,text,text,text,text,text,text)
  from public, anon, authenticated;

grant execute on function public.painel_prof_extrato(integer, integer) to authenticated;
grant execute on function public.painel_prof_meta_salvar(uuid, integer) to authenticated;
grant execute on function public.painel_salvar_estabelecimento(text,text,text,text,text,text,text,text) to authenticated;

-- ============================================================================
-- FIM — 30-profissional-rico-e-tipo-negocio.sql
-- ============================================================================
