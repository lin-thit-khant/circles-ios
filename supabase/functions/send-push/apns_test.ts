// Runs with `deno test supabase/functions/send-push` or
// `node --test supabase/functions/send-push/apns_test.ts` (Node 22.6+).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  apnsHost, buildPayload, importP8, isDeadToken, isTransient, jwtClaims, jwtHeader, makeProviderToken,
} from "./apns.ts";

const decode = (part: string) =>
  JSON.parse(atob(part.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (part.length % 4)) % 4)));

test("hosts follow the token's environment", () => {
  assert.equal(apnsHost("sandbox"), "api.sandbox.push.apple.com");
  assert.equal(apnsHost("production"), "api.push.apple.com");
});

test("payload carries the alert and the kind", () => {
  const p = buildPayload({ id: "1", kind: "reply", title: "You got a reply", body: "Ben replied.", data: { update_id: "u1" } });
  assert.deepEqual(p, {
    aps: { alert: { title: "You got a reply", body: "Ben replied." }, sound: "default" },
    kind: "reply",
    update_id: "u1",
  });
});

test("JWT header and claims match what APNs expects", () => {
  assert.deepEqual(jwtHeader("ABC123DEFG"), { alg: "ES256", kid: "ABC123DEFG" });
  assert.deepEqual(jwtClaims("TEAM123456", 1700000000), { iss: "TEAM123456", iat: 1700000000 });
});

test("provider token is a verifiable ES256 JWT", async () => {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const der = new Uint8Array(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
  let bin = ""; for (const b of der) bin += String.fromCharCode(b);
  const pem = `-----BEGIN PRIVATE KEY-----\n${btoa(bin)}\n-----END PRIVATE KEY-----`;

  const token = await makeProviderToken(await importP8(pem), "KEYID12345", "TEAMID1234", 1700000000);
  const [h, c, s] = token.split(".");
  assert.deepEqual(decode(h), { alg: "ES256", kid: "KEYID12345" });
  assert.deepEqual(decode(c), { iss: "TEAMID1234", iat: 1700000000 });

  const sig = Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/") + "=".repeat((4 - (s.length % 4)) % 4)), (ch) => ch.charCodeAt(0));
  assert.equal(sig.length, 64, "raw r||s signature");
  const ok = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, pair.publicKey, sig, new TextEncoder().encode(`${h}.${c}`));
  assert.ok(ok);

  // A key pasted with literal \n (how some secret stores keep it) also works.
  await importP8(pem.replace(/\n/g, "\\n"));
});

test("dead and transient responses", () => {
  assert.ok(isDeadToken(410, "Unregistered"));
  assert.ok(isDeadToken(400, "BadDeviceToken"));
  assert.ok(!isDeadToken(403, "InvalidProviderToken"));
  assert.ok(isTransient(503) && isTransient(429) && !isTransient(400));
});
