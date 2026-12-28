-- ============================================================
-- DAGIMARQUEI — 12-funcoes-profissional-pin.sql
-- Fase 4 (parte 4A): ACESSO DO PROFISSIONAL AO PAINEL POR PIN
-- (aprovações do dono em 18/11/2026: 1-C, 2 não, 3 sim, 4 sim, 5 ok, 6 ok)
--
-- O que este arquivo entrega:
--
--   A) FUNDAÇÃO
--      A1. usuarios_painel ganha papel 'funcionario' + profissional_id.
--      A2. acessos_funcionarios ganha pin_sha256 (busca determinística
--          com SEGREDO dentro da função; o bcrypt continua sendo a
--          verificação real — PIN nunca em texto puro, D3.1).
--
--   B) PIN (dono define em Cadastros → Equipe)
--      B1. painel_definir_pin_funcionario(profissional, pin) — 6 dígitos;
--          cria/usa o usuário oculto do profissional no auth (e-mail
--          interno, senha = PIN); PIN único entre todos os ativos.
--      B2. painel_remover_pin_funcionario(profissional) — desliga o
--          acesso SEM apagar nada (RN3); senha do auth vira inútil.
--      B3. prof_entrar(pin) — o login da tela: procura pelo PIN e
--          devolve o e-mail oculto + PIN para abrir a sessão. A
--          trava de força bruta é GLOBAL (guarda única): 8 erros
--          em 5 minutos = 10 minutos bloqueados (ver A3).
--      B4. painel_equipe_acessos() — dono vê quem tem PIN e quem está
--          bloqueado (para a tela da Equipe).
--
--   C) O SERVIDOR SABE QUEM ESTÁ CHAMANDO (D2.6-3 / D3.2)
--      C1. usuario_painel_papel() / usuario_profissional_id().
--      C2. Reescreve as funções do painel (05/07) para o papel:
--          funcionário SÓ nos agendamentos dele (atender, pagar,
--          cancelar, agendar — para si mesmo, decisão 2; cadastra
--          cliente novo, decisão 3). Restaurar segue SÓ do dono.
--      C3. Caixa (11) fica SÓ do dono — funcionário recebe
--          'sem_permissao' mesmo que mexa na tela por fora.
--      C4. painel_quem_sou() — a tela descobre o papel.
--
--   D) O QUE O PROFISSIONAL VÊ (decisões 1-C e 6; D3.2/LGPD)
--      D1. painel_ocupacoes_da_casa(data) — os horários ocupados da
--          casa SEM nome de cliente (1-C: nos agendamentos dos outros
--          aparece só "Ocupado").
--      D2. painel_resumo_profissional() — comissões devida dele
--          (hoje · 7 dias · mês, mesma regra do caixa: sobre o que
--          ENTROU, com o % congelado no atendimento).
--
--   E) RLS — O BANCO TAMBÉM DECIDE
--      As políticas dono_total_* passam a exigir papel 'dono'
--      (antes bastava ter vínculo — o funcionário veria TUDO direto
--      pela API). O funcionário ganha só as leituras mínimas:
--      serviços/profissionais ativos (para agendar), os próprios
--      agendamentos, os clientes DELES, os próprios pagamentos e
--      histórico. Caixa/cadastros/escalas/bloqueios: nada.
--
-- Como as telas chamam:
--   POST {URL}/rest/v1/rpc/prof_entrar                  (anon, tela de login)
--   POST {URL}/rest/v1/rpc/painel_definir_pin_funcionario
--   POST {URL}/rest/v1/rpc/painel_remover_pin_funcionario
--   POST {URL}/rest/v1/rpc/painel_equipe_acessos
--   POST {URL}/rest/v1/rpc/painel_quem_sou
--   POST {URL}/rest/v1/rpc/painel_ocupacoes_da_casa
--   POST {URL}/rest/v1/rpc/painel_resumo_profissional
--   (o resto continua igual: 05/07/11)
--
-- Ordem: rodar DEPOIS do 09 e do 11. Idempotente.
-- ============================================================

-- ------------------------------------------------------------
-- A1) usuarios_painel: papel 'funcionario' + profissional_id
-- ------------------------------------------------------------
alter table public.usuarios_painel
  add column if not exists profissional_id uuid
    references public.profissionais(id) on delete cascade;

alter table public.usuarios_painel
  drop constraint if exists usuarios_painel_papel_check;
alter table public.usuarios_painel
  drop constraint if exists usuarios_painel_papel_chk;
alter table public.usuarios_painel
  add constraint usuarios_painel_papel_chk
    check (papel in ('dono','funcionario'));

-- ------------------------------------------------------------
-- A2) acessos_funcionarios: pin_sha256 (busca) — o PIN em si
--     continua só no bcrypt (pin_hash)
-- ------------------------------------------------------------
alter table public.acessos_funcionarios
  add column if not exists pin_sha256 text;

create unique index if not exists ux_pin_sha256_ativo
  on public.acessos_funcionarios (pin_sha256)
  where ativo and pin_sha256 is not null;

-- ------------------------------------------------------------
-- C1) quem está chamando (security definer: sem recursão de RLS)
-- ------------------------------------------------------------
create or replace function public.usuario_painel_papel()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select papel from public.usuarios_painel
  where user_id = auth.uid() and ativo
  limit 1;
$$;

create or replace function public.usuario_profissional_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select profissional_id from public.usuarios_painel
  where user_id = auth.uid() and ativo and papel = 'funcionario'
  limit 1;
$$;

