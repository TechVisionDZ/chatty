-- ============================================================================
-- Test Suite: Global platform expansion (migration 000032)
-- Covers identity-aware publishing (1-4), localization persistence,
-- export removal (9), permanent deletion + suppression (10-12),
-- 15-day deactivation and automatic deletion/retry (13-15), and
-- compatibility of existing post/comment/feed flows (16).
-- Runs against a disposable/local PostgreSQL cluster and rolls back.
-- ============================================================================

BEGIN;

SET LOCAL plpgsql.check_asserts = on;

-- Minimal Supabase Auth session storage emulation for local PostgreSQL.
CREATE TABLE IF NOT EXISTS auth.sessions (
    id UUID PRIMARY KEY,
    user_id UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE TABLE IF NOT EXISTS auth.refresh_tokens (
    id BIGSERIAL PRIMARY KEY,
    user_id UUID,
    session_id UUID,
    revoked BOOLEAN NOT NULL DEFAULT FALSE
);

-- Fixtures (created as postgres).
INSERT INTO auth.users (id, email, phone, raw_user_meta_data) VALUES
    ('10000000-0000-4000-8000-000000000001', 'expand-alice@example.com', NULL,
     '{"username": "expand_alice", "display_name": "Alice Publisher"}'::jsonb),
    ('10000000-0000-4000-8000-000000000002', 'expand-bob@example.com', NULL,
     '{"username": "expand_bob", "display_name": "Bob Outsider"}'::jsonb),
    ('10000000-0000-4000-8000-000000000003', 'expand-carol@example.com', NULL,
     '{"username": "expand_carol", "display_name": "Carol Heir"}'::jsonb),
    ('10000000-0000-4000-8000-000000000004', 'expand-dave-deleted@example.com', '+213555000111',
     '{"username": "expand_dave", "display_name": "Dave Delete"}'::jsonb),
    ('10000000-0000-4000-8000-000000000005', 'expand-erin-deact@example.com', '+213555000222',
     '{"username": "expand_erin", "display_name": "Erin Deactivate"}'::jsonb),
    ('10000000-0000-4000-8000-000000000006', 'expand-frank-due@example.com', NULL,
     '{"username": "expand_frank", "display_name": "Frank Due"}'::jsonb),
    ('10000000-0000-4000-8000-000000000007', 'expand-grace-retry@example.com', NULL,
     '{"username": "expand_grace", "display_name": "Grace Retry"}'::jsonb);

-- Pages and communities used by identity tests.
INSERT INTO chatty.pages (id, owner_id, name, username, description) VALUES
    ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001',
     'Alice Page', 'alice_page', 'Page owned by Alice'),
    ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000004',
     'Dave Page', 'dave_page', 'Page owned by Dave'),
    ('20000000-0000-4000-8000-000000000003', '10000000-0000-4000-8000-000000000004',
     'Dave Legacy Page', 'dave_legacy_page', 'Page without heir');

INSERT INTO chatty.page_members (page_id, user_id, role) VALUES
    ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000004', 'owner'),
    ('20000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000003', 'admin'),
    ('20000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', 'owner');

INSERT INTO chatty.communities (id, slug, name, description, owner_id, is_private) VALUES
    ('30000000-0000-4000-8000-000000000001', 'devgroup', 'Dev Group',
     'Group owned by Alice', '10000000-0000-4000-8000-000000000001', FALSE),
    ('30000000-0000-4000-8000-000000000002', 'davegroup', 'Dave Group',
     'Group owned by Dave', '10000000-0000-4000-8000-000000000004', FALSE);

INSERT INTO chatty.community_members (community_id, user_id, role, status) VALUES
    ('30000000-0000-4000-8000-000000000001', '10000000-0000-4000-8000-000000000001', 'owner', 'active'),
    ('30000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000004', 'owner', 'active'),
    ('30000000-0000-4000-8000-000000000002', '10000000-0000-4000-8000-000000000003', 'admin', 'active');

-- Active auth sessions / refresh tokens / device tokens for lifecycle tests.
INSERT INTO auth.sessions (id, user_id) VALUES
    ('40000000-0000-4000-8000-000000000004', '10000000-0000-4000-8000-000000000004'),
    ('40000000-0000-4000-8000-000000000005', '10000000-0000-4000-8000-000000000005'),
    ('40000000-0000-4000-8000-000000000006', '10000000-0000-4000-8000-000000000006'),
    ('40000000-0000-4000-8000-000000000007', '10000000-0000-4000-8000-000000000007');
