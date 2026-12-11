-- Healing rehearsal — CLONE ONLY. Test 2: stabilize_character and
-- record_heal_attribution paths, PRE-activation.
-- Runs after test1 (T ends at HP 11).

begin;

select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);

-- Setup: T down at 0 with 1 failure; G down at 0 with 1 failure.
do $t$
declare v_rev integer;
begin
  select revision into v_rev from public.characters
   where id = 'c2222222-2222-4222-8222-222222222222';
  perform public.apply_character_change(
    'c2222222-2222-4222-8222-222222222222', '{"hp":0}'::jsonb, v_rev,
    'hp', 'HP 11 -> 0', -11, 'manual');
  select revision into v_rev from public.characters
   where id = 'c3333333-3333-4333-8333-333333333333';
  perform public.apply_character_change(
    'c3333333-3333-4333-8333-333333333333', '{"hp":0}'::jsonb, v_rev,
    'hp', 'HP 18 -> 0', -18, 'manual');
end
$t$;
update public.characters set death_save_failures = 1, death_save_successes = 0
 where id in ('c2222222-2222-4222-8222-222222222222',
              'c3333333-3333-4333-8333-333333333333');

-- S1: DM runs H's Help up on T (the tapper is the DM; the actor is
--     H's character — automatic attribution by the action).
select public.stabilize_character(
  'c2222222-2222-4222-8222-222222222222',
  'c1111111-1111-4111-8111-111111111111', 'help_up') as s1;

-- S2: Companion stabilize: DM, actor Liora, target G.
select public.stabilize_character(
  'c3333333-3333-4333-8333-333333333333',
  'c4444444-4444-4444-8444-444444444444', 'help_up') as s2;

-- S3: Player stabilize: G's player, from their own phone, actor G,
--     target T (reset T's saves first).
update public.characters set death_save_successes = 0, death_save_failures = 1
 where id = 'c2222222-2222-4222-8222-222222222222';
select set_config('request.jwt.claims',
  '{"sub":"c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3","role":"authenticated"}', true);
select public.stabilize_character(
  'c2222222-2222-4222-8222-222222222222',
  'c3333333-3333-4333-8333-333333333333', 'help_up') as s3;

-- S4: Self-stabilize (recorded; lifesave must be false, 2A).
select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
update public.characters set death_save_successes = 0, death_save_failures = 0
 where id = 'c2222222-2222-4222-8222-222222222222';
select public.stabilize_character(
  'c2222222-2222-4222-8222-222222222222',
  'c2222222-2222-4222-8222-222222222222', 'spare_the_dying') as s4;

-- ---------- Tracker: two healers, one target, damage between ----------
-- The Amendment 1 case (20 -> 5 -> +7 -> +6): per-heal records must
-- split between H and G with their own amounts.
select public.record_heal_attribution(
  'c2222222-2222-4222-8222-222222222222',
  'c1111111-1111-4111-8111-111111111111', 'spell', 0, 7, 'hl-battle-1', 0) as b0;
select public.record_heal_attribution(
  'c2222222-2222-4222-8222-222222222222',
  'c3333333-3333-4333-8333-333333333333', 'potion_given', 7, 13, 'hl-battle-1', 1) as b1;
select public.record_heal_attribution(
  'c1111111-1111-4111-8111-111111111111',
  'c2222222-2222-4222-8222-222222222222', 'spell', 10, 13, 'hl-battle-1', 2) as b2;
-- Retried Clear Battle: the same three calls again.
select public.record_heal_attribution(
  'c2222222-2222-4222-8222-222222222222',
  'c1111111-1111-4111-8111-111111111111', 'spell', 0, 7, 'hl-battle-1', 0) as b0r;
select public.record_heal_attribution(
  'c2222222-2222-4222-8222-222222222222',
  'c3333333-3333-4333-8333-333333333333', 'potion_given', 7, 13, 'hl-battle-1', 1) as b1r;
select public.record_heal_attribution(
  'c1111111-1111-4111-8111-111111111111',
  'c2222222-2222-4222-8222-222222222222', 'spell', 10, 13, 'hl-battle-1', 2) as b2r;
-- Companion tracker heal: no event.
select public.record_heal_attribution(
  'c2222222-2222-4222-8222-222222222222',
  'c4444444-4444-4444-8444-444444444444', 'spell', 13, 15, 'hl-battle-1', 3) as b3;

-- Non-DM tracker call must be refused.
select set_config('request.jwt.claims',
  '{"sub":"a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1","role":"authenticated"}', true);
do $t$
declare v_raised boolean := false;
begin
  begin
    perform public.record_heal_attribution(
      'c2222222-2222-4222-8222-222222222222',
      'c1111111-1111-4111-8111-111111111111', 'spell', 0, 5, 'hl-battle-x', 0);
  exception when others then v_raised := true;
  end;
  if not v_raised then
    raise exception 'T2 FAIL: non-DM record_heal_attribution was allowed';
  end if;
end
$t$;
select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);

