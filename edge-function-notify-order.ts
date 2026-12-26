// ============================================================================
// Edge Function: notify-order — push notif order ke HP admin (FCM HTTP v1)
// wibuyyyy store · paste SELURUH file ini ke Supabase Dashboard >
// Edge Functions > notify-order > Code, lalu Deploy.
//
// WAJIB saat deploy: matikan "Verify JWT" (Enforce JWT verification = OFF).
// Alasan (ini bug yang bikin tes push Haechi ditolak server): web memakai
// publishable key (sb_publishable_...) yang BUKAN JWT, jadi gateway Supabase
// menolak panggilan checkout dengan 401 sebelum fungsi ini sempat jalan.
// Keamanan tidak hilang, karena fungsi ini memvalidasi sendiri:
//   - mode "order": kode order harus ada di wb2_orders, umurnya < 15 menit,
//     dan belum pernah di-push (notif_sent_at) — isi notif dibangun dari
//     data order di database, BUKAN dari kiriman browser buyer.
//   - mode "test": wajib login admin asli (JWT Auth) + wb2_is_admin().
//   - mode "chat": pesan buyer di chat web (patch-chat-web-26des.sql).
//     Id pesan harus ada di wb2_chat_messages, pengirimnya buyer, umurnya
//     < 15 menit, dan belum pernah di-push (notif_sent_at) — satu pesan
//     satu bunyi, isi notif dibangun dari pesan + ruang di database,
//     BUKAN dari kiriman browser buyer. Tag per ruang chat: pesan baru
//     dari buyer yang sama menggantikan notif lamanya di panel (tetap
//     bunyi tiap pesan) biar panel tidak banjir. Tap notif membuka
//     Admin > Chat langsung ke ruang buyer itu (?admin=1&chat=<room>).
//   - getar + badge: payload membawa pola getar (chat 3 getar, order
//     4 getar panjang — pola lama 180ms tidak kerasa di saku) dan
//     angka badge ikon Admin WB = total chat belum dibaca
//     (+1 khusus order baru). Service worker yang menampilkan
//     notifnya memasang getar + badge itu; web yang lagi dibuka
//     (foreground) memakai pola + angka yang sama. Deploy ulang
//     file ini biar getar/badge versi baru jalan (secret sama).
//   - prioritas tinggi + TTL pendek (anti delay): webpush Urgency
//     "high" (setara prioritas tinggi FCM buat token web/PWA —
//     blok android tidak dipakai karena token Admin WB itu token
//     web Chrome, bukan aplikasi native) + TTL chat 300 detik /
//     order 600 detik / tes 180 detik (dulu 86400 = 24 jam, push
//     yang ketahan antrean bisa datang telat beruntun). Chat juga
//     pakai header Topic per ruang: pesan yang masih antre di FCM
//     digantikan pesan terbaru ruang yang sama, panel tidak banjir
//     notif basi. Tradeoff jujur: HP admin offline/Doze lebih lama
//     dari TTL = push kedaluwarsa, tidak dikirim telat — chat/order
//     tetap tersimpan dan kelihatan begitu Admin dibuka.
//   - server tidak berurutan lagi: query token + hitung badge +
//     OAuth Google jalan PARALEL bareng validasi pesan/order, bukan
//     antre 6x bolak-balik sesudahnya. Itu memangkas jeda antara
//     buyer pencet Kirim dan FCM menerima push.
// Secret yang harus diisi Wibi sendiri (Edge Functions > Secrets):
//   FIREBASE_SERVICE_ACCOUNT = isi file JSON private key dari Firebase
//   Console > Project settings > Service accounts > Generate new private key.
//   Paste apa adanya (boleh JSON mentah, boleh base64). JANGAN taruh di web,
//   JANGAN kirim ke chat siapa pun.
// SUPABASE_URL / SUPABASE_ANON_KEY / SUPABASE_SERVICE_ROLE_KEY otomatis ada.
// ============================================================================

import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

function rp(n: number): string {
  return "Rp" + Math.round(Number(n) || 0).toLocaleString("id-ID");
}

