# Supabase SQL tests

These are plain PostgreSQL scripts: failing `ASSERT`s or `ON_ERROR_STOP` errors make `psql` exit
non-zero. `social_graph_rpc_test.sql` runs inside a transaction that rolls back. The concurrency
tests commit synthetic fixture rows and clean them up afterwards, so only use a disposable/local
database.

## One-command disposable run (Windows PowerShell 5.1+ / PowerShell 7)

Requires PostgreSQL 17+ binaries (`initdb`, `pg_ctl`, `psql`) and Node.js 22+ for the concurrency
orchestrator. No Supabase CLI, Docker, or local service is needed.

```powershell
./supabase/tests/run-local-tests.ps1 -PgBin 'C:\Program Files\PostgreSQL\17\bin'
```

The runner creates a temporary trust-authenticated PostgreSQL cluster on a free loopback port,
loads `local_bootstrap.sql` (minimal `auth`/`storage`/`extensions` stand-ins for a disposable
database), seeds a stale-counter populated fixture before migration `000006` and verifies that its
reconciliation corrects the counters, applies every migration in `supabase/migrations/` in filename
order, runs the SQL and concurrency tests, and removes the cluster. `-Port` can pin a port if needed.

`local_bootstrap.sql` must never be run against a Supabase project or any shared database.

## Running against an existing disposable database

Apply migrations `000001` through `000006` once, in order, to a clean disposable PostgreSQL or local
Supabase database. Then run from the repository root (a trusted local connection, no credentials in
the repository):

```powershell
$psql = 'C:\Program Files\PostgreSQL\17\bin\psql.exe'
$conn = @('-h', '127.0.0.1', '-p', '54322', '-U', 'postgres', '-d', 'postgres', '-v', 'ON_ERROR_STOP=1', '-X', '-q')

& $psql @conn -f supabase/tests/social_graph_rpc_test.sql

$env:PSQL = $psql
$env:PGHOST = '127.0.0.1'; $env:PGPORT = '54322'; $env:PGUSER = 'postgres'; $env:PGDATABASE = 'postgres'
node supabase/tests/run-concurrency-tests.mjs
```

Run `social_graph_rpc_test.sql` and the concurrency script on the same freshly migrated disposable
database; `social_graph_rpc_test.sql` rolls back its fixtures, and the concurrency script cleans up
its own fixed synthetic fixtures.

## Concurrency tests

`run-concurrency-tests.mjs` uses a separate gate session to hold `FOR UPDATE` locks on both profile
rows, starts two concurrent authenticated connections that enter the RPCs and block on those same
profile locks, then releases the gate so the transactions genuinely race. It covers:

- reciprocal `follow_user` calls between two profiles (deadlock freedom, both follows and counters);
- `follow_user` racing `block_user` with the target blocking the follower;
- `follow_user` racing `block_user` with the follower blocking the target.

Every race asserts that no follow remains, the block persists, and both profiles' counters are zero.
The script uses only synthetic fixed UUID fixtures, deletes them before and after each case, and
inherits libpq connection settings from `PSQL`, `PGHOST`, `PGPORT`, `PGUSER`, `PGDATABASE`. When
using a local Supabase stack without trust auth, supply the local database password through the
standard `PGPASSWORD` environment variable in the shell; never commit it.
