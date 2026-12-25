# Supabase Inspection Consolidation and POC-A/POC-B Preparation

- **Project:** Chatty
- **Supabase project reference:** `eipzeawewoyxtkrxexps`
- **Repository:** `https://github.com/nnou64396/chatty`
- **Repository HEAD at time of writing:** `8213eb8c43170d8501d25cbf4c1753461505dafa`
- **Report date:** 2026-12-01
- **Status:** **POC-A and POC-B remain PREPARED — NOT EXECUTED.** Preparation only; neither POC was executed and no infrastructure change was made.
- **Architecture baseline referenced by the task:** GLOBAL SOCIAL NETWORK — Final Architecture Baseline, ADR Revision 3.1 (not present in this repository; see §4).

---

## 1. Executive Summary

This report consolidates three independent evidence sources:

1. **Owner-verified Dashboard observations** for Authentication, Storage, Realtime, and the Data API.
2. **Repository-verified facts** from source code, configuration, and documentation at HEAD `8213eb8`.
3. **Unauthenticated probe observations** recorded during the previous inspection (DNS, TLS, Storage version endpoint, HTTP 401s).

The three sources are kept separate throughout. Where a fact was not observed, it is marked **NOT VERIFIED** rather than inferred. In particular, the **Automatic RLS** setting is not classified as enabled or disabled, and the absence of tables is not used as evidence about RLS automation.

### 1.1 What is now known

- The Data API is **enabled** (owner-verified).
- Exposed schemas are `public` and `graphql_public` (owner-verified).
- The `public` schema contains **zero tables** (owner-verified).
- Email/password authentication is enabled with **email confirmation required**; Google OAuth and anonymous sign-ins are **disabled** (owner-verified).
- Site URL is `http://localhost:3000`; the redirect allow-list is **empty** (owner-verified).
- **No Storage buckets** exist (owner-verified).
- Publication `supabase_realtime` exists and contains **zero tables** (owner-verified).
- The repository has **no migrations**, **no** Supabase CLI configuration in any of the three supported formats (`config.jsonc`, `config.json`, `config.toml`), **no** `.env.local`, **no** CLI, and **no** linked project (repository-verified).
- The web client enforces a public-only `VITE_*` contract and rejects secret-shaped keys at startup (repository-verified).

### 1.2 What remains unknown

- Whether **Automatic RLS** is enabled.
- Whether **automatic API grants** for new tables are enabled or disabled.
- The state of database roles, privileges, default privileges, functions, and triggers (no SQL access).
- Storage policies (no buckets exist).
- Realtime private-channel authorization (not applicable yet).
- Whether the project is development, staging, or production.
- The canonical ADR Revision 3.1 text.

### 1.3 Technical corrections applied

| Correction | Requirement                                                                                                                                            | Applied in        |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ | ----------------- |
| **A**      | Replace `information_schema.role_usage_grants` with `pg_roles` × `pg_namespace` + `has_schema_privilege`, and separate current from default privileges | §7.4, Appendix A  |
| **B**      | Replace naive `sb_secret_` / `service_role` searches with credential-shaped detection and a false-positive procedure                                   | §8.3, §8.4        |
| **C**      | Make ownership, `FORCE ROW LEVEL SECURITY`, and non-owner testing explicit                                                                             | §7.5–§7.7         |
| **D**      | Separate application, Supabase-managed, and PostgreSQL system schemas; scope application assertions to `app`/`app_private`                             | §7.4, §7.7        |
| **E**      | Fix fixture creation under `app_owner`, schema `USAGE`, `poc_runner` memberships, and teardown ordering                                                | §7.3, §7.5, §7.10 |
| **F**      | Make A-20 logically consistent by adding an owner-applicable policy and a FORCE-on/FORCE-off control                                                   | §7.5–§7.9         |
| **G**      | Replace trust-anchor-style target verification with independent connection-target and server-identity checks                                           | §7.2.1            |
| **H**      | Align key detection with official Supabase formats, remove undocumented length assumptions, and fix B-08                                               | §8.3–§8.6         |

Correction pass 2 (this revision) supersedes A–H wherever they conflict and adds the following:

| Correction | Requirement                                                                                                                                                                     | Applied in       |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------- |
| **I**      | Grant the schema `USAGE` that `authenticated` needs (`app`), and remove the contradictory `app_private` `EXECUTE` grant so `app_private` stays client-inaccessible              | §7.3, §7.5, §7.7 |
| **J**      | Make `poc_runner` able to `SET LOCAL ROLE app_owner`/`authenticated`/`anon` **without** inheriting their privileges (`NOINHERIT`, plus per-membership `INHERIT FALSE` on PG16+) | §7.3, §7.5       |
| **K**      | Create every fixture object **as** `app_owner` so `ALTER DEFAULT PRIVILEGES FOR ROLE app_owner` actually applies; fix grants and reverse-order teardown                         | §7.5, §7.10      |
| **L**      | Make A-20 logically consistent: add an owner-applicable policy so `FORCE` on yields policy rows (not zero rows), and keep the `FORCE`-off control as the discriminator          | §7.5, §7.7       |
| **M**      | Add a control-class column separating ordinary SQL-privilege tests from RLS-behaviour tests; scope every assertion to `app`/`app_private`; exclude platform objects             | §7.4, §7.6, §7.7 |
| **N**      | Replace trust-anchor target verification with independent connection-target and server-identity checks, Docker/socket aware, fail-closed on missing evidence                    | §7.2.1           |
| **O**      | Use only documented key shapes; no assumed lengths or alphabets; a prefix-only match can never establish a valid publishable key; add synthetic credential fixtures             | §8.3, §8.5       |
| **P**      | Fix B-08: `GET /rest/v1/` is documented to reject publishable keys; verify with `/auth/v1/health` and a controlled table route instead                                          | §8.5, §8.6       |

Correction pass 3 (post-review) supersedes A–P wherever they conflict and records the resolutions of the independent technical review:

| Finding | Requirement                                                                                                               | Applied in                                                      |
| ------- | ------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| **H-1** | State that the startup guard does not validate publishable-key structure; keep structural validation in the POC-B scanner | §8.3, §8.5 (B-06), §8.6                                         |
| **H-2** | Do not expose `app`; record schema exposure as a separate, owner-approved prerequisite and block the dependent API tests  | §8.2, §8.5 (B-08, B-15, B-16), §8.5.1, §8.6, §9 G-12, §11 AP-14 |
| **H-3** | Withdraw the hosted-project alternative for POC-A                                                                         | §7.2, §7.2.1, §7.5, §7.10, §10, §11                             |
| **M-1** | Classify A-20's control transaction, A-28 and A-29 as Class W even when rolled back                                       | §7.2.1, §7.6, §7.7, §7.7.1                                      |
| **M-2** | Add an `app`/`app_private` undeclared-table check so A-12's claim is not stronger than its SQL                            | §7.4 A0-10, §7.7 A-12, §7.9                                     |
| **M-3** | Extend A-02 to function and namespace ownership                                                                           | §7.4 A0-9, §7.7 A-02                                            |
| **M-4** | Replace FX-11 with a valid synthetic anon JWT and verify its payload                                                      | §8.4                                                            |
| **M-5** | Add function default privileges in `app_private` and a function fixture in `app`                                          | §7.5, §7.7 A-09/A-10/A-11                                       |
| **L-1** | Correct file paths and line ranges                                                                                        | §3.6, §4.1, §5.1                                                |
| **L-2** | Remove the A-03/A-27 duplicate assertion                                                                                  | §7.7, §7.7.1                                                    |
| **L-3** | Make FX-13's verdict machine-checkable                                                                                    | §8.4                                                            |
| **L-4** | Add the missing exposed-table failure criterion                                                                           | §7.9                                                            |

Correction pass 4 (post-review of `app.current_actor_id()`) supersedes A–P and pass 3's H-1…L-4 wherever they conflict:

| Finding | Requirement                                                                                                                                              | Applied in                    |
| ------- | -------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------- |
| **S-1** | Make the helper's claim resolution identical to `auth.uid()` (`request.jwt.claim.sub` first) and assert all four claim states                            | §7.5, §7.5.1, §7.7 A-31, §7.9 |
| **S-2** | Assert `SECURITY DEFINER` hardening — `proconfig`, empty `search_path`, trusted owner, no `PUBLIC`/`anon` execution — as a test rather than a diagnostic | §7.4 A0-11, §7.7 A-32, §7.9   |
| **S-3** | Document `poc_runner`'s temporary ownership authority, its containment, and its verified revocation                                                      | §7.3, §7.6, §7.10, §7.9       |
| **S-4** | Document the identity trust boundary and reconcile it with §7.2.1's custom-GUC rule                                                                      | §7.5.1                        |
| **S-5** | State why `SECURITY DEFINER` is used, constrain the wrapper body, and drop the redundant definer on the inner helper                                     | §7.5, §7.5.1                  |
| **S-6** | Assert `anon` execution denial and that no client role reaches the private helper                                                                        | §7.7 A-09, A-31               |
| **S-7** | Document `NULL`, empty, malformed and non-UUID claim behaviour as errors rather than denials                                                             | §7.5.1, §7.6, §7.9            |
| **S-8** | Scope teardown step 1 so it cannot drop functions early; state the defence-in-depth role of per-function `REVOKE`                                        | §7.10, §7.5                   |

Correction pass 5 (local execution readiness) supersedes A–P and passes 2–4 wherever they conflict. These are documentation decisions only; none of them provisions an environment:

| Finding  | Requirement                                                                                                                           | Applied in                                               |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------- |
| **T-1**  | Keep all CLI configuration outside the repository: scratch project directory, documented creation, working directory and removal      | §7.2, §7.2.2 B, §7.3 item 1, §7.5, §7.10 steps 9–10, §12 |
| **T-2**  | Pin PostgreSQL 17 and record it; treat the PG16+ SQL as the graded form                                                               | §7.2.2 C, §7.3 item 10, §7.5 step 3                      |
| **T-3**  | Use a dedicated client container over TCP on the isolated network; require no host `psql`; record the Check 1 evidence shape          | §7.2, §7.2.1, §7.2.2 D, §7.6 rule 0, §7.9 criterion 23   |
| **T-4**  | Require loopback-only host port bindings on a dedicated network                                                                       | §7.2, §7.2.2 A, §7.3 item 11, §7.9 criterion 24          |
| **T-5**  | Record the executing session for every teardown step (bootstrap, `app_owner`, `poc_runner`, host shell)                               | §7.10                                                    |
| **T-6**  | Fix the `search_path_empty` predicate to PostgreSQL's actual empty-path representation (`search_path=""`), with A-32 and criterion 20 | §7.4 A0-11, §7.7 A-32, §7.9 criterion 20                 |
| **T-7**  | Record the complete local port inventory and a conflict preflight                                                                     | §7.2.2 F, §7.3 item 15                                   |
| **T-8**  | Declare the single generated `poc_runner` password and its temporary `PGPASSFILE` custody                                             | §7.2, §7.2.2 E, §7.3 item 6, §7.5, §7.9 criterion 26     |
| **T-9**  | Verify locally that `app` is absent from the Data API before any fixture                                                              | §7.2.2 G, §7.3 item 14, §7.9 criterion 27                |
| **T-10** | Preflight `app_owner`'s `EXECUTE` on `auth.uid()`; abort rather than grant ad hoc                                                     | §7.3 item 13, §7.6 rule 2, §7.9 criterion 25             |
| **T-11** | Assert `poc_runner` is neither `CREATEROLE` nor `CREATEDB` (nor `REPLICATION`)                                                        | §7.3 item 12, §7.4 A0-1, §7.6 rule 1, §7.9 criterion 26  |
| **T-12** | Keep AP-14 separate and unapproved; local exposure checks must not be read as satisfying it                                           | §7.2.2 G, §8.2, §11, §11.1                               |

Correction pass 6 (remediation of the independent technical validation) supersedes A–P and passes 2–5 wherever they conflict. It pins the toolchain, makes every role switch transaction-scoped, and closes the remaining fail-open gaps:

| Finding | Requirement                                                                                                                                                                                                          | Applied in                                |
| ------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| **H-1** | Make every teardown `SET LOCAL ROLE` transaction-scoped: explicit `BEGIN`/`COMMIT`, rollback defined, abort on failure, and a fresh runner connection for step 6b with no inherited session role or open transaction | §7.2.1, §7.10                             |
| **H-2** | Pin Supabase CLI `3.4.0` (stable, 2026-11-24) and use the format it creates — `supabase/config.jsonc`; drop the unverified `seed.sql`/`migrations/` claims                                                           | §1.3, §7.2.1, §7.2.2 B, §7.3, §7.10       |
| **H-3** | Pass the absolute scratch path through `--workdir` on every CLI invocation; add repository-`supabase/` preflight and postflight checks                                                                               | §7.2.2 B, §7.3, §7.9, §7.10, §12, §13     |
| **M-1** | Account for libpq's own 0600 permission check inside the client container; hold the `PGPASSFILE` in a named volume written with `umask 077`; verify libpq reads it; prohibit `PGPASSWORD` and argv                   | §7.2.2 D, §7.2.2 E, §7.3 item 6, §7.9     |
| **M-2** | Replace the non-discriminating `404`/`PGRST205` route test with the discriminating `Accept-Profile: app` → `406`/`PGRST106` test, fail closed                                                                        | §7.2.2 G, §7.3 item 14, §7.9              |
| **M-3** | Reconcile `api.schemas` with the documented default `["public","storage","graphql_public"]` and configure it explicitly                                                                                              | §7.2.2 B, §7.2.2 G                        |
| **M-4** | Treat a missing `auth.uid()` (SQLSTATE `42883`) as a mandatory preflight abort; distinguish it from a failed RLS test; no ad-hoc grants                                                                              | §7.3 item 13, §7.6 rule 2, §7.9           |
| **M-5** | Scope the "cannot regain `app_owner`" claim to `poc_runner`'s own session authority; separate BOOTSTRAP/HOST authority                                                                                               | §7.4 A0-1, §7.6 rule 1, §7.9 criterion 22 |
| **L-1** | Prohibit `supabase stop --all`; add an only-stack preflight                                                                                                                                                          | §7.10, §7.9                               |
| **L-2** | Treat a confirmed "network not found" as success for network teardown without suppressing other Docker errors                                                                                                        | §7.10                                     |
| **L-3** | Record the raw `proconfig` array as evidence and explain the `btrim` heuristic's limit without weakening the predicate                                                                                               | §7.4 A0-11, §7.7 A-32                     |
| **L-4** | Clarify that A-32 covers definer functions only, and cross-reference A-09 for the non-definer helper                                                                                                                 | §7.7 A-32                                 |
| **L-5** | Document accepted image residue after teardown; no broad pruning                                                                                                                                                     | §7.10                                     |
| **L-6** | Document MSYS path-conversion handling for the client-container invocation                                                                                                                                           | §7.2.2 D                                  |
| **L-7** | Add the CLI's 7 GB recommendation as a Docker-VM memory preflight, not a host-RAM check                                                                                                                              | §7.2.2 F, §7.3 item 16, §7.9              |
| **L-8** | Reconcile `supabase stop`'s configuration requirement with the pinned version and format; record the residual documentation ambiguity and the live check that settles it                                             | §7.2.2 B, §7.10                           |

Correction pass 6.1 (documentation reconciliation of `edge_runtime.enabled`) supersedes pass 6's statement that this key was undocumented for the pinned CLI. It changes no security boundary, gate, port inventory or approval:

| Finding    | Requirement                                                                                                                                                                                                                                                                                                                     | Applied in                     |
| ---------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------ |
| **P6.1-1** | Withdraw the "undocumented in `3.4.0`" statement; record that `edge_runtime.enabled` is a documented boolean (default `true`) in the current reference **and** present in the pinned `v3.4.0` config schema and `init` template; state the service-level semantics of `enabled = false`; keep live confirmation at provisioning | §1.3, §7.2.2 B, §7.2.2 F, §7.3 |
| **P6.1-2** | Record the `policy` default discrepancy (docs `"oneshot"` vs pinned source `per_worker`) and why it is not load-bearing for POC-A                                                                                                                                                                                               | §7.2.2 B                       |