// --- Service account: terima JSON mentah / base64 / private_key \n literal --
interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

function parseServiceAccount(): ServiceAccount {
  const raw = (Deno.env.get("FIREBASE_SERVICE_ACCOUNT") || "").trim();
  if (!raw) {
    throw new Error(
      "Secret FIREBASE_SERVICE_ACCOUNT belum diisi di Supabase Edge Functions > Secrets.",
    );
  }
  let teks = raw;
  if (!teks.startsWith("{")) {
    try {
      teks = atob(teks.replace(/\s+/g, ""));
    } catch {
      throw new Error(
        "Secret FIREBASE_SERVICE_ACCOUNT bukan JSON dan bukan base64 yang valid.",
      );
    }
  }
  let sa: Record<string, string>;
  try {
    sa = JSON.parse(teks);
  } catch {
    throw new Error(
      "Secret FIREBASE_SERVICE_ACCOUNT tidak bisa dibaca sebagai JSON. Paste isi file private key apa adanya, utuh dari { sampai }.",
    );
  }
  const privateKey = String(sa.private_key || "").replace(/\\n/g, "\n");
  if (!sa.project_id || !sa.client_email || !privateKey.includes("PRIVATE KEY")) {
    throw new Error(
      "Secret FIREBASE_SERVICE_ACCOUNT kurang lengkap: wajib ada project_id, client_email, private_key.",
    );
  }
  return {
    project_id: String(sa.project_id),
    client_email: String(sa.client_email),
    private_key: privateKey,
  };
}

// --- OAuth2 Google dari service account (JWT RS256 via WebCrypto) ----------
let tokenCache: { value: string; exp: number } | null = null;

function b64url(data: Uint8Array | string): string {
  const bytes = typeof data === "string"
    ? new TextEncoder().encode(data)
    : data;
  let bin = "";
  bytes.forEach((b) => (bin += String.fromCharCode(b)));
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function accessToken(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (tokenCache && tokenCache.exp > now + 60) return tokenCache.value;

  const pem = sa.private_key
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der.buffer as ArrayBuffer,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = `${header}.${claims}`;
  const sig = new Uint8Array(
    await crypto.subtle.sign(
      "RSASSA-PKCS1-v1_5",
      key,
      new TextEncoder().encode(unsigned),
    ),
  );
  const jwt = `${unsigned}.${b64url(sig)}`;

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || !data.access_token) {
    throw new Error(
      "Google menolak service account Firebase (" + res.status + "): " +
        (data.error_description || data.error || "cek secret FIREBASE_SERVICE_ACCOUNT"),
    );
  }
  tokenCache = {
    value: data.access_token,
    exp: now + (Number(data.expires_in) || 3600),
  };
  return tokenCache.value;
}

