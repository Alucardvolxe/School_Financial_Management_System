
-- CreateSchema
CREATE SCHEMA IF NOT EXISTS "public";

-- CreateEnum
CREATE TYPE "academic_year_status" AS ENUM ('UPCOMING', 'CURRENT', 'CLOSED');

-- CreateEnum
CREATE TYPE "enrollment_status" AS ENUM ('ACTIVE', 'ON_LEAVE', 'WITHDRAWN', 'GRADUATED', 'COMPLETED', 'TRANSFERRED_OUT');

-- CreateEnum
CREATE TYPE "enrollment_type" AS ENUM ('INITIAL', 'PROMOTION', 'TRANSFER', 'REPEAT');

-- CreateEnum
CREATE TYPE "school_export_type" AS ENUM ('STUDENT_RECORDS', 'CLASS_LISTS', 'ACADEMIC_DATA', 'FEE_STRUCTURES_AND_OBLIGATIONS', 'PAYMENT_HISTORY_AND_RECEIPTS', 'OUTSTANDING_BALANCES', 'SCHOLARSHIPS_AND_DISCOUNTS', 'STAFF_RECORDS', 'FINANCIAL_SUMMARIES');

-- CreateEnum
CREATE TYPE "platform_export_type" AS ENUM ('REGISTERED_SCHOOLS', 'SCHOOL_ACTIVITY_SUMMARIES', 'PLATFORM_USAGE_STATISTICS', 'PLATFORM_AUDIT_LOGS', 'PLATFORM_FINANCIAL_RECORDS');

-- CreateEnum
CREATE TYPE "export_format" AS ENUM ('CSV', 'XLSX', 'PDF', 'JSON');

-- CreateEnum
CREATE TYPE "export_job_status" AS ENUM ('QUEUED', 'PROCESSING', 'COMPLETED', 'FAILED', 'EXPIRED');

-- CreateEnum
CREATE TYPE "fee_frequency" AS ENUM ('ANNUAL', 'PER_TERM', 'ONE_TIME', 'CUSTOM');

-- CreateEnum
CREATE TYPE "fee_adjustment_type" AS ENUM ('SCHOLARSHIP_DISCOUNT', 'WAIVER', 'CORRECTION');

-- CreateEnum
CREATE TYPE "school_status" AS ENUM ('PENDING_APPROVAL', 'ACTIVE', 'SUSPENDED', 'DEACTIVATED');

-- CreateEnum
CREATE TYPE "user_status" AS ENUM ('ACTIVE', 'INVITED', 'SUSPENDED', 'DEACTIVATED');

-- CreateEnum
CREATE TYPE "platform_user_status" AS ENUM ('ACTIVE', 'INVITED', 'SUSPENDED', 'DEACTIVATED');

-- CreateEnum
CREATE TYPE "import_type" AS ENUM ('STUDENT_ONBOARDING', 'ACADEMIC_PROMOTION');

-- CreateEnum
CREATE TYPE "import_batch_status" AS ENUM ('UPLOADED', 'VALIDATING', 'PREVIEW_READY', 'QUEUED', 'PROCESSING', 'COMPLETED', 'COMPLETED_WITH_ERRORS', 'FAILED');

-- CreateEnum
CREATE TYPE "import_row_status" AS ENUM ('PENDING', 'VALID', 'INVALID', 'DUPLICATE', 'COMMITTED');

-- CreateEnum
CREATE TYPE "payment_method" AS ENUM ('BANK_TRANSFER', 'MOBILE_MONEY', 'CASH', 'CHEQUE', 'OTHER');

-- CreateEnum
CREATE TYPE "payment_status" AS ENUM ('RECORDED', 'VOIDED');

-- CreateEnum
CREATE TYPE "gender_type" AS ENUM ('MALE', 'FEMALE');

-- CreateEnum
CREATE TYPE "boarding_type" AS ENUM ('DAY', 'BOARDING');

-- CreateEnum
CREATE TYPE "relationship_type" AS ENUM ('MOTHER', 'FATHER', 'GUARDIAN', 'OTHER');

-- CreateEnum
CREATE TYPE "staff_status" AS ENUM ('EMPLOYED', 'ON_LEAVE', 'SUSPENDED', 'TERMINATED');

-- CreateEnum
CREATE TYPE "pricing_model" AS ENUM ('PER_UNIT', 'TIERED');

-- CreateEnum
CREATE TYPE "population_type" AS ENUM ('STUDENT', 'STAFF');

-- CreateEnum
CREATE TYPE "restriction_stage" AS ENUM ('NORMAL', 'GRACE_PERIOD', 'SUSPENDED');

-- CreateEnum
CREATE TYPE "plan_change_type" AS ENUM ('UPGRADE', 'DOWNGRADE');

-- CreateEnum
CREATE TYPE "plan_change_status" AS ENUM ('PENDING_APPROVAL', 'APPROVED_AWAITING_PAYMENT', 'ACTIVE', 'EXPIRED', 'REJECTED');

-- CreateEnum
CREATE TYPE "term_operation_status" AS ENUM ('PENDING_CONFIRMATION', 'CONFIRMED_OPERATED', 'CONFIRMED_NOT_OPERATED', 'ASSUMED_OPERATED_TIMEOUT');

-- CreateEnum
CREATE TYPE "snapshot_status" AS ENUM ('CAPTURED', 'UNDER_REVIEW', 'DISPUTED', 'LOCKED');

-- CreateEnum
CREATE TYPE "dispute_status" AS ENUM ('OPEN', 'RESOLVED_VIA_RECOUNT', 'RESOLVED_UPHELD_ORIGINAL', 'UNRESOLVED_AT_LOCK');

-- CreateEnum
CREATE TYPE "invoice_status" AS ENUM ('FINALIZED', 'PAID', 'OVERDUE', 'VOIDED', 'CORRECTED');

