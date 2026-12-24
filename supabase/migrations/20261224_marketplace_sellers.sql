-- Buyzo seller listing moderation. Additive and preserves all existing rows.
-- Existing shop_id ownership and product-images storage are retained.
alter table public.products add column if not exists moderation_status text not null default 'approved'
  check (moderation_status in ('pending','approved','rejected'));
create index if not exists products_moderation_status_created_idx on public.products(moderation_status, created_at desc);

-- Replace the existing public product policies so pending/rejected listings cannot leak.
drop policy if exists "Public can read active products" on public.products;
drop policy if exists "Authenticated can read active products or admins all" on public.products;
create policy "Public can read approved active products" on public.products for select to anon
using (is_active = true and moderation_status = 'approved');
create policy "Authenticated can read approved products, own shop products, and admin review queue" on public.products for select to authenticated
using (
  (is_active = true and moderation_status = 'approved')
  or (select private.is_admin())
  or exists (select 1 from public.shops s where s.id = products.shop_id and s.owner_id = (select auth.uid()))
);

-- Existing shopkeeper write policies are permissive; replace them to force every seller edit back into review.
drop policy if exists "Approved shopkeepers can insert own products" on public.products;
drop policy if exists "Approved shopkeepers can update own products" on public.products;
create policy "Approved shopkeepers can submit products for review" on public.products for insert to authenticated
with check (
  shop_id is not null and moderation_status = 'pending'
  and exists (select 1 from public.shops s where s.id = products.shop_id and s.owner_id = (select auth.uid()) and s.status = 'approved')
);
create policy "Approved shopkeepers can edit own products and resubmit for review" on public.products for update to authenticated
using (
  shop_id is not null
  and exists (select 1 from public.shops s where s.id = products.shop_id and s.owner_id = (select auth.uid()) and s.status = 'approved')
)
with check (
  shop_id is not null and moderation_status = 'pending'
  and exists (select 1 from public.shops s where s.id = products.shop_id and s.owner_id = (select auth.uid()) and s.status = 'approved')
);

-- Reuse the existing product-images bucket and its approved-seller storage policies.
