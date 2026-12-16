nt in wave 1 (seventh hold review, 2026-12-06): a roster
-- event can never earn a_story_worth_playing, and no other
-- story_started event carries author_id, so the evaluator's
-- story_worth_playing branch — inert while the definition is
-- inactive — can never count one.
--
-- ELIGIBLE PREDECESSOR (second hold review, 2026-12-06). The
-- predecessor is the campaign that was active IMMEDIATELY before
-- this switch (old.active_campaign_id) -- not "the latest completed
-- campaign at the party". An unfinished story saved in between must
-- not let an older completion stand in for it. The predecessor must
-- be completed (completed_at not null) at trigger time; in the 'end'
-- flow the old campaign's completed_at is set to now() in this same
-- transaction (now() is the transaction start), so the check sees it.
-- The predecessor's roster + roles come from its
-- campaign_completion_snapshots row, written at completion time --
-- never from live campaign_members, so members leaving or joining
-- between the completion and this start cannot rewrite history. If
-- no snapshot row exists (the predecessor completed before the
-- tracker launched), the start is still recorded (for the roster
-- record) but the predecessor fields stay empty and
-- the_story_continues cannot fire: fail closed.
-- The payload is a SNAPSHOT taken at trigger time. The evaluator
-- reads only this payload -- it never re-reads campaigns /
-- campaign_members, so later membership changes cannot rewrite
-- history.
-- LOCK ORDER (seventh hold review, 2026-12-06): the roster is
-- locked in ascending user_id order BEFORE the first event is
-- recorded, via achievement_lock_recipients() -- emitter lock
-- first, then every recipient. There is no author event any more
-- (deferred), so the roster IS the whole recipient list. In the
-- end-and-switch transaction the completion emitter already holds
-- the emitter lock, so this re-acquires it (re-entrant); and the
-- source-row locks (party, old campaign, new campaign) were all
-- taken by the start RPC's pre-lock (§5c) before either emitter
-- fired, so the first_started_at UPDATE above runs on an
-- already-locked row.
-- CANONICAL AUTHOR-EVENT KEY — RETIRED (seventh hold review,
-- 2026-12-06). The sixth-hold design gave the author event the
-- canonical key 'story-copy:<source>:<campaign>' in both paths so
-- the two paths deduped to one event. That dedup fixed the
-- double-count, but it did not fix the PROOF: a copy row still
-- does not prove the initiator selected that story. So there is
-- no author event at all in wave 1, and no 'story-copy:' key is
-- emitted anywhere in this chunk (the §6 post-check asserts it).
-- When the badge returns, the start flow must bind source story
-- + campaign + initiator at start time, and the key for that
-- bound association should be defined then — do not resurrect
-- the copy-keyed event without that binding.
create or replace function public.trg_achievement_story_started()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_rec record;
  v_key text;
  -- INITIATING account (sixth hold review, 2026-12-06): auth.uid()
  -- at activation time. campaigns.owner_id is the creator, NOT
  -- the initiator, and campaigns.starter_id is a catalog id --
  -- neither may go in the payload as starter_id: the evaluator
  -- compares payload starter_id against user ids to exclude
  -- self-starts, and a catalog id would never match, so an author
  -- starting their own story would wrongly earn
  -- a_story_worth_playing (fourth hold review, 2026-12-06).
  v_starter_user uuid;
  v_source uuid;
  v_author uuid;
  v_copy_count integer;
  v_pred uuid;
  v_pred_completed timestamptz;
  v_pred_members jsonb;
  v_pred_roles jsonb;
  v_new_members jsonb;
  v_overlap integer;
  v_already_started boolean;
  v_launched_at timestamptz;
  v_created_at timestamptz;
  v_ambiguous boolean;
