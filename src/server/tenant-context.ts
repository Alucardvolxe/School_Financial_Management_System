import { AsyncLocalStorage } from "node:async_hooks";
import type { Prisma } from "@prisma/client";
import { prisma } from "@/server/prisma";

type TenantClient = Prisma.TransactionClient;

/**
 * Holds the current request's tenant-scoped Prisma transaction client, so
 * repository code can reach it without `schoolId`/`tx` being threaded
 * through every function signature by hand.
 */
const tenantContextStorage = new AsyncLocalStorage<TenantClient>();

/**
 * Runs `fn` inside a single Postgres transaction with
 * `app.current_school_id` set for its duration (via `set_config(...,
 * true)`, i.e. `SET LOCAL`), which every RLS policy in
 * `00000000000001_raw_sql_constraints_rls` keys off.
 *
 * Why a transaction, specifically: `SET LOCAL`/`set_config(..., true)`
 * only takes effect for the remainder of the *current* transaction. Call
 * it outside an explicit transaction and Postgres wraps it in its own
 * implicit single-statement transaction, so the value is gone again
 * before the next query runs -- current_setting then reads NULL, and RLS
 * fails closed (denies everything) rather than leaking anything, but the
 * feature silently stops working. Postgres itself guarantees the setting
 * can never leak forward to a later transaction on a recycled pooled
 * connection, local-to-transaction is exactly what `SET LOCAL` means --
 * the danger this function exists to avoid is a plain `SET` (session-
 * scoped), which *would* leak across pooled connections. Never use `SET`
 * for this.
 *
 * `schoolId === null` is the explicit "no tenant" case (platform-side
 * requests): nothing is set, so `current_setting('app.current_school_id',
 * true)` reads NULL inside `fn`, and every tenant-scoped table's RLS
 * policy denies all rows -- the fail-closed default, not a special case
 * that needs its own handling.
 *
 * Known tradeoff: `fn` runs inside one interactive transaction for its
 * whole duration, which pins a single connection out of Prisma's pool for
 * that long -- so peak concurrent tenant requests is capped at the pool
 * size, and any handler slow enough to blow past `timeout` below (a
 * sluggish external call, a long chain of sequential queries) fails with
 * a transaction-timeout error even though no individual query was slow.
 * This is the standard tradeoff for doing RLS tenant-scoping via
 * transaction-local `SET LOCAL` in Prisma; if it becomes a real
 * bottleneck (handlers routinely doing slow non-DB work, or needing more
 * concurrency than the pool allows), the fix is restructuring to scope a
 * transaction per query instead of per request -- tracked as a follow-up,
 * not solved here. For now: keep handlers wrapped in `withTenantRequest`
 * fast and DB-only, and size `DATABASE_URL`'s connection pool for actual
 * expected concurrent request volume.
 */
export async function withTenantContext<T>(
  schoolId: string | null,
  fn: () => Promise<T>,
): Promise<T> {
  return prisma.$transaction(
    async (tx) => {
      if (schoolId !== null) {
        await tx.$executeRaw`SELECT set_config('app.current_school_id', ${schoolId}, true)`;
      }
      return tenantContextStorage.run(tx, fn);
    },
    // Longer than Prisma's 5s default: a whole request's worth of work,
    // not a single query, runs inside this transaction.
    { timeout: 15_000, maxWait: 5_000 },
  );
}

/**
 * The tenant-scoped Prisma client for the current request. Repositories
 * touching school-owned tables must use this instead of importing
 * `prisma` directly, or their queries run with no
 * `app.current_school_id` set and RLS denies every row.
 *
 * Falls back to the ambient singleton when called outside
 * `withTenantContext`, logging a warning when it does. That fallback is
 * intentional for platform-wide queries against tables that have no RLS
 * at all (like `ServicePlans` -- see `docs/architecture/api-conventions.md`),
 * which should go through `prisma` directly instead of this function in
 * the first place -- the warning exists to catch the other case, where a
 * school-owned-table repository is called from a route that was wrongly
 * wrapped in `withErrorHandling` instead of `withTenantRequest`: that
 * query would otherwise run with no `app.current_school_id` set and RLS
 * would silently return zero rows, with nothing pointing at why.
 */
export function getTenantPrisma(): TenantClient | typeof prisma {
  const store = tenantContextStorage.getStore();
  if (!store) {
    console.warn(
      "getTenantPrisma() called outside withTenantContext -- falling back to the ambient " +
        "singleton. If this is a school-owned table, the route is missing withTenantRequest; " +
        "if it's genuinely platform-global, call `prisma` directly instead of getTenantPrisma().",
    );
  }
  return store ?? prisma;
}