-- ------------------------------------------------------------
-- B1) DEFINIR PIN (dono, Cadastros → Equipe)
-- ------------------------------------------------------------
create or replace function public.painel_definir_pin_funcionario(
  p_profissional_id uuid,
  p_pin text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions, auth
as $$
declare
  v_bar  uuid;
  v_prof public.profissionais%rowtype;
  v_sha  text;
  v_outro uuid;
  v_uid  uuid;
  v_email text;
  v_novo boolean := false;
  v_pepper constant text := 'dpf::v1::DagiMarquei::pin';
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null or public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  p_pin := btrim(coalesce(p_pin, ''));
  if p_pin !~ '^\d{6}$' then
    return jsonb_build_object('ok', false, 'erro', 'pin_invalido');
  end if;

  select * into v_prof from public.profissionais
    where id = p_profissional_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
  end if;

  v_sha := encode(digest(p_pin || v_pepper, 'sha256'), 'hex');

  -- PIN precisa ser único entre os acessos ativos (qualquer casa)
  select af.profissional_id into v_outro
    from public.acessos_funcionarios af
   where af.pin_sha256 = v_sha and af.ativo
     and af.profissional_id <> p_profissional_id
   limit 1;
  if v_outro is not null then
    return jsonb_build_object('ok', false, 'erro', 'pin_em_uso');
  end if;

  -- usuário oculto do profissional no auth (senha = PIN)
  v_email := 'prof-' || p_profissional_id || '@painel.dagimarquei.app';

  select id into v_uid from auth.users where lower(email) = lower(v_email) limit 1;
  if v_uid is null then
    v_novo := true;
    v_uid := gen_random_uuid();
    -- mesmo padrão do 10-criar-acesso-admin.sql (já validado no projeto)
    insert into auth.users
      (instance_id, id, aud, role, email, encrypted_password,
       email_confirmed_at, confirmation_token, recovery_token,
       email_change, email_change_token_new,
       phone_change, phone_change_token,
       raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values
      ('00000000000000000000000000000000', v_uid, 'authenticated', 'authenticated',
       lower(v_email), crypt(p_pin, gen_salt('bf', 10)),
       now(), encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       '{"provider":"email","providers":["email"]}'::jsonb,
       '{"painel":"funcionario"}'::jsonb, now(), now());
    -- identidade "email" (se o schema não aceitar, o login segue ok)
    begin
      insert into auth.identities
        (user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
      values
        (v_uid, 'email', 'email',
         jsonb_build_object('sub', v_uid::text, 'email', lower(v_email)),
         now(), now(), now());
    exception when others then
      null;
    end;
  else
    update auth.users set
      encrypted_password   = crypt(p_pin, gen_salt('bf', 10)),
      email_confirmed_at   = coalesce(email_confirmed_at, now()),
      raw_user_meta_data   = '{"painel":"funcionario"}'::jsonb,
      updated_at           = now()
     where id = v_uid;
  end if;

  -- vínculo de painel do profissional (RLS não tem INSERT aqui —
  -- a função é security definer: é o servidor criando, como no 08/10)
  insert into public.usuarios_painel
    (barbearia_id, user_id, papel, profissional_id, ativo)
  values
    (v_bar, v_uid, 'funcionario', p_profissional_id, true)
  on conflict (user_id) do update
    set papel           = 'funcionario',
        profissional_id = excluded.profissional_id,
        barbearia_id    = excluded.barbearia_id,
        ativo           = true;

  -- acesso (tabela pronta no schema: pin_hash bcrypt + trava de erros)
  insert into public.acessos_funcionarios
    (barbearia_id, profissional_id, pin_hash, pin_sha256,
     tentativas_erradas, bloqueado_ate, ativo)
  values
    (v_bar, p_profissional_id,
     crypt(p_pin, gen_salt('bf')), v_sha, 0, null, true)
  on conflict (profissional_id) do update
    set pin_hash           = excluded.pin_hash,
        pin_sha256         = excluded.pin_sha256,
        tentativas_erradas = 0,
        bloqueado_ate      = null,
        ativo              = true,
        atualizado_em      = now();

  -- (re)definir PIN também destrava a guarda global — o dono resolve
  update public.acessos_pin_guard
     set erros = 0, janela_inicio = null, bloqueado_ate = null, atualizado_em = now()
   where id = 1;

  return jsonb_build_object('ok', true, 'profissional', v_prof.nome,
                            'novo_acesso', v_novo);
end $$;

-- ------------------------------------------------------------
-- B2) REMOVER PIN (dono — desliga o acesso sem apagar nada, RN3)
-- ------------------------------------------------------------
create or replace function public.painel_remover_pin_funcionario(
  p_profissional_id uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions, auth
as $$
declare
  v_bar  uuid;
  v_prof public.profissionais%rowtype;
  v_uid  uuid;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null or public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select * into v_prof from public.profissionais
    where id = p_profissional_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
  end if;

  update public.acessos_funcionarios set
    ativo    = false,
    pin_sha256 = null,
    tentativas_erradas = 0,
    bloqueado_ate = null,
    atualizado_em = now()
   where profissional_id = p_profissional_id;

  -- a senha do auth vira inútil (defesa em profundidade)
  select up.user_id into v_uid
    from public.usuarios_painel up
   where up.profissional_id = p_profissional_id and up.papel = 'funcionario'
   limit 1;
  if v_uid is not null then
    update auth.users set
      encrypted_password = crypt(md5(random()::text || clock_timestamp()::text),
                                 gen_salt('bf')),
      raw_user_meta_data = '{"painel":"removido"}'::jsonb
     where id = v_uid;
    update public.usuarios_painel set ativo = false
     where user_id = v_uid;
  end if;

  return jsonb_build_object('ok', true, 'profissional', v_prof.nome);
end $$;

-- ------------------------------------------------------------
-- A3) GUARDA GLOBAL DE TENTATIVAS DO PIN
--     O login por PIN não tem identificador digitado (só o número),
--     então um PIN ERRADO não identifica nenhuma linha — a trava
--     por-profissional não funcionaria. A proteção real é GLOBAL:
--     8 erros em 5 minutos (qualquer que seja o motivo) = 10 min
--     bloqueados. Força bruta de 6 dígitos fica inviável; erros de
--     digitação esparsos não punem ninguém. Só o servidor mexe aqui.
-- ------------------------------------------------------------
create table if not exists public.acessos_pin_guard (
  id            smallint primary key default 1 check (id = 1),
  erros         integer not null default 0,
  janela_inicio timestamptz,
  bloqueado_ate timestamptz,
  atualizado_em timestamptz default now()
);
insert into public.acessos_pin_guard (id) values (1) on conflict (id) do nothing;
alter table public.acessos_pin_guard enable row level security;
revoke all on public.acessos_pin_guard from anon, authenticated;

-- ------------------------------------------------------------
-- B3) ENTRAR COM PIN (a tela de login chama como anon)
-- ------------------------------------------------------------
create or replace function public.prof_entrar(
  p_pin text
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions, auth
as $$
declare
  v_pepper constant text := 'dpf::v1::DagiMarquei::pin';
  v_sha    text;
  v_af     public.acessos_funcionarios%rowtype;
  v_prof   public.profissionais%rowtype;
  v_bar    public.barbearias%rowtype;
  v_g      public.acessos_pin_guard%rowtype;
  v_email  text;
  v_uid    uuid;
  v_min    integer;
begin
  -- ===== guarda global: bloqueado agora? =====
  select * into v_g from public.acessos_pin_guard where id = 1;
  if v_g.bloqueado_ate is not null and v_g.bloqueado_ate > now() then
    v_min := greatest(1, ceil(extract(epoch from (v_g.bloqueado_ate - now())) / 60)::integer);
    return jsonb_build_object('ok', false, 'erro', 'bloqueado', 'minutos', v_min);
  end if;

  p_pin := btrim(coalesce(p_pin, ''));
  -- entrada aceita 4–6 dígitos: os PINs legados tinham 4; PINs NOVOS
  -- são sempre de 6 (exigido na definição, linha abaixo)
  if p_pin !~ '^\d{4,6}$' then
    return jsonb_build_object('ok', false, 'erro', 'pin_invalido');
  end if;

  v_sha := encode(digest(p_pin || v_pepper, 'sha256'), 'hex');
  select * into v_af from public.acessos_funcionarios
    where pin_sha256 = v_sha and ativo
    limit 1;
  if not found then
    -- fallback legado: acessos criados ANTES do 12 (só pin_hash, sem
    -- pin_sha256 — ex.: os do seed). Achou? migra para o caminho novo.
    select * into v_af from public.acessos_funcionarios af
     where af.ativo and af.pin_sha256 is null
       and crypt(p_pin, af.pin_hash) = af.pin_hash
     limit 1;
    if not found then
      perform public._pin_erro_guard(v_g);
      return jsonb_build_object('ok', false, 'erro', 'pin_invalido');
    end if;
    update public.acessos_funcionarios
       set pin_sha256 = v_sha, atualizado_em = now()
     where id = v_af.id;
  end if;

  if v_af.bloqueado_ate is not null and v_af.bloqueado_ate > now() then
    v_min := greatest(1, ceil(extract(epoch from (v_af.bloqueado_ate - now())) / 60)::integer);
    return jsonb_build_object('ok', false, 'erro', 'bloqueado', 'minutos', v_min);
  end if;

  select * into v_prof from public.profissionais
    where id = v_af.profissional_id;
  if not v_prof.ativo then
    perform public._pin_erro_guard(v_g);
    return jsonb_build_object('ok', false, 'erro', 'pin_invalido');
  end if;

  -- verificação real (bcrypt); bcrypt falhar com sha igual é improvável
  -- (significaria hash divergente), mas a trava conta como erro também
  if crypt(p_pin, v_af.pin_hash) <> v_af.pin_hash then
    perform public._pin_erro_guard(v_g);
    update public.acessos_funcionarios set atualizado_em = now()
     where id = v_af.id;
    return jsonb_build_object('ok', false, 'erro', 'pin_invalido');
  end if;

  select * into v_bar from public.barbearias where id = v_af.barbearia_id;
  if not v_bar.ativo or not public.barbearia_operante(v_af.barbearia_id) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  -- sucesso: zera a guarda e o contador do acesso
  update public.acessos_pin_guard
     set erros = 0, janela_inicio = null, bloqueado_ate = null, atualizado_em = now()
   where id = 1;
  update public.acessos_funcionarios set
    tentativas_erradas = 0, bloqueado_ate = null, atualizado_em = now()
   where id = v_af.id;

  -- login oculto do profissional: se ainda não existe (acessos legados
  -- do seed), CRIA agora — migração automática na primeira entrada
  v_email := 'prof-' || v_prof.id || '@painel.dagimarquei.app';
  select id into v_uid from auth.users where lower(email) = lower(v_email) limit 1;
  if v_uid is null then
    v_uid := gen_random_uuid();
    insert into auth.users
      (instance_id, id, aud, role, email, encrypted_password,
       email_confirmed_at, confirmation_token, recovery_token,
       email_change, email_change_token_new,
       phone_change, phone_change_token,
       raw_app_meta_data, raw_user_meta_data, created_at, updated_at)
    values
      ('00000000000000000000000000000000', v_uid, 'authenticated', 'authenticated',
       lower(v_email), crypt(p_pin, gen_salt('bf', 10)),
       now(), encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       encode(gen_random_bytes(8),'hex'), encode(gen_random_bytes(8),'hex'),
       '{"provider":"email","providers":["email"]}'::jsonb,
       '{"painel":"funcionario"}'::jsonb, now(), now());
    begin
      insert into auth.identities
        (user_id, provider_id, provider, identity_data, last_sign_in_at, created_at, updated_at)
      values
        (v_uid, 'email', 'email',
         jsonb_build_object('sub', v_uid::text, 'email', lower(v_email)),
         now(), now(), now());
    exception when others then
      null;
    end;
  end if;

  -- garante o vínculo de painel (papel funcionario) ativo
  insert into public.usuarios_painel
    (barbearia_id, user_id, papel, profissional_id, ativo)
  values
    (v_af.barbearia_id, v_uid, 'funcionario', v_prof.id, true)
  on conflict (user_id) do update
    set papel = 'funcionario',
        profissional_id = excluded.profissional_id,
        barbearia_id = excluded.barbearia_id,
        ativo = true;

  return jsonb_build_object('ok', true,
    'email', v_email,
    'senha', p_pin,
    'profissional', v_prof.nome,
    'barbearia', v_bar.nome);
end $$;

-- registra um erro de PIN na guarda global (janela de 5 minutos;
-- 8 erros na janela = 10 minutos bloqueados) — interna do servidor
create or replace function public._pin_erro_guard(v_g public.acessos_pin_guard)
returns void
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_erros integer;
begin
  if v_g.janela_inicio is null or v_g.janela_inicio < now() - interval '5 minutes' then
    v_erros := 1;
    update public.acessos_pin_guard
       set erros = 1, janela_inicio = now(), bloqueado_ate = null, atualizado_em = now()
     where id = 1;
  else
    v_erros := v_g.erros + 1;
    update public.acessos_pin_guard
       set erros = v_erros,
           bloqueado_ate = case when v_erros >= 8 then now() + interval '10 minutes' else bloqueado_ate end,
           atualizado_em = now()
     where id = 1;
  end if;
end $$;

-- ------------------------------------------------------------
-- C4) QUEM SOU (a tela descobre o papel após o login)
-- ------------------------------------------------------------
create or replace function public.painel_quem_sou()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_bar   uuid;
  v_papel text;
  v_prof  uuid;
  v_nome  text;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_vinculado');
  end if;
  v_papel := coalesce(public.usuario_painel_papel(), 'dono');
  v_prof  := public.usuario_profissional_id();
  if v_prof is not null then
    select nome into v_nome from public.profissionais where id = v_prof;
  end if;
  return jsonb_build_object('ok', true,
    'papel', v_papel,
    'profissional_id', v_prof,
    'profissional_nome', v_nome,
    'barbearia_id', v_bar);
end $$;

-- ------------------------------------------------------------
-- D1) HORÁRIOS OCUPADOS DA CASA — SEM NOMES (decisão 1-C)
--     (o dia vem no fuso da casa, igual à agenda)
-- ------------------------------------------------------------
create or replace function public.painel_ocupacoes_da_casa(
  p_data date default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_bar  uuid;
  v_prof uuid;
  v_fuso text;
  v_dia  date;
  v_rows jsonb;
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
  v_dia := coalesce(p_data, (now() at time zone v_fuso)::date);

  select coalesce(jsonb_agg(to_jsonb(x) order by x.inicio), '[]'::jsonb)
    into v_rows
    from (select a.id, a.inicio, a.fim, a.status, a.profissional_id
            from public.agendamentos a
           where a.barbearia_id = v_bar
             and a.profissional_id <> v_prof
             and a.status <> 'cancelado'
             and (a.inicio at time zone v_fuso)::date = v_dia) x;

  return jsonb_build_object('ok', true, 'data', v_dia, 'ocupacoes', v_rows);
end $$;

-- ------------------------------------------------------------
-- D2) RESUMO DO PROFISSIONAL (decisão 6 — regra do caixa:
--     sobre o que ENTROU, % congelado no atendimento)
-- ------------------------------------------------------------
create or replace function public.painel_resumo_profissional()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_bar   uuid;
  v_prof  uuid;
  v_fuso  text;
  v_hoje  date;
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
  v_hoje := (now() at time zone v_fuso)::date;

  return jsonb_build_object(
    'ok', true,
    'hoje',   public._resumo_janela(v_bar, v_prof, v_fuso, v_hoje, v_hoje),
    'semana', public._resumo_janela(v_bar, v_prof, v_fuso, v_hoje - 6, v_hoje),
    'mes',    public._resumo_janela(v_bar, v_prof, v_fuso,
                                    date_trunc('month', v_hoje)::date, v_hoje));
