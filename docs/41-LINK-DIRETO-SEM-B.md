# docs/41 — LINK DIRETO DA CASA `/<slug>` (29/12/2026)

> Pedido do dono (29/12): «b, se pudermos manter sem o b, link direto, melhor
> para o estabelecimento divulgar». Entregue: **`dagimarquei.vercel.app/seubarba`**
> funciona (e o antigo **`/b/seubarba` continua valendo**). sw **`dagi-v20`**.

---

## §1 — O que mudou

1. **Link direto `/<slug>` (sem `/b/`)** — ex.: `https://dagimarquei.vercel.app/seubarba`.
   - `middleware.js`: passou a reconhecer `/b/<slug>` **e** `/<slug>`; o
     `og:url` canônico agora é sempre o link direto. O matcher exclui rotas e
     arquivos reservados (`admin`, `painel`, `barbearia`, `b`, `middleware`,
     `api`, e qualquer coisa com ponto: `sw.js`, `config.js`, ícones etc.).
   - `vercel.json`: rewrite extra `/:slug([a-z0-9][a-z0-9-]{0,38})` → `/barbearia`
     (fallback; o arquivo físico continua tendo prioridade — `admin.html`,
     `painel.html`, `sw.js`, `config.js` etc. seguem servidos normalmente).
   - `barbearia.html`: `acharSlug()` entende o link direto e `config.js` é
     carregado sempre de `/config.js` (não mais relativo, que quebraria em
     `/<slug>`); `/b/<slug>` e `?ag=TOKEN` continuam iguais.
2. **Links do sistema passam a usar o endereço direto:**
   - `painel.html`: «Seu site», **Copiar endereço**, **QR da casa** e o link da
     mensagem dos inativos (`wa.me`) usam `https://dagimarquei.vercel.app/<slug>`.
   - `admin.html`: cards, ficha, folha de sucesso/cópia das credenciais e
     financeiro mostram `/<slug>` (e a dica do cadastro explica que o `/b/`
     antigo também funciona).
   - **Links de agendamento (`?ag=TOKEN`)**: as funções SQL ainda devolvem
     `/b/<slug>?ag=...` — continuam funcionando normal; migrar o `link_path`
     para o formato direto fica para uma rodada com SQL se você quiser.
3. **Correção de fallback do middleware:** `comSeg()` relê o HTML como texto e
   reemite sem `content-encoding` antigo — o fallback (slug inexistente, erro do
   Supabase) voltava com `ERR_CONTENT_DECODING_FAILED` no navegador (o `/naoexiste`
   agora mostra a tela «Casa não encontrada» normal, sem erro de console).
4. **PWA completo no repositório de deploy:** `manifest.json`, `icon-192.png`,
   `icon-512.png`, `icon-maskable-192.png`, `icon-maskable-512.png` e
   `apple-touch-icon.png` estavam **faltando** no repo achatado (davam 404 no
   ar) — foram adicionados; agora o botão «Instalar app da casa» tem manifesto e
   ícones de verdade.
5. **PWA:** `sw.js` cache **`dagi-v20`**.

### Validação
- **Middleware local (Node): 18/18** — `/seubarba` com título/OG da casa e
  `og:url` direto; `/b/seubarba` mantém e aponta `og:url` canônico para o direto;
  slug inexistente devolve página normal; `adminx` (slug que começa com admin) é
  tratado como slug; matcher não casa com `admin`, `painel`, `barbearia`, `b`,
  `api`, `middleware`, `sw.js`, `config.js`, `icon-192.png`.
- **Ao vivo (29/12): 21/21** — `/seubarba` e `/b/seubarba` renderizam «Seu Barba»
  sem erros de JS e com `og:url = https://dagimarquei.vercel.app/seubarba`;
  `/naoexiste` mostra «Casa não encontrada» (sem erro); `/admin`, `/painel`,
  `/barbearia` seguem normais; `manifest.json` e os 5 ícones → **200**;
  `/sw.js` com `dagi-v20`; deploy `4ef6108` (base `2d1ba17`).
- **Regressões locais:** suíte da rodada 39 **33/33**, MFA/senha **6/6**,
  QR decode **6/6**, síntese JS OK nas 3 telas + middleware + sw.

---

## §2 — Testes de celular (marque ao fazer)

1. Abrir **`https://dagimarquei.vercel.app/seubarba`** → site abre normal.
2. Abrir **`https://dagimarquei.vercel.app/b/seubarba`** → também abre normal.
3. Colar o link direto no WhatsApp → preview com nome/capa/descrição da casa.
4. No painel → Configuração do negócio → «Seu site» mostra `/<slug>`; **Copiar
   endereço** copia o link direto; o **QR da casa** (Baixar PNG) abre o link direto.
5. Abrir `/admin` e `/painel` → continuam nas telas de login normais (não foram
   capturados pela rota direta).
6. No site, conferir que «Agendar», «Meus agendamentos» e um comprovante `?ag=`
   antigo continuam funcionando.
7. No Chrome Android, abrir o site da casa → **Instalar app da casa** deve
   aparecer e instalar (manifest/ícones agora presentes).

---

## §3 — Problemas rápidos

- **Link antigo `/b/<slug>`** → continua funcionando para sempre (QRs impressos,
  links no WhatsApp antigos); só o canônico/novos materiais usam `/<slug>`.
- **Slug com 1 letra** → funciona no link direto exceto `b` (reservado). Slugs
  reservados: `admin`, `painel`, `barbearia`, `b`, `middleware`, `api` (o SQL 34
  já bloqueia `admin/painel/api/auth`; ao criar casa nova, evite os demais).
- **Casa não aparece no `/<slug>`** → confira se o slug existe/está ativo; o
  endereço `/b/<slug>` é o mesmo caminho de dados.
