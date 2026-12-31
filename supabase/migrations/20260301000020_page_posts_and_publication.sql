-- ============================================================================
-- Migration: 20260301000020_page_posts_and_publication.sql
-- Description: Pages become complete publishing entities.
--   1. Posts can belong to a Page (`page_id`) in addition to communities.
--   2. Secure `create_page_post` RPC limited to the Page owner and admins.
--   3. `get_page_posts` read RPC with the existing post row shape.
--   4. Page posts are hidden from personal feeds and visible only when the
--      Page is viewable.
--   5. Page owners/admins can edit, delete, hide and archive Page posts.
--   6. RLS, ownership and badge protections are preserved.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Schema
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.posts
    ADD COLUMN IF NOT EXISTS page_id UUID REFERENCES chatty.pages(id) ON DELETE CASCADE;

ALTER TABLE chatty.posts DROP CONSTRAINT IF EXISTS posts_visibility_check;
ALTER TABLE chatty.posts
    ADD CONSTRAINT posts_visibility_check
    CHECK (visibility IN ('public', 'followers', 'private', 'community', 'page'));

ALTER TABLE chatty.posts DROP CONSTRAINT IF EXISTS posts_community_visibility_check;
ALTER TABLE chatty.posts
    ADD CONSTRAINT posts_community_visibility_check
    CHECK (
        (community_id IS NULL AND page_id IS NULL AND visibility IN ('public', 'followers', 'private'))
        OR (community_id IS NOT NULL AND page_id IS NULL AND visibility = 'community')
        OR (page_id IS NOT NULL AND community_id IS NULL AND visibility = 'page')
    );

CREATE INDEX IF NOT EXISTS posts_page_created_idx
    ON chatty.posts (page_id, created_at DESC, id DESC)
    WHERE page_id IS NOT NULL;

