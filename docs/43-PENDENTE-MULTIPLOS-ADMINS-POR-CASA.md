# docs/43 — EM PAUTA: MAIS DE UM ADMINISTRADOR POR ESTABELECIMENTO (29/12/2026)

> Pedido do dono (29/12/2026): «verificar se o dono do estabelecimento ao acessar
> o painel precisa indicar um admin ou mais de um admin, pois ele pode ser o
> admin principal, mas pode ter a esposa trabalhando — os dois precisam ter
> acesso admin no mesmo estabelecimento. Anote isso; amanhã iremos pensar melhor
> sobre e como faremos isso futuramente.»
>
> **Nada foi implementado nesta rodada** — só verificação no código + anotação
> para decisão.

---

## §1 — O que existe hoje (verificado no código)

| Ponto | Situação atual |
|---|---|
| Criação da casa | O **admin da plataforma** (`/admin` → `admin_criar_estabelecimento`, SQL 09/34) cria a casa com **1 único acesso de dono**: e-mail + senha (usuário confirmado no Auth) + 1 linha em `usuarios_painel` com `papel='dono'`. A tela de sucesso mostra só esse e-mail/senha. |
| Login do painel | O dono entra com e-mail + senha. **Não existe etapa de “indicar administrador”** nem campo para adicionar outro admin. |
| Configuração do negócio | «Seu acesso ao painel» só permite alterar **o próprio** e-mail/senha de quem está logado. |
| Equipe | O dono cadastra **profissionais** e define PIN ou gera convite (SQL 12/15). Isso cria um acesso `papel='funcionario'` ligado a um profissional — **não é admin**: vê só a própria agenda/resumo, não abre Caixa, Relatórios, Cadastros nem Configuração. |
| Banco (`usuarios_painel`) | `user_id` é único (1 usuário = 1 casa), mas **não há limite de linhas por barbearia**; o `check` aceita `papel in ('dono','funcionario')`. Em tese, **2 linhas `papel='dono'` na mesma casa funcionariam** nas RLS e nas RPCs (todas checam `usuario_barbearia_id()` + `usuario_painel_papel()='dono'`, não o e-mail). |
| Limitações práticas p/ 2º admin | (1) Não há tela/RPC para criar o 2º dono (só SQL manual/cópia de auth user); (2) `admin_listar_estabelecimentos` e a **Ficha** mostram só **um** `dono_email` (`limit 1`); (3) `admin_redefinir_senha_dono` reseta só o **primeiro dono** (`order by criado_em limit 1`); (4) não existe “dono principal x auxiliar”, nem regra de remoção; (5) `usuario_barbearia_id()` usa `limit 1` e `user_id` é único — **um mesmo e-mail não pode ser admin de duas casas** também. |

**Conclusão:** hoje só existe **um acesso admin por estabelecimento** (o criado
pelo admin da plataforma). A esposa/sócio **não** consegue acesso admin pelo
painel; no máximo entraria como **funcionária (PIN)**, que é acesso operacional
restrito — não serve para administrar a casa junto.

---

## §2 — Perguntas para decidir amanhã

1. **Quantos admins por casa?** 1 principal + até X auxiliares? (limite ou livre?)
2. **Quem cadastra o 2º admin?**
   - **A)** Só o admin da plataforma (`/admin`) cria o e-mail+senha (mais simples e seguro para o piloto); ou
   - **B)** O próprio dono convida pelo painel (link/convite, a pessoa cria senha — mais autonomia, mais construção).
3. **Poderes iguais ou diferentes?** O 2º admin pode tudo que o dono pode (Caixa, Relatórios, Configuração, Equipe, Planos, Estoque)? Há algo exclusivo do “principal” (ex.: excluir casa, remover outro admin, mudar e-mail principal)? (Contrato/plano/WhatsApp API já são só do admin da plataforma.)
4. **E se a esposa também atender clientes?** Acesso único de admin com agenda própria, ou dois acessos separados (admin + PIN de profissional)? Hoje `papel` é um só (`dono` ou `funcionario`).
5. **Nome na interface:** “Administrador”, “Dono”, “Sócio” — evitar confusão com o **admin da plataforma** (`/admin`).
6. **Cobrança:** continua por casa (admins ilimitados/limite alto) — recomendação: sim, sem cobrança por usuário.

---

## §3 — Caminho sugerido (para discutir; NÃO construído)

- **Opção A (recomendada para já):** no `/admin`, na **Ficha do parceiro**, botão
  **«Adicionar administrador»** (e-mail + senha gerada, igual ao dono atual; log
  sem senha). A ficha lista **todos** os admins; **Redefinir senha** vira por
  admin escolhido; o dono principal não pode ser removido (só admin da
  plataforma). O banco já aceita múltiplos `dono` na mesma casa — mudança
  concentrada em SQL 38 (RPCs do admin) + `admin.html` + docs, sem mexer nas RLS.
- **Opção B (depois, se pedir):** convite de administrador pelo próprio painel
  (token 24h/link, pessoa cria senha) — mexe em Auth + nova tabela/RPC +
  telas + testes.
- **Independente da opção:** atualizar consultas que hoje assumem 1 dono
  (`dono_email` `limit 1` em `admin_listar_estabelecimentos`/`admin_ficha_estabelecimento`,
  `admin_redefinir_senha_dono`) e decidir se admin que também atende ganha
  vínculo de profissional no mesmo login.

---

## §4 — Registro

- Pedido anotado em 29/12/2026; **nenhum arquivo de código/SQL foi alterado**;
  apenas este documento + registro oficial/AGENTS.
- Próximo passo: decidir §2 amanhã; se aprovado, vira **SQL 38** + `admin.html`
  (+ `painel.html` se convite pelo dono) + guia `docs/44`.

---

## §5 — Direção registrada em 29/12/2026 (para planejar amanhã)

O dono complementou o pedido («vamos planejar depois, mas…»):

1. **1 administrador principal** por estabelecimento (o dono — hoje é o único
   `dono` criado pelo `/admin`).
2. **O dono pode atribuir permissões** a outros usuários da mesma casa.
3. Esses outros usuários (esposa, sócio, funcionário) **podem acessar via PIN**
   (não precisam obrigatoriamente ter e-mail+senha) e, com a permissão
   atribuída pelo dono, **podem acessar os dados admin** — ou seja, o acesso
   por PIN deixa de ser só “agenda própria” e passa a poder receber permissões
   administrativas escolhidas pelo dono.

**Leitura para o desenho futuro (a detalhar amanhã):** o modelo atual de
`papel` único (`dono` OU `funcionario`) não cobre isso — vamos precisar de
**1 principal + permissões por usuário** (ex.: funcionário/sócio com PIN +
conjunto de permissões que o dono liga/desliga). Ficam para decidir amanhã:
- **quais permissões existem** (ex.: agenda de todos, caixa, relatórios,
  cadastros de serviços/equipe, configuração do negócio, planos/estoque…);
- **quem concede/revoga** (dono principal; pode delegar?);
- **PIN x e-mail+senha**: o PIN identifica a pessoa e carrega as permissões
  dela; e-mail+senha continua para o principal;
- **limites/segurança**: o que permanece exclusivo do admin principal e do
  admin da plataforma (contrato/plano, WhatsApp API), auditoria (origem/ator
  no histórico) e regras de bloqueio/remoção de permissão;
- **se a pessoa também atende clientes** (esposa barbeira): permissões admin +
  agenda própria no mesmo acesso.

**Nada implementado** — direção apenas anotada para o planejamento.
