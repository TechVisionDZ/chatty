-- Read-only verification for migration 20260301000034.
-- CHATTY_DEPLOY_VERIFY_34_FAILED
WITH checks AS (
    SELECT 1 AS ord, 'user_reports table exists with RLS' AS check_name,
           EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'chatty' AND table_name = 'user_reports')
           AND (SELECT c.relrowsecurity FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'chatty' AND c.relname = 'user_reports') AS passed,
           'chatty.user_reports table must exist with RLS.' AS detail
    UNION ALL
    SELECT 2, 'submit_user_report RPC exists as SECURITY DEFINER',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'submit_user_report'
                 AND p.prosecdef
                 AND 'search_path=chatty, public, pg_temp' = ANY (COALESCE(p.proconfig, ARRAY[]::text[]))
           ),
           'chatty.submit_user_report must exist with pinned search_path.'
    UNION ALL
    SELECT 3, 'report-attachments storage bucket exists',
           EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'report-attachments'),
           'report-attachments bucket must exist.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_34_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_34_FAILED' END AS result
FROM checks;
