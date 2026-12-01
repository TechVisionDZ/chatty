# ADR-0001 — Database Roles, Schemas, and Default Privileges

- **Status:** Accepted (baseline ADR Revision 3.1 with the owner-approved clarification)
- **Date:** 2026-12-01
- **Scope:** Supabase Postgres security model. No database objects are created in Phase 01,
  Step 01; this record fixes the rules that future migrations must follow.

## Context

Supabase projects expose Postgres through multiple entry points: the `anon` and `authenticated`
roles used by clients, service-level roles used by trusted server code, and internal roles owned by
the platform. Postgres defaults are permissive in places: `PUBLIC` receives `EXECUTE` on new
functions, and default privileges depend on the role that created an object.

Relying on implicit defaults produces two systemic risks:

1. A function created without an explicit grant can be executed by any role, including `anon`.
2. A schema created by a different role than the one that later creates objects may not inherit the
   intended grants.

The approved architecture baseline resolves this by making grants explicit per role and per
schema, and by revoking `EXECUTE` from `PUBLIC` by default.

## Decision

1. **Explicit schema ownership.** Every application schema is created and owned by a dedicated,
   non-login owning role. Migrations run as that owner; clients never own objects.
2. **Explicit default privileges.** For each `(role, schema)` pair, `ALTER DEFAULT PRIVILEGES` is
   configured explicitly and separately. There are no blanket grants across schemas.
3. **`EXECUTE` is revoked from `PUBLIC`.** Every environment applies
   `ALTER DEFAULT PRIVILEGES ... REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC` and revokes existing
   `PUBLIC` execution rights over security-definer functions. `EXECUTE` is then granted only to the
   roles that need a given function.
4. **Least privilege for client roles.** `anon` receives no table privileges by default;
   `authenticated` receives only the operations its features require, enforced additionally by Row
   Level Security. `service_role` is server-only and is never exposed to a client application.
5. **No privileged keys in clients.** Client builds use only the Supabase publishable (client-safe)
   key. Service-role keys stay in server-side infrastructure or CI secret storage.
6. **Grants are part of the migration.** Any migration that creates a schema, function, table, or
   view also contains the matching grants and default-privilege statements in the same change.

## Consequences

- Every future migration is slightly longer because grants are explicit. This is intentional.
- Adding a new role requires a deliberate review of default privileges per schema.
- Function-level access is allow-list based rather than open by default.
- Security review can audit a repository diff for grants instead of trusting platform defaults.

## Compliance checklist for future migrations

- [ ] Owning role is explicit and not a client role.
- [ ] `ALTER DEFAULT PRIVILEGES` is present for each affected `(role, schema)` pair.
- [ ] `EXECUTE` is revoked from `PUBLIC` for new functions, and granted by name.
- [ ] New tables have RLS enabled with policies for `anon`/`authenticated` as intended.
- [ ] `service_role` access is documented and never client-reachable.
- [ ] No secret, key, or password is committed with the migration.