end $$;

-- janela reutilizável do resumo (não exposta ao público)
create or replace function public._resumo_janela(
  p_bar uuid, p_prof uuid, p_fuso text, p_de date, p_ate date
)
returns jsonb
language sql
stable
security definer
set search_path = public, extensions
as $$
  select jsonb_build_object(
    'total_centavos', coalesce(sum(round(pg.valor_centavos * a.comissao_pct_snapshot / 100.0)), 0),
    'base_centavos',  coalesce(sum(pg.valor_centavos), 0),
    'qtde',           count(*))
    from public.pagamentos pg
    join public.agendamentos a on a.id = pg.agendamento_id
   where a.barbearia_id = p_bar
     and a.profissional_id = p_prof
     and pg.estornado_em is null
     and a.comissao_pct_snapshot is not null
     and (pg.recebido_em at time zone p_fuso)::date between p_de and p_ate;
$$;

-- ------------------------------------------------------------
-- B4) ACESSOS DA EQUIPE (dono — para a tela da Equipe)
-- ------------------------------------------------------------
create or replace function public.painel_equipe_acessos()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_bar  uuid;
  v_rows jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null or public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.ordem, x.nome), '[]'::jsonb)
    into v_rows
    from (select p.id, p.nome, p.ativo, p.ordem_exibicao as ordem,
                 coalesce(af.ativo, false) as tem_pin,
                 af.bloqueado_ate
            from public.profissionais p
            left join public.acessos_funcionarios af
                   on af.profissional_id = p.id
           where p.barbearia_id = v_bar) x;

  return jsonb_build_object('ok', true, 'acessos', v_rows);
