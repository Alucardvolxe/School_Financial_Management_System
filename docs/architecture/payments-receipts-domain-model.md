# Payments and receipts domain model

Status: **Proposed, pending review.** Nothing here is implemented. No Prisma schema, SQL migration or application code should be generated from this document until it has been formally reviewed. This covers the business-rule narrative *and* the field-level entity specification for `Payments`, `PaymentAllocations`, `Receipts` ([`SOURCE_OF_TRUTH.md` §6.7](./SOURCE_OF_TRUTH.md#67-payments-and-receipts-domain)), following the same pattern as [`fees-domain-model.md`](./fees-domain-model.md), [`academic-management-domain-model.md`](./academic-management-domain-model.md) and [`people-domain-model.md`](./people-domain-model.md). Every business-rule question raised in this domain is resolved (§20.1–§20.4).

This domain depends on `StudentFees`/`Installments`/`StudentCredits` (fees domain, [`fees-domain-model.md`](./fees-domain-model.md)) and `Students` (people domain, [`people-domain-model.md`](./people-domain-model.md) §1), both specified. Two of this domain's business rules were already resolved as a side effect of the fees-domain work, not re-litigated here:

- **Payment allocation strategy** — manual, with an oldest-first default suggestion ([`fees-domain-model.md`](./fees-domain-model.md) §19.3).
- **Overpayment/credit policy** — excess becomes a `StudentCredits` balance, applied against future installments ([`fees-domain-model.md`](./fees-domain-model.md) §19.4).

The dependency between this domain and `StudentCredits` runs both ways, by design, not as an oversight: this domain's `PaymentAllocations.student_credit_id` (§3, §20.4) references `StudentCredits` to record a credit being *spent*, while `StudentCredits.source_payment_id` ([`fees-domain-model.md`](./fees-domain-model.md) §8) references `Payments.id` (§1 below) to record which payment's overpayment *created* the credit in the first place. These are two different FKs for two different events, not a circular redundancy — see the fuller explanation in `fees-domain-model.md` §8.

---

### 20.1 Payment/Receipt relationship: 1:1, automatic, immutable

Status: **Confirmed**

Recording a `Payments` row automatically creates exactly one `Receipts` row, in the same transaction — never a separate, on-demand action, and never a receipt covering more than one payment. A receipt is never reissued by editing; correcting a mistaken payment (wrong amount, wrong student) means voiding the original `Payments` row (and its paired receipt) and recording a new one, the same additive/void-and-recreate correction discipline already used throughout this project rather than editing a financial record in place.

This was chosen over treating `Receipts` as a separate, flexible entity (on-demand generation, potentially covering multiple payments, independent reissue) because the 1:1 automatic pairing matches this project's established pattern of generating a dependent record automatically and atomically alongside the record that triggers it — the same discipline already used for `Enrollments` generation during promotion (academic-management-domain-model.md §17.2: atomic, single transaction) and `StudentFees` generation from a `FeeStructureItem` (fees-domain-model.md §5). A combined receipt covering several payments, or an independent reprint/reissue capability, is a real feature some schools might want, but it's a separately-scoped addition on top of this simpler baseline, not something to design in now speculatively.

### 20.2 Payment method: same fixed enum as subscription-billing

Status: **Confirmed**

`Payments.method` uses the identical fixed enum already confirmed for `SubscriptionPayments` (source-of-truth §16.9): `BANK_TRANSFER`, `MOBILE_MONEY`, `CASH`, `CHEQUE`, `OTHER`. Specific provider/transaction detail (which mobile money network, a bank reference number) goes in a free-text `reference` field alongside it, not into the category itself — same split already established for `SubscriptionPayments.reference`.

This was chosen over a narrower, cash-only v1 enum because schools already receive fee payments via bank transfer and mobile money in practice, not exclusively cash, even though source-of-truth §6.7 names cash as the *primary* initial focus — reusing the already-confirmed enum costs nothing now and avoids two parallel payment-method vocabularies existing in one system (one for subscription billing, a different one for school fees) that would need to be reconciled later anyway.

### 20.3 Payment status: RECORDED/VOIDED, administrator-approved void

Status: **Confirmed**

`Payments.status` is a two-value enum: `RECORDED` (the default at creation) and `VOIDED`. This closes a gap the subscription-billing document's §16.9 had already assumed existed ("mirrors the school-fee `Payments` pattern, source-of-truth §6.7") before it was actually confirmed here — it's now confirmed, and matches what that earlier citation assumed.

Voiding a mistaken payment requires a mandatory reason and administrator-role approval, mirroring `FeeAdjustments`' approval discipline (fees-domain-model.md §19.5) — a financial correction gets the same control (not any staff member unilaterally reversing a recorded payment) applied consistently everywhere else in this project (`Schools`/`Staff` status transitions, `FeeAdjustments`). Voiding never deletes the `Payments` row, its paired `Receipts` row (§20.1), or its `PaymentAllocations` — all three stay in place historically, exactly as recorded; `status = VOIDED` just marks the payment as no longer counted toward any outstanding balance. A corrected payment (if one was actually received, just recorded wrong) is a new `Payments` row, not an edit to the voided one — the same void-and-recreate pattern already established in §20.1.

### 20.4 PaymentAllocations also covers credit draw-down

Status: **Confirmed**

`PaymentAllocations` is the single table for "this amount is allocated to this `Installment`," regardless of whether the amount came from a newly-recorded `Payments` row or from drawing down an existing `StudentCredits` balance (fees-domain-model.md §19.4/§8). Each `PaymentAllocations` row has exactly one of `payment_id` or `student_credit_id` set (a `CHECK`/application rule enforces this, the same "exactly one of two possible targets" pattern already used for `SubscriptionPayments` in the subscription-billing domain, source-of-truth §16's entity spec) — the source differs, but the shape of "an amount, allocated to an installment" doesn't.

This was chosen over a separate `CreditApplications` entity because "how was this installment paid off" should be answerable from one table regardless of source, and because a `PaymentAllocations`-shaped row (amount, installment, allocated-at) is identical in both cases — a separate entity would duplicate that shape and its validation logic (allocation can't exceed the installment's remaining balance, allocations across one target must reconcile with that target's total) for no structural benefit.

---

## Entity specification

Scope: `Payments`, `Receipts`, `PaymentAllocations`. All three are school-owned (carry `school_id`, RLS-protected).

Conventions follow [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md)'s conventions section: UUID primary keys, `snake_case` database naming, `numeric(12,2)` for every money field, `created_at`/`updated_at` on mutable entities, composite unique `(school_id, id)` wherever a later table needs a tenant-safe composite foreign key back to it.

This domain depends on `Students` (people-domain-model.md §1) and `Installments`/`StudentCredits` (fees-domain-model.md §6, §8), both specified — all FKs below are real composite foreign keys.

---

### 1. `Payments`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `student_id` | uuid (composite FK → `Students(school_id, id)`) | yes | |
| `amount` | numeric(12,2) | yes | |
| `payment_date` | date | yes | The date the payment was actually received — distinct from `recorded_at` below, since recording can happen after the fact |
| `method` | enum `payment_method` | yes | `BANK_TRANSFER`, `MOBILE_MONEY`, `CASH`, `CHEQUE`, `OTHER` — §20.2 |
| `reference` | text | no | Specific provider/transaction detail for the chosen method — §20.2 |
| `recorded_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | yes | Whoever recorded the payment |
| `recorded_at` | timestamptz | yes | |
| `status` | enum `payment_status` | yes | `RECORDED` (default), `VOIDED` — §20.3 |
| `voided_reason` | text | no | Required (application-enforced) when `status = VOIDED`, null otherwise — §20.3 |
| `voided_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | no | Must hold an administrator role — enforced by the void service, not a database constraint, same as `FeeAdjustments.approved_by_user_id` (fees-domain-model.md §7) |
| `voided_at` | timestamptz | no | |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (for `Receipts`/`PaymentAllocations` composite FKs); composite FKs to `Students` and `Users`; index `(school_id, student_id)`.

**Never deleted, never edited after creation** except the void fields (§20.3) — a `CHECK`/application rule ties `voided_reason`/`voided_by_user_id`/`voided_at` to `status = VOIDED` together, the same four-fields-together transition discipline already used for `Staff.status` (people-domain-model.md §18.7). Every void produces a `SchoolAuditLogs` entry (source-of-truth §6.10).

RLS: school-owned; standard tenant policy. Writes to the void fields restricted to the dedicated void-approval service, which enforces the administrator-role check before update — same pattern as `FeeAdjustments`.

---

### 2. `Receipts`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `payment_id` | uuid (composite FK → `Payments(school_id, id)`, unique) | yes | 1:1 with `Payments` — §20.1 |
| `academic_year_id` | uuid (composite FK → `AcademicYears(school_id, id)`) | yes | Snapshotted at creation as the school's current academic year at the time of payment — exists purely to scope the numbering sequence below, not a business fact about the receipt itself. **Design choice, not separately asked as its own question**: a payment is assumed to settle current-year obligations, consistent with how `Installments`/`StudentFees` are generated against the current year's structures |
| `sequence_number` | integer | yes | The per-`(school_id, academic_year_id)` sequence number — fees-domain-model.md §19.6 |
| `issued_at` | timestamptz | yes | Set in the same transaction as the paired `Payments.recorded_at` — §20.1 |
| `created_at` | timestamptz | yes | No `updated_at` — immutable, insert-only, same convention as other append-only records in this project (e.g. `SchoolAuditLogs`) |

Keys/indexes: PK `id`; composite unique `(school_id, id)`; unique `(school_id, payment_id)` (enforces the 1:1 pairing, §20.1); unique `(school_id, academic_year_id, sequence_number)` (the actual receipt-numbering uniqueness, generated via a database-level sequence per `(school_id, academic_year_id)` for concurrency safety — §19.6); composite FK to `AcademicYears`.

**Never updated or deleted.** Voiding the paired `Payments` row (§20.3) does not delete or alter the `Receipts` row — the receipt remains exactly as issued, a historical record that a (now-voided) payment was received at that time, under that number. This is deliberate: the receipt number sequence must never have gaps or reused numbers even when the underlying payment turns out to have been a mistake.

RLS: school-owned; standard tenant policy, read/write only through the payment-recording service (no direct insert path — a `Receipts` row only ever comes from recording a `Payments` row, §20.1).

---

### 3. `PaymentAllocations`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `payment_id` | uuid (composite FK → `Payments(school_id, id)`) | no | Exactly one of `payment_id`/`student_credit_id` is set — §20.4 |
| `student_credit_id` | uuid (composite FK → `StudentCredits(school_id, id)`, fees-domain-model.md §8) | no | The other half of the exactly-one-of pair — §20.4 |
| `installment_id` | uuid (composite FK → `Installments(school_id, id)`, fees-domain-model.md §6) | yes | |
| `amount` | numeric(12,2) | yes | |
| `allocated_by_user_id` | uuid (composite FK → `Users(school_id, id)`) | yes | |
| `allocated_at` | timestamptz | yes | |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite unique `(school_id, id)`; composite FKs to `Payments`, `StudentCredits`, `Installments`, `Users`; a `CHECK` constraint enforcing exactly one of `payment_id`/`student_credit_id` is non-null (the same pattern already used for `SubscriptionPayments`' dual-target check, source-of-truth §16's entity spec); index `(installment_id)` for "how was this installment paid off" lookups; index `(payment_id)`; index `(student_credit_id)`.

**Validation, confirmed by source-of-truth §6.7, enforced by the allocation service rather than a single `CHECK`:**

- The sum of `PaymentAllocations.amount` for one `installment_id`, across every source, must never exceed that `Installments.amount` — no over-allocation.
- The sum of `PaymentAllocations.amount` for one `payment_id`, plus whatever portion of that payment became a `StudentCredits` row at recording time (fees-domain-model.md §19.4), must exactly equal `Payments.amount` — no silently-lost unallocated money. A payment never has a leftover amount that is neither allocated nor turned into credit.

RLS: school-owned; standard tenant policy. Writes restricted to the payment-recording/allocation service, which performs the validation above transactionally (source-of-truth §6.7: "payment allocation must be validated and performed transactionally").

---

## Security considerations

### Tenant isolation

All three tables are school-owned and follow the same three-layer isolation model used throughout this project: trusted server-side `school_id` scoping, composite foreign keys wherever one school-owned row references another (into this domain's own tables, and into `Students`/`Installments`/`StudentCredits`/`Users`/`AcademicYears`), and RLS as a database-level backstop.

### Void-not-delete financial integrity

Neither `Payments` nor `Receipts` is ever deleted. A mistaken payment is voided (status flip, with mandatory reason and administrator approval, §20.3) and corrected by recording a new payment — the same void-and-recreate discipline this project applies everywhere financial records need correction (`FeeAdjustments`, `InvoiceAdjustments` in the subscription-billing domain). `Receipts` numbering integrity depends on this: a receipt number is never reused or gapped just because the payment behind it turned out to be wrong.

### Financial integrity

All money fields use `numeric(12,2)`; no floating-point arithmetic. `PaymentAllocations`' dual-target `CHECK` constraint mirrors the identical pattern already used for `SubscriptionPayments` in the subscription-billing domain, keeping "exactly one of two possible sources" expressed the same way everywhere it occurs in this project.

### Receipt-number concurrency safety

Same requirement and same resolution as fees-domain-model.md §19.6: the `(school_id, academic_year_id, sequence_number)` sequence must be generated by a database-level mechanism (a scoped sequence, or an equivalent atomic increment under row-level locking) at receipt creation time, never by computing `MAX(sequence_number) + 1` in application code before inserting.

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| Payment/Receipt relationship | 1:1, automatic, immutable | **Confirmed** (§20.1) | `Receipts.payment_id` unique (§2) |
| Payment method | Same fixed enum as `SubscriptionPayments` | **Confirmed** (§20.2) | `Payments.method` (§1) |
| Payment status and void mechanics | `RECORDED`/`VOIDED`, administrator-approved void | **Confirmed** (§20.3) | `Payments.status` and void fields (§1) |
| `PaymentAllocations` credit draw-down | Same table as payment allocations, discriminated by which FK is set | **Confirmed** (§20.4) | `PaymentAllocations.student_credit_id` (§3) |
| `Receipts.academic_year_id` | Snapshotted as the school's current year at payment time, exists to scope receipt numbering | **Design choice, not separately asked as its own question** | `Receipts` (§2) |

## Unresolved decisions

(None — all business-rule questions raised in this domain are resolved: §20.1–§20.4.)

## Not yet started

(Nothing — both the business-rule narrative and the field-level entity specification are now complete for this domain.)

---

## ER diagram

```mermaid
erDiagram
    STUDENTS ||--o{ PAYMENTS : makes
    PAYMENTS ||--|| RECEIPTS : "generates (1:1)"
    ACADEMIC_YEARS ||--o{ RECEIPTS : "scopes numbering for"
    PAYMENTS ||--o{ PAYMENT_ALLOCATIONS : "allocated via"
    STUDENT_CREDITS ||--o{ PAYMENT_ALLOCATIONS : "drawn down via"
    INSTALLMENTS ||--o{ PAYMENT_ALLOCATIONS : "paid off via"

    PAYMENTS {
        uuid id PK
        uuid school_id FK
        uuid student_id FK
        numeric amount
        date payment_date
        enum method "BANK_TRANSFER / MOBILE_MONEY / CASH / CHEQUE / OTHER"
        text reference "nullable"
        uuid recorded_by_user_id FK
        timestamptz recorded_at
        enum status "RECORDED / VOIDED"
        text voided_reason "nullable"
        uuid voided_by_user_id FK "nullable"
        timestamptz voided_at "nullable"
    }
    RECEIPTS {
        uuid id PK
        uuid school_id FK
        uuid payment_id FK "unique - 1:1"
        uuid academic_year_id FK
        integer sequence_number "unique per school+year"
        timestamptz issued_at
    }
    PAYMENT_ALLOCATIONS {
        uuid id PK
        uuid school_id FK
        uuid payment_id FK "nullable - exactly one of this and student_credit_id"
        uuid student_credit_id FK "nullable"
        uuid installment_id FK
        numeric amount
        uuid allocated_by_user_id FK
        timestamptz allocated_at
    }
```

**Diagram notes:**

- `STUDENTS`, `INSTALLMENTS`, `STUDENT_CREDITS` and `ACADEMIC_YEARS` are drawn here as external entities (their full shape lives in [`people-domain-model.md`](./people-domain-model.md), [`fees-domain-model.md`](./fees-domain-model.md) and [`academic-management-domain-model.md`](./academic-management-domain-model.md) respectively) to show the real foreign keys now that all three dependencies are specified.
- `STUDENT_CREDITS.source_payment_id` (the FK pointing back into `PAYMENTS`, [`fees-domain-model.md`](./fees-domain-model.md) §8) is not drawn as an edge here — it belongs to that document's own diagram, which draws `StudentCredits` in full. This diagram only draws the reverse direction (`STUDENT_CREDITS ||--o{ PAYMENT_ALLOCATIONS`), the credit being spent, not created.
- `USERS` (identity-tenancy domain) is not drawn — `recorded_by_user_id`, `voided_by_user_id` and `allocated_by_user_id` all target that domain's own diagram.
