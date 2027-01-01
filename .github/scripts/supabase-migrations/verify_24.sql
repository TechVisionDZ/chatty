-- Read-only verification for migration 20260301000024.
WITH checks AS (
    SELECT 1 AS ord, 'table chatty.shorts' AS check_name,
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'shorts'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE) AS passed,
           'shorts must exist with RLS enabled.' AS detail
    UNION ALL
    SELECT 2, 'table chatty.marketplace_listings',
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'marketplace_listings'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE),
           'marketplace_listings must exist with RLS enabled.'
    UNION ALL
    SELECT 3, 'table chatty.jobs',
           EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'jobs'
                     AND c.relkind = 'r' AND c.relrowsecurity = TRUE),
           'jobs must exist with RLS enabled.'
    UNION ALL
    SELECT 4, 'storage buckets shorts and marketplace-media',
           (SELECT count(*) = 2 FROM storage.buckets
            WHERE id IN ('shorts', 'marketplace-media') AND public = TRUE),
           'shorts and marketplace-media public buckets must exist.'
    UNION ALL
    SELECT 5, 'functions for shorts/marketplace/jobs',
           (SELECT count(*) >= 3 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty'
              AND p.proname IN ('create_short', 'apply_to_job', 'get_marketplace_listings')),
           'Core shorts/marketplace/jobs RPCs must exist.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_24_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_24_FAILED' END AS result
FROM checks;
