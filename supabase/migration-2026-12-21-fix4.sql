-- Fix list 4 / v1.3.0. Idempotent. Run in Supabase SQL Editor.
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
create unique index if not exists profiles_username_unique on public.profiles (lower(username)) where username <> '';
-- Username login: app sends OTP to the account email. This returns
-- the email for an exact username (needed client-side for OTP);
-- usernames are public identifiers, treat email as discoverable.
-- Mitigation: exact-match only, no listing/search endpoint.
create or replace function public.username_email(p_username text)
returns text language sql security definer set search_path=public as $$
  select email from public.profiles where lower(username)=lower(trim(p_username)) and username <> '' limit 1;
$$;
revoke all on function public.username_email(text) from public;
grant execute on function public.username_email(text) to anon, authenticated;
