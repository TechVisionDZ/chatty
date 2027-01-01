-- ============================================================================
-- Migration: 20260301000030_session_revocation_hardening.sql
-- Description:
--   Hardens migration 29 session management:
--   * Server-derived session identity: the current Supabase Auth session id is
--     read from the verified JWT `session_id` claim (auth.jwt claims), not from
--     client-supplied parameters.
--   * presence_heartbeat ignores client-supplied session ids and verifies the
--     JWT session still exists in auth.sessions before recording presence.
--   * list_my_sessions reports a server-computed is_current flag.
--   * revoke_my_session refuses to revoke the current session using the JWT
--     claim, verifies the target session belongs to the caller in
--     auth.sessions, deletes its refresh tokens and session row, and no longer
--     swallows database errors.
--   * clear_other_presence_sessions derives the current session from the JWT.
--   * Existing Supabase behaviour is documented: access tokens stay valid
--     until their normal expiry; refresh tokens are revoked immediately.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. Restore profile privacy after migration 29 reverted the invoker view
-- ----------------------------------------------------------------------------
-- Migration 19 granted column-level SELECT on chatty.profiles to anon for its
-- SECURITY INVOKER view experiment. Migration 29 restored the barrier view, so
-- anon no longer needs direct column access. Revoke it to keep anonymous users
-- on chatty.profiles_public only.
REVOKE SELECT (id, username, display_name, bio, avatar_url, cover_url, is_private,
               followers_count, following_count, website, verified, created_at,
               updated_at, is_vip, vip_title)
    ON chatty.profiles FROM anon;
REVOKE SELECT ON chatty.profiles FROM anon;

-- ----------------------------------------------------------------------------
-- 1. Server-side JWT session id helper
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.jwt_session_id()
RETURNS UUID
LANGUAGE plpgsql
STABLE
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_raw TEXT;
BEGIN
    v_raw := NULLIF(current_setting('request.jwt.claim.session_id', true), '');
    IF v_raw IS NULL THEN
        v_raw := NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'session_id';
    END IF;
    IF v_raw IS NULL OR v_raw !~ '^[0-9a-fA-F-]{36}$' THEN
        RETURN NULL;
    END IF;
    RETURN v_raw::UUID;
EXCEPTION WHEN OTHERS THEN
    RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.jwt_session_id() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.jwt_session_id() TO postgres, service_role;

-- ----------------------------------------------------------------------------
-- 2. presence_heartbeat: ignore client session id, derive from JWT
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.presence_heartbeat(TEXT, TEXT, TEXT);

