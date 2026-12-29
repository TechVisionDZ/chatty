-- Read-only verification for migration 13.
-- Uses only SELECT-compatible statements so Supabase CLI 3.8.0
-- `db query --read-only` accepts it.
WITH checks AS (
    SELECT 1 AS ord,
           'table chatty.device_tokens' AS check_name,
           to_regclass('chatty.device_tokens') IS NOT NULL AS passed,
           'chatty.device_tokens must exist.' AS detail
    UNION ALL
    SELECT 2,
           'required columns on chatty.device_tokens',
           (
               SELECT count(*)
               FROM pg_attribute
               WHERE attrelid = to_regclass('chatty.device_tokens')
                 AND NOT attisdropped
                 AND attname IN ('id', 'user_id', 'platform', 'token', 'created_at', 'updated_at')
           ) = 6,
           'device_tokens must have id, user_id, platform, token, created_at, updated_at.'
    UNION ALL
    SELECT 3,
           'row level security on chatty.device_tokens',
           EXISTS (
               SELECT 1
               FROM pg_class c
               JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty'
                 AND c.relname = 'device_tokens'
                 AND c.relrowsecurity = TRUE
           ),
           'RLS must be enabled on chatty.device_tokens.'
    UNION ALL
    SELECT 4,
           'SELECT policy for own tokens',
           EXISTS (
               SELECT 1 FROM pg_policies
               WHERE schemaname = 'chatty'
                 AND tablename = 'device_tokens'
                 AND policyname = 'Users can view their own device tokens'
                 AND cmd = 'SELECT'
                 AND qual LIKE '%auth.uid()%'
           ),
           'Users must be able to read only their own device tokens.'
    UNION ALL
    SELECT 5,
           'INSERT policy for own tokens',
           EXISTS (
               SELECT 1 FROM pg_policies
               WHERE schemaname = 'chatty'
                 AND tablename = 'device_tokens'
                 AND policyname = 'Users can register their own device tokens'
                 AND cmd = 'INSERT'
                 AND with_check LIKE '%auth.uid()%'
           ),
           'Users must be able to register only their own device tokens.'
    UNION ALL
    SELECT 6,
           'UPDATE policy for own tokens',
           EXISTS (
               SELECT 1 FROM pg_policies
               WHERE schemaname = 'chatty'
                 AND tablename = 'device_tokens'
                 AND policyname = 'Users can update their own device tokens'
                 AND cmd = 'UPDATE'
                 AND qual LIKE '%auth.uid()%'
                 AND with_check LIKE '%auth.uid()%'
           ),
           'Users must be able to update only their own device tokens.'
    UNION ALL
    SELECT 7,
           'DELETE policy for own tokens',
           EXISTS (
               SELECT 1 FROM pg_policies
               WHERE schemaname = 'chatty'
                 AND tablename = 'device_tokens'
                 AND policyname = 'Users can remove their own device tokens'
                 AND cmd = 'DELETE'
                 AND qual LIKE '%auth.uid()%'
           ),
           'Users must be able to remove only their own device tokens.'
    UNION ALL
    SELECT 8,
           'authenticated table privileges',
           CASE
               WHEN to_regclass('chatty.device_tokens') IS NULL THEN FALSE
               ELSE has_table_privilege('authenticated', 'chatty.device_tokens', 'SELECT')
                    AND has_table_privilege('authenticated', 'chatty.device_tokens', 'INSERT')
                    AND has_table_privilege('authenticated', 'chatty.device_tokens', 'UPDATE')
                    AND has_table_privilege('authenticated', 'chatty.device_tokens', 'DELETE')
           END,
           'authenticated must have SELECT, INSERT, UPDATE and DELETE on chatty.device_tokens.'
    UNION ALL
    SELECT 9,
           'anon table privileges',
           CASE
               WHEN to_regclass('chatty.device_tokens') IS NULL THEN FALSE
               ELSE NOT has_table_privilege('anon', 'chatty.device_tokens', 'SELECT')
                    AND NOT has_table_privilege('anon', 'chatty.device_tokens', 'INSERT')
                    AND NOT has_table_privilege('anon', 'chatty.device_tokens', 'UPDATE')
                    AND NOT has_table_privilege('anon', 'chatty.device_tokens', 'DELETE')
           END,
           'anon must have no privileges on chatty.device_tokens.'
    UNION ALL
    SELECT 10,
           'service_role table privileges',
           CASE
               WHEN to_regclass('chatty.device_tokens') IS NULL THEN FALSE
               ELSE has_table_privilege('service_role', 'chatty.device_tokens', 'SELECT')
                    AND has_table_privilege('service_role', 'chatty.device_tokens', 'INSERT')
                    AND has_table_privilege('service_role', 'chatty.device_tokens', 'UPDATE')
                    AND has_table_privilege('service_role', 'chatty.device_tokens', 'DELETE')
           END,
           'service_role must have full access to chatty.device_tokens.'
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
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_13_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_13_FAILED: ' || failed_checks
       END AS verification
FROM summary;