-- CreateEnum
CREATE TYPE "subscription_payment_method" AS ENUM ('BANK_TRANSFER', 'MOBILE_MONEY', 'CASH', 'CHEQUE', 'OTHER');

-- CreateEnum
CREATE TYPE "subscription_payment_status" AS ENUM ('RECORDED', 'VOIDED');

-- CreateTable
CREATE TABLE "academic_years" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "status" "academic_year_status" NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "academic_years_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "academic_terms" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "academic_year_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "start_date" DATE NOT NULL,
    "end_date" DATE NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "academic_terms_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "classes" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "academic_year_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "classes_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "enrollments" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "student_id" UUID NOT NULL,
    "class_id" UUID NOT NULL,
    "status" "enrollment_status" NOT NULL,
    "enrollment_type" "enrollment_type" NOT NULL,
    "status_reason" TEXT,
    "status_changed_at" TIMESTAMPTZ NOT NULL,
    "status_changed_by_user_id" UUID,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "enrollments_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "school_export_jobs" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "export_type" "school_export_type" NOT NULL,
    "format" "export_format" NOT NULL,
    "filters" JSONB,
    "status" "export_job_status" NOT NULL,
    "requested_by_user_id" UUID NOT NULL,
    "requested_at" TIMESTAMPTZ NOT NULL,
    "completed_at" TIMESTAMPTZ,
    "file_storage_key" TEXT,
    "expires_at" TIMESTAMPTZ,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "school_export_jobs_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "platform_export_jobs" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "export_type" "platform_export_type" NOT NULL,
    "format" "export_format" NOT NULL,
    "filters" JSONB,
    "status" "export_job_status" NOT NULL,
    "requested_by_platform_user_id" UUID NOT NULL,
    "requested_at" TIMESTAMPTZ NOT NULL,
    "completed_at" TIMESTAMPTZ,
    "file_storage_key" TEXT,
    "expires_at" TIMESTAMPTZ,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "platform_export_jobs_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "fee_categories" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "fee_categories_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "fee_structures" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "academic_year_id" UUID NOT NULL,
    "class_id" UUID NOT NULL,
    "name" TEXT,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "fee_structures_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "fee_structure_items" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "fee_structure_id" UUID NOT NULL,
    "fee_category_id" UUID NOT NULL,
    "name" TEXT NOT NULL,
    "amount" DECIMAL(12,2) NOT NULL,
    "frequency" "fee_frequency" NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "fee_structure_items_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "fee_structure_item_terms" (
    "school_id" UUID NOT NULL,
    "fee_structure_item_id" UUID NOT NULL,
    "academic_term_id" UUID NOT NULL,

    CONSTRAINT "fee_structure_item_terms_pkey" PRIMARY KEY ("fee_structure_item_id","academic_term_id")
);

-- CreateTable
CREATE TABLE "fee_payment_schedules" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "fee_structure_item_id" UUID NOT NULL,
    "installment_count" SMALLINT NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "fee_payment_schedules_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "fee_payment_schedule_installment_templates" (
    "school_id" UUID NOT NULL,
    "fee_payment_schedule_id" UUID NOT NULL,
    "sequence_number" SMALLINT NOT NULL,
    "percentage" DECIMAL(5,2) NOT NULL,
    "due_date_offset_days" INTEGER NOT NULL,

    CONSTRAINT "fee_payment_schedule_installment_templates_pkey" PRIMARY KEY ("fee_payment_schedule_id","sequence_number")
);

-- CreateTable
CREATE TABLE "student_fees" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "student_id" UUID NOT NULL,
    "fee_structure_item_id" UUID NOT NULL,
    "academic_term_id" UUID,
    "amount" DECIMAL(12,2) NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "student_fees_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "installments" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "student_fee_id" UUID NOT NULL,
    "sequence_number" SMALLINT NOT NULL,
    "amount" DECIMAL(12,2) NOT NULL,
    "due_date" DATE NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "installments_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "fee_adjustments" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "student_fee_id" UUID NOT NULL,
    "adjustment_type" "fee_adjustment_type" NOT NULL,
    "amount" DECIMAL(12,2),
    "reason" TEXT NOT NULL,
    "approved_by_user_id" UUID NOT NULL,
    "approved_at" TIMESTAMPTZ NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "fee_adjustments_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "student_credits" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "student_id" UUID NOT NULL,
    "amount" DECIMAL(12,2) NOT NULL,
    "remaining_amount" DECIMAL(12,2) NOT NULL,
    "source_payment_id" UUID NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "student_credits_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "schools" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "name" TEXT NOT NULL,
    "slug" TEXT NOT NULL,
    "status" "school_status" NOT NULL,
    "status_reason" TEXT,
    "status_changed_at" TIMESTAMPTZ,
    "status_changed_by_platform_user_id" UUID,
    "country_code" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "schools_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "school_settings" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "currency_code" TEXT NOT NULL,
    "timezone" TEXT NOT NULL,
    "academic_year_start_month" SMALLINT,
    "receipt_number_prefix" TEXT,

    CONSTRAINT "school_settings_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "users" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "email" TEXT,
    "password_hash" TEXT,
    "full_name" TEXT NOT NULL,
    "status" "user_status" NOT NULL,
    "last_login_at" TIMESTAMPTZ,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "users_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "roles" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "name" TEXT NOT NULL,

    CONSTRAINT "roles_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "permissions" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "key" TEXT NOT NULL,
    "description" TEXT NOT NULL,
    "category" TEXT,

    CONSTRAINT "permissions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "user_roles" (
    "school_id" UUID NOT NULL,
    "user_id" UUID NOT NULL,
    "role_id" UUID NOT NULL,
    "assigned_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "assigned_by_user_id" UUID,

    CONSTRAINT "user_roles_pkey" PRIMARY KEY ("user_id","role_id")
);

