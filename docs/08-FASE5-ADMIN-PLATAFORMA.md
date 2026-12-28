# DagiMarquei — Admin da plataforma ("modo Deus") · Etapa A

Guia do administrador (só você). Aprovação de 17/11/2026: acessos e contratos
de todas as barbearias numa tela só, com **e-mail + senha + 2FA pelo Google
Authenticator**. Nada aqui mexe nas fases 1–4 — são tabelas e funções novas.

> **CORREÇÃO 28/12/2026 (docs/40):** o 404 do 2FA **não era defeito do GoTrue** —
> o `admin.html` chamava rotas antigas (`/auth/v1/mfa/*`); o GoTrue v2.200 usa
> `/auth/v1/factors` + `GET /auth/v1/user`. O `admin.html` foi corrigido e o 2FA
> pode ser religado com `supabase/36-religar-2fa-admin.sql` (ver docs/40 §5).
> O restante deste guia (criar admin, RLS, contrato) segue válido.

---

## UPDATE 20/11 — 2FA EM STANDBY (defeito de plataforma)

O 2FA foi ligado no painel, mas as rotas do 2FA **não existem no servidor em
execução** (404 no GoTrue — ticket aberto no suporte em 18/11). Com isso o
/admin ficou **travado na tela de login**. Decisão do dono: tirar o 2FA
**por enquanto**:

1. **Rode `supabase/16-admin-mfa-interruptor.sql`** (SQL Editor → colar → Run,
   idempotente) — ele cria o interruptor `mfa_exigido = 'false'` no servidor.
2. **Publique o `web/admin.html` deste pacote** (GitHub → admin.html → Edit →
   colar → Commit). A tela entra **só com e-mail + senha** e mostra um banner
   amarelo explicando. A nota "2FA desligado" vermelha antiga sumiu.
3. **Quando o suporte do Supabase consertar**: o admin volta a pedir o código
   do Google Authenticator SOZINHO (a tela detecta). Para religar no servidor,
   rode 1 linha:

```sql
update public.admin_flags set valor = 'true' where chave = 'mfa_exigido';
```

> **Por que não um código por e-mail?** No Supabase, o código por e-mail não
> conta como segundo fator no servidor (o guard continuaria recusando), o
> e-mail do plano grátis é limitado e pode cair em spam. Quando o TOTP voltar,
> ele é melhor para o seu caso (sem depender de e-mail, sem custo).

---

## IMPORTANTE — a ordem certa (evita derrubar o site)

1. **Primeiro o SQL** (passos 1 e 2 abaixo) — o Supabase ganha os campos
   novos e as funções do admin.
2. **Depois as telas** (passo 3) — o `admin.html` NOVO e as versões novas do
   `painel.html` e `barbearia.html`.
   - As telas novas funcionam mesmo ANTES do SQL (se os campos de contrato
     não existirem, elas seguem sem eles) — a ordem 1→2 é por segurança,
     não é obrigatória. Publicar as telas primeiro NÃO derruba nada.

## Passo 1 — Rodar o 09 (2 min, computador)

1. Supabase → **SQL Editor → New query**.
2. Abra o arquivo **`supabase/09-admin-plataforma.sql`**, copie TODO, cole
   e **Run**. Deve responder `Success. No rows returned`.
3. Rodou uma vez? Pode rodar de novo sem problema (idempotente).

## Passo 2 — Criar o SEU acesso de admin (3 min)

1. Abra **`supabase/10-criar-acesso-admin.sql`**.
2. **Edite as 2 linhas marcadas no início**: o e-mail que você quer usar no
   admin e uma senha forte (mín. 8 caracteres). Salve a cópia local.
