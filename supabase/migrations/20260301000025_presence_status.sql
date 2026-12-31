-- ============================================================================
-- Migration: 20260301000025_presence_status.sql
-- Description:
--   * Reliable multi-session presence tracking (online / offline / last seen).
--   * Privacy-controlled visibility for online status and last-seen time.
--   * Server-side presence RPCs with block and privacy enforcement.
--   * Realtime-friendly public online projection (RLS limited to viewers who
--     are allowed to see presence; no last-seen data in the projection).
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Preferences for presence visibility
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.user_preferences
    ADD COLUMN IF NOT EXISTS presence_visibility TEXT NOT NULL DEFAULT 'nobody',
    ADD COLUMN IF NOT EXISTS last_seen_visibility TEXT NOT NULL DEFAULT 'nobody';

ALTER TABLE chatty.user_preferences
    DROP CONSTRAINT IF EXISTS user_preferences_presence_visibility_check;
ALTER TABLE chatty.user_preferences
    ADD CONSTRAINT user_preferences_presence_visibility_check
    CHECK (presence_visibility IN ('everyone', 'followers', 'friends', 'nobody'));

ALTER TABLE chatty.user_preferences
    DROP CONSTRAINT IF EXISTS user_preferences_last_seen_visibility_check;
ALTER TABLE chatty.user_preferences
    ADD CONSTRAINT user_preferences_last_seen_visibility_check
    CHECK (last_seen_visibility IN ('everyone', 'followers', 'friends', 'nobody'));

-- Preserve the intent of the legacy activity toggle for existing accounts.
UPDATE chatty.user_preferences
   SET presence_visibility = 'everyone',
       last_seen_visibility = 'everyone'
 WHERE show_activity_status = TRUE
   AND presence_visibility = 'nobody'
   AND last_seen_visibility = 'nobody';

-- ----------------------------------------------------------------------------
-- 2. Presence session storage (private; accessed through SECURITY DEFINER RPCs)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.presence_sessions (
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    session_id TEXT NOT NULL CHECK (char_length(session_id) BETWEEN 1 AND 128),
    platform TEXT NOT NULL DEFAULT 'web' CHECK (char_length(platform) BETWEEN 1 AND 32),
    last_seen_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, session_id)
);
CREATE INDEX IF NOT EXISTS presence_sessions_last_seen_idx
    ON chatty.presence_sessions (last_seen_at DESC);
CREATE INDEX IF NOT EXISTS presence_sessions_user_active_idx
    ON chatty.presence_sessions (user_id, last_seen_at DESC);

ALTER TABLE chatty.presence_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.presence_sessions FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON chatty.presence_sessions TO service_role;

DROP POLICY IF EXISTS "Users can view their own presence sessions" ON chatty.presence_sessions;
CREATE POLICY "Users can view their own presence sessions"
    ON chatty.presence_sessions FOR SELECT
    TO authenticated
    USING (user_id = auth.uid());

