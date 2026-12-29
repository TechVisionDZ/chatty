-- Read-only verification for migration 15.
-- Uses only SELECT-compatible statements so Supabase CLI 3.8.0
-- `db query --read-only` accepts it.
WITH checks AS (
    SELECT 1 AS ord,
           'view chatty.profiles_public' AS check_name,
           to_regclass('chatty.profiles_public') IS NOT NULL AS passed,
           'chatty.profiles_public view must exist.' AS detail
    UNION ALL
    SELECT 2,
           'profiles_public view security options',
           EXISTS (
               SELECT 1
               FROM pg_class c
               JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty'
                 AND c.relname = 'profiles_public'
                 AND 'security_barrier=true' = ANY(COALESCE(c.reloptions, ARRAY[]::text[]))
                 AND NOT ('security_invoker=true' = ANY(COALESCE(c.reloptions, ARRAY[]::text[])))
           ),
           'profiles_public must use security_barrier and must not use security_invoker.'
    UNION ALL
    SELECT 3,
           'profiles_public row and location guards',
           EXISTS (
               SELECT 1
               FROM pg_class c
               JOIN pg_namespace n ON n.oid = c.relnamespace
               WHERE n.nspname = 'chatty'
                 AND c.relname = 'profiles_public'
                 AND pg_get_viewdef(c.oid) LIKE '%is_blocked_between%'
                 AND pg_get_viewdef(c.oid) LIKE '%is_private%'
                 AND pg_get_viewdef(c.oid) LIKE '%location_visible%'
                 AND pg_get_viewdef(c.oid) LIKE '%auth.uid()%'
           ),
           'profiles_public must enforce block, private-profile and location visibility rules.'
    UNION ALL
    SELECT 4,
           'function get_my_profile()',
           to_regprocedure('chatty.get_my_profile()') IS NOT NULL,
           'chatty.get_my_profile() must exist.'
    UNION ALL
    SELECT 5,
           'function get_feed_posts signature',
           to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)') IS NOT NULL,
           'chatty.get_feed_posts(timestamptz,uuid,integer,boolean,uuid,uuid) must exist.'
    UNION ALL
    SELECT 6,
           'function search_communities signature',
           to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)') IS NOT NULL,
           'chatty.search_communities(text,timestamptz,uuid,integer) must exist.'
    UNION ALL
    SELECT 7,
           'security definer search_path for get_my_profile()',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.get_my_profile()')
                 AND p.prosecdef = TRUE
                 AND EXISTS (
                     SELECT 1
                     FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
                     WHERE regexp_replace(cfg, '[[:space:]]', '', 'g') = 'search_path=chatty,public,pg_temp'
                 )
           ),
           'get_my_profile must be SECURITY DEFINER with a fixed search_path.'
    UNION ALL
    SELECT 8,
           'security definer search_path for get_feed_posts',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)')
                 AND p.prosecdef = TRUE
                 AND EXISTS (
                     SELECT 1
                     FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
                     WHERE regexp_replace(cfg, '[[:space:]]', '', 'g') = 'search_path=chatty,public,pg_temp'
                 )
           ),
           'get_feed_posts must be SECURITY DEFINER with a fixed search_path.'
    UNION ALL
    SELECT 9,
           'security definer search_path for search_communities',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)')
                 AND p.prosecdef = TRUE
                 AND EXISTS (
                     SELECT 1
                     FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
                     WHERE regexp_replace(cfg, '[[:space:]]', '', 'g') = 'search_path=chatty,public,pg_temp'
                 )
           ),
           'search_communities must be SECURITY DEFINER with a fixed search_path.'
    UNION ALL
    SELECT 10,
           'execute grants for get_my_profile()',
           CASE
               WHEN to_regprocedure('chatty.get_my_profile()') IS NULL THEN FALSE
               ELSE has_function_privilege('authenticated', to_regprocedure('chatty.get_my_profile()'), 'EXECUTE')
                    AND has_function_privilege('service_role', to_regprocedure('chatty.get_my_profile()'), 'EXECUTE')
                    AND NOT has_function_privilege('anon', to_regprocedure('chatty.get_my_profile()'), 'EXECUTE')
                    AND NOT EXISTS (
                        SELECT 1
                        FROM pg_proc p
                        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS a
                        WHERE p.oid = to_regprocedure('chatty.get_my_profile()')
                          AND a.grantee = 0
                          AND a.privilege_type = 'EXECUTE'
                    )
           END,
           'authenticated and service_role must have EXECUTE; anon and PUBLIC must not.'
    UNION ALL
    SELECT 11,
           'execute grants for get_feed_posts',
           CASE
               WHEN to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)') IS NULL THEN FALSE
               ELSE has_function_privilege('authenticated', to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)'), 'EXECUTE')
                    AND has_function_privilege('service_role', to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)'), 'EXECUTE')
                    AND NOT has_function_privilege('anon', to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)'), 'EXECUTE')
                    AND NOT EXISTS (
                        SELECT 1
                        FROM pg_proc p
                        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS a
                        WHERE p.oid = to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)')
                          AND a.grantee = 0
                          AND a.privilege_type = 'EXECUTE'
                    )
           END,
           'authenticated and service_role must have EXECUTE; anon and PUBLIC must not.'
    UNION ALL
    SELECT 12,
           'execute grants for search_communities',
           CASE
               WHEN to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)') IS NULL THEN FALSE
               ELSE has_function_privilege('authenticated', to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)'), 'EXECUTE')
                    AND has_function_privilege('service_role', to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)'), 'EXECUTE')
                    AND NOT has_function_privilege('anon', to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)'), 'EXECUTE')
                    AND NOT EXISTS (
                        SELECT 1
                        FROM pg_proc p
                        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS a
                        WHERE p.oid = to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)')
                          AND a.grantee = 0
                          AND a.privilege_type = 'EXECUTE'
                    )
           END,
           'authenticated and service_role must have EXECUTE; anon and PUBLIC must not.'
    UNION ALL
    SELECT 13,
           'profiles_public SELECT privileges',
           CASE
               WHEN to_regclass('chatty.profiles_public') IS NULL THEN FALSE
               ELSE has_table_privilege('anon', 'chatty.profiles_public', 'SELECT')
                    AND has_table_privilege('authenticated', 'chatty.profiles_public', 'SELECT')
                    AND has_table_privilege('service_role', 'chatty.profiles_public', 'SELECT')
           END,
           'anon, authenticated and service_role must be able to read chatty.profiles_public.'
    UNION ALL
    SELECT 14,
           'profiles column privacy',
           CASE
               WHEN to_regclass('chatty.profiles') IS NULL THEN FALSE
               ELSE has_column_privilege('authenticated', 'chatty.profiles', 'username', 'SELECT')
                    AND NOT has_column_privilege('authenticated', 'chatty.profiles', 'location', 'SELECT')
                    AND NOT has_column_privilege('authenticated', 'chatty.profiles', 'location_visible', 'SELECT')
                    AND NOT has_column_privilege('anon', 'chatty.profiles', 'username', 'SELECT')
                    AND NOT has_table_privilege('anon', 'chatty.profiles', 'SELECT')
           END,
           'authenticated must read only approved public profile columns; anon must not read profiles directly.'
    UNION ALL
    SELECT 15,
           'security guards in get_my_profile()',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.get_my_profile()')
                 AND p.prosrc LIKE '%auth.uid()%'
                 AND p.prosrc LIKE '%location_visible%'
           ),
           'get_my_profile must restrict rows to the signed-in user and return private columns.'
    UNION ALL
    SELECT 16,
           'security guards in get_feed_posts',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.get_feed_posts(timestamp with time zone,uuid,integer,boolean,uuid,uuid)')
                 AND p.prosrc LIKE '%can_view_post%'
                 AND p.prosrc LIKE '%is_hidden%'
           ),
           'get_feed_posts must enforce post visibility and hidden-post filtering.'
    UNION ALL
    SELECT 17,
           'security guards in search_communities',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.search_communities(text,timestamp with time zone,uuid,integer)')
                 AND p.prosrc LIKE '%is_community_member%'
                 AND p.prosrc LIKE '%is_blocked_between%'
           ),
           'search_communities must enforce community membership and block rules.'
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
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_15_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_15_FAILED: ' || failed_checks
       END AS verification
FROM summary;
