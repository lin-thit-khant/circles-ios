// Drains the notifications queue and sends each one to the user's devices via
// APNs. Called once a minute by the shipweek-send-push cron job (only when the
// queue has rows). Without the APNS_* secrets it does a dry run and leaves
// everything unsent.

import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  apnsHost, buildPayload, Environment, importP8, isDeadToken, isTransient,
  makeProviderToken, QueuedNotification,
} from "./apns.ts";
import { expiryCutoff } from "./queue.ts";

const BATCH = 100;
const TOKEN_REUSE_MINUTES = 40;

Deno.serve(async (req) => {
  const cronSecret = Deno.env.get("PUSH_CRON_SECRET");
  if (!cronSecret || req.headers.get("Authorization") !== `Bearer ${cronSecret}`) {
    return new Response("unauthorized", { status: 401 });
  }

  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

  // Drop anything queued more than 6 hours ago, in dry runs too: no flood of old
  // pushes when the APNs key is first added, and no endless retries.
  const { data: expired } = await db.from("notifications")
    .update({ error: "expired" })
    .is("sent_at", null).is("error", null)
    .lt("created_at", expiryCutoff(new Date()))
    .select("id");
  if (expired?.length) console.log(`send-push: expired ${expired.length} stale notification(s)`);

  const { data: rows, error } = await db.from("notifications")
    .select("id, user_id, kind, title, body, data")
    .is("sent_at", null).is("error", null)
    .order("created_at").limit(BATCH);
  if (error) return json({ error: error.message }, 500);
  if (!rows?.length) return json({ sent: 0, expired: expired?.length ?? 0 });

  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  const privateKey = Deno.env.get("APNS_PRIVATE_KEY");
  const bundleId = Deno.env.get("APNS_BUNDLE_ID");
  if (!keyId || !teamId || !privateKey || !bundleId) {
    console.log(`send-push dry run: APNS_* secrets not set, leaving ${rows.length} notification(s) unsent`);
    return json({ dryRun: true, pending: rows.length, expired: expired?.length ?? 0 });
  }

  const providerToken = await getProviderToken(db, keyId, teamId, privateKey);
  const userIds = [...new Set(rows.map((r) => r.user_id))];
  const { data: devices } = await db.from("device_tokens")
    .select("token, user_id, environment").in("user_id", userIds);

  let sent = 0;
  for (const row of rows) {
    const mine = (devices ?? []).filter((d) => d.user_id === row.user_id);
    if (!mine.length) {
      await db.from("notifications").update({ error: "no device" }).eq("id", row.id);
      continue;
    }
    let delivered = false, retry = false, lastError = "";
    for (const device of mine) {
      const res = await fetch(`https://${apnsHost(device.environment as Environment)}/3/device/${device.token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${providerToken}`,
          "apns-topic": bundleId,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "content-type": "application/json",
        },
        body: JSON.stringify(buildPayload(row as QueuedNotification)),
      });
      if (res.ok) { delivered = true; continue; }
      const reason = (await res.json().catch(() => ({}))).reason as string | undefined;
      if (isDeadToken(res.status, reason)) {
        await db.from("device_tokens").delete().eq("token", device.token);
      } else if (isTransient(res.status)) {
        retry = true;
      }
      lastError = `${res.status} ${reason ?? ""}`.trim();
    }
    if (delivered) {
      sent++;
      await db.from("notifications").update({ sent_at: new Date().toISOString() }).eq("id", row.id);
    } else if (!retry) {
      await db.from("notifications").update({ error: lastError || "no valid device" }).eq("id", row.id);
    }
  }
  return json({ sent, processed: rows.length, expired: expired?.length ?? 0 });
});

// deno-lint-ignore no-explicit-any
async function getProviderToken(db: any, keyId: string, teamId: string, privateKey: string): Promise<string> {
  const { data } = await db.from("apns_provider_token").select("token, issued_at").maybeSingle();
  if (data && Date.now() - new Date(data.issued_at).getTime() < TOKEN_REUSE_MINUTES * 60_000) return data.token;
  const issuedAt = Math.floor(Date.now() / 1000);
  const token = await makeProviderToken(await importP8(privateKey), keyId, teamId, issuedAt);
  await db.from("apns_provider_token")
    .upsert({ id: 1, token, issued_at: new Date(issuedAt * 1000).toISOString() });
  return token;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}
