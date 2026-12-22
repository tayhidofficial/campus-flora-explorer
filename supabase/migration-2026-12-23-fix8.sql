-- Campus Flora Explorer v1.7.0. Idempotent.
-- Run in Supabase SQL Editor BEFORE publishing v1.7.0.
--
-- ADMIN FIX (items 21/22): the privileged account could not see
-- admin options and could not save its profile, because the live
-- is_admin() did not match that account. This migration moves
-- admin identity to a private registry table keyed by auth uid.
-- It contains NO email/uid: after running it, seed the ONE admin
-- row in the dashboard only (never commit the filled-in version):
--
--   insert into private.app_admins (user_id)
--   select id from auth.users where lower(email) = lower('<ADMIN_EMAIL>')
--   on conflict do nothing;
--   select count(*) from private.app_admins;  -- must be exactly 1
--
-- Then in the app: log out / log in (or pull-refresh). The Admin
-- section appears under More and profile save works (the profile
-- guard bypasses the signup-domain check for the admin only).

create schema if not exists private;
create table if not exists private.app_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
revoke all on schema private from anon, authenticated;
revoke all on table private.app_admins from anon, authenticated;

create or replace function public.is_admin()
returns boolean
language sql stable security definer
set search_path = public, private
as $$
  select exists (
    select 1 from private.app_admins where user_id = auth.uid()
  );
$$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;

-- Profile guard: existing profiles may always be updated by their
-- owner (legacy/admin accounts included); the signup-domain check
-- applies only to NEW profiles. DOB rule unchanged.
create or replace function public.guard_profile_email()
returns trigger language plpgsql as $$
declare
  jwt_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  dob date;
  is_new boolean := (tg_op = 'INSERT');
begin
  if not public.is_admin() then
    new.id := auth.uid();
    new.email := jwt_email;
    if is_new then
      if jwt_email like '%mailinator%' or jwt_email like '%tempmail%'
         or jwt_email like '%yopmail%' or jwt_email like '%guerrillamail%' then
        raise exception 'Email domain not allowed for signup';
      end if;
      if not (jwt_email like '%@gmail.com' or jwt_email like '%@yahoo.%'
              or jwt_email like '%.edu' or jwt_email like '%.bd') then
        raise exception 'Use a Gmail, Yahoo, .edu or .bd email to sign up';
      end if;
    end if;
    if coalesce(trim(new.username), '') = '' then
      new.username := regexp_replace(split_part(jwt_email, '@', 1),
                                     '[^a-z0-9._]', '', 'g');
    end if;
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
