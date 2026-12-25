-- ============================================================================
-- Migration: 20260301000012_moderation_admin_search_accounts.sql
-- Description: Trust & safety and platform administration:
--   * Reports queue, moderation actions, audit logs, platform settings
--   * Moderator/admin RPCs with server-side role checks and audit trail
--   * Search / discovery RPCs (posts, communities, trending hashtags)
--   * Blocked/muted/follow list RPCs
--   * Account activity, deactivation, deletion and data export
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Tables
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reporter_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    target_type TEXT NOT NULL CHECK (target_type IN ('post', 'comment', 'user', 'message', 'story', 'community')),
    target_id UUID NOT NULL,
    reason TEXT NOT NULL CHECK (reason IN (
        'spam', 'harassment', 'hate', 'violence', 'sexual', 'self_harm',
        'misinformation', 'impersonation', 'other'
    )),
    details VARCHAR(1000),
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved', 'dismissed')),
    resolution TEXT,
    resolved_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    resolved_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS reports_open_unique_idx
    ON chatty.reports (reporter_id, target_type, target_id)
    WHERE status = 'open';
CREATE INDEX IF NOT EXISTS reports_status_created_idx ON chatty.reports (status, created_at DESC);
CREATE INDEX IF NOT EXISTS reports_target_idx ON chatty.reports (target_type, target_id);

CREATE TABLE IF NOT EXISTS chatty.moderation_actions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    moderator_id UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    action TEXT NOT NULL,
    target_type TEXT NOT NULL,
    target_id UUID,
    reason TEXT,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS moderation_actions_created_idx ON chatty.moderation_actions (created_at DESC);

CREATE TABLE IF NOT EXISTS chatty.audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    actor_id UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    action TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id UUID,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS audit_logs_created_idx ON chatty.audit_logs (created_at DESC);

