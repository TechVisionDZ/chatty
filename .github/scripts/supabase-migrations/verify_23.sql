-- Read-only verification for migration 20260301000023.
WITH checks AS (
    SELECT 1 AS ord, 'table chatty.hidden_users' AS check_name,
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'hidden_users'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE) AS passed,
           'hidden_users must exist with RLS enabled.' AS detail
    UNION ALL
    SELECT 2, 'table chatty.friend_requests',
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'friend_requests'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE),
           'friend_requests must exist with RLS enabled.'
    UNION ALL
    SELECT 3, 'function chatty.send_friend_request',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                   WHERE n.nspname = 'chatty' AND p.proname = 'send_friend_request'
                     AND p.prosecdef = TRUE),
           'send_friend_request must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 4, 'function chatty.set_typing',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                   WHERE n.nspname = 'chatty' AND p.proname = 'set_typing'),
           'set_typing must exist for messaging privacy features.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_23_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_23_FAILED' END AS result
FROM checks;
