-- ============================================================
-- DAGIMARQUEI — 20-funcoes-estabelecimento.sql
-- Fase ESTABELECIMENTO (pedido do dono em 20/11/2026): na tela do
-- parceiro, o topo (logo + nome) centralizado e clicável abre a
-- configuração — "editar o cadastro do estabelecimento, alterar
-- nome, logo, email, senha, dados de cadastro".
--
-- O que este arquivo entrega:
--   1) painel_salvar_estabelecimento(...) — o PARCEIRO salva os
--      dados da PRÓPRIA casa: nome, WhatsApp, endereço, Instagram,
--      Facebook e logo. Nada de contrato/slug/fuso por aqui — o
--      slug é o endereço do site (nunca muda) e contrato é do admin
--      (proteção do SQL 09 continua de pé).
--   2) Bucket 'logos' no Storage (público para leitura, 2 MB, só
--      PNG/JPG/WEBP) + política: o dono só grava/apaga dentro da
--      PASTA DA PRÓPRIA CASA (logos/<id-da-casa>/...).
--   3) painel_logo_pode_escrever(caminho) — a checagem que a
--      política usa (papel dono + pasta da própria casa).
--
-- E-mail e senha do acesso: ficam na tela (painel.html) direto com
-- o Supabase Auth (PUT /auth/v1/user) — não passam por aqui.
--
-- O WhatsApp é normalizado para o wa.me funcionar sempre: só
-- dígitos; se vier sem o "55" do país (10 ou 11 dígitos = DDD +
-- número), o 55 é acrescentado. O site usa esse número nos botões
-- "Falar no WhatsApp".
--
-- Ordem: rodar DEPOIS do 01 (schema) e do 12 (papéis). Idempotente.
-- ============================================================

-- ------------------------------------------------------------
-- 1) SALVAR OS DADOS DA CASA (só o parceiro da própria casa)
-- ------------------------------------------------------------
create or replace function public.painel_salvar_estabelecimento(
  p_nome       text,
  p_whatsapp   text,
  p_endereco   text,
  p_instagram  text,
  p_facebook   text,
  p_logo_url   text default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_bar   uuid;
  v_nome  text;
  v_zap   text;
  v_end   text;
  v_ig    text;
  v_fb    text;
  v_logo  text;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return jsonb_build_object('ok', false, 'erro', 'nao_autenticado');
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return jsonb_build_object('ok', false, 'erro', 'sem_permissao');
  end if;

  -- nome: 2 a 60 caracteres
  v_nome := btrim(coalesce(p_nome, ''));
  if length(v_nome) < 2 or length(v_nome) > 60 then
    return jsonb_build_object('ok', false, 'erro', 'nome_casa_invalido');
  end if;

  -- whatsapp: opcional; só dígitos; 10-13 dígitos; sem o 55, completa
  v_zap := regexp_replace(coalesce(p_whatsapp, ''), '\D', '', 'g');
  if v_zap = '' then
    v_zap := null;
  elsif length(v_zap) < 10 or length(v_zap) > 13 then
    return jsonb_build_object('ok', false, 'erro', 'whatsapp_invalido');
  elsif length(v_zap) < 12 then
    v_zap := '55' || v_zap;
  end if;

  -- textos livres: vazio vira nulo
  v_end := nullif(btrim(coalesce(p_endereco, '')), '');
  v_ig  := nullif(btrim(coalesce(p_instagram, '')), '');
  v_fb  := nullif(btrim(coalesce(p_facebook, '')), '');
  if v_end is not null and length(v_end) > 200 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_ig is not null and length(v_ig) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_fb is not null and length(v_fb) > 80 then
    return jsonb_build_object('ok', false, 'erro', 'texto_longo');
  end if;
  if v_ig is not null then
    v_ig := regexp_replace(v_ig, '^@+', '');
  end if;

  -- logo: só do próprio bucket, na pasta da própria casa
  v_logo := nullif(btrim(coalesce(p_logo_url, '')), '');
  if v_logo is not null then
    if length(v_logo) > 400
       or left(v_logo, 8) <> 'https://'
       or strpos(v_logo, '/storage/v1/object/public/logos/' || v_bar::text || '/') = 0 then
      return jsonb_build_object('ok', false, 'erro', 'logo_invalido');
    end if;
  end if;

  update public.barbearias
     set nome       = v_nome,
         whatsapp   = v_zap,
         endereco   = v_end,
         instagram  = v_ig,
         facebook   = v_fb,
         logo_url   = v_logo
   where id = v_bar;

  return jsonb_build_object('ok', true, 'estabelecimento', jsonb_build_object(
    'nome', v_nome, 'whatsapp', v_zap, 'endereco', v_end,
    'instagram', v_ig, 'facebook', v_fb, 'logo_url', v_logo));
end $$;

-- ------------------------------------------------------------
-- 2) A CHECAGEM DA POLÍTICA DO BUCKET
--    caminho = "<id-da-casa>/logo-<hora>.<ext>" — só o dono da
--    casa pode gravar/trocar/apagar dentro da pasta dele.
-- ------------------------------------------------------------
create or replace function public.painel_logo_pode_escrever(
  p_path text
)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_bar  uuid;
  v_pasta text;
