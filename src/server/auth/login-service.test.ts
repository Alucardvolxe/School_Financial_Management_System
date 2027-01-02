import { randomUUID } from "node:crypto";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { prisma } from "@/server/prisma";
import { adminPrisma } from "@/server/test-helpers/admin-prisma";
import { getTenantPrisma, withTenantContext } from "@/server/tenant-context";
import { HttpError } from "@/server/http/errors";
import { hashPassword } from "@/server/auth/password";
import { loginPlatformUser, loginSchoolUser } from "@/server/auth/login-service";

const PASSWORD = "correct horse battery staple";

describe("loginSchoolUser", () => {
  const slug = `test-school-${randomUUID()}`;
  const email = "teacher@example.com";
  let schoolId: string;

  beforeAll(async () => {
    const passwordHash = await hashPassword(PASSWORD);
    const school = await prisma.school.create({
      data: { name: "Test School", slug, status: "ACTIVE", countryCode: "GH" },
    });
    schoolId = school.id;

    await withTenantContext(schoolId, () =>
      getTenantPrisma().user.create({
        data: { schoolId, email, passwordHash, fullName: "Test Teacher", status: "ACTIVE" },
      }),
    );
  });

  afterAll(async () => {
    await withTenantContext(schoolId, () =>
      getTenantPrisma().user.deleteMany({ where: { schoolId } }),
    );
    // app_role has no DELETE grant on schools (soft-lifecycled, never hard-deleted
    // by ordinary app traffic) -- adminPrisma only.
    await adminPrisma.school.delete({ where: { id: schoolId } });
  });

  it("issues a session token for correct slug/email/password", async () => {
    const token = await loginSchoolUser(slug, email, PASSWORD);
    expect(typeof token).toBe("string");
  });

  it("rejects a wrong password with the generic invalid-credentials error", async () => {
    await expect(loginSchoolUser(slug, email, "wrong password")).rejects.toMatchObject({
      statusCode: 401,
    });
  });

  it("rejects an unknown email with the same generic error (doesn't leak existence)", async () => {
    let unknownEmailError: unknown;
    let wrongPasswordError: unknown;
    try {
      await loginSchoolUser(slug, "nobody@example.com", PASSWORD);
    } catch (error) {
      unknownEmailError = error;
    }
    try {
      await loginSchoolUser(slug, email, "wrong password");
    } catch (error) {
      wrongPasswordError = error;
    }

    expect(unknownEmailError).toBeInstanceOf(HttpError);
    expect(wrongPasswordError).toBeInstanceOf(HttpError);
    expect((unknownEmailError as HttpError).message).toBe((wrongPasswordError as HttpError).message);
    expect((unknownEmailError as HttpError).statusCode).toBe((wrongPasswordError as HttpError).statusCode);
  });

  it("rejects an unknown school slug with the same generic error", async () => {
    await expect(loginSchoolUser("no-such-school", email, PASSWORD)).rejects.toMatchObject({
      statusCode: 401,
    });
  });

  it("rejects login for a non-ACTIVE school even with correct credentials", async () => {
    await prisma.school.update({ where: { id: schoolId }, data: { status: "SUSPENDED" } });
    try {
      await expect(loginSchoolUser(slug, email, PASSWORD)).rejects.toMatchObject({ statusCode: 401 });
    } finally {
      await prisma.school.update({ where: { id: schoolId }, data: { status: "ACTIVE" } });
    }
  });

  it("rejects login for a non-ACTIVE user even with correct credentials", async () => {
    await withTenantContext(schoolId, () =>
      getTenantPrisma().user.update({
        where: { schoolId_email: { schoolId, email } },
        data: { status: "SUSPENDED" },
      }),
    );
    try {
      await expect(loginSchoolUser(slug, email, PASSWORD)).rejects.toMatchObject({ statusCode: 401 });
    } finally {
      await withTenantContext(schoolId, () =>
        getTenantPrisma().user.update({
          where: { schoolId_email: { schoolId, email } },
          data: { status: "ACTIVE" },
        }),
      );
    }
  });
});

describe("loginPlatformUser", () => {
  const email = `platform-${randomUUID()}@example.com`;
  let platformUserId: string;

  beforeAll(async () => {
    const passwordHash = await hashPassword(PASSWORD);
    const platformUser = await prisma.platformUser.create({
      data: { email, passwordHash, fullName: "Test Support", status: "ACTIVE" },
    });
    platformUserId = platformUser.id;
  });

  afterAll(async () => {
    await adminPrisma.platformUser.delete({ where: { id: platformUserId } });
  });

  it("issues a session token for correct email/password", async () => {
    const token = await loginPlatformUser(email, PASSWORD);
    expect(typeof token).toBe("string");
  });

  it("rejects a wrong password", async () => {
    await expect(loginPlatformUser(email, "wrong password")).rejects.toMatchObject({ statusCode: 401 });
  });
});

afterAll(async () => {
  await prisma.$disconnect();
  await adminPrisma.$disconnect();
});
