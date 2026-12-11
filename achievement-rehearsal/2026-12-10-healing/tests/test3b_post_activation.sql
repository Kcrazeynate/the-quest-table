-- Healing rehearsal — CLONE ONLY. Test 3, part 2: runs AFTER
-- migrations/achievement-activation-healing.sql on the clone.
-- Per-user recheck (the production Step 5 shape), then validator
-- probes and the Wave 1 + Wave 2 regression sweep.

begin;

-- Recheck as each user (recheck only replays the caller's events).
select set_config('request.jwt.claims',
  '{"sub":"a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1","role":"authenticated"}', true);
select public.recheck_achievements(30) as h_recheck;
select set_config('request.jwt.claims',
  '{"sub":"c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3","role":"authenticated"}', true);
select public.recheck_achievements(30) as g_recheck;
select set_config('request.jwt.claims',
  '{"sub":"b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2","role":"authenticated"}', true);
select public.recheck_achievements(30) as t_recheck;
select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
select public.recheck_achievements(30) as dm_recheck;
-- Second full pass as H: recheck must be idempotent.
select set_config('request.jwt.claims',
  '{"sub":"a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1","role":"authenticated"}', true);
select public.recheck_achievements(30) as h_recheck_2;

do $a$
declare
  n integer;
  tiers int[];
begin
  -- H: Lifesaver from the attributed lifesave events.
  select count(*) into n from public.user_achievements
   where user_id = 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1' and key = 'lifesaver';
  if n <> 1 then raise exception 'T3 FAIL: H lifesaver awards = % (want 1)', n; end if;

  -- H: Healing Hands tiers exactly {25, 50} from a 55 total; the
  -- pre-system fixture (100 in the old shape) contributed nothing.
  select array_agg(tier order by tier) into tiers
    from public.user_achievements
   where user_id = 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1'
     and key = 'healing_hands';
  if tiers is distinct from array[25, 50] then
    raise exception 'T3 FAIL: H healing_hands tiers = % (want {25,50})', tiers;
  end if;

  -- G: Lifesaver via the player stabilize (test2 S3); no Healing
  -- Hands tier (G's total is 6, below 25).
  select count(*) into n from public.user_achievements
   where user_id = 'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3' and key = 'lifesaver';
  if n <> 1 then raise exception 'T3 FAIL: G lifesaver awards = % (want 1)', n; end if;
  select count(*) into n from public.user_achievements
   where user_id = 'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3' and key = 'healing_hands';
  if n <> 0 then raise exception 'T3 FAIL: G healing_hands awards = % (want 0)', n; end if;

  -- T: self-saves never counted — no Lifesaver, no tiers (T's one
  -- healed-other tracker heal was 3 HP, below tier I anyway).
  select count(*) into n from public.user_achievements
   where user_id = 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2'
     and key in ('lifesaver', 'healing_hands');
  if n <> 0 then raise exception 'T3 FAIL: T lifesaver/healing_hands = % (want 0)', n; end if;

  -- DM: unattributed heals credit the applier as events but carry
  -- lifesave:false — no Lifesaver for the DM (the J1 unfairness is
  -- gone for attributed play, and bare manual saves earn nothing).
  select count(*) into n from public.user_achievements
   where user_id = '33333333-3333-4333-8333-333333333333'
     and key in ('lifesaver', 'healing_hands');
  if n <> 0 then raise exception 'T3 FAIL: DM lifesaver/healing_hands = % (want 0)', n; end if;

  raise notice 'TEST3 AWARD ASSERTIONS PASS';
end
$a$;

-- ---------- Validator probes ----------
do $v$
declare v_raised boolean := false;
begin
  begin
    insert into public.achievement_definitions
      (key, name, image, how, rule_type, event_type, tier_steps, active)
    values
      ('hl_bad_def', 'Bad', 'bad', 'bad', 'sum_payload', 'heal',
       array[5, 10], false);
  exception when others then v_raised := true;
  end;
  if not v_raised then
    raise exception 'T3 FAIL: sum_payload def without value_field was accepted';
  end if;

  insert into public.achievement_definitions
    (key, name, image, how, rule_type, event_type, value_field,
     value_source, payload_filter, tier_steps, active)
  values
    ('hl_probe_def', 'Probe', 'probe', 'probe', 'sum_payload', 'heal',
     'hp_healed', 'payload', '{"attributed": true}'::jsonb,
     array[5, 10], false);
  delete from public.achievement_definitions where key = 'hl_probe_def';
  perform public.validate_achievement_definitions();
  raise notice 'TEST3 VALIDATOR PASS';
end
$v$;

-- ---------- Wave 1 + Wave 2 regression sweep ----------
-- natural_20 for G via the roll trigger.
insert into public.rolls (campaign_id, roller, label, result, detail, "natural")
values ('d2222222-2222-4222-8222-222222222222', 'hlg', 'd20', 23,
        'd20 + 3 = 23 [rolls 20]', 20);
-- first_spell for G via a slot change row (wave-1 path).
insert into public.character_changes
  (campaign_id, character_id, kind, detail, amount, source, meta, party_id)
values ('d2222222-2222-4222-8222-222222222222',
        'c3333333-3333-4333-8333-333333333333', 'slot', 'Cast Fireball',
        3, 'app', '{"spell":"Fireball"}'::jsonb,
        'd1111111-1111-4111-8111-111111111111');
-- boss_slayer via record_combat_outcome (wave-2 path): boss down,
-- H and T standing, nobody dropped -> also flawless.
delete from public.combatants where campaign_id = 'd2222222-2222-4222-8222-222222222222';
insert into public.combatants (campaign_id, name, initiative, hp, max_hp, side, is_boss, character_id) values
  ('d2222222-2222-4222-8222-222222222222', 'HL Boss', 15, 0, 40, 'enemy', true, null),
  ('d2222222-2222-4222-8222-222222222222', 'HL Goblin', 10, 0, 7, 'enemy', false, null),
  ('d2222222-2222-4222-8222-222222222222', 'HL Healer', 12, 14, 14, 'party', false, 'c1111111-1111-4111-8111-111111111111'),
  ('d2222222-2222-4222-8222-222222222222', 'HL Target', 11, 12, 12, 'party', false, 'c2222222-2222-4222-8222-222222222222');
select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-4333-8333-333333333333","role":"authenticated"}', true);
select public.record_combat_outcome(
  'd2222222-2222-4222-8222-222222222222', 'hl-boss-battle',
  false, true,
  array['c1111111-1111-4111-8111-111111111111',
        'c2222222-2222-4222-8222-222222222222']::uuid[],
  array['c1111111-1111-4111-8111-111111111111',
        'c2222222-2222-4222-8222-222222222222']::uuid[]) as outcome;

do $r$
declare n integer;
begin
  select count(*) into n from public.user_achievements
   where user_id = 'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3' and key = 'natural_20';
  if n <> 1 then raise exception 'REGRESSION FAIL: G natural_20 = % (want 1)', n; end if;
  select count(*) into n from public.user_achievements
   where user_id = 'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3' and key = 'first_spell';
  if n <> 1 then raise exception 'REGRESSION FAIL: G first_spell = % (want 1)', n; end if;
  select count(*) into n from public.user_achievements
   where user_id in ('a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1',
                     'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2')
     and key = 'boss_slayer';
  if n <> 2 then raise exception 'REGRESSION FAIL: boss_slayer H+T = % (want 2)', n; end if;
  select count(*) into n from public.user_achievements
   where user_id in ('a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1',
                     'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1',
                     'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2',
                     'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3')
     and key = 'first_character';
  if n < 3 then raise exception 'REGRESSION FAIL: first_character awards = % (want >= 3)', n; end if;
  raise notice 'TEST3 REGRESSION PASS';
end
$r$;

select 'TEST3 DONE' as result;
commit;
