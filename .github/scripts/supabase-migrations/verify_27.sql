-- Read-only verification for migration 20260301000027.
WITH checks AS (
    SELECT 1 AS ord, 'verification request info columns' AS check_name,
           (SELECT count(*) = 5 FROM information_schema.columns
            WHERE table_schema = 'chatty' AND table_name = 'verification_requests'
              AND column_name IN ('info_request_message', 'info_requested_at',
                                  'info_requested_by', 'applicant_response',
                                  'applicant_responded_at')) AS passed,
           'verification_requests must have info-request workflow columns.' AS detail
    UNION ALL
    SELECT 2, 'table chatty.verification_request_events',
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'verification_request_events'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE),
           'verification_request_events must exist with RLS enabled.'
    UNION ALL
    SELECT 3, 'verification workflow RPCs',
           (SELECT count(*) >= 3 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty' AND p.proname IN
              ('request_verification_info', 'respond_verification_request',
               'get_verification_request_events')),
           'Verification info workflow RPCs must exist.'
    UNION ALL
    SELECT 4, 'hashtag RPCs and triggers',
           (SELECT count(*) >= 3 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty' AND p.proname IN
              ('extract_hashtags', 'get_hashtag_posts', 'trending_hashtags')),
           'Hashtag extraction and query RPCs must exist.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_27_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_27_FAILED' END AS result
FROM checks;