begin
  if new.active_campaign_id is null then
    return new;
  end if;
  if old.active_campaign_id is not distinct from new.active_campaign_id then
    return new;
  end if;
  -- Resume check FIRST: a campaign that already started at this
  -- table is being switched back to. No event, no award.
  select exists (
    select 1 from public.campaigns
     where id = new.active_campaign_id
       and first_started_at is not null)
    into v_already_started;
  if coalesce(v_already_started, false) then
    return new;
  end if;
  -- Genuine start: mark it, so a later switch back is a resume.
  update public.campaigns
     set first_started_at = now()
   where id = new.active_campaign_id
     and first_started_at is null;
  -- AMBIGUOUS PRE-LAUNCH ACTIVATION (third hold review, 2026-12-06,
  -- extended by the fourth, 2026-12-06, to story_worth_playing):
  -- a campaign created before the tracker launched, with
  -- first_started_at still NULL (section 7 found no evidence for it),
  -- may already have started before launch. The write path cannot
  -- prove this activation is a genuine first start, so the
  -- predecessor lookup below is skipped for it AND the author is
  -- blanked: the start is still recorded (so the members'
  -- story_continues state is visible) but with NO predecessor, so
  -- the_story_continues cannot fire from it.
  -- a_story_worth_playing is deferred outright (seventh hold
  -- review, 2026-12-06) and earns from no activation at all.
  -- Only a post-launch campaign, whose first activation this
  -- trigger witnesses, gets a predecessor. A missing launch
  -- marker fails closed (ambiguous).
  select launched_at into v_launched_at
    from public.achievement_tracker_launch where id = 1;
  select created_at into v_created_at
    from public.campaigns where id = new.active_campaign_id;
  v_ambiguous := v_launched_at is null
    or v_created_at is null
    or v_created_at < v_launched_at;
  -- Initiating account: the session user who caused this activation.
  -- NULL when the activation was made with no session (diagnostic
  -- SQL): the author award fails closed, the roster events do not.
  v_starter_user := auth.uid();
  -- Source resolution -- deterministic, never LIMIT 1 (sixth hold
  -- review, 2026-12-06). Exactly one copy row proves the source;
  -- zero means no board start; more than one means the source is
  -- ambiguous and no author event may fire from this activation.
  -- Skipped entirely for an ambiguous pre-launch activation: the
  -- author is blanked there regardless of what the copy rows say.
  v_source := null;
  v_author := null;
  if not v_ambiguous then
    select count(*)::integer into v_copy_count
      from public.stories
     where campaign_id = new.active_campaign_id
       and source_story_id is not null;
    if v_copy_count = 1 then
      select source_story_id into v_source
        from public.stories
       where campaign_id = new.active_campaign_id
         and source_story_id is not null;
      select owner_id into v_author
        from public.stories where id = v_source;
    elsif v_copy_count > 1 then
      raise warning 'achievements: % copy rows for campaign %; author left unrecorded (ambiguous source; badge deferred).',
        v_copy_count, new.active_campaign_id;
    end if;
  end if;
  -- The audit row records no author for a self-start or an
  -- unprovable starter: the author starting their own story is not
  -- "other people starting your story", and a NULL starter cannot
  -- prove the starter is someone else. No award rides on this row
  -- in wave 1 — the badge is deferred — but the audit row keeps
  -- the association honest for when it returns.
  if v_author is not null
     and (v_starter_user is null or v_author = v_starter_user) then
    v_author := null;
  end if;
  -- The predecessor is the campaign active immediately before this
  -- switch. Anything else is not "the story we just finished".
  -- Skipped entirely for an ambiguous pre-launch activation (above):
  -- v_pred stays null and the_story_continues cannot fire.
  v_pred := null;
  v_pred_members := '[]'::jsonb;
  v_pred_roles := '{}'::jsonb;
  v_overlap := 0;
  if not v_ambiguous then
  v_pred := old.active_campaign_id;
  if v_pred is not null and v_pred <> new.active_campaign_id then
    select completed_at into v_pred_completed
      from public.campaigns where id = v_pred;
    if v_pred_completed is not null then
      select member_ids, roles into v_pred_members, v_pred_roles
        from public.campaign_completion_snapshots
       where campaign_id = v_pred;
      if not found then
        -- Completed before the tracker existed: no snapshot, so no
        -- provable roster. The start below is still recorded, but
        -- the predecessor fields stay empty and
        -- the_story_continues cannot fire.
        v_pred := null;
        v_pred_members := '[]'::jsonb;
        v_pred_roles := '{}'::jsonb;
      end if;
    else
      -- The previous story was saved, not finished: no eligible
      -- predecessor. The start is still recorded; story_continues
      -- cannot fire.
      v_pred := null;
    end if;
  else
    v_pred := null;
  end if;
  end if;
  -- New roster at start time, from party_members (correct on both
  -- start paths -- see the header comment above).
  select coalesce(jsonb_agg(user_id order by user_id), '[]'::jsonb)
    into v_new_members
    from public.party_members
   where party_id = new.id;
  if v_pred is not null then
    -- Overlap counts PEOPLE at the table, DM included: a duo of
    -- player + DM must be able to earn it. Roster intersection is
    -- snapshot (predecessor) against live-at-start (new roster).
    select count(*)::integer into v_overlap
      from jsonb_array_elements_text(v_pred_members) as pm(uid)
     where pm.uid in (
       select user_id::text from public.party_members
        where party_id = new.id);
  end if;
  -- Server-recorded association (sixth hold review, 2026-12-06;
      -- AUDIT ONLY since the seventh, 2026-12-06): one row per
      -- campaign, written here at genuine first activation. No trigger
      -- reads starter_user_id from this row to emit anything any more
      -- (the copy trigger is removed); the row is the audit trail of
      -- what the activation looked like, for the day the deferred
      -- badge returns with a start-flow binding. On conflict (a row
      -- already exists -- cannot happen on a genuine first start, the
      -- resume check returns first) the existing row is left alone,
      -- never overwritten.
      insert into public.achievement_story_activations
        (campaign_id, party_id, starter_user_id, activated_at,
         source_story_id, author_id)
      values
        (new.active_campaign_id, new.id, v_starter_user, now(),
         v_source, v_author)
      on conflict (campaign_id) do nothing;
      -- LOCK ORDER (seventh hold review, 2026-12-06): the roster is
      -- the whole recipient list — there is no author event any more
      -- (deferred). Emitter lock first, then every roster member
      -- ascending, BEFORE the first event is recorded. In the
      -- end-and-switch transaction the completion emitter already
      -- holds the emitter lock, so this re-acquires it (re-entrant).
      perform public.achievement_lock_recipients(
        array(select user_id from public.party_members
               where party_id = new.id order by user_id));
      -- ROSTER ONLY (seventh hold review, 2026-12-06). Every roster
      -- member gets one roster event (author_id NULL — the roster
      -- event is for the_story_continues only). The author — on the
      -- roster or off it — gets NO event: a_story_worth_playing is
      -- deferred, and no copy row proves the initiator selected that
      -- story. An on-roster author therefore gets exactly the same
      -- single roster event as everyone else.
      for v_rec in
        select user_id from public.party_members
         where party_id = new.id
         order by user_id
      loop
        v_key := 'story-start:' || new.id::text
          || ':' || new.active_campaign_id::text
          || ':' || v_rec.user_id::text;
        perform public.record_achievement_event(
          v_rec.user_id, 'story_started',
          new.active_campaign_id, new.id, null,
          jsonb_build_object(
            'campaign_id', new.active_campaign_id,
            'party_id', new.id,
            'predecessor_campaign_id', v_pred,
            'predecessor_members', v_pred_members,
            'predecessor_roles', v_pred_roles,
            'new_members', v_new_members,
            'overlap', v_overlap,
            'starter_id', v_starter_user::text,
            'author_id', null::text,
            'source_story_id', v_source),
          v_key);
      end loop;
      return new;
end;
$function$;

drop trigger if exists achievements_story_started on public.parties;
create trigger achievements_story_started
  after update of active_campaign_id on public.parties
  for each row execute function public.trg_achievement_story_started();

-- --- Table joins -------------------------------------------------------------
create or replace function public.trg_achievement_table_joined()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform public.record_achievement_event(
    new.user_id, 'table_joined',
    null, new.party_id, null,
    jsonb_build_object('party_id', new.party_id),
    'table-joined:' || new.party_id::text || ':' || new.user_id::text);
  return 