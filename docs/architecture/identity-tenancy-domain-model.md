# Identity & tenancy domain model — entity specification (for review)

Status: **Proposed — revision 5, pending review.** This is the planning task called out in [SOURCE_OF_TRUTH.md §15](./SOURCE_OF_TRUTH.md#15-immediate-next-planning-task). The Prisma schema and migrations (including RLS) have since been implemented from revision 4 of this document; this revision only resolves two previously-open product decisions (§12 items 2 and 3) ahead of building the authentication service itself (issue #14) — it does not reopen or redo the schema.

Revision history: revision 1 raised several modeling questions as open. Revision 2 closed some of them with explicit schema corrections (global roles, composite foreign keys on `UserRoles` and `SchoolAuditLogs`). Revision 3 closed a threat-model gap between RLS and platform support access, specified the platform-support audit-insertion requirements, and tightened the audit actor-exclusivity wording. Revision 4 was a further targeted correction pass: it fixed an internal inconsistency in the primary-key conventions, resolved the `Users`/`PlatformUsers` authentication-state combinations explicitly, and added an explicit audit-correction mechanism. Revision 5 (this document) resolves two of the ten items in §12: the v1 authentication method (item 2) is confirmed as email + password, and login-time tenant resolution (item 3) is confirmed as school-specific login URLs. See the change summary near the end for the full list.

Scope: `Schools`, `SchoolSettings`, `Users`, `Roles`, `Permissions`, `UserRoles`, `RolePermissions`, `PlatformUsers`, `PlatformRoles`, `PlatformPermissions`, `PlatformUserRoles`, `PlatformRolePermissions`, `SchoolAuditLogs`, `PlatformAuditLogs`.

Conventions used below:

- **Primary keys.** Main entity tables (`Schools`, `SchoolSettings`, `Users`, `Roles`, `Permissions`, `PlatformUsers`, `PlatformRoles`, `PlatformPermissions`, `SchoolAuditLogs`, `PlatformAuditLogs`) use a single UUID primary key (`id uuid default gen_random_uuid()`), generated database-side — this avoids sequential IDs leaking tenant cardinality across schools. Join tables (`UserRoles`, `RolePermissions`, `PlatformUserRoles`, `PlatformRolePermissions`) instead use a **composite primary key** made of their foreign keys, since that combination already uniquely identifies the relationship and a separate surrogate `id` would add nothing. This distinction was previously implied inconsistently (the join tables already had composite PKs in their individual descriptions, but the conventions paragraph read as if every table had a UUID `id`); it is stated explicitly here so the two do not appear to contradict each other.
- Mutable entities carry `created_at timestamptz not null default now()` and `updated_at timestamptz not null default now()`. Immutable audit entities use `occurred_at timestamptz` only — see §H (Timestamp conventions) for the full rationale; this is not repeated per entity below.
- "School-owned" tables carry `school_id` and are protected by Row-Level Security (RLS). Platform tables are never school-owned and are not subject to school RLS policies — platform identity must not depend on a school record (source of truth §4.1).
- All database field names use `snake_case`. Entity/table names in prose use `PascalCase` to match the source of truth's existing convention; the eventual Prisma model names and `@@map`-ed table names should follow whatever casing convention the rest of the schema settles on, not decided here.

---

## 1. `Schools`

The tenant root. Not itself row-level secured by a `school_id` — it *is* the scope that RLS policies key on. Uses a single UUID primary key per the conventions above.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Display name |
| `slug` | text | yes | Unique. Must be normalized to a consistent lowercase format (see §F) — candidate mechanism for tenant resolution at login, see §12 item 3 |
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

One-to-one with `Schools`. Kept separate from `Schools` so school-configurable preferences can grow without widening the core tenant table. Single UUID primary key.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`, unique) | yes | One row per school |
| `currency_code` | text (ISO 4217) | yes | Must be a valid ISO 4217 code — see §F. Whether this is school-configurable or fixed platform-wide to `GHS` in v1 is unresolved — see §12 item 4. The column exists either way; what varies is whether the application ever lets a school change it |
| `timezone` | text (IANA tz) | yes | Whether this is school-configurable or fixed to `Africa/Accra` in v1 is unresolved — see §12 item 5 |
| `academic_year_start_month` | smallint | no | Must be between 1 and 12 when populated — see §F. Belongs to the academic domain conceptually, but is a school-level setting, so is placed here rather than left unhomed until that domain is specified |
| `receipt_number_prefix` | text | no | Receipt numbering itself is now confirmed — per school, per academic year, via a database-level sequence (`payments-receipts-domain-model.md` §2, `fees-domain-model.md` §19.6) — and that design does not use or require a prefix. This column remains reserved for an optional display-formatting convenience (e.g. rendering a receipt number as `RCT-2025-0001`) if a school wants one; it is not part of the uniqueness/sequence mechanism itself and not wired into that design yet |

Keys/indexes: PK `id`; unique `school_id`.

RLS: school-owned; row visible/writable only to users whose session `school_id` matches, per the Row-Level Security subsection below.

---

## 3. `Users` (school identity domain)

### Person record vs. authentication identity

A `Users` row is an **authentication identity**, not a person record, and — corrected in this revision — a `Users` row should exist **only when an authentication account is actually being provisioned** for someone, not as a default side effect of giving a person a role in the school. A staff member (teaching or non-teaching — there is no separate `Teachers` entity, confirmed in `people-domain-model.md` §18.1), administrator or management user who does not need to sign in does not get a `Users` row at all; their profile data lives in `Staff` (out of scope for this document, per source of truth §6.3; fully specified in `people-domain-model.md` §4) independently of whether any authentication identity exists for them. If and when that person needs portal access, a `Users` row is created for them at that point, through the provisioning process described below — not retroactively discovered by relaxing a nullable column.

The `Students` entity (person/people domain) is likewise explicitly **out of scope for this specification**. It is fully specified in `people-domain-model.md` §1 and, per that document's §18.3/§18.5, may optionally reference a `Users.id` on the rare occasion a student-facing login is provisioned (`Students` itself has no such link; `Staff` does, via a nullable `user_id`). Nothing in this document should be read as defining how `Students` or `Staff` work — only how an authentication identity works once one is needed.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Tenant owner |
| `email` | text | yes, in practice — see lifecycle notes below | Required for every `Users` row under the only authentication method currently being designed (email + password). The column remains nullable in the schema only as a placeholder for a possible future, not-yet-approved alternate method (§12 item 2) that might identify an account some other way — it is **not** nullable because some `Users` rows represent people without login needs, since those people no longer get a `Users` row at all under this revision's corrected scoping (see above) |
| `password_hash` | text | no | Argon2id. Null while the account is `INVITED` and not yet activated; required non-null for `ACTIVE` — see the combinations table below |
| `full_name` | text | yes | |
| `status` | enum `user_status` | yes | `ACTIVE`, `INVITED`, `SUSPENDED`, `DEACTIVATED` |
| `last_login_at` | timestamptz | no | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` — required so that school-owned child tables (`UserRoles`, `SchoolAuditLogs`, etc.) can express composite foreign keys back to `Users` that pin both the row *and* its school, per source of truth §5.3; unique partial index `(school_id, email) WHERE email IS NOT NULL`.

### Authentication lifecycle — exact status/credential combinations

Assuming email + password remains the method actually implemented (recommendation, not yet approved — §12 item 2), the valid combinations of `status`, `email` and `password_hash` on a `Users` row are:

| `status` | `email` | `password_hash` | Can authenticate now? | Notes |
|---|---|---|---|---|
| `INVITED` | NOT NULL | NULL | No | Provisioned by an administrator, not yet activated. An `INVITED` row must have an email — there is no "invited, no email" state; if an account cannot be reached by email at all, it is not a valid email/password invitation and must not be represented as `INVITED` under this lifecycle. |
| `ACTIVE` | NOT NULL | NOT NULL | Yes, subject to other checks (rate limiting, etc.) | **Explicitly**: an `ACTIVE` account must not have a null `email` or a null `password_hash` under the email/password method. If either is null, the row is not genuinely active and should not carry `status = ACTIVE`. |
| `SUSPENDED` | NOT NULL | NOT NULL (retained from when it was `ACTIVE`) | No — blocked by `status`, not by missing credentials | Credentials remain on the row (so the account can be reinstated without re-provisioning), but authentication must be refused purely because of `status`, checked explicitly, not inferred from credential presence. |
| `DEACTIVATED` | NOT NULL | NOT NULL, or NULL if the account was deactivated before ever completing activation | No — blocked by `status` | Same principle as `SUSPENDED`: the status check is what blocks login, not the credential columns. |

There is no row in this table where `email` is null — under the currently-designed method, every `Users` row that exists at all has an email, precisely because (per the corrected scoping above) a `Users` row is only created when someone is actually being provisioned for login, and provisioning starts with supplying an email (step 1 of the lifecycle below). The schema's `email` column remaining technically nullable is solely to avoid over-constraining the column ahead of a possible alternate method being approved later (§12 item 2) — it must not be read as implying any of today's rows are expected to have a null email.

**Provisioning lifecycle (recommendation, contingent on §12 item 2):**

1. An administrator provisions an account, supplying the required email at creation time.
2. The account is created with `status = INVITED` and `password_hash = NULL`.
3. An invitation/activation mechanism is initiated (the specific delivery mechanism — email link, one-time code, etc. — is an implementation detail deferred to the authentication service design, not fixed here).
4. The user completes activation through a controlled process (the dedicated authentication/provisioning service referenced below) and establishes their password.
5. The account transitions to `status = ACTIVE` with `password_hash` now populated.

This lifecycle assumes email/password, now confirmed as the v1 method (§12 item 2, revision 5). If a different/additional method were ever adopted later, this lifecycle and the combinations table above would need revisiting for that method's own credential shape — but the general principle (a `Users` row is created only when provisioning actually begins, and `status` alone — never a credential's nullness — is what gates authentication for suspended/deactivated accounts) is expected to hold regardless of method.

