-- ============================================================================
-- Migration: 20260301000027_verification_info_and_hashtags.sql
-- Description:
--   * Verification request-more-information workflow with applicant response,
--     immutable request history, notifications, and private evidence access.
--   * Multilingual (Unicode) hashtag extraction and storage while continuing
--     to reject URL fragments and accidental mid-word matches.
--   * Dedicated hashtag results and popularity/trending RPCs.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Verification workflow: request more info + applicant responses + history
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.verification_requests
    ADD COLUMN IF NOT EXISTS info_request_message TEXT,
    ADD COLUMN IF NOT EXISTS info_requested_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS info_requested_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS applicant_response TEXT,
    ADD COLUMN IF NOT EXISTS applicant_responded_at TIMESTAMPTZ;

ALTER TABLE chatty.verification_requests DROP CONSTRAINT IF EXISTS verification_requests_status_check;
ALTER TABLE chatty.verification_requests
    ADD CONSTRAINT verification_requests_status_check
    CHECK (status IN ('pending', 'needs_info', 'approved', 'rejected'));

DROP INDEX IF EXISTS chatty.verification_requests_one_pending_idx;
DROP INDEX IF EXISTS chatty.verification_requests_one_active_idx;
CREATE UNIQUE INDEX IF NOT EXISTS verification_requests_one_active_idx
    ON chatty.verification_requests (target_type, target_id)
    WHERE status IN ('pending', 'needs_info');

CREATE TABLE IF NOT EXISTS chatty.verification_request_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    request_id UUID NOT NULL REFERENCES chatty.verification_requests(id) ON DELETE CASCADE,
    actor_id UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    event_type TEXT NOT NULL CHECK (event_type IN (
        'submitted', 'info_requested', 'info_provided', 'approved', 'rejected'
    )),
    message TEXT,
    metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS verification_request_events_request_idx
    ON chatty.verification_request_events (request_id, created_at ASC);

ALTER TABLE chatty.verification_request_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.verification_request_events FROM anon, authenticated;
GRANT SELECT ON chatty.verification_request_events TO authenticated, service_role;
GRANT ALL ON chatty.verification_request_events TO service_role;

DROP POLICY IF EXISTS "Applicants and reviewers view verification history" ON chatty.verification_request_events;
CREATE POLICY "Applicants and reviewers view verification history"
    ON chatty.verification_request_events FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM chatty.verification_requests vr
            WHERE vr.id = verification_request_events.request_id
              AND (
                  vr.user_id = auth.uid()
                  OR chatty.is_moderator(auth.uid())
                  OR chatty.is_super_admin(auth.uid())
              )
        )
    );

CREATE OR REPLACE FUNCTION chatty.log_verification_request_submitted()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    INSERT INTO chatty.verification_request_events (request_id, actor_id, event_type, metadata)
    VALUES (NEW.id, NEW.user_id, 'submitted',
            jsonb_build_object('target_type', NEW.target_type, 'target_id', NEW.target_id));
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.log_verification_request_submitted() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_log_verification_request_submitted ON chatty.verification_requests;
CREATE TRIGGER trg_log_verification_request_submitted
    AFTER INSERT ON chatty.verification_requests
    FOR EACH ROW EXECUTE FUNCTION chatty.log_verification_request_submitted();

