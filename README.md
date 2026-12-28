# DagiMarquei — MVP (construção)

Código do MVP do DagiMarquei, construído conforme o **Registro Oficial** (Blocos 1–3 aprovados,
modelo de dados aprovado) e a **ordem de construção** abaixo.

## Estrutura

```
dagimarquei-mvp/
├── supabase/
│   ├── 01-schema.sql            ← fundação do banco (14 tabelas + RLS + trava anti-conflito)
│   ├── 02-seed-demo.sql         ← dados de demonstração (Navalha Nobre)
│   ├── 03-funcoes-cliente.sql   ← Fase 2: horários livres + criação de agendamento (RN1)
│   ├── 04-ajuste-fuso-demo.sql  ← correção do fuso dos dados demo (rodar após o 03)
│   ├── 05-funcoes-painel.sql    ← Fase 3: ações do dono (atendimento, pagamento, cancelar/restaurar)
│   ├── 06-reforco-seguranca.sql ← Fase 3: fecha 2 furos (execução anônima + auto-vínculo de dono)
│   ├── 07-funcoes-painel-agendar.sql ← Fase 3 parte 2a: dono cria agendamento pelo painel (mesmo motor RN1)
│   ├── 08-consertar-login-dono.sql  ← confirma e-mail/senha do dono de teste + vínculo (login do painel)
│   ├── 09-admin-plataforma.sql      ← Fase 5 etapa A: modo "Deus" (admins, contratos, trava, proteção)
│   ├── 10-criar-acesso-admin.sql    ← cria o acesso do admin da plataforma (2FA é na tela)
│   ├── 11-funcoes-painel-caixa.sql  ← Fase 3 parte 3: CAIXA — estorno, despesas, comissões, fechamento do dia
│   ├── 12-funcoes-profissional-pin.sql ← Fase 4A: acesso do profissional por PIN + papel funcionario + RLS mínimo
│   ├── 13-funcoes-cliente-link.sql  ← Fase 4B: link do cliente ganha CONSULTAR · CANCELAR · REMARCAR
│   ├── 14-funcoes-cliente-lista.sql ← Fase 4C: MEUS AGENDAMENTOS por WhatsApp (próximos + histórico sem valores, sem token)
│   ├── 15-funcoes-funcionario-convite.sql ← Fase 4F: CONVITE — dono gera link, funcionário cria o próprio PIN (24h, uso único)
│   ├── 16-admin-mfa-interruptor.sql ← Fase 5A: interruptor do 2FA do admin (mfa_exigido='false' enquanto as rotas MFA estão 404)
│   ├── 17-funcoes-admin-financeiro.sql ← Fase 5C: FINANCEIRO do admin — mensalidades, cobranças do mês, resumo por parceiro
│   ├── 18-funcoes-painel-relatorios.sql ← Fase 5C: RELATÓRIOS do parceiro — mês navegável (cards, formas, serviços, comissões, clientes)
│   ├── 19-funcoes-painel-avisos.sql ← Fase AVISOS: sino do parceiro — gatilho no histórico do cliente + RPCs + consulta do cliente com inicio/fuso
│   ├── 22-batimento-diario.sql ← Cap. 10: RPC demo_batimento_diario (keep-alive idempotente na casa de teste, origem 'sistema') — guia docs/19
│   ├── 23-estoque-pdv.sql ← Módulo 1: produtos + movimentações + pdv_vendas/itens + RLS + interruptor caixa-funcionário + pdv_finalizar_venda transacional + caixa do dia somando o PDV
│   ├── 24-whatsapp-config.sql ← Bloco 4 (estrutura): whatsapp_configs 1-número-por-casa + RPCs admin listar/salvar/testar + gancho interno do Módulo 2 — guia docs/21
│   ├── 25-assinaturas.sql      ← Módulo 3: planos + assinaturas (1 ativa por cliente, índice parcial) + créditos com janela + usos + mensalidade no caixa + integrações transacionais — guia docs/22
│   ├── 26-financeiro-consolidado.sql ← Fase FINANCEIRO CONSOLIDADO: RPC painel_financeiro_consolidado (mês + 6 últimos + ano, só parceiro) — guia docs/23
│   ├── 27-identidade-catalogo.sql ← Fase IDENTIDADE & CATÁLOGO: barbearias.capa_url + servicos.foto_url + galeria_fotos + bucket 'galeria' + RPCs só-dono — guia docs/24
│   ├── 28-sinal-agendamento.sql ← Bloco 1: sinal (anti no-show) — colunas + trigger nasce-confirmado + RPC do cliente pelo link + config de prazos — guia docs/27
│   ├── 29-lista-espera.sql      ← Bloco 2: lista de espera SEM WhatsApp — tabela por dia + RPC do site + chamar/atendido/fora/voltar/mover + teto de 30 — guia docs/28
│   ├── 20-funcoes-estabelecimento.sql ← Fase ESTABELECIMENTO: salvar dados da casa + bucket 'logos' com pasta por casa
│   ├── 21-consertar-acesso.sql  ← Fase LOGIN: «Consertar acesso» — confirma e-mail, troca senha e religa o vínculo (edite 3 linhas e rode)
│   └── 99-limpar-testes.sql     ← remove os agendamentos de teste dos testes (opcional)
├── web/                         ← o PWA (app do cliente + painel)
│   ├── manifest.json            ← Fase PWA: faz o site virar APP instalável (ícone D dourado, standalone)
│   ├── sw.js                    ← Fase PWA: service worker mínimo — rede primeiro, nunca serve tela velha
│   ├── icon-192.png / icon-512.png / icon-maskable-*.png / apple-touch-icon.png ← ícones do app
│   ├── barbearia.html           ← Fase 2+4B+4C+AVISOS+PWA+VOLTAR+CATÁLOGO+LISTA: app do cliente — vitrine + agendamento + link (?ag=) + Meus agendamentos + calendário (.ics) + Avisar no WhatsApp + topo/rodapé com safe-area + Voltar do celular + logo e capa no topo + fotos nos serviços + GALERIA em tela cheia + «Lotado? Entrar na lista de espera»
│   ├── painel.html              ← Fase 3+4A+4D+4F+5C+AVISOS+LOGIN+PWA+VOLTAR+ESTOQUE+CATÁLOGO+SINAL+LISTA: painel — topo clicável (Configuração com LOGO + CAPA + prazos do sinal) + SINO (avisos + estoque + fila no cancelamento) + agenda (pílulas do sinal + card da LISTA DE ESPERA) /cadastros (PRODUTOS + PLANOS + GALERIA)/caixa (com PDV «+ Nova venda»)/RELATÓRIOS (+ Financeiro consolidado) + PIN/convite + inatividade + «Esqueci minha senha» + X no cabeçalho de TODAS as folhas + «‹ Voltar à agenda» + Voltar do celular + folha nunca reabre sozinha
│   ├── admin.html               ← Fase 5+PWA+VOLTAR+WHATSAPP: tela do admin da plataforma (login + Financeiro + contratos + ABA WhatsApp API por casa + log) + X/Fechar em todas as folhas + Voltar do celular + «Voltar para o login» na tela do 2FA
│   ├── config.js                ← JÁ PREENCHIDO com o projeto real
│   ├── config.example.js        ← modelo para referência
│   └── vercel.json              ← rota /b/<slug> + /admin (endereço por barbearia — D2.3)
├── docs/
│   ├── 01-COMO-CONFIGURAR-SUPABASE.md  ← guia passo a passo (15 min) ✅ executado
│   ├── 02-FASE2-MOTOR-CLIENTE.md       ← guia da Fase 2 parte 1 (2 min) ✅ executado
│   ├── 03-FASE2-PARTE2-CLIENTE.md      ← guia da página do cliente: testar e publicar (5 min)
│   ├── 04-FASE3-PARTE1-PAINEL.md       ← guia da Fase 3 parte 1: funções + tela do painel (3 min) ✅ executado
│   ├── 05-FASE3-PARTE2A-NOVO-AGENDAMENTO.md ← guia da parte 2a: dono marca pelo painel (2 min) ✅ executado
│   ├── 06-FASE3-PARTE2B-CADASTROS.md   ← guia da parte 2b: cadastros pelo painel — NADA para rodar no Supabase
│   ├── 07-CHECKLIST-PUBLICAR-E-TESTAR.md ← checklist do dono: publicar na Vercel, testar app+painel, ligar o subdomínio
│   ├── 08-FASE5-ADMIN-PLATAFORMA.md    ← guia do admin da plataforma: SQL 09+10, 2FA, primeiro acesso
│   ├── 09-FASE3-PARTE3-CAIXA.md        ← guia do caixa: SQL 11 + aba Caixa + teste no celular
│   ├── 10-FASE4-PARTE4A-PROFISSIONAL.md ← guia da 4A: SQL 12 + PIN na Equipe + login do profissional
│   ├── 11-FASE4-PARTE4B-LINK-CLIENTE.md ← guia da 4B: SQL 13 + link do cliente (consultar/cancelar/remarcar)
│   ├── 12-FASE4C-MEUS-AGENDAMENTOS.md   ← guia da 4C: SQL 14 + botão Meus agendamentos (lista + histórico)
│   ├── 13-SEGURANCA-PAINEL-LOGOUT.md    ← guia da 4D: painel desloga por inatividade (15 min) e sessão máxima (24h)
│   ├── 14-FASE4F-CONVITE-FUNCIONARIO.md ← guia da 4F: SQL 15 + botão Gerar convite na Equipe + pessoa cria o próprio PIN
│   ├── 15-FASE5C-FINANCEIRO-ADMIN-RELATORIOS.md ← guia da 5C: SQLs 17+18 + aba Financeiro no admin + Relatórios no painel
│   ├── 16-FASE-AVISOS-E-ESTABELECIMENTO.md ← guia da fase nova: SQLs 19+20 + sino no painel + topo clicável (configuração) + calendário/WhatsApp no site
│   ├── 19-BATIMENTO-DIARIO-MONITORAMENTO.md ← guia Cap. 10: SQL 22 + cron-job.org + UptimeRobot (R$ 0 — o projeto não pausa mais)
│   ├── 20-FASE-ESTOQUE-PDV.md ← guia do Módulo 1: SQL 23 + PDV no Caixa + aba Produtos + sino de estoque mínimo + interruptor
│   ├── 21-WHATSAPP-ESTRUTURA.md ← guia do Bloco 4 (estrutura): SQL 24 + aba WhatsApp API no admin (1 número por estabelecimento, R$ 0 — nada é enviado ainda)
│   ├── 22-FASE-ASSINATURAS.md  ← guia do Módulo 3: SQL 25 + aba Planos + assinar na ficha do cliente + cobrança manual + testes §5
│   ├── 23-FASE-FINANCEIRO-CONSOLIDADO.md ← guia do consolidado: SQL 26 + guia «Financeiro consolidado» dentro de Relatórios + testes §3
│   ├── 24-FASE-IDENTIDADE-CATALOGO.md ← guia da fase nova: SQL 27 + capa/foto/galeria no painel + site com logo/capa/fotos/Galeria + testes §3
│   ├── 25-ROADMAP-MELHORIAS-DIFERENCIAIS.md ← pesquisa de mercado 13/12: concorrência, dor nº 1 (faltas), onde já estamos e fila sugerida
│   ├── 26-FILA-APROVADA-SUGESTOES-DIFERENCIAIS.md ← decisão da fila 14/12 (sinal, lista de espera, painel profissional, antes/depois) + proposta de fidelidade + 10 sugestões gerais
│   ├── 27-SINAL-AGENDAMENTO.md ← guia do Bloco 1: SQL 28 + publicar painel/barbearia/sw v8 + cartaz no link + testes §3
│   ├── 28-LISTA-ESPERA.md ← guia do Bloco 2: SQL 29 + fila por dia no painel + «Entrar na lista» no site + testes §3
│   ├── 29-MIDIA-E-VINCULOS.md ← guia da rodada mídia: upload refeito + Ver galeria no site + cliente na venda/na assinatura + testes §3
│   ├── 30-NAVEGABILIDADE.md ← guia da rodada navegabilidade: «Voltar» em destaque + appbar dizendo onde você está + publicar painel/sw v10 + testes §3
│   ├── 17-FASE-PWA-LOGIN-UI.md   ← guia da fase PWA: publicar + configurar o link «Esqueci» no Supabase + testes no celular + SQL 21 «Consertar acesso»
│   └── 18-FASE-VOLTAR-PADRONIZACAO.md ← guia da fase voltar: X em todas as folhas + «‹ Voltar à agenda» + Voltar do celular + testes no celular
└── README.md
```