### Authentication design notes (v1, confirmed — revision 5)

- **Method, confirmed (§12 item 2 resolved)**: email and password is the v1 authentication method, for both `Users` (school) and `PlatformUsers` (platform). No other/additional method is adopted for v1.
- **Hashing**: passwords must be hashed with Argon2id. Plaintext password storage is never acceptable, in any environment, including development and testing.
- **Service boundary**: authentication (verifying credentials, issuing a session) and account provisioning (creating a `Users` row, setting an initial password or invite flow) must be handled through dedicated server-side services, not through generic CRUD endpoints or direct row writes.
- **Tenant resolution at login, confirmed (§12 item 3 resolved): school-specific login URLs.** Because `email` is unique only *within* a school (`(school_id, email)`, not globally), the login flow needs a way to determine which school's `Users` row an email belongs to before — or as part of — verifying the password. The school is resolved from a subdomain or path segment derived from `Schools.slug` (e.g. `greenhill.app.com/login`) before the login form is even submitted — the login page itself never asks for a school identifier, and no email-first cross-school lookup (which would risk leaking whether an email exists at a given school) is used. `PlatformUsers` authenticate through a separate, non-tenant-scoped login path (no school resolution applies).
- **No phone authentication in v1** without a separate, explicit approval.

RLS: school-owned; standard tenant policy — readable/writable only within the matching `school_id` context (see the Row-Level Security subsection below). Writes to `password_hash` must go through the authentication/provisioning service referenced above, never a generic update path.

---

## 4. `Roles` (school identity domain)

School roles are global, predefined, and fixed for v1. There is no per-school custom role and no `school_id` on this table.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Unique. Exactly five rows exist in v1: `STUDENT`, `TEACHER`, `STAFF`, `ADMINISTRATOR`, `MANAGEMENT` |

