# DagiMarquei — Fase 2 (parte 1): motor do servidor do app do cliente

Guia curto. Tempo estimado: **2 minutos**.

## O que está sendo instalado

Duas funções que rodam **dentro do banco** e são o coração do app do cliente:

| Função | O que faz |
|---|---|
| `calcular_horarios_livres` | Recebe barbearia + dia + serviço + profissional e devolve só os horários **realmente vagos**, cruzando: horário de funcionamento, escala do profissional, folgas/bloqueios e agendamentos existentes |
| `criar_agendamento_publico` | Recebe a escolha do cliente (serviço, profissional, horário, nome, telefone) e cria tudo **numa única transação**: revalida tudo de novo (nunca confia no navegador), grava/encontra o cliente, grava o agendamento, registra o histórico e gera o token do link individual |

Por que assim: regra RN1 (zero conflitos) e princípio "o servidor é a autoridade" — o navegador só exibe o que o servidor calcula.

## Como rodar

1. No painel do Supabase, menu lateral: **SQL Editor → New query**.
2. Abra o arquivo **`supabase/03-funcoes-cliente.sql`** (deste pacote), copie TODO o conteúdo e cole.
3. Clique em **Run**. Deve responder `Success. No rows returned`.
   - Erro? Pare e me envie o texto do erro.

> **Sobre o `04-ajuste-fuso-demo.sql`:** correção pontual aplicada na instalação de 11/11/2026
> (os horários "de hoje/amanhã" do seed tinham ficado em UTC). Instalações novas **não** precisam
> dele — o `02-seed-demo.sql` já sai corrigido.

É só isso — nada mais precisa ser configurado (o `config.js` já está preenchido com o seu projeto).

## O que acontece depois

Assim que você confirmar que rodou, eu mesmo testo as duas funções via API contra o seu projeto:

1. **Horários livres** do Rafael, Lucas e Camila (inclusive o dia da folga da Camila — deve voltar vazio);
2. **Criação real de um agendamento** de teste (deve responder com o token do link);
3. **Segunda tentativa no mesmo horário** (deve ser recusada com `horario_ocupado`);
4. **Horário colado** (termina 15:30, próximo começa 15:30 — deve ser aceito, intervalos `[`);
5. Dados inválidos (telefone curto, serviço que o profissional não executa etc.).

**✅ Resultado (11/11/2026): 11/11 testes passaram** contra o projeto real.

Com o motor testado, construo a **interface do app** (`barbearia.html`): vitrine com seus dados reais, escolha de serviço/profissional, grade de horários vindos da função, confirmação com o link individual.

## Nota técnica (registrada no Registro Oficial v1.4)

As duas funções são PL/pgSQL `security definer`: a transação única exigida pela RN1
acontece inteira dentro do banco — o mecanismo mais direto e confiável de garantir
"tudo ou nada". Edge Functions (Deno) continuam na arquitetura para as fases que
exigem integração com serviços externos (ex.: Bloco 4 — WhatsApp). O princípio
aprovado D2.6-3 (servidor é a autoridade) permanece intacto.
