-- ============================================================================
-- Migration: 20260301000023_friends_hiding_messaging_privacy.sql
-- Description:
--   * Explicit friend request workflow (send / accept / reject / cancel /
--     remove / list friends) layered on top of the existing follow graph.
--   * Hidden users (user-initiated content filtering without blocking).
--   * Private messaging privacy options: everyone / followers / friends /
--     nobody, enforced server-side for direct and group conversations.
--   * Typing indicators, delivered/read receipts, presence lookup.
--   * Shared Chatty content messages (posts, shorts, listings, jobs).
--   * Notification types/groups required by the new social features.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. Notification types and groups
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.notifications DROP CONSTRAINT IF EXISTS notifications_type_check;
ALTER TABLE chatty.notifications ADD CONSTRAINT notifications_type_check CHECK (type IN (
    'follow', 'follow_request', 'follow_accepted', 'like', 'comment', 'reply',
    'mention', 'repost', 'quote', 'message', 'community_invitation',
    'community_join_request', 'community_approved', 'community_role',
    'system', 'moderation',
    'friend_request', 'friend_accepted', 'friend_rejected',
    'job_application', 'job_application_status', 'report_alert', 'verification'
));
ALTER TABLE chatty.notifications DROP CONSTRAINT IF EXISTS notifications_group_type_check;
ALTER TABLE chatty.notifications ADD CONSTRAINT notifications_group_type_check CHECK (group_type IN (
    'follows', 'likes', 'comments', 'mentions', 'reposts', 'messages', 'communities', 'system',
    'friends', 'jobs', 'moderation'
));
ALTER TABLE chatty.notification_preferences DROP CONSTRAINT IF EXISTS notification_preferences_group_type_check;
ALTER TABLE chatty.notification_preferences ADD CONSTRAINT notification_preferences_group_type_check CHECK (group_type IN (
    'follows', 'likes', 'comments', 'mentions', 'reposts', 'messages', 'communities', 'system',
    'friends', 'jobs', 'moderation'
));

-- ----------------------------------------------------------------------------
-- 1. Friend requests
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.friend_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    requester_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    recipient_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'rejected', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    responded_at TIMESTAMPTZ,
    UNIQUE (requester_id, recipient_id),
    CHECK (requester_id <> recipient_id)
);
CREATE INDEX IF NOT EXISTS friend_requests_recipient_idx
    ON chatty.friend_requests (recipient_id, status, created_at DESC);
CREATE INDEX IF NOT EXISTS friend_requests_requester_idx
    ON chatty.friend_requests (requester_id, status, created_at DESC);

ALTER TABLE chatty.friend_requests ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Participants can view friend requests" ON chatty.friend_requests;
CREATE POLICY "Participants can view friend requests"
    ON chatty.friend_requests FOR SELECT
    TO authenticated
    USING (requester_id = auth.uid() OR recipient_id = auth.uid());

REVOKE ALL ON chatty.friend_requests FROM anon, authenticated;
GRANT SELECT ON chatty.friend_requests TO authenticated, service_role;
GRANT ALL ON chatty.friend_requests TO service_role;

