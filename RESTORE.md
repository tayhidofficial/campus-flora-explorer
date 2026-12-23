# Campus Flora Explorer - full restore guide

This bundle restores the whole system if Supabase/the app fails.
Secrets are deliberately NOT included: re-enter them from their
dashboards (Brevo SMTP key, Pl@ntNet key, Google OAuth secret,
Drive refresh token, database password).

## 1. New Supabase project
- Create project (Singapore) under campusflora.info@gmail.com.
- SQL Editor: run schema.sql, then migration-*.sql in date order,
  then migration-backup-cron.sql (fill placeholders, never commit).
- Storage: create private bucket plant-photos (1 MB, jpeg/png/webp).

## 2. Data
- manifest.json -> tables: insert species, then profiles, plants,
  reports (keep original ids so photo_paths/owner links still work).
- photos/: upload each file back to plant-photos at its manifest
  "path" (file name in Drive is the path with / replaced by __).
  Verify sha256/size against the manifest after upload.

## 3. Auth
- manifest.json -> auth_users lists every account (no passwords:
  they cannot be exported). Recreate users with the same id/email
  via Auth Admin API or dashboard, then users sign in with email
  code / Google as before; password users set a new password.
- Auth settings: apply manifest settings_snapshot (OTP 6 digits,
  1200s expiry, site/redirect URLs, Google provider + new callback
  in Google Cloud, email template from email-template.html).
- SMTP: Brevo host/port/sender from settings_snapshot; generate a
  fresh SMTP key in Brevo and paste it into Supabase.

## 4. Edge Functions + secrets
- Deploy identify-plant.ts and backup-to-drive.ts.
- Set secrets by name from settings_snapshot.edge_secret_names_only
  (values from Pl@ntNet/Google dashboards; new BACKUP_CRON_SECRET).

## 5. App / code
- Code: campus-flora-explorer-main.zip in this bundle (or GitHub).
- Point the app at the new project: update Supabase URL +
  publishable key in lib/plant_repository.dart, rebuild, release
  as a NEW version/tag (never replace an old release).
- Landing version.json must match the released version.

## 6. Verify
- Anon: approved plants readable, pending empty, profiles/reports
  denied, inserts denied. Admin login shows Admin; approve flow,
  photo upload, email code, Google login, backup-now all tested.

