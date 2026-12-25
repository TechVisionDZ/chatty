-- ============================================================================
-- Pre-000006 populated-database fixture.
-- Run after migrations 000001-000005 and before 000006 on a disposable DB.
-- Counters start deliberately stale; 000006 must reconcile them from follows.
-- ============================================================================

INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    ('e0000000-0000-4000-8000-000000000001', 'recon_a@example.com',
     '{"username": "recon_a", "display_name": "Recon A"}'::jsonb),
    ('e0000000-0000-4000-8000-000000000002', 'recon_b@example.com',
     '{"username": "recon_b", "display_name": "Recon B"}'::jsonb),
    ('e0000000-0000-4000-8000-000000000003', 'recon_c@example.com',
     '{"username": "recon_c", "display_name": "Recon C"}'::jsonb);

-- recon_c is private; follows targeting it are forced to pending by 000005.
UPDATE chatty.profiles SET is_private = TRUE
WHERE id = 'e0000000-0000-4000-8000-000000000003';

-- Stale values written as trusted service_role before 000006 runs.
SET ROLE service_role;
UPDATE chatty.profiles
   SET followers_count = 77,
       following_count = 88
 WHERE id IN (
     'e0000000-0000-4000-8000-000000000001',
     'e0000000-0000-4000-8000-000000000002',
     'e0000000-0000-4000-8000-000000000003'
 );
RESET ROLE;

-- Two accepted reciprocal public follows and two pending private requests.
INSERT INTO chatty.follows (follower_id, following_id, status) VALUES
    ('e0000000-0000-4000-8000-000000000001',
     'e0000000-0000-4000-8000-000000000002', 'accepted'),
    ('e0000000-0000-4000-8000-000000000002',
     'e0000000-0000-4000-8000-000000000001', 'accepted'),
    ('e0000000-0000-4000-8000-000000000001',
     'e0000000-0000-4000-8000-000000000003', 'accepted'),
    ('e0000000-0000-4000-8000-000000000002',
     'e0000000-0000-4000-8000-000000000003', 'accepted');
