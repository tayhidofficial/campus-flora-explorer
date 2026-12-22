// Monthly FULL backup -> Google Drive (Campus Flora/Database).
// Each run creates one dated bundle folder:
//   campus-flora-backup-YYYY-MM-DD/
//     manifest.json        tables + auth metadata + settings snapshot
//                          + photo manifest + file inventory + errors
//     RESTORE.md           step-by-step restore guide
//     photos/              every plant-photos Storage object (bytes)
//     schema.sql, migration-*.sql, email-template.html,
//     identify-plant.ts, backup-to-drive.ts, pubspec.yaml
//     campus-flora-explorer-main.zip   code archive (when fetchable)
// Secrets (Supabase only, never app/GitHub/backup):
//   BACKUP_CRON_SECRET, GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET,
//   GOOGLE_REFRESH_TOKEN, DRIVE_BACKUP_FOLDER_ID
// SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY / SUPABASE_ANON_KEY are
// injected by Supabase automatically. No password, SMTP key, API key
// or service-role key is ever written into the backup.
// Auth: pg_cron sends x-backup-secret; app manual trigger sends the
// signed-in admin JWT and is checked server-side via is_admin().
// Retention: after a successful bundle, backup bundles/files older
// than 365 days in the same folder are deleted (last year kept).
const TABLES = ["species", "plants", "profiles", "reports"];
const BUCKET = "plant-photos";
const RETENTION_DAYS = 365;
const REPO = "tayhidofficial/campus-flora-explorer";
const REPO_FILES = [
  "supabase/schema.sql",
  "supabase/migration-2026-12-20.sql",
  "supabase/migration-2026-12-21.sql",
  "supabase/migration-2026-12-21-fix3.sql",
  "supabase/migration-2026-12-21-fix4.sql",
  "supabase/migration-2026-12-22-fix6.sql",
  "supabase/migration-backup-cron.sql",
  "supabase/email-template.html",
  "supabase/functions/identify-plant/index.ts",
  "supabase/functions/backup-to-drive/index.ts",
  "pubspec.yaml",
  "BACKUP-SETUP.md",
  "RESTORE.md",
];

const env = (k: string) => Deno.env.get(k) ?? "";
const svcHeaders = () => ({
  apikey: env("SUPABASE_SERVICE_ROLE_KEY"),
  Authorization: `Bearer ${env("SUPABASE_SERVICE_ROLE_KEY")}`,
});

async function isAdmin(req: Request): Promise<boolean> {
  const cron = env("BACKUP_CRON_SECRET");
  if (cron && req.headers.get("x-backup-secret") === cron) return true;
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return false;
  const res = await fetch(`${env("SUPABASE_URL")}/rest/v1/rpc/is_admin`, {
    method: "POST",
    headers: {
      apikey: env("SUPABASE_ANON_KEY"),
      Authorization: auth,
      "Content-Type": "application/json",
    },
    body: "{}",
  });
  return res.ok && (await res.json()) === true;
}

async function fetchTable(table: string): Promise<unknown[]> {
  const rows: unknown[] = [];
  for (let from = 0; ; from += 1000) {
    const res = await fetch(
      `${env("SUPABASE_URL")}/rest/v1/${table}?select=*`,
      { headers: { ...svcHeaders(), Range: `${from}-${from + 999}` } },
    );
    if (!res.ok) throw new Error(`${table}: HTTP ${res.status}`);
    const page = await res.json();
    rows.push(...page);
    if (page.length < 1000) return rows;
  }
}

// Auth users: metadata only. The Admin API never returns passwords;
// we additionally whitelist fields so nothing sensitive can leak in.
async function fetchAuthUsers(): Promise<unknown[]> {
  const users: unknown[] = [];
  for (let page = 1; ; page++) {
    const res = await fetch(
      `${env("SUPABASE_URL")}/auth/v1/admin/users?page=${page}&per_page=200`,
      { headers: svcHeaders() },
    );
    if (!res.ok) throw new Error(`auth users: HTTP ${res.status}`);
    const body = await res.json();
    const list = body.users ?? [];
    for (const u of list) {
      users.push({
        id: u.id,
        email: u.email,
        phone: u.phone || null,
        created_at: u.created_at,
        updated_at: u.updated_at,
        last_sign_in_at: u.last_sign_in_at,
        email_confirmed_at: u.email_confirmed_at,
        banned_until: u.banned_until ?? null,
        app_metadata: u.app_metadata ?? {},
        user_metadata: u.user_metadata ?? {},
        identities: (u.identities ?? []).map((i: Record<string, unknown>) => ({
          provider: i.provider,
          identity_id: i.identity_id,
          created_at: i.created_at,
          last_sign_in_at: i.last_sign_in_at,
        })),
      });
    }
    if (list.length < 200) return users;
  }
}

