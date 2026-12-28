-- ============================================================
-- DAGIMARQUEI — 34-admin-2-onboarding-metricas.sql
-- Rodada docs/39 (aprovada pelo dono em 28/12/2026):
--
--   A) ADMIN 2.0 — cadastro do parceiro ganha:
--      • p_whatsapp OPCIONAL (casa pode testar sem WhatsApp);
--      • p_tipo_negocio (barbearia | salao | manicure | estetica);
--      • admin_atualizar_estabelecimento — ficha editável;
--      • admin_redefinir_senha_dono — nova senha mostrada 1x na tela;
--      • admin_ficha_estabelecimento — ficha completa (dados,
--        contrato, onboarding e métricas do piloto);
--      • admin_listar_estabelecimentos ganha tipo_negocio + onboarding.
--
--   B) ONBOARDING — checklist de 6 itens da casa:
--      serviços, equipe, vínculos, escala, horários da casa e
--      identidade visual (logo/capa). NÃO exige WhatsApp (teste).
--      Função pública da casa: painel_onboarding() (só dono).
--
--   C) MEDIR O PILOTO — números por casa nos últimos 30/90 dias
--      (agendados ocorridos, atendidos, faltas, cancelados, taxa de
--      presença, receita do caixa sem estorno, ticket médio,
--      clientes atendidos, recorrentes, total e novos).
--
-- Regras: admin_guard() em toda função admin; revoke public/anon +
-- grant authenticated; log de auditoria NUNCA guarda senha.
-- Idempotente (rodar de novo não quebra). Ordem: depois do 30/33.
-- ============================================================

-- ============================================================
-- 1) ONBOARDING DA CASA (helper interno — não é RPC pública)
-- ============================================================
create or replace function public.dagi_onboarding_da_casa(p_bar uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_servicos boolean := false;
  v_equipe   boolean := false;
  v_vinculos boolean := false;
  v_escala   boolean := false;
  v_horarios boolean := false;
  v_visual   boolean := false;
  v_itens    jsonb;
  v_feitos   integer := 0;
begin
  if p_bar is null then
    return null;
  end if;

  select
    coalesce(jsonb_array_length(b.horarios_funcionamento), 0) > 0,
    (coalesce(btrim(b.logo_url), '') <> '' or coalesce(btrim(b.capa_url), '') <> '')
    into v_horarios, v_visual
    from public.barbearias b where b.id = p_bar;
  if not found then
    return null;
  end if;

  select exists (select 1 from public.servicos s
                  where s.barbearia_id = p_bar and s.ativo)
    into v_servicos;

  select exists (select 1 from public.profissionais p
                  where p.barbearia_id = p_bar and p.ativo)
    into v_equipe;

  select exists (
    select 1
      from public.profissional_servicos ps
      join public.profissionais p on p.id = ps.profissional_id
       and p.barbearia_id = p_bar and p.ativo
      join public.servicos s on s.id = ps.servico_id
       and s.barbearia_id = p_bar and s.ativo
     where ps.barbearia_id = p_bar and ps.ativo)
    into v_vinculos;

  select exists (
    select 1
      from public.escalas e
      join public.profissionais p on p.id = e.profissional_id
       and p.barbearia_id = p_bar and p.ativo
     where e.barbearia_id = p_bar and e.ativo)
    into v_escala;

  v_itens := jsonb_build_array(
    jsonb_build_object('chave', 'servicos', 'titulo', 'Cadastre pelo menos um serviço',
      'dica', 'Cadastros → Serviços', 'acao', 'servicos', 'feito', v_servicos),
    jsonb_build_object('chave', 'equipe', 'titulo', 'Cadastre sua equipe',
      'dica', 'Cadastros → Equipe', 'acao', 'equipe', 'feito', v_equipe),
    jsonb_build_object('chave', 'vinculos', 'titulo', 'Diga quem atende cada serviço',
      'dica', 'Cadastros → Equipe (marque os serviços de cada profissional)',
      'acao', 'vinculos', 'feito', v_vinculos),
    jsonb_build_object('chave', 'escala', 'titulo', 'Defina os horários de atendimento',
      'dica', 'Cadastros → Horários', 'acao', 'escala', 'feito', v_escala),
    jsonb_build_object('chave', 'horarios', 'titulo', 'Preencha os dias em que a casa abre',
      'dica', 'Configuração do negócio → horários de funcionamento',
      'acao', 'horarios', 'feito', v_horarios),
    jsonb_build_object('chave', 'visual', 'titulo', 'Coloque sua logo ou capa',
      'dica', 'Configuração do negócio → logo/capa', 'acao', 'visual', 'feito', v_visual)
  );

  select count(*)::integer into v_feitos
    from jsonb_array_elements(v_itens) e
   where coalesce((e->>'feito')::boolean, false);

  return jsonb_build_object(
    'itens', v_itens,
    'feitos', v_feitos,
    'total', 6,
    'pct', round(100.0 * v_feitos / 6)::integer
  );
end $$;

revoke execute on function public.dagi_onboarding_da_casa(uuid) from public, anon, authenticated;

-- ============================================================
-- 2) PAINEL — onboarding da própria casa (só dono autenticado)
-- ============================================================
create or replace function public.painel_onboarding()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar uuid;
  v_onb jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  v_onb := public.dagi_onboarding_da_casa(v_bar);
  return jsonb_build_object('ok', true) ||
         coalesce(v_onb, jsonb_build_object('itens', '[]'::jsonb,
                                            'feitos', 0, 'total', 6, 'pct', 0));
