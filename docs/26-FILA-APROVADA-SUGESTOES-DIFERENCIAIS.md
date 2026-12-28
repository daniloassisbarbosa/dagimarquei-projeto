# docs/26 — FILA APROVADA + SUGESTÕES GERAIS E DIFERENCIAIS (14/12/2026)

Contexto: o dono respondeu à fila sugerida do docs/25 §4 e pediu «sugestões
gerais do projeto e diferenciais que podemos implementar». Este doc registra
a decisão, fecha a ordem de construção e entrega as sugestões para escolha.

> **UPDATE 24/12/2026:** o item 1 do §7 (marketplace/diretório FORA) evoluiu —
> o dono autorizou o PLANEJAMENTO («vamos planejar e deixar em pauta»);
> pesquisa de mercado + desenho por fases G1–G4 registrados no **docs/36**.
> Nada construído ainda; a decisão de quando construir fica para depois dos
> testes §3 em andamento e do M3 og:/M4/M5.

---

## 1) Decisão do dono sobre a fila (14/12)

| # | Item do docs/25 | Decisão do dono | Resultado |
|---|---|---|---|
| 1 | Bloco 4 (WhatsApp envio) | «aguardar primeiro cliente» | **STANDBY** — estrutura já no ar (SQL 24 + aba «WhatsApp API»); ligar quando fechar o 1º cliente pagante |
| 2 | Sinal no agendamento (anti no-show) | «se não tiver custo pode fazer» | **AUTORIZADO** — custo **R$ 0** confirmado (sem WhatsApp, sem gateway, sem job) |
| 3 | Lista de espera | «sem whats pode fazer» | **AUTORIZADO** (R$ 0) |
| 4 | Fidelidade com pontos | «sugerir melhorias e diferenciais» | **PROPOSTA no §3** — aguarda aceite |
| 5 | Antes/depois na ficha do cliente | «pode implementar ou sugerir» | **AUTORIZADO** com os diferenciais do §4 |
| 6 | Painel do profissional mais rico | «pode implementar» | **AUTORIZADO** |

## 2) Ordem de construção aprovada — tudo R$ 0

1. **Sinal no agendamento** (anti no-show) — SQL 28 + link do cliente + painel.
2. **Lista de espera** — SQL 29 + site + sino do painel.
3. **Painel do profissional mais rico** — extrato de comissão do mês + metas.
4. **Antes/depois na ficha do cliente** — SQL 31 + Storage (desenho no §4).
5. **Fidelidade com pontos** — entra na fila quando o dono aceitar a proposta do §3.

### 2.1 Desenho do Sinal no agendamento (Módulo 2 em versão sem WhatsApp)

- `agendamentos` ganha `sinal_status` (`pendente` | `confirmado` | `recusado`)
  e `sinal_resposta_em`; **agendamento de última hora nasce `confirmado`**
  (decisão já registrada no cap. 13 do Planejamento).
- **Cartaz no link do cliente** (`/b/<slug>?ag=<token>` — o link-comprovante
  que JÁ nasce em todo agendamento): botões **«Confirmar»** / **«Não posso
  ir»** com estados (confirmado ✅ / recusado / expirado); recusado oferece
  remarcar (leva ao fluxo normal de agendar).
- Prazos editáveis por casa (Configuração do painel, só dono):
  antecedência (padrão 120 min) e janela de resposta (padrão 30 min) —
  colunas novas em `barbearias` + `painel_config_casa_obter/salvar` ampliadas.
- **Expiração calculada NA LEITURA** (sem pg_cron, sem job — pendente que
  passou do horário aparece como «sem resposta» na agenda do dia).
- Histórico do agendamento registra a resposta (rastreabilidade RN3) e a
  agenda do painel ganha pílula de sinal (⏳ pendente / ✅ / ❌) + contagem
  «X confirmados · Y sem resposta» no topo do dia — o dono vê o RISCO de
  falta antes de ele acontecer, que é o diferencial.

### 2.2 Desenho da Lista de espera

- Tabela `lista_espera` (casa, data, profissional opcional, nome+telefone,
  observação, posição, status `esperando` → `chamado` → `atendido`/`fora`).
- Cliente entra pelo **site** (botão «Dia cheio — entrar na lista de espera»
  quando a grade não tem vaga) e pelo **painel** (dono cadastra quem liga).
- Quando um cancelamento abre vaga, o **sino** do painel avisa «Abriu vaga
  dia X — N esperando» com atalho `wa.me` (aviso manual, R$ 0 — sem WhatsApp
  automático).
- Diferencial: fecha o ciclo do cancelamento (vaga não morre vazia) — o
  AppBarber cobra por isso; aqui é custo zero por casa.

### 2.3 Desenho do Painel do profissional rico

- **Extrato de comissão do mês** dia a dia: atendimentos feitos, valor,
  comissão com % congelado no atendimento (fonte única: `pagamentos`), total
  do mês — nova RPC só-do-próprio (mesma régua do `painel_resumo_profissional`,
  SQL 12).
- **Meta do mês** definida pelo dono na ficha do profissional + barra de
  progresso para o profissional (retenção do time — Alteg/BarberCode vendem).

## 3) Fidelidade com pontos — PROPOSTA (aguarda aceite do dono)

Base (o que o mercado faz — AppBarber): cliente acumula selos por
atendimento e troca por prêmio que o dono define (ex.: a cada 10, um corte
grátis). Nossa proposta com diferenciais:

