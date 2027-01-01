-- ============================================================================
-- Migration: 20260301000031_fcm_notification_delivery.sql
-- Description:
--   Firebase Cloud Messaging (FCM) delivery architecture.
--   * Extends chatty.device_tokens (migration 13) with device metadata.
--   * Adds auth-derived RPCs for token registration/management so a client
--     can never register a token against another user's account.
--   * Adds chatty.push_deliveries outbox with deduplication per notification,
--     retry/backoff metadata and claim/complete RPCs for the server-only
--     dispatch Edge Function.
--   * Enqueues deliveries only when the user enabled push notifications,
--     did not disable the notification category, and is not deactivated or
--     suspended.
--
--   No Firebase credentials are stored in the database. Delivery is performed
--   by the `fcm-dispatch` Supabase Edge Function using server-side secrets.
--
-- Prerequisites:
--   Migration 20260301000011_notifications.sql and
--   migration 20260301000013_push_device_tokens.sql must be applied first.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Device token metadata
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.device_tokens
    ADD COLUMN IF NOT EXISTS device_id TEXT,
    ADD COLUMN IF NOT EXISTS app_version TEXT,
    ADD COLUMN IF NOT EXISTS locale TEXT,
    ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

ALTER TABLE chatty.device_tokens DROP CONSTRAINT IF EXISTS device_tokens_device_id_length;
ALTER TABLE chatty.device_tokens
    ADD CONSTRAINT device_tokens_device_id_length
    CHECK (device_id IS NULL OR char_length(device_id) BETWEEN 1 AND 128);

ALTER TABLE chatty.device_tokens DROP CONSTRAINT IF EXISTS device_tokens_app_version_length;
ALTER TABLE chatty.device_tokens
    ADD CONSTRAINT device_tokens_app_version_length
    CHECK (app_version IS NULL OR char_length(app_version) BETWEEN 1 AND 64);

ALTER TABLE chatty.device_tokens DROP CONSTRAINT IF EXISTS device_tokens_locale_length;
ALTER TABLE chatty.device_tokens
    ADD CONSTRAINT device_tokens_locale_length
    CHECK (locale IS NULL OR char_length(locale) BETWEEN 2 AND 35);

CREATE INDEX IF NOT EXISTS device_tokens_user_updated_idx
    ON chatty.device_tokens (user_id, updated_at DESC);

