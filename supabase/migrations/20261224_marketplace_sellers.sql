-- Buyzo marketplace extension: additive migration; preserves existing rows.
create table if not exists public.shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id) on delete cascade,
  shop_name text not null check (length(trim(shop_name)) between 2 and 120),
  phone text not null check (length(trim(phone)) between 8 and 20),
  address text not null check (length(trim(address)) between 5 and 500),
  status text not null default 'pending' check (status in ('pending','approved','rejected','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists shops_status_created_idx on public.shops(status, created_at desc);
alter table public.shops enable row level security;

drop policy if exists "Shop owners can read own application" on public.shops;
create policy "Shop owners can read own application" on public.shops for select to authenticated
using (owner_id = (select auth.uid()) or (select public.is_admin()));
drop policy if exists "Authenticated users can apply as shopkeepers" on public.shops;
create policy "Authenticated users can apply as shopkeepers" on public.shops for insert to authenticated
with check (owner_id = (select auth.uid()) and status = 'pending');
drop policy if exists "Admins manage shop applications" on public.shops;
create policy "Admins manage shop applications" on public.shops for update to authenticated
using ((select public.is_admin())) with check ((select public.is_admin()));

alter table public.products add column if not exists seller_id uuid references auth.users(id) on delete set null;
alter table public.products add column if not exists moderation_status text not null default 'approved'
  check (moderation_status in ('pending','approved','rejected'));
create index if not exists products_seller_moderation_idx on public.products(seller_id, moderation_status);

drop policy if exists "Anyone can read active products" on public.products;
create policy "Anyone can read approved active products" on public.products for select to anon, authenticated
using ((is_active = true and moderation_status = 'approved') or (select public.is_admin()) or seller_id = (select auth.uid()));

drop policy if exists "Sellers can submit products for review" on public.products;
create policy "Sellers can submit products for review" on public.products for insert to authenticated
with check (
  seller_id = (select auth.uid()) and moderation_status = 'pending'
  and exists (select 1 from public.shops s where s.owner_id = (select auth.uid()) and s.status = 'approved')
);
drop policy if exists "Sellers can edit own products and resubmit for review" on public.products;
create policy "Sellers can edit own products and resubmit for review" on public.products for update to authenticated
using (seller_id = (select auth.uid()))
with check (
  seller_id = (select auth.uid()) and moderation_status = 'pending'
  and exists (select 1 from public.shops s where s.owner_id = (select auth.uid()) and s.status = 'approved')
);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('seller-products','seller-products',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;

drop policy if exists "Sellers upload their own product photos" on storage.objects;
create policy "Sellers upload their own product photos" on storage.objects for insert to authenticated
with check (bucket_id = 'seller-products' and (storage.foldername(name))[1] = (select auth.uid())::text
and exists (select 1 from public.shops s where s.owner_id = (select auth.uid()) and s.status = 'approved'));
drop policy if exists "Sellers update their own product photos" on storage.objects;
create policy "Sellers update their own product photos" on storage.objects for update to authenticated
using (bucket_id = 'seller-products' and (storage.foldername(name))[1] = (select auth.uid())::text)
with check (bucket_id = 'seller-products' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "Sellers delete their own product photos" on storage.objects;
create policy "Sellers delete their own product photos" on storage.objects for delete to authenticated
using (bucket_id = 'seller-products' and (storage.foldername(name))[1] = (select auth.uid())::text);
