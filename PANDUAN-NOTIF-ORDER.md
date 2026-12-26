# Panduan Notif Order HP — WIbuyyyy Store (Firebase + Supabase)

Order baru dari checkout buyer → HP admin bunyi di panel notifikasi +
badge angka di ikon aplikasi admin + pop-up kalau web lagi dibuka.
Pesan chat web buyer juga bunyi lewat jalur yang sama (Edge Function
yang sama, mode `chat`) — urutannya di **PANDUAN-CHAT-WEB.md**: Run
patch SQL chat sekali, upload zip, deploy ulang Edge Function
`notify-order` versi terbaru (Verify JWT tetap mati, secret Firebase
sama, tidak ada setting Firebase baru).
Firebase project: **wibuyyyy-store** (config + VAPID sudah terpasang di web).

Urutan wajib: **SQL → upload zip → Edge Function → secret Firebase →
izinkan notif di HP → tes**. Satu langkah tiap kali, jangan loncat.

## Kenapa versi ini tidak kena bug token Haechi

Tes push Haechi dulu tokennya aktif tapi ditolak server. Penyebab kelas itu
ditutup semua di sini:

1. **Verify JWT dimatikan** di Edge Function. Web memakai publishable key
   (`sb_publishable_...`) yang bukan JWT — kalau Verify JWT nyala, gateway
   Supabase menolak panggilan dengan 401 sebelum fungsi jalan. Fungsi ini
   memvalidasi sendiri: order harus ada di database + umur < 15 menit +
   belum pernah di-push; tes push wajib login admin asli.
2. **Service worker tidak dobel.** Push memakai `sw.js` PWA yang sudah ada
   (scope seluruh web), bukan `firebase-messaging-sw.js` terpisah yang
   rebutan scope. Token diambil dengan registration `sw.js` itu.
3. **Pesan data-only.** Service worker menampilkan notif sekali saja +
   badge. Tidak ada notif dobel dari browser + service worker.
4. **Token mati dibersihkan + diganti otomatis.** Kalau FCM bilang
   `UNREGISTERED`, token itu dihapus dari database. Yang penting: token
   mati itu juga masih nyangkut di cache browser HP, dan `getToken()`
   mengembalikannya lagi terus — Matikan lalu Izinkan lagi tidak mempan
   (kejadian 26 Des, token ekornya tidak berubah). Web sekarang membuang
   token lama total (putus langganan push + bersihkan cache Firebase di
   browser) lalu membuat token baru: tombol **Buat Token Baru**, pencet
   **Izinkan Notif** lagi saat izin sudah menyala, atau otomatis sekali
   saat **Tes Push Asli** kena `UNREGISTERED` (langsung tes ulang).
   Token juga di-refresh + disimpan ulang tiap admin membuka web dengan
   izin notif menyala, kecuali token itu pernah dinyatakan mati atau
   notifnya memang dimatikan di HP itu.
5. **Secret Firebase dibaca toleran.** JSON mentah atau base64 sama-sama
   jalan, `private_key` dengan `\n` literal dibenerin otomatis. Kalau secret
   salah, pesan errornya jelas — bukan diam-diam gagal.

## Langkah 1 — SQL token (sekali)

1. Supabase → proyek **wibuyyyy store lama** → **SQL Editor**.
2. Paste isi `patch-notif-order-26des.sql` → **Run**.
   (Di web: Admin → kartu Database → tombol **Salin Patch Notif Order**.)
3. Sukses = tabel `wb2_notif_tokens` + kolom `wb2_orders.notif_sent_at` +
   RPC token admin. Aditif, aman di-Run ulang, data lama tidak disentuh.

## Langkah 2 — Upload zip ke GitHub

