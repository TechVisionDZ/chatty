-- ============================================================================
-- Test Suite: Social graph RPC state machine, block isolation, and privileges
-- Covers migration 20260301000006_social_graph_functions_and_block_isolation.sql.
-- Run against a disposable/local Supabase database; the transaction rolls back.
-- See supabase/tests/README.md for runner instructions.
-- ============================================================================

BEGIN;

-- Make ASSERT failures deterministic even if a runner disables them.
SET LOCAL plpgsql.check_asserts = on;

-- Fixtures: five users created through auth.users (profile trigger populates rows)
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    ('11111111-1111-1111-1111-111111111111', 'alice@example.com',
     '{"username": "alice", "display_name": "Alice Updated"}'::jsonb),
    ('22222222-2222-2222-2222-222222222222', 'bob@example.com',
     '{"username": "bob", "display_name": "Bob"}'::jsonb),
    ('33333333-3333-3333-3333-333333333333', 'carol@example.com',
     '{"username": "carol", "display_name": "Carol"}'::jsonb),
    ('44444444-4444-4444-4444-444444444444', 'dave@example.com',
     '{"username": "dave", "display_name": "Dave Discoverable"}'::jsonb),
    ('55555555-5555-5555-5555-555555555555', 'erin@example.com',
     '{"username": "erin", "display_name": "Erin"}'::jsonb);

-- Carol is a private account.
UPDATE chatty.profiles SET is_private = TRUE
WHERE id = '33333333-3333-3333-3333-333333333333';

SET LOCAL ROLE authenticated;

-- ----------------------------------------------------------------------------
-- 1. Alice: permitted profile fields update; protected fields/INSERT are denied
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
    v_name TEXT;
    v_bio TEXT;
BEGIN
    UPDATE chatty.profiles
       SET display_name = 'Alice Updated',
           bio = 'Alice bio',
           is_private = FALSE
     WHERE id = '11111111-1111-1111-1111-111111111111';

    SELECT display_name, bio INTO v_name, v_bio
    FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_name = 'Alice Updated', 'display_name update should succeed';
    ASSERT v_bio = 'Alice bio', 'bio update should succeed';

    BEGIN
        UPDATE chatty.profiles SET username = 'alice_hacked'
        WHERE id = '11111111-1111-1111-1111-111111111111';
        RAISE EXCEPTION 'Expected username update to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;

    BEGIN
        UPDATE chatty.profiles SET followers_count = 999
        WHERE id = '11111111-1111-1111-1111-111111111111';
        RAISE EXCEPTION 'Expected direct counter update to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;

    BEGIN
        UPDATE chatty.profiles SET following_count = 999
        WHERE id = '11111111-1111-1111-1111-111111111111';
        RAISE EXCEPTION 'Expected direct following counter update to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;

    BEGIN
        UPDATE chatty.profiles SET created_at = NOW() - INTERVAL '1 year'
        WHERE id = '11111111-1111-1111-1111-111111111111';
        RAISE EXCEPTION 'Expected created_at update to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;

    BEGIN
        INSERT INTO chatty.profiles (id, username, display_name, followers_count)
        VALUES (
            '11111111-1111-1111-1111-111111111111',
            'ghost',
            'Ghost',
            99
        );
        RAISE EXCEPTION 'Expected direct profile insert to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 1, 'Profile insert bypass must not create/overwrite a row';

    BEGIN
        INSERT INTO chatty.follows (follower_id, following_id, status)
        VALUES (
            '11111111-1111-1111-1111-111111111111',
            '44444444-4444-4444-4444-444444444444',
            'accepted'
        );
        RAISE EXCEPTION 'Expected direct follow insert to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;

    BEGIN
        INSERT INTO chatty.blocks (blocker_id, blocked_id)
        VALUES (
            '11111111-1111-1111-1111-111111111111',
            '44444444-4444-4444-4444-444444444444'
        );
        RAISE EXCEPTION 'Expected direct block insert to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- 2. Alice follows public Bob -> accepted, idempotent, invalid targets rejected
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_status TEXT;
    v_count INTEGER;