end $$;

-- ============================================================
-- C2) FUNÇÕES DO PAINEL (05/07) REESCRITAS PARA O PAPEL
--     (mesmo comportamento do dono; funcionário só no dele)
-- ============================================================

-- 1) MARCAR/DESFAZER ATENDIMENTO -------------------------------
create or replace function public.painel_marcar_atendimento(
  p_agendamento_id uuid,
  p_realizado     boolean default true
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id uuid;
  v_ator   uuid;
  v_papel  text;
  v_meu    uuid;
  v_ag     public.agendamentos%rowtype;
  v_pct        numeric(5,2);
  v_pct_padrao numeric(5,2);
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator  := auth.uid();
  v_papel := public.usuario_painel_papel();
  v_meu   := public.usuario_profissional_id();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  -- funcionário só nos agendamentos dele
  if v_papel = 'funcionario' and v_ag.profissional_id <> v_meu then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  if p_realizado then
    if v_ag.status <> 'agendado' then
      return jsonb_build_object('ok', false, 'erro', 'estado_invalido');
    end if;
    if v_ag.atendido_em is not null then
      return jsonb_build_object('ok', false, 'erro', 'atendimento_ja_marcado');
    end if;

    select ps.comissao_pct into v_pct
      from public.profissional_servicos ps
     where ps.profissional_id = v_ag.profissional_id
       and ps.servico_id      = v_ag.servico_id
       and ps.ativo;
    select b.comissao_padrao_pct into v_pct_padrao
      from public.barbearias b where b.id = v_bar_id;
    v_pct := coalesce(v_pct, v_pct_padrao);

    update public.agendamentos
       set atendido_em = now(),
           comissao_pct_snapshot = v_pct
     where id = v_ag.id;

    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem,
       ator_usuario_id, ator_profissional_id)
    values
      (v_bar_id, v_ag.id, 'atendido',
       jsonb_build_object('comissao_pct', v_pct),
       v_papel, v_ator,
       case when v_papel = 'funcionario' then v_meu end);

    return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
      'id', v_ag.id, 'atendido_em', now(), 'comissao_pct_snapshot', v_pct));

  else
    if v_ag.atendido_em is null then
      return jsonb_build_object('ok', false, 'erro', 'atendimento_nao_marcado');
    end if;

    update public.agendamentos
       set atendido_em = null,
           comissao_pct_snapshot = null
     where id = v_ag.id;

    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem,
       ator_usuario_id, ator_profissional_id)
    values
      (v_bar_id, v_ag.id, 'alterado',
       jsonb_build_object('campo', 'atendido_em',
                          'antes', v_ag.atendido_em,
                          'depois', null,
                          'motivo', 'marcação de atendimento desfeita'),
       v_papel, v_ator,
       case when v_papel = 'funcionario' then v_meu end);

    return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
      'id', v_ag.id, 'atendido_em', null));
  end if;
end $$;

