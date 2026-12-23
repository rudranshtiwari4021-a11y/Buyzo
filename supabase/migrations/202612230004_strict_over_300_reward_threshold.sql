-- Require the order total to be strictly greater than ₹300 for a reward spin.
create or replace function public.spin_buyzo_reward(p_order_id uuid)
returns table(prize_name text, prize_price_paise integer)
language plpgsql
security definer
set search_path to 'public', 'pg_temp'
as $function$
declare
  v_user uuid := auth.uid();
  v_product public.products%rowtype;
begin
  if v_user is null then
    raise exception 'Please sign in to verify your purchase.';
  end if;
  if not exists (
    select 1 from public.orders o
    where o.id = p_order_id
      and o.user_id = v_user
      and o.total_paise > 30000
      and o.status not in ('cancelled', 'pending_payment')
  ) then
    raise exception 'This order is not eligible. An order worth more than ₹300 is required.';
  end if;
  if exists (select 1 from public.reward_spins rs where rs.order_id = p_order_id) then
    raise exception 'This order has already used its spinner chance.';
  end if;
  select p.* into v_product
  from public.products p
  where p.is_active = true
    and p.stock_quantity > 0
    and p.price_paise < 3000
    and (
      lower(coalesce(p.category, '')) ~ '(snack|biscuit|chocolate|candy|food|grocery|noodle|bakery)'
      or lower(p.name) ~ '(kurkure|lays|lay''s|bingo|parle|britannia|good day|tiger|marie|dairy milk|munch|kitkat|maggi|rusk|bread|toffee|candy|cookie|biscuit|chips)'
    )
  order by random()
  limit 1;
  if v_product.id is null then
    raise exception 'No eligible in-stock edible prize under ₹30 is available right now.';
  end if;
  insert into public.reward_spins(order_id, user_id, product_id, prize_name, prize_price_paise)
  values (p_order_id, v_user, v_product.id, v_product.name, v_product.price_paise);
  return query select v_product.name, v_product.price_paise;
end;
$function$;
