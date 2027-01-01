# Subscription & billing domain model (for review)

Status: **Proposed — revision 1, pending review.** Nothing here is implemented. No Prisma schema, SQL migration or application code should be generated from this document until it has been formally reviewed and approved for implementation. Every business-rule question originally raised in this domain has since been resolved (see the decision register) or explicitly scoped out (see "Explicitly out of scope" below) — what remains before implementation is a structural review of this document itself (entities, relationships, RLS, naming). This document's former forward-referenced dependencies (`AcademicTerms`/`Enrollments`/`Students`/`Staff`, below) are now reconciled: both the academic management and people domains have since been fully specified, and `TermOperationConfirmations.academic_term_id` is a real composite foreign key (§6) rather than a loose forward reference.

Revision history: this is the first revision. It follows the sequence of subscription-design decisions made after [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md) revision 4, picking up from the unanswered population-snapshot-review question recorded in that work's handoff.

Scope: `ServicePlans`, `PricingTierDefinitions`, `RestrictionStageDefinitions`, `SchoolSubscriptions`, `SubscriptionPlanChangeRequests`, `TermOperationConfirmations`, `PopulationSnapshots`, `PopulationSnapshotDisputes`, `SubscriptionInvoices`, `InvoiceAdjustments`, `SubscriptionPayments`, `ManualPlatformRestrictions`.

This domain depends on entities owned elsewhere: `AcademicTerms` (academic management domain, [`academic-management-domain-model.md`](./academic-management-domain-model.md) §2) and `Students`/`Staff` (people domain, [`people-domain-model.md`](./people-domain-model.md) §1, §4). All three now have full field-level entity specifications — `TermOperationConfirmations.academic_term_id` below is a real composite foreign key, not a loose forward reference. `Enrollments`/`Staff` records are referenced only in narrative (as what a population-snapshot recount queries against), not as stored foreign keys anywhere in this document's own tables.

Conventions used below are the same as [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md)'s conventions section: UUID primary keys on main entity tables, composite primary keys on pure join/definition tables where a surrogate key would add nothing, `snake_case` database naming, `timestamptz` for all timestamps, `created_at`/`updated_at` on mutable entities, and an immutable-event naming pattern (`occurred_at`, no `updated_at`) on append-only tables. Money columns use `numeric(12,2)` (Prisma `Decimal`) — never floating point, per [`SOURCE_OF_TRUTH.md` §6.6](./SOURCE_OF_TRUTH.md#66-fees-domain) and source-of-truth §7.4.

---

## Business rules and rationale

