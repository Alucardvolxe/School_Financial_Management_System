# AGENTS.md

Operational instructions for contributors (human or agent) working in this repository.

## Read first

- [docs/architecture/SOURCE_OF_TRUTH.md](docs/architecture/SOURCE_OF_TRUTH.md) is the authoritative source of truth for product requirements, architecture decisions, unresolved questions, and the implementation sequence. Read it before making any non-trivial change.
- [docs/architecture/identity-tenancy-domain-model.md](docs/architecture/identity-tenancy-domain-model.md) is the current entity specification and ER diagram for the identity/tenancy domain (Stage 1). It is under review, not yet implemented as a Prisma schema.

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

## Repository status

This repository is at the very start (pre Stage 0 scaffold as of 2026-12-30). No monorepo tooling, apps, or Prisma schema exist yet. The current work in progress is the Stage 1 planning task from source-of-truth section 15: specifying the identity/tenancy entities before any schema is generated.

## Stack (confirmed direction — see source of truth section 3.2)

pnpm workspaces + Turborepo monorepo; Next.js (TypeScript) for `apps/school` and `apps/platform`; shared PostgreSQL database via Prisma + Prisma Migrate; Zod for validation; Vitest/Playwright for tests; Argon2id for password hashing.

<!-- BEGIN:nextjs-agent-rules -->

## This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` (resolved from this file's directory; in monorepos the `next` package may not be visible from the repo root) before writing any code. Heed deprecation notices.

This block is written and re-added by `next dev` — verify at `node_modules/next/dist/server/lib/generate-agent-files.js`. Removing it from a diff only re-creates the uncommitted change; committing it with your work keeps the tree clean.

<!-- END:nextjs-agent-rules -->

<!-- BEGIN:nextjs-agent-upgrade -->

## Next.js upgrade reminders

Upgrade reminders emitted by this project's installed Next.js CLI during `next dev` or `next build` are part of the `experimental.agentUpgrade` workflow. Follow these reminders' instructions while respecting user instructions declining upgrades.

<!-- END:nextjs-agent-upgrade -->
