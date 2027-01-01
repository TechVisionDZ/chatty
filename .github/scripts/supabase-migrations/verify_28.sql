-- Read-only verification for migration 20260301000028.
WITH checks AS (
    SELECT 1 AS ord, 'admin content RPCs' AS check_name,
           (SELECT count(*) = 3 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty' AND p.prosecdef = TRUE
              AND p.proname IN ('admin_list_content', 'admin_edit_content',
                                'admin_delete_content')) AS passed,
           'Admin content list/edit/delete RPCs must exist as SECURITY DEFINER.' AS detail
    UNION ALL
    SELECT 2, 'admin content RPCs enforce search_path',
           (SELECT count(*) = 3 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty'
              AND p.proname IN ('admin_list_content', 'admin_edit_content',
                                'admin_delete_content')
              AND 'search_path=chatty, public, pg_temp' = ANY (COALESCE(p.proconfig, ARRAY[]::text[]))),
           'Admin content RPCs must pin search_path.'
    UNION ALL
    SELECT 3, 'admin content RPCs not executable by anon',
           NOT EXISTS (SELECT 1 FROM information_schema.routine_privileges rp
                       JOIN pg_proc p ON p.proname = rp.routine_name
                       JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = rp.routine_schema
                       WHERE rp.routine_schema = 'chatty'
                         AND rp.grantee = 'anon'
                         AND rp.routine_name IN ('admin_list_content', 'admin_edit_content',
                                                 'admin_delete_content')),
           'anon must not execute admin content RPCs.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_28_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_28_FAILED' END AS result
FROM checks;
