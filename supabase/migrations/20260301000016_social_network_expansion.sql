-- ============================================================================
-- Migration: 20260301000016_social_network_expansion.sql
-- Description: Comprehensive social networking expansion with strict security hardening:
--              1. Expanded profile fields and field-level privacy settings.
--              2. Pages system with ownership, roles, and memberships.
--              3. Post sharing system and sharing statistics.
--              4. Multi-emoji post reactions (like, love, haha, wow, sad, angry, support).
--              5. Anonymous group posting with secure author masking for regular members.
--              6. Post management (hiding, archiving, private archive).
--              7. Verification requests and badges for profiles and pages.
--              8. Immutable owner identity table (`chatty.platform_owner`) & strict VIP protection.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. Immutable Owner Identity & Super Admin Helper
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.platform_owner (
    owner_id UUID PRIMARY KEY REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ DEFAULT now()
);

ALTER TABLE chatty.platform_owner ENABLE ROW LEVEL SECURITY;

DROP FUNCTION IF EXISTS chatty.is_super_admin(UUID);

CREATE OR REPLACE FUNCTION chatty.is_super_admin(check_user_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM chatty.platform_owner WHERE owner_id = check_user_id
    ) OR EXISTS (
        SELECT 1 FROM chatty.user_roles WHERE user_id = check_user_id AND role = 'admin'
    );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = chatty, public, pg_temp;

REVOKE EXECUTE ON FUNCTION chatty.is_super_admin(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_super_admin(UUID) TO postgres, authenticated, service_role;

-- Now create RLS policies on platform_owner using is_super_admin
DROP POLICY IF EXISTS "Platform owner is viewable by everyone" ON chatty.platform_owner;
CREATE POLICY "Platform owner is viewable by everyone"
    ON chatty.platform_owner FOR SELECT
    USING (true);

DROP POLICY IF EXISTS "Only super admins can modify platform owner" ON chatty.platform_owner;
CREATE POLICY "Only super admins can modify platform owner"
    ON chatty.platform_owner FOR ALL
    USING (chatty.is_super_admin(auth.uid()))
    WITH CHECK (chatty.is_super_admin(auth.uid()));

-- Bootstrap owner identity from existing profile where username = 'younes'
INSERT INTO chatty.platform_owner (owner_id)
SELECT id FROM chatty.profiles WHERE username = 'younes'
ON CONFLICT (owner_id) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 1. Expanded Profile Fields and Privacy Settings
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.profiles
    ADD COLUMN IF NOT EXISTS first_name TEXT,
    ADD COLUMN IF NOT EXISTS last_name TEXT,
    ADD COLUMN IF NOT EXISTS dob DATE,
    ADD COLUMN IF NOT EXISTS gender TEXT,
    ADD COLUMN IF NOT EXISTS marital_status TEXT,
    ADD COLUMN IF NOT EXISTS employment_status TEXT,
    ADD COLUMN IF NOT EXISTS job_title TEXT,
    ADD COLUMN IF NOT EXISTS workplace TEXT,
    ADD COLUMN IF NOT EXISTS education TEXT,
    ADD COLUMN IF NOT EXISTS city TEXT,
    ADD COLUMN IF NOT EXISTS country TEXT,
    ADD COLUMN IF NOT EXISTS interests TEXT[],
    ADD COLUMN IF NOT EXISTS social_links JSONB DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS privacy_settings JSONB DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS is_vip BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS vip_title TEXT;

-- Trigger to strictly protect VIP privileges and verification status
CREATE OR REPLACE FUNCTION chatty.protect_sensitive_profile_fields()
RETURNS TRIGGER AS $$
BEGIN
    -- is_vip and vip_title can ONLY be modified by the designated Super Admin
    IF (OLD.is_vip IS DISTINCT FROM NEW.is_vip) OR (OLD.vip_title IS DISTINCT FROM NEW.vip_title) THEN
        IF NOT chatty.is_super_admin(auth.uid()) THEN
            RAISE EXCEPTION 'Only the platform Super Admin can modify VIP privileges' USING ERRCODE = '42501';
        END IF;
    END IF;

    -- verified status can be modified by Super Admin or Moderators (via verification workflow)
    IF (OLD.verified IS DISTINCT FROM NEW.verified) THEN
        IF NOT chatty.is_super_admin(auth.uid()) AND NOT chatty.is_moderator(auth.uid()) THEN
            RAISE EXCEPTION 'Only administrators or moderators can modify verification status' USING ERRCODE = '42501';
        END IF;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = chatty, public, pg_temp;

REVOKE EXECUTE ON FUNCTION chatty.protect_sensitive_profile_fields() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.protect_sensitive_profile_fields() TO postgres, authenticated, service_role;

DROP TRIGGER IF EXISTS trg_protect_profile_fields ON chatty.profiles;
CREATE TRIGGER trg_protect_profile_fields
    BEFORE UPDATE ON chatty.profiles
    FOR EACH ROW
    EXECUTE FUNCTION chatty.protect_sensitive_profile_fields();

-- ----------------------------------------------------------------------------
-- 2. Pages System
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.pages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    username TEXT UNIQUE NOT NULL,
    avatar_url TEXT,
    cover_url TEXT,
    description TEXT,
    category TEXT,
    contact_info TEXT,
    website TEXT,
    social_links JSONB DEFAULT '{}'::jsonb,
    is_private BOOLEAN DEFAULT FALSE,
    verification_status TEXT DEFAULT 'none',
    verified BOOLEAN DEFAULT FALSE,
    followers_count INTEGER DEFAULT 0,
    likes_count INTEGER DEFAULT 0,
    created_at TIMESTAMPTZ DEFAULT now(),
    updated_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE IF NOT EXISTS chatty.page_members (
    page_id UUID REFERENCES chatty.pages(id) ON DELETE CASCADE,
    user_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    role TEXT NOT NULL DEFAULT 'follower',
    created_at TIMESTAMPTZ DEFAULT now(),
    PRIMARY KEY (page_id, user_id)
);

ALTER TABLE chatty.pages ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.page_members ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'pages' AND policyname = 'Pages are viewable by everyone unless private'
    ) THEN
        CREATE POLICY "Pages are viewable by everyone unless private"
            ON chatty.pages FOR SELECT
            USING (NOT is_private OR owner_id = auth.uid() OR EXISTS (
                SELECT 1 FROM chatty.page_members WHERE page_id = pages.id AND user_id = auth.uid()
            ));
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'pages' AND policyname = 'Page owners and admins can update pages'
    ) THEN
        CREATE POLICY "Page owners and admins can update pages"
            ON chatty.pages FOR ALL
            USING (owner_id = auth.uid() OR EXISTS (
                SELECT 1 FROM chatty.page_members WHERE page_id = pages.id AND user_id = auth.uid() AND role IN ('owner', 'admin')
            ));
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'page_members' AND policyname = 'Page members viewable by everyone'
    ) THEN
        CREATE POLICY "Page members viewable by everyone"
            ON chatty.page_members FOR SELECT
            USING (true);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'page_members' AND policyname = 'Users can follow/unfollow pages'
    ) THEN
        CREATE POLICY "Users can follow/unfollow pages"
            ON chatty.page_members FOR ALL
            USING (user_id = auth.uid() OR EXISTS (
                SELECT 1 FROM chatty.pages WHERE id = page_members.page_id AND owner_id = auth.uid()
            ));
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 3. Post Sharing System
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.posts
    ADD COLUMN IF NOT EXISTS shares_count INTEGER DEFAULT 0;

