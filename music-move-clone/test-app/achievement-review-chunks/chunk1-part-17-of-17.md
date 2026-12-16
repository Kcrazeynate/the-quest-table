fn.oid::regprocedure;
    end if;
  end loop;
  if not has_function_privilege('authenticated',
       'public.recheck_achievements(integer)', 'execute') then
    raise exception 'recheck_achievements must be granted to authenticated.';
  end if;
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'reconcile_achievements') then
    raise exception 'reconcile_achievements must not exist (removed 2026-12-06).';
  end if;
  if not exists (
    select 1 from information_schema.tables
     where table_schema = 'public'
       and table_name = 'campaign_completion_snapshots') then
    raise exception 'campaign_completion_snapshots table is missing.';
  end if;
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'campaigns'
       and column_name = 'first_started_at') then
    raise exception 'campaigns.first_started_at column is missing.';
  end if;
  if not exists (
    select 1 from information_schema.triggers
     where trigger_schema = 'public'
       and event_object_table = 'achievement_definitions'
       and trigger_name = 'validate_achievement_definition') then
    raise exception 'achievement_definitions validation trigger is missing.';
  end if;
  -- Fourth hold review (2026-12-06): the invite proof is the
  -- membership_created flag, set by respond_campaign_invite from
  -- the party_members INSERT's row count. Assert the column exists
  -- AND the live function body actually sets it — a drifted copy
  -- of the RPC (§5b) that dropped the flag must fail the migration
  -- loudly, not silently stop awarding Welcoming Table.
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'campaign_invites'
       and column_name = 'membership_created') then
    raise exception 'campaign_invites.membership_created column is missing.';
  end if;
  -- Sixth hold review (2026-12-06): a column-NAME check is not a
  -- diff. The old assert passed whenever the string
  -- 'membership_created' appeared anywhere in the body -- including
  -- a comment, or a read that never wrote the flag. These asserts
  -- check the actual WRITES, in the exact forms §5b must have:
  --   * the accept UPDATE sets membership_created from THIS
  --     acceptance's insert result: (v_party_inserted > 0);
  --   * the decline UPDATE sets it false;
  --   * the counter comes from GET DIAGNOSTICS after the
  --     party_members INSERT (the actual row count, not a
  --     timestamp and not a value carried in from elsewhere);
  --   * the emitter lock is taken before the sorted pair locks.
  -- A drifted copy that drops any of these fails the migration
  -- loudly. The full body diff against profile-friends.sql is a
  -- separate, manual clone-plan step (app-diff §2) -- these asserts
  -- are the in-migration backstop, not a substitute for it.
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%membership_created = (v_party_inserted > 0)%' then
    raise exception 'respond_campaign_invite does not set membership_created from the insert result; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%membership_created = false%' then
    raise exception 'respond_campaign_invite decline path does not clear membership_created; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%get diagnostics v_party_inserted = row_count%' then
    raise exception 'respond_campaign_invite does not capture the party_members insert row count; re-diff §5b against profile-friends.sql.';
  end if;
  if pg_get_functiondef('public.respond_campaign_invite(uuid, boolean)'::regprocedure)
     not like '%achievement_acquire_emitter_lock()%' then
    raise exception 'respond_campaign_invite does not take the emitter lock before the recipient locks.';
  end if;
  -- Write boundary for the flag (sixth hold review, 2026-12-06):
  -- exactly TWO functions may mention membership_created at all --
  -- respond_campaign_invite (the only writer) and the invite
  -- trigger (the only reader). If any other function -- a copy,
  -- a helper, a later edit -- writes or reads it, the migration
  -- fails here instead of silently widening the write boundary.
  -- send_campaign_invite in particular must never set it: a new
  -- invite row must start NULL, so a TRUE can never be carried
  -- into a later acceptance from the send path.
  if exists (
    select 1 from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and pg_get_functiondef(p.oid) like '%membership_created%'
      and p.proname not in ('respond_campaign_invite',
                            'trg_achievement_invite_accepted')) then
    raise exception 'membership_created is mentioned by a function other than respond_campaign_invite / trg_achievement_invite_accepted; the flag write boundary has widened.';
  end if;
  if pg_get_functiondef('public.send_campaign_invite(uuid, uuid)'::regprocedure)
     like '%membership_created%' then
    raise exception 'send_campaign_invite must never set membership_created; a new invite must start NULL.';
  end if;
  -- Effective browser privilege (sixth hold review, 2026-12-06):
  -- a table GRANT is not the effective privilege under RLS. The
  -- clone dump carries broad grants on campaign_invites, so this
  -- assert does NOT check grants -- it checks POLICIES. There must
  -- be no INSERT / UPDATE / DELETE policy on campaign_invites at
  -- all (only the SELECT "Own invites read" policy): with RLS
  -- enabled and no write policy, a browser UPDATE that sets
  -- membership_created = true -- or a direct status = 'accepted'
  -- write -- is denied by RLS whatever the grant says. The
  -- behavioural probe (a signed-in session actually attempting
  -- the write and being denied) is in the clone plan, app-diff
  -- Step 2 probe 9; this assert is the migration-time half.
  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'campaign_invites'
       and cmd in ('INSERT', 'UPDATE', 'DELETE')) then
    raise exception 'campaign_invites has a write policy; the browser must not be able to write membership_created (or status) directly.';
  end if;
  -- Ninth hold review (2026-12-06): the predicate above only
  -- rejects explicit INSERT / UPDATE / DELETE policies — a
  -- single FOR ALL policy would pass it while permitting every
  -- write. Reject FOR ALL outright, and require RLS to be
  -- enabled on the table at all (with RLS off, no policy
  -- predicate means anything, and the browser could write the
  -- flag directly whatever the policies say).
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'campaign_invites'
      and c.relrowsecurity) then
    raise exception 'campaign_invites must have RLS enabled; the flag write boundary depends on it.';
  end if;
  if exists (
    select 1 from pg_policies
     where schemaname = 'public'
       and tablename = 'campaign_invites'
       and cmd = 'ALL') then
    raise exception 'campaign_invites has a FOR ALL policy; the browser must not be able to write membership_created (or status) directly.';
  end if;
  -- Server-recorded activation table (sixth hold review, 2026-12-06).
  if not exists (
    select 1 from information_schema.tables
     where table_schema = 'public'
       and table_name = 'achievement_story_activations') then
    raise exception 'achievement_story_activations table is missing.';
  end if;
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'achievement_story_activations'
      and c.relrowsecurity) then
    raise exception 'achievement_story_activations must have RLS enabled.';
  end if;
  -- No unordered copy pick in the activation trigger (sixth hold
  -- review, 2026-12-06): a SELECT ... LIMIT 1 anywhere in
  -- trg_achievement_story_started is a fail -- the source must
  -- come from the exactly-one-copy count check. (The trigger's
  -- comments mention LIMIT 1 as the removed pattern, so the
  -- check is a regex over SELECT ... LIMIT 1, not a plain
  -- substring search.)
  if pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)
     ~* 'select[^;]*limit\s+1' then
    raise exception 'trg_achievement_story_started must not pick a copy with LIMIT 1; use the exactly-one-copy check.';
  end if;
  if pg_get_functiondef('public.trg_achievement_story_started()'::regprocedure)
     not like '%achievement_story_activations%' then
    raise exception 'trg_achievement_story_started does not write the server-recorded activation row.';
  end if;
  -- Emitter-lock helpers exist and are server-only.
  if has_function_privilege('authenticated',
       'public.achievement_lock_recipients(uuid[])', 'execute') then
    raise exception 'achievement_lock_recipients must be revoked from authenticated.';
  end if;
  if has_function_privilege('authenticated',
       'public.achievement_acquire_emitter_lock()', 'execute') then
    raise exception 'achievement_acquire_emitter_lock must be revoked from authenticated.';
  end if;
