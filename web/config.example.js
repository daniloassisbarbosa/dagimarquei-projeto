// ============================================================
// DAGIMARQUEI — configuração do app
// 1. Copie este arquivo para "config.js" (mesma pasta).
// 2. Preencha com os dados do Passo 5 do guia
//    docs/01-COMO-CONFIGURAR-SUPABASE.md
// 3. A publishable key (sb_publishable_..., sucessora da antiga "anon key"
//    eyJ...) é PÚBLICA por design — quem protege os dados é a RLS no banco
//    (Schema 01). NUNCA coloque aqui a secret key (sb_secret_...) nem a
//    service_role key.
// ============================================================

window.DAGI_CONFIG = {
  SUPABASE_URL: "https://SEU-PROJETO.supabase.co",
  SUPABASE_ANON_KEY: "COLE-AQUI-A-ANON-KEY"
};
