-- Fix list 3 / v1.2.0. Run after migration-2026-12-21.sql. Idempotent.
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
alter table public.plants add column if not exists reviewed_at timestamptz;
create unique index if not exists profiles_username_unique on public.profiles (lower(username)) where username <> '';
create or replace function public.username_available(p_username text)
returns boolean language sql security definer set search_path=public as $$
  select not exists(select 1 from public.profiles where lower(username)=lower(p_username) and id <> coalesce(auth.uid(),'00000000-0000-0000-0000-000000000000'::uuid));
$$;
revoke all on function public.username_available(text) from public;
grant execute on function public.username_available(text) to anon, authenticated;
-- Photo required for normal users; privileged account exempt (server is_admin()).
create or replace function public.enforce_plant_photo() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='INSERT' and coalesce(array_length(new.photo_paths,1),0)=0 and coalesce(new.photo_path,'')='' and not public.is_admin() then
    raise exception 'photo required';
  end if; return new;
end $$;
drop trigger if exists plants_photo_required on public.plants;
create trigger plants_photo_required before insert on public.plants for each row execute function public.enforce_plant_photo();
-- Retention: need_attention 30d no activity -> rejected; rejected 30d -> delete.
create or replace function public.cleanup_old_plants() returns void language plpgsql security definer set search_path=public as $$
begin
  update public.plants set status='rejected', reviewed_at=now(), review_note=coalesce(review_note,'')||' Auto-rejected: no activity for 30 days.'
   where status='need_attention' and reviewed_at < now()-interval '30 days';
  delete from public.plants where status='rejected' and reviewed_at < now()-interval '30 days';
end $$;
-- Schedule if pg_cron available (enable extension in dashboard if this fails, then rerun this block).
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('campus-flora-cleanup','17 3 * * *','select public.cleanup_old_plants()');
exception when others then raise notice 'pg_cron not scheduled: %', sqlerrm; end $$;
