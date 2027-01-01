-- ============================================================================
-- Migration: 20260301000033_fix_list_friends_ambiguity.sql
-- Description: Fixes ambiguous column reference "id" in chatty.list_friends()
--   by explicitly qualifying and aliasing projected table columns.
-- ============================================================================

CREATE OR REPLACE FUNCTION chatty.list_friends(p_user_id UUID DEFAULT NULL)
RETURNS TABLE (
    id UUID,
    username VARCHAR(30),
    display_name VARCHAR(50),
    avatar_url TEXT,
    verified BOOLEAN,
    is_vip BOOLEAN,
    vip_title TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_target UUID := COALESCE(p_user_id, auth.uid());
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
    END IF;
    IF v_target <> v_uid AND EXISTS (
        SELECT 1 FROM chatty.profiles WHERE chatty.profiles.id = v_target AND chatty.profiles.is_private
    ) AND NOT chatty.are_friends(v_uid, v_target) THEN
        RETURN;
    END IF;

    RETURN QUERY
    SELECT p.id AS id, p.username AS username, p.display_name AS display_name, p.avatar_url AS avatar_url, p.verified AS verified, p.is_vip AS is_vip, p.vip_title AS vip_title
    FROM chatty.friend_requests fr
    JOIN chatty.profiles p ON p.id = CASE
        WHEN fr.requester_id = v_target THEN fr.recipient_id ELSE fr.requester_id END
    WHERE fr.status = 'accepted'
      AND (fr.requester_id = v_target OR fr.recipient_id = v_target)
      AND NOT chatty.is_blocked_between(v_uid, p.id)
    UNION
    SELECT p.id AS id, p.username AS username, p.display_name AS display_name, p.avatar_url AS avatar_url, p.verified AS verified, p.is_vip AS is_vip, p.vip_title AS vip_title
    FROM chatty.follows f1
    JOIN chatty.follows f2 ON f2.follower_id = f1.following_id AND f2.following_id = f1.follower_id
    JOIN chatty.profiles p ON p.id = f1.following_id
    WHERE f1.follower_id = v_target AND f1.status = 'accepted' AND f2.status = 'accepted'
      AND NOT chatty.is_blocked_between(v_uid, p.id)
      AND NOT EXISTS (
          SELECT 1 FROM chatty.friend_requests fr2
          WHERE fr2.status IN ('accepted', 'rejected')
            AND ((fr2.requester_id = v_target AND fr2.recipient_id = p.id)
              OR (fr2.requester_id = p.id AND fr2.recipient_id = v_target))
      );
END;
$$;
REVOKE EXECUTE ON FUNCTION chatty.list_friends(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.list_friends(UUID) TO postgres, authenticated, service_role;
