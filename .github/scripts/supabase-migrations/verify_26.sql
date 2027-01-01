-- Read-only verification for migration 20260301000026.
WITH checks AS (
    SELECT 1 AS ord, 'table chatty.user_warnings' AS check_name,
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'user_warnings'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE) AS passed,
           'user_warnings must exist with RLS enabled.' AS detail
    UNION ALL
    SELECT 2, 'table chatty.user_restrictions',
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'user_restrictions'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE),
           'user_restrictions must exist with RLS enabled.'
    UNION ALL
    SELECT 3, 'profile account-control columns',
           (SELECT count(*) = 4 FROM information_schema.columns
            WHERE table_schema = 'chatty' AND table_name = 'profiles'
              AND column_name IN ('is_banned', 'banned_at', 'banned_reason', 'banned_by')),
           'profiles must contain ban metadata columns.'
    UNION ALL
    SELECT 4, 'admin account RPCs',
           (SELECT count(*) >= 4 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty' AND p.prosecdef = TRUE
              AND p.proname IN ('admin_issue_warning', 'admin_apply_restriction',
                                'admin_ban_user', 'admin_list_users')),
           'Admin account control RPCs must exist as SECURITY DEFINER.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_26_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_26_FAILED' END AS result
FROM checks;
