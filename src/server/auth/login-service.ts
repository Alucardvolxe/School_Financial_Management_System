import { prisma } from "@/server/prisma";
import { getTenantPrisma, withTenantContext } from "@/server/tenant-context";
import { HttpError } from "@/server/http/errors";
import { hashPassword, verifyPassword } from "@/server/auth/password";
import { assertNotRateLimited } from "@/server/auth/rate-limit";
import { createSessionToken, type SessionPayload } from "@/server/auth/session";

function invalidCredentials(): HttpError {
  // A fresh instance per call, not a shared constant -- so a stack trace
  // captured from a thrown instance points at the actual call site, not
  // module-init time.
  return new HttpError(401, "Unauthorized", "Invalid credentials.");
}

// A fixed dummy hash, verified against on every rejection path that
// didn't already pay for a real verifyPassword call (unknown school,
// unknown/inactive user), so response time doesn't reveal which of those
// cases occurred vs. a real account with a wrong password. Computed once,
// lazily, and cached -- not per request.
let dummyHashPromise: Promise<string> | null = null;
function getDummyHash(): Promise<string> {
  dummyHashPromise ??= hashPassword("dummy-password-for-constant-time-login-rejection");
  return dummyHashPromise;
}

/**
 * School-user login. Tenant resolution is by school-specific login URL
 * (identity-tenancy-domain-model.md §12 item 3, revision 5): `schoolSlug`
 * comes from the request's URL (a path segment here -- see
 * src/app/api/auth/login/[schoolSlug]/route.ts), not from the request
 * body, and never from an email-first cross-school lookup.
 *
 * Every failure path (unknown slug, non-active school, unknown email,
 * inactive user, wrong password) returns the same generic error in the
 * same amount of time, so a caller can't distinguish "wrong password"
 * from "no such account" by either response content or response timing
 * -- the same existence-leak concern the doc raised about the rejected
 * email-first approach also applies here and is avoided the same way.
 *
 * `email`/`schoolSlug` are matched case-sensitively as stored. This
 * function trims and lowercases its own input before lookup, but that
 * only prevents false rejections if accounts are *provisioned* with
 * already-trimmed-and-lowercased email/slug values -- whoever builds the
 * User/PlatformUser provisioning service (issue #2) must normalize the
 * same way at write time, or a stored mixed-case email would never match
 * here.
 */
export async function loginSchoolUser(
  schoolSlug: string,
  email: string,
  password: string,
): Promise<string> {
  const normalizedSlug = schoolSlug.trim().toLowerCase();
  const normalizedEmail = email.trim().toLowerCase();
  assertNotRateLimited(`${normalizedSlug}:${normalizedEmail}`);

  const school = await prisma.school.findUnique({ where: { slug: normalizedSlug } });
  // Only an ACTIVE school may authenticate users against it -- a school
  // that is PENDING_APPROVAL, SUSPENDED, or DEACTIVATED should not allow
  // login, consistent with those statuses' meaning even though the doc
  // doesn't spell out login eligibility per status explicitly.
  const schoolValid = school !== null && school.status === "ACTIVE";

  return withTenantContext(schoolValid ? school.id : null, async () => {
    const tx = getTenantPrisma();
    const user = schoolValid
      ? await tx.user.findUnique({
          where: { schoolId_email: { schoolId: school.id, email: normalizedEmail } },
        })
      : null;
    const userValid = user !== null && user.status === "ACTIVE" && user.passwordHash !== null;

    const hashToVerify = userValid ? user.passwordHash! : await getDummyHash();
    const passwordMatches = await verifyPassword(hashToVerify, password);

    if (!schoolValid || !userValid || !passwordMatches) {
      throw invalidCredentials();
    }

    await tx.user.update({ where: { id: user.id }, data: { lastLoginAt: new Date() } });

    const payload: SessionPayload = { sub: user.id, kind: "school_user", schoolId: school.id };
    return createSessionToken(payload);
  });
}

export async function loginPlatformUser(email: string, password: string): Promise<string> {
  const normalizedEmail = email.trim().toLowerCase();
  assertNotRateLimited(`platform:${normalizedEmail}`);

  const platformUser = await prisma.platformUser.findUnique({ where: { email: normalizedEmail } });
  const userValid =
    platformUser !== null && platformUser.status === "ACTIVE" && platformUser.passwordHash !== null;

  const hashToVerify = userValid ? platformUser.passwordHash! : await getDummyHash();
  const passwordMatches = await verifyPassword(hashToVerify, password);

  if (!userValid || !passwordMatches) {
    throw invalidCredentials();
  }

  await prisma.platformUser.update({
    where: { id: platformUser.id },
    data: { lastLoginAt: new Date() },
  });

  const payload: SessionPayload = { sub: platformUser.id, kind: "platform_user", schoolId: null };
  return createSessionToken(payload);
}
