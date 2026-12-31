-- ============================================================================
-- Test Suite: Content preferences, feedback and recommendation RPCs (migration 22)
-- Runs in a transaction and rolls back. Verifies security, filtering, ranking,
-- diversity, pagination and mandatory moderation behavior.
-- ============================================================================

BEGIN;

SET LOCAL plpgsql.check_asserts = on;

-- Fixtures
INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    ('a2222222-2222-4222-8222-222222222201', 'rec-alice@example.com',
     '{"username": "rec_alice", "display_name": "Rec Alice"}'::jsonb),
    ('b2222222-2222-4222-8222-222222222202', 'rec-bob@example.com',
     '{"username": "rec_bob", "display_name": "Rec Bob"}'::jsonb),
    ('c2222222-2222-4222-8222-222222222203', 'rec-carol@example.com',
     '{"username": "rec_carol", "display_name": "Rec Carol"}'::jsonb),
    ('d2222222-2222-4222-8222-222222222204', 'rec-dave@example.com',
     '{"username": "rec_dave", "display_name": "Rec Dave"}'::jsonb);

UPDATE chatty.profiles SET is_private = TRUE
WHERE id = 'c2222222-2222-4222-8222-222222222203';

-- Post fixtures created by the backend.
INSERT INTO chatty.posts (author_id, content, created_at) VALUES
    ('b2222222-2222-4222-8222-222222222202',
     'Education guide: how to study effectively with a clear learning plan #education',
     NOW() - INTERVAL '1 hour'),
    ('b2222222-2222-4222-8222-222222222202',
     'Science explained: physics of space and the astronomy of stars #science',
     NOW() - INTERVAL '2 hours'),
    ('d2222222-2222-4222-8222-222222222204',
     'Gaming news: new video game release and esports match #gaming',
     NOW() - INTERVAL '1 hour'),
    ('c2222222-2222-4222-8222-222222222203',
     'Private account public post about education #education',
     NOW() - INTERVAL '30 minutes');

INSERT INTO chatty.posts (author_id, content, is_hidden, created_at) VALUES
    ('b2222222-2222-4222-8222-222222222202',
     'Hidden by moderation education post', TRUE, NOW() - INTERVAL '10 minutes');

INSERT INTO chatty.posts (author_id, content, created_at) VALUES
    ('b2222222-2222-4222-8222-222222222202',
     'Explicit spam test content porn click here now', NOW() - INTERVAL '5 minutes');

INSERT INTO chatty.pages (owner_id, name, username, category, is_private) VALUES
    ('b2222222-2222-4222-8222-222222222202', 'Science Learning Page', 'science_page', 'education', FALSE);

INSERT INTO chatty.communities (owner_id, slug, name, description, is_private) VALUES
    ('b2222222-2222-4222-8222-222222222202', 'learning_group', 'Learning Group', 'Education and science discussions', FALSE);

SELECT set_config('test.edu_post_id', id::text, true)
FROM chatty.posts WHERE content LIKE '%Education guide%' LIMIT 1;
SELECT set_config('test.private_post_id', id::text, true)
FROM chatty.posts WHERE content LIKE '%Private account public post%' LIMIT 1;

SET LOCAL ROLE authenticated;

-- ----------------------------------------------------------------------------
-- 1. Private tables are not directly accessible
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', 'a2222222-2222-4222-8222-222222222201', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a2222222-2222-4222-8222-222222222201", "role": "authenticated"}', true);

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    BEGIN
        SELECT count(*) INTO v_count FROM chatty.content_preferences;
        RAISE EXCEPTION 'Expected direct content_preferences select to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        SELECT count(*) INTO v_count FROM chatty.content_feedback;
        RAISE EXCEPTION 'Expected direct content_feedback select to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        INSERT INTO chatty.content_preferences (user_id)
        VALUES ('a2222222-2222-4222-8222-222222222201');
        RAISE EXCEPTION 'Expected direct content_preferences insert to be denied';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;
END $$;

-- ----------------------------------------------------------------------------
-- 2. Preference defaults, validation and ownership
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_prefs RECORD;
    v_bad BOOLEAN;
