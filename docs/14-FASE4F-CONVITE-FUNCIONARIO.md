# Fase 4F — CONVITE: o funcionário cria o próprio PIN

## 1. O que este passo entrega

O seu pedido de 20/11 ("parceiro geraria um link de acesso ao funcionário,
no primeiro acesso ele cria um pin que fica gravado, caso esquecer a
senha o parceiro consegue redefinir"):

- No painel → **Cadastros → Equipe** → toque na pessoa → na parte do
  **PIN de acesso** agora existe o botão **"Gerar convite (a pessoa cria
  o próprio PIN)"**.
- O painel mostra o **link do convite** com dois botões: **Copiar link**
  e **Abrir WhatsApp** (se a pessoa tiver WhatsApp cadastrado, já abre a
  conversa com o texto pronto — é só enviar).
- A pessoa abre o link **no celular dela** → vê *"Olá, Fulano — crie seu
  PIN para entrar no painel da…"* → digita um PIN de 6 números **duas
  vezes** → grava → aparece *"Pronto! … entre pela aba Profissional"*.
- O convite **vale 24 horas** e **só pode ser usado 1 vez**. Gerar um
  convite novo anula o anterior (o último link é o válido).
- **Esqueceu o PIN?** Você gera um convite de novo → a pessoa cria outro.
  (O caminho antigo também continua: você pode definir o PIN direto no
  campo "Definir PIN" se preferir.)
- O PIN criado pelo convite é **idêntico** ao do resto do sistema:
  criptografado, único entre todas as barbearias, com trava de erros.
- A tela de convite fica no **mesmo painel** (`/painel?convite=…`) — o
  link só funciona com o convite válido; sem convite na URL, a tela nem
  aparece.

## 2. Rodar agora (2 passos)

### Passo 1 — SQL no Supabase (1 colagem, 1 minuto)

1. Painel do Supabase → **SQL Editor** → **New query**.
2. Abra **`supabase/15-funcoes-funcionario-convite.sql`**, copie **TUDO**
   (Ctrl+A, Ctrl+C), cole e **Run**. Não edita nada.
3. Idempotente: rodar de novo não duplica nada.

### Passo 2 — Publicar o painel no GitHub (1 minuto)

1. Repositório `dagimarquei` → arquivo **`painel.html`** → Lápis (Edit) →
   apague tudo → cole o conteúdo do **`web/painel.html`** deste pacote →
   **Commit changes** (a Vercel repõe em ~1 minuto).
2. Este `painel.html` também traz o **logout por inatividade** (docs/13)
   — se você ainda não tinha publicado, este passo cobre os dois.

## 3. Testar (4 minutos, no celular)

1. Entre no painel como **Parceiro** → Cadastros → Equipe → toque em um
   profissional → **Gerar convite**.
2. Toque em **Abrir WhatsApp** (ou copie o link) e envie para você mesmo
   (ou abra o link no navegador do outro aparelho).
3. Abra o link → deve aparecer o nome da pessoa e da barbearia → crie um
   PIN de 6 números (duas vezes).
4. Toque em **"Já criei — entrar agora"** → entre na aba **Profissional**
   com o PIN recém-criado → a agenda da pessoa abre.
5. **Erros esperados**: abrir o link 2ª vez → *"Este convite já foi
   usado"*; um link inventado → *"Este convite não existe"*.
6. (Opcional) Repita gerando um convite novo: o antigo vira *"venceu ou
   foi cancelado"* na prática — o novo é o válido.

## 4. Validação já feita (suíte local 38/38)

- Permissões: só o **dono** gera convite (funcionário e anônimo recusados).
- Banco guarda **só o hash** do token (D1.3) — o texto existe só no link.
- 24h e uso único; novo convite anula os pendentes anteriores.
- Convite vencido/usado/inexistente → mensagens amigáveis.
- PIN: 6 números, **único entre todas as casas** (pin_em_uso), cria o
  login oculto + vínculo, destrava a guarda de erros.
- **prof_entrar entra de verdade** com o PIN criado pelo convite
  (caminho completo testado).
- Isolamento: o dono de outra casa não gera convite para quem não é dele.
- Regressão: interruptor do 2FA do admin (docs/08) testado na mesma suíte.
- JS do painel OK (node --check).

## 5. Problemas rápidos

| Situação | Causa | O que fazer |
|---|---|---|
| Botão "Gerar convite" não aparece | `painel.html` antigo no ar | Confira o commit e espere ~1 min |
| "Este convite não existe" com link certo | SQL 15 ainda não rodou | Rode o Passo 1 |
| Convite venceu antes de a pessoa abrir | 24h passaram | Gere outro (1 toque) |
| "Este PIN já está em uso" | A pessoa escolheu um PIN que outra pessoa já usa | Escolher outro PIN |
| Pessoa criou PIN e não entra | Está na aba errada | Aba **Profissional**, PIN de 6 números |

## 6. O que fica para depois (registrado)

- O convite por **e-mail automático** (hoje é você quem manda o link —
  no WhatsApp ou onde preferir).
- Funcionário trocar o próprio PIN estando logado.