end $$;

revoke execute on function public.painel_onboarding() from public, anon;
grant execute on function public.painel_onboarding() to authenticated;

-- ============================================================
-- 3) LISTAR ESTABELECIMENTOS — ganha tipo_negocio + onboarding
-- ============================================================
create or replace function public.admin_listar_estabelecimentos()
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

  return jsonb_build_object('ok', true, 'estabelecimentos', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',                 b.id,
      'nome',               b.nome,
      'slug',               b.slug,
      'tipo_negocio',       b.tipo_negocio,
      'whatsapp',           b.whatsapp,
      'ativo',              b.ativo,
      'contrato_status',    b.contrato_status,
      'contrato_validade',  to_char(b.contrato_validade, 'YYYY-MM-DD'),
      'operante',           public.barbearia_operante(b.id),
      'dono_email', (select u.email
                       from public.usuarios_painel vp
                       join auth.users u on u.id = vp.user_id
                      where vp.barbearia_id = b.id and vp.ativo and vp.papel = 'dono'
                      limit 1),
      'profissionais_ativos', (select count(*) from public.profissionais p
                                where p.barbearia_id = b.id and p.ativo),
      'servicos_ativos',      (select count(*) from public.servicos s
                                where s.barbearia_id = b.id and s.ativo),
      'agendamentos_30d',     (select count(*) from public.agendamentos a
                                where a.barbearia_id = b.id
                                  and a.criado_em >= now() - interval '30 days'),
      'onboarding',         public.dagi_onboarding_da_casa(b.id),
      'criado_em',          b.criado_em
    ) order by b.criado_em)
    from public.barbearias b), '[]'::jsonb));
end $$;

revoke execute on function public.admin_listar_estabelecimentos() from public, anon;
grant execute on function public.admin_listar_estabelecimentos() to authenticated;

-- ============================================================
-- 4) CRIAR ESTABELECIMENTO v2
--    Assinatura nova (14 args): + p_tipo_negocio DEFAULT 'barbearia'
--    p_whatsapp passa a ser OPCIONAL (vazio = casa de teste sem WhatsApp).
--    A assinatura antiga (13 args) é removida para não haver sobrecarga.
-- ============================================================
drop function if exists public.admin_criar_estabelecimento(
  text, text, text, text, text, text, text, text, text,
  integer, numeric, jsonb, integer);

