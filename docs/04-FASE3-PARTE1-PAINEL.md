# Fase 3, parte 1 — Painel do dono: funções + tela

Guia de ~3 minutos: rodar um arquivo no Supabase e abrir a tela nova
do painel no navegador. Depois disso você entra com o SEU login e vê
a agenda real da barbearia.

---

## 1. O que este passo entrega

**No banco** — quatro funções que a tela chama sempre que você toca num
agendamento:

| Função | O que faz | Regra |
|---|---|---|
| `painel_marcar_atendimento` | marca "atendimento realizado" e congela o % de comissão do momento (pode desfazer) | RN2 |
| `painel_registrar_pagamento` | registra o dinheiro recebido (valor e forma: dinheiro/pix/cartão/outro) | RN2 |
| `painel_cancelar_agendamento` | cancela com motivo — dono pode a qualquer momento | RN3 |
| `painel_restaurar_agendamento` | desfaz um cancelamento por engano; o banco recusa se o horário já foi ocupado | RN3 |

**Na tela** — `web/painel.html`, o painel de verdade:

- Login com **e-mail + senha** do dono (sessão fica salva no aparelho).
- **Agenda do dia** com dados reais: cartões por horário, cliente,
  serviço, preço e profissional + pílulas de estado (agendado /
  atendido / pago · forma / cancelado).
- **4 números do dia** (agendados, atendidos, pagos, cancelados) e
  **Previsto vs Recebido**.
- **Ações direto no cartão:** Concluir ✓ · + Pagamento · Cancelar ·
  (cancelado →) Restaurar · WhatsApp do cliente · 🕐 Histórico
  (o registro imutável de cada agendamento, RN3).
- Navegação entre dias (setas ‹ › por semana, tira de 7 dias, botão "Hoje").

Detalhes já garantidos: toda ação grava no **histórico imutável** com
origem "dono" e o seu usuário identificado (RN3); os 4 estados ficam
independentes (RN2) — atender não cobra, cobrar não marca atendimento,
cancelar não apaga pagamento; e **só funciona logado** (o anônimo não
tem concessão a nenhuma função).

## 2. Rodar agora (3 minutos)

1. No menu lateral do Supabase: **SQL Editor → New query**.
2. Abra o arquivo **`supabase/05-funcoes-painel.sql`** (deste pacote),
   copie TODO o conteúdo, cole e **Run**.
3. Repita com o **`supabase/06-reforco-seguranca.sql`** — arquivo novo
   que fecha 2 furos que a validação por API encontrou: o anônimo
   conseguia EXECUTAR as funções do painel (sem ver dado nenhum — a
   função se recusava —, mas o correto é nem chegar lá), e qualquer
   usuário autenticado conseguia se cadastrar como dono de uma
   barbearia cujo UUID conhecesse.
4. Cada um deve responder `Success. No rows returned`.
   - Se aparecer algum erro, pare e me envie o texto antes de continuar.
   - Já tinha rodado só o 05 antes? Sem problema: o 06 cobre o delta.

## 3. O login do dono

Você já criou o e-mail + senha do dono no **Passo 4** do guia da Fase 1
(`docs/01-COMO-CONFIGURAR-SUPABASE.md`) e vinculou ao banco. É esse
login que a tela usa.

> Para conferir: menu **Authentication → Users** — o seu e-mail aparece
> na lista. Não crie um segundo usuário.
>
> Se ele NÃO existir (pulei o Passo 4 na Fase 1): crie lá em
> Authentication → Users → Add user (marque **Auto Confirm User**),
> copie o UID do usuário e rode no SQL Editor:
> ```sql
> insert into public.usuarios_painel (barbearia_id, user_id, papel)
> values ('11111111-1111-1111-1111-111111111111', 'COLE-AQUI-O-UID', 'dono');
> ```

## 4. Abrir e testar o painel (1 minuto)

1. Abra **`web/painel.html`** no navegador (pode abrir direto do pacote,
   como você faz com a página do cliente — o `config.js` do lado já
   aponta para o projeto real).
2. Entre com o **e-mail + senha do dono**.
3. Você deve ver a agenda de hoje da Navalha Nobre (os horários de
   demonstração do seed, mais os agendamentos que sobraram dos testes).
4. Vale provar num cartão: **Concluir ✓** (e desfazer), **+ Pagamento**
   (valor já vem preenchido com o preço do serviço), **Cancelar** com
   motivo e, no cancelado, **Restaurar**. O 🕐 mostra o histórico.

Avisos honestos desta parte:

- **Pagamento registrado não tem estorno pela tela ainda** — desfazer um
  pagamento errado entra na parte 3 (caixa). Por hoje, um pagamento
  errado só sai via SQL.
- Se a agenda estiver vazia, é porque o dia não tem agendamentos —
  navegue com ‹ › ou crie um pelo app do cliente para testar.

## 5. Status da validação (13/11)

Já validado contra o projeto real, via API:

- As 4 funções existem e respondem com o contrato certo.
- **Gate anônimo OK**: sem login, TODAS se recusam com `nao_autenticado`
  — nenhum dado sai. Depois do 06, o anônimo nem chega a executá-las
  (o PostgREST bloqueia na porta). **Confirmado por API em 13/11 após
  o 06: HTTP 401 nas funções** (e, depois do 07, também na função
  nova `painel_criar_agendamento` — 5/5).
- Tela de login testada no navegador: visual OK e a mensagem
  "E-mail ou senha incorretos" aparece como esperado.

O que ainda falta — e por quê: o projeto exige **confirmação de e-mail**
no cadastro, então não consegui criar um dono de teste por API para
exercitar os caminhos positivos (atender → pagar → cancelar → restaurar
e o conflito RN1). Isso não bloqueia você:

1. **Rode o `06-reforco-seguranca.sql`** (obrigatório — 20 segundos).
2. **Teste o painel com o SEU login** (item 4 acima) — esse é o teste
   de verdade.
3. Opcional, para eu completar a suíte automática: desligue
   **Authentication → Sign In / Providers → Email → Confirm email**,
   crie o usuário `dono-teste@example.com` (marque Auto Confirm) e
   rode o INSERT opcional do final do 06. Me mande "teste" que eu
   termino a validação sozinho e digo o que limpar.

> **Nota (17/11/2026):** o login de teste acabou criado no projeto real
> SEM o "Auto Confirm User" — e-mail não confirmado bloqueia o login
> MESMO com a senha certa (o painel diz "E-mail ou senha incorretos").
> Conserto em 1 colagem, sem criar nada de novo:
> **`supabase/08-consertar-login-dono.sql`** no SQL Editor — confirma o
> e-mail, padroniza a senha (`DagiTeste#2026kQ`) e garante o vínculo de
> dono da Navalha Nobre. O `dono@navalhanobre.com` era só o e-mail de
> EXEMPLO do docs/01 (Passo 4) — nunca existiu.

Seguimos para a **parte 2** — novo agendamento pelo painel + cadastros
(serviços, equipe, escalas/folgas, clientes) e depois a **parte 3** —
caixa (despesas, comissões, fechamento e estorno de pagamento).
