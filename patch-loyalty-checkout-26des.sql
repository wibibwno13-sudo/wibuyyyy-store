-- ============================================================================
-- PATCH WIbuyyyy 26 Dec 2026 — checkout WA + loyalty pilihan buyer
-- Jalankan SEKALI di SQL Editor proyek Supabase wibuyyyy store yang SUDAH
-- jalan (database lama). Aditif: tidak hapus tabel/data buyer.
-- Isi: payment tidak tampil di web (checkout langsung WA, stok dulu baru
-- bayar), total WA tidak dobel (wording lama dibersihkan), kartu member
-- selamanya, stamp 8 bulan, tukar 4 langsung voucher 10% maks Rp15rb,
-- tukar 8 buyer pilih sendiri (Canva/Viu/WeTV/iQIYI 1bln / Netflix
-- sharing 7 hari, bukan random, batas 30 hari), member otomatis dari
-- nomor WA checkout + buyer baru langsung terdaftar.
-- ============================================================================

-- fungsi lama yang signature-nya berubah dibuang dulu biar tidak ambigu
drop function if exists public.wb2_voucher_cek(text,bigint,text);
drop function if exists public.wb2_member_tukar(text,text);


-- Loyalty terkunci: kartu member berlaku SELAMANYA, stamp berlaku 8 bulan,
-- stamp ke-8 batas tukar 30 hari. Fungsi ini membersihkan stamp yang
-- sudah lewat masa/batasnya (kartunya sendiri tidak pernah expired).
create or replace function public.wb2_stamp_bersih(p_kode text)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare m public.wb2_members%rowtype; v_stamps int; v_reset boolean := false;
begin
  select * into m from public.wb2_members
   where kode = upper(trim(coalesce(p_kode,''))) for update;
  if not found then return null; end if;
  v_stamps := coalesce((m.data->>'stamps')::int, m.stamps, 0);
  if v_stamps >= 8
     and coalesce(m.data->>'tukar8Deadline','') ~ '^\d{4}-\d{2}-\d{2}$'
     and (m.data->>'tukar8Deadline')::date < current_date then
    v_reset := true;
  elsif v_stamps < 8 and v_stamps > 0
     and coalesce(m.data->>'stampBerlakuSampai','') ~ '^\d{4}-\d{2}-\d{2}$'
     and (m.data->>'stampBerlakuSampai')::date < current_date then
    v_reset := true;
  end if;
  if v_reset then
    update public.wb2_members
       set stamps = 0,
           data = m.data || jsonb_build_object(
             'stamps', 0, 'berlakuSampai', '',
             'stampBerlakuSampai', '', 'tukar8Deadline', '')
     where kode = m.kode returning * into m;
  elsif coalesce(m.data->>'berlakuSampai','') <> '' then
    update public.wb2_members
       set data = jsonb_set(m.data, '{berlakuSampai}', '""'::jsonb)
     where kode = m.kode returning * into m;
  end if;
  return m.data;
end $$;


-- Validasi voucher di server (dipakai cek + checkout)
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
      'msg','Voucher ini khusus member tertentu. Pakai nomor WhatsApp member itu di checkout — member dikenali otomatis dari nomor WA.');
  end if;
  if coalesce(v.data->>'sekaliPer','') = 'member' then
    if trim(coalesce(p_member,'')) = '' then
      return jsonb_build_object('ok',false,'disc',0,
        'msg','Voucher '||v.kode||' sekali pakai per member — isi nomor WhatsApp checkout dulu, member dikenali otomatis dari nomor itu.');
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

create or replace function public.wb2_voucher_cek(
  p_kode text, p_subtotal bigint, p_member text default '', p_wa text default '')
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare v_member text := upper(trim(coalesce(p_member,'')));
begin
  -- member dikenali otomatis dari nomor WhatsApp checkout
  if public.wb2_norm_wa(p_wa) ~ '^628[0-9]{8,12}$' then
    select kode into v_member from public.wb2_members
     where wa_norm = public.wb2_norm_wa(p_wa);
    v_member := coalesce(v_member, '');
  end if;
  return public.wb2_voucher_hitung(p_kode, p_subtotal, v_member, '');
