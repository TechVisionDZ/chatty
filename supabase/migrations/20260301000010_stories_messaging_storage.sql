-- ============================================================================
-- Migration: 20260301000010_stories_messaging_storage.sql
-- Description:
--   * Stories (image/video, 24h expiry, privacy, viewers)
--   * Direct + group messaging (conversations, members, messages,
--     reactions, read state, attachment metadata)
--   * Storage buckets and path-scoped policies for post media, stories,
--     community media and private message attachments
--   * Realtime publication for messaging tables
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. Small helpers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.try_uuid(p_value TEXT)
RETURNS UUID
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
    IF p_value IS NULL OR p_value !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
        RETURN NULL;
    END IF;
    RETURN p_value::UUID;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.try_uuid(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.try_uuid(TEXT) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 1. Stories
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.stories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    media_type TEXT NOT NULL CHECK (media_type IN ('image', 'video')),
    storage_path TEXT NOT NULL,
    url TEXT NOT NULL CHECK (url ~* '^https?://[^\s]+$'),
    thumbnail_url TEXT,
    caption VARCHAR(300),
    privacy TEXT NOT NULL DEFAULT 'followers' CHECK (privacy IN ('public', 'followers')),
    is_hidden BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL DEFAULT (NOW() + INTERVAL '24 hours')
);
CREATE INDEX IF NOT EXISTS stories_author_expires_idx ON chatty.stories (author_id, expires_at DESC);
CREATE INDEX IF NOT EXISTS stories_expires_idx ON chatty.stories (expires_at);
CREATE INDEX IF NOT EXISTS stories_created_idx ON chatty.stories (created_at DESC);

CREATE TABLE IF NOT EXISTS chatty.story_views (
    story_id UUID NOT NULL REFERENCES chatty.stories(id) ON DELETE CASCADE,
    viewer_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    viewed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (story_id, viewer_id)
);

