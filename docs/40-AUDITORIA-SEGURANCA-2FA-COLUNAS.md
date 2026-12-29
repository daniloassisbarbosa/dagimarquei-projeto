# docs/40 — AUDITORIA DE SEGURANÇA E QUALIDADE (28/12/2026)

> Executada em modo leitura sobre o projeto completo (`dagimarquei-mvp` / repo
> privado `dagimarquei-projeto`), com correções aplicadas onde era seguro e
> validação local em Postgres real e navegador real. Nenhum dado real de cliente
> foi acessado; sondas ao vivo usaram só a anon key pública.
> **SQLs novos:** `35-auditoria-colunas.sql` e `36-religar-2fa-admin.sql` ·
> **código publicado:** commit `bf55d39` no repo de deploy (live em 28/12).

---

## §1 — Resumo executivo

O sistema está mais maduro do que aparenta numa leitura externa: **38 tabelas
com RLS**, **146 funções** (todas `security definer` com `search_path`),
só **15 RPCs abertas ao anon** e todas legítimas, tokens de 192 bits só em hash,
nenhum segredo no repositório. Os riscos reais estavam em três pontos diretos,
**corrigidos nesta rodada**:

1. **2FA do admin nunca funcionou por causa da NOSSA rota** — o `admin.html`
   chamava `/auth/v1/mfa/*` (rotas que não existem no GoTrue); o GoTrue v2.200
   usa `/auth/v1/factors` + `GET /auth/v1/user`. O "defeito de plataforma"
   (ticket de 18/11) era falso diagnóstico. Corrigido no `admin.html`; falta
   cadastrar o TOTP e rodar o SQL 36 para religar a exigência.
2. **REST anônimo expunha colunas internas** de `barbearias` (mensalidade,
   comissão padrão, caixa, prazos), `profissionais` (meta), `profissional_servicos`
   (comissão) e `antes_depois` inteiro (cliente_id/observação). Corrigido no
   SQL 35 (privilégios por coluna + revoke total do anon).
3. **Sem cabeçalhos de segurança** (CSP, nosniff, X-Frame-Options etc.).
   Corrigido no `vercel.json` + `middleware.js`.

Ainda **dependem de ação/decisão sua**: desligar cadastro público no Supabase
(hoje um estranho consegue criar conta), backup do banco (plano grátis não tem
backup automático) e o desenho do PIN (bloqueio global/Força bruta offline).

---

## §2 — Achados confirmados

### Corrigidos nesta rodada

| # | Sev. | Achado | Evidência | Correção |
|---|---|---|---|---|
| A1 | P0 | Admin 2FA quebrado por rotas erradas `/auth/v1/mfa/*` (404) — nunca era defeito do Supabase | `admin.html` antes: `mfaFetch('mfa/factors'...)`, `mfa/enroll`, `mfa/challenge`, `mfa/verify`; `docs/08` linha 9; GoTrue v2.200 expõe `/factors`, `/factors/{id}/challenge`, `/factors/{id}/verify`, `DELETE /factors/{id}` e lista via `GET /user` (openapi/auth-js) | `admin.html`: fluxo novo com as rotas certas, `x.j.id` do enroll, verificação com `challenge_id`, `aal2` não repete código no reload, `set` de sessão com tokens do verify; fallback com aviso genérico (sem a história de "defeito Supabase") |
| A2 | P1 | Anon lia colunas internas via REST | `GET /rest/v1/barbearias?select=*` devolvia `mensalidade_valor_centavos`, `mensalidade_dia`, `comissao_padrao_pct`, `caixa_funcionario_ligado`, `sinal_*`; `profissionais` devolvia `meta_mensal_centavos`; `profissional_servicos` devolvia `comissao_pct`; `antes_depois` tinha grant/RLS de select para anon; grants default em todas as tabelas | `supabase/35-auditoria-colunas.sql`: revoke all do anon em todas as tabelas; grant select só das colunas da vitrine (`barbearias`, `profissionais`, `servicos`, `profissional_servicos`, `galeria_fotos`); `barbearias` sem colunas de contrato/cobrança/comissão para anon **e** authenticated; `antes_depois` só pela RPC curada |
| A3 | P1 | Sem cabeçalhos de segurança / CSP | `vercel.json` só tinha cleanUrls/rewrite | `vercel.json` + `middleware.js`: CSP (self + Supabase + Google Fonts, `unsafe-inline` necessário ao HTML único), `nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy`, `Permissions-Policy`, HSTS |

### Ação/decisão pendente (não alterado sem você)

