# Fase 4D — SEGURANÇA DO PAINEL: sai por inatividade e pede senha de novo

## 1. O que este passo entrega

Pedido do dono em 20/11/2026 ("precisa pedir senha periodicamente… por segurança
precisa deslogar depois de um tempo, principalmente se houver inatividade"):

- **Inatividade: 15 minutos.** Quem estiver com o painel aberto e não tocar em
  nada por 15 minutos volta para a tela de login com o aviso
  *"Você saiu por inatividade. Entre de novo para continuar."*
- **Sessão máxima: 24 horas.** Mesmo usando sem parar, de 24 em 24 horas o painel
  pede a senha de novo: *"Por segurança, precisamos da sua senha de novo
  (a sessão dura 24 horas)."*
- **Vale para os dois acessos:** Parceiro (e-mail + senha) e Profissional (PIN).
- **Voltar para o app já checa:** abriu o painel depois de horas em background?
  No primeiro toque a checagem acontece ANTES de qualquer outra coisa — saiu por
  inatividade, aparece o login. Isso cobre o celular que ficou parado na agenda.
- **Nada é perdido do lado de lá:** deslogar não apaga agendamentos, histórico ou
  cadastros — é só a sessão. E o e-mail continua preenchido na tela de login para
  digitar só a senha (o mesmo "lembrar e-mail" de sempre).
- O botão **Sair** (canto da barra) continua igual: sai na hora.

## 2. Rodar agora (1 passo)

### Publicar o painel novo no GitHub (1 minuto)

1. Repositório `dagimarquei` → arquivo **`painel.html`** → Lápis (Edit) →
   apague tudo → cole o conteúdo do **`web/painel.html`** deste pacote →
   **Commit changes** (a Vercel repõe em ~1 minuto).
2. **Nada para rodar no Supabase** neste passo — é tudo na tela.

## 3. Testar (4 minutos, no celular ou no PC)

1. Entre no painel com SEU acesso.
2. **Deixe o painel aberto, sem tocar, por 15 minutos** → deve voltar ao login
   com o aviso de inatividade. (Para testar mais rápido: abra o painel no PC,
   toque no "relógio" do sistema e ande o relógio 16 minutos — ou simplesmente
   deixe o celular parado na agenda na hora do almoço.)
3. Entre de novo e **use normal por alguns minutos** → nada acontece (cada toque
   renova os 15 minutos).
4. **Sair** (botão da barra) → volta ao login na hora, como sempre.
5. Entre de novo e deixe o app em background por horas → ao voltar e tocar,
   aparece o login (inatividade).

## 4. Validação já feita

- Sintaxe do JS OK (node --check).
- O relógio de 24h **não é reiniciado** pelo renova-token automático: ele conta
  desde o último LOGIN com senha (renovar só estende o token interno do servidor,
  não a exigência de senha).
- Sessões antigas (de antes deste passo) migram sozinhas: a contagem de 24h começa
  a valer do primeiro uso depois da atualização — ninguém é deslogado à toa na hora.
- O timer só age com sessão aberta; na tela de login ele não faz nada.
- Regressão: botão Sair e o "lembrar e-mail" seguem funcionando como antes.

## 5. Problemas rápidos

| Situação | Causa provável | O que fazer |
|---|---|---|
| Deslogou quando você estava usando | Relógio do aparelho mudou de horário | Confira a hora/data do celular; entre de novo |
| Não deslogou após 15 min | `painel.html` antigo no ar | Confira o commit no GitHub e espere ~1 min |
| Pede senha sempre ao voltar | É o comportamento novo (background = inatividade) | É proposital — segurança pedida pelo dono |

## 6. Ajuste fino (se quiser)

Os tempos (15 min / 24 h) estão no começo do JavaScript do `painel.html`
(`INAT_MAX_MS` e `SESSAO_MAX_MS`). Para mudar (ex.: 10 minutos), pedir ao
suporte DagiMarquei que ajusta e você repete o passo 2.
