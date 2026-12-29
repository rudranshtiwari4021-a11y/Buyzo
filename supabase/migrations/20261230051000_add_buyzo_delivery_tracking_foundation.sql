-- Add a minimal, backward-compatible tracking foundation.
-- This migration preserves existing orders and adds nullable tracking lifecycle fields.
alter table public.orders
  add column if not exists tracking_started_at timestamptz,
  add column if not exists tracking_ended_at timestamptz;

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

-- Client read/write policies intentionally remain absent: all tracking access must
-- pass through a server endpoint that authenticates the driver and verifies assignment.
