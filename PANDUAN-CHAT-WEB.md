# Panduan Chat Web Buyer–Admin — WIbuyyyy Store

Buyer chat admin langsung dari web, tiap buyer ruangnya sendiri, admin
balas dari **Admin > Chat**, tiap pesan buyer bunyi sekali di panel HP
admin. Checkout dua jalur: **WhatsApp** atau **Chat Web** — ordernya
sama-sama masuk Rekapan.

Urutan wajib: **SQL chat → upload zip → deploy ulang Edge Function →
tes dua buyer**. Satu langkah tiap kali, jangan loncat.
Firebase **tidak** perlu disetting ulang — notif chat memakai Firebase +
secret yang sudah jalan buat notif order.

## Cara kerjanya (buyer nggak perlu tahu ribetnya)

- Buyer tap tombol **Chat Admin** melayang, isi nama + nomor WA sekali.
  Server membuat ruang chat khusus buyer itu + kunci rahasia otomatis
  yang tersimpan di HP buyer. Setiap baca/kirim, HP buyer mengirim
  kuncinya diam-diam dan server mencocokkannya. Buyer lain tidak bisa
  membaca ruang itu — di database hanya hash kuncinya yang disimpan.
- History tersimpan di **Supabase, bukan di web**: web ditutup,
  di-update, atau dibuka lagi sebulan kemudian, isi chat tetap ada.
- Ganti HP / data browser dibersihkan: buyer masuk lagi pakai **kode
  chat** (`CHT-XXXX-XXXX`, tampil di kepala chat) + nomor WA yang sama.
  Kunci lama langsung mati, diganti kunci baru, history utuh.
- Admin: menu **Chat** sendiri, daftar buyer dengan badge belum dibaca,
  balas dari panel (teks + gambar, mis. QRIS/payment ke buyer itu saja),
  bisa **Arsip** (pesan baru buyer memunculkannya lagi), **Blokir**, dan
  **Hapus Chat** permanen (tap 2x).
- Buyer menghapus chat hanya menghapus di HP dia — history di admin
  tetap ada buat bukti order.
- Gambar bukti buyer hanya bisa dilihat admin + buyer pemilik ruang itu.
  Tidak ada jalur publik buat membacanya.
- Anti-spam di server: maks 6 pesan/10 detik + 15 pesan/menit per ruang,
  maks 3 ruang baru per nomor WA per hari, percobaan kode chat dibatasi,
  teks maks 1000 karakter, gambar terkompresi maks ~315 KB, nomor
  blacklist ditolak.
- Ringan buat ribuan buyer: index per ruang, daftar admin berpaginasi
  50, web hanya mengambil pesan sesudah id terakhir (polling 4–6 detik
  saat chat/panel terbuka, berhenti saat tab disembunyikan).

## Langkah 1 — SQL chat (sekali Run)

1. Supabase → proyek **wibuyyyy store lama** → **SQL Editor**.
2. Paste isi `patch-chat-web-26des.sql` → **Run**.
   (Di web: Admin → Setting → kartu Database → tombol
   **Salin Patch Chat Web**.)
3. Sukses = tabel `wb2_chat_rooms` + `wb2_chat_messages` +
   `wb2_chat_batas` + RPC chat buyer/admin. Aditif, aman di-Run ulang,
   data lama tidak disentuh.

## Langkah 2 — Upload zip ke GitHub

Upload isi `wibuyyyy-store.zip` ke repo **wibuyyyy-store**, semua file
rata di root seperti biasa (`index.html`, `sw.js`, manifest, ikon
sejajar) — jangan cuma `index.html`. `WB_CONFIG` + config Firebase
sudah keisi di zip ini, jangan dikosongkan. Tunggu GitHub Pages deploy
(±1 menit), refresh web sekali biar service worker baru kepasang.

## Langkah 3 — Deploy ulang Edge Function notify-order

Fungsi yang sama sekarang juga menangani push chat (mode `chat`).
Secret Firebase tidak berubah.

1. Supabase → **Edge Functions** → `notify-order` → **Code**.
2. Hapus isi editor, paste seluruh isi `edge-function-notify-order.ts`
   terbaru. (Di web: Admin → Setting → kartu Database → tombol
   **Salin Edge Function Notif**.)
3. **Verify JWT tetap DIMATIKAN** (sama kayak sebelumnya).
4. **Deploy**.

Kalau langkah ini dilewati: chat tetap jalan, tapi HP admin tidak bunyi
buat pesan chat (notif order tetap bunyi seperti biasa).

## Langkah 4 — Tes dua buyer barengan (wajib)

Pakai 2 HP / 2 browser berbeda (mis. HP kamu + mode samaran / HP lain),
admin login di aplikasi Admin WB:

1. **Buyer A** buka web → tombol **Chat Admin** → isi nama + WA A →
   kirim "Halo kak, Netflix ready?" + 1 gambar bukti.
   HP admin harus bunyi + **getar 3x** sekali: **"Chat baru —
   {nama A}"**, dan badge ikon Admin WB tampil angka belum dibaca
   (1). Order baru getarnya 4x lebih panjang.
2. **Buyer B** (browser/HP lain) → Chat Admin → nama + WA B → kirim
   pesan lain. HP admin bunyi lagi buat B.
3. Admin buka **Admin > Chat**: A dan B tampil sebagai dua baris
   terpisah dengan badge belum dibaca. Buka A — isinya cuma pesan A +
   gambar buktinya. Balas A dari panel.
4. Di HP A, balasan admin muncul (badge di tombol Chat Admin kalau
   chat lagi ditutup). Di HP B, tidak ada pesan A/admin-ke-A sama
   sekali — ruangnya kepisah.
5. **Checkout via chat**: Buyer A masukkan produk ke keranjang →
   **Checkout via Chat Web**. Kartu order masuk ruang chat A, order
   muncul di **Admin > Rekapan** (Belum Bayar), HP admin bunyi
   **"Order via chat — ORD-XXXXXX"** sekali (bukan dobel sama notif
   order). Keranjang A kosong otomatis.
6. **Checkout via WA** tetap jalan seperti biasa (preview WA → Buka WA).
7. Tutup web A, buka lagi: history chat A tetap ada tanpa isi ulang.
   Tes masuk kode: di browser lain, Chat Admin → "Sudah pernah chat?
   Masuk pakai kode chat" → kode A + WA A → history A kebuka utuh.
8. Admin arsipkan chat B → B hilang dari daftar Aktif; B kirim pesan
   baru → B muncul lagi. Hapus chat di HP buyer: history di admin
   tetap ada.

## Kalau gagal — baca pesan errornya

| Gejala | Penyebab | Benerinnya |
|---|---|---|
| Chat Admin error "function/relation does not exist" | Patch SQL Chat Web belum di-Run | Langkah 1 |
| Chat jalan, HP admin tidak bunyi buat pesan chat | Edge Function belum di-deploy ulang versi chat | Langkah 3 (Verify JWT mati, secret sama) |
| HP admin tidak bunyi sama sekali (order juga) | Token/izin notif | Ikuti PANDUAN-NOTIF-ORDER.md (Izinkan Notif / Buat Token Baru / Tes Push Asli) |
| Notif chat masuk tapi tidak getar / badge angka ikon Admin WB tidak tampil | Toggle Getar/Badge kategori notifikasi mati, mode senyap nyala, atau zip + Edge Function masih versi lama | Pengaturan HP → Aplikasi → Admin WB/Chrome → Notifikasi → kategori situs ini → nyalakan Getar + Badge ikon aplikasi; upload zip terbaru + deploy ulang Edge Function; detail di PANDUAN-NOTIF-ORDER.md bagian Getar + badge angka |
| Buyer bilang chatnya hilang | Ganti HP / data browser bersih / chat dihapus admin | Masuk pakai kode chat + WA yang sama; kalau dihapus admin, mulai ruang baru |
| "Kirimnya pelan-pelan ya kak" | Anti-spam: terlalu banyak pesan beruntun | Tunggu ±1 menit, kirim lagi |
| "Terlalu sering" saat mulai chat / masuk kode | Batas ruang baru per WA / percobaan kode | Tunggu, atau masuk pakai kode chat (bukan ruang baru) |
| Checkout via chat gagal kirim | WA checkout beda dengan WA ruang chat, atau jaringan | Web otomatis balik ke preview WA — order tetap tercatat di Rekapan |
| Daftar Admin > Chat kosong padahal buyer sudah chat | Filter Arsip lagi aktif / belum login admin / SQL belum Run | Tap filter **Aktif**, pastikan login admin, cek Langkah 1 |

Catatan jujur:

- Satu pesan buyer = satu push. Pesan yang sama tidak bisa memicu push
  berkali-kali (diklaim server), pesan lebih dari 15 menit tidak
  di-push ulang. Notif dari buyer yang sama menggantikan notif lamanya
  di panel (tetap bunyi tiap pesan) biar panel tidak banjir.
- Isi notif dibangun server dari pesan di database — buyer tidak bisa
  mengarang isi notif atau kartu order palsu.
- Kode chat + nomor WA adalah kunci masuk lagi: buyer jangan membagikan
  kode chatnya ke orang lain.
- Hapus Chat di admin = history hilang permanen dari server. Arsip
  saja kalau masih mungkin dibutuhkan buat bukti.
