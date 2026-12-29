-- Read-only verification for one exact migration history row.
-- Uses only SELECT-compatible statements so Supabase CLI 3.8.0
-- `db query --read-only` accepts it.
WITH matches AS (
    SELECT count(*)::integer AS recorded_rows
    FROM supabase_migrations.schema_migrations
    WHERE version = '__VERSION__'
)
SELECT CASE
           WHEN recorded_rows = 1 THEN 'CHATTY_DEPLOY_HISTORY_OK___VERSION__'
           ELSE 'CHATTY_DEPLOY_HISTORY_FAILED___VERSION__: found ' || recorded_rows || ' matching history row(s)'
       END AS verification
FROM matches;
