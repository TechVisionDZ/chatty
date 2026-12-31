-- Read-only verification for migration 20260301000022.
WITH checks AS (
    SELECT 1 AS ord,
           'table chatty.content_preferences' AS check_name,
           EXISTS (
               SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty' AND c.relname = 'content_preferences'
                 AND c.relkind = 'r' AND c.relrowsecurity = TRUE
           ) AS passed,
           'content_preferences must exist with RLS enabled.' AS detail
    UNION ALL
    SELECT 2,
           'table chatty.content_feedback',
           EXISTS (
               SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty' AND c.relname = 'content_feedback'
                 AND c.relkind = 'r' AND c.relrowsecurity = TRUE
           ),
           'content_feedback must exist with RLS enabled.'
    UNION ALL
    SELECT 3,
           'no direct authenticated table privileges',
           NOT EXISTS (
               SELECT 1
               FROM information_schema.role_table_grants g
               WHERE g.table_schema = 'chatty'
                 AND g.table_name IN ('content_preferences', 'content_feedback')
                 AND g.grantee IN ('anon', 'authenticated')
           ),
           'Private preference/feedback tables must not be directly accessible by clients.'
    UNION ALL
    SELECT 4,
           'function chatty.get_my_content_preferences',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'get_my_content_preferences'
                 AND p.prosecdef = TRUE
           ),
           'get_my_content_preferences must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 5,
           'function chatty.update_content_preferences',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'update_content_preferences'
                 AND p.prosecdef = TRUE
           ),
           'update_content_preferences must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 6,
           'function chatty.record_content_feedback',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'record_content_feedback'
                 AND p.prosecdef = TRUE
           ),
           'record_content_feedback must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 7,
           'function chatty.delete_content_feedback',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'delete_content_feedback'
                 AND p.prosecdef = TRUE
           ),
           'delete_content_feedback must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 8,
           'function chatty.get_my_content_feedback',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'get_my_content_feedback'
                 AND p.prosecdef = TRUE
           ),
           'get_my_content_feedback must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 9,
           'function chatty.get_recommended_posts',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'get_recommended_posts'
                 AND p.prosecdef = TRUE
           ),
           'get_recommended_posts must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 10,
           'function chatty.get_recommended_pages',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'get_recommended_pages'
                 AND p.prosecdef = TRUE
           ),
           'get_recommended_pages must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 11,
           'function chatty.get_recommended_groups',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'get_recommended_groups'
                 AND p.prosecdef = TRUE
           ),
           'get_recommended_groups must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 12,
           'function chatty.get_recommended_accounts',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'get_recommended_accounts'
                 AND p.prosecdef = TRUE
           ),
           'get_recommended_accounts must exist as SECURITY DEFINER.'
    UNION ALL
    SELECT 13,
           'function chatty.post_topics',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'post_topics'
           ),
           'post_topics must exist.'
    UNION ALL
    SELECT 14,
           'function chatty.post_safety_flags',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'post_safety_flags'
           ),
           'post_safety_flags must exist.'
    UNION ALL
    SELECT 15,
           'function chatty.post_matches_user_filter',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'post_matches_user_filter'
           ),
           'post_matches_user_filter must exist.'
    UNION ALL
    SELECT 16,
           'RLS enabled on chatty.posts',
           EXISTS (
               SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty' AND c.relname = 'posts' AND c.relrowsecurity = TRUE
           ),
           'RLS must remain enabled on chatty.posts.'
    UNION ALL
    SELECT 17,
           'recommendation candidate index',
           EXISTS (
               SELECT 1 FROM pg_indexes
               WHERE schemaname = 'chatty' AND indexname = 'posts_recommendation_candidates_idx'
           ),
           'posts_recommendation_candidates_idx must exist.'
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
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_22_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_22_FAILED: ' || failed_checks
       END AS verification
FROM summary;
