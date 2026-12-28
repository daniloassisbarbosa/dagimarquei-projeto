# Fase 3, parte 2b — Cadastros pelo painel

Boa notícia: **nada para rodar no Supabase desta vez.** A segurança que
você já configurou (a RLS do schema 01) já autoriza o dono logado a
gerenciar os cadastros da PRÓPRIA barbearia — então esta parte é só
abrir a tela nova e usar.

---

## 1. O que este passo entrega

O painel (`web/painel.html`) ganhou um botão de **cadastros** na barra
superior (os 4 quadradinhos, ao lado do de atualizar). Ele alterna entre
a **Agenda** e a tela de **Cadastros**, que tem 4 abas:

| Aba | O que você faz |
|---|---|
| **Serviços** | Criar, editar preço/duração, desativar (sai da vitrine) e excluir |
| **Equipe** | Criar/editar profissional, cargo, WhatsApp, e marcar **quais serviços cada um executa** |
| **Horários** | A **escala semanal** de cada profissional (dia a dia, abre–fecha ou folga) + **folgas e bloqueios** (férias, feriado, compromisso — para uma pessoa ou para a casa inteira) |
| **Clientes** | Lista com busca, telefone e observação; criar, editar, excluir e **"Marcar horário"** com os dados já preenchidos |

Regras que continuam valendo (o servidor é quem garante):

- O que você desativar sai da vitrine do cliente na hora, mas o
  histórico não é apagado.
- **Excluir** só é permitido para cadastros sem agendamentos no
  histórico — se tem histórico, a tela sugere desativar (é o certo:
  o passado não desaparece — RN3).
- A escala usa **1 janela por dia** (abre–fecha), que é exatamente o
  que o motor de horários usa — nada de grade confusa.
- O que você salvar na escala ou em bloqueios vale na hora para o app
  do cliente: a grade de horários vagos recalcula sozinha.

## 2. Testar (3 minutos)

1. Abra `web/painel.html` e entre com o seu login.
2. Toque no botão de cadastros (quadradinhos na barra superior).
3. **Serviços**: crie um serviço de teste (ex.: "Teste R$ 1,00 · 15 min"),
   veja na lista, edite o preço e depois exclua (2 toques no botão
   vermelho — é proposital, evita exclusão por engano).
4. **Equipe**: crie um profissional de teste e marque os serviços que
   ele executa. Abra um existente (ex.: Rafael) e desmarque um serviço —
   ele já sai da lista no app do cliente.
5. **Horários**: escolha a pessoa nos quadradinhos, toque num dia da
   semana e mude o horário (ou marque folga). Depois em
   "+ Marcar folga / bloqueio": escolha a pessoa ou "casa inteira",
   o período e salve.
6. **Clientes**: busque por um nome, crie um cliente de teste e toque
   em **"Marcar horário para este cliente"** — o formulário de novo
   agendamento abre já preenchido.

Para conferir de verdade: abra `web/barbearia.html` (app do cliente)
e veja o efeito das mudanças na vitrine e na grade de horários.

## 3. Validação já feita

- **Banco (local, Postgres real com Supabase emulado): 22/22** —
  o dono logado cria/edita/exclui serviço, profissional (com vínculos),
  escala, bloqueio e cliente; **um segundo dono, de outra barbearia,
  não vê nem consegue alterar nada** (RLS usando/with check); o anônimo
  só vê a vitrine e **não escreve nada** (insert = permission denied);
  o banco recusa janela inválida (fecha antes de abrir) e telefone
  duplicado; e as funções da parte 1/2a continuam íntegras.
- **Tela (navegador real, Chromium): 26/26** — abrir/fechar cadastros,
  criar/editar/excluir serviço (exclusão de 2 toques), criar
  profissional com vínculos, desligar vínculo, PATCH de escala,
  folga por DELETE, criar/remover bloqueio, busca de clientes, erro
  amigável de telefone duplicado, pré-preenchimento do novo
  agendamento e **regressão da navegação da agenda**.
- Os defeitos encontrados nessa validação já estão corrigidos no
  código que você recebeu (descrição no registro oficial, §6.10).
- O teste final é com o SEU login — é abrir e usar.

## 4. O que vem depois

- **Parte 3** — caixa: despesas, comissões, fechamento do dia e
  estorno de pagamento.
- **Fase 4** — PIN dos funcionários + consulta/cancelamento pelo link
  individual (o token já nasce em todo agendamento).
- Opcional futura: editar o horário de funcionamento da CASA pelo
  painel (hoje o "abre–fecha" de cada dia da casa ainda é ajustado
  pelo Supabase — me avise se quiser isso antes da parte 3).
