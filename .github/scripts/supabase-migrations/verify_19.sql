-- Read-only verification for migration 19.
WITH checks AS (
    SELECT 1 AS ord,
           'view chatty.profiles_public security_invoker' AS check_name,
           (SELECT (c.reloptions)::text FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='chatty' AND c.relname='profiles_public' AND c.relkind='v') LIKE '%security_invoker=true%' AS passed,
           'chatty.profiles_public must use security_invoker=true.' AS detail
    UNION ALL
    SELECT 2,
           'grant select on chatty.profiles to anon',
           has_column_privilege('anon', 'chatty.profiles', 'id', 'SELECT'),
           'anon must have SELECT on chatty.profiles.'
    UNION ALL
    SELECT 3,
           'grant select on chatty.profiles to authenticated',
           has_column_privilege('authenticated', 'chatty.profiles', 'id', 'SELECT'),
           'authenticated must have SELECT on chatty.profiles.'
    UNION ALL
    SELECT 4,
           'grant select on chatty.profiles_public to anon',
           has_table_privilege('anon', 'chatty.profiles_public', 'SELECT'),
           'anon must have SELECT on chatty.profiles_public.'
),
summary AS (
    SELECT
        COALESCE(bool_and(COALESCE(passed, FALSE)), FALSE) AS all_passed,
        COALESCE(
            string_agg(check_name || ' (' || detail || ')', '; ' ORDER BY ord)
                FILTER (WHERE NOT COALESCE(passed, FALSE)),
            'none'
        ) AS failed_checks
    FROM checks
)
SELECT CASE
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_19_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_19_FAILED: ' || failed_checks
       END AS verification
FROM summary;