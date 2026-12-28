# docs/34 — ANTES/DEPOIS + FIDELIDADE COM PONTOS (22/12/2026)

> Autorização do dono (22/12): «antes/depois vamos implementar, me de os arquivos» +
> «m3 fidelidade, vamos implementar» + «aniversariantes, vamos implementar».
> Specs: docs/26 §4 (A1–A3) e §3 (D1–D5). Construída e validada em Postgres real.

---

## §1 — O que mudou

1. **Antes/depois na ficha do cliente (SQL 31).** Na folha de cada cliente agora existe
   «Antes / depois deste cliente»: você sobe uma foto ANTES + uma DEPOIS do mesmo
   trabalho, com data, serviço, profissional e observação opcional. Cada par fica na
   **timeline do cliente** (A2) e nasce **só para você**.
2. **Publicar no site com consentimento (A1).** Botão «Publicar no site» em cada par —
   o sistema registra QUANDO o consentimento foi dado (`consentimento_em`, RN3) e o par
   entra na vitrine numa seção nova: **«Trabalhos da casa — antes e depois de
   verdade»** (até 12 pares, só os publicados, de casa ativa). «Retirar do site» volta
   para privado. As fotos ficam no bucket `galeria` na pasta da própria casa
   (`<casa>/ad-…` — mesma régua do SQL 27).
3. **Fidelidade com pontos (SQL 32) — os 5 diferenciais aprovados:**
   - **D1** — pontos por REAL pago: você define a regra (padrão 1 ponto a cada R$ 10,00).
   - **D2** — pontua em TUDO que paga: serviço (agenda), produto/avulso do PDV (com
     cliente) e mensalidade da assinatura. Os pontos nascem DE TRIGGER no servidor —
     nada depende de você lembrar de lançar.
   - **D3** — selo visível no link do cliente: no comprovante (?ag=) aparece
     «★ Fidelidade da casa — faltam N para o prêmio X» (só quando o programa está ligado).
   - **D4** — prêmio 100% do dono: você escolhe o serviço do catálogo + custo em pontos.
   - **D5** — bônus de aniversário: multiplicador (padrão ×2) no mês de nascimento
     (campo novo e opcional «Aniversário» no cadastro do cliente).
4. **Resgate no caixa sem sujar o relatório (RN2).** Resgatar cria um pagamento de
   **R$ 0,00 com forma «premio»** e motivo «Prêmio de fidelidade» — fora das entradas.
   Com agendamento, o cartão fica pago ✓ e o histórico registra os pontos debitados (RN3).
5. **Estorno devolve pontos.** Estornou o pagamento? O servidor devolve EXATAMENTE os
   pontos que ele ganhou (movimento original) — nunca quebra o caixa e nunca gera
   dupla-conta.
6. **Aniversariantes no dia (docs/26 §5.2).** Card na agenda: «🎂 Aniversariantes de
   hoje» com atalho `wa.me` pronto para o parabéns manual. Nada é enviado sem você.
7. **Config do programa no Estabelecimento.** Nova seção «Programa de pontos»: ligar/
   desligar, regra R$/ponto, multiplicador do aniversário e CRUD dos prêmios.
8. **PWA:** cache do `sw.js` atualizado para **`dagi-v14`** (a mesma publicação das telas
   cobre as rodadas docs/34 e docs/35 juntas).

### Validação
- **Postgres real** (`scripts/valida_rodadas_local.py`, cadeia 01→30 + SQLs 31, 32, 33):
  **89/89** — régua (anon 42501, funcionário recusado, casa alheia sem vazamento),
  fotos fora da pasta recusadas, consentimento registrado, vitrine sem campos internos,
  pontos por pagamento/mensalidade/PDV, aniversário 2×, estorno devolve, resgate com
  pagamento R$ 0, selo no link, aniversariantes, inativos 30/60, Pix no link — e
  regressão do SQL 30, do caixa e da RN1.
- **Estático** (`scripts/valida_rodadas_statico.py`): **23/23** — node --check nos 4
  blocos de script + todas as âncoras das duas rodadas.
- **QR** (`scripts/verify_qr.py`): matriz idêntica à lib de referência em 6 testes
  (v1–v6, por máscara) — o gerador do QR da casa é próprio, sem CDN.

---

## §2 — Publicar (uma publicação só cobre docs/34 + docs/35)

1. Rodar no **SQL Editor** do Supabase, NESTA ORDEM, cada arquivo inteiro:
   1. `supabase/31-antes-depois.sql`
   2. `supabase/32-fidelidade-pontos.sql`
   3. `supabase/33-retencao-pix-inativos.sql` (é a rodada docs/35 — pode rodar junto)
   - Sem mensagem de erro no fim = aplicado. Os SQLs ficam na pasta `supabase/` do
     pacote (NÃO no GitHub).
2. Publicar na Vercel (GitHub ou drag) os **3 arquivos**:
   `web/painel.html` · `web/barbearia.html` · `web/sw.js`
3. As telas degradam com elegância: se um SQL ainda não rodou, a seção aparece com
   «ainda não no servidor — nada muda». Nada quebra.

---

## §3 — Testes de celular (marque ao fazer)

1. Cadastro → abrir um cliente → «+ Par antes/depois»: subir 2 fotos → salvar →
   aparece na timeline com data/serviço.
2. No mesmo par: «Publicar no site» → abrir o site da casa → seção «Trabalhos da casa»
   mostra o par → «Retirar do site» → some do site.
3. Estabelecimento → «Programa de pontos»: Ligar (padrão 1 ponto/R$ 10) → criar prêmio
   «Corte» por 30 pontos.
4. Registrar um pagamento de R$ 100+ no caixa → abrir a ficha do cliente → cartão
   amarelo «Programa de pontos» com o saldo certo.
5. Ficha do cliente → «Resgatar» no prêmio → saldo cai e o agendamento/caixa registra
   R$ 0,00 «premio».
6. Estornar o pagamento do passo 4 → pontos voltam.
7. Estabelecimento → campo «Aniversário» do cliente = hoje → card «🎂 Aniversariantes
   de hoje» na agenda com botão wa.me.
8. Abrir um comprovante (?ag=) → card «★ Fidelidade da casa» com saldo e o prêmio que falta.

---

## §4 — Problemas rápidos

- **«ainda não no servidor»** → o SQL da rodada não rodou; rode §2 passo 1 na ordem.
- **Foto não sobe** → olhe a internet (o upload re-tenta 1×); fotos ficam na pasta da
  própria casa, como logo/capa.
- **Pontos não subiram** → o programa precisa estar LIGADO e o pagamento precisa ter
  cliente (PDV informal não pontua).
- **Selo não aparece no link** → o programa precisa estar ligado E ter ao menos 1 prêmio ativo.
