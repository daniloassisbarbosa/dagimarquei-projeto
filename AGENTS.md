# DagiMarquei — contexto do projeto (leia antes de qualquer alteração)

Este arquivo é o contexto persistente do projeto para o OpenCode (lido automaticamente
na raiz). Tudo aqui é decisão aprovada pelo dono e registrada no **registro oficial**
(`dagimarquei-registro-oficial.md`, também na raiz). Onde este arquivo e o registro
conflitarem, prevalece o registro.

## 1. O que é

- **Produto:** DagiMarquei — SaaS **multi-tenant** de agendamento e gestão para
  barbearias pequenas no Brasil (expansão: salão, manicure, estética via campo
  «tipo de negócio», SQL 30).
- **No ar:** https://dagimarquei.vercel.app — site do cliente (`barbearia.html`),
  painel do dono (`painel.html`), admin da plataforma (`admin.html`). PWA instalável.
- **Dono:** trabalho solo, 5–8 h/semana, orçamento limitado. Prioridade: simplicidade,
  custo **R$ 0** no MVP, zero atrito para a casa.
- **Casa de teste:** «Navalha Nobre» (dados demo, SQL 02).
- **Idioma:** TODAS as respostas, docs, rótulos de tela e mensagens do sistema em
  **português do Brasil**.

## 2. Stack e arquitetura

- **Front:** HTML estático puro — sem framework, sem build. `web/painel.html`,
  `web/barbearia.html`, `web/admin.html` + `manifest.json` + `sw.js` (PWA).
- **Back:** Supabase (Postgres + RLS + Auth + Storage). Toda a lógica de negócio vive
  em **funções SQL** (`painel_*`, `admin_*`, `cliente_*`, `descobrir_*`) chamadas por
  PostgREST. As telas chamam RPCs por nome.
- **Deploy:** Vercel **via GitHub** (rotas `/b/<slug>` e `/admin` no `web/vercel.json`).
- **Repositórios GitHub:** `daniloassisbarbosa/dagimarquei` = **deploy** (raiz achatada
  com `painel.html`, `barbearia.html`, `admin.html`, `sw.js`, `middleware.js`,
  `config.js`, `config.example.js`, `vercel.json`; push em `main` publica na hora);
  `daniloassisbarbosa/dagimarquei-projeto` = **projeto completo** (privado: docs, SQLs,
  scripts, kit, registro) — `origin` do git da pasta local.
- **Keep-alive:** RPC `demo_batimento_diario` (SQL 22) disparada pelo cron-job.org
  (a cada 15 min) + monitores no UptimeRobot + backup diário 17:30 (+08:00) na sessão
  de chat do dono. **Não mexer** — roda independente do ambiente de desenvolvimento.

## 3. Regras de ouro (nunca violar)

- **RN1 — conflito zero:** a agenda nunca sobrepor horários (trava anti-conflito no
  schema, SQL 01; todo motor de agendamento passa pela mesma régua).
- **RN2 — caixa é a fonte da verdade:** dinheiro só «existe» pelo caixa; relatórios,
  fidelidade e comissões derivam dele (estorno devolve exatamente o original).
- **Custo R$ 0 no MVP:** sem WhatsApp API pago (envio automático FORA), sem gateway,
  sem cron pago, sem PostGIS (Haversine em SQL puro), tiles OpenStreetMap (sem chave).
- **Multi-tenant:** tudo filtrado por casa; `supabase/99-limpar-testes.sql` existe para
  limpar testes antes do piloto.
- **SQL roda o DONO, no SQL Editor do Supabase.** O agente prepara o arquivo
  `supabase/NN-nome.sql` + guia numerado; o dono roda e publica. Nada roda
  automaticamente no banco de produção.

## 4. Estado (snapshot 28/12/2026 — conferir o registro oficial para o atual)

