EXCERPT — backfill Parts 0a–1 (lines 621–1620 of achievement-backfill-wave1.sql).
Sent for the static re-check the sixteenth reviewer offered: freeze, dry-run counts,
candidate builders (level/gold filters), section runner, begin/finish lifecycle.
Verbatim file text below this header; NOT part of the four-file submission.

-- PART 0a — FREEZE (run once; builds the fixed candidate set)
-- ============================================================================
-- Run the WHOLE block below, BEGIN through COMMIT, as one script:
-- the freeze reads the source tables in many statements, and only
-- the REPEATABLE READ transaction gives every section the SAME
-- snapshot. Running just the DO block (without the wrapper) loses
-- that guarantee: a row created mid-freeze could appear in some
-- sections and not others. One transaction: either the whole set
-- freezes or nothing does, so a failed freeze can simply be
-- re-run. Re-running after a successful freeze reports the existing
-- freeze and changes nothing — the seal row in
-- achievement_backfill_freeze proves the freeze happened even when
-- it found zero candidates (third hold review, 2026-12-06).

begin;
set transaction isolation level repeatable read;

do $do$
declare
  v_frozen_at timestamptz := now();
  v_n integer;
begin
  if exists (select 1 from public.achievement_backfill_freeze) then
    select frozen_at into v_frozen_at
      from public.achievement_backfill_freeze where id = 1;
    select count(*) into v_n
      from public.achievement_backfill_candidates;
    -- Sixth hold review (2026-12-06): a re-run reuses the seal
    -- only if the candidate table still hashes to the sealed
    -- value. A mismatch means the set was tampered with or
    -- rebuilt after the freeze -- refuse, do not silently
    -- consume a different set under an old seal. A seal with a
    -- NULL hash (older draft) binds nothing and is refused too.
    if (select candidates_hash from public.achievement_backfill_freeze where id = 1) is null
       or (select candidates_hash from public.achievement_backfill_freeze where id = 1)
          <> public.achievement_backfill_candidates_hash()
       or (select candidate_count from public.achievement_backfill_freeze where id = 1) <> v_n then
      raise exception 'backfill freeze: sealed hash/count does not match the candidate table (seal %, % rows now). The frozen set changed after the freeze; inspect before proceeding.',
        (select candidates_hash from public.achievement_backfill_freeze where id = 1), v_n;
    end if;
    -- Eighth hold review (2026-12-06): the per-section seal rows
    -- must also still match, and all eight expected sections must
    -- have one. A whole-set hash match with a swapped section
    -- digest — or a seal from before per-section digests existed
    -- (no freeze_sections rows) — must not be consumed silently.
    if (select count(*) from public.achievement_backfill_freeze_sections) <> 8
       or exists (
         select 1
           from public.achievement_backfill_freeze_sections fs
          where fs.candidates_hash <> public.achievement_backfill_section_hash(fs.section)
             or fs.candidate_count <> (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section))
       or exists (
         select 1
           from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                        ('story_published'), ('table_joined'),
                        ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section)
          where not exists (
            select 1 from public.achievement_backfill_freeze_sections fs
             where fs.section = e.section)) then
      raise exception 'backfill freeze: a sealed per-section digest is missing or no longer matches the candidate table. The frozen set changed after the freeze (or the seal predates per-section digests); inspect before proceeding.';
    end if;
    raise notice 'backfill freeze: candidate set already frozen at % (% rows, hash verified against the seal). Reusing it; preview/write/rerun all read this set.', v_frozen_at, v_n;
    return;
  end if;
  if exists (select 1 from public.achievement_backfill_candidates) then
    -- Candidates without a seal: a freeze from the older draft,
    -- which sealed on "candidates is non-empty" and could not seal
    -- an empty set. Do not build over it — inspect it first.
    raise notice 'backfill freeze: candidates exist but there is no freeze seal row. Refusing to rebuild over an unsealed set; inspect achievement_backfill_candidates first.';
    return;
  end if;

  -- 1. character_created (+ level / gold SNAPSHOT candidates for the
  --    same rows). character_created uses updated_at as created_at
  --    (characters has no created_at; ordering-only approximation).
  --    Gold / level are snapshots at freeze time (payload
  --    snapshot:true, from-value null): "this is true now".
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'character_created',
         'character:' || c.id::text,
         c.user_id, 'character_created',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'class', c.class, 'gold', coalesce(c.gold, 0),
           'level', coalesce(c.level, 1)),
         c.updated_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'level_snapshot',
         'level-snapshot:' || c.id::text,
         c.user_id, 'level_changed',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'snapshot', true, 'level_from', null, 'level_to', c.level),
         v_frozen_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
     and coalesce(c.level, 1) >= 5
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'gold_snapshot',
         'gold-snapshot:' || c.id::text,
         c.user_id, 'gold_gained',
         c.campaign_id, c.party_id, c.id,
         jsonb_build_object(
           'snapshot', true, 'gold_from', null, 'gold_to', c.gold),
         v_frozen_at, v_frozen_at
    from public.characters c
   where c.user_id is not null
     and left(coalesce(c.player, ''), 4) <> 'npc_'
     and coalesce(c.dismissed, false) = false
     and coalesce(c.gold, 0) >= 500
  on conflict (idempotency_key) do nothing;

  -- 2. spell_cast — OMITTED ENTIRELY (twelfth hold review,
  --    2026-12-07): first_spell earns from launch only. The
  --    cast log proves a cast happened, but character_changes
  --    has NO actor column — no user_id, no player slot at cast
  --    time — and the backfill assigned the row to the
  --    character's CURRENT user_id / current player slot. No
  --    supported lifecycle path changes characters.user_id
  --    after creation (the only user_id UPDATEs in the
  --    migrations are the one-off Phase 1 data fix that set
  --    legacy player-name rows to their owner), and no
  --    supported path converts a player character into an
  --    npc_* companion or back — but neither fact is provable
  --    from the surviving tables, and a privileged direct
  --    UPDATE could change either. The live trigger reads the
  --    owner AT CAST TIME (same transaction as the cast), which
  --    the backfill cannot replicate. Same precedent as
  --    questing / both_sides_of_the_screen / table_regular /
  --    the_story_continues: when history cannot prove the
  --    recipient, the section is omitted, not approximated —
  --    a permanent award must not mint on an assumption. Prod
  --    has 0 logged casts (Dec 6, 2026 snapshot), so omitting
  --    the section changes nobody's awards on prod; it removes
  --    the risk on any other database. The seal now expects
  --    EIGHT sections, not nine.

  -- 2. story_published.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'story_published',
         'story-published:' || s.id::text,
         s.owner_id, 'story_published',
         s.campaign_id, null, null,
         jsonb_build_object('story_id', s.id),
         coalesce(s.shared_at, s.updated_at), v_frozen_at
    from public.stories s
   where s.shared is true
  on conflict (idempotency_key) do nothing;

  -- 3. table_joined from party memberships. A party_members row
  --    proves the user joined that table (joining is the decided
  --    proxy for new_tables_new_friends). Tables a player left are
  --    missing and fail closed.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'table_joined',
         'table-joined:' || pm.party_id::text || ':' || pm.user_id::text,
         pm.user_id, 'table_joined',
         null, pm.party_id, null,
         jsonb_build_object('party_id', pm.party_id),
         pm.joined_at, v_frozen_at
    from public.party_members pm
  on conflict (idempotency_key) do nothing;

  -- 4. invite_accepted (partial — invite-table accepts only, AND
  --    only where the acceptance provably created the membership:
  --    campaign_invites.membership_created IS TRUE — the flag
  --    respond_campaign_invite sets from the party_members INSERT's
  --    actual row count (chunk-1 §5b; fourth hold review,
  --    2026-12-06). A timestamp comparison (joined_at >=
  --    responded_at) is NOT proof: two timestamps can be equal by
  --    coincidence or by a manual write, and the trigger cannot
  --    tell that from a real insert. Historical invites answered
  --    before the flag existed have membership_created NULL and
  --    are omitted — unprovable, never awarded on a guess. A
  --    member from before the invite, or a member who joined by
  --    code and then accepted, has membership_created FALSE and
  --    earns nothing.
  --    PARTY ATTRIBUTION OMITTED (fourteenth hold review,
  --    2026-12-07): the candidate used to take party_id from the
  --    campaign's association AT FREEZE TIME. That is not
  --    acceptance-time evidence: campaign_invites carries no
  --    party column, party_members.joined_at is a timestamp not
  --    linked to an invite, and campaigns.party_id CAN change —
  --    the Phase A backfill set it once (phase4-parties.sql),
  --    and no constraint forbids a privileged change, so no
  --    demonstration that it "cannot change" exists. The live
  --    trigger reads the party in the SAME transaction as the
  --    acceptance, so live events keep their party; the backfill
  --    cannot replicate that, so its party_id is NULL and the
  --    payload carries no party_id key. welcoming_table is a
  --    first_event on invite_accepted and never reads party_id,
  --    so no award changes. If a future migration records the
  --    party on the invite row, restore the attribution then.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'invite_accepted',
         'invite-accepted:' || i.id::text,
         i.from_user_id, 'invite_accepted',
         i.campaign_id, null, null,
         jsonb_build_object(
           'joiner_id', i.to_user_id::text,
           'campaign_id', i.campaign_id),
         i.responded_at, v_frozen_at
    from public.campaign_invites i
   where i.status = 'accepted'
     and i.from_user_id <> i.to_user_id
     and i.responded_at is not null
     and i.membership_created is true
  on conflict (idempotency_key) do nothing;

  -- 5. Reviews (both tables) + 5-star rating_received for story
  --    authors. rating_received is a candidate ONLY for a five-star
  --    rating, with the canonical live key
  --    'rating-story-5:<story>:<rater>'.
  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'review_submitted',
         'review-campaign:' || r.campaign_id::text || ':' || r.user_id::text,
         r.user_id, 'review_submitted',
         r.campaign_id, null, null,
         jsonb_build_object('campaign_id', r.campaign_id, 'rating', r.rating),
         r.created_at, v_frozen_at
    from public.campaign_ratings r
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'review_submitted',
         'review-story:' || r.story_id::text || ':' || r.user_id::text,
         r.user_id, 'review_submitted',
         null, null, null,
         jsonb_build_object('story_id', r.story_id, 'rating', r.rating),
         r.created_at, v_frozen_at
    from public.story_ratings r
  on conflict (idempotency_key) do nothing;

  insert into public.achievement_backfill_candidates
    (section, idempotency_key, user_id, event_type, campaign_id,
     party_id, character_id, payload, source_created_at, frozen_at)
  select 'rating_received',
         'rating-story-5:' || r.story_id::text || ':' || r.user_id::text,
         s.owner_id, 'rating_received',
         null, null, null,
         jsonb_build_object('story_id', r.story_id, 'rating', r.rating,
                            'rater_id', r.user_id::text),
         r.created_at, v_frozen_at
    from public.story_ratings r
    join public.stories s on s.id = r.story_id
   where r.rating = 5
     and s.owner_id is not null
     and s.owner_id <> r.user_id
  on conflict (idempotency_key) do nothing;

  -- 6. story_started -- OMITTED ENTIRELY (sixth hold review,
  --    2026-12-06). There is NO story_started candidate section.
  --    The live award for a_story_worth_playing now requires the
  --    server-recorded association in chunk-1
  --    achievement_story_activations (source story + campaign +
  --    INITIATING account, recorded at activation time). A copy
  --    row cannot prove who initiated the start: it says a story
  --    was copied to a campaign, and the old section inferred the
  --    starter from the campaign owner -- the exact inference the
  --    sixth hold review forbids. No historical row can
  --    reconstruct the initiating account, so no story copy is a
  --    backfill candidate for the author award, however strong
  --    its other evidence looks. DEFERRED (seventh hold review,
  --    2026-12-06): a_story_worth_playing earns from NO
  --    activation in wave 1 — the badge is inactive and no author
  --    event is emitted anywhere, live or backfilled.
  --    the_story_continues was already not backfilled (it needs
  --    start sequence and rosters at two moments); it stays
  --    live-only, roster-based, and separate from the author
  --    award.

  raise notice 'backfill freeze complete at %. Candidate set is fixed from here on; preview, write, and rerun all read these rows.', v_frozen_at;
  -- Per-section counts are read by PART 0 below; the freeze itself
  -- reports only the total so the NOTICE stays short.
  select count(*) into v_n from public.achievement_backfill_candidates;
  raise notice 'backfill freeze: % total candidates frozen.', v_n;
  -- Seal the freeze even when v_n is 0 (third hold review,
  -- 2026-12-06): an empty candidate set is still a frozen set, and
  -- a later re-run must refuse instead of rebuilding over changed
  -- source data. Sixth hold review (2026-12-06): the seal BINDS
  -- the candidate contents -- it stores the hash of the frozen
  -- set and its count, computed AFTER every section insert above,
  -- so Part 1 / Part 2 can prove the set they consume is the set
  -- that was frozen. A seal that only records a time cannot do
  -- that: candidates could be added, removed, or rebuilt under
  -- it and no check would notice.
  insert into public.achievement_backfill_freeze
    (id, frozen_at, candidates_hash, candidate_count)
  values (1, v_frozen_at,
          public.achievement_backfill_candidates_hash(), v_n);
  raise notice 'backfill freeze: seal hash % (% candidates).',
    public.achievement_backfill_candidates_hash(), v_n;
  -- Eighth hold review (2026-12-06): seal one digest per section
  -- alongside the whole-set seal — including empty sections
  -- (hash of the empty set, count 0), so an empty section is a
  -- sealed fact, not an absent one. run_backfill_section
  -- recomputes its digest from the rows it consumes and compares
  -- it to this row.
  insert into public.achievement_backfill_freeze_sections
    (section, candidates_hash, candidate_count)
  select e.section,
         public.achievement_backfill_section_hash(e.section),
         (select count(*) from public.achievement_backfill_candidates c where c.section = e.section)
    from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                 ('story_published'), ('table_joined'),
                 ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section);
  raise notice 'backfill freeze: per-section digests sealed (8 sections).';
