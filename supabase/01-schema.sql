-- ============================================================
-- DAGIMARQUEI — 01-schema.sql
-- Fundação do banco (Fase 1) — executa no SQL Editor do Supabase
-- Conforme: Registro Oficial v1.2+ (D2.1/D2.2, D2.6, D3.1/D3.3,
-- RN1/RN2/RN3) e Modelo de Dados Rascunho 2 aprovado.
-- ============================================================

create extension if not exists btree_gist;   -- trava anti-conflito de agenda (RN1)
create extension if not exists pgcrypto;     -- hash de token e PIN

-- ============================================================
-- 1. TABELAS — CADASTROS BASE
-- ============================================================

create table if not exists public.barbearias (
  id                       uuid primary key default gen_random_uuid(),
  nome                     text not null,
  slug                     text not null unique,          -- endereço /b/<slug>
  logo_url                 text,
  cor_primaria             text default '#D4AF37',
  whatsapp                 text,
  endereco                 text,
  instagram                text,
  facebook                 text,
  horarios_funcionamento   jsonb not null default '[]'::jsonb,
  comissao_padrao_pct      numeric(5,2) check (comissao_padrao_pct is null or comissao_padrao_pct between 0 and 100),
  prazo_cancelamento_horas integer not null default 4 check (prazo_cancelamento_horas >= 0),
  mensagem_apos_prazo      text,
  fuso                     text not null default 'America/Sao_Paulo',
  ativo                    boolean not null default true,
  criado_em                timestamptz not null default now()
);

create table if not exists public.profissionais (
  id             uuid primary key default gen_random_uuid(),
  barbearia_id   uuid not null references public.barbearias(id) on delete cascade,
  nome           text not null,
  cargo          text,
  foto_url       text,
  whatsapp       text,                -- público de propósito: cliente pode chamar no WhatsApp
  ordem_exibicao integer not null default 0,
  ativo          boolean not null default true,
  criado_em      timestamptz not null default now()
);

create table if not exists public.servicos (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  nome            text not null,
  descricao       text,
  preco_centavos  integer not null check (preco_centavos >= 0),
  duracao_minutos integer not null check (duracao_minutos > 0),
  ordem_exibicao  integer not null default 0,
  ativo           boolean not null default true,
  criado_em       timestamptz not null default now()
);

create table if not exists public.profissional_servicos (
  profissional_id uuid not null references public.profissionais(id) on delete cascade,
  servico_id      uuid not null references public.servicos(id) on delete cascade,
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  comissao_pct    numeric(5,2) check (comissao_pct is null or comissao_pct between 0 and 100),
  ativo           boolean not null default true,
  primary key (profissional_id, servico_id)
);

-- ============================================================
-- 2. TABELAS — AGENDA
-- ============================================================

create table if not exists public.escalas (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  profissional_id uuid not null references public.profissionais(id) on delete cascade,
  dia_semana      integer not null check (dia_semana between 0 and 6),  -- 0=dom … 6=sáb
  hora_inicio     time not null,
  hora_fim        time not null,
  ativo           boolean not null default true,
  check (hora_fim > hora_inicio)
);

create table if not exists public.bloqueios (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id) on delete cascade,
  profissional_id uuid references public.profissionais(id) on delete cascade, -- vazio = casa inteira
  tipo            text not null default 'folga' check (tipo in ('folga','bloqueio')),
  inicio          timestamptz not null,
  fim             timestamptz not null,
  motivo          text,
  criado_por      text,
  criado_em       timestamptz not null default now(),
  check (fim > inicio)
);

create table if not exists public.clientes (
  id           uuid primary key default gen_random_uuid(),
  barbearia_id uuid not null references public.barbearias(id) on delete cascade,
  nome         text not null,
  telefone     text not null,          -- normalizado, só dígitos, com DDD
  observacao   text,
  criado_em    timestamptz not null default now(),
  unique (barbearia_id, telefone)
);

create table if not exists public.agendamentos (
  id                       uuid primary key default gen_random_uuid(),
  barbearia_id             uuid not null references public.barbearias(id),
  cliente_id               uuid not null references public.clientes(id),
  profissional_id          uuid not null references public.profissionais(id),
  servico_id               uuid not null references public.servicos(id),
  inicio                   timestamptz not null,
  fim                      timestamptz not null,
  duracao_minutos_snapshot integer not null check (duracao_minutos_snapshot > 0),
  preco_centavos_snapshot  integer check (preco_centavos_snapshot is null or preco_centavos_snapshot >= 0),
  status                   text not null default 'agendado' check (status in ('agendado','cancelado')),
  cancelado_em             timestamptz,
  atendido_em              timestamptz,             -- RN2-2: vazio = não realizado
  comissao_pct_snapshot    numeric(5,2) check (comissao_pct_snapshot is null or comissao_pct_snapshot between 0 and 100),
  origem                   text not null default 'painel' check (origem in ('link','painel')),
  agendamento_anterior_id  uuid references public.agendamentos(id),
  observacao               text,
  criado_em                timestamptz not null default now(),
  atualizado_em            timestamptz not null default now(),
  check (fim > inicio)
);

