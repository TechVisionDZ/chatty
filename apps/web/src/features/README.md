# Web features

Each future product capability (authentication, profile, feed, messaging, notifications) becomes one
directory under `src/features/<feature-name>` with its own internals:

```
features/<feature-name>/
├── api/           Network and Supabase access for this feature only
├── components/    Feature-specific presentational components
├── hooks/         Feature-specific React hooks
├── model/         Types, schema parsing, and pure state logic
├── index.ts       The feature's public surface (the only import path other code uses)
└── __tests__/     Behaviour tests for the feature
```

Rules:

- A feature may import from `@/lib`, `@/components/ui`, and its own files.
- A feature must not import another feature's internals; import its `index.ts` surface instead.
- Shared behaviour belongs in `src/lib` or `src/components/ui`, not in a random feature.
- Feature public surfaces stay small; export pages, hooks, and types that consumers actually need.

No feature is implemented in the foundation step. `pages/HomePage.tsx` is the static shell and does
not follow the feature layout because it has no domain logic.
