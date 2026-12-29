-- ============================================================================
-- Migration: 20260301000014_social_security_and_community_lifecycle.sql
-- Description: Adds owner community deletion, enforces community role hierarchy
--              for bans/removals, and enables Realtime for social/community
--              tables. Additive only; not applied remotely by the build.
--
-- Rollback:
--   DROP FUNCTION IF EXISTS chatty.delete_community(UUID);
--   Re-run the function definitions from migration 000008 for
--   set_community_ban and remove_community_member to restore previous logic.
--   Tables may be removed from the publication only if no client needs them:
--   ALTER PUBLICATION supabase_realtime DROP TABLE chatty.posts; (etc.)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Owner (or platform admin) community deletion
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.delete_community(p_community_id UUID)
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

    SELECT owner_id INTO v_owner
    FROM chatty.communities
    WHERE id = p_community_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF v_owner <> v_uid AND NOT chatty.is_admin(v_uid) THEN
        RAISE EXCEPTION 'Only the community owner can delete this community' USING ERRCODE = '42501';
    END IF;

    -- Members, invitations, and community posts cascade by foreign key.
    DELETE FROM chatty.communities WHERE id = p_community_id;
    RETURN FOUND;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.delete_community(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.delete_community(UUID)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 2. Role hierarchy: moderators cannot ban admins or other moderators;
--    admins cannot ban admins. Bans apply to existing members only.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.set_community_ban(
    p_community_id UUID,
    p_user_id UUID,
    p_banned BOOLEAN
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_actor_role TEXT;
    v_target_role TEXT;
    v_target_status TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    IF NOT (
        chatty.is_community_moderator(p_community_id, v_uid)
        OR chatty.is_moderator(v_uid)
    ) THEN
        RAISE EXCEPTION 'Not permitted to moderate this community' USING ERRCODE = '42501';
    END IF;

    SELECT role, status INTO v_target_role, v_target_status
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id
    FOR UPDATE;

    IF p_banned THEN
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Member not found' USING ERRCODE = 'P0002';
        END IF;
        IF v_target_status = 'banned' THEN
            RETURN TRUE;
        END IF;
    END IF;

    IF FOUND AND v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner cannot be banned' USING ERRCODE = '42501';
    END IF;

    IF NOT chatty.is_moderator(v_uid) THEN
        SELECT role INTO v_actor_role
        FROM chatty.community_members
        WHERE community_id = p_community_id AND user_id = v_uid AND status = 'active';

        IF v_actor_role = 'admin' AND v_target_role IN ('admin', 'owner') THEN
            RAISE EXCEPTION 'Only the owner can moderate administrators' USING ERRCODE = '42501';
        ELSIF v_actor_role = 'moderator' AND v_target_role IN ('admin', 'moderator', 'owner') THEN
            RAISE EXCEPTION 'Moderators can only moderate regular members' USING ERRCODE = '42501';
        ELSIF v_actor_role NOT IN ('owner', 'admin', 'moderator') THEN
            RAISE EXCEPTION 'Not permitted to moderate this community' USING ERRCODE = '42501';
        END IF;
    END IF;

    IF p_banned THEN
        UPDATE chatty.community_members
           SET status = 'banned', role = 'member'
         WHERE community_id = p_community_id AND user_id = p_user_id;
    ELSE
        DELETE FROM chatty.community_members
        WHERE community_id = p_community_id
          AND user_id = p_user_id
          AND status = 'banned';
    END IF;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_community_ban(UUID, UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_community_ban(UUID, UUID, BOOLEAN)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 3. Role hierarchy for member removal
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.remove_community_member(p_community_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_actor_role TEXT;
    v_target_role TEXT;
    v_deleted INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT role INTO v_target_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner cannot be removed' USING ERRCODE = '42501';
    END IF;

    IF p_user_id <> v_uid AND NOT chatty.is_moderator(v_uid) THEN
        SELECT role INTO v_actor_role
        FROM chatty.community_members
        WHERE community_id = p_community_id AND user_id = v_uid AND status = 'active';

        IF v_actor_role = 'owner' THEN
            NULL; -- Owner can remove any non-owner.
        ELSIF v_actor_role = 'admin' AND v_target_role IN ('moderator', 'member') THEN
            NULL; -- Admin can remove moderators and members.
        ELSIF v_actor_role = 'moderator' AND v_target_role = 'member' THEN
            NULL; -- Moderators can remove regular members only.
        ELSIF v_actor_role IN ('owner', 'admin', 'moderator') THEN
            RAISE EXCEPTION 'Not permitted to remove this member' USING ERRCODE = '42501';
        ELSE
            RAISE EXCEPTION 'Not permitted to remove this member' USING ERRCODE = '42501';
        END IF;
    END IF;

    DELETE FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id;
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    RETURN v_deleted > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.remove_community_member(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.remove_community_member(UUID, UUID)
    TO postgres, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Realtime publication for social and community tables (guarded)
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    t TEXT;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
        FOREACH t IN ARRAY ARRAY[
            'posts', 'comments', 'post_likes', 'follows',
            'communities', 'community_members', 'community_invitations'
        ]
        LOOP
            IF NOT EXISTS (
                SELECT 1 FROM pg_publication_tables
                WHERE pubname = 'supabase_realtime'
                  AND schemaname = 'chatty'
                  AND tablename = t
            ) THEN
                EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE chatty.%I', t);
            END IF;
        END LOOP;
    END IF;
END;
$$;
