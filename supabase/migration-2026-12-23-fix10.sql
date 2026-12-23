-- Campus Flora Explorer v1.9.0 — database alignment (2026-12-23).
-- Idempotent. Contains NO email/uid/secret. Admin registry seeding
-- stays in the dashboard (private.app_admins), never in the repo.
--
-- Root causes fixed live this version:
-- 1) private.app_admins did not exist and is_admin() depended on
--    profile flags that were false, so no admin panel appeared.
-- 2) Duplicate profiles policies subqueried an inaccessible
--    registry table, so authenticated profile save was denied.
-- 3) Profile columns the app writes were missing/nullable, so
--    values were silently dropped on save.

create schema if not exists private;
create table if not exists private.app_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table private.app_admins enable row level security;
revoke all on schema private from anon, authenticated;
revoke all on table private.app_admins from anon, authenticated;

create or replace function public.is_admin()
returns boolean language plpgsql stable security definer
set search_path = public, private as $$
begin
  return exists (select 1 from private.app_admins
                 where user_id = auth.uid());
end;
$$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;

-- Profile columns the app writes (all present, not null, defaults).
alter table public.profiles add column if not exists college text not null default 'Government Edward College';
alter table public.profiles add column if not exists avatar text not null default '🌱';
alter table public.profiles add column if not exists registration_no text not null default '';
alter table public.profiles add column if not exists session text not null default '';
alter table public.profiles add column if not exists residence text not null default '';
alter table public.profiles add column if not exists phone text not null default '';
alter table public.profiles add column if not exists blood_group text not null default '';
alter table public.profiles add column if not exists address text not null default '';
alter table public.profiles add column if not exists date_of_birth text not null default '';
alter table public.profiles add column if not exists favourite_plant text not null default '';
alter table public.profiles add column if not exists batch text not null default '';
alter table public.profiles add column if not exists is_approved boolean not null default true;

-- Owner + admin profile policies only (no registry subqueries).
alter table public.profiles enable row level security;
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

-- App value sets must be accepted by check constraints:
-- plant condition includes 'Damaged'; report types include
-- 'Wrong location' and 'Plant damaged'.
do $$
declare c record;
begin
  for c in select conname from pg_constraint
    where conrelid = 'public.plants'::regclass and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%condition%'
  loop
    execute format('alter table public.plants drop constraint %I', c.conname);
  end loop;
  for c in select conname from pg_constraint
    where conrelid = 'public.reports'::regclass and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%report_type%'
  loop
    execute format('alter table public.reports drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.plants add constraint plants_condition_check
  check (condition in ('Healthy','Damaged','Stressed','Diseased','Dead','Unknown'));
alter table public.reports add constraint reports_report_type_check
  check (report_type in ('Suggest edit','Wrong location',
    'Wrong identification','Plant removed','Plant damaged',
    'Duplicate','Other'));

notify pgrst, 'reload schema';