-- Friends are either accepted explicit friend requests or reciprocal follows.
CREATE OR REPLACE FUNCTION chatty.are_friends(user_a UUID, user_b UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT user_a IS NOT NULL AND user_b IS NOT NULL AND user_a <> user_b
       AND (
           EXISTS (
               SELECT 1 FROM chatty.friend_requests fr
               WHERE fr.status = 'accepted'
                 AND (
                     (fr.requester_id = user_a AND fr.recipient_id = user_b)
                     OR (fr.requester_id = user_b AND fr.recipient_id = user_a)
                 )
           )
           OR (
               EXISTS (
                   SELECT 1 FROM chatty.follows
                   WHERE follower_id = user_a AND following_id = user_b AND status = 'accepted'
               )
               AND EXISTS (
                   SELECT 1 FROM chatty.follows
                   WHERE follower_id = user_b AND following_id = user_a AND status = 'accepted'
               )
           )
       );
$$;
REVOKE EXECUTE ON FUNCTION chatty.are_friends(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.are_friends(UUID, UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.send_friend_request(p_target_id UUID)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_id UUID;
    v_reverse RECORD;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_target_id IS NULL OR p_target_id = v_uid THEN
        RAISE EXCEPTION 'Invalid friend target' USING ERRCODE = '22023';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_target_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;
    IF chatty.is_blocked_between(v_uid, p_target_id) THEN
        RAISE EXCEPTION 'Interaction is not permitted' USING ERRCODE = '42501';
    END IF;
    IF chatty.are_friends(v_uid, p_target_id) THEN
        RETURN NULL;
    END IF;

    -- If the target already sent a pending request, accept it instead.
    SELECT * INTO v_reverse FROM chatty.friend_requests
    WHERE requester_id = p_target_id AND recipient_id = v_uid AND status = 'pending'
    FOR UPDATE;
    IF FOUND THEN
        -- Auto-accept is intentionally NOT done silently; the caller should
        -- respond to the incoming request. Return the existing request id.
        RETURN v_reverse.id;
    END IF;

    INSERT INTO chatty.friend_requests (requester_id, recipient_id, status, created_at, responded_at)
    VALUES (v_uid, p_target_id, 'pending', NOW(), NULL)
    ON CONFLICT (requester_id, recipient_id) DO UPDATE
        SET status = 'pending', created_at = NOW(), responded_at = NULL
        WHERE chatty.friend_requests.status <> 'accepted'
    RETURNING id INTO v_id;

    IF v_id IS NOT NULL THEN
        PERFORM chatty.push_notification(
            p_target_id, v_uid, 'friend_request', 'friends', 'friend_request', v_id,
            jsonb_build_object('requester_id', v_uid),
            'friend_request:' || v_id::TEXT
        );
    END IF;
    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.send_friend_request(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.send_friend_request(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.respond_friend_request(p_request_id UUID, p_accept BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_req chatty.friend_requests%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO v_req FROM chatty.friend_requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Friend request not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_req.recipient_id <> v_uid THEN
        RAISE EXCEPTION 'Only the recipient can respond to this friend request' USING ERRCODE = '42501';
    END IF;
    IF v_req.status <> 'pending' THEN
        RAISE EXCEPTION 'Friend request is no longer pending' USING ERRCODE = '22023';
    END IF;
    IF p_accept AND chatty.is_blocked_between(v_uid, v_req.requester_id) THEN
        RAISE EXCEPTION 'Interaction is not permitted' USING ERRCODE = '42501';
    END IF;

    UPDATE chatty.friend_requests
       SET status = CASE WHEN COALESCE(p_accept, FALSE) THEN 'accepted' ELSE 'rejected' END,
           responded_at = NOW()
     WHERE id = p_request_id;

    IF COALESCE(p_accept, FALSE) THEN
        -- An accepted friend request supersedes any reverse pending request.
        DELETE FROM chatty.friend_requests
         WHERE requester_id = v_uid AND recipient_id = v_req.requester_id AND status <> 'accepted';
        PERFORM chatty.push_notification(
            v_req.requester_id, v_uid, 'friend_accepted', 'friends', 'user', v_uid,
            '{}'::jsonb, 'friend_accepted:' || v_uid::TEXT || ':' || v_req.requester_id::TEXT
        );
    END IF;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.respond_friend_request(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.respond_friend_request(UUID, BOOLEAN) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.cancel_friend_request(p_target_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    DELETE FROM chatty.friend_requests
     WHERE requester_id = v_uid AND recipient_id = p_target_id AND status = 'pending';
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.cancel_friend_request(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.cancel_friend_request(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.remove_friend(p_target_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_deleted INTEGER := 0;
    v_count INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    DELETE FROM chatty.friend_requests
     WHERE status = 'accepted'
       AND ((requester_id = v_uid AND recipient_id = p_target_id)
         OR (requester_id = p_target_id AND recipient_id = v_uid));
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    -- Also clear reciprocal follows so the relationship is fully removed.
    DELETE FROM chatty.follows
     WHERE (follower_id = v_uid AND following_id = p_target_id)
        OR (follower_id = p_target_id AND following_id = v_uid);
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_deleted > 0 OR v_count > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.remove_friend(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.remove_friend(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.friend_status(p_target_id UUID)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT CASE
        WHEN auth.uid() IS NULL OR p_target_id IS NULL THEN 'none'
        WHEN chatty.are_friends(auth.uid(), p_target_id) THEN 'friends'
        WHEN EXISTS (
            SELECT 1 FROM chatty.friend_requests
            WHERE requester_id = auth.uid() AND recipient_id = p_target_id AND status = 'pending'
        ) THEN 'pending_out'
        WHEN EXISTS (
            SELECT 1 FROM chatty.friend_requests
            WHERE requester_id = p_target_id AND recipient_id = auth.uid() AND status = 'pending'
        ) THEN 'pending_in'
        ELSE 'none'
    END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.friend_status(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.friend_status(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_friend_requests()
RETURNS TABLE (
    id UUID,
    requester_id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT,
    verified BOOLEAN,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT fr.id, p.id, p.username, p.display_name, p.avatar_url, p.verified, fr.created_at
    FROM chatty.friend_requests fr
    JOIN chatty.profiles p ON p.id = fr.requester_id
    WHERE fr.recipient_id = auth.uid() AND fr.status = 'pending'
    ORDER BY fr.created_at DESC
    LIMIT 200;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_friend_requests() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_friend_requests() TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_friends(p_user_id UUID DEFAULT NULL)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT,
    verified BOOLEAN,
    is_vip BOOLEAN,
    vip_title TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_target UUID := COALESCE(p_user_id, auth.uid());
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF v_target <> v_uid AND EXISTS (
        SELECT 1 FROM chatty.profiles WHERE id = v_target AND is_private
    ) AND NOT chatty.are_friends(v_uid, v_target) THEN
        RETURN;
    END IF;

    RETURN QUERY
    SELECT p.id, p.username, p.display_name, p.avatar_url, p.verified, p.is_vip, p.vip_title
    FROM chatty.friend_requests fr
    JOIN chatty.profiles p ON p.id = CASE
        WHEN fr.requester_id = v_target THEN fr.recipient_id ELSE fr.requester_id END
    WHERE fr.status = 'accepted'
      AND (fr.requester_id = v_target OR fr.recipient_id = v_target)
      AND NOT chatty.is_blocked_between(v_uid, p.id)
    UNION
    SELECT p.id, p.username, p.display_name, p.avatar_url, p.verified, p.is_vip, p.vip_title
    FROM chatty.follows f1
    JOIN chatty.follows f2 ON f2.follower_id = f1.following_id AND f2.following_id = f1.follower_id
    JOIN chatty.profiles p ON p.id = f1.following_id
    WHERE f1.follower_id = v_target AND f1.status = 'accepted' AND f2.status = 'accepted'
      AND NOT chatty.is_blocked_between(v_uid, p.id)
      AND NOT EXISTS (
          SELECT 1 FROM chatty.friend_requests fr2
          WHERE fr2.status IN ('accepted', 'rejected')
            AND ((fr2.requester_id = v_target AND fr2.recipient_id = p.id)
              OR (fr2.requester_id = p.id AND fr2.recipient_id = v_target))
      );
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_friends(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_friends(UUID) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Hidden users
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.hidden_users (
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    hidden_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, hidden_id),
    CHECK (user_id <> hidden_id)
);

ALTER TABLE chatty.hidden_users ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users manage their own hidden list" ON chatty.hidden_users;
CREATE POLICY "Users manage their own hidden list"
    ON chatty.hidden_users FOR ALL
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

REVOKE ALL ON chatty.hidden_users FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON chatty.hidden_users TO authenticated, service_role;
GRANT ALL ON chatty.hidden_users TO service_role;

CREATE OR REPLACE FUNCTION chatty.is_user_hidden(p_viewer UUID, p_author UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_viewer IS NOT NULL AND p_author IS NOT NULL AND EXISTS (
        SELECT 1 FROM chatty.hidden_users h
        WHERE h.user_id = p_viewer AND h.hidden_id = p_author
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_user_hidden(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_user_hidden(UUID, UUID) TO postgres, authenticated, service_role;

-- Convenience overload for the currently authenticated viewer.
CREATE OR REPLACE FUNCTION chatty.is_user_hidden(p_target_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT chatty.is_user_hidden(auth.uid(), p_target_id);
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_user_hidden(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_user_hidden(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.hide_user(p_target_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_target_id IS NULL OR p_target_id = v_uid THEN
        RAISE EXCEPTION 'Invalid user' USING ERRCODE = '22023';
    END IF;
    INSERT INTO chatty.hidden_users (user_id, hidden_id)
    VALUES (v_uid, p_target_id)
    ON CONFLICT (user_id, hidden_id) DO NOTHING;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.hide_user(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.hide_user(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.unhide_user(p_target_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    DELETE FROM chatty.hidden_users WHERE user_id = v_uid AND hidden_id = p_target_id;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.unhide_user(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.unhide_user(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_hidden_users()
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT,
    hidden_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p.id, p.username, p.display_name, p.avatar_url, h.created_at
    FROM chatty.hidden_users h
    JOIN chatty.profiles p ON p.id = h.hidden_id
    WHERE h.user_id = auth.uid()
    ORDER BY h.created_at DESC
    LIMIT 200;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_hidden_users() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_hidden_users() TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Messaging privacy options (everyone / followers / friends / nobody)
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.user_preferences DROP CONSTRAINT IF EXISTS user_preferences_allow_messages_check;
ALTER TABLE chatty.user_preferences
    ADD CONSTRAINT user_preferences_allow_messages_check
    CHECK (allow_messages IN ('everyone', 'followers', 'friends', 'nobody'));

CREATE OR REPLACE FUNCTION chatty.can_message_user(p_sender_id UUID, p_recipient_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_sender_id IS NOT NULL
       AND p_recipient_id IS NOT NULL
       AND p_sender_id <> p_recipient_id
       AND NOT chatty.is_blocked_between(p_sender_id, p_recipient_id)
       AND NOT chatty.is_account_blocked(p_sender_id)
       AND NOT chatty.is_account_blocked(p_recipient_id)
       AND COALESCE(
           (SELECT CASE up.allow_messages
                       WHEN 'everyone' THEN TRUE
                       WHEN 'followers' THEN chatty.is_accepted_follower(p_sender_id, p_recipient_id)
                       WHEN 'friends' THEN chatty.are_friends(p_sender_id, p_recipient_id)
                       ELSE FALSE
                   END
            FROM chatty.user_preferences up
            WHERE up.user_id = p_recipient_id),
           TRUE
       );
$$;
REVOKE EXECUTE ON FUNCTION chatty.can_message_user(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_message_user(UUID, UUID) TO postgres, authenticated, service_role;

-- Shared Chatty content in messages.
ALTER TABLE chatty.messages
    ADD COLUMN IF NOT EXISTS shared_type TEXT,
    ADD COLUMN IF NOT EXISTS shared_id UUID;

DO $$
DECLARE
    v_con RECORD;
BEGIN
    FOR v_con IN
        SELECT conname FROM pg_constraint
        WHERE conrelid = 'chatty.messages'::regclass AND contype = 'c'
          AND (pg_get_constraintdef(oid) ILIKE '%message_type%')
    LOOP
        EXECUTE format('ALTER TABLE chatty.messages DROP CONSTRAINT %I', v_con.conname);
    END LOOP;
END $$;

ALTER TABLE chatty.messages
    ADD CONSTRAINT messages_type_check
    CHECK (message_type IN ('text', 'image', 'video', 'file', 'shared'));
ALTER TABLE chatty.messages
    ADD CONSTRAINT messages_payload_check CHECK (
        (message_type = 'text' AND char_length(btrim(content)) BETWEEN 1 AND 4000)
        OR (message_type IN ('image', 'video', 'file')
            AND attachment_path IS NOT NULL AND attachment_url IS NOT NULL
            AND char_length(content) <= 4000)
        OR (message_type = 'shared'
            AND shared_type IN ('post', 'short', 'marketplace_listing', 'job')
            AND shared_id IS NOT NULL
            AND char_length(content) <= 4000)
    );

CREATE OR REPLACE FUNCTION chatty.protect_message_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role' THEN
        NEW.edited_at := NOW();
        RETURN NEW;
    END IF;
    NEW.id := OLD.id;
    NEW.conversation_id := OLD.conversation_id;
    NEW.sender_id := OLD.sender_id;
    NEW.message_type := OLD.message_type;
    NEW.attachment_path := OLD.attachment_path;
    NEW.attachment_url := OLD.attachment_url;
    NEW.attachment_name := OLD.attachment_name;
    NEW.attachment_size := OLD.attachment_size;
    NEW.attachment_mime := OLD.attachment_mime;
    NEW.shared_type := OLD.shared_type;
    NEW.shared_id := OLD.shared_id;
    NEW.reply_to_id := OLD.reply_to_id;
    NEW.is_hidden := OLD.is_hidden;
    NEW.created_at := OLD.created_at;
    NEW.deleted_at := OLD.deleted_at;
    IF NEW.content IS DISTINCT FROM OLD.content THEN
        NEW.edited_at := NOW();
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_message_columns() FROM PUBLIC;

CREATE OR REPLACE FUNCTION chatty.validate_message_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_kind TEXT;
    v_other UUID;
    v_allowed BOOLEAN;
BEGIN
    IF NOT chatty.is_conversation_member(NEW.conversation_id, NEW.sender_id) THEN
        RAISE EXCEPTION 'Sender is not a member of this conversation' USING ERRCODE = '42501';
    END IF;
    IF chatty.is_account_blocked(NEW.sender_id) THEN
        RAISE EXCEPTION 'Account is not permitted to send messages' USING ERRCODE = '42501';
    END IF;

    SELECT kind INTO v_kind FROM chatty.conversations WHERE id = NEW.conversation_id;

    IF v_kind = 'direct' THEN
        SELECT user_id INTO v_other
        FROM chatty.conversation_members
        WHERE conversation_id = NEW.conversation_id AND user_id <> NEW.sender_id
        LIMIT 1;

        IF v_other IS NOT NULL THEN
            IF chatty.is_blocked_between(NEW.sender_id, v_other) THEN
                RAISE EXCEPTION 'Interaction is not permitted' USING ERRCODE = '42501';
            END IF;
            IF NOT chatty.can_message_user(NEW.sender_id, v_other) THEN
                RAISE EXCEPTION 'This user does not accept messages from you' USING ERRCODE = '42501';
            END IF;
        END IF;
    END IF;

    IF NEW.reply_to_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM chatty.messages m
        WHERE m.id = NEW.reply_to_id AND m.conversation_id = NEW.conversation_id
    ) THEN
        RAISE EXCEPTION 'Reply target must belong to the same conversation' USING ERRCODE = '22023';
    END IF;

    IF NEW.message_type IN ('image', 'video', 'file') THEN
        IF NEW.attachment_path IS NULL
           OR NEW.attachment_path NOT LIKE NEW.sender_id::TEXT || '/%'
           OR position('..' IN NEW.attachment_path) > 0 THEN
            RAISE EXCEPTION 'Attachment path is not owned by the sender' USING ERRCODE = '42501';
        END IF;
    END IF;

    UPDATE chatty.conversations SET updated_at = NOW() WHERE id = NEW.conversation_id;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.validate_message_insert() FROM PUBLIC;

-- ----------------------------------------------------------------------------
-- 4. Typing indicators and message receipts
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.conversation_typing (
    conversation_id UUID NOT NULL REFERENCES chatty.conversations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (conversation_id, user_id)
);
ALTER TABLE chatty.conversation_typing ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Members can view typing indicators" ON chatty.conversation_typing;
CREATE POLICY "Members can view typing indicators"
    ON chatty.conversation_typing FOR SELECT
    TO authenticated
    USING (chatty.is_conversation_member(conversation_id, auth.uid()));
REVOKE ALL ON chatty.conversation_typing FROM anon, authenticated;
GRANT SELECT ON chatty.conversation_typing TO authenticated, service_role;
GRANT ALL ON chatty.conversation_typing TO service_role;

CREATE OR REPLACE FUNCTION chatty.set_typing(p_conversation_id UUID, p_is_typing BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_conversation_member(p_conversation_id, v_uid) THEN
        RAISE EXCEPTION 'Conversation not found' USING ERRCODE = '42501';
    END IF;
    IF COALESCE(p_is_typing, FALSE) THEN
        INSERT INTO chatty.conversation_typing (conversation_id, user_id, updated_at)
        VALUES (p_conversation_id, v_uid, NOW())
        ON CONFLICT (conversation_id, user_id) DO UPDATE SET updated_at = NOW();
    ELSE
        DELETE FROM chatty.conversation_typing
         WHERE conversation_id = p_conversation_id AND user_id = v_uid;
    END IF;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_typing(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_typing(UUID, BOOLEAN) TO postgres, authenticated, service_role;

CREATE TABLE IF NOT EXISTS chatty.message_receipts (
    message_id UUID NOT NULL REFERENCES chatty.messages(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    delivered_at TIMESTAMPTZ,
    read_at TIMESTAMPTZ,
    PRIMARY KEY (message_id, user_id)
);
ALTER TABLE chatty.message_receipts ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Members view receipts for their conversations" ON chatty.message_receipts;
CREATE POLICY "Members view receipts for their conversations"
    ON chatty.message_receipts FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM chatty.messages m
            JOIN chatty.conversation_members cm
              ON cm.conversation_id = m.conversation_id AND cm.user_id = auth.uid()
            WHERE m.id = message_receipts.message_id
        )
    );
REVOKE ALL ON chatty.message_receipts FROM anon, authenticated;
GRANT SELECT ON chatty.message_receipts TO authenticated, service_role;
GRANT ALL ON chatty.message_receipts TO service_role;

CREATE OR REPLACE FUNCTION chatty.mark_conversation_delivered(p_conversation_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_count INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_conversation_member(p_conversation_id, v_uid) THEN
        RAISE EXCEPTION 'Conversation not found' USING ERRCODE = '42501';
    END IF;
    INSERT INTO chatty.message_receipts (message_id, user_id, delivered_at)
    SELECT m.id, v_uid, NOW()
    FROM chatty.messages m
    WHERE m.conversation_id = p_conversation_id AND m.sender_id <> v_uid
    ON CONFLICT (message_id, user_id) DO UPDATE
        SET delivered_at = COALESCE(chatty.message_receipts.delivered_at, NOW());
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.mark_conversation_delivered(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.mark_conversation_delivered(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.mark_conversation_read(p_conversation_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_conversation_member(p_conversation_id, v_uid) THEN
        RAISE EXCEPTION 'Conversation not found' USING ERRCODE = '42501';
    END IF;
    UPDATE chatty.conversation_members
       SET last_read_at = NOW()
     WHERE conversation_id = p_conversation_id AND user_id = v_uid;
    INSERT INTO chatty.message_receipts (message_id, user_id, delivered_at, read_at)
    SELECT m.id, v_uid, NOW(), NOW()
    FROM chatty.messages m
    WHERE m.conversation_id = p_conversation_id AND m.sender_id <> v_uid
    ON CONFLICT (message_id, user_id) DO UPDATE
        SET delivered_at = COALESCE(chatty.message_receipts.delivered_at, NOW()),
            read_at = NOW();
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.mark_conversation_read(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.mark_conversation_read(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_user_presence(p_user_id UUID)
RETURNS TIMESTAMPTZ
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT CASE
        WHEN p_user_id IS NULL THEN NULL
        WHEN p_user_id = auth.uid() THEN (SELECT last_active_at FROM chatty.profiles WHERE id = p_user_id)
        WHEN COALESCE((SELECT show_activity_status FROM chatty.user_preferences WHERE user_id = p_user_id), FALSE)
            AND NOT chatty.is_blocked_between(auth.uid(), p_user_id)
            THEN (SELECT last_active_at FROM chatty.profiles WHERE id = p_user_id)
        ELSE NULL
    END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_user_presence(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_user_presence(UUID) TO postgres, authenticated, service_role;

-- Realtime for typing indicators and receipts (guarded).
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'conversation_typing'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.conversation_typing;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'message_receipts'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.message_receipts;
        END IF;
    END IF;
END $$;