| # | Sev. | Achado | Evidência | Recomendação |
|---|---|---|---|---|
| A4 | P1 (config) | **Cadastro público ligado no Supabase** (`disable_signup:false`) — qualquer pessoa cria conta `authenticated` (não vê dados por RLS, mas consome MAU e amplia superfície) | `GET /auth/v1/settings` em 28/12 | Supabase → Authentication → Sign In / Providers → Email → desligar "Allow new users to sign up". As contas nascem pelo admin/SQL |
| A5 | P1 (operação) | **Plano grátis não tem backup automático** (ver §3); `batimento_diario.py` é keep-alive, não backup; só existe CSV do caixa | pricing/backups Supabase (2026) | Exportar `supabase db dump` semanalmente (manual) ou subir para o Pro (US$ 25/mês, backup diário 7 dias) quando houver dado real de cliente; testar restauração |
| A6 | P1 (decisão) | **PIN**: (a) trava de tentativas é **global** — 8 erros/5 min bloqueiam todos os profissionais de todas as casas por 10 min (DoS barato); (b) `pin_sha256 = sha256(pin+pepper fixo)` com PIN de 6 dígitos: se o banco vazar, dá para quebrar o PIN offline (1M hashes) apesar do bcrypt; `pin_sha256` precisa existir para login sem identificar a casa | `12-funcoes-profissional-pin.sql` (§A2, B3, A3) | Decidir: pedir **código da casa (slug)** + PIN (trava por casa e hash com sal por linha) ou PIN de 8 dígitos; opção mínima: manter e aceitar o risco documentado + aviso ao dono quando bloqueio global disparar |
| A7 | P2 | Endpoints públicos sem limite de taxa: `criar_agendamento_publico`, `cliente_lista_entrar`, `cliente_meus_agendamentos` (este último devolve próximos/histórico para quem souber telefone+slug; histórico já oculto valores) | SQLs 03/14/29 | Rate limit simples por telefone/dia nas RPCs de escrita e/ou CAPTCHA leve; monitorar abuso antes de divulgar |
| A8 | P2 (técnico) | Arquivos únicos gigantes (`painel.html` ~5.800 linhas, `barbearia.html` ~1.600, `admin.html` ~1.650 com JS inline), suíte automatizada não vive no repo (só 2 sondas), acessibilidade não auditada formalmente, sem error tracking, demo/teste na base de produção | estrutura do repo | Próximas rodadas: trazer suítes para `scripts/`; a11y básica (aria-selected nas abas, foco, labels); separar JS por arquivo só quando doer; `99-limpar-testes.sql` antes do piloto |

**Pontos fortes confirmados no código:** 38/38 tabelas com RLS ligada; 146 funções
`security definer` com `search_path`; nenhum `grant execute ... to anon` fora dos
15 esperados; `admin_*`, `painel_*` revogadas do anon; links com token de 192
bits guardado só como hash; `config.js` só com anon key; logs sem senha.

---

## §3 — O Supabase (plano grátis) ainda nos atende?

**Sim, para o piloto e os primeiros clientes** — com uma ressalva importante:
**não há backup automático no grátis.**

| Limite do Free (conferido em 28/12/2026) | Situação do DagiMarquei |
|---|---|
| Banco 500 MB (disco 2 GB) | Uso atual é mínimo (dezenas de casas + milhares de agendamentos cabem); acompanhar em Database → Usage |
| Storage 1 GB (arquivo até 50 MB) | Fotos comprimidas no aparelho (lado 1600px, ~0,2–0,5 MB) — centenas de fotos cabem; monitorar |
| Egress 5 GB + 5 GB cache | Vitrine + fotos; suficiente para o piloto; cresce com galerias/visitas |
| 50.000 MAU | Não usar (só donos/profissionais logam; clientes não criam conta) |
| 2 projetos ativos | 1 usado |
| Pausa após 1 semana sem atividade | **Mitigado**: cron-job.org 15 min + UptimeRobot + batimento diário (`ja_existia`/`criado` confirmados) |
| **Backups automáticos: NÃO** | Único ponto crítico. Fazer `supabase db dump` manual periódico (ou CSV por casa) e guardar fora do PC; subir para o Pro (US$ 25/mês ≈ R$ 135) quando o primeiro cliente pagante começar a gerar dados reais — libera também 8 GB, 250 GB egress, sem pausa e backup diário 7 dias |
| Logs 1 dia | Ok para piloto; erro do cliente só aparece se ele avisar |

Fontes: docs/pricing Supabase consultados em 28/12/2026 (limites do Free,
pausa por inatividade, backups não incluídos no Free, Pro US$ 25 com backup
diário de 7 dias).

