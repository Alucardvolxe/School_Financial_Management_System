# People and student domain model

Status: **Proposed, pending review.** Nothing here is implemented. No Prisma schema, SQL migration or application code should be generated from this document until it has been formally reviewed. This covers the business-rule narrative *and* the field-level entity specification for `Students`, `Parents`/`Guardians`, `StudentParents` and `Staff` ([`SOURCE_OF_TRUTH.md` §6.3](./SOURCE_OF_TRUTH.md#63-student-and-people-domain)), following the same pattern as [`academic-management-domain-model.md`](./academic-management-domain-model.md) and [`subscription-billing-domain-model.md`](./subscription-billing-domain-model.md).

This domain is a dependency of both the subscription-billing domain (population counting, source-of-truth §16.5) and the academic management domain (`Enrollments` references `Students`; promotion-import matching, [`academic-management-domain-model.md`](./academic-management-domain-model.md) §17.10).

---

### 18.1 Teachers are not a separate entity from Staff

Status: **Confirmed**

There is no separate `Teachers` table. Every employed person — teaching or non-teaching — is a row in a single `Staff` table. "Teacher" is a role/attribute on a `Staff` row (e.g. a role assignment, consistent with the identity-tenancy domain's `Roles`/`UserRoles` pattern, or a simple flag — exact mechanism left to the entity specification), not a distinct entity with its own employment record. Any class-teacher assignment is a plain foreign key to `Staff.id`.

This was chosen over a separate `Teachers` table (whether unrelated or a 1:1 extension of `Staff`) because the original domain inventory (source-of-truth §6.3) listed `Teachers` and `Staff` separately with no stated reason, and a teacher is unambiguously also a staff member being employed by the school. Keeping one table avoids two separate, potentially-diverging employment records for the same person, and matches subscription-billing's population-counting rule (source-of-truth §16.5), which already counts "staff" as one uniform group — a split table would risk double-counting or under-counting teachers depending on which table a query hits. If teaching-specific attributes (subjects taught, qualifications) turn out to be needed, they are additional columns or a related table hanging off `Staff`, not a parallel employment entity.

### 18.2 Student identifier scheme

Status: **Confirmed**

`Students.id` is a UUID primary key, generated database-side, following this project's existing PK convention (`Schools`, `Users`, and every other main entity table). It is internal and never shown to users.

A separate `admission_number` text field holds the human-facing identifier — the one used for parent communication, receipts, and the promotion-import matching rule already confirmed in [`academic-management-domain-model.md`](./academic-management-domain-model.md) §17.10. This is modeled directly on the `Number` column observed in the sample student-roster export (`docs/Students.xls`, e.g. `DSA6298921`): unique and non-null across all 174 sample rows, already in active real-world use.

Keeping these separate means a later change to the admission-number scheme (format, prefix, numbering sequence) never touches any foreign key — `Enrollments` and any future fee/payment record reference `Students.id`, not `admission_number`. This resolves the "student identifiers" item previously tracked as open in source-of-truth §12.

**Required and school-assigned, confirmed.** `admission_number` is required at student creation — individually or via import — not optional with a system-generated fallback. The school supplies it, since in practice a school already has its own admission-numbering scheme in use (e.g. the sample data's `DSA`-prefixed numbers) well before ever touching this system; there is no auto-generation rule to design, and a missing value at creation is a validation error, not a gap the system papers over. This also avoids two parallel numbering schemes coexisting if a school later tightens up its own.

`admission_number` is unique per school, enforced by a unique constraint scoped to `(school_id, admission_number)` — not globally unique, since two different schools may independently use overlapping number formats.

### 18.3 Parents/Guardians are contact-only, no login access

Status: **Confirmed**

`Parents`/`Guardians` are plain contact records (name, phone, email) with no link to the identity domain's `Users` table — no login, no password, no parent portal in v1. This differs from the already-confirmed `Students` rule (source-of-truth §6.3: "may exist without login accounts, link only when needed," implying an *optional* link to `Users`) — for `Parents`/`Guardians`, the link doesn't exist at all right now, not just optionally unused.

This was chosen because nothing in the current scope (fee tracking, admin-facing operations) calls for parent-facing authentication, and the sample roster data (`docs/Students.xls`) only ever uses `Parent`/`Parent Phone`/`Parent Email` as contact fields, never as login credentials. A future parent portal would add a `Users` link to `Parents`/`Guardians` at that point, as a separately-scoped feature — not speculatively built in now.

### 18.4 StudentParents relationship type and primary contact

Status: **Confirmed**

`StudentParents` carries a `relationship_type` enum (`MOTHER`, `FATHER`, `GUARDIAN`, `OTHER`) and an `is_primary_contact` boolean. Exactly one `StudentParents` row per student is `is_primary_contact = true`, enforced by a constraint (a partial unique index on `(student_id)` where `is_primary_contact`, the same pattern already used for "at most one current enrollment" in source-of-truth §17.1 and "at most one current academic year" in §17.6).

`relationship_type` matches the vocabulary already present in the real sample data's `Lives With` column (Mother, Father, Parents, etc.), rather than inventing new terms. The primary-contact designation gives any feature that needs "the" contact for a student (billing correspondence, notifications) an explicit, stored answer rather than an ad hoc guess (e.g. "whichever row has a phone number") — a student with multiple guardians on file still has one unambiguous default.

### 18.5 Staff/Users link is optional

Status: **Confirmed**

A `Staff` row can exist with no linked `Users` account at all — the link is optional, the same pattern already confirmed for `Students` (source-of-truth §6.3: "may exist without login accounts, link only when needed"). This covers non-teaching staff (driver, cleaner, security) who are tracked purely for employment/HR purposes and have no reason to ever authenticate into the system.

When a staff member does need system access — teacher, administrator, management, or any other role from source-of-truth §4.2's confirmed school-role list (`TEACHER`, `STAFF`, `ADMINISTRATOR`, `MANAGEMENT`) — a `Users` row is created and linked to their `Staff` row, and roles are assigned through the identity domain's existing `Roles`/`UserRoles` tables, not reinvented here. `Staff` holds the employment data (role/position, hire date, status); `Users` holds the authentication identity; a `staff_id` FK (nullable, unique) on `Users`, or the reverse, links them when both exist — exact direction left to the entity specification.

This was chosen over requiring every `Staff` row to have a `Users` account because forcing credential creation for someone who will never log in adds onboarding friction for no benefit, and breaks the precedent the project already set for `Students`.

### 18.6 Staff status is an explicit enum, status-driven

Status: **Confirmed**

`Staff.status` is an explicit enum: `EMPLOYED`, `ON_LEAVE`, `SUSPENDED`, `TERMINATED`. This is status-driven rather than derived from other fields (e.g. inferring employment state from `hire_date`/`termination_date` being null, or a scattered set of boolean flags), following the same philosophy already confirmed for `Enrollments` (source-of-truth §17.1): several real employment states — approved leave, suspension pending investigation, termination — aren't something dates or flags alone can express cleanly, and a derived model would end up smuggling status back in anyway.

The enum values match the exact vocabulary subscription-billing's population-counting rule already assumes (source-of-truth §16.5: "currently employed," "approved leave of absence," "suspended," "terminated") — no translation layer needed between this domain's status and that rule's counting logic. `EMPLOYED` and `ON_LEAVE` are the billable states; `SUSPENDED` and `TERMINATED` are excluded, matching §16.5 exactly.

### 18.7 Staff employment dates and status-transition fields

Status: **Confirmed**

`hire_date` is set once at creation and never changes — it records when the person was actually hired, independent of whatever `status` transitions happen afterward.

Every `status` transition (`EMPLOYED` → `ON_LEAVE`, → `SUSPENDED`, → `TERMINATED`, or back) updates four fields together as a single operation: `status`, `status_reason`, `status_changed_at`, and `status_changed_by_user_id`. This mirrors the lifecycle-transition discipline already confirmed for `Schools` in the identity-tenancy domain (`identity-tenancy-domain-model.md` §1: "each transition must update `status`, `status_reason`, `status_changed_at` and `status_changed_by_platform_user_id` together, as a single operation, and must produce a corresponding `SchoolAuditLogs` entry") — the same reasoning applies here: suspension and termination are sensitive HR actions, and knowing who changed the status, when, and why is not optional accountability. Every `Staff.status` transition must produce a corresponding `SchoolAuditLogs` entry, same as any other audited action in this system (source-of-truth §6.10).

`status_changed_by_user_id` references whichever `Users` row performed the change (an administrator or management-role user) — not the `Staff` row being changed itself.

### 18.8 Students core fields: full demographic shape, mostly optional

Status: **Confirmed**

`Students` captures the full demographic shape observed in the sample roster export (`docs/Students.xls`), not a trimmed-down fee-relevant subset: `first_name`, `surname`, `other_name`, `gender`, `date_of_birth`, `nationality`, `hometown`, `religion`, `lives_with`, `phone_number`, `email`, `date_of_admission`, `start_date`, `boarding`, `scholarship` — alongside `admission_number` (§18.2) and the UUID primary key. This was chosen over trimming to a minimal core because "student registration and bulk imports" is explicit v1 scope (source-of-truth §2.1), and the sample file is this project's concrete reference for what an import actually looks like — dropping columns the real data already carries would mean every import silently discards information, with no path to recover it later without a schema change and a data-backfill problem.

**Required vs. optional, confirmed, based on the sample data's actual fill rate:** `first_name`, `surname`, and `gender` are required — these were the only person-identifying fields with zero nulls across all 174 sample rows (`admission_number` is also required, per §18.2, but that's an identifier, not a demographic field). Every other field above is nullable: `other_name` (65 of 174 rows), `phone_number` (132 rows), `date_of_birth` (62 rows), `nationality`, `hometown` (164 of 174 rows — rarely filled), `religion`, `lives_with`, `date_of_admission`, `start_date` are all missing in a meaningful fraction of real rows even for actively-enrolled students, so none of them can be required without rejecting data the real system already accepts. `boarding` and `scholarship` had zero nulls in the sample, but are better modeled as fields with a sensible default (`boarding` defaulting to `DAY`, `scholarship` defaulting to `false`) than as hard-required input, since a missing value has an obvious, safe default rather than genuinely being an error.

**Explicitly not `Students` fields, confirmed — captured elsewhere:**

- `Class` — derived from the student's current `Enrollments` row, never stored directly on `Students` (source-of-truth §17.1).
- `Status` (the sample data's `Active`/`New Entry`/`Withdrawn` values) — this is enrollment status, not a student-level field, and maps to `Enrollments.status` (§17.1), not a new field here. The exact mapping, including `New Entry`'s mapping onto `enrollment_type = INITIAL` rather than a distinct status value, is now confirmed in [`academic-management-domain-model.md`](./academic-management-domain-model.md) §17.11.
- `Parent`, `Parent Phone`, `Parent Email` — captured via `StudentParents` (§18.4), not flat fields on `Students`.

### 18.9 Staff core fields

Status: **Confirmed**

`Staff.position` is a free-text job title (e.g. `Head Teacher`, `Accountant`, `Security Guard`, `Class Teacher — Primary Four`), set regardless of whether the staff member has a linked `Users` account. This is independent of `Roles` (`TEACHER`/`STAFF`/`ADMINISTRATOR`/`MANAGEMENT`, source-of-truth §4.2), which describe system permissions for whoever does have login access (§18.5) — the two concepts are never conflated, for the same reason `Teachers` was merged into `Staff` rather than kept as a parallel entity (§18.1): "what this person's job is" and "what this person is allowed to do in the system" are different questions, and a staff member with no `Users` link (most non-teaching staff) still needs the first answer for HR tracking even with no answer to the second.

The rest of `Staff`'s core identity and contact fields mirror the shape already confirmed for `Students` (§18.8) — the same kind of person-identifying data, no reason to invent a different pattern here: `first_name`, `surname`, `other_name` (nullable), `gender`, `date_of_birth` (nullable), `phone_number` (nullable), `email` (nullable — distinct from whatever email a linked `Users` account uses for login, since a `Staff` row can exist with no `Users` link at all). `first_name`, `surname`, and `gender` are required, matching the same required-field reasoning as §18.8. `position`, `hire_date` (§18.7) and `status` (§18.6) round out the required core beyond pure identity/contact data.

### 18.10 Parents/Guardians core fields

Status: **Confirmed**

`Parents`/`Guardians` uses a single `full_name` text field — not split `first_name`/`surname` like `Students` and `Staff`. This departs from the split-name pattern used elsewhere in this domain (§18.8, §18.9) deliberately: the sample import's `Parent` column is a single combined string (e.g. "LETICIA OCANSEY") with no reliable separator to split on (names of varying word count, no consistent first/last ordering), and splitting it would mean guessing at a boundary the source data doesn't mark. The consistency benefit of matching `Students`/`Staff` is also low here, since `Parents`/`Guardians` are contact-only (§18.3) — no login, no need to alphabetize or search them the way a student or staff roster might be.

Remaining core fields, required: `full_name`. Optional: `phone_number`, `email` — both nullable, since the sample data shows occasional missing parent contact rows (2 of 174 in the sample) even though it's rare. No `date_of_birth`, `gender`, or other demographic fields — nothing in this domain's scope needs them for a contact-only record, and the sample import doesn't carry them for the `Parent` column either.

---

## Entity specification

Scope: `Students`, `Parents` (a.k.a. `Guardians`), `StudentParents`, `Staff`. All four are school-owned (carry `school_id`, RLS-protected) — unlike the subscription-billing domain's platform-global config tables, nothing in this domain is platform-level data.

Conventions follow [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md)'s conventions section: UUID primary keys on main entity tables, composite primary keys on pure join tables, `snake_case` database naming, `timestamptz` for all timestamps, `created_at`/`updated_at` on mutable entities. School-owned tables additionally carry a composite unique `(school_id, id)` wherever another school-owned table needs a tenant-safe composite foreign key back to them (the same pattern `Users` already uses in the identity-tenancy doc, §3).

This domain depends on `Users`/`Roles`/`UserRoles` (identity-tenancy domain, §3–§7). It has no outbound dependency on `Enrollments`/`AcademicTerms` (academic management domain) — none of `Students`/`Parents`/`StudentParents`/`Staff` below reference either as a column; the dependency runs the other way (academic-management-domain-model.md's `Enrollments.student_id` is a composite FK into `Students`, §1 below).

---

### 1. `Students`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Tenant owner |
| `admission_number` | text | yes | School-assigned, not system-generated (§18.2). Unique per school, not globally |
| `first_name` | text | yes | §18.8 |
| `surname` | text | yes | §18.8 |
| `other_name` | text | no | §18.8 |
| `gender` | enum `gender_type` | yes | `MALE`, `FEMALE` — values taken directly from the sample roster export (`docs/Students.xls`); extending this enum is a straightforward follow-up if a school needs another value, not a structural change |
| `date_of_birth` | date | no | §18.8 |
| `nationality` | text | no | Free text (e.g. "Ghanaian"), not an ISO-code enum — matches the sample data's format; nothing in this domain's scope needs country-code normalization here |
| `hometown` | text | no | §18.8 — rarely filled in practice (164 of 174 sample rows null) |
| `religion` | text | no | Free text, §18.8 |
| `lives_with` | text | no | Free text (e.g. "Mother", "Parents"), §18.8 — describes the student's living arrangement; distinct from `StudentParents.relationship_type` (§18.4), which records each individual guardian's relationship rather than a single living-arrangement summary. The two may describe the same fact redundantly for a simple case, but aren't required to be kept in sync by any constraint — recording this was already confirmed as part of the full-shape decision (§18.8) |
| `phone_number` | text | no | §18.8 — the student's own number, if any; distinct from any guardian's number in `Parents` |
| `email` | text | no | §18.8. Not a login credential — no link to `Users` lives on this table; an optional student-facing login (source-of-truth §6.3) would need its own `user_id` FK if ever built, not implied by this column |
| `date_of_admission` | date | no | §18.8 |
| `start_date` | date | no | §18.8 — distinct from `date_of_admission`; the sample data treats these as two different dates and this specification does not collapse them, since their exact difference in meaning hasn't been investigated and isn't needed for any confirmed rule yet |
| `boarding` | enum `boarding_type` | yes | `DAY`, `BOARDING` — defaults to `DAY` (§18.8) |
| `scholarship` | boolean | yes | Defaults to `false` (§18.8) |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (so `Enrollments`, `StudentParents` and any future fee/payment record can use tenant-safe composite FKs back to `Students`, per source-of-truth §5.3); unique `(school_id, admission_number)`; index `(school_id)`.

**Explicitly not columns here**, per §18.8: `Class` (derived from the student's current `Enrollments` row) and enrollment `Status` (lives on `Enrollments.status`, academic-management-domain-model.md §17.1/§17.11) — neither is duplicated onto `Students`.

RLS: school-owned; standard tenant policy — readable/writable only within the matching `school_id` context.

---

### 2. `Parents` (a.k.a. `Guardians`)

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Tenant owner. A guardian with children at two different schools gets two separate rows, one per school — consistent with this project's tenant-isolation principle of never sharing a row across schools |
| `full_name` | text | yes | Single combined field, not split first/surname — §18.10 |
| `phone_number` | text | no | §18.10 |
| `email` | text | no | §18.10. Not a login credential — no link to `Users` (§18.3: contact-only, no login access in v1) |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for `StudentParents`' composite FK); index `(school_id)`.

RLS: school-owned; standard tenant policy.

---

### 3. `StudentParents`

The many-to-many association between `Students` and `Parents`, confirmed in source-of-truth §6.3 ("a student can have multiple guardians, and a guardian can have multiple students").

| Field | Type | Required | Notes |
|---|---|---|---|
| `school_id` | uuid (FK → `Schools.id`) | yes | Denormalized onto this join table so both FKs below can be tenant-safe composite FKs, per source-of-truth §5.3 |
| `student_id` | uuid (composite FK → `Students(school_id, id)`) | yes | |
| `parent_id` | uuid (composite FK → `Parents(school_id, id)`) | yes | |
| `relationship_type` | enum `relationship_type` | yes | `MOTHER`, `FATHER`, `GUARDIAN`, `OTHER` — §18.4 |
| `is_primary_contact` | boolean | yes | Defaults to `false`. Exactly one `true` row per `student_id`, enforced below — §18.4 |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: composite PK `(student_id, parent_id)` — a pure join table, no surrogate key needed, per the identity-tenancy doc's own conventions for join tables (`UserRoles`, `RolePermissions`); partial unique index `(student_id) WHERE is_primary_contact` (enforces "at most one primary contact per student," §18.4); index `(parent_id)` for "all children of this guardian" lookups.

RLS: school-owned; standard tenant policy, keyed on this table's own `school_id` column.

---

### 4. `Staff`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Tenant owner |
| `user_id` | uuid (composite FK → `Users(school_id, id)`) | no | Nullable — the `Staff`/`Users` link is optional, §18.5. The FK lives here on `Staff`, pointing outward at `Users`, rather than adding a `staff_id` column onto `Users` itself — this avoids amending the already-reviewed identity-tenancy specification, which explicitly scoped `Teachers`/`Staff` out (§3's "Person record vs. authentication identity" note) |
| `position` | text | yes | Free-text job title, independent of `Roles` — §18.9 |
| `first_name` | text | yes | §18.9 |
| `surname` | text | yes | §18.9 |
| `other_name` | text | no | §18.9 |
| `gender` | enum `gender_type` | yes | Same enum as `Students.gender` above |
| `date_of_birth` | date | no | §18.9 |
| `phone_number` | text | no | §18.9 |
| `email` | text | no | §18.9 — distinct from whatever email a linked `Users` row uses for login |
| `hire_date` | date | yes | Set once at creation, never changes — §18.7 |
| `status` | enum `staff_status` | yes | `EMPLOYED`, `ON_LEAVE`, `SUSPENDED`, `TERMINATED` — §18.6. Defaults to `EMPLOYED` at creation |
| `status_reason` | text | no | Why the staff member is in their current status — §18.7 |
| `status_changed_at` | timestamptz | yes | Updated together with `status`/`status_reason`/`status_changed_by_user_id` on every transition — §18.7 |
| `status_changed_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | no | Who changed the status (an administrator or management-role user); nullable because the initial `EMPLOYED` status at row creation has no prior-status "changer" to record, mirroring `Schools.status_changed_by_platform_user_id`'s own nullability in the identity-tenancy doc (§1) |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for any future child table needing a tenant-safe composite FK, e.g. a class-teacher assignment in the academic management domain); partial unique index `(school_id, user_id) WHERE user_id IS NOT NULL`; index `(school_id)`.

**Lifecycle discipline, confirmed (§18.7):** every `status` transition must update `status`, `status_reason`, `status_changed_at` and `status_changed_by_user_id` together as a single operation, and must produce a corresponding `SchoolAuditLogs` entry (source-of-truth §6.10) — writes to these fields must go through a dedicated service, not a generic update path, mirroring the discipline already required for `Schools.status` and `Users.password_hash` in the identity-tenancy doc.

RLS: school-owned; standard tenant policy. Writes to the status-transition fields restricted to the dedicated service referenced above.

---

## Security considerations

### Tenant isolation

All four tables in this domain are school-owned and follow the same three-layer isolation model as the identity-tenancy domain: trusted server-side `school_id` scoping, composite foreign keys wherever one school-owned row references another (`StudentParents` → `Students`/`Parents`, `Staff` → `Users`), and RLS as a database-level backstop. Unlike the subscription-billing domain, nothing in this domain is platform-global configuration — there is no analogue to `ServicePlans` here.

### Staff/Users link direction

The optional link between `Staff` and `Users` (§18.5) is modeled as a nullable `user_id` FK on `Staff`, not a `staff_id` FK on `Users`. This is a one-directional dependency: this document depends on the already-reviewed identity-tenancy specification's `Users` table as it stands, and does not require amending it. If a future revision of the identity-tenancy doc needs to look up a `Users` row's associated `Staff` record, it does so by querying `Staff` on `user_id`, not by following a column on `Users` itself.

### No login credentials on Parents/Students by default

Consistent with source-of-truth §6.3 and §18.3, neither `Parents` nor `Students` carries a `password_hash` or any other credential — authentication, if it ever exists for either, is a `Users` row created and linked separately, through the identity-tenancy domain's own provisioning process (`identity-tenancy-domain-model.md` §3), never invented ad hoc on this domain's own tables.

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| Teachers vs. Staff | No separate `Teachers` table; "teacher" is a role/attribute on a `Staff` row | **Confirmed** (§18.1) | Single `Staff` table (§4); no `Teachers` entity |
| Student identifier scheme | UUID PK (`Students.id`) + required, school-assigned `admission_number`, unique per school | **Confirmed** (§18.2) | `Students` (§1) |
| Parents/Guardians login access | Contact-only, no `Users` link in v1 | **Confirmed** (§18.3) | `Parents` (§2) has no credential/identity columns |
| StudentParents relationship fields | `relationship_type` enum + `is_primary_contact` boolean, exactly one primary per student | **Confirmed** (§18.4) | `StudentParents` (§3) |
| Staff/Users link | Optional — a `Staff` row can exist with no `Users` account | **Confirmed** (§18.5) | `Staff.user_id` nullable (§4) |
| Staff status model | Explicit status-driven enum (`EMPLOYED`/`ON_LEAVE`/`SUSPENDED`/`TERMINATED`), matching source-of-truth §16.5's population-counting vocabulary | **Confirmed** (§18.6) | `Staff.status` (§4) |
| Staff employment-date/status-transition fields | `hire_date` immutable; status transitions update `status`/`status_reason`/`status_changed_at`/`status_changed_by_user_id` together, audited | **Confirmed** (§18.7) | `Staff` (§4) |
| Students core fields | Full demographic shape from the sample import, mostly optional; `first_name`/`surname`/`gender` required | **Confirmed** (§18.8) | `Students` (§1) |
| Staff core fields | Separate `position` field independent of `Roles`; identity/contact fields mirror `Students`' shape | **Confirmed** (§18.9) | `Staff` (§4) |
| Parents/Guardians core fields | Single `full_name` field, not split first/surname | **Confirmed** (§18.10) | `Parents` (§2) |
| "New Entry" import status mapping | Maps to `Enrollments.status = ACTIVE`, `enrollment_type = INITIAL` by default, overridable | **Confirmed** (academic-management-domain-model.md §17.11) | Cross-domain; recorded there, not a `Students`/`Staff` field |

## Unresolved decisions

(None — all business-rule questions raised in this domain are resolved: §18.1–§18.10.)

## Not yet started

- No class-teacher assignment entity exists yet in either this document or [`academic-management-domain-model.md`](./academic-management-domain-model.md) — still genuinely not started. (The `Enrollments.student_id` → `Students.id` edge itself is already drawn correctly in that document's own ER diagram; nothing is outstanding there, since the FK is owned by that document, not this one.)

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o{ STUDENTS : enrolls
    SCHOOLS ||--o{ PARENTS : has
    SCHOOLS ||--o{ STAFF : employs
    STUDENTS ||--o{ STUDENT_PARENTS : "linked via"
    PARENTS ||--o{ STUDENT_PARENTS : "linked via"
    STAFF }o--o| USERS : "optionally linked to"

    STUDENTS {
        uuid id PK
        uuid school_id FK
        text admission_number UK "unique per school"
        text first_name
        text surname
        text other_name "nullable"
        enum gender
        date date_of_birth "nullable"
        text nationality "nullable"
        text hometown "nullable"
        text religion "nullable"
        text lives_with "nullable"
        text phone_number "nullable"
        text email "nullable"
        date date_of_admission "nullable"
        date start_date "nullable"
        enum boarding "default DAY"
        boolean scholarship "default false"
    }
    PARENTS {
        uuid id PK
        uuid school_id FK
        text full_name
        text phone_number "nullable"
        text email "nullable"
    }
    STUDENT_PARENTS {
        uuid school_id FK
        uuid student_id FK "composite with school_id"
        uuid parent_id FK "composite with school_id"
        enum relationship_type
        boolean is_primary_contact "at most one true per student"
    }
    STAFF {
        uuid id PK
        uuid school_id FK
        uuid user_id FK "nullable - optional link"
        text position
        text first_name
        text surname
        text other_name "nullable"
        enum gender
        date date_of_birth "nullable"
        text phone_number "nullable"
        text email "nullable"
        date hire_date "immutable after creation"
        enum status "default EMPLOYED"
        text status_reason "nullable"
        timestamptz status_changed_at
        uuid status_changed_by_user_id FK "nullable"
    }
```

**Diagram notes:**

- `ENROLLMENTS` (academic management domain) references `STUDENTS.id` via a real composite foreign key, but is not drawn here — it belongs to [`academic-management-domain-model.md`](./academic-management-domain-model.md)'s own diagram, which already draws that edge. This document has no reciprocal dependency on `Enrollments`/`AcademicTerms` to draw.
- `STAFF }o--o| USERS` is drawn as optional-to-optional: a `Staff` row may have zero or one linked `Users` row, and (though not this domain's concern to enforce) a `Users` row is expected to correspond to at most one `Staff` row in practice, via the unique partial index on `Staff.user_id`.
