-- ============================================================================
-- Migration: 20260301000002_profile_trigger.sql
-- Description: Automated user profile synchronization trigger from auth.users to chatty.profiles
-- ============================================================================

-- 1. Create trigger function to handle new user signup
CREATE OR REPLACE FUNCTION chatty.handle_new_user()
RETURNS TRIGGER
SECURITY DEFINER
SET search_path = chatty, public, pg_temp
LANGUAGE plpgsql
AS $$
DECLARE
    v_username VARCHAR(30);
    v_display_name VARCHAR(50);
    v_base_username VARCHAR(30);
    v_counter INTEGER := 0;
BEGIN
    -- Prevent duplicate profile creation
    IF EXISTS (SELECT 1 FROM chatty.profiles WHERE id = NEW.id) THEN
        RETURN NEW;
    END IF;

    -- Extract username from raw_user_meta_data or fallback to email prefix
    v_base_username := COALESCE(
        NULLIF(TRIM((NEW.raw_user_meta_data ->> 'username')::TEXT), ''),
        SUBSTRING(NEW.email FROM 1 FOR POSITION('@' IN NEW.email) - 1),
        'user_' || SUBSTRING(NEW.id::TEXT FROM 1 FOR 8)
    );

    -- Sanitize base username to match check constraint: ^[a-zA-Z0-9_]{3,30}$
    v_base_username := REGEXP_REPLACE(v_base_username, '[^a-zA-Z0-9_]', '_', 'g');
    IF LENGTH(v_base_username) < 3 THEN
        v_base_username := v_base_username || '_user';
    END IF;
    IF LENGTH(v_base_username) > 30 THEN
        v_base_username := SUBSTRING(v_base_username FROM 1 FOR 30);
    END IF;

    v_username := v_base_username;

    -- Handle username uniqueness conflicts safely by appending counter suffix
    WHILE EXISTS (SELECT 1 FROM chatty.profiles WHERE username = v_username) LOOP
        v_counter := v_counter + 1;
        v_username := SUBSTRING(v_base_username FROM 1 FOR (30 - LENGTH(v_counter::TEXT))) || v_counter;
    END LOOP;

    -- Extract display name or fallback to username
    v_display_name := COALESCE(
        NULLIF(TRIM((NEW.raw_user_meta_data ->> 'display_name')::TEXT), ''),
        NULLIF(TRIM((NEW.raw_user_meta_data ->> 'name')::TEXT), ''),
        v_username
    );
    IF LENGTH(v_display_name) > 50 THEN
        v_display_name := SUBSTRING(v_display_name FROM 1 FOR 50);
    END IF;

    -- Insert profile record
    INSERT INTO chatty.profiles (
        id,
        username,
        display_name,
        created_at,
        updated_at
    ) VALUES (
        NEW.id,
        v_username,
        v_display_name,
        NOW(),
        NOW()
    );

    RETURN NEW;
END;
$$;

-- 2. Revoke execute from public and grant appropriately per ADR-0001
REVOKE EXECUTE ON FUNCTION chatty.handle_new_user() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION chatty.handle_new_user() TO postgres, service_role;

-- 3. Attach trigger to auth.users table
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW
    EXECUTE FUNCTION chatty.handle_new_user();
