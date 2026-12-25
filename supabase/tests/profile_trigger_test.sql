-- ============================================================================
-- Test Suite: Profile Trigger and Synchronization Tests
-- ============================================================================

-- Test 1: Successful profile creation with metadata
DO $$
DECLARE
    v_user_id UUID := gen_random_uuid();
    v_profile_exists BOOLEAN;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data)
    VALUES (v_user_id, 'testuser@example.com', '{"username": "testuser", "display_name": "Test User"}'::jsonb);

    SELECT EXISTS (
        SELECT 1 FROM chatty.profiles
        WHERE id = v_user_id AND username = 'testuser' AND display_name = 'Test User'
    ) INTO v_profile_exists;

    ASSERT v_profile_exists, 'Test 1 Failed: Profile was not created successfully with metadata.';
END $$;

-- Test 2: Missing optional metadata
DO $$
DECLARE
    v_user_id UUID := gen_random_uuid();
    v_username TEXT;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data)
    VALUES (v_user_id, 'noname@example.com', '{}'::jsonb);

    SELECT username INTO v_username FROM chatty.profiles WHERE id = v_user_id;

    ASSERT v_username = 'noname', 'Test 2 Failed: Missing metadata did not fallback correctly to email prefix.';
END $$;

-- Test 3: Duplicate usernames (collision handling)
DO $$
DECLARE
    v_user_id_1 UUID := gen_random_uuid();
    v_user_id_2 UUID := gen_random_uuid();
    v_username_2 TEXT;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data)
    VALUES (v_user_id_1, 'alex@example.com', '{"username": "alex"}'::jsonb);

    INSERT INTO auth.users (id, email, raw_user_meta_data)
    VALUES (v_user_id_2, 'alex2@example.com', '{"username": "alex"}'::jsonb);

    SELECT username INTO v_username_2 FROM chatty.profiles WHERE id = v_user_id_2;

    ASSERT v_username_2 <> 'alex' AND v_username_2 LIKE 'alex%', 'Test 3 Failed: Username collision was not resolved uniquely.';
END $$;

-- Test 4: User deletion and cascading behavior (ON DELETE CASCADE)
DO $$
DECLARE
    v_user_id UUID := gen_random_uuid();
    v_profile_count INTEGER;
BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data)
    VALUES (v_user_id, 'todelete@example.com', '{"username": "todelete"}'::jsonb);

    -- Delete user from auth.users
    DELETE FROM auth.users WHERE id = v_user_id;

    SELECT COUNT(*) INTO v_profile_count FROM chatty.profiles WHERE id = v_user_id;

    ASSERT v_profile_count == 0, 'Test 4 Failed: Profile did not cascade delete when auth.users record was deleted.';
END $$;
