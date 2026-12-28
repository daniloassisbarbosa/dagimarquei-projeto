-- ============================================================================
-- 31-antes-depois.sql — DagiMarquei (22/12/2026) — docs/34 (docs/26 §4)
-- ANTES/DEPOIS na ficha do cliente + «Trabalhos da casa» na vitrine:
--   A) tabela antes_depois — par de fotos amarrado ao cliente (timeline A2)
--   B) RPCs do painel (SÓ DONO): listar / salvar / excluir / publicar
--   C) vitrine do site: cliente_antesdepois_casa (anon lê SÓ as publicadas — A1)
-- Fotos ficam no bucket 'galeria' na pasta da PRÓPRIA casa (<casa-uuid>/ad-*),
-- mesma régua do SQL 27 (painel_logo_pode_escrever exige 1º trecho = casa).
-- Publicar registra consentimento_em — RN3 (rastreabilidade).
-- Régua: revoke do anon/public + grant authenticated (401/42501 = existe e é fechado).
-- ============================================================================

-- ============================================================
-- A) TABELA
-- ============================================================
create table if not exists public.antes_depois (
  id                uuid primary key default gen_random_uuid(),
  barbearia_id      uuid not null references public.barbearias(id) on delete cascade,
  cliente_id        uuid references public.clientes(id) on delete set null,
  servico_nome      text,
  profissional_nome text,
  data_referencia   date not null default current_date,
  url_antes         text not null,
  url_depois        text not null,
  observacao        text,
  publicado         boolean not null default false,
  consentimento_em  timestamptz,
  criado_em         timestamptz not null default now()
);

create index if not exists idx_ad_casa_cli
  on public.antes_depois (barbearia_id, cliente_id, data_referencia desc);

drop trigger if exists trg_contrato_ad on public.antes_depois;
create trigger trg_contrato_ad before insert or update or delete on public.antes_depois
  for each row execute function public.trava_contrato();

alter table public.antes_depois enable row level security;

drop policy if exists dono_total_ad on public.antes_depois;
create policy dono_total_ad on public.antes_depois
  for all to authenticated
  using (barbearia_id = public.usuario_barbearia_id())
  with check (barbearia_id = public.usuario_barbearia_id());

drop policy if exists vitrine_ad on public.antes_depois;
create policy vitrine_ad on public.antes_depois
  for select to anon using (
    publicado = true and exists (
      select 1 from public.barbearias b
      where b.id = barbearia_id and b.ativo = true));