-- CreateTable
CREATE TABLE "role_permissions" (
    "role_id" UUID NOT NULL,
    "permission_id" UUID NOT NULL,

    CONSTRAINT "role_permissions_pkey" PRIMARY KEY ("role_id","permission_id")
);

-- CreateTable
CREATE TABLE "platform_users" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "email" TEXT NOT NULL,
    "password_hash" TEXT,
    "full_name" TEXT NOT NULL,
    "status" "platform_user_status" NOT NULL,
    "last_login_at" TIMESTAMPTZ,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "platform_users_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "platform_roles" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "name" TEXT NOT NULL,

    CONSTRAINT "platform_roles_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "platform_permissions" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "key" TEXT NOT NULL,
    "description" TEXT NOT NULL,
    "category" TEXT,

    CONSTRAINT "platform_permissions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "platform_user_roles" (
    "platform_user_id" UUID NOT NULL,
    "platform_role_id" UUID NOT NULL,
    "assigned_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "assigned_by_platform_user_id" UUID,

    CONSTRAINT "platform_user_roles_pkey" PRIMARY KEY ("platform_user_id","platform_role_id")
);

-- CreateTable
CREATE TABLE "platform_role_permissions" (
    "platform_role_id" UUID NOT NULL,
    "platform_permission_id" UUID NOT NULL,

    CONSTRAINT "platform_role_permissions_pkey" PRIMARY KEY ("platform_role_id","platform_permission_id")
);

-- CreateTable
CREATE TABLE "school_audit_logs" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "actor_user_id" UUID,
    "actor_platform_user_id" UUID,
    "action" TEXT NOT NULL,
    "target_type" TEXT NOT NULL,
    "target_id" UUID,
    "corrects_audit_log_id" UUID,
    "context" JSONB,
    "occurred_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "school_audit_logs_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "platform_audit_logs" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "actor_platform_user_id" UUID,
    "action" TEXT NOT NULL,
    "target_type" TEXT NOT NULL,
    "target_id" UUID,
    "affected_school_id" UUID,
    "corrects_audit_log_id" UUID,
    "context" JSONB,
    "occurred_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "platform_audit_logs_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "import_batches" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "import_type" "import_type" NOT NULL,
    "file_name" TEXT NOT NULL,
    "file_storage_key" TEXT NOT NULL,
    "status" "import_batch_status" NOT NULL,
    "total_row_count" INTEGER,
    "valid_row_count" INTEGER,
    "skipped_row_count" INTEGER,
    "uploaded_by_user_id" UUID NOT NULL,
    "uploaded_at" TIMESTAMPTZ NOT NULL,
    "confirmed_by_user_id" UUID,
    "confirmed_at" TIMESTAMPTZ,
    "processing_started_at" TIMESTAMPTZ,
    "processing_completed_at" TIMESTAMPTZ,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "import_batches_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "import_row_results" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "import_batch_id" UUID NOT NULL,
    "row_number" INTEGER NOT NULL,
    "raw_data" JSONB NOT NULL,
    "status" "import_row_status" NOT NULL,
    "errors" JSONB,
    "created_entity_type" TEXT,
    "created_entity_id" UUID,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "import_row_results_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "payments" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "student_id" UUID NOT NULL,
    "amount" DECIMAL(12,2) NOT NULL,
    "payment_date" DATE NOT NULL,
    "method" "payment_method" NOT NULL,
    "reference" TEXT,
    "recorded_by_user_id" UUID NOT NULL,
    "recorded_at" TIMESTAMPTZ NOT NULL,
    "status" "payment_status" NOT NULL DEFAULT 'RECORDED',
    "voided_reason" TEXT,
    "voided_by_user_id" UUID,
    "voided_at" TIMESTAMPTZ,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "payments_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "receipts" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "payment_id" UUID NOT NULL,
    "academic_year_id" UUID NOT NULL,
    "sequence_number" INTEGER NOT NULL,
    "issued_at" TIMESTAMPTZ NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "receipts_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "payment_allocations" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "payment_id" UUID,
    "student_credit_id" UUID,
    "installment_id" UUID NOT NULL,
    "amount" DECIMAL(12,2) NOT NULL,
    "allocated_by_user_id" UUID NOT NULL,
    "allocated_at" TIMESTAMPTZ NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "payment_allocations_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "students" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "admission_number" TEXT NOT NULL,
    "first_name" TEXT NOT NULL,
    "surname" TEXT NOT NULL,
    "other_name" TEXT,
    "gender" "gender_type" NOT NULL,
    "date_of_birth" DATE,
    "nationality" TEXT,
    "hometown" TEXT,
    "religion" TEXT,
    "lives_with" TEXT,
    "phone_number" TEXT,
    "email" TEXT,
    "date_of_admission" DATE,
    "start_date" DATE,
    "boarding" "boarding_type" NOT NULL DEFAULT 'DAY',
    "scholarship" BOOLEAN NOT NULL DEFAULT false,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "students_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "parents" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "full_name" TEXT NOT NULL,
    "phone_number" TEXT,
    "email" TEXT,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "parents_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "student_parents" (
    "school_id" UUID NOT NULL,
    "student_id" UUID NOT NULL,
    "parent_id" UUID NOT NULL,
    "relationship_type" "relationship_type" NOT NULL,
    "is_primary_contact" BOOLEAN NOT NULL DEFAULT false,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "student_parents_pkey" PRIMARY KEY ("student_id","parent_id")
);

