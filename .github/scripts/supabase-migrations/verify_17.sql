-- Read-only verification for migration 17.
WITH checks AS (
    SELECT 1 AS ord,
           'view chatty.profiles_public' AS check_name,
           to_regclass('chatty.profiles_public') IS NOT NULL AS passed,
           'chatty.profiles_public view must exist.' AS detail
    UNION ALL
    SELECT 2,
           'function get_my_profile()',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='get_my_profile'),
           'chatty.get_my_profile() must exist.'
    UNION ALL
    SELECT 3,
           'function create_page(...)',
           to_regprocedure('chatty.create_page(text,text,text,text,boolean)') IS NOT NULL OR EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='create_page'),
           'chatty.create_page(...) must exist.'
    UNION ALL
    SELECT 4,
           'function get_posts(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='get_posts'),
           'chatty.get_posts(...) must exist.'
    UNION ALL
    SELECT 5,
           'function create_post(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='create_post'),
           'chatty.create_post(...) must exist.'
    UNION ALL
    SELECT 6,
           'function set_post_reaction(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='set_post_reaction'),
           'chatty.set_post_reaction(...) must exist.'
    UNION ALL
    SELECT 7,
           'function share_post(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='share_post'),
           'chatty.share_post(...) must exist.'
    UNION ALL
    SELECT 8,
           'function submit_verification_request(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='submit_verification_request'),
           'chatty.submit_verification_request(...) must exist.'
    UNION ALL
    SELECT 9,
           'function review_verification_request(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='review_verification_request'),
           'chatty.review_verification_request(...) must exist.'
    UNION ALL
    SELECT 10,
           'function reveal_anonymous_author(...)',
           EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='chatty' AND p.proname='reveal_anonymous_author'),
           'chatty.reveal_anonymous_author(...) must exist.'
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
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_17_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_17_FAILED: ' || failed_checks
       END AS verification
FROM summary;
