# Panduan Setup wibuyyyy Store Versi Asli (SQL + Zip)

Urutan ini yang benar: **SQL dulu, baru zip**. Web demo yang sekarang tetap
jalan sebagai demo lokal selama `WB_CONFIG` di `index.html` masih kosong.
Begitu URL + anon key diisi, web yang sama berubah jadi toko live permanen
— semua fitur demo (katalog/varian/keranjang, loyalty/stamp/voucher, klaim
garansi, rekap akun kode akses, testi, setting/wording, suara khas per
tombol, preview tema/font, jasa web) tetap ada, datanya pindah ke Supabase.

## Status jujur (26 Des 2026)

Paket ini **demo lokal + paket zip siap upload** — **belum live** dan
**belum dites di HP Wibi**. Promo, musik, dan testimoni masih kosong
sampai owner mengisinya di Admin setelah live. Jangan klaim live
sebelum: SQL di-Run, zip ter-upload ke GitHub, dan tes wajib di bawah
lolos di HP Wibi.

## Isi paket

| File | Buat apa |
|---|---|
Semua file di zip **rata di root** (tanpa folder `assets/`) biar upload
dari HP ke GitHub tidak nyangkut folder:

| File | Buat apa |
|---|---|
| `index.html` | Web toko (root repo GitHub) |
| `logo-wb.webp`, `icon-192.png`, `icon-512.png` | Logo + ikon PWA (rata root) |
| `badge-wb.png` | Siluet WB transparan buat ikon kecil notif di status bar Android (rata root) |
| `manifest.webmanifest` | PWA buyer: pasang ke layar utama, ikon logo WB, start dari beranda (`./`) |
| `manifest-admin.webmanifest` | PWA admin: ikon logo WB terpisah, langsung buka panel admin (`./?admin=1`) |
| `sw.js` | Service worker PWA (rata root, sejajar index.html — scope seluruh web) |
| `supabase-setup.sql` | SQL lengkap: tabel, RLS, RPC buyer aman |
| `patch-loyalty-checkout-26des.sql` | Patch checkout WA + loyalty pilihan buyer (database yang sudah jalan: jalankan sekali) |
| `patch-font-permanen.sql` | Patch kecil font permanen (database yang sudah jalan) |
| `patch-warna-tema.sql` | Patch kecil warna tema permanen (database yang sudah jalan) |
| `patch-warna-per-menu.sql` | Patch kecil warna per menu permanen (database yang sudah jalan) |
| `patch-testi-admin.sql` | Patch upload testi admin (database lama yang belum punya tabel testi; database baru sudah termasuk di SQL lengkap) |
| `patch-qaika-wah.sql` | Patch Promo/Musik/Testi moderasi/voucher kuota-tanggal (database yang sudah jalan: jalankan sekali, aditif, tidak hapus data) |
| `patch-notif-order-26des.sql` | Patch notif order HP: tabel token FCM admin + RPC token (database yang sudah jalan: jalankan sekali) |
| `edge-function-notify-order.ts` | Kode Edge Function `notify-order` — paste ke Supabase Edge Functions, Verify JWT DIMATIKAN |
| `PANDUAN-NOTIF-ORDER.md` | Panduan notif order HP: SQL → zip → Edge Function → secret Firebase → izinkan di HP → tes |
| `patch-chat-web-26des.sql` | Patch chat web buyer–admin: ruang per buyer terkunci token + RPC chat (database yang sudah jalan: jalankan sekali; instalasi baru sudah termasuk di SQL lengkap) |
| `PANDUAN-CHAT-WEB.md` | Panduan chat web: SQL chat → zip → deploy ulang Edge Function → tes dua buyer |
| `PANDUAN-SETUP.md` | Panduan ini |

## Langkah 1 — Pakai proyek Supabase wibuyyyy store yang LAMA

Limit Free Plan **2 proyek sudah tercapai** (proyek wibuyyyy store lama +
`katalog-animasi`), jadi **jangan buat proyek baru** — SQL versi ini memang
dibuat **aditif** buat jalan di proyek lama:

- Semua tabel, fungsi, policy, dan RPC baru berprefix **`wb2_`**
  (`wb2_products`, `wb2_orders`, `wb2_members`, dst) — tidak tabrakan
  dengan tabel toko lama.