BEGIN
    SELECT chatty.follow_user('22222222-2222-2222-2222-222222222222') INTO v_status;
    ASSERT v_status = 'accepted', 'Expected accepted when following a public account';

    SELECT chatty.follow_user('22222222-2222-2222-2222-222222222222') INTO v_status;
    ASSERT v_status = 'accepted', 'Repeated follow should return existing status';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 1, 'Bob followers_count should be 1 after one accepted follow';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 1, 'Alice following_count should be 1 after one accepted follow';

    BEGIN
        PERFORM chatty.follow_user('11111111-1111-1111-1111-111111111111');
        RAISE EXCEPTION 'Expected self-follow to be rejected';
    EXCEPTION WHEN SQLSTATE '22023' THEN
        NULL;
    END;

    BEGIN
        PERFORM chatty.follow_user(NULL);
        RAISE EXCEPTION 'Expected NULL follow target to be rejected';
    EXCEPTION WHEN SQLSTATE '22023' THEN
        NULL;
    END;

    BEGIN
        PERFORM chatty.follow_user('99999999-9999-4999-8999-999999999999');
        RAISE EXCEPTION 'Expected missing profile to be rejected';
    EXCEPTION WHEN SQLSTATE 'P0002' THEN
        NULL;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- 3. Dave follows public Bob too (for mutual ranking later)
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_status TEXT;
    v_count INTEGER;
BEGIN
    SELECT chatty.follow_user('22222222-2222-2222-2222-222222222222') INTO v_status;
    ASSERT v_status = 'accepted', 'Dave following public Bob should be accepted';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 2, 'Bob followers_count should be 2 after Alice and Dave follow';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 1, 'Dave following_count should be 1';
END $$;

-- ----------------------------------------------------------------------------
-- 4. Alice: private pending follow, search, suggestions, pagination, escaping
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_status TEXT;
    v_count INTEGER;
    v_id UUID;
    v_created TIMESTAMPTZ;
    v_username TEXT;
    v_mutual INTEGER;
