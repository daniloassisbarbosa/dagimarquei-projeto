-- ============================================================
-- DAGIMARQUEI — 24-whatsapp-config.sql
-- Bloco 4 (WhatsApp) — ESTRUTURA GRATUITA, decisão do dono em
-- 11/12/2026: «cada estabelecimento vai usar a integração com a
-- API do WhatsApp para cada número — 1 número para cada
-- estabelecimento. Deixar pronta a estrutura, configurável e
-- editável pelo admin.»
--
-- O que é:
--   • Tabela `whatsapp_configs`: UMA linha por estabelecimento
--     (unique barbearia_id) — 1 número = 1 instância/conexão por
--     casa. Nada se mistura: cada casa tem a sua chave, a sua
--     instância e o seu número.
--   • RPCs do ADMIN: listar todas as casas com o status, salvar a
--     configuração de qualquer casa e conferir o preenchimento.
--     Edição NO admin.html, aba «WhatsApp API» (só o admin da
--     plataforma — as chaves não aparecem para dono nem funcionário).
--   • Gancho interno `whatsapp_config_de` para as funções de ENVIO
--     do Bloco 4 (Módulo 2) quando o dono autorizar — hoje nada é
--     enviado e NENHUMA mensagem sai.
--
-- O que NÃO faz:
--   • Não envia nada e não conecta de verdade — isso é o Bloco 4
--     de envio (decisão separada: só quando for gratuito). O campo
--     `provedor` aceita Evolution API auto-hospedada (grátis),
--     Meta Cloud API, Z-API ou outro, sem mudar a estrutura.
--
-- Segurança:
--   • RLS LIGADA e SEM política: ninguém lê/escreve a tabela por
--     REST direto (a api_key é secreta). Tudo via SECURITY DEFINER
--     com admin_guard (admin + 2FA, ou SQL Editor do dono do
--     projeto). O gancho interno tem EXECUTE revogado de todos.
--
-- Custo: R$ 0.
-- ============================================================

begin;

-- ------------------------------------------------------------
-- 1) TABELA — 1 configuração por estabelecimento
-- ------------------------------------------------------------
create table if not exists public.whatsapp_configs (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null unique
                  references public.barbearias(id) on delete cascade,
  ativo           boolean not null default false,
                  -- interruptor da integração desta casa
  provedor        text not null default 'evolution_api'
                  check (provedor in ('evolution_api','meta_cloud','zapi','outro')),
  api_url         text,
                  -- ex.: https://api.minha-evolution.com  (sem barra final)
  api_key         text,
                  -- chave/token da instância — SECRETA, só admin vê
  instancia       text,
                  -- nome/id da instância (1 casa = 1 instância)
  numero          text,
                  -- número conectado, só dígitos com 55 (ex.: 5511912345678)
  status_conexao  text not null default 'nao_configurado'
                  check (status_conexao in
                  ('nao_configurado','aguardando_qr','conectado','erro')),
  observacao      text,
  atualizado_em   timestamptz not null default now(),
  criado_em       timestamptz not null default now()
);

create index if not exists idx_whatsapp_configs_casa
  on public.whatsapp_configs (barbearia_id);

alter table public.whatsapp_configs enable row level security;

-- RLS sem política NENHUMA: REST direto devolve 0 linhas para
-- anon E authenticated. O admin passa só pelas funções abaixo.
revoke all on public.whatsapp_configs from anon, authenticated;

-- ------------------------------------------------------------
-- 2) LISTAR — todas as casas com a config (aba do admin)
-- ------------------------------------------------------------
create or replace function public.admin_whatsapp_listar()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_g jsonb;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;

  return jsonb_build_object('ok', true, 'casas', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',              b.id,
      'nome',            b.nome,
      'slug',            b.slug,
      'whatsapp_exibicao', b.whatsapp,   -- número de VITRINE (wa.me), outro campo
      'casa_ativa',      b.ativo,
      'zap_ativo',       coalesce(w.ativo, false),
      'provedor',        w.provedor,
      'api_url',         w.api_url,
      'api_key',         w.api_key,
      'instancia',       w.instancia,
      'numero',          w.numero,
      'status_conexao',  coalesce(w.status_conexao, 'nao_configurado'),
      'observacao',      w.observacao,
      'atualizado_em',   w.atualizado_em
    ) order by b.nome)
    from public.barbearias b
    left join public.whatsapp_configs w on w.barbearia_id = b.id
  ), '[]'::jsonb));