- **Tidak ada** perintah drop/timpa tabel lama. Data lama aman, dan web
  toko lama tetap jalan seperti biasa sampai zip baru diupload.
- Idempoten: SQL aman di-Run ulang, tidak menggandakan data.

1. supabase.com → buka proyek **wibuyyyy store lama** (bukan
   `katalog-animasi`).

## Langkah 2 — Jalankan SQL

1. Buka `supabase-setup.sql`, cari bagian **SEED ADMIN**, ganti
   `ganti-email-admin@contoh.com` dengan email admin Wibi.
2. Supabase Dashboard → **SQL Editor** → New query → paste seluruh isi SQL
   → **Run**. Harus sukses tanpa error.
3. SQL ini idempoten: aman di-Run ulang kalau perlu, tidak menggandakan data.

Yang dibuat SQL: tabel katalog, order/rekapan, member/stamp, voucher,
rekap akun (kode akses ter-hash), klaim garansi, testimoni, blacklist,
setting/wording, audit log, penanda upload katalog sekali, RLS admin-only,
dan RPC buyer aman (checkout harga dihitung ulang server, cek order/klaim,
cek akun ter-masking, daftar member, tukar stamp).
Modal, WA/device buyer lain, nomor payment, dan QRIS tidak pernah keluar
ke publik. QRIS tetap dikirim di WhatsApp setelah stok dikonfirmasi.

## Langkah 3 — User admin Auth

1. Dashboard → **Authentication → Users → Add user**.
2. Email = email yang sama seperti di SQL, password bebas yang kuat.
   Centang auto-confirm kalau ada.
3. (Opsional multi-admin) Tambah user lain, lalu di SQL Editor:
   `insert into wb2_admins(email, role) values ('email@lain.com','Admin');`
   Role yang ada: `Owner`, `Admin`, `Kasir-Viewer`. Peran terikat akun
   login, tidak bisa diganti sendiri dari web.

## Langkah 4 — Isi WB_CONFIG di index.html

Dashboard proyek **wibuyyyy store lama** → **Project Settings → API**, salin URL + anon key proyek lama itu:

- **Project URL** → `supabaseUrl`
- **anon public key** → `supabaseAnonKey`

Di paling atas `index.html` ada:

```js
window.WB_CONFIG = {
  supabaseUrl: "https://xxxx.supabase.co",
  supabaseAnonKey: "eyJ...",
  adminEmail: "email admin kamu"
};
```

**Jangan pernah** taruh `service_role` key / secret key di web.
Anon key memang aman dipasang di web karena dijaga RLS + RPC.

## Langkah 5 — Upload zip ke repo wibuyyyy-store

1. Download zip dari kartu **Database Supabase & Paket Zip** di tab Admin
   web demo (atau pakai file yang dikirim pak wi).
2. Isi `WB_CONFIG` di `index.html` di dalam zip (langkah 4).
3. Repo GitHub **wibuyyyy-store** → Upload files → pilih **semua isi zip**
   (semua file rata di root: `index.html`, `manifest.webmanifest`,
   `manifest-admin.webmanifest`, `sw.js`, `icon-192.png`, `icon-512.png`,
   `badge-wb.png`, `logo-wb.webp`, file SQL + panduan — tidak ada folder) → Commit.
   Jangan upload file zip-nya itu sendiri, dan jangan upload zip GitHub
   ke Netlify.
4. Settings → Pages → branch `main`, folder `/ (root)` kalau belum aktif.

## Langkah 6 — Login + upload katalog bawaan SEKALI

1. Buka web live-nya → tab **Admin** → kartu **Login Admin** →
   login email + password Auth tadi. Sebelum login yang tampil cuma
   form login bersih; detail teknis baru muncul setelah login.
2. Menu admin terbagi 6 kategori nempel di atas: **Ringkasan,
   Operasional, Customer, Keuangan, Konten, Sistem**. Klik kategori
   cuma menampilkan section itu, dan kategori terakhir diingat.
   Kartu **Database Supabase & Paket Zip** ada di kategori **Sistem**.
3. Di kategori **Sistem**, klik **Upload Katalog Bawaan (Sekali Saja)**
   satu kali. 24 produk katalog
   masuk ke Supabase. Sesudah itu tombolnya mati sendiri —
   **jangan klik lagi** (anti-dobel juga dijaga di server).
