# Fase 4B — O LINK DO CLIENTE: consultar · cancelar · remarcar

Guia do dono · 4–6 minutos · 1 colagem no Supabase + 1 arquivo no GitHub + testes no celular

---

## 1. O que este passo entrega

O **link individual** que o cliente já recebe ao agendar (o "comprovante" na tela de sucesso) passa a ser uma **página de acompanhamento** de verdade:

- **Consultar** — abriu o link, vê a reserva completa: barbearia, serviço, profissional, dia e hora, duração, valor e situação (**Confirmado / Atendido ✓ / Cancelado / pago**). Sem conta, sem senha.
- **Cancelar** — o cliente cancela sozinho **respeitando o prazo da casa** (as horas de prazo que já estão configuradas). Dentro do prazo: cancela na hora. Fora do prazo: o sistema mostra a orientação — o cliente fala direto com a barbearia (WhatsApp).
- **Remarcar** — o cliente escolhe outro horário livre (mesmo motor do agendamento: abertura + escala + bloqueios + agenda, RN1). **O MESMO agendamento muda de horário** (não é cancelar + criar novo) e **o link continua o mesmo** — nada de perder o comprovante.

Tudo auditado no histórico imutável (RN3) como origem **"cliente"** (eventos "cancelado" e "remarcado"). Com o **contrato bloqueado**, cancelar/remarcar são recusados ("suspensos") e a consulta continua funcionando.

---

## 2. Rodar agora (2 passos)

### Passo 1 — SQL no Supabase (1 colagem, 1 minuto)

1. Painel do Supabase → **SQL Editor** → **New query**.
2. Abra **`supabase/13-funcoes-cliente-link.sql`**, copie **TUDO**, cole e **Run**. Não edita nada.
3. Idempotente. Rodar DEPOIS do 12 (ordem numérica já resolve).

### Passo 2 — Publicar o app do cliente no GitHub (1 minuto)

1. Repositório `dagimarquei` → arquivo **`barbearia.html`** → Lápis → apague tudo → cole o conteúdo do **`web/barbearia.html`** deste pacote → **Commit changes**.
2. Só o `barbearia.html` muda neste passo. O painel é o guia `docs/10`.

---

## 3. Testar (4 minutos, no celular)

1. **Ache um link**: agende um horário de teste pelo site (ou pelo painel — a tela de sucesso mostra o link). **Abra o link** (o mesmo endereço com `?ag=…`).
2. **Consultar**: aparece "Meu agendamento" com a reserva e o selo **Confirmado**.
3. **Remarcar**: toque **Remarcar horário** → escolha outro dia/horário livre → **Confirmar** → o selo mostra o horário NOVO e o link continua o mesmo (toque em atualizar para conferir). No painel, o agendamento aparece no horário novo e o histórico registra **"Remarcado · cliente"**.
4. **Cancelar**: toque **Cancelar** 2× (confirmação em 2 toques) → selo vira **Cancelado**, os botões somem e a vaga volta a ficar livre no site. No painel, o histórico registra **"Cancelado · cliente"**.
5. **Prazo**: para testar a trava, configure o prazo em 4h (já está) e tente mexer num horário mais próximo que 4h → aparece **"Fora do prazo… fale direto com a barbearia"**.
6. **Link velho/expirado**: abre a mensagem "Link não encontrado" — comportamento certo.

**Checkpoint de sucesso**: o cliente mexe na própria reserva pelo link; você vê cada evento no histórico do agendamento.

---

## 4. Validação já feita (parte da suíte 68/68)

Consultar (dados completos, pode/pode), token inventado recusado, remarcar (mudança real + histórico + mesmo link + expiração empurrada), remarcar para horário ocupado recusado, cancelar (histórico origem cliente, de novo = ja_cancelado), prazo excedido em cancelar E remarcar, link expirado, contrato bloqueado (cancelar/remarcar recusados, consulta funcionando) e regressão do dono.

---

## 5. Problemas rápidos

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| "Link não encontrado" ao abrir o comprovante | Link antigo após remarcação feita por outra via, ou expirado | O cliente agenda de novo (o link novo nasce na hora) |
| Cliente diz que não conseguiu cancelar | Fora do prazo da casa | É a regra combinada — o sistema manda ele falar com você no WhatsApp |
| Horário remarcado não aparece no painel | painel.html velho no navegador | Recarregar a página |
| "agendamentos suspensos" na tela do cliente | Contrato bloqueado pelo DagiMarquei | É o comportamento combinado; renove o contrato |
| Erro citando "SQL 13" | SQL 13 não rodou | Rodar o Passo 1 de novo (idempotente) |

---

## 6. O que fica para depois (registrado)

- **WhatsApp automático** (aviso ao dono a cada reserva/cancelamento/remarcação): Bloco 4 — só entra com sua autorização.
- Página de consulta para o dono listar todos os links (v1: o link mora com o cliente).
