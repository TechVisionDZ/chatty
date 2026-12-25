-- ============================================================================
-- Test Suite: Social Graph Tests (Follows, Blocks, Mutes, RLS)
-- ============================================================================

-- Test 1: Successful public follow creation
DO $$
DECLARE
    v_user_1 UUID := gen_random_uuid();
    v_user_2 UUID := gen_random_uuid();
    v_success BOOLEAN;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_user_1, 'user1@example.com', '{"username": "user1"}'::jsonb);
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_user_2, 'user2@example.com', '{"username": "user2"}'::jsonb);

    INSERT INTO chatty.follows (follower_id, following_id, status) VALUES (v_user_1, v_user_2, 'accepted');

    SELECT EXISTS (
        SELECT 1 FROM chatty.follows WHERE follower_id = v_user_1 AND following_id = v_user_2 AND status = 'accepted'
    ) INTO v_success;

    ASSERT v_success, 'Test 1 Failed: Follow relationship was not created successfully.';
END $$;

-- Test 2: Block relationship prevention
DO $$
DECLARE
    v_user_1 UUID := gen_random_uuid();
    v_user_2 UUID := gen_random_uuid();
    v_blocked BOOLEAN;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_user_1, 'blocker@example.com', '{"username": "blocker"}'::jsonb);
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_user_2, 'blocked@example.com', '{"username": "blocked"}'::jsonb);

    INSERT INTO chatty.blocks (blocker_id, blocked_id) VALUES (v_user_1, v_user_2);

    SELECT EXISTS (
        SELECT 1 FROM chatty.blocks WHERE blocker_id = v_user_1 AND blocked_id = v_user_2
    ) INTO v_blocked;

    ASSERT v_blocked, 'Test 2 Failed: Block relationship was not created successfully.';
END $$;

-- Test 3: Cascading delete on user removal
DO $$
DECLARE
    v_user_1 UUID := gen_random_uuid();
    v_user_2 UUID := gen_random_uuid();
    v_follow_count INTEGER;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_user_1, 'del1@example.com', '{"username": "del1"}'::jsonb);
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_user_2, 'del2@example.com', '{"username": "del2"}'::jsonb);

    INSERT INTO chatty.follows (follower_id, following_id, status) VALUES (v_user_1, v_user_2, 'accepted');

    DELETE FROM auth.users WHERE id = v_user_1;

    SELECT COUNT(*) INTO v_follow_count FROM chatty.follows WHERE following_id = v_user_2;

    ASSERT v_follow_count = 0, 'Test 3 Failed: Follows did not cascade delete when follower was deleted.';
END $$;
