-- Read-only verification for migration 20260301000030.
WITH checks AS (
    SELECT 1 AS ord, 'JWT session helper exists' AS check_name,
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                   WHERE n.nspname = 'chatty' AND p.proname = 'jwt_session_id'
                     AND 'search_path=chatty, public, pg_temp' = ANY (COALESCE(p.proconfig, ARRAY[]::text[]))) AS passed,
           'chatty.jwt_session_id must exist with pinned search_path.' AS detail
    UNION ALL
    SELECT 2, 'list_my_sessions returns is_current',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                   WHERE n.nspname = 'chatty' AND p.proname = 'list_my_sessions'
                     AND pg_get_function_result(p.oid) LIKE '%is_current boolean%'),
           'list_my_sessions must compute is_current server-side.'
    UNION ALL
    SELECT 3, 'session RPCs derive the current session from the JWT claim',
           (SELECT count(*) = 3 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty'
              AND ((p.proname = 'presence_heartbeat'
                    AND p.prosrc LIKE '%v_auth_session UUID := chatty.jwt_session_id()%')
                OR (p.proname IN ('revoke_my_session', 'clear_other_presence_sessions')
                    AND p.prosrc LIKE '%v_current UUID := chatty.jwt_session_id()%'))),
           'Session RPCs must derive the current session from the JWT claim.'
    UNION ALL
    SELECT 5, 'anon has no direct profile column access',
           NOT has_column_privilege('anon', 'chatty.profiles', 'username', 'SELECT'),
           'anon must read profiles only through chatty.profiles_public.'
    UNION ALL
    SELECT 4, 'revoke_my_session checks auth session ownership and refresh tokens',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
                   WHERE n.nspname = 'chatty' AND p.proname = 'revoke_my_session'
                     AND p.prosrc LIKE '%auth.sessions%'
                     AND p.prosrc LIKE '%auth.refresh_tokens%'
                     AND p.prosrc LIKE '%user_id = v_uid%'),
           'revoke_my_session must verify ownership and delete refresh tokens.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_30_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_30_FAILED' END AS result
FROM checks;
