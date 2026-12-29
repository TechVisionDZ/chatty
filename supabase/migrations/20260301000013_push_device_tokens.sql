-- Push notification architecture: device token registry.
--
-- NOT APPLIED to the remote Chatty project by this change. Apply only after the
-- owner has a Firebase project and has reviewed the security model.
--
-- Rollback:
--   DROP TABLE IF EXISTS chatty.device_tokens;
--
-- Security model:
--   - A signed-in user can register, update and remove only their own device tokens.
--   - No client can read another user's tokens.
--   - Only the Edge Function (service role) and the owner can list tokens across users.
--   - Push sending never happens from client code.

CREATE TABLE IF NOT EXISTS chatty.device_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES chatty.profiles(id) ON DELETE CASCADE,
    platform TEXT NOT NULL CHECK (platform IN ('android', 'ios', 'web')),
    token TEXT NOT NULL CHECK (char_length(token) BETWEEN 20 AND 4096),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (platform, token)
);
CREATE INDEX IF NOT EXISTS device_tokens_user_idx ON chatty.device_tokens (user_id);
CREATE INDEX IF NOT EXISTS device_tokens_platform_idx ON chatty.device_tokens (platform);

ALTER TABLE chatty.device_tokens ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own device tokens" ON chatty.device_tokens;
CREATE POLICY "Users can view their own device tokens"
    ON chatty.device_tokens FOR SELECT
    TO authenticated
    USING (user_id = auth.uid());

DROP POLICY IF EXISTS "Users can register their own device tokens" ON chatty.device_tokens;
CREATE POLICY "Users can register their own device tokens"
    ON chatty.device_tokens FOR INSERT
    TO authenticated
    WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "Users can update their own device tokens" ON chatty.device_tokens;
CREATE POLICY "Users can update their own device tokens"
    ON chatty.device_tokens FOR UPDATE
    TO authenticated
    USING (user_id = auth.uid())
    WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS "Users can remove their own device tokens" ON chatty.device_tokens;
CREATE POLICY "Users can remove their own device tokens"
    ON chatty.device_tokens FOR DELETE
    TO authenticated
    USING (user_id = auth.uid());

REVOKE ALL ON chatty.device_tokens FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON chatty.device_tokens TO authenticated;
GRANT ALL ON chatty.device_tokens TO service_role;
