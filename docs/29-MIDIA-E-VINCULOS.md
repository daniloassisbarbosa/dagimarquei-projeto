# docs/29 — MÍDIA REFEITA + VÍNCULOS (galeria/logo/capa · plano↔cliente · venda↔cliente)

Pedido do dono (15/12/2026), depois do teste que deu «Failed to fetch» na galeria:

> «testei e está com erro na galeria · refeja a funcionalidade de
> incluir/remover/trocar logo e capa do painel · também reveja a
> funcionalidade da galeria (incluir/remover imagens); na tela do cliente
> precisa ter um botão "galeria" com as imagens com descrição · no cadastro
> de plano, add o cliente pelo cadastro de cliente (vínculo de verdade) ·
> ao selecionar uma venda, poder escolher cliente já cadastrado ou registrar
> como "venda informal"»

## O diagnóstico do «Failed to fetch» (fez o servidor cair?)

**Não era bug do sistema.** O teste do dono foi às **11:52** — DENTRO da janela
de manutenção do Supabase avisada antes (**11:15–12:15 de 15/12**). Sonda ao
vivo depois da manutenção provou tudo de pé:

| Checagem | Resultado |
|---|---|
| Buckets `logos` e `galeria` | existem (resposta «Object not found» = objeto inexistente; bucket inexistente responderia «Bucket not found») |
| Rota de upload do Storage | viva e protegida (anon → 403 RLS) |
| RPCs `painel_galeria_*` | vivas e revogadas do anon (401 42501 — régua) |
| Vitrine pública `galeria_fotos` | 200 com `[]` (vazia — o dono nunca conseguiu subir foto) |
| Gateway corta payload grande? | NÃO — POST de 1 MB e 5 MB atravessam |

Mesmo assim, o upload foi REFEITO para falhar menos e avisar melhor (§2).

## O que esta rodada entrega (tudo R$ 0, nada no Supabase — SÓ PUBLICAR)

| # | Recurso | Onde |
|---|---|---|
| 1 | **Upload refeito** — logo, capa, foto do serviço e galeria: a foto do celular é **compactada antes de subir** (lado maior 1600px; PNG com transparência continua PNG; JPEG ~85%), a **sessão é renovada** se perto de expirar, **falha de rede tenta 1× de novo** e a mensagem agora é clara: «Sem internet agora (ou o servidor está fora do ar). Confira o Wi-Fi e tente de novo.» | painel (todos os uploads) |
| 2 | **Logo e capa (incluir/remover/trocar)** — a folha Configuração continua com **Trocar logo · Remover · Adicionar/Trocar capa · Remover capa**, agora com o motor novo de upload | Configuração (topo do painel) |
| 3 | **Galeria (incluir/remover/trocar)** — mesma tela de sempre (+ Adicionar foto, legenda, ordem, ocultar, excluir) com o motor novo | Cadastros → Galeria |
| 4 | **Botão «Ver galeria» no site** — aparece no topo do site quando há fotos; toque **desce até a Galeria**; cada foto mostra a **descrição embaixo**; toque na foto abre em tela cheia com a legenda | site do cliente |
| 5 | **Venda com cliente do cadastro** — a folha Nova venda ganhou «Cliente da venda (opcional)»: busca cliente por nome/telefone, escolhe, ou deixa **«Venda informal»**. O cliente escolhido **vence** o cliente do atendimento (atendimento era do Bruno, venda para a Ana — tudo no registro certo) | Caixa → Nova venda |
| 6 | **Plano assina cliente ali mesmo** — folha do plano mostra **«Assinantes deste plano»** e uma busca «Assinar cliente (do cadastro de clientes)» com o dia de renovação. O vínculo nasce amarrado: `assinaturas_clientes.cliente_id` é **NOT NULL FK** (uma ativa por cliente — garantia no banco) | Cadastros → Planos |

**Sobre o vínculo que o dono pediu**: o banco JÁ amarra (a assinatura nunca
foi solta — nasceu por FK no SQL 25; a venda já tinha `cliente_id`). O que
faltava era a TELA oferecer — agora oferece nos dois lugares, sempre lendo do
**cadastro de clientes**, nunca digitando nome à mão.

