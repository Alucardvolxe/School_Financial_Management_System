import { NextRequest, NextResponse } from "next/server";
import { loginSchoolUser } from "@/server/auth/login-service";
import { setSessionCookie } from "@/server/auth/session-cookie";
import { HttpError } from "@/server/http/errors";
import { withErrorHandling } from "@/server/http/errors";

interface LoginBody {
  email?: unknown;
  password?: unknown;
}

/**
 * School-specific login URL (identity-tenancy-domain-model.md §12 item 3,
 * revision 5): the school is resolved from the `schoolSlug` path segment,
 * not from the request body.
 */
export const POST = withErrorHandling(
  async (request: NextRequest, context: { params: Promise<{ schoolSlug: string }> }) => {
    const { schoolSlug } = await context.params;
    const body = (await request.json().catch(() => null)) as LoginBody | null;

    if (typeof body?.email !== "string" || typeof body?.password !== "string") {
      throw new HttpError(400, "Bad Request", "email and password are required.");
    }

    const token = await loginSchoolUser(schoolSlug, body.email, body.password);

    const response = NextResponse.json({ status: "ok" });
    setSessionCookie(response, token);
    return response;
  },
);