## Ordem de construção (aprovada no Registro Oficial)

| Fase | O que é | Status |
|---|---|---|
| 1. Fundação do banco | Schema + RLS + trava anti-conflito + seed Navalha Nobre + guia Supabase | ✅ **No ar** — executado no Supabase real do projeto (11/11/2026), diagnóstico 9/9 |
| 2. App do cliente (PWA) | Vitrine lendo dados reais, serviços/profissionais, fluxo de agendamento com horários reais, criação de agendamento + link seguro | ✅ **Concluída e validada** (11/11/2026): motor validado em 27 verificações de API + fluxo completo testado em navegador real (reserva criada, folga respeitada, conflito recusado) |
| 3. Painel do dono | Login (e-mail+senha), agenda real, novo agendamento, serviços, equipe, escalas/bloqueios, clientes, atendimentos, pagamentos, despesas, histórico | ✅ **Concluída** — partes 1, 2a, 2b e 3 (CAIXA) entregues e **no ar** (SQL 11 rodado e 4 funções confirmadas no servidor em 18/11; painel.html do caixa publicado, MD5 conferido). Teste do dono em andamento |
| 4. Funcionários + link do cliente | 4A: login por PIN + papel funcionário (só o dele; 1-C “Ocupado” sem nomes; caixa/cadastros recusados no servidor e na RLS). 4B: link do cliente com consultar/cancelar/remarcar. 4C: Meus agendamentos por WhatsApp (lista + histórico, sem token). 4D: painel desloga por inatividade. 4F: convite — o funcionário cria o próprio PIN pelo link | ✅ **4A, 4B, 4C, 4D e 4F NO AR** (SQLs 12–15 rodados; sonda 17/17 em 20/11 confirmou banco + painel.html 4D+4F por MD5; falta o teste no celular docs/14 §3) · 🅿️ **4E (edições na lista) postergada** pelo dono — só apresentação por enquanto |
| 5. Consolidação | Piloto no subdomínio da marca, política de privacidade (LGPD), modo “Deus” (etapas B/C) | ✅ **Etapa C + Fase AVISOS/ESTABELECIMENTO NO AR (20/11, sonda 27/27): FINANCEIRO + RELATÓRIOS + sino do parceiro + configuração do estabelecimento (logo/nome/WhatsApp/endereço/e-mail/senha) + calendário e WhatsApp no site** · 🔨 **Fase PWA + LOGIN + UI construída (23/11): «Esqueci minha senha» + SQL 21 «Consertar acesso» + app instalável com ícone próprio + topo/rodapé respeitando relógio e barra de gestos + visual moderno** — aguardando o dono publicar `web/` + configurar o Redirect URL (guia docs/17) · 🔨 **Fase VOLTAR construída (04/12, E2E 22/22): X em todas as folhas + «‹ Voltar à agenda» + Voltar do celular nos 3 acessos + 2FA com volta ao login + conserto da folha que reabria sozinha** (guia docs/18) · Etapa A no ar (2FA em STANDBY) · Piloto no subdomínio e LGPD na fila |

