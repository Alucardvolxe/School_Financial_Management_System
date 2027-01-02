# School Management Platform — Architecture & Requirements Source of Truth

Document status: Working baseline for architecture and implementation planning
Last updated: 30 December 2026
Primary purpose: Give human developers and coding agents a shared, authoritative account of the decisions made so far, why they were made, and what remains unresolved.

## 1. How to use this document

This document records confirmed requirements, architectural decisions, their rationale, and recommendations that have not yet been approved.

Agents and developers must:

1. Treat decisions marked **Confirmed** as requirements unless the project owner explicitly changes them.
2. Treat items marked **Proposed** or **Recommended** as design guidance, not approved facts.
3. Preserve the reasoning behind decisions when proposing alternatives. If a change is necessary, explain the trade-offs and update the relevant documentation.
4. Avoid silently inventing business rules. Identify unresolved questions and ask for clarification when the answer materially affects data integrity, security, or user workflows.
5. Avoid implementing the entire system in one enormous change. Work in small, reviewable, tested stages.
6. Read this document and the repository's `AGENTS.md` before making changes. `AGENTS.md` should contain concise, operational contributor instructions and link back to this source of truth.

This is a living document. Update it when a decision is confirmed or superseded. Record significant architectural changes as Architecture Decision Records (ADRs).

**Related domain documents.** This document stays lean by design: cross-cutting architecture, the domain inventory, and the unresolved-decisions register live here; each domain's full business-rule narrative and entity specification live in their own file, linked from the relevant numbered section below.

