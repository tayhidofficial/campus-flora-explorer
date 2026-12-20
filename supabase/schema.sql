-- Campus Flora Explorer — Supabase schema + Row Level Security (full current)
-- Security model (deny by default):
--   Guest (anon/publishable key): reads APPROVED plants + species only.
--   Signed-in user (email OTP): own profile only; submits pending plants and
--     reports; reads/edits own pending/need-attention rows; uploads photos
--     only under pending/<own-user-id>/ (max 3, 1 MB, images only).
--   Maintainer (privileged access decided server-side):
--     reads everything, approves/rejects/need-attention/hides, moves photos.
--   No secret key or password may ever be committed to this repository.
-- Before first run: set the privileged account in is_admin() below.

create or replace function public.is_admin()
returns boolean language sql stable as $$
  select coalesce(auth.jwt() ->> 'email', '') = 'YOUR-PRIVILEGED-ACCOUNT@example.com';
$$;

create extension if not exists pgcrypto;

create table if not exists public.species (
  id text primary key check (length(id) between 1 and 80),
  english_name text not null default '' check (length(english_name) <= 120),
  bangla_name text not null default '' check (length(bangla_name) <= 120),
  scientific_name text not null default '' check (length(scientific_name) <= 160),
  family text not null default '—' check (length(family) <= 120),
  habit text not null default 'Tree'
    check (habit in ('Tree', 'Shrub', 'Herb', 'Climber', 'Grass')),
  flowering_months int[] not null default '{}',
  fruiting text not null default '—' check (length(fruiting) <= 120),
  native boolean not null default true,
  description text not null default '' check (length(description) <= 2000),
  uses text not null default '' check (length(uses) <= 2000),
  created_at timestamptz not null default now()
);

create table if not exists public.plants (
  id text primary key check (length(id) between 1 and 80),
  species_id text not null references public.species(id),
  lat double precision not null check (lat between 20 and 27),
  lng double precision not null check (lng between 88 and 93),
  landmark text not null default '' check (length(landmark) <= 200),
  notes text not null default '' check (length(notes) <= 1000),
  sample boolean not null default false,
  status text not null default 'pending',
  contributor_name text not null default '' check (length(contributor_name) <= 80),
  department text not null default '' check (length(department) <= 80),
  submitted_at timestamptz not null default now(),
  photo_path text check (photo_path is null or length(photo_path) <= 300)
);

-- 2026-12-20 additions: accounts, profiles, richer observations, review flow.
alter table public.plants add column if not exists owner_id uuid references auth.users(id) on delete set null;
alter table public.plants add column if not exists quantity int check (quantity is null or quantity between 1 and 100000);
alter table public.plants add column if not exists quantity_uncountable boolean not null default false;
alter table public.plants add column if not exists condition text not null default 'Healthy'
  check (condition in ('Healthy','Damaged','Diseased','Dead'));
alter table public.plants add column if not exists local_name text not null default '' check (length(local_name) <= 120);
alter table public.plants add column if not exists threats text not null default '' check (length(threats) <= 1000);
alter table public.plants add column if not exists photo_paths text[] not null default '{}'
  check (coalesce(array_length(photo_paths,1),0) <= 3);
