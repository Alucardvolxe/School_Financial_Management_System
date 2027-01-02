import { randomUUID } from "node:crypto";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { prisma } from "@/server/prisma";
import { adminPrisma } from "@/server/test-helpers/admin-prisma";
import { withTenantContext, getTenantPrisma } from "@/server/tenant-context";
import { platformUserHasPermission, schoolUserHasPermission } from "@/server/auth/authorization";

describe("schoolUserHasPermission", () => {
  const slug = `test-school-${randomUUID()}`;
  const grantedKey = `test.permission.${randomUUID()}`;
  const ungrantedKey = `test.permission.${randomUUID()}`;
  let schoolId: string;
  let roleId: string;
  let permissionId: string;
  let userWithRoleId: string;
  let userWithoutRoleId: string;

  beforeAll(async () => {
    const school = await prisma.school.create({
      data: { name: "Test School", slug, status: "ACTIVE", countryCode: "GH" },
    });
    schoolId = school.id;

    // roles/permissions/role_permissions are SELECT-only for app_role (seeded
    // out of band, not written by ordinary app traffic) -- use adminPrisma.
    const role = await adminPrisma.role.create({ data: { name: `TEST_ROLE_${randomUUID()}` } });
    roleId = role.id;
    const permission = await adminPrisma.permission.create({
      data: { key: grantedKey, description: "A permission granted to the test role." },
    });
    permissionId = permission.id;
    await adminPrisma.rolePermission.create({ data: { roleId: role.id, permissionId: permission.id } });

    await withTenantContext(schoolId, async () => {
      const tx = getTenantPrisma();
      const withRole = await tx.user.create({
        data: { schoolId, fullName: "Has Role", status: "ACTIVE" },
      });
      userWithRoleId = withRole.id;
      await tx.userRole.create({ data: { schoolId, userId: withRole.id, roleId: role.id } });

      const withoutRole = await tx.user.create({
        data: { schoolId, fullName: "No Role", status: "ACTIVE" },
      });
      userWithoutRoleId = withoutRole.id;
    });
  });

  afterAll(async () => {
    await withTenantContext(schoolId, async () => {
      const tx = getTenantPrisma();
      await tx.userRole.deleteMany({ where: { schoolId } });
      await tx.user.deleteMany({ where: { schoolId } });
    });
    // Delete by exact id, not a shared "TEST_ROLE_"/key-prefix filter -- other
    // test files create rows in these same global tables concurrently, and a
    // prefix-based deleteMany here could hit a row another file still needs.
    await adminPrisma.rolePermission.deleteMany({ where: { roleId } });
    await adminPrisma.role.delete({ where: { id: roleId } });
    await adminPrisma.permission.delete({ where: { id: permissionId } });
    await adminPrisma.school.delete({ where: { id: schoolId } });
    await prisma.$disconnect();
    await adminPrisma.$disconnect();
  });

  it("returns true when the user's role grants the permission", async () => {
    const result = await withTenantContext(schoolId, () =>
      schoolUserHasPermission(userWithRoleId, grantedKey),
    );
    expect(result).toBe(true);
  });

  it("returns false for a permission the user's role doesn't grant", async () => {
    const result = await withTenantContext(schoolId, () =>
      schoolUserHasPermission(userWithRoleId, ungrantedKey),
    );
    expect(result).toBe(false);
  });

  it("returns false for a user with no roles assigned", async () => {
    const result = await withTenantContext(schoolId, () =>
      schoolUserHasPermission(userWithoutRoleId, grantedKey),
    );
    expect(result).toBe(false);
  });
});

describe("platformUserHasPermission", () => {
  const grantedKey = `test.platform-permission.${randomUUID()}`;
  let platformUserId: string;
  let roleId: string;
  let permissionId: string;

  beforeAll(async () => {
    const platformUser = await prisma.platformUser.create({
      data: { email: `platform-${randomUUID()}@example.com`, fullName: "Platform User", status: "ACTIVE" },
    });
    platformUserId = platformUser.id;

    const role = await prisma.platformRole.create({ data: { name: `TEST_PLATFORM_ROLE_${randomUUID()}` } });
    roleId = role.id;
    const permission = await prisma.platformPermission.create({
      data: { key: grantedKey, description: "A platform permission granted to the test role." },
    });
    permissionId = permission.id;
    await prisma.platformRolePermission.create({
      data: { platformRoleId: role.id, platformPermissionId: permission.id },
    });
    await prisma.platformUserRole.create({ data: { platformUserId, platformRoleId: role.id } });
  });

  afterAll(async () => {
    // app_role has no DELETE grant on any platform identity table
    // (soft-lifecycled via status in ordinary app traffic) -- adminPrisma only.
    await adminPrisma.platformUserRole.deleteMany({ where: { platformUserId } });
    await adminPrisma.platformRolePermission.deleteMany({ where: { platformRoleId: roleId } });
    await adminPrisma.platformPermission.delete({ where: { id: permissionId } });
    await adminPrisma.platformRole.delete({ where: { id: roleId } });
    await adminPrisma.platformUser.delete({ where: { id: platformUserId } });
    await prisma.$disconnect();
    await adminPrisma.$disconnect();
  });

  it("returns true when the platform user's role grants the permission", async () => {
    expect(await platformUserHasPermission(platformUserId, grantedKey)).toBe(true);
  });

  it("returns false for an ungranted permission", async () => {
    expect(await platformUserHasPermission(platformUserId, `unrelated.${randomUUID()}`)).toBe(false);
  });
});