3. Copie TODO o arquivo já editado → SQL Editor → **New query** → cole → **Run**.
4. **Checkpoint**: deve responder **"OK: admin pronto (seu-email)"** — a conferência
   mostra o e-mail que ficou como admin. Se aparecer
   "PARE: edite o e-mail...", é porque o script rodou sem a edição —
   edite e rode de novo.
   > **Nota (17/11/2026)**: a 1ª versão deste script mostrava, no fim,
   > "FALHOU: conta do e-mail nao encontrada" **mesmo quando tinha dado
   > certo** — a conferência antiga procurava pelo e-mail de exemplo.
   > A conta era criada normalmente. Use a versão atual do arquivo (v2):
   > rode de novo e confirme o "OK".
5. Guarde esse e-mail e senha. **O 2FA você cadastra no primeiro acesso**
   (passo 4 abaixo) — não precisa fazer nada no Supabase agora.

## Passo 3 — Publicar as telas (3 min, GitHub)

No GitHub, repositório `dagimarquei` → **Add file → Upload files** → envie os
3 arquivos da pasta `web/` do pacote: **`admin.html`** (novo), **`painel.html`**
e **`barbearia.html`** (atualizados) → **Commit changes**.

**Checkpoint**: o repositório agora tem **6 arquivos** na raiz (os 5 de antes
+ `admin.html`). Espere o deploy verde na Vercel (~1 min).

## Passo 4 — Primeiro acesso + 2FA (5 min, celular)

0. **Antes do primeiro acesso — ligue o 2FA no Supabase (1 min, computador):**
   se o TOTP estiver DESLIGADO no projeto, a tela do /admin mostra
   "Sem conexão com o servidor de autenticação" logo depois da senha —
   **enganoso, não é internet**. Supabase → menu esquerdo de Authentication:
   **Multi-Factor** (fica entre "Rate Limits" e "URL Configuration") →
   cartão **"App Authenticator (TOTP)"** → ligue o interruptor
   (**Enable TOTP**) → **Save changes**. Se a página tiver uma opção de
   **Verification**, deixe **Enabled**.
1. Abra **`SEU-ENDEREÇO/admin`** (ex.: `dagimarquei.vercel.app/admin`).
2. Entre com o e-mail e a senha do passo 2.
3. **Primeira vez**, a tela mostra o **QR code** para o Google Authenticator:
   - Não tem o app? Baixe **"Google Authenticator"** na loja de aplicativos.
   - No app: **+ → Escanear código QR** → aponte para o quadradinho da tela.
   - Sem câmera a favor? No app: **+ → Digitar uma chave de configuração** →
     cole a **chave** que aparece embaixo do QR → conta: seu e-mail →
     tipo: **Baseado no tempo**.
4. Digite o **código de 6 dígitos** que apareceu no app → **Confirmar código**.
5. **Checkpoint**: entrou na lista de estabelecimentos.
6. Nos próximos acessos: e-mail → senha → código do Authenticator. Os códigos
   mudam a cada 30 segundos — o vigor agora vale.
7. Página aberta em outro aparelho? Funciona igual: cada login pede um código
   novo do app.

## A tela (etapa A)

- **Estabelecimentos**: cada card mostra nome, endereço do app (`/b/slug` —
  toque para abrir a vitrine), e-mail do dono, situação (Operante / Bloqueado /
  Expirado / até quando vale o contrato) e o **uso: agendamentos, profissionais
  e serviços dos últimos 30 dias** — é o termômetro de "estão usando?".