create or replace function public.admin_criar_estabelecimento(
  p_nome                    text,
  p_slug                    text,
  p_whatsapp                text,
  p_email_dono              text,
  p_senha_dono              text,
  p_cor                     text    default null,
  p_endereco                text    default null,
  p_instagram               text    default null,
  p_mensagem                text    default null,
  p_prazo_cancelamento_horas integer default 4,
  p_comissao_padrao_pct     numeric default 40,
  p_horarios                jsonb   default null,   -- [{"dia":2,"abre":"09:00","fecha":"19:00"}]
  p_dias_contrato           integer default null,   -- null = sem prazo
  p_tipo_negocio            text    default 'barbearia'
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_g       jsonb;
  v_admin   uuid;
  v_user_id uuid;
  v_bar_id  uuid;
  v_email   text;
  v_slug    text;
  v_zap     text;
  v_validade date;
  v_passo   text;
  v_tipo    text;
  e         jsonb;
  v_dia     integer;
  v_abre    time;
  v_fecha   time;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  -- ---------- validações (o servidor não confia na tela) ----------
  p_nome := btrim(coalesce(p_nome, ''));
  if length(p_nome) < 2 or length(p_nome) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;

  v_slug := lower(btrim(coalesce(p_slug, '')));
  if v_slug !~ '^[a-z0-9]([a-z0-9-]{0,38}[a-z0-9])?$'
     or v_slug in ('admin','painel','api','auth') then
    return jsonb_build_object('ok', false, 'erro', 'slug_invalido');
  end if;

  -- whatsapp OPCIONAL: vazio = casa de teste sem WhatsApp;
  -- se preenchido, normaliza (só dígitos; 10-13; completa 55).
  v_zap := regexp_replace(coalesce(p_whatsapp, ''), '\D', '', 'g');
  if v_zap = '' then
    v_zap := null;
  elsif length(v_zap) < 10 or length(v_zap) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'whatsapp_invalido');
  elsif length(v_zap) < 12 then
    v_zap := '55' || v_zap;
  end if;

  v_tipo := lower(btrim(coalesce(p_tipo_negocio, 'barbearia')));
  if v_tipo = '' then v_tipo := 'barbearia'; end if;
  if v_tipo not in ('barbearia','salao','manicure','estetica') then
    return jsonb_build_object('ok', false, 'erro', 'tipo_invalido');
  end if;

  v_email := lower(btrim(coalesce(p_email_dono, '')));
  if v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
     or length(v_email) > 120 then
    return jsonb_build_object('ok', false, 'erro', 'email_invalido');
  end if;

  if length(coalesce(p_senha_dono, '')) < 8 or length(p_senha_dono) > 72 then
    return jsonb_build_object('ok', false, 'erro', 'senha_curta');
  end if;

  if p_comissao_padrao_pct is not null
     and (p_comissao_padrao_pct < 0 or p_comissao_padrao_pct > 100) then
    return jsonb_build_object('ok', false, 'erro', 'comissao_invalida');
  end if;

  if p_prazo_cancelamento_horas is null or p_prazo_cancelamento_horas < 0
     or p_prazo_cancelamento_horas > 720 then
    return jsonb_build_object('ok', false, 'erro', 'prazo_invalido');
  end if;

  if p_dias_contrato is not null
     and (p_dias_contrato < 1 or p_dias_contrato > 3660) then
    return jsonb_build_object('ok', false, 'erro', 'prazo_invalido');
  end if;

  -- horários: array [{"dia":0-6,"abre":"HH:MI","fecha":"HH:MI"}]
  if p_horarios is not null then
    if jsonb_typeof(p_horarios) <> 'array' then
      return jsonb_build_object('ok', false, 'erro', 'horarios_invalidos');
    end if;
    for e in select * from jsonb_array_elements(p_horarios) loop
      begin
        v_dia   := (e->>'dia')::integer;
        v_abre  := (e->>'abre')::time;
        v_fecha := (e->>'fecha')::time;
      exception when others then
        return jsonb_build_object('ok', false, 'erro', 'horarios_invalidos');
      end;
      if v_dia not between 0 and 6 or v_fecha <= v_abre then
        return jsonb_build_object('ok', false, 'erro', 'horarios_invalidos');
      end if;
    end loop;
  end if;

  if p_dias_contrato is not null then
    v_validade := (now() at time zone 'America/Sao_Paulo')::date + p_dias_contrato;
  end if;

  -- ---------- pré-checagens (nada criado ainda; mensagens claras) ----------
  if exists (select 1 from public.barbearias where slug = v_slug) then
    return jsonb_build_object('ok', false, 'erro', 'slug_em_uso');
  end if;
  if exists (select 1 from auth.users where lower(email) = v_email) then
    return jsonb_build_object('ok', false, 'erro', 'email_em_uso');
  end if;

  -- ---------- criação (TUDO ou NADA) ----------
  v_user_id := gen_random_uuid();
  v_passo := 'usuario';
  begin
    insert into auth.users
      (instance_id, id, aud, role, email, encrypted_password,
       email_confirmed_at, confirmation_token, recovery_token,
       email_change, email_change_token_new,
       phone_change, phone_change_token,
       raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values
      ('00000000000000000000000000000000', v_user_id, 'authenticated', 'authenticated',
       v_email, crypt(p_senha_dono, gen_salt('bf', 10)),
       now(), encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb, now(), now());

    v_passo := 'identidade';
    begin
      insert into auth.identities
        (user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
      values
        (v_user_id, 'email', 'email',
         jsonb_build_object('sub', v_user_id::text, 'email', v_email),
         now(), now(), now());
    exception when others then
      null;
    end;

    v_passo := 'barbearia';
    insert into public.barbearias
      (nome, slug, cor_primaria, whatsapp, endereco, instagram,
       horarios_funcionamento, comissao_padrao_pct, prazo_cancelamento_horas,
       mensagem_apos_prazo, contrato_validade, tipo_negocio)
    values
      (p_nome, v_slug,
       coalesce(nullif(btrim(coalesce(p_cor, '')), ''), '#D4AF37'),
       v_zap,
       nullif(btrim(coalesce(p_endereco, '')), ''),
       nullif(btrim(coalesce(p_instagram, '')), ''),
       coalesce(p_horarios, '[]'::jsonb),
       p_comissao_padrao_pct,
       p_prazo_cancelamento_horas,
       nullif(btrim(coalesce(p_mensagem, '')), ''),
       v_validade,
       v_tipo)
    returning id into v_bar_id;

    v_passo := 'vinculo';
    insert into public.usuarios_painel (barbearia_id, user_id, papel)
    values (v_bar_id, v_user_id, 'dono');
  exception
    when unique_violation then
      return jsonb_build_object('ok', false, 'erro',
        case v_passo when 'usuario' then 'email_em_uso' else 'slug_em_uso' end);
  end;

  -- ---------- auditoria (a senha NUNCA vai para o log) ----------
  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'criar_estabelecimento',
          jsonb_build_object('slug', v_slug, 'email_dono', v_email,
                             'tipo_negocio', v_tipo,
                             'tem_whatsapp', v_zap is not null,
                             'dias_contrato', p_dias_contrato));

  return jsonb_build_object('ok', true, 'barbearia', jsonb_build_object(
    'id', v_bar_id, 'slug', v_slug, 'email_dono', v_email,
    'tipo_negocio', v_tipo, 'whatsapp', v_zap,
    'contrato_validade', to_char(v_validade, 'YYYY-MM-DD')));
end $$;

revoke execute on function public.admin_criar_estabelecimento(
  text, text, text, text, text, text, text, text, text,
  integer, numeric, jsonb, integer, text) from public, anon;
grant execute on function public.admin_criar_estabelecimento(
  text, text, text, text, text, text, text, text, text,
  integer, numeric, jsonb, integer, text) to authenticated;

-- ============================================================
-- 5) ATUALIZAR ESTABELECIMENTO — ficha editável do admin
--    O slug (/b/<slug>) NÃO muda (endereço fixo da casa).
-- ============================================================
create or replace function public.admin_atualizar_estabelecimento(
  p_slug         text,
  p_nome         text,
  p_whatsapp     text default null,
  p_endereco     text default null,
  p_instagram    text default null,
  p_facebook     text default null,
  p_cor          text default null,
  p_tipo_negocio text default null,
  p_mensagem     text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_g     jsonb;
  v_admin uuid;
  v_bar   public.barbearias%rowtype;
  v_nome  text;
  v_zap   text;
  v_end   text;
  v_ig    text;
  v_fb    text;
  v_cor   text;
  v_tipo  text;
  v_msg   text;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  select * into v_bar from public.barbearias
    where slug = lower(btrim(coalesce(p_slug, '')));
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  v_nome := btrim(coalesce(p_nome, ''));
  if length(v_nome) < 2 or length(v_nome) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;

  v_zap := regexp_replace(coalesce(p_whatsapp, ''), '\D', '', 'g');
  if v_zap = '' then
    v_zap := null;
  elsif length(v_zap) < 10 or length(v_zap) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'whatsapp_invalido');
  elsif length(v_zap) < 12 then
    v_zap := '55' || v_zap;
  end if;

  v_cor := btrim(coalesce(p_cor, ''));
  if v_cor = '' then
    v_cor := coalesce(nullif(btrim(v_bar.cor_primaria), ''), '#D4AF37');
  elsif v_cor !~ '^#[0-9A-Fa-f]{6}$' then
    return jsonb_build_object('ok', false, 'erro', 'cor_invalida');
  end if;

  v_tipo := lower(btrim(coalesce(p_tipo_negocio, v_bar.tipo_negocio, 'barbearia')));
  if v_tipo not in ('barbearia','salao','manicure','estetica') then
    return jsonb_build_object('ok', false, 'erro', 'tipo_invalido');
  end if;

  v_end := nullif(btrim(coalesce(p_endereco, '')), '');
  v_ig  := nullif(btrim(coalesce(p_instagram, '')), '');
  v_fb  := nullif(btrim(coalesce(p_facebook, '')), '');
  v_msg := nullif(btrim(coalesce(p_mensagem, '')), '');
  if length(coalesce(v_end, '')) > 200 or length(coalesce(v_ig, '')) > 80
     or length(coalesce(v_fb, '')) > 80 or length(coalesce(v_msg, '')) > 500 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_ig is not null then
    v_ig := regexp_replace(v_ig, '^@+', '');
  end if;

  update public.barbearias b
     set nome                = v_nome,
         whatsapp            = v_zap,
         endereco            = v_end,
         instagram           = v_ig,
         facebook            = v_fb,
         cor_primaria        = v_cor,
         tipo_negocio        = v_tipo,
         mensagem_apos_prazo = v_msg
   where b.id = v_bar.id;

  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'admin_estabelecimento_atualizado',
          jsonb_build_object('slug', v_bar.slug, 'tipo_negocio', v_tipo,
                             'tem_whatsapp', v_zap is not null));

  return jsonb_build_object('ok', true, 'estabelecimento', jsonb_build_object(
    'slug', v_bar.slug, 'nome', v_nome, 'tipo_negocio', v_tipo,
    'whatsapp', v_zap, 'endereco', v_end, 'instagram', v_ig,
    'facebook', v_fb, 'cor_primaria', v_cor, 'mensagem_apos_prazo', v_msg));
