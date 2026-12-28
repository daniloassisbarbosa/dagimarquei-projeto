# Fase 4C — MEUS AGENDAMENTOS: o cliente acha seus horários pelo WhatsApp

## 1. O que este passo entrega

O cliente **não precisa mais guardar o link** para saber dos horários dele:

- No site da barbearia aparece o botão **"Meus agendamentos"** (logo abaixo de
  "Agendar meu horário").
- O cliente digita **o WhatsApp que usou ao agendar** → vê:
  - **Próximos** — os horários futuros dele com serviço, profissional, data/hora,
    valor e o selo **Confirmado**;
  - **Histórico** — os últimos 10 atendimentos passados (Atendido ✓ / Cancelado /
    Passou), **sem valores** (decisão aprovada);
  - o aviso claro de que **remarcar e cancelar continuam pelo LINK** de cada
    agendamento (o WhatsApp é cobrado por mensagem — edições ficam no link, que é
    de graça).
- Se o aparelho dele guardou o último link (agendou naquele celular), o card certo
  ganha o botão **"Abrir meu agendamento"** direto.
- O número funciona **com ou sem o "55" do país**, com máscara ou não.
- **Privacidade**: a lista mostra somente o que aquele número agendou NAQUELA
  barbearia; nenhuma casa vê dados da outra; nenhum link/token sai do servidor
  nesta lista — quem tem o número vê os horários (risco aceito pelo dono em
  20/11/2026, decisão 1-a).

## 2. Rodar agora (2 passos)

### Passo 1 — SQL no Supabase (1 colagem, 1 minuto)

1. Painel do Supabase → **SQL Editor** → **New query**.
2. Abra **`supabase/14-funcoes-cliente-lista.sql`**, copie **TUDO** (Ctrl+A, Ctrl+C),
   cole e **Run**. Não edita nada.
3. Idempotente: rodar de novo não duplica nada.

### Passo 2 — Publicar o site do cliente no GitHub (1 minuto)

1. Repositório `dagimarquei` → arquivo **`barbearia.html`** → Lápis (Edit) →
   apague tudo → cole o conteúdo do **`web/barbearia.html`** deste pacote →
   **Commit changes** (a Vercel repõe em ~1 minuto).
2. Só o `barbearia.html` muda neste passo. O painel é o guia `docs/13`.

## 3. Testar (3 minutos, no celular)

1. Abra o **site da barbearia** → toque **"Meus agendamentos"**.
2. Digite o WhatsApp usado num agendamento de teste → **Ver meus horários**.
3. **Próximos**: aparece o card com o selo **Confirmado** e a nota do prazo
   ("Dá para remarcar ou cancelar pelo link até 4h antes").
4. **Histórico**: agendamentos passados aparecem com Atendido ✓ / Cancelado /
   Passou — e **sem valor** (é a decisão 3-a).
5. **Número errado**: digite um número que nunca agendou → "Não encontramos
   agendamentos para este WhatsApp nesta barbearia".
6. **Voltar**: a seta ‹ devolve à vitrine.
7. (Confira também que **cancelar/remarcar continuam funcionando pelo link** —
   abra um link `?ag=…` e toque nos botões.)

## 4. Validação já feita (suíte local 29/29)

- Normalização: 4 formatos de número aceitos; número gravado com "55" achado sem "55".
- Prazo: card dentro de 4h não permite alteração pelo link (pode_alterar=false);
  com prazo da casa = 0, permite. Histórico NUNCA vira "próximo".
- Histórico: chaves EXATAS sem valores (decisão 3-a); ordem mais recente primeiro;
  situações atendido/cancelado/passou.
- Segurança: anon chama a função (é tela pública); **nenhum token/link no
  retorno** (testado com link existente no banco); isolamento entre barbearias
  (mesmo número em duas casas vê só o da casa que ele visitou).
- JS do site OK (node --check).

## 5. Problemas rápidos

| Mensagem | Causa | O que fazer |
|---|---|---|
| Botão "Meus agendamentos" não aparece | `barbearia.html` antigo no ar | Confira o commit no GitHub e espere ~1 min |
| "Não encontramos agendamentos…" com número certo | SQL 14 ainda não rodou, ou o número agendado foi outro | Rodar o Passo 1; conferir o número usado no agendamento |
| "Telefone incompleto" sempre | Menos de 10 números | Digite com DDD (ex.: 11 91234-5678) |
| Lista não muda depois de cancelar pelo link | Lista abre com dados do momento | Toque em "Ver meus horários" de novo (busca sempre fresca) |

## 6. O que fica para depois (registrado)

- **Avisos por WhatsApp** (Bloco 4, só com autorização): aviso na hora que o
  agendamento/cancelamento/remarcação acontece e aviso no dia do atendimento
  ("hoje você tem horário às X"), com o parceiro configurando as horas de
  antecedência. Nada disso faz parte desta fase.
- Cancelar/remarcar direto na lista (sairia do "tudo pelo link" aprovado).
