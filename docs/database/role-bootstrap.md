# Database role bootstrap

Status: confirmed for local development; the provider-specific bootstrap step (task 1/2 below) is blocked on choosing a hosting provider — see `SOURCE_OF_TRUTH.md` §12, "Database hosting provider".

Addresses issue #11.

## The two roles

Both are created by `prisma/migrations/00000000000001_raw_sql_constraints_rls`:

- **`app_role`** — what the running application connects as (`APP_DATABASE_URL`, see `src/server/prisma.ts`). Ordinary privilege: RLS applies to it in full (`rolbypassrls = false`), and its table grants are scoped per-table (full CRUD on tenant-owned tables, read-only on a few reference tables, no `DELETE` on soft-lifecycled identity tables — see the `GRANT` statements in that migration). This is the role RLS enforcement depends on; connecting as anything with `rolsuper` or `rolbypassrls` set defeats it silently (see issue #15 — this was a real, previously-undetected bug in this project).
- **`migrations_role`** — `NOLOGIN BYPASSRLS`, intended for schema-migration/admin tooling that needs to read/write across every tenant without per-row RLS getting in the way, without being a full superuser. Nothing can currently connect as it (`NOLOGIN`) — see "Known gap" below.

Role creation is wrapped in `DO $do$ ... EXCEPTION WHEN insufficient_privilege ... END $do$`, because `CREATE ROLE` is restricted on most managed Postgres hosts (RDS, Supabase, Cloud SQL, etc.) to a separate privileged bootstrap step outside the normal migration pipeline. The `DO` block itself degrades gracefully — it logs a `NOTICE` and moves on instead of raising — but every statement after it in the same migration (`GRANT ... TO "app_role"`, starting right after the block) references the role unconditionally. If the role was never created, that `GRANT` fails with `role "app_role" does not exist"` and the whole migration transaction rolls back. **The `NOTICE` is not a clean outcome by itself — it's the first symptom that manual bootstrap is required, and the migration fails immediately after it.**

## Manual bootstrap runbook

Run this whenever `prisma migrate deploy` fails on `00000000000001_raw_sql_constraints_rls` (or `00000000000002_app_role_login`) with `role "app_role" does not exist` — check the output just above that error for the `NOTICE` confirming the role-creation block was skipped for lack of privilege:

```
NOTICE:  Skipping app_role/migrations_role creation -- insufficient privilege. ...
ERROR:  role "app_role" does not exist
```

An operator with sufficient privilege (the host's own admin/superuser role) must run, once per environment/database:

```sql
CREATE ROLE "app_role" NOLOGIN;
CREATE ROLE "migrations_role" NOLOGIN BYPASSRLS;
```

Then mark the failed migration as rolled back and re-run deploy, so Prisma will attempt it again instead of refusing to touch a migration it already recorded as failed:

```sh
npx prisma migrate resolve --rolled-back 00000000000001_raw_sql_constraints_rls
npx prisma migrate deploy
```

This re-applies `00000000000001` in full now that the roles exist (grants, RLS policies), then `00000000000002` (`ALTER ROLE app_role LOGIN`). Finally, set:

```sql
ALTER ROLE "app_role" PASSWORD '<a real secret from this environment's secrets manager>';
```

and point that environment's `APP_DATABASE_URL` at `app_role` with the password just set — never `DATABASE_URL` (the privileged role used for migrations) for the running application.

**Never commit a real password for any non-local environment.** The local-dev password below is the one and only place a literal belongs, and only because local dev has no other consumer of that secret.

## Local development (the only environment that exists today)

Docker Compose's Postgres container bootstraps as a full superuser (`POSTGRES_USER=user`), which has every privilege `CREATE ROLE`/`ALTER ROLE` needs — so migration `00000000000001`'s role-creation block and `00000000000002`'s `ALTER ROLE app_role LOGIN` both run automatically, no manual bootstrap needed for role *creation*.

The one manual step that *is* required locally: `app_role`'s password. Migration `00000000000002` deliberately does not set one (see that file's comment — a migration runs identically in every environment via `prisma migrate deploy`, including a hypothetical production run, so a literal password there would be a publicly-known committed credential everywhere, not just locally). After `docker compose up` (or any time the named volume is recreated, e.g. `docker compose down -v`), run once:

```sh
docker exec dsa_fee_tracker-postgres-1 psql -U user -d dsa_fee_tracker \
  -c "ALTER ROLE app_role PASSWORD 'app_role_dev_password_change_me';"
```

(matching the value already in `.env`'s `APP_DATABASE_URL` and documented in `.env.example`). Verify with:

```sh
docker exec dsa_fee_tracker-postgres-1 psql -U app_role -d dsa_fee_tracker -c "SELECT current_user;"
```

## Confirmed: the app's runtime connection uses app_role, never migrations_role

- `src/server/prisma.ts` throws at import time if `APP_DATABASE_URL` is unset, rather than silently falling back to `DATABASE_URL` (the privileged role) — see its `requireAppDatabaseUrl()`.
- `migrations_role` does not appear anywhere in application code, `.env`/`.env.example`, or `docker-compose.yml` — only in the migration that creates it. Confirmed via `grep -rn "migrations_role"` across the repo.
- Verified locally via `psql`: `app_role` has `rolsuper = f`, `rolbypassrls = f`, `rolcanlogin = t`.

There is currently exactly one environment (local dev), so "every environment" is trivially satisfied today. The manual-bootstrap runbook above is what makes this hold for any future environment too, provided it's actually followed — nothing currently *enforces* that a new environment's `APP_DATABASE_URL` points at `app_role` rather than a superuser; that's a process/checklist guarantee, not a code-level one.

## Known gap, not fixed here

`migrations_role` is `NOLOGIN` — nothing can connect as it, so in practice **migrations do not run as `migrations_role` today; they run as the full superuser/privileged role** (locally, Docker Compose's bootstrap `user`). `migrations_role`'s own comment in the migration says it's "for migrations/admin tasks," but no migration tooling is actually configured to connect as it. Making that real would mean giving it `LOGIN` plus enough privilege to run DDL (`CREATE TABLE`, `CREATE POLICY`, `CREATE EXTENSION`, etc.) without `CREATEROLE`/full superuser — a real least-privilege improvement, but a separate change with its own tradeoffs, not attempted as part of this issue. Tracked here rather than silently left unexplained.
