# Security — Campus Flora Explorer

Security first: nobody should be able to damage the project, its data,
or its storage. This file records how that is enforced and what the
remaining risks are.

## Secrets

- **No secret is ever committed to this repository** — in any version.
  The full git history was audited on 2026-12-20 (all commits + tags):
  no secret key, password, token, or `.env` file has ever been
  present.
- The Supabase **publishable (anon) key** in the app is public by
  design. It grants nothing by itself; Row Level Security decides what
  it can touch.
- Server-side secrets live only with the project owner and in the
  backend's own secret store. They are never in the app, GitHub, or
  chat.

## Data protection (Supabase RLS, deny by default)

- Guests (no account, skip/browse) can read **approved** plants and
  species only. Pending / need-attention / rejected / hidden rows and
  all profiles/reports are invisible to them. Guests cannot insert,
  update, delete, approve, or reject anything.
- Accounts use email-code sign-in. Signup is limited to allowed
  email domains with a name-part rule and temporary-mail blocklist,
  enforced both in-app and server-side; a profile's email is forced
  to the verified account email, and contributing requires a valid
  profile. Privileged access is decided entirely server-side and
  cannot be obtained through signup.
- Signed-in users see/edit only their **own** profile, plants and
  reports. Inserts are forced `pending` + owner = themselves by
  trigger; contributor credit is forced from their profile (no
  impersonation); owner edits only pending / need-attention /
  rejected rows back to pending and cannot forge review notes,
  timestamps, or credit.
- Only the maintainer approves / rejects (with reason) /
  need-attention / hides, reviews reports, and edits then approves.
  The app asks the server whether the current session may see
  moderation tools; no account detail is stored in the app.
- Rate limits: 60 pending plants/hour, 60 reports/hour, 60 new
  species/hour (global), server-forced submission time (backdating
  cannot bypass), field-length limits, Bangladesh GPS bounds,
  max 3 photo paths per plant, report payload size cap.
- Schema: `supabase/schema.sql`; incremental update:
  `supabase/migration-2026-12-20.sql` (idempotent, no secrets).

## Photo storage protection

- Private bucket `plant-photos`, 1 MB per file, JPEG/PNG/WebP only.
- Signed-in users with a profile upload/read/overwrite/delete only
  under `pending/<their-user-id>/`. Guests cannot upload or read
  pending photos. Public read is limited to `approved/`; the admin
  moves pending photos to `approved/` on approval and has full
  access for moderation.

## Recovery

- Weekly automated export of species + approved plants (GitHub Actions
  artifact, 90-day retention) so published data is recoverable.
- Pending/rejected records are not in the public-key export (RLS hides
  them); a full backup needs an owner-held key added as a GitHub
  secret later.
- A keep-alive request every 3 days prevents free-tier project pause.

## Repository protection

- No secrets in code, workflows, or history (audited).
- `main` branch protection against force-push and deletion where the
  GitHub plan allows it.

## Residual risks (honest list)

- A determined attacker with a valid email account can still submit
  up to the rate limit of junk pending plants; they never reach the map without admin approval,
  and the admin can reject them in bulk from the dashboard.
- Bandwidth abuse is bounded by the free-tier quotas and the upload
  size/type limits, but a public endpoint can always be hit; the
  project pauses rather than billing on the free tier.
- Maintainer accounts are a single point of control: long, unique
  passwords and MFA on backend and code-hosting accounts matter.
- Full (including pending) backups require an owner secret in GitHub
  Actions; until then, pending data relies on Supabase itself.

## Reporting

Found a problem? Contact the developer via GitHub
(@tayhidofficial) instead of exploiting it. Thank you.



## Email codes & external APIs

- Email-code delivery is handled server-side; mail credentials, if
  any, live only in the backend's secret store.
- GBIF / Wikipedia / iNaturalist / POWO calls are key-less public
  APIs with source credit in-app. Any future key-based API must go
  through the server, never in the app or GitHub.
- After running the migration and enabling sign-ups, re-run the
  attacker test (anon + normal signed-in user + second user +
  maintainer) before publishing.
