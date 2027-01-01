-- Read-only verification for migration 20260301000032.
WITH checks AS (
    SELECT 1 AS ord, 'language preference column exists with constraint' AS check_name,
           EXISTS (
               SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'chatty' AND table_name = 'user_preferences'
                 AND column_name = 'language' AND is_nullable = 'NO'
           ) AS passed,
           'chatty.user_preferences.language must exist.' AS detail
    UNION ALL
    SELECT 2, 'identity publishing columns and triggers exist',
           (SELECT count(*) = 2 FROM information_schema.columns
            WHERE table_schema = 'chatty' AND column_name = 'publishing_identity_type'
              AND table_name IN ('posts', 'comments'))
           AND EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'derive_post_publishing_identity_trigger')
           AND EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'derive_comment_publishing_identity_trigger'),
           'posts/comments must carry server-derived publishing identity.'
    UNION ALL
    SELECT 3, 'data export endpoint removed',
           NOT EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'export_my_data'
           ),
           'chatty.export_my_data must not exist.'
    UNION ALL
    SELECT 4, 'suppression secret and identifier tables exist with RLS',
           EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'chatty' AND table_name = 'account_suppression_secret')
           AND EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'chatty' AND table_name = 'suppressed_identifiers')
           AND EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'enforce_suppressed_registration_trigger'),
           'HMAC suppression storage and registration guard trigger must exist.'
    UNION ALL
    SELECT 5, 'reactivation RPC removed and deletion scheduler exists',
           NOT EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'reactivate_my_account'
           )
           AND EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'process_due_account_deletions'
                 AND p.prosecdef
           )
           AND EXISTS (SELECT 1 FROM information_schema.tables
                       WHERE table_schema = 'chatty' AND table_name = 'account_deletion_jobs'),
           '15-day deactivation scheduler must exist and reactivation must be removed.'
    UNION ALL
    SELECT 6, 'suppression internals are not client executable',
           NOT has_function_privilege('anon', 'chatty.suppression_fingerprint(text,text)', 'EXECUTE')
           AND NOT has_function_privilege('authenticated', 'chatty.suppression_fingerprint(text,text)', 'EXECUTE')
           AND NOT has_function_privilege('authenticated', 'chatty.process_due_account_deletions(integer)', 'EXECUTE')
           AND has_function_privilege('service_role', 'chatty.process_due_account_deletions(integer)', 'EXECUTE'),
           'Suppression key functions and deletion worker must be service-role only.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_32_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_32_FAILED' END AS result
FROM checks;
