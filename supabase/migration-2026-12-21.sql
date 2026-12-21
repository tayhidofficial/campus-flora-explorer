-- Campus Flora Explorer v1.1.0 (fix list 2): profile fields + plant height.
-- Run once in Supabase SQL Editor. Idempotent. RLS unchanged
-- (profiles owner-only, plants existing policies cover new column).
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
-- Unique usernames when set (empty allowed for legacy rows).
create unique index if not exists profiles_username_unique
  on public.profiles (lower(username)) where username <> '';
