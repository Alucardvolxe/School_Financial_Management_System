# Identity & tenancy domain model — entity specification (for review)

Status: **Proposed — pending review.** This is the planning task called out in [SOURCE_OF_TRUTH.md §15](./SOURCE_OF_TRUTH.md#15-immediate-next-planning-task). Nothing here is implemented yet. No Prisma schema should be generated from this until it is reviewed and the open questions below are resolved (see also source of truth §12).

Scope: `Schools`, `SchoolSettings`, `Users`, `Roles`, `Permissions`, `UserRoles`, `RolePermissions`, `PlatformUsers`, `PlatformRoles`, `PlatformPermissions`, `PlatformUserRoles`, `PlatformRolePermissions`, `SchoolAuditLogs`, `PlatformAuditLogs`.

Conventions used below:
- All primary keys are UUID (`id uuid default gen_random_uuid()`), generated application- or database-side — avoids sequential IDs leaking tenant cardinality across schools.
- All tables have `created_at timestamptz not null default now()` and `updated_at timestamptz not null default now()`. Omitted from per-entity lists below for brevity except where a different lifecycle field matters.
- "School-owned" tables carry `school_id` and are RLS-protected. Platform tables are never school-owned and are not subject to school RLS policies (platform identity must not depend on a school record — source of truth §4.1).

---

## 1. `Schools`

The tenant root. Not itself school-scoped (it *is* the scope).

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Display name |
| `slug` | text | yes | Unique, URL-safe, used in subdomain/path routing if needed |
| `status` | enum `SchoolStatus` | yes | `PENDING_APPROVAL`, `ACTIVE`, `SUSPENDED`, `DEACTIVATED` — default `PENDING_APPROVAL` (pending §12 "School registration" decision; if self-registration is disallowed, default may become `ACTIVE` on platform-created schools) |
| `status_reason` | text | no | Why the school is in its current status (e.g. suspension reason) |
| `status_changed_at` | timestamptz | no | |
| `status_changed_by_platform_user_id` | uuid (FK → `PlatformUsers.id`) | no | Who changed lifecycle status |
| `country_code` | text (ISO 3166-1 alpha-2) | yes | Needed before currency/timezone defaults can be set per §12 |
| `created_at`, `updated_at` | timestamptz | yes | |

Keys/indexes: PK `id`; unique `slug`; index on `status` (platform dashboards filter by status).

Audit: creation, status transitions, and name/slug changes are `PlatformAuditLogs` events (actor = platform user, target = school).

RLS: not row-level secured itself — it is the tenant boundary. Only platform roles with the right permission may write to it; school users may read their own school's row (not others') via a policy keyed on the session's `school_id` claim.

Open question this raises (tracked in source of truth §12, not decided here): self-registration vs. platform-provisioned. The `PENDING_APPROVAL` default assumes self-registration is possible; if it's not, this field's default and the approval workflow simplify. **Do not implement the registration workflow until that's confirmed.**

---

## 2. `SchoolSettings`