BEGIN
    SELECT * INTO v_prefs FROM chatty.get_my_content_preferences();
    ASSERT v_prefs.user_id = 'a2222222-2222-4222-8222-222222222201', 'Defaults return caller id';
    ASSERT v_prefs.filter_strength = 'medium', 'Default filter strength is medium';
    ASSERT v_prefs.show_explanations = TRUE, 'Explanations are on by default';

    SELECT * INTO v_prefs FROM chatty.update_content_preferences(
        '{"interests": ["education", "technology"], "filter_strength": "medium"}'::jsonb
    );
    ASSERT v_prefs.interests @> ARRAY['education', 'technology'], 'Interests are saved';

    BEGIN
        PERFORM chatty.update_content_preferences('{"interests": ["not_a_real_topic"]}'::jsonb);
        RAISE EXCEPTION 'Expected invalid interest to be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    BEGIN
        PERFORM chatty.update_content_preferences('{"filter_strength": "extreme"}'::jsonb);
        RAISE EXCEPTION 'Expected invalid filter strength to be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    BEGIN
        PERFORM chatty.update_content_preferences('{"prefer_educational": "yes"}'::jsonb);
        RAISE EXCEPTION 'Expected non-boolean toggle to be rejected';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    SELECT EXISTS (
        SELECT 1 FROM chatty.get_my_content_preferences() WHERE user_id <> auth.uid()
    ) INTO v_bad;
    ASSERT v_bad = FALSE, 'Preferences only return the caller row';
END $$;

-- Another user gets their own defaults, never Alice's preferences.
SELECT set_config('request.jwt.claim.sub', 'b2222222-2222-4222-8222-222222222202', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "b2222222-2222-4222-8222-222222222202", "role": "authenticated"}', true);
DO $$
DECLARE
    v_prefs RECORD;
BEGIN
    SELECT * INTO v_prefs FROM chatty.get_my_content_preferences();
    ASSERT v_prefs.user_id = 'b2222222-2222-4222-8222-222222222202', 'Bob reads his own preferences';
    ASSERT cardinality(v_prefs.interests) = 0, 'Alice preferences are not exposed to Bob';
END $$;

-- ----------------------------------------------------------------------------
-- 3. Interest ranking, new-user fallback and pagination
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', 'a2222222-2222-4222-8222-222222222201', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a2222222-2222-4222-8222-222222222201", "role": "authenticated"}', true);

DO $$
DECLARE
    v_first RECORD;
    v_second RECORD;
    v_count INTEGER;
BEGIN
    SELECT * INTO v_first FROM chatty.get_recommended_posts('home', 1, 0);
    ASSERT v_first.id IS NOT NULL, 'Interest-based recommendation should return a post';
    ASSERT v_first.content LIKE '%Education guide%', 'Interest match ranks education first';
    ASSERT v_first.recommendation_reason = 'Based on your interests', 'Reason explains interest match';

    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE content LIKE '%Hidden by moderation%';
    ASSERT v_count = 0, 'Moderation-hidden posts are never recommended';

    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE content LIKE '%Private account public post%';
    ASSERT v_count = 0, 'Private account posts are not recommended to non-followers';

    -- Pagination returns a different next item and no duplicate ids across pages.
    SELECT * INTO v_second FROM chatty.get_recommended_posts('home', 1, 1);
    ASSERT v_second.id IS NOT NULL AND v_second.id <> v_first.id, 'Offset pagination advances';

    SELECT count(*) INTO v_count FROM (
        SELECT id FROM chatty.get_recommended_posts('home', 2, 0)
        INTERSECT
        SELECT id FROM chatty.get_recommended_posts('home', 2, 2)
    ) d;
    ASSERT v_count = 0, 'Pagination pages do not overlap';

    -- Explore mode excludes followed sources (Alice follows nobody, so results exist).
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('explore', 20, 0);
    ASSERT v_count >= 1, 'Explore recommendations return discoverable content';

    -- Recommended Pages, Groups and Accounts are callable and scoped.
    SELECT count(*) INTO v_count FROM chatty.get_recommended_pages(5, 0);
    ASSERT v_count >= 1, 'Recommended Pages should include the public fixture page';
    SELECT count(*) INTO v_count FROM chatty.get_recommended_groups(5, 0);
    ASSERT v_count >= 1, 'Recommended Groups should include the public fixture group';
    SELECT count(*) INTO v_count FROM chatty.get_recommended_accounts(10, 0)
    WHERE id = auth.uid();
    ASSERT v_count = 0, 'Own account is never recommended';
    SELECT count(*) INTO v_count FROM chatty.get_recommended_accounts(10, 0)
    WHERE id = 'c2222222-2222-4222-8222-222222222203';
    ASSERT v_count = 0, 'Private accounts are not recommended';
