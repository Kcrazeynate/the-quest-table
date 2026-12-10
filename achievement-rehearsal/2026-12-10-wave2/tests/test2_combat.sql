-- Wave 2 rehearsal — CLONE ONLY. Test 2: record_combat_outcome.
-- Fixture ids as in test1. All calls inside one transaction with
-- local JWT claims (the Management API endpoint pools connections;
-- an explicit transaction pins one backend so auth.uid() holds).
begin;

select set_config('request.jwt.claims',
  '{"sub":"22222222-2222-4222-8222-222222222222","role":"authenticated"}', true);

-- ---------- Battle 1: boss down, B dropped, A sole survivor ----------
delete from public.combatants where campaign_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
insert into public.combatants (campaign_id, name, initiative, hp, max_hp, side, is_boss, character_id) values
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Boss', 15, 0, 40, 'enemy', true, null),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Goblin', 10, 0, 7, 'enemy', false, null),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Alpha', 12, 15, 20, 'party', false, 'e1111111-1111-4111-8111-111111111111'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Bravo', 11, 0, 12, 'party', false, 'e2222222-2222-4222-8222-222222222222');

select public.record_combat_outcome(
  'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2r-battle-1',
  true,   -- anyone_dropped (Bravo at 0)
  true,   -- boss_defeated
  array['e1111111-1111-4111-8111-111111111111']::uuid[],
  array['e1111111-1111-4111-8111-111111111111',
        'e2222222-2222-4222-8222-222222222222']::uuid[]
) as battle1_result;

-- Idempotency: the same battle key again must record nothing.
select public.record_combat_outcome(
  'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2r-battle-1',
  true, true,
  array['e1111111-1111-4111-8111-111111111111']::uuid[],
  array['e1111111-1111-4111-8111-111111111111',
        'e2222222-2222-4222-8222-222222222222']::uuid[]
) as battle1_retry_result;

-- ---------- Battle 2: boss ALIVE (app claims defeated; RPC must override),
-- nobody dropped, both survive -> flawless for both, no boss_slayer ----------
delete from public.combatants where campaign_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
insert into public.combatants (campaign_id, name, initiative, hp, max_hp, side, is_boss, character_id) values
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Boss', 15, 30, 40, 'enemy', true, null),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Goblin', 10, 5, 7, 'enemy', false, null),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Alpha', 12, 20, 20, 'party', false, 'e1111111-1111-4111-8111-111111111111'),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Bravo', 11, 12, 12, 'party', false, 'e2222222-2222-4222-8222-222222222222');

select public.record_combat_outcome(
  'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2r-battle-2',
  false,  -- anyone_dropped
  true,   -- boss_defeated (claimed; boss is at 30 HP -> override)
  array['e1111111-1111-4111-8111-111111111111',
        'e2222222-2222-4222-8222-222222222222']::uuid[],
  array['e1111111-1111-4111-8111-111111111111',
        'e2222222-2222-4222-8222-222222222222']::uuid[]
) as battle2_result;

-- ---------- Battle 3: solo participant gates ----------
delete from public.combatants where campaign_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
insert into public.combatants (campaign_id, name, initiative, hp, max_hp, side, is_boss, character_id) values
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Goblin', 10, 0, 7, 'enemy', false, null),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2 Alpha', 12, 20, 20, 'party', false, 'e1111111-1111-4111-8111-111111111111');

select public.record_combat_outcome(
  'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2r-battle-3',
  false, false,
  array['e1111111-1111-4111-8111-111111111111']::uuid[],
  array['e1111111-1111-4111-8111-111111111111']::uuid[]
) as battle3_result;

-- ---------- Negative: a player (not DM) must be rejected ----------
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","role":"authenticated"}', true);
do $neg$
declare
  v_rejected boolean := false;
begin
  begin
    perform public.record_combat_outcome(
      'dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'w2r-battle-x',
      false, false, '{}'::uuid[], '{}'::uuid[]);
  exception when others then
    v_rejected := true;
  end;
  if not v_rejected then
    raise exception 'NEG FAIL: player call was NOT rejected';
  end if;
end
$neg$;

-- ---------- Assertions ----------
do $a$
declare n integer;
begin
  select count(*) into n from public.achievement_events
   where event_type = 'combat_ended'
     and payload ->> 'campaign_id' = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd'
     and idempotency_key like 'combat:%:w2r-battle-1:%';
  if n <> 1 then raise exception 'B1 FAIL: battle1 combat_ended events = % (want 1, survivor only)', n; end if;

  select count(*) into n from public.achievement_events
   where event_type = 'combat_ended'
     and idempotency_key like 'combat:%:w2r-battle-1:%'
     and payload @> '{"boss_defeated":true,"flawless":false,"last_one_standing":true}'::jsonb;
  if n <> 1 then raise exception 'B1 FAIL: battle1 payload flags wrong (count %)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and key = 'boss_slayer';
  if n <> 1 then raise exception 'B1 FAIL: boss_slayer for A = % (want 1)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and key = 'last_one_standing';
  if n <> 1 then raise exception 'B1 FAIL: last_one_standing for A = % (want 1)', n; end if;

  select count(*) into n from public.user_achievements
   where user_id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' and key = 'boss_slayer';
  if n <> 0 then raise exception 'B1 FAIL: dropped B earned boss_slayer, count % (J2 says survivors only)', n; end if;

  select count(*) into n from public.achievement_events
   where event_type = 'combat_ended'
     and idempotency_key like 'combat:%:w2r-battle-2:%'
     and payload @> '{"boss_defeated":false,"flawless":true}'::jsonb;
  if n <> 2 then raise exception 'B2 FAIL: battle2 events with override+flawless = % (want 2)', n; end if;

  select count(*) into n from public.user_achievements
   where key = 'flawless_victory'
     and user_id in ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
  if n <> 2 then raise exception 'B2 FAIL: flawless_victory awards = % (want 2)', n; end if;

  select count(*) into n from public.achievement_events
   where event_type = 'combat_ended'
     and idempotency_key like 'combat:%:w2r-battle-3:%'
     and payload @> '{"flawless":false,"last_one_standing":false}'::jsonb;
  if n <> 1 then raise exception 'B3 FAIL: solo battle gates wrong (count %)', n; end if;

  raise notice 'TEST2 ALL PASS';
end
$a$;

select 'TEST2 DONE' as result;
commit;