---

## §4 — O que mudou nesta rodada

- **`web/admin.html`** — 2FA DESLIGADO por enquanto (pedido do dono, 28/12:
  `conferirAdmin()` chama `entrarSemMfa()`; login só com e-mail + senha, banner
  amarelo discreto; `ERROS.mfa_necessaria` orienta rodar o SQL 37). O fluxo TOTP
  corrigido (rotas GoTrue v2.200, `GET
  /user` para fatores, `POST /factors`, `POST /factors/{id}/challenge`, `POST
  /factors/{id}/verify`, `DELETE /factors/{id}`), `aal2` lembrado pelo JWT (não
  pede código de novo a cada reload), banner/erros sem a tese de "defeito
  Supabase". **QR do cadastro agora é gerado no próprio admin em canvas** a
  partir do `otpauth://` (`totp.uri`/`secret`, EC-M, quiet zone 4, ~200–260px,
  nítido) — o SVG do GoTrue vinha **sem `viewBox`** e era cortado pelo CSS de
  190px, por isso o Google Authenticator não lia; o fallback SVG recebe
  `viewBox` e a tela ganhou **«Copiar chave»** + instrução de digitar a chave
  manualmente. **Atenção:** o gerador próprio de QR (o mesmo do painel) tinha
  tabelas de correção/ECC e posicionamento de alinhamento erradas para as
  versões 7–10 (os TOTP longos caem na v7–v8!) e por isso gerava um QR
  **inválido**; as tabelas e a intercalação foram corrigidas para o padrão QR
  nível M (v1–v10) e o quiet zone do painel subiu para 4. **Publicado** no repo
  de deploy (commits `bf55d39`, `feb6e0d` e `6958188`; sw **`dagi-v17`**).
- **`web/vercel.json`** — cabeçalhos de segurança + CSP. **Publicado** (`bf55d39`).
- **`web/middleware.js`** — mesmos cabeçalhos também nas respostas do `/b/<slug>`
  (OG preservado) + `og:url` com slug codificado. **Publicado** (`bf55d39`).
- **`supabase/35-auditoria-colunas.sql`** — privilégios por coluna/revoke do anon
  (achado A2). **Rodar no SQL Editor.**
- **`supabase/36-religar-2fa-admin.sql`** — volta a exigir `aal2` no admin
  (`mfa_exigido = true`). **Rodar SÓ DEPOIS de entrar no /admin com o 2FA novo.**
- `docs/08` ganhou nota de correção no topo (o antigo "UPDATE 20/11" fica como
  histórico).

### Validação local
- **SQL 35/36 em Postgres real 17.5: 27/27** — anon lê só colunas públicas
  (barbearias/profissionais/serviços/vínculos/galeria), nega `mensalidade_*`,
  `comissao_padrao_pct`, `caixa_funcionario_ligado`, `sinal_*`, `meta_mensal`,
  `comissao_pct`, `antes_depois`, `clientes` e insert; authenticated mantém o que
  o painel usa e perde `mensalidade_*`; idempotência dos dois arquivos.
- **2FA em Chromium (mock do GoTrue): 18/18** — sem chamadas `/mfa/*`; QR TOTP
  desenhado em canvas quadrado (196×196 no teste, módulos pretos/fundo branco,
  quiet zone 16px nos 4 lados), fallback SVG do servidor recebe `viewBox`
  (0 0 171 171), chave/segredo exibidos; `challenge_id`+`code` corretos; entra
  no app; reload com `aal2` não pede código; fator verificado pede TOTP;
  sessão/e-mail preservados.
- **QR (gerador próprio do admin e do painel) com `jsQR`: 6/6** — 27 tamanhos
  de texto por gerador cobrindo versões 1–10 decodificam exatamente o texto
  original (o que falhava em v7–10 agora passa); TOTP realista (228px) e
  fallback (212px) decodificam o `otpauth://` exato; QR da casa do painel
  (164px) decodifica a URL exata; **ao vivo** o `mfaQrCanvas` do `/admin`
  decodifica igual ao `otpauth://` (228×228) e o `dagiQRCanvas` do `/painel`
  decodifica a URL da casa.
- **CSP/cabeçalhos em Chromium: 9/9** — `/painel`, `/admin` e `/b/navalha-nobre`
  reais renderizam sem violação de CSP.
- **Regressão da rodada 39: 33/33**; **middleware (OG + headers): 8/8**; sintaxe
  JS OK em `admin.html`, `middleware.js`, `sw.js`.
