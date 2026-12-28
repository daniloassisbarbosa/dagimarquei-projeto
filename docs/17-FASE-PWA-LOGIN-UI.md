# docs/17 — PWA de verdade + LOGIN consertado + telas mais bonitas

**Data: 23/11/2026** — fase construída a partir dos seus 3 pedidos: (1) o login
que trava e "pede cadastro" de e-mail que já tem cadastro; (2) o topo que fica
embaixo do relógio e os cards que somem atrás da barra de baixo no app
instalado; (3) telas com aspecto mais moderno e bonito.

---

## §1 O que mudou (resumo rápido)

**LOGIN (painel.html)**
- Botão novo **«Esqueci minha senha»**: digita o e-mail → chega um link → cria
  uma senha nova. Não precisa mais de ninguém para liberar acesso.
- Mensagens que não deixam mais você preso:
  - «E-mail ou senha não conferem» → agora já aponta para o «Esqueci minha senha».
  - «E-mail não confirmado» → agora explica o que procurar no e-mail e aponta
    para o «Consertar acesso» (§4).
  - «Este acesso não está ligado a nenhuma barbearia» → agora aponta para o
    «Consertar acesso» (§4).
  - Depois de trocar a senha a mensagem de sucesso aparece em **verde**.
- **`supabase/21-consertar-acesso.sql`** novo: conserta de uma vez os 3
  travamentos possíveis de login (e-mail não confirmado, senha esquecida,
  vínculo quebrado). Guia no §4.

**APP INSTALÁVEL (as 3 telas)**
- Agora o site tem **manifest + ícone próprio** (o D dourado, igual ao do
  login) + service worker — instalar vira um app de verdade no Android.
- **Topo com espaço reservado para o relógio**: o logo não é mais cortado
  pelo relógio/bateria do celular (safe-area superior).
- **Rodapé com espaço reservado**: o último card não esconde atrás da barra
  de gestos do Android nem do botão «Novo agendamento» (safe-area inferior
  nas 3 telas + folhas + avisos).

**VISUAL (referência: o padrão de cards e cores do seu PWA de resumo)**
- Topo do painel com degradê mais profundo e sombra suave.
- Semana do dia: o dia selecionado ficou **colorido (degradê da cor da casa)
  com número branco** — muito mais chamativo.
- Cards de agendamento, caixa, relatórios e admin: cantos maiores (16px),
  sombra suave, mais respiro — nada funcional mudou, só o acabamento.

---

## §2 O que fazer (2 passos, ~5 minutos)

### Passo 1 — Publicar no GitHub
Copie **TODOS os arquivos da pasta `web/`** para o MESMO lugar do GitHub onde
estão `painel.html` e `barbearia.html` (a raiz do repositório). Nesta fase
chegam **7 arquivos novos** além das telas:

| Arquivo novo | Para que |
|---|---|
| `manifest.json` | faz o site virar app instalável |
| `sw.js` | mantém o app sempre com a versão nova |
| `icon-192.png` / `icon-512.png` | ícone do app (D dourado) |
| `icon-maskable-192.png` / `icon-maskable-512.png` | ícone redondo do Android |
| `apple-touch-icon.png` | ícone se alguém usar iPhone |

As telas atualizadas: `painel.html`, `barbearia.html`, `admin.html`.
Aguarde o deploy do Vercel terminar (~1 minuto) antes de testar.

### Passo 2 — Configuração única no Supabase (para o link do «Esqueci»)
No painel do Supabase: **Authentication → URL Configuration**
- **Site URL:** `https://dagimarquei.vercel.app/painel`
- **Redirect URLs:** adicione `https://dagimarquei.vercel.app/**` → **Save**

Sem isso, o link do e-mail «Reset Password» abre no lugar errado.

---

## §3 Testes no celular (na ordem)

1. **Instalar de verdade:** no Chrome do celular, abra
   `https://dagimarquei.vercel.app/painel` → menu ⋮ → **Instalar app**
   (ou «Adicionar à tela inicial»). O ícone novo (D dourado) aparece na tela.
2. **Topo:** abra o app instalado — o relógio do celular deve ficar num
   espaço próprio e o logo **inteiro** visível embaixo dele.
3. **Rodapé:** role a agenda até o último card — ele deve terminar ANTES da
   barrinha de gestos do Android, sem nada escondendo.
4. **Login normal:** saia da conta e entre com e-mail + senha.
5. **Esqueci minha senha:** toque em «Esqueci minha senha» → digite o e-mail →
   veja a caixa de entrada (e o spam) → abra o link no MESMO celular → crie a
   senha nova (mín. 8 caracteres) → entre com a senha nova.
6. **Sino:** agende pelo site do cliente → em ~30 segundos o sino do painel
   mostra o número em vermelho; toque e veja quem fez o quê.
7. **Visual:** passeie por Agenda / Cadastros / Caixa / Relatórios.

Se algo não bater com esta lista, me mande um print da tela que eu corrijo.

---

## §4 «Consertar acesso» — o SQL 21 (quando o login travar)

Use quando: o e-mail ficou sem confirmar • você esqueceu a senha • a tela diz
que o acesso «não está ligado a nenhuma barbearia».

1. Abra `supabase/21-consertar-acesso.sql` e **edite as 3 linhas** do bloco
   AJUSTES no começo:
   - `v_email` → o e-mail da conta;
   - `v_senha` → a senha nova que você vai usar;
   - `v_slug` → o slug da barbearia (o mesmo do site do cliente, `/b/<slug>`).
2. Cole no SQL Editor e rode.
3. O aviso final deve dizer: **«OK: acesso consertado — entre no painel com
   …»**. Depois entre com o e-mail e a senha nova.

O aviso diz «NAO existe»? Crie o usuário em Authentication → Users → Add user
→ Create new user (marque **Auto Confirm User**) e rode o SQL de novo.

---

## §5 Problemas rápidos

- **«Instalar app» não aparece no Chrome:** visite a página mais uma vez
  (o Chrome só oferece depois de 1–2 visitas) — ou use «Adicionar à tela
  inicial», que cria o mesmo app.
- **Link do e-mail abriu numa página estranha:** o Passo 2 (Redirect URLs)
  não foi salvo — refaça e peça um link novo em «Esqueci minha senha».
- **«Muitos envios seguidos» no e-mail:** o plano grátis do Supabase envia
  poucos e-mails por hora — espere alguns minutos e tente de novo.
- **Ainda fala para «confirmar o e-mail»:** rode o SQL 21 (§4) — ele confirma
  na hora, sem depender de e-mail.
- **O app instalado ficou com a versão velha:** feche TODAS as janelas do app
  e abra de novo (o service worker sempre busca a versão nova primeiro).
