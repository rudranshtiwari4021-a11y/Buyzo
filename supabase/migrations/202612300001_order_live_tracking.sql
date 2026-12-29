-- Buyzo website-based driver tracking (additive migration; preserves existing orders).
-- Run once in Supabase SQL Editor. No existing order rows are deleted or rewritten.
alter table public.profiles add column if not exists role text not null default 'customer';
alter table public.orders add column if not exists assigned_driver_id uuid references public.profiles(id) on delete set null;

create table if not exists public.order_tracking_locations (
  order_id uuid primary key references public.orders(id) on delete cascade,
  driver_id uuid not null references public.profiles(id) on delete restrict,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m double precision,
  updated_at timestamptz not null default now()
);
create index if not exists orders_assigned_driver_id_idx on public.orders(assigned_driver_id);
alter table public.order_tracking_locations enable row level security;

drop policy if exists "Customer reads own order tracking" on public.order_tracking_locations;
create policy "Customer reads own order tracking" on public.order_tracking_locations
for select to authenticated using (
  exists (select 1 from public.orders o where o.id = order_tracking_locations.order_id and o.user_id = auth.uid())
);

drop policy if exists "Assigned driver reads own tracking" on public.order_tracking_locations;
create policy "Assigned driver reads own tracking" on public.order_tracking_locations
for select to authenticated using (driver_id = auth.uid());

drop policy if exists "Assigned driver publishes location" on public.order_tracking_locations;
create policy "Assigned driver publishes location" on public.order_tracking_locations
for insert to authenticated with check (
  driver_id = auth.uid()
  and exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'driver'
  )
  and exists (
    select 1 from public.orders o where o.id = order_id and o.assigned_driver_id = auth.uid()
      and o.status in ('confirmed','processing','shipped')
  )
);

drop policy if exists "Assigned driver updates location" on public.order_tracking_locations;
create policy "Assigned driver updates location" on public.order_tracking_locations
for update to authenticated using (
  driver_id = auth.uid()
  and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'driver')
  and exists (select 1 from public.orders o where o.id = order_id and o.assigned_driver_id = auth.uid()
    and o.status in ('confirmed','processing','shipped'))
) with check (
  driver_id = auth.uid()
  and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'driver')
  and exists (select 1 from public.orders o where o.id = order_id and o.assigned_driver_id = auth.uid()
    and o.status in ('confirmed','processing','shipped'))
);

drop policy if exists "Admin reads order tracking" on public.order_tracking_locations;
create policy "Admin reads order tracking" on public.order_tracking_locations
for select to authenticated using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin')
);

-- Grant Data API access to signed-in users; row access remains restricted by RLS.
grant select, insert, update on public.order_tracking_locations to authenticated;

-- Enable Supabase Realtime for customer map refreshes (safe to run repeatedly).
do $$
begin
  alter publication supabase_realtime add table public.order_tracking_locations;
exception when duplicate_object then null;
when undefined_object then null;
end $$;
