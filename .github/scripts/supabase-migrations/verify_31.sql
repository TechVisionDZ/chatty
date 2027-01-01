-- Read-only verification for migration 20260301000031.
-- CHATTY_DEPLOY_VERIFY_31_FAILED
WITH checks AS (
    SELECT 1 AS ord, 'device token metadata columns exist' AS check_name,
           (SELECT count(*) = 4
            FROM information_schema.columns
            WHERE table_schema = 'chatty'
              AND table_name = 'device_tokens'
              AND column_name IN ('device_id', 'app_version', 'locale', 'last_seen_at')) AS passed,
           'chatty.device_tokens must include device_id, app_version, locale and last_seen_at.' AS detail
    UNION ALL
    SELECT 2, 'token RPCs are authenticated SECURITY DEFINER with pinned search_path',
           (SELECT count(*) = 3
            FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty'
              AND p.proname IN ('register_device_token', 'unregister_device_token', 'list_my_device_tokens')
              AND p.prosecdef
              AND 'search_path=chatty, public, pg_temp' = ANY (COALESCE(p.proconfig, ARRAY[]::text[]))),
           'register/unregister/list device token RPCs must be SECURITY DEFINER with pinned search_path.'
    UNION ALL
    SELECT 3, 'token RPCs use auth.uid for ownership',
           (SELECT count(*) = 3
            FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty'
              AND p.proname IN ('register_device_token', 'unregister_device_token', 'list_my_device_tokens')
              AND p.prosrc LIKE '%auth.uid()%'),
           'Device token RPCs must derive the user from auth.uid().'
    UNION ALL
    SELECT 4, 'push_deliveries outbox exists with RLS and dedupe constraint',
           EXISTS (SELECT 1 FROM information_schema.tables
                   WHERE table_schema = 'chatty' AND table_name = 'push_deliveries')
           AND (SELECT c.relrowsecurity FROM pg_class c
                JOIN pg_namespace n ON n.oid = c.relnamespace
                WHERE n.nspname = 'chatty' AND c.relname = 'push_deliveries')
           AND (
               (SELECT count(*) >= 1 FROM information_schema.table_constraints
                WHERE table_schema = 'chatty' AND table_name = 'push_deliveries'
                  AND constraint_type = 'UNIQUE')
               OR
               EXISTS (SELECT 1 FROM pg_index i
                       JOIN pg_class c ON c.oid = i.indrelid
                       JOIN pg_namespace n ON n.oid = c.relnamespace
                       WHERE n.nspname = 'chatty' AND c.relname = 'push_deliveries'
                         AND i.indisunique)
           ),
           'chatty.push_deliveries must exist with RLS enabled and unique constraint on notification_id.'
    UNION ALL
    SELECT 5, 'queue RPCs are service_role only',
           (SELECT count(*) = 2
            FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'chatty'
              AND p.proname IN ('claim_push_deliveries', 'complete_push_delivery')
              AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
              AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')
              AND has_function_privilege('service_role', p.oid, 'EXECUTE')),
           'claim_push_deliveries and complete_push_delivery must be executable only by service_role.'
    UNION ALL
    SELECT 6, 'notification enqueue trigger exists',
           EXISTS (SELECT 1 FROM pg_trigger t
                   JOIN pg_class c ON c.oid = t.tgrelid
                   JOIN pg_namespace n ON n.oid = c.relnamespace
                   WHERE n.nspname = 'chatty' AND c.relname = 'notifications'
                     AND t.tgname = 'on_notification_enqueue_push'),
           'chatty.notifications must have trigger on_notification_enqueue_push.'
)
SELECT CASE WHEN bool_and(passed) THEN 'CHATTY_DEPLOY_VERIFY_31_OK'
            ELSE 'CHATTY_DEPLOY_VERIFY_31_FAILED' END AS result
FROM checks;
