# Engineering Standards

These standards apply to every change in the repository. They are deliberately short; add a rule
only when it prevents a real class of defect.

## 1. Language and naming

| Area              | Convention                                                                     |
| ----------------- | ------------------------------------------------------------------------------ |
| Directories       | `kebab-case` for web folders, `snake_case` never used for source folders.      |
| React components  | `PascalCase.tsx`, one component per file, named export.                        |
| React hooks       | `useCamelCase.ts`, colocated with the feature that owns them.                  |
| TypeScript files  | `camelCase.ts` for modules, `PascalCase.ts` only for component files.          |
| Kotlin classes    | `PascalCase`; interfaces describe capability (`GetFoundationSnapshotUseCase`). |
| Kotlin packages   | lowercase, aligned with directory names.                                       |
| Compose functions | `PascalCase`, stateless, `Modifier` parameter first optional parameter.        |
| Tests             | `*.test.ts(x)` for web, `*Test.kt` for Android.                                |
| Constants         | `SCREAMING_SNAKE_CASE` only for true compile-time constants.                   |

User-facing copy is sentence case, written in the product language, and stored in the platform's
resource system (React copy modules, Android `strings.xml`). No lorem ipsum in shipped code.

## 2. Web conventions

- **Strict TypeScript.** `strict`, `noUncheckedIndexedAccess`, `exactOptionalPropertyTypes`,
  `noImplicitOverride`, `noUnusedLocals`, and `noUnusedParameters` are enabled. Do not weaken them
  per file; fix the type instead.
- **No `any` in application code.** Use `unknown` at boundaries and narrow explicitly. ESLint
  rejects the explicit `any` type.
- **Module boundaries.** `components` do not import from `pages` or `features`; `lib` is pure
  TypeScript with no React imports.
- **State.** Keep state as local as possible. Shared server state will be introduced with a single
  approved data-fetching approach, not ad hoc.
- **Styling.** Tailwind CSS utility classes with design tokens declared in `src/index.css`. No
  inline styles except for values that cannot be expressed as utilities.
- **Imports.** Use the `@/` alias for cross-directory imports; relative imports are acceptable
  inside one feature.

## 3. Android conventions

- **Layers.** `presentation → domain`, `data → domain`. `domain` contains pure Kotlin only.
- **MVVM.** Each screen has one `ViewModel` exposing one immutable `UiState` through `StateFlow`.
  Composables never call repositories directly.
- **Compose.** Prefer stateless composables plus a thin route-level function that obtains the
  `ViewModel`. Provide `@Preview` for visual states that matter.
- **Kotlin.** Official code style, explicit visibility for non-public declarations, no wildcard imports.
- **Strings.** All user-facing strings in `res/values/strings.xml`.
- **Dependencies.** Declared in `gradle/libs.versions.toml`; modules reference catalog aliases only.

## 4. Error handling

- Web: expected failures return typed results or throw `Error` with an actionable message; never
  swallow an error silently. The environment parser fails fast on malformed public configuration.
- Android: model recoverable failures in the feature's `UiState`; reserve exceptions for programmer
  errors and infrastructure failure. Never catch `Throwable`.
- Log messages contain no secrets, tokens, full user identifiers, or message content.

## 5. Logging

- Web: use `src/lib/logger.ts`. It is silent for `debug`/`info` in production builds.
- Android: use `core/logging/AppLogger`. Tags follow `Feature.Class` and are stable for filtering.
- Production log level is `warn`; verbose logging is a development-only concern.

## 6. Environment configuration

- Public web configuration uses `VITE_`-prefixed variables, documented in `apps/web/.env.example`.
- `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` are required; `VITE_API_BASE_URL` is
  optional.
- Committed example files contain empty placeholders only.
- Real values live in untracked `.env.local` files or CI secret storage.
- Configuration is read once at startup through a typed accessor, not scattered `import.meta.env`
  reads. Missing required values or invalid URLs fail fast with an actionable error.
- Never place service-role keys, secret keys, database passwords, or JWT secrets in a `VITE_*`
  variable. See [Environment configuration](../environments.md).
- Android build configuration will be injected at build time; no secrets are placed in
  `gradle.properties` or `BuildConfig` fields intended for distribution.

## 7. Documentation

- Every architectural decision with lasting cost is recorded as an ADR under `docs/adr`.
- Public modules and non-obvious functions have a short doc comment explaining **why**, not what.
- READMEs describe how to build and verify; they do not duplicate API reference material.

## 8. Testing

- **Web:** Vitest + Testing Library. Every feature adds at least one behaviour-focused test; pure
  utilities are unit tested directly. Tests must not depend on network access.
- **Android:** JUnit 4 unit tests for domain use cases and ViewModels. Instrumented tests are added
  only when a real Android dependency requires them.
- Tests must be deterministic and runnable offline. Time and randomness are injected where needed.
- A test that cannot fail is not a test; assert observable behaviour.

## 9. Dependency management

- Pin exact versions in `package.json` and in `gradle/libs.versions.toml`; commit lockfiles.
- Add a dependency only with a concrete use. No utility libraries "for later".
- Review transitive footprint and license before adding a library.
- Upgrades are a deliberate change with a passing build, not an automatic side effect of an
  unrelated pull request.

## 10. Formatting and linting

- Prettier is authoritative for web, documentation, JSON, and YAML formatting.
- ESLint enforces correctness rules; formatting rules are delegated to Prettier.
- Android uses the official Kotlin style with a 4-space indent.
- CI will enforce `format:check`, `lint`, `typecheck`, tests, and builds once workflows are approved.

## 11. Definition of done

A change is done when it builds locally, passes lint/type checks and tests, updates the relevant
documentation, adds no credentials, and leaves no dead or unreachable code behind.
