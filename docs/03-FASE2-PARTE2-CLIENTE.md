# Fase 2, parte 2 — A página do cliente (`barbearia.html`)

Guia de 5 minutos: testar agora e publicar. Nada aqui mexe no banco —
a página só lê a vitrine e chama as duas funções já instaladas e validadas.

---

## 1. O que você tem

A página que o cliente da barbearia vai usar. Endereço final:
`https://SEU-DOMINIO/b/navalha-nobre` — uma URL por barbearia (o `navalha-nobre`
é o slug cadastrado).

- Tela inicial: nome da barbearia, selo **Aberto agora / Fechado · abre amanhã às X**
  (calculado no fuso da casa), horários de funcionamento, serviços com preço,
  time e política de cancelamento.
- Fluxo em 4 passos: **serviço → profissional → data e hora → seus dados**.
- A grade de horários vem do motor real (`calcular_horarios_livres`): já considera
  folga, escala, bloqueios e os agendamentos existentes.
- Ao confirmar, o agendamento é criado pelo servidor (`criar_agendamento_publico`)
  e o cliente recebe a tela **"Horário marcado!"** com o comprovante-link
  (`/b/navalha-nobre?ag=TOKEN`) e botões *Copiar* e *Avisar por WhatsApp*.
- Se alguém disputar o horário: o próprio banco recusa e a página mostra
  *"Alguém acabou de marcar esse horário"* e recarrega as vagas.

## 2. Testar agora, sem publicar nada (30 segundos)

1. Abra a pasta `web/`.
2. Dê **duplo clique em `barbearia.html`**.
3. Como é modo teste, ela abre direto a demonstração (Navalha Nobre).
   Faça um agendamento completo — pode usar seu nome; o telefone aceita
   formato `(11) 91234-5678`.

> O que você agendar no teste fica gravado no banco de verdade (tabela
> `agendamentos`). Para limpar depois: rode `supabase/99-limpar-testes.sql`
> no SQL Editor (remove só os clientes/agendamentos de teste).

## 3. Publicar no Vercel (para valer) — pelo GitHub

> **Por que pelo GitHub?** O método de arrastar os arquivos direto na Vercel
> (vercel.com/drop) foi testado em 14/11/2026 e falhou 3 vezes: em cada
> tentativa, 1 a 4 arquivos não subiam e o site ficava no ar pela metade —
> sem aviso de erro. No GitHub a tela mostra exatamente o que foi salvo
> (acaba o mistério), e toda atualização futura entra no ar sozinha, **no
> mesmo endereço**. Você já tem conta no GitHub (a do projeto dagivita).

1. **Conta Vercel** — vercel.com → *Sign Up* → *Continue with Email* →
   confirme pelo e-mail. Tipo de conta: **Hobby** (grátis, uso pessoal). Os
   botões ficam em inglês — é normal.
2. **Repositório no GitHub** — github.com → no **+** (canto superior
   direito) → *New repository* → nome **`dagimarquei`** → marque **Private**
   → *Create repository*. (Já criado em 14/11/2026:
   github.com/daniloassisbarbosa/dagimarquei.)
3. **Suba os 5 arquivos** — na página do repositório (vazia), clique em
   **Add file → Upload files** → abra a pasta **`web/`** do pacote →
   **Ctrl+A** → arraste os 5 arquivos para a área de upload → espere os 5
   nomes aparecerem listados → *Commit changes*.
   - **Checkpoint**: a página do repositório deve listar os 5 arquivos
     SOLTOS na raiz (`barbearia.html`, `painel.html`, `config.js`,
     `config.example.js`, `vercel.json`). Se aparecer uma pasta `web` com
     eles dentro, apague e refaça arrastando os arquivos, não a pasta.
4. **Libere a Vercel no GitHub** (só na primeira vez) — github.com → foto no
   canto → *Settings* → *Applications* → aba *Installed GitHub Apps* →
   **Vercel** → *Configure* → *Repository access* → **Only select
   repositories** → adicione `dagimarquei` → *Save*.
   - Alternativa pela Vercel: na tela *Add New… → Project*, link **Adjust
     GitHub App Permissions** → mesmo caminho.
5. **Importe e publique** — vercel.com → **Add New… → Project** → ache
   `dagimarquei` na lista (recarregue a página com F5 se acabou de liberar)
   → **Import** → não mexa em nenhuma opção → **Deploy** → espere ~1 minuto
   o "Congratulations" → copie o endereço (algo como
   `dagimarquei-xxx.vercel.app`) e guarde.
6. O `vercel.json` já está no pacote e cuida da rota: `/b/navalha-nobre` abre a
   página com o slug certo.
   - **Detalhe que já deu dor de cabeça (15/11/2026):** o destino da reescrita
     tem que ser `"/barbearia"` **sem** o `.html` — com `.html`, o deploy
     termina Ready mas a rota `/b/…` dá 404 (a Vercel troca o `.html` por URL
     limpa e o destino não casa). O arquivo do pacote já vem certo; se um dia
     recriar o arquivo na mão, copie-o do pacote.
7. **Teste os DOIS endereços** (digite o final completo):
   - `https://SEU-PROJETO.vercel.app/b/navalha-nobre` — app do cliente
     (use sempre o link com `/b/…` — o `barbearia.html` sozinho não sabe qual
     barbearia mostrar);
   - `https://SEU-PROJETO.vercel.app/painel.html` — painel do dono.
   - A raiz (`SEU-PROJETO.vercel.app` sem nada no final) mostra "This page
     doesn't exist" — **é normal**: não há página inicial; o app mora nos
     dois endereços acima.
