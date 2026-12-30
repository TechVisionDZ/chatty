-- Read-only verification for migration 18.
WITH checks AS (
    SELECT 1 AS ord,
           'function is_platform_owner(uuid)' AS check_name,
           to_regprocedure('chatty.is_platform_owner(uuid)') IS NOT NULL AS passed,
           'chatty.is_platform_owner(uuid) must exist.' AS detail
    UNION ALL
    SELECT 2,
           'column chatty.pages.is_owner_page',
           EXISTS (
               SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'chatty' AND table_name = 'pages' AND column_name = 'is_owner_page'
           ),
           'chatty.pages.is_owner_page column must exist.'
    UNION ALL
    SELECT 3,
           'column chatty.verification_requests.evidence',
           EXISTS (
               SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'chatty' AND table_name = 'verification_requests' AND column_name = 'evidence'
           ),
           'chatty.verification_requests.evidence column must exist.'
    UNION ALL
    SELECT 4,
           'function submit_verification_request(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='submit_verification_request'),
           'chatty.submit_verification_request(...) must exist.'
    UNION ALL
    SELECT 5,
           'function review_verification_request(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='review_verification_request'),
           'chatty.review_verification_request(...) must exist.'
    UNION ALL
    SELECT 6,
           'storage bucket verification-evidence',
           EXISTS (SELECT 1 FROM storage.buckets WHERE id = 'verification-evidence' AND public = FALSE),
           'Private verification-evidence bucket must exist.'
    UNION ALL
    SELECT 7,
           'platform owner reconciliation',
           EXISTS (
               SELECT 1 FROM chatty.platform_owner
               WHERE owner_id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid
           ) OR NOT EXISTS (
               SELECT 1 FROM chatty.profiles
               WHERE id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid
           ),
           'Platform owner record must exist when the owner profile exists.'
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
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_18_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_18_FAILED: ' || failed_checks
       END AS verification
FROM summary;