INSERT INTO auth.refresh_tokens (user_id, session_id) VALUES
    ('10000000-0000-4000-8000-000000000004', '40000000-0000-4000-8000-000000000004'),
    ('10000000-0000-4000-8000-000000000005', '40000000-0000-4000-8000-000000000005'),
    ('10000000-0000-4000-8000-000000000006', '40000000-0000-4000-8000-000000000006'),
    ('10000000-0000-4000-8000-000000000007', '40000000-0000-4000-8000-000000000007');
INSERT INTO chatty.device_tokens (user_id, platform, token) VALUES
    ('10000000-0000-4000-8000-000000000004', 'android', 'fcm-token-dave-0123456789abcdef'),
    ('10000000-0000-4000-8000-000000000005', 'web', 'fcm-token-erin-0123456789abcdef');

SET LOCAL ROLE authenticated;

-- ----------------------------------------------------------------------------
-- Scenarios 1-4: identity-aware publishing
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000001', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "10000000-0000-4000-8000-000000000001", "role": "authenticated"}', true);

DO $$
DECLARE
    v_personal_id UUID;
    v_page_post_id UUID;
    v_group_post_id UUID;
    v_comment_id UUID;
    v_row RECORD;
    v_lang TEXT;
BEGIN
    -- 1. Personal profile publishing.
    v_personal_id := chatty.create_post('Personal hello', 'public');
    SELECT * INTO v_row FROM chatty.get_posts(p_post_id => v_personal_id) LIMIT 1;
    ASSERT v_row.author_username = 'expand_alice', 'Personal post must show personal username';
    ASSERT v_row.author_display_name = 'Alice Publisher', 'Personal post must show personal name';
    ASSERT v_row.publishing_identity_type = 'profile', 'Personal post identity type must be profile';
    ASSERT v_row.author_id = '10000000-0000-4000-8000-000000000001', 'Personal identity id is user id';
    ASSERT v_row.actor_id = '10000000-0000-4000-8000-000000000001', 'Actor must be authenticated user';

    -- 2. Page publishing.
    v_page_post_id := chatty.create_page_post(
        '20000000-0000-4000-8000-000000000001', 'Page hello', '[]'::jsonb);
    SELECT * INTO v_row FROM chatty.get_page_posts(
        '20000000-0000-4000-8000-000000000001', 10, 0) LIMIT 1;
    ASSERT v_row.author_username = 'alice_page', 'Page post must show Page username';
    ASSERT v_row.author_display_name = 'Alice Page', 'Page post must show Page name';
    ASSERT v_row.author_id = '20000000-0000-4000-8000-000000000001', 'Page post author id is Page id';
    ASSERT v_row.actor_id = '10000000-0000-4000-8000-000000000001', 'Page post must retain real actor';
    ASSERT v_row.publishing_identity_type = 'page', 'Page post identity type must be page';
    SELECT * INTO v_row FROM chatty.get_posts(p_post_id => v_page_post_id) LIMIT 1;
    ASSERT v_row.author_display_name = 'Alice Page', 'Feed read must also project Page identity';
    ASSERT v_row.actor_id = '10000000-0000-4000-8000-000000000001', 'Feed read keeps actor id';

    -- 3. Group publishing.
    v_group_post_id := chatty.create_post('Group hello', 'community',
        '30000000-0000-4000-8000-000000000001');
    SELECT * INTO v_row FROM chatty.get_posts(
        p_community_id => '30000000-0000-4000-8000-000000000001') LIMIT 1;
    ASSERT v_row.author_username = 'devgroup', 'Group post must show Group slug';
    ASSERT v_row.author_display_name = 'Dev Group', 'Group post must show Group name';
    ASSERT v_row.author_id = '30000000-0000-4000-8000-000000000001', 'Group post author id is Group id';
    ASSERT v_row.actor_id = '10000000-0000-4000-8000-000000000001', 'Group post must retain actor';
    ASSERT v_row.publishing_identity_type = 'group', 'Group post identity type must be group';

    -- Comments inherit the publishing context of their parent post.
    v_comment_id := chatty.create_comment(v_page_post_id, 'Comment on page post');
    SELECT * INTO v_row FROM chatty.get_post_comments(v_page_post_id) LIMIT 1;
    ASSERT v_row.author_display_name = 'Alice Page', 'Page post comment must show Page identity';
    ASSERT v_row.author_id = '10000000-0000-4000-8000-000000000001', 'Comment keeps actor in author_id for ownership';
    ASSERT v_row.actor_id = '10000000-0000-4000-8000-000000000001', 'Comment actor is authenticated user';
    ASSERT v_row.publishing_identity_id = '20000000-0000-4000-8000-000000000001',
        'Comment publishing identity id is Page id';

    -- 6-8. Language preference is stored per account (ar/fr/en/ru) and synced via preferences.
    INSERT INTO chatty.user_preferences (user_id, language)
    VALUES ('10000000-0000-4000-8000-000000000001', 'ar')
    ON CONFLICT (user_id) DO UPDATE SET language = EXCLUDED.language
    RETURNING language INTO v_lang;
    ASSERT v_lang = 'ar', 'Arabic preference must be stored';
    UPDATE chatty.user_preferences SET language = 'fr'
     WHERE user_id = '10000000-0000-4000-8000-000000000001' RETURNING language INTO v_lang;
    ASSERT v_lang = 'fr', 'French preference must be stored';
    BEGIN
        UPDATE chatty.user_preferences SET language = 'de'
         WHERE user_id = '10000000-0000-4000-8000-000000000001';
        RAISE EXCEPTION 'Unsupported language should be rejected';
    EXCEPTION WHEN check_violation THEN NULL;
    END;

    -- 9. Export endpoint is removed.
    ASSERT to_regprocedure('chatty.export_my_data()') IS NULL, 'Export RPC must not exist';
    ASSERT to_regprocedure('chatty.reactivate_my_account()') IS NULL, 'Reactivation RPC must be removed';
