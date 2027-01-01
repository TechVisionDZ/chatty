-- ============================================================================
-- Migration: 20260301000032_platform_expansion.sql
-- Description: Global platform expansion:
--   1. Localized interface preference (ar, fr, en, ru).
--   2. Identity-aware publishing (personal profile, Page, Group) for posts
--      and comments, with backend authorization and identity-aware read RPCs.
--   3. Removal of the retired user-facing data export endpoint.
--   4. Permanent account deletion with keyed HMAC suppression of normalized
--      email/phone identifiers, session revocation, Page/Group stewardship
--      transfer and automatic device token cleanup.
--   5. 15-day account deactivation with immediate session revocation, login
--      blocking, scheduled/idempotent deletion with retries.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- ----------------------------------------------------------------------------
-- 1. Language preference
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.user_preferences
    ADD COLUMN IF NOT EXISTS language TEXT NOT NULL DEFAULT 'en';

ALTER TABLE chatty.user_preferences
    DROP CONSTRAINT IF EXISTS user_preferences_language_check;
ALTER TABLE chatty.user_preferences
    ADD CONSTRAINT user_preferences_language_check
    CHECK (language IN ('ar', 'fr', 'en', 'ru'));

-- ----------------------------------------------------------------------------
-- 2. Identity-aware publishing
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.posts
    ADD COLUMN IF NOT EXISTS publishing_identity_type TEXT NOT NULL DEFAULT 'profile',
    ADD COLUMN IF NOT EXISTS publishing_identity_id UUID;

ALTER TABLE chatty.comments
    ADD COLUMN IF NOT EXISTS publishing_identity_type TEXT NOT NULL DEFAULT 'profile',
    ADD COLUMN IF NOT EXISTS publishing_identity_id UUID;

-- Backfill existing content without breaking historical rows.
UPDATE chatty.posts
   SET publishing_identity_type = CASE
           WHEN page_id IS NOT NULL THEN 'page'
           WHEN community_id IS NOT NULL THEN 'group'
           ELSE 'profile'
       END,
       publishing_identity_id = COALESCE(page_id, community_id, author_id)
 WHERE publishing_identity_id IS NULL;

UPDATE chatty.comments c
   SET publishing_identity_type = CASE
           WHEN po.page_id IS NOT NULL THEN 'page'
           WHEN po.community_id IS NOT NULL THEN 'group'
           ELSE 'profile'
       END,
       publishing_identity_id = COALESCE(po.page_id, po.community_id, c.author_id)
  FROM chatty.posts po
 WHERE po.id = c.post_id
   AND c.publishing_identity_id IS NULL;

ALTER TABLE chatty.posts
    ALTER COLUMN publishing_identity_id SET NOT NULL;
ALTER TABLE chatty.comments
    ALTER COLUMN publishing_identity_id SET NOT NULL;

ALTER TABLE chatty.posts
    DROP CONSTRAINT IF EXISTS posts_publishing_identity_type_check;
ALTER TABLE chatty.posts
    ADD CONSTRAINT posts_publishing_identity_type_check
    CHECK (publishing_identity_type IN ('profile', 'page', 'group'));

ALTER TABLE chatty.posts
    DROP CONSTRAINT IF EXISTS posts_publishing_identity_consistency_check;
ALTER TABLE chatty.posts
    ADD CONSTRAINT posts_publishing_identity_consistency_check
    CHECK (
        (publishing_identity_type = 'profile'
            AND page_id IS NULL AND community_id IS NULL
            AND publishing_identity_id = author_id)
        OR (publishing_identity_type = 'page'
            AND page_id IS NOT NULL AND community_id IS NULL
            AND publishing_identity_id = page_id)
        OR (publishing_identity_type = 'group'
            AND community_id IS NOT NULL AND page_id IS NULL
            AND publishing_identity_id = community_id)
    );

ALTER TABLE chatty.comments
    DROP CONSTRAINT IF EXISTS comments_publishing_identity_type_check;
ALTER TABLE chatty.comments
    ADD CONSTRAINT comments_publishing_identity_type_check
    CHECK (publishing_identity_type IN ('profile', 'page', 'group'));

CREATE INDEX IF NOT EXISTS posts_publishing_identity_idx
    ON chatty.posts (publishing_identity_type, publishing_identity_id, created_at DESC);
CREATE INDEX IF NOT EXISTS comments_publishing_identity_idx
    ON chatty.comments (publishing_identity_type, publishing_identity_id, created_at ASC);

