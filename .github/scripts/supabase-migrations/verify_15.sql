DO $verify$
BEGIN
    IF to_regclass('chatty.profiles_public') IS NULL THEN
        RAISE EXCEPTION 'Migration 15 verification failed: chatty.profiles_public view is missing';
    END IF;
    IF to_regprocedure('chatty.get_my_profile()') IS NULL THEN
        RAISE EXCEPTION 'Migration 15 verification failed: chatty.get_my_profile() is missing';
    END IF;
    IF to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)') IS NULL THEN
        RAISE EXCEPTION 'Migration 15 verification failed: chatty.get_feed_posts is missing or has the wrong signature';
    END IF;
    IF to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)') IS NULL THEN
        RAISE EXCEPTION 'Migration 15 verification failed: chatty.search_communities is missing or has the wrong signature';
    END IF;
    IF NOT has_table_privilege('authenticated', 'chatty.profiles_public', 'SELECT') THEN
        RAISE EXCEPTION 'Migration 15 verification failed: authenticated lacks SELECT on chatty.profiles_public';
    END IF;
    IF has_column_privilege('authenticated', 'chatty.profiles', 'location', 'SELECT') THEN
        RAISE EXCEPTION 'Migration 15 verification failed: authenticated can still read chatty.profiles.location directly';
    END IF;
    IF has_column_privilege('authenticated', 'chatty.profiles', 'location_visible', 'SELECT') THEN
        RAISE EXCEPTION 'Migration 15 verification failed: authenticated can still read chatty.profiles.location_visible directly';
    END IF;
END
$verify$;

SELECT 'CHATTY_DEPLOY_VERIFY_15_OK' AS verification;
