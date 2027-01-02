-- AD BOOK BOLPUR - canonical database reference
-- Production project: ADBOOK-India (Supabase, ap-south-1).
-- This file documents the live schema and is a bootstrap reference for a fresh project.
-- The production database already has migrations; do not run this file over production.

create extension if not exists pgcrypto;

create table if not exists public.ad_book_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table if not exists public.ad_slot_settings (
  ad_type text not null check (ad_type in ('banner','hoarding','tricycle','video')),
  booking_date date not null,
  capacity integer not null default 0 check (capacity between 0 and 10000),
  updated_at timestamptz not null default now(),
  primary key (ad_type, booking_date)
);
create table if not exists public.ad_bookings (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null check (char_length(trim(customer_name)) between 1 and 80),
  customer_phone text not null check (char_length(trim(customer_phone)) between 7 and 15),
  ad_type text not null check (ad_type in ('banner','hoarding','tricycle','video')),
  start_date date not null,
  duration_days integer not null check (duration_days in (7,21,30)),
  end_date date generated always as ((start_date + duration_days) - 1) stored,
  details text not null default '' check (char_length(details) <= 1000),
  status text not null default 'pending' check (status in ('pending','confirmed','rejected','completed')),
  created_at timestamptz not null default now()
);

alter table public.ad_book_admins enable row level security;
alter table public.ad_slot_settings enable row level security;
alter table public.ad_bookings enable row level security;

revoke all on public.ad_book_admins from anon, authenticated;
revoke all on public.ad_slot_settings from anon, authenticated;
revoke all on public.ad_bookings from anon, authenticated;
grant select on public.ad_book_admins to authenticated;
grant select on public.ad_slot_settings to anon, authenticated;
grant insert, update, delete on public.ad_slot_settings to authenticated;
grant insert (customer_name, customer_phone, ad_type, start_date, duration_days, details) on public.ad_bookings to anon;
grant select (id, customer_name, customer_phone, ad_type, start_date, duration_days, end_date, details, status, created_at) on public.ad_bookings to authenticated;
grant update (status) on public.ad_bookings to authenticated;

drop policy if exists "Admins can read own admin membership" on public.ad_book_admins;
create policy "Admins can read own admin membership" on public.ad_book_admins
for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists "Public can read slot availability" on public.ad_slot_settings;
create policy "Public can read slot availability" on public.ad_slot_settings
for select to anon, authenticated using (true);
drop policy if exists "Admins can insert slot availability" on public.ad_slot_settings;
create policy "Admins can insert slot availability" on public.ad_slot_settings
for insert to authenticated with check (exists (select 1 from public.ad_book_admins a where a.user_id = (select auth.uid())));
drop policy if exists "Admins can update slot availability" on public.ad_slot_settings;
create policy "Admins can update slot availability" on public.ad_slot_settings
for update to authenticated
using (exists (select 1 from public.ad_book_admins a where a.user_id = (select auth.uid())))
with check (exists (select 1 from public.ad_book_admins a where a.user_id = (select auth.uid())));
drop policy if exists "Admins can delete slot availability" on public.ad_slot_settings;
create policy "Admins can delete slot availability" on public.ad_slot_settings
for delete to authenticated using (exists (select 1 from public.ad_book_admins a where a.user_id = (select auth.uid())));

drop policy if exists "Public can submit booking requests" on public.ad_bookings;
create policy "Public can submit booking requests" on public.ad_bookings
for insert to anon with check (status = 'pending');
drop policy if exists "Admins can read booking requests" on public.ad_bookings;
create policy "Admins can read booking requests" on public.ad_bookings
for select to authenticated using (exists (select 1 from public.ad_book_admins a where a.user_id = (select auth.uid())));
drop policy if exists "Admins can update booking status" on public.ad_bookings;
create policy "Admins can update booking status" on public.ad_bookings
for update to authenticated
using (exists (select 1 from public.ad_book_admins a where a.user_id = (select auth.uid())))
with check (exists (select 1 from public.ad_book_admins a where a.user_id = (select auth.uid())));

