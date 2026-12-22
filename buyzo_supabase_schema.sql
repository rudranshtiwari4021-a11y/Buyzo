-- Buyzo ecommerce starter database for Supabase (PostgreSQL)
-- Run this in Supabase Dashboard > SQL Editor > New query.
-- Safe starter: demo product catalog + customer profiles + cart.
-- Payment/order creation should be implemented server-side before going live.

create extension if not exists pgcrypto;

-- Customer profile linked to Supabase Auth.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Product catalog. Public visitors can read active products.
create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  description text,
  category text,
  image_url text,
  price_paise integer not null check (price_paise >= 0),
  stock_quantity integer not null default 0 check (stock_quantity >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Each signed-in customer can manage only their own cart.
create table if not exists public.cart_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  quantity integer not null default 1 check (quantity between 1 and 99),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, product_id)
);

-- Orders are intentionally read-only to app clients in this starter.
-- Create orders and verify payment from a trusted backend / Edge Function.
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  status text not null default 'pending'
    check (status in ('pending', 'confirmed', 'processing', 'shipped', 'delivered', 'cancelled')),
  payment_method text
    check (payment_method is null or payment_method in ('upi', 'card', 'cod')),
  payment_status text not null default 'unpaid'
    check (payment_status in ('unpaid', 'pending', 'paid', 'failed', 'refunded')),
  total_paise integer not null check (total_paise >= 0),
  shipping_name text,
  shipping_phone text,
  shipping_address text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  unit_price_paise integer not null check (unit_price_paise >= 0),
  quantity integer not null check (quantity between 1 and 99),
  created_at timestamptz not null default now()
);

create index if not exists cart_items_user_id_idx on public.cart_items(user_id);
create index if not exists orders_user_id_created_at_idx on public.orders(user_id, created_at desc);
create index if not exists order_items_order_id_idx on public.order_items(order_id);
create index if not exists products_category_idx on public.products(category);

-- Enable Row Level Security.
alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.cart_items enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;

-- Profiles: customers can view/update only their own profile.
drop policy if exists "Customers can read own profile" on public.profiles;
create policy "Customers can read own profile"
  on public.profiles for select to authenticated
  using (auth.uid() = id);

drop policy if exists "Customers can insert own profile" on public.profiles;
create policy "Customers can insert own profile"
  on public.profiles for insert to authenticated
  with check (auth.uid() = id);

drop policy if exists "Customers can update own profile" on public.profiles;
create policy "Customers can update own profile"
  on public.profiles for update to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- Product catalog: anyone can read active products. Only trusted admins/backends
-- should be allowed to add/change products; no client write policy is created.
drop policy if exists "Anyone can read active products" on public.products;
create policy "Anyone can read active products"
  on public.products for select to anon, authenticated
  using (is_active = true);

-- Cart: signed-in customers can access only their own items.
drop policy if exists "Customers can read own cart" on public.cart_items;
create policy "Customers can read own cart"
  on public.cart_items for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Customers can add to own cart" on public.cart_items;
create policy "Customers can add to own cart"
  on public.cart_items for insert to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "Customers can update own cart" on public.cart_items;
create policy "Customers can update own cart"
  on public.cart_items for update to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop policy if exists "Customers can remove own cart items" on public.cart_items;
create policy "Customers can remove own cart items"
  on public.cart_items for delete to authenticated
  using (auth.uid() = user_id);

-- Orders: customers can read only their own orders. No client insert/update policy.
drop policy if exists "Customers can read own orders" on public.orders;
create policy "Customers can read own orders"
  on public.orders for select to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Customers can read items in own orders" on public.order_items;
create policy "Customers can read items in own orders"
  on public.order_items for select to authenticated
  using (
    exists (
      select 1 from public.orders
      where public.orders.id = order_items.order_id
        and public.orders.user_id = auth.uid()
    )
  );

-- Optional sample products. Prices are stored in paise (₹199.00 = 19900).
insert into public.products (name, description, category, price_paise, stock_quantity)
values
  ('Everyday Backpack', 'Demo product for the Buyzo catalog.', 'Bags', 79900, 25),
  ('Wireless Earbuds', 'Demo product for the Buyzo catalog.', 'Electronics', 129900, 15),
  ('Cotton T-Shirt', 'Demo product for the Buyzo catalog.', 'Clothing', 39900, 40)
on conflict do nothing;