-- CreateTable
CREATE TABLE "staff" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "user_id" UUID,
    "position" TEXT NOT NULL,
    "first_name" TEXT NOT NULL,
    "surname" TEXT NOT NULL,
    "other_name" TEXT,
    "gender" "gender_type" NOT NULL,
    "date_of_birth" DATE,
    "phone_number" TEXT,
    "email" TEXT,
    "hire_date" DATE NOT NULL,
    "status" "staff_status" NOT NULL DEFAULT 'EMPLOYED',
    "status_reason" TEXT,
    "status_changed_at" TIMESTAMPTZ NOT NULL,
    "status_changed_by_user_id" UUID,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "staff_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "service_plans" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "name" TEXT NOT NULL,
    "student_pricing_model" "pricing_model" NOT NULL,
    "student_per_unit_rate" DECIMAL(12,2),
    "staff_pricing_model" "pricing_model" NOT NULL,
    "staff_per_unit_rate" DECIMAL(12,2),
    "trial_terms" SMALLINT NOT NULL,
    "grace_period_days" SMALLINT NOT NULL,
    "is_active" BOOLEAN NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "service_plans_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "pricing_tier_definitions" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "service_plan_id" UUID NOT NULL,
    "population_type" "population_type" NOT NULL,
    "min_count" INTEGER NOT NULL,
    "max_count" INTEGER,
    "price" DECIMAL(12,2) NOT NULL,

    CONSTRAINT "pricing_tier_definitions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "restriction_stage_definitions" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "service_plan_id" UUID NOT NULL,
    "stage_order" SMALLINT NOT NULL,
    "name" TEXT NOT NULL,
    "duration_days" SMALLINT,
    "disabled_feature_keys" JSONB NOT NULL,

    CONSTRAINT "restriction_stage_definitions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "school_subscriptions" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "service_plan_id" UUID NOT NULL,
    "trial_terms_total" SMALLINT NOT NULL,
    "trial_terms_consumed" SMALLINT NOT NULL,
    "restriction_stage" "restriction_stage" NOT NULL,
    "restriction_stage_entered_at" TIMESTAMPTZ NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "school_subscriptions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "subscription_plan_change_requests" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "requested_service_plan_id" UUID NOT NULL,
    "change_type" "plan_change_type" NOT NULL,
    "status" "plan_change_status" NOT NULL,
    "requested_by_user_id" UUID NOT NULL,
    "requested_at" TIMESTAMPTZ NOT NULL,
    "reviewed_by_platform_user_id" UUID,
    "reviewed_at" TIMESTAMPTZ,
    "prorated_amount" DECIMAL(12,2),
    "payment_deadline" TIMESTAMPTZ,
    "effective_at" TIMESTAMPTZ,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "subscription_plan_change_requests_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "term_operation_confirmations" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "academic_term_id" UUID NOT NULL,
    "status" "term_operation_status" NOT NULL,
    "auto_flagged_at" TIMESTAMPTZ NOT NULL,
    "confirmed_by_user_id" UUID,
    "confirmed_at" TIMESTAMPTZ,
    "flagged_for_platform_review" BOOLEAN NOT NULL,
    "platform_reviewed_by_platform_user_id" UUID,
    "platform_reviewed_at" TIMESTAMPTZ,

    CONSTRAINT "term_operation_confirmations_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "population_snapshots" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "term_operation_confirmation_id" UUID NOT NULL,
    "status" "snapshot_status" NOT NULL,
    "student_count" INTEGER NOT NULL,
    "staff_count" INTEGER NOT NULL,
    "captured_at" TIMESTAMPTZ NOT NULL,
    "review_deadline" TIMESTAMPTZ,
    "locked_at" TIMESTAMPTZ,
    "flagged_for_platform_review" BOOLEAN NOT NULL,

    CONSTRAINT "population_snapshots_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "population_snapshot_disputes" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "population_snapshot_id" UUID NOT NULL,
    "school_id" UUID NOT NULL,
    "raised_by_user_id" UUID NOT NULL,
    "raised_at" TIMESTAMPTZ NOT NULL,
    "reason" TEXT NOT NULL,
    "status" "dispute_status" NOT NULL,
    "verified_by_platform_user_id" UUID,
    "verified_at" TIMESTAMPTZ,
    "recounted_student_count" INTEGER,
    "recounted_staff_count" INTEGER,
    "resolved_at" TIMESTAMPTZ,

    CONSTRAINT "population_snapshot_disputes_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "subscription_invoices" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "population_snapshot_id" UUID NOT NULL,
    "service_plan_id" UUID NOT NULL,
    "student_charge" DECIMAL(12,2) NOT NULL,
    "staff_charge" DECIMAL(12,2) NOT NULL,
    "total_amount" DECIMAL(12,2) NOT NULL,
    "status" "invoice_status" NOT NULL,
    "finalized_at" TIMESTAMPTZ NOT NULL,
    "payment_deadline" TIMESTAMPTZ NOT NULL,
    "paid_at" TIMESTAMPTZ,

    CONSTRAINT "subscription_invoices_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "invoice_adjustments" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "subscription_invoice_id" UUID NOT NULL,
    "school_id" UUID NOT NULL,
    "adjustment_amount" DECIMAL(12,2) NOT NULL,
    "reason" TEXT NOT NULL,
    "created_by_platform_user_id" UUID NOT NULL,
    "created_at" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "invoice_adjustments_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "subscription_payments" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "subscription_invoice_id" UUID,
    "subscription_plan_change_request_id" UUID,
    "amount" DECIMAL(12,2) NOT NULL,
    "method" "subscription_payment_method" NOT NULL,
    "reference" TEXT,
    "recorded_by_platform_user_id" UUID NOT NULL,
    "recorded_at" TIMESTAMPTZ NOT NULL,
    "status" "subscription_payment_status" NOT NULL,

    CONSTRAINT "subscription_payments_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "manual_platform_restrictions" (
    "id" UUID NOT NULL DEFAULT gen_random_uuid(),
    "school_id" UUID NOT NULL,
    "restricted_feature_keys" JSONB NOT NULL,
    "reason" TEXT NOT NULL,
    "imposed_by_platform_user_id" UUID NOT NULL,
    "imposed_at" TIMESTAMPTZ NOT NULL,
    "lifted_by_platform_user_id" UUID,
    "lifted_at" TIMESTAMPTZ,

    CONSTRAINT "manual_platform_restrictions_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "academic_years_school_id_id_key" ON "academic_years"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "academic_terms_school_id_id_key" ON "academic_terms"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "classes_school_id_id_key" ON "classes"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "classes_school_id_academic_year_id_name_key" ON "classes"("school_id", "academic_year_id", "name");

