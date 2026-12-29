// send-push: takes unsent notices from the outbox and sends them to players' iPhones.
//
// DRAFT. NOT DEPLOYED. UNTESTED AGAINST APPLE AND AGAINST A REAL SUPABASE PROJECT.
// Only apns.ts is tested, against a fake Apple (tests/apns.test.mjs). This file has never run.
//
// Meant to run once a minute from Supabase Cron (setup in README.md). Needs a paid Apple Developer
// account and an APNs key. Secrets are set in the Supabase dashboard, never in this repo:
//   APNS_KEY_P8, APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC (the bundle id)

import { createClient } from "npm:@supabase/supabase-js@2";
import { type ApnsConfig, deliver } from "./apns.ts";

function required(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`Missing secret ${name}`);
  return value;
}

// Supabase provides the project's secret keys as JSON: {"name": "sb_secret_..."}.
// https://supabase.com/docs/guides/api/api-keys
const secretKeys = Object.values(JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}")) as string[];

function sameString(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let different = 0;
  for (let i = 0; i < a.length; i++) different |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return different === 0;
}

Deno.serve(async (request) => {
  // Only our own scheduled job may trigger this; it sends the project's secret key.
  const key = request.headers.get("apikey") ?? "";
  if (!secretKeys.some((secret) => sameString(secret, key))) return new Response("Forbidden", { status: 403 });

  const config: ApnsConfig = {
    keyP8: required("APNS_KEY_P8"),
    keyId: required("APNS_KEY_ID"),
    teamId: required("APNS_TEAM_ID"),
    topic: required("APNS_TOPIC"),
  };
  const db = createClient(required("SUPABASE_URL"), secretKeys[0], { auth: { persistSession: false } });

  const { data: notices, error } = await db.rpc("claim_notifications", { p_limit: 100 });
  if (error) return Response.json({ error: error.message }, { status: 500 });

  let sent = 0;
  for (const notice of notices ?? []) {
    const outcome = await deliver(notice, config);
    const { error: saveError } = await db.rpc("finish_notification", {
      p_id: notice.id,
      p_error: outcome.error,
      p_dead_tokens: outcome.deadTokens,
    });
    if (saveError) console.error("finish_notification", notice.id, saveError.message);
    if (outcome.error) console.error("not sent", notice.id, outcome.error);
    else sent++;
  }
  return Response.json({ claimed: notices?.length ?? 0, sent });
});
