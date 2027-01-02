-- Give app_role an actual login credential so the application can connect
-- as a non-superuser role and RLS (enabled in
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
-- DEV-ONLY password below. Any other environment must rotate this via a
-- separate, non-committed `ALTER ROLE app_role PASSWORD '<real secret>'`
-- step (secrets manager) -- never rely on this literal outside local
-- development. See issue #11 for host-specific role bootstrap.
DO $do$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_role') THEN
    ALTER ROLE "app_role" LOGIN PASSWORD 'app_role_dev_password_change_me';
  END IF;
EXCEPTION WHEN insufficient_privilege THEN
  RAISE NOTICE 'Skipping app_role LOGIN/PASSWORD -- insufficient privilege. An operator must run this manually.';
END
$do$;
