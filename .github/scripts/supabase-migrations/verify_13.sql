DO $verify$
BEGIN
    IF to_regclass('chatty.device_tokens') IS NULL THEN
        RAISE EXCEPTION 'Migration 13 verification failed: chatty.device_tokens is missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'chatty'
          AND c.relname = 'device_tokens'
          AND c.relrowsecurity = TRUE
    ) THEN
        RAISE EXCEPTION 'Migration 13 verification failed: RLS is not enabled on chatty.device_tokens';
    END IF;

    IF NOT has_table_privilege('authenticated', 'chatty.device_tokens', 'SELECT') THEN
        RAISE EXCEPTION 'Migration 13 verification failed: authenticated lacks SELECT on chatty.device_tokens';
    END IF;
END
$verify$;

SELECT 'CHATTY_DEPLOY_VERIFY_13_OK' AS verification;
