 (ninth hold review).';
  end if;
  -- Completion trigger (ninth hold review, 2026-12-06; BOTH
  -- anchors by the fifteenth, 2026-12-07): the chain helper
  -- must come before the snapshot INSERT (which needs the party
  -- KEY SHARE) AND before the first lock_recipients call (the
  -- first recipient advisory lock). The fourteenth-hold text
  -- claimed both orderings but its predicate only checked the
  -- snapshot anchor. Every anchor must exist: a missing
  -- lock_recipients call (position 0) would otherwise make
  -- "chain pos > 0" false and pass a trigger that takes no
  -- ordered lock at all.
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
       > position('campaign_completion_snapshots' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
     or position('achievement_lock_recipients' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure))
       > position('achievement_lock_recipients' in pg_get_functiondef('public.trg_achievement_campaign_completed()'::regprocedure)) then
    raise exception 'trg_achievement_campaign_completed must pre-lock the party+campaign chain before its snapshot insert AND before its first recipient lock (ninth hold review; both anchors by the fifteenth, 2026-12-07).';
  end if;
  -- Single-recipient chains (ninth hold review, 2026-12-06):
  -- spell_cast and story_published must call the chain helper
  -- before their first record_achievement_event call (the
  -- recorder takes the per-user advisory lock before the INSERT
  -- that needs the campaign KEY SHARE).
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure))
       > position('record_achievement_event' in pg_get_functiondef('public.trg_achievement_spell_cast()'::regprocedure)) then
    raise exception 'trg_achievement_spell_cast must pre-lock the chain before recording (ninth hold review).';
  end if;
  if position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure)) = 0
     or position('achievement_pre_lock_campaign_chain' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure))
       > position('record_achievement_event' in pg_get_functiondef('public.trg_achievement_story_published()'::regprocedure)) then
    raise exception 'trg_achievement_story_published must pre-lock the chain before recording (ninth hold review).';
  end if;
  -- TENTH HOLD REVIEW (2026-12-07): manual completion and the
  -- spell RPCs take their parent locks BEFORE the write that can
  -- emit — the trigger-local chain call cannot fix an order the
  -- caller already broke.
  -- (a) set_campaign_complete (§5e) must lock the party row
  -- FOR UPDATE before the completed_at UPDATE.
  if position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) = 0
     or position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure))
       > position('update public.campaigns' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) then
    raise exception 'set_campaign_complete must lock the party row FOR UPDATE before the completed_at UPDATE (tenth hold review).';
  end if;
  -- (b) set_quest_status (deployed, not rewritten) must lock
  -- party before campaign: the auto-complete path's party-first
  -- claim rests on it, and the quest trigger's chain call runs
  -- after this RPC's UPDATE.
  if position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure)) = 0
     or position('from public.parties where id = v_party for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure))
       > position('from public.campaigns where id = v_campaign for update' in pg_get_functiondef('public.set_quest_status(uuid, text)'::regprocedure)) then
    raise exception 'set_quest_status must lock the party row before the campaign row (tenth hold review).';
  end if;
  -- (c) Each spell RPC (§5f) must lock the campaign row before
  -- the character row, and the party row before the campaign row.
  -- The anchor after the character lock is the seat recheck
  -- ('if v_char.party_id is distinct from v_party then'), which
  -- sits immediately after the character FOR UPDATE in all three.
  for v_fn in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('spend_spell_slot', 'log_cantrip_cast', 'log_ritual_cast')
  loop
    if position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid)) = 0
       or position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid))
         > position('if v_char.party_id is distinct from v_party then' in pg_get_functiondef(v_fn.oid))
       or position('from public.parties where id = v_party for update' in pg_get_functiondef(v_fn.oid)) = 0
       or position('from public.parties where id = v_party for update' in pg_get_functiondef(v_fn.oid))
         > position('perform 1 from public.campaigns where id = v_campaign for update' in pg_get_functiondef(v_fn.oid)) then
      raise exception 'spell RPC % must lock party, then campaign, before the character row (tenth hold review; party-lock existence by the fifteenth, 2026-12-07 — position() returns 0 for a missing lock, and 0 is not greater than the campaign-lock position, so a missing party lock used to pass).', v_fn.oid::regprocedure;
    end if;
  end loop;
  -- (d) The chain helper must recheck the campaign's party
  -- UNCONDITIONALLY after locking the campaign row — including
  -- when the first read saw no party (null -> party is a move
  -- the old guarded recheck missed) — and must fail closed on
  -- a missing campaign row instead of locking nothing and
  -- emitting against a ghost.
  if pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)
       not like '%campaign % not found%' then
    raise exception 'achievement_pre_lock_campaign_chain must fail closed on a missing campaign row (tenth hold review).';
  end if;
  if pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)
       ~ 'if v_party is not null then\s+select party_id into v_party_under_lock' then
    raise exception 'achievement_pre_lock_campaign_chain must recheck the party unconditionally, even when the first read saw null (tenth hold review).';
  end if;
  -- The chain helper itself must use FOR NO KEY UPDATE, not FOR
  -- UPDATE (ninth hold review, 2026-12-06): FOR UPDATE would
  -- block other chains' FK inserts and could deadlock two chains
  -- upgrading KEY SHARE to FOR UPDATE against each other.
  if position('for no key update' in pg_get_functiondef('public.achievement_pre_lock_campaign_chain(uuid)'::regprocedure)) = 0 then
    raise exception 'achievement_pre_lock_campaign_chain must lock FOR NO KEY UPDATE (ninth hold review).';
  end if;
  if has_function_privilege('authenticated',
       'public.achievement_pre_lock_campaign_chain(uuid)', 'execute') then
    raise exception 'achievement_pre_lock_campaign_chain must be revoked from authenticated.';
  end if;
  -- (e) Recorder payload-carry (§5g, eleventh hold review,
  -- 2026-12-07): the event INSERT must carry NO parent FK
  -- columns — campaign_id / party_id are NULL in the values
  -- list — and the payload merge that carries the ids must be
  -- present. A recorder that still inserts the FKs reopens
  -- the stat-update deadlock on direct browser UPDATEs.
  if position('(p_user_id, p_event_type, p_campaign_id, p_party_id, p_character_id,' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) > 0 then
    raise exception 'record_achievement_event must not insert campaign_id/party_id as FK values (eleventh hold review, §5g).';
  end if;
  if position('(p_user_id, p_event_type, null, null, p_character_id,' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('jsonb_build_object(''campaign_id'', p_campaign_id)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('jsonb_build_object(''party_id'', p_party_id)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0 then
    raise exception 'record_achievement_event must insert parent ids as NULL columns and merge them into the payload (eleventh hold review, §5g).';
  end if;
  -- (f) TWELFTH HOLD REVIEW (2026-12-07): the switch RPCs
  -- must take their ONLY character lock BEFORE phase E. Each
  -- body must contain exactly one 'update public.characters'
  -- (the campaign_id mirror) and it must come before the
  -- phase-E call — this is the Step 0b proof the reviewer
  -- asked for (whether either switch locks or updates a shared
  -- character AFTER phase E), not the event insert's FKs.
  -- A second characters UPDATE, or one after phase E, means
  -- the switch can hold a recipient advisory lock while
  -- waiting on a character row — the stat-update cycle.
  for v_fn in
    select p.oid from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('create_party_campaign', 'set_party_active_campaign')
  loop
    if (length(pg_get_functiondef(v_fn.oid))
        - length(replace(pg_get_functiondef(v_fn.oid), 'update public.characters', '')))
       / length('update public.characters') <> 1
       or position('update public.characters' in pg_get_functiondef(v_fn.oid))
         > position('achievement_pre_lock_story_switch_emitters' in pg_get_functiondef(v_fn.oid)) then
      raise exception 'switch RPC % must update characters exactly once, and before phase E (twelfth hold review).', v_fn.oid::regprocedure;
    end if;
  end loop;
  -- (g) THIRTEENTH HOLD REVIEW (2026-12-07): strict evaluation
  -- mode exists on the evaluator and the recorder, and the
  -- recorder passes it through. Without it the backfill could
  -- finish clean while an eligible event went unevaluated.
  if position('p_strict boolean' in pg_get_functiondef('public.evaluate_achievements(uuid, boolean)'::regprocedure)) = 0
     or position('p_strict boolean' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0
     or position('evaluate_achievements(v_event_id, p_strict)' in pg_get_functiondef('public.record_achievement_event(uuid, text, uuid, uuid, uuid, jsonb, text, timestamptz, text, boolean)'::regprocedure)) = 0 then
    raise exception 'strict evaluation mode (p_strict) must exist on evaluate_achievements and record_achievement_event, and the recorder must pass it through (thirteenth hold review).';
  end if;
  -- (h) FOURTEENTH HOLD REVIEW (2026-12-07): a repeat
  -- completion must preserve the original completed_at, not
  -- re-stamp now() — the switch-wins probe asserts the stored
  -- timestamp and the snapshot are unchanged by the loser.
  if position('coalesce(completed_at, now())' in pg_get_functiondef('public.set_campaign_complete(uuid, boolean)'::regprocedure)) = 0 then
    raise exception 'set_campaign_complete must preserve completed_at on repeat completion (fourteenth hold review).';
  end if;
  -- Phase helpers exist and are server-only.
  if has_function_privilege('authenticated',
       'public.achievement_pre_lock_story_switch_rows(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated',
       'public.achievement_pre_lock_story_switch_emitters(uuid, uuid)', 'execute')
     or has_function_privilege('authenticated',
       'public.achievement_check_story_switch_destination(uuid, uuid)', 'execute') then
    raise exception 'story-switch pre-lock helpers must be revoked from authenticated.';
  end if;
  -- Privilege asserts: the server-only entry points must not be
  -- callable by authenticated users, on ANY overload; the only
  -- self-heal entry point (recheck) must be. reconcile_achievements
  -- no longer exists (second hold review, 2026-12-06).
  for v_fn in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname in ('record_achievement_event', 'evaluate_achievements')
  loop
    if has_function_privilege('authenticated', v_fn.oid, 'execute') then
      raise exception 'server-only function % must be revoked from authenticated (all overloads).',
        v_