-- RN1 — TRAVA DEFINITIVA CONTRA CONFLITO:
-- impossível gravar 2 agendamentos que se cruzam para o mesmo profissional
-- (intervalos [) — 14:00–15:00 e 15:00–16:00 NÃO conflitam).
alter table public.agendamentos
  add constraint agendamentos_sem_conflito
  exclude using gist (
    profissional_id with =,
    tstzrange(inicio, fim) with &&
  ) where (status <> 'cancelado');

-- ============================================================
-- 3. TABELAS — FINANCEIRO
-- ============================================================

create table if not exists public.pagamentos (
  id              uuid primary key default gen_random_uuid(),
  barbearia_id    uuid not null references public.barbearias(id),
  agendamento_id  uuid not null references public.agendamentos(id),
  valor_centavos  integer not null check (valor_centavos > 0),
  forma           text not null check (forma in ('dinheiro','pix','cartao','outro')),
  recebido_em     timestamptz not null default now(),
  registrado_por  text,
  observacao      text,
  criado_em       timestamptz not null default now()
);

-- MVP: no máximo 1 pagamento por agendamento (a tabela já aceita vários no futuro)
create unique index if not exists um_pagamento_por_agendamento
  on public.pagamentos (agendamento_id);

create table if not exists public.despesas (
  id             uuid primary key default gen_random_uuid(),
  barbearia_id   uuid not null references public.barbearias(id) on delete cascade,
  data           date not null default current_date,
  descricao      text not null,
  valor_centavos integer not null check (valor_centavos > 0),
  categoria      text,
  registrado_por text,
  criado_em      timestamptz not null default now()
);

-- ============================================================
-- 4. TABELAS — ACESSO E RASTREABILIDADE (Bloco 3)
-- ============================================================

create table if not exists public.usuarios_painel (
  id           uuid primary key default gen_random_uuid(),
  barbearia_id uuid not null references public.barbearias(id) on delete cascade,
  user_id      uuid not null unique references auth.users(id) on delete cascade,
  papel        text not null default 'dono' check (papel in ('dono')),
  ativo        boolean not null default true,
  criado_em    timestamptz not null default now()
);

create table if not exists public.acessos_funcionarios (
  id                 uuid primary key default gen_random_uuid(),
  barbearia_id       uuid not null references public.barbearias(id) on delete cascade,
  profissional_id    uuid not null unique references public.profissionais(id) on delete cascade,
  pin_hash           text not null,        -- bcrypt (pgcrypto); PIN nunca em texto puro (D3.1)
  tentativas_erradas integer not null default 0 check (tentativas_erradas >= 0),
  bloqueado_ate      timestamptz,
  ativo              boolean not null default true,
  atualizado_em      timestamptz not null default now()
);

create table if not exists public.agendamento_historico (   -- RN3: imutável
  id                   uuid primary key default gen_random_uuid(),
  barbearia_id         uuid not null references public.barbearias(id) on delete cascade,
  agendamento_id       uuid not null references public.agendamentos(id) on delete cascade,
  evento               text not null check (evento in ('criado','alterado','remarcado','cancelado','atendido','pagamento','restaurado')),
  detalhe              jsonb not null default '{}'::jsonb,
  origem               text not null check (origem in ('dono','funcionario','cliente','sistema')),
  ator_usuario_id      uuid,
  ator_profissional_id uuid,
  criado_em            timestamptz not null default now()
);

create table if not exists public.links_acesso (            -- D1.3: link individual seguro
  id             uuid primary key default gen_random_uuid(),
  barbearia_id   uuid not null references public.barbearias(id) on delete cascade,
  agendamento_id uuid not null references public.agendamentos(id) on delete cascade,
  token_hash     text not null unique check (char_length(token_hash) = 64),  -- sha256 hex; o token real só existe no link
  expira_em      timestamptz,
  revogado_em    timestamptz,           -- dono pode revogar a qualquer momento
  criado_em      timestamptz not null default now()
);

-- ============================================================
-- 5. GATILHOS E ÍNDICES
-- ============================================================

create or replace function public.set_atualizado_em()
returns trigger language plpgsql as $$
begin
  new.atualizado_em = now();
  return new;
end $$;

drop trigger if exists trg_agendamentos_atualizado on public.agendamentos;
create trigger trg_agendamentos_atualizado before update on public.agendamentos
  for each row execute function public.set_atualizado_em();

