-- Campus Flora Explorer v1.8.0 — DATABASE HARD FIX (fix list 9).
-- Idempotent. Run in Supabase SQL Editor BEFORE publishing v1.8.0.
--
-- ROOT CAUSE found 2026-12-23: the live profiles table was created
-- from an older schema (id,email,college,department,batch,role,
-- is_approved,phone,avatar_url,full_name,...). The app writes
-- username/student_level/gender/avatar/registration_no/session/
-- residence/blood_group/address/date_of_birth/bio/favourite_plant
-- which did not exist, so EVERY profile save was rejected
-- (PGRST204) -> "Could not save", names stayed NULL, profile gate
-- blocked everyone, and plant submission could not be tested.
-- This migration makes the live database match the app, backfills
-- names, auto-creates profiles, and puts the admin above rules.
-- Contains NO email/uid/secret.

-- 1) Missing profile columns -------------------------------------
alter table public.profiles add column if not exists username text not null default '';
alter table public.profiles add column if not exists student_level text not null default '';
alter table public.profiles add column if not exists gender text not null default '';
alter table public.profiles add column if not exists avatar text not null default '🌱';
alter table public.profiles add column if not exists registration_no text not null default '';
alter table public.profiles add column if not exists session text not null default '';
alter table public.profiles add column if not exists residence text not null default '';
alter table public.profiles add column if not exists blood_group text not null default '';
alter table public.profiles add column if not exists address text not null default '';
alter table public.profiles add column if not exists date_of_birth text not null default '';
alter table public.profiles add column if not exists bio text not null default '';
alter table public.profiles add column if not exists favourite_plant text not null default '';
alter table public.profiles add column if not exists created_at timestamptz not null default now();
alter table public.profiles add column if not exists updated_at timestamptz not null default now();
alter table public.profiles add column if not exists batch text not null default '';
alter table public.profiles add column if not exists is_approved boolean not null default true;
alter table public.profiles add column if not exists avatar_url text;
alter table public.profiles alter column full_name set default '';
update public.profiles set full_name = '' where full_name is null;
alter table public.profiles alter column full_name set not null;
update public.profiles set phone = '' where phone is null;

create unique index if not exists profiles_username_unique
  on public.profiles (lower(username)) where username <> '';

-- 2) Backfill names/usernames from auth metadata ------------------
update public.profiles p set
  full_name = coalesce(nullif(trim(p.full_name), ''),
    coalesce(u.raw_user_meta_data->>'full_name',
             u.raw_user_meta_data->>'name', '')),
  username = coalesce(nullif(trim(p.username), ''),
    regexp_replace(split_part(lower(p.email), '@', 1),
                   '[^a-z0-9._]', '', 'g'))
from auth.users u
where u.id = p.id
  and (coalesce(trim(p.full_name), '') = ''
       or coalesce(trim(p.username), '') = '');

-- 3) Auto-create a profile row for every auth account ------------
-- (Google sign-in users with no row can submit immediately.)
insert into public.profiles (id, email, full_name, username)
select u.id, lower(u.email),
  coalesce(u.raw_user_meta_data->>'full_name',
           u.raw_user_meta_data->>'name', ''),
  regexp_replace(split_part(lower(u.email), '@', 1),
                 '[^a-z0-9._]', '', 'g')
from auth.users u
where u.email is not null
on conflict (id) do nothing;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer
set search_path = public as $$
begin
  insert into public.profiles (id, email, full_name, username)
  values (new.id, lower(new.email),
    coalesce(new.raw_user_meta_data->>'full_name',
             new.raw_user_meta_data->>'name', ''),
    regexp_replace(split_part(lower(new.email), '@', 1),
                   '[^a-z0-9._]', '', 'g'))
  on conflict (id) do nothing;
  return new;
end;
$$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 4) Admin registry + is_admin (re-assert; seed stays dashboard) -
create schema if not exists private;
create table if not exists private.app_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
revoke all on schema private from anon, authenticated;
revoke all on table private.app_admins from anon, authenticated;
create or replace function public.is_admin()
returns boolean language sql stable security definer
set search_path = public, private as $$
  select exists (select 1 from private.app_admins
                 where user_id = auth.uid());
$$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;

-- 5) Profile guard: admin above ALL rules; others unchanged ------
create or replace function public.guard_profile_email()
returns trigger language plpgsql as $$
declare
  jwt_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  dob date;
  is_new boolean := (tg_op = 'INSERT');