end $$;

-- ------------------------------------------------------------
-- 3) SALVAR — upsert da config de uma casa (só admin)
-- ------------------------------------------------------------
create or replace function public.admin_whatsapp_salvar(
  p_barbearia_id uuid,
  p_ativo        boolean,
  p_provedor     text,
  p_api_url      text,
  p_api_key      text,
  p_instancia    text,
  p_numero       text,
  p_observacao   text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_g        jsonb;
  v_admin    uuid;
  v_bar      record;
  v_zap      text;
  v_url      text;
  v_prov     text;
  v_status   text;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := v_g->>'admin_id';

  select id, nome, slug into v_bar
    from public.barbearias where id = p_barbearia_id;
  if v_bar.id is null then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  -- provedor conhecido?
  v_prov := btrim(coalesce(p_provedor, 'evolution_api'));
  if v_prov not in ('evolution_api','meta_cloud','zapi','outro') then
    return jsonb_build_object('ok', false, 'erro', 'provedor_invalido');
  end if;

  -- URL: se preenchida, precisa começar com http(s) e fica sem barra final
  v_url := btrim(coalesce(p_api_url, ''));
  if v_url <> '' then
    if v_url !~* '^https?://.+' then
      return jsonb_build_object('ok', false, 'erro', 'url_invalida');
    end if;
    v_url := regexp_replace(v_url, '/+$', '');
  end if;

  -- número: só dígitos; 10-13; sem o 55, completa com 55 (padrão do SQL 20)
  v_zap := regexp_replace(coalesce(p_numero, ''), '\D', '', 'g');
  if v_zap <> '' then
    if length(v_zap) < 10 or length(v_zap) > 13 then
      return jsonb_build_object('ok', false, 'erro', 'whatsapp_invalido');
    end if;
    if left(v_zap, 2) <> '55' then
      v_zap := '55' || v_zap;
    end if;
  end if;

  -- para ATIVAR a integração, precisa do pacote completo
  if coalesce(p_ativo, false) then
    if v_url = '' or btrim(coalesce(p_api_key, '')) = ''
       or btrim(coalesce(p_instancia, '')) = '' or v_zap = '' then
      return jsonb_build_object('ok', false, 'erro', 'zap_incompleto');
    end if;
    v_status := 'aguardando_qr';   -- ligou: aguardando a conexão real (Bloco 4)
  else
    v_status := case when v_url = '' or btrim(coalesce(p_api_key, '')) = ''
                     then 'nao_configurado'
                     else coalesce((select status_conexao
                                      from public.whatsapp_configs
                                     where barbearia_id = v_bar.id),
                                   'nao_configurado')::text
                end;
  end if;

  insert into public.whatsapp_configs
    (barbearia_id, ativo, provedor, api_url, api_key, instancia,
     numero, status_conexao, observacao)
  values
    (v_bar.id, coalesce(p_ativo, false), v_prov,
     nullif(v_url, ''), nullif(btrim(coalesce(p_api_key, '')), ''),
     nullif(btrim(coalesce(p_instancia, '')), ''), nullif(v_zap, ''),
     v_status, nullif(btrim(coalesce(p_observacao, '')), ''))
  on conflict (barbearia_id) do update
    set ativo          = excluded.ativo,
        provedor       = excluded.provedor,
        api_url        = excluded.api_url,
        api_key        = excluded.api_key,
        instancia      = excluded.instancia,
        numero         = excluded.numero,
        status_conexao = excluded.status_conexao,
        observacao     = excluded.observacao,
        atualizado_em  = now();

  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'whatsapp_salvar',
          jsonb_build_object('slug', v_bar.slug,
                             'ativo', coalesce(p_ativo, false),
                             'provedor', v_prov,
                             'numero', v_zap,
                             'status', v_status));

  return jsonb_build_object('ok', true, 'barbearia',
    jsonb_build_object('id', v_bar.id, 'slug', v_bar.slug),
    'zap', jsonb_build_object('ativo', coalesce(p_ativo, false),
           'provedor', v_prov, 'numero', v_zap, 'status_conexao', v_status));
