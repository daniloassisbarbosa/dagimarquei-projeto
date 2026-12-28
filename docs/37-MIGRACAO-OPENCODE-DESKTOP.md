# docs/37 — Migração para o OpenCode Desktop (kit de handoff)

**Data:** 28/12/2026 · **Pedido do dono:** «vamos migrar o projeto para o opencode
desktop — passe todas as informações e arquivos necessários, acessos para eu migrar e
inserir no opencode desktop».

---

## 1. O que é esta migração (e o que NÃO muda)

O **OpenCode Desktop** (opencode.ai/desktop) é um aplicativo de código aberto que roda
um agente de IA **dentro da pasta do projeto** — você conversa com o agente, ele lê os
arquivos, edita, roda comandos e mostra cada mudança como diff. A migração troca só o
**ambiente de desenvolvimento**: o projeto continua exatamente como está hoje.

**O que NÃO muda (nada no ar):**

| Serviço | Continua como está |
|---|---|
| Supabase | Mesmo projeto, mesmo banco, mesmas RPCs — SQLs 01–33 rodados |
| Vercel | Mesmo deploy `dagimarquei.vercel.app` (via GitHub) |
| GitHub | Mesmo repositório de publicação |
| cron-job.org | Job «DagiMarquei batimento diário» a cada 15 min (SQL 22) |
| UptimeRobot | 2 monitores + status page |
| Chat Z.ai | Backup do batimento diário (17:30) + desenvolvimento paralelo |

A única coisa nova é o **kit**: a pasta do projeto agora traz um `AGENTS.md` que o
OpenCode lê automaticamente — é ele que ensina ao agente do OpenCode tudo o que foi
acumulado aqui (regras, estado, convenções, segurança).

## 2. O que vem no kit (ZIP `dagimarquei-opencode-kit.zip`)

```
dagimarquei-mvp/
├── AGENTS.md                        ← contexto completo que o OpenCode lê sozinho (NOVO)
├── dagimarquei-registro-oficial.md  ← registro oficial, cópia snapshot 28/12 (NOVO)
├── .gitignore                       ← proteção contra commit de segredos (NOVO)
├── README.md                        ← estrutura e ordem de construção original
├── web/        ← telas v14 no ar (painel, barbearia, admin, sw dagi-v14, config.js)
├── supabase/   ← SQLs 01–33 + 99, todos rodados no Supabase
├── docs/       ← guias 01–37 (este é o 37)
└── scripts/    ← sondas de verificação ao vivo (NOVO no kit)
    ├── sonda_rodadas34_35_vivo.py   ← régua atual: MD5 + RPCs + marcas (22 checagens)
    └── batimento_diario.py          ← referência do keep-alive
```

Tudo o que o agente precisa para trabalhar **já está dentro da pasta** — inclusive a
única chave que ele usa (a anon key, pública por design, em `web/config.js`).

## 3. Passo a passo da migração (15–20 min)

1. **Baixe o ZIP** `dagimarquei-opencode-kit.zip` e descompacte numa pasta definitiva
   do seu computador (ex.: `Documentos/dagimarquei-mvp`). Use essa pasta como a única
   cópia de trabalho a partir de agora.
2. **Instale o OpenCode Desktop:** baixe no https://opencode.ai/download
   (macOS, Windows e Linux; no macOS também dá `brew install --cask opencode-desktop`).
3. **Abra a pasta como projeto:** no OpenCode, use a opção de abrir pasta/projeto e
   escolha a `dagimarquei-mvp` descompactada. O agente lê o `AGENTS.md` da raiz
   automaticamente — não precisa configurar nada para isso.
4. **Conecte um modelo:** o OpenCode vem com um conjunto de **modelos grátis, sem
   conta**. Para o melhor resultado, conecte a conta que você já tiver (ChatGPT,
   Claude, Google, GitHub Copilot…) em Settings → Connect, ou pelo terminal:
   `opencode auth login`. A escolha do modelo é sua — não há conta ou chave do
   projeto para inserir aqui.
5. **Rode o primeiro prompt** (pronto para copiar, na §7) e confira se a resposta cita
   as regras RN1/RN2 e a fila pendente — isso prova que o `AGENTS.md` foi lido.
6. **(Recomendado) git/GitHub:** o deploy já é via GitHub, então o ideal é levar o kit
   para o MESMO repositório:
   - *Se o repo já existe:* clone-o num lado (`git clone <url-do-seu-repo>`), copie o
     conteúdo do kit **por cima**, então `git add -A && git commit -m "Kit de migração
     OpenCode + AGENTS.md" && git push`.
   - *Se preferir começar repo novo:* `git init` dentro da pasta, commit, crie o repo
     no GitHub e `git remote add origin <url> && git push -u origin main`.
   - **Atenção antes do 1º push:** confira no painel da Vercel qual repositório/branch
     está ligado ao deploy de produção — push nesse repo = publicação imediata.
