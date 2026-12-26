-- ============================================================================
-- wibuyyyy store — Supabase setup (SQL + zip versi asli)
-- Jalankan di proyek Supabase wibuyyyy store yang LAMA (limit Free 2 proyek
-- sudah tercapai: wibuyyyy store lama + katalog-animasi — TIDAK buat proyek
-- baru). SQL ini ADITIF: semua tabel/fungsi/policy baru berprefix wb2_,
-- tidak ada drop/timpa tabel lama, data toko lama aman dan web lama tetap
-- jalan sampai zip baru diupload. Aman dijalankan ulang: semua idempoten
-- (create if not exists / drop policy if exists hanya policy wb2_ sendiri /
-- on conflict do nothing).
--
-- SEBELUM RUN: ganti email admin di bagian "SEED ADMIN" di bawah dengan
-- email login admin Wibi (email yang sama dibuat di Authentication > Users).
-- JANGAN pernah taruh service_role key / secret key di web. Yang dipakai
-- frontend hanya Project URL + anon public key.
-- ============================================================================

create extension if not exists pgcrypto;

-- ----------------------------------------------------------------------------
-- Helper
-- ----------------------------------------------------------------------------
create or replace function public.wb2_norm_wa(p text)
returns text language sql immutable as $$
  select case
    when regexp_replace(coalesce(p,''), '\D', '', 'g') like '0%'
      then '62' || substr(regexp_replace(coalesce(p,''), '\D', '', 'g'), 2)
    else regexp_replace(coalesce(p,''), '\D', '', 'g')
  end
$$;

create or replace function public.wb2_hash_kode(p text)
returns text language sql immutable as $$
  select encode(digest(upper(trim(coalesce(p,''))), 'sha256'), 'hex')
$$;

create or replace function public.wb2_mask_email(p text)
returns text language sql immutable as $$
  select case when position('@' in coalesce(p,'')) > 1
    then left(split_part(p,'@',1),1) || '•••@' || split_part(p,'@',2)
    else '•••' end
$$;

create or replace function public.wb2_mask_wa(p text)
returns text language sql immutable as $$
  select case when length(public.wb2_norm_wa(p)) >= 8
    then left(public.wb2_norm_wa(p),4) || '••••' || right(public.wb2_norm_wa(p),3)
    else '••••' end
$$;

create or replace function public.wb2_kode_baru(p_prefix text, p_len int default 6)
returns text language plpgsql volatile as $$
declare v text; i int;
begin
  v := p_prefix;
  for i in 1..p_len loop
    v := v || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789',
                     1 + floor(random()*32)::int, 1);
  end loop;
  return v;
end $$;

create or replace function public.wb2_touch()
returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;

-- ----------------------------------------------------------------------------
-- Tabel
-- data jsonb = objek frontend apa adanya (semua field fitur demo ikut),
-- kolom kunci di luar jsonb buat filter/RLS/validasi server.
-- ----------------------------------------------------------------------------
create table if not exists public.wb2_admins (
  email text primary key,
  role  text not null default 'Owner' check (role in ('Owner','Admin','Kasir-Viewer')),
  created_at timestamptz not null default now()
);

