# docs/35 — SINAL PIX MANUAL + CLIENTES INATIVOS + QR DA CASA + CSV DO CAIXA (22/12/2026)

> Autorização do dono (22/12): «sinal pix manual pode implementar» + «clientes inativos,
> configurar ou gerar relatórios … não retornam a 30 dias / 60 dias» + «qr de agendamento,
> gerar» + «exportação csv caixa aprovado, sem nota».
> Specs: docs/26 §5.3, §5.1, §5.7. Construída e validada em Postgres real.

---

## §1 — O que mudou

1. **Sinal via Pix MANUAL (SQL 33).** Estabelecimento → nova seção «Sinal via Pix»:
   você cadastra a **chave Pix** + o **valor do sinal** (R$). Com valor maior que zero:
   - o **site** mostra no passo final do agendamento: «Garanta a vaga — sinal de R$ X
     via Pix» + a chave com botão **Copiar chave Pix**;
   - o **comprovante** (?ag=) mostra a mesma caixa (o cliente que perdeu o passo final
     ainda copia a chave);
   - o **cartão do agendamento** no painel ganha o botão **«Sinal Pix recebido»** — você
     confirma quando o dinheiro cai na SUA conta. Pílula verde «pix ✓» no cartão,
     histórico registra quem marcou (RN3). Desmarcar = tocar de novo.
   - Sem gateway, sem taxa, sem envio automático — R$ 0.
2. **Clientes inativos 30/60 (Relatórios → 3ª guia «Inativos»).** Duas listas:
   «Não voltam há mais de **30** dias» e «… mais de **60** dias» (a de 60 dentro da de
   30). Cada linha mostra nome, há quantos dias foi a última visita PAGANTE e atalho
   `wa.me` com mensagem pronta — o WhatsApp é atalho MANUAL, nada sai sem você.
   Fonte: última visita pagante (caixa — RN2) ou venda no PDV com cliente.
3. **QR do agendamento.** Estabelecimento → seção «QR do agendamento»: gera o QR do
   link da casa na hora, com **Baixar PNG**. Imprimir, colar no espelho/entrada — o
   cliente escaneia e agenda sozinho. Gerador próprio embutido (sem CDN), matriz
   verificada contra lib de referência.
4. **Exportar CSV do Caixa.** Botão «Exportar CSV» no cabeçalho do Caixa: baixa
   `caixa-<data>.csv` com os pagamentos do dia (hora, cliente, serviço, forma, valor,
   estorno) + despesas do dia + comissões sem % — abre direto no Excel do contador.
   CSV é UTF-8 com BOM e separador `;` (Excel BR). **Sem nota fiscal**, como decidido.
5. **PWA:** cache do `sw.js` **`dagi-v14`** (mesma publicação das telas cobre docs/34 + docs/35).

### Validação
- **Postgres real** (`scripts/valida_rodadas_local.py`, cadeia 01→33): **89/89** —
  régua, config Pix (valor sem chave recusado, zerar desliga), marcar/desmarcar com
  histórico RN3, inativos 30/60 com fonte única do caixa, Pix no link com token
  inválido recusado, regressão do caixa/estabelecimento/batimento.
- **Estático** (`scripts/valida_rodadas_statico.py`): **23/23** + node --check.
- **QR** (`scripts/verify_qr.py`): 6/6 matrizes idênticas à referência.

---

## §2 — Publicar

1. Se ainda não rodou na docs/34, rodar no SQL Editor **nesta ordem**:
   `supabase/31-antes-depois.sql` → `supabase/32-fidelidade-pontos.sql` →
   `supabase/33-retencao-pix-inativos.sql` (cada arquivo inteiro).
   - Rodou só o 33? Também funciona — a seção Pix/inativos liga, e o resto da rodada
     docs/34 continua pendente de seu SQL.
2. Publicar na Vercel os **3 arquivos**: `web/painel.html` · `web/barbearia.html` ·
   `web/sw.js`.
3. As telas degradam: SQL ausente → seção mostra «ainda não no servidor — nada muda».

---

## §3 — Testes de celular (marque ao fazer)

1. Estabelecimento → «Sinal via Pix»: chave + R$ 20 → salvar → abrir o site da casa e
   agendar → passo final mostra «Garanta a vaga — sinal de R$ 20,00 via Pix» + chave +
   copiar funciona.
2. Abrir o comprovante desse agendamento → caixa verde do Pix com a chave.
3. Painel → cartão do agendamento → «Sinal Pix recebido» → pílula «pix ✓» → tocar de
   novo desfaz.
4. Relatórios → guia «Inativos» → as duas listas aparecem com nomes e dias.
5. Numa linha dos inativos: botão wa.me abre o WhatsApp com mensagem pronta (não envia
   nada sozinho).
6. Estabelecimento → «QR do agendamento» → QR aparece → «Baixar PNG» → escanear o PNG
   com o celular → abre o site da casa.
7. Caixa → «Exportar CSV» → arquivo baixa → abrir no Excel: pagamentos do dia + despesas
   com acentos corretos.
8. Zerar o valor do sinal (0,00) → site para de mostrar a caixa do Pix.

---

## §4 — Problemas rápidos

- **«ainda não no servidor»** → rode o SQL 33 (e os anteriores se faltarem) na ordem §2.
- **Caixa do Pix não aparece no site** → valor precisa ser maior que 0 E a chave salva.
- **Lista de inativos vazia** → é assim mesmo quando todo mundo voltou recentemente;
  clientes sem pagamento registrado aparecem como «nunca pagou».
- **CSV sem acento** → baixou a versão antiga do painel? Confirme o sw `dagi-v14`
  (ou force atualizar a página).
- **QR não abre** → confira o link mostrado abaixo do QR; ele é o mesmo «Seu site» fixo.
