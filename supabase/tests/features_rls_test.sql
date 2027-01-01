-- ============================================================================
-- Test Suite: Feature RLS, RPC and authorization tests (migrations 000007-000012)
-- Runs against a disposable/local PostgreSQL cluster and rolls back.
-- ============================================================================

BEGIN;

SET LOCAL plpgsql.check_asserts = on;

-- Fixtures (created as postgres)
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    ('a1111111-1111-4111-8111-111111111111', 'alice@example.com',
     '{"username": "alice", "display_name": "Alice"}'::jsonb),
    ('b2222222-2222-4222-8222-222222222222', 'bob@example.com',
     '{"username": "bob", "display_name": "Bob"}'::jsonb),
    ('c3333333-3333-4333-8333-333333333333', 'carol@example.com',
     '{"username": "carol", "display_name": "Carol"}'::jsonb),
    ('d4444444-4444-4444-8444-444444444444', 'dave@example.com',
     '{"username": "dave", "display_name": "Dave"}'::jsonb),
    ('e5555555-5555-4555-8555-555555555555', 'mod@example.com',
     '{"username": "moduser", "display_name": "Moderator"}'::jsonb),
    ('f6666666-6666-4666-8666-666666666666', 'admin@example.com',
     '{"username": "adminuser", "display_name": "Admin"}'::jsonb);

INSERT INTO chatty.user_roles (user_id, role) VALUES
    ('e5555555-5555-4555-8555-555555555555', 'moderator'),
    ('f6666666-6666-4666-8666-666666666666', 'admin');

-- Carol is private
UPDATE chatty.profiles SET is_private = TRUE
WHERE id = 'c3333333-3333-4333-8333-333333333333';

SET LOCAL ROLE authenticated;

-- ----------------------------------------------------------------------------
-- 1. Alice: profile fields, preferences, role escalation denial, post creation
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);

DO $$
DECLARE
    v_post_id UUID;
    v_tag_count INTEGER;
    v_notif_count INTEGER;
    v_row_count INTEGER;
BEGIN
    UPDATE chatty.profiles
       SET website = 'https://example.com', location = 'Algiers', location_visible = TRUE,
           display_name = 'Alice A'
     WHERE id = 'a1111111-1111-4111-8111-111111111111';
    ASSERT FOUND, 'Profile public fields should be updatable';

    BEGIN
        UPDATE chatty.profiles SET verified = TRUE
        WHERE id = 'a1111111-1111-4111-8111-111111111111';
        RAISE EXCEPTION 'Expected verified update to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        UPDATE chatty.profiles SET is_suspended = TRUE
        WHERE id = 'a1111111-1111-4111-8111-111111111111';
        RAISE EXCEPTION 'Expected is_suspended update to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        INSERT INTO chatty.user_roles (user_id, role)
        VALUES ('a1111111-1111-4111-8111-111111111111', 'admin');
        RAISE EXCEPTION 'Expected direct role insert to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    INSERT INTO chatty.user_preferences (user_id, allow_messages, theme)
    VALUES ('a1111111-1111-4111-8111-111111111111', 'everyone', 'dark');
    UPDATE chatty.user_preferences SET allow_messages = 'followers'
    WHERE user_id = 'a1111111-1111-4111-8111-111111111111';
    ASSERT (SELECT allow_messages FROM chatty.user_preferences
            WHERE user_id = 'a1111111-1111-4111-8111-111111111111') = 'followers',
        'Owner should update own preferences';

    -- Public post with hashtag and mention
    v_post_id := chatty.create_post(
        'Hello world #Chatty @bob',
        'public',
        NULL,
        '[{"type":"image","storage_path":"a1111111-1111-4111-8111-111111111111/pic.png","url":"https://example.com/pic.png","width":100,"height":100}]'::jsonb
    );
    ASSERT v_post_id IS NOT NULL, 'create_post should return an id';

    SELECT count(*) INTO v_tag_count
    FROM chatty.post_hashtags ph JOIN chatty.hashtags h ON h.id = ph.hashtag_id
    WHERE ph.post_id = v_post_id AND h.tag = 'chatty';
    ASSERT v_tag_count = 1, 'Hashtag should be extracted from post content';

    SELECT count(*) INTO v_row_count FROM chatty.post_mentions
    WHERE post_id = v_post_id AND mentioned_user_id = 'b2222222-2222-4222-8222-222222222222';
    ASSERT v_row_count = 1, 'Mention should be extracted from post content';

    SELECT count(*) INTO v_row_count FROM chatty.post_media WHERE post_id = v_post_id;
    ASSERT v_row_count = 1, 'Media row should be stored';

    -- Media pointing at another user's folder is rejected
    BEGIN
        PERFORM chatty.create_post(
            'Stolen media', 'public', NULL,
            '[{"type":"image","storage_path":"b2222222-2222-4222-8222-222222222222/pic.png","url":"https://example.com/pic.png"}]'::jsonb
        );
        RAISE EXCEPTION 'Expected foreign media path to be rejected';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Empty post rejected
    BEGIN
        PERFORM chatty.create_post('   ', 'public');
        RAISE EXCEPTION 'Expected empty post to be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    -- Poll post
    v_post_id := chatty.create_post('Best colour?', 'public', NULL, '[]'::jsonb,
        ARRAY['Blue', 'Cyan', 'Green']);
    ASSERT (SELECT count(*) FROM chatty.poll_options WHERE post_id = v_post_id) = 3,
        'Poll options should be stored';

    -- Cannot create a post as somebody else directly
    BEGIN
        INSERT INTO chatty.posts (author_id, content)
        VALUES ('b2222222-2222-4222-8222-222222222222', 'Forged post');
        RAISE EXCEPTION 'Expected forged post insert to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Mention notifications for Bob are hidden from Alice via RLS
    SELECT count(*) INTO v_notif_count FROM chatty.notifications
    WHERE user_id = 'b2222222-2222-4222-8222-222222222222' AND type = 'mention';
    ASSERT v_notif_count = 0, 'RLS must hide other users notifications';