begin
  v_bar := public.usuario_barbearia_id();
  if v_bar is null then
    return false;
  end if;
  if public.usuario_painel_papel() <> 'dono' then
    return false;
  end if;
  if p_path is null or strpos(p_path, '/') < 1 then
    return false;
  end if;
  v_pasta := split_part(p_path, '/', 1);
  begin
    return v_pasta::uuid = v_bar;
  exception when invalid_text_representation then
    return false;
  end;
end $$;

-- ------------------------------------------------------------
-- 3) BUCKET 'logos' (se o Storage existir — no Supabase sempre)
--    público para leitura · 2 MB · PNG/JPG/WEBP
-- ------------------------------------------------------------
do $$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('logos', 'logos', true, 2097152,
            array['image/png','image/jpeg','image/webp'])
    on conflict (id) do update
      set public = true,
          file_size_limit = 2097152,
          allowed_mime_types = array['image/png','image/jpeg','image/webp'];
  else
    raise notice 'schema storage ausente (ambiente local) — bucket logos pulado';
  end if;
exception when others then
  raise notice 'bucket logos: %', sqlerrm;
end $$;

-- ------------------------------------------------------------
-- 4) POLÍTICAS DO BUCKET (leitura pública; escrita só do dono,
--    só dentro da pasta da própria casa)
-- ------------------------------------------------------------
do $$
begin
  if not exists (select 1 from information_schema.tables
                  where table_schema = 'storage' and table_name = 'objects') then
    raise notice 'storage.objects ausente (ambiente local) — políticas puladas';
    return;
  end if;

  execute 'drop policy if exists logos_ler on storage.objects';
  execute 'create policy logos_ler on storage.objects
             for select to anon, authenticated
             using (bucket_id = ''logos'')';

  execute 'drop policy if exists logos_gravar on storage.objects';
  execute 'create policy logos_gravar on storage.objects
             for insert to authenticated
             with check (bucket_id = ''logos''
                         and public.painel_logo_pode_escrever(name))';

  execute 'drop policy if exists logos_trocar on storage.objects';
  execute 'create policy logos_trocar on storage.objects
             for update to authenticated
             using (bucket_id = ''logos''
                    and public.painel_logo_pode_escrever(name))
             with check (bucket_id = ''logos''
                         and public.painel_logo_pode_escrever(name))';

  execute 'drop policy if exists logos_apagar on storage.objects';
  execute 'create policy logos_apagar on storage.objects
             for delete to authenticated
             using (bucket_id = ''logos''
                    and public.painel_logo_pode_escrever(name))';
exception
  when others then
    raise notice 'políticas do bucket: %', sqlerrm;
end $$;

-- ------------------------------------------------------------
-- 5) QUEM PODE CHAMAR
-- ------------------------------------------------------------
revoke execute on function public.painel_salvar_estabelecimento(text,text,text,text,text,text) from public, anon, authenticated;
revoke execute on function public.painel_logo_pode_escrever(text)            from public, anon, authenticated;

grant execute on function public.painel_salvar_estabelecimento(text,text,text,text,text,text) to authenticated;
grant execute on function public.painel_logo_pode_escrever(text)             to authenticated;

-- ============================================================
-- FIM — 20-funcoes-estabelecimento.sql
-- ============================================================
