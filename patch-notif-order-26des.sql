-- ============================================================================
-- PATCH NOTIF ORDER HP (Firebase Cloud Messaging) — 26 Des 2026
-- wibuyyyy store · database yang SUDAH jalan: jalankan file ini SEKALI
-- di Supabase SQL Editor (proyek wibuyyyy store lama).
-- Aditif + idempoten: aman di-Run ulang, tidak menghapus data apa pun.
--
-- Isi:
--   1. Tabel wb2_notif_tokens — token FCM HP admin (1 baris per HP/browser).
--   2. Kolom wb2_orders.notif_sent_at — penanda push order sudah dikirim,
--      biar checkout yang sama tidak bisa memicu push berkali-kali.
--   3. RPC khusus admin: simpan / hapus / daftar token.
--      Buyer/anon TIDAK bisa membaca atau menulis token sama sekali.
--      Edge Function notify-order membaca token pakai service_role
--      (hanya di server Supabase, tidak pernah di web).
--
-- Syarat: supabase-setup.sql (wb2_) sudah pernah dijalankan, karena patch
-- ini memakai public.wb2_is_admin() / public.wb2_can_write().
-- Lanjut: assets/PANDUAN-NOTIF-ORDER.md (Edge Function + secret Firebase).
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