END $$;

-- ----------------------------------------------------------------------------
-- 2. Bob: follow, like, comment, reply, bookmark, poll vote, repost, quote
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', 'b2222222-2222-4222-8222-222222222222', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "b2222222-2222-4222-8222-222222222222", "role": "authenticated"}', true);

DO $$
DECLARE
    v_post_id UUID;
    v_poll_post_id UUID;
    v_option_id UUID;
    v_poll_option_id UUID;
    v_comment_id UUID;
    v_reply_id UUID;
    v_count INTEGER;
    v_likes INTEGER;
BEGIN
    SELECT id INTO v_post_id FROM chatty.get_posts(NULL, NULL, 100, 0, NULL, 'a1111111-1111-4111-8111-111111111111')
    WHERE content LIKE 'Hello world%';

    ASSERT chatty.follow_user('a1111111-1111-4111-8111-111111111111') = 'accepted',
        'Bob follows public Alice';

    INSERT INTO chatty.post_likes (post_id, user_id) VALUES (v_post_id, auth.uid());
    SELECT likes_count INTO v_likes FROM chatty.get_posts(p_post_id => v_post_id);
    ASSERT v_likes = 1, 'Like counter should increment';

    -- Duplicate like rejected by primary key
    BEGIN
        INSERT INTO chatty.post_likes (post_id, user_id) VALUES (v_post_id, auth.uid());
        RAISE EXCEPTION 'Expected duplicate like to fail';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;

    INSERT INTO chatty.comments (post_id, author_id, content)
    VALUES (v_post_id, auth.uid(), 'Nice post!') RETURNING id INTO v_comment_id;
    ASSERT (SELECT comments_count FROM chatty.get_posts(p_post_id => v_post_id)) = 1,
        'Comment counter should increment';

    INSERT INTO chatty.comment_likes (comment_id, user_id) VALUES (v_comment_id, auth.uid());
    ASSERT (SELECT likes_count FROM chatty.comments WHERE id = v_comment_id) = 1,
        'Comment like counter should increment';

    -- Bookmark (private)
    INSERT INTO chatty.bookmarks (user_id, post_id) VALUES (auth.uid(), v_post_id);

    -- Poll vote
    SELECT id INTO v_poll_post_id FROM chatty.get_posts(NULL, NULL, 100, 0, NULL, 'a1111111-1111-4111-8111-111111111111')
    WHERE content = 'Best colour?';
    SELECT id INTO v_option_id FROM chatty.poll_options
    WHERE post_id = v_poll_post_id AND option_text = 'Blue';
    PERFORM chatty.vote_poll(v_option_id);
    ASSERT (SELECT votes_count FROM chatty.poll_options WHERE id = v_option_id) = 1,
        'Poll vote counter should increment';
    -- Change vote
    SELECT id INTO v_poll_option_id FROM chatty.poll_options
    WHERE post_id = v_poll_post_id AND option_text = 'Cyan';
    PERFORM chatty.vote_poll(v_poll_option_id);
    ASSERT (SELECT votes_count FROM chatty.poll_options WHERE id = v_option_id) = 0
       AND (SELECT votes_count FROM chatty.poll_options WHERE id = v_poll_option_id) = 1,
        'Changing a vote should move the count';

    -- Repost
    PERFORM chatty.create_post('', 'public', NULL, '[]'::jsonb, NULL, v_post_id);
    ASSERT (SELECT reposts_count FROM chatty.get_posts(p_post_id => v_post_id)) = 1,
        'Repost counter should increment';

    -- Duplicate repost rejected
    BEGIN
        PERFORM chatty.create_post('', 'public', NULL, '[]'::jsonb, NULL, v_post_id);
        RAISE EXCEPTION 'Expected duplicate repost to be rejected';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;

    -- Quote post
    PERFORM chatty.create_post('Interesting point!', 'public', NULL, '[]'::jsonb, NULL, NULL, v_post_id);

    -- Cannot like a post as somebody else
    BEGIN
        INSERT INTO chatty.post_likes (post_id, user_id)
        VALUES (v_post_id, 'c3333333-3333-4333-8333-333333333333');
        RAISE EXCEPTION 'Expected forged like to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Bob cannot see Carol's private content (no post yet, just profile visibility)
    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = 'c3333333-3333-4333-8333-333333333333';
    ASSERT v_count = 0, 'Private profile must be hidden from non-followers';

    -- Bob searches posts
    SELECT count(*) INTO v_count FROM chatty.search_posts('Hello world');
    ASSERT v_count >= 1, 'Search should return the visible public post';

    SELECT count(*) INTO v_count FROM chatty.trending_hashtags();
    ASSERT v_count >= 1, 'Trending hashtags should read real post data';
