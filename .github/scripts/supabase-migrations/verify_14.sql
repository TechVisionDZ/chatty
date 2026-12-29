-- Read-only verification for migration 14.
-- Uses only SELECT-compatible statements so Supabase CLI 3.8.0
-- `db query --read-only` accepts it.
WITH checks AS (
    SELECT 1 AS ord,
           'function delete_community(uuid)' AS check_name,
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.delete_community(uuid)')
                 AND p.prorettype = 'boolean'::regtype
           ) AS passed,
           'chatty.delete_community(uuid) must exist and return boolean.' AS detail
    UNION ALL
    SELECT 2,
           'function set_community_ban(uuid,uuid,boolean)',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)')
                 AND p.prorettype = 'boolean'::regtype
           ),
           'chatty.set_community_ban(uuid,uuid,boolean) must exist and return boolean.'
    UNION ALL
    SELECT 3,
           'function remove_community_member(uuid,uuid)',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.remove_community_member(uuid,uuid)')
                 AND p.prorettype = 'boolean'::regtype
           ),
           'chatty.remove_community_member(uuid,uuid) must exist and return boolean.'
    UNION ALL
    SELECT 4,
           'security definer search_path for delete_community(uuid)',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.delete_community(uuid)')
                 AND p.prosecdef = TRUE
                 AND EXISTS (
                     SELECT 1
                     FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
                     WHERE regexp_replace(cfg, '[[:space:]]', '', 'g') = 'search_path=chatty,public,pg_temp'
                 )
           ),
           'chatty.delete_community(uuid) must be SECURITY DEFINER with a fixed search_path.'
    UNION ALL
    SELECT 5,
           'security definer search_path for set_community_ban(uuid,uuid,boolean)',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)')
                 AND p.prosecdef = TRUE
                 AND EXISTS (
                     SELECT 1
                     FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
                     WHERE regexp_replace(cfg, '[[:space:]]', '', 'g') = 'search_path=chatty,public,pg_temp'
                 )
           ),
           'chatty.set_community_ban(uuid,uuid,boolean) must be SECURITY DEFINER with a fixed search_path.'
    UNION ALL
    SELECT 6,
           'security definer search_path for remove_community_member(uuid,uuid)',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.remove_community_member(uuid,uuid)')
                 AND p.prosecdef = TRUE
                 AND EXISTS (
                     SELECT 1
                     FROM unnest(COALESCE(p.proconfig, ARRAY[]::text[])) AS cfg
                     WHERE regexp_replace(cfg, '[[:space:]]', '', 'g') = 'search_path=chatty,public,pg_temp'
                 )
           ),
           'chatty.remove_community_member(uuid,uuid) must be SECURITY DEFINER with a fixed search_path.'
    UNION ALL
    SELECT 7,
           'execute grants for delete_community(uuid)',
           CASE
               WHEN to_regprocedure('chatty.delete_community(uuid)') IS NULL THEN FALSE
               ELSE has_function_privilege('authenticated', to_regprocedure('chatty.delete_community(uuid)'), 'EXECUTE')
                    AND has_function_privilege('service_role', to_regprocedure('chatty.delete_community(uuid)'), 'EXECUTE')
                    AND NOT has_function_privilege('anon', to_regprocedure('chatty.delete_community(uuid)'), 'EXECUTE')
                    AND NOT EXISTS (
                        SELECT 1
                        FROM pg_proc p
                        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS a
                        WHERE p.oid = to_regprocedure('chatty.delete_community(uuid)')
                          AND a.grantee = 0
                          AND a.privilege_type = 'EXECUTE'
                    )
           END,
           'authenticated and service_role must have EXECUTE; anon and PUBLIC must not.'
    UNION ALL
    SELECT 8,
           'execute grants for set_community_ban(uuid,uuid,boolean)',
           CASE
               WHEN to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)') IS NULL THEN FALSE
               ELSE has_function_privilege('authenticated', to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)'), 'EXECUTE')
                    AND has_function_privilege('service_role', to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)'), 'EXECUTE')
                    AND NOT has_function_privilege('anon', to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)'), 'EXECUTE')
                    AND NOT EXISTS (
                        SELECT 1
                        FROM pg_proc p
                        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS a
                        WHERE p.oid = to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)')
                          AND a.grantee = 0
                          AND a.privilege_type = 'EXECUTE'
                    )
           END,
           'authenticated and service_role must have EXECUTE; anon and PUBLIC must not.'
    UNION ALL
    SELECT 9,
           'execute grants for remove_community_member(uuid,uuid)',
           CASE
               WHEN to_regprocedure('chatty.remove_community_member(uuid,uuid)') IS NULL THEN FALSE
               ELSE has_function_privilege('authenticated', to_regprocedure('chatty.remove_community_member(uuid,uuid)'), 'EXECUTE')
                    AND has_function_privilege('service_role', to_regprocedure('chatty.remove_community_member(uuid,uuid)'), 'EXECUTE')
                    AND NOT has_function_privilege('anon', to_regprocedure('chatty.remove_community_member(uuid,uuid)'), 'EXECUTE')
                    AND NOT EXISTS (
                        SELECT 1
                        FROM pg_proc p
                        CROSS JOIN LATERAL aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) AS a
                        WHERE p.oid = to_regprocedure('chatty.remove_community_member(uuid,uuid)')
                          AND a.grantee = 0
                          AND a.privilege_type = 'EXECUTE'
                    )
           END,
           'authenticated and service_role must have EXECUTE; anon and PUBLIC must not.'
    UNION ALL
    SELECT 10,
           'owner deletion guard in delete_community(uuid)',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.delete_community(uuid)')
                 AND p.prosrc LIKE '%Only the community owner can delete this community%'
                 AND p.prosrc LIKE '%is_admin%'
           ),
           'delete_community must restrict deletion to the owner or a platform admin.'
    UNION ALL
    SELECT 11,
           'role hierarchy guard in set_community_ban',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.set_community_ban(uuid,uuid,boolean)')
                 AND p.prosrc LIKE '%The community owner cannot be banned%'
                 AND p.prosrc LIKE '%Moderators can only moderate regular members%'
           ),
           'set_community_ban must protect the owner and enforce the role hierarchy.'
    UNION ALL
    SELECT 12,
           'role hierarchy guard in remove_community_member',
           EXISTS (
               SELECT 1 FROM pg_proc p
               WHERE p.oid = to_regprocedure('chatty.remove_community_member(uuid,uuid)')
                 AND p.prosrc LIKE '%The community owner cannot be removed%'
                 AND p.prosrc LIKE '%Not permitted to remove this member%'
           ),
           'remove_community_member must protect the owner and enforce the role hierarchy.'
    UNION ALL
    SELECT 13,
           'realtime publication tables',
           (
               NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime')
               OR NOT EXISTS (
                   SELECT 1
                   FROM (VALUES
                       ('posts'), ('comments'), ('post_likes'), ('follows'),
                       ('communities'), ('community_members'), ('community_invitations')
                   ) AS required(tablename)
                   WHERE NOT EXISTS (
                       SELECT 1
                       FROM pg_publication_tables pt
                       WHERE pt.pubname = 'supabase_realtime'
                         AND pt.schemaname = 'chatty'
                         AND pt.tablename = required.tablename
                   )
               )
           ),
           'If supabase_realtime exists, all seven social and community tables must be in it.'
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
           WHEN all_passed THEN 'CHATTY_DEPLOY_VERIFY_14_OK'
           ELSE 'CHATTY_DEPLOY_VERIFY_14_FAILED: ' || failed_checks
       END AS verification
FROM summary;