-- Helper: page owner or admin check used by post management RPCs.
CREATE OR REPLACE FUNCTION chatty.is_page_admin(p_page_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_user_id IS NOT NULL AND (
        EXISTS (
            SELECT 1 FROM chatty.pages p
            WHERE p.id = p_page_id AND p.owner_id = p_user_id
        )
        OR chatty.page_role(p_page_id, p_user_id) IN ('owner', 'admin')
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_page_admin(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_page_admin(UUID, UUID) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Column protection: page_id is server managed
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.protect_post_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    NEW.id := OLD.id;
    NEW.author_id := OLD.author_id;
    NEW.visibility := OLD.visibility;
    NEW.community_id := OLD.community_id;
    NEW.page_id := OLD.page_id;
    NEW.repost_of := OLD.repost_of;
    NEW.quoted_post_id := OLD.quoted_post_id;
    NEW.link_url := OLD.link_url;
    NEW.link_title := OLD.link_title;
    NEW.link_description := OLD.link_description;
    NEW.link_image := OLD.link_image;
    NEW.location := OLD.location;
    NEW.created_at := OLD.created_at;
    NEW.is_anonymous := OLD.is_anonymous;
    NEW.updated_at := NOW();

    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_post_write', true) = 'on' THEN
        IF NEW.content IS DISTINCT FROM OLD.content THEN
            NEW.edited_at := COALESCE(NEW.edited_at, NOW());
        END IF;
        RETURN NEW;
    END IF;

    NEW.is_hidden := OLD.is_hidden;
    NEW.is_archived := OLD.is_archived;
    NEW.likes_count := OLD.likes_count;
    NEW.comments_count := OLD.comments_count;
    NEW.reposts_count := OLD.reposts_count;
    NEW.shares_count := OLD.shares_count;
    IF NEW.content IS DISTINCT FROM OLD.content THEN
        NEW.edited_at := NOW();
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_post_columns() FROM PUBLIC;

-- ----------------------------------------------------------------------------
-- 3. Visibility: Page posts follow the Page visibility rules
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
              po.is_archived = FALSE
              OR pr.id = p_viewer
              OR chatty.is_moderator(p_viewer)
          )
          AND (
              pr.id = p_viewer
              OR chatty.is_moderator(p_viewer)
              OR (po.page_id IS NOT NULL AND chatty.is_page_admin(po.page_id, p_viewer))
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
                  po.page_id IS NOT NULL
                  AND chatty.can_view_page(po.page_id, p_viewer)
              )
              OR (
                  po.page_id IS NULL
                  AND po.community_id IS NOT NULL
                  AND c.id IS NOT NULL
                  AND (
                      c.is_private = FALSE
                      OR chatty.is_community_member(po.community_id, p_viewer)
                      OR pr.id = p_viewer
                  )
              )
              OR (
                  po.page_id IS NULL
                  AND po.community_id IS NULL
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
REVOKE EXECUTE ON FUNCTION chatty.can_view_post(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_view_post(UUID, UUID)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Page publishing RPC
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.create_page_post(
    p_page_id UUID,
    p_content TEXT DEFAULT '',
    p_media JSONB DEFAULT '[]'::jsonb
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_content TEXT := btrim(COALESCE(p_content, ''));
    v_media JSONB := COALESCE(p_media, '[]'::jsonb);
    v_item JSONB;
    v_type TEXT;
    v_path TEXT;
    v_url TEXT;
    v_count INTEGER;
    v_video_count INTEGER := 0;
    v_position SMALLINT := 0;
    v_post_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF p_page_id IS NULL OR NOT EXISTS (SELECT 1 FROM chatty.pages WHERE id = p_page_id) THEN
        RAISE EXCEPTION 'Page not found' USING ERRCODE = 'P0002';
    END IF;
    IF NOT chatty.is_page_admin(p_page_id, v_uid) THEN
        RAISE EXCEPTION 'Only page owners and admins can publish as this page' USING ERRCODE = '42501';
    END IF;
    IF char_length(v_content) > 2000 THEN
        RAISE EXCEPTION 'Post content exceeds 2000 characters' USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_media) <> 'array' THEN
        RAISE EXCEPTION 'Invalid media payload' USING ERRCODE = '22023';
    END IF;
    v_count := jsonb_array_length(v_media);
    IF v_count > 4 THEN
        RAISE EXCEPTION 'A post can include at most 4 media items' USING ERRCODE = '22023';
    END IF;
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_media) LOOP
        v_type := v_item ->> 'type';
        v_path := v_item ->> 'storage_path';
        v_url := v_item ->> 'url';
        IF v_type NOT IN ('image', 'video') THEN
            RAISE EXCEPTION 'Unsupported media type' USING ERRCODE = '22023';
        END IF;
        IF v_path IS NULL OR v_path NOT LIKE v_uid::TEXT || '/%' OR position('..' IN v_path) > 0 THEN
            RAISE EXCEPTION 'Media path is not owned by the author' USING ERRCODE = '42501';
        END IF;
        IF v_url IS NULL OR v_url !~* '^https?://[^\s]+$' THEN
            RAISE EXCEPTION 'Invalid media URL' USING ERRCODE = '22023';
        END IF;
        IF v_type = 'video' THEN
            v_video_count := v_video_count + 1;
        END IF;
    END LOOP;
    IF v_video_count > 1 THEN
        RAISE EXCEPTION 'A post can include at most one video' USING ERRCODE = '22023';
    END IF;
    IF v_video_count = 1 AND v_count > 1 THEN
        RAISE EXCEPTION 'A video cannot be combined with other media' USING ERRCODE = '22023';
    END IF;
    IF v_content = '' AND v_count = 0 THEN
        RAISE EXCEPTION 'Write something or attach media' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.posts (author_id, content, visibility, page_id)
    VALUES (v_uid, v_content, 'page', p_page_id)
    RETURNING id INTO v_post_id;

    FOR v_item IN SELECT value FROM jsonb_array_elements(v_media) LOOP
        INSERT INTO chatty.post_media (
            post_id, media_type, storage_path, url, thumbnail_url,
            width, height, duration_seconds, alt_text, position
        ) VALUES (
            v_post_id, v_item ->> 'type', v_item ->> 'storage_path', v_item ->> 'url',
            NULLIF(v_item ->> 'thumbnail_url', ''),
            CASE WHEN (v_item ->> 'width') ~ '^[0-9]{1,5}$' THEN (v_item ->> 'width')::INTEGER END,
            CASE WHEN (v_item ->> 'height') ~ '^[0-9]{1,5}$' THEN (v_item ->> 'height')::INTEGER END,
            CASE WHEN (v_item ->> 'duration_seconds') ~ '^[0-9]{1,6}(\.[0-9]{1,2})?$' THEN (v_item ->> 'duration_seconds')::NUMERIC(8,2) END,
            left(NULLIF(v_item ->> 'alt_text', ''), 300),
            v_position
        );
        v_position := v_position + 1;
    END LOOP;

    RETURN v_post_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_page_post(UUID, TEXT, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_page_post(UUID, TEXT, JSONB)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Page feed read RPC (same row shape as get_posts)
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.get_page_posts(UUID, INTEGER, INTEGER);
CREATE OR REPLACE FUNCTION chatty.get_page_posts(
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
    author_vip_title TEXT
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
        po.author_id,
        po.content,
        po.visibility,
        po.community_id,
        po.page_id,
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
        po.is_archived,
        COALESCE(po.is_anonymous, FALSE),
        COALESCE(po.shares_count, 0),
        pr.username,
        pr.display_name,
        pr.avatar_url,
        pr.verified,
        pr.is_private,
        COALESCE(pr.is_vip, FALSE),
        pr.vip_title
    FROM chatty.posts po
    JOIN chatty.profiles pr ON pr.id = po.author_id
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

-- ----------------------------------------------------------------------------
-- 6. Personal and following feeds exclude Page posts
-- ----------------------------------------------------------------------------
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
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE po.author_id END,
        po.content, po.visibility, po.community_id, po.repost_of, po.quoted_post_id,
        po.link_url, po.link_title, po.link_description, po.link_image, po.location,
        po.likes_count, po.comments_count, po.reposts_count,
        po.created_at, po.updated_at, po.edited_at, po.is_hidden,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.username END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.display_name END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.avatar_url END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE pr.verified END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE pr.is_private END
    FROM chatty.posts po
    JOIN chatty.profiles pr ON pr.id = po.author_id
    CROSS JOIN bounds
    WHERE auth.uid() IS NOT NULL
      AND po.page_id IS NULL
      AND chatty.can_view_post(po.id, auth.uid())
      AND po.is_hidden = FALSE
      AND (p_community_id IS NULL OR po.community_id = p_community_id)
      AND (p_author_id IS NULL OR po.author_id = p_author_id)
      AND (
          p_following_only IS FALSE
          OR EXISTS (
              SELECT 1 FROM chatty.follows f
              WHERE f.follower_id = auth.uid() AND f.following_id = po.author_id AND f.status = 'accepted'
          )
      )
      AND (
          p_cursor_created_at IS NULL
          OR (p_cursor_id IS NOT NULL AND (po.created_at, po.id) < (p_cursor_created_at, p_cursor_id))
      )
    ORDER BY po.created_at DESC, po.id DESC
    LIMIT (SELECT page_size FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 7. Page administrators can manage Page posts
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.update_post_content(p_post_id UUID, p_content TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_content TEXT := btrim(COALESCE(p_content, ''));
    v_post chatty.posts%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF char_length(v_content) > 2000 THEN
        RAISE EXCEPTION 'Post content exceeds 2000 characters' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_post FROM chatty.posts WHERE id = p_post_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_post.author_id <> v_uid
       AND NOT (v_post.page_id IS NOT NULL AND chatty.is_page_admin(v_post.page_id, v_uid)) THEN
        RAISE EXCEPTION 'Only the author or page admins can edit this post' USING ERRCODE = '42501';
    END IF;
    IF v_post.repost_of IS NOT NULL THEN
        RAISE EXCEPTION 'Reposts cannot be edited' USING ERRCODE = '22023';
    END IF;
    UPDATE chatty.posts SET content = v_content WHERE id = p_post_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.update_post_content(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.update_post_content(UUID, TEXT) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.delete_post(p_post_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_post chatty.posts%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO v_post FROM chatty.posts WHERE id = p_post_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_post.author_id <> v_uid
       AND NOT chatty.is_moderator(v_uid)
       AND NOT (v_post.page_id IS NOT NULL AND chatty.is_page_admin(v_post.page_id, v_uid)) THEN
        RAISE EXCEPTION 'Not permitted to delete this post' USING ERRCODE = '42501';
    END IF;
    DELETE FROM chatty.posts WHERE id = p_post_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_post(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_post(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.set_post_hidden(p_post_id UUID, p_hidden BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_post chatty.posts%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO v_post FROM chatty.posts WHERE id = p_post_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_post.author_id <> v_uid
       AND NOT chatty.is_moderator(v_uid)
       AND NOT (v_post.page_id IS NOT NULL AND chatty.is_page_admin(v_post.page_id, v_uid)) THEN
        RAISE EXCEPTION 'Not permitted to change this post' USING ERRCODE = '42501';
    END IF;
    UPDATE chatty.posts SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_post_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_post_hidden(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_post_hidden(UUID, BOOLEAN) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.set_post_archived(p_post_id UUID, p_archived BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_post chatty.posts%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO v_post FROM chatty.posts WHERE id = p_post_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_post.author_id <> v_uid
       AND NOT chatty.is_moderator(v_uid)
       AND NOT (v_post.page_id IS NOT NULL AND chatty.is_page_admin(v_post.page_id, v_uid)) THEN
        RAISE EXCEPTION 'Not permitted to change this post' USING ERRCODE = '42501';
    END IF;
    UPDATE chatty.posts SET is_archived = COALESCE(p_archived, TRUE) WHERE id = p_post_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_post_archived(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_post_archived(UUID, BOOLEAN) TO postgres, authenticated, service_role;

-- Reload the PostgREST schema cache so new RPCs are available immediately.
NOTIFY pgrst, 'reload schema';
