-- ============================================================================
-- Migration: 20260301000007_profiles_preferences_roles.sql
-- Description: Phase 3 completion + platform foundations:
--   * Extended profile fields (website, location, verification, suspension,
--     deactivation, last activity)
--   * User preferences (privacy / notifications / theme / cookie consent)
--   * Role assignments (admin / moderator) with least-privilege access
--   * Shared updated_at helper and helpers used by later migrations
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Extend profiles
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.profiles
    ADD COLUMN IF NOT EXISTS website TEXT,
    ADD COLUMN IF NOT EXISTS location TEXT,
    ADD COLUMN IF NOT EXISTS location_visible BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS verified BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS is_suspended BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS suspended_reason TEXT,
    ADD COLUMN IF NOT EXISTS suspended_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS deactivated_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS last_active_at TIMESTAMPTZ;

ALTER TABLE chatty.profiles
    DROP CONSTRAINT IF EXISTS profiles_website_valid;
ALTER TABLE chatty.profiles
    ADD CONSTRAINT profiles_website_valid
    CHECK (website IS NULL OR website = '' OR website ~* '^https?://[^\s]+$');

ALTER TABLE chatty.profiles
    DROP CONSTRAINT IF EXISTS profiles_location_length;
ALTER TABLE chatty.profiles
    ADD CONSTRAINT profiles_location_length
    CHECK (location IS NULL OR char_length(location) <= 100);

ALTER TABLE chatty.profiles
    DROP CONSTRAINT IF EXISTS profiles_bio_length;
ALTER TABLE chatty.profiles
    ADD CONSTRAINT profiles_bio_length
    CHECK (bio IS NULL OR char_length(bio) <= 255);

-- Users may edit only these public fields; verification, suspension, roles and
-- counters are server-managed (column-level privilege + trigger defence).
REVOKE UPDATE ON chatty.profiles FROM authenticated;
GRANT UPDATE (display_name, bio, avatar_url, cover_url, is_private, website, location, location_visible)
    ON chatty.profiles TO authenticated;

-- ----------------------------------------------------------------------------
-- 2. Shared updated_at trigger helper
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.set_updated_at() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_updated_at() TO postgres, service_role;

-- ----------------------------------------------------------------------------
-- 3. Profile column protection (extended)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.protect_profile_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    -- service_role backend writes, internal triggers and moderation RPCs are trusted.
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

    RETURN NEW;
END;
$$;

-- ----------------------------------------------------------------------------
-- 4. Roles
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.user_roles (
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('admin', 'moderator')),
    granted_by UUID REFERENCES chatty.profiles(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, role)
);

ALTER TABLE chatty.user_roles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.user_roles FROM anon, authenticated;
GRANT SELECT ON chatty.user_roles TO authenticated, service_role;
GRANT INSERT, UPDATE, DELETE ON chatty.user_roles TO service_role;

DROP POLICY IF EXISTS "Users can view their own roles" ON chatty.user_roles;
CREATE POLICY "Users can view their own roles"
    ON chatty.user_roles FOR SELECT
    TO authenticated
    USING (user_id = auth.uid());

CREATE OR REPLACE FUNCTION chatty.has_any_role(p_user_id UUID, p_roles TEXT[])
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_user_id IS NOT NULL
       AND EXISTS (
           SELECT 1
           FROM chatty.user_roles r
           WHERE r.user_id = p_user_id
             AND r.role = ANY (p_roles)
       );
$$;

REVOKE EXECUTE ON FUNCTION chatty.has_any_role(UUID, TEXT[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.has_any_role(UUID, TEXT[])
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.is_admin(p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT chatty.has_any_role(p_user_id, ARRAY['admin']);
$$;

REVOKE EXECUTE ON FUNCTION chatty.is_admin(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_admin(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.is_moderator(p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT chatty.has_any_role(p_user_id, ARRAY['admin', 'moderator']);
$$;

REVOKE EXECUTE ON FUNCTION chatty.is_moderator(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_moderator(UUID) TO postgres, authenticated, service_role;

-- Helper: is the account suspended or deactivated?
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
          AND (p.is_suspended OR p.deactivated_at IS NOT NULL)
    );
$$;

REVOKE EXECUTE ON FUNCTION chatty.is_account_blocked(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_account_blocked(UUID) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. User preferences
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.user_preferences (
    user_id UUID PRIMARY KEY REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    theme TEXT NOT NULL DEFAULT 'system' CHECK (theme IN ('system', 'light', 'dark')),
    email_notifications BOOLEAN NOT NULL DEFAULT TRUE,
    push_notifications BOOLEAN NOT NULL DEFAULT FALSE,
    in_app_notifications BOOLEAN NOT NULL DEFAULT TRUE,
    allow_mentions TEXT NOT NULL DEFAULT 'everyone'
        CHECK (allow_mentions IN ('everyone', 'followers', 'nobody')),
    allow_messages TEXT NOT NULL DEFAULT 'everyone'
        CHECK (allow_messages IN ('everyone', 'followers', 'nobody')),
    show_activity_status BOOLEAN NOT NULL DEFAULT FALSE,
    cookie_analytics BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE chatty.user_preferences ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON chatty.user_preferences FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON chatty.user_preferences TO authenticated, service_role;
GRANT DELETE ON chatty.user_preferences TO service_role;

DROP POLICY IF EXISTS "Users manage their own preferences" ON chatty.user_preferences;
CREATE POLICY "Users manage their own preferences"
    ON chatty.user_preferences FOR ALL
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

DROP TRIGGER IF EXISTS set_user_preferences_updated_at ON chatty.user_preferences;
CREATE TRIGGER set_user_preferences_updated_at
    BEFORE UPDATE ON chatty.user_preferences
    FOR EACH ROW
    EXECUTE FUNCTION chatty.set_updated_at();

-- ----------------------------------------------------------------------------
-- 6. Profile visibility policy: hide deactivated/suspended accounts from others
--    (suspended accounts remain visible only to moderators, see migration 12)
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS "Profiles are viewable by everyone if public, self, or accepted follower"
    ON chatty.profiles;
CREATE POLICY "Profiles are viewable by everyone if public, self, or accepted follower"
    ON chatty.profiles FOR SELECT
    USING (
        NOT chatty.is_blocked_between(auth.uid(), id)
        AND (
            auth.uid() = id
            OR (
                NOT is_private
                AND deactivated_at IS NULL
                AND NOT is_suspended
            )
            OR (
                deactivated_at IS NULL
                AND NOT is_suspended
                AND chatty.is_accepted_follower(auth.uid(), id)
            )
        )
    );

DROP TRIGGER IF EXISTS set_profiles_updated_at ON chatty.profiles;
CREATE TRIGGER set_profiles_updated_at
    BEFORE UPDATE ON chatty.profiles
    FOR EACH ROW
    EXECUTE FUNCTION chatty.set_updated_at();