create or replace function public.guard_ad_slot_capacity()
returns trigger language plpgsql set search_path = '' as $$
declare v_confirmed integer;
begin
  if tg_op = 'DELETE' then
    select count(*) into v_confirmed from public.ad_bookings b
    where b.ad_type=old.ad_type and b.status='confirmed'
      and b.start_date<=old.booking_date and b.end_date>=old.booking_date;
    if v_confirmed>0 then raise exception 'Cannot delete slot settings while confirmed bookings exist'; end if;
    return old;
  end if;
  select count(*) into v_confirmed from public.ad_bookings b
  where b.ad_type=new.ad_type and b.status='confirmed'
    and b.start_date<=new.booking_date and b.end_date>=new.booking_date;
  if new.capacity<v_confirmed then raise exception 'Capacity cannot be lower than confirmed bookings (%)',v_confirmed; end if;
  return new;
end; $$;
drop trigger if exists guard_ad_slot_capacity_trigger on public.ad_slot_settings;
create trigger guard_ad_slot_capacity_trigger before insert or update or delete
on public.ad_slot_settings for each row execute function public.guard_ad_slot_capacity();

-- This public RPC returns aggregate daily capacity only, not customer records.
create or replace function public.get_ad_slot_availability(p_ad_type text,p_start_date date,p_duration_days integer)
returns table(booking_date date,capacity integer,booked integer,available integer)
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_ad_type not in ('banner','hoarding','tricycle','video') then raise exception 'Invalid advertisement type'; end if;
  if p_duration_days not in (7,21,30) then raise exception 'Invalid duration'; end if;
  if p_start_date is null then raise exception 'Start date is required'; end if;
  return query
  select d.day::date,s.capacity,coalesce(b.booked,0)::integer,
    case when s.capacity is null then null else greatest(s.capacity-coalesce(b.booked,0),0) end::integer
  from generate_series(p_start_date::timestamp,(p_start_date+(p_duration_days-1))::timestamp,interval '1 day') as d(day)
  left join public.ad_slot_settings s on s.ad_type=p_ad_type and s.booking_date=d.day::date
  left join lateral (
    select count(*)::integer as booked from public.ad_bookings x
    where x.ad_type=p_ad_type and x.status='confirmed'
      and x.start_date<=d.day::date and x.end_date>=d.day::date
  ) b on true order by d.day;
end; $$;
revoke all on function public.get_ad_slot_availability(text,date,integer) from public;
grant execute on function public.get_ad_slot_availability(text,date,integer) to anon,authenticated,service_role;

create or replace function public.admin_set_booking_status(p_booking_id uuid,p_status text)
returns void language plpgsql set search_path = '' as $$
declare v_booking public.ad_bookings%rowtype; v_day date; v_capacity integer; v_booked integer;
begin
  if p_status not in ('pending','confirmed','rejected','completed') then raise exception 'Invalid booking status'; end if;
  if not exists(select 1 from public.ad_book_admins a where a.user_id=(select auth.uid())) then raise exception 'Not authorized'; end if;
  select * into v_booking from public.ad_bookings where id=p_booking_id for update;
  if not found then raise exception 'Booking not found'; end if;
  if p_status='confirmed' and v_booking.status<>'confirmed' then
    perform 1 from public.ad_slot_settings s
    where s.ad_type=v_booking.ad_type and s.booking_date between v_booking.start_date and v_booking.end_date
    order by s.booking_date for update;
    v_day:=v_booking.start_date;
    while v_day<=v_booking.end_date loop
      select s.capacity into v_capacity from public.ad_slot_settings s
      where s.ad_type=v_booking.ad_type and s.booking_date=v_day;
      if not found then raise exception 'Slot capacity is not configured for %',v_day; end if;
      select count(*) into v_booked from public.ad_bookings b
      where b.id<>v_booking.id and b.ad_type=v_booking.ad_type and b.status='confirmed'
        and b.start_date<=v_day and b.end_date>=v_day;
      if v_booked>=v_capacity then raise exception 'No capacity remains for %',v_day; end if;
      v_day:=v_day+1;
    end loop;
  end if;
  update public.ad_bookings set status=p_status where id=p_booking_id;
end; $$;
revoke all on function public.admin_set_booking_status(uuid,text) from public,anon;
grant execute on function public.admin_set_booking_status(uuid,text) to authenticated,service_role;

-- Add only the owner's Auth UUID to the admin allow-list after creating that Auth user:
-- insert into public.ad_book_admins(user_id) values ('AUTH-USER-UUID');