interface StorageObject {
  path: string;
  size: number | null;
  mimetype: string | null;
  updated_at: string | null;
}

async function listStorage(prefix: string): Promise<StorageObject[]> {
  const out: StorageObject[] = [];
  for (let offset = 0; ; offset += 100) {
    const res = await fetch(
      `${env("SUPABASE_URL")}/storage/v1/object/list/${BUCKET}`,
      {
        method: "POST",
        headers: { ...svcHeaders(), "Content-Type": "application/json" },
        body: JSON.stringify({
          prefix,
          limit: 100,
          offset,
          sortBy: { column: "name", order: "asc" },
        }),
      },
    );
    if (!res.ok) throw new Error(`storage list ${prefix}: HTTP ${res.status}`);
    const entries = await res.json();
    for (const e of entries) {
      const path = prefix ? `${prefix}/${e.name}` : e.name;
      if (e.id == null) out.push(...await listStorage(path)); // folder
      else {
        out.push({
          path,
          size: e.metadata?.size ?? null,
          mimetype: e.metadata?.mimetype ?? null,
          updated_at: e.updated_at ?? null,
        });
      }
    }
    if (entries.length < 100) return out;
  }
}

async function driveToken(): Promise<string> {
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      client_id: env("GOOGLE_CLIENT_ID"),
      client_secret: env("GOOGLE_CLIENT_SECRET"),
      refresh_token: env("GOOGLE_REFRESH_TOKEN"),
      grant_type: "refresh_token",
    }),
  });
  if (!res.ok) throw new Error(`Google token: HTTP ${res.status}`);
  return (await res.json()).access_token;
}

async function driveCreateFolder(
  token: string,
  name: string,
  parent: string,
): Promise<string> {
  const res = await fetch("https://www.googleapis.com/drive/v3/files?fields=id", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      name,
      parents: [parent],
      mimeType: "application/vnd.google-apps.folder",
    }),
  });
  if (!res.ok) throw new Error(`Drive folder ${name}: HTTP ${res.status}`);
  return (await res.json()).id;
}

async function driveUpload(
  token: string,
  name: string,
  parent: string,
  mimeType: string,
  data: Blob,
): Promise<{ id: string; name: string }> {
  const form = new FormData();
  form.append(
    "metadata",
    new Blob([JSON.stringify({ name, parents: [parent], mimeType })], {
      type: "application/json",
    }),
  );
  form.append("file", data, name);
  const res = await fetch(
    "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart&fields=id,name,size",
    { method: "POST", headers: { Authorization: `Bearer ${token}` }, body: form },
  );
  if (!res.ok) throw new Error(`Drive upload ${name}: HTTP ${res.status}`);
  return await res.json();
}

async function sha256Hex(buf: ArrayBuffer): Promise<string> {
  const hash = await crypto.subtle.digest("SHA-256", buf);
  return [...new Uint8Array(hash)]
    .map((b) => b.toString(16).padStart(2, "0")).join("");
}