Upload isi `wibuyyyy-store.zip` ke repo **wibuyyyy-store**, semua file rata
di root seperti biasa (`index.html`, `sw.js`, `manifest.webmanifest`,
`manifest-admin.webmanifest`, ikon sejajar) — **jangan cuma `index.html`**,
manifest admin + `sw.js` yang menentukan aplikasi Admin WB membuka
`/wibuyyyy-store/?admin=1` (bukan 404) dan notif panel HP jalan.
`WB_CONFIG` + config Firebase + VAPID sudah keisi di `index.html` zip ini —
jangan dikosongkan. Tunggu GitHub Pages selesai deploy (±1 menit), lalu
buka webnya dan refresh sekali biar service worker baru kepasang.

## Langkah 3 — Edge Function notify-order

1. Supabase → **Edge Functions** → **Deploy a new function** →
   **Via Editor**.
2. Nama fungsi persis: `notify-order`
3. Hapus isi editor, paste seluruh isi `edge-function-notify-order.ts`.
   (Di web: Admin → kartu Database → tombol **Salin Edge Function Notif**.)
4. **PENTING:** matikan **Verify JWT** / **Enforce JWT verification**
   (toggle-nya ada di halaman deploy / Settings fungsi). Ini langkah yang
   paling sering kelewat dan bikin push ditolak 401.
5. **Deploy**.

## Langkah 4 — Secret Firebase (Wibi paste sendiri)

Private key Firebase itu rahasia server. **Jangan kirim ke chat siapa pun,
jangan taruh di web/GitHub.** Wibi sendiri yang paste ke Supabase:

1. Firebase Console → project **wibuyyyy-store** → roda gigi →
   **Project settings** → tab **Service accounts**.
2. **Generate new private key** → **Generate key** → file JSON ter-download
   ke HP.
3. Buka file JSON itu, salin **seluruh isinya** (dari `{` sampai `}`).
4. Supabase → **Edge Functions** → **Secrets** → **Add new secret**:
   - Name: `FIREBASE_SERVICE_ACCOUNT`
   - Value: paste isi JSON tadi apa adanya.
5. **Save**. Sesudah tersimpan, file JSON di folder Download HP boleh
   dihapus biar tidak nyangkut.

`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` sudah
otomatis ada di Edge Function — tidak usah diisi manual.

## Langkah 5 — Izinkan notif di HP admin

1. Buka web mode admin: tambahkan `?admin=1` di belakang alamat web
   (atau buka aplikasi **Admin WB** dari layar utama).
2. Login admin seperti biasa.
3. **Admin → Promo** → kartu **Notif Order HP (Panel HP)** →
   **Izinkan Notif di HP Ini** → browser minta izin → **Izinkan/Allow**.
4. Status harus berubah jadi **"Notif aktif di HP ini — token tersimpan di
   Supabase"** dan daftar perangkat menampilkan HP ini.
5. Pencet **Tes Push Asli**. Notif tes harus muncul di panel HP —
   termasuk saat web lagi dibuka (pop-up + badge juga muncul).
   Kalau jawaban servernya `UNREGISTERED`, web otomatis membuat token
   baru + tes ulang sekali; tunggu sampai pesan akhirnya tampil dan
   cek ekor tokennya berubah dari yang lama.

HP lain (mis. HP kedua) tinggal ulangi langkah 5 di HP itu — semua HP
admin yang terdaftar ikut bunyi.

## Langkah 6 — Tes order beneran

1. Tutup aplikasi admin (atau kunci layar HP).
2. Checkout 1 order tes dari web buyer (HP/browser lain juga boleh).
3. HP admin harus bunyi: **"Order baru masuk — ORD-XXXXXX"** + nama buyer +
   app + total. Tap notifnya → langsung kebuka panel admin.
4. Badge angka di ikon Admin WB ikut naik; membuka Admin → Rekapan
   membersihkan badge order-nya. Badge chat = angka belum dibaca,
   turun sendiri begitu chatnya dibaca di Admin → Chat.

## Getar + badge angka (chat & order)

