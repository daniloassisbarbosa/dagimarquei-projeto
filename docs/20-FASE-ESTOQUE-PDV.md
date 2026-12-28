# docs/20 — Módulo 1: Estoque e venda de produtos (PDV)

**Data: 11/12/2026** — módulo aprovado pelo dono (Planejamento cap. 4 + decisões
do cap. 13): «quando o cliente for fazer o pagamento e levar um produto, entra
na venda junto com o serviço e o produto sai do estoque automaticamente».

---

## §1 O que mudou (resumo rápido)

**NO SERVIDOR (SQL 23)**
- 4 tabelas novas com RLS e trilha imutável: `produtos` (catálogo + estoque),
  `produto_movimentacoes` (entrada/ajuste/perda/venda — reconstrói qualquer
  balanço), `pdv_vendas` + `pdv_venda_itens` (a venda com recibo item a item).
- `pdv_finalizar_venda` — transacional (RN1: tudo ou nada). Produto sem
  estoque = **venda inteira recusada com o nome do item** (decisão do dono:
  estoque nunca fica negativo). Baixa o estoque, grava movimentações e devolve
  os avisos «Pomada: restam 3 unidades» quando chega no mínimo.
- **Atendimento incluído na venda** cai no caminho de sempre (tabela
  `pagamentos`) — comissões, agenda e fechamento seguem uma fonte só, sem
  contagem dupla. A venda recusa atendimento que já foi pago.
- `painel_caixa_do_dia` novo: **as Entradas do caixa passam a somar o PDV**
  (produtos + serviços avulsos), com a lista de vendas do dia no recibo.
- **Interruptor «caixa ao funcionário»** (`barbearias.caixa_funcionario_ligado`)
  — **DESLIGADO por padrão**, ligado só pelo dono (na configuração da casa,
  protegido por gatilho). Ligado, o funcionário registra vendas e o servidor
  grava quem fez (dono/funcionário em cada venda e em cada movimentação);
  fechamento do dia, estorno e despesa **continuam exclusivos do dono**.
- Casa com contrato bloqueado não grava nada (mesma trava do resto).

**NO PAINEL (painel.html)**
- **Caixa → «+ Nova venda (produtos)»:** folha com serviços avulsos, produtos
  com selo «restam N», total em tela, forma de pagamento (dinheiro/pix/cartão/
  outro) e — se houver — o **atendimento do dia ainda não pago** como item
  opcional. Ao finalizar: aviso discreto do efeito no estoque.
- **Cadastros → aba Produtos:** criar/editar produto (nome, preço de venda,
  custo opcional, estoque mínimo), estoque inicial no cadastro, e
  **Entrada / ajuste / perda** com observação (trilha para o balanço).
- **Sino:** nova seção vermelha «Estoque no mínimo — hora de comprar» quando
  um produto chega ao mínimo cadastrado.
- **Configuração (toque no topo):** interruptor **Equipe · caixa ao
  funcionário** (padrão DESLIGADO), com a explicação do que abre e do que
  continua só do dono.
- **Funcionário com o interruptor ligado:** o Caixa dele mostra SÓ «Vendas de
  hoje» + «+ Nova venda» — nada de entradas, despesas, comissões ou estornos.

---

## §2 O que fazer (2 passos, ~5 minutos)

### Passo 1 — Rodar o SQL 23
Abra `supabase/23-estoque-pdv.sql` → copie TUDO → SQL Editor → Run.
(Não precisa rodar o 22 antes, mas aproveite e rode os dois — o 22 é o
batimento diário, guia docs/19.)

### Passo 2 — Publicar a tela
Copie **`painel.html`** para o MESMO lugar do GitHub onde estão as telas
(a raiz do repositório). **Também copie `sw.js`** (a versão do cache mudou —
`dagi-v3`). Aguarde o deploy do Vercel (~1 minuto) antes de testar.

---

## §3 Testes no celular (na ordem)

1. **Cadastre um produto:** Cadastros → **Produtos** → «+ Novo produto» →
   «Pomada Modeladora», preço 25,00, estoque inicial 5, mínimo 2 → Salvar.
2. **Venda no balcão:** Caixa → «+ Nova venda (produtos)» → toque «Incluir»
   na pomada 2× (o − corrige) → forma Pix → **Finalizar** → o aviso verde
   mostra o total e «Pomada Modeladora: restam 3 unidades».
3. **Venda com atendimento:** faça um agendamento e finalize o dia dele pela
   «+ Nova venda» escolhendo o atendimento no topo da folha + 1 produto →
   o agendamento aparece pago na agenda E o produto baixa do estoque.
4. **Estoque zerado trava:** venda até o estoque acabar → ao pedir 1 a mais,
   o aviso vermelho mostra «Estoque insuficiente: …» e NADA é registrado.
5. **Entrada de mercadoria:** Cadastros → Produtos → toque no produto →
   «Entrada / ajuste / perda» → Entrada, 10 → o estoque sobe e fica no histórico.
6. **Sino:** deixe a pomada com 2 ou menos → o sino mostra a seção vermelha
   «Estoque no mínimo».
7. **Caixa fecha certo:** as **Entradas** do dia agora incluem o que o PDV
   vendeu; o atendimento incluído numa venda aparece em «Pagamentos recebidos».
8. **Interruptor (opcional):** Configuração → «Ligar caixa do funcionário» →
   entre no painel com um acesso de funcionário → o Caixa dele mostra só
   «Vendas de hoje» + «+ Nova venda» → volte e desligue quando quiser.

Se algo não bater com esta lista, me mande um print da tela que eu corrijo.

---

## §4 Problemas rápidos

- **Aba Produtos diz «Produtos ainda não ativados no servidor»:** o SQL 23
  não foi rodado (ou o Vercel ainda não publicou o painel novo).
- **«Estoque insuficiente» numa venda que era para passar:** o estoque
  cadastrado está menor do que você acha — confira em Cadastros → Produtos e
  faça a entrada/ajuste antes de vender.
- **Atendimento não aparece na folha de venda:** ele já foi pago (cada
  atendimento entra uma vez só) ou é de outro dia — a folha lista só o dia
  mostrado no Caixa.
- **Funcionário não vê o Caixa:** o interruptor está DESLIGADO — o padrão é
  esse; ligue na Configuração (só o dono pode).
- **Estorno/despesa:** continuam exatamente onde sempre estiveram — só o dono.
- **O app instalado ficou na versão velha:** feche TODAS as janelas do app e
  abra de novo (o service worker busca a versão nova primeiro).

---

## §5 O que fica para depois (registrado)

- Produtos mais vendidos e custo de mercadoria nos Relatórios (o caixa já
  separa a origem — a tela é a parte que falta).
- Comissão sobre produto vendido (decisão do dono: fora da v1).
- Alerta automático novo no sino quando o produto chega ao mínimo (hoje a
  seção aparece ao abrir o sino).
- Nota fiscal: fora da v1 por decisão do dono (cap. 13.2 do Planejamento).
