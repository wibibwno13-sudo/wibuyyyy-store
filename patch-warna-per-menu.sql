-- ============================================================================
-- PATCH KECIL: warna per menu admin permanen — wibuyyyy store
-- Jalankan SEKALI di Supabase Dashboard > SQL Editor > Run
-- (proyek wibuyyyy store yang lama, yang sama dengan wb2_).
--
-- Kenapa perlu: warna per menu (Admin > Warna > Warna Per Menu — Beranda,
-- Katalog, WB Club, Jasa Web, Info Toko, Admin; tiap menu background,
-- kartu/bubble, teks, tombol/aksen sendiri) sekarang disimpan permanen di
-- wb2_settings (key 'warnaPerMenu'), tapi RPC publik wb2_setting_publik
-- versi lama belum mengirimnya ke buyer. Patch ini cuma memperbarui RPC itu
-- (fontPair + warnaTema yang sudah ada tetap ikut terkirim).
--
-- Aman: idempoten, tidak menghapus/menimpa data apa pun. Kalau admin sudah
-- menyimpan warna per menu, pilihan itu TIDAK ditimpa.
-- Setelah Run: upload index.html/zip terbaru, login admin, buka
-- Admin > Warna > Warna Per Menu, pencet Terapkan sekali lagi di menu yang
-- diubah, lalu keluar-masuk web buat cek warnanya tidak balik lagi.
-- ============================================================================

-- Baris setting warna per menu (hanya kalau belum ada) — bawaan kosong
-- (semua menu ikut tema utama)
insert into public.wb2_settings(key, value)
values ('warnaPerMenu', '{}'::jsonb)
on conflict (key) do nothing;

-- Setting publik sekarang ikut mengirim warnaPerMenu ke semua buyer
create or replace function public.wb2_setting_publik()
returns jsonb language sql stable security definer
set search_path = public as $$
  select jsonb_build_object(
    'toggles',    coalesce((select value from public.wb2_settings where key='toggles'), '[]'::jsonb),
    'payments',   coalesce((select value from public.wb2_settings where key='payments'), '[]'::jsonb),
    'levelHarga', coalesce((select value from public.wb2_settings where key='levelHarga'), '{}'::jsonb),
    'wording',    coalesce((select value - 'payDanaNomor' - 'payGopayNomor'
                            from public.wb2_settings where key='wording'), '{}'::jsonb),
    'fontPair',   coalesce((select value from public.wb2_settings where key='fontPair'),
                           '"sekarang"'::jsonb),
    'warnaTema',  coalesce((select value from public.wb2_settings where key='warnaTema'),
                           '"maroon"'::jsonb),
    'warnaPerMenu', coalesce((select value from public.wb2_settings where key='warnaPerMenu'),
                           '{}'::jsonb),
    'promoAktif', coalesce((select value from public.wb2_settings where key='promoAktif'),
                           '[]'::jsonb),
    'musikPlaylist', coalesce((select value from public.wb2_settings where key='musikPlaylist'),
                           '[]'::jsonb)
  )
$$;

revoke all on function public.wb2_setting_publik() from public;
grant execute on function public.wb2_setting_publik() to anon, authenticated;

-- Cek hasil (opsional): harus keluar 1 baris warnaPerMenu
-- select key, value from public.wb2_settings where key = 'warnaPerMenu';