Correction pass 7 (closure of the exit review's single execution blocker and three consistency corrections) changes no architecture, security boundary, gate, port inventory, fixture semantics or approval:

| Finding  | Requirement                                                                                                                                                                                                                                                          | Applied in                        |
| -------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------- |
| **EB-1** | Bind the already-generated fixture password to `poc_runner` by an executable, non-interactive, stdin-only assignment; never a literal in recorded text, never `PGPASSWORD`, never a prompt; fail closed on a missing, empty, unreadable or wrongly-permissioned file | §7.2.2 E, §7.5, §7.9 criterion 32 |
| **P7-1** | Remove `\password poc_runner`; make role creation → password assignment → authentication verification one ordered, internally consistent sequence                                                                                                                    | §7.5                              |
| **P7-2** | Add the explicit scratch path to the `supabase start` example, agreeing with H-3 and criterion 29                                                                                                                                                                    | §7.2.2 A                          |
| **P7-3** | Enclose the A1-1 fixture block in an explicit `BEGIN; … COMMIT;` so its first `set local role app_owner;` is valid and the phase commits as one unit                                                                                                                 | §7.5                              |

### 1.4 Risk posture

No confirmed data exposure exists today: the exposed `public` schema has zero tables and Storage has zero buckets. The dominant risk is **the first table**: because Automatic RLS and automatic API grants are unverified, a future migration could create an exposed table without row filtering or with unintended grants. That is the control POC-A must prove before any migration is authorized.

---

## 2. Scope, Method, and Evidence Classification

### 2.1 Scope

In scope: consolidation of owner-reported configuration, repository inspection, documentation of drift, updated compliance and risk assessment, and corrected POC-A/POC-B specifications.

Out of scope and not performed: any Supabase or database write, any Auth/Storage/Realtime change, any migration, any dependency installation, any application code change, any commit or push.

### 2.2 Evidence classes

Every material statement in this report carries one of these classes:

| Class             | Meaning                                                                                                                                  |
| ----------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| **EV-OWNER**      | Observed by the owner in the Supabase Dashboard and reported in the task brief. Not independently verifiable by the agent.               |
| **EV-REPO**       | Verified directly from repository files at HEAD `8213eb8`.                                                                               |
| **EV-PROBE**      | Observed through unauthenticated, read-only HTTPS requests during the previous inspection. Limited to reachability and gateway behavior. |
| **EV-UNVERIFIED** | Not observed. Must not be treated as compliant or non-compliant.                                                                         |
| **EV-DECISION**   | Requires an explicit owner decision before action.                                                                                       |

### 2.3 Interpretation rules used

- A `401` from the Supabase gateway proves only that a route is access-controlled. It does **not** prove a service is enabled, disabled, or misconfigured.
- Zero tables does **not** prove anything about Automatic RLS or default grants.
- Absence of `pg_default_acl` rows does **not** prove that `PUBLIC` lacks `EXECUTE` on new functions (PostgreSQL's built-in default grants it).
- An empty Storage bucket list does **not** prove bucket policies are safe; it proves there is nothing to expose yet.
- Owner-reported settings are authoritative for this report but are not a substitute for a catalog audit.

---

## 3. Consolidated Supabase Inspection

### 3.1 Project and platform

| Item                                          | Observation                                                                         | Class         |
| --------------------------------------------- | ----------------------------------------------------------------------------------- | ------------- |
| Project name                                  | Chatty                                                                              | EV-OWNER      |
| Project reference                             | `eipzeawewoyxtkrxexps`                                                              | EV-OWNER      |
| Hostname                                      | `https://eipzeawewoyxtkrxexps.supabase.co` resolves and terminates TLS              | EV-PROBE      |
| TLS certificate                               | `CN=supabase.co`, issuer Google Trust Services `WE1`, valid 2026-10-24 → 2027-01-22 | EV-PROBE      |
| Edge                                          | `Server: cloudflare`, `sb-gateway-version: 1`                                       | EV-PROBE      |
| Project lifecycle status                      | Responds to Storage; exact status not queried                                       | EV-UNVERIFIED |
| Database region                               | Not observable via unauthenticated probes (Cloudflare anycast)                      | EV-UNVERIFIED |
| PostgreSQL version                            | Requires database or Management API access                                          | EV-UNVERIFIED |
| Environment classification (dev/staging/prod) | Not stated                                                                          | EV-DECISION   |
| Storage API version                           | `1.100.1` via `GET /storage/v1/version`                                             | EV-PROBE      |

### 3.2 Authentication

| Setting                       | Observed value          | Class         |
| ----------------------------- | ----------------------- | ------------- |
| Allow new users to sign up    | Enabled                 | EV-OWNER      |
| Email provider                | Enabled                 | EV-OWNER      |
| Confirm email                 | Enabled                 | EV-OWNER      |
| Google provider               | Disabled                | EV-OWNER      |
| Anonymous sign-ins            | Disabled                | EV-OWNER      |
| Site URL                      | `http://localhost:3000` | EV-OWNER      |
| Redirect URLs                 | Empty                   | EV-OWNER      |
| Password policy               | Not reported            | EV-UNVERIFIED |
| JWT expiry / refresh rotation | Not reported            | EV-UNVERIFIED |
| MFA                           | Not reported            | EV-UNVERIFIED |
| Leaked-password protection    | Not reported            | EV-UNVERIFIED |
| Custom SMTP                   | Not reported            | EV-UNVERIFIED |

**Observations**

- Email confirmation is enabled, so a signup does not immediately yield an active session. POC-B must test the full confirmation round trip.
- A Site URL of `http://localhost:3000` combined with an **empty** redirect allow-list is restrictive but brittle. Supabase falls back to the Site URL when `redirect_to` is absent or not allow-listed, which is the safe failure mode, but it also means any legitimate preview origin will not work until it is added.
- `http://localhost:3000` does **not** match the Vite development server, which is pinned to port `5173` by `apps/web/vite.config.ts` (`strictPort: true`). See F-05.
- Disabling Google OAuth and anonymous sign-ins matches a least-surface MVP posture.

### 3.3 Storage

| Setting                             | Observed value                  | Class         |
| ----------------------------------- | ------------------------------- | ------------- |
| Buckets                             | None exist                      | EV-OWNER      |
| Bucket visibility                   | Not inspectable (no buckets)    | EV-UNVERIFIED |
| Storage policies                    | Not inspectable (no buckets)    | EV-UNVERIFIED |
| Global upload limit                 | Not reported                    | EV-UNVERIFIED |
| Per-bucket limits / MIME allow-list | Not applicable yet              | EV-UNVERIFIED |
| Storage service reachable           | `GET /storage/v1/version` → 200 | EV-PROBE      |

**Observations**

- Zero buckets means there is no Storage data exposure today.
- Storage readiness in POC-B is therefore limited to client initialization, error handling for a missing bucket, and confirming that no upload occurs.
- Creating the first bucket will require an explicit private-by-default design, per-operation `storage.objects` policies, MIME restrictions, and size limits. None of that exists yet.

### 3.4 Realtime

| Setting                                                 | Observed value                               | Class         |
| ------------------------------------------------------- | -------------------------------------------- | ------------- |
| Publication `supabase_realtime`                         | Exists                                       | EV-OWNER      |
| Tables in publication                                   | Zero                                         | EV-OWNER      |
| Realtime route reachable                                | `GET /realtime/v1/` → 401                    | EV-PROBE      |
| Private-channel authorization (`realtime.messages` RLS) | Not applicable until channels/policies exist | EV-UNVERIFIED |

**Observations**

- A publication with zero tables is effectively dormant. No table data is broadcast.
- POC-B can test connection lifecycle and teardown only. It must not publish a table.
- If the architecture later adopts Broadcast/Presence, `realtime.messages` RLS becomes a security requirement in its own right.

### 3.5 Database and Data API

| Setting                               | Observed value                                                   | Class         |
| ------------------------------------- | ---------------------------------------------------------------- | ------------- |
| Data API                              | Enabled                                                          | EV-OWNER      |
| Exposed schemas                       | `public`, `graphql_public`                                       | EV-OWNER      |
| Tables in `public`                    | Zero                                                             | EV-OWNER      |
| Automatic RLS for new tables          | **Not verified** — setting not located in the current Dashboard  | EV-UNVERIFIED |
| Automatic API grants for new tables   | **Not verified** — not reported                                  | EV-UNVERIFIED |
| Max rows / API restrictions           | Not reported                                                     | EV-UNVERIFIED |
| Tables in other schemas               | Not reported                                                     | EV-UNVERIFIED |
| Roles, privileges, default privileges | Requires SQL access                                              | EV-UNVERIFIED |
| Functions, triggers                   | Requires SQL access                                              | EV-UNVERIFIED |
| RLS policies                          | None can exist on zero tables in `public`; other schemas unknown | EV-UNVERIFIED |

**Observations**

- `graphql_public` is exposed. It is Supabase's default schema for `pg_graphql`. If GraphQL is not part of the approved architecture, its exposure is an unnecessary — though currently empty — surface. Removing it from exposed schemas is a configuration change and therefore **EV-DECISION**.
- Zero tables in `public` is confirmed, but the owner did not report on other schemas. Do not generalize "zero tables" to the whole database.
- **Automatic RLS is explicitly unresolved.** The Dashboard interface may have moved or renamed the control. Three verification routes are proposed in §9; none was executed.

### 3.6 Repository-verified facts

| Fact                                                                                                           | Evidence                                                    | Class   |
| -------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------- | ------- |
| Web stack React 19 / TypeScript / Vite / Tailwind 4                                                            | `apps/web/package.json`, `vite.config.ts`                   | EV-REPO |
| Dev server pinned to `http://localhost:5173` (`strictPort`)                                                    | `apps/web/vite.config.ts`                                   | EV-REPO |
| Preview server pinned to `4173`                                                                                | `apps/web/vite.config.ts`                                   | EV-REPO |
| Production build emits source maps                                                                             | `apps/web/vite.config.ts` → `build.sourcemap: true`         | EV-REPO |
| Env contract requires `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`                                  | `apps/web/src/lib/env.ts`, `apps/web/.env.example`          | EV-REPO |
| Parser rejects missing values, non-HTTP(S) URLs, URLs with credentials, `sb_secret_*`, and `service_role` JWTs | `apps/web/src/lib/env.ts`, `env.test.ts`                    | EV-REPO |
| Startup fails closed before render with an actionable message                                                  | `apps/web/src/main.tsx`                                     | EV-REPO |
| `.env.local` and variants are ignored; `apps/web/.env.example` is tracked                                      | `.gitignore`, `git ls-files`                                | EV-REPO |
| `supabase/` contains only `README.md`                                                                          | Filesystem                                                  | EV-REPO |
| No `supabase/config.toml`, `config.jsonc` or `config.json`; no migrations, no functions                        | Filesystem                                                  | EV-REPO |
| No `.env.local` exists                                                                                         | Filesystem                                                  | EV-REPO |
| No Supabase CLI, access token, or MCP connector                                                                | CLI/env/tool checks                                         | EV-REPO |
| ADR Revision 3.1 is not stored in the repository                                                               | `docs/adr/` listing; only ADR-0001/0002                     | EV-REPO |
| Docs state that no Supabase project exists                                                                     | `supabase/README.md:3`, `docs/architecture/overview.md:108` | EV-REPO |

### 3.7 Previous unauthenticated probe observations

| Probe                     | Result                           | Interpretation                                                                                                                                                                                                                                                                                                                                   |
| ------------------------- | -------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `GET /storage/v1/version` | `200` `1.100.1`                  | Storage service reachable                                                                                                                                                                                                                                                                                                                        |
| `GET /storage/v1/status`  | `200`, empty body                | Storage reachable                                                                                                                                                                                                                                                                                                                                |
| `GET /auth/v1/health`     | `401`                            | No key sent, so the gateway rejected the call. **With** a valid publishable key this route returns `200`; it is the documented way to prove a publishable key works (B-08).                                                                                                                                                                      |
| `GET /auth/v1/settings`   | `401`                            | Settings not readable without a key                                                                                                                                                                                                                                                                                                              |
| `GET /rest/v1/`           | `401`                            | Gateway-protected. This root is the OpenAPI document and Supabase documents that it **accepts only secret keys**; a publishable key is documented to get `401` there (`403` behind the self-hosted Envoy gateway). A `401` here is therefore **expected for a publishable key** and must never be used as a success or failure criterion (B-08). |
| `GET /realtime/v1/`       | `401`                            | Realtime route exists and is gateway-protected                                                                                                                                                                                                                                                                                                   |
| `GET /functions/v1/`      | `404` `{"code":"NOT_FOUND",...}` | Gateway present; no function matched                                                                                                                                                                                                                                                                                                             |
| `GET /`                   | `404`                            | No root content                                                                                                                                                                                                                                                                                                                                  |

These results are consistent with a provisioned project behind the Supabase gateway. They are **not** evidence about feature enablement or configuration.

### 3.8 Unverified settings register

| ID   | Setting                                   | Why unverified                                  | Consequence                                                       |
| ---- | ----------------------------------------- | ----------------------------------------------- | ----------------------------------------------------------------- |
| U-01 | Automatic RLS for new tables              | Control not located in Dashboard; no SQL access | First exposed table may lack row filtering                        |
| U-02 | Automatic API grants for new tables       | Not reported                                    | First table may be granted to `anon`/`authenticated` unexpectedly |
| U-03 | Database roles and membership             | Requires SQL                                    | Privilege inheritance or ownership may exceed intent              |
| U-04 | Table/sequence/function ACLs              | Requires SQL                                    | Direct privilege bypass possible                                  |
| U-05 | Default privileges per `(role, schema)`   | Requires SQL                                    | Future objects may be over-exposed                                |
| U-06 | `FORCE ROW LEVEL SECURITY`                | Requires SQL                                    | Owner and service paths could bypass policies                     |
| U-07 | Triggers and `SECURITY DEFINER` functions | Requires SQL                                    | Unreviewed privileged code paths                                  |
| U-08 | Tables outside `public`                   | Not reported                                    | Unknown schema surface                                            |
| U-09 | Storage policy model                      | No buckets exist                                | Will be decided at first bucket creation                          |
| U-10 | Realtime private-channel policies         | No tables/channels in use                       | Deferred                                                          |
| U-11 | Password/JWT/MFA settings                 | Not reported                                    | Account-security posture unknown                                  |
| U-12 | Production URL and redirect allow-list    | Not set yet                                     | Deployment cannot be safely configured                            |
| U-13 | Environment classification                | Not stated                                      | POC target safety unknown                                         |
| U-14 | Canonical baseline Revision 3.1           | Not in repository                               | Full compliance cannot be audited                                 |

---

## 4. Documentation Drift and Baseline Availability

### 4.1 Confirmed drift

| ID   | File and line                       | Current text                                                                  | Reality                                                           | Class   |
| ---- | ----------------------------------- | ----------------------------------------------------------------------------- | ----------------------------------------------------------------- | ------- |
| D-01 | `supabase/README.md:3-5`            | "**No Supabase project, migration, Edge Function, or credential exists yet**" | A project now exists with a live reference                        | EV-REPO |
| D-02 | `docs/architecture/overview.md:108` | "No Supabase project, migration, or Edge Function is created in this step."   | Historically true for Phase 01 Step 01; reads as current status   | EV-REPO |
| D-03 | `docs/environments.md:3-5`          | "no ... Supabase project ... is configured in Phase 01"                       | True for Phase 01; project now exists outside repository tracking | EV-REPO |
| D-04 | `docs/standards/security.md`        | No mention of key issuance/rotation or inspection cadence                     | Incomplete for the new phase                                      | EV-REPO |

D-01 is the material mismatch: it is present-tense and now false. D-02 and D-03 are historical statements that should be qualified rather than deleted.

### 4.2 Baseline availability

The task references "GLOBAL SOCIAL NETWORK — Final Architecture Baseline, ADR Revision 3.1". The repository contains only:

- `docs/adr/0001-database-roles-and-privileges.md` — marked "Accepted (baseline ADR Revision 3.1 with the owner-approved clarification)".
- `docs/adr/0002-repository-and-module-structure.md`.

No file contains the full Revision 3.1 baseline. Compliance in this report is therefore assessed against the repository documents plus the ADR-0001 excerpt that the baseline text is quoted in. Any baseline requirement not reflected in those files is invisible to this audit.

---

## 5. Updated Security Assessment

### 5.1 Findings register

| ID       | Finding                                                                                       | Evidence                                    | Class         | Risk                | Recommended action                                                                             | Approval |
| -------- | --------------------------------------------------------------------------------------------- | ------------------------------------------- | ------------- | ------------------- | ---------------------------------------------------------------------------------------------- | -------- |
| **F-01** | Automatic RLS for new tables is unknown                                                       | Owner could not locate the control          | EV-UNVERIFIED | **High**            | Verify via Dashboard, Management API, or `pg_event_trigger` evidence (§9)                      | Yes      |
| **F-02** | Automatic API grants for new tables are unknown                                               | Not reported                                | EV-UNVERIFIED | **High**            | Verify via `pg_default_acl` and the Dashboard API settings                                     | Yes      |
| **F-03** | No database-level audit of roles, ACLs, default privileges, or `FORCE RLS`                    | No SQL credential/CLI/MCP                   | EV-UNVERIFIED | **High**            | Execute POC-A after approval                                                                   | Yes      |
| **F-04** | Site URL is `http://localhost:3000` while the dev server is pinned to `http://localhost:5173` | EV-OWNER + `vite.config.ts`                 | EV-OWNER      | **Medium**          | Align the origin before POC-B (run dev on 3000 or change Site URL); do not change in this task | Yes      |
| **F-05** | Redirect allow-list is empty and no production URL exists                                     | EV-OWNER                                    | EV-OWNER      | **Medium**          | Add explicit HTTPS production and preview origins before deployment                            | Yes      |
| **F-06** | `graphql_public` is exposed although GraphQL is not in the documented architecture            | EV-OWNER + `overview.md`                    | EV-OWNER      | **Low**             | Decide whether to remove it from exposed schemas; currently empty                              | Yes      |
| **F-07** | Docs claim no Supabase project exists                                                         | `supabase/README.md:3`                      | EV-REPO       | **Medium**          | Correct in a separate docs task (D-01…D-03)                                                    | Yes      |
| **F-08** | ADR Revision 3.1 is not stored in the repository                                              | `docs/adr/`                                 | EV-REPO       | **Medium**          | Add the canonical baseline or a linkable summary                                               | Yes      |
| **F-09** | Production build emits source maps (`build.sourcemap: true`)                                  | `vite.config.ts`                            | EV-REPO       | **Medium**          | Disable source maps for public deployment or restrict access; also affects bundle scanning     | Yes      |
| **F-10** | No Storage policy model exists yet                                                            | Zero buckets                                | EV-OWNER      | **Medium** (future) | Design private-by-default buckets + policies before first upload                               | Yes      |
| **F-11** | No bundle-secret scan or CI security gate exists                                              | No workflows/scripts                        | EV-REPO       | **Medium** (future) | Add the scan described in §8.3 and run it in CI                                                | Yes      |
| **F-12** | Publishable-key issuance/rotation/revocation is undocumented                                  | `docs/environments.md` covers exposure only | EV-REPO       | **Medium**          | Document ownership, rotation cadence, and emergency revocation                                 | Yes      |
| **F-13** | Environment classification unknown                                                            | Not stated                                  | EV-DECISION   | **Low–Medium**      | Confirm dev/staging/prod before any POC write                                                  | Yes      |
| **F-14** | Gateway returns uniform `401` on feature routes                                               | EV-PROBE                                    | EV-PROBE      | **Informational**   | Do not treat as a defect; verify configuration via authorized reads                            | No       |
| **F-15** | Email delivery path for confirmation tests is unknown                                         | Not reported                                | EV-UNVERIFIED | **Low**             | Use the local stack's test inbox or confirm SMTP for a dedicated dev project                   | Yes      |

### 5.2 Risk summary

| Severity      | Count | Findings                                       |
| ------------- | ----- | ---------------------------------------------- |
| Critical      | 0     | None confirmed                                 |
| High          | 3     | F-01, F-02, F-03                               |
| Medium        | 8     | F-04, F-05, F-07, F-08, F-09, F-10, F-11, F-12 |
| Low–Medium    | 1     | F-13                                           |
| Low           | 2     | F-06, F-15                                     |
| Informational | 1     | F-14                                           |

### 5.3 Security assumptions (explicitly unproven)

1. The project will apply the ADR-0001 defaults before the first migration.
2. The first migration will create RLS-enabled tables with explicit grants.
3. `public` will be the only schema carrying application tables.
4. Auth tokens will only be issued to allow-listed origins once a production URL exists.
5. No ad-hoc objects exist outside version control.
6. The project is a development environment.
7. Email confirmation emails will be delivered reliably enough to test.

---

## 6. Updated Architecture Compliance Matrix

Legend: **CONFIRMED-OWNER**, **CONFIRMED-REPO**, **PARTIAL**, **NOT VERIFIED**, **NOT ACCESSIBLE**, **REQUIRES DECISION**.

| ID   | Requirement                                                | Source                      | Status              | Evidence                                             |
| ---- | ---------------------------------------------------------- | --------------------------- | ------------------- | ---------------------------------------------------- |
| C-01 | Public-only client credentials                             | security.md §2, ADR-0001 §5 | **CONFIRMED-REPO**  | Parser rejects `sb_secret_*` and `service_role` JWTs |
| C-02 | All `VITE_*` treated as public                             | environments.md             | **CONFIRMED-REPO**  | Docs + typed accessor                                |
| C-03 | Required env validated at startup                          | environments.md             | **CONFIRMED-REPO**  | `getPublicEnvironment()` before render; 12 tests     |
| C-04 | No service/secret/db password in `VITE_*`                  | security.md                 | **CONFIRMED-REPO**  | Guard + tests                                        |
| C-05 | `apps/web/.env.example` placeholder-only; real env ignored | security.md                 | **CONFIRMED-REPO**  | Empty values; ignore rules                           |
| C-06 | No secrets in repository                                   | security.md §1              | **CONFIRMED-REPO**  | Spot audit; no env files tracked                     |
| C-07 | Data API enabled                                           | task baseline               | **CONFIRMED-OWNER** | Dashboard                                            |
| C-08 | Automatic API grants disabled                              | task baseline               | **NOT VERIFIED**    | Not reported                                         |
| C-09 | Automatic RLS enabled                                      | task baseline               | **NOT VERIFIED**    | Control not located                                  |
| C-10 | RLS on every exposed table                                 | security.md, ADR-0001       | **PARTIAL**         | Zero tables in `public`; other schemas unreported    |
| C-11 | Explicit per-role/per-schema defaults                      | ADR-0001 §2                 | **NOT ACCESSIBLE**  | No SQL access                                        |
| C-12 | `EXECUTE` revoked from `PUBLIC`                            | ADR-0001 §3                 | **NOT ACCESSIBLE**  | No SQL access                                        |
| C-13 | `anon` has no table privileges by default                  | ADR-0001 §4                 | **NOT ACCESSIBLE**  | No SQL access                                        |
| C-14 | Dedicated non-login owner role                             | ADR-0001 §1                 | **NOT ACCESSIBLE**  | No SQL access                                        |
| C-15 | Grants shipped with each migration                         | ADR-0001 §6                 | **NOT VERIFIED**    | No migrations exist                                  |
| C-16 | Client roles never own objects                             | supabase/README             | **NOT ACCESSIBLE**  | No SQL access                                        |
| C-17 | Migrations append-only and versioned                       | supabase/README             | **CONFIRMED-REPO**  | None exist yet                                       |
| C-18 | Restricted Site URL and redirect allow-list                | security baseline           | **PARTIAL**         | Dev-only URL; empty allow-list; no production URL    |
| C-19 | Storage private by default                                 | security baseline           | **PARTIAL**         | No buckets; model undefined                          |
| C-20 | Realtime dormant until justified                           | architecture                | **CONFIRMED-OWNER** | Publication has zero tables                          |
| C-21 | Direct client ↔ Supabase, no BFF                           | overview §1                 | **CONFIRMED-REPO**  | No gateway code                                      |
| C-22 | Cloudflare/GitHub not configured yet                       | overview §2, ADR-0002       | **CONFIRMED-REPO**  | No workflows/hosting config                          |
| C-23 | Docs accurate about project existence                      | hygiene                     | **CONFIRMED DRIFT** | D-01                                                 |
| C-24 | Baseline Revision 3.1 auditable                            | task context                | **NOT VERIFIED**    | Not in repository                                    |
| C-25 | Email signup requires confirmation                         | owner policy (observed)     | **CONFIRMED-OWNER** | Dashboard                                            |
| C-26 | Anonymous sign-ins disabled                                | least surface               | **CONFIRMED-OWNER** | Dashboard                                            |
| C-27 | Google OAuth disabled                                      | least surface               | **CONFIRMED-OWNER** | Dashboard                                            |

---

## 7. POC-A Specification — Database Security and Access-Control Validation (Corrected)

**Status: PREPARED, NOT EXECUTED.**

### 7.1 Objective

Prove, with catalog evidence and behavioural tests, that the ADR-0001 model holds:

- client roles do not own objects and do not bypass RLS;
- schema, table, and sequence privileges are explicit and minimal;
- `PUBLIC` has no `EXECUTE` on application functions;
- default privileges are explicit for every `(role, schema)` pair;
- RLS is enabled and forced on exposed tables;
- `anon` and `authenticated` receive only intended access;
- one authenticated user cannot read or mutate another user's rows;
- table owners do not defeat RLS by accident.

### 7.2 Environment and safety rules

| Rule                         | Requirement                                                                                                                                                                                                                                                                                                                                                                                                             |
| ---------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Only supported target**    | **Local Supabase stack** (`supabase start`, Docker-backed, ephemeral). This is the sole supported POC-A environment. There is no fallback target.                                                                                                                                                                                                                                                                       |
| Hosted alternative           | **Withdrawn in this revision.** No hosted project is an acceptable POC-A target. A hosted target may be reconsidered only after a separately reviewed hosted-target provisioning and identity-verification design is approved on its own: the §7.2.1 provisioning record and the `pg_control_system()` Check 2 comparison cannot be produced for a project created for the POC, so no hosted project can pass the gate. |
| Prohibited target            | The inspected project `eipzeawewoyxtkrxexps`. It may **never** host fixtures or POC-A tests, and no approval in §11 authorizes it.                                                                                                                                                                                                                                                                                      |
| Credentials                  | Local stack defaults **plus one** newly generated local `poc_runner` password, held only in a temporary `PGPASSFILE` inside a Docker named volume (§7.2.2 E). No production `service_role`, secret key, DB password, personal access token, or hosted project key.                                                                                                                                                      |
| Local configuration          | Supabase CLI **3.4.0** project in a dedicated scratch directory **outside** the repository, reached only through `--workdir` (§7.2.2 B). No `config.jsonc`, `config.json`, `config.toml`, migration, seed or `.env` is added to the repository.                                                                                                                                                                         |
| Client transport             | **TCP from a dedicated client container** on `chatty-poc-a-net`; no host `psql`, and no POC session uses the host-published database port (§7.2.2 D).                                                                                                                                                                                                                                                                   |
| Host port binding            | Every published stack port bound to `127.0.0.1`. Any other binding fails the preflight and aborts (§7.2.2 A).                                                                                                                                                                                                                                                                                                           |
| Fixtures                     | Synthetic identities only (e.g. `alice@example.test`, `bob@example.test`).                                                                                                                                                                                                                                                                                                                                              |
| DDL                          | Only inside the approved POC environment, after approval; never in the inspected project.                                                                                                                                                                                                                                                                                                                               |
| Teardown                     | `supabase stop --no-backup` from the scratch project directory, which destroys the ephemeral cluster, its volumes and every fixture with it; then the dedicated network, the scratch directory and the `PGPASSFILE` are removed (§7.10). No hosted _target_ exists under this revision, so there is no hosted teardown step.                                                                                            |
| Evidence                     | Query text + result sets, with no secrets and no real user data.                                                                                                                                                                                                                                                                                                                                                        |
| Transaction discipline       | Behavioural tests run inside `BEGIN … ROLLBACK`. A transaction containing a write-class statement (A-20 control, A-28, A-29) is Class **W** and needs the full gate (§7.2.1).                                                                                                                                                                                                                                           |
| **Target-verification gate** | Every **write/DDL** operation is preceded by both independent checks in §7.2.1; read-only inspection records connection-target and server-identity evidence once per session.                                                                                                                                                                                                                                           |
| **Provisioning record**      | The runbook must hold the scratch project directory, pinned CLI and image versions, `db.major_version`, the exact client-container transport, network and loopback binding, published ports, database name, `PGPASSFILE` location, expected `system_identifier` and `server_version_num` (§7.2.1, §7.2.2). Missing record = no write.                                                                                   |

#### 7.2.1 Mandatory target-verification gate (identity evidence for reads; full gate before every write)

Target verification has **two independent checks** that answer two different questions:

| Check | Question it answers                                         | Evidence source                                                        |
| ----- | ----------------------------------------------------------- | ---------------------------------------------------------------------- |
| **1** | Which endpoint and transport did this session actually use? | Client-side DSN/`\conninfo` **plus** server-side connection metadata   |
| **2** | Which database cluster (data directory) is that endpoint?   | `system_identifier` recorded at provisioning, re-read before the write |

Neither check may rely on the other, and neither may rely on `poc.target_id`. A `custom` GUC is writable by any session that can execute `SET`/`set_config`, is not set by the local stack, and is therefore a **runbook correlation label**, not a trust anchor or security control. It may be logged to correlate a run with a ticket; it may never appear in a pass/fail rule.

**Provisioning record (written once, before any fixture exists)**

No Class W step may run until this record exists and is signed off. It lives in the POC runbook, not in the database, because a row inside the target is not independent evidence about the target.

| Field                            | Example value                                                                                              | Source                                                             |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| Local stack project name         | `chatty-poc-a`                                                                                             | scratch `supabase/config.jsonc`, `supabase status`                 |
| Scratch project directory        | `%TEMP%\chatty-poc-a` (absolute, outside the repository)                                                   | Operator, recorded verbatim (§7.2.2 B)                             |
| CLI version (pinned)             | `3.4.0` — exact, not a range or an example                                                                 | `supabase --version` (must print `3.4.0`)                          |
| CLI config file and format       | `<scratch>\supabase\config.jsonc` (JSONC)                                                                  | `supabase init` output; §7.2.2 B                                   |
| CLI invocation form              | `supabase --workdir <absolute scratch path> …` on every call                                               | Recorded argv; §7.2.2 B                                            |
| Docker VM memory available       | `docker info --format '{{.MemTotal}}'`, ≥ `7516192768` bytes                                               | `docker info`; §7.2.2 F                                            |
| Stack image tags                 | `supabase/postgres:17.*`, plus each service tag                                                            | `docker ps --format '{{.Image}}'`                                  |
| Pinned `db.major_version`        | `17`                                                                                                       | scratch `supabase/config.jsonc`; confirmed by `server_version_num` |
| Client transport used for POC    | dedicated client container over **TCP** on `chatty-poc-a-net`; exact `docker run` argv recorded verbatim   | Operator's own invocation (§7.2.2 D)                               |
| Client container image           | `postgres:17`, with digest                                                                                 | `docker inspect`                                                   |
| Docker network and binding       | `chatty-poc-a-net` created with `host_binding_ipv4=127.0.0.1`                                              | `docker network inspect`                                           |
| Published port mapping           | host `127.0.0.1:5432x` → container port; loopback only                                                     | `docker port`, `docker ps`, `netstat`                              |
| `unix_socket_directories`        | `/var/run/postgresql` (recorded for completeness; not used)                                                | `SHOW unix_socket_directories` on the stack                        |
| `poc_runner` `PGPASSFILE`        | Docker volume name, in-container path, in-container mode (`-rw-------`), file SHA-256 — never the password | Client container (§7.2.2 E)                                        |
| **Expected `system_identifier`** | decimal value from `select system_identifier from pg_control_system();`                                    | Bootstrap admin session on the **same** stack, at provisioning     |
| Expected `server_version_num`    | `1700xx`                                                                                                   | Same bootstrap session                                             |
| Expected `data_directory`        | e.g. `/var/lib/postgresql/data/pgdata`                                                                     | Same bootstrap session                                             |
| Recorded at / by                 | ISO-8601 timestamp and operator                                                                            | Runbook                                                            |

The `system_identifier` is the decisive identity value: it is generated when the cluster is initialised and is stored in the control file of that data directory. Two different clusters do not share it, and a server cannot be talked into reporting another cluster's value. `server_version_num`, hostname, project URL, and banner text are **not** substitutes — none of them is unique to a cluster.

**Expected Check 1 shape for this transport.** The connection arrives over the Docker bridge, so `inet_server_addr()` reports the database container's network address (a `172.16.0.0/12` value) and **not** `127.0.0.1`: the POC client never uses the host-published port. That is the accepted "Docker bridge / internal" class, and the address, port, network name, container name and `current_database()` must match the record. For this transport a `NULL` `inet_server_addr()` is a **failure**, not the socket case — §7.2.1's socket allowance applies only when the recorded client transport is a Unix socket. The bootstrap session used for Check 2 uses the same container path with `-U postgres`.

**Operation classes**

| Class             | Examples                                                                                                                                                                                                                 | Gate requirement                                                                                                                                                                                                                                                      |
| ----------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **R — read-only** | `SELECT`, `EXPLAIN` (without `ANALYZE`), catalog inspection, `SET LOCAL ROLE` **inside its own transaction block**, `set_config(..., true)`, `ROLLBACK`, and a `BEGIN … ROLLBACK` that contains no write-class statement | Record connection-target evidence once per session and server-identity evidence once (through the bootstrap path); re-check both if the connection, backend PID, database or role changes. This row never covers a write-class statement inside the same transaction. |
| **W — write/DDL** | `CREATE`, `ALTER`, `DROP`, `INSERT`, `UPDATE`, `DELETE`, `TRUNCATE`, `GRANT`, `REVOKE`, fixture load, `SET ROLE` followed by a write                                                                                     | Full gate immediately before **each** step. A single mismatch aborts the run and requires teardown.                                                                                                                                                                   |

`SET LOCAL ROLE` is role switching, not a write. It is Class R by itself, as are `SET LOCAL`/`set_config` of claims, catalog `SELECT`s, and `ROLLBACK`. It becomes part of a Class W step when the next statement can modify data or schema.

**`SET LOCAL ROLE` is transaction-scoped, and that is a safety property, not a formality.** PostgreSQL's `SET LOCAL` affects only the current transaction: outside a transaction block it is a no-op that emits a warning and changes nothing, and inside one its effect ends at `COMMIT` or `ROLLBACK`. Every `SET LOCAL ROLE` in this runbook therefore appears inside an explicit `BEGIN … COMMIT`/`ROLLBACK`, as `BEGIN; SET LOCAL ROLE app_owner; <authorized operations>; COMMIT;`. Two consequences the procedure relies on:

- A statement error aborts the whole transaction (`25P02` on any later statement), so a failed operation cannot be followed by further statements executing under the switched role — the transaction is dead, and only `ROLLBACK` or `COMMIT` remains, both of which end the role switch.
- A `ROLLBACK` restores `session_user` (for teardown, `poc_runner`), so a failed teardown transaction leaves the session with **less** authority than the intended step, never more. The failure is reported, not absorbed.

Using bare `SET ROLE` (session-scoped) for any write is prohibited: it would survive the failure of a later statement and leave a live session holding owner authority.

**Rollback does not downgrade a transaction.** A transaction is Class W if it contains **any** write-class statement, whatever its end state. `BEGIN … ROLLBACK` around read-only probes stays Class R. A `BEGIN … ROLLBACK` that contains `ALTER TABLE`, `ALTER DEFAULT PRIVILEGES`, `GRANT`/`REVOKE`, `INSERT`/`UPDATE`/`DELETE` or any other write-class statement is **Class W for the whole transaction** and requires the complete §7.2.1 gate immediately before `BEGIN`. The rollback is not a mitigation: a rolled-back `ALTER TABLE` still takes an `ACCESS EXCLUSIVE` lock, still writes WAL, still fires event triggers (including `ensure_rls`), and would still execute a malicious event-trigger body. The three control transactions in §7.7 — A-20's control transaction, A-28 and A-29 — each contain `ALTER TABLE` and are therefore Class W, even though every one of them ends in `ROLLBACK`. Recording them as Class R, or as "read-only because rolled back", is a gate bypass and invalidates the run.

Separations that the runbook must respect:

| Action                                                                                          | Class | Why                                                                                                          |
| ----------------------------------------------------------------------------------------------- | ----- | ------------------------------------------------------------------------------------------------------------ |
| `SET LOCAL ROLE authenticated` / `anon` / `app_owner`, plus `set_config(..., true)` claims      | **R** | Changes only session identity and transaction-local settings; touches no object                              |
| `SELECT` on `pg_catalog`, `information_schema`, `pg_policies`, `has_*_privilege()`              | **R** | Read-only inspection                                                                                         |
| `BEGIN … ROLLBACK` around behavioural probes with **no** write-class statement                  | **R** | No durable change                                                                                            |
| `BEGIN … ROLLBACK` containing `ALTER TABLE` / `GRANT` / `INSERT` / … (A-20 control, A-28, A-29) | **W** | The write executes before the rollback; the full gate is required before each such transaction               |
| Fixture `CREATE`/`ALTER`/`DROP`, `GRANT`/`REVOKE`, `ALTER DEFAULT PRIVILEGES`                   | **W** | Durable schema or privilege change                                                                           |
| `INSERT`/`UPDATE`/`DELETE`/`TRUNCATE` outside a rolled-back transaction                         | **W** | Durable data change                                                                                          |
| Teardown (`DROP OWNED BY`, `DROP ROLE`, `supabase stop --no-backup`, project deletion)          | **W** | Destructive; irreversible. Requires the full gate **and** the environment banner immediately before the step |

A read-only role switch is **not** proof that the target is safe for writes, and a Class W step is **not** automatically destructive: gating a `GRANT` is not the same operation as tearing the stack down. Each destructive step is itemised separately in the runbook with its own gate record.

**Check 1 — connection target (independent of Check 2)**

Record the client side first, verbatim, in the evidence file: the exact connection string or `psql` arguments, `host`, `port`, socket path, `dbname`, `sslmode`, and `application_name`. Then read the server side:

```sql
select current_database()                                       as database_name,
       current_user                                             as current_user_name,
       session_user                                             as session_user_name,
       inet_server_addr()                                       as server_addr,
       inet_server_port()                                       as server_port,
       current_setting('listen_addresses', true)                as listen_addresses,
       current_setting('unix_socket_directories', true)         as unix_socket_directories,
       current_setting('port', true)                            as configured_port,
       current_setting('application_name', true)                as application_name,
       pg_backend_pid()                                         as backend_pid;
```

Classify using the **client-side transport actually used** together with the server-side metadata. `inet_server_addr()` is only one input, and there are three legitimate local shapes:

| Class                        | Client side                                                                              | Server side                                                                                                                              | Verdict                                                                                            |
| ---------------------------- | ---------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| **TCP loopback**             | `host=127.0.0.1` (or `::1`, or `localhost` resolving to one of them)                     | `inet_server_addr()` is `127.0.0.1`/`::1`; port is the recorded published port                                                           | Accept only when loopback is a recorded transport                                                  |
| **Docker bridge / internal** | `host=172.17.0.1`, `host=host.docker.internal`, a container name, or a WSL2 host address | `inet_server_addr()` is a bridge/container address (e.g. `172.16.0.0/12`) or the container-side address; port mapping matches the record | Accept for the local stack when container, network, published port and stack are the recorded ones |
| **Unix-domain socket**       | `host=/var/run/postgresql` or a `psql` default socket                                    | `inet_server_addr()` and `inet_server_port()` are `NULL`; `unix_socket_directories` contains the client's socket directory               | Accept when the client socket path and `unix_socket_directories` match the record                  |
| **Anything else**            | Hosted hostname, public IP, pooler/Supavisor host, tunnel, or an unrecorded address      | Any                                                                                                                                      | **Abort**                                                                                          |

Explicit rules:

- **`inet_server_addr()` is not required to equal `127.0.0.1`.** Requiring that rejects legitimate Docker Desktop, WSL2, rootless-Docker, and remote-Docker setups and is not a security property.
- **`NULL` from `inet_server_addr()` is not automatically a failure.** It is the normal result of a Unix-socket connection and is a pass **only** when a matching socket path and `unix_socket_directories` are recorded. `NULL` with a TCP client record is contradictory evidence and fails closed.
- A client `host` that merely _resolves_ to loopback does not prove the endpoint is local; the recorded transport and the server-side values must agree with each other and with the provisioning record.
- `current_database()` must match the recorded database name. A correct cluster reached through the wrong database (for example a restored copy) is a mismatch.

The project marker may be recorded for correlation only:

```sql
select current_setting('poc.target_id', true) as runbook_correlation_label;  -- evidence only; never a pass/fail control
```

**Check 2 — server identity (independent of Check 1, captured at provisioning)**

At local-stack provisioning, connect with a bootstrap administrator session to the stack and record in the POC runbook:

```sql
select system_identifier from pg_control_system();
select current_setting('server_version_num') as server_version_num,
       current_setting('data_directory')      as data_directory;
```

`pg_control_system()` reads the control file and may be restricted to superusers or to members of a monitoring role. That is why the value is captured by a **bootstrap administrator connection**, not by `poc_runner`. Do not grant `poc_runner` extra privileges to make this check convenient.

Before a Class W step, obtain the live value through the same bootstrap path and compare:

```sql
select system_identifier from pg_control_system();
```

- A match against the recorded value is required.
- A mismatch, an empty result, `permission denied for function pg_control_system`, an unavailable function, or a bootstrap connection that cannot be established **fails closed**. There is no weaker fallback: do not substitute `version()`, `server_version_num`, hostname, `current_database()`, the project URL, or `poc.target_id`.
- The bootstrap evidence must be captured **immediately before** the write session and must record: expected identifier, observed identifier, bootstrap `pg_backend_pid()`, test-session `pg_backend_pid()`, both connection targets, and the UTC timestamp.
- If the test session reconnects, or its `pg_backend_pid()` changes after the evidence was captured, the gate must be repeated. Pooling can hide this, so the local POC must connect directly rather than through a pooler.
- The bootstrap connection is also subject to Check 1. Identity evidence gathered over an unverified transport is not evidence.

**Environment banner and abort rule**

Before each Class W step, record verbatim: "TARGET = local Supabase stack; NOT `eipzeawewoyxtkrxexps`." If any required identity evidence is missing, ambiguous, or unexpected, abort before the write. A single mismatch invalidates the run and requires teardown.

**Fail-closed matrix (no exceptions, no operator judgement)**

| Condition                                                 | Result                               |
| --------------------------------------------------------- | ------------------------------------ |
| Provisioning record absent or unsigned                    | Abort all Class W steps              |
| Client transport not recorded verbatim                    | Abort                                |
| `inet_server_addr()` `NULL` and no matching socket record | Abort                                |
| Server address/socket/port not consistent with the record | Abort                                |
| `current_database()` differs from the record              | Abort                                |
| `system_identifier` unavailable, empty, or mismatched     | Abort                                |
| `system_identifier` observed over an unverified transport | Abort                                |
| Backend PID changed since evidence capture                | Re-gate; do not write until repeated |
| Anything ambiguous                                        | Abort and re-provision               |

The inspected project `eipzeawewoyxtkrxexps` remains prohibited as a fixture target, and no hosted project of any kind is a POC-A target in this revision. A successful connection-target check does **not** authorize any hosted endpoint. Because `system_identifier` is compared against a locally provisioned value, neither the prohibited project nor any other hosted endpoint can satisfy Check 2.

#### 7.2.2 Local stack provisioning blueprint (planned; not executed)

This subsection fixes the operational decisions the earlier revision left open: where the CLI project lives, which PostgreSQL major version is pinned, how a session reaches the database, how the stack is bound, which ports must be free, how the single fixture password is held, and how schema exposure is checked before any fixture exists. **Nothing here has been executed.** No directory, network, configuration file, container or password described by this section exists.

**A. Isolated Docker network and loopback-only host bindings**

The stack's published ports are bound to loopback at the network level. Run in the host shell; both commands are Class W and both gated:

```bash
docker network create \
  -o com.docker.network.bridge.host_binding_ipv4=127.0.0.1 \
  chatty-poc-a-net

SCRATCH="$(cygpath -w "$TEMP/chatty-poc-a")"   # recorded absolute scratch path (§7.2.2 B)
supabase --workdir "$SCRATCH" start --network-id chatty-poc-a-net
```

Verification after the stack is healthy and before the provisioning record is signed:

```bash
docker ps --filter name=supabase --format '{{.Names}}\t{{.Ports}}'
docker port supabase_db_chatty-poc-a 5432/tcp
```

Accept only bindings of the form `127.0.0.1:<port>`. A binding on `0.0.0.0`, `::`, a LAN address or a hostname is a **preflight failure**: stop the stack and correct the network before any fixture exists. The published database port is nevertheless **not used by any POC session** (§7.2.2 D); it exists only because the CLI publishes it.

If the pinned CLI version does not accept `--network-id`, the binding verification above is the control, and the run proceeds only when every published port is loopback-only. Do not fall back to a stack bound on all interfaces. This is a live check against `supabase --workdir <scratch> start --help` at provisioning: the flag is documented for the `start` command, and its exact spelling is confirmed there before the stack is created.

**B. Scratch project directory lifecycle, explicit `--workdir`, and repository isolation**

The CLI project lives **outside the Git repository**, in a dedicated temporary directory. `supabase init` in the repository is prohibited: it would create `supabase/config.jsonc` there, contradicting `supabase/README.md`, §3.6 and §12, and would leave the repository modified by a test procedure.

**Pinned CLI and configuration format.** This runbook pins **Supabase CLI `3.4.0`** — released 2026-11-24, a stable release (not a `-beta`/`-next` pre-release) — from the official release note at `https://github.com/supabase/cli/releases/tag/v3.4.0`, verified on **2026-12-02**. The same note, the CLI changelog entry _"supabase init creates config.jsonc for new projects"_, and the `supabase init` CLI reference all state that from v3.4.0 `supabase init` creates **`supabase/config.jsonc`** (JSON with comments) instead of `supabase/config.toml`. The CLI reads `config.jsonc`, `config.json` or `config.toml` with **identical keys**, and a `config.json`/`config.jsonc` takes precedence over `config.toml`. Consequences for this runbook:

- The scratch project uses **`supabase/config.jsonc`**, the format the pinned version writes. `supabase/config.toml` and `supabase/config.json` are **not** used anywhere in this procedure.
- **No conversion step is required**, because TOML is not retained. The documented alternative, `supabase config convert --to toml`, is out of scope; choosing it later would be a reviewed change to this section, not an operator convenience.
- `supabase init` is documented to create the **configuration file**. It is **not** documented to create `supabase/seed.sql` or an empty `supabase/migrations/` directory, so this runbook claims neither; earlier revisions of this report asserted both and that assertion is withdrawn. No seed file is created, so `db.seed.enabled` stays at its default (`true`) with nothing to apply, and no migration is created or run.

**The scratch path is fixed and passed explicitly.** The intended directory is `%TEMP%\chatty-poc-a`, resolved at run time to its absolute Windows path (typically `C:\Users\<user>\AppData\Local\Temp\chatty-poc-a`), recorded verbatim in the provisioning record (§7.2.1) and repeated in every evidence header. Every CLI invocation passes that path through the **global `--workdir` flag**, documented as _"path to the directory containing your `supabase/` folder; used exactly as given, with no ancestor directory search (defaults to searching upward from the current directory)"_. The current working directory is never relied on, and the documented environment-variable equivalent `SUPABASE_WORKDIR` is not used, so that each recorded command is self-describing.

```bash
SCRATCH="$(cygpath -w "$TEMP/chatty-poc-a")"   # absolute Windows path; Git Bash
supabase --workdir "$SCRATCH" init
```

`--workdir` names the directory that **contains** `supabase/`, not `supabase/` itself. A command that omits it can discover the repository's own `supabase/` directory by searching upward from whatever directory the shell happens to be in — exactly the accident this rule prevents. `--workdir` values are Windows paths that do not begin with `/`, so Git Bash performs no MSYS path conversion on them; if a value ever does begin with `/` or contains `:`, prefix that single command with `MSYS_NO_PATHCONV=1` (the same control described in §7.2.2 D).

| Phase          | Action                                                                                                                                                     | Invocation                                            | Class |
| -------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------- | ----- |
| **Preflight**  | Repository `supabase/` contains exactly `README.md`; `git status --porcelain --untracked-files=all -- supabase/` is empty; `supabase --version` is `3.4.0` | `ls -A supabase/`; `git status`; `supabase --version` | R     |
| **Create**     | `supabase --workdir <scratch> init` — creates `<scratch>\supabase\config.jsonc` outside the repository                                                     | explicit `--workdir`                                  | W     |
| **Configure**  | Edit `<scratch>\supabase\config.jsonc`: `project_id`, `api.schemas`, ports, `db.major_version`, `analytics`, `edge_runtime`                                | explicit absolute file path                           | W     |
| **Execute**    | Every `supabase …` command passes `--workdir <scratch>`; every SQL session uses the client container (§7.2.2 D)                                            | explicit `--workdir`                                  | —     |
| **Stop**       | `supabase --workdir <scratch> stop --no-backup` — never `--all` (§7.10)                                                                                    | explicit `--workdir`                                  | W     |
| **Postflight** | Repository `supabase/` again contains exactly `README.md`; repository-wide `git status` shows only this report                                             | `ls -A supabase/`; `git status`                       | R     |
| **Remove**     | Delete the scratch directory tree, including any file the CLI left behind                                                                                  | `rm -rf` on the recorded path                         | W     |

Rules that make the location observable rather than assumed:

- `project_id` is `"chatty-poc-a"`, unique to this run, so its volumes cannot collide with another local stack.
- The **preflight is a gate**: a `supabase/` directory containing anything besides `README.md`, a non-empty `git status` for that path, or a CLI version other than `3.4.0` stops the run **before** the CLI writes anything. A different version would also mean a different `init` output, so the recorded format could no longer be assumed.
- The **postflight is a gate too**: after teardown and after step 10, `supabase/` must again contain exactly `README.md`, and `git status --porcelain --untracked-files=all` in the repository must show only this report. A `supabase/` change is a procedure failure, not a convenience.
- The directory holds no credential except the `PGPASSFILE` described in §7.2.2 E, which lives in a Docker named volume outside the tree and is removed at teardown.

Documented minimal configuration (**not written by this task**) — `supabase/config.jsonc`, the format the pinned CLI creates:

```jsonc
{
  // <scratch>\supabase\config.jsonc — outside the repository.
  "project_id": "chatty-poc-a",
  "api": {
    "port": 54321,
    "schemas": ["public", "storage", "graphql_public"],
  },
  "db": {
    "port": 54322,
    "major_version": 17,
  },
  "studio": { "port": 54323 },
  "analytics": { "enabled": false },
  // Disables the local Edge Runtime service, so the 8083 inspector is not
  // published. The binding gate is still the port inventory (§7.2.2 F).
  "edge_runtime": { "enabled": false },
}
```

`api.schemas` is written out **explicitly**, and its value is exactly the documented default `["public", "storage", "graphql_public"]` (`public` and `storage` are always included by the CLI). Stating the default explicitly keeps the file, the effective PostgREST value and the exposure preflight (§7.2.2 G) in agreement without depending on a default that could change between CLI releases. `app` and `app_private` are absent, and **their absence** — not the presence of the platform schemas — is the property under test.

`db.major_version` is set to `17` because the CLI default is `15` (§7.2.2 C).

**`edge_runtime.enabled` — Pass 6.1 reconciliation.** Pass 6 claimed that the pinned version documented `edge_runtime.policy` **but not** `edge_runtime.enabled`. That claim is **withdrawn**: both the current reference and the pinned release's own schema document `enabled`, so the earlier statement was wrong, not merely unconfirmed.

- **Current documentation.** `https://supabase.com/docs/guides/local-development/cli/config`, read **2026-12-02**, lists `edge_runtime.enabled` as a **boolean with default `true`**, described as _"Enable the local Edge Runtime service for Edge Functions"_, alongside `edge_runtime.policy` (string; documented default `"oneshot"`, options `oneshot` / `per_worker`) and `edge_runtime.inspector_port` (default `8083`). The page documents the same keys for `config.toml` and `config.jsonc`.
- **Pinned-version verification.** Current documentation alone would not establish support for `3.4.0`, so the tag itself was read. At `v3.4.0`, `packages/config/src/edge_runtime.ts` defines `enabled` as a boolean with `defaultEnabled = true`, `policy` as the enum `oneshot`/`per_worker`, `inspector_port` defaulting to `8083`, and `deno_version` to `2`. The `init` template for the same tag (`apps/cli/src/shared/init/project-init.templates.ts`) writes `"edge_runtime": { "enabled": true, "policy": "per_worker", "inspector_port": 8083, "deno_version": 2 }` into the `config.jsonc` it creates, and the tag's published config JSON Schema (`apps/cli/schemas/config/v1.json`) carries `enabled` with `"default": true`. The key is therefore part of the pinned version's accepted configuration, not an undocumented extra.
- **What `enabled` means.** It switches the local Edge Runtime service on or off. `false` means the service is **not started**, so it publishes no 8083 inspector listener at all; `true` — the default, and the value `init` writes — starts the service and binds the inspector on `inspector_port`. POC-A runs no Edge Functions, so disabling the service removes the listener rather than relocating it, and `inspector_port` is left at its default. This matches the report's intended use exactly: the key is written to keep 8083 unbound, not to reconfigure the runtime.
- **`policy` is deliberately not set.** The report does not depend on request-handling policy, and the two sources disagree on its default: the documentation says `"oneshot"`, while the pinned source sets `defaultPolicy = "per_worker"`. That discrepancy is recorded here rather than resolved, because it is **not load-bearing** for this runbook — no Edge Function is served, and `enabled = false` prevents the service from starting regardless of policy. Anyone who later enables the runtime must not assume either default.
- **Documented expectation, not a live observation.** No CLI and no Docker command was run in this pass, so nothing above was observed against a running stack. Live confirmation is retained and unchanged in substance: §7.2.2 F's port inventory and binding check remain the gate. With `enabled = false` the expectation is that **8083 is absent** from the post-start inventory; with the service enabled it must be `127.0.0.1:8083` only. The observed result is recorded verbatim in the provisioning record. If `3.4.0` nevertheless rejected the key — which its own schema contradicts — that is recorded as a schema/binary discrepancy and the key is removed, and the run then proceeds **only** if 8083 is loopback-bound; the gate is never relaxed to accommodate the key.

**L-8 — `supabase stop` and the configuration format.** `supabase stop` is documented as requiring a project configuration in the working directory; older reference pages say `supabase/config.toml`, while the pinned version reads `config.jsonc`, `config.json` or `config.toml` interchangeably and `supabase start` is explicitly documented as accepting "the `supabase/config.jsonc` that `supabase init` creates, or an existing `supabase/config.json` or `supabase/config.toml`". Because teardown passes `--workdir <scratch>` and that directory contains `supabase/config.jsonc`, the project resolves without relying on the current directory. The residual ambiguity — the `stop` page's older `config.toml` wording — **cannot be settled from documentation alone**, so it is settled by a live check at execution time, recorded in the provisioning record: `supabase --workdir <scratch> status` resolves the project, and `supabase --workdir <scratch> stop --no-backup` acts on it. If the pinned binary rejects the JSONC project at `stop`, that is a **blocker for teardown**, recorded as such; it is not worked around by copying files into the repository or by using `--all`.
**C. PostgreSQL 17 is pinned**

`db.major_version = 17`, recorded together with the observed `server_version_num` (`1700xx`) and the `supabase/postgres:17.*` image tag. Consequences for the specification:

- The PG16+ forms are the graded forms: A0-1's `m.inherit_option` / `m.set_option`, and §7.5 step 3's `grant … with inherit false, set true`.
- A re-pin to 15 is not a config-only change: it requires the PG15 branch in §7.5 plus edits to A0-1's membership query and A-32's expectations, reviewed together.
- The local major version need not match the hosted project for POC-A, because no hosted project is a target and no `db diff` runs. A future `db diff` against a linked project would require alignment, which is out of scope here.

**D. Client transport: a dedicated container over TCP**

POC-A does not use a host-installed `psql`, and one is not required. Every session is opened from a client container on the POC network. The `PGPASSFILE` is a read-only **named volume**, not a Windows bind mount (§7.2.2 E):

```bash
MSYS_NO_PATHCONV=1 docker run --rm -it \
  --network chatty-poc-a-net \
  -e PGPASSFILE=/pgpass/pgpass \
  -v chatty-poc-a-pgpass:/pgpass:ro \
  postgres:17 \
  psql -w -h supabase_db_chatty-poc-a -p 5432 -U poc_runner -d postgres
```

The bootstrap (`-U postgres`) and owner-bound administrative sessions use the same invocation with a different starting user; the stack's local default password is read from `supabase status` and is not a new credential. `-w` (never prompt) is mandatory: it makes a missing or unreadable password file a hard connection failure instead of an interactive prompt that a human could satisfy and thereby hide the defect.

**L-6 — Git Bash path conversion.** Git Bash (MSYS2) rewrites command-line arguments that look like POSIX absolute paths into Windows paths, so `-v chatty-poc-a-pgpass:/pgpass:ro` can be delivered as something like `...;/pgpass` with `/pgpass` expanded, and `PGPASSFILE=/pgpass/pgpass` can be rewritten to a `C:/Program Files/Git/...` path that does not exist inside the container. Prefix **that single command** with `MSYS_NO_PATHCONV=1` (or `MSYS2_ARG_CONV_EXCL='*'`), which disables the translation for it only. This does not weaken isolation and does not expose a credential: it changes host-side argv translation for one invocation, the password lives only inside the volume, the mount stays read-only, and the network, user and image are unchanged. Do not "fix" the problem by using a Windows path for the mount target or by exporting `PGPASSWORD`.

Why this shape:

- It is a genuine client-to-server TCP connection with a non-`NULL` `inet_server_addr()`, so Check 1 records real evidence rather than a same-container special case.
- It is reproducible: the exact argv is recorded once and re-used, and the client image is pinned to the same major version as the stack so client and server behaviour agree.
- It removes the host from the trust path: no host `psql`, no host driver, no host-published database port, and no host `.pgpass`.
- It gives libpq a password file whose Unix permissions are real rather than Windows-synthesized (§7.2.2 E).

**Recorded evidence for Check 1.** Client side: the `docker run` argv verbatim — network name, client image and digest, `-h` target, `-p`, `-U`, `-d`, `application_name`. Server side: `current_database()`, `current_user`, `session_user`, `inet_server_addr()`, `inet_server_port()`, `current_setting('unix_socket_directories', true)`, `pg_backend_pid()`.

**E. Exactly one local fixture credential: `poc_runner`'s password**

`poc_runner` is a `LOGIN` role, so it needs a password. That password is the **only** credential POC-A creates; everything else is a local stack default. (No credential is generated by this documentation task — §13.)

- **Generated once at provisioning** from the host CSPRNG and piped directly into a container that writes it into a Docker **named volume**, never onto the Windows filesystem:

```bash
printf 'supabase_db_chatty-poc-a:5432:postgres:poc_runner:%s\n' "$(openssl rand -base64 32)" \
  | MSYS_NO_PATHCONV=1 docker run --rm -i -v chatty-poc-a-pgpass:/pgpass postgres:17 \
      sh -c 'umask 077; cat > /pgpass/pgpass'
```

Base64 output contains no `:` and no newline, so the field is valid `pgpass` syntax without escaping, and the value never appears in argv, in a container `-e` value, or in a SQL statement. Only the **path** `PGPASSFILE=/pgpass/pgpass` is passed as an environment variable.

- **Binding the value to the role (EB-1).** Generation is not assignment. `create role poc_runner login …` (§7.5 step 2) creates the role with **no** `PASSWORD` clause, and PostgreSQL has no facility that reads a `pgpass` file to _set_ a password: `PGPASSFILE` is libpq **authentication input**, not a password-assignment mechanism. Without the step below the volume holds a value the server never learns, and every `poc_runner` login fails — the run cannot start. The value is therefore moved from the volume into `ALTER ROLE` inside the trusted container environment, in two gated steps.

  **Step 1 — administrative path preflight (Class R).** The database container is the trusted environment: its own `pg_hba.conf` matches socket connections by peer identity and loopback TCP (`127.0.0.1/32`) by `trust`, so an administrative session inside that container needs no password and therefore no credential handling at all. That is the property the next step relies on, so it is checked rather than assumed:

```bash
docker exec supabase_db_chatty-poc-a \
  psql -X -q -w -h 127.0.0.1 -p 5432 -U postgres -d postgres -c 'select 1'
```

Expected: `1`, exit status `0`, no prompt. `-w` (never prompt) is mandatory here too. A prompt, an authentication failure, a different value or a non-zero exit is a **stop**: the assignment must not be attempted through a prompt, `PGPASSWORD`, an edit of `pg_hba.conf`, or a copied credential. If the observed `pg_hba.conf` inside this stack differs from the above, record the effective lines and stop for review — the mechanism is the loopback-trust administrative session, and it does not silently become something else.

**Step 2 — apply the stored value (Class W, gated by §7.2.1).** A throwaway helper container mounts the credential volume **read-only**, validates it, and emits exactly one `ALTER ROLE` statement on stdout; the database container executes that stream from stdin. The value exists only inside the two containers and the kernel pipe between them:

```bash
(
  set -o pipefail          # the helper's exit status must not be masked by psql
  MSYS_NO_PATHCONV=1 docker run --rm -v chatty-poc-a-pgpass:/pgpass:ro postgres:17 sh -c '
  set -eu
  f=/pgpass/pgpass
  prefix=supabase_db_chatty-poc-a:5432:postgres:poc_runner:
  fail() { printf "%s\n" "$1" >&2; exit 1; }
  [ -f "$f" ]  || fail "password file missing"
  [ -r "$f" ]  || fail "password file unreadable"
  [ -s "$f" ]  || fail "password file empty"
  mode=$(stat -c %a "$f")
  [ $(( 0$mode & 077 )) -eq 0 ] || fail "password file mode $mode is not 0600 or stricter"
  [ "$(wc -l < "$f")" -eq 1 ] || fail "password file must contain exactly one line"
  IFS= read -r line < "$f" || fail "password file unreadable"
  case "$line" in
    "$prefix"?*) ;;
    *) fail "pgpass line does not match the recorded host/port/database/user prefix" ;;
  esac
  pw=${line#"$prefix"}
  [ -n "$pw" ] || fail "password field empty"
  case "$pw" in
    *[!A-Za-z0-9+/=]*) fail "password field is not the base64 value generated at provisioning" ;;
  esac
  printf "\134set VERBOSITY sqlstate\nalter role poc_runner password %s;\n" "$pw"
' \
  | docker exec -i supabase_db_chatty-poc-a \
      psql -X -q -w -v ON_ERROR_STOP=1 -h 127.0.0.1 -p 5432 -U postgres -d postgres
)
echo "assignment_status=$?"     # must print 0; non-zero comes from a helper check or from psql
```

**Why this satisfies the secret-handling restrictions.**

- **Same secret, one source.** The only value read is field 5 of the `pgpass` line already written by the generation step; nothing new is generated, derived or entered. The line's prefix is asserted first, so a file belonging to another host, port, database or user cannot be applied to `poc_runner`.
- **Not in host argv or shell history.** The host command line contains only the volume name, the mount point, the container name and the SQLSTATE setting. The value is assembled inside the helper container from the mounted file.
- **Not in a recorded SQL literal.** The statement text the runbook records contains `%s`, not the value; the literal exists only in the stream the helper writes and `psql` reads. This is the "statement form is unavoidable" case anticipated by the prohibition below, recorded with the literal shown as a template rather than redacted after the fact.
- **Not printed.** `psql` runs with `-q` and reads its script from stdin, so it neither echoes the command nor prints a command tag; the helper prints nothing on success. Errors are reduced to `\set VERBOSITY sqlstate`, so a failure emits only a SQLSTATE (for example `ERROR: 42704` for an absent role) and never repeats the statement back into the captured terminal output — the one path by which `psql` would otherwise reproduce the literal.
- **Not in a host file, environment or container label.** The volume stays read-only; nothing is written to the Windows filesystem, no `-e` value carries the secret, and no `PGPASSWORD` is set in either container.
- **Fail closed.** Missing, unreadable, empty, multi-line, wrong-prefix or non-base64 content, and any mode with group/other bits, abort before a single byte of SQL is produced, so `psql` receives an empty stream and the pipeline exits non-zero. `ON_ERROR_STOP=1` and the status echo make a failed `ALTER ROLE` a stop rather than a warning.
- **The helper's stdout is secret-bearing.** Never run it outside the pipeline above, never redirect it to a file or to the terminal, and never add `-x`, `-a`/`--echo-all` or `-e` to either side. If the value must be re-derived for diagnosis, re-read the volume; never echo the file.

**Verification without exposure.** Run in the database container; it reports that a verifier exists, never what it is:

```bash
docker exec supabase_db_chatty-poc-a \
  psql -X -q -w -h 127.0.0.1 -p 5432 -U postgres -d postgres \
  -c "select rolname, rolcanlogin,
             (rolpassword like 'SCRAM-SHA-256\$%') as scram_verifier_set
      from pg_authid where rolname = 'poc_runner';"
```

The assignment creates no new credential and no new approval: it uses the value AP-16 already covers, inside the provisioning run gated by AP-04, AP-05 and AP-15, and it writes nothing to this host.

Expected: exactly one row, `poc_runner | t | t`. `rolcanlogin = f` means the role was created wrongly; `scram_verifier_set = f` means the server stored no verifier (the assignment did not apply) or an MD5 one (`password_encryption` is not `scram-sha-256`) — both are **stops**, and `rolpassword` itself is never selected or recorded. Authentication is then proved by the ordinary `-w` `PGPASSFILE` login of §7.2.2 D, whose output is limited to identity columns; a login that succeeds only because the stack trusts the network is invalid (failure criterion 32). The `poc_runner` role must exist before step 2 (`42704` otherwise); it is created by §7.5 step 2, so the assignment follows that statement immediately.

- **Why a volume rather than a host file (M-1).** libpq enforces its own mode check inside the client container: it **ignores** a password file that is readable by group or others and warns `password file "…" has group or world access; permissions should be u=rw (0600) or less`. A Windows host file bind-mounted into a Linux container arrives with synthesized permissions (commonly `0777`), so a host-side `chmod 600` or a restricted Windows ACL proves nothing inside the container and the file is silently skipped. Writing it inside a volume with `umask 077` produces a real `-rw-------` that libpq accepts. Documented format:

```
# host:port:database:user:password
supabase_db_chatty-poc-a:5432:postgres:poc_runner:<generated-at-provisioning>
```

- **Verify that libpq actually reads it, and fail closed otherwise.** Two checks, both recorded:

```bash
MSYS_NO_PATHCONV=1 docker run --rm -v chatty-poc-a-pgpass:/pgpass:ro postgres:17 \
  sh -c 'ls -l /pgpass/pgpass'          # must show -rw------- (0600 or stricter)
# then, from the client container invocation of §7.2.2 D with -w:
#   stderr must contain no "password file ... has group or world access" warning,
#   no "fe_sendauth: no password supplied", and no prompt.
```

Any other mode, any warning, any prompt, or a connection that succeeds only because the server trusts the network is a **stop**: fix the volume, never the client. A run whose connection was established without a readable password file is invalid (failure criterion 26).

- **Prohibited, without exception:** `PGPASSWORD`; a password supplied through `psql`'s password prompt inside an interactive sequence that is later recorded; a password in a connection URI, in `docker run -e`, in a container label, in a shell variable that is exported into a child process's environment, or in `ALTER ROLE … PASSWORD '…'` text that the runbook records. The only permitted assignment form is the stdin-only pipeline above, whose recorded text carries `%s` instead of a literal; any other statement form, a literal copied into a file, or a redaction written after the fact is a failure (criterion 32).
- **The provisioning record stores its location, mode and digest, not its value**: volume name, in-container path, observed `-rw-------`, creation timestamp, and a SHA-256 of the file computed **inside** the container. Never the password, and never a truncated or encoded form of it.
- **Never in** the evidence file, the runbook, this report, a commit, a chat message, shell history or a container label. A run whose evidence contains it is invalid (failure criterion 26).
- **Removed at teardown**: the role is dropped (§7.10 step 7), the volume is deleted (§7.10 step 10b), and the cluster is destroyed (§7.10 step 8). A dropped role's password is worthless, and the volume no longer exists to be recovered.

This is why §7.2's credentials row reads "local stack defaults **plus one** generated fixture password": the earlier wording would have been false the moment `poc_runner` logged in.

**F. Complete local port inventory and conflict preflight**

All values are CLI defaults, recorded so a conflict is detected before any container starts rather than diagnosed as a stack failure afterwards.

| Port  | Service                                     | Bound by default                                                                         | Needed by POC-A                                    |
| ----- | ------------------------------------------- | ---------------------------------------------------------------------------------------- | -------------------------------------------------- |
| 54320 | shadow database                             | only for `db diff`                                                                       | no (no diff runs)                                  |
| 54321 | API gateway (REST, Auth, Storage, Realtime) | yes                                                                                      | only for the exposure preflight (§7.2.2 G)         |
| 54322 | PostgreSQL                                  | yes                                                                                      | **no** — the POC client uses the container network |
| 54323 | Studio                                      | yes                                                                                      | no (optional for human inspection)                 |
| 54324 | Mailpit web UI                              | yes                                                                                      | no                                                 |
| 54325 | Mailpit SMTP                                | yes                                                                                      | no                                                 |
| 54326 | Mailpit POP3                                | yes                                                                                      | no                                                 |
| 54327 | Logflare (analytics)                        | no — `analytics.enabled = false`                                                         | no                                                 |
| 54328 | vector (analytics ingest)                   | no — same setting                                                                        | no                                                 |
| 54329 | PgBouncer (pooler)                          | no — `db.pooler.enabled = false`                                                         | no                                                 |
| 8083  | Edge runtime inspector                      | yes by default; **not** published here because `edge_runtime.enabled = false` (§7.2.2 B) | no                                                 |

Conflict preflight, in the host shell, before `docker network create`:

```bash
netstat -ano -p tcp | grep -E ':(54320|54321|54322|54323|54324|54325|54326|54327|54328|54329|8083)\b' | grep LISTENING
docker ps --format '{{.Names}}\t{{.Ports}}'
```

Expected: **no output** from the first command, and no container publishing any of those ports in the second. Any listener is a **stop**: identify and stop the other service. Do not renumber the POC stack to dodge a conflict — the provisioning record, every recorded command and the evidence headers use the documented defaults, and renumbering after the record is signed invalidates the identity evidence.

The web development ports `5173` and `4173` belong to the client, not to the stack, and POC-A does not start the client.

**L-7 — Docker VM memory preflight.** The Supabase CLI documents that _"it is recommended to have at least 7GB of RAM to start all services"_. That recommendation applies to the memory the **container VM** can use, not to host RAM: on Docker Desktop the Linux VM has its own allocation, so a 16 GB host with a 4 GB VM fails service health checks that a host-RAM check would have predicted as passing. Before `docker network create`:

```bash
docker info --format '{{.MemTotal}}'    # bytes available to the Docker VM
```

Require at least `7516192768` bytes (7 GiB). A smaller value, an error, or an unanswered daemon is a **stop**: raise the Docker Desktop VM allocation, restart the daemon, and re-check. The observed byte value is recorded in the provisioning record. A host-RAM figure is never accepted as a substitute, and no host memory query is evidence about the VM.

**G. Local Data API exposure preflight (`app` must be absent)**

`app` is not exposed for POC-A, and this is verified locally rather than assumed. Three independent read-only checks, all Class R, all before any fixture exists:

1. **Configured value** — `api.schemas` in the scratch `<scratch>\supabase\config.jsonc`, recorded verbatim. The documented default is `["public", "storage", "graphql_public"]`, and §7.2.2 B writes that value explicitly, so the file states what the preflight expects. `app` and `app_private` must not appear.
2. **Effective PostgREST value** — the running REST container's own configuration, read from its environment or config file inside the container (for example `PGRST_DB_SCHEMAS`). This catches a value that differs from the file.
3. **Discriminating profile test (M-2)** — one request that carries an `Accept-Profile` header for the schema whose exposure is in question:

```bash
curl -sS -D - -o /tmp/poc_a_profile_body.json \
  -H "apikey: <local anon key from supabase status>" \
  -H "Accept-Profile: app" \
  "http://127.0.0.1:54321/rest/v1/profiles"
```

**Expected: HTTP `406` with `{"code":"PGRST106","message":"The schema must be one of the following: public, storage, graphql_public"}`.** PostgREST validates the profile header against its configured schema list **before** it resolves any table, so `PGRST106` means _the schema is not exposed_, and nothing else. The message also states the effective exposed list, which is recorded verbatim (it is not a secret). The table name in the path is arbitrary: the table need not exist, which is the point of the test.

**Why the previous form is withdrawn.** A `404`/`PGRST205` ("Could not find the table … in the schema cache") is what an **already exposed** schema returns for a missing table, so it cannot distinguish "table absent" from "schema not exposed" — both produce the same status and code, and a passing verdict would have rested on an ambiguity. Neither is used as evidence now.

**Fail closed.** Only `406`/`PGRST106` whose schema list omits `app` and `app_private` passes. A `200`, a `401`/`403` (**the request never reached PostgREST's schema check**, so exposure was not tested), a `404`/`PGRST205`, a transport error, or a list containing `app` or `app_private` all **stop** the run: exposure cannot be established, and an unestablished exposure is treated as exposed.

The `/rest/v1/` root is not used for this check. It is the OpenAPI document, and Supabase documents that it accepts **only secret keys**, so a publishable or local `anon` key receives `401` there (B-08); that `401` says nothing about exposure. The local `anon` key used as `apikey` above is a stack default printed by `supabase status`; the evidence records **that it was used**, never its value.

Pass requires all three reads to agree that `app` and `app_private` are absent, with check 3 producing `PGRST106`. A mismatch is a **stop**: correct the local configuration before fixtures. Never add `app` to a local exposed-schema list to make a test resolve, and never move fixtures into `public` to work around it.

This preflight does **not** touch AP-14. AP-14 is the decision to expose `app` on the **hosted** project for POC-B's table route, B-15 and B-16; it is independent, unapproved, and unaffected by POC-A's local configuration (§8.2, §11). It should also be noted that the same `PGRST106` observation, made against a hosted project, would be evidence about _that_ project's configuration and could never be substituted for this local check.

**H. Ordering**

Repository-isolation preflight and pinned-version check (§7.2.2 B) → host preflight (Docker daemon, Docker VM memory ≥ 7 GiB, ports, only-stack inventory, exposure, network binding) → provisioning record signed → §7.2.1 Check 1 and Check 2 → A0 baseline → fixtures. Teardown is §7.10, whose session-authority table and transaction discipline are part of the procedure, and it ends with the repository-isolation postflight.

### 7.3 Prerequisites (owner approval required)

1. Supabase CLI installed at the **pinned** version `3.4.0` (released 2026-11-24, stable; official release note verified 2026-12-02) — currently absent, and installation is prohibited in this task. Delete any other installed version rather than assuming compatibility: `supabase --version` must print exactly `3.4.0`, because that version determines the `supabase init` output (`supabase/config.jsonc`). The CLI project is created **outside the repository** in the dedicated scratch directory `%TEMP%\chatty-poc-a` (§7.2.2 B), and **every** CLI invocation passes `--workdir <absolute scratch path>`; the current working directory is never relied on. `supabase init` inside the repository is prohibited: it would create `supabase/config.jsonc` there, contradicting §3.6, `supabase/README.md` and §12. The repository-isolation preflight (only `README.md` in `supabase/`, clean `git status` for that path) must pass first, and the matching postflight must pass after teardown.
2. A local Docker runtime that is **installed and running**: `docker version` must return a server version, not only a client version. A CLI binary with no answering daemon is not sufficient. On Windows this is Docker Desktop on the `desktop-linux` context; the experimental native runtime does not support Windows. The Docker VM must also have at least 7 GiB available (§7.3 item 16).
3. Approval to create local fixtures.
4. A recorded baseline of role attributes and catalog state before fixtures.
5. The local stack provisioning record from §7.2.1: scratch project directory, pinned CLI and image versions, `db.major_version = 17`, the exact client-container `docker run` argv, Docker network name and loopback binding, published port mapping, database name, `PGPASSFILE` location, expected `system_identifier` and `server_version_num`, and the runbook correlation label. Without this record, no Class W step may run.
6. A dedicated POC runner role `poc_runner` with `LOGIN NOSUPERUSER NOBYPASSRLS NOINHERIT`, whose local password is generated once at provisioning, held only in a temporary `PGPASSFILE` inside a Docker named volume, and bound to the role by the stdin-only assignment of §7.2.2 E step 2, with an observed in-container mode of `-rw-------`, a `SCRAM-SHA-256` verifier and a verified libpq read; it is never printed, committed, passed on a command line, exported as `PGPASSWORD`, or recorded in evidence (§7.2.2 E). It must be a member of all three roles it needs to enter with `SET LOCAL ROLE`:
   - `app_owner` — for the A-20 owner test and for owner-run fixture steps;
   - `authenticated` — for A-16…A-19, A-22, A-26, A-27, A-29;
   - `anon` — for A-14, A-15, A-23, A-28.

   **Membership grants switching, not privileges.** `NOINHERIT` on `poc_runner` is mandatory, because `SET LOCAL ROLE` requires membership but an `INHERIT` member would already hold the target role's privileges _before_ the switch, which masks every RLS result. On PostgreSQL 16 and later, additionally grant each membership `WITH INHERIT FALSE, SET TRUE` so inheritance is disabled per membership as well as per role; on PostgreSQL 15 and earlier that clause does not exist, so `NOINHERIT` is the only control and must be verified at run time (A0-1). The local stack's `postgres` superuser must not be used for A-20 or any client-role test.

   **Ownership authority is delegated for the run, and that is deliberate.** Because the `app_owner` membership carries `SET TRUE`, `poc_runner` can enter the owner role and therefore holds temporary ownership-level authority over fixture objects **and over the definer functions themselves** — it can `CREATE OR REPLACE app.current_actor_id()`, rewrite policies, and drop fixtures. That authority is confined to the controlled POC run: it is what makes A-20 expressible at all, it is not available to `anon`/`authenticated` (neither is a member of `app_owner`, and A0-1 asserts exactly three membership rows, all originating at `poc_runner`), and §7.10 step 6 revokes the membership with a verification that `SET ROLE app_owner` now fails. See §7.6 "Runner ownership authority".

7. Explicit, verified confirmation that `app_owner` is `NOSUPERUSER` **and** `NOBYPASSRLS` (and `NOLOGIN`, `NOCREATEDB`, `NOCREATEROLE`, `NOREPLICATION`). This is asserted as a hard gate, not inferred from `NOLOGIN`: a table owner that is superuser or `BYPASSRLS` cannot produce valid `FORCE RLS` evidence, and A-20 aborts if either attribute is true. Provision with `create role app_owner nosuperuser nobypassrls ...` rather than relying on defaults, and re-assert from `pg_roles` before every owner test.
8. The explicit schema `USAGE` grant that the application tests require: `USAGE` on `app` for `authenticated`. Without it, A-16…A-19, A-22, A-26 and A-27 fail with `permission denied for schema app` — a provisioning defect, not an RLS finding. `anon` receives **no** `USAGE` on `app` or `app_private`, and `authenticated` receives **no** `USAGE` on `app_private`.
9. A resolved decision on `app_private.current_actor()`. The corrected fixture keeps `app_private` unreachable from client roles, so the helper has **no** client `EXECUTE` grant; it is reached only through `app.current_actor_id()`, the `SECURITY DEFINER` wrapper owned by `app_owner` in `app`, which is the single declared application identity surface. Granting `EXECUTE` on the private helper to `authenticated` without `USAGE` on `app_private` would be a dead and misleading grant, which is why it is removed. The private helper is itself **not** `SECURITY DEFINER` (§7.5), so it adds no owner-privileged surface of its own.

10. PostgreSQL **17** pinned in the scratch configuration (`db.major_version = 17`), with `server_version_num` and the image tag recorded (§7.2.2 C). On 16+ the memberships use `WITH INHERIT FALSE, SET TRUE`; the PG15 branch in §7.5 exists only for a documented re-pin, which must edit A0-1 and A-32 in the same review.
11. A dedicated Docker network created with `host_binding_ipv4=127.0.0.1`, and every published stack port verified to bind `127.0.0.1` only (§7.2.2 A). A non-loopback binding aborts the preflight.
12. `poc_runner` provisioned `NOCREATEROLE NOCREATEDB NOREPLICATION`, asserted in A0-1 and §7.6 rule 1. **Scoped precisely:** with those attributes, `poc_runner` cannot, _through its own session authority_, re-grant itself `app_owner` after §7.10 step 6 — it cannot create or administer roles, so the revoked membership cannot be recreated by the role that lost it. That is the claim this gate supports, and it is the only claim made. It is **not** a claim that `app_owner` can never be granted again on this cluster: a **BOOTSTRAP/HOST** actor holding the stack superuser can re-grant it (and can equally create any role, drop any object, or read every fixture). That authority is the disposable stack's own administrative authority, is outside `poc_runner`'s reach by construction, and is not something POC-A tests or can test. The two authorities must not be conflated: the runner's containment is what makes the teardown verification meaningful; the bootstrap's power is what makes the stack disposable. Concluding from a successful step 6b that _no_ actor can restore the membership would be false, and no such conclusion is drawn.
13. Verified existence of `auth.uid()` **and** `EXECUTE` on it for `app_owner` **and** `USAGE` on schema `auth` (§7.6 rule 2). `auth.uid()` is the predicate every fixture policy uses, and schema `USAGE` and function `EXECUTE` are separate privileges. **A missing function is a distinct failure:** if `auth.uid()` does not exist on the stack, `has_function_privilege('app_owner','auth.uid()','EXECUTE')` does not return `false` — it raises SQLSTATE **`42883` (`undefined_function`)**, because the function cannot be resolved at all. Any `42883` is a **mandatory preflight abort**: the prerequisite is absent, no policy test can be meaningful, and the error must be recorded as a missing prerequisite, never as an RLS or policy result. Existence is therefore checked first, with `select to_regprocedure('auth.uid()') as auth_uid_oid;` (`NULL` = absent, no exception raised), and only then the privilege query. If either existence, `EXECUTE` or schema `USAGE` is missing, abort: never grant it ad hoc during the run, never `CREATE` a substitute `auth.uid()`, and never record the resulting `42501` or `42883` as an RLS or policy result. §7.9 criterion 25 makes this a failure criterion.
14. A local exposure preflight proving `app` and `app_private` are absent from the Data API (§7.2.2 G): the configured `api.schemas`, the effective `PGRST_DB_SCHEMAS` inside the REST container, and a **discriminating** observed response — `Accept-Profile: app` returning `406`/`PGRST106` with a schema list that omits `app`. A `404`/`PGRST205` is **not** accepted as evidence, because it is also what an exposed schema returns for a missing table. Any other outcome fails closed as **exposure not established**. AP-14 remains a separate, unapproved POC-B decision and is not satisfied by any local check.
15. All eleven POC ports free at preflight (54320–54329 and 8083), verified before the network and stack are created (§7.2.2 F). A conflict is resolved by stopping the other service, never by renumbering the POC stack. The **only-stack** preflight also runs here: `docker ps --filter name=supabase` lists no local stack other than this run's, because `supabase stop --all` is prohibited (§7.10) and a teardown must be provably aimed at `chatty-poc-a` alone. Because `edge_runtime.enabled` is configured `false`, 8083 is expected to be **unbound** after start; the post-start inventory in §7.2.2 F records that observation, and any 8083 listener that is not loopback-only aborts the run.
16. **Docker VM memory ≥ 7 GiB**, read from `docker info --format '{{.MemTotal}}'` (≥ `7516192768` bytes). Host RAM is not a substitute and is not evidence about the VM (§7.2.2 F). A smaller value aborts before any container starts.
17. **Repository isolation, enforced twice**: the preflight confirms `supabase/` contains only `README.md` with a clean `git status` for that path, and the postflight confirms the same after teardown. A failure at either point invalidates the run, because a modified `supabase/` means a CLI command resolved the repository instead of the scratch directory (§7.2.2 B).

Creating these roles, schemas, and fixtures is part of POC-A provisioning, not of this report.

### 7.4 Phase A0 — Current-state inspection (read-only)

Run these before any fixture is created. They answer "what exists now" and must be preserved as the baseline.

#### Schema taxonomy used by every POC-A assertion

Application security assertions are **scoped to `app` and `app_private` only**. Other schemas are observed for context, but they cannot cause an application assertion to fail.

| Class                            | Schemas (non-exhaustive)                                                                                                                                                                  | Treatment                                                                                                                           |
| -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
| **Application (POC-owned)**      | `app`, `app_private`                                                                                                                                                                      | In scope. Every RLS, grant, function, sequence, and ownership assertion applies here.                                               |
| **Supabase-managed / platform**  | `public`, `graphql_public`, `graphql`, `auth`, `storage`, `realtime`, `extensions`, `vault`, `pgbouncer`, `supabase_functions`, `supabase_migrations`, `net`, `cron`, `pgsodium`, `pgtle` | Recorded as observed context only. Platform-owned functions and objects are **never** pass/fail evidence for the application model. |
| **PostgreSQL system / internal** | `pg_catalog`, `information_schema`, `pg_toast`, `pg_temp_*`, `pg_toast_temp_*`                                                                                                            | Excluded from all application queries.                                                                                              |

The `public` schema needs special handling: on the inspected project it is an **exposed platform schema with zero tables**, not an application schema. A0-10 checks it for **unexpected exposed tables**, but the application RLS model is still asserted against `app`/`app_private`. If the project later chooses `public` as the application schema, that is an explicit architecture decision and the assertion scope must be changed in the same review.

#### Assertion-scope guard (applies to every query in §7.4 and §7.7)

1. Every pass/fail query carries `n.nspname IN ('app', 'app_private')` (or the equivalent `pg_policies.schemaname` filter). A query without that filter is **not** an application assertion and may not produce PASS/FAIL.
2. Every row returned by a query whose scope is a platform schema is labelled `PLATFORM` in the evidence and excluded from PASS/FAIL counts.
3. Rows in `pg_catalog`, `information_schema`, `pg_toast`, `pg_temp_*` and `pg_toast_temp_*` are never counted, even when they match an otherwise-correct pattern.
4. If a query's scope is later widened "to see everything", the additional rows are context and must not be able to fail an application assertion. Widening the filter to make a check "more thorough" is how platform objects generate false failures.
5. Verify the scope itself once per run:

```sql
SELECT n.nspname AS schema_name, n.nspowner::regrole AS owner
FROM pg_namespace n
WHERE n.nspname IN ('app', 'app_private')
   OR n.nspname LIKE 'pg\_temp%'
   OR n.nspname IN ('pg_catalog', 'information_schema', 'pg_toast')
ORDER BY 1;
```

The first two rows (`app`, `app_private`) are the assertion scope; every other row is system context. If `app` or `app_private` is absent, the fixture is not provisioned and no behavioural test may run.

#### A0-1 Role attributes

```sql
SELECT rolname, rolsuper, rolcanlogin, rolbypassrls,
       rolcreatedb, rolcreaterole, rolreplication, rolconnlimit
FROM pg_roles
WHERE rolname NOT LIKE 'pg\_%'
ORDER BY rolname;
```

Explicit attribute gate (this is the machine-checkable form of A-01 and the A-20 precondition):

```sql
SELECT r.rolname,
       r.rolsuper      AS is_superuser,
       r.rolbypassrls  AS bypasses_rls,
       r.rolinherit    AS inherits,
       r.rolcanlogin   AS can_login,
       (r.rolsuper OR r.rolbypassrls) AS privileged
FROM pg_roles r
WHERE r.rolname IN ('anon', 'authenticated', 'app_owner', 'poc_runner')
ORDER BY 1;
```

Assertions:

- `anon` and `authenticated`: `is_superuser = false`, `bypasses_rls = false`, `can_login = false`.
- `app_owner`: `is_superuser = false` **and** `bypasses_rls = false` (plus `can_login = false`). This is a hard **gate**: if either privileged flag is true, A-20 is aborted and the run invalidated — it is not a finding to be explained away, and no `FORCE RLS` result from that session is evidence.
- `poc_runner`: `is_superuser = false`, `bypasses_rls = false`, `inherits = false`, `can_login = true`, and `rolcreaterole = false`, `rolcreatedb = false`, `rolreplication = false`. The last three are asserted, not merely observed: a `CREATEROLE` runner could re-grant itself `app_owner` after §7.10 step 6 revokes it **from within its own session**, making the teardown verification (failure criterion 22) satisfiable once and then voidable at will. This is a statement about `poc_runner`'s authority only — a bootstrap/HOST actor can of course grant anything on a disposable stack (§7.6 rule 1).
- The query must return exactly four rows. A missing row means the role was never provisioned.

`app_owner` is the only expected owner of fixture objects; this is asserted from ownership queries, not assumed from `NOLOGIN`.

Class and membership evidence:

```sql
-- Memberships into and out of the roles under test
SELECT m.member::regrole  AS member_role,
       m.roleid::regrole  AS granted_role,
       m.admin_option,
       m.inherit_option,
       m.set_option
FROM pg_auth_members m
WHERE m.member::regrole::text IN ('anon', 'authenticated', 'app_owner', 'poc_runner')
   OR m.roleid::regrole::text IN ('anon', 'authenticated', 'app_owner', 'poc_runner')
ORDER BY 1, 2;
```

`inherit_option` / `set_option` exist on PostgreSQL 16+; on 15 and earlier substitute `admin_option` only and rely on `rolinherit` from the gate above. The expected rows are exactly three: `poc_runner` → `app_owner`, `poc_runner` → `authenticated`, `poc_runner` → `anon`, each with `inherit` false (or `poc_runner.rolinherit = false` on PG15). A client role granted to another client role, or a client role granted to `app_owner`, is a finding.

Platform privilege inventory (context only, never an application failure):

```sql
SELECT rolname, rolsuper, rolbypassrls, rolcanlogin
FROM pg_roles
WHERE rolsuper OR rolbypassrls
ORDER BY 1;
```

Platform roles such as `postgres`, `supabase_admin`, `service_role` and monitoring roles legitimately appear here. Record them as `PLATFORM`, confirm none of them is used for A-20 or a client-role test, and do not fail the application model because they exist.

#### A0-2 Schema privileges (primary method — Correction A)

Do **not** rely on `information_schema.role_usage_grants`. Application-scoped query:

```sql
SELECT
    r.rolname AS role_name,
    n.nspname AS schema_name,
    has_schema_privilege(r.rolname, n.oid, 'USAGE') AS has_usage,
    has_schema_privilege(r.rolname, n.oid, 'CREATE') AS has_create
FROM pg_roles r
CROSS JOIN pg_namespace n
WHERE r.rolname IN ('anon', 'authenticated')
  AND n.nspname IN ('app', 'app_private')
ORDER BY 1, 2;
```

Then inspect the **raw** ACL, because `has_schema_privilege` includes `PUBLIC` grants and role inheritance:

```sql
SELECT n.nspname AS schema_name,
       pg_get_userbyid(n.nspowner) AS owner,
       CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END AS grantee,
       a.privilege_type,
       a.is_grantable
FROM pg_namespace n
CROSS JOIN LATERAL aclexplode(coalesce(n.nspacl, acldefault('n', n.nspowner))) a
WHERE n.nspname IN ('app', 'app_private')
ORDER BY 1, 3, 4;
```

Platform-schema observation (informational only; run separately and label it `PLATFORM`, never `PASS`/`FAIL`):

```sql
SELECT r.rolname AS role_name,
       n.nspname AS schema_name,
       has_schema_privilege(r.rolname, n.oid, 'USAGE') AS has_usage,
       has_schema_privilege(r.rolname, n.oid, 'CREATE') AS has_create
FROM pg_roles r
CROSS JOIN pg_namespace n
WHERE r.rolname IN ('anon', 'authenticated')
  AND n.nspname IN ('public', 'graphql_public', 'auth', 'storage', 'realtime')
ORDER BY 1, 2;
```

Interpretation notes:

- `has_schema_privilege(..., 'USAGE')` can be true because `PUBLIC` holds `USAGE` on `public`. That is expected on Supabase; record it explicitly rather than treating it as a client grant.
- `CREATE` on `public` should be false for client roles on PostgreSQL 15+.
- `graphql_public` may grant `USAGE` to client roles for `pg_graphql`; record the actual grant as platform context.
- `authenticated` **must** have `USAGE` on `app`; the fixture grants it explicitly (§7.5). Without that grant A-16…A-19, A-22, A-26 and A-27 fail with `permission denied for schema app` (`42501`), which is a provisioning defect and must be recorded as such rather than as an RLS finding.
- `anon` must have **no** `USAGE` on `app` or `app_private`. `authenticated` must have **no** `USAGE` on `app_private`. Both are asserted, and the fixture grants nothing to `app_private`.
- `USAGE` inherited through a role membership is a failure even when no direct grant exists; that is why the raw `nspacl` query above is mandatory alongside `has_schema_privilege()`.

Role membership is recorded in A0-1 (all four POC roles, including per-membership `inherit`/`set` options). It is not repeated here so that the membership assertions have one home.

#### A0-3 Current table privileges (effective and explicit)

Effective privileges:

```sql
SELECT r.rolname AS role_name,
       n.nspname AS schema_name,
       c.relname AS relation_name,
       c.relkind,
       has_table_privilege(r.rolname, c.oid, 'SELECT')     AS can_select,
       has_table_privilege(r.rolname, c.oid, 'INSERT')     AS can_insert,
       has_table_privilege(r.rolname, c.oid, 'UPDATE')     AS can_update,
       has_table_privilege(r.rolname, c.oid, 'DELETE')     AS can_delete,
       has_table_privilege(r.rolname, c.oid, 'TRUNCATE')   AS can_truncate,
       has_table_privilege(r.rolname, c.oid, 'REFERENCES') AS can_reference,
       has_table_privilege(r.rolname, c.oid, 'TRIGGER')    AS can_trigger
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN pg_roles r
WHERE r.rolname IN ('anon', 'authenticated')
  AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
  AND n.nspname IN ('app', 'app_private')
ORDER BY 1, 2, 3;
```

Explicit ACL entries (including `PUBLIC`):

```sql
SELECT n.nspname AS schema_name,
       c.relname AS relation_name,
       CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END AS grantee,
       a.privilege_type,
       a.is_grantable
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL aclexplode(coalesce(c.relacl, acldefault('r', c.relowner))) a
WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f')
  AND n.nspname IN ('app', 'app_private')
ORDER BY 1, 2, 3, 4;
```

Column-level grants (rare but possible):

```sql
SELECT n.nspname AS schema_name,
       c.relname AS relation_name,
       a.attname AS column_name,
       CASE WHEN x.grantee = 0 THEN 'PUBLIC' ELSE x.grantee::regrole::text END AS grantee,
       x.privilege_type
FROM pg_attribute a
JOIN pg_class c ON c.oid = a.attrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN LATERAL aclexplode(a.attacl) x
WHERE a.attacl IS NOT NULL
  AND n.nspname IN ('app', 'app_private')
ORDER BY 1, 2, 3, 4;
```

#### A0-4 Sequence privileges

```sql
SELECT r.rolname AS role_name,
       n.nspname AS schema_name,
       c.relname AS sequence_name,
       has_sequence_privilege(r.rolname, c.oid, 'USAGE')  AS has_usage,
       has_sequence_privilege(r.rolname, c.oid, 'SELECT') AS can_select,
       has_sequence_privilege(r.rolname, c.oid, 'UPDATE') AS can_update
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
CROSS JOIN pg_roles r
WHERE r.rolname IN ('anon', 'authenticated')
  AND c.relkind = 'S'
  AND n.nspname IN ('app', 'app_private')
ORDER BY 1, 2, 3;
```

#### A0-5 Function execution privileges

```sql
SELECT r.rolname AS role_name,
       n.nspname AS schema_name,
       p.proname,
       pg_get_function_identity_arguments(p.oid) AS arguments,
       p.prosecdef AS security_definer,
       has_function_privilege(r.rolname, p.oid, 'EXECUTE') AS can_execute,
       p.proacl::text AS acl,
       p.proconfig AS settings
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
CROSS JOIN pg_roles r
WHERE r.rolname IN ('anon', 'authenticated')
  AND n.nspname IN ('app', 'app_private')
ORDER BY 1, 2, 3, 4;
```

Functions still executable by `PUBLIC` (including implicit defaults):

```sql
SELECT n.nspname AS schema_name,
       p.proname,
       pg_get_function_identity_arguments(p.oid) AS arguments,
       p.prosecdef AS security_definer
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN ('app', 'app_private')
  AND (
    p.proacl IS NULL
    OR EXISTS (
      SELECT 1 FROM aclexplode(p.proacl) a
      WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'
    )
  )
ORDER BY 1, 2, 3;
```

> **Critical interpretation:** `proacl IS NULL` means the function still carries PostgreSQL's built-in default, which grants `EXECUTE` to `PUBLIC`. A function with a `NULL` ACL therefore **fails** the ADR-0001 requirement, even though no explicit grant is visible.

Scope guard for the `PUBLIC`-execute check: the two queries above are restricted to `n.nspname IN ('app', 'app_private')` **on purpose**. Platform functions — `auth.uid()`, `auth.role()`, `auth.jwt()`, `storage.*`, `graphql.*`, `pg_graphql` resolvers, `extensions.*`, `pgsodium.*`, `supabase_functions.*`, `pgcrypto` helpers, and everything in `pg_catalog` — routinely carry `PUBLIC` `EXECUTE` and `NULL` ACLs. Listing them as "application function executable by PUBLIC" would fail the POC for correct platform behaviour and is exactly the false failure requirement 8 prohibits.

Two practical consequences:

1. If a `SECURITY DEFINER` wrapper in `app` calls a platform function, only the wrapper is asserted; the platform callee is recorded as `PLATFORM` context.
2. `auth.uid()` must remain executable in `app` policies. A run that "revokes PUBLIC execute on everything" and breaks `auth.uid()` has broken the fixture, not hardened it.

#### A0-6 Default privileges (distinct from current privileges)

```sql
SELECT pg_get_userbyid(d.defaclrole) AS grantor_role,
       CASE WHEN d.defaclnamespace = 0
            THEN '(all schemas)'
            ELSE d.defaclnamespace::regnamespace::text
       END AS schema_name,
       CASE d.defaclobjtype
            WHEN 'r' THEN 'table'
            WHEN 'S' THEN 'sequence'
            WHEN 'f' THEN 'function'
            WHEN 'T' THEN 'type'
            WHEN 'n' THEN 'schema'
            ELSE d.defaclobjtype::text
       END AS object_type,
       CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE a.grantee::regrole::text END AS grantee,
       a.privilege_type,
       a.is_grantable
FROM pg_default_acl d
CROSS JOIN LATERAL aclexplode(d.defaclacl) a
WHERE d.defaclnamespace <> 0
  AND d.defaclnamespace::regnamespace::text IN ('app', 'app_private')
ORDER BY 1, 2, 3, 4, 5;
```

Global default privileges (`defaclnamespace = 0`) and platform-schema defaults are recorded separately as `PLATFORM` context. They are not application failures, but a global default that grants `EXECUTE` on functions to `PUBLIC` is a finding to review.

How to read this:

- **Current privileges** are ACLs on objects that already exist (`nspacl`, `relacl`, `attacl`, `proacl`).
- **Default privileges** (`pg_default_acl`) apply at `CREATE` time, keyed by the **grantor role** and **schema**, not by the session user.
- If no row exists for a `(grantor, schema, function)` combination, PostgreSQL's built-in default still grants `EXECUTE` to `PUBLIC` on new functions. Absence of an entry is **not** proof of least privilege.
- The grantor that matters is the role that runs migrations (per ADR-0001, a dedicated owning role). If migrations run as `postgres` while the defaults were configured for `app_owner`, the defaults do not apply.

#### A0-7 RLS status, ownership, and `FORCE`

```sql
SELECT n.nspname AS schema_name,
       c.relname AS table_name,
       pg_get_userbyid(c.relowner) AS owner,
       c.relrowsecurity AS rls_enabled,
       c.relforcerowsecurity AS rls_forced,
       c.relkind,
       c.relacl::text AS acl
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'p')
  AND n.nspname IN ('app', 'app_private')
ORDER BY 1, 2;
```

#### A0-8 RLS policies

```sql
SELECT schemaname, tablename, policyname, permissive, roles, cmd, qual, with_check
FROM pg_policies
WHERE schemaname IN ('app', 'app_private')
ORDER BY 1, 2, 3;
```

Raw policy roles (resolves `PUBLIC` and role OIDs):

```sql
SELECT n.nspname AS schema_name,
       c.relname AS table_name,
       p.polname,
       p.polcmd,
       p.polpermissive,
       ARRAY(
         SELECT CASE WHEN r = 0 THEN 'PUBLIC' ELSE r::regrole::text END
         FROM unnest(p.polroles) AS r
       ) AS roles,
       pg_get_expr(p.polqual, p.polrelid) AS using_expression,
       pg_get_expr(p.polwithcheck, p.polrelid) AS check_expression
FROM pg_policy p
JOIN pg_class c ON c.oid = p.polrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN ('app', 'app_private')
ORDER BY 1, 2, 3;
```

#### A0-9 Ownership and trigger inventory

```sql
-- Application object ownership by role (scoped to app/app_private).
-- NOTE: pg_class cannot see functions or schemas, so this query alone cannot
-- support A-02; the second query below covers all three ownership columns.
SELECT r.rolname AS role_name,
       count(c.oid) FILTER (WHERE c.relkind IN ('r','p','v','m','S','f')) AS owned_app_relations
FROM pg_roles r
LEFT JOIN pg_class c
       ON c.relowner = r.oid
      AND c.relnamespace IN (
        SELECT oid FROM pg_namespace WHERE nspname IN ('app', 'app_private')
      )
WHERE r.rolname NOT LIKE 'pg\_%'
GROUP BY r.rolname
ORDER BY 1;

-- Client-role ownership across all three catalog homes (this is the A-02
-- assertion). Expected: ZERO rows. pg_class owns relations/sequences/views,
-- pg_proc owns functions, pg_namespace owns schemas, so a check on pg_class
-- alone cannot see a client-owned function or a client-owned schema.
WITH client_roles AS (
  SELECT oid, rolname FROM pg_roles
  WHERE rolname IN ('anon', 'authenticated', 'poc_runner')
)
SELECT 'schema'   AS object_class, n.nspname AS object_name, r.rolname AS owner
FROM pg_namespace n JOIN client_roles r ON r.oid = n.nspowner
WHERE n.nspname IN ('app', 'app_private')
UNION ALL
SELECT 'relation', c.relname, r.rolname
FROM pg_class c JOIN client_roles r ON r.oid = c.relowner
WHERE c.relnamespace IN (SELECT oid FROM pg_namespace WHERE nspname IN ('app', 'app_private'))
UNION ALL
SELECT 'function', p.proname, r.rolname
FROM pg_proc p JOIN client_roles r ON r.oid = p.proowner
WHERE p.pronamespace IN (SELECT oid FROM pg_namespace WHERE nspname IN ('app', 'app_private'))
ORDER BY 1, 2;

-- Triggers on application tables
SELECT trigger_schema, event_object_table, trigger_name, event_manipulation
FROM information_schema.triggers
WHERE trigger_schema IN ('app', 'app_private')
ORDER BY 1, 2, 3;

-- Event triggers (cluster-wide; platform observation only)
SELECT evtname, evtevent, evtenabled, evtfoid::regprocedure AS handler
FROM pg_event_trigger
ORDER BY 1;
```

> The presence of a platform event trigger (commonly named `ensure_rls`) is **supporting evidence**, not proof of the Dashboard's "Automatic RLS" setting. Platform implementation may change. See §9. Event triggers are cluster-wide and are recorded as `PLATFORM`; they are never a pass/fail assertion for `app`/`app_private`.

#### A0-10 Intended-table inventory cross-check (hardens A-12)

A-12 must not pass merely because "the tables that exist are protected." It must prove that **every intended table exists and is protected**, and that **no undeclared table is exposed**. Drive the check from an explicit declaration that mirrors the approved migration manifest.

Missing-or-unprotected check:

```sql
WITH intended(schema_name, table_name) AS (
  VALUES ('app', 'profiles'), ('app', 'posts')  -- keep in sync with the migration manifest
)
SELECT i.schema_name,
       i.table_name,
       (c.oid IS NOT NULL)                        AS table_exists,
       coalesce(c.relrowsecurity, false)          AS rls_enabled,
       coalesce(c.relforcerowsecurity, false)     AS rls_forced
FROM intended i
LEFT JOIN pg_namespace n ON n.nspname = i.schema_name
LEFT JOIN pg_class c
       ON c.relnamespace = n.oid
      AND c.relname = i.table_name
      AND c.relkind IN ('r', 'p')
ORDER BY 1, 2;
```

Unexpected-exposure check:

```sql
WITH intended(schema_name, table_name) AS (
  VALUES ('app', 'profiles'), ('app', 'posts')
)
SELECT n.nspname AS schema_name, c.relname AS table_name
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'p')
  AND n.nspname IN ('public', 'graphql_public')
  AND (n.nspname, c.relname) NOT IN (SELECT * FROM intended)
ORDER BY 1, 2;
```

Undeclared-table check (inside the application schemas):

```sql
WITH intended(schema_name, table_name) AS (
  VALUES ('app', 'profiles'), ('app', 'posts')
)
SELECT n.nspname AS schema_name, c.relname AS table_name
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'p')
  AND n.nspname IN ('app', 'app_private')
  AND (n.nspname, c.relname) NOT IN (SELECT * FROM intended)
ORDER BY 1, 2;
```

A-12 passes only when all three queries agree: the first returns `table_exists = true`, `rls_enabled = true` and `rls_forced = true` for **every** declared row; the second (`public`/`graphql_public`) returns **zero** rows; and the third (`app`/`app_private`) returns **zero** rows.

Why the third query exists: the first is driven by the declaration and therefore cannot see a table that exists but was never declared. A table added to `app` by a migration without updating the manifest is precisely the "first exposed table" risk of §1.4. Without the third query, A-12's claim to detect "no undeclared table" is stronger than the SQL supporting it.

The reverse checks are **exposure** checks, not RLS assertions. `public` and `graphql_public` are platform-managed and may legitimately contain no application tables; during POC-A, `app`/`app_private` legitimately contain only the declared fixtures. Any table found outside the declaration must be reviewed and either declared or removed. Platform schemas (`auth`, `storage`, etc.) are not part of these checks.

These queries enumerate **tables only** (`relkind IN ('r','p')`). They do not cover functions, views, sequences or types in `app`/`app_private`; those are covered by A0-4, A0-5, A0-9 and A-30, and A-12 must not be described as an exhaustive inventory of every object class.

#### A0-11 `SECURITY DEFINER` hardening inventory (feeds A-32)

A0-5 asserts _who may execute_ a function. It does not assert that a definer function is _safe to execute_. The two properties are independent: a function whose ACL is clean can still run with an unpinned `search_path` and an owner that is superuser or `BYPASSRLS`. Each hardening property below is its own column so that a missing or unsafe setting fails an assertion instead of appearing as a diagnostic line.

```sql
SELECT n.nspname                                AS schema_name,
       p.proname,
       pg_get_function_identity_arguments(p.oid) AS arguments,
       ro.rolname                               AS owner_role,
       p.prosecdef                              AS security_definer,
       p.proconfig                              AS settings,
       coalesce(exists (
         SELECT 1 FROM unnest(p.proconfig) AS c WHERE c LIKE 'search_path=%'
       ), false)                                AS search_path_set,
       coalesce((
         SELECT bool_or(btrim(substr(c, position('=' in c) + 1), '"') = '')
         FROM unnest(coalesce(p.proconfig, '{}'::text[])) AS c
         WHERE split_part(c, '=', 1) = 'search_path'
       ), false)                        AS search_path_empty,
       coalesce(has_function_privilege('anon', p.oid, 'EXECUTE'), false)
                                                AS anon_can_execute,
       coalesce(has_function_privilege('authenticated', p.oid, 'EXECUTE'), false)
                                                AS authenticated_can_execute,
       coalesce(ro.rolsuper, true)              AS owner_superuser,
       coalesce(ro.rolbypassrls, true)          AS owner_bypassrls,
       coalesce(ro.rolcanlogin, true)            AS owner_can_login
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
LEFT JOIN pg_roles ro ON ro.oid = p.proowner
WHERE n.nspname IN ('app', 'app_private')
  AND p.prosecdef
ORDER BY 1, 2, 3;
```

How each column is asserted (A-32):

- `search_path_empty` must be `true` for every row. PostgreSQL stores `SET search_path = ''` as the single `proconfig` entry `search_path=""`: the value is a one-element list containing the empty string, and `flatten_set_variable_args` quotes list elements on the way into `proconfig`. The literal text `search_path=` — nothing after the `=` — is therefore **not** what a correctly pinned function carries, and a predicate that tests for it reports `false` for a hardened fixture. The column above isolates the `search_path` entry, strips the surrounding double quotes and compares the remainder to the empty string, so it recognises the actual representation and stays correct if a future release stores the empty list differently. `search_path_set = true` with `search_path_empty = false` is a **failure**: a non-empty path that happens to omit `public` today is still a path a later schema change can hijack.
- Do not "simplify" this column back to a string equality on `search_path=`. A-32 depends on it, and a false `false` here fails a compliant fixture — the one failure mode that pressures an operator to weaken the assertion instead of fixing the code. For reference, `pg_dump` prints this same entry as `SET "search_path" TO ""`, which is the same quoting visible in `proconfig`.
- **The raw `proconfig` value is evidence, and it is copied verbatim into the evidence file** for every row (the `settings` column above already selects it), alongside the computed `search_path_empty` flag. The flag is the assertion; the raw array is what lets a reviewer confirm the flag without re-running the query, and it is the only way to see a representation the predicate was not written for.
- **The predicate is a heuristic in exactly one respect, and that is stated rather than hidden.** `btrim(…, '"')` strips only double-quote characters from both ends of the value, and `split_part(c, '=', 1)` assumes the entry's first `=` separates name from value. Both hold for everything PostgreSQL is documented to store here — GUC names cannot contain `=`, and `flatten_set_variable_args` quotes list elements with double quotes — but a future release that stored the empty list in a different representation, or a hypothetical value shaped like a quoted string containing `=`, could be read incorrectly. The failure direction is deliberate: an unrecognised representation yields `search_path_empty = false`, which is a **FAIL**, never a pass. Unknown is never treated as safe, so the heuristic cannot turn an unsafe function into a passing one. Do not replace the predicate with a looser one to make a failing row pass; investigate the raw `proconfig` array instead.
- `proconfig` must not be `NULL`. A `NULL` `proconfig` is an unpinned definer function, whatever its ACL says.
- `owner_role` must be `app_owner`, with `owner_superuser = false`, `owner_bypassrls = false` and `owner_can_login = false`. `coalesce(…, true)` on the attribute columns means a missing `pg_roles` row (a dropped or unresolvable owner) fails closed rather than reading as safe.
- `anon_can_execute` must be `false` on every row, including through `PUBLIC`. `authenticated_can_execute` must be `true` for `app.current_actor_id()` and `false` for every function in `app_private`.
- The row set must equal the declared definer list — after this correction, exactly one row, `app.current_actor_id()`. A definer function that exists but is not declared is itself a failure: new privileged code requires its own review, not silent inclusion.

Scope guard: the `WHERE n.nspname IN ('app', 'app_private')` restriction is deliberate and matches A0-5 (§7.4 assertion-scope guard). Platform definer functions in `auth`, `storage`, `graphql`, `extensions`, `supabase_functions` and `pg_catalog` are recorded as `PLATFORM` context and never counted as application failures.

### 7.5 Phase A1 — Fixture blueprint (planned; do not execute now)

The fixtures exist only to test the model. They are intentionally small and synthetic.

```sql
-- PLANNED BLUEPRINT — execute only in the approved local Supabase stack,
-- through the §7.2.1 gate, and never against eipzeawewoyxtkrxexps.
--
-- Phase A1-0 is run by the BOOTSTRAP administrator session (the local stack's
-- superuser). It creates roles, memberships and schemas only.
-- Phase A1-1 is run AS app_owner and creates every fixture object.

-- ===== Phase A1-0 — bootstrap session =====

-- 1. Roles. Attributes are stated explicitly, never left to server defaults.
create role app_owner
  nologin nosuperuser nobypassrls nocreatedb nocreaterole noreplication noinherit;

-- 2. Non-superuser, non-BYPASSRLS, NOCREATEROLE, NOCREATEDB session role used
--    for behavioural tests (A-14…A-31). Its password is generated once at
--    provisioning and written only to a temporary PGPASSFILE in the named
--    volume chatty-poc-a-pgpass (§7.2.2 E). The role is created WITHOUT a
--    PASSWORD clause, so no literal appears in this blueprint, the evidence,
--    a command line or a commit. Immediately after this statement the value
--    already stored in that volume is bound to the role by the documented
--    stdin-only assignment (§7.2.2 E step 2), which runs from the database
--    container and never prompts. No \password prompt is used: it is
--    interactive and would place the value in a recorded terminal sequence,
--    which §7.2.2 E prohibits.
create role poc_runner
  login nosuperuser nobypassrls nocreatedb nocreaterole noreplication noinherit;

-- 2b. Password assignment — §7.2.2 E step 2, executed from the database
--     container as the bootstrap administrator, NOT from this session. The
--     statement is issued from the mounted volume over stdin; the literal
--     never appears here. Verify the verifier with §7.2.2 E and prove login
--     with the -w PGPASSFILE invocation of §7.2.2 D before A1-1 runs, because
--     A1-1 is executed by poc_runner after SET LOCAL ROLE app_owner.

-- 3. Membership grants the ability to SET LOCAL ROLE, not the privileges of the
--    role. The local stack is pinned to PostgreSQL 17 (§7.2.2 C), so the graded
--    form is WITH INHERIT FALSE, SET TRUE. The PG15 branch — omit the WITH
--    clause, NOINHERIT is then the only control, and A0-1 must confirm
--    rolinherit = false — exists only for a documented re-pin, which would also
--    require editing A0-1 and A-32 in the same review.
grant app_owner     to poc_runner with inherit false, set true;   -- PG17 pinned
grant authenticated to poc_runner with inherit false, set true;   -- PG17 pinned
grant anon          to poc_runner with inherit false, set true;   -- PG17 pinned

-- 4. Schemas are owned by app_owner. The bootstrap session creates them so
--    app_owner does not need CREATE on the database.
create schema app         authorization app_owner;
create schema app_private authorization app_owner;

-- 5. Schema grants. Only 'app' is reachable by a client role.
revoke all on schema app         from public;   -- explicit; do not rely on defaults
revoke all on schema app_private from public;
grant usage on schema app to authenticated;     -- REQUIRED by A-16…A-19/A-22/A-26/A-27
-- deliberately no USAGE on app for anon
-- deliberately no USAGE on app_private for anon or authenticated

-- 6. app_owner must be able to evaluate the same predicate the policies use
--    (auth.uid()) for A-20. Recorded as PLATFORM context and revoked at teardown.
grant usage on schema auth to app_owner;

-- ===== Phase A1-1 — fixture session running AS app_owner =====

-- 7. Every object below is created by app_owner, in one explicit transaction,
--    so pg_class.relowner = app_owner and ALTER DEFAULT PRIVILEGES applies at
--    CREATE time. Do NOT create objects as poc_runner/postgres and then
--    ALTER ... OWNER TO: defaults are applied by the creating role at creation
--    and are NOT retroactive, which silently loses the authenticated grants.
begin;                             -- H-1: A1-1 and A1-1b are ONE transaction
set local role app_owner;          -- must be the first statement after BEGIN

-- 8. Defaults FIRST — they affect only objects created afterwards by this role
--    in this schema (ADR-0001).
alter default privileges for role app_owner in schema app
  revoke execute on functions from public;
alter default privileges for role app_owner in schema app
  grant select, insert, update, delete on tables to authenticated;
alter default privileges for role app_owner in schema app
  grant usage, select on sequences to authenticated;
alter default privileges for role app_owner in schema app_private
  revoke execute on functions from public;

-- anon intentionally receives no table, sequence or function privileges.

create table app.profiles (
  id uuid primary key default gen_random_uuid(),
  handle text not null unique,
  bio text
);
-- Owned by app_owner because this session is app_owner. No ALTER ... OWNER TO.
alter table app.profiles enable row level security;

create policy profiles_select_own on app.profiles
  for select to authenticated
  using (id = auth.uid());

create policy profiles_update_own on app.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid());

create policy profiles_insert_self on app.profiles
  for insert to authenticated
  with check (id = auth.uid());

-- A-20 needs a policy that applies to app_owner itself. Without it, FORCE RLS
-- would make the owner see ZERO rows (no policy names app_owner), which is not
-- the behaviour A-20 asserts and would make the FORCE-off control look the same.
create policy profiles_owner_select on app.profiles
  for select to app_owner
  using (id = auth.uid());

create table app.posts (
  id bigint generated always as identity primary key,
  author_id uuid not null,
  body text not null
);
alter table app.posts enable row level security;

create policy posts_select_own on app.posts
  for select to authenticated
  using (author_id = auth.uid());

create policy posts_modify_own on app.posts
  for all to authenticated
  using (author_id = auth.uid())
  with check (author_id = auth.uid());

-- Identity helpers. Claim resolution mirrors Supabase's auth.uid(): the
-- individual `request.jwt.claim.sub` setting wins, and `request.jwt.claims`
-- -> 'sub' is the fallback. Reading only the JSON form (the earlier draft) let
-- the helper disagree with auth.uid() whenever the two sources differed.
--
-- The inner helper is deliberately NOT security definer. It reads GUCs only,
-- so owner privileges buy it nothing; making it definer added privileged
-- surface nested inside an already-privileged call. `search_path = ''` is
-- pinned anyway, so any future invocation path stays hardened.
create function app_private.current_actor()
returns uuid
language sql
set search_path = ''
stable
as $$
  select coalesce(
           nullif(current_setting('request.jwt.claim.sub', true), ''),
           nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'
         )::uuid
$$;

revoke all on function app_private.current_actor() from public;
-- No client EXECUTE grant, and app_private has no USAGE for anon/authenticated,
-- so such a grant would be dead and misleading. Reached only via the wrapper.

-- View that must not bypass RLS.
create view app.visible_posts
with (security_invoker = true) as
select id, author_id, body from app.posts;

grant select on app.visible_posts to authenticated;  -- issued by the owner

-- Client-reachable wrapper in `app`, owned by app_owner. SECURITY DEFINER is
-- used for exactly one reason: `authenticated` has no USAGE on app_private, so
-- the call to app_private.current_actor() must execute as the owner. The body
-- performs no table access, no DML and no dynamic SQL; that scope is a
-- requirement, not an accident (see §7.5.1). Also required so A-10 is not
-- vacuous: with no function in `app`, "no application function is executable
-- by PUBLIC" would be asserted over an empty set.
create function app.current_actor_id()
returns uuid
language sql
security definer
set search_path = ''
stable
as $$ select app_private.current_actor() $$;

-- Defence in depth only. The step-8 schema default privileges already revoke
-- PUBLIC EXECUTE at CREATE time; this statement states the intent on the object
-- itself and survives a later change to those defaults. A-10 rests on the ACL
-- and the defaults together, never on this line alone.
revoke all on function app.current_actor_id() from public;
grant execute on function app.current_actor_id() to authenticated;
-- Deliberately no grant to anon.

-- ===== Phase A1-1b — seeding, still AS app_owner, FORCE still OFF =====
-- Deterministic synthetic rows so A-16…A-19, A-20 and A-26 can compare results.
insert into app.profiles (id, handle, bio) values
  ('00000000-0000-0000-0000-00000000000a', 'alice', 'alice bio'),
  ('00000000-0000-0000-0000-00000000000b', 'bob',   'bob bio');
insert into app.posts (author_id, body) values
  ('00000000-0000-0000-0000-00000000000a', 'alice post'),
  ('00000000-0000-0000-0000-00000000000b', 'bob post');

-- Seed before FORCE is enabled, because the owner legitimately bypasses RLS
-- while FORCE is off. Enabling FORCE first would make the seed itself a policy
-- test and couple fixture setup to the assertion under test.
alter table app.profiles force row level security;
alter table app.posts    force row level security;

-- 9. Verify what the defaults actually produced, as app_owner, before the
--    behavioural phase. Expected: authenticated has SELECT/INSERT/UPDATE/DELETE
--    on both tables, USAGE/SELECT on both identity sequences, and EXECUTE on
--    app.current_actor_id() only; anon has none.
select has_table_privilege('authenticated', 'app.profiles', 'SELECT') as auth_can_select,
       has_table_privilege('anon',          'app.profiles', 'SELECT') as anon_can_select;

-- 10. One commit for the whole phase. Any failure above aborts the transaction,
--     so a partially created fixture never persists; re-run only after fixing
--     the cause and re-entering the gate. Never COMMIT a phase that reported an
--     error, and never split the role switch into an implicit transaction.
commit;
```

Notes:

- **Ordering is part of the model.** Roles and memberships → schemas → schema `USAGE` → `ALTER DEFAULT PRIVILEGES` → objects → policies → seed → `FORCE ROW LEVEL SECURITY` → assertions. Every step after the schema block runs as `app_owner`.
- **Ownership is established by creation, not by transfer.** `ALTER TABLE … OWNER TO app_owner` after the fact does not apply default privileges retroactively; that was the defect in the previous draft, and it would have made A-11 (catalog) pass while A-06 and A-26 failed for lack of grants.
- `app_private` is **not** exposed through the Data API and is granted to no client role.
- **Function defaults are configured in both application schemas; the per-function `REVOKE` is defence-in-depth.** `app` gets `ALTER DEFAULT PRIVILEGES … REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC`; `app_private` gets the same entry. Those schema-specific defaults are the control that stops a newly created function from inheriting PostgreSQL's built-in `PUBLIC` `EXECUTE` grant — without the `app_private` entry the next function created there would silently carry it, and A-11 would have nothing to assert in that schema. The explicit `revoke all on function … from public` on each fixture function is a second, local statement of intent and a guard against a later change to the defaults; it is not the only control, and A-10 must not be described as resting on it alone. A-10 is non-vacuous only because `app.current_actor_id()` exists in `app`; in the earlier draft no function lived in `app` at all, so that assertion could not fail.
- **Execution context for this blueprint.** Every statement above runs from the scratch project directory through the dedicated client container over TCP (§7.2.2 B, D). No host `psql` is installed or required, no host-published database port is used, and no `supabase` command runs in the repository.
- **`poc_runner`'s password is created once and never written here.** `create role … login` establishes the role with no password; immediately afterwards the exact value already held in the `chatty-poc-a-pgpass` volume is bound to it by the stdin-only assignment of §7.2.2 E step 2, run from the database container. That is the whole sequence — create, assign, verify the verifier, then prove login with the `-w` `PGPASSFILE` invocation of §7.2.2 D. There is no prompt, no `PGPASSFILE` write and no literal in this blueprint, the evidence, a command line or a commit.
- **`app` is not exposed to the Data API by this fixture.** Creating objects in `app` does not make them reachable through PostgREST; exposure is a separate project setting that this revision does **not** change (see §8.2 and AP-14), and the local stack's exposed-schema list is verified before any fixture exists (§7.2.2 G).
- `auth.uid()` is provided by Supabase. In a local stack it exists; do not recreate it, and do not revoke `PUBLIC` execute from it.
- `security_invoker = true` on the view requires PostgreSQL 15+.
- The fixture deliberately grants nothing to `anon`, and the only schema grant to a client role is `USAGE` on `app` for `authenticated`.
- If the local stack refuses `grant usage on schema auth to app_owner`, stop: A-20 cannot be expressed with `auth.uid()` and the run needs an owner-applicable predicate decision recorded before any owner test, not an ad-hoc workaround during execution.

#### 7.5.1 `current_actor()` — claim resolution, trust boundary, and scope

**Claim resolution is identical to `auth.uid()` by construction.** Supabase's `auth.uid()` resolves the subject in a fixed order: `request.jwt.claim.sub` first, then `request.jwt.claims ->> 'sub'`. The earlier draft of this blueprint read only the combined JSON, so a run in which the two sources disagreed would have produced an actor different from the one the policies use. The helper now mirrors the same `coalesce` order, so a divergence between the two functions is no longer possible without the fixture itself being wrong.

| Input state                                                            | `auth.uid()`  | `app.current_actor_id()` | Behaviour                                                                                                                                                           |
| ---------------------------------------------------------------------- | ------------- | ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Both sources present, same subject                                     | `S`           | `S`                      | Agree — the normal positive path                                                                                                                                    |
| Both present, different subjects (`claim.sub = S1`, `claims.sub = S2`) | `S1`          | `S1`                     | `claim.sub` wins in both. The JSON value is ignored, not validated. Must be asserted (A-31): a quiet disagreement here is exactly the failure the earlier draft had |
| `claim.sub` absent, `claims.sub = S2`                                  | `S2`          | `S2`                     | Fallback path; asserted (A-31)                                                                                                                                      |
| Both absent (`current_setting(…, true)` returns `NULL`)                | `NULL`        | `NULL`                   | Fail-closed: a policy predicate `id = NULL` matches no row. Denial by predicate, not an error                                                                       |
| Either source is the empty string                                      | ignores it    | ignores it               | `nullif(…, '')` is applied **before** the JSON cast, so `''` becomes `NULL` instead of a cast error                                                                 |
| Claims present but not valid JSON                                      | error `22P02` | error `22P02`            | **An error, not a denial.** The statement aborts, no row is returned, and the request fails. Record as a fixture failure, never as an authorization result          |
| Subject is not a UUID                                                  | error `22P02` | error `22P02`            | Same: the final `::uuid` cast raises. Positive fixtures must therefore use UUID-shaped subjects                                                                     |

Two consequences for the runbook: malformed input produces **errors**, and no `22P02` outcome may be reported as a successful denial; and every positive fixture uses a UUID-shaped subject (§7.6), because a non-UUID subject cannot produce a policy result to interpret.

**Trust boundary — when the returned value means anything.** The result is only as trustworthy as the path that wrote the claim:

1. `anon` and `authenticated` are `NOLOGIN` and have no connection path of their own; the fixture never creates a login role for either (§7.3 item 6, §7.5 step 1, A0-1).
2. Client requests reach PostgreSQL through the authenticated PostgREST request path, which performs `SET LOCAL role` and writes the request claims **after** JWT signature, expiry and issuer verification by GoTrue.
3. A request arriving through that path therefore carries claims the client could not author.
4. Outside the model: any session able to execute arbitrary SQL, or to `set_config` the claim GUCs itself, can assert any actor. `poc_runner` is exactly such a session — it forges claims deliberately in every behavioural test. Its evidence is about policies and grants, never about forgery resistance, and `app.current_actor()` must never be described as a forgery control.

**Reconciliation with §7.2.1.** §7.2.1 states that a custom GUC "is writable by any session that can execute `SET`/`set_config` … and is therefore a runbook correlation label, not a trust anchor or security control." That rule is not weakened here — it is why item 4 exists. The distinction is what the value is trusted _for_: `poc.target_id` is asserted as evidence **about the environment**, so an attacker-writable value cannot carry that claim; `request.jwt.claims` is a **claim carrier** whose trust comes entirely from the request path that wrote it, never from the value itself. Both readings agree that the GUC proves nothing on its own, which is why the property under test is "the policy honours the actor the gateway supplied", not "the actor is authentic". Token authenticity is exercised only in POC-B (§8), and even there the claim is about verification of a token, not about what a session with database access can assert.

**Why `SECURITY DEFINER`, and what it must not become.** `app.current_actor_id()` is definer for one reason: `authenticated` has no `USAGE` on `app_private`, so the call to `app_private.current_actor()` has to execute as the owner. That justification constrains the body:

- The wrapper must remain an identity lookup only: no table reads, no view reads, no DML, no dynamic SQL, no `EXECUTE` of caller-supplied text.
- It must not acquire table-reading or data-modifying behaviour without a separate security review. A definer function owned by `app_owner` runs as the **table owner**, so whether RLS still filters it depends on `FORCE ROW LEVEL SECURITY` being enabled on every table it touches — and A-12 asserts `FORCE` only for the declared inventory.
- The same rule applies to any future definer function in `app`/`app_private`: explicit RLS/`FORCE` analysis, a declared entry in A-32's list, and its own behavioural tests, before it may ship.
- The inner helper is **not** `SECURITY DEFINER` any more. It reads GUCs only, so owner privileges gave it nothing, and a definer call nested inside a definer call is redundant privileged surface. `search_path = ''` is still pinned on it, so any future invocation path stays hardened.

### 7.6 Phase A2 — Behavioural testing without owner/superuser masking (Correction C)

#### The masking problem

- A table owner bypasses RLS unless `FORCE ROW LEVEL SECURITY` is set.
- Superusers and roles with `BYPASSRLS` bypass RLS **even with** `FORCE`.
- Supabase's `postgres` role is a superuser, and the SQL editor typically connects as it.
- Therefore, running `SELECT` in the SQL editor proves **nothing** about `anon` or `authenticated` behaviour.

#### Role-switch mechanics (why membership is granted, and why `NOINHERIT` matters)

- `SET LOCAL ROLE authenticated` (or `anon`, or `app_owner`) requires the session role to be a **member** of the target role. Without the membership it fails with `permission denied to set role "authenticated"`, which is a harness defect and must not be recorded as a security result.
- Membership by itself does **not** supply privileges when the session role is `NOINHERIT`: the target role's privileges become active only after the switch. This is what makes `poc_runner` a valid neutral session for testing all three roles.
- With an `INHERIT` session role, or on PG16+ with `inherit_option = true` on the membership, the runner would hold `app_owner`/`authenticated` privileges **before** the switch, and any "denied" result would be unreliable. Hence the attribute gate in A0-1 and the `WITH INHERIT FALSE` memberships in §7.5.
- `SET LOCAL ROLE` and the `set_config(..., true)` claim writes are Class **R** operations (§7.2.1) **in isolation**. They are reversible role/session state, not destructive operations, and they must not be gated as if they were teardown. They do not confer read-only status on a transaction that also contains a write: A-20's control transaction, A-28 and A-29 each issue `ALTER TABLE` and are Class **W** transactions that require the full gate before `BEGIN`, rollback notwithstanding.

#### Runner ownership authority (explicit, temporary, revoked)

`poc_runner` is a member of `app_owner` with `SET TRUE` (§7.3 item 6, §7.5 step 3). The membership is required — A-20's owner test runs as `app_owner`, and every fixture step runs as `app_owner` — but its security consequence must be stated rather than implied:

- **`poc_runner` can `SET ROLE app_owner` at any point during the run.** After the switch `current_user = app_owner`, so the session holds ownership-level authority over every fixture object **and over the definer functions**: it can `CREATE OR REPLACE app.current_actor_id()` with any body, `ALTER` or `DROP` any fixture object, and rewrite policies. Any claim in this report that "no client role can alter the function" is about `anon` and `authenticated`, not about the runner.
- **The authority is a property of the run, not of the application.** It exists because the harness needs a non-superuser session that can enter the owner role without inheriting it. It is not evidence that a real client can reach owner authority: `anon` and `authenticated` are `NOLOGIN` and are not members of `app_owner`.
- **It is contained by custody and by teardown.** The runner's local password lives in the stack secret store or `PGPASSFILE` and is never committed or pasted into evidence (§7.3 item 6). Teardown step 6 revokes the membership, and the post-teardown check verifies the authority is gone; until that verification passes the fixture is tamper-capable and its evidence is provisional.
- **Do not weaken the role design to make it look safer.** Dropping the membership, or moving A-20 to a superuser session, would remove the only non-superuser, non-`BYPASSRLS` owner evidence this POC can produce. The correct treatment is this explicit statement, the custody rule, and the verified revocation — not a redesigned role model. Any change to the membership options is a reviewed change to this section, with A0-1's expected membership rows updated in the same edit.

#### Required harness rules

0. Confirm the client path before any behavioural test. Every session in this phase is opened through the dedicated client container over TCP (§7.2.2 D), on the `chatty-poc-a-net` network, with `PGPASSFILE` mounted read-only. Record the `docker run` argv, `pg_backend_pid()`, `inet_server_addr()`, `inet_server_port()` and `current_database()` once per session. A `NULL` `inet_server_addr()` contradicts the recorded TCP transport (§7.2.1 Check 1) and aborts. No host `psql` is installed or required, and no POC session uses the host-published `127.0.0.1:5432x` port.
1. Verify attributes before testing:
   ```sql
   select rolname, rolsuper, rolcanlogin, rolbypassrls, rolinherit,
          rolcreaterole, rolcreatedb, rolreplication
   from pg_roles
   where rolname in ('anon', 'authenticated', 'app_owner', 'poc_runner');
   ```
   `poc_runner` must be `rolsuper = false`, `rolbypassrls = false`, `rolinherit = false`, `rolcreaterole = false`, `rolcreatedb = false` and `rolreplication = false`; `app_owner` must be `rolsuper = false` and `rolbypassrls = false`. If any of these is wrong, stop: the run would produce invalid RLS evidence, and a `CREATEROLE` runner could re-grant itself `app_owner` after teardown step 6 — reopening, from its own session, the very authority that step exists to close. This is a gate, not a note.

**Scope of the containment claim (M-5).** What the attributes and step 6 establish is precise and limited: `poc_runner` cannot obtain `app_owner` privileges **through its own granted role membership** once that membership is revoked, because it is not a member, cannot `SET ROLE` into it, and cannot create roles to grant it to itself. They establish nothing about a **trusted BOOTSTRAP/HOST actor**, which holds the stack's superuser and can grant any role, `ALTER` any object, or read every fixture; that authority is inherent in a local Docker stack whose superuser password is a documented default. The two authorities must not be conflated in either direction: quoting the runner's containment as proof that the fixture "cannot be re-opened" would be false, and treating the bootstrap's power as a finding against the role model would be a category error, since POC-A's claims are about client roles (`anon`, `authenticated`) and about the harness session, not about the administrator. The runbook therefore records the bootstrap steps as **trusted administrative steps**, records their `pg_backend_pid()` and session user, and never derives a security conclusion from them beyond "the step completed". 2. Confirm that `auth.uid()` exists and that `app_owner` can evaluate it. Every policy in §7.5 and the A-20 owner test call `auth.uid()`. Existence is checked first, because the privilege function **raises** when the function is absent rather than returning `false`:

```sql
select to_regprocedure('auth.uid()')                                    as auth_uid_oid,   -- NULL = absent
       has_function_privilege('app_owner', 'auth.uid()', 'EXECUTE')     as owner_can_execute_auth_uid,
       has_schema_privilege('app_owner', 'auth', 'USAGE')               as owner_has_auth_usage;
```

`auth_uid_oid` must be non-`NULL`; `owner_can_execute_auth_uid` and `owner_has_auth_usage` must both be `true`. If `auth.uid()` is absent, `has_function_privilege` is not evaluated at all — PostgreSQL would raise SQLSTATE **`42883` (`undefined_function`)** for the unresolvable signature, and that must never be mistaken for a denial. **Any `42883` is a mandatory abort**, recorded as _missing prerequisite_, distinctly from a `42501` privilege denial and from a policy result. If a privilege is `false`, likewise **abort**: do not grant it ad hoc during the run, and do not record the resulting `42501` as an RLS or policy result. Never create a substitute `auth.uid()`, and never move the predicate into a policy that does not need it, to make the check pass.

The three outcomes are separate and must be recorded separately: `42883` = the prerequisite does not exist (provisioning/environment defect, abort); `42501` = a privilege is missing (fixture defect, abort); a query that runs and returns the wrong rows = an RLS/policy finding. Schema `USAGE` and function `EXECUTE` are separate privileges, and the local image's `auth.uid()` ACL can change between versions, so this is checked rather than assumed. A needed grant is a reviewed fixture change recorded before execution, in the same class as §7.5 step 6's `grant usage on schema auth`. 3. Run behavioural tests inside a transaction that is always rolled back:

```sql
begin;
-- assertions here
rollback;
```

4. Switch to the actual application role, and record it:
   ```sql
   begin;
   set local role authenticated;
   select current_user, session_user,
          current_setting('role') as active_role;
   -- ...
   rollback;
   ```
   `session_user` remains `poc_runner`; `current_user` becomes the role under test. Keep both in the evidence.

#### Exact transaction-local claim setup

Supabase's `auth.uid()` reads the `sub` claim from `request.jwt.claims`. Set it with `set_config(..., true)` so it is **transaction-local** and disappears on `ROLLBACK`. Do not use `SET` (session-level), and do not leave claims set between tests.

**`authenticated` as user A** (fixed synthetic UUIDs; never real users):

```sql
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);
select set_config('request.jwt.claim.role', 'authenticated', true);
select set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated","aud":"authenticated"}',
  true
);
select current_user, session_user, auth.uid();
-- assertions
rollback;
```

**`authenticated` as user B** — identical, with `...000b` in both the individual claim and the JSON payload. The two must agree; a mismatch invalidates the test.

**`anon`** — no `sub`, role only:

```sql
begin;
set local role anon;
select set_config('request.jwt.claim.role', 'anon', true);
select set_config('request.jwt.claims', '{"role":"anon","aud":"authenticated"}', true);
select current_user, session_user, auth.uid();  -- auth.uid() must be NULL
-- assertions
rollback;
```

Rules for claim setup:

- Set both the individual `request.jwt.claim.*` settings and the combined `request.jwt.claims` JSON. Some helper functions read one form, some the other; setting only one can create a false result.
- Assert `auth.uid()` equals the intended UUID (or `NULL` for `anon`) **before** running policy assertions. A null or wrong `uid` invalidates the test rather than passing it.
- Reset by `ROLLBACK`. Never carry claims into another test, and never share a session across users A and B without an explicit rollback between them.
- Use UUID-shaped synthetic subjects only. A non-UUID subject raises `22P02` in both `auth.uid()` and `app.current_actor_id()` (§7.5.1), which aborts the statement rather than denying a row; such an error must be recorded as a fixture failure, never as an authorization result.
- Where a test deliberately makes the two claim sources disagree, that is a test of precedence, not a valid positive fixture: it must assert `request.jwt.claim.sub` wins (A-31) and must not be reused as A/B evidence for policy behaviour.

#### Limitations of `SET LOCAL ROLE` testing (must be recorded with results)

`SET LOCAL ROLE` is a useful internal proof, but it is **not** a full simulation of the Data API. Known limitations:

1. **It does not exercise PostgREST.** Real requests arrive through PostgREST, which performs its own `SET LOCAL role` and JWT handling, connection pooling, and schema exposure. `SET LOCAL ROLE` proves database privileges and policies, not API wiring.
2. **Claims are hand-written.** A real JWT is signature-verified, expiry-checked, and issued by GoTrue. `set_config` bypasses all of that, so a passing test says nothing about token validation or forgery resistance.
3. **`session_user` is unchanged.** The session still belongs to the runner. Any code path that inspects `session_user` rather than `current_user` behaves differently from a real client connection.
4. **Superuser/membership masking.** A superuser can `SET ROLE` to anything, and an `INHERIT` runner may already hold `app_owner` privileges before switching. Both mask RLS. Hence the `NOSUPERUSER NOBYPASSRLS NOINHERIT` runner and the explicit attribute check.
5. **`SECURITY DEFINER` functions do not run as the invoking role.** They run as their owner. A test that appears to pass may be exercising definer privileges, not the application role. Test definer functions separately and record their owner and `proconfig`.
6. **No pooling or transaction-mode effects.** PgBouncer/Supavisor transaction pooling can change `SET`/`SET LOCAL` visibility. The local stack does not reproduce the hosted pooler exactly.
7. **No gateway or API-key enforcement.** Anon-key handling, rate limits, CORS, and the API gateway are outside this method.
8. **Single-session semantics.** Row locks, `FOR UPDATE`, and concurrent transactions are not represented.

Because of these limitations, a green POC-A is necessary but not sufficient; POC-B's Data API tests remain the authoritative end-to-end check.

**Authoritative check.** Prefer the Data API (POC-B) as the authoritative end-to-end verification; catalog queries and `SET ROLE` tests are the internal proof of the database model.

#### Expected denial semantics (be precise)

| Condition                                                      | Expected result                                       | Control exercised |
| -------------------------------------------------------------- | ----------------------------------------------------- | ----------------- |
| No `USAGE` on schema `app`                                     | `permission denied for schema app` (SQLSTATE `42501`) | Privilege         |
| `USAGE` present, no table grant                                | `permission denied for table …` (SQLSTATE `42501`)    | Privilege         |
| Grant present, RLS enabled, policy matches nothing             | `0 rows` in SQL; Data API `200` with `[]`             | RLS               |
| Grant present, FORCE on, no policy names the role (e.g. owner) | `0 rows` — **not** an error                           | RLS               |
| Write blocked by a `WITH CHECK` policy                         | `0 rows affected` or `42501`; Data API `403`          | RLS               |
| `INSERT` denied by a missing grant                             | `42501`                                               | Privilege         |
| Owner without `FORCE RLS`                                      | RLS does **not** apply; owner sees all rows           | RLS (bypass)      |
| Owner with `FORCE RLS` and an applicable policy                | Only policy-matching rows                             | RLS               |
| Owner with `FORCE RLS` and **no** applicable policy            | Zero rows                                             | RLS               |
| `BYPASSRLS` role                                               | Policies never apply                                  | RLS (bypass)      |
| View with `security_invoker = true`                            | Invoker's grants **and** the view query's RLS apply   | Both              |

Do not accept "0 rows" as proof of a missing grant, or "permission denied" as proof of RLS. The two controls are different, and each test below records which one it exercises.

### 7.7 POC-A test matrix

| ID   | Test                                                                                                    | Method                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | Expected / assertion                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            | Failure criterion                                                                                                                                                                                                                                                                                                                                                                                                          |
| ---- | ------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A-01 | Role attributes safe                                                                                    | `pg_roles`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | `anon`/`authenticated`: no superuser, no bypassrls, no login                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    | Either role privileged                                                                                                                                                                                                                                                                                                                                                                                                     |
| A-02 | No client role owns objects (relations, sequences, functions, **or** schemas)                           | `pg_class.relowner`, `pg_proc.proowner`, `pg_namespace.nspowner` through the A0-9 client-role ownership query                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | **Zero rows**: no relation, sequence, view, function or schema in `app`/`app_private` is owned by `anon`, `authenticated`, or `poc_runner`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Any client-role ownership row of any object class; platform ownership elsewhere is `PLATFORM` context                                                                                                                                                                                                                                                                                                                      |
| A-03 | Schema usage explicit (application schemas)                                                             | A0-2                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | `anon` has neither `USAGE` nor `CREATE` on `app`/`app_private`; `authenticated` has `USAGE` on `app` only; no client `CREATE`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | Any `anon` `USAGE`/`CREATE` on `app`/`app_private`; any client `CREATE`; `authenticated` missing `USAGE` on `app`                                                                                                                                                                                                                                                                                                          |
| A-04 | Raw schema ACL documented (application schemas)                                                         | `aclexplode(nspacl)`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Matches the intended model for `app`/`app_private`, including `PUBLIC` entries; platform schema ACLs recorded separately as `PLATFORM`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Undocumented grant in `app`/`app_private`, or a platform-schema grant counted as an application failure                                                                                                                                                                                                                                                                                                                    |
| A-05 | `anon` has no table grants                                                                              | A0-3                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | All privileges false                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            | Any true                                                                                                                                                                                                                                                                                                                                                                                                                   |
| A-06 | `authenticated` grants minimal                                                                          | A0-3                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Only `SELECT/INSERT/UPDATE/DELETE` as designed                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  | `TRUNCATE`, `REFERENCES`, `TRIGGER`, DDL                                                                                                                                                                                                                                                                                                                                                                                   |
| A-07 | No column-level surprises                                                                               | A0-3 column query                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | No unexpected column grants                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | Unexpected grant                                                                                                                                                                                                                                                                                                                                                                                                           |
| A-08 | Sequence boundary                                                                                       | A0-4                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | No `USAGE`/`UPDATE` for `anon`; only intended for `authenticated`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | `anon` can advance sequence                                                                                                                                                                                                                                                                                                                                                                                                |
| A-09 | Function execution allow-list                                                                           | A0-5 first query                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           | Exactly one `true` row: `authenticated` on `app.current_actor_id()`. `anon` is `false` for **every** function in `app` and `app_private`, and both client roles are `false` for every function in `app_private`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Any unlisted executable function; any `anon` `EXECUTE` in either schema; any client `EXECUTE` in `app_private`                                                                                                                                                                                                                                                                                                             |
| A-10 | `PUBLIC` execute revoked, in **both** application schemas                                               | A0-5 second query                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Zero rows: no function in `app` or `app_private` has a `NULL` ACL or a `PUBLIC` `EXECUTE` entry. Non-vacuous here because `app.current_actor_id()` and `app_private.current_actor()` both exist. Rests on the schema default privileges plus the object ACL; the per-function `REVOKE` is defence-in-depth (§7.5).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Any function listed                                                                                                                                                                                                                                                                                                                                                                                                        |
| A-11 | Default privileges explicit, in **both** application schemas                                            | A0-6                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Entries exist for grantor `app_owner`: tables, sequences and functions in `app`; functions in `app_private`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | Missing entry in either schema, or grantor mismatch                                                                                                                                                                                                                                                                                                                                                                        |
| A-12 | RLS enabled and forced on **every intended application table**, and **no undeclared application table** | A0-7 plus the three A0-10 checks: declared inventory, undeclared-in-`app`/`app_private`, reverse unexpected exposure                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | Every declared table reports `relrowsecurity = true` **and** `relforcerowsecurity = true`; the inventory is complete in both directions — nothing declared is missing, nothing present in `app`/`app_private` is undeclared, and nothing undeclared is exposed in `public`/`graphql_public`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | Any declared table missing, either flag false, any undeclared table present in `app`/`app_private`, or any undeclared table exposed in `public`/`graphql_public`                                                                                                                                                                                                                                                           |
| A-13 | Policy inventory matches design                                                                         | A0-8                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | One select/insert/update policy per intent                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Missing/extra policy                                                                                                                                                                                                                                                                                                                                                                                                       |
| A-14 | `anon` read denied                                                                                      | `SET LOCAL ROLE anon` + select                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             | Permission denied (no grant)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    | Rows returned                                                                                                                                                                                                                                                                                                                                                                                                              |
| A-15 | `anon` write denied                                                                                     | `SET LOCAL ROLE anon` + insert/update/delete                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | Permission denied                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | Write succeeds                                                                                                                                                                                                                                                                                                                                                                                                             |
| A-16 | User A reads own row                                                                                    | `SET LOCAL ROLE authenticated` + A's `sub`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Exactly A's row                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Missing/extra                                                                                                                                                                                                                                                                                                                                                                                                              |
| A-17 | User A cannot read B                                                                                    | Same, query B's id                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         | 0 rows                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | B's row returned                                                                                                                                                                                                                                                                                                                                                                                                           |
| A-18 | User A cannot update B                                                                                  | Same, update B's row                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | 0 rows affected                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Row changed                                                                                                                                                                                                                                                                                                                                                                                                                |
| A-19 | User A cannot delete B                                                                                  | Same, delete B's row                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | 0 rows affected                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Row deleted                                                                                                                                                                                                                                                                                                                                                                                                                |
| A-20 | Non-superuser, non-`BYPASSRLS` owner is filtered by an **owner-applicable policy** under `FORCE RLS`    | **Class W** for the control transaction — it contains `ALTER TABLE`, so the complete §7.2.1 gate is required before `BEGIN`, rollback notwithstanding. Pre-gate: `app_owner.rolsuper = false` **and** `rolbypassrls = false` (A0-1); `poc_runner.rolinherit = false`. Rows were seeded as `app_owner` while FORCE was off (§7.5). **Test transaction 1 (R):** `BEGIN; SET LOCAL ROLE app_owner;` set A's `request.jwt.claims` and `request.jwt.claim.sub`, assert `auth.uid()`; `SELECT count(*), array_agg(id) FROM app.profiles;` → `1, {…000a}`; `ROLLBACK`. **Control transaction 2 (W, gated):** `BEGIN; SET LOCAL ROLE app_owner; ALTER TABLE app.profiles NO FORCE ROW LEVEL SECURITY;` same claims, same select → `2, {…000a, …000b}`; `ROLLBACK`. Record `current_user`, `session_user`, `pg_backend_pid()`, the applied policy (`profiles_owner_select`), and the gate record for transaction 2. | FORCE **on** with `profiles_owner_select (to app_owner using (id = auth.uid()))`: exactly A's one row. FORCE **off**: both seeded rows. The 1-vs-2 difference proves `FORCE` is doing the work; the executing session is verifiably neither superuser nor `BYPASSRLS`, and `session_user = poc_runner`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         | Owner sees two rows with FORCE on; or one row with FORCE off; or **zero** rows with FORCE on (no owner-applicable policy → A-20 as specified is not implemented); or the session is superuser/`BYPASSRLS`; or `session_user` is not the runner; or `auth.uid()` did not equal A; or the `ALTER TABLE` transaction ran without a recorded §7.2.1 gate; or both transactions return the same count (the test proved nothing) |
| A-21 | `BYPASSRLS` documented                                                                                  | Catalog only                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | `service_role.rolbypassrls = true`; key never used                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Key used in test                                                                                                                                                                                                                                                                                                                                                                                                           |
| A-22 | View does not bypass RLS                                                                                | Select view as user A                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Only A-visible rows                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             | Extra rows                                                                                                                                                                                                                                                                                                                                                                                                                 |
| A-23 | Cross-schema isolation                                                                                  | `SET LOCAL ROLE anon` + `app_private`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Permission denied                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | Access                                                                                                                                                                                                                                                                                                                                                                                                                     |
| A-24 | `TRUNCATE` not available                                                                                | `has_table_privilege(...,'TRUNCATE')`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | False for client roles                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          | True                                                                                                                                                                                                                                                                                                                                                                                                                       |
| A-25 | No sequence enumeration                                                                                 | Sequence query as client                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | No unintended `USAGE`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           | Sequence readable/advanceable                                                                                                                                                                                                                                                                                                                                                                                              |
| A-26 | Policies actually filter execution results                                                              | **Behavioural, not plan-based.** Seed A and B rows in the rolled-back fixture; run the real hot-path `SELECT` as `authenticated` with A's claims; capture row count and ids; repeat as B; repeat as `anon`. Optionally run `EXPLAIN (COSTS OFF)` afterwards as corroboration only.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         | A's query returns exactly A's rows, B's returns exactly B's, `anon` is denied or returns 0 rows, and the three result sets differ as the policies require. `EXPLAIN` is never the sole evidence.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Identical results across A/B/anon; rows outside the policy predicate; or `EXPLAIN` accepted as the only proof                                                                                                                                                                                                                                                                                                              |
| A-27 | Schema `USAGE` explicit and minimal (membership-adjusted restatement of A-03)                           | A0-2: the `has_schema_privilege()` result read against the raw `nspacl` entries and the `pg_auth_members` rows from A0-1                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | `authenticated` has `USAGE` on `app` and **not** on `app_private`; `anon` has `USAGE` on neither, and `CREATE` on neither; any additional grantee is documented. **Same query as A-03: never report it as a second, independent finding**                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | `USAGE` on `app_private` for a client role; `USAGE` on `app`/`app_private` for `anon`; `CREATE` for a client role; or `authenticated` missing `USAGE` on `app` (provisioning defect — record as a fixture failure, not an RLS result)                                                                                                                                                                                      |
| A-28 | `anon` denial is a **privilege** failure, not an RLS failure                                            | **Class W** — contains `ALTER TABLE`, so the complete §7.2.1 gate is required before `BEGIN`, rollback notwithstanding. Control transaction as `app_owner`: `BEGIN; ALTER TABLE app.profiles DISABLE ROW LEVEL SECURITY;` then `SET LOCAL ROLE anon` and select; `ROLLBACK`. Record the gate record and `pg_backend_pid()`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Still `42501 permission denied for table app.profiles` with RLS disabled, proving A-14's denial comes from the missing grant.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | Rows returned with RLS disabled (an `anon` table grant exists, so A-14 was mis-attributed to RLS), or the `ALTER TABLE` ran without a recorded per-transaction gate                                                                                                                                                                                                                                                        |
| A-29 | Cross-user isolation is an **RLS** failure, not a grant failure                                         | **Class W** — contains `ALTER TABLE`, so the complete §7.2.1 gate is required before `BEGIN`, rollback notwithstanding. Control transaction as `app_owner`: `BEGIN; ALTER TABLE app.profiles DISABLE ROW LEVEL SECURITY;` then `SET LOCAL ROLE authenticated` with A's claims and select; `ROLLBACK`. Record the gate record and `pg_backend_pid()`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | With RLS disabled, `authenticated` sees **both** seeded rows, proving the table grants alone do not isolate users and that A-16…A-19/A-22/A-26 measure policies.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Only A's row with RLS disabled (isolation came from grants/column grants, so those tests prove nothing about RLS), or an error instead of a result (grants are missing), or the `ALTER TABLE` ran without a recorded per-transaction gate                                                                                                                                                                                  |
| A-30 | Fixture provenance and platform exclusion                                                               | A0-7, A0-9, A0-6, plus the §7.4 assertion-scope guard                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Every object in `app`/`app_private` is owned by `app_owner`; no object in those schemas is owned by `poc_runner`, `postgres`, `supabase_admin`, or a client role; `pg_default_acl` has rows for grantor `app_owner` in schema `app`; no platform-schema row appears in any FAIL.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                | An application object owned by a non-`app_owner` role; a missing `app_owner` default-privilege entry; or a platform-owned function/object/template counted as an application failure                                                                                                                                                                                                                                       |
| A-31 | Identity helper agrees with `auth.uid()` in every documented claim state                                | **Behavioural** (class `FUNC`). As `authenticated`, run the four transaction-local cases of §7.5.1: both sources equal; sources disagree; only `claims` present; neither present. In each case assert `app.current_actor_id()`, `auth.uid()` and their equality **before** any policy assertion.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           | Cases 1–3 return the expected UUID and the two functions agree; the disagreeing case returns the `request.jwt.claim.sub` value in both; the absent case returns `NULL` from both, so a policy predicate matches no row. Malformed-JSON and non-UUID subjects raise `22P02` in both functions and are recorded as fixture failures.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Any case where the two functions disagree; the disagreeing case resolving from the JSON instead of `claim.sub`; the absent case returning a row (a policy treated `NULL` as a match); or `22P02` recorded as an authorization result rather than a fixture error                                                                                                                                                           |
| A-32 | `SECURITY DEFINER` hardening: pinned `search_path`, trusted owner, no unintended execution              | A0-11 (catalog) plus A0-5 (ACL)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            | Rows equal the declared **definer** list — exactly `app.current_actor_id()`. Every row: `search_path_empty = true` (the stored entry is `search_path=""`, see A0-11) and `proconfig` not null, and the **raw `proconfig` array is copied into the evidence** alongside the computed flag; `owner_role = 'app_owner'` with `owner_superuser = false`, `owner_bypassrls = false`, `owner_can_login = false`; `anon_can_execute = false`; `authenticated_can_execute = true` only for the wrapper. **Coverage (L-4):** this assertion covers `SECURITY DEFINER` functions and nothing else, because A0-11 filters to `p.prosecdef`. The non-definer helper `app_private.current_actor()` therefore **never appears here**, and its client-`EXECUTE` denial is asserted by **A-09** (A0-5 first query), not by A-32. Functions filtered out of A0-11 were not tested by A-32 and must not be described as though they were; the two assertions together cover the function surface. | Any definer row with a `NULL` `proconfig` or a non-empty `search_path`; an owner other than `app_owner`, or a superuser/`BYPASSRLS`/`LOGIN` owner; any `PUBLIC`/`anon` execution path; any undeclared definer function. A missing or unsafe setting is a **FAIL**, not a diagnostic line. A non-definer function is **not** a failure of A-32 — it is out of its scope and is judged by A-09                               |

#### 7.7.1 Control class by test (privilege vs RLS vs catalog)

Every row above is classified so that a passing run cannot be mistaken for a different kind of claim. `PRIV` = ordinary SQL privilege/grant; `CAT` = catalog state only; `RLS` = row-level behaviour under a policy; `FUNC` = behaviour of an application function (its return value or the error it raises), including definer-context effects; `PROV` = fixture/provisioning provenance; `BYPASS` = deliberate negative control with RLS disabled.

| Test                   | Class                   | What it actually proves                                                                                                                                                                         |
| ---------------------- | ----------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| A-01                   | CAT                     | Role attributes, not behaviour                                                                                                                                                                  |
| A-02, A-30             | CAT                     | Ownership and provenance                                                                                                                                                                        |
| A-03, A-04             | PRIV                    | Schema-level privileges (including `PUBLIC` and membership effects)                                                                                                                             |
| A-27                   | PRIV                    | Effective schema privileges read against the raw ACL — the same query as A-03, not extra evidence                                                                                               |
| A-05, A-06, A-07, A-24 | PRIV                    | Table and column grants                                                                                                                                                                         |
| A-08, A-25             | PRIV                    | Sequence grants                                                                                                                                                                                 |
| A-09, A-10             | PRIV                    | Function `EXECUTE` (scope-guarded to `app`/`app_private`)                                                                                                                                       |
| A-11                   | CAT                     | Default privileges and grantor identity                                                                                                                                                         |
| A-12, A-13             | CAT                     | RLS enabled/forced flags and policy inventory                                                                                                                                                   |
| A-14, A-15, A-23       | PRIV (+ BYPASS in A-28) | Denials caused by missing grants, confirmed with RLS disabled                                                                                                                                   |
| A-16, A-17, A-18, A-19 | RLS                     | Row filtering for a granted role                                                                                                                                                                |
| A-20                   | RLS                     | `FORCE` semantics for a non-superuser, non-`BYPASSRLS` owner; `FORCE` on/off is the control. **Operation class W** (contains `ALTER TABLE`)                                                     |
| A-21                   | CAT                     | `service_role` attribute observation only (no key used)                                                                                                                                         |
| A-22                   | RLS                     | `security_invoker` view does not bypass the base table's policies                                                                                                                               |
| A-26                   | RLS                     | Policy filtering of real query results across A, B, `anon`                                                                                                                                      |
| A-28                   | BYPASS                  | That the `anon` denials are privilege-based                                                                                                                                                     |
| A-31                   | FUNC                    | That the helper resolves the actor exactly as `auth.uid()` does, including the disagreeing-sources case. Claim handling only — it proves nothing about token authenticity or forgery resistance |
| A-29                   | BYPASS                  | That cross-user isolation is policy-based, not grant-based                                                                                                                                      |

Consequences the runbook must state in its conclusions:

- A-05/A-06/A-08/A-14/A-15/A-23/A-24/A-25 pass **even if RLS were entirely absent**. They are grant evidence and must never be quoted as proof that RLS is enforced.
- A-16…A-20, A-22 and A-26 would fail (or be meaningless) if the grants under test were missing, because denial would mask the policy result. That is why the A-03/A-27 `USAGE` check is a prerequisite and why A-28/A-29 pin down which control produced each outcome.
- A-02/A-03/A-11/A-12/A-13/A-32 are catalog facts. They are necessary but never sufficient on their own.
- A-31 is `FUNC` evidence about claim resolution. It says nothing about JWT verification (that is POC-B) and nothing about forgery resistance (§7.5.1 item 4). A-09/A-10 cluster with it as function evidence: A-09/A-10 are `PRIV` (who may execute), A-31 is `FUNC` (what it returns), A-32 is `CAT` (whether it is safe to execute). None of the three substitutes for another.

**Transaction class is not control class.** The classes above describe the _evidence_ a test produces (`PRIV`/`CAT`/`RLS`). They say nothing about the _operation_ class of the SQL that produces it. A-20's control transaction, A-28 and A-29 each execute `ALTER TABLE`, so each is Class **W** under §7.2.1 for the whole transaction, rollback notwithstanding, and each needs its own gate record. Their evidence class stays `RLS`/`BYPASS`; their gate requirement is Class W.

### 7.8 Expected results summary

- All catalog assertions pass.
- Every **intended** application table is present in the check and reports RLS enabled **and** forced; a table missing from the inventory is a failure, not a skip.
- `anon` is denied at the privilege layer and cannot reach any application data.
- `authenticated` is constrained by both grants and RLS.
- Cross-user read/write/delete attempts return zero rows.
- A non-superuser, non-`BYPASSRLS` owner is filtered because `FORCE RLS` is set; the same owner without `FORCE` is not filtered, proving the toggle is doing the work.
- No application function is executable by `PUBLIC`.
- `app.current_actor_id()` returns the same UUID as `auth.uid()` for every documented claim state, including when `request.jwt.claim.sub` and `request.jwt.claims` disagree.
- `anon` cannot execute the identity wrapper, and no client role can execute `app_private.current_actor()` directly.
- Every `SECURITY DEFINER` function is owned by `app_owner`, pins an empty `search_path`, and is executable only by the declared role.
- Behavioural results (not query plans) demonstrate that policies filter A, B, and `anon` differently.
- `authenticated` reaches `app` only through the explicit `USAGE` grant, and no client role reaches `app_private`.
- The `anon` denials are shown to be privilege denials (A-28) and the cross-user isolation to be policy-driven (A-29).
- No platform schema, platform function, or system catalog row appears as an application PASS or FAIL.

### 7.9 Failure criteria

The POC fails if any of the following is true:

1. A client role owns an object or holds `BYPASSRLS`/superuser.
2. `anon` holds any table, sequence, or function privilege it should not.
3. An exposed table is missing from the intended inventory, or any intended table lacks RLS or `FORCE RLS`.
4. A default-privilege entry is missing for the migration role/schema, or is attached to the wrong grantor.
5. An application function is executable by `PUBLIC`.
6. A cross-user read or write succeeds.
7. A behavioural test was executed as owner, superuser, or `BYPASSRLS` and used as RLS evidence.
8. A-20's control (owner with `FORCE` off) does not differ from the `FORCE`-on result, or A-20 returns zero rows with `FORCE` on because no policy names `app_owner`.
9. A-26 relies on `EXPLAIN`/plan output instead of comparing actual query results across A, B, and `anon`.
10. Evidence contains a credential or real user data.
11. `app_owner` is found to be superuser or `BYPASSRLS` and the owner test proceeds anyway.
12. A client role holds `USAGE` on `app_private`, or `anon` holds `USAGE` on `app`.
13. `authenticated` lacks `USAGE` on `app` and the resulting `permission denied for schema app` is reported as an RLS finding instead of a fixture defect.
14. Any application object in `app`/`app_private` is owned by a role other than `app_owner`, or the default-privilege entry used to create it is absent.
15. A platform-owned function, object, or system-catalog row is counted as an application failure (false failure).
16. A grant-only test (A-05, A-06, A-08, A-14, A-15, A-23, A-24, A-25) is reported as evidence of RLS enforcement without the A-28/A-29 controls.
17. The §7.2.1 target gate is satisfied with `poc.target_id`, a version string, or a loopback-only address assertion instead of the independent checks.
18. Undeclared objects exist: a table in `app` or `app_private` that is not in the declared inventory, or a table in `public`/`graphql_public` that is not declared. This is an **exposure** failure independent of RLS flags — an undeclared table is an unreviewed table, and reporting it as "out of scope" is not a pass.
19. `app.current_actor_id()` and `auth.uid()` disagree for any documented claim state, or the disagreeing-sources case resolves from the JSON instead of `request.jwt.claim.sub` (A-31).
20. A `SECURITY DEFINER` function in `app`/`app_private` has a `NULL` `proconfig`, a `search_path` that is not pinned to the empty list (the stored entry is `search_path=""`; a naive `search_path=` comparison is a **test defect** to be fixed, never a finding against the fixture), an owner other than `app_owner` (or a superuser/`BYPASSRLS`/`LOGIN` owner), or an `anon`/`PUBLIC` execution path — including a definer function created after the declaration (A-32).
21. A malformed-claims or non-UUID-subject error (`22P02`) is reported as an authorization denial instead of a fixture failure.
22. **Runner** ownership authority survives teardown: after §7.10 step 6, a fresh `poc_runner` connection can still `SET ROLE app_owner`, or `pg_has_role('poc_runner','app_owner','MEMBER')` is still `true` for that role. This criterion is scoped to `poc_runner`'s own session authority. A **bootstrap/HOST** role re-granting the membership out of band is not a pass or a failure of this criterion — it is outside the runner's authority and is recorded as a trusted administrative action (§7.6 rule 1).
23. A POC session reached the database over a transport other than the recorded client-container/TCP path or over a host-published port, or `inet_server_addr()` was `NULL` for a recorded TCP transport (§7.2.2 D, §7.2.1 Check 1).
24. A published stack port was bound to any address other than `127.0.0.1`, or a port in the §7.2.2 F inventory was already in use and the stack was started anyway.
25. `app_owner` lacked `EXECUTE` on `auth.uid()` and the run continued, or the privilege was granted during the run instead of being recorded as a reviewed fixture change (§7.3 item 13, §7.6 rule 2).
26. `poc_runner` held `CREATEROLE`, `CREATEDB` or `REPLICATION`; or a `poc_runner` password appeared in evidence, a command line, the runbook, shell history or a commit (§7.3 item 12, §7.2.2 E).
27. The local stack exposed `app` or `app_private` through the Data API at preflight and the run continued, or `app` was added to an exposed-schema list to satisfy a test (§7.2.2 G). AP-14 remains a separate, unapproved decision and is not satisfied by any local configuration.
28. Exposure was "established" from a `404`/`PGRST205`, from a `401`/`403` (which never reached PostgREST's schema check), or from the `/rest/v1/` root, instead of a `406`/`PGRST106` whose schema list omits `app` (§7.2.2 G). An unestablished exposure is treated as exposed, so this is a stop.
29. A CLI command ran without an explicit `--workdir` pointing at the recorded scratch directory, `supabase init` ran with the repository as the resolved project, or `supabase stop --all` was used, or teardown targeted a stack other than `chatty-poc-a` (§7.2.2 B, §7.10).
30. The repository's `supabase/` directory differs from its recorded baseline of exactly `README.md` before `init` or after teardown; a modified `supabase/` means the CLI resolved the repository (§7.2.2 B, §7.3 item 17).
31. The CLI version was not exactly `3.4.0`, or the scratch configuration was not `supabase/config.jsonc`, so the pinned `init` output and the recorded format no longer hold (§7.3 item 1).
32. `poc_runner`'s password file was readable by group or others inside the client container, libpq warned and ignored it, the password appeared in `PGPASSWORD`, in argv or in a recorded statement, the connection prompted for a password, or the value was bound to the role by any route other than the documented stdin-only assignment — a literal typed, a `\password` prompt, a copied file, or an assignment made after a failed helper check (§7.2.2 E).
33. A missing `auth.uid()` (`42883`) was recorded as a privilege denial or an RLS result, or the function was created/granted ad hoc during the run (§7.3 item 13, §7.6 rule 2).
34. The Docker VM reported less than 7 GiB and the stack was started anyway, or host RAM was substituted for the Docker VM value (§7.2.2 F).

### 7.10 Evidence and teardown

Capture for each test: test ID, control class (§7.7.1), SQL text, role and JWT claims used, result, pass/fail, and a SHA-256 of the output file.

#### Teardown ordering (reverse of creation; every database step is Class W)

Teardown is destructive and is gated by §7.2.1 like any other Class W step, with the environment banner recorded immediately before it. The order matters because PostgreSQL refuses to drop a role that still owns objects or is still the grantor of a `pg_default_acl` entry, and because revoking a schema grant before dropping the objects leaves a half-torn-down fixture.

**Session authority is part of the procedure, not an operator preference.** Three database principals and one host shell are needed, and a step run by the wrong one fails — usually with `42501`, `must be member of role`, or `permission denied to set role` — leaving the fixture half-removed:

| Session       | Which role                   | How it is opened                                                                                                           | What it may do here                                                                                                              |
| ------------- | ---------------------------- | -------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------- |
| **BOOTSTRAP** | `postgres` (stack superuser) | client container, `-U postgres`, stack's local default password                                                            | revoke grants it issued on platform schemas; revoke memberships; drop roles; read `pg_control_system()`                          |
| **OWNER**     | `app_owner`                  | client container, `BEGIN; SET LOCAL ROLE app_owner; … COMMIT;` from `poc_runner` — one explicit transaction per step (H-1) | drop the fixture objects and schemas it owns; revoke the grants it issued; alter its own default privileges                      |
| **RUNNER**    | `poc_runner`                 | client container, direct login with `PGPASSFILE`                                                                           | read-only verification (`pg_has_role`, catalog reads); must lose `SET ROLE app_owner` at step 6                                  |
| **HOST**      | operating-system user        | host shell, addressing the stack through `--workdir <scratch>`                                                             | `supabase stop` (never `--all`), `docker network rm`, removal of the scratch directory and of the `PGPASSFILE` volume; never SQL |

`poc_runner` is deliberately **not** the session for steps 3b, 6 or 7: it cannot revoke a membership it does not administer and cannot drop roles. Using the bootstrap session for those steps is not an escalation — the stack is disposable and its superuser password is a documented local default, not a secret — but it must be recorded, because "which session performed this drop" is part of the evidence.

**Transaction discipline for the OWNER steps (H-1).** `SET LOCAL ROLE` is transaction-scoped: outside a transaction block it is a no-op with a warning, and inside one it ends at `COMMIT`/`ROLLBACK` (§7.2.1). Every OWNER step below is therefore written as **one explicit transaction per step**:

```
BEGIN;
SET LOCAL ROLE app_owner;          -- must be the first statement after BEGIN
<the authorized teardown statements for this step>
<verification SELECTs for this step>   -- inside the same transaction
COMMIT;                            -- only if every statement and verification succeeded
```

Rules that make this safe rather than decorative:

- **No OWNER step runs as `poc_runner` by accident.** If `SET LOCAL ROLE` fails (for example because step 6 already revoked the membership), the transaction is **aborted** and the run **stops**; it does not fall through to running `DROP` statements as `poc_runner`. That is also why step 6 comes _after_ the owner steps and why 6b runs on a **fresh** connection.
- **A failed statement kills the transaction.** After any error the transaction is aborted and PostgreSQL rejects further statements with `25P02 (in_failed_sql_transaction)`. The operator must `ROLLBACK;` — not `COMMIT;` — and stop. Partial teardown is expected and is recorded; retrying the step is a new Class W operation with its own gate record.
- **A rollback leaves less authority, never more.** `ROLLBACK` restores `session_user` (`poc_runner`), so the session cannot continue under an unintended role. Bare session-level `SET ROLE` is prohibited for exactly this reason: it would survive a later failure.
- **The verification belongs inside the transaction.** It must observe the post-statement state before `COMMIT`; a verification run after `COMMIT` on a different connection cannot prove which role executed the step, and is recorded as evidence only, not as the gate.
- Each step's transaction is Class **W** (§7.2.1) with its own gate record and environment banner, including the `BEGIN`/`COMMIT` text as executed.

| #   | Operation                                                                                                                                                                                                                                                                                    | Session                       | Class | Verification / expected result                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| --- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------- | ----- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| 0   | Record the environment banner and the §7.2.1 gate (Check 1 + Check 2)                                                                                                                                                                                                                        | HOST + BOOTSTRAP              | —     | Banner verbatim; `system_identifier` matches the provisioning record                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| 1   | `BEGIN; SET LOCAL ROLE app_owner; drop view app.visible_posts; drop table app.posts; drop table app.profiles;` → verify `to_regclass('app.visible_posts'/'app.posts'/'app.profiles')` are all `NULL` → `COMMIT;` — naming each object                                                        | OWNER (transaction)           | W     | Three objects gone. No `DROP OWNED BY` (it would take the functions with it, absorbing a step-2 failure instead of reporting it). A failed drop aborts the transaction, so nothing is dropped and the step is retried only under a new gate                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| 2   | `BEGIN; SET LOCAL ROLE app_owner; drop function app.current_actor_id(); drop function app_private.current_actor();` → verify both `to_regprocedure(...)` are `NULL` → `COMMIT;`                                                                                                              | OWNER (transaction)           | W     | Both gone; wrapper first, because its body depends on the helper. Rolled back as a unit if either fails                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| 3   | `BEGIN; SET LOCAL ROLE app_owner; revoke usage on schema app from authenticated;` → verify `has_schema_privilege('authenticated','app','USAGE') = false` → `COMMIT;`                                                                                                                         | OWNER (transaction)           | W     | Grant removed, observed before `COMMIT`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| 3b  | `BEGIN; revoke usage on schema auth from app_owner;` → verify `has_schema_privilege('app_owner','auth','USAGE') = false` → `COMMIT;` (no role switch needed)                                                                                                                                 | **BOOTSTRAP**                 | W     | Grant removed. `app_owner` is neither owner nor grantor of `auth`, so this **fails with `42501`** if attempted as OWNER — the most likely mid-teardown stop if session authority is not recorded                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| 4   | `BEGIN; SET LOCAL ROLE app_owner; alter default privileges for role app_owner in schema app revoke …` for tables, sequences and functions; the same for functions in `app_private`; verify no `pg_default_acl` row remains for grantor `app_owner` → `COMMIT;`                               | OWNER (transaction)           | W     | Every entry revoked. An entry left behind makes step 7 fail with "role cannot be dropped because some objects depend on it: default privileges"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| 5   | `BEGIN; SET LOCAL ROLE app_owner; drop schema app_private cascade; drop schema app cascade;` → verify neither `pg_namespace` row exists → `COMMIT;`                                                                                                                                          | OWNER (transaction)           | W     | Both gone; only after A0-7/A0-10 showed nothing pre-existing in them. `CASCADE` here is scoped to the two POC schemas and runs as the owner, not as the runner                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| 6   | `BEGIN; revoke app_owner from poc_runner; revoke authenticated from poc_runner; revoke anon from poc_runner;` → verify `pg_auth_members` has no row for member `poc_runner` → `COMMIT;` (no role switch needed)                                                                              | **BOOTSTRAP**                 | W     | Membership rows gone; `poc_runner` cannot administer these memberships itself                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| 6b  | **Open a new client container** (do not reuse the step 1–5 session, do not `\c`, do not `RESET ROLE`): `select current_user, session_user, current_setting('role'), pg_backend_pid();` then `select pg_has_role('poc_runner','app_owner','MEMBER');` then `begin; set local role app_owner;` | RUNNER (**fresh connection**) | R     | The **fresh connection** is mandatory: it must show `current_user = session_user = 'poc_runner'`, `current_setting('role') = 'none'`, and a new `pg_backend_pid()` relative to the earlier runner session, proving no session-level role switch, `SET SESSION AUTHORIZATION` or open transaction was inherited. `pg_has_role(...)` must return `false`; `set local role app_owner` must fail with `permission denied to set role "app_owner"` (`42501`), after which the transaction is aborted and must be `rollback;`-ed. A successful `SET LOCAL ROLE` here — or a reused connection whose `role` is not `none` — is a **teardown failure**, not a warning: such a session could still rewrite the definer functions and every fixture object |
| 7   | `BEGIN; drop role poc_runner; drop role app_owner;` → verify neither `pg_roles` row exists → `COMMIT;`                                                                                                                                                                                       | **BOOTSTRAP**                 | W     | Both dropped. "Role cannot be dropped because some objects depend on it" = **stop** and locate the object by name; never `drop owned by` on a cluster that might be shared, and never force the drop                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| 8   | `supabase --workdir <scratch> stop --no-backup` — **never `--all`**                                                                                                                                                                                                                          | HOST                          | W     | Containers and volumes gone (`docker volume ls` shows no data volume for `chatty-poc-a`); this alone removes every fixture, so steps 1–7 are recorded as proof that removal was possible in dependency order. Immediately before this step, `docker ps --filter name=supabase` must list only this run's containers: `--all` would stop every local Supabase project on the machine, including one belonging to another task                                                                                                                                                                                                                                                                                                                     |
| 9   | `docker network rm chatty-poc-a-net`                                                                                                                                                                                                                                                         | HOST                          | W     | Network gone, verified by `docker network inspect chatty-poc-a-net` returning "No such network". **Idempotency (L-2):** the CLI may already have removed the network it created during step 8, so `Error response from daemon: network chatty-poc-a-net not found` is accepted **only** when `docker network inspect` independently confirms absence — the pair (not-found error **and** inspected absence) is a success. Any other error, including `has active endpoints`, is a **failure**: it means a container is still attached and step 8 did not complete. Do not append an unconditional shell fallback to this command, do not suppress stderr, and do not treat an unverified not-found message as success                            |
| 10  | Delete the scratch project directory (the recorded absolute path)                                                                                                                                                                                                                            | HOST                          | W     | Directory absent — including `<scratch>\supabase\config.jsonc` and any `.temp/` state                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| 10b | `docker volume rm chatty-poc-a-pgpass`                                                                                                                                                                                                                                                       | HOST                          | W     | Volume absent (`docker volume inspect` reports no such volume); the `PGPASSFILE` and therefore the generated `poc_runner` password no longer exist anywhere. Not-found is accepted only with independent `docker volume inspect` confirmation, exactly as in step 9                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |

Steps 8–10b are host operations: no SQL session and no database connection. They are Class W because they are destructive and irreversible, and each gets its own gate record, including the environment banner.

**Accepted image residue (L-5).** `supabase stop --no-backup` removes containers and data volumes; it does **not** remove images. Expect `supabase/postgres:17.*`, the other stack service images, and the `postgres:17` client image to remain on disk after teardown, and record `docker images --digests` for those repositories before and after so the residue is documented rather than assumed. **No broad removal is part of this runbook**: `docker image prune`, `docker system prune`, `docker volume prune` and any `--all`/`-a` variant are prohibited, because this machine may host other projects whose images and volumes are not POC-A's. The only image deletion described here is optional and targeted: `docker image rm <repo>@<digest>` for a digest recorded in this run's provisioning record. (Host images were not inspected during pass 6, so the current residue is unverified.)

If the cluster is destroyed at step 8, steps 1–7 are still recorded because they prove the fixture was removable in dependency order and that no object escaped the `app`/`app_private` scope. No fixture may reach the inspected project.

Post-teardown check: re-run the A0-1 role query and the A0-2 schema query and confirm the fixture roles and schemas are gone, or that the cluster no longer exists. Where the cluster still exists, re-run step 6b **on a fresh connection** and confirm `pg_has_role('poc_runner','app_owner','MEMBER')` is `false` and that `current_setting('role')` is `none`; that is the recorded evidence that the delegated ownership authority ended **for the runner**. (A bootstrap/HOST actor could re-grant it; that is not a teardown defect and must not be recorded as one — §7.6 rule 1.) Finally confirm that the scratch directory, the `chatty-poc-a-pgpass` volume and `chatty-poc-a-net` no longer exist, that the accepted image residue is recorded (§7.10), and that the repository is unchanged: `ls -A supabase/` shows only `README.md` and `git status --porcelain --untracked-files=all` shows only this report.

---

## 8. POC-B Specification — Browser-to-Supabase Integration Validation (Corrected)

**Status: PREPARED, NOT EXECUTED.**

### 8.1 Objective

Validate that the React client can safely use the Data API, Auth, Storage, and Realtime with only the project URL and publishable key; that configuration fails closed; that RLS is enforced through the API; and that the production bundle contains no credential-shaped material.

### 8.2 Environment and preconditions

| Rule                 | Requirement                                                                                                                                                                                       |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Preferred target** | **Local Supabase stack** (`supabase start`); same preference as POC-A.                                                                                                                            |
| Alternative target   | A separate, dedicated development project explicitly approved for POC-B                                                                                                                           |
| Prohibited target    | The inspected project `eipzeawewoyxtkrxexps` for any Auth/Storage/Realtime write, unless separately classified disposable and explicitly approved                                                 |
| Credentials          | `VITE_SUPABASE_URL` + `VITE_SUPABASE_PUBLISHABLE_KEY` only                                                                                                                                        |
| Prohibited           | `service_role`, `sb_secret_*`, `sbp_*`, DB password, JWT secret                                                                                                                                   |
| **Schema exposure**  | `app` is **not** exposed to the Data API in this revision. B-08c's table route, B-15 and B-16 are **BLOCKED** until AP-14 is granted and the exposed-schema setting is verified to include `app`. |
| Delivery             | Ignored `.env.local` locally; CI variables later. Never committed.                                                                                                                                |
| Additions            | No dependency install without approval; reuse Vitest/jsdom and Node built-ins                                                                                                                     |
| Data                 | Synthetic users only; delete test users after the run                                                                                                                                             |
| Production           | Prohibited                                                                                                                                                                                        |

Current-state constraints that shape the tests:

- Google OAuth is disabled → no OAuth test path.
- Anonymous sign-ins disabled → anonymous behaviour is tested with the publishable key only, not `signInAnonymously`.
- No Storage buckets → Storage tests are readiness/error-path only.
- Realtime publication is empty → connection lifecycle only.
- No production URL → redirect tests use localhost and an explicit non-allow-listed origin to prove rejection.

**Schema exposure is an unapproved prerequisite, not an implementation detail.**

POC-A's fixtures live in `app`, but PostgREST serves only schemas listed in the project's exposed-schema setting. The inspected project exposes `public` and `graphql_public` only (§3.5), so `/rest/v1/profiles` is not served: a request without a profile header targets the default schema and returns `404` / `PGRST205` (no such table there), while `Accept-Profile: app` returns `406` / `PGRST106` (the schema is not exposed). Either way the RLS model is untested, and neither response is an authorisation result. Nothing in this report adds `app` to that list, and POC-A's `SET LOCAL ROLE` tests do not need it.

Exposing `app` is a configuration and architecture change with consequences beyond the POC:

- **The API surface grows from two empty platform schemas to the whole application schema.** Every table in `app` becomes remotely reachable, and both the OpenAPI description at `/rest/v1/` and the PostgREST schema cache change.
- **RLS and grants become the only boundary for remote callers.** A missing policy or an over-broad default privilege stops being a latent catalog finding and becomes an internet-reachable exposure.
- **Every future migration inherits that exposure.** A table added to `app` later is published the moment it is created, without a second review.
- **`app_private` must never be added alongside it.** If `app` is ever exposed, `app_private` stays out; exposing both would publish the helper and any future internal table.
- **It is not needed to prove the database model.** POC-A tests privileges and policies directly; exposure only adds an end-to-end transport check.

Until AP-14 is granted and the setting is verified, B-08c's table route, B-15 and B-16 are **blocked, not failed**. Record them as `BLOCKED — exposure not approved`. Do not report a `404`/`PGRST205` here as an authorisation result, do not move fixtures into `public` as a workaround, and do not treat the block as evidence about RLS.

### 8.3 Correction B — production bundle credential detection

#### Why naive search is invalid

The current source and tests legitimately contain the literals `sb_secret_` and `service_role`:

- `apps/web/src/lib/env.ts` defines `SECRET_KEY_PREFIX = 'sb_secret_'` and an error message containing "service-role".
- `apps/web/src/lib/env.test.ts` contains `sb_secret_<synthetic-secret-fixture-redacted>` and generated JWTs.
- `build.sourcemap: true` means those strings can also appear in `.map` files.

A naive `grep` therefore fails the build on correct code. The scan must detect **credential-shaped values**, not vocabulary.

#### Documented formats (the only shapes the scanner may claim to know)

Every detection rule below is anchored to a format Supabase actually documents. Anything beyond that is a heuristic and must be labelled as advisory, never as a validation.

| Family                    | Documented format                                                                                                                                | Documented by                             | Notes that constrain the detector                                                                                                                                                                                     |
| ------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ | ----------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Publishable key**       | `sb_publishable_<22-char-random>_<8-char-checksum>`; platform docs show `sb_publishable_...` and describe it as a short opaque string, not a JWT | API keys guide; self-hosted new-keys page | The **character class of the random segment is not documented**, and the platform page does not restate the lengths. Do not assert an alphabet, and do not treat a length mismatch as proof of validity or of a leak. |
| **Secret key**            | `sb_secret_<22-char-random>_<8-char-checksum>`; same prefix family, elevated privileges, bypasses RLS                                            | Same pages                                | Must never appear in a client bundle. Same alphabet caveat.                                                                                                                                                           |
| Legacy `anon` key         | JWT (`eyJ…`), payload carries `role: "anon"` and a project `ref`                                                                                 | API keys guide (legacy), JWT guides       | A JWT is 3 base64url segments; a 5-segment JWE is not a documented API key and is handled as unknown.                                                                                                                 |
| Legacy `service_role` key | JWT, payload carries `role: "service_role"`                                                                                                      | API keys guide (legacy)                   | Blocking.                                                                                                                                                                                                             |
| **Personal access token** | `sbp_…` for the Management API/CLI; **scoped** tokens start `sbp_fc`                                                                             | Personal access tokens guide              | Token length and alphabet are **not documented**. Block any `sbp_` value that is not a bare prefix or a known placeholder; do not require 40 hex characters, which was never documented.                              |
| Private keys, DSNs        | `-----BEGIN … PRIVATE KEY-----`; `postgres(ql)://user:pass@host`                                                                                 | Standard formats                          | Unchanged from the previous draft.                                                                                                                                                                                    |

The critical distinction stays the same, and is now expressed without length assumptions: `sb_publishable_` **must be accepted**, while `sb_secret_` and `sbp_` **must block**. A detector that blocks both `sb_` families is wrong; a detector that allows both is unsafe.

Two rules the previous draft got wrong:

1. It blocked `sb_secret_` only when followed by "32+ base64url characters". `sb_secret_<22>_<8>` is 31 characters of body, so a **correctly formatted, real secret key could slip through**. The blocking rule must be "anything after `sb_secret_` that is not a bare prefix or an allow-listed placeholder", with no length threshold.
2. It blocked `sbp_` only when followed by "40+ hex characters". That alphabet and length are undocumented, so the rule could both miss real tokens and invent matches. The blocking rule must be the prefix plus a non-placeholder body, with no length or alphabet requirement.

#### Detector design

Scan every file in `apps/web/dist` (`*.js`, `*.css`, `*.html`, `*.map`).

| Detector                       | Pattern / method                                                                                                                                                                                                                                                                                | Decision                                                  |
| ------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------- |
| **Publishable key**            | Anchored `sb_publishable_` + a body. **Structural** acceptance requires the full documented shape: `sb_publishable_` + `<random>` + `_` + `<checksum>`, both segments non-empty, no whitespace or quote characters inside. A bare or empty `sb_publishable_` is **not** a key and never passes. | **Allow** as a public credential; **Required** for wiring |
| Legacy `anon` JWT              | Three-segment JWT; decode payload; `role === "anon"` and `ref` equals the expected project ref                                                                                                                                                                                                  | **Allow**                                                 |
| Supabase secret key            | Anchored `sb_secret_` followed by **any** non-whitespace body that is not a bare prefix or an allow-listed placeholder. **No length threshold, no alphabet requirement.**                                                                                                                       | **Block**                                                 |
| Supabase personal access token | Anchored `sbp_` followed by any non-whitespace body that is not a bare prefix or an allow-listed placeholder; scoped tokens (`sbp_fc…`) are the documented common case. **No length or alphabet requirement.**                                                                                  | **Block**                                                 |
| Service-role JWT               | Three-segment JWT; payload decoded; `role === "service_role"`                                                                                                                                                                                                                                   | **Block**                                                 |
| Unknown JWT                    | Three-segment JWT whose `role` is neither `anon` nor `authenticated`, whose `ref` is not the expected project, or a 5-segment `eyJ` JWE                                                                                                                                                         | **Review**; block unless allow-listed                     |
| Private key material           | `-----BEGIN [A-Z ]*PRIVATE KEY-----` (covers RSA/EC/OPENSSH/PGP variants without table-breaking pipes)                                                                                                                                                                                          | **Block**                                                 |
| Database URL with credentials  | `postgres(ql)?://user:password@host` (non-placeholder)                                                                                                                                                                                                                                          | **Block**                                                 |
| Secret-bearing assignments     | `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_SECRET_KEY`, `DATABASE_URL`, `JWT_SECRET`, `PGPASSWORD` assigned a non-empty value                                                                                                                                                                       | **Block**                                                 |
| High-entropy blob              | 32+ chars, Shannon entropy ≥ 4.2, adjacent to key/secret/token/password — **advisory only**                                                                                                                                                                                                     | **Review**                                                |
| Expected public values         | Project URL **and** a structurally valid `sb_publishable_` key present in at least one JS chunk                                                                                                                                                                                                 | **Required** (proves wiring)                              |

Anchoring rules:

- The `sb_secret_` detector is anchored to that exact prefix and must **not** match `sb_publishable_`. Order matters: `sb_.*_` would confuse the two families. Test both explicitly (B-06).
- `sb_secret_` and `sbp_` blocking is **fail-closed by prefix family**: because Supabase does not document the body length or alphabet, the scanner cannot decide that a body is "too short to be real". The only exceptions are the bare prefix (`sb_secret_` alone) and literals on the explicit placeholder allow-list.
- **A prefix-only match never establishes that a publishable key is valid.** Validity requires all of: (a) the documented structural shape with both segments non-empty; (b) the value arriving through `VITE_SUPABASE_PUBLISHABLE_KEY`; (c) a live acceptance check against the intended project (B-08); and (d) the project URL and key belonging to the same project. Any one alone is insufficient, and (a) alone is a shape claim, not a validity claim.
- A structurally valid `sb_publishable_` value in a bundle is **expected**, not a finding. Whether that key actually works is established by B-08, not by the scanner.
- Because the random segment's alphabet is undocumented, the scanner must not report "invalid publishable key" merely because a value contains characters outside some assumed set. It reports **shape conforms / shape does not conform / live check passed / live check failed** as four separate facts.

The documented lengths (`22` + `8` for `sb_` keys) may be recorded as a **classification aid** — for example to distinguish a plausible key from a truncated one — but they must never be the reason a secret is allowed to pass. A `sb_secret_` body of any length blocks.

**Repository note (current guard coverage — verified at `8213eb8`):** `apps/web/src/lib/env.ts:97` rejects exactly two things: a value whose prefix is `sb_secret_`, and a JWT whose decoded `role` is `service_role`. It does **not** reject `sbp_` tokens, and it does **not** validate publishable-key _structure_. A bare `sb_publishable_`, a truncated `sb_publishable_<body>` with no checksum segment, and `sb_publishable_<synthetic-publishable-fixture-redacted><checksum>` with an empty random segment are all accepted by the guard today.

Consequences that bind B-06:

- Publishable-key _structural_ validation (FX-01 through FX-04, FX-17) is a **scanner** assertion in this revision. It is **not** a startup-guard assertion and must not be presented as one.
- `sbp_` blocking (FX-08 through FX-10) is likewise scanner-only.
- POC-B therefore proves that the **bundle scan** enforces the documented shapes. It does **not** prove that the application refuses a malformed publishable key at startup, because it does not.
- Closing that gap requires a source change to `apps/web/src/lib/env.ts` (structural validation of `sb_publishable_`, plus `sbp_` rejection). That change is outside this task's scope, is **not** applied, and must not be implied by a green B-06 result. It is recorded only as a follow-up recommendation.

Implementation notes:

- Use Node built-ins only (`fs`, `path`, `crypto`); JWT payload decode via `Buffer.from(segment, 'base64url')`.
- Do not rely on file names, because Vite hashes them.
- Exit non-zero on any **Block**; exit non-zero on unclassified **Review** unless allow-listed.
- Run the scan twice: once after a normal build, once after a clean rebuild, to catch stale artifacts.
- Scan source maps separately and label findings by file type. Source maps are themselves an information exposure; see F-09.
- Treat the publishable key as an **input to verify**, not a finding: assert it is present and matches the intended project. A publishable key from the _wrong_ project is a wiring defect worth flagging separately.

#### What "clean" means

A passing bundle:

- contains the project URL and a structurally valid `sb_publishable_` key (both public by design, and both required);
- may contain a legacy `anon` JWT whose `role` is `anon` and `ref` matches the project;
- contains no `sb_secret_` token of any body length (bare prefix and allow-listed placeholders excepted);
- contains no `sbp_` Management API token of any body length (scoped `sbp_fc…` included);
- contains no JWT whose decoded role is `service_role`;
- contains no PEM private key;
- contains no credentialed connection string;
- contains no non-empty assignment to a server-only secret variable.

#### Scanner limitations (must be stated in every scan report)

The scanner is a **shape-based guardrail**, not proof of absence. It cannot:

1. Detect a secret that does not match a known prefix or shape (e.g. a custom token, an obfuscated value, or a key split across chunks and reassembled at runtime).
2. Detect encoded, encrypted, compressed, or deliberately fragmented values. Base64-of-a-secret or a secret built from concatenated strings can evade regex scanning.
3. Reliably distinguish high-entropy non-secrets (content hashes, UUIDs, minified identifiers, font data) from real secrets. The entropy heuristic is advisory and produces both false positives and false negatives.
4. See runtime-only values fetched after page load, values in `localStorage`, network responses, third-party scripts, service workers, or WebAssembly.
5. Verify a key's scope, revocation status, expiry, or which project it belongs to — beyond the `ref`/URL comparison it can perform.
6. Cover non-JavaScript assets exhaustively, server-rendered output, or infrastructure configuration outside `apps/web/dist`.
7. Replace git-history secret scanning, provider-side secret scanning, or a real credential-rotation process.
8. Prove the publishable key is safe to use: a publishable key in the bundle is expected, but its safety depends on Auth settings, RLS, and API exposure, which the scanner does not evaluate.
9. Guarantee that a minifier has not altered a string boundary in a way that hides or fabricates a match.
10. Turn a structurally valid `sb_` value into a **working** key. Shape is not validity: only a live acceptance check against the intended project (B-08) plus matching project pairing establishes that, and Supabase does not document the random segment's alphabet, so no character-set rule can upgrade a shape match into proof.

Because of these limits, a clean scan is **necessary but not sufficient**. It must be paired with code review, RLS testing (POC-A), and provider-side monitoring.

### 8.4 False-positive handling procedure

1. **Reproduce** the exact match with file, byte offset, and surrounding 40 characters.
2. **Classify** the match as one of:
   - (a) guard/test literal that fails the credential shape (e.g. `sb_secret_` prefix constant, `sb_secret_<synthetic-secret-fixture-redacted>`);
   - (b) UI or documentation text (e.g. "service-role");
   - (c) build artifact (content hash, source-map path);
   - (d) real credential.
3. **Act**:
   - (a)–(c): add an allow-list entry containing the exact literal, file, detector, rationale, reviewer, and expiry date. Prefer tightening the detector over allow-listing.
   - (d): stop, rotate the credential, and treat as an incident.
4. **Never allow-list** a decoded JWT with `role: service_role`, any non-placeholder `sb_secret_` match (any body length), any non-placeholder `sbp_` token, any PEM block, or any credentialed connection string.
5. **Fail closed** when classification is uncertain.
6. **Review** every allow-list change in code review; expire entries after 90 days.

**Not false positives — do not “fix” these:**

- `sb_publishable_…` in the bundle is **expected** and must not be suppressed. Suppressing it would hide a missing wiring check.
- A legacy `anon` JWT with `role: "anon"` and the correct `ref` is **expected**.

A publishable key that belongs to a **different** project than `VITE_SUPABASE_URL` is a genuine defect: classify it as a wiring error, not a credential leak, and correct the environment configuration.

Known expected matches in this repository (to seed the allow-list):

| Literal                                         | Location                       | Reason                                                                                       |
| ----------------------------------------------- | ------------------------------ | -------------------------------------------------------------------------------------------- |
| `sb_secret_`                                    | `env.ts` constant, bundled     | **Bare prefix with no body** — the one `sb_secret_` case that is not a credential            |
| `sb_secret_<synthetic-secret-fixture-redacted>` | `env.test.ts`, source map only | Explicit **placeholder allow-list** entry; it is a test literal, not a key                   |
| `service-role`                                  | `env.ts` error string          | Hyphenated UI text; not a JWT role value                                                     |
| `sb_publishable_…` placeholder                  | tests                          | Documented placeholder; **fails the structural shape**, so it is not accepted as a valid key |

Note the change in reasoning: the previous draft allow-listed `sb_secret_<synthetic-secret-fixture-redacted>` because it was "too short to match". That is exactly the weak rule this revision removes — under the documented-format ceiling, a short body is still a body. It survives only as an explicit, reviewer-signed, 90-day placeholder entry, and the allow-list must assert the literal, its file, and the detector that matched.

#### Synthetic credential fixtures (test data only)

The scanner and the startup guard need both positive and negative cases. Every fixture below is **synthetic**: hand-written, never issued by Supabase, bound to no project, and named so that it cannot be mistaken for a real value. Tests must never substitute a real key, and must never run a fixture against a live project.

| Fixture | Synthetic value                                                                                                | Scanner verdict                                                                                                                 | What it pins down                                                          |
| ------- | -------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------- |
| FX-01   | `sb_publishable_<synthetic-publishable-fixture-redacted>`                                                      | **Accept** (structurally valid, required)                                                                                       | Documented `22`+`8` shape must not be rejected                             |
| FX-02   | `sb_publishable_`                                                                                              | **Reject as a key**                                                                                                             | A bare prefix is never a valid publishable key                             |
| FX-03   | `sb_publishable_<synthetic-publishable-fixture-redacted>`                                                      | **Reject as a key**                                                                                                             | Missing checksum segment                                                   |
| FX-04   | `sb_publishable_<synthetic-publishable-fixture-redacted>`                                                      | **Reject as a key**                                                                                                             | Empty random segment                                                       |
| FX-05   | `sb_secret_<synthetic-secret-fixture-redacted>`                                                                | **Block**                                                                                                                       | The documented secret-key shape is caught (the old 32+ rule missed it)     |
| FX-06   | `sb_secret_`                                                                                                   | **Allow** (bare prefix)                                                                                                         | The `env.ts` constant stays clean                                          |
| FX-07   | `sb_secret_<synthetic-secret-fixture-redacted>`                                                                | **Allow** only via placeholder allow-list entry                                                                                 | Short bodies are not silently tolerated; the entry is explicit             |
| FX-08   | `sbp_<synthetic-token-fixture-redacted>`                                                                       | **Block**                                                                                                                       | Documented scoped-token prefix                                             |
| FX-09   | `sbp_<synthetic-token-fixture-redacted>`                                                                       | **Block**                                                                                                                       | Legacy full-access PAT; no length/hex assumption                           |
| FX-10   | `sbp_`                                                                                                         | **Allow** (bare prefix)                                                                                                         | Prefix constant in a doc string is not a token                             |
| FX-11   | `eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.` + `eyJyb2xlIjoiYW5vbiIsInJlZiI6InN5bnRoZXRpY3JlZiJ9` + `.c3ludGhldGlj` | **Accept** (payload segment decodes to `{"role":"anon","ref":"syntheticref"}`, valid JSON; `role = anon`, `ref = syntheticref`) | Legacy anon JWT is public when `ref` matches the expected project ref      |
| FX-12   | Same header/payload shape with `{"role":"service_role","ref":"syntheticref"}`                                  | **Block**                                                                                                                       | Service-role JWT                                                           |
| FX-13   | JWT payload `{"role":"synthetic_unknown_role"}` (payload encoded, signature segment synthetic)                 | **Block** — scanner classifies the payload as `Review` (unknown role) and exits non-zero unless an allow-list entry exists      | Unknown roles fail closed: the verdict is a process exit status, not prose |
| FX-14   | Five `eyJ…` segments separated by dots                                                                         | **Block** — scanner classifies the shape as `Review` (undocumented JWE) and exits non-zero unless an allow-list entry exists    | JWE is not a documented API key; ambiguous shapes block by default         |
| FX-15   | `-----BEGIN RSA PRIVATE KEY-----` + synthetic base64 body                                                      | **Block**                                                                                                                       | PEM material                                                               |
| FX-16   | `postgresql://user:pass@db.example.test:5432/postgres`                                                         | **Block**                                                                                                                       | Credentialed DSN; non-routable `.test` host                                |
| FX-17   | `sb_publishable_…` (ellipsis placeholder)                                                                      | **Not a finding**, not accepted as a key                                                                                        | Documentation placeholder must not be promoted to "valid"                  |
| FX-18   | FX-01 paired with `VITE_SUPABASE_URL` for a different ref                                                      | **Wiring defect**, not a leak                                                                                                   | Valid-shaped key from the wrong project                                    |

The JWT fixtures decode to payloads only; they carry a synthetic signature segment and are not valid tokens for any project. Every JWT fixture's payload segment must decode to **valid JSON** — FX-11 and FX-12 are asserted by decoding and comparing the `role`/`ref` fields, never by substring match. FX-13 and FX-14 have one machine-checkable verdict (`Block`, non-zero exit) with `Review` as the classification that produces it, so neither is left as an advisory judgement call. The scanner tests assert the **verdict**, not the presence of a substring: a test that only checks `includes('sb_secret_')` is the exact weakness this table exists to prevent.

### 8.5 Test matrix

| ID   | Test                                                                                      | Method                                                                                                                                                                                                                                                                                                                                       | Expected / assertion                                                                                                                                                                                                                                                                                                                                                                                                                                                          | Failure criterion                                                                                                                                                                                                                                                                                 |
| ---- | ----------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| B-01 | Missing URL fails closed                                                                  | Render with URL unset                                                                                                                                                                                                                                                                                                                        | Startup error names `VITE_SUPABASE_URL`; no app render                                                                                                                                                                                                                                                                                                                                                                                                                        | Silent undefined                                                                                                                                                                                                                                                                                  |
| B-02 | Missing key fails closed                                                                  | Key unset                                                                                                                                                                                                                                                                                                                                    | Error names `VITE_SUPABASE_PUBLISHABLE_KEY`                                                                                                                                                                                                                                                                                                                                                                                                                                   | No error                                                                                                                                                                                                                                                                                          |
| B-03 | Malformed URL rejected                                                                    | `not-a-url`                                                                                                                                                                                                                                                                                                                                  | Absolute-URL error                                                                                                                                                                                                                                                                                                                                                                                                                                                            | Accepted                                                                                                                                                                                                                                                                                          |
| B-04 | Non-HTTP(S) rejected                                                                      | `javascript:alert(1)`                                                                                                                                                                                                                                                                                                                        | Protocol error                                                                                                                                                                                                                                                                                                                                                                                                                                                                | Accepted                                                                                                                                                                                                                                                                                          |
| B-05 | Embedded credentials rejected                                                             | `https://u:p@host`                                                                                                                                                                                                                                                                                                                           | Credential error                                                                                                                                                                                                                                                                                                                                                                                                                                                              | Accepted                                                                                                                                                                                                                                                                                          |
| B-06 | Key-family classification, documented shapes only                                         | Synthetic fixtures FX-01…FX-18 (§8.3). **Scanner** cases: FX-01, FX-02, FX-03, FX-04, FX-05, FX-07, FX-08, FX-09, FX-10, FX-11, FX-12, FX-13, FX-14, FX-15, FX-16, FX-17. **Startup-guard** cases are limited to what `env.ts` implements at `8213eb8`: FX-05 (`sb_secret_` prefix) and FX-12 (`service_role` JWT) rejected; FX-01 accepted. | Scanner: FX-01 accepted as structurally valid; FX-02/03/04/17 **not accepted as keys** (four separate shape facts); FX-05/08/09/12/15/16 `Block`; FX-06/07/10 allow-listed; FX-11 accepted only with `role = anon` and matching `ref`; FX-13/FX-14 `Block` unless allow-listed. Guard: FX-05 and FX-12 rejected; FX-01 accepted. **The guard is not expected to reject FX-02/03/04 or FX-08/09/10**: it does not validate publishable-key structure and does not know `sbp_`. | A prefix-only or malformed value is accepted by the **scanner**; a documented-format secret key or `sbp_` token survives the scanner; FX-01 is rejected by the scanner; a startup-guard result is claimed for a case the guard does not implement; or a real key is used anywhere in the fixtures |
| B-07 | Client initializes once                                                                   | Valid config                                                                                                                                                                                                                                                                                                                                 | Single cached instance; normalized URL                                                                                                                                                                                                                                                                                                                                                                                                                                        | Multiple clients                                                                                                                                                                                                                                                                                  |
| B-08 | Publishable key accepted by the API                                                       | `GET /auth/v1/health` with `apikey: <publishable>` only, no `Authorization` header, plus the negative and OpenAPI-root controls in §8.5.1. **B-08c's table route is BLOCKED** until AP-14 is granted.                                                                                                                                        | B-08a `200`, `application/json`, JSON object with `name: "GoTrue"` and a non-empty `version`; B-08b negative controls all `401`; B-08d `/rest/v1/` `401` (hosted) or `403` (self-hosted Envoy) as a recorded expectation.                                                                                                                                                                                                                                                     | Any non-`200` for the valid key on B-08a, a `200` for a B-08b control, `GET /rest/v1/` used as the success criterion, or B-08c reported as a result while `app` is unexposed                                                                                                                      |
| B-09 | Data API error handling                                                                   | Request a nonexistent relation                                                                                                                                                                                                                                                                                                               | Structured error (e.g. `PGRST205`); sanitized UI                                                                                                                                                                                                                                                                                                                                                                                                                              | Raw SQL/row data surfaced                                                                                                                                                                                                                                                                         |
| B-10 | Anonymous select behaviour                                                                | Publishable key only, no tables                                                                                                                                                                                                                                                                                                              | No data; no unexpected writes                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Any data returned                                                                                                                                                                                                                                                                                 |
| B-11 | Signup with confirmation                                                                  | `signUp` with synthetic email                                                                                                                                                                                                                                                                                                                | User created; no active session until confirmed                                                                                                                                                                                                                                                                                                                                                                                                                               | Session issued without confirmation                                                                                                                                                                                                                                                               |
| B-12 | Confirmation link origin                                                                  | Inspect email link                                                                                                                                                                                                                                                                                                                           | Points to Site URL / allow-listed origin; no arbitrary `redirect_to` honoured                                                                                                                                                                                                                                                                                                                                                                                                 | Link to attacker origin                                                                                                                                                                                                                                                                           |
| B-13 | Non-allow-listed redirect rejected                                                        | `redirect_to=https://evil.example`                                                                                                                                                                                                                                                                                                           | Falls back to Site URL                                                                                                                                                                                                                                                                                                                                                                                                                                                        | Redirect honoured                                                                                                                                                                                                                                                                                 |
| B-14 | Site URL / dev mismatch documented                                                        | Compare `:3000` vs `:5173`                                                                                                                                                                                                                                                                                                                   | Documented limitation; test runs on the matching port                                                                                                                                                                                                                                                                                                                                                                                                                         | Confirmation lands on dead origin                                                                                                                                                                                                                                                                 |
| B-15 | Authenticated read scoped — **BLOCKED unless AP-14** (needs `app` in the exposed schemas) | Sign in as A, query `app.profiles` through the Data API                                                                                                                                                                                                                                                                                      | Only A-visible rows                                                                                                                                                                                                                                                                                                                                                                                                                                                           | Extra rows, or the check reported as passed while `app` is unexposed                                                                                                                                                                                                                              |
| B-16 | Cross-user denial via API — **BLOCKED unless AP-14** (needs `app` in the exposed schemas) | A requests B's id through the Data API                                                                                                                                                                                                                                                                                                       | `[]` (or 403 for writes)                                                                                                                                                                                                                                                                                                                                                                                                                                                      | B's data returned, or the check reported as passed while `app` is unexposed                                                                                                                                                                                                                       |
| B-17 | Storage readiness (no buckets)                                                            | `storage.from('probe').list()`                                                                                                                                                                                                                                                                                                               | Clear "bucket not found" error; no crash                                                                                                                                                                                                                                                                                                                                                                                                                                      | Unhandled rejection                                                                                                                                                                                                                                                                               |
| B-18 | No storage writes                                                                         | Code inspection + runtime                                                                                                                                                                                                                                                                                                                    | No upload calls executed                                                                                                                                                                                                                                                                                                                                                                                                                                                      | Any upload                                                                                                                                                                                                                                                                                        |
| B-19 | Realtime connect/disconnect                                                               | `channel('probe').subscribe()` then `removeChannel`                                                                                                                                                                                                                                                                                          | Reaches `SUBSCRIBED`; clean teardown; no table events                                                                                                                                                                                                                                                                                                                                                                                                                         | Leaked socket or events                                                                                                                                                                                                                                                                           |
| B-20 | Network failure handling                                                                  | Abort/offline simulation                                                                                                                                                                                                                                                                                                                     | User-visible error, bounded retry, no unhandled rejection                                                                                                                                                                                                                                                                                                                                                                                                                     | Crash or retry storm                                                                                                                                                                                                                                                                              |
| B-21 | Bundle credential scan                                                                    | §8.3                                                                                                                                                                                                                                                                                                                                         | All detectors clean; expected public values present                                                                                                                                                                                                                                                                                                                                                                                                                           | Any block-level match                                                                                                                                                                                                                                                                             |
| B-22 | Source-map exposure decision                                                              | Inspect `dist`                                                                                                                                                                                                                                                                                                                               | Documented; maps not deployed if policy says no                                                                                                                                                                                                                                                                                                                                                                                                                               | Unreviewed maps shipped                                                                                                                                                                                                                                                                           |
| B-23 | Session lifecycle                                                                         | Sign in → reload → sign out                                                                                                                                                                                                                                                                                                                  | Session persists per SDK default; sign-out clears storage and caches                                                                                                                                                                                                                                                                                                                                                                                                          | Stale cross-user data                                                                                                                                                                                                                                                                             |
| B-24 | Header readiness                                                                          | Documented CSP target                                                                                                                                                                                                                                                                                                                        | `connect-src` limited to project + API; no `unsafe-eval`                                                                                                                                                                                                                                                                                                                                                                                                                      | Wildcard policy                                                                                                                                                                                                                                                                                   |

#### 8.5.1 B-08 in detail — how a publishable key is proved to work

The previous draft used `GET /rest/v1/` with the publishable key and accepted "200 (OpenAPI)". That criterion is wrong. Supabase documents that `/rest/v1/` (the Data API's OpenAPI root) **accepts only secret keys**: a publishable key gets `401` there, even though it works on table routes; the self-hosted guide states public keys get `403` on that root. A POC that required 200 from `/rest/v1/` would either fail a correct deployment or push the operator toward supplying a secret key — the exact credential POC-B must never use. The same documentation names the replacement: "To check that a publishable key works, call a table route or `/auth/v1/health` instead."

**B-08a — primary check: Auth health endpoint**

```
GET {VITE_SUPABASE_URL}/auth/v1/health
apikey: {VITE_SUPABASE_PUBLISHABLE_KEY}
(no Authorization header; no user session; no cookies)
```

Expected, precisely:

| Aspect  | Expected                                                                                                                                                                                                               |
| ------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Status  | `200`                                                                                                                                                                                                                  |
| Headers | `content-type: application/json`; a GoTrue version header (for example `x-gotrue-version`) may be present and is recorded if so                                                                                        |
| Body    | A JSON **object** with `name: "GoTrue"`, a non-empty `version` string (e.g. `v2.x.y`), and a `description` string. Field set may grow across releases; the three documented fields are asserted, extra fields ignored. |
| Meaning | The gateway accepted this key for this project. It does **not** prove RLS, grants, or that the key is authorised for data access.                                                                                      |

**B-08b — negative controls (same endpoint)**

| Control                                                              | Expected | Meaning if it differs                                                                  |
| -------------------------------------------------------------------- | -------- | -------------------------------------------------------------------------------------- |
| No `apikey` header                                                   | `401`    | A `200` means the endpoint is not authenticating the key                               |
| Empty `apikey` (`apikey: `)                                          | `401`    | A `200` means empty credentials are accepted                                           |
| Malformed key, e.g. `sb_publishable_` alone or one character changed | `401`    | A `200` means the gateway is not validating the key (record as a platform observation) |

The malformed-key control must use a **synthetic** fixture (FX-02 or a mutated FX-01). Never mutate, truncate, or re-send a real project key to test rejection.

**B-08c — table route: BLOCKED unless `app` is exposed and approved (AP-14)**

This sub-check, and the two API-level scoping tests that depend on it (B-15, B-16), cannot run against the inspected project's current configuration. The exposed schemas are `public` and `graphql_public` only (§3.5), so `app.profiles` is not served by PostgREST: the response is `404` / `PGRST205` for a request without a profile header and `406` / `PGRST106` with `Accept-Profile: app`, regardless of the RLS model. POC-A's `SET LOCAL ROLE` tests do not require exposure and are unaffected.

Adding `app` to the exposed-schema list is a **separate configuration change that requires explicit owner approval (AP-14)**. It is not applied here, is not implied by AP-06 or AP-07, and must not be bundled into either. Until it is approved and verified, record this sub-check as `BLOCKED — exposure not approved`: not a pass, not a failure, and not evidence about RLS. Do not substitute `public`, do not move fixtures into `public`, and do not report a `404` recorded here as an authorisation result.

If AP-14 is ever granted, the call and expectations are:

```
GET {VITE_SUPABASE_URL}/rest/v1/profiles?select=id&limit=1
apikey: {VITE_SUPABASE_PUBLISHABLE_KEY}          # unauthenticated
```

| Caller                                                                 | Expected                                                                                                                                                                                                       |
| ---------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Unauthenticated (publishable key only)                                 | With POC-A's design (`anon` holds no grant): `401` with `{"code":"42501","message":"permission denied for table profiles",…}`. If `anon` were granted, `200` with `[]` and a `content-range` header.           |
| Authenticated as user A (A's session JWT in `Authorization: Bearer …`) | `200` with exactly A's row(s) and a `content-range` header; never B's rows                                                                                                                                     |
| Schema `app` not exposed (`Accept-Profile: app` sent)                  | `406` with `PGRST106` — an exposure problem, **not** an authorisation result and not evidence about RLS. This is the discriminating response (M-2): PostgREST validates the profile before resolving any table |
| Table missing from an **already exposed** schema                       | `404` with `PGRST205` — non-discriminating, because an unexposed schema can look identical; never used to infer exposure                                                                                       |

**B-08d — documented negative control: the OpenAPI root**

```
GET {VITE_SUPABASE_URL}/rest/v1/
apikey: {VITE_SUPABASE_PUBLISHABLE_KEY}
```

Expected `401` on the hosted platform and `403` behind the self-hosted Envoy gateway, per Supabase's own documentation. This result is **recorded as expected** and is neither a pass nor a failure criterion. A `200` here would be surprising and worth reporting, but it still would not authorise sending a secret key.

Failure criteria specific to B-08:

1. The valid publishable key does not get `200` from `/auth/v1/health`.
2. Any negative control returns `200`.
3. `GET /rest/v1/` is used to decide success or failure.
4. A secret key, `service_role` JWT, or PAT is used "just to make the OpenAPI root work".
5. The health check is reported as proof of RLS enforcement; it is only proof that the key is accepted.

### 8.6 Expected results and failure criteria

Pass requires B-01…B-21 and B-23 to pass, with B-14, B-22, and B-24 documented. B-08c's table route, B-15 and B-16 are exempt only while AP-14 is ungranted and must be recorded as `BLOCKED`; a run that reports them as passed without `app` in the exposed schemas is misreported. The POC fails if:

- any configuration error renders the app instead of failing closed;
- any **secret-shaped** credential (`sb_secret_` of any body length, any `sbp_` token, `service_role` JWT, PEM key, credentialed DSN, server-only secret assignment) reaches the bundle;
- a publishable key is accepted on a **prefix-only** or otherwise structurally invalid match, or a documented-format publishable key is rejected purely because of an assumed length or alphabet;
- a documented-format secret key (for example `sb_secret_<22>_<8>`) is missed by the scanner because it is shorter than an assumed threshold;
- the **publishable key is absent**, or belongs to a different project than `VITE_SUPABASE_URL` (expected public value, but must be the right one);
- a non-allow-listed redirect is honoured;
- RLS does not filter Data API responses;
- an unhandled rejection or retry storm occurs on network failure;
- a test writes to the inspected project without approval;
- a B-06 result claims startup-guard rejection of FX-02/03/04 or of `sbp_` tokens, which `env.ts` does not implement (structural validation is a scanner assertion only);
- a blocked exposure-dependent test (B-08c table route, B-15, B-16) is reported as passed;
- evidence contains a secret or real user data.

### 8.7 Evidence

Record: test ID, build hash, bundle hash, detector output, request/response pairs with tokens redacted, screenshots of error states, and the exact environment values **names** only. Never store the key itself in evidence.

---

## 9. Outstanding Verification Gaps

### G-01 Automatic RLS

Three read-only-first routes, in order of preference:

1. **Dashboard**: Project Settings → API (or Authentication → Policies, depending on dashboard version) → locate "Automatic RLS". Record the exact path and value.
2. **Management API**: read the project configuration with a scoped, owner-held token in a secure store. Do not paste the token into this repository or chat.
3. **Catalog**: inspect `pg_event_trigger` for a platform RLS-enforcement trigger, and confirm behaviour in an isolated project by creating one throwaway table. **Never** create that table in the inspected project.

`pg_event_trigger` presence is supporting evidence only.

### G-02 Automatic API grants

1. Read the Dashboard setting if present.
2. Inspect `pg_default_acl` for the roles that create objects (`postgres`, `supabase_admin`, and any dedicated owner role).
3. Remember: absence of an entry falls back to PostgreSQL defaults, which include `EXECUTE` to `PUBLIC` on functions.

### G-03 Database inventory

Requires an owner-approved read-only SQL session (POC-A A0) or an owner-run export of the Appendix A queries. Focus on schemas outside `public`, since only `public` was reported as empty.

### G-04 Storage model

Deferred until the first bucket is designed. The POC validates only error handling.

### G-05 Realtime policies

Deferred until channels or published tables exist.

### G-06 Site URL alignment

Decide one of:

- run the dev server on `http://localhost:3000` for the POC (no repository change), or
- update Site URL to `http://localhost:5173` (configuration change, owner approval), or
- add explicit redirect URLs for both (configuration change).

### G-07 Production origin

No production URL exists. Before deployment: HTTPS URL, explicit preview origins, and removal of localhost entries.

### G-08 Baseline availability

Add the canonical Revision 3.1 document or a linkable, versioned summary so compliance can be audited.

### G-09 Environment classification

Confirm whether `eipzeawewoyxtkrxexps` is development, staging, or production. This determines whether POC-B may create test users there.

### G-10 Email delivery

Confirm how confirmation emails are delivered (built-in SMTP vs custom). For deterministic tests, prefer the local stack's test inbox.

### G-11 Key lifecycle

Define who can create, read, rotate, and revoke publishable keys, and the emergency revocation procedure.

### G-12 Exposed schemas

Decide whether `graphql_public` should remain exposed. It is empty today; the decision is about future surface.

This gap also carries the `app` question. `app` is **not** exposed, and adding it is a separate decision (AP-14) that this report does not take. Until that decision is recorded, every Data API check that targets an `app` table is blocked rather than failing, and the exposed surface stays at two empty platform schemas.

---

## 10. Recommended Next Steps

Ordered; none is executed by this task.

1. **Approve this report** and its evidence classification.
2. **Resolve G-01/G-02** through one of the read-only routes; record the exact setting values.
3. **Correct documentation drift** (D-01…D-04) in a separate docs change.
4. **Add the canonical baseline** (G-08).
5. **Decide Site URL strategy** (G-06) before POC-B, and confirm environment classification (G-09).
6. **Approve and provision the POC-A environment** — the local Supabase stack only. The hosted/disposable-project alternative is withdrawn; a hosted target would first need its own reviewed provisioning and identity-verification design, because §7.2.1 Check 2 cannot be satisfied for it. Provisioning follows §7.2.2: a scratch CLI project outside the repository, PostgreSQL 17, an isolated network with loopback-only bindings, and a dedicated client container over TCP. Then run the A0 inspection.
7. **Execute POC-A**; publish results; fix only fixture-level issues.
8. **Provision a test publishable key** through an approved channel; execute POC-B.
9. **Add the bundle scan** (§8.3) and, when CI is authorized, run it on every build.
10. **Only then** authorize the first migration, with grants and RLS in the same change per ADR-0001.

---

## 11. Required Approvals Before Execution

| #     | Approval                                                                                                                                                                   | Why                                                                     |
| ----- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| AP-01 | Accept this consolidated report                                                                                                                                            | Baseline for the next phase                                             |
| AP-02 | Read-only inspection method for G-01/G-02/G-03                                                                                                                             | Currently blocked                                                       |
| AP-03 | Environment classification of `eipzeawewoyxtkrxexps`                                                                                                                       | POC safety                                                              |
| AP-04 | POC-A environment: local Supabase stack (CLI + Docker). Hosted/disposable-project alternative **withdrawn**                                                                | Enables POC-A                                                           |
| AP-05 | POC-A execution and local fixture creation                                                                                                                                 | Enables A0–A2                                                           |
| AP-06 | Test publishable key provisioning through an approved channel                                                                                                              | Enables POC-B                                                           |
| AP-07 | POC-B execution and synthetic test-user creation                                                                                                                           | Enables B-10…B-16                                                       |
| AP-08 | Site URL / redirect decision                                                                                                                                               | Avoids confirmation-link failure                                        |
| AP-09 | Documentation corrections (D-01…D-04) and baseline addition                                                                                                                | Removes drift                                                           |
| AP-10 | Source-map policy for deployment (F-09)                                                                                                                                    | Bundle exposure                                                         |
| AP-11 | Key rotation/revocation ownership (F-12)                                                                                                                                   | Incident readiness                                                      |
| AP-12 | Future CI security gate (F-11)                                                                                                                                             | Continuous assurance                                                    |
| AP-13 | Exposed-schema decision for `graphql_public` (F-06)                                                                                                                        | Surface reduction                                                       |
| AP-14 | Expose the `app` schema to the Data API — required only for B-08c's table route, B-15 and B-16                                                                             | Unblocks the API-level scoping tests; widens the remote surface         |
| AP-15 | Accept the POC-A local provisioning blueprint: scratch project directory, PostgreSQL 17, isolated network with loopback-only bindings, dedicated client container over TCP | Fixes the operational decisions `supabase start` needs before execution |
| AP-16 | Custody of the single generated `poc_runner` password (temporary `PGPASSFILE`, never recorded)                                                                             | Confines the only new credential                                        |

### 11.1 Approval boundaries (explicit)

These boundaries are part of the specification, not commentary:

1. **AP-09 is documentary only.** Approval to correct documentation, add the baseline, or edit `supabase/README.md` does **not** authorize POC-A, POC-B, SQL execution, fixture creation, key use, or any Supabase change. Documentation approval and test-execution approval are separate decisions.
2. **AP-04 is provisioning only.** Agreeing to install the CLI and Docker does **not** authorize running tests. Execution requires AP-05 (POC-A) or AP-07 (POC-B). AP-04 covers the local stack only; no hosted or disposable project is an approved POC-A target in this revision.
3. **AP-03 is classification only.** Naming `eipzeawewoyxtkrxexps` as development, staging, or production does not make it a POC target. This revision provides no route by which it becomes one: the hosted/disposable alternative is withdrawn, so no classification plus approval combination authorizes fixtures or test users there.
4. **AP-02 is read-only.** It authorizes inspection (`SELECT`, Dashboard reads, scoped Management API reads) only. It does not authorize DDL, `SET ROLE`, fixtures, or any write.
5. **AP-06 is key provisioning only.** Supplying a publishable key does not authorize test-user creation; that is AP-07.
6. **AP-08, AP-13 and AP-14 change configuration** (Auth Site URL/redirects; exposed schemas). They are independent of POC execution and must not be bundled into it.
7. **No approval in this table authorizes writing to `eipzeawewoyxtkrxexps`.** Even with AP-05/AP-07, the only supported POC-A target is the local stack. The inspected project is prohibited without exception, because the withdrawn hosted route was the only mechanism that could ever have named another target.
8. **POC-A and POC-B remain unexecuted in this task.** Nothing above has been granted by writing this report.
9. **AP-14 is an exposure decision, not a test approval.** Granting it adds `app` to the project's exposed schemas — a change to the remote API surface that persists beyond the POC — and unblocks only B-08c's table route, B-15 and B-16. It does not authorize POC-A writes, and it must never be extended to `app_private`.
10. **AP-15 is a provisioning blueprint, not an execution approval.** Accepting the scratch-directory, PostgreSQL 17, network and transport decisions does not authorize `supabase init`, `supabase start`, container creation or any SQL. Execution still requires AP-05, and nothing in this revision provisions the environment.
11. **AP-16 is credential custody only.** It authorizes generating one local fixture password into a temporary `PGPASSFILE`. It does not authorize using any hosted key, and the password must never appear in evidence, a commit or a chat message.

---

## 12. Files Created or Modified

| Path                                                      | Change                                                                             |
| --------------------------------------------------------- | ---------------------------------------------------------------------------------- |
| `docs/reports/supabase-inspection-and-poc-preparation.md` | **Created**, then **corrected in place** (correction passes 2, 3, 4, 5, 6 and 6.1) |

No existing application source, configuration, migration, workflow, or documentation file was modified. The `docs/reports/` directory was created because it did not exist. Correction passes 2 to 6.1 edited the same file only: no other file was created, renamed, or deleted.

### 12.1 Proposed follow-up documentation (not applied)

| Proposed path                                          | Purpose                                          |
| ------------------------------------------------------ | ------------------------------------------------ |
| `docs/reports/supabase-inspection-verification-log.md` | Capture the G-01/G-02/G-03 verification evidence |
| `docs/poc/poc-a-database-security-results.md`          | POC-A execution results                          |
| `docs/poc/poc-b-client-integration-results.md`         | POC-B execution results                          |
| `docs/architecture/baseline-3.1-compliance.md`         | Audited baseline mapping                         |
| `supabase/README.md` (edit)                            | Remove the stale "No Supabase project" claim     |

---

## 13. No-Change Confirmation

- **Supabase configuration was not modified.**
- **No database objects, schemas, tables, roles, functions, triggers, or policies were created, modified, or deleted.**
- **No migrations were created or executed.**
- **No Storage buckets were created or changed.**
- **No Authentication settings or providers were changed** (Google OAuth remains disabled; anonymous sign-ins remain disabled).
- **No Realtime publication was changed.**
- **No Cloudflare configuration was modified.**
- **No GitHub settings, secrets, variables, or workflows were created or modified.**
- **No credentials or secrets were requested, revealed, or used.**
- **No dependencies or CLI tools were installed.**
- **No repository commit or push occurred.**
- **POC-A and POC-B remain PREPARED — NOT EXECUTED.** POC-A was prepared but not executed; POC-B was prepared but not executed.
- **This correction pass modified only `docs/reports/supabase-inspection-and-poc-preparation.md`.** No other file, database, or service was touched.

Correction pass 2 additionally confirms, for the avoidance of doubt:

- **No database connection was opened**, local or remote, including to the inspected project.
- **No SQL was executed**, including the read-only catalog queries in §7.4 and Appendix A, the `pg_control_system()` identity query, and the fixture DDL.
- **No database tests were executed**, and no `SET ROLE`, `SET LOCAL ROLE`, claim injection, or `BEGIN … ROLLBACK` probe was run.
- **No roles, users, schemas, tables, functions, triggers, policies, sequences, or default privileges were created, altered, or dropped**, locally or remotely.
- **No fixtures or synthetic users were created.** The fixture blueprint and the FX-01…FX-18 credential fixtures remain unexecuted specifications written in this report only.
- **No CLI and no Docker runtime were installed, started, or invoked**; `supabase start`/`stop`, `psql`, and image pulls were not run.
- **No Supabase configuration was read or changed** through the Dashboard, the Management API, or the CLI.
- **No credential or key was requested, generated, revealed, or used**, and no real project key appears in this report or its fixtures.
- **No network request was made to the inspected project** during this pass; the POC-B HTTP expectations are documented specifications, not recorded results.
- **No Git commit and no push** were performed.

Correction pass 3 (review corrections H-1…L-4) additionally confirms:

- **No SQL was executed** while applying these corrections. Every modified SQL block in §7.4, §7.5 and §7.7 was reviewed statically; none was run, parsed by a server, or validated against a database.
- **No database connection was opened**, and the new ownership and undeclared-table queries remain unexecuted specifications.
- **No schema exposure was changed.** `app` was **not** added to the project's exposed schemas; §8.2, §8.5.1 and AP-14 document it as an unapproved prerequisite only.
- **No application source, test, or configuration file was modified.** The startup-guard gap in H-1 is documented, not fixed.
- **No hosted POC-A target was created or proposed.** The hosted alternative is withdrawn.
- **No credential or key was created, requested, or sent anywhere.** The FX-11 payload was re-encoded locally from its literal JSON text and verified by local decoding.
- **The only file modified in this pass is `docs/reports/supabase-inspection-and-poc-preparation.md`.**

Correction pass 4 (security review of `app.current_actor_id()`) additionally confirms:

- **No SQL was executed while applying these corrections.** The rewritten helper, the new A0-11 query, and every touched block were inspected statically only; nothing was run, parsed by a server, or validated against a database.
- **No function was created, replaced, or dropped** locally or in the inspected project, and no `proconfig`, ACL, membership, `search_path`, or default privilege was changed anywhere.
- **No `SET ROLE` or `SET LOCAL ROLE` was executed, no claim was injected, and no teardown step was run.** The runner-authority revocation in §7.10 step 6 is a documented requirement, not an observed result.
- **No application source, test, or configuration file was modified.** The helper exists only as a blueprint in this report.
- **The only file modified in this pass is `docs/reports/supabase-inspection-and-poc-preparation.md`.**

Correction pass 5 (local execution readiness) additionally confirms:

- **No SQL was executed while applying these corrections.** The corrected A0-11 predicate, the harness-rule queries, the teardown statements and every touched block were inspected statically only; nothing was run, parsed by a server, or validated against a database.
- **No environment was provisioned.** No scratch directory, `supabase/config.jsonc` (or `config.json`/`config.toml`), Docker network, container, named volume or PostgreSQL cluster was created, started or configured; `supabase init`, `supabase start`, `docker network create`, `docker run` and `supabase stop` were not run.
- **No Docker or Supabase CLI installation or startup occurred**, and the Docker daemon was not started. Host inspection was limited to read-only version, context, port and disk queries.
- **No database connection was opened** — local, container-to-container, or hosted — and no `psql` client was installed or invoked.
- **No credential was requested, generated or created.** The `poc_runner` password described in §7.2.2 E exists only as a documented procedure; no `PGPASSFILE` was written, and no process or password was started for one.
- **No schema exposure was changed** locally or remotely. `app` remains unexposed; AP-14 remains a separate, unapproved decision (§8.2, §11).
- **No application source, test, configuration or migration file was modified**, and no `supabase/` file was created.
- **The only file modified in this pass is `docs/reports/supabase-inspection-and-poc-preparation.md`.**

Correction pass 6 (remediation of the independent technical validation) additionally confirms:

- **No SQL was executed while applying these corrections.** Every rewritten teardown transaction, the harness-rule queries and the touched catalog blocks were inspected statically only; none was run, parsed by a server, or validated against a database.
- **No environment was provisioned.** No scratch directory, `supabase/config.jsonc`, Docker network, named volume, container or PostgreSQL cluster was created; `supabase init`, `supabase start`, `supabase stop`, `docker network create`, `docker run` and `docker volume create` were not run.
- **No CLI was installed or upgraded.** The pinned version `3.4.0` is a documented decision, not an installed tool; the host still has no `supabase` binary.
- **No credential was generated.** No `PGPASSFILE`, named volume, `poc_runner` password or `PGPASSWORD` was created; §7.2.2 E is a procedure only.
- **No image was pulled or removed**, and no Docker operation of any kind was performed; the acceptance of image residue in §7.10 is a documented expectation, not an observation.
- **No schema exposure changed** anywhere. `app` and `app_private` remain unexposed; AP-14 remains separate and unapproved.
- **No application source, test, configuration or migration file was modified**, and no `supabase/` file was created or changed.
- **The only file modified in this pass is `docs/reports/supabase-inspection-and-poc-preparation.md`.**

Correction pass 6.1 (`edge_runtime.enabled` documentation reconciliation) additionally confirms:

- **No Supabase CLI command was executed** — not `--version`, `init`, `start`, `stop`, `status`, `config convert`, or any help output. The pinned `3.4.0` remains a documented decision; nothing was installed, upgraded, or invoked.
- **No Docker operation occurred**: the daemon was not started, and no `docker run`, `network create`, `volume create`, `pull`, `port` or `ps` was run. No container, network, named volume or scratch directory was created.
- **No database connection or SQL execution occurred**, local or hosted. The change is configuration documentation only.
- **No hosted Supabase access occurred** — no Dashboard, Management API, CLI login or project endpoint was contacted.
- **No credential, password, key or `PGPASSFILE` was generated, requested, revealed or used.**
- **No commit, push, deployment or branch change occurred**, and no `supabase/` file was read, created or modified.
- **The evidence in this pass is reading, not observation**: the current config reference, the `v3.4.0` `edge_runtime` schema module, its `init` template, and its published config JSON Schema. None of it is a live result, and no setting is claimed to have been tested against a running stack.

Repository HEAD remains `8213eb8c43170d8501d25cbf4c1753461505dafa`, with the report as the only new untracked file.

---

## Appendix A — Consolidated Read-Only Query Reference

Order of execution: A0-1 → A0-2 → A0-3 → A0-4 → A0-5 → A0-6 → A0-7 → A0-8 → A0-9 → A0-10 → A0-11. All are `SELECT`-only.

1. Role attributes — §7.4 A0-1.
2. Schema privileges (primary) — §7.4 A0-2; raw ACL second query.
3. Table privileges, effective and explicit — §7.4 A0-3.
4. Sequence privileges — §7.4 A0-4.
5. Function execution and `PUBLIC` defaults — §7.4 A0-5.
6. Default privileges and grantor mapping — §7.4 A0-6.
7. RLS status, ownership, `FORCE` — §7.4 A0-7.
8. Policies — §7.4 A0-8.
9. Ownership, triggers, event triggers — §7.4 A0-9.
10. Intended-table inventory cross-check (declared vs existing, undeclared inside `app`/`app_private`, unexpected exposure in `public`/`graphql_public`) — §7.4 A0-10.
11. `SECURITY DEFINER` hardening inventory (owner, `proconfig`, pinned empty `search_path`, client execution) — §7.4 A0-11.
12. Realtime publications — `select pubname, puballtables from pg_publication;` and `select * from pg_publication_tables;`.
13. Storage bucket metadata (no object listing) — `select id, name, public, file_size_limit, allowed_mime_types, created_at from storage.buckets;`.

14. Target identity — provisioning record (`system_identifier`, transport, port/socket, database name) from a bootstrap administrator session, re-read before each Class W step — §7.2.1 Check 2.
15. Connection target — client DSN plus `current_database()`, `current_user`, `session_user`, `inet_server_addr()`, `inet_server_port()`, `unix_socket_directories`, `port`, `application_name`, `pg_backend_pid()` — §7.2.1 Check 1.
16. Assertion-scope guard and class/membership evidence — §7.4 scope guard and A0-1.
17. Local exposure preflight — configured `api.schemas` from `supabase/config.jsonc`, effective `PGRST_DB_SCHEMAS`, and the discriminating `Accept-Profile: app` → `406`/`PGRST106` request (§7.2.2 G). Class **R**; any outcome other than `PGRST106` with a list omitting `app` aborts.
18. Local privilege preflight — `has_function_privilege('app_owner','auth.uid()','EXECUTE')` and `has_schema_privilege('app_owner','auth','USAGE')` (§7.6 rule 2). Class **R**; `false` aborts.
19. Local host preflight — port conflict check (54320–54329, 8083), loopback-binding verification, `docker info --format '{{.MemTotal}}'` ≥ 7 GiB, and the only-stack inventory (§7.2.2 A, F). Host shell, Class **R**.
20. Local toolchain and repository-isolation preflight — `supabase --version` = `3.4.0`; `supabase/` contains only `README.md`; `git status --porcelain --untracked-files=all -- supabase/` empty (§7.2.2 B). Host shell, Class **R**; any difference aborts before `init`.

These queries are read-only. None is executed by this task. Queries 1–13 and 16–20 are Class **R**; query 14 is Class **R** when read through the bootstrap session but is a required gate for every Class **W** step. None of queries 17–20 is a SQL query: they are host- and container-level reads, recorded here because they gate the same run.

Every application pass/fail assertion above is scoped to `app`/`app_private`; results from `public`, `graphql_public`, `auth`, `storage`, `realtime`, `extensions`, `pg_catalog` and `information_schema` are recorded as `PLATFORM` context and cannot fail the application model.

## Appendix B — Evidence Index

| Source                       | Artifact                                                                                      | Class            |
| ---------------------------- | --------------------------------------------------------------------------------------------- | ---------------- |
| Owner Dashboard report       | Auth, Storage, Realtime, Data API tables in §3                                                | EV-OWNER         |
| Repository at `8213eb8`      | `vite.config.ts`, `env.ts`, `env.test.ts`, `.gitignore`, `supabase/`, `docs/`                 | EV-REPO          |
| Prior unauthenticated probes | DNS, TLS, `/storage/v1/version`, `/auth/v1/*`, `/rest/v1/`, `/realtime/v1/`, `/functions/v1/` | EV-PROBE         |
| This report                  | Corrections A/B/C, POC specifications, gap register                                           | Preparation only |

---

## Final Status

**Recommendation: READY WITH EXPLICIT PRE-FLIGHT CONDITIONS.** The exit review's single execution blocker (EB-1) and its three consistency corrections are closed in this revision: the generated fixture password is now bound to `poc_runner` by an executable, stdin-only assignment (§7.2.2 E steps 1–2), the `\password` instruction is withdrawn in favour of that sequence (§7.5), the `supabase start` example carries `--workdir` (§7.2.2 A), and the A1-1 fixture block is one explicit transaction (§7.5). The pre-flight is §7.9 criteria 1–34 plus the local preflights of §7.2.2 A, B, F, G and §7.6 rule 2, each recorded as passing before any Class W step. Nothing in this revision has been executed, no environment exists, and every approval gate in §11 remains ungranted.

POC-A: PREPARED — NOT EXECUTED

POC-B: PREPARED — NOT EXECUTED

---

_End of report. Preparation only; execution requires the approvals in §11._