BEGIN
    SELECT chatty.follow_user('33333333-3333-3333-3333-333333333333') INTO v_status;
    ASSERT v_status = 'pending', 'Expected pending when following a private account';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 1, 'Pending request must not increment following_count';

    -- Search privacy and self-exclusion
    SELECT count(*) INTO v_count FROM chatty.search_users('alice');
    ASSERT v_count = 0, 'Search must exclude the calling user';
    SELECT count(*) INTO v_count FROM chatty.search_users('carol');
    ASSERT v_count = 0, 'Private profile must not leak through search';

    SELECT count(*) INTO v_count FROM chatty.search_users('bob');
    ASSERT v_count = 1, 'Public profile should be found by search';
    SELECT count(*) INTO v_count FROM chatty.search_users('bob')
    WHERE relationship_status = 'accepted';
    ASSERT v_count = 1, 'Search must report accepted relationship status';

    SELECT count(*) INTO v_count FROM chatty.search_users('dave');
    ASSERT v_count = 1, 'Second public profile should be found by username';
    SELECT count(*) INTO v_count FROM chatty.search_users('Discoverable')
    WHERE username = 'dave' AND relationship_status = 'none';
    ASSERT v_count = 1, 'Search must match display_name and report none status';

    SELECT count(*) INTO v_count FROM chatty.search_users('erin');
    ASSERT v_count = 1, 'Erin should be searchable';

    -- Wildcard escaping: these would match broadly if not escaped
    SELECT count(*) INTO v_count FROM chatty.search_users('%');
    ASSERT v_count = 0, 'Percent sign must be treated literally in search';
    SELECT count(*) INTO v_count FROM chatty.search_users('_');
    ASSERT v_count = 0, 'Underscore must be treated literally in search';
    SELECT count(*) INTO v_count FROM chatty.search_users('\');
    ASSERT v_count = 0, 'Backslash must be treated literally in search';

    -- Limit clamping and cursor pagination (Dave id 4444..., Erin id 5555...)
    SELECT count(*) INTO v_count FROM chatty.search_users('e', NULL, NULL, 1);
    ASSERT v_count = 1, 'Search limit 1 should return one row';
    SELECT count(*) INTO v_count FROM chatty.search_users('e', NULL, NULL, 0);
    ASSERT v_count = 1, 'Search limit 0 must clamp to 1';
    SELECT count(*) INTO v_count FROM chatty.search_users('e');
    ASSERT v_count = 2, 'Dave and Erin should both match query e';

    SELECT id, created_at, username INTO v_id, v_created, v_username
    FROM chatty.search_users('e', NULL, NULL, 1);
    ASSERT v_username = 'erin', 'Tie-break order should put Erin (higher id) first';

    SELECT count(*) INTO v_count
    FROM chatty.search_users('e', v_created, v_id, 10);
    ASSERT v_count = 1, 'Second search page should contain only Dave';

    -- Suggested users: mutual ranking, excludes self/followed/private
    SELECT count(*) INTO v_count FROM chatty.suggested_users(20);
    ASSERT v_count = 2, 'Alice should be suggested Dave and Erin';

    SELECT count(*) INTO v_count FROM chatty.suggested_users(20)
    WHERE username IN ('alice', 'bob', 'carol');
    ASSERT v_count = 0, 'Suggestions must exclude self, followed, and private users';

    SELECT username, mutual_count INTO v_username, v_mutual
    FROM chatty.suggested_users(20)
    LIMIT 1;
    ASSERT v_username = 'dave' AND v_mutual = 1,
        'Dave should rank first with 1 mutual connection';

    SELECT count(*) INTO v_count FROM chatty.suggested_users(1);
    ASSERT v_count = 1, 'Suggested user limit should clamp/apply';
    SELECT count(*) INTO v_count FROM chatty.suggested_users(0);
    ASSERT v_count = 1, 'Suggested user limit 0 must clamp to 1';
END $$;

-- ----------------------------------------------------------------------------
-- 5. Carol: incoming request limit, reject, accept
-- ----------------------------------------------------------------------------
-- Erin follows private Carol (pending) so Carol has two incoming requests.
SELECT set_config('request.jwt.claim.sub', '55555555-5555-5555-5555-555555555555', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "55555555-5555-5555-5555-555555555555", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_status TEXT;
    v_count INTEGER;
BEGIN
    SELECT chatty.follow_user('33333333-3333-3333-3333-333333333333') INTO v_status;
    ASSERT v_status = 'pending', 'Erin following private Carol should be pending';
    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '55555555-5555-5555-5555-555555555555';
    ASSERT v_count = 0, 'Pending request must not increment Erin following_count';
END $$;

SELECT set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
    v_ok BOOLEAN;
    v_first UUID;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests();
    ASSERT v_count = 2, 'Carol should see Alice and Erin incoming requests';

    SELECT follower_id INTO v_first FROM chatty.incoming_follow_requests(1);
    ASSERT v_first = '55555555-5555-5555-5555-555555555555',
        'Incoming requests should be newest/highest id first and respect limit';

    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests(0);
    ASSERT v_count = 1, 'Incoming request limit 0 must clamp to 1';
    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests(1000);
    ASSERT v_count = 2, 'Incoming request limit 1000 should return both';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 0, 'Pending requests must not increment followers_count';

    SELECT chatty.reject_follow_request('55555555-5555-5555-5555-555555555555') INTO v_ok;
    ASSERT v_ok IS TRUE, 'Target should reject pending request';
    SELECT chatty.reject_follow_request('55555555-5555-5555-5555-555555555555') INTO v_ok;
    ASSERT v_ok IS FALSE, 'Rejecting an already removed request must be a no-op';

    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests();
    ASSERT v_count = 1, 'Rejected request should disappear from incoming requests';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 0, 'Rejecting a pending request must not change followers_count';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '55555555-5555-5555-5555-555555555555';
    ASSERT v_count = 0, 'Rejecting a pending request must not change following_count';

    SELECT chatty.accept_follow_request('11111111-1111-1111-1111-111111111111') INTO v_ok;
    ASSERT v_ok IS TRUE, 'Target should accept pending request';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 1, 'Accepting request should increment followers_count';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 2, 'Accepting request should increment follower following_count';

    SELECT chatty.accept_follow_request('11111111-1111-1111-1111-111111111111') INTO v_ok;
    ASSERT v_ok IS FALSE, 'Re-accepting an accepted follow must be a no-op';
END $$;

-- ----------------------------------------------------------------------------
-- 6. Bob: non-target request actions, follows Erin, creates a post
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
    v_ok BOOLEAN;
    v_status TEXT;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests();
    ASSERT v_count = 0, 'Bob has no pending incoming follow requests';

    SELECT chatty.accept_follow_request('11111111-1111-1111-1111-111111111111') INTO v_ok;
    ASSERT v_ok IS FALSE, 'Non-target must not accept a pending request';
    SELECT chatty.reject_follow_request('11111111-1111-1111-1111-111111111111') INTO v_ok;
    ASSERT v_ok IS FALSE, 'Non-target must not reject a pending request';

    SELECT chatty.follow_user('55555555-5555-5555-5555-555555555555') INTO v_status;
    ASSERT v_status = 'accepted', 'Bob following public Erin should be accepted';

    SET LOCAL ROLE postgres;
    INSERT INTO chatty.posts (id, author_id, content)
    VALUES (
        'b0b0b0b0-0000-4000-8000-000000000001',
        '22222222-2222-2222-2222-222222222222',
        'Bob post for block isolation test'
    );
    SET LOCAL ROLE authenticated;
END $$;

-- ----------------------------------------------------------------------------
-- 7. Alice: accepted private follower visibility, follow Erin, cancel pending
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
    v_status TEXT;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.search_users('carol')
    WHERE relationship_status = 'accepted';
    ASSERT v_count = 1, 'Accepted follower should see private Carol in search';

    SELECT chatty.follow_user('55555555-5555-5555-5555-555555555555') INTO v_status;
    ASSERT v_status = 'accepted', 'Alice following public Erin should be accepted';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 3, 'Alice should follow Bob, Carol, and Erin';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '55555555-5555-5555-5555-555555555555';
    ASSERT v_count = 2, 'Erin should have Alice and Bob as followers';
END $$;

-- Dave follows private Carol (pending) then cancels it.
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_status TEXT;
BEGIN
    SELECT chatty.follow_user('33333333-3333-3333-3333-333333333333') INTO v_status;
    ASSERT v_status = 'pending', 'Dave following private Carol should be pending';
END $$;

-- Carol (self) confirms a pending request does not change counters.
SELECT set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 1,
        'Dave pending request must not increment Carol followers_count';

    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests()
    WHERE follower_id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 1, 'Carol should see Dave pending request';
END $$;

-- Dave cancels his pending request.
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
    v_ok BOOLEAN;
BEGIN
    SELECT chatty.unfollow_user('33333333-3333-3333-3333-333333333333') INTO v_ok;
    ASSERT v_ok IS TRUE, 'Cancelling a pending follow should return true';
    SELECT chatty.unfollow_user('33333333-3333-3333-3333-333333333333') INTO v_ok;
    ASSERT v_ok IS FALSE, 'Repeating cancel should return false';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 1, 'Dave should still follow only Bob';
END $$;

-- Carol confirms cancelling a pending request did not change counters.
SELECT set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 1, 'Cancelling pending follow must not change followers_count';

    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests()
    WHERE follower_id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 0, 'Cancelled pending request should disappear';
END $$;

-- Dave unfollows accepted Bob, then re-follows for block cleanup coverage.
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
    v_ok BOOLEAN;
    v_status TEXT;
BEGIN
    SELECT chatty.unfollow_user('22222222-2222-2222-2222-222222222222') INTO v_ok;
    ASSERT v_ok IS TRUE, 'Unfollowing accepted Bob should return true';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 1, 'Unfollow should decrement Bob followers_count';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 0, 'Unfollow should decrement Dave following_count';

    SELECT chatty.follow_user('22222222-2222-2222-2222-222222222222') INTO v_status;
    ASSERT v_status = 'accepted', 'Re-follow public Bob should be accepted';
END $$;

-- ----------------------------------------------------------------------------
-- 8. Bob blocks Alice -> both directions isolated, follows cleaned, counters
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
    v_ok BOOLEAN;
BEGIN
    PERFORM chatty.block_user('11111111-1111-1111-1111-111111111111');

    ASSERT chatty.is_blocked_between(
        '22222222-2222-2222-2222-222222222222',
        '11111111-1111-1111-1111-111111111111'
    ), 'Block helper must detect block';
    ASSERT chatty.is_blocked_between(
        '11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222'
    ), 'Block helper must be bidirectional';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 1, 'Blocking should remove accepted Alice follow, leaving Dave';

    SELECT count(*) INTO v_count FROM chatty.get_posts(p_post_id => 'b0b0b0b0-0000-4000-8000-000000000001');
    ASSERT v_count = 1, 'Bob should see his own post';

    -- Idempotent block does not double-decrement counters.
    PERFORM chatty.block_user('11111111-1111-1111-1111-111111111111');
    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 1, 'Repeated block must not decrement counters again';

    -- Bob (blocker) must not see blocked Alice's follow of public Erin.
    SELECT count(*) INTO v_count FROM chatty.follows
    WHERE follower_id = '11111111-1111-1111-1111-111111111111'
      AND following_id = '55555555-5555-5555-5555-555555555555';
    ASSERT v_count = 0, 'Follows SELECT must hide blocked follower relationships';

    BEGIN
        PERFORM chatty.block_user('22222222-2222-2222-2222-222222222222');
        RAISE EXCEPTION 'Expected self-block to be rejected';
    EXCEPTION WHEN SQLSTATE '22023' THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.block_user(NULL);
        RAISE EXCEPTION 'Expected NULL block target to be rejected';
    EXCEPTION WHEN SQLSTATE '22023' THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.block_user('99999999-9999-4999-8999-999999999999');
        RAISE EXCEPTION 'Expected missing block target to be rejected';
    EXCEPTION WHEN SQLSTATE 'P0002' THEN
        NULL;
    END;

    SELECT chatty.unblock_user('11111111-1111-1111-1111-111111111111') INTO v_ok;
    ASSERT v_ok IS TRUE, 'Unblock should remove block';
    SELECT chatty.unblock_user('11111111-1111-1111-1111-111111111111') INTO v_ok;
    ASSERT v_ok IS FALSE, 'Unblocking a non-blocked user should return false';
    ASSERT NOT chatty.is_blocked_between(
        '22222222-2222-2222-2222-222222222222',
        '11111111-1111-1111-1111-111111111111'
    ), 'Block helper must clear after unblock';
END $$;

-- Block again so Alice's isolation assertions run against an active block.
DO $$
BEGIN
    PERFORM chatty.block_user('11111111-1111-1111-1111-111111111111');
END $$;

SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 0, 'Blocked profile must not be visible through RLS';

    SELECT count(*) INTO v_count FROM chatty.get_posts(p_post_id => 'b0b0b0b0-0000-4000-8000-000000000001');
    ASSERT v_count = 0, 'Blocked author posts must not be visible through RLS';

    SELECT count(*) INTO v_count FROM chatty.search_users('bob');
    ASSERT v_count = 0, 'Blocked profile must not appear in search';

    SELECT count(*) INTO v_count FROM chatty.suggested_users(20)
    WHERE username = 'bob';
    ASSERT v_count = 0, 'Blocked profile must not appear in suggestions';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 2, 'Blocking Alice must remove accepted Alice->Bob follow count';

    -- Alice must not see Bob's follow of public Erin (blocked follower check).
    SELECT count(*) INTO v_count FROM chatty.follows
    WHERE follower_id = '22222222-2222-2222-2222-222222222222'
      AND following_id = '55555555-5555-5555-5555-555555555555';
    ASSERT v_count = 0, 'Follows SELECT must hide blocked user in follower column';

    BEGIN
        PERFORM chatty.follow_user('22222222-2222-2222-2222-222222222222');
        RAISE EXCEPTION 'Expected blocked follow to fail';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;
END $$;

-- Dave is not involved in the block and still sees Bob and Bob's post.
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 1, 'Unrelated user should still see public Bob profile';

    SELECT count(*) INTO v_count FROM chatty.get_posts(p_post_id => 'b0b0b0b0-0000-4000-8000-000000000001');
    ASSERT v_count = 1, 'Unrelated user should still see Bob post';
END $$;

-- Unblock then re-follow: relationship operations work again.
SELECT set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "22222222-2222-2222-2222-222222222222", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_ok BOOLEAN;
BEGIN
    SELECT chatty.unblock_user('11111111-1111-1111-1111-111111111111') INTO v_ok;
    ASSERT v_ok IS TRUE, 'Unblock should succeed';
END $$;

SELECT set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_status TEXT;
    v_count INTEGER;
BEGIN
    SELECT chatty.follow_user('22222222-2222-2222-2222-222222222222') INTO v_status;
    ASSERT v_status = 'accepted', 'Following should work again after unblock';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 2, 'Bob followers_count should return to 2 after re-follow';
END $$;

-- ----------------------------------------------------------------------------
-- 9. Blocking removes a pending follow request too
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', '44444444-4444-4444-4444-444444444444', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "44444444-4444-4444-4444-444444444444", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_status TEXT;
BEGIN
    SELECT chatty.follow_user('33333333-3333-3333-3333-333333333333') INTO v_status;
    ASSERT v_status = 'pending', 'Dave following private Carol should be pending';
END $$;

SELECT set_config('request.jwt.claim.sub', '33333333-3333-3333-3333-333333333333', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "33333333-3333-3333-3333-333333333333", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests()
    WHERE follower_id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 1, 'Carol should see Dave pending request before block';

    PERFORM chatty.block_user('44444444-4444-4444-4444-444444444444');

    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests()
    WHERE follower_id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 0, 'Blocking should remove pending request';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 1, 'Removing pending request via block must not decrement followers';

    BEGIN
        PERFORM chatty.accept_follow_request('44444444-4444-4444-4444-444444444444');
        RAISE EXCEPTION 'Expected accept after block to fail';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.reject_follow_request('44444444-4444-4444-4444-444444444444');
        RAISE EXCEPTION 'Expected reject after block to fail';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- 10. Postgres verification of physical cleanup and auth.users cascade counters
-- ----------------------------------------------------------------------------
RESET ROLE;

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.follows
    WHERE follower_id = '44444444-4444-4444-4444-444444444444'
      AND following_id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 0, 'Pending follow row must be physically deleted by block cleanup';

    SELECT count(*) INTO v_count FROM chatty.blocks
    WHERE blocker_id = '33333333-3333-3333-3333-333333333333'
      AND blocked_id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 1, 'Block row should exist after block_user';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '44444444-4444-4444-4444-444444444444';
    ASSERT v_count = 1, 'Blocked pending request must not change Dave following_count';

    ASSERT NOT has_column_privilege(
        'authenticated', 'chatty.profiles', 'username', 'UPDATE'
    ), 'authenticated must not have UPDATE privilege on username';
    ASSERT NOT has_column_privilege(
        'authenticated', 'chatty.profiles', 'followers_count', 'UPDATE'
    ), 'authenticated must not have UPDATE privilege on followers_count';
    ASSERT NOT has_column_privilege(
        'authenticated', 'chatty.profiles', 'following_count', 'UPDATE'
    ), 'authenticated must not have UPDATE privilege on following_count';
    ASSERT NOT has_column_privilege(
        'authenticated', 'chatty.profiles', 'id', 'UPDATE'
    ), 'authenticated must not have UPDATE privilege on id';
    ASSERT NOT has_column_privilege(
        'authenticated', 'chatty.profiles', 'created_at', 'UPDATE'
    ), 'authenticated must not have UPDATE privilege on created_at';
    ASSERT has_column_privilege(
        'authenticated', 'chatty.profiles', 'display_name', 'UPDATE'
    ), 'authenticated must retain UPDATE privilege on display_name';
END $$;

-- Deleting Erin cascades to Erin's profile and follows, decrementing survivors.
-- State before delete: Alice follows Bob, Carol, Erin; Bob follows Erin.
DELETE FROM auth.users WHERE id = '55555555-5555-5555-5555-555555555555';

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 2, 'Deleting Erin should decrement Alice following_count to 2';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '22222222-2222-2222-2222-222222222222';
    ASSERT v_count = 0, 'Deleting Erin should decrement Bob following_count to 0';

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = '55555555-5555-5555-5555-555555555555';
    ASSERT v_count = 0, 'Erin profile should be deleted by cascade';
END $$;

-- Deleting Carol cascades her accepted follower link, decrementing Alice.
DELETE FROM auth.users WHERE id = '33333333-3333-3333-3333-333333333333';

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 1, 'Deleting Carol should decrement Alice following_count to 1';

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 0, 'Carol profile should be deleted by cascade';

    SELECT count(*) INTO v_count FROM chatty.blocks
    WHERE blocker_id = '33333333-3333-3333-3333-333333333333';
    ASSERT v_count = 0, 'Carol blocks should be deleted by cascade';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 0, 'Alice should have no followers';
END $$;

-- ----------------------------------------------------------------------------
-- 11. Fresh fixtures: reverse pending block, pending suggestion exclusion,
--     reciprocal block cleanup, deletion with both relationship directions
-- ----------------------------------------------------------------------------
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    ('66666666-6666-4666-8666-666666666666', 'frank@example.com',
     '{"username": "frank", "display_name": "Frank"}'::jsonb),
    ('77777777-7777-4777-8777-777777777777', 'gina@example.com',
     '{"username": "gina", "display_name": "Gina"}'::jsonb),
    ('88888888-8888-4888-8888-888888888888', 'hank@example.com',
     '{"username": "hank", "display_name": "Hank"}'::jsonb),
    ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'ivy@example.com',
     '{"username": "ivy", "display_name": "Ivy"}'::jsonb);

-- Frank starts private.
UPDATE chatty.profiles SET is_private = TRUE
WHERE id = '66666666-6666-4666-8666-666666666666';

SET LOCAL ROLE authenticated;

SELECT set_config('request.jwt.claim.sub', '77777777-7777-4777-8777-777777777777', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "77777777-7777-4777-8777-777777777777", "role": "authenticated"}',
    true
);

-- Gina follows private Frank (pending), then Gina (follower) blocks Frank.
DO $$
DECLARE
    v_status TEXT;
    v_count INTEGER;
BEGIN
    SELECT chatty.follow_user('66666666-6666-4666-8666-666666666666') INTO v_status;
    ASSERT v_status = 'pending', 'Gina following private Frank should be pending';

    PERFORM chatty.block_user('66666666-6666-4666-8666-666666666666');

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '77777777-7777-4777-8777-777777777777';
    ASSERT v_count = 0, 'Reverse pending block must not change Gina following_count';

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = '66666666-6666-4666-8666-666666666666';
    ASSERT v_count = 0, 'Gina must not see blocked Frank profile';

    BEGIN
        PERFORM chatty.follow_user('66666666-6666-4666-8666-666666666666');
        RAISE EXCEPTION 'Expected blocked follow to fail';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;
END $$;

-- Frank (blocked target) also cannot see Gina's profile.
SELECT set_config('request.jwt.claim.sub', '66666666-6666-4666-8666-666666666666', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "66666666-6666-4666-8666-666666666666", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '66666666-6666-4666-8666-666666666666';
    ASSERT v_count = 0, 'Reverse pending block must not change Frank followers_count';

    SELECT count(*) INTO v_count FROM chatty.incoming_follow_requests();
    ASSERT v_count = 0, 'Blocked pending request must be removed';

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = '77777777-7777-4777-8777-777777777777';
    ASSERT v_count = 0, 'Frank must not see blocked Gina profile';
END $$;

-- Back to superuser: verify physical cleanup and unblock.
RESET ROLE;
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.follows
    WHERE follower_id = '77777777-7777-4777-8777-777777777777'
      AND following_id = '66666666-6666-4666-8666-666666666666';
    ASSERT v_count = 0, 'Reverse pending follow row must be physically deleted';
END $$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '77777777-7777-4777-8777-777777777777', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "77777777-7777-4777-8777-777777777777", "role": "authenticated"}',
    true
);
DO $$
BEGIN
    ASSERT chatty.unblock_user('66666666-6666-4666-8666-666666666666') IS TRUE,
        'Gina should unblock Frank';
