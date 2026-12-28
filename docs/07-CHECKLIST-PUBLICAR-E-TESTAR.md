# Checklist do dono — publicar, testar e ligar o domínio

Passo a passo completo do que VOCÊ faz, na ordem. Nada aqui mexe no seu site
dagivita.com.br. Os botões ficam em inglês — é normal (Sign Up, Deploy,
Settings, Domains). Tempo total: ~20 minutos.

Onde fazer: os passos 1–7 no **computador** (publicar); os passos 8–13 no
**celular**; os passos 14–17 de volta no **computador**.

---

## Parte 1 — Publicar o app na Vercel pelo GitHub (10 min, no computador)

> Método novo (14/11/2026): pelo GitHub. O arrastar direto na Vercel
> (vercel.com/drop) deixou arquivos pelo caminho em 3 tentativas — site no ar
> pela metade. No GitHub a tela mostra exatamente o que foi salvo.

1. No computador, localize a pasta extraída `dagimarquei-mvp` e abra a
   subpasta **`web/`** (tem que ter os 5 arquivos: `barbearia.html`,
   `painel.html`, `config.js`, `config.example.js`, `vercel.json`).
2. No GitHub (mesma conta do projeto dagivita), entre no repositório
   `dagimarquei` → github.com/daniloassisbarbosa/dagimarquei.
   - Repositório vazio? Botão **Add file → Upload files** → abra a `web/` →
     **Ctrl+A** → arraste os 5 arquivos → espere os 5 nomes na lista →
     **Commit changes**. (Arraste os arquivos, não a pasta.)
3. **Checkpoint**: o repositório deve listar os 5 arquivos soltos na raiz
   (sem pasta `web` dentro). Faltou algum? Repita o Upload files com ele.
4. Libere a Vercel (só na primeira vez): github.com → foto → *Settings* →
   *Applications* → aba *Installed GitHub Apps* → **Vercel** → *Configure* →
   *Repository access* → **Only select repositories** → adicione
   `dagimarquei` → *Save*.
5. Na Vercel (vercel.com, SUA conta — a do projeto `dagivita`):
   **Add New… → Project** → ache `dagimarquei` na lista → **Import**.
   - Não apareceu? Recarregue a página (F5); se ainda não, refaça o passo 4.
6. Não mexa em nenhuma opção da tela de configuração → **Deploy** → espere
   ~1 minuto até o "Congratulations".
7. Copie o endereço que apareceu (algo como `dagimarquei-xxx.vercel.app`) e
   guarde. **Pronto: o app está no ar.**
   - A raiz sem final mostra "This page doesn't exist" — normal: o app vive
     nos dois endereços completos testados a seguir.

## Parte 2 — Testar o app do cliente (5 min, no celular)

8. No celular, abra (troque SEU-ENDEREÇO pelo endereço do passo 7):
   `https://SEU-ENDEREÇO/b/navalha-nobre`
   - Confira: nome da barbearia, selo Aberto agora/Fechado, serviços com
     preços, time e política de cancelamento.
   - Faça UM agendamento completo: serviço → profissional → data e hora →
     seus dados (pode usar seu nome; telefone no formato `(11) 91234-5678`).
   - Na tela "Horário marcado!", toque em **Avisar por WhatsApp** para ver o
     comprovante que o cliente recebe.
   - (Opcional) Chrome → menu ⋮ → **Adicionar à tela inicial** — vira ícone
     de aplicativo.

## Parte 3 — Testar o painel com o SEU login (5 min, celular ou computador)

9. Abra `https://SEU-ENDEREÇO/painel.html` e entre com o SEU e-mail e senha
   (toque no **olhinho** do campo senha para conferir o que digitou).
10. **Na agenda**, toque num agendamento e teste os botões do cartão:
    - **Concluir ✓** (vira atendido);
    - **+ Pagamento** (escolha PIX/dinheiro, o valor, salve);
    - **Cancelar** e depois **Restaurar**;
    - **🕐 Histórico** (mostra o que aconteceu com o horário).
11. Toque em **"+ Novo agendamento"**: escolha cliente, serviço,
    profissional e horário → salve → confira que o cartão apareceu na agenda.
