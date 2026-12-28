# docs/22 — Módulo 3: Planos e Assinaturas (receita todo mês)

**Data: 12/12/2026** — decisões do dono (cap. 13.3 do Planejamento,
aprovadas em 11/12): **mensalidade cobrada manualmente no caixa** (sem
PSP na v1), **crédito não acumula**, **UMA assinatura ativa por cliente**,
**excedente a preço normal** e **assinatura sempre atrelada ao cadastro
do cliente** (que ganha a classificação **assinante/avulso**). Custo: **R$ 0**.

---

## §1 Como funciona (a arquitetura em 1 frase)

O parceiro cria **planos** (pacotes de serviços com quantidade por
período + mensalidade) em **Cadastros → Planos**, assina um cliente em
**Cadastros → Clientes** (a assinatura nasce DENTRO do cadastro, nunca
solta), e o sistema cuida do resto: **crédito consumido ao marcar**,
**atendimento coberto entra R$ 0,00 no caixa**, **mensalidade cobrada à
mão quando a janela vence** (o sino avisa) e **janela nova zerada a cada
renovação** — o que não foi usado não acumula.

- **Planos congelados na venda:** editar um plano depois NÃO muda as
  assinaturas já vendidas — cada uma guarda as regras com que nasceu
  (snapshot). Mudar o plano só afeta quem assinar depois.
- **Item "por semana"** concede quantidade × 4 por janela mensal
  (1 barba/semana = 4 barbas no mês). Simples e previsível.
- **Renovação:** dia fixo (1–28) escolhido ao assinar. Ao cobrar a
  mensalidade, abre-se a janela nova alinhada ao dia de renovação.
- **Cancelou o agendamento?** O crédito volta (se o atendimento não foi
  realizado). Restaurou? O crédito volta a ser consumido.
- **No caixa:** a mensalidade aparece como pagamento do dia (com o nome
  do cliente e "Mensalidade — plano"); o atendimento coberto entra
  **R$ 0,00** com a anotação "Incluído no plano …" — o fechamento do dia
  continua correto porque a receita do plano já entrou na mensalidade.

## §2 O que fazer (2 passos, ~5 minutos)

### Passo 1 — Rodar o SQL 25 (1 minuto)

Abra `supabase/25-assinaturas.sql` → copie TUDO → SQL Editor do Supabase
→ **Run** (pode rodar mais de uma vez — tudo é `create if not exists` /
`create or replace`).

Teste imediato no SQL Editor (sem login, só para ver a estrutura):

```sql
select public.painel_planos_listar();   -- erro de permissão é o ESPERADO no editor
```

> A RPC recusa o SQL Editor de propósito (só quem está logado no painel
> chama). O teste real é abrir o painel.

### Passo 2 — Publicar o painel.html (1 minuto)

Copie `web/painel.html` (+ `web/sw.js`, cache **v5**) para o GitHub — o
Vercel publica sozinho. Abra o painel: em **Cadastros** há uma 6ª aba,
**Planos** (as abas agora ficam em 2 fileiras de 3).

> **Ordem importa:** rode o SQL 25 ANTES de publicar o painel.html. Se
> publicar antes, nada quebra — a aba Planos mostra "Não carregou" e a
> aba Clientes cai automaticamente para a lista simples (sem o selo de
> assinante) até o SQL entrar.

## §3 Como usar no dia a dia (1ª vez, ~10 minutos)

1. **Criar um plano:** Cadastros → **Planos** → **+ Novo plano** → nome
   ("Corte Ilimitado do João"), mensalidade, itens (serviço + quantidade
   **por mês** ou **por semana**) → a tela mostra o preview
   *"equivale a R$ X por atendimento"* → Salvar.
   - **Duplicar plano:** abre o plano → "Duplicar plano (variação)" —
     bom para criar o quinzenal a partir do semanal.
   - **Fora de catálogo:** abre o plano → "No ar — tirar de catálogo".
     Nada é apagado; quem já assinou continua com o contrato.
