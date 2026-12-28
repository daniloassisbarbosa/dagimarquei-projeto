# docs/19 — Batimento diário + monitoramento (o projeto não pausa mais)

**Data: 11/12/2026** — fase do Capítulo 10 do Planejamento (decisão do dono:
«criar monitoramento. criar agendamentos fictícios todos os dias no
estabelecimento de teste, para o projeto não ser pausado»). Custo: **R$ 0**.

---

## §1 Como funciona (2 peças independentes)

1. **Batimento diário (SQL 22):** um agendador externo gratuito faz 1
   chamada HTTP por dia para a função nova `demo_batimento_diario`. Ela cria
   o agendamento fictício do dia na casa de teste (Navalha Nobre) com origem
   «sistema» — nunca se confunde com cliente real. É idempotente: rodar duas
   vezes no mesmo dia NÃO duplica nada. A chamada já conta como atividade do
   banco, que é o que impede a pausa do plano gratuito.
2. **Monitor (UptimeRobot):** vigia o sistema de fora a cada 5 minutos. Se o
   projeto pausar mesmo assim, o aviso chega no seu e-mail/celular antes da
   próxima demonstração — nunca mais o cliente vê o sistema fora do ar.

**A rede de reserva:** um batimento de backup roda todo dia às 07:30 por
aqui mesmo (o agente chama `scripts/batimento_diario.py`). Se o cron-job.org
falhar, ele cumpre o papel. Mesmo assim, confira o UptimeRobot — ele é quem
avisa com antecedência.

---

## §2 O que fazer (3 passos, ~10 minutos)

### Passo 1 — Rodar o SQL 22 (1 minuto)

Abra `supabase/22-batimento-diario.sql` → copie TUDO → SQL Editor do Supabase
→ Run. O resultado deve terminar sem erro. Teste imediato: rode de novo
apenas a linha `select public.demo_batimento_diario();` — a 1ª vez volta
`{"ok":true,"acao":"criado"}` e a 2ª `{"ok":true,"acao":"ja_existia"}`.

### Passo 2 — Agendador externo diário (cron-job.org, 5 minutos)

1. Crie conta grátis em **cron-job.org** → Cronjob Scheduler → **Create cronjob**.
2. **Title:** `DagiMarquei batimento diário` · **URL:** (veja abaixo)
3. **Method: POST** · **Schedule:** Every day, 06:00, fuso America/Sao_Paulo.
4. **Save** e depois toque **Enable**.

A URL usa os 2 valores de `web/config.js` (`SUPABASE_URL` e
`SUPABASE_ANON_KEY`) montados assim:

```
<SUPABASE_URL>/rest/v1/rpc/demo_batimento_diario?apikey=<SUPABASE_ANON_KEY>
```

ex.: `https://xxxx.supabase.co/rest/v1/rpc/demo_batimento_diario?apikey=sb_publishable_...`

Em **Advanced → Body**, pode deixar vazio ou `{}`. É a chave PUBLICÁVEL do
config.js — é pública por design, a proteção é a RLS. Nunca use a secret.

### Passo 3 — Monitor de disponibilidade (UptimeRobot, 5 minutos)

1. Crie conta grátis em **uptimerobot.com** → **Add New Monitor**.
2. **Monitor Type: HTTP(s)** · **Friendly Name:** `DagiMarquei`
3. **URL:** `https://dagimarquei.vercel.app/painel` — e crie um segundo
   monitor «DagiMarquei Banco» com esta URL (mesma montagem do Passo 2,
   trocando a função por `servicos` — se o banco parar, este monitor cai):

```
<SUPABASE_URL>/rest/v1/servicos?apikey=<SUPABASE_ANON_KEY>
```

4. **Interval: 5 minutes** (o plano grátis permite) · em **Alert Notifications**
   cadastre seu e-mail (e o do celular, se quiser push).
5. **Create Monitor.** Em poucos minutos fica verde.

---

## §3 Como conferir que está tudo funcionando

- **Agenda da casa de teste:** todo dia aparece 1 agendamento «Cliente
  Batimento (sistema)» às 14:00 (ou 16/17h se o horário estiver ocupado),
  com observação «Batimento diário automático».
- **SQL Editor:** `select * from agendamentos where origem='sistema' order by criado_em desc limit 7;`
- **cron-job.org:** aba History do job — verde com HTTP 200 todo dia.
- **UptimeRobot:** painel verde + e-mail SE algo cair (é o alerta que salva a
  próxima demonstração).
- **E-mail da conta Supabase:** confirme que o endereço cadastrado é um que
  você lê — o aviso oficial de pausa chega UMA SEMANA ANTES por lá.

---

## §4 Problemas rápidos

- **cron-job.org devolve 404 (PGRST202):** o SQL 22 ainda não foi rodado —
  faça o Passo 1.
- **401/JWT:** a `apikey` não foi colada junto na URL (tem de estar na query
  `?apikey=...`).
- **Monitor vermelho só no «Banco» e o site verde:** o Supabase está com
  problema/pausado — restaure no painel do Supabase (Restore) e olhe o e-mail.
- **Dois agendamentos no mesmo dia:** impossível — a função é idempotente;
  se viu, é a casa de teste real (não é origem «sistema»).
- **Monitor vermelho no UptimeRobot apontando para a RAIZ do site** — a raiz
  (`dagimarquei.vercel.app/`) é **404 por desenho** (não há página inicial;
  sondas externas confirmam). Monitor HTTP com 404 = DOWN: aponte o monitor
  para `https://dagimarquei.vercel.app/painel` (200 confirmado). «Preparing…»
  no primeiro minuto de um monitor novo é normal.
- **Só os monitores do SITE não pegam pausa do banco** — as páginas são
  estáticas na Vercel e ficam no ar mesmo com o Supabase pausado. O monitor
  que detecta a pausa é o «DagiMarquei Banco» (URL `servicos` do Passo 3) —
  mantenha os dois (site + banco).
- **Não quero mais o batimento:** Disable no cron-job.org (nada quebra — o
  risco de pausa volta, então mantenha o UptimeRobot).