end $$;

-- ------------------------------------------------------------
-- 4) CONFERIR — checklist de preenchimento (não conecta de
--    verdade ainda; o teste real de conexão é do Bloco 4)
-- ------------------------------------------------------------
create or replace function public.admin_whatsapp_testar(p_barbearia_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_g   jsonb;
  v_w   public.whatsapp_configs;
  v_faltando text[] := '{}';
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;

  select * into v_w from public.whatsapp_configs
    where barbearia_id = p_barbearia_id;
  if v_w.barbearia_id is null then
    return jsonb_build_object('ok', false, 'erro', 'config_nao_encontrada');
  end if;

  if coalesce(v_w.api_url, '') = '' then
    v_faltando := v_faltando || 'api_url';
  elsif v_w.api_url !~* '^https?://.+' then
    v_faltando := v_faltando || 'api_url_formato';
  end if;
  if coalesce(v_w.api_key, '') = '' then
    v_faltando := v_faltando || 'api_key';
  elsif length(v_w.api_key) < 8 then
    v_faltando := v_faltando || 'api_key_curta';
  end if;
  if coalesce(v_w.instancia, '') = '' then
    v_faltando := v_faltando || 'instancia';
  end if;
  if coalesce(v_w.numero, '') = '' then
    v_faltando := v_faltando || 'numero';
  elsif length(v_w.numero) < 10 or length(v_w.numero) > 13 then
    v_faltando := v_faltando || 'numero_formato';
  end if;

  return jsonb_build_object('ok', true,
    'ativo',         v_w.ativo,
    'provedor',      v_w.provedor,
    'numero',        v_w.numero,
    'status_conexao', v_w.status_conexao,
    'pronto_para_envio', (v_faltando = '{}'),
    'faltando',      to_jsonb(v_faltando),
    'mensagem', case when v_faltando = '{}'
      then 'Configuração completa — pronta para conectar quando o envio do Bloco 4 for autorizado.'
      else 'Falta preencher: ' || array_to_string(v_faltando, ', ') || '.'
    end);
end $$;

-- ------------------------------------------------------------
-- 5) GANCHO INTERNO — para as funções de ENVIO do Bloco 4
--    (Módulo 2). EXECUTE revogado: ninguém chama por REST —
--    só funções SECURITY DEFINER do projeto / SQL Editor.
-- ------------------------------------------------------------
create or replace function public.whatsapp_config_de(p_barbearia_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_w public.whatsapp_configs;
begin
  select * into v_w from public.whatsapp_configs
    where barbearia_id = p_barbearia_id;
  if v_w.barbearia_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_configurado');
  end if;
  return jsonb_build_object('ok', true,
    'ativo',         v_w.ativo,
    'provedor',      v_w.provedor,
    'api_url',       v_w.api_url,
    'api_key',       v_w.api_key,
    'instancia',     v_w.instancia,
    'numero',        v_w.numero,
    'status_conexao', v_w.status_conexao);
end $$;

-- acesso: as 3 do admin só para logados; o gancho interno, para NINGUÉM
revoke all on function public.admin_whatsapp_listar() from public;
grant execute on function public.admin_whatsapp_listar() to authenticated;
revoke all on function public.admin_whatsapp_salvar(uuid,boolean,text,text,text,text,text,text)
  from public;
grant execute on function public.admin_whatsapp_salvar(uuid,boolean,text,text,text,text,text,text)
  to authenticated;
revoke all on function public.admin_whatsapp_testar(uuid) from public;
grant execute on function public.admin_whatsapp_testar(uuid) to authenticated;
revoke all on function public.whatsapp_config_de(uuid) from public, anon, authenticated;

commit;

-- ------------------------------------------------------------
-- Como testar (SQL Editor):
--   select public.admin_whatsapp_listar();   → ok:true + casas[]
--   (as demais precisam do login admin com 2FA — teste pela aba
--    «WhatsApp API» do admin.html)
-- Próximo passo quando o dono autorizar o envio: funções do
-- Módulo 2 usando public.whatsapp_config_de(barbearia_id).
-- ------------------------------------------------------------
