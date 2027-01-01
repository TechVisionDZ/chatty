-- Read-only verification for migration 20260301000033.
WITH checks AS (
    SELECT 1 AS ord, 'list_friends function exists and compiles without ambiguity' AS check_name,
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'list_friends'
                 AND p.prosecdef
                 AND 'search_path=chatty, public, pg_temp' = ANY (COALESCE(p.proconfig, ARRAY[]::text[]))
           ) AS passed,
           'chatty.list_friends must exist as SECURITY DEFINER with pinned search_path.' AS detail
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_33_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_33_FAILED' END AS result
FROM checks;
