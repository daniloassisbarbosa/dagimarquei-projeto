# docs/33 — BLOCO 3: PAINEL DO PROFISSIONAL RICO + TIPO DE NEGÓCIO (M1/M2)
## Rodada 17/12/2026 — extrato de comissão + meta do mês · casa que pode ser salão/manicure/estética

> Autorização do dono (16/12): «finalizado testes, pode avançar com as implementações,
> bloco 3, antes/depois, fidelidade pontos, fila» + «m1 campo tipo do negocio implementar,
> também deixar o sistema mais generico» + «m2 pode implementar».
> Esta rodada engloba também os 2 arquivos da rodada docs/31 (prévia da capa +
> plano→cliente), que já estavam no pacote — **uma publicação só cobre tudo**.

---

## §1 — O que mudou

1. **BLOCO 3 — Extrato de comissão do profissional (SQL 30).** Novo cartão **«Meu mês ·
   comissão dia a dia»** no painel do funcionário (embaixo dos 3 cards de comissão de
   hoje/7 dias/mês): total de atendimentos pagos, base recebida e **comissão do mês**,
   mais a lista **dia a dia** (data · quantidade · base · comissão). A conta é a MESMA
   do caixa: só pagamento recebido (sem estorno) × % congelado no atendimento — fonte
   única, RN2. Nova RPC `painel_prof_extrato` **só-do-próprio** (régua do SQL 12: anon
   recusado; dono não usa; funcionário só o dele).
2. **BLOCO 3 — Meta do mês.** O dono define a meta (R$) na **ficha do profissional**
   (campo novo, opcional). O profissional vê a **barra de progresso** do mês
   (comissão ÷ meta) e o aviso «Meta batida — parabéns!» quando fecha. RPC
   `painel_prof_meta_salvar` (só dono, só profissional da própria casa).
3. **M1 — Tipo de negócio (SQL 30).** Novo campo «Tipo de negócio» na Configuração do
   negócio: **Barbearia / Salão de beleza / Manicure / Studio de estética**. Salva na casa
   (`barbearias.tipo_negocio` com CHECK). O **rótulo do painel segue o tipo**
   («Painel da barbearia», «Painel do salão», «Painel da manicure», «Painel do studio de
   estética») — e o título da aba ficou «Painel · DagiMarquei».
4. **M2 — Site do cliente genérico.** No topo do site aparece um **selo do tipo** sob o
   nome (ex.: «Manicure») só quando a casa NÃO é barbearia. E todos os textos do cliente
   que diziam «barbearia» agora dizem **«casa»** (fechada, WhatsApp, reserva na fila,
   estorno de prazo, «Ver a casa e agendar outro», «Total a pagar» etc.) — funciona para
   qualquer vertical sem inventar requisitos.
5. **Rodada docs/31 embarcada:** prévia do topo do site no Estabelecimento + plano novo
   reabrindo a folha para assinar cliente.
6. **PWA:** cache do `sw.js` atualizado para **`dagi-v12`**.

### Validação
- **Postgres real** (`scripts/valida_bloco3_local.py`, cadeia 01→29 + SQL 30): **32/32** —
  colunas/CHECK, régua (anon 42501, sem casa, dono sem extrato, funcionário só o dele),
  comissão = valor × % congelado, dias agrupados/ordenados, estorno sai, mês anterior
  fecha sozinho, meta gravar/limpar/recusar negativa, tipo inválido recusado, tipo null
  mantém, manicure grava e volta, funcionário não salva estabelecimento, resumo SQL 12
  vivo somando igual, RN1 intacta.
- Estática (`scripts/valida_bloco3_statico.py`): **tudo verde** — cartão/extrato/meta no
  painel, tipo de negócio nos dois lados, selo do tipo no site, sw v12, e os 4 blocos
  `<script>` passam `node --check`.
- Rodada anterior intacta (`valida_rodada_capa_plano.py`): prévia da capa e plano→cliente
  continuam no lugar; chip «‹ Voltar à agenda» ×7.

---

## §2 — Publicar (1 SQL + 3 arquivos, ~5 minutos)

