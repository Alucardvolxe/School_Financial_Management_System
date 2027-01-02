# AGENTS.md

Operational instructions for contributors (human or agent) working in this repository.

## Read first

- [docs/architecture/SOURCE_OF_TRUTH.md](docs/architecture/SOURCE_OF_TRUTH.md) is the authoritative source of truth for product requirements, architecture decisions, unresolved questions, and the implementation sequence. Read it before making any non-trivial change.
- [docs/architecture/identity-tenancy-domain-model.md](docs/architecture/identity-tenancy-domain-model.md) is the confirmed (revision 5) entity specification for the identity/tenancy domain — implemented in `prisma/schema/identity-tenancy.prisma`.
- [docs/architecture/api-conventions.md](docs/architecture/api-conventions.md) is the confirmed convention for every domain module built from here on: layering, tenant context (`withTenantContext`/`getTenantPrisma`), authentication, authorization, and error handling. Read it before adding any route handler.
- [docs/database/role-bootstrap.md](docs/database/role-bootstrap.md) documents the `app_role`/`migrations_role` setup RLS enforcement depends on, and the manual bootstrap step required on hosts that restrict `CREATE ROLE`.
- Work is tracked as GitHub issues, one epic per domain (#1–#9) with concrete sub-issues underneath. Check open issues before starting new work rather than re-deriving the backlog.

## Ground rules

1. Treat items marked **Confirmed** in the source of truth as requirements. Treat **Proposed**/**Recommended** items as guidance, not fact.
2. Do not invent business rules. If a decision in the source of truth's "Unresolved decisions" table affects your task, stop and ask rather than guessing.
3. Work in small, reviewable, tested stages — follow the stage sequence in the source of truth (section 11) unless told otherwise.
4. Inspect the existing repository before changing it. Never assume it's empty or overwrite existing work without checking.
5. Never bypass tenant checks or Row-Level Security for convenience, trust a client-supplied `school_id`, mix platform and school roles, put business rules in UI components, silently rewrite historical financial records, or use floating-point math for money (use `Decimal`).
6. Apply the Single Responsibility Principle at module, service and function level — see source of truth §3.6 for what this means concretely in this codebase (one domain per module, split services by responsibility rather than by request shape, no function that validates + applies a business rule + persists in one body). Don't invoke it to justify splitting things that have no independent reason to change — that's "avoid unnecessary abstractions" (also §3.6), not SRP.
7. Every schema change goes through a Prisma migration, version-controlled, reviewed. No manual production schema edits.
8. Add or update tests for business rules and security boundaries you touch. Tenant isolation and financial correctness are non-negotiable test areas (source of truth sections 10.1–10.2).
9. Update documentation when architecture or behavior changes.
10. Every issue's work happens on its own branch off `master`, goes through a PR, and gets reviewed (`/code-review`, medium effort — fix what it finds) before merging. Never push implementation work directly to `master`.

## Repository status

Past the initial scaffold. A single Next.js app (App Router, TypeScript) backs both the school-facing and platform-facing surfaces — not the monorepo/two-app split originally sketched in source-of-truth §3.2; see issue #13 for why. The Prisma schema (`prisma/schema/*.prisma`) and a raw-SQL migration pass (composite FKs, constraints, Postgres RLS) are implemented for the identity/tenancy domain, along with tenant-context plumbing, authentication, and authorization middleware (issues #10–#15). Work is organized as a GitHub issues backlog: one epic per domain (#1–#9), with concrete sub-issues breaking down infra (#1) and, as each domain starts, the domain epics too. Other domains (people, academic management, fees, payments/receipts, subscription billing, import, export) have confirmed domain-model docs but no implementation yet.

## Stack (confirmed — see source of truth section 3.2 for the original direction, and issue #13 for where implementation diverged from it)

npm; single Next.js 16 (TypeScript, App Router, Turbopack) app — route handler → service → repository → Prisma layering (see api-conventions.md); one PostgreSQL database via Prisma + Prisma Migrate, with hand-written raw-SQL migrations for constraints/triggers/RLS that Prisma's schema language can't express; Vitest for tests (no Playwright yet); Argon2id (`@node-rs/argon2`) for password hashing; `jose` for session JWTs. Zod for validation is still the confirmed direction but not yet added as a dependency or used in any route.

<!-- BEGIN:nextjs-agent-rules -->

## This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` (resolved from this file's directory; in monorepos the `next` package may not be visible from the repo root) before writing any code. Heed deprecation notices.

This block is written and re-added by `next dev` — verify at `node_modules/next/dist/server/lib/generate-agent-files.js`. Removing it from a diff only re-creates the uncommitted change; committing it with your work keeps the tree clean.

<!-- END:nextjs-agent-rules -->

<!-- BEGIN:nextjs-agent-upgrade -->

## Next.js upgrade reminders

Upgrade reminders emitted by this project's installed Next.js CLI during `next dev` or `next build` are part of the `experimental.agentUpgrade` workflow. Follow these reminders' instructions while respecting user instructions declining upgrades.

<!-- END:nextjs-agent-upgrade -->
