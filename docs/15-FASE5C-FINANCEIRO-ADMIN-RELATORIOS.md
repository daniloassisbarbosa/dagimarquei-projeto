# Fase 5 · etapa C — FINANCEIRO do admin + RELATÓRIOS do parceiro

## 1. O que este passo entrega

O seu pedido de 20/11 ("na página admin, podia ter uma parte para controlar o
financeiro, gerenciar as mensalidades dos parceiros… resumo por parceiro, quantos
agendamentos, quantos clientes, alguns relatórios. Inclusive seria bom ter
relatórios para os parceiros") — com as 5 decisões que você aprovou:

**No ADMIN (`/admin`) — aba nova "Financeiro":**

- Para cada casa você define a **mensalidade** (valor por mês + dia de
  vencimento, de 1 a 28) em **Definir mensalidade**.
- Botão **"Gerar cobranças do mês"**: cria a cobrança pendente de todas as
  casas ativas com mensalidade definida. Gerar de novo **não duplica**.
- Cards do mês: **Cobranças do mês · Recebido · A receber · Atrasado**.
- Em cada casa: **Marcar pago** (Pix / Transferência / Dinheiro / Cartão /
  Outro, com data e observação) e **Reabrir** (marcou por engano).
- **Atrasada** = pendente que passou do dia de vencimento — só um aviso
  vermelho na tela. **NÃO bloqueia a casa sozinha** (decisão 2) — bloquear
  continua sendo você, na aba Estabelecimentos.
- **Resumo** (o que você pediu): tocar em Resumo numa casa abre —
  agendamentos do mês e total, atendidos, cancelados, **receita recebida no
  mês e total**, **clientes cadastrados e novos no mês**, último agendamento,
  serviços e profissionais ativos, contrato e mensalidade em dia ou não.
  Só números — nenhum dado pessoal dos clientes sai daqui.
- Tudo anotado no **Log de ações** (quem fez, quando).

**No PAINEL do parceiro — botão novo "Relatórios" (gráfico de barras):**

- Período: **mês navegável** com ‹ › e "Este mês" (decisão 5).
- Cards: **Atendidos · Cancelados · Recebido no mês · Ticket médio** + taxa
  de conclusão.
- **Recebido por forma** (Pix, dinheiro, cartão…), já descontando estornos.
- **Serviços que mais venderam** no mês.
- **Por profissional**: atendidos, faturado e **comissão** (o % congelado no
  atendimento — repasse continua pago por fora).
- **Clientes**: movimentos de clientes novos × recorrentes + novos cadastros.
- **Só o PARCEIRO vê** (decisão 4): o funcionário logado não tem o botão E o
  servidor recusa a chamada dele — não é só esconder na tela.
- Base das contas: "atendido" = o dia do atendimento na agenda;
  "faturamento" = o dia que o dinheiro entrou (a mesma regra do Caixa).

## 2. Rodar agora (3 passos)

### Passo 1 — SQL 17 e SQL 18 no Supabase (2 colagens, 2 minutos)

1. Painel do Supabase → **SQL Editor** → **New query**.
2. Abra **`supabase/17-funcoes-admin-financeiro.sql`**, copie **TUDO**
   (Ctrl+A, Ctrl+C), cole e **Run**. Não edita nada.
3. Abra **`supabase/18-funcoes-painel-relatorios.sql`**, copie **TUDO**,
   cole e **Run**.
4. Idempotentes: rodar de novo não duplica nada.

### Passo 2 — Publicar as telas no GitHub (2 minutos)

1. Repositório `dagimarquei` → arquivo **`admin.html`** → Lápis (Edit) →
   apague tudo → cole o conteúdo do **`web/admin.html`** deste pacote →
   **Commit changes**.
2. Repita com o arquivo **`painel.html`** (cole o `web/painel.html` do
   pacote). A Vercel repõe os dois em ~1 minuto.

### Passo 3 — Testar (5 minutos)

**Financeiro (no admin):**

1. Entre no `/admin` (e-mail + senha — continua sem 2FA por enquanto).
2. Aba **Financeiro** → toque na casa → **Definir mensalidade**
   (ex.: `49,90` e dia `10`) → Salvar.
3. **Gerar cobranças do mês** → a casa aparece com a cobrança
   **Pendente** (ou **Atrasada**, se o dia de vencimento já passou).
4. **Marcar pago** → escolha Pix → a pílula vira **Paga** e o card
   "Recebido" sobe. **Reabrir** volta para pendente.
5. **Resumo** → confira os números da casa (agendamentos, clientes,
   receita, contrato).
6. ‹ › navegam entre meses; **Este mês** volta.

**Relatórios (no painel, com SEU login de Parceiro):**

1. Barra superior → ícone de **gráfico de barras** (Relatórios).
2. Confira os cards do mês e as listas (formas, serviços,
   profissionais/comissão, clientes novos × recorrentes).
3. ‹ › para ver meses passados.
4. Entre como **Profissional (PIN)** → o botão Relatórios **não aparece**
   (e nem a senha do Caixa/Cadastros — é do parceiro).

**Erros que você pode ver (e o que significam):**

- Painel mostra *"Relatórios ainda não ativados no servidor"* → o **SQL 18**
  não foi rodado. Rode e toque em atualizar.
- Admin Financeiro mostra *"Rodou o SQL 17?"* → o **SQL 17** não foi rodado.
- "Mensalidade não definida" → defina antes de gerar cobranças.

## 3. Como fica depois

- O financeiro é **anotação** — nada cobra automaticamente (decisão 1).
  Cobrança online (Pix automático) fica para o futuro.
- Quando o Supabase consertar o 2FA, o admin volta a pedir o código
  sozinho e o Financeiro continua funcionando igual (o guard é o mesmo).
- Próximos passos naturais (quando você quiser): aviso de mensalidade por
  WhatsApp junto com o Bloco 4, e relatório em PDF/imagem para mandar ao
  parceiro no fim do mês.

*Guia criado em 20/11/2026 · Fase 5 · etapa C · SQLs 17 + 18 · telas: admin.html (aba Financeiro) e painel.html (botão Relatórios)*
