// Banner push via Firebase Cloud Messaging (free Spark plan).
// Trigger: Supabase Database Webhook on public.plants INSERT/UPDATE
// with header x-webhook-secret matching PUSH_WEBHOOK_SECRET.
// Secrets (dashboard only, never in repo/app):
//   FCM_SERVICE_ACCOUNT  - Firebase service-account JSON (secret)
//   PUSH_WEBHOOK_SECRET  - shared secret for the webhook header
// Acts only on transition INTO approved, so edits never re-push.

async function fcmAccessToken(sa: any): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = btoa(JSON.stringify({ alg: "RS256", typ: "JWT" }))
    .replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
  const claim = btoa(JSON.stringify({
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now, exp: now + 3600,
  })).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
  const unsigned = `${header}.${claim}`;
  const pem = String(sa.private_key).replace(/\\n/g, "\n").replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8", der, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned));
  const sigB64 = btoa(String.fromCharCode(...new Uint8Array(sig)))
    .replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: `grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&assertion=${unsigned}.${sigB64}`,
  });
  const data = await res.json();
  return data.access_token ?? "";
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("PUSH_WEBHOOK_SECRET");
  if (!secret || req.headers.get("x-webhook-secret") !== secret) {
    return Response.json({ ok: false }, { status: 401 });
  }
  const saRaw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!saRaw) return Response.json({ ok: false, note: "not configured" });
  try {
    const payload = await req.json();
    const record = payload.record ?? {};
    const old = payload.old_record ?? {};
    const becameApproved =
      record.status === "approved" && old.status !== "approved";
    if (!becameApproved) return Response.json({ ok: true, skipped: true });

    const sa = JSON.parse(saRaw);
    const token = await fcmAccessToken(sa);
    if (!token) return Response.json({ ok: false, note: "auth failed" });
    const landmark = record.landmark ?? "";
    // Plant name for the banner: species english/bangla name.
    let plantName = "";
    try {
      const url = Deno.env.get("SUPABASE_URL");
      const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
      if (url && key && record.species_id) {
        const r = await fetch(
          `${url}/rest/v1/species?id=eq.${record.species_id}&select=english_name,bangla_name,scientific_name`,
          { headers: { apikey: key, Authorization: `Bearer ${key}` } },
        );
        const rows = await r.json();
        if (Array.isArray(rows) && rows[0]) {
          plantName = rows[0].english_name || rows[0].bangla_name ||
            rows[0].scientific_name || "";
        }
      }
    } catch (e) { console.error("species lookup", String(e)); }
    const res = await fetch(
      `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`,
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${token}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            topic: "new_plants",
            notification: {
              title: "🌿 New plant added",
              body: [plantName, landmark].filter(Boolean).join(" · ") ||
                "A new verified plant was added to the campus map.",
            },
            data: { plant_id: String(record.id ?? ""), type: "new_plant" },
            android: {
              priority: "HIGH",
              notification: { channel_id: "campus_flora" },
            },
          },
        }),
      },
    );
    return Response.json({ ok: res.ok, status: res.status });
  } catch (e) {
    console.error("send-push error", String(e));
    return Response.json({ ok: false, error: String(e) });
  }
});