END $$;

-- 4. Unauthorized identities are rejected server-side.
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000002', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "10000000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
DO $$
BEGIN
    BEGIN
        PERFORM chatty.create_page_post(
            '20000000-0000-4000-8000-000000000001', 'Impersonated page post', '[]'::jsonb);
        RAISE EXCEPTION 'Outsider must not publish as a Page';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM chatty.create_post('Impersonated group post', 'community',
            '30000000-0000-4000-8000-000000000001');
        RAISE EXCEPTION 'Outsider must not publish in a Group they do not belong to';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        INSERT INTO chatty.posts (author_id, content, visibility, page_id)
        VALUES ('10000000-0000-4000-8000-000000000002', 'Direct forged page post', 'page',
                '20000000-0000-4000-8000-000000000001');
        RAISE EXCEPTION 'Direct insert using another Page identity must fail';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- Scenario 10-12: permanent deletion, session/token revocation, suppression
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000004', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "10000000-0000-4000-8000-000000000004", "role": "authenticated"}', true);
DO $$
BEGIN
    PERFORM chatty.delete_my_account();
END $$;

RESET ROLE;

DO $$
DECLARE
    v_count INTEGER;
    v_fingerprint TEXT;
BEGIN
    ASSERT (SELECT count(*) FROM auth.users
            WHERE id = '10000000-0000-4000-8000-000000000004') = 0,
        'Deleted account must be removed from auth.users';
    ASSERT (SELECT count(*) FROM chatty.profiles
            WHERE id = '10000000-0000-4000-8000-000000000004') = 0,
        'Deleted account profile must be removed';
    ASSERT (SELECT count(*) FROM auth.sessions
            WHERE user_id = '10000000-0000-4000-8000-000000000004') = 0,
        'All auth sessions must be revoked immediately on deletion';
    ASSERT (SELECT count(*) FROM auth.refresh_tokens
            WHERE user_id = '10000000-0000-4000-8000-000000000004') = 0,
        'All refresh tokens must be removed on deletion';
    ASSERT (SELECT count(*) FROM chatty.device_tokens
            WHERE user_id = '10000000-0000-4000-8000-000000000004') = 0,
        'All device/FCM tokens must be removed on deletion';

    -- Page/Group stewardship is transferred to the remaining admin.
    ASSERT (SELECT owner_id FROM chatty.pages
            WHERE id = '20000000-0000-4000-8000-000000000002')
           = '10000000-0000-4000-8000-000000000003',
        'Owned Page must transfer to remaining admin';
    ASSERT (SELECT role FROM chatty.page_members
            WHERE page_id = '20000000-0000-4000-8000-000000000002'
              AND user_id = '10000000-0000-4000-8000-000000000003') = 'owner',
        'Page heir must become owner';
    ASSERT (SELECT count(*) FROM chatty.pages
            WHERE id = '20000000-0000-4000-8000-000000000003') = 0,
        'Owned Page with no heir must be removed';
    ASSERT (SELECT owner_id FROM chatty.communities
            WHERE id = '30000000-0000-4000-8000-000000000002')
           = '10000000-0000-4000-8000-000000000003',
        'Owned Group must transfer to remaining admin';

    -- Suppressed identifiers are keyed HMAC fingerprints only, never plaintext.
    ASSERT (SELECT count(*) FROM chatty.suppressed_identifiers
            WHERE kind = 'email') = 1, 'Deleted email must be suppressed';
    ASSERT (SELECT count(*) FROM chatty.suppressed_identifiers
            WHERE kind = 'phone') = 1, 'Deleted phone must be suppressed';
    SELECT fingerprint INTO v_fingerprint FROM chatty.suppressed_identifiers WHERE kind = 'email';
    ASSERT v_fingerprint ~ '^[0-9a-f]{64}$', 'Suppression fingerprint must be 64 hex chars';
    ASSERT v_fingerprint <> 'expand-dave-deleted@example.com',
        'Plaintext email must never be stored';
    ASSERT NOT has_function_privilege('anon', 'chatty.suppression_fingerprint(text,text)', 'EXECUTE'),
        'Anonymous clients cannot compute suppression fingerprints';
    ASSERT NOT has_function_privilege('authenticated', 'chatty.suppression_fingerprint(text,text)', 'EXECUTE'),
        'Authenticated clients cannot compute suppression fingerprints';
    ASSERT NOT has_table_privilege('authenticated', 'chatty.suppressed_identifiers', 'SELECT'),
        'Clients cannot read suppression fingerprints';
    ASSERT NOT has_table_privilege('authenticated', 'chatty.account_suppression_secret', 'SELECT'),
        'Clients cannot read the HMAC secret';

    -- 11. Deleted email cannot register again (including case/whitespace variant).
    BEGIN
        INSERT INTO auth.users (id, email, raw_user_meta_data)
        VALUES ('10000000-0000-4000-8000-000000000099',
                '  EXPAND-DAVE-DELETED@example.com ',
                '{"username": "reuse_email", "display_name": "Reuse"}'::jsonb);
        RAISE EXCEPTION 'Deleted email must not be reusable';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;

    -- 12. Deleted phone cannot register again (normalized formatting variant).
    BEGIN
        INSERT INTO auth.users (id, email, phone, raw_user_meta_data)
        VALUES ('10000000-0000-4000-8000-000000000098',
                'expand-new-phone@example.com', '+213 555 000 111',
                '{"username": "reuse_phone", "display_name": "Reuse"}'::jsonb);
        RAISE EXCEPTION 'Deleted phone must not be reusable';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- Scenarios 13-15: 15-day deactivation, expiry deletion and retryable jobs
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000005', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "10000000-0000-4000-8000-000000000005", "role": "authenticated"}', true);
DO $$
BEGIN
    PERFORM chatty.deactivate_my_account();
