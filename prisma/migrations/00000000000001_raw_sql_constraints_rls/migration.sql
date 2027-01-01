-- Raw-SQL pass, batched across every domain, per the notes left throughout
-- prisma/schema/*.prisma ("NOT expressible in Prisma's schema language,
-- added via raw SQL in the migration, batched with the rest of this
-- project's raw-SQL work"). Hand-written, not Prisma-generated.
--
-- Scope (exactly the four categories named in those notes, plus the
-- extension and GIST constraint they depend on):
--   1. Extensions
--   2. Composite tenant-pinning foreign keys: (school_id, x) REFERENCES
--      Table(school_id, id) -- supplemental to the plain FKs Prisma already
--      created in the init migration; this is additive, not a replacement,
--      so Prisma's own expected-schema diffing never sees drift.
--   3. CHECK constraints (including two multi-row rules that need a
--      deferred constraint trigger, since a plain single-row CHECK can't
--      express them) and the academic_terms non-overlap GIST EXCLUDE.
--   4. Partial unique indexes.
--   5. Row-Level Security: roles, per-table policies.
--
-- Explicitly NOT in scope for this pass (see docs/architecture/*.md's own
-- "Not yet started"/"Not decided here" sections for why): the specific
-- database mechanism for the platform-support cross-boundary audit insert;
-- the reserved-feature-key CHECK on restriction_stage_definitions.disabled_
-- feature_keys (see the note at that section below -- no literal key
-- strings have been confirmed anywhere in the specs to check against);
-- general application-level "never edited after creation" immutability
-- enforcement beyond what's already expressed by the CHECK/RLS/trigger
-- rules below (broader immutability triggers were not part of what was
-- flagged as deferred raw-SQL work and are a separate, not-yet-scoped
-- piece of work).

-- =============================================================================
-- 1. Extensions
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

-- =============================================================================
-- 2. Composite tenant-pinning foreign keys
-- (school_id, x) REFERENCES target(school_id, id)
-- Every target table already has a UNIQUE(school_id, id) constraint from
-- the init migration (Prisma's @@unique([schoolId, id])), so these ADD
-- CONSTRAINT statements need no further schema change first.
-- =============================================================================

-- academic-management domain
ALTER TABLE "academic_terms" ADD CONSTRAINT "academic_terms_school_academic_year_fkey"
  FOREIGN KEY ("school_id", "academic_year_id") REFERENCES "academic_years"("school_id", "id");
ALTER TABLE "classes" ADD CONSTRAINT "classes_school_academic_year_fkey"
  FOREIGN KEY ("school_id", "academic_year_id") REFERENCES "academic_years"("school_id", "id");
ALTER TABLE "enrollments" ADD CONSTRAINT "enrollments_school_student_fkey"
  FOREIGN KEY ("school_id", "student_id") REFERENCES "students"("school_id", "id");
ALTER TABLE "enrollments" ADD CONSTRAINT "enrollments_school_class_fkey"
  FOREIGN KEY ("school_id", "class_id") REFERENCES "classes"("school_id", "id");
ALTER TABLE "enrollments" ADD CONSTRAINT "enrollments_school_status_changed_by_user_fkey"
  FOREIGN KEY ("school_id", "status_changed_by_user_id") REFERENCES "users"("school_id", "id");

-- fees domain
ALTER TABLE "fee_structures" ADD CONSTRAINT "fee_structures_school_academic_year_fkey"
  FOREIGN KEY ("school_id", "academic_year_id") REFERENCES "academic_years"("school_id", "id");
ALTER TABLE "fee_structures" ADD CONSTRAINT "fee_structures_school_class_fkey"
  FOREIGN KEY ("school_id", "class_id") REFERENCES "classes"("school_id", "id");
ALTER TABLE "fee_structure_items" ADD CONSTRAINT "fee_structure_items_school_fee_structure_fkey"
  FOREIGN KEY ("school_id", "fee_structure_id") REFERENCES "fee_structures"("school_id", "id");
ALTER TABLE "fee_structure_items" ADD CONSTRAINT "fee_structure_items_school_fee_category_fkey"
  FOREIGN KEY ("school_id", "fee_category_id") REFERENCES "fee_categories"("school_id", "id");
ALTER TABLE "fee_structure_item_terms" ADD CONSTRAINT "fee_structure_item_terms_school_item_fkey"
  FOREIGN KEY ("school_id", "fee_structure_item_id") REFERENCES "fee_structure_items"("school_id", "id");
ALTER TABLE "fee_structure_item_terms" ADD CONSTRAINT "fee_structure_item_terms_school_term_fkey"
  FOREIGN KEY ("school_id", "academic_term_id") REFERENCES "academic_terms"("school_id", "id");
ALTER TABLE "fee_payment_schedules" ADD CONSTRAINT "fee_payment_schedules_school_item_fkey"
  FOREIGN KEY ("school_id", "fee_structure_item_id") REFERENCES "fee_structure_items"("school_id", "id");
ALTER TABLE "fee_payment_schedule_installment_templates" ADD CONSTRAINT "fee_payment_schedule_installment_templates_school_schedule_fkey"
  FOREIGN KEY ("school_id", "fee_payment_schedule_id") REFERENCES "fee_payment_schedules"("school_id", "id");
ALTER TABLE "student_fees" ADD CONSTRAINT "student_fees_school_student_fkey"
  FOREIGN KEY ("school_id", "student_id") REFERENCES "students"("school_id", "id");
ALTER TABLE "student_fees" ADD CONSTRAINT "student_fees_school_item_fkey"
  FOREIGN KEY ("school_id", "fee_structure_item_id") REFERENCES "fee_structure_items"("school_id", "id");
ALTER TABLE "student_fees" ADD CONSTRAINT "student_fees_school_academic_term_fkey"
  FOREIGN KEY ("school_id", "academic_term_id") REFERENCES "academic_terms"("school_id", "id");
ALTER TABLE "installments" ADD CONSTRAINT "installments_school_student_fee_fkey"
  FOREIGN KEY ("school_id", "student_fee_id") REFERENCES "student_fees"("school_id", "id");
ALTER TABLE "fee_adjustments" ADD CONSTRAINT "fee_adjustments_school_student_fee_fkey"
  FOREIGN KEY ("school_id", "student_fee_id") REFERENCES "student_fees"("school_id", "id");
ALTER TABLE "fee_adjustments" ADD CONSTRAINT "fee_adjustments_school_approved_by_user_fkey"
  FOREIGN KEY ("school_id", "approved_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "student_credits" ADD CONSTRAINT "student_credits_school_student_fkey"
  FOREIGN KEY ("school_id", "student_id") REFERENCES "students"("school_id", "id");
ALTER TABLE "student_credits" ADD CONSTRAINT "student_credits_school_source_payment_fkey"
  FOREIGN KEY ("school_id", "source_payment_id") REFERENCES "payments"("school_id", "id");

-- identity-tenancy domain
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_school_user_fkey"
  FOREIGN KEY ("school_id", "user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_school_assigned_by_user_fkey"
  FOREIGN KEY ("school_id", "assigned_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "school_audit_logs" ADD CONSTRAINT "school_audit_logs_school_actor_user_fkey"
  FOREIGN KEY ("school_id", "actor_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "school_audit_logs" ADD CONSTRAINT "school_audit_logs_school_corrects_log_fkey"
  FOREIGN KEY ("school_id", "corrects_audit_log_id") REFERENCES "school_audit_logs"("school_id", "id");

-- people domain
ALTER TABLE "student_parents" ADD CONSTRAINT "student_parents_school_student_fkey"
  FOREIGN KEY ("school_id", "student_id") REFERENCES "students"("school_id", "id");
ALTER TABLE "student_parents" ADD CONSTRAINT "student_parents_school_parent_fkey"
  FOREIGN KEY ("school_id", "parent_id") REFERENCES "parents"("school_id", "id");
ALTER TABLE "staff" ADD CONSTRAINT "staff_school_user_fkey"
  FOREIGN KEY ("school_id", "user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "staff" ADD CONSTRAINT "staff_school_status_changed_by_user_fkey"
  FOREIGN KEY ("school_id", "status_changed_by_user_id") REFERENCES "users"("school_id", "id");

-- payments-receipts domain
ALTER TABLE "payments" ADD CONSTRAINT "payments_school_student_fkey"
  FOREIGN KEY ("school_id", "student_id") REFERENCES "students"("school_id", "id");
ALTER TABLE "payments" ADD CONSTRAINT "payments_school_recorded_by_user_fkey"
  FOREIGN KEY ("school_id", "recorded_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "payments" ADD CONSTRAINT "payments_school_voided_by_user_fkey"
  FOREIGN KEY ("school_id", "voided_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "receipts" ADD CONSTRAINT "receipts_school_payment_fkey"
  FOREIGN KEY ("school_id", "payment_id") REFERENCES "payments"("school_id", "id");
ALTER TABLE "receipts" ADD CONSTRAINT "receipts_school_academic_year_fkey"
  FOREIGN KEY ("school_id", "academic_year_id") REFERENCES "academic_years"("school_id", "id");
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_school_payment_fkey"
  FOREIGN KEY ("school_id", "payment_id") REFERENCES "payments"("school_id", "id");
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_school_student_credit_fkey"
  FOREIGN KEY ("school_id", "student_credit_id") REFERENCES "student_credits"("school_id", "id");
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_school_installment_fkey"
  FOREIGN KEY ("school_id", "installment_id") REFERENCES "installments"("school_id", "id");
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_school_allocated_by_user_fkey"
  FOREIGN KEY ("school_id", "allocated_by_user_id") REFERENCES "users"("school_id", "id");

-- subscription-billing domain (school-owned side only -- ServicePlans and
-- its child config tables have no school_id to pin against)
ALTER TABLE "subscription_plan_change_requests" ADD CONSTRAINT "subscription_plan_change_requests_school_requested_by_user_fkey"
  FOREIGN KEY ("school_id", "requested_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "term_operation_confirmations" ADD CONSTRAINT "term_operation_confirmations_school_academic_term_fkey"
  FOREIGN KEY ("school_id", "academic_term_id") REFERENCES "academic_terms"("school_id", "id");
ALTER TABLE "term_operation_confirmations" ADD CONSTRAINT "term_operation_confirmations_school_confirmed_by_user_fkey"
  FOREIGN KEY ("school_id", "confirmed_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "population_snapshots" ADD CONSTRAINT "population_snapshots_school_term_operation_confirmation_fkey"
  FOREIGN KEY ("school_id", "term_operation_confirmation_id") REFERENCES "term_operation_confirmations"("school_id", "id");
ALTER TABLE "population_snapshot_disputes" ADD CONSTRAINT "population_snapshot_disputes_school_snapshot_fkey"
  FOREIGN KEY ("school_id", "population_snapshot_id") REFERENCES "population_snapshots"("school_id", "id");
ALTER TABLE "population_snapshot_disputes" ADD CONSTRAINT "population_snapshot_disputes_school_raised_by_user_fkey"
  FOREIGN KEY ("school_id", "raised_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "subscription_invoices" ADD CONSTRAINT "subscription_invoices_school_snapshot_fkey"
  FOREIGN KEY ("school_id", "population_snapshot_id") REFERENCES "population_snapshots"("school_id", "id");
ALTER TABLE "invoice_adjustments" ADD CONSTRAINT "invoice_adjustments_school_invoice_fkey"
  FOREIGN KEY ("school_id", "subscription_invoice_id") REFERENCES "subscription_invoices"("school_id", "id");
ALTER TABLE "subscription_payments" ADD CONSTRAINT "subscription_payments_school_invoice_fkey"
  FOREIGN KEY ("school_id", "subscription_invoice_id") REFERENCES "subscription_invoices"("school_id", "id");
-- subscription_payments.subscription_plan_change_request_id stays a plain
-- FK, per the spec's own field table ("FK -> SubscriptionPlanChangeRequests.id",
-- no "composite with school_id" noted there, unlike every other FK on this
-- table) -- not an oversight, the doc itself doesn't ask for it.

-- import domain
ALTER TABLE "import_batches" ADD CONSTRAINT "import_batches_school_uploaded_by_user_fkey"
  FOREIGN KEY ("school_id", "uploaded_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "import_batches" ADD CONSTRAINT "import_batches_school_confirmed_by_user_fkey"
  FOREIGN KEY ("school_id", "confirmed_by_user_id") REFERENCES "users"("school_id", "id");
ALTER TABLE "import_row_results" ADD CONSTRAINT "import_row_results_school_batch_fkey"
  FOREIGN KEY ("school_id", "import_batch_id") REFERENCES "import_batches"("school_id", "id");

-- export domain
ALTER TABLE "school_export_jobs" ADD CONSTRAINT "school_export_jobs_school_requested_by_user_fkey"
  FOREIGN KEY ("school_id", "requested_by_user_id") REFERENCES "users"("school_id", "id");

-- =============================================================================
-- 3a. CHECK constraints -- single-row rules
-- =============================================================================

-- identity-tenancy-domain-model.md §13: at most one of actor_user_id /
-- actor_platform_user_id may be populated (both null is a valid system
-- event).
ALTER TABLE "school_audit_logs" ADD CONSTRAINT "school_audit_logs_actor_exclusive_chk"
  CHECK (NOT ("actor_user_id" IS NOT NULL AND "actor_platform_user_id" IS NOT NULL));

-- payments-receipts-domain-model.md §20.3: voided_reason/voided_by_user_id/
-- voided_at move together with status = VOIDED, never independently.
ALTER TABLE "payments" ADD CONSTRAINT "payments_voided_fields_together_chk"
  CHECK (
    ("status" = 'VOIDED' AND "voided_reason" IS NOT NULL AND "voided_by_user_id" IS NOT NULL AND "voided_at" IS NOT NULL)
    OR
    ("status" <> 'VOIDED' AND "voided_reason" IS NULL AND "voided_by_user_id" IS NULL AND "voided_at" IS NULL)
  );

-- payments-receipts-domain-model.md §20.4: exactly one of payment_id /
-- student_credit_id is set on a PaymentAllocations row.
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_exactly_one_source_chk"
  CHECK ((("payment_id" IS NOT NULL)::int + ("student_credit_id" IS NOT NULL)::int) = 1);

-- subscription-billing-domain-model.md §11: exactly one of
-- subscription_invoice_id / subscription_plan_change_request_id is set.
ALTER TABLE "subscription_payments" ADD CONSTRAINT "subscription_payments_exactly_one_target_chk"
  CHECK ((("subscription_invoice_id" IS NOT NULL)::int + ("subscription_plan_change_request_id" IS NOT NULL)::int) = 1);

-- NOT IMPLEMENTED: restriction_stage_definitions.disabled_feature_keys must
-- never include a reserved full-suspension-baseline feature key
-- (subscription-billing-domain-model.md §3/§16.8). No migration-level CHECK
-- is written here because no literal feature-key string has been confirmed
-- anywhere in the specs -- §3 describes the reserved set narratively
-- ("view-only student records", "settling the subscription", etc.), not as
-- a fixed list of machine keys. Writing a CHECK against invented key
-- strings would bake in values nobody has actually decided. Once the
-- application's feature-key vocabulary is confirmed (the same catalogue
-- §23.2 of the export domain already depends on for Permissions/
-- PlatformPermissions), add:
--   ALTER TABLE "restriction_stage_definitions" ADD CONSTRAINT
--     "restriction_stage_definitions_no_reserved_keys_chk"
--     CHECK (NOT ("disabled_feature_keys" ?| ARRAY['<reserved-key-1>', '<reserved-key-2>', ...]));

-- =============================================================================
-- 3b. CHECK constraints requiring multi-row validation -- deferred
-- constraint triggers, since a plain single-row CHECK cannot aggregate
-- across a table's other rows.
-- =============================================================================

-- fees-domain-model.md §4: FeePaymentScheduleInstallmentTemplate.percentage
-- values for one fee_payment_schedule_id must sum to exactly 100.00.
CREATE OR REPLACE FUNCTION check_fee_payment_schedule_percentage_sum()
RETURNS trigger AS $fn$
DECLARE
  v_schedule_id uuid;
  v_sum numeric(7,2);
BEGIN
  v_schedule_id := COALESCE(NEW."fee_payment_schedule_id", OLD."fee_payment_schedule_id");

  SELECT COALESCE(SUM("percentage"), 0) INTO v_sum
  FROM "fee_payment_schedule_installment_templates"
  WHERE "fee_payment_schedule_id" = v_schedule_id;

  IF v_sum <> 100.00 THEN
    RAISE EXCEPTION 'fee_payment_schedule_installment_templates: percentages for fee_payment_schedule_id % sum to %%, must sum to 100.00',
      v_schedule_id, v_sum;
  END IF;

  RETURN NULL;
END;
$fn$ LANGUAGE plpgsql;

CREATE CONSTRAINT TRIGGER "fee_payment_schedule_percentage_sum_chk"
AFTER INSERT OR UPDATE OR DELETE ON "fee_payment_schedule_installment_templates"
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION check_fee_payment_schedule_percentage_sum();

-- subscription-billing-domain-model.md §16.7/§2: PricingTierDefinitions
-- bands for one (service_plan_id, population_type) must be contiguous
-- (each band's min_count = previous band's max_count + 1) with exactly one
-- open-ended (max_count IS NULL) top tier.
CREATE OR REPLACE FUNCTION check_pricing_tier_definitions_contiguous()
RETURNS trigger AS $fn$
DECLARE
  v_service_plan_id uuid;
  v_population_type "population_type";
  v_rec record;
  v_expected_min integer := NULL;
  v_seen_open_ended boolean := false;
  v_open_ended_count integer := 0;
  v_row_count integer;
BEGIN
  v_service_plan_id := COALESCE(NEW."service_plan_id", OLD."service_plan_id");
  v_population_type := COALESCE(NEW."population_type", OLD."population_type");

  SELECT count(*) INTO v_row_count
  FROM "pricing_tier_definitions"
  WHERE "service_plan_id" = v_service_plan_id AND "population_type" = v_population_type;

  IF v_row_count = 0 THEN
    RETURN NULL; -- last row for this group was just deleted; nothing to validate
  END IF;

  FOR v_rec IN
    SELECT "min_count", "max_count"
    FROM "pricing_tier_definitions"
    WHERE "service_plan_id" = v_service_plan_id AND "population_type" = v_population_type
    ORDER BY "min_count"
  LOOP
    IF v_seen_open_ended THEN
      RAISE EXCEPTION 'pricing_tier_definitions: service_plan_id %, population_type %: the open-ended tier must be the highest tier (no tiers may follow it)',
        v_service_plan_id, v_population_type;
    END IF;

    IF v_expected_min IS NOT NULL AND v_rec."min_count" <> v_expected_min THEN
      RAISE EXCEPTION 'pricing_tier_definitions: service_plan_id %, population_type %: tiers are not contiguous (expected min_count %, got %)',
        v_service_plan_id, v_population_type, v_expected_min, v_rec."min_count";
    END IF;

    IF v_rec."max_count" IS NULL THEN
      v_open_ended_count := v_open_ended_count + 1;
      v_seen_open_ended := true;
    ELSE
      v_expected_min := v_rec."max_count" + 1;
    END IF;
  END LOOP;

  IF v_open_ended_count <> 1 THEN
    RAISE EXCEPTION 'pricing_tier_definitions: service_plan_id %, population_type %: must have exactly one open-ended (max_count IS NULL) tier, found %',
      v_service_plan_id, v_population_type, v_open_ended_count;
  END IF;

  RETURN NULL;
END;
$fn$ LANGUAGE plpgsql;

CREATE CONSTRAINT TRIGGER "pricing_tier_definitions_contiguous_chk"
AFTER INSERT OR UPDATE OR DELETE ON "pricing_tier_definitions"
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION check_pricing_tier_definitions_contiguous();

-- =============================================================================
-- 3c. Non-overlap GIST EXCLUDE constraint
-- =============================================================================

-- academic-management-domain-model.md §17.3: AcademicTerms within the same
-- AcademicYear must be non-overlapping and sequential -- a system
-- constraint, not just application convention.
ALTER TABLE "academic_terms" ADD CONSTRAINT "academic_terms_no_overlap_excl"
  EXCLUDE USING gist (
    "academic_year_id" WITH =,
    daterange("start_date", "end_date", '[]') WITH &&
  );

-- =============================================================================
-- 4. Partial unique indexes
-- =============================================================================

-- academic-management-domain-model.md §17.6: at most one CURRENT
-- AcademicYear per school.
CREATE UNIQUE INDEX "academic_years_one_current_per_school"
  ON "academic_years" ("school_id")
  WHERE "status" = 'CURRENT';

-- academic-management-domain-model.md §17.1: at most one ACTIVE/ON_LEAVE
-- Enrollment per student.
CREATE UNIQUE INDEX "enrollments_one_active_per_student"
  ON "enrollments" ("student_id")
  WHERE "status" IN ('ACTIVE', 'ON_LEAVE');

-- people-domain-model.md §18.4: exactly one primary-contact StudentParents
-- row per student.
CREATE UNIQUE INDEX "student_parents_one_primary_per_student"
  ON "student_parents" ("student_id")
  WHERE "is_primary_contact";

-- fees-domain-model.md §8: "does this student have unapplied credit"
-- lookup index, narrowed to unconsumed credit rows.
CREATE INDEX "student_credits_unconsumed_by_school_student"
  ON "student_credits" ("school_id", "student_id")
  WHERE "remaining_amount" > 0;

-- =============================================================================
-- 5. Row-Level Security
-- =============================================================================

-- Database roles. Best-effort: wrapped so this migration does not hard-fail
-- on a managed Postgres host that restricts CREATE ROLE to a separate
-- superuser bootstrap step outside the app's own migration pipeline -- if
-- so, an operator must run this section once, manually, with sufficient
-- privilege, before the policies below have any effect.
--   app_role        -- the role the application's normal runtime traffic
--                       connects as (directly, or as a member of this
--                       role). Not a superuser, does not own any table.
--                       FORCE ROW LEVEL SECURITY applies to it on every
--                       school-owned table below.
--   migrations_role -- BYPASSRLS, used only for migrations/admin tasks,
--                       never embedded in application runtime config
--                       (identity-tenancy-domain-model.md, "Row-Level
--                       Security (RLS)", access context 4).
-- Passwords/login configuration are deployment-specific and are not set
-- here -- that belongs to each environment's own secrets management, not a
-- migration file.
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_role') THEN
    CREATE ROLE "app_role" NOLOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'migrations_role') THEN
    CREATE ROLE "migrations_role" NOLOGIN BYPASSRLS;
  END IF;
EXCEPTION WHEN insufficient_privilege THEN
  RAISE NOTICE 'Skipping app_role/migrations_role creation -- insufficient privilege. An operator with CREATE ROLE privilege must run this section manually before RLS below has any effect for non-superuser connections.';
END
$do$;

GRANT USAGE ON SCHEMA "public" TO "app_role";

-- Tenant context: set once per transaction via
--   SET LOCAL app.current_school_id = '<uuid>';
-- current_setting(..., true) returns NULL when unset, so a missing tenant
-- context compares school_id = NULL, which matches nothing -- fail-closed
-- by construction, not by a default-allow policy that happens to be unset.

-- Schools itself is never RLS-protected -- it IS the scope every other
-- policy keys on (identity-tenancy-domain-model.md §1).

-- Standard tenant policy, applied identically to every ordinary
-- school-owned table: FORCE ROW LEVEL SECURITY, one FOR ALL policy scoped
-- to the session's current_school_id, covering SELECT/INSERT/UPDATE/DELETE
-- alike. school_audit_logs is handled separately below (append-only: no
-- UPDATE/DELETE policy, no UPDATE/DELETE grant).
DO $do$
DECLARE
  t text;
  tenant_tables text[] := ARRAY[
    'school_settings', 'users', 'user_roles',
    'students', 'parents', 'student_parents', 'staff',
    'academic_years', 'academic_terms', 'classes', 'enrollments',
    'fee_categories', 'fee_structures', 'fee_structure_items',
    'fee_structure_item_terms', 'fee_payment_schedules',
    'fee_payment_schedule_installment_templates', 'student_fees',
    'installments', 'fee_adjustments', 'student_credits',
    'payments', 'receipts', 'payment_allocations',
    'school_subscriptions', 'subscription_plan_change_requests',
    'term_operation_confirmations', 'population_snapshots',
    'population_snapshot_disputes', 'subscription_invoices',
    'invoice_adjustments', 'subscription_payments',
    'manual_platform_restrictions',
    'import_batches', 'import_row_results',
    'school_export_jobs'
  ];
BEGIN
  FOREACH t IN ARRAY tenant_tables LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR ALL USING ("school_id" = current_setting(''app.current_school_id'', true)::uuid) WITH CHECK ("school_id" = current_setting(''app.current_school_id'', true)::uuid)',
      t || '_tenant_isolation', t
    );
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON %I TO "app_role"', t);
  END LOOP;
END
$do$;

-- school_audit_logs: append-only (identity-tenancy-domain-model.md §13).
-- Separate SELECT and INSERT policies, no UPDATE/DELETE policy at all, and
-- the app role is granted INSERT/SELECT only -- never UPDATE or DELETE, so
-- even a bug that tried to update/delete a row would be rejected at the
-- grant level before RLS is even consulted.
ALTER TABLE "school_audit_logs" ENABLE ROW LEVEL SECURITY;
ALTER TABLE "school_audit_logs" FORCE ROW LEVEL SECURITY;

CREATE POLICY "school_audit_logs_tenant_select" ON "school_audit_logs"
  FOR SELECT
  USING ("school_id" = current_setting('app.current_school_id', true)::uuid);

CREATE POLICY "school_audit_logs_tenant_insert" ON "school_audit_logs"
  FOR INSERT
  WITH CHECK ("school_id" = current_setting('app.current_school_id', true)::uuid);

GRANT SELECT, INSERT ON "school_audit_logs" TO "app_role";

-- platform_audit_logs: same append-only discipline, but platform-global
-- (no school_id, no RLS -- identity-tenancy-domain-model.md §14). The
-- append-only guarantee here is grant-level only.
GRANT SELECT, INSERT ON "platform_audit_logs" TO "app_role";

-- Platform-global config/identity tables: no RLS (not tenant-partitioned),
-- access governed by permission checks in the application layer, not by a
-- school_id policy. Still grant ordinary read/write so app_role can use
-- them at all -- identity tables intentionally exclude DELETE (users,
-- platform_users, etc. are soft-lifecycled via status, never hard-deleted,
-- per identity-tenancy-domain-model.md §1/§3/§8).
GRANT SELECT ON "roles", "permissions", "role_permissions" TO "app_role";
GRANT SELECT, INSERT, UPDATE ON "platform_users", "platform_roles", "platform_permissions",
  "platform_user_roles", "platform_role_permissions" TO "app_role";
GRANT SELECT, INSERT, UPDATE ON "service_plans", "pricing_tier_definitions",
  "restriction_stage_definitions" TO "app_role";
GRANT SELECT, INSERT, UPDATE, DELETE ON "platform_export_jobs" TO "app_role";
GRANT SELECT, INSERT, UPDATE ON "schools" TO "app_role";
