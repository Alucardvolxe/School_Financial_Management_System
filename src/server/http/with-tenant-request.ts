import { NextRequest, NextResponse } from "next/server";
import { getSessionPayload } from "@/server/auth/session-cookie";
import { withTenantContext } from "@/server/tenant-context";
import { withErrorHandling } from "@/server/http/errors";

/**
 * Resolves the tenant for a request from its session cookie (see
 * src/server/auth), set by the login endpoints in
 * src/app/api/auth/. A missing/invalid/expired session, or a valid
 * platform-user session (which has no school), both resolve to `null` --
 * the fail-closed default `withTenantContext` already handles, not a
 * special case here. This does not check *authorization* (permissions) --
 * that's issue #15's job, layered on top of this.
 */
async function resolveSchoolId(request: NextRequest): Promise<string | null> {
  const session = await getSessionPayload(request);
  return session?.kind === "school_user" ? session.schoolId : null;
}

/**
 * Wraps a route handler so it runs inside `withTenantContext` (see
 * tenant-context.ts) with the request's tenant resolved first, and so any
 * thrown error still goes through the shared error-normalization
 * pipeline (see errors.ts). Every route handler touching a school-owned
 * table should be wrapped in this instead of `withErrorHandling` alone.
 */
export function withTenantRequest(
  handler: (request: NextRequest) => Promise<NextResponse>,
): (request: NextRequest) => Promise<NextResponse> {
  return withErrorHandling(async (request: NextRequest) => {
    const schoolId = await resolveSchoolId(request);
    return withTenantContext(schoolId, () => handler(request));
  });
}
