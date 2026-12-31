-- ============================================================================
-- Migration: 20260301000021_profile_social_links_flexible.sql
-- Description: Flexible social links for profiles. Normalizes the existing
--              JSONB column into an array of {platform, url} items, validates
--              URL schemes (http/https only) and limits, and adds a
--              privacy-filtered read RPC for public profiles.
-- ============================================================================

-- Normalize one social link URL. Rejects unsafe or malformed values.
CREATE OR REPLACE FUNCTION chatty.normalize_social_url(p_url TEXT)
RETURNS TEXT
LANGUAGE plpgsql
IMMUTABLE
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_url TEXT := btrim(COALESCE(p_url, ''));
    v_scheme TEXT;
BEGIN
    IF v_url = '' THEN
        RAISE EXCEPTION 'Social link URL is required.' USING ERRCODE = '22023';
    END IF;
    IF length(v_url) > 500 THEN
        RAISE EXCEPTION 'Social link URL is too long.' USING ERRCODE = '22023';
    END IF;
    IF v_url ~ '\s' THEN
        RAISE EXCEPTION 'Social link URL must not contain whitespace.' USING ERRCODE = '22023';
    END IF;

    IF v_url !~* '^[a-z][a-z0-9+.-]*:' THEN
        v_url := 'https://' || v_url;
    END IF;

    v_scheme := lower(substring(v_url FROM '^([a-z][a-z0-9+.-]*):'));
    IF v_scheme NOT IN ('http', 'https') THEN
        RAISE EXCEPTION 'Social links must use http or https URLs.' USING ERRCODE = '22023';
    END IF;
    IF v_url !~* '^https?://[^/@\s]+' THEN
        RAISE EXCEPTION 'Social link URL is invalid.' USING ERRCODE = '22023';
    END IF;

    RETURN v_url;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.normalize_social_url(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.normalize_social_url(TEXT) TO postgres, authenticated, service_role;

-- Normalize the JSONB social_links value into an array of {platform, url}.
-- Legacy objects ({ "facebook": "https://..." }) are converted safely.
CREATE OR REPLACE FUNCTION chatty.normalize_profile_social_links(p_links JSONB)
RETURNS JSONB
LANGUAGE plpgsql
IMMUTABLE
SET search_path = chatty, public, pg_temp
AS $$
DECLARE
    v_raw JSONB := '[]'::jsonb;
    v_result JSONB := '[]'::jsonb;
    v_item JSONB;
    v_platform TEXT;
    v_url TEXT;
    v_count INTEGER := 0;
BEGIN
    IF p_links IS NULL OR jsonb_typeof(p_links) = 'null' THEN
        RETURN '[]'::jsonb;
    END IF;

    IF jsonb_typeof(p_links) = 'object' THEN
        SELECT COALESCE(
            jsonb_agg(
                jsonb_build_object('platform', CASE lower(e.key)
                    WHEN 'facebook' THEN 'Facebook'
                    WHEN 'x' THEN 'X'
                    WHEN 'twitter' THEN 'Twitter'
                    WHEN 'instagram' THEN 'Instagram'
                    WHEN 'linkedin' THEN 'LinkedIn'
                    WHEN 'youtube' THEN 'YouTube'
                    WHEN 'tiktok' THEN 'TikTok'
                    WHEN 'telegram' THEN 'Telegram'
                    WHEN 'github' THEN 'GitHub'
                    WHEN 'website' THEN 'Website'
                    ELSE initcap(replace(replace(btrim(e.key), '_', ' '), '-', ' '))
                END, 'url', btrim(e.value))
                ORDER BY e.key
            ),
            '[]'::jsonb
        )
        INTO v_raw
        FROM jsonb_each_text(p_links) AS e
        WHERE btrim(COALESCE(e.value, '')) <> '';
    ELSIF jsonb_typeof(p_links) = 'array' THEN
        v_raw := p_links;
    ELSE
        RAISE EXCEPTION 'social_links must be a JSON array.' USING ERRCODE = '22023';
    END IF;

    FOR v_item IN SELECT value FROM jsonb_array_elements(v_raw) LOOP
        IF jsonb_typeof(v_item) <> 'object' THEN
            RAISE EXCEPTION 'Each social link must be an object with platform and url.'
                USING ERRCODE = '22023';
        END IF;

        v_platform := btrim(COALESCE(v_item ->> 'platform', ''));
        IF v_platform = '' OR length(v_platform) > 40 THEN
            RAISE EXCEPTION 'Social link platform name must be 1 to 40 characters.'
                USING ERRCODE = '22023';
        END IF;

        v_url := chatty.normalize_social_url(v_item ->> 'url');

        v_count := v_count + 1;
        IF v_count > 10 THEN
            RAISE EXCEPTION 'A profile can have at most 10 social links.'
                USING ERRCODE = '22023';
        END IF;

        v_result := v_result || jsonb_build_array(
            jsonb_build_object('platform', v_platform, 'url', v_url)
        );
    END LOOP;

    RETURN v_result;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.normalize_profile_social_links(JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.normalize_profile_social_links(JSONB)
    TO postgres, authenticated, service_role;

-- Preserve existing social links by moving legacy object rows to the array form.
-- Rows that fail validation stay untouched so no existing data is lost.
DO $$
DECLARE
    v_row RECORD;
BEGIN
    FOR v_row IN
        SELECT id, social_links
        FROM chatty.profiles
        WHERE social_links IS NOT NULL
          AND jsonb_typeof(social_links) <> 'array'
        ORDER BY id
    LOOP
        BEGIN
            UPDATE chatty.profiles
            SET social_links = chatty.normalize_profile_social_links(v_row.social_links)
            WHERE id = v_row.id;
        EXCEPTION WHEN OTHERS THEN
            NULL;
        END;
    END LOOP;
END;
$$;

-- Validate and normalize social links on every profile write.
CREATE OR REPLACE FUNCTION chatty.validate_profile_social_links()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = chatty, public, pg_temp
AS $$
BEGIN
    NEW.social_links := chatty.normalize_profile_social_links(NEW.social_links);
    RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION chatty.validate_profile_social_links() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.validate_profile_social_links()
    TO postgres, authenticated, service_role;

DROP TRIGGER IF EXISTS trg_validate_profile_social_links ON chatty.profiles;
CREATE TRIGGER trg_validate_profile_social_links
    BEFORE INSERT OR UPDATE OF social_links ON chatty.profiles
    FOR EACH ROW
    EXECUTE FUNCTION chatty.validate_profile_social_links();

-- Privacy-filtered read RPC for public profiles. The caller only receives
-- social_links when the profile is visible and the social_links privacy
-- setting allows the caller to see it.
CREATE OR REPLACE FUNCTION chatty.get_profile_social_links(p_user_id UUID)
RETURNS TABLE (social_links JSONB)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
AS $$
    SELECT CASE
        WHEN chatty.profile_field_visible(p.id, 'social_links', auth.uid()) THEN p.social_links
        ELSE NULL
    END AS social_links
    FROM chatty.profiles p
    WHERE p.id = p_user_id
      AND NOT chatty.is_blocked_between(auth.uid(), p.id)
      AND (
          auth.uid() = p.id
          OR chatty.is_moderator(auth.uid())
          OR (
              p.deactivated_at IS NULL
              AND p.is_suspended = FALSE
              AND (NOT p.is_private OR chatty.is_accepted_follower(auth.uid(), p.id))
          )
      );
$$;

REVOKE EXECUTE ON FUNCTION chatty.get_profile_social_links(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.get_profile_social_links(UUID) TO authenticated, service_role;
