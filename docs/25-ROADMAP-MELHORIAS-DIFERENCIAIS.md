# docs/25 — ROADMAP: MELHORIAS E DIFERENCIAIS (pesquisa de mercado 13/12/2026)

Contexto: com o Módulo 3 (assinaturas) no ar e o Bloco 4 (WhatsApp) em standby
aguardando o dono, esta nota mapeia o que o MERCADO usa para competir e onde o
DagiMarquei já está à frente — para o dono escolher a fila com informação.

## 1) Quem é a concorrência (o que cada um vende)

| Solução | Foco no mercado | O que apresenta como força |
|---|---|---|
| **Booksy** | Marketplace global de beleza, forte em barbearias | Perfis de cliente com **fotos antes/depois**, depósito no agendamento, avaliações verificadas |
| **Trinks** | Marketplace brasileiro de salões | Descoberta de estabelecimentos pelo app, agenda + financeiro |
| **AppBarber** | Barbearias BR | Fidelidade com pontos, **lista de espera**, pacotes, promoções/mensagens automáticas, aniversariantes |
| **BarbeiroApp** | Barbearias BR | **Confirmação automática no WhatsApp**, lembrete, programa de indicação, assinaturas; divulga 52% dos agendamentos feitos pelo próprio cliente e 2% de faltas |
| **BarberCode** | Barbearias/salões BR | Automação de WhatsApp, comissões e «previsibilidade» (guia dedicado a reduzir faltas) |
| **Alteg** | Barbearias BR | Lembretes, histórico do cliente, fidelidade, comissões |

Preço típico do mercado (AppBarber, anual): R$ 55,90–153,90/mês conforme
número de profissionais. O DagiMarquei compete com custo por casa menor e
controle do dono — o posicionamento é decisão do dono (fora do escopo aqui).

## 2) A dor nº 1 do mercado: FALTAS (no-show)

Todos os concorrentes têm produto dedicado a isso. A receita do mercado tem
três camadas, em ordem de impacto:

1. **Lembrete/confirmação automática no WhatsApp** (BarbeiroApp vende isso na
   primeira linha da home) — já estruturado aqui como **Bloco 4** (SQL 24, aba
   no admin, gancho interno pronto). Standby aguardando o dono: é o caminho
   mais curto para o diferencial.
2. **Sinal/depósito no agendamento** (Booksy: depósito no cartão; mercado BR:
   sinal por Pix) — recusa ou libera o horário conforme o sinal. Entra como
   módulo novo (`agendamentos.sinal_status` + valor por serviço + baixa no
   caixa). Exige decisão do dono sobre Pix manual × gateway.
3. **Lista de espera** (AppBarber/BarbeiroApp): cancelamento vira encaixe —
   quem pediu vaga recebe o horário liberado. Sem custo fixo, resolve o
   horário perdido no mesmo dia.

## 3) Onde o DagiMarquei JÁ está em pé de igualdade (ou à frente)

| Recurso | Mercado | DagiMarquei |
|---|---|---|
| Agenda 24h pelo próprio cliente | todos | ✅ (Fases 2–3, RN1) |
| Comissão automática por profissional | BarbeiroApp/Alteg/BarberCode | ✅ (% congelado no atendimento, RN2-4) |
| Caixa/fechamento do dia | todos | ✅ + PDV de produtos |
| Estoque com aviso de mínimo | AppBarber/Booksy | ✅ (Módulo 1) |
| Assinaturas/clube (recorrência) | BarbeiroApp/Aparo (plano pago extra!) | ✅ (Módulo 3) — nos concorrentes costuma ser plano superior |
| Financeiro consolidado (entradas × despesas × saldo, ano inteiro) | Trinks/Booksy (relatórios) | ✅ (SQL 26) — visão única do dinheiro da casa |
| Identidade visual + catálogo com fotos + galeria | Booksy (portfólio) | ✅ (SQL 27) — logo, capa, foto por serviço e galeria no site |
| **Funcionário com acesso por PIN e régua de permissão no servidor** | raro na faixa de preço | ✅ (4A/4F) |

## 4) Fila sugerida (decisão do dono)

1. **Ligar o Bloco 4 (WhatsApp)** — confirmação + lembrete + «faltas viram
   encaixe» simples. É o que mais se aproxima do marketing da concorrência e
   a estrutura já existe. Depende de aprovar provedor + custo por envio.
2. **Sinal no agendamento (anti no-show)** — diferencial forte para casa
   pequena; Pix manual (comprovante anexado) pode nascer sem gateway.
3. **Lista de espera** — barata de construir (sem WhatsApp, funciona por
   aviso no painel/sino) e fecha o ciclo do cancelamento.
4. **Fidelidade com pontos** (selo no atendimento, prêmio do dono) —AppBarber
   prova demanda; nosso M3 de assinaturas já cobre parte do mesmo objetivo.
5. **Antes/depois na ficha do cliente** — diferencial de CRM que Booksy usa
   para fidelizar; aqui entra como fotos na ficha do cliente (dono vê).
6. **Painel do profissional mais rico** (extrato de comissão do mês, metas) —
   retenção do time; hoje o profissional vê só o resumo.

## 5) O que NÃO entrou nesta rodada (explicitamente)

- Pagamento online no agendamento (gateway Pix/cartão) — exige conta de
  pagamentos e decisão de taxas; manter na mesa do dono.
- Marketplace/diretório (fazer o DagiMarquei virar «Trinks do bairro») —
  muda o negócio, é decisão estratégica do dono, não de produto.
- Avaliações públicas com nota — exige moderação e política LGPD própria.

Fontes consultadas em 13/12/2026 (abertas na conversa): booksy.com/pt-br,
biz.booksy.com/features, trinks.com, appbarber.com.br, barbeiro.app,
barbeiro.app/comparar, barbercode.com.br (blog), alteg.io/pt/barbershop,
reservio.com/pt-br/blog (comparativo 2026).