4. Sesudah ini katalog dikelola dari Admin seperti biasa; setiap perubahan
   admin otomatis tersimpan permanen (indikator "Tersimpan permanen di
   Supabase" di kartu setup). Ada juga tombol simpan manual + muat ulang.

## Tes wajib setelah live (HP Wibi)

1. Buyer: pilih varian → keranjang → voucher → checkout (TIDAK ada pilihan
   payment / kode member di web) → bill WA muncul, total bayar cuma sekali,
   kode member diberitahu di pesan WA (buyer baru otomatis terdaftar),
   order masuk Rekapan Admin sebagai Belum Bayar, keranjang kosong setelah
   klik Buka WA. Admin konfirmasi stok dulu di WA, baru kirim detail bayar.
2. Cek status pakai kode order; klaim garansi pakai order yang sudah
   Dibayar + WA yang sama.
3. Member otomatis dari nomor WA checkout → admin tandai order lunas
   (Dibayar) → stamp +1 otomatis (min Rp20.000, maks 1 per transaksi,
   tidak kelipatan). Kartu berlaku selamanya, stamp 8 bulan. Tukar 4
   langsung jadi voucher 10% maks Rp15.000 + tombol Salin; tukar 8 buyer
   pilih sendiri app-nya (Canva/Viu/WeTV/iQIYI 1 bulan / Netflix Sharing
   7 hari), batas 30 hari ada hitung mundur di kartu.
4. Rekap akun: admin tambah akun → buyer cek pakai kode akses
   (email ter-masking, tanpa password).
5. Admin upload testi sendiri (Admin → Testi, ada kategori/app/varian + blur usap) → approve → tampil di All Testimonials Beranda. Buyer juga bisa kirim testimoni dari All Testimonials — masuk moderasi admin, baru tampil setelah di-approve.
6. Logout admin → menu admin terkunci; login lagi → data tetap ada
   setelah refresh.
7. Bunyi khas tiap tombol + speaker mati = diam; tema terang/font gemes.
8. Pasang Aplikasi: sentuh tombolnya → prompt instal browser langsung
   muncul → OK → ikon WB di layar utama (buyer start beranda, admin
   `?admin=1` start panel admin, dua ikon terpisah). Tutorial Spotlight:
   lubang terang menyorot elemen yang dijelaskan, sekelilingnya gelap.

## Update: font admin permanen (database sudah jalan)

Dulu pilihan font di Admin cuma berlaku selama halaman dibuka — keluar web,
font balik semula. Sekarang Terapkan font menyimpan pilihan permanen ke
Supabase (`wb2_settings` key `fontPair`) dan font itu dimuat buat admin +
semua buyer setiap web dibuka. Buat database yang sudah jalan, urutannya:

1. Supabase Dashboard → **SQL Editor** → paste isi
   `assets/patch-font-permanen.sql` → **Run** (sekali saja, aman, tidak
   menghapus data, pilihan font yang sudah tersimpan tidak ditimpa).
2. Upload `index.html` + isi zip terbaru ke repo GitHub **wibuyyyy-store**
   seperti biasa (WB_CONFIG di index.html tetap yang sudah terisi —
   jangan ditimpa kosong; salin URL + anon key lama kalau perlu).
3. Buka web live → login Admin → kategori **Sistem** → Preview Font Gemes →
   pilih font → **Terapkan ke Seluruh Web** sekali lagi. Pilihan font yang
   lama memang tidak pernah tersimpan, jadi harus diterapkan ulang sekali.
4. Cek: keluar web, masuk lagi (dan buka sebagai buyer tanpa login) —
   font harus tetap yang dipilih, tidak balik ke semula.

## Update: warna tema admin permanen (database sudah jalan)

Warna utama toko **Maroon Racing** (merah crystal Mazda glossy), 8 tema
cadangan (Royal Purple, Ocean Blue, Neon Black, Sunset Gold, Emerald Green,
Rose Pink, Midnight Gold, Ice Silver) + Bikin Warna Sendiri ada di
Admin → Warna, bisa diganti kapan saja. Terapkan warna menyimpan pilihan
permanen ke Supabase (`wb2_settings` key `warnaTema`) dan warna itu dimuat
buat admin + semua buyer setiap web dibuka. Buat database yang sudah jalan:

1. Supabase Dashboard → **SQL Editor** → paste isi
   `assets/patch-warna-tema.sql` → **Run** (sekali saja, aman, tidak
   menghapus data, pilihan warna yang sudah tersimpan tidak ditimpa).
2. Upload `index.html` + isi zip terbaru ke repo GitHub **wibuyyyy-store**
   seperti biasa (WB_CONFIG tetap yang sudah terisi).
3. Buka web live → login Admin → **Warna** → pilih warna →
   **Terapkan Warna ke Seluruh Web** sekali.
4. Cek: keluar web, masuk lagi (dan buka sebagai buyer tanpa login) —
   warna harus tetap yang dipilih, tidak balik ke Maroon Racing.

## Update: warna per menu permanen (database sudah jalan)

Di Admin → Warna sekarang ada **Warna Per Menu**: Beranda, Katalog,
WB Club, Jasa Web, Info Toko, dan Admin masing-masing bisa punya warna
sendiri (background, kartu/bubble teks, teks, tombol/aksen). Klik menu,
atur 4 warnanya, lihat preview, lalu **Terapkan Warna Menu Ini**;
**Reset** mengembalikan menu itu ke tema utama. Menu lain tidak ikut
berubah, dan menu yang tidak diubah tetap ikut tema utama (9 tema
cadangan / Bikin Warna Sendiri). Pilihan disimpan permanen ke Supabase
(`wb2_settings` key `warnaPerMenu`) dan dimuat buat admin + semua buyer.
Buat database yang sudah jalan:

1. Supabase Dashboard → **SQL Editor** → paste isi
   `assets/patch-warna-per-menu.sql` → **Run** (sekali saja, aman,
   idempoten, tidak menghapus data, pilihan yang sudah tersimpan
   tidak ditimpa).
2. Upload `index.html` + isi zip terbaru ke repo GitHub **wibuyyyy-store**
   seperti biasa (WB_CONFIG tetap yang sudah terisi).
3. Buka web live → login Admin → **Warna** → **Warna Per Menu** → klik
   menu → atur warna → **Terapkan Warna Menu Ini**.
4. Cek: keluar web, masuk lagi (dan buka sebagai buyer tanpa login) —
   warna tiap menu harus tetap, menu lain tidak ikut berubah.

## Catatan penting

- Data contoh demo (Rara, ORD-DEMO, WB-DEMO-1234, dll) **tidak** ikut
  terupload ke Supabase. Toko live mulai bersih; katalog bawaan saja yang
  diupload sekali.
- Garansi ke buyer tetap: dibantu sampai beres, bisa cepat bisa lambat,
  paling lama 1–3 hari, penggantian akun — bukan refund.
- Jangan simpan password akun buyer di rekap akun. Kode akses hanya
  membuka rekap buyer itu sendiri.
- Backup berkala: tombol backup JSON di Admin tetap ada; Supabase juga
  bisa di-export dari Dashboard.
- Kalau web masih menampilkan pill **DEMO**, berarti `WB_CONFIG` belum
  terisi / file lama yang ke-upload. Pill **LIVE** = sudah tersambung.

## Update Promo / Musik / Tutorial / Testi (26 Des 2026)

- Menu admin baru: **Promo** (promo aktif tampil di beranda, Hapus promo 2x tap
  langsung turun, notif order popup + badge) dan **Musik** (playlist owner:
  tambah link audio = permanen, upload file = sesi ini saja).
- Voucher: tanggal **mulai–selesai** + status + sisa kuota.
- Upload testi: kategori/app/varian + **blur usap bebas** di foto (watermark
  logo WB tetap nempel). Buyer bisa kirim testimoni masuk **moderasi** admin
  (rate limit 1x/menit, server maks 3 pending/nama/hari).
- **All Testimonials** + filter kategori di beranda, **Tutorial Spotlight**,
  tombol **Pasang Aplikasi** di depan + **Pasang Aplikasi Admin**
  (`?admin=1`, ikon logo WB, start_url `./` buyer dan `./?admin=1` admin).
- Database yang sudah jalan: jalankan `assets/patch-qaika-wah.sql` **sekali**
  (aditif `wb2_`, tidak hapus data, tidak seed katalog lagi), lalu upload
  isi zip terbaru. Tombol **Salin SQL Lengkap** isinya sama persis dengan
  **Download SQL Lengkap**.
- Urutan patch buat database yang sudah jalan (semua aditif, aman di-Run
  ulang, pilihan tersimpan tidak ditimpa): `patch-font-permanen.sql` →
  `patch-warna-tema.sql` → `patch-warna-per-menu.sql` →
  `patch-testi-admin.sql` (kalau tabel testi belum ada) →
  `patch-qaika-wah.sql`. Database baru cukup SQL lengkap sekali —
  semua patch di atas sudah termasuk di dalamnya.
- PWA dua ikon: buyer dari `manifest.webmanifest`, admin dari
  `manifest-admin.webmanifest` (tombol **Pasang Aplikasi Admin** di Admin,
  start `./?admin=1`). Semua file zip **rata di root** — upload semua isi
  zip apa adanya, jangan pisah-pisah. `sw.js` hanya meng-cache file yang
  ada di zip ini.

## Update Checkout WA + Loyalty Pilihan Buyer (26 Dec 2026)

Aturan terkunci Wibi:

1. Pilihan payment **tidak tampil di web**. Checkout langsung WhatsApp,
   admin konfirmasi stok dulu, baru kirim detail bayar di WA. QRIS
   Otomatis simulasi sudah dihapus dari buyer + admin.
2. Total bayar di pesan WA **tidak dobel** (wording lama yang masih ada
   baris `Total: {total}` dibersihkan patch + diabaikan web).
3. **Pasang Aplikasi** klik langsung prompt instal browser (OK), tanpa
   tutor manual. Manifest/ikon/`sw.js` rata di root GitHub; buyer dan
   admin dua aplikasi terpisah.
4. **Tutorial Spotlight** lubang terang menyorot elemen yang dijelaskan,
   sekeliling gelap, kartu penjelasan pindah sisi biar tidak menutupi.
5. Loyalty: kartu member **selamanya**, stamp **8 bulan**, min Rp20.000
   = 1 stamp maks 1 per transaksi tidak kelipatan (Rp60.000 tetap 1).
6. Stamp 4: tukar langsung, voucher diskon 10% maks Rp15.000 otomatis
   kebentuk + tombol **Salin** buat buyer, bisa dipakai checkout.
7. Stamp 8: buyer **pilih sendiri** 1 dari Canva 1bln / Viu 1bln /
   WeTV 1bln / iQIYI 1bln / Netflix Sharing 7 hari (bukan random,
   Spotify/YouTube keluar). Batas tukar 30 hari sejak stamp ke-8,
   hitung mundur tampil di kartu.
8. Checkout member otomatis dari nomor WA (tidak ketik kode/scan).
   Buyer baru otomatis terdaftar dari nama + nomor WA checkout pertama,
   stamp +1 setelah admin tandai lunas, kode member diberitahu di
   pesan WA.

Form Kirim Testimoni buyer: bintang + centang izin state-nya jelas,
app/varian dipilih dari bottom sheet katalog kategori itu (ketik manual
cadangan bila katalog kosong); kategori Jasa Web pilihannya jenis web +
level paket, plus kolom Link Web opsional yang tampil publik sebagai
tombol Kunjungi Web setelah di-approve.

Database yang sudah jalan: jalankan `patch-loyalty-checkout-26des.sql`
**sekali** di SQL Editor (aditif, tidak hapus data), lalu upload isi
zip terbaru rata root. Database baru: SQL lengkap sudah termasuk semua
ini. **Belum live / belum terbukti sebelum tes HP Wibi** (prompt instal
PWA dan checkout live hanya bisa dibuktikan di HP + hosting asli).

## Update Bukti Testimoni Buyer (26 Dec 2026)

Form **Kirim Testimoni** sekarang ada kolom bukti opsional biar buyer
percaya testimoni bukan karangan:

1. **Order ID** — kalau diisi, server memverifikasi ordernya beneran
   ada di tabel order (tidak ada = kiriman ditolak dengan pesan jelas).
   Tampil di testimoni publik sebagai chip Order + badge
   **ORDER TERVERIFIKASI** + tombol **Cek Status Order** yang membuka
   menu Cek Status Order sudah terisi kodenya.
2. **Screenshot chat order** — buyer upload dari form (dikecilkan
   otomatis di browser). Versi mentah **khusus admin**, tidak pernah
   keluar ke publik (`wb2_testi_publik` membuangnya). Di Admin > Testi,
   kiriman berscreenshot ditandai **BELUM DI-BLUR** dan tombol Approve
   terkunci — pencet **Blur Screenshot Buyer**, usap nama + nomor WA
   sampai tertutup, **Simpan Hasil Blur**. Hasil blur ber-watermark
   logo WB yang tampil di testimoni publik setelah approve; versi
   mentahnya dibuang dari data.

Moderasi tetap: kiriman buyer masuk antrian, tidak tampil sebelum
di-approve admin.

Database yang sudah jalan: jalankan `patch-testi-bukti-26des.sql`
**sekali** di SQL Editor (paling akhir, setelah
`patch-loyalty-checkout-26des.sql`; aditif, tidak hapus data), lalu
upload isi zip terbaru rata root. Database baru: SQL lengkap sudah
termasuk. **Belum live / belum terbukti sebelum tes HP Wibi.**

## Update Sync Testimoni + Blur Kebuka (26 Dec 2026)

Dua bug yang ketemu dari tes HP, sudah diperbaiki di zip terbaru:

1. **Testimoni buyer tidak sync** — penyebabnya `WB_CONFIG` di
   `index.html` hasil upload zip masih kosong, jadi web live jalan
   mode demo lokal: kiriman testimoni cuma tersimpan di browser HP
   pengirim, tidak pernah masuk Supabase, dan Admin di perangkat lain
   tidak melihatnya. Sekarang:
   - Selama `WB_CONFIG` terisi, kiriman buyer **wajib** masuk Supabase
     lewat `wb2_kirim_testi_buyer`. Kalau server/jaringan gagal,
     muncul pesan error jelas dan isian form tidak hilang — tidak ada
     lagi fallback lokal diam-diam.
   - Kalau `WB_CONFIG` kosong (demo), pesan suksesnya jujur bilang
     demo lokal belum masuk server, dan Admin > Testi menampilkan
     peringatan mode demo.
   - Di mode live, Admin > Testi ada tombol **Muat Ulang Testi dari
     Server** buat menarik kiriman terbaru tanpa login ulang.
   - **Wajib tiap update:** isi `supabaseUrl` + `supabaseAnonKey` di
     `WB_CONFIG` (paling atas `index.html` di dalam zip) **sebelum**
     upload, lalu buka web live dan cek pill **LIVE**. Pill DEMO =
     config kosong / file lama yang ke-upload, testimoni buyer tidak
     akan sync.
2. **Tombol Blur Screenshot Buyer tidak membuka apa-apa** — overlay
   blur tertinggal di section admin lama yang berakhir di panel
   Backup tersembunyi, jadi kliknya jalan tapi layarnya tidak pernah
   kelihatan. Overlay sekarang dipindah jadi anak langsung `body`,
   tap Blur langsung membuka layar usap blur (usap langsung nyala).
   Testimoni contoh Kak Contoh sekarang memakai screenshot contoh,
   jadi alur Blur → Simpan → centang izin → Approve bisa dites
   langsung di Admin > Testi.

Urutan tes sesudah upload zip ini (config sudah diisi, pill LIVE):
kirim testimoni + screenshot dari HP/browser lain → login Admin →
Testi → **Muat Ulang Testi dari Server** → kiriman muncul →
**Blur Screenshot Buyer** → usap nama/nomor → **Simpan Hasil Blur** →
centang izin → **Approve**. Testimoni tampil di All Testimonials
dengan screenshot hasil blur ber-watermark.

## Update 26 Des: warna rata, font permanen, gerbang login, musik bawaan

1. **Warna atas-bawah sama.** Hero tidak lagi lebih pink/terang dari
   bagian bawah/footer: latar halaman satu maroon yang sama dari atas
   sampai footer (glow hero diturunkan, gradasi latar dipersempit).
   Warna Per Menu tetap jalan, tapi latarnya juga rata atas-bawah.
2. **Font permanen.** Terapkan font di Admin sekarang menulis langsung
   ke Supabase (`wb2_settings.fontPair`) saat itu juga + tersimpan di
   HP admin, jadi refresh tidak balik ke font bawaan. Database yang
   sudah jalan tetap perlu `patch-font-permanen.sql` sekali (kalau
   belum pernah) supaya buyer lain ikut melihat font pilihan.
3. **Gerbang login admin.** Tekan lama logo / `?admin=1` / tab Admin
   TIDAK langsung masuk: wajib login email + password admin dulu,
   menu admin tidak tampil sebelum login berhasil. Sekali login, sesi
   tersimpan di HP itu — refresh / tutup-buka web tidak login lagi,
   sampai pencet **Logout Admin**. Di HP/browser baru tetap wajib
   login. (Mode demo lokal tanpa Supabase menampilkan tombol
   "Masuk Demo Lokal" karena datanya masih contoh.)
4. **Musik bawaan permanen 1 menit 30 detik.** Potongan **Koyo Jogja
   Istimewa — Ndarboy Genk** (`koyo-jogja-1menit30.mp3`, ikut di zip
   rata sejajar `index.html` — wajib ikut ter-upload ke GitHub) sudah
   terpasang nempel di web menggantikan preview 30 detik: refresh
   tidak hilang, bunyi setelah tap pertama di web, otomatis jeda pas
   pindah app/tab (mis. ke WA), lanjut dari posisi terakhir pas
   balik, dan berulang otomatis sesudah 1 menit 30 detik selesai.
   Lagu link tambahan dari Admin > Musik tetap tersimpan di server
   seperti biasa; upload file tetap sesi ini saja.

Tes sesudah upload (config terisi, pill LIVE): buka web di browser
baru → tekan lama logo → harus muncul gerbang login (bukan langsung
masuk) → login → refresh → tekan lama logo langsung masuk tanpa
login → ganti font di Admin → Terapkan → refresh, font tetap →
tap pertama di beranda, musik bunyi → pindah ke WA (musik jeda) →
balik ke web (musik lanjut) → scroll atas sampai footer, warna
latarnya sama.

Font bawaan web sekarang **Cormorant Garamond + Montserrat** (elegan
maroon glossy), menggantikan font bawaan lama. Simpanan font lama
(`sekarang`) otomatis dibaca sebagai font elegan baru, jadi refresh
tidak balik ke font lama. Pilihan font gemes lain di Admin > Font
tetap bisa diterapkan dan tersimpan permanen seperti di atas.

Catatan font bawaan final (pilihan Wibi): **Fredoka + Nunito**.
Simpanan lama (`sekarang`) otomatis dibaca sebagai
Fredoka + Nunito, permanen dan tidak balik saat refresh.

Keamanan role: jalankan `patch-keamanan-role.sql` sekali di SQL
Editor (database yang sudah jalan) supaya peran Kasir-Viewer benar-
benar hanya bisa membaca di server (RLS), bukan cuma disembunyikan
di tampilan. Owner/Admin tetap bisa menulis seperti biasa.

## Update Notif Order Panel HP (26 Des 2026)

Order baru dari checkout buyer bunyi di panel notifikasi HP admin +
badge angka di ikon Admin WB + pop-up kalau web dibuka. Firebase project
**wibuyyyy-store**, config + VAPID sudah terpasang di `index.html` zip ini
(`WB_CONFIG` tetap keisi, jangan dikosongkan).

Urutan (detail + tabel masalah di `PANDUAN-NOTIF-ORDER.md`):

1. Jalankan `patch-notif-order-26des.sql` sekali di SQL Editor
   (atau tombol **Salin Patch Notif Order** di kartu Database admin).
2. Upload isi zip ke repo wibuyyyy-store, file rata di root.
3. Supabase → Edge Functions → buat `notify-order`, paste
   `edge-function-notify-order.ts` (tombol **Salin Edge Function Notif**),
   **matikan Verify JWT**, deploy. Ini penutup bug token Haechi:
   publishable key bukan JWT, Verify JWT nyala = push ditolak 401.
4. Secret `FIREBASE_SERVICE_ACCOUNT` diisi Wibi sendiri dari Firebase
   Console → Project settings → Service accounts → Generate new private
   key. Jangan kirim private key ke chat siapa pun.
5. Buka `?admin=1`, login, Admin → Promo → **Izinkan Notif di HP Ini** →
   **Tes Push Asli**. Status harus "token tersimpan di Supabase".
6. Tes order beneran dengan aplikasi admin tertutup.

Push memakai `sw.js` yang sama dengan PWA (tidak ada service worker
dobel), pesan data-only (tidak dobel tampil), token mati dibersihkan
otomatis server, satu order satu push.
