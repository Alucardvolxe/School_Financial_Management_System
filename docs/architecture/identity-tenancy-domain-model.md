# Identity & tenancy domain model — entity specification (for review)

Status: **Proposed — revision 3, pending review.** This is the planning task called out in [SOURCE_OF_TRUTH.md §15](./SOURCE_OF_TRUTH.md#15-immediate-next-planning-task). Nothing here is implemented. No Prisma schema, SQL migration, authentication code, API route or frontend component should be generated from this document until it has been reviewed and the open decisions in §12 are resolved by the product owner.

Revision history: revision 1 raised several modeling questions as open. Revision 2 closed some of them with explicit schema corrections (global roles, composite foreign keys on `UserRoles` and `SchoolAuditLogs`) and expanded the security section. Revision 3 (this document) is a **targeted correction pass**, not a redesign: it closes a threat-model gap in how RLS and platform support access relate, documents the mechanism by which platform support writes to school-owned audit logs without gaining broader access, clarifies the `Users` authentication lifecycle, tightens the audit actor-exclusivity wording to a single unambiguous semantic, corrects the ER diagram to match the entity tables, adds field-level validation requirements, and notes that the audit infrastructure is shared across the whole modular monolith, not identity-specific. See the change summary near the end for the full list.

Scope: `Schools`, `SchoolSettings`, `Users`, `Roles`, `Permissions`, `UserRoles`, `RolePermissions`, `PlatformUsers`, `PlatformRoles`, `PlatformPermissions`, `PlatformUserRoles`, `PlatformRolePermissions`, `SchoolAuditLogs`, `PlatformAuditLogs`.

Conventions used below:

- All primary keys are UUID (`id uuid default gen_random_uuid()`), generated database-side — avoids sequential IDs leaking tenant cardinality across schools.
- Mutable entities carry `created_at timestamptz not null default now()` and `updated_at timestamptz not null default now()`. Immutable audit entities use `occurred_at timestamptz` only — see §H (Timestamp conventions) for the full rationale; this is not repeated per entity below.
- "School-owned" tables carry `school_id` and are protected by Row-Level Security (RLS). Platform tables are never school-owned and are not subject to school RLS policies — platform identity must not depend on a school record (source of truth §4.1).
- All database field names use `snake_case`. Entity/table names in prose use `PascalCase` to match the source of truth's existing convention; the eventual Prisma model names and `@@map`-ed table names should follow whatever casing convention the rest of the schema settles on, not decided here.

---

## 1. `Schools`

The tenant root. Not itself row-level secured by a `school_id` — it *is* the scope that RLS policies key on.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Display name |
| `slug` | text | yes | Unique. Must be normalized to a consistent lowercase format (see §F) — candidate mechanism for tenant resolution at login, see §B / §12 item 3 |
| `status` | enum `school_status` | yes | `PENDING_APPROVAL`, `ACTIVE`, `SUSPENDED`, `DEACTIVATED`. Default value depends on the unresolved registration-workflow decision (§12 item 1) — do not hardcode a default until that is settled |
| `status_reason` | text | no | Why the school is in its current status (e.g. suspension reason) |
| `status_changed_at` | timestamptz | no | Must be updated on every status transition — see §F |
| `status_changed_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | no | Who changed lifecycle status |
| `country_code` | text (ISO 3166-1 alpha-2) | yes | Must be a valid ISO 3166-1 alpha-2 code — see §F. Needed before currency/timezone defaults can be set, see §12 items 4–5 |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; unique `slug`; index on `status` (platform dashboards filter by status).

**Lifecycle and deletion.** Status transitions (`PENDING_APPROVAL` → `ACTIVE` → `SUSPENDED` → `DEACTIVATED`, and any reactivation path back to `ACTIVE`) are not free-form: each transition must update `status`, `status_reason`, `status_changed_at` and `status_changed_by_platform_user_id` together, as a single operation, and must produce a corresponding `PlatformAuditLogs` entry (§14). `Schools` rows are never hard-deleted. A school that stops operating is moved to `DEACTIVATED`, not removed — deleting the row would cascade into financial and historical records that must be retained regardless of whether the school is still active. If a true deletion capability is ever needed (e.g. for a school created in error, with no real data), it must be a separate, explicitly scoped operation reviewed on its own, not a side effect of the ordinary lifecycle.

**School registration — unresolved, see §12 item 1.** Two possible approaches are documented, neither implemented:

- *Platform-provisioned*: a platform administrator creates the `Schools` row directly, already `ACTIVE` or `PENDING_APPROVAL` pending a platform-side approval step. No school self-service entry point exists.
- *Self-registration with approval*: a prospective school submits a registration request (through a mechanism not yet designed), landing in `PENDING_APPROVAL`, and a platform administrator with the appropriate permission approves or rejects it.

Which of these (or a hybrid) is adopted changes the default `status` value, whether a public registration endpoint exists at all, and what `status_reason` values are meaningful. None of this is decided here.

RLS: platform roles with the relevant permission may write to `Schools`; school users may read only their own school's row via a policy keyed on the session's `school_id` claim, established per the Row-Level Security subsection below.

---

## 2. `SchoolSettings`

One-to-one with `Schools`. Kept separate from `Schools` so school-configurable preferences can grow without widening the core tenant table.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`, unique) | yes | One row per school |
| `currency_code` | text (ISO 4217) | yes | Must be a valid ISO 4217 code — see §F. Whether this is school-configurable or fixed platform-wide to `GHS` in v1 is unresolved — see §12 item 4. The column exists either way; what varies is whether the application ever lets a school change it |
| `timezone` | text (IANA tz) | yes | Whether this is school-configurable or fixed to `Africa/Accra` in v1 is unresolved — see §12 item 5 |
| `academic_year_start_month` | smallint | no | Must be between 1 and 12 when populated — see §F. Belongs to the academic domain conceptually, but is a school-level setting, so is placed here rather than left unhomed until that domain is specified |
| `receipt_number_prefix` | text | no | Feeds the Stage 6 receipt-numbering design, which is itself unresolved per the source of truth's existing unresolved-decisions table (per-school/per-year/per-calendar-year numbering). This column only reserves a place for a per-school prefix if that design needs one — it does not imply a numbering scheme |

Keys/indexes: PK `id`; unique `school_id`.

RLS: school-owned; row visible/writable only to users whose session `school_id` matches, per the Row-Level Security subsection below.

---

## 3. `Users` (school identity domain)

### Person record vs. authentication identity

A `Users` row is an **authentication identity**, not a person record. It exists only when a specific individual needs to sign in to the school application. Many people associated with a school — most notably students, and in a later phase most guardians — will have no `Users` row at all, because signing in is not something their role requires in v1.

