-- ============================================================================
-- PATCH: Upload Testi khusus admin — wibuyyyy store
-- Jalankan SEKALI di Supabase Dashboard > SQL Editor > Run
-- (proyek wibuyyyy store yang lama, yang sama dengan wb2_).
--
-- Kenapa perlu: menu Upload Testi sekarang khusus admin (Admin -> Konten),
-- buyer tidak upload testi sama sekali, buyer hanya lihat Kata Buyer.
-- RPC wb2_kirim_testi versi lama bisa dipanggil publik/anon, jadi patch ini
-- menguncinya: hanya admin login (wb2_is_admin) yang bisa, anon dicabut.
--
-- Aman: idempoten, tidak menghapus data testi lama. Testi lama tetap ada,
-- tetap bisa di-approve/download dari Admin -> Konten.
-- Setelah Run: upload index.html/zip terbaru.
-- ============================================================================

-- Upload testimoni KHUSUS ADMIN (buyer tidak bisa kirim testi dari web;
-- buyer hanya lihat Kata Buyer. Masuk Menunggu, tampil setelah approve)
create or replace function public.wb2_kirim_testi(p jsonb)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare v_id text; v_data jsonb; v_status text;
begin
  if not public.wb2_is_admin() then
    raise exception 'Hanya admin yang bisa upload testimoni.';
  end if;
  if length(trim(coalesce(p->>'isi',''))) < 3 then
    raise exception 'Isi testimoninya dulu ya.';
  end if;
  if coalesce((p->>'izin')::boolean, false) is not true then
    raise exception 'Centang izin tampil dari buyer dulu ya — testi tidak tampil tanpa izin.';
  end if;
  if length(coalesce(p->>'foto','')) > 2000000 then
    raise exception 'Foto kegedean buat dikirim dari web (maks ±1,5 MB). Kecilkan dulu ya.';
  end if;
  if coalesce(p->>'foto','') <> ''
     and left(p->>'foto', 11) <> 'data:image/' then
    raise exception 'Format foto tidak didukung.';
  end if;
  v_status := case when coalesce((p->>'approve')::boolean, false)
                   then 'Approved' else 'Menunggu' end;
  v_id := 't-' || public.wb2_kode_baru('', 8);
  v_data := jsonb_build_object(
    'id', v_id,
    'nama', coalesce(nullif(trim(coalesce(p->>'nama','')),''),'Buyer wibuyyyy'),
    'isi', left(trim(p->>'isi'), 160),
    'foto', nullif(p->>'foto',''),
    'status', v_status, 'contoh', false,
    'bintang', least(5, greatest(1, coalesce((p->>'bintang')::int,5))),
    'izin', true, 'blur', coalesce((p->>'blur')::boolean,false),
    'cekIzin', true, 'cekBlur', coalesce((p->>'blur')::boolean,false));
  insert into public.wb2_testi(id, status, data) values (v_id, v_status, v_data);
  return jsonb_build_object('ok', true, 'id', v_id, 'status', v_status);
end $$;

revoke all on function public.wb2_kirim_testi(jsonb) from public, anon;
grant execute on function public.wb2_kirim_testi(jsonb) to authenticated;
