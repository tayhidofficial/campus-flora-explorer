# Auto backup setup (free, no manual work after setup)

Monthly: pg_cron (1st, 03:00 UTC) → Edge Function `backup-to-drive`
→ one dated **full-restore bundle** in Google Drive folder
**Campus Flora/Database**:

```
campus-flora-backup-YYYY-MM-DD/
  manifest.json   tables (species/plants/profiles/reports),
                  auth users metadata (NO passwords), settings
                  snapshot, photo manifest (path/size/sha256),
                  file inventory, any non-fatal errors
  RESTORE.md      step-by-step full restore guide
  photos/         every plant-photos Storage object, real bytes
                  (Drive name = storage path with / -> __)
  schema.sql, migration-*.sql, email-template.html,
  identify-plant.ts, backup-to-drive.ts, pubspec.yaml,
  BACKUP-SETUP.md, RESTORE.md   (fetched from the GitHub repo)
  campus-flora-explorer-main.zip   code archive (skipped if >20MB;
                  repo/archive URLs always recorded in manifest)
```

After each successful bundle, bundles/legacy backup files older
than **365 days** in that folder are deleted automatically, so
only the last year of backups is kept (12 monthly bundles).
Admin can also tap More → Admin → Backup now in the app. Nobody
else can trigger it: cron needs `BACKUP_CRON_SECRET`, app trigger
needs admin JWT (server-side `is_admin()` check). No secret is in
the app, GitHub, or the backup itself.

Storage estimate: photos are ≤1 MB each and a bundle copies all of
them, so 12 bundles ≈ 12 × total photo size. At e.g. 200 photos
(~100 MB) that is ~1.2 GB of the 15 GB Drive — fine for years.
Watch the manifest `photos_bytes` if the collection grows large.

## One-time setup (project mail: campusflora.info@gmail.com)
1. Google Cloud Console (project mail) → enable **Google Drive API**
   → OAuth consent (External, app name Campus Flora Explorer,
   publish to Production) → Credentials → OAuth client ID
   (Web application, redirect https://developers.google.com/oauthplayground).
2. Get a refresh token once (OAuth 2.0 Playground with your own
   client ID/secret, scope `https://www.googleapis.com/auth/drive.file`,
   sign in as campusflora.info@gmail.com). Keep it secret.
3. Drive: open Campus Flora/Database folder, copy its folder ID
   from the URL.
4. Supabase secrets + deploy:
   ```
   supabase secrets set BACKUP_CRON_SECRET=<long-random> \
     GOOGLE_CLIENT_ID=... GOOGLE_CLIENT_SECRET=... \
     GOOGLE_REFRESH_TOKEN=... DRIVE_BACKUP_FOLDER_ID=...
   supabase functions deploy backup-to-drive --no-verify-jwt
   ```
   The function needs service-role read on the four tables
   (grant select to service_role if a test says permission denied).
5. Supabase SQL Editor: run `supabase/migration-backup-cron.sql`
   after replacing the two placeholders (never commit filled copy).
6. Test: app More → Admin → Backup now → check the dated bundle in
   Drive: manifest counts, photos present, RESTORE.md, zip.
   Response JSON reports counts/photos/pruned/errors.

## Restore
Follow `RESTORE.md` (repo root and inside every bundle): new
Supabase project → schema + migrations → import manifest tables →
re-upload photos to original paths (sha256 check) → recreate auth
users (same id/email; passwords cannot be exported, users sign in
by email code/Google or set a new password) → re-enter settings,
SMTP, Google provider, Edge secrets from their dashboards →
point app at new project URL/key, release as a new version.

## Limits (honest)
- **Secrets/passwords are never backed up** (by design): database
  password, service-role key, Brevo SMTP key, Pl@ntNet key, Google
  OAuth secret/refresh token, user passwords. Re-enter/regenerate
  them from their dashboards during restore; manifest lists the
  secret *names* and non-secret settings to re-apply.
- Auth/SMTP/provider settings cannot be read via API; the manifest
  settings snapshot records the configured values — verify against
  the live dashboard before a restore.
- Schema/migration/template files are fetched from GitHub main at
  backup time; if GitHub is unreachable that run records the error
  in the manifest and the previous bundle still has them.
- Backup contains profile personal data + auth emails — keep the
  Drive folder private, never share the link.
- Refresh token can be revoked by Google (password change, long
  inactivity, consent expiry while app is in Testing) → publish the
  OAuth consent screen to Production to avoid 7-day expiry.
- Free tiers: Drive 15 GB, Supabase Edge Functions/pg_cron free.
  Very large photo sets could hit Edge Function time limits; the
  manifest records per-photo errors so gaps are visible, and a
  failed bundle never prunes older backups.
- Alternative: Google service account + share folder to it — needs
  Workspace/shared drive for storage quota, so refresh-token route
  above is the feasible free one for a Gmail account.
