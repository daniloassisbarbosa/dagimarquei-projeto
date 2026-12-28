# docs/32 — MULTI-VERTICAL (BARBEARIAS, MANICURES, SOBRANCELHAS) + APP/APK E NOTIFICAÇÕES
## Análise e fila — 16/12/2026

> Pedidos do dono (16/12): **«pretendo oferecer o sistema para outras barbearias,
> manicures, salão de beleza (sobrancelhas), alguma sugestão de modificação, ampliação,
> adequação?»** e **«verificar notificação e necessidade de gerar apk em flutter»**.

---

## 1) O que JÁ serve para as 3 verticais sem mudar nada

O sistema nasceu multi-tenant e genérico de verdade — o que muda de casa para casa já é
dado, não código:

| Capacidade | Barbearia | Manicure | Salão de sobrancelha |
|---|---|---|---|
| Catálogo de serviços livre (nome, preço, **duração em minutos** — `servicos.duracao_minutos` desde o SQL 01) | sim | sim (serviços de 30–60 min entram direto na grade) | sim (15–40 min) |
| Multi-profissional por casa + agenda individual | sim | sim | sim |
| Horário de funcionamento por casa | sim | sim | sim |
| Assinaturas M3 (plano = itens de serviço + mensalidade) | «Corte 4×/mês» | «2 manutenções/mês» | «Design 2×/mês» |
| Galeria + logo/capa + (em breve) antes/depois | sim | **forte** — negócio visual | **forte** — antes/depois é prova social |
| Sinal anti no-show + lista de espera | dor nº 1 | dor nº 1 | dor nº 1 |
| Caixa/PDV/estoque/financeiro consolidado | sim | sim | sim |
| Cada casa só vê a dela + admin de casas com contrato/validade | sim | sim | sim |

**Conclusão:** o produto já está pronto para as 3 verticais no essencial. O que falta é
de rotação de linguagem e divulgação, não de arquitetura.

## 2) Adequações recomendadas (fila multi-vertical — todas R$ 0)

1. **M1 — Campo «tipo de negócio» na casa** (barbearia · salão · manicure · estética).
   Hoje o site do cliente usa «barbearia» 46× em texto fixo. Com o campo, o site e o
   painel mostram o rótulo certo («Salão Bela Vista», «Studio de Sobrancelhas») e o dono
   de uma manicure não vê «barbearia» em lugar nenhum. 1 coluna nova + telas. **Prioridade
   alta antes de prospectar as outras verticais.**
2. **M2 — Revisão fina de textos do site do cliente**: onde «barbearia» aparecer de
   propósito, usar o nome da casa ou o rótulo do tipo (M1). Frontend, junto do M1.
3. **M3 — Meta tags og: na vitrine** (já era fila docs/26 §5 #9): o link da casa sai
   bonito no WhatsApp — é assim que o dono divulga para a clientela nova da vertical.
4. **M4 — Cadastro de «clientes do sistema» no admin já existe** (contrato com status e
   validade). O que falta para vender é PROCESSO do dono (proposta, Pix da mensalidade do
   sistema) — não código. Depois, se virar volume, um módulo de cobrança dos inquilinos.
5. **M5 — Domínio próprio por casa** (ex.: `agendar@casax.com`) — fila futura; tem custo
   de domínio, então só sob demanda de cliente pagante.

**O que NÃO fazer agora:** campos específicos de vertical (ex.: «tipos de gel») sem
cliente real para validar — inventar requisito sem usuário é o caminho do retrabalho.
Quando o 1º cliente manicure/sobrancelha entrar, os ajustes finos saem do uso real.

## 3) Notificações — situação e recomendação

- **Hoje:** o painel tem o **sino interno** (avisos do sistema: renovações, lista de
  espera, cancelamentos) + atalho `wa.me` manual + batimento diário. Nada de push para
  fora do app.
- **Web Push de verdade** (notificação no celular com o app fechado) é POSSÍVEL a R$ 0,
  mas exige: permissão do usuário + inscrição no navegador + um serviço que dispara o
  envio (chave VAPID + Edge Function no evento certo) — peça nova de infraestrutura, um
  ponto novo de falha, e no iPhone só funciona com a PWA **instalada na tela de início**
  (iOS 16.4+).
- **Recomendação:** manter o sino in-app AGORA. O disparo para o DONO já é coberto pelo
  sino + batimento; a lembrança do CLIENTE continua mais forte pelo WhatsApp (Bloco 4,
  standby até o 1º cliente pagante). Web Push entra na fila quando o dono sentir falta
  no dia a dia — não antes.

## 4) APK em Flutter — recomendação: NÃO agora (STANDBY)

- **O que já temos:** PWA completa — manifest, ícones próprios, service worker v11,
  instala na tela de início (Android e iOS), ícone da CASA no celular, tela cheia,
  atualização automática sem loja.
- **Custo real do APK:** 2ª base de código para manter EM TODA RODADA (cada mudança
  viraria duas); Play Console US$ 25 + revisão da loja + política de loja (distribuir
  APK fora da loja é trabalhoso e desencorajado); push nativo exigiria FCM + servidor.
- **Decisão:** STANDBY, mesmo padrão do WhatsApp (Bloco 4): reabrir a decisão quando um
  cliente pagante EXIGIR presença na Play Store. Até lá, a PWA entrega o essencial do
  app nativo com custo zero e zero fricção de atualização.

## 5) Ordem de construção atualizada (autorização do dono em 16/12)

1. **Rodada docs/31** (prévia da capa + plano→cliente) — PRONTA, aguarda o dono publicar
   2 arquivos e testar (docs/31 §3).
2. **BLOCO 3 — Painel do profissional rico** (SQL 30 + guia docs/33) — extrato de
   comissão do mês + meta com barra de progresso (docs/26 §2.3).
3. **Antes/depois na ficha do cliente** (SQL 31 + Storage, docs/26 §4) — com
   «Trabalhos da casa» na vitrine (A1) e timeline do cliente (A2).
4. **Fidelidade com pontos D1–D5** (SQL 32, docs/26 §3) — aceite do dono dado em 16/12.
5. **M1/M2 tipo de negócio + rótulos** — antes do dono prospectar manicures/salões.

Fonte de mercado (16/12): Booksy (10M+ downloads, lembretes, marketplace), Trinks
(pagamentos integrados), AppBarber (caixa), BarbeiroApp (WhatsApp pago), BestBarbers
(app com a marca da casa, caro) — nossa posição: tudo isso com custo R$ 0 por casa
(comparativos blog Reservio e Agendali, 2026).