CREATE TABLE IF NOT EXISTS chatty.platform_settings (
    key TEXT PRIMARY KEY CHECK (key ~ '^[a-z0-9_.]{2,60}$'),
    value JSONB NOT NULL,
    description TEXT,
    updated_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO chatty.platform_settings (key, value, description)
VALUES
    ('platform.name', '"Chatty"'::jsonb, 'Display name of the platform'),
    ('platform.registration_open', 'true'::jsonb, 'Whether new registrations are open in the web client'),
    ('platform.max_post_length', '2000'::jsonb, 'Maximum post length enforced by validation'),
    ('platform.max_media_per_post', '4'::jsonb, 'Maximum media attachments per post'),
    ('moderation.auto_hide_reports', '0'::jsonb, 'Reserved: auto-hide threshold (0 = disabled)')
ON CONFLICT (key) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 2. RLS
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.moderation_actions ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.platform_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users see their own reports; moderators see all" ON chatty.reports;
CREATE POLICY "Users see their own reports; moderators see all"
    ON chatty.reports FOR SELECT
    TO authenticated
    USING (reporter_id = auth.uid() OR chatty.is_moderator(auth.uid()) OR chatty.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Moderators view moderation actions" ON chatty.moderation_actions;
CREATE POLICY "Moderators view moderation actions"
    ON chatty.moderation_actions FOR SELECT
    TO authenticated
    USING (chatty.is_moderator(auth.uid()));

DROP POLICY IF EXISTS "Admins view audit logs" ON chatty.audit_logs;
CREATE POLICY "Admins view audit logs"
    ON chatty.audit_logs FOR SELECT
    TO authenticated
    USING (chatty.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Admins view platform settings" ON chatty.platform_settings;
CREATE POLICY "Admins view platform settings"
    ON chatty.platform_settings FOR SELECT
    TO authenticated
    USING (chatty.is_admin(auth.uid()));

REVOKE ALL ON chatty.reports, chatty.moderation_actions, chatty.audit_logs, chatty.platform_settings
    FROM anon, authenticated;
GRANT SELECT ON chatty.reports, chatty.moderation_actions, chatty.audit_logs, chatty.platform_settings
    TO authenticated, service_role;
GRANT ALL ON chatty.reports, chatty.moderation_actions, chatty.audit_logs, chatty.platform_settings
    TO service_role;

-- Moderators can view all profiles (needed for moderation context).
DROP POLICY IF EXISTS "Moderators can view all profiles" ON chatty.profiles;
CREATE POLICY "Moderators can view all profiles"
    ON chatty.profiles FOR SELECT
    TO authenticated
    USING (chatty.is_moderator(auth.uid()));

-- ----------------------------------------------------------------------------
-- 3. Update can_view_post so moderators can see posts from suspended authors
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.can_view_post(p_post_id UUID, p_viewer UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM chatty.posts po
        JOIN chatty.profiles pr ON pr.id = po.author_id
        LEFT JOIN chatty.communities c ON c.id = po.community_id
        WHERE po.id = p_post_id
          AND (
              po.is_hidden = FALSE
              OR pr.id = p_viewer
              OR chatty.is_moderator(p_viewer)
          )
          AND (
              pr.id = p_viewer
              OR chatty.is_moderator(p_viewer)
              OR chatty.is_blocked_between(p_viewer, po.author_id) = FALSE
          )
          AND (
              po.quoted_post_id IS NULL
              OR chatty.can_view_post(po.quoted_post_id, p_viewer)
          )
          AND (
              po.repost_of IS NULL
              OR chatty.can_view_post(po.repost_of, p_viewer)
          )
          AND (
              (
                  po.community_id IS NOT NULL
                  AND c.id IS NOT NULL
                  AND (
                      c.is_private = FALSE
                      OR chatty.is_community_member(po.community_id, p_viewer)
                      OR pr.id = p_viewer
                  )
              )
              OR (
                  po.community_id IS NULL
                  AND (
                      pr.id = p_viewer
                      OR chatty.is_moderator(p_viewer)
                      OR (
                          pr.deactivated_at IS NULL
                          AND pr.is_suspended = FALSE
                          AND (
                              (
                                  po.visibility = 'public'
                                  AND (
                                      pr.is_private = FALSE
                                      OR chatty.is_accepted_follower(p_viewer, pr.id)
                                  )
                              )
                              OR (
                                  po.visibility = 'followers'
                                  AND chatty.is_accepted_follower(p_viewer, pr.id)
                              )
                          )
                      )
                  )
              )
          )
    );
$$;

-- Keep search_users behaviour but exclude suspended/deactivated accounts.
CREATE OR REPLACE FUNCTION chatty.search_users(
    p_query TEXT,
    p_cursor_created_at TIMESTAMPTZ DEFAULT NULL,
    p_cursor_id UUID DEFAULT NULL,
    p_limit INTEGER DEFAULT 20
)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    bio VARCHAR(255),
    avatar_url TEXT,
    is_private BOOLEAN,
    followers_count INTEGER,
    following_count INTEGER,
    relationship_status TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH params AS (
        SELECT
            btrim(COALESCE(p_query, '')) AS term,
            '%' || replace(
                replace(
                    replace(btrim(COALESCE(p_query, '')), '\', '\\'),
                    '%', '\%'
                ),
                '_', '\_'
            ) || '%' AS pattern,
            LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50) AS page_size
    )
    SELECT
        p.id,
        p.username,
        p.display_name,
        p.bio,
        p.avatar_url,
        p.is_private,
        p.followers_count,
        p.following_count,
        COALESCE(f.status, 'none') AS relationship_status,
        p.created_at
    FROM chatty.profiles p
    CROSS JOIN params
    LEFT JOIN chatty.follows f
      ON f.follower_id = auth.uid()
     AND f.following_id = p.id
    WHERE params.term <> ''
      AND auth.uid() IS NOT NULL
      AND p.id <> auth.uid()
      AND p.deactivated_at IS NULL
      AND p.is_suspended = FALSE
      AND NOT chatty.is_blocked_between(auth.uid(), p.id)
      AND (
          NOT p.is_private
          OR chatty.is_accepted_follower(auth.uid(), p.id)
      )
      AND (
          p.username ILIKE params.pattern ESCAPE '\'
          OR p.display_name ILIKE params.pattern ESCAPE '\'
      )
      AND (
          p_cursor_created_at IS NULL
          OR (
              p_cursor_id IS NOT NULL
              AND (p.created_at, p.id) < (p_cursor_created_at, p_cursor_id)
          )
      )
    ORDER BY p.created_at DESC, p.id DESC
    LIMIT (SELECT page_size FROM params);
$$;

-- ----------------------------------------------------------------------------
-- 4. Search / discovery RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.search_posts(
    p_query TEXT DEFAULT NULL,
    p_hashtag TEXT DEFAULT NULL,
    p_cursor_created_at TIMESTAMPTZ DEFAULT NULL,
    p_cursor_id UUID DEFAULT NULL,
    p_limit INTEGER DEFAULT 20
)
RETURNS TABLE (
    id UUID,
    author_id UUID,
    content VARCHAR(2000),
    visibility TEXT,
    community_id UUID,
    repost_of UUID,
    quoted_post_id UUID,
    likes_count INTEGER,
    comments_count INTEGER,
    reposts_count INTEGER,
    created_at TIMESTAMPTZ,
    edited_at TIMESTAMPTZ,
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    author_verified BOOLEAN,
    author_is_private BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH params AS (
        SELECT
            NULLIF(btrim(COALESCE(p_query, '')), '') AS term,
            '%' || replace(
                replace(
                    replace(btrim(COALESCE(p_query, '')), '\', '\\'),
                    '%', '\%'
                ),
                '_', '\_'
            ) || '%' AS pattern,
            NULLIF(lower(ltrim(COALESCE(p_hashtag, ''), '#')), '') AS tag,
            LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50) AS page_size
    )
    SELECT
        po.id, po.author_id, po.content, po.visibility, po.community_id,
        po.repost_of, po.quoted_post_id, po.likes_count, po.comments_count,
        po.reposts_count, po.created_at, po.edited_at,
        pr.username, pr.display_name, pr.avatar_url, pr.verified, pr.is_private
    FROM chatty.posts po
    JOIN chatty.profiles pr ON pr.id = po.author_id
    CROSS JOIN params
    WHERE auth.uid() IS NOT NULL
      AND chatty.can_view_post(po.id, auth.uid())
      AND (po.is_hidden = FALSE)
      AND (
          (params.term IS NULL AND params.tag IS NULL)
          OR (params.term IS NOT NULL AND po.content ILIKE params.pattern ESCAPE '\')
          OR (
              params.tag IS NOT NULL
              AND EXISTS (
                  SELECT 1 FROM chatty.post_hashtags ph
                  JOIN chatty.hashtags h ON h.id = ph.hashtag_id
                  WHERE ph.post_id = po.id AND h.tag = params.tag
              )
          )
      )
      AND (
          p_cursor_created_at IS NULL
          OR (
              p_cursor_id IS NOT NULL
              AND (po.created_at, po.id) < (p_cursor_created_at, p_cursor_id)
          )
      )
    ORDER BY po.created_at DESC, po.id DESC
    LIMIT (SELECT page_size FROM params);
$$;
REVOKE EXECUTE ON FUNCTION chatty.search_posts(TEXT, TEXT, TIMESTAMPTZ, UUID, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.search_posts(TEXT, TEXT, TIMESTAMPTZ, UUID, INTEGER)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.search_communities(p_query TEXT DEFAULT NULL, p_limit INTEGER DEFAULT 20)
RETURNS TABLE (
    id UUID,
    slug VARCHAR(40),
    name VARCHAR(80),
    description VARCHAR(1000),
    avatar_url TEXT,
    cover_url TEXT,
    is_private BOOLEAN,
    members_count INTEGER,
    created_at TIMESTAMPTZ,
    is_member BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH params AS (
        SELECT
            btrim(COALESCE(p_query, '')) AS term,
            '%' || replace(
                replace(
                    replace(btrim(COALESCE(p_query, '')), '\', '\\'),
                    '%', '\%'
                ),
                '_', '\_'
            ) || '%' AS pattern,
            LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50) AS page_size
    )
    SELECT
        c.id, c.slug, c.name, c.description, c.avatar_url, c.cover_url,
        c.is_private, c.members_count, c.created_at,
        (auth.uid() IS NOT NULL AND chatty.is_community_member(c.id, auth.uid())) AS is_member
    FROM chatty.communities c
    CROSS JOIN params
    WHERE (
            c.is_private = FALSE
            OR (auth.uid() IS NOT NULL AND chatty.is_community_member(c.id, auth.uid()))
            OR chatty.is_moderator(auth.uid())
          )
      AND (
          auth.uid() IS NULL
          OR chatty.is_blocked_between(auth.uid(), c.owner_id) = FALSE
      )
      AND (
          params.term = ''
          OR c.name ILIKE params.pattern ESCAPE '\'
          OR c.slug ILIKE params.pattern ESCAPE '\'
          OR c.description ILIKE params.pattern ESCAPE '\'
      )
    ORDER BY c.members_count DESC, c.created_at DESC, c.id DESC
    LIMIT (SELECT page_size FROM params);
$$;
REVOKE EXECUTE ON FUNCTION chatty.search_communities(TEXT, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.search_communities(TEXT, INTEGER)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.trending_hashtags(
    p_limit INTEGER DEFAULT 10,
    p_window_hours INTEGER DEFAULT 168
)
RETURNS TABLE (tag VARCHAR(50), post_count BIGINT)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT h.tag, COUNT(DISTINCT po.id) AS post_count
    FROM chatty.post_hashtags ph
    JOIN chatty.hashtags h ON h.id = ph.hashtag_id
    JOIN chatty.posts po ON po.id = ph.post_id
    WHERE auth.uid() IS NOT NULL
      AND po.created_at >= NOW() - make_interval(hours => LEAST(GREATEST(COALESCE(p_window_hours, 168), 1), 720))
      AND po.is_hidden = FALSE
      AND chatty.can_view_post(po.id, auth.uid())
    GROUP BY h.tag
    ORDER BY post_count DESC, h.tag ASC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 10), 1), 30);
$$;
REVOKE EXECUTE ON FUNCTION chatty.trending_hashtags(INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.trending_hashtags(INTEGER, INTEGER)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Relationship list RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.get_follow_list(
    p_user_id UUID,
    p_kind TEXT DEFAULT 'followers',
    p_limit INTEGER DEFAULT 100
)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT,
    bio VARCHAR(255),
    is_private BOOLEAN,
    verified BOOLEAN,
    is_following BOOLEAN,
    followed_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_kind NOT IN ('followers', 'following') THEN
        RAISE EXCEPTION 'Invalid list kind' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM chatty.profiles p
        WHERE p.id = p_user_id
          AND p.deactivated_at IS NULL
          AND (
              p.is_private = FALSE
              OR p.id = auth.uid()
              OR chatty.is_accepted_follower(auth.uid(), p.id)
              OR chatty.is_moderator(auth.uid())
          )
    ) THEN
        RAISE EXCEPTION 'Profile not found' USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT
        p.id, p.username, p.display_name, p.avatar_url, p.bio, p.is_private, p.verified,
        EXISTS (
            SELECT 1 FROM chatty.follows mine
            WHERE mine.follower_id = auth.uid()
              AND mine.following_id = p.id
              AND mine.status = 'accepted'
        ) AS is_following,
        f.created_at AS followed_at
    FROM chatty.follows f
    JOIN chatty.profiles p
      ON p.id = CASE WHEN p_kind = 'followers' THEN f.follower_id ELSE f.following_id END
    WHERE f.status = 'accepted'
      AND (CASE WHEN p_kind = 'followers' THEN f.following_id ELSE f.follower_id END) = p_user_id
      AND NOT chatty.is_blocked_between(auth.uid(), p.id)
      AND p.deactivated_at IS NULL
      AND p.is_suspended = FALSE
    ORDER BY f.created_at DESC, p.id DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_follow_list(UUID, TEXT, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_follow_list(UUID, TEXT, INTEGER)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_blocked_users()
RETURNS TABLE (id UUID, username VARCHAR(30), display_name VARCHAR(50), avatar_url TEXT, blocked_at TIMESTAMPTZ)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p.id, p.username, p.display_name, p.avatar_url, b.created_at
    FROM chatty.blocks b
    JOIN chatty.profiles p ON p.id = b.blocked_id
    WHERE auth.uid() IS NOT NULL AND b.blocker_id = auth.uid()
    ORDER BY b.created_at DESC;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_blocked_users() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_blocked_users()
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_muted_users()
RETURNS TABLE (id UUID, username VARCHAR(30), display_name VARCHAR(50), avatar_url TEXT, muted_at TIMESTAMPTZ)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p.id, p.username, p.display_name, p.avatar_url, m.created_at
    FROM chatty.mutes m
    JOIN chatty.profiles p ON p.id = m.muted_id
    WHERE auth.uid() IS NOT NULL AND m.muter_id = auth.uid()
    ORDER BY m.created_at DESC;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_muted_users() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_muted_users()
    TO postgres, authenticated, service_role;

-- Mute / unmute RPCs (mutes already have RLS; RPCs add block/account checks + notifications cleanup)
CREATE OR REPLACE FUNCTION chatty.mute_user(target_user_id UUID)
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
    IF target_user_id IS NULL OR target_user_id = v_uid THEN
        RAISE EXCEPTION 'Invalid mute target' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = target_user_id) THEN
        RAISE EXCEPTION 'Profile not found' USING ERRCODE = 'P0002';
    END IF;
    INSERT INTO chatty.mutes (muter_id, muted_id)
    VALUES (v_uid, target_user_id)
    ON CONFLICT (muter_id, muted_id) DO NOTHING;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.mute_user(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.mute_user(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.unmute_user(target_user_id UUID)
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
    DELETE FROM chatty.mutes WHERE muter_id = v_uid AND muted_id = target_user_id;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.unmute_user(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.unmute_user(UUID) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. Reporting and moderation RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.report_content(
    p_target_type TEXT,
    p_target_id UUID,
    p_reason TEXT,
    p_details TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_id UUID;
    v_author UUID;
    v_post_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_target_type NOT IN ('post', 'comment', 'user', 'message', 'story', 'community') THEN
        RAISE EXCEPTION 'Invalid report target type' USING ERRCODE = '22023';
    END IF;
    IF p_reason NOT IN ('spam', 'harassment', 'hate', 'violence', 'sexual', 'self_harm', 'misinformation', 'impersonation', 'other') THEN
        RAISE EXCEPTION 'Invalid report reason' USING ERRCODE = '22023';
    END IF;
    IF p_details IS NOT NULL AND char_length(p_details) > 1000 THEN
        RAISE EXCEPTION 'Report details are too long' USING ERRCODE = '22023';
    END IF;

    -- Verify the target exists and is visible to the reporter.
    IF p_target_type = 'post' THEN
        IF NOT chatty.can_view_post(p_target_id, v_uid) THEN
            RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002';
        END IF;
        SELECT author_id INTO v_author FROM chatty.posts WHERE id = p_target_id;
    ELSIF p_target_type = 'comment' THEN
        SELECT c.author_id, c.post_id INTO v_author, v_post_id
        FROM chatty.comments c
        WHERE c.id = p_target_id AND chatty.can_view_post(c.post_id, v_uid);
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002';
        END IF;
    ELSIF p_target_type = 'user' THEN
        IF p_target_id = v_uid OR NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_target_id) THEN
            RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
        END IF;
        v_author := p_target_id;
    ELSIF p_target_type = 'message' THEN
        IF NOT EXISTS (
            SELECT 1 FROM chatty.messages m
            WHERE m.id = p_target_id
              AND chatty.is_conversation_member(m.conversation_id, v_uid)
        ) THEN
            RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002';
        END IF;
        SELECT m.sender_id INTO v_author FROM chatty.messages m WHERE m.id = p_target_id;
    ELSIF p_target_type = 'story' THEN
        IF NOT chatty.can_view_story(p_target_id, v_uid) THEN
            RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002';
        END IF;
        SELECT s.author_id INTO v_author FROM chatty.stories s WHERE s.id = p_target_id;
    ELSIF p_target_type = 'community' THEN
        IF NOT chatty.can_view_community(p_target_id, v_uid) THEN
            RAISE EXCEPTION 'Community not found' USING ERRCODE = 'P0002';
        END IF;
        SELECT c.owner_id INTO v_author FROM chatty.communities c WHERE c.id = p_target_id;
    END IF;

    IF v_author = v_uid AND p_target_type = 'user' THEN
        RAISE EXCEPTION 'You cannot report yourself' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.reports (reporter_id, target_type, target_id, reason, details)
    VALUES (v_uid, p_target_type, p_target_id, p_reason, NULLIF(btrim(COALESCE(p_details, '')), ''))
    ON CONFLICT (reporter_id, target_type, target_id) WHERE status = 'open' DO NOTHING
    RETURNING id INTO v_id;

    IF v_id IS NULL THEN
        SELECT r.id INTO v_id
        FROM chatty.reports r
        WHERE r.reporter_id = v_uid AND r.target_type = p_target_type
          AND r.target_id = p_target_id AND r.status = 'open';
    END IF;

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.report_content(TEXT, UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.report_content(TEXT, UUID, TEXT, TEXT)
    TO postgres, authenticated, service_role;

-- Internal: apply or remove a suspension and write audit trail.
CREATE OR REPLACE FUNCTION chatty.apply_user_suspension(
    p_actor_id UUID,
    p_user_id UUID,
    p_suspended BOOLEAN,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_previous TEXT;
BEGIN
    IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;
    IF p_suspended AND p_user_id = p_actor_id THEN
        RAISE EXCEPTION 'You cannot suspend your own account' USING ERRCODE = '22023';
    END IF;
    IF p_suspended AND chatty.is_admin(p_user_id) AND NOT chatty.is_admin(p_actor_id) THEN
        RAISE EXCEPTION 'Moderators cannot suspend administrators' USING ERRCODE = '42501';
    END IF;

    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);

    UPDATE chatty.profiles
       SET is_suspended = COALESCE(p_suspended, FALSE),
           suspended_at = CASE WHEN p_suspended THEN NOW() ELSE NULL END,
           suspended_reason = CASE WHEN p_suspended THEN NULLIF(btrim(COALESCE(p_reason, '')), '') ELSE NULL END
     WHERE id = p_user_id;

    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (
        p_actor_id,
        CASE WHEN p_suspended THEN 'suspend_user' ELSE 'unsuspend_user' END,
        'user', p_user_id, p_reason, jsonb_build_object('suspended', p_suspended)
    );

    PERFORM chatty.push_notification(
        p_user_id, p_actor_id, 'moderation', 'system', 'user', p_user_id,
        jsonb_build_object('action', CASE WHEN p_suspended THEN 'suspended' ELSE 'reinstated' END,
                           'reason', p_reason),
        'moderation:suspension:' || p_user_id::TEXT || ':' || NOW()::TEXT
    );

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.apply_user_suspension(UUID, UUID, BOOLEAN, TEXT) FROM PUBLIC;

CREATE OR REPLACE FUNCTION chatty.moderate_set_user_suspension(
    p_user_id UUID,
    p_suspended BOOLEAN,
    p_reason TEXT DEFAULT NULL
)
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
    IF NOT chatty.is_moderator(v_uid) THEN
        RAISE EXCEPTION 'Moderator role required' USING ERRCODE = '42501';
    END IF;
    PERFORM chatty.apply_user_suspension(v_uid, p_user_id, p_suspended, p_reason);
    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, CASE WHEN p_suspended THEN 'moderation.suspend_user' ELSE 'moderation.unsuspend_user' END,
            'user', p_user_id, jsonb_build_object('reason', p_reason));
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.moderate_set_user_suspension(UUID, BOOLEAN, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.moderate_set_user_suspension(UUID, BOOLEAN, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.moderate_set_content_hidden(
    p_target_type TEXT,
    p_target_id UUID,
    p_hidden BOOLEAN,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_updated INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_moderator(v_uid) THEN
        RAISE EXCEPTION 'Moderator role required' USING ERRCODE = '42501';
    END IF;

    IF p_target_type = 'post' THEN
        UPDATE chatty.posts SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
    ELSIF p_target_type = 'comment' THEN
        UPDATE chatty.comments SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
    ELSIF p_target_type = 'story' THEN
        UPDATE chatty.stories SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
    ELSIF p_target_type = 'message' THEN
        UPDATE chatty.messages SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
    ELSE
        RAISE EXCEPTION 'Unsupported moderation target type' USING ERRCODE = '22023';
    END IF;

    IF v_updated = 0 THEN
        RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, CASE WHEN p_hidden THEN 'hide_content' ELSE 'restore_content' END,
            p_target_type, p_target_id, p_reason, jsonb_build_object('hidden', p_hidden));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, CASE WHEN p_hidden THEN 'moderation.hide_content' ELSE 'moderation.restore_content' END,
            p_target_type, p_target_id, jsonb_build_object('reason', p_reason));

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.moderate_set_content_hidden(TEXT, UUID, BOOLEAN, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.moderate_set_content_hidden(TEXT, UUID, BOOLEAN, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.moderate_resolve_report(
    p_report_id UUID,
    p_resolution TEXT,
    p_note TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_report chatty.reports%ROWTYPE;
    v_author UUID;
    v_action TEXT := 'none';
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_moderator(v_uid) THEN
        RAISE EXCEPTION 'Moderator role required' USING ERRCODE = '42501';
    END IF;
    IF p_resolution NOT IN ('dismissed', 'resolved_no_action', 'content_removed', 'user_suspended') THEN
        RAISE EXCEPTION 'Invalid resolution' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_report FROM chatty.reports WHERE id = p_report_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Report not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_report.status <> 'open' THEN
        RAISE EXCEPTION 'Report has already been resolved' USING ERRCODE = '22023';
    END IF;

    IF p_resolution = 'content_removed' THEN
        IF v_report.target_type = 'post' THEN
            UPDATE chatty.posts SET is_hidden = TRUE WHERE id = v_report.target_id;
            SELECT author_id INTO v_author FROM chatty.posts WHERE id = v_report.target_id;
            v_action := 'hide_content';
        ELSIF v_report.target_type = 'comment' THEN
            UPDATE chatty.comments SET is_hidden = TRUE WHERE id = v_report.target_id;
            SELECT author_id INTO v_author FROM chatty.comments WHERE id = v_report.target_id;
            v_action := 'hide_content';
        ELSIF v_report.target_type = 'story' THEN
            UPDATE chatty.stories SET is_hidden = TRUE WHERE id = v_report.target_id;
            SELECT author_id INTO v_author FROM chatty.stories WHERE id = v_report.target_id;
            v_action := 'hide_content';
        ELSIF v_report.target_type = 'message' THEN
            UPDATE chatty.messages SET is_hidden = TRUE WHERE id = v_report.target_id;
            SELECT sender_id INTO v_author FROM chatty.messages WHERE id = v_report.target_id;
            v_action := 'hide_content';
        ELSIF v_report.target_type = 'community' THEN
            v_action := 'community_flagged';
        END IF;
    ELSIF p_resolution = 'user_suspended' THEN
        IF v_report.target_type = 'user' THEN
            v_author := v_report.target_id;
        ELSIF v_report.target_type = 'post' THEN
            SELECT author_id INTO v_author FROM chatty.posts WHERE id = v_report.target_id;
        ELSIF v_report.target_type = 'comment' THEN
            SELECT author_id INTO v_author FROM chatty.comments WHERE id = v_report.target_id;
        ELSIF v_report.target_type = 'story' THEN
            SELECT author_id INTO v_author FROM chatty.stories WHERE id = v_report.target_id;
        ELSIF v_report.target_type = 'message' THEN
            SELECT sender_id INTO v_author FROM chatty.messages WHERE id = v_report.target_id;
        END IF;
        IF v_author IS NOT NULL THEN
            PERFORM chatty.apply_user_suspension(v_uid, v_author, TRUE, p_note);
            v_action := 'suspend_user';
        END IF;
    END IF;

    UPDATE chatty.reports
       SET status = CASE WHEN p_resolution = 'dismissed' THEN 'dismissed' ELSE 'resolved' END,
           resolution = p_resolution,
           resolved_by = v_uid,
           resolved_at = NOW()
     WHERE id = p_report_id;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, v_action, v_report.target_type, v_report.target_id, p_note,
            jsonb_build_object('report_id', p_report_id, 'resolution', p_resolution));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'moderation.resolve_report', 'report', p_report_id,
            jsonb_build_object('resolution', p_resolution, 'note', p_note, 'action', v_action));

    PERFORM chatty.push_notification(
        v_report.reporter_id, v_uid, 'moderation', 'system', 'report', p_report_id,
        jsonb_build_object('resolution', p_resolution),
        'moderation:report:' || p_report_id::TEXT
    );

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.moderate_resolve_report(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.moderate_resolve_report(UUID, TEXT, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_moderation_reports(
    p_status TEXT DEFAULT 'open',
    p_limit INTEGER DEFAULT 50
)
RETURNS TABLE (
    id UUID,
    reporter_id UUID,
    reporter_username VARCHAR(30),
    target_type TEXT,
    target_id UUID,
    reason TEXT,
    details VARCHAR(1000),
    status TEXT,
    resolution TEXT,
    created_at TIMESTAMPTZ,
    resolved_at TIMESTAMPTZ,
    target_author_id UUID,
    target_author_username VARCHAR(30),
    target_preview TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        r.id,
        r.reporter_id,
        rp.username,
        r.target_type,
        r.target_id,
        r.reason,
        r.details,
        r.status,
        r.resolution,
        r.created_at,
        r.resolved_at,
        CASE r.target_type
            WHEN 'post' THEN (SELECT p.author_id FROM chatty.posts p WHERE p.id = r.target_id)
            WHEN 'comment' THEN (SELECT c.author_id FROM chatty.comments c WHERE c.id = r.target_id)
            WHEN 'story' THEN (SELECT s.author_id FROM chatty.stories s WHERE s.id = r.target_id)
            WHEN 'message' THEN (SELECT m.sender_id FROM chatty.messages m WHERE m.id = r.target_id)
            WHEN 'community' THEN (SELECT c.owner_id FROM chatty.communities c WHERE c.id = r.target_id)
            WHEN 'user' THEN r.target_id
        END AS target_author_id,
        CASE r.target_type
            WHEN 'post' THEN (SELECT p.username FROM chatty.posts po JOIN chatty.profiles p ON p.id = po.author_id WHERE po.id = r.target_id)
            WHEN 'comment' THEN (SELECT p.username FROM chatty.comments co JOIN chatty.profiles p ON p.id = co.author_id WHERE co.id = r.target_id)
            WHEN 'story' THEN (SELECT p.username FROM chatty.stories st JOIN chatty.profiles p ON p.id = st.author_id WHERE st.id = r.target_id)
            WHEN 'message' THEN (SELECT p.username FROM chatty.messages me JOIN chatty.profiles p ON p.id = me.sender_id WHERE me.id = r.target_id)
            WHEN 'community' THEN (SELECT p.username FROM chatty.communities cm JOIN chatty.profiles p ON p.id = cm.owner_id WHERE cm.id = r.target_id)
            WHEN 'user' THEN (SELECT p.username FROM chatty.profiles p WHERE p.id = r.target_id)
        END AS target_author_username,
        CASE r.target_type
            WHEN 'post' THEN (SELECT left(po.content, 200) FROM chatty.posts po WHERE po.id = r.target_id)
            WHEN 'comment' THEN (SELECT left(co.content, 200) FROM chatty.comments co WHERE co.id = r.target_id)
            WHEN 'story' THEN (SELECT COALESCE(st.caption, st.url) FROM chatty.stories st WHERE st.id = r.target_id)
            WHEN 'message' THEN (SELECT COALESCE(NULLIF(left(me.content, 200), ''), me.attachment_name, 'Attachment') FROM chatty.messages me WHERE me.id = r.target_id)
            WHEN 'community' THEN (SELECT cm.name || ' (/' || cm.slug || ')' FROM chatty.communities cm WHERE cm.id = r.target_id)
            WHEN 'user' THEN (SELECT p.username::TEXT FROM chatty.profiles p WHERE p.id = r.target_id)
        END AS target_preview
    FROM chatty.reports r
    JOIN chatty.profiles rp ON rp.id = r.reporter_id
    WHERE chatty.is_moderator(auth.uid())
      AND (p_status IS NULL OR p_status = '' OR r.status = p_status)
    ORDER BY r.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_moderation_reports(TEXT, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_moderation_reports(TEXT, INTEGER)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 7. Admin RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.admin_set_role(
    p_user_id UUID,
    p_role TEXT,
    p_grant BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_admin_count INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_role NOT IN ('admin', 'moderator') THEN
        RAISE EXCEPTION 'Invalid role' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;

    IF p_grant THEN
        INSERT INTO chatty.user_roles (user_id, role, granted_by)
        VALUES (p_user_id, p_role, v_uid)
        ON CONFLICT (user_id, role) DO NOTHING;
    ELSE
        IF p_role = 'admin' THEN
            SELECT COUNT(*) INTO v_admin_count FROM chatty.user_roles WHERE role = 'admin';
            IF v_admin_count <= 1 AND EXISTS (
                SELECT 1 FROM chatty.user_roles WHERE user_id = p_user_id AND role = 'admin'
            ) THEN
                RAISE EXCEPTION 'Cannot remove the last administrator' USING ERRCODE = '42501';
            END IF;
        END IF;
        DELETE FROM chatty.user_roles WHERE user_id = p_user_id AND role = p_role;
    END IF;

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, CASE WHEN p_grant THEN 'admin.grant_role' ELSE 'admin.revoke_role' END,
            'user', p_user_id, jsonb_build_object('role', p_role));

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_set_role(UUID, TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_set_role(UUID, TEXT, BOOLEAN)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_set_setting(
    p_key TEXT,
    p_value JSONB
)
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
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_key !~ '^[a-z0-9_.]{2,60}$' OR p_value IS NULL THEN
        RAISE EXCEPTION 'Invalid setting' USING ERRCODE = '22023';
    END IF;
    INSERT INTO chatty.platform_settings (key, value, updated_by, updated_at)
    VALUES (p_key, p_value, v_uid, NOW())
    ON CONFLICT (key) DO UPDATE
        SET value = EXCLUDED.value, updated_by = EXCLUDED.updated_by, updated_at = NOW();
    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.set_setting', 'setting', NULL, jsonb_build_object('key', p_key, 'value', p_value));
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_set_setting(TEXT, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_set_setting(TEXT, JSONB)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_list_users(
    p_query TEXT DEFAULT NULL,
    p_limit INTEGER DEFAULT 50
)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    email TEXT,
    avatar_url TEXT,
    is_private BOOLEAN,
    is_suspended BOOLEAN,
    suspended_reason TEXT,
    deactivated_at TIMESTAMPTZ,
    verified BOOLEAN,
    followers_count INTEGER,
    created_at TIMESTAMPTZ,
    last_active_at TIMESTAMPTZ,
    roles TEXT[]
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        p.id, p.username, p.display_name, u.email, p.avatar_url, p.is_private,
        p.is_suspended, p.suspended_reason, p.deactivated_at, p.verified,
        p.followers_count, p.created_at, p.last_active_at,
        COALESCE(
            (SELECT array_agg(r.role ORDER BY r.role) FROM chatty.user_roles r WHERE r.user_id = p.id),
            ARRAY[]::TEXT[]
        ) AS roles
    FROM chatty.profiles p
    LEFT JOIN auth.users u ON u.id = p.id
    WHERE chatty.is_admin(auth.uid())
      AND (
          p_query IS NULL OR btrim(p_query) = ''
          OR p.username ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
          OR p.display_name ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
          OR u.email ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
      )
    ORDER BY p.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_list_users(TEXT, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_list_users(TEXT, INTEGER)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_dashboard_stats()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_result JSONB;
BEGIN
    IF auth.uid() IS NULL OR NOT chatty.is_admin(auth.uid()) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;

    SELECT jsonb_build_object(
        'users_total', (SELECT COUNT(*) FROM chatty.profiles),
        'users_active_7d', (SELECT COUNT(*) FROM chatty.profiles WHERE last_active_at >= NOW() - INTERVAL '7 days'),
        'users_suspended', (SELECT COUNT(*) FROM chatty.profiles WHERE is_suspended),
        'users_deactivated', (SELECT COUNT(*) FROM chatty.profiles WHERE deactivated_at IS NOT NULL),
        'posts_total', (SELECT COUNT(*) FROM chatty.posts WHERE repost_of IS NULL),
        'posts_hidden', (SELECT COUNT(*) FROM chatty.posts WHERE is_hidden),
        'comments_total', (SELECT COUNT(*) FROM chatty.comments),
        'communities_total', (SELECT COUNT(*) FROM chatty.communities),
        'stories_active', (SELECT COUNT(*) FROM chatty.stories WHERE expires_at > NOW() AND NOT is_hidden),
        'messages_total', (SELECT COUNT(*) FROM chatty.messages),
        'reports_open', (SELECT COUNT(*) FROM chatty.reports WHERE status = 'open'),
        'reports_total', (SELECT COUNT(*) FROM chatty.reports),
        'roles', COALESCE((SELECT jsonb_object_agg(role, cnt) FROM (
            SELECT role, COUNT(*) AS cnt FROM chatty.user_roles GROUP BY role
        ) s), '{}'::jsonb),
        'generated_at', NOW()
    ) INTO v_result;
    RETURN v_result;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_dashboard_stats() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_dashboard_stats()
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_list_audit_logs(p_limit INTEGER DEFAULT 100)
RETURNS TABLE (
    id UUID, actor_id UUID, actor_username VARCHAR(30), action TEXT,
    entity_type TEXT, entity_id UUID, metadata JSONB, created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT a.id, a.actor_id, p.username, a.action, a.entity_type, a.entity_id, a.metadata, a.created_at
    FROM chatty.audit_logs a
    LEFT JOIN chatty.profiles p ON p.id = a.actor_id
    WHERE chatty.is_admin(auth.uid())
    ORDER BY a.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 500);
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_list_audit_logs(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_list_audit_logs(INTEGER)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_list_moderation_actions(p_limit INTEGER DEFAULT 100)
RETURNS TABLE (
    id UUID, moderator_id UUID, moderator_username VARCHAR(30), action TEXT,
    target_type TEXT, target_id UUID, reason TEXT, metadata JSONB, created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT a.id, a.moderator_id, p.username, a.action, a.target_type, a.target_id, a.reason, a.metadata, a.created_at
    FROM chatty.moderation_actions a
    LEFT JOIN chatty.profiles p ON p.id = a.moderator_id
    WHERE chatty.is_moderator(auth.uid())
    ORDER BY a.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 500);
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_list_moderation_actions(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_list_moderation_actions(INTEGER)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 8. Account management RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.touch_activity()
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_previous TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RETURN FALSE;
    END IF;
    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);
    UPDATE chatty.profiles SET last_active_at = NOW() WHERE id = v_uid;
    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.touch_activity() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.touch_activity() TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.deactivate_my_account()
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_previous TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);
    UPDATE chatty.profiles SET deactivated_at = NOW() WHERE id = v_uid;
    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);
    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'account.deactivate', 'user', v_uid, '{}'::jsonb);
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.deactivate_my_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.deactivate_my_account() TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.reactivate_my_account()
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_previous TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);
    UPDATE chatty.profiles SET deactivated_at = NULL WHERE id = v_uid;
    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);
    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'account.reactivate', 'user', v_uid, '{}'::jsonb);
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.reactivate_my_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.reactivate_my_account() TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.delete_my_account()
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

    -- Removing the auth user cascades through chatty.profiles and all
    -- user-owned content (posts, comments, messages, sessions, etc.).
    DELETE FROM auth.users WHERE id = v_uid;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account not found' USING ERRCODE = 'P0002';
    END IF;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_my_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_my_account() TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.export_my_data()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_result JSONB;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT jsonb_build_object(
        'exported_at', NOW(),
        'profile', (SELECT to_jsonb(p) FROM chatty.profiles p WHERE p.id = v_uid),
        'preferences', (SELECT to_jsonb(up) FROM chatty.user_preferences up WHERE up.user_id = v_uid),
        'notification_preferences', COALESCE((
            SELECT jsonb_agg(to_jsonb(np)) FROM chatty.notification_preferences np WHERE np.user_id = v_uid
        ), '[]'::jsonb),
        'posts', COALESCE((
            SELECT jsonb_agg(jsonb_build_object(
                'post', to_jsonb(po),
                'media', COALESCE((SELECT jsonb_agg(to_jsonb(pm)) FROM chatty.post_media pm WHERE pm.post_id = po.id), '[]'::jsonb),
                'poll_options', COALESCE((SELECT jsonb_agg(to_jsonb(po2)) FROM chatty.poll_options po2 WHERE po2.post_id = po.id), '[]'::jsonb)
            ) ORDER BY po.created_at DESC)
            FROM chatty.posts po WHERE po.author_id = v_uid
        ), '[]'::jsonb),
        'comments', COALESCE((
            SELECT jsonb_agg(to_jsonb(c) ORDER BY c.created_at DESC)
            FROM chatty.comments c WHERE c.author_id = v_uid
        ), '[]'::jsonb),
        'likes', COALESCE((
            SELECT jsonb_agg(to_jsonb(l) ORDER BY l.created_at DESC)
            FROM chatty.post_likes l WHERE l.user_id = v_uid
        ), '[]'::jsonb),
        'bookmarks', COALESCE((
            SELECT jsonb_agg(to_jsonb(b) ORDER BY b.created_at DESC)
            FROM chatty.bookmarks b WHERE b.user_id = v_uid
        ), '[]'::jsonb),
        'bookmark_collections', COALESCE((
            SELECT jsonb_agg(to_jsonb(bc)) FROM chatty.bookmark_collections bc WHERE bc.user_id = v_uid
        ), '[]'::jsonb),
        'following', COALESCE((
            SELECT jsonb_agg(to_jsonb(f)) FROM chatty.follows f WHERE f.follower_id = v_uid
        ), '[]'::jsonb),
        'followers', COALESCE((
            SELECT jsonb_agg(to_jsonb(f)) FROM chatty.follows f WHERE f.following_id = v_uid
        ), '[]'::jsonb),
        'blocks', COALESCE((
            SELECT jsonb_agg(to_jsonb(bl)) FROM chatty.blocks bl WHERE bl.blocker_id = v_uid
        ), '[]'::jsonb),
        'mutes', COALESCE((
            SELECT jsonb_agg(to_jsonb(m)) FROM chatty.mutes m WHERE m.muter_id = v_uid
        ), '[]'::jsonb),
        'stories', COALESCE((
            SELECT jsonb_agg(to_jsonb(s) ORDER BY s.created_at DESC)
            FROM chatty.stories s WHERE s.author_id = v_uid
        ), '[]'::jsonb),
        'community_memberships', COALESCE((
            SELECT jsonb_agg(to_jsonb(cm) ORDER BY cm.joined_at DESC)
            FROM chatty.community_members cm WHERE cm.user_id = v_uid
        ), '[]'::jsonb),
        'messages_sent', COALESCE((
            SELECT jsonb_agg(to_jsonb(me) ORDER BY me.created_at DESC)
            FROM chatty.messages me WHERE me.sender_id = v_uid
        ), '[]'::jsonb),
        'reports_submitted', COALESCE((
            SELECT jsonb_agg(to_jsonb(r) ORDER BY r.created_at DESC)
            FROM chatty.reports r WHERE r.reporter_id = v_uid
        ), '[]'::jsonb),
        'preferences_updated', (SELECT up.updated_at FROM chatty.user_preferences up WHERE up.user_id = v_uid)
    ) INTO v_result;

    RETURN v_result;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.export_my_data() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.export_my_data() TO postgres, authenticated, service_role;