CREATE OR REPLACE FUNCTION chatty.can_view_story(p_story_id UUID, p_viewer UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM chatty.stories s
        JOIN chatty.profiles pr ON pr.id = s.author_id
        WHERE s.id = p_story_id
          AND s.expires_at > NOW()
          AND (s.is_hidden = FALSE OR pr.id = p_viewer OR chatty.is_moderator(p_viewer))
          AND (pr.id = p_viewer OR chatty.is_blocked_between(p_viewer, s.author_id) = FALSE)
          AND (
              pr.id = p_viewer
              OR (
                  pr.deactivated_at IS NULL
                  AND pr.is_suspended = FALSE
                  AND (
                      (s.privacy = 'public' AND pr.is_private = FALSE)
                      OR chatty.is_accepted_follower(p_viewer, s.author_id)
                  )
              )
          )
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.can_view_story(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_view_story(UUID, UUID)
    TO postgres, anon, authenticated, service_role;

ALTER TABLE chatty.stories ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.story_views ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Stories are viewable when permitted" ON chatty.stories;
CREATE POLICY "Stories are viewable when permitted"
    ON chatty.stories FOR SELECT
    USING (chatty.can_view_story(id, auth.uid()));

DROP POLICY IF EXISTS "Authors can delete their own stories" ON chatty.stories;
CREATE POLICY "Authors can delete their own stories"
    ON chatty.stories FOR DELETE
    TO authenticated
    USING (author_id = auth.uid());

DROP POLICY IF EXISTS "Story viewers are visible to the author and the viewer" ON chatty.story_views;
CREATE POLICY "Story viewers are visible to the author and the viewer"
    ON chatty.story_views FOR SELECT
    USING (
        viewer_id = auth.uid()
        OR EXISTS (SELECT 1 FROM chatty.stories s WHERE s.id = story_views.story_id AND s.author_id = auth.uid())
    );

DROP POLICY IF EXISTS "Users can record their own story views" ON chatty.story_views;
CREATE POLICY "Users can record their own story views"
    ON chatty.story_views FOR INSERT
    TO authenticated
    WITH CHECK (
        viewer_id = auth.uid()
        AND chatty.can_view_story(story_id, auth.uid())
    );

DROP POLICY IF EXISTS "Users can update their own story views" ON chatty.story_views;
CREATE POLICY "Users can update their own story views"
    ON chatty.story_views FOR UPDATE
    TO authenticated
    USING (viewer_id = auth.uid())
    WITH CHECK (viewer_id = auth.uid());

REVOKE ALL ON chatty.stories, chatty.story_views FROM anon, authenticated;
GRANT SELECT, DELETE ON chatty.stories TO authenticated, service_role;
GRANT SELECT ON chatty.stories TO anon;
GRANT SELECT, INSERT, UPDATE ON chatty.story_views TO authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.create_story(
    p_media_type TEXT,
    p_storage_path TEXT,
    p_url TEXT,
    p_thumbnail_url TEXT DEFAULT NULL,
    p_caption TEXT DEFAULT NULL,
    p_privacy TEXT DEFAULT 'followers'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF p_media_type NOT IN ('image', 'video') THEN
        RAISE EXCEPTION 'Unsupported story media type' USING ERRCODE = '22023';
    END IF;
    IF p_storage_path IS NULL OR p_storage_path NOT LIKE v_uid::TEXT || '/%' OR position('..' IN p_storage_path) > 0 THEN
        RAISE EXCEPTION 'Story media path is not owned by the author' USING ERRCODE = '42501';
    END IF;
    IF p_url IS NULL OR p_url !~* '^https?://[^\s]+$' THEN
        RAISE EXCEPTION 'Invalid story media URL' USING ERRCODE = '22023';
    END IF;
    IF p_privacy NOT IN ('public', 'followers') THEN
        RAISE EXCEPTION 'Invalid story privacy' USING ERRCODE = '22023';
    END IF;
    IF p_caption IS NOT NULL AND char_length(p_caption) > 300 THEN
        RAISE EXCEPTION 'Story caption is too long' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.stories (author_id, media_type, storage_path, url, thumbnail_url, caption, privacy)
    VALUES (
        v_uid, p_media_type, p_storage_path, p_url,
        NULLIF(p_thumbnail_url, ''), NULLIF(btrim(COALESCE(p_caption, '')), ''), p_privacy
    )
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_story(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_story(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Messaging tables
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.conversations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    kind TEXT NOT NULL DEFAULT 'direct' CHECK (kind IN ('direct', 'group')),
    title VARCHAR(100),
    created_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    direct_key TEXT UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (
        (kind = 'direct' AND direct_key IS NOT NULL AND title IS NULL)
        OR (kind = 'group' AND direct_key IS NULL AND char_length(btrim(title)) BETWEEN 1 AND 100)
    )
);

CREATE TABLE IF NOT EXISTS chatty.conversation_members (
    conversation_id UUID NOT NULL REFERENCES chatty.conversations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    role TEXT NOT NULL DEFAULT 'member' CHECK (role IN ('owner', 'admin', 'member')),
    joined_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_read_at TIMESTAMPTZ,
    is_muted BOOLEAN NOT NULL DEFAULT FALSE,
    is_archived BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (conversation_id, user_id)
);
CREATE INDEX IF NOT EXISTS conversation_members_user_idx
    ON chatty.conversation_members (user_id, conversation_id);

CREATE TABLE IF NOT EXISTS chatty.messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    conversation_id UUID NOT NULL REFERENCES chatty.conversations(id) ON DELETE CASCADE,
    sender_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    content VARCHAR(4000) NOT NULL DEFAULT '',
    message_type TEXT NOT NULL DEFAULT 'text' CHECK (message_type IN ('text', 'image', 'video', 'file')),
    attachment_path TEXT,
    attachment_url TEXT,
    attachment_name VARCHAR(255),
    attachment_size INTEGER CHECK (attachment_size IS NULL OR attachment_size >= 0),
    attachment_mime VARCHAR(100),
    reply_to_id UUID REFERENCES chatty.messages(id) ON DELETE SET NULL,
    is_hidden BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    edited_at TIMESTAMPTZ,
    deleted_at TIMESTAMPTZ,
    CHECK (
        (message_type = 'text' AND char_length(btrim(content)) BETWEEN 1 AND 4000)
        OR (
            message_type <> 'text'
            AND attachment_path IS NOT NULL
            AND attachment_url IS NOT NULL
            AND char_length(content) <= 4000
        )
    ),
    CHECK (attachment_size IS NULL OR attachment_size <= 26214400)
);
CREATE INDEX IF NOT EXISTS messages_conversation_created_idx
    ON chatty.messages (conversation_id, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS messages_sender_idx ON chatty.messages (sender_id);
CREATE INDEX IF NOT EXISTS messages_content_search_idx
    ON chatty.messages USING gin (to_tsvector('simple', content));

CREATE TABLE IF NOT EXISTS chatty.message_reactions (
    message_id UUID NOT NULL REFERENCES chatty.messages(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    emoji VARCHAR(16) NOT NULL CHECK (char_length(emoji) BETWEEN 1 AND 16),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (message_id, user_id, emoji)
);

-- ----------------------------------------------------------------------------
-- 3. Messaging helpers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.is_conversation_member(p_conversation_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_user_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM chatty.conversation_members m
        WHERE m.conversation_id = p_conversation_id AND m.user_id = p_user_id
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_conversation_member(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_conversation_member(UUID, UUID)
    TO postgres, authenticated, service_role;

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
                       ELSE FALSE
                   END
            FROM chatty.user_preferences up
            WHERE up.user_id = p_recipient_id),
           TRUE
       );
$$;
REVOKE EXECUTE ON FUNCTION chatty.can_message_user(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_message_user(UUID, UUID)
    TO postgres, authenticated, service_role;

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

DROP TRIGGER IF EXISTS enforce_message_protection ON chatty.messages;
CREATE TRIGGER enforce_message_protection
    BEFORE UPDATE ON chatty.messages
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_message_columns();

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
            SELECT CASE up.allow_messages
                       WHEN 'everyone' THEN TRUE
                       WHEN 'followers' THEN chatty.is_accepted_follower(NEW.sender_id, v_other)
                       ELSE FALSE
                   END
            INTO v_allowed
            FROM chatty.user_preferences up
            WHERE up.user_id = v_other;

            IF v_allowed IS FALSE THEN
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

    IF NEW.message_type <> 'text' THEN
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

DROP TRIGGER IF EXISTS validate_message_insert_trigger ON chatty.messages;
CREATE TRIGGER validate_message_insert_trigger
    BEFORE INSERT ON chatty.messages
    FOR EACH ROW EXECUTE FUNCTION chatty.validate_message_insert();

-- ----------------------------------------------------------------------------
-- 4. RLS: messaging
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.conversation_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.message_reactions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Members can view their conversations" ON chatty.conversations;
CREATE POLICY "Members can view their conversations"
    ON chatty.conversations FOR SELECT
    TO authenticated
    USING (chatty.is_conversation_member(id, auth.uid()));

DROP POLICY IF EXISTS "Members can view conversation participants" ON chatty.conversation_members;
CREATE POLICY "Members can view conversation participants"
    ON chatty.conversation_members FOR SELECT
    TO authenticated
    USING (chatty.is_conversation_member(conversation_id, auth.uid()));

DROP POLICY IF EXISTS "Members can update their own membership" ON chatty.conversation_members;
CREATE POLICY "Members can update their own membership"
    ON chatty.conversation_members FOR UPDATE
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "Members can read messages in their conversations" ON chatty.messages;
CREATE POLICY "Members can read messages in their conversations"
    ON chatty.messages FOR SELECT
    TO authenticated
    USING (
        chatty.is_conversation_member(conversation_id, auth.uid())
        AND (is_hidden = FALSE OR sender_id = auth.uid())
    );

DROP POLICY IF EXISTS "Members can send messages as themselves" ON chatty.messages;
CREATE POLICY "Members can send messages as themselves"
    ON chatty.messages FOR INSERT
    TO authenticated
    WITH CHECK (
        sender_id = auth.uid()
        AND chatty.is_conversation_member(conversation_id, auth.uid())
    );

DROP POLICY IF EXISTS "Senders can edit their own messages" ON chatty.messages;
CREATE POLICY "Senders can edit their own messages"
    ON chatty.messages FOR UPDATE
    TO authenticated
    USING (sender_id = auth.uid() AND deleted_at IS NULL)
    WITH CHECK (sender_id = auth.uid());

DROP POLICY IF EXISTS "Senders can delete their own messages" ON chatty.messages;
CREATE POLICY "Senders can delete their own messages"
    ON chatty.messages FOR DELETE
    TO authenticated
    USING (sender_id = auth.uid());

DROP POLICY IF EXISTS "Members can view message reactions" ON chatty.message_reactions;
CREATE POLICY "Members can view message reactions"
    ON chatty.message_reactions FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM chatty.messages m
            WHERE m.id = message_reactions.message_id
              AND chatty.is_conversation_member(m.conversation_id, auth.uid())
        )
    );

DROP POLICY IF EXISTS "Members can add their own message reactions" ON chatty.message_reactions;
CREATE POLICY "Members can add their own message reactions"
    ON chatty.message_reactions FOR INSERT
    TO authenticated
    WITH CHECK (
        user_id = auth.uid()
        AND EXISTS (
            SELECT 1 FROM chatty.messages m
            WHERE m.id = message_reactions.message_id
              AND chatty.is_conversation_member(m.conversation_id, auth.uid())
              AND m.deleted_at IS NULL
              AND m.is_hidden = FALSE
        )
    );

DROP POLICY IF EXISTS "Users can remove their own message reactions" ON chatty.message_reactions;
CREATE POLICY "Users can remove their own message reactions"
    ON chatty.message_reactions FOR DELETE
    TO authenticated
    USING (user_id = auth.uid());

-- Grants: conversations and memberships are created only via RPCs.
REVOKE ALL ON chatty.conversations, chatty.conversation_members FROM anon, authenticated;
GRANT SELECT ON chatty.conversations, chatty.conversation_members TO authenticated, service_role;
GRANT UPDATE (last_read_at, is_muted, is_archived) ON chatty.conversation_members TO authenticated;

REVOKE ALL ON chatty.messages FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON chatty.messages TO authenticated, service_role;
GRANT UPDATE (content) ON chatty.messages TO authenticated;

REVOKE ALL ON chatty.message_reactions FROM anon, authenticated;
GRANT SELECT, INSERT, DELETE ON chatty.message_reactions TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Conversation RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.get_or_create_direct_conversation(target_user_id UUID)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_key TEXT;
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF target_user_id IS NULL OR target_user_id = v_uid THEN
        RAISE EXCEPTION 'Invalid conversation target' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = target_user_id) THEN
        RAISE EXCEPTION 'Profile not found' USING ERRCODE = 'P0002';
    END IF;
    IF NOT chatty.can_message_user(v_uid, target_user_id) THEN
        RAISE EXCEPTION 'This user does not accept messages from you' USING ERRCODE = '42501';
    END IF;

    v_key := LEAST(v_uid::TEXT, target_user_id::TEXT) || ':' || GREATEST(v_uid::TEXT, target_user_id::TEXT);

    INSERT INTO chatty.conversations (kind, created_by, direct_key)
    VALUES ('direct', v_uid, v_key)
    ON CONFLICT (direct_key) DO UPDATE SET direct_key = EXCLUDED.direct_key
    RETURNING id INTO v_id;

    INSERT INTO chatty.conversation_members (conversation_id, user_id, role)
    VALUES (v_id, v_uid, 'member')
    ON CONFLICT (conversation_id, user_id) DO NOTHING;

    INSERT INTO chatty.conversation_members (conversation_id, user_id, role)
    VALUES (v_id, target_user_id, 'member')
    ON CONFLICT (conversation_id, user_id) DO NOTHING;

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_or_create_direct_conversation(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_or_create_direct_conversation(UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.create_group_conversation(
    p_title TEXT,
    p_member_ids UUID[]
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_title TEXT := btrim(COALESCE(p_title, ''));
    v_id UUID;
    v_member UUID;
    v_count INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF char_length(v_title) < 1 OR char_length(v_title) > 100 THEN
        RAISE EXCEPTION 'Group title must be 1-100 characters' USING ERRCODE = '22023';
    END IF;
    IF p_member_ids IS NULL OR COALESCE(array_length(p_member_ids, 1), 0) < 1 THEN
        RAISE EXCEPTION 'A group requires at least one other member' USING ERRCODE = '22023';
    END IF;
    IF array_length(p_member_ids, 1) > 50 THEN
        RAISE EXCEPTION 'A group can have at most 50 members' USING ERRCODE = '22023';
    END IF;

    SELECT COUNT(DISTINCT m) INTO v_count
    FROM unnest(p_member_ids) AS m
    WHERE m IS NOT NULL AND m <> v_uid;
    IF v_count < 1 THEN
        RAISE EXCEPTION 'A group requires at least one other member' USING ERRCODE = '22023';
    END IF;

    FOREACH v_member IN ARRAY p_member_ids LOOP
        IF v_member IS NULL OR v_member = v_uid THEN
            CONTINUE;
        END IF;
        IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = v_member) THEN
            RAISE EXCEPTION 'One of the selected members was not found' USING ERRCODE = 'P0002';
        END IF;
        IF chatty.is_blocked_between(v_uid, v_member) THEN
            RAISE EXCEPTION 'One of the selected members cannot be added to a conversation' USING ERRCODE = '42501';
        END IF;
    END LOOP;

    INSERT INTO chatty.conversations (kind, title, created_by)
    VALUES ('group', v_title, v_uid)
    RETURNING id INTO v_id;

    INSERT INTO chatty.conversation_members (conversation_id, user_id, role)
    VALUES (v_id, v_uid, 'owner');

    FOREACH v_member IN ARRAY p_member_ids LOOP
        IF v_member IS NULL OR v_member = v_uid THEN
            CONTINUE;
        END IF;
        INSERT INTO chatty.conversation_members (conversation_id, user_id, role)
        VALUES (v_id, v_member, 'member')
        ON CONFLICT (conversation_id, user_id) DO NOTHING;
    END LOOP;

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_group_conversation(TEXT, UUID[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_group_conversation(TEXT, UUID[])
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.leave_conversation(p_conversation_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_deleted INTEGER;
    v_remaining INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    DELETE FROM chatty.conversation_members
    WHERE conversation_id = p_conversation_id AND user_id = v_uid;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    IF v_deleted = 0 THEN
        RETURN FALSE;
    END IF;

    SELECT COUNT(*) INTO v_remaining
    FROM chatty.conversation_members WHERE conversation_id = p_conversation_id;
    IF v_remaining = 0 THEN
        DELETE FROM chatty.conversations WHERE id = p_conversation_id;
    END IF;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.leave_conversation(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.leave_conversation(UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.add_conversation_members(
    p_conversation_id UUID,
    p_user_ids UUID[]
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_kind TEXT;
    v_role TEXT;
    v_member UUID;
    v_added INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT c.kind, m.role INTO v_kind, v_role
    FROM chatty.conversations c
    JOIN chatty.conversation_members m ON m.conversation_id = c.id AND m.user_id = v_uid
    WHERE c.id = p_conversation_id;

    IF NOT FOUND OR v_kind <> 'group' OR v_role NOT IN ('owner', 'admin') THEN
        RAISE EXCEPTION 'Not permitted to add members to this conversation' USING ERRCODE = '42501';
    END IF;
    IF p_user_ids IS NULL OR COALESCE(array_length(p_user_ids, 1), 0) < 1 THEN
        RETURN 0;
    END IF;

    FOREACH v_member IN ARRAY p_user_ids LOOP
        IF v_member IS NULL OR v_member = v_uid THEN
            CONTINUE;
        END IF;
        IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = v_member) THEN
            RAISE EXCEPTION 'One of the selected users was not found' USING ERRCODE = 'P0002';
        END IF;
        IF chatty.is_blocked_between(v_uid, v_member) THEN
            RAISE EXCEPTION 'One of the selected users cannot be added' USING ERRCODE = '42501';
        END IF;
        INSERT INTO chatty.conversation_members (conversation_id, user_id, role)
        VALUES (p_conversation_id, v_member, 'member')
        ON CONFLICT (conversation_id, user_id) DO NOTHING;
        IF FOUND THEN
            v_added := v_added + 1;
        END IF;
    END LOOP;
    RETURN v_added;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.add_conversation_members(UUID, UUID[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.add_conversation_members(UUID, UUID[])
    TO postgres, authenticated, service_role;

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
    UPDATE chatty.conversation_members
       SET last_read_at = NOW()
     WHERE conversation_id = p_conversation_id AND user_id = v_uid;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.mark_conversation_read(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.mark_conversation_read(UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.set_conversation_member_role(
    p_conversation_id UUID,
    p_user_id UUID,
    p_role TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_actor_role TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_role NOT IN ('admin', 'member') THEN
        RAISE EXCEPTION 'Invalid role' USING ERRCODE = '22023';
    END IF;
    SELECT role INTO v_actor_role
    FROM chatty.conversation_members
    WHERE conversation_id = p_conversation_id AND user_id = v_uid;
    IF NOT FOUND OR v_actor_role <> 'owner' THEN
        RAISE EXCEPTION 'Only the group owner can change roles' USING ERRCODE = '42501';
    END IF;
    UPDATE chatty.conversation_members
       SET role = p_role
     WHERE conversation_id = p_conversation_id AND user_id = p_user_id AND role <> 'owner';
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_conversation_member_role(UUID, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_conversation_member_role(UUID, UUID, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. Storage buckets and policies
-- ----------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
    ('posts', 'posts', TRUE, 10485760, ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif']),
    ('post-videos', 'post-videos', TRUE, 52428800, ARRAY['video/mp4', 'video/webm', 'video/quicktime']),
    ('stories', 'stories', TRUE, 52428800, ARRAY['image/jpeg', 'image/png', 'image/webp', 'video/mp4', 'video/webm']),
    ('community-media', 'community-media', TRUE, 5242880, ARRAY['image/jpeg', 'image/png', 'image/webp']),
    ('message-media', 'message-media', FALSE, 26214400, ARRAY[
        'image/jpeg', 'image/png', 'image/webp', 'image/gif',
        'video/mp4', 'video/webm',
        'application/pdf', 'text/plain', 'application/zip'
    ])
ON CONFLICT (id) DO UPDATE
    SET public = EXCLUDED.public,
        file_size_limit = EXCLUDED.file_size_limit,
        allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Public read access for post, story and community media" ON storage.objects;
CREATE POLICY "Public read access for post, story and community media"
    ON storage.objects FOR SELECT
    USING (bucket_id IN ('posts', 'post-videos', 'stories', 'community-media'));

DROP POLICY IF EXISTS "Authenticated users upload own public media" ON storage.objects;
CREATE POLICY "Authenticated users upload own public media"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (
        bucket_id IN ('posts', 'post-videos', 'stories', 'community-media')
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
        AND position('..' IN name) = 0
    );

DROP POLICY IF EXISTS "Users update own public media" ON storage.objects;
CREATE POLICY "Users update own public media"
    ON storage.objects FOR UPDATE
    TO authenticated
    USING (
        bucket_id IN ('posts', 'post-videos', 'stories', 'community-media')
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    )
    WITH CHECK (
        bucket_id IN ('posts', 'post-videos', 'stories', 'community-media')
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    );

DROP POLICY IF EXISTS "Users delete own public media" ON storage.objects;
CREATE POLICY "Users delete own public media"
    ON storage.objects FOR DELETE
    TO authenticated
    USING (
        bucket_id IN ('posts', 'post-videos', 'stories', 'community-media')
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    );

-- Private message attachments: path is {sender_id}/{conversation_id}/{filename}
DROP POLICY IF EXISTS "Participants can read message attachments" ON storage.objects;
CREATE POLICY "Participants can read message attachments"
    ON storage.objects FOR SELECT
    TO authenticated
    USING (
        bucket_id = 'message-media'
        AND (
            (storage.foldername(name))[1] = auth.uid()::TEXT
            OR chatty.is_conversation_member(
                chatty.try_uuid((storage.foldername(name))[2]),
                auth.uid()
            )
        )
    );

DROP POLICY IF EXISTS "Members can upload message attachments" ON storage.objects;
CREATE POLICY "Members can upload message attachments"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (
        bucket_id = 'message-media'
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
        AND chatty.is_conversation_member(
            chatty.try_uuid((storage.foldername(name))[2]),
            auth.uid()
        )
        AND position('..' IN name) = 0
    );

DROP POLICY IF EXISTS "Senders can delete message attachments" ON storage.objects;
CREATE POLICY "Senders can delete message attachments"
    ON storage.objects FOR DELETE
    TO authenticated
    USING (
        bucket_id = 'message-media'
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    );

-- ----------------------------------------------------------------------------
-- 7. Realtime publication (guarded: local test clusters have no publication)
-- ----------------------------------------------------------------------------
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'messages'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.messages;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'message_reactions'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.message_reactions;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'conversations'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.conversations;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'conversation_members'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.conversation_members;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'stories'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.stories;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = 'story_views'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.story_views;
        END IF;
    END IF;
END;
$$;
