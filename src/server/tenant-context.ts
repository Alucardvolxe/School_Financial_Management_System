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
 */
export async function withTenantContext<T>(
  schoolId: string | null,
  fn: () => Promise<T>,
): Promise<T> {
  return prisma.$transaction(async (tx) => {
    if (schoolId !== null) {
      await tx.$executeRaw`SELECT set_config('app.current_school_id', ${schoolId}, true)`;
    }
    return tenantContextStorage.run(tx, fn);
  });
}

/**
 * The tenant-scoped Prisma client for the current request. Repositories
 * touching school-owned tables must use this instead of importing
 * `prisma` directly, or their queries run with no
 * `app.current_school_id` set and RLS denies every row.
 *
 * Falls back to the ambient singleton when called outside
 * `withTenantContext` (e.g. platform-wide queries against tables that
 * have no RLS at all, like `ServicePlans` -- see
 * `docs/architecture/api-conventions.md`).
 */
export function getTenantPrisma(): TenantClient | typeof prisma {
  return tenantContextStorage.getStore() ?? prisma;
}