-- ============================================================
-- B) RPCs DO PAINEL — SÓ DONO
-- ============================================================
create or replace function public.painel_ad_listar(
  p_cliente_id uuid default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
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

  return jsonb_build_object('ok', true, 'pares',
    coalesce((
      select jsonb_agg(to_jsonb(x) order by x.data_referencia desc, x.criado_em desc)
        from (
          select a.id, a.cliente_id, a.servico_nome, a.profissional_nome,
                 a.data_referencia, a.url_antes, a.url_depois,
                 a.observacao, a.publicado, a.consentimento_em, a.criado_em,
                 c.nome as cliente_nome
            from public.antes_depois a
            left join public.clientes c on c.id = a.cliente_id
           where a.barbearia_id = v_bar
             and (p_cliente_id is null or a.cliente_id = p_cliente_id)
        ) x
    ), '[]'::jsonb));
end $$;

create or replace function public.painel_ad_salvar(
  p_id                uuid default null,
  p_cliente_id        uuid default null,
  p_url_antes         text default null,
  p_url_depois        text default null,
  p_observacao        text default null,
  p_servico_nome      text default null,
  p_profissional_nome text default null,
  p_data              date default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_a text; v_d text; v_obs text; v_sv text; v_pf text;
  v_novo uuid;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  v_a := nullif(btrim(coalesce(p_url_antes, '')), '');
  v_d := nullif(btrim(coalesce(p_url_depois, '')), '');
  if v_a is null or v_d is null then
    return jsonb_build_object('ok', false, 'erro', 'fotos_obrigatorias');
  end if;
  if length(v_a) > 400 or length(v_d) > 400
     or left(v_a, 8) <> 'https://' or left(v_d, 8) <> 'https://'
     or strpos(v_a, '/storage/v1/object/public/galeria/' || v_bar::text || '/') = 0
     or strpos(v_d, '/storage/v1/object/public/galeria/' || v_bar::text || '/') = 0 then
    return jsonb_build_object('ok', false, 'erro', 'foto_invalida');
  end if;

  v_obs := nullif(btrim(coalesce(p_observacao, '')), '');
  v_sv  := nullif(btrim(coalesce(p_servico_nome, '')), '');
  v_pf  := nullif(btrim(coalesce(p_profissional_nome, '')), '');
  if v_obs is not null and length(v_obs) > 300 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_sv is not null and length(v_sv) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_pf is not null and length(v_pf) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;

  if p_cliente_id is not null then
    if not exists (select 1 from public.clientes c
                    where c.id = p_cliente_id and c.barbearia_id = v_bar) then
      return jsonb_build_object('ok', false, 'erro', 'cliente_nao_encontrado');
    end if;
  end if;

  -- edição NÃO re-publica: só a ação de publicar registra consentimento
  update public.antes_depois
     set url_antes = v_a, url_depois = v_d, observacao = v_obs,
         servico_nome = v_sv, profissional_nome = v_pf,
         data_referencia = coalesce(p_data, data_referencia),
         cliente_id = p_cliente_id
   where id = p_id and barbearia_id = v_bar;
  if found then
    return jsonb_build_object('ok', true, 'id', p_id);
  end if;

  insert into public.antes_depois
    (barbearia_id, cliente_id, servico_nome, profissional_nome,
     data_referencia, url_antes, url_depois, observacao)
  values
    (v_bar, p_cliente_id, v_sv, v_pf,
     coalesce(p_data, current_date), v_a, v_d, v_obs)
  returning id into v_novo;

  return jsonb_build_object('ok', true, 'id', v_novo);
end $$;

create or replace function public.painel_ad_excluir(p_id uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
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
  delete from public.antes_depois
   where id = p_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'par_nao_encontrado');
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.painel_ad_publicar(p_id uuid, p_publicar boolean)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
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
  update public.antes_depois
     set publicado = p_publicar,
         consentimento_em = case when p_publicar then now() else consentimento_em end
   where id = p_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'par_nao_encontrado');
  end if;
  return jsonb_build_object('ok', true, 'publicado', p_publicar);
end $$;

-- ============================================================
-- C) VITRINE DO SITE — anon lê SÓ as publicadas de casa ativa (A1)
-- ============================================================
create or replace function public.cliente_antesdepois_casa(p_slug text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar uuid;
begin
  select id into v_bar from public.barbearias
   where slug = lower(btrim(coalesce(p_slug, ''))) and ativo = true;
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'casa_invalida');
  end if;

  return jsonb_build_object('ok', true, 'pares',
    coalesce((
      select jsonb_agg(to_jsonb(x) order by x.data_referencia desc)
        from (
          select servico_nome, profissional_nome, data_referencia,
                 url_antes, url_depois, observacao
            from public.antes_depois
           where barbearia_id = v_bar
             and publicado = true
           order by data_referencia desc
           limit 12
        ) x
    ), '[]'::jsonb));
end $$;

-- ============================================================
-- RÉGUAS DE ACESSO (padrão do projeto)
-- ============================================================
revoke all on function public.painel_ad_listar(uuid)
  from public, anon, authenticated;
revoke all on function public.painel_ad_salvar(uuid,uuid,text,text,text,text,text,date)
  from public, anon, authenticated;
revoke all on function public.painel_ad_excluir(uuid)
  from public, anon, authenticated;
revoke all on function public.painel_ad_publicar(uuid,boolean)
  from public, anon, authenticated;
revoke all on function public.cliente_antesdepois_casa(text)
  from public, anon, authenticated;

grant execute on function public.painel_ad_listar(uuid)                 to authenticated;
grant execute on function public.painel_ad_salvar(uuid,uuid,text,text,text,text,text,date) to authenticated;
grant execute on function public.painel_ad_excluir(uuid)                to authenticated;
grant execute on function public.painel_ad_publicar(uuid,boolean)       to authenticated;
grant execute on function public.cliente_antesdepois_casa(text)         to anon, authenticated;

-- ============================================================================
-- FIM — 31-antes-depois.sql
-- ============================================================================