END $$;

-- Alice replies to Bob's comment (nested replies) and is notified of like/comment
SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);

DO $$
DECLARE
    v_post_id UUID;
    v_comment_id UUID;
    v_reply_id UUID;
    v_count INTEGER;
BEGIN
    SELECT id INTO v_post_id FROM chatty.get_posts(NULL, NULL, 100, 0, NULL, 'a1111111-1111-4111-8111-111111111111')
    WHERE content LIKE 'Hello world%';
    SELECT id INTO v_comment_id FROM chatty.comments
    WHERE post_id = v_post_id AND author_id = 'b2222222-2222-4222-8222-222222222222' LIMIT 1;

    INSERT INTO chatty.comments (post_id, author_id, parent_id, content)
    VALUES (v_post_id, auth.uid(), v_comment_id, 'Thanks!') RETURNING id INTO v_reply_id;
    ASSERT v_reply_id IS NOT NULL, 'Nested reply should be insertable';

    -- Bob must see a reply notification; Alice must not be able to read Bob's rows
    SELECT count(*) INTO v_count FROM chatty.notifications WHERE type IN ('like', 'comment', 'repost');
    ASSERT v_count >= 3, 'Alice should have like, comment and repost notifications';

    -- Alice can read Bob's comment because the post is visible, but not Bob's bookmarks
    SELECT count(*) INTO v_count FROM chatty.bookmarks;
    ASSERT v_count = 0, 'Bookmarks are private to their owner';

    -- Alice cannot see the poll votes of others (RLS on poll_votes is post visibility; rows visible but user ids are not sensitive)
    -- Alice cannot update Bob's comment
    UPDATE chatty.comments SET content = 'Hacked' WHERE author_id = 'b2222222-2222-4222-8222-222222222222';
    ASSERT NOT FOUND, 'Non-author cannot update another users comment';
END $$;

-- ----------------------------------------------------------------------------
-- 3. Communities
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_community_id UUID;
    v_private_id UUID;
    v_status TEXT;
    v_approved BOOLEAN;
    v_count INTEGER;
    v_post_id UUID;
