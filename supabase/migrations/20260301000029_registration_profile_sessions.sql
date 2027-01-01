-- ============================================================================
-- Migration: 20260301000029_registration_profile_sessions.sql
-- Description:
--   * Registration profile fields: phone_number and age, collected in the
--     multi-step registration flow on Web and Android. Existing users keep
--     NULL values and remain valid.
--   * handle_new_user copies the new registration metadata into profiles.
--   * get_my_profile returns the new private fields to their owner only.
--   * Active session tracking: presence_sessions stores the Supabase Auth
--     session id (JWT `session_id` claim) so clients can list devices and
--     request real server-side revocation of individual auth sessions.
--   * revoke_my_session deletes the matching auth.sessions row (and its
--     refresh tokens) only when it belongs to the caller. It refuses to
--     revoke the caller's current session.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Registration profile fields (nullable: existing users are unaffected)
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.profiles
    ADD COLUMN IF NOT EXISTS phone_number TEXT,
    ADD COLUMN IF NOT EXISTS age INTEGER;

ALTER TABLE chatty.profiles DROP CONSTRAINT IF EXISTS profiles_phone_number_format;
ALTER TABLE chatty.profiles
    ADD CONSTRAINT profiles_phone_number_format
    CHECK (phone_number IS NULL OR phone_number = '' OR phone_number ~ '^\+[1-9][0-9]{6,14}$');

ALTER TABLE chatty.profiles DROP CONSTRAINT IF EXISTS profiles_age_range;
ALTER TABLE chatty.profiles
    ADD CONSTRAINT profiles_age_range
    CHECK (age IS NULL OR (age >= 13 AND age <= 120));

GRANT UPDATE (phone_number, age) ON chatty.profiles TO authenticated;

-- ----------------------------------------------------------------------------
-- 2. Signup trigger copies the multi-step registration metadata
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.handle_new_user()
RETURNS TRIGGER
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
LANGUAGE plpgsql
AS $$
DECLARE
    v_username VARCHAR(30);
    v_display_name VARCHAR(50);
    v_base_username VARCHAR(30);
    v_counter INTEGER := 0;
    v_first_name TEXT;
    v_last_name TEXT;
    v_phone TEXT;
    v_age INTEGER;
    v_gender TEXT;
    v_country TEXT;
BEGIN
    IF EXISTS (SELECT 1 FROM chatty.profiles WHERE id = NEW.id) THEN
        RETURN NEW;
    END IF;

    v_base_username := COALESCE(
        NULLIF(TRIM((NEW.raw_user_meta_data ->> 'username')::TEXT), ''),
        SUBSTRING(NEW.email FROM 1 FOR POSITION('@' IN NEW.email) - 1),
        'user_' || SUBSTRING(NEW.id::TEXT FROM 1 FOR 8)
    );
    v_base_username := REGEXP_REPLACE(v_base_username, '[^a-zA-Z0-9_]', '_', 'g');
    IF LENGTH(v_base_username) < 3 THEN
        v_base_username := v_base_username || '_user';
    END IF;
    IF LENGTH(v_base_username) > 30 THEN
        v_base_username := SUBSTRING(v_base_username FROM 1 FOR 30);
    END IF;

    v_username := v_base_username;
    WHILE EXISTS (SELECT 1 FROM chatty.profiles WHERE username = v_username) LOOP
        v_counter := v_counter + 1;
        v_username := SUBSTRING(v_base_username FROM 1 FOR (30 - LENGTH(v_counter::TEXT))) || v_counter;
    END LOOP;

    v_display_name := COALESCE(
        NULLIF(TRIM((NEW.raw_user_meta_data ->> 'display_name')::TEXT), ''),
        NULLIF(TRIM((NEW.raw_user_meta_data ->> 'name')::TEXT), ''),
        NULLIF(TRIM(
            COALESCE(NEW.raw_user_meta_data ->> 'first_name', '') || ' ' ||
            COALESCE(NEW.raw_user_meta_data ->> 'last_name', '')
        ), ''),
        v_username
    );
    IF LENGTH(v_display_name) > 50 THEN
        v_display_name := SUBSTRING(v_display_name FROM 1 FOR 50);
    END IF;

    v_first_name := NULLIF(LEFT(TRIM(COALESCE(NEW.raw_user_meta_data ->> 'first_name', '')), 60), '');
    v_last_name := NULLIF(LEFT(TRIM(COALESCE(NEW.raw_user_meta_data ->> 'last_name', '')), 60), '');
    v_phone := NULLIF(LEFT(TRIM(COALESCE(NEW.raw_user_meta_data ->> 'phone_number', '')), 20), '');
    IF v_phone IS NOT NULL AND v_phone !~ '^\+[1-9][0-9]{6,14}$' THEN
        v_phone := NULL;
    END IF;
    v_age := NULL;
    IF (NEW.raw_user_meta_data ->> 'age') ~ '^[0-9]{1,3}$' THEN
        v_age := (NEW.raw_user_meta_data ->> 'age')::INTEGER;
        IF v_age < 13 OR v_age > 120 THEN
            v_age := NULL;
        END IF;
    END IF;
    v_gender := NULLIF(LEFT(TRIM(COALESCE(NEW.raw_user_meta_data ->> 'gender', '')), 40), '');
    v_country := NULLIF(LEFT(TRIM(COALESCE(NEW.raw_user_meta_data ->> 'country', '')), 80), '');

    INSERT INTO chatty.profiles (
        id, username, display_name, first_name, last_name, phone_number, age, gender, country,
        created_at, updated_at
    ) VALUES (
        NEW.id, v_username, v_display_name, v_first_name, v_last_name, v_phone, v_age, v_gender, v_country,
        NOW(), NOW()
    );

    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.handle_new_user() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.handle_new_user() TO postgres, service_role;

