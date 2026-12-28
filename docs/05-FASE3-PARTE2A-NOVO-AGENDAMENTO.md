# Fase 3, parte 2a — Novo agendamento pelo painel

Guia de ~2 minutos: rodar um arquivo no Supabase e usar o botão novo
do painel. A partir dele, quando o cliente marcar pelo WhatsApp ou
telefone, você anota na hora — a agenda fica certa no mesmo segundo.

---

## 1. O que este passo entrega

**No banco** — `supabase/07-funcoes-painel-agendar.sql` cria a função
`painel_criar_agendamento`, com as MESMAS regras do app do cliente:

- **RN1**: o horário precisa estar na grade que o próprio servidor
  calcula (abertura da casa + escala + folgas + agenda). Na disputa
  de última hora, a trava do banco decide — **não existe forma de
  marcar duas vezes o mesmo horário**.
- **RN2**: preço e duração ficam congelados no momento da marcação.
- **RN3**: histórico imutável com origem "dono" e o seu usuário identificado.
- **LGPD**: cliente gravado só com nome + telefone; se o telefone já
  existe, o cadastro é reutilizado (nada duplicado).
- Gera o token do link individual do cliente (192 bits; o banco
  guarda só o hash) — pronto para a Fase 4.

**Na tela** — `web/painel.html` ganhou o botão flutuante
**"+ Novo agendamento"**:

1. Nome + WhatsApp do cliente.
2. Serviço (com preço e duração) → profissional (a lista mostra só
   quem executa o serviço escolhido; se for um só, já vem pronto).
3. Dia (‹ ›) e a **grade real de horários vagos** do dia
   (Manhã / Tarde / Noite) — a mesma do app do cliente.
4. Observação opcional → **Confirmar**.
5. Confirmação com resumo e botão **"Avisar por WhatsApp"** com a
   mensagem pronta para o cliente.

Os contadores do dia (agendados, previsto) atualizam sozinhos, e a
agenda recarrega com o cartão novo.

## 2. Rodar agora (1 minuto)

1. Supabase → **SQL Editor → New query**.
2. Abra **`supabase/07-funcoes-painel-agendar.sql`**, copie TODO,
   cole e **Run**.
3. Deve responder `Success. No rows returned`.

(Se você ainda não rodou o `06-reforco-seguranca.sql`, rode os dois
nesta ordem — o 06 fecha os furos da parte 1.)

## 3. Testar (2 minutos)

1. Abra o `web/painel.html` e entre com o seu login de dono.
2. Toque em **"+ Novo agendamento"**, preencha um cliente de teste,
   escolha serviço → profissional → um horário livre → Confirmar.
3. Veja o cartão novo na agenda e o botão de WhatsApp.

Vale provar também: escolher um serviço e ver a lista de profissionais
filtrar; navegar para um dia fechado (a grade explica o motivo); e
tentar o mesmo horário duas vezes (a segunda é recusada).

## 4. Validação já feita

- **Banco (local, Postgres real com Supabase emulado): 26/26** —
  privilégios (anônimo sem concessão nas 5 funções do painel),
  criação com slot da grade, origem/preço/histórico/link corretos,
  reuso de cliente por telefone, e TODAS as recusas: slot ocupado,
  horário fora da grade de 15 min, nome/telefone inválidos, serviço
  inexistente, horário no passado, além da janela de 30 dias,
  domingo fechado e folga da casa respeitada.
- **Tela (navegador real)**: fluxo completo com dados de teste —
  abertura da folha, auto-seleção de profissional único, grade
  agrupada, confirmação, atualização dos contadores e do cartão.
- **Projeto real (13/11, depois de você rodar o 07): 7/7 por API** —
  as 5 funções do painel respondem **HTTP 401** ao anônimo (bloqueio
  estrito do PostgREST; a função nova entrou no mesmo padrão), o
  schema não fica exposto ao anônimo e o motor do cliente continua
  respondendo normal (`calcular_horarios_livres` HTTP 200) — o app do
  cliente não foi afetado.
- O caminho com o SEU login é o teste final: tocou no botão e o
  agendamento apareceu na agenda = validado em produção.

## 5. O que vem depois

- **Parte 2b** — cadastros pelo painel: serviços, equipe,
  escalas/folgas, clientes.
- **Parte 3** — caixa: despesas, comissões, fechamento e estorno
  de pagamento.
- **Fase 4** — PIN dos funcionários + consulta/cancelamento pelo
  link individual (o token já é gerado desde hoje).