The `Students` entity (person/people domain) is explicitly **out of scope for this specification**. It will be defined when the student domain is specified (source of truth §6.3) and may optionally reference a `Users.id` on the rare occasion a student-facing login is provisioned — that linkage is designed later, alongside `Students` itself, not here. Nothing in this document should be read as defining how `Students` works.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Tenant owner |
| `email` | text | no — see lifecycle notes below | Nullable, but see the authentication-lifecycle discussion immediately below for exactly which account states this covers. Do not treat this nullability as license to add phone-based or other alternate authentication without separate approval (§12 item 2) |
| `password_hash` | text | no | Argon2id. See lifecycle notes below for which states leave this null |
| `full_name` | text | yes | |
| `status` | enum `user_status` | yes | `ACTIVE`, `INVITED`, `SUSPENDED`, `DEACTIVATED` |
| `last_login_at` | timestamptz | no | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` — required so that school-owned child tables (`UserRoles`, `SchoolAuditLogs`, etc.) can express composite foreign keys back to `Users` that pin both the row *and* its school, per source of truth §5.3 and the composite-FK requirements in §6 and §13 below; unique partial index `(school_id, email) WHERE email IS NOT NULL`.

### Authentication lifecycle — what nullable `email`/`password_hash` actually mean

Revision 2 associated nullable `email`/`password_hash` loosely with "provisioned but not yet activated." That conflated three genuinely different account states, which this revision separates explicitly:

1. **No authentication identifier at all.** `email IS NULL` and `password_hash IS NULL`. This is the default, ordinary state for the many `Users`-table rows that exist only to carry a role/profile association for someone who has no need to sign in — though note that, per the "Person record vs. authentication identity" discussion above, a person with *no* login need at all more commonly has **no `Users` row in the first place**; this state is for the narrower case where a `Users` row exists (e.g. a teacher or staff profile created ahead of deciding whether they get portal access yet) but login has not been set up.
2. **Created but not yet activated.** `email IS NOT NULL` and `password_hash IS NULL`, `status = INVITED`. An administrator has provisioned the account and supplied an email, but the person has not yet set a password, so there is nothing to authenticate against yet.
3. **Activated and able to authenticate.** `email IS NOT NULL` and `password_hash IS NOT NULL`, `status = ACTIVE`. The person has completed setup and can sign in.

**An account cannot participate in an email-based invitation flow without an email.** This is stated explicitly because it was previously easy to misread the nullable `email` column as compatible with inviting a person who has no email on file — it is not. If email/password authentication is adopted for v1 (recommendation, not yet approved — see §12 item 2), the recommended lifecycle is:

1. An administrator provisions an account, **supplying the required email** at creation time — an `INVITED` account must have a non-null `email`; the "no authentication identifier at all" state (1, above) is therefore not a valid starting point for an invitation.
2. The account is created with `status = INVITED` and `password_hash = NULL`.
3. An invitation/activation mechanism is initiated (the specific delivery mechanism — email link, one-time code, etc. — is an implementation detail deferred to the authentication service design, not fixed here).
4. The user completes activation through a controlled process (the dedicated authentication/provisioning service referenced below) and establishes their password.
5. The account transitions to `status = ACTIVE` with `password_hash` now populated.

This lifecycle is a **recommendation** contingent on email/password being the adopted v1 method; it is not itself an approved requirement, and it does not resolve §12 item 2. If a different authentication method is adopted instead, this lifecycle would need to be revisited, but the state (1)/(2)/(3) distinction above — "no identifier," "provisioned, not activated," "active" — is expected to hold regardless of the specific method, since it reflects a general account-provisioning shape rather than anything email-specific.

### Authentication design notes (v1 proposal, not yet approved)

- **Method**: email and password is the proposed default authentication method for v1. This is a **recommendation**, not a confirmed decision — see §12 item 2.
- **Hashing**: passwords must be hashed with Argon2id. Plaintext password storage is never acceptable, in any environment, including development and testing.
- **Service boundary**: authentication (verifying credentials, issuing a session) and account provisioning (creating a `Users` row, setting an initial password or invite flow) must be handled through dedicated server-side services, not through generic CRUD endpoints or direct row writes. This keeps hashing, rate limiting and tenant-resolution logic (next point) in one reviewable place rather than duplicated at call sites.
- **Tenant resolution at login — unresolved, see §12 item 3.** Because `email` is unique only *within* a school (`(school_id, email)`, not globally), the login flow needs a way to determine which school's `Users` row an email belongs to before — or as part of — verifying the password. Three approaches are documented, none chosen:
  1. **School-specific login URLs** (e.g. a subdomain or path segment derived from `Schools.slug`): the school is resolved from the URL before the login form is even submitted.
  2. **School identifier entered at login**: the user supplies a school code/slug alongside email and password on a single shared login page.
  3. **Another explicit mechanism** — e.g. a first step that looks up which school(s) an email appears in and disambiguates if more than one, though this risks leaking whether an email exists at a given school and would need care.
  This decision affects routing, the login form's shape, and how account-enumeration risk is managed, so it must be made explicitly rather than assumed during implementation.
- **No phone authentication in v1** without a separate, explicit approval — not merely because email was the first idea discussed, but because phone-based auth (OTP delivery, verification flow, carrier/cost considerations) is a distinct feature with its own design questions. No other alternate authentication method is introduced here either.

RLS: school-owned; standard tenant policy — readable/writable only within the matching `school_id` context (see the Row-Level Security subsection below). Writes to `password_hash` must go through the authentication/provisioning service referenced above, never a generic update path.

---

## 4. `Roles` (school identity domain)

School roles are global, predefined, and fixed for v1 (confirmed in revision 2). There is no per-school custom role and no `school_id` on this table.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Unique. Exactly five rows exist in v1: `STUDENT`, `TEACHER`, `STAFF`, `ADMINISTRATOR`, `MANAGEMENT` |

No `school_id`, no `is_system_role` flag — every row is, by definition, a system role in v1, so a flag distinguishing system from non-system roles would have no second case to distinguish from. (If custom roles are introduced in a future architectural extension, that extension would need to reintroduce such a distinction; it is not needed now and is not added speculatively.)

Keys/indexes: PK `id`; unique `name`.

**Provisioning.** The five rows are inserted through a controlled seed process (run as part of migrations, or an explicitly privileged setup script) — never created, renamed or deleted by ordinary school administrators through the application. No school-facing "manage roles" feature exists in v1, because there is nothing for it to manage.

**Future extension.** Custom per-school roles may be reconsidered later as a distinct architectural extension. That would likely reintroduce a school-ownership concept on this table (or a parallel table) and would need its own review, including how it interacts with `RolePermissions` and with `UserRoles`' tenant-safety guarantees. Not designed now.

RLS: `Roles` is global reference data in v1 — readable by all authenticated school users (to render role names), writable only by migrations/seed, not by any application role.

---

## 5. `Permissions` (school identity domain)

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `key` | text | yes | Stable machine key, e.g. `students.create`, `fees.adjustments.approve`. Unique |
| `description` | text | yes | |
| `category` | text | no | Grouping for admin UI (e.g. `students`, `fees`, `payments`, `exports`) |

Keys/indexes: PK `id`; unique `key`.

Global reference data, not tenant-scoped, shipped via seed migration. The exact catalogue of permission keys remains unresolved — see §12 item 6 — and is a separate, later task requiring sign-off before the catalogue is populated. This table's shape does not depend on the catalogue's contents and can exist ahead of that decision.

RLS: none needed — global, read-only to all authenticated users, writable only by migrations.

---

## 6. `UserRoles`

Join table, `Users` ↔ `Roles`, many-to-many — a user may hold more than one role simultaneously (e.g. a person who is both `TEACHER` and `MANAGEMENT`).

| Field | Type | Required | Notes |
|---|---|---|---|
| `school_id` | uuid | yes | Denormalized from `Users.school_id`, required to express the composite foreign keys below — not merely a convenience column |
| `user_id` | uuid | yes | Part of composite FK `(school_id, user_id) REFERENCES Users(school_id, id)` |
| `role_id` | uuid | yes | FK → `Roles.id` (global table, no composite needed since `Roles` has no `school_id`) |
| `assigned_at` | timestamptz | yes | |
| `assigned_by_user_id` | uuid | no | Part of composite FK `(school_id, assigned_by_user_id) REFERENCES Users(school_id, id)` |

**Tenant integrity.** Both composite foreign keys above guarantee that the assigned user *and* the assigning user belong to the claimed school — the pattern source of truth §5.3 calls for, applied so a role assignment can never point at a user from a different school on either side of the relationship, even if application code has a bug. (A plain, non-composite FK on `assigned_by_user_id` would not give this guarantee — a row claiming `school_id = A` could otherwise name an assigner belonging to school B.)

Keys/indexes: PK `(user_id, role_id)`; the two composite foreign keys above; index on `(school_id, role_id)` for "who holds this role" lookups.

RLS: school-owned, standard policy on `school_id` (see the Row-Level Security subsection below).

Audit: role grants and revocations are `SchoolAuditLogs` events (§13), recording actor, affected user and role, written through the shared audit service described in §15.

---

## 7. `RolePermissions`

Join table, `Roles` ↔ `Permissions`, many-to-many.

| Field | Type | Required | Notes |
|---|---|---|---|
| `role_id` | uuid | yes | FK → `Roles.id` |
| `permission_id` | uuid | yes | FK → `Permissions.id` |

Keys/indexes: PK `(role_id, permission_id)`.

`Roles` has no school ownership at all in v1, so this table is unambiguously global configuration — populated by the same controlled seed process as `Roles` and `Permissions`, and not writable by any school-facing feature.

---

## 8. `PlatformUsers`

Mirrors `Users` in shape but is a deliberately separate table for the platform identity domain — not a subtype or extension of `Users`, and has no `school_id` at all, because platform identity must not depend on a school record (source of truth §4.1).

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `email` | text | yes | Unique, not nullable — platform users always have login credentials; the "person without a login" case that motivates nullable email on `Users` does not apply here |
| `password_hash` | text | yes | Argon2id |
| `full_name` | text | yes | |
| `status` | enum `platform_user_status` | yes | `ACTIVE`, `INVITED`, `SUSPENDED`, `DEACTIVATED` |
| `last_login_at` | timestamptz | no | |

Keys/indexes: PK `id`; unique `email`.

RLS: platform identity tables are not tenant-partitioned and are not subject to school RLS policies at all. Access is governed by platform-role authorization in the application layer and by the database-access-context separation in the Row-Level Security subsection below — in particular, the platform application's database role must not have blanket read/write access to school-owned tables merely by virtue of being the platform application.

---

## 9. `PlatformRoles`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Unique. Seeded: `PLATFORM_SUPERADMIN`, `PLATFORM_ADMIN`, `PLATFORM_SUPPORT` |

No ownership column and no custom-role concept — nothing in the source of truth suggests per-"tenant" platform roles (the platform has no tenants of its own), and none is introduced speculatively. Whether platform custom roles will ever be supported is listed as an open question in §12 item 8 purely so the product owner can rule it out explicitly rather than have its absence assumed by silence.

Keys/indexes: PK `id`; unique `name`.

---

## 10. `PlatformPermissions`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `key` | text | yes | Unique |
| `description` | text | yes | |
| `category` | text | no | |

Kept entirely separate from school `Permissions` — a school permission key and a platform permission key must never share a table or be confused, per source of truth §4.3.

**Required permission categories (not a full catalogue — see §12 item 7).** The catalogue must, at minimum, distinguish three levels of school access as three separate permission categories, never collapsed into one broad "school access" permission:

1. **Aggregate visibility** — viewing platform-wide or cross-school aggregate metrics, with no visibility into any individual school's underlying records (e.g. `schools.metrics.view_aggregate`).
2. **Individual-school sensitive-record visibility** — viewing a specific school's underlying records (student, financial, etc.) through an authorized support workflow (e.g. `schools.records.view`).
3. **Individual-school modification** — changing a specific school's records (e.g. `schools.records.modify`).

A platform administrator holding permission (1) must not thereby gain (2) or (3). Holding permission (2) or (3) at the catalogue/role level is also, on its own, **not sufficient** to actually touch a given school's data — see the Platform support access threat model subsection below for why a permission grant and an authorized, scoped support session are two different things. The exact key names and the rest of the catalogue (school lifecycle management, platform user/role management, audit log review, etc.) are left for a separate, later sign-off — only the three-way separation above is a firm requirement at this stage.

---

## 11. `PlatformUserRoles` / 12. `PlatformRolePermissions`

Structurally identical to `UserRoles`/`RolePermissions` but without any tenant dimension, since `PlatformUsers` has none.

`PlatformUserRoles`: PK `(platform_user_id, platform_role_id)`; FKs to `PlatformUsers.id` and `PlatformRoles.id`; `assigned_at`, `assigned_by_platform_user_id` (plain FK to `PlatformUsers.id` — no composite needed, as there is no tenant dimension to pin).

`PlatformRolePermissions`: PK `(platform_role_id, platform_permission_id)`.

---

## 13. `SchoolAuditLogs`

Append-only. Every row belongs to exactly one school.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid | yes | Tenant owner |
| `actor_user_id` | uuid | no | Part of composite FK `(school_id, actor_user_id) REFERENCES Users(school_id, id)` — see actor-exclusivity rule below |
| `actor_platform_user_id` | uuid | no | FK → `PlatformUsers.id`. Populated when a platform user acted on this school's data through an authorized, audited support workflow (see §B below and the Platform support access threat model subsection) — see actor-exclusivity rule below |
| `action` | text | yes | Stable action key, e.g. `student.created`, `fee_structure.updated`, `payment.voided` |
| `target_type` | text | yes | e.g. `Student`, `Payment`, `FeeStructure` |
| `target_id` | uuid | no | The affected row's id, where applicable |
| `context` | jsonb | no | Structured detail (before/after diffs, reason text). Must never contain the material listed in the "What must never appear in audit context" subsection |
| `occurred_at` | timestamptz | yes | Default `now()`. No `updated_at` — see §H |

**Composite foreign key.** `actor_user_id` is constrained by `(school_id, actor_user_id) REFERENCES Users(school_id, id)`, not a plain FK to `Users.id` — this prevents a `SchoolAuditLogs` row claiming `school_id = A` from naming an actor who belongs to school B, which source of truth §5.3 requires be prevented at the database level, not merely trusted to application code. The platform-actor relationship is a plain FK to `PlatformUsers.id` — no composite is needed or possible there, since `PlatformUsers` has no `school_id` to pin against; the fact that a platform user acted on *this* school's data is exactly what `school_id` on the audit row itself records.

**Actor exclusivity — exact semantics.** The rule is: **at most one of `actor_user_id` and `actor_platform_user_id` may be populated.** The valid combinations are:

| `actor_user_id` | `actor_platform_user_id` | Valid? |
|---|---|---|
| Present | NULL | Yes — a school user acted |
| NULL | Present | Yes — a platform user acted (e.g. authorized support access) |
| NULL | NULL | Yes — a system/automated event, no human actor |
| Present | Present | **No** — a single action has exactly one actor; it is never attributed to both a school user and a platform user simultaneously |

This must be enforced by a database `CHECK` constraint expressing exactly this table — not the looser "both nullable together" phrasing used in revision 2, which left the "both populated" row's prohibition merely implied rather than stated as the thing being forbidden. The same exact semantic applies wherever this document discusses audit actors, including the security section, decision register and change summary below.

**Immutability.** `SchoolAuditLogs` rows must never be updated or deleted after insertion, by any role including administrative ones used for day-to-day operation. This is a database-level requirement, not a convention to be honored by application code:

- The database role used by ordinary application traffic must be granted `INSERT` and `SELECT` on this table, and explicitly must **not** be granted `UPDATE` or `DELETE`.
- RLS policies, where applicable to reads, must likewise define no `UPDATE`/`DELETE` policy at all, so even a flawed policy expression cannot accidentally permit a write-after-insert.
- Any genuine correction need (e.g. a mis-recorded `context` payload) must be handled by inserting a new, linked correction row — never by mutating the original — preserving a complete history of what was actually recorded and when.

**How platform support writes this table — see §B below.** Because this table is school-owned and RLS-protected, and platform identity is not school-owned at all, the mechanism by which an authorized platform-support action inserts a row *here* (as opposed to in `PlatformAuditLogs`, which is platform-owned) needs its own explicit design. It is not a simple extension of ordinary school-user write access. See the "Platform support audit insertion" subsection under Security considerations.

Keys/indexes: PK `id`; the composite FK above; index `(school_id, occurred_at DESC)` for timeline queries; index `(school_id, target_type, target_id)` for "history of this record" queries.

RLS: school-owned, standard tenant policy for `SELECT`; no `UPDATE`/`DELETE` policy exists at all (not merely a restrictive one), per the immutability requirement above. Insert policy is addressed in §B below, since ordinary school-user insert and platform-support insert are not the same path.

---

## 14. `PlatformAuditLogs`

Append-only, same immutability requirements as `SchoolAuditLogs` (no `UPDATE`/`DELETE` grant or policy, ever).

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `actor_platform_user_id` | uuid | no | FK → `PlatformUsers.id`; null only for genuinely systemic/automated platform events |
| `action` | text | yes | e.g. `school.approved`, `school.suspended`, `platform_user.role_assigned`, `school_records.accessed` |
| `target_type` | text | yes | e.g. `School`, `PlatformUser` |
| `target_id` | uuid | no | |
| `affected_school_id` | uuid | no | FK → `Schools.id`. Set whenever the action concerns a specific school (approvals, suspensions, authorized support access to that school's records); null for purely platform-internal actions |
| `context` | jsonb | no | Subject to the same "never store" restrictions as `SchoolAuditLogs.context` |
| `occurred_at` | timestamptz | yes | Default `now()`. No `updated_at` — see §H |

**Dual recording of platform support access.** When a platform user performs an authorized action that touches a specific school's records — most notably platform support accessing a school's sensitive data — the action must produce **two** audit entries, not one:

1. A `PlatformAuditLogs` row (`actor_platform_user_id` = the platform user, `affected_school_id` = the school, `action` describing the access).
2. A `SchoolAuditLogs` row in that same school (`actor_platform_user_id` = the platform user, `actor_user_id` = null, `action` describing the same access from the school's point of view).

This gives the platform a complete record of what its staff did, and gives each school a complete record of everything that touched its data, including external access — neither log alone is sufficient for both audiences. **How** the second (school-owned, RLS-protected) row gets written without granting the platform application broad school-table access is specified in §B below — this is not a detail that can be waved past, since it is the exact point where an audit-completeness goal and a least-privilege goal could otherwise conflict.

Keys/indexes: PK `id`; index `(occurred_at DESC)`; partial index `(affected_school_id, occurred_at DESC) WHERE affected_school_id IS NOT NULL`, to answer "everything the platform has done touching school X."

---

## 15. Shared audit infrastructure (architectural note)

`SchoolAuditLogs` and `PlatformAuditLogs` are specified here because the identity/tenancy domain is the first domain being designed, and because platform support access to school data (§B) is an identity/tenancy-level concern. But audit logging itself is not an identity-domain feature — it is infrastructure the whole modular monolith depends on. Every domain named in source of truth §6 that performs a sensitive action needs to write audit events: student records, fee structures, payments, receipts, financial adjustments, data exports, and others not yet specified.

The expected conceptual shape, to be designed in full when that shared package is built (source of truth §8.1 names a `packages/` structure where this would live — the exact package is not decided here):

```
Domain Service  →  Shared Audit Service  →  Appropriate Audit Log(s)
(e.g. Payments)     (one call site,          (SchoolAuditLogs and/or
                      not duplicated             PlatformAuditLogs,
                      per domain)                 chosen by context)
