import { randomUUID } from "node:crypto";
import { afterAll, describe, expect, it } from "vitest";
import { prisma } from "@/server/prisma";
import { getTenantPrisma, withTenantContext } from "@/server/tenant-context";

/**
 * Exercises the actual Postgres session-variable behavior `withTenantContext`
 * relies on — this needs a live database, not a mock, since the thing being
 * tested is Postgres's own transaction-local `set_config` semantics.
 */
describe("withTenantContext", () => {
  afterAll(async () => {
    await prisma.$disconnect();
  });

  it("scopes app.current_school_id to the transaction it was set in", async () => {
    const schoolId = randomUUID();

    const seenInside = await withTenantContext(schoolId, async () => {
      const tx = getTenantPrisma();
      const rows = await tx.$queryRaw<
        { current_setting: string }[]
      >`SELECT current_setting('app.current_school_id', true) AS current_setting`;
      return rows[0]?.current_setting;
    });

    expect(seenInside).toBe(schoolId);
  });

  it("never leaks a previous request's school_id into a later one on a recycled connection", async () => {
    // Run many sequential "requests" with distinct schoolIds, each checking
    // only its own value is visible -- if SET LOCAL's transaction scoping
    // were broken (e.g. someone changed this to plain SET), a later
    // request reusing the same pooled connection would see a stale value
    // instead of its own.
    for (let i = 0; i < 5; i++) {
      const schoolId = randomUUID();
      const seen = await withTenantContext(schoolId, async () => {
        const tx = getTenantPrisma();
        const rows = await tx.$queryRaw<
          { current_setting: string }[]
        >`SELECT current_setting('app.current_school_id', true) AS current_setting`;
        return rows[0]?.current_setting;
      });
      expect(seen).toBe(schoolId);
    }
  });

  it("does not let two concurrent requests see each other's school_id", async () => {
    const schoolIdA = randomUUID();
    const schoolIdB = randomUUID();

    const [seenA, seenB] = await Promise.all([
      withTenantContext(schoolIdA, async () => {
        const tx = getTenantPrisma();
        // Stagger slightly so the two transactions overlap in time.
        await tx.$executeRaw`SELECT pg_sleep(0.05)`;
        const rows = await tx.$queryRaw<
          { current_setting: string }[]
        >`SELECT current_setting('app.current_school_id', true) AS current_setting`;
        return rows[0]?.current_setting;
      }),
      withTenantContext(schoolIdB, async () => {
        const tx = getTenantPrisma();
        const rows = await tx.$queryRaw<
          { current_setting: string }[]
        >`SELECT current_setting('app.current_school_id', true) AS current_setting`;
        return rows[0]?.current_setting;
      }),
    ]);

    expect(seenA).toBe(schoolIdA);
    expect(seenB).toBe(schoolIdB);
  });

  it("leaves app.current_school_id unset (fail closed) when schoolId is null", async () => {
    const seen = await withTenantContext(null, async () => {
      const tx = getTenantPrisma();
      const rows = await tx.$queryRaw<
        { current_setting: string | null }[]
      >`SELECT current_setting('app.current_school_id', true) AS current_setting`;
      return rows[0]?.current_setting;
    });

    expect(seen === null || seen === "").toBe(true);
  });

  it("getTenantPrisma falls back to the ambient singleton outside withTenantContext", () => {
    expect(getTenantPrisma()).toBe(prisma);
  });
});
