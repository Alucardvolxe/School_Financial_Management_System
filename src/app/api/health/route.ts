import { NextResponse } from "next/server";
import { checkHealth } from "@/server/health/health-service";
import { withErrorHandling } from "@/server/http/errors";

export const GET = withErrorHandling(async () => {
  const result = await checkHealth();
  return NextResponse.json(result);
});
