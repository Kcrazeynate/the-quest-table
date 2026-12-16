      -- Q4 LOCKED, snapshot-based: everything comes from this
        -- story_started event's own payload (predecessor roster and
        -- new roster snapshotted at trigger time). No live reads of
        -- campaigns / campaign_members here.
        -- "Players" means people at the table, DM included: a duo of
        -- player + DM must be able to earn it.
        v_ok := (v_ev.payload ->> 'predecessor_campaign_id') is not null
          and coalesce(public.achievement_safe_int(v_ev.payload, 'overlap'), 0) >= 2
          and (v_ev.payload -> 'predecessor_members') ? v_ev.user_id::text
          and (v_ev.payload -> 'new_members') ? v_ev.user_id::text;
      elsif v_def.state_rule = 'story_worth_playing' then
        -- Another player started one of my published stories.
        -- INERT IN WAVE 1 (seventh hold review, 2026-12-06): the
        -- definition is inactive and no author event is emitted
        -- anywhere, so this branch can never award. It is kept
        -- (not deleted) so the rule survives for the day the badge
        -- returns with a start-flow binding. The sixth-hold
        -- design counted canonical author events (key
        -- 'story-copy:<source>:<campaign>'); roster events carry
        -- author_id NULL and can never count here.
        select count(distinct (e.payload ->> 'campaign_id'))::integer
          into v_count
          from public.achievement_events e
         where e.user_id = v_ev.user_id
           and e.event_type = 'story_started'
           and e.payload ->> 'author_id' = v_ev.user_id::text
           and e.payload ->> 'starter_id' is distinct from v_ev.user_id::text;
        v_ok := v_count >= 1;
      else
        raise exception 'unknown state_rule % for %.',
          v_def.state_rule, v_def.key;
      end if;
      if v_ok then
        insert into public.user_achievements (user_id, key, tier)
        values (v_ev.user_id, v_def.key, 1)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_def_new := v_def_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;

    else
      raise exception 'unknown rule_type % for %.',
        v_def.rule_type, v_def.key;
    end if;
    -- Merge point (fourth hold review, 2026-12-06): this line runs
    -- only if the whole definition block above completed without
    -- raising, so every award in v_def_new has a surviving insert
    -- behind it. An exception anywhere above skips this merge and
    -- the handler below reports the definition as skipped — its
    -- rolled-back awards never reach the recorder's return value.
    v_new := v_new || v_def_new;
  exception when others then
    -- Runtime guard (second hold review, 2026-12-06): one bad
    -- definition or malformed payload must not abort the gameplay
    -- transaction that emitted the event. The failing definition is
    -- skipped with a warning (visible in Postgres logs); the other
    -- definitions for this event still evaluate. The subtransaction
    -- rolls back any partial award the failed definition made, and
    -- its per-definition accumulator (v_def_new) is never merged
    -- into the returned list (fourth hold review, 2026-12-06), so
    -- the recorder cannot report a rolled-back award as earned.
    -- Migration-time validation + the definitions row trigger catch
    -- bad definitions at write time; this is the last line of
    -- defence, not the first.
    -- STRICT MODE (thirteenth hold review, 2026-12-07): the
    -- backfill must NOT fail soft — a warning there would let the
    -- recorder report an inserted event, the section count it,
    -- and the run finish, while on rerun the duplicate key returns
    -- without reevaluating. In strict mode the failure RAISES
    -- instead, so the calling section transaction rolls back
    -- whole and the run cannot complete until it is fixed.
    if coalesce(p_strict, false) then
      raise exception 'evaluate_achievements: definition % failed for event %: %',
        v_def.key, p_event_id, sqlerrm;
    end if;
    raise warning 'evaluate_achievements: skipping definition % for event %: %',
      v_def.key, p_event_id, sqlerrm;
  end;
  end loop;

  return v_new;
end;
$function$;