-- ----------------------------------------------------------------------------
-- 3. get_my_profile with the new private fields (owner only)
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.get_my_profile();
CREATE FUNCTION chatty.get_my_profile()
RETURNS TABLE (
    id UUID,
    username TEXT,
    display_name TEXT,
    bio TEXT,
    avatar_url TEXT,
    cover_url TEXT,
    website TEXT,
    location TEXT,
    location_visible BOOLEAN,
    is_private BOOLEAN,
    verified BOOLEAN,
    is_vip BOOLEAN,
    vip_title TEXT,
    followers_count INTEGER,
    following_count INTEGER,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    is_suspended BOOLEAN,
    suspended_reason TEXT,
    suspended_at TIMESTAMPTZ,
    deactivated_at TIMESTAMPTZ,
    last_active_at TIMESTAMPTZ,
    first_name TEXT,
    last_name TEXT,
    dob DATE,
    gender TEXT,
    marital_status TEXT,
    employment_status TEXT,
    job_title TEXT,
    workplace TEXT,
    education TEXT,
    city TEXT,
    country TEXT,
    interests TEXT[],
    social_links JSONB,
    privacy_settings JSONB,
    phone_number TEXT,
    age INTEGER
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        p.id, p.username, p.display_name, p.bio, p.avatar_url, p.cover_url,
        p.website, p.location, p.location_visible, p.is_private, p.verified,
        p.is_vip, p.vip_title, p.followers_count, p.following_count,
        p.created_at, p.updated_at, p.is_suspended, p.suspended_reason,
        p.suspended_at, p.deactivated_at, p.last_active_at,
        p.first_name, p.last_name, p.dob, p.gender, p.marital_status,
        p.employment_status, p.job_title, p.workplace, p.education,
        p.city, p.country, p.interests, p.social_links, p.privacy_settings,
        p.phone_number, p.age
    FROM chatty.profiles p
    WHERE p.id = auth.uid();
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_my_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_my_profile() TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Active sessions: bind presence sessions to Supabase Auth session ids
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.presence_sessions
    ADD COLUMN IF NOT EXISTS auth_session_id TEXT;

CREATE INDEX IF NOT EXISTS presence_sessions_auth_session_idx
    ON chatty.presence_sessions (user_id, auth_session_id);

DROP FUNCTION IF EXISTS chatty.presence_heartbeat(TEXT, TEXT);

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
    v_auth_session TEXT := NULLIF(btrim(COALESCE(p_auth_session_id, '')), '');
    v_online_until TIMESTAMPTZ;
    v_previous TEXT;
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
    IF v_auth_session IS NOT NULL AND v_auth_session !~ '^[0-9a-fA-F-]{36}$' THEN
        RAISE EXCEPTION 'Invalid auth session id' USING ERRCODE = '22023';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;

    INSERT INTO chatty.presence_sessions (user_id, session_id, platform, auth_session_id, last_seen_at)
    VALUES (v_uid, btrim(p_session_id), v_platform, v_auth_session, NOW())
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

-- List the caller's known sessions/devices. auth_session_id lets the client
-- identify the current session and request real revocation of others.
CREATE OR REPLACE FUNCTION chatty.list_my_sessions()
RETURNS TABLE (
    session_id TEXT,
    auth_session_id TEXT,
    platform TEXT,
    created_at TIMESTAMPTZ,
    last_seen_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT ps.session_id, ps.auth_session_id, ps.platform, ps.created_at, ps.last_seen_at
    FROM chatty.presence_sessions ps
    WHERE auth.uid() IS NOT NULL
      AND ps.user_id = auth.uid()
    ORDER BY ps.last_seen_at DESC;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_my_sessions() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_my_sessions() TO authenticated, service_role;

-- Revoke one other auth session. The auth.sessions row is deleted only when it
-- belongs to the caller, which invalidates its refresh tokens server-side.
-- Access tokens stop working when they expire (standard Supabase behaviour).
CREATE OR REPLACE FUNCTION chatty.revoke_my_session(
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
    v_current TEXT := NULLIF(btrim(COALESCE(p_current_auth_session_id, '')), '');
    v_deleted INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_auth_session_id IS NULL OR p_auth_session_id !~ '^[0-9a-fA-F-]{36}$' THEN
        RAISE EXCEPTION 'Invalid session id' USING ERRCODE = '22023';
    END IF;
    IF v_current IS NOT NULL AND lower(p_auth_session_id) = lower(v_current) THEN
        RAISE EXCEPTION 'The current session cannot be revoked here' USING ERRCODE = '22023';
    END IF;
    v_target := p_auth_session_id::UUID;

    BEGIN
        DELETE FROM auth.refresh_tokens
         WHERE session_id = v_target
           AND user_id::TEXT = v_uid::TEXT;
    EXCEPTION WHEN OTHERS THEN
        NULL;
    END;

    BEGIN
        DELETE FROM auth.sessions
         WHERE id = v_target
           AND user_id = v_uid;
        GET DIAGNOSTICS v_deleted = ROW_COUNT;
    EXCEPTION WHEN OTHERS THEN
        v_deleted := 0;
    END;

    DELETE FROM chatty.presence_sessions
     WHERE user_id = v_uid
       AND auth_session_id = p_auth_session_id;

    -- Fall back to dropping the presence record when the auth session was
    -- already gone (for example expired). That is presence cleanup only.
    RETURN v_deleted > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.revoke_my_session(TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.revoke_my_session(TEXT, TEXT)
    TO postgres, authenticated, service_role;

-- Remove presence markers for sessions other than the current one. Called
-- after Supabase Auth signOut({ scope: 'others' }) revokes those sessions.
CREATE OR REPLACE FUNCTION chatty.clear_other_presence_sessions(
    p_current_auth_session_id TEXT DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_current TEXT := NULLIF(btrim(COALESCE(p_current_auth_session_id, '')), '');
    v_deleted INTEGER := 0;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    DELETE FROM chatty.presence_sessions
     WHERE user_id = v_uid
       AND (v_current IS NULL OR auth_session_id IS DISTINCT FROM v_current);
    GET DIAGNOSTICS v_deleted = ROW_COUNT;

    UPDATE chatty.presence_public
       SET online_until = CASE WHEN v_current IS NULL THEN NULL
                               ELSE GREATEST(NOW() + INTERVAL '90 seconds', COALESCE(online_until, NOW())) END,
           updated_at = NOW()
     WHERE user_id = v_uid;

    RETURN v_deleted;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.clear_other_presence_sessions(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.clear_other_presence_sessions(TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Restore the privacy-filtered public profile view as a barrier view.
--    Migration 19 set security_invoker = true, but authenticated users only
--    have column-level SELECT on public profile columns, so reading the view
--    (which references private columns to mask them) failed with "permission
--    denied for table profiles". The view is owned by postgres, has its own
--    row gate and column masking, and is the intended read path for profiles.
-- ----------------------------------------------------------------------------
ALTER VIEW chatty.profiles_public SET (security_invoker = false);