create table if not exists public.wb2_products (
  id text primary key,
  nama text not null default '',
  kat text not null default '',
  hidden boolean not null default false,
  best boolean not null default false,
  sort int not null default 0,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.wb2_settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists public.wb2_orders (
  kode text primary key,
  status text not null default 'Belum Bayar',
  total bigint not null default 0,
  wa_norm text not null default '',
  member_kode text not null default '',
  voucher_kode text not null default '',
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists wb2_orders_wa_idx on public.wb2_orders(wa_norm);
create index if not exists wb2_orders_status_idx on public.wb2_orders(status);

create table if not exists public.wb2_members (
  kode text primary key,
  wa_norm text not null default '',
  nama text not null default '',
  stamps int not null default 0,
  level text not null default 'Biasa',
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists wb2_members_wa_uniq
  on public.wb2_members(wa_norm) where wa_norm <> '';

create table if not exists public.wb2_vouchers (
  kode text primary key,
  aktif boolean not null default true,
  expiry date,
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Rekap akun: kode akses disimpan admin-only + hash buat cek buyer.
-- JANGAN simpan password akun buyer di tabel ini.
create table if not exists public.wb2_akun (
  id text primary key,
  kode text not null default '',
  kode_hash text not null default '',
  wa_norm text not null default '',
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists wb2_akun_hash_uniq
  on public.wb2_akun(kode_hash) where kode_hash <> '';

create or replace function public.wb2_akun_hash_trigger()
returns trigger language plpgsql as $$
begin
  new.kode_hash := case when trim(coalesce(new.kode,'')) = ''
    then '' else public.wb2_hash_kode(new.kode) end;
  new.wa_norm := public.wb2_norm_wa(coalesce(new.data->>'wa',''));
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists wb2_akun_hash_trg on public.wb2_akun;
create trigger wb2_akun_hash_trg before insert or update on public.wb2_akun
  for each row execute function public.wb2_akun_hash_trigger();

create table if not exists public.wb2_klaim (
  kode text primary key,
  status text not null default 'Diterima',
  wa_norm text not null default '',
  order_kode text not null default '',
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.wb2_testi (
  id text primary key,
  status text not null default 'Menunggu',
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.wb2_blacklist (
  id text primary key,
  wa_norm text not null default '',
  status text not null default 'Peringatan',
  data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.wb2_audit (
  id text primary key,
  aksi text not null default '',
  detail text not null default '',
  peran text not null default '',
  waktu timestamptz not null default now(),
  data jsonb not null default '{}'::jsonb
);
create index if not exists wb2_audit_waktu_idx on public.wb2_audit(waktu desc);

-- Penanda upload katalog bawaan sekali (anti-dobel)
create table if not exists public.wb2_seed_marker (
  marker text primary key,
  created_at timestamptz not null default now()
);

-- trigger updated_at
do $$
declare t text;
begin
  foreach t in array array['wb2_products','wb2_settings','wb2_orders','wb2_members',
                           'wb2_vouchers','wb2_klaim','wb2_testi','wb2_blacklist']
  loop
    execute format('drop trigger if exists %I on public.%I', t||'_touch', t);
    execute format('create trigger %I before insert or update on public.%I
                    for each row execute function public.wb2_touch()',
                   t||'_touch', t);
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- RLS: hanya admin (email di wb2_admins) yang bisa akses tabel langsung.
-- Buyer/anon TIDAK punya akses tabel — hanya lewat RPC aman di bawah.
-- ----------------------------------------------------------------------------
create or replace function public.wb2_is_admin()
returns boolean language sql stable security definer
set search_path = public as $$
  select exists (
    select 1 from public.wb2_admins a
    where lower(a.email) = lower(coalesce(auth.jwt()->>'email',''))
  )
$$;

-- Peran admin dicek SERVER, bukan cuma tampilan web: Kasir-Viewer
-- hanya boleh membaca; tulis/hapus wajib Owner/Admin.
create or replace function public.wb2_can_write()
returns boolean language sql stable security definer
set search_path = public as $$
  select exists (
    select 1 from public.wb2_admins a
    where lower(a.email) = lower(coalesce(auth.jwt()->>'email',''))
      and coalesce(a.role,'Owner') <> 'Kasir-Viewer'
  )
$$;

do $$
declare t text;
begin
  foreach t in array array['wb2_admins','wb2_products','wb2_settings','wb2_orders',
    'wb2_members','wb2_vouchers','wb2_akun','wb2_klaim','wb2_testi','wb2_blacklist',
    'wb2_audit','wb2_seed_marker']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_all', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_select', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_write', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_insert', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_update', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_delete', t);
    execute format('create policy %I on public.%I for select to authenticated
                    using (public.wb2_is_admin())',
                   t||'_admin_select', t);
    execute format('create policy %I on public.%I for insert to authenticated
                    with check (public.wb2_can_write())',
                   t||'_admin_insert', t);
    execute format('create policy %I on public.%I for update to authenticated
                    using (public.wb2_can_write())
                    with check (public.wb2_can_write())',
                   t||'_admin_update', t);
    execute format('create policy %I on public.%I for delete to authenticated
                    using (public.wb2_can_write())',
                   t||'_admin_delete', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- ----------------------------------------------------------------------------
-- SEED ADMIN — GANTI EMAIL INI dengan email admin Wibi sebelum RUN.
-- Email yang sama dibuat di Authentication > Users > Add user.
-- Tambah admin lain: insert baris baru dengan role Admin / Kasir-Viewer.
-- ----------------------------------------------------------------------------
insert into public.wb2_admins(email, role)
values ('ganti-email-admin@contoh.com', 'Owner')
on conflict (email) do nothing;

-- Setting awal (frontend juga punya default; ini biar publik langsung benar)
insert into public.wb2_settings(key, value) values
  ('toggles', '[["Status toko buka",true],["Checkout WhatsApp",true],
                ["Loyalty stamp",true],["Voucher & kupon",true],
                ["Klaim garansi online",true],["Mode maintenance",false]]'::jsonb),
  ('payments', '[["QRIS",true,"dikirim di WA setelah stok dikonfirmasi"],
                 ["DANA",true,""],["GoPay",true,""]]'::jsonb),
  ('levelHarga', '{"Member":5,"Reseller":10}'::jsonb),
  ('fontPair', '"fredoka"'::jsonb),
  ('warnaTema', '"maroon"'::jsonb),
  ('warnaPerMenu', '{}'::jsonb),
  ('promoAktif', '[]'::jsonb),
  ('musikPlaylist', '[]'::jsonb)
on conflict (key) do nothing;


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

-- ----------------------------------------------------------------------------
-- RPC publik (buyer) — security definer, output disanitasi.
-- Modal/harga level mentah, WA/device buyer lain, nomor payment,
-- dan QRIS TIDAK pernah keluar dari RPC publik.
-- ----------------------------------------------------------------------------

-- Katalog publik: tanpa modal, tanpa harga khusus level mentah
create or replace function public.wb2_katalog_publik()
returns jsonb language sql stable security definer
set search_path = public as $$
  select coalesce(jsonb_agg(
    (p.data || jsonb_build_object(
      'vs', coalesce((
        select jsonb_agg(
          (vs - 'modal' - 'hm' - 'hr' - 'levelOverride')
          order by ord)
        from jsonb_array_elements(coalesce(p.data->'vs','[]'::jsonb))
             with ordinality as e(vs, ord)
      ), '[]'::jsonb)
    )) order by p.sort, p.nama
  ), '[]'::jsonb)
  from public.wb2_products p
  where p.hidden = false
$$;

-- Setting publik: wording/status/payment aktif, TANPA nomor DANA/GoPay/QRIS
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
                           '"fredoka"'::jsonb),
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

-- Testimoni approved saja. fotoBukti (screenshot mentah buyer) TIDAK
-- pernah keluar ke publik — yang tampil hanya foto hasil blur admin.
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

-- Voucher promo publik (bukan voucher khusus member), tanpa daftar pemakai
create or replace function public.wb2_voucher_publik()
returns jsonb language sql stable security definer
set search_path = public as $$
  select coalesce(jsonb_agg(
    (v.data - 'usedBy') || jsonb_build_object(
      'usedBy', '[]'::jsonb,
      'reservasi', (
        select count(*) from public.wb2_orders o
        where o.voucher_kode = v.kode
          and o.data->>'voucherState' = 'reserved'
          and o.status = 'Belum Bayar'
      )
    ) order by v.kode
  ), '[]'::jsonb)
  from public.wb2_vouchers v
  where v.aktif = true
    and (v.expiry is null or v.expiry >= current_date)
    and coalesce(v.data->>'memberKode','') = ''
$$;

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

-- Cek status order / klaim pakai kode (tanpa WA/device buyer)
create or replace function public.wb2_cek_status(p_kode text)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare v_kode text := upper(trim(coalesce(p_kode,'')));
        o public.wb2_orders%rowtype; k public.wb2_klaim%rowtype;
begin
  select * into o from public.wb2_orders where kode = v_kode;
  if found then
    return jsonb_build_object('jenis','order','kode',o.kode,
      'status',o.status,'tahap',coalesce(o.data->>'tahap',''),
      'total',o.total,'waktu',o.data->>'waktu',
      'payment',coalesce(o.data->>'payment',''),
      'items', coalesce((
        select jsonb_agg(jsonb_build_object(
          'nama', x->>'nama','varian',x->>'varian',
          'qty',(x->>'qty')::int,'harga',(x->>'harga')::bigint))
        from jsonb_array_elements(coalesce(o.data->'items','[]'::jsonb)) x
      ),'[]'::jsonb),
      'riwayatStatus', coalesce(o.data->'riwayatStatus','[]'::jsonb));
  end if;
  select * into k from public.wb2_klaim where kode = v_kode;
  if found then
    return jsonb_build_object('jenis','klaim','kode',k.kode,
      'status',k.status,'produk',coalesce(k.data->>'produk',''),
      'order',k.order_kode,'catatan',coalesce(k.data->>'catatan',''),
      'dibuat',coalesce(k.data->>'dibuat',''),
      'riwayatReplace', coalesce(k.data->'riwayatReplace','[]'::jsonb));
  end if;
  return jsonb_build_object('jenis','tidak-ada');
end $$;

-- Klaim garansi buyer: wajib order ada + WA cocok + order sudah dibayar
create or replace function public.wb2_buat_klaim(p jsonb)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  v_order text := upper(trim(coalesce(p->>'order','')));
  v_wa_norm text := public.wb2_norm_wa(p->>'wa');
  o public.wb2_orders%rowtype; v_kode text; v_klaim jsonb;
begin
  if length(trim(coalesce(p->>'nama',''))) < 2 then
    raise exception 'Nama panggilannya diisi dulu ya.';
  end if;
  if length(trim(coalesce(p->>'kendala',''))) < 5 then
    raise exception 'Ceritakan kendalanya sedikit ya, biar admin langsung paham.';
  end if;
  select * into o from public.wb2_orders where kode = v_order;
  if not found then
    raise exception 'Kode order % tidak ditemukan. Cek lagi kodenya, atau chat admin di WA.', v_order;
  end if;
  if o.status not in ('Dibayar','Selesai') then
    raise exception 'Order % masih % — garansi jalan setelah pembayaran dikonfirmasi & akun dikirim.', v_order, o.status;
  end if;
  if o.wa_norm <> v_wa_norm then
    raise exception 'Data klaim tidak cocok dengan order % (WA beda). Pakai WA yang dipakai saat checkout ya.', v_order;
  end if;
  if exists (select 1 from public.wb2_klaim k
              where k.order_kode = v_order
                and k.status in ('Diterima','Diproses')) then
    raise exception 'Klaim buat order % sudah jalan. Cek statusnya pakai kode klaim itu — tidak perlu klaim dobel.', v_order;
  end if;
  if (select count(*) from public.wb2_klaim k
       where k.wa_norm = v_wa_norm and k.created_at > now() - interval '1 hour') >= 3 then
    raise exception 'Sudah 3 klaim dalam 1 jam terakhir. Tunggu dulu atau chat admin di WA.';
  end if;
  loop
    v_kode := public.wb2_kode_baru('KLM-', 6);
    exit when not exists (select 1 from public.wb2_klaim where kode = v_kode);
  end loop;
  v_klaim := jsonb_build_object(
    'kode', v_kode, 'nama', trim(p->>'nama'), 'wa', trim(p->>'wa'),
    'order', v_order,
    'produk', coalesce(nullif(trim(coalesce(p->>'produk','')),''),
      (select string_agg(x->>'nama' || ' ' || (x->>'varian'), ', ')
         from jsonb_array_elements(coalesce(o.data->'items','[]'::jsonb)) x)),
    'kendala', trim(p->>'kendala'), 'status', 'Diterima',
    'dibuat', to_char(now() at time zone 'utc','YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'targetSelesai', to_char((now() + interval '3 days') at time zone 'utc',
                             'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'riwayatReplace', '[]'::jsonb,
    'catatan', 'Klaim diterima. Garansi dibantu sampai beres — bisa cepat bisa lambat, paling lama 1–3 hari, bentuknya penggantian akun. Admin akan update berkala di WhatsApp.'
  );
  insert into public.wb2_klaim(kode, status, wa_norm, order_kode, data)
  values (v_kode, 'Diterima', v_wa_norm, v_order, v_klaim);
  insert into public.wb2_audit(id, aksi, detail, peran, data)
  values ('rpc-' || v_kode, 'Klaim masuk',
          'Klaim ' || v_kode || ' dari order ' || v_order, 'Buyer', '{}'::jsonb)
  on conflict (id) do nothing;
  return jsonb_build_object('ok', true, 'kode', v_kode, 'klaim', v_klaim);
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

-- Daftar / buka kartu member pakai nama + WA (identitas = nomor WA buyer,
-- sama seperti alur demo; stamp hanya bisa ditambah admin)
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

-- Cek kartu member pakai no. member / hasil scan QR (kode member = kunci kartu)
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

-- Kirim testimoni BUYER: masuk moderasi (Menunggu), tampil setelah admin
-- approve. Rate limit server: nama+isi sama tidak dobel, maks 3 kiriman
-- pending per nama per hari, antrian moderasi global dibatasi.
-- Bukti opsional: Order ID (diverifikasi ke wb2_orders, tampil publik +
-- bisa dicek di Cek Status Order) dan screenshot chat order (mentah
-- khusus admin, wajib di-blur nama/WA + watermark sebelum approve).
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

-- Upload katalog bawaan SEKALI (admin saja, anti-dobel pakai marker)
create or replace function public.wb2_upload_katalog_bawaan(p_products jsonb)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare v_jumlah int := 0; pr jsonb; v_sort int := 0;
begin
  if not public.wb2_is_admin() then
    raise exception 'Hanya admin yang bisa upload katalog bawaan.';
  end if;
  if exists (select 1 from public.wb2_seed_marker
              where marker = 'katalog-bawaan-v1') then
    return jsonb_build_object('ok', true, 'sudahAda', true,
      'msg', 'Katalog bawaan sudah pernah diupload — tidak diupload ulang biar tidak dobel.');
  end if;
  if jsonb_typeof(p_products) <> 'array' or jsonb_array_length(p_products) = 0 then
    raise exception 'Data katalog bawaan kosong.';
  end if;
  for pr in select * from jsonb_array_elements(p_products) loop
    v_sort := v_sort + 1;
    insert into public.wb2_products(id, nama, kat, hidden, best, sort, data)
    values (pr->>'id', coalesce(pr->>'nama',''), coalesce(pr->>'kat',''),
            coalesce((pr->>'hidden')::boolean,false),
            coalesce((pr->>'best')::boolean,false), v_sort, pr)
    on conflict (id) do nothing;
    if found then v_jumlah := v_jumlah + 1; end if;
  end loop;
  insert into public.wb2_seed_marker(marker) values ('katalog-bawaan-v1')
  on conflict (marker) do nothing;
  return jsonb_build_object('ok', true, 'sudahAda', false, 'jumlah', v_jumlah,
    'msg', 'Katalog bawaan terupload ' || v_jumlah || ' produk. Jangan klik lagi.');
end $$;

-- Hak eksekusi RPC
do $$
declare f text;
begin
  foreach f in array array[
    'wb2_katalog_publik()','wb2_setting_publik()','wb2_testi_publik()',
    'wb2_voucher_publik()','wb2_voucher_cek(text,bigint,text,text)',
    'wb2_buat_order(jsonb)','wb2_cek_status(text)','wb2_buat_klaim(jsonb)',
    'wb2_cek_akun(text)','wb2_member_buka(text,text)','wb2_member_cek_kode(text)',
    'wb2_member_tukar(text,text,text)','wb2_is_admin()','wb2_kirim_testi_buyer(jsonb)']
  loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
  -- RPC khusus admin: hanya authenticated (dan di dalam fungsi tetap
  -- dicek wb2_is_admin), anon/customer tidak bisa memanggil sama sekali
  foreach f in array array['wb2_kirim_testi(jsonb)',
                           'wb2_upload_katalog_bawaan(jsonb)']
  loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  -- helper internal tidak dibuka ke publik
  execute 'revoke all on function public.wb2_voucher_hitung(text,bigint,text,text) from public, anon, authenticated';
  execute 'revoke all on function public.wb2_stamp_bersih(text) from public, anon, authenticated';
end $$;

-- Selesai. Lanjut panduan: assets/PANDUAN-SETUP.md
-- Urutan: buat user admin Auth -> isi URL+anon di index.html (WB_CONFIG)
-- -> upload zip ke repo wibuyyyy-store -> login admin -> Upload Katalog Bawaan SEKALI.

-- ============================================================================
-- NOTIF ORDER HP (FCM) — sama persis dengan patch-notif-order-26des.sql.
-- Database yang sudah jalan cukup jalankan patch-nya sekali; bagian ini
-- biar install baru langsung lengkap. Lanjut PANDUAN-NOTIF-ORDER.md.
-- ============================================================================
-- 1) Tabel token -------------------------------------------------------------
create table if not exists public.wb2_notif_tokens (
  token        text primary key,
  email        text not null default '',
  label        text not null default '',
  user_agent   text not null default '',
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  last_seen_at timestamptz not null default now()
);
create index if not exists wb2_notif_tokens_email_idx
  on public.wb2_notif_tokens(email);

-- 2) Penanda push order sudah terkirim (anti push dobel / replay) -----------
alter table public.wb2_orders
  add column if not exists notif_sent_at timestamptz;

-- 3) RLS: hanya admin. Anon/buyer tidak punya akses tabel ini sama sekali. --
alter table public.wb2_notif_tokens enable row level security;
drop policy if exists wb2_notif_tokens_admin_select on public.wb2_notif_tokens;
drop policy if exists wb2_notif_tokens_admin_insert on public.wb2_notif_tokens;
drop policy if exists wb2_notif_tokens_admin_update on public.wb2_notif_tokens;
drop policy if exists wb2_notif_tokens_admin_delete on public.wb2_notif_tokens;
create policy wb2_notif_tokens_admin_select on public.wb2_notif_tokens
  for select to authenticated using (public.wb2_is_admin());
create policy wb2_notif_tokens_admin_insert on public.wb2_notif_tokens
  for insert to authenticated with check (public.wb2_can_write());
create policy wb2_notif_tokens_admin_update on public.wb2_notif_tokens
  for update to authenticated
  using (public.wb2_can_write()) with check (public.wb2_can_write());
create policy wb2_notif_tokens_admin_delete on public.wb2_notif_tokens
  for delete to authenticated using (public.wb2_can_write());
revoke all on public.wb2_notif_tokens from anon;
grant select, insert, update, delete on public.wb2_notif_tokens to authenticated;
-- Edge Function membaca/menghapus token + membaca/menandai order pakai
-- service_role (server saja). Tanpa grant ini tes push gagal
-- "permission denied for table wb2_notif_tokens" walau RLS sudah benar.
grant all on public.wb2_notif_tokens to service_role;
grant all on public.wb2_orders to service_role;


-- 4) RPC simpan token (dipanggil web setelah admin izinkan notif) -----------
-- Upsert per token: HP yang sama login/refresh berkali-kali tetap 1 baris,
-- token yang berotasi (diganti Firebase) masuk sebagai baris baru dan yang
-- lama dibersihkan Edge Function saat FCM bilang UNREGISTERED.
create or replace function public.wb2_simpan_token_notif(
  p_token text, p_label text default '', p_ua text default '')
returns jsonb language plpgsql security definer
set search_path = public as $$
declare
  v_email text := lower(coalesce(auth.jwt()->>'email',''));
  v_token text := trim(coalesce(p_token,''));
  v_jumlah int;
begin
  if not public.wb2_is_admin() then
    raise exception 'Hanya admin yang bisa menyimpan token notif.';
  end if;
  if length(v_token) < 20 or length(v_token) > 4096 then
    raise exception 'Token notif tidak valid (panjang %).', length(v_token);
  end if;
  insert into public.wb2_notif_tokens(token, email, label, user_agent,
                                      updated_at, last_seen_at)
  values (v_token, v_email,
          left(trim(coalesce(p_label,'')), 80),
          left(trim(coalesce(p_ua,'')), 300),
          now(), now())
  on conflict (token) do update set
    email = excluded.email,
    label = case when excluded.label <> '' then excluded.label
                 else public.wb2_notif_tokens.label end,
    user_agent = excluded.user_agent,
    updated_at = now(),
    last_seen_at = now();
  select count(*) into v_jumlah from public.wb2_notif_tokens;
  return jsonb_build_object('ok', true, 'jumlahPerangkat', v_jumlah,
    'msg', 'Token notif HP ini tersimpan. Perangkat terdaftar: ' || v_jumlah || '.');
end $$;

-- 5) RPC hapus token (tombol Matikan Notif di HP ini) ------------------------
create or replace function public.wb2_hapus_token_notif(p_token text)
returns jsonb language plpgsql security definer
set search_path = public as $$
declare v_jumlah int;
begin
  if not public.wb2_is_admin() then
    raise exception 'Hanya admin yang bisa menghapus token notif.';
  end if;
  delete from public.wb2_notif_tokens
   where token = trim(coalesce(p_token,''));
  select count(*) into v_jumlah from public.wb2_notif_tokens;
  return jsonb_build_object('ok', true, 'jumlahPerangkat', v_jumlah,
    'msg', 'Notif HP ini dimatikan. Perangkat terdaftar: ' || v_jumlah || '.');
end $$;

-- 6) RPC daftar perangkat (tanpa membuka token utuh ke tampilan web) --------
create or replace function public.wb2_daftar_token_notif()
returns jsonb language plpgsql stable security definer
set search_path = public as $$
begin
  if not public.wb2_is_admin() then
    raise exception 'Hanya admin yang bisa melihat daftar perangkat notif.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'label', case when label <> '' then label else 'HP admin' end,
             'email', email,
             'tokenEkor', right(token, 6),
             'terakhirAktif', last_seen_at)
           order by last_seen_at desc)
      from public.wb2_notif_tokens), '[]'::jsonb);
