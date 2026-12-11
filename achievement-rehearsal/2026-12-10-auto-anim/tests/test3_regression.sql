-- Auto-anim rehearsal — CLONE ONLY. Test 3: Wave 1 + Wave 2 regression
-- sweep in the presence of the new trigger/RPCs. DM claims throughout.
-- Run AFTER test2b. Char B (aa444444) is untouched so far:
-- hp 17, xp 711, death saves 0/0, 0 change rows.

begin;

select set_config('request.jwt.claims',
  '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);

do $t$
declare
  v_a uuid := 'aa333333-3333-4333-8333-333333333333';
  v_b uuid := 'aa444444-4444-4444-8444-444444444444';
  v_camp uuid := 'aa222222-2222-4222-8222-222222222222';
  v_rev integer;
  n integer;
begin
  -- R1: natural 20 roll -> roll event + natural_20 award for A.
  insert into public.rolls (campaign_id, roller, label, result, detail, "natural")
  values (v_camp, 'aaa', 'Attack roll', 23, 'd20 + 3', 20);
  select count(*) into n from public.user_achievements
   where user_id = '55555555-5555-4555-8555-555555555555' and key = 'natural_20';
  if n <> 1 then raise exception 'T3 FAIL R1: natural_20 awards for A = % (want 1)', n; end if;

  -- R2: back_from_the_brink for B — 1 failure, then successes 1,2,3
  -- via direct updates, the way the app writes the dots.
  update public.characters set death_save_failures = 1 where id = v_b;
  update public.characters set death_save_successes = 1 where id = v_b;
  update public.characters set death_save_successes = 2 where id = v_b;
  update public.characters set death_save_successes = 3 where id = v_b;
  select count(*) into n from public.user_achievements
   where user_id = '66666666-6666-4666-8666-666666666666' and key = 'back_from_the_brink';
  if n <> 1 then raise exception 'T3 FAIL R2: brink awards for B = % (want 1)', n; end if;
  -- The death-save updates changed no stats: still zero change rows for B.
  select count(*) into n from public.character_changes where character_id = v_b;
  if n <> 0 then raise exception 'T3 FAIL R2: change rows for B = % (want 0)', n; end if;

  -- R3: RPC damage + heal on B — exactly the RPC's own two rows, and
  -- exactly one heal event (the pre-existing unattributed behaviour:
  -- credited to the applier, the DM, under a uid).
  select revision into v_rev from public.characters where id = v_b;
  perform public.apply_character_change(v_b, '{"hp":0}'::jsonb, v_rev,
    'hp', 'HP 17 -> 0', -17, 'manual');
  select revision into v_rev from public.characters where id = v_b;
  perform public.apply_character_change(v_b, '{"hp":6}'::jsonb, v_rev,
    'hp', 'HP 0 -> 6', 6, 'manual');
  select count(*) into n from public.character_changes where character_id = v_b;
  if n <> 2 then raise exception 'T3 FAIL R3: change rows for B = % (want 2)', n; end if;
  select count(*) into n from public.character_changes
   where character_id = v_b and source = 'auto';
  if n <> 0 then raise exception 'T3 FAIL R3: auto rows for B = % (want 0)', n; end if;
  select count(*) into n from public.achievement_events
   where event_type = 'heal' and payload ->> 'target_character_id' = v_b::text;
  if n <> 1 then raise exception 'T3 FAIL R3: heal events for B = % (want 1)', n; end if;

  -- R4: record_combat_outcome smoke — unchanged by this chunk.
  -- RCO re-checks the still-present combatants and requires at
  -- least one enemy, exactly as the app calls it (before the clear
  -- deletes anyone), so stage the finished battle first.
  delete from public.combatants where campaign_id = v_camp;
  insert into public.combatants (campaign_id, name, side, hp, max_hp, character_id, initiative) values
    (v_camp, 'AA Milo', 'party', 15, 21, v_a, 12),
    (v_camp, 'AA Sylvie', 'party', 6, 17, v_b, 3),
    (v_camp, 'AA Mimic', 'enemy', 0, 58, null, 5);
  perform public.record_combat_outcome(v_camp, 'aa-smoke-battle',
    false, false,
    array[v_a]::uuid[], array[v_a, v_b]::uuid[]);
  delete from public.combatants where campaign_id = v_camp;
  -- Note: combat_ended events are stored with campaign_id NULL —
  -- the event store keys them by user + idempotency key (existing
  -- wave-1/2 behaviour, untouched by this chunk), so assert on that.
  select count(*) into n from public.achievement_events
   where event_type = 'combat_ended'
     and user_id = '55555555-5555-4555-8555-555555555555'
     and idempotency_key = 'combat:' || v_camp::text ||
         ':aa-smoke-battle:55555555-5555-4555-8555-555555555555'
     and payload ->> 'boss_defeated' = 'false';
  if n < 1 then raise exception 'T3 FAIL R4: no combat_ended event recorded'; end if;

  raise notice 'TEST3 ALL PASS';
end
$t$;

select 'TEST3 DONE' as result;
commit;