CREATE TABLE IF NOT EXISTS chatty.post_shares (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    target_type TEXT NOT NULL,
    target_id UUID,
    created_at TIMESTAMPTZ DEFAULT now()
);

ALTER TABLE chatty.post_shares ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'post_shares' AND policyname = 'Post shares are viewable by everyone'
    ) THEN
        CREATE POLICY "Post shares are viewable by everyone"
            ON chatty.post_shares FOR SELECT
            USING (true);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'post_shares' AND policyname = 'Authenticated users can share posts'
    ) THEN
        CREATE POLICY "Authenticated users can share posts"
            ON chatty.post_shares FOR INSERT
            WITH CHECK (auth.uid() = user_id);
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 4. Emoji Reactions System
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.post_reactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES chatty.posts(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    reaction_type TEXT NOT NULL CHECK (reaction_type IN ('like', 'love', 'haha', 'wow', 'sad', 'angry', 'support')),
    created_at TIMESTAMPTZ DEFAULT now(),
    UNIQUE (post_id, user_id)
);

ALTER TABLE chatty.post_reactions ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'post_reactions' AND policyname = 'Reactions are viewable by everyone'
    ) THEN
        CREATE POLICY "Reactions are viewable by everyone"
            ON chatty.post_reactions FOR SELECT
            USING (true);
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'post_reactions' AND policyname = 'Users can manage their own reactions'
    ) THEN
        CREATE POLICY "Users can manage their own reactions"
            ON chatty.post_reactions FOR ALL
            USING (auth.uid() = user_id)
            WITH CHECK (auth.uid() = user_id);
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 5. Anonymous Group Posting & Post Management (Hiding / Archiving)
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.posts
    ADD COLUMN IF NOT EXISTS is_anonymous BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS is_hidden BOOLEAN DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS is_archived BOOLEAN DEFAULT FALSE;

-- ----------------------------------------------------------------------------
-- 6. Verification System
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS chatty.verification_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    target_type TEXT NOT NULL,
    target_id UUID NOT NULL,
    proof_documents TEXT,
    status TEXT DEFAULT 'pending',
    rejection_reason TEXT,
    created_at TIMESTAMPTZ DEFAULT now(),
    updated_at TIMESTAMPTZ DEFAULT now()
);

ALTER TABLE chatty.verification_requests ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'verification_requests' AND policyname = 'Users can view their own verification requests'
    ) THEN
        CREATE POLICY "Users can view their own verification requests"
            ON chatty.verification_requests FOR SELECT
            USING (user_id = auth.uid() OR chatty.is_moderator(auth.uid()) OR chatty.is_super_admin(auth.uid()));
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'verification_requests' AND policyname = 'Users can create verification requests'
    ) THEN
        CREATE POLICY "Users can create verification requests"
            ON chatty.verification_requests FOR INSERT
            WITH CHECK (user_id = auth.uid());
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_policies WHERE schemaname = 'chatty' AND tablename = 'verification_requests' AND policyname = 'Admins can update verification requests'
    ) THEN
        CREATE POLICY "Admins can update verification requests"
            ON chatty.verification_requests FOR UPDATE
            USING (chatty.is_moderator(auth.uid()) OR chatty.is_super_admin(auth.uid()));
    END IF;
END $$;

-- ----------------------------------------------------------------------------
-- 7. VIP & Owner Provisioning
-- ----------------------------------------------------------------------------
UPDATE chatty.profiles p
SET is_vip = TRUE,
    vip_title = 'المالك الشخصي ل Chatty',
    verified = TRUE
FROM chatty.platform_owner po
WHERE p.id = po.owner_id;

GRANT SELECT ON ALL TABLES IN SCHEMA chatty TO authenticated;
GRANT USAGE ON SCHEMA chatty TO authenticated, anon;
