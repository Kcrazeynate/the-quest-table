n_at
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
-- true in every row, and there must be 9 rows — a false here
-- stops Part 1 before it runs.
select fs.section, fs.candidates_hash as sealed_hash,
       fs.candidate_count as sealed_count,
       public.achievement_backfill_section_hash(fs.section) as hash_now,
       (select count(*) from public.achievement_backfill_candidates c where c.section =