Keys/indexes: PK `id`; unique `name`.

**Provisioning.** The five rows are inserted through a controlled seed process — never created, renamed or deleted by ordinary school administrators through the application.

**Future extension.** Custom per-school roles may be reconsidered later as a distinct architectural extension. Not designed now.

RLS: `Roles` is global reference data in v1 — readable by all authenticated school users, writable only by migrations/seed.

---

## 5. `Permissions` (school identity domain)

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `key` | text | yes | Stable machine key, e.g. `students.create`, `fees.adjustments.approve`. Unique |
| `description` | text | yes | |
| `category` | text | no | Grouping for admin UI |

Keys/indexes: PK `id`; unique `key`.

Global reference data, shipped via seed migration. The exact catalogue remains unresolved — §12 item 6.

RLS: none needed — global, read-only to all authenticated users, writable only by migrations.

---

## 6. `UserRoles`

Join table, `Users` ↔ `Roles`, many-to-many — a user may hold more than one role simultaneously. **Composite primary key** per the conventions section — no separate surrogate `id` column.

| Field | Type | Required | Notes |
|---|---|---|---|
| `school_id` | uuid | yes | Denormalized from `Users.school_id`, required to express the composite foreign keys below |
| `user_id` | uuid | yes | Part of composite FK `(school_id, user_id) REFERENCES Users(school_id, id)` |
| `role_id` | uuid | yes | FK → `Roles.id` (global table, no composite needed since `Roles` has no `school_id`) |
| `assigned_at` | timestamptz | yes | |
| `assigned_by_user_id` | uuid | no | Part of composite FK `(school_id, assigned_by_user_id) REFERENCES Users(school_id, id)` |

**Tenant integrity.** Both composite foreign keys above guarantee that the assigned user *and* the assigning user belong to the claimed school.

Keys/indexes: **composite PK `(user_id, role_id)`**; the two composite foreign keys above; index on `(school_id, role_id)`.

RLS: school-owned, standard policy on `school_id`.

Audit: role grants and revocations are `SchoolAuditLogs` events (§13), written through the shared audit service described in §15.

---

## 7. `RolePermissions`

Join table, `Roles` ↔ `Permissions`, many-to-many. **Composite primary key**, no surrogate `id`.

| Field | Type | Required | Notes |
|---|---|---|---|
| `role_id` | uuid | yes | FK → `Roles.id` |
| `permission_id` | uuid | yes | FK → `Permissions.id` |

Keys/indexes: **composite PK `(role_id, permission_id)`**.

Global configuration, populated by the same controlled seed process as `Roles` and `Permissions`.

---

## 8. `PlatformUsers`

Mirrors `Users` in shape but is a deliberately separate table for the platform identity domain — not a subtype or extension of `Users`, and has no `school_id` at all. Single UUID primary key.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `email` | text | yes | Unique, not nullable — every platform user has an email from creation, since platform accounts are never created for a "no login needed" case the way a school domain profile might be |
| `password_hash` | text | no — **corrected in this revision** | Argon2id. Previously specified as required (non-null), which was inconsistent with `PlatformUsers` also having an `INVITED` status: an invited account, by definition, has not yet set a password. `password_hash` is nullable while `status = INVITED` and must be non-null once `status = ACTIVE`, mirroring the `Users` combinations table in §3 |
| `full_name` | text | yes | |
| `status` | enum `platform_user_status` | yes | `ACTIVE`, `INVITED`, `SUSPENDED`, `DEACTIVATED` |
| `last_login_at` | timestamptz | no | |

Keys/indexes: PK `id`; unique `email`.

### Platform invitation lifecycle (corrected in this revision)

The same status/credential discipline specified for `Users` in §3 applies to `PlatformUsers`, with the simplification that `email` is unconditionally required (platform accounts have no "profile without login" equivalent to avoid):

1. A platform administrator provisions an account with an email (always required, immediately, since `PlatformUsers.email` is non-nullable).
2. The account is created with `status = INVITED` and `password_hash = NULL`.
3. An invitation/activation mechanism is initiated (mechanism not designed here, same caveat as §3).
4. The user establishes a password through a controlled activation process.
5. The account transitions to `status = ACTIVE` with `password_hash` now populated.

Explicit requirements, mirroring §3's table for `Users`:

- An `ACTIVE` `PlatformUsers` row must have a non-null `password_hash` — if the authentication method requires credentials to authenticate, an account claiming to be `ACTIVE` without them is not a valid state.
- An `INVITED` row must not be able to authenticate — this is enforced by `password_hash` being null (nothing to verify against) *and* must additionally be enforced by an explicit `status` check in the authentication service, not solely by the absence of a password hash, so that the same status-based gating principle from §3 (status blocks login independently of credential presence) applies here too.
- `SUSPENDED` and `DEACTIVATED` accounts must not be able to authenticate, regardless of whether `password_hash` is populated — exactly as specified for `Users` in §3's table, the block is on `status`, checked explicitly by the authentication service.
- As with `Users`, the exact authentication method and the exact invitation/activation mechanism remain subject to product-owner approval (§12 item 2 covers the school side; the equivalent platform-side method is assumed to be the same email/password approach for consistency, but this is a recommendation, not a separate confirmed decision — see the decision register).
- Passwords, password hashes, invitation tokens and activation codes must never appear in `PlatformAuditLogs.context` (or `SchoolAuditLogs.context`) — restated here because account provisioning and activation are exactly the kind of event likely to be audited, and exactly the kind of event where a credential could accidentally end up in a log payload if this is not kept in mind.

RLS: platform identity tables are not tenant-partitioned and are not subject to school RLS policies at all. Access is governed by platform-role authorization in the application layer and by the database-access-context separation in the Row-Level Security subsection below.

---

## 9. `PlatformRoles`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Unique. Seeded: `PLATFORM_SUPERADMIN`, `PLATFORM_ADMIN`, `PLATFORM_SUPPORT` |

