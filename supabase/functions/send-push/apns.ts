// Building and sending one APNs request. No Deno or Supabase imports, so the tests can run it in
// Node with a fake Apple. DRAFT: never run against Apple's real servers.
//
// Apple's rules this follows:
//   https://developer.apple.com/documentation/usernotifications/establishing-a-token-based-connection-to-apns
//   https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns

export interface ApnsConfig {
  keyP8: string; // contents of the AuthKey_XXXX.p8 file
  keyId: string; // 10 characters
  teamId: string; // 10 characters
  topic: string; // the app's bundle id
}

export interface Device {
  token: string;
  environment: "sandbox" | "production";
}

export interface Notice {
  id: string;
  kind: string;
  game_night_id: string | null;
  title: string;
  body: string;
  payload: Record<string, unknown>;
  expires_at: string;
}

export type Result = { status: "sent" } | { status: "dead" } | { status: "error"; reason: string };

const base64url = (data: Uint8Array | string): string => {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : data;
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};

/** Signs Apple's provider token (ES256). */
export async function providerToken(config: ApnsConfig, now = Date.now()): Promise<string> {
  const der = Uint8Array.from(atob(config.keyP8.replace(/-----[^-]+-----|\s|\\n/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const unsigned = `${base64url(JSON.stringify({ alg: "ES256", kid: config.keyId }))}.${
    base64url(JSON.stringify({ iss: config.teamId, iat: Math.floor(now / 1000) }))
  }`;
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned));
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

let cached: { token: string; madeAt: number; keyId: string } | undefined;
/** Apple wants a token reused for at least 20 minutes and replaced within 60. */
export async function cachedProviderToken(config: ApnsConfig, now = Date.now()): Promise<string> {
  if (!cached || cached.keyId !== config.keyId || now - cached.madeAt > 40 * 60_000) {
    cached = { token: await providerToken(config, now), madeAt: now, keyId: config.keyId };
  }
  return cached.token;
}

export function buildRequest(notice: Notice, device: Device, topic: string, token: string): { url: string; init: RequestInit } {
  const host = device.environment === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
  return {
    url: `https://${host}/3/device/${device.token}`,
    init: {
      method: "POST",
      headers: {
        authorization: `bearer ${token}`,
        "apns-topic": topic,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "apns-id": notice.id,
        "apns-expiration": String(Math.floor(Date.parse(notice.expires_at) / 1000)),
        // A newer notice of the same kind about the same night replaces the older one on screen.
        // At most 64 bytes, so the kind is shortened and the id loses its dashes.
        "apns-collapse-id": `${notice.kind.slice(0, 20)}:${(notice.game_night_id ?? notice.id).replace(/-/g, "")}`,
        "content-type": "application/json",
      },
      body: JSON.stringify({
        ...notice.payload, // game_night_id: the app opens that night when the notice is tapped
        aps: { alert: { title: notice.title, body: notice.body }, sound: "default" },
      }),
    },
  };
}

export async function send(notice: Notice, device: Device, config: ApnsConfig, fetcher: typeof fetch = fetch): Promise<Result> {
  try {
    const { url, init } = buildRequest(notice, device, config.topic, await cachedProviderToken(config));
    const response = await fetcher(url, init);
    if (response.ok) return { status: "sent" };
    const reason = (await response.json().catch(() => ({})))?.reason ?? "unknown";
    // The app was deleted, or this token was never valid here: forget the phone.
    if (response.status === 410 || reason === "BadDeviceToken") return { status: "dead" };
    return { status: "error", reason: `${response.status} ${reason}` };
  } catch (error) {
    return { status: "error", reason: String(error) };
  }
}

/** Sends one notice to all of a player's phones and says how to record it in the outbox. */
export async function deliver(
  notice: Notice & { devices: Device[] },
  config: ApnsConfig,
  fetcher: typeof fetch = fetch,
): Promise<{ error: string | null; deadTokens: string[] }> {
  const results = await Promise.all(notice.devices.map((device) => send(notice, device, config, fetcher)));
  const errors = results.flatMap((r) => (r.status === "error" ? [r.reason] : []));
  return {
    // Done if any phone got it, or there was no phone to send to. Retry only if none got it.
    error: errors.length > 0 && !results.some((r) => r.status === "sent") ? errors.join("; ") : null,
    deadTokens: notice.devices.filter((_, i) => results[i].status === "dead").map((d) => d.token),
  };
}
