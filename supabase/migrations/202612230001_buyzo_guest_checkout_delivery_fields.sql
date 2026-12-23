-- Additive Buyzo guest checkout support; preserves existing records.
alter table public.orders alter column user_id drop not null;
alter table public.orders add column if not exists shipping_city text;
alter table public.orders add column if not exists shipping_state text;
alter table public.orders add column if not exists shipping_postal_code text;
alter table public.orders add column if not exists shipping_landmark text;
create index if not exists orders_created_at_desc_idx on public.orders(created_at desc);
