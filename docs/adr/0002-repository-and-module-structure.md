# ADR-0002 — Repository and Module Structure

- **Status:** Accepted
- **Date:** 2026-12-01
- **Scope:** Repository layout, application boundaries, and build tooling.

## Context

Two first-party clients (web and Android) share one backend and one API contract. The project must
start quickly, stay understandable for a small team, and scale without early distributed-system
cost. The approved baseline mandates a **modular monolith** with no microservices, BFF, or API
gateway.

## Decision

1. **Single monorepo.** One repository contains both clients, backend assets, contracts, and docs.
   Version skew between a client and its contract becomes a review problem, not a deployment
   problem.
2. **Application separation by directory, not by pipeline.** `apps/web` and `apps/android` are
   independent build units inside one repository. They share contracts and documentation only; they
   do not share runtime code.
3. **Web is an npm workspace.** The root `package.json` is a private workspace root that owns
   formatting and orchestration. The web application owns its own ESLint, TypeScript, Vite, and test
   configuration. No monorepo build tool is introduced until build times justify one.
4. **Android is a standalone Gradle build.** `apps/android` contains its own Gradle wrapper and
   version catalog, so it builds without any Node.js tooling. A single `:app` module is used for the
   foundation; packages are organized by Clean Architecture layer so that Gradle module extraction
   is mechanical later.
5. **Server-side assets live under `supabase/`.** Migrations, local configuration, and Edge
   Functions are versioned next to the clients they serve.
6. **Contracts are language-neutral.** `contracts/` holds OpenAPI and JSON Schema documents. Neither
   client generates code from them yet; generation is added only when a concrete contract exists.
7. **Documentation is versioned.** ADRs and standards live in `docs/` and change with the code.
8. **CI is added when there is something to verify.** GitHub Actions workflows are deliberately
   deferred; no `.github/workflows` file exists in this step.

## Consequences

- One clone, one review workflow, one history for the whole product.
- Web and Android toolchains remain independent; a Node.js incident cannot block an Android build.
- The backend is not abstracted behind a custom gateway, so clients use Supabase SDKs and the
  contract directly.
- If a client must be split into its own repository later, the directory boundary makes that a
  mechanical move.

## Rejected alternatives

| Alternative                                | Reason rejected                                             |
| ------------------------------------------ | ----------------------------------------------------------- |
| Microservices per domain                   | Premature operational cost; violates the approved baseline. |
| Backend-for-Frontend or custom API gateway | Adds a hop and a service to operate with no current need.   |
| Nx/Turborepo now                           | Extra abstraction and cache configuration for two apps.     |
| Multi-module Android from day one          | Slower builds and more ceremony before domain code exists.  |
| Separate repositories per client           | Contract drift and duplicated documentation.                |