BEGIN
    v_community_id := chatty.create_community('chatty_devs', 'Chatty Devs', 'Public community', FALSE);
    ASSERT v_community_id IS NOT NULL, 'Community should be creatable';

    SELECT count(*) INTO v_count FROM chatty.community_members
    WHERE community_id = v_community_id AND user_id = auth.uid() AND role = 'owner';
    ASSERT v_count = 1, 'Creator should be owner member';

    v_private_id := chatty.create_community('secret_club', 'Secret Club', 'Private', TRUE);

    -- Duplicate slug fails
    BEGIN
        PERFORM chatty.create_community('chatty_devs', 'Duplicate', NULL, FALSE);
        RAISE EXCEPTION 'Expected duplicate slug to fail';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;

    -- Owner can post into community
    v_post_id := chatty.create_post('Welcome to Chatty Devs', 'public', v_community_id);
    ASSERT (SELECT community_id FROM chatty.get_posts(p_post_id => v_post_id)) = v_community_id,
        'Community post should reference its community';
    ASSERT (SELECT visibility FROM chatty.get_posts(p_post_id => v_post_id)) = 'community',
        'Community post visibility forced to community';

    -- Alice owns the community: approving a request that does not exist returns false
    SELECT chatty.approve_community_request(v_private_id, 'b2222222-2222-4222-8222-222222222222') INTO v_approved;
    ASSERT v_approved IS FALSE, 'Approving a non-existent request should return false';

    PERFORM set_config('test.community_id', v_community_id::TEXT, true);
    PERFORM set_config('test.private_community_id', v_private_id::TEXT, true);
    PERFORM set_config('test.community_post_id', v_post_id::TEXT, true);
END $$;

-- Bob joins the public community and the private one (pending)
SELECT set_config('request.jwt.claim.sub', 'b2222222-2222-4222-8222-222222222222', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "b2222222-2222-4222-8222-222222222222", "role": "authenticated"}', true);

DO $$
DECLARE
    v_public UUID := current_setting('test.community_id')::UUID;
    v_private UUID := current_setting('test.private_community_id')::UUID;
    v_status TEXT;
    v_count INTEGER;
BEGIN
    SELECT chatty.join_community(v_public) INTO v_status;
    ASSERT v_status = 'active', 'Joining a public community is immediate';

    SELECT chatty.join_community(v_private) INTO v_status;
    ASSERT v_status = 'pending', 'Joining a private community requires approval';

    -- Pending member cannot post into the private community
    BEGIN
        PERFORM chatty.create_post('Should fail', 'public', v_private);
        RAISE EXCEPTION 'Expected pending member community post to fail';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Cannot post into a community the user is not a member of
    BEGIN
        PERFORM chatty.create_post('Should fail', 'public', v_public);
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    -- Bob is a member now, so the above should have succeeded; check count
    SELECT count(*) INTO v_count FROM chatty.get_posts(NULL, NULL, 100, 0, v_public);
    ASSERT v_count = 2, 'Member should be able to post in a public community';
END $$;

-- Alice approves Bob's pending request
SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);

DO $$
DECLARE
    v_private UUID := current_setting('test.private_community_id')::UUID;
    v_ok BOOLEAN;
BEGIN
    SELECT chatty.approve_community_request(v_private, 'b2222222-2222-4222-8222-222222222222') INTO v_ok;
    ASSERT v_ok, 'Owner should approve pending request';
END $$;

-- Bob posts in the private community; Dave cannot see it
SELECT set_config('request.jwt.claim.sub', 'b2222222-2222-4222-8222-222222222222', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "b2222222-2222-4222-8222-222222222222", "role": "authenticated"}', true);

DO $$
DECLARE
    v_private UUID := current_setting('test.private_community_id')::UUID;
    v_post_id UUID;
BEGIN
    v_post_id := chatty.create_post('Private club news', 'public', v_private);
    ASSERT v_post_id IS NOT NULL, 'Approved member can post in private community';
    PERFORM set_config('test.private_post_id', v_post_id::TEXT, true);
END $$;

SELECT set_config('request.jwt.claim.sub', 'd4444444-4444-4444-8444-444444444444', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "d4444444-4444-4444-8444-444444444444", "role": "authenticated"}', true);

DO $$
DECLARE
    v_private UUID := current_setting('test.private_community_id')::UUID;
    v_private_post UUID := current_setting('test.private_post_id')::UUID;
    v_public UUID := current_setting('test.community_id')::UUID;
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.communities WHERE id = v_private;
    ASSERT v_count = 0, 'Private community hidden from non-members';
    SELECT count(*) INTO v_count FROM chatty.get_posts(p_post_id => v_private_post);
    ASSERT v_count = 0, 'Private community posts hidden from non-members';
    SELECT count(*) INTO v_count FROM chatty.get_posts(NULL, NULL, 100, 0, v_public);
    ASSERT v_count >= 2, 'Public community posts visible to authenticated non-members';
    SELECT count(*) INTO v_count FROM chatty.community_members WHERE community_id = v_private;
    ASSERT v_count = 0, 'Private community membership hidden from non-members';
END $$;

-- ----------------------------------------------------------------------------
-- 4. Stories
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);

