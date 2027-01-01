# Carry-forward domain model

Status: **Proposed, pending review.** This is the business-rule narrative for carry-forward ([`SOURCE_OF_TRUTH.md` §6.8](./SOURCE_OF_TRUTH.md#68-carry-forward-domain) originally proposed this as a `BalanceCarryForwards` entity — §21.1 below resolves that there is no such table), following the same pattern as [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) and [`fees-domain-model.md`](./fees-domain-model.md): resolve the business rules here first, write the field-level entity specification once they're settled.

This domain depends on `Installments`/`StudentFees` (fees domain, [`fees-domain-model.md`](./fees-domain-model.md)) and `PaymentAllocations` (payments-receipts domain, [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md)), both specified.

---

### 21.1 No dedicated entity — carry-forward is a query over unpaid Installments

Status: **Confirmed**

There is no `BalanceCarryForwards` table. A student's outstanding balance from a prior academic year is simply whatever `Installments` rows (fees-domain-model.md §6) remain unpaid from that year's `StudentFees` — nothing is copied, summarized, or re-created into a new row when a new academic year starts. "Carry-forward" is a *query*, not a stored fact: a student's financial overview for the current year includes unpaid `Installments` from every prior year the student has a record for, grouped or labeled by which year (and `StudentFee`/`FeeStructureItem`) each one originated from.

This was chosen over a dedicated `BalanceCarryForwards` entity because the fees and payments domains already make the alternative redundant and risky: an `Installments` row already carries its own amount, due date, and payment-allocation history (via `PaymentAllocations`, payments-receipts-domain-model.md §3) regardless of which academic year it belongs to, so a separate "carried balance" row would either duplicate that same information (risking the two disagreeing — exactly what source-of-truth §7.5 warns against: "must not duplicate debt or cause double-counting") or need to be kept in lockstep with the underlying `Installments` by some synchronization process that has no clear trigger (every payment? every year rollover?) and no clear correction story if it drifts.

This resolves source-of-truth §7.5's requirements directly, by construction rather than by added mechanism:

- **"Outstanding balances remain associated with the academic year in which the original obligation arose"** — trivially true, since the `Installments` row never moves; its academic year is always reachable through `StudentFees` → `FeeStructureItem` → `FeeStructure.academic_year_id` (or, for `PER_TERM`/`CUSTOM` items, `StudentFees.academic_term_id` directly).
- **"New-year views should show carried-forward balances"** — the financial-overview query simply doesn't filter by current year only; it includes unpaid `Installments` from any year.
- **"Carry-forward must not duplicate debt or cause double-counting"** — structurally impossible, since there's only ever the one original `Installments` row.
- **"Payments against carried-forward debt must remain traceable to the original obligation"** — already true, since `PaymentAllocations` links directly to the specific `Installments` row (payments-receipts-domain-model.md §3), regardless of how old it is.

---

### 21.2 Transferring students do not inherit debt — unaffected by this decision, confirmed by structure

Status: **Confirmed**

Source-of-truth §7.5's "students transferring from another school do not inherit the previous school's debt" was already true by construction before this document existed, and remains so under §21.1: `Installments`/`StudentFees` are school-owned, tenant-isolated rows (fees-domain-model.md's RLS discipline) with no cross-school relationship of any kind. A student transferring into a school gets an `INITIAL`/`TRANSFER` `Enrollments` row (academic-management-domain-model.md §17.2) and, from that point on, obligations generated against *this* school's `FeeStructures` — there is no mechanism by which a debt row from another school's database could appear here even accidentally, let alone be "carried forward." This isn't a new design choice; it's a direct consequence of tenant isolation already confirmed throughout this project (source-of-truth §5), restated here only because §7.5 called it out explicitly for this domain.

---

## Unresolved decisions

(None — both business-rule questions raised in this domain are resolved: §21.1–§21.2.)

## Not yet started

- Nothing. There is no entity for this domain to specify (§21.1) — the "entity specification" step that exists for every other domain doesn't apply here. The one remaining piece of work is a query/service-level design (how the financial-overview query groups and labels multi-year `Installments` for display), which belongs to the fees or payments domain's own service layer, not a schema addition.
