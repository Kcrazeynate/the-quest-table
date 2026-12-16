er. The nested
-- campaign completion below (maybe_auto_complete_campaign sets
-- completed_at in this same transaction) re-locks the same members
-- in the same order — advisory xact locks are re-entrant within a
-- transaction, so the nested completion cannot deadlock against the
-- quest that caused it. Tests assert the events/tiers immediately
-- after commit, BEFORE any recheck runs.
-- Reopen decision: a quest re-completed after reopening credits the
-- members present at re-completion — but the same user + quest can
-- never count twice, because the idempotency key is
-- 'quest-done:<quest>:<user>' and the second recording is a no-op.
create or replace function public.trg_achievement_quest_done()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
begin
  if new.status is distinct from 'Done' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status is not distinct from 'Done' then
    return new;
  end if;
  -- SOURCE-ROW LOCKS FIRST (eighth hold review, 2026-12-06;
  -- party added by the ninth, 2026-12-06): party, then campaign,
  -- FOR NO KEY UPDATE, BEFORE any achievement lock is taken.
  -- The eighth-hold version locked only the campaign row, and
  -- the nested completion's snapshot/event INSERTs still needed
  -- a KEY SHARE lock on the PARTY row — which conflicts with a
  -- story switch holding the party FOR UPDATE. A switch waiting
  -- on the campaign row while the quest chain waited on the
  -- party KEY SHARE was the deadlock the eighth hold moved
  -- rather than removed. The chain helper locks the party first
  -- (same order as the switch: party, then campaign), so
  -- whichever transaction holds the party row first, the other
  -- waits before taking any advisory lock. The quest row itself
  -- is already locked by set_quest_status's UPDATE; the
  -- auto-complete UPDATE below re-locks the already-locked
  -- campaign row.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  -- Full recipient order BEFORE the first emitter acquires a lock
  -- (sixth hold review, 2026-12-06): the emitter lock first, then
  -- every member, ascending. The nested campaign completion in this
  -- same transaction re-acquires the emitter lock (re-entrant) and
  -- the same members in the same order.
  perform public.achievement_lock_recipients(
    array(select user_id from public.campaign_members
           where campaign_id = new.campaign_id order by user_id));
  for v_member in
    select user_id from public.campaign_members
     where campaign_id = new.campaign_id
     order by user_id
  loop
    perform public.record_achievement_event(
      v_member.user_id, 'quest_done',
      new.campaign_id, null, null,
      jsonb_build_object('quest_id', new.id, 'title', new.title),
      'quest-done:' || new.id::text || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$;

drop trigger if exists achievements_quest_done on public.quests;
create trigger achievements_quest_done
  after insert or update of status on public.quests
  for each row execute function public.trg_achievement_quest_done();

-- --- Campaign completion ---------------------------------------------------
-- Fires on completed_at being set, whether by auto-complete
-- (maybe_auto_complete_campaign) or manual set_campaign_complete.
-- One event per member; role comes from that member's
-- campaign_members.role at completion time ('owner'/'dm' -> 'dm',
-- 'player' -> 'player') — never from campaigns.owner_id or the
-- current party_members role, both of which can misstate who ran it.
-- member_count is snapshotted here for the table_regular two-member gate.
-- COMPLETION SNAPSHOT (second hold review, 2026-12-06): the same
-- trigger writes one row into campaign_completion_snapshots with the
-- roster + roles + member count as they stand AT COMPLETION. The
-- story_started trigger reads that row for the predecessor; it never
-- re-reads campaign_members at start time, so members leaving or
-- joining between a completion and the next start cannot rewrite
-- history. The snapshot row is never updated (a campaign completes
-- once: the guard below returns early if completed_at was set).
-- LOCK ORDER: recipients looped in ascending user_id order (same
-- rule as every multi-recipient emitter; see the header note).
create or replace function public.trg_achievement_campaign_completed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_member record;
  v_role text;
  v_member_count integer;
  v_member_ids jsonb;
  v_roles jsonb;
begin
  if old.completed_at is not null or new.completed_at is null then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): party, then
  -- campaign, FOR NO KEY UPDATE, BEFORE the snapshot INSERT
  -- below — the snapshot references the party (KEY SHARE on the
  -- party row) and the events reference party + campaign, and
  -- this trigger fires on the manual-complete path too, where
  -- no quest trigger has locked anything yet. Without this call
  -- a manual completion racing a story switch could deadlock
  -- exactly the way the eighth-hold quest chain did.
  perform public.achievement_pre_lock_campaign_chain(new.id);
  select count(*)::integer into v_member_count
    from public.campaign_members where campaign_id = new.id;
  select coalesce(jsonb_agg(user_id order by user_id), '[]'::jsonb),
         coalesce(jsonb_object_agg(user_id::text,
                    case when role in ('owner', 'dm') then 'dm' else 'player' end),
                  '{}'::jsonb)
    into v_member_ids, v_roles
    from public.campaign_members where campaign_id = new.id;
  insert into public.campaign_completion_snapshots
    (campaign_id, party_id, completed_at, member_ids, roles, member_count)
  values
    (new.id, new.party_id, new.completed_at,
     coalesce(v_member_ids, '[]'::jsonb),
     coalesce(v_roles, '{}'::jsonb), v_member_count)
  on conflict (campaign_id) do nothing;
  -- Full recipient order BEFORE the first emitter acquires a lock
  -- (sixth hold review, 2026-12-06): emitter lock first, then
  -- every member, ascending. In the end-and-switch transaction
  -- this is the FIRST emitter; the activation emitter that follows
  -- in the same transaction re-acquires the emitter lock instead
  -- of taking per-user locks in a second, unknown order.
  perform public.achievement_lock_recipients(
    array(select user_id from public.campaign_members
           where campaign_id = new.id order by user_id));
  for v_member in
    select user_id, role from public.campaign_members
     where campaign_id = new.id
     order by user_id
  loop
    if v_member.role in ('owner', 'dm') then
      v_role := 'dm';
    else
      v_role := 'player';
    end if;
    perform public.record_achievement_event(
      v_member.user_id, 'campaign_completed',
      new.id, new.party_id, null,
      jsonb_build_object(
        'campaign_id', new.id, 'party_id', new.party_id, 'role', v_role,
        'member_count', v_member_count),
      'campaign-completed:' || new.id::text || ':' || v_member.user_id::text);
  end loop;
  return new;