end $$;

-- Hak eksekusi: authenticated saja (di dalam fungsi tetap dicek admin).
do $$
declare f text;
begin
  foreach f in array array[
    'wb2_simpan_token_notif(text,text,text)',
    'wb2_hapus_token_notif(text)',
    'wb2_daftar_token_notif()']
  loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- Selesai. Lanjut assets/PANDUAN-NOTIF-ORDER.md:
-- Edge Function notify-order (Verify JWT DIMATIKAN) + secret
-- FIREBASE_SERVICE_ACCOUNT, lalu Admin > Promo > Izinkan Notif di HP Ini.


-- ============================================================================
-- CHAT WEB BUYER <-> ADMIN (sama persis patch-chat-web-26des.sql)
-- Database yang sudah jalan cukup jalankan patch-nya sekali; bagian ini
-- buat instalasi baru biar SQL lengkap langsung termasuk chat.
-- ============================================================================
-- ============================================================================
-- PATCH CHAT WEB BUYER <-> ADMIN — 26 Des 2026
-- wibuyyyy store · database yang SUDAH jalan: jalankan file ini SEKALI
-- di Supabase SQL Editor (proyek wibuyyyy store lama).
-- Aditif + idempoten: aman di-Run ulang, tidak menghapus data apa pun.
--
-- Cara kerjanya (buyer tidak perlu tahu ribetnya):
--   1. Buyer tap Chat Admin, isi nama + nomor WA sekali. Server membuat
--      RUANG CHAT khusus buyer itu + KUNCI RAHASIA (token acak 64 hex)
--      yang disimpan otomatis di HP buyer. Di database hanya HASH
--      kuncinya yang disimpan — kunci aslinya tidak pernah ada di server.
--   2. Setiap baca/kirim pesan, HP buyer mengirim kuncinya diam-diam dan
--      server mencocokkan hash-nya. Buyer lain tidak bisa membaca ruang
--      ini walau tahu alamat webnya — tidak ada akses tabel buat anon,
--      semua lewat RPC yang mengecek kunci.
--   3. History tersimpan di Supabase, BUKAN di web: web ditutup / di-update
--      / sebulan kemudian dibuka lagi, isi chat tetap ada. Ganti HP atau
--      data browser dibersihkan: buyer masuk lagi pakai KODE CHAT
--      (CHT-XXXX-XXXX, tampil di kepala chat) + nomor WA yang sama;
--      server mengganti kuncinya dengan yang baru (kunci lama mati).
--   4. Admin membalas dari Admin > Chat (daftar buyer + belum dibaca).
--      Tiap pesan buyer memicu push HP admin sekali bunyi lewat Firebase
--      yang sudah ada (Edge Function notify-order mode "chat" — deploy
--      ulang file edge-function-notify-order.ts terbaru, secret sama).
--   5. Checkout dua jalur: WhatsApp seperti biasa, atau Chat Web — order
--      tetap dibuat server + masuk Rekapan, lalu ringkasan ordernya masuk
--      ruang chat buyer sebagai kartu order (divalidasi server dari tabel
--      order, buyer tidak bisa mengarang order palsu di chat).
--   6. Anti-spam di server: batas pesan per menit per ruang, batas ruang
--      baru per nomor WA per hari, batas percobaan kode chat, panjang teks
--      + ukuran gambar dibatasi, nomor blacklist ditolak.
--   7. Gambar bukti buyer hanya bisa dilihat admin + buyer pemilik ruang
--      itu sendiri. Tidak ada jalur publik buat membacanya.
--   8. Admin bisa arsip / blokir / hapus ruang chat. Buyer menghapus chat
--      hanya menghapus kunci di HP dia — history di admin tetap ada buat
--      bukti order, dan buyer bisa masuk lagi pakai kode chat.
--   9. Ringan buat ribuan buyer: index per ruang + waktu, daftar admin
--      berpaginasi, polling hanya pesan baru (id terakhir), tidak ada
--      koneksi realtime yang menggantung per buyer.
--
-- Syarat: supabase-setup.sql (wb2_) sudah pernah dijalankan, karena patch
-- ini memakai public.wb2_is_admin() / wb2_can_write() / wb2_norm_wa() /
-- wb2_kode_baru() / tabel wb2_orders + wb2_blacklist + wb2_members.
-- Lanjut: assets/PANDUAN-CHAT-WEB.md (upload zip + deploy ulang Edge
-- Function notify-order, Verify JWT tetap mati, secret Firebase sama).
-- ============================================================================

