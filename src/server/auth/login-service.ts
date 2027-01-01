import { prisma } from "@/server/prisma";
import { getTenantPrisma, withTenantContext } from "@/server/tenant-context";
import { HttpError } from "@/server/http/errors";
import { verifyPassword } from "@/server/auth/password";
import { createSessionToken, type SessionPayload } from "@/server/auth/session";

const INVALID_CREDENTIALS = new HttpError(401, "Unauthorized", "Invalid credentials.");

/**
 * School-user login. Tenant resolution is by school-specific login URL
 * (identity-tenancy-domain-model.md §12 item 3, revision 5): `schoolSlug`
 * comes from the request's URL (a path segment here -- see
 * src/app/api/auth/login/[schoolSlug]/route.ts), not from the request
 * body, and never from an email-first cross-school lookup.
 *
 * Every failure path (unknown slug, non-active school, unknown email,
 * inactive user, wrong password) returns the same generic error, so a
 * caller can't distinguish "wrong password" from "no such account" --
 * the same existence-leak concern the doc raised about the rejected
 * email-first approach also applies here and is avoided the same way.
 */
export async function loginSchoolUser(
  schoolSlug: string,
  email: string,
  password: string,
): Promise<string> {
  const school = await prisma.school.findUnique({ where: { slug: schoolSlug } });
  // Only an ACTIVE school may authenticate users against it -- a school
  // that is PENDING_APPROVAL, SUSPENDED, or DEACTIVATED should not allow
  // login, consistent with those statuses' meaning even though the doc
  // doesn't spell out login eligibility per status explicitly.
  if (!school || school.status !== "ACTIVE") {
    throw INVALID_CREDENTIALS;
  }

  const sessionToken = await withTenantContext(school.id, async () => {
    const tx = getTenantPrisma();
    const user = await tx.user.findUnique({
      where: { schoolId_email: { schoolId: school.id, email } },
    });

    if (!user || user.status !== "ACTIVE" || !user.passwordHash) {
      throw INVALID_CREDENTIALS;
    }

    const passwordMatches = await verifyPassword(user.passwordHash, password);
    if (!passwordMatches) {
      throw INVALID_CREDENTIALS;
    }

    await tx.user.update({ where: { id: user.id }, data: { lastLoginAt: new Date() } });

    const payload: SessionPayload = { sub: user.id, kind: "school_user", schoolId: school.id };
    return createSessionToken(payload);
  });

  return sessionToken;
}

export async function loginPlatformUser(email: string, password: string): Promise<string> {
  const platformUser = await prisma.platformUser.findUnique({ where: { email } });

  if (!platformUser || platformUser.status !== "ACTIVE" || !platformUser.passwordHash) {
    throw INVALID_CREDENTIALS;
  }

  const passwordMatches = await verifyPassword(platformUser.passwordHash, password);
  if (!passwordMatches) {
    throw INVALID_CREDENTIALS;
  }

  await prisma.platformUser.update({
    where: { id: platformUser.id },
    data: { lastLoginAt: new Date() },
  });

  const payload: SessionPayload = { sub: platformUser.id, kind: "platform_user", schoolId: null };
  return createSessionToken(payload);
}
