# GitHub configuration

No GitHub Actions workflows, secrets, variables, or repository settings are created in Phase 01,
Step 01. This directory exists so that CI/CD has an obvious home when it is authorized.

## Intended first workflow set (not yet created)

| Workflow        | Trigger                | Checks                                                         |
| --------------- | ---------------------- | -------------------------------------------------------------- |
| `web.yml`       | `pull_request`, `main` | `npm ci`, `lint`, `typecheck`, `test`, `build`, `format:check` |
| `android.yml`   | `pull_request`, `main` | `./gradlew :app:assembleDebug :app:testDebugUnitTest`          |
| `contracts.yml` | `pull_request`         | OpenAPI/JSON Schema validation (when contracts exist)          |

## Rules when CI is introduced

- Pin action versions to full commit SHAs.
- Use the minimum `permissions` block, defaulting to `contents: read`.
- Never echo secrets; never run untrusted fork code with repository secrets.
- Cache dependencies with the lockfiles, not ad hoc caches.
- CI must reproduce the local commands documented in the README files.