-- 2) REGISTRAR PAGAMENTO ---------------------------------------
create or replace function public.painel_registrar_pagamento(
  p_agendamento_id uuid,
  p_valor_centavos integer default null,
  p_forma          text    default 'pix',
  p_observacao     text    default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id uuid;
  v_ator   uuid;
  v_papel  text;
  v_meu    uuid;
  v_ag     public.agendamentos%rowtype;
  v_valor  integer;
  v_pag_id        uuid;
  v_recebido_em   timestamptz;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator  := auth.uid();
  v_papel := public.usuario_painel_papel();
  v_meu   := public.usuario_profissional_id();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  if v_papel = 'funcionario' and v_ag.profissional_id <> v_meu then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  p_forma := btrim(coalesce(p_forma, ''));
  if p_forma not in ('dinheiro','pix','cartao','outro') then
    return jsonb_build_object('ok', false, 'erro', 'forma_invalida');
  end if;

  v_valor := coalesce(p_valor_centavos, v_ag.preco_centavos_snapshot);
  if v_valor is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_preco_referencia');
  end if;
  if v_valor <= 0 then
    return jsonb_build_object('ok', false, 'erro', 'valor_invalido');
  end if;

  p_observacao := nullif(btrim(coalesce(p_observacao, '')), '');

  begin
    insert into public.pagamentos
      (barbearia_id, agendamento_id, valor_centavos, forma, registrado_por, observacao)
    values
      (v_bar_id, v_ag.id, v_valor, p_forma,
       case when v_papel = 'funcionario' then 'funcionario' else 'dono' end,
       left(p_observacao, 300))
    returning id, recebido_em into v_pag_id, v_recebido_em;
  exception
    when unique_violation then
      return jsonb_build_object('ok', false, 'erro', 'pagamento_ja_registrado');
  end;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem,
     ator_usuario_id, ator_profissional_id)
  values
    (v_bar_id, v_ag.id, 'pagamento',
     jsonb_build_object('valor_centavos', v_valor, 'forma', p_forma),
     v_papel, v_ator,
     case when v_papel = 'funcionario' then v_meu end);

  return jsonb_build_object('ok', true, 'pagamento', jsonb_build_object(
    'id', v_pag_id, 'agendamento_id', v_ag.id,
    'valor_centavos', v_valor, 'forma', p_forma,
    'recebido_em', v_recebido_em));
end $$;

-- 3) CANCELAR (funcionário pode nos agendamentos DELE — decisão 4) --
create or replace function public.painel_cancelar_agendamento(
  p_agendamento_id uuid,
  p_motivo text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id uuid;
  v_ator   uuid;
  v_papel  text;
  v_meu    uuid;
  v_ag     public.agendamentos%rowtype;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator  := auth.uid();
  v_papel := public.usuario_painel_papel();
  v_meu   := public.usuario_profissional_id();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  if v_papel = 'funcionario' and v_ag.profissional_id <> v_meu then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  if v_ag.status = 'cancelado' then
    return jsonb_build_object('ok', false, 'erro', 'ja_cancelado');
  end if;

  p_motivo := nullif(btrim(coalesce(p_motivo, '')), '');

  update public.agendamentos
     set status = 'cancelado',
         cancelado_em = now()
   where id = v_ag.id;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem,
     ator_usuario_id, ator_profissional_id)
  values
    (v_bar_id, v_ag.id, 'cancelado',
     jsonb_build_object('motivo', p_motivo),
     v_papel, v_ator,
     case when v_papel = 'funcionario' then v_meu end);

  return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
    'id', v_ag.id, 'status', 'cancelado', 'cancelado_em', now()));
end $$;

-- 4) RESTAURAR — SÓ O DONO (uma ação delicada demais para a v1) --
create or replace function public.painel_restaurar_agendamento(
  p_agendamento_id uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id uuid;
  v_ator   uuid;
  v_ag     public.agendamentos%rowtype;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  v_ator := auth.uid();

  select * into v_ag from public.agendamentos
    where id = p_agendamento_id and barbearia_id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'agendamento_nao_encontrado');
  end if;

  if v_ag.status <> 'cancelado' then
    return jsonb_build_object('ok', false, 'erro', 'nao_cancelado');
  end if;

  begin
    update public.agendamentos
       set status = 'agendado',
           cancelado_em = null
     where id = v_ag.id;
  exception
    when exclusion_violation then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
  end;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
  values
    (v_bar_id, v_ag.id, 'restaurado',
     jsonb_build_object('por', 'dono'),
     'dono', v_ator);

  return jsonb_build_object('ok', true, 'agendamento', jsonb_build_object(
    'id', v_ag.id, 'status', 'agendado'));
end $$;