-- Public online projection used for Realtime updates. It intentionally stores
-- no last-seen timestamps and row visibility is restricted by RLS.
CREATE TABLE IF NOT EXISTS chatty.presence_public (
    user_id UUID PRIMARY KEY REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    online_until TIMESTAMPTZ,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE chatty.presence_public ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.presence_public FROM anon, authenticated;
GRANT SELECT ON chatty.presence_public TO authenticated, service_role;
GRANT ALL ON chatty.presence_public TO service_role;

-- Helper visibility predicate used by both RLS and RPCs.
CREATE OR REPLACE FUNCTION chatty.can_view_presence(
    p_viewer UUID,
    p_target UUID,
    p_kind TEXT DEFAULT 'presence'
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_audience TEXT;
BEGIN
    IF p_viewer IS NULL OR p_target IS NULL THEN
        RETURN FALSE;
    END IF;
    IF p_viewer = p_target THEN
        RETURN TRUE;
    END IF;
    IF chatty.is_blocked_between(p_viewer, p_target) THEN
        RETURN FALSE;
    END IF;

    SELECT CASE
        WHEN p_kind = 'last_seen' THEN
            COALESCE(up.last_seen_visibility,
                     CASE WHEN up.show_activity_status THEN 'everyone' ELSE 'nobody' END)
        ELSE
            COALESCE(up.presence_visibility,
                     CASE WHEN up.show_activity_status THEN 'everyone' ELSE 'nobody' END)
    END
      INTO v_audience
      FROM chatty.user_preferences up
     WHERE up.user_id = p_target;

    IF v_audience IS NULL OR v_audience = 'nobody' THEN
        RETURN FALSE;
    END IF;
    IF v_audience = 'everyone' THEN
        RETURN TRUE;
    END IF;
    IF v_audience = 'friends' THEN
        RETURN chatty.are_friends(p_viewer, p_target);
    END IF;
    IF v_audience = 'followers' THEN
        RETURN EXISTS (
            SELECT 1 FROM chatty.follows f
            WHERE f.follower_id = p_viewer
              AND f.following_id = p_target
              AND f.status = 'accepted'
        );
    END IF;
    RETURN FALSE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.can_view_presence(UUID, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_view_presence(UUID, UUID, TEXT)
    TO postgres, authenticated, service_role;

DROP POLICY IF EXISTS "Presence projection follows privacy settings" ON chatty.presence_public;
CREATE POLICY "Presence projection follows privacy settings"
    ON chatty.presence_public FOR SELECT
    TO authenticated
    USING (
        user_id = auth.uid()
        OR chatty.can_view_presence(auth.uid(), user_id, 'presence')
    );

-- ----------------------------------------------------------------------------
-- 3. Presence RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.presence_heartbeat(
    p_session_id TEXT,
    p_platform TEXT DEFAULT 'web'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_previous TEXT;
    v_platform TEXT := COALESCE(NULLIF(btrim(p_platform), ''), 'web');
    v_online_until TIMESTAMPTZ;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_session_id IS NULL OR char_length(btrim(p_session_id)) NOT BETWEEN 1 AND 128 THEN
        RAISE EXCEPTION 'A valid session id is required' USING ERRCODE = '22023';
    END IF;
    IF char_length(v_platform) > 32 THEN
        RAISE EXCEPTION 'Invalid platform' USING ERRCODE = '22023';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;

    INSERT INTO chatty.presence_sessions (user_id, session_id, platform, last_seen_at)
    VALUES (v_uid, btrim(p_session_id), v_platform, NOW())
    ON CONFLICT (user_id, session_id) DO UPDATE
        SET platform = EXCLUDED.platform,
            last_seen_at = NOW();

    DELETE FROM chatty.presence_sessions
     WHERE user_id = v_uid
       AND last_seen_at < NOW() - INTERVAL '30 days';

    SELECT MAX(last_seen_at) + INTERVAL '90 seconds'
      INTO v_online_until
      FROM chatty.presence_sessions
     WHERE user_id = v_uid
       AND last_seen_at > NOW() - INTERVAL '90 seconds';

    INSERT INTO chatty.presence_public (user_id, online_until, updated_at)
    VALUES (v_uid, COALESCE(v_online_until, NOW() + INTERVAL '90 seconds'), NOW())
    ON CONFLICT (user_id) DO UPDATE
        SET online_until = EXCLUDED.online_until,
            updated_at = NOW();

    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);
    UPDATE chatty.profiles SET last_active_at = NOW() WHERE id = v_uid;
    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);

    RETURN jsonb_build_object(
        'user_id', v_uid,
        'online', TRUE,
        'online_until', COALESCE(v_online_until, NOW() + INTERVAL '90 seconds')
    );
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.presence_heartbeat(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.presence_heartbeat(TEXT, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.presence_end(p_session_id TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_online_until TIMESTAMPTZ;
    v_online BOOLEAN;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    DELETE FROM chatty.presence_sessions
     WHERE user_id = v_uid AND session_id = btrim(COALESCE(p_session_id, ''));

    SELECT MAX(last_seen_at) + INTERVAL '90 seconds'
      INTO v_online_until
      FROM chatty.presence_sessions
     WHERE user_id = v_uid
       AND last_seen_at > NOW() - INTERVAL '90 seconds';

    v_online := v_online_until IS NOT NULL;

    UPDATE chatty.presence_public
       SET online_until = v_online_until,
           updated_at = NOW()
     WHERE user_id = v_uid;

    IF NOT FOUND THEN
        INSERT INTO chatty.presence_public (user_id, online_until, updated_at)
        VALUES (v_uid, v_online_until, NOW())
        ON CONFLICT (user_id) DO UPDATE
            SET online_until = EXCLUDED.online_until,
                updated_at = NOW();
    END IF;

    RETURN jsonb_build_object(
        'user_id', v_uid,
        'online', v_online,
        'online_until', v_online_until
    );
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.presence_end(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.presence_end(TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_user_presence_status(p_user_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_can_online BOOLEAN;
    v_can_last BOOLEAN;
    v_online BOOLEAN := FALSE;
    v_last_seen TIMESTAMPTZ;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;

    v_can_online := chatty.can_view_presence(v_uid, p_user_id, 'presence');
    v_can_last := chatty.can_view_presence(v_uid, p_user_id, 'last_seen');

    IF v_can_online THEN
        SELECT EXISTS (
            SELECT 1 FROM chatty.presence_sessions
            WHERE user_id = p_user_id
              AND last_seen_at > NOW() - INTERVAL '90 seconds'
        ) INTO v_online;
    END IF;
    IF v_can_last OR v_uid = p_user_id THEN
        SELECT last_active_at INTO v_last_seen FROM chatty.profiles WHERE id = p_user_id;
    END IF;

    RETURN jsonb_build_object(
        'user_id', p_user_id,
        'online', v_online,
        'last_seen_at', v_last_seen,
        'online_visible', v_can_online,
        'last_seen_visible', v_can_last OR v_uid = p_user_id
    );
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_user_presence_status(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_user_presence_status(UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_users_presence(p_user_ids UUID[])
RETURNS TABLE (
    user_id UUID,
    online BOOLEAN,
    online_visible BOOLEAN,
    last_seen_at TIMESTAMPTZ,
    last_seen_visible BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        p.id AS user_id,
        CASE
            WHEN (auth.uid() = p.id OR chatty.can_view_presence(auth.uid(), p.id, 'presence'))
                THEN EXISTS (
                    SELECT 1 FROM chatty.presence_sessions ps
                    WHERE ps.user_id = p.id
                      AND ps.last_seen_at > NOW() - INTERVAL '90 seconds'
                )
            ELSE FALSE
        END AS online,
        (auth.uid() = p.id OR chatty.can_view_presence(auth.uid(), p.id, 'presence')) AS online_visible,
        CASE
            WHEN auth.uid() = p.id OR chatty.can_view_presence(auth.uid(), p.id, 'last_seen')
                THEN p.last_active_at
            ELSE NULL
        END AS last_seen_at,
        (auth.uid() = p.id OR chatty.can_view_presence(auth.uid(), p.id, 'last_seen')) AS last_seen_visible
    FROM chatty.profiles p
    WHERE auth.uid() IS NOT NULL
      AND p.id = ANY (COALESCE(p_user_ids, ARRAY[]::UUID[]));
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_users_presence(UUID[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_users_presence(UUID[])
    TO postgres, authenticated, service_role;

-- Upgrade the legacy last-seen helper to honor the new last-seen privacy rule.
CREATE OR REPLACE FUNCTION chatty.get_user_presence(p_user_id UUID)
RETURNS TIMESTAMPTZ
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT CASE
        WHEN auth.uid() IS NULL OR p_user_id IS NULL THEN NULL
        WHEN auth.uid() = p_user_id
            OR chatty.can_view_presence(auth.uid(), p_user_id, 'last_seen')
            THEN (SELECT last_active_at FROM chatty.profiles WHERE id = p_user_id)
        ELSE NULL
    END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_user_presence(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_user_presence(UUID)
    TO postgres, authenticated, service_role;

-- Realtime publication for the privacy-filtered online projection.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = 'chatty'
              AND tablename = 'presence_public'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.presence_public;
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'supabase_realtime'
              AND schemaname = 'chatty'
              AND tablename = 'conversation_typing'
        ) THEN
            ALTER PUBLICATION supabase_realtime ADD TABLE chatty.conversation_typing;
        END IF;
    END IF;
END $$;