8. No Android, abra o link do cliente no Chrome → menu ⋮ → **Adicionar à
   tela inicial**: o app fica instalado como aplicativo.
9. É esse link que você divulga na bio do Instagram, no WhatsApp, no QR code
   da parede.

> **Atualizações futuras**: com o app já no ar por GitHub, atualizar é subir
> o arquivo corrigido no repositório (Add file → Upload files, com o mesmo
> nome) — a Vercel repõe o site sozinha, no mesmo endereço. Nada de projetinho
> novo a cada mudança.
>
> **Precisa publicar sem GitHub?** Dá: vercel.com/drop arrastando os ARQUIVOS
> de dentro da `web/` (não a pasta, não um zip — a Vercel não abre zip).
> Confira na hora se os 5 entraram; foi por esse caminho que arquivos se
> perderam antes.

## 3.1 Qual endereço usar? (teste agora × endereço oficial)

Três caminhos possíveis — e a recomendação:

| Endereço | Quando usar | Vale a pena? |
|---|---|---|
| `SEU-PROJETO.vercel.app` (grátis, a Vercel cria sozinha) | **Testar agora** | ✅ **Sim** — 10–15 min, sem mexer em nada no seu site atual |
| `dagimarquei.dagivita.com.br` (subdomínio) | **Piloto / uso real** | ✅ Sim, na hora certa — mantém a sua marca e é grátis na Vercel |
| `dagivita.com.br/dagimarquei` (pasta dentro do site) | — | ❌ Não recomendado para o app |

Por que **não** publicar o app dentro de `dagivita.com.br/dagimarquei`:

- O app foi feito para morar na **raiz** de um endereço: ele lê a rota
  `/b/navalha-nobre` do começo do caminho e monta o comprovante do cliente a
  partir do domínio. Dentro de uma pasta do site, essas rotas quebram e seria
  preciso reescrever partes do código.
- O site dagivita.com.br **já está hospedado na própria Vercel** (projeto
  `dagivita`, confirmado em 14/11/2026) — mesmo assim, publicar o app dentro
  de uma pasta exigiria mexer no código do app (rotas e comprovante) **e** no
  repositório do site que está no ar. Risco desnecessário para obter o mesmo
  efeito de marca que o subdomínio entrega sem tocar em nada do site atual.
- O efeito "endereço com a minha marca" você consegue do jeito certo com o
  subdomínio, sem mexer no site atual.
- Dica: no site dagivita.com.br, deixe um **botão/link** apontando para o
  endereço do app — simples e resolve a descoberta.

**Resumo:** teste agora no endereço grátis da Vercel; quando for abrir para
clientes (piloto), ligamos `dagimarquei.dagivita.com.br` ao projeto.

### 3.1.1 Endereço oficial (piloto): ligar o subdomínio à Vercel

Usando a MESMA conta Vercel que já existe (projeto `dagivita` no ar):

1. Publique o app como um **projeto novo** (§3 — pelo GitHub), com o nome
   `dagimarquei`.
2. No projeto novo: *Settings → Domains* → digite `dagimarquei.dagivita.com.br`
   → *Add*. A Vercel mostra exatamente o que falta — e, se o DNS do domínio já
   for gerenciado pela Vercel, ela pode criar o registro sozinha.
3. Se ela pedir o registro na mão: no menu **Domains** (barra lateral da
   conta) → `dagivita.com.br` → *DNS Records* → adicione um **CNAME** com nome
   `dagimarquei` apontando para `cname.vercel-dns.com`. (Se o DNS do domínio
   estiver no registro.br/provedor onde você comprou, o mesmo CNAME vale lá.)
4. Costuma valer em minutos a poucas horas; o cadeado de segurança (HTTPS)
   sai sozinho. Teste: `https://dagimarquei.dagivita.com.br/b/navalha-nobre`.

O site atual (dagivita.com.br) não é tocado em nada — e o endereço
`.vercel.app` do projeto novo continua funcionando também (bom para testes).

> Requisitos já resolvidos: `config.js` com URL e publishable key do seu projeto
> (a chave pública é feita para ficar no navegador; o que protege os dados é a
> RLS do banco, validada).

## 4. O que ainda NÃO faz (por escopo, Fase 4)

- O cliente **consultar/cancelar/remarcar** pelo comprovante-link. O link já é
  gerado e guardado com segurança; a tela que o usa chega na Fase 4.
  Até lá, cancelamento é pelo WhatsApp da barbearia (como é hoje).
- Mensagens automáticas de WhatsApp (Bloco 4, pendente de decisão).

## 5. Problemas rápidos

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| "Configuração faltando" | `config.js` não está junto da página | Publicar/copiar `config.js` no mesmo lugar do `barbearia.html` |
| "Barbearia não encontrada" | slug errado na URL ou barbearia pausada | Conferir o slug no banco (`select slug from barbearias;`) |
| Grade sempre vazia | Profissional sem escala para o dia | Cadastrar a escala dele no painel (Fase 3) ou pelo banco |
| "Sem conexão" | Internet/Supabase pausado | Verificar o status do projeto no painel do Supabase |
