-- Read-only verification for migration 20260301000021.
WITH checks AS (
    SELECT 1 AS ord,
           'function chatty.normalize_social_url' AS check_name,
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'normalize_social_url'
           ) AS passed,
           'chatty.normalize_social_url must exist.' AS detail
    UNION ALL
    SELECT 2,
           'function chatty.normalize_profile_social_links',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'normalize_profile_social_links'
           ),
           'chatty.normalize_profile_social_links must exist.'
    UNION ALL
    SELECT 3,
           'function chatty.validate_profile_social_links',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'validate_profile_social_links'
           ),
           'chatty.validate_profile_social_links must exist.'
    UNION ALL
    SELECT 4,
           'trigger trg_validate_profile_social_links',
           EXISTS (
               SELECT 1 FROM pg_trigger t
               JOIN pg_class c ON c.oid = t.tgrelid
               JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty'
                 AND c.relname = 'profiles'
                 AND t.tgname = 'trg_validate_profile_social_links'
                 AND NOT t.tgisinternal
           ),
           'trg_validate_profile_social_links must exist on chatty.profiles.'
    UNION ALL
    SELECT 5,
           'function chatty.get_profile_social_links',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty'
                 AND p.proname = 'get_profile_social_links'
                 AND p.prosecdef = TRUE
           ),
           'chatty.get_profile_social_links must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 6,
           'RLS enabled on chatty.profiles',
           EXISTS (
               SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty' AND c.relname = 'profiles' AND c.relrowsecurity = TRUE
           ),
           'RLS must remain enabled on chatty.profiles.'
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
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_21_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_21_FAILED: ' || failed_checks
       END AS verification
FROM summary;
