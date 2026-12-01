# Home data layer

Reserved for the home feature's repositories and data sources once the backend is approved.

Planned conventions:

- One repository interface per domain aggregate, declared in `domain`, implemented here.
- Supabase clients are injected, never constructed inside composables or ViewModels.
- Data transfer objects are mapped to domain models at this boundary; domain models never carry
  serialization annotations.
- Errors are translated into domain-level outcomes before leaving this package.

No repository, network client, or database access is implemented in the foundation step.