Keys/indexes: PK `id`; unique `name`.

---

## 10. `PlatformPermissions`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `key` | text | yes | Unique |
| `description` | text | yes | |
| `category` | text | no | |

Kept entirely separate from school `Permissions`.

**Required permission categories (not a full catalogue — see §12 item 7).**

1. **Aggregate visibility** — viewing platform-wide or cross-school aggregate metrics, with no visibility into any individual school's underlying records.
2. **Individual-school sensitive-record visibility** — viewing a specific school's underlying records through an authorized support workflow.
3. **Individual-school modification** — changing a specific school's records.

A platform administrator holding permission (1) must not thereby gain (2) or (3). Holding permission (2) or (3) at the catalogue/role level is also, on its own, **not sufficient** to actually touch a given school's data — see the Platform support access threat model subsection below.

---

## 11. `PlatformUserRoles` / `PlatformRolePermissions`

Structurally identical to `UserRoles`/`RolePermissions` but without any tenant dimension. **Composite primary keys**, no surrogate `id`, per the conventions section.

`PlatformUserRoles`: composite PK `(platform_user_id, platform_role_id)`; FKs to `PlatformUsers.id` and `PlatformRoles.id`; `assigned_at`, `assigned_by_platform_user_id` (plain FK to `PlatformUsers.id` — no composite needed, no tenant dimension to pin).

`PlatformRolePermissions`: composite PK `(platform_role_id, platform_permission_id)`.

---

## 13. `SchoolAuditLogs`

Append-only. Every row belongs to exactly one school. Single UUID primary key, per the conventions section.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid | yes | Tenant owner |
| `actor_user_id` | uuid | no | Part of composite FK `(school_id, actor_user_id) REFERENCES Users(school_id, id)` — see actor-exclusivity rule below |
| `actor_platform_user_id` | uuid | no | FK → `PlatformUsers.id`. Populated when a platform user acted on this school's data through an authorized, audited support workflow — see actor-exclusivity rule below |
| `action` | text | yes | Stable action key, e.g. `student.created`, `fee_structure.updated`, `payment.voided` |
| `target_type` | text | yes | e.g. `Student`, `Payment`, `FeeStructure` |
| `target_id` | uuid | no | The affected row's id, where applicable |
| `corrects_audit_log_id` | uuid | no | **New in this revision.** See "Audit correction relationships" below |
| `context` | jsonb | no | Structured detail. Must never contain the material listed in "What must never appear in audit context" |
| `occurred_at` | timestamptz | yes | Default `now()`. No `updated_at` — see §H |

**Composite foreign key.** `actor_user_id` is constrained by `(school_id, actor_user_id) REFERENCES Users(school_id, id)`, not a plain FK to `Users.id`.

**Actor exclusivity — exact semantics.** At most one of `actor_user_id` and `actor_platform_user_id` may be populated:

| `actor_user_id` | `actor_platform_user_id` | Valid? |
|---|---|---|
| Present | NULL | Yes — a school user acted |
| NULL | Present | Yes — a platform user acted (e.g. authorized support access) |
| NULL | NULL | Yes — a system/automated event, no human actor |
| Present | Present | **No** |

Enforced by a database `CHECK` constraint expressing exactly this table.

**Immutability.** `SchoolAuditLogs` rows must never be updated or deleted after insertion. The database role used by ordinary application traffic must be granted `INSERT` and `SELECT` only — never `UPDATE` or `DELETE` — and no RLS `UPDATE`/`DELETE` policy exists at all.

### Audit correction relationships (new in this revision)

Revision 3 required that a correction to a mis-recorded audit entry be represented as "a new, linked correction row," without specifying how the link itself is represented. Two options were evaluated:

- **Option A**: an optional self-referencing `corrects_audit_log_id` column, pointing from a correction row back to the original row it corrects.
- **Option B**: represent the relationship implicitly inside the existing `context` JSONB payload (e.g. `{"corrects": "<id>"}`).

**Option A is adopted.** An explicit, typed, constrainable column is preferable to an implicit convention buried in an untyped JSONB payload specifically because the tenant-safety guarantee this document otherwise insists on (no cross-school reference, enforced at the database level, not by application discipline) can only be expressed on a real foreign key — it cannot be expressed on a JSONB field's internal structure. Using `context` for this would mean the one relationship most likely to need a same-school guarantee is exactly the one relationship this document would have to exempt from that guarantee. That is not an acceptable trade merely to avoid adding one nullable column.

**Design of the adopted column, on `SchoolAuditLogs`:**

- `corrects_audit_log_id uuid`, nullable. Null on an ordinary audit row (the common case); populated only on a row that exists specifically to correct an earlier one.
- The foreign key is composite and self-referencing: `(school_id, corrects_audit_log_id) REFERENCES SchoolAuditLogs(school_id, id)` — exactly the same tenant-safe pattern used elsewhere in this document, applied here so a correction row can never reference an original row belonging to a different school.
- The reference must point to an existing row in the same table (enforced by the FK itself) — a correction cannot "correct" a nonexistent or cross-school entry.
- Append-only is fully preserved: a correction is still only ever an `INSERT` of a new row; the original row referenced by `corrects_audit_log_id` is never touched. `corrects_audit_log_id` is set once, at insert time, on the new (correcting) row — never added retroactively to the old (original) row, which would be a mutation of an existing audit record and is exactly what immutability forbids.
- A correction chain (a correction of a correction) is permitted by the schema — `corrects_audit_log_id` simply points to whichever row is being corrected, original or itself a correction — but this document does not prescribe how deep such a chain should be allowed to go in practice; that is an application-level concern, not a schema one.

**Same principle applied to `PlatformAuditLogs`** (§14): an equivalent `corrects_audit_log_id uuid` column, with a plain self-referencing FK `REFERENCES PlatformAuditLogs(id)` (no composite needed, since `PlatformAuditLogs` has no tenant dimension to protect).

