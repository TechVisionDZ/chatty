-- Read-only verification for migration 20260301000020.
DO $$
DECLARE
    v_ok BOOLEAN := TRUE;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'chatty' AND table_name = 'posts' AND column_name = 'page_id'
    ) THEN
        RAISE NOTICE 'Missing chatty.posts.page_id';
        v_ok := FALSE;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'chatty' AND p.proname = 'create_page_post'
    ) THEN
        RAISE NOTICE 'Missing chatty.create_page_post';
        v_ok := FALSE;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'chatty' AND p.proname = 'get_page_posts'
    ) THEN
        RAISE NOTICE 'Missing chatty.get_page_posts';
        v_ok := FALSE;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_proc p
        JOIN pg_namespace n ON n.oid = p.pronamespace
        WHERE n.nspname = 'chatty' AND p.proname = 'is_page_admin'
    ) THEN
        RAISE NOTICE 'Missing chatty.is_page_admin';
        v_ok := FALSE;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_indexes
        WHERE schemaname = 'chatty' AND indexname = 'posts_page_created_idx'
    ) THEN
        RAISE NOTICE 'Missing posts_page_created_idx index';
        v_ok := FALSE;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'chatty' AND c.relname = 'posts' AND c.relrowsecurity = TRUE
    ) THEN
        RAISE NOTICE 'RLS must remain enabled on chatty.posts';
        v_ok := FALSE;
    END IF;

    IF v_ok THEN
        RAISE NOTICE 'CHATTY_DEPLOY_VERIFY_20_OK';
    ELSE
        RAISE EXCEPTION 'Migration 20 verification failed';
    END IF;
END $$;
