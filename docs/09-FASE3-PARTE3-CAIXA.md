# Fase 3, parte 3 — CAIXA no painel (despesas, comissões, fechamento do dia e estorno)

Guia do dono · 5–7 minutos · 1 colagem no Supabase + 1 arquivo no GitHub + testes no celular

---

## 1. O que este passo entrega

O painel ganha uma aba nova, **Caixa** (ícone de gaveta na barra superior). Com ela o dono fecha o dia em 1 minuto:

- **Fechamento do dia** — cards de **Entradas**, **Despesas**, **Comissões a pagar** e **Saldo em caixa**, com a lista de tudo que aconteceu no dia. Dá para navegar entre os dias (‹ ›) e voltar ao **Hoje**.
- **Despesas** — anotar uma saída (produtos, aluguel, energia, lanche…) com valor e data; excluir uma anotada por engano (2 toques).
- **Estorno de pagamento** — pagamento registrado com valor errado? Botão **Estornar** (na agenda ou no caixa): o pagamento fica no histórico como "estornado" (nada é apagado, RN3) e o agendamento volta a aceitar um pagamento novo.
- **Comissões** — por profissional, calculadas sobre **o que entrou no dia** usando o % congelado no momento do atendimento. Pagamento de agendamento ainda não atendido aparece como "sem % definido" para o dono não esquecer de marcar o atendimento.

Regras registradas (Registro Oficial):

1. **Comissão é sobre o que entrou**: base = valor recebido no dia; se o atendimento não foi marcado, a comissão fica indefinida (aparece separada, não some).
2. **Saldo em caixa = entradas − despesas**. Comissão é "a pagar" — o repasse é feito fora do sistema.
3. **Estorno é definitivo e rastreado**: fica no histórico imutável com motivo e autor; o relatório do dia sempre reflete a verdade.
4. **Contrato bloqueado = caixa congelado**: estorno e despesas são recusados; a leitura continua (dono vê os números).
5. A tela nunca grava por conta própria — tudo passa pelas 4 funções novas do SQL 11 (o servidor é a autoridade). Bônus de segurança: o papel autenticado perde UPDATE/DELETE diretos em pagamentos — o caixa só muda pelas funções.

---

## 2. Rodar agora (2 passos)

### Passo 1 — SQL no Supabase (1 colagem, 1 minuto)

1. Abra o painel do Supabase → **SQL Editor** → **New query**.
2. Abra o arquivo **`supabase/11-funcoes-painel-caixa.sql`**, copie **TUDO** (Ctrl+A, Ctrl+C) e cole no editor.
3. **Run**. Não precisa editar NADA no arquivo.
4. Rodar de novo não duplica nada (é idempotente).

Conferência opcional no SQL Editor (deve devolver 4 linhas com `anon_pode = false`):

```sql
select p.proname, has_function_privilege('anon', p.oid, 'execute') as anon_pode
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
   and p.proname in ('painel_estornar_pagamento','painel_registrar_despesa',
                     'painel_excluir_despesa','painel_caixa_do_dia');
```

### Passo 2 — Publicar a tela nova no GitHub (1 minuto)

1. No repositório `dagimarquei` no GitHub, entre no arquivo **`painel.html`**.
2. Lápis (Edit) → apague tudo → cole o conteúdo do **`web/painel.html`** deste pacote → **Commit changes** (nome igual = a Vercel repõe sozinha em ~1 minuto).
3. Só o `painel.html` muda neste passo. Nada do app do cliente ou do admin é tocado.

---

## 3. Testar (3 minutos, no celular)

1. Entre no painel (`dagimarquei.vercel.app/painel`) com seu acesso.
2. Toque no **ícone da gaveta** (barra superior, ao lado de Cadastros) → abre o **Caixa do dia** com os cards em R$ 0,00 (ou com os pagamentos que já existirem).
3. **Pagamento**: na aba Agenda, registre um pagamento num agendamento de teste (botão **+ Pagamento**). Volte ao Caixa → entra em Entradas e, se o atendimento foi marcado (Concluir ✓), aparece em **Comissões** com o % do profissional.
4. **Despesa**: no Caixa, **+ Anotar despesa** → ex.: "Spray", R$ 10 → cai em Despesas e o Saldo desce. Excluir = 2 toques no botão Excluir.
5. **Estorno**: na agenda, toque no botão **Pago ✓ R$ …** → folha com **Estornar pagamento** → confirme → o pagamento vira "estornado" (riscado no caixa) e o botão volta a ser **+ Pagamento** (registre o valor certo).
6. Fechamento: navegue ‹ › entre dias — cada dia mostra o seu movimento, no fuso da barbearia.

**Checkpoint de sucesso**: o card Entradas soma o que você registrou; a despesa aparece; o estorno riscado não conta mais nas entradas.

---

## 4. Validação já feita (56/56)

Suíte local com Postgres real + Supabase emulado (`scripts/valida_fase3_p3_local.py`): privilégios (anon sem concessão nas 4 funções; authenticated sem UPDATE/DELETE diretos em pagamentos), caixa vazio, caminho feliz (atendimento → % congelado → pagamento → comissão certa por profissional), estorno completo (RN3 no histórico, motivo, autor, re-pagamento liberado pelo índice parcial, ja_estornado recusado), comissão indefinida antes do atendimento, validações de despesa (descrição/valor/data futura) e retroativa, **fuso** (pagamento de 23:30 de ontem conta em ontem), isolamento entre barbearias, contrato bloqueado (caixa só leitura) e regressão do painel (cancelar/restaurar).

Também conferido: sintaxe JS do painel OK (Node) e todos os IDs da tela batem.

---

## 5. Problemas rápidos

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Caixa mostra "Caixa ainda não ativado no servidor" | SQL 11 não rodou (ou falhou no meio) | Rode o Passo 1 de novo; se der erro, anote a mensagem e reporte |
| Botão da gaveta não aparece | painel.html velho no navegador | Recarregar a página puxar a versão nova (ou limpar cache) |
| "Acesso suspenso — …" ao estornar/anotar despesa | Contrato da barbearia bloqueado/expirado | É o comportamento certo; fale com o suporte DagiMarquei |
| Comissão não apareceu para um pagamento | Atendimento não marcado (sem % congelado) | Marque o atendimento (Concluir ✓) na agenda — a comissão entra no dia em que o DINHEIRO entrou |
| Estornou e quer desfazer o estorno | Estorno é definitivo (RN3) | Registre um novo pagamento no agendamento (o botão + Pagamento volta) |

---

## 6. O que vem depois

- **Fase 4** — acesso do profissional (PIN, permissões, visão dos futuros do site, pagamentos e comissões).
- **Modo "Deus" etapa A** — aguardando o 2FA TOTP do Supabase (bloqueio atual do suporte) para o primeiro acesso ao `/admin`.
- Futuro próximo (se quiser): "fechar o mês" congelando um resumo; relatório de repasse de comissões por período.