This is a schema-design decision made within this document's own scope (an explicit modeling choice between two documented options, exactly as the review task invited), not a product-owner decision requiring §12 treatment — it does not depend on any of the nine (now ten) items already listed there.

Keys/indexes: PK `id`; the actor composite FK; the new `corrects_audit_log_id` composite FK; index `(school_id, occurred_at DESC)`; index `(school_id, target_type, target_id)`.

RLS: school-owned, standard tenant policy for `SELECT`; no `UPDATE`/`DELETE` policy exists at all. Insert policy for the platform-support case is addressed in the "Platform support audit insertion" subsection under Security considerations.

---

## 14. `PlatformAuditLogs`

Append-only, same immutability requirements as `SchoolAuditLogs`. Single UUID primary key.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `actor_platform_user_id` | uuid | no | FK → `PlatformUsers.id`; null only for genuinely systemic/automated platform events |
| `action` | text | yes | e.g. `school.approved`, `school.suspended`, `platform_user.role_assigned`, `school_records.accessed` |
| `target_type` | text | yes | e.g. `School`, `PlatformUser` |
| `target_id` | uuid | no | |
| `affected_school_id` | uuid | no | FK → `Schools.id`. Set whenever the action concerns a specific school; null for purely platform-internal actions |
| `corrects_audit_log_id` | uuid | no | **New in this revision.** Plain self-referencing FK `REFERENCES PlatformAuditLogs(id)` — see "Audit correction relationships" under §13 for the full rationale, which applies identically here minus the tenant dimension |
| `context` | jsonb | no | Subject to the same "never store" restrictions as `SchoolAuditLogs.context` |
| `occurred_at` | timestamptz | yes | Default `now()`. No `updated_at` — see §H |

**Dual recording of platform support access.** When a platform user performs an authorized action that touches a specific school's records, the action must produce **two** audit entries: one `PlatformAuditLogs` row and one `SchoolAuditLogs` row in that school, written transactionally — see the "Platform support audit insertion" subsection under Security considerations for the full requirements.

Keys/indexes: PK `id`; the new `corrects_audit_log_id` FK; index `(occurred_at DESC)`; partial index `(affected_school_id, occurred_at DESC) WHERE affected_school_id IS NOT NULL`.

---

## 15. Shared audit infrastructure (architectural note)

`SchoolAuditLogs` and `PlatformAuditLogs` are specified here because the identity/tenancy domain is the first domain being designed, but audit logging itself is infrastructure the whole modular monolith depends on. Every domain named in source of truth §6 that performs a sensitive action needs to write audit events: student records ([`people-domain-model.md`](./people-domain-model.md)), fee structures and adjustments ([`fees-domain-model.md`](./fees-domain-model.md)), payments and receipts ([`payments-receipts-domain-model.md`](./payments-receipts-domain-model.md)), data exports ([`export-domain-model.md`](./export-domain-model.md)), and subscription billing ([`subscription-billing-domain-model.md`](./subscription-billing-domain-model.md)) — all now specified, each reusing this same shared audit service rather than inventing its own.

The expected conceptual shape:

```
Domain Service  →  Shared Audit Service  →  Appropriate Audit Log(s)
(e.g. Payments)     (one call site,          (SchoolAuditLogs and/or
                      not duplicated             PlatformAuditLogs,
                      per domain)                 chosen by context)
```

The shared audit service's job is to be the single place that knows how to write an audit row correctly — which table, which actor column, respecting the actor-exclusivity rule, the new correction-linking column, and the platform-support dual-write behavior — so that individual domain services call one well-defined interface instead of each re-implementing audit-row insertion.

**Not designed here**: the shared audit service's interface, its package location, and how individual future domains will call it.

---

## Security considerations

This section consolidates the security-relevant requirements referenced throughout the entity list above.

### Tenant isolation

Enforced in layers: (1) application-level scoping from a trusted server-side session, never a client-supplied `school_id`; (2) composite foreign keys wherever a school-owned row references another — now including `SchoolAuditLogs.corrects_audit_log_id` in addition to the actor reference and both `UserRoles` references; (3) Row-Level Security, detailed below, as a database-level backstop independent of application code correctness. No UUID, foreign key, or application-level check is treated as a substitute for RLS.

### School and platform identity separation

`Users`/`Roles`/`Permissions` (school domain) and `PlatformUsers`/`PlatformRoles`/`PlatformPermissions` (platform domain) are entirely separate table families with no shared identity, no shared role vocabulary, and no shared permission catalogue. This separation is structural, not just a naming convention.

### Role-based authorization and permission enforcement

Authorization is checked by permission, not by role name. A role is a named bundle of permissions; authorization checks query "does this user's permission set include X," not "does this user have role Y."

### Row-Level Security (RLS)

Required, additional to application-level tenant scoping. Four distinct database access contexts:

1. **School application context** — strictly tenant-scoped; active `school_id` established per transaction.
2. **Platform application context** — does not receive blanket school-data access merely by being the platform application; genuine support access goes through the explicit, narrow, audited path described below.
3. **Background worker context** — establishes the correct tenant context for whatever school's job it is processing.
4. **Migration/administrative context** — the only context permitted to bypass RLS; uses a distinct database role, never embedded in application runtime configuration.

**Fail-closed requirement.** Missing tenant context must deny access, never default to showing everything.

**Database role boundaries.** The application role must not own protected tables, must not be a superuser, and must have `FORCE ROW LEVEL SECURITY` on every school-owned table.

**Tenant context must not be a casual session variable.** Must be scoped to a single transaction (e.g. `SET LOCAL`), set/cleared centrally in the database-access layer, and tested under pooling and concurrency.

### Platform support access threat model

RLS evaluates whatever tenant context the database transaction was given; it has no way to know, on its own, whether that context was correctly and legitimately established. If the application layer establishes the wrong school's context, RLS will permit access to that school, because a valid context was presented. Six requirements for the eventual mechanism (none implemented here):

