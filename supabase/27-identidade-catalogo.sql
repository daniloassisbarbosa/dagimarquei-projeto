-- ============================================================
-- DAGIMARQUEI — 27-identidade-catalogo.sql
-- FASE IDENTIDADE & CATÁLOGO (pedido do dono em 13/12/2026):
--   «no painel o dono precisa ter acesso para fazer upload de logo
--    e fundo de logo (capa); seria interessante ter um catálogo com
--    foto ou galerias».
--
-- O que entra:
--   1) barbearias.capa_url — a CAPA (fundo) do topo do site. A logo
--      já existia (SQL 20) e continua no bucket 'logos'; a capa
--      também vai no bucket 'logos', na pasta da própria casa
--      (capa-<hora>.<ext>) — as políticas de lá já protegem.
--   2) servicos.foto_url — FOTO DO SERVIÇO: aparece na vitrine e
--      convence o cliente antes de marcar.
--   3) galeria_fotos — GALERIA do site (trabalhos do dia a dia,
--      o espaço, antes/depois) com legenda, ordem e ativo.
--      RLS: dono total na própria casa; vitrine pública (anon) só
--      lê as ATIVAS de casa ativa — mesmo desenho da vitrine de
--      serviços do SQL 01.
--   4) Bucket 'galeria' no Storage (público para leitura, 4 MB,
--      PNG/JPG/WEBP) com as MESMAS políticas do 'logos': leitura
--      pública e gravação/apagamento só do dono DENTRO da pasta da
--      própria casa (painel_logo_pode_escrever — a checagem é da
--      pasta, vale para qualquer bucket).
--   5) painel_salvar_estabelecimento ganha p_capa_url (a assinatura
--      antiga de 6 textos é aposentada e recriada).
--   6) RPCs da galeria: listar / salvar / excluir — SÓ O DONO
--      (mesma régua dos produtos do SQL 23).
--
-- Regras do modelo de dados: barbearia_id em toda tabela nova +
-- RLS, trava do contrato nas fotos, servidor valida que a URL da
-- foto aponta para a PASTA DA PRÓPRIA CASA.
-- Ordem: rodar DEPOIS do 20 (criou o bucket logos e a checagem de
-- pasta). Idempotente: pode rodar mais de uma vez.
-- ============================================================

-- ------------------------------------------------------------
-- 1) COLUNAS NOVAS (a logo já era; agora a capa e a foto do serviço)
-- ------------------------------------------------------------
alter table public.barbearias add column if not exists capa_url text;
alter table public.servicos  add column if not exists foto_url text;

-- ------------------------------------------------------------
-- 2) SALVAR OS DADOS DA CASA — assinatura ganha p_capa_url
-- ------------------------------------------------------------
drop function if exists public.painel_salvar_estabelecimento(text,text,text,text,text,text);

create or replace function public.painel_salvar_estabelecimento(
  p_nome       text,
  p_whatsapp   text,
  p_endereco   text,
  p_instagram  text,
  p_facebook   text,
  p_logo_url   text default null,
  p_capa_url   text default null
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

  update public.barbearias
     set nome      = v_nome,
         whatsapp  = v_zap,
         endereco  = v_end,
         instagram = v_ig,
         facebook  = v_fb,
         logo_url  = v_logo,
         capa_url  = v_capa
   where id = v_bar;

  return jsonb_build_object('ok', true, 'estabelecimento', jsonb_build_object(
    'nome', v_nome, 'whatsapp', v_zap, 'endereco', v_end,
    'instagram', v_ig, 'facebook', v_fb,
    'logo_url', v_logo, 'capa_url', v_capa));
end $$;

revoke execute on function public.painel_salvar_estabelecimento(text,text,text,text,text,text,text)
  from public, anon, authenticated;
grant execute on function public.painel_salvar_estabelecimento(text,text,text,text,text,text,text)
  to authenticated;

-- ------------------------------------------------------------
-- 3) TABELA DA GALERIA
-- ------------------------------------------------------------
create table if not exists public.galeria_fotos (
  id            uuid primary key default gen_random_uuid(),
  barbearia_id  uuid not null references public.barbearias(id) on delete cascade,
  foto_url      text not null,
  legenda       text,
  ordem         integer not null default 0 check (ordem >= 0),
  ativo         boolean not null default true,
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);

create index if not exists idx_galeria_casa on public.galeria_fotos (barbearia_id, ativo, ordem);

