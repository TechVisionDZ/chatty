# Phase 3: Social Graph & User Identity Architecture & Implementation Plan (Revised)

This document provides the comprehensive, production-grade technical architecture for Chatty Phase 3 (Social Graph & User Identity), incorporating rigorous security models, server-side state machine operations, bidirectional block isolation, RLS recursion prevention, and expanded authorization testing strategies.

## 1. Avatar & Cover Storage Security Model

- **Public Bucket RLS with Path-Based Namespacing:** Storage buckets `avatars` and `covers` are configured as public buckets to enable high-performance direct client rendering without signed URL overhead.
- **Enumeration & Privacy Defense:** File paths are strictly enforced using user ID namespacing (`{user_id}/{random_uuid}.ext`), preventing object enumeration.
- **Strict Write/Update Control:** Storage RLS policies ensure authenticated users can only insert, update, or delete objects inside their designated folder (`(storage.foldername(name))[1] = auth.uid()::TEXT`), preventing unauthorized file overwrites.

## 2. Server-Side Follow & Request State Transitions (RPC Functions)

- **Zero Client Trust:** Clients never write raw relationship status flags to `chatty.follows`.
- **Database RPC State Machine:**
  - `chatty.follow_user(target_user_id UUID)`: Automatically inspects target profile privacy (`is_private`). If public, sets status to `accepted` and increments atomic counters. If private, sets status to `pending`.
  - `chatty.accept_follow_request(follower_id UUID)`: Target user accepts a pending request, atomically updating status to `accepted` and incrementing follower/following counts.
  - `chatty.reject_follow_request(follower_id UUID)` / `chatty.unfollow_user(target_user_id UUID)`: Safe cleanup and counter decrementing.

## 3. Bidirectional Block Isolation

- **Bilateral Enforcement Function:** `chatty.is_blocked_between(user_a UUID, user_b UUID) RETURNS BOOLEAN` (`SECURITY DEFINER`, `SET search_path = chatty, public, pg_temp`), returning true if either user has blocked the other.
- **Omnipresent Isolation:** Integrated into RLS policies for profiles, posts, follows, search, suggested users, and comment threads to guarantee complete bilateral invisibility and interaction prevention.

## 4. Restricted Profile Updates & Column Security

- **Permitted Columns Only:** RLS UPDATE policy on `chatty.profiles` restricts updates explicitly to `display_name`, `bio`, `avatar_url`, `cover_url`, and `is_private`.
- **Protected Fields:** System-managed identifiers (`id`), roles, timestamps, and counters (`followers_count`, `following_count`) are protected against client tampering.

## 5. RLS Recursion Prevention & Secure PostgreSQL Functions

- **Recursion Guard:** Direct cross-referencing between tables in RLS policies can trigger infinite recursion. We utilize `SECURITY DEFINER` helper functions with isolated `search_path` (`chatty, public, pg_temp`) to evaluate permissions safely.
- **Privilege Hardening:** All security-definer helper functions revoke `EXECUTE` from `PUBLIC` and explicitly grant execution rights to `authenticated` and `service_role` per ADR-0001 Revision 3.1.

## 6. Indexes, Constraints, Pagination & Concurrency

- **Performance Indexes:** B-tree indexes on `follows(follower_id)`, `follows(following_id)`, `blocks(blocker_id, blocked_id)`, `mutes(muter_id, muted_id)`, and GIN trigram indexes on `profiles(username gin_trgm_ops, display_name gin_trgm_ops)`.
- **Constraints & Concurrency:** Unique primary keys, check constraints (`follower_id <> following_id`), and atomic database operations preventing duplicate or racing relationship entries.
- **Cursor-Based Pagination:** Cursor pagination using `created_at` and `id` for follower lists and search results.

## 7. Search & Suggested-User Filtering

- **Search Filtering:** Excludes blocked users (both directions) and respects private account boundaries.
- **Suggested Users Algorithm:** Recommends public profiles excluding self, existing follows, pending requests, and bidirectional block pairs, ranked by mutual connections and account creation recency.

## 8. Expanded Verification Plan (Positive & Negative Tests)

- **Positive Authorization Tests:**
  - Successful follow on public account (results in `accepted`).
  - Successful follow request on private account (results in `pending`).
  - Accepting a pending follow request updates counters correctly.
  - Profile updates succeed for permitted columns (`bio`, `display_name`).
- **Negative Authorization Tests:**
  - Blocked user attempting to view or follow target profile (rejected by RLS / block check).
  - Client attempting to insert `accepted` status directly on a private profile via raw table insert (rejected by RPC / RLS constraint).
  - Non-owner attempting to modify protected profile columns or another user's profile (rejected by `auth.uid() = id`).
  - Self-follow or self-block attempt (rejected by `CHECK (id <> target_id)`).

## 9. Task List Audit

- All tasks in `task-list.md` are correctly marked as uncompleted (`[ ]`) pending implementation and verification execution.