-- 5) CRIAR AGENDAMENTO (07) — funcionário agenda PARA SI (decisão 2)
--    e pode cadastrar cliente novo (decisão 3)
create or replace function public.painel_criar_agendamento(
  p_servico_id      uuid,
  p_profissional_id uuid,
  p_inicio          timestamptz,
  p_nome            text,
  p_telefone        text,
  p_observacao      text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar_id      uuid;
  v_bar         public.barbearias%rowtype;
  v_ator        uuid;
  v_papel       text;
  v_meu         uuid;
  v_serv        public.servicos%rowtype;
  v_prof        public.profissionais%rowtype;
  v_data_local  date;
  v_grade       jsonb;
  v_ok_grade    boolean := false;
  v_slot        jsonb;
  v_fim         timestamptz;
  v_limite_dias integer := 30;
  v_agora       timestamptz := now();
  v_cliente_id  uuid;
  v_ag_id       uuid;
  v_token       text;
begin
  v_bar_id := public.usuario_barbearia_id();
  if v_bar_id is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  v_ator  := auth.uid();
  v_papel := public.usuario_painel_papel();
  v_meu   := public.usuario_profissional_id();

  -- decisão 2: funcionário só agenda para si mesmo
  if v_papel = 'funcionario' and p_profissional_id <> v_meu then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select * into v_bar from public.barbearias where id = v_bar_id;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;

  p_nome       := btrim(coalesce(p_nome, ''));
  p_telefone   := regexp_replace(coalesce(p_telefone, ''), '\D', '', 'g');
  p_observacao := nullif(btrim(coalesce(p_observacao, '')), '');

  if length(p_nome) < 2 or length(p_nome) > 100 then
    return jsonb_build_object('ok', false, 'erro', 'nome_invalido');
  end if;
  if length(p_telefone) < 10 or length(p_telefone) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'telefone_invalido');
  end if;

  v_data_local := (p_inicio at time zone v_bar.fuso)::date;
  if v_data_local < (v_agora at time zone v_bar.fuso)::date
     or v_data_local > ((v_agora at time zone v_bar.fuso)::date + v_limite_dias) then
    return jsonb_build_object('ok', false, 'erro', 'data_fora_da_janela');
  end if;
  if p_inicio <= v_agora then
    return jsonb_build_object('ok', false, 'erro', 'horario_no_passado');
  end if;

  select * into v_serv from public.servicos
    where id = p_servico_id and barbearia_id = v_bar_id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'servico_invalido');
  end if;

  select * into v_prof from public.profissionais
    where id = p_profissional_id and barbearia_id = v_bar_id and ativo;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'profissional_invalido');
  end if;

  if not exists (select 1 from public.profissional_servicos ps
                  where ps.profissional_id = p_profissional_id
                    and ps.servico_id      = p_servico_id
                    and ps.ativo) then
    return jsonb_build_object('ok', false, 'erro', 'servico_nao_executado');
  end if;

  -- RN1: o horário precisa estar NA GRADE do motor
  v_grade := public.calcular_horarios_livres(v_bar.slug, v_data_local, p_servico_id, p_profissional_id);
  if coalesce(v_grade->>'ok', 'false') <> 'true' then
    return jsonb_build_object('ok', false, 'erro',
      coalesce(v_grade->>'erro', 'horario_indisponivel'));
  end if;
  for v_slot in select * from jsonb_array_elements(coalesce(v_grade->'slots', '[]'::jsonb))
  loop
    if (v_slot->>'inicio')::timestamptz = p_inicio then
      v_ok_grade := true;
      exit;
    end if;
  end loop;
  if not v_ok_grade then
    return jsonb_build_object('ok', false, 'erro',
      case coalesce(v_grade->>'motivo', '')
        when 'fechado'          then 'casa_fechada'
        when 'fora_da_escala'   then 'profissional_fora_da_escala'
        else 'horario_indisponivel'
      end);
  end if;

  begin
    v_fim := p_inicio + make_interval(mins => v_serv.duracao_minutos);
    if exists (select 1 from public.bloqueios b
                where (b.profissional_id = p_profissional_id or b.profissional_id is null)
                  and p_inicio < b.fim and v_fim > b.inicio) then
      return jsonb_build_object('ok', false, 'erro', 'horario_bloqueado');
    end if;

    -- decisão 3: cliente novo pode (grava ou encontra pelo telefone)
    insert into public.clientes (barbearia_id, nome, telefone)
    values (v_bar_id, p_nome, p_telefone)
    on conflict (barbearia_id, telefone) do nothing
    returning id into v_cliente_id;
    if v_cliente_id is null then
      select id into v_cliente_id
        from public.clientes
       where barbearia_id = v_bar_id and telefone = p_telefone;
    end if;

    insert into public.agendamentos
      (barbearia_id, cliente_id, profissional_id, servico_id,
       inicio, fim, duracao_minutos_snapshot, preco_centavos_snapshot,
       status, origem, observacao)
    values
      (v_bar_id, v_cliente_id, p_profissional_id, p_servico_id,
       p_inicio, v_fim, v_serv.duracao_minutos, v_serv.preco_centavos,
       'agendado', 'painel', left(p_observacao, 300))
    returning id into v_ag_id;

    insert into public.agendamento_historico
      (barbearia_id, agendamento_id, evento, detalhe, origem,
       ator_usuario_id, ator_profissional_id)
    values
      (v_bar_id, v_ag_id, 'criado',
       jsonb_build_object('servico', v_serv.nome,
                          'profissional', v_prof.nome,
                          'inicio', p_inicio,
                          'duracao_minutos', v_serv.duracao_minutos,
                          'via', 'painel'),
       v_papel, v_ator,
       case when v_papel = 'funcionario' then v_meu end);

    v_token := encode(gen_random_bytes(24), 'hex');
    insert into public.links_acesso (barbearia_id, agendamento_id, token_hash, expira_em)
    values (v_bar_id, v_ag_id,
            encode(digest(v_token, 'sha256'), 'hex'),
            v_fim + interval '30 days');

  exception
    when exclusion_violation then
      return jsonb_build_object('ok', false, 'erro', 'horario_ocupado');
  end;

  return jsonb_build_object(
    'ok', true,
    'agendamento', jsonb_build_object(
      'id',               v_ag_id,
      'barbearia',        v_bar.nome,
      'cliente_nome',     p_nome,
      'servico',          v_serv.nome,
      'profissional',     v_prof.nome,
      'inicio',           p_inicio,
      'data_local',       to_char(v_data_local, 'DD/MM/YYYY'),
      'hora_local',       to_char(p_inicio at time zone v_bar.fuso, 'HH24:MI'),
      'duracao_minutos',  v_serv.duracao_minutos,
      'preco_centavos',   v_serv.preco_centavos,
      'status',           'agendado',
      'token',            v_token,
      'link_path',        '/b/' || v_bar.slug || '?ag=' || v_token));
end $$;

-- ============================================================
-- C3) CAIXA (11) — SÓ O DONO
--     (mesmo corpo do 11; a guarda de papel entra no topo)
-- ============================================================

create or replace function public.painel_estornar_pagamento(
  p_pagamento_id uuid,
  p_motivo text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar uuid;
  v_ator uuid;
  v_pg   public.pagamentos%rowtype;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  v_ator := auth.uid();

  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  select * into v_pg from public.pagamentos
    where id = p_pagamento_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'pagamento_nao_encontrado');
  end if;

  if v_pg.estornado_em is not null then
    return jsonb_build_object('ok', false, 'erro', 'ja_estornado');
  end if;

  p_motivo := nullif(btrim(coalesce(p_motivo, '')), '');

  update public.pagamentos
     set estornado_em   = now(),
         estorno_motivo = left(p_motivo, 300)
   where id = v_pg.id;

  insert into public.agendamento_historico
    (barbearia_id, agendamento_id, evento, detalhe, origem, ator_usuario_id)
  values
    (v_bar, v_pg.agendamento_id, 'pagamento',
     jsonb_build_object('acao', 'estorno',
                        'valor_centavos', v_pg.valor_centavos,
                        'forma', v_pg.forma,
                        'motivo', p_motivo),
     'dono', v_ator);

  return jsonb_build_object('ok', true, 'pagamento', jsonb_build_object(
    'id', v_pg.id, 'agendamento_id', v_pg.agendamento_id,
    'valor_centavos', v_pg.valor_centavos, 'forma', v_pg.forma,
    'estornado_em', now(), 'estorno_motivo', p_motivo));
end $$;

