# API conventions

Status: **Confirmed**, established alongside the Next.js scaffold (issue #13). Applies to every domain module built from here on.

## Framework

Next.js (App Router, TypeScript), as a single full-stack app — it serves both the API (Route Handlers under `src/app/api/`) and the UI (pages/components also under `src/app/`) that school staff will eventually use, rather than a separate backend-only server.

## Layering

Every domain follows: **route handler → service → repository → shared `prisma` client**.

- **Route handler** (`src/app/api/<domain>/.../route.ts`): HTTP concerns only (method, request parsing, response shape, status codes). No business logic, no direct Prisma calls.
- **Service** (`src/server/<domain>/*-service.ts`): business rules — the stuff each `docs/architecture/*-domain-model.md` file specifies. This is where, e.g., a `FeePaymentSchedule` edit gets checked against the percentage-sum rule *before* hitting the database, not just left to the raw-SQL constraint trigger to reject.
- **Repository** (`src/server/<domain>/*-repository.ts`): the only layer that calls the shared `prisma` client directly. Keeps Prisma query shapes out of service logic and gives each domain module one seam to mock in tests.
- **Shared `prisma` client** (`src/server/prisma.ts`): one singleton `PrismaClient` for the whole app, cached on `globalThis` in dev so Next's hot-reload doesn't spawn a new connection pool on every file change. Never instantiate a second `PrismaClient`.

A module with no real business logic (e.g. the health check) can skip the repository layer and call `prisma` from its service directly — the route-handler→service boundary is the one that's never skipped.

## Module structure

Business logic lives under `src/server/<domain>/`, mirroring `prisma/schema/*.prisma` (e.g. `src/server/fees/`, `src/server/payments-receipts/`). Route handlers under `src/app/api/<domain>/` stay thin and call into the matching `src/server/<domain>/` service. Cross-domain calls go through the other domain's exported service function, never by reaching into its repository or Prisma models directly.

## Tenant context

The shared `prisma` client does **not** set `app.current_school_id` for RLS — that's a per-request concern, not something a module-level singleton can do. See issue #12 for the middleware that runs `SET LOCAL app.current_school_id` per request. Until that lands, no domain module should assume RLS is actively scoping its queries; tenant scoping must also be done explicitly at the service/repository layer (the first of the three isolation layers in `identity-tenancy-domain-model.md`), not relied on as the only guard.

## Error handling

`src/server/http/errors.ts` is the one place that turns an exception into an HTTP response, via `withErrorHandling(handler)` wrapping a route handler, or `toErrorResponse(err)` called directly in a catch block. It normalizes:

- `HttpError` (anything a service throws deliberately, via `throw new HttpError(status, error, message)`) → passed through as-is.
- `Prisma.PrismaClientKnownRequestError` → mapped by Prisma error code (`P2002` unique violation → 409, `P2003` FK violation → 409, `P2025` not found → 404, anything else known → 400).
- Everything else, including `PrismaClientUnknownRequestError` (which is what wraps a raw Postgres error we didn't special-case — a CHECK/EXCLUDE constraint violation, or a `RAISE EXCEPTION` from one of the two constraint triggers in `00000000000001_raw_sql_constraints_rls`) → 500, with the real error logged server-side via `console.error` and never echoed to the client.

Response shape is always `{ statusCode, error, message }`. No raw Postgres/Prisma error text (table names, constraint names, SQL) ever reaches a client.

Domain services that want a clean 4xx for a specific raw-SQL constraint (e.g. a clear "fee payment schedule percentages don't sum to 100" error instead of a generic 500) should validate the rule themselves *before* calling Prisma and `throw new HttpError(...)`, rather than relying on the error helper to make the DB's internal error message presentable — its job is to make sure nothing *unexpected* leaks, not to translate every possible DB failure into a great user-facing message.

## Verified end to end

`npm run build` compiles `/`, `/_not-found`, and `/api/health`. Running the built app against the dev Postgres container (see issue #10) and hitting `GET /api/health` returns `{"status":"ok","database":"ok"}`, confirming the route handler → service → shared Prisma client → live database path works.
