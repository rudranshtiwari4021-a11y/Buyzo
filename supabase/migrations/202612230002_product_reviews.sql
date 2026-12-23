-- Buyzo customer reviews: public submissions stay pending until an admin approves them.
create table if not exists public.product_reviews (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  customer_name text not null check (char_length(trim(customer_name)) between 2 and 80),
  rating smallint not null check (rating between 1 and 5),
  review_text text not null check (char_length(trim(review_text)) between 5 and 1000),
  is_approved boolean not null default false,
  created_at timestamptz not null default now()
);

alter table public.product_reviews enable row level security;
grant select, insert on public.product_reviews to anon, authenticated;
grant update, delete on public.product_reviews to authenticated;

drop policy if exists "Public can read approved product reviews" on public.product_reviews;
create policy "Public can read approved product reviews"
  on public.product_reviews for select to anon, authenticated
  using (is_approved = true);

drop policy if exists "Customers can submit pending product reviews" on public.product_reviews;
create policy "Customers can submit pending product reviews"
  on public.product_reviews for insert to anon, authenticated
  with check (is_approved = false);

drop policy if exists "Admins can moderate product reviews" on public.product_reviews;
create policy "Admins can moderate product reviews"
  on public.product_reviews for all to authenticated
  using (exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  ))
  with check (exists (
    select 1 from public.profiles p
    where p.id = (select auth.uid()) and p.role = 'admin'
  ));
