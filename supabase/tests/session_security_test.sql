-- ============================================================================
-- Test Suite: Session management RPC security (migrations 000029-000030)
-- Verifies server-derived session identity, ownership checks, current-session
-- protection, refresh token invalidation, presence isolation and privacy view
-- guarantees. Runs against a disposable/local PostgreSQL cluster and rolls back.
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

INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    ('a1111111-2222-4333-8444-555555555551', 'sess-alice@example.com',
     '{"username": "sessalice", "display_name": "Session Alice"}'::jsonb),
    ('b2222222-3333-4444-8555-666666666662', 'sess-bob@example.com',
     '{"username": "sessbob", "display_name": "Session Bob"}'::jsonb);

INSERT INTO auth.sessions (id, user_id) VALUES
    ('11111111-1111-4111-8111-111111111111', 'a1111111-2222-4333-8444-555555555551'),
    ('22222222-2222-4222-8222-222222222222', 'a1111111-2222-4333-8444-555555555551'),
    ('33333333-3333-4333-8333-333333333333', 'a1111111-2222-4333-8444-555555555551'),
    ('44444444-4444-4444-8444-444444444444', 'b2222222-3333-4444-8555-666666666662');

INSERT INTO auth.refresh_tokens (user_id, session_id) VALUES
    ('a1111111-2222-4333-8444-555555555551', '22222222-2222-4222-8222-222222222222'),
    ('b2222222-3333-4444-8555-666666666662', '44444444-4444-4444-8444-444444444444');

SET LOCAL ROLE authenticated;

-- ----------------------------------------------------------------------------
-- 1. Heartbeat stores the JWT session id, never the client-supplied value
-- ----------------------------------------------------------------------------
SELECT set_config('request.jwt.claim.sub', 'a1111111-2222-4333-8444-555555555551', true);
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-2222-4333-8444-555555555551", "role": "authenticated", "session_id": "11111111-1111-4111-8111-111111111111"}',
    true);

DO $$
BEGIN
    PERFORM chatty.presence_heartbeat('web_alice_one', 'web', '22222222-2222-4222-8222-222222222222');
END $$;

SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-2222-4333-8444-555555555551", "role": "authenticated", "session_id": "22222222-2222-4222-8222-222222222222"}',
    true);
DO $$
BEGIN
    PERFORM chatty.presence_heartbeat('web_alice_two', 'web', 'forged-not-a-uuid');
END $$;

-- Back to the first session for the rest of Alice's checks.
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-2222-4333-8444-555555555551", "role": "authenticated", "session_id": "11111111-1111-4111-8111-111111111111"}',
    true);

DO $$
DECLARE
    v_forged INTEGER;
    v_rows INTEGER;
    v_current INTEGER;
    v_revoked BOOLEAN;
BEGIN
    -- Client-supplied parameter must not override the JWT claim.
    SELECT count(*) INTO v_forged FROM chatty.list_my_sessions()
     WHERE session_id = 'web_alice_one'
       AND auth_session_id = '22222222-2222-4222-8222-222222222222';
    ASSERT v_forged = 0, 'Heartbeat must not trust client-supplied session id';

    SELECT count(*) INTO v_forged FROM chatty.list_my_sessions()
     WHERE session_id = 'web_alice_one'
       AND auth_session_id = '11111111-1111-4111-8111-111111111111';
    ASSERT v_forged = 1, 'Heartbeat must store the JWT session id';

    -- Session listing is limited to the caller and marks only the JWT session current.
    SELECT count(*) INTO v_rows FROM chatty.list_my_sessions();
    ASSERT v_rows = 2, 'Alice must see exactly her two presence sessions';
    SELECT count(*) INTO v_current FROM chatty.list_my_sessions() WHERE is_current;
    ASSERT v_current = 1, 'Exactly one session must be current';
    SELECT count(*) INTO v_current FROM chatty.list_my_sessions()
     WHERE is_current AND auth_session_id = '11111111-1111-4111-8111-111111111111';
    ASSERT v_current = 1, 'Current session must match the JWT session id';

    BEGIN
        SELECT count(*) INTO v_rows FROM chatty.presence_sessions
         WHERE auth_session_id = '44444444-4444-4444-8444-444444444444';
        RAISE EXCEPTION 'Unexpected direct table access';
    EXCEPTION WHEN insufficient_privilege THEN NULL;
    END;

    -- Current session cannot be revoked, even with a forged current parameter.
    BEGIN
        PERFORM chatty.revoke_my_session('11111111-1111-4111-8111-111111111111',
                                         '22222222-2222-4222-8222-222222222222');
        RAISE EXCEPTION 'Expected current session revocation to fail';
    EXCEPTION WHEN invalid_parameter_value THEN NULL;
    END;

    -- Another user's session id must never be revocable.
    v_revoked := chatty.revoke_my_session('44444444-4444-4444-8444-444444444444',
                                          '11111111-1111-4111-8111-111111111111');
    ASSERT v_revoked = FALSE, 'Revoking another user session must return false';

    -- Own other session is revoked; forged current parameter is ignored.
    v_revoked := chatty.revoke_my_session('22222222-2222-4222-8222-222222222222',
                                          '33333333-3333-4333-8333-333333333333');
    ASSERT v_revoked = TRUE, 'Own other session must be revoked';

    SELECT count(*) INTO v_rows FROM chatty.list_my_sessions()
     WHERE session_id = 'web_alice_two';
    ASSERT v_rows = 0, 'Revoked session presence must be removed';

    -- Clearing other presence sessions keeps only the JWT session,
    -- regardless of the forged parameter.
    PERFORM chatty.presence_heartbeat('web_alice_one', 'web', NULL);
    PERFORM set_config('request.jwt.claims',
        '{"sub": "a1111111-2222-4333-8444-555555555551", "role": "authenticated", "session_id": "33333333-3333-4333-8333-333333333333"}',
        true);
    PERFORM chatty.presence_heartbeat('web_alice_third', 'web', NULL);
    PERFORM set_config('request.jwt.claims',
        '{"sub": "a1111111-2222-4333-8444-555555555551", "role": "authenticated", "session_id": "22222222-2222-4222-8222-222222222222"}',
        true);
    -- The revoked session is rejected by the heartbeat existence check.
    BEGIN
        PERFORM chatty.presence_heartbeat('web_alice_revoked', 'web', NULL);
        RAISE EXCEPTION 'Expected revoked session heartbeat to fail';
    EXCEPTION WHEN invalid_authorization_specification THEN NULL;
    END;
    PERFORM set_config('request.jwt.claims',
        '{"sub": "a1111111-2222-4333-8444-555555555551", "role": "authenticated", "session_id": "11111111-1111-4111-8111-111111111111"}',
        true);
    PERFORM chatty.presence_heartbeat('web_alice_extra', 'web', NULL);
    PERFORM chatty.clear_other_presence_sessions('web_alice_third');
    SELECT count(*) INTO v_rows FROM chatty.list_my_sessions()
     WHERE auth_session_id = '33333333-3333-4333-8333-333333333333';
    ASSERT v_rows = 0, 'Other session presence must be cleared, not the client param session';
    SELECT count(*) INTO v_rows FROM chatty.list_my_sessions()
     WHERE session_id = 'web_alice_one';
    ASSERT v_rows = 1, 'The current JWT session must be preserved, not the client param';
