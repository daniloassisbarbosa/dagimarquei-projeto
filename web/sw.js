/* DagiMarquei — service worker mínimo: REDE PRIMEIRO (nunca serve tela velha) */
var CACHE = 'dagi-v17';
self.addEventListener('install', function (e) { self.skipWaiting(); });
self.addEventListener('activate', function (e) { e.waitUntil(self.clients.claim()); });
self.addEventListener('fetch', function (e) {
  var url = new URL(e.request.url);
  if (e.request.method !== 'GET' || url.origin !== location.origin) return;
  if (e.request.mode === 'navigate') {
    e.respondWith(fetch(e.request).catch(function () {
      return caches.match(e.request).then(function (r) { return r || Response.error(); });
    }));
    return;
  }
  if (/\.(png|jpg|jpeg|svg|ico)$/.test(url.pathname) || url.pathname === '/manifest.json') {
    e.respondWith(caches.open(CACHE).then(function (c) {
      return c.match(e.request).then(function (r) {
        var rede = fetch(e.request).then(function (resp) {
          if (resp && resp.ok) c.put(e.request, resp.clone());
          return resp;
        }).catch(function () { return r; });
        return r || rede;
      });
    }));
  }
});