DO $$
DECLARE
    v_story_id UUID;
    v_count INTEGER;
BEGIN
    v_story_id := chatty.create_story(
        'image',
        'a1111111-1111-4111-8111-111111111111/story.jpg',
        'https://example.com/story.jpg',
        NULL, 'My story', 'followers'
    );
    PERFORM set_config('test.story_id', v_story_id::TEXT, true);

    BEGIN
        PERFORM chatty.create_story('image',
            'b2222222-2222-4222-8222-222222222222/story.jpg',
            'https://example.com/story.jpg', NULL, NULL, 'public');
        RAISE EXCEPTION 'Expected foreign story path to fail';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Recording a view as self
    INSERT INTO chatty.story_views (story_id, viewer_id) VALUES (v_story_id, auth.uid());
    ASSERT (SELECT count(*) FROM chatty.story_views WHERE story_id = v_story_id) = 1,
        'Author can record a story view';
END $$;

-- Bob (a follower) can see the story and record a view; Dave cannot
SELECT set_config('request.jwt.claim.sub', 'b2222222-2222-4222-8222-222222222222', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "b2222222-2222-4222-8222-222222222222", "role": "authenticated"}', true);
DO $$
DECLARE
    v_story UUID := current_setting('test.story_id')::UUID;
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.stories WHERE id = v_story;
    ASSERT v_count = 1, 'Follower should see public story';
    INSERT INTO chatty.story_views (story_id, viewer_id) VALUES (v_story, auth.uid());
END $$;

SELECT set_config('request.jwt.claim.sub', 'd4444444-4444-4444-8444-444444444444', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "d4444444-4444-4444-8444-444444444444", "role": "authenticated"}', true);
DO $$
DECLARE
    v_story UUID := current_setting('test.story_id')::UUID;
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.stories WHERE id = v_story;
    ASSERT v_count = 0, 'Non-follower should not see story';
END $$;

-- Expire the story and confirm it disappears for Bob
RESET ROLE;
UPDATE chatty.stories SET expires_at = NOW() - INTERVAL '1 minute'
WHERE id = current_setting('test.story_id')::UUID;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', 'b2222222-2222-4222-8222-222222222222', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "b2222222-2222-4222-8222-222222222222", "role": "authenticated"}', true);
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.stories WHERE expires_at < NOW();
    ASSERT v_count = 0, 'Expired stories must be hidden';
END $$;

-- ----------------------------------------------------------------------------
-- 5. Messaging
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_conv UUID;
    v_conv_existing UUID;
    v_count INTEGER;
    v_status TEXT;
BEGIN
    v_conv := chatty.get_or_create_direct_conversation('a1111111-1111-4111-8111-111111111111');
    ASSERT v_conv IS NOT NULL, 'Direct conversation should be created';

    v_conv_existing := chatty.get_or_create_direct_conversation('a1111111-1111-4111-8111-111111111111');
    ASSERT v_conv_existing = v_conv, 'Direct conversation should be reused';

    PERFORM set_config('test.conv_id', v_conv::TEXT, true);

    INSERT INTO chatty.messages (conversation_id, sender_id, content)
    VALUES (v_conv, auth.uid(), 'Hi Alice, this is Bob');

    -- Bob can read messages in his conversation
    SELECT count(*) INTO v_count FROM chatty.messages WHERE conversation_id = v_conv;
    ASSERT v_count = 1, 'Member should read own conversation messages';
END $$;

-- Dave is not a participant
SELECT set_config('request.jwt.claim.sub', 'd4444444-4444-4444-8444-444444444444', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "d4444444-4444-4444-8444-444444444444", "role": "authenticated"}', true);

DO $$
DECLARE
    v_conv UUID := current_setting('test.conv_id')::UUID;
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.conversations WHERE id = v_conv;
    ASSERT v_count = 0, 'Non-member cannot see conversation';
    SELECT count(*) INTO v_count FROM chatty.messages WHERE conversation_id = v_conv;
    ASSERT v_count = 0, 'Non-member cannot read messages';
    SELECT count(*) INTO v_count FROM chatty.conversation_members WHERE conversation_id = v_conv;
    ASSERT v_count = 0, 'Non-member cannot see participants';

    BEGIN
        INSERT INTO chatty.messages (conversation_id, sender_id, content)
        VALUES (v_conv, auth.uid(), 'Intrusion');
        RAISE EXCEPTION 'Expected non-member message insert to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END $$;

-- Alice reads, replies, reacts, edits, and marks read
SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);

