-- campaign-completion-snapshots-rls.sql
-- Fix for Supabase Security Advisor ERROR "RLS Disabled in Public"
-- on public.campaign_completion_snapshots (flagged 2026-12-10).
--
-- Background (verified live on production, project lstaouwvgalwceswnwvi,
-- 2026-12-10):
--   * achievement-tracker-wave1-chunk1.sql created this table but never
--     enabled RLS on it (it enabled RLS on achievement_events,
--     achievement_definitions, achievement_story_activations,
--     achievement_tracker_launch and user_achievements, and missed this
--     one), and never revoked the default PostgREST grants.
--   * Live grants: authenticated holds SELECT/INSERT/UPDATE/DELETE with
--     RLS off, so any signed-in user can read and write every snapshot
--     row through PostgREST. anon holds no DML (SELECT/INSERT denied,
--     verified live: 42501), so there is no anonymous exposure today.
--   * The table currently holds 0 rows. Snapshot rows (written when a
--     campaign completes) contain campaign_id, party_id, completed_at,
--     member_ids (member user UUIDs), roles, member_count.
--   * NOTHING in the client (app.js / index.html / edge functions)
--     reads or writes this table. The only access paths are two
--     SECURITY DEFINER functions owned by postgres:
--       - trg_achievement_campaign_completed()  (INSERT, via the
--         achievements_campaign_completed trigger on campaigns)
--       - trg_achievement_story_started()       (SELECT)
--
-- Fix shape: mirror the achievement_tracker_launch pattern from the
-- same Wave 1 migration ("RLS enabled with no policies and no grants:
-- only the migration owner reads/writes it, and the security-definer
-- trigger reads it past RLS").
--   1. Enable RLS. Deliberately NO force row level security: the two
--      legitimate writers/readers are postgres-owned SECURITY DEFINER
--      functions, and FORCE would subject the owner to policy checks
--      and break them (there are intentionally no policies to pass).
--   2. No policies for anon or authenticated: no client path exists,
--      so the correct policy set is empty (deny-all under RLS).
--   3. Revoke the default grants from anon and authenticated. The
--      grants are the other half of the exposure: with them gone,
--      PostgREST denies these roles before RLS is even consulted.
--      service_role keeps its grants (it bypasses RLS by design and
--      is server-side only).
--
-- Safe to run in the Supabase SQL editor as a single block. Idempotent.

alter table public.campaign_completion_snapshots
  enable row level security;

revoke all on table public.campaign_completion_snapshots from anon;
revoke all on table public.campaign_completion_snapshots from authenticated;

-- Verification (read-only; run after the block above):
--   select relrowsecurity from pg_class
--     where oid = 'public.campaign_completion_snapshots'::regclass;
--   -- expect: true
--   select grantee, privilege_type from information_schema.role_table_grants
--     where table_schema = 'public'
--       and table_name = 'campaign_completion_snapshots'
--       and grantee in ('anon', 'authenticated');
--   -- expect: no rows
-- Expected Security Advisor result after this runs: 0 errors
-- (campaign_completion_snapshots was the only RLS-disabled table in
-- the public schema, verified live 2026-12-10).