- **NO AR:** SQLs 01–37 rodados (35 e 37 confirmados 29/12); telas v14 + hotfix v15 (`docs/38`) + rodada 39 (`docs/39`, v16) + link direto `/<slug>` (`docs/41`) + hotfix do cadastro de profissional (`docs/42`, sw **`dagi-v21`**); casa real «Seu Barba» no ar em `https://dagimarquei.vercel.app/seubarba` (e `/b/seubarba` continua valendo); manifest/ícones PWA enfim no repo de deploy; `middleware.js` ativo na Vercel (Open Graph no `/b/<slug>`); **auditoria 28/12 (`docs/40`)** — 2FA do admin **desligado por enquanto** (pedido do dono: login só e-mail+senha no `admin.html`, commit deploy `8a67d23`; fluxo TOTP corrigido com rotas GoTrue v2.200 `/factors` + `GET /user` e QR canvas v1–10 permanece no código para religar depois), CSP/cabeçalhos de segurança no `vercel.json` + `middleware.js` (commits `bf55d39`, `feb6e0d`, `6958188`, `8a67d23`). BLOCO 1 sinal anti no-show,
  BLOCO 2 lista de espera, mídia/vínculos, navegabilidade, BLOCO 3 (extrato/meta do
  profissional + tipo de negócio), antes/depois, fidelidade com pontos,
  aniversariantes, inativos 30/60, sinal Pix manual, QR do agendamento, CSV do caixa
  (sem nota), PDV/estoque, assinaturas, financeiro consolidado, avisos, PIN/convite,
  **Admin 2.0** (ficha editável, redefinir senha do dono, bloquear/liberar, criar casa
  sem WhatsApp + tipo de negócio), **onboarding** da casa (painel + admin),
  **M3 og:** no WhatsApp, botão **instalar app** no site e **métricas do piloto**.
- **PENDENTE (dono):**
  - Supabase → Authentication: **desligar cadastro público** (hoje
    `disable_signup=false`); plano grátis **não tem backup automático** (dump
    manual ou Pro US$ 25/mês) — ver `docs/40 §3` e `§5`;
  - testes de celular — `docs/33 §3`, `docs/34 §3`, `docs/35 §3`,
    `docs/38 §3`, `docs/39 §3`, `docs/41 §2`;
  - decisões em aberto da auditoria: desenho do PIN (bloqueio global + hash
    offline, `docs/40 A6`), rate limit das RPCs públicas (A7), `99-limpar-testes.sql`
    antes do piloto.
- **FILA ACORDADA:** testes §3 → M4 processo de venda / M5 domínio próprio
  (`docs/32 §5`) → envio WhatsApp (aguardando o número do cliente) → G1/G2
  «Perto de mim» (`docs/36`) → piloto de cuidado de pessoas (acompanhante
  hospitalar / cuidador primeiro; transporte de crianças por último, com
  conformidade própria — LGPD art. 14, antecedentes, seguro, credencial).
- **EM PAUTA (NADA construído):** marketplace/diretório «Perto de mim» (docs/36,
  fases G1–G4); verticais de cuidado de pessoas; **mais de um administrador por
  estabelecimento** (dono + esposa/sócio com acesso admin na mesma casa — pedido
  29/12, verificação e opções em `docs/43`; **direção registrada:** 1 admin
  principal + o dono atribui permissões, e quem entra **via PIN**
  (funcionário/esposa/sócio) também pode receber acesso aos dados admin conforme
  as permissões concedidas — decidir amanhã). Documento
  de custos e precificação
  entregue em 24/12 (`DagiMarquei_Custos_GPS_Escalabilidade_e_Precificacao`).
- **FORA / STANDBY:** envio automático de WhatsApp, nota fiscal, gateway de pagamento,
  avaliação pública na vitrine, APK Flutter.

## 5. Mapa de arquivos

