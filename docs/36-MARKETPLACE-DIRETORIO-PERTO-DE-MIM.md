# docs/36 — DIRETÓRIO «PERTO DE MIM»: PLANO DO MARKETPLACE GEO (24/12/2026)

> Decisão do dono (24/12): «deram uma ideia do app virar um "uber" de barbearias,
> manicures, esse universo estético, vamos planejar e deixar em pauta para
> futuramente implementarmos». Autoriza PLANEJAMENTO — **nada é construído
> nesta rodada**. O item estava FORA (docs/26 §7) e agora entra EM PAUTA.

---

## 1) Pesquisa — o que já existe (24/12)

| Plataforma | O que é | Busca por local | Custo para o cliente | Como cobra do profissional |
|---|---|---|---|---|
| **Trinks** (BR) | SaaS de gestão + agendamento, com vitrine «Agende com trinks.com» | Sim (site/app de descoberta) | Grátis | Mensalidade pelo nº de profissionais — 1–2 profissionais R$ 76–110/mês (página oficial de planos); sem comissão |
| **Booksy** (global, forte no BR) | SaaS + app de descoberta (330 mil profissionais) | Sim | Grátis | R$ 99,99/mês + R$ 20 por agenda extra; sem comissão por cliente novo |
| **GetNinjas** (BR) | Marketplace de orçamentos (500+ tipos de serviço) | Por cidade | Grátis | Profissional COMPRA leads (pacotes de moedas) antes de saber se fecha — dor pública entre profissionais |
| **Cortsy** (BR, novo) | Marketplace «sem comissão» de barbearias | Sim («Perto de mim», cidade/bairro) | Grátis («buscar, comparar e agendar é gratuito») | Plano de assinatura para o barbeiro |
| **Barbermap / BarberPro / FindBarber** (BR) | Diretório/mapa de barbearias | Sim (GPS) | Grátis | Planos/vitrine |
| **SheerME** (BR) | Marketplace de bem-estar com agendamento e pagamento online | Sim | Grátis | Comissão no pagamento online |
| **Beleza Marcada** (BR) | SaaS freemium | Não é foco | Grátis | Plano grátis (1 profissional, 50 agendamentos/mês) como gancho |

Fontes: negocios.trinks.com/planos · biz.booksy.com/pt-br/precos · barbeiro.app/alternativas/booksy · cortsy.app/app-para-encontrar-barbearia · getninjas.com.br · monitormercantil.com.br (modelo GetNinjas) · site.barbermap.com.br · mobiletime.com.br (SheerME) · belezamarcada.com

Leitura da pesquisa: o modelo «cliente grátis + profissional paga mensalidade, sem
comissão» é o padrão vencedor do setor (Trinks, Booksy, Cortsy). A dor mais citada
pelos profissionais é o **lead pago** do GetNinjas. E o catálogo dos diretórios é
**estático** — mostra que a casa existe, não que há vaga de verdade hoje.

## 2) O buraco que fica para nós (diferencial competitivo)

1. **Vaga REAL, não catálogo.** Nenhum diretório mostra «hoje às 14:00 tem vaga
   de verdade». Nossa agenda tem conflito zero (RN1) desde o SQL 01 — o
   diretório pode consultar a agenda VIVA de cada casa e oferecer a próxima
   vaga. É o «Uber» de verdade: não mostra carro nenhum, mostra o carro que
   chega em 4 minutos.
2. **Furo de agenda reaproveitado.** Lista de espera (BLOCO 2) já no ar: casa
   cheia no diretório mostra «dia cheio — entrar na lista de espera», nada se
   perde. O concorrente só mostra «lotado».
3. **Sem comissão e sem lead pago.** O profissional assina o SaaS da casa e
   recebe o cliente sem taxa por agendamento — ataque direto à dor GetNinjas
   e ao medo de comissão do SheerME.
