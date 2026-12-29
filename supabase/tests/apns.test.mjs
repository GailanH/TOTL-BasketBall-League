// The push sender against a fake Apple. Proves the request is built the way Apple documents it,
// not that Apple accepts it.
import test from "node:test";
import assert from "node:assert/strict";
import { buildRequest, cachedProviderToken, deliver, providerToken } from "../functions/send-push/apns.ts";

// A throwaway key made for this run.
const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
const der = Buffer.from(await crypto.subtle.exportKey("pkcs8", pair.privateKey)).toString("base64");
const config = {
  keyP8: ["-----BEGIN PRIVATE KEY-----", ...der.match(/.{1,64}/g), "-----END PRIVATE KEY-----", ""].join("\n"),
  keyId: "TESTKEY123", teamId: "TESTTEAM12", topic: "com.example.totl",
};
const night = "8f14e45f-ceea-467f-a8a1-000000000002";
const notice = {
  id: "8f14e45f-ceea-467f-a8a1-000000000001", kind: "waitlist_promoted", game_night_id: night,
  title: "You're in!", body: "A spot opened up", payload: { kind: "waitlist_promoted", game_night_id: night },
  expires_at: "2027-01-05T20:00:00Z",
};
const phone = (token, environment = "production") => ({ token, environment });
const apple = (status, reason) => async () => new Response(reason ? JSON.stringify({ reason }) : "", { status });

test("the provider token is a valid ES256 signature with Apple's fields", async () => {
  const [header, claims, signature] = (await providerToken(config, 1_800_000_000_000)).split(".");
  assert.deepEqual(JSON.parse(Buffer.from(header, "base64url")), { alg: "ES256", kid: "TESTKEY123" });
  assert.deepEqual(JSON.parse(Buffer.from(claims, "base64url")), { iss: "TESTTEAM12", iat: 1_800_000_000 });
  assert.ok(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey,
    Buffer.from(signature, "base64url"), Buffer.from(`${header}.${claims}`)));
});

test("a key pasted with \\n instead of line breaks still works", async () => {
  assert.ok(await providerToken({ ...config, keyP8: config.keyP8.replaceAll("\n", "\\n") }));
});

test("the token is reused for 20+ minutes and replaced within the hour", async () => {
  const t0 = 1_800_000_000_000, first = await cachedProviderToken(config, t0);
  assert.equal(await cachedProviderToken(config, t0 + 25 * 60_000), first);
  assert.notEqual(await cachedProviderToken(config, t0 + 45 * 60_000), first);
});

test("the request goes to the right server with Apple's headers and limits", () => {
  const { url, init } = buildRequest(notice, phone("ab12"), "com.example.totl", "TOKEN");
  assert.equal(url, "https://api.push.apple.com/3/device/ab12");
  assert.equal(new URL(buildRequest(notice, phone("ab12", "sandbox"), "x", "T").url).host, "api.sandbox.push.apple.com");
  assert.equal(init.headers.authorization, "bearer TOKEN");
  assert.equal(init.headers["apns-topic"], "com.example.totl");
  assert.equal(init.headers["apns-push-type"], "alert");
  assert.equal(init.headers["apns-expiration"], String(Date.UTC(2027, 0, 5, 20) / 1000));
  assert.ok(Buffer.byteLength(init.headers["apns-collapse-id"]) <= 64);
  assert.ok(Buffer.byteLength(init.body) <= 4096);
  const body = JSON.parse(init.body);
  assert.deepEqual(body.aps.alert, { title: "You're in!", body: "A spot opened up" });
  assert.equal(body.game_night_id, night);
});

test("what gets recorded for each kind of answer", async () => {
  const to = (...tokens) => ({ ...notice, devices: tokens.map((t) => phone(t)) });
  assert.deepEqual(await deliver(to("aa"), config, apple(200)), { error: null, deadTokens: [] });
  assert.deepEqual(await deliver(to("aa"), config, apple(410, "Unregistered")), { error: null, deadTokens: ["aa"] });
  assert.deepEqual(await deliver(to("aa"), config, apple(400, "BadDeviceToken")), { error: null, deadTokens: ["aa"] });
  assert.deepEqual(await deliver(to("aa"), config, apple(503, "ServiceUnavailable")), { error: "503 ServiceUnavailable", deadTokens: [] });
  assert.deepEqual(await deliver(to(), config, apple(200)), { error: null, deadTokens: [] });
  assert.match((await deliver(to("aa"), config, async () => { throw new Error("offline"); })).error, /offline/);
  const mixed = async (url) => new Response("{}", { status: String(url).endsWith("bb") ? 503 : 200 });
  assert.equal((await deliver(to("aa", "bb"), config, mixed)).error, null, "one phone got it, so no repeat");
});
