-- Read-only verification for migration 20260301000025.
WITH checks AS (
    SELECT 1 AS ord, 'table chatty.presence_sessions' AS check_name,
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'presence_sessions'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE) AS passed,
           'presence_sessions must exist with RLS enabled.' AS detail
    UNION ALL
    SELECT 2, 'table chatty.presence_public',
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'presence_public'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE),
           'presence_public must exist with RLS enabled.'
    UNION ALL
    SELECT 3, 'function chatty.presence_heartbeat',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                   WHERE n.nspname = 'chatty' AND p.proname = 'presence_heartbeat'
                     AND p.prosecdef = TRUE),
           'presence_heartbeat must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 4, 'no direct client privileges on presence tables',
           NOT EXISTS (SELECT 1 FROM information_schema.role_table_grants g
                       WHERE g.table_schema = 'chatty'
                         AND g.table_name IN ('presence_sessions', 'presence_public')
                         AND g.grantee IN ('anon', 'authenticated')
                         AND g.privilege_type IN ('INSERT', 'UPDATE', 'DELETE')),
           'Clients must only change presence through RPCs.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_25_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_25_FAILED' END AS result
FROM checks;