create extension if not exists pgcrypto;

-- 1) Tabel ruang chat (1 baris = 1 buyer) ------------------------------------
create table if not exists public.wb2_chat_rooms (
  id            uuid primary key default gen_random_uuid(),
  kode          text not null unique,            -- CHT-XXXX-XXXX (kode masuk lagi)
  nama          text not null default '',
  wa            text not null default '',
  wa_norm       text not null default '',
  member_kode   text not null default '',
  token_hash    text not null default '',        -- sha256 kunci rahasia buyer
  status        text not null default 'aktif'
                check (status in ('aktif','arsip','blokir')),
  unread_admin  int  not null default 0,         -- pesan buyer belum dibaca admin
  unread_buyer  int  not null default 0,         -- pesan admin belum dibaca buyer
  last_preview  text not null default '',
  last_sender   text not null default '',
  last_msg_at   timestamptz not null default now(),
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists wb2_chat_rooms_wa_idx
  on public.wb2_chat_rooms(wa_norm);
create index if not exists wb2_chat_rooms_terakhir_idx
  on public.wb2_chat_rooms(status, last_msg_at desc);
create index if not exists wb2_chat_rooms_unread_idx
  on public.wb2_chat_rooms(unread_admin) where unread_admin > 0;

-- 2) Tabel pesan ---------------------------------------------------------------
create table if not exists public.wb2_chat_messages (
  id              bigint generated always as identity primary key,
  room_id         uuid not null references public.wb2_chat_rooms(id)
                    on delete cascade,
  sender          text not null check (sender in ('buyer','admin','sistem')),
  teks            text not null default '',
  gambar          text not null default '',      -- data URL terkompresi (bukti)
  order_kode      text not null default '',
  data            jsonb not null default '{}'::jsonb,  -- kartu order server
  client_id       text not null default '',      -- idempotensi kirim ulang
  dibaca_admin_at timestamptz,
  dibaca_buyer_at timestamptz,
  notif_sent_at   timestamptz,                   -- push pesan ini sudah dikirim
  created_at      timestamptz not null default now()
);
create index if not exists wb2_chat_messages_room_idx
  on public.wb2_chat_messages(room_id, id);
