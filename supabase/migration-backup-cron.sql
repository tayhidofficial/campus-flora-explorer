-- Monthly auto backup: pg_cron -> Edge Function backup-to-drive.
-- Run ONCE in Supabase SQL Editor AFTER deploying the function and
-- setting secrets. Replace <PROJECT_REF> and <BACKUP_CRON_SECRET>
-- with the same values used in `supabase secrets set`.
-- Do NOT commit the filled-in version to GitHub.
create extension if not exists pg_cron;
create extension if not exists pg_net;
select cron.schedule(
  'campus-flora-monthly-backup',
  '0 3 1 * *', -- 03:00 UTC on the 1st of every month
  $$
  select net.http_post(
    url := 'https://<PROJECT_REF>.supabase.co/functions/v1/backup-to-drive',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-backup-secret', '<BACKUP_CRON_SECRET>'
    ),
    body := '{}'::jsonb
  );
  $$
);