drop trigger if exists trg_galeria_atualizado on public.galeria_fotos;
create trigger trg_galeria_atualizado before update on public.galeria_fotos
  for each row execute function public.set_atualizado_em();

-- Trava do contrato: casa suspensa não grava nada (mesma régua do 09/23)
drop trigger if exists trg_contrato_galeria on public.galeria_fotos;
create trigger trg_contrato_galeria before insert or update or delete on public.galeria_fotos
  for each row execute function public.trava_contrato();

-- RLS: dono total na própria casa; anon lê só as ativas de casa ativa
alter table public.galeria_fotos enable row level security;

drop policy if exists dono_total_galeria_fotos on public.galeria_fotos;
create policy dono_total_galeria_fotos on public.galeria_fotos
  for all to authenticated
  using (barbearia_id = public.usuario_barbearia_id())
  with check (barbearia_id = public.usuario_barbearia_id());

drop policy if exists vitrine_galeria on public.galeria_fotos;
create policy vitrine_galeria on public.galeria_fotos
  for select to anon using (
    ativo = true and exists (
      select 1 from public.barbearias b
      where b.id = barbearia_id and b.ativo = true));

-- ------------------------------------------------------------
-- 4) BUCKET 'galeria' (público para leitura · 4 MB · PNG/JPG/WEBP)
-- ------------------------------------------------------------
do $$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('galeria', 'galeria', true, 4194304,
            array['image/png','image/jpeg','image/webp'])
    on conflict (id) do update
      set public = true,
          file_size_limit = 4194304,
          allowed_mime_types = array['image/png','image/jpeg','image/webp'];
  else
    raise notice 'schema storage ausente (ambiente local) — bucket galeria pulado';
  end if;
exception when others then
  raise notice 'bucket galeria: %', sqlerrm;
end $$;

-- Políticas: leitura pública; gravação/apagamento só do dono, só na
-- pasta da própria casa (a mesma checagem do bucket logos — a função
-- olha a PASTA do caminho, vale para qualquer bucket).
do $$
begin
  if not exists (select 1 from information_schema.tables
                  where table_schema = 'storage' and table_name = 'objects') then
    raise notice 'storage.objects ausente (ambiente local) — políticas puladas';
    return;
  end if;

  execute 'drop policy if exists galeria_ler on storage.objects';
  execute 'create policy galeria_ler on storage.objects
             for select to anon, authenticated
             using (bucket_id = ''galeria'')';

  execute 'drop policy if exists galeria_gravar on storage.objects';
  execute 'create policy galeria_gravar on storage.objects
             for insert to authenticated
             with check (bucket_id = ''galeria''
                         and public.painel_logo_pode_escrever(name))';

  execute 'drop policy if exists galeria_trocar on storage.objects';
  execute 'create policy galeria_trocar on storage.objects
             for update to authenticated
             using (bucket_id = ''galeria''
                    and public.painel_logo_pode_escrever(name))
             with check (bucket_id = ''galeria''
                         and public.painel_logo_pode_escrever(name))';

  execute 'drop policy if exists galeria_apagar on storage.objects';
  execute 'create policy galeria_apagar on storage.objects
             for delete to authenticated
             using (bucket_id = ''galeria''
                    and public.painel_logo_pode_escrever(name))';
exception
  when others then
    raise notice 'políticas do bucket galeria: %', sqlerrm;
end $$;

-- ------------------------------------------------------------
-- 5) RPCs DA GALERIA — SÓ O DONO (régua dos produtos, SQL 23)
-- ------------------------------------------------------------
-- 5a) Listar TODAS (inclusive ocultas) — a tela da galeria é do dono
create or replace function public.painel_galeria_listar()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar   uuid;
  v_fotos jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'so_dono');
  end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.ordem, x.criado_em desc), '[]'::jsonb)
    into v_fotos
    from (select g.id, g.foto_url, g.legenda, g.ordem, g.ativo, g.criado_em
            from public.galeria_fotos g
           where g.barbearia_id = v_bar) x;
  return jsonb_build_object('ok', true, 'fotos', v_fotos);
end $$;

