import { prisma } from "@/server/prisma";
import { getTenantPrisma } from "@/server/tenant-context";

/**
 * `Roles`/`Permissions`/`RolePermissions` are global, school-independent
 * tables with no RLS (identity-tenancy-domain-model.md §4 -- school roles
 * are "global, predefined, and fixed for v1"), so they're read through
 * the plain `prisma` singleton regardless of tenant context. Only
 * `UserRoles` is school-owned/RLS-protected, so only that query goes
 * through `getTenantPrisma()` -- call this from inside
 * `withTenantContext` for the school whose user is being checked.
 */
export async function schoolUserHasPermission(userId: string, permissionKey: string): Promise<boolean> {
  const tx = getTenantPrisma();
  const userRoles = await tx.userRole.findMany({ where: { userId }, select: { roleId: true } });
  if (userRoles.length === 0) {
    return false;
  }

  const match = await prisma.rolePermission.findFirst({
    where: { roleId: { in: userRoles.map((userRole) => userRole.roleId) }, permission: { key: permissionKey } },
  });
  return match !== null;
}

/**
 * `PlatformRoles`/`PlatformPermissions`/`PlatformRolePermissions`/
 * `PlatformUserRoles` are all platform-global, no RLS -- always the
 * plain `prisma` singleton, never tenant-scoped.
 */
export async function platformUserHasPermission(
  platformUserId: string,
  permissionKey: string,
): Promise<boolean> {
  const platformUserRoles = await prisma.platformUserRole.findMany({
    where: { platformUserId },
    select: { platformRoleId: true },
  });
  if (platformUserRoles.length === 0) {
    return false;
  }

  const match = await prisma.platformRolePermission.findFirst({
    where: {
      platformRoleId: { in: platformUserRoles.map((role) => role.platformRoleId) },
      platformPermission: { key: permissionKey },
    },
  });
  return match !== null;
}
