-- ============================================================================
-- Migration: 20260301000006_social_graph_functions_and_block_isolation.sql
-- Description: Server-side follow/request state machine RPCs, atomic counter
--              maintenance, bidirectional block isolation across RLS policies,
--              user search and suggested users.
--
-- Security model (ADR-0001):
--   * Clients never write raw relationship statuses; follows mutations happen
--     only through SECURITY DEFINER RPCs that inspect account privacy.
--   * Every function pins search_path and revokes EXECUTE from PUBLIC.
--   * Block checks use a recursion-free SECURITY DEFINER helper.
--   * Follow/block mutations lock both profile rows in deterministic ID order
--     so reciprocal follows cannot deadlock and a concurrent block cannot leave
--     an active follow relationship behind.
--   * Any pre-existing follow rows are reconciled into profile counters at the
--     end of this migration, so the migration is safe on populated databases.
--
-- Residual access note: `chatty.is_blocked_between(UUID, UUID)` is executable by
-- `anon` because the profiles SELECT policy evaluates it for anonymous callers.
-- Exposing only a boolean block check for caller-supplied UUID pairs is accepted
-- as a low-risk oracle; it discloses no profile or relationship content.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1. Bidirectional block helper
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.is_blocked_between(user_a UUID, user_b UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        user_a IS NOT NULL
        AND user_b IS NOT NULL
        AND EXISTS (
            SELECT 1
            FROM chatty.blocks b
            WHERE (b.blocker_id = user_a AND b.blocked_id = user_b)
               OR (b.blocker_id = user_b AND b.blocked_id = user_a)
        );
$$;

REVOKE EXECUTE ON FUNCTION chatty.is_blocked_between(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_blocked_between(UUID, UUID)
    TO postgres, anon, authenticated, service_role;


-- ----------------------------------------------------------------------------
-- 2. Profile column protection: allow trusted internal counter updates
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.protect_profile_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    -- service_role backend writes and internal counter triggers are trusted.
    IF current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_profile_write', true) = 'on' THEN
        RETURN NEW;
    END IF;

    -- For authenticated users, preserve protected fields from alteration.
    NEW.id := OLD.id;
    NEW.username := OLD.username;
    NEW.followers_count := OLD.followers_count;
    NEW.following_count := OLD.following_count;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();

    RETURN NEW;
END;
$$;


-- ----------------------------------------------------------------------------
-- 3. Atomic follower/following counter maintenance
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.sync_follow_counts()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_previous TEXT;
    v_follower_id UUID;
    v_following_id UUID;
BEGIN
    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);

    IF TG_OP = 'DELETE' THEN
        v_follower_id := OLD.follower_id;
        v_following_id := OLD.following_id;
    ELSE
        v_follower_id := NEW.follower_id;
        v_following_id := NEW.following_id;
    END IF;

    -- Lock both affected profiles in deterministic ID order before updating
    -- counters. This prevents reciprocal follows from deadlocking and
    -- serializes counter changes with block/follow RPC profile locks.
    PERFORM 1
      FROM chatty.profiles
     WHERE id IN (v_follower_id, v_following_id)
     ORDER BY id
       FOR UPDATE;

    IF TG_OP = 'INSERT' THEN
        IF NEW.status = 'accepted' THEN
            UPDATE chatty.profiles
               SET followers_count = followers_count + 1
             WHERE id = NEW.following_id;
            UPDATE chatty.profiles
               SET following_count = following_count + 1
             WHERE id = NEW.follower_id;
        END IF;
    ELSIF TG_OP = 'DELETE' THEN
        IF OLD.status = 'accepted' THEN
            UPDATE chatty.profiles
               SET followers_count = GREATEST(followers_count - 1, 0)
             WHERE id = OLD.following_id;
            UPDATE chatty.profiles
               SET following_count = GREATEST(following_count - 1, 0)
             WHERE id = OLD.follower_id;
        END IF;
    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.status <> 'accepted' AND NEW.status = 'accepted' THEN
            UPDATE chatty.profiles
               SET followers_count = followers_count + 1
             WHERE id = NEW.following_id;
            UPDATE chatty.profiles
               SET following_count = following_count + 1
             WHERE id = NEW.follower_id;
        ELSIF OLD.status = 'accepted' AND NEW.status <> 'accepted' THEN
            UPDATE chatty.profiles
               SET followers_count = GREATEST(followers_count - 1, 0)
             WHERE id = NEW.following_id;
            UPDATE chatty.profiles
               SET following_count = GREATEST(following_count - 1, 0)
             WHERE id = NEW.follower_id;
        END IF;
    END IF;

    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.sync_follow_counts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.sync_follow_counts() TO postgres, service_role;

DROP TRIGGER IF EXISTS on_follow_counts_changed ON chatty.follows;
CREATE TRIGGER on_follow_counts_changed
    AFTER INSERT OR UPDATE OF status OR DELETE ON chatty.follows
    FOR EACH ROW
    EXECUTE FUNCTION chatty.sync_follow_counts();


-- ----------------------------------------------------------------------------
-- 4. Blocks sever existing follows in both directions
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.cleanup_blocked_follows()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    DELETE FROM chatty.follows
    WHERE (follower_id = NEW.blocker_id AND following_id = NEW.blocked_id)
       OR (follower_id = NEW.blocked_id AND following_id = NEW.blocker_id);
    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.cleanup_blocked_follows() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.cleanup_blocked_follows() TO postgres, service_role;

DROP TRIGGER IF EXISTS on_block_created_cleanup_follows ON chatty.blocks;
CREATE TRIGGER on_block_created_cleanup_follows
    AFTER INSERT ON chatty.blocks
    FOR EACH ROW
    EXECUTE FUNCTION chatty.cleanup_blocked_follows();


-- ----------------------------------------------------------------------------
-- 5. Follow / unfollow / request RPC state machine
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.follow_user(target_user_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_is_private BOOLEAN;
    v_status TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    IF target_user_id IS NULL OR target_user_id = v_uid THEN
        RAISE EXCEPTION 'Invalid follow target' USING ERRCODE = '22023';
    END IF;

    -- Serialize relationship changes for both profiles in deterministic order.
    -- This prevents reciprocal-follow deadlocks and races with block_user.
    PERFORM 1
      FROM chatty.profiles
     WHERE id IN (v_uid, target_user_id)
     ORDER BY id
       FOR UPDATE;

    IF chatty.is_blocked_between(v_uid, target_user_id) THEN
        RAISE EXCEPTION 'Interaction is not permitted' USING ERRCODE = '42501';
    END IF;

    SELECT is_private INTO v_is_private
    FROM chatty.profiles
    WHERE id = target_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Profile not found' USING ERRCODE = 'P0002';
    END IF;

    SELECT status INTO v_status
    FROM chatty.follows
    WHERE follower_id = v_uid AND following_id = target_user_id;

    IF FOUND THEN
        RETURN v_status;
    END IF;

    INSERT INTO chatty.follows (follower_id, following_id, status)
    VALUES (
        v_uid,
        target_user_id,
        CASE WHEN v_is_private THEN 'pending' ELSE 'accepted' END
    )
    ON CONFLICT (follower_id, following_id) DO NOTHING;

    SELECT status INTO v_status
    FROM chatty.follows
    WHERE follower_id = v_uid AND following_id = target_user_id;

    RETURN v_status;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.follow_user(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.follow_user(UUID) TO postgres, authenticated, service_role;


CREATE OR REPLACE FUNCTION chatty.unfollow_user(target_user_id UUID)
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

    IF target_user_id IS NULL OR target_user_id = v_uid THEN
        RAISE EXCEPTION 'Invalid follow target' USING ERRCODE = '22023';
    END IF;

    -- Serialize with follow/block mutations in deterministic profile order.
    PERFORM 1
      FROM chatty.profiles
     WHERE id IN (v_uid, target_user_id)
     ORDER BY id
       FOR UPDATE;

    DELETE FROM chatty.follows
    WHERE follower_id = v_uid AND following_id = target_user_id;

    RETURN FOUND;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.unfollow_user(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.unfollow_user(UUID) TO postgres, authenticated, service_role;


CREATE OR REPLACE FUNCTION chatty.accept_follow_request(follower_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_updated INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    IF follower_id IS NULL OR follower_id = v_uid THEN
        RAISE EXCEPTION 'Invalid follower' USING ERRCODE = '22023';
    END IF;

    -- Serialize with follow/block mutations in deterministic profile order.
    PERFORM 1
      FROM chatty.profiles
     WHERE id IN (v_uid, follower_id)
     ORDER BY id
       FOR UPDATE;

    IF chatty.is_blocked_between(v_uid, follower_id) THEN
        RAISE EXCEPTION 'Interaction is not permitted' USING ERRCODE = '42501';
    END IF;

    UPDATE chatty.follows f
       SET status = 'accepted'
     WHERE f.follower_id = $1
       AND f.following_id = v_uid
       AND f.status = 'pending';

    GET DIAGNOSTICS v_updated = ROW_COUNT;
    RETURN v_updated > 0;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.accept_follow_request(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.accept_follow_request(UUID) TO postgres, authenticated, service_role;


CREATE OR REPLACE FUNCTION chatty.reject_follow_request(follower_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_deleted INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    IF follower_id IS NULL OR follower_id = v_uid THEN
        RAISE EXCEPTION 'Invalid follower' USING ERRCODE = '22023';
    END IF;

    -- Serialize with follow/block mutations in deterministic profile order.
    PERFORM 1
      FROM chatty.profiles
     WHERE id IN (v_uid, follower_id)
     ORDER BY id
       FOR UPDATE;

    IF chatty.is_blocked_between(v_uid, follower_id) THEN
        RAISE EXCEPTION 'Interaction is not permitted' USING ERRCODE = '42501';
    END IF;

    DELETE FROM chatty.follows f
    WHERE f.follower_id = $1
      AND f.following_id = v_uid
      AND f.status = 'pending';

    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    RETURN v_deleted > 0;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.reject_follow_request(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.reject_follow_request(UUID) TO postgres, authenticated, service_role;


-- ----------------------------------------------------------------------------
-- 6. Block / unblock RPCs (block writes stay available through RPC only)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.block_user(target_user_id UUID)
RETURNS VOID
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

    IF target_user_id IS NULL OR target_user_id = v_uid THEN
        RAISE EXCEPTION 'Invalid block target' USING ERRCODE = '22023';
    END IF;

    -- Serialize block creation and follow cleanup with follow/accept RPCs.
    PERFORM 1
      FROM chatty.profiles
     WHERE id IN (v_uid, target_user_id)
     ORDER BY id
       FOR UPDATE;

    IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = target_user_id) THEN
        RAISE EXCEPTION 'Profile not found' USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO chatty.blocks (blocker_id, blocked_id)
    VALUES (v_uid, target_user_id)
    ON CONFLICT (blocker_id, blocked_id) DO NOTHING;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.block_user(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.block_user(UUID) TO postgres, authenticated, service_role;


CREATE OR REPLACE FUNCTION chatty.unblock_user(target_user_id UUID)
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

    DELETE FROM chatty.blocks
    WHERE blocker_id = v_uid AND blocked_id = target_user_id;

    RETURN FOUND;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.unblock_user(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.unblock_user(UUID) TO postgres, authenticated, service_role;


-- ----------------------------------------------------------------------------
-- 7. Discovery RPCs: search, suggestions, incoming requests
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.search_users(
    p_query TEXT,
    p_cursor_created_at TIMESTAMPTZ DEFAULT NULL,
    p_cursor_id UUID DEFAULT NULL,
    p_limit INTEGER DEFAULT 20
)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    bio VARCHAR(255),
    avatar_url TEXT,
    is_private BOOLEAN,
    followers_count INTEGER,
    following_count INTEGER,
    relationship_status TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    WITH params AS (
        SELECT
            btrim(COALESCE(p_query, '')) AS term,
            '%' || replace(
                replace(
                    replace(btrim(COALESCE(p_query, '')), '\', '\\'),
                    '%', '\%'
                ),
                '_', '\_'
            ) || '%' AS pattern,
            LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50) AS page_size
    )
    SELECT
        p.id,
        p.username,
        p.display_name,
        p.bio,
        p.avatar_url,
        p.is_private,
        p.followers_count,
        p.following_count,
        COALESCE(f.status, 'none') AS relationship_status,
        p.created_at
    FROM chatty.profiles p
    CROSS JOIN params
    LEFT JOIN chatty.follows f
      ON f.follower_id = auth.uid()
     AND f.following_id = p.id
    WHERE params.term <> ''
      AND auth.uid() IS NOT NULL
      AND p.id <> auth.uid()
      AND NOT chatty.is_blocked_between(auth.uid(), p.id)
      AND (
          NOT p.is_private
          OR chatty.is_accepted_follower(auth.uid(), p.id)
      )
      AND (
          p.username ILIKE params.pattern ESCAPE '\'
          OR p.display_name ILIKE params.pattern ESCAPE '\'
      )
      AND (
          p_cursor_created_at IS NULL
          OR (
              p_cursor_id IS NOT NULL
              AND (p.created_at, p.id) < (p_cursor_created_at, p_cursor_id)
          )
      )
    ORDER BY p.created_at DESC, p.id DESC
    LIMIT (SELECT page_size FROM params);
$$;

REVOKE EXECUTE ON FUNCTION chatty.search_users(TEXT, TIMESTAMPTZ, UUID, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.search_users(TEXT, TIMESTAMPTZ, UUID, INTEGER)
    TO postgres, authenticated, service_role;


CREATE OR REPLACE FUNCTION chatty.suggested_users(p_limit INTEGER DEFAULT 20)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    bio VARCHAR(255),
    avatar_url TEXT,
    followers_count INTEGER,
    mutual_count INTEGER,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        p.id,
        p.username,
        p.display_name,
        p.bio,
        p.avatar_url,
        p.followers_count,
        COALESCE(m.mutual_count, 0)::INTEGER AS mutual_count,
        p.created_at
    FROM chatty.profiles p
    LEFT JOIN LATERAL (
        SELECT COUNT(*)::INTEGER AS mutual_count
        FROM chatty.follows mine
        JOIN chatty.follows theirs
          ON theirs.following_id = mine.following_id
         AND theirs.status = 'accepted'
        WHERE mine.follower_id = auth.uid()
          AND mine.status = 'accepted'
          AND theirs.follower_id = p.id
    ) m ON TRUE
    WHERE auth.uid() IS NOT NULL
      AND p.id <> auth.uid()
      AND NOT p.is_private
      AND NOT chatty.is_blocked_between(auth.uid(), p.id)
      AND NOT EXISTS (
          SELECT 1
          FROM chatty.follows f
          WHERE f.follower_id = auth.uid()
            AND f.following_id = p.id
      )
    ORDER BY mutual_count DESC, p.created_at DESC, p.id DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 20), 1), 50);
$$;

REVOKE EXECUTE ON FUNCTION chatty.suggested_users(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.suggested_users(INTEGER)
    TO postgres, authenticated, service_role;


CREATE OR REPLACE FUNCTION chatty.incoming_follow_requests(p_limit INTEGER DEFAULT 20)
RETURNS TABLE (
    follower_id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT
        f.follower_id,
        p.username,
        p.display_name,
        p.avatar_url,
        f.created_at
    FROM chatty.follows f
    JOIN chatty.profiles p ON p.id = f.follower_id
    WHERE auth.uid() IS NOT NULL
      AND f.following_id = auth.uid()
      AND f.status = 'pending'
      AND NOT chatty.is_blocked_between(auth.uid(), f.follower_id)
    ORDER BY f.created_at DESC, f.follower_id DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 20), 1), 100);
$$;

REVOKE EXECUTE ON FUNCTION chatty.incoming_follow_requests(INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.incoming_follow_requests(INTEGER)
    TO postgres, authenticated, service_role;


-- ----------------------------------------------------------------------------
-- 8. Block-aware RLS policies
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS "Profiles are viewable by everyone if public, self, or accepted follower"
    ON chatty.profiles;
CREATE POLICY "Profiles are viewable by everyone if public, self, or accepted follower"
    ON chatty.profiles FOR SELECT
    USING (
        NOT chatty.is_blocked_between(auth.uid(), id)
        AND (
            NOT is_private
            OR auth.uid() = id
            OR chatty.is_accepted_follower(auth.uid(), id)
        )
    );

DROP POLICY IF EXISTS "Posts are viewable by everyone unless author is private or accepted follower"
    ON chatty.posts;
CREATE POLICY "Posts are viewable by everyone unless author is private or accepted follower"
    ON chatty.posts FOR SELECT
    USING (
        NOT chatty.is_blocked_between(auth.uid(), author_id)
        AND EXISTS (
            SELECT 1
            FROM chatty.profiles p
            WHERE p.id = posts.author_id
              AND (
                  NOT p.is_private
                  OR p.id = auth.uid()
                  OR chatty.is_accepted_follower(auth.uid(), p.id)
              )
        )
    );

DROP POLICY IF EXISTS "Follows are viewable if involved or profile is public"
    ON chatty.follows;
CREATE POLICY "Follows are viewable if involved or profile is public"
    ON chatty.follows FOR SELECT
    USING (
        NOT chatty.is_blocked_between(auth.uid(), following_id)
        AND NOT chatty.is_blocked_between(auth.uid(), follower_id)
        AND (
            auth.uid() = follower_id
            OR auth.uid() = following_id
            OR EXISTS (
                SELECT 1
                FROM chatty.profiles p
                WHERE p.id = following_id AND NOT p.is_private
            )
        )
    );


-- ----------------------------------------------------------------------------
-- 9. Least-privilege table grants: relationship writes only via RPCs
-- ----------------------------------------------------------------------------
REVOKE SELECT ON chatty.follows FROM anon;
REVOKE INSERT, UPDATE ON chatty.follows FROM authenticated;
DROP POLICY IF EXISTS "Users can create follow relationships or requests" ON chatty.follows;
DROP POLICY IF EXISTS "Target users can update follow request status" ON chatty.follows;

REVOKE INSERT ON chatty.blocks FROM authenticated;
DROP POLICY IF EXISTS "Users can create blocks" ON chatty.blocks;

-- Profiles are created only by the signup trigger; clients cannot insert rows
-- with forged counters, timestamps, or identifiers.
REVOKE INSERT ON chatty.profiles FROM authenticated;
DROP POLICY IF EXISTS "Users can insert their own profile" ON chatty.profiles;

-- Profile edits are limited to public-facing fields; username stays immutable.
REVOKE UPDATE ON chatty.profiles FROM authenticated;
REVOKE UPDATE (username, display_name, bio, avatar_url, cover_url, is_private)
    ON chatty.profiles FROM authenticated;
GRANT UPDATE (display_name, bio, avatar_url, cover_url, is_private)
    ON chatty.profiles TO authenticated;


-- ----------------------------------------------------------------------------
-- 10. Supporting indexes
-- ----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS follows_following_id_idx
    ON chatty.follows (following_id);
CREATE INDEX IF NOT EXISTS follows_following_status_idx
    ON chatty.follows (following_id, status);
CREATE INDEX IF NOT EXISTS follows_follower_status_idx
    ON chatty.follows (follower_id, status);
CREATE INDEX IF NOT EXISTS blocks_blocked_id_idx
    ON chatty.blocks (blocked_id);
CREATE INDEX IF NOT EXISTS profiles_created_at_id_idx
    ON chatty.profiles (created_at DESC, id DESC);

DO $$
DECLARE
    v_trgm_schema TEXT;
BEGIN
    SELECT n.nspname
      INTO v_trgm_schema
      FROM pg_extension e
      JOIN pg_namespace n ON n.oid = e.extnamespace
     WHERE e.extname = 'pg_trgm';

    IF v_trgm_schema IS NOT NULL THEN
        EXECUTE format(
            'CREATE INDEX IF NOT EXISTS profiles_username_trgm_idx ON chatty.profiles USING gin (username %I.gin_trgm_ops)',
            v_trgm_schema
        );
        EXECUTE format(
            'CREATE INDEX IF NOT EXISTS profiles_display_name_trgm_idx ON chatty.profiles USING gin (display_name %I.gin_trgm_ops)',
            v_trgm_schema
        );
    END IF;
END;
$$;


-- ----------------------------------------------------------------------------
-- 11. Reconcile counters for any pre-existing follows rows
-- ----------------------------------------------------------------------------
-- The live project is expected to be empty, but this makes the migration safe
-- on a populated database as well: every profile counter is recomputed from
-- accepted follows under the trusted internal-write flag.
DO $$
DECLARE
    v_previous TEXT;
BEGIN
    v_previous := current_setting('chatty.internal_profile_write', true);
    PERFORM set_config('chatty.internal_profile_write', 'on', true);

    UPDATE chatty.profiles p
       SET followers_count = (
               SELECT COUNT(*)::INTEGER
               FROM chatty.follows f
               WHERE f.following_id = p.id
                 AND f.status = 'accepted'
           ),
           following_count = (
               SELECT COUNT(*)::INTEGER
               FROM chatty.follows f
               WHERE f.follower_id = p.id
                 AND f.status = 'accepted'
           );

    PERFORM set_config('chatty.internal_profile_write', COALESCE(v_previous, ''), true);
END;
$$;