-- CreateIndex
CREATE UNIQUE INDEX "enrollments_school_id_id_key" ON "enrollments"("school_id", "id");

-- CreateIndex
CREATE INDEX "school_export_jobs_school_id_status_idx" ON "school_export_jobs"("school_id", "status");

-- CreateIndex
CREATE UNIQUE INDEX "school_export_jobs_school_id_id_key" ON "school_export_jobs"("school_id", "id");

-- CreateIndex
CREATE INDEX "platform_export_jobs_status_idx" ON "platform_export_jobs"("status");

-- CreateIndex
CREATE UNIQUE INDEX "fee_categories_school_id_id_key" ON "fee_categories"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "fee_categories_school_id_name_key" ON "fee_categories"("school_id", "name");

-- CreateIndex
CREATE UNIQUE INDEX "fee_structures_school_id_id_key" ON "fee_structures"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "fee_structures_school_id_academic_year_id_class_id_key" ON "fee_structures"("school_id", "academic_year_id", "class_id");

-- CreateIndex
CREATE UNIQUE INDEX "fee_structure_items_school_id_id_key" ON "fee_structure_items"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "fee_payment_schedules_fee_structure_item_id_key" ON "fee_payment_schedules"("fee_structure_item_id");

-- CreateIndex
CREATE UNIQUE INDEX "fee_payment_schedules_school_id_id_key" ON "fee_payment_schedules"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "fee_payment_schedules_school_id_fee_structure_item_id_key" ON "fee_payment_schedules"("school_id", "fee_structure_item_id");

-- CreateIndex
CREATE UNIQUE INDEX "student_fees_school_id_id_key" ON "student_fees"("school_id", "id");

-- CreateIndex
CREATE INDEX "installments_school_id_due_date_idx" ON "installments"("school_id", "due_date");

-- CreateIndex
CREATE UNIQUE INDEX "installments_school_id_id_key" ON "installments"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "installments_student_fee_id_sequence_number_key" ON "installments"("student_fee_id", "sequence_number");

-- CreateIndex
CREATE UNIQUE INDEX "fee_adjustments_school_id_id_key" ON "fee_adjustments"("school_id", "id");

-- CreateIndex
CREATE INDEX "student_credits_school_id_student_id_idx" ON "student_credits"("school_id", "student_id");

-- CreateIndex
CREATE UNIQUE INDEX "student_credits_school_id_id_key" ON "student_credits"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "schools_slug_key" ON "schools"("slug");

-- CreateIndex
CREATE INDEX "schools_status_idx" ON "schools"("status");

-- CreateIndex
CREATE UNIQUE INDEX "school_settings_school_id_key" ON "school_settings"("school_id");

-- CreateIndex
CREATE UNIQUE INDEX "users_school_id_id_key" ON "users"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "users_school_id_email_key" ON "users"("school_id", "email");

-- CreateIndex
CREATE UNIQUE INDEX "roles_name_key" ON "roles"("name");

-- CreateIndex
CREATE UNIQUE INDEX "permissions_key_key" ON "permissions"("key");

-- CreateIndex
CREATE INDEX "user_roles_school_id_role_id_idx" ON "user_roles"("school_id", "role_id");

-- CreateIndex
CREATE UNIQUE INDEX "platform_users_email_key" ON "platform_users"("email");

-- CreateIndex
CREATE UNIQUE INDEX "platform_roles_name_key" ON "platform_roles"("name");

-- CreateIndex
CREATE UNIQUE INDEX "platform_permissions_key_key" ON "platform_permissions"("key");

-- CreateIndex
CREATE INDEX "school_audit_logs_school_id_occurred_at_idx" ON "school_audit_logs"("school_id", "occurred_at" DESC);

-- CreateIndex
CREATE INDEX "school_audit_logs_school_id_target_type_target_id_idx" ON "school_audit_logs"("school_id", "target_type", "target_id");

-- CreateIndex
CREATE UNIQUE INDEX "school_audit_logs_school_id_id_key" ON "school_audit_logs"("school_id", "id");

-- CreateIndex
CREATE INDEX "platform_audit_logs_occurred_at_idx" ON "platform_audit_logs"("occurred_at" DESC);

-- CreateIndex
CREATE INDEX "platform_audit_logs_affected_school_id_occurred_at_idx" ON "platform_audit_logs"("affected_school_id", "occurred_at" DESC);

-- CreateIndex
CREATE INDEX "import_batches_school_id_status_idx" ON "import_batches"("school_id", "status");

-- CreateIndex
CREATE UNIQUE INDEX "import_batches_school_id_id_key" ON "import_batches"("school_id", "id");

-- CreateIndex
CREATE INDEX "import_row_results_import_batch_id_status_idx" ON "import_row_results"("import_batch_id", "status");

-- CreateIndex
CREATE UNIQUE INDEX "import_row_results_school_id_id_key" ON "import_row_results"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "import_row_results_import_batch_id_row_number_key" ON "import_row_results"("import_batch_id", "row_number");

-- CreateIndex
CREATE INDEX "payments_school_id_student_id_idx" ON "payments"("school_id", "student_id");