| # | Diferencial proposto | Por que ganha do mercado |
|---|---|---|
| D1 | **Pontos por REAL pago** (dono define a regra, ex.: 1 selo por R$ 10) — não «1 selo por visita» | Prêmio proporcional ao ticket; visita barata não vale igual caro |
| D2 | **Pontua em TUDO que paga**: serviço, produto (PDV) e mensalidade da assinatura | Concorrência só pontua serviço — aqui o assinante também fideliza |
| D3 | **Selo visível no link do cliente** («faltam 2 selos para seu prêmio») | Prende o cliente na página da CASA — marketplace nenhum tem esse gancho |
| D4 | **Prêmio 100% do dono**: qual serviço, quantos pontos, quantos resgates | Sem pacote fechado; casa pequena adapta à sua realidade |
| D5 | **Bônus de aniversário** (dobro de selos no mês do aniversário) — exige campo opcional de nascimento no cadastro do cliente (hoje não existe) | Aniversário é o gatilho de retorno mais barato que existe |

Custo R$ 0. Entra como SQL (pontos, movimentos e prêmios com auditoria) +
cartão de selos na ficha do cliente + selo no link. O resgate no caixa entra
como pagamento de valor zero com motivo «prêmio de fidelidade» — fora dos
relatórios de entrada (RN2 preservada).

## 4) Antes/depois na ficha do cliente — desenho + diferenciais

- **Par de fotos (antes/depois)** amarrado ao atendimento concluído, na ficha
  do cliente (só o dono vê), com observação opcional; fotos na pasta própria
  do bucket `galeria` (`antes-depois/<casa>/` — mesma régua do SQL 27: só o
  dono da casa grava/apaga).
- Diferenciais propostos:
  - **A1 — «Trabalhos da casa» na vitrine:** com um toque, o dono publica um
    antes/depois na galeria pública do site (com consentimento registrado) —
    prova social que Booksy usa para fidelizar, aqui grátis.
  - **A2 — Timeline do cliente:** cada par de fotos fica ligado à data +
    serviço + profissional — histórico visual de evolução (inédito para casa
    pequena).
  - **A3 — Contagem no relatório:** quantos trabalhos com foto no mês
    (proxy de qualidade para o dono).

## 5) Sugestões gerais do projeto (fila futura — dono escolhe)

1. **Sino de clientes inativos** — cliente que não volta há X semanas
   (ajustável pelo dono) aparece no sino com atalho `wa.me`. O mercado vende
   isso como «previsibilidade» (BarberCode); aqui R$ 0.
2. **Aniversariantes do dia** — card no painel (e gancho com a fidelidade
   D5). Exige campo opcional de nascimento.
3. **Sinal Pix MANUAL** — dono cadastra a chave Pix; o site oferece «garanta
   a vaga mandando R$ X de sinal»; o dono marca «sinal recebido» no cartão do
   agendamento. Sem gateway, sem taxa — ataca a dor nº 1 do jeito Booksy,
   adaptado a casa pequena. (Fica melhor ainda DEPOIS do sinal de confirmação
   do §2.1.)
4. **Pacote de serviço** (ex.: 4 cortes por R$ X, à vista com validade) —
   diferente de assinatura (M3) e de fidelidade; pode reusar a base de
   créditos do M3 com um tipo novo.
5. **Avaliação INTERNA na ficha** — nota 1–5 do cliente no link após o
   atendimento; média só para o dono (sem moderação pública, sem exposição
   LGPD). Diferencial: só avalia quem foi atendido — anti-fake sem esforço.
   (A avaliação PÚBLICA na vitrine continua FORA — docs/25 §5.)
6. **Metas da casa** no Financeiro consolidado — faturamento alvo do mês +
   progresso (vira jogo para o dono).
7. **Exportação CSV** de caixa/relatórios/clientes — para o contador; R$ 0.
8. **Backup semanal da casa** — export CSV agendado como rede de segurança
   (o Supabase free não tem PITR).
9. **SEO/compartilhamento da vitrine** — meta tags og: (título + capa) para
   o link da casa sair bonito quando compartilhado no WhatsApp.
10. **Botão «instalar app da casa»** na vitrine — o app do cliente já é PWA;
    um empurrão para o cliente instalar a CASA no celular (retenção).

## 6) Diferenciais que JÁ somos (para vender quando fechar o 1º cliente)

- Agenda com **conflito zero provado** (RN1) + **link-comprovante** em todo
  agendamento (consulta/cancelamento/remarcação).
- **Caixa completo**: estorno com motivo, comissão congelada, despesas — e
  **PDV com estoque que BLOQUEIA venda sem estoque**.
- **Assinaturas de cliente com créditos que não acumulam** (M3) — o
  BarbeiroApp cobra para ter algo parecido.
- **Marca própria na vitrine**: logo + capa + fotos de serviço + galeria
  (SQL 27) — a casa parece grande no celular do cliente.
- **Financeiro consolidado do dono** (mês, 6 meses, ano) — guia de negócio,
  não só agenda.
- **Multi-tenant de verdade + infra R$ 0** (Supabase free) — margem para
  começar barato e competir com os R$ 55,90–153,90/mês do mercado.
- **Projeto que não pausa**: keep-alive 2 camadas (cron externo + UptimeRobot
  + backup na sessão) e batimento diário.

## 7) O que continua FORA (mantido do docs/25 §5 e cap. 13)

- Gateway de pagamento online no agendamento (taxa/conta de pagamentos).
- Marketplace/diretório (virar «Trinks do bairro») — decisão estratégica.
- Avaliação PÚBLICA na vitrine (moderação + LGPD).
- Nota fiscal (fora da v1 até 2027 — cap. 13.2).
- WhatsApp envio (Bloco 4) — standby até o 1º cliente pagante.

Fontes base: docs/25 (pesquisa de mercado 13/12 — Booksy, Trinks, AppBarber,
BarbeiroApp, BarberCode, Alteg).
