-- ============================================================================
-- Migration: 20260301000017_social_integrity_and_privacy.sql
-- Description: Repairs and hardens migration 15/16 behaviour and completes the
--              social contracts used by Web and Android:
--   1. Permanent platform owner isolation from ordinary administrators.
--   2. Server-enforced field-level profile privacy and self-profile RPC.
--   3. Secure Pages RPCs, role hierarchy, private membership protection and
--      follower counter synchronisation.
--   4. Secure anonymous group posting with masked reads and audited moderator
--      identity disclosure.
--   5. Post management RPCs (edit, hide, restore, archive, unarchive, delete).
--   6. Seven-reaction and sharing RPCs with visibility-safe RLS and counters.
--   7. Verification request submission and reviewed approval workflow.
--   8. Post read RPCs replacing direct table reads so anonymous authors stay
--      hidden from ordinary clients.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. Permanent platform owner + strict super admin separation
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.is_super_admin(check_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT check_user_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM chatty.platform_owner WHERE owner_id = check_user_id
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_super_admin(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_super_admin(UUID) TO postgres, authenticated, service_role;

-- Ensure the known owner profile is recorded if it already exists.
INSERT INTO chatty.platform_owner (owner_id)
SELECT id FROM chatty.profiles WHERE username = 'younes'
ON CONFLICT (owner_id) DO NOTHING;

CREATE OR REPLACE FUNCTION chatty.protect_platform_owner()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user NOT IN ('postgres', 'supabase_admin', 'service_role') THEN
        RAISE EXCEPTION 'The permanent platform owner record cannot be modified' USING ERRCODE = '42501';
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.owner_id IS DISTINCT FROM OLD.owner_id THEN
        RAISE EXCEPTION 'The permanent platform owner identity cannot be changed' USING ERRCODE = '42501';
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_platform_owner() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_protect_platform_owner ON chatty.platform_owner;
CREATE TRIGGER trg_protect_platform_owner
    BEFORE INSERT OR UPDATE OR DELETE ON chatty.platform_owner
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_platform_owner();

DROP POLICY IF EXISTS "Only super admins can modify platform owner" ON chatty.platform_owner;
DROP POLICY IF EXISTS "Platform owner is viewable by everyone" ON chatty.platform_owner;
CREATE POLICY "Platform owner is viewable by everyone"
    ON chatty.platform_owner FOR SELECT
    USING (true);
REVOKE INSERT, UPDATE, DELETE ON chatty.platform_owner FROM anon, authenticated;

-- VIP and verification trigger: relies on trusted internal writes only.
CREATE OR REPLACE FUNCTION chatty.protect_sensitive_profile_fields()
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

    IF (OLD.is_vip IS DISTINCT FROM NEW.is_vip) OR (OLD.vip_title IS DISTINCT FROM NEW.vip_title) THEN
        IF NOT chatty.is_super_admin(auth.uid()) THEN
            RAISE EXCEPTION 'Only the permanent platform owner can modify VIP privileges' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF OLD.verified IS DISTINCT FROM NEW.verified THEN
        IF NOT chatty.is_super_admin(auth.uid()) AND NOT chatty.is_moderator(auth.uid()) THEN
            RAISE EXCEPTION 'Only administrators or moderators can modify verification status' USING ERRCODE = '42501';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_sensitive_profile_fields() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.protect_sensitive_profile_fields() TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 1. Profile privacy model
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.are_friends(user_a UUID, user_b UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT user_a IS NOT NULL AND user_b IS NOT NULL AND user_a <> user_b
       AND EXISTS (
           SELECT 1 FROM chatty.follows
           WHERE follower_id = user_a AND following_id = user_b AND status = 'accepted'
       )
       AND EXISTS (
           SELECT 1 FROM chatty.follows
           WHERE follower_id = user_b AND following_id = user_a AND status = 'accepted'
       );
$$;
REVOKE EXECUTE ON FUNCTION chatty.are_friends(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.are_friends(UUID, UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.profile_field_visible(
    p_owner UUID,
    p_field TEXT,
    p_viewer UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT CASE
        WHEN p_owner IS NULL THEN FALSE
        WHEN p_viewer IS NOT NULL AND p_viewer = p_owner THEN TRUE
        WHEN p_viewer IS NULL THEN
            COALESCE(
                (SELECT p.privacy_settings ->> p_field FROM chatty.profiles p WHERE p.id = p_owner),
                'public'
            ) = 'public'
            AND NOT EXISTS (
                SELECT 1 FROM chatty.profiles p
                WHERE p.id = p_owner AND (p.deactivated_at IS NOT NULL OR p.is_suspended)
            )
        WHEN chatty.is_blocked_between(p_viewer, p_owner) THEN FALSE
        ELSE CASE COALESCE(
            (SELECT p.privacy_settings ->> p_field FROM chatty.profiles p WHERE p.id = p_owner),
            'public'
        )
            WHEN 'public' THEN TRUE
            WHEN 'followers' THEN chatty.is_accepted_follower(p_viewer, p_owner)
            WHEN 'friends' THEN chatty.are_friends(p_viewer, p_owner)
            ELSE FALSE
        END
    END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.profile_field_visible(UUID, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.profile_field_visible(UUID, TEXT, UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.validate_profile_privacy_settings()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_entry RECORD;
BEGIN
    IF NEW.privacy_settings IS NULL THEN
        NEW.privacy_settings := '{}'::jsonb;
    END IF;
    IF jsonb_typeof(NEW.privacy_settings) <> 'object' THEN
        RAISE EXCEPTION 'privacy_settings must be a JSON object' USING ERRCODE = '22023';
    END IF;
    FOR v_entry IN SELECT key, value FROM jsonb_each_text(NEW.privacy_settings) LOOP
        IF v_entry.value NOT IN ('public', 'followers', 'friends', 'private', 'only_me') THEN
            RAISE EXCEPTION 'Invalid privacy audience for %', v_entry.key USING ERRCODE = '22023';
        END IF;
    END LOOP;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.validate_profile_privacy_settings() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_validate_profile_privacy ON chatty.profiles;
CREATE TRIGGER trg_validate_profile_privacy
    BEFORE INSERT OR UPDATE OF privacy_settings ON chatty.profiles
    FOR EACH ROW EXECUTE FUNCTION chatty.validate_profile_privacy_settings();

-- Profile trigger: protect server-managed/counter columns from direct users.
CREATE OR REPLACE FUNCTION chatty.protect_profile_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_profile_write', true) = 'on' THEN
        RETURN NEW;
    END IF;

    NEW.id := OLD.id;
    NEW.username := OLD.username;
    NEW.followers_count := OLD.followers_count;
    NEW.following_count := OLD.following_count;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();
    NEW.is_suspended := OLD.is_suspended;
    NEW.suspended_reason := OLD.suspended_reason;
    NEW.suspended_at := OLD.suspended_at;
    NEW.deactivated_at := OLD.deactivated_at;
    NEW.last_active_at := OLD.last_active_at;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_profile_columns() FROM PUBLIC;

-- Replace the public view with privacy-filtered extended columns.
DROP VIEW IF EXISTS chatty.profiles_public;
CREATE VIEW chatty.profiles_public WITH (security_barrier = true, security_invoker = false) AS
SELECT
    p.id,
    p.username,
    p.display_name,
    p.bio,
    p.avatar_url,
    p.cover_url,
    p.is_private,
    p.followers_count,
    p.following_count,
    p.website,
    CASE
        WHEN p.id = auth.uid() OR (p.location_visible AND p.deactivated_at IS NULL AND NOT p.is_suspended) THEN p.location
        ELSE NULL
    END AS location,
    p.verified,
    p.created_at,
    p.updated_at,
    p.is_vip,
    p.vip_title,
    CASE WHEN chatty.profile_field_visible(p.id, 'first_name', auth.uid()) THEN p.first_name ELSE NULL END AS first_name,
    CASE WHEN chatty.profile_field_visible(p.id, 'last_name', auth.uid()) THEN p.last_name ELSE NULL END AS last_name,
    CASE WHEN chatty.profile_field_visible(p.id, 'dob', auth.uid()) THEN p.dob ELSE NULL END AS dob,
    CASE WHEN chatty.profile_field_visible(p.id, 'gender', auth.uid()) THEN p.gender ELSE NULL END AS gender,
    CASE WHEN chatty.profile_field_visible(p.id, 'marital_status', auth.uid()) THEN p.marital_status ELSE NULL END AS marital_status,
    CASE WHEN chatty.profile_field_visible(p.id, 'employment_status', auth.uid()) THEN p.employment_status ELSE NULL END AS employment_status,
    CASE WHEN chatty.profile_field_visible(p.id, 'job_title', auth.uid()) THEN p.job_title ELSE NULL END AS job_title,
    CASE WHEN chatty.profile_field_visible(p.id, 'workplace', auth.uid()) THEN p.workplace ELSE NULL END AS workplace,
    CASE WHEN chatty.profile_field_visible(p.id, 'education', auth.uid()) THEN p.education ELSE NULL END AS education,
    CASE WHEN chatty.profile_field_visible(p.id, 'city', auth.uid()) THEN p.city ELSE NULL END AS city,
    CASE WHEN chatty.profile_field_visible(p.id, 'country', auth.uid()) THEN p.country ELSE NULL END AS country,
    CASE WHEN chatty.profile_field_visible(p.id, 'interests', auth.uid()) THEN p.interests ELSE NULL END AS interests,
    CASE WHEN chatty.profile_field_visible(p.id, 'social_links', auth.uid()) THEN p.social_links ELSE NULL END AS social_links
FROM chatty.profiles p
WHERE
    NOT chatty.is_blocked_between(auth.uid(), p.id)
    AND (
        auth.uid() = p.id
        OR chatty.is_moderator(auth.uid())
        OR (
            p.deactivated_at IS NULL
            AND p.is_suspended = FALSE
            AND (
                NOT p.is_private
                OR chatty.is_accepted_follower(auth.uid(), p.id)
            )
        )
    );

-- Remove broad table privileges that migration 16 restored.
REVOKE ALL ON chatty.profiles FROM anon, authenticated;
GRANT SELECT (id, username, display_name, bio, avatar_url, cover_url, is_private,
              followers_count, following_count, website, verified, created_at, updated_at,
              is_vip, vip_title)
    ON chatty.profiles TO authenticated;
GRANT UPDATE (display_name, bio, avatar_url, cover_url, is_private, website,
              location, location_visible, first_name, last_name, dob, gender,
              marital_status, employment_status, job_title, workplace, education,
              city, country, interests, social_links, privacy_settings)
    ON chatty.profiles TO authenticated;
GRANT SELECT ON chatty.profiles_public TO anon, authenticated, service_role;

-- Self-profile RPC with all private fields.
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
    privacy_settings JSONB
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
        p.city, p.country, p.interests, p.social_links, p.privacy_settings
    FROM chatty.profiles p
    WHERE p.id = auth.uid();
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_my_profile() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_my_profile() TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Pages helpers, RLS and RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.page_role(p_page_id UUID, p_user_id UUID)
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT pm.role
    FROM chatty.page_members pm
    JOIN chatty.pages pg ON pg.id = pm.page_id
    WHERE pm.page_id = p_page_id
      AND pm.user_id = p_user_id
      AND (pm.role <> 'follower' OR pg.owner_id = p_user_id)
    LIMIT 1;
$$;
REVOKE EXECUTE ON FUNCTION chatty.page_role(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.page_role(UUID, UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.is_page_member(p_page_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_user_id IS NOT NULL AND (
        EXISTS (
            SELECT 1 FROM chatty.pages p
            WHERE p.id = p_page_id AND p.owner_id = p_user_id
        )
        OR EXISTS (
            SELECT 1 FROM chatty.page_members pm
            WHERE pm.page_id = p_page_id AND pm.user_id = p_user_id
        )
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_page_member(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_page_member(UUID, UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.can_view_page(p_page_id UUID, p_viewer UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1 FROM chatty.pages p
        WHERE p.id = p_page_id
          AND (
              NOT p.is_private
              OR p.owner_id = p_viewer
              OR chatty.is_page_member(p.id, p_viewer)
              OR (p_viewer IS NOT NULL AND chatty.is_moderator(p_viewer))
          )
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.can_view_page(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_view_page(UUID, UUID) TO postgres, authenticated, service_role;

DROP POLICY IF EXISTS "Pages are viewable by everyone unless private" ON chatty.pages;
DROP POLICY IF EXISTS "Page owners and admins can update pages" ON chatty.pages;
DROP POLICY IF EXISTS "Page members viewable by everyone" ON chatty.page_members;
DROP POLICY IF EXISTS "Users can follow/unfollow pages" ON chatty.page_members;

CREATE POLICY "Pages are viewable when permitted"
    ON chatty.pages FOR SELECT
    TO authenticated
    USING (chatty.can_view_page(id, auth.uid()));

CREATE POLICY "Page members viewable when page is viewable"
    ON chatty.page_members FOR SELECT
    TO authenticated
    USING (chatty.can_view_page(page_id, auth.uid()));

REVOKE ALL ON chatty.pages, chatty.page_members FROM anon, authenticated;
GRANT SELECT ON chatty.pages TO authenticated, service_role;
GRANT SELECT ON chatty.page_members TO authenticated, service_role;

ALTER TABLE chatty.pages
    ADD COLUMN IF NOT EXISTS verification_status TEXT DEFAULT 'none';

ALTER TABLE chatty.pages DROP CONSTRAINT IF EXISTS pages_verification_status_check;
ALTER TABLE chatty.pages
    ADD CONSTRAINT pages_verification_status_check
    CHECK (verification_status IN ('none', 'pending', 'approved', 'rejected'));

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
    NEW.followers_count := OLD.followers_count;
    NEW.likes_count := OLD.likes_count;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_page_columns() FROM PUBLIC;

DROP TRIGGER IF EXISTS enforce_page_protection ON chatty.pages;
CREATE TRIGGER enforce_page_protection
    BEFORE UPDATE ON chatty.pages
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_page_columns();

CREATE OR REPLACE FUNCTION chatty.sync_page_member_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_page UUID;
    v_previous TEXT;
BEGIN
    v_page := COALESCE(NEW.page_id, OLD.page_id);
    v_previous := current_setting('chatty.internal_page_write', true);
    PERFORM set_config('chatty.internal_page_write', 'on', true);
    UPDATE chatty.pages
       SET followers_count = (
           SELECT COUNT(*) FROM chatty.page_members WHERE page_id = v_page
       )
     WHERE id = v_page;
    PERFORM set_config('chatty.internal_page_write', COALESCE(v_previous, ''), true);
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_page_member_count() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_page_member_count_changed ON chatty.page_members;
CREATE TRIGGER on_page_member_count_changed
    AFTER INSERT OR DELETE ON chatty.page_members
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_page_member_count();

UPDATE chatty.pages p
   SET followers_count = (SELECT COUNT(*) FROM chatty.page_members pm WHERE pm.page_id = p.id);

CREATE OR REPLACE FUNCTION chatty.create_page(
    p_name TEXT,
    p_username TEXT,
    p_description TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_contact_info TEXT DEFAULT NULL,
    p_website TEXT DEFAULT NULL,
    p_is_private BOOLEAN DEFAULT FALSE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_name TEXT := btrim(COALESCE(p_name, ''));
    v_username TEXT := lower(btrim(COALESCE(p_username, '')));
    v_page_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF char_length(v_name) < 1 OR char_length(v_name) > 100 THEN
        RAISE EXCEPTION 'Page name must be 1-100 characters' USING ERRCODE = '22023';
    END IF;
    IF v_username !~ '^[a-z0-9_.]{3,40}$' THEN
        RAISE EXCEPTION 'Page username must be 3-40 lowercase letters, numbers, dots or underscores' USING ERRCODE = '22023';
    END IF;
    IF p_website IS NOT NULL AND btrim(p_website) <> '' AND btrim(p_website) !~* '^https?://[^\s]+$' THEN
        RAISE EXCEPTION 'Invalid website URL' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.pages (
        owner_id, name, username, description, category, contact_info, website, is_private
    ) VALUES (
        v_uid, v_name, v_username,
        NULLIF(btrim(COALESCE(p_description, '')), ''),
        NULLIF(btrim(COALESCE(p_category, '')), ''),
        NULLIF(btrim(COALESCE(p_contact_info, '')), ''),
        NULLIF(btrim(COALESCE(p_website, '')), ''),
        COALESCE(p_is_private, FALSE)
    )
    RETURNING id INTO v_page_id;

    INSERT INTO chatty.page_members (page_id, user_id, role)
    VALUES (v_page_id, v_uid, 'owner');

    RETURN v_page_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_page(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_page(TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.update_page(
    p_page_id UUID,
    p_patch JSONB
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_page chatty.pages%ROWTYPE;
    v_name TEXT;
    v_username TEXT;
    v_description TEXT;
    v_category TEXT;
    v_contact_info TEXT;
    v_website TEXT;
    v_is_private BOOLEAN;
    v_avatar_url TEXT;
    v_cover_url TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT * INTO v_page FROM chatty.pages WHERE id = p_page_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Page not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_page.owner_id <> v_uid
       AND chatty.page_role(p_page_id, v_uid) NOT IN ('owner', 'admin')
       AND NOT chatty.is_super_admin(v_uid) THEN
        RAISE EXCEPTION 'Only page owners and admins can update this page' USING ERRCODE = '42501';
    END IF;
    IF p_patch IS NULL OR jsonb_typeof(p_patch) <> 'object' THEN
        RAISE EXCEPTION 'Invalid page patch' USING ERRCODE = '22023';
    END IF;

    v_name := CASE WHEN p_patch ? 'name' THEN btrim(COALESCE(p_patch ->> 'name', '')) ELSE v_page.name END;
    v_username := CASE WHEN p_patch ? 'username' THEN lower(btrim(COALESCE(p_patch ->> 'username', ''))) ELSE v_page.username END;
    v_description := CASE WHEN p_patch ? 'description' THEN NULLIF(btrim(COALESCE(p_patch ->> 'description', '')), '') ELSE v_page.description END;
    v_category := CASE WHEN p_patch ? 'category' THEN NULLIF(btrim(COALESCE(p_patch ->> 'category', '')), '') ELSE v_page.category END;
    v_contact_info := CASE WHEN p_patch ? 'contact_info' THEN NULLIF(btrim(COALESCE(p_patch ->> 'contact_info', '')), '') ELSE v_page.contact_info END;
    v_website := CASE WHEN p_patch ? 'website' THEN NULLIF(btrim(COALESCE(p_patch ->> 'website', '')), '') ELSE v_page.website END;
    v_is_private := CASE WHEN p_patch ? 'is_private' THEN COALESCE((p_patch ->> 'is_private')::BOOLEAN, FALSE) ELSE v_page.is_private END;
    v_avatar_url := CASE WHEN p_patch ? 'avatar_url' THEN NULLIF(btrim(COALESCE(p_patch ->> 'avatar_url', '')), '') ELSE v_page.avatar_url END;
    v_cover_url := CASE WHEN p_patch ? 'cover_url' THEN NULLIF(btrim(COALESCE(p_patch ->> 'cover_url', '')), '') ELSE v_page.cover_url END;

    IF char_length(v_name) < 1 OR char_length(v_name) > 100 THEN
        RAISE EXCEPTION 'Page name must be 1-100 characters' USING ERRCODE = '22023';
    END IF;
    IF v_username !~ '^[a-z0-9_.]{3,40}$' THEN
        RAISE EXCEPTION 'Invalid page username' USING ERRCODE = '22023';
    END IF;
    IF v_website IS NOT NULL AND v_website !~* '^https?://[^\s]+$' THEN
        RAISE EXCEPTION 'Invalid website URL' USING ERRCODE = '22023';
    END IF;

    UPDATE chatty.pages
       SET name = v_name,
           username = v_username,
           description = v_description,
           category = v_category,
           contact_info = v_contact_info,
           website = v_website,
           is_private = v_is_private,
           avatar_url = v_avatar_url,
           cover_url = v_cover_url
     WHERE id = p_page_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.update_page(UUID, JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.update_page(UUID, JSONB) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.delete_page(p_page_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_owner UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT owner_id INTO v_owner FROM chatty.pages WHERE id = p_page_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF v_owner <> v_uid AND NOT chatty.is_moderator(v_uid) THEN
        RAISE EXCEPTION 'Only the page owner can delete this page' USING ERRCODE = '42501';
    END IF;
    DELETE FROM chatty.pages WHERE id = p_page_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_page(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_page(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.follow_page(p_page_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_page chatty.pages%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_page FROM chatty.pages WHERE id = p_page_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Page not found' USING ERRCODE = 'P0002';
    END IF;
    IF NOT chatty.can_view_page(p_page_id, v_uid) THEN
        RAISE EXCEPTION 'Page is not available' USING ERRCODE = '42501';
    END IF;
    IF v_page.owner_id = v_uid THEN
        RETURN TRUE;
    END IF;
    INSERT INTO chatty.page_members (page_id, user_id, role)
    VALUES (p_page_id, v_uid, 'follower')
    ON CONFLICT (page_id, user_id) DO NOTHING;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.follow_page(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.follow_page(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.unfollow_page(p_page_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT;
    v_owner UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT owner_id INTO v_owner FROM chatty.pages WHERE id = p_page_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF v_owner = v_uid THEN
        RAISE EXCEPTION 'The page owner cannot unfollow their own page' USING ERRCODE = '42501';
    END IF;
    SELECT role INTO v_role FROM chatty.page_members WHERE page_id = p_page_id AND user_id = v_uid;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF v_role IN ('owner', 'admin') THEN
        RAISE EXCEPTION 'Page admins must be removed by the owner' USING ERRCODE = '42501';
    END IF;
    DELETE FROM chatty.page_members WHERE page_id = p_page_id AND user_id = v_uid;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.unfollow_page(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.unfollow_page(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.set_page_member_role(
    p_page_id UUID,
    p_user_id UUID,
    p_role TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_owner UUID;
    v_actor_role TEXT;
    v_target_role TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_role NOT IN ('admin', 'moderator', 'follower') THEN
        RAISE EXCEPTION 'Invalid page role' USING ERRCODE = '22023';
    END IF;
    IF p_user_id = v_uid THEN
        RAISE EXCEPTION 'You cannot change your own page role' USING ERRCODE = '42501';
    END IF;
    SELECT owner_id INTO v_owner FROM chatty.pages WHERE id = p_page_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Page not found' USING ERRCODE = 'P0002';
    END IF;
    IF p_user_id = v_owner THEN
        RAISE EXCEPTION 'The page owner role cannot be changed' USING ERRCODE = '42501';
    END IF;
    SELECT role INTO v_target_role FROM chatty.page_members WHERE page_id = p_page_id AND user_id = p_user_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Page member not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The page owner role cannot be changed' USING ERRCODE = '42501';
    END IF;

    IF v_owner = v_uid OR chatty.is_super_admin(v_uid) THEN
        NULL;
    ELSE
        SELECT pm.role INTO v_actor_role
        FROM chatty.page_members pm
        WHERE pm.page_id = p_page_id AND pm.user_id = v_uid;
        IF v_actor_role = 'admin' AND v_target_role <> 'admin' AND p_role <> 'admin' THEN
            NULL;
        ELSE
            RAISE EXCEPTION 'Not permitted to change this page role' USING ERRCODE = '42501';
        END IF;
    END IF;

    UPDATE chatty.page_members SET role = p_role
     WHERE page_id = p_page_id AND user_id = p_user_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_page_member_role(UUID, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_page_member_role(UUID, UUID, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.remove_page_member(p_page_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_owner UUID;
    v_actor_role TEXT;
    v_target_role TEXT;
    v_deleted INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT owner_id INTO v_owner FROM chatty.pages WHERE id = p_page_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF p_user_id = v_owner THEN
        RAISE EXCEPTION 'The page owner cannot be removed' USING ERRCODE = '42501';
    END IF;
    SELECT role INTO v_target_role FROM chatty.page_members WHERE page_id = p_page_id AND user_id = p_user_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF p_user_id <> v_uid AND v_owner <> v_uid AND NOT chatty.is_super_admin(v_uid) THEN
        SELECT role INTO v_actor_role FROM chatty.page_members WHERE page_id = p_page_id AND user_id = v_uid;
        IF NOT (v_actor_role = 'admin' AND v_target_role IN ('moderator', 'follower')) THEN
            RAISE EXCEPTION 'Not permitted to remove this page member' USING ERRCODE = '42501';
        END IF;
    END IF;

    DELETE FROM chatty.page_members WHERE page_id = p_page_id AND user_id = p_user_id;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    RETURN v_deleted > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.remove_page_member(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.remove_page_member(UUID, UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.get_page_members(p_page_id UUID)
RETURNS TABLE (
    page_id UUID,
    user_id UUID,
    role TEXT,
    created_at TIMESTAMPTZ,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF NOT chatty.can_view_page(p_page_id, auth.uid()) THEN
        RAISE EXCEPTION 'Page is not available' USING ERRCODE = '42501';
    END IF;
    RETURN QUERY
    SELECT pm.page_id, pm.user_id, pm.role, pm.created_at,
           p.username, p.display_name, p.avatar_url
    FROM chatty.page_members pm
    JOIN chatty.profiles p ON p.id = pm.user_id
    WHERE pm.page_id = p_page_id
    ORDER BY CASE pm.role
                 WHEN 'owner' THEN 0 WHEN 'admin' THEN 1
                 WHEN 'moderator' THEN 2 ELSE 3 END,
             pm.created_at ASC;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_page_members(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_page_members(UUID) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Post helper, read RPCs, management RPCs, anonymous support
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.post_author_id(p_post_id UUID)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT author_id FROM chatty.posts WHERE id = p_post_id;
$$;
REVOKE EXECUTE ON FUNCTION chatty.post_author_id(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.post_author_id(UUID) TO postgres, authenticated, service_role;

-- can_view_post: archived posts are hidden from everyone except author/mod.
CREATE OR REPLACE FUNCTION chatty.can_view_post(p_post_id UUID, p_viewer UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM chatty.posts po
        JOIN chatty.profiles pr ON pr.id = po.author_id
        LEFT JOIN chatty.communities c ON c.id = po.community_id
        WHERE po.id = p_post_id
          AND (
              po.is_hidden = FALSE
              OR pr.id = p_viewer
              OR chatty.is_moderator(p_viewer)
          )
          AND (
              po.is_archived = FALSE
              OR pr.id = p_viewer
              OR chatty.is_moderator(p_viewer)
          )
          AND (
              pr.id = p_viewer
              OR chatty.is_moderator(p_viewer)
              OR chatty.is_blocked_between(p_viewer, po.author_id) = FALSE
          )
          AND (
              po.quoted_post_id IS NULL
              OR chatty.can_view_post(po.quoted_post_id, p_viewer)
          )
          AND (
              po.repost_of IS NULL
              OR chatty.can_view_post(po.repost_of, p_viewer)
          )
          AND (
              (
                  po.community_id IS NOT NULL
                  AND c.id IS NOT NULL
                  AND (
                      c.is_private = FALSE
                      OR chatty.is_community_member(po.community_id, p_viewer)
                      OR pr.id = p_viewer
                  )
              )
              OR (
                  po.community_id IS NULL
                  AND (
                      pr.id = p_viewer
                      OR chatty.is_moderator(p_viewer)
                      OR (
                          pr.deactivated_at IS NULL
                          AND pr.is_suspended = FALSE
                          AND (
                              (
                                  po.visibility = 'public'
                                  AND (
                                      pr.is_private = FALSE
                                      OR chatty.is_accepted_follower(p_viewer, pr.id)
                                  )
                              )
                              OR (
                                  po.visibility = 'followers'
                                  AND chatty.is_accepted_follower(p_viewer, pr.id)
                              )
                          )
                      )
                  )
              )
          )
    );
$$;

-- Post column protection: blocks direct tampering, permits trusted RPC writes.
CREATE OR REPLACE FUNCTION chatty.protect_post_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    NEW.id := OLD.id;
    NEW.author_id := OLD.author_id;
    NEW.visibility := OLD.visibility;
    NEW.community_id := OLD.community_id;
    NEW.repost_of := OLD.repost_of;
    NEW.quoted_post_id := OLD.quoted_post_id;
    NEW.link_url := OLD.link_url;
    NEW.link_title := OLD.link_title;
    NEW.link_description := OLD.link_description;
    NEW.link_image := OLD.link_image;
    NEW.location := OLD.location;
    NEW.created_at := OLD.created_at;
    NEW.is_anonymous := OLD.is_anonymous;
    NEW.updated_at := NOW();

    IF current_user IN ('postgres', 'supabase_admin', 'service_role')
       OR current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_post_write', true) = 'on' THEN
        IF NEW.content IS DISTINCT FROM OLD.content THEN
            NEW.edited_at := COALESCE(NEW.edited_at, NOW());
        END IF;
        RETURN NEW;
    END IF;

    NEW.is_hidden := OLD.is_hidden;
    NEW.is_archived := OLD.is_archived;
    NEW.likes_count := OLD.likes_count;
    NEW.comments_count := OLD.comments_count;
    NEW.reposts_count := OLD.reposts_count;
    NEW.shares_count := OLD.shares_count;
    IF NEW.content IS DISTINCT FROM OLD.content THEN
        NEW.edited_at := NOW();
    END IF;
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_post_columns() FROM PUBLIC;

-- Remove direct post table access; all client reads/writes go through RPCs.
REVOKE ALL ON chatty.posts FROM anon, authenticated;
GRANT SELECT ON chatty.posts TO service_role;

-- Comment policies no longer depend on direct SELECT of posts.
DROP POLICY IF EXISTS "Users can comment on visible posts" ON chatty.comments;
CREATE POLICY "Users can comment on visible posts"
    ON chatty.comments FOR INSERT
    TO authenticated
    WITH CHECK (
        author_id = auth.uid()
        AND NOT chatty.is_account_blocked(auth.uid())
        AND NOT is_hidden
        AND chatty.can_view_post(post_id, auth.uid())
        AND (
            parent_id IS NULL
            OR EXISTS (
                SELECT 1 FROM chatty.comments parent
                WHERE parent.id = comments.parent_id
                  AND parent.post_id = comments.post_id
                  AND parent.is_hidden = FALSE
            )
        )
        AND NOT chatty.is_blocked_between(auth.uid(), chatty.post_author_id(post_id))
    );

DROP POLICY IF EXISTS "Authors, post owners and moderators can delete comments" ON chatty.comments;
CREATE POLICY "Authors, post owners and moderators can delete comments"
    ON chatty.comments FOR DELETE
    TO authenticated
    USING (
        author_id = auth.uid()
        OR chatty.is_moderator(auth.uid())
        OR chatty.post_author_id(post_id) = auth.uid()
    );

-- Shared post row shape for read RPCs (author masked for anonymous posts).
CREATE OR REPLACE FUNCTION chatty.get_posts(
    p_post_id UUID DEFAULT NULL,
    p_post_ids UUID[] DEFAULT NULL,
    p_limit INTEGER DEFAULT 40,
    p_offset INTEGER DEFAULT 0,
    p_community_id UUID DEFAULT NULL,
    p_author_id UUID DEFAULT NULL,
    p_following_only BOOLEAN DEFAULT FALSE,
    p_archived BOOLEAN DEFAULT FALSE,
    p_include_hidden BOOLEAN DEFAULT FALSE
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
    WITH bounds AS (
        SELECT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 100) AS page_size,
               GREATEST(COALESCE(p_offset, 0), 0) AS page_offset
    )
    SELECT
        po.id,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE po.author_id END,
        po.content,
        po.visibility,
        po.community_id,
        po.repost_of,
        po.quoted_post_id,
        po.link_url,
        po.link_title,
        po.link_description,
        po.link_image,
        po.location,
        po.likes_count,
        po.comments_count,
        po.reposts_count,
        po.created_at,
        po.updated_at,
        po.edited_at,
        po.is_hidden,
        po.is_archived,
        po.is_anonymous,
        po.shares_count,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.username END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.display_name END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.avatar_url END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE pr.verified END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE pr.is_private END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE COALESCE(pr.is_vip, FALSE) END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.vip_title END
    FROM chatty.posts po
    JOIN chatty.profiles pr ON pr.id = po.author_id
    CROSS JOIN bounds
    WHERE auth.uid() IS NOT NULL
      AND chatty.can_view_post(po.id, auth.uid())
      AND (p_post_id IS NULL OR po.id = p_post_id)
      AND (p_post_ids IS NULL OR po.id = ANY(p_post_ids))
      AND (p_community_id IS NULL OR po.community_id = p_community_id)
      AND (p_author_id IS NULL OR po.author_id = p_author_id)
      AND (
          CASE WHEN COALESCE(p_archived, FALSE)
               THEN po.is_archived AND po.author_id = auth.uid()
               ELSE NOT po.is_archived
          END
      )
      AND (
          COALESCE(p_include_hidden, FALSE) = FALSE
          OR po.is_hidden = FALSE
          OR po.author_id = auth.uid()
          OR chatty.is_moderator(auth.uid())
      )
      AND (
          p_following_only IS FALSE
          OR EXISTS (
              SELECT 1 FROM chatty.follows f
              WHERE f.follower_id = auth.uid()
                AND f.following_id = po.author_id
                AND f.status = 'accepted'
          )
      )
    ORDER BY po.created_at DESC, po.id DESC
    LIMIT (SELECT page_size FROM bounds)
    OFFSET (SELECT page_offset FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_posts(UUID, UUID[], INTEGER, INTEGER, UUID, UUID, BOOLEAN, BOOLEAN, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_posts(UUID, UUID[], INTEGER, INTEGER, UUID, UUID, BOOLEAN, BOOLEAN, BOOLEAN)
    TO postgres, authenticated, service_role;

-- search_posts returns the same full row shape with masked anonymous authors.
DROP FUNCTION IF EXISTS chatty.search_posts(TEXT, TEXT, TIMESTAMPTZ, UUID, INTEGER);
CREATE FUNCTION chatty.search_posts(
    p_query TEXT DEFAULT NULL,
    p_hashtag TEXT DEFAULT NULL,
    p_cursor_created_at TIMESTAMPTZ DEFAULT NULL,
    p_cursor_id UUID DEFAULT NULL,
    p_limit INTEGER DEFAULT 20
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
        SELECT
            NULLIF(btrim(COALESCE(p_query, '')), '') AS term,
            '%' || replace(replace(replace(btrim(COALESCE(p_query, '')), '\', '\\'), '%', '\%'), '_', '\_') || '%' AS pattern,
            NULLIF(lower(ltrim(COALESCE(p_hashtag, ''), '#')), '') AS tag,
            LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50) AS page_size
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
      AND chatty.can_view_post(po.id, auth.uid())
      AND po.is_hidden = FALSE
      AND po.is_archived = FALSE
      AND (
          (params.term IS NULL AND params.tag IS NULL)
          OR (params.term IS NOT NULL AND po.content ILIKE params.pattern ESCAPE '\')
          OR (
              params.tag IS NOT NULL
              AND EXISTS (
                  SELECT 1 FROM chatty.post_hashtags ph
                  JOIN chatty.hashtags h ON h.id = ph.hashtag_id
                  WHERE ph.post_id = po.id AND h.tag = params.tag
              )
          )
      )
      AND (
          p_cursor_created_at IS NULL
          OR (p_cursor_id IS NOT NULL AND (po.created_at, po.id) < (p_cursor_created_at, p_cursor_id))
      )
    ORDER BY po.created_at DESC, po.id DESC
    LIMIT (SELECT page_size FROM params);
$$;
REVOKE EXECUTE ON FUNCTION chatty.search_posts(TEXT, TEXT, TIMESTAMPTZ, UUID, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.search_posts(TEXT, TEXT, TIMESTAMPTZ, UUID, INTEGER)
    TO postgres, authenticated, service_role;

-- get_feed_posts: keep old signature but mask anonymous authors.
DROP FUNCTION IF EXISTS chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID);
CREATE FUNCTION chatty.get_feed_posts(
    p_cursor_created_at TIMESTAMPTZ DEFAULT NULL,
    p_cursor_id UUID DEFAULT NULL,
    p_limit INTEGER DEFAULT 40,
    p_following_only BOOLEAN DEFAULT FALSE,
    p_community_id UUID DEFAULT NULL,
    p_author_id UUID DEFAULT NULL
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
    author_username VARCHAR(30),
    author_display_name VARCHAR(50),
    author_avatar_url TEXT,
    author_verified BOOLEAN,
    author_is_private BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH bounds AS (
        SELECT LEAST(GREATEST(COALESCE(p_limit, 40), 1), 50) AS page_size
    )
    SELECT
        po.id,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE po.author_id END,
        po.content, po.visibility, po.community_id, po.repost_of, po.quoted_post_id,
        po.link_url, po.link_title, po.link_description, po.link_image, po.location,
        po.likes_count, po.comments_count, po.reposts_count,
        po.created_at, po.updated_at, po.edited_at, po.is_hidden,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.username END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.display_name END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN NULL ELSE pr.avatar_url END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE pr.verified END,
        CASE WHEN po.is_anonymous AND po.author_id <> auth.uid() THEN FALSE ELSE pr.is_private END
    FROM chatty.posts po
    JOIN chatty.profiles pr ON pr.id = po.author_id
    CROSS JOIN bounds
    WHERE auth.uid() IS NOT NULL
      AND chatty.can_view_post(po.id, auth.uid())
      AND po.is_hidden = FALSE
      AND (p_community_id IS NULL OR po.community_id = p_community_id)
      AND (p_author_id IS NULL OR po.author_id = p_author_id)
      AND (
          p_following_only IS FALSE
          OR EXISTS (
              SELECT 1 FROM chatty.follows f
              WHERE f.follower_id = auth.uid() AND f.following_id = po.author_id AND f.status = 'accepted'
          )
      )
      AND (
          p_cursor_created_at IS NULL
          OR (p_cursor_id IS NOT NULL AND (po.created_at, po.id) < (p_cursor_created_at, p_cursor_id))
      )
    ORDER BY po.created_at DESC, po.id DESC
    LIMIT (SELECT page_size FROM bounds);
$$;
REVOKE EXECUTE ON FUNCTION chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_feed_posts(TIMESTAMPTZ, UUID, INTEGER, BOOLEAN, UUID, UUID)
    TO postgres, authenticated, service_role;

-- create_post with secure anonymous community posting.
DROP FUNCTION IF EXISTS chatty.create_post(TEXT, TEXT, UUID, JSONB, TEXT[], UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT);
CREATE FUNCTION chatty.create_post(
    p_content TEXT DEFAULT '',
    p_visibility TEXT DEFAULT 'public',
    p_community_id UUID DEFAULT NULL,
    p_media JSONB DEFAULT '[]'::jsonb,
    p_poll_options TEXT[] DEFAULT NULL,
    p_repost_of UUID DEFAULT NULL,
    p_quoted_post_id UUID DEFAULT NULL,
    p_location TEXT DEFAULT NULL,
    p_link_url TEXT DEFAULT NULL,
    p_link_title TEXT DEFAULT NULL,
    p_link_description TEXT DEFAULT NULL,
    p_link_image TEXT DEFAULT NULL,
    p_is_anonymous BOOLEAN DEFAULT FALSE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_content TEXT := btrim(COALESCE(p_content, ''));
    v_visibility TEXT := COALESCE(NULLIF(p_visibility, ''), 'public');
    v_media JSONB := COALESCE(p_media, '[]'::jsonb);
    v_item JSONB;
    v_type TEXT;
    v_path TEXT;
    v_url TEXT;
    v_count INTEGER;
    v_video_count INTEGER := 0;
    v_options TEXT[];
    v_option TEXT;
    v_option_count INTEGER;
    v_distinct_count INTEGER;
    v_position SMALLINT := 0;
    v_is_repost BOOLEAN := p_repost_of IS NOT NULL;
    v_is_anonymous BOOLEAN := COALESCE(p_is_anonymous, FALSE);
    v_post_id UUID;
    v_target chatty.posts%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF v_is_anonymous AND (p_community_id IS NULL OR v_is_repost) THEN
        RAISE EXCEPTION 'Anonymous posting is only allowed inside a community' USING ERRCODE = '22023';
    END IF;

    IF char_length(v_content) > 2000 THEN
        RAISE EXCEPTION 'Post content exceeds 2000 characters' USING ERRCODE = '22023';
    END IF;

    IF v_is_repost THEN
        IF v_content <> '' OR jsonb_array_length(v_media) > 0 OR p_quoted_post_id IS NOT NULL
           OR p_poll_options IS NOT NULL OR p_community_id IS NOT NULL THEN
            RAISE EXCEPTION 'Reposts cannot include content, media, polls or communities' USING ERRCODE = '22023';
        END IF;
        SELECT * INTO v_target FROM chatty.posts WHERE id = p_repost_of;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Original post not found' USING ERRCODE = 'P0002';
        END IF;
        IF v_target.repost_of IS NOT NULL THEN
            RAISE EXCEPTION 'Reposts of reposts are not supported' USING ERRCODE = '22023';
        END IF;
        IF NOT chatty.can_view_post(p_repost_of, v_uid) THEN
            RAISE EXCEPTION 'Original post is not available' USING ERRCODE = '42501';
        END IF;
        IF EXISTS (SELECT 1 FROM chatty.posts WHERE author_id = v_uid AND repost_of = p_repost_of) THEN
            RAISE EXCEPTION 'Post already reposted' USING ERRCODE = '23505';
        END IF;
        v_visibility := 'public';
    END IF;

    IF p_quoted_post_id IS NOT NULL THEN
        IF NOT EXISTS (SELECT 1 FROM chatty.posts WHERE id = p_quoted_post_id) THEN
            RAISE EXCEPTION 'Quoted post not found' USING ERRCODE = 'P0002';
        END IF;
        IF NOT chatty.can_view_post(p_quoted_post_id, v_uid) THEN
            RAISE EXCEPTION 'Quoted post is not available' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF p_community_id IS NOT NULL THEN
        IF NOT chatty.can_post_in_community(p_community_id, v_uid) THEN
            RAISE EXCEPTION 'You must be an active member to post in this community' USING ERRCODE = '42501';
        END IF;
        v_visibility := 'community';
    ELSIF v_visibility NOT IN ('public', 'followers', 'private') THEN
        RAISE EXCEPTION 'Invalid post visibility' USING ERRCODE = '22023';
    END IF;

    IF jsonb_typeof(v_media) <> 'array' THEN
        RAISE EXCEPTION 'Invalid media payload' USING ERRCODE = '22023';
    END IF;
    v_count := jsonb_array_length(v_media);
    IF v_count > 4 THEN
        RAISE EXCEPTION 'A post can include at most 4 media items' USING ERRCODE = '22023';
    END IF;
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_media) LOOP
        v_type := v_item ->> 'type';
        v_path := v_item ->> 'storage_path';
        v_url := v_item ->> 'url';
        IF v_type NOT IN ('image', 'video') THEN
            RAISE EXCEPTION 'Unsupported media type' USING ERRCODE = '22023';
        END IF;
        IF v_path IS NULL OR v_path NOT LIKE v_uid::TEXT || '/%' OR position('..' IN v_path) > 0 THEN
            RAISE EXCEPTION 'Media path is not owned by the author' USING ERRCODE = '42501';
        END IF;
        IF v_url IS NULL OR v_url !~* '^https?://[^\s]+$' THEN
            RAISE EXCEPTION 'Invalid media URL' USING ERRCODE = '22023';
        END IF;
        IF v_type = 'video' THEN
            v_video_count := v_video_count + 1;
        END IF;
    END LOOP;
    IF v_video_count > 1 THEN
        RAISE EXCEPTION 'A post can include at most one video' USING ERRCODE = '22023';
    END IF;
    IF v_video_count = 1 AND v_count > 1 THEN
        RAISE EXCEPTION 'A video cannot be combined with other media' USING ERRCODE = '22023';
    END IF;

    IF p_poll_options IS NOT NULL THEN
        v_option_count := COALESCE(array_length(p_poll_options, 1), 0);
        IF v_option_count > 0 THEN
            IF v_is_repost OR v_count > 0 OR p_quoted_post_id IS NOT NULL THEN
                RAISE EXCEPTION 'Polls cannot be combined with media, quotes or reposts' USING ERRCODE = '22023';
            END IF;
            IF v_option_count < 2 OR v_option_count > 4 THEN
                RAISE EXCEPTION 'Polls require between 2 and 4 options' USING ERRCODE = '22023';
            END IF;
            SELECT array_agg(btrim(opt)) INTO v_options FROM unnest(p_poll_options) AS opt;
            IF EXISTS (SELECT 1 FROM unnest(v_options) AS opt WHERE opt IS NULL OR char_length(opt) < 1 OR char_length(opt) > 100) THEN
                RAISE EXCEPTION 'Each poll option must be 1-100 characters' USING ERRCODE = '22023';
            END IF;
            SELECT COUNT(DISTINCT lower(opt)) INTO v_distinct_count FROM unnest(v_options) AS opt;
            IF v_distinct_count <> v_option_count THEN
                RAISE EXCEPTION 'Poll options must be unique' USING ERRCODE = '22023';
            END IF;
        END IF;
    END IF;

    IF v_content = '' AND v_count = 0
       AND COALESCE(array_length(p_poll_options, 1), 0) = 0
       AND p_quoted_post_id IS NULL AND NOT v_is_repost THEN
        RAISE EXCEPTION 'A post requires text, media, a poll or a quoted post' USING ERRCODE = '22023';
    END IF;

    IF p_location IS NOT NULL AND char_length(p_location) > 100 THEN
        RAISE EXCEPTION 'Location is too long' USING ERRCODE = '22023';
    END IF;
    IF p_link_url IS NOT NULL AND (p_link_url !~* '^https?://[^\s]+$' OR char_length(p_link_url) > 1000) THEN
        RAISE EXCEPTION 'Invalid link URL' USING ERRCODE = '22023';
    END IF;
    IF p_link_title IS NOT NULL AND char_length(p_link_title) > 200 THEN
        RAISE EXCEPTION 'Link title is too long' USING ERRCODE = '22023';
    END IF;
    IF p_link_description IS NOT NULL AND char_length(p_link_description) > 500 THEN
        RAISE EXCEPTION 'Link description is too long' USING ERRCODE = '22023';
    END IF;
    IF p_link_image IS NOT NULL AND p_link_image !~* '^https?://[^\s]+$' THEN
        RAISE EXCEPTION 'Invalid link image URL' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.posts (
        author_id, content, visibility, community_id, repost_of, quoted_post_id,
        location, link_url, link_title, link_description, link_image, is_anonymous
    ) VALUES (
        v_uid, v_content, v_visibility, p_community_id, p_repost_of, p_quoted_post_id,
        NULLIF(btrim(COALESCE(p_location, '')), ''),
        NULLIF(p_link_url, ''), NULLIF(p_link_title, ''),
        NULLIF(p_link_description, ''), NULLIF(p_link_image, ''),
        v_is_anonymous
    )
    RETURNING id INTO v_post_id;

    FOR v_item IN SELECT value FROM jsonb_array_elements(v_media) LOOP
        INSERT INTO chatty.post_media (
            post_id, media_type, storage_path, url, thumbnail_url,
            width, height, duration_seconds, alt_text, position
        ) VALUES (
            v_post_id, v_item ->> 'type', v_item ->> 'storage_path', v_item ->> 'url',
            NULLIF(v_item ->> 'thumbnail_url', ''),
            CASE WHEN (v_item ->> 'width') ~ '^[0-9]{1,5}$' THEN (v_item ->> 'width')::INTEGER END,
            CASE WHEN (v_item ->> 'height') ~ '^[0-9]{1,5}$' THEN (v_item ->> 'height')::INTEGER END,
            CASE WHEN (v_item ->> 'duration_seconds') ~ '^[0-9]{1,6}(\.[0-9]{1,2})?$' THEN (v_item ->> 'duration_seconds')::NUMERIC(8,2) END,
            left(NULLIF(v_item ->> 'alt_text', ''), 300),
            v_position
        );
        v_position := v_position + 1;
    END LOOP;

    IF p_poll_options IS NOT NULL AND COALESCE(array_length(p_poll_options, 1), 0) > 0 THEN
        v_position := 0;
        FOREACH v_option IN ARRAY v_options LOOP
            INSERT INTO chatty.poll_options (post_id, option_text, position)
            VALUES (v_post_id, v_option, v_position);
            v_position := v_position + 1;
        END LOOP;
    END IF;

    RETURN v_post_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_post(TEXT, TEXT, UUID, JSONB, TEXT[], UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_post(TEXT, TEXT, UUID, JSONB, TEXT[], UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.update_post_content(p_post_id UUID, p_content TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_content TEXT := btrim(COALESCE(p_content, ''));
    v_post chatty.posts%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF char_length(v_content) < 1 OR char_length(v_content) > 2000 THEN
        RAISE EXCEPTION 'Post content must be 1-2000 characters' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_post FROM chatty.posts WHERE id = p_post_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_post.author_id <> v_uid THEN
        RAISE EXCEPTION 'Only the author can edit this post' USING ERRCODE = '42501';
    END IF;
    IF v_post.repost_of IS NOT NULL THEN
        RAISE EXCEPTION 'Reposts cannot be edited' USING ERRCODE = '22023';
    END IF;
    UPDATE chatty.posts SET content = v_content WHERE id = p_post_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.update_post_content(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.update_post_content(UUID, TEXT) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.delete_post(p_post_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_author UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT author_id INTO v_author FROM chatty.posts WHERE id = p_post_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_author <> v_uid AND NOT chatty.is_moderator(v_uid) THEN
        RAISE EXCEPTION 'Not permitted to delete this post' USING ERRCODE = '42501';
    END IF;
    DELETE FROM chatty.posts WHERE id = p_post_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_post(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_post(UUID) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.set_post_hidden(p_post_id UUID, p_hidden BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_author UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT author_id INTO v_author FROM chatty.posts WHERE id = p_post_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_author <> v_uid AND NOT chatty.is_moderator(v_uid) THEN
        RAISE EXCEPTION 'Not permitted to change this post' USING ERRCODE = '42501';
    END IF;
    UPDATE chatty.posts SET is_hidden = COALESCE(p_hidden, TRUE) WHERE id = p_post_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_post_hidden(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_post_hidden(UUID, BOOLEAN) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.set_post_archived(p_post_id UUID, p_archived BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_author UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    SELECT author_id INTO v_author FROM chatty.posts WHERE id = p_post_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_author <> v_uid THEN
        RAISE EXCEPTION 'Only the author can archive or restore this post' USING ERRCODE = '42501';
    END IF;
    UPDATE chatty.posts SET is_archived = COALESCE(p_archived, TRUE) WHERE id = p_post_id;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_post_archived(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_post_archived(UUID, BOOLEAN) TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.reveal_anonymous_author(p_post_id UUID)
RETURNS TABLE (
    author_id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_post chatty.posts%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF NOT (chatty.is_moderator(v_uid) OR chatty.is_super_admin(v_uid)) THEN
        RAISE EXCEPTION 'Moderator role required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_post FROM chatty.posts WHERE id = p_post_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Post not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_post.is_anonymous = FALSE THEN
        RAISE EXCEPTION 'Post is not anonymous' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.audit_logs (actor_id, action, entity_type, entity_id, metadata)
    VALUES (v_uid, 'moderation.reveal_anonymous_author', 'post', p_post_id,
            jsonb_build_object('author_id', v_post.author_id));

    RETURN QUERY
    SELECT p.id, p.username, p.display_name, p.avatar_url
    FROM chatty.profiles p
    WHERE p.id = v_post.author_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.reveal_anonymous_author(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.reveal_anonymous_author(UUID) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Reactions and sharing
-- ----------------------------------------------------------------------------
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON chatty.post_reactions FROM anon, authenticated;
DROP POLICY IF EXISTS "Reactions are viewable by everyone" ON chatty.post_reactions;
DROP POLICY IF EXISTS "Users can manage their own reactions" ON chatty.post_reactions;
CREATE POLICY "Reactions are viewable when the post is viewable"
    ON chatty.post_reactions FOR SELECT
    TO authenticated
    USING (chatty.can_view_post(post_id, auth.uid()));

CREATE OR REPLACE FUNCTION chatty.set_post_reaction(
    p_post_id UUID,
    p_reaction_type TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF NOT chatty.can_view_post(p_post_id, v_uid) THEN
        RAISE EXCEPTION 'Post is not available' USING ERRCODE = '42501';
    END IF;
    IF p_reaction_type IS NULL THEN
        DELETE FROM chatty.post_reactions WHERE post_id = p_post_id AND user_id = v_uid;
        RETURN TRUE;
    END IF;
    IF p_reaction_type NOT IN ('like', 'love', 'haha', 'wow', 'sad', 'angry', 'support') THEN
        RAISE EXCEPTION 'Invalid reaction type' USING ERRCODE = '22023';
    END IF;
    INSERT INTO chatty.post_reactions (post_id, user_id, reaction_type)
    VALUES (p_post_id, v_uid, p_reaction_type)
    ON CONFLICT (post_id, user_id) DO UPDATE SET reaction_type = EXCLUDED.reaction_type;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_post_reaction(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_post_reaction(UUID, TEXT) TO postgres, authenticated, service_role;

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON chatty.post_shares FROM anon, authenticated;
DROP POLICY IF EXISTS "Post shares are viewable by everyone" ON chatty.post_shares;
DROP POLICY IF EXISTS "Authenticated users can share posts" ON chatty.post_shares;
CREATE POLICY "Post shares are viewable when the post is viewable"
    ON chatty.post_shares FOR SELECT
    TO authenticated
    USING (chatty.can_view_post(post_id, auth.uid()));

CREATE OR REPLACE FUNCTION chatty.sync_post_share_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_previous TEXT;
BEGIN
    v_previous := current_setting('chatty.internal_post_write', true);
    PERFORM set_config('chatty.internal_post_write', 'on', true);
    IF TG_OP = 'INSERT' THEN
        UPDATE chatty.posts SET shares_count = shares_count + 1 WHERE id = NEW.post_id;
    ELSE
        UPDATE chatty.posts SET shares_count = GREATEST(shares_count - 1, 0) WHERE id = OLD.post_id;
    END IF;
    PERFORM set_config('chatty.internal_post_write', COALESCE(v_previous, ''), true);
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_post_share_count() FROM PUBLIC;

DROP TRIGGER IF EXISTS on_post_share_changed ON chatty.post_shares;
CREATE TRIGGER on_post_share_changed
    AFTER INSERT OR DELETE ON chatty.post_shares
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_post_share_count();

UPDATE chatty.posts p
   SET shares_count = (SELECT COUNT(*) FROM chatty.post_shares s WHERE s.post_id = p.id);

CREATE OR REPLACE FUNCTION chatty.share_post(
    p_post_id UUID,
    p_target_type TEXT,
    p_target_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_share_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF p_target_type NOT IN ('feed', 'community', 'page', 'link') THEN
        RAISE EXCEPTION 'Invalid share target' USING ERRCODE = '22023';
    END IF;
    IF NOT chatty.can_view_post(p_post_id, v_uid) THEN
        RAISE EXCEPTION 'Post is not available' USING ERRCODE = '42501';
    END IF;

    IF p_target_type IN ('feed', 'link') THEN
        IF p_target_id IS NOT NULL THEN
            RAISE EXCEPTION 'This share target does not accept an id' USING ERRCODE = '22023';
        END IF;
    ELSIF p_target_type = 'community' THEN
        IF p_target_id IS NULL OR NOT chatty.can_post_in_community(p_target_id, v_uid) THEN
            RAISE EXCEPTION 'You must be an active community member to share here' USING ERRCODE = '42501';
        END IF;
    ELSIF p_target_type = 'page' THEN
        IF p_target_id IS NULL OR NOT chatty.can_view_page(p_target_id, v_uid) THEN
            RAISE EXCEPTION 'Page is not available' USING ERRCODE = '42501';
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM chatty.pages p
            WHERE p.id = p_target_id AND p.owner_id = v_uid
        ) AND chatty.page_role(p_target_id, v_uid) NOT IN ('owner', 'admin') THEN
            RAISE EXCEPTION 'Only page owners and admins can share to this page' USING ERRCODE = '42501';
        END IF;
    END IF;

    INSERT INTO chatty.post_shares (post_id, user_id, target_type, target_id)
    VALUES (p_post_id, v_uid, p_target_type, p_target_id)
    RETURNING id INTO v_share_id;
    RETURN v_share_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.share_post(UUID, TEXT, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.share_post(UUID, TEXT, UUID) TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 5. Verification workflow
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.verification_requests DROP CONSTRAINT IF EXISTS verification_requests_status_check;
ALTER TABLE chatty.verification_requests
    ADD CONSTRAINT verification_requests_status_check
    CHECK (status IN ('pending', 'approved', 'rejected'));
ALTER TABLE chatty.verification_requests DROP CONSTRAINT IF EXISTS verification_requests_target_type_check;
ALTER TABLE chatty.verification_requests
    ADD CONSTRAINT verification_requests_target_type_check
    CHECK (target_type IN ('profile', 'page'));

CREATE UNIQUE INDEX IF NOT EXISTS verification_requests_one_pending_idx
    ON chatty.verification_requests (target_type, target_id)
    WHERE status = 'pending';

REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON chatty.verification_requests FROM anon, authenticated;
GRANT SELECT ON chatty.verification_requests TO authenticated, service_role;

DROP POLICY IF EXISTS "Users can create verification requests" ON chatty.verification_requests;
DROP POLICY IF EXISTS "Admins can update verification requests" ON chatty.verification_requests;
DROP POLICY IF EXISTS "Users can view their own verification requests" ON chatty.verification_requests;
CREATE POLICY "Users can view their own verification requests"
    ON chatty.verification_requests FOR SELECT
    TO authenticated
    USING (user_id = auth.uid() OR chatty.is_moderator(auth.uid()) OR chatty.is_super_admin(auth.uid()));

CREATE OR REPLACE FUNCTION chatty.submit_verification_request(
    p_target_type TEXT,
    p_target_id UUID,
    p_proof_documents TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_proof TEXT := btrim(COALESCE(p_proof_documents, ''));
    v_request_id UUID;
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
    IF char_length(v_proof) < 1 OR char_length(v_proof) > 2000 THEN
        RAISE EXCEPTION 'Verification proof must be 1-2000 characters' USING ERRCODE = '22023';
    END IF;

    IF p_target_type = 'profile' THEN
        IF p_target_id IS NULL OR p_target_id <> v_uid THEN
            RAISE EXCEPTION 'You can only request verification for your own profile' USING ERRCODE = '42501';
        END IF;
    ELSE
        IF p_target_id IS NULL OR NOT EXISTS (
            SELECT 1 FROM chatty.pages p
            WHERE p.id = p_target_id AND p.owner_id = v_uid
        ) AND chatty.page_role(p_target_id, v_uid) NOT IN ('owner', 'admin') THEN
            RAISE EXCEPTION 'Only page owners and admins can request page verification' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF EXISTS (
        SELECT 1 FROM chatty.verification_requests
        WHERE target_type = p_target_type AND target_id = p_target_id AND status = 'pending'
    ) THEN
        RAISE EXCEPTION 'A verification request is already pending for this target' USING ERRCODE = '23505';
    END IF;

    INSERT INTO chatty.verification_requests (user_id, target_type, target_id, proof_documents)
    VALUES (v_uid, p_target_type, p_target_id, v_proof)
    RETURNING id INTO v_request_id;
    RETURN v_request_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.submit_verification_request(TEXT, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.submit_verification_request(TEXT, UUID, TEXT)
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
           SET status = 'approved', rejection_reason = NULL, updated_at = NOW()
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
        UPDATE chatty.verification_requests
           SET status = 'rejected',
               rejection_reason = NULLIF(btrim(COALESCE(p_rejection_reason, '')), ''),
               updated_at = NOW()
         WHERE id = p_request_id;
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
        jsonb_build_object('request_id', p_request_id, 'user_id', v_req.user_id)
    );

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.review_verification_request(UUID, BOOLEAN, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.review_verification_request(UUID, BOOLEAN, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.list_verification_requests(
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
    proof_documents TEXT,
    status TEXT,
    rejection_reason TEXT,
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
        vr.proof_documents, vr.status, vr.rejection_reason, vr.created_at, vr.updated_at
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
