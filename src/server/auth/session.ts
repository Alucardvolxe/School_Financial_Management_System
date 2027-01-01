import { jwtVerify, SignJWT } from "jose";

export interface SessionPayload {
  /** `Users.id` or `PlatformUsers.id`, depending on `kind`. */
  sub: string;
  kind: "school_user" | "platform_user";
  /** `Schools.id` for a school user; always `null` for a platform user. */
  schoolId: string | null;
}

const SESSION_COOKIE_MAX_AGE_SECONDS = 60 * 60 * 24 * 7; // 7 days

function getSecret(): Uint8Array {
  const secret = process.env.SESSION_SECRET;
  if (!secret) {
    throw new Error(
      "SESSION_SECRET is not set. Sessions cannot be signed/verified without it -- see .env.example.",
    );
  }
  return new TextEncoder().encode(secret);
}

export async function createSessionToken(payload: SessionPayload): Promise<string> {
  return new SignJWT({ kind: payload.kind, schoolId: payload.schoolId })
    .setProtectedHeader({ alg: "HS256" })
    .setSubject(payload.sub)
    .setIssuedAt()
    .setExpirationTime(`${SESSION_COOKIE_MAX_AGE_SECONDS}s`)
    .sign(getSecret());
}

/**
 * Returns the verified payload, or `null` for a missing/invalid/expired
 * token. Never throws for a bad token -- callers treat `null` the same as
 * "not logged in", consistent with `withTenantContext`'s fail-closed
 * default for a missing tenant.
 */
export async function verifySessionToken(token: string): Promise<SessionPayload | null> {
  try {
    const { payload } = await jwtVerify(token, getSecret());
    if (
      typeof payload.sub !== "string" ||
      (payload.kind !== "school_user" && payload.kind !== "platform_user") ||
      !(typeof payload.schoolId === "string" || payload.schoolId === null)
    ) {
      return null;
    }
    return { sub: payload.sub, kind: payload.kind, schoolId: payload.schoolId as string | null };
  } catch {
    return null;
  }
}

export const SESSION_COOKIE_NAME = "session";
export { SESSION_COOKIE_MAX_AGE_SECONDS };
