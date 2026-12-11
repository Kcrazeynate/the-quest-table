-- Healing rehearsal — CLONE ONLY. Test 1: card / cast / potion /
-- manual heal paths through the real apply_character_change RPC,
-- PRE-activation (lifesaver + healing_hands inactive: events must
-- record, awards must NOT land).
-- Fixtures (tests/fixture.sql):
--   DM 33333333-..., H a1a1a1a1-... char c1111111 (hlh, Cleric 14/14)
--   T  b2b2b2b2-... char c2222222 (hlt, Rogue 12/12)
--   G  c3c3c3c3-... char c3333333 (hlg, Fighter)
--   Liora char c4444444 (npc_liora, companion)
--   campaign d2222222-..., party d1111111-...

begin;

select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);

-- Helper choreography is inline: read revision, apply, repeat.
do $t$
declare
  v_rev integer;
  v_t uuid := 'c2222222-2222-4222-8222-222222222222';
  v_h uuid := 'c1111111-1111-4111-8111-111111111111';
  v_l uuid := 'c4444444-4444-4444-8444-444444444444';
begin
  -- 1. DM damage T 12 -> 0 (no actor; a decrease emits nothing)
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":0}'::jsonb, v_rev,
    'hp', 'HP 12 -> 0', -12, 'manual');

  -- 2. Cast-attributed heal (the Amendment 2 core case): the DM taps
  --    H's Cast, target T. Actor H, method spell, 0 -> 7.
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":7}'::jsonb, v_rev,
    'hp', 'Cure Wounds: HP 0 -> 7', 7, 'manual',
    p_actor_character_id := v_h, p_method := 'spell');

  -- 3a. DM unattributed top-up 7 -> 10
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":10}'::jsonb, v_rev,
    'hp', 'HP 7 -> 10', 3, 'manual');

  -- 3b. Overheal: fiction rolled 14, target missing 2. Patch lands
  --     10 -> 12, so hp_healed must be 2, never 14 (Decision 10b).
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":12}'::jsonb, v_rev,
    'hp', 'Cure Wounds: HP 10 -> 12', 2, 'manual',
    p_actor_character_id := v_h, p_method := 'spell');

  -- 4. Self-save excluded (2A): damage to 0, then T's own potion.
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":0}'::jsonb, v_rev,
    'hp', 'HP 12 -> 0', -12, 'manual');
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":4}'::jsonb, v_rev,
    'hp', 'Potion of Healing: HP 0 -> 4', 4, 'item',
    p_actor_character_id := v_t, p_method := 'potion_self');

  -- 5. Companion save (3A): damage to 0, Liora heals 0 -> 6.
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":0}'::jsonb, v_rev,
    'hp', 'HP 4 -> 0', -4, 'manual');
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":6}'::jsonb, v_rev,
    'hp', 'Cure Wounds: HP 0 -> 6', 6, 'manual',
    p_actor_character_id := v_l, p_method := 'spell');

  -- 6. Unattributed manual save: damage to 0, DM heals 0 -> 5 bare.
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":0}'::jsonb, v_rev,
    'hp', 'HP 6 -> 0', -6, 'manual');
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":5}'::jsonb, v_rev,
    'hp', 'HP 0 -> 5', 5, 'manual');

  -- 7. Invalid actor (a character at ANOTHER table — wave-2 fixture
  --    char e1111111, party cccccccc): meta must drop the actor and
  --    the event must land unattributed on the DM.
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":8}'::jsonb, v_rev,
    'hp', 'HP 5 -> 8', 3, 'manual',
    p_actor_character_id := 'e1111111-1111-4111-8111-111111111111',
    p_method := 'spell');
end
$t$;

-- Battle write-back with actor meta must still emit NOTHING
-- (source='battle' exclusion is absolute, Amendment 1).
insert into public.character_changes
  (campaign_id, character_id, kind, detail, amount, source, meta, party_id)
values ('d2222222-2222-4222-8222-222222222222',
        'c2222222-2222-4222-8222-222222222222', 'hp', 'Battle: HP 0 -> 5',
        5, 'battle',
        '{"hp_from":0,"hp_to":5,"actor_character_id":"c1111111-1111-4111-8111-111111111111","method":"spell"}'::jsonb,
        'd1111111-1111-4111-8111-111111111111');

-- 8. Player automatic flow (as H): H's own character is the actor.
select set_config('request.jwt.claims',
  '{"sub":"a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1","role":"authenticated"}', true);
do $t$
declare
  v_rev integer;
  v_t uuid := 'c2222222-2222-4222-8222-222222222222';
  v_h uuid := 'c1111111-1111-4111-8111-111111111111';
  v_g uuid := 'c3333333-3333-4333-8333-333333333333';
  v_raised boolean;
begin
  -- 8a. H heals T 8 -> 11 as herself (method spell): allowed.
  select revision into v_rev from public.characters where id = v_t;
  perform public.apply_character_change(v_t, '{"hp":11}'::jsonb, v_rev,
    'hp', 'Healing Word: HP 8 -> 11', 3, 'manual',
    p_actor_character_id := v_h, p_method := 'spell');

  -- 8b. H naming G as the actor: must be refused.
  v_raised := false;
  begin
    select revision into v_rev from public.characters where id = v_t;
    perform public.apply_character_change(v_t, '{"hp":12}'::jsonb, v_rev,
      'hp', 'HP 11 -> 12', 1, 'manual',
      p_actor_character_id := v_g, p_method := 'spell');
  exception when others then v_raised := true;
  end;
  if not v_raised then
    raise exception 'T1 FAIL 8b: player naming another actor was allowed';
  end if;

  -- 8c. H applying a DECREASE with herself as actor: refused.
  v_raised := false;
  begin
    select revision into v_rev from public.characters where id = v_t;
    perform public.apply_character_change(v_t, '{"hp":5}'::jsonb, v_rev,
      'hp', 'HP 11 -> 5', -6, 'manual',
      p_actor_character_id := v_h, p_method := 'spell');
  exception when others then v_raised := true;
  end;
  if not v_raised then
    raise exception 'T1 FAIL 8c: player HP decrease was allowed';
  end if;
