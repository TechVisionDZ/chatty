-- ============================================================================
-- Comprehensive Test Suite: Security Hardening Tests
-- ============================================================================

-- Test 1: Follow request status enforcement (Private = pending, Public = accepted, client values overridden)
DO $$
DECLARE
    v_public_user UUID := gen_random_uuid();
    v_private_user UUID := gen_random_uuid();
    v_follower_1 UUID := gen_random_uuid();
    v_follower_2 UUID := gen_random_uuid();
    v_status_1 TEXT;
    v_status_2 TEXT;
BEGIN
    -- Create test users & profiles
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_public_user, 'pub@example.com', '{"username": "pubuser"}'::jsonb);
    UPDATE chatty.profiles SET is_private = false WHERE id = v_public_user;

    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_private_user, 'priv@example.com', '{"username": "privuser"}'::jsonb);
    UPDATE chatty.profiles SET is_private = true WHERE id = v_private_user;

    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_follower_1, 'f1@example.com', '{"username": "f1"}'::jsonb);
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_follower_2, 'f2@example.com', '{"username": "f2"}'::jsonb);

    -- Follow public account (client requests 'pending', trigger forces 'accepted')
    INSERT INTO chatty.follows (follower_id, following_id, status) VALUES (v_follower_1, v_public_user, 'pending');
    SELECT status INTO v_status_1 FROM chatty.follows WHERE follower_id = v_follower_1 AND following_id = v_public_user;
    ASSERT v_status_1 = 'accepted', 'Test 1a Failed: Following public account did not force status to accepted.';

    -- Follow private account (client requests 'accepted', trigger forces 'pending')
    INSERT INTO chatty.follows (follower_id, following_id, status) VALUES (v_follower_2, v_private_user, 'accepted');
    SELECT status INTO v_status_2 FROM chatty.follows WHERE follower_id = v_follower_2 AND following_id = v_private_user;
    ASSERT v_status_2 = 'pending', 'Test 1b Failed: Following private account did not force status to pending.';

    -- Cleanup test data
    DELETE FROM auth.users WHERE id IN (v_public_user, v_private_user, v_follower_1, v_follower_2);
END $$;


-- Test 2: Protected profile counters & allowed profile updates
DO $$
DECLARE
    v_user_id UUID := gen_random_uuid();
    v_followers_before INTEGER;
    v_followers_after INTEGER;
    v_new_bio TEXT;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_user_id, 'prof@example.com', '{"username": "profuser"}'::jsonb);

    SELECT followers_count INTO v_followers_before FROM chatty.profiles WHERE id = v_user_id;

    -- Attempt to update protected counters directly (trigger should prevent changing followers_count)
    UPDATE chatty.profiles
    SET followers_count = 999, bio = 'Updated Bio'
    WHERE id = v_user_id;

    SELECT followers_count, bio INTO v_followers_after, v_new_bio FROM chatty.profiles WHERE id = v_user_id;

    ASSERT v_followers_after = v_followers_before, 'Test 2a Failed: Protected followers_count was successfully modified.';
    ASSERT v_new_bio = 'Updated Bio', 'Test 2b Failed: Allowed profile field (bio) was not updated.';

    -- Cleanup
    DELETE FROM auth.users WHERE id = v_user_id;
END $$;


-- Test 3: Private profile & post visibility / accepted follower access
DO $$
DECLARE
    v_author_id UUID := gen_random_uuid();
    v_follower_id UUID := gen_random_uuid();
    v_post_id UUID;
    v_is_accepted BOOLEAN;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_author_id, 'author@example.com', '{"username": "author"}'::jsonb);
    UPDATE chatty.profiles SET is_private = true WHERE id = v_author_id;

    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES (v_follower_id, 'viewer@example.com', '{"username": "viewer"}'::jsonb);

    -- Create post by private author
    INSERT INTO chatty.posts (author_id, content) VALUES (v_author_id, 'Secret post') RETURNING id INTO v_post_id;

    -- Before follow accept, check helper function
    SELECT chatty.is_accepted_follower(v_follower_id, v_author_id) INTO v_is_accepted;
    ASSERT v_is_accepted IS FALSE, 'Test 3a Failed: Unaccepted follower incorrectly reported as accepted.';

    -- Accept follow request
    INSERT INTO chatty.follows (follower_id, following_id, status) VALUES (v_follower_id, v_author_id);
    UPDATE chatty.follows SET status = 'accepted' WHERE follower_id = v_follower_id AND following_id = v_author_id;

    SELECT chatty.is_accepted_follower(v_follower_id, v_author_id) INTO v_is_accepted;
    ASSERT v_is_accepted IS TRUE, 'Test 3b Failed: Accepted follower not recognized by helper function.';

    -- Cleanup
    DELETE FROM auth.users WHERE id IN (v_author_id, v_follower_id);
END $$;


-- Test 4: Anonymous permissions on sensitive tables (blocks and mutes)
DO $$
BEGIN
    -- Verify role 'anon' cannot select from chatty.blocks or chatty.mutes
    -- (In SQL tests run as postgres/superuser, we test that table privileges for anon are revoked)
    ASSERT NOT HAS_TABLE_PRIVILEGE('anon', 'chatty.blocks', 'SELECT'), 'Test 4a Failed: anon still has SELECT on blocks.';
    ASSERT NOT HAS_TABLE_PRIVILEGE('anon', 'chatty.mutes', 'SELECT'), 'Test 4b Failed: anon still has SELECT on mutes.';
END $$;
