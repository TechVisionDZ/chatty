-- ============================================================================
-- Migration: 20260301000026_admin_account_controls.sql
-- Description:
--   * Administrative warnings with history and user notifications.
--   * Temporary, typed account restrictions enforced server-side by triggers
--     on write paths (posts, comments, messages, stories, shorts, marketplace,
--     jobs).
--   * Account banning / unbanning with audit trail and moderation history.
--   * Controlled administrative account deletion with explicit confirmation.
--   * Extended admin user listing with warnings/restrictions/ban state.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Schema additions
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.profiles
    ADD COLUMN IF NOT EXISTS is_banned BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS banned_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS banned_reason TEXT,
    ADD COLUMN IF NOT EXISTS banned_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL;

CREATE TABLE IF NOT EXISTS chatty.user_warnings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    issued_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    reason TEXT NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 1 AND 500),
    note TEXT CHECK (note IS NULL OR char_length(note) <= 2000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS user_warnings_user_idx
    ON chatty.user_warnings (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS chatty.user_restrictions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    types TEXT[] NOT NULL CHECK (
        cardinality(types) > 0
        AND types <@ ARRAY[
            'posting', 'commenting', 'messaging', 'stories', 'shorts', 'marketplace', 'jobs'
        ]::TEXT[]
    ),
    reason TEXT NOT NULL CHECK (char_length(btrim(reason)) BETWEEN 1 AND 500),
    granted_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    starts_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ,
    revoked_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (expires_at > starts_at)
);
CREATE INDEX IF NOT EXISTS user_restrictions_user_active_idx
    ON chatty.user_restrictions (user_id, expires_at DESC)
    WHERE revoked_at IS NULL;

ALTER TABLE chatty.user_warnings ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.user_restrictions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users view own warnings; admins view all" ON chatty.user_warnings;
CREATE POLICY "Users view own warnings; admins view all"
    ON chatty.user_warnings FOR SELECT
    TO authenticated
    USING (user_id = auth.uid() OR chatty.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Users view own restrictions; admins view all" ON chatty.user_restrictions;
CREATE POLICY "Users view own restrictions; admins view all"
    ON chatty.user_restrictions FOR SELECT
    TO authenticated
    USING (user_id = auth.uid() OR chatty.is_admin(auth.uid()));

REVOKE ALL ON chatty.user_warnings, chatty.user_restrictions FROM anon, authenticated;
GRANT SELECT ON chatty.user_warnings, chatty.user_restrictions TO authenticated, service_role;
GRANT ALL ON chatty.user_warnings, chatty.user_restrictions TO service_role;

-- ----------------------------------------------------------------------------
-- 2. Protect new profile columns and include bans in account blocking
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.protect_profile_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_profile_write', true) = 'on' THEN
        RETURN NEW;
    END IF;

    NEW.id := OLD.id;
    NEW.username := OLD.username;
    NEW.followers_count := OLD.followers_count;
    NEW.following_count := OLD.following_count;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();
    NEW.verified := OLD.verified;
    NEW.is_suspended := OLD.is_suspended;
    NEW.suspended_reason := OLD.suspended_reason;
    NEW.suspended_at := OLD.suspended_at;
    NEW.deactivated_at := OLD.deactivated_at;
    NEW.last_active_at := OLD.last_active_at;
    NEW.is_banned := OLD.is_banned;
    NEW.banned_at := OLD.banned_at;
    NEW.banned_reason := OLD.banned_reason;
    NEW.banned_by := OLD.banned_by;

    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_profile_columns() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.protect_profile_columns() TO postgres, service_role;

CREATE OR REPLACE FUNCTION chatty.is_account_blocked(p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM chatty.profiles p
        WHERE p.id = p_user_id
          AND (p.is_suspended OR p.is_banned OR p.deactivated_at IS NOT NULL)
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_account_blocked(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_account_blocked(UUID)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Restriction helper and server-side enforcement triggers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.is_restricted(p_user_id UUID, p_type TEXT)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM chatty.user_restrictions r
        WHERE r.user_id = p_user_id
          AND r.revoked_at IS NULL
          AND r.starts_at <= NOW()
          AND r.expires_at > NOW()
          AND p_type = ANY (r.types)
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_restricted(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_restricted(UUID, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.enforce_account_action_restrictions()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_type TEXT;
BEGIN
    IF current_user IN ('postgres', 'supabase_admin')
       OR current_setting('role', true) = 'service_role' THEN
        RETURN NEW;
    END IF;
    IF v_uid IS NULL THEN
        RETURN NEW;
    END IF;

    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is suspended or banned from performing this action'
            USING ERRCODE = '42501';
    END IF;

    v_type := CASE TG_TABLE_NAME
        WHEN 'posts' THEN 'posting'
        WHEN 'comments' THEN 'commenting'
        WHEN 'messages' THEN 'messaging'
        WHEN 'stories' THEN 'stories'
        WHEN 'shorts' THEN 'shorts'
        WHEN 'marketplace_listings' THEN 'marketplace'
        WHEN 'jobs' THEN 'jobs'
        ELSE NULL
    END;
    IF v_type IS NOT NULL AND chatty.is_restricted(v_uid, v_type) THEN
        RAISE EXCEPTION 'Your account is restricted from this action'
            USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.enforce_account_action_restrictions() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.enforce_account_action_restrictions()
    TO postgres, service_role;

DO $$
DECLARE
    v_table TEXT;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'posts', 'comments', 'messages', 'stories', 'shorts', 'marketplace_listings', 'jobs'
    ] LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS enforce_account_action_restrictions ON chatty.%I', v_table);
        EXECUTE format(
            'CREATE TRIGGER enforce_account_action_restrictions BEFORE INSERT ON chatty.%I '
            || 'FOR EACH ROW EXECUTE FUNCTION chatty.enforce_account_action_restrictions()',
            v_table
        );
    END LOOP;
END $$;

-- ----------------------------------------------------------------------------
-- 4. Admin RPCs: warnings
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.admin_issue_warning(
    p_user_id UUID,
    p_reason TEXT,
    p_note TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
    v_note TEXT := NULLIF(btrim(COALESCE(p_note, '')), '');
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_reason IS NULL THEN
        RAISE EXCEPTION 'Warning reason is required' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.user_warnings (user_id, issued_by, reason, note)
    VALUES (p_user_id, v_uid, v_reason, v_note)
    RETURNING id INTO v_id;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'warn_user', 'user', p_user_id, v_reason,
            jsonb_build_object('warning_id', v_id, 'note', v_note));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.warn_user', 'user', p_user_id,
            jsonb_build_object('warning_id', v_id, 'reason', v_reason, 'note', v_note));

    INSERT INTO chatty.notifications (
        user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
    ) VALUES (
        p_user_id, v_uid, 'moderation', 'system', 'user', p_user_id,
        jsonb_build_object('action', 'warning', 'reason', v_reason, 'note', v_note, 'warning_id', v_id),
        'admin:warning:' || v_id::TEXT
    ) ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_issue_warning(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_issue_warning(UUID, TEXT, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_list_user_warnings(
    p_user_id UUID,
    p_limit INTEGER DEFAULT 50
)
RETURNS TABLE (
    id UUID,
    user_id UUID,
    issued_by UUID,
    issuer_username VARCHAR(30),
    reason TEXT,
    note TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT w.id, w.user_id, w.issued_by, p.username, w.reason, w.note, w.created_at
    FROM chatty.user_warnings w
    LEFT JOIN chatty.profiles p ON p.id = w.issued_by
    WHERE chatty.is_admin(auth.uid())
      AND (w.user_id = p_user_id OR p_user_id IS NULL)
    ORDER BY w.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_list_user_warnings(UUID, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_list_user_warnings(UUID, INTEGER)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Admin RPCs: restrictions
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.admin_apply_restriction(
    p_user_id UUID,
    p_types TEXT[],
    p_duration_hours INTEGER,
    p_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
    v_expires TIMESTAMPTZ;
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;
    IF p_user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot restrict your own account' USING ERRCODE = '22023';
    END IF;
    IF chatty.is_admin(p_user_id) THEN
        RAISE EXCEPTION 'Administrators cannot be restricted' USING ERRCODE = '42501';
    END IF;
    IF p_types IS NULL OR cardinality(p_types) = 0
       OR NOT (p_types <@ ARRAY['posting', 'commenting', 'messaging', 'stories', 'shorts', 'marketplace', 'jobs']::TEXT[]) THEN
        RAISE EXCEPTION 'Invalid restriction type' USING ERRCODE = '22023';
    END IF;
    IF p_duration_hours IS NULL OR p_duration_hours < 1 OR p_duration_hours > 8760 THEN
        RAISE EXCEPTION 'Restriction duration must be between 1 and 8760 hours' USING ERRCODE = '22023';
    END IF;
    IF v_reason IS NULL THEN
        RAISE EXCEPTION 'Restriction reason is required' USING ERRCODE = '22023';
    END IF;

    v_expires := NOW() + make_interval(hours => p_duration_hours);

    INSERT INTO chatty.user_restrictions (user_id, types, reason, granted_by, expires_at)
    VALUES (p_user_id, p_types, v_reason, v_uid, v_expires)
    RETURNING id INTO v_id;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'restrict_user', 'user', p_user_id, v_reason,
            jsonb_build_object('restriction_id', v_id, 'types', to_jsonb(p_types), 'expires_at', v_expires));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.restrict_user', 'user', p_user_id,
            jsonb_build_object('restriction_id', v_id, 'types', to_jsonb(p_types),
                               'expires_at', v_expires, 'reason', v_reason));

    INSERT INTO chatty.notifications (
        user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
    ) VALUES (
        p_user_id, v_uid, 'moderation', 'system', 'user', p_user_id,
        jsonb_build_object('action', 'restricted', 'types', to_jsonb(p_types),
                           'expires_at', v_expires, 'reason', v_reason),
        'admin:restriction:' || v_id::TEXT
    ) ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_apply_restriction(UUID, TEXT[], INTEGER, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_apply_restriction(UUID, TEXT[], INTEGER, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_revoke_restriction(p_restriction_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_row chatty.user_restrictions%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_row FROM chatty.user_restrictions WHERE id = p_restriction_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Restriction not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_row.revoked_at IS NOT NULL THEN
        RETURN TRUE;
    END IF;

    UPDATE chatty.user_restrictions
       SET revoked_at = NOW(), revoked_by = v_uid
     WHERE id = p_restriction_id;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'revoke_restriction', 'user', v_row.user_id, v_row.reason,
            jsonb_build_object('restriction_id', p_restriction_id));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.revoke_restriction', 'user', v_row.user_id,
            jsonb_build_object('restriction_id', p_restriction_id));

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_revoke_restriction(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_revoke_restriction(UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_list_user_restrictions(
    p_user_id UUID,
    p_limit INTEGER DEFAULT 50
)
RETURNS TABLE (
    id UUID,
    user_id UUID,
    types TEXT[],
    reason TEXT,
    granted_by UUID,
    granter_username VARCHAR(30),
    starts_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ,
    active BOOLEAN,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT r.id, r.user_id, r.types, r.reason, r.granted_by, p.username,
           r.starts_at, r.expires_at, r.revoked_at,
           (r.revoked_at IS NULL AND r.expires_at > NOW() AND r.starts_at <= NOW()) AS active,
           r.created_at
    FROM chatty.user_restrictions r
    LEFT JOIN chatty.profiles p ON p.id = r.granted_by
    WHERE chatty.is_admin(auth.uid())
      AND (r.user_id = p_user_id OR p_user_id IS NULL)
    ORDER BY r.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_list_user_restrictions(UUID, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_list_user_restrictions(UUID, INTEGER)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 6. Admin RPCs: ban / unban / controlled account deletion
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.admin_ban_user(
    p_user_id UUID,
    p_reason TEXT,
    p_note TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_reason TEXT := NULLIF(btrim(COALESCE(p_reason, '')), '');
    v_note TEXT := NULLIF(btrim(COALESCE(p_note, '')), '');
    v_previous TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;
    IF p_user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot ban your own account' USING ERRCODE = '22023';
    END IF;
    IF chatty.is_admin(p_user_id) THEN
        RAISE EXCEPTION 'Administrators cannot be banned' USING ERRCODE = '42501';
    END IF;
    IF v_reason IS NULL THEN
        RAISE EXCEPTION 'Ban reason is required' USING ERRCODE = '22023';
    END IF;

    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);
    UPDATE chatty.profiles
       SET is_banned = TRUE,
           banned_at = NOW(),
           banned_reason = v_reason,
           banned_by = v_uid,
           is_suspended = TRUE,
           suspended_at = COALESCE(suspended_at, NOW()),
           suspended_reason = COALESCE(suspended_reason, v_reason)
     WHERE id = p_user_id;
    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'ban_user', 'user', p_user_id, v_reason,
            jsonb_build_object('note', v_note));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.ban_user', 'user', p_user_id,
            jsonb_build_object('reason', v_reason, 'note', v_note));

    INSERT INTO chatty.notifications (
        user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
    ) VALUES (
        p_user_id, v_uid, 'moderation', 'system', 'user', p_user_id,
        jsonb_build_object('action', 'banned', 'reason', v_reason, 'note', v_note),
        'admin:ban:' || p_user_id::TEXT || ':' || extract(epoch FROM NOW())::BIGINT::TEXT
    ) ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_ban_user(UUID, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_ban_user(UUID, TEXT, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_unban_user(
    p_user_id UUID,
    p_note TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_note TEXT := NULLIF(btrim(COALESCE(p_note, '')), '');
    v_previous TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_user_id IS NULL OR NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_user_id) THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;

    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);
    UPDATE chatty.profiles
       SET is_banned = FALSE,
           banned_at = NULL,
           banned_reason = NULL,
           banned_by = NULL,
           is_suspended = FALSE,
           suspended_at = NULL,
           suspended_reason = NULL
     WHERE id = p_user_id;
    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'unban_user', 'user', p_user_id, v_note, '{}'::jsonb);

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.unban_user', 'user', p_user_id, jsonb_build_object('note', v_note));

    INSERT INTO chatty.notifications (
        user_id, actor_id, type, group_type, entity_type, entity_id, data, dedupe_key
    ) VALUES (
        p_user_id, v_uid, 'moderation', 'system', 'user', p_user_id,
        jsonb_build_object('action', 'unbanned', 'note', v_note),
        'admin:unban:' || p_user_id::TEXT || ':' || extract(epoch FROM NOW())::BIGINT::TEXT
    ) ON CONFLICT (user_id, dedupe_key) WHERE dedupe_key IS NOT NULL DO NOTHING;

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_unban_user(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_unban_user(UUID, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.admin_delete_user(
    p_user_id UUID,
    p_confirmation TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_profile chatty.profiles%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Administrator role required' USING ERRCODE = '42501';
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;
    IF p_user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot delete your own account from the admin panel' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_profile FROM chatty.profiles WHERE id = p_user_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'User not found' USING ERRCODE = 'P0002';
    END IF;
    IF chatty.is_admin(p_user_id) THEN
        RAISE EXCEPTION 'Administrator accounts cannot be deleted from the admin panel' USING ERRCODE = '42501';
    END IF;
    IF btrim(COALESCE(p_confirmation, '')) <> v_profile.username THEN
        RAISE EXCEPTION 'Confirmation does not match the target username' USING ERRCODE = '22023';
    END IF;

    -- Capture the audit metadata before the profile is removed. Deleting the
    -- auth user cascades through profiles and the user's own records, matching
    -- the existing self-service delete_my_account behaviour.
    DELETE FROM auth.users WHERE id = p_user_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account not found' USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO chatty.moderation_actions (moderator_id, action, target_type, target_id, reason, metadata)
    VALUES (v_uid, 'delete_user', 'user', p_user_id, NULL,
            jsonb_build_object('username', v_profile.username, 'display_name', v_profile.display_name));

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'admin.delete_user', 'user', p_user_id,
            jsonb_build_object('username', v_profile.username, 'display_name', v_profile.display_name));

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_delete_user(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_delete_user(UUID, TEXT)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 7. Extended admin user listing (append new columns to preserve compatibility)
-- ----------------------------------------------------------------------------
DROP FUNCTION IF EXISTS chatty.admin_list_users(TEXT, INTEGER);
CREATE FUNCTION chatty.admin_list_users(
    p_query TEXT DEFAULT NULL,
    p_limit INTEGER DEFAULT 50
)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    email TEXT,
    avatar_url TEXT,
    is_private BOOLEAN,
    is_suspended BOOLEAN,
    suspended_reason TEXT,
    deactivated_at TIMESTAMPTZ,
    verified BOOLEAN,
    followers_count INTEGER,
    created_at TIMESTAMPTZ,
    last_active_at TIMESTAMPTZ,
    roles TEXT[],
    warnings_count BIGINT,
    active_restrictions BIGINT,
    is_banned BOOLEAN,
    banned_reason TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        p.id, p.username, p.display_name, u.email, p.avatar_url, p.is_private,
        p.is_suspended, p.suspended_reason, p.deactivated_at, p.verified,
        p.followers_count, p.created_at, p.last_active_at,
        COALESCE(
            (SELECT array_agg(r.role ORDER BY r.role) FROM chatty.user_roles r WHERE r.user_id = p.id),
            ARRAY[]::TEXT[]
        ) AS roles,
        (SELECT COUNT(*) FROM chatty.user_warnings w WHERE w.user_id = p.id) AS warnings_count,
        (SELECT COUNT(*) FROM chatty.user_restrictions r
          WHERE r.user_id = p.id AND r.revoked_at IS NULL
            AND r.starts_at <= NOW() AND r.expires_at > NOW()) AS active_restrictions,
        p.is_banned,
        p.banned_reason
    FROM chatty.profiles p
    LEFT JOIN auth.users u ON u.id = p.id
    WHERE chatty.is_admin(auth.uid())
      AND (
          p_query IS NULL OR btrim(p_query) = ''
          OR p.username ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
          OR p.display_name ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
          OR u.email ILIKE '%' || replace(replace(btrim(p_query), '%', '\%'), '_', '\_') || '%' ESCAPE '\'
      )
    ORDER BY p.created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 200);
$$;
REVOKE EXECUTE ON FUNCTION chatty.admin_list_users(TEXT, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.admin_list_users(TEXT, INTEGER)
    TO postgres, authenticated, service_role;