create index if not exists wb2_chat_messages_spam_idx
  on public.wb2_chat_messages(room_id, sender, created_at desc);
create unique index if not exists wb2_chat_messages_client_uniq
  on public.wb2_chat_messages(room_id, client_id) where client_id <> '';
create unique index if not exists wb2_chat_messages_order_uniq
  on public.wb2_chat_messages(room_id, order_kode)
  where order_kode <> '' and sender = 'buyer';

-- 3) Tabel batas anti-spam (jendela geser sederhana per kunci) -----------------
create table if not exists public.wb2_chat_batas (
  kunci          text primary key,
  jumlah         int not null default 0,
  jendela_mulai  timestamptz not null default now()
);

-- 4) RLS: hanya admin. Anon/buyer tidak punya akses tabel sama sekali. --------
do $$
declare t text;
begin
  foreach t in array array['wb2_chat_rooms','wb2_chat_messages','wb2_chat_batas']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_select', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_insert', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_update', t);
    execute format('drop policy if exists %I on public.%I', t||'_admin_delete', t);
    execute format('create policy %I on public.%I for select to authenticated
                    using (public.wb2_is_admin())', t||'_admin_select', t);
    execute format('create policy %I on public.%I for insert to authenticated
                    with check (public.wb2_can_write())', t||'_admin_insert', t);
    execute format('create policy %I on public.%I for update to authenticated
                    using (public.wb2_can_write())
                    with check (public.wb2_can_write())', t||'_admin_update', t);
    execute format('create policy %I on public.%I for delete to authenticated
                    using (public.wb2_can_write())', t||'_admin_delete', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    -- Edge Function notify-order membaca pesan + menandai push terkirim
    -- pakai service_role (server saja, tidak pernah di web).
    execute format('grant all on public.%I to service_role', t);
  end loop;
end $$;

-- 5) Helper internal (tidak bisa dipanggil dari web sama sekali) --------------
create or replace function public.wb2_chat_hash(p_token text)
returns text language sql immutable as $$
  select encode(digest(coalesce(p_token,''), 'sha256'), 'hex')
$$;

create or replace function public.wb2_chat_batas_cek(
  p_kunci text, p_maks int, p_detik int)
returns void language plpgsql volatile security definer
set search_path = public as $$
declare b public.wb2_chat_batas%rowtype;
begin
  insert into public.wb2_chat_batas(kunci, jumlah, jendela_mulai)
  values (p_kunci, 1, now())
  on conflict (kunci) do update set
    jumlah = case when public.wb2_chat_batas.jendela_mulai
                       < now() - make_interval(secs => p_detik)
                  then 1 else public.wb2_chat_batas.jumlah + 1 end,
    jendela_mulai = case when public.wb2_chat_batas.jendela_mulai
                              < now() - make_interval(secs => p_detik)
                         then now()
                         else public.wb2_chat_batas.jendela_mulai end
  returning * into b;
  if b.jumlah > p_maks then
    raise exception 'Terlalu sering — tunggu sebentar lalu coba lagi ya.';
  end if;
end $$;

-- Cocokkan kunci rahasia buyer. Salah kunci / ruang tidak ada = pesan
-- yang sama, biar tidak bisa dipakai menebak ruang orang lain.
create or replace function public.wb2_chat_cek(p_room uuid, p_token text)
returns public.wb2_chat_rooms language plpgsql stable security definer
set search_path = public as $$
declare r public.wb2_chat_rooms%rowtype;
begin
  if p_room is null or length(trim(coalesce(p_token,''))) < 32 then
    raise exception 'Chat tidak ditemukan. Buka chat lagi dari tombol Chat Admin ya.';
  end if;
  select * into r from public.wb2_chat_rooms where id = p_room;
  if not found or r.token_hash = ''
     or r.token_hash <> public.wb2_chat_hash(trim(p_token)) then
    raise exception 'Chat tidak ditemukan. Buka chat lagi dari tombol Chat Admin ya.';
  end if;
  return r;
end $$;

create or replace function public.wb2_chat_pesan_json(
  m public.wb2_chat_messages)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'id', m.id,
    'pengirim', m.sender,
    'teks', m.teks,
    'gambar', m.gambar,
    'orderKode', m.order_kode,
    'data', m.data,
    'waktu', to_char(m.created_at at time zone 'utc',
                     'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'dibacaAdmin', m.dibaca_admin_at is not null,
    'dibacaBuyer', m.dibaca_buyer_at is not null)
$$;

-- Validasi isi pesan (dipakai buyer + admin): teks maks 1000, gambar
-- data URL jpeg/png/webp maks ~315 KB hasil kompresi web.
create or replace function public.wb2_chat_validasi_isi(
  p_teks text, p_gambar text)
returns void language plpgsql immutable as $$
begin
  if length(trim(coalesce(p_teks,''))) > 1000 then
    raise exception 'Pesan kepanjangan — maks 1000 karakter per pesan ya.';
  end if;
  if coalesce(p_gambar,'') <> '' then
    if p_gambar !~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' then
      raise exception 'Gambarnya tidak kebaca — kirim ulang gambar JPG/PNG ya.';
    end if;
    if length(p_gambar) > 430000 then
      raise exception 'Gambar kegedean — crop bagian pentingnya saja ya.';
    end if;
  end if;
  if length(trim(coalesce(p_teks,''))) = 0 and coalesce(p_gambar,'') = '' then
    raise exception 'Pesan kosong — tulis dulu isinya ya.';
  end if;
end $$;

-- 6) RPC BUYER: mulai chat (ruang + kunci rahasia dibuat server) --------------
create or replace function public.wb2_chat_mulai(p_nama text, p_wa text)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  v_nama text := left(trim(coalesce(p_nama,'')), 48);
  v_wa text := trim(coalesce(p_wa,''));
  v_wa_norm text := public.wb2_norm_wa(p_wa);
  v_kode text; v_token text; v_member text := '';
  r public.wb2_chat_rooms%rowtype;
begin
  if length(v_nama) < 2 then
    raise exception 'Nama panggilannya diisi dulu ya.';
  end if;
  if v_wa_norm !~ '^628[0-9]{8,12}$' then
    raise exception 'Nomor WhatsApp belum pas — admin butuh nomor aktif buat balas + kirim payment.';
  end if;
  if exists (select 1 from public.wb2_blacklist b
              where b.wa_norm = v_wa_norm and b.status = 'Blacklist') then
    raise exception 'Chat ditahan. Hubungi admin di WhatsApp dulu ya.';
  end if;
  -- anti-spam ruang baru: maks 3 ruang per nomor WA per hari.
  -- Buyer lama yang ganti HP masuk lagi pakai kode chat, bukan ruang baru.
  perform public.wb2_chat_batas_cek('mulai:' || v_wa_norm, 3, 86400);
  select kode into v_member from public.wb2_members where wa_norm = v_wa_norm;
  loop
    v_kode := 'CHT-' || public.wb2_kode_baru('', 4)
              || '-' || public.wb2_kode_baru('', 4);
    exit when not exists (select 1 from public.wb2_chat_rooms
                           where kode = v_kode);
  end loop;
  v_token := encode(gen_random_bytes(32), 'hex');
  insert into public.wb2_chat_rooms
    (kode, nama, wa, wa_norm, member_kode, token_hash,
     last_preview, last_sender)
  values (v_kode, v_nama, v_wa, v_wa_norm, coalesce(v_member,''),
          public.wb2_chat_hash(v_token),
          'Halo ' || v_nama || ' — chat kamu nyambung ke admin WIbuyyyy.',
          'sistem')
  returning * into r;
  insert into public.wb2_chat_messages(room_id, sender, teks, dibaca_buyer_at)
  values (r.id, 'sistem',
    'Halo ' || v_nama || ' ♡ Chat ini nyambung langsung ke admin WIbuyyyy. '
    || 'Tulis kebutuhanmu di sini — tanya stok, checkout, kirim bukti bayar, '
    || 'atau klaim garansi, semua bisa. Admin balas di ruang ini juga. '
    || 'Kode chat kamu ' || v_kode || ' — simpan ya, buat masuk lagi kalau '
    || 'ganti HP. Jangan kirim password / PIN / OTP ke siapa pun.',
    now());
  return jsonb_build_object('ok', true, 'roomId', r.id, 'kode', r.kode,
    'token', v_token, 'nama', r.nama, 'wa', r.wa);
end $$;

-- 7) RPC BUYER: masuk lagi pakai kode chat + WA (ganti HP / data bersih) ------
-- Kunci lama langsung mati (diganti baru), history tetap utuh.
create or replace function public.wb2_chat_masuk_kode(p_kode text, p_wa text)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  v_kode text := upper(trim(coalesce(p_kode,'')));
  v_wa_norm text := public.wb2_norm_wa(p_wa);
  v_token text;
  r public.wb2_chat_rooms%rowtype;
begin
  perform public.wb2_chat_batas_cek('kode-wa:' || v_wa_norm, 10, 3600);
  perform public.wb2_chat_batas_cek('kode:' || v_kode, 10, 3600);
  select * into r from public.wb2_chat_rooms
   where kode = v_kode and wa_norm = v_wa_norm;
  if not found then
    raise exception 'Kode chat / nomor WA tidak cocok. Cek lagi kode CHT-XXXX-XXXX + nomor WA yang dulu dipakai ya.';
  end if;
  v_token := encode(gen_random_bytes(32), 'hex');
  update public.wb2_chat_rooms
     set token_hash = public.wb2_chat_hash(v_token), updated_at = now()
   where id = r.id;
  return jsonb_build_object('ok', true, 'roomId', r.id, 'kode', r.kode,
    'token', v_token, 'nama', r.nama, 'wa', r.wa);
end $$;

-- 8) RPC BUYER: kirim pesan -----------------------------------------------------
create or replace function public.wb2_chat_kirim(
  p_room uuid, p_token text, p_teks text,
  p_gambar text default '', p_client_id text default '')
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  r public.wb2_chat_rooms%rowtype;
  m public.wb2_chat_messages%rowtype;
  v_teks text := trim(coalesce(p_teks,''));
  v_gambar text := coalesce(p_gambar,'');
  v_client text := left(trim(coalesce(p_client_id,'')), 64);
  v_preview text;