-- CreateIndex
CREATE UNIQUE INDEX "payments_school_id_id_key" ON "payments"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "receipts_payment_id_key" ON "receipts"("payment_id");

-- CreateIndex
CREATE UNIQUE INDEX "receipts_school_id_id_key" ON "receipts"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "receipts_school_id_academic_year_id_sequence_number_key" ON "receipts"("school_id", "academic_year_id", "sequence_number");

-- CreateIndex
CREATE INDEX "payment_allocations_installment_id_idx" ON "payment_allocations"("installment_id");

-- CreateIndex
CREATE INDEX "payment_allocations_payment_id_idx" ON "payment_allocations"("payment_id");

-- CreateIndex
CREATE INDEX "payment_allocations_student_credit_id_idx" ON "payment_allocations"("student_credit_id");

-- CreateIndex
CREATE UNIQUE INDEX "payment_allocations_school_id_id_key" ON "payment_allocations"("school_id", "id");

-- CreateIndex
CREATE INDEX "students_school_id_idx" ON "students"("school_id");

-- CreateIndex
CREATE UNIQUE INDEX "students_school_id_id_key" ON "students"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "students_school_id_admission_number_key" ON "students"("school_id", "admission_number");

-- CreateIndex
CREATE INDEX "parents_school_id_idx" ON "parents"("school_id");

-- CreateIndex
CREATE UNIQUE INDEX "parents_school_id_id_key" ON "parents"("school_id", "id");

-- CreateIndex
CREATE INDEX "student_parents_parent_id_idx" ON "student_parents"("parent_id");

-- CreateIndex
CREATE UNIQUE INDEX "staff_user_id_key" ON "staff"("user_id");

-- CreateIndex
CREATE INDEX "staff_school_id_idx" ON "staff"("school_id");

-- CreateIndex
CREATE UNIQUE INDEX "staff_school_id_id_key" ON "staff"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "staff_school_id_user_id_key" ON "staff"("school_id", "user_id");

-- CreateIndex
CREATE UNIQUE INDEX "service_plans_name_key" ON "service_plans"("name");

-- CreateIndex
CREATE INDEX "pricing_tier_definitions_service_plan_id_population_type_mi_idx" ON "pricing_tier_definitions"("service_plan_id", "population_type", "min_count");

-- CreateIndex
CREATE UNIQUE INDEX "restriction_stage_definitions_service_plan_id_stage_order_key" ON "restriction_stage_definitions"("service_plan_id", "stage_order");

-- CreateIndex
CREATE UNIQUE INDEX "school_subscriptions_school_id_key" ON "school_subscriptions"("school_id");

-- CreateIndex
CREATE INDEX "subscription_plan_change_requests_school_id_status_idx" ON "subscription_plan_change_requests"("school_id", "status");

-- CreateIndex
CREATE UNIQUE INDEX "term_operation_confirmations_school_id_id_key" ON "term_operation_confirmations"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "term_operation_confirmations_school_id_academic_term_id_key" ON "term_operation_confirmations"("school_id", "academic_term_id");

-- CreateIndex
CREATE UNIQUE INDEX "population_snapshots_term_operation_confirmation_id_key" ON "population_snapshots"("term_operation_confirmation_id");

-- CreateIndex
CREATE UNIQUE INDEX "population_snapshots_school_id_id_key" ON "population_snapshots"("school_id", "id");

-- CreateIndex
CREATE UNIQUE INDEX "subscription_invoices_population_snapshot_id_key" ON "subscription_invoices"("population_snapshot_id");

-- CreateIndex
CREATE INDEX "subscription_invoices_school_id_status_idx" ON "subscription_invoices"("school_id", "status");

-- CreateIndex
CREATE INDEX "subscription_invoices_payment_deadline_idx" ON "subscription_invoices"("payment_deadline");

-- CreateIndex
CREATE UNIQUE INDEX "subscription_invoices_school_id_id_key" ON "subscription_invoices"("school_id", "id");

-- CreateIndex
CREATE INDEX "subscription_payments_subscription_invoice_id_idx" ON "subscription_payments"("subscription_invoice_id");