create or replace function public.painel_registrar_despesa(
  p_descricao      text,
  p_valor_centavos integer,
  p_data           date default null,
  p_categoria      text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar  uuid;
  v_ator uuid;
  v_fuso text;
  v_data date;
  v_desc text;
  v_id   uuid;
  v_cri  timestamptz;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;
  v_ator := auth.uid();

  if not public.barbearia_operante(v_bar) then
    return jsonb_build_object('ok', false, 'erro', 'contrato_suspenso');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_data := coalesce(p_data, (now() at time zone v_fuso)::date);

  if v_data > (now() at time zone v_fuso)::date then
    return jsonb_build_object('ok', false, 'erro', 'data_invalida');
  end if;

  v_desc := btrim(coalesce(p_descricao, ''));
  if char_length(v_desc) < 2 or char_length(v_desc) > 200 then
    return jsonb_build_object('ok', false, 'erro', 'descricao_invalido');
  end if;

  if p_valor_centavos is null or p_valor_centavos <= 0 then
    return jsonb_build_object('ok', false, 'erro', 'valor_invalido');
  end if;

  insert into public.despesas
    (barbearia_id, data, descricao, valor_centavos, categoria, registrado_por)
  values
    (v_bar, v_data, v_desc, p_valor_centavos,
     nullif(left(btrim(coalesce(p_categoria, '')), 60), ''), 'dono')
  returning id, criado_em into v_id, v_cri;

  return jsonb_build_object('ok', true, 'despesa', jsonb_build_object(
    'id', v_id, 'data', v_data, 'descricao', v_desc,
    'valor_centavos', p_valor_centavos, 'criado_em', v_cri));
end $$;

create or replace function public.painel_excluir_despesa(
  p_despesa_id uuid
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public, extensions
as $$
declare
  v_bar uuid;
  v_d   public.despesas%rowtype;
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

  select * into v_d from public.despesas
    where id = p_despesa_id and barbearia_id = v_bar;
  if not found then
    return jsonb_build_object('ok', false, 'erro', 'despesa_nao_encontrado');
  end if;

  delete from public.despesas where id = v_d.id;

  return jsonb_build_object('ok', true);
end $$;

create or replace function public.painel_caixa_do_dia(
  p_data date default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, extensions
as $$
declare
  v_bar  uuid;
  v_fuso text;
  v_data date;
  v_entradas integer := 0;
  v_forms    jsonb := '[]'::jsonb;
  v_pgs      jsonb := '[]'::jsonb;
  v_est_dia  jsonb := '[]'::jsonb;
  v_desp     jsonb := '[]'::jsonb;
  v_desp_tot integer := 0;
  v_comis    jsonb := '[]'::jsonb;
  v_comis_tot integer := 0;
  v_indef    jsonb := '[]'::jsonb;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  select b.fuso into v_fuso from public.barbearias b where b.id = v_bar;
  v_data := coalesce(p_data, (now() at time zone v_fuso)::date);

  select coalesce(sum(p.valor_centavos), 0) into v_entradas
    from public.pagamentos p
   where p.barbearia_id = v_bar
     and p.estornado_em is null
     and (p.recebido_em at time zone v_fuso)::date = v_data;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.valor_centavos desc), '[]'::jsonb)
    into v_forms
    from (select p.forma,
                 count(*)::int            as qtde,
                 sum(p.valor_centavos)::int as valor_centavos
            from public.pagamentos p
           where p.barbearia_id = v_bar
             and p.estornado_em is null
             and (p.recebido_em at time zone v_fuso)::date = v_data
           group by p.forma) x;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.recebido_em), '[]'::jsonb)
    into v_pgs
    from (select p.id, p.agendamento_id, p.valor_centavos, p.forma,
                 p.recebido_em, p.estornado_em, p.estorno_motivo,
                 a.comissao_pct_snapshot,
                 round(p.valor_centavos * coalesce(a.comissao_pct_snapshot, 0)
                       / 100.0)::int as comissao_centavos,
                 c.nome  as cliente,
                 pr.nome as profissional,
                 s.nome  as servico
            from public.pagamentos p
            join public.agendamentos  a  on a.id  = p.agendamento_id
            left join public.clientes c  on c.id  = a.cliente_id
            left join public.profissionais pr on pr.id = a.profissional_id
            left join public.servicos s  on s.id  = a.servico_id
           where p.barbearia_id = v_bar
             and (p.recebido_em at time zone v_fuso)::date = v_data) x;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.estornado_em), '[]'::jsonb)
    into v_est_dia
    from (select p.id, p.agendamento_id, p.valor_centavos, p.forma,
                 p.recebido_em, p.estornado_em, p.estorno_motivo,
                 c.nome as cliente
            from public.pagamentos p
            join public.agendamentos  a on a.id = p.agendamento_id
            left join public.clientes c on c.id = a.cliente_id
           where p.barbearia_id = v_bar
             and p.estornado_em is not null
             and (p.estornado_em at time zone v_fuso)::date = v_data) x;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.criado_em), '[]'::jsonb)
    into v_desp
    from (select d.id, d.data, d.descricao, d.categoria,
                 d.valor_centavos, d.criado_em
            from public.despesas d
           where d.barbearia_id = v_bar
             and d.data = v_data) x;
  select coalesce(sum(d.valor_centavos), 0) into v_desp_tot
    from public.despesas d
   where d.barbearia_id = v_bar and d.data = v_data;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.comissao_centavos desc), '[]'::jsonb)
    into v_comis
    from (select pr.id   as profissional_id,
                 pr.nome as profissional,
                 count(*)::int as qtde,
                 sum(p.valor_centavos)::int as base_centavos,
                 sum(round(p.valor_centavos * a.comissao_pct_snapshot
                           / 100.0))::int as comissao_centavos
            from public.pagamentos p
            join public.agendamentos  a  on a.id  = p.agendamento_id
            left join public.profissionais pr on pr.id = a.profissional_id
           where p.barbearia_id = v_bar
             and p.estornado_em is null
             and a.comissao_pct_snapshot is not null
             and (p.recebido_em at time zone v_fuso)::date = v_data
           group by pr.id, pr.nome) x;

  select coalesce(sum(round(p.valor_centavos * a.comissao_pct_snapshot
                            / 100.0))::int, 0) into v_comis_tot
    from public.pagamentos p
    join public.agendamentos a on a.id = p.agendamento_id
   where p.barbearia_id = v_bar
     and p.estornado_em is null
     and a.comissao_pct_snapshot is not null
     and (p.recebido_em at time zone v_fuso)::date = v_data;

  select coalesce(jsonb_agg(to_jsonb(x) order by x.recebido_em), '[]'::jsonb)
    into v_indef
    from (select p.agendamento_id, p.valor_centavos, p.forma,
                 p.recebido_em,
                 c.nome  as cliente,
                 pr.nome as profissional
            from public.pagamentos p
            join public.agendamentos  a  on a.id  = p.agendamento_id
            left join public.clientes c  on c.id  = a.cliente_id
            left join public.profissionais pr on pr.id = a.profissional_id
           where p.barbearia_id = v_bar
             and p.estornado_em is null
             and a.comissao_pct_snapshot is null
             and (p.recebido_em at time zone v_fuso)::date = v_data) x;

  return jsonb_build_object(
    'ok',   true,
    'data', v_data,
    'entradas', jsonb_build_object('total_centavos', v_entradas,
                                   'por_forma', v_forms),
    'despesas', jsonb_build_object('total_centavos', v_desp_tot,
                                   'itens', v_desp),
    'comissoes', jsonb_build_object('total_centavos', v_comis_tot,
                                    'por_profissional', v_comis,
                                    'indefinidas', v_indef),
    'pagamentos', v_pgs,
    'estornos_no_dia', v_est_dia,
    'saldo_caixa_centavos', v_entradas - v_desp_tot);