begin
  r := public.wb2_chat_cek(p_room, p_token);
  if r.status = 'blokir' then
    raise exception 'Chat ini lagi ditahan admin. Hubungi admin di WhatsApp ya.';
  end if;
  -- kirim ulang (jaringan putus di tengah) tidak jadi pesan dobel
  if v_client <> '' then
    select * into m from public.wb2_chat_messages
     where room_id = r.id and client_id = v_client;
    if found then
      return jsonb_build_object('ok', true, 'duplikat', true,
        'pesan', public.wb2_chat_pesan_json(m));
    end if;
  end if;
  perform public.wb2_chat_validasi_isi(v_teks, v_gambar);
  -- anti-spam: maks 6 pesan / 10 detik dan 15 pesan / menit per ruang
  if (select count(*) from public.wb2_chat_messages
       where room_id = r.id and sender = 'buyer'
         and created_at > now() - interval '10 seconds') >= 6
     or (select count(*) from public.wb2_chat_messages
          where room_id = r.id and sender = 'buyer'
            and created_at > now() - interval '1 minute') >= 15 then
    raise exception 'Kirimnya pelan-pelan ya kak — tunggu sebentar, pesanmu tetap bisa dikirim lagi.';
  end if;
  insert into public.wb2_chat_messages
    (room_id, sender, teks, gambar, client_id)
  values (r.id, 'buyer', v_teks, v_gambar, v_client)
  returning * into m;
  v_preview := case when v_teks <> '' then left(v_teks, 120)
                    else '📷 Gambar' end;
  update public.wb2_chat_rooms set
    status = case when status = 'arsip' then 'aktif' else status end,
    unread_admin = unread_admin + 1,
    last_preview = v_preview, last_sender = 'buyer',
    last_msg_at = now(), updated_at = now()
  where id = r.id;
  return jsonb_build_object('ok', true, 'duplikat', false,
    'pesan', public.wb2_chat_pesan_json(m));
end $$;

-- 9) RPC BUYER: checkout via chat — kartu order masuk ruang chat ---------------
-- Order-nya sendiri sudah dibuat wb2_buat_order (masuk Rekapan). Di sini
-- server memvalidasi order itu beneran ada + nomor WA-nya sama dengan
-- pemilik ruang, lalu membangun kartu order dari data order di database.
create or replace function public.wb2_chat_kirim_order(
  p_room uuid, p_token text, p_order_kode text)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  r public.wb2_chat_rooms%rowtype;
  o public.wb2_orders%rowtype;
  m public.wb2_chat_messages%rowtype;
  v_kode text := upper(trim(coalesce(p_order_kode,'')));
  v_items jsonb; v_teks text; v_baris text;