drop trigger if exists trg_acessos_atualizado on public.acessos_funcionarios;
create trigger trg_acessos_atualizado before update on public.acessos_funcionarios
  for each row execute function public.set_atualizado_em();

create index if not exists idx_agend_conflict
  on public.agendamentos (barbearia_id, profissional_id, inicio);
create index if not exists idx_agend_agenda
  on public.agendamentos (barbearia_id, inicio);
create index if not exists idx_escalas_prof
  on public.escalas (profissional_id, dia_semana) where ativo;
create index if not exists idx_historico_agend
  on public.agendamento_historico (agendamento_id, criado_em desc);

-- ============================================================
-- 6. FUNÇÃO AUXILIAR E SEGURANÇA (RLS) — D2.2 / D2.6
-- ============================================================

-- Barbearia do dono autenticado (security definer evita recursão de RLS)
create or replace function public.usuario_barbearia_id()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select barbearia_id from public.usuarios_painel
  where user_id = auth.uid() and ativo
  limit 1;
$$;

alter table public.barbearias            enable row level security;
alter table public.profissionais         enable row level security;
alter table public.servicos              enable row level security;
alter table public.profissional_servicos enable row level security;
alter table public.escalas               enable row level security;
alter table public.bloqueios             enable row level security;
alter table public.clientes              enable row level security;
alter table public.agendamentos          enable row level security;
alter table public.pagamentos            enable row level security;
alter table public.despesas              enable row level security;
alter table public.usuarios_painel       enable row level security;
alter table public.acessos_funcionarios  enable row level security;
alter table public.agendamento_historico enable row level security;
alter table public.links_acesso          enable row level security;

-- ---- Vitrine pública (anon): só dados não sensíveis de barbearia ativa ----

create policy vitrine_barbearias on public.barbearias
  for select to anon using (ativo = true);

create policy vitrine_profissionais on public.profissionais
  for select to anon using (
    ativo = true and exists (
      select 1 from public.barbearias b
      where b.id = barbearia_id and b.ativo = true));

create policy vitrine_servicos on public.servicos
  for select to anon using (
    ativo = true and exists (
      select 1 from public.barbearias b
      where b.id = barbearia_id and b.ativo = true));

create policy vitrine_prof_servicos on public.profissional_servicos
  for select to anon using (
    ativo = true and exists (
      select 1 from public.barbearias b
      where b.id = barbearia_id and b.ativo = true));

-- ---- Dono autenticado: controle total dentro da própria barbearia (RN3/D3.2) ----

create policy dono_gerencia_barbearia on public.barbearias
  for all to authenticated
  using (id = public.usuario_barbearia_id())
  with check (id = public.usuario_barbearia_id());

do $$
declare t text;
begin
  foreach t in array array[
    'profissionais','servicos','profissional_servicos','escalas','bloqueios',
    'clientes','agendamentos','pagamentos','despesas',
    'links_acesso','acessos_funcionarios'
  ] loop
    execute format($f$
      create policy dono_total_%s on public.%I
        for all to authenticated
        using (barbearia_id = public.usuario_barbearia_id())
        with check (barbearia_id = public.usuario_barbearia_id())
    $f$, t, t);
  end loop;
end $$;

-- ---- Histórico: dono lê e insere, mas NUNCA edita ou apaga (imutável) ----

create policy dono_le_historico on public.agendamento_historico
  for select to authenticated
  using (barbearia_id = public.usuario_barbearia_id());

create policy dono_registra_historico on public.agendamento_historico
  for insert to authenticated
  with check (barbearia_id = public.usuario_barbearia_id());

-- ---- Usuários do painel: cada um vê só a própria linha ----

create policy dono_ve_proprio_vinculo on public.usuarios_painel
  for select to authenticated
  using (user_id = auth.uid());

-- NÃO existe policy de INSERT nem UPDATE em usuarios_painel.
-- O vínculo dono↔barbearia nasce SOMENTE pelo SQL Editor do dono
-- do projeto (docs/01 · Passo 4), que roda como postgres e ignora
-- RLS. Motivo: se qualquer usuário autenticado pudesse se auto-
-- vincular (with check user_id = auth.uid()), bastaria conhecer o
-- UUID de uma barbearia para virar dono dela. O servidor é a
-- autoridade (D2.6-3) — e o cadastro de vínculo não é tarefa da tela.

-- ============================================================
-- FIM — 01-schema.sql
-- Notas:
-- • Funcionários (PIN) e clientes (link) NÃO acessam o banco direto:
--   toda ação deles passa pelas Edge Functions (servidor é a autoridade,
--   D2.6-3/D3.2). As funções usam a service_role e aplicam as permissões.
-- • A anon key é pública por design; a RLS acima é o que protege os dados.
-- ============================================================