## 1) Nada para rodar no Supabase nesta rodada

Se você AINDA NÃO rodou o **SQL 29 (lista de espera)** da rodada de ontem,
rode agora junto (guia docs/28 §1) — as telas de hoje já incluem a fila.

## 2) Publicar as telas (2 min)

Copiar para o GitHub (Vercel publica sozinho):

```
web/painel.html      ← upload novo + PDV com cliente + planos com assinatura
web/barbearia.html   ← botão Ver galeria + descrição nas fotos
web/sw.js            ← cache v9 (se ainda não publicou com a rodada docs/28)
```

## 3) Testar no celular (8 min)

**Painel do dono** (`/painel`):
1. **Cadastros → Galeria → + Adicionar foto** → escolher foto do celular (pode ser grande!) → «Enviando foto…» → «Foto adicionada à galeria». Se o Wi-Fi cair no meio, avisa «Sem internet agora…» e tenta 1× de novo sozinho.
2. Toque na foto → editar legenda/ordem, ocultar, **Excluir** (2 toques) — remover continua funcionando.
3. **Configuração** (toque no topo): **Trocar logo / Remover** e **Adicionar/Trocar capa / Remover** — cada um salva e o preview muda.
4. **Caixa → Nova venda**: bloco «Cliente da venda (opcional)» → **Escolher cliente do cadastro** → buscar por nome/telefone → escolher → finalizar → o recibo mostra «Cliente: nome». Sem escolher nada: «Venda informal — sem cliente no registro».
5. **Cadastros → Planos** → abrir um plano → «Assinantes deste plano» + busca → **Assinar nome** → ele entra na lista de assinantes do plano e o catálogo atualiza a contagem.

**Site do cliente** (`/b/navalha-nobre`):
6. Botão dourado **«Ver galeria»** no topo → desce até a Galeria.
7. Cada foto com descrição embaixo; toque abre em **tela cheia** com a legenda.
8. Casa sem fotos: botão some e o site fica como antes (nada quebra).

## 4) Regras e proteções (registro)

- **Mesma régua do servidor, nada mudou**: URL só vale se apontar para a pasta da própria casa; só o dono grava/exclui; casa suspensa não grava; funcionário não vê nada disso.
- **Compactação local** (no aparelho, antes de subir) — fotos grandes não param mais na rede lenta; PNG com transparência nunca vira fundo preto.
- **Venda informal é explícita**: cliente `null` no registro; a venda vinculada a cliente cadastrado aparece nos relatórios no nome dele.
- **Uma assinatura ativa por cliente** continua garantida no banco (o servidor recusa duplicar).

## 5) Evidências da construção (15/12/2026)

- Diagnóstico ao vivo `scripts/sonda_midia.py`: buckets + rota de upload + RPCs + vitrine — tudo verde (tabela acima).
- Validação estática `scripts/valida_midia_vinculos_local.py`: **30/30** (sintaxe JS real das 3 telas com node + marcas).
- E2E de UI `scripts/teste_midia_vinculos_ui.js`: **20/20** — login real de teste, RPCs e Storage interceptados com corpo capturado:
  - compactação: 3000×2000 / 6,5 MB → 1600×1067 PNG 36 KB (teste isolado);
  - PDV: cliente Ana escolhida **vence** o atendimento do Bruno (`p_cliente_id` capturado) e o recibo mostra «Cliente: Ana Souza»;
  - plano: «Assinar Carlos» chama `painel_assinatura_criar` com plano + dia 10 e atualiza as duas listas;
  - galeria: POST do Storage com corpo + RPC `painel_galeria_salvar` com URL da pasta da casa;
  - site: botão «Ver galeria» + legenda na grade + desce até a seção + lightbox com legenda;
  - captura: `scripts/site-01-midia-15-12.png`.
- Depois de publicar, avisar para eu rodar `scripts/sonda_rodada_15_12.py` e registrar NO AR.
