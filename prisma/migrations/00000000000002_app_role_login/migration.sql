-- Give app_role the ability to log in, so the application can connect as a
-- non-superuser role and RLS (enabled in
-- 00000000000001_raw_sql_constraints_rls) is actually enforced.
--
-- Without this, the only connection available to the app was the
-- database's bootstrap/superuser role (e.g. the Postgres image's default
-- POSTGRES_USER), and Postgres superusers always bypass RLS
-- unconditionally -- FORCE ROW LEVEL SECURITY only changes behavior for
-- the *table owner*, it does not and cannot override superuser bypass.
-- Every RLS assertion made against a superuser connection only tests that
-- the session-variable plumbing (app.current_school_id) is set correctly;
-- it never actually proves a cross-tenant read is blocked.
--
-- Deliberately no PASSWORD clause here, same principle as app_role's
-- creation in 00000000000001: this migration runs identically in every
-- environment (including production, via `prisma migrate deploy`), so a
-- literal password here would mean every environment's app_role starts
-- with the same publicly-known committed credential. Each environment
-- must separately run `ALTER ROLE app_role PASSWORD '<real secret>'` once
-- (local dev: see README/setup docs; anywhere else: via secrets
-- management) -- see issue #11 for host-specific role bootstrap. Without
-- that step, app_role has LOGIN but no usable password and nothing can
-- authenticate as it, which fails closed (the app can't start) rather
-- than leaking a known credential.
DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_role') THEN
    ALTER ROLE "app_role" LOGIN;
  END IF;
EXCEPTION WHEN insufficient_privilege THEN
  RAISE NOTICE 'Skipping app_role LOGIN -- insufficient privilege. An operator must run this manually.';
END
$do$;
