# Documentation

This directory holds architecture decisions, engineering standards, and project documentation.
Documentation is part of the deliverable: changes to architecture or conventions must update the
matching document in the same change.

| Path                       | Contents                                                    |
| -------------------------- | ----------------------------------------------------------- |
| `architecture/overview.md` | System shape, module boundaries, and technology decisions.  |
| `environments.md`          | Local, CI, and deployment environment configuration policy. |
| `adr/`                     | Architecture decision records, one decision per file.       |
| `standards/`               | Engineering, security, and change-management conventions.   |

## Writing rules

- Prefer Markdown with ATX headings and one sentence per line where it aids review.
- Link to actual files instead of duplicating content.
- Record a decision as an ADR before implementing an irreversible choice.
- Keep examples free of credentials, real project identifiers, and customer data.
