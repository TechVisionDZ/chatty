-- ============================================================================
-- Migration: 20260301000001_initial_schema.sql
-- Description: Initial schema for Chatty (profiles and posts tables) following ADR-0001
-- ============================================================================

-- 1. Create application schema (owned by dedicated non-login role or postgres during init)
CREATE SCHEMA IF NOT EXISTS chatty AUTHORIZATION postgres;

-- 2. Revoke default public schema access and ensure secure defaults
REVOKE ALL ON SCHEMA chatty FROM PUBLIC;
GRANT USAGE ON SCHEMA chatty TO anon, authenticated, service_role;

-- 3. Explicit default privileges per ADR-0001
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA chatty
    REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA chatty
    GRANT USAGE, SELECT ON SEQUENCES TO authenticated, service_role;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA chatty
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO authenticated, service_role;

ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA chatty
    GRANT SELECT ON TABLES TO anon;

-- 4. Create profiles table
CREATE TABLE IF NOT EXISTS chatty.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    username VARCHAR(30) UNIQUE NOT NULL CHECK (username ~ '^[a-zA-Z0-9_]{3,30}$'),
    display_name VARCHAR(50) NOT NULL,
    bio VARCHAR(255),
    avatar_url TEXT,
    cover_url TEXT,
    is_private BOOLEAN NOT NULL DEFAULT FALSE,
    followers_count INTEGER NOT NULL DEFAULT 0 CHECK (followers_count >= 0),
    following_count INTEGER NOT NULL DEFAULT 0 CHECK (following_count >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 5. Create posts table
CREATE TABLE IF NOT EXISTS chatty.posts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    content VARCHAR(2000) NOT NULL,
    media_urls TEXT[] DEFAULT ARRAY[]::TEXT[],
    likes_count INTEGER NOT NULL DEFAULT 0 CHECK (likes_count >= 0),
    comments_count INTEGER NOT NULL DEFAULT 0 CHECK (comments_count >= 0),
    reposts_count INTEGER NOT NULL DEFAULT 0 CHECK (reposts_count >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 6. Enable Row Level Security (RLS)
ALTER TABLE chatty.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE chatty.posts ENABLE ROW LEVEL SECURITY;

-- 7. RLS Policies for profiles
-- Anyone can view public profiles
CREATE POLICY "Public profiles are viewable by everyone"
    ON chatty.profiles FOR SELECT
    USING (NOT is_private OR auth.uid() = id);

-- Users can update their own profile
CREATE POLICY "Users can update their own profile"
    ON chatty.profiles FOR UPDATE
    USING (auth.uid() = id)
    WITH CHECK (auth.uid() = id);

-- Users can insert their own profile on signup
CREATE POLICY "Users can insert their own profile"
    ON chatty.profiles FOR INSERT
    WITH CHECK (auth.uid() = id);

-- 8. RLS Policies for posts
-- Posts are viewable if author profile is public or user is author
CREATE POLICY "Posts are viewable by everyone unless author is private"
    ON chatty.posts FOR SELECT
    USING (
        EXISTS (
            SELECT 1 FROM chatty.profiles p
            WHERE p.id = posts.author_id AND (NOT p.is_private OR p.id = auth.uid())
        )
    );

-- Authenticated users can create posts
CREATE POLICY "Authenticated users can create posts"
    ON chatty.posts FOR INSERT
    WITH CHECK (auth.uid() = author_id);

-- Authors can update their own posts
CREATE POLICY "Authors can update their own posts"
    ON chatty.posts FOR UPDATE
    USING (auth.uid() = author_id)
    WITH CHECK (auth.uid() = author_id);

-- Authors can delete their own posts
CREATE POLICY "Authors can delete their own posts"
    ON chatty.posts FOR DELETE
    USING (auth.uid() = author_id);

-- 9. Explicit Grants (ADR-0001 §6)
GRANT USAGE ON SCHEMA chatty TO anon, authenticated, service_role;
GRANT SELECT ON chatty.profiles TO anon, authenticated, service_role;
GRANT INSERT, UPDATE ON chatty.profiles TO authenticated, service_role;
GRANT SELECT ON chatty.posts TO anon, authenticated, service_role;
GRANT INSERT, UPDATE, DELETE ON chatty.posts TO authenticated, service_role;
