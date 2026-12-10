# Phase 3: Social Graph & User Identity Architecture & Implementation Plan

This architecture plan defines the complete technical design for Chatty Phase 3 (Social Graph & User Identity), encompassing profile management, avatar/cover uploads, follow/unfollow workflows, public/private account isolation, follow requests, user blocking and muting, user search, and suggested users recommendation.

## User Review Required

> [!IMPORTANT]
> - **Private Account Privacy Model:** Private profile posts and follower counts are strictly guarded by Row Level Security (RLS) policies. Only accepted followers or profile owners can view protected content and accept/reject follow requests.
> - **Blocking Isolation:** Blocked relationships prevent interaction across all social graph operations, posts, and profile discovery.

## Open Questions

- Should suggested users ranking prioritize mutual followers or platform activity score? (Proposal: Mutual followers count + profile creation recency for MVP).

## Proposed Changes & Architecture

### 1. Social Graph Architecture
- **Relationships:** Directed graphs managed via `chatty.follows` (with status: `accepted` or `pending`), `chatty.blocks`, and `chatty.mutes`.
- **Visibility Control:** Profile and post visibility evaluated dynamically through PostgreSQL functions and RLS policies respecting account privacy (`is_private`), friendship status, and block lists.

### 2. Proposed Database Tables & Relationships
#### [NEW TABLES / MIGRATIONS]
- **`chatty.follows`**:
  - `follower_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE`
  - `following_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE`
  - `status VARCHAR(20) NOT NULL DEFAULT 'accepted' CHECK (status IN ('accepted', 'pending'))`
  - `created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()`
  - PRIMARY KEY `(follower_id, following_id)`
  - CHECK (`follower_id <> following_id`)
- **`chatty.blocks`**:
  - `blocker_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE`
  - `blocked_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE`
  - `created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()`
  - PRIMARY KEY `(blocker_id, blocked_id)`
  - CHECK (`blocker_id <> blocked_id`)
- **`chatty.mutes`**:
  - `muter_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE`
  - `muted_id UUID REFERENCES chatty.profiles(id) ON DELETE CASCADE`
  - `created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()`
  - PRIMARY KEY `(muter_id, muted_id)`
  - CHECK (`muter_id <> muted_id`)

### 3. RLS Security Policy Design
- **`chatty.profiles` update:** Expand policies so users can update their bio, display name, privacy setting (`is_private`), and avatar/cover URLs.
- **`chatty.follows` RLS:**
  - SELECT: Viewable if user is involved in the relationship or target profile is public.
  - INSERT: Authenticated user can follow or send follow request (forcing `pending` if target is private, `accepted` if public).
  - UPDATE: Target user can accept/reject pending follow requests.
  - DELETE: Users can unfollow or remove followers.
- **`chatty.blocks` & `chatty.mutes` RLS:**
  - Strict isolation: Only the owning user can manage their blocks/mutes. Blocked users cannot view blocker profile or posts.

### 4. Supabase Storage Architecture
- Buckets: `avatars` and `covers` (Public access buckets).
- RLS Storage Policies: Authenticated users can upload/update/delete files where path matches their user ID (`auth.uid() = (storage.foldername(name))[1]`).

### 5. API & RPC Functions
- `chatty.get_suggested_users(limit_count int)`: Returns recommended profiles excluding self, existing follows, blocked users, and pending requests.
- `chatty.search_profiles(query text)`: Trigram-indexed full text search across username and display name.

### 6. Web & Android Implementation Architecture
- **Web (`apps/web`):** React components for Profile, Edit Profile Modal, Follower/Following lists, Follow Requests inbox, Block/Mute settings, Search input with debouncing, and Suggested Users list.
- **Android (`apps/android`):** Compose screens (`UserProfileScreen`, `FollowersScreen`, `SearchScreen`, `SettingsScreen`) backed by ViewModels and Supabase Postgrest/Storage repositories.

### 7. UI/UX Design System
- Strict adherence to the approved **Liquid Glass** design system (glassmorphism, translucent surfaces, electric blue accents, responsive typography).

## Verification Plan

### Automated Tests
- Database pgTAP tests for RLS policies on `follows`, `blocks`, `mutes`, and private profile visibility.
- Web Vitest suite testing profile and social graph components.
- Android unit tests for ViewModels and Repositories.

### Manual Verification
- Deploy local Supabase stack or test environment and verify follow request flow, block isolation, profile updates, and image uploads.
