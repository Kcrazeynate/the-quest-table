-- ==================== CHUNK 2, PART 3: SANITY CHECKS ====================
-- Run AFTER part 2 commits. It only reads; it changes nothing.
-- All rows should show false for sensitive access; only
-- authenticated should show true for the two enabled columns,
-- assuming signed-out clients do not need connection status.
-- RLS still applies on top of these grants: the "owner all"
-- policy lets a user read and update only their own row.

select role_name, column_name,
       has_column_privilege(role_name, 'public.ai_connections', column_name, 'SELECT') as can_read,
       has_column_privilege(role_name, 'public.ai_connections', column_name, 'INSERT') as can_insert,
       has_column_privilege(role_name, 'public.ai_connections', column_name, 'UPDATE') as can_update
from (values ('anon'), ('authenticated')) as roles(role_name)
cross join (values ('api_key'), ('vault_secret_id'), ('enabled'), ('owner_id')) as cols(column_name);

-- For api_key and vault_secret_id expect all three false for
-- both roles. For enabled expect can_insert false for both;
-- can_read and can_update true only for authenticated. For
-- owner_id expect can_read true only for authenticated, and
-- can_insert and can_update false for both.
