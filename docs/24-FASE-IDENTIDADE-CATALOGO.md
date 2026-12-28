# docs/24 — FASE IDENTIDADE & CATÁLOGO (capa + foto de serviço + galeria)

Pedido do dono (13/12/2026): «no painel o dono precisa ter acesso para fazer
upload de logo e fundo de logo (capa), seria interessante ter um catalogo com
foto ou galerias, algo assim».

O que esta fase entrega:

| # | Recurso | Onde |
|---|---|---|
| 1 | **Capa (fundo da logo)** — upload no painel, aparece como fundo do topo do site | Configuração (topo do painel) |
| 2 | **Foto do serviço** — upload na edição do serviço, aparece na vitrine do site | Cadastros → Serviços |
| 3 | **Galeria do site** — fotos com legenda/ordem/ocultar, dono gerencia | Cadastros → Galeria (aba nova) |
| 4 | **Logo no site** — o topo do site passou a mostrar a logo da casa (antes só iniciais) | automático |

---

## 1) Rodar o SQL no Supabase (1 min)

1. Abrir o **SQL Editor** do projeto no Supabase.
2. Copiar TODO o conteúdo de `supabase/27-identidade-catalogo.sql` e **Run**.
3. O que ele faz (tudo idempotente — pode rodar de novo sem quebrar):
   - `barbearias.capa_url` e `servicos.foto_url` (colunas novas);
   - `painel_salvar_estabelecimento` ganha `p_capa_url` (a assinatura antiga é aposentada);
   - tabela `galeria_fotos` (RLS: dono total na própria casa; vitrine pública só lê as ATIVAS de casa ativa);
   - bucket **`galeria`** no Storage (público para leitura, 4 MB, PNG/JPG/WEBP) — gravação/apagamento só do dono, só na pasta da própria casa (mesma régua do bucket `logos`);
   - RPCs `painel_galeria_listar` / `painel_galeria_salvar` / `painel_galeria_excluir` — **só o dono** (régua dos produtos, SQL 23).
4. A logo e a CAPA continuam no bucket `logos` (limite 2 MB); as fotos de serviço e da galeria vão no bucket `galeria` (limite 4 MB).

## 2) Publicar as telas (2 min)

Copiar para o GitHub (Vercel publica sozinho):

```
web/painel.html      ← capa na Configuração + foto do serviço + aba Galeria
web/barbearia.html   ← logo e capa no topo + fotos nos serviços + Galeria + tela cheia
web/sw.js            ← cache v7 (obrigatório junto)
```

**Ordem importa**: primeiro o SQL (§1), depois publicar. Se publicar antes,
as telas continuam funcionando (só a parte nova fica desligada — os selects
têm fallback e o painel avisa «Galeria ainda não ativada no servidor»).

## 3) Testar no celular (5 min)

**Painel do dono** (`/painel`, só o dono):
1. Topo → **Configuração**: fila nova da **capa** (Adicionar/Trocar/Remover, até 2 MB) abaixo da logo.
2. Subir uma capa → «Capa atualizada!» e o preview muda.
3. **Cadastros → Serviços** → abrir um serviço → **Adicionar foto** (até 4 MB) → «Foto do serviço atualizada!».
4. **Cadastros → Galeria** (aba nova) → **+ Adicionar foto** → escolher foto, legenda, ordem → «Foto adicionada à galeria».
5. Na galeria: tocar na foto → editar legenda/ordem, **ocultar** («Visível — ocultar do site»), **Excluir** (2 toques).
6. Tentar adicionar foto sem escolher arquivo → aviso «Escolha uma foto primeiro.».
7. Abrir o painel com um login de FUNCIONÁRIO → não existe aba Galeria, e o servidor recusa os RPCs (`so_dono`).

**Site do cliente** (`/b/<slug>` ou `dagimarquei.vercel.app/b/navalha-nobre`):
1. Topo mostra a **capa** como fundo (com sombra escura para o texto continuar legível) e a **logo** no lugar das iniciais.
2. **Serviços e preços**: os serviços com foto mostram a miniatura.
3. **Galeria** (entre «Nosso time» e «Bom saber»): grade 3×N; toque abre em **tela cheia**; toque fora fecha.
4. Foto oculta na galeria do painel some do site na hora (leitura pública só vê `ativo = true`).
5. Casa sem capa/fotos: site igual ao de antes (nada quebra).

## 4) Regras e proteções (registro)

- **Uma verdade só**: a URL de cada foto é validada no servidor — só vale se apontar para a **pasta da própria casa** (`galeria/<id-da-casa>/…` ou `logos/<id-da-casa>/…`). Casa A nunca grava na pasta da casa B.
- **Só o dono**: galeria é conteúdo público da marca — funcionário não vê a aba nem chama os RPCs (mesma régua dos produtos).
- **Trava do contrato**: casa suspensa não grava foto nova.
- **Site não quebra sem o SQL**: todos os selects novos têm fallback — publicado antes do SQL, a tela funciona sem a parte nova.
- **Limpeza**: ao trocar capa/foto do serviço/foto da galeria, o arquivo antigo é apagado do Storage pelo próprio painel.

## 5) Evidências da construção (12–13/12/2026)

- Suíte local `scripts/valida_catalogo_local.py`: **tudo certo** (SQL 6 políticas, RPCs, marcas e 20 IDs conferidos).
- E2E de UI `scripts/teste_catalogo_ui.js`: **19/19** — login real de teste, RPCs novos interceptados com payload realista, painel + site reais:
  - painel: aba Galeria com grade/legenda, editar salva pelo RPC, nova foto sem arquivo é bloqueada, foto do serviço na folha, capa na Configuração, logo intacta, zero pageerror;
  - site: logo no topo, capa como fundo, 2 fotos nos serviços, Galeria com 6 fotos, tela cheia abre/fecha, zero pageerror;
  - capturas: `scripts/painel-13-catalogo-galeria.png` e `scripts/site-01-catalogo.png`.
- Depois de rodar §1 + §2, avisar para eu rodar `scripts/sonda_fase_catalogo.py` e registrar NO AR.
