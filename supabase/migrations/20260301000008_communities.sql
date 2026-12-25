-- ============================================================================
-- Migration: 20260301000008_communities.sql
-- Description: Public and private communities, membership, roles, invitations
--              and moderation RPCs. All writes go through SECURITY DEFINER RPCs.
-- ============================================================================

CREATE TABLE IF NOT EXISTS chatty.communities (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    slug VARCHAR(40) NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9_]{3,40}$'),
    name VARCHAR(80) NOT NULL CHECK (char_length(btrim(name)) BETWEEN 2 AND 80),
    description VARCHAR(1000),
    avatar_url TEXT,
    cover_url TEXT,
    is_private BOOLEAN NOT NULL DEFAULT FALSE,
    owner_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    rules TEXT,
    members_count INTEGER NOT NULL DEFAULT 0 CHECK (members_count >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS chatty.community_members (
    community_id UUID NOT NULL REFERENCES chatty.communities(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    role TEXT NOT NULL DEFAULT 'member' CHECK (role IN ('owner', 'admin', 'moderator', 'member')),
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'pending', 'banned', 'invited')),
    joined_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (community_id, user_id)
);

CREATE TABLE IF NOT EXISTS chatty.community_invitations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    community_id UUID NOT NULL REFERENCES chatty.communities(id) ON DELETE CASCADE,
    inviter_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    invitee_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'declined', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    responded_at TIMESTAMPTZ,
    UNIQUE (community_id, invitee_id),
    CHECK (inviter_id <> invitee_id)
);

CREATE INDEX IF NOT EXISTS communities_owner_idx ON chatty.communities (owner_id);
CREATE INDEX IF NOT EXISTS communities_private_idx ON chatty.communities (is_private, members_count DESC);
CREATE INDEX IF NOT EXISTS community_members_user_idx ON chatty.community_members (user_id, status);
CREATE INDEX IF NOT EXISTS community_members_community_status_idx
    ON chatty.community_members (community_id, status);
CREATE INDEX IF NOT EXISTS community_invitations_invitee_idx
    ON chatty.community_invitations (invitee_id, status);

