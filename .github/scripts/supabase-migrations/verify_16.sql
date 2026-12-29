-- Read-only verification for migration 16.
-- Uses only SELECT-compatible statements so Supabase CLI 3.8.0
-- `db query --read-only` accepts it.
WITH checks AS (
    SELECT 1 AS ord,
           'table chatty.platform_owner' AS check_name,
           to_regclass('chatty.platform_owner') IS NOT NULL AS passed,
           'chatty.platform_owner table must exist for immutable owner identity.' AS detail
    UNION ALL
    SELECT 2,
           'table chatty.pages',
           to_regclass('chatty.pages') IS NOT NULL,
           'chatty.pages table must exist.'
    UNION ALL
    SELECT 3,
           'table chatty.page_members',
           to_regclass('chatty.page_members') IS NOT NULL,
           'chatty.page_members table must exist.'
    UNION ALL
    SELECT 4,
           'table chatty.post_shares',
           to_regclass('chatty.post_shares') IS NOT NULL,
           'chatty.post_shares table must exist.'
    UNION ALL
    SELECT 5,
           'table chatty.post_reactions',
           to_regclass('chatty.post_reactions') IS NOT NULL,
           'chatty.post_reactions table must exist.'
    UNION ALL
    SELECT 6,
           'table chatty.verification_requests',
           to_regclass('chatty.verification_requests') IS NOT NULL,
           'chatty.verification_requests table must exist.'
    UNION ALL
    SELECT 7,
           'function is_super_admin(uuid)',
           to_regprocedure('chatty.is_super_admin(uuid)') IS NOT NULL,
           'chatty.is_super_admin(uuid) must exist.'
    UNION ALL
    SELECT 8,
           'trigger protect_sensitive_profile_fields',
           EXISTS (
               SELECT 1 FROM pg_trigger t
               JOIN pg_class c ON c.oid = t.tgrelid
               JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty'
                 AND c.relname = 'profiles'
                 AND t.tgname = 'trg_protect_profile_fields'
           ),
           'trg_protect_profile_fields trigger must protect VIP and verification attributes.'
    UNION ALL
    SELECT 9,
           'security definer search_path for is_super_admin',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.is_super_admin(uuid)')
                 AND p.prosecdef = TRUE
                 AND EXISTS (
                     SELECT 1
                     FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
                     WHERE regexp_replace(cfg, '[[:space:]]', '', 'g') = 'search_path=chatty,public,pg_temp'
                 )
           ),
           'is_super_admin must be SECURITY DEFINER with a fixed search_path.'
    UNION ALL
    SELECT 10,
           'owner VIP provisioning check',
           EXISTS (
               SELECT 1 FROM chatty.platform_owner po
               JOIN chatty.profiles p ON p.id = po.owner_id
               WHERE p.is_vip = TRUE AND p.vip_title = 'المالك الشخصي ل Chatty'
           ) OR NOT EXISTS (
               SELECT 1 FROM chatty.profiles WHERE username = 'younes'
           ),
           'Platform owner must be provisioned with VIP status and Arabic owner title if the owner profile exists.'
),
summary AS (
    SELECT
        COALESCE(bool_and(COALESCE(passed, FALSE)), FALSE) AS all_passed,
        COALESCE(
            string_agg(check_name || ' (' || detail || ')', '; ' ORDER BY ord)
                FILTER (WHERE NOT COALESCE(passed, FALSE)),
            'none'
        ) AS failed_checks
    FROM checks
)
SELECT CASE
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_16_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_16_FAILED: ' || failed_checks
       END AS verification
FROM summary;
