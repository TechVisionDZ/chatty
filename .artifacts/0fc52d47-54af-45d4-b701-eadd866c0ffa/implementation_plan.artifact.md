# Implementation Plan — Chatty Major Social Network Expansion

This plan outlines the implementation details for expanding Chatty into a comprehensive social networking platform across Web (React 19 + TypeScript + Tailwind CSS 4) and Android (Kotlin + Jetpack Compose + Material 3), backed by Supabase PostgreSQL migrations, RLS policies, and server-side RPCs.

## User Review Required

> [!IMPORTANT]
>
> - **VIP Ownership Badge:** The platform owner account (`Younes Meliani`) will be securely provisioned with the yellow VIP badge, the exact Arabic title `"المالك الشخصي ل Chatty"`, and the permanent `super_admin` role via an idempotent migration script.
> - **Database Migrations:** New ordered SQL migration (`20260301000016_social_network_expansion.sql`) will add tables and RPCs for post sharing, emoji reactions, pages, advanced profiles & privacy fields, anonymous group posting, post hiding/archiving, and verification requests, while strictly respecting Migration 15's privacy views and grants.
> - **Deployment Restriction:** Per instructions, this phase is local implementation and verification only. No remote migrations will be executed and no deployments will be triggered.

## Proposed Changes

### 1. Database & Backend Architecture (`supabase/migrations/`)

- **[NEW] Migration 16 (`20260301000016_social_network_expansion.sql`):**
  - **Profiles & Privacy Expansion:** Add optional columns to `profiles` (first_name, last_name, dob, gender, marital_status, employment_status, job_title, workplace, education, city, country, bio, interests, social_links JSONB) and privacy settings JSONB columns. Update `profiles_public` view and `get_my_profile()` RPC to enforce field-level privacy.
  - **Pages System:** Create `pages` table (id, owner_id, name, username, avatar_url, cover_url, description, category, contact_info, website, social_links, privacy, verification_status, created_at) and `page_members` table (page_id, user_id, role [owner/admin/moderator]). Add RLS policies and helper RPCs.
  - **Post Sharing:** Create `post_shares` table (id, post_id, user_id, target_type [user/group/page], target_id, created_at) with sharing statistics and privacy checks.
  - **Emoji Reactions:** Create `post_reactions` table (id, post_id, user_id, reaction_type [like/love/haha/wow/sad/angry/support], created_at) with unique constraint per user/post, replacement logic, and realtime triggers.
  - **Anonymous Group Posting:** Add `is_anonymous` boolean column to `group_posts` / `posts` with secure RLS ensuring author ID is hidden from regular members while accessible to group admins/moderators.
  - **Post Management:** Add `is_hidden`, `is_archived` columns to posts for hiding, archiving, and private archive management.
  - **Verification System:** Create `verification_requests` table (id, user_id, target_type [profile/page], proof_documents, status [pending/approved/rejected], rejection_reason, created_at) and verification badges on profiles/pages.
  - **VIP Ownership & Super Admin:** Provision `super_admin` role and VIP ownership metadata for the designated owner account.

### 2. Web Application (`apps/web`)

- **Profile & Privacy UI (`apps/web/src/features/profile/`):**
  - Expanded profile editing supporting all personal information fields and social media links with platform icons.
  - Field-level privacy dropdowns (Public, Private, Only Me, Friends Only, Followers Only).
- **Pages Feature (`apps/web/src/pages/PagesPage.tsx`, `CreatePageModal.tsx`, `PageDetailPage.tsx`):**
  - Page creation, management, role assignment, posts, and analytics.
- **Social Interactions (`apps/web/src/features/content/`):**
  - Multi-reaction picker (Like, Love, Haha, Wow, Sad, Angry, Support) with counts and reaction avatars.
  - Post sharing modal supporting sharing to feed, groups, pages, and copying links.
  - Post management options (Edit, Hide, Archive, Delete).
- **Anonymous Group Posting:** Toggle option in post composer when posting inside groups.
- **Verification & VIP Badge:** Display blue verification badges and the yellow VIP badge (`"المالك الشخصي ل Chatty"`) for the owner.

### 3. Android Application (`apps/android`)

- **Profile & Privacy Expansion (`apps/android/app/src/main/kotlin/com/chatty/app/feature/profile/`):**
  - Expanded Compose screens for editing personal info, social links, and privacy settings.
- **Pages Feature (`apps/android/app/src/main/kotlin/com/chatty/app/feature/pages/`):**
  - Native Compose screens for creating, browsing, and managing pages.
- **Social Interactions (`apps/android/app/src/main/kotlin/com/chatty/app/feature/content/`):**
  - Reaction selector sheet, post sharing with Android native share intent, and post management (edit, hide, archive, delete).
- **Anonymous Posting & Verification UI:** Support anonymous posting toggle in group composer and render verification & VIP badges (`"المالك الشخصي ل Chatty"`).

## Verification Plan

### Automated Tests

- Run local SQL tests via `supabase\tests\run-local-tests.ps1` to verify RLS, RPCs, and privacy rules.
- Run Web unit tests (`npm test`) and production build check (`npm run verify:web`).
- Run Android unit tests (`./gradlew test`).

### Manual Verification

- Verify Liquid Glass styling, theme persistence, and cross-platform feature parity.