begin
  r := public.wb2_chat_cek(p_room, p_token);
  if r.status = 'blokir' then
    raise exception 'Chat ini lagi ditahan admin. Checkout lewat WhatsApp dulu ya.';
  end if;
  select * into m from public.wb2_chat_messages
   where room_id = r.id and order_kode = v_kode and sender = 'buyer';
  if found then
    return jsonb_build_object('ok', true, 'duplikat', true,
      'pesan', public.wb2_chat_pesan_json(m));
  end if;
  select * into o from public.wb2_orders where kode = v_kode;
  if not found then
    raise exception 'Order % tidak ditemukan di rekapan.', v_kode;
  end if;
  if o.wa_norm <> r.wa_norm then
    raise exception 'Order ini nomor WA-nya beda dengan chat ini — checkout pakai nomor WA yang sama ya.';
  end if;
  v_items := coalesce((
    select jsonb_agg(jsonb_build_object(
             'nama', x->>'nama', 'varian', x->>'varian',
             'qty', (x->>'qty')::int, 'harga', (x->>'harga')::bigint))
      from jsonb_array_elements(coalesce(o.data->'items','[]'::jsonb)) x),
    '[]'::jsonb);
  select string_agg('• ' || (x->>'nama') || ' ' || (x->>'varian')
                    || ' x' || (x->>'qty')
                    || ' — Rp' || replace(to_char((x->>'harga')::bigint
                                            * (x->>'qty')::int,
                                            'FM999G999G999'), ',', '.'),
                    E'\n')
    into v_baris
    from jsonb_array_elements(v_items) x;
  v_teks := 'Halo kak, aku checkout via chat web ya 🙏' || E'\n'
    || 'Order ' || o.kode || ' (' || coalesce(o.data->>'nama', r.nama) || ')'
    || E'\n' || coalesce(v_baris, '')
    || E'\nTotal: Rp' || replace(to_char(o.total, 'FM999G999G999'), ',', '.')
    || ' — Belum Bayar'
    || case when coalesce(o.data->>'catatan','') <> ''
            then E'\nCatatan: ' || (o.data->>'catatan') else '' end
    || E'\nDitunggu konfirmasi stok + payment-nya di chat ini ya kak. '
    || 'Aku belum bayar sebelum stok dikonfirmasi.';
  insert into public.wb2_chat_messages
    (room_id, sender, teks, order_kode, data)
  values (r.id, 'buyer', v_teks, o.kode,
          jsonb_build_object('orderKode', o.kode, 'total', o.total,
                             'status', o.status, 'items', v_items))
  returning * into m;
  update public.wb2_chat_rooms set
    status = case when status = 'arsip' then 'aktif' else status end,
    unread_admin = unread_admin + 1,
    last_preview = '🧾 Order ' || o.kode || ' · Rp'
                   || replace(to_char(o.total, 'FM999G999G999'), ',', '.'),
    last_sender = 'buyer', last_msg_at = now(), updated_at = now()
  where id = r.id;
  return jsonb_build_object('ok', true, 'duplikat', false,
    'pesan', public.wb2_chat_pesan_json(m));
end $$;

-- 10) RPC BUYER: ambil pesan (awal = 40 terakhir, polling = sesudah id) --------
create or replace function public.wb2_chat_ambil(
  p_room uuid, p_token text,
  p_setelah_id bigint default 0, p_limit int default 40)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  r public.wb2_chat_rooms%rowtype;
  v_limit int := least(greatest(coalesce(p_limit, 40), 1), 80);
  v_pesan jsonb; v_ada_lagi boolean := false;
begin
  r := public.wb2_chat_cek(p_room, p_token);
  if coalesce(p_setelah_id, 0) > 0 then
    select coalesce(jsonb_agg(public.wb2_chat_pesan_json(m) order by m.id),
                    '[]'::jsonb)
      into v_pesan
      from (select * from public.wb2_chat_messages
             where room_id = r.id and id > p_setelah_id
             order by id limit 100) m;
  else
    select coalesce(jsonb_agg(public.wb2_chat_pesan_json(m) order by m.id),
                    '[]'::jsonb)
      into v_pesan
      from (select * from public.wb2_chat_messages
             where room_id = r.id
             order by id desc limit v_limit) m;
    v_ada_lagi := exists (
      select 1 from public.wb2_chat_messages
       where room_id = r.id
         and id < coalesce((v_pesan->0->>'id')::bigint, 0));
  end if;
  -- buyer lagi membuka ruangnya: pesan admin/sistem dianggap dibaca
  update public.wb2_chat_messages set dibaca_buyer_at = now()
   where room_id = r.id and sender <> 'buyer' and dibaca_buyer_at is null;
  update public.wb2_chat_rooms set unread_buyer = 0, updated_at = now()
   where id = r.id and unread_buyer <> 0;
  return jsonb_build_object('ok', true,
    'room', jsonb_build_object('kode', r.kode, 'nama', r.nama,
                               'status', r.status),
    'pesan', v_pesan, 'adaLagi', v_ada_lagi);
end $$;

-- 11) RPC BUYER: status ringan buat badge tombol Chat (tanpa tandai baca) -----
create or replace function public.wb2_chat_status(p_room uuid, p_token text)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare r public.wb2_chat_rooms%rowtype;
begin
  r := public.wb2_chat_cek(p_room, p_token);
  return jsonb_build_object('ok', true, 'unreadBuyer', r.unread_buyer,
    'status', r.status, 'kode', r.kode);
end $$;

-- 12) RPC ADMIN: daftar ruang chat ----------------------------------------------
create or replace function public.wb2_chat_admin_daftar(
  p_filter text default 'aktif', p_cari text default '',
  p_limit int default 50, p_offset int default 0)
returns jsonb language plpgsql stable security definer
set search_path = public as $$
declare
  v_filter text := lower(trim(coalesce(p_filter,'aktif')));
  v_cari text := trim(coalesce(p_cari,''));
  v_limit int := least(greatest(coalesce(p_limit, 50), 1), 100);
  v_offset int := greatest(coalesce(p_offset, 0), 0);
begin
  if not public.wb2_is_admin() then
    raise exception 'Hanya admin yang bisa membuka daftar chat.';
  end if;
  return jsonb_build_object('ok', true,
    'totalUnread', (select coalesce(sum(unread_admin), 0)
                      from public.wb2_chat_rooms where status <> 'arsip'),
    'daftar', coalesce((
      select jsonb_agg(x order by x->>'terakhir' desc)
        from (
          select jsonb_build_object(
                   'roomId', r.id, 'kode', r.kode, 'nama', r.nama,
                   'wa', r.wa, 'memberKode', r.member_kode,
                   'status', r.status, 'unread', r.unread_admin,
                   'preview', r.last_preview,
                   'pengirimTerakhir', r.last_sender,
                   'terakhir', to_char(r.last_msg_at at time zone 'utc',
                                       'YYYY-MM-DD"T"HH24:MI:SS"Z"')) as x
            from public.wb2_chat_rooms r
           where (v_filter = 'semua'
                  or (v_filter = 'arsip' and r.status = 'arsip')
                  or (v_filter = 'aktif' and r.status <> 'arsip'))
             and (v_cari = ''
                  or r.nama ilike '%' || v_cari || '%'
                  or r.wa_norm ilike '%' || public.wb2_norm_wa(v_cari) || '%'
                  or r.kode ilike '%' || v_cari || '%')
           order by r.last_msg_at desc
           limit v_limit offset v_offset) s), '[]'::jsonb));
end $$;

-- 13) RPC ADMIN: ambil pesan satu ruang (sekalian tandai dibaca) ----------------
create or replace function public.wb2_chat_admin_ambil(
  p_room uuid, p_setelah_id bigint default 0, p_limit int default 40)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  r public.wb2_chat_rooms%rowtype;
  v_limit int := least(greatest(coalesce(p_limit, 40), 1), 80);
  v_pesan jsonb; v_ada_lagi boolean := false;
