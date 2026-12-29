DO $verify$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM supabase_migrations.schema_migrations
        WHERE version = '__VERSION__'
    ) THEN
        RAISE EXCEPTION 'Migration history verification failed: version __VERSION__ is not recorded';
    END IF;
END
$verify$;

SELECT 'CHATTY_DEPLOY_HISTORY_OK___VERSION__' AS verification;
