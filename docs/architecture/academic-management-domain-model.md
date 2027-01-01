# Academic management domain model

Status: **Proposed, pending review.** Nothing here is implemented. No Prisma schema, SQL migration or application code should be generated from this document until it has been formally reviewed. This covers the business-rule narrative *and* the field-level entity specification for `Classes`, `AcademicYears`, `AcademicTerms` and `Enrollments` ([`SOURCE_OF_TRUTH.md` §6.4](./SOURCE_OF_TRUTH.md#64-academic-domain)), moved out of the source of truth's §17 into this dedicated domain doc, matching the pattern already used for [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md), [`subscription-billing-domain-model.md`](./subscription-billing-domain-model.md) and [`people-domain-model.md`](./people-domain-model.md). Every business-rule question raised has been resolved (§17.1–§17.12).

This domain is a dependency of the subscription-billing domain: `TermOperationConfirmations.academic_term_id` is a real composite foreign key to `AcademicTerms` (§2 below), and the population-counting rules there (`PopulationSnapshots.student_count`/`staff_count`) are derived from `Enrollments` (§4 below) — see [`subscription-billing-domain-model.md`](./subscription-billing-domain-model.md) §6–§7.

---

### 17.1 Enrollment lifecycle and current-enrollment determination

Status: **Confirmed**

A student's current class, academic year and term are *derived* from their current enrollment record — never stored as a mutable field directly on the student. The enrollment model is **status-driven**, not date-range-derived: an `Enrollments` row carries an explicit status, and at most one enrollment per student is in an "active" state at a time — that one is "current."

This was chosen over deriving "current" purely from whether today's date falls within an academic year/term's date range, because several of the states a student can be in — approved leave of absence, withdrawn mid-term, graduated — are not something a date range alone can express; a purely date-derived model would end up smuggling status back in anyway. This also matches the status vocabulary the subscription-billing domain's population-counting rules already assume exists (source-of-truth §16.5: "currently enrolled," "approved leave of absence," "withdrawn," "graduated," "formally ended").

**Status enum, confirmed:**

- `ACTIVE` — normal current enrollment.
- `ON_LEAVE` — approved leave of absence; still "current" and still billable (matches the subscription-billing domain's population-counting rule, source-of-truth §16.5), just not attending.
- `WITHDRAWN` — student left the school permanently (terminal).
- `GRADUATED` — completed their final class and left (terminal).
- `COMPLETED` — this particular enrollment row ended normally because a new one superseded it (new academic year, promotion, repeat) — terminal for *this row*, but does not imply the student left the school.
- `TRANSFERRED_OUT` — student left for another school (terminal); per source-of-truth §7.5, the receiving school starts the student with a clean financial record, no debt inherited.

**Current vs. terminal, confirmed:** `ACTIVE` and `ON_LEAVE` are the only "current" states — at most one enrollment per student may be in either of these at any time, enforced by a partial unique index (one `ACTIVE`/`ON_LEAVE` row per student), not application logic alone. `WITHDRAWN`, `GRADUATED`, `COMPLETED` and `TRANSFERRED_OUT` are all terminal for that enrollment row.

### 17.2 Enrollment transitions

Status: **Confirmed**

Withdrawal, graduation and transferring out do not create a new enrollment row — each simply flips the student's existing current enrollment to the corresponding terminal status (`WITHDRAWN`, `GRADUATED`, `TRANSFERRED_OUT`).

Promotion and repeat are different: they create a *new* enrollment row (a new class and/or academic year) while the student already has a current enrollment. **Confirmed: this is atomic, a single transaction.** Creating a `PROMOTION` or `REPEAT` enrollment automatically marks the student's previous current (`ACTIVE`/`ON_LEAVE`) enrollment as `COMPLETED` in the same transaction — never a two-step manual process (close the old one, then separately create the new one). This avoids a window where the "at most one current enrollment per student" invariant (§17.1 above) could be violated, or where an operator forgets the second step and leaves a student with two current enrollments or none.

`TRANSFER` (a student arriving from another school) and `INITIAL` both create a new enrollment without needing to close a prior one at this school, since by definition there isn't one — `TRANSFER` is distinct from `INITIAL` only for reporting/tracking purposes (where the student came from), not because of any different closing behavior here. The *sending* school's own enrollment closure (to `TRANSFERRED_OUT`) is that school's own independent action on its own tenant data — the two schools' enrollment records are never linked, consistent with source-of-truth §7.5's "clean financial record, no inherited debt."

The one remaining gap here — the exact transition rules between enrollment types beyond what's confirmed above — is closed by §17.12 below (no enforced class sequencing on any transition type).

### 17.3 Academic year and term date structure

Status: **Confirmed**

`AcademicTerms` carries explicit `start_date`/`end_date` fields. Terms within the same academic year must be non-overlapping and sequential — enforced by a system constraint, not just application convention or operator discipline, since a gap or overlap here would silently corrupt the subscription-billing domain's operated-term confirmation (source-of-truth §16.2) and population-snapshot timing (source-of-truth §16.4).

`AcademicYears` itself carries **no independent `start_date`/`end_date` of its own.** Its effective date range is derived from the min/max of its constituent terms' dates. This avoids two disagreeing sources of truth for "when does this academic year run" — an academic year's own date range and its terms' date ranges could otherwise drift apart (e.g. a year marked as starting in August while its first term actually starts in September), which would be an unresolvable ambiguity with no clear precedence rule. Deriving it from terms means there's exactly one place date-range data lives.

### 17.4 Class structure and onboarding seeding

Status: **Confirmed**

`Classes` is school-owned (tenant-scoped by `school_id`, RLS-protected), not platform-global. **At onboarding, the school chooses between two options, confirmed:**

1. **Use the system-provided default list** (below) — seeded immediately as ordinary editable rows.
2. **Provide their own list** instead of the default — the school enters its own class names at onboarding rather than starting from the standard list.

Either way, the result is the same kind of row — ordinary editable data, not a hardcoded enum or immutable reference data — and the school can rename, add, or remove classes afterward regardless of which onboarding path it took (e.g. a JHS-only school that took the default still removes the nursery/kindergarten/primary rows it doesn't need). The choice only affects what's in the list the moment the school is created, not what the list is allowed to become afterward.

**Default list naming, confirmed — full words, not abbreviated codes:** `Nursery One`, `Nursery Two`, `Kindergarten One`, `Kindergarten Two`, `Primary One`–`Primary Six`, `JHS One`–`JHS Three`. This supersedes an earlier draft of this section, which used abbreviated codes (`N1/N2`, `K1/K2`, `P1–P6`, `JHS1–3`) and the label "Preschool" instead of "Nursery" — corrected after reviewing a real student-roster export (`docs/Students.xls`) from an actual Ghanaian school, whose `Class` column uses exactly this full-word convention. Matching it means a school that takes the default and later imports a roster gets class names that line up with no renaming step.

This mirrors the "seed data, not a fixed catalogue" pattern already established for `ServicePlans`/`PricingTierDefinitions`/`RestrictionStageDefinitions` (source-of-truth §16.7, §16.8): the default list exists to speed up the common case, not to constrain it.

### 17.5 Minimum term requirement for an active academic year

Status: **Confirmed**

An `AcademicYear` cannot be marked current/active until it has at least one `AcademicTerm` defined. A termless year is not a valid "current" state. This is required because subscription-billing's operated-term confirmation (source-of-truth §16.2) and population snapshots (source-of-truth §16.4) both key off a specific term — a current academic year with zero terms would leave both with nothing to attach to, forcing them to special-case a state that has no legitimate use (a school can simply wait to mark the year current until its first term exists).

### 17.6 At most one current academic year per school

Status: **Confirmed**

At most one `AcademicYear` per school may be marked current at a time, enforced by a constraint (the year-level analogue of the enrollment model's "at most one current enrollment" rule, §17.1 above). A school can create next year's `AcademicYear`, `AcademicTerms` and even `Classes` in advance, but the new year isn't marked current until the prior year is explicitly closed — there is no state where two years are simultaneously current. This keeps "what is the current year for this school" unambiguous for every downstream consumer (billing's operated-term confirmation, population snapshots, reporting) without needing to handle a multi-result case.

### 17.7 Academic year closure

Status: **Confirmed**

A current academic year closes via an explicit manual action, not automatically when its last term's `end_date` passes. This matches the status-driven (not date-derived) philosophy already established for enrollments (§17.1 above) — a date-driven auto-close could fire before year-end administrative work (final operated-term confirmation per source-of-truth §16.2, final population snapshot per source-of-truth §16.4, promotions per §17.2 above) is actually finished, silently cutting it off. The school (or platform, per whatever role-permission rules the identity/tenancy domain assigns) marks the year closed only once that work is done, then marks the next year current (§17.6 above).

### 17.8 Classes are year-scoped, not year-independent

Status: **Confirmed**

`Classes` rows are scoped to a specific `AcademicYear`, not shared across years. "P4" for the 2025/2026 academic year and "P4" for 2026/2027 are two distinct rows, not one row referenced by both years. This matches reality: a class's teacher assignment, capacity and roster are inherently year-specific — year-independent classes would still need a separate per-year table for those attributes, so nothing is saved by keeping the class itself year-independent.

Practical consequence: the onboarding seed (§17.4 above) and every subsequent year rollover both create a fresh set of `Classes` rows for the new `AcademicYear`. Promotion (§17.2 above) moves a student from a class row in the old year to a class row in the new year, which is exactly what a `PROMOTION` enrollment already models: a new `Enrollments` row pointing at a different `Classes` row.

### 17.9 Year rollover: class list copied forward from the prior year

Status: **Confirmed**

When a school creates a new `AcademicYear` (after the standard-list onboarding seed described in §17.4, which only applies to a school's very first year), its `Classes` list is auto-created by copying forward the prior year's class *names* — not capacity, teacher assignment, or any other year-specific attribute, which start fresh for the new year's rows. This was chosen over re-seeding from the standard list every year (which would silently discard whatever a school customized — e.g. re-adding preschool/primary classes to a JHS-only school every year) and over no default at all (which would make every year rollover pure re-entry friction for the common case where a school's class structure barely changes year to year). The school can still add, rename or remove classes in the new year after the copy, same as any other `Classes` edit (§17.4).

### 17.10 Promotion-import matching

Status: **Confirmed**

A bulk promotion import ([source-of-truth §7.1](./SOURCE_OF_TRUTH.md#71-academic-years-and-terms): "promotions are driven by imported school-system data") must match each imported row to an existing student by a **stable student identifier**, not a fuzzy match on name or prior class. If a row doesn't match an existing identifier, it is flagged for manual review — never auto-created as a new `Students` record and never auto-matched by best guess. This follows directly from the project's existing "do not auto-promote, do not duplicate students" rule (source-of-truth §7.1–§7.2) and the import domain's established preview/validation-before-commit pattern (source-of-truth §6.5): an ambiguous or unmatched row should block and surface, not silently guess.

The concrete field to match on is now resolved: `Students.admission_number` ([`people-domain-model.md`](./people-domain-model.md) §18.2) — required, school-assigned, unique per school. This was an open dependency when this section was first written; the people domain has since specified it.

### 17.11 "New Entry" import status maps to enrollment_type, not status

Status: **Confirmed**

A real-world student-roster export (`docs/Students.xls`) uses a `Status` column with values `Active`, `New Entry`, and `Withdrawn`. These don't map one-to-one onto the confirmed `Enrollments.status` enum (§17.1), because `Active` and `New Entry` both describe currently-enrolled students — the distinction between them is about enrollment *history* (how the student arrived), which is the `enrollment_type` concept already discussed in §17.2 (`INITIAL`/`PROMOTION`/`TRANSFER`/`REPEAT`), not the `status` field.

**Confirmed mapping for bulk import:**

- `Withdrawn` → `Enrollments.status = WITHDRAWN`.
- `Active` → `Enrollments.status = ACTIVE`; the specific `enrollment_type` (promotion vs. repeat vs. an earlier transfer) isn't derivable from this field alone and isn't guessed at — it reflects whatever enrollment history already exists for that student from prior processing, not something this single import re-derives.
- `New Entry` → `Enrollments.status = ACTIVE`, `enrollment_type = INITIAL` **by default**. This sample import format has no "transferred from another school" signal to distinguish `INITIAL` from `TRANSFER`, so `INITIAL` is the safe default for a brand-new student record. The import process may override this default to `TRANSFER` on a per-row basis when the school's import data does carry an explicit transfer signal (a future column, a separate flag, or a manual correction during the import's preview/validation step, source-of-truth §6.5) — the default never blocks a school from correctly recording a known transfer, it just doesn't guess one where no signal exists.

### 17.12 No enforced class sequencing on enrollment transitions

Status: **Confirmed**

`enrollment_type` (`INITIAL`/`PROMOTION`/`TRANSFER`/`REPEAT`) records *how* an enrollment came to exist — it does not constrain *which class* it may target. There is no `sequence_order` (or similar ordering) field on `Classes`, and the system does not validate that a `PROMOTION` enrollment's target class is "the next one" after the student's prior class, or that a `REPEAT` enrollment's target class matches the prior one. The administrator picks the target class for every enrollment, for every `enrollment_type`, the same as any other field on the enrollment.

This closes the "exact transition rules between enrollment types" item previously tracked as open (source-of-truth §12). It was chosen over enforced sequencing because schools can have non-linear or custom class structures (streams, repeats, a JHS-only school, a school with its own naming per §17.4's "provide your own list" onboarding option) — a single global ordering concept would either fail to represent those structures or require per-school configuration of an ordering that has no confirmed need yet. The administrator is trusted to pick the right class, the same trust already extended to every other manually-entered field in this system; if a concrete need for automated "next class" validation emerges later, it is a separately-scoped addition (a `sequence_order` field plus validation logic), not assumed now.

---

## Entity specification

Scope: `AcademicYears`, `AcademicTerms`, `Classes`, `Enrollments`. All four are school-owned (carry `school_id`, RLS-protected).

Conventions follow [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md)'s conventions section: UUID primary keys, `snake_case` database naming, `timestamptz`/`date` as appropriate, `created_at`/`updated_at` on mutable entities, and a composite unique `(school_id, id)` on every table here that a later table needs a tenant-safe composite foreign key back to (source-of-truth §5.3).

This domain depends on `Students` (people domain), now specified in [`people-domain-model.md`](./people-domain-model.md) §1 — `Enrollments.student_id` below is a real composite foreign key, not a loose forward reference, since that dependency is no longer unspecified.

---

### 1. `AcademicYears`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Tenant owner |
| `name` | text | yes | e.g. `"2025/2026"` |
| `status` | enum `academic_year_status` | yes | `UPCOMING`, `CURRENT`, `CLOSED`. Design choice applying this project's established status-driven pattern (`Enrollments.status` §17.1, `Staff.status` people-domain-model.md §18.6, `Schools.status` identity-tenancy-domain-model.md §1) rather than a new product decision — not previously asked as its own question, since it's a direct application of a principle already confirmed repeatedly |
| `created_at`, `updated_at` | timestamptz | yes | |

No `start_date`/`end_date` columns — confirmed derived from `AcademicTerms`, never stored here (§17.3).

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for `AcademicTerms`, `Classes`, `Enrollments` composite FKs); partial unique index `(school_id) WHERE status = 'CURRENT'` (§17.6 — at most one current year per school).

**Transition constraints, confirmed:**

- `UPCOMING` → `CURRENT` is blocked by application logic unless at least one `AcademicTerms` row already exists for this year (§17.5) — not a `CHECK` constraint (a `CHECK` can't query a sibling table), enforced in the service layer that performs the transition.
- `CURRENT` → `CLOSED` is always an explicit action (§17.7), never automatic.
- A school can create next year's row in `UPCOMING` status while the current year is still `CURRENT` (§17.6) — only the `CURRENT` status itself is exclusive, not row existence.

RLS: school-owned; standard tenant policy.

---

### 2. `AcademicTerms`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Denormalized for composite FKs below |
| `academic_year_id` | uuid (composite FK → `AcademicYears(school_id, id)`) | yes | |
| `name` | text | yes | e.g. `"Term 1"` |
| `start_date` | date | yes | §17.3 |
| `end_date` | date | yes | §17.3 |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for `TermOperationConfirmations` in the subscription-billing domain, and any future reference); composite FK `(school_id, academic_year_id)` → `AcademicYears`; a non-overlap constraint on `(academic_year_id, daterange(start_date, end_date, '[]'))` using a `GIST EXCLUDE` constraint (requires the `btree_gist` extension) — this is the "system constraint, not just convention" §17.3 calls for, enforced at the database level rather than only in application code.

RLS: school-owned; standard tenant policy.

---

### 3. `Classes`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Denormalized for composite FKs below |
| `academic_year_id` | uuid (composite FK → `AcademicYears(school_id, id)`) | yes | Year-scoped, not shared across years — §17.8 |
| `name` | text | yes | e.g. `"Primary Four"`. Seeded at onboarding per §17.4, copied forward at year rollover per §17.9; freely editable afterward either way |
| `created_at`, `updated_at` | timestamptz | yes | |

No `sequence_order` or similar ordering field — confirmed there is no enforced class sequencing (§17.12); `enrollment_type` on `Enrollments` below records transition history without constraining which `Classes` row it may target.

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for `Enrollments`' composite FK); composite FK `(school_id, academic_year_id)` → `AcademicYears`; unique `(school_id, academic_year_id, name)` — no two classes with the same name within one school's academic year (a straightforward application of this project's existing per-scope-uniqueness convention, e.g. `admission_number` per school in people-domain-model.md §18.2, not a new product decision).

RLS: school-owned; standard tenant policy.

---

### 4. `Enrollments`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Denormalized for composite FKs below |
| `student_id` | uuid (composite FK → `Students(school_id, id)`, people-domain-model.md §1) | yes | |
| `class_id` | uuid (composite FK → `Classes(school_id, id)`) | yes | The academic year is reachable via `class_id` → `Classes.academic_year_id`; not duplicated onto this table |
| `status` | enum `enrollment_status` | yes | `ACTIVE`, `ON_LEAVE`, `WITHDRAWN`, `GRADUATED`, `COMPLETED`, `TRANSFERRED_OUT` — §17.1 |
| `enrollment_type` | enum `enrollment_type` | yes | `INITIAL`, `PROMOTION`, `TRANSFER`, `REPEAT` — §17.2, §17.11. Records how the row came to exist; never constrains `class_id` (§17.12) |
| `status_reason` | text | no | Why the enrollment is in its current status (e.g. withdrawal reason). Design choice mirroring the `status`/`status_reason` pairing already confirmed for `Schools` and `Staff`, not a new product decision |
| `status_changed_at` | timestamptz | yes | Updated together with `status`/`status_reason`/`status_changed_by_user_id` on every transition, same discipline as `Staff.status` (people-domain-model.md §18.7) |
| `status_changed_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | no | Nullable for the same reason as `Staff.status_changed_by_user_id` — the initial status at row creation has no prior-status "changer" |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for any future fee/payment record keyed off a specific enrollment); composite FKs to `Students` and `Classes`; partial unique index `(student_id) WHERE status IN ('ACTIVE', 'ON_LEAVE')` — enforces "at most one current enrollment per student," §17.1, at the database level, not application logic alone.

**Transaction discipline, confirmed (§17.2):** creating a `PROMOTION` or `REPEAT` enrollment and marking the student's previous current enrollment `COMPLETED` must happen in the same database transaction — enforced by the application service, not expressible as a single `CHECK` constraint, but the partial unique index above guarantees the invariant can never be observed broken even if the service logic had a bug, since a second concurrent `ACTIVE`/`ON_LEAVE` insert would be rejected outright.

RLS: school-owned; standard tenant policy. Writes to the status-transition fields restricted to the dedicated enrollment service, mirroring the discipline already required for `Staff.status`.

---

## Security considerations

### Tenant isolation

All four tables are school-owned and follow the same three-layer isolation model used throughout this project: trusted server-side `school_id` scoping, composite foreign keys wherever one school-owned row references another (`AcademicTerms`/`Classes` → `AcademicYears`; `Enrollments` → `Classes`, `Students`, `Users`), and RLS as a database-level backstop.

### Cross-domain dependency now resolved

`Enrollments.student_id` was a loose forward reference to the not-yet-specified people domain for most of this document's drafting (see the earlier revisions' status notes); it is now a real composite foreign key to `Students(school_id, id)`, since `people-domain-model.md` has since specified that table. There is no reverse dependency to reconcile: `people-domain-model.md`'s own tables (`Students`/`Parents`/`StudentParents`/`Staff`) never reference `Enrollments`/`AcademicTerms` as columns — the dependency only ever ran in this direction.

### Date-range integrity enforced at the database level

The non-overlapping/sequential term constraint (§17.3) is enforced by a `GIST EXCLUDE` constraint on `AcademicTerms`, not only by application validation — this matches the project's general preference (source-of-truth §5, identity-tenancy doc's RLS section) for a database-level backstop behind application-level checks, rather than trusting application code alone to never introduce a bad row.

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| Enrollment model | Status-driven, not date-range-derived | **Confirmed** (§17.1) | `Enrollments.status` enum (§4) |
| Enrollment transitions and atomicity | Withdrawal/graduation/transfer-out flip status in place; promotion/repeat create a new row and close the old one atomically | **Confirmed** (§17.2) | `Enrollments` (§4), transaction discipline note |
| Academic year/term date structure | `AcademicTerms` has explicit, non-overlapping, sequential dates; `AcademicYears` has no independent date range, derived from terms | **Confirmed** (§17.3) | `AcademicTerms`/`AcademicYears` (§1–§2), `GIST EXCLUDE` constraint |
| Class structure and onboarding seeding | School chooses system-provided default list or provides its own; full-word naming | **Confirmed** (§17.4) | `Classes` (§3) |
| Minimum term requirement for an active year | An `AcademicYear` can't be `CURRENT` with zero terms | **Confirmed** (§17.5) | `AcademicYears` transition constraint (§1) |
| At most one current academic year | Enforced by constraint, analogous to "at most one current enrollment" | **Confirmed** (§17.6) | `AcademicYears` partial unique index (§1) |
| Academic year closure | Explicit manual action, never automatic on term end-date | **Confirmed** (§17.7) | `AcademicYears.status` transition (§1) |
| Classes year-scoped vs. year-independent | Year-scoped — a new row per `AcademicYear`, not shared | **Confirmed** (§17.8) | `Classes.academic_year_id` required (§3) |
| Year rollover for Classes | Class names copied forward from the prior year, not re-seeded or left blank | **Confirmed** (§17.9) | Service-layer operation, not a schema field |
| Promotion-import matching | Match on `Students.admission_number`, never fuzzy-match or auto-create | **Confirmed** (§17.10) | Import-domain service logic, not a schema field here |
| "New Entry" import status mapping | Maps to `enrollment_type = INITIAL` by default, overridable to `TRANSFER` | **Confirmed** (§17.11) | Import-domain mapping logic |
| Class sequencing on enrollment transitions | No enforced "next class" validation; administrator picks the target class freely | **Confirmed** (§17.12) | No `sequence_order` field on `Classes` (§3) |
| `AcademicYears.status` enum | `UPCOMING`/`CURRENT`/`CLOSED`, status-driven | **Design choice applying established precedent, not a new product decision** | `AcademicYears` (§1) |
| `Enrollments` status-transition fields | `status_reason`/`status_changed_at`/`status_changed_by_user_id`, mirroring `Staff`'s pattern | **Design choice applying established precedent, not a new product decision** | `Enrollments` (§4) |

## Unresolved decisions

(None — the enrollment-type transition rules are fully resolved: §17.2 covers status/row-creation mechanics, §17.11 covers import-status mapping, and §17.12 confirms there is no enforced class-sequencing constraint.)

## Not yet started

- Promotion-import mechanics beyond the matching rule already confirmed (§17.10): the exact service flow for turning a validated, matched import row into a `PROMOTION` enrollment (preview/validation UI, error reporting) belongs to the import domain's own design, not this document.

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o{ ACADEMIC_YEARS : has
    ACADEMIC_YEARS ||--o{ ACADEMIC_TERMS : has
    ACADEMIC_YEARS ||--o{ CLASSES : has
    CLASSES ||--o{ ENROLLMENTS : has
    STUDENTS ||--o{ ENROLLMENTS : has

    ACADEMIC_YEARS {
        uuid id PK
        uuid school_id FK
        text name
        enum status "UPCOMING / CURRENT / CLOSED - at most one CURRENT per school"
    }
    ACADEMIC_TERMS {
        uuid id PK
        uuid school_id FK
        uuid academic_year_id FK "composite with school_id"
        text name
        date start_date
        date end_date "non-overlapping/sequential within a year - GIST EXCLUDE"
    }
    CLASSES {
        uuid id PK
        uuid school_id FK
        uuid academic_year_id FK "composite with school_id - year-scoped"
        text name
    }
    ENROLLMENTS {
        uuid id PK
        uuid school_id FK
        uuid student_id FK "composite with school_id - people domain"
        uuid class_id FK "composite with school_id"
        enum status "at most one ACTIVE/ON_LEAVE per student"
        enum enrollment_type "INITIAL / PROMOTION / TRANSFER / REPEAT"
        text status_reason "nullable"
        timestamptz status_changed_at
        uuid status_changed_by_user_id FK "nullable"
    }
```

**Diagram notes:**

- `STUDENTS` is drawn here as an external entity (its full shape lives in [`people-domain-model.md`](./people-domain-model.md) §1) to show the real `ENROLLMENTS.student_id` foreign key now that the people domain is specified.
- `USERS` (identity-tenancy domain) is not drawn — `Enrollments.status_changed_by_user_id`'s target lives in that domain's own diagram, same treatment `Staff.status_changed_by_user_id` got in the people domain's diagram.