-- Replace review RPC: allows final review of pending or needs_info requests,
-- writes history events, notifications, moderation actions and audit logs.
CREATE OR REPLACE FUNCTION chatty.review_verification_request(
    p_request_id UUID,
    p_approve BOOLEAN,
    p_rejection_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_req chatty.verification_requests%ROWTYPE;
    v_owner UUID;
    v_previous TEXT;
    v_reason TEXT := NULLIF(btrim(COALESCE(p_rejection_reason, '')), '');
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT (chatty.is_moderator(v_uid) OR chatty.is_super_admin(v_uid)) THEN
        RAISE EXCEPTION 'Moderator role required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_req FROM chatty.verification_requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Verification request not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_req.status NOT IN ('pending', 'needs_info') THEN
        RAISE EXCEPTION 'Verification request is already reviewed' USING ERRCODE = '22023';
    END IF;

    IF v_req.target_type = 'profile' THEN
        v_owner := v_req.target_id;
    ELSE
        SELECT owner_id INTO v_owner FROM chatty.pages WHERE id = v_req.target_id;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Page not found' USING ERRCODE = 'P0002';
        END IF;
    END IF;
    IF v_owner = v_uid OR v_req.user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot review your own verification request' USING ERRCODE = '42501';
    END IF;

    IF p_approve THEN
        UPDATE chatty.verification_requests
           SET status = 'approved',
               rejection_reason = NULL,
               reviewer_id = v_uid,
               reviewed_at = NOW(),
               updated_at = NOW()
         WHERE id = p_request_id;
        IF v_req.target_type = 'profile' THEN
            v_previous := current_setting('chatty.internal_profile_write', true);
            PERFORM set_config('chatty.internal_profile_write', 'on', true);
            UPDATE chatty.profiles SET verified = TRUE WHERE id = v_req.target_id;
            PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);
        ELSE
            v_previous := current_setting('chatty.internal_page_write', true);
            PERFORM set_config('chatty.internal_page_write', 'on', true);
            UPDATE chatty.pages SET verified = TRUE, verification_status = 'approved' WHERE id = v_req.target_id;
            PERFORM set_config('chatty.internal_page_write', COALESCE(v_previous, ''), true);
        END IF;
        INSERT INTO chatty.verification_request_events (request_id, actor_id, event_type)
        VALUES (p_request_id, v_uid, 'approved');
    ELSE
        IF v_reason IS NULL THEN
            RAISE EXCEPTION 'Rejection reason is required' USING ERRCODE = '22023';
        END IF;
        UPDATE chatty.verification_requests
           SET status = 'rejected',
               rejection_reason = v_reason,
               reviewer_id = v_uid,
               reviewed_at = NOW(),
               updated_at = NOW()
         WHERE id = p_request_id;
        IF v_req.target_type = 'page' THEN
            v_previous := current_setting('chatty.internal_page_write', true);
            PERFORM set_config('chatty.internal_page_write', 'on', true);
            UPDATE chatty.pages SET verification_status = 'rejected' WHERE id = v_req.target_id;
            PERFORM set_config('chatty.internal_page_write', COALESCE(v_previous, ''), true);
        END IF;
        INSERT INTO chatty.verification_request_events (request_id, actor_id, event_type, message)
        VALUES (p_request_id, v_uid, 'rejected', v_reason);
    END IF;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (
        v_uid,
        CASE WHEN p_approve THEN 'approve_verification' ELSE 'reject_verification' END,
        v_req.target_type, v_req.target_id, p_rejection_reason,
        jsonb_build_object('request_id', p_request_id)
    );
    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (
        v_uid,
        CASE WHEN p_approve THEN 'moderation.approve_verification' ELSE 'moderation.reject_verification' END,
        v_req.target_type, v_req.target_id,
        jsonb_build_object('request_id', p_request_id, 'user_id', v_req.user_id, 'reviewer_id', v_uid)
    );
    INSERT INTO chatty.notifications (
        user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
    ) VALUES (
        v_req.user_id, v_uid, 'verification', 'system', 'verification_request', p_request_id,
        jsonb_build_object(
            'status', CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
            'request_id', p_request_id,
            'reason', CASE WHEN p_approve THEN NULL ELSE v_reason END
        ),
        'verification:decision:' || p_request_id::TEXT || ':' || extract(epoch FROM NOW())::BIGINT::TEXT
    ) ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.review_verification_request(UUID, BOOLEAN, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.review_verification_request(UUID, BOOLEAN, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.request_verification_info(
    p_request_id UUID,
    p_message TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_req chatty.verification_requests%ROWTYPE;
    v_message TEXT := NULLIF(btrim(COALESCE(p_message, '')), '');
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT (chatty.is_moderator(v_uid) OR chatty.is_super_admin(v_uid)) THEN
        RAISE EXCEPTION 'Moderator role required' USING ERRCODE = '42501';
    END IF;
    IF v_message IS NULL OR char_length(v_message) > 2000 THEN
        RAISE EXCEPTION 'A message of at most 2000 characters is required' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_req FROM chatty.verification_requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Verification request not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_req.status NOT IN ('pending', 'needs_info') THEN
        RAISE EXCEPTION 'Verification request is already reviewed' USING ERRCODE = '22023';
    END IF;
    IF v_req.user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot review your own verification request' USING ERRCODE = '42501';
    END IF;
    IF v_req.target_type = 'profile' AND v_req.target_id = v_uid THEN
        RAISE EXCEPTION 'You cannot review your own verification request' USING ERRCODE = '42501';
    END IF;

    UPDATE chatty.verification_requests
       SET status = 'needs_info',
           info_request_message = v_message,
           info_requested_at = NOW(),
           info_requested_by = v_uid,
           reviewer_id = v_uid,
           reviewed_at = NULL,
           updated_at = NOW()
     WHERE id = p_request_id;

    INSERT INTO chatty.verification_request_events (request_id, actor_id, event_type, message)
    VALUES (p_request_id, v_uid, 'info_requested', v_message);

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'request_verification_info', v_req.target_type, v_req.target_id, v_message,
            jsonb_build_object('request_id', p_request_id));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'moderation.request_verification_info', v_req.target_type, v_req.target_id,
            jsonb_build_object('request_id', p_request_id, 'user_id', v_req.user_id));

    INSERT INTO chatty.notifications (
        user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
    ) VALUES (
        v_req.user_id, v_uid, 'verification', 'system', 'verification_request', p_request_id,
        jsonb_build_object('status', 'needs_info', 'request_id', p_request_id, 'message', v_message),
        'verification:info:' || p_request_id::TEXT || ':' || extract(epoch FROM NOW())::BIGINT::TEXT
    ) ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.request_verification_info(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.request_verification_info(UUID, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.respond_verification_request(
    p_request_id UUID,
    p_response TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_req chatty.verification_requests%ROWTYPE;
    v_response TEXT := NULLIF(btrim(COALESCE(p_response, '')), '');
    v_is_applicant BOOLEAN := FALSE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF v_response IS NULL OR char_length(v_response) > 2000 THEN
        RAISE EXCEPTION 'A response of at most 2000 characters is required' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_req FROM chatty.verification_requests WHERE id = p_request_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Verification request not found' USING ERRCODE = 'P0002';
    END IF;

    v_is_applicant := v_req.user_id = v_uid;
    IF NOT v_is_applicant AND v_req.target_type = 'page' THEN
        SELECT EXISTS (
            SELECT 1 FROM chatty.pages pg
            WHERE pg.id = v_req.target_id
              AND (pg.owner_id = v_uid OR chatty.page_role(pg.id, v_uid) IN ('owner', 'admin'))
        ) INTO v_is_applicant;
    END IF;
    IF NOT v_is_applicant THEN
        RAISE EXCEPTION 'Verification request not found' USING ERRCODE = '42501';
    END IF;
    IF v_req.status <> 'needs_info' THEN
        RAISE EXCEPTION 'No additional information is currently requested' USING ERRCODE = '22023';
    END IF;

    UPDATE chatty.verification_requests
       SET status = 'pending',
           applicant_response = v_response,
           applicant_responded_at = NOW(),
           updated_at = NOW()
     WHERE id = p_request_id;

    INSERT INTO chatty.verification_request_events (request_id, actor_id, event_type, message)
    VALUES (p_request_id, v_uid, 'info_provided', v_response);

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'verification.respond_info', 'verification_request', p_request_id,
            jsonb_build_object('target_type', v_req.target_type, 'target_id', v_req.target_id));

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.respond_verification_request(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.respond_verification_request(UUID, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_verification_request_events(p_request_id UUID)
RETURNS TABLE (
    id UUID,
    request_id UUID,
    actor_id UUID,
    actor_username VARCHAR(30),
    event_type TEXT,
    message TEXT,
    metadata JSONB,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT e.id, e.request_id, e.actor_id, p.username, e.event_type, e.message, e.metadata, e.created_at
    FROM chatty.verification_request_events e
    JOIN chatty.verification_requests vr ON vr.id = e.request_id
    LEFT JOIN chatty.profiles p ON p.id = e.actor_id
    WHERE e.request_id = p_request_id
      AND (
          vr.user_id = auth.uid()
          OR chatty.is_moderator(auth.uid())
          OR chatty.is_super_admin(auth.uid())
      )
    ORDER BY e.created_at ASC, e.id ASC;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_verification_request_events(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_verification_request_events(UUID)
    TO postgres, authenticated, service_role;

DROP FUNCTION IF EXISTS chatty.list_verification_requests(TEXT, INTEGER);
CREATE FUNCTION chatty.list_verification_requests(
    p_status TEXT DEFAULT 'pending',
    p_limit INTEGER DEFAULT 100
)
RETURNS TABLE (
    id UUID,
    user_id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT,
    target_type TEXT,
    target_id UUID,
    target_name TEXT,
    category TEXT,
    official_name TEXT,
    account_username TEXT,
    identification_info TEXT,
    evidence JSONB,
    reason TEXT,
    proof_documents TEXT,
    status TEXT,
    rejection_reason TEXT,
    reviewer_id UUID,
    reviewed_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    info_request_message TEXT,
    info_requested_at TIMESTAMPTZ,
    info_requested_by UUID,
    applicant_response TEXT,
    applicant_responded_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        vr.id, vr.user_id, p.username, p.display_name, p.avatar_url,
        vr.target_type, vr.target_id,
        CASE vr.target_type
            WHEN 'page' THEN (SELECT pg.name::TEXT FROM chatty.pages pg WHERE pg.id = vr.target_id)
            ELSE p.display_name::TEXT
        END,
        vr.category, vr.official_name, vr.account_username, vr.identification_info,
        vr.evidence, vr.reason, vr.proof_documents, vr.status, vr.rejection_reason,
        vr.reviewer_id, vr.reviewed_at, vr.created_at, vr.updated_at,
        vr.info_request_message, vr.info_requested_at, vr.info_requested_by,
        vr.applicant_response, vr.applicant_responded_at
    FROM chatty.verification_requests vr
    JOIN chatty.profiles p ON p.id = vr.user_id
    WHERE (chatty.is_moderator(auth.uid()) OR chatty.is_super_admin(auth.uid()))
      AND (p_status IS NULL OR p_status = '' OR vr.status = p_status)
    ORDER BY vr.created_at ASC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200);
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_verification_requests(TEXT, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_verification_requests(TEXT, INTEGER)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Multilingual hashtags (Unicode-aware, URL-safe extraction)
-- ----------------------------------------------------------------------------
-- Hashtags allow letters and digits in any script (Arabic, Cyrillic, Latin,
-- etc.) plus underscore, with the same 1..50 character limit.
ALTER TABLE chatty.hashtags DROP CONSTRAINT IF EXISTS hashtags_tag_check;
ALTER TABLE chatty.hashtags
    ADD CONSTRAINT hashtags_tag_check
    CHECK (tag = lower(tag) AND tag ~ '^[[:alnum:]_]{1,50}$');

-- Extract hashtags from text. A hashtag must start at the beginning of the
-- text or after a character that is not alphanumeric, underscore, '/', '#'
-- or '=', so URLs and mid-word '#' characters are ignored.
CREATE OR REPLACE FUNCTION chatty.extract_hashtags(p_text TEXT)
RETURNS SETOF TEXT
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT DISTINCT lower(m[1])
    FROM regexp_matches(
        COALESCE(p_text, ''),
        '(?:^|[^[:alnum:]_/#=])#([[:alnum:]_]{1,50})',
        'g'
    ) AS m;
$$;
REVOKE EXECUTE ON FUNCTION chatty.extract_hashtags(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.extract_hashtags(TEXT)
    TO postgres, anon, authenticated, service_role;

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

    FOR v_tag IN SELECT chatty.extract_hashtags(NEW.content)
    LOOP
        INSERT INTO chatty.hashtags (tag) VALUES (v_tag)
        ON CONFLICT (tag) DO NOTHING;
        SELECT id INTO v_tag_id FROM chatty.hashtags WHERE tag = v_tag;
        IF v_tag_id IS NOT NULL THEN
            INSERT INTO chatty.post_hashtags (post_id, hashtag_id)
            VALUES (NEW.id, v_tag_id)
            ON CONFLICT DO NOTHING;
        END IF;
    END LOOP;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_post_hashtags() FROM PUBLIC;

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
    FOR v_tag IN SELECT chatty.extract_hashtags(NEW.caption)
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

-- ----------------------------------------------------------------------------
-- 3. Hashtag results and popularity/trending RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.get_hashtag_posts(
    p_hashtag TEXT,
    p_limit INTEGER DEFAULT 20,
    p_offset INTEGER DEFAULT 0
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
    WITH params AS (
        SELECT lower(ltrim(btrim(COALESCE(p_hashtag, '')), '#')) AS tag,
               LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100) AS page_size,
               GREATEST(COALESCE(p_offset, 0), 0) AS page_offset
    )
    SELECT
        po.id,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE po.author_id END,
        po.content, po.visibility, po.community_id, po.repost_of, po.quoted_post_id,
        po.link_url, po.link_title, po.link_description, po.link_image, po.location,
        po.likes_count, po.comments_count, po.reposts_count,
        po.created_at, po.updated_at, po.edited_at,
        po.is_hidden, po.is_archived, po.is_anonymous, po.shares_count,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.username END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.display_name END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.avatar_url END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE pr.verified END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE pr.is_private END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE COALESCE(pr.is_vip, FALSE) END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.vip_title END
    FROM chatty.posts po
    JOIN chatty.profiles pr ON pr.id = po.author_id
    CROSS JOIN params
    WHERE auth.uid() IS NOT NULL
      AND params.tag <> ''
      AND chatty.can_view_post(po.id, auth.uid())
      AND po.is_hidden = FALSE
      AND EXISTS (
          SELECT 1 FROM chatty.post_hashtags ph
          JOIN chatty.hashtags h ON h.id = ph.hashtag_id
          WHERE ph.post_id = po.id AND h.tag = params.tag
      )
    ORDER BY po.created_at DESC, po.id DESC
    LIMIT (SELECT page_size FROM params)
    OFFSET (SELECT page_offset FROM params);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_hashtag_posts(TEXT, INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_hashtag_posts(TEXT, INTEGER, INTEGER)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_hashtag_overview(p_hashtag TEXT)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_tag TEXT := lower(ltrim(btrim(COALESCE(p_hashtag, '')), '#'));
    v_post_count BIGINT := 0;
    v_short_count BIGINT := 0;
    v_week_count BIGINT := 0;
    v_rank BIGINT;
    v_trending_score NUMERIC := 0;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT COUNT(*) INTO v_post_count
    FROM chatty.post_hashtags ph
    JOIN chatty.hashtags h ON h.id = ph.hashtag_id
    JOIN chatty.posts po ON po.id = ph.post_id
    WHERE h.tag = v_tag
      AND po.is_hidden = FALSE
      AND chatty.can_view_post(po.id, auth.uid());

    SELECT COUNT(*) INTO v_short_count
    FROM chatty.short_hashtags sh
    JOIN chatty.hashtags h ON h.id = sh.hashtag_id
    JOIN chatty.shorts s ON s.id = sh.short_id
    WHERE h.tag = v_tag
      AND s.is_hidden = FALSE
      AND chatty.can_view_short(s.id, auth.uid());

    SELECT
        (SELECT COUNT(*)
           FROM chatty.post_hashtags ph
           JOIN chatty.hashtags h ON h.id = ph.hashtag_id
           JOIN chatty.posts po ON po.id = ph.post_id
          WHERE h.tag = v_tag AND po.is_hidden = FALSE
            AND po.created_at > NOW() - INTERVAL '7 days'
            AND chatty.can_view_post(po.id, auth.uid()))
        +
        (SELECT COUNT(*)
           FROM chatty.short_hashtags sh
           JOIN chatty.hashtags h ON h.id = sh.hashtag_id
           JOIN chatty.shorts s ON s.id = sh.short_id
          WHERE h.tag = v_tag AND s.is_hidden = FALSE
            AND s.created_at > NOW() - INTERVAL '7 days'
            AND chatty.can_view_short(s.id, auth.uid()))
      INTO v_week_count;

    v_trending_score := v_week_count * 3 + (v_post_count + v_short_count);

    -- Rank by 7-day activity among hashtags visible to the viewer.
    WITH recent AS (
        SELECT h.tag, COUNT(*) AS recent_count
        FROM (
            SELECT ph.hashtag_id, po.created_at
            FROM chatty.post_hashtags ph
            JOIN chatty.posts po ON po.id = ph.post_id
            WHERE po.is_hidden = FALSE
              AND po.created_at > NOW() - INTERVAL '7 days'
              AND chatty.can_view_post(po.id, auth.uid())
            UNION ALL
            SELECT sh.hashtag_id, s.created_at
            FROM chatty.short_hashtags sh
            JOIN chatty.shorts s ON s.id = sh.short_id
            WHERE s.is_hidden = FALSE
              AND s.created_at > NOW() - INTERVAL '7 days'
              AND chatty.can_view_short(s.id, auth.uid())
        ) activity
        JOIN chatty.hashtags h ON h.id = activity.hashtag_id
        GROUP BY h.tag
    ), ranked AS (
        SELECT tag, RANK() OVER (ORDER BY recent_count DESC, tag ASC) AS r
        FROM recent
    )
    SELECT r INTO v_rank FROM ranked WHERE tag = v_tag;

    RETURN jsonb_build_object(
        'tag', v_tag,
        'post_count', v_post_count,
        'short_count', v_short_count,
        'total_count', v_post_count + v_short_count,
        'weekly_count', v_week_count,
        'trending_score', v_trending_score,
        'rank', v_rank
    );
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_hashtag_overview(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_hashtag_overview(TEXT)
    TO postgres, authenticated, service_role;

-- Trending hashtags should include Short captions as well as posts.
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
    WITH bounds AS (
        SELECT LEAST(GREATEST(COALESCE(p_limit, 10), 1), 50) AS page_size,
               make_interval(hours => LEAST(GREATEST(COALESCE(p_window_hours, 168), 1), 720)) AS window
    )
    SELECT h.tag, COUNT(*)::BIGINT AS post_count
    FROM (
        SELECT ph.hashtag_id, po.created_at
        FROM chatty.post_hashtags ph
        JOIN chatty.posts po ON po.id = ph.post_id
        WHERE po.is_hidden = FALSE
          AND auth.uid() IS NOT NULL
          AND chatty.can_view_post(po.id, auth.uid())
        UNION ALL
        SELECT sh.hashtag_id, s.created_at
        FROM chatty.short_hashtags sh
        JOIN chatty.shorts s ON s.id = sh.short_id
        WHERE s.is_hidden = FALSE
          AND auth.uid() IS NOT NULL
          AND chatty.can_view_short(s.id, auth.uid())
    ) activity
    JOIN chatty.hashtags h ON h.id = activity.hashtag_id
    CROSS JOIN bounds
    WHERE activity.created_at > NOW() - bounds.window
    GROUP BY h.tag
    ORDER BY post_count DESC, h.tag ASC
    LIMIT (SELECT page_size FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.trending_hashtags(INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.trending_hashtags(INTEGER, INTEGER)
    TO postgres, authenticated, service_role;