```
dagimarquei-mvp/
├── AGENTS.md                          ← este arquivo
├── dagimarquei-registro-oficial.md    ← registro oficial (cópia snapshot 28/12)
├── README.md                          ← estrutura e ordem de construção original
├── web/                               ← PWA no ar (Vercel via GitHub)
│   ├── painel.html  barbearia.html  admin.html
│   ├── middleware.js                  ← Open Graph no /b/<slug> (Edge Middleware Vercel)
│   ├── sw.js                          ← CACHE = 'dagi-v21' (bumpar a cada publicação)
│   ├── manifest.json  ícones  vercel.json
│   ├── config.js                      ← URL + anon key do Supabase (pública por design)
│   └── config.example.js              ← modelo de referência
├── supabase/                          ← SQLs numerados NA ORDEM (rodados pelo dono)
│   ├── 01-schema.sql … 37-desligar-2fa-admin.sql
│   └── 99-limpar-testes.sql           ← opcional, antes do piloto
├── docs/                              ← guias numerados por rodada (01…43)
└── scripts/                           ← sondas de verificação ao vivo
    ├── sonda_rodadas34_35_vivo.py     ← régua atual: MD5 + RPCs + marcas (22 checagens)
    └── batimento_diario.py            ← backup do keep-alive (roda no chat, não aqui)
```

## 6. Convenções técnicas

- **Numeração:** próximo SQL = **38**; próximo guia = **44** (docs/37 = migração
  OpenCode; docs/38 = hotfix do painel; docs/39 = Admin 2.0 + onboarding + og: +
  instalar app + piloto; docs/40 = auditoria/2FA/colunas/CSP; docs/41 = link
  direto `/<slug>`). Um guia por rodada: §1 o que é · §2 passo a passo · §3 testes no celular.
- **sw.js:** conferir o número do CACHE **antes** de editar; SEMPRE bumpar quando
  publicar telas (rede primeiro, nunca serve tela velha).
- **Registro oficial:** toda rodada confirmada NO AR entra nele (linha de Status,
  append com patch Python de âncora exata — contar ocorrências e abortar se `n != 1`).
- **Verificação ao vivo antes de registrar:**
  - MD5 das telas: `curl -sL https://dagimarquei.vercel.app/<tela>` vs pacote local
    (o `-sL` é obrigatório — a Vercel responde 308).
  - Régua de RPC anônima: POST com anon key em `/rest/v1/rpc/<fn>` com `{}` →
    `401` com `"42501"` no corpo = **viva e revogada do anon (verde)**;
    `PGRST202` = função ausente (SQL não rodado). A anon key sai de
    `web/config.js`: `sed -nE 's/.*SUPABASE_ANON_KEY: *"([^"]+)".*/\1/p'`.
- **Sondas ficam em `scripts/`** do repositório, para o agente reusar no OpenCode.
- **Não quebrar regressão:** ids e cliques das telas são contrato de E2E; mudanças de
  UI não alteram ids/cliques sem autorização do dono.

## 7. Segurança de chaves (rígido)

- `web/config.js` contém **URL + anon key** — **pública por design** (a proteção real
  é RLS + grants). Nunca colocar `service_role` no front.
- **Senhas de dashboard (Supabase/Vercel/GitHub), `service_role`, chaves de WhatsApp:
  ficam SÓ com o dono.** O agente nunca pede, nunca armazena, nunca comita.
- `.gitignore` já incluído — nunca commitar `.env`, chaves ou arquivos locais.
- RLS sempre ligada; RPCs de dono/admin revogadas do anon; grant público só onde é
  leitura pública legítima (vitrine, lista de espera, sinal).

## 8. Fluxo de trabalho acordado

1. Dono pede → 2. plano curto em blocos → 3. construir + validar local (Postgres real
   quando houver SQL) → 4. entregar guia numerado + SQLs + telas (+ ZIP) → 5. dono roda
   SQL e publica (GitHub→Vercel) → 6. sonda ao vivo → 7. registrar NO AR no registro.

## 9. Não fazer

- Não implementar envio automático de WhatsApp, gateway, nota fiscal, avaliação
  pública na vitrine ou APK.
- Não construir marketplace/cuidado de pessoas sem o dono autorizar a fase.
- Não rodar SQL de produção por conta própria; não desligar RLS; não bumpar sw sem
  conferir o número; não inventar preços/datas/fatos — pesquisar e citar a fonte.
