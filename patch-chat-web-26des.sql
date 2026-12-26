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