4. **App da CASA instalável (PWA).** O diretório é a porta de entrada; o que
   fica no celular do cliente é o app da casa dele (retenção que marketplace
   nenhum dá — eles retêm para a plataforma, nós retemos para o profissional).
5. **Multi-vertical no ADN.** «Tipo de negócio» (M1, SQL 30) já no ar:
   barbearia/salão/manicure/estética filtram o mesmo diretório sem SQL novo.

## 3) Desenho por fases — tudo R$ 0 (quando autorizadas)

- **G1 — GPS da casa (1 rodada: SQL + painel).** Colunas `latitude`/`longitude`
  em `barbearias` + RPC `painel_geo_salvar` (só dono, casa própria). Captura no
  Estabelecimento: mapa Leaflet + tiles OpenStreetMap (R$ 0, sem chave) com pino
  arrastável; sem geocoding pago — o dono acha o endereço no mapa e marca o pino
  (busca por endereço via Nominatim fica como opcional de conveniência, uso justo).
- **G2 — Página «Perto de mim» (1 rodada: SQL + descobrir.html).** Página pública
  nova: botão «usar minha localização» (HTML5 Geolocation, consentimento explícito)
  com fallback «digitar bairro/cidade»; RPC anon `descobrir_casas(lat, lng, raio_km)`
  calcula distância por **Haversine em SQL puro** (sem PostGIS) e ordena por
  proximidade; card = logo/capa, tipo de negócio, distância em km, botão que abre a
  vitrine da casa (que já existe e é completa).
- **G3 — Aberto agora + vaga real (1 rodada).** Filtros (tipo de negócio, raio) e,
  no card, «aberto agora» + a próxima vaga REAL consultada nas RPCs de agenda já
  existentes + «dia cheio — lista de espera» quando lotado. É aqui que o diretório
  vira «Uber» de verdade.
- **G4 — Cadastro self-service + opt-in (rodada de crescimento).** A casa entra
  sozinha no diretório; interruptor «aparecer no diretório» é OPT-IN (a casa
  escolhe ser encontrada); curadoria simples (casa ativa, com logo e horários
  preenchidos). É a fase de crescer a base de casas.

## 4) LGPD e privacidade (regra desde o G2)

- A posição do cliente é **opt-in** (ele toca no botão de localização) e fica
  **só em memória na consulta** — nada é armazenado, nada é perfilado.
- A casa só aparece no diretório se ela MESMA ligar o interruptor (opt-in da casa).
- Sem avaliação pública na vitrine (continua FORA — docs/26 §7); reputação segue
  pelos canais que o dono aprovar no futuro.

## 5) Monetização futura (decisão já ensaiada)

- Cliente: **100% grátis, para sempre** — é o lado que precisa de massa.
- Casa: continua o modelo SaaS (mensalidade da casa quando fechar cliente pagante);
  **sem comissão por agendamento e sem lead pago** — o diretório é o motor de
  AQUISIÇÃO de casas, não uma fonte de taxa por agendamento.
- Possibilidades FUTURAS (não decididas): plano de destaque na busca, vitrine
  patrocinada por bairro — só depois de massa comprovada.

## 6) Decisões em aberto (para o dono, quando chegar a hora)

1. **Quando construir?** Sugestão registrada: DEPOIS dos testes §3 das rodadas
   no ar e do M3 og:/M4/M5 — o og: faz o link das casas sair bonito no WhatsApp,
   que será a porta do diretório.
2. **Opt-in da casa** para aparecer no diretório (sugestão: sim).
3. **Domínio/diretório** próprio ou subpágina do site atual (liga com o M5).
4. Nome público do diretório (sugestões: «DagiPerto», «Perto de mim» — decidir
   na hora de construir).

## 7) Status

EM PAUTA — planejado, NADA construído. Nenhum SQL novo, nenhuma tela nova nesta
rodada. A fila continua: testes §3 (docs/33, 34, 35) → M3 og:/M4/M5 → G1 → G2 →
G3 → G4.
