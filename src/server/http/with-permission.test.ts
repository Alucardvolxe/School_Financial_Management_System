import { randomUUID } from "node:crypto";
import { NextRequest, NextResponse } from "next/server";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { prisma } from "@/server/prisma";
import { adminPrisma } from "@/server/test-helpers/admin-prisma";
import { withTenantContext, getTenantPrisma } from "@/server/tenant-context";
import { createSessionToken } from "@/server/auth/session";
import { withPermission } from "@/server/http/with-permission";

function requestWithSession(token: string | null): NextRequest {
  const headers = new Headers();
  if (token) {
    headers.set("cookie", `session=${token}`);
  }
  return new NextRequest("http://localhost/api/test", { headers });
}

describe("withPermission", () => {
  const permissionKey = `test.permission.${randomUUID()}`;
  const slug = `test-school-${randomUUID()}`;
  let schoolId: string;
  let roleId: string;
  let permissionId: string;
  let authorizedUserId: string;
  let unauthorizedUserId: string;

  beforeAll(async () => {
    const school = await prisma.school.create({
      data: { name: "Test School", slug, status: "ACTIVE", countryCode: "GH" },
    });
    schoolId = school.id;

    const role = await adminPrisma.role.create({ data: { name: `TEST_ROLE_${randomUUID()}` } });
    roleId = role.id;
    const permission = await adminPrisma.permission.create({
      data: { key: permissionKey, description: "Test permission for withPermission." },
    });
    permissionId = permission.id;
    await adminPrisma.rolePermission.create({ data: { roleId: role.id, permissionId: permission.id } });

    await withTenantContext(schoolId, async () => {
      const tx = getTenantPrisma();
      const authorized = await tx.user.create({
        data: { schoolId, fullName: "Authorized", status: "ACTIVE" },
      });
      authorizedUserId = authorized.id;
      await tx.userRole.create({ data: { schoolId, userId: authorized.id, roleId: role.id } });

      const unauthorized = await tx.user.create({
        data: { schoolId, fullName: "Unauthorized", status: "ACTIVE" },
      });
      unauthorizedUserId = unauthorized.id;
    });
  });

  afterAll(async () => {
    await withTenantContext(schoolId, async () => {
      const tx = getTenantPrisma();
      await tx.userRole.deleteMany({ where: { schoolId } });
      await tx.user.deleteMany({ where: { schoolId } });
    });
    // Delete by exact id, not a shared "TEST_ROLE_"/key filter -- other test
    // files create rows in these same global tables concurrently.
    await adminPrisma.rolePermission.deleteMany({ where: { roleId } });
    await adminPrisma.role.delete({ where: { id: roleId } });
    await adminPrisma.permission.delete({ where: { id: permissionId } });
    await adminPrisma.school.delete({ where: { id: schoolId } });
    await prisma.$disconnect();
    await adminPrisma.$disconnect();
  });

  const okHandler = async () => NextResponse.json({ status: "ok" });

  it("returns 401 when there is no session", async () => {
    const response = await withPermission(permissionKey, okHandler)(requestWithSession(null));
    expect(response.status).toBe(401);
  });

  it("returns 403 when the session's user lacks the permission", async () => {
    const token = await createSessionToken({ sub: unauthorizedUserId, kind: "school_user", schoolId });
    const response = await withPermission(permissionKey, okHandler)(requestWithSession(token));
    expect(response.status).toBe(403);
  });

  it("invokes the handler when the session's user holds the permission", async () => {
    const token = await createSessionToken({ sub: authorizedUserId, kind: "school_user", schoolId });
    const response = await withPermission(permissionKey, okHandler)(requestWithSession(token));
    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ status: "ok" });
  });

  it("blocks a platform user from this school's tenant data at the RLS layer, even when granted the identical permission key", async () => {
    // Permissions and PlatformPermissions are separate catalogues/tables,
    // so nothing stops the same literal key string from existing in both
    // -- deliberately set up here to isolate the RLS layer from the
    // permission-check layer. If this platform user's permission check
    // passes (it does, by construction) AND a handler still can't read
    // this school's data, that's proof the database-level restriction is
    // a genuinely independent layer, not just downstream of the
    // permission check passing.
    const platformUser = await prisma.platformUser.create({
      data: { email: `platform-${randomUUID()}@example.com`, fullName: "Platform", status: "ACTIVE" },
    });
    const platformRole = await prisma.platformRole.create({
      data: { name: `TEST_PLATFORM_ROLE_${randomUUID()}` },
    });
    const platformPermission = await prisma.platformPermission.create({
      data: { key: permissionKey, description: "Same key as the school permission, different table." },
    });
    await prisma.platformRolePermission.create({
      data: { platformRoleId: platformRole.id, platformPermissionId: platformPermission.id },
    });
    await prisma.platformUserRole.create({
      data: { platformUserId: platformUser.id, platformRoleId: platformRole.id },
    });

    const token = await createSessionToken({ sub: platformUser.id, kind: "platform_user", schoolId: null });

    const tenantReadingHandler = async () => {
      const tx = getTenantPrisma();
      const users = await tx.user.findMany({ where: { schoolId } });
      return NextResponse.json({ users });
    };

    try {
      const response = await withPermission(permissionKey, tenantReadingHandler)(requestWithSession(token));
      // The permission check passed (200, handler ran) -- but RLS, keyed
      // on a schoolId this session never had, returned zero rows instead
      // of this school's actual users.
      expect(response.status).toBe(200);
      expect(await response.json()).toEqual({ users: [] });
    } finally {
      await adminPrisma.platformUserRole.deleteMany({ where: { platformUserId: platformUser.id } });
      await adminPrisma.platformRolePermission.deleteMany({ where: { platformRoleId: platformRole.id } });
      await adminPrisma.platformPermission.delete({ where: { id: platformPermission.id } });
      await adminPrisma.platformRole.delete({ where: { id: platformRole.id } });
      await adminPrisma.platformUser.delete({ where: { id: platformUser.id } });
    }
  });
});
