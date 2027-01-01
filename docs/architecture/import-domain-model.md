# Import domain model

Status: **Proposed, pending review.** Nothing here is implemented. No Prisma schema, SQL migration or application code should be generated from this document until it has been formally reviewed. This covers the business-rule narrative *and* the field-level entity specification for `ImportBatches`, `ImportRowResults` ([`SOURCE_OF_TRUTH.md` §6.5](./SOURCE_OF_TRUTH.md#65-import-domain)). Every business-rule question raised in this domain is resolved (§22.1–§22.3).

This domain is referenced by, and reconciles, several already-confirmed decisions from other domains: promotion-import matching on `Students.admission_number` ([`academic-management-domain-model.md`](./academic-management-domain-model.md) §17.10), the `New Entry` → `enrollment_type = INITIAL` default mapping (§17.11), and the real sample file (`docs/Students.xls`) used as this project's concrete reference for what a student-onboarding import actually looks like.

---

### 22.1 ImportErrors folded into ImportRowResults

Status: **Confirmed**

There is no separate `ImportErrors` table. Each `ImportRowResults` row carries its own outcome `status` plus an `errors` field (a `jsonb` array, since one row can fail multiple validations at once — e.g. a row missing `gender` *and* duplicating another row's `admission_number` in the same batch) — not a child table of individual error rows.

This was chosen over a separate `ImportErrors` entity because a row's errors are fundamentally a property of that row's outcome, not an independent concept with its own lifecycle — the same reasoning already applied to merging `Teachers` into `Staff` (people-domain-model.md §18.1) and to `PaymentAllocations` covering both payment- and credit-sourced allocations in one table (payments-receipts-domain-model.md §20.4): don't split something into two tables when nothing about the second half needs to exist independently of the first. A separate table would only be justified by a concrete need for structured, cross-batch error analytics (error codes, severities, frequency reporting across schools) — no such need has been identified yet, and one can be added later without disturbing `ImportRowResults`' own shape if it ever is.

### 22.2 Processing is a background job, not synchronous

Status: **Confirmed**

After user confirmation (step 6 of source-of-truth §6.5's workflow), committing the batch's validated rows (step 7, "controlled processing") runs as a background job, not synchronously within the confirming HTTP request. `ImportBatches.status` tracks progress through an explicit state machine (e.g. `QUEUED`, `PROCESSING`, `COMPLETED`, `FAILED`), and the UI polls or is notified when the job finishes rather than holding the request open for the whole batch.

This was chosen over synchronous processing because a real roster can run into the hundreds of rows (the sample file alone has 174), and processing each row involves several dependent writes — matching against `Students.admission_number`, creating or updating `Enrollments`, generating `StudentFees` where applicable — that add up to real latency; holding an HTTP request open for that risks a timeout with no way to know whether the batch actually finished. It also matches how this project already treats other multi-step, potentially-slow operations as service-driven state machines rather than request-bound work (e.g. subscription-billing's automatic restriction-stage progression, source-of-truth §16.8).

**Validation and preview (steps 2–5), by contrast, remain synchronous** — parsing the file, checking columns, and running row-level validation to produce the preview don't need the background-job treatment; only the actual commit (creating real `Students`/`Enrollments`/`StudentFees` rows) does. This distinction isn't arbitrary: validation is read-only and bounded by file-parsing speed, while processing performs the batch's actual writes.

### 22.3 Partial processing: commit valid rows, skip and report the rest

Status: **Confirmed**

Processing commits every row that passed validation; a row that failed (duplicate `admission_number`, a missing required field, an unmatched promotion identifier) is skipped — not committed, not silently dropped either — and appears in the batch's results report with its `errors` (§22.1). A batch that finishes with some rows skipped reaches `ImportBatches.status = COMPLETED_WITH_ERRORS`, distinct from a clean `COMPLETED` (every row committed) and from `FAILED` (processing itself failed as an operation, e.g. a database error mid-batch — not the same thing as some rows having validation errors).

This was chosen over all-or-nothing processing because it matches how an administrator actually works with a real roster file: the sample data (`docs/Students.xls`) has 174 rows, and rejecting the entire batch over a handful of bad ones (a duplicate admission number, a missing gender) would force re-uploading and re-validating 170+ good rows just to fix 2–3 — real friction with no corresponding benefit. The administrator can instead fix just the skipped rows in the source file and re-import a small follow-up batch covering only those, while the valid majority is already committed.

---

## Entity specification

Scope: `ImportBatches`, `ImportRowResults`. Both are school-owned (carry `school_id`, RLS-protected).

Conventions follow [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md)'s conventions section: UUID primary keys, `snake_case` database naming, `created_at`/`updated_at` on mutable entities, composite unique `(school_id, id)` wherever a later table needs a tenant-safe composite foreign key back to it.

This domain depends on `Students`/`Enrollments` (academic-management-domain-model.md, people-domain-model.md) as the *targets* of a committed import row, referenced loosely (see `ImportRowResults.created_entity_id` below) rather than as a hard foreign key, since which table a row targets depends on `import_type`.

---

### 1. `ImportBatches`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `import_type` | enum `import_type` | yes | `STUDENT_ONBOARDING`, `ACADEMIC_PROMOTION` (source-of-truth §6.5). **Not treated as "no fixed catalogue" data**, unlike `ServicePlans`/`Classes`/`FeeCategories` elsewhere in this project — a design choice worth flagging explicitly: this enum selects which validation/commit code path the import service runs, not just a display category, so a new value requires a code change (a new service implementation) regardless of whether it's also a schema enum value or a configurable row. Future types (staff, parent, fee imports — source-of-truth §6.5) are added the same way |
| `file_name` | text | yes | Original uploaded filename, for display |
| `file_storage_key` | text | yes | Pointer into private object storage. The storage provider itself is source-of-truth §12's still-open "File storage" item — this column exists regardless of which provider is eventually chosen |
| `status` | enum `import_batch_status` | yes | `UPLOADED`, `VALIDATING`, `PREVIEW_READY`, `QUEUED`, `PROCESSING`, `COMPLETED`, `COMPLETED_WITH_ERRORS`, `FAILED` — covers the full source-of-truth §6.5 workflow (upload through results), confirmed in full here: the pre-confirmation stages (`UPLOADED` → `VALIDATING` → `PREVIEW_READY`) are synchronous (§22.2); confirmation moves a `PREVIEW_READY` batch to `QUEUED`, and the background job takes it through `PROCESSING` to one of the three terminal states (§22.2, §22.3) |
| `total_row_count` | integer | no | Populated once validation completes (`PREVIEW_READY`) |
| `valid_row_count` | integer | no | Populated once validation completes |
| `skipped_row_count` | integer | no | Populated once processing completes — rows left `INVALID`/`DUPLICATE` (§22.3) |
| `uploaded_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | yes | |
| `uploaded_at` | timestamptz | yes | |
| `confirmed_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | no | Set when the user confirms processing (step 6) |
| `confirmed_at` | timestamptz | no | |
| `processing_started_at` | timestamptz | no | |
| `processing_completed_at` | timestamptz | no | |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for `ImportRowResults`' composite FK); composite FKs to `Users`; index `(school_id, status)` for "what's in progress" dashboards.

RLS: school-owned; standard tenant policy. Writes to `status` and the processing timestamps restricted to the upload/validation/processing services, not a generic update path.

---

### 2. `ImportRowResults`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `import_batch_id` | uuid (composite FK → `ImportBatches(school_id, id)`) | yes | |
| `row_number` | integer | yes | 1-based position in the source file, for user-facing error reporting ("row 47: missing gender") |
| `raw_data` | jsonb | yes | The row's parsed values as originally read from the file — kept for preview display and post-hoc debugging, independent of whatever gets committed |
| `status` | enum `import_row_status` | yes | `PENDING` (not yet validated), `VALID` (passed validation, will be committed), `INVALID` (failed a validation rule), `DUPLICATE` (matches an existing record, or another row in the same file, unexpectedly), `COMMITTED` (successfully processed). No separate `SKIPPED` state — `INVALID`/`DUPLICATE` already mean "won't be committed," and that's reflected in the results report without a fourth, redundant terminal state |
| `errors` | jsonb | no | Array of error messages — §22.1. Required (non-empty, application-enforced) when `status` is `INVALID` or `DUPLICATE`; null when `VALID`/`COMMITTED` |
| `created_entity_type` | text | no | e.g. `"Students"`, `"Enrollments"` — which table `created_entity_id` points into. Loose, not a FK, since the target table depends on `import_type` (`STUDENT_ONBOARDING` creates `Students`; `ACADEMIC_PROMOTION` creates `Enrollments` against an existing, matched student, per academic-management-domain-model.md §17.10) |
| `created_entity_id` | uuid | no | Set only when `status = COMMITTED`; null otherwise. A documented intended target (per `created_entity_type`), not an enforceable FK — genuinely polymorphic (its target table varies by `import_type`), unlike this project's other "loose reference" cases (e.g. subscription-billing's `TermOperationConfirmations.academic_term_id`, which was loose only until the academic domain was specified and is now a real composite FK, §6 there) which were always headed toward a single fixed target |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)`; composite FK to `ImportBatches`; index `(import_batch_id, status)` for building the results report; unique `(import_batch_id, row_number)`.

RLS: school-owned; standard tenant policy. Writes restricted to the validation/processing services.

---

## Security considerations

### Tenant isolation

Both tables are school-owned and follow the same three-layer isolation model used throughout this project: trusted server-side `school_id` scoping, a composite foreign key from `ImportRowResults` to `ImportBatches`, and RLS as a database-level backstop.

### Audit granularity: batch-level, not per-row

A completed (or failed) `ImportBatches` run produces one `SchoolAuditLogs` entry summarizing the outcome (counts committed/skipped, who confirmed it, when processing finished) — not one audit entry per `ImportRowResults` row. This is a deliberate granularity choice, not an oversight: `ImportRowResults` itself already is the per-row record (what happened to each row, and why), so a parallel per-row audit-log entry would duplicate information already captured in a structured, queryable form, for several hundred rows per batch — the kind of redundant-entity problem this document's own §22.1 decision (fold `ImportErrors` into `ImportRowResults`) was about avoiding.

### Loose cross-domain references

`ImportRowResults.created_entity_id` is a documented loose reference, not an enforceable foreign key, because its target table depends on `import_type`. This is consistent with how this project has always handled a dependency that can't be a single, fixed FK target — the same "loose, documented, not invented" treatment subscription-billing used for its own forward references before the academic and people domains were specified (those have since become real composite FKs, since they only ever had one fixed target; this one stays loose permanently, since it never resolves to a single target).

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| ImportErrors vs. folded into ImportRowResults | Folded in, as a `jsonb` errors array | **Confirmed** (§22.1) | `ImportRowResults.errors` (§2) |
| Processing model | Background job after confirmation; validation/preview stays synchronous | **Confirmed** (§22.2) | `ImportBatches.status` state machine (§1) |
| Partial processing | Commit valid rows, skip and report the rest; `COMPLETED_WITH_ERRORS` as its own terminal state | **Confirmed** (§22.3) | `ImportBatches.status`, `ImportRowResults.status` (§1–2) |
| `import_type` is not "no fixed catalogue" data | Unlike `Classes`/`FeeCategories`/`ServicePlans`, this enum selects a code path, not just a display category | **Design choice, flagged for clarity** | `ImportBatches.import_type` (§1) |
| Audit granularity | One `SchoolAuditLogs` entry per batch, not per row | **Design choice applying established precedent** | No per-row audit table |

## Unresolved decisions

(None yet — this domain's business-rule narrative is fully resolved: §22.1–§22.3.)

## Not yet started

- File storage provider — source-of-truth §12's still-open item; `ImportBatches.file_storage_key` is provider-agnostic regardless of when that's decided.
- The exact `ACADEMIC_PROMOTION` service flow in full detail (how a validated, matched `ImportRowResults` row becomes a concrete `PROMOTION` `Enrollments` row) — the matching rule (academic-management-domain-model.md §17.10) and status mapping (§17.11) are confirmed; the step-by-step service implementation is not this document's concern.

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o{ IMPORT_BATCHES : has
    IMPORT_BATCHES ||--o{ IMPORT_ROW_RESULTS : contains

    IMPORT_BATCHES {
        uuid id PK
        uuid school_id FK
        enum import_type "STUDENT_ONBOARDING / ACADEMIC_PROMOTION"
        text file_name
        text file_storage_key
        enum status "UPLOADED / VALIDATING / PREVIEW_READY / QUEUED / PROCESSING / COMPLETED / COMPLETED_WITH_ERRORS / FAILED"
        integer total_row_count "nullable"
        integer valid_row_count "nullable"
        integer skipped_row_count "nullable"
        uuid uploaded_by_user_id FK
        timestamptz uploaded_at
        uuid confirmed_by_user_id FK "nullable"
        timestamptz confirmed_at "nullable"
    }
    IMPORT_ROW_RESULTS {
        uuid id PK
        uuid school_id FK
        uuid import_batch_id FK
        integer row_number
        jsonb raw_data
        enum status "PENDING / VALID / INVALID / DUPLICATE / COMMITTED"
        jsonb errors "nullable"
        text created_entity_type "nullable - e.g. Students, Enrollments"
        uuid created_entity_id "nullable - loose reference, not FK"
    }
```

**Diagram notes:**

- `Students`/`Enrollments` are not drawn as connected boxes — `ImportRowResults.created_entity_id` is a loose, polymorphic reference (its target table varies by `import_type`), not a drawable foreign key.
- `Users` (identity-tenancy domain) is not drawn — `uploaded_by_user_id`/`confirmed_by_user_id` target that domain's own diagram.
