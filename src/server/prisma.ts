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
 */
const globalForPrisma = globalThis as unknown as { prisma?: PrismaClient };

export const prisma = globalForPrisma.prisma ?? new PrismaClient();

if (process.env.NODE_ENV !== "production") {
  globalForPrisma.prisma = prisma;
}