1. A single centralized service initiates platform support access — no ad hoc code path may do so.
2. The requested school is validated against the authenticated platform user's actual permissions before any tenant context is established.
3. Access is scoped to exactly the one validated school and to the specific permitted operations (view-only vs. modify, per permission category).
4. Access duration and expiration are enforced — source of truth §4.4 already requires support access be "explicit, time-limited and auditable."
5. Unauthorized tenant-context establishment is prevented by centralization (point 1) and detected via the audit trail (dual recording, below).
6. Database access is restricted to the approved operation — not the same broad grant used for ordinary tenant-scoped traffic.

RLS does not independently verify that a platform user held the right permission, nor that a support session was legitimately opened — the application is entirely responsible for the context it hands to RLS.

### Platform support audit insertion

Because `SchoolAuditLogs` is school-owned and RLS-protected, and the platform application must not receive unrestricted write access to school-owned tables:

- No unrestricted `SchoolAuditLogs` write grant for the platform application.
- Insertion is restricted to the one school the authorized support operation concerns, via the same validated/scoped tenant context from the threat-model subsection above.
- The mechanism does not grant unrestricted access to other school-owned tables.
- Insertion does not depend on an ordinary school user's identity — `actor_platform_user_id` is populated, `actor_user_id` is left null.
- Both audit rows (`PlatformAuditLogs` and `SchoolAuditLogs`) are written transactionally — if either fails, neither is left behind.

**Not decided here**: the exact database mechanism performing this cross-boundary insert — deferred along with the rest of the RLS SQL.

### Platform identity authentication vs. platform permission authorization vs. database-level access restriction