end
$do$;

-- ============================================================================
-- 7. Pre-launch campaign start marks (first_started_at backfill)
-- ============================================================================
-- campaigns.first_started_at starts NULL for every pre-existing
-- campaign. The story_started trigger treats a NULL mark as "never
-- started", so the first post-launch activation of a saved pre-launch
-- campaign would be misread as a genuine start. Mark the campaigns
-- that provably already started, from evidence that only exists if
-- the campaign was activated:
--   * completed_at is not null — a finished campaign was started.
--   * characters currently point at the campaign —
--     create_party_campaign and set_party_active_campaign both move
--     every party character's campaign_id to the newly active
--     campaign, so a character pointing at it proves it was active
--     (timestamp: the earliest such character's updated_at).
--   * the campaign is a party's active_campaign_id right now — it is
--     active, so it started (timestamp: the campaign's created_at;
--     only null-ness is load-bearing).
-- Anything else stays NULL: its first post-launch activation is
-- AMBIGUOUS (third hold review, 2026-12-06) — the story_started
-- trigger records the start but with no predecessor and no
-- author_id, so neither the_story_continues nor
-- a_story_worth_playing can fire from it (fourth hold review,
-- 2026-12-06). Only a campaign created after launch, whose first
-- activation the trigger itself witnesses, gets a predecessor or
-- an author. NOTE: a §7 mark is pre-launch evidence only — it
-- does NOT qualify a story copy for a_story_worth_playing in the
-- backfill either (the backfill requires the copy's campaign to
-- have been created after launch; see
-- achievement-backfill-wave1.sql §7). Verified on prod 2026-12-06
-- (read-only):
-- the couples table's be05183e (active now, 2 characters point at
-- it) and the new-test campaign a3b87b1a (active now, 1 character)
-- both get marked, as does Rick's d322193f (active now). The
-- completed couples campaign gets its completed_at.
do $do$
declare
  v_marked integer := 0;
begin
  update public.campaigns c
     set first_started_at = coalesce(
           c.completed_at,
           (select min(ch.updated_at) from public.characters ch
             where ch.campaign_id = c.id),
           c.created_at)
   where c.first_started_at is null
     and (c.completed_at is not null
          or exists (select 1 from public.characters ch
                      where ch.campaign_id = c.id)
          or exists (select 1 from public.parties p
                      where p.active_campaign_id = c.id));
  get diagnostics v_marked = row_count;
  raise notice 'first_started_at backfill: % pre-launch campaigns marked as already started', v_marked;
end
$do$;

-- Verification queries (run by hand after the migration, clone first):
--   select key, rule_type, event_type, active
--     from public.achievement_definitions order by key;
--   select count(*) from public.achievement_events;  -- 0 before backfill
--   -- RLS: as anon, select from achievement_events must be DENIED
--   -- (42501), not silently 0 rows — anon holds no grant at all.
--   -- As a signed-in user, select shows only that user's own rows;
--   -- another user's rows read as 0 rows (policy filter), never as
--   -- an error. Direct INSERT into achievement_events /
--   -- user_achievements as authenticated must be denied (42501).
--   -- Grants: select grantee, privilege_type from information_schema...
--   -- Effective EXECUTE: loop pg_proc for record_achievement_event
--   -- and evaluate_achievements and confirm no overload is
--   -- executable by authenticated (the 9-arg signature is not the
--   -- only callable shape — defaults make shorter calls work too).
--   -- See achievement-tracker-wave1-app-diff.md § Clone test plan.