end
$do$;

commit;

-- ============================================================================
-- PART 0 — DRY RUN COUNTS (read-only; run this after the freeze)
-- ============================================================================
-- Eligible counts come ONLY from the frozen candidate set — never
-- from a fresh read of the source tables, so the preview cannot
-- disagree with the write. Skip counts are live explanatory reads:
-- they say why a row did NOT become a candidate.

-- Freeze identity — read from the SEAL, not the candidates
-- (sixth hold review, 2026-12-06): the old query read
-- min(frozen_at) from the candidate table, which returns NO ROW
-- at all when the freeze found zero candidates. The seal row
-- exists even for an empty freeze, and it also carries the hash
-- the set was sealed with and the count it was sealed at.
-- candidates_now / hash_now must equal sealed_candidates /
-- candidates_hash: if they do not, the frozen set changed after
-- the freeze and Part 1 must not run until it is inspected.
select f.frozen_at, f.candidates_hash as sealed_hash,
       f.candidate_count as sealed_candidates,
       (select count(*) from public.achievement_backfill_candidates) as candidates_now,
       public.achievement_backfill_candidates_hash() as hash_now
  from public.achievement_backfill_freeze f where f.id = 1;

-- Per-section seal check (eighth hold review, 2026-12-06): every
-- section's sealed digest + count must match the live candidate
-- rows for that section. hash_matches / count_matches must be
-- true in every row, and there must be 8 rows — a false here
-- stops Part 1 before it runs.
select fs.section, fs.candidates_hash as sealed_hash,
       fs.candidate_count as sealed_count,
       public.achievement_backfill_section_hash(fs.section) as hash_now,
       (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section) as count_now,
       (fs.candidates_hash = public.achievement_backfill_section_hash(fs.section)) as hash_matches,
       (fs.candidate_count = (select count(*) from public.achievement_backfill_candidates c where c.section = fs.section)) as count_matches
  from public.achievement_backfill_freeze_sections fs order by fs.section;

