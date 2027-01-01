import { NextResponse } from "next/server";
import { clearSessionCookie } from "@/server/auth/session-cookie";
import { withErrorHandling } from "@/server/http/errors";

export const POST = withErrorHandling(async () => {
  const response = NextResponse.json({ status: "ok" });
  clearSessionCookie(response);
  return response;
});
