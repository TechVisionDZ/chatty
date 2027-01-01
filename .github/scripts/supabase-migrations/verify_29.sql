-- Read-only verification for migration 20260301000029.
WITH checks AS (
    SELECT 1 AS ord, 'profile phone_number and age columns' AS check_name,
           (SELECT count(*) = 2 FROM information_schema.columns
            WHERE table_schema = 'chatty' AND table_name = 'profiles'
              AND column_name IN ('phone_number', 'age')) AS passed,
           'profiles must have phone_number and age.' AS detail
    UNION ALL
    SELECT 2, 'phone_number and age not publicly readable',
           NOT EXISTS (SELECT 1 FROM information_schema.column_privileges cp
                       WHERE cp.table_schema = 'chatty' AND cp.table_name = 'profiles'
                         AND cp.column_name IN ('phone_number', 'age')
                         AND cp.grantee IN ('anon', 'authenticated')
                         AND cp.privilege_type = 'SELECT'),
           'Sensitive profile columns must not be granted SELECT.'
    UNION ALL
    SELECT 3, 'profiles_public is a security barrier view',
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'profiles_public'
                     AND c.relkind = 'v'
                     AND c.reloptions @> ARRAY['security_barrier=true']
                     AND NOT (COALESCE(c.reloptions, ARRAY[]::text[])
                              @> ARRAY['security_invoker=true'])),
           'profiles_public must keep private columns masked.'
    UNION ALL
    SELECT 4, 'presence_sessions auth_session_id column',
           EXISTS (SELECT 1 FROM information_schema.columns
                   WHERE table_schema = 'chatty' AND table_name = 'presence_sessions'
                     AND column_name = 'auth_session_id'),
           'presence_sessions must track auth_session_id.'
    UNION ALL
    SELECT 5, 'session RPCs exist as SECURITY DEFINER with pinned search_path',
           (SELECT count(*) = 5 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty' AND p.prosecdef = TRUE
              AND p.proname IN ('get_my_profile', 'presence_heartbeat',
                                'list_my_sessions', 'revoke_my_session',
                                'clear_other_presence_sessions')
              AND 'search_path=chatty, public, pg_temp' = ANY (COALESCE(p.proconfig, ARRAY[]::text[]))),
           'Session/profile RPCs must be SECURITY DEFINER with pinned search_path.'
    UNION ALL
    SELECT 6, 'session RPCs not executable by anon',
           NOT EXISTS (SELECT 1 FROM information_schema.routine_privileges rp
                       JOIN pg_proc p ON p.proname = rp.routine_name
                       JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = rp.routine_schema
                       WHERE rp.routine_schema = 'chatty'
                         AND rp.grantee = 'anon'
                         AND rp.routine_name IN ('list_my_sessions', 'revoke_my_session',
                                                 'clear_other_presence_sessions')),
           'anon must not execute session RPCs.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_29_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_29_FAILED' END AS result
FROM checks;