-- AddForeignKey
ALTER TABLE "academic_years" ADD CONSTRAINT "academic_years_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "academic_terms" ADD CONSTRAINT "academic_terms_academic_year_id_fkey" FOREIGN KEY ("academic_year_id") REFERENCES "academic_years"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "classes" ADD CONSTRAINT "classes_academic_year_id_fkey" FOREIGN KEY ("academic_year_id") REFERENCES "academic_years"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "enrollments" ADD CONSTRAINT "enrollments_student_id_fkey" FOREIGN KEY ("student_id") REFERENCES "students"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "enrollments" ADD CONSTRAINT "enrollments_class_id_fkey" FOREIGN KEY ("class_id") REFERENCES "classes"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "enrollments" ADD CONSTRAINT "enrollments_status_changed_by_user_id_fkey" FOREIGN KEY ("status_changed_by_user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_export_jobs" ADD CONSTRAINT "school_export_jobs_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_export_jobs" ADD CONSTRAINT "school_export_jobs_requested_by_user_id_fkey" FOREIGN KEY ("requested_by_user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "platform_export_jobs" ADD CONSTRAINT "platform_export_jobs_requested_by_platform_user_id_fkey" FOREIGN KEY ("requested_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_structures" ADD CONSTRAINT "fee_structures_academic_year_id_fkey" FOREIGN KEY ("academic_year_id") REFERENCES "academic_years"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_structures" ADD CONSTRAINT "fee_structures_class_id_fkey" FOREIGN KEY ("class_id") REFERENCES "classes"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_structure_items" ADD CONSTRAINT "fee_structure_items_fee_structure_id_fkey" FOREIGN KEY ("fee_structure_id") REFERENCES "fee_structures"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_structure_items" ADD CONSTRAINT "fee_structure_items_fee_category_id_fkey" FOREIGN KEY ("fee_category_id") REFERENCES "fee_categories"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_structure_item_terms" ADD CONSTRAINT "fee_structure_item_terms_fee_structure_item_id_fkey" FOREIGN KEY ("fee_structure_item_id") REFERENCES "fee_structure_items"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_structure_item_terms" ADD CONSTRAINT "fee_structure_item_terms_academic_term_id_fkey" FOREIGN KEY ("academic_term_id") REFERENCES "academic_terms"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_payment_schedules" ADD CONSTRAINT "fee_payment_schedules_fee_structure_item_id_fkey" FOREIGN KEY ("fee_structure_item_id") REFERENCES "fee_structure_items"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_payment_schedule_installment_templates" ADD CONSTRAINT "fee_payment_schedule_installment_templates_fee_payment_sch_fkey" FOREIGN KEY ("fee_payment_schedule_id") REFERENCES "fee_payment_schedules"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "student_fees" ADD CONSTRAINT "student_fees_student_id_fkey" FOREIGN KEY ("student_id") REFERENCES "students"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "student_fees" ADD CONSTRAINT "student_fees_fee_structure_item_id_fkey" FOREIGN KEY ("fee_structure_item_id") REFERENCES "fee_structure_items"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "student_fees" ADD CONSTRAINT "student_fees_academic_term_id_fkey" FOREIGN KEY ("academic_term_id") REFERENCES "academic_terms"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "installments" ADD CONSTRAINT "installments_student_fee_id_fkey" FOREIGN KEY ("student_fee_id") REFERENCES "student_fees"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_adjustments" ADD CONSTRAINT "fee_adjustments_student_fee_id_fkey" FOREIGN KEY ("student_fee_id") REFERENCES "student_fees"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "fee_adjustments" ADD CONSTRAINT "fee_adjustments_approved_by_user_id_fkey" FOREIGN KEY ("approved_by_user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "student_credits" ADD CONSTRAINT "student_credits_student_id_fkey" FOREIGN KEY ("student_id") REFERENCES "students"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "student_credits" ADD CONSTRAINT "student_credits_source_payment_id_fkey" FOREIGN KEY ("source_payment_id") REFERENCES "payments"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "schools" ADD CONSTRAINT "schools_status_changed_by_platform_user_id_fkey" FOREIGN KEY ("status_changed_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_settings" ADD CONSTRAINT "school_settings_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "users" ADD CONSTRAINT "users_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_role_id_fkey" FOREIGN KEY ("role_id") REFERENCES "roles"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "user_roles" ADD CONSTRAINT "user_roles_assigned_by_user_id_fkey" FOREIGN KEY ("assigned_by_user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "role_permissions" ADD CONSTRAINT "role_permissions_role_id_fkey" FOREIGN KEY ("role_id") REFERENCES "roles"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "role_permissions" ADD CONSTRAINT "role_permissions_permission_id_fkey" FOREIGN KEY ("permission_id") REFERENCES "permissions"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "platform_user_roles" ADD CONSTRAINT "platform_user_roles_platform_user_id_fkey" FOREIGN KEY ("platform_user_id") REFERENCES "platform_users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "platform_user_roles" ADD CONSTRAINT "platform_user_roles_platform_role_id_fkey" FOREIGN KEY ("platform_role_id") REFERENCES "platform_roles"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "platform_role_permissions" ADD CONSTRAINT "platform_role_permissions_platform_role_id_fkey" FOREIGN KEY ("platform_role_id") REFERENCES "platform_roles"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "platform_role_permissions" ADD CONSTRAINT "platform_role_permissions_platform_permission_id_fkey" FOREIGN KEY ("platform_permission_id") REFERENCES "platform_permissions"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_audit_logs" ADD CONSTRAINT "school_audit_logs_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_audit_logs" ADD CONSTRAINT "school_audit_logs_actor_user_id_fkey" FOREIGN KEY ("actor_user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_audit_logs" ADD CONSTRAINT "school_audit_logs_actor_platform_user_id_fkey" FOREIGN KEY ("actor_platform_user_id") REFERENCES "platform_users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_audit_logs" ADD CONSTRAINT "school_audit_logs_corrects_audit_log_id_fkey" FOREIGN KEY ("corrects_audit_log_id") REFERENCES "school_audit_logs"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "platform_audit_logs" ADD CONSTRAINT "platform_audit_logs_actor_platform_user_id_fkey" FOREIGN KEY ("actor_platform_user_id") REFERENCES "platform_users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "platform_audit_logs" ADD CONSTRAINT "platform_audit_logs_affected_school_id_fkey" FOREIGN KEY ("affected_school_id") REFERENCES "schools"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "platform_audit_logs" ADD CONSTRAINT "platform_audit_logs_corrects_audit_log_id_fkey" FOREIGN KEY ("corrects_audit_log_id") REFERENCES "platform_audit_logs"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "import_batches" ADD CONSTRAINT "import_batches_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "import_batches" ADD CONSTRAINT "import_batches_uploaded_by_user_id_fkey" FOREIGN KEY ("uploaded_by_user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "import_batches" ADD CONSTRAINT "import_batches_confirmed_by_user_id_fkey" FOREIGN KEY ("confirmed_by_user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "import_row_results" ADD CONSTRAINT "import_row_results_import_batch_id_fkey" FOREIGN KEY ("import_batch_id") REFERENCES "import_batches"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "payments" ADD CONSTRAINT "payments_student_id_fkey" FOREIGN KEY ("student_id") REFERENCES "students"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "payments" ADD CONSTRAINT "payments_recorded_by_user_id_fkey" FOREIGN KEY ("recorded_by_user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "payments" ADD CONSTRAINT "payments_voided_by_user_id_fkey" FOREIGN KEY ("voided_by_user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "receipts" ADD CONSTRAINT "receipts_payment_id_fkey" FOREIGN KEY ("payment_id") REFERENCES "payments"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "receipts" ADD CONSTRAINT "receipts_academic_year_id_fkey" FOREIGN KEY ("academic_year_id") REFERENCES "academic_years"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_payment_id_fkey" FOREIGN KEY ("payment_id") REFERENCES "payments"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_student_credit_id_fkey" FOREIGN KEY ("student_credit_id") REFERENCES "student_credits"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_installment_id_fkey" FOREIGN KEY ("installment_id") REFERENCES "installments"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "payment_allocations" ADD CONSTRAINT "payment_allocations_allocated_by_user_id_fkey" FOREIGN KEY ("allocated_by_user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "students" ADD CONSTRAINT "students_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "parents" ADD CONSTRAINT "parents_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "student_parents" ADD CONSTRAINT "student_parents_student_id_fkey" FOREIGN KEY ("student_id") REFERENCES "students"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "student_parents" ADD CONSTRAINT "student_parents_parent_id_fkey" FOREIGN KEY ("parent_id") REFERENCES "parents"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "staff" ADD CONSTRAINT "staff_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "staff" ADD CONSTRAINT "staff_user_id_fkey" FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "staff" ADD CONSTRAINT "staff_status_changed_by_user_id_fkey" FOREIGN KEY ("status_changed_by_user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "pricing_tier_definitions" ADD CONSTRAINT "pricing_tier_definitions_service_plan_id_fkey" FOREIGN KEY ("service_plan_id") REFERENCES "service_plans"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "restriction_stage_definitions" ADD CONSTRAINT "restriction_stage_definitions_service_plan_id_fkey" FOREIGN KEY ("service_plan_id") REFERENCES "service_plans"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_subscriptions" ADD CONSTRAINT "school_subscriptions_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "school_subscriptions" ADD CONSTRAINT "school_subscriptions_service_plan_id_fkey" FOREIGN KEY ("service_plan_id") REFERENCES "service_plans"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_plan_change_requests" ADD CONSTRAINT "subscription_plan_change_requests_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_plan_change_requests" ADD CONSTRAINT "subscription_plan_change_requests_requested_service_plan_i_fkey" FOREIGN KEY ("requested_service_plan_id") REFERENCES "service_plans"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_plan_change_requests" ADD CONSTRAINT "subscription_plan_change_requests_requested_by_user_id_fkey" FOREIGN KEY ("requested_by_user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_plan_change_requests" ADD CONSTRAINT "subscription_plan_change_requests_reviewed_by_platform_use_fkey" FOREIGN KEY ("reviewed_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "term_operation_confirmations" ADD CONSTRAINT "term_operation_confirmations_academic_term_id_fkey" FOREIGN KEY ("academic_term_id") REFERENCES "academic_terms"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "term_operation_confirmations" ADD CONSTRAINT "term_operation_confirmations_confirmed_by_user_id_fkey" FOREIGN KEY ("confirmed_by_user_id") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "term_operation_confirmations" ADD CONSTRAINT "term_operation_confirmations_platform_reviewed_by_platform_fkey" FOREIGN KEY ("platform_reviewed_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "population_snapshots" ADD CONSTRAINT "population_snapshots_term_operation_confirmation_id_fkey" FOREIGN KEY ("term_operation_confirmation_id") REFERENCES "term_operation_confirmations"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "population_snapshot_disputes" ADD CONSTRAINT "population_snapshot_disputes_population_snapshot_id_fkey" FOREIGN KEY ("population_snapshot_id") REFERENCES "population_snapshots"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "population_snapshot_disputes" ADD CONSTRAINT "population_snapshot_disputes_raised_by_user_id_fkey" FOREIGN KEY ("raised_by_user_id") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "population_snapshot_disputes" ADD CONSTRAINT "population_snapshot_disputes_verified_by_platform_user_id_fkey" FOREIGN KEY ("verified_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_invoices" ADD CONSTRAINT "subscription_invoices_population_snapshot_id_fkey" FOREIGN KEY ("population_snapshot_id") REFERENCES "population_snapshots"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_invoices" ADD CONSTRAINT "subscription_invoices_service_plan_id_fkey" FOREIGN KEY ("service_plan_id") REFERENCES "service_plans"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "invoice_adjustments" ADD CONSTRAINT "invoice_adjustments_subscription_invoice_id_fkey" FOREIGN KEY ("subscription_invoice_id") REFERENCES "subscription_invoices"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "invoice_adjustments" ADD CONSTRAINT "invoice_adjustments_created_by_platform_user_id_fkey" FOREIGN KEY ("created_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_payments" ADD CONSTRAINT "subscription_payments_subscription_invoice_id_fkey" FOREIGN KEY ("subscription_invoice_id") REFERENCES "subscription_invoices"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_payments" ADD CONSTRAINT "subscription_payments_subscription_plan_change_request_id_fkey" FOREIGN KEY ("subscription_plan_change_request_id") REFERENCES "subscription_plan_change_requests"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "subscription_payments" ADD CONSTRAINT "subscription_payments_recorded_by_platform_user_id_fkey" FOREIGN KEY ("recorded_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "manual_platform_restrictions" ADD CONSTRAINT "manual_platform_restrictions_school_id_fkey" FOREIGN KEY ("school_id") REFERENCES "schools"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "manual_platform_restrictions" ADD CONSTRAINT "manual_platform_restrictions_imposed_by_platform_user_id_fkey" FOREIGN KEY ("imposed_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "manual_platform_restrictions" ADD CONSTRAINT "manual_platform_restrictions_lifted_by_platform_user_id_fkey" FOREIGN KEY ("lifted_by_platform_user_id") REFERENCES "platform_users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