-- Server-side derivation of the publishing identity. Client-supplied identity
-- values are never trusted: the identity is derived from the publishing target
-- and the authenticated actor is always retained in author_id.
-- Harden page admin checks: page_role() can return NULL for non-members and
-- `FALSE OR NULL` evaluates to NULL, which previously bypassed `IF NOT ...`.
CREATE OR REPLACE FUNCTION chatty.is_page_admin(p_page_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_user_id IS NOT NULL AND COALESCE((
        EXISTS (
            SELECT 1 FROM chatty.pages p
            WHERE p.id = p_page_id AND p.owner_id = p_user_id
        )
        OR chatty.page_role(p_page_id, p_user_id) IN ('owner', 'admin')
    ), FALSE);
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_page_admin(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_page_admin(UUID, UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.derive_post_publishing_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_actor UUID := auth.uid();
BEGIN
    IF NEW.page_id IS NOT NULL THEN
        NEW.publishing_identity_type := 'page';
        NEW.publishing_identity_id := NEW.page_id;
        IF v_actor IS NOT NULL
           AND auth.role() IS DISTINCT FROM 'service_role'
           AND NOT COALESCE(chatty.is_page_admin(NEW.page_id, NEW.author_id), FALSE) THEN
            RAISE EXCEPTION 'Only page owners and admins can publish as this page'
                USING ERRCODE = '42501';
        END IF;
    ELSIF NEW.community_id IS NOT NULL THEN
        NEW.publishing_identity_type := 'group';
        NEW.publishing_identity_id := NEW.community_id;
        IF v_actor IS NOT NULL
           AND auth.role() IS DISTINCT FROM 'service_role'
           AND NOT COALESCE(chatty.can_post_in_community(NEW.community_id, NEW.author_id), FALSE) THEN
            RAISE EXCEPTION 'You must be an active member to publish in this group'
                USING ERRCODE = '42501';
        END IF;
    ELSE
        NEW.publishing_identity_type := 'profile';
        NEW.publishing_identity_id := NEW.author_id;
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.derive_post_publishing_identity() FROM PUBLIC;

DROP TRIGGER IF EXISTS derive_post_publishing_identity_trigger ON chatty.posts;
CREATE TRIGGER derive_post_publishing_identity_trigger
    BEFORE INSERT OR UPDATE OF page_id, community_id, author_id ON chatty.posts
    FOR EACH ROW EXECUTE FUNCTION chatty.derive_post_publishing_identity();

CREATE OR REPLACE FUNCTION chatty.derive_comment_publishing_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_page_id UUID;
    v_community_id UUID;
BEGIN
    SELECT page_id, community_id INTO v_page_id, v_community_id
      FROM chatty.posts WHERE id = NEW.post_id;
    IF v_page_id IS NOT NULL THEN
        NEW.publishing_identity_type := 'page';
        NEW.publishing_identity_id := v_page_id;
    ELSIF v_community_id IS NOT NULL THEN
        NEW.publishing_identity_type := 'group';
        NEW.publishing_identity_id := v_community_id;
    ELSE
        NEW.publishing_identity_type := 'profile';
        NEW.publishing_identity_id := NEW.author_id;
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.derive_comment_publishing_identity() FROM PUBLIC;

DROP TRIGGER IF EXISTS derive_comment_publishing_identity_trigger ON chatty.comments;
CREATE TRIGGER derive_comment_publishing_identity_trigger
    BEFORE INSERT OR UPDATE OF post_id, author_id ON chatty.comments
    FOR EACH ROW EXECUTE FUNCTION chatty.derive_comment_publishing_identity();

ALTER TABLE chatty.comments
    DROP CONSTRAINT IF EXISTS comments_publishing_identity_consistency_check;
ALTER TABLE chatty.comments
    ADD CONSTRAINT comments_publishing_identity_consistency_check
    CHECK (
        (publishing_identity_type = 'profile' AND publishing_identity_id = author_id)
        OR publishing_identity_type IN ('page', 'group')
    );

-- create_comment RPC: authenticated publishing with identity derived from the
-- parent post; direct inserts remain supported for backwards compatibility.
CREATE OR REPLACE FUNCTION chatty.create_comment(
    p_post_id UUID,
    p_content TEXT,
    p_parent_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_content TEXT := btrim(COALESCE(p_content, ''));
    v_post chatty.posts%ROWTYPE;
    v_comment_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF char_length(v_content) < 1 OR char_length(v_content) > 1000 THEN
        RAISE EXCEPTION 'Comment must be between 1 and 1000 characters' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_post FROM chatty.posts WHERE id = p_post_id AND is_hidden = FALSE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF NOT chatty.can_view_post(p_post_id, v_uid) THEN
        RAISE EXCEPTION 'Post is not available' USING ERRCODE = '42501';
    END IF;
    IF v_post.community_id IS NOT NULL AND NOT chatty.can_post_in_community(v_post.community_id, v_uid) THEN
        RAISE EXCEPTION 'You must be an active group member to comment' USING ERRCODE = '42501';
    END IF;
    IF p_parent_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM chatty.comments
            WHERE id = p_parent_id AND post_id = p_post_id AND is_hidden = FALSE
        ) THEN
            RAISE EXCEPTION 'Parent comment not found' USING ERRCODE = 'P0002';
        END IF;
    END IF;

    INSERT INTO chatty.comments (post_id, author_id, parent_id, content)
    VALUES (p_post_id, v_uid, p_parent_id, v_content)
    RETURNING id INTO v_comment_id;

    RETURN v_comment_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_comment(UUID, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_comment(UUID, TEXT, UUID)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Identity-aware post read RPCs
--    The legacy author_* fields now describe the publishing identity (Page,
--    Group or personal profile). actor_id always exposes the real account for
--    ownership/moderation. Anonymous posts keep masking the actor.
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.get_posts(UUID, UUID[], INTEGER, INTEGER, UUID, UUID, BOOLEAN, BOOLEAN, BOOLEAN);
CREATE FUNCTION chatty.get_posts(
    p_post_id UUID DEFAULT NULL,
    p_post_ids UUID[] DEFAULT NULL,
    p_limit INTEGER DEFAULT 40,
    p_offset INTEGER DEFAULT 0,
    p_community_id UUID DEFAULT NULL,
    p_author_id UUID DEFAULT NULL,
    p_following_only BOOLEAN DEFAULT FALSE,
    p_archived BOOLEAN DEFAULT FALSE,
    p_include_hidden BOOLEAN DEFAULT FALSE
)
RETURNS TABLE (
    id UUID,
    author_id UUID,
    content VARCHAR(2000),
    visibility TEXT,
    community_id UUID,
    page_id UUID,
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
    is_archived BOOLEAN,
    is_anonymous BOOLEAN,
    shares_count INTEGER,
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    author_verified BOOLEAN,
    author_is_private BOOLEAN,
    author_is_vip BOOLEAN,
    author_vip_title TEXT,
    publishing_identity_type TEXT,
    publishing_identity_id UUID,
    actor_id UUID
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH bounds AS (
        SELECT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 100) AS page_size,
               GREATEST(COALESCE(p_offset, 0), 0) AS page_offset
    ),
    enriched AS (
        SELECT
            po.*,
            (po.is_anonymous AND po.author_id <> auth.uid()) AS masked,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.username
                WHEN 'group' THEN c.slug
                ELSE pr.username
            END AS pub_username,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.name
                WHEN 'group' THEN c.name
                ELSE pr.display_name
            END AS pub_display_name,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.avatar_url
                WHEN 'group' THEN c.avatar_url
                ELSE pr.avatar_url
            END AS pub_avatar_url,
            CASE po.publishing_identity_type
                WHEN 'page' THEN COALESCE(pg.verified, FALSE)
                WHEN 'group' THEN FALSE
                ELSE pr.verified
            END AS pub_verified,
            CASE po.publishing_identity_type
                WHEN 'page' THEN COALESCE(pg.is_private, FALSE)
                WHEN 'group' THEN COALESCE(c.is_private, FALSE)
                ELSE pr.is_private
            END AS pub_is_private,
            CASE po.publishing_identity_type
                WHEN 'profile' THEN COALESCE(pr.is_vip, FALSE)
                ELSE FALSE
            END AS pub_is_vip,
            CASE po.publishing_identity_type
                WHEN 'profile' THEN pr.vip_title
                ELSE NULL
            END AS pub_vip_title
        FROM chatty.posts po
        JOIN chatty.profiles pr ON pr.id = po.author_id
        LEFT JOIN chatty.pages pg ON po.publishing_identity_type = 'page' AND pg.id = po.publishing_identity_id
        LEFT JOIN chatty.communities c ON po.publishing_identity_type = 'group' AND c.id = po.publishing_identity_id
    )
    SELECT
        e.id,
        CASE WHEN e.masked THEN NULL ELSE e.publishing_identity_id END,
        e.content, e.visibility, e.community_id, e.page_id, e.repost_of, e.quoted_post_id,
        e.link_url, e.link_title, e.link_description, e.link_image, e.location,
        e.likes_count, e.comments_count, e.reposts_count,
        e.created_at, e.updated_at, e.edited_at,
        e.is_hidden, e.is_archived, e.is_anonymous, e.shares_count,
        CASE WHEN e.masked THEN NULL ELSE e.pub_username END,
        CASE WHEN e.masked THEN NULL ELSE e.pub_display_name END,
        CASE WHEN e.masked THEN NULL ELSE e.pub_avatar_url END,
        CASE WHEN e.masked THEN FALSE ELSE e.pub_verified END,
        CASE WHEN e.masked THEN FALSE ELSE e.pub_is_private END,
        CASE WHEN e.masked THEN FALSE ELSE e.pub_is_vip END,
        CASE WHEN e.masked THEN NULL ELSE e.pub_vip_title END,
        e.publishing_identity_type,
        e.publishing_identity_id,
        CASE WHEN e.masked THEN NULL ELSE e.author_id END
    FROM enriched e
    CROSS JOIN bounds
    WHERE auth.uid() IS NOT NULL
      AND chatty.can_view_post(e.id, auth.uid())
      AND (p_post_id IS NULL OR e.id = p_post_id)
      AND (p_post_ids IS NULL OR e.id = ANY(p_post_ids))
      AND (p_community_id IS NULL OR e.community_id = p_community_id)
      AND (p_author_id IS NULL OR e.author_id = p_author_id)
      AND (
          CASE WHEN COALESCE(p_archived, FALSE)
               THEN e.is_archived AND e.author_id = auth.uid()
               ELSE NOT e.is_archived
          END
      )
      AND (
          COALESCE(p_include_hidden, FALSE) = FALSE
          OR e.is_hidden = FALSE
          OR e.author_id = auth.uid()
          OR chatty.is_moderator(auth.uid())
      )
      AND (
          p_following_only IS FALSE
          OR EXISTS (
              SELECT 1 FROM chatty.follows f
              WHERE f.follower_id = auth.uid()
                AND f.following_id = e.author_id
                AND f.status = 'accepted'
          )
      )
    ORDER BY e.created_at DESC, e.id DESC
    LIMIT (SELECT page_size FROM bounds)
    OFFSET (SELECT page_offset FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_posts(UUID, UUID[], INTEGER, INTEGER, UUID, UUID, BOOLEAN, BOOLEAN, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_posts(UUID, UUID[], INTEGER, INTEGER, UUID, UUID, BOOLEAN, BOOLEAN, BOOLEAN)
    TO postgres, authenticated, service_role;

DROP FUNCTION IF EXISTS chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID);
CREATE FUNCTION chatty.get_feed_posts(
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
    page_id UUID,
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
    author_is_private BOOLEAN,
    publishing_identity_type TEXT,
    publishing_identity_id UUID,
    actor_id UUID
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH bounds AS (
        SELECT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 50) AS page_size
    ),
    enriched AS (
        SELECT
            po.*,
            (po.is_anonymous AND po.author_id <> auth.uid()) AS masked,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.username
                WHEN 'group' THEN c.slug
                ELSE pr.username
            END AS pub_username,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.name
                WHEN 'group' THEN c.name
                ELSE pr.display_name
            END AS pub_display_name,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.avatar_url
                WHEN 'group' THEN c.avatar_url
                ELSE pr.avatar_url
            END AS pub_avatar_url,
            CASE po.publishing_identity_type
                WHEN 'page' THEN COALESCE(pg.verified, FALSE)
                WHEN 'group' THEN FALSE
                ELSE pr.verified
            END AS pub_verified,
            CASE po.publishing_identity_type
                WHEN 'page' THEN COALESCE(pg.is_private, FALSE)
                WHEN 'group' THEN COALESCE(c.is_private, FALSE)
                ELSE pr.is_private
            END AS pub_is_private
        FROM chatty.posts po
        JOIN chatty.profiles pr ON pr.id = po.author_id
        LEFT JOIN chatty.pages pg ON po.publishing_identity_type = 'page' AND pg.id = po.publishing_identity_id
        LEFT JOIN chatty.communities c ON po.publishing_identity_type = 'group' AND c.id = po.publishing_identity_id
    )
    SELECT
        e.id,
        CASE WHEN e.masked THEN NULL ELSE e.publishing_identity_id END,
        e.content, e.visibility, e.community_id, e.page_id, e.repost_of, e.quoted_post_id,
        e.link_url, e.link_title, e.link_description, e.link_image, e.location,
        e.likes_count, e.comments_count, e.reposts_count,
        e.created_at, e.updated_at, e.edited_at, e.is_hidden,
        CASE WHEN e.masked THEN NULL ELSE e.pub_username END,
        CASE WHEN e.masked THEN NULL ELSE e.pub_display_name END,
        CASE WHEN e.masked THEN NULL ELSE e.pub_avatar_url END,
        CASE WHEN e.masked THEN FALSE ELSE e.pub_verified END,
        CASE WHEN e.masked THEN FALSE ELSE e.pub_is_private END,
        e.publishing_identity_type,
        e.publishing_identity_id,
        CASE WHEN e.masked THEN NULL ELSE e.author_id END
    FROM enriched e
    CROSS JOIN bounds
    WHERE auth.uid() IS NOT NULL
      AND e.page_id IS NULL
      AND chatty.can_view_post(e.id, auth.uid())
      AND e.is_hidden = FALSE
      AND (p_community_id IS NULL OR e.community_id = p_community_id)
      AND (p_author_id IS NULL OR e.author_id = p_author_id)
      AND (
          p_following_only IS FALSE
          OR EXISTS (
              SELECT 1 FROM chatty.follows f
              WHERE f.follower_id = auth.uid()
                AND f.following_id = e.author_id
                AND f.status = 'accepted'
          )
      )
      AND (
          p_cursor_created_at IS NULL
          OR (p_cursor_id IS NOT NULL AND (e.created_at, e.id) < (p_cursor_created_at, p_cursor_id))
      )
    ORDER BY e.created_at DESC, e.id DESC
    LIMIT (SELECT page_size FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID)
    TO postgres, authenticated, service_role;

DROP FUNCTION IF EXISTS chatty.search_posts(TEXT, TEXT, TIMESTAMPTZ, UUID, INTEGER);
CREATE FUNCTION chatty.search_posts(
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
    page_id UUID,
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
    is_archived BOOLEAN,
    is_anonymous BOOLEAN,
    shares_count INTEGER,
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    author_verified BOOLEAN,
    author_is_private BOOLEAN,
    author_is_vip BOOLEAN,
    author_vip_title TEXT,
    publishing_identity_type TEXT,
    publishing_identity_id UUID,
    actor_id UUID
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH params AS (
        SELECT
            NULLIF(btrim(COALESCE(p_query, '')), '') AS term,
            '%' || replace(replace(replace(btrim(COALESCE(p_query, '')), '\', '\\'), '%', '\%'), '_', '\_') || '%' AS pattern,
            NULLIF(lower(ltrim(COALESCE(p_hashtag, ''), '#')), '') AS tag,
            LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50) AS page_size
    ),
    enriched AS (
        SELECT
            po.*,
            (po.is_anonymous AND po.author_id <> auth.uid()) AS masked,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.username
                WHEN 'group' THEN c.slug
                ELSE pr.username
            END AS pub_username,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.name
                WHEN 'group' THEN c.name
                ELSE pr.display_name
            END AS pub_display_name,
            CASE po.publishing_identity_type
                WHEN 'page' THEN pg.avatar_url
                WHEN 'group' THEN c.avatar_url
                ELSE pr.avatar_url
            END AS pub_avatar_url,
            CASE po.publishing_identity_type
                WHEN 'page' THEN COALESCE(pg.verified, FALSE)
                WHEN 'group' THEN FALSE
                ELSE pr.verified
            END AS pub_verified,
            CASE po.publishing_identity_type
                WHEN 'page' THEN COALESCE(pg.is_private, FALSE)
                WHEN 'group' THEN COALESCE(c.is_private, FALSE)
                ELSE pr.is_private
            END AS pub_is_private,
            CASE po.publishing_identity_type
                WHEN 'profile' THEN COALESCE(pr.is_vip, FALSE)
                ELSE FALSE
            END AS pub_is_vip,
            CASE po.publishing_identity_type
                WHEN 'profile' THEN pr.vip_title
                ELSE NULL
            END AS pub_vip_title
        FROM chatty.posts po
        JOIN chatty.profiles pr ON pr.id = po.author_id
        LEFT JOIN chatty.pages pg ON po.publishing_identity_type = 'page' AND pg.id = po.publishing_identity_id
        LEFT JOIN chatty.communities c ON po.publishing_identity_type = 'group' AND c.id = po.publishing_identity_id
    )
    SELECT
        e.id,
        CASE WHEN e.masked THEN NULL ELSE e.publishing_identity_id END,
        e.content, e.visibility, e.community_id, e.page_id, e.repost_of, e.quoted_post_id,
        e.link_url, e.link_title, e.link_description, e.link_image, e.location,
        e.likes_count, e.comments_count, e.reposts_count,
        e.created_at, e.updated_at, e.edited_at,
        e.is_hidden, e.is_archived, e.is_anonymous, e.shares_count,
        CASE WHEN e.masked THEN NULL ELSE e.pub_username END,
        CASE WHEN e.masked THEN NULL ELSE e.pub_display_name END,
        CASE WHEN e.masked THEN NULL ELSE e.pub_avatar_url END,
        CASE WHEN e.masked THEN FALSE ELSE e.pub_verified END,
        CASE WHEN e.masked THEN FALSE ELSE e.pub_is_private END,
        CASE WHEN e.masked THEN FALSE ELSE e.pub_is_vip END,
        CASE WHEN e.masked THEN NULL ELSE e.pub_vip_title END,
        e.publishing_identity_type,
        e.publishing_identity_id,
        CASE WHEN e.masked THEN NULL ELSE e.author_id END
    FROM enriched e
    CROSS JOIN params
    WHERE auth.uid() IS NOT NULL
      AND chatty.can_view_post(e.id, auth.uid())
      AND e.is_hidden = FALSE
      AND e.is_archived = FALSE
      AND (
          (params.term IS NULL AND params.tag IS NULL)
          OR (params.term IS NOT NULL AND e.content ILIKE params.pattern ESCAPE '\')
          OR (
              params.tag IS NOT NULL
              AND EXISTS (
                  SELECT 1 FROM chatty.post_hashtags ph
                  JOIN chatty.hashtags h ON h.id = ph.hashtag_id
                  WHERE ph.post_id = e.id AND h.tag = params.tag
              )
          )
      )
      AND (
          p_cursor_created_at IS NULL
          OR (p_cursor_id IS NOT NULL AND (e.created_at, e.id) < (p_cursor_created_at, p_cursor_id))
      )
    ORDER BY e.created_at DESC, e.id DESC
    LIMIT (SELECT page_size FROM params);
$$;
REVOKE EXECUTE ON FUNCTION chatty.search_posts(TEXT, TEXT, TIMESTAMPTZ, UUID, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.search_posts(TEXT, TEXT, TIMESTAMPTZ, UUID, INTEGER)
    TO postgres, authenticated, service_role;

DROP FUNCTION IF EXISTS chatty.get_page_posts(UUID, INTEGER, INTEGER);
CREATE FUNCTION chatty.get_page_posts(
    p_page_id UUID,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    author_id UUID,
    content VARCHAR(2000),
    visibility TEXT,
    community_id UUID,
    page_id UUID,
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
    is_archived BOOLEAN,
    is_anonymous BOOLEAN,
    shares_count INTEGER,
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    author_verified BOOLEAN,
    author_is_private BOOLEAN,
    author_is_vip BOOLEAN,
    author_vip_title TEXT,
    publishing_identity_type TEXT,
    publishing_identity_id UUID,
    actor_id UUID
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH bounds AS (
        SELECT LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50) AS page_size,
               GREATEST(COALESCE(p_offset, 0), 0) AS page_offset
    )
    SELECT
        po.id,
        po.page_id,
        po.content, po.visibility, po.community_id, po.page_id, po.repost_of, po.quoted_post_id,
        po.link_url, po.link_title, po.link_description, po.link_image, po.location,
        po.likes_count, po.comments_count, po.reposts_count,
        po.created_at, po.updated_at, po.edited_at,
        po.is_hidden, po.is_archived, COALESCE(po.is_anonymous, FALSE), COALESCE(po.shares_count, 0),
        pg.username, pg.name, pg.avatar_url, COALESCE(pg.verified, FALSE),
        COALESCE(pg.is_private, FALSE), FALSE, NULL::TEXT,
        'page'::TEXT, po.page_id, po.author_id
    FROM chatty.posts po
    JOIN chatty.pages pg ON pg.id = po.page_id
    CROSS JOIN bounds
    WHERE auth.uid() IS NOT NULL
      AND po.page_id = p_page_id
      AND po.is_hidden = FALSE
      AND po.is_archived = FALSE
      AND chatty.can_view_page(p_page_id, auth.uid())
      AND chatty.can_view_post(po.id, auth.uid())
    ORDER BY po.created_at DESC, po.id DESC
    LIMIT (SELECT page_size FROM bounds)
    OFFSET (SELECT page_offset FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_page_posts(UUID, INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_page_posts(UUID, INTEGER, INTEGER)
    TO postgres, authenticated, service_role;

-- Comments read RPC exposing identity-aware publisher metadata.
CREATE OR REPLACE FUNCTION chatty.get_post_comments(p_post_id UUID)
RETURNS TABLE (
    id UUID,
    post_id UUID,
    author_id UUID,
    parent_id UUID,
    content VARCHAR(1000),
    likes_count INTEGER,
    is_hidden BOOLEAN,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    edited_at TIMESTAMPTZ,
    publishing_identity_type TEXT,
    publishing_identity_id UUID,
    actor_id UUID,
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    author_verified BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        c.id, c.post_id, c.author_id, c.parent_id, c.content,
        c.likes_count, c.is_hidden, c.created_at, c.updated_at, c.edited_at,
        c.publishing_identity_type, c.publishing_identity_id, c.author_id,
        CASE c.publishing_identity_type
            WHEN 'page' THEN pg.username
            WHEN 'group' THEN cm.slug
            ELSE pr.username
        END,
        CASE c.publishing_identity_type
            WHEN 'page' THEN pg.name
            WHEN 'group' THEN cm.name
            ELSE pr.display_name
        END,
        CASE c.publishing_identity_type
            WHEN 'page' THEN pg.avatar_url
            WHEN 'group' THEN cm.avatar_url
            ELSE pr.avatar_url
        END,
        CASE c.publishing_identity_type
            WHEN 'page' THEN COALESCE(pg.verified, FALSE)
            WHEN 'group' THEN FALSE
            ELSE pr.verified
        END
    FROM chatty.comments c
    JOIN chatty.profiles pr ON pr.id = c.author_id
    LEFT JOIN chatty.pages pg ON c.publishing_identity_type = 'page' AND pg.id = c.publishing_identity_id
    LEFT JOIN chatty.communities cm ON c.publishing_identity_type = 'group' AND cm.id = c.publishing_identity_id
    WHERE auth.uid() IS NOT NULL
      AND c.post_id = p_post_id
      AND chatty.can_view_post(c.post_id, auth.uid())
      AND (NOT c.is_hidden OR c.author_id = auth.uid() OR chatty.is_moderator(auth.uid()))
    ORDER BY c.created_at ASC, c.id ASC;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_post_comments(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_post_comments(UUID)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Retire user-facing data export
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.export_my_data();

-- ----------------------------------------------------------------------------
-- 5. Identifier suppression (keyed HMAC, server-side key only)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.account_suppression_secret (
    id SMALLINT PRIMARY KEY CHECK (id = 1),
    secret BYTEA NOT NULL CHECK (octet_length(secret) >= 32),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
ALTER TABLE chatty.account_suppression_secret ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.account_suppression_secret FROM PUBLIC, anon, authenticated;

INSERT INTO chatty.account_suppression_secret (id, secret)
VALUES (1, extensions.gen_random_bytes(32))
ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS chatty.suppressed_identifiers (
    kind TEXT NOT NULL CHECK (kind IN ('email', 'phone')),
    fingerprint TEXT NOT NULL CHECK (fingerprint ~ '^[0-9a-f]{64}$'),
    suppressed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (kind, fingerprint)
);
ALTER TABLE chatty.suppressed_identifiers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.suppressed_identifiers FROM PUBLIC, anon, authenticated;
GRANT SELECT ON chatty.suppressed_identifiers TO service_role;

CREATE OR REPLACE FUNCTION chatty.normalize_identifier(p_kind TEXT, p_value TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = chatty, public, pg_temp
AS $$
    SELECT CASE
        WHEN p_value IS NULL OR btrim(p_value) = '' THEN NULL
        WHEN p_kind = 'email' THEN lower(btrim(p_value))
        WHEN p_kind = 'phone' THEN NULLIF(regexp_replace(btrim(p_value), '[^0-9+]', '', 'g'), '')
        ELSE NULL
    END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.normalize_identifier(TEXT, TEXT) FROM PUBLIC;

CREATE OR REPLACE FUNCTION chatty.suppression_fingerprint(p_kind TEXT, p_value TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_normalized TEXT;
    v_secret BYTEA;
BEGIN
    v_normalized := chatty.normalize_identifier(p_kind, p_value);
    IF v_normalized IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT secret INTO v_secret FROM chatty.account_suppression_secret WHERE id = 1;
    IF v_secret IS NULL THEN
        RAISE EXCEPTION 'Account suppression key is not configured' USING ERRCODE = '55000';
    END IF;
    RETURN encode(extensions.hmac(convert_to(v_normalized, 'UTF8'), v_secret, 'sha256'), 'hex');
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.suppression_fingerprint(TEXT, TEXT) FROM PUBLIC;

CREATE OR REPLACE FUNCTION chatty.is_identifier_suppressed(p_kind TEXT, p_value TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM chatty.suppressed_identifiers s
        WHERE s.kind = p_kind
          AND s.fingerprint = chatty.suppression_fingerprint(p_kind, p_value)
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_identifier_suppressed(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_identifier_suppressed(TEXT, TEXT) TO service_role;

CREATE OR REPLACE FUNCTION chatty.record_suppressed_identifier(p_kind TEXT, p_value TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_fp TEXT;
BEGIN
    v_fp := chatty.suppression_fingerprint(p_kind, p_value);
    IF v_fp IS NULL THEN
        RETURN FALSE;
    END IF;
    INSERT INTO chatty.suppressed_identifiers (kind, fingerprint)
    VALUES (p_kind, v_fp)
    ON CONFLICT (kind, fingerprint) DO NOTHING;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.record_suppressed_identifier(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.record_suppressed_identifier(TEXT, TEXT) TO service_role;

-- Registration/email-change guard. Serialized by the primary key on
-- suppressed_identifiers and performed atomically with the auth insert.
CREATE OR REPLACE FUNCTION chatty.enforce_suppressed_registration()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF NEW.email IS NOT NULL
       AND chatty.is_identifier_suppressed('email', NEW.email) THEN
        RAISE EXCEPTION 'This email address cannot be used for a new account'
            USING ERRCODE = '23505';
    END IF;
    IF NEW.phone IS NOT NULL
       AND chatty.is_identifier_suppressed('phone', NEW.phone) THEN
        RAISE EXCEPTION 'This phone number cannot be used for a new account'
            USING ERRCODE = '23505';
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.enforce_suppressed_registration() FROM PUBLIC;

DROP TRIGGER IF EXISTS enforce_suppressed_registration_trigger ON auth.users;
CREATE TRIGGER enforce_suppressed_registration_trigger
    BEFORE INSERT OR UPDATE OF email, phone ON auth.users
    FOR EACH ROW EXECUTE FUNCTION chatty.enforce_suppressed_registration();

-- ----------------------------------------------------------------------------
-- 6. Account lifecycle jobs and server-side deletion
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.account_deletion_jobs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL,
    reason TEXT NOT NULL CHECK (reason IN ('deletion', 'deactivation_expiry')),
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'processing', 'completed', 'failed')),
    due_at TIMESTAMPTZ NOT NULL,
    attempts INTEGER NOT NULL DEFAULT 0,
    last_error TEXT,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    locked_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_id, reason)
);
ALTER TABLE chatty.account_deletion_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.account_deletion_jobs FROM PUBLIC, anon, authenticated;
GRANT SELECT ON chatty.account_deletion_jobs TO service_role;

CREATE INDEX IF NOT EXISTS account_deletion_jobs_due_idx
    ON chatty.account_deletion_jobs (status, due_at, next_attempt_at);

CREATE OR REPLACE FUNCTION chatty.revoke_all_user_sessions(p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    DELETE FROM chatty.presence_sessions WHERE user_id = p_user_id;
    DELETE FROM chatty.presence_public WHERE user_id = p_user_id;
    IF to_regclass('chatty.device_tokens') IS NOT NULL THEN
        DELETE FROM chatty.device_tokens WHERE user_id = p_user_id;
    END IF;
    IF to_regclass('auth.refresh_tokens') IS NOT NULL THEN
        BEGIN
            DELETE FROM auth.refresh_tokens WHERE user_id::TEXT = p_user_id::TEXT;
        EXCEPTION WHEN OTHERS THEN
            NULL;
        END;
    END IF;
    IF to_regclass('auth.sessions') IS NOT NULL THEN
        BEGIN
            DELETE FROM auth.sessions WHERE user_id = p_user_id;
        EXCEPTION WHEN OTHERS THEN
            NULL;
        END;
    END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.revoke_all_user_sessions(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.revoke_all_user_sessions(UUID) TO service_role;

-- Allow internal stewardship transfers to change Page ownership. The legacy
-- owner-badge and column-protection triggers pinned owner_id to OLD.owner_id
-- even for postgres/internal writes, which made ownership transfer impossible.
CREATE OR REPLACE FUNCTION chatty.sync_page_owner_badge()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'UPDATE'
       AND current_user NOT IN ('postgres', 'supabase_admin', 'service_role')
       AND COALESCE(current_setting('role', true), '') <> 'service_role'
       AND COALESCE(current_setting('chatty.internal_page_write', true), '') <> 'on' THEN
        NEW.owner_id := OLD.owner_id;
    END IF;
    NEW.is_owner_page := (NEW.owner_id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid
                          OR NEW.owner_id IN (SELECT owner_id FROM chatty.platform_owner));
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_page_owner_badge() FROM PUBLIC;

CREATE OR REPLACE FUNCTION chatty.protect_page_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_page_write', true) = 'on' THEN
        NEW.created_at := OLD.created_at;
        NEW.updated_at := NOW();
        RETURN NEW;
    END IF;

    NEW.id := OLD.id;
    NEW.owner_id := OLD.owner_id;
    NEW.verified := OLD.verified;
    NEW.verification_status := OLD.verification_status;
    NEW.is_owner_page := OLD.is_owner_page;
    NEW.followers_count := OLD.followers_count;
    NEW.likes_count := OLD.likes_count;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_page_columns() FROM PUBLIC;

-- Transfer Page/Group stewardship to the longest-tenured remaining admin;
-- otherwise remove the entity so no orphaned identity remains.
CREATE OR REPLACE FUNCTION chatty.transfer_or_remove_owned_identities(p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_page RECORD;
    v_community RECORD;
    v_heir UUID;
BEGIN
    PERFORM set_config('chatty.internal_page_write', 'on', true);
    PERFORM set_config('chatty.internal_community_write', 'on', true);

    FOR v_page IN SELECT id FROM chatty.pages WHERE owner_id = p_user_id LOOP
        SELECT user_id INTO v_heir
          FROM chatty.page_members
         WHERE page_id = v_page.id
           AND user_id <> p_user_id
           AND role IN ('admin', 'editor')
         ORDER BY CASE role WHEN 'admin' THEN 0 ELSE 1 END, created_at ASC
         LIMIT 1;
        IF v_heir IS NOT NULL THEN
            UPDATE chatty.pages SET owner_id = v_heir, updated_at = NOW() WHERE id = v_page.id;
            UPDATE chatty.page_members SET role = 'owner'
             WHERE page_id = v_page.id AND user_id = v_heir;
        ELSE
            DELETE FROM chatty.pages WHERE id = v_page.id;
        END IF;
    END LOOP;

    FOR v_community IN SELECT id FROM chatty.communities WHERE owner_id = p_user_id LOOP
        SELECT user_id INTO v_heir
          FROM chatty.community_members
         WHERE community_id = v_community.id
           AND user_id <> p_user_id
           AND status = 'active'
           AND role IN ('admin', 'moderator')
         ORDER BY CASE role WHEN 'admin' THEN 0 ELSE 1 END, joined_at ASC
         LIMIT 1;
        IF v_heir IS NOT NULL THEN
            UPDATE chatty.communities SET owner_id = v_heir, updated_at = NOW() WHERE id = v_community.id;
            UPDATE chatty.community_members
               SET role = 'owner', status = 'active'
             WHERE community_id = v_community.id AND user_id = v_heir;
        ELSE
            DELETE FROM chatty.communities WHERE id = v_community.id;
        END IF;
    END LOOP;

    PERFORM set_config('chatty.internal_page_write', 'off', true);
    PERFORM set_config('chatty.internal_community_write', 'off', true);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.transfer_or_remove_owned_identities(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.transfer_or_remove_owned_identities(UUID) TO service_role;

CREATE OR REPLACE FUNCTION chatty.perform_account_deletion(p_user_id UUID, p_reason TEXT DEFAULT 'deletion')
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_email TEXT;
    v_phone TEXT;
BEGIN
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'User id is required' USING ERRCODE = '22023';
    END IF;

    -- Serialize concurrent deletion requests for the same account.
    PERFORM pg_advisory_xact_lock(hashtext('chatty.account_delete.' || p_user_id::TEXT));

    SELECT email, phone INTO v_email, v_phone
      FROM auth.users WHERE id = p_user_id FOR UPDATE;
    IF NOT FOUND THEN
        -- Already deleted: idempotent success.
        RETURN FALSE;
    END IF;

    IF v_email IS NOT NULL THEN
        PERFORM chatty.record_suppressed_identifier('email', v_email);
    END IF;
    IF v_phone IS NOT NULL THEN
        PERFORM chatty.record_suppressed_identifier('phone', v_phone);
    END IF;

    PERFORM chatty.revoke_all_user_sessions(p_user_id);
    PERFORM chatty.transfer_or_remove_owned_identities(p_user_id);

    IF to_regclass('chatty.push_deliveries') IS NOT NULL THEN
        DELETE FROM chatty.push_deliveries
         WHERE notification_id IN (
             SELECT id FROM chatty.notifications WHERE user_id = p_user_id
         );
    END IF;

    -- Deleting the auth user cascades through profiles and all personal data
    -- (posts, comments, messages, media metadata, preferences, tokens).
    DELETE FROM auth.users WHERE id = p_user_id;

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (NULL, 'account.delete', 'user', p_user_id,
            jsonb_build_object('reason', COALESCE(p_reason, 'deletion')));
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.perform_account_deletion(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.perform_account_deletion(UUID, TEXT) TO service_role;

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
    RETURN chatty.perform_account_deletion(v_uid, 'deletion');
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_my_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_my_account() TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.deactivate_my_account()
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_now TIMESTAMPTZ := NOW();
    v_due_at TIMESTAMPTZ := v_now + INTERVAL '15 days';
    v_previous TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);
    UPDATE chatty.profiles
       SET deactivated_at = COALESCE(deactivated_at, v_now),
           last_active_at = NULL
     WHERE id = v_uid;
    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);

    UPDATE chatty.profiles SET deactivated_at = v_now WHERE id = v_uid AND deactivated_at IS NULL;

    -- Block GoTrue sign-in/refresh for the entire deactivation window.
    BEGIN
        UPDATE auth.users
           SET banned_until = GREATEST(COALESCE(banned_until, v_due_at), v_due_at)
         WHERE id = v_uid;
    EXCEPTION WHEN OTHERS THEN
        NULL;
    END;

    PERFORM chatty.revoke_all_user_sessions(v_uid);

    INSERT INTO chatty.account_deletion_jobs (user_id, reason, due_at, status, next_attempt_at)
    VALUES (v_uid, 'deactivation_expiry', v_due_at, 'pending', v_due_at)
    ON CONFLICT (user_id, reason) DO UPDATE
        SET due_at = LEAST(chatty.account_deletion_jobs.due_at, EXCLUDED.due_at),
            status = CASE WHEN chatty.account_deletion_jobs.status = 'completed'
                          THEN 'pending' ELSE chatty.account_deletion_jobs.status END,
            next_attempt_at = LEAST(chatty.account_deletion_jobs.next_attempt_at, EXCLUDED.next_attempt_at),
            updated_at = NOW();

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'account.deactivate', 'user', v_uid,
            jsonb_build_object('deletion_due_at', v_due_at));
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.deactivate_my_account() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.deactivate_my_account() TO postgres, authenticated, service_role;

-- Reactivation during the 15-day window is intentionally no longer available.
DROP FUNCTION IF EXISTS chatty.reactivate_my_account();

CREATE OR REPLACE FUNCTION chatty.process_due_account_deletions(p_limit INTEGER DEFAULT 25)
RETURNS TABLE (user_id UUID, outcome TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_job RECORD;
    v_count INTEGER := 0;
    v_due TIMESTAMPTZ;
BEGIN
    FOR v_job IN
        SELECT j.id, j.user_id, j.reason, j.attempts
          FROM chatty.account_deletion_jobs j
          LEFT JOIN chatty.profiles p ON p.id = j.user_id
         WHERE j.status IN ('pending', 'failed')
           AND j.due_at <= NOW()
           AND j.next_attempt_at <= NOW()
           AND (
               j.reason <> 'deactivation_expiry'
               OR (p.deactivated_at IS NOT NULL AND p.deactivated_at <= NOW() - INTERVAL '15 days')
               OR p.id IS NULL
           )
         ORDER BY j.due_at ASC
         LIMIT LEAST(GREATEST(COALESCE(p_limit, 25), 1), 100)
         FOR UPDATE OF j SKIP LOCKED
    LOOP
        v_count := v_count + 1;
        UPDATE chatty.account_deletion_jobs
           SET status = 'processing', locked_at = NOW(), attempts = attempts + 1, updated_at = NOW()
         WHERE id = v_job.id;
        BEGIN
            PERFORM chatty.perform_account_deletion(v_job.user_id, v_job.reason);
            UPDATE chatty.account_deletion_jobs
               SET status = 'completed', completed_at = NOW(), last_error = NULL, updated_at = NOW()
             WHERE id = v_job.id;
            user_id := v_job.user_id;
            outcome := 'deleted';
            RETURN NEXT;
        EXCEPTION WHEN OTHERS THEN
            UPDATE chatty.account_deletion_jobs
               SET status = 'failed',
                   last_error = left(SQLERRM, 1000),
                   next_attempt_at = NOW() + make_interval(mins => LEAST(60 * GREATEST(v_job.attempts + 1, 1), 1440)),
                   locked_at = NULL,
                   updated_at = NOW()
             WHERE id = v_job.id;
            user_id := v_job.user_id;
            outcome := 'retry_scheduled';
            RETURN NEXT;
        END;
    END LOOP;
    RETURN;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.process_due_account_deletions(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.process_due_account_deletions(INTEGER) TO service_role;

COMMENT ON FUNCTION chatty.process_due_account_deletions(INTEGER) IS
    'Idempotent scheduled worker for permanent deletion of accounts deactivated >= 15 days ago. Intended to be executed by pg_cron or a service-role scheduler.';

-- Install the scheduled worker when pg_cron is available (Supabase production).
-- Local/disposable test databases without pg_cron simply skip this block; the
-- service_role can also invoke process_due_account_deletions() from a scheduler.
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_available_extensions WHERE name = 'pg_cron'
    ) THEN
        BEGIN
            CREATE EXTENSION IF NOT EXISTS pg_cron;
            EXECUTE $cron$
                SELECT cron.schedule(
                    'chatty-process-due-account-deletions',
                    '*/15 * * * *',
                    $job$SELECT chatty.process_due_account_deletions(25);$job$
                )
            $cron$;
        EXCEPTION WHEN OTHERS THEN
            RAISE NOTICE 'pg_cron schedule not installed: %', SQLERRM;
        END;
    END IF;
END $$;

-- Backfill deletion job completion when an account is deleted directly.
CREATE OR REPLACE FUNCTION chatty.complete_account_deletion_jobs()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    UPDATE chatty.account_deletion_jobs
       SET status = 'completed', completed_at = COALESCE(completed_at, NOW()), updated_at = NOW()
     WHERE user_id = OLD.id
       AND status <> 'completed';
    RETURN OLD;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.complete_account_deletion_jobs() FROM PUBLIC;
DROP TRIGGER IF EXISTS complete_account_deletion_jobs_trigger ON auth.users;
CREATE TRIGGER complete_account_deletion_jobs_trigger
    AFTER DELETE ON auth.users
    FOR EACH ROW EXECUTE FUNCTION chatty.complete_account_deletion_jobs();

