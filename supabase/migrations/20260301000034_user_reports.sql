-- ============================================================================
-- Migration: 20260301000034_user_reports.sql
-- Description: In-app problem reporting system and contact updates.
--   * Creates chatty.user_reports table with server-side validation and rate limiting.
--   * Provides chatty.submit_user_report() RPC with auth.uid() identity enforcement.
--   * Configures report-attachments storage bucket with 5MB max file size.
--   * Outbox pattern for server-side email dispatch to chatty@techvisiondz.com.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Table chatty.user_reports
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.user_reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    user_email TEXT NOT NULL,
    platform TEXT NOT NULL DEFAULT 'web' CHECK (platform IN ('web', 'android', 'ios')),
    app_version TEXT,
    category TEXT NOT NULL CHECK (category IN ('bug', 'account', 'security', 'abuse', 'feature', 'other')),
    subject TEXT NOT NULL CHECK (char_length(btrim(subject)) BETWEEN 3 AND 200),
    description TEXT NOT NULL CHECK (char_length(btrim(description)) BETWEEN 10 AND 5000),
    screenshot_url TEXT,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'delivered', 'failed', 'resolved')),
    recipient_email TEXT NOT NULL DEFAULT 'chatty@techvisiondz.com',
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS user_reports_user_created_idx
    ON chatty.user_reports (user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS user_reports_status_idx
    ON chatty.user_reports (status, created_at ASC);

ALTER TABLE chatty.user_reports ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users view their own reports" ON chatty.user_reports;
CREATE POLICY "Users view their own reports"
    ON chatty.user_reports FOR SELECT
    TO authenticated
    USING (user_id = auth.uid());

REVOKE ALL ON chatty.user_reports FROM anon, authenticated;
GRANT SELECT ON chatty.user_reports TO authenticated;
GRANT ALL ON chatty.user_reports TO service_role;

DROP TRIGGER IF EXISTS set_user_reports_updated_at ON chatty.user_reports;
CREATE TRIGGER set_user_reports_updated_at
    BEFORE UPDATE ON chatty.user_reports
    FOR EACH ROW EXECUTE FUNCTION chatty.set_updated_at();

-- ----------------------------------------------------------------------------
-- 2. RPC chatty.submit_user_report
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.submit_user_report(
    p_category TEXT,
    p_subject TEXT,
    p_description TEXT,
    p_platform TEXT DEFAULT 'web',
    p_app_version TEXT DEFAULT NULL,
    p_screenshot_url TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_email TEXT;
    v_category TEXT := lower(btrim(COALESCE(p_category, '')));
    v_subject TEXT := btrim(COALESCE(p_subject, ''));
    v_description TEXT := btrim(COALESCE(p_description, ''));
    v_platform TEXT := lower(btrim(COALESCE(p_platform, 'web')));
    v_app_version TEXT := NULLIF(btrim(COALESCE(p_app_version, '')), '');
    v_screenshot_url TEXT := NULLIF(btrim(COALESCE(p_screenshot_url, '')), '');
    v_hourly_count INT;
    v_report_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    -- Verify active profile
    IF NOT EXISTS (
        SELECT 1 FROM chatty.profiles p
        WHERE p.id = v_uid AND p.deactivated_at IS NULL AND NOT p.is_suspended
    ) THEN
        RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
    END IF;

    -- Validate category
    IF v_category NOT IN ('bug', 'account', 'security', 'abuse', 'feature', 'other') THEN
        RAISE EXCEPTION 'Invalid report category' USING ERRCODE = '22023';
    END IF;

    -- Validate subject & description
    IF char_length(v_subject) < 3 OR char_length(v_subject) > 200 THEN
        RAISE EXCEPTION 'Subject must be between 3 and 200 characters' USING ERRCODE = '22023';
    END IF;

    IF char_length(v_description) < 10 OR char_length(v_description) > 5000 THEN
        RAISE EXCEPTION 'Description must be between 10 and 5000 characters' USING ERRCODE = '22023';
    END IF;

    IF v_platform NOT IN ('web', 'android', 'ios') THEN
        v_platform := 'web';
    END IF;

    -- Rate limiting: Max 5 reports per hour per user
    SELECT count(*) INTO v_hourly_count
    FROM chatty.user_reports
    WHERE user_id = v_uid AND created_at > NOW() - INTERVAL '1 hour';

    IF v_hourly_count >= 5 THEN
        RAISE EXCEPTION 'Rate limit exceeded: maximum 5 reports per hour' USING ERRCODE = '42901';
    END IF;

    -- Retrieve authenticated user email from auth.users or fallback
    SELECT email INTO v_email
    FROM auth.users
    WHERE id = v_uid;

    IF v_email IS NULL OR v_email = '' THEN
        v_email := v_uid::TEXT || '@chatty.user';
    END IF;

    INSERT INTO chatty.user_reports (
        user_id, user_email, platform, app_version, category,
        subject, description, screenshot_url, status, recipient_email
    )
    VALUES (
        v_uid, v_email, v_platform, v_app_version, v_category,
        v_subject, v_description, v_screenshot_url, 'pending', 'chatty@techvisiondz.com'
    )
    RETURNING id INTO v_report_id;

    RETURN jsonb_build_object(
        'id', v_report_id,
        'status', 'submitted',
        'recipient', 'chatty@techvisiondz.com',
        'created_at', NOW()
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.submit_user_report(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.submit_user_report(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Storage bucket for report attachments
-- ----------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
    'report-attachments',
    'report-attachments',
    FALSE,
    5242880,
    ARRAY['image/jpeg', 'image/jpg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE
SET public = FALSE,
    file_size_limit = 5242880,
    allowed_mime_types = ARRAY['image/jpeg', 'image/jpg', 'image/png', 'image/webp'];

DROP POLICY IF EXISTS "Users can upload report screenshots" ON storage.objects;
CREATE POLICY "Users can upload report screenshots"
    ON storage.objects FOR INSERT
    TO authenticated
    WITH CHECK (
        bucket_id = 'report-attachments'
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    );

DROP POLICY IF EXISTS "Users can read own report screenshots" ON storage.objects;
CREATE POLICY "Users can read own report screenshots"
    ON storage.objects FOR SELECT
    TO authenticated
    USING (
        bucket_id = 'report-attachments'
        AND (storage.foldername(name))[1] = auth.uid()::TEXT
    );