begin
  if not public.wb2_is_admin() then
    raise exception 'Hanya admin yang bisa membuka chat buyer.';
  end if;
  select * into r from public.wb2_chat_rooms where id = p_room;
  if not found then
    raise exception 'Ruang chat tidak ditemukan (mungkin sudah dihapus).';
  end if;
  if coalesce(p_setelah_id, 0) > 0 then
    select coalesce(jsonb_agg(public.wb2_chat_pesan_json(m) order by m.id),
                    '[]'::jsonb)
      into v_pesan
      from (select * from public.wb2_chat_messages
             where room_id = r.id and id > p_setelah_id
             order by id limit 100) m;
  else
    select coalesce(jsonb_agg(public.wb2_chat_pesan_json(m) order by m.id),
                    '[]'::jsonb)
      into v_pesan
      from (select * from public.wb2_chat_messages
             where room_id = r.id
             order by id desc limit v_limit) m;
    v_ada_lagi := exists (
      select 1 from public.wb2_chat_messages
       where room_id = r.id
         and id < coalesce((v_pesan->0->>'id')::bigint, 0));
  end if;
  update public.wb2_chat_messages set dibaca_admin_at = now()
   where room_id = r.id and sender = 'buyer' and dibaca_admin_at is null;
  update public.wb2_chat_rooms set unread_admin = 0, updated_at = now()
   where id = r.id and unread_admin <> 0;
  return jsonb_build_object('ok', true,
    'room', jsonb_build_object('roomId', r.id, 'kode', r.kode,
      'nama', r.nama, 'wa', r.wa, 'memberKode', r.member_kode,
      'status', r.status),
    'pesan', v_pesan, 'adaLagi', v_ada_lagi);
end $$;

-- 14) RPC ADMIN: balas chat -------------------------------------------------------
create or replace function public.wb2_chat_admin_kirim(
  p_room uuid, p_teks text,
  p_gambar text default '', p_client_id text default '')
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare
  r public.wb2_chat_rooms%rowtype;
  m public.wb2_chat_messages%rowtype;
  v_teks text := trim(coalesce(p_teks,''));
  v_gambar text := coalesce(p_gambar,'');
  v_client text := left(trim(coalesce(p_client_id,'')), 64);
begin
  if not public.wb2_can_write() then
    raise exception 'Peran ini tidak bisa membalas chat (Kasir-Viewer hanya lihat).';
  end if;
  select * into r from public.wb2_chat_rooms where id = p_room;
  if not found then
    raise exception 'Ruang chat tidak ditemukan (mungkin sudah dihapus).';
  end if;
  if v_client <> '' then
    select * into m from public.wb2_chat_messages
     where room_id = r.id and client_id = v_client;
    if found then
      return jsonb_build_object('ok', true, 'duplikat', true,
        'pesan', public.wb2_chat_pesan_json(m));
    end if;
  end if;
  perform public.wb2_chat_validasi_isi(v_teks, v_gambar);
  insert into public.wb2_chat_messages
    (room_id, sender, teks, gambar, client_id, dibaca_admin_at)
  values (r.id, 'admin', v_teks, v_gambar, v_client, now())
  returning * into m;
  update public.wb2_chat_rooms set
    status = case when status = 'arsip' then 'aktif' else status end,
    unread_buyer = unread_buyer + 1,
    last_preview = case when v_teks <> '' then left(v_teks, 120)
                        else '📷 Gambar' end,
    last_sender = 'admin', last_msg_at = now(), updated_at = now()
  where id = r.id;
  return jsonb_build_object('ok', true, 'duplikat', false,
    'pesan', public.wb2_chat_pesan_json(m));
end $$;

-- 15) RPC ADMIN: arsip / blokir / hapus / total belum dibaca --------------------
create or replace function public.wb2_chat_admin_arsip(
  p_room uuid, p_arsip boolean)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
begin
  if not public.wb2_can_write() then
    raise exception 'Peran ini tidak bisa mengarsipkan chat.';
  end if;
  update public.wb2_chat_rooms
     set status = case when coalesce(p_arsip, true) then 'arsip'
                       else 'aktif' end,
         updated_at = now()
   where id = p_room and status <> 'blokir';
  if not found then
    raise exception 'Ruang chat tidak ditemukan / lagi diblokir.';
  end if;
  return jsonb_build_object('ok', true,
    'msg', case when coalesce(p_arsip, true)
                then 'Chat diarsipkan — hilang dari daftar aktif, history tetap ada. Pesan baru buyer memunculkannya lagi.'
                else 'Chat dikembalikan ke daftar aktif.' end);
end $$;

create or replace function public.wb2_chat_admin_blokir(
  p_room uuid, p_blokir boolean)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
begin
  if not public.wb2_can_write() then
    raise exception 'Peran ini tidak bisa memblokir chat.';
  end if;
  update public.wb2_chat_rooms
     set status = case when coalesce(p_blokir, true) then 'blokir'
                       else 'aktif' end,
         updated_at = now()
   where id = p_room;
  if not found then
    raise exception 'Ruang chat tidak ditemukan.';
  end if;
  return jsonb_build_object('ok', true,
    'msg', case when coalesce(p_blokir, true)
                then 'Buyer diblokir — dia tidak bisa kirim pesan lagi di ruang ini.'
                else 'Blokir dibuka — buyer bisa chat lagi.' end);
end $$;

-- Hapus ruang = history ikut terhapus permanen dari server (cascade).
-- Di web tombolnya konfirmasi 2x. Buyer yang kuncinya masih tersimpan
-- akan dapat pesan chat tidak ditemukan dan bisa mulai ruang baru.
create or replace function public.wb2_chat_admin_hapus(p_room uuid)
returns jsonb language plpgsql volatile security definer
set search_path = public as $$
declare v_nama text;
begin
  if not public.wb2_can_write() then
    raise exception 'Peran ini tidak bisa menghapus chat.';
  end if;
  delete from public.wb2_chat_rooms where id = p_room
  returning nama into v_nama;
  if not found then
    raise exception 'Ruang chat tidak ditemukan (sudah terhapus?).';
  end if;
  return jsonb_build_object('ok', true,
    'msg', 'Chat ' || coalesce(v_nama, 'buyer') || ' dihapus permanen dari server.');
end $$;

create or replace function public.wb2_chat_admin_unread()
returns jsonb language plpgsql stable security definer
set search_path = public as $$
begin
  if not public.wb2_is_admin() then
    raise exception 'Hanya admin yang bisa melihat jumlah chat belum dibaca.';
  end if;
  return jsonb_build_object('ok', true,
    'total', (select coalesce(sum(unread_admin), 0)
                from public.wb2_chat_rooms where status <> 'arsip'));
end $$;

-- 16) Hak eksekusi ----------------------------------------------------------------
do $$
declare f text;
begin
  -- buyer: anon + authenticated (kunci rahasia dicek di dalam fungsi)
  foreach f in array array[
    'wb2_chat_mulai(text,text)',
    'wb2_chat_masuk_kode(text,text)',
    'wb2_chat_kirim(uuid,text,text,text,text)',
    'wb2_chat_kirim_order(uuid,text,text)',
    'wb2_chat_ambil(uuid,text,bigint,int)',
    'wb2_chat_status(uuid,text)']
  loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
  -- admin: authenticated saja (di dalam fungsi tetap dicek admin/peran)
  foreach f in array array[
    'wb2_chat_admin_daftar(text,text,int,int)',
    'wb2_chat_admin_ambil(uuid,bigint,int)',
    'wb2_chat_admin_kirim(uuid,text,text,text)',
    'wb2_chat_admin_arsip(uuid,boolean)',
    'wb2_chat_admin_blokir(uuid,boolean)',
    'wb2_chat_admin_hapus(uuid)',
    'wb2_chat_admin_unread()']
  loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  -- helper internal: tidak ada yang boleh panggil dari web
  foreach f in array array[
    'wb2_chat_hash(text)',
    'wb2_chat_batas_cek(text,int,int)',
    'wb2_chat_cek(uuid,text)',
    'wb2_chat_pesan_json(public.wb2_chat_messages)',
    'wb2_chat_validasi_isi(text,text)']
  loop
    execute format(
      'revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
end $$;

-- Selesai. Lanjut assets/PANDUAN-CHAT-WEB.md:
-- upload zip terbaru ke GitHub, deploy ulang Edge Function notify-order
-- (paste file terbaru, Verify JWT tetap DIMATIKAN, secret Firebase sama),
-- lalu tes chat dari 2 HP/browser berbeda + balas dari Admin > Chat.
