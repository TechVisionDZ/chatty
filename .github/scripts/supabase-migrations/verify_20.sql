-- Read-only verification for migration 20260301000020.
WITH checks AS (
    SELECT 1 AS ord,
           'column chatty.posts.page_id' AS check_name,
           EXISTS (
               SELECT 1 FROM information_schema.columns
               WHERE table_schema = 'chatty' AND table_name = 'posts' AND column_name = 'page_id'
           ) AS passed,
           'chatty.posts.page_id must exist.' AS detail
    UNION ALL
    SELECT 2,
           'function chatty.create_page_post',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'create_page_post'
           ),
           'chatty.create_page_post must exist.'
    UNION ALL
    SELECT 3,
           'function chatty.get_page_posts',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'get_page_posts'
           ),
           'chatty.get_page_posts must exist.'
    UNION ALL
    SELECT 4,
           'function chatty.is_page_admin',
           EXISTS (
               SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
               WHERE n.nspname = 'chatty' AND p.proname = 'is_page_admin'
           ),
           'chatty.is_page_admin must exist.'
    UNION ALL
    SELECT 5,
           'index posts_page_created_idx',
           EXISTS (
               SELECT 1 FROM pg_indexes
               WHERE schemaname = 'chatty' AND indexname = 'posts_page_created_idx'
           ),
           'posts_page_created_idx must exist.'
    UNION ALL
    SELECT 6,
           'RLS enabled on chatty.posts',
           EXISTS (
               SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty' AND c.relname = 'posts' AND c.relrowsecurity = TRUE
           ),
           'RLS must remain enabled on chatty.posts.'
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
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_20_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_20_FAILED: ' || failed_checks
       END AS verification
FROM summary;