| M3. Assinaturas (Planejamento cap. 6) | Planos com itens por período + assinatura atrelada ao cadastro (1 ativa por cliente) + crédito com janela que não acumula + consumo ao marcar (item a R$ 0 no caixa) + mensalidade cobrada manualmente com sino | 🔨 **CONSTRUÍDO 12/12** (SQL 25 + aba Planos + ficha do cliente com assinar/cobrar/cancelar + selo no novo agendamento + mensalidade no Caixa + sino de renovações — validação local 110/110, E2E UI 10/10) — **NO AR (sonda 12/12: SQL 25 vivo + painel v5 publicado)** · Módulo 4 (preço por dia) na fila |
| FINANCEIRO CONSOLIDADO (pedido do dono 12/12) | O dinheiro da casa em 1 tela, dentro de Relatórios: cards Entradas/Despesas/Comissões/**Saldo** do mês navegável + composição das entradas (agenda × PDV × mensalidades) + gráfico dos últimos 6 meses + resumo do ano (12 meses + totais) + formas + categorias | ✅ **NO AR (sonda 13/12: SQL 26 vivo + painel v6 publicado e igual ao pacote)** — falta o teste no celular `docs/23 §3` |
| IDENTIDADE & CATÁLOGO (pedido do dono 13/12) | Logo e **CAPA** (fundo do topo do site) na Configuração + **foto por serviço** + **GALERIA do site** (legenda, ordem, ocultar) com lightbox — no site: logo no topo, capa como fundo, fotos na vitrine, galeria em tela cheia | ✅ **NO AR 14/12** (SQL 27 rodado + telas v7 publicadas — sonda `scripts/sonda_fase_catalogo.py` 8/8) — teste de celular `docs/24 §3` reaberto em 15/12 após «Failed to fetch» (foi a janela de manutenção; upload refeito — docs/29) |

O **Bloco 4 (WhatsApp)** entra como bloco de decisão próprio, na fila após as Fases 1–3 (ou antes, se você priorizar).

## Validação da Fase 2 (feita na API e no navegador reais)

**27 verificações — todas passaram.** Destaques:

- RLS em produção: a chave pública lê barbearia/serviços/profissionais/vínculos (15/15) e **não lê** clientes nem agendamentos.
- `calcular_horarios_livres`: grade de 15 min, primeira vaga respeita a escala de cada profissional (Lucas 10:00), folga da Camila filtrada (só sobram as bordas do dia), domingo = `fechado`, Camila na terça = `fora_da_escala`, janela de 30 dias e datas passadas recusadas, slug inexistente recusado.
- `criar_agendamento_publico`: cria com token de 192 bits e link `/b/navalha-nobre?ag=…`; **mesmo horário duas vezes = `horario_ocupado`**; sobreposição parcial (09:15) recusada; **horário colado (09:00–09:30 e 09:30–10:00) aceito**; grade recalcula na hora (primeira vaga vira 10:00).
- Dados inválidos recusados com o código certo: telefone curto, nome curto, serviço/profissional inexistente, horário que passaria do fechamento, horário no passado.
- **Navegador real (Android-size):** fluxo completo serviço → profissional → data → hora → dados → confirmação funcionou de ponta a ponta contra o Supabase real, incluindo máscara de telefone, folga filtrada na grade e tela de sucesso com comprovante.

## Próximo passo (dono do projeto)

**Guia consolidado com tudo na ordem: `docs/07-CHECKLIST-PUBLICAR-E-TESTAR.md`** (publicar na Vercel → testar app e painel → ligar `dagimarquei.dagivita.com.br`).

1. **Testar tudo pelo painel com o SEU login** (5 min, guia `docs/06`): botão de cadastros na barra superior → criar/editar/excluir serviço → equipe com os serviços de cada um → escala semanal + folga/bloqueio → clientes (e "Marcar horário" pré-preenchido). A parte 2b **não exige nada no Supabase**.
2. **Fase 4 construída (4A + 4B) — validada 68/68:** guias `docs/10-FASE4-PARTE4A-PROFISSIONAL.md` (SQL 12 + PIN na Equipe + aba Profissional no login) e `docs/11-FASE4-PARTE4B-LINK-CLIENTE.md` (SQL 13 + link do cliente). Publicar `painel.html` E `barbearia.html` no GitHub.
3. **Fase 4C NO AR — SQL 14 rodado e validado (sonda 9/9):** teste no celular em `docs/12-FASE4C-MEUS-AGENDAMENTOS.md` §3.
4. **Fase 4F construída — validada 38/38:** guia `docs/14-FASE4F-CONVITE-FUNCIONARIO.md` (SQL 15 + publicar `painel.html` — o mesmo arquivo traz a 4D).
5. **Admin sem 2FA por enquanto (SQL 16):** guia `docs/08-FASE5-ADMIN-PLATAFORMA.md` — seção "UPDATE 20/11" (rodar SQL 16 + publicar admin.html; religar com 1 linha quando o suporte consertar).
6. **Fase 5C NO AR (20/11, sonda 17/17):** teste em `docs/15-FASE5C-FINANCEIRO-ADMIN-RELATORIOS.md` §3 — mensalidade/cobranças no admin + Relatórios no painel (só parceiro).
7. **Fase AVISOS + ESTABELECIMENTO NO AR (20/11, sonda 27/27):** teste no celular em `docs/16-FASE-AVISOS-E-ESTABELECIMENTO.md` §3 (sino, configuração, calendário, WhatsApp).
8. **Fase PWA + LOGIN + UI construída (23/11):** guia `docs/17-FASE-PWA-LOGIN-UI.md` — copiar TODOS os arquivos de `web/` para o GitHub (7 novos, incl. manifest e ícones) + configuração única no Supabase (Redirect URL) + testes §3; se algum login travar, SQL 21 «Consertar acesso» (§4 do guia).
9. **Fase VOLTAR construída (04/12, E2E 22/22):** guia `docs/18-FASE-VOLTAR-PADRONIZACAO.md` — copiar `painel.html` + `barbearia.html` + `admin.html` + `sw.js` para o GitHub (nada no Supabase) e testar §3 no celular.
10. **Caixa (Fase 3 parte 3) está NO AR** — guia `docs/09-FASE3-PARTE3-CAIXA.md` (só falta o teste no celular).
11. **Fase 0 (UX) NO AR (11/12, MD5 4/4 = pacote):** as telas docs/17 + docs/18 estão publicadas — faltam os testes de celular dos checklists §3 (docs/15, docs/16, docs/17, docs/18).
12. **Rodada 11/12 construída — Cap. 10 + Módulo 1 (validação local 61/61 + E2E 16/16):** (a) rodar `supabase/22-batimento-diario.sql` e `supabase/23-estoque-pdv.sql`; (b) publicar `painel.html` + `sw.js` (cache v3); (c) guia `docs/19-BATIMENTO-DIARIO-MONITORAMENTO.md` — cron-job.org + UptimeRobot (R$ 0, para o projeto não pausar); (d) testar `docs/20-FASE-ESTOQUE-PDV.md` §3 no celular; (e) avisar para eu rodar `scripts/sonda_estoque.py` e registrar NO AR.
13. **WhatsApp — estrutura por casa construída (11/12, validação local 49/49):** (a) rodar `supabase/24-whatsapp-config.sql`; (b) publicar `admin.html` (+ `sw.js` cache v4); (c) configurar cada casa na aba «WhatsApp API» do admin — guia `docs/21-WHATSAPP-ESTRUTURA.md` §2-3; o envio continua parado até autorização (custo zero por enquanto).
14. **Módulo 3 (Assinaturas) NO AR (sonda 12/12):** testes de celular em `docs/22-FASE-ASSINATURAS.md` §5 (criar plano, assinar cliente, cobrar mensalidade, consumir crédito no agendamento).
15. **Financeiro consolidado NO AR (sonda 13/12: SQL 26 vivo + painel v6 publicado):** teste no celular — Relatórios → guia «Financeiro consolidado» (guia `docs/23-FASE-FINANCEIRO-CONSOLIDADO.md` §3).
16. **WhatsApp estrutura NO AR (sonda 13/12: SQL 24 vivo + admin.html publicado) — envio em STANDBY por decisão do dono (13/12).** O monitor «DagiMarquei Banco» no UptimeRobot continua pendente (guia docs/19 §4).
17. **Fase IDENTIDADE & CATÁLOGO NO AR (14/12 — SQL 27 rodado e telas v7 publicadas; sonda `scripts/sonda_fase_catalogo.py` 8/8, incl. re-sonda do `excluir` com parâmetro):** faltam os testes de celular — guia `docs/24-FASE-IDENTIDADE-CATALOGO.md` §3 (capa na Configuração, foto no serviço, Galeria em Cadastros, site com capa/fotos/galeria).
18. **Rodada 14/12 — fila decidida (docs/26) + BLOCO 1 Sinal NO AR** (SQL 28 CORRIGIDO rodado + telas v8 publicadas — sonda `scripts/sonda_sinal.py` + extra `sonda_sinal_extra.py` tudo verde: colunas 200 com padrões 120/30, RPC do cliente viva com guardas provadas, régua 401 OK, MD5 = pacote, marcas 10/10, `dagi-v8`): falta o teste `docs/27-SINAL-AGENDAMENTO.md` §3 no celular (pílulas + card «sinal», prazos na Configuração, cartaz no link-comprovante).
19. **Rodada 14/12 — BLOCO 2 Lista de espera construído (sem WhatsApp, R$ 0; guia docs/28):** (a) rodar `supabase/29-lista-espera.sql`; (b) publicar `painel.html` + `barbearia.html` + `sw.js` (cache **v9**); (c) testar `docs/28-LISTA-ESPERA.md` §3 no celular (fila do dia lotado no site, card da fila + sino no cancelamento + «Anotar na fila» no painel); (d) avisar para eu rodar `scripts/sonda_lista.py` e registrar NO AR.
20. **Rodada 15/12 — mídia REFEITA + vínculos (pedido do dono; guia docs/29; nada no Supabase — só publicar):** diagnóstico do «Failed to fetch» = janela de manutenção do Supabase (teste 11:52 dentro de 11:15–12:15; sonda `scripts/sonda_midia.py` provou buckets/upload/RPCs de pé); upload de logo/capa/foto/galeria refeito (compactação no celular 1600px, renovação de sessão, retry de rede, mensagem «Sem internet agora…»); site com botão «Ver galeria» + descrição sob cada foto; Nova venda com cliente do cadastro ou venda informal (cliente escolhido vence o atendimento); plano assina cliente do cadastro ali mesmo (FK NOT NULL já garantia no banco). E2E UI **20/20** (`scripts/teste_midia_vinculos_ui.js`) + estática **30/30**. (a) rodar o SQL 29 se ainda não rodou (docs/28 §1); (b) publicar `painel.html` + `barbearia.html` + `sw.js` (cache **v9**); (c) testar `docs/29-MIDIA-E-VINCULOS.md` §3; (d) avisar para eu rodar `scripts/sonda_rodada_15_12.py` e registrar NO AR.
21. **Rodada 15/12 — navegabilidade do painel (pedido do dono: «não tem botão de voltar nas páginas»; guia docs/30; nada no Supabase — só publicar):** o «‹ Voltar à agenda» que já existia (e passava despercebido como texto solto) virou **chip em destaque** — pílula com fundo e borda da cor da casa + sombra — no topo de Cadastros, Caixa e Relatórios; e a appbar agora mostra **onde você está** («Cadastros» / «Caixa» / «Relatórios» no lugar do «Painel da barbearia», voltando sozinha ao sair da seção). Nenhum SQL, nenhum fluxo novo — só destaque e rótulo; ids e cliques intactos. E2E `scripts/teste_navegacao.js` **15/15** (chip visível+destacado nas 3 views, rótulo certo, volta pelo chip e pelo voltar do celular, X da folha intacto) + regressão `teste_voltar.js` **22/22**; capturas `scripts/nav-0*.png`. sw.js cache **v10**. (a) publicar `painel.html` + `sw.js` (só esses 2); (b) testar `docs/30-NAVEGABILIDADE.md` §3.
22. (Opcional, recomendado para o teste) Publicar no Vercel: `docs/03-FASE2-PARTE2-CLIENTE.md` (10–15 min). Use o endereço grátis `.vercel.app` para testar — o endereço da marca (`dagimarquei.dagivita.com.br`) fica para o piloto (guia `docs/03`, §3.1).
23. (Opcional) Limpar os dados de teste: `supabase/99-limpar-testes.sql` (antes do piloto).
