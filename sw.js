/* wibuyyyy store — service worker PWA
   Di zip/GitHub file ini ditaruh di ROOT repo (sejajar index.html)
   biar scope-nya mencakup seluruh web. Cache hanya file statis toko;
   data Supabase tidak pernah di-cache. */
var WB_CACHE = "wibuyyyy-store-v2";
var WB_ASSETS = [
  "./",
  "./index.html",
  "./assets/logo-wb.webp",
  "./assets/icon-192.png",
  "./assets/icon-512.png",
  "./assets/manifest.webmanifest"
];
self.addEventListener("install", function (e) {
  e.waitUntil(
    caches.open(WB_CACHE).then(function (c) { return c.addAll(WB_ASSETS); })
      .then(function () { return self.skipWaiting(); })
  );
});
self.addEventListener("activate", function (e) {
  e.waitUntil(
    caches.keys().then(function (keys) {
      return Promise.all(keys.map(function (k) {
        return k === WB_CACHE ? null : caches.delete(k);
      }));
    }).then(function () { return self.clients.claim(); })
  );
});
self.addEventListener("fetch", function (e) {
  var url = new URL(e.request.url);
  if (e.request.method !== "GET") return;
  /* API Supabase + WA selalu jaringan langsung, tidak di-cache */
  if (url.hostname.indexOf("supabase.co") > -1 || url.hostname === "wa.me") return;
  if (e.request.mode === "navigate") {
    e.respondWith(
      fetch(e.request).then(function (res) {
        var salin = res.clone();
        caches.open(WB_CACHE).then(function (c) { c.put("./index.html", salin); });
        return res;
      }).catch(function () { return caches.match("./index.html"); })
    );
    return;
  }
  e.respondWith(
    caches.match(e.request).then(function (hit) {
      return hit || fetch(e.request).then(function (res) {
        if (res.ok && url.origin === self.location.origin) {
          var salin = res.clone();
          caches.open(WB_CACHE).then(function (c) { c.put(e.request, salin); });
        }
        return res;
      });
    })
  );
});
