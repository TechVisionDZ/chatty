-- ============================================================================
-- Migration: 20260301000019_profiles_public_security_invoker.sql
-- Description: Make chatty.profiles_public use SECURITY INVOKER so Row Level
--              Security on chatty.profiles is evaluated for the calling user.
-- ============================================================================

ALTER VIEW chatty.profiles_public SET (security_invoker = true);

-- Minimum column-level access required for the invoker view to read its
-- underlying public columns.
GRANT SELECT (id, username, display_name, bio, avatar_url, cover_url, is_private,
              followers_count, following_count, website, verified, created_at,
              updated_at, is_vip, vip_title)
    ON chatty.profiles TO anon, authenticated;

-- Allow anonymous and authenticated callers to evaluate the view predicates.
GRANT EXECUTE ON FUNCTION chatty.is_moderator(UUID) TO anon, authenticated;

-- The view itself remains readable by clients.
GRANT SELECT ON chatty.profiles_public TO anon, authenticated, service_role;
EOF