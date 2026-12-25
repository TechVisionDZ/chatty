-- ============================================================================
-- Migration: 20260301000011_notifications.sql
-- Description: In-app notification system with deduplication, per-type
--              preferences, block suppression and triggers for social actions.
--              Email/push delivery is NOT implemented here (no provider is
--              configured); notifications are stored in-app only.
-- ============================================================================

CREATE TABLE IF NOT EXISTS chatty.notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    actor_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    type TEXT NOT NULL CHECK (type IN (
        'follow', 'follow_request', 'follow_accepted', 'like', 'comment', 'reply',
        'mention', 'repost', 'quote', 'message', 'community_invitation',
        'community_join_request', 'community_approved', 'community_role',
        'system', 'moderation'
    )),
    group_type TEXT NOT NULL DEFAULT 'system' CHECK (group_type IN (
        'follows', 'likes', 'comments', 'mentions', 'reposts', 'messages', 'communities', 'system'
    )),
    entity_type TEXT,
    entity_id UUID,
    data JSONB NOT NULL DEFAULT '{}'::jsonb,
    dedupe_key TEXT,
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS notifications_dedupe_idx
    ON chatty.notifications (user_id, dedupe_key)
    WHERE dedupe_key IS NOT NULL;
CREATE INDEX IF NOT EXISTS notifications_user_created_idx
    ON chatty.notifications (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS notifications_user_unread_idx
    ON chatty.notifications (user_id)
    WHERE is_read = FALSE;

CREATE TABLE IF NOT EXISTS chatty.notification_preferences (
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    group_type TEXT NOT NULL CHECK (group_type IN (
        'follows', 'likes', 'comments', 'mentions', 'reposts', 'messages', 'communities', 'system'
    )),
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, group_type)
);

ALTER TABLE chatty.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.notification_preferences ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own notifications" ON chatty.notifications;
CREATE POLICY "Users can view their own notifications"
    ON chatty.notifications FOR SELECT
    TO authenticated
    USING (user_id = auth.uid());

DROP POLICY IF EXISTS "Users can mark their own notifications read" ON chatty.notifications;
CREATE POLICY "Users can mark their own notifications read"
    ON chatty.notifications FOR UPDATE
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "Users can delete their own notifications" ON chatty.notifications;
CREATE POLICY "Users can delete their own notifications"
    ON chatty.notifications FOR DELETE
    TO authenticated
    USING (user_id = auth.uid());

DROP POLICY IF EXISTS "Users manage their own notification preferences" ON chatty.notification_preferences;
CREATE POLICY "Users manage their own notification preferences"
    ON chatty.notification_preferences FOR ALL
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

REVOKE ALL ON chatty.notifications FROM anon, authenticated;
GRANT SELECT, DELETE ON chatty.notifications TO authenticated, service_role;
GRANT UPDATE (is_read) ON chatty.notifications TO authenticated;

REVOKE ALL ON chatty.notification_preferences FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON chatty.notification_preferences TO authenticated, service_role;

DROP TRIGGER IF EXISTS set_notification_preferences_updated_at ON chatty.notification_preferences;
CREATE TRIGGER set_notification_preferences_updated_at
    BEFORE UPDATE ON chatty.notification_preferences
    FOR EACH ROW EXECUTE FUNCTION chatty.set_updated_at();

