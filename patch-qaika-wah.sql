-- ============================================================================
-- PATCH: promo aktif + musik playlist + voucher tanggal mulai +
-- testimoni kategori/app/varian + kiriman buyer moderasi (rate limit)
-- wibuyyyy store — jalankan SEKALI di Supabase Dashboard > SQL Editor > Run
-- (proyek wibuyyyy store yang lama, yang sama dengan wb2_).
--
-- Aman: aditif wb2_, idempoten, TIDAK menghapus/menimpa data apa pun,
-- TIDAK seed katalog lagi. Promo/musik/warna yang sudah disimpan admin
-- tidak ditimpa (insert on conflict do nothing).
-- Setelah Run: upload index.html/zip terbaru, login admin, cek menu
-- Promo + Musik, terbitkan promo / tambah lagu, keluar-masuk web buat
-- memastikan tersimpan permanen.
-- Isi fungsi di patch ini sama dengan SQL lengkap assets/supabase-setup.sql.
-- ============================================================================

insert into public.wb2_settings(key, value) values
  ('warnaTema', '"maroon"'::jsonb),
  ('warnaPerMenu', '{}'::jsonb),
  ('promoAktif', '[]'::jsonb),
  ('musikPlaylist', '[]'::jsonb)
on conflict (key) do nothing;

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

create or replace function public.wb2_voucher_hitung(
  p_kode text, p_subtotal bigint, p_member text, p_exclude_order text default '')
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare
  v public.wb2_vouchers%rowtype;
  v_disc bigint; v_sisa int; v_reservasi int;
begin
  select * into v from public.wb2_vouchers
   where kode = upper(trim(coalesce(p_kode,'')));
  if not found then
    return jsonb_build_object('ok',false,'disc',0,
      'msg','Kode voucher tidak ditemukan.');
  end if;
  if not v.aktif then
    return jsonb_build_object('ok',false,'disc',0,
      'msg','Voucher '||v.kode||' lagi nonaktif.');
  end if;
  if coalesce(v.data->>'mulai','') <> ''
     and (v.data->>'mulai')::date > current_date then
    return jsonb_build_object('ok',false,'disc',0,
      'msg','Voucher '||v.kode||' baru berlaku mulai '
            || to_char((v.data->>'mulai')::date,'DD Mon YYYY') || '.');
  end if;
  if v.expiry is not null and v.expiry < current_date then
    return jsonb_build_object('ok',false,'disc',0,
      'msg','Voucher '||v.kode||' sudah expired.');
  end if;
  select count(*) into v_reservasi from public.wb2_orders o
   where o.voucher_kode = v.kode
     and o.data->>'voucherState' = 'reserved'
     and o.status = 'Belum Bayar'
     and o.kode <> coalesce(p_exclude_order,'');
  v_sisa := greatest(0, coalesce((v.data->>'kuota')::int,0)
                      - coalesce((v.data->>'terpakaiCount')::int,0)
                      - v_reservasi);
  if v_sisa <= 0 then
    return jsonb_build_object('ok',false,'disc',0,
      'msg','Kuota voucher '||v.kode||' sudah habis.');
  end if;
  if p_subtotal < coalesce((v.data->>'minBelanja')::bigint,0) then
    return jsonb_build_object('ok',false,'disc',0,
      'msg','Voucher '||v.kode||' butuh min. belanja Rp'
            || to_char((v.data->>'minBelanja')::bigint,'FM999G999G999') || '.');
  end if;
  if coalesce(v.data->>'memberKode','') <> ''
     and upper(trim(coalesce(p_member,''))) <> upper(v.data->>'memberKode') then
    return jsonb_build_object('ok',false,'disc',0,
      'msg','Voucher ini khusus member tertentu. Isi kode member itu di checkout.');
  end if;
  if coalesce(v.data->>'sekaliPer','') = 'member' then
    if trim(coalesce(p_member,'')) = '' then
      return jsonb_build_object('ok',false,'disc',0,
        'msg','Voucher '||v.kode||' sekali pakai per member — isi kode member di checkout dulu.');
    end if;
    if coalesce(v.data->'usedBy','[]'::jsonb) ? upper(trim(p_member)) then
      return jsonb_build_object('ok',false,'disc',0,
        'msg','Member itu sudah pernah memakai voucher '||v.kode||'.');
    end if;
    if exists (select 1 from public.wb2_orders o
                where o.voucher_kode = v.kode
                  and o.data->>'voucherState' = 'reserved'
                  and o.status = 'Belum Bayar'
                  and upper(o.member_kode) = upper(trim(p_member))
                  and o.kode <> coalesce(p_exclude_order,'')) then
      return jsonb_build_object('ok',false,'disc',0,
        'msg','Voucher '||v.kode||' lagi direservasi order Belum Bayar milik member itu.');
    end if;
  end if;
  if coalesce(v.data->>'tipe','') = 'nominal' then
    v_disc := least(coalesce((v.data->>'nilai')::bigint,0), p_subtotal);
  else
    v_disc := round(p_subtotal * coalesce((v.data->>'nilai')::numeric,0) / 100)::bigint;
  end if;
  if coalesce((v.data->>'maksDiskon')::bigint,0) > 0 then
    v_disc := least(v_disc, (v.data->>'maksDiskon')::bigint);
  end if;
  v_disc := greatest(0, least(p_subtotal, v_disc));
  if v_disc <= 0 then
    return jsonb_build_object('ok',false,'disc',0,
      'msg','Voucher '||v.kode||' belum menghasilkan diskon buat keranjang ini.');
  end if;
  return jsonb_build_object('ok',true,'disc',v_disc,'kode',v.kode,
    'msg','Voucher '||v.kode||' kepakai, potongan Rp'
          || to_char(v_disc,'FM999G999G999') || '.');