begin
  if public.is_admin() then
    new.updated_at := now();
    return new;  -- admin: no domain/DOB/username rules at all
  end if;
  if auth.uid() is not null then
    new.id := auth.uid();
    if jwt_email <> '' then new.email := jwt_email; end if;
  end if;
  if is_new and jwt_email <> '' then
    if jwt_email like '%mailinator%' or jwt_email like '%tempmail%'
       or jwt_email like '%yopmail%' or jwt_email like '%guerrillamail%' then
      raise exception 'Email domain not allowed for signup';
    end if;
    if not (jwt_email like '%@gmail.com' or jwt_email like '%@yahoo.%'
            or jwt_email like '%.edu' or jwt_email like '%.bd'
            or exists (select 1 from public.profiles where id = new.id)) then
      raise exception 'Use a Gmail, Yahoo, .edu or .bd email to sign up';
    end if;
  end if;
  if coalesce(trim(new.username), '') = '' and jwt_email <> '' then
    new.username := regexp_replace(split_part(jwt_email, '@', 1),
                                   '[^a-z0-9._]', '', 'g');
  end if;
  if coalesce(trim(new.date_of_birth), '') <> '' then
    begin
      if trim(new.date_of_birth) ~ '^\d{4}-\d{2}-\d{2}$' then
        dob := to_date(trim(new.date_of_birth), 'YYYY-MM-DD');
      else
        dob := to_date(trim(new.date_of_birth), 'DD-MM-YYYY');
      end if;
    exception when others then
      raise exception 'Date of birth must be DD-MM-YYYY';
    end;
    new.date_of_birth := to_char(dob, 'DD-MM-YYYY');
    if dob > (current_date - interval '12 years') then
      raise exception 'Minimum age is 12 years';
    end if;
  end if;
  new.updated_at := now();
  return new;
end;
$$;
drop trigger if exists profiles_guard_email on public.profiles;
create trigger profiles_guard_email
  before insert or update on public.profiles
  for each row execute function public.guard_profile_email();

-- 6) RLS re-assert: owner + admin --------------------------------
alter table public.profiles enable row level security;
alter table public.profiles force row level security;
drop policy if exists "profiles owner read" on public.profiles;
create policy "profiles owner read" on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_admin());
drop policy if exists "profiles owner insert" on public.profiles;
create policy "profiles owner insert" on public.profiles
  for insert to authenticated
  with check (id = auth.uid() or public.is_admin());
drop policy if exists "profiles owner update" on public.profiles;
create policy "profiles owner update" on public.profiles
  for update to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());
drop policy if exists "profiles owner delete" on public.profiles;
create policy "profiles owner delete" on public.profiles
  for delete to authenticated
  using (id = auth.uid() or public.is_admin());
grant select, insert, update, delete on public.profiles to authenticated;

-- 7) Plants/species/reports columns the app writes (idempotent) --
alter table public.plants add column if not exists owner_id uuid references auth.users(id) on delete set null;
alter table public.plants add column if not exists quantity int;
alter table public.plants add column if not exists quantity_uncountable boolean not null default false;
alter table public.plants add column if not exists condition text not null default 'Healthy';
alter table public.plants add column if not exists local_name text not null default '';
alter table public.plants add column if not exists threats text not null default '';
alter table public.plants add column if not exists photo_paths text[] not null default '{}';
alter table public.plants add column if not exists review_note text not null default '';
alter table public.plants add column if not exists reviewed_at timestamptz;
alter table public.plants add column if not exists height_m double precision;
alter table public.species add column if not exists flowering_months int[] not null default '{}';
alter table public.species add column if not exists fruiting text not null default '—';

-- Submit -> admin queue must work for any signed-in user with a
-- profile (auto-created above) and for the admin unconditionally.
alter table public.plants enable row level security;
alter table public.plants force row level security;
drop policy if exists "plants user submit pending" on public.plants;
create policy "plants user submit pending" on public.plants
  for insert to authenticated
  with check (
    public.is_admin()
    or (owner_id = auth.uid() and status = 'pending'
        and exists (select 1 from public.profiles where id = auth.uid()))
  );
drop policy if exists "plants user read own or approved" on public.plants;
create policy "plants user read own or approved" on public.plants
  for select to authenticated
  using (status = 'approved' or owner_id = auth.uid()
         or public.is_admin());
drop policy if exists "plants admin update" on public.plants;
create policy "plants admin update" on public.plants
  for update to authenticated
  using (public.is_admin()
         or (owner_id = auth.uid()
             and status in ('pending', 'need_attention')))
  with check (public.is_admin()
         or (owner_id = auth.uid() and status = 'pending'));

notify pgrst, 'reload schema';

-- 8) Verify (read-only output) ------------------------------------
select 'profiles' as check_name, count(*) as rows,
       count(*) filter (where coalesce(trim(full_name),'') <> '')
         as with_name
from public.profiles
union all
select 'auth_users_without_profile', count(*), 0
from auth.users u
where not exists (select 1 from public.profiles p where p.id = u.id)
union all
select 'admins', count(*), 0 from private.app_admins;