-- Single entry point for emitters (triggers + backfill). Inserts the
-- event (idempotent on the key), evaluates it in the same transaction,
-- and returns {"inserted": <boolean>, "awards": [{key, tier}, ...]}.
-- ROW LOCKS (ninth hold review, 2026-12-06; §5g, eleventh hold
-- review, 2026-12-07): this function takes NO row locks itself.
-- Multi-recipient emitters call it AFTER
-- achievement_lock_recipients(), so a row lock taken here would
-- come AFTER the advisory locks and break the party -> campaign ->
-- emitter -> recipients order. The triggers pre-lock instead
-- (achievement_pre_lock_campaign_chain() before the first
-- advisory lock; see the header FK rule), so by the time this
-- function runs the referenced rows are already locked by this
-- transaction and its INSERT's KEY SHARE locks are re-entrant
-- no-ops. Single-recipient emitters whose source-row write
-- already took the FK locks (character_created, table_joined,
-- campaign_ratings) need no extra call; spell_cast and
-- story_published pre-lock in their triggers. AND (§5g): the
-- event INSERT carries NO parent FKs at all — campaign_id and
-- party_id are inserted as NULL in the FK columns and merged
-- into the payload instead (payload keys win, nulls omitted).
-- That removes the last parent-row wait any achievement event
-- could take: the stats trigger's event insert can no longer
-- wait on a campaign/party row held by a story switch, on ANY
-- writer path — including direct browser UPDATEs, which take
-- no locks before the character row and cannot be fixed by
-- rewriting RPCs. The INSERT's only remaining FKs are user_id
-- (auth.users, never row-locked by gameplay) and character_id
-- (the character row itself, already locked by the write that
-- fired the trigger, or locked by the RPC on spell paths).
-- "inserted" says whether THIS call recorded the event (false on a
-- duplicate key, or when p_user_id is null); "awards" is what the
-- evaluator newly awarded for it, so a future toast can use it. The
-- backfill counts its inserted events from this return value, not
-- from before/after key probes (third hold review, 2026-12-06).
-- p_origin is 'live' for trigger emissions and 'backfill' for the
-- backfill run. An explicit NULL p_created_at falls back to now()
-- (it must not override the default with NULL).
create or replace function public.record_achievement_event(
  p_user_id uuid,
  p_event_type text,
  p_campaign_id uuid,
  p_party_id uuid,
  p_character_id uuid,
  p_payload jsonb,
  p_idempotency_key text,
  p_created_at timestamptz default now(),
  p_origin text default 'live',
  p_strict boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_event_id uuid;
  v_new jsonb := '[]'::jsonb;
  v_payload jsonb;
begin
  if p_user_id is null then
    return jsonb_build_object('inserted', false, 'awards', '[]'::jsonb);
  end if;
  if p_event_type is null or btrim(p_event_type) = '' then
    raise exception 'record_achievement_event requires an event_type.';
  end if;
  -- Per-user serialization: concurrent events for one user cannot both
  -- miss a tier count (e.g. two quests finishing at once). Transaction
  -- scoped (released at commit/rollback); per-user only, no
  -- source-table locks.
  perform pg_advisory_xact_lock(hashtext('achievement:' || p_user_id::text));
  -- §5g (eleventh hold review, 2026-12-07): the parent ids travel
  -- in the PAYLOAD, not in the FK columns. The payload's own keys
  -- win (an existing payload campaign_id, e.g. campaign_completed,
  -- is never overwritten) and null ids are omitted, so no
  -- campaign_id/party_id key appears unless it names a real row.
  v_payload := coalesce(p_payload, '{}'::jsonb);
  if p_campaign_id is not null and not (v_payload ? 'campaign_id') then
    v_payload := v_payload || jsonb_build_object('campaign_id', p_campaign_id);
  end if;
  if p_party_id is not null and not (v_payload ? 'party_id') then
    v_payload := v_payload || jsonb_build_object('party_id', p_party_id);
  end if;
  insert into public.achievement_events
    (user_id, event_type, campaign_id, party_id, character_id, payload,
     idempotency_key, created_at, origin)
  values
    (p_user_id, p_event_type, null, null, p_character_id,
     v_payload, p_idempotency_key,
     coalesce(p_created_at, now()), coalesce(p_origin, 'live'))
  -- Partial unique index: the arbiter must name its predicate, or
  -- Postgres rejects the ON CONFLICT clause outright.
  on conflict (idempotency_key) where idempotency_key is not null do nothing
  returning id into v_event_id;
  if not found then
    -- Duplicate key: this moment was already recorded. No re-evaluation;
    -- the first recording already awarded anything due. This is safe
    -- for the backfill ONLY because a strict-mode failure aborts the
    -- whole section transaction (thirteenth hold review, 2026-12-07):
    -- a section that failed inserted nothing, so a rerun's duplicate
    -- skip can only ever cover events whose first recording evaluated
    -- successfully.
    return jsonb_build_object('inserted', false, 'awards', '[]'::jsonb);
  end if;
  v_new := public.evaluate_achievements(v_event_id, p_strict);
  return jsonb_build_object('inserted', true, 'awards', v_new);
end;
$function$;

-- Safety net — the ONLY one (second hold review, 2026-12-06):
-- Transaction-wide recipient lock order (sixth hold review,
-- 2026-12-06). record_achievement_event() takes ONE user's advisory
-- lock per call. A multi-recipient emitter therefore takes several
-- locks in sequence, and a transaction that runs two emitters
-- (end-and-switch: completion, then activation) takes locks in
-- two passes whose recipient sets the first pass cannot know.
-- Per-emitter sorting alone cannot order that transaction.
-- The emitter lock closes the gap: it is ONE advisory xact lock
-- ('achievement:emitter'), taken by every multi-recipient emitter
-- BEFORE its first per-user lock and held for the whole
-- transaction. Two multi-recipient transactions serialize on it,
-- so they can never hold per-user locks in opposite orders at the
-- same time; a transaction that already holds it (the second
-- emitter in the same transaction) re-acquires it for free.
-- achievement_lock_recipients() is the only way multi-recipient
-- emitters take locks: it takes the emitter lock, then the FULL
-- recipient list for that emitter, sorted ascending, before the
-- emitter records its first event -- so the full recipient order
-- for that emitter is established before any of its locks are
-- acquired. Single-recipient emitters do NOT take the emitter
-- lock: they hold at most one achievement lock and never wait on
-- a second one, so they cannot deadlock with a multi-recipient
-- transaction (which waits only on the emitter lock or on a
-- per-user lock a single-recipient holder will release without
-- waiting on achievement locks itself). Row locks are still taken
-- before any advisory lock (party-first order in the RPCs).
create or replace function public.achievement_acquire_emitter_lock()
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  perform pg_advisory_xact_lock(hashtext('achievement:emitter'));
end;
$function$;

create or replace function public.achievement_lock_recipients(
  p_user_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_uid uuid;
begin
  -- Emitter lock first: establishes the transaction-wide order
  -- before the first per-user lock in this transaction is taken.
  perform public.achievement_acquire_emitter_lock();
  -- Then the full recipient list, ascending, deduplicated. The
  -- caller must pass the COMPLETE list for its emission pass --
  -- roster plus off-roster author, rater plus author, joiner plus
  -- inviter -- never a partial list followed by a second pass
  -- that adds a recipient sorting earlier than one already locked.
  for v_uid in
    select distinct uid from unnest(coalesce(p_user_ids, '{}'::uuid[])) as uid
     where uid is not null
     order by uid
  loop
    perform pg_advisory_xact_lock(hashtext('achievement:' || v_uid::text));
  end loop;
end;
$function$;

revoke all on function public.achievement_acquire_emitter_lock()
  from public, anon, authenticated;
revoke all on function public.achievement_lock_recipients(uuid[])
  from public, anon, authenticated;

-- Chain pre-lock (ninth hold review, 2026-12-06; recheck made
-- UNCONDITIONAL by the tenth, 2026-12-07): party, then
-- campaign, FOR NO KEY UPDATE — see the FK rule in the header.
-- The party id is read plain (no lock) from the campaign row,
-- the party row is locked, then the campaign row, then the
-- party id is re-read under the campaign lock and must match
-- the party just locked, or the transaction raises (fail
-- closed). campaigns.party_id is effectively immutable — the
-- Phase B guard rejects direct party_id writes — so a mismatch
-- should not occur in practice; the check exists so a move
-- between the plain read and the lock can never lock the wrong
-- party's row and then emit against it. The re-read runs
-- UNCONDITIONALLY (tenth hold review): the old code o