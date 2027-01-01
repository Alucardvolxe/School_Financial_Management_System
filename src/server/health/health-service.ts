import { prisma } from "@/server/prisma";

export async function checkHealth(): Promise<{ status: "ok"; database: "ok" }> {
  await prisma.$queryRaw`SELECT 1`;
  return { status: "ok", database: "ok" };
}