This section records the business rules for what the platform charges a school to use the system (source-of-truth §2.1's "potential later capability," now substantially designed through a dedicated planning pass). It is distinct from source-of-truth §6.6–§6.8's school fee domain: subscription billing is money schools pay the platform, not money schools collect from their own students (source-of-truth §7.6). This narrative was originally drafted directly into `SOURCE_OF_TRUTH.md` §16 and has since been moved here in full, alongside this domain's entity specification, per that document's own "lean index, full narrative lives with the domain" restructuring.

### 16.1 Billing cycle

Status: **Confirmed**

Subscription billing is per school-specific academic term, not a universal monthly or annual cycle. Each school has its own academic calendar (source-of-truth §6.4), and the subscription billing cycle follows that school's configured terms.

Billing is postpaid: the platform waits until a term ends, calculates the relevant active student/staff population, captures a population snapshot, calculates the charge, generates an invoice, and gives the school a payment deadline. See §16.4–§16.6 below for the exact mechanics.

Schools are charged only for terms they actually operate — there is no automatic full-term charge during a holiday or inactive period.

**Additional programmes (e.g. vacation classes), confirmed: out of v1 scope.** Nothing in this subscription-billing domain models additional-programme pricing. There is no concrete additional-programme type defined anywhere in the project yet (no vacation-class entity, no enrollment model, nothing to price against), and this platform's subscription billing does not depend on it — core term billing works whether or not additional programmes ever exist. The one constraint that does carry forward if this is designed later: an additional programme must never be automatically treated as a full academic term for billing purposes (i.e. it cannot silently trigger a population snapshot or consume a trial term the way a confirmed-operated term does). Everything else — whether/how it's priced, who enrolls, what its own lifecycle looks like — is deferred to a future, separately-scoped feature once an actual programme is proposed.

### 16.2 Operated-term definition

Status: **Confirmed — hybrid**

Whether a given academic term counts toward billing is determined by a hybrid process, not pure automation and not pure manual declaration:

1. The term's configured end date passes → the system automatically flags it as pending confirmation.
2. The school administrator confirms whether the term was actually operated (or flags it as not operated).
3. If the school never confirms within a configured timeout, the system defaults to assuming the term was operated (protecting platform revenue) and flags the term for platform review (protecting against a wrong auto-assumption going unnoticed).

**Confirmation timeout, confirmed: 14 calendar days.** Chosen to match the existing plan-upgrade payment window (§16.11 below) — one consistent "standard" response deadline across the product, rather than a different duration for every similar kind of window.

Only a term confirmed (or defaulted-and-flagged) as operated triggers a population snapshot and, where applicable, consumes a trial term (§16.3 below).

### 16.3 Trial arrangement

Status: **Confirmed**

A new school's first N operated terms are billed at zero. N is a platform-configurable value (not negotiated per school), snapshotted onto the school's subscription record at the time it is created so a later platform-wide change to the default does not retroactively change an in-progress trial — the same immutable-snapshot principle used for fee obligations (source-of-truth §7.3) and population snapshots (§16.4 below).

**Default value of N, confirmed: 1 operated term.** A new school gets one full operated term free before subscription billing begins. This remains an ordinary configurable value on `ServicePlans` (platform management can set a different trial length per plan), not a hardcoded constant — only the default starting point is fixed here.

### 16.4 Population snapshot and review

Status: **Confirmed**

At the end of each operated term, the platform captures a population snapshot: the count of currently billable students and staff. Before an invoice is generated, the school administrator gets a review/dispute window to inspect the snapshot and flag a discrepancy. Once reviewed (or the window closes) the snapshot locks and becomes immutable; the invoice is generated only from a locked snapshot.

This was decided over the alternative of generating the invoice immediately and handling corrections afterward — review-before-invoicing was chosen specifically because this platform already committed to snapshot-based billing to avoid guessing, and an auto-invoiced, possibly-wrong bill undercuts that intent.

**Dispute resolution mechanism, confirmed: recount from underlying records, not a manual platform override.** Student and staff counts are *derived* data — computed from the academic/people domain's enrollment and staff records (source-of-truth §6.3–§6.4), which the school itself maintains. A dispute is therefore resolved one of two ways: either the school's own underlying record was wrong (a withdrawal never marked, a leave status not updated) — the school corrects that record and the system recounts automatically against the current data; or the recount confirms the original figure and the dispute is unfounded. Platform staff verify that a dispute is legitimate and may direct the school to a specific record that needs correcting, but nobody — platform staff included — manually types in a corrected count independent of the underlying records. This keeps exactly one source of truth for a school's population count; there is no separate "platform override" number living anywhere.

**Unresolved dispute at window close, confirmed: lock and flag, don't stall.** If the review window closes while a dispute is still open, the snapshot locks at whatever count it currently holds and the invoice generates on schedule — billing is never held hostage by one slow dispute. The dispute is flagged for platform review, and if it's later resolved in the school's favor, the fix goes through the standard `InvoiceAdjustments` correction path (§16.6 below), the same as any other post-finalization correction. This mirrors the same "assume and flag" pattern already used for the operated-term confirmation timeout (§16.2 above).

**Review window duration, confirmed: 7 calendar days.** Shorter than the 14-day operated-term confirmation window (§16.2 above), deliberately: reviewing a population count is a narrower task than deciding whether a whole term was operated, and this window stacks *after* that one — a matching 14-day duration here would let total time from term-end to invoice stretch to 28 days. 7 days keeps that overall pipeline reasonable while still giving the school a real chance to catch a wrong count.

### 16.5 Population counting rules

Status: **Confirmed**

**Students** — count: currently enrolled students, and students on approved leave of absence. Exclude: withdrawn students, graduated students, and students whose enrollment has formally ended.

**Staff** — count: currently employed staff, and staff on approved leave of absence. Exclude: suspended staff and terminated staff.

### 16.6 Invoice finalization and correction

Status: **Confirmed**

Once a population snapshot locks, an invoice is generated from it and is immutable from that point: its charge fields are never edited and the row is never deleted. If an error is discovered later, the fix is an additive `InvoiceAdjustments`-style correction record layered on top of the original invoice — not a void-and-reissue of the invoice itself. This mirrors how fee-structure corrections (source-of-truth §7.3) and receipt/payment corrections (source-of-truth §7.4) already work elsewhere in this system: originals stay untouched, corrections are their own auditable entity.

The payment deadline is counted from invoice finalization, not from the original term-end date — so a slow snapshot-review process (§16.4 above) never eats into the school's actual time to pay.

### 16.7 Student and staff pricing

Status: **Confirmed**

The platform supports two configurable pricing models, independently for students and for staff (a plan may mix, e.g. tiered for students and per-unit for staff):

- **Per-unit**: a configured flat amount charged for each active student (or staff member).
- **Tiered**: platform administrators configure population ranges and a price per range (e.g. up to 100 students, 101–250, 251–500).

**Tier boundary mechanics, confirmed:**

- Each tier's `min_count` is inclusive, and a tier's range runs through its `max_count` inclusive — e.g. a tier configured as 1–100 and the next as 101–250 leaves no gap and no overlap; a population of exactly 100 falls in the first tier, 101 in the second.
- There is no separate minimum-charge concept. The lowest configured tier's price is the de facto floor for any school with a nonzero billable population — simplest option, no extra configuration surface. (A school with zero billable population in a term, e.g. mid-withdrawal, is a separate edge case for the billing service to handle, not a pricing-tier concern.)
- The highest configured tier is open-ended by default (`max_count = null`): the same price applies no matter how large a school's population grows past the top of the configured range. No gap, no platform-admin action required as schools grow.

**Plan catalogue, confirmed: no fixed catalogue, by design.** `ServicePlans`, `PricingTierDefinitions` and `RestrictionStageDefinitions` are ordinary database rows that platform management creates, edits and retires (`is_active = false`, never deleted) at runtime — not hardcoded enums, not seed fixtures baked into a migration. No specific plan names, pricing figures, tier boundaries or restriction-stage configuration are fixed by this specification, and none need to be decided before the schema can be built; the schema's job is to support an arbitrary, changing set of plans without a code change, and it already does. When the business later settles on a permanent plan, that's a data-entry/configuration action through the platform admin interface, not a schema revision.

One operational consequence worth noting: at launch these tables start empty, so no school can be assigned a plan until platform management has created at least one plan row (even a rough draft) — that's a rollout step, not a design gap.

### 16.8 Grace period and graduated restrictions

Status: **Confirmed**

When a subscription invoice goes unpaid past its deadline, the school does not lose access immediately. The sequence is:

1. **Grace period**: starts automatically the moment the payment deadline passes. Duration is configured per service plan (not platform-wide).
2. **Restriction stages**: an ordered, per-plan sequence of increasingly restrictive feature lockouts. Progression from the grace period through each stage to full suspension is fully automatic and time-based — no platform admin action is required at each escalation step. Platform admins configure, per plan, which features are disabled at each stage and how long a school stays at each stage before escalating further.
3. **Full suspension** (the final stage): normal school operations are blocked, though school administrators retain limited read-only access (viewing student/financial records, settling the subscription, contacting support, requesting reactivation) — they cannot modify records or use normal operational features.

**Restriction stage catalogue, confirmed: no fixed catalogue, by design — same pattern as the plan catalogue (§16.7 above).** The actual named stages, how many exist, and which features are disabled at each are ordinary `RestrictionStageDefinitions` rows platform management configures per plan at runtime, not a hardcoded list in this specification.

**Full-suspension baseline access, confirmed: hardcoded, not configurable.** The specific actions a school administrator retains during full suspension — viewing student/financial records read-only, settling the subscription, contacting support, requesting reactivation — are enforced by the system itself, independent of whatever a platform admin configures in a stage's disabled-feature list. This is a deliberate exception to "stages are ordinary configurable data": those actions are exactly what a school needs to pay its way out of suspension, so a platform admin's configuration mistake must never be able to remove them. Every other stage's feature restrictions remain ordinary configurable data.

Exact stage durations and the notification schedule across these stages are not yet decided (see source-of-truth §12).

### 16.9 Payment verification and reactivation

Status: **Confirmed**

For v1, subscription payments are recorded manually: a platform staff member records that payment was received — there is no payment-gateway integration yet, matching how school-side fee payments are also manually recorded (source-of-truth §7.4). This manual recording is what "payment verified" means in v1.

**Payment method, confirmed: a fixed, closed category enum, not free text.** `BANK_TRANSFER`, `MOBILE_MONEY`, `CASH`, `CHEQUE`, `OTHER`. Keeping this a closed set (rather than free text) means collections can be reported on by category reliably; the specific provider or transaction detail (e.g. which mobile money network, a transfer reference number) goes in the existing free-text reference field alongside it, not into the category itself.

Reactivation is **fully automatic** once a payment is verified — there is no separate "manual review for exceptional cases" category. (This narrows an earlier framing from this project's planning history, which described automatic reactivation "subject to exceptional-case review"; that general exception category is removed in favor of the narrower rule below.) The only thing that does not automatically lift on a verified subscription payment is an independent, separately-tracked manual platform restriction (§16.10 below) — those are never auto-lifted by a subscription payment, since subscription suspension and administrative/manual suspension are deliberately independent (source-of-truth §4.4).

### 16.10 Plan entitlements, subscription restrictions and manual restrictions

Status: **Confirmed**

Three independent conditions determine a school's effective feature access, and must never be conflated:

1. **Plan entitlements** — what the school's current service plan allows.
2. **Subscription restrictions** — temporary restrictions from unpaid subscription invoices (§16.8 above), lifted automatically once payment is verified (§16.9 above).
3. **Manual platform restrictions** — restrictions imposed by the platform team for operational/policy reasons, independent of subscription status, lifted only by explicit platform action.

Paying an overdue subscription must never lift a manual platform restriction, and lifting a manual platform restriction must never restore a feature still blocked by an unpaid subscription or by the plan itself.

### 16.11 Plan upgrades and downgrades

Status: **Confirmed**

**Upgrades** require platform approval and successful payment — this is a cash-and-carry policy; approval alone does not activate the upgrade. After approval, the school has a 14-calendar-day window to pay the prorated difference for the remainder of the current billing cycle; if payment is not verified within that window, the pending upgrade expires automatically (audited) and the school remains on its original plan. The full upgraded-plan price applies starting the next billing cycle.

**Downgrades** require platform approval and take effect at the next billing cycle; the school retains its current plan and feature access until then.

**Proration formula**: `(new plan price − old plan price) × (days remaining in the term ÷ total days in the term)`, using calendar days, with partial days rounded up (in the platform's favor).

### 16.12 Notification triggers

Status: **Confirmed scope, mechanism deferred**

There is no notification infrastructure designed anywhere in this project yet — no email/SMS provider decision, no `Notifications` domain in the entity inventory (source-of-truth §6). Notifications will eventually be a cross-cutting concern used well beyond subscription billing (e.g. import completion, payment reminders elsewhere in the system), so the actual delivery entity/mechanism is deliberately **not** designed as part of the subscription domain — that belongs to a future dedicated notification domain, designed once, reused everywhere.

What is confirmed now is the list of subscription-lifecycle events that warrant a notification, so a future notification domain has a concrete checklist to implement against:

- Population snapshot captured (review/dispute window opens) — §16.4 above
- Snapshot locked / invoice finalized (payment deadline starts) — §16.6 above
- Payment deadline approaching (some number of days before — exact lead time not yet decided)
- Payment deadline passed (grace period starts) — §16.8 above
- Each restriction-stage escalation, including entering full suspension — §16.8 above
- Payment verified / reactivation — §16.9 above
- Plan upgrade approved (payment window opens) and upgrade expired unpaid — §16.11 above
- Trial ending soon / trial consumed — §16.3 above

### 16.13 Entity specification

See the entity specification below (fields, keys, RLS, lifecycle states) and the ER diagram built from the rules above. Every business-rule question originally raised throughout §16 has now been resolved or explicitly scoped out (see the decision register and "Explicitly out of scope" list further down); what remains before implementation is a structural review of this document itself, not further business decisions.

---

## Platform plan configuration (global, not school-owned)

## 1. `ServicePlans`

Defines what a school is entitled to and how it is charged. Single UUID primary key.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Unique. No fixed catalogue is specified here, by design — platform management creates and edits `ServicePlans` rows at runtime rather than the schema fixing a set of plan names, confirmed in §16.7 |
| `student_pricing_model` | enum `pricing_model` | yes | `PER_UNIT` or `TIERED` |
| `student_per_unit_rate` | numeric(12,2) | no | Required when `student_pricing_model = PER_UNIT`; null otherwise |
| `staff_pricing_model` | enum `pricing_model` | yes | `PER_UNIT` or `TIERED` — independent of `student_pricing_model`, confirmed in §16.7 |
| `staff_per_unit_rate` | numeric(12,2) | no | Required when `staff_pricing_model = PER_UNIT`; null otherwise |
| `trial_terms` | smallint | yes | Number of a new school's operated terms billed at zero under this plan. Default value confirmed as 1 (§16.3); remains ordinary configurable data — a specific plan can set a different trial length |
| `grace_period_days` | smallint | yes | Per-plan, confirmed. Days after the payment deadline before the first restriction stage begins |
| `is_active` | boolean | yes | Whether the plan can still be newly assigned to a school; retired plans remain readable for schools already on them |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; unique `name`.

**Tiered pricing**, when `student_pricing_model` or `staff_pricing_model` is `TIERED`, is defined by rows in `PricingTierDefinitions` (§2) rather than columns here — a plan may use tiers for students and per-unit for staff, or any other combination, per §16.7.

RLS: none — global platform configuration. Readable by school applications (to display entitlements) and writable only by platform roles holding the relevant permission.

---

## 2. `PricingTierDefinitions`

One row per population-count band for a given plan and population type. Only populated for plans using `TIERED` pricing for that population type.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `service_plan_id` | uuid (FK → `ServicePlans.id`) | yes | |
| `population_type` | enum `population_type` | yes | `STUDENT` or `STAFF` |
| `min_count` | integer | yes | Inclusive lower bound of the band |
| `max_count` | integer | no | Inclusive upper bound. Null on the highest-`min_count` row for a given `(service_plan_id, population_type)`, confirmed: the top tier is always open-ended by default — no ceiling, same price regardless of how large the school's population grows, no platform-admin action required as schools grow |
| `price` | numeric(12,2) | yes | Flat charge for a population falling in this band. The lowest tier's price is the de facto floor charge for any school with a nonzero billable population — there is no separate minimum-charge field, confirmed |

Keys/indexes: PK `id`; index `(service_plan_id, population_type, min_count)`. A `CHECK`/application rule must guarantee bands for the same `(service_plan_id, population_type)` do not overlap and leave no gap: each band's `min_count` must equal the previous band's `max_count + 1` (both bounds inclusive, confirmed — §16.7), and exactly one band per `(service_plan_id, population_type)` has `max_count = null`.

RLS: none — global platform configuration, same access rule as `ServicePlans`.

---

## 3. `RestrictionStageDefinitions`

The ordered graduated-restriction ladder a school walks down when its subscription invoice goes unpaid past the grace period. Per-plan, confirmed.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `service_plan_id` | uuid (FK → `ServicePlans.id`) | yes | |
| `stage_order` | smallint | yes | 1, 2, 3… — defines escalation sequence after the grace period ends |
| `name` | text | yes | e.g. `INITIAL_RESTRICTION`, `FULL_SUSPENSION` — no fixed catalogue, confirmed. Platform management defines, renames and reorders stages per plan at runtime; nothing here hardcodes specific stage names |
| `duration_days` | smallint | no | How long a school stays at this stage before automatically escalating to the next; null on the final stage (full suspension), which has no further escalation |
| `disabled_feature_keys` | text[] or jsonb | yes | Which feature keys are blocked while a school sits at this stage. May never include a key in the reserved full-suspension baseline set (see below) — enforced by a `CHECK`/application validation rule at write time, not just at the authorization-check layer |

Keys/indexes: PK `id`; unique `(service_plan_id, stage_order)`.

**Progression is fully automatic**, confirmed: a school advances from grace period → stage 1 → stage 2 → … purely on elapsed time, with no platform admin action required at each step. Platform review is reserved for genuine exceptions, not routine escalation (see §9).

**Full-suspension baseline access is hardcoded, not configurable — confirmed exception to "stages are platform-configurable data."** A fixed, reserved set of feature keys (view-only student records, view-only financial records/outstanding balances/payment history, settling the subscription, contacting platform support, requesting reactivation) is defined in application code, not in any `RestrictionStageDefinitions` row, and the authorization layer always permits these regardless of what any stage's `disabled_feature_keys` says — including the final (full-suspension) stage. This is deliberate: those are exactly the actions a school needs to pay its way out of suspension, so a platform admin's configuration mistake must never be able to remove them. Every other stage's restrictions remain ordinary configurable data (§16.8).

RLS: none — global platform configuration, same access rule as `ServicePlans`.

---

## School-owned subscription state

## 4. `SchoolSubscriptions`

One row per school — its current plan, trial status, and current restriction position. School-owned, RLS-protected.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`, unique) | yes | One subscription record per school |
| `service_plan_id` | uuid (FK → `ServicePlans.id`) | yes | Current effective plan |
| `trial_terms_total` | smallint | yes | Snapshotted from `ServicePlans.trial_terms` at subscription creation — see "Trial snapshotting" below |
| `trial_terms_consumed` | smallint | yes | Incremented each time an operated term under this subscription is billed at zero under the trial |
| `restriction_stage` | enum `restriction_stage` | yes | `NORMAL`, `GRACE_PERIOD`, or a reference to the current `RestrictionStageDefinitions` row (`stage_order`), or `SUSPENDED` for the terminal stage |
| `restriction_stage_entered_at` | timestamptz | yes | When the school entered its current stage — needed to compute automatic escalation timing |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; unique `school_id`; FK → `ServicePlans.id`.

**Trial snapshotting.** `trial_terms_total` is copied from the plan's configured `trial_terms` value at the moment a school's subscription is created, and is never revised afterward even if the platform later changes the plan's `trial_terms` default. This follows the same principle already established for fee obligations (source-of-truth §6.6: "fee structure changes must not silently rewrite previously generated student obligations") and for population snapshots (§6 below): a school's entitlement is fixed at the point it takes effect, not left to drift with later platform-wide configuration changes. This is a design choice applying an established precedent, not a new product decision requiring separate sign-off.

**Restriction-stage transition history.** Rather than a separate append-only table duplicating what the shared audit infrastructure already does (identity-tenancy doc §15), every stage transition is written as a `PlatformAuditLogs` row (`action = subscription.restriction_stage_changed`, `affected_school_id` set) and a corresponding `SchoolAuditLogs` row in the same school, giving stage-entry/stage-exit visibility without a dedicated history table. `restriction_stage` and `restriction_stage_entered_at` on this table give fast current-state reads; the audit logs are the system of record for history.

RLS: school-owned; standard tenant policy. Writes (plan assignment, stage transitions) are performed only by the subscription/billing service, never direct row updates from ordinary application code.

---

## 5. `SubscriptionPlanChangeRequests`

Upgrade and downgrade requests. Both require platform approval, confirmed in §16.11.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `requested_service_plan_id` | uuid (FK → `ServicePlans.id`) | yes | Target plan |
| `change_type` | enum `plan_change_type` | yes | `UPGRADE` or `DOWNGRADE` |
| `status` | enum `plan_change_status` | yes | `PENDING_APPROVAL`, `APPROVED_AWAITING_PAYMENT` (upgrade only), `ACTIVE`, `EXPIRED`, `REJECTED` |
| `requested_by_user_id` | uuid (FK → `Users.id`, composite with `school_id`) | yes | School administrator who requested it |
| `requested_at` | timestamptz | yes | |
| `reviewed_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | no | |
| `reviewed_at` | timestamptz | no | |
| `prorated_amount` | numeric(12,2) | no | Upgrade only — computed per §6 below once approved |
| `payment_deadline` | timestamptz | no | Upgrade only — `reviewed_at` + 14 calendar days, confirmed |
| `effective_at` | timestamptz | no | When the new plan actually takes effect: immediately after payment for an upgrade (prorated remainder of current cycle, full price from next cycle); at the start of the next billing cycle for a downgrade, with no proration |

Keys/indexes: PK `id`; FK → `Schools.id`; FK → `ServicePlans.id`; index `(school_id, status)`.

**Upgrade flow (confirmed):** request → platform approval → `APPROVED_AWAITING_PAYMENT` with a 14-calendar-day payment deadline → prorated payment verified → `ACTIVE`, plan changes immediately; full upgraded price applies from the next billing cycle. If payment is not verified within the window, the request auto-transitions to `EXPIRED` and the school remains on its original plan — this expiration is audited (`PlatformAuditLogs` + `SchoolAuditLogs`).

**Downgrade flow (confirmed):** request → platform approval → takes effect at the start of the next billing cycle. The school keeps its current plan and feature access until then; no `prorated_amount` or `payment_deadline` applies.

**Proration formula (confirmed):**

```
prorated_amount = (new_plan_price − old_plan_price) × ceil(days_remaining_in_term) / total_days_in_term
```

using calendar days, rounded up in the platform's favor. `new_plan_price`/`old_plan_price` are each plan's computed charge for the school's current population (tiered or per-unit, per `ServicePlans`/`PricingTierDefinitions`), evaluated against the most recent locked `PopulationSnapshots` row for the school's current term.

RLS: school-owned; standard tenant policy.

---

## School-academic-term billing cycle

## 6. `TermOperationConfirmations`

Bridges to the `AcademicTerms` entity (academic domain, [`academic-management-domain-model.md`](./academic-management-domain-model.md) §2). One row per academic term per school, tracking whether that term actually ran for billing purposes. Confirmed hybrid design: automatic flagging, then school confirmation required before the term counts toward billing/trial.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `academic_term_id` | uuid (composite FK → `AcademicTerms(school_id, id)`) | yes | |
| `status` | enum `term_operation_status` | yes | `PENDING_CONFIRMATION`, `CONFIRMED_OPERATED`, `CONFIRMED_NOT_OPERATED`, `ASSUMED_OPERATED_TIMEOUT` |
| `auto_flagged_at` | timestamptz | yes | When the term's configured end date passed and this row was created |
| `confirmed_by_user_id` | uuid (FK → `Users.id`, composite with `school_id`) | no | Null if confirmation never happened (timeout case) |
| `confirmed_at` | timestamptz | no | |
| `flagged_for_platform_review` | boolean | yes | Set `true` when `status` becomes `ASSUMED_OPERATED_TIMEOUT`, confirmed |
| `platform_reviewed_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | no | |
| `platform_reviewed_at` | timestamptz | no | |

Keys/indexes: PK `id`; unique `(school_id, academic_term_id)`.

**Lifecycle (confirmed):**

1. The term's configured end date passes → row auto-created with `status = PENDING_CONFIRMATION`.
2. School admin confirms the term was operated (→ `CONFIRMED_OPERATED`) or not (→ `CONFIRMED_NOT_OPERATED`, excluded from billing and trial-term consumption).
3. If the school never responds within 14 calendar days of `auto_flagged_at` (confirmed — matches the plan-upgrade payment window, §16.2), the system defaults to `ASSUMED_OPERATED_TIMEOUT` (treated as operated for billing purposes) and sets `flagged_for_platform_review = true` so a platform admin can catch a wrong auto-assumption after the fact.

Only a term in `CONFIRMED_OPERATED` or `ASSUMED_OPERATED_TIMEOUT` status triggers a `PopulationSnapshots` row (§7) and consumes a trial term where applicable (§16.1's "no automatic holiday billing" requirement).

RLS: school-owned; standard tenant policy for reads and the confirmation write; the auto-flagging and timeout transitions are performed by a background job in its own tenant context (per identity-tenancy doc's background-worker access context), not by ordinary application traffic.

---

## 7. `PopulationSnapshots`

Captures the billable student/staff population for one school's operated term. Confirmed: review/dispute window before the snapshot locks and an invoice is generated.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `term_operation_confirmation_id` | uuid (FK → `TermOperationConfirmations.id`, composite with `school_id`) | yes | The confirmed-operated term this snapshot is for |
| `status` | enum `snapshot_status` | yes | `CAPTURED`, `UNDER_REVIEW`, `DISPUTED`, `LOCKED` |
| `student_count` | integer | yes | Currently enrolled students + students on approved leave of absence, excluding withdrawn/graduated/formally-ended enrollments, per §16.5 |
| `staff_count` | integer | yes | Currently employed staff + staff on approved leave of absence, excluding suspended/terminated staff, per §16.5 |
| `captured_at` | timestamptz | yes | |
| `review_deadline` | timestamptz | no | `captured_at` + 7 calendar days (confirmed, §16.4) — when the review/dispute window closes |
| `locked_at` | timestamptz | no | Null until `status = LOCKED`; immutable once set |
| `flagged_for_platform_review` | boolean | yes | Set `true` when the snapshot locks while a dispute is still `OPEN` (the window closed before resolution) — confirmed: lock and flag rather than stall, mirroring `TermOperationConfirmations.flagged_for_platform_review` (§6) |

Keys/indexes: PK `id`; unique `(school_id, term_operation_confirmation_id)`; FK composite as above.

**Immutability — with one confirmed exception.** Once `status = LOCKED`, `student_count`, `staff_count`, `locked_at` and every other field on this row are frozen — subsequent corrections go through `InvoiceAdjustments` (§10, once the invoice already generated from this snapshot). Before locking, however, `student_count`/`staff_count` *can* be updated in place as the result of a dispute recount (see §8) — this is not a violation of the immutability principle, because the row isn't yet the authoritative billed figure until it locks; it's still being established. This mirrors source-of-truth §7.3's "changing a fee structure later must not silently modify existing obligations" principle: the figure is only frozen once it is actually the figure being billed.

**Lifecycle (confirmed):** `CAPTURED` → `UNDER_REVIEW` (school can inspect) → optionally `DISPUTED` (school raises a dispute, see §8; `student_count`/`staff_count` may be updated by a recount while in this state) → `LOCKED` (snapshot frozen at whatever count it currently holds — either the original or a corrected-by-recount figure — and a `SubscriptionInvoices` row is generated from it). Locking happens either because the school/platform explicitly finished review, or because `review_deadline` passed; the latter case sets `flagged_for_platform_review = true` if a dispute was still open.

RLS: school-owned; standard tenant policy for reads; writes to `status`/`student_count`/`staff_count`/`locked_at`/`flagged_for_platform_review` restricted to the billing service.

---

## 8. `PopulationSnapshotDisputes`

Resolved by **recounting against the academic/people domain's current enrollment/staff records, not by a manual platform override** — confirmed. The count is derived data the school itself controls (via `Enrollments` and `Staff`, both now fully specified — [`academic-management-domain-model.md`](./academic-management-domain-model.md) §4, [`people-domain-model.md`](./people-domain-model.md) §4); a dispute means either the school's underlying record was wrong, or the recount simply confirms the original figure. Nobody — platform staff included — enters a corrected count independent of a recount against those records, so there is exactly one source of truth for the number.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `population_snapshot_id` | uuid (FK → `PopulationSnapshots.id`, composite with `school_id`) | yes | |
| `school_id` | uuid (FK → `Schools.id`) | yes | Denormalized for the composite FK |
| `raised_by_user_id` | uuid (FK → `Users.id`, composite with `school_id`) | yes | |
| `raised_at` | timestamptz | yes | |
| `reason` | text | yes | What the school believes is wrong, e.g. which students/staff and why |
| `status` | enum `dispute_status` | yes | `OPEN`, `RESOLVED_VIA_RECOUNT` (recount changed the figure), `RESOLVED_UPHELD_ORIGINAL` (recount confirmed the original figure — dispute was unfounded), `UNRESOLVED_AT_LOCK` (review window closed before resolution, confirmed — see below) |
| `verified_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | no | Platform staff member who reviewed the dispute's legitimacy and, if applicable, directed the school to the specific record needing correction. Platform staff verify and direct; they do not themselves set the count |
| `verified_at` | timestamptz | no | |
| `recounted_student_count` | integer | no | Result of re-running the same counting rule (§16.5) against current records, if a recount was triggered; copied onto `PopulationSnapshots.student_count` when it differs and the dispute resolves via recount |
| `recounted_staff_count` | integer | no | Same, for staff |
| `resolved_at` | timestamptz | no | Null while `status = OPEN` |

Keys/indexes: PK `id`; composite FK to `PopulationSnapshots`.

**Timeout, confirmed: lock and flag, don't stall.** If `PopulationSnapshots.review_deadline` passes while a dispute's `status` is still `OPEN`, the dispute transitions to `UNRESOLVED_AT_LOCK`, the snapshot locks at whatever count it currently holds, and `PopulationSnapshots.flagged_for_platform_review` is set `true`. The invoice generates on schedule from that locked snapshot — billing is never held open by one slow dispute. If the dispute is later found to have been legitimate, the fix goes through `InvoiceAdjustments` (§10) against the invoice already generated, exactly like any other post-finalization correction.

The review window's duration (7 calendar days) and both the resolution mechanism and timeout behavior above are all confirmed (§16.4) — nothing in this entity's dispute handling remains open.

RLS: school-owned; standard tenant policy for the school's own read/create; `verified_by_platform_user_id`/`verified_at`/`recounted_*`/`status` writes restricted to the billing service acting on behalf of the verifying platform user.

---

## 9. `SubscriptionInvoices`

Generated once a `PopulationSnapshots` row locks. Confirmed: immutable once finalized; corrections via `InvoiceAdjustments`, not editing or void-and-reissue.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `population_snapshot_id` | uuid (FK → `PopulationSnapshots.id`, composite with `school_id`) | yes | The locked snapshot this invoice was computed from |
| `service_plan_id` | uuid (FK → `ServicePlans.id`) | yes | Plan in effect when the invoice was generated |
| `student_charge` | numeric(12,2) | yes | Computed from `student_count` against the plan's student pricing model/config at generation time |
| `staff_charge` | numeric(12,2) | yes | Computed from `staff_count` against the plan's staff pricing model/config at generation time |
| `total_amount` | numeric(12,2) | yes | `student_charge + staff_charge` (additional-programme charges, e.g. vacation classes, are explicitly out of v1 scope — confirmed, §16.1 — not modeled anywhere in this domain) |
| `status` | enum `invoice_status` | yes | `FINALIZED`, `PAID`, `OVERDUE`, `VOIDED`, `CORRECTED` |
| `finalized_at` | timestamptz | yes | Set at creation — an invoice row only exists once its snapshot has locked, so there is no separate "draft" state at the invoice level; the draft/review period happens upstream, on the snapshot |
| `payment_deadline` | timestamptz | yes | `finalized_at` + the plan's configured payment-window days, confirmed to count from finalization, not from term end |
| `paid_at` | timestamptz | no | |

Keys/indexes: PK `id`; composite FK to `PopulationSnapshots`; index `(school_id, status)`; index `(payment_deadline)` for the overdue sweep job.

**Immutability and correction (confirmed — option B).** Once `FINALIZED`, an invoice's charge fields are never edited and the row is never deleted. A later-discovered error is corrected by inserting a separate `InvoiceAdjustments` row (§10) referencing this invoice; `status` may move to `CORRECTED` to flag that an adjustment exists, but the original values remain exactly as finalized. This matches the fee-adjustment pattern in source-of-truth §6.6 and the audit-correction pattern (`corrects_audit_log_id`) in the identity-tenancy doc §13 — corrections are additive, not retroactive edits.

RLS: school-owned; standard tenant policy for reads; all writes restricted to the billing service.

---

## 10. `InvoiceAdjustments`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `subscription_invoice_id` | uuid (FK → `SubscriptionInvoices.id`, composite with `school_id`) | yes | |
| `school_id` | uuid (FK → `Schools.id`) | yes | Denormalized for the composite FK |
| `adjustment_amount` | numeric(12,2) | yes | Signed — positive adds to what's owed, negative credits |
| `reason` | text | yes | |
| `created_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | yes | Corrections originate from the platform side, since the invoice itself is platform-generated |
| `created_at` | timestamptz | yes | |

Keys/indexes: PK `id`; composite FK to `SubscriptionInvoices`.

RLS: school-owned, read-only to the school; writes restricted to platform roles with the relevant permission.

---

## 11. `SubscriptionPayments`

Manual recording for v1, confirmed — no payment-gateway integration yet (§16.9).

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `subscription_invoice_id` | uuid (FK → `SubscriptionInvoices.id`, composite with `school_id`) | no | Null for a payment against an upgrade's prorated charge rather than a term invoice; exactly one of this and `subscription_plan_change_request_id` should be set |
| `subscription_plan_change_request_id` | uuid (FK → `SubscriptionPlanChangeRequests.id`) | no | Set for an upgrade's prorated payment instead |
| `amount` | numeric(12,2) | yes | |
| `method` | enum `subscription_payment_method` | yes | `BANK_TRANSFER`, `MOBILE_MONEY`, `CASH`, `CHEQUE`, `OTHER` — confirmed, fixed category for reliable reporting; specific provider/transaction detail goes in `reference`, not here (§16.9) |
| `reference` | text | no | Specific detail for the chosen method, e.g. which mobile money network, a bank transfer reference number, a cheque number |
| `recorded_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | yes | Platform staff member who recorded receipt of payment, confirmed |
| `recorded_at` | timestamptz | yes | |
| `status` | enum `subscription_payment_status` | yes | `RECORDED`, `VOIDED` — mirrors the school-fee `Payments` pattern ([`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §20.3, confirmed after this citation was first written); never deleted |

Keys/indexes: PK `id`; composite FK to `SubscriptionInvoices`; FK to `SubscriptionPlanChangeRequests`; a `CHECK` constraint enforcing exactly one of the two target references is set.

**Verification and reactivation (confirmed).** Recording a `SubscriptionPayments` row with `status = RECORDED` against an invoice is what "payment verified" means for v1 — there is no separate gateway-driven verification step. Once recorded, the billing service checks whether the invoice is now fully paid and, if so, automatically moves `SchoolSubscriptions.restriction_stage` back to `NORMAL` — no separate "exceptional case" manual-review category, confirmed. The one exception: an active, separately-tracked `ManualPlatformRestrictions` row (§12) is never lifted by a subscription payment; administrative and subscription-driven restrictions remain fully independent, per §16.9–§16.10.

RLS: school-owned; standard tenant policy for reads; writes restricted to the billing service acting on behalf of the recording platform user (this is the one school-owned table where the acting user is always a `PlatformUsers` row, not a `Users` row — analogous to the platform-support dual-actor pattern in the identity-tenancy doc).

---

## 12. `ManualPlatformRestrictions`

Platform-imposed feature restrictions, independent of subscription status, confirmed in source-of-truth §4.4 and §16.10.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | |
| `restricted_feature_keys` | text[] or jsonb | yes | |
| `reason` | text | yes | |
| `imposed_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | yes | |
| `imposed_at` | timestamptz | yes | |
| `lifted_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | no | Null while active |
| `lifted_at` | timestamptz | no | Null while active |

Keys/indexes: PK `id`; partial index `(school_id) WHERE lifted_at IS NULL` for fast "active restrictions" lookups.

**Independence (confirmed).** A school's *effective* feature access is the intersection of (1) its `ServicePlans` entitlements, (2) subscription-driven restrictions from its current `SchoolSubscriptions.restriction_stage`, and (3) any active row here. Lifting restriction (2) by paying an overdue invoice must never clear an active row here, and lifting a row here must never restore a feature still blocked by (1) or (2). Every impose/lift action produces a `PlatformAuditLogs` row (`affected_school_id` set) and a corresponding `SchoolAuditLogs` row.

RLS: school-owned, read-only to the school (so school admins can see what's restricted and why); writes restricted to platform roles with the relevant permission.

---

## Security considerations

### Tenant isolation

School-owned tables in this domain (`SchoolSubscriptions`, `SubscriptionPlanChangeRequests`, `TermOperationConfirmations`, `PopulationSnapshots`, `PopulationSnapshotDisputes`, `SubscriptionInvoices`, `InvoiceAdjustments`, `SubscriptionPayments`, `ManualPlatformRestrictions`) follow the same three-layer isolation model as the identity-tenancy domain: trusted server-side `school_id` scoping, composite foreign keys wherever one school-owned row references another, and RLS as a database-level backstop. `ServicePlans`, `PricingTierDefinitions` and `RestrictionStageDefinitions` are global platform configuration, not school-owned, the same way `Roles` and `Permissions` are in the identity-tenancy domain.

### Platform-as-actor on school-owned tables

Two tables in this domain are unusual in that the *expected* actor is routinely a platform user, not a school user: `SubscriptionPayments` (platform staff recording receipt of payment) and `InvoiceAdjustments`/`ManualPlatformRestrictions` (platform-initiated corrections and restrictions). This is not the same threat model as the identity-tenancy doc's "platform support access" (an *exceptional*, time-limited, narrowly-scoped investigation into a school's other records) — it is routine, expected platform-side billing operation. It still must go through the billing service's own authorization checks (does this platform user hold the relevant permission) and must still be audited on both sides (`PlatformAuditLogs` and `SchoolAuditLogs`), but it does not need the same "scoped, time-limited, expiring access grant" mechanism built for investigative support access, since the operation itself (recording a payment, imposing a restriction) is the authorized action, not a general browse of the school's data.

### Full-suspension baseline access cannot be configured away

Unlike every other piece of restriction-stage behavior, the full-suspension baseline (view-only student/financial records, settling the subscription, contacting support, requesting reactivation) is not expressed through `RestrictionStageDefinitions.disabled_feature_keys` at all — it is a fixed set of feature keys the authorization layer always permits, regardless of stage configuration. A platform admin cannot misconfigure a plan into locking a school out of the actions it needs to pay its way out of suspension; this guarantee lives in application code, not in a row a platform admin can edit.

### Financial integrity

All money fields use `numeric(12,2)`; no floating-point arithmetic anywhere in proration, tier pricing or totals. `SubscriptionInvoices` and `SubscriptionPayments` are never edited or deleted after creation — `VOIDED`/`CORRECTED` status plus additive `InvoiceAdjustments` rows are the only correction path, consistent with source-of-truth §7.4 and §6.7 for school-side payments and receipts.

### Audit integrity

This domain does not introduce new audit tables. It reuses `PlatformAuditLogs` and `SchoolAuditLogs` (identity-tenancy doc §13–§14) via the shared audit service, for: plan assignment, plan-change request approval/rejection/expiration, restriction-stage transitions, manual-restriction impose/lift, invoice finalization, payment recording and voiding, and snapshot-dispute resolution. No new audit-correction mechanism is needed since `corrects_audit_log_id` already covers it.

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| Population snapshot review | Review/dispute window before the snapshot locks and an invoice generates (option A over automatic invoicing) | **Confirmed** | Drives `PopulationSnapshots`/`PopulationSnapshotDisputes` lifecycle (§7–8) |
| Trial arrangement | First N operated terms billed at zero, N platform-configurable | **Confirmed** | `ServicePlans.trial_terms`, snapshotted onto `SchoolSubscriptions.trial_terms_total` |
| Operated-term definition | Hybrid: automatic date-driven flagging, then school confirmation required | **Confirmed** | `TermOperationConfirmations` (§6) |
| Operated-term confirmation timeout default | Assume operated, then flag for platform review | **Confirmed** | `TermOperationConfirmations.status = ASSUMED_OPERATED_TIMEOUT`, `flagged_for_platform_review` |
| Invoice correction mechanism | Immutable finalized invoices + separate `InvoiceAdjustments` records (option B over void-and-reissue) | **Confirmed** | `SubscriptionInvoices` (§9), `InvoiceAdjustments` (§10) |
| Payment deadline reference point | Counts from invoice finalization, not term end | **Confirmed** | `SubscriptionInvoices.payment_deadline = finalized_at + plan window` |
| Grace period scope and trigger | Per-plan duration; starts automatically when the payment deadline passes | **Confirmed** | `ServicePlans.grace_period_days`; automatic transition in the billing service |
| Restriction stage scope and progression | Per-plan stage configuration; fully automatic time-based escalation | **Confirmed** | `RestrictionStageDefinitions` (§3) |
| Subscription payment verification (v1) | Manual — platform staff records receipt of payment | **Confirmed** | `SubscriptionPayments.recorded_by_platform_user_id` required |
| Reactivation trigger | Fully automatic on verified payment; no separate exceptional-case category | **Confirmed — supersedes an earlier framing** | Narrows the "subject to exceptional-case review" language from this project's prior planning history, now recorded (and corrected) at §16.9; administrative restrictions (`ManualPlatformRestrictions`) remain independent and never auto-lift |
| Proration formula | `(new price − old price) × days remaining ÷ total days`, calendar days, round up | **Confirmed** | §5, `SubscriptionPlanChangeRequests.prorated_amount` |
| Trial-terms snapshotting | Copy `ServicePlans.trial_terms` onto the school's subscription at creation; never redrifts with later plan config changes | **Design choice applying established precedent, not a new product decision** | `SchoolSubscriptions.trial_terms_total` |
| Restriction-stage history | Recorded via `PlatformAuditLogs`/`SchoolAuditLogs`, not a dedicated history table | **Design choice applying established precedent** | No new append-only table needed |
| Student/staff population counting rules | Enrolled + approved leave, excluding withdrawn/graduated/ended (students); employed + approved leave, excluding suspended/terminated (staff) | **Confirmed** (§16.5) | `PopulationSnapshots.student_count`/`staff_count` |
| Pricing tier boundary inclusivity | Both `min_count` and `max_count` inclusive; adjacent tiers run back-to-back with no gap | **Confirmed** (§16.7) | `PricingTierDefinitions` `CHECK`/application rule (§2) |
| Minimum charge floor | No separate minimum-charge concept — the lowest tier's configured price is the de facto floor | **Confirmed** (§16.7) | `PricingTierDefinitions` (§2) |
| Overflow above the highest tier | Top tier open-ended by default (`max_count = null`); same price regardless of how large the school grows | **Confirmed** (§16.7) | `PricingTierDefinitions` (§2) |
| Service plan catalogue | No fixed catalogue by design — `ServicePlans`/`PricingTierDefinitions`/`RestrictionStageDefinitions` are ordinary rows platform management creates, edits and retires at runtime; no plan names or prices need to be decided before the schema can be built | **Confirmed** (§16.7) | No seed data required for these tables; at least one plan row must exist before any school can be assigned a plan (operational rollout step, not a schema gap) |
| Restriction stage catalogue | No fixed catalogue, same pattern as the plan catalogue — platform management defines stage names, order and disabled features per plan at runtime | **Confirmed** (§16.8) | `RestrictionStageDefinitions` (§3) |
| Full-suspension baseline access | Hardcoded system guarantee (view-only records, settle subscription, contact support, request reactivation), independent of any stage's `disabled_feature_keys` — deliberate exception to "stages are configurable data" | **Confirmed** (§16.8) | Enforced in application code, not a database row; `disabled_feature_keys` may never include a reserved baseline key (§3) |
| Snapshot dispute resolution mechanism | Recount against current academic/people records, not a manual platform override — one source of truth for the count | **Confirmed** (§16.4) | `PopulationSnapshotDisputes.recounted_student_count`/`recounted_staff_count` (§8); no free-text "corrected count" field |
| Unresolved dispute at review-window close | Lock the snapshot and flag for platform review rather than auto-extending the window indefinitely | **Confirmed** (§16.4) | `PopulationSnapshots.flagged_for_platform_review` (§7), `PopulationSnapshotDisputes.status = UNRESOLVED_AT_LOCK` (§8); corrected afterward via `InvoiceAdjustments` if needed |
| Subscription payment method field | Fixed enum (`BANK_TRANSFER`, `MOBILE_MONEY`, `CASH`, `CHEQUE`, `OTHER`), not free text — provider/transaction detail goes in `reference` instead | **Confirmed** (§16.9) | `SubscriptionPayments.method` (§11) |
| Default trial term count (N) | 1 operated term free, as a default — remains ordinary per-plan configurable data | **Confirmed** (§16.3) | `ServicePlans.trial_terms` (§1) |
| Notification trigger events | Confirmed list of 8 subscription-lifecycle events that warrant a notification; the delivery mechanism/entity is deliberately out of scope for this domain | **Confirmed scope, mechanism deferred** (§16.12) | No entity added to this domain's scope (§12 item 2) |
| Operated-term confirmation timeout duration | 14 calendar days from `auto_flagged_at`, matching the plan-upgrade payment window for consistency | **Confirmed** (§16.2) | `TermOperationConfirmations` (§6) |
| Population snapshot review window duration | 7 calendar days from `captured_at` — shorter than the 14-day term-confirmation window since it stacks after it and reviewing a count is a narrower task | **Confirmed** (§16.4) | `PopulationSnapshots.review_deadline` (§7) |
| Additional-programme pricing | Explicitly out of v1 scope — no concrete programme type exists yet; deferred to a future, separately-scoped feature when one is actually proposed | **Confirmed scope (out)** (§16.1) | Nothing modeled in this domain; `SubscriptionInvoices.total_amount` (§9) stays `student_charge + staff_charge` only |

---

## Decisions that remain unresolved — requires product-owner approval

None remaining. Every business-rule question raised in this document's earlier revisions has been resolved — either with a concrete decision (see the decision register above) or by explicitly scoping the item out of this domain (below).

## Explicitly out of scope (not open decisions)

These are not pending approvals — each has been deliberately deferred, with a clear reason and a clear trigger for when it would next come up:

1. **Additional-programme pricing arrangements**: vacation classes and similar programmes are confirmed **out of v1 scope** (§16.1). No concrete programme type exists anywhere in the project yet, and core subscription billing does not depend on it. Revisit when an actual programme is proposed — it will come with its own shape (pricing, enrollment, lifecycle) that shouldn't be guessed at now. The one constraint that does carry forward: such a programme must never be automatically treated as a full academic term for billing purposes.
2. **Notification delivery mechanism**: confirmed out of scope for this domain by design (§16.12) — the trigger-event list is confirmed, but the actual notification entity, delivery channel and exact lead times belong to a future, dedicated notification domain shared across the whole system (used for more than just subscriptions), not something invented here.

Recommendations stated elsewhere in this document (trial snapshotting, restriction-stage history via existing audit infrastructure, invoice lifecycle without a separate draft state) remain design choices made within this document's own modeling scope, not product-owner decisions, since each applies a principle already confirmed elsewhere rather than introducing a new business rule.

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o| SCHOOL_SUBSCRIPTIONS : has
    SERVICE_PLANS ||--o{ SCHOOL_SUBSCRIPTIONS : "assigned as current plan of"
    SERVICE_PLANS ||--o{ PRICING_TIER_DEFINITIONS : defines
    SERVICE_PLANS ||--o{ RESTRICTION_STAGE_DEFINITIONS : defines

    SCHOOLS ||--o{ SUBSCRIPTION_PLAN_CHANGE_REQUESTS : requests
    SERVICE_PLANS ||--o{ SUBSCRIPTION_PLAN_CHANGE_REQUESTS : "targets"

    SCHOOLS ||--o{ TERM_OPERATION_CONFIRMATIONS : confirms
    TERM_OPERATION_CONFIRMATIONS ||--o| POPULATION_SNAPSHOTS : "triggers"
    POPULATION_SNAPSHOTS ||--o{ POPULATION_SNAPSHOT_DISPUTES : "may receive"
    POPULATION_SNAPSHOTS ||--o| SUBSCRIPTION_INVOICES : "generates (once locked)"

    SUBSCRIPTION_INVOICES ||--o{ INVOICE_ADJUSTMENTS : "corrected by"
    SUBSCRIPTION_INVOICES ||--o{ SUBSCRIPTION_PAYMENTS : "paid via"
    SUBSCRIPTION_PLAN_CHANGE_REQUESTS ||--o{ SUBSCRIPTION_PAYMENTS : "prorated payment via"

    SCHOOLS ||--o{ MANUAL_PLATFORM_RESTRICTIONS : "may have"

    SERVICE_PLANS {
        uuid id PK
        text name UK
        enum student_pricing_model
        enum staff_pricing_model
        smallint trial_terms
        smallint grace_period_days
    }
    PRICING_TIER_DEFINITIONS {
        uuid id PK
        uuid service_plan_id FK
        enum population_type
        integer min_count
        integer max_count "nullable - open-ended top tier"
        numeric price
    }
    RESTRICTION_STAGE_DEFINITIONS {
        uuid id PK
        uuid service_plan_id FK
        smallint stage_order
        text name
        smallint duration_days "nullable on final stage"
    }
    SCHOOL_SUBSCRIPTIONS {
        uuid id PK
        uuid school_id FK "unique"
        uuid service_plan_id FK
        smallint trial_terms_total "snapshotted at creation"
        smallint trial_terms_consumed
        enum restriction_stage
        timestamptz restriction_stage_entered_at
    }
    SUBSCRIPTION_PLAN_CHANGE_REQUESTS {
        uuid id PK
        uuid school_id FK
        uuid requested_service_plan_id FK
        enum change_type
        enum status
        numeric prorated_amount "nullable - upgrade only"
        timestamptz payment_deadline "nullable - upgrade only, 14 days from approval"
    }
    TERM_OPERATION_CONFIRMATIONS {
        uuid id PK
        uuid school_id FK
        uuid academic_term_id FK "composite with school_id - academic management domain"
        enum status
        boolean flagged_for_platform_review
    }
    POPULATION_SNAPSHOTS {
        uuid id PK
        uuid school_id FK
        uuid term_operation_confirmation_id FK "composite with school_id"
        enum status
        integer student_count "mutable pre-LOCKED via dispute recount, then frozen"
        integer staff_count "mutable pre-LOCKED via dispute recount, then frozen"
        timestamptz locked_at "nullable until LOCKED, then immutable"
        boolean flagged_for_platform_review "set true if locked with dispute still OPEN"
    }
    POPULATION_SNAPSHOT_DISPUTES {
        uuid id PK
        uuid population_snapshot_id FK "composite with school_id"
        uuid school_id FK
        enum status "OPEN, RESOLVED_VIA_RECOUNT, RESOLVED_UPHELD_ORIGINAL, UNRESOLVED_AT_LOCK"
        integer recounted_student_count "nullable - set if a recount was triggered"
        integer recounted_staff_count "nullable - set if a recount was triggered"
    }
    SUBSCRIPTION_INVOICES {
        uuid id PK
        uuid school_id FK
        uuid population_snapshot_id FK "composite with school_id"
        numeric total_amount
        enum status
        timestamptz finalized_at
        timestamptz payment_deadline "finalized_at + plan window"
    }
    INVOICE_ADJUSTMENTS {
        uuid id PK
        uuid subscription_invoice_id FK "composite with school_id"
        uuid school_id FK
        numeric adjustment_amount "signed"
    }
    SUBSCRIPTION_PAYMENTS {
        uuid id PK
        uuid school_id FK
        uuid subscription_invoice_id FK "nullable - composite with school_id"
        uuid subscription_plan_change_request_id FK "nullable"
        numeric amount
        enum method "BANK_TRANSFER, MOBILE_MONEY, CASH, CHEQUE, OTHER"
        uuid recorded_by_platform_user_id FK "always a platform actor"
        enum status
    }
    MANUAL_PLATFORM_RESTRICTIONS {
        uuid id PK
        uuid school_id FK
        uuid imposed_by_platform_user_id FK
        uuid lifted_by_platform_user_id FK "nullable - null means active"
        timestamptz lifted_at "nullable - null means active"
    }
```

Diagram notes:

- `SCHOOL_SUBSCRIPTIONS.restriction_stage` is the fast-read current state; stage-transition history lives in `PlatformAuditLogs`/`SchoolAuditLogs` (identity-tenancy doc), not a dedicated table here, so no self-referencing "history" edge is drawn.
- `MANUAL_PLATFORM_RESTRICTIONS` has no relationship to `SCHOOL_SUBSCRIPTIONS` or the restriction-stage ladder — that independence is the point (§16.10).
- `AcademicTerms` (academic management domain, [`academic-management-domain-model.md`](./academic-management-domain-model.md) §2) is not drawn as a box here, even though `TERM_OPERATION_CONFIRMATIONS.academic_term_id` is now a real composite FK to it — that domain's own diagram is the place to see its full shape. `PopulationSnapshots.student_count`/`staff_count` are computed figures (derived from `Enrollments`/`Staff`, [`academic-management-domain-model.md`](./academic-management-domain-model.md) §4 and [`people-domain-model.md`](./people-domain-model.md) §4) rather than stored foreign keys, so there is no edge to draw for them regardless.
