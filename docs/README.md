# Documentation

This directory holds architecture decisions, engineering standards, and project documentation.
Documentation is part of the deliverable: changes to architecture or conventions must update the
matching document in the same change.

| Path                       | Contents                                                            |
| -------------------------- | ------------------------------------------------------------------- |
| `PROJECT_STATUS.md`        | Verified implemented vs. remaining work (audit through assessment). |
| `ARCHITECTURE.md`          | System shape, module boundaries, routing and data access.           |
| `DATABASE_SCHEMA.md`       | Tables, relationships, RLS helpers, and RPCs.                       |
| `DATABASE_MIGRATIONS.md`   | Migration list, local runner usage, and remote owner steps.         |
| `AUTHENTICATION.md`        | Auth flows, session behavior, and unconfigured providers.           |
| `SECURITY.md`              | Implemented controls, residual risks, secret handling.              |
| `STORAGE.md`               | Buckets, upload paths, private attachments, and limitations.        |
| `REALTIME.md`              | Realtime subscriptions and unverified/unimplemented features.       |
| `WEB_SETUP.md`             | Web config, commands, routes, and feature notes.                    |
| `MOBILE_SETUP.md`          | Android config, build/test commands, current scope.                 |
| `ENVIRONMENT_VARIABLES.md` | Public client variables and GitHub vars/secrets policy.             |
| `GITHUB_CONFIGURATION.md`  | GitHub Actions workflows, triggers, action pinning, and CI rules.   |
| `TESTING.md`               | Local and CI test suites and results.                               |
| `ADMIN_GUIDE.md`           | Roles, moderation/admin console tabs, and rules.                    |
| `API_DOCUMENTATION.md`     | Client feature API modules and RPC catalog.                         |
| `EXTERNAL_SERVICES.md`     | Honest integration status for third-party capabilities.             |
| `FUTURE_DEPLOYMENT.md`     | Owner checklist for hosting/deployment (not executed).              |
| `architecture/overview.md` | Earlier system overview.                                            |
| `environments.md`          | Environment configuration policy.                                   |
| `adr/`                     | Architecture decision records, one decision per file.               |
| `standards/`               | Engineering, security, and change-management conventions.           |

## Writing rules

- Prefer Markdown with ATX headings and one sentence per line where it aids review.
- Link to actual files instead of duplicating content.
- Record a decision as an ADR before implementing an irreversible choice.
- Keep examples free of credentials, real project identifiers, and customer data.