end $$;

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
    'kategori', left(coalesce(p->>'kategori',''),40),
    'app', left(coalesce(p->>'app',''),40),
    'varian', left(coalesce(p->>'varian',''),48),
    'sumber', 'admin',
    'bintang', least(5, greatest(1, coalesce((p->>'bintang')::int,5))),
    'izin', true, 'blur', coalesce((p->>'blur')::boolean,false),
    'cekIzin', true, 'cekBlur', coalesce((p->>'blur')::boolean,false));
  insert into public.wb2_testi(id, status, data) values (v_id, v_status, v_data);
  return jsonb_build_object('ok', true, 'id', v_id, 'status', v_status);
end $$;

create or replace function public.wb2_kirim_testi_buyer(p jsonb)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare v_id text; v_nama text; v_isi text; v_kat text;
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
      'status', 'Menunggu', 'contoh', false,
      'kategori', v_kat,
      'app', left(trim(p->>'app'),40),
      'varian', left(trim(coalesce(p->>'varian','')),48),
      'linkWeb', case when v_kat = 'Jasa Web'
                       and trim(coalesce(p->>'linkWeb','')) ~* '^https?://[^[:space:]]+\.[^[:space:]]+$'
                      then left(trim(p->>'linkWeb'),200) else '' end,
      'sumber', 'buyer',
      'bintang', least(5, greatest(1, coalesce((p->>'bintang')::int,5))),
      'izin', true, 'blur', true, 'cekIzin', false, 'cekBlur', true));
  return jsonb_build_object('ok', true, 'id', v_id, 'status', 'Menunggu');
end $$;

revoke all on function public.wb2_setting_publik() from public;
grant execute on function public.wb2_setting_publik() to anon, authenticated;
revoke all on function public.wb2_voucher_hitung(text,bigint,text,text) from public, anon, authenticated;
revoke all on function public.wb2_kirim_testi(jsonb) from public, anon;
grant execute on function public.wb2_kirim_testi(jsonb) to authenticated;
revoke all on function public.wb2_kirim_testi_buyer(jsonb) from public;
grant execute on function public.wb2_kirim_testi_buyer(jsonb) to anon, authenticated;
