# API conventions

Status: **Confirmed**, established alongside the Next.js scaffold (issue #13). Applies to every domain module built from here on.

## Framework

Next.js (App Router, TypeScript), as a single full-stack app — it serves both the API (Route Handlers under `src/app/api/`) and the UI (pages/components also under `src/app/`) that school staff will eventually use, rather than a separate backend-only server.

## Layering

Every domain follows: **route handler → service → repository → shared `prisma` client**.

- **Route handler** (`src/app/api/<domain>/.../route.ts`): HTTP concerns only (method, request parsing, response shape, status codes). No business logic, no direct Prisma calls.
- **Service** (`src/server/<domain>/*-service.ts`): business rules — the stuff each `docs/architecture/*-domain-model.md` file specifies. This is where, e.g., a `FeePaymentSchedule` edit gets checked against the percentage-sum rule *before* hitting the database, not just left to the raw-SQL constraint trigger to reject.
- **Repository** (`src/server/<domain>/*-repository.ts`): the only layer that calls Prisma directly. For a school-owned table, it must call `getTenantPrisma()` (`src/server/tenant-context.ts`), not the raw `prisma` singleton — see "Tenant context" below. Keeps Prisma query shapes out of service logic and gives each domain module one seam to mock in tests.
- **Shared `prisma` client** (`src/server/prisma.ts`): one singleton `PrismaClient` for the whole app, cached on `globalThis` in dev so Next's hot-reload doesn't spawn a new connection pool on every file change. Never instantiate a second `PrismaClient`. Repositories reach it indirectly, through `getTenantPrisma()`, except for platform-global tables (see below).

A module with no real business logic (e.g. the health check) can skip the repository layer and call `prisma` from its service directly — the route-handler→service boundary is the one that's never skipped.

## Module structure

Business logic lives under `src/server/<domain>/`, mirroring `prisma/schema/*.prisma` (e.g. `src/server/fees/`, `src/server/payments-receipts/`). Route handlers under `src/app/api/<domain>/` stay thin and call into the matching `src/server/<domain>/` service. Cross-domain calls go through the other domain's exported service function, never by reaching into its repository or Prisma models directly.

## Tenant context

The shared `prisma` client does **not** set `app.current_school_id` for RLS by itself — that's a per-request concern (issue #12), handled by `src/server/tenant-context.ts`:

- **`withTenantContext(schoolId, fn)`** runs `fn` inside a single Postgres transaction with `app.current_school_id` set for its duration via `set_config(..., true)` (the parameterized equivalent of `SET LOCAL` — `SET LOCAL` itself doesn't accept bind parameters over the Postgres wire protocol). `schoolId === null` (platform-side requests) still calls `set_config`, with `""`, explicitly — every RLS policy treats a blank value as SQL NULL via `NULLIF(..., '')`, so every tenant-scoped table's policy denies all rows inside `fn` — the fail-closed default, not a special case. (A blank string rather than truly unset matters here: once a pooled connection has set this custom GUC at all, it resets to `''`, not back to undefined, when a later transaction's `SET LOCAL` scope ends — see the comment in `tenant-context.ts` and `00000000000003_fix_rls_empty_string_guc`.)
- **`getTenantPrisma()`** returns the current request's tenant-scoped transaction client (via `AsyncLocalStorage`), or the ambient `prisma` singleton if called outside `withTenantContext`. Repository code calls this, not `prisma` directly, for every school-owned table.
- **`withTenantRequest(handler)`** (`src/server/http/with-tenant-request.ts`) is the route-handler-level wrapper: resolves the request's tenant from its session cookie (see "Authentication" below) and runs the handler inside `withTenantContext`, plus the usual error handling. Use this instead of `withErrorHandling` alone for any route touching a school-owned table.

Platform-global tables (`Role`, `Permission`, `PlatformUser`, `ServicePlan`, etc. — the full list is in the raw-SQL migration's RLS section) have no RLS at all and are read through the plain `prisma` singleton, never `getTenantPrisma()`.

**The app's runtime connection must be a non-superuser role for any of this to mean anything.** Postgres superusers bypass RLS unconditionally, regardless of `FORCE ROW LEVEL SECURITY` — `src/server/prisma.ts` connects via `APP_DATABASE_URL` (the non-superuser `app_role`, given a login credential in `00000000000002_app_role_login`), never `DATABASE_URL` (the privileged bootstrap role the Prisma CLI uses for migrations). This was a real, previously-undetected gap: every RLS-dependent test before issue #15 ran against the superuser connection and only ever verified the session-variable plumbing, never that RLS actually blocks a read — see issue #15 and `src/server/test-helpers/admin-prisma.ts` (a superuser client reserved for test fixture setup/teardown against tables `app_role` intentionally can't write, like `Role`/`Permission`/`RolePermission`).

## Authentication

`src/server/auth/` (issue #14), per identity-tenancy-domain-model.md §3/§12 (revision 5, confirmed): email + password, for both `Users` (school) and `PlatformUsers` (platform); school-specific login URLs for tenant resolution at login.

- **`password.ts`**: `hashPassword`/`verifyPassword`, Argon2id via `@node-rs/argon2`, per the doc's explicit requirement. Never store or compare plaintext.
- **`session.ts`**: `createSessionToken`/`verifySessionToken` — an HS256 JWT (via `jose`), signed with `SESSION_SECRET`, carrying `{ sub, kind: "school_user" | "platform_user", schoolId }`. `verifySessionToken` never throws for a bad/expired token; it returns `null`, which every caller treats the same as "not logged in" (fail closed, same pattern as `withTenantContext`'s `schoolId === null`).
- **`session-cookie.ts`**: reads/writes the session as an httpOnly, `sameSite: lax` cookie on the request/response directly (no server-side session store/table — the JWT itself is the session).
- **`login-service.ts`**: `loginSchoolUser(schoolSlug, email, password)` and `loginPlatformUser(email, password)`. `schoolSlug` comes from the login route's URL path segment (`src/app/api/auth/login/[schoolSlug]/route.ts`), never from the request body — that's the tenant-resolution mechanism itself, not an input to validate against something else. Every failure path (unknown slug, non-`ACTIVE` school, unknown email, non-`ACTIVE` user, wrong password) throws the identical generic 401 in the same amount of time — a real `verifyPassword` call runs against either the found account's hash or a fixed dummy hash, so response *timing* can't leak existence either, not just response content. `email`/`schoolSlug` are trimmed and lowercased before lookup; whoever builds the User/PlatformUser provisioning service (issue #2) must normalize the same way at write time, or a stored mixed-case email will never match here.
- **`rate-limit.ts`**: a basic in-memory, per-process, fixed-window limiter (10 attempts per 15 minutes, keyed per account) applied to both login paths. Known limitation: per-process state doesn't share counts across multiple server instances and resets on restart — real protection for a single-instance deployment, but needs replacing with a shared store (e.g. Redis) before relying on it in a multi-instance production deployment.
- `withTenantRequest`'s tenant resolution (above) reads this session cookie — a missing/invalid/expired session, or a valid platform-user session (which has no school), both resolve to `schoolId: null`, the same fail-closed default `withTenantContext` already handles.

## Authorization

`src/server/auth/authorization.ts` and `src/server/http/with-permission.ts` (issue #15). A valid session (above) proves *who* a request is, not *what* they're allowed to do — this is the second, independent layer.

- **`schoolUserHasPermission(userId, permissionKey)`** / **`platformUserHasPermission(platformUserId, permissionKey)`**: look up the user's roles (`UserRole`/`PlatformUserRole`, tenant-scoped via `getTenantPrisma()` for the school-side check) and whether any of those roles grant the permission (`RolePermission`/`PlatformRolePermission`, read through the plain `prisma` singleton — `Role`/`Permission`/`RolePermission` are global and fixed in v1, per identity-tenancy-domain-model.md, not tenant-partitioned).
- **`withPermission(permissionKey, handler)`**: the route-handler wrapper. Resolves the session (401 if none) → derives `schoolId` from it (`null` for platform users) → runs the permission check and `handler` inside `withTenantContext` (403 if the check fails). This is the three-layer model in code: authentication, then the permission check, then whatever the handler actually queries is still subject to RLS as an independent backstop — a permission check passing never substitutes for RLS, and RLS passing was never meant to substitute for the permission check either. `with-permission.test.ts` has a test that deliberately grants a platform user a `PlatformPermission` under the same literal key string as an unrelated school `Permission`, to prove the RLS layer still blocks a read of that school's data even though the permission check (correctly) passes.

**Known tradeoff:** a tenant-scoped handler's whole body runs inside one interactive transaction (`withTenantContext`'s `timeout: 15_000`), which pins one pooled connection for that long — so peak concurrent tenant requests is capped at the connection pool size, and a handler slow enough to exceed the timeout (sequential queries, a slow external call) fails even if no single query was slow. Keep handlers wrapped in `withTenantRequest` fast and DB-only, and size `APP_DATABASE_URL`'s pool for expected concurrent request volume (this is the connection the running app actually uses — see "Tenant context" above). If this becomes a real bottleneck, the fix is scoping a transaction per query instead of per request — a larger restructuring, not done here.

## Error handling

`src/server/http/errors.ts` is the one place that turns an exception into an HTTP response, via `withErrorHandling(handler)` wrapping a route handler, or `toErrorResponse(err)` called directly in a catch block. It normalizes:

- `HttpError` (anything a service throws deliberately, via `throw new HttpError(status, error, message)`) → passed through as-is.
- `Prisma.PrismaClientKnownRequestError` → mapped by Prisma error code (`P2002` unique violation → 409, `P2003` FK violation → 409, `P2025` not found → 404; any other, unmatched code → 500, since an unmatched code is a transient/server-side failure, e.g. a connection-pool timeout, not malformed client input).
- Everything else, including `PrismaClientUnknownRequestError` (which is what wraps a raw Postgres error we didn't special-case — a CHECK/EXCLUDE constraint violation, or a `RAISE EXCEPTION` from one of the two constraint triggers in `00000000000001_raw_sql_constraints_rls`) → 500, with the real error logged server-side via `console.error` and never echoed to the client.

Response shape is always `{ statusCode, error, message }`. No raw Postgres/Prisma error text (table names, constraint names, SQL) ever reaches a client.

Domain services that want a clean 4xx for a specific raw-SQL constraint (e.g. a clear "fee payment schedule percentages don't sum to 100" error instead of a generic 500) should validate the rule themselves *before* calling Prisma and `throw new HttpError(...)`, rather than relying on the error helper to make the DB's internal error message presentable — its job is to make sure nothing *unexpected* leaks, not to translate every possible DB failure into a great user-facing message.

## Verified end to end

`npm run build` compiles `/`, `/_not-found`, and `/api/health`. Running the built app against the dev Postgres container (see issue #10) and hitting `GET /api/health` returns `{"status":"ok","database":"ok"}`, confirming the route handler → service → shared Prisma client → live database path works.
