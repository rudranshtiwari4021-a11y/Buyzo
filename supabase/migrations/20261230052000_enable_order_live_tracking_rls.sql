-- Buyzo website-based driver tracking: schema and access controls.
-- This is additive and keeps every existing order intact.
alter table public.orders
  add column if not exists tracking_started_at timestamptz,
  add column if not exists tracking_ended_at timestamptz,
  add column if not exists assigned_driver_id uuid references public.profiles(id) on delete set null;

create table if not exists public.delivery_tracking (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  driver_user_id uuid references auth.users(id) on delete set null,
  latitude double precision not null check (latitude >= -90 and latitude <= 90),
  longitude double precision not null check (longitude >= -180 and longitude <= 180),
  accuracy_m double precision check (accuracy_m is null or accuracy_m >= 0),
  heading_degrees double precision check (heading_degrees is null or (heading_degrees >= 0 and heading_degrees < 360)),
  speed_mps double precision check (speed_mps is null or speed_mps >= 0),
  recorded_at timestamptz not null default now()
);
create index if not exists delivery_tracking_order_recorded_idx
  on public.delivery_tracking(order_id, recorded_at desc);
alter table public.delivery_tracking enable row level security;

create table if not exists public.order_tracking_locations (
  order_id uuid primary key references public.orders(id) on delete cascade,
  driver_id uuid not null references public.profiles(id) on delete restrict,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m double precision check (accuracy_m is null or accuracy_m >= 0),
  updated_at timestamptz not null default now()
);
create index if not exists orders_assigned_driver_id_idx
  on public.orders(assigned_driver_id);
alter table public.order_tracking_locations enable row level security;

drop policy if exists "Customer reads own order tracking" on public.order_tracking_locations;
create policy "Customer reads own order tracking"
on public.order_tracking_locations for select to authenticated
using (exists (
  select 1 from public.orders o
  where o.id = order_tracking_locations.order_id and o.user_id = auth.uid()
));

drop policy if exists "Assigned driver reads own tracking" on public.order_tracking_locations;
create policy "Assigned driver reads own tracking"
on public.order_tracking_locations for select to authenticated
using (driver_id = auth.uid());

drop policy if exists "Assigned driver publishes location" on public.order_tracking_locations;
create policy "Assigned driver publishes location"
on public.order_tracking_locations for insert to authenticated
with check (
  driver_id = auth.uid()
  and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'driver')
  and exists (
    select 1 from public.orders o where o.id = order_id
      and o.assigned_driver_id = auth.uid()
      and o.status in ('confirmed','processing','shipped')
  )
);

drop policy if exists "Assigned driver updates location" on public.order_tracking_locations;
create policy "Assigned driver updates location"
on public.order_tracking_locations for update to authenticated
using (
  driver_id = auth.uid()
  and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'driver')
  and exists (
    select 1 from public.orders o where o.id = order_tracking_locations.order_id
      and o.assigned_driver_id = auth.uid()
      and o.status in ('confirmed','processing','shipped')
  )
)
with check (driver_id = auth.uid());

drop policy if exists "Admin reads order tracking" on public.order_tracking_locations;
create policy "Admin reads order tracking"
on public.order_tracking_locations for select to authenticated
using (exists (
  select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'
));

do $$
begin
  alter publication supabase_realtime add table public.order_tracking_locations;
exception when duplicate_object then null;
when undefined_object then null;
end $$;
