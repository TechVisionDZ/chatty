-- ============================================================================
-- Migration: 20260301000015_profile_privacy_and_paging.sql
-- Description: Profile privacy view and self-profile RPC, final community
--              role-hierarchy functions, cursor feed pagination RPC, and
--              cursor community-search pagination. Additive only; not applied
--              remotely by the build.
--
-- Rollback:
--   DROP FUNCTION IF EXISTS chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID);
--   DROP FUNCTION IF EXISTS chatty.get_my_profile();
--   DROP VIEW IF EXISTS chatty.profiles_public;
--   GRANT SELECT ON chatty.profiles TO anon, authenticated, service_role;
--   Re-run search_communities from migration 000012 and the community
--   functions from migration 000008 to restore previous definitions.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Public profile view exposing only approved public columns.
--    - Owned by postgres and uses security_barrier. Row visibility is
--      implemented in the WHERE clause because the view is not
--      security_invoker.
--    - Location is returned only when the owner allows it, or to the owner.
--    - The direct table SELECT privilege for authenticated users is limited
--      to the same public columns, so location and moderation columns cannot
--      be read from chatty.profiles directly.
-- ----------------------------------------------------------------------------
DROP VIEW IF EXISTS chatty.profiles_public;

CREATE VIEW chatty.profiles_public WITH (security_barrier = true, security_invoker = false) AS
SELECT
    p.id,
    p.username,
    p.display_name,
    p.bio,
    p.avatar_url,
    p.cover_url,
    p.is_private,
    p.followers_count,
    p.following_count,
    p.website,
    CASE
        WHEN p.location_visible OR p.id = auth.uid() THEN p.location
        ELSE NULL
    END AS location,
    p.verified,
    p.created_at,
    p.updated_at
FROM chatty.profiles p
WHERE
    NOT chatty.is_blocked_between(auth.uid(), p.id)
    AND (
        auth.uid() = p.id
        OR chatty.is_moderator(auth.uid())
        OR (
            p.deactivated_at IS NULL
            AND p.is_suspended = FALSE
            AND (
                NOT p.is_private
                OR chatty.is_accepted_follower(auth.uid(), p.id)
            )
        )
    );

-- Remove full-table SELECT from client roles. Authenticated clients keep
-- column-level SELECT only on public columns. Location and location_visible
-- are intentionally excluded: owners read them through get_my_profile().
REVOKE SELECT ON chatty.profiles FROM anon, authenticated;
GRANT SELECT (id, username, display_name, bio, avatar_url, cover_url, is_private,
              followers_count, following_count, website, verified, created_at, updated_at)
    ON chatty.profiles TO authenticated;

-- The view itself is accessible to clients. The view owner owns the
-- underlying SELECT privilege, so the WHERE clause above is the row gate.
GRANT SELECT ON chatty.profiles_public TO anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. SECURITY DEFINER RPC that returns the signed-in user's own private
--    profile columns. Other callers receive no row.
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.get_my_profile();

