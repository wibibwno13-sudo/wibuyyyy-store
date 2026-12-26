# Panduan Notif Order HP — WIbuyyyy Store (Firebase + Supabase)

Order baru dari checkout buyer → HP admin bunyi di panel notifikasi +
badge angka di ikon aplikasi admin + pop-up kalau web lagi dibuka.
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
4. **Token mati dibersihkan otomatis.** Kalau FCM bilang `UNREGISTERED`,
   token itu dihapus dari database. Token juga di-refresh + disimpan ulang
   tiap admin membuka web dengan izin notif menyala.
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
di root seperti biasa (`index.html`, `sw.js`, manifest, ikon sejajar).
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
5. Pencet **Tes Push Asli**. Notif tes harus muncul di panel HP.
   Kalau web lagi dibuka, pop-up + badge juga muncul.

HP lain (mis. HP kedua) tinggal ulangi langkah 5 di HP itu — semua HP
admin yang terdaftar ikut bunyi.

## Langkah 6 — Tes order beneran

1. Tutup aplikasi admin (atau kunci layar HP).
2. Checkout 1 order tes dari web buyer (HP/browser lain juga boleh).
3. HP admin harus bunyi: **"Order baru masuk — ORD-XXXXXX"** + nama buyer +
   app + total. Tap notifnya → langsung kebuka panel admin.
4. Badge angka di ikon Admin WB ikut naik; membuka Admin → Rekapan
   membersihkan badge-nya.

## Kalau gagal — baca pesan errornya, jangan nebak

Tombol **Tes Push Asli** menampilkan jawaban server apa adanya:

| Pesan / kode | Artinya | Benerinnya |
|---|---|---|
| `401` / ditolak sebelum fungsi jalan | Verify JWT masih nyala | Langkah 3 nomor 4: matikan Verify JWT, deploy ulang |
| Secret `FIREBASE_SERVICE_ACCOUNT` belum diisi / tidak bisa dibaca | Secret kosong atau paste tidak utuh | Ulangi Langkah 4, paste JSON utuh dari `{` sampai `}` |
| Google menolak service account | Private key bukan dari project wibuyyyy-store / sudah dicabut | Generate private key baru dari project yang benar, ganti secret-nya |
| `UNREGISTERED` | Token HP lama sudah mati | Otomatis dibersihkan server. Di HP itu pencet **Izinkan Notif** lagi |
| Belum ada HP admin yang izinkan notif | Token belum tersimpan | Langkah 5, pastikan statusnya "token tersimpan" |
| patch-notif-order belum di-Run | Tabel token belum ada | Langkah 1 |
| Izin notif ditolak browser | Pernah pencet Blokir | Pengaturan situs di browser → Notifikasi → Izinkan, lalu ulangi Langkah 5 |
| Token gagal diambil / messaging tidak didukung | Browser lama / bukan HTTPS / mode samaran | Pakai Chrome Android dari alamat GitHub Pages asli, bukan file lokal |

Catatan jujur:

- Push hanya bunyi untuk order yang dibuat lewat checkout web live
  (tersimpan di Supabase). Order demo lokal tidak memicu push.
- Satu order = satu push. Checkout yang sama tidak bisa memicu push
  berkali-kali, dan order lebih dari 15 menit tidak di-push ulang.
- Isi notif dibangun server dari data order di database — buyer tidak bisa
  mengarang isi notif.
- Matikan notif satu HP: Admin → Promo → **Matikan Notif di HP Ini**
  (token HP itu dihapus dari Supabase + Firebase).
