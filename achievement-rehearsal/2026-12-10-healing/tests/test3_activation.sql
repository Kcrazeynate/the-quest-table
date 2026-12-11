-- Healing rehearsal — CLONE ONLY. Test 3, part 1 (pre-activation):
-- more attributed healing for H (crossing the 25 and 50 tiers),
-- plus a PRE-SYSTEM fixture event in the exact wave-2 shape that
-- must never count for either badge. Part 2 runs AFTER the
-- activation chunk (separate file, test3b).
--
-- H's attributed, healed-other totals entering this file:
--   test1: cast 7 + overheal 2 + player-flow 3 = 12
--   test2: stabilize 0 + tracker seq0 7        = 19
-- This file adds 15 + 15 + 6 = 36 -> 55 total.
-- Expected Healing Hands tiers after activation: {25, 50} — and
-- NOT 100: the pre-system fixture below carries hp_after 100 in
-- the old shape; if it leaked into the sum, H would reach 155.

begin;

select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);

select public.record_heal_attribution(
  'c2222222-2222-4222-8222-222222222222',
  'c1111111-1111-4111-8111-111111111111', 'spell', 0, 15, 'hl-battle-2', 0) as c0;
select public.record_heal_attribution(
  'c3333333-3333-4333-8333-333333333333',
  'c1111111-1111-4111-8111-111111111111', 'spell', 3, 18, 'hl-battle-2', 1) as c1;
select public.record_heal_attribution(
  'c2222222-2222-4222-8222-222222222222',
  'c1111111-1111-4111-8111-111111111111', 'spell', 5, 11, 'hl-battle-2', 2) as c2;

-- Pre-system fixture: a wave-2-era heal event, verbatim shape
-- (no lifesave flag, no attributed, no hp_healed), inserted
-- directly as the old trigger would have written it.
insert into public.achievement_events
  (user_id, event_type, campaign_id, party_id, character_id, payload, idempotency_key)
values
  ('a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'heal',
   'd2222222-2222-4222-8222-222222222222',
   'd1111111-1111-4111-8111-111111111111',
   'c2222222-2222-4222-8222-222222222222',
   '{"target_character_id":"c2222222-2222-4222-8222-222222222222","target_was_down":true,"hp_before":0,"hp_after":100}'::jsonb,
   'hl-presystem-fixture');

do $a$
declare n integer;
begin
  select count(*) into n from public.user_achievements
   where key in ('lifesaver', 'healing_hands')
     and user_id in ('33333333-3333-4333-8333-333333333333',
                     'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1',
                     'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2',
                     'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3');
  if n <> 0 then raise exception 'T3 FAIL: % pre-activation awards (want 0)', n; end if;
  raise notice 'TEST3 PART1 PASS';
end
$a$;

select 'TEST3 PART1 DONE' as result;
commit;
