-- ============================================================================
-- PATCH KEAMANAN ROLE — wibuyyyy store (database yang sudah jalan)
-- Jalankan SEKALI di Supabase Dashboard > SQL Editor > Run.
-- Peran admin sekarang dicek SERVER (RLS), bukan cuma tampilan web:
-- Kasir-Viewer hanya boleh membaca data admin; insert/update/delete
-- wajib Owner/Admin. Buyer/anon tetap tidak punya akses tabel sama
-- sekali, hanya lewat RPC publik yang aman.
-- Aman: idempoten, tidak menghapus/menimpa data apa pun.
-- ============================================================================

create or replace function public.wb2_is_admin()
returns boolean language sql stable security definer
set search_path = public as $$
  select exists (
    select 1 from public.wb2_admins a
    where lower(a.email) = lower(coalesce(auth.jwt()->>'email',''))
  )
$$;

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
  end loop;
end $$;