// Known configuration snapshot (no secret values). Auth/SMTP/provider
// settings cannot be read back through an API, so the values the app
// was configured with are recorded here for manual re-entry; verify
// against the live dashboard before relying on them in a restore.
const SETTINGS_SNAPSHOT = {
  supabase: {
    region: "ap-southeast-1 (Singapore)",
    storage_bucket: {
      name: BUCKET,
      public: false,
      file_size_limit_bytes: 1048576,
      allowed_mime_types: ["image/jpeg", "image/png", "image/webp"],
    },
    auth: {
      allow_signups: true,
      email_otp_length: 6,
      email_otp_expiry_seconds: 1200,
      site_url: "https://tayhidofficial.github.io/campus-flora-explorer/",
      redirect_urls: [
        "https://tayhidofficial.github.io/campus-flora-explorer/",
        "campusflora://login-callback",
      ],
      google_provider_enabled: true,
      google_callback: "<SUPABASE_URL>/auth/v1/callback",
      email_templates: "supabase/email-template.html (Magic Link + Confirm sign-up)",
    },
    smtp: {
      provider: "Brevo",
      host: "smtp-relay.brevo.com",
      port: 587,
      sender_name: "Campus Flora Explorer",
      sender_email: "campusflora.info@gmail.com",
      username_and_key: "NOT in backup - re-enter from Brevo dashboard",
    },
    edge_functions: ["identify-plant", "backup-to-drive"],
    edge_secret_names_only: [
      "PLANTNET_API_KEY",
      "BACKUP_CRON_SECRET",
      "GOOGLE_CLIENT_ID",
      "GOOGLE_CLIENT_SECRET",
      "GOOGLE_REFRESH_TOKEN",
      "DRIVE_BACKUP_FOLDER_ID",
    ],
    cron: [
      "campus-flora-cleanup (hidden/rejected cleanup)",
      "campus-flora-monthly-backup 0 3 1 * * UTC",
    ],
  },
  external_accounts: {
    project_mail: "campusflora.info@gmail.com",
    github_repo: `https://github.com/${REPO}`,
    landing: "https://tayhidofficial.github.io/campus-flora-explorer/",
    plantnet: "project account, key only as Supabase secret",
    carto: "project account, tile key in app code",
    google_cloud: "project campus-flora-explorer (OAuth + Drive API)",
  },
};

const RESTORE_GUIDE = `# Campus Flora Explorer - full restore guide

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
`;

async function pruneOldBackups(
  token: string,
  keepFolderId: string,
): Promise<{ deleted: number; errors: string[] }> {
  const folderId = env("DRIVE_BACKUP_FOLDER_ID");
  const cutoff = new Date(
    Date.now() - RETENTION_DAYS * 24 * 60 * 60 * 1000,
  ).toISOString();
  const ours =
    /^campus-flora-(db-)?backup-\d{4}-\d{2}-\d{2}([T-].*)?(\.json)?$/;
  let deleted = 0;
  const errors: string[] = [];
  let pageToken: string | undefined;
  do {
    const params = new URLSearchParams({
      q: `'${folderId}' in parents and trashed = false and name contains 'campus-flora-' and createdTime < '${cutoff}'`,
      fields: "nextPageToken,files(id,name,createdTime,mimeType)",
      pageSize: "100",
    });
    if (pageToken) params.set("pageToken", pageToken);
    const res = await fetch(
      `https://www.googleapis.com/drive/v3/files?${params}`,
      { headers: { Authorization: `Bearer ${token}` } },
    );
    if (!res.ok) throw new Error(`Drive list: HTTP ${res.status}`);
    const page = await res.json();
    for (const f of page.files ?? []) {
      // Safety: only our own dated bundles/legacy JSON, never current.
      if (f.id === keepFolderId || !ours.test(f.name)) continue;
      const del = await fetch(
        `https://www.googleapis.com/drive/v3/files/${f.id}`,
        { method: "DELETE", headers: { Authorization: `Bearer ${token}` } },
      );
      if (del.ok) deleted++;
      else errors.push(`${f.name}: HTTP ${del.status}`);
    }
    pageToken = page.nextPageToken;
  } while (pageToken);
  return { deleted, errors };
}

