-- AD BOOK BOLPUR: admin-managed slot settings only.
-- Customer booking requests are NOT stored in this database.
-- Run this file in the Supabase SQL Editor for your project.

create table if not exists public.ad_book_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.ad_slot_settings (
  ad_type text not null check (ad_type in ('banner', 'hoarding', 'tricycle', 'video')),
  booking_date date not null,
  capacity integer not null default 0 check (capacity >= 0 and capacity <= 10000),
  updated_at timestamptz not null default now(),
  primary key (ad_type, booking_date)
);

alter table public.ad_book_admins enable row level security;
alter table public.ad_slot_settings enable row level security;

-- Customers can read availability, but cannot change it.
drop policy if exists "Public can read slot availability" on public.ad_slot_settings;
create policy "Public can read slot availability"
  on public.ad_slot_settings for select
  to anon, authenticated
  using (true);

-- Only accounts explicitly inserted into ad_book_admins can manage capacity.
drop policy if exists "Admins can insert slot availability" on public.ad_slot_settings;
create policy "Admins can insert slot availability"
  on public.ad_slot_settings for insert
  to authenticated
  with check (
    exists (select 1 from public.ad_book_admins a where a.user_id = auth.uid())
  );

drop policy if exists "Admins can update slot availability" on public.ad_slot_settings;
create policy "Admins can update slot availability"
  on public.ad_slot_settings for update
  to authenticated
  using (
    exists (select 1 from public.ad_book_admins a where a.user_id = auth.uid())
  )
  with check (
    exists (select 1 from public.ad_book_admins a where a.user_id = auth.uid())
  );

drop policy if exists "Admins can delete slot availability" on public.ad_slot_settings;
create policy "Admins can delete slot availability"
  on public.ad_slot_settings for delete
  to authenticated
  using (
    exists (select 1 from public.ad_book_admins a where a.user_id = auth.uid())
  );

-- The admin allow-list is private. Users may only read their own membership row.
drop policy if exists "Admins can read own admin membership" on public.ad_book_admins;
create policy "Admins can read own admin membership"
  on public.ad_book_admins for select
  to authenticated
  using (user_id = auth.uid());

-- No public insert/update/delete policy exists for ad_book_admins.
-- Add the owner's auth user to the allow-list manually from the SQL Editor:
-- insert into public.ad_book_admins (user_id)
-- values ('PASTE_AUTH_USER_UUID_HERE');
