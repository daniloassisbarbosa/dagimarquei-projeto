# Fase 4A — ACESSO DO PROFISSIONAL AO PAINEL POR PIN

Guia do dono · 5–8 minutos · 1 colagem no Supabase + 1 arquivo no GitHub + testes no celular

---

## 1. O que este passo entrega

O painel passa a ter **duas entradas na tela de login**: **Parceiro** (seu e-mail + senha, como hoje) e **Profissional** (**PIN de 6 números** que você define). Quem entra pelo PIN vê **só a própria agenda**:

- Pode: ver a própria agenda, **Concluir ✓** (marcar atendimento), **+ Pagamento**, **Cancelar** os próprios, **+ Novo agendamento** (para si mesmo, com cliente novo), ver os horários ocupados da casa (sem nomes dos outros) e o **resumo das próprias comissões** (hoje · 7 dias · mês).
- Não pode: **Caixa, Cadastros, Restaurar cancelamento, agenda/clientes dos outros** — o servidor e o banco recusam, mesmo que alguém mexa na tela por fora.
- Auditado: cada ação do funcionário entra no histórico como origem **"funcionario"** com o nome dele.

Segurança do PIN: guardado **criptografado** (nunca em texto puro); **8 erros em 5 minutos bloqueiam o PIN por 10 minutos** (destrava sozinho; você também destrava redefinindo o PIN). PIN é **único** entre todos os profissionais.

---

## 2. Rodar agora (2 passos)

### Passo 1 — SQL no Supabase (1 colagem, 1 minuto)

1. Painel do Supabase → **SQL Editor** → **New query**.
2. Abra **`supabase/12-funcoes-profissional-pin.sql`**, copie **TUDO** (Ctrl+A, Ctrl+C), cole e **Run**. Não edita nada.
3. Idempotente: rodar de novo não duplica nada.
4. **Importante:** os PINs antigos dos dados de demonstração (1234/2345/3456) continuam funcionando — na primeira entrada o servidor migra o acesso sozinho. Para ficar padronizado, redefina os PINs pela tela (6 números).

### Passo 2 — Publicar o painel novo no GitHub (1 minuto)

1. Repositório `dagimarquei` → arquivo **`painel.html`** → Lápis (Edit) → apague tudo → cole o conteúdo do **`web/painel.html`** deste pacote → **Commit changes** (a Vercel repõe em ~1 minuto).
2. Só o `painel.html` muda neste passo. O app do cliente é o guia `docs/11`.

---

## 3. Usar (3 minutos, no celular)

1. Entre no painel com **SEU** acesso (Parceiro). Toque na **gaveta (Cadastros)** → **Equipe** → toque num profissional → vai aparecer **"PIN de acesso ao painel (Fase 4)"**.
2. Digite um PIN de 6 números → **Definir PIN** → o card passa a mostrar **"PIN ativo"**. **Passe o número à pessoa por WhatsApp** — o sistema nunca mostra o PIN de novo.
3. **Sair** → na tela de login toque na aba **Profissional** → digite o PIN → **Entrar**.
4. Confira: a barra mostra **"Painel do profissional · [nome]"**, sem gaveta e sem caixa; a agenda mostra os horários ocupados dos outros como **"Ocupado — outro profissional"** (sem nome); os cards do topo contam só o que é dele; aparece o **resumo de comissões** (hoje · 7 dias · mês).
5. Teste as ações: **Concluir ✓** num próprio → **+ Pagamento** → **Cancelar**; e tente **+ Novo agendamento**: o profissional já vem fixo em "Você".
6. Remover o acesso: Equipe → profissional → **Remover PIN** (2 toques). O histórico e os dados ficam intactos.

**Checkpoint de sucesso**: o profissional entra por PIN e NÃO vê caixa nem cadastros; você continua entrando pelo e-mail com tudo.

---

## 4. Validação já feita (parte da suíte 68/68)

Privilégios (anon não define PIN; prof_entrar liberado ao anon), PIN errado/curto/repetido/bloqueio/destrava, papel funcionário na sessão, RLS (só os próprios agendamentos, clientes, pagamentos e histórico; caixa invisível), ações (atender/pagar/cancelar próprios; dos outros recusados; restaurar só do dono; agendar para si + cliente novo; para outro recusado), caixa recusado ao funcionário, ocupações sem nomes, resumo com o % congelado, equipe_acessos, migração automática do PIN antigo, regressão completa do dono.

---

## 5. Problemas rápidos

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Login por PIN diz "PIN incorreto" | PIN não definido ou digitado errado | Confira em Equipe → profissional ("PIN ativo?") |
| "PIN está bloqueado por X minutos" | 8 erros em 5 minutos | Espere os minutos (destrava sozinho) ou redefina o PIN na Equipe |
| "Este PIN já está em uso" | Outra pessoa já usa esse número | Escolha outro PIN (são únicos) |
| Botão da gaveta ainda aparece para o funcionário | painel.html velho no navegador | Recarregar a página (ou limpar cache) |
| Funcionário diz "Você não tem permissão" | É o servidor protegendo (caixa/cadastros/dos outros) | Comportamento certo |
| Aparece "SQL 12" relacionado a erro | SQL 12 não rodou (ou pela metade) | Rodar o Passo 1 de novo (idempotente) |

---

## 6. O que vem depois

- **4B — link do cliente** (consultar/cancelar/remarcar): guia `docs/11-FASE4-PARTE4B-LINK-CLIENTE.md`.
- **Modo "Deus"**: esperando o Supabase resolver o 2FA (chamado aberto — checkpoint: QR code no /admin).
