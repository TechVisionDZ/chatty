DO $verify$
DECLARE
    t TEXT;
BEGIN
    IF to_regprocedure('chatty.delete_community(uuid)') IS NULL THEN
        RAISE EXCEPTION 'Migration 14 verification failed: chatty.delete_community(uuid) is missing';
    END IF;
    IF to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)') IS NULL THEN
        RAISE EXCEPTION 'Migration 14 verification failed: chatty.set_community_ban(uuid,uuid,boolean) is missing';
    END IF;
    IF to_regprocedure('chatty.remove_community_member(uuid,uuid)') IS NULL THEN
        RAISE EXCEPTION 'Migration 14 verification failed: chatty.remove_community_member(uuid,uuid) is missing';
    END IF;

    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        FOREACH t IN ARRAY ARRAY[
            'posts', 'comments', 'post_likes', 'follows',
            'communities', 'community_members', 'community_invitations'
        ]
        LOOP
            IF NOT EXISTS (
                SELECT 1
                FROM pg_publication_tables
                WHERE pubname = 'supabase_realtime'
                  AND schemaname = 'chatty'
                  AND tablename = t
            ) THEN
                RAISE EXCEPTION 'Migration 14 verification failed: chatty.% is missing from supabase_realtime', t;
            END IF;
        END LOOP;
    END IF;
END
$verify$;

SELECT 'CHATTY_DEPLOY_VERIFY_14_OK' AS verification;
