-- Fix RLS recursion between orders and order_items while preserving seller order visibility.
create or replace function private.shopkeeper_owns_order(p_order_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.order_items oi
    join public.shops s on s.id = oi.shop_id
    where oi.order_id = p_order_id
      and s.owner_id = (select auth.uid())
      and s.status = 'approved'
  );
$$;

revoke all on function private.shopkeeper_owns_order(uuid) from public, anon;
grant execute on function private.shopkeeper_owns_order(uuid) to authenticated;

drop policy if exists "Shopkeepers can read orders containing their products" on public.orders;
create policy "Shopkeepers can read orders containing their products"
on public.orders for select to authenticated
using (private.shopkeeper_owns_order(id));
