# docs/39 — ADMIN 2.0 + ONBOARDING + OG NO WHATSAPP + INSTALAR APP + PILOTO (28/12/2026)

> Aprovação do dono (28/12): «admin 2.0 pode implementar» · onboarding · M3 ·
> botão instalar app · medir o piloto · «deixar fazer o cadastro de um novo
> estabelecimento sem WhatsApp para o estabelecimento testar as funcionalidades».
> «Perto de mim» fica para depois (mantido em pauta, docs/36).
> **SQL 34 novo** (`supabase/34-admin-2-onboarding-metricas.sql`) · **1 arquivo novo**
> no deploy (`middleware.js`) · sw cache **`dagi-v16`**.

---

## §1 — O que mudou

1. **Admin 2.0 (SQL 34 + `admin.html`):**
   - **Novo estabelecimento** ganha **Tipo de negócio** (barbearia/salão/manicure/
     estética) e o **WhatsApp vira OPCIONAL** — deixe em branco para a casa testar
     todas as funcionalidades sem WhatsApp (o botão de WhatsApp some do site e do
     comprovante; nada quebra). Com WhatsApp preenchido, o número é normalizado com
     DDI 55.
   - **Ficha do parceiro** (botão «Ficha» em cada card): mostra dados, contrato,
     **checklist de ativação**, **métricas do piloto** e ações:
     **editar dados** (nome, tipo, WhatsApp opcional, endereço, Instagram, Facebook,
     cor, mensagem), **redefinir a senha do dono** (gera nova, aparece uma vez, não
     fica salva; log nunca guarda a senha), **bloquear/liberar acesso**,
     **contrato/validade** e atalho para a **WhatsApp API** da casa.
   - **Lista de estabelecimentos** mostra o tipo e a **ativação X/6** de cada casa.
   - O slug (`/b/<slug>`) continua fixo depois de criado.
2. **Onboarding (SQL 34 + `painel.html`):** card **«Deixe sua casa pronta»** no topo
   da agenda do dono com barra de progresso e 6 passos clicáveis:
   serviço · equipe · quem atende cada serviço · escala/horários do profissional ·
   horário de funcionamento da casa · logo ou capa. **Não exige WhatsApp.** Ao
   completar 6/6 o card some sozinho. O admin vê o mesmo checklist na ficha.
   Degrada em silêncio enquanto o SQL 34 não estiver rodado.
3. **M3 — link bonito no WhatsApp (`middleware.js`):** em `/b/<slug>`, o Edge
   Middleware da Vercel injeta `title`, `description`, Open Graph e Twitter Card
   (nome da casa, tipo, endereço e capa/logo) no HTML entregue — o WhatsApp lê o HTML
   cru sem executar JavaScript. Usa só a URL + anon key públicas (já em
   `config.js`); se o Supabase falhar, entrega a página normal. Sem custo.
4. **Botão «Instalar app da casa» (`barbearia.html`):** aparece na home quando o
   navegador oferece a instalação (PWA); chama a instalação nativa, some ao aceitar
   e não aparece se o app já está instalado. No iPhone o navegador não dispara a
   oferta — o botão fica oculto (instalação por Compartilhar → Adicionar à Tela de
   Início continua funcionando).
5. **Medir o piloto (SQL 34 + ficha do admin):** cartões dos últimos 30 dias —
   recebido no caixa (sem estornos, RN2), atendidos, taxa de presença, faltas,
   ticket médio, clientes atendidos; linha com horários ocorridos, cancelados,
   clientes recorrentes (90 dias), novos (30 dias) e total do cadastro; botão
   **Copiar resumo do piloto** (texto pronto para estudo de caso).
6. **PWA:** `sw.js` cache **`dagi-v16`**.

### Validação
- **SQL 34 em Postgres real 17.5** (suíte local, 66/66): privilégios (anon sem
  execução; authenticated com; helper interno fechado), criação sem WhatsApp,
  normalização 55, tipo de negócio, recusas (nome, WhatsApp curto, tipo, cor, slug/
  e-mail em uso), atualização da ficha + log, redefinição de senha (bcrypt válido,
  senha fora do log), ficha sem `api_key`, onboarding 1/6 → 6/6, métricas do piloto
  (30 dias: ocorridos, atendidos, faltas, cancelados, presença 67%, receita sem
  estorno, ticket, clientes atendidos/recorrentes/novos), `painel_onboarding`
  (dono / funcionário recusado / sem login recusado), idempotência.
- **Navegador real (Chromium 390px, contra o `web/` local): 33/33** — login do
  admin e do painel sem erros; criação envia `p_whatsapp: ""` e `p_tipo_negocio`;
  ficha renderiza onboarding + piloto + ações; folha de redefinir senha gera senha
  forte; card de onboarding no painel (2/6, 4 pendentes clicáveis, some em 6/6);
  site real renderiza; botão instalar aparece com `beforeinstallprompt`, chama
  `prompt()` e some; casa sem WhatsApp esconde o botão de WhatsApp do topo e o
  «Avisar por WhatsApp» do comprovante.
