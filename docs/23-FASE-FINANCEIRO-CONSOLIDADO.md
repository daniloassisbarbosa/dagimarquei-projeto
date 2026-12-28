# docs/23 — Visão Financeira Consolidada (o dinheiro da casa em 1 tela)

**Data: 12/12/2026** — autorizado pelo dono («pode criar visão financeira
consolidada») depois do pedido «precisa ter um controle financeiro para o
dono do estabelecimento». Morou DENTRO de Relatórios (sub-guia) para não
virar aba solta. Custo: **R$ 0**.

---

## §1 Como funciona (a arquitetura em 1 frase)

Dentro de **Relatórios** aparecem duas guias — **«Mês»** (o relatório de
sempre, intacto) e **«Financeiro consolidado»** — e a nova faz 1 chamada
para a função nova `painel_financeiro_consolidado` (SQL 26), que devolve
de uma vez tudo que a tela precisa, com as **mesmas fontes do caixa**
(uma verdade só):

- **Cards do mês:** Entradas · Despesas · Comissões a pagar · **Saldo**
  (entradas − despesas; saldo negativo fica vermelho).
- **Composição das entradas:** serviços da agenda × vendas do PDV
  (produtos + avulsos) × mensalidades dos planos — o atendimento pago
  dentro de uma venda **não conta duas vezes** (a venda entrega só
  produtos + avulsos; o serviço vai pelos pagamentos).
- **Gráfico «Entradas × despesas»** — barras verde × vermelho dos
  **últimos 6 meses** terminando no mês selecionado.
- **Resumo do ano** — os 12 meses do ano do mês selecionado (entradas,
  despesas, saldo) + a linha **Ano** com os totais. Meses sem movimento
  ficam zerados, sem sumir.
- **Recebido por forma** e **despesas por categoria** do mês
  (categoria vazia aparece como «(sem categoria)»).
- **Mês navegável:** as setas ‹ › e o chip «Este mês» comandam os dois
  modos — a guia consolidada acompanha o mês do Relatório.

Regras de verdade (as mesmas do caixa, nunca uma segunda contagem):
estornos **não** entram; comissão é **só sobre agenda** (% congelado no
atendimento — mensalidade não tem comissão por desenho); tudo no **fuso
da casa**, dinheiro em centavos; **só o PARCEIRO vê** — o funcionário
não tem a guia nem na tela nem no servidor (o servidor recusa).

## §2 O que fazer (2 passos, ~2 minutos)

### Passo 1 — Rodar o SQL 26 (1 minuto)

Abra `supabase/26-financeiro-consolidado.sql` → copie TUDO → SQL Editor
do Supabase → **Run** (pode rodar mais de uma vez — é idempotente).
Teste imediato no SQL Editor:

```sql
select public.painel_financeiro_consolidado();
-- ok:true + mes{...} + ultimos[6] + meses[12] + totais_ano
```

(rodou o 23 e o 25 antes? então o 26 roda limpo — ele só LÊ.)

### Passo 2 — Publicar o painel.html (1 minuto)

Copie `web/painel.html` (+ `web/sw.js`, cache **v6**) para o GitHub — o
Vercel publica sozinho. Abra o painel → **Relatórios** → as duas guias
estão lá; toque **Financeiro consolidado**.

## §3 Como testar no celular (na ordem, ~5 minutos)

1. **Abra Relatórios** — as guias «Mês» e «Financeiro consolidado»
   aparecem; o relatório do mês abre como sempre (nada mudou nele).
2. **Toque «Financeiro consolidado»** — cards Entradas/Despesas/
   Comissões/Saldo + composição das entradas.
3. **Confira com o Caixa:** as Entradas do mês batem com a soma dos
   dias do Caixa (agenda + PDV + mensalidades, estornos fora).
4. **Gráfico** — 6 colunas (Jul→Dez se estiver em dezembro); toque
   segurando numa coluna para ver os valores.
5. **Resumo do ano** — 12 meses + a linha «Ano»; meses sem movimento
   aparecem zerados.
6. **Formas e categorias** — recebido por forma e despesas por
   categoria do mês (despesa sem categoria = «(sem categoria)»).
7. **Navegue ‹ ›** — o consolidado acompanha o mês; volte com «Este mês».
8. **Guia «Mês» de novo** — o relatório normal reabre intacto.
9. **Funcionário não vê:** entre com um PIN de funcionário — Relatórios
   nem aparece (como sempre).

## §4 Problemas rápidos

- **«Consolidado ainda não ativado no servidor»** — o SQL 26 não foi
  rodado; faça o Passo 1 e toque em atualizar.
- **401/sem_permissão** — você entrou como funcionário; o consolidado
  é do parceiro (decisão do projeto).
- **Saldo negativo** — não é erro: despesas > entradas no mês; a linha
  fica vermelha de propósito.
- **Números diferentes do Caixa** — confira a DATA: o consolidado usa a
  mesma régua do caixa (dinheiro no dia que ENTROU, no fuso da casa); se
  o Caixa do dia bate, o consolidado bate (mesma fonte, SQL 26).
- **Gráfico não abre depois de publicar** — o sw.js novo (cache v6) não
  foi publicado junto; copie `web/sw.js` também e reabra o app duas vezes.
- **Não quero mais a guia** — ela só lê; desligar não existe necessidade,
  mas se quiser esconder basta não divulgar (o funcionário nunca vê).

---

## §5 O que foi validado (resumo técnico)

- **SQL 26 — suíte local 44/44** (`scripts/valida_financeiro_consolidado_local.py`,
  método §6.6: Postgres real + Supabase emulado, aplica 01→…→25 + 26):
  anon recusado (revoke), funcionário recusado (D6), default = mês
  corrente no fuso, entradas 25200 com estorno fora e venda com
  atendimento incluído SEM duplicar, comissões 1200+800 (mensalidade
  sem comissão), por forma somando o PDV, btrim de categoria, 6 últimos
  em ordem (mês vazio zerado, mês −12 de outro ano fora), 12 meses do
  ano + totais_ano = soma das linhas, mes_invalido (13/2019), isolamento
  entre casas (dono2 vê só a dele) e idempotência do re-aplicar.
- **UI — E2E 15/15** (`scripts/teste_financeiro_ui.js`, navegador real
  com a RPC nova interceptada e payload realista): guias presentes,
  modo Mês intacto (regressão), cards/composição/gráfico (12 barras com
  alturas corretas)/tabela do ano + linha Ano/saldo negativo vermelho/
  formas/categorias, navegação ‹ › nos dois modos, nenhum pageerror.
  Captura: `scripts/painel-12-financeiro-consolidado.png`.
- **Sintaxe:** JS inline do painel.html OK (node --check), sw.js v6.