END $$;

RESET ROLE;

DO $$
DECLARE
    v_job RECORD;
    v_deactivated TIMESTAMPTZ;
    v_count INTEGER;
BEGIN
    -- 13. Deactivation: server timestamp, login block, session/token revocation.
    SELECT deactivated_at INTO v_deactivated FROM chatty.profiles
     WHERE id = '10000000-0000-4000-8000-000000000005';
    ASSERT v_deactivated IS NOT NULL, 'Deactivation timestamp must be recorded';
    ASSERT (SELECT banned_until >= v_deactivated + INTERVAL '15 days' FROM auth.users
            WHERE id = '10000000-0000-4000-8000-000000000005'),
        'Deactivated account must be blocked from login for 15 days';
    ASSERT (SELECT count(*) FROM auth.sessions
            WHERE user_id = '10000000-0000-4000-8000-000000000005') = 0,
        'Deactivation must revoke all active sessions immediately';
    ASSERT (SELECT count(*) FROM auth.refresh_tokens
            WHERE user_id = '10000000-0000-4000-8000-000000000005') = 0,
        'Deactivation must revoke refresh tokens immediately';
    ASSERT (SELECT count(*) FROM chatty.device_tokens
            WHERE user_id = '10000000-0000-4000-8000-000000000005') = 0,
        'Deactivation must remove device tokens';
    SELECT * INTO v_job FROM chatty.account_deletion_jobs
     WHERE user_id = '10000000-0000-4000-8000-000000000005' AND reason = 'deactivation_expiry';
    ASSERT v_job.status = 'pending', 'Deactivation must schedule a pending deletion job';
    ASSERT v_job.due_at = v_deactivated + INTERVAL '15 days',
        'Deletion must be scheduled at exactly deactivation + 15 days';