alter table public.plants add column if not exists review_note text not null default '' check (length(review_note) <= 1000);
alter table public.plants add column if not exists reviewed_at timestamptz;
alter table public.plants drop constraint if exists plants_status_check;
alter table public.plants add constraint plants_status_check
  check (status in ('pending','approved','rejected','need_attention','hidden'));

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null default '' check (length(email) <= 200),
  college text not null default 'Government Edward College' check (length(college) <= 160),
  full_name text not null default '' check (length(full_name) <= 100),
  department text not null default '' check (length(department) <= 100),
  role text not null default 'Student'
    check (role in ('Student','Faculty Member','Administrative Officer','Office Staff','Security Staff','Alumni','Visitor')),
  student_level text not null default ''
    check (student_level in ('','Intermediate','Honours','Degree','Masters')),
  gender text not null default ''
    check (gender in ('','Male','Female','Hijra (Third Gender)')),
  avatar text not null default '🌱' check (length(avatar) <= 16),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.reports (
  id text primary key check (length(id) between 1 and 80),
  plant_id text not null check (length(plant_id) <= 80),
  plant_name text not null default '' check (length(plant_name) <= 200),
  reporter_id uuid references auth.users(id) on delete set null,
  reporter_name text not null default '' check (length(reporter_name) <= 100),
  department text not null default '' check (length(department) <= 100),
  report_type text not null default 'Suggest edit'
    check (report_type in ('Suggest edit','Wrong location','Wrong identification','Plant removed','Plant damaged','Other')),
  message text not null default '' check (length(message) between 3 and 1500),
  suggested jsonb not null default '{}'::jsonb
    check (pg_column_size(suggested) <= 5000),
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','need_attention')),
  review_note text not null default '' check (length(review_note) <= 1000),
  submitted_at timestamptz not null default now(),
  reviewed_at timestamptz
);

create index if not exists plants_status_idx on public.plants (status);
create index if not exists plants_species_idx on public.plants (species_id);
create index if not exists plants_submitted_idx on public.plants (submitted_at);
create index if not exists plants_owner_idx on public.plants (owner_id);
create index if not exists reports_status_idx on public.reports (status);
create index if not exists reports_reporter_idx on public.reports (reporter_id);

alter table public.species enable row level security;
alter table public.species force row level security;
alter table public.plants enable row level security;
alter table public.plants force row level security;
alter table public.profiles enable row level security;
alter table public.profiles force row level security;
alter table public.reports enable row level security;
alter table public.reports force row level security;

-- Species: public read; signed-in users may add taxonomy rows; admin edits.
drop policy if exists "species public read" on public.species;
create policy "species public read" on public.species
  for select to anon, authenticated using (true);
drop policy if exists "species guest insert" on public.species;
drop policy if exists "species user insert" on public.species;
create policy "species user insert" on public.species
  for insert to authenticated
  with check (
    public.is_admin()
    or exists (select 1 from public.profiles where id = auth.uid())
  );
drop policy if exists "species admin update" on public.species;
create policy "species admin update" on public.species
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "species admin delete" on public.species;
create policy "species admin delete" on public.species
  for delete to authenticated using (public.is_admin());

-- Plants: public approved only. Owners see/edit own pending or
-- need-attention rows (My Contributions). Only admin approves/rejects/hides.
drop policy if exists "plants approved public read" on public.plants;
create policy "plants approved public read" on public.plants
  for select to anon using (status = 'approved');
drop policy if exists "plants admin read all" on public.plants;
drop policy if exists "plants user read own or approved" on public.plants;
create policy "plants user read own or approved" on public.plants
  for select to authenticated
  using (status = 'approved' or owner_id = auth.uid() or public.is_admin());
drop policy if exists "plants guest submit pending" on public.plants;
drop policy if exists "plants user submit pending" on public.plants;
create policy "plants user submit pending" on public.plants
  for insert to authenticated
  with check (
    public.is_admin()
    or (
      status = 'pending' and sample = false and owner_id = auth.uid()
      and exists (select 1 from public.profiles where id = auth.uid())
      and length(trim(contributor_name)) between 2 and 80
      and length(trim(department)) <= 80
      and (photo_path is null or photo_path like 'pending/' || auth.uid()::text || '/%')
      and not exists (
        select 1 from unnest(coalesce(photo_paths, '{}'::text[])) as p
        where p not like 'pending/' || auth.uid()::text || '/%'
      )
    )
  );
drop policy if exists "plants admin update" on public.plants;
drop policy if exists "plants owner or admin update" on public.plants;
create policy "plants owner or admin update" on public.plants
  for update to authenticated
  using (
    public.is_admin()
    or (owner_id = auth.uid() and status in ('pending','need_attention','rejected'))
  )
  with check (
    public.is_admin()
    or (
      owner_id = auth.uid() and status = 'pending' and sample = false
      and not exists (
        select 1 from unnest(coalesce(photo_paths, '{}'::text[])) as p
        where p not like 'pending/' || auth.uid()::text || '/%'
      )
    )
  );