CREATE FUNCTION chatty.presence_heartbeat(
    p_session_id TEXT,
    p_platform TEXT DEFAULT 'web',
    p_auth_session_id TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_platform TEXT := COALESCE(NULLIF(btrim(p_platform), ''), 'web');
    v_auth_session UUID := chatty.jwt_session_id();
    v_online_until TIMESTAMPTZ;
    v_previous TEXT;
BEGIN
    -- p_auth_session_id is accepted only for client compatibility and ignored.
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

    -- When Supabase Auth session storage exists, a revoked session may not
    -- keep sending heartbeats with a stale access token.
    IF v_auth_session IS NOT NULL AND to_regclass('auth.sessions') IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM auth.sessions s
            WHERE s.id = v_auth_session AND s.user_id = v_uid
        ) THEN
            RAISE EXCEPTION 'Session is no longer active' USING ERRCODE = '28000';
        END IF;
    END IF;

    INSERT INTO chatty.presence_sessions (user_id, session_id, platform, auth_session_id, last_seen_at)
    VALUES (v_uid, btrim(p_session_id), v_platform, v_auth_session::TEXT, NOW())
    ON CONFLICT (user_id, session_id) DO UPDATE
        SET platform = EXCLUDED.platform,
            auth_session_id = COALESCE(EXCLUDED.auth_session_id, chatty.presence_sessions.auth_session_id),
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
REVOKE EXECUTE ON FUNCTION chatty.presence_heartbeat(TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.presence_heartbeat(TEXT, TEXT, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. list_my_sessions with server-computed is_current
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.list_my_sessions();

CREATE FUNCTION chatty.list_my_sessions()
RETURNS TABLE (
    session_id TEXT,
    auth_session_id TEXT,
    platform TEXT,
    created_at TIMESTAMPTZ,
    last_seen_at TIMESTAMPTZ,
    is_current BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT ps.session_id,
           ps.auth_session_id,
           ps.platform,
           ps.created_at,
           ps.last_seen_at,
           (ps.auth_session_id IS NOT NULL
            AND chatty.jwt_session_id() IS NOT NULL
            AND ps.auth_session_id = chatty.jwt_session_id()::TEXT) AS is_current
    FROM chatty.presence_sessions ps
    WHERE auth.uid() IS NOT NULL
      AND ps.user_id = auth.uid()
    ORDER BY ps.last_seen_at DESC;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_my_sessions() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_my_sessions() TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. revoke_my_session: verified ownership and real Auth session deletion
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.revoke_my_session(TEXT, TEXT);

CREATE FUNCTION chatty.revoke_my_session(
    p_auth_session_id TEXT,
    p_current_auth_session_id TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_target UUID;
    v_current UUID := chatty.jwt_session_id();
    v_deleted INTEGER := 0;
BEGIN
    -- p_current_auth_session_id is accepted for client compatibility and ignored.
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF v_current IS NULL THEN
        RAISE EXCEPTION 'An authenticated session context is required' USING ERRCODE = '28000';
    END IF;
    IF p_auth_session_id IS NULL OR p_auth_session_id !~ '^[0-9a-fA-F-]{36}$' THEN
        RAISE EXCEPTION 'Invalid session id' USING ERRCODE = '22023';
    END IF;
    v_target := p_auth_session_id::UUID;

    IF v_target = v_current THEN
        RAISE EXCEPTION 'The current session cannot be revoked here' USING ERRCODE = '22023';
    END IF;

    IF to_regclass('auth.sessions') IS NULL THEN
        RAISE EXCEPTION 'Auth session storage is unavailable' USING ERRCODE = '55000';
    END IF;

    -- Ownership is verified against Supabase Auth storage. A session that is
    -- already gone (revoked or expired) only cleans the caller's presence row.
    IF NOT EXISTS (
        SELECT 1 FROM auth.sessions s
        WHERE s.id = v_target AND s.user_id = v_uid
    ) THEN
        DELETE FROM chatty.presence_sessions
         WHERE user_id = v_uid
           AND auth_session_id = p_auth_session_id;
        RETURN FALSE;
    END IF;

    -- Revoke refresh tokens first, then the auth session row. Errors are not
    -- swallowed: a failed deletion must not look like a successful revocation.
    IF to_regclass('auth.refresh_tokens') IS NOT NULL THEN
        DELETE FROM auth.refresh_tokens rt
         WHERE rt.session_id = v_target;
    END IF;

    DELETE FROM auth.sessions s
     WHERE s.id = v_target
       AND s.user_id = v_uid;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    IF v_deleted = 0 THEN
        RAISE EXCEPTION 'Session could not be revoked' USING ERRCODE = 'P0001';
    END IF;

    DELETE FROM chatty.presence_sessions
     WHERE user_id = v_uid
       AND auth_session_id = p_auth_session_id;

    -- Access tokens stay valid until their normal expiry (Supabase Auth
    -- behaviour). The refresh token is gone, so the device cannot renew them.
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.revoke_my_session(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.revoke_my_session(TEXT, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. clear_other_presence_sessions: current session derived from JWT
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.clear_other_presence_sessions(TEXT);

CREATE FUNCTION chatty.clear_other_presence_sessions(
    p_current_auth_session_id TEXT DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_current UUID := chatty.jwt_session_id();
    v_deleted INTEGER := 0;
BEGIN
    -- p_current_auth_session_id is accepted for client compatibility and ignored.
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF v_current IS NULL THEN
        RAISE EXCEPTION 'An authenticated session context is required' USING ERRCODE = '28000';
    END IF;

    DELETE FROM chatty.presence_sessions
     WHERE user_id = v_uid
       AND auth_session_id IS DISTINCT FROM v_current::TEXT;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;

    UPDATE chatty.presence_public pp
       SET online_until = (
               SELECT MAX(ps.last_seen_at) + INTERVAL '90 seconds'
               FROM chatty.presence_sessions ps
               WHERE ps.user_id = v_uid
                 AND ps.last_seen_at > NOW() - INTERVAL '90 seconds'
           ),
           updated_at = NOW()
     WHERE pp.user_id = v_uid;

    RETURN v_deleted;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.clear_other_presence_sessions(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.clear_other_presence_sessions(TEXT)
    TO postgres, authenticated, service_role;
