# Export domain model

Status: **Proposed, pending review.** Nothing here is implemented. No Prisma schema, SQL migration or application code should be generated from this document until it has been formally reviewed. This covers the business-rule narrative *and* the field-level entity specification for `SchoolExportJobs`/`PlatformExportJobs` ([`SOURCE_OF_TRUTH.md` §6.9](./SOURCE_OF_TRUTH.md#69-export-domain) originally listed these as a single `ExportJobs` entity — split per §23.3). Every business-rule question raised in this domain is resolved (§23.1–§23.3).

This domain serves both school users (student records, academic data, fee/payment history, financial summaries) and platform users (registered school info, activity summaries, usage statistics, platform audit logs) — scope spans both applications, unlike most other domains in this project which are school-owned only.

---

### 23.1 Uniform async job model — every export is a job row

Status: **Confirmed**

Every export request — regardless of size, requester, or scope — creates a job row (`SchoolExportJobs` or `PlatformExportJobs`, depending on scope — the split between the two is confirmed separately in §23.3) and runs as a background job with status tracking, a download link, and expiry. There is no separate synchronous path for small exports.

This was chosen over a size-based dual path (small exports streamed back synchronously, only large ones tracked as jobs) because predicting "is this export large" ahead of time requires a pre-check step (counting matching rows before deciding how to handle the request), and because a uniform mechanism avoids maintaining two code paths for what's conceptually one operation — the same reasoning already applied to the import domain's own processing model (import-domain-model.md §22.2) and to never special-casing a single-installment `StudentFee` (fees-domain-model.md §19.2: "a `StudentFee` with a single one-time charge... still gets exactly one `Installments` row, rather than being a special no-installment case"). Source-of-truth §6.9's "large exports should be asynchronous" is satisfied by *every* export being asynchronous, which trivially covers the large case without needing to define where "large" begins.

---

### 23.2 Export permission-checking reuses Roles/Permissions directly

Status: **Confirmed**

Each exportable data category (student records, academic data, fee/payment history, financial summaries, staff records on the school side; registered school info, activity summaries, usage statistics, audit logs on the platform side — source-of-truth §6.9's own list) maps to an existing or new `Permission`/`PlatformPermission` in the identity-tenancy domain's already-confirmed catalogue (`identity-tenancy-domain-model.md` §4–§5, §9–§10). Each table's own `export_type` column (`SchoolExportJobs.export_type` or `PlatformExportJobs.export_type` — §23.3) determines which permission the requesting user must hold; this is checked the same way every other permission-gated action in this system already is — there is no separate export-specific authorization concept.

This was chosen over a dedicated export-authorization layer because a second, parallel permission system risks drifting out of sync with the first (a role could lose general access to a data category while somehow retaining export access to the same data, or vice versa) — a well-known failure mode this project has otherwise avoided by keeping authorization concepts singular wherever possible (e.g. plan entitlements/subscription restrictions/manual restrictions being three *independent, clearly separated* axes, source-of-truth §16.10, rather than three overlapping ones). Exporting is just another permission-gated action, not a reason to invent a new kind of permission.

---

### 23.3 Split into SchoolExportJobs/PlatformExportJobs

Status: **Confirmed**

There is no single `ExportJobs` table. `SchoolExportJobs` (school-owned, `school_id` required, RLS-protected) and `PlatformExportJobs` (platform-global, no `school_id`, no RLS) are separate tables — mirroring the identity-tenancy domain's already-established `SchoolAuditLogs`/`PlatformAuditLogs` split (`identity-tenancy-domain-model.md` §13–§14).

This was chosen over a single table with an "exactly one of school-user/platform-user" dual-actor pattern (the kind already used for `SubscriptionPayments`' dual-target `CHECK`, source-of-truth §16's entity spec) because school identity and platform identity are explicitly confirmed as separate domains that must never be conflated (source-of-truth §4.1), and the audit-log domain already drew exactly this line for a structurally identical problem (a record that can be produced by either a school actor or a platform actor). Reusing that same split keeps the principle applied consistently rather than introducing a second, different pattern (nullable-actor-with-CHECK) for a case the project has already decided how to handle.

---

## Entity specification

Scope: `SchoolExportJobs` (school-owned), `PlatformExportJobs` (platform-global, not school-owned — same category as `ServicePlans`/`PlatformAuditLogs`).

Conventions follow [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md)'s conventions section: UUID primary keys, `snake_case` database naming, `created_at`/`updated_at` on mutable entities.

---

### 1. `SchoolExportJobs`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `export_type` | enum `school_export_type` | yes | `STUDENT_RECORDS`, `CLASS_LISTS`, `ACADEMIC_DATA`, `FEE_STRUCTURES_AND_OBLIGATIONS`, `PAYMENT_HISTORY_AND_RECEIPTS`, `OUTSTANDING_BALANCES`, `SCHOLARSHIPS_AND_DISCOUNTS`, `STAFF_RECORDS`, `FINANCIAL_SUMMARIES` — source-of-truth §6.9's own list. Like `ImportBatches.import_type` (import-domain-model.md §1), this selects which permission is checked (§23.2) and which query/formatting code path runs — not "no fixed catalogue" data |
| `format` | enum `export_format` | yes | `CSV`, `XLSX`, `PDF`, `JSON` — source-of-truth §6.9 |
| `filters` | jsonb | no | Shape depends on `export_type` (e.g. a date range for payment history, a specific `AcademicYear` for academic data) |
| `status` | enum `export_job_status` | yes | `QUEUED`, `PROCESSING`, `COMPLETED`, `FAILED`, `EXPIRED` — same uniform-async-job model as `ImportBatches` (§23.1), plus `EXPIRED` once the download window closes |
| `requested_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | yes | |
| `requested_at` | timestamptz | yes | |
| `completed_at` | timestamptz | no | Set when `status` reaches `COMPLETED`/`FAILED` |
| `file_storage_key` | text | no | Set once `COMPLETED`; pointer into private object storage, same provider-agnostic treatment as `ImportBatches.file_storage_key` (import-domain-model.md §1) |
| `expires_at` | timestamptz | no | Set once `COMPLETED`; download must be refused once past this timestamp — source-of-truth §6.9's "downloads must be protected and expire" |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for consistency with the rest of this project's school-owned tables, even though no child table references this one yet); composite FK to `Users`; index `(school_id, status)`.

RLS: school-owned; standard tenant policy, with read access additionally gated by whether the requesting user holds `export_type`'s mapped permission (§23.2) — not every school user with general data access can necessarily export it.

---

### 2. `PlatformExportJobs`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `export_type` | enum `platform_export_type` | yes | `REGISTERED_SCHOOLS`, `SCHOOL_ACTIVITY_SUMMARIES`, `PLATFORM_USAGE_STATISTICS`, `PLATFORM_AUDIT_LOGS`, `PLATFORM_FINANCIAL_RECORDS` — source-of-truth §6.9's platform-side list |
| `format` | enum `export_format` | yes | Same enum as `SchoolExportJobs.format` |
| `filters` | jsonb | no | |
| `status` | enum `export_job_status` | yes | Same enum as `SchoolExportJobs.status` |
| `requested_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | yes | |
| `requested_at` | timestamptz | yes | |
| `completed_at` | timestamptz | no | |
| `file_storage_key` | text | no | |
| `expires_at` | timestamptz | no | |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; FK to `PlatformUsers`; index `(status)`.

RLS: none — platform-global, same category as `PlatformAuditLogs`/`ServicePlans`. Access gated entirely by the requesting platform user's `PlatformPermissions` (§23.2), not RLS.

---

## Security considerations

### Tenant isolation and the school/platform split

`SchoolExportJobs` follows the same three-layer isolation model used throughout this project: trusted server-side `school_id` scoping, and RLS as a database-level backstop. `PlatformExportJobs` is platform-global and carries no `school_id` at all — the same treatment already given to `PlatformAuditLogs` and `ServicePlans`. The two tables are entirely independent; nothing links a `SchoolExportJobs` row to a `PlatformExportJobs` row, since a single export request is always either school-scoped or platform-scoped, never both (§23.3).

### Permission reuse, not a new authorization layer

Both tables' `export_type` values map onto the existing `Permission`/`PlatformPermission` catalogue (§23.2) — exporting is gated the same way every other permission-checked action in this system is, with no parallel export-specific permission concept to keep in sync.

### Download protection and expiry

`file_storage_key` and `expires_at` exist on both tables specifically to satisfy source-of-truth §6.9's "downloads must be protected and expire" — the exact mechanism (signed URLs with a time limit, an authenticated download endpoint that checks `expires_at` server-side, or both) depends on the still-open file-storage-provider decision (source-of-truth §12), but the schema doesn't need to wait for that choice to be structured correctly.

### Audit coverage

Every export request and completion produces a corresponding `SchoolAuditLogs` or `PlatformAuditLogs` entry (whichever table the job belongs to) — exporting school or platform data, especially financial records and audit logs themselves, is exactly the kind of sensitive action this project's audit discipline (source-of-truth §6.10) already exists to cover, not a special case.

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| Uniform async job model | Every export creates a job row, no synchronous small-export path | **Confirmed** (§23.1) | `status` state machine on both tables (§1–2) |
| Permission-checking mechanism | Reuses identity-tenancy `Roles`/`Permissions`/`PlatformPermissions` directly | **Confirmed** (§23.2) | `export_type` → permission mapping, enforced by the export service |
| Table structure | Split `SchoolExportJobs`/`PlatformExportJobs`, mirroring `SchoolAuditLogs`/`PlatformAuditLogs` | **Confirmed** (§23.3) | Two tables, not one with a dual-actor `CHECK` (§1–2) |
| `export_type` is not "no fixed catalogue" data | Selects a permission and a query/formatting code path, not just a display category | **Design choice, flagged for clarity, mirrors `ImportBatches.import_type`** | `export_type` on both tables (§1–2) |

## Unresolved decisions

(None — all business-rule questions raised in this domain are resolved: §23.1–§23.3.)

## Not yet started

- Format-specific generation mechanics (CSV, XLSX, PDF, JSON) — out of scope for a business-rules/entity-spec document, belongs to implementation.
- File storage provider — source-of-truth §12's still-open item, shared with the import domain.

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o{ SCHOOL_EXPORT_JOBS : requests
    PLATFORM_USERS ||--o{ PLATFORM_EXPORT_JOBS : requests

    SCHOOL_EXPORT_JOBS {
        uuid id PK
        uuid school_id FK
        enum export_type "STUDENT_RECORDS / CLASS_LISTS / ... / FINANCIAL_SUMMARIES"
        enum format "CSV / XLSX / PDF / JSON"
        jsonb filters "nullable"
        enum status "QUEUED / PROCESSING / COMPLETED / FAILED / EXPIRED"
        uuid requested_by_user_id FK
        timestamptz requested_at
        timestamptz completed_at "nullable"
        text file_storage_key "nullable"
        timestamptz expires_at "nullable"
    }
    PLATFORM_EXPORT_JOBS {
        uuid id PK
        enum export_type "REGISTERED_SCHOOLS / ... / PLATFORM_FINANCIAL_RECORDS"
        enum format "CSV / XLSX / PDF / JSON"
        jsonb filters "nullable"
        enum status "QUEUED / PROCESSING / COMPLETED / FAILED / EXPIRED"
        uuid requested_by_platform_user_id FK
        timestamptz requested_at
        timestamptz completed_at "nullable"
        text file_storage_key "nullable"
        timestamptz expires_at "nullable"
    }
```

**Diagram notes:**

- `Users`/`PlatformUsers` (identity-tenancy domain) are not drawn in full — `requested_by_user_id`/`requested_by_platform_user_id` target that domain's own diagram.
- The two tables are deliberately not connected to each other — see "Tenant isolation and the school/platform split" above.