END $$;

-- Alice heartbeat using Bob's JWT session id (mismatched uid).
SELECT set_config('request.jwt.claims',
    '{"sub": "a1111111-2222-4333-8444-555555555551", "role": "authenticated", "session_id": "44444444-4444-4444-8444-444444444444"}',
    true);
DO $$
BEGIN
    BEGIN
        PERFORM chatty.presence_heartbeat('web_cross_user', 'web', NULL);
        RAISE EXCEPTION 'Expected cross-user heartbeat to fail';
    EXCEPTION WHEN invalid_authorization_specification THEN NULL;
    END;
END $$;

RESET ROLE;

DO $$
DECLARE
    v_count INTEGER;
BEGIN
    -- Revoked session row and its refresh token must be gone.
    SELECT count(*) INTO v_count FROM auth.sessions
     WHERE id = '22222222-2222-4222-8222-222222222222';
    ASSERT v_count = 0, 'Revoked auth session row must be deleted';
    SELECT count(*) INTO v_count FROM auth.refresh_tokens
     WHERE session_id = '22222222-2222-4222-8222-222222222222';
    ASSERT v_count = 0, 'Revoked session refresh tokens must be invalidated';

    -- Current session and Bob's session must remain untouched.
    SELECT count(*) INTO v_count FROM auth.sessions
     WHERE id = '11111111-1111-4111-8111-111111111111';
    ASSERT v_count = 1, 'Current session must remain';
    SELECT count(*) INTO v_count FROM auth.sessions
     WHERE id = '44444444-4444-4444-8444-444444444444';
    ASSERT v_count = 1, 'Another user session must remain';
    SELECT count(*) INTO v_count FROM auth.refresh_tokens
     WHERE session_id = '44444444-4444-4444-8444-444444444444';
    ASSERT v_count = 1, 'Another user refresh token must remain';

    -- profiles_public must remain a security barrier view and no invoker barrier.
    SELECT count(*) INTO v_count
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE n.nspname = 'chatty' AND c.relname = 'profiles_public'
       AND c.relkind = 'v'
       AND c.reloptions @> ARRAY['security_barrier=true']
       AND NOT (COALESCE(c.reloptions, ARRAY[]::text[]) @> ARRAY['security_invoker=true']);
    ASSERT v_count = 1, 'profiles_public must mask private columns via security_barrier view';

    -- Client roles must not execute privileged session helpers directly.
    ASSERT NOT HAS_FUNCTION_PRIVILEGE('anon', 'chatty.revoke_my_session(text,text)', 'EXECUTE'),
        'anon must not execute revoke_my_session';
    ASSERT NOT HAS_FUNCTION_PRIVILEGE('anon', 'chatty.list_my_sessions()', 'EXECUTE'),
        'anon must not execute list_my_sessions';
    ASSERT HAS_FUNCTION_PRIVILEGE('authenticated', 'chatty.revoke_my_session(text,text)', 'EXECUTE'),
        'authenticated must execute revoke_my_session';
END $$;

ROLLBACK;