- [`identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md) — `Schools`, `Users`, roles/permissions, audit logs (§4–§5, §6.1–§6.2, §6.10)
- [`subscription-billing-domain-model.md`](./subscription-billing-domain-model.md) — subscription & platform billing (§16)
- [`academic-management-domain-model.md`](./academic-management-domain-model.md) — `Classes`, `AcademicYears`, `AcademicTerms`, `Enrollments` (§17)
- [`people-domain-model.md`](./people-domain-model.md) — `Students`, `Parents`/`Guardians`, `StudentParents`, `Staff` (§18)
- [`fees-domain-model.md`](./fees-domain-model.md) — `FeeCategories`, `FeeStructures`, `FeeStructureItems`, `FeePaymentSchedules`, `StudentFees`, `Installments`, `FeeAdjustments`, `StudentCredits` (§19)
- [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) — `Payments`, `PaymentAllocations`, `Receipts` (§20)
- [`carry-forward-domain-model.md`](./carry-forward-domain-model.md) — no dedicated entity; carry-forward is a query over `Installments` (§21)
- [`import-domain-model.md`](./import-domain-model.md) — `ImportBatches`, `ImportRowResults` (§22)
- [`export-domain-model.md`](./export-domain-model.md) — `SchoolExportJobs`, `PlatformExportJobs` (§23)

## 2. Product overview

The product is a multi-school school-management and fee-recording platform. Its initial core includes school administration, student records, academic structure, fee obligations, manual payment recording, receipts, financial reporting, imports, exports, and platform-level monitoring.

The system must support multiple independent schools while preventing one school from accessing another school's records.

The platform has two distinct user experiences:

- **School Management Platform**: used by each school's administrators, management, teachers, staff and, in later phases, students and parents.
- **Platform Administration Portal**: used by the platform owners and their designated platform administrators/support users to operate and monitor the overall service.

The two applications are separate Next.js applications in one monorepo. They share backend/domain packages and one PostgreSQL database. They are not separate microservices.

### 2.1 Initial product scope

The initial core should prioritize:

- School and platform identity domains.
- Authentication and authorization.
- Multi-tenant data isolation.
- School and user administration.
- Academic years, terms, classes and enrollments.
- Student registration and bulk imports.
- Fee structures and student fee obligations.
- Manual cash-payment recording, allocations and receipts.
- Financial history, outstanding balances and carry-forwards.
- Audit trails.
- Data exports.
- Platform monitoring and school administration.

Potential later capabilities include parent accounts/portals, mobile-money/payment-gateway integration, subscriptions, external integrations and richer school-management features. Do not treat these as required for the first release unless separately approved.

## 3. Confirmed architecture decisions

### 3.1 Monorepo and modular monolith

Status: **Confirmed**

The project will use a monorepo with a modular monolithic architecture.

This means:

- The system is organized as one product/repository with clearly bounded modules.
- Domain logic is separated into modules and shared packages.
- The school and platform applications are independently deployable Next.js applications.
- Both applications use shared server-side business logic and the same PostgreSQL database.
- A background worker may run as a separate process for long-running tasks, but it remains part of the same modular monolith and reuses the same domain code.
- We are not starting with microservices.

Why this was chosen: The system has interconnected workflows, especially around enrollments, fees, payments, receipts and carry-forwards. A modular monolith makes transactional consistency and development simpler while preserving clear module boundaries. It also reduces operational overhead for an early product. Individual modules can be extracted later if there is a demonstrated need.

### 3.2 Technology choices

Confirmed or selected direction:

| Concern | Technology |
|---|---|
| Monorepo | pnpm workspaces |
| Build/task orchestration | Turborepo |
| Applications | Next.js |
| Language | TypeScript |
| UI | React and Tailwind CSS |
| Database | PostgreSQL |
| ORM | Prisma |
| Migrations | Prisma Migrate |
| Validation | Zod |
| Testing | Vitest and Playwright |
| Background jobs | BullMQ + Redis when required |
| CSV processing | csv-parse or equivalent |
| Excel processing | SheetJS (xlsx) |
| File uploads | Multer or an appropriate Next.js-compatible upload approach |
| Password hashing | Argon2id recommended |
| Authentication | Separate school and platform identity domains; exact implementation still to be selected |

Do not introduce a separate Express server by default. Next.js is the selected full-stack framework. Use Next.js Route Handlers/server-side functionality for HTTP entry points and keep business logic in reusable server-only modules.

### 3.3 Two separate Next.js applications

Status: **Confirmed**

The monorepo will contain:

- `apps/school`: school-facing application.
- `apps/platform`: platform-owner/superadmin application.
- `apps/worker`: optional dedicated process for background jobs such as large imports and exports.

The school and platform applications must have separate user experiences, route spaces, authentication entry points and authorization policies.

They share domain logic and infrastructure packages. Do not duplicate fee calculations, payment logic, tenant checks or export logic between the applications.

### 3.4 Shared database and tables

Status: **Confirmed**

Use one PostgreSQL database with shared tables for all schools. School-owned records are associated with a `school_id` (or an equivalent tenant key).

Example:

```
id   student_number   school_id
1    ST001            SCHOOL_A
2    ST001            SCHOOL_B
3    ST002            SCHOOL_A
```

Student numbers are unique within a school, not globally. Enforce this with a composite unique constraint such as `UNIQUE (school_id, student_number)`.

Why this was chosen:

- Simpler deployment and database operations.
- Easier schema migrations.
- Straightforward platform-wide aggregate reporting.
- Lower infrastructure overhead than a database-per-school approach.

This decision makes strong tenant isolation essential. A `school_id` column alone is not sufficient security.

### 3.5 Migration management

Status: **Confirmed**

Use Prisma Migrate. All schema changes must be represented by version-controlled migration files. Production deployments apply reviewed migrations using `prisma migrate deploy`. Custom SQL migrations are permitted when needed for PostgreSQL capabilities such as Row-Level Security, triggers or constraints not fully represented by Prisma schema syntax.

Never modify the production schema manually as a normal development workflow.

### 3.6 Design and code quality principles

Status: **Confirmed**

The codebase must be readable, maintainable and approachable by both human developers and coding agents.

Principles:

- **Single Responsibility Principle (SRP), applied at every level, not just the module level.** A module, a service class/function, and an individual function should each have exactly one reason to change. This is not a restatement of "clear module boundaries" one level up — it applies *inside* a module too. Concretely for this codebase:
  - A module owns one domain (§6's inventory — identity, fees, payments, subscriptions, etc.) and does not reach into another module's tables or business rules directly; it calls that module's exposed interface.
  - Within a module, split by responsibility, not by convenience: e.g. in the fees/payments domain, fee-obligation generation, payment allocation, receipt issuance and carry-forward handling are each their own service, even though a single request (recording a payment) may call several of them in sequence. Do not grow one `PaymentsService` that also calculates allocations, issues receipts, and writes audit entries inline — compose single-purpose services instead.
  - A function that validates input, applies a business rule, and persists the result is three responsibilities wearing one name; split it along the existing layered flow (§8: Route Handler → Validation → Application Service → Domain Rules → Repository).
  - A changed business rule (e.g. the proration formula in §16.11) should require touching one place, not several copies of the same logic scattered by convenience.
  - SRP is a reason to split code, not a license to create a new class/file for every verb — weigh it against "avoid unnecessary abstractions" below. If two responsibilities never change for different reasons and splitting them buys no clarity, keep them together.
- Clear module boundaries and explicit ownership of domain logic.
- Presentation, HTTP handling, business rules and persistence kept separate.
- Small, focused functions and descriptive names.
- Explicit TypeScript types and validated inputs.
- Avoid duplicated business rules.
- Avoid unnecessary abstractions and speculative generality.
- Tests for important business rules and security boundaries.
- Centralized configuration and consistent error handling.
- Documentation of non-obvious decisions.
- No design pattern used merely for appearance.

The goal is not maximal abstraction. Use the simplest design that supports the actual complexity and expected extension points. SRP and "avoid unnecessary abstraction" work together, not against each other: split along genuine, independent reasons to change; don't split just to have more files.

## 4. Applications, identity and roles

### 4.1 Separate identity domains

Status: **Confirmed**

There are two identity domains:

1. School users.
2. Platform users.

Platform administrators do not need to belong to a school. Do not make platform identities dependent on a school record.

Keep school and platform authorization separate. A school administrator must never gain platform access because of a school role, and a platform role must not automatically grant unrestricted access to school financial records.

Separate authentication entry points are recommended, for example:

- `/api/auth/school/*`
- `/api/auth/platform/*`

The exact token/session implementation remains to be selected. Whatever mechanism is chosen must encode and validate the identity domain and enforce the correct authorization rules server-side.

### 4.2 School roles

Confirmed initial role concepts:

- `STUDENT`
- `TEACHER`
- `STAFF`
- `ADMINISTRATOR`
- `MANAGEMENT`

A user may need more than one role. Prefer normalized role assignments (`Roles`, `UserRoles`) rather than a collection of boolean flags such as `is_admin`, `is_staff` and `is_teacher`.

Role-specific data should live in appropriate profile entities where useful, rather than creating a large user table full of nullable fields.

A student record must be creatable without a student login account. Student registration must not require creating credentials.

Parents/guardians are planned for a later feature. The model should anticipate that one parent can be associated with multiple children and one student can have multiple guardians.

### 4.3 Platform roles

Confirmed initial role concepts:

- `PLATFORM_SUPERADMIN`
- `PLATFORM_ADMIN`
- `PLATFORM_SUPPORT`

Keep platform roles in a separate role system, for example `PlatformRoles` and `PlatformUserRoles`, rather than mixing them with school roles.

Intended distinction:

- `PLATFORM_SUPERADMIN`: full platform-level authority.
- `PLATFORM_ADMIN`: performs platform operations within assigned permissions.
- `PLATFORM_SUPPORT`: helps investigate and resolve school issues with limited permissions.

The exact permission catalogue and role-to-permission assignments must be designed explicitly. Roles are groupings of permissions, not a substitute for granular authorization.

### 4.4 Platform administration portal

The platform portal should support:

- Registering and managing schools.
- Approving, suspending, deactivating and reactivating schools.
- Monitoring school activity and usage.
- Viewing platform-wide aggregate statistics.
- Managing platform administrators and permissions.
- Monitoring failed imports, exports, background jobs and system errors.
- Reviewing platform audit logs.
- Investigating school-specific issues through authorized support access.
- Viewing platform financial records if subscriptions or platform charges are introduced.

The platform dashboard is distinct from the school dashboard.

**Sensitive school-record access**

Platform-wide monitoring should not require unrestricted access to individual student financial records.

Distinguish between:

- Viewing aggregate metrics.
- Viewing an individual school's sensitive records.
- Modifying an individual school's records.

Any support access to school-specific records must be permission-controlled and audited. If an impersonation/support-access feature is ever added, it must be explicit, time-limited and auditable. Do not implement silent impersonation.

School fee collections are not platform revenue. If platform subscriptions are introduced, keep platform billing in a separate financial domain.

## 5. Tenancy and security requirements

These are mandatory design constraints, not optional enhancements.

### 5.1 Application-level tenant scoping

Every school-scoped request must derive the active school from the authenticated user's trusted server-side identity/context. Do not trust a `school_id` supplied in a request body, query parameter or arbitrary client header to determine authorization.

Every school-owned read and write must be scoped to the authenticated user's school and checked against the relevant resource.

Do not rely only on frontend hiding or route middleware. Authorization must occur on the server and close to the data access/business operation.

### 5.2 PostgreSQL Row-Level Security

Required direction: implement RLS as an additional database safeguard.

Implementation must be designed carefully:

- Use a restricted application database role that does not own protected tables and cannot bypass RLS.
- Do not connect normal application traffic using a superuser or table-owner role that bypasses policies.
- Enable and force RLS on applicable school-owned tables.
- Define policies for both reads and writes.
- Set the active school context transaction-locally for each database transaction.
- Ensure the context cannot leak between pooled connections or concurrent requests.
- Use a carefully controlled mechanism for legitimate platform-wide operations.
- Test that a missing tenant context denies access rather than exposing all rows.
- Test attempts to read and write another school's records.
- Review background workers and scheduled jobs because they also need explicit tenant context or a narrowly scoped privileged workflow.

RLS context should be set and consumed within a transaction. Avoid session-level tenant settings that may persist on a pooled connection.

Prisma does not automatically guarantee correct RLS context propagation. The database access layer must centralize transaction/context setup so developers cannot casually bypass it.

### 5.3 Tenant-safe relationships

Where appropriate, use composite unique keys and composite foreign keys so related records cannot cross school boundaries.

Example concept:

- `Students` has a unique key `(school_id, id)`.
- `Classes` has a unique key `(school_id, id)`.
- An `Enrollment` references both the student's and class's school-scoped keys.

This protects against accidental cross-school links even if application code contains a bug.

Use database constraints in addition to application validation.

### 5.4 Other security requirements

- Passwords must be securely hashed; never store plaintext passwords.
- Validate all incoming data.
- Apply authorization to exports and downloads.
- Rate-limit authentication and other abuse-sensitive endpoints.
- Protect secrets and use environment-specific configuration.
- Avoid logging passwords, tokens or unnecessary personal/financial data.
- Audit sensitive administrative and financial actions.
- Use secure session/token storage and appropriate CSRF protections for the chosen authentication approach.
- Keep platform and school permissions distinct.

## 6. Domain model: current proposed entity inventory

This is the current inventory from requirements discussions. It is not yet the final Prisma schema. Names, attributes, optionality, cardinalities and constraints still need to be finalized.

### 6.1 Platform domain

- `PlatformUsers`
- `PlatformRoles`
- `PlatformPermissions`
- `PlatformUserRoles`
- `PlatformRolePermissions`
- `PlatformAuditLogs`

Purpose: platform identities, access control and platform-wide administrative audit.

### 6.2 School and school identity domain

- `Schools`
- `SchoolSettings`
- `Users`
- `Roles`
- `Permissions`
- `UserRoles`
- `RolePermissions`
- `SchoolAuditLogs`

A school should have a lifecycle/status that supports approval and suspension. Exact statuses and registration workflow remain to be specified.

### 6.3 Student and people domain

- `Students`
- `Parents`/`Guardians`
- `StudentParents` (many-to-many association)
- `Teachers` — not a separate entity; merged into `Staff`, confirmed in [`people-domain-model.md`](./people-domain-model.md) §18.1
- `Staff`

Students may exist without login accounts. A login identity should be linked only when needed. Avoid forcing every student to be a `User`.

A student can have multiple guardians, and a guardian can have multiple students.

### 6.4 Academic domain

- `Classes`
- `AcademicYears`
- `AcademicTerms`
- `Enrollments`

Classes are data records, not a hard-coded enum. Initial examples include Nursery One/Two, Kindergarten One/Two, Primary One–Six and JHS One–Three (see [`academic-management-domain-model.md`](./academic-management-domain-model.md) §17.4 for the confirmed onboarding default and naming convention). Schools may have their own class naming/configuration.

Schools usually have three terms per academic year, but the number of terms must be configurable. Do not hard-code exactly three terms.

Students' current class must be derived from their relevant enrollment, not stored as a permanent class field on the student. This preserves academic history.

An enrollment associates a student with a class and academic year. Consider an enrollment type such as `INITIAL`, `PROMOTION`, `TRANSFER` or `REPEAT`, plus a status and dates.

### 6.5 Import domain

- `ImportBatches`, `ImportRowResults` — `ImportErrors` is not a separate entity; folded into `ImportRowResults`, confirmed in [`import-domain-model.md`](./import-domain-model.md) §22.1.

Supported import formats: CSV, XLS and XLSX.

Initial import types: `STUDENT_ONBOARDING`, `ACADEMIC_PROMOTION`.

Future types may include staff, parent and fee imports.

Import workflow should support:

1. Upload.
2. File and column validation.
3. Preview.
4. Duplicate detection.
5. Row-level validation and error reporting.
6. User confirmation.
7. Controlled processing.
8. Results and audit history.

A single file may contain students from multiple classes.

Existing student numbers should be preserved. Student numbers are unique within a school, not globally. Do not use student names as unique identifiers.

Promotion imports occur at the beginning of an academic year and identify existing students using their student number. Promotion files create new enrollments; they must not create duplicate student records. The imported data determines promotion; do not automatically promote students based on assumptions.

Schools may add students after the semester starts through manual individual registration or bulk import. Both routes must call the same core registration/business logic.

### 6.6 Fees domain

- `FeeCategories`
- `FeeStructures`
- `FeeStructureItems`
- `StudentFees`
- `FeeAdjustments`
- `FeePaymentSchedules` — generates explicit `Installments` rows, confirmed in [`fees-domain-model.md`](./fees-domain-model.md) §19.2

A fee definition, a student's financial obligation and a payment are separate concepts.

Schools define fee structures for classes and academic periods. Creating a fee structure should generate obligations for currently enrolled students in the relevant class. A student enrolling later should receive the applicable obligations during registration/enrollment.

Fee frequency depends on the category and administrator's decision. Support at least: `ANNUAL`, `PER_TERM`, `ONE_TIME`, `CUSTOM`.

Billing frequency and payment installments are separate concepts. A termly tuition fee can be paid in installments. Some activities, excursions or examination fees may require part payments depending on school policy.

Administrators need control over due dates and installment schedules. Do not assume every fee uses the same schedule.

Fee structure changes must not silently rewrite previously generated student obligations. Historical obligations should preserve the amount that was assigned at the time. Corrections should use explicit adjustments or controlled correction workflows with an audit trail.

Scholarships and discounts should be represented as individual adjustments, not by changing the base fee structure. An adjustment should record type, amount or calculation basis, reason, approver and timestamp. The administrator should be able to select which fee categories an adjustment applies to. Adjustment types are now confirmed — `SCHOLARSHIP_DISCOUNT`/`WAIVER`/`CORRECTION`, administrator-approved, mandatory reason — [`fees-domain-model.md`](./fees-domain-model.md) §19.5.

For late admissions, administrators determine the applicable fees. Support individual overrides/adjustments with an audit trail rather than hard-coded proration.

Use PostgreSQL decimal/numeric values and Prisma `Decimal` (for example `Decimal(12,2)`) for money. Never use JavaScript floating-point arithmetic as the authoritative money calculation.

### 6.7 Payments and receipts domain

- `Payments`
- `PaymentAllocations`
- `Receipts`

Installment-level reconciliation is required and resolved: `Installments` is an explicit entity (fees domain, [`fees-domain-model.md`](./fees-domain-model.md) §19.2), and `PaymentAllocations` references `Installments` directly, confirmed in [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §3.

Teachers initially record cash payments manually.

A payment is a transaction; a fee is an obligation. One payment may cover multiple obligations, and one obligation may receive multiple payments. This many-to-many relationship is represented by `PaymentAllocations`.

Payment records should include at least: student, amount, payment date, recorded-by user, payment method, reference/notes where relevant, status. Full field list confirmed in [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §1.

Initial payment method is cash in practice, but the confirmed `method` enum also covers bank transfer, mobile money, cheque and other ([`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §20.2) — design for future methods without pretending online payments are part of the initial release.

Payment allocation is validated and performed transactionally. The sum of allocations must reconcile with the payment; over-allocation is rejected and an unallocated excess becomes student credit, not lost money — confirmed in [`fees-domain-model.md`](./fees-domain-model.md) §19.3–§19.4 and [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §3.

Payment allocation strategy, confirmed: manual allocation by the recording staff member, with an oldest-outstanding-first default suggestion — [`fees-domain-model.md`](./fees-domain-model.md) §19.3.

Every payment generates a receipt, confirmed 1:1 and automatic — [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §20.1. Receipts carry a unique number, issue timestamp and status. Receipt numbering is confirmed per school, per academic year, generated via a database-level sequence for concurrency safety — [`fees-domain-model.md`](./fees-domain-model.md) §19.6, [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §2.

Payments and receipts are never silently deleted or edited after finalization. Corrections use void/reversal operations with reason, actor and timestamp — confirmed in [`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) §20.3.

### 6.8 Carry-forward domain

No dedicated entity — confirmed in [`carry-forward-domain-model.md`](./carry-forward-domain-model.md) §21.1. Outstanding balances remain associated with the academic year in which the original obligation arose (by construction — `Installments` never move) and are surfaced in the student's subsequent-year financial overview via a query across years, not a copied/summarized row.

Do not duplicate the debt in a way that causes it to be counted twice.

Preferred conceptual approach: a carry-forward record references the original outstanding obligation and its source/target academic years. Payments made against a carried-forward balance must still be allocated to the original obligation, preserving traceability.

The final schema and reporting rules must distinguish: original-year debt, carry-forward visibility in the new year, amount paid against the original debt after carry-forward, remaining outstanding amount.

A student transferring to a new school starts with a clean financial record at the new school in the initial release. Outstanding debt from the previous school is not inherited. The old school's records remain with that school.

### 6.9 Export domain

- `SchoolExportJobs`, `PlatformExportJobs` — split from a single `ExportJobs` entity, confirmed in [`export-domain-model.md`](./export-domain-model.md) §23.3, mirroring the `SchoolAuditLogs`/`PlatformAuditLogs` split.

Data export is a first-class requirement for both applications.

School users with permission should be able to export applicable school data, including: student records and class lists; academic years, terms and enrollments; fee structures and student obligations; payment history and receipts; outstanding balances; scholarships and discounts; staff records; financial summaries.

Platform users with appropriate permissions may export platform-level data, such as: registered school information; school activity summaries; platform usage statistics; platform audit logs; platform financial records, if applicable.

Formats: CSV, XLSX, PDF, JSON.

Exports should support filters, be permission-checked and scoped to the requesting user's authority. Large exports should be asynchronous jobs. A job should record requester, scope, type, format, filters, status, file location, timestamps and expiry. Downloads must be protected and expire.

Data export is not database backup. Full database backup and disaster recovery are separate operational requirements and should be planned independently.

### 6.10 Audit and monitoring domain

At minimum: `SchoolAuditLogs`, `PlatformAuditLogs`.

Audit significant events such as: school/user creation and changes; role/permission changes; student registration and enrollment changes; import execution; fee structure changes; fee adjustments; payments and allocations; receipt issue/void; export request and download; school suspension/reactivation; platform administrator access to sensitive school records.

### 6.11 Subscription and platform billing domain

- `ServicePlans`
- `PricingTierDefinitions`
- `RestrictionStageDefinitions`
- `SchoolSubscriptions`
- `SubscriptionPlanChangeRequests`
- `TermOperationConfirmations`
- `PopulationSnapshots`
- `PopulationSnapshotDisputes`
- `SubscriptionInvoices`
- `InvoiceAdjustments`
- `SubscriptionPayments`
- `ManualPlatformRestrictions`

Purpose: what the platform charges a school to use the system — entirely separate from the money a school collects from its own students (§7.6). See §16 for the business rules and [`docs/architecture/subscription-billing-domain-model.md`](./subscription-billing-domain-model.md) for the full entity specification and ER diagram.

Audit entries should identify actor, action, target/resource, timestamp and relevant context. Avoid storing secrets or unnecessary sensitive payloads.

## 7. Business rules and decisions captured so far

### 7.1 Academic years and terms

- A school has multiple academic years.
- An academic year has configurable terms.
- Three terms is common, not a database invariant.
- A student may have enrollment history across years.
- Promotions are driven by imported school-system data.
- Do not auto-promote students.
- Promotion import must match existing students and create enrollments, not duplicate students.

### 7.2 Student onboarding

- Student accounts are optional.
- Student records can exist without credentials.
- New students can be registered individually or in bulk.
- A single import may contain multiple classes.
- CSV, XLS and XLSX are supported.
- Imports require preview, validation, duplicate detection and a results/error report.
- Late admissions are permitted.
- Administrators determine the fees for late admissions.
- All registration methods must use the same business rules.

### 7.3 Fees

- Schools define fees by class and academic period.
- Fee frequency varies by category and administrator decision.
- Fee schedules may be annual, per-term, one-time or custom.
- Installment/part-payment schedules are configurable and separate from billing frequency.
- Fee structures generate student obligations.
- New enrollments receive applicable obligations.
- Fee structure edits do not silently rewrite historical student obligations.
- Scholarships/discounts are individual adjustments with reasons and approval/audit data.
- Administrators can choose which categories an adjustment applies to.

### 7.4 Payments

- Initial payment recording is manual and cash-based.
- Payment records are separate from fee obligations.
- Allocations connect payments to obligations.
- Receipts are required.
- Payment and receipt corrections must be auditable.
- Money uses decimal/numeric representations.
- Allocation policy (manual, oldest-first default) and overpayment handling (held as student credit) are confirmed — [`fees-domain-model.md`](./fees-domain-model.md) §19.3–§19.4.

### 7.5 Financial carry-forward and transfers

- Outstanding balances remain tied to the original academic year.
- New-year views should show carried-forward balances.
- Carry-forward must not duplicate debt or cause double-counting.
- Payments against carried-forward debt must remain traceable to the original obligation.
- Students transferring from another school do not inherit the previous school's debt in the initial release.

### 7.6 Platform versus school finance

School fee collections and platform revenue are distinct. Platform-wide financial reporting must not misclassify school collections as platform revenue. Subscription billing, if introduced, belongs to a separate platform financial domain.

## 8. Design patterns and code organization

Use patterns when they solve a real problem. Do not force every pattern into every module.

Potential applications:

| Pattern | Potential use | Rationale |
|---|---|---|
| Strategy | Fee calculation policies, payment allocation policies, export formats | Swap behaviour behind a stable contract |
| Factory | Selecting export generator or payment-provider adapter | Centralize creation/selection |
| Builder | Complex report/export specifications or fee-structure construction | Assemble complex inputs clearly |
| Repository | Persistence boundaries where they add value | Isolate database access and support testing |
| Adapter | Payment gateways, email providers, external school systems | Keep third-party details out of domain logic |
| Domain events / Observer | Payment recorded, receipt issued, student registered | Trigger secondary actions without tight coupling |
| State machine | Import, export and payment lifecycle | Enforce valid transitions |

Avoid: a generic repository abstraction around every Prisma call without a demonstrated benefit; factories for simple object construction; builders for trivial data structures; deep inheritance hierarchies; business logic inside React components; business rules scattered across route handlers.

### 8.1 Suggested module boundaries

Potential shared package structure:

```
apps/
  school/
  platform/
  worker/

packages/
  database/
  authentication/
  authorization/
  domain/
  validation/
  shared/
  ui/

docs/
  architecture/
  database/
  api/
  development/
```

Within each domain module, keep HTTP, business logic and persistence responsibilities distinct. Exact package boundaries should be validated against dependency direction before scaffolding.

A useful conceptual flow:

```
Route Handler -> Input Validation -> Application Service -> Domain Rules -> Repository/Prisma -> PostgreSQL
```

Not every simple read needs a large class hierarchy. Keep the flow consistent without adding ceremony.

## 9. Imports, exports and background work

Imports and exports can be large and should not depend on long-running web requests.

Use a background worker for: large student imports; academic promotion imports; large CSV/XLSX/PDF exports; notifications triggered by completed jobs.

Job processing should be idempotent where practical, retry-safe, observable, audited, and scoped to the correct school or platform authority.

Import processing must not partially corrupt academic or financial data. Use validation/staging and controlled transactions. For very large imports, process in batches with clear row-level outcomes and safe retry behaviour.

Export files must be stored in private storage. A download URL must not be publicly guessable or permanently accessible.

## 10. Testing requirements

Tests are mandatory for the system's most consequential behaviour.

### 10.1 Tenant isolation tests

Test that: School A cannot read School B's students; School A cannot modify School B's fees or payments; a student from School A cannot be enrolled in a class from School B; missing tenant context denies access; pooled database connections do not leak tenant context; background jobs cannot accidentally process another school's records; platform users only access school records through explicit platform permissions/workflows.

Test both application authorization and PostgreSQL RLS. Do not treat one as a substitute for the other.

### 10.2 Financial tests

Test: decimal calculations and rounding policy; payment allocation totals; multiple payments against one obligation; one payment covering multiple obligations; duplicate payment submission/idempotency where applicable; receipt number uniqueness under concurrent requests; voiding/reversing payments; adjustments and approval/audit history; carry-forward visibility without double-counting; payments against carried-forward debt trace back to the original obligation.

### 10.3 Import/export tests

Test: supported formats; invalid columns and malformed rows; duplicate student numbers within a school; same student number across different schools; mixed-class imports; promotion import matching and enrollment creation; preview versus commit behaviour; retry behaviour; export permissions and tenant scoping; expired or unauthorized download attempts.

## 11. Proposed implementation sequence

Do not build every module in one agent task. Use small stages with acceptance criteria.

**Stage 0: Repository and engineering foundation**

- Create pnpm/Turborepo monorepo.
- Create school and platform Next.js apps.
- Create shared package conventions.
- Set up TypeScript, linting, formatting and tests.
- Add `AGENTS.md`.
- Add architecture and contribution documentation.

Exit criteria: both apps build; shared packages resolve; checks run from the root; a new developer can follow setup instructions.

**Stage 1: Identity, tenancy and database foundation**

- Define initial Prisma schema for schools and both identity domains.
- Define roles and permissions separately.
- Add tenant ownership conventions.
- Add Prisma migrations.
- Add RLS policies using custom SQL migrations.
- Add composite tenant-safe relationships.
- Implement server-side tenant context.
- Implement school/platform authentication boundaries.
- Add security and tenant-isolation tests.

Exit criteria: cross-school access is denied at both application and database levels; school and platform identities cannot cross-authenticate; migrations are reproducible from a clean database.

**Stage 2: School administration and users** — school lifecycle; school settings; school user management; platform user/role management; permission assignment; audit foundations.

**Stage 3: Academic structure** — academic years; terms; classes; enrollments and history.

**Stage 4: Student records and imports** — student CRUD and search; guardian relationship foundation; individual registration; import preview, validation, confirmation and row results; promotion imports.

**Stage 5: Fees and obligations** — categories; fee structures and items; frequency and term associations; obligation generation; late-admission rules; adjustments and approvals; installment schedules.

**Stage 6: Payments and receipts** — cash payment recording; allocation workflow; receipt numbering and generation; reversal/void workflow; transactional financial operations.

**Stage 7: Financial reporting and carry-forward** — student statements; class-level outstanding balances; collections by period/category/recorder; carry-forward records and reporting; reconciliation and double-counting tests.

**Stage 8: Exports and platform monitoring** — export jobs and worker; CSV/XLSX/PDF/JSON generators; secure downloads and expiry; platform dashboard metrics; system/job monitoring.

The implementation order can be adjusted when dependencies require it, but security and financial integrity must not be postponed.

## 12. Unresolved decisions: do not silently guess

The following questions still need explicit decisions before the relevant feature is finalized.

| Topic | Unresolved question | Why it matters |
|---|---|---|
| TypeScript | Confirm TypeScript as the implementation language | It has been recommended and used in the architecture direction, but should be explicitly locked |
| Authentication | Auth.js, custom sessions or another approach? | Affects session, token and identity-domain design |
| School registration | Can schools self-register, or must platform staff create/approve them? | Defines school lifecycle and onboarding |
| School roles | Exact permission catalogue and default role permissions | Avoids accidental privilege escalation |
| Platform roles | Exact permissions for platform admin and support | Limits cross-school access |
| File storage | Which private object storage provider will hold imports/exports? | Affects upload and download implementation |
| Database hosting | Which Postgres hosting provider (self-managed VM/Docker, RDS, Supabase, Cloud SQL, etc.)? | Determines whether `CREATE ROLE`/`ALTER ROLE` run automatically during migrations or need a manual bootstrap step — see `docs/database/role-bootstrap.md` (issue #11) |
| Retention | How long are uploaded import files, generated exports and audit records retained? | Privacy, storage and compliance |
| Backups | Backup frequency, retention, restoration and disaster-recovery targets | Export is not a backup |
| Currency | Is GHS the only initial currency, or can each school configure currency? | Affects money representation and reports |
| Time zone | Is the initial default Africa/Accra, with per-school configuration? | Affects dates, due dates and reporting boundaries |
| Notification delivery mechanism | Actual notification domain/entity design, delivery channel (email/SMS/in-app) and exact lead times — trigger events are confirmed (§16.12), the mechanism is deliberately deferred to a future dedicated notification domain | §16.12 |

Do not block the initial repository scaffold on every item. However, do not implement the affected business rule until the relevant decision is made.

## 13. Initial acceptance criteria for the core system

The first meaningful backend milestone is not a collection of CRUD endpoints. It is a secure foundation that proves the architecture works.

The core foundation is acceptable when:

1. The monorepo contains independently buildable school and platform Next.js applications.
2. Shared packages have clear dependency boundaries.
3. PostgreSQL schema is managed through Prisma Migrate.
4. School and platform identity domains are separate.
5. Roles and permissions are separate for each identity domain.
6. School-owned records are tenant-scoped.
7. PostgreSQL RLS is active and tested.
8. Composite relationships prevent cross-school references where applicable.
9. Authentication and authorization are enforced server-side.
10. Audit infrastructure exists for sensitive actions.
11. Automated tests prove tenant isolation and identity separation.
12. Documentation explains how to develop, test, migrate and extend the system.

## 14. Instruction to future coding agents

Before implementing a task:

1. Read this document and `AGENTS.md`.
2. Inspect the existing repository. Do not assume the repository is empty or overwrite existing work.
3. Identify the relevant module and its dependencies.
4. State the implementation plan and files likely to change.
5. Check whether the task affects database schema, tenant isolation, permissions, financial data or audit requirements.
6. Reuse established conventions and domain services.
7. Add or update tests.
8. Add migrations for schema changes.
9. Update documentation when architecture or behaviour changes.
10. Report what changed, what tests ran, migration implications and any remaining risks.

Agents must not:

- Bypass RLS or tenant checks for convenience.
- Trust client-supplied school IDs for authorization.
- Mix platform roles with school roles.
- Place business rules in UI components.
- Silently change historical financial records.
- Use floating-point numbers for authoritative monetary calculations.
- Introduce microservices without an explicit architecture decision.
- Add design patterns without a concrete use case.
- Claim a feature is complete without tests and verification.

For financial operations, use database transactions and explicit state transitions. For imports and exports, design for retries and partial failure. For sensitive operations, record the actor and reason where appropriate.

## 15. Immediate next planning task

The next design task is to finalize the identity and tenancy domain model before expanding into academic and financial entities.

Start with:

- `Schools`
- `SchoolSettings`
- `Users`
- `Roles`
- `Permissions`
- `UserRoles`
- `RolePermissions`
- `PlatformUsers`
- `PlatformRoles`
- `PlatformPermissions`
- `PlatformUserRoles`
- `PlatformRolePermissions`
- `SchoolAuditLogs`
- `PlatformAuditLogs`

For each entity, specify: fields and types; required versus optional fields; primary and unique keys; foreign keys and composite tenant-safe relationships; indexes; lifecycle/status fields; audit requirements; RLS policy requirements.

Then produce an ER diagram and review it before generating the first production-oriented Prisma schema.

Do not start by generating the entire final schema from assumptions. The database is foundational; deliberate review now is cheaper than repairing incorrect financial or tenant relationships later.

See [`docs/architecture/identity-tenancy-domain-model.md`](./identity-tenancy-domain-model.md) for the entity specification and ER diagram produced for this task.

## 16. Subscription & billing domain

Full business-rule narrative (billing cycle, operated-term definition, trial arrangement, population snapshots and review, counting rules, invoice finalization, pricing, grace period/restrictions, payment verification, entitlements vs. restrictions, upgrades/downgrades, notification triggers) and the entity specification both now live in [`docs/architecture/subscription-billing-domain-model.md`](./subscription-billing-domain-model.md) — see §16.1–§16.13 there. It is distinct from §6.6–§6.8's school fee domain: subscription billing is money schools pay the platform, not money schools collect from their own students (§7.6).

Status: **Proposed, pending review.** Every business-rule question originally raised in this domain has been resolved or explicitly scoped out (see that document's decision register and "Explicitly out of scope" list). Its former forward-referenced dependencies on the academic and people domains are also reconciled now that both are fully specified — `TermOperationConfirmations.academic_term_id` is a real composite foreign key. What remains before implementation is a structural review of the document itself, not further business decisions.

## 17. Academic management domain

Full business-rule narrative (enrollment lifecycle, enrollment transitions, academic year/term date structure, class structure and onboarding seeding, minimum term requirement, single-current-year rule, year closure) for `Classes`, `AcademicYears`, `AcademicTerms` and `Enrollments` (§6.4) now lives in [`docs/architecture/academic-management-domain-model.md`](./academic-management-domain-model.md) — see §17.1–§17.7 there. This is the domain the subscription-billing domain's `TermOperationConfirmations` and population-counting rules already forward-reference.

Status: **Proposed, pending review.** Business-rule narrative and field-level entity specification both written. What remains before implementation is a structural review of the document itself, not further business decisions.

## 18. People and student domain

Full business-rule narrative for `Students`, `Parents`/`Guardians`, `StudentParents`, `Staff` (§6.3) now lives in [`docs/architecture/people-domain-model.md`](./people-domain-model.md) — see §18.1 onward there.

Status: **Proposed, pending review.** Business-rule narrative and field-level entity specification both written. What remains before implementation is a structural review of the document itself, not further business decisions.

## 19. Fees domain

Full business-rule narrative for `FeeCategories`, `FeeStructures`, `FeeStructureItems`, `FeePaymentSchedules`, `StudentFees`, `FeeAdjustments` (§6.6), plus `Installments` and `StudentCredits` (confirmed as part of this domain's own resolution, §19.2/§19.4, not originally in the §6.6 inventory), now lives in [`docs/architecture/fees-domain-model.md`](./fees-domain-model.md) — see §19.1 onward there.

Status: **Proposed, pending review.** Business-rule narrative and field-level entity specification both written, including the installment-split mechanics (§4 there). What remains before implementation is a structural review of the document itself plus currency, a cross-cutting concern tracked separately in §12.

## 20. Payments and receipts domain

Full business-rule narrative for `Payments`, `PaymentAllocations`, `Receipts` (§6.7) now lives in [`docs/architecture/payments-receipts-domain-model.md`](./payments-receipts-domain-model.md) — see §20.1 onward there.

Status: **Proposed, pending review.** Business-rule narrative and field-level entity specification both written. What remains before implementation is a structural review of the document itself, not further business decisions.

## 21. Carry-forward domain

Full business-rule narrative for carry-forward (§6.8 originally proposed this as a `BalanceCarryForwards` entity) now lives in [`docs/architecture/carry-forward-domain-model.md`](./carry-forward-domain-model.md) — see §21.1 onward there.

Status: **Proposed, pending review.** Both business-rule questions resolved (§21.1–§21.2) — there is no `BalanceCarryForwards` entity; carry-forward is a query over unpaid `Installments` from prior years. No entity specification applies to this domain.

## 22. Import domain

Full business-rule narrative for `ImportBatches`, `ImportRowResults` (and the folded-in `ImportErrors` concept) (§6.5) now lives in [`docs/architecture/import-domain-model.md`](./import-domain-model.md) — see §22.1 onward there.

Status: **Proposed, pending review.** Business-rule narrative and field-level entity specification both written. What remains before implementation is a structural review of the document itself plus the still-open file-storage-provider decision (source-of-truth §12), not further business decisions.

## 23. Export domain

Full business-rule narrative for `SchoolExportJobs`/`PlatformExportJobs` (originally listed as a single `ExportJobs` entity, §6.9 — split per §23.3) now lives in [`docs/architecture/export-domain-model.md`](./export-domain-model.md) — see §23.1 onward there.

Status: **Proposed, pending review.** Business-rule narrative and field-level entity specification both written. What remains before implementation is a structural review of the document itself plus the still-open file-storage-provider decision (source-of-truth §12), not further business decisions.
