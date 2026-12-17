-- ==================== CHUNK 2, PART 1: PRE-CHECK ====================
-- Run this FIRST, on its own, before the chunk. It only reads;
-- it changes nothing. It confirms the Edge Function keeps its
-- access after the revoke below.
--
-- Revoking PUBLIC removes only grants made to PUBLIC, not direct
-- grants, but if service_role reached this table only through
-- PUBLIC, the function would lose its row reads. service_role
-- must show its own SELECT rows (and INSERT, UPDATE, DELETE).
-- If it only appears through PUBLIC, STOP and fix the grant
-- before running part 2.

select grantee, privilege_type from information_schema.role_table_grants
  where table_schema = 'public' and table_name = 'ai_connections'
  and grantee in ('service_role', 'PUBLIC');