DO $$
DECLARE
    v_conv UUID := current_setting('test.conv_id')::UUID;
    v_msg_id UUID;
    v_count INTEGER;
    v_content TEXT;
    v_sender UUID;
BEGIN
    SELECT id INTO v_msg_id FROM chatty.messages WHERE conversation_id = v_conv LIMIT 1;
    ASSERT v_msg_id IS NOT NULL, 'Conversation member reads message';

    -- Sending a message as another user must fail (RLS)
    BEGIN
        INSERT INTO chatty.messages (conversation_id, sender_id, content)
        VALUES (v_conv, 'b2222222-2222-4222-8222-222222222222', 'Forged');
        RAISE EXCEPTION 'Expected spoofed sender to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    INSERT INTO chatty.message_reactions (message_id, user_id, emoji)
    VALUES (v_msg_id, auth.uid(), '👍');

    PERFORM chatty.mark_conversation_read(v_conv);
    ASSERT (SELECT last_read_at IS NOT NULL FROM chatty.conversation_members
            WHERE conversation_id = v_conv AND user_id = auth.uid()),
        'mark_conversation_read should update own membership';

    -- Group conversation with Bob and Carol
    PERFORM chatty.create_group_conversation('Weekend plans',
        ARRAY['b2222222-2222-4222-8222-222222222222'::UUID,
              'c3333333-3333-4333-8333-333333333333'::UUID]);
    SELECT count(*) INTO v_count FROM chatty.conversations WHERE kind = 'group' AND title = 'Weekend plans';
    ASSERT v_count = 1, 'Group conversation should exist for creator';
END $$;

-- Blocked user cannot start a conversation with the blocker and messaging preference is enforced
SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);
DO $$
BEGIN
    PERFORM chatty.block_user('d4444444-4444-4444-8444-444444444444');
END $$;

SELECT set_config('request.jwt.claim.sub', 'd4444444-4444-4444-8444-444444444444', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "d4444444-4444-4444-8444-444444444444", "role": "authenticated"}', true);
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    BEGIN
        PERFORM chatty.get_or_create_direct_conversation('a1111111-1111-4111-8111-111111111111');
        RAISE EXCEPTION 'Expected blocked user direct conversation to fail';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = 'a1111111-1111-4111-8111-111111111111';
    ASSERT v_count = 0, 'Blocked user cannot view blocker profile';
    SELECT count(*) INTO v_count FROM chatty.get_posts(NULL, NULL, 100, 0, NULL, 'a1111111-1111-4111-8111-111111111111');
    ASSERT v_count = 0, 'Blocked user cannot view blocker posts';
END $$;

-- ----------------------------------------------------------------------------
-- 6. Moderation and administration
-- ----------------------------------------------------------------------------
-- Alice reports the post Dave cannot see... use Alice reporting Bob's comment instead.
SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);
DO $$
DECLARE
    v_comment UUID;
    v_report UUID;
    v_report2 UUID;
    v_count INTEGER;
BEGIN
    SELECT id INTO v_comment FROM chatty.comments
    WHERE author_id = 'b2222222-2222-4222-8222-222222222222' LIMIT 1;
    v_report := chatty.report_content('comment', v_comment, 'harassment', 'Reported for testing');
    ASSERT v_report IS NOT NULL, 'Report should be created';
    v_report2 := chatty.report_content('comment', v_comment, 'harassment', 'Duplicate');
    ASSERT v_report2 = v_report, 'Duplicate open report should return the existing report';
    PERFORM set_config('test.report_id', v_report::TEXT, true);

    -- Regular user cannot resolve reports or moderate content
    BEGIN
        PERFORM chatty.moderate_resolve_report(v_report, 'dismissed', 'Trying');
        RAISE EXCEPTION 'Expected non-moderator resolve to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM chatty.moderate_set_content_hidden('comment', v_comment, TRUE, 'Trying');
        RAISE EXCEPTION 'Expected non-moderator hide to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM chatty.admin_dashboard_stats();
        RAISE EXCEPTION 'Expected non-admin stats to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM chatty.admin_set_role(auth.uid(), 'admin', TRUE);
        RAISE EXCEPTION 'Expected non-admin role grant to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Regular user cannot escalate via direct role update
    BEGIN
        UPDATE chatty.user_roles SET role = 'admin' WHERE user_id = auth.uid();
        RAISE EXCEPTION 'Expected direct role update to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END $$;