end $$;

-- ============================================================
-- E) RLS — O BANCO TAMBÉM DECIDE (D3.2 / LGPD)
--     dono_total_* passa a exigir papel 'dono'; funcionário ganha
--     só leituras mínimas. (As funções security definer contornam
--     a RLS e aplicam as regras delas — como sempre.)
-- ============================================================

drop policy if exists dono_gerencia_barbearia on public.barbearias;
create policy dono_gerencia_barbearia on public.barbearias
  for all to authenticated
  using (id = public.usuario_barbearia_id()
         and public.usuario_painel_papel() = 'dono')
  with check (id = public.usuario_barbearia_id()
         and public.usuario_painel_papel() = 'dono');

create policy func_le_barbearia on public.barbearias
  for select to authenticated
  using (id = public.usuario_barbearia_id()
         and public.usuario_painel_papel() = 'funcionario'
         and ativo);

do $$
declare t text;
begin
  foreach t in array array[
    'profissionais','servicos','profissional_servicos','escalas','bloqueios',
    'clientes','agendamentos','pagamentos','despesas',
    'links_acesso','acessos_funcionarios'
  ] loop
    execute format('drop policy if exists dono_total_%s on public.%I', t, t);
    execute format($f$
      create policy dono_total_%s on public.%I
        for all to authenticated
        using (barbearia_id = public.usuario_barbearia_id()
               and public.usuario_painel_papel() = 'dono')
        with check (barbearia_id = public.usuario_barbearia_id()
               and public.usuario_painel_papel() = 'dono')
    $f$, t, t);
  end loop;
end $$;

-- ---- leituras mínimas do funcionário (D3.2) ------------------
-- serviços e profissionais ativos (para agendar; a vitrine já é pública)
create policy func_le_servicos on public.servicos
  for select to authenticated
  using (public.usuario_painel_papel() = 'funcionario'
         and barbearia_id = public.usuario_barbearia_id() and ativo);

create policy func_le_profissionais on public.profissionais
  for select to authenticated
  using (public.usuario_painel_papel() = 'funcionario'
         and barbearia_id = public.usuario_barbearia_id() and ativo);

-- os próprios vínculos serviço×comissão (grade do "agendar")
create policy func_le_proprios_vinculos on public.profissional_servicos
  for select to authenticated
  using (public.usuario_painel_papel() = 'funcionario'
         and profissional_id = public.usuario_profissional_id() and ativo);

-- os PRÓPRIOS agendamentos (os outros vêm só pelo RPC ocupacoes, 1-C)
create policy func_le_proprios_agendamentos on public.agendamentos
  for select to authenticated
  using (public.usuario_painel_papel() = 'funcionario'
         and profissional_id = public.usuario_profissional_id());

-- clientes: SÓ os que têm agendamento com ele (D3.2/LGPD)
create policy func_le_clientes_proprios on public.clientes
  for select to authenticated
  using (public.usuario_painel_papel() = 'funcionario'
         and exists (
           select 1 from public.agendamentos a
            where a.cliente_id = clientes.id
              and a.profissional_id = public.usuario_profissional_id()));

-- pagamentos: SÓ dos próprios agendamentos (leitura)
create policy func_le_proprios_pagamentos on public.pagamentos
  for select to authenticated
  using (public.usuario_painel_papel() = 'funcionario'
         and exists (
           select 1 from public.agendamentos a
            where a.id = pagamentos.agendamento_id
              and a.profissional_id = public.usuario_profissional_id()));

-- histórico: SÓ dos próprios agendamentos (leitura; escrita é só
-- pelas funções do servidor, que são security definer)
create policy func_le_historico_proprio on public.agendamento_historico
  for select to authenticated
  using (public.usuario_painel_papel() = 'funcionario'
         and exists (
           select 1 from public.agendamentos a
            where a.id = agendamento_historico.agendamento_id
              and a.profissional_id = public.usuario_profissional_id()));

drop policy if exists dono_le_historico on public.agendamento_historico;
create policy dono_le_historico on public.agendamento_historico
  for select to authenticated
  using (barbearia_id = public.usuario_barbearia_id()
         and public.usuario_painel_papel() = 'dono');

drop policy if exists dono_registra_historico on public.agendamento_historico;
create policy dono_registra_historico on public.agendamento_historico
  for insert to authenticated
  with check (barbearia_id = public.usuario_barbearia_id()
         and public.usuario_painel_papel() = 'dono');

-- ============================================================
-- QUEM PODE CHAMAR
-- ============================================================
revoke execute on function public.painel_definir_pin_funcionario(uuid, text) from public, anon;
revoke execute on function public.painel_remover_pin_funcionario(uuid) from public, anon;
revoke execute on function public.painel_quem_sou() from public, anon;
revoke execute on function public.painel_ocupacoes_da_casa(date) from public, anon;
revoke execute on function public.painel_resumo_profissional() from public, anon;
revoke execute on function public.painel_equipe_acessos() from public, anon;
revoke execute on function public.prof_entrar(text) from public;

grant execute on function public.painel_definir_pin_funcionario(uuid, text) to authenticated;
grant execute on function public.painel_remover_pin_funcionario(uuid) to authenticated;
grant execute on function public.painel_quem_sou() to authenticated;
grant execute on function public.painel_ocupacoes_da_casa(date) to authenticated;
grant execute on function public.painel_resumo_profissional() to authenticated;
grant execute on function public.painel_equipe_acessos() to authenticated;
grant execute on function public.prof_entrar(text) to anon, authenticated;

-- ============================================================
-- FIM — 12-funcoes-profissional-pin.sql
-- ============================================================