END $$;

-- A deactivated account cannot publish or use authenticated actions.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000005', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "10000000-0000-4000-8000-000000000005", "role": "authenticated"}', true);
DO $$
BEGIN
    BEGIN
        PERFORM chatty.create_post('Should be blocked', 'public');
        RAISE EXCEPTION 'Deactivated account must not publish';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END $$;
RESET ROLE;

-- Before the 15-day mark, the worker must not delete the account.
DO $$
DECLARE
    v_deleted BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM chatty.process_due_account_deletions(25)
        WHERE user_id = '10000000-0000-4000-8000-000000000005'
    ) INTO v_deleted;
    ASSERT v_deleted = FALSE, 'Account must not be deleted before 15 days';
    ASSERT (SELECT count(*) FROM auth.users
            WHERE id = '10000000-0000-4000-8000-000000000005') = 1,
        'Deactivated account must survive until the 15-day deadline';
END $$;

-- Scenario 14: after 15 days the scheduled worker deletes the account.
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000006', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "10000000-0000-4000-8000-000000000006", "role": "authenticated"}', true);
DO $$
BEGIN
    PERFORM chatty.deactivate_my_account();
END $$;
RESET ROLE;

DO $$
BEGIN
    PERFORM set_config('chatty.internal_profile_write', 'on', true);
    UPDATE chatty.profiles
       SET deactivated_at = NOW() - INTERVAL '15 days 1 minute'
     WHERE id = '10000000-0000-4000-8000-000000000006';
    PERFORM set_config('chatty.internal_profile_write', 'off', true);
    UPDATE chatty.account_deletion_jobs
       SET due_at = NOW() - INTERVAL '1 minute', next_attempt_at = NOW() - INTERVAL '1 minute'
     WHERE user_id = '10000000-0000-4000-8000-000000000006';
END $$;

DO $$
DECLARE
    v_deleted BOOLEAN := FALSE;
BEGIN
    SELECT EXISTS (
        SELECT 1 FROM chatty.process_due_account_deletions(25)
        WHERE user_id = '10000000-0000-4000-8000-000000000006' AND outcome = 'deleted'
    ) INTO v_deleted;
    ASSERT v_deleted, 'Due deactivated account must be permanently deleted automatically';
    ASSERT (SELECT count(*) FROM auth.users
            WHERE id = '10000000-0000-4000-8000-000000000006') = 0,
        'Expired deactivated account must be removed';
    ASSERT (SELECT status FROM chatty.account_deletion_jobs
            WHERE user_id = '10000000-0000-4000-8000-000000000006') = 'completed',
        'Completed deletion job must be marked completed';
    ASSERT EXISTS (
        SELECT 1 FROM chatty.suppressed_identifiers
         WHERE kind = 'email'
           AND fingerprint = chatty.suppression_fingerprint('email', 'expand-frank-due@example.com')
    ), 'Expired deactivation must apply email suppression';
    -- Idempotence: running the worker again is a no-op for the deleted user.
    ASSERT NOT EXISTS (
        SELECT 1 FROM chatty.process_due_account_deletions(25)
        WHERE user_id = '10000000-0000-4000-8000-000000000006'
    ), 'Completed deletion jobs must not run again';