-- ----------------------------------------------------------------------------
-- Helpers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.notifications_enabled(p_user_id UUID, p_group TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT COALESCE(
        (SELECT up.in_app_notifications
         FROM chatty.user_preferences up
         WHERE up.user_id = p_user_id),
        TRUE
    )
    AND COALESCE(
        (SELECT np.enabled
         FROM chatty.notification_preferences np
         WHERE np.user_id = p_user_id AND np.group_type = p_group),
        TRUE
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.notifications_enabled(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.notifications_enabled(UUID, TEXT)
    TO postgres, service_role;

-- Central insert helper; returns the notification id (or NULL when suppressed).
CREATE OR REPLACE FUNCTION chatty.push_notification(
    p_user_id UUID,
    p_actor_id UUID,
    p_type TEXT,
    p_group TEXT,
    p_entity_type TEXT DEFAULT NULL,
    p_entity_id UUID DEFAULT NULL,
    p_data JSONB DEFAULT '{}'::jsonb,
    p_dedupe_key TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_id UUID;
BEGIN
    IF p_user_id IS NULL OR p_user_id = p_actor_id THEN
        RETURN NULL;
    END IF;
    IF p_actor_id IS NOT NULL AND chatty.is_blocked_between(p_user_id, p_actor_id) THEN
        RETURN NULL;
    END IF;
    IF NOT chatty.notifications_enabled(p_user_id, p_group) THEN
        RETURN NULL;
    END IF;

    INSERT INTO chatty.notifications (
        user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
    )
    VALUES (
        p_user_id, p_actor_id, p_type, p_group, p_entity_type, p_entity_id,
        COALESCE(p_data, '{}'::jsonb), p_dedupe_key
    )
    ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL
    DO UPDATE SET
        actor_id = EXCLUDED.actor_id,
        type = EXCLUDED.type,
        group_type = EXCLUDED.group_type,
        entity_type = EXCLUDED.entity_type,
        entity_id = EXCLUDED.entity_id,
        data = EXCLUDED.data,
        is_read = FALSE,
        created_at = NOW()
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.push_notification(UUID, UUID, TEXT, TEXT, TEXT, UUID, JSONB, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.push_notification(UUID, UUID, TEXT, TEXT, TEXT, UUID, JSONB, TEXT)
    TO postgres, service_role;

-- ----------------------------------------------------------------------------
-- Trigger: post likes
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.notify_post_like()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_author UUID;
BEGIN
    SELECT author_id INTO v_author FROM chatty.posts WHERE id = NEW.post_id;
    PERFORM chatty.push_notification(
        v_author, NEW.user_id, 'like', 'likes', 'post', NEW.post_id,
        jsonb_build_object('post_id', NEW.post_id),
        'like:' || NEW.post_id::TEXT || ':' || NEW.user_id::TEXT
    );
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_post_like() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_post_like_notify ON chatty.post_likes;
CREATE TRIGGER on_post_like_notify
    AFTER INSERT ON chatty.post_likes
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_post_like();

CREATE OR REPLACE FUNCTION chatty.remove_post_like_notification()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    DELETE FROM chatty.notifications
    WHERE user_id = (SELECT author_id FROM chatty.posts WHERE id = OLD.post_id)
      AND dedupe_key = 'like:' || OLD.post_id::TEXT || ':' || OLD.user_id::TEXT;
    RETURN OLD;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.remove_post_like_notification() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_post_unlike_remove_notification ON chatty.post_likes;
CREATE TRIGGER on_post_unlike_remove_notification
    AFTER DELETE ON chatty.post_likes
    FOR EACH ROW EXECUTE FUNCTION chatty.remove_post_like_notification();

-- ----------------------------------------------------------------------------
-- Trigger: comments and replies
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.notify_comment()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_post_author UUID;
    v_parent_author UUID;
BEGIN
    SELECT author_id INTO v_post_author FROM chatty.posts WHERE id = NEW.post_id;

    IF NEW.parent_id IS NOT NULL THEN
        SELECT author_id INTO v_parent_author FROM chatty.comments WHERE id = NEW.parent_id;
        PERFORM chatty.push_notification(
            v_parent_author, NEW.author_id, 'reply', 'comments', 'comment', NEW.id,
            jsonb_build_object('post_id', NEW.post_id, 'comment_id', NEW.id)
        );
    END IF;

    IF v_post_author IS DISTINCT FROM v_parent_author THEN
        PERFORM chatty.push_notification(
            v_post_author, NEW.author_id, 'comment', 'comments', 'post', NEW.post_id,
            jsonb_build_object('post_id', NEW.post_id, 'comment_id', NEW.id)
        );
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_comment() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_comment_notify ON chatty.comments;
CREATE TRIGGER on_comment_notify
    AFTER INSERT ON chatty.comments
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_comment();

-- ----------------------------------------------------------------------------
-- Triggers: follows / requests / acceptance
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.notify_follow()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF NEW.status = 'pending' THEN
        PERFORM chatty.push_notification(
            NEW.following_id, NEW.follower_id, 'follow_request', 'follows',
            'user', NEW.follower_id,
            '{}'::jsonb,
            'follow_request:' || NEW.follower_id::TEXT
        );
    ELSIF NEW.status = 'accepted' THEN
        PERFORM chatty.push_notification(
            NEW.following_id, NEW.follower_id, 'follow', 'follows',
            'user', NEW.follower_id,
            '{}'::jsonb,
            'follow:' || NEW.follower_id::TEXT
        );
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_follow() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_follow_notify ON chatty.follows;
CREATE TRIGGER on_follow_notify
    AFTER INSERT ON chatty.follows
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_follow();

CREATE OR REPLACE FUNCTION chatty.notify_follow_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF OLD.status = 'pending' AND NEW.status = 'accepted' THEN
        -- Clear the pending request notification and tell the follower.
        DELETE FROM chatty.notifications
        WHERE user_id = NEW.following_id
          AND dedupe_key = 'follow_request:' || NEW.follower_id::TEXT;
        PERFORM chatty.push_notification(
            NEW.follower_id, NEW.following_id, 'follow_accepted', 'follows',
            'user', NEW.following_id,
            '{}'::jsonb,
            'follow_accepted:' || NEW.following_id::TEXT
        );
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_follow_status_change() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_follow_status_notify ON chatty.follows;
CREATE TRIGGER on_follow_status_notify
    AFTER UPDATE OF status ON chatty.follows
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_follow_status_change();

-- ----------------------------------------------------------------------------
-- Triggers: mentions
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.notify_mention()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_author UUID;
BEGIN
    SELECT author_id INTO v_author FROM chatty.posts WHERE id = NEW.post_id;
    PERFORM chatty.push_notification(
        NEW.mentioned_user_id, v_author, 'mention', 'mentions',
        'post', NEW.post_id,
        jsonb_build_object('post_id', NEW.post_id),
        'mention:' || NEW.post_id::TEXT || ':' || NEW.mentioned_user_id::TEXT
    );
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_mention() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_post_mention_notify ON chatty.post_mentions;
CREATE TRIGGER on_post_mention_notify
    AFTER INSERT ON chatty.post_mentions
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_mention();

-- ----------------------------------------------------------------------------
-- Triggers: reposts and quotes
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.notify_repost_or_quote()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_author UUID;
BEGIN
    IF NEW.repost_of IS NOT NULL THEN
        SELECT author_id INTO v_author FROM chatty.posts WHERE id = NEW.repost_of;
        PERFORM chatty.push_notification(
            v_author, NEW.author_id, 'repost', 'reposts', 'post', NEW.id,
            jsonb_build_object('post_id', NEW.id, 'original_post_id', NEW.repost_of),
            'repost:' || NEW.repost_of::TEXT || ':' || NEW.author_id::TEXT
        );
    END IF;
    IF NEW.quoted_post_id IS NOT NULL THEN
        SELECT author_id INTO v_author FROM chatty.posts WHERE id = NEW.quoted_post_id;
        PERFORM chatty.push_notification(
            v_author, NEW.author_id, 'quote', 'reposts', 'post', NEW.id,
            jsonb_build_object('post_id', NEW.id, 'quoted_post_id', NEW.quoted_post_id)
        );
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_repost_or_quote() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_post_repost_quote_notify ON chatty.posts;
CREATE TRIGGER on_post_repost_quote_notify
    AFTER INSERT ON chatty.posts
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_repost_or_quote();

CREATE OR REPLACE FUNCTION chatty.remove_repost_notification()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF OLD.repost_of IS NOT NULL THEN
        DELETE FROM chatty.notifications
        WHERE dedupe_key = 'repost:' || OLD.repost_of::TEXT || ':' || OLD.author_id::TEXT;
    END IF;
    RETURN OLD;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.remove_repost_notification() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_post_delete_remove_repost_notification ON chatty.posts;
CREATE TRIGGER on_post_delete_remove_repost_notification
    AFTER DELETE ON chatty.posts
    FOR EACH ROW EXECUTE FUNCTION chatty.remove_repost_notification();

-- ----------------------------------------------------------------------------
-- Triggers: communities (invitations, join requests, approvals)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.notify_community_invitation()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_name TEXT;
BEGIN
    IF NEW.status = 'pending' THEN
        SELECT name INTO v_name FROM chatty.communities WHERE id = NEW.community_id;
        PERFORM chatty.push_notification(
            NEW.invitee_id, NEW.inviter_id, 'community_invitation', 'communities',
            'community', NEW.community_id,
            jsonb_build_object('invitation_id', NEW.id, 'community_name', v_name),
            'community_invitation:' || NEW.id::TEXT
        );
    ELSIF NEW.status = 'accepted' AND OLD.status = 'pending' THEN
        SELECT name INTO v_name FROM chatty.communities WHERE id = NEW.community_id;
        PERFORM chatty.push_notification(
            NEW.inviter_id, NEW.invitee_id, 'community_approved', 'communities',
            'community', NEW.community_id,
            jsonb_build_object('community_name', v_name),
            'community_invitation_accepted:' || NEW.id::TEXT
        );
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_community_invitation() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_community_invitation_notify ON chatty.community_invitations;
CREATE TRIGGER on_community_invitation_notify
    AFTER INSERT OR UPDATE OF status ON chatty.community_invitations
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_community_invitation();

CREATE OR REPLACE FUNCTION chatty.notify_community_membership()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_owner UUID;
    v_name TEXT;
BEGIN
    SELECT owner_id, name INTO v_owner, v_name FROM chatty.communities WHERE id = NEW.community_id;

    IF TG_OP = 'INSERT' AND NEW.status = 'pending' THEN
        PERFORM chatty.push_notification(
            v_owner, NEW.user_id, 'community_join_request', 'communities',
            'community', NEW.community_id,
            jsonb_build_object('community_id', NEW.community_id, 'community_name', v_name, 'user_id', NEW.user_id),
            'community_join_request:' || NEW.community_id::TEXT || ':' || NEW.user_id::TEXT
        );
    ELSIF TG_OP = 'UPDATE' AND OLD.status = 'pending' AND NEW.status = 'active' THEN
        DELETE FROM chatty.notifications
        WHERE user_id = v_owner
          AND dedupe_key = 'community_join_request:' || NEW.community_id::TEXT || ':' || NEW.user_id::TEXT;
        PERFORM chatty.push_notification(
            NEW.user_id, v_owner, 'community_approved', 'communities',
            'community', NEW.community_id,
            jsonb_build_object('community_id', NEW.community_id, 'community_name', v_name),
            'community_approved:' || NEW.community_id::TEXT
        );
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_community_membership() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_community_membership_notify ON chatty.community_members;
CREATE TRIGGER on_community_membership_notify
    AFTER INSERT OR UPDATE OF status ON chatty.community_members
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_community_membership();

-- ----------------------------------------------------------------------------
-- Trigger: messages (one deduplicated unread notification per conversation)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.notify_message()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_member RECORD;
    v_conv chatty.conversations%ROWTYPE;
    v_preview TEXT;
BEGIN
    SELECT * INTO v_conv FROM chatty.conversations WHERE id = NEW.conversation_id;

    FOR v_member IN
        SELECT m.user_id, m.is_muted
        FROM chatty.conversation_members m
        WHERE m.conversation_id = NEW.conversation_id
          AND m.user_id <> NEW.sender_id
    LOOP
        IF v_member.is_muted THEN
            CONTINUE;
        END IF;
        v_preview := CASE
            WHEN NEW.message_type = 'text' THEN left(NEW.content, 140)
            ELSE 'Sent an attachment'
        END;
        PERFORM chatty.push_notification(
            v_member.user_id, NEW.sender_id, 'message', 'messages',
            'conversation', NEW.conversation_id,
            jsonb_build_object(
                'conversation_id', NEW.conversation_id,
                'message_id', NEW.id,
                'kind', v_conv.kind,
                'title', v_conv.title,
                'preview', v_preview
            ),
            'message:' || NEW.conversation_id::TEXT
        );
    END LOOP;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.notify_message() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_message_notify ON chatty.messages;
CREATE TRIGGER on_message_notify
    AFTER INSERT ON chatty.messages
    FOR EACH ROW EXECUTE FUNCTION chatty.notify_message();

-- ----------------------------------------------------------------------------
-- RPC: mark all read
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.mark_all_notifications_read()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_count INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    UPDATE chatty.notifications SET is_read = TRUE
    WHERE user_id = v_uid AND is_read = FALSE;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.mark_all_notifications_read() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.mark_all_notifications_read()
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- Realtime publication (guarded)
-- ----------------------------------------------------------------------------
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'notifications'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.notifications;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'post_likes'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.post_likes;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'comments'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.comments;
        END IF;
    END IF;
END;
$$;