end $$;

revoke execute on function public.admin_atualizar_estabelecimento(
  text, text, text, text, text, text, text, text, text) from public, anon;
grant execute on function public.admin_atualizar_estabelecimento(
  text, text, text, text, text, text, text, text, text) to authenticated;

-- ============================================================
-- 6) REDEFINIR SENHA DO DONO pelo admin
--    Gera nova hash bcrypt em auth.users; a senha vai SÓ na
--    resposta (a tela mostra uma vez) e NUNCA para o admin_log.
-- ============================================================
create or replace function public.admin_redefinir_senha_dono(
  p_slug       text,
  p_senha_nova text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_g       jsonb;
  v_admin   uuid;
  v_bar     public.barbearias%rowtype;
  v_user_id uuid;
  v_email   text;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;
  v_admin := (v_g->>'admin_id')::uuid;

  select * into v_bar from public.barbearias
    where slug = lower(btrim(coalesce(p_slug, '')));
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  if length(coalesce(p_senha_nova, '')) < 8 or length(p_senha_nova) > 72 then
    return jsonb_build_object('ok', false, 'erro', 'senha_curta');
  end if;

  select vp.user_id, u.email
    into v_user_id, v_email
    from public.usuarios_painel vp
    join auth.users u on u.id = vp.user_id
   where vp.barbearia_id = v_bar.id
     and vp.ativo
     and vp.papel = 'dono'
   order by vp.criado_em
   limit 1;

  if v_user_id is null then
    return jsonb_build_object('ok', false, 'erro', 'dono_nao_encontrado');
  end if;

  update auth.users
     set encrypted_password = crypt(p_senha_nova, gen_salt('bf', 10)),
         email_confirmed_at = coalesce(email_confirmed_at, now()),
         updated_at = now()
   where id = v_user_id;

  insert into public.admin_log (admin_id, acao, detalhe)
  values (v_admin, 'admin_senha_dono_redefinida',
          jsonb_build_object('slug', v_bar.slug, 'email_dono', v_email));

  return jsonb_build_object('ok', true,
    'email_dono', v_email,
    'mensagem', 'Senha redefinida. Ela não é salva no sistema — copie agora.');
end $$;

revoke execute on function public.admin_redefinir_senha_dono(text, text) from public, anon;
grant execute on function public.admin_redefinir_senha_dono(text, text) to authenticated;

-- ============================================================
-- 7) FICHA DO ESTABELECIMENTO — Admin 2.0
--    Dados + contrato + onboarding + métricas do piloto + zap api.
-- ============================================================
create or replace function public.admin_ficha_estabelecimento(p_slug text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_g        jsonb;
  v_bar      public.barbearias%rowtype;
  v_onb      jsonb;
  v_dono     text;
  v_zapcfg   jsonb;
  v_ocorridos integer := 0;
  v_atendidos integer := 0;
  v_cancelados integer := 0;
  v_faltas   integer := 0;
  v_pag_qtd  integer := 0;
  v_receita  bigint := 0;
  v_ticket   bigint := null;
  v_cli_atend integer := 0;
  v_cli_rec  integer := 0;
  v_cli_tot  integer := 0;
  v_cli_novos integer := 0;
  v_taxa     integer := null;
begin
  v_g := public.admin_guard();
  if not coalesce((v_g->>'ok')::boolean, false) then
    return jsonb_build_object('ok', false, 'erro', coalesce(v_g->>'erro', 'nao_eh_admin'));
  end if;

  select * into v_bar from public.barbearias
    where slug = lower(btrim(coalesce(p_slug, '')));
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'barbearia_nao_encontrada');
  end if;

  v_onb := public.dagi_onboarding_da_casa(v_bar.id);

  select u.email into v_dono
    from public.usuarios_painel vp
    join auth.users u on u.id = vp.user_id
   where vp.barbearia_id = v_bar.id and vp.ativo and vp.papel = 'dono'
   order by vp.criado_em
   limit 1;

  select coalesce((
    select jsonb_build_object(
      'zap_ativo', w.ativo,
      'provedor', w.provedor,
      'status_conexao', w.status_conexao,
      'numero', w.numero,
      'instancia', w.instancia,
      'api_url', w.api_url,
      'atualizado_em', w.atualizado_em)
      from public.whatsapp_configs w
     where w.barbearia_id = v_bar.id), 'null'::jsonb)
    into v_zapcfg;

  -- ----- métricas do piloto (janela de 30 dias; recorrentes 90) -----
  select count(*)::int,
         count(*) filter (where a.atendido_em is not null)::int,
         count(*) filter (where a.status = 'cancelado')::int,
         count(*) filter (where a.atendido_em is null
                            and a.status <> 'cancelado'
                            and a.inicio < now())::int
    into v_ocorridos, v_atendidos, v_cancelados, v_faltas
    from public.agendamentos a
   where a.barbearia_id = v_bar.id
     and a.inicio >= now() - interval '30 days'
     and a.inicio <= now();

  if (v_atendidos + v_faltas) > 0 then
    v_taxa := round(100.0 * v_atendidos / (v_atendidos + v_faltas))::int;
  end if;

  select count(*)::int, coalesce(sum(p.valor_centavos), 0)::bigint
    into v_pag_qtd, v_receita
    from public.pagamentos p
   where p.barbearia_id = v_bar.id
     and p.estornado_em is null
     and p.recebido_em >= now() - interval '30 days';

  if v_pag_qtd > 0 then
    v_ticket := round(v_receita::numeric / v_pag_qtd)::bigint;
  end if;

  select count(distinct a.cliente_id)::int
    into v_cli_atend
    from public.agendamentos a
   where a.barbearia_id = v_bar.id
     and a.inicio >= now() - interval '30 days'
     and a.inicio <= now()
     and a.atendido_em is not null;

  select count(*)::int
    into v_cli_rec
    from (select a.cliente_id
            from public.agendamentos a
           where a.barbearia_id = v_bar.id
             and a.atendido_em is not null
             and a.inicio >= now() - interval '90 days'
           group by a.cliente_id
          having count(*) >= 2) q;

  select count(*)::int,
         count(*) filter (where c.criado_em >= now() - interval '30 days')::int
    into v_cli_tot, v_cli_novos
    from public.clientes c
   where c.barbearia_id = v_bar.id;

  return jsonb_build_object('ok', true,
    'estabelecimento', jsonb_build_object(
      'id', v_bar.id,
      'nome', v_bar.nome,
      'slug', v_bar.slug,
      'tipo_negocio', v_bar.tipo_negocio,
      'whatsapp', v_bar.whatsapp,
      'endereco', v_bar.endereco,
      'instagram', v_bar.instagram,
      'facebook', v_bar.facebook,
      'cor_primaria', v_bar.cor_primaria,
      'mensagem_apos_prazo', v_bar.mensagem_apos_prazo,
      'logo_url', v_bar.logo_url,
      'capa_url', v_bar.capa_url,
      'criado_em', v_bar.criado_em,
      'ativo', v_bar.ativo,
      'contrato_status', v_bar.contrato_status,
      'contrato_validade', to_char(v_bar.contrato_validade, 'YYYY-MM-DD'),
      'operante', public.barbearia_operante(v_bar.id),
      'dono_email', v_dono,
      'mensalidade_valor_centavos', v_bar.mensalidade_valor_centavos,
      'mensalidade_dia', v_bar.mensalidade_dia),
    'onboarding', coalesce(v_onb, jsonb_build_object(
      'itens', '[]'::jsonb, 'feitos', 0, 'total', 6, 'pct', 0)),
    'metricas', jsonb_build_object(
      'janela_dias', 30,
      'ocorridos', v_ocorridos,
      'atendidos', v_atendidos,
      'faltas', v_faltas,
      'cancelados', v_cancelados,
      'taxa_presenca_pct', v_taxa,
      'receita_30d_centavos', v_receita,
      'pagamentos_30d', v_pag_qtd,
      'ticket_medio_centavos', v_ticket,
      'clientes_atendidos_30d', v_cli_atend,
      'clientes_recorrentes_90d', v_cli_rec,
      'clientes_total', v_cli_tot,
      'clientes_novos_30d', v_cli_novos),
    'whatsapp_api', v_zapcfg);
end $$;

revoke execute on function public.admin_ficha_estabelecimento(text) from public, anon;
grant execute on function public.admin_ficha_estabelecimento(text) to authenticated;

-- ============================================================
-- FIM — 34-admin-2-onboarding-metricas.sql
-- ============================================================