-- Eligible candidates per section (frozen set).
select section, count(*) as candidates
  from public.achievement_backfill_candidates
 group by section order by section;

-- LIVE DIAGNOSTICS — NOT frozen counts (sixth hold review,
-- 2026-12-06). Everything below this line reads LIVE source
-- tables at the moment it is run. It is NOT the frozen set, it
-- does not come from the freeze, and it must NEVER be compared
-- against the frozen eligible counts above: the data may have
-- moved since the freeze, and a live count that disagrees with a
-- frozen count proves nothing except that time passed. These
-- queries explain, at read time, why a row did NOT become a
-- candidate (or, for the copy queries, why no story copy is a
-- candidate at all — the story_started section is omitted).
-- Skips by reason (what did NOT become a candidate, and why).
select 'skip_dismissed_characters' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and coalesce(dismissed, false) = true;

select 'skip_companion_characters' as source, count(*) as rows
  from public.characters
 where user_id is null
    or left(coalesce(player, ''), 4) = 'npc_';

select 'skip_self_invites' as source, count(*) as rows
  from public.campaign_invites
 where status = 'accepted'
   and from_user_id = to_user_id;

select 'skip_self_starts' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.owner_id = (select owner_id from public.stories
                      where id = s.source_story_id);

-- Accepted invites whose acceptance did NOT create the membership
-- (membership_created is false — the joiner was already a member,
-- or joined by code first — or NULL: answered before the flag
-- existed, or answered by a path that bypassed the RPC): no
-- candidate (fourth hold review, 2026-12-06: the proof is the
-- INSERT result flag, not a timestamp comparison).
select 'skip_invites_no_membership' as source, count(*) as rows
  from public.campaign_invites i
  join public.campaigns c on c.id = i.campaign_id
 where i.status = 'accepted'
   and i.from_user_id <> i.to_user_id
   and (i.responded_at is null
        or i.membership_created is not true);

