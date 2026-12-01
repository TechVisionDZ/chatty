# Contracts

Language-neutral API and data contracts shared by the web and Android clients. Contracts are the
source of truth for cross-client shapes; implementations conform to them, not the other way around.

```
contracts/
├── openapi/     OpenAPI 3.1 documents for HTTP endpoints
└── schemas/     Shared JSON Schema definitions (request/response bodies, enums)
```

## Rules

- One OpenAPI document per API surface, named `<surface>.openapi.yaml`.
- Schemas use JSON Schema 2020-12 and `snake_case` property names that match the database and
  Supabase output.
- Breaking changes require a new version path (for example `/v2/...`) or an explicit approval to
  change the contract in lockstep with both clients.
- Commit only hand-authored or deterministically generated contract files. Generated clients, if
  introduced, are produced by a documented command and reviewed as normal code.
- No credentials, project URLs, or production hostnames belong in a contract.

## Not done in this step

No API surface has been approved, so no OpenAPI document or schema is invented here. The first
contract is added alongside its first real endpoint.
