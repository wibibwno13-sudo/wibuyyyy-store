/* wibuyyyy store — service worker PWA
   File di GitHub/zip RATA di root: sw.js sejajar index.html,
   manifest.webmanifest, manifest-admin.webmanifest, icon-192.png,
   icon-512.png, logo-wb.webp — scope-nya mencakup seluruh web biar
   prompt Pasang Aplikasi langsung muncul. Daftar cache memuat nama
   rata root dulu, nama folder assets/ cuma cadangan preview; install
   per-file (allSettled): satu file gagal tidak menggagalkan SW.
   Data Supabase tidak di-cache. */
var WB_CACHE = "wibuyyyy-store-v10";
var WB_ASSETS = [
  "./",
  "./index.html",
  "./manifest.webmanifest",
  "./manifest-admin.webmanifest",
  "./icon-192.png",
  "./icon-512.png",
  "./logo-wb.webp",
  "./koyo-jogja-1menit30.mp3",
  "./assets/koyo-jogja-1menit30.mp3",
  "./assets/manifest.webmanifest",
  "./assets/manifest-admin.webmanifest",
  "./assets/logo-wb.webp",
  "./assets/icon-192.png",
  "./assets/icon-512.png"
];
self.addEventListener("install", function (e) {
  e.waitUntil(
    caches.open(WB_CACHE).then(function (c) {
      return Promise.allSettled(WB_ASSETS.map(function (u) { return c.add(u); }));
    }).then(function () { return self.skipWaiting(); })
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