end $$;

-- Checkout buyer: harga dihitung ulang dari katalog server (anti utak-atik),
-- stok + voucher + blacklist divalidasi server. Order masuk Belum Bayar.
create or replace function public.wb2_buat_order(p jsonb)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  v_nama text := trim(coalesce(p->>'nama',''));
  v_wa text := trim(coalesce(p->>'wa',''));
  v_wa_norm text := public.wb2_norm_wa(p->>'wa');
  v_member_kode text := upper(trim(coalesce(p->>'memberKode','')));
  v_voucher_kode text := upper(trim(coalesce(p->>'voucherKode','')));
  v_items jsonb := '[]'::jsonb;
  v_sub bigint := 0; v_disc bigint := 0; v_hemat bigint := 0;
  v_kode text; it jsonb; prod public.wb2_products%rowtype;
  v_var jsonb; v_vs jsonb; v_publik bigint; v_final bigint; v_qty int;
  v_member public.wb2_members%rowtype; v_level text := 'Biasa';
  v_member_baru boolean := false; v_data_member jsonb;
  v_level_persen numeric := 0; v_khusus bigint; v_modal bigint;
  v_voucher jsonb; v_order jsonb; v_terpakai int;
begin
  if length(v_nama) < 2 then raise exception 'Nama / username checkout diisi dulu ya.'; end if;
  if v_wa_norm !~ '^628[0-9]{8,12}$' then
    raise exception 'Nomor WhatsApp checkout belum pas — admin butuh nomor aktif.';
  end if;
  if jsonb_typeof(p->'items') <> 'array' or jsonb_array_length(p->'items') = 0 then
    raise exception 'Keranjangnya masih kosong, kak.';
  end if;
  if jsonb_array_length(p->'items') > 30 then
    raise exception 'Item keranjang kebanyakan, chat admin di WA ya.';
  end if;
  if exists (select 1 from public.wb2_blacklist b
              where b.wa_norm = v_wa_norm and b.status = 'Blacklist') then
    raise exception 'Checkout ditahan. Chat admin di WhatsApp dulu ya, keranjangmu tidak hilang.';
  end if;

  -- Member dikenali OTOMATIS dari nomor WhatsApp checkout (buyer tidak
  -- ketik kode/scan). Buyer baru langsung terdaftar jadi member dari
  -- nama + nomor WA checkout pertama; kode member dikembalikan ke web
  -- buat diberitahu di pesan WA. Kartu berlaku selamanya.
  select * into v_member from public.wb2_members where wa_norm = v_wa_norm;
  if not found then
    loop
      v_member_kode := 'WB-MBR-' || public.wb2_kode_baru('', 6);
      exit when not exists (select 1 from public.wb2_members where kode = v_member_kode);
    end loop;
    v_data_member := jsonb_build_object(
      'id', 'm-' || lower(v_member_kode), 'nama', v_nama, 'wa', v_wa,
      'kode', v_member_kode, 'stamps', 0, 'level', 'Biasa',
      'refKode', upper(regexp_replace(split_part(v_nama,' ',1),
                                     '[^A-Za-z0-9]','','g'))
                 || '-' || public.wb2_kode_baru('', 4),
      'mulai', to_char(current_date,'YYYY-MM-DD'),
      'berlakuSampai', '', 'stampBerlakuSampai', '', 'tukar8Deadline', '',
      'stampOrders', '{}'::jsonb,
      'history', jsonb_build_array(jsonb_build_object(
        'waktu', to_char(current_date,'YYYY-MM-DD'), 'delta', 0,
        'alasan', 'Terdaftar otomatis dari checkout pertama — kartu berlaku selamanya, stamp berlaku 8 bulan',
        'order', '')),
      'hadiah', '[]'::jsonb);
    insert into public.wb2_members(kode, wa_norm, nama, stamps, level, data)
    values (v_member_kode, v_wa_norm, v_nama, 0, 'Biasa', v_data_member);
    select * into v_member from public.wb2_members where kode = v_member_kode;
    v_member_baru := true;
  else
    perform public.wb2_stamp_bersih(v_member.kode);
    select * into v_member from public.wb2_members where kode = v_member.kode;
    v_member_kode := v_member.kode;
  end if;
  if v_member.level in ('Member','Reseller') then
    v_level := v_member.level;
    select coalesce((value->>v_level)::numeric,0) into v_level_persen
      from public.wb2_settings where key = 'levelHarga';
  end if;

  for it in select * from jsonb_array_elements(p->'items') loop
    v_qty := coalesce((it->>'qty')::int, 1);
    if v_qty < 1 or v_qty > 10 then
      raise exception 'Jumlah per item harus 1–10 pcs.';
    end if;
    select * into prod from public.wb2_products where id = it->>'pid';
    if not found or prod.hidden then
      raise exception 'Ada produk di keranjang yang sudah tidak tersedia. Cek keranjang lagi ya.';
    end if;
    v_var := prod.data->'v' -> coalesce((it->>'vi')::int, -1);
    v_vs  := prod.data->'vs' -> coalesce((it->>'vi')::int, -1);
    if v_var is null then
      raise exception 'Varian % sudah tidak ada. Hapus & pilih ulang ya.', prod.nama;
    end if;
    if coalesce(v_vs->>'stok','tanya') = 'habis' then
      raise exception 'Stok % % lagi habis.', prod.nama, v_var->>0;
    end if;
    if v_vs ? 'jumlah' and v_vs->'jumlah' <> 'null'::jsonb then
      select coalesce(sum((oi->>'qty')::int),0) into v_terpakai
        from public.wb2_orders o,
             jsonb_array_elements(coalesce(o.data->'items','[]'::jsonb)) oi
       where o.status <> 'Batal'
         and oi->>'pid' = prod.id
         and (oi->>'vi')::int = (it->>'vi')::int;
      if v_qty > greatest(0, (v_vs->>'jumlah')::int - v_terpakai) then
        raise exception 'Stok tersedia % % tinggal %.', prod.nama, v_var->>0,
          greatest(0, (v_vs->>'jumlah')::int - v_terpakai);
      end if;
    end if;
    v_publik := (v_var->>1)::bigint;
    v_final := v_publik;
    v_modal := coalesce((v_vs->>'modal')::bigint, 0);
    if v_level <> 'Biasa' then
      v_khusus := coalesce((v_vs->>(case when v_level='Member' then 'hm' else 'hr' end))::bigint, 0);
      if v_khusus > 0 and (coalesce((v_vs->>'levelOverride')::boolean,false)
                           or v_khusus >= v_publik) then
        v_final := least(v_publik, v_khusus);
      elsif v_level_persen > 0 then
        v_final := greatest(1000,
          (round(v_publik * (100 - v_level_persen) / 100 / 500) * 500)::bigint);
      end if;
      if not coalesce((v_vs->>'levelOverride')::boolean,false) and v_modal > 0 then
        v_final := greatest(v_final, least(v_publik, v_modal));
      end if;
      if v_final > v_publik then v_final := v_publik; end if;
    end if;
    v_sub := v_sub + v_final * v_qty;
    v_hemat := v_hemat + (v_publik - v_final) * v_qty;
    v_items := v_items || jsonb_build_object(
      'pid', prod.id, 'vi', (it->>'vi')::int,
      'nama', prod.nama, 'varian', v_var->>0,
      'qty', v_qty, 'harga', v_final, 'hargaPublik', v_publik,
      'level', v_level, 'renewalKode', coalesce(it->>'renewalKode',''),
      'modal', v_modal);
  end loop;

  if v_voucher_kode <> '' then
    v_voucher := public.wb2_voucher_hitung(v_voucher_kode, v_sub, v_member_kode, '');
    if not (v_voucher->>'ok')::boolean then
      raise exception '%', v_voucher->>'msg';
    end if;
    v_disc := (v_voucher->>'disc')::bigint;
  end if;

  loop
    v_kode := public.wb2_kode_baru('ORD-', 6);
    exit when not exists (select 1 from public.wb2_orders where kode = v_kode);
  end loop;

  v_order := jsonb_build_object(
    'kode', v_kode, 'nama', v_nama, 'wa', v_wa,
    'device', trim(coalesce(p->>'device','')),
    'lokasi', trim(coalesce(p->>'lokasi','')),
    'payment', 'Via WA',
    'memberKode', v_member_kode, 'status', 'Belum Bayar',
    'subtotal', v_sub, 'disc', v_disc,
    'voucherKode', case when v_disc > 0 then v_voucher_kode else '' end,
    'voucherState', case when v_disc > 0 then 'reserved' else '' end,
    'voucherPenanda', '',
    'total', v_sub - v_disc, 'stempelDiberi', false,
    'waktu', to_char(now() at time zone 'utc','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'tahap', 'Menunggu Bayar',
    'sumber', coalesce(nullif(trim(coalesce(p->>'sumber','')),''),'Web'),
    'referralKode', upper(trim(coalesce(p->>'referral',''))),
    'pembawaKode', '', 'renewalKode', '', 'renewals', '[]'::jsonb,
    'renewalApplied', false, 'renewalSnapshots', '[]'::jsonb,
    'catatanInternal', '', 'refRewardDiberi', false, 'gateway', null,
    'hematLevel', v_hemat,
    'modalTotal', (select coalesce(sum((x->>'modal')::bigint * (x->>'qty')::int),0)
                     from jsonb_array_elements(v_items) x),
    'riwayatStatus', jsonb_build_array(jsonb_build_object(
      'waktu', to_char(now() at time zone 'utc','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
      'teks', 'Order dibuat — Menunggu Bayar')),
    'items', v_items,
    'catatan', trim(coalesce(p->>'catatan',''))
  );

  insert into public.wb2_orders(kode, status, total, wa_norm, member_kode,
                               voucher_kode, data)
  values (v_kode, 'Belum Bayar', v_sub - v_disc, v_wa_norm, v_member_kode,
          case when v_disc > 0 then v_voucher_kode else '' end, v_order);

  insert into public.wb2_audit(id, aksi, detail, peran, data)
  values ('rpc-' || v_kode, 'Checkout buyer',
          'Order ' || v_kode || ' · Rp' || to_char(v_sub - v_disc,'FM999G999G999'),
          'Buyer', '{}'::jsonb)
  on conflict (id) do nothing;

  return jsonb_build_object('ok', true, 'kode', v_kode,
    'subtotal', v_sub, 'disc', v_disc, 'total', v_sub - v_disc,
    'hematLevel', v_hemat, 'items', v_items,
    'memberKode', v_member_kode, 'memberBaru', v_member_baru,
    'member', (select data from public.wb2_members where kode = v_member_kode),
    'voucherKode', case when v_disc > 0 then v_voucher_kode else '' end);
end $$;

-- Cek rekap akun pakai kode akses (hash; email/WA ter-masking, tanpa password)
create or replace function public.wb2_cek_akun(p_kode text)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare a public.wb2_akun%rowtype; m public.wb2_members%rowtype;
begin
  select * into a from public.wb2_akun
   where kode_hash = public.wb2_hash_kode(p_kode) and kode_hash <> '';
  if not found then return jsonb_build_object('ok', false); end if;
  if coalesce(a.wa_norm,'') <> '' then
    select * into m from public.wb2_members where wa_norm = a.wa_norm;
  end if;
  return jsonb_build_object('ok', true,
    'nama', coalesce(a.data->>'nama',''),
    'produk', coalesce(a.data->>'produk',''),
    'emailMask', public.wb2_mask_email(a.data->>'email'),
    'waMask', public.wb2_mask_wa(a.data->>'wa'),
    'mulai', coalesce(a.data->>'mulai',''),
    'durasiHari', coalesce((a.data->>'durasiHari')::int, 30),
    'harga', coalesce((a.data->>'harga')::bigint, 0),
    'kode', upper(trim(p_kode)),
    'memberKode', coalesce(m.kode,''),
    'member', case when m.kode is null then null else jsonb_build_object(
      'id', 'm-' || lower(m.kode), 'nama', coalesce(m.data->>'nama',''),
      'wa', public.wb2_mask_wa(m.data->>'wa'), 'kode', m.kode,
      'stamps', coalesce((m.data->>'stamps')::int, m.stamps, 0),
      'level', coalesce(m.data->>'level', m.level, 'Biasa'), 'refKode', '',
      'mulai', coalesce(m.data->>'mulai',''),
      'berlakuSampai', '',
      'stampBerlakuSampai', coalesce(m.data->>'stampBerlakuSampai',''),
      'tukar8Deadline', coalesce(m.data->>'tukar8Deadline',''),
      'stampOrders', coalesce(m.data->'stampOrders','{}'::jsonb),
      'history', coalesce(m.data->'history','[]'::jsonb),
      'hadiah', coalesce(m.data->'hadiah','[]'::jsonb))
    end);
end $$;

create or replace function public.wb2_member_buka(p_nama text, p_wa text)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  v_wa_norm text := public.wb2_norm_wa(p_wa);
  m public.wb2_members%rowtype; v_kode text; v_data jsonb;
begin
  if length(trim(coalesce(p_nama,''))) < 2 then
    raise exception 'Nama / username diisi dulu ya.';
  end if;
  if v_wa_norm !~ '^628[0-9]{8,12}$' then
    raise exception 'Nomor WhatsApp belum pas — pakai nomor aktif kamu ya.';
  end if;
  select * into m from public.wb2_members where wa_norm = v_wa_norm;
  if found then
    return jsonb_build_object('ok', true, 'baru', false,
      'member', public.wb2_stamp_bersih(m.kode));
  end if;
  loop
    v_kode := 'WB-MBR-' || public.wb2_kode_baru('', 6);
    exit when not exists (select 1 from public.wb2_members where kode = v_kode);
  end loop;
  v_data := jsonb_build_object(
    'id', 'm-' || lower(v_kode), 'nama', trim(p_nama), 'wa', trim(p_wa),
    'kode', v_kode, 'stamps', 0, 'level', 'Biasa',
    'refKode', upper(regexp_replace(split_part(trim(p_nama),' ',1),
                                   '[^A-Za-z0-9]','','g'))
               || '-' || public.wb2_kode_baru('', 4),
    'mulai', to_char(current_date,'YYYY-MM-DD'),
    'berlakuSampai', '', 'stampBerlakuSampai', '', 'tukar8Deadline', '',
    'stampOrders', '{}'::jsonb, 'history', '[]'::jsonb, 'hadiah', '[]'::jsonb
  );
  insert into public.wb2_members(kode, wa_norm, nama, stamps, level, data)
  values (v_kode, v_wa_norm, trim(p_nama), 0, 'Biasa', v_data);
  return jsonb_build_object('ok', true, 'baru', true, 'member', v_data);
end $$;

create or replace function public.wb2_member_cek_kode(p_kode text)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare m public.wb2_members%rowtype; v_data jsonb;
begin
  select * into m from public.wb2_members
   where kode = upper(trim(coalesce(p_kode,'')));
  if not found then return jsonb_build_object('ok', false); end if;
  v_data := public.wb2_stamp_bersih(m.kode);
  return jsonb_build_object('ok', true, 'member', jsonb_build_object(
    'id', 'm-' || lower(m.kode), 'nama', coalesce(v_data->>'nama',''),
    'wa', public.wb2_mask_wa(v_data->>'wa'), 'kode', m.kode,
    'stamps', coalesce((v_data->>'stamps')::int, 0),
    'level', coalesce(v_data->>'level', m.level, 'Biasa'), 'refKode', '',
    'mulai', coalesce(v_data->>'mulai',''),
    'berlakuSampai', '',
    'stampBerlakuSampai', coalesce(v_data->>'stampBerlakuSampai',''),
    'tukar8Deadline', coalesce(v_data->>'tukar8Deadline',''),
    'stampOrders', coalesce(v_data->'stampOrders','{}'::jsonb),
    'history', coalesce(v_data->'history','[]'::jsonb),
    'hadiah', coalesce(v_data->'hadiah','[]'::jsonb)));
end $$;

-- Tukar stamp LANGSUNG (tanpa persetujuan admin):
-- 4 stamp -> voucher diskon 10% maks. Rp15.000 langsung kebentuk.
-- 8 stamp -> buyer pilih sendiri 1 app (bukan random), admin kirim via WA.
create or replace function public.wb2_member_tukar(
  p_kode text, p_jenis text, p_pilihan text default '')
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  m public.wb2_members%rowtype; v_butuh int; v_stamps int;
  v_reward jsonb; v_voucher jsonb := null; v_voucher_kode text := '';
  v_hadiah jsonb; v_history jsonb; v_pending_id text;
begin
  if p_jenis = 'voucher4' then v_butuh := 4;
  elsif p_jenis = 'free8' then v_butuh := 8;
    if coalesce(p_pilihan,'') not in
       ('Canva 1 Bulan','Viu 1 Bulan','WeTV 1 Bulan','iQIYI 1 Bulan',
        'Netflix Sharing 7 Hari') then
      raise exception 'Pilih dulu app gratismu sendiri (Canva / Viu / WeTV / iQIYI 1 bulan, atau Netflix Sharing 7 hari) — hadiahnya bukan random.';
    end if;
  else raise exception 'Jenis tukar tidak dikenal.';
  end if;
  perform public.wb2_stamp_bersih(p_kode);
  select * into m from public.wb2_members
   where kode = upper(trim(coalesce(p_kode,''))) for update;
  if not found then raise exception 'Kartu member tidak ditemukan.'; end if;
  v_stamps := coalesce((m.data->>'stamps')::int, m.stamps, 0);
  if v_stamps < v_butuh then
    raise exception 'Stamp kamu % dari % — belum cukup buat tukar ini.', v_stamps, v_butuh;
  end if;
  v_stamps := v_stamps - v_butuh;
  -- permintaan lama yang menunggu jenis yang sama ikut terselesaikan
  select r->>'id' into v_pending_id
    from jsonb_array_elements(coalesce(m.data->'hadiah','[]'::jsonb)) r
   where r->>'jenis' = p_jenis and r->>'status' = 'Menunggu Persetujuan'
   limit 1;
  select coalesce(jsonb_agg(r), '[]'::jsonb) into v_hadiah
    from jsonb_array_elements(coalesce(m.data->'hadiah','[]'::jsonb)) r
   where not (r->>'jenis' = p_jenis and r->>'status' = 'Menunggu Persetujuan');
  if p_jenis = 'voucher4' then
    loop
      v_voucher_kode := 'WB10-' || public.wb2_kode_baru('', 6);
      exit when not exists (select 1 from public.wb2_vouchers where kode = v_voucher_kode);
    end loop;
    v_voucher := jsonb_build_object(
      'id', 'v-' || lower(v_voucher_kode), 'kode', v_voucher_kode,
      'tipe', 'persen', 'nilai', 10, 'kuota', 1, 'terpakaiCount', 0,
      'mulai', to_char(current_date,'YYYY-MM-DD'),
      'expiry', to_char(current_date + interval '30 days','YYYY-MM-DD'),
      'minBelanja', 0, 'maksDiskon', 15000, 'aktif', true,
      'sekaliPer', 'member', 'memberKode', m.kode,
      'sumber', 'Tukar 4 stamp ' || coalesce(m.data->>'nama',''),
      'usedBy', '[]'::jsonb);
    insert into public.wb2_vouchers(kode, aktif, expiry, data)
    values (v_voucher_kode, true, current_date + interval '30 days', v_voucher);
    v_reward := jsonb_build_object(
      'id', coalesce(v_pending_id, 'r-' || public.wb2_kode_baru('', 8)),
      'jenis', 'voucher4', 'label', 'Tukar 4 stamp → voucher diskon 10%',
      'status', 'Voucher Aktif',
      'waktu', to_char(current_date,'YYYY-MM-DD'),
      'voucherKode', v_voucher_kode, 'hadiah', '');
  else
    v_reward := jsonb_build_object(
      'id', coalesce(v_pending_id, 'r-' || public.wb2_kode_baru('', 8)),
      'jenis', 'free8', 'label', 'Tukar 8 stamp → ' || p_pilihan,
      'status', 'Menunggu Dikirim Admin',
      'waktu', to_char(current_date,'YYYY-MM-DD'),
      'voucherKode', '', 'hadiah', p_pilihan);
  end if;
  v_history := jsonb_build_array(jsonb_build_object(
      'waktu', to_char(current_date,'YYYY-MM-DD'), 'delta', -v_butuh,
      'alasan', 'Tukar ' || v_butuh || ' stamp langsung'
        || case when p_jenis = 'free8'
             then ' → ' || p_pilihan || ' (pilihan buyer sendiri)'
             else ' → voucher diskon 10%' end
        || ' — sisa ' || v_stamps || ' stamp tetap aman',
      'order', ''))
    || coalesce(m.data->'history','[]'::jsonb);
  update public.wb2_members
     set stamps = v_stamps,
         data = m.data || jsonb_build_object(
           'stamps', v_stamps, 'berlakuSampai', '',
           'stampBerlakuSampai',
             case when v_stamps <= 0 then ''
                  else coalesce(m.data->>'stampBerlakuSampai','') end,
           'tukar8Deadline',
             case when v_stamps >= 8
                  then coalesce(nullif(m.data->>'tukar8Deadline',''),
                                to_char(current_date + interval '30 days','YYYY-MM-DD'))
                  else '' end,
           'hadiah', jsonb_build_array(v_reward) || v_hadiah,
           'history', v_history)
   where kode = m.kode
   returning * into m;
  return jsonb_build_object('ok', true, 'member', m.data,
    'voucherKode', v_voucher_kode, 'voucher', v_voucher,
    'hadiah', case when p_jenis = 'free8' then p_pilihan else '' end);
end $$;

-- hak eksekusi RPC yang berubah
do $$
declare f text;
begin
  foreach f in array array[
    'wb2_voucher_cek(text,bigint,text,text)','wb2_buat_order(jsonb)',
    'wb2_cek_akun(text)','wb2_member_buka(text,text)',
    'wb2_member_cek_kode(text)','wb2_member_tukar(text,text,text)']
  loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
  execute 'revoke all on function public.wb2_voucher_hitung(text,bigint,text,text) from public, anon, authenticated';
  execute 'revoke all on function public.wb2_stamp_bersih(text) from public, anon, authenticated';
end $$;

-- kartu member lama: berlaku selamanya (tanggal expired kartu dibuang)
update public.wb2_members
   set data = jsonb_set(data, '{berlakuSampai}', '""'::jsonb)
 where coalesce(data->>'berlakuSampai','') <> '';

-- QRIS Otomatis/gateway dibuang dari setting payment tersimpan
update public.wb2_settings
   set value = coalesce((
     select jsonb_agg(e) from jsonb_array_elements(value) e
      where e->>0 not ilike '%otomatis%' and e->>0 not ilike '%gateway%'
   ), '[]'::jsonb)
 where key = 'payments' and jsonb_typeof(value) = 'array';

-- wording checkout lama: baris Total: {total} dibuang (total sudah ada
-- sekali di dalam {pesanan}, tidak dobel lagi)
update public.wb2_settings
   set value = jsonb_set(value, '{setWordingCheckout}',
     to_jsonb(regexp_replace(value->>'setWordingCheckout',
       '(?m)^[^\n]*\{total\}[^\n]*\n?', '', 'g')))
 where key = 'wording' and value ? 'setWordingCheckout';

-- wa_norm lama format 08... disamakan jadi 628... (format server),
-- biar member dikenali otomatis dari nomor WA checkout, tidak dobel
update public.wb2_members   set wa_norm = '62' || substr(wa_norm,2) where wa_norm like '08%';
update public.wb2_orders    set wa_norm = '62' || substr(wa_norm,2) where wa_norm like '08%';
update public.wb2_klaim     set wa_norm = '62' || substr(wa_norm,2) where wa_norm like '08%';
update public.wb2_blacklist set wa_norm = '62' || substr(wa_norm,2) where wa_norm like '08%';
update public.wb2_akun      set wa_norm = '62' || substr(wa_norm,2) where wa_norm like '08%';


-- Testimoni buyer: kolom Link Web opsional khusus kategori Jasa Web
-- (tampil publik sebagai tombol Kunjungi Web setelah di-approve).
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
revoke all on function public.wb2_kirim_testi_buyer(jsonb) from public;
grant execute on function public.wb2_kirim_testi_buyer(jsonb) to anon, authenticated;