-- ----------------------------------------------------------------------------
-- 2. Token management RPCs (owner is always derived from auth.uid())
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.register_device_token(
    p_platform TEXT,
    p_token TEXT,
    p_device_id TEXT DEFAULT NULL,
    p_app_version TEXT DEFAULT NULL,
    p_locale TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_platform TEXT := lower(btrim(COALESCE(p_platform, '')));
    v_token TEXT := btrim(COALESCE(p_token, ''));
    v_device_id TEXT := NULLIF(left(btrim(COALESCE(p_device_id, '')), 128), '');
    v_app_version TEXT := NULLIF(left(btrim(COALESCE(p_app_version, '')), 64), '');
    v_locale TEXT := NULLIF(left(btrim(COALESCE(p_locale, '')), 35), '');
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM chatty.profiles p
        WHERE p.id = v_uid
          AND p.deactivated_at IS NULL
          AND NOT p.is_suspended
    ) THEN
        RAISE EXCEPTION 'Account is not active' USING ERRCODE = '42501';
    END IF;

    IF v_platform NOT IN ('android', 'ios', 'web') THEN
        RAISE EXCEPTION 'Unsupported push platform' USING ERRCODE = '22023';
    END IF;

    IF char_length(v_token) < 20 OR char_length(v_token) > 4096 OR v_token ~ '\s' THEN
        RAISE EXCEPTION 'Invalid device token' USING ERRCODE = '22023';
    END IF;

    -- A physical device/browser token can only belong to one account at a time.
    -- On conflict (same platform + token) ownership transfers to the currently
    -- authenticated user, preventing the previous account from receiving pushes
    -- on a device where another account has just signed in.
    INSERT INTO chatty.device_tokens (
        user_id, platform, token, device_id, app_version, locale,
        created_at, updated_at, last_seen_at
    )
    VALUES (
        v_uid, v_platform, v_token, v_device_id, v_app_version, v_locale,
        NOW(), NOW(), NOW()
    )
    ON CONFLICT (platform, token) DO UPDATE
    SET user_id = EXCLUDED.user_id,
        device_id = EXCLUDED.device_id,
        app_version = EXCLUDED.app_version,
        locale = EXCLUDED.locale,
        updated_at = NOW(),
        last_seen_at = NOW()
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.register_device_token(TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.register_device_token(TEXT, TEXT, TEXT, TEXT, TEXT)
    TO authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.unregister_device_token(
    p_token TEXT,
    p_platform TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_token TEXT := btrim(COALESCE(p_token, ''));
    v_platform TEXT := NULLIF(lower(btrim(COALESCE(p_platform, ''))), '');
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    IF v_token = '' THEN
        RETURN FALSE;
    END IF;

    DELETE FROM chatty.device_tokens
    WHERE user_id = v_uid
      AND token = v_token
      AND (v_platform IS NULL OR platform = v_platform);

    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.unregister_device_token(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.unregister_device_token(TEXT, TEXT)
    TO authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_my_device_tokens()
RETURNS TABLE (
    id UUID,
    platform TEXT,
    device_id TEXT,
    app_version TEXT,
    locale TEXT,
    token_suffix TEXT,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    last_seen_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    RETURN QUERY
    SELECT dt.id,
           dt.platform,
           dt.device_id,
           dt.app_version,
           dt.locale,
           right(dt.token, 6) AS token_suffix,
           dt.created_at,
           dt.updated_at,
           dt.last_seen_at
    FROM chatty.device_tokens dt
    WHERE dt.user_id = v_uid
    ORDER BY dt.updated_at DESC;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_my_device_tokens() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_my_device_tokens()
    TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Server-side delivery outbox
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.push_deliveries (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    notification_id UUID NOT NULL UNIQUE
        REFERENCES chatty.notifications(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'sent', 'failed', 'skipped')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    max_attempts INTEGER NOT NULL DEFAULT 5 CHECK (max_attempts >= 1),
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    locked_until TIMESTAMPTZ,
    last_error TEXT,
    sent_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS push_deliveries_pending_idx
    ON chatty.push_deliveries (next_attempt_at, created_at)
    WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS push_deliveries_user_idx
    ON chatty.push_deliveries (user_id);

ALTER TABLE chatty.push_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.push_deliveries FROM anon, authenticated;
GRANT ALL ON chatty.push_deliveries TO service_role;

DROP TRIGGER IF EXISTS set_push_deliveries_updated_at ON chatty.push_deliveries;
CREATE TRIGGER set_push_deliveries_updated_at
    BEFORE UPDATE ON chatty.push_deliveries
    FOR EACH ROW EXECUTE FUNCTION chatty.set_updated_at();

-- ----------------------------------------------------------------------------
-- 4. Enqueue on in-app notification insert / dedupe refresh
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.enqueue_push_delivery()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_push_enabled BOOLEAN;
    v_group_enabled BOOLEAN;
    v_account_blocked BOOLEAN;
BEGIN
    IF NEW.user_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT COALESCE(up.push_notifications, FALSE)
    INTO v_push_enabled
    FROM chatty.user_preferences up
    WHERE up.user_id = NEW.user_id;
    IF NOT COALESCE(v_push_enabled, FALSE) THEN
        RETURN NEW;
    END IF;

    SELECT COALESCE(np.enabled, TRUE)
    INTO v_group_enabled
    FROM chatty.notification_preferences np
    WHERE np.user_id = NEW.user_id
      AND np.group_type = NEW.group_type;
    IF NOT COALESCE(v_group_enabled, TRUE) THEN
        RETURN NEW;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM chatty.profiles p
        WHERE p.id = NEW.user_id
          AND (p.deactivated_at IS NOT NULL OR p.is_suspended)
    ) INTO v_account_blocked;
    IF v_account_blocked THEN
        RETURN NEW;
    END IF;

    INSERT INTO chatty.push_deliveries (notification_id, user_id)
    VALUES (NEW.id, NEW.user_id)
    ON CONFLICT (notification_id) DO UPDATE
    SET status = 'pending',
        attempts = 0,
        next_attempt_at = NOW(),
        locked_until = NULL,
        last_error = NULL,
        sent_at = NULL,
        updated_at = NOW();

    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.enqueue_push_delivery() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_notification_enqueue_push ON chatty.notifications;
CREATE TRIGGER on_notification_enqueue_push
    AFTER INSERT OR UPDATE OF created_at ON chatty.notifications
    FOR EACH ROW EXECUTE FUNCTION chatty.enqueue_push_delivery();

-- ----------------------------------------------------------------------------
-- 5. Service-role queue RPCs used by the fcm-dispatch Edge Function
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.claim_push_deliveries(p_limit INTEGER DEFAULT 50)
RETURNS TABLE (
    delivery_id UUID,
    notification_id UUID,
    user_id UUID,
    attempts INTEGER,
    max_attempts INTEGER
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_limit INTEGER := GREATEST(1, LEAST(COALESCE(p_limit, 50), 100));
BEGIN
    RETURN QUERY
    WITH candidates AS (
        SELECT d.id
        FROM chatty.push_deliveries d
        WHERE d.status = 'pending'
          AND d.next_attempt_at <= NOW()
          AND (d.locked_until IS NULL OR d.locked_until < NOW())
        ORDER BY d.next_attempt_at ASC, d.created_at ASC
        FOR UPDATE SKIP LOCKED
        LIMIT v_limit
    )
    UPDATE chatty.push_deliveries d
    SET locked_until = NOW() + INTERVAL '2 minutes',
        updated_at = NOW()
    FROM candidates c
    WHERE d.id = c.id
    RETURNING d.id,
              d.notification_id,
              d.user_id,
              d.attempts,
              d.max_attempts;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.claim_push_deliveries(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.claim_push_deliveries(INTEGER)
    TO postgres, service_role;

CREATE OR REPLACE FUNCTION chatty.complete_push_delivery(
    p_delivery_id UUID,
    p_status TEXT,
    p_error TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF p_status NOT IN ('sent', 'failed', 'skipped') THEN
        RAISE EXCEPTION 'Invalid push delivery status' USING ERRCODE = '22023';
    END IF;

    UPDATE chatty.push_deliveries d
    SET attempts = d.attempts + 1,
        status = CASE
            WHEN p_status = 'failed' AND d.attempts + 1 >= d.max_attempts THEN 'failed'
            ELSE p_status
        END,
        last_error = left(COALESCE(p_error, ''), 1000),
        sent_at = CASE WHEN p_status = 'sent' THEN NOW() ELSE d.sent_at END,
        next_attempt_at = CASE
            WHEN p_status = 'failed' AND d.attempts + 1 < d.max_attempts
                THEN NOW() + make_interval(mins => POWER(2, LEAST(d.attempts, 5))::INTEGER)
            ELSE d.next_attempt_at
        END,
        locked_until = NULL,
        updated_at = NOW()
    WHERE d.id = p_delivery_id
      AND d.status = 'pending';

    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.complete_push_delivery(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.complete_push_delivery(UUID, TEXT, TEXT)
    TO postgres, service_role;

-- ----------------------------------------------------------------------------
-- 6. Remove push registrations owned by the account on permanent deletion
--    (profiles delete cascade already removes device_tokens; this trigger
--    keeps push_deliveries cleanup explicit and safe for auth user deletes)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.cleanup_push_on_profile_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    DELETE FROM chatty.device_tokens WHERE user_id = OLD.id;
    DELETE FROM chatty.push_deliveries WHERE user_id = OLD.id;
    RETURN OLD;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.cleanup_push_on_profile_delete() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_profile_delete_cleanup_push ON chatty.profiles;
CREATE TRIGGER on_profile_delete_cleanup_push
    BEFORE DELETE ON chatty.profiles
    FOR EACH ROW EXECUTE FUNCTION chatty.cleanup_push_on_profile_delete();