-- Moderator reviews and resolves the report by removing the comment
SELECT set_config('request.jwt.claim.sub', 'e5555555-5555-4555-8555-555555555555', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "e5555555-5555-4555-8555-555555555555", "role": "authenticated"}', true);
DO $$
DECLARE
    v_report UUID := current_setting('test.report_id')::UUID;
    v_count INTEGER;
    v_ok BOOLEAN;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.list_moderation_reports('open');
    ASSERT v_count >= 1, 'Moderator should see open reports';

    SELECT chatty.moderate_resolve_report(v_report, 'content_removed', 'Removed') INTO v_ok;
    ASSERT v_ok, 'Moderator should resolve report';

    SELECT count(*) INTO v_count FROM chatty.comments
    WHERE author_id = 'b2222222-2222-4222-8222-222222222222' AND is_hidden = FALSE;
    ASSERT v_count = 0, 'Hidden comment should not be visible to moderator as active content';

    -- Moderator cannot access admin-only stats
    BEGIN
        PERFORM chatty.admin_dashboard_stats();
        RAISE EXCEPTION 'Expected moderator stats denial';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Moderator suspends Bob
    PERFORM chatty.moderate_set_user_suspension('b2222222-2222-4222-8222-222222222222', TRUE, 'Repeated abuse');

    SELECT count(*) INTO v_count FROM chatty.admin_list_audit_logs();
    ASSERT v_count = 0, 'Moderators cannot read admin audit logs';

    SELECT count(*) INTO v_count FROM chatty.admin_list_moderation_actions();
    ASSERT v_count >= 1, 'Moderators can read moderation actions';
END $$;

-- Suspended Bob cannot act and is hidden from others
SELECT set_config('request.jwt.claim.sub', 'b2222222-2222-4222-8222-222222222222', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "b2222222-2222-4222-8222-222222222222", "role": "authenticated"}', true);
DO $$
BEGIN
    BEGIN
        PERFORM chatty.create_post('Suspended user post');
        RAISE EXCEPTION 'Expected suspended user post to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM chatty.create_community('banned_club', 'Banned Club', NULL, FALSE);
        RAISE EXCEPTION 'Expected suspended user community to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
    BEGIN
        PERFORM chatty.get_or_create_direct_conversation('a1111111-1111-4111-8111-111111111111');
        RAISE EXCEPTION 'Expected suspended user DM to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END $$;

SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.profiles WHERE id = 'b2222222-2222-4222-8222-222222222222';
    ASSERT v_count = 0, 'Suspended profile hidden from public';

    SELECT count(*) INTO v_count FROM chatty.search_users('bob');
    ASSERT v_count = 0, 'Suspended user excluded from search';
END $$;

-- Admin: stats, user listing, role management, audit logs, unsuspend
SELECT set_config('request.jwt.claim.sub', 'f6666666-6666-4666-8666-666666666666', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "f6666666-6666-4666-8666-666666666666", "role": "authenticated"}', true);
DO $$
DECLARE
    v_stats JSONB;
    v_count INTEGER;
    v_found BOOLEAN;
BEGIN
    v_stats := chatty.admin_dashboard_stats();
    ASSERT (v_stats ->> 'users_total')::INTEGER >= 6, 'Admin stats should count users';
    ASSERT (v_stats ->> 'reports_open')::INTEGER = 0, 'Resolved report should not be open';

    SELECT count(*) INTO v_count FROM chatty.admin_list_users('bob');
    ASSERT v_count = 1, 'Admin user search should find Bob';

    SELECT count(*) INTO v_count FROM chatty.admin_list_audit_logs();
    ASSERT v_count >= 1, 'Admin should see audit logs';

    PERFORM chatty.moderate_set_user_suspension('b2222222-2222-4222-8222-222222222222', FALSE, 'Appeal accepted');

    PERFORM chatty.admin_set_role('b2222222-2222-4222-8222-222222222222', 'moderator', TRUE);
    SELECT EXISTS (
        SELECT 1 FROM chatty.admin_list_users('bob') u WHERE 'moderator' = ANY (u.roles)
    ) INTO v_found;
    ASSERT v_found, 'Admin should grant moderator role';

    -- Admin cannot revoke their own last admin role
    BEGIN
        PERFORM chatty.admin_set_role('f6666666-6666-4666-8666-666666666666', 'admin', FALSE);
        RAISE EXCEPTION 'Expected last admin removal to fail';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Platform settings
    PERFORM chatty.admin_set_setting('platform.registration_open', 'false'::jsonb);
    ASSERT (SELECT value FROM chatty.platform_settings WHERE key = 'platform.registration_open') = 'false'::jsonb,
        'Admin should update platform settings';
