# Identity & tenancy domain model — entity specification (for review)

Status: **Proposed — revised, pending review.** This is the planning task called out in [SOURCE_OF_TRUTH.md §15](./SOURCE_OF_TRUTH.md#15-immediate-next-planning-task). Nothing here is implemented. No Prisma schema, SQL migration, authentication code, API route or frontend component should be generated from this document until it has been reviewed and the open decisions in §12 are resolved by the product owner.

This is revision 2. Revision 1 raised several modeling questions as open; this revision closes some of them with explicit corrections (noted in the change summary at the end) and keeps the remainder genuinely open rather than resolving them by implication.

Scope: `Schools`, `SchoolSettings`, `Users`, `Roles`, `Permissions`, `UserRoles`, `RolePermissions`, `PlatformUsers`, `PlatformRoles`, `PlatformPermissions`, `PlatformUserRoles`, `PlatformRolePermissions`, `SchoolAuditLogs`, `PlatformAuditLogs`.

Conventions used below:

- All primary keys are UUID (`id uuid default gen_random_uuid()`), generated database-side — avoids sequential IDs leaking tenant cardinality across schools.
- Mutable entities carry `created_at timestamptz not null default now()` and `updated_at timestamptz not null default now()`. Immutable audit entities use `occurred_at` only — see §8 (Timestamp conventions) for the full rationale; this is not repeated per entity below.
- "School-owned" tables carry `school_id` and are protected by Row-Level Security (RLS). Platform tables are never school-owned and are not subject to school RLS policies — platform identity must not depend on a school record (source of truth §4.1).
- All database field names use `snake_case`. Entity/table names in prose use `PascalCase` to match the source of truth's existing convention; the eventual Prisma model names and `@@map`-ed table names should follow whatever casing convention the rest of the schema settles on, not decided here.

---

## 1. `Schools`

The tenant root. Not itself row-level secured by a `school_id` — it *is* the scope that RLS policies key on.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Display name |
| `slug` | text | yes | Unique, URL-safe. Candidate mechanism for tenant resolution at login — see §B / §12 item 3 |
| `status` | enum `school_status` | yes | `PENDING_APPROVAL`, `ACTIVE`, `SUSPENDED`, `DEACTIVATED`. Default value depends on the unresolved registration-workflow decision (§12 item 1) — do not hardcode a default until that is settled |
| `status_reason` | text | no | Why the school is in its current status (e.g. suspension reason) |
| `status_changed_at` | timestamptz | no | |
| `status_changed_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | no | Who changed lifecycle status |
| `country_code` | text (ISO 3166-1 alpha-2) | yes | Needed before currency/timezone defaults can be set — see §12 items 4–5 |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; unique `slug`; index on `status` (platform dashboards filter by status).

**Lifecycle and deletion.** Status transitions (`PENDING_APPROVAL` → `ACTIVE` → `SUSPENDED` → `DEACTIVATED`, and any reactivation path back to `ACTIVE`) are not free-form: each transition must be recorded as both a change to `status`/`status_reason`/`status_changed_at`/`status_changed_by_platform_user_id` *and* a corresponding `PlatformAuditLogs` entry (§G). `Schools` rows are never hard-deleted. A school that stops operating is moved to `DEACTIVATED`, not removed — deleting the row would cascade into financial and historical records that must be retained regardless of whether the school is still active. If a true deletion capability is ever needed (e.g. for a school created in error, with no real data), it must be a separate, explicitly scoped operation reviewed on its own, not a side effect of the ordinary lifecycle.

**School registration — unresolved, see §12 item 1.** Two possible approaches are documented, neither implemented:

- *Platform-provisioned*: a platform administrator creates the `Schools` row directly, already `ACTIVE` or `PENDING_APPROVAL` pending a platform-side approval step. No school self-service entry point exists.
- *Self-registration with approval*: a prospective school submits a registration request (through a mechanism not yet designed), landing in `PENDING_APPROVAL`, and a platform administrator with the appropriate permission approves or rejects it.

Which of these (or a hybrid) is adopted changes the default `status` value, whether a public registration endpoint exists at all, and what `status_reason` values are meaningful. None of this is decided here.

RLS: platform roles with the relevant permission may write to `Schools`; school users may read only their own school's row via a policy keyed on the session's `school_id` claim, established per §D.

---

## 2. `SchoolSettings`

One-to-one with `Schools`. Kept separate from `Schools` so school-configurable preferences can grow without widening the core tenant table.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`, unique) | yes | One row per school |
| `currency_code` | text (ISO 4217) | yes | Whether this is school-configurable or fixed platform-wide to `GHS` in v1 is unresolved — see §12 item 4. The column exists either way; what varies is whether the application ever lets a school change it |
| `timezone` | text (IANA tz) | yes | Whether this is school-configurable or fixed to `Africa/Accra` in v1 is unresolved — see §12 item 5 |
| `academic_year_start_month` | smallint | no | Belongs to the academic domain conceptually, but is a school-level setting, so is placed here rather than left unhomed until that domain is specified |
| `receipt_number_prefix` | text | no | Feeds the Stage 6 receipt-numbering design, which is itself unresolved per the source of truth's existing unresolved-decisions table (per-school/per-year/per-calendar-year numbering). This column only reserves a place for a per-school prefix if that design needs one — it does not imply a numbering scheme |

