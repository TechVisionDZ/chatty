-- ============================================================================
-- Post-000006 reconciliation assertions and fixture cleanup.
-- ============================================================================

DO $$
DECLARE
    v_followers INTEGER;
    v_following INTEGER;
    v_count INTEGER;
BEGIN
    SELECT followers_count, following_count INTO v_followers, v_following
    FROM chatty.profiles WHERE id = 'e0000000-0000-4000-8000-000000000001';
    ASSERT v_followers = 1 AND v_following = 1,
        'recon_a counters should be reconciled to 1/1 (pending request excluded)';

    SELECT followers_count, following_count INTO v_followers, v_following
    FROM chatty.profiles WHERE id = 'e0000000-0000-4000-8000-000000000002';
    ASSERT v_followers = 1 AND v_following = 1,
        'recon_b counters should be reconciled to 1/1 (pending request excluded)';

    SELECT followers_count, following_count INTO v_followers, v_following
    FROM chatty.profiles WHERE id = 'e0000000-0000-4000-8000-000000000003';
    ASSERT v_followers = 0 AND v_following = 0,
        'recon_c counters should be reconciled to 0/0 for pending requests only';

    SELECT count(*) INTO v_count FROM chatty.follows
    WHERE following_id = 'e0000000-0000-4000-8000-000000000003'
      AND status = 'pending';
    ASSERT v_count = 2, 'pending follow rows must survive reconciliation';
END $$;

DELETE FROM auth.users
WHERE id IN (
    'e0000000-0000-4000-8000-000000000001',
    'e0000000-0000-4000-8000-000000000002',
    'e0000000-0000-4000-8000-000000000003'
);

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    SELECT count(*) INTO v_count FROM chatty.follows
    WHERE follower_id IN (
        'e0000000-0000-4000-8000-000000000001',
        'e0000000-0000-4000-8000-000000000002',
        'e0000000-0000-4000-8000-000000000003'
    ) OR following_id IN (
        'e0000000-0000-4000-8000-000000000001',
        'e0000000-0000-4000-8000-000000000002',
        'e0000000-0000-4000-8000-000000000003'
    );
    ASSERT v_count = 0, 'reconciliation fixture follows should cascade-delete';
END $$;