end;
$function$;

drop trigger if exists achievements_campaign_completed
  on public.campaigns;
create trigger achievements_campaign_completed
  after update of completed_at on public.campaigns
  for each row execute function public.trg_achievement_campaign_completed();

-- --- Stories: publish + copy ----------------------------------------------
create or replace function public.trg_achievement_story_published()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.shared is not true or coalesce(old.shared, false) is true then
    return new;
  end if;
  -- CHAIN PRE-LOCK (ninth hold review, 2026-12-06): same shape
  -- as spell_cast — the story_published event references the
  -- campaign, and the recorder takes the owner's advisory lock
  -- before the INSERT that needs the campaign KEY SHARE. Lock
  -- the chain first, before any advisory lock.
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    new.owner_id, 'story_published',
    new.campaign_id, null, null,
    jsonb_build_object('story_id', new.id),
    'story-published:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_story_published on public.stories;
create trigger achievements_story_published
  after update of shared on public.stories
  for each row execute function public.trg_achievement_story_published();

-- DEFERRED (seventh hold review, 2026-12-06): the copy trigger
-- is REMOVED. copy_shared_story inserts a stories row with
-- source_story_id set, but a copy row cannot prove the initiator
-- SELECTED that story at activation — a single copy linked to a
-- campaign is not proof of selection, especially when the copy
-- arrives AFTER the activation. The sixth-hold design emitted the
-- author event from whichever of (copy, activation) happened
-- second; the seventh hold found that inference is not
-- authoritative, so a_story_worth_playing is deferred and NO
-- author event is emitted from either path. The activation
-- trigger below still records the association in
-- achievement_story_activations as an audit row, but nothing
-- awards from it. Drop the trigger and function if a previous
-- draft installed them, so a stale copy trigger can never emit
-- an author event for a deferred badge.
drop trigger if exists achievements_story_copied on public.stories;
drop function if exists public.trg_achievement_story_copied();