-- Story copies (LIVE diagnostics only — the story_started section
-- is omitted entirely, sixth hold review, 2026-12-06, so these
-- counts explain an omission, not a per-copy eligibility rule:
-- no copy row can prove the initiating account, so no copy is a
-- candidate for any reason). A copy with no campaign behind it,
-- a campaign that was never activated, a pre-launch campaign,
-- or a starter who never sat at it would each ALSO have failed
-- the old section's gates — shown here so the omission is
-- visible, not silent.
select 'skip_copies_no_campaign' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.campaign_id is null;

select 'skip_copies_never_started' as source, count(*) as rows
  from public.stories s
  join public.campaigns c on c.id = s.campaign_id
 where s.source_story_id is not null
   and s.campaign_id is not null
   and c.first_started_at is null;

-- Story copies whose campaign was created BEFORE launch: the
-- activation is ambiguous even when §7 marked the campaign
-- started (fourth hold review, 2026-12-06) — a pre-launch mark
-- is pre-launch evidence, not proof this copy's story started at
-- a table after launch. Omitted as unsupported historical
-- candidates.
select 'skip_copies_prelaunch_ambiguous' as source, count(*) as rows
  from public.stories s
  join public.campaigns c on c.id = s.campaign_id
 where s.source_story_id is not null
   and s.campaign_id is not null
   and c.created_at < (select launched_at
                         from public.achievement_tracker_launch
                        where id = 1);

select 'skip_copies_starter_not_member' as source, count(*) as rows
  from public.stories s
 where s.source_story_id is not null
   and s.campaign_id is not null
   and not exists (
     select 1 from public.campaign_members cm
      where cm.campaign_id = s.campaign_id
        and cm.user_id = s.owner_id);

-- NOT backfilled at all (second hold review, 2026-12-06): Done
-- quests and completed campaigns credit nobody from history. These
-- counts are shown so the omission is visible, not silent.
select 'not_backfilled_quests_done' as source, count(*) as rows
  from public.quests q
 where q.status = 'Done';

select 'not_backfilled_campaigns_completed' as source, count(*) as rows
  from public.campaigns c
 where c.completed_at is not null;

select 'gold_below_500_no_snapshot' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(gold, 0) < 500;

select 'level_below_5_no_snapshot' as source, count(*) as rows
  from public.characters
 where user_id is not null
   and left(coalesce(player, ''), 4) <> 'npc_'
   and coalesce(dismissed, false) = false
   and coalesce(level, 1) < 5;

-- Candidates whose key is already recorded (live event or an earlier
-- backfill run). These will report as "skipped (already recorded)"
-- in Part 1 — idempotency information, not a failure.
select section, count(*) as already_recorded
  from public.achievement_backfill_candidates bc
 where exists (
   select 1 from public.achievement_events e
    where e.idempotency_key = bc.idempotency_key)
 group by section order by section;

-- ============================================================================
-- PART 1 — THE RUN (writes events + awards from the FROZEN set)
-- ============================================================================
-- WRITER PAUSE / DRAIN — READ THIS BEFORE ANYTHING BELOW
-- (sixth hold review, 2026-12-06; REQUIREMENT for the entire
-- Part 1 write phase, eleventh hold review, 2026-12-07).
-- Writer pause/drain is a REQUIREMENT for the whole Part 1
-- write phase (every section) AND for the Part 1c live-event
-- strict audit that follows it (fifteenth hold review,
-- 2026-12-07): the audit also writes awards, so it is an
-- award-writing path too, and it must run under the same
-- pause/drain — not after writers have resumed. Keep the
-- pause in force through the audit; only then run Part 2.
-- Not a per-section option and not a property of the runner.
-- Before opening a run, pause
-- live writers (or
-- run in a maintenance window) and drain in-flight transactions:
-- run the check below and proceed ONLY when it returns zero
-- rows -- no active session is writing achievements, quests,
-- campaigns, characters, invites, or ratings right now.
--   select pid, state, now() - xact_start as xact_age, query
--     from pg_stat_activity
--    where state <> 'idle' and xact_start is not null
--      and pid <> pg_backend_pid()
--      and query not like '%pg_stat_activity%';
-- If pause/drain cannot be established, DO NOT run the backfill
-- concurrently with live play. The per-section emitter lock
-- (below) orders advisory locks ONLY — it does NOT prevent
-- conflicts with live transactions that already hold source
-- rows, and it does NOT make a backfill safe against writers
-- who are changing the very rows the freeze was built from.
-- No section runs while any live writer is active. A rerun
-- after a failed run still needs the same drain, for the
-- entire write phase again.
-- PAUSE ATTESTATION (sixteenth hold review, 2026-12-07) — the
-- pause is a HARD GATE in the report, not a note: record it,
-- or acceptance refuses. (0) The attestation table is created
-- by the Part 1c DDL block — if that block has not been applied
-- yet when you pause, create the table now (idempotent; the
-- Part 1c block re-asserts the same definition and the RLS):
--   create table if not exists public.achievement_writer_pause_attestation (
--     id uuid primary key default gen_random_uuid(),
--     started_at timestamptz not null, ended_at timestamptz,
--     scope text not null default 'wave1-backfill', note text,
--     recorded_at timestamptz not null default now());
--   alter table public.achievement_writer_pause_attestation enable row level security;
--   revoke all on public.achievement_writer_pause_attestation from public, anon, authenticated;
-- (1) When writers are paused, BEFORE
-- opening the first run, insert the attestation row:
--   insert into public.achievement_writer_pause_attestation
--     (started_at, ended_at, scope, note)
--   values (now(), null, 'wave1-backfill', 'writers paused before Part 1');
-- (2) After the Part 1c audit passes, set its end:
--   update public.achievement_writer_pause_attestation
--      set ended_at = now() where ended_at is null and scope = 'wave1-backfill';
-- (3) Part 2 / verify_backfill_acceptance() requires that row
-- to cover [first run started_at, audit audited_at]. A second
-- pause (rerun, or a re-audit) gets its OWN attestation row;
-- the acceptance needs one row covering the whole span, so if
-- the pause lapsed and was re-established, record the interval
-- that actually covers it — do not back-date a row.
--
-- Run the section calls in order below. EACH SECTION IS ITS OWN
-- TRANSACTION -- run the statements below one at a time, as
-- separate SELECTs in autocommit; NEVER wrap Part 1 in
-- BEGIN ... COMMIT (sixth hold review, 2026-12-06). One global
-- recipient order across all sections in a single transaction
-- was the alternative, and it was rejected: it would hold the
-- emitter lock and every recipient lock for the whole backfill
-- while live play waited. Separate section transactions keep
-- each section's lock footprint small, and the run_id (below)
-- is what ties the sections together into one auditable run.
-- Each call reads ONLY the frozen candidate rows for its
-- section — never the source tables — so preview, write, and
-- rerun all agree on what was eligible.
-- STRICT EVALUATION (thirteenth hold review, 2026-12-07):
-- run_backfill_section calls the recorder with p_strict = true.
-- If any definition fails evaluating an event, the call RAISES
-- and the whole section transaction rolls back — the section
-- writes NO result row, so finish_backfill_run() can never mark
-- the run 'complete'. The operator must mark the run failed,
-- fix the cause, and re-run as a NEW run_id. A run that
-- completes proves NEWLY INSERTED events were evaluated
-- successfully in strict mode (fourteenth hold review,
-- narrowed, 2026-12-07): a failed first evaluation cannot hide
-- behind a duplicate-key skip, because the failed section
-- inserted nothing to skip. It does NOT prove that for
-- PRE-EXISTING keys, which the duplicate-key path returns
-- without reevaluating — those are covered by the separate
-- Part 1c strict audit, which must pass (latest audit for the
-- seal) before Part 2 acceptance. Live gameplay keeps
-- fail-soft behaviour (a warning, other definitions still
-- evaluate); only the backfill is strict.
-- Each call reports ACTUALS for that run: events this run inserted
-- (from the recorder's own {"inserted": ...} return — third hold
-- review, 2026-12-06, not from before/after key probes) and new
-- awards actually returned by record_achievement_event. Both
-- numbers are persisted in achievement_backfill_runs. "Skipped
-- (already recorded)" is idempotency information only, never the
-- headline.
-- Re-running Part 1 must report 0 inserted and 0 new awards FOR
-- THAT RUN in every section (fourth hold review, 2026-12-06;
-- per run_id by the sixth, 2026-12-06): judge it by the rows
-- that rerun's run_id writes to achievement_backfill_runs —
-- inserted_events = 0 AND new_awards = 0 in EVERY section of
-- THAT run. Skipped (already recorded) MAY be nonzero on a
-- rerun; that is the expected idempotency signal, not a failure.
-- Do NOT judge a rerun by summing across run_ids, and do NOT
-- compare a rerun's totals against the first run's totals to
-- derive anything: each run is judged by its own rows only.
-- If any call fails, mark the run failed (see
-- finish_backfill_run below), fix it, and re-run as a NEW run:
-- finished sections insert nothing the second time. A call
-- before the freeze seal exists raises instead of running
-- (run_backfill_section requires the seal AND an open run under
-- the explicit run_id). A run that recovers work a failed run
-- already committed is a RECOVERY run, not an idempotency
-- rerun: judge it by first + recovery inserted sums equalling
-- the sealed counts, not by the rerun's zeros. And inserted
-- counts alone need not equal the sealed counts: a section
-- whose candidates already had recorded keys legitimately
-- inserts fewer than the sealed count, with the rest skipped
-- (fifteenth hold review, 2026-12-07).

