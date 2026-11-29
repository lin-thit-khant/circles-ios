// Runs with `deno test supabase/functions/send-push` or `node --test`.
import { test } from "node:test";
import assert from "node:assert/strict";
import { expiryCutoff, isExpired } from "./queue.ts";

const now = new Date("2026-11-29T12:00:00Z");

test("cutoff is 6 hours before now", () => {
  assert.equal(expiryCutoff(now), "2026-11-29T06:00:00.000Z");
});

test("rows older than 6 hours expire, newer ones don't", () => {
  assert.ok(isExpired("2026-11-29T05:59:59Z", now));
  assert.ok(!isExpired("2026-11-29T06:00:00Z", now));
  assert.ok(!isExpired("2026-11-29T11:59:00Z", now));
  assert.ok(isExpired("2026-11-01T12:00:00Z", now), "weeks of dry runs");
});