-- --- Story started at a table ----------------------------------------------
-- Both start paths end by pointing the party at the new active story:
-- create_party_campaign (new campaign) and set_party_active_campaign
-- (switch to a saved one). They do NOT agree on ordering:
-- create_party_campaign inserts campaign_members BEFORE updating
-- parties.active_campaign_id, but set_party_active_campaign updates
-- parties.active_campaign_id BEFORE inserting campaign_members. So a
-- trigger on parties.active_campaign_id CANNOT see the new
-- campaign_members on the switch path -- the roster snapshot here
-- comes from party_members (the current roster), which is correct
-- on both start paths.
--
-- GENUINE START ONLY (second hold review, 2026-12-06). A switch back
-- to a campaign that already started at this table is a RESUME, not
-- a start: campaigns.first_started_at is set on first start, and a
-- resume emits NO story_started event at all -- even when a completed
-- predecessor with >= 2 overlapping players exists. A resume is not
-- "the next story", it is the old story again.
--
-- AMBIGUOUS PRE-LAUNCH ACTIVATION (third hold review, 2026-12-06).
-- A campaign created before the tracker launched (created_at <
-- achievement_tracker_launch.launched_at) with first_started_at
-- still NULL may already have started before launch: section 7 found
-- no evidence for it (its characters have since moved to another
-- active campaign, it is not currently active, it never completed).
-- The write path cannot prove this activation is a genuine first
-- start, so it is recorded but with NO predecessor, so
-- the_story_continues cannot fire from it (fourth hold review,
-- 2026-12-06: an ambiguous start is ineligible). Only a
-- post-launch campaign, whose first activation this trigger
-- witnesses, gets a predecessor. a_story_worth_playing is
-- deferred outright (seventh hold review, 2026-12-06) and earns
-- from no activation at all. If the launch marker is missing,
-- the activation is treated as ambiguous (fail closed).
--
-- SERVER-RECORDED ASSOCIATION (sixth hold review, 2026-12-06;
-- DEFERRED by the seventh, 2026-12-06). a_story_worth_playing is
-- awarded from NOTHING in wave 1: the association below is
-- recorded as an AUDIT row only, and no author event is emitted
-- from it. The association is still written by THIS trigger at
-- genuine first activation: (source story, campaign,
-- initiating account). The initiating account is auth.uid() at
-- activation time -- the session user who caused the activation
-- through create_party_campaign / set_party_active_campaign. It
-- is NEVER campaigns.owner_id: the owner is the campaign's creator
-- and may not be the account that switched the party to it, and
-- campaigns.starter_id is a catalog id, not a user id at all
-- (fourth hold review, 2026-12-06). If auth.uid() is NULL (a
-- diagnostic SQL activation with no session), the starter is NULL
-- and no author event is emitted -- fail closed; the roster events
-- for the_story_continues still emit, because that badge needs
-- only the rosters, not the starter.
-- The source story is resolved deterministically: exactly ONE
-- stories row with source_story_id set may point at this campaign.
-- Zero copies means this is not a board start (no author). MORE
-- THAN ONE copy row means the source is ambiguous -- the trigger
-- emits no author event rather than picking one with an unordered
-- LIMIT 1 (sixth hold review, 2026-12-06). The old LIMIT 1 pick
-- is gone: it silently chose whichever copy row Postgres returned
-- first when a campaign had several.
-- the_story_continues is kept SEPARATE from the (deferred) author
-- award: the roster events carry author_id NULL and the
-- predecessor / new roster snapshot only. There is NO author
-- eve