- **Prioritas tinggi + TTL pendek (anti delay):** push chat + order
  dikirim FCM prioritas tinggi (webpush `Urgency: high` — itu
  setara prioritas tinggi buat token web/PWA Admin WB) dengan TTL
  pendek: **chat 300 detik, order 600 detik, Tes Push 180 detik**
  (dulu 86400 detik/24 jam, push yang ketahan antrean bisa datang
  telat beruntun). Chat pakai `Topic` per ruang: pesan yang masih
  antre di FCM digantikan pesan terbaru ruang yang sama, panel
  tidak banjir notif basi. Edge Function juga jalan paralel
  (token + badge + OAuth Google bareng validasi), bukan berurutan
  6x bolak-balik server. Getar mulai di denyut pertama begitu
  notif tampil di HP.
- Catatan jujur TTL pendek: HP admin offline / ditahan hemat
  baterai lebih lama dari TTL = push **kedaluwarsa**, tidak
  dikirim telat. Chat/order-nya tetap tersimpan dan kelihatan
  begitu Admin dibuka. Biar HP tidak menahan notif: Pengaturan HP
  → **Baterai** → Admin WB (atau Chrome) → pilih **Tidak
  dibatasi**.
- Chat buyer: getar **3x** (350ms). Order baru / Tes Push: getar
  **4x lebih panjang** (450ms) — kebeda tanpa lihat layar. Pola
  lama 180ms tidak kerasa di saku, itu yang bikin HP dikira tidak
  getar. Berlaku walau web ditutup (service worker) maupun lagi
  dibuka (halaman ikut menggetarkan HP langsung).
- Badge ikon **Admin WB** = total chat belum dibaca (order baru =
  belum dibaca + 1). Badge tidak hilang cuma karena web dibuka —
  hanya turun saat chatnya benar-benar dibaca.
- Syaratnya: upload zip terbaru (index.html + sw.js rata root) +
  deploy ulang Edge Function `notify-order` versi terbaru
  (Verify JWT mati, secret sama). Token tidak perlu diulang.
- Masih tidak getar / badge tidak tampil padahal notif masuk: itu
  toggle per-kategori notifikasi Android. Pengaturan HP →
  Aplikasi → **Admin WB** (atau **Chrome** kalau belum pasang
  aplikasi) → Notifikasi → tap kategori notifikasi situs ini →
  nyalakan **Getar** + **Badge ikon aplikasi**; pastikan mode
  senyap / Jangan Ganggu mati. Tes lagi pakai **Tes Push Asli**.

## Kalau gagal — baca pesan errornya, jangan nebak

Tombol **Tes Push Asli** menampilkan jawaban server apa adanya:

| Pesan / kode | Artinya | Benerinnya |
|---|---|---|
| `401` / ditolak sebelum fungsi jalan | Verify JWT masih nyala | Langkah 3 nomor 4: matikan Verify JWT, deploy ulang |
| Secret `FIREBASE_SERVICE_ACCOUNT` belum diisi / tidak bisa dibaca | Secret kosong atau paste tidak utuh | Ulangi Langkah 4, paste JSON utuh dari `{` sampai `}` |
| Google menolak service account | Private key bukan dari project wibuyyyy-store / sudah dicabut | Generate private key baru dari project yang benar, ganti secret-nya |
| `UNREGISTERED` | Token HP lama sudah mati di Firebase, tapi cache browser masih mengembalikan token yang sama | Web otomatis membuat token baru + tes ulang sekali. Kalau masih gagal: pencet **Buat Token Baru** (Admin → Promo), pastikan ekor token berubah, lalu **Tes Push Asli** lagi. Terakhir kalau tetap nyangkut: hapus data situs ini di pengaturan browser, buka web admin, **Izinkan Notif** ulang |
| Belum ada HP admin yang izinkan notif | Token belum tersimpan | Langkah 5, pastikan statusnya "token tersimpan" |
| patch-notif-order belum di-Run | Tabel token belum ada | Langkah 1 |
| Izin notif ditolak browser | Pernah pencet Blokir | Pengaturan situs di browser → Notifikasi → Izinkan, lalu ulangi Langkah 5 |
| Izin notif **denied** padahal situs ada di daftar “Diizinkan” Chrome | Toggle Notifikasi aplikasi di HP mati, atau izin diberikan di konteks beda (tab Chrome vs aplikasi Admin WB — dua-duanya punya toggle sendiri) | Urut: **1)** tab Chrome → ikon tune/gembok di kiri alamat → Izin → Notifikasi → Izinkan. **2)** Pengaturan HP → Aplikasi → **Chrome** → Notifikasi → nyalakan. **3)** Kalau membuka dari aplikasi Admin WB: Pengaturan HP → Aplikasi → **Admin WB** → Notifikasi → nyalakan. Balik ke web (status izin langsung segar sendiri), pencet **Izinkan Notif di HP Ini** lagi — token baru dibuat + disimpan, lalu **Tes Push Asli**. Baris “Cek izin HP ini” di kartu notif menunjukkan izin + konteks (tab/aplikasi) + alamat yang lagi dibuka, cocokkan dari situ |
| Aplikasi **Admin WB membuka 404** GitHub Pages | Ikon lama terpasang dari manifest lama yang `start_url`-nya lari ke root domain (`../?admin=1` dari root repo), kesimpan cache service worker | **Uninstall ikon Admin WB lama** dulu. Upload isi zip terbaru ke GitHub — **semua file rata di root**, termasuk `manifest-admin.webmanifest` + `sw.js` (jangan cuma `index.html`). Buka `https://wibibwno13-sudo.github.io/wibuyyyy-store/?admin=1` di **tab Chrome**, refresh sekali, cek kartu Pasang Aplikasi Admin menampilkan `start_url …/wibuyyyy-store/?admin=1`, lalu **Pasang Aplikasi Admin**. Ikon baru membuka panel admin, bukan 404 |
| Notif masuk tapi tidak getar / badge angka tidak tampil | Toggle Getar / Badge ikon aplikasi kategori notifikasi situs ini mati di HP, atau mode senyap/Jangan Ganggu nyala, atau zip + Edge Function masih versi lama | Nyalakan Getar + Badge ikon aplikasi (Pengaturan HP → Aplikasi → Admin WB/Chrome → Notifikasi → kategori situs ini), matikan mode senyap, upload zip terbaru + deploy ulang Edge Function, lalu Tes Push Asli |
| Notif **telat** (chat sudah masuk di Admin, bunyi/getar menyusul) | Edge Function masih versi lama (TTL 24 jam + query berurutan), atau hemat baterai HP menahan Chrome/Admin WB (Doze) | Upload zip terbaru + **deploy ulang Edge Function** versi prioritas tinggi TTL pendek (chat 300 detik, order 600 detik), lalu Pengaturan HP → Baterai → Admin WB/Chrome → **Tidak dibatasi**. Tes: Tes Push Asli + chat dari HP lain sambil layar admin dikunci |
| Token gagal diambil / messaging tidak didukung | Browser lama / bukan HTTPS / mode samaran | Pakai Chrome Android dari alamat GitHub Pages asli, bukan file lokal |

Catatan jujur:

- Push hanya bunyi untuk order yang dibuat lewat checkout web live
  (tersimpan di Supabase). Order demo lokal tidak memicu push.
- Satu order = satu push. Checkout yang sama tidak bisa memicu push
  berkali-kali, dan order lebih dari 15 menit tidak di-push ulang.
- Isi notif dibangun server dari data order di database — buyer tidak bisa
  mengarang isi notif.
- Matikan notif satu HP: Admin → Promo → **Matikan Notif di HP Ini**
  (langganan push diputus, cache token dibersihkan, token dihapus dari
  Supabase; tidak hidup lagi sendiri setelah refresh).
- Update dari versi sebelum perbaikan token: cukup upload zip baru ke
  GitHub, refresh web admin sekali, lalu **Buat Token Baru** / langsung
  **Tes Push Asli**. Secret Firebase tidak perlu diisi ulang. Deploy
  ulang Edge Function + Run patch SQL sekali lagi tetap disarankan
  (grant `service_role` + pembersihan token mati jenis lain).
