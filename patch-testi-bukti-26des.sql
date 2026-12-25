-- ============================================================================
-- PATCH: Bukti testimoni buyer (Order ID + screenshot) — wibuyyyy store
-- Jalankan SEKALI di Supabase Dashboard > SQL Editor > Run
-- (proyek wibuyyyy store yang lama, yang sama dengan wb2_).
-- Urutan: patch ini paling akhir, setelah patch-loyalty-checkout-26des.sql.
--
-- Kenapa perlu: form Kirim Testimoni sekarang ada kolom bukti opsional
-- biar buyer percaya testimoni bukan karangan:
--   1. Order ID — diverifikasi server ke tabel order (kalau diisi tapi
--      ordernya tidak ada, kiriman ditolak). Tampil di testimoni publik
--      dan bisa dicek buyer lain di menu Cek Status Order.
--   2. Screenshot chat order — disimpan MENTAH khusus admin
--      (fotoBukti). Admin blur nama + nomor WA di web (tombol Blur
--      Screenshot Buyer di Admin > Testi), hasil blur ber-watermark
--      logo WB yang tampil publik setelah approve. Approve terkunci
--      selama screenshot belum di-blur.
-- Moderasi tetap: kiriman buyer masuk Menunggu, tidak tampil sebelum
-- di-approve admin. wb2_testi_publik juga dikunci di sini supaya
-- screenshot mentah tidak pernah bocor ke publik.
--
-- Aman: idempoten (create or replace), tidak menghapus data apa pun.
-- Setelah Run: upload isi zip terbaru rata root, lalu tes HP.
-- ============================================================================

create or replace function public.wb2_testi_publik()
returns jsonb language sql stable security definer
set search_path = public as $$
  select coalesce(jsonb_agg(
    (t.data - 'cekIzin' - 'cekBlur' - 'fotoBukti')
      || jsonb_build_object('status','Approved')
    order by t.created_at desc
  ), '[]'::jsonb)
  from public.wb2_testi t where t.status = 'Approved'
$$;

create or replace function public.wb2_kirim_testi_buyer(p jsonb)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare v_id text; v_nama text; v_isi text; v_kat text;
        v_order text; v_order_ok boolean := false; v_foto text;
begin
  v_nama := left(trim(coalesce(p->>'nama','')),24);
  v_isi := left(trim(coalesce(p->>'isi','')),160);
  v_kat := coalesce(nullif(trim(coalesce(p->>'kategori','')),''),'Streaming');
  if length(v_nama) < 2 then
    raise exception 'Nama / username diisi dulu ya.';
  end if;
  if length(trim(coalesce(p->>'app',''))) < 1 then
    raise exception 'App / produknya diisi dulu ya.';
  end if;
  if length(v_isi) < 8 then
    raise exception 'Isi testimoninya minimal 8 karakter ya.';
  end if;
  if coalesce((p->>'izin')::boolean, false) is not true then
    raise exception 'Centang izin tampil dulu ya — testimoni tidak ditampilkan tanpa izin.';
  end if;
  if v_kat not in ('Streaming','Musik','Editing','AI & Lainnya','Jasa Web') then
    v_kat := 'Streaming';
  end if;
  -- Bukti Order ID (opsional): kalau diisi, wajib order beneran ada di
  -- toko — biar testimoni tidak bisa ngarang order. Buyer lain bisa
  -- mengecek kode yang sama di menu Cek Status Order.
  v_order := upper(regexp_replace(trim(coalesce(p->>'orderId','')), '\s+', '', 'g'));
  if v_order ~ '^[A-Z0-9]{6}$' then
    v_order := 'ORD-' || v_order;
  end if;
  if v_order <> '' then
    if v_order !~ '^ORD-[A-Z0-9]{4,10}$' then
      raise exception 'Order ID-nya belum pas — contoh: ORD-XXXXXX (atau kosongkan saja, opsional).';
    end if;
    select exists (select 1 from public.wb2_orders o where o.kode = v_order)
      into v_order_ok;
    if not v_order_ok then
      raise exception 'Order ID % tidak ditemukan di toko — cek lagi kodenya, atau kosongkan kolomnya (opsional).', v_order;
    end if;
  end if;
  -- Bukti screenshot chat order (opsional): disimpan MENTAH khusus
  -- admin (fotoBukti). Tidak pernah keluar lewat wb2_testi_publik;
  -- admin blur nama/WA dulu, hasil blur yang tampil publik setelah
  -- approve. Ada screenshot = checklist blur admin belum selesai.
  v_foto := nullif(p->>'fotoBukti','');
  if v_foto is not null then
    if left(v_foto, 11) <> 'data:image/' then
      raise exception 'Format screenshot tidak didukung.';
    end if;
    if length(v_foto) > 900000 then
      raise exception 'Screenshot kegedean buat dikirim dari web — crop bagian chat ordernya saja ya.';
    end if;
  end if;
  if exists (select 1 from public.wb2_testi t
             where lower(t.data->>'nama') = lower(v_nama)
               and lower(t.data->>'isi') = lower(v_isi)) then
    raise exception 'Testimoni yang sama sudah pernah dikirim — tidak dikirim dobel ya.';
  end if;
  if (select count(*) from public.wb2_testi t
      where lower(t.data->>'nama') = lower(v_nama)
        and t.status = 'Menunggu'
        and t.created_at > now() - interval '1 day') >= 3 then
    raise exception 'Batas kiriman testimoni hari ini sudah tercapai. Makasih banyak ya kak.';
  end if;
  if (select count(*) from public.wb2_testi t where t.status = 'Menunggu') >= 50 then
    raise exception 'Antrian moderasi testimoni lagi penuh. Coba lagi besok ya kak.';
  end if;
  v_id := 't-' || public.wb2_kode_baru('', 8);
  insert into public.wb2_testi(id, status, data) values (v_id, 'Menunggu',
    jsonb_build_object(
      'id', v_id, 'nama', v_nama, 'isi', v_isi, 'foto', null,
      'fotoBukti', v_foto, 'buktiBlur', false,
      'orderId', v_order, 'orderTerverifikasi', v_order_ok,
      'status', 'Menunggu', 'contoh', false,
      'kategori', v_kat,
      'app', left(trim(p->>'app'),40),
      'varian', left(trim(coalesce(p->>'varian','')),48),
      'linkWeb', case when v_kat = 'Jasa Web'
                       and trim(coalesce(p->>'linkWeb','')) ~* '^https?://[^[:space:]]+\.[^[:space:]]+$'
                      then left(trim(p->>'linkWeb'),200) else '' end,
      'sumber', 'buyer',
      'bintang', least(5, greatest(1, coalesce((p->>'bintang')::int,5))),
      'izin', true, 'blur', v_foto is null,
      'cekIzin', false, 'cekBlur', v_foto is null));
  return jsonb_build_object('ok', true, 'id', v_id, 'status', 'Menunggu');
end $$;
revoke all on function public.wb2_kirim_testi_buyer(jsonb) from public;
grant execute on function public.wb2_kirim_testi_buyer(jsonb) to anon, authenticated;