One-to-one with `Schools`. Split out rather than columns on `Schools` so school-configurable preferences can grow without widening the core tenant table, and so defaults can be applied uniformly.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`, unique) | yes | One row per school |
| `currency_code` | text (ISO 4217) | yes | Default `GHS`, pending §12 "Currency" decision on whether this is configurable at all in v1 |
| `timezone` | text (IANA tz) | yes | Default `Africa/Accra`, pending §12 "Time zone" decision |
| `academic_year_start_month` | smallint | no | Used later by the academic domain; included here since it's a school-level setting, not stored yet elsewhere |
| `receipt_number_prefix` | text | no | Feeds Stage 6 receipt numbering (§12 "Receipt numbering" still unresolved — do not build numbering logic against this until that's decided) |

Keys/indexes: PK `id`; unique `school_id`.

RLS: school-owned; row visible/writable only to users whose session `school_id` matches.

---

## 3. `Users` (school identity domain)

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | yes | Tenant owner |
| `email` | text | no | Nullable — a `STUDENT`-role user may have no login identity at all; when a `Users` row doesn't exist for a student, the student record stands alone (see source of truth §6.3) |
| `password_hash` | text | no | Argon2id; null if the account has no password login (e.g. provisioned but not yet activated) |
| `full_name` | text | yes | |
| `status` | enum `UserStatus` | yes | `ACTIVE`, `INVITED`, `SUSPENDED`, `DEACTIVATED` |
| `last_login_at` | timestamptz | no | |

Keys/indexes: PK `id`; composite unique `(school_id, id)` (to support composite FKs from school-owned child tables per source of truth §5.3); unique `(school_id, email)` where `email is not null`.

Note: this table is **not** how `Students` are modeled — a `Users` row is created only when a person (teacher, staff, administrator, management, or later a student/parent) needs to log in. `Students` is a separate people-domain entity (out of scope for this pass; see source of truth §6.3) that may optionally reference a `Users.id` when a login is provisioned for them.

RLS: school-owned; standard tenant policy — readable/writable only within the matching `school_id` context. Writes to `password_hash` should go through a dedicated service, not generic row updates, so hashing is never bypassed.

---

## 4. `Roles` (school identity domain)

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid (FK → `Schools.id`) | no (nullable) | Null = system-defined global role template (`STUDENT`, `TEACHER`, `STAFF`, `ADMINISTRATOR`, `MANAGEMENT`); non-null = a school-specific custom role, if that's ever allowed |
| `name` | text | yes | |
| `is_system_role` | boolean | yes | True for the five confirmed initial roles; prevents deletion/rename of system roles |

Keys/indexes: PK `id`; unique `(school_id, name)` — note `school_id` nullable, so Postgres treats each null as distinct; acceptable since system-role uniqueness is enforced by seed data, not this constraint, OR use a partial unique index `(name) WHERE school_id IS NULL` for system roles plus `(school_id, name) WHERE school_id IS NOT NULL` for custom ones.

**Open question not in original §12 list, worth flagging:** the source of truth confirms the five role *concepts* but doesn't say whether schools may define additional custom roles beyond them. Modeled above to allow it (nullable `school_id`) without committing to building that feature yet. If custom roles are rejected, drop `school_id`/`is_system_role` and seed five fixed global rows.

RLS: global system rows (`school_id is null`) readable by all tenants, writable by no one but migrations/seed. School-specific rows follow standard tenant policy.

---

## 5. `Permissions` (school identity domain)

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `key` | text | yes | Stable machine key, e.g. `students.create`, `fees.adjustments.approve` — unique |
| `description` | text | yes | |
| `category` | text | no | Grouping for admin UI (e.g. `students`, `fees`, `payments`, `exports`) |

Keys/indexes: PK `id`; unique `key`.

Not tenant-scoped — permissions are a fixed, global catalogue shipped with the system (seed data via migration), not something schools define. This matches source of truth §4.2/§4.3's framing of roles as "groupings of permissions."

**Flag for the source of truth's unresolved list:** the exact permission catalogue itself is explicitly called out as undecided (§12 "School roles"). This table's shape doesn't depend on the catalogue's contents, so it can be built now; populating it is a separate, later task that needs that catalogue signed off first.

RLS: none needed — global reference data, read-only to all authenticated users, writable only by migrations.

---

## 6. `UserRoles`

Join table, `Users` ↔ `Roles`, many-to-many (a user may hold more than one role — source of truth §4.2).

| Field | Type | Required | Notes |
|---|---|---|---|
| `school_id` | uuid | yes | Denormalized from `Users.school_id` for composite FK + RLS, not just for lookup convenience |
| `user_id` | uuid | yes | FK → composite `(school_id, id)` on `Users` |
| `role_id` | uuid | yes | FK → `Roles.id` |
| `assigned_at` | timestamptz | yes | |
| `assigned_by_user_id` | uuid | no | FK → `Users.id`; audit of who granted the role |

Keys/indexes: PK `(user_id, role_id)`; composite FK `(school_id, user_id)` → `Users(school_id, id)` enforces the user belongs to the same school as this row claims — this is the tenant-safe-relationship pattern from source of truth §5.3, applied so a role assignment can never silently point at a user from a different school. Index on `(school_id, role_id)` for "who has this role" lookups.

RLS: school-owned, standard policy on `school_id`.

Audit: role grants/revocations are `SchoolAuditLogs` events.

---

## 7. `RolePermissions`

Join table, `Roles` ↔ `Permissions`, many-to-many.

| Field | Type | Required | Notes |
|---|---|---|---|
| `role_id` | uuid | yes | FK → `Roles.id` |
| `permission_id` | uuid | yes | FK → `Permissions.id` |

Keys/indexes: PK `(role_id, permission_id)`.

Not independently tenant-scoped: if `Roles` supports school-specific custom roles (open question above), a school-specific role's permission assignments are reachable only through that role's own RLS-protected row, so this join table doesn't need its own `school_id` column — access is gated by whether the caller can read the parent `role_id`. If custom roles are rejected and all roles are global, this table is pure global reference/config data, writable only by platform-level role administration, not by school users at all.

---

## 8. `PlatformUsers`

Mirrors `Users` but for the platform identity domain — intentionally **not** a subtype or extension of `Users`, and has no `school_id` at all (source of truth §4.1: platform identities must not depend on a school record).

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `email` | text | yes | Unique, not nullable — platform users always have login credentials (no "staff without login" case applies here) |
| `password_hash` | text | yes | Argon2id |
| `full_name` | text | yes | |
| `status` | enum `PlatformUserStatus` | yes | `ACTIVE`, `INVITED`, `SUSPENDED`, `DEACTIVATED` |
| `last_login_at` | timestamptz | no | |

Keys/indexes: PK `id`; unique `email`.

RLS: platform tables are not tenant-partitioned by school, so school RLS policies don't apply here at all. Access is controlled purely by platform-role authorization in the application layer (and, if the platform app shares infrastructure defenses, a separate "platform schema/role can't read school tenant tables and vice versa" boundary — not classic RLS, but the same principle of least privilege at the database-role level, per §5.2's requirement that the DB role used by app traffic can't bypass policy).

---

## 9. `PlatformRoles`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `name` | text | yes | Unique — seeded: `PLATFORM_SUPERADMIN`, `PLATFORM_ADMIN`, `PLATFORM_SUPPORT` |
| `is_system_role` | boolean | yes | All three initial rows are system roles; whether custom platform roles are ever allowed is out of scope — nothing in the source of truth suggests they will be, so no nullable "owner" column is included here (unlike `Roles` above, where school-specific custom roles were at least plausible) |

Keys/indexes: PK `id`; unique `name`.

---

## 10. `PlatformPermissions`

Same shape and rationale as `Permissions` (§5), but a **separate, non-overlapping catalogue** — source of truth §4.3 is explicit that platform roles must stay in a separate role system from school roles, and that extends to the permission catalogue: a school permission key and a platform permission key must never be confused or share a table, since doing so would be exactly the kind of mixing §4.3 and the "must not" list in §14 forbid.

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `key` | text | yes | Unique, e.g. `schools.approve`, `schools.suspend`, `platform_users.manage`, `support.school_records.view` |
| `description` | text | yes | |
| `category` | text | no | |

Flag per source of truth §4.4: the catalogue needs entries that distinguish *viewing aggregate metrics* from *viewing an individual school's sensitive records* from *modifying an individual school's records* — these should be three distinct permission keys (or a documented key-naming scheme that separates them), not one broad "school access" permission, specifically so that routine platform monitoring doesn't imply sensitive-record access.

---

## 11. `PlatformUserRoles` / 12. `PlatformRolePermissions`

Structurally identical to `UserRoles`/`RolePermissions` but without any `school_id`/tenant dimension, since `PlatformUsers` has none.

`PlatformUserRoles`: PK `(platform_user_id, platform_role_id)`, FKs to `PlatformUsers.id` and `PlatformRoles.id`, plus `assigned_at`/`assigned_by_platform_user_id`.

`PlatformRolePermissions`: PK `(platform_role_id, platform_permission_id)`.

---

## 13. `SchoolAuditLogs`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `school_id` | uuid | yes | Tenant owner — every audit entry belongs to exactly one school |
| `actor_user_id` | uuid | no | FK → `Users.id`; null if the system itself performed the action (e.g. an automated job) |
| `actor_platform_user_id` | uuid | no | FK → `PlatformUsers.id`; populated when a platform user acted on this school's data via an authorized support workflow — this is exactly the "auditable, time-limited, explicit" support-access trail source of truth §4.4 requires. Exactly one of `actor_user_id` / `actor_platform_user_id` / neither (system) should be set, never both — enforce with a check constraint |
| `action` | text | yes | Stable action key, e.g. `student.created`, `fee_structure.updated`, `payment.voided` |
| `target_type` | text | yes | e.g. `Student`, `Payment`, `FeeStructure` |
| `target_id` | uuid | no | The affected row's id, where applicable |
| `context` | jsonb | no | Structured detail (before/after diffs, reason text) — must not contain secrets or full payment/card data per §5.4 |
| `occurred_at` | timestamptz | yes | default `now()` |

Keys/indexes: PK `id`; index `(school_id, occurred_at desc)` for timeline queries; index `(school_id, target_type, target_id)` for "history of this record" queries.

RLS: school-owned, standard tenant policy for reads; **inserts only**, no update/delete policy at all — audit rows must be immutable (append-only), enforced at the database level, not just by convention.

---

## 14. `PlatformAuditLogs`

| Field | Type | Required | Notes |
|---|---|---|---|
| `id` | uuid | yes | PK |
| `actor_platform_user_id` | uuid | no | FK → `PlatformUsers.id`; null only for genuinely systemic/automated platform events |
| `action` | text | yes | e.g. `school.approved`, `school.suspended`, `platform_user.role_assigned` |
| `target_type` | text | yes | e.g. `School`, `PlatformUser` |
| `target_id` | uuid | no | |
| `affected_school_id` | uuid | no | FK → `Schools.id`; set whenever the action concerns a specific school (approvals, suspensions, support access to that school's records), null for purely platform-internal actions |
| `context` | jsonb | no | |
| `occurred_at` | timestamptz | yes | default `now()` |

Keys/indexes: PK `id`; index `(occurred_at desc)`; index `(affected_school_id, occurred_at desc)` where not null, to answer "everything the platform has done touching school X" — which is itself a useful transparency/accountability view.

Insert-only, same as `SchoolAuditLogs`.

---

## ER diagram

```mermaid
erDiagram
    SCHOOLS ||--o| SCHOOL_SETTINGS : has
    SCHOOLS ||--o{ USERS : employs
    SCHOOLS ||--o{ ROLES : "may own (custom roles, open question)"
    SCHOOLS ||--o{ SCHOOL_AUDIT_LOGS : scopes
    SCHOOLS ||--o{ PLATFORM_AUDIT_LOGS : "is affected_school of"

    USERS ||--o{ USER_ROLES : has
    ROLES ||--o{ USER_ROLES : "assigned via"
    ROLES ||--o{ ROLE_PERMISSIONS : grants
    PERMISSIONS ||--o{ ROLE_PERMISSIONS : "granted via"

    PLATFORM_USERS ||--o{ PLATFORM_USER_ROLES : has
    PLATFORM_ROLES ||--o{ PLATFORM_USER_ROLES : "assigned via"
    PLATFORM_ROLES ||--o{ PLATFORM_ROLE_PERMISSIONS : grants
    PLATFORM_PERMISSIONS ||--o{ PLATFORM_ROLE_PERMISSIONS : "granted via"

    USERS ||--o{ SCHOOL_AUDIT_LOGS : "may act as"
    PLATFORM_USERS ||--o{ SCHOOL_AUDIT_LOGS : "may act as (support access)"
    PLATFORM_USERS ||--o{ PLATFORM_AUDIT_LOGS : "acts as"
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
        text email "nullable"
        text password_hash "nullable"
        enum status
    }
    ROLES {
        uuid id PK
        uuid school_id FK "nullable = system role"
        text name
        bool is_system_role
    }
    PERMISSIONS {
        uuid id PK
        text key UK
    }
    USER_ROLES {
        uuid school_id FK
        uuid user_id FK
        uuid role_id FK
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
        uuid actor_user_id FK "nullable"
        uuid actor_platform_user_id FK "nullable"
        text action
    }
    PLATFORM_AUDIT_LOGS {
        uuid id PK
        uuid actor_platform_user_id FK "nullable"
        uuid affected_school_id FK "nullable"
        text action
    }
```

## Questions this pass surfaces, beyond the source of truth's existing §12 list

1. **Custom school roles**: may a school define its own roles beyond the five system roles, or are roles strictly fixed? Modeled `Roles.school_id` as nullable to leave room, but this should be confirmed or rejected explicitly before Stage 1 implementation, since it changes the uniqueness-constraint design.
2. **Platform permission catalogue shape**: needs explicit entries separating aggregate-metric visibility from individual-school sensitive-record visibility from modification rights (source of truth §4.4's three-way distinction) — flagging this as a concrete requirement on top of the general "permission catalogue is undecided" note already in §12.
3. **Audit actor exclusivity**: `SchoolAuditLogs` having both a possible school-user actor and a possible platform-user actor on the same row needs a check constraint (exactly one, or neither for system actions) — a schema-level detail worth confirming during review rather than leaving to implementation-time judgment.

## Next steps

1. Review this entity set and the diagram — confirm, amend, or reject the two open modeling questions above (custom roles; audit actor exclusivity) in addition to the pre-existing §12 items this touches (school registration/lifecycle, school roles catalogue, platform roles catalogue, currency, time zone).
2. Only after review, translate this into the first Prisma schema (source of truth §15's stated gate) and accompanying RLS SQL migrations (source of truth §5.2).
3. Do not proceed to Stage 0 repository scaffolding being blocked on this — scaffolding and this schema review can happen in parallel per source of truth §12's closing note, but no Prisma schema or migration should be written from this document until it's been reviewed.
