-- ============================================================================
-- Migration: 20260301000005_security_hardening.sql
-- Description: Advanced security hardening: column protection & trigger for profiles,
--              recursion-free RLS policies using security definer helpers, strict follow request
--              trigger logic, anon privilege reduction on sensitive tables, and explicit storage policies.
-- ============================================================================

-- 1. Protect profile counters and sensitive fields (Column-level grants + defense-in-depth trigger)
REVOKE UPDATE ON chatty.profiles FROM authenticated;
GRANT UPDATE (username, display_name, bio, avatar_url, cover_url, is_private) ON chatty.profiles TO authenticated;
GRANT UPDATE ON chatty.profiles TO service_role;

-- Defense-in-depth trigger to prevent manipulation of protected profile fields by non-service roles
CREATE OR REPLACE FUNCTION chatty.protect_profile_columns()
RETURNS TRIGGER
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
LANGUAGE plpgsql
AS $$
BEGIN
    -- Allow service_role to update any column (e.g. backend syncs / counters)
    IF current_setting('role', true) = 'service_role' THEN
        RETURN NEW;
    END IF;

    -- For authenticated users, preserve protected fields from alteration
    NEW.id := OLD.id;
    NEW.followers_count := OLD.followers_count;
    NEW.following_count := OLD.following_count;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();

    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.protect_profile_columns() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.protect_profile_columns() TO postgres, authenticated, service_role;

DROP TRIGGER IF EXISTS enforce_profile_protection ON chatty.profiles;
CREATE TRIGGER enforce_profile_protection
    BEFORE UPDATE ON chatty.profiles
    FOR EACH ROW
    EXECUTE FUNCTION chatty.protect_profile_columns();


-- 2. Security Definer helper functions to eliminate RLS recursion between profiles/posts and follows

-- Helper: check if viewer is an accepted follower of target profile
CREATE OR REPLACE FUNCTION chatty.is_accepted_follower(v_viewer_id UUID, v_target_id UUID)
RETURNS BOOLEAN
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
LANGUAGE sql
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1 FROM chatty.follows
        WHERE follower_id = v_viewer_id
          AND following_id = v_target_id
          AND status = 'accepted'
    );
$$;

REVOKE EXECUTE ON FUNCTION chatty.is_accepted_follower(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_accepted_follower(UUID, UUID) TO postgres, anon, authenticated, service_role;


-- 3. Fix private-account visibility for profiles and posts (recursion-free)

-- Drop and recreate profile SELECT policy
DROP POLICY IF EXISTS "Public profiles are viewable by everyone" ON chatty.profiles;
DROP POLICY IF EXISTS "Profiles are viewable by everyone if public, self, or accepted follower" ON chatty.profiles;
CREATE POLICY "Profiles are viewable by everyone if public, self, or accepted follower"
    ON chatty.profiles FOR SELECT
    USING (
        NOT is_private
        OR auth.uid() = id
        OR chatty.is_accepted_follower(auth.uid(), id)
    );

-- Drop and recreate posts SELECT policy
DROP POLICY IF EXISTS "Posts are viewable by everyone unless author is private" ON chatty.posts;
DROP POLICY IF EXISTS "Posts are viewable by everyone unless author is private or accepted follower" ON chatty.posts;
CREATE POLICY "Posts are viewable by everyone unless author is private or accepted follower"
    ON chatty.posts FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM chatty.profiles p
            WHERE p.id = posts.author_id
              AND (
                  NOT p.is_private
                  OR p.id = auth.uid()
                  OR chatty.is_accepted_follower(auth.uid(), p.id)
              )
        )
    );


-- 4. Fix private-account follow requests (Force 'pending' for private, 'accepted' for public accounts)
CREATE OR REPLACE FUNCTION chatty.handle_follow_request()
RETURNS TRIGGER
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
LANGUAGE plpgsql
AS $$
DECLARE
    v_is_private BOOLEAN;
BEGIN
    -- Check if target profile is private
    SELECT is_private INTO v_is_private
    FROM chatty.profiles
    WHERE id = NEW.following_id;

    IF v_is_private IS TRUE THEN
        NEW.status := 'pending';
    ELSE
        NEW.status := 'accepted';
    END IF;

    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.handle_follow_request() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.handle_follow_request() TO postgres, authenticated, service_role;

DROP TRIGGER IF EXISTS on_follow_created ON chatty.follows;
CREATE TRIGGER on_follow_created
    BEFORE INSERT ON chatty.follows
    FOR EACH ROW
    EXECUTE FUNCTION chatty.handle_follow_request();


-- 5. Review anonymous permissions (Remove anonymous SELECT on sensitive blocks and mutes tables)
REVOKE SELECT ON chatty.blocks, chatty.mutes FROM anon;


-- 6. Make Storage UPDATE policies explicit with WITH CHECK
DROP POLICY IF EXISTS "Users can update own avatars and covers" ON storage.objects;
CREATE POLICY "Users can update own avatars and covers"
    ON storage.objects FOR UPDATE
    USING (
        bucket_id IN ('avatars', 'covers') AND
        auth.role() = 'authenticated' AND
        (storage.foldername(name))[1] = auth.uid()::TEXT
    )
    WITH CHECK (
        bucket_id IN ('avatars', 'covers') AND
        auth.role() = 'authenticated' AND
        (storage.foldername(name))[1] = auth.uid()::TEXT
    );
