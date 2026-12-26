/* wibuyyyy store — service worker PWA + push notif order + chat (FCM)
   Satu service worker untuk dua tugas, SENGAJA tidak pakai
   firebase-messaging-sw.js terpisah: dua SW rebutan scope yang sama
   bikin token push nyangkut ke SW yang salah (kelas bug token Haechi).
   Token FCM diambil web dengan registration sw.js ini, dan pesan
   data-only dari Edge Function notify-order ditampilkan di sini
   sekali saja + badge angka di ikon aplikasi admin.
   Push-nya prioritas tinggi (Urgency high) TTL pendek dari Edge
   Function (chat 300 detik, order 600 detik): begitu sampai sini
   notif langsung ditampilkan + getar mulai di denyut pertama,
   tidak ditahan/dijadwalkan apa pun di service worker. */
/* Pola getar notif: dikirim Edge Function di data.vibrate
   ("350,120,..."), cadangan per jenis kalau payload lama.
   Pola lama [180,80,180] terlalu pendek — di saku tidak kerasa,
   HP dikira tidak getar. Chat = 3 getar, order = 4 getar lebih
   panjang biar kebeda tanpa lihat layar. */
function wbPolaGetar(d) {
  var mentah = String((d && d.vibrate) || "").split(",");
  var pola = [];
  for (var i = 0; i < mentah.length && pola.length < 9; i++) {
    var n = parseInt(mentah[i], 10);
    if (isFinite(n) && n >= 0 && n <= 1000) pola.push(n);
  }
  if (pola.length >= 3) return pola;
  return (d && d.jenis) === "chat"
    ? [350, 120, 350, 120, 600]
    : [450, 120, 450, 120, 450, 120, 700];
}
function wbJumlahBadge(d) {
  var n = parseInt(d && d.badge, 10);
  return n > 0 ? n : 1;
}
/* Tampilkan notif + badge angka ikon Admin WB.
   Badge dipasang SESUDAH notif tampil: di Android badge ikon
   diturunkan launcher dari notifikasi aktif, memasang badge
   sebelum notifnya ada bikin angkanya ketimpa/hilang.
   Angka = chat belum dibaca dari server (data.badge),
   order baru = belum dibaca + 1. */
function wbTampilkanNotif(d, judul, isi) {
  /* icon = logo WB full-color buat panel notif; badge = siluet WB
     transparan buat status bar Android (badge cuma dibaca bentuk/
     alpha-nya — logo full-color opak tampil jadi kotak putih). */
  var ikon = "icon-192.png";
  var ikonStatus = "badge-wb.png";
  try {
    ikon = new URL("icon-192.png", self.registration.scope).href;
    ikonStatus = new URL("badge-wb.png", self.registration.scope).href;
  } catch (e) {}
  return self.registration.showNotification(judul, {
    body: isi,
    icon: ikon,
    badge: ikonStatus,
    tag: (d && d.tag) || "wb-order",
    renotify: true,
    silent: false,
    vibrate: wbPolaGetar(d),
    data: { url: (d && d.url) || "", kode: (d && d.kode) || "" }
  }).then(function () {
    try {
      if (self.navigator && self.navigator.setAppBadge) {
        return self.navigator.setAppBadge(wbJumlahBadge(d))
          .catch(function () {});
      }
    } catch (e) {}
  });
}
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
    var n = (payload && payload.notification) || {};
    var judul = d.title || n.title || "Order baru masuk — WIbuyyyy";
    var isi = d.body || n.body || "Cek Admin > Rekapan ya.";
    return wbTampilkanNotif(d, judul, isi);
  });
} catch (e) {
  /* Firebase gagal dimuat (offline saat install): PWA tetap jalan.
     Push tetap ditampilkan dari payload mentahnya biar panel HP
     tidak kosong dan browser tidak mencabut langganan push karena
     push tanpa notifikasi yang tampil. */
  self.addEventListener("push", function (e) {
    var d = {};
    try {
      var j = e.data ? e.data.json() : {};
      d = (j && (j.data || j.notification)) || {};
    } catch (err) {}
    e.waitUntil(wbTampilkanNotif(d,
      d.title || "Order baru masuk — WIbuyyyy",
      d.body || "Cek Admin > Rekapan ya."));
  });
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

var WB_CACHE = "wibuyyyy-store-v19-push-prioritas-ttl-pendek";
var WB_ASSETS = [
  "./",
  "./index.html",
  "./manifest.webmanifest",
  "./manifest-admin.webmanifest",
  "./icon-192.png",
  "./icon-512.png",
  "./badge-wb.png",
  "./logo-wb.webp",
  "./koyo-jogja-1menit30.mp3",
  "./assets/koyo-jogja-1menit30.mp3",
  "./assets/manifest.webmanifest",
  "./assets/manifest-admin.webmanifest",
  "./assets/logo-wb.webp",
  "./assets/icon-192.png",
  "./assets/icon-512.png",
  "./assets/badge-wb.png"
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
  /* Manifest + halaman SELALU segar dari jaringan. Dulu manifest kena
     cache-first di bawah: manifest lama yang start_url-nya lari ke
     root domain (../?admin=1 dari root repo) terus disajikan ke
     prompt instal walau zip baru sudah di-upload — aplikasi Admin WB
     hasil pasangnya membuka 404 GitHub Pages. Cache cuma cadangan
     offline. */
  var namaFile = url.pathname.split("/").pop() || "";
  if (namaFile === "manifest.webmanifest"
      || namaFile === "manifest-admin.webmanifest"
      || namaFile === "sw.js") {
    e.respondWith(
      fetch(e.request.url, { cache: "no-store", credentials: "same-origin" })
        .then(function (res) {
          if (res.ok) {
            var salin = res.clone();
            caches.open(WB_CACHE).then(function (c) { c.put(e.request, salin); });
          }
          return res;
        })
        .catch(function () { return caches.match(e.request); })
    );
    return;
  }
  if (e.request.mode === "navigate") {
    e.respondWith(
      fetch(e.request.url, { cache: "no-store", credentials: "same-origin" })
        .then(function (res) {
          if (res.ok) {
            var salin = res.clone();
            caches.open(WB_CACHE).then(function (c) { c.put("./index.html", salin); });
          }
          return res;
        })
        .catch(function () { return caches.match("./index.html"); })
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