-- ----------------------------------------------------------------------------
-- Helpers
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.is_community_member(p_community_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_user_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM chatty.community_members m
        WHERE m.community_id = p_community_id
          AND m.user_id = p_user_id
          AND m.status = 'active'
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_community_member(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_community_member(UUID, UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.is_community_moderator(p_community_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_user_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM chatty.community_members m
        WHERE m.community_id = p_community_id
          AND m.user_id = p_user_id
          AND m.status = 'active'
          AND m.role IN ('owner', 'admin', 'moderator')
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.is_community_moderator(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.is_community_moderator(UUID, UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.can_view_community(p_community_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM chatty.communities c
        WHERE c.id = p_community_id
          AND NOT chatty.is_blocked_between(p_user_id, c.owner_id)
          AND (
              NOT c.is_private
              OR (p_user_id IS NOT NULL AND chatty.is_community_member(p_community_id, p_user_id))
              OR (p_user_id IS NOT NULL AND chatty.is_moderator(p_user_id))
          )
    );
$$;
REVOKE EXECUTE ON FUNCTION chatty.can_view_community(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_view_community(UUID, UUID)
    TO postgres, authenticated, service_role;

-- Can a user post into a community?
CREATE OR REPLACE FUNCTION chatty.can_post_in_community(p_community_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT p_user_id IS NOT NULL
       AND NOT chatty.is_account_blocked(p_user_id)
       AND EXISTS (
           SELECT 1 FROM chatty.community_members m
           WHERE m.community_id = p_community_id
             AND m.user_id = p_user_id
             AND m.status = 'active'
       );
$$;
REVOKE EXECUTE ON FUNCTION chatty.can_post_in_community(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.can_post_in_community(UUID, UUID)
    TO postgres, authenticated, service_role;

-- Prevent clients from changing protected community columns.
CREATE OR REPLACE FUNCTION chatty.protect_community_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF current_setting('role', true) = 'service_role'
       OR current_setting('chatty.internal_community_write', true) = 'on' THEN
        RETURN NEW;
    END IF;

    NEW.id := OLD.id;
    NEW.slug := OLD.slug;
    NEW.owner_id := OLD.owner_id;
    NEW.members_count := OLD.members_count;
    NEW.created_at := OLD.created_at;
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.protect_community_columns() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.protect_community_columns() TO postgres, service_role;

-- Active member counter
CREATE OR REPLACE FUNCTION chatty.sync_community_member_count()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        IF NEW.status = 'active' THEN
            UPDATE chatty.communities SET members_count = members_count + 1 WHERE id = NEW.community_id;
        END IF;
    ELSIF TG_OP = 'DELETE' THEN
        IF OLD.status = 'active' THEN
            UPDATE chatty.communities SET members_count = GREATEST(members_count - 1, 0) WHERE id = OLD.community_id;
        END IF;
    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.status <> 'active' AND NEW.status = 'active' THEN
            UPDATE chatty.communities SET members_count = members_count + 1 WHERE id = NEW.community_id;
        ELSIF OLD.status = 'active' AND NEW.status <> 'active' THEN
            UPDATE chatty.communities SET members_count = GREATEST(members_count - 1, 0) WHERE id = NEW.community_id;
        END IF;
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.sync_community_member_count() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.sync_community_member_count() TO postgres, service_role;

DROP TRIGGER IF EXISTS on_community_member_count_changed ON chatty.community_members;
CREATE TRIGGER on_community_member_count_changed
    AFTER INSERT OR UPDATE OF status OR DELETE ON chatty.community_members
    FOR EACH ROW EXECUTE FUNCTION chatty.sync_community_member_count();

DROP TRIGGER IF EXISTS enforce_community_protection ON chatty.communities;
CREATE TRIGGER enforce_community_protection
    BEFORE UPDATE ON chatty.communities
    FOR EACH ROW EXECUTE FUNCTION chatty.protect_community_columns();

DROP TRIGGER IF EXISTS set_communities_updated_at ON chatty.communities;
CREATE TRIGGER set_communities_updated_at
    BEFORE UPDATE ON chatty.communities
    FOR EACH ROW EXECUTE FUNCTION chatty.set_updated_at();

-- ----------------------------------------------------------------------------
-- RLS
-- ----------------------------------------------------------------------------
ALTER TABLE chatty.communities ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.community_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.community_invitations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Communities are viewable when public or member" ON chatty.communities;
CREATE POLICY "Communities are viewable when public or member"
    ON chatty.communities FOR SELECT
    USING (
        (
            NOT is_private
            AND NOT chatty.is_blocked_between(auth.uid(), owner_id)
        )
        OR auth.uid() = owner_id
        OR chatty.is_community_member(id, auth.uid())
        OR chatty.is_community_moderator(id, auth.uid())
        OR chatty.is_moderator(auth.uid())
    );

DROP POLICY IF EXISTS "Users can create communities they own" ON chatty.communities;
CREATE POLICY "Users can create communities they own"
    ON chatty.communities FOR INSERT
    TO authenticated
    WITH CHECK (
        auth.uid() = owner_id
        AND NOT chatty.is_account_blocked(auth.uid())
    );

DROP POLICY IF EXISTS "Community admins can update communities" ON chatty.communities;
CREATE POLICY "Community admins can update communities"
    ON chatty.communities FOR UPDATE
    TO authenticated
    USING (
        chatty.is_community_moderator(id, auth.uid())
        OR chatty.is_moderator(auth.uid())
    )
    WITH CHECK (
        chatty.is_community_moderator(id, auth.uid())
        OR chatty.is_moderator(auth.uid())
    );

DROP POLICY IF EXISTS "Community owners and platform admins can delete communities" ON chatty.communities;
CREATE POLICY "Community owners and platform admins can delete communities"
    ON chatty.communities FOR DELETE
    TO authenticated
    USING (
        owner_id = auth.uid()
        OR chatty.is_admin(auth.uid())
    );

DROP POLICY IF EXISTS "Community membership is visible to members and self" ON chatty.community_members;
CREATE POLICY "Community membership is visible to members and self"
    ON chatty.community_members FOR SELECT
    USING (
        user_id = auth.uid()
        OR (status = 'active' AND chatty.can_view_community(community_id, auth.uid()))
        OR chatty.is_community_moderator(community_id, auth.uid())
        OR chatty.is_moderator(auth.uid())
    );

DROP POLICY IF EXISTS "Invitations are visible to participants and mods" ON chatty.community_invitations;
CREATE POLICY "Invitations are visible to participants and mods"
    ON chatty.community_invitations FOR SELECT
    USING (
        inviter_id = auth.uid()
        OR invitee_id = auth.uid()
        OR chatty.is_community_moderator(community_id, auth.uid())
        OR chatty.is_moderator(auth.uid())
    );

-- Grants: reads for members, all mutations via RPCs.
REVOKE ALL ON chatty.communities FROM anon, authenticated;
GRANT SELECT ON chatty.communities TO anon, authenticated, service_role;
GRANT INSERT, UPDATE ON chatty.communities TO authenticated, service_role;
GRANT DELETE ON chatty.communities TO service_role;

REVOKE UPDATE ON chatty.communities FROM authenticated;
GRANT UPDATE (name, description, avatar_url, cover_url, is_private, rules)
    ON chatty.communities TO authenticated;

REVOKE ALL ON chatty.community_members FROM anon, authenticated;
GRANT SELECT ON chatty.community_members TO authenticated, service_role;

REVOKE ALL ON chatty.community_invitations FROM anon, authenticated;
GRANT SELECT ON chatty.community_invitations TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- RPCs
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION chatty.create_community(
    p_slug TEXT,
    p_name TEXT,
    p_description TEXT DEFAULT NULL,
    p_is_private BOOLEAN DEFAULT FALSE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_slug TEXT := lower(btrim(COALESCE(p_slug, '')));
    v_name TEXT := btrim(COALESCE(p_name, ''));
    v_id UUID;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;
    IF v_slug !~ '^[a-z0-9_]{3,40}$' THEN
        RAISE EXCEPTION 'Invalid community slug' USING ERRCODE = '22023';
    END IF;
    IF char_length(v_name) < 2 OR char_length(v_name) > 80 THEN
        RAISE EXCEPTION 'Invalid community name' USING ERRCODE = '22023';
    END IF;
    IF p_description IS NOT NULL AND char_length(p_description) > 1000 THEN
        RAISE EXCEPTION 'Community description is too long' USING ERRCODE = '22023';
    END IF;

    INSERT INTO chatty.communities (slug, name, description, is_private, owner_id)
    VALUES (v_slug, v_name, NULLIF(btrim(COALESCE(p_description, '')), ''), COALESCE(p_is_private, FALSE), v_uid)
    RETURNING id INTO v_id;

    INSERT INTO chatty.community_members (community_id, user_id, role, status)
    VALUES (v_id, v_uid, 'owner', 'active');

    RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.create_community(TEXT, TEXT, TEXT, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.create_community(TEXT, TEXT, TEXT, BOOLEAN)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.join_community(p_community_id UUID)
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
    IF chatty.is_account_blocked(v_uid) THEN
        RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
    END IF;

    SELECT is_private INTO v_is_private FROM chatty.communities WHERE id = p_community_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Community not found' USING ERRCODE = 'P0002';
    END IF;

    SELECT status INTO v_status
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = v_uid;

    IF FOUND THEN
        IF v_status = 'banned' THEN
            RAISE EXCEPTION 'You are not permitted to join this community' USING ERRCODE = '42501';
        ELSIF v_status = 'pending' THEN
            RETURN 'pending';
        ELSIF v_status = 'active' THEN
            RETURN 'active';
        END IF;
    END IF;

    INSERT INTO chatty.community_members (community_id, user_id, role, status)
    VALUES (p_community_id, v_uid, 'member', CASE WHEN v_is_private THEN 'pending' ELSE 'active' END)
    ON CONFLICT (community_id, user_id) DO UPDATE
        SET status = CASE WHEN chatty.is_community_member(p_community_id, v_uid) THEN 'active'
                          ELSE EXCLUDED.status END;

    SELECT status INTO v_status
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = v_uid;
    RETURN v_status;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.join_community(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.join_community(UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.leave_community(p_community_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_role TEXT;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT role INTO v_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = v_uid AND status IN ('active', 'pending');

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF v_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner cannot leave; delete the community instead' USING ERRCODE = '42501';
    END IF;

    DELETE FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = v_uid;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.leave_community(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.leave_community(UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.approve_community_request(p_community_id UUID, p_user_id UUID)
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
    IF NOT (
        chatty.is_community_moderator(p_community_id, v_uid)
        OR chatty.is_moderator(v_uid)
    ) THEN
        RAISE EXCEPTION 'Not permitted to manage this community' USING ERRCODE = '42501';
    END IF;

    UPDATE chatty.community_members
       SET status = 'active', joined_at = NOW()
     WHERE community_id = p_community_id
       AND user_id = p_user_id
       AND status = 'pending';
    GET DIAGNOSTICS v_updated = ROW_COUNT;
    RETURN v_updated > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.approve_community_request(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.approve_community_request(UUID, UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.reject_community_request(p_community_id UUID, p_user_id UUID)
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
    IF NOT (
        chatty.is_community_moderator(p_community_id, v_uid)
        OR chatty.is_moderator(v_uid)
    ) THEN
        RAISE EXCEPTION 'Not permitted to manage this community' USING ERRCODE = '42501';
    END IF;

    DELETE FROM chatty.community_members
     WHERE community_id = p_community_id
       AND user_id = p_user_id
       AND status = 'pending';
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    RETURN v_deleted > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.reject_community_request(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.reject_community_request(UUID, UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.invite_to_community(p_community_id UUID, p_invitee_id UUID)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_invitation_id UUID;
    v_is_private BOOLEAN;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_invitee_id IS NULL OR p_invitee_id = v_uid THEN
        RAISE EXCEPTION 'Invalid invitee' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM chatty.profiles WHERE id = p_invitee_id) THEN
        RAISE EXCEPTION 'Invitee not found' USING ERRCODE = 'P0002';
    END IF;
    IF chatty.is_blocked_between(v_uid, p_invitee_id) THEN
        RAISE EXCEPTION 'Interaction is not permitted' USING ERRCODE = '42501';
    END IF;

    SELECT is_private INTO v_is_private FROM chatty.communities WHERE id = p_community_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Community not found' USING ERRCODE = 'P0002';
    END IF;

    IF NOT (
        chatty.is_community_moderator(p_community_id, v_uid)
        OR (NOT v_is_private AND chatty.is_community_member(p_community_id, v_uid))
    ) THEN
        RAISE EXCEPTION 'Not permitted to invite to this community' USING ERRCODE = '42501';
    END IF;

    IF EXISTS (
        SELECT 1 FROM chatty.community_members
        WHERE community_id = p_community_id AND user_id = p_invitee_id
    ) THEN
        RAISE EXCEPTION 'User is already a member or has a pending request' USING ERRCODE = '23505';
    END IF;

    INSERT INTO chatty.community_invitations (community_id, inviter_id, invitee_id)
    VALUES (p_community_id, v_uid, p_invitee_id)
    ON CONFLICT (community_id, invitee_id) DO UPDATE
        SET inviter_id = EXCLUDED.inviter_id,
            status = 'pending',
            created_at = NOW(),
            responded_at = NULL
    RETURNING id INTO v_invitation_id;

    RETURN v_invitation_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.invite_to_community(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.invite_to_community(UUID, UUID)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.respond_community_invitation(p_invitation_id UUID, p_accept BOOLEAN)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_inv chatty.community_invitations%ROWTYPE;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT * INTO v_inv
    FROM chatty.community_invitations
    WHERE id = p_invitation_id
    FOR UPDATE;

    IF NOT FOUND OR v_inv.invitee_id <> v_uid OR v_inv.status <> 'pending' THEN
        RETURN FALSE;
    END IF;

    IF p_accept THEN
        IF chatty.is_account_blocked(v_uid) THEN
            RAISE EXCEPTION 'Account is not permitted to perform this action' USING ERRCODE = '42501';
        END IF;
        IF EXISTS (
            SELECT 1 FROM chatty.community_members
            WHERE community_id = v_inv.community_id AND user_id = v_uid AND status = 'banned'
        ) THEN
            RAISE EXCEPTION 'You are not permitted to join this community' USING ERRCODE = '42501';
        END IF;
        INSERT INTO chatty.community_members (community_id, user_id, role, status)
        VALUES (v_inv.community_id, v_uid, 'member', 'active')
        ON CONFLICT (community_id, user_id) DO UPDATE
            SET status = 'active'
            WHERE chatty.community_members.status <> 'banned';
    END IF;

    UPDATE chatty.community_invitations
       SET status = CASE WHEN p_accept THEN 'accepted' ELSE 'declined' END,
           responded_at = NOW()
     WHERE id = p_invitation_id;

    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.respond_community_invitation(UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.respond_community_invitation(UUID, BOOLEAN)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.set_community_member_role(
    p_community_id UUID,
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
    v_actor_role TEXT;
    v_target_role TEXT;
    v_updated INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF p_role NOT IN ('admin', 'moderator', 'member') THEN
        RAISE EXCEPTION 'Invalid role' USING ERRCODE = '22023';
    END IF;

    SELECT role INTO v_actor_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = v_uid AND status = 'active';
    IF NOT FOUND OR v_actor_role NOT IN ('owner', 'admin') THEN
        RAISE EXCEPTION 'Not permitted to change community roles' USING ERRCODE = '42501';
    END IF;

    SELECT role INTO v_target_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id AND status = 'active';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Member not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner role cannot be changed' USING ERRCODE = '42501';
    END IF;
    IF v_actor_role = 'admin' AND p_role = 'admin' THEN
        RAISE EXCEPTION 'Only the owner can appoint administrators' USING ERRCODE = '42501';
    END IF;
    IF v_actor_role = 'admin' AND v_target_role = 'admin' THEN
        RAISE EXCEPTION 'Only the owner can change administrator roles' USING ERRCODE = '42501';
    END IF;

    UPDATE chatty.community_members
       SET role = p_role
     WHERE community_id = p_community_id AND user_id = p_user_id;
    GET DIAGNOSTICS v_updated = ROW_COUNT;
    RETURN v_updated > 0;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_community_member_role(UUID, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_community_member_role(UUID, UUID, TEXT)
    TO postgres, authenticated, service_role;

CREATE OR REPLACE FUNCTION chatty.remove_community_member(p_community_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_target_role TEXT;
    v_deleted INTEGER;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;

    SELECT role INTO v_target_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id;
    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;
    IF v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner cannot be removed' USING ERRCODE = '42501';
    END IF;
    IF NOT (
        p_user_id = v_uid
        OR chatty.is_community_moderator(p_community_id, v_uid)
        OR chatty.is_moderator(v_uid)
    ) THEN
        RAISE EXCEPTION 'Not permitted to remove this member' USING ERRCODE = '42501';
    END IF;
    IF v_target_role IN ('admin', 'moderator')
       AND NOT chatty.is_community_moderator(p_community_id, v_uid)
       AND NOT chatty.is_moderator(v_uid) THEN
        RAISE EXCEPTION 'Not permitted to remove this member' USING ERRCODE = '42501';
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
    v_target_role TEXT;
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

    SELECT role INTO v_target_role
    FROM chatty.community_members
    WHERE community_id = p_community_id AND user_id = p_user_id;
    IF FOUND AND v_target_role = 'owner' THEN
        RAISE EXCEPTION 'The community owner cannot be banned' USING ERRCODE = '42501';
    END IF;

    IF p_banned THEN
        INSERT INTO chatty.community_members (community_id, user_id, role, status)
        VALUES (p_community_id, p_user_id, 'member', 'banned')
        ON CONFLICT (community_id, user_id) DO UPDATE
            SET status = 'banned', role = 'member';
    ELSE
        DELETE FROM chatty.community_members
        WHERE community_id = p_community_id AND user_id = p_user_id AND status = 'banned';
    END IF;
    RETURN TRUE;
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.set_community_ban(UUID, UUID, BOOLEAN) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.set_community_ban(UUID, UUID, BOOLEAN)
    TO postgres, authenticated, service_role;