END $$;

-- Gina creates a pending follow while Frank is private.
DO $$
BEGIN
    ASSERT chatty.follow_user('66666666-6666-4666-8666-666666666666') = 'pending',
        'Gina pending follow to private Frank should be pending';
END $$;

-- Superuser flips Frank to public while the pending row remains.
RESET ROLE;
UPDATE chatty.profiles SET is_private = FALSE
WHERE id = '66666666-6666-4666-8666-666666666666';

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '77777777-7777-4777-8777-777777777777', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "77777777-7777-4777-8777-777777777777", "role": "authenticated"}',
    true
);

DO $$
DECLARE
    v_count INTEGER;
    v_ok BOOLEAN;
    v_status TEXT;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.search_users('frank')
    WHERE username = 'frank' AND relationship_status = 'pending';
    ASSERT v_count = 1, 'Search should expose pending status on now-public profile';

    SELECT count(*) INTO v_count FROM chatty.suggested_users(20)
    WHERE username = 'frank';
    ASSERT v_count = 0, 'Suggestions must exclude profiles with a pending follow';

    SELECT chatty.unfollow_user('66666666-6666-4666-8666-666666666666') INTO v_ok;
    ASSERT v_ok IS TRUE, 'Gina should cancel pending follow to Frank';

    SELECT count(*) INTO v_count FROM chatty.suggested_users(20)
    WHERE username = 'frank';
    ASSERT v_count = 1, 'Cancelled pending follow should make Frank suggestible';
