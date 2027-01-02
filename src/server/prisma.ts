import { PrismaClient } from "@prisma/client";

/**
 * Single shared PrismaClient for the whole app. In dev, Next.js's hot
 * reload re-evaluates modules on every change — without caching the
 * instance on `globalThis`, each reload would create a new PrismaClient
 * and a new connection pool, eventually exhausting the database's
 * connection limit. Production doesn't hot-reload, so this is a no-op
 * there beyond the usual singleton behavior.
 *
 * Does NOT set `app.current_school_id` for RLS — that's a per-request
 * concern (see issue #12), not something a module-level singleton can do.
 *
 * Connects as APP_DATABASE_URL (app_role), not DATABASE_URL (the
 * privileged/bootstrap role the Prisma CLI uses for migrations). Postgres
 * superusers bypass RLS unconditionally, so if this ever silently fell
 * back to DATABASE_URL, every RLS policy in the schema would become
 * unenforced for the whole app without any error — fail loudly instead.
 */
const globalForPrisma = globalThis as unknown as { prisma?: PrismaClient };

function requireAppDatabaseUrl(): string {
  const url = process.env.APP_DATABASE_URL;
  if (!url) {
    throw new Error(
      "APP_DATABASE_URL is not set. The app must connect as the restricted app_role, " +
        "not DATABASE_URL (which the Prisma CLI uses for migrations and is typically a " +
        "superuser that bypasses RLS entirely).",
    );
  }
  return url;
}

export const prisma = globalForPrisma.prisma ?? new PrismaClient({ datasourceUrl: requireAppDatabaseUrl() });

if (process.env.NODE_ENV !== "production") {
  globalForPrisma.prisma = prisma;
}
