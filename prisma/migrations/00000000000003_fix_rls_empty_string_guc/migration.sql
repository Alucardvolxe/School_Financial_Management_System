-- Fix: once a connection's app.current_school_id custom GUC has been set
-- via set_config(..., true) (SET LOCAL semantics) at least once, it does
-- NOT revert to "undefined" (current_setting(..., true) = NULL) after the
-- setting transaction ends -- it reverts to '' (empty string), since a
-- custom GUC, once created, always exists for the rest of the session/
-- pooled connection. Every RLS policy here cast
-- current_setting('app.current_school_id', true)::uuid directly, so on any
-- connection that had previously handled a tenant request, a later
-- platform-side request (schoolId = null, no SET LOCAL issued) hit
-- `invalid input syntax for type uuid: ""` instead of the intended
-- fail-closed "matches nothing" -- a 500, not a silent cross-tenant leak,
-- but not the intended behavior either, and it broke the very test that
-- was added to prove this fail-closed design works (issue #15).
--
-- Fix: wrap the cast in NULLIF(..., '') so a blank GUC reads as SQL NULL,
-- which "school_id = NULL" never matches -- fail-closed, without relying
-- on connection-pool history.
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
    EXECUTE format('DROP POLICY IF EXISTS %I ON %I', t || '_tenant_isolation', t);
    EXECUTE format(
      'CREATE POLICY %I ON %I FOR ALL USING ("school_id" = NULLIF(current_setting(''app.current_school_id'', true), '''')::uuid) WITH CHECK ("school_id" = NULLIF(current_setting(''app.current_school_id'', true), '''')::uuid)',
      t || '_tenant_isolation', t
    );
  END LOOP;
END
$do$;

DROP POLICY IF EXISTS "school_audit_logs_tenant_select" ON "school_audit_logs";
CREATE POLICY "school_audit_logs_tenant_select" ON "school_audit_logs"
  FOR SELECT
  USING ("school_id" = NULLIF(current_setting('app.current_school_id', true), '')::uuid);

DROP POLICY IF EXISTS "school_audit_logs_tenant_insert" ON "school_audit_logs";
CREATE POLICY "school_audit_logs_tenant_insert" ON "school_audit_logs"
  FOR INSERT
  WITH CHECK ("school_id" = NULLIF(current_setting('app.current_school_id', true), '')::uuid);
