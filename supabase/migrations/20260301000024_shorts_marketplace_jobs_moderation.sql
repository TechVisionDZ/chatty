-- ============================================================================
-- Migration: 20260301000024_shorts_marketplace_jobs_moderation.sql
-- Description:
--   * Shorts / Reels: videos, views, likes, comments, hashtags, RPCs, RLS.
--   * Marketplace: free listings + media, statuses, RLS, search RPC.
--   * Jobs: listings, applications, statuses, RLS, RPCs.
--   * Reporting & moderation expansion for pages, shorts, listings and jobs,
--     new reasons/statuses, owner alerts and admin overview.
--   * Storage buckets and policies for shorts and marketplace media.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Shorts / Reels
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.shorts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    caption VARCHAR(2200),
    video_path TEXT NOT NULL,
    video_url TEXT NOT NULL CHECK (video_url ~* '^https?://[^\s]+$'),
    thumbnail_url TEXT,
    duration_seconds NUMERIC(6, 2) CHECK (duration_seconds IS NULL OR (duration_seconds > 0 AND duration_seconds <= 180)),
    visibility TEXT NOT NULL DEFAULT 'public' CHECK (visibility IN ('public', 'followers')),
    is_hidden BOOLEAN NOT NULL DEFAULT FALSE,
    views_count INTEGER NOT NULL DEFAULT 0 CHECK (views_count >= 0),
    likes_count INTEGER NOT NULL DEFAULT 0 CHECK (likes_count >= 0),
    comments_count INTEGER NOT NULL DEFAULT 0 CHECK (comments_count >= 0),
    shares_count INTEGER NOT NULL DEFAULT 0 CHECK (shares_count >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS shorts_created_idx ON chatty.shorts (created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS shorts_author_created_idx ON chatty.shorts (author_id, created_at DESC);

CREATE TABLE IF NOT EXISTS chatty.short_hashtags (
    short_id UUID NOT NULL REFERENCES chatty.shorts(id) ON DELETE CASCADE,
    hashtag_id BIGINT NOT NULL REFERENCES chatty.hashtags(id) ON DELETE CASCADE,
    PRIMARY KEY (short_id, hashtag_id)
);
CREATE INDEX IF NOT EXISTS short_hashtags_hashtag_idx ON chatty.short_hashtags (hashtag_id);

CREATE TABLE IF NOT EXISTS chatty.short_views (
    short_id UUID NOT NULL REFERENCES chatty.shorts(id) ON DELETE CASCADE,
    viewer_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    completed BOOLEAN NOT NULL DEFAULT FALSE,
    viewed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (short_id, viewer_id)
);

CREATE TABLE IF NOT EXISTS chatty.short_likes (
    short_id UUID NOT NULL REFERENCES chatty.shorts(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (short_id, user_id)
);

CREATE TABLE IF NOT EXISTS chatty.short_comments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    short_id UUID NOT NULL REFERENCES chatty.shorts(id) ON DELETE CASCADE,
    author_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    parent_id UUID REFERENCES chatty.short_comments(id) ON DELETE CASCADE,
    content VARCHAR(1000) NOT NULL CHECK (char_length(btrim(content)) BETWEEN 1 AND 1000),
    is_hidden BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS short_comments_short_idx ON chatty.short_comments (short_id, created_at DESC);

CREATE OR REPLACE FUNCTION chatty.can_view_short(p_short_id UUID, p_viewer UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM chatty.shorts s
        JOIN chatty.profiles pr ON pr.id = s.author_id
        WHERE s.id = p_short_id
          AND (s.is_hidden = FALSE OR pr.id = p_viewer OR chatty.is_moderator(p_viewer))
          AND (pr.id = p_viewer OR chatty.is_blocked_between(p_viewer, s.author_id) = FALSE)
          AND (
              pr.id = p_viewer
              OR (
                  pr.deactivated_at IS NULL
                  AND pr.is_suspended = FALSE
                  AND (
                      (s.visibility = 'public' AND pr.is_private = FALSE)
                      OR chatty.is_accepted_follower(p_viewer, s.author_id)
                  )
              )
          )
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.can_view_short(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_view_short(UUID, UUID) TO postgres, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.protect_short_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR chatty.is_moderator(auth.uid()) THEN
        RETURN NEW;
    END IF;
    NEW.id := OLD.id;
    NEW.author_id := OLD.author_id;
    NEW.video_path := OLD.video_path;
    NEW.video_url := OLD.video_url;
    NEW.views_count := OLD.views_count;
    NEW.likes_count := OLD.likes_count;
    NEW.comments_count := OLD.comments_count;
    NEW.shares_count := OLD.shares_count;
    NEW.is_hidden := OLD.is_hidden;
    NEW.created_at := OLD.created_at;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_short_columns() FROM PUBLIC;
DROP TRIGGER IF EXISTS trg_protect_short_columns ON chatty.shorts;
CREATE TRIGGER trg_protect_short_columns
    BEFORE UPDATE ON chatty.shorts
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_short_columns();
DROP TRIGGER IF EXISTS set_shorts_updated_at ON chatty.shorts;
CREATE TRIGGER set_shorts_updated_at
    BEFORE UPDATE ON chatty.shorts
    FOR EACH ROW EXECUTE FUNCTION chatty.set_updated_at();

ALTER TABLE chatty.shorts ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.short_hashtags ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.short_views ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.short_likes ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.short_comments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Shorts viewable when permitted" ON chatty.shorts;
CREATE POLICY "Shorts viewable when permitted"
    ON chatty.shorts FOR SELECT
    USING (chatty.can_view_short(id, auth.uid()));
DROP POLICY IF EXISTS "Authors manage their shorts" ON chatty.shorts;
CREATE POLICY "Authors manage their shorts"
    ON chatty.shorts FOR ALL
    TO authenticated
    USING (author_id = auth.uid())
    WITH CHECK (author_id = auth.uid());

DROP POLICY IF EXISTS "Short hashtags viewable with short" ON chatty.short_hashtags;
CREATE POLICY "Short hashtags viewable with short"
    ON chatty.short_hashtags FOR SELECT
    USING (chatty.can_view_short(short_id, auth.uid()));

DROP POLICY IF EXISTS "Short views visible to author and viewer" ON chatty.short_views;
CREATE POLICY "Short views visible to author and viewer"
    ON chatty.short_views FOR SELECT
    USING (
        viewer_id = auth.uid()
        OR EXISTS (SELECT 1 FROM chatty.shorts s WHERE s.id = short_views.short_id AND s.author_id = auth.uid())
    );
DROP POLICY IF EXISTS "Users record own short views" ON chatty.short_views;
CREATE POLICY "Users record own short views"
    ON chatty.short_views FOR INSERT
    TO authenticated
    WITH CHECK (viewer_id = auth.uid() AND chatty.can_view_short(short_id, auth.uid()));

DROP POLICY IF EXISTS "Short likes visible with short" ON chatty.short_likes;
CREATE POLICY "Short likes visible with short"
    ON chatty.short_likes FOR SELECT
    USING (chatty.can_view_short(short_id, auth.uid()));
DROP POLICY IF EXISTS "Users manage own short likes" ON chatty.short_likes;
CREATE POLICY "Users manage own short likes"
    ON chatty.short_likes FOR ALL
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid() AND chatty.can_view_short(short_id, auth.uid()));

DROP POLICY IF EXISTS "Short comments visible with short" ON chatty.short_comments;
CREATE POLICY "Short comments visible with short"
    ON chatty.short_comments FOR SELECT
    USING (
        (is_hidden = FALSE OR author_id = auth.uid() OR chatty.is_moderator(auth.uid()))
        AND chatty.can_view_short(short_id, auth.uid())
    );
DROP POLICY IF EXISTS "Users create own short comments" ON chatty.short_comments;
CREATE POLICY "Users create own short comments"
    ON chatty.short_comments FOR INSERT
    TO authenticated
    WITH CHECK (author_id = auth.uid() AND chatty.can_view_short(short_id, auth.uid()));
DROP POLICY IF EXISTS "Users edit or delete own short comments" ON chatty.short_comments;
CREATE POLICY "Users edit or delete own short comments"
    ON chatty.short_comments FOR ALL
    TO authenticated
    USING (author_id = auth.uid() OR chatty.is_moderator(auth.uid()))
    WITH CHECK (author_id = auth.uid());

REVOKE ALL ON chatty.shorts, chatty.short_hashtags, chatty.short_views, chatty.short_likes, chatty.short_comments
    FROM anon, authenticated;
GRANT SELECT ON chatty.shorts, chatty.short_hashtags, chatty.short_views, chatty.short_likes, chatty.short_comments
    TO anon, authenticated, service_role;
GRANT INSERT, UPDATE, DELETE ON chatty.shorts, chatty.short_likes, chatty.short_comments, chatty.short_views
    TO authenticated, service_role;
GRANT ALL ON chatty.shorts, chatty.short_hashtags, chatty.short_views, chatty.short_likes, chatty.short_comments
    TO service_role;

CREATE OR REPLACE FUNCTION chatty.sync_short_hashtags()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_tag TEXT;
BEGIN
    DELETE FROM chatty.short_hashtags WHERE short_id = NEW.id;
    IF NEW.caption IS NULL THEN
        RETURN NEW;
    END IF;
    FOR v_tag IN
        SELECT DISTINCT lower(m[1])
        FROM regexp_matches(NEW.caption, '#([A-Za-z0-9_]{1,50})', 'g') AS m
    LOOP
        INSERT INTO chatty.hashtags (tag) VALUES (v_tag) ON CONFLICT (tag) DO NOTHING;
        INSERT INTO chatty.short_hashtags (short_id, hashtag_id)
        SELECT NEW.id, h.id FROM chatty.hashtags h WHERE h.tag = v_tag
        ON CONFLICT DO NOTHING;
    END LOOP;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_short_hashtags() FROM PUBLIC;
DROP TRIGGER IF EXISTS trg_sync_short_hashtags ON chatty.shorts;
CREATE TRIGGER trg_sync_short_hashtags
    AFTER INSERT OR UPDATE OF caption ON chatty.shorts
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_short_hashtags();

CREATE OR REPLACE FUNCTION chatty.create_short(
    p_video_path TEXT,
    p_video_url TEXT,
    p_thumbnail_url TEXT DEFAULT NULL,
    p_caption TEXT DEFAULT NULL,
    p_duration_seconds NUMERIC DEFAULT NULL,
    p_visibility TEXT DEFAULT 'public'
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
    IF p_video_path IS NULL OR p_video_path NOT LIKE v_uid::TEXT || '/%' OR position('..' IN p_video_path) > 0 THEN
        RAISE EXCEPTION 'Video path is not owned by the author' USING ERRCODE = '42501';
    END IF;
    IF p_video_url IS NULL OR p_video_url !~* '^https?://[^\s]+$' THEN
        RAISE EXCEPTION 'Invalid video URL' USING ERRCODE = '22023';
    END IF;
    IF p_thumbnail_url IS NOT NULL AND p_thumbnail_url <> '' AND p_thumbnail_url !~* '^https?://[^\s]+$' THEN
        RAISE EXCEPTION 'Invalid thumbnail URL' USING ERRCODE = '22023';
    END IF;
    IF p_caption IS NOT NULL AND char_length(p_caption) > 2200 THEN
        RAISE EXCEPTION 'Caption is too long' USING ERRCODE = '22023';
    END IF;
    IF p_duration_seconds IS NOT NULL AND (p_duration_seconds <= 0 OR p_duration_seconds > 180) THEN
        RAISE EXCEPTION 'Short duration must be between 1 and 180 seconds' USING ERRCODE = '22023';
    END IF;
    IF COALESCE(p_visibility, 'public') NOT IN ('public', 'followers') THEN
        RAISE EXCEPTION 'Invalid visibility' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.shorts (author_id, caption, video_path, video_url, thumbnail_url, duration_seconds, visibility)
    VALUES (
        v_uid,
        NULLIF(btrim(COALESCE(p_caption, '')), ''),
        p_video_path,
        p_video_url,
        NULLIF(p_thumbnail_url, ''),
        p_duration_seconds,
        COALESCE(p_visibility, 'public')
    )
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_short(TEXT, TEXT, TEXT, TEXT, NUMERIC, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_short(TEXT, TEXT, TEXT, TEXT, NUMERIC, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.delete_short(p_short_id UUID)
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
    DELETE FROM chatty.shorts WHERE id = p_short_id AND (author_id = v_uid OR chatty.is_moderator(v_uid));
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_short(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_short(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.record_short_view(p_short_id UUID, p_completed BOOLEAN DEFAULT FALSE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_inserted INTEGER := 0;
    v_count INTEGER;
BEGIN
    IF NOT chatty.can_view_short(p_short_id, v_uid) THEN
        RAISE EXCEPTION 'Short not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_uid IS NOT NULL THEN
        INSERT INTO chatty.short_views (short_id, viewer_id, completed)
        VALUES (p_short_id, v_uid, COALESCE(p_completed, FALSE))
        ON CONFLICT (short_id, viewer_id) DO NOTHING;
        GET DIAGNOSTICS v_inserted = ROW_COUNT;
        IF v_inserted > 0 THEN
            UPDATE chatty.shorts SET views_count = views_count + 1 WHERE id = p_short_id;
        ELSIF COALESCE(p_completed, FALSE) THEN
            UPDATE chatty.short_views SET completed = TRUE
             WHERE short_id = p_short_id AND viewer_id = v_uid;
        END IF;
    END IF;
    SELECT views_count INTO v_count FROM chatty.shorts WHERE id = p_short_id;
    RETURN COALESCE(v_count, 0);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.record_short_view(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.record_short_view(UUID, BOOLEAN) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.toggle_short_like(p_short_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_liked BOOLEAN;
    v_author UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.can_view_short(p_short_id, v_uid) THEN
        RAISE EXCEPTION 'Short not found' USING ERRCODE = 'P0002';
    END IF;
    DELETE FROM chatty.short_likes WHERE short_id = p_short_id AND user_id = v_uid;
    IF FOUND THEN
        v_liked := FALSE;
    ELSE
        INSERT INTO chatty.short_likes (short_id, user_id) VALUES (p_short_id, v_uid);
        v_liked := TRUE;
    END IF;
    UPDATE chatty.shorts
       SET likes_count = (SELECT COUNT(*) FROM chatty.short_likes WHERE short_id = p_short_id)
     WHERE id = p_short_id
     RETURNING author_id INTO v_author;
    IF v_liked THEN
        PERFORM chatty.push_notification(
            v_author, v_uid, 'like', 'likes', 'short', p_short_id,
            '{}'::jsonb, 'short_like:' || p_short_id::TEXT || ':' || v_uid::TEXT
        );
    END IF;
    RETURN v_liked;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.toggle_short_like(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.toggle_short_like(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.add_short_comment(
    p_short_id UUID,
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
    v_id UUID;
    v_author UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF NOT chatty.can_view_short(p_short_id, v_uid) THEN
        RAISE EXCEPTION 'Short not found' USING ERRCODE = 'P0002';
    END IF;
    IF p_content IS NULL OR char_length(btrim(p_content)) NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'Invalid comment content' USING ERRCODE = '22023';
    END IF;
    IF p_parent_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM chatty.short_comments WHERE id = p_parent_id AND short_id = p_short_id
    ) THEN
        RAISE EXCEPTION 'Reply target not found' USING ERRCODE = 'P0002';
    END IF;
    INSERT INTO chatty.short_comments (short_id, author_id, parent_id, content)
    VALUES (p_short_id, v_uid, p_parent_id, btrim(p_content))
    RETURNING id INTO v_id;
    UPDATE chatty.shorts
       SET comments_count = (SELECT COUNT(*) FROM chatty.short_comments WHERE short_id = p_short_id AND is_hidden = FALSE)
     WHERE id = p_short_id
     RETURNING author_id INTO v_author;
    PERFORM chatty.push_notification(
        v_author, v_uid, 'comment', 'comments', 'short', p_short_id,
        jsonb_build_object('comment_id', v_id),
        'short_comment:' || v_id::TEXT
    );
    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.add_short_comment(UUID, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.add_short_comment(UUID, TEXT, UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.delete_short_comment(p_comment_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_short UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    DELETE FROM chatty.short_comments
     WHERE id = p_comment_id AND (author_id = v_uid OR chatty.is_moderator(v_uid))
     RETURNING short_id INTO v_short;
    IF v_short IS NOT NULL THEN
        UPDATE chatty.shorts
           SET comments_count = (SELECT COUNT(*) FROM chatty.short_comments WHERE short_id = v_short AND is_hidden = FALSE)
         WHERE id = v_short;
        RETURN TRUE;
    END IF;
    RETURN FALSE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_short_comment(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_short_comment(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_shorts_feed(
    p_limit INTEGER DEFAULT 10,
    p_cursor TIMESTAMPTZ DEFAULT NULL,
    p_hashtag TEXT DEFAULT NULL,
    p_author_id UUID DEFAULT NULL
)
RETURNS TABLE (
    id UUID,
    author_id UUID,
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    author_verified BOOLEAN,
    caption VARCHAR(2200),
    video_url TEXT,
    thumbnail_url TEXT,
    duration_seconds NUMERIC,
    views_count INTEGER,
    likes_count INTEGER,
    comments_count INTEGER,
    shares_count INTEGER,
    created_at TIMESTAMPTZ,
    liked_by_me BOOLEAN,
    hashtags TEXT[]
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        s.id, s.author_id, p.username, p.display_name, p.avatar_url, p.verified,
        s.caption, s.video_url, s.thumbnail_url, s.duration_seconds,
        s.views_count, s.likes_count, s.comments_count, s.shares_count, s.created_at,
        EXISTS (
            SELECT 1 FROM chatty.short_likes sl
            WHERE sl.short_id = s.id AND sl.user_id = auth.uid()
        ) AS liked_by_me,
        COALESCE(
            (SELECT array_agg(h.tag ORDER BY h.tag)
             FROM chatty.short_hashtags sh JOIN chatty.hashtags h ON h.id = sh.hashtag_id
             WHERE sh.short_id = s.id),
            ARRAY[]::TEXT[]
        ) AS hashtags
    FROM chatty.shorts s
    JOIN chatty.profiles p ON p.id = s.author_id
    WHERE chatty.can_view_short(s.id, auth.uid())
      AND NOT chatty.is_user_hidden(auth.uid(), s.author_id)
      AND (p_cursor IS NULL OR s.created_at < p_cursor)
      AND (p_author_id IS NULL OR s.author_id = p_author_id)
      AND (
          p_hashtag IS NULL OR btrim(p_hashtag) = '' OR EXISTS (
              SELECT 1 FROM chatty.short_hashtags sh
              JOIN chatty.hashtags h ON h.id = sh.hashtag_id
              WHERE sh.short_id = s.id AND h.tag = lower(ltrim(btrim(p_hashtag), '#'))
          )
      )
    ORDER BY s.created_at DESC, s.id DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 10), 1), 50);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_shorts_feed(INTEGER, TIMESTAMPTZ, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_shorts_feed(INTEGER, TIMESTAMPTZ, TEXT, UUID)
    TO postgres, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_short_comments(
    p_short_id UUID,
    p_limit INTEGER DEFAULT 50,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    short_id UUID,
    author_id UUID,
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    content VARCHAR(1000),
    parent_id UUID,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT c.id, c.short_id, c.author_id, p.username, p.display_name, p.avatar_url,
           c.content, c.parent_id, c.created_at
    FROM chatty.short_comments c
    JOIN chatty.profiles p ON p.id = c.author_id
    WHERE c.short_id = p_short_id
      AND c.is_hidden = FALSE
      AND chatty.can_view_short(p_short_id, auth.uid())
    ORDER BY c.created_at ASC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200)
    OFFSET GREATEST(COALESCE(p_offset, 0), 0);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_short_comments(UUID, INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_short_comments(UUID, INTEGER, INTEGER)
    TO postgres, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Marketplace (100% free: no fee/commission columns or logic)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.marketplace_listings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    seller_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    title VARCHAR(150) NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 150),
    description TEXT NOT NULL CHECK (char_length(description) <= 5000),
    category VARCHAR(60) NOT NULL CHECK (char_length(btrim(category)) BETWEEN 1 AND 60),
    price NUMERIC(12, 2) NOT NULL DEFAULT 0 CHECK (price >= 0),
    currency VARCHAR(3) NOT NULL DEFAULT 'USD' CHECK (currency ~ '^[A-Z]{3}$'),
    country VARCHAR(80),
    address VARCHAR(200),
    phone VARCHAR(30),
    email TEXT CHECK (email IS NULL OR email = '' OR email ~* '^[^\s@]+@[^\s@]+\.[^\s@]+$'),
    contact_phone_visible BOOLEAN NOT NULL DEFAULT FALSE,
    contact_email_visible BOOLEAN NOT NULL DEFAULT FALSE,
    status TEXT NOT NULL DEFAULT 'available' CHECK (status IN ('available', 'reserved', 'sold', 'closed')),
    is_hidden BOOLEAN NOT NULL DEFAULT FALSE,
    views_count INTEGER NOT NULL DEFAULT 0 CHECK (views_count >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS marketplace_listings_status_created_idx
    ON chatty.marketplace_listings (status, created_at DESC) WHERE is_hidden = FALSE;
CREATE INDEX IF NOT EXISTS marketplace_listings_seller_idx ON chatty.marketplace_listings (seller_id);
CREATE INDEX IF NOT EXISTS marketplace_listings_category_idx ON chatty.marketplace_listings (category, country);

CREATE TABLE IF NOT EXISTS chatty.marketplace_media (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    listing_id UUID NOT NULL REFERENCES chatty.marketplace_listings(id) ON DELETE CASCADE,
    media_type TEXT NOT NULL CHECK (media_type IN ('image', 'video')),
    storage_path TEXT,
    url TEXT NOT NULL CHECK (url ~* '^https?://[^\s]+$'),
    position INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS marketplace_media_listing_idx ON chatty.marketplace_media (listing_id, position);

CREATE OR REPLACE FUNCTION chatty.protect_marketplace_listing_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR chatty.is_moderator(auth.uid()) THEN
        RETURN NEW;
    END IF;
    NEW.id := OLD.id;
    NEW.seller_id := OLD.seller_id;
    NEW.views_count := OLD.views_count;
    NEW.is_hidden := OLD.is_hidden;
    NEW.created_at := OLD.created_at;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_marketplace_listing_columns() FROM PUBLIC;
DROP TRIGGER IF EXISTS trg_protect_marketplace_listing_columns ON chatty.marketplace_listings;
CREATE TRIGGER trg_protect_marketplace_listing_columns
    BEFORE UPDATE ON chatty.marketplace_listings
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_marketplace_listing_columns();
DROP TRIGGER IF EXISTS set_marketplace_listings_updated_at ON chatty.marketplace_listings;
CREATE TRIGGER set_marketplace_listings_updated_at
    BEFORE UPDATE ON chatty.marketplace_listings
    FOR EACH ROW EXECUTE FUNCTION chatty.set_updated_at();

ALTER TABLE chatty.marketplace_listings ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.marketplace_media ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Marketplace listings are publicly readable unless hidden" ON chatty.marketplace_listings;
CREATE POLICY "Marketplace listings are publicly readable unless hidden"
    ON chatty.marketplace_listings FOR SELECT
    USING (
        (is_hidden = FALSE OR seller_id = auth.uid() OR chatty.is_moderator(auth.uid()))
        AND NOT chatty.is_blocked_between(auth.uid(), seller_id)
    );
DROP POLICY IF EXISTS "Sellers create their own marketplace listings" ON chatty.marketplace_listings;
CREATE POLICY "Sellers create their own marketplace listings"
    ON chatty.marketplace_listings FOR INSERT
    TO authenticated
    WITH CHECK (seller_id = auth.uid() AND NOT chatty.is_account_blocked(auth.uid()));
DROP POLICY IF EXISTS "Sellers update their own marketplace listings" ON chatty.marketplace_listings;
CREATE POLICY "Sellers update their own marketplace listings"
    ON chatty.marketplace_listings FOR UPDATE
    TO authenticated
    USING (seller_id = auth.uid())
    WITH CHECK (seller_id = auth.uid());
DROP POLICY IF EXISTS "Sellers delete their own marketplace listings" ON chatty.marketplace_listings;
CREATE POLICY "Sellers delete their own marketplace listings"
    ON chatty.marketplace_listings FOR DELETE
    TO authenticated
    USING (seller_id = auth.uid() OR chatty.is_moderator(auth.uid()));

DROP POLICY IF EXISTS "Marketplace media visible with listing" ON chatty.marketplace_media;
CREATE POLICY "Marketplace media visible with listing"
    ON chatty.marketplace_media FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM chatty.marketplace_listings l
            WHERE l.id = marketplace_media.listing_id
              AND (l.is_hidden = FALSE OR l.seller_id = auth.uid() OR chatty.is_moderator(auth.uid()))
              AND NOT chatty.is_blocked_between(auth.uid(), l.seller_id)
        )
    );
DROP POLICY IF EXISTS "Sellers manage their listing media" ON chatty.marketplace_media;
CREATE POLICY "Sellers manage their listing media"
    ON chatty.marketplace_media FOR ALL
    TO authenticated
    USING (
        EXISTS (SELECT 1 FROM chatty.marketplace_listings l WHERE l.id = listing_id AND l.seller_id = auth.uid())
    )
    WITH CHECK (
        EXISTS (SELECT 1 FROM chatty.marketplace_listings l WHERE l.id = listing_id AND l.seller_id = auth.uid())
    );

REVOKE ALL ON chatty.marketplace_listings, chatty.marketplace_media FROM anon, authenticated;
GRANT SELECT ON chatty.marketplace_listings, chatty.marketplace_media TO anon, authenticated, service_role;
GRANT INSERT, UPDATE, DELETE ON chatty.marketplace_listings, chatty.marketplace_media TO authenticated, service_role;
GRANT ALL ON chatty.marketplace_listings, chatty.marketplace_media TO service_role;

CREATE OR REPLACE FUNCTION chatty.create_marketplace_listing(
    p_title TEXT,
    p_description TEXT,
    p_category TEXT,
    p_price NUMERIC,
    p_currency TEXT DEFAULT 'USD',
    p_country TEXT DEFAULT NULL,
    p_address TEXT DEFAULT NULL,
    p_phone TEXT DEFAULT NULL,
    p_email TEXT DEFAULT NULL,
    p_contact_phone_visible BOOLEAN DEFAULT FALSE,
    p_contact_email_visible BOOLEAN DEFAULT FALSE,
    p_media JSONB DEFAULT '[]'::jsonb
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_id UUID;
    v_item JSONB;
    v_index INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF p_title IS NULL OR char_length(btrim(p_title)) NOT BETWEEN 1 AND 150 THEN
        RAISE EXCEPTION 'Invalid title' USING ERRCODE = '22023';
    END IF;
    IF p_description IS NULL OR char_length(btrim(p_description)) < 1 OR char_length(p_description) > 5000 THEN
        RAISE EXCEPTION 'Invalid description' USING ERRCODE = '22023';
    END IF;
    IF p_category IS NULL OR char_length(btrim(p_category)) NOT BETWEEN 1 AND 60 THEN
        RAISE EXCEPTION 'Invalid category' USING ERRCODE = '22023';
    END IF;
    IF p_price IS NULL OR p_price < 0 THEN
        RAISE EXCEPTION 'Invalid price' USING ERRCODE = '22023';
    END IF;
    IF p_currency IS NULL OR upper(p_currency) !~ '^[A-Z]{3}$' THEN
        RAISE EXCEPTION 'Invalid currency' USING ERRCODE = '22023';
    END IF;
    IF p_email IS NOT NULL AND btrim(p_email) <> '' AND p_email !~* '^[^\s@]+@[^\s@]+\.[^\s@]+$' THEN
        RAISE EXCEPTION 'Invalid email address' USING ERRCODE = '22023';
    END IF;
    IF p_media IS NOT NULL AND jsonb_typeof(p_media) <> 'array' THEN
        RAISE EXCEPTION 'Media must be an array' USING ERRCODE = '22023';
    END IF;
    IF jsonb_array_length(COALESCE(p_media, '[]'::jsonb)) > 10 THEN
        RAISE EXCEPTION 'Too many media attachments' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.marketplace_listings (
        seller_id, title, description, category, price, currency, country, address,
        phone, email, contact_phone_visible, contact_email_visible
    ) VALUES (
        v_uid, btrim(p_title), btrim(p_description), btrim(p_category), p_price, upper(p_currency),
        NULLIF(btrim(COALESCE(p_country, '')), ''), NULLIF(btrim(COALESCE(p_address, '')), ''),
        NULLIF(btrim(COALESCE(p_phone, '')), ''), NULLIF(btrim(COALESCE(p_email, '')), ''),
        COALESCE(p_contact_phone_visible, FALSE), COALESCE(p_contact_email_visible, FALSE)
    ) RETURNING id INTO v_id;

    FOR v_item IN SELECT value FROM jsonb_array_elements(COALESCE(p_media, '[]'::jsonb)) LOOP
        IF COALESCE(v_item ->> 'url', '') !~* '^https?://[^\s]+$' THEN
            RAISE EXCEPTION 'Invalid media URL' USING ERRCODE = '22023';
        END IF;
        IF COALESCE(v_item ->> 'media_type', 'image') NOT IN ('image', 'video') THEN
            RAISE EXCEPTION 'Invalid media type' USING ERRCODE = '22023';
        END IF;
        IF v_item ->> 'storage_path' IS NOT NULL
           AND ((v_item ->> 'storage_path') NOT LIKE v_uid::TEXT || '/%'
                OR position('..' IN (v_item ->> 'storage_path')) > 0) THEN
            RAISE EXCEPTION 'Media path is not owned by the seller' USING ERRCODE = '42501';
        END IF;
        INSERT INTO chatty.marketplace_media (listing_id, media_type, storage_path, url, position)
        VALUES (
            v_id,
            COALESCE(v_item ->> 'media_type', 'image'),
            NULLIF(v_item ->> 'storage_path', ''),
            v_item ->> 'url',
            v_index
        );
        v_index := v_index + 1;
    END LOOP;
    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_marketplace_listing(TEXT, TEXT, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_marketplace_listing(TEXT, TEXT, TEXT, NUMERIC, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, BOOLEAN, JSONB)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.increment_marketplace_views(p_listing_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE chatty.marketplace_listings
       SET views_count = views_count + 1
     WHERE id = p_listing_id
       AND is_hidden = FALSE
       AND seller_id IS DISTINCT FROM auth.uid()
     RETURNING views_count INTO v_count;
    IF v_count IS NULL THEN
        SELECT views_count INTO v_count FROM chatty.marketplace_listings WHERE id = p_listing_id;
    END IF;
    RETURN COALESCE(v_count, 0);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.increment_marketplace_views(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.increment_marketplace_views(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_marketplace_listings(
    p_query TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_country TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_limit INTEGER DEFAULT 24,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    seller_id UUID,
    seller_username VARCHAR(30),
    seller_display_name VARCHAR(50),
    seller_avatar_url TEXT,
    seller_verified BOOLEAN,
    title VARCHAR(150),
    description TEXT,
    category VARCHAR(60),
    price NUMERIC,
    currency VARCHAR(3),
    country VARCHAR(80),
    address VARCHAR(200),
    phone VARCHAR(30),
    email TEXT,
    contact_phone_visible BOOLEAN,
    contact_email_visible BOOLEAN,
    status TEXT,
    views_count INTEGER,
    cover_url TEXT,
    media_count INTEGER,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    total_count BIGINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH filtered AS (
        SELECT l.*,
               COUNT(*) OVER() AS total_count
        FROM chatty.marketplace_listings l
        JOIN chatty.profiles p ON p.id = l.seller_id
        WHERE l.is_hidden = FALSE
          AND NOT chatty.is_blocked_between(auth.uid(), l.seller_id)
          AND NOT chatty.is_user_hidden(auth.uid(), l.seller_id)
          AND (p_status IS NULL OR p_status = '' OR l.status = p_status)
          AND (p_category IS NULL OR btrim(p_category) = '' OR l.category = p_category)
          AND (p_country IS NULL OR btrim(p_country) = '' OR l.country = p_country)
          AND (
              p_query IS NULL OR btrim(p_query) = ''
              OR l.title ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
              OR l.description ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
          )
    )
    SELECT f.id, f.seller_id, p.username, p.display_name, p.avatar_url, p.verified,
           f.title, f.description, f.category, f.price, f.currency, f.country, f.address,
           CASE WHEN f.contact_phone_visible OR f.seller_id = auth.uid() THEN f.phone END,
           CASE WHEN f.contact_email_visible OR f.seller_id = auth.uid() THEN f.email END,
           f.contact_phone_visible, f.contact_email_visible, f.status, f.views_count,
           (SELECT m.url FROM chatty.marketplace_media m WHERE m.listing_id = f.id ORDER BY m.position, m.created_at LIMIT 1),
           (SELECT COUNT(*) FROM chatty.marketplace_media m WHERE m.listing_id = f.id),
           f.created_at, f.updated_at, f.total_count
    FROM filtered f
    JOIN chatty.profiles p ON p.id = f.seller_id
    ORDER BY f.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 24), 1), 60)
    OFFSET GREATEST(COALESCE(p_offset, 0), 0);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_marketplace_listings(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_marketplace_listings(TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER)
    TO postgres, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Jobs / Employment
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.jobs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    employer_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    title VARCHAR(150) NOT NULL CHECK (char_length(btrim(title)) BETWEEN 1 AND 150),
    company_name VARCHAR(150) NOT NULL CHECK (char_length(btrim(company_name)) BETWEEN 1 AND 150),
    description TEXT NOT NULL CHECK (char_length(description) <= 8000),
    category VARCHAR(60) NOT NULL CHECK (char_length(btrim(category)) BETWEEN 1 AND 60),
    country VARCHAR(80),
    city VARCHAR(100),
    employment_type TEXT NOT NULL DEFAULT 'full_time' CHECK (employment_type IN (
        'full_time', 'part_time', 'contract', 'temporary', 'internship', 'volunteer', 'other'
    )),
    salary_min NUMERIC(12, 2) CHECK (salary_min IS NULL OR salary_min >= 0),
    salary_max NUMERIC(12, 2) CHECK (salary_max IS NULL OR salary_max >= 0),
    currency VARCHAR(3) DEFAULT 'USD' CHECK (currency IS NULL OR currency ~ '^[A-Z]{3}$'),
    requirements TEXT,
    contact_email TEXT CHECK (contact_email IS NULL OR contact_email = '' OR contact_email ~* '^[^\s@]+@[^\s@]+\.[^\s@]+$'),
    contact_phone VARCHAR(30),
    apply_url TEXT CHECK (apply_url IS NULL OR apply_url = '' OR apply_url ~* '^https?://[^\s]+$'),
    application_instructions TEXT,
    allow_chatty_apply BOOLEAN NOT NULL DEFAULT TRUE,
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed', 'filled', 'expired')),
    is_hidden BOOLEAN NOT NULL DEFAULT FALSE,
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (salary_min IS NULL OR salary_max IS NULL OR salary_max >= salary_min)
);
CREATE INDEX IF NOT EXISTS jobs_status_created_idx ON chatty.jobs (status, created_at DESC) WHERE is_hidden = FALSE;
CREATE INDEX IF NOT EXISTS jobs_employer_idx ON chatty.jobs (employer_id);
CREATE INDEX IF NOT EXISTS jobs_filters_idx ON chatty.jobs (country, category, employment_type);

CREATE TABLE IF NOT EXISTS chatty.job_applications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    job_id UUID NOT NULL REFERENCES chatty.jobs(id) ON DELETE CASCADE,
    applicant_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    cover_letter TEXT CHECK (cover_letter IS NULL OR char_length(cover_letter) <= 5000),
    resume_url TEXT CHECK (resume_url IS NULL OR resume_url = '' OR resume_url ~* '^https?://[^\s]+$'),
    status TEXT NOT NULL DEFAULT 'submitted' CHECK (status IN (
        'submitted', 'reviewed', 'shortlisted', 'rejected', 'hired', 'withdrawn'
    )),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (job_id, applicant_id)
);
CREATE INDEX IF NOT EXISTS job_applications_job_idx ON chatty.job_applications (job_id, created_at DESC);
CREATE INDEX IF NOT EXISTS job_applications_applicant_idx ON chatty.job_applications (applicant_id, created_at DESC);

CREATE OR REPLACE FUNCTION chatty.protect_job_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR chatty.is_moderator(auth.uid()) THEN
        RETURN NEW;
    END IF;
    NEW.id := OLD.id;
    NEW.employer_id := OLD.employer_id;
    NEW.is_hidden := OLD.is_hidden;
    NEW.created_at := OLD.created_at;
    IF NEW.status NOT IN ('open', 'closed', 'filled') THEN
        NEW.status := OLD.status;
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_job_columns() FROM PUBLIC;
DROP TRIGGER IF EXISTS trg_protect_job_columns ON chatty.jobs;
CREATE TRIGGER trg_protect_job_columns
    BEFORE UPDATE ON chatty.jobs
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_job_columns();
DROP TRIGGER IF EXISTS set_jobs_updated_at ON chatty.jobs;
CREATE TRIGGER set_jobs_updated_at
    BEFORE UPDATE ON chatty.jobs
    FOR EACH ROW EXECUTE FUNCTION chatty.set_updated_at();
DROP TRIGGER IF EXISTS set_job_applications_updated_at ON chatty.job_applications;
CREATE TRIGGER set_job_applications_updated_at
    BEFORE UPDATE ON chatty.job_applications
    FOR EACH ROW EXECUTE FUNCTION chatty.set_updated_at();

ALTER TABLE chatty.jobs ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.job_applications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Jobs are publicly readable unless hidden" ON chatty.jobs;
CREATE POLICY "Jobs are publicly readable unless hidden"
    ON chatty.jobs FOR SELECT
    USING (
        (is_hidden = FALSE OR employer_id = auth.uid() OR chatty.is_moderator(auth.uid()))
        AND NOT chatty.is_blocked_between(auth.uid(), employer_id)
    );
DROP POLICY IF EXISTS "Employers create their own jobs" ON chatty.jobs;
CREATE POLICY "Employers create their own jobs"
    ON chatty.jobs FOR INSERT
    TO authenticated
    WITH CHECK (employer_id = auth.uid() AND NOT chatty.is_account_blocked(auth.uid()));
DROP POLICY IF EXISTS "Employers update their own jobs" ON chatty.jobs;
CREATE POLICY "Employers update their own jobs"
    ON chatty.jobs FOR UPDATE
    TO authenticated
    USING (employer_id = auth.uid())
    WITH CHECK (employer_id = auth.uid());
DROP POLICY IF EXISTS "Employers delete their own jobs" ON chatty.jobs;
CREATE POLICY "Employers delete their own jobs"
    ON chatty.jobs FOR DELETE
    TO authenticated
    USING (employer_id = auth.uid() OR chatty.is_moderator(auth.uid()));

DROP POLICY IF EXISTS "Applicants and employers view job applications" ON chatty.job_applications;
CREATE POLICY "Applicants and employers view job applications"
    ON chatty.job_applications FOR SELECT
    TO authenticated
    USING (
        applicant_id = auth.uid()
        OR EXISTS (SELECT 1 FROM chatty.jobs j WHERE j.id = job_id AND j.employer_id = auth.uid())
        OR chatty.is_moderator(auth.uid())
    );
DROP POLICY IF EXISTS "Users apply to jobs as themselves" ON chatty.job_applications;
CREATE POLICY "Users apply to jobs as themselves"
    ON chatty.job_applications FOR INSERT
    TO authenticated
    WITH CHECK (applicant_id = auth.uid());
DROP POLICY IF EXISTS "Applicants withdraw and employers update applications" ON chatty.job_applications;
CREATE POLICY "Applicants withdraw and employers update applications"
    ON chatty.job_applications FOR UPDATE
    TO authenticated
    USING (
        applicant_id = auth.uid()
        OR EXISTS (SELECT 1 FROM chatty.jobs j WHERE j.id = job_id AND j.employer_id = auth.uid())
    )
    WITH CHECK (
        applicant_id = auth.uid()
        OR EXISTS (SELECT 1 FROM chatty.jobs j WHERE j.id = job_id AND j.employer_id = auth.uid())
    );

REVOKE ALL ON chatty.jobs, chatty.job_applications FROM anon, authenticated;
GRANT SELECT ON chatty.jobs TO anon, authenticated, service_role;
GRANT INSERT, UPDATE, DELETE ON chatty.jobs TO authenticated, service_role;
GRANT SELECT, UPDATE ON chatty.job_applications TO authenticated, service_role;
GRANT INSERT (job_id, applicant_id, cover_letter, resume_url) ON chatty.job_applications TO authenticated;
GRANT ALL ON chatty.jobs, chatty.job_applications TO service_role;

CREATE OR REPLACE FUNCTION chatty.apply_to_job(
    p_job_id UUID,
    p_cover_letter TEXT DEFAULT NULL,
    p_resume_url TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_job chatty.jobs%ROWTYPE;
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_job FROM chatty.jobs WHERE id = p_job_id FOR UPDATE;
    IF NOT FOUND OR v_job.is_hidden THEN
        RAISE EXCEPTION 'Job not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_job.employer_id = v_uid THEN
        RAISE EXCEPTION 'You cannot apply to your own job' USING ERRCODE = '22023';
    END IF;
    IF v_job.status <> 'open' OR (v_job.expires_at IS NOT NULL AND v_job.expires_at <= NOW()) THEN
        RAISE EXCEPTION 'This job is no longer accepting applications' USING ERRCODE = '22023';
    END IF;
    IF NOT v_job.allow_chatty_apply THEN
        RAISE EXCEPTION 'This employer does not accept applications through Chatty' USING ERRCODE = '22023';
    END IF;
    IF chatty.is_blocked_between(v_uid, v_job.employer_id) THEN
        RAISE EXCEPTION 'Interaction is not permitted' USING ERRCODE = '42501';
    END IF;
    IF p_cover_letter IS NOT NULL AND char_length(p_cover_letter) > 5000 THEN
        RAISE EXCEPTION 'Cover letter is too long' USING ERRCODE = '22023';
    END IF;
    IF p_resume_url IS NOT NULL AND btrim(p_resume_url) <> '' AND p_resume_url !~* '^https?://[^\s]+$' THEN
        RAISE EXCEPTION 'Invalid resume URL' USING ERRCODE = '22023';
    END IF;
    IF EXISTS (SELECT 1 FROM chatty.job_applications WHERE job_id = p_job_id AND applicant_id = v_uid) THEN
        RAISE EXCEPTION 'You have already applied to this job' USING ERRCODE = '23505';
    END IF;

    INSERT INTO chatty.job_applications (job_id, applicant_id, cover_letter, resume_url)
    VALUES (p_job_id, v_uid, NULLIF(btrim(COALESCE(p_cover_letter, '')), ''), NULLIF(btrim(COALESCE(p_resume_url, '')), ''))
    RETURNING id INTO v_id;

    PERFORM chatty.push_notification(
        v_job.employer_id, v_uid, 'job_application', 'jobs', 'job_application', v_id,
        jsonb_build_object('job_id', v_job.id, 'job_title', v_job.title),
        'job_application:' || v_id::TEXT
    );
    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.apply_to_job(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.apply_to_job(UUID, TEXT, TEXT) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.update_job_application_status(
    p_application_id UUID,
    p_status TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_app chatty.job_applications%ROWTYPE;
    v_job chatty.jobs%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_status NOT IN ('reviewed', 'shortlisted', 'rejected', 'hired') THEN
        RAISE EXCEPTION 'Invalid application status' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_app FROM chatty.job_applications WHERE id = p_application_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Application not found' USING ERRCODE = 'P0002';
    END IF;
    SELECT * INTO v_job FROM chatty.jobs WHERE id = v_app.job_id;
    IF v_job.employer_id <> v_uid THEN
        RAISE EXCEPTION 'Only the employer can update application status' USING ERRCODE = '42501';
    END IF;
    IF v_app.status = 'withdrawn' THEN
        RAISE EXCEPTION 'The applicant withdrew this application' USING ERRCODE = '22023';
    END IF;
    UPDATE chatty.job_applications SET status = p_status WHERE id = p_application_id;
    PERFORM chatty.push_notification(
        v_app.applicant_id, v_uid, 'job_application_status', 'jobs', 'job_application', p_application_id,
        jsonb_build_object('job_id', v_job.id, 'job_title', v_job.title, 'status', p_status),
        'job_application_status:' || p_application_id::TEXT || ':' || p_status || ':' || extract(epoch FROM NOW())::TEXT
    );
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.update_job_application_status(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.update_job_application_status(UUID, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.withdraw_job_application(p_application_id UUID)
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
    UPDATE chatty.job_applications
       SET status = 'withdrawn'
     WHERE id = p_application_id AND applicant_id = v_uid
       AND status IN ('submitted', 'reviewed', 'shortlisted');
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.withdraw_job_application(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.withdraw_job_application(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_job_applications(p_job_id UUID)
RETURNS TABLE (
    id UUID,
    job_id UUID,
    applicant_id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT,
    cover_letter TEXT,
    resume_url TEXT,
    status TEXT,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT a.id, a.job_id, a.applicant_id, p.username, p.display_name, p.avatar_url,
           a.cover_letter, a.resume_url, a.status, a.created_at, a.updated_at
    FROM chatty.job_applications a
    JOIN chatty.profiles p ON p.id = a.applicant_id
    WHERE a.job_id = p_job_id
      AND EXISTS (SELECT 1 FROM chatty.jobs j WHERE j.id = p_job_id AND j.employer_id = auth.uid())
    ORDER BY a.created_at DESC
    LIMIT 200;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_job_applications(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_job_applications(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_jobs(
    p_query TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_country TEXT DEFAULT NULL,
    p_employment_type TEXT DEFAULT NULL,
    p_status TEXT DEFAULT NULL,
    p_limit INTEGER DEFAULT 24,
    p_offset INTEGER DEFAULT 0
)
RETURNS TABLE (
    id UUID,
    employer_id UUID,
    employer_username VARCHAR(30),
    employer_display_name VARCHAR(50),
    employer_avatar_url TEXT,
    employer_verified BOOLEAN,
    title VARCHAR(150),
    company_name VARCHAR(150),
    description TEXT,
    category VARCHAR(60),
    country VARCHAR(80),
    city VARCHAR(100),
    employment_type TEXT,
    salary_min NUMERIC,
    salary_max NUMERIC,
    currency VARCHAR(3),
    requirements TEXT,
    contact_email TEXT,
    contact_phone VARCHAR(30),
    apply_url TEXT,
    application_instructions TEXT,
    allow_chatty_apply BOOLEAN,
    status TEXT,
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    my_application_id UUID,
    my_application_status TEXT,
    total_count BIGINT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH filtered AS (
        SELECT j.*, COUNT(*) OVER() AS total_count,
               CASE WHEN j.status = 'open' AND j.expires_at IS NOT NULL AND j.expires_at <= NOW()
                    THEN 'expired' ELSE j.status END AS effective_status
        FROM chatty.jobs j
        JOIN chatty.profiles p ON p.id = j.employer_id
        WHERE j.is_hidden = FALSE
          AND NOT chatty.is_blocked_between(auth.uid(), j.employer_id)
          AND NOT chatty.is_user_hidden(auth.uid(), j.employer_id)
          AND (p_category IS NULL OR btrim(p_category) = '' OR j.category = p_category)
          AND (p_country IS NULL OR btrim(p_country) = '' OR j.country = p_country)
          AND (p_employment_type IS NULL OR btrim(p_employment_type) = '' OR j.employment_type = p_employment_type)
          AND (
              p_status IS NULL OR btrim(p_status) = ''
              OR (CASE WHEN j.status = 'open' AND j.expires_at IS NOT NULL AND j.expires_at <= NOW()
                       THEN 'expired' ELSE j.status END) = p_status
          )
          AND (
              p_query IS NULL OR btrim(p_query) = ''
              OR j.title ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
              OR j.company_name ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
              OR j.description ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
          )
    )
    SELECT f.id, f.employer_id, p.username, p.display_name, p.avatar_url, p.verified,
           f.title, f.company_name, f.description, f.category, f.country, f.city,
           f.employment_type, f.salary_min, f.salary_max, f.currency, f.requirements,
           f.contact_email, f.contact_phone, f.apply_url, f.application_instructions,
           f.allow_chatty_apply, f.effective_status, f.expires_at, f.created_at, f.updated_at,
           a.id, a.status, f.total_count
    FROM filtered f
    JOIN chatty.profiles p ON p.id = f.employer_id
    LEFT JOIN chatty.job_applications a ON a.job_id = f.id AND a.applicant_id = auth.uid()
    ORDER BY f.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 24), 1), 60)
    OFFSET GREATEST(COALESCE(p_offset, 0), 0);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_jobs(TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_jobs(TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER)
    TO postgres, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Reporting expansion
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.pages ADD COLUMN IF NOT EXISTS is_hidden BOOLEAN NOT NULL DEFAULT FALSE;

DO $$
DECLARE
    v_con RECORD;
BEGIN
    FOR v_con IN
        SELECT conname FROM pg_constraint
        WHERE conrelid = 'chatty.reports'::regclass AND contype = 'c'
          AND (pg_get_constraintdef(oid) ILIKE '%target_type%'
               OR pg_get_constraintdef(oid) ILIKE '%reason%'
               OR pg_get_constraintdef(oid) ILIKE '%status%')
    LOOP
        EXECUTE format('ALTER TABLE chatty.reports DROP CONSTRAINT %I', v_con.conname);
    END LOOP;
END $$;

ALTER TABLE chatty.reports ADD CONSTRAINT reports_target_type_check CHECK (target_type IN (
    'post', 'comment', 'user', 'message', 'story', 'community',
    'page', 'short', 'marketplace_listing', 'job'
));
ALTER TABLE chatty.reports ADD CONSTRAINT reports_reason_check CHECK (reason IN (
    'spam', 'harassment', 'hate', 'violence', 'sexual', 'self_harm',
    'misinformation', 'impersonation', 'other',
    'fake_account', 'inappropriate_content', 'threats', 'scam', 'fraud', 'ip_violation'
));
ALTER TABLE chatty.reports ADD CONSTRAINT reports_status_check CHECK (status IN (
    'open', 'pending', 'under_review', 'resolved', 'rejected', 'dismissed'
));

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
    v_owner UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_target_type NOT IN (
        'post', 'comment', 'user', 'message', 'story', 'community',
        'page', 'short', 'marketplace_listing', 'job'
    ) THEN
        RAISE EXCEPTION 'Invalid report target type' USING ERRCODE = '22023';
    END IF;
    IF p_reason NOT IN (
        'spam', 'harassment', 'hate', 'violence', 'sexual', 'self_harm',
        'misinformation', 'impersonation', 'other',
        'fake_account', 'inappropriate_content', 'threats', 'scam', 'fraud', 'ip_violation'
    ) THEN
        RAISE EXCEPTION 'Invalid report reason' USING ERRCODE = '22023';
    END IF;
    IF p_details IS NOT NULL AND char_length(p_details) > 1000 THEN
        RAISE EXCEPTION 'Report details are too long' USING ERRCODE = '22023';
    END IF;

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
    ELSIF p_target_type = 'page' THEN
        IF NOT chatty.can_view_page(p_target_id, v_uid) THEN
            RAISE EXCEPTION 'Page not found' USING ERRCODE = 'P0002';
        END IF;
        SELECT pg.owner_id INTO v_author FROM chatty.pages pg WHERE pg.id = p_target_id;
    ELSIF p_target_type = 'short' THEN
        IF NOT chatty.can_view_short(p_target_id, v_uid) THEN
            RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002';
        END IF;
        SELECT s.author_id INTO v_author FROM chatty.shorts s WHERE s.id = p_target_id;
    ELSIF p_target_type = 'marketplace_listing' THEN
        SELECT l.seller_id INTO v_author FROM chatty.marketplace_listings l
        WHERE l.id = p_target_id AND l.is_hidden = FALSE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Listing not found' USING ERRCODE = 'P0002';
        END IF;
    ELSIF p_target_type = 'job' THEN
        SELECT j.employer_id INTO v_author FROM chatty.jobs j
        WHERE j.id = p_target_id AND j.is_hidden = FALSE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Job not found' USING ERRCODE = 'P0002';
        END IF;
    END IF;

    IF v_author = v_uid AND p_target_type IN ('user', 'marketplace_listing', 'job') THEN
        RAISE EXCEPTION 'You cannot report your own content' USING ERRCODE = '22023';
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

    -- Notify the platform owner(s) / administrators of the new report.
    FOR v_owner IN
        SELECT owner_id FROM chatty.platform_owner
        UNION
        SELECT user_id FROM chatty.user_roles WHERE role = 'admin'
    LOOP
        INSERT INTO chatty.notifications (
            user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
        ) VALUES (
            v_owner, v_uid, 'report_alert', 'moderation', 'report', v_id,
            jsonb_build_object('target_type', p_target_type, 'reason', p_reason),
            'report_alert:' || v_id::TEXT || ':' || v_owner::TEXT
        )
        ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;
    END LOOP;

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.report_content(TEXT, UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.report_content(TEXT, UUID, TEXT, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.moderate_update_report_status(
    p_report_id UUID,
    p_status TEXT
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
    IF p_status NOT IN ('open', 'pending', 'under_review', 'rejected') THEN
        RAISE EXCEPTION 'Invalid report status' USING ERRCODE = '22023';
    END IF;
    UPDATE chatty.reports
       SET status = p_status,
           resolved_by = CASE WHEN p_status = 'rejected' THEN v_uid ELSE resolved_by END,
           resolved_at = CASE WHEN p_status = 'rejected' THEN NOW() ELSE resolved_at END
     WHERE id = p_report_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Report not found' USING ERRCODE = 'P0002';
    END IF;
    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'report_status', 'report', p_report_id, NULL, jsonb_build_object('status', p_status));
    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'moderation.update_report_status', 'report', p_report_id, jsonb_build_object('status', p_status));
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.moderate_update_report_status(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.moderate_update_report_status(UUID, TEXT)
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
        r.id, r.reporter_id, rp.username, r.target_type, r.target_id, r.reason,
        r.details, r.status, r.resolution, r.created_at, r.resolved_at,
        CASE r.target_type
            WHEN 'post' THEN (SELECT p.author_id FROM chatty.posts p WHERE p.id = r.target_id)
            WHEN 'comment' THEN (SELECT c.author_id FROM chatty.comments c WHERE c.id = r.target_id)
            WHEN 'story' THEN (SELECT s.author_id FROM chatty.stories s WHERE s.id = r.target_id)
            WHEN 'message' THEN (SELECT m.sender_id FROM chatty.messages m WHERE m.id = r.target_id)
            WHEN 'community' THEN (SELECT c.owner_id FROM chatty.communities c WHERE c.id = r.target_id)
            WHEN 'page' THEN (SELECT pg.owner_id FROM chatty.pages pg WHERE pg.id = r.target_id)
            WHEN 'short' THEN (SELECT s.author_id FROM chatty.shorts s WHERE s.id = r.target_id)
            WHEN 'marketplace_listing' THEN (SELECT l.seller_id FROM chatty.marketplace_listings l WHERE l.id = r.target_id)
            WHEN 'job' THEN (SELECT j.employer_id FROM chatty.jobs j WHERE j.id = r.target_id)
            WHEN 'user' THEN r.target_id
        END AS target_author_id,
        CASE r.target_type
            WHEN 'post' THEN (SELECT p.username FROM chatty.posts po JOIN chatty.profiles p ON p.id = po.author_id WHERE po.id = r.target_id)
            WHEN 'comment' THEN (SELECT p.username FROM chatty.comments co JOIN chatty.profiles p ON p.id = co.author_id WHERE co.id = r.target_id)
            WHEN 'story' THEN (SELECT p.username FROM chatty.stories st JOIN chatty.profiles p ON p.id = st.author_id WHERE st.id = r.target_id)
            WHEN 'message' THEN (SELECT p.username FROM chatty.messages me JOIN chatty.profiles p ON p.id = me.sender_id WHERE me.id = r.target_id)
            WHEN 'community' THEN (SELECT p.username FROM chatty.communities cm JOIN chatty.profiles p ON p.id = cm.owner_id WHERE cm.id = r.target_id)
            WHEN 'page' THEN (SELECT p.username FROM chatty.pages pg JOIN chatty.profiles p ON p.id = pg.owner_id WHERE pg.id = r.target_id)
            WHEN 'short' THEN (SELECT p.username FROM chatty.shorts s JOIN chatty.profiles p ON p.id = s.author_id WHERE s.id = r.target_id)
            WHEN 'marketplace_listing' THEN (SELECT p.username FROM chatty.marketplace_listings l JOIN chatty.profiles p ON p.id = l.seller_id WHERE l.id = r.target_id)
            WHEN 'job' THEN (SELECT p.username FROM chatty.jobs j JOIN chatty.profiles p ON p.id = j.employer_id WHERE j.id = r.target_id)
            WHEN 'user' THEN (SELECT p.username FROM chatty.profiles p WHERE p.id = r.target_id)
        END AS target_author_username,
        CASE r.target_type
            WHEN 'post' THEN (SELECT left(po.content, 200) FROM chatty.posts po WHERE po.id = r.target_id)
            WHEN 'comment' THEN (SELECT left(co.content, 200) FROM chatty.comments co WHERE co.id = r.target_id)
            WHEN 'story' THEN (SELECT COALESCE(st.caption, st.url) FROM chatty.stories st WHERE st.id = r.target_id)
            WHEN 'message' THEN (SELECT COALESCE(NULLIF(left(me.content, 200), ''), me.attachment_name, 'Attachment') FROM chatty.messages me WHERE me.id = r.target_id)
            WHEN 'community' THEN (SELECT cm.name || ' (/' || cm.slug || ')' FROM chatty.communities cm WHERE cm.id = r.target_id)
            WHEN 'page' THEN (SELECT pg.name || ' (@' || pg.username || ')' FROM chatty.pages pg WHERE pg.id = r.target_id)
            WHEN 'short' THEN (SELECT COALESCE(s.caption, s.video_url) FROM chatty.shorts s WHERE s.id = r.target_id)
            WHEN 'marketplace_listing' THEN (SELECT l.title FROM chatty.marketplace_listings l WHERE l.id = r.target_id)
            WHEN 'job' THEN (SELECT j.title || ' @ ' || j.company_name FROM chatty.jobs j WHERE j.id = r.target_id)
            WHEN 'user' THEN (SELECT p.username::TEXT FROM chatty.profiles p WHERE p.id = r.target_id)
        END AS target_preview
    FROM chatty.reports r
    JOIN chatty.profiles rp ON rp.id = r.reporter_id
    WHERE chatty.is_moderator(auth.uid())
      AND (
          p_status IS NULL OR p_status = ''
          OR (p_status IN ('open', 'pending') AND r.status IN ('open', 'pending'))
          OR r.status = p_status
      )
    ORDER BY r.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_moderation_reports(TEXT, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_moderation_reports(TEXT, INTEGER)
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
    ELSIF p_target_type = 'comment' THEN
        UPDATE chatty.comments SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
    ELSIF p_target_type = 'story' THEN
        UPDATE chatty.stories SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
    ELSIF p_target_type = 'message' THEN
        UPDATE chatty.messages SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
    ELSIF p_target_type = 'page' THEN
        UPDATE chatty.pages SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
    ELSIF p_target_type = 'community' THEN
        UPDATE chatty.communities SET is_private = COALESCE(p_hidden, FALSE) WHERE id = p_target_id;
    ELSIF p_target_type = 'short' THEN
        UPDATE chatty.shorts SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
    ELSIF p_target_type = 'marketplace_listing' THEN
        UPDATE chatty.marketplace_listings SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
    ELSIF p_target_type = 'job' THEN
        UPDATE chatty.jobs SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_target_id;
    ELSE
        RAISE EXCEPTION 'Unsupported moderation target type' USING ERRCODE = '22023';
    END IF;
    GET DIAGNOSTICS v_updated = ROW_COUNT;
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
    IF v_report.status NOT IN ('open', 'pending', 'under_review') THEN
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
        ELSIF v_report.target_type = 'short' THEN
            UPDATE chatty.shorts SET is_hidden = TRUE WHERE id = v_report.target_id;
            SELECT author_id INTO v_author FROM chatty.shorts WHERE id = v_report.target_id;
            v_action := 'hide_content';
        ELSIF v_report.target_type = 'marketplace_listing' THEN
            UPDATE chatty.marketplace_listings SET is_hidden = TRUE WHERE id = v_report.target_id;
            SELECT seller_id INTO v_author FROM chatty.marketplace_listings WHERE id = v_report.target_id;
            v_action := 'hide_content';
        ELSIF v_report.target_type = 'job' THEN
            UPDATE chatty.jobs SET is_hidden = TRUE WHERE id = v_report.target_id;
            SELECT employer_id INTO v_author FROM chatty.jobs WHERE id = v_report.target_id;
            v_action := 'hide_content';
        ELSIF v_report.target_type = 'page' THEN
            UPDATE chatty.pages SET is_hidden = TRUE WHERE id = v_report.target_id;
            SELECT owner_id INTO v_author FROM chatty.pages WHERE id = v_report.target_id;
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
        ELSIF v_report.target_type = 'short' THEN
            SELECT author_id INTO v_author FROM chatty.shorts WHERE id = v_report.target_id;
        ELSIF v_report.target_type = 'marketplace_listing' THEN
            SELECT seller_id INTO v_author FROM chatty.marketplace_listings WHERE id = v_report.target_id;
        ELSIF v_report.target_type = 'job' THEN
            SELECT employer_id INTO v_author FROM chatty.jobs WHERE id = v_report.target_id;
        ELSIF v_report.target_type = 'page' THEN
            SELECT owner_id INTO v_author FROM chatty.pages WHERE id = v_report.target_id;
        ELSIF v_report.target_type = 'community' THEN
            SELECT owner_id INTO v_author FROM chatty.communities WHERE id = v_report.target_id;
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

    INSERT INTO chatty.notifications (
        user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
    ) VALUES (
        v_report.reporter_id, v_uid, 'moderation', 'system', 'report', p_report_id,
        jsonb_build_object('resolution', p_resolution),
        'moderation:report:' || p_report_id::TEXT
    )
    ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO UPDATE
        SET data = EXCLUDED.data, is_read = FALSE, created_at = NOW();

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.moderate_resolve_report(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.moderate_resolve_report(UUID, TEXT, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Platform owner overview (extended admin statistics)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.admin_platform_overview()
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
        'pages_total', (SELECT COUNT(*) FROM chatty.pages),
        'groups_total', (SELECT COUNT(*) FROM chatty.communities),
        'communities_total', (SELECT COUNT(*) FROM chatty.communities),
        'stories_active', (SELECT COUNT(*) FROM chatty.stories WHERE expires_at > NOW() AND NOT is_hidden),
        'shorts_total', (SELECT COUNT(*) FROM chatty.shorts),
        'shorts_hidden', (SELECT COUNT(*) FROM chatty.shorts WHERE is_hidden),
        'messages_total', (SELECT COUNT(*) FROM chatty.messages),
        'reports_open', (SELECT COUNT(*) FROM chatty.reports WHERE status IN ('open', 'pending', 'under_review')),
        'reports_pending', (SELECT COUNT(*) FROM chatty.reports WHERE status IN ('open', 'pending')),
        'reports_under_review', (SELECT COUNT(*) FROM chatty.reports WHERE status = 'under_review'),
        'reports_total', (SELECT COUNT(*) FROM chatty.reports),
        'verification_pending', (SELECT COUNT(*) FROM chatty.verification_requests WHERE status = 'pending'),
        'verification_total', (SELECT COUNT(*) FROM chatty.verification_requests),
        'marketplace_listings_total', (SELECT COUNT(*) FROM chatty.marketplace_listings),
        'marketplace_listings_active', (SELECT COUNT(*) FROM chatty.marketplace_listings WHERE status = 'available' AND NOT is_hidden),
        'jobs_total', (SELECT COUNT(*) FROM chatty.jobs),
        'jobs_active', (SELECT COUNT(*) FROM chatty.jobs WHERE status = 'open' AND NOT is_hidden
                        AND (expires_at IS NULL OR expires_at > NOW())),
        'job_applications_total', (SELECT COUNT(*) FROM chatty.job_applications),
        'roles', COALESCE((SELECT jsonb_object_agg(role, cnt) FROM (
            SELECT role, COUNT(*) AS cnt FROM chatty.user_roles GROUP BY role
        ) s), '{}'::jsonb),
        'recent_activity', COALESCE((
            SELECT jsonb_agg(row_to_json(x)) FROM (
                SELECT a.id, a.actor_id, p.username AS actor_username, a.action,
                       a.entity_type, a.entity_id, a.metadata, a.created_at
                FROM chatty.audit_logs a
                LEFT JOIN chatty.profiles p ON p.id = a.actor_id
                ORDER BY a.created_at DESC
                LIMIT 10
            ) x
        ), '[]'::jsonb),
        'generated_at', NOW()
    ) INTO v_result;
    RETURN v_result;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_platform_overview() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_platform_overview()
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. Storage buckets and policies for new media
-- ----------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
    ('shorts', 'shorts', TRUE, 104857600, ARRAY['video/mp4', 'video/webm', 'video/quicktime']),
    ('marketplace-media', 'marketplace-media', TRUE, 26214400, ARRAY[
        'image/jpeg', 'image/png', 'image/webp', 'image/gif',
        'video/mp4', 'video/webm', 'video/quicktime'
    ])
ON CONFLICT (id) DO UPDATE
    SET public = EXCLUDED.public,
        file_size_limit = EXCLUDED.file_size_limit,
        allowed_mime_types = EXCLUDED.allowed_mime_types;

DROP POLICY IF EXISTS "Public read access for shorts and marketplace media" ON storage.objects;
CREATE POLICY "Public read access for shorts and marketplace media"
    ON storage.objects FOR SELECT
    USING (bucket_id IN ('shorts', 'marketplace-media'));

DROP POLICY IF EXISTS "Users upload own shorts and marketplace media" ON storage.objects;
CREATE POLICY "Users upload own shorts and marketplace media"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (
        bucket_id IN ('shorts', 'marketplace-media')
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
        AND position('..' IN name) = 0
    );

DROP POLICY IF EXISTS "Users update own shorts and marketplace media" ON storage.objects;
CREATE POLICY "Users update own shorts and marketplace media"
    ON storage.objects FOR UPDATE
    TO authenticated
    USING (
        bucket_id IN ('shorts', 'marketplace-media')
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    )
    WITH CHECK (
        bucket_id IN ('shorts', 'marketplace-media')
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    );

DROP POLICY IF EXISTS "Users delete own shorts and marketplace media" ON storage.objects;
CREATE POLICY "Users delete own shorts and marketplace media"
    ON storage.objects FOR DELETE
    TO authenticated
    USING (
        bucket_id IN ('shorts', 'marketplace-media')
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    );

-- Realtime for new content tables (guarded).
DO $$
DECLARE
    v_table TEXT;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        FOREACH v_table IN ARRAY ARRAY['shorts', 'short_comments', 'marketplace_listings', 'jobs', 'job_applications', 'reports']
        LOOP
            IF NOT EXISTS (
                SELECT 1 FROM pg_publication_tables
                WHERE pubname = 'supabase_realtime' AND schemaname = 'chatty' AND tablename = v_table
            ) THEN
                EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE chatty.%I', v_table);
            END IF;
        END LOOP;
    END IF;
END $$;