-- 5b) Salvar (criar se p_id é nulo; editar se presente)
create or replace function public.painel_galeria_salvar(
  p_id       uuid default null,
  p_foto_url text default null,
  p_legenda  text default null,
  p_ordem    integer default null,
  p_ativo    boolean default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar     uuid;
  v_url     text;
  v_leg     text;
  v_ordem   integer;
  v_ativo   boolean;
  v_id      uuid;
  v_row     jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'so_dono');
  end if;
  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  v_leg := nullif(btrim(coalesce(p_legenda, '')), '');
  if v_leg is not null and length(v_leg) > 120 then
    return jsonb_build_object('ok', false, 'erro', 'legenda_longa');
  end if;
  if p_ordem is not null and p_ordem < 0 then
    return jsonb_build_object('ok', false, 'erro', 'ordem_invalida');
  end if;
  v_ativo := coalesce(p_ativo, true);

  if p_id is null then
    -- CRIAR: foto é obrigatória e tem que apontar para a pasta da casa
    v_url := nullif(btrim(coalesce(p_foto_url, '')), '');
    if v_url is null then
      return jsonb_build_object('ok', false, 'erro', 'foto_obrigatoria');
    end if;
    if length(v_url) > 400
       or left(v_url, 8) <> 'https://'
       or strpos(v_url, '/storage/v1/object/public/galeria/' || v_bar::text || '/') = 0 then
      return jsonb_build_object('ok', false, 'erro', 'foto_invalida');
    end if;
    select coalesce(max(g.ordem), 0) + 1 into v_ordem
      from public.galeria_fotos g where g.barbearia_id = v_bar;
    insert into public.galeria_fotos (barbearia_id, foto_url, legenda, ordem, ativo)
      values (v_bar, v_url, v_leg, coalesce(p_ordem, v_ordem), v_ativo)
      returning id into v_id;
    return jsonb_build_object('ok', true, 'foto', jsonb_build_object(
      'id', v_id, 'foto_url', v_url, 'legenda', v_leg,
      'ordem', coalesce(p_ordem, v_ordem), 'ativo', v_ativo));
  end if;

  -- EDITAR: precisa existir na própria casa
  v_id := p_id;
  if not exists (select 1 from public.galeria_fotos g
                  where g.id = v_id and g.barbearia_id = v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'nao_encontrada');
  end if;
  if p_foto_url is not null then
    v_url := nullif(btrim(p_foto_url), '');
    if v_url is null
       or length(v_url) > 400
       or left(v_url, 8) <> 'https://'
       or strpos(v_url, '/storage/v1/object/public/galeria/' || v_bar::text || '/') = 0 then
      return jsonb_build_object('ok', false, 'erro', 'foto_invalida');
    end if;
  end if;
  update public.galeria_fotos g
     set foto_url = coalesce(v_url, g.foto_url),
         legenda  = coalesce(v_leg,  g.legenda),
         ordem    = coalesce(p_ordem, g.ordem),
         ativo    = v_ativo
   where g.id = v_id and g.barbearia_id = v_bar
   returning to_jsonb(g) into v_row;
  return jsonb_build_object('ok', true, 'foto', v_row);
end $$;

-- 5c) Excluir (a foto do Storage é apagada pela tela com o token do dono)
create or replace function public.painel_galeria_excluir(
  p_id uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_url text;
  v_n   integer := 0;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'so_dono');
  end if;
  select g.foto_url into v_url
    from public.galeria_fotos g
   where g.id = p_id and g.barbearia_id = v_bar;
  if v_url is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_encontrada');
  end if;
  delete from public.galeria_fotos g
   where g.id = p_id and g.barbearia_id = v_bar;
  get diagnostics v_n = row_count;
  return jsonb_build_object('ok', true, 'apagou', v_n > 0, 'foto_url', v_url);
end $$;

-- ------------------------------------------------------------
-- 6) QUEM PODE CHAMAR — só autenticados (as funções recusam funcionário)
-- ------------------------------------------------------------
revoke execute on function public.painel_galeria_listar() from public, anon, authenticated;
revoke execute on function public.painel_galeria_salvar(uuid,text,text,integer,boolean) from public, anon, authenticated;
revoke execute on function public.painel_galeria_excluir(uuid) from public, anon, authenticated;

grant execute on function public.painel_galeria_listar() to authenticated;
grant execute on function public.painel_galeria_salvar(uuid,text,text,integer,boolean) to authenticated;
grant execute on function public.painel_galeria_excluir(uuid) to authenticated;

-- ============================================================
-- FIM — 27-identidade-catalogo.sql
-- ============================================================