Three distinct layers: authentication (is this a real, active platform user), permission authorization (does this user hold the specific permission the action requires), and database-level access restriction (does the database itself permit this query against this school's rows, given whatever context it was handed). A request must pass all three; passing the third is not evidence the first two were correctly satisfied.

### Composite foreign keys (summary)

Applied to: `UserRoles.(school_id, user_id)`, `UserRoles.(school_id, assigned_by_user_id)`, `SchoolAuditLogs.(school_id, actor_user_id)`, and — new in this revision — `SchoolAuditLogs.(school_id, corrects_audit_log_id)`. Wherever Prisma cannot express a composite FK or `CHECK` constraint directly, the requirement is documented here for a custom SQL migration.

### Audit integrity (summary)

Covered under `SchoolAuditLogs` (§13) and `PlatformAuditLogs` (§14): actor-reference composite FKs, the exact actor-exclusivity `CHECK` semantics, append-only enforcement, the new correction-linking column, and the transactional dual-recording/restricted-insertion requirements for platform support access.

### Privileged database access (summary)

A non-superuser, non-owning application role with forced RLS; a separate migration/administrative role; and, for platform support access to school data, a narrower, operation-scoped grant established only through the centralized, validated mechanism described above.

### What must never appear in audit context

Neither `SchoolAuditLogs.context` nor `PlatformAuditLogs.context` may contain: plaintext passwords, password hashes, password-reset or invitation/activation tokens, session tokens, API keys or other bearer credentials, full payment card numbers or other sensitive payment-instrument details, or any personal/financial data beyond what is needed to describe that the action happened. (The invitation/activation-token restriction is stated explicitly here per the §8 platform-lifecycle correction, since account provisioning and activation are exactly the kind of event likely to be audited.)

**Not done in this revision**: the actual RLS policy SQL; the specific mechanism for setting transaction-local tenant context; the specific database roles/grants; the centralized platform-support-access service's interface, implementation, and expiration mechanism; the specific cross-boundary audit-insertion mechanism; and the specific invitation/activation delivery mechanism for either `Users` or `PlatformUsers`.

---

## F. Field-level integrity requirements

| Field | Requirement | Enforcement level |
|---|---|---|
| `SchoolSettings.academic_year_start_month` | Must be between 1 and 12 when populated | **Both.** A `CHECK (academic_year_start_month BETWEEN 1 AND 12)` constraint plus application-level (Zod) validation. |
| `Schools.country_code` | Must be a valid ISO 3166-1 alpha-2 code | **Application level**, against a known-good reference list; a database check is not recommended since the reference list isn't fixed schema-shape data. |
| `SchoolSettings.currency_code` | Must be a valid ISO 4217 code | **Application level**, same reasoning. |
| `Schools.slug` | Must follow a consistent normalized lowercase format | **Both.** Application-level normalization at generation/submission time, plus a database `CHECK` pattern-match backstop, since `slug` may be security-relevant for login tenant resolution (§3/§12 item 3). |
| `Schools.status_changed_at` | Must be updated whenever `status` changes | **Application level**, via the centralized lifecycle-transition service (§1); a database trigger is a possible additional backstop, not required. |

---

## Decision register

| Decision | Current position | Status | Impact |
|---|---|---|---|
| Primary-key convention: UUID for main tables, composite for join tables | Stated explicitly in the conventions section | **Confirmed, wording corrected** (revision 4) | Documentation-only correction; no schema change, since join tables already used composite PKs in their individual descriptions |
| `Users` rows exist only for people actually being provisioned for login | No `Users` row for a person with no login need; domain profiles (`Teachers`, `Staff`, etc.) are independent entities | **Confirmed, scoping corrected** (revision 4) | Removes the previously-described "no identifier at all" `Users` state; narrows `email` nullability to a placeholder for a possible future alternate method only |
| `Users`/`PlatformUsers` status–credential combinations | Explicit table in §3; `ACTIVE` requires non-null `email` and `password_hash`; `SUSPENDED`/`DEACTIVATED` blocked by status, not credential nullness | **Confirmed, contingent on §12 item 2** (revision 4) | Clarifies implementation requirements *if* email/password is adopted; does not resolve item 2 |
| `PlatformUsers.password_hash` is nullable | Corrected from "required" to nullable while `status = INVITED` | **Confirmed — bug fix** (revision 4) | Resolves an internal inconsistency (required column vs. an `INVITED` status that by definition precedes password creation) |
| Audit corrections use an explicit `corrects_audit_log_id` self-reference (Option A) | Composite self-referencing FK on `SchoolAuditLogs`; plain self-referencing FK on `PlatformAuditLogs` | **Confirmed** (revision 4) | Requires a custom SQL migration for the composite self-FK on `SchoolAuditLogs`; schema-design decision, not a product-owner item |
| School roles are global and fixed in v1 (no custom roles) | `Roles` has no `school_id`; exactly five seeded rows | **Confirmed** (revision 2) | Unchanged |
| `UserRoles`/`SchoolAuditLogs` actor references use composite FKs | `(school_id, x) REFERENCES Users(school_id, id)` | **Confirmed** (revision 2) | Unchanged |
| Audit actor exclusivity — exact semantics | Four-row validity table in §13 | **Confirmed** (revision 3) | Unchanged |
| Audit logs are append-only | No `UPDATE`/`DELETE` grants or RLS policies | **Confirmed** (revision 2) | Unchanged |
| Platform support access is dual-recorded, transactionally | One `PlatformAuditLogs` + one `SchoolAuditLogs` row, same transaction | **Confirmed requirement; insertion mechanism unresolved** | See §12 item 10 |
| RLS does not verify platform-access authorization on its own | Six requirements for the eventual support-access mechanism | **Confirmed as a documented limitation/requirement** (revision 3) | Unchanged |
| Platform permission catalogue separates aggregate view / sensitive-record view / modification | Three required categories, keys pending | **Confirmed requirement, catalogue pending** | Unchanged |
| School registration: self-service vs. platform-provisioned | Two approaches documented, neither chosen | **Unresolved** — §12 item 1 | Unchanged |
| v1 authentication method is email + password (school and platform) | Proposed default | **Confirmed** (revision 5) | §12 item 2 resolved |
| Tenant resolution at login | Three approaches documented | **Confirmed: school-specific login URLs** (revision 5) | §12 item 3 resolved |
| Currency configurability | Column exists either way; configurability undecided | **Unresolved** — §12 item 4 | Unchanged |
| Timezone configurability | Column exists either way; configurability undecided | **Unresolved** — §12 item 5 | Unchanged |
| Final school permission catalogue | Not invented | **Unresolved** — §12 item 6 | Unchanged |
| Final platform permission catalogue | Three required categories specified; full catalogue not invented | **Unresolved** — §12 item 7 | Unchanged |
| Platform custom roles | Not supported now; whether ever supported is open | **Unresolved** — §12 item 8 | Unchanged |
| Platform support-access approval/time-limiting workflow | Principles confirmed; workflow and service mechanics not designed | **Unresolved** — §12 item 9 | Unchanged |
| Cross-boundary audit insertion mechanism | Requirements specified; specific database mechanism not chosen | **Unresolved** — §12 item 10 | Unchanged |

---

## 12. Decisions — item numbering preserved across revisions for cross-reference stability (e.g. from GitHub issues)

1. **School registration** — **unresolved**: can schools self-register, or must every school be created directly by a platform administrator?
2. **Authentication method** — **resolved, revision 5: email and password**, exclusively, for both school `Users` and `PlatformUsers`. No other/additional method in v1.
3. **Login-time tenant resolution** — **resolved, revision 5: school-specific login URLs** (subdomain/path segment derived from `Schools.slug`), not a school code entered at login or an email-first lookup.
4. **Currency configurability** — **unresolved**: fixed to GHS platform-wide, or configurable per school?
5. **Timezone configurability** — **unresolved**: fixed to `Africa/Accra`, or configurable per school?
6. **Final school permission catalogue** — **unresolved**: the complete set of `Permissions.key` values and default role assignments.
7. **Final platform permission catalogue** — **unresolved**: the complete set of `PlatformPermissions.key` values, beyond the three required categories.
8. **Platform custom roles** — **unresolved**: will platform roles ever extend beyond the three seeded rows?
9. **Platform support-access workflow** — **unresolved**: the exact request/approval/time-limiting/expiration process and its centralized service design.
10. **Cross-boundary audit insertion mechanism** — **unresolved**: the specific database-level mechanism by which authorized platform support writes its `SchoolAuditLogs` row.

Items 1 and 4–10 remain open; recommendations stated elsewhere in this document for those items remain recommendations until the product owner confirms them here.

---

## Change summary (revision 3 → revision 4)

**What changed:**

- **Primary-key conventions corrected.** The conventions section now explicitly distinguishes UUID primary keys on main entity tables from composite primary keys on join tables (`UserRoles`, `RolePermissions`, `PlatformUserRoles`, `PlatformRolePermissions`), resolving an inconsistency between the conventions paragraph and the join tables' own (already-correct) descriptions.
- **`Users` scoping corrected.** A `Users` row now exists only when an authentication account is actually being provisioned, not as a default side effect of a role assignment. Domain profiles (`Teachers`, `Staff`, etc.) are confirmed independent of authentication identities. This removes the previously-described "no authentication identifier at all" `Users` state and narrows `email` nullability to a placeholder for a possible future alternate authentication method only.
- **`Users` status/credential combinations made explicit.** Added a four-row table in §3 covering `INVITED`/`ACTIVE`/`SUSPENDED`/`DEACTIVATED` against `email`/`password_hash` presence, explicitly confirming `ACTIVE` requires both non-null, and that `SUSPENDED`/`DEACTIVATED` are blocked by `status`, not by credential nullness.
- **`PlatformUsers.password_hash` bug fixed.** Changed from required (non-null) to nullable while `status = INVITED`, resolving the inconsistency flagged in review (a required column that contradicted the existence of an `INVITED` status, which by definition precedes password creation). Added an explicit platform invitation lifecycle mirroring the `Users` one, plus explicit non-authentication requirements for `INVITED`/`SUSPENDED`/`DEACTIVATED`.
- **Audit correction relationship added.** Evaluated Option A (explicit `corrects_audit_log_id` self-reference) against Option B (implicit convention in `context`) and adopted Option A, specifically because only an explicit foreign key can carry the same-school guarantee this document requires elsewhere. Added `corrects_audit_log_id` to `SchoolAuditLogs` (composite, self-referencing, tenant-safe) and to `PlatformAuditLogs` (plain self-referencing).
- Updated the ER diagram to include `corrects_audit_log_id` on both audit tables and to show `PlatformUsers.password_hash` as nullable.
- Updated the decision register and §12 to reflect the above; no previously-unresolved item was resolved by this revision, and one new confirmed-but-scoped-to-this-document decision (audit correction via Option A) was added as a schema design choice rather than a product-owner item, since it was presented as a design choice between two explicit options rather than a business/product question.

**Why it changed**: review identified a genuine internal inconsistency (`PlatformUsers.password_hash` required alongside an `INVITED` status that cannot have a password yet) that needed a straightforward fix, a documentation inconsistency in the PK conventions that could mislead implementation, an under-specified audit-correction mechanism that the append-only requirement depended on without actually defining, and an opportunity to state the `Users` authentication-state combinations precisely enough that "can an `ACTIVE` account have a null email" has one unambiguous answer instead of being left to inference.

**What remains unresolved**: the same ten items in §12 as revision 3 — items 1–9 unchanged in substance, item 10 unchanged. Nothing in this revision resolves any of them; all corrections here are internal consistency fixes and one schema-design choice made within the document's own stated scope.

**Deliverables for this revision**: this complete revision 4 document; the updated Mermaid ER diagram below; the updated decision register above; this change summary; and the unchanged list of ten items in §12 still requiring product-owner approval.

---

## Change summary (revision 4 → revision 5)

**What changed:**

- **§12 item 2 (authentication method) resolved.** Confirmed: email and password, exclusively, for both `Users` and `PlatformUsers`, in v1. No other/additional method.
- **§12 item 3 (login-time tenant resolution) resolved.** Confirmed: school-specific login URLs (subdomain/path segment derived from `Schools.slug`) resolve the school before the login form is submitted, not a school code entered on a shared form or an email-first cross-school lookup.
- Updated the "Authentication design notes" section (§3) from "v1 proposal, not yet approved" to confirmed, and removed the now-resolved caveats tied to those two items elsewhere in §3.
- Updated the decision register and §12 to reflect both resolutions. §12's numbering is preserved (not renumbered down to eight items) since items 2 and 3 are referenced by number elsewhere, including GitHub issues tracking implementation work.

**Why it changed**: issue #14 (implement v1 authentication) was blocked on these two product decisions; the product owner confirmed both rather than leaving implementation to guess at them.

**What remains unresolved**: items 1, 4–10 — unchanged in substance from revision 4.

**Deliverables for this revision**: this complete revision 5 document; the updated decision register above; this change summary; and the now-eight-item list of what still requires product-owner approval (§12, items 1 and 4–10).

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
    SCHOOL_AUDIT_LOGS ||--o{ SCHOOL_AUDIT_LOGS : "corrects (same-school only, composite FK, nullable)"
    PLATFORM_AUDIT_LOGS ||--o{ PLATFORM_AUDIT_LOGS : "corrects (nullable)"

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
        text email "required in practice - see lifecycle notes"
        text password_hash "nullable while INVITED, required for ACTIVE"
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
        uuid user_id FK "composite with school_id, PK"
        uuid role_id FK "PK"
        uuid assigned_by_user_id FK "composite with school_id, nullable"
    }
    ROLE_PERMISSIONS {
        uuid role_id FK "PK"
        uuid permission_id FK "PK"
    }
    PLATFORM_USERS {
        uuid id PK
        text email UK
        text password_hash "nullable while INVITED, required for ACTIVE"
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
        uuid platform_user_id FK "PK"
        uuid platform_role_id FK "PK"
    }
    PLATFORM_ROLE_PERMISSIONS {
        uuid platform_role_id FK "PK"
        uuid platform_permission_id FK "PK"
    }
    SCHOOL_AUDIT_LOGS {
        uuid id PK
        uuid school_id FK
        uuid actor_user_id FK "composite with school_id, nullable, mutually exclusive with actor_platform_user_id"
        uuid actor_platform_user_id FK "nullable, mutually exclusive with actor_user_id"
        uuid corrects_audit_log_id FK "composite with school_id, nullable, self-referencing"
        text action
        timestamptz occurred_at "no updated_at - immutable"
    }
    PLATFORM_AUDIT_LOGS {
        uuid id PK
        uuid actor_platform_user_id FK "nullable - null means system event"
        uuid affected_school_id FK "nullable"
        uuid corrects_audit_log_id FK "nullable, self-referencing"
        text action
        timestamptz occurred_at "no updated_at - immutable"
    }
```

Diagram notes:

- Both audit-log entity boxes now include `corrects_audit_log_id`, annotated as nullable and self-referencing (composite with `school_id` on `SCHOOL_AUDIT_LOGS`, plain on `PLATFORM_AUDIT_LOGS`), with a corresponding self-referencing relationship edge on each.
- `PLATFORM_USERS.password_hash` is now annotated "nullable while INVITED, required for ACTIVE," matching the corrected §8 lifecycle, instead of implying an unconditional requirement.
- `USERS.email` is annotated "required in practice" rather than a bare nullable column, reflecting the §3 scoping correction (every `Users` row that exists represents someone actually being provisioned, so email is present in every currently-designed case).
- Composite-PK join tables (`USER_ROLES`, `ROLE_PERMISSIONS`, `PLATFORM_USER_ROLES`, `PLATFORM_ROLE_PERMISSIONS`) now mark their key columns `PK` directly on the relevant fields, rather than relying on the entity box alone to convey that there is no separate surrogate key.
- No relationship edge implies school-owned or custom `Roles`; the `PlatformUsers → Schools` edge remains specifically the status-changing relationship.
