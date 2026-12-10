-- Wave 2 rehearsal — CLONE ONLY. Test 1: roll / heal / death_save
-- event paths + one wave-1 regression probe (spell_cast).
-- Fixture ids (tests/fixture.sql):
--   DM  22222222-2222-4222-8222-222222222222
--   A   aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa  char e1111111-... (w2a)
--   B   bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb  char e2222222-... (w2b)
--   campaign dddddddd-..., party cccccccc-...

begin;

-- ---------- T1-T5: rolls ----------
insert into public.rolls (campaign_id, roller, label, result, detail, "natural")
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2a', 'd20', 23, 'd20 + 3 = 23 [rolls 20]', 20);
insert into public.rolls (campaign_id, roller, label, result, detail, "natural")
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2b', 'd20', 2, 'd20 + 1 = 2 [rolls 1]', 1);
insert into public.rolls (campaign_id, roller, label, result, detail, "natural")
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2a', 'd20', 15, 'd20 + 0 = 15 [rolls 15]', null);
insert into public.rolls (campaign_id, roller, label, result, detail, "natural")
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'Someone', 'd20', 20, 'unattributed', 20);
insert into public.rolls (campaign_id, roller, label, result, detail, "natural")
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2a', 'd20', 10, 'd20 + 3 = 10 [rolls 7]', 7);

-- ---------- T6: heal path, as the DM, through the real RPC ----------
select set_config('request.jwt.claims',
  '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);

do $t$
declare
  v_rev integer;
begin
  select revision into v_rev from public.characters
   where id = 'e2222222-2222-4222-8222-222222222222';
  perform public.apply_character_change(
    'e2222222-2222-4222-8222-222222222222',
    '{"hp":0}'::jsonb, v_rev, 'hp', 'HP 12 -> 0', -12, 'manual');
  select revision into v_rev from public.characters
   where id = 'e2222222-2222-4222-8222-222222222222';
  perform public.apply_character_change(
    'e2222222-2222-4222-8222-222222222222',
    '{"hp":6}'::jsonb, v_rev, 'hp', 'HP 0 -> 6', 6, 'manual');
  select revision into v_rev from public.characters
   where id = 'e2222222-2222-4222-8222-222222222222';
  perform public.apply_character_change(
    'e2222222-2222-4222-8222-222222222222',
    '{"hp":10}'::jsonb, v_rev, 'hp', 'HP 6 -> 10', 4, 'manual');
end
$t$;

-- Battle write-back must NOT emit a heal event (source = 'battle').
insert into public.character_changes
  (campaign_id, character_id, kind, detail, amount, source, meta, party_id)
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd',
        'e1111111-1111-4111-8111-111111111111', 'hp', 'Battle: HP 0 -> 5',
        5, 'battle', '{"hp_from":0,"hp_to":5}'::jsonb,
        'cccccccc-cccc-4ccc-8ccc-cccccccccccc');

-- ---------- T7: death saves (direct updates, as the app does) ----------
update public.characters set death_save_failures = 1
 where id = 'e1111111-1111-4111-8111-111111111111';
update public.characters set death_save_successes = 1
 where id = 'e1111111-1111-4111-8111-111111111111';
update public.characters set death_save_successes = 2
 where id = 'e1111111-1111-4111-8111-111111111111';
update public.characters set death_save_successes = 3
 where id = 'e1111111-1111-4111-8111-111111111111';
-- Negative: 3 successes with NO failure must not fire.
update public.characters set death_save_successes = 3
 where id = 'e2222222-2222-4222-8222-222222222222';

-- ---------- Wave-1 regression probe: spell_cast still evaluates ----------
insert into public.character_changes
  (campaign_id, character_id, kind, detail, amount, source, meta, party_id)
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd',
        'e1111111-1111-4111-8111-111111111111', 'slot', 'Cast Fireball',
        3, 'app', '{"spell":"Fireball"}'::jsonb,
        'cccccccc-cccc-4ccc-8ccc-cccccccccccc');

-- ---------- Assertions ----------
do $a$
declare
  n integer;
begin
  select count(*) into n from public.achievement_events
   where user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
     and event_type = 'roll' and payload @> '{"natural":20}'::jsonb;
  if n <> 1 then raise exception 'T1 FAIL: nat20 roll events for A = % (want 1)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and key = 'natural_20';
  if n <> 1 then raise exception 'T1 FAIL: natural_20 awards for A = % (want 1)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' and key = 'natural_1';
  if n <> 1 then raise exception 'T2 FAIL: natural_1 awards for B = % (want 1)', n; end if;

  select count(*) into n from public.achievement_events
   where event_type = 'roll'
     and payload ->> 'campaign_id' = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
  if n <> 3 then raise exception 'T3/T4/T5 FAIL: roll events for fixture campaign = % (want 3: nat20, nat1, nat7; null-natural and Someone rolls excluded)', n; end if;

  select count(*) into n from public.achievement_events
   where user_id = '22222222-2222-4222-8222-222222222222'
     and event_type = 'heal' and payload @> '{"target_was_down":true}'::jsonb;
  if n <> 1 then raise exception 'T6 FAIL: downed-heal events for DM = % (want 1)', n; end if;

  select count(*) into n from public.achievement_events
   where user_id = '22222222-2222-4222-8222-222222222222'
     and event_type = 'heal';
  if n <> 2 then raise exception 'T6 FAIL: total heal events for DM = % (want 2: 0->6 downed, 6->10 not)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id = '22222222-2222-4222-8222-222222222222' and key = 'lifesaver';
  if n <> 1 then raise exception 'T6 FAIL: lifesaver awards for DM = % (want 1)', n; end if;

  select count(*) into n from public.achievement_events
   where event_type = 'heal'
     and payload ->> 'target_character_id' = 'e1111111-1111-4111-8111-111111111111';
  if n <> 0 then raise exception 'T6 FAIL: battle write-back emitted % heal events (want 0)', n; end if;

  select count(*) into n from public.achievement_events
   where user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
     and event_type = 'death_save' and payload @> '{"stabilized":true}'::jsonb;
  if n <> 1 then raise exception 'T7 FAIL: death_save events for A = % (want 1)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and key = 'back_from_the_brink';
  if n <> 1 then raise exception 'T7 FAIL: back_from_the_brink awards for A = % (want 1)', n; end if;

  select count(*) into n from public.achievement_events
   where user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
     and event_type = 'death_save';
  if n <> 0 then raise exception 'T7 FAIL: no-failure death_save events for B = % (want 0)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and key = 'first_spell';
  if n <> 1 then raise exception 'REGRESSION FAIL: first_spell awards for A = % (want 1)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id in ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb')
     and key = 'first_character';
  if n <> 2 then raise exception 'REGRESSION FAIL: first_character awards for A+B = % (want 2)', n; end if;

  raise notice 'TEST1 ALL PASS';
end
$a$;

select 'TEST1 DONE' as result;
commit;
