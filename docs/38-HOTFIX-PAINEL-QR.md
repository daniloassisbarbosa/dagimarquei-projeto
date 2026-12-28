# docs/38 — HOTFIX: painel não abria (tela presa em «Carregando painel…») (28/12/2026)

> Diagnóstico do dono: «o painel não está acessando». Sem SQL — só telas.

---

## §1 — O que era e o que mudou

- **Sintoma:** `/painel` (e `/painel.html`) ficava preso em **«Carregando painel…»** —
  a tela de login nem aparecia, no celular e no computador.
- **Causa:** o botão **«Baixar PNG do QR»** (`es-qr-baixar`, da rodada docs/35) só existe
  dentro da folha **Estabelecimento**, que é montada na hora em que você abre a
  Configuração. Mas a linha que liga o clique desse botão
  (`document.getElementById('es-qr-baixar').onclick = ...`) estava rodando **no
  carregamento da página**, quando o botão ainda não existe. O JavaScript estourava
  `TypeError: Cannot set properties of null (setting 'onclick')` **antes do `boot()`**,
  então o painel nunca inicializava. Entrou junto com a v14 (publicada em 24/12).
- **Correção:** a ligação do botão foi movida para dentro de `abrirEstabelecimento()`
  (logo depois de abrir a folha e desenhar o QR), exatamente onde o botão passa a
  existir. Site do cliente (`barbearia.html`) e admin não foram afetados — abrem normais.
- **PWA:** `sw.js` cache **`dagi-v15`** (rede primeiro; quem já tinha o v14 recebe o
  painel novo sem precisar limpar nada).
- **Nada de SQL** — nenhuma mudança no Supabase.

### Validação
- Sintaxe JS dos blocos inline (`node --check`): OK.
- Navegador real (Chromium, 390px e 1280px) contra o `web/` local: tela de login renderiza
  («Entre com seu acesso» · Parceiro/Profissional · Entrar · Esqueci minha senha), **zero
  erros de JavaScript**. Antes da correção: `PAGEERROR TypeError` na linha 5683 e corpo
  preso em «Carregando painel…».

---

## §2 — Publicar (só 2 arquivos)

1. `web/painel.html`
2. `web/sw.js` (cache **dagi-v15**)

Nada mais. Sem SQL, sem mexer em `barbearia.html` nem `admin.html`.

---

## §3 — Testes de celular (marque ao fazer)

1. Abrir `https://dagimarquei.vercel.app/painel` → aparece a tela de login
   («Entre com seu acesso»), não mais «Carregando painel…».
2. Entrar como **Parceiro** (dono) → agenda do dia carrega normal.
3. Abrir **Estabelecimento** → rolar até «QR do agendamento» → o QR aparece →
   tocar em **«Baixar PNG do QR»** → baixa o arquivo.
4. Sair e entrar como **Profissional** (PIN) → painel abre normal.
5. (Opcional) No mesmo teste, conferir os itens ainda pendentes da
   `docs/35 §3` (Sinal via Pix, Inativos, CSV) e da `docs/34 §3`.

---

## §4 — Problemas rápidos

- **Ainda preso em «Carregando painel…»:** o `painel.html` publicado ainda é o antigo —
  publique de novo (os DOIS arquivos, `painel.html` e `sw.js`) e recarregue.
- **Celular mostrando versão anterior:** puxe para atualizar / feche e abra o atalho;
  confira o cache do `sw.js` = `dagi-v15` (`https://dagimarquei.vercel.app/sw.js`).
- **«Baixar PNG do QR» não baixa:** o QR precisa estar desenhado (dono, casa com slug) —
  o botão só age quando há QR na tela.