END $$;

-- Reciprocal accepted follows between Hank and Ivy are both removed by a block.
SELECT set_config('request.jwt.claim.sub', '88888888-8888-4888-8888-888888888888', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "88888888-8888-4888-8888-888888888888", "role": "authenticated"}',
    true
);
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    ASSERT chatty.follow_user('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') = 'accepted',
        'Hank should follow public Ivy';

    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '88888888-8888-4888-8888-888888888888';
    ASSERT v_count = 1, 'Hank following_count should be 1';
END $$;

SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "role": "authenticated"}',
    true
);
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    ASSERT chatty.follow_user('88888888-8888-4888-8888-888888888888') = 'accepted',
        'Ivy should follow public Hank';

    ASSERT (SELECT following_count FROM chatty.profiles
            WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') = 1,
        'Ivy following_count should be 1';
    ASSERT (SELECT followers_count FROM chatty.profiles
            WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') = 1,
        'Ivy followers_count should be 1';
    ASSERT (SELECT followers_count FROM chatty.profiles
            WHERE id = '88888888-8888-4888-8888-888888888888') = 1,
        'Hank followers_count should be 1';
END $$;

-- Hank blocks Ivy; both reciprocal follow rows and counters must be cleared.
SELECT set_config('request.jwt.claim.sub', '88888888-8888-4888-8888-888888888888', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "88888888-8888-4888-8888-888888888888", "role": "authenticated"}',
    true
);
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    PERFORM chatty.block_user('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '88888888-8888-4888-8888-888888888888';
    ASSERT v_count = 0, 'Reciprocal block should zero Hank followers_count';
    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '88888888-8888-4888-8888-888888888888';
    ASSERT v_count = 0, 'Reciprocal block should zero Hank following_count';

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    ASSERT v_count = 0, 'Hank must not see blocked Ivy profile';
END $$;

SELECT set_config('request.jwt.claim.sub', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa", "role": "authenticated"}',
    true
);
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    ASSERT v_count = 0, 'Reciprocal block should zero Ivy followers_count';
    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    ASSERT v_count = 0, 'Reciprocal block should zero Ivy following_count';
END $$;

-- Back to superuser: physical reciprocal cleanup and deletion with both directions.
RESET ROLE;
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.follows
    WHERE (follower_id = '88888888-8888-4888-8888-888888888888'
           AND following_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')
       OR (follower_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
           AND following_id = '88888888-8888-4888-8888-888888888888');
    ASSERT v_count = 0, 'Reciprocal block must physically delete both follows';
END $$;

-- Gina follows public Frank (accepted) and Frank follows Alice (accepted).
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '77777777-7777-4777-8777-777777777777', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "77777777-7777-4777-8777-777777777777", "role": "authenticated"}',
    true
);
DO $$
BEGIN
    ASSERT chatty.follow_user('66666666-6666-4666-8666-666666666666') = 'accepted',
        'Gina should follow public Frank';
END $$;

SELECT set_config('request.jwt.claim.sub', '66666666-6666-4666-8666-666666666666', true);
SELECT set_config(
    'request.jwt.claims',
    '{"sub": "66666666-6666-4666-8666-666666666666", "role": "authenticated"}',
    true
);
DO $$
BEGIN
    ASSERT chatty.follow_user('11111111-1111-1111-1111-111111111111') = 'accepted',
        'Frank should follow public Alice';
END $$;

RESET ROLE;
DELETE FROM auth.users WHERE id = '66666666-6666-4666-8666-666666666666';

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT following_count INTO v_count FROM chatty.profiles
    WHERE id = '77777777-7777-4777-8777-777777777777';
    ASSERT v_count = 0, 'Deleting Frank should decrement Gina following_count';

    SELECT followers_count INTO v_count FROM chatty.profiles
    WHERE id = '11111111-1111-1111-1111-111111111111';
    ASSERT v_count = 0, 'Deleting Frank should decrement Alice followers_count';

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = '66666666-6666-4666-8666-666666666666';
    ASSERT v_count = 0, 'Frank profile should be deleted by cascade';
END $$;

-- ----------------------------------------------------------------------------
-- 12. Anonymous role: no follows table access, no RPC execution except helper
-- ----------------------------------------------------------------------------
SET LOCAL ROLE anon;

DO $$
BEGIN
    BEGIN
        PERFORM count(*) FROM chatty.follows;
        RAISE EXCEPTION 'Expected anon SELECT on follows to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;

    BEGIN
        PERFORM count(*) FROM chatty.blocks;
        RAISE EXCEPTION 'Expected anon SELECT on blocks to be denied';
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;

    BEGIN
        PERFORM chatty.follow_user('22222222-2222-2222-2222-222222222222');
        RAISE EXCEPTION 'Expected anon follow_user to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.unfollow_user('22222222-2222-2222-2222-222222222222');
        RAISE EXCEPTION 'Expected anon unfollow_user to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.accept_follow_request('11111111-1111-1111-1111-111111111111');
        RAISE EXCEPTION 'Expected anon accept_follow_request to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.reject_follow_request('11111111-1111-1111-1111-111111111111');
        RAISE EXCEPTION 'Expected anon reject_follow_request to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.block_user('22222222-2222-2222-2222-222222222222');
        RAISE EXCEPTION 'Expected anon block_user to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.unblock_user('22222222-2222-2222-2222-222222222222');
        RAISE EXCEPTION 'Expected anon unblock_user to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.search_users('bob');
        RAISE EXCEPTION 'Expected anon search_users to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.suggested_users(20);
        RAISE EXCEPTION 'Expected anon suggested_users to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;
    BEGIN
        PERFORM chatty.incoming_follow_requests(20);
        RAISE EXCEPTION 'Expected anon incoming_follow_requests to be denied';
    EXCEPTION WHEN insufficient_privilege THEN
        NULL;
    END;

    -- Documented residual: anon may evaluate the block helper for RLS.
    ASSERT has_function_privilege('anon', 'chatty.is_blocked_between(uuid, uuid)', 'EXECUTE'),
        'anon EXECUTE on is_blocked_between is intentionally retained';
    ASSERT has_function_privilege(
        'anon',
        'chatty.is_blocked_between(uuid, uuid)',
        'EXECUTE'
    ) AND NOT has_function_privilege('anon', 'chatty.follow_user(uuid)', 'EXECUTE'),
        'anon must not execute mutation RPCs';
END $$;

RESET ROLE;
ROLLBACK;
