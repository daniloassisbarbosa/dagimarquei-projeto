# docs/42 — HOTFIX: cadastro de profissional dava «id vazio» (29/12/2026)

> Report do dono: Rafael (Seu Barba) testando o painel — ao cadastrar um
> profissional aparecia a mensagem de erro com **«id_vazio»**. sw **`dagi-v21`**.

---

## §1 — O que era e o que mudou

- **Sintoma:** em Cadastros → Equipe → «+ Novo profissional» → Salvar, o painel
  mostrava «Não deu certo - tente de novo. (id_vazio)» e não criava.
- **Causa:** o POST em `/rest/v1/profissionais` usava `apiSend` sem o cabeçalho
  `Prefer: return=representation`. Sem ele o PostgREST responde **201 com corpo
  vazio**, e o código esperava `l[0].id` para gravar os serviços do profissional
  → `id` virava `null` → `throw new Error('id_vazio')`.
- **Correção:** `apiSend` ganhou um parâmetro opcional de cabeçalhos extras (e
  repassa no retry de sessão); o POST de profissional envia
  `Prefer: return=representation` e aceita a linha devolvida (array ou objeto)
  para pegar o `id`. Os demais POSTs (serviços, escalas, bloqueios, clientes,
  vínculos em lote) não dependem da resposta e seguem iguais.
- **PWA:** `sw.js` cache **`dagi-v21`**.

### Validação
- Teste em navegador real (Chromium) com rede mockada: **7/7** — POST de
  profissional chamado, cabeçalho `Prefer: return=representation` presente,
  payload correto (`nome`, `cargo`, `barbearia_id`, `ordem_exibicao`, `ativo`),
  vínculo `profissional_servicos` usando o `id` devolvido (`p-novo-123`), toast
  «Profissional criado», lista da equipe recarregada com o profissional.
- Sintaxe JS do `painel.html` e `sw.js` OK. Deploy `89bb9be` (no ar em 29/12:
  MD5 do `/painel` = pacote, `sw.js` = `dagi-v21`).

---

## §2 — Teste no celular do Rafael

1. **Recarregue o painel** (feche/abra o app instalado ou puxe para atualizar;
   precisa pegar o `painel.html` novo + `dagi-v21`).
2. Cadastros → **Equipe** → **+ Novo profissional** → nome/cargo/WhatsApp →
   marcar os serviços que a pessoa executa → **Salvar**.
3. Deve aparecer «Profissional criado» e a pessoa na lista (com «N serviços»).
4. Abrir a pessoa → **Definir PIN** ou **Gerar convite** → testar login do
   profissional pela aba «Profissional».
5. Repetir com um segundo profissional e editar um existente (PATCH).
