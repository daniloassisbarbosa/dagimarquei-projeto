# docs/21 — WhatsApp API: estrutura por estabelecimento (Bloco 4)

**Data: 11/12/2026** — decisão do dono: «cada estabelecimento vai usar a
integração com a API do WhatsApp para cada número — ou seja, **1 número
para cada estabelecimento**. Deixar pronta a estrutura, configurável e
editável pelo admin.» Custo: **R$ 0** (só estrutura — nada é enviado).

---

## §1 Como funciona (a arquitetura em 1 frase)

Cada casa tem **O SEU PRÓPRIO número** — **1 número = 1 instância =
1 configuração por estabelecimento** — guardado numa tabela nova
`whatsapp_configs` (unique por casa), que só o **admin da plataforma**
vê e edita, na aba **«WhatsApp API»** do admin.html.

- O número de **vitrine** (aquele do «Falar no WhatsApp» do site, campo
  `whatsapp` da casa) continua existindo e NADA tem a ver com a API —
  são coisas separadas.
- A tabela guarda por casa: interruptor (**ativo**), **provedor**
  (Evolution API auto-hospedada grátis / Meta Cloud API / Z-API / outro),
  **URL da API**, **chave da instância** (api_key — secreta), **instância**
  (nome/ID) e **número conectado**. Uma casa não toca na da outra.
- **Nada é enviado ainda.** Quando o envio do Bloco 4 (Módulo 2 —
  confirmação de agendamento) for autorizado — e só se for gratuito —,
  as funções novas usam o gancho `whatsapp_config_de(casa)` que já ficou
  pronto no banco. Estrutura hoje, mensagens depois.

## §2 O que fazer (2 passos, ~5 minutos)

### Passo 1 — Rodar o SQL 24 (1 minuto)

Abra `supabase/24-whatsapp-config.sql` → copie TUDO → SQL Editor do
Supabase → Run. Teste imediato no SQL Editor:

```sql
select public.admin_whatsapp_listar();   -- ok:true + casas[]
```

### Passo 2 — Publicar o admin.html (1 minuto)

Copie `web/admin.html` (+ `web/sw.js`, cache v4) para o GitHub — o
Vercel publica sozinho. Abra o admin: há uma 4ª aba, **WhatsApp API**.

## §3 Como configurar uma casa (a aba nova)

1. Aba **WhatsApp API** → cada casa aparece com a situação:
   **Não configurada** · **Desativada** · **Ativa · aguardando conexão** ·
   **Conectada** · **Erro**.
2. Toque **Configurar** na casa → folha com os campos da casa:
   integração (ativada/desativada), provedor, URL da API, chave,
   instância e número. **Salvar configuração** grava (entra no log de
   auditoria); **Conferir preenchimento salvo** roda o checklist do
   servidor e diz o que falta.
3. Para **ATIVAR** uma casa, o servidor exige o pacote completo
   (URL + chave + instância + número) — ativar pela metade não passa.
   Ativada, a casa fica «aguardando conexão» até o envio do Bloco 4
   existir de verdade.
- O número aceita com ou sem o 55, com ou sem máscara — o banco
  normaliza (ex.: `(11) 91234-5678` vira `5511912345678`).
- A chave fica atrás do olhinho (campo tipo senha) e **só o admin vê**
  — dono e funcionário nunca chegam perto (a tabela tem RLS sem
  política nenhuma; REST direto devolve zero linha).

## §4 Segurança (por que é seguro guardar chave lá)

- Tabela `whatsapp_configs`: **RLS ligada e SEM política** — nem anon,
  nem dono logado lê ou escreve por REST direto.
- Tudo pelas funções `admin_whatsapp_*` com **`admin_guard`** (admin +
  2FA no token) — as mesmas travas das abas existentes.
- Salvar grava no **log de auditoria** (`whatsapp_salvar` — quem, casa,
  provedor, número, status; a chave NÃO vai para o log).
- O gancho interno `whatsapp_config_de` tem EXECUTE revogado de todos —
  só as funções do próprio projeto (futuro Módulo 2) conseguem ler.

## §5 Problemas rápidos

- **Aba WhatsApp API diz «Não deu para carregar… rodou o SQL 24?»** —
  o SQL 24 ainda não foi rodado. Faça o Passo 1.
- **«Para ativar, preencha URL, chave, instância e número.»** —
  ligou o interruptor com o pacote incompleto. Complete e salve de novo.
- **«URL inválida»** — precisa começar com `http://` ou `https://`
  (sem barra no final — o banco arruma).
- **«WhatsApp inválido»** — número com menos de 10 dígitos. Use
  DDD + número.
- **Conferir preenchimento salva?** — Não: ele olha o que JÁ está
  salvo no banco. Salve antes de conferir.
- **Onde vejo as mensagens?** — Ainda em lugar nenhum: esta rodada é
  a ESTRUTURA. O envio (Módulo 2) é decisão futura do dono — quando
  autorizar, a configuração que está aqui já serve, nada se refaz.
