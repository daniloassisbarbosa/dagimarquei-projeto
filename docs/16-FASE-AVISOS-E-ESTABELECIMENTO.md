# Avisos do parceiro + Configuração do estabelecimento

## 1. O que este passo entrega

Os seus dois pedidos de 20/11, aprovados nas decisões ("1 sim / 2 sim / 3 sim /
4 ok / 5 ok" e "na tela do parceiro… o logo maior, centralizado, clicável com
sub menu de configuração"):

**No PAINEL do parceiro:**

- **Sino de avisos** (ao lado do Sair): cada vez que um cliente agenda,
  cancela ou remarca pelo site, o sino marca **1, 2, 3…** — toque para ver a
  lista (quem fez, o quê, com quem, quando e o WhatsApp do cliente). O painel
  atualiza sozinho a cada 30 segundos; o histórico fica gravado, então mesmo
  chegando mais tarde você vê tudo que aconteceu. Botão **"Marcar X como
  lidas"** zera o sino. *O funcionário não tem sino (nada de nomes de clientes
  dos outros) — e o servidor recusa a chamada dele.*
- **Topo novo**: o logo ficou maior e centralizado, com o nome da casa. **Toque
  nele** (tem uma engrenagem pequena) e abre a **Configuração da barbearia**:
  - **Trocar logo** (PNG/JPG/WEBP até 2 MB) ou Remover;
  - **Nome, WhatsApp, endereço, Instagram e Facebook** — o que os clientes
    veem no seu site;
  - **Seu site** — o endereço `dagimarquei.vercel.app/b/seu-slug` com botão de
    copiar (o slug é fixo, é a identidade do link);
  - **Seu acesso** — trocar o **e-mail** de login e a **senha** (8+ letras).
- Os botões Cadastros / Caixa / Relatórios agora são três etiquetas logo
  abaixo do topo (o funcionário continua sem ver nada disso).

**No SITE do cliente (barbearia.html):**

- Na confirmação de agendamento e na tela do link do agendamento: **"Adicionar
  ao calendário"** — baixa um lembrete (.ics) que salva o horário no celular do
  cliente (com aviso 2h antes).
- **"Avisar a barbearia no WhatsApp"**: abre o WhatsApp do cliente com a
  mensagem pronta (agendou / cancelou / remarcou) para o WhatsApp da casa — a
  notificação chega no WhatsApp que você já usa, na hora. **O sistema não
  envia nada sozinho** (decisão 4: WhatsApp automático fica para o futuro,
  com a **Evolution API** que você escolheu — é serviço pago/autopostado, na
  hora que você quiser).
- *A consulta do cliente agora também entrega o horário exato (inicio/fuso) —
  é o que o calendário precisa. Nada mais mudou no SQL 13.*

## 2. Rodar agora (3 passos)

### Passo 1 — SQL 19 e SQL 20 no Supabase (2 colagens, 2 minutos)

1. Painel do Supabase → **SQL Editor** → **New query**.
2. Abra **`supabase/19-funcoes-painel-avisos.sql`**, copie **TUDO**
   (Ctrl+A, Ctrl+C), cole e **Run**.
3. Abra **`supabase/20-funcoes-estabelecimento.sql`**, copie **TUDO**, cole e
   **Run**.
4. Idempotentes: rodar de novo não duplica nada. O SQL 20 cria o **bucket
   `logos`** no Storage do projeto (com limite de 2 MB e só PNG/JPG/WEBP) e
   as regras de segurança (cada casa só mexe na pasta dela).

### Passo 2 — Publicar as telas no GitHub (2 minutos)

1. Repositório `dagimarquei` → arquivo **`painel.html`** → Lápis (Edit) →
   apague tudo → cole o conteúdo do **`web/painel.html`** deste pacote →
   **Commit changes**.
2. Repita com **`barbearia.html`** (cole o `web/barbearia.html` do pacote).
   A Vercel repõe os dois em ~1 minuto.

### Passo 3 — Testar (6 minutos)

**Sino (no painel, com SEU login de Parceiro):**

1. Sem tocar em nada, o sino fica ao lado do Sair — se tiver aviso novo,
   aparece o número em vermelho.
2. No celular ou no navegador anônimo, agende pelo site da casa
   (`dagimarquei.vercel.app/b/navalha-nobre`). Em até 30 segundos o sino
   marca 1 — toque e veja: "Novo agendamento · [nome] · serviço · profissional
   · dia e hora · WhatsApp".
3. **Marcar como lidas** → o número some.
4. Entre como **Profissional (PIN)** → o sino não aparece (e nem as etiquetas
   Cadastros/Caixa/Relatórios).

**Configuração (no painel):**

1. Toque no **logo + nome** no topo → abre a folha de configuração.
2. Troque o **nome** e salve → o topo e o título da aba atualizam na hora.
3. **Trocar logo** → escolha uma imagem quadrada pequena → "Logo atualizada!"
   e o logo aparece no topo. **Remover** volta para as iniciais.
4. Ajuste o **WhatsApp** (ex.: `(11) 91234-5678`) → salve → agende algo no site
   e toque em "Avisar por WhatsApp" → abre o WhatsApp para esse número.
5. **Seu site** → "Copiar endereço" → cole no navegador e veja o site.
6. **Salvar senha** com uma senha nova → saia → entre com a senha nova.
   (E-mail: ao salvar, no próximo login use o novo; se chegar um link de
   confirmação no e-mail novo, clique nele.)

**Cliente (no site):**

1. Agende → na tela de sucesso, "Adicionar ao calendário" → o arquivo
   `agendamento-DDMMYYYY.ics` baixa → abra para salvar no calendário.
2. Abra um link de agendamento (`?ag=…`) → botões novos: "Adicionar ao
   calendário" e "Avisar no WhatsApp" (mensagem pronta).
3. Cancelar pelo link → a tela de cancelado mostra "Avisar a barbearia no
   WhatsApp" com a mensagem de cancelamento.
4. Remarcar pelo link → de volta à tela do agendamento, "Avisar no WhatsApp"
   agora diz que você *remeou*.

**Erros que você pode ver (e o que significam):**

- Sino sempre vazio mesmo com cliente agendando → o **SQL 19** não foi rodado.
- "Logo inválida" ao salvar → a logo precisa ter sido enviada pela própria
  tela (botão Trocar logo) — ela não é colada à mão.
- Botão "Trocar logo" falha com erro de bucket → rode o **SQL 20** de novo
  (ele cria o bucket `logos`; rodar de novo é seguro).
- O logo grande demais → "Imagem grande demais — até 2 MB".

## 3. Como fica depois

- O WhatsApp continua **de toque** (o cliente envia a mensagem pronta). Quando
  você quiser o envio automático, o caminho escolhido é a **Evolution API**
  (evolutionfoundation.com.br) — aí sim: aviso na hora do agendamento para o
  cliente e para a casa, sem depender do toque. Nada disso foi construído
  ainda.
- Relatório em PDF/imagem para mandar ao parceiro no fim do mês continua na
  lista de próximos passos naturais.

*Guia criado em 20/11/2026 · Fase AVISOS + ESTABELECIMENTO · SQLs 19 + 20 · telas: painel.html (sino + topo/configuração) e barbearia.html (calendário + WhatsApp)*