12. Toque no botão de **cadastros** (os 4 quadradinhos na barra de cima) e
    passe pelas 4 abas:
    - **Serviços**: crie um de teste (ex.: "Teste R$ 1,00 · 15 min") → edite
      o preço → exclua (2 toques no botão vermelho — é proposital).
    - **Equipe**: crie um profissional de teste e marque os serviços que ele
      executa. Abra um existente e desmarque um serviço.
    - **Horários**: escolha a pessoa, toque num dia da semana e mude o
      horário (ou marque folga). Depois "+ Marcar folga / bloqueio":
      escolha a pessoa ou "casa inteira", o período e salve.
    - **Clientes**: busque, crie um cliente de teste e toque em **"Marcar
      horário para este cliente"** — o formulário abre já preenchido.
13. Para fechar: abra o app do cliente de novo e veja o efeito do que você
    mudou (serviço desativado sumiu da vitrine, horário novo apareceu).

## Parte 4 — Ligar o subdomínio dagimarquei.dagivita.com.br (3 min + espera, no computador)

14. No painel da Vercel, entre no projeto `dagimarquei` → **Settings →
    Domains** → digite `dagimarquei.dagivita.com.br` → **Add**.
15. Dois cenários possíveis:
    - A Vercel cria o registro sozinha (se o DNS do domínio já for dela) —
      é só aceitar; OU
    - Ela pede o registro na mão: menu **Domains** (barra lateral da conta) →
      `dagivita.com.br` → **DNS Records** → adicione um **CNAME** com nome
      `dagimarquei` apontando para `cname.vercel-dns.com`.
16. Espere de minutos a poucas horas (o cadeado de segurança sai sozinho) e
    teste: `https://dagimarquei.dagivita.com.br/b/navalha-nobre`
    - **Esse passa a ser o link oficial** para divulgar. O endereço
      `.vercel.app` continua funcionando para testes.
    - Dica: no site dagivita.com.br, deixe um botão apontando para esse link.

## Parte 5 — Me reportar (1 min)

17. Me mande no chat: (a) o endereço que ficou, (b) o que funcionou,
    (c) print de qualquer tela diferente ou erro.

---

## Problemas rápidos

| O que apareceu | O que fazer |
|---|---|
| "Barbearia não informada" | Faltou o final do endereço — use sempre `…/b/navalha-nobre` |
| 404 mesmo com `…/b/navalha-nobre` completo | Faltou arquivo no ar. Confira no GitHub se os 5 estão na raiz; se estão, na Vercel entre no projeto → *Deployments* e veja se o último deploy terminou verde (Ready). Se refizer algo no GitHub, a Vercel publica sozinha em ~1 min |
| Deploy Ready (verde) mas `…/b/…` continua 404 | O destino da reescrita no `vercel.json` estava `"/barbearia.html"` — tem que ser `"/barbearia"` (sem `.html`). Abra o arquivo no GitHub (lápis), corrija a linha e faça Commit — a Vercel repõe sozinha |
| Grade de horários vazia | Profissional sem escala no dia — painel → Cadastros → Horários |
| "Configuração faltando" | O `config.js` não está na raiz do repositório — confira o passo 3 |
| Login não entra no painel ("E-mail ou senha incorretos" ou "e-mail não confirmado") | Conserto em 1 colagem: **Supabase → SQL Editor → New query** → abra o arquivo **`supabase/08-consertar-login-dono.sql`** do pacote, copie TODO, cole e **Run** → deve responder **"OK: login pronto"**. Isso confirma o e-mail, padroniza a senha e faz o vínculo de uma vez. Login de teste: `dono-teste@example.com` / `DagiTeste#2026kQ`. (Causa descoberta em 17/11: o usuário existia, mas ficou sem o **Auto Confirm User** na criação — o e-mail nunca foi confirmado; `dono@navalhanobre.com` era só o e-mail de exemplo do guia e nunca existiu) |
| Qualquer tela diferente | Print para mim |

## Observações

- Tudo que você agendar no teste fica no banco de verdade. Antes de abrir
  para clientes a gente roda o `supabase/99-limpar-testes.sql` para começar
  limpo (eu te lembro).
- Atualização de tela (ex.: o olhinho novo da senha): subir o arquivo novo
  no GitHub com o MESMO nome (**Add file → Upload files** ou lápis para
  editar) → Commit → a Vercel repõe o site sozinha em ~1 min, no mesmo
  endereço. Conferir depois se o arquivo aparece na lista do repositório
  (upload incompleto já aconteceu).
- Seu site dagivita.com.br não é tocado em nenhum passo.
- O endereço `.vercel.app` é o de teste; a marca oficial é o subdomínio da
  Parte 4.