Deno.serve(async (req) => {
  if (!(await isAdmin(req))) {
    return Response.json({ ok: false, error: "forbidden" }, { status: 403 });
  }
  const errors: string[] = [];
  try {
    const date = new Date().toISOString().slice(0, 10);
    const bundleName = `campus-flora-backup-${date}`;

    // Tables are the core: failure here fails the whole backup.
    const tables: Record<string, unknown> = {};
    const counts: Record<string, number> = {};
    for (const t of TABLES) {
      const rows = await fetchTable(t);
      tables[t] = rows;
      counts[t] = rows.length;
    }

    let authUsers: unknown[] = [];
    try {
      authUsers = await fetchAuthUsers();
    } catch (e) {
      errors.push(String(e));
    }

    const token = await driveToken();
    const bundleId = await driveCreateFolder(
      token,
      bundleName,
      env("DRIVE_BACKUP_FOLDER_ID"),
    );
    const inventory: Record<string, unknown>[] = [];

    // Photos: real bytes into photos/, manifest keeps original path.
    const photoManifest: Record<string, unknown>[] = [];
    let photoBytes = 0;
    try {
      const objects = await listStorage("");
      const photosId = await driveCreateFolder(token, "photos", bundleId);
      for (const obj of objects) {
        try {
          const dl = await fetch(
            `${env("SUPABASE_URL")}/storage/v1/object/${BUCKET}/${
              obj.path.split("/").map(encodeURIComponent).join("/")
            }`,
            { headers: svcHeaders() },
          );
          if (!dl.ok) throw new Error(`download: HTTP ${dl.status}`);
          const buf = await dl.arrayBuffer();
          const flat = obj.path.replaceAll("/", "__");
          const up = await driveUpload(
            token,
            flat,
            photosId,
            obj.mimetype ?? "application/octet-stream",
            new Blob([buf]),
          );
          photoBytes += buf.byteLength;
          photoManifest.push({
            path: obj.path,
            drive_file: `photos/${flat}`,
            drive_id: up.id,
            size: buf.byteLength,
            mimetype: obj.mimetype,
            updated_at: obj.updated_at,
            sha256: await sha256Hex(buf),
          });
        } catch (e) {
          errors.push(`photo ${obj.path}: ${String(e)}`);
          photoManifest.push({ path: obj.path, error: String(e) });
        }
      }
    } catch (e) {
      errors.push(String(e));
    }

    // Schema / migrations / templates / function sources from repo.
    for (const path of REPO_FILES) {
      try {
        const res = await fetch(
          `https://raw.githubusercontent.com/${REPO}/main/${path}`,
        );
        if (!res.ok) throw new Error(`HTTP ${res.status}`);
        const text = await res.text();
        const name = path.split("/").pop()!;
        const up = await driveUpload(
          token,
          name,
          bundleId,
          "text/plain",
          new Blob([text], { type: "text/plain" }),
        );
        inventory.push({ repo_path: path, drive_file: name, drive_id: up.id, size: text.length });
      } catch (e) {
        errors.push(`repo file ${path}: ${String(e)}`);
      }
    }

    // Code archive zip (reference always recorded; bytes when small).
    const codeRef: Record<string, unknown> = {
      repo: `https://github.com/${REPO}`,
      archive_url: `https://codeload.github.com/${REPO}/zip/refs/heads/main`,
      note: "Drive Code folder also holds dated code zips.",
    };
    try {
      const res = await fetch(codeRef.archive_url as string);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const buf = await res.arrayBuffer();
      if (buf.byteLength > 20 * 1024 * 1024) {
        codeRef.zip = `skipped, ${buf.byteLength} bytes > 20MB cap`;
      } else {
        const up = await driveUpload(
          token,
          "campus-flora-explorer-main.zip",
          bundleId,
          "application/zip",
          new Blob([buf], { type: "application/zip" }),
        );
        codeRef.zip = { drive_id: up.id, size: buf.byteLength, sha256: await sha256Hex(buf) };
      }
    } catch (e) {
      errors.push(`code zip: ${String(e)}`);
    }

    await driveUpload(
      token,
      "RESTORE.md",
      bundleId,
      "text/markdown",
      new Blob([RESTORE_GUIDE], { type: "text/markdown" }),
    );

    // Manifest last: it inventories everything above.
    const manifest = {
      exported_at: new Date().toISOString(),
      project: "campus-flora-explorer",
      bundle: bundleName,
      retention_days: RETENTION_DAYS,
      tables,
      counts,
      auth_users: authUsers,
      auth_users_count: authUsers.length,
      photos: photoManifest,
      photos_count: photoManifest.filter((p) => !p.error).length,
      photos_bytes: photoBytes,
      settings_snapshot: SETTINGS_SNAPSHOT,
      code: codeRef,
      files: inventory,
      restore_guide: "RESTORE.md in this bundle",
      secrets_included: false,
      errors,
    };
    const mf = await driveUpload(
      token,
      "manifest.json",
      bundleId,
      "application/json",
      new Blob([JSON.stringify(manifest)], { type: "application/json" }),
    );

    // Retention only after the new bundle is safely uploaded.
    let pruned = 0;
    let pruneErrors: string[] = [];
    try {
      const r = await pruneOldBackups(token, bundleId);
      pruned = r.deleted;
      pruneErrors = r.errors;
    } catch (e) {
      pruneErrors = [String(e)];
    }

    return Response.json({
      ok: true,
      bundle: bundleName,
      bundle_id: bundleId,
      manifest_id: mf.id,
      counts,
      auth_users: authUsers.length,
      photos: manifest.photos_count,
      photos_bytes: photoBytes,
      pruned,
      pruneErrors,
      errors,
    });
  } catch (e) {
    return Response.json({ ok: false, error: String(e), errors }, { status: 500 });
  }
});
