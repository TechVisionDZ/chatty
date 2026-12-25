-- ============================================================================
-- Migration: 20260301000003_social_graph.sql
-- Description: Social Graph tables (follows, blocks, mutes), RLS policies, search, and suggested users following ADR-0001
-- ============================================================================

-- 1. Create follows table
CREATE TABLE IF NOT EXISTS chatty.follows (
    follower_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    following_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    status VARCHAR(20) NOT NULL DEFAULT 'accepted' CHECK (status IN ('accepted', 'pending')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (follower_id, following_id),
    CHECK (follower_id <> following_id)
);

-- 2. Create blocks table
CREATE TABLE IF NOT EXISTS chatty.blocks (
    blocker_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    blocked_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (blocker_id, blocked_id),
    CHECK (blocker_id <> blocked_id)
);

-- 3. Create mutes table
CREATE TABLE IF NOT EXISTS chatty.mutes (
    muter_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    muted_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (muter_id, muted_id),
    CHECK (muter_id <> muted_id)
);

-- 4. Enable RLS on social graph tables
ALTER TABLE chatty.follows ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.blocks ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.mutes ENABLE ROW LEVEL SECURITY;

-- 5. RLS Policies for follows
CREATE POLICY "Follows are viewable if involved or profile is public"
    ON chatty.follows FOR SELECT
    USING (
        auth.uid() = follower_id OR auth.uid() = following_id OR
        EXISTS (
            SELECT 1 FROM chatty.profiles p WHERE p.id = following_id AND NOT p.is_private
        )
    );

CREATE POLICY "Users can create follow relationships or requests"
    ON chatty.follows FOR INSERT
    WITH CHECK (
        auth.uid() = follower_id AND
        NOT EXISTS (
            SELECT 1 FROM chatty.blocks b
            WHERE (b.blocker_id = following_id AND b.blocked_id = auth.uid())
               OR (b.blocker_id = auth.uid() AND b.blocked_id = following_id)
        )
    );

CREATE POLICY "Target users can update follow request status"
    ON chatty.follows FOR UPDATE
    USING (auth.uid() = following_id)
    WITH CHECK (auth.uid() = following_id);

CREATE POLICY "Users can delete their follows or remove followers"
    ON chatty.follows FOR DELETE
    USING (auth.uid() = follower_id OR auth.uid() = following_id);

-- 6. RLS Policies for blocks
CREATE POLICY "Users can view their own blocks"
    ON chatty.blocks FOR SELECT
    USING (auth.uid() = blocker_id);

CREATE POLICY "Users can create blocks"
    ON chatty.blocks FOR INSERT
    WITH CHECK (auth.uid() = blocker_id);

CREATE POLICY "Users can delete their blocks"
    ON chatty.blocks FOR DELETE
    USING (auth.uid() = blocker_id);

-- 7. RLS Policies for mutes
CREATE POLICY "Users can view their own mutes"
    ON chatty.mutes FOR SELECT
    USING (auth.uid() = muter_id);

CREATE POLICY "Users can create mutes"
    ON chatty.mutes FOR INSERT
    WITH CHECK (auth.uid() = muter_id);

CREATE POLICY "Users can delete their mutes"
    ON chatty.mutes FOR DELETE
    USING (auth.uid() = muter_id);

-- 8. Enable pg_trgm extension for profile search if available
CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;

-- 9. Explicit Grants (ADR-0001 §6)
GRANT SELECT, INSERT, UPDATE, DELETE ON chatty.follows TO authenticated, service_role;
GRANT SELECT, INSERT, DELETE ON chatty.blocks TO authenticated, service_role;
GRANT SELECT, INSERT, DELETE ON chatty.mutes TO authenticated, service_role;
GRANT SELECT ON chatty.follows, chatty.blocks, chatty.mutes TO anon;
