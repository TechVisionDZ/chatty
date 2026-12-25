-- ============================================================================
-- Migration: 20260301000009_posts_social_content.sql
-- Description: Publishing and engagement: posts (visibility, media, polls,
--              link previews, locations, reposts, quotes), post_media,
--              post_likes, comments, comment_likes, bookmarks/collections,
--              hashtags, mentions and poll voting. All writes are validated
--              through RPCs / RLS and counters are maintained atomically.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Extend posts
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.posts
    ADD COLUMN IF NOT EXISTS visibility TEXT NOT NULL DEFAULT 'public',
    ADD COLUMN IF NOT EXISTS community_id UUID REFERENCES chatty.communities(id) ON DELETE CASCADE,
    ADD COLUMN IF NOT EXISTS repost_of UUID REFERENCES chatty.posts(id) ON DELETE CASCADE,
    ADD COLUMN IF NOT EXISTS quoted_post_id UUID REFERENCES chatty.posts(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS link_url TEXT,
    ADD COLUMN IF NOT EXISTS link_title TEXT,
    ADD COLUMN IF NOT EXISTS link_description TEXT,
    ADD COLUMN IF NOT EXISTS link_image TEXT,
    ADD COLUMN IF NOT EXISTS location TEXT,
    ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS is_hidden BOOLEAN NOT NULL DEFAULT FALSE;

ALTER TABLE chatty.posts DROP CONSTRAINT IF EXISTS posts_visibility_check;
ALTER TABLE chatty.posts
    ADD CONSTRAINT posts_visibility_check
    CHECK (visibility IN ('public', 'followers', 'private', 'community'));

ALTER TABLE chatty.posts DROP CONSTRAINT IF EXISTS posts_community_visibility_check;
ALTER TABLE chatty.posts
    ADD CONSTRAINT posts_community_visibility_check
    CHECK (
        (community_id IS NULL AND visibility <> 'community')
        OR (community_id IS NOT NULL AND visibility = 'community')
    );

ALTER TABLE chatty.posts DROP CONSTRAINT IF EXISTS posts_content_length;
ALTER TABLE chatty.posts
    ADD CONSTRAINT posts_content_length
    CHECK (char_length(content) <= 2000);

ALTER TABLE chatty.posts DROP CONSTRAINT IF EXISTS posts_link_url_check;
ALTER TABLE chatty.posts
    ADD CONSTRAINT posts_link_url_check
    CHECK (link_url IS NULL OR link_url ~* '^https?://[^\s]+$');

CREATE UNIQUE INDEX IF NOT EXISTS posts_unique_repost_idx
    ON chatty.posts (author_id, repost_of)
    WHERE repost_of IS NOT NULL;
CREATE INDEX IF NOT EXISTS posts_author_created_idx
    ON chatty.posts (author_id, created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS posts_created_idx
    ON chatty.posts (created_at DESC, id DESC);
CREATE INDEX IF NOT EXISTS posts_community_created_idx
    ON chatty.posts (community_id, created_at DESC, id DESC)
    WHERE community_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS posts_replying_to_idx
    ON chatty.posts (repost_of)
    WHERE repost_of IS NOT NULL;
CREATE INDEX IF NOT EXISTS posts_quoted_idx
    ON chatty.posts (quoted_post_id)
    WHERE quoted_post_id IS NOT NULL;

-- ----------------------------------------------------------------------------
-- 2. Supporting tables
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.post_media (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    media_type TEXT NOT NULL CHECK (media_type IN ('image', 'video')),
    storage_path TEXT NOT NULL,
    url TEXT NOT NULL,
    thumbnail_url TEXT,
    width INTEGER CHECK (width IS NULL OR width > 0),
    height INTEGER CHECK (height IS NULL OR height > 0),
    duration_seconds NUMERIC(8, 2) CHECK (duration_seconds IS NULL OR duration_seconds >= 0),
    alt_text VARCHAR(300),
    position SMALLINT NOT NULL DEFAULT 0 CHECK (position >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS post_media_post_idx ON chatty.post_media (post_id, position);

CREATE TABLE IF NOT EXISTS chatty.post_likes (
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (post_id, user_id)
);
CREATE INDEX IF NOT EXISTS post_likes_user_idx ON chatty.post_likes (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS chatty.comments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    author_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    parent_id UUID REFERENCES chatty.comments(id) ON DELETE CASCADE,
    content VARCHAR(1000) NOT NULL CHECK (char_length(btrim(content)) BETWEEN 1 AND 1000),
    likes_count INTEGER NOT NULL DEFAULT 0 CHECK (likes_count >= 0),
    is_hidden BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    edited_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS comments_post_idx ON chatty.comments (post_id, created_at ASC);
CREATE INDEX IF NOT EXISTS comments_parent_idx ON chatty.comments (parent_id, created_at ASC)
    WHERE parent_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS comments_author_idx ON chatty.comments (author_id);

CREATE TABLE IF NOT EXISTS chatty.comment_likes (
    comment_id UUID NOT NULL REFERENCES chatty.comments(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (comment_id, user_id)
);

CREATE TABLE IF NOT EXISTS chatty.bookmark_collections (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    name VARCHAR(60) NOT NULL CHECK (char_length(btrim(name)) BETWEEN 1 AND 60),
    is_private BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_id, name)
);

CREATE TABLE IF NOT EXISTS chatty.bookmarks (
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    collection_id UUID REFERENCES chatty.bookmark_collections(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, post_id)
);
CREATE INDEX IF NOT EXISTS bookmarks_user_created_idx ON chatty.bookmarks (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS chatty.hashtags (
    id BIGSERIAL PRIMARY KEY,
    tag VARCHAR(50) NOT NULL UNIQUE CHECK (tag = lower(tag) AND tag ~ '^[a-z0-9_]{1,50}$'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS chatty.post_hashtags (
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    hashtag_id BIGINT NOT NULL REFERENCES chatty.hashtags(id) ON DELETE CASCADE,
    PRIMARY KEY (post_id, hashtag_id)
);
CREATE INDEX IF NOT EXISTS post_hashtags_hashtag_idx ON chatty.post_hashtags (hashtag_id);

CREATE TABLE IF NOT EXISTS chatty.post_mentions (
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    mentioned_user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    PRIMARY KEY (post_id, mentioned_user_id)
);
CREATE INDEX IF NOT EXISTS post_mentions_user_idx ON chatty.post_mentions (mentioned_user_id);

CREATE TABLE IF NOT EXISTS chatty.poll_options (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    option_text VARCHAR(100) NOT NULL CHECK (char_length(btrim(option_text)) BETWEEN 1 AND 100),
    position SMALLINT NOT NULL CHECK (position >= 0),
    votes_count INTEGER NOT NULL DEFAULT 0 CHECK (votes_count >= 0),
    UNIQUE (post_id, position),
    UNIQUE (id, post_id)
);

CREATE TABLE IF NOT EXISTS chatty.poll_votes (
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    option_id UUID NOT NULL REFERENCES chatty.poll_options(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (post_id, user_id)
);
CREATE INDEX IF NOT EXISTS poll_votes_option_idx ON chatty.poll_votes (option_id);

-- ----------------------------------------------------------------------------
-- 3. Helper: can a viewer see a post?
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
    TO postgres, anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Column protection + edited_at
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.protect_post_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_post_write', true) = 'on' THEN
        IF NEW.content IS DISTINCT FROM OLD.content THEN
            NEW.edited_at := COALESCE(NEW.edited_at, NOW());
        END IF;
        RETURN NEW;
    END IF;

    NEW.id := OLD.id;
    NEW.author_id := OLD.author_id;
    NEW.visibility := OLD.visibility;
    NEW.community_id := OLD.community_id;
    NEW.repost_of := OLD.repost_of;
    NEW.quoted_post_id := OLD.quoted_post_id;
    NEW.link_url := OLD.link_url;
    NEW.link_title := OLD.link_title;
    NEW.link_description := OLD.link_description;
    NEW.link_image := OLD.link_image;
    NEW.location := OLD.location;
    NEW.is_hidden := OLD.is_hidden;
    NEW.likes_count := OLD.likes_count;
    NEW.comments_count := OLD.comments_count;
    NEW.reposts_count := OLD.reposts_count;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();
    IF NEW.content IS DISTINCT FROM OLD.content THEN
        NEW.edited_at := NOW();
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_post_columns() FROM PUBLIC;

DROP TRIGGER IF EXISTS enforce_post_protection ON chatty.posts;
CREATE TRIGGER enforce_post_protection
    BEFORE UPDATE ON chatty.posts
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_post_columns();

-- ----------------------------------------------------------------------------
-- 5. Counter triggers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.sync_post_like_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE chatty.posts SET likes_count = likes_count + 1 WHERE id = NEW.post_id;
    ELSE
        UPDATE chatty.posts SET likes_count = GREATEST(likes_count - 1, 0) WHERE id = OLD.post_id;
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_post_like_count() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_post_like_changed ON chatty.post_likes;
CREATE TRIGGER on_post_like_changed
    AFTER INSERT OR DELETE ON chatty.post_likes
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_post_like_count();

CREATE OR REPLACE FUNCTION chatty.sync_post_comment_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE chatty.posts SET comments_count = comments_count + 1 WHERE id = NEW.post_id;
    ELSE
        UPDATE chatty.posts SET comments_count = GREATEST(comments_count - 1, 0) WHERE id = OLD.post_id;
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_post_comment_count() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_comment_count_changed ON chatty.comments;
CREATE TRIGGER on_comment_count_changed
    AFTER INSERT OR DELETE ON chatty.comments
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_post_comment_count();

CREATE OR REPLACE FUNCTION chatty.sync_post_repost_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.repost_of IS NOT NULL THEN
            UPDATE chatty.posts SET reposts_count = reposts_count + 1 WHERE id = NEW.repost_of;
        END IF;
    ELSIF TG_OP = 'DELETE' THEN
        IF OLD.repost_of IS NOT NULL THEN
            UPDATE chatty.posts SET reposts_count = GREATEST(reposts_count - 1, 0) WHERE id = OLD.repost_of;
        END IF;
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_post_repost_count() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_post_repost_count_changed ON chatty.posts;
CREATE TRIGGER on_post_repost_count_changed
    AFTER INSERT OR DELETE ON chatty.posts
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_post_repost_count();

CREATE OR REPLACE FUNCTION chatty.sync_comment_like_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE chatty.comments SET likes_count = likes_count + 1 WHERE id = NEW.comment_id;
    ELSE
        UPDATE chatty.comments SET likes_count = GREATEST(likes_count - 1, 0) WHERE id = OLD.comment_id;
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_comment_like_count() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_comment_like_changed ON chatty.comment_likes;
CREATE TRIGGER on_comment_like_changed
    AFTER INSERT OR DELETE ON chatty.comment_likes
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_comment_like_count();

CREATE OR REPLACE FUNCTION chatty.sync_poll_vote_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        UPDATE chatty.poll_options SET votes_count = votes_count + 1 WHERE id = NEW.option_id;
    ELSE
        UPDATE chatty.poll_options SET votes_count = GREATEST(votes_count - 1, 0) WHERE id = OLD.option_id;
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_poll_vote_count() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_poll_vote_changed ON chatty.poll_votes;
CREATE TRIGGER on_poll_vote_changed
    AFTER INSERT OR DELETE ON chatty.poll_votes
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_poll_vote_count();

CREATE OR REPLACE FUNCTION chatty.protect_comment_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role' THEN
        RETURN NEW;
    END IF;
    NEW.id := OLD.id;
    NEW.post_id := OLD.post_id;
    NEW.author_id := OLD.author_id;
    NEW.parent_id := OLD.parent_id;
    NEW.likes_count := OLD.likes_count;
    NEW.is_hidden := OLD.is_hidden;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();
    IF NEW.content IS DISTINCT FROM OLD.content THEN
        NEW.edited_at := NOW();
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_comment_columns() FROM PUBLIC;

DROP TRIGGER IF EXISTS enforce_comment_protection ON chatty.comments;
CREATE TRIGGER enforce_comment_protection
    BEFORE UPDATE ON chatty.comments
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_comment_columns();

-- ----------------------------------------------------------------------------
-- 6. Hashtag and mention extraction
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.sync_post_hashtags()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_tag TEXT;
    v_tag_id BIGINT;
BEGIN
    DELETE FROM chatty.post_hashtags WHERE post_id = NEW.id;

    IF NEW.content IS NULL OR char_length(NEW.content) = 0 THEN
        RETURN NEW;
    END IF;

    FOR v_tag IN
        SELECT DISTINCT lower(m[1])
        FROM regexp_matches(NEW.content, '#([A-Za-z0-9_]{1,50})', 'g') AS m
    LOOP
        INSERT INTO chatty.hashtags (tag) VALUES (v_tag)
        ON CONFLICT (tag) DO NOTHING;
        SELECT id INTO v_tag_id FROM chatty.hashtags WHERE tag = v_tag;
        INSERT INTO chatty.post_hashtags (post_id, hashtag_id)
        VALUES (NEW.id, v_tag_id)
        ON CONFLICT DO NOTHING;
    END LOOP;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_post_hashtags() FROM PUBLIC;

DROP TRIGGER IF EXISTS sync_post_hashtags_trigger ON chatty.posts;
CREATE TRIGGER sync_post_hashtags_trigger
    AFTER INSERT OR UPDATE OF content ON chatty.posts
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_post_hashtags();

CREATE OR REPLACE FUNCTION chatty.sync_post_mentions()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_handle TEXT;
    v_user_id UUID;
BEGIN
    DELETE FROM chatty.post_mentions WHERE post_id = NEW.id;

    IF NEW.content IS NULL OR char_length(NEW.content) = 0 THEN
        RETURN NEW;
    END IF;

    FOR v_handle IN
        SELECT DISTINCT lower(m[1])
        FROM regexp_matches(NEW.content, '@([A-Za-z0-9_]{3,30})', 'g') AS m
    LOOP
        SELECT p.id INTO v_user_id
        FROM chatty.profiles p
        WHERE lower(p.username) = v_handle
        LIMIT 1;
        IF v_user_id IS NOT NULL AND v_user_id <> NEW.author_id THEN
            INSERT INTO chatty.post_mentions (post_id, mentioned_user_id)
            VALUES (NEW.id, v_user_id)
            ON CONFLICT DO NOTHING;
        END IF;
    END LOOP;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_post_mentions() FROM PUBLIC;

DROP TRIGGER IF EXISTS sync_post_mentions_trigger ON chatty.posts;
CREATE TRIGGER sync_post_mentions_trigger
    AFTER INSERT OR UPDATE OF content ON chatty.posts
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_post_mentions();

-- ----------------------------------------------------------------------------
-- 7. create_post RPC (atomic, server-validated publishing)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.create_post(
    p_content TEXT DEFAULT '',
    p_visibility TEXT DEFAULT 'public',
    p_community_id UUID DEFAULT NULL,
    p_media JSONB DEFAULT '[]'::jsonb,
    p_poll_options TEXT[] DEFAULT NULL,
    p_repost_of UUID DEFAULT NULL,
    p_quoted_post_id UUID DEFAULT NULL,
    p_location TEXT DEFAULT NULL,
    p_link_url TEXT DEFAULT NULL,
    p_link_title TEXT DEFAULT NULL,
    p_link_description TEXT DEFAULT NULL,
    p_link_image TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_content TEXT := btrim(COALESCE(p_content, ''));
    v_visibility TEXT := COALESCE(NULLIF(p_visibility, ''), 'public');
    v_media JSONB := COALESCE(p_media, '[]'::jsonb);
    v_item JSONB;
    v_type TEXT;
    v_path TEXT;
    v_url TEXT;
    v_count INTEGER;
    v_video_count INTEGER := 0;
    v_options TEXT[];
    v_option TEXT;
    v_option_count INTEGER;
    v_distinct_count INTEGER;
    v_position SMALLINT := 0;
    v_is_repost BOOLEAN := p_repost_of IS NOT NULL;
    v_post_id UUID;
    v_target chatty.posts%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;

    IF char_length(v_content) > 2000 THEN
        RAISE EXCEPTION 'Post content exceeds 2000 characters' USING ERRCODE = '22023';
    END IF;

    IF v_is_repost THEN
        IF v_content <> '' OR jsonb_array_length(v_media) > 0 OR p_quoted_post_id IS NOT NULL
           OR p_poll_options IS NOT NULL OR p_community_id IS NOT NULL THEN
            RAISE EXCEPTION 'Reposts cannot include content, media, polls or communities' USING ERRCODE = '22023';
        END IF;
        SELECT * INTO v_target FROM chatty.posts WHERE id = p_repost_of;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Original post not found' USING ERRCODE = 'P0002';
        END IF;
        IF v_target.repost_of IS NOT NULL THEN
            RAISE EXCEPTION 'Reposts of reposts are not supported' USING ERRCODE = '22023';
        END IF;
        IF NOT chatty.can_view_post(p_repost_of, v_uid) THEN
            RAISE EXCEPTION 'Original post is not available' USING ERRCODE = '42501';
        END IF;
        IF EXISTS (
            SELECT 1 FROM chatty.posts
            WHERE author_id = v_uid AND repost_of = p_repost_of
        ) THEN
            RAISE EXCEPTION 'Post already reposted' USING ERRCODE = '23505';
        END IF;
        v_visibility := 'public';
    END IF;

    IF p_quoted_post_id IS NOT NULL THEN
        IF NOT EXISTS (SELECT 1 FROM chatty.posts WHERE id = p_quoted_post_id) THEN
            RAISE EXCEPTION 'Quoted post not found' USING ERRCODE = 'P0002';
        END IF;
        IF NOT chatty.can_view_post(p_quoted_post_id, v_uid) THEN
            RAISE EXCEPTION 'Quoted post is not available' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF p_community_id IS NOT NULL THEN
        IF NOT chatty.can_post_in_community(p_community_id, v_uid) THEN
            RAISE EXCEPTION 'You must be an active member to post in this community' USING ERRCODE = '42501';
        END IF;
        v_visibility := 'community';
    ELSIF v_visibility NOT IN ('public', 'followers', 'private') THEN
        RAISE EXCEPTION 'Invalid post visibility' USING ERRCODE = '22023';
    END IF;

    -- Validate media items (must reference the author's own storage folder)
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

    -- Validate poll
    IF p_poll_options IS NOT NULL THEN
        v_option_count := COALESCE(array_length(p_poll_options, 1), 0);
        IF v_option_count > 0 THEN
            IF v_is_repost OR v_count > 0 OR p_quoted_post_id IS NOT NULL THEN
                RAISE EXCEPTION 'Polls cannot be combined with media, quotes or reposts' USING ERRCODE = '22023';
            END IF;
            IF v_option_count < 2 OR v_option_count > 4 THEN
                RAISE EXCEPTION 'Polls require between 2 and 4 options' USING ERRCODE = '22023';
            END IF;
            SELECT array_agg(btrim(opt)) INTO v_options FROM unnest(p_poll_options) AS opt;
            IF EXISTS (SELECT 1 FROM unnest(v_options) AS opt WHERE opt IS NULL OR char_length(opt) < 1 OR char_length(opt) > 100) THEN
                RAISE EXCEPTION 'Each poll option must be 1-100 characters' USING ERRCODE = '22023';
            END IF;
            SELECT COUNT(DISTINCT lower(opt)) INTO v_distinct_count FROM unnest(v_options) AS opt;
            IF v_distinct_count <> v_option_count THEN
                RAISE EXCEPTION 'Poll options must be unique' USING ERRCODE = '22023';
            END IF;
        END IF;
    END IF;

    IF v_content = '' AND v_count = 0
       AND COALESCE(array_length(p_poll_options, 1), 0) = 0
       AND p_quoted_post_id IS NULL AND NOT v_is_repost THEN
        RAISE EXCEPTION 'A post requires text, media, a poll or a quoted post' USING ERRCODE = '22023';
    END IF;

    IF p_location IS NOT NULL AND char_length(p_location) > 100 THEN
        RAISE EXCEPTION 'Location is too long' USING ERRCODE = '22023';
    END IF;
    IF p_link_url IS NOT NULL AND (p_link_url !~* '^https?://[^\s]+$' OR char_length(p_link_url) > 1000) THEN
        RAISE EXCEPTION 'Invalid link URL' USING ERRCODE = '22023';
    END IF;
    IF p_link_title IS NOT NULL AND char_length(p_link_title) > 200 THEN
        RAISE EXCEPTION 'Link title is too long' USING ERRCODE = '22023';
    END IF;
    IF p_link_description IS NOT NULL AND char_length(p_link_description) > 500 THEN
        RAISE EXCEPTION 'Link description is too long' USING ERRCODE = '22023';
    END IF;
    IF p_link_image IS NOT NULL AND p_link_image !~* '^https?://[^\s]+$' THEN
        RAISE EXCEPTION 'Invalid link image URL' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.posts (
        author_id, content, visibility, community_id, repost_of, quoted_post_id,
        location, link_url, link_title, link_description, link_image
    ) VALUES (
        v_uid, v_content, v_visibility, p_community_id, p_repost_of, p_quoted_post_id,
        NULLIF(btrim(COALESCE(p_location, '')), ''),
        NULLIF(p_link_url, ''), NULLIF(p_link_title, ''),
        NULLIF(p_link_description, ''), NULLIF(p_link_image, '')
    )
    RETURNING id INTO v_post_id;

    -- Insert media
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_media) LOOP
        INSERT INTO chatty.post_media (
            post_id, media_type, storage_path, url, thumbnail_url,
            width, height, duration_seconds, alt_text, position
        ) VALUES (
            v_post_id,
            v_item ->> 'type',
            v_item ->> 'storage_path',
            v_item ->> 'url',
            NULLIF(v_item ->> 'thumbnail_url', ''),
            CASE WHEN (v_item ->> 'width') ~ '^[0-9]{1,5}$' THEN (v_item ->> 'width')::INTEGER END,
            CASE WHEN (v_item ->> 'height') ~ '^[0-9]{1,5}$' THEN (v_item ->> 'height')::INTEGER END,
            CASE WHEN (v_item ->> 'duration_seconds') ~ '^[0-9]{1,6}(\.[0-9]{1,2})?$' THEN (v_item ->> 'duration_seconds')::NUMERIC(8,2) END,
            left(NULLIF(v_item ->> 'alt_text', ''), 300),
            v_position
        );
        v_position := v_position + 1;
    END LOOP;

    -- Insert poll
    IF p_poll_options IS NOT NULL AND COALESCE(array_length(p_poll_options, 1), 0) > 0 THEN
        v_position := 0;
        FOREACH v_option IN ARRAY v_options LOOP
            INSERT INTO chatty.poll_options (post_id, option_text, position)
            VALUES (v_post_id, v_option, v_position);
            v_position := v_position + 1;
        END LOOP;
    END IF;

    RETURN v_post_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_post(TEXT, TEXT, UUID, JSONB, TEXT[], UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_post(TEXT, TEXT, UUID, JSONB, TEXT[], UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 8. vote_poll RPC
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.vote_poll(p_option_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_post_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;

    SELECT post_id INTO v_post_id FROM chatty.poll_options WHERE id = p_option_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Poll option not found' USING ERRCODE = 'P0002';
    END IF;
    IF NOT chatty.can_view_post(v_post_id, v_uid) THEN
        RAISE EXCEPTION 'Poll is not available' USING ERRCODE = '42501';
    END IF;

    -- Changing a vote is allowed: remove the previous choice first.
    DELETE FROM chatty.poll_votes WHERE post_id = v_post_id AND user_id = v_uid;
    INSERT INTO chatty.poll_votes (post_id, option_id, user_id)
    VALUES (v_post_id, p_option_id, v_uid);
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.vote_poll(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.vote_poll(UUID) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 9. RLS: posts
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS "Posts are viewable by everyone unless author is private or accepted follower" ON chatty.posts;
DROP POLICY IF EXISTS "Authenticated users can create posts" ON chatty.posts;
DROP POLICY IF EXISTS "Authors can update their own posts" ON chatty.posts;
DROP POLICY IF EXISTS "Authors can delete their own posts" ON chatty.posts;

CREATE POLICY "Posts are viewable when permitted"
    ON chatty.posts FOR SELECT
    USING (chatty.can_view_post(id, auth.uid()));

CREATE POLICY "Authors can update their own posts"
    ON chatty.posts FOR UPDATE
    TO authenticated
    USING (auth.uid() = author_id)
    WITH CHECK (auth.uid() = author_id);

CREATE POLICY "Authors and moderators can delete posts"
    ON chatty.posts FOR DELETE
    TO authenticated
    USING (auth.uid() = author_id OR chatty.is_moderator(auth.uid()));

DROP POLICY IF EXISTS "Authenticated users can create posts as themselves" ON chatty.posts;
CREATE POLICY "Authenticated users can create posts as themselves"
    ON chatty.posts FOR INSERT
    TO authenticated
    WITH CHECK (
        author_id = auth.uid()
        AND NOT chatty.is_account_blocked(auth.uid())
        AND is_hidden = FALSE
        AND (
            (community_id IS NULL AND visibility IN ('public', 'followers', 'private'))
            OR (community_id IS NOT NULL AND visibility = 'community'
                AND chatty.can_post_in_community(community_id, auth.uid()))
        )
    );

-- create_post is the primary publishing path (validates media, polls, reposts).
-- A narrow column-level INSERT grant is kept so simple text posts can be
-- created directly while protected columns remain server-managed.
GRANT INSERT (id, author_id, content, visibility, community_id, repost_of,
              quoted_post_id, link_url, link_title, link_description, link_image, location)
    ON chatty.posts TO authenticated;
REVOKE UPDATE ON chatty.posts FROM authenticated;
GRANT UPDATE (content) ON chatty.posts TO authenticated;
GRANT SELECT ON chatty.posts TO anon, authenticated, service_role;
GRANT DELETE ON chatty.posts TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 10. RLS: post_media, likes, comments, comment_likes
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.post_media ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.post_likes ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.comment_likes ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.bookmark_collections ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.bookmarks ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.hashtags ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.post_hashtags ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.post_mentions ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.poll_options ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.poll_votes ENABLE ROW LEVEL SECURITY;

-- post_media
DROP POLICY IF EXISTS "Post media is viewable with its post" ON chatty.post_media;
CREATE POLICY "Post media is viewable with its post"
    ON chatty.post_media FOR SELECT
    USING (chatty.can_view_post(post_id, auth.uid()));
REVOKE INSERT, UPDATE, DELETE ON chatty.post_media FROM authenticated;
GRANT SELECT ON chatty.post_media TO anon, authenticated, service_role;

-- post_likes
DROP POLICY IF EXISTS "Post likes are viewable with their post" ON chatty.post_likes;
CREATE POLICY "Post likes are viewable with their post"
    ON chatty.post_likes FOR SELECT
    USING (chatty.can_view_post(post_id, auth.uid()));
DROP POLICY IF EXISTS "Users can like visible posts" ON chatty.post_likes;
CREATE POLICY "Users can like visible posts"
    ON chatty.post_likes FOR INSERT
    TO authenticated
    WITH CHECK (
        user_id = auth.uid()
        AND NOT chatty.is_account_blocked(auth.uid())
        AND chatty.can_view_post(post_id, auth.uid())
    );
DROP POLICY IF EXISTS "Users can remove their own likes" ON chatty.post_likes;
CREATE POLICY "Users can remove their own likes"
    ON chatty.post_likes FOR DELETE
    TO authenticated
    USING (user_id = auth.uid());
REVOKE ALL ON chatty.post_likes FROM anon, authenticated;
GRANT SELECT, DELETE ON chatty.post_likes TO authenticated, service_role;
GRANT INSERT ON chatty.post_likes TO authenticated;

-- comments
DROP POLICY IF EXISTS "Comments are viewable with their post" ON chatty.comments;
CREATE POLICY "Comments are viewable with their post"
    ON chatty.comments FOR SELECT
    USING (
        (NOT is_hidden OR author_id = auth.uid() OR chatty.is_moderator(auth.uid()))
        AND chatty.can_view_post(post_id, auth.uid())
    );
DROP POLICY IF EXISTS "Users can comment on visible posts" ON chatty.comments;
CREATE POLICY "Users can comment on visible posts"
    ON chatty.comments FOR INSERT
    TO authenticated
    WITH CHECK (
        author_id = auth.uid()
        AND NOT chatty.is_account_blocked(auth.uid())
        AND NOT is_hidden
        AND chatty.can_view_post(post_id, auth.uid())
        AND (
            parent_id IS NULL
            OR EXISTS (
                SELECT 1 FROM chatty.comments parent
                WHERE parent.id = comments.parent_id
                  AND parent.post_id = comments.post_id
                  AND parent.is_hidden = FALSE
            )
        )
        AND NOT chatty.is_blocked_between(
            auth.uid(),
            (SELECT author_id FROM chatty.posts WHERE id = comments.post_id)
        )
    );
DROP POLICY IF EXISTS "Authors can edit their comments" ON chatty.comments;
CREATE POLICY "Authors can edit their comments"
    ON chatty.comments FOR UPDATE
    TO authenticated
    USING (author_id = auth.uid())
    WITH CHECK (author_id = auth.uid());
DROP POLICY IF EXISTS "Authors, post owners and moderators can delete comments" ON chatty.comments;
CREATE POLICY "Authors, post owners and moderators can delete comments"
    ON chatty.comments FOR DELETE
    TO authenticated
    USING (
        author_id = auth.uid()
        OR chatty.is_moderator(auth.uid())
        OR EXISTS (
            SELECT 1 FROM chatty.posts p
            WHERE p.id = comments.post_id AND p.author_id = auth.uid()
        )
    );
REVOKE ALL ON chatty.comments FROM anon, authenticated;
GRANT SELECT, DELETE ON chatty.comments TO authenticated, service_role;
GRANT INSERT ON chatty.comments TO authenticated;
GRANT SELECT ON chatty.comments TO anon;
GRANT UPDATE (content) ON chatty.comments TO authenticated;

-- comment_likes
DROP POLICY IF EXISTS "Comment likes are viewable with the post" ON chatty.comment_likes;
CREATE POLICY "Comment likes are viewable with the post"
    ON chatty.comment_likes FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM chatty.comments c
            WHERE c.id = comment_likes.comment_id
              AND chatty.can_view_post(c.post_id, auth.uid())
        )
    );
DROP POLICY IF EXISTS "Users can like visible comments" ON chatty.comment_likes;
CREATE POLICY "Users can like visible comments"
    ON chatty.comment_likes FOR INSERT
    TO authenticated
    WITH CHECK (
        user_id = auth.uid()
        AND NOT chatty.is_account_blocked(auth.uid())
        AND EXISTS (
            SELECT 1 FROM chatty.comments c
            WHERE c.id = comment_likes.comment_id
              AND c.is_hidden = FALSE
              AND chatty.can_view_post(c.post_id, auth.uid())
        )
    );
DROP POLICY IF EXISTS "Users can remove their comment likes" ON chatty.comment_likes;
CREATE POLICY "Users can remove their comment likes"
    ON chatty.comment_likes FOR DELETE
    TO authenticated
    USING (user_id = auth.uid());
REVOKE ALL ON chatty.comment_likes FROM anon, authenticated;
GRANT SELECT, DELETE ON chatty.comment_likes TO authenticated, service_role;
GRANT INSERT ON chatty.comment_likes TO authenticated;

-- bookmark collections + bookmarks (strictly private)
DROP POLICY IF EXISTS "Users manage their bookmark collections" ON chatty.bookmark_collections;
CREATE POLICY "Users manage their bookmark collections"
    ON chatty.bookmark_collections FOR ALL
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "Users manage their own bookmarks" ON chatty.bookmarks;
CREATE POLICY "Users manage their own bookmarks"
    ON chatty.bookmarks FOR ALL
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (
        user_id = auth.uid()
        AND chatty.can_view_post(post_id, auth.uid())
        AND (
            collection_id IS NULL
            OR EXISTS (
                SELECT 1 FROM chatty.bookmark_collections c
                WHERE c.id = bookmarks.collection_id AND c.user_id = auth.uid()
            )
        )
    );
REVOKE ALL ON chatty.bookmark_collections, chatty.bookmarks FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON chatty.bookmark_collections TO authenticated, service_role;
GRANT SELECT, INSERT, DELETE ON chatty.bookmarks TO authenticated, service_role;

-- hashtags
DROP POLICY IF EXISTS "Hashtags are publicly readable" ON chatty.hashtags;
CREATE POLICY "Hashtags are publicly readable"
    ON chatty.hashtags FOR SELECT
    USING (TRUE);
DROP POLICY IF EXISTS "Post hashtags are viewable with their post" ON chatty.post_hashtags;
CREATE POLICY "Post hashtags are viewable with their post"
    ON chatty.post_hashtags FOR SELECT
    USING (chatty.can_view_post(post_id, auth.uid()));
REVOKE INSERT, UPDATE, DELETE ON chatty.hashtags, chatty.post_hashtags FROM anon, authenticated;
GRANT SELECT ON chatty.hashtags TO anon, authenticated, service_role;
GRANT SELECT ON chatty.post_hashtags TO authenticated, service_role;

-- mentions
DROP POLICY IF EXISTS "Mentions are viewable by the mentioned user or with the post" ON chatty.post_mentions;
CREATE POLICY "Mentions are viewable by the mentioned user or with the post"
    ON chatty.post_mentions FOR SELECT
    USING (mentioned_user_id = auth.uid() OR chatty.can_view_post(post_id, auth.uid()));
REVOKE INSERT, UPDATE, DELETE ON chatty.post_mentions FROM anon, authenticated;
GRANT SELECT ON chatty.post_mentions TO authenticated, service_role;

-- polls
DROP POLICY IF EXISTS "Poll options are viewable with their post" ON chatty.poll_options;
CREATE POLICY "Poll options are viewable with their post"
    ON chatty.poll_options FOR SELECT
    USING (chatty.can_view_post(post_id, auth.uid()));
DROP POLICY IF EXISTS "Poll votes are viewable with their post" ON chatty.poll_votes;
CREATE POLICY "Poll votes are viewable with their post"
    ON chatty.poll_votes FOR SELECT
    USING (chatty.can_view_post(post_id, auth.uid()));
REVOKE INSERT, UPDATE, DELETE ON chatty.poll_options, chatty.poll_votes FROM anon, authenticated;
GRANT SELECT ON chatty.poll_options TO anon, authenticated, service_role;
GRANT SELECT ON chatty.poll_votes TO authenticated, service_role;