-- Backfill-only tooling. Security definer (it writes events), but
-- NOT granted to any role: only the database owner running this file
-- can execute it. A browser caller must never be able to run the
-- backfill.
    -- SEVENTH HOLD REVIEW (2026-12-06): this function takes the run id
    -- EXPLICITLY (p_run_id) instead of picking the newest 'running'
    -- run. The old LIMIT 1 pick could attribute a section to the wrong
    -- run whenever two runs existed. It also pins the sealed snapshot:
    -- the section re-verifies the CURRENT seal row against the run's
    -- recorded freeze_hash + candidate_count + freeze_frozen_at AND
    -- recomputes the digest — it consumes the same frozen set the run
    -- was opened against, not whatever the seal says today.
    -- EIGHTH HOLD REVIEW (2026-12-06): the seventh-hold checks ran
    -- as separate statements before the candidate query opened, so
    -- the verification did not cover what the section consumed, and
    -- the 'running' check could pass while another operator marked
    -- the run failed. Now the section (a) holds the run row
    -- FOR UPDATE for its whole duration — finish/mark-failed blocks
    -- on that lock, and the section blocks on a run another
    -- operator already holds, so the status the section checked is
    -- the status it runs under; (b) pins the candidate table with
    -- a SHARE lock, so no writer can change the set mid-section;
    -- (c) materializes its section's rows ONCE into a temp
    -- snapshot — the single locked read, pinned at section start —
    -- and loops over THAT, never the live table; (d) recomputes
    -- the digest FROM THE CONSUMED (temp) ROWS and compares it to
    -- the per-section digest sealed at freeze time
    -- (achievement_backfill_freeze_sections). Any mismatch raises
    -- instead of consuming a different set under an old seal.
    create or replace function public.run_backfill_section(p_run_id uuid, p_section text)
    returns void
    language plpgsql
    security definer
    set search_path = ''
    as $function$
    declare
      v_c record;
      v_result jsonb;
      v_inserted integer := 0;
      v_new_awards integer := 0;
      v_skipped integer := 0;
      v_run record;
      v_seal record;
      v_section_seal record;
      v_consumed_hash text;
      v_consumed_count integer;
    begin
      -- EXPLICIT RUN, PINNED SNAPSHOT (seventh hold review,
      -- 2026-12-06; serialized by the eighth, 2026-12-06): the run
      -- must exist and be 'running' — no newest-run guess. The run
      -- row is locked FOR UPDATE and HELD for the whole section:
      -- finish_backfill_run / a mark-failed takes the same lock,
      -- so a section can no longer pass the 'running' check while
      -- another operator marks the run failed — either the section
      -- holds the lock first (finish waits, then sees this
      -- section's committed result row) or finish holds it first
      -- (marks failed, commits, and this section then raises on
      -- the status it reads under the lock).
      if p_run_id is null then
        raise exception 'backfill %: run_backfill_section requires an explicit run_id — pass the id begin_backfill_run() was opened with.', p_section;
      end if;
      select run_id, status, freeze_hash, candidate_count, freeze_frozen_at
        into v_run
        from public.achievement_backfill_run_log
       where run_id = p_run_id
         for update;
      if not found then
        raise exception 'backfill %: no run % — call begin_backfill_run() with this run_id first.', p_section, p_run_id;
      end if;
      if v_run.status <> 'running' then
        raise exception 'backfill %: run % is % (not running) — sections only run under an open run.', p_section, p_run_id, v_run.status;
      end if;
      -- PIN THE CANDIDATE TABLE (eighth hold review, 2026-12-06):
      -- SHARE mode blocks concurrent INSERT / UPDATE / DELETE on
      -- the frozen set for this section's duration while still
      -- allowing reads. The seal verification below and the
      -- snapshot read after it therefore see one stable set, not
      -- a set that changed between two statements.
      lock table public.achievement_backfill_candidates in share mode;
      select frozen_at, candidates_hash, candidate_count
        into v_seal
        from public.achievement_backfill_freeze where id = 1;
      if not found then
        raise exception 'backfill %: no freeze seal row — run PART 0a (FREEZE) before PART 1.', p_section;
      end if;
      if v_seal.candidates_hash is null
         or v_seal.candidates_hash <> public.achievement_backfill_candidates_hash() then
        raise exception 'backfill %: sealed hash does not match the candidate table — the frozen set changed after the freeze.', p_section;
      end if;
      if v_seal.candidates_hash <> v_run.freeze_hash
         or v_seal.candidate_count <> v_run.candidate_count
         or v_seal.frozen_at is distinct from v_run.freeze_frozen_at then
        raise exception 'backfill %: the seal no longer matches the snapshot run % was opened against (hash/count/freeze time) — the frozen set was re-sealed after this run opened.', p_section, p_run_id;
      end if;
      -- PER-SECTION SEAL (eighth hold review, 2026-12-06): the
      -- sealed digest + count for THIS section. A section whose
      -- seal row is missing (a freeze from before per-section
      -- digests) refuses rather than running unsealed.
      select candidates_hash, candidate_count
        into v_section_seal
        from public.achievement_backfill_freeze_sections
       where section = p_section;
      if not found then
        raise exception 'backfill %: no sealed per-section digest — the freeze predates per-section seals; re-freeze before running.', p_section;
      end if;
      -- SINGLE LOCKED READ (eighth hold review, 2026-12-06): the
      -- section's rows are materialized ONCE into a temp snapshot
      -- (dropped at commit), in recipient lock order. Everything
      -- below — the digest recompute and the consumption loop —
      -- reads this snapshot, never the live candidate table, so
      -- the verification and the consumption cannot disagree
      -- about what was consumed.
      drop table if exists pg_temp.backfill_section_snapshot;
      create temp table pg_temp.backfill_section_snapshot on commit drop as
      select section, idempotency_key, user_id, event_type,
             campaign_id, party_id, character_id, payload,
             source_created_at
        from public.achievement_backfill_candidates
       where section = p_section
       order by user_id, source_created_at, idempotency_key;
      -- DIGEST FROM THE CONSUMED ROWS (eighth hold review,
      -- 2026-12-06): recompute the section digest over the temp
      -- snapshot — the rows this section is about to consume —
      -- in the canonical line format (see
      -- achievement_backfill_section_hash) and compare it, and
      -- the row count, to the sealed per-section values. A
      -- mismatch raises instead of consuming a different set.
      select md5(coalesce(string_agg(x, chr(10) order by x), ''))
        into v_consumed_hash
        from (select section || '|' || idempotency_key || '|' || user_id::text
                   || '|' || event_type
                   || '|' || coalesce(campaign_id::text, '')
                   || '|' || coalesce(party_id::text, '')
                   || '|' || coalesce(character_id::text, '')
                   || '|' || payload::text
                   || '|' || to_char(source_created_at at time zone 'UTC',
                                     'YYYY-MM-DD"T"HH24:MI:SS.US') as x
                from pg_temp.backfill_section_snapshot) s;
      select count(*)::integer into v_consumed_count
        from pg_temp.backfill_section_snapshot;
      if v_consumed_hash <> v_section_seal.candidates_hash
         or v_consumed_count <> v_section_seal.candidate_count then
        raise exception 'backfill %: consumed snapshot does not match the sealed per-section digest (hash % / % rows consumed, sealed % / % rows) — the frozen set changed after the freeze.', p_section, v_consumed_hash, v_consumed_count, v_section_seal.candidates_hash, v_section_seal.candidate_count;
      end if;
      -- EMITTER LOCK FIRST (sixth hold review, 2026-12-06): this
      -- section takes the emitter lock before its first per-user
      -- lock, so sections serialize against each other on
      -- advisory locks. This is NOT a substitute for the
      -- pause/drain requirement (eleventh hold review,
      -- 2026-12-07): a live transaction that already holds
      -- source rows can still conflict with a section, which
      -- is why Part 1 runs only after the drain check returns
      -- zero rows, for the entire write phase.
      perform public.achievement_acquire_emitter_lock();
      -- RECIPIENT LOCK ORDER (fourth hold review, 2026-12-06): rows are
      -- processed in ascending user_id order (then source time within
      -- a user), NOT in source timestamp order. record_achievement_event
      -- takes a per-user advisory lock, and live emitters take those
      -- locks in ascending user_id order for the whole transaction —
      -- the backfill runner must take them in the same order, so
      -- sections take per-user locks in the same order live
      -- emitters do. This orders advisory locks only; it does
      -- NOT make running alongside live writers safe (eleventh
      -- hold review, 2026-12-07) — Part 1 requires the
      -- pause/drain. source_created_at is only the tiebreak within one user,
      -- where order cannot deadlock (one lock, re-entrant). The
      -- snapshot was materialized in this order, but the loop
      -- re-asserts it with its own ORDER BY: a bare SELECT from
      -- the temp table does not guarantee insertion order, and
      -- the recipient lock order is load-bearing here.
      for v_c in
        select * from pg_temp.backfill_section_snapshot
         order by user_id, source_created_at, idempotency_key
      loop
        -- Inserted-ness comes from the recorder's own return value
        -- (third hold review, 2026-12-06), NOT from before/after
        -- idempotency-key probes: a before/after probe counts a key,
        -- not this call, and a concurrent insert between the two
        -- probes would be misattributed to this run. The recorder
        -- returns {"inserted": bool, "awards": [...]}; a duplicate key
        -- reports inserted=false with no awards.
        -- STRICT MODE (thirteenth hold review, 2026-12-07): the
        -- backfill passes p_strict = true, so a definition
        -- evaluation failure RAISES instead of becoming a
        -- warning. The section transaction rolls back whole —
        -- no result row, no partial events — and the run can
        -- never complete clean until the failure is fixed and
        -- the section re-run as a new run. Live gameplay keeps
        -- fail-soft (p_strict = false, the default). A
        -- duplicate-key skip on rerun is safe only because a
        -- failed section inserted nothing: skipped rows are
        -- events whose first recording evaluated successfully.
        -- COMPLETION CLAIM, NARROWED (fourteenth hold review,
        -- 2026-12-07): a complete run proves NEWLY INSERTED
        -- events were evaluated successfully in strict mode. It
        -- does NOT prove that for PRE-EXISTING keys: a live event
        -- could already exist after a fail-soft evaluation warned
        -- and skipped a definition, and the backfill's duplicate-
        -- key path returns it without reevaluating. Those events
        -- are covered by the SEPARATE live-events strict audit
        -- (Part 1c, audit_live_events_strict), which must PASS
        -- before Part 2 acceptance — the run's completion claim
        -- is "newly inserted events evaluated successfully;
        -- pre-existing keys were not re-evaluated by this run".
        v_result := public.record_achievement_event(
          v_c.user_id, v_c.event_type,
          v_c.campaign_id, v_c.party_id, v_c.character_id,
          v_c.payload, v_c.idempotency_key,
          v_c.source_created_at, 'backfill', true);
        if coalesce((v_result ->> 'inserted')::boolean, false) then
          v_inserted := v_inserted + 1;
        else
          v_skipped := v_skipped + 1;
        end if;
        v_new_awards := v_new_awards
          + coalesce(jsonb_array_length(v_result -> 'awards'), 0);
      end loop;
      -- One result row per (run_id, section): the unique index on
      -- achievement_backfill_runs (run_id, section) makes a second
      -- call for the same section in the same run RAISE instead of
      -- silently adding a row a count-based finish could mistake
      -- for a different section (seventh hold review, 2026-12-06).
      insert into public.achievement_backfill_runs
        (run_id, section, inserted_events, new_awards, skipped)
      values (p_run_id, p_section, v_inserted, v_new_awards, v_skipped);
      raise notice 'backfill % (run %): % events inserted, % new awards, % skipped (already recorded)',
        p_section, p_run_id, v_inserted, v_new_awards, v_skipped;
    end;
    $function$;

    drop function if exists public.run_backfill_section(text);
    revoke all on function public.run_backfill_section(uuid, text)
      from public, anon, authenticated;

-- Run lifecycle (sixth hold review, 2026-12-06; explicit run id
-- by the seventh, 2026-12-06). begin opens ONE run and returns its
-- run_id; finish closes it. A run is the unit Part 2 reports and
-- the rerun criterion is judged by. begin refuses when the seal is
-- missing, when the sealed hash is NULL (older draft) or no longer
-- matches the candidate table, or when another run is still
-- 'running' (two runs must never consume the same frozen set
-- concurrently). finish marks the run 'complete' only when every
-- DISTINCT expected section has a row under that run_id -- a run
-- that stopped halfway is 'failed', never silently 'complete',
-- and a rerun is a NEW run_id.
    create or replace function public.begin_backfill_run(p_run_id uuid)
    returns uuid
    language plpgsql
    security definer
    set search_path = ''
    as $function$
    declare
      v_hash text;
      v_n integer;
      v_frozen_at timestamptz;
    begin
      if p_run_id is null then
        raise exception 'backfill: begin_backfill_run requires an explicit run_id — generate one (e.g. gen_random_uuid()) and pass it to every call in the run.';
      end if;
      if exists (select 1 from public.achievement_backfill_run_log where run_id = p_run_id) then
        raise exception 'backfill: run_id % already exists — generate a fresh id for a new run.', p_run_id;
      end if;
      if not exists (select 1 from public.achievement_backfill_freeze where id = 1) then
        raise exception 'backfill: no freeze seal row — run PART 0a (FREEZE) before PART 1.';
      end if;
      -- FREEZE-ROW LOCK (sixteenth hold review, 2026-12-07):
      -- FOR UPDATE holds the seal row for this call, so a
      -- concurrent re-seal cannot slip between the hash check
      -- below and the run_log insert in THIS call. It does NOT
      -- protect across calls (each call is its own transaction,
      -- so the lock is released when begin returns) — the
      -- cross-call protection is still the pinned-values check
      -- in run_backfill_section, which refuses a run whose
      -- pinned seal no longer matches. Low risk, honestly scoped.
      select candidates_hash, candidate_count, frozen_at into v_hash, v_n, v_frozen_at
        from public.achievement_backfill_freeze where id = 1 for update;
      if v_hash is null or v_hash <> public.achievement_backfill_candidates_hash() then
        raise exception 'backfill: sealed hash does not match the candidate table — the frozen set changed after the freeze.';
      end if;
      if exists (select 1 from public.achievement_backfill_run_log where status = 'running') then
        raise exception 'backfill: another run is still running — finish or fail it before opening a new one.';
      end if;
      insert into public.achievement_backfill_run_log
        (run_id, status, freeze_hash, candidate_count, freeze_frozen_at)
      values (p_run_id, 'running', v_hash, v_n, v_frozen_at);
      raise notice 'backfill run % opened (sealed hash %, % candidates, frozen %).', p_run_id, v_hash, v_n, v_frozen_at;
      return p_run_id;
    end;
    $function$;

    drop function if exists public.begin_backfill_run();
    revoke all on function public.begin_backfill_run(uuid)
      from public, anon, authenticated;

    create or replace function public.finish_backfill_run(p_run_id uuid, p_failed boolean default false)
    returns void
    language plpgsql
    security definer
    set search_path = ''
    as $function$
    declare
      v_sections integer;
      v_missing text;
      v_status text;
    begin
      if p_run_id is null then
        raise exception 'finish_backfill_run requires a run_id (the value begin_backfill_run() was opened with).';
      end if;
      -- SERIALIZE WITH SECTIONS (eighth hold review, 2026-12-06):
      -- hold the run row FOR UPDATE for the whole finish. A
      -- section in flight holds the same lock, so finish blocks
      -- until that section commits (and then sees its result row)
      -- instead of marking the run complete/failed underneath it;
      -- and a section that starts after finish holds the lock
      -- sees the finished status and raises.
      -- REJECT UNKNOWN / NON-RUNNING IDS (ninth hold review,
      -- 2026-12-06): the old code locked nothing for a missing
      -- run row and let the distinct-section check raise for a
      -- complete path — but the mark-failed path UPDATEd
      -- ... WHERE status = 'running' and then printed a success
      -- NOTICE after updating ZERO rows, so a finish call
      -- against a typo'd or already-finished run id looked like
      -- a pass. A finish must name a run that exists AND is
      -- still 'running', or it raises here, before either
      -- branch runs.
      select status into v_status
        from public.achievement_backfill_run_log
       where run_id = p_run_id for update;
      if v_status is null then
        raise exception 'backfill: unknown run_id % — no such run was ever opened; call begin_backfill_run() with a fresh id first.', p_run_id;
      end if;
      if v_status <> 'running' then
        raise exception 'backfill: run % is % (not running) — finish can only close an open run.', p_run_id, v_status;
      end if;
      -- DISTINCT sections (seventh hold review, 2026-12-06): the old
      -- check counted ROWS, so eight rows for one section and none for
      -- another passed as complete. Count distinct sections, then
      -- prove the SET is exactly the eight expected ones — a duplicate
      -- section result cannot hide an omitted section any more (the
      -- unique index on (run_id, section) already prevents the
      -- duplicate row from existing; this is the belt).
      select count(distinct section)::integer into v_sections
        from public.achievement_backfill_runs where run_id = p_run_id;
      if p_failed then
        update public.achievement_backfill_run_log
           set status = 'failed', completed_at = now()
         where run_id = p_run_id and status = 'running';
        raise notice 'backfill run % marked failed (% distinct section rows). Re-run as a NEW run.', p_run_id, v_sections;
        return;
      end if;
      select string_agg(e.section, ', ' order by e.section) into v_missing
        from (values ('character_created'), ('level_snapshot'), ('gold_snapshot'),
                     ('story_published'), ('table_joined'),
                     ('invite_accepted'), ('review_submitted'), ('rating_received')) as e(section)
       where not exists (
         select 1 from public.achievement_backfill_runs r
          where r.run_id = p_run_id and r.section = e.section);
      if v_sections <> 8 or v_missing is not null then
        raise exception 'backfill run % has % distinct sections, expected 8; missing: % — it stopped halfway; mark it failed with finish_backfill_run(%, true) instead of completing it.', p_run_id, v_sections, coalesce(v_missing, '(none — duplicate rows?)'), p_run_id;
      end if;
      update public.achievement_backfill_run_log
         set status = 'complete', completed_at = now()
       where run_id = p_run_id and status = 'running';
      raise notice 'backfill run % complete (8 distinct sections).', p_run_id;
    end;
    $function$;

revoke all on function public.finish_backfill_run(uuid, boolean)
  from public, anon, authenticated;

-- ===========================================================================
