-- Fix list 6 / v1.5.0. Idempotent.
-- Retention: need_attention 30d no activity -> rejected;
-- rejected 30d -> delete; hidden (removed from map) 30d -> delete.
-- Admin can restore a hidden plant any time before deletion.
create or replace function public.cleanup_old_plants() returns void
language plpgsql security definer set search_path=public as $$
begin
  update public.plants
     set status='rejected', reviewed_at=now(),
         review_note=coalesce(review_note,'') ||
           ' Auto-rejected: no activity for 30 days.'
   where status='need_attention'
     and reviewed_at < now() - interval '30 days';
  delete from public.plants
   where status in ('rejected','hidden')
     and reviewed_at < now() - interval '30 days';
end $$;
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('campus-flora-cleanup','17 3 * * *',
                        'select public.cleanup_old_plants()');
exception when others then
  raise notice 'pg_cron not scheduled: %', sqlerrm;
end $$;
