import { NextRequest, NextResponse } from "next/server";
import { platformUserHasPermission, schoolUserHasPermission } from "@/server/auth/authorization";
import { getSessionPayload } from "@/server/auth/session-cookie";
import type { SessionPayload } from "@/server/auth/session";
import { withTenantContext } from "@/server/tenant-context";
import { HttpError, withErrorHandling } from "@/server/http/errors";

/**
 * Enforces the three-layer model from identity-tenancy-domain-model.md in
 * the order it requires: (1) authentication -- is there a valid session
 * at all; (2) permission authorization -- does that identity hold
 * `permissionKey`; (3) database-level access restriction -- RLS, via the
 * tenant context established below. Passing (3) is never treated as
 * evidence (1) or (2) passed: this wrapper runs the permission check
 * itself, inside the tenant context, rather than relying on RLS to deny
 * a query as a stand-in for an authorization decision.
 *
 * A platform-user session always resolves to `schoolId: null` here (see
 * with-tenant-request.ts), so even a platform user holding
 * `permissionKey` cannot use a permission-gated route to reach a
 * specific school's tenant-scoped tables -- that requires the separate,
 * explicit, audited support-access path (§12 item 9, not yet built),
 * not this general-purpose permission gate.
 */
export function withPermission(
  permissionKey: string,
  handler: (request: NextRequest, session: SessionPayload) => Promise<NextResponse>,
): (request: NextRequest) => Promise<NextResponse> {
  return withErrorHandling(async (request: NextRequest) => {
    const session = await getSessionPayload(request);
    if (!session) {
      throw new HttpError(401, "Unauthorized", "Authentication required.");
    }

    const schoolId = session.kind === "school_user" ? session.schoolId : null;

    return withTenantContext(schoolId, async () => {
      const hasPermission =
        session.kind === "school_user"
          ? await schoolUserHasPermission(session.sub, permissionKey)
          : await platformUserHasPermission(session.sub, permissionKey);

      if (!hasPermission) {
        throw new HttpError(403, "Forbidden", "You do not have permission to perform this action.");
      }

      return handler(request, session);
    });
  });
}
