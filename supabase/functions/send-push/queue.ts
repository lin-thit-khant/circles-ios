// Queue rules for send-push. No Deno or Supabase imports, so they can be tested
// with `deno test` or `node --test`.

/** Queued pushes older than this are dropped rather than sent late. */
export const EXPIRE_AFTER_HOURS = 6;

/** Rows created before this moment are expired. */
export function expiryCutoff(now: Date, hours = EXPIRE_AFTER_HOURS): string {
  return new Date(now.getTime() - hours * 3_600_000).toISOString();
}

export function isExpired(createdAt: string, now: Date, hours = EXPIRE_AFTER_HOURS): boolean {
  return new Date(createdAt).getTime() < now.getTime() - hours * 3_600_000;
}