```

The shared audit service's job is to be the single place that knows how to write an audit row correctly — which table, which actor column, respecting the actor-exclusivity rule, and (for the platform-support case) the dual-write-with-transactional-guarantee behavior in §B — so that individual domain services (payments, fees, students, exports, …) call one well-defined interface instead of each re-implementing audit-row insertion and risking inconsistent enforcement of the rules this document establishes.

The service must preserve the distinction this document establishes between school-originated actions (ordinary school users acting within their own school) and platform-originated actions (platform users, whether acting on purely platform-internal data or, through the authorized support path, on a specific school's data) — that distinction is what makes the actor-exclusivity and dual-recording rules meaningful, and a shared service that blurred it would undermine the audit trail's value.

**Not designed here**: the shared audit service's interface, its package location, its relationship to the database-access layer, and how individual future domains (payments, exports, etc.) will call it. This note exists so that when `SchoolAuditLogs`/`PlatformAuditLogs` are eventually implemented, they are built with this wider reuse in mind rather than accidentally coupled to identity-domain specifics that would need to be undone later.

---

## Security considerations

This section consolidates the security-relevant requirements referenced throughout the entity list above. It documents requirements and constraints; it does not specify RLS SQL, specific service implementations, or specific architectural mechanisms where those require a separate decision — see "Not done in this revision" at the end of this section for what is explicitly deferred.

### Tenant isolation

Tenant isolation is enforced in layers, and no single layer is treated as sufficient on its own:

1. **Application-level scoping.** Every school-scoped request derives the active school from the authenticated user's trusted, server-side session/token — never from a client-supplied `school_id` in a body, query string, or header (source of truth §5.1).
2. **Composite foreign keys for cross-entity references.** Wherever a school-owned row references another school-owned row, the foreign key is composite — `(school_id, X) REFERENCES Table(school_id, id)` — so a row cannot reference a same-named id belonging to a different school even if application code has a bug. Applied to both sides of `UserRoles` (assigned user and assigning user) and to the school-user actor reference on `SchoolAuditLogs`.
3. **Row-Level Security**, detailed below, as a database-level backstop independent of application code correctness.

No UUID, foreign key, or application-level check is treated as a substitute for RLS. A bug in application code that forgets to filter by `school_id` must still fail to leak data, because the database itself refuses to return or accept rows outside the active tenant context.

### School and platform identity separation

`Users`/`Roles`/`Permissions` (school domain) and `PlatformUsers`/`PlatformRoles`/`PlatformPermissions` (platform domain) are entirely separate table families with no shared identity, no shared role vocabulary, and no shared permission catalogue. A school role must never imply platform access, and a platform role must never imply unrestricted school access (source of truth §4.1, §4.3). This separation is structural (separate tables, separate foreign keys), not just a naming convention.

### Role-based authorization and permission enforcement

Authorization is checked by permission, not by role name, even though roles are the unit administrators assign. A role is a named bundle of permissions (`RolePermissions`/`PlatformRolePermissions`); the application's authorization checks query "does this user's permission set include X," not "does this user have role Y." This keeps the permission catalogue (§12 items 6–7) as the real unit of access control, and role names as a human-facing grouping on top of it.

### Row-Level Security (RLS)

RLS is a required database-level safeguard, additional to — not a replacement for — application-level tenant scoping. Four distinct database access contexts must be documented and treated differently:

1. **School application context** — ordinary school-facing requests. Operates strictly tenant-scoped: the active `school_id` is established for the duration of a single database transaction and every RLS policy on school-owned tables checks against it.
2. **Platform application context** — ordinary platform-facing requests. Does **not** receive blanket access to all school data merely because it is the platform application. Most platform operations (managing `Schools` lifecycle, `PlatformUsers`, platform audit review) touch only platform-owned tables and never need school RLS context at all. Where a platform operation genuinely needs to read or write a specific school's data (authorized support access), it must do so through an explicit, narrow, audited path — see "Platform support access threat model" below, not by running with school RLS disabled or bypassed.
3. **Background worker context** — asynchronous jobs (imports, exports, and similar future work). Must establish the correct tenant context for whatever school's job it is processing, exactly as the school application context would, for the duration of that job's work. A worker must never operate with an ambient "all schools" context merely because it runs outside a user-initiated request.
4. **Migration/administrative context** — schema migrations and genuinely privileged maintenance operations. This is the only context permitted to bypass RLS, and only because it is not serving tenant-scoped application traffic at all. It must use a distinct database role from the one application traffic connects as, used only for migrations, never embedded in application runtime configuration.

**Fail-closed requirement.** If the active tenant context is missing or not established for a given database operation, RLS policies must deny access — return no rows / reject the write — rather than default to showing or accepting everything. A missing context is a bug, and the correct behavior for a bug here is "nothing is visible," never "everything is visible."

**Database role boundaries.** The database role that ordinary application traffic (school and platform contexts alike) connects as must:

- Not own the protected tables (ownership typically bypasses RLS in PostgreSQL by default).
- Not be a superuser.
- Have RLS enabled *and forced* (`FORCE ROW LEVEL SECURITY`) on every school-owned table, so that even this role's own queries are subject to policy, not merely queries from other roles.

A separate, more privileged role is used only for migrations and genuinely administrative maintenance, is never the role application servers connect as, and its use is itself an auditable, infrequent event, not routine traffic.

**Tenant context must not be a casual session variable.** PostgreSQL session-level settings (e.g. an arbitrary `SET` of a custom GUC) are not, by themselves, a secure privilege boundary — a pooled connection can carry a stale setting into a subsequent, unrelated request if context-setting and context-clearing are not handled with discipline. The mechanism actually chosen for carrying tenant context into RLS policies (a transaction-local setting via `SET LOCAL`, used strictly within a single transaction and never surviving past its commit/rollback, is the leading candidate, but this revision records the requirement, not the final implementation) must be:

- Scoped to a single transaction, not a connection or session, so it cannot leak across pooled-connection reuse.
- Set and cleared in one centralized place in the database-access layer, so application developers cannot casually open a transaction against a school-owned table without it.
- Verified, in tests, to behave correctly under connection pooling and under concurrent requests (source of truth §10.1 already requires this test coverage; it is restated here as a security requirement, not only a test-plan item).

### Platform support access threat model — RLS's limitation, and what must sit above it

This subsection exists because of a specific gap that must not be papered over: **RLS evaluates whatever tenant context the database transaction was given. It has no way to know, on its own, whether that context was correctly and legitimately established.** If the application layer makes a mistake — for instance, a platform-support code path establishes School B's tenant context when the authorized operation was actually scoped to School A — RLS will permit access to School B, because as far as the database is concerned, a valid tenant context was presented. RLS enforces "requests inside this transaction may only touch the tenant this transaction is scoped to"; it does not and cannot enforce "this transaction's tenant scope was itself chosen for a legitimate, authorized reason." That second guarantee has to come from the application layer, and specifically from a centralized, narrow mechanism — not from scattering tenant-context-setting calls through platform-support code paths and trusting each call site to get it right.

Six questions must be answered by that application-layer mechanism before any support-access implementation is built. None are answered with a specific mechanism here — each would require its own architectural decision, which this document does not make — but each is stated as a requirement the eventual design must satisfy:

1. **Which centralized service initiates platform support access?** There must be exactly one code path responsible for starting a platform-support session against a school's data — not an ability any platform-facing code can invoke ad hoc. (What that service is called, where it lives, and its exact interface are not decided here — this is a requirement that such a single choke point exist, not a design for it.)
2. **How is the requested school validated against the authenticated platform user's permissions?** Before that service ever establishes a tenant context, it must check that the authenticated platform user actually holds the relevant permission (§10's category 2 or 3) — and, if support access is ever scoped more finely than "any school" (e.g. assigned cases, regional limits), that the specific requested school is one this platform user is authorized to touch. This check happens in the application layer, using the platform permission model (`PlatformUserRoles`/`PlatformRolePermissions`), entirely independent of and prior to any database-level tenant-context establishment.
3. **How is access restricted to a specific school and specific permitted operations?** The tenant context established for a support session must be scoped to exactly the one school that was validated in step 2 — never a broader or different scope — and the operations permitted within that session must be limited to what the granted permission category allows (view-only for category 2, specific modifications for category 3), not implicitly widened to full access just because a session exists.
4. **How is access duration and expiration enforced?** A support-access session must not be indefinite. Source of truth §4.4 already requires that any impersonation/support-access feature be "explicit, time-limited and auditable" — this revision does not invent the specific expiration mechanism (a session timeout, a single-operation grant, a time-boxed window requiring re-authorization) but requires that whichever mechanism is chosen enforces a bound, checked by the centralized service from (1), not left to the support session simply running until someone remembers to end it.
5. **How is unauthorized tenant-context establishment prevented or detected?** Prevention is the centralized-service requirement in (1): if there is only one legitimate way to establish a school's tenant context for support purposes, there is only one place that can get it wrong, and that one place is where validation (2) and scoping (3) are enforced. Detection is the audit trail: every tenant-context establishment for support purposes should be observable after the fact (via the dual-recording requirement in §B/§14), so that an incorrect establishment — whether from a bug or from misuse — leaves a record that can be reviewed, even though the audit trail by itself does not *prevent* the incorrect access from having happened.
6. **How is database access restricted to the approved support operation?** Once a support session's tenant context is established, RLS confines it to that one school's rows, as described above — but RLS alone does not know which *operations* (read vs. write, which tables) were actually approved. The database role used for support-session traffic should therefore also be scoped as narrowly as the approved operation allows (e.g. a read-only grant for category-2 "view" access, as distinct from whatever grant category-3 "modify" access would require) — not the same broad read/write grant used for ordinary tenant-scoped application traffic in general, so that even a correctly-established tenant context cannot be used to perform an operation beyond what was actually authorized.

**What this does not claim.** RLS does not independently verify that a platform user held the right permission, and it does not independently verify that a support session was legitimately opened. RLS enforces tenant boundaries given a context; the application is entirely responsible for making sure the context it hands to RLS was itself authorized. Conflating these two is the specific mistake this subsection exists to prevent.

### Platform support audit insertion — writing to a school-owned, RLS-protected table

§14 requires that authorized platform support access produce both a `PlatformAuditLogs` row and a `SchoolAuditLogs` row. Because `SchoolAuditLogs` is school-owned and RLS-protected, and the platform application must not receive unrestricted write access to school-owned tables (consistent with the threat model above), this insertion needs an explicit mechanism, not an assumption that "the platform app can just write there too." Requirements for that mechanism:

- **No unrestricted `SchoolAuditLogs` write grant for the platform application.** The platform application's ordinary database role must not be able to insert into every school's `SchoolAuditLogs` at will. Whatever grants or RLS insert-policy exist for this path must be scoped to the support mechanism specifically, not a general platform-to-school write capability.
- **Insertion is restricted to the one school the authorized support operation concerns.** The same centralized service and validated/scoped tenant context from the threat-model subsection above is what makes this insertion safe: the audit row can only be written into the school whose tenant context the support session actually, legitimately established — there is no separate, broader path for writing arbitrary schools' audit logs.
- **The mechanism does not grant unrestricted access to other school-owned tables.** Whatever permits this one insert (a narrowly-scoped RLS insert policy keyed to the active support-session context, a dedicated privileged function, or another mechanism — the specific implementation is not decided here) must not, as a side effect, open up read/write access to `Users`, `UserRoles`, `Students`, or any other school-owned table beyond what the support operation's own approved scope (threat-model point 6, above) already covers.
- **Insertion does not depend on an ordinary school user's identity.** The row's `actor_platform_user_id` is populated and `actor_user_id` is left null (per the actor-exclusivity rule in §13) — the mechanism must not, for instance, borrow or impersonate some school user's identity as a workaround for writing into a school-scoped table.
- **Both audit rows are written transactionally.** The `PlatformAuditLogs` insert and the `SchoolAuditLogs` insert for the same support action must succeed or fail together. If either insertion fails, the entire support-access operation must not be treated as having completed, and no partial audit trail (one row written, the other missing) may be left behind — the operation either produces both rows or is rolled back entirely, consistent with source of truth §6.7's general requirement that financially- and security-sensitive operations use explicit transactions, applied here to audit integrity specifically.

**Not decided here**: the exact database mechanism (a security-definer function, a narrowly scoped RLS insert policy parameterized by the active support session, or something else) that performs the cross-boundary insert. This is implementation work for when RLS policies and the support-access service are actually built, deferred along with the rest of the RLS SQL per source of truth §15 and this task's restrictions.

### Platform identity authentication vs. platform permission authorization vs. database-level access restriction

Three distinct layers, documented separately so they are not conflated:

- *Platform identity authentication* answers "is this a real, currently-active platform user, and have they proven it" — handled by `PlatformUsers`/credential verification, entirely independent of any school.
- *Platform permission authorization* answers "does this authenticated platform user hold the specific permission this action requires" — e.g. holding the category-2 "view individual school's sensitive records" permission for a specific support action, checked against `PlatformUserRoles`/`PlatformRolePermissions`. This is also where threat-model question 2 (above) is answered.
- *Database-level access restriction* answers "even granting that the application layer approved this action, does the database itself permit this specific query to touch this specific school's rows" — the RLS/tenant-context layer, which does not know or care about the application's permission model and enforces tenant boundaries independently of it, given whatever context it was handed.

A request must pass all three, and — per the threat-model subsection above — passing the third layer is not evidence that the first two were correctly satisfied; it only means the context presented to the database was internally consistent with *some* school. The application is solely responsible for ensuring that context was the right one.

### Composite foreign keys (summary)

Applied in this specification to: `UserRoles.(school_id, user_id)`, `UserRoles.(school_id, assigned_by_user_id)`, and `SchoolAuditLogs.(school_id, actor_user_id)` — each referencing `Users(school_id, id)`. Wherever Prisma's schema syntax cannot express a composite foreign key or a `CHECK` constraint directly, the requirement is documented here for a **custom SQL migration** written alongside the generated Prisma migration, not silently dropped because the ORM makes it inconvenient.

### Audit integrity (summary)

Covered in detail under `SchoolAuditLogs` (§13) and `PlatformAuditLogs` (§14) above: actor-reference composite FKs, the exact actor-exclusivity `CHECK` semantics (§13's table), append-only enforcement via role grants (no `UPDATE`/`DELETE`) and absent RLS write policies, and the transactional dual-recording and restricted-insertion requirements for platform-to-school support access (§B subsection above). See also "What must never appear in audit context," below, for `context` restrictions.

### Privileged database access (summary)

Covered under "Database role boundaries" above and the Platform support access threat model: a non-superuser, non-owning application role with forced RLS; a separate migration/administrative role used only for schema changes and genuine maintenance; and, for the specific case of platform support access to school data, a narrower, operation-scoped grant distinct from either of those, established only through the centralized, validated mechanism described above.

### What must never appear in audit context

Neither `SchoolAuditLogs.context` nor `PlatformAuditLogs.context` may contain:

- Plaintext passwords, password hashes, or any password-reset token.
- Session tokens, API keys, or other bearer credentials.
- Full payment card numbers or other sensitive payment-instrument details (once any payment-gateway integration exists — not applicable to the current cash-only scope, but the rule is recorded now so it is not forgotten later).
- Any personal or financial data beyond what is needed to describe *that the action happened* and give it enough context to be useful (an amount and a reason for a fee adjustment, for instance, is appropriate; a full unrelated financial history embedded in one log row's context is not).

This mirrors source of truth §5.4's general logging restriction, applied specifically to the audit-log `context` columns.

**Not done in this revision**: the actual RLS policy SQL; the specific mechanism for setting transaction-local tenant context; the specific database roles/grants; the centralized platform-support-access service's interface, implementation, and expiration mechanism; and the specific cross-boundary audit-insertion mechanism. All of these are implementation and/or further-architecture work, explicitly deferred until after this specification — including the threat-model requirements above — is reviewed and approved.

---

## F. Field-level integrity requirements

| Field | Requirement | Enforcement level |
|---|---|---|
| `SchoolSettings.academic_year_start_month` | Must be between 1 and 12 when populated | **Both.** A `CHECK (academic_year_start_month BETWEEN 1 AND 12)` constraint is cheap, unambiguous, and protects against any write path (including a future one not yet built) bypassing application validation; application-level validation (via Zod) should also reject out-of-range input before it ever reaches the database, so the user gets an immediate, well-formed error instead of a raw constraint violation. |
| `Schools.country_code` | Must be a valid ISO 3166-1 alpha-2 code | **Application level**, primarily. A fixed, known-good list of ~250 codes is exactly the kind of validation a Zod enum/lookup handles well and keeps current without a migration. A database `CHECK` against a hardcoded list is not recommended — it would need a migration every time the reference list changed, which is unnecessary churn for data that doesn't change. (A lightweight `CHAR(2)` + uppercase-letters-only database check, if desired, is a reasonable low-cost backstop, but the actual "is this a real country code" validation belongs in the application.) |
| `SchoolSettings.currency_code` | Must be a valid ISO 4217 code | **Application level**, same reasoning as `country_code` above. |
| `Schools.slug` | Must follow a consistent normalized lowercase format | **Both.** Application-level normalization (lowercase, restricted character set, e.g. `^[a-z0-9-]+$`) should happen at the point a slug is generated or submitted, so a school is never created with a mixed-case or otherwise non-conforming slug in the first place. A database `CHECK` constraint mirroring that same pattern is also worth adding as a backstop, since `slug` is used for tenant resolution at login (§3) if that approach is adopted, and an inconsistently-formatted slug there would be a security-relevant bug, not just a cosmetic one. |
| `Schools.status_changed_at` | Must be updated whenever `status` changes | **Application level.** This is a same-transaction, multi-column update (`status`, `status_reason`, `status_changed_at`, `status_changed_by_platform_user_id` together — see §1's Lifecycle note), which is a property of *how the update is performed*, not a property a single-column database constraint can express well. The recommended enforcement point is the one centralized service responsible for school lifecycle transitions (analogous in spirit to the centralized support-access service in the threat-model subsection — a single choke point for a sensitive multi-field update, rather than ordinary row updates being allowed to touch `status` directly). A database trigger that rejects a bare `status` change without an accompanying `status_changed_at` bump is a possible additional backstop, but is not required if the centralized-service approach is adopted; this is noted as an option, not specified as a requirement, since it would need its own review. |

General principle applied above, consistent with source of truth §3.6: database constraints are added where they protect against *any* write path getting it wrong (including future, not-yet-imagined code), while validation against external reference lists or multi-field transactional invariants is kept at the application level, where it's cheaper to maintain and where the richer context (a Zod schema, a dedicated service) naturally belongs.

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| School roles are global and fixed in v1 (no custom roles) | `Roles` has no `school_id`; exactly five seeded rows | **Confirmed** (revision 2) | Simplifies `Roles`/`RolePermissions`, removes per-school role-management feature from v1 scope |
| Custom school roles as a future extension | Possible later, not designed now | Recommendation (not approved) | None until revisited |
| `UserRoles` and `SchoolAuditLogs` actor references use composite FKs | `(school_id, x) REFERENCES Users(school_id, id)` on both `UserRoles` columns and `SchoolAuditLogs.actor_user_id` | **Confirmed** (revision 2) | Requires custom SQL migration (Prisma cannot express composite FKs natively); prevents cross-school actor references at the database level |
| Audit actor exclusivity — exact semantics | At most one of `actor_user_id`/`actor_platform_user_id` populated; both-null valid (system event); both-populated invalid (see §13's table) | **Confirmed, wording corrected** (revision 3) | Requires a custom SQL `CHECK` migration matching this exact table, not the looser "both nullable together" phrasing used in revision 2 |
| Audit logs are append-only | No `UPDATE`/`DELETE` grants or RLS policies on audit tables | **Confirmed** (revision 2) | Enforced at database-role and RLS-policy level, not application convention |
| Platform support access to a school is dual-recorded, transactionally | One `PlatformAuditLogs` row + one `SchoolAuditLogs` row per authorized access, written in one transaction; neither row persists if the other fails | **Confirmed requirement; insertion mechanism unresolved** (revision 3) | See new unresolved item below — the specific cross-boundary insert mechanism is not decided |
| RLS does not verify platform-access authorization on its own | Application layer (centralized service, permission check, scoping, expiration) must establish tenant context correctly *before* RLS ever evaluates it | **Confirmed as a documented limitation/requirement** (revision 3) | Blocks nothing structural now; is a firm design constraint the eventual support-access service must satisfy |
| Platform permission catalogue separates aggregate view / sensitive-record view / modification | Three required categories, exact keys pending | **Confirmed requirement, catalogue itself pending** | Blocks nothing structural now; blocks populating `PlatformPermissions` until the full catalogue is signed off |
| `Users` authentication lifecycle: provisioned-not-activated requires a non-null email | An `INVITED` account must have `email` set if email/password auth is adopted | **Recommendation, contingent on §12 item 2** (revision 3) | Does not resolve item 2; only specifies the shape *if* email/password is chosen |
| School registration: self-service vs. platform-provisioned | Two approaches documented, neither chosen | **Unresolved** — see §12 item 1 | Affects `Schools.status` default and whether a public registration endpoint exists |
| v1 authentication method is email + password | Proposed default | **Recommendation, not confirmed** — see §12 item 2 | Affects whether `Users.email` nullability or any alternate-identity column is ever needed |
| Tenant resolution at login | Three approaches documented (school-specific URL, school code at login, other mechanism), none chosen | **Unresolved** — see §12 item 3 | Affects login route design and account-enumeration risk handling |
| Currency configurability | `SchoolSettings.currency_code` column exists either way; configurability itself undecided | **Unresolved** — see §12 item 4 | Affects whether a school-facing currency setting is ever exposed |
| Timezone configurability | `SchoolSettings.timezone` column exists either way; configurability itself undecided | **Unresolved** — see §12 item 5 | Affects due-date and reporting-boundary calculations later |
| Final school permission catalogue | Not invented in this document | **Unresolved** — see §12 item 6 | Blocks populating `Permissions` |
| Final platform permission catalogue | Three required categories specified; full catalogue not invented | **Unresolved** — see §12 item 7 | Blocks populating `PlatformPermissions` |
| Platform custom roles | Not supported now; whether ever supported is open | **Unresolved** — see §12 item 8 | No structural impact now; affects `PlatformRoles` design only if revisited |
| Platform support-access approval/time-limiting workflow | Must be explicit, scoped, audited, time-limited (confirmed principle, expanded threat model); exact workflow and expiration mechanism not designed | **Unresolved** — see §12 item 9 | Affects how the centralized support-access service and the dual-audit-recording trigger are actually implemented |
| Cross-boundary audit insertion mechanism (platform support → `SchoolAuditLogs`) | Requirements specified (no unrestricted grant, scoped to the one authorized school, transactional, no identity-borrowing); specific database mechanism not chosen | **Unresolved — new item, see §12 item 10** (revision 3) | Blocks writing the RLS insert policy / privileged function for this specific path until decided |

---

## 12. Decisions that remain unresolved — requires product-owner approval

These require an explicit decision from the product owner before the affected area is implemented. None are resolved by this document, and none should be inferred from the schema's current shape.

1. **School registration**: can schools self-register (with or without a platform approval step), or must every school be created directly by a platform administrator? Affects `Schools.status` defaults and whether a public registration surface exists at all.
2. **Authentication method**: do school users authenticate exclusively via email and password in v1, or is another/additional method needed from the start? Affects `Users` column design, the authentication-lifecycle recommendation in §3, and the services built around it.
3. **Login-time tenant resolution**: how does the login flow determine which school an email belongs to, given email is unique only within a school? One of: school-specific login URLs, a school identifier entered at login, or another explicitly documented mechanism.
4. **Currency configurability**: is currency fixed to GHS platform-wide in v1, or configurable per school via `SchoolSettings.currency_code`?
5. **Timezone configurability**: does every school default to and remain on `Africa/Accra`, or is `SchoolSettings.timezone` configurable per school in v1?
6. **Final school permission catalogue**: the complete set of `Permissions.key` values and which of the five roles get which by default.
7. **Final platform permission catalogue**: the complete set of `PlatformPermissions.key` values, beyond the three required category distinctions already specified in §10.
8. **Platform custom roles**: will platform roles ever extend beyond the three seeded rows, or are `PLATFORM_SUPERADMIN`/`PLATFORM_ADMIN`/`PLATFORM_SUPPORT` permanently fixed?
9. **Platform support-access workflow**: the exact process by which a platform support action against a specific school's records is requested, approved, time-limited, and automatically expired, including the specific design of the centralized service required by the threat-model subsection above — the principles (explicit, scoped, audited, dual-recorded, fail-closed, least-privilege) are confirmed; the workflow and service mechanics are not designed.
10. **Cross-boundary audit insertion mechanism** *(new in revision 3)*: the specific database-level mechanism (security-definer function, support-session-scoped RLS insert policy, or another approach) by which an authorized platform-support operation writes its `SchoolAuditLogs` row without the platform application receiving any broader write access to school-owned tables. The requirements that mechanism must satisfy are specified in the "Platform support audit insertion" subsection above; the mechanism itself is not chosen.

Recommendations stated elsewhere in this document (e.g. email+password as the proposed v1 authentication default, or the account-provisioning lifecycle in §3 that assumes it) remain recommendations until the product owner confirms them here. They are not to be treated as approved requirements merely for having been written down with supporting rationale.

---

## Change summary (revision 2 → revision 3)

**What changed:**

- **RLS/platform-support threat model.** Added a new "Platform support access threat model" subsection explaining, with a concrete example (tenant context mistakenly established for the wrong school), that RLS enforces tenant boundaries given a context but cannot verify that the context itself was legitimately established. Specified six requirements the eventual support-access mechanism must satisfy: a single centralized initiating service, validation of the requested school against the platform user's actual permissions, scoping to one school and permitted-operation set, enforced duration/expiration, prevention-via-centralization plus detection-via-audit for unauthorized context establishment, and database-access restriction matched to the approved operation (not a blanket grant). Explicitly stated what RLS does *not* claim to verify.
- **Platform support audit insertion.** Added a new subsection specifying the requirements for how an authorized support action writes into school-owned, RLS-protected `SchoolAuditLogs`: no unrestricted platform-to-school write grant, insertion scoped to the one authorized school, no incidental access to other school-owned tables, no borrowing a school user's identity, and a hard transactional requirement — both audit rows succeed or neither is left behind.
- **`Users` authentication lifecycle.** Replaced the single "provisioned but not activated" explanation with three explicitly distinguished account states (no identifier at all / provisioned-not-activated / active-and-authenticating), a worked five-step invitation lifecycle contingent on email/password being adopted, and an explicit requirement that an `INVITED` account must have a non-null email if that method is adopted — stated as a recommendation, not as resolving §12 item 2.
- **Audit actor exclusivity wording.** Replaced "both nullable together" with the exact four-row validity table (present/null, null/present, null/null all valid; present/present invalid) in §13, and propagated this exact semantic consistently into the security section, decision register and this change summary, rather than leaving the strict table only in one place.
- **ER diagram corrections**: added `status_changed_by_platform_user_id` to the `SCHOOLS` entity box; changed `occurred_at` on both audit-log entity boxes from `text` to `timestamptz`; clarified nullable/composite annotations on audit actor fields and on `UserRoles`; confirmed no edge implies school-owned `Roles`; clarified the `PlatformUsers → Schools` relationship as specifically the status-changing relationship (not a generic association).
- **Field-level integrity requirements.** Added a new §F table covering `academic_year_start_month` (1–12, both levels), `country_code` and `currency_code` (application-level, against ISO reference lists), `Schools.slug` normalization (both levels, with a security-relevant rationale tied to login tenant-resolution), and `status_changed_at` (application-level, enforced by a centralized lifecycle-transition service rather than a single-column constraint).
- **Shared audit infrastructure note.** Added §15 explaining that `SchoolAuditLogs`/`PlatformAuditLogs` are infrastructure for the whole modular monolith, not identity-specific, sketching the `Domain Service → Shared Audit Service → Audit Log(s)` conceptual shape without designing the service itself.
- Updated the decision register with three new/changed rows (audit-actor-exclusivity wording correction, the RLS-limitation documentation, the authentication-lifecycle recommendation) and one new unresolved item (cross-boundary audit insertion mechanism).
- Added §12 item 10 (cross-boundary audit insertion mechanism) to the unresolved-decisions list, bringing it to ten items; items 1–9 are unchanged in substance from revision 2.

**Why it changed**: revision 2 asserted that RLS, composite FKs and audit dual-recording together closed the tenant-isolation and audit-integrity gaps, but left an actual gap between "RLS enforces a context" and "the context was authorized to be what it is" — exactly the kind of gap that matters for a feature (platform support access) explicitly flagged in the source of truth as needing to be "explicit, time-limited and auditable." Writing the dual-recording requirement without specifying how the school-owned half of it gets written also left an unexamined tension between audit completeness and least-privilege database access. The audit-actor wording and the `Users` lifecycle explanation were corrected because ambiguous natural-language renderings of an exact boolean/exclusivity rule are exactly the kind of thing that drifts during implementation if not pinned down once, precisely.

**What remains unresolved**: the ten items in §12 (items 1–9 unchanged from revision 2 in substance; item 10 newly added). None of this revision's corrections resolve any of them — they are threat-model clarifications, wording precision, and a new explicitly-flagged mechanism decision, not product-owner judgment calls.

**What must happen before Prisma implementation:**

1. Product-owner review and sign-off on this revision, in particular the newly expanded threat-model requirements (support-access service must exist as a single centralized choke point; audit insertion must not grant broader school-table access) and the corrected actor-exclusivity semantics.
2. Resolution of at least enough of §12 to unblock Stage 1 (source of truth §11) — items 1–3 remain the most implementation-blocking for the core schema and login flow; item 9 (support-access workflow) and item 10 (audit insertion mechanism) must be resolved before any platform-support feature work begins, though they do not block the base identity/tenancy schema itself.
3. Only after that: generate the first Prisma schema and the accompanying custom SQL migrations for composite foreign keys, the actor-exclusivity `CHECK` constraint (matching §13's exact table), RLS policies (including `FORCE ROW LEVEL SECURITY` and the fail-closed behavior), the database role/grant setup, and — once item 10 is resolved — the specific cross-boundary audit-insertion mechanism. None of these are produced in this document, per its own restrictions and source of truth §15.

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o| SCHOOL_SETTINGS : has
    SCHOOLS ||--o{ USERS : employs
    SCHOOLS ||--o{ SCHOOL_AUDIT_LOGS : scopes
    SCHOOLS ||--o{ PLATFORM_AUDIT_LOGS : "is affected_school of"

    USERS ||--o{ USER_ROLES : "holds (assigned user, composite FK with school_id)"
    USERS ||--o{ USER_ROLES : "may grant (assigning user, composite FK with school_id)"
    ROLES ||--o{ USER_ROLES : "assigned via (global role, no school_id)"
    ROLES ||--o{ ROLE_PERMISSIONS : grants
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "granted via"

    PLATFORM_USERS ||--o{ PLATFORM_USER_ROLES : has
    PLATFORM_ROLES ||--o{ PLATFORM_USER_ROLES : "assigned via"
    PLATFORM_ROLES ||--o{ PLATFORM_ROLE_PERMISSIONS : grants
    PLATFORM_PERMISSIONS ||--o{ PLATFORM_ROLE_PERMISSIONS : "granted via"

    USERS ||--o{ SCHOOL_AUDIT_LOGS : "may act as (same-school only, composite FK, nullable, mutually exclusive with platform actor)"
    PLATFORM_USERS ||--o{ SCHOOL_AUDIT_LOGS : "may act as (authorized support access only, nullable, mutually exclusive with user actor)"
    PLATFORM_USERS ||--o{ PLATFORM_AUDIT_LOGS : "acts as (nullable - null means system event)"
    PLATFORM_USERS ||--o{ SCHOOLS : "changes status of (status_changed_by_platform_user_id, nullable)"

    SCHOOLS {
        uuid id PK
        text name
        text slug UK "normalized lowercase"
        enum status
        text status_reason
        timestamptz status_changed_at
        uuid status_changed_by_platform_user_id FK "nullable"
        text country_code
    }
    SCHOOL_SETTINGS {
        uuid id PK
        uuid school_id FK "unique"
        text currency_code
        text timezone
    }
    USERS {
        uuid id PK
        uuid school_id FK
        text email "nullable, unique per school when present"
        text password_hash "nullable"
        enum status
    }
    ROLES {
        uuid id PK
        text name UK "global only - no school_id in v1"
    }
    PERMISSIONS {
        uuid id PK
        text key UK
    }
    USER_ROLES {
        uuid school_id FK
        uuid user_id FK "composite with school_id"
        uuid role_id FK
        uuid assigned_by_user_id FK "composite with school_id, nullable"
    }
    ROLE_PERMISSIONS {
        uuid role_id FK
        uuid permission_id FK
    }
    PLATFORM_USERS {
        uuid id PK
        text email UK
        text password_hash
        enum status
    }
    PLATFORM_ROLES {
        uuid id PK
        text name UK
    }
    PLATFORM_PERMISSIONS {
        uuid id PK
        text key UK
    }
    PLATFORM_USER_ROLES {
        uuid platform_user_id FK
        uuid platform_role_id FK
    }
    PLATFORM_ROLE_PERMISSIONS {
        uuid platform_role_id FK
        uuid platform_permission_id FK
    }
    SCHOOL_AUDIT_LOGS {
        uuid id PK
        uuid school_id FK
        uuid actor_user_id FK "composite with school_id, nullable, mutually exclusive with actor_platform_user_id"
        uuid actor_platform_user_id FK "nullable, mutually exclusive with actor_user_id"
        text action
        timestamptz occurred_at "no updated_at - immutable"
    }
    PLATFORM_AUDIT_LOGS {
        uuid id PK
        uuid actor_platform_user_id FK "nullable - null means system event"
        uuid affected_school_id FK "nullable"
        text action
        timestamptz occurred_at "no updated_at - immutable"
    }
```

Notes on the diagram, matching the corrections in §E of the review task:

- `SCHOOLS` now shows `status_changed_by_platform_user_id`, previously present in the entity table but omitted from the diagram box.
- Both audit-log entity boxes now show `occurred_at` as `timestamptz`, not `text`.
- Nullable audit-actor fields on `SCHOOL_AUDIT_LOGS` and `PLATFORM_AUDIT_LOGS` are annotated with their exact mutual-exclusivity relationship, matching §13's table rather than looser prior wording.
- `USER_ROLES`'s two composite-FK columns (`user_id`, `assigned_by_user_id`) are both annotated as composite with `school_id`.
- `ROLES` has no relationship edge to `SCHOOLS` and is annotated "global only — no school_id in v1," so the diagram does not imply school-owned or custom roles.
- The `PLATFORM_USERS → SCHOOLS` edge is labeled specifically as the status-changing relationship (`status_changed_by_platform_user_id`), not a generic or unexplained association — this is the only relationship `PlatformUsers` has directly to `Schools` in this specification; platform access to a *school's own* data (as opposed to the `Schools` row itself) goes through the `SCHOOL_AUDIT_LOGS` support-access path instead, shown as a separate edge.