**ONDE FICAM OS ARQUIVOS — IMPORTANTE:** os arquivos SQL **não ficam no GitHub**. O
GitHub só publica a pasta `web/` (as telas). O SQL vive no **pacote ZIP** que você
recebe (pasta `supabase/`), e é rodado uma vez no **Supabase → SQL Editor**. Nesta
rodada o SQL novo é o **`30-profissional-rico-e-tipo-negocio.sql`** — está no ZIP
`dagimarquei-mvp-bloco3.zip`, pasta `dagimarquei-mvp/supabase/`.

| Passo | O quê | Onde |
|---|---|---|
| 1 | Rodar o SQL **30** (arquivo inteiro, bloco único) | Supabase → SQL Editor |
| 2 | Copiar `painel.html` | GitHub → `web/` |
| 3 | Copiar `barbearia.html` | GitHub → `web/` |
| 4 | Copiar `sw.js` (cache **v12**) | GitHub → `web/` |
| 5 | Esperar o deploy do Vercel terminar (~1 min) | Vercel |

- Se der erro no SQL Editor, **não rode de novo antes de me mandar o print** — o bloco
  é atômico: se falhou no meio, NADA foi aplicado e basta rodar o arquivo inteiro de
  novo quando eu consertar.
- Depois de publicar, o app pode abrir «igual ao de antes»: feche e reabra (o v12
  renova o cache sozinho).

---

## §3 — Testes no celular (~6 minutos)

1. **(Dono) Cadastros → Estabelecimento**: ver o campo **«Tipo de negócio»** (deve estar
   «Barbearia»). Escolher **«Manicure»** e Salvar → o topo do painel deve dizer **«Painel
   da manicure»** e a prévia do site continua lá. Voltar para «Barbearia» e salvar de
   novo (o rótulo volta).
2. **(Dono) Cadastros → Equipe** → abrir um profissional → campo **«Meta do mês (R$)»**:
   escrever `3000` e Salvar.
3. **Site do cliente** (link da casa) → topo deve estar como sempre (casa barbearia não
   mostra selo). Se trocar o tipo para Manicure, o selo «Manicure» aparece sob o nome.
4. **(Profissional)** entrar no painel com o PIN dele → embaixo dos cards de comissão
   deve aparecer o cartão **«Meu mês · comissão dia a dia»** com os atendimentos pagos do
   mês, a base, a comissão, e a **barra de progresso** «Meta do mês: R$ 3.000 — X%»
   (precisa ter ao menos 1 pagamento recebido no mês para aparecer dia a dia).
5. **(Dono) folha de um agendamento** → receber o pagamento (caixa) → o extrato do
   profissional deve ganhar o dia.
6. **(Site) fluxo de agendamento** → «Total a pagar» e as mensagens dizem «a casa».

Marque cada item. Se TODOS passarem, a rodada está OK.

---

## §4 — Problemas rápidos

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| SQL Editor devolve erro | rodou pela metade / copiou incompleto | mande o print; o bloco é atômico (nada aplicado) e roda de novo inteiro |
| Painel sem «Tipo de negócio» | SQL 30 não rodado OU cache antigo | rode o SQL 30; feche/reabra o app (v12) |
| Painel sem «Meu mês» | você está como DONO — o extrato é do profissional | entre com o PIN do funcionário |
| Barra de progresso não aparece | sem meta definida na ficha do profissional | cadastre a meta (item 2 dos testes) |
| Extrato sem dias | ainda não há pagamento recebido no mês | receba um pagamento no caixa |
| Selo do tipo não aparece no site | casa ainda é «barbearia» (é assim mesmo) | o selo só aparece para salão/manicure/estética |
| Vercel mostra erro no deploy | arquivo incompleto ao copiar | copie o arquivo de novo, inteiro |

---

## Como avisar

Quando rodar o SQL, publicar e testar, me diga **«publicado»** (ou mande o print de
qualquer problema). Eu rodo a sonda ao vivo (RPCs novas na régua + MD5 das telas +
`dagi-v12`), confirmo tudo NO AR e registro. Depois disso sigo para a próxima da fila:
**antes/depois na ficha do cliente (SQL 31)** e depois **fidelidade com pontos (SQL 32)**.
