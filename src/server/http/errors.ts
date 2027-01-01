import { NextResponse } from "next/server";
import { Prisma } from "@prisma/client";

export class HttpError extends Error {
  constructor(
    public readonly statusCode: number,
    public readonly error: string,
    message: string,
  ) {
    super(message);
  }
}

interface ErrorResponseBody {
  statusCode: number;
  error: string;
  message: string;
}

/**
 * Every error a route handler can raise — including ones coming straight
 * out of Postgres (CHECK constraints, EXCLUDE constraints, trigger-raised
 * exceptions, composite FK violations) — must be turned into this shape
 * before it reaches a client. Raw Postgres/Prisma error text never leaks
 * out; it's logged server-side instead, via `console.error`.
 *
 * Usage: wrap a route handler's body in try/catch and call
 * `return toErrorResponse(err)` in the catch block, or use
 * `withErrorHandling` below.
 */
export function toErrorResponse(exception: unknown): NextResponse<ErrorResponseBody> {
  const body = toErrorBody(exception);

  if (body.statusCode >= 500) {
    console.error(exception);
  }

  return NextResponse.json(body, { status: body.statusCode });
}

/**
 * Wraps a route handler so every thrown error goes through
 * `toErrorResponse` uniformly, instead of every handler needing its own
 * try/catch.
 */
export function withErrorHandling<Args extends unknown[]>(
  handler: (...args: Args) => Promise<NextResponse>,
): (...args: Args) => Promise<NextResponse> {
  return async (...args: Args) => {
    try {
      return await handler(...args);
    } catch (exception) {
      return toErrorResponse(exception);
    }
  };
}

function toErrorBody(exception: unknown): ErrorResponseBody {
  if (exception instanceof HttpError) {
    return { statusCode: exception.statusCode, error: exception.error, message: exception.message };
  }

  if (exception instanceof Prisma.PrismaClientKnownRequestError) {
    return fromPrismaKnownError(exception);
  }

  if (exception instanceof Prisma.PrismaClientValidationError) {
    return {
      statusCode: 400,
      error: "Bad Request",
      message: "The request could not be validated against the data model.",
    };
  }

  // Anything else (including PrismaClientUnknownRequestError, which wraps a
  // raw Postgres error we didn't special-case below, e.g. CHECK/EXCLUDE
  // constraint violations or a trigger's RAISE EXCEPTION) is an unexpected
  // server-side failure from the client's point of view.
  return {
    statusCode: 500,
    error: "Internal Server Error",
    message: "An unexpected error occurred.",
  };
}

function fromPrismaKnownError(exception: Prisma.PrismaClientKnownRequestError): ErrorResponseBody {
  switch (exception.code) {
    case "P2002":
      return { statusCode: 409, error: "Conflict", message: "A record with this value already exists." };
    case "P2003":
      return {
        statusCode: 409,
        error: "Conflict",
        message: "This operation violates a foreign key relationship.",
      };
    case "P2025":
      return { statusCode: 404, error: "Not Found", message: "The requested record could not be found." };
    default:
      // Codes we haven't special-cased (P2024 connection-pool timeout,
      // P2028 transaction API error, P2034 write conflict, etc.) are
      // transient/server-side failures, not malformed client input --
      // treat them as 500s so they get logged (see toErrorResponse) and
      // don't tell the client to "fix" a request that was never wrong.
      return {
        statusCode: 500,
        error: "Internal Server Error",
        message: "An unexpected error occurred.",
      };
  }
}