2. **Assinar um cliente:** Cadastros → **Clientes** → abre o cliente →
   **★ Assinar um plano** → escolhe o plano + o **dia da renovação**
   (1–28) → Assinar. A ficha passa a mostrar **Assinatura ativa ★** com
   plano, mensalidade e janela. O cliente fica com o selo
   **★ assinante** na lista.
3. **Marcar um atendimento coberto:** Novo agendamento → telefone do
   cliente + serviço do plano → aparece **"★ Incluído no plano …"** no
   formulário → confirmar → o crédito é consumido e o recibo diz
   *"Entra R$ 0,00 no caixa"*. Recebe o dinheiro? NÃO recebe — já
   entrou na mensalidade.
4. **Cobrar a mensalidade:** no dia da renovação o **sino** avisa
   ("Assinaturas — renovações") → Cadastros → Clientes → abre o cliente →
   **Receber R$ … da mensalidade** (forma: Pix/dinheiro/cartão/outro) →
   entra no caixa do dia e a janela nova abre zerada.
   - Antes de vencer o botão recusa com explicação — nada de cobrar
     duas vezes.
5. **Cancelar assinatura:** ficha do cliente → **Cancelar assinatura**
   (2 toques). O cliente volta a **avulso**; pode re-assinar depois
   (janela nova zerada, sem retroativo).

## §4 Regras de segurança (por que é seguro)

- **Uma assinatura ativa por cliente** é garantida por ÍNDICE ÚNICO
  parcial no banco — nem por engano duplica.
- **Excedente nunca bloqueia:** acabou a cota? O cliente marca igual e
  paga o preço normal (decisão 4). A recusa só existe na COBRANÇA antes
  de vencer.
- **Anon não vê nada:** todas as RPCs novas têm revoke explícito do
  `anon`; RLS das 5 tabelas novas no padrão da casa; trava do contrato
  (casa suspensa não cria/cobra/cancela).
- **O crédito é consumido no SERVIDOR** na transação do agendamento
  (`usados < total` na própria query — corrida de dois celulares não
  estoura a cota).
- **Estorno de mensalidade** existe (RN3: definitivo) e aparece no
  caixa; ele NÃO devolve a janela — corrigir cobrando de novo quando a
  janela vencer.

## §5 Testes no celular (checklist, ~8 minutos)

1. Cadastros → **Planos** → criar um plano de teste ("Corte 2×/mês +
   Barba 1×/semana", R$ 100) → conferir o preview "por atendimento".
2. Cadastros → **Clientes** → abrir um cliente → **★ Assinar um plano**
   → conferir o selo ★ na lista e a ficha com "Assinatura ativa".
3. **Novo agendamento** com o telefone do assinante + serviço do plano →
   conferir o selo "★ Incluído no plano" ANTES de confirmar e o recibo
   "entra R$ 0,00" depois.
4. Caixa → conferir o atendimento coberto com **R$ 0,00** e a anotação
   do plano.
5. Sino → se o plano de teste tiver renovação a ≤ 7 dias, aparece em
   "Assinaturas — renovações".
6. Ficha do assinante → **Receber mensalidade** (antes de vencer deve
   recusar com explicação).
7. Cancelar um agendamento coberto → abrir de novo a ficha: a cota
   voltou (sem consumir).

## §6 Problemas rápidos

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Aba Planos mostra "Não carregou" | SQL 25 não rodado | Rodar o SQL (§2 Passo 1) |
| Selo de assinante não aparece na lista | SQL 25 pendente (fallback REST ativo) | Rodar o SQL — o selo vem com ele |
| "A mensalidade só é cobrada quando a janela vence" | normal — proteção anti-cobrança dupla | Esperar o dia da renovação (o sino avisa) |
| Atendimento não entra zero | Serviço fora do plano OU cota esgotada OU crédito devolvido | Conferir os itens do plano e a cota na ficha |
| "Este cliente já tem uma assinatura ativa" | normal — UMA por cliente | Cancelar a antiga antes de assinar outra |
| Selo apareceu e a cobrança não | funcionário sem o interruptor do caixa | Dono liga em Configuração (mesma régua do PDV) |
| PWA mostrando tela antiga | cache v4 | O sw.js v5 (publicado no Passo 2) resolve sozinho |