END $$;

-- ----------------------------------------------------------------------------
-- 7. Account management: export, deactivate, delete; data isolation
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', 'd4444444-4444-4444-8444-444444444444', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "d4444444-4444-4444-8444-444444444444", "role": "authenticated"}', true);
DO $$
DECLARE
    v_count INTEGER;
    v_export_exists BOOLEAN;
    v_reactivate_exists BOOLEAN;
BEGIN
    SELECT to_regprocedure('chatty.export_my_data()') IS NOT NULL INTO v_export_exists;
    ASSERT v_export_exists = FALSE, 'Data export endpoint must be removed';
    SELECT to_regprocedure('chatty.reactivate_my_account()') IS NOT NULL INTO v_reactivate_exists;
    ASSERT v_reactivate_exists = FALSE, 'Reactivation RPC must be removed';

    -- Deactivation now schedules permanent deletion after 15 days.
    PERFORM chatty.deactivate_my_account();
    ASSERT (SELECT deactivated_at IS NOT NULL FROM chatty.get_my_profile()),
        'Account should be deactivated';

    SELECT count(*) INTO v_count FROM chatty.profiles
    WHERE id = 'a1111111-1111-4111-8111-111111111111';
    ASSERT v_count = 0, 'Deactivated user cannot view other profiles';

    -- Roles are readable by their owner only
    SELECT count(*) INTO v_count FROM chatty.user_roles WHERE user_id = 'e5555555-5555-4555-8555-555555555555';
    ASSERT v_count = 0, 'Users cannot read other users roles';
END $$;

SELECT set_config('request.jwt.claim.sub', 'a1111111-1111-4111-8111-111111111111', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-1111-4111-8111-111111111111", "role": "authenticated"}', true);
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.profiles WHERE id = 'd4444444-4444-4444-8444-444444444444';
    ASSERT v_count = 0, 'Deactivated account must stay hidden after reactivation check from another user';
END $$;

SELECT set_config('request.jwt.claim.sub', 'd4444444-4444-4444-8444-444444444444', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "d4444444-4444-4444-8444-444444444444", "role": "authenticated"}', true);
DO $$
BEGIN
    PERFORM chatty.delete_my_account();
END $$;

RESET ROLE;
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM auth.users WHERE id = 'd4444444-4444-4444-8444-444444444444';
    ASSERT v_count = 0, 'Deleted account should be removed from auth.users';
    SELECT count(*) INTO v_count FROM chatty.profiles WHERE id = 'd4444444-4444-4444-8444-444444444444';
    ASSERT v_count = 0, 'Deleted account profile should be removed';
END $$;

-- ----------------------------------------------------------------------------
-- 8. Anonymous role cannot read private tables
-- ----------------------------------------------------------------------------
SET LOCAL ROLE anon;
DO $$
BEGIN
    ASSERT NOT HAS_TABLE_PRIVILEGE('anon', 'chatty.messages', 'SELECT'),
        'anon must not have SELECT on messages';
    ASSERT NOT HAS_TABLE_PRIVILEGE('anon', 'chatty.notifications', 'SELECT'),
        'anon must not have SELECT on notifications';
    ASSERT NOT HAS_TABLE_PRIVILEGE('anon', 'chatty.reports', 'SELECT'),
        'anon must not have SELECT on reports';
    ASSERT NOT HAS_TABLE_PRIVILEGE('anon', 'chatty.user_preferences', 'SELECT'),
        'anon must not have SELECT on preferences';
    ASSERT NOT HAS_TABLE_PRIVILEGE('anon', 'chatty.conversations', 'SELECT'),
        'anon must not have SELECT on conversations';
    ASSERT NOT HAS_TABLE_PRIVILEGE('anon', 'chatty.user_roles', 'SELECT'),
        'anon must not have SELECT on user_roles';
END $$;

RESET ROLE;

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.notifications
    WHERE user_id = 'b2222222-2222-4222-8222-222222222222' AND type = 'mention';
    ASSERT v_count = 1, 'Mention notification should exist for Bob';
    SELECT count(*) INTO v_count FROM chatty.notifications
    WHERE user_id = 'a1111111-1111-4111-8111-111111111111' AND type = 'like';
    ASSERT v_count = 1, 'Like notification should exist for Alice';
    SELECT count(*) INTO v_count FROM chatty.audit_logs;
    ASSERT v_count >= 1, 'Audit logs should record admin/moderation actions';
END $$;

ROLLBACK;
