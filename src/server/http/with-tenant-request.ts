import { NextRequest, NextResponse } from "next/server";
import { withTenantContext } from "@/server/tenant-context";
import { withErrorHandling } from "@/server/http/errors";

/**
 * TEMPORARY stub: resolves the tenant for a request from an `x-school-id`
 * header. This stands in for issue #14 (authentication), which will
 * resolve the real authenticated user's school_id from their
 * session/token instead. Once #14 lands, replace this function's body
 * (not its callers) with that real resolution.
 */
function resolveSchoolId(request: NextRequest): string | null {
  return request.headers.get("x-school-id");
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
  return withErrorHandling((request: NextRequest) => {
    const schoolId = resolveSchoolId(request);
    return withTenantContext(schoolId, () => handler(request));
  });
}