- **Ao vivo após `bf55d39`:** `/admin` MD5 = pacote, `CSP`/headers presentes em
  `/painel`, `/admin` e `/b/navalha-nobre`; OG intacto; páginas sem erros de JS.

---

## §5 — Sequência no seu Supabase

> **ATUALIZAÇÃO 28/12 (fim do dia) — 2FA DESLIGADO POR ENQUANTO:** o dono pediu
> «remova o 2fa, por enquanto, não acessa». Foi publicado o `admin.html` com
> **login só por e-mail + senha** (commit `8a67d23`, sw **`dagi-v18`**) e criado
> **`supabase/37-desligar-2fa-admin.sql`** para garantir o interruptor
> `mfa_exigido='false'` no servidor (rode-o; se você já tinha rodado o 36, ele
> destrava). O fluxo TOTP corrigido (rotas `/factors` + QR em canvas v1–10)
> continua no `admin.html`, desligado por uma linha em `conferirAdmin()`. Para
> religar no futuro: pedir ao agente para reativar `iniciarMfa()` no
> `conferirAdmin` (o código já está lá), publicar, entrar uma vez cadastrando o
> autenticador e só então rodar o SQL 36.

1. **SQL 35:** SQL Editor → colar `supabase/35-auditoria-colunas.sql` inteiro →
   Run (idempotente; não exige publicação; pode rodar já).
   **SQL 37:** colar `supabase/37-desligar-2fa-admin.sql` inteiro → Run
   (garante login só com senha; confere `OK: 2FA do admin DESLIGADO`).
2. **Conferir a vitrine:** abrir `https://dagimarquei.vercel.app/b/navalha-nobre`
   (deve continuar igual). Teste anônimo opcional: `GET .../rest/v1/barbearias?select=mensalidade_valor_centavos&limit=1`
   com a anon key deve dar **401 42501**; `select=slug,nome` continua **200**.
3. **Entrar em `https://dagimarquei.vercel.app/admin`** com e-mail e senha.
   - Sem fator cadastrado: aparece **「Proteja sua conta (2FA)」** com QR +
     chave → escanear no Google Authenticator → digitar o código de 6 dígitos →
     Confirmar. **Se o QR ainda não for lido**, toque em **«Copiar chave»** e no
     Google Authenticator use **+ → Digitar uma chave de configuração** (conta
     DagiMarquei, tipo baseado no tempo, cole a chave). (Se aparecer o banner
     amarelo dizendo que o 2FA está indisponível, confira em Supabase →
     Authentication → Multi-Factor se "App Authenticator (TOTP)" está
     **Enabled** e tente de novo.)
   - Com fator já cadastrado: pede só o código do app.
4. **Só depois de entrar com o 2FA**, rodar **`supabase/36-religar-2fa-admin.sql`**
   (1 `insert..on conflict` + conferência `OK: 2FA do admin EXIGIDO`).
5. **Testar:** recarregar o `/admin` (não deve pedir código de novo com a sessão
   ativa); sair e entrar de novo (senha + código); conferir Admin → Ficha de uma
   casa / criar estabelecimento normalmente. Os RPCs do admin agora devolvem
   `mfa_necessaria` se o token for só `aal1`.
6. **Emergência** (se perder o celular): no SQL Editor
   `update public.admin_flags set valor = 'false' where chave = 'mfa_exigido';`
   → entrar só com senha → Supabase → Authentication → Users → remover o fator
   antigo → cadastrar de novo e rodar o SQL 36.

### Ações de configuração recomendadas (fora do código)
- **Desligar cadastro público** no Supabase (A4).
- **Backup semanal** manual do banco via Supabase CLI (`supabase db dump`) ou
  subir para o Pro (A5).
- Decidir o desenho do PIN (A6) e, se aprovado, vira rodada própria com SQL.
- Antes do piloto: rodar `supabase/99-limpar-testes.sql` (remove dados de teste)
  e revisar se a casa demo «Navalha Nobre» fica ou sai da base de produção.

---

## §6 — Fila sugerida depois desta rodada

1. Testes de celular pendentes (`docs/33/34/35/38/39 §3`) + os 6 passos acima.
2. Decisão do PIN (A6) e rate limits públicos (A7) — se aprovados, SQL 37.
3. M4/M5 (processo de venda/domínio próprio) · envio WhatsApp quando o número
   chegar · G1/G2 «Perto de mim» depois.
4. Qualidade: suítes de regressão no repo, acessibilidade básica, monitoramento.

---
*Fim — docs/40 · auditoria executada e corrigida em 28/12/2026.*