drop policy if exists "plants admin delete" on public.plants;
create policy "plants admin delete" on public.plants
  for delete to authenticated using (public.is_admin());

-- Profiles: owner-only (admin can read all for review context).
drop policy if exists "profiles owner read" on public.profiles;
create policy "profiles owner read" on public.profiles
  for select to authenticated using (id = auth.uid() or public.is_admin());
drop policy if exists "profiles owner insert" on public.profiles;
create policy "profiles owner insert" on public.profiles
  for insert to authenticated with check (id = auth.uid());
drop policy if exists "profiles owner update" on public.profiles;
create policy "profiles owner update" on public.profiles
  for update to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());
drop policy if exists "profiles owner delete" on public.profiles;
create policy "profiles owner delete" on public.profiles
  for delete to authenticated using (id = auth.uid() or public.is_admin());

-- Reports / suggest-edit: signed-in only, owner sees own, admin reviews.
drop policy if exists "reports owner read" on public.reports;
create policy "reports owner read" on public.reports
  for select to authenticated
  using (reporter_id = auth.uid() or public.is_admin());
drop policy if exists "reports user insert" on public.reports;
create policy "reports user insert" on public.reports
  for insert to authenticated
  with check (
    public.is_admin()
    or (status = 'pending' and reporter_id = auth.uid()
        and exists (select 1 from public.profiles where id = auth.uid()))
  );
drop policy if exists "reports owner or admin update" on public.reports;
create policy "reports owner or admin update" on public.reports
  for update to authenticated
  using (
    public.is_admin()
    or (reporter_id = auth.uid() and status in ('pending','need_attention'))
  )
  with check (
    public.is_admin()
    or (reporter_id = auth.uid() and status = 'pending')
  );
drop policy if exists "reports admin delete" on public.reports;
create policy "reports admin delete" on public.reports
  for delete to authenticated using (public.is_admin());

-- Abuse guards + server-forced owner/time (backdating cannot bypass limits).
create or replace function public.limit_pending_submissions()
returns trigger language plpgsql as $$
begin
  if not public.is_admin() then
    new.submitted_at := now();
    new.owner_id := auth.uid();
    new.review_note := '';
    new.reviewed_at := null;
    select full_name, department into new.contributor_name, new.department
      from public.profiles where id = auth.uid();
  end if;
  if new.status = 'pending' and not public.is_admin() then
    if (select count(*) from public.plants
        where status = 'pending'
          and submitted_at > now() - interval '1 hour') >= 60 then
      raise exception 'Too many pending submissions, try again later';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists plants_pending_rate_limit on public.plants;
create trigger plants_pending_rate_limit
  before insert on public.plants
  for each row execute function public.limit_pending_submissions();

create or replace function public.limit_report_submissions()
returns trigger language plpgsql as $$
begin
  if not public.is_admin() then
    new.submitted_at := now();
    new.reporter_id := auth.uid();
    new.review_note := '';
    new.reviewed_at := null;
    select full_name, department into new.reporter_name, new.department
      from public.profiles where id = auth.uid();
  end if;
  if new.status = 'pending' and not public.is_admin() then
    if (select count(*) from public.reports
        where status = 'pending'
          and submitted_at > now() - interval '1 hour') >= 60 then
      raise exception 'Too many reports, try again later';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists reports_rate_limit on public.reports;
create trigger reports_rate_limit
  before insert on public.reports
  for each row execute function public.limit_report_submissions();

create or replace function public.limit_species_inserts()
returns trigger language plpgsql as $$
begin
  if not public.is_admin() then
    if (select count(*) from public.species
        where created_at > now() - interval '1 hour') >= 60 then
      raise exception 'Too many new species, try again later';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists species_insert_rate_limit on public.species;
create trigger species_insert_rate_limit
  before insert on public.species
  for each row execute function public.limit_species_inserts();

