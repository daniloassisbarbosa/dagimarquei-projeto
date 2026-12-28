# DagiMarquei — Como configurar o Supabase (Fase 1: fundação do banco)

Guia passo a passo, em linguagem simples. Tempo estimado: **15 minutos**.
Ao final, você terá um banco real, com dados de demonstração da Navalha Nobre, pronto para as próximas fases.

> **Antes de começar:** decidiu-se no Bloco 3 (D3.3-A) que a criação de barbearias e acessos é feita
> manualmente por você durante o piloto — exatamente o que este guia ensina. Nada de telas de cadastro no MVP.

---

## Passo 1 — Criar a conta e o projeto (gratuito)

1. Acesse **https://supabase.com** e crie uma conta (pode usar GitHub ou Google).
2. Clique em **New project**.
3. Preencha:
   - **Name:** `dagimarquei`
   - **Database Password:** gere uma senha forte e **guarde num lugar seguro** (não precisará dela no dia a dia).
   - **Region:** escolha **South America (São Paulo)** — menor latência para o público do produto.
   - **Plan:** Free (R$ 0).
4. Aguarde 2–3 minutos enquanto o projeto é provisionado.

## Passo 2 — Rodar o schema (a fundação do banco)

1. No menu lateral, clique em **SQL Editor** e depois em **New query**.
2. Abra o arquivo **`supabase/01-schema.sql`** (deste pacote), copie TODO o conteúdo e cole no editor.
3. Clique em **Run** (ou Ctrl+Enter). Deve responder `Success. No rows returned`.
   - Se aparecer algum erro, pare e me envie o texto do erro antes de continuar.

## Passo 3 — Rodar os dados de demonstração

1. Ainda no **SQL Editor**, crie uma **New query**.
2. Abra o arquivo **`supabase/02-seed-demo.sql`**, copie TODO o conteúdo, cole e **Run**.
   - Isso cria a barbearia **Navalha Nobre** com serviços, profissionais (Rafael, Lucas, Camila),
     escalas, clientes, agendamentos de exemplo e PINs de demonstração.

## Passo 4 — Criar o acesso do dono (e-mail + senha)

1. No menu lateral: **Authentication → Users → Add user → Create new user**.
2. Preencha o e-mail e a senha do dono (ex.: `dono@navalhanobre.com` — use um e-mail real de teste, a senha que quiser).
   - Marque **Auto Confirm User**.
3. Copie o **User UID** que aparecer na lista (um código tipo `a1b2c3d4-...`).
4. No **SQL Editor**, rode (trocando o UID pelo copiado):

```sql
insert into public.usuarios_painel (barbearia_id, user_id, papel)
values ('11111111-1111-1111-1111-111111111111', 'COLE-AQUI-O-USER-UID', 'dono');
```

Pronto: esse e-mail+senha é o login do dono no painel (Fase 3).

## Passo 5 — Pegar as chaves do projeto

1. No menu lateral, role até o final e clique na engrenagem **Project Settings → API Keys**.
   - No celular a barra lateral fica recolhida: toque no ☰ do canto superior esquerdo.
   - Atalho: o botão **Connect** no topo do painel também mostra URL e chave juntas.
2. Copie os dois valores:
   - **Project URL** (algo como `https://abcd1234.supabase.co`)
   - **Publishable key** (começa com `sb_publishable_...`) — é a versão nova da antiga "anon key" (`eyJ...`); mesmo papel, mesma segurança

**O que pode e o que NUNCA pode ser compartilhado:**

| Chave | Pode me enviar? | Explicação |
|---|---|---|
| Project URL | ✅ Sim | Endereço público do projeto |
| anon / publishable key | ✅ Sim | É pública por design — quem protege os dados é a RLS no banco |
| service_role key | 🚫 **NUNCA** | Ela desliga todas as proteções do banco |
| Database Password | 🚫 **NUNCA** | Acesso total ao projeto |

## Passo 6 — Preencher o config.js

1. Na pasta **`web/`**, copie **`config.example.js`** para **`config.js`**.
2. Cole a URL e a anon key dentro dele.

## Passo 7 (opcional agora) — Pastas de arquivos (logo)

Quando quisermos usar logo personalizada por barbearia: menu **Storage → New bucket**,
nome `logos`, marcar **Public bucket**. Pode deixar para a Fase 2/3.

---

## Como testar que deu certo (checklist)

No **SQL Editor**, rode as consultas abaixo e compare os resultados:

```sql
select count(*) as barbearias from public.barbearias;      -- 1
select count(*) as servicos   from public.servicos;        -- 5
select count(*) as profs      from public.profissionais;   -- 3 (Rafael, Lucas, Camila)
select count(*) as agends     from public.agendamentos;    -- 4 (2 hoje, 1 hoje pago, 1 amanhã)
select count(*) as pins       from public.acessos_funcionarios; -- 3
```

E o teste mais importante — a trava anti-conflito (RN1). Rode o insert abaixo **duas vezes seguidas,
sem mudar nada**: a primeira deve funcionar (`INSERT 0 1`) e a segunda deve dar **erro**
`agendamentos_sem_conflito` — o sistema se recusa a marcar dois atendimentos no mesmo horário do Rafael. ✅

```sql
insert into public.agendamentos
  (barbearia_id, cliente_id, profissional_id, servico_id, inicio, fim,
   duracao_minutos_snapshot, preco_centavos_snapshot, origem)
values ('11111111-1111-1111-1111-111111111111',
        '41111111-1111-1111-1111-111111111111',
        '21111111-1111-1111-1111-111111111111',   -- Rafael
        '31111111-1111-1111-1111-111111111111',   -- Corte 30min
        now() + interval '2 hours', now() + interval '2 hours 30 minutes',
        30, 4000, 'painel');
```

## Dados de demonstração (para referência)

- **Login do dono:** o e-mail que você criou no Passo 4.
- **PINs de teste:** Rafael `1234` · Lucas `2345` · Camila `3456` (trocar no uso real).
- **Token de link de teste:** `demo-link-navalha-01` (para a Fase 2 testar a consulta do cliente).
- **Agendamentos:** 2 hoje de manhã (1 já atendido e pago — exemplo da RN2), 1 hoje ao meio-dia, 1 amanhã.

## E depois?

Me avise quando os Passos 1–5 estiverem feitos e me envie **Project URL + publishable key**.
Com isso, a Fase 2 (vitrine e agendamento do cliente lendo dados reais) pode ser construída e testada de verdade.