END $$;

-- New user (Bob) with no preferences still gets sensible recommendations.
SELECT set_config('request.jwt.claim.sub', 'b2222222-2222-4222-8222-222222222202', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "b2222222-2222-4222-8222-222222222202", "role": "authenticated"}', true);
DO $$
DECLARE
    v_row RECORD;
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 10, 0)
    WHERE recommendation_reason IS NOT NULL AND recommendation_reason <> '';
    ASSERT v_count >= 1, 'New users receive explained recommendations';
END $$;

-- ----------------------------------------------------------------------------
-- 4. Feedback, hidden accounts/topics and undo
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', 'a2222222-2222-4222-8222-222222222201', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a2222222-2222-4222-8222-222222222201", "role": "authenticated"}', true);

DO $$
DECLARE
    v_post UUID := current_setting('test.edu_post_id')::UUID;
    v_private UUID := current_setting('test.private_post_id')::UUID;
    v_feedback UUID;
    v_count INTEGER;
BEGIN

    -- Unauthorized feedback on a non-viewable private post is denied.
    BEGIN
        PERFORM chatty.record_content_feedback(p_post_id => v_private, p_feedback => 'hide_post');
        RAISE EXCEPTION 'Expected feedback on invisible post to fail';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    BEGIN
        PERFORM chatty.record_content_feedback(p_post_id => v_post, p_feedback => 'invalid');
        RAISE EXCEPTION 'Expected invalid feedback type to fail';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    v_feedback := chatty.record_content_feedback(p_post_id => v_post, p_feedback => 'not_interested');
    ASSERT v_feedback IS NOT NULL, 'Feedback is stored';
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE id = v_post;
    ASSERT v_count = 0, 'Not interested feedback removes the post from recommendations';

    -- Undo restores the post.
    ASSERT chatty.delete_content_feedback(v_feedback) = TRUE, 'Own feedback can be undone';
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE id = v_post;
    ASSERT v_count = 1, 'Undo restores the post';

    -- Hide topic excludes matching topics.
    PERFORM chatty.record_content_feedback(p_post_id => v_post, p_feedback => 'hide_topic');
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE content LIKE '%Education guide%';
    ASSERT v_count = 0, 'Hidden topic removes matching posts';
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE content LIKE '%Science explained%';
    ASSERT v_count = 1, 'Other topics stay available after hiding one topic';

    SELECT count(*) INTO v_count FROM chatty.get_my_content_feedback(100)
    WHERE feedback = 'hide_topic' AND topic = 'education';
    ASSERT v_count = 1, 'Hidden topic appears in the management list';

    -- Hide account excludes all posts from that author.
    PERFORM chatty.record_content_feedback(
        p_author_id => 'b2222222-2222-4222-8222-222222222202',
        p_feedback => 'hide_author'
    );
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE author_id = 'b2222222-2222-4222-8222-222222222202';
    ASSERT v_count = 0, 'Hidden account posts are excluded';
END $$;

-- ----------------------------------------------------------------------------
-- 5. Personal content filtering never overrides moderation and is user-scoped
-- ----------------------------------------------------------------------------
DO $$
DECLARE
    v_count INTEGER;
BEGIN
    -- Turn filtering on for explicit/spam categories at medium strength.
    PERFORM chatty.update_content_preferences(
        '{"hidden_categories": ["explicit", "spam"], "filter_strength": "medium", "interests": []}'::jsonb
    );
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE content LIKE '%Explicit spam test content%';
    ASSERT v_count = 0, 'User filter reduces explicit/spam content';

    -- Reason text and candidate data still obey visibility after filter changes.
    SELECT count(*) INTO v_count FROM chatty.get_recommended_posts('home', 20, 0)
    WHERE content LIKE '%Hidden by moderation%';
    ASSERT v_count = 0, 'Moderation-hidden post remains excluded';

    -- User filtering must not delete the underlying shared post.
    SELECT count(*) INTO v_count FROM chatty.get_posts(p_limit => 100)
    WHERE content LIKE '%Explicit spam test content%';
    ASSERT v_count = 1, 'User filtering never deletes shared content';
END $$;

RESET ROLE;

ROLLBACK;
