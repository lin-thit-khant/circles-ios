// Pure helpers for talking to APNs. No Deno or Supabase imports, so they can be
// tested with `deno test` or `node --test`.

export type Environment = "sandbox" | "production";
export type Kind = "review" | "reply" | "reminder";

export interface QueuedNotification {
  id: string;
  kind: Kind;
  title: string;
  body: string;
  data: Record<string, unknown>;
}

export function apnsHost(environment: Environment): string {
  return environment === "production" ? "api.push.apple.com" : "api.sandbox.push.apple.com";
}

/** The JSON body APNs delivers. `kind` tells the app which tab to open. */
export function buildPayload(n: QueuedNotification): Record<string, unknown> {
  return {
    aps: { alert: { title: n.title, body: n.body }, sound: "default" },
    kind: n.kind,
    ...n.data,
  };
}

export function jwtHeader(keyId: string): Record<string, string> {
  return { alg: "ES256", kid: keyId };
}

export function jwtClaims(teamId: string, issuedAt: number): Record<string, unknown> {
  return { iss: teamId, iat: issuedAt };
}

function base64url(bytes: Uint8Array): string {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

const encoder = new TextEncoder();
const encodeJSON = (value: unknown) => base64url(encoder.encode(JSON.stringify(value)));

/** Reads a .p8 file's contents (PKCS#8 PEM, or the same with literal "\n"s). */
export async function importP8(pem: string): Promise<CryptoKey> {
  const base64 = pem
    .replace(/\\n/g, "\n")
    .replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
  return await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
}

/** An APNs provider token: an ES256 JWT signed with the team's .p8 key. */
export async function makeProviderToken(
  key: CryptoKey, keyId: string, teamId: string, issuedAt: number,
): Promise<string> {
  const unsigned = `${encodeJSON(jwtHeader(keyId))}.${encodeJSON(jwtClaims(teamId, issuedAt))}`;
  // WebCrypto returns the raw r||s signature, which is what JWS ES256 expects.
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, encoder.encode(unsigned));
  return `${unsigned}.${base64url(new Uint8Array(signature))}`;
}

/** APNs says this token will never work again, so it should be deleted. */
export function isDeadToken(status: number, reason: string | undefined): boolean {
  return status === 410 || (status === 400 && (reason === "BadDeviceToken" || reason === "DeviceTokenNotForTopic"));
}

/** Worth retrying on the next run rather than recording as failed. */
export function isTransient(status: number): boolean {
  return status === 429 || status >= 500;
}
