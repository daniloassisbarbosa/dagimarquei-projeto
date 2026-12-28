# docs/30 — NAVEGABILIDADE DO PAINEL
## Rodada 15/12/2026 — «Voltar» em destaque + appbar dizendo onde você está

> Pedido do dono: **"na pagina do painel, não tem botão de voltar nas paginas, precisa
> implementar, para facilitar a navegação, revise a navegabilidade do site"**.
> Nenhum SQL novo, nenhum Supabase, nenhum fluxo novo — **só publicar 2 arquivos**.

---

## §1 — O que mudou

1. **O botão «‹ Voltar à agenda» passou a ser VISÍVEL de verdade.** Ele já existia no topo
   de Cadastros, Caixa e Relatórios, mas era um texto solto (13px, sem fundo, sem borda) —
   fácil de não ver. Agora é um **chip em destaque**: pílula com fundo e borda da cor da
   casa, sombra leve e levemente maior. Continua no mesmo lugar (primeiro item da página),
   com o mesmo comportamento: tocou, voltou para a agenda.
2. **A barra de cima (appbar) mostra ONDE VOCÊ ESTÁ.** O subtítulo que antes sempre dizia
   «Painel da barbearia» (ou «Painel do profissional · nome») passa a indicar a seção
   aberta: **Cadastros**, **Caixa** ou **Relatórios**. Ao sair da seção, volta ao rótulo
   normal sozinho. Funciona igual para dono e funcionário.
3. **Tudo o que já existia continua igual:** os chips Cadastros/Caixa/Relatórios continuam
   alternando (o ativo fica aceso; tocá-lo de novo também volta à agenda), o voltar do
   celular continua fechando primeiro a folha e depois a seção, e o X das folhas não mudou.
   Nenhum id/clique foi alterado — só o visual do botão e o rótulo da appbar.
4. **Revisão do site do cliente (barbearia.html):** conferido e SEM mudança necessária —
   o fluxo de agendamento tem botão «‹ Voltar» próprio + "passo X de 4", as folhas têm X,
   a foto da galeria abre em tela cheia e fecha ao tocar, e «Meus agendamentos» volta pelo
   voltar do celular. (Regras da fase docs/18, testadas 22/22.)
5. **PWA:** cache do `sw.js` atualizado para **`dagi-v10`** para forçar a tela nova.

### Validação
- E2E real (`scripts/teste_navegacao.js`, navegador de verdade + Supabase real, conta de
  teste): **15/15** — chip visível e destacado nas 3 views, appbar certa ao abrir e ao
  sair, retorno pelo chip E pelo voltar do celular, X da folha intacto.
- Regressão da fase voltar (`scripts/teste_voltar.js`): **22/22**.
- Sintaxe JS do painel: OK (sem falhas).

---

## §2 — Publicar (2 arquivos, ~2 minutos)

| Arquivo | Onde está no GitHub | O que é |
|---|---|---|
| `painel.html` | `web/painel.html` | o voltar em destaque + appbar com a seção |
| `sw.js` | `web/sw.js` | cache **v10** (força a tela nova no app instalado) |

1. Copie os **2 arquivos** para o repositório do GitHub (mesma pasta de sempre) e espere
   o deploy do Vercel terminar (~1 min).
2. **Não rode nenhum SQL** — esta rodada não mexe no banco.
3. Se o painel abrir igual ao de antes, puxe a tela para baixo (atualizar) ou feche e
   abra o app de novo — o `dagi-v10` renova o cache sozinho.

---

## §3 — Testes no celular (~3 minutos)

1. **Abrir o painel** (app ou navegador) → a appbar deve dizer «Painel da barbearia».
2. Tocar **Cadastros** → deve aparecer no topo um botão-pílula **«‹ Voltar à agenda»**
   (com fundo claro e borda — impossível não ver) e o subtítulo da appbar deve mudar
   para **«Cadastros»**.
3. Tocar **«‹ Voltar à agenda»** → de volta à agenda, e o subtítulo volta para
   «Painel da barbearia».
4. Tocar **Caixa** → pílula no topo + subtítulo **«Caixa»**. Apertar o **voltar do
   celular** → volta à agenda.
5. Tocar **Relatórios** → pílula no topo + subtítulo **«Relatórios»** → voltar pelo chip.
6. Abrir uma **folha** (ex.: sino de avisos, ou + Novo agendamento) → o **X** do
   cabeçalho continua fechando normalmente.
7. (Site do cliente, se quiser conferir a revisão) Link da casa → fluxo de agendamento
   tem «‹ Voltar» no topo; tocar uma foto da galeria abre em tela cheia e fecha ao tocar.

Marque cada item acima. Se TODOS passarem, a rodada está OK.

---

## §4 — Problemas rápidos

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Painel abre «igual ao de antes», sem a pílula | cache do app/navegador ainda v9 | aguarde o deploy do Vercel terminar; feche e reabra o app (o v10 renova sozinho); ou atualize puxando a tela |
| Subtítulo não muda para a seção | publicou só o painel sem o `sw.js` (ou vice-versa) | publique os 2 juntos |
| A pílula aparece mas não volta à agenda | algo fora do normal — anote o passo | mande o print da tela que eu diagnostico |
| Vercel mostra erro no deploy | arquivo incompleto ao copiar | copie o `painel.html` de novo, inteiro, e aguarde |

---

## Como avisar

Quando publicar e testar, me diga **«publicado»** (ou mande o print de algum problema).
Eu rodo a sonda de MD5 (`scripts/sonda_lista.py` já compara as telas ao vivo com o
pacote), confirmo o `dagi-v10` no ar e registro a rodada como NO AR no registro oficial.
