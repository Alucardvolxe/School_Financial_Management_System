import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import { createSessionToken, verifySessionToken } from "@/server/auth/session";

describe("session tokens", () => {
  it("round-trips a school-user payload", async () => {
    const sub = randomUUID();
    const schoolId = randomUUID();
    const token = await createSessionToken({ sub, kind: "school_user", schoolId });

    const payload = await verifySessionToken(token);
    expect(payload).toEqual({ sub, kind: "school_user", schoolId });
  });

  it("round-trips a platform-user payload with schoolId: null", async () => {
    const sub = randomUUID();
    const token = await createSessionToken({ sub, kind: "platform_user", schoolId: null });

    const payload = await verifySessionToken(token);
    expect(payload).toEqual({ sub, kind: "platform_user", schoolId: null });
  });

  it("returns null for a malformed token", async () => {
    expect(await verifySessionToken("not-a-real-token")).toBeNull();
  });

  it("returns null for a tampered token", async () => {
    const token = await createSessionToken({ sub: randomUUID(), kind: "school_user", schoolId: randomUUID() });
    const tampered = token.slice(0, -1) + (token.endsWith("a") ? "b" : "a");
    expect(await verifySessionToken(tampered)).toBeNull();
  });
});
