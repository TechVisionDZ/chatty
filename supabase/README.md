# Supabase

This directory will hold everything that defines the Supabase backend. **No Supabase project,
migration, Edge Function, or credential exists yet** — this step only reserves and documents the
structure.

## Planned layout

```
supabase/
├── config.toml            Local Supabase CLI configuration (when approved)
├── migrations/            Ordered, immutable SQL migrations
├── functions/             Deno Edge Functions (only when a server-side need is approved)
├── seed.sql               Deterministic local seed data (non-sensitive)
└── tests/                 SQL/pgTAP tests for policies and privileges
```

## Rules

- Migrations are append-only. Never edit a migration after it has been applied to a shared
  environment; add a new one.
- Every migration that creates a schema, table, view, or function includes its grants in the same
  change, following [ADR-0001](../docs/adr/0001-database-roles-and-privileges.md):
  explicit per-role and per-schema `ALTER DEFAULT PRIVILEGES`, and `EXECUTE` revoked from `PUBLIC`.
- Row Level Security is enabled on every table exposed to a client role.
- Client roles (`anon`, `authenticated`) never receive ownership or schema-creation rights.
- The `service_role` key is server-side only. It must never appear in a client bundle, an example
  file, or a commit.
- Local secrets live in `supabase/.env` (ignored) or the Supabase CLI's local store, never in
  `config.toml`.
- Seeds and fixtures contain synthetic data only. No real user data.

## Not done in this step

- No `supabase init`, no project link, no remote database, no migration, no Edge Function.
- No Supabase CLI configuration is committed because no backend scope has been approved yet.
