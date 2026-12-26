/* wibuyyyy store — service worker PWA + push notif order (FCM)
   Satu service worker untuk dua tugas, SENGAJA tidak pakai
   firebase-messaging-sw.js terpisah: dua SW rebutan scope yang sama
   bikin token push nyangkut ke SW yang salah (kelas bug token Haechi).
   Token FCM diambil web dengan registration sw.js ini, dan pesan
   data-only dari Edge Function notify-order ditampilkan di sini
   sekali saja + badge angka di ikon aplikasi admin. */
try {
  importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js");
  importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js");
  firebase.initializeApp({
    apiKey: "AIzaSyDF0W7yzJ38yk9uk90MPFd4fWAdTt3GYS4",
    authDomain: "wibuyyyy-store.firebaseapp.com",
    projectId: "wibuyyyy-store",
    storageBucket: "wibuyyyy-store.firebasestorage.app",
    messagingSenderId: "527792767674",
    appId: "1:527792767674:web:524080913c4d6288927883"
  });
  var wbMessaging = firebase.messaging();
  wbMessaging.onBackgroundMessage(function (payload) {
    var d = (payload && payload.data) || {};
    var judul = d.title || "Order baru masuk — WIbuyyyy";
    var isi = d.body || "Cek Admin > Rekapan ya.";
    var badgeJanji = Promise.resolve();
    try {
      if (self.navigator && self.navigator.setAppBadge) {
        badgeJanji = self.navigator.setAppBadge(1).catch(function () {});
      }
    } catch (e) {}
    return badgeJanji.then(function () {
      return self.registration.showNotification(judul, {
        body: isi,
        icon: "icon-192.png",
        badge: "icon-192.png",
        tag: d.tag || "wb-order",
        renotify: true,
        vibrate: [180, 80, 180],
        data: { url: d.url || "", kode: d.kode || "" }
      });
    });
  });
} catch (e) {
  /* Firebase gagal dimuat (offline saat install): PWA tetap jalan,
     push menyusul begitu SW ter-update dengan jaringan. */
}
self.addEventListener("notificationclick", function (e) {
  e.notification.close();
  var tujuan = (e.notification.data && e.notification.data.url) || "";
  /* hanya navigasi ke origin web ini sendiri — URL asing dari payload
     push tidak pernah dibuka dari notif admin */
  try {
    if (tujuan && new URL(tujuan).origin !== self.location.origin) tujuan = "";
  } catch (err) { tujuan = ""; }
  if (!tujuan) {
    try { tujuan = new URL("./?admin=1", self.registration.scope).href; }
    catch (err) { tujuan = "./?admin=1"; }
  }
  e.waitUntil(
    clients.matchAll({ type: "window", includeUncontrolled: true })
      .then(function (daftar) {
        for (var i = 0; i < daftar.length; i++) {
          var c = daftar[i];
          if ("focus" in c) {
            if ("navigate" in c) { try { c.navigate(tujuan); } catch (err) {} }
            return c.focus();
          }
        }
        return clients.openWindow(tujuan);
      })
  );
});

var WB_CACHE = "wibuyyyy-store-v12-notif-fix";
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
