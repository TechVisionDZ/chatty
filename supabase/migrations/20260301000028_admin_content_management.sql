-- ============================================================================
-- Migration: 20260301000028_admin_content_management.sql
-- Description:
--   * Administrative content inventory across posts, comments, stories,
--     shorts, messages, pages, communities, marketplace listings and jobs.
--   * Administrative editing of user-generated text with validation + audit.
--   * Permanent content deletion requiring explicit confirmation, separate
--     from reversible hiding already provided by moderate_set_content_hidden.
--   * Private message bodies are never exposed through the admin inventory;
--     they can only be hidden/deleted by id with an audit trail.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Admin content listing
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.admin_list_content(
    p_target_type TEXT DEFAULT NULL,
    p_query TEXT DEFAULT NULL,
    p_include_hidden BOOLEAN DEFAULT TRUE,
    p_limit INTEGER DEFAULT 100
)
RETURNS TABLE (
    id UUID,
    target_type TEXT,
    author_id UUID,
    author_username VARCHAR(30),
    preview TEXT,
    is_hidden BOOLEAN,
    created_at TIMESTAMPTZ,
    details JSONB
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH params AS (
        SELECT
            NULLIF(lower(btrim(COALESCE(p_target_type, ''))), '') AS type_filter,
            NULLIF(btrim(COALESCE(p_query, '')), '') AS term,
            LEAST(GREATEST(COALESCE(p_limit, 100), 1), 200) AS page_size
    ), items AS (
        SELECT po.id, 'post'::TEXT AS target_type, po.author_id, pr.username,
               left(po.content, 200) AS preview, po.is_hidden, po.created_at,
               jsonb_build_object('community_id', po.community_id, 'page_id', po.page_id)
                   AS details,
               po.content AS body
        FROM chatty.posts po JOIN chatty.profiles pr ON pr.id = po.author_id
        UNION ALL
        SELECT co.id, 'comment', co.author_id, pr.username,
               left(co.content, 200), co.is_hidden, co.created_at,
               jsonb_build_object('post_id', co.post_id, 'parent_id', co.parent_id),
               co.content
        FROM chatty.comments co JOIN chatty.profiles pr ON pr.id = co.author_id
        UNION ALL
        SELECT st.id, 'story', st.author_id, pr.username,
               left(COALESCE(st.caption, st.url), 200), st.is_hidden, st.created_at,
               jsonb_build_object('media_type', st.media_type, 'expires_at', st.expires_at),
               COALESCE(st.caption, '')
        FROM chatty.stories st JOIN chatty.profiles pr ON pr.id = st.author_id
        UNION ALL
        SELECT s.id, 'short', s.author_id, pr.username,
               left(COALESCE(s.caption, s.video_url), 200), s.is_hidden, s.created_at,
               jsonb_build_object('video_url', s.video_url, 'views_count', s.views_count),
               COALESCE(s.caption, '')
        FROM chatty.shorts s JOIN chatty.profiles pr ON pr.id = s.author_id
        UNION ALL
        SELECT m.id, 'message', m.sender_id, pr.username,
               '[Private message - content hidden]'::TEXT, m.is_hidden, m.created_at,
               jsonb_build_object('conversation_id', m.conversation_id,
                                  'message_type', m.message_type,
                                  'has_attachment', m.attachment_path IS NOT NULL),
               ''::TEXT
        FROM chatty.messages m JOIN chatty.profiles pr ON pr.id = m.sender_id
        UNION ALL
        SELECT pg.id, 'page', pg.owner_id, pr.username,
               left(pg.name || ' (@' || pg.username || ')', 200), pg.is_hidden, pg.created_at,
               jsonb_build_object('username', pg.username, 'verified', pg.verified),
               pg.name || ' ' || COALESCE(pg.description, '')
        FROM chatty.pages pg JOIN chatty.profiles pr ON pr.id = pg.owner_id
        UNION ALL
        SELECT cm.id, 'community', cm.owner_id, pr.username,
               left(cm.name || ' (/' || cm.slug || ')', 200), cm.is_private, cm.created_at,
               jsonb_build_object('slug', cm.slug, 'is_private', cm.is_private,
                                  'members_count', cm.members_count),
               cm.name || ' ' || COALESCE(cm.description, '')
        FROM chatty.communities cm JOIN chatty.profiles pr ON pr.id = cm.owner_id
        UNION ALL
        SELECT l.id, 'marketplace_listing', l.seller_id, pr.username,
               left(l.title || ' - ' || COALESCE(l.description, ''), 200), l.is_hidden, l.created_at,
               jsonb_build_object('price', l.price, 'currency', l.currency, 'status', l.status),
               l.title || ' ' || l.description
        FROM chatty.marketplace_listings l JOIN chatty.profiles pr ON pr.id = l.seller_id
        UNION ALL
        SELECT j.id, 'job', j.employer_id, pr.username,
               left(j.title || ' @ ' || j.company_name, 200), j.is_hidden, j.created_at,
               jsonb_build_object('company_name', j.company_name, 'status', j.status),
               j.title || ' ' || j.company_name || ' ' || j.description
        FROM chatty.jobs j JOIN chatty.profiles pr ON pr.id = j.employer_id
    )
    SELECT i.id, i.target_type, i.author_id, i.username, i.preview, i.is_hidden,
           i.created_at, i.details
    FROM items i
    CROSS JOIN params
    WHERE chatty.is_admin(auth.uid())
      AND (params.type_filter IS NULL OR params.type_filter = 'all'
           OR i.target_type = params.type_filter)
      AND (COALESCE(p_include_hidden, TRUE) OR i.is_hidden = FALSE)
      AND (
          params.term IS NULL
          OR i.preview ILIKE '%' || replace(replace(replace(params.term, '\', '\\'), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
          OR i.body ILIKE '%' || replace(replace(replace(params.term, '\', '\\'), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
      )
    ORDER BY i.created_at DESC
    LIMIT (SELECT page_size FROM params);
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_list_content(TEXT, TEXT, BOOLEAN, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_list_content(TEXT, TEXT, BOOLEAN, INTEGER)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Administrative content editing (non-message types only)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.admin_edit_content(
    p_target_type TEXT,
    p_target_id UUID,
    p_payload JSONB,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_type TEXT := lower(btrim(COALESCE(p_target_type, '')));
    v_payload JSONB := COALESCE(p_payload, '{}'::jsonb);
    v_before JSONB;
    v_after JSONB;
    v_text TEXT;
    v_num NUMERIC;
    v_updated INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_target_id IS NULL OR jsonb_typeof(v_payload) <> 'object' THEN
        RAISE EXCEPTION 'Invalid edit request' USING ERRCODE = '22023';
    END IF;
    IF v_type = 'message' THEN
        RAISE EXCEPTION 'Private messages cannot be edited by administrators' USING ERRCODE = '42501';
    END IF;

    IF v_type = 'post' THEN
        SELECT jsonb_build_object('content', content) INTO v_before
        FROM chatty.posts WHERE id = p_target_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002'; END IF;
        IF v_payload ? 'content' THEN
            v_text := btrim(COALESCE(v_payload->>'content', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 2000 THEN
                RAISE EXCEPTION 'Post content must be between 1 and 2000 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.posts SET content = v_text, edited_at = NOW(), updated_at = NOW()
            WHERE id = p_target_id;
        END IF;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
        SELECT jsonb_build_object('content', content) INTO v_after
        FROM chatty.posts WHERE id = p_target_id;

    ELSIF v_type = 'comment' THEN
        SELECT jsonb_build_object('content', content) INTO v_before
        FROM chatty.comments WHERE id = p_target_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002'; END IF;
        IF v_payload ? 'content' THEN
            v_text := btrim(COALESCE(v_payload->>'content', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 1000 THEN
                RAISE EXCEPTION 'Comment content must be between 1 and 1000 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.comments SET content = v_text, edited_at = NOW(), updated_at = NOW()
            WHERE id = p_target_id;
        END IF;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
        SELECT jsonb_build_object('content', content) INTO v_after
        FROM chatty.comments WHERE id = p_target_id;

    ELSIF v_type = 'story' THEN
        SELECT jsonb_build_object('caption', caption) INTO v_before
        FROM chatty.stories WHERE id = p_target_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002'; END IF;
        IF v_payload ? 'caption' THEN
            v_text := NULLIF(btrim(COALESCE(v_payload->>'caption', '')), '');
            IF v_text IS NOT NULL AND char_length(v_text) > 300 THEN
                RAISE EXCEPTION 'Story caption must be at most 300 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.stories SET caption = v_text WHERE id = p_target_id;
        END IF;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
        SELECT jsonb_build_object('caption', caption) INTO v_after
        FROM chatty.stories WHERE id = p_target_id;

    ELSIF v_type = 'short' THEN
        SELECT jsonb_build_object('caption', caption) INTO v_before
        FROM chatty.shorts WHERE id = p_target_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002'; END IF;
        IF v_payload ? 'caption' THEN
            v_text := NULLIF(btrim(COALESCE(v_payload->>'caption', '')), '');
            IF v_text IS NOT NULL AND char_length(v_text) > 2200 THEN
                RAISE EXCEPTION 'Short caption must be at most 2200 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.shorts SET caption = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
        SELECT jsonb_build_object('caption', caption) INTO v_after
        FROM chatty.shorts WHERE id = p_target_id;

    ELSIF v_type = 'page' THEN
        SELECT jsonb_build_object('name', name, 'description', description) INTO v_before
        FROM chatty.pages WHERE id = p_target_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002'; END IF;
        IF v_payload ? 'name' THEN
            v_text := btrim(COALESCE(v_payload->>'name', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 120 THEN
                RAISE EXCEPTION 'Page name must be between 1 and 120 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.pages SET name = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'description' THEN
            v_text := NULLIF(btrim(COALESCE(v_payload->>'description', '')), '');
            IF v_text IS NOT NULL AND char_length(v_text) > 2000 THEN
                RAISE EXCEPTION 'Page description must be at most 2000 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.pages SET description = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
        SELECT jsonb_build_object('name', name, 'description', description) INTO v_after
        FROM chatty.pages WHERE id = p_target_id;

    ELSIF v_type = 'community' THEN
        SELECT jsonb_build_object('name', name, 'description', description, 'rules', rules) INTO v_before
        FROM chatty.communities WHERE id = p_target_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002'; END IF;
        IF v_payload ? 'name' THEN
            v_text := btrim(COALESCE(v_payload->>'name', ''));
            IF char_length(v_text) < 2 OR char_length(v_text) > 80 THEN
                RAISE EXCEPTION 'Community name must be between 2 and 80 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.communities SET name = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'description' THEN
            v_text := NULLIF(btrim(COALESCE(v_payload->>'description', '')), '');
            IF v_text IS NOT NULL AND char_length(v_text) > 1000 THEN
                RAISE EXCEPTION 'Community description must be at most 1000 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.communities SET description = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'rules' THEN
            v_text := NULLIF(btrim(COALESCE(v_payload->>'rules', '')), '');
            IF v_text IS NOT NULL AND char_length(v_text) > 5000 THEN
                RAISE EXCEPTION 'Community rules must be at most 5000 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.communities SET rules = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
        SELECT jsonb_build_object('name', name, 'description', description, 'rules', rules) INTO v_after
        FROM chatty.communities WHERE id = p_target_id;

    ELSIF v_type = 'marketplace_listing' THEN
        SELECT jsonb_build_object('title', title, 'description', description,
                                  'category', category, 'price', price, 'currency', currency)
          INTO v_before
        FROM chatty.marketplace_listings WHERE id = p_target_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002'; END IF;
        IF v_payload ? 'title' THEN
            v_text := btrim(COALESCE(v_payload->>'title', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 150 THEN
                RAISE EXCEPTION 'Listing title must be between 1 and 150 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.marketplace_listings SET title = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'description' THEN
            v_text := btrim(COALESCE(v_payload->>'description', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 5000 THEN
                RAISE EXCEPTION 'Listing description must be between 1 and 5000 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.marketplace_listings SET description = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'category' THEN
            v_text := btrim(COALESCE(v_payload->>'category', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 60 THEN
                RAISE EXCEPTION 'Listing category must be between 1 and 60 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.marketplace_listings SET category = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'price' THEN
            BEGIN
                v_num := (v_payload->>'price')::NUMERIC;
            EXCEPTION WHEN others THEN
                RAISE EXCEPTION 'Listing price must be a number' USING ERRCODE = '22023';
            END;
            IF v_num < 0 THEN
                RAISE EXCEPTION 'Listing price cannot be negative' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.marketplace_listings SET price = v_num, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'currency' THEN
            v_text := upper(btrim(COALESCE(v_payload->>'currency', '')));
            IF v_text !~ '^[A-Z]{3}$' THEN
                RAISE EXCEPTION 'Currency must be a three-letter code' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.marketplace_listings SET currency = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
        SELECT jsonb_build_object('title', title, 'description', description,
                                  'category', category, 'price', price, 'currency', currency)
          INTO v_after
        FROM chatty.marketplace_listings WHERE id = p_target_id;

    ELSIF v_type = 'job' THEN
        SELECT jsonb_build_object('title', title, 'company_name', company_name,
                                  'description', description, 'category', category)
          INTO v_before
        FROM chatty.jobs WHERE id = p_target_id FOR UPDATE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002'; END IF;
        IF v_payload ? 'title' THEN
            v_text := btrim(COALESCE(v_payload->>'title', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 150 THEN
                RAISE EXCEPTION 'Job title must be between 1 and 150 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.jobs SET title = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'company_name' THEN
            v_text := btrim(COALESCE(v_payload->>'company_name', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 150 THEN
                RAISE EXCEPTION 'Company name must be between 1 and 150 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.jobs SET company_name = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'description' THEN
            v_text := btrim(COALESCE(v_payload->>'description', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 8000 THEN
                RAISE EXCEPTION 'Job description must be between 1 and 8000 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.jobs SET description = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        IF v_payload ? 'category' THEN
            v_text := btrim(COALESCE(v_payload->>'category', ''));
            IF char_length(v_text) < 1 OR char_length(v_text) > 60 THEN
                RAISE EXCEPTION 'Job category must be between 1 and 60 characters' USING ERRCODE = '22023';
            END IF;
            UPDATE chatty.jobs SET category = v_text, updated_at = NOW() WHERE id = p_target_id;
        END IF;
        GET DIAGNOSTICS v_updated = ROW_COUNT;
        SELECT jsonb_build_object('title', title, 'company_name', company_name,
                                  'description', description, 'category', category)
          INTO v_after
        FROM chatty.jobs WHERE id = p_target_id;

    ELSE
        RAISE EXCEPTION 'Unsupported content type' USING ERRCODE = '22023';
    END IF;

    IF v_updated = 0 AND v_before IS NOT DISTINCT FROM v_after THEN
        RAISE EXCEPTION 'No supported changes were supplied' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'edit_content', v_type, p_target_id, NULLIF(btrim(COALESCE(p_reason, '')), ''),
            jsonb_build_object('before', v_before, 'after', v_after));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.edit_content', v_type, p_target_id,
            jsonb_build_object('reason', NULLIF(btrim(COALESCE(p_reason, '')), ''),
                               'before', v_before, 'after', v_after));

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_edit_content(TEXT, UUID, JSONB, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_edit_content(TEXT, UUID, JSONB, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Administrative permanent deletion (explicit confirmation required)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.admin_delete_content(
    p_target_type TEXT,
    p_target_id UUID,
    p_confirmation TEXT,
    p_reason TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_type TEXT := lower(btrim(COALESCE(p_target_type, '')));
    v_snapshot JSONB;
    v_author UUID;
    v_deleted INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_target_id IS NULL THEN
        RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002';
    END IF;
    IF upper(btrim(COALESCE(p_confirmation, ''))) <> 'DELETE' THEN
        RAISE EXCEPTION 'Type DELETE to confirm permanent removal' USING ERRCODE = '22023';
    END IF;

    IF v_type = 'post' THEN
        SELECT jsonb_build_object('author_id', author_id, 'preview', left(content, 200)),
               author_id
          INTO v_snapshot, v_author
        FROM chatty.posts WHERE id = p_target_id;
        DELETE FROM chatty.posts WHERE id = p_target_id;
    ELSIF v_type = 'comment' THEN
        SELECT jsonb_build_object('author_id', author_id, 'post_id', post_id,
                                  'preview', left(content, 200)), author_id
          INTO v_snapshot, v_author
        FROM chatty.comments WHERE id = p_target_id;
        DELETE FROM chatty.comments WHERE id = p_target_id;
    ELSIF v_type = 'story' THEN
        SELECT jsonb_build_object('author_id', author_id, 'preview', left(COALESCE(caption, url), 200)), author_id
          INTO v_snapshot, v_author
        FROM chatty.stories WHERE id = p_target_id;
        DELETE FROM chatty.stories WHERE id = p_target_id;
    ELSIF v_type = 'short' THEN
        SELECT jsonb_build_object('author_id', author_id, 'preview', left(COALESCE(caption, video_url), 200)), author_id
          INTO v_snapshot, v_author
        FROM chatty.shorts WHERE id = p_target_id;
        DELETE FROM chatty.shorts WHERE id = p_target_id;
    ELSIF v_type = 'message' THEN
        -- Never copy private message content into administrative logs.
        SELECT jsonb_build_object('sender_id', sender_id,
                                  'conversation_id', conversation_id,
                                  'message_type', message_type,
                                  'created_at', created_at), sender_id
          INTO v_snapshot, v_author
        FROM chatty.messages WHERE id = p_target_id;
        DELETE FROM chatty.messages WHERE id = p_target_id;
    ELSIF v_type = 'page' THEN
        SELECT jsonb_build_object('author_id', owner_id, 'name', name, 'username', username), owner_id
          INTO v_snapshot, v_author
        FROM chatty.pages WHERE id = p_target_id;
        DELETE FROM chatty.pages WHERE id = p_target_id;
    ELSIF v_type = 'community' THEN
        SELECT jsonb_build_object('author_id', owner_id, 'name', name, 'slug', slug), owner_id
          INTO v_snapshot, v_author
        FROM chatty.communities WHERE id = p_target_id;
        DELETE FROM chatty.communities WHERE id = p_target_id;
    ELSIF v_type = 'marketplace_listing' THEN
        SELECT jsonb_build_object('author_id', seller_id, 'title', title), seller_id
          INTO v_snapshot, v_author
        FROM chatty.marketplace_listings WHERE id = p_target_id;
        DELETE FROM chatty.marketplace_listings WHERE id = p_target_id;
    ELSIF v_type = 'job' THEN
        SELECT jsonb_build_object('author_id', employer_id, 'title', title, 'company_name', company_name), employer_id
          INTO v_snapshot, v_author
        FROM chatty.jobs WHERE id = p_target_id;
        DELETE FROM chatty.jobs WHERE id = p_target_id;
    ELSE
        RAISE EXCEPTION 'Unsupported content type' USING ERRCODE = '22023';
    END IF;

    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    IF v_deleted = 0 OR v_snapshot IS NULL THEN
        RAISE EXCEPTION 'Content not found' USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'delete_content', v_type, p_target_id,
            NULLIF(btrim(COALESCE(p_reason, '')), ''), v_snapshot);

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.delete_content', v_type, p_target_id,
            jsonb_build_object('reason', NULLIF(btrim(COALESCE(p_reason, '')), ''),
                               'snapshot', v_snapshot, 'author_id', v_author));

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_delete_content(TEXT, UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_delete_content(TEXT, UUID, TEXT, TEXT)
    TO postgres, authenticated, service_role;