CREATE OR REPLACE FUNCTION chatty.get_my_profile()
RETURNS TABLE (
    id UUID,
    username TEXT,
    display_name TEXT,
    bio TEXT,
    avatar_url TEXT,
    cover_url TEXT,
    website TEXT,
    location TEXT,
    location_visible BOOLEAN,
    is_private BOOLEAN,
    verified BOOLEAN,
    followers_count INTEGER,
    following_count INTEGER,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    is_suspended BOOLEAN,
    suspended_reason TEXT,
    suspended_at TIMESTAMPTZ,
    deactivated_at TIMESTAMPTZ,
    last_active_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        p.id,
        p.username,
        p.display_name,
        p.bio,
        p.avatar_url,
        p.cover_url,
        p.website,
        p.location,
        p.location_visible,
        p.is_private,
        p.verified,
        p.followers_count,
        p.following_count,
        p.created_at,
        p.updated_at,
        p.is_suspended,
        p.suspended_reason,
        p.suspended_at,
        p.deactivated_at,
        p.last_active_at
    FROM chatty.profiles p
    WHERE p.id = auth.uid();
$$;

REVOKE EXECUTE ON FUNCTION chatty.get_my_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_my_profile() TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Final community role-hierarchy functions.
--    These definitions replace the earlier versions from migrations 000008
--    and 000014 for all three RPCs.
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.set_community_member_role(UUID, UUID, TEXT);

CREATE OR REPLACE FUNCTION chatty.set_community_member_role(
    p_community_id UUID,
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
    v_target_role TEXT;
    v_caller_community_role TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_role NOT IN ('admin', 'moderator', 'member') THEN
        RAISE EXCEPTION 'Invalid role' USING ERRCODE = '22023';
    END IF;
    IF p_user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot change your own role' USING ERRCODE = '42501';
    END IF;

    SELECT role INTO v_target_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id AND status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner role cannot be changed' USING ERRCODE = '42501';
    END IF;

    SELECT role INTO v_caller_community_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = v_uid AND status = 'active';

    -- Platform admin: any non-owner target.
    IF chatty.is_admin(v_uid) THEN
        NULL;
    -- Community owner: any non-owner target.
    ELSIF v_caller_community_role = 'owner' THEN
        NULL;
    -- Community admin: moderators and members only.
    ELSIF v_caller_community_role = 'admin' THEN
        IF v_target_role NOT IN ('moderator', 'member') THEN
            RAISE EXCEPTION 'Administrators cannot change other administrator roles' USING ERRCODE = '42501';
        END IF;
    -- Community moderator or platform moderator: members only.
    ELSIF v_caller_community_role = 'moderator' OR chatty.is_moderator(v_uid) THEN
        IF v_target_role <> 'member' THEN
            RAISE EXCEPTION 'Moderators can only change regular member roles' USING ERRCODE = '42501';
        END IF;
    ELSE
        RAISE EXCEPTION 'Not permitted to change community roles' USING ERRCODE = '42501';
    END IF;

    UPDATE chatty.community_members
       SET role = p_role
     WHERE community_id = p_community_id AND user_id = p_user_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_community_member_role(UUID, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_community_member_role(UUID, UUID, TEXT)
    TO postgres, authenticated, service_role;

DROP FUNCTION IF EXISTS chatty.set_community_ban(UUID, UUID, BOOLEAN);

CREATE OR REPLACE FUNCTION chatty.set_community_ban(
    p_community_id UUID,
    p_user_id UUID,
    p_banned BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_caller_community_role TEXT;
    v_target_role TEXT;
    v_target_status TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT role, status INTO v_target_role, v_target_status
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner cannot be banned' USING ERRCODE = '42501';
    END IF;

    SELECT role INTO v_caller_community_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = v_uid AND status = 'active';

    -- Platform admin or community owner: any non-owner target.
    IF chatty.is_admin(v_uid) OR v_caller_community_role = 'owner' THEN
        NULL;
    -- Community admin: moderators and members.
    ELSIF v_caller_community_role = 'admin' THEN
        IF v_target_role NOT IN ('moderator', 'member') THEN
            RAISE EXCEPTION 'Administrators cannot moderate other administrators' USING ERRCODE = '42501';
        END IF;
    -- Community moderator or platform moderator: members only.
    ELSIF v_caller_community_role = 'moderator' OR chatty.is_moderator(v_uid) THEN
        IF v_target_role <> 'member' THEN
            RAISE EXCEPTION 'Moderators can only moderate regular members' USING ERRCODE = '42501';
        END IF;
    ELSE
        RAISE EXCEPTION 'Not permitted to moderate this community' USING ERRCODE = '42501';
    END IF;

    IF p_banned THEN
        UPDATE chatty.community_members
           SET status = 'banned', role = 'member'
         WHERE community_id = p_community_id AND user_id = p_user_id;
    ELSE
        DELETE FROM chatty.community_members
        WHERE community_id = p_community_id
          AND user_id = p_user_id
          AND status = 'banned';
    END IF;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_community_ban(UUID, UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_community_ban(UUID, UUID, BOOLEAN)
    TO postgres, authenticated, service_role;

DROP FUNCTION IF EXISTS chatty.remove_community_member(UUID, UUID);

CREATE OR REPLACE FUNCTION chatty.remove_community_member(
    p_community_id UUID,
    p_user_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_caller_community_role TEXT;
    v_target_role TEXT;
    v_deleted INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT role INTO v_target_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner cannot be removed' USING ERRCODE = '42501';
    END IF;

    -- Self-removal is allowed.
    IF p_user_id <> v_uid THEN
        SELECT role INTO v_caller_community_role
        FROM chatty.community_members
        WHERE community_id = p_community_id AND user_id = v_uid AND status = 'active';

        IF chatty.is_admin(v_uid) OR v_caller_community_role = 'owner' THEN
            NULL;
        ELSIF v_caller_community_role = 'admin' THEN
            IF v_target_role NOT IN ('moderator', 'member') THEN
                RAISE EXCEPTION 'Administrators cannot remove other administrators' USING ERRCODE = '42501';
            END IF;
        ELSIF v_caller_community_role = 'moderator' OR chatty.is_moderator(v_uid) THEN
            IF v_target_role <> 'member' THEN
                RAISE EXCEPTION 'Moderators can only remove regular members' USING ERRCODE = '42501';
            END IF;
        ELSE
            RAISE EXCEPTION 'Not permitted to remove this member' USING ERRCODE = '42501';
        END IF;
    END IF;

    DELETE FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    RETURN v_deleted > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.remove_community_member(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.remove_community_member(UUID, UUID)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Feed pagination RPC: get_feed_posts
--    Cursor-based with stable ORDER BY, can_view_post guard and limit clamp.
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.get_feed_posts(
    TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID
);

CREATE OR REPLACE FUNCTION chatty.get_feed_posts(
    p_cursor_created_at TIMESTAMPTZ DEFAULT NULL,
    p_cursor_id UUID DEFAULT NULL,
    p_limit INTEGER DEFAULT 40,
    p_following_only BOOLEAN DEFAULT FALSE,
    p_community_id UUID DEFAULT NULL,
    p_author_id UUID DEFAULT NULL
)
RETURNS TABLE (
    id UUID,
    author_id UUID,
    content VARCHAR(2000),
    visibility TEXT,
    community_id UUID,
    repost_of UUID,
    quoted_post_id UUID,
    link_url TEXT,
    link_title TEXT,
    link_description TEXT,
    link_image TEXT,
    location TEXT,
    likes_count INTEGER,
    comments_count INTEGER,
    reposts_count INTEGER,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    edited_at TIMESTAMPTZ,
    is_hidden BOOLEAN,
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
    WITH bounds AS (
        SELECT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 50) AS page_size
    )
    SELECT
        po.id,
        po.author_id,
        po.content,
        po.visibility,
        po.community_id,
        po.repost_of,
        po.quoted_post_id,
        po.link_url,
        po.link_title,
        po.link_description,
        po.link_image,
        po.location,
        po.likes_count,
        po.comments_count,
        po.reposts_count,
        po.created_at,
        po.updated_at,
        po.edited_at,
        po.is_hidden,
        pr.username,
        pr.display_name,
        pr.avatar_url,
        pr.verified,
        pr.is_private
    FROM chatty.posts po
    JOIN chatty.profiles pr ON pr.id = po.author_id
    CROSS JOIN bounds
    WHERE auth.uid() IS NOT NULL
      AND chatty.can_view_post(po.id, auth.uid())
      AND po.is_hidden = FALSE
      AND (p_community_id IS NULL OR po.community_id = p_community_id)
      AND (p_author_id IS NULL OR po.author_id = p_author_id)
      AND (
          p_following_only IS FALSE
          OR EXISTS (
              SELECT 1 FROM chatty.follows f
              WHERE f.follower_id = auth.uid()
                AND f.following_id = po.author_id
                AND f.status = 'accepted'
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
    LIMIT (SELECT page_size FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_feed_posts(
    TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_feed_posts(
    TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID
) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Community-search pagination RPC: search_communities
--    Adds a stable (created_at, id) cursor and keeps the existing visibility
--    rules. The old two-argument signature is replaced.
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.search_communities(TEXT, INTEGER);

CREATE OR REPLACE FUNCTION chatty.search_communities(
    p_query TEXT DEFAULT NULL,
    p_cursor_created_at TIMESTAMPTZ DEFAULT NULL,
    p_cursor_id UUID DEFAULT NULL,
    p_limit INTEGER DEFAULT 20
)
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
      AND (
          p_cursor_created_at IS NULL
          OR (
              p_cursor_id IS NOT NULL
              AND (c.created_at, c.id) < (p_cursor_created_at, p_cursor_id)
          )
      )
    ORDER BY c.created_at DESC, c.id DESC
    LIMIT (SELECT page_size FROM params);
$$;
REVOKE EXECUTE ON FUNCTION chatty.search_communities(
    TEXT, TIMESTAMPTZ, UUID, INTEGER
) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.search_communities(
    TEXT, TIMESTAMPTZ, UUID, INTEGER
) TO postgres, authenticated, service_role;