END $$;

-- Scenario 15: failed scheduled deletion is retried safely and succeeds later.
SELECT set_config('request.jwt.claim.sub', '10000000-0000-4000-8000-000000000007', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "10000000-0000-4000-8000-000000000007", "role": "authenticated"}', true);
DO $$
BEGIN
    PERFORM chatty.deactivate_my_account();
END $$;
RESET ROLE;

CREATE OR REPLACE FUNCTION public.test_fail_grace_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.email = 'expand-grace-retry@example.com' THEN
        RAISE EXCEPTION 'Simulated temporary deletion failure';
    END IF;
    RETURN OLD;
END;
$$;
CREATE TRIGGER test_fail_grace_delete_trigger
    BEFORE DELETE ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.test_fail_grace_delete();

SELECT set_config('chatty.internal_profile_write', 'on', false);
UPDATE chatty.profiles
   SET deactivated_at = NOW() - INTERVAL '15 days 1 minute'
 WHERE id = '10000000-0000-4000-8000-000000000007';
SELECT set_config('chatty.internal_profile_write', 'off', false);
UPDATE chatty.account_deletion_jobs
   SET due_at = NOW() - INTERVAL '1 minute', next_attempt_at = NOW() - INTERVAL '1 minute'
 WHERE user_id = '10000000-0000-4000-8000-000000000007';

DO $$
DECLARE
    v_outcome TEXT;
    v_job RECORD;
BEGIN
    SELECT outcome INTO v_outcome FROM chatty.process_due_account_deletions(25)
     WHERE user_id = '10000000-0000-4000-8000-000000000007';
    ASSERT v_outcome = 'retry_scheduled', 'Failed deletion must schedule a retry';
    SELECT * INTO v_job FROM chatty.account_deletion_jobs
     WHERE user_id = '10000000-0000-4000-8000-000000000007';
    ASSERT v_job.status = 'failed', 'Failed job must remain failed until retried';
    ASSERT v_job.attempts = 1, 'Failed job must record its attempt';
    ASSERT v_job.last_error IS NOT NULL, 'Failed job must record the error';
    ASSERT v_job.next_attempt_at > NOW(), 'Failed job must back off before retry';
    ASSERT (SELECT count(*) FROM auth.users
            WHERE id = '10000000-0000-4000-8000-000000000007') = 1,
        'Account must remain while a job is retrying';
END $$;

DROP TRIGGER test_fail_grace_delete_trigger ON auth.users;
DROP FUNCTION public.test_fail_grace_delete();

UPDATE chatty.account_deletion_jobs
   SET next_attempt_at = NOW() - INTERVAL '1 minute'
 WHERE user_id = '10000000-0000-4000-8000-000000000007';

DO $$
DECLARE
    v_outcome TEXT;
BEGIN
    SELECT outcome INTO v_outcome FROM chatty.process_due_account_deletions(25)
     WHERE user_id = '10000000-0000-4000-8000-000000000007';
    ASSERT v_outcome = 'deleted', 'Retried job must succeed after the temporary failure clears';
    ASSERT (SELECT status FROM chatty.account_deletion_jobs
            WHERE user_id = '10000000-0000-4000-8000-000000000007') = 'completed',
        'Retried job must be marked completed';
    ASSERT (SELECT count(*) FROM auth.users
            WHERE id = '10000000-0000-4000-8000-000000000007') = 0,
        'Account must be deleted after successful retry';
END $$;

-- Suppression checks for deactivation-expiry deletions.
DO $$
BEGIN
    ASSERT EXISTS (
        SELECT 1 FROM chatty.suppressed_identifiers
         WHERE kind = 'email'
           AND fingerprint = chatty.suppression_fingerprint('email', 'expand-frank-due@example.com')
    ), 'Deactivation expiry email must be suppressed';
    ASSERT EXISTS (
        SELECT 1 FROM chatty.suppressed_identifiers
         WHERE kind = 'email'
           AND fingerprint = chatty.suppression_fingerprint('email', 'expand-grace-retry@example.com')
    ), 'Retried deletion email must be suppressed';
END $$;

ROLLBACK;
