# Git and Change Management

## Branches

- `main` is the only long-lived branch and must always build.
- Work happens on short-lived branches: `feat/<topic>`, `fix/<topic>`, `chore/<topic>`,
  `docs/<topic>`.
- No direct commits to `main` once collaboration begins; use pull requests.

## Commits

Use Conventional Commits:

```
<type>(<scope>): <short imperative summary>

<body — why the change exists, constraints, trade-offs>

<footer — references, breaking changes>
```

Allowed types: `feat`, `fix`, `refactor`, `perf`, `test`, `docs`, `build`, `ci`, `chore`, `revert`.

Scopes follow the repository areas: `web`, `android`, `supabase`, `contracts`, `docs`, `repo`, `ci`.

Examples:

```
feat(web): add foundation status page
build(android): pin Gradle wrapper and version catalog
docs(adr): record database privilege defaults
```

## Pull requests

A pull request states:

1. **What** changed and **why**.
2. **How** it was verified (commands and results).
3. **Risk** and rollback approach.
4. **Screenshots** for visible web or Android changes.

Keep pull requests focused. A reviewer must be able to verify the change from the description and
the diff alone.

## Versioning

- Product versions follow Semantic Versioning once there is a release.
- The Android `versionCode` increments monotonically per published build.
- Database migrations are append-only and never edited after being applied to a shared environment.

## Repository hygiene

- Do not commit generated output (`dist/`, `build/`, `.gradle/`), IDE state, or local environment files.
- Do not rewrite published history.
- Do not commit secrets; if one is committed, rotate it and treat the history as compromised.

## Phase gate

This step (Phase 01, Step 01) stops at repository foundation. Committing, pushing, creating branches,
and enabling CI require explicit owner authorization and are intentionally not performed here.