- **Bloquear / Liberar**: 1 toque. Bloqueou? O painel do parceiro para de
  executar ações e o app do cliente deixa de agendar ("Agenda fechada no
  momento", com o WhatsApp da barbearia à vista). Os dados ficam intactos e
  voltam sozinhos ao liberar.
- **Contrato / validade**: renovar +30/+60/+90/+180/+365 dias (conta a partir
  de hoje, ou da validade futura, o que for maior), definir uma data exata, ou
  "sem prazo". **Na data limite, o bloqueio acontece sozinho** — o servidor
  confere a validade a cada uso; você não precisa lembrar de nada.
- **+ Novo estabelecimento**: nome, endereço do app (slug — preenchido
  sozinho), WhatsApp, cor, horário de funcionamento (seg–sex / sábado /
  domingo), e-mail e senha do dono (**botão GERAR cria uma senha forte**) e o
  prazo do contrato. Ao salvar, a tela mostra as credenciais prontas para
  **copiar e mandar por WhatsApp** ao parceiro. Ele já entra no painel dele.
- **Log de ações**: tudo que o admin fizer fica registrado (o quê, quando) —
  inclusive criações, bloqueios e renovações. A senha do parceiro NUNCA vai
  para o log.

## Plano B — perdi o celular do 2FA

1. Entre no Supabase → **SQL Editor → New query** → rode (com o SEU e-mail):
   ```sql
   delete from auth.mfa_factors
    where user_id = (select id from auth.users where email = 'SEU-EMAIL-ADMIN');
   ```
2. Espere 1 minuto e entre de novo no `/admin` — ele pede para **cadastrar o
   2FA de novo** (novo QR). Se por algum motivo a conta de admin sumir
   (apagada), rode o `10-criar-acesso-admin.sql` outra vez — ele recria tudo.

## Problemas rápidos

| O que apareceu | O que fazer |
|---|---|
| "O SQL 09 ainda não foi rodado no Supabase" | Rodou o passo 1? Confira se foi o arquivo 09 (não o 10) e se terminou com `Success` |
| "FALHOU: conta do e-mail nao encontrada" ao rodar o 10 | Se foi na versão antiga do arquivo, era um aviso falso (a conta foi criada mesmo assim). Abra o arquivo **10 atualizado (v2)**, edite as 2 linhas e rode de novo — deve vir **"OK: admin pronto (seu-email)"** |
| "Esta conta não é de administrador da plataforma" | O e-mail não passou pelo passo 2 — rode o 10 (com as 2 linhas editadas) |
| "Sem conexão com o servidor de autenticação" logo após a senha | Não é internet: o **2FA TOTP está desligado no projeto**. Ligue: Authentication → **Multi-Factor** (menu esquerdo) → "App Authenticator (TOTP)" → Enable TOTP → Save changes, e abra o /admin de novo (a tela nova já mostra essa instrução) |
| Tela pede o 2FA mesmo com o UPDATE acima aplicado | Falta rodar o **SQL 16** (interruptor) ou publicar o **admin.html novo** — veja "UPDATE 20/11" no topo |
| Entrou e o servidor recusa com "mfa_necessaria" | O SQL 16 não rodou: rode `supabase/16-admin-mfa-interruptor.sql` e tente de novo |
| Erro ao salvar o 2FA (QR não aparece / código recusado) | Confira se o TOTP ficou **ligado** (item 0 do passo 4); reabra o /admin e refaça |
| Código recusado toda vez | Confira se o celular está com hora certa (automática) e se está usando o código **atual** do app |
| "Endereço inválido" ao criar estabelecimento | O slug aceita minúsculas, números e traço (ex.: `barbearia-do-ze`) |
| Parceiro diz que o app dele parou | Ele pode estar **bloqueado ou com contrato vencido** — veja o card na lista e libere/renove |

## O que vem depois (já aprovado, ainda não construído)

- **Etapa B** — "ver como parceiro" (abrir a visão do painel de cada barbearia,
  com barra de aviso e tudo auditado).
- **Etapa C** — financeiro da plataforma (quanto cada parceiro paga ao
  DagiMarquei, recebimentos, quem atrasou).
- **Fase 3 · parte 3 (caixa)** e **Fase 4 (acesso do profissional)** — na ordem
  aprovada: caixa → profissional → etapas B/C do admin.

---

*Guia criado em 17/11/2026 · Fase 5 · etapa A · SQL 09 + 10 · telas: admin.html (nova), painel.html e barbearia.html (atualizadas)*
