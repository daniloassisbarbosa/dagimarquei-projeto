// DagiMarquei — Edge Middleware (Vercel) · M3: link bonito no WhatsApp (docs/39)
//
// O WhatsApp (e redes sociais) lê o HTML CRU, sem executar JavaScript.
// Como a vitrine é uma página estática única (/b/<slug> → /barbearia), o
// preview padrão não mostrava o nome/capa da casa. Este middleware roda só
// em /b/<slug>, busca o estabelecimento na vitrine pública do Supabase
// (URL + anon key públicas por design — as mesmas de web/config.js) e
// injeta <title>, description, Open Graph e Twitter Card no HTML servido.
// Sem custo, sem chave secreta e sem mudar nada do app (o HTML do
// /barbearia continua o mesmo; o JS da página segue funcionando igual).
// Se o Supabase falhar, entrega a página normal (degradação silenciosa).

const SUPABASE_URL = 'https://wmbuxyiopawlmfxfonep.supabase.co';
const SUPABASE_ANON_KEY = 'sb_publishable_V7RHcxjbdEpf0kqQp-a_tg_3OTARDe-';
const SITE = 'https://dagimarquei.vercel.app';
const IMG_PADRAO = SITE + '/icon-512.png';
const TIPO_ROT = { salao: 'Salão de beleza', manicure: 'Manicure', estetica: 'Studio de estética' };
const CSP = "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src 'self' https://fonts.gstatic.com data:; img-src 'self' data: blob: https://wmbuxyiopawlmfxfonep.supabase.co; connect-src 'self' https://wmbuxyiopawlmfxfonep.supabase.co; worker-src 'self'; manifest-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'; upgrade-insecure-requests";
const SEG_HEADERS = {
  'x-content-type-options': 'nosniff',
  'x-frame-options': 'DENY',
  'referrer-policy': 'strict-origin-when-cross-origin',
  'permissions-policy': 'camera=(), microphone=(), geolocation=(), payment=()',
  'strict-transport-security': 'max-age=31536000',
  'content-security-policy': CSP
};
function comSeg(resp) {
  const h = new Headers(resp.headers);
  Object.keys(SEG_HEADERS).forEach(function (k) { h.set(k, SEG_HEADERS[k]); });
  return new Response(resp.body, { status: resp.status, statusText: resp.statusText, headers: h });
}
function htmlSeg(html, extras) {
  const h = new Headers(Object.assign({
    'content-type': 'text/html; charset=utf-8'
  }, SEG_HEADERS, extras || {}));
  return new Response(html, { status: 200, headers: h });
}

function escAttr(v) {
  return String(v == null ? '' : v)
    .replace(/&/g, '&amp;').replace(/"/g, '&quot;')
    .replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

function absoluta(url) {
  if (!url) return '';
  const u = String(url).trim();
  if (!u) return '';
  if (/^https?:\/\//i.test(u)) return u;
  if (u.charAt(0) === '/') return SITE + u;
  return '';
}

function montarMeta(bar, urlSite) {
  const nome = (bar && bar.nome ? String(bar.nome) : '').trim() || 'DagiMarquei';
  const tipo = bar && TIPO_ROT[bar.tipo_negocio] ? TIPO_ROT[bar.tipo_negocio] : '';
  const titulo = nome + ' — Agende seu horário';
  const desc = nome + (tipo ? ' · ' + tipo : '') +
    (bar && bar.endereco ? ' — ' + bar.endereco : '') +
    '. Agende seu horário online em poucos toques, sem cadastro.';
  const img = absoluta(bar && bar.capa_url) || absoluta(bar && bar.logo_url) || IMG_PADRAO;
  const tags = [
    '<meta property="og:type" content="website">',
    '<meta property="og:site_name" content="DagiMarquei">',
    '<meta property="og:locale" content="pt_BR">',
    '<meta property="og:title" content="' + escAttr(titulo) + '">',
    '<meta property="og:description" content="' + escAttr(desc) + '">',
    '<meta property="og:url" content="' + escAttr(urlSite) + '">',
    '<meta property="og:image" content="' + escAttr(img) + '">',
    '<meta name="twitter:card" content="summary_large_image">',
    '<meta name="twitter:title" content="' + escAttr(titulo) + '">',
    '<meta name="twitter:description" content="' + escAttr(desc) + '">',
    '<meta name="twitter:image" content="' + escAttr(img) + '">',
    '<meta name="description" content="' + escAttr(desc) + '">'
  ].join('');
  return { titulo: titulo, tags: tags };
}

function injetar(html, meta) {
  let out = html.replace(/<meta\s+name=["']description["'][^>]*>\s*/i, '');
  if (/<title>[\s\S]*?<\/title>/i.test(out)) {
    out = out.replace(/<title>[\s\S]*?<\/title>/i,
      '<title>' + escAttr(meta.titulo) + '</title>');
  } else {
    out = out.replace(/<\/head>/i, '<title>' + escAttr(meta.titulo) + '</title></head>');
  }
  if (/<\/head>/i.test(out)) out = out.replace(/<\/head>/i, meta.tags + '</head>');
  return out;
}

async function buscarCasa(slug) {
  try {
    const u = SUPABASE_URL + '/rest/v1/barbearias?slug=eq.' +
      encodeURIComponent(slug) +
      '&ativo=eq.true&select=nome,tipo_negocio,logo_url,capa_url,endereco&limit=1';
    const r = await fetch(u, {
      headers: {
        apikey: SUPABASE_ANON_KEY,
        Authorization: 'Bearer ' + SUPABASE_ANON_KEY
      }
    });
    if (!r.ok) return null;
    const arr = await r.json();
    return Array.isArray(arr) && arr[0] ? arr[0] : null;
  } catch (e) {
    return null;
  }
}

export default async function middleware(request) {
  const url = new URL(request.url);
  const partes = url.pathname.split('/').filter(Boolean);
  const slug = (partes.length === 2 && partes[0] === 'b') ? partes[1] : null;

  const pagina = await fetch(new URL('/barbearia', url.origin), {
    headers: { accept: 'text/html' }
  });
  if (!slug) return comSeg(pagina);
  if (!pagina.ok) return comSeg(pagina);

  const bar = await buscarCasa(slug);
  if (!bar) return comSeg(pagina);

  const html = await pagina.text();
  if (!/<head[\s>]/i.test(html)) return htmlSeg(html);
  const urlSite = url.origin + '/b/' + encodeURIComponent(slug);
  const saida = injetar(html, montarMeta(bar, urlSite));
  return htmlSeg(saida, {
    'cache-control': 'public, max-age=0, s-maxage=120, stale-while-revalidate=600'
  });
}

export const config = {
  matcher: ['/b/:slug']
};
