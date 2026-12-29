-- Read-only recovery pre-check: migration 15 objects must not exist yet.
-- Uses only SELECT-compatible statements so Supabase CLI 3.8.0
-- `db query --read-only` accepts it.
WITH checks AS (
    SELECT 1 AS ord,
           'profiles_public view' AS check_name,
           to_regclass('chatty.profiles_public') IS NULL AS passed,
           'chatty.profiles_public exists before migration 15 is recorded.' AS detail
    UNION ALL
    SELECT 2,
           'get_my_profile()',
           to_regprocedure('chatty.get_my_profile()') IS NULL,
           'chatty.get_my_profile() exists before migration 15 is recorded.'
    UNION ALL
    SELECT 3,
           'paginated get_feed_posts',
           to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)') IS NULL,
           'The migration 15 get_feed_posts signature exists before migration 15 is recorded.'
    UNION ALL
    SELECT 4,
           'paginated search_communities',
           to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)') IS NULL,
           'The migration 15 search_communities signature exists before migration 15 is recorded.'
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
           WHEN all_passed THEN 'CHATTY_RECOVERY_15_ABSENT_OK'
           ELSE 'CHATTY_RECOVERY_15_ABSENT_FAILED: ' || failed_checks
       END AS verification
FROM summary;
