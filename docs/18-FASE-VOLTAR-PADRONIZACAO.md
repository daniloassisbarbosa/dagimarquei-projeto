# docs/18 — Botões de VOLTAR em tudo + padrão de fechar/abrir (UI/UX)

**Data: 04/12/2026** — fase construída a partir do seu pedido: «as páginas que
tem interação, precisam ter botões de voltar, caso o usuário clique errado» +
«verificar todas as interações de tela, no acesso do cliente, do parceiro e
admin» + «publicar e deixar padronizado com as melhores práticas de UI e UX».

---

## §1 O que mudou (resumo rápido)

**PADRÃO NOVO DE FECHAR — X no cabeçalho de TODAS as folhas (parceiro + admin)**
- Toda folha que abre de baixo (pagamento, cancelar, novo agendamento, serviço,
  equipe, cliente, folga, despesa, estorno, histórico, convite, avisos,
  configuração da barbearia, contrato, mensalidade, resumo, novo estabelecimento…)
  agora tem **cabeçalho com o título e um botão X** no canto direito.
- O X fica preso no topo (mesmo rolando a folha inteira, ele continua lá).
- Também fecham: clicar fora (fundo escurecido), **Esc** no teclado e o
  **botão Voltar do celular**.
- As folhas do admin que não tinham nenhum botão de sair (Contrato, Novo
  estabelecimento, Mensalidade, Marcar pago, Resumo) ganharam também
  **Fechar/Cancelar escrito** embaixo, igual às do parceiro.

**BOTÃO «‹ Voltar à agenda» — Cadastros, Caixa e Relatórios do parceiro**
- As três seções que ficam por cima da agenda agora têm **voltar VISÍVEL no
  topo** (antes só o pilarzinho de baixo, que ninguém sabe que volta ao tocar
  de novo).

**VOLTAR DO CELULAR (Android) acompanha o app — nos 3 acessos**
- **Cliente:** no agendamento, o Voltar do celular **recua uma etapa**
  (profissional → serviço) em vez de fechar o app; em «Meus agendamentos»
  volta para a home; só fecha o app de verdade quando está na home.
- **Parceiro:** Voltar fecha a folha aberta; se não tem folha, volta de
  Cadastros/Caixa/Relatórios para a agenda; só depois fecha o app.
- **Admin:** Voltar fecha a folha aberta.
- **2FA do admin:** tela nova tem **«Voltar para o login»** — quem não tem o
  código no momento não fica mais preso.

**CONSERTO DE DEFEITO achado pelos testes desta fase**
- A resposta atrasada do servidor **reabria sozinha uma folha que você já tinha
  fechado** (nos Avisos, no Novo agendamento e no Histórico). Corrigido: folha
  fechada é fechada — o aviso novo aparece no sino, não volta a abrir na cara.
- O «Fechar» agora fecha **na hora** e consome o Voltar do celular por baixo,
  sem correria de duplo toque.

**Nada mudou nos dados nem no servidor** — é uma fase só de tela (HTML/CSS/JS).
Nenhum SQL novo. Nenhuma função nova.

---

## §2 O que fazer (1 passo, ~2 minutos)

Copie **os 3 arquivos mudados** para o MESMO lugar do GitHub onde estão hoje:
- `painel.html`
- `barbearia.html`
- `admin.html`

**Também copie `sw.js`** (uma linha mudou — o número da versão do cache).

Aguarde o deploy do Vercel terminar (~1 minuto) antes de testar.

---

## §3 Testes no celular (na ordem)

1. **Avisos não voltam sozinhos:** abra o painel → toque o sino → feche com o
   X → espere 10 segundos → a folha **não** deve voltar a abrir sozinha.
2. **X em tudo:** abra Pagamento, Histórico, Novo agendamento, Configuração
   (toque no topo) — todas com **X no canto direito**, mesmo rolando para baixo.
3. **Voltar à agenda:** toque Cadastros → veja o «‹ Voltar à agenda» no topo →
   toque e volte. Idem Caixa e Relatórios.
4. **Voltar do celular no parceiro:** abra uma folha e aperte o Voltar do
   celular — fecha a folha; aperte de novo — volta da Caixa/Cadastros para a
   agenda; de novo — aí sim pode fechar o app.
5. **Voltar do celular no cliente:** comece a agendar, escolha um serviço e,
   na hora de escolher o profissional, aperte o Voltar do celular — deve voltar
   para a escolha do serviço (e não fechar o app).
6. **Admin:** abra uma folha (ex.: contrato de uma casa) — X no cabeçalho +
   «Fechar» embaixo.
7. **2FA do admin:** na tela do código, veja o «Voltar para o login» embaixo.

Se algo não bater com esta lista, me mande um print da tela que eu corrijo.

---

## §4 Problemas rápidos

- **«Voltar» do celular fecha o app dentro do agendamento:** o celular está
  mostrando a versão velha — feche TODAS as janelas do app e abra de novo
  (o service worker sempre busca a versão nova primeiro).
- **X não aparece nas folhas:** mesmo motivo — versão velha no cache; ou o
  upload do `painel.html` não chegou ao GitHub (confira o commit).
- **Folha piscou e voltou:** era o defeito dos avisos reabrindo sozinho —
  confirme que o `painel.html` novo está no ar (o X no cabeçalho é o sinal).