- **Middleware** (Node, 15 checagens): tags OG dentro do `<head>`, título/URL/imagem
  corretos, `?ag=token` preservado, escape de HTML (nome malicioso), fallback para a
  página original quando a casa não existe ou o Supabase falha.
- **Sintaxe:** `node --check` nos blocos JS das 3 telas + `middleware.js` + `sw.js`.

---

## §2 — Publicar (nesta ordem)

1. **SQL Editor do Supabase:** rodar **`supabase/34-admin-2-onboarding-metricas.sql`**
   inteiro (idempotente; pode rodar de novo). Ele:
   - cria o helper de onboarding, `painel_onboarding()`,
   - atualiza `admin_listar_estabelecimentos()`,
   - troca `admin_criar_estabelecimento` pela versão de 14 args (WhatsApp opcional +
     tipo de negócio),
   - cria `admin_atualizar_estabelecimento`, `admin_redefinir_senha_dono` e
     `admin_ficha_estabelecimento`.
2. **GitHub (repositório de publicação, arquivos na RAIZ):** subir **5 arquivos**:
   - `painel.html` (atualizado)
   - `barbearia.html` (atualizado)
   - `admin.html` (atualizado)
   - `sw.js` (cache `dagi-v16`)
   - **`middleware.js` (NOVO — criar o arquivo na raiz do repo; fica ao lado dos
     outros; o `vercel.json` NÃO muda)**
3. Aguardar a Vercel publicar (~1 min). Se algo falhar na Vercel, o deploy anterior
   segue no ar — nada cai.

> **Por que o SQL vem antes:** o `admin.html` novo chama as funções do SQL 34
> (inclusive a criação com `p_tipo_negocio`). Rodar o SQL primeiro não afeta as
> telas antigas (as funções antigas continuam iguais ou compatíveis).

---

## §3 — Testes de celular (marque ao fazer)

1. **Admin** (`/admin`): aba Estabelecimentos → botão **Ficha** numa casa → conferir
   checklist de ativação, cartões do piloto e dados preenchidos.
2. Ficha → mudar algo (ex.: cor ou tipo) → **Salvar dados** → reabrir a ficha e
   confirmar. Lista atualiza.
3. **Novo estabelecimento** de teste **SEM WhatsApp** (deixar o campo em branco) →
   criar → abrir `/b/<slug>` no celular → a home abre sem botão de WhatsApp; agendar
   um horário funciona; no comprovante o botão «Avisar por WhatsApp» não aparece.
   O painel dele (`/painel`) abre e mostra o card **«Deixe sua casa pronta»**.
4. No painel dessa casa de teste: completar os 6 passos (serviço, equipe, vínculos,
   escala, horário da casa, logo/capa) → o card some ao voltar para a agenda.
5. **Redefinir senha do dono** (na Ficha): gerar/confirmar → copiar a senha mostrada
   → sair do painel e entrar com a senha nova (a antiga não entra mais).
6. **Bloquear/Liberar acesso** pela Ficha: bloquear → abrir o site da casa (agenda
   fechada) → liberar → site volta.
7. **Link no WhatsApp (M3):** no WhatsApp, colar `https://dagimarquei.vercel.app/b/<slug>`
   e aguardar o preview → deve mostrar **nome da casa + tipo/endereço + capa/logo**.
   (Se o preview demorar, é cache do WhatsApp; testar com a casa de teste nova.)
8. **Instalar app:** abrir o site da casa no Chrome Android → aparece **«Instalar app
   da casa»** na home → tocar → instalar → abrir pelo ícone (o botão não aparece mais).
9. **Piloto:** no admin, Ficha da casa com movimento → conferir números dos últimos
   30 dias → **Copiar resumo do piloto** → colar num bloco de notas.

---

## §4 — Problemas rápidos

- **Admin: «A ficha precisa do SQL 34»** → rode o `34-admin-2-onboarding-metricas.sql`
  no SQL Editor e recarregue.
- **Criar estabelecimento dá erro de função (PGRST202)** → o SQL 34 ainda não foi
  rodado (ou foi rodado só em parte): rode o arquivo inteiro.
- **Onboarding não aparece no painel** → é esperado antes do SQL 34 ou quando os 6
  itens já estão completos.
- **Preview do WhatsApp não mudou** → confirme se `middleware.js` subiu para a RAIZ
  do repositório do deploy e se o deploy mais recente da Vercel está Ready; o
  WhatsApp guarda cache do preview por algum tempo (teste com outra URL/casa).
- **Botão instalar não aparece no iPhone** → comportamento do Safari (use
  Compartilhar → Adicionar à Tela de Início); o botão só aparece onde o navegador
  oferece a instalação.
- **Número de WhatsApp salvo sem 55** em casa antiga → a ficha/edição normaliza ao
  salvar novamente (10–11 dígitos ganham 55).