Keys/indexes: PK `id`; unique `school_id`.

RLS: school-owned; row visible/writable only to users whose session `school_id` matches, per §D.

---

## 3. `Users` (school identity domain)

### Person record vs. authentication identity

A `Users` row is an **authentication identity**, not a person record. It exists only when a specific individual needs to sign in to the school application. Many people associated with a school — most notably students, and in a later phase most guardians — will have no `Users` row at all, because signing in is not something their role requires in v1.

The `Students` entity (person/people domain) is explicitly **out of scope for this specification**. It will be defined when the student domain is specified (source of truth §6.3) and may optionally reference a `Users.id` on the rare occasion a student-facing login is provisioned — that linkage is designed later, alongside `Students` itself, not here. Nothing in this document should be read as defining how `Students` works.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Tenant owner |
| `email` | text | no — see note below | Nullable only insofar as the final authentication design explicitly supports a non-email identity (e.g. a platform-provisioned account activated by a platform administrator before the person sets their own email). It is **not** nullable because students might use this table — they don't; see above. Do not treat this nullability as license to add phone-based or other alternate authentication without separate approval (§12 item 2) |
| `password_hash` | text | no | Argon2id. Null only for an account that has been provisioned but not yet activated (no password set yet) |
| `full_name` | text | yes | |
| `status` | enum `user_status` | yes | `ACTIVE`, `INVITED`, `SUSPENDED`, `DEACTIVATED` |
| `last_login_at` | timestamptz | no | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` — required so that school-owned child tables (`UserRoles`, etc.) can express composite foreign keys back to `Users` that pin both the row *and* its school, per §5.3 of the source of truth and the strengthened audit-log design in §C below; unique partial index `(school_id, email) WHERE email IS NOT NULL`.

### B. Authentication design notes (v1 proposal, not yet approved)

- **Method**: email and password is the proposed default authentication method for v1. This is a **recommendation**, not a confirmed decision — see §12 item 2.
- **Hashing**: passwords must be hashed with Argon2id. Plaintext password storage is never acceptable, in any environment, including development and testing.
- **Service boundary**: authentication (verifying credentials, issuing a session) and account provisioning (creating a `Users` row, setting an initial password or invite flow) must be handled through dedicated server-side services, not through generic CRUD endpoints or direct row writes. This keeps hashing, rate limiting and tenant-resolution logic (next point) in one reviewable place rather than duplicated at call sites.
- **Tenant resolution at login — unresolved, see §12 item 3.** Because `email` is unique only *within* a school (`(school_id, email)`, not globally), the login flow needs a way to determine which school's `Users` row an email belongs to before — or as part of — verifying the password. Three approaches are documented, none chosen:
  1. **School-specific login URLs** (e.g. a subdomain or path segment derived from `Schools.slug`): the school is resolved from the URL before the login form is even submitted.
  2. **School identifier entered at login**: the user supplies a school code/slug alongside email and password on a single shared login page.
  3. **Another explicit mechanism** — e.g. a first step that looks up which school(s) an email appears in and disambiguates if more than one, though this risks leaking whether an email exists at a given school and would need care.
  This decision affects routing, the login form's shape, and how account-enumeration risk is managed, so it must be made explicitly rather than assumed during implementation.
- **No phone authentication in v1** without a separate, explicit approval — not merely because email was the first idea discussed, but because phone-based auth (OTP delivery, verification flow, carrier/cost considerations) is a distinct feature with its own design questions.

RLS: school-owned; standard tenant policy — readable/writable only within the matching `school_id` context (§D). Writes to `password_hash` must go through the authentication/provisioning service referenced above, never a generic update path.

---

## 4. `Roles` (school identity domain)

**Correction from the prior revision**: school roles are global, predefined, and fixed for v1. There is no per-school custom role and no nullable `school_id` on this table. This was an open question in the prior revision; it is now closed for v1 by explicit instruction.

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

Join table, `Users` ↔ `Roles`, many-to-many — a user may hold more than one role simultaneously (e.g. a person who is both `TEACHER` and `MANAGEMENT`). This many-to-many design is unchanged from the prior revision and is retained regardless of the `Roles` correction above, since role *assignment* cardinality is independent of whether roles themselves are global or custom.

| Field | Type | Required | Notes |
|---|---|---|---|
| `school_id` | uuid | yes | Denormalized from `Users.school_id`, required to express the composite foreign key below — not merely a convenience column |
| `user_id` | uuid | yes | Part of composite FK `(school_id, user_id) REFERENCES Users(school_id, id)` |
| `role_id` | uuid | yes | FK → `Roles.id` (global table, no composite needed since `Roles` has no `school_id`) |
| `assigned_at` | timestamptz | yes | |
| `assigned_by_user_id` | uuid | no | The school user who granted the role |

**Tenant integrity, strengthened.** The composite foreign key `(school_id, user_id) REFERENCES Users(school_id, id)` guarantees the assigned user belongs to the claimed school — this is the pattern source of truth §5.3 calls for, applied so a role assignment can never point at a user from a different school even if application code has a bug.

**Correction**: the *assigning* user must also be constrained to the same school. `assigned_by_user_id` alone, as a plain FK to `Users.id`, would not prevent a row claiming `school_id = A` from naming an assigner who belongs to school B. The composite foreign key must therefore be `(school_id, assigned_by_user_id) REFERENCES Users(school_id, id)` as well, not a bare FK to `Users.id`. Both the assigned user and the assigning user are pinned to the same `school_id` as the `UserRoles` row itself.

Keys/indexes: PK `(user_id, role_id)`; the two composite foreign keys above; index on `(school_id, role_id)` for "who holds this role" lookups.

RLS: school-owned, standard policy on `school_id` (§D).

Audit: role grants and revocations are `SchoolAuditLogs` events (§G), recording actor, affected user and role.

---

## 7. `RolePermissions`

Join table, `Roles` ↔ `Permissions`, many-to-many.

| Field | Type | Required | Notes |
|---|---|---|---|
| `role_id` | uuid | yes | FK → `Roles.id` |
| `permission_id` | uuid | yes | FK → `Permissions.id` |

Keys/indexes: PK `(role_id, permission_id)`.

With the §4 correction, `Roles` has no school ownership at all in v1, so this table is unambiguously global configuration — populated by the same controlled seed process as `Roles` and `Permissions`, and not writable by any school-facing feature. (The prior revision's conditional language about custom-role-owned permission assignments no longer applies, since custom roles are out of scope for v1.)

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

RLS: platform identity tables are not tenant-partitioned and are not subject to school RLS policies at all. Access is governed by platform-role authorization in the application layer and by the database-access-context separation in §D — in particular, the platform application's database role must not have blanket read/write access to school-owned tables merely by virtue of being the platform application (§D expands on this).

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

A platform administrator holding permission (1) must not thereby gain (2) or (3). The exact key names and the rest of the catalogue (school lifecycle management, platform user/role management, audit log review, etc.) are left for a separate, later sign-off — only the three-way separation above is a firm requirement at this stage.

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
| `actor_user_id` | uuid | no | Part of composite FK — see below |
| `actor_platform_user_id` | uuid | no | FK → `PlatformUsers.id`. Populated when a platform user acted on this school's data through an authorized, audited support workflow (§D, §G) |
| `action` | text | yes | Stable action key, e.g. `student.created`, `fee_structure.updated`, `payment.voided` |
| `target_type` | text | yes | e.g. `Student`, `Payment`, `FeeStructure` |
| `target_id` | uuid | no | The affected row's id, where applicable |
| `context` | jsonb | no | Structured detail (before/after diffs, reason text). Must never contain the material listed in §G's "never store" list |
| `occurred_at` | timestamptz | yes | Default `now()`. No `updated_at` — see §H |

**Strengthened tenant integrity (correction from the prior revision).** The prior revision left `actor_user_id` as a plain FK to `Users.id`. That is insufficient: it would allow a `SchoolAuditLogs` row claiming `school_id = A` to name an actor who belongs to school B, which is exactly the kind of cross-tenant reference source of truth §5.3 says must be prevented at the database level, not just trusted to application code. This revision requires the composite foreign key:

```
(school_id, actor_user_id) REFERENCES Users(school_id, id)
```

The platform-actor relationship is retained as a plain FK to `PlatformUsers.id` — no composite is needed or possible there, since `PlatformUsers` has no `school_id` to pin against; the fact that a platform user acted on *this* school's data is exactly what `school_id` on the audit row itself records.

**Actor exclusivity.** A `CHECK` constraint must enforce that `actor_user_id` and `actor_platform_user_id` are never both non-null on the same row. Both may be null together for a genuinely system-generated event (e.g. an automated job), but never both populated — a single action has at most one actor, and that actor is either a school user or a platform user, never both.

**Immutability.** `SchoolAuditLogs` rows must never be updated or deleted after insertion, by any role including administrative ones used for day-to-day operation. This is a database-level requirement, not a convention to be honored by application code:

- The database role used by ordinary application traffic (school and platform contexts alike — see §D) must be granted `INSERT` and `SELECT` on this table, and explicitly must **not** be granted `UPDATE` or `DELETE`.
- RLS policies, where applicable to reads, must likewise define no `UPDATE`/`DELETE` policy at all, so even a flawed policy expression cannot accidentally permit a write-after-insert.
- Any genuine correction need (e.g. a mis-recorded `context` payload) must be handled by inserting a new, linked correction row — never by mutating the original — preserving a complete history of what was actually recorded and when.

Keys/indexes: PK `id`; the composite FK above; index `(school_id, occurred_at DESC)` for timeline queries; index `(school_id, target_type, target_id)` for "history of this record" queries.

RLS: school-owned, standard tenant policy for `SELECT`; no `UPDATE`/`DELETE` policy exists at all (not merely a restrictive one), per the immutability requirement above.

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
| `context` | jsonb | no | Subject to the same "never store" restrictions as `SchoolAuditLogs.context` — see §G |
| `occurred_at` | timestamptz | yes | Default `now()`. No `updated_at` — see §H |

**Dual recording of platform support access (see §G for the full rationale).** When a platform user performs an authorized action that touches a specific school's records — most notably platform support accessing a school's sensitive data — the action must produce **two** audit entries, not one:

1. A `PlatformAuditLogs` row (`actor_platform_user_id` = the platform user, `affected_school_id` = the school, `action` describing the access).
2. A `SchoolAuditLogs` row in that same school (`actor_platform_user_id` = the platform user, `actor_user_id` = null, `action` describing the same access from the school's point of view).

This gives the platform a complete record of what its staff did, and gives each school a complete record of everything that touched its data, including external access — neither log alone is sufficient for both audiences.

Keys/indexes: PK `id`; index `(occurred_at DESC)`; partial index `(affected_school_id, occurred_at DESC) WHERE affected_school_id IS NOT NULL`, to answer "everything the platform has done touching school X."

---

## Security considerations

This section consolidates the security-relevant requirements referenced throughout the entity list above. It documents requirements and constraints; it does not specify RLS SQL, which is explicitly deferred (see "Not done in this revision," below).

### Tenant isolation

Tenant isolation is enforced in layers, and no single layer is treated as sufficient on its own:

1. **Application-level scoping.** Every school-scoped request derives the active school from the authenticated user's trusted, server-side session/token — never from a client-supplied `school_id` in a body, query string, or header. This is unchanged from source of truth §5.1 and is restated here because every entity above that carries `school_id` depends on it being true.
2. **Composite foreign keys for cross-entity references.** Wherever a school-owned row references another school-owned row, the foreign key is composite — `(school_id, X) REFERENCES Table(school_id, id)` — so a row cannot reference a same-named id belonging to a different school even if application code has a bug. This revision applies that pattern more rigorously than the prior one: it is now used for both the assigned-user and assigning-user references on `UserRoles`, and for the actor reference on `SchoolAuditLogs` (previously a plain FK in both cases).
3. **Row-Level Security**, detailed below, as a database-level backstop independent of application code correctness.

No UUID, foreign key, or application-level check is treated as a substitute for RLS. A bug in application code that forgets to filter by `school_id` must still fail to leak data, because the database itself refuses to return or accept rows outside the active tenant context.

### School and platform identity separation

`Users`/`Roles`/`Permissions` (school domain) and `PlatformUsers`/`PlatformRoles`/`PlatformPermissions` (platform domain) are entirely separate table families with no shared identity, no shared role vocabulary, and no shared permission catalogue. A school role must never imply platform access, and a platform role must never imply unrestricted school access (source of truth §4.1, §4.3). This separation is structural (separate tables, separate foreign keys), not just a naming convention — there is no table or code path where a single row could be interpreted as either kind of user depending on context.

### Role-based authorization and permission enforcement

Authorization is checked by permission, not by role name, even though roles are the unit administrators assign. A role is a named bundle of permissions (`RolePermissions`/`PlatformRolePermissions`); the application's authorization checks query "does this user's permission set include X," not "does this user have role Y." This keeps the permission catalogue (§12 items 6–7) as the real unit of access control, and role names as a human-facing grouping on top of it — consistent with source of truth §4.3's framing of roles as "groupings of permissions, not a substitute for granular authorization."

### Row-Level Security (RLS)

RLS is a required database-level safeguard, additional to — not a replacement for — application-level tenant scoping. Four distinct database access contexts must be documented and treated differently (expanded detail follows):

1. **School application context** — ordinary school-facing requests. Operates strictly tenant-scoped: the active `school_id` is established for the duration of a single database transaction and every RLS policy on school-owned tables checks against it.
2. **Platform application context** — ordinary platform-facing requests. Does **not** receive blanket access to all school data merely because it is the platform application. Most platform operations (managing `Schools` lifecycle, `PlatformUsers`, platform audit review) touch only platform-owned tables and never need school RLS context at all. Where a platform operation genuinely needs to read or write a specific school's data (authorized support access), it must do so through an explicit, narrow, audited path — not by running with school RLS disabled or bypassed.
3. **Background worker context** — asynchronous jobs (imports, exports, and similar future work). Must establish the correct tenant context for whatever school's job it is processing, exactly as the school application context would, for the duration of that job's work. A worker must never operate with an ambient "all schools" context merely because it runs outside a user-initiated request.
4. **Migration/administrative context** — schema migrations and genuinely privileged maintenance operations. This is the only context permitted to bypass RLS, and only because it is not serving tenant-scoped application traffic at all. It must use a distinct database role from the one application traffic connects as (see below), used only for migrations, never embedded in application runtime configuration.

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

**Platform identity authentication vs. platform permission authorization vs. database-level access restriction — three distinct layers, documented separately so they are not conflated:**

- *Platform identity authentication* answers "is this a real, currently-active platform user, and have they proven it" — handled by `PlatformUsers`/credential verification, entirely independent of any school.
- *Platform permission authorization* answers "does this authenticated platform user hold the specific permission this action requires" — e.g. holding `schools.records.view` (§10's category 2) for a specific support action, checked against `PlatformUserRoles`/`PlatformRolePermissions`.
- *Database-level access restriction* answers "even granting that the application layer approved this action, does the database itself permit this specific query to touch this specific school's rows" — the RLS/tenant-context layer described above, which does not know or care about the application's permission model and enforces tenant boundaries independently of it.

A request must pass all three. None substitutes for another: a platform user who is authenticated but lacks the permission is stopped at layer two even if layer three would have allowed the query; a platform user who has the permission is still stopped at layer three if the database-level tenant context for that specific school access was never properly established.

**Not done in this revision**: the actual RLS policy SQL, the specific mechanism for setting transaction-local tenant context, and the specific database roles/grants are implementation work, explicitly deferred until after this specification is reviewed and approved, per source of truth §15 and this task's own restrictions.

### Composite foreign keys (summary)

Applied in this specification to: `UserRoles.(school_id, user_id)`, `UserRoles.(school_id, assigned_by_user_id)`, and `SchoolAuditLogs.(school_id, actor_user_id)` — each referencing `Users(school_id, id)`. Wherever Prisma's schema syntax cannot express a composite foreign key or a `CHECK` constraint directly (Prisma's relational model support for composite FKs and arbitrary check constraints is limited), the requirement is documented here for a **custom SQL migration** written alongside the generated Prisma migration, not silently dropped because the ORM makes it inconvenient.

### Audit integrity (summary)

Covered in detail under `SchoolAuditLogs` (§13) and `PlatformAuditLogs` (§14) above: actor-reference composite FKs, actor-exclusivity `CHECK` constraint, append-only enforcement via role grants (no `UPDATE`/`DELETE`) and absent RLS write policies, and dual recording of platform-to-school support access. See also §G below for what must never appear in `context`.

### Privileged database access (summary)

Covered under "Database role boundaries" above: a non-superuser, non-owning application role with forced RLS, and a separate migration/administrative role used only for schema changes and genuine maintenance, never for serving application traffic.

---

## G. What must never appear in audit context

Neither `SchoolAuditLogs.context` nor `PlatformAuditLogs.context` may contain:

- Plaintext passwords, password hashes, or any password-reset token.
- Session tokens, API keys, or other bearer credentials.
- Full payment card numbers or other sensitive payment-instrument details (once any payment-gateway integration exists — not applicable to the current cash-only scope, but the rule is recorded now so it is not forgotten later).
- Any personal or financial data beyond what is needed to describe *that the action happened* and give it enough context to be useful (an amount and a reason for a fee adjustment, for instance, is appropriate; a full unrelated financial history embedded in one log row's context is not).

This mirrors source of truth §5.4's general logging restriction, applied specifically to the audit-log `context` columns.

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| School roles are global and fixed in v1 (no custom roles) | `Roles` has no `school_id`; exactly five seeded rows | **Confirmed** (this revision) | Simplifies `Roles`/`RolePermissions`, removes per-school role-management feature from v1 scope |
| Custom school roles as a future extension | Possible later, not designed now | Recommendation (not approved) | None until revisited; flagged in §12 item 8's platform analogue and here for the school side |
| Audit log actor references use composite FKs | `(school_id, actor_user_id) REFERENCES Users(school_id, id)`; same pattern on `UserRoles.assigned_by_user_id` | **Confirmed** (this revision) | Requires custom SQL migration (Prisma cannot express composite FKs natively); prevents cross-school actor references at the database level |
| Audit actor exclusivity | `CHECK` constraint: `actor_user_id` and `actor_platform_user_id` not both non-null | **Confirmed** (this revision) | Requires custom SQL migration |
| Audit logs are append-only | No `UPDATE`/`DELETE` grants or RLS policies on audit tables | **Confirmed** (this revision) | Enforced at database-role and RLS-policy level, not application convention |
| Platform support access to a school is dual-recorded | One `PlatformAuditLogs` row + one `SchoolAuditLogs` row per authorized access | **Confirmed** (this revision) | Both audit paths must be written transactionally together when this occurs |
| Platform permission catalogue separates aggregate view / sensitive-record view / modification | Three required categories, exact keys pending | **Confirmed requirement, catalogue itself pending** | Blocks nothing structural now; blocks populating `PlatformPermissions` until the full catalogue is signed off |
| School registration: self-service vs. platform-provisioned | Two approaches documented, neither chosen | **Unresolved** — see §12 item 1 | Affects `Schools.status` default and whether a public registration endpoint exists |
| v1 authentication method is email + password | Proposed default | **Recommendation, not confirmed** — see §12 item 2 | Affects whether `Users.email` nullability or any alternate-identity column is ever needed |
| Tenant resolution at login | Three approaches documented (school-specific URL, school code at login, other mechanism), none chosen | **Unresolved** — see §12 item 3 | Affects login route design and account-enumeration risk handling |
| Currency configurability | `SchoolSettings.currency_code` column exists either way; configurability itself undecided | **Unresolved** — see §12 item 4 | Affects whether a school-facing currency setting is ever exposed |
| Timezone configurability | `SchoolSettings.timezone` column exists either way; configurability itself undecided | **Unresolved** — see §12 item 5 | Affects due-date and reporting-boundary calculations later |
| Final school permission catalogue | Not invented in this document | **Unresolved** — see §12 item 6 | Blocks populating `Permissions` |
| Final platform permission catalogue | Three required categories specified; full catalogue not invented | **Unresolved** — see §12 item 7 | Blocks populating `PlatformPermissions` |
| Platform custom roles | Not supported now; whether ever supported is open | **Unresolved** — see §12 item 8 | No structural impact now; affects `PlatformRoles` design only if revisited |
| Platform support-access approval/time-limiting workflow | Must be explicit, scoped, audited (confirmed principle); exact workflow not designed | **Unresolved** — see §12 item 9 | Affects how the dual-audit-recording trigger (above) is actually invoked in application code |

---

## 12. Decisions that remain unresolved — requires product-owner approval

These require an explicit decision from the product owner before the affected area is implemented. None are resolved by this document, and none should be inferred from the schema's current shape.

1. **School registration**: can schools self-register (with or without a platform approval step), or must every school be created directly by a platform administrator? Affects `Schools.status` defaults and whether a public registration surface exists at all.
2. **Authentication method**: do school users authenticate exclusively via email and password in v1, or is another/additional method needed from the start? Affects `Users` column design and the services built around it.
3. **Login-time tenant resolution**: how does the login flow determine which school an email belongs to, given email is unique only within a school? One of: school-specific login URLs, a school identifier entered at login, or another explicitly documented mechanism.
4. **Currency configurability**: is currency fixed to GHS platform-wide in v1, or configurable per school via `SchoolSettings.currency_code`?
5. **Timezone configurability**: does every school default to and remain on `Africa/Accra`, or is `SchoolSettings.timezone` configurable per school in v1?
6. **Final school permission catalogue**: the complete set of `Permissions.key` values and which of the five roles get which by default.
7. **Final platform permission catalogue**: the complete set of `PlatformPermissions.key` values, beyond the three required category distinctions already specified in §10/§E.
8. **Platform custom roles**: will platform roles ever extend beyond the three seeded rows, or are `PLATFORM_SUPERADMIN`/`PLATFORM_ADMIN`/`PLATFORM_SUPPORT` permanently fixed?
9. **Platform support-access workflow**: the exact process by which a platform support action against a specific school's records is requested, approved, time-limited, and automatically expired — the principle (explicit, scoped, audited, dual-recorded) is confirmed; the workflow mechanics are not designed.

Recommendations stated elsewhere in this document (e.g. email+password as the proposed v1 authentication default) remain recommendations until the product owner confirms them here. They are not to be treated as approved requirements merely for having been written down with supporting rationale.

---

## Change summary (revision 1 → revision 2)

**What changed:**

- `Roles` no longer has a nullable `school_id` or an `is_system_role` flag. School roles are fixed to the five global roles for v1; custom school roles are removed from scope and noted only as a possible future extension.
- `RolePermissions` is now unambiguously global configuration, since `Roles` no longer has any school-owned rows to attach permissions to.
- `UserRoles.assigned_by_user_id` is now constrained by a composite foreign key `(school_id, assigned_by_user_id) REFERENCES Users(school_id, id)`, not a plain FK — closing a cross-tenant gap the prior revision left on the assigning-user side while only tightening the assigned-user side.
- `SchoolAuditLogs.actor_user_id` is now constrained by a composite foreign key `(school_id, actor_user_id) REFERENCES Users(school_id, id)`, replacing a plain FK.
- `SchoolAuditLogs` and `PlatformAuditLogs` now have an explicit `CHECK` constraint requirement (`actor_user_id`/`actor_platform_user_id` mutually exclusive, both nullable together) and an explicit, database-role-level append-only requirement (no `UPDATE`/`DELETE` grants, no write policies), rather than "insert only, no update/delete policy" stated as a single line.
- Added the requirement that authorized platform support access to a school's records produces **two** audit rows (one `PlatformAuditLogs`, one `SchoolAuditLogs`), not one — previously only implied by `affected_school_id` existing, now stated as an explicit rule with a worked example.
- Added a full "Person record vs. authentication identity" explanation for `Users`, explicitly scoping `Students` out of this document rather than leaving the boundary to be inferred.
- Added documented (not decided) tenant-resolution-at-login approaches, since email uniqueness is per-school, not global.
- Expanded the RLS section into four named database access contexts (school application, platform application, background worker, migration/administrative), a fail-closed requirement, explicit database-role boundary requirements (non-owner, non-superuser, forced RLS), a warning against relying on ordinary session-level settings for tenant context, and the three-layer authentication/authorization/database-restriction distinction for platform access.
- Added required platform permission categories (aggregate view / sensitive-record view / modification) as a firm structural requirement, while leaving the full catalogue unresolved.
- Added explicit school-lifecycle deletion guidance: no hard delete, no cascading into financial/historical data, deactivation preferred, every transition audited.
- Clarified timestamp conventions: `created_at`/`updated_at` for mutable entities (with `updated_at` typically handled by Prisma's `@updatedAt` for application-managed writes, and noting that database-level timestamp enforcement, where needed, may require a trigger rather than relying on the ORM alone); `occurred_at` only, no `updated_at`, for immutable audit rows; no unnecessary timestamps added to immutable join records.
- Added a dedicated "Security considerations" section consolidating tenant isolation, identity separation, role/permission enforcement, RLS, composite foreign keys, audit integrity and privileged database access in one place, rather than leaving these scattered only within individual entity descriptions.
- Added a decision register table and reorganized the unresolved-decisions list to the nine items specified for this revision, distinguishing confirmed corrections from standing recommendations from genuinely open questions.
- Updated the ER diagram (below) to remove any edge or annotation implying custom school roles, and to show the composite-FK-strengthened relationships.

**Why it changed**: to close two real cross-tenant integrity gaps the first revision left open (assigning-user and audit-actor references using plain rather than composite foreign keys), to stop the document from quietly assuming an answer to the custom-school-roles question by making `Roles.school_id` nullable, and to make the RLS/access-context and audit-integrity requirements concrete and checkable rather than stated as general principles.

**What remains unresolved**: the nine items in §12, unchanged in kind from the prior revision's open questions but now organized under one heading with explicit impact notes in the decision register. None of the corrections above resolve any of these nine; they are schema-integrity and scope corrections, not decisions requiring product-owner judgment.

**What must happen before Prisma implementation:**

1. Product-owner review and sign-off on this revision, including the two corrections that close prior gaps (§4 roles, §6/§13 composite FKs) and the §12 open items that are ready to be decided now (items 1–5 are the most implementation-blocking; items 6–9 can lag slightly behind initial schema work but must land before the features they gate).
2. Resolution of at least enough of §12 to unblock Stage 1 (source of truth §11) — in particular items 1–3, since they affect `Schools.status` defaults, `Users` column shape, and login routing, all of which are awkward to change after the schema and auth flow exist.
3. Only after that: generate the first Prisma schema and the accompanying custom SQL migrations for composite foreign keys, the actor-exclusivity `CHECK` constraint, RLS policies (including `FORCE ROW LEVEL SECURITY`), and the database role/grant setup — none of which are produced in this document, per its own restrictions and source of truth §15.

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o| SCHOOL_SETTINGS : has
    SCHOOLS ||--o{ USERS : employs
    SCHOOLS ||--o{ SCHOOL_AUDIT_LOGS : scopes
    SCHOOLS ||--o{ PLATFORM_AUDIT_LOGS : "is affected_school of"

    USERS ||--o{ USER_ROLES : "holds (assigned user)"
    USERS ||--o{ USER_ROLES : "may grant (assigning user)"
    ROLES ||--o{ USER_ROLES : "assigned via"
    ROLES ||--o{ ROLE_PERMISSIONS : grants
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "granted via"

    PLATFORM_USERS ||--o{ PLATFORM_USER_ROLES : has
    PLATFORM_ROLES ||--o{ PLATFORM_USER_ROLES : "assigned via"
    PLATFORM_ROLES ||--o{ PLATFORM_ROLE_PERMISSIONS : grants
    PLATFORM_PERMISSIONS ||--o{ PLATFORM_ROLE_PERMISSIONS : "granted via"

    USERS ||--o{ SCHOOL_AUDIT_LOGS : "may act as (same-school only, composite FK)"
    PLATFORM_USERS ||--o{ SCHOOL_AUDIT_LOGS : "may act as (authorized support access)"
    PLATFORM_USERS ||--o{ PLATFORM_AUDIT_LOGS : acts_as
    PLATFORM_USERS ||--o{ SCHOOLS : "changes status of"

    SCHOOLS {
        uuid id PK
        text name
        text slug UK
        enum status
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
        text email "nullable, unique per school"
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
        uuid assigned_by_user_id FK "composite with school_id"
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
        uuid actor_user_id FK "composite with school_id, nullable"
        uuid actor_platform_user_id FK "nullable, mutually exclusive with actor_user_id"
        text action
        text occurred_at "no updated_at - immutable"
    }
    PLATFORM_AUDIT_LOGS {
        uuid id PK
        uuid actor_platform_user_id FK "nullable"
        uuid affected_school_id FK "nullable"
        text action
        text occurred_at "no updated_at - immutable"
    }
```

Note on the diagram: `ROLES` is now drawn with no relationship to `SCHOOLS`, reflecting that school roles are global in v1 — the prior revision's implied "schools may own roles" relationship has been removed entirely, not merely annotated as optional.
