import { randomUUID } from "node:crypto";
import { describe, expect, it } from "vitest";
import { assertNotRateLimited } from "@/server/auth/rate-limit";
import { HttpError } from "@/server/http/errors";

describe("assertNotRateLimited", () => {
  it("allows up to the attempt limit, then throws 429", () => {
    const key = randomUUID();

    for (let i = 0; i < 10; i++) {
      expect(() => assertNotRateLimited(key)).not.toThrow();
    }

    let error: unknown;
    try {
      assertNotRateLimited(key);
    } catch (caught) {
      error = caught;
    }
    expect(error).toBeInstanceOf(HttpError);
    expect((error as HttpError).statusCode).toBe(429);
  });

  it("tracks distinct keys independently", () => {
    const keyA = randomUUID();
    const keyB = randomUUID();

    for (let i = 0; i < 10; i++) {
      assertNotRateLimited(keyA);
    }

    expect(() => assertNotRateLimited(keyB)).not.toThrow();
  });
});