// --- Kirim 1 push data-only ke 1 token --------------------------------------
// Data-only (tanpa blok notification) itu disengaja: service worker web yang
// menampilkan notifnya sekali saja + badge ikon. Kalau blok notification
// ikut dikirim, browser menampilkan sendiri DAN service worker menampilkan
// lagi = notif dobel.
async function kirimKeToken(
  sa: ServiceAccount,
  oauth: string,
  token: string,
  data: Record<string, string>,
  ttlDetik: number,
  topic?: string,
): Promise<{ ok: boolean; status: number; kode: string; pesan: string }> {
  const message: Record<string, unknown> = {
    token,
    data,
    webpush: {
      // Urgency high = prioritas tinggi FCM buat web push: HP dibangunkan
      // sekarang juga (tembus Doze), bukan ditahan antrean hemat baterai.
      // TTL pendek: lewat dari itu push kedaluwarsa, tidak datang telat.
      headers: {
        Urgency: "high",
        TTL: String(ttlDetik),
        ...(topic ? { Topic: topic.slice(0, 32) } : {}),
      },
      ...(data.url && data.url.startsWith("https://")
        ? { fcm_options: { link: data.url } }
        : {}),
    },
  };
  const res = await fetch(
    `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${oauth}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ message }),
    },
  );
  const body = await res.json().catch(() => ({}));
  if (res.ok) return { ok: true, status: res.status, kode: "OK", pesan: "" };
  const err = body?.error || {};
  const detail = Array.isArray(err.details) ? err.details[0] : null;
  return {
    ok: false,
    status: res.status,
    kode: String(detail?.errorCode || err.status || "FCM_ERROR"),
    pesan: String(err.message || res.statusText || ""),
  };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ ok: false, msg: "POST saja." }, 405);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") || "";
  if (!supabaseUrl || !serviceKey) {
    return json({ ok: false, msg: "Env Supabase belum lengkap di Edge Function." }, 500);
  }
  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false },
  });

  let body: Record<string, unknown> = {};
  try {
    body = await req.json();
  } catch {
    return json({ ok: false, msg: "Body harus JSON." }, 400);
  }
  const mode = String(body.mode || "order");
  // URL tujuan notif TIDAK PERNAH diambil dari kiriman browser: buyer yang
  // checkout bisa mengarang link phishing yang kebuka saat admin tap notif.
  // Selalu alamat admin toko yang tetap ini (ganti di sini kalau domain pindah).
  const urlAdmin = "https://wibibwno13-sudo.github.io/wibuyyyy-store/?admin=1";

  // --- Jalan paralel sejak awal (anti delay) ---------------------------------
  // Token perangkat, hitungan badge, dan OAuth Google TIDAK menunggu
  // validasi pesan/order selesai — tiga-tiganya jalan bareng validasi di
  // bawah, jadi sesudah klaim atomik push bisa langsung dikirim ke FCM.
  // Dulu semuanya berurutan: pesan -> ruang -> token -> OAuth -> klaim ->
  // badge -> FCM, jedanya kerasa di HP admin. Promise.resolve(...) penting:
  // query Supabase baru benar-benar jalan begitu di-then, menyimpan builder
  //-nya saja tidak mengirim apa-apa. Error OAuth ditampung dulu, baru
  // dilaporkan sesudah validasi lolos (urutan pesan error tetap sama).
  const janjiToken = Promise.resolve(
    admin.from("wb2_notif_tokens").select("token"),
  );
  const janjiBadge = Promise.resolve(
    admin.from("wb2_chat_rooms").select("unread_admin").neq("status", "arsip"),
  );
  // Validasi gagal = dua janji ini tidak pernah di-await; pasang penampung
  // biar penolakan jaringannya tidak jadi unhandled rejection.
  janjiToken.catch(() => {});
  janjiBadge.catch(() => {});
  const janjiFirebase = (async () => {
    const sa = parseServiceAccount();
    const oauth = await accessToken(sa);
    return { sa, oauth };
  })().then(
    (v) => ({ ok: true as const, sa: v.sa, oauth: v.oauth, pesan: "" }),
    (e) => ({
      ok: false as const,
      sa: null,
      oauth: "",
      pesan: e instanceof Error ? e.message : String(e),
    }),
  );

  // --- Bangun isi notif ------------------------------------------------------
  let judul = "";
  let isi = "";
  let kodeOrder = "";
  let klaimOrder = false;
  let klaimChatId = 0;
  let jenis = mode === "chat" ? "chat" : "order";
  let roomChat = "";
  let badgeChat = 0;

  if (mode === "test") {
    // Tes push wajib login admin asli — publishable key saja tidak cukup.
    const auth = req.headers.get("Authorization") || "";
    const jwt = auth.replace(/^Bearer\s+/i, "").trim();
    if (jwt.split(".").length !== 3) {
      return json({
        ok: false,
        msg: "Tes push wajib login admin dulu di web (?admin=1), baru pencet Tes Push Asli.",
      }, 401);
    }
    const userClient = createClient(supabaseUrl, anonKey, {
      auth: { persistSession: false },
      global: { headers: { Authorization: `Bearer ${jwt}` } },
    });
    const { data: isAdmin, error: errAdmin } = await userClient.rpc("wb2_is_admin");
    if (errAdmin || isAdmin !== true) {
      return json({
        ok: false,
        msg: "Akun login ini bukan admin toko, tes push ditolak server.",
      }, 403);
    }
    judul = "Tes notif WIbuyyyy berhasil";
    isi = "Push order sudah nyambung ke HP ini — harusnya bunyi + getar + badge angka di ikon Admin WB. Order/chat baru bakal kayak gini.";
    kodeOrder = "TES";
  } else if (mode === "order") {
    kodeOrder = String(body.kode || "").trim().toUpperCase();
    if (!/^ORD-[A-Z0-9]{4,12}$/.test(kodeOrder)) {
      return json({ ok: false, msg: "Kode order tidak valid." }, 400);
    }
    const { data: order, error } = await admin
      .from("wb2_orders")
      .select("kode,total,data,created_at,notif_sent_at")
      .eq("kode", kodeOrder)
      .maybeSingle();
    if (error) {
      return json({
        ok: false,
        msg: "Gagal membaca order: " + error.message +
          " (patch-notif-order-26des.sql sudah di-Run?)",
      }, 500);
    }
    if (!order) return json({ ok: false, msg: "Order tidak ditemukan." }, 404);
    if (order.notif_sent_at) {
      return json({ ok: true, sudahTerkirim: true, terkirim: 0, msg: "Push order ini sudah pernah dikirim." });
    }
    const umurMs = Date.now() - new Date(order.created_at).getTime();
    if (umurMs > 15 * 60 * 1000) {
      return json({ ok: false, msg: "Order sudah lebih dari 15 menit, push tidak dikirim ulang." }, 410);
    }
    const d = (order.data || {}) as Record<string, unknown>;
    const items = Array.isArray(d.items) ? d.items as Record<string, unknown>[] : [];
    const ringkas = items
      .map((it) => `${String(it.nama || "App")} ${String(it.varian || "")}`.trim() +
        (Number(it.qty) > 1 ? ` x${Number(it.qty)}` : ""))
      .join(", ");
    judul = "Order baru masuk — " + kodeOrder;
    isi = `${String(d.nama || "Buyer")} · ${ringkas || "cek rekapan"} · ${rp(Number(order.total))} · Belum Bayar, cek stok lalu kirim payment di WA.`;
    klaimOrder = true;
  } else if (mode === "chat") {
    const pesanId = Number(body.pesanId);
    if (!Number.isInteger(pesanId) || pesanId <= 0) {
      return json({ ok: false, msg: "Id pesan chat tidak valid." }, 400);
    }
    const { data: pesan, error } = await admin
      .from("wb2_chat_messages")
      .select("id,room_id,sender,teks,gambar,order_kode,created_at,notif_sent_at")
      .eq("id", pesanId)
      .maybeSingle();
    if (error) {
      return json({
        ok: false,
        msg: "Gagal membaca pesan chat: " + error.message +
          " (patch-chat-web-26des.sql sudah di-Run?)",
      }, 500);
    }
    if (!pesan) return json({ ok: false, msg: "Pesan chat tidak ditemukan." }, 404);
    if (pesan.sender !== "buyer") {
      return json({ ok: false, msg: "Push chat hanya buat pesan buyer." }, 400);
    }
    if (pesan.notif_sent_at) {
      return json({ ok: true, sudahTerkirim: true, terkirim: 0, msg: "Push pesan ini sudah pernah dikirim." });
    }
    const umurMs = Date.now() - new Date(pesan.created_at).getTime();
    if (umurMs > 15 * 60 * 1000) {
      return json({ ok: false, msg: "Pesan sudah lebih dari 15 menit, push tidak dikirim ulang." }, 410);
    }
    const { data: ruang } = await admin
      .from("wb2_chat_rooms")
      .select("nama,kode,status,unread_admin")
      .eq("id", pesan.room_id)
      .maybeSingle();
    const namaBuyer = String(ruang?.nama || "Buyer");
    roomChat = String(pesan.room_id);
    if (pesan.order_kode) {
      judul = "Order via chat — " + pesan.order_kode;
      isi = `${namaBuyer} checkout via chat web. Buka Admin > Chat buat konfirmasi stok + kirim payment.`;
      kodeOrder = String(pesan.order_kode);
    } else {
      judul = "Chat baru — " + namaBuyer;
      const teks = String(pesan.teks || "").replace(/\s+/g, " ").trim();
      isi = teks
        ? teks.slice(0, 180)
        : "📷 Mengirim gambar (cek Admin > Chat).";
    }
    klaimChatId = pesanId;
  } else {
    return json({ ok: false, msg: "Mode tidak dikenal." }, 400);
  }

  // --- Token perangkat admin (sudah jalan paralel sejak awal) ----------------
  const { data: rows, error: errToken } = await janjiToken;
  if (errToken) {
    return json({
      ok: false,
      msg: "Gagal membaca token notif: " + errToken.message +
        " (patch-notif-order-26des.sql sudah di-Run?)",
    }, 500);
  }
  const tokens = (rows || []).map((r: { token: string }) => r.token).filter(Boolean);
  if (!tokens.length) {
    return json({
      ok: true,
      terkirim: 0,
      msg: "Belum ada HP admin yang izinkan notif. Buka Admin > Promo > Izinkan Notif di HP Ini dulu.",
    });
  }

  // --- Firebase: secret + OAuth dicek SEBELUM order diklaim terkirim --------
  // (OAuth-nya sendiri sudah jalan paralel sejak awal, tinggal ditunggu)
  const fb = await janjiFirebase;
  if (!fb.ok || !fb.sa) {
    return json({ ok: false, msg: fb.pesan }, 500);
  }
  const sa: ServiceAccount = fb.sa;
  const oauth: string = fb.oauth;

  // Klaim atomik: hanya 1 panggilan yang menang, sisanya berhenti di sini.
  if (klaimChatId) {
    const { data: claimed, error: errKlaim } = await admin
      .from("wb2_chat_messages")
      .update({ notif_sent_at: new Date().toISOString() })
      .eq("id", klaimChatId)
      .is("notif_sent_at", null)
      .select("id");
    if (errKlaim) {
      return json({ ok: false, msg: "Gagal menandai push chat: " + errKlaim.message }, 500);
    }
    if (!claimed || !claimed.length) {
      return json({ ok: true, sudahTerkirim: true, terkirim: 0, msg: "Push pesan ini sudah pernah dikirim." });
    }
  }
  if (klaimOrder) {
    const { data: claimed, error: errKlaim } = await admin
      .from("wb2_orders")
      .update({ notif_sent_at: new Date().toISOString() })
      .eq("kode", kodeOrder)
      .is("notif_sent_at", null)
      .select("kode");
    if (errKlaim) {
      return json({ ok: false, msg: "Gagal menandai push order: " + errKlaim.message }, 500);
    }
    if (!claimed || !claimed.length) {
      return json({ ok: true, sudahTerkirim: true, terkirim: 0, msg: "Push order ini sudah pernah dikirim." });
    }
  }

  // Badge ikon Admin WB = total chat belum dibaca di semua ruang
  // (+1 khusus order baru, biar order tidak menimpa angka chat
  // jadi 1). Tabel chat belum ada (patch belum Run) = badge 1.
  // Query-nya sudah jalan paralel sejak awal, tinggal ditunggu.
  const { data: unreadRows } = await janjiBadge;
  badgeChat = (unreadRows || []).reduce(
    (s: number, r: { unread_admin: number }) => s + (Number(r.unread_admin) || 0),
    0,
  );
  const jumlahBadge = mode === "order"
    ? badgeChat + 1
    : Math.max(badgeChat, 1);
  // Pola getar: chat 3 getar, order/tes 4 getar lebih panjang.
  const polaGetar = jenis === "chat"
    ? "350,120,350,120,600"
    : "450,120,450,120,450,120,700";
  // TTL pendek (detik): chat 5 menit, order 10 menit, tes 3 menit.
  // Dulu 86400 (24 jam) — push yang ketahan bisa datang telat beruntun.
  const ttlDetik = mode === "test" ? 180 : jenis === "chat" ? 300 : 600;
  // Topic per ruang chat: yang masih antre di FCM digantikan pesan
  // terbaru ruang yang sama (badge tetap angka total belum dibaca).
  const topic = jenis === "chat" && roomChat ? "wb-chat-" + roomChat : undefined;

  const payload: Record<string, string> = {
    title: judul.slice(0, 120),
    body: isi.slice(0, 300),
    kode: kodeOrder,
    jenis,
    url: jenis === "chat" && roomChat
      ? urlAdmin + "&chat=" + encodeURIComponent(roomChat)
      : urlAdmin,
    tag: jenis === "chat" && roomChat
      ? "wb-chat-" + roomChat
      : "wb-order-" + kodeOrder,
    waktu: new Date().toISOString(),
    badge: String(jumlahBadge),
    vibrate: polaGetar,
    prioritas: "tinggi",
    ttl: String(ttlDetik),
  };
  if (jenis === "chat") {
    payload.roomId = roomChat;
    payload.pesanId = String(klaimChatId);
  }

  const hasil = await Promise.all(
    tokens.map((t) => kirimKeToken(sa, oauth, t, payload, ttlDetik, topic)),
  );

  // Token mati (app di-uninstall / izin dicabut / token berotasi) dibersihkan
  // otomatis — ini yang bikin token lama tidak menumpuk dan push tidak
  // diam-diam gagal terus ke perangkat yang sudah tidak ada.
  // UNREGISTERED = token sudah tidak terdaftar di FCM. Web menerima kode
  // ini lalu otomatis membuang cache token lamanya + membuat token baru
  // + tes ulang (lihat rotasiTokenPaksa di index.html) — tanpa itu
  // getToken() di HP mengembalikan token mati yang sama selamanya.
  const mati = tokens.filter((_, i) =>
    !hasil[i].ok &&
    (hasil[i].kode === "UNREGISTERED" || hasil[i].status === 404 ||
      (hasil[i].kode === "INVALID_ARGUMENT" &&
        /registration token|not a valid/i.test(hasil[i].pesan)))
  );
  if (mati.length) {
    await admin.from("wb2_notif_tokens").delete().in("token", mati);
  }

  const terkirim = hasil.filter((h) => h.ok).length;
  const gagal = hasil
    .map((h, i) => ({ ...h, tokenEkor: tokens[i].slice(-6) }))
    .filter((h) => !h.ok)
    .map((h) => ({
      kode: h.kode,
      status: h.status,
      pesan: h.pesan,
      tokenEkor: h.tokenEkor,
    }));

  // Semua gagal karena konfigurasi (bukan token mati): lepas klaim order
  // biar push masih bisa dicoba lagi setelah secret/project dibenerin.
  if (klaimOrder && terkirim === 0 && mati.length < tokens.length) {
    await admin.from("wb2_orders")
      .update({ notif_sent_at: null })
      .eq("kode", kodeOrder);
  }
  if (klaimChatId && terkirim === 0 && mati.length < tokens.length) {
    await admin.from("wb2_chat_messages")
      .update({ notif_sent_at: null })
      .eq("id", klaimChatId);
  }

  return json({
    ok: terkirim > 0,
    terkirim,
    perangkat: tokens.length,
    prioritas: "tinggi",
    ttlDetik,
    tokenMatiDibersihkan: mati.length,
    adaTokenMati: mati.length > 0,
    gagal,
    msg: terkirim > 0
      ? `Push terkirim ke ${terkirim} dari ${tokens.length} perangkat admin.`
      : "Push gagal ke semua perangkat — lihat kode gagalnya, cocokkan dengan tabel masalah di PANDUAN-NOTIF-ORDER.md.",
  }, terkirim > 0 ? 200 : 502);
});
