# Fees domain model

Status: **Proposed, pending review.** Nothing here is implemented. No Prisma schema, SQL migration or application code should be generated from this document until it has been formally reviewed. This covers the business-rule narrative *and* the field-level entity specification for `FeeCategories`, `FeeStructures`, `FeeStructureItems`, `FeePaymentSchedules`, `StudentFees`, `Installments`, `FeeAdjustments`, `StudentCredits` ([`SOURCE_OF_TRUTH.md` §6.6](./SOURCE_OF_TRUTH.md#66-fees-domain) lists the original six; `Installments` and `StudentCredits` were confirmed during this domain's own resolution, §19.2/§19.4), following the same pattern as [`academic-management-domain-model.md`](./academic-management-domain-model.md), [`people-domain-model.md`](./people-domain-model.md) and [`subscription-billing-domain-model.md`](./subscription-billing-domain-model.md). Every business-rule question raised in this domain, including the `FeePaymentSchedules` installment-split mechanics (§4), is now resolved.

This domain depends on `Classes`/`AcademicYears`/`AcademicTerms`/`Enrollments` (academic management domain, [`academic-management-domain-model.md`](./academic-management-domain-model.md)) and `Students` (people domain, [`people-domain-model.md`](./people-domain-model.md) §1), both now specified. It is distinct from the subscription-billing domain (source-of-truth §16, §7.6): this domain is money schools collect from their own students, not money schools pay the platform.

---

### 19.1 Fee structure scope: per academic year, per class

Status: **Confirmed**

A `FeeStructure` is scoped to a whole `AcademicYear`, for a specific `Classes` row (or set of classes) — not created separately per `AcademicTerm`. Term-level variation lives at the `FeeStructureItems` level: each item carries its own frequency (`ANNUAL`, `PER_TERM`, `ONE_TIME`, `CUSTOM` — already confirmed in source-of-truth §6.6) and, for `PER_TERM`/`CUSTOM` items, which specific `AcademicTerms` it applies to.

This was chosen over a separate `FeeStructure` per `(class, term)` pair because fee frequency already lives at the item level, not the structure level (source-of-truth §6.6) — creating a whole new structure object for each term would mean re-entering or copying a near-identical structure every term just to vary a handful of items, and would leave no single place to see a class's entire year of fees at once. One structure per class per year, with items that know their own term applicability, matches how the frequency concept was already confirmed to work.

### 19.2 Installments are explicit rows, not derived

Status: **Confirmed**

`FeePaymentSchedules` generates concrete `Installments` rows (amount, due date) per `StudentFee`, and a payment allocation links to a specific `Installments` row — not just to the parent `StudentFee` with installment status computed on the fly from cumulative payment totals.

This was chosen over deriving installment status from cumulative payments because it gives an unambiguous, stored answer to "is installment 2 paid" and "which specific installment is overdue" without recomputing it from the full payment history on every view, and matches this project's general preference for explicit, queryable state over derived state — the same reasoning already applied to `Enrollments.status` (academic-management-domain-model.md §17.1: "a purely date-derived model would end up smuggling status back in anyway") and `Staff.status` (people-domain-model.md §18.6). It resolves the "Installments" item previously tracked as open in source-of-truth §12.

A `StudentFee` with a single one-time charge (no installment schedule) still gets exactly one `Installments` row, rather than being a special no-installment case — keeps "how is this fee being paid off" a uniform question regardless of whether it's split into parts.

### 19.3 Payment allocation: manual, with an oldest-first default

Status: **Confirmed**

When a payment is recorded, the staff member recording it chooses which `Installments` row(s) it's allocated against — allocation is not fully automatic. The recording workflow defaults the suggested allocation to the oldest outstanding installment(s) first, across all of a student's fee categories, so the common case (a parent paying down whatever is owed) is a single confirm action, not a manual line-by-line selection every time. The default is a suggestion, not a constraint — staff can override it to earmark a payment against a specific installment (e.g. a parent paying only an excursion fee while tuition stays outstanding).

This resolves the "Payment allocation" item previously tracked as open in source-of-truth §12. It was chosen over fully automatic allocation because a school needs the ability to record a payment earmarked for a specific fee, and over fully manual allocation with no default because that would add real friction to the overwhelmingly common case where a payment is simply "whatever is owed, oldest first" — the oldest-first default handles that case in one step while still allowing an override.

### 19.4 Overpayments become student credit

Status: **Confirmed**

When a payment exceeds the total of what it's allocated against, the excess becomes a credit balance on the student's account — not rejected, and not left as an untracked "unapplied" number. The credit is applied against future installments as they come due, using the same oldest-first-default-with-manual-override allocation already confirmed for ordinary payments (§19.3); staff can also apply it manually (e.g. against a specific upcoming fee) the same way.

This resolves the "Overpayments" item previously tracked as open in source-of-truth §12. It was chosen over rejecting the overpayment because that doesn't match how a school actually receives money in practice — a parent paying slightly more than currently owed, expecting it to count toward next term, is a common and entirely benign situation, not an error condition. It was chosen over an untracked unapplied balance because an explicit credit concept gives it a structured lifecycle (how much credit exists, when it was created, when and how it was applied) rather than a number staff have to remember to act on.

### 19.5 Adjustment types and approval

Status: **Confirmed**

`FeeAdjustments` supports three initial types: `SCHOLARSHIP_DISCOUNT` (a recurring or one-time reduction — matches the sample roster data's `Scholarship` flag, §18.8), `WAIVER` (full removal of a specific fee item), and `CORRECTION` (fixes a data-entry error in the originally generated obligation, distinct from a scholarship or waiver since it's correcting a mistake, not granting a benefit). Every adjustment requires administrator-role approval — not any staff member — and a mandatory reason, consistent with source-of-truth §6.6's "reasons and approval/audit data" and this project's general audit-everything discipline (every adjustment produces a `SchoolAuditLogs` entry, same as any other audited financial action, source-of-truth §6.10).

This resolves the "Adjustments" item previously tracked as open in source-of-truth §12. A typed enum was chosen over a single generic adjustment type with only a free-text reason because it lets the school report on adjustment categories directly (e.g. "total scholarship granted this year" vs. "how many correction adjustments were made") without parsing free text — a distinction worth the small amount of extra schema.

### 19.6 Receipt numbering: per school, per academic year

Status: **Confirmed**

Receipt numbers are scoped to `(school_id, academic_year_id)` and reset at the start of each `AcademicYear` — e.g. a school's first receipt of the 2025/2026 academic year is numbered 1 within that scope, independent of numbering in any other school or any other year. This resolves the "Receipt numbering" item previously tracked as open in source-of-truth §12.

This was chosen over calendar-year scoping because the academic year is already this project's primary time-scoping concept everywhere else in the system (fee structures, §19.1; enrollments; subscription billing's term cycle), and a school's own financial recordkeeping follows its academic year, not the January–December calendar — an academic year spanning two calendar years would otherwise have its receipts arbitrarily split across two numbering sequences at the December/January boundary, which doesn't match how the school itself organizes its records.

**Concurrency-safety, a technical implementation note rather than a business decision:** the "must be concurrency-safe and unique" requirement source-of-truth §12 already flagged is satisfied by generating the sequence number from a database-level mechanism (a `(school_id, academic_year_id)`-scoped sequence, or an equivalent atomic increment under row-level locking) at receipt creation time — never by computing `MAX(sequence) + 1` in application code and then inserting, which has an obvious race condition under concurrent payment recording. This is an implementation detail for the entity specification to pin down precisely, not a product decision requiring sign-off.

---

## Entity specification

Scope: `FeeCategories`, `FeeStructures`, `FeeStructureItems`, `FeePaymentSchedules`, `StudentFees`, `Installments`, `FeeAdjustments`, `StudentCredits`. All are school-owned (carry `school_id`, RLS-protected).

Conventions follow [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md)'s conventions section: UUID primary keys, `snake_case` database naming, `numeric(12,2)` for every money field (never floating point, source-of-truth §6.6/§7.4), `created_at`/`updated_at` on mutable entities, composite unique `(school_id, id)` wherever a later table needs a tenant-safe composite foreign key back to it.

This domain depends on `Classes`/`AcademicYears`/`AcademicTerms` (academic-management-domain-model.md) and `Students` (people-domain-model.md §1), both specified — all FKs below into those domains are real composite foreign keys, not loose forward references.

---

### 1. `FeeCategories`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `name` | text | yes | e.g. `"Tuition"`, `"Excursion"`, `"Examination"` |
| `created_at`, `updated_at` | timestamptz | yes | |

No fixed catalogue — ordinary school-editable rows, the same "no fixed catalogue" pattern already established for `ServicePlans` (source-of-truth §16.7) and `Classes` (academic-management-domain-model.md §17.4). This is a design choice applying established precedent, not a new product decision.

Keys/indexes: PK `id`; composite unique `(school_id, id)`; unique `(school_id, name)`.

RLS: school-owned; standard tenant policy.

---

### 2. `FeeStructures`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `academic_year_id` | uuid (composite FK → `AcademicYears(school_id, id)`) | yes | §19.1 |
| `class_id` | uuid (composite FK → `Classes(school_id, id)`) | yes | §19.1 — one structure per class per year |
| `name` | text | no | Optional label, e.g. `"Primary Four fees, 2025/2026"` |
| `created_at`, `updated_at` | timestamptz | yes | |

No `status`/lifecycle field (`DRAFT`/`PUBLISHED` or similar) — a `FeeStructure` and its `FeeStructureItems` remain editable at any time; what protects already-generated obligations from a later edit is `StudentFees.amount` being snapshotted at generation time (below), the same immutable-snapshot principle source-of-truth §7.3 and §16.3 already established ("historical obligations should preserve the amount that was assigned at the time"). A structure doesn't need its own lock state when the thing that actually needs protecting already has one.

Keys/indexes: PK `id`; composite unique `(school_id, id)`; composite FKs to `AcademicYears` and `Classes`; unique `(school_id, academic_year_id, class_id)` — one structure per class per year.

RLS: school-owned; standard tenant policy.

---

### 3. `FeeStructureItems`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `fee_structure_id` | uuid (composite FK → `FeeStructures(school_id, id)`) | yes | |
| `fee_category_id` | uuid (composite FK → `FeeCategories(school_id, id)`) | yes | |
| `name` | text | yes | e.g. `"Term tuition"`, `"End-of-year excursion"` |
| `amount` | numeric(12,2) | yes | The configured amount — not yet a student obligation; see `StudentFees.amount` below for the snapshot that actually gets billed |
| `frequency` | enum `fee_frequency` | yes | `ANNUAL`, `PER_TERM`, `ONE_TIME`, `CUSTOM` — source-of-truth §6.6 |
| `created_at`, `updated_at` | timestamptz | yes | |

**Term applicability for `PER_TERM`/`CUSTOM` items:** a child table `FeeStructureItemTerms` (`fee_structure_item_id`, `academic_term_id`, both composite with `school_id`) records which specific `AcademicTerms` a `PER_TERM`/`CUSTOM` item applies to. **Design choice, flagged for review rather than asked as its own question:** if an item has no rows in this table, it's treated as applying to every term in the structure's `AcademicYear` — the common case (a termly tuition fee billed every term) needs no explicit enumeration, and a school only populates this table for the less common case of a fee that applies to some terms but not others. This default-to-all behavior wasn't put to a dedicated decision question since it's plumbing under an already-confirmed rule (§19.1), not a new product choice, but it's flagged here in case that judgment call needs revisiting.

`ANNUAL` and `ONE_TIME` items have no rows in `FeeStructureItemTerms` — they aren't tied to a specific term at all (an `ANNUAL` item is billed once for the whole year; a `ONE_TIME` item is billed once, period, regardless of term).

Keys/indexes: PK `id`; composite unique `(school_id, id)`; composite FKs to `FeeStructures` and `FeeCategories`; `FeeStructureItemTerms` has a composite PK `(fee_structure_item_id, academic_term_id)` with composite FKs to both.

RLS: school-owned; standard tenant policy (covers `FeeStructureItemTerms` too).

---

### 4. `FeePaymentSchedules`

Defines how a `FeeStructureItem`'s amount is split into installments when `StudentFees` are generated from it (§19.2). One schedule per item.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `fee_structure_item_id` | uuid (composite FK → `FeeStructureItems(school_id, id)`, unique) | yes | One schedule per item |
| `installment_count` | smallint | yes | `1` means a single lump-sum installment — every `StudentFee` gets at least one `Installments` row regardless (§19.2) |
| `created_at`, `updated_at` | timestamptz | yes | |

A child table `FeePaymentScheduleInstallmentTemplates` (`fee_payment_schedule_id`, `sequence_number`, `percentage`, `due_date_offset_days`) defines each installment's share of the total amount and when it falls due.

**Split mechanism, confirmed: percentage-based.** Each template row carries a `percentage` (e.g. `40.00`/`30.00`/`30.00`, summing to `100.00` across the schedule, enforced by a `CHECK`/application rule), not a fixed `numeric(12,2)` amount. If a `FeeStructureItem.amount` is edited before a given student's `StudentFees` row is generated from it, the installment split recalculates proportionally with no re-entry needed — matching how schools actually think about installment plans ("half now, half later") rather than exact figures that happen to total the full amount. This was chosen over fixed per-installment amounts, which would give precise control over odd splits but require re-entering every installment amount whenever the base fee changes.

**Due-date offset reference point, confirmed: `AcademicTerm.start_date`, with a fallback for items with no specific term.** For `PER_TERM`/`CUSTOM` items (which have a concrete `StudentFees.academic_term_id`), `due_date_offset_days` is measured from that term's `start_date` — e.g. "due 14 days into the term." This keeps every student in the same class on the same due-date schedule for a given term's fee, regardless of when their individual `StudentFees` row happened to be generated, which matters for "who's overdue" reporting staying simple (one fixed date to compare against, not one per student).

For `ANNUAL`/`ONE_TIME` items (`StudentFees.academic_term_id` is null, so there's no specific term to anchor to), the offset falls back to the `AcademicYear`'s earliest `AcademicTerm.start_date` — the same min-of-terms derivation already confirmed for an academic year's own effective start (academic-management-domain-model.md §17.3). This keeps a single, predictable reference-point rule across every frequency rather than introducing a second rule (e.g. "generation date") used only for these two cases — an admission fee due "30 days into the year" lands on the same calendar date for every student regardless of individual enrollment timing, the same consistency benefit as the `PER_TERM` case.

This resolves the "`FeePaymentSchedules` installment-split mechanics" item previously tracked as the one open decision in this document.

Keys/indexes: PK `id`; composite unique `(school_id, id)`; unique `(school_id, fee_structure_item_id)`; `FeePaymentScheduleInstallmentTemplates` has composite PK `(fee_payment_schedule_id, sequence_number)`, with a `CHECK`/application rule that `percentage` values for one schedule sum to `100.00`.

RLS: school-owned; standard tenant policy.

---

### 5. `StudentFees`

A student's financial obligation, generated from a `FeeStructureItem` — distinct from both the fee definition (`FeeStructureItems`) and any payment (`Installments`/payment records), per source-of-truth §6.6's "a fee definition, a student's financial obligation and a payment are separate concepts."

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `student_id` | uuid (composite FK → `Students(school_id, id)`) | yes | |
| `fee_structure_item_id` | uuid (composite FK → `FeeStructureItems(school_id, id)`) | yes | |
| `academic_term_id` | uuid (composite FK → `AcademicTerms(school_id, id)`) | no | Required (not null) when the source item's `frequency` is `PER_TERM`/`CUSTOM` — one `StudentFees` row per applicable term. Null for `ANNUAL`/`ONE_TIME` items, which generate exactly one row regardless of term |
| `amount` | numeric(12,2) | yes | **Snapshotted** from `FeeStructureItems.amount` at generation time — never recalculated from the item if the item's amount changes later (source-of-truth §7.3) |
| `created_at`, `updated_at` | timestamptz | yes | |

**Generation, confirmed by source-of-truth §6.6, not re-litigated here:** creating/publishing a `FeeStructureItem` generates `StudentFees` rows for every currently-enrolled student in the structure's `class_id` (via a current `Enrollments` row, academic-management-domain-model.md §17.1). A student enrolling later into that class receives the applicable `StudentFees` during their own enrollment/registration process, not retroactively batch-generated. Generation is a service-layer operation, not something expressed as a schema constraint.

No stored `status` (paid/unpaid/partially paid) — deliberately. Payment status is a property of the `StudentFee`'s `Installments` (below), not duplicated here; computing "is this fee fully paid" means checking whether every one of its `Installments` is paid, not reading a second, independently-maintained flag that could drift out of sync with the installments' actual state.

Keys/indexes: PK `id`; composite unique `(school_id, id)`; composite FKs to `Students`, `FeeStructureItems`, `AcademicTerms`.

RLS: school-owned; standard tenant policy.

---

### 6. `Installments`

Concrete, explicit installment rows per `StudentFee`, confirmed in §19.2 over deriving installment state from cumulative payments.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `student_fee_id` | uuid (composite FK → `StudentFees(school_id, id)`) | yes | |
| `sequence_number` | smallint | yes | `1` for a single-installment `StudentFee` |
| `amount` | numeric(12,2) | yes | This installment's share of `StudentFees.amount`, generated from the source `FeePaymentSchedule` at `StudentFees` creation time |
| `due_date` | date | yes | |
| `created_at`, `updated_at` | timestamptz | yes | |

**No stored payment-status column — deliberately derived, and distinct from §19.2's "explicit, not derived" principle.** §19.2 confirmed that the *existence and shape* of installments must be stored, explicit rows — not computed on the fly from a schedule description every time someone asks "what installments exist for this fee." Whether a *given* installment is currently paid is a much narrower, single-row computation (`SUM(payment allocations against this installment_id) >= Installments.amount`), and storing a separately-maintained `status` column for that would create a second source of truth that a bug could let drift out of sync with the actual allocation total. These are different questions — "what installments exist" (stored, per §19.2) versus "is this one paid" (derived from its allocations) — and this specification deliberately answers them differently rather than applying the same answer to both by default.

Keys/indexes: PK `id`; composite unique `(school_id, id)`; composite FK to `StudentFees`; unique `(student_fee_id, sequence_number)`; index `(school_id, due_date)` for overdue reporting.

RLS: school-owned; standard tenant policy.

---

### 7. `FeeAdjustments`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `student_fee_id` | uuid (composite FK → `StudentFees(school_id, id)`) | yes | |
| `adjustment_type` | enum `fee_adjustment_type` | yes | `SCHOLARSHIP_DISCOUNT`, `WAIVER`, `CORRECTION` — §19.5 |
| `amount` | numeric(12,2) | no | The adjustment amount (negative for a reduction). Null when `adjustment_type = WAIVER` and the whole remaining balance is being waived — `WAIVER` with a null `amount` means "the full outstanding amount on this `StudentFee`," not a specific figure |
| `reason` | text | yes | Mandatory — §19.5 |
| `approved_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | yes | Must hold an administrator role — enforced by the approval service, not a database constraint (role membership isn't something a FK alone can express) |
| `approved_at` | timestamptz | yes | |
| `created_at`, `updated_at` | timestamptz | yes | |

Every insert here produces a corresponding `SchoolAuditLogs` entry (§19.5, source-of-truth §6.10). Adjustments are never edited or deleted after creation — a mistaken adjustment is corrected with another `FeeAdjustments` row (likely `adjustment_type = CORRECTION`), the same additive-correction pattern used throughout this project (e.g. `InvoiceAdjustments` in the subscription-billing domain, source-of-truth §16.6).

Keys/indexes: PK `id`; composite unique `(school_id, id)`; composite FKs to `StudentFees` and `Users`.

RLS: school-owned; standard tenant policy; writes restricted to the adjustment-approval service, which enforces the administrator-role check before insert.

---

### 8. `StudentCredits`

A student's overpayment credit balance, confirmed in §19.4.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `student_id` | uuid (composite FK → `Students(school_id, id)`) | yes | |
| `amount` | numeric(12,2) | yes | The original credit amount created from the overpayment |
| `remaining_amount` | numeric(12,2) | yes | Decremented as the credit is applied against `Installments` over time; `0` once fully consumed |
| `source_payment_id` | uuid (composite FK → `Payments(school_id, id)`, [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §1) | yes | The payment whose overpayment created this credit. Replaces an earlier free-text `source_payment_reference` field — see decision register |
| `created_at`, `updated_at` | timestamptz | yes | |

`source_payment_id` and `PaymentAllocations.student_credit_id` cover two different events, not the same relationship: `source_payment_id` records which payment *created* the credit (the overpayment), while `PaymentAllocations.student_credit_id` records the credit being *spent* against an installment later. `PaymentAllocations` enforces exactly one of `payment_id`/`student_credit_id` per row (§20.4), so no single allocation row can ever do both — a real FK is needed on each side.

Applying a credit against an installment is recorded the same way an ordinary payment allocation is — via `PaymentAllocations.student_credit_id` ([`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §3, confirmed §20.4), not modeled as a separate table here — this table exists to track the credit's existence and remaining balance, not to duplicate the allocation mechanism.

Keys/indexes: PK `id`; composite unique `(school_id, id)`; composite FK to `Students`; composite FK to `Payments`; index `(school_id, student_id) WHERE remaining_amount > 0` for "does this student have unapplied credit" lookups.

RLS: school-owned; standard tenant policy.

---

## Security considerations

### Tenant isolation

All tables in this domain are school-owned and follow the same three-layer isolation model used throughout this project: trusted server-side `school_id` scoping, composite foreign keys wherever one school-owned row references another (into this domain's own tables, and into `Students`/`Classes`/`AcademicYears`/`AcademicTerms`/`Users`), and RLS as a database-level backstop.

### Snapshot immutability

`StudentFees.amount` is frozen at generation time and never recalculated from a later `FeeStructureItems.amount` edit (source-of-truth §7.3). This is the same immutable-snapshot principle already applied to subscription-billing's trial-term count (source-of-truth §16.3) and population snapshots (§16.4) — a fee definition can change going forward without silently rewriting what a student already owes for a period already billed. Corrections to an already-generated `StudentFee` go through `FeeAdjustments` (§7), never a direct edit to `StudentFees.amount`.

### Financial integrity

All money fields use `numeric(12,2)`; no floating-point arithmetic anywhere in installment splitting, credit application or adjustment amounts. `FeeAdjustments` rows are never edited or deleted, consistent with how this project treats every other financial correction (subscription-billing's `InvoiceAdjustments`, source-of-truth §16.6).

### Derived vs. stored state, applied deliberately

This domain makes two different calls on the same general question ("should this be stored or derived") and is explicit about why: `Installments` existence and shape are stored (§19.2 — avoids re-deriving a schedule on every view), but a single installment's paid/unpaid state is derived from its allocations (§6 above — avoids a second, independently-maintained flag that can drift out of sync with the actual numbers). Neither answer is "more correct" in general; each fits the specific risk it addresses.

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| Fee structure scope | One `FeeStructure` per class per academic year; term variation lives at the item level | **Confirmed** (§19.1) | `FeeStructures`/`FeeStructureItems` (§2–3) |
| Installments: explicit vs. derived | Explicit `Installments` rows generated per `StudentFee`, not derived from cumulative payments | **Confirmed** (§19.2) | `Installments` (§6) |
| Payment allocation | Manual, with an oldest-first default suggestion | **Confirmed** (§19.3) | Payment-recording service logic, not a schema field here |
| Overpayments | Held as student credit, applied against future installments | **Confirmed** (§19.4) | `StudentCredits` (§8) |
| Adjustment types and approval | `SCHOLARSHIP_DISCOUNT`/`WAIVER`/`CORRECTION`, administrator-approved, mandatory reason | **Confirmed** (§19.5) | `FeeAdjustments` (§7) |
| Receipt numbering | Per school, per academic year; database-level sequence for concurrency safety | **Confirmed** (§19.6) | Receipt-generation service, not a table in this document's scope |
| `FeeStructures` has no lock/publish status | Mutability protected by `StudentFees.amount` snapshotting, not a structure-level status field | **Design choice applying established precedent, not a new product decision** | `FeeStructures` (§2) |
| `FeeStructureItemTerms` default-to-all-terms | An item with no rows there applies to every term in the year | **Design choice, flagged for review** | `FeeStructureItems` (§3) |
| `FeePaymentSchedules` installment-split mechanics | Percentage-based split; due-date offset from `AcademicTerm.start_date` (or the year's earliest term for `ANNUAL`/`ONE_TIME` items) | **Confirmed** (§4) | `FeePaymentSchedules`/`FeePaymentScheduleInstallmentTemplates` (§4) |
| `Installments` payment status | Derived from allocations, not a stored column | **Design choice, distinct from §19.2's "explicit, not derived" principle** | `Installments` (§6) |
| `StudentCredits` source link | `source_payment_id`, a required composite FK to `Payments`, replacing an earlier free-text `source_payment_reference` | **Confirmed** | `StudentCredits` (§8) |

## Unresolved decisions

(None — the installment-split mechanics are now resolved, §4 above.)

## Not yet started

- Currency — already tracked as open in source-of-truth §12, and is a cross-cutting identity-tenancy concern (`SchoolSettings.currency_code`, `identity-tenancy-domain-model.md` §2) rather than something to resolve inside this domain specifically.

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o{ FEE_CATEGORIES : has
    SCHOOLS ||--o{ FEE_STRUCTURES : has
    ACADEMIC_YEARS ||--o{ FEE_STRUCTURES : "scopes"
    CLASSES ||--o{ FEE_STRUCTURES : "scopes"
    FEE_STRUCTURES ||--o{ FEE_STRUCTURE_ITEMS : has
    FEE_CATEGORIES ||--o{ FEE_STRUCTURE_ITEMS : categorizes
    FEE_STRUCTURE_ITEMS ||--o| FEE_PAYMENT_SCHEDULES : "split by"
    FEE_STRUCTURE_ITEMS ||--o{ STUDENT_FEES : generates
    STUDENTS ||--o{ STUDENT_FEES : owes
    ACADEMIC_TERMS ||--o{ STUDENT_FEES : "scopes (PER_TERM/CUSTOM only)"
    STUDENT_FEES ||--o{ INSTALLMENTS : "split into"
    STUDENT_FEES ||--o{ FEE_ADJUSTMENTS : "adjusted by"
    STUDENTS ||--o{ STUDENT_CREDITS : "may hold"

    FEE_CATEGORIES {
        uuid id PK
        uuid school_id FK
        text name UK
    }
    FEE_STRUCTURES {
        uuid id PK
        uuid school_id FK
        uuid academic_year_id FK
        uuid class_id FK
        text name "nullable"
    }
    FEE_STRUCTURE_ITEMS {
        uuid id PK
        uuid school_id FK
        uuid fee_structure_id FK
        uuid fee_category_id FK
        text name
        numeric amount
        enum frequency "ANNUAL / PER_TERM / ONE_TIME / CUSTOM"
    }
    FEE_PAYMENT_SCHEDULES {
        uuid id PK
        uuid school_id FK
        uuid fee_structure_item_id FK "unique"
        smallint installment_count
    }
    STUDENT_FEES {
        uuid id PK
        uuid school_id FK
        uuid student_id FK
        uuid fee_structure_item_id FK
        uuid academic_term_id FK "nullable - set for PER_TERM/CUSTOM"
        numeric amount "snapshotted at generation"
    }
    INSTALLMENTS {
        uuid id PK
        uuid school_id FK
        uuid student_fee_id FK
        smallint sequence_number
        numeric amount
        date due_date
    }
    FEE_ADJUSTMENTS {
        uuid id PK
        uuid school_id FK
        uuid student_fee_id FK
        enum adjustment_type "SCHOLARSHIP_DISCOUNT / WAIVER / CORRECTION"
        numeric amount "nullable - null means full waiver"
        text reason
        uuid approved_by_user_id FK
        timestamptz approved_at
    }
    STUDENT_CREDITS {
        uuid id PK
        uuid school_id FK
        uuid student_id FK
        numeric amount
        numeric remaining_amount
        uuid source_payment_id FK "→ Payments, not drawn here"
    }
```

**Diagram notes:**

- `Payments`/`PaymentAllocations` are not drawn here — they belong to [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md)'s own diagram, which now fully specifies them and draws real composite FKs into both `Installments` and `StudentCredits` (the latter being `PaymentAllocations.student_credit_id`, the draw-down link — distinct from `StudentCredits.source_payment_id` above, which is the creation link).
- `FeePaymentScheduleInstallmentTemplates` (the per-installment `percentage`/`due_date_offset_days` child table under `FeePaymentSchedules`, §4) is omitted from this diagram for brevity — its shape is now fully confirmed, just not drawn as a separate box above.
