-- Campus Flora Explorer v1.6.0 (fix list 7). Idempotent.
-- Run in the NEW Supabase project SQL Editor BEFORE publishing v1.6.0.
-- Does NOT touch is_admin() (privileged account stays server-side).

-- PRE-CHECK before running: duplicate profile emails would make
-- the unique index fail. Run:
--   select lower(email), count(*) from public.profiles
--   where email <> '' group by 1 having count(*) > 1;
-- Resolve any rows (keep the real account) first.
--
-- 1) Duplicate-email caution + one email = one username.
-- Exact-match boolean only; no listing. Profiles email is unique.
create unique index if not exists profiles_email_unique
  on public.profiles (lower(email)) where email <> '';
create or replace function public.email_has_account(p_email text)
returns boolean language sql security definer set search_path = public as $$
  select exists (
    select 1 from public.profiles
    where lower(email) = lower(trim(p_email)) and email <> ''
  );
$$;
revoke all on function public.email_has_account(text) from public;
grant execute on function public.email_has_account(text) to anon, authenticated;

-- Username defaults to the email prefix when the client sends none,
-- and DOB (DD-MM-YYYY text) must show age >= 12 when present.
create or replace function public.guard_profile_email()
returns trigger language plpgsql as $$
declare
  jwt_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  dob date;
begin
  if not public.is_admin() then
    new.id := auth.uid();
    new.email := jwt_email;
    if jwt_email like '%mailinator%' or jwt_email like '%tempmail%'
       or jwt_email like '%yopmail%' or jwt_email like '%guerrillamail%' then
      raise exception 'Email domain not allowed for signup';
    end if;
    if not (jwt_email like '%@gmail.com' or jwt_email like '%@yahoo.%'
            or jwt_email like '%.edu' or jwt_email like '%.bd') then
      raise exception 'Use a Gmail, Yahoo, .edu or .bd email to sign up';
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

-- 2) Delete sample plants + unreferenced sample species (item 19).
delete from public.plants where sample = true;
delete from public.species s
where s.id in ('krishnachura','neem','jarul','hibiscus','tulsi','mango',
               'jackfruit','banyan','rain-tree','mahogany','coconut','papaya')
  and not exists (select 1 from public.plants p where p.species_id = s.id);

-- 3) Real-time: app subscribes to plant/report changes so admin
-- approval and new submissions appear without manual refresh.
do $$ begin
  alter publication supabase_realtime add table public.plants;
exception when duplicate_object then null; end $$;
do $$ begin
  alter publication supabase_realtime add table public.reports;
exception when duplicate_object then null; end $$;

-- 4) Backup support in the new project (item 12): schema snapshot RPC
-- for backup-to-drive, service-role only. The Edge Function itself,
-- its secrets (BACKUP_CRON_SECRET, GOOGLE_*, DRIVE_*) and the monthly
-- cron must be deployed/set in the new project dashboard — see
-- BACKUP-SETUP.md. No secret belongs in this file.
create or replace function public.backup_schema()
returns jsonb language sql security definer set search_path = public as $$
  select jsonb_build_object(
    'columns', coalesce((select jsonb_agg(row_to_json(c)) from (
      select table_name, column_name, data_type, is_nullable, column_default
      from information_schema.columns
      where table_schema = 'public'
        and table_name in ('species','plants','profiles','reports')
      order by table_name, ordinal_position) c), '[]'::jsonb),
    'policies', coalesce((select jsonb_agg(row_to_json(p)) from (
      select tablename, policyname, cmd, roles, qual, with_check
      from pg_policies where schemaname in ('public','storage')) p), '[]'::jsonb),
    'rls', coalesce((select jsonb_agg(row_to_json(r)) from (
      select relname, relrowsecurity, relforcerowsecurity
      from pg_class where relnamespace = 'public'::regnamespace
        and relkind = 'r') r), '[]'::jsonb)
  );
$$;
revoke all on function public.backup_schema() from public, anon, authenticated;
grant execute on function public.backup_schema() to service_role;
grant select on public.species, public.plants, public.profiles, public.reports
  to service_role;

-- 5) Hardening: trigger/cleanup functions are not public RPCs.
revoke all on function public.cleanup_old_plants() from public, anon, authenticated;
revoke all on function public.enforce_plant_photo() from public, anon, authenticated;

-- 6) Consolidate schema drift (columns/RPCs that lived only in
-- older migrations) so a restore/new project cannot drift.
alter table public.profiles add column if not exists username text default '';
alter table public.profiles add column if not exists registration_no text default '';
alter table public.profiles add column if not exists session text default '';
alter table public.profiles add column if not exists residence text default '';
alter table public.profiles add column if not exists phone text default '';
alter table public.profiles add column if not exists blood_group text default '';
alter table public.profiles add column if not exists address text default '';
alter table public.profiles add column if not exists date_of_birth text default '';
alter table public.profiles add column if not exists bio text default '';
alter table public.profiles add column if not exists favourite_plant text default '';
alter table public.plants add column if not exists height_m double precision;
create unique index if not exists profiles_username_unique
  on public.profiles (lower(username)) where username <> '';
alter table public.profiles drop constraint if exists profiles_username_format;
alter table public.profiles add constraint profiles_username_format
  check (username = '' or username ~ '^[a-z0-9._]{3,30}$') not valid;

-- Duplicate-email check also sees auth accounts without a profile.
create or replace function public.email_has_account(p_email text)
returns boolean language sql security definer set search_path = public as $$
  select exists (select 1 from auth.users
                 where lower(email) = lower(trim(p_email)))
      or exists (select 1 from public.profiles
                 where lower(email) = lower(trim(p_email)) and email <> '');
$$;
revoke all on function public.email_has_account(text) from public;
grant execute on function public.email_has_account(text) to anon, authenticated;

-- 7) Contributor trigger: explicit profile errors (never silent
-- NULL), 80-char truncation so long profile names cannot make
-- every submission fail, real pending count via security definer.
create or replace function public.limit_pending_submissions()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text; v_dept text;
begin
  if not public.is_admin() then
    select full_name, department into v_name, v_dept
      from public.profiles where id = auth.uid();
    if not found then
      raise exception 'profile_missing' using errcode = '42501';
    end if;
    if length(trim(coalesce(v_name, ''))) < 2 then
      raise exception 'profile_name_missing' using errcode = '42501';
    end if;
    new.submitted_at := now();
    new.owner_id := auth.uid();
    new.review_note := '';
    new.reviewed_at := null;
    new.contributor_name := left(trim(v_name), 80);
    new.department := left(coalesce(v_dept, ''), 80);
    if new.status = 'pending' and (select count(*) from public.plants
        where status = 'pending'
          and submitted_at > now() - interval '1 hour') >= 60 then
      raise exception 'Too many pending submissions, try again later';
    end if;
  end if;
  return new;
end $$;

-- 8) Reports follow their plant (admin delete leaves no orphans).
delete from public.reports r
 where not exists (select 1 from public.plants p where p.id = r.plant_id);
alter table public.reports drop constraint if exists reports_plant_id_fk;
alter table public.reports add constraint reports_plant_id_fk
  foreign key (plant_id) references public.plants(id) on delete cascade;
