import { PrismaClient } from "@prisma/client";

/**
 * Test-fixture-only Prisma client, connected as the database's privileged
 * bootstrap role (via DATABASE_URL) rather than the app's own restricted
 * runtime role (app_role, via APP_DATABASE_URL -- see src/server/prisma.ts).
 *
 * app_role intentionally has read-only or no-delete access to several
 * tables (roles, permissions, role_permissions are SELECT-only; schools,
 * platform_users, and the other platform identity tables have no DELETE
 * grant -- see prisma/migrations/00000000000001_raw_sql_constraints_rls).
 * Tests still need to seed and tear down rows in those tables, so they use
 * this client for fixture setup/teardown while exercising the real
 * app_role-restricted client for whatever behavior is actually under test.
 *
 * Cached on `globalThis` outside production, same as src/server/prisma.ts:
 * avoids a fresh connection pool per test file/hot-reload instead of
 * reusing one, while still letting a production-like process (which
 * never hot-reloads) get its own instance rather than sharing state.
 *
 * Never import this outside test files.
 */
const globalForAdminPrisma = globalThis as unknown as { adminPrisma?: PrismaClient };

export const adminPrisma =
  globalForAdminPrisma.adminPrisma ?? new PrismaClient({ datasourceUrl: process.env.DATABASE_URL });

if (process.env.NODE_ENV !== "production") {
  globalForAdminPrisma.adminPrisma = adminPrisma;
}
