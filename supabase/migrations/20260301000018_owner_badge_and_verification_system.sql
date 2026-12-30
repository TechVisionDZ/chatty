-- ============================================================================
-- Migration: 20260301000018_owner_badge_and_verification_system.sql
-- Description: Complete Platform Owner yellow badge and blue verification system:
--   1. Reconcile the permanent platform owner to the exact supplied Auth UID.
--   2. Auto-provision the owner account and owner-created Pages with the yellow badge.
--   3. Add structured blue verification applications with admin review and audit.
--   4. Protect evidence in a private Supabase Storage bucket.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. Trusted platform owner identity for the exact supplied UID
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_existing UUID;
BEGIN
    SELECT owner_id INTO v_existing
    FROM chatty.platform_owner
    ORDER BY created_at ASC
    LIMIT 1;

    IF v_existing IS NOT NULL AND v_existing <> 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid THEN
        RAISE EXCEPTION 'Existing platform owner UID (%) conflicts with the required owner UID', v_existing
            USING ERRCODE = '42501';
    END IF;
END $$;

CREATE OR REPLACE FUNCTION chatty.is_platform_owner(check_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT check_user_id IS NOT NULL
       AND check_user_id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid
       AND EXISTS (
           SELECT 1 FROM chatty.platform_owner WHERE owner_id = check_user_id
       );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_platform_owner(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_platform_owner(UUID) TO postgres, authenticated, service_role;

-- Auto-register the exact owner when its profile is created later.
CREATE OR REPLACE FUNCTION chatty.register_platform_owner_profile()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF NEW.id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid THEN
        INSERT INTO chatty.platform_owner (owner_id)
        VALUES (NEW.id)
        ON CONFLICT (owner_id) DO NOTHING;
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.register_platform_owner_profile() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_register_platform_owner_profile ON chatty.profiles;
CREATE TRIGGER trg_register_platform_owner_profile
    AFTER INSERT ON chatty.profiles
    FOR EACH ROW
    EXECUTE FUNCTION chatty.register_platform_owner_profile();

-- Record the owner if the profile already exists.
INSERT INTO chatty.platform_owner (owner_id)
SELECT 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid
WHERE EXISTS (
    SELECT 1 FROM chatty.profiles
    WHERE id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid
)
ON CONFLICT (owner_id) DO NOTHING;

-- Keep the owner account marked as VIP/verified (yellow badge + blue verified mark).
SELECT set_config('chatty.internal_profile_write', 'on', true);
UPDATE chatty.profiles
SET is_vip = TRUE,
    vip_title = 'المالك الشخصي ل Chatty',
    verified = TRUE
WHERE id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid;
SELECT set_config('chatty.internal_profile_write', 'off', true);

-- ----------------------------------------------------------------------------
-- 1. Owner badge for Pages
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.pages
    ADD COLUMN IF NOT EXISTS is_owner_page BOOLEAN NOT NULL DEFAULT FALSE;

UPDATE chatty.pages
SET is_owner_page = TRUE
WHERE owner_id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid
   OR owner_id IN (SELECT owner_id FROM chatty.platform_owner);

CREATE OR REPLACE FUNCTION chatty.sync_page_owner_badge()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    NEW.is_owner_page := (NEW.owner_id = 'eb77603d-39d4-444f-a013-1ddbacb70312'::uuid
                          OR NEW.owner_id IN (SELECT owner_id FROM chatty.platform_owner));
    IF TG_OP = 'UPDATE' THEN
        NEW.owner_id := OLD.owner_id;
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_page_owner_badge() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_sync_page_owner_badge ON chatty.pages;
CREATE TRIGGER trg_sync_page_owner_badge
    BEFORE INSERT OR UPDATE OF owner_id ON chatty.pages
    FOR EACH ROW
    EXECUTE FUNCTION chatty.sync_page_owner_badge();

-- Extend page column protection to include the owner badge.
CREATE OR REPLACE FUNCTION chatty.protect_page_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_page_write', true) = 'on' THEN
        NEW.owner_id := OLD.owner_id;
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

-- ----------------------------------------------------------------------------
-- 2. Structured blue verification application data
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.verification_requests
    ADD COLUMN IF NOT EXISTS category TEXT,
    ADD COLUMN IF NOT EXISTS official_name TEXT,
    ADD COLUMN IF NOT EXISTS account_username TEXT,
    ADD COLUMN IF NOT EXISTS identification_info TEXT,
    ADD COLUMN IF NOT EXISTS evidence JSONB NOT NULL DEFAULT '[]'::jsonb,
    ADD COLUMN IF NOT EXISTS reason TEXT,
    ADD COLUMN IF NOT EXISTS reviewer_id UUID REFERENCES chatty.profiles(id),
    ADD COLUMN IF NOT EXISTS reviewed_at TIMESTAMPTZ;

ALTER TABLE chatty.verification_requests
    DROP CONSTRAINT IF EXISTS verification_requests_category_check;
ALTER TABLE chatty.verification_requests
    ADD CONSTRAINT verification_requests_category_check
    CHECK (
        category IS NULL OR category IN (
            'public_figure', 'content_creator', 'artist', 'journalist',
            'business_or_brand', 'organization', 'other'
        )
    );

CREATE OR REPLACE FUNCTION chatty.submit_verification_request(
    p_target_type TEXT,
    p_target_id UUID,
    p_proof_documents TEXT DEFAULT '',
    p_category TEXT DEFAULT NULL,
    p_official_name TEXT DEFAULT NULL,
    p_account_username TEXT DEFAULT NULL,
    p_identification_info TEXT DEFAULT NULL,
    p_evidence JSONB DEFAULT '[]'::jsonb,
    p_reason TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_proof TEXT := btrim(COALESCE(p_proof_documents, ''));
    v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
    v_request_id UUID;
    v_evidence JSONB := COALESCE(p_evidence, '[]'::jsonb);
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF p_target_type NOT IN ('profile', 'page') THEN
        RAISE EXCEPTION 'Invalid verification target' USING ERRCODE = '22023';
    END IF;
    IF p_category IS NOT NULL AND p_category NOT IN (
        'public_figure', 'content_creator', 'artist', 'journalist',
        'business_or_brand', 'organization', 'other'
    ) THEN
        RAISE EXCEPTION 'Invalid verification category' USING ERRCODE = '22023';
    END IF;
    IF jsonb_typeof(v_evidence) <> 'array' THEN
        RAISE EXCEPTION 'Evidence must be a JSON array' USING ERRCODE = '22023';
    END IF;
    IF v_proof = '' AND v_reason IS NULL AND jsonb_array_length(v_evidence) = 0 THEN
        RAISE EXCEPTION 'Verification proof is required' USING ERRCODE = '22023';
    END IF;
    IF char_length(v_proof) > 2000 THEN
        RAISE EXCEPTION 'Verification proof must be at most 2000 characters' USING ERRCODE = '22023';
    END IF;

    IF p_target_type = 'profile' THEN
        IF p_target_id IS NULL OR p_target_id <> v_uid THEN
            RAISE EXCEPTION 'You can only request verification for your own profile' USING ERRCODE = '42501';
        END IF;
    ELSE
        IF p_target_id IS NULL OR NOT EXISTS (
            SELECT 1 FROM chatty.pages p
            WHERE p.id = p_target_id AND (p.owner_id = v_uid OR chatty.page_role(p_target_id, v_uid) IN ('owner', 'admin'))
        ) THEN
            RAISE EXCEPTION 'Only page owners and admins can request page verification' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF EXISTS (
        SELECT 1 FROM chatty.verification_requests
        WHERE target_type = p_target_type AND target_id = p_target_id AND status = 'pending'
    ) THEN
        RAISE EXCEPTION 'A verification request is already pending for this target' USING ERRCODE = '23505';
    END IF;

    INSERT INTO chatty.verification_requests (
        user_id, target_type, target_id, proof_documents, category,
        official_name, account_username, identification_info, evidence, reason
    )
    VALUES (
        v_uid, p_target_type, p_target_id, NULLIF(v_proof, ''), p_category,
        NULLIF(btrim(COALESCE(p_official_name, '')), ''),
        NULLIF(btrim(COALESCE(p_account_username, '')), ''),
        NULLIF(btrim(COALESCE(p_identification_info, '')), ''),
        v_evidence, v_reason
    )
    RETURNING id INTO v_request_id;
    RETURN v_request_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.submit_verification_request(TEXT, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.submit_verification_request(TEXT, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, JSONB, TEXT)
    TO postgres, authenticated, service_role;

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
    IF v_req.status <> 'pending' THEN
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
    ELSE
        IF NULLIF(btrim(COALESCE(p_rejection_reason, '')), '') IS NULL THEN
            RAISE EXCEPTION 'Rejection reason is required' USING ERRCODE = '22023';
        END IF;
        UPDATE chatty.verification_requests
           SET status = 'rejected',
               rejection_reason = NULLIF(btrim(COALESCE(p_rejection_reason, '')), ''),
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

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.review_verification_request(UUID, BOOLEAN, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.review_verification_request(UUID, BOOLEAN, TEXT)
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
    updated_at TIMESTAMPTZ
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
        vr.reviewer_id, vr.reviewed_at, vr.created_at, vr.updated_at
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
-- 3. Private evidence storage
-- ----------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'verification-evidence',
    'verification-evidence',
    FALSE,
    10485760,
    ARRAY['image/jpeg', 'image/png', 'application/pdf']
)
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "Users can upload their own verification evidence" ON storage.objects;
CREATE POLICY "Users can upload their own verification evidence"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (
        bucket_id = 'verification-evidence'
        AND (storage.foldername(name))[1] = auth.uid()::text
    );

DROP POLICY IF EXISTS "Users can read their own verification evidence" ON storage.objects;
CREATE POLICY "Users can read their own verification evidence"
    ON storage.objects FOR SELECT
    TO authenticated
    USING (
        bucket_id = 'verification-evidence'
        AND (
            (storage.foldername(name))[1] = auth.uid()::text
            OR chatty.is_moderator(auth.uid())
            OR chatty.is_super_admin(auth.uid())
        )
    );

DROP POLICY IF EXISTS "Moderators can read all verification evidence" ON storage.objects;
-- (covered by the SELECT policy above)

REVOKE ALL ON storage.objects FROM anon;