7. **A partir daqui, o dia a dia é:** você pede em português → o agente propõe em
   blocos curtos → constrói e valida → entrega SQL + telas + guia numerado → você roda
   o SQL no SQL Editor do Supabase e publica → sonda ao vivo → registra no
   `dagimarquei-registro-oficial.md` (que agora mora dentro da pasta).

## 4. Mapa de acessos (o que existe e onde)

| Acesso | Onde está | Quem tem | Para que |
|---|---|---|---|
| URL + **anon key** do Supabase | `web/config.js` (já preenchido) | Já no kit | Tudo que a tela e as sondas fazem (público por design, proteção por RLS) |
| **service_role** do Supabase | Dashboard do Supabase | **Só você** | Nunca vai para o repo, para doc ou para o agente |
| Login do Dashboard Supabase | supabase.com | **Só você** | Rodar SQLs (SQL Editor), Storage, Auth |
| Login do Vercel | vercel.com | **Só você** | Deploy, variáveis, domínio |
| Login do GitHub | github.com | **Só você** | Repositório que publica na Vercel |
| cron-job.org | cron-job.org (job do batimento) | **Só você** | Keep-alive a cada 15 min (SQL 22) |
| UptimeRobot | uptimerobot.com | **Só você** | Monitores do site e do /admin |
| Modelo de IA do OpenCode | Sua conta (ou modelos grátis) | **Só você** | Nenhuma chave do projeto é necessária |
| Chat Z.ai (esta sessão) | web | Você | Backup do batimento 17:30 + consultas |

**Nenhuma senha precisa ser digitada ou compartilhada na migração.** O agente do
OpenCode só usa o que está na pasta; tudo o que é segredo continua com você.

## 5. Regras de segurança com o agente (repasse ao usar)

- Nunca cole no chat do OpenCode `service_role`, senhas de dashboard ou chaves de
  WhatsApp. Se o agente pedir esse tipo de dado para «consertar», recuse: o projeto
  não funciona assim.
- SQL de produção: o agente **prepara** o arquivo `supabase/NN-nome.sql`, você **roda**
  no SQL Editor do Supabase (mesmo fluxo de sempre).
- O `.gitignore` do kit já impede commit de `.env` e arquivos locais — mantenha-o.
- RLS nunca desligar; RPCs de dono/admin sempre revogadas do anon (régua 401 42501).

## 6. Como o agente deve trabalhar (já está no AGENTS.md)

- Responder em português, blocos curtos, verificar ao vivo antes de registrar NO AR.
- Numeração: próximo SQL **34**, próximo guia **38**; sw.js sempre bumpado ao publicar.
- RN1 (conflito zero), RN2 (caixa fonte da verdade), custo R$ 0, multi-tenant.
- Não implementar o que está FORA/STANDBY (WhatsApp envio, gateway, nota fiscal,
  avaliação pública, APK) nem marketplace/cuidado sem autorização.

## 7. Primeiro prompt (copiar e colar no OpenCode)

```
Leia o AGENTS.md deste projeto antes de qualquer coisa. Este é o DagiMarquei —
SaaS de agendamento para barbearias (site no ar em dagimarquei.vercel.app,
Supabase como backend, deploy via GitHub). Regras: responder em português, blocos
curtos, RN1 conflito zero, RN2 caixa é a fonte da verdade, custo R$ 0, SQL só eu
rodo (você prepara o arquivo em supabase/, eu rodo no SQL Editor). Antes de
registrar algo NO AR, verifique ao vivo (sondas em scripts/). Comece me dizendo
em 5 linhas: qual é o estado atual do projeto e a fila acordada. Não altere
nenhum arquivo ainda.
```

## 8. Checklist de migração concluída

- ☐ ZIP descompactado na pasta definitiva
- ☐ OpenCode Desktop instalado
- ☐ Pasta aberta como projeto (AGENTS.md na raiz)
- ☐ Modelo conectado (conta própria ou grátis)
- ☐ Primeiro prompt da §7 rodou e o agente citou RN1/RN2
- ☐ Kit levado ao GitHub (mesmo repo do deploy da Vercel)
- ☐ Cópias antigas guardadas como backup (não usar mais para trabalhar)

---

*Guia docs/37 · Migração OpenCode Desktop · Nada no ar mudou — só o ambiente de
desenvolvimento.*
