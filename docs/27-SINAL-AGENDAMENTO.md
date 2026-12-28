# docs/27 — BLOCO 1: SINAL NO AGENDAMENTO (anti no-show, R$ 0)

Fila aprovada pelo dono em 14/12 (docs/26 §2.1). O cliente responde
«Confirmar / Não posso ir» no link-comprovante que JÁ nasce em todo
agendamento — sem WhatsApp, sem gateway, sem job no banco (custo R$ 0).
Quem agendar de última hora (menos que a antecedência da casa) nasce
confirmado. Prazos editáveis pelo dono na Configuração.

---

## 1) Rodar o SQL no Supabase (1 min)

1. Abrir o **SQL Editor** do projeto no Supabase.
2. Copiar TODO o conteúdo de `supabase/28-sinal-agendamento.sql` e **Run**.
3. O que ele faz (tudo idempotente — pode rodar de novo sem quebrar):
   - `barbearias.sinal_antecedencia_min` (padrão 120) e `sinal_prazo_min` (padrão 30);
   - `agendamentos.sinal_status` (pendente/confirmado/recusado) + `sinal_resposta_em`;
   - **trigger**: nasce CONFIRMADO dentro da antecedência; remarcação recalcula;
   - RPC do cliente `cliente_sinal_responder` (link-comprovante, régua do SQL 13)
     com resposta gravada no histórico (eventos `sinal_confirmado`/`sinal_recusado`);
   - `cliente_consultar_agendamento` recriada devolvendo o sinal;
   - `painel_config_casa_obter/salvar` ampliados (prazos editáveis; a assinatura
     antiga do salvar é aposentada — o painel novo manda os 3 argumentos).

**Ordem importa**: primeiro o SQL (§1), depois publicar. Se publicar antes, as
telas continuam funcionando — a agenda refaz a leitura sem as colunas novas e
as pílulas ficam desligadas; o painel avisa «O SQL 28 (sinal) ainda não foi
rodado no servidor» ao salvar os prazos.

## 2) Publicar as telas (2 min)

Copiar para o GitHub (Vercel publica sozinho):

```
web/painel.html      ← pílulas + card «sinal» na agenda + prazos na Configuração
web/barbearia.html   ← cartaz Confirmar / Não posso ir no link-comprovante
web/sw.js            ← cache v8 (obrigatório junto)
```

## 3) Testar no celular (5 min)

**Painel do dono** (`/painel`):
1. Cartões da agenda ganham a pílula do sinal: **confirmou ✓** (verde),
   **não confirmou** (amarelo), **não pode ir ✕** (vermelho) — só em
   agendamentos futuros.
2. A linha de estatísticas ganha o card **sinal** (ex.: «1/3 · 1✕» =
   1 confirmou de 3 futuros, 1 recusou).
3. Configuração (topo) → seção **Sinal do agendamento**: prazos
   Antecedência (120) e Responder até (30) — alterar e **Salvar** →
   «Prazos do sinal salvos».
4. Login de FUNCIONÁRIO: pílulas aparecem, mas a Configuração dos prazos
   é exclusiva do dono (o servidor recusa com `so_dono`).

**Site do cliente** (abrir um link-comprovante — `Meus agendamentos` no site,
ou o comprovante salvo no celular):
1. O cartaz amarelo **«A casa pediu uma confirmação — você vai comparecer?»**
   com os botões **Vou comparecer ✓** / **Não posso ir** e a nota
   «Responda até 30 min antes do horário».
2. Tocar **Vou comparecer** → toast «Horário confirmado! Até logo.» e o
   cartaz vira verde **«Você confirmou este horário ✓»**.
3. Tocar **Não posso ir** → cartaz vermelho com o atalho de WhatsApp da casa
   e o convite para agendar outro horário.
4. Depois do prazo (30 min), os botões saem e a nota vira
   «Prazo de confirmação encerrado».
5. No painel, a pílula do cartão muda na hora (recarregue o dia).

## 4) O que NÃO faz parte (fila)

- Envio automático do sinal por WhatsApp — Bloco 4, standby do dono
  («aguardar primeiro cliente», docs/26 §1).
- Sinal Pix (depósito manual) — docs/26 §5 item 3, fila futura.
