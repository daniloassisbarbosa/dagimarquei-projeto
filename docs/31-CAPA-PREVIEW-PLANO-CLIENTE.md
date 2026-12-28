# docs/31 — PRÉVIA DA CAPA NO PAINEL + PLANO→CLIENTE NUM FLUXO SÓ
## Rodada 16/12/2026 — «como o cliente vê» dentro do painel + assinar cliente logo após criar o plano

> Pedidos do dono (16/12): **«no painel precisa exibir a capa, para o dono do
> estabelecimento saber como fica exibindo»** e **«ao cadastrar o plano, precisa ter o
> cadastro do plano e também vincular ao cliente»**.
> Nenhum SQL novo, nenhum Supabase — **só publicar 2 arquivos**.

---

## §1 — O que mudou

1. **Prévia real do topo do site dentro do painel (Estabelecimento).** Nova seção
   «Prévia do topo do site — como o cliente vê»: um cartão escuro que reproduz EXATAMENTE
   o cabeçalho do site do cliente — capa em 138px de altura com o mesmo véu escuro do site
   (ou o fundo cinza padrão quando não há capa), logo redonda 64px subindo sobre a capa,
   e o nome da casa embaixo. Regra: **trocou capa/logo e salvou → a prévia atualiza na
   hora**, sem sair da folha. Sem capa, a prévia mostra como fica SEM capa (fundo padrão,
   96px) — o dono decide vendo os dois.
2. **Plano → vincular cliente no mesmo fluxo.** Antes: salvar o plano novo fechava a
   folha e o dono tinha de achar o plano de novo para assinar alguém. Agora: ao salvar um
   plano novo, **a folha reabre sozinha no plano criado**, já na seção
   «Assinar cliente (do cadastro de clientes)», com o aviso «Plano criado — agora assine
   um cliente». O dono cria o plano e assina o 1º cliente sem procurar nada.
3. **A dica da folha de plano novo mudou** para descrever o comportamento novo («Ao
   salvar, a folha abre de novo no passo seguinte: assinar o primeiro cliente do
   cadastro — o vínculo nasce amarrado»).
4. **Nada que existia sumiu:** o mini-thumb da capa, os botões Trocar/Remover, a edição de
   plano, «Assinantes deste plano» e o buscador de cliente continuam iguais. Nenhum
   id/clique de fora mudou; nenhum id de RPC mudou (nenhum SQL).
5. **PWA:** cache do `sw.js` atualizado para **`dagi-v11`** para forçar a tela nova.

### Validação
- Validação local `scripts/valida_rodada_capa_plano.py`: **tudo verde** — elementos da
  prévia presentes, fundo/altura idênticos aos do site do cliente (mesma expressão de
  gradiente e alturas 138/96), ganchos de atualização presentes, fluxo plano→cliente
  presente, mini-thumb e botões antigos intactos, `sw.js = dagi-v11`, e os 2 blocos
  `<script>` do painel passam `node --check` (sintaxe OK).

---

## §2 — Publicar (2 arquivos, ~2 minutos)

| Arquivo | Onde está no GitHub | O que é |
|---|---|---|
| `painel.html` | `web/painel.html` | prévia da capa + plano→cliente num fluxo só |
| `sw.js` | `web/sw.js` | cache **v11** (força a tela nova no app instalado) |

1. Copie os **2 arquivos** para o repositório do GitHub (mesma pasta de sempre) e espere
   o deploy do Vercel terminar (~1 min).
2. **Não rode nenhum SQL** — esta rodada não mexe no banco.
3. Se o painel abrir igual ao de antes, feche e abra o app de novo (o `dagi-v11` renova
   o cache sozinho).

---

## §3 — Testes no celular (~4 minutos)

1. Abrir o painel → **Cadastros** → tocar **Estabelecimento**.
2. Ver a seção **«Prévia do topo do site — como o cliente vê»**: se a casa tem capa,
   a prévia mostra a capa com a logo por cima e o nome embaixo (igualzinho ao site);
   sem capa, mostra o fundo padrão.
3. Trocar a capa (ou remover e recolocar) e **Salvar** → a prévia atualiza na hora,
   sem fechar a folha.
4. Abrir o site do cliente (`dagimarquei.vercel.app/b/<slug>`) e conferir que o topo
   real ficou igual à prévia.
5. Ir a **Cadastros → Planos** → **+ Novo plano**: preencher nome, mensalidade e 1 item
   (serviço + quantidade) → **Salvar plano**.
6. A folha deve **reabrir sozinha no plano criado**, com «Assinantes deste plano» e
   «Assinar cliente (do cadastro de clientes)» — buscar um cliente e assinar (escolha o
   dia de renovação 1–28).
7. Conferir o cartão do plano na lista: deve contar «1 assinante».

Marque cada item acima. Se TODOS passarem, a rodada está OK.

---

## §4 — Problemas rápidos

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Prévia não aparece | cache ainda v10 | feche e reabra o app (v11 renova sozinho); confira se publicou os 2 arquivos |
| Prévia não atualiza após salvar capa | publicou só o `sw.js` sem o `painel.html` (ou vice-versa) | publique os 2 juntos |
| Prévia mostra capa «estourada» | imagem muito grande ou muito escura | a capa ideal é paisagem ~1600px de largura; a prévia usa a mesma regra do site |
| Folha não reabre após criar plano | cache antigo | atualize o app; se persistir, mande o print que eu diagnostico |
| Vercel mostra erro no deploy | arquivo incompleto ao copiar | copie o `painel.html` de novo, inteiro, e aguarde |

---

## Como avisar

Quando publicar e testar, me diga **«publicado»** (ou mande o print de algum problema).
Eu rodo a sonda de MD5 (telas ao vivo × pacote), confirmo o `dagi-v11` no ar e registro
a rodada como NO AR no registro oficial.

---

## Próximo bloco (já autorizado pelo dono em 16/12)

**BLOCO 3 — Painel do profissional rico** (extrato de comissão do mês dia a dia + meta
do mês com barra de progresso; desenho no docs/26 §2.3). Este é o próximo SQL (30) e o
próximo guia (docs/33). Depois: **antes/depois na ficha do cliente** (SQL 31, docs/26 §4)
e **fidelidade com pontos** (docs/26 §3, aceite do dono já dado em 16/12).