-- Photo storage: PRIVATE bucket, 1 MB, images only. Signed-in users upload
-- only under pending/<their-user-id>/; owners can read/delete own pending
-- photos; public read only approved/; admin full access (move on approve).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('plant-photos', 'plant-photos', false, 1048576,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = false, file_size_limit = 1048576,
      allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

drop policy if exists "plant photos approved public read" on storage.objects;
create policy "plant photos approved public read" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'plant-photos' and name like 'approved/%');
drop policy if exists "plant photos admin read all" on storage.objects;
drop policy if exists "plant photos owner or admin read" on storage.objects;
create policy "plant photos owner or admin read" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'plant-photos'
    and (public.is_admin() or name like 'pending/' || auth.uid()::text || '/%')
  );
drop policy if exists "plant photos guest upload pending" on storage.objects;
drop policy if exists "plant photos user upload pending" on storage.objects;
create policy "plant photos user upload pending" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'plant-photos'
    and (public.is_admin()
         or (name like 'pending/' || auth.uid()::text || '/%'
             and exists (select 1 from public.profiles
                         where id = auth.uid())))
  );
drop policy if exists "plant photos admin update" on storage.objects;
drop policy if exists "plant photos owner or admin update" on storage.objects;
create policy "plant photos owner or admin update" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'plant-photos'
    and (public.is_admin() or name like 'pending/' || auth.uid()::text || '/%')
  )
  with check (
    bucket_id = 'plant-photos'
    and (public.is_admin() or name like 'pending/' || auth.uid()::text || '/%')
  );
drop policy if exists "plant photos admin delete" on storage.objects;
drop policy if exists "plant photos owner or admin delete" on storage.objects;
create policy "plant photos owner or admin delete" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'plant-photos'
    and (public.is_admin() or name like 'pending/' || auth.uid()::text || '/%')
  );

-- Data API grants (least privilege; RLS still controls rows).
revoke insert, update, delete on public.species from anon;
revoke insert, update, delete on public.plants from anon;
grant select on public.species to anon;
grant select on public.plants to anon;
grant select, insert, update, delete on public.species to authenticated;
grant select, insert, update, delete on public.plants to authenticated;
grant select, insert, update, delete on public.profiles to authenticated;
grant select, insert, update, delete on public.reports to authenticated;
grant execute on function public.is_admin() to anon, authenticated;

create or replace function public.guard_owner_plant_update()
returns trigger language plpgsql as $$
begin
  if not public.is_admin() then
    new.owner_id := old.owner_id;
    new.contributor_name := old.contributor_name;
    new.department := old.department;
    new.review_note := old.review_note;
    new.reviewed_at := old.reviewed_at;
    new.submitted_at := old.submitted_at;
  end if;
  return new;
end;
$$;
drop trigger if exists plants_guard_owner_update on public.plants;
create trigger plants_guard_owner_update
  before update on public.plants
  for each row execute function public.guard_owner_plant_update();

create or replace function public.guard_owner_report_update()
returns trigger language plpgsql as $$
begin
  if not public.is_admin() then
    new.reporter_id := old.reporter_id;
    new.reporter_name := old.reporter_name;
    new.department := old.department;
    new.review_note := old.review_note;
    new.reviewed_at := old.reviewed_at;
    new.submitted_at := old.submitted_at;
  end if;
  return new;
end;
$$;
drop trigger if exists reports_guard_owner_update on public.reports;
create trigger reports_guard_owner_update
  before update on public.reports
  for each row execute function public.guard_owner_report_update();

-- Profile email cannot be spoofed: forced to the verified JWT email.
-- Profiles must use an allowed signup domain; an account created by
-- bypassing the app with a disallowed domain therefore cannot create
-- a profile or contribute.
create or replace function public.guard_profile_email()
returns trigger language plpgsql as $$
declare jwt_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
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
  end if;
  new.updated_at := now();
  return new;
end;
$$;
drop trigger if exists profiles_guard_email on public.profiles;
create trigger profiles_guard_email
  before insert or update on public.profiles
  for each row execute function public.guard_profile_email();
