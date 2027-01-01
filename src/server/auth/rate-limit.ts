import { HttpError } from "@/server/http/errors";

const WINDOW_MS = 15 * 60 * 1000;
const MAX_ATTEMPTS_PER_WINDOW = 10;

interface Bucket {
  count: number;
  windowStart: number;
}

/**
 * In-memory, per-process, fixed-window rate limiter for login attempts,
 * keyed by account (e.g. `${schoolSlug}:${email}` or `platform:${email}`)
 * so a single attacker can't brute-force one account by spreading
 * requests across IPs/proxies.
 *
 * Known limitation: this is per-process state. It does not share counts
 * across multiple server instances/replicas, and resets on restart. For
 * a single-instance deployment it's a real mitigation; for a
 * multi-instance production deployment it needs replacing with a shared
 * store (e.g. Redis) before it can be relied on -- tracked as a
 * follow-up, not solved here.
 */
const buckets = new Map<string, Bucket>();

export function assertNotRateLimited(key: string): void {
  const now = Date.now();
  const bucket = buckets.get(key);

  if (!bucket || now - bucket.windowStart > WINDOW_MS) {
    buckets.set(key, { count: 1, windowStart: now });
    return;
  }

  bucket.count += 1;
  if (bucket.count > MAX_ATTEMPTS_PER_WINDOW) {
    throw new HttpError(429, "Too Many Requests", "Too many login attempts. Try again later.");
  }
}