-- ---------- Assertions ----------
do $a$
declare
  n integer;
  p jsonb;
  v_dss integer;
begin
  -- S1: T stable, event to H with lifesave true, hp_healed 0.
  select death_save_successes into v_dss from public.characters
   where id = 'c2222222-2222-4222-8222-222222222222';
  if v_dss <> 3 then raise exception 'T2 FAIL S1: T successes = % (want 3)', v_dss; end if;
  select payload into p from public.achievement_events
   where user_id = 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1'
     and event_type = 'heal' and payload @> '{"stabilized":true}'::jsonb
     and payload ->> 'target_character_id' = 'c2222222-2222-4222-8222-222222222222'
   limit 1;
  if p is null then raise exception 'T2 FAIL S1: stabilize event for H missing'; end if;
  if (p ->> 'lifesave')::boolean is not true
     or (p ->> 'hp_healed')::int <> 0
     or (p ->> 'method') <> 'help_up' then
    raise exception 'T2 FAIL S1: payload wrong: %', p;
  end if;
  -- S1 side effect: back_from_the_brink fired for T (wave-2 path).
  select count(*) into n from public.user_achievements
   where user_id = 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2'
     and key = 'back_from_the_brink';
  if n <> 1 then raise exception 'T2 FAIL S1: brink awards for T = % (want 1)', n; end if;

  -- S2: G stable, but NO stabilized heal event naming G as target.
  select death_save_successes into v_dss from public.characters
   where id = 'c3333333-3333-4333-8333-333333333333';
  if v_dss <> 3 then raise exception 'T2 FAIL S2: G successes = % (want 3)', v_dss; end if;
  select count(*) into n from public.achievement_events
   where event_type = 'heal' and payload @> '{"stabilized":true}'::jsonb
     and payload ->> 'target_character_id' = 'c3333333-3333-4333-8333-333333333333';
  if n <> 0 then raise exception 'T2 FAIL S2: companion stabilize emitted % events', n; end if;

  -- S3: player stabilize event to G, lifesave true.
  select payload into p from public.achievement_events
   where user_id = 'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3'
     and event_type = 'heal' and payload @> '{"stabilized":true}'::jsonb
   limit 1;
  if p is null or (p ->> 'lifesave')::boolean is not true then
    raise exception 'T2 FAIL S3: player stabilize payload wrong: %', p;
  end if;

  -- S4: self-stabilize: lifesave false.
  select payload into p from public.achievement_events
   where user_id = 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2'
     and event_type = 'heal' and payload @> '{"stabilized":true,"method":"spare_the_dying"}'::jsonb
   limit 1;
  if p is null or (p ->> 'lifesave')::boolean is not false then
    raise exception 'T2 FAIL S4: self-stabilize payload wrong: %', p;
  end if;

  -- Tracker: exactly 3 battle-heal events for hl-battle-1 after the
  -- retry (idempotent), split H 7 (lifesave) / G 6 / T 3.
  select count(*) into n from public.achievement_events
   where event_type = 'heal' and idempotency_key like 'battle-heal:hl-battle-1:%';
  if n <> 3 then raise exception 'T2 FAIL: battle-heal events = % (want 3)', n; end if;
  select payload into p from public.achievement_events
   where idempotency_key = 'battle-heal:hl-battle-1:0';
  if (p ->> 'hp_healed')::int <> 7 or (p ->> 'lifesave')::boolean is not true then
    raise exception 'T2 FAIL: seq0 payload wrong: %', p;
  end if;
  select payload into p from public.achievement_events
   where idempotency_key = 'battle-heal:hl-battle-1:1';
  if (p ->> 'hp_healed')::int <> 6 or (p ->> 'lifesave')::boolean is not false
     or (p ->> 'method') <> 'potion_given' then
    raise exception 'T2 FAIL: seq1 payload wrong: %', p;
  end if;

  -- Pre-activation: still no lifesaver / healing_hands awards.
  select count(*) into n from public.user_achievements
   where key in ('lifesaver', 'healing_hands')
     and user_id in ('33333333-3333-4333-8333-333333333333',
                     'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1',
                     'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2',
                     'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3');
  if n <> 0 then raise exception 'T2 FAIL: % pre-activation awards (want 0)', n; end if;

  raise notice 'TEST2 ALL PASS';
end
$a$;

select 'TEST2 DONE' as result;
commit;