end
$t$;

-- ---------- Assertions ----------
do $a$
declare
  n integer;
  p jsonb;
begin
  -- Step 2: cast heal event to H with the full attributed payload.
  select payload into p from public.achievement_events
   where user_id = 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1'
     and event_type = 'heal'
     and payload @> '{"hp_before":0,"hp_after":7}'::jsonb;
  if p is null then raise exception 'T1 FAIL: cast heal event for H missing'; end if;
  if not (p @> '{"attributed":true,"lifesave":true,"healed_other":true,"method":"spell","hp_healed":7}'::jsonb) then
    raise exception 'T1 FAIL: cast heal payload wrong: %', p;
  end if;

  -- Step 3b: overheal banks effective only.
  select payload into p from public.achievement_events
   where user_id = 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1'
     and event_type = 'heal'
     and payload @> '{"hp_before":10,"hp_after":12}'::jsonb;
  if p is null or (p ->> 'hp_healed')::int <> 2 then
    raise exception 'T1 FAIL: overheal hp_healed must be 2, payload: %', p;
  end if;

  -- Step 4: self-save event exists but lifesave is FALSE (2A) and
  -- healed_other false (excluded from Healing Hands by the filter).
  select payload into p from public.achievement_events
   where user_id = 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2'
     and event_type = 'heal'
     and payload @> '{"hp_before":0,"hp_after":4}'::jsonb;
  if p is null then raise exception 'T1 FAIL: self-heal event missing'; end if;
  if (p ->> 'lifesave')::boolean is not false
     or (p ->> 'healed_other')::boolean is not false
     or (p ->> 'method') <> 'potion_self' then
    raise exception 'T1 FAIL: self-save payload wrong: %', p;
  end if;

  -- Step 5: companion heal emitted NO event, but the change row
  -- meta records Liora faithfully.
  select count(*) into n from public.achievement_events
   where event_type = 'heal'
     and payload ->> 'target_character_id' = 'c2222222-2222-4222-8222-222222222222'
     and payload @> '{"hp_before":0,"hp_after":6}'::jsonb;
  if n <> 0 then raise exception 'T1 FAIL: companion heal emitted % events (want 0)', n; end if;
  select count(*) into n from public.character_changes
   where character_id = 'c2222222-2222-4222-8222-222222222222'
     and meta @> '{"actor_character_id":"c4444444-4444-4444-8444-444444444444"}'::jsonb;
  if n <> 1 then raise exception 'T1 FAIL: companion actor meta rows = % (want 1)', n; end if;

  -- Step 6: unattributed save: event to the DM, attributed false,
  -- lifesave false even though the target was down.
  select payload into p from public.achievement_events
   where user_id = '33333333-3333-4333-8333-333333333333'
     and event_type = 'heal'
     and payload @> '{"hp_before":0,"hp_after":5}'::jsonb;
  if p is null then raise exception 'T1 FAIL: unattributed heal event missing'; end if;
  if (p ->> 'attributed')::boolean is not false
     or (p ->> 'lifesave')::boolean is not false then
    raise exception 'T1 FAIL: unattributed payload wrong: %', p;
  end if;

  -- Step 7: invalid actor dropped from meta.
  select count(*) into n from public.character_changes
   where character_id = 'c2222222-2222-4222-8222-222222222222'
     and meta @> '{"actor_character_id":"e1111111-1111-4111-8111-111111111111"}'::jsonb;
  if n <> 0 then raise exception 'T1 FAIL: invalid actor survived into meta (% rows)', n; end if;

  -- Battle write-back: still zero events for that pair.
  select count(*) into n from public.achievement_events
   where event_type = 'heal'
     and payload ->> 'target_character_id' = 'c2222222-2222-4222-8222-222222222222'
     and payload @> '{"hp_before":0,"hp_after":5}'::jsonb
     and user_id = 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1';
  if n <> 0 then raise exception 'T1 FAIL: battle write-back emitted a heal event'; end if;

  -- Step 8a: the player's own automatic heal landed, attributed.
  select payload into p from public.achievement_events
   where user_id = 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1'
     and event_type = 'heal'
     and payload @> '{"hp_before":8,"hp_after":11}'::jsonb;
  if p is null or (p ->> 'attributed')::boolean is not true then
    raise exception 'T1 FAIL: player-flow heal payload wrong: %', p;
  end if;

  -- Pre-activation: NO lifesaver and NO healing_hands awards at all.
  select count(*) into n from public.user_achievements
   where key in ('lifesaver', 'healing_hands')
     and user_id in ('33333333-3333-4333-8333-333333333333',
                     'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1',
                     'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2',
                     'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3');
  if n <> 0 then raise exception 'T1 FAIL: % pre-activation awards (want 0)', n; end if;

  raise notice 'TEST1 ALL PASS';
end
$a$;

select 'TEST1 DONE' as result;
commit;
