import { NextRequest, NextResponse } from "next/server";
import { loginPlatformUser } from "@/server/auth/login-service";
import { setSessionCookie } from "@/server/auth/session-cookie";
import { HttpError, withErrorHandling } from "@/server/http/errors";

interface LoginBody {
  email?: unknown;
  password?: unknown;
}

export const POST = withErrorHandling(async (request: NextRequest) => {
  const body = (await request.json().catch(() => null)) as LoginBody | null;

  if (typeof body?.email !== "string" || typeof body?.password !== "string") {
    throw new HttpError(400, "Bad Request", "email and password are required.");
  }

  const token = await loginPlatformUser(body.email, body.password);

  const response = NextResponse.json({ status: "ok" });
  setSessionCookie(response, token);
  return response;
});
