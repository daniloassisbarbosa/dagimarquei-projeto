# docs/28 — BLOCO 2: LISTA DE ESPERA (sem WhatsApp, R$ 0)

Fila aprovada pelo dono em 14/12 (docs/26 §2.2), construção **sem WhatsApp**
(decisão «continue menos whatsapp»). Quando o dia do cliente lota, ele entra
na fila pelo site; o dono vê a fila no painel, chama quem quiser e manda a
mensagem **manualmente** pelo atalho wa.me — nada é enviado automaticamente,
sem API, sem gateway, sem job no banco: a fila é por DIA e amanhece limpa.

---

## 1) Rodar o SQL no Supabase (1 min)

1. Abrir o **SQL Editor** do projeto no Supabase.
2. Copiar TODO o conteúdo de `supabase/29-lista-espera.sql` e **Run**.
3. O que ele faz (tudo idempotente — pode rodar de novo sem quebrar):
   - tabela `lista_espera`: casa, data, profissional (preferência opcional),
     nome, telefone (só dígitos), observação, **posicao**, **status**
     (esperando → chamado → atendido/fora) e origem (site/painel);
   - RLS ligada: só o painel da própria casa lê/escreve; o anon não vê nada;
   - 2 travas UNIQUE parciais: mesmo telefone só ocupa 1 lugar na fila ATIVA
     do dia (anti-duplicado) e posição única na fila de espera;
   - trava do contrato: casa suspensa não grava nada (régua do SQL 23);
   - RPC do cliente `cliente_lista_entrar` (anon, com guardas: casa operante,
     data até 30 dias, nome/telefone válidos, teto de 30 esperando, 1 entrada
     por telefone);
   - RPCs do painel: `painel_lista_adicionar` (anota quem ligou),
     `painel_lista_acao` (chamar/atendido/fora/voltar) e `painel_lista_mover`
     (↑/↓) — dono E funcionário, mesma régua da agenda.

**Ordem importa**: primeiro o SQL (§1), depois publicar. Se publicar antes,
nada quebra — o painel ignora a seção da fila (chip «fila» fica «–») até o
SQL entrar, e o site só mostra o botão da lista quando o dia realmente lota.

## 2) Publicar as telas (2 min)

Copiar para o GitHub (Vercel publica sozinho):

```
web/painel.html      ← card da fila na agenda + sino no cancelamento + folha «Anotar»
web/barbearia.html   ← «Lotado? Entrar na lista de espera deste dia» + formulário
web/sw.js            ← cache v9 (obrigatório junto)
```

## 3) Testar no celular (7 min)

**Site do cliente** (`/b/<slug>` da casa):
1. Escolher serviço, profissional e um dia LOTADO (ou fechado para o
   profissional) → na caixa «não há horário livre» aparece
   **«Lotado? Entrar na lista de espera deste dia»** (dias fechados da casa
   não oferecem a lista).
2. Abrir, preencher nome + WhatsApp com DDD (observação é opcional) e
   **Entrar na fila** → caixa verde com a **posição #N** e o aviso de que a
   casa entra em contato se abrir vaga. O mesmo telefone não entra 2×
   («Você já está na lista de espera deste dia.»).

**Painel do dono** (`/painel`):
3. A linha de estatísticas ganha o card **fila** (amarelo) com o número de
   pessoas esperando ou chamadas no dia exibido.
4. Abaixo da agenda, o card **Lista de espera** mostra cada entrada com
   posição, nome, telefone, pílula de status, preferência de profissional e
   a observação.
5. Botões por pessoa: **Chamar** (marca «chamado» e abre o WhatsApp com a
   mensagem pronta — você lê e manda MANUALMENTE), **↑ / ↓** (trocar
   prioridade), **Pronto ✓** (atendido) e **Não veio**; quem foi chamado
   ganha botão **WhatsApp** e **Voltar à fila**.
6. **+ Anotar na fila** — cliente ligou pedindo vaga? Anote na folha (nome,
   WhatsApp, observação, profissional preferido) e ela entra com posição.
7. **O sino**: cancele um agendamento do dia com gente na fila → o toast
   avisa «Sino: N pessoas na fila de espera deste dia — chame na lista».
   A vaga aberta + fila = atendimento recuperado.
8. Mudar o dia na semana muda a fila junto (fila é POR DIA; amanhã nasce
   vazia).

## 4) O que esta v1 NÃO faz (de propósito)

- **Não envia nada sozinha**: o WhatsApp é o atalho manual do painel
  (wa.me com mensagem pronta). Envio automático segue no Bloco 4, standby
  até o 1º cliente pagante.
- A posição aparece só na hora da entrada (não há «consultar minha posição»
  pelo telefone — entra na fila futura se houver demanda).
- Fila por dia (não por profissional): a preferência de profissional é
  informação para o dono escolher a quem ligar primeiro.
- Teto de 30 pessoas esperando por dia por casa (anti-abuso do anon).
- Sem painel do cliente para a fila: quem entrou acompanha pelo contato
  manual da casa.

## 5) Validação desta rodada

- Suíte estática `scripts/valida_lista_local.py` — **61/61** (marcas,
  âncoras únicas, IDs referenciados × criados, régua de acesso, coerência
  SQL × telas).
- E2E da UI `scripts/teste_lista_ui.js` — **20/20** (chip conta 3, mover ↑
  troca posições, Chamar marca + abre wa.me manual com 55 + DDD, Pronto ✓
  reduz, Anotar grava, sino no cancelamento; site: dia lotado → formulário →
  posição #3 → telefone repetido recusado; zero pageerror).
- Sonda externa `scripts/sonda_lista.py` roda DEPOIS de o dono publicar —
  prova tabela/RPCs no ar com a régua 401 e MD5 das telas = pacote v9.
