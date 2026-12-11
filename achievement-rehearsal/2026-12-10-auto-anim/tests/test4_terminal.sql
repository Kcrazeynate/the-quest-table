-- Auto-anim rehearsal — CLONE ONLY. Test 4: Item 2 — fire_battle_
-- terminal_once + the defeat preset. DM claims throughout (except
-- S9). dm_events for the fixture campaign start at 0 and only this
-- file writes them, so counts are cumulative and exact.
-- Battle keys are generated from clock_timestamp() per scenario:
-- in production a battle key IS a real timestamp (the earliest
-- combatant's created_at), and the RPC's manual-victory check
-- compares event times against it, so synthetic past keys would
-- false-match earlier scenarios' events. Run AFTER test3.

begin;

select set_config('request.jwt.claims',
  '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);

do $t$
declare
  v_camp uuid := 'aa222222-2222-4222-8222-222222222222';
  v_a uuid := 'aa333333-3333-4333-8333-333333333333';
  v_b uuid := 'aa444444-4444-4444-8444-444444444444';
  v_id uuid;
  v_key text;
  n integer;
  v_raised boolean;
begin
  -- ============ S1: mid-battle — one enemy down, one standing ====
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  delete from public.combatants where campaign_id = v_camp;
  insert into public.combatants (campaign_id, name, side, hp, max_hp, character_id, initiative) values
    (v_camp, 'AA Milo', 'party', 10, 21, v_a, 12),
    (v_camp, 'AA Sylvie', 'party', 10, 17, v_b, 3),
    (v_camp, 'AA Goblin 1', 'enemy', 0, 20, null, 8),
    (v_camp, 'AA Goblin 2', 'enemy', 5, 20, null, 7);
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, false);
  if v_id is not null then raise exception 'T4 FAIL S1: victory fired mid-battle'; end if;
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'defeat', true, false);
  if v_id is not null then raise exception 'T4 FAIL S1: defeat fired mid-battle'; end if;

  -- ============ S2: last enemy drops -> Victory, exactly once =====
  update public.combatants set hp = 0
   where campaign_id = v_camp and name = 'AA Goblin 2';
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, false);
  if v_id is null then raise exception 'T4 FAIL S2: victory did not fire'; end if;
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 1 then raise exception 'T4 FAIL S2: dm_events = % (want 1)', n; end if;
  if not exists (select 1 from public.dm_events
                  where id = v_id and kind = 'custom' and text = 'Victory!'
                    and effect = 'sparkle' and target_character is null) then
    raise exception 'T4 FAIL S2: victory event row shape wrong';
  end if;
  if (select terminal_result from public.battle_state where campaign_id = v_camp) <> 'victory' then
    raise exception 'T4 FAIL S2: marker not set to victory';
  end if;
  -- Reload / re-observe: the marker blocks a second fire.
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, false);
  if v_id is not null then raise exception 'T4 FAIL S2: victory fired twice'; end if;
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 1 then raise exception 'T4 FAIL S2: dm_events = % after refire (want 1)', n; end if;

  -- ============ S3: manual Victory! first -> automation stands down
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  update public.battle_state
     set terminal_battle_key = null, terminal_result = null
   where campaign_id = v_camp;
  delete from public.combatants where campaign_id = v_camp;
  insert into public.combatants (campaign_id, name, side, hp, max_hp, character_id, initiative) values
    (v_camp, 'AA Milo', 'party', 10, 21, v_a, 12),
    (v_camp, 'AA Orc', 'enemy', 0, 30, null, 9);
  perform public.fire_dm_preset(v_camp, 'victory');
  -- Production ordering, modelled: the manual fire is its own
  -- transaction there, so its created_at (now()) lands AFTER the
  -- battle key (the earliest combatant's created_at). This file is
  -- one transaction, where now() is frozen at file start — stamp
  -- the manual event with wall-clock time to match production.
  update public.dm_events set created_at = clock_timestamp()
   where campaign_id = v_camp and text = 'Victory!';
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 2 then raise exception 'T4 FAIL S3: dm_events = % after manual (want 2)', n; end if;
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, false);
  if v_id is not null then raise exception 'T4 FAIL S3: auto fired after manual victory'; end if;
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 2 then raise exception 'T4 FAIL S3: dm_events = % (want 2)', n; end if;
  if (select terminal_battle_key from public.battle_state where campaign_id = v_camp) <> v_key then
    raise exception 'T4 FAIL S3: marker not taken by the manual-first path';
  end if;

  -- ============ S4: party wipe -> Defeat once; Victory blocked ====
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  update public.battle_state
     set terminal_battle_key = null, terminal_result = null
   where campaign_id = v_camp;
  delete from public.combatants where campaign_id = v_camp;
  insert into public.combatants (campaign_id, name, side, hp, max_hp, character_id, initiative) values
    (v_camp, 'AA Milo', 'party', 0, 21, v_a, 12),
    (v_camp, 'AA Sylvie', 'party', 0, 17, v_b, 3),
    (v_camp, 'AA Ogre', 'enemy', 10, 40, null, 9);
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'defeat', true, true);
  if v_id is null then raise exception 'T4 FAIL S4: defeat did not fire on wipe'; end if;
  if not exists (select 1 from public.dm_events
                  where id = v_id and kind = 'custom' and text = 'Defeat!'
                    and effect = 'down' and target_character is null) then
    raise exception 'T4 FAIL S4: defeat event row shape wrong';
  end if;
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 3 then raise exception 'T4 FAIL S4: dm_events = % (want 3)', n; end if;
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, true);
  if v_id is not null then raise exception 'T4 FAIL S4: victory fired for a wiped party'; end if;

  -- ============ S5: enemies fled/removed, zero kills (Nathan's rule)
  update public.battle_state
     set terminal_battle_key = null, terminal_result = null
   where campaign_id = v_camp;
  delete from public.combatants where campaign_id = v_camp;
  insert into public.combatants (campaign_id, name, side, hp, max_hp, character_id, initiative) values
    (v_camp, 'AA Milo', 'party', 10, 21, v_a, 12),
    (v_camp, 'AA Sylvie', 'party', 9, 17, v_b, 3);
  -- Negative control: nobody ever saw an enemy -> not a battle.
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', false, false);
  if v_id is not null then raise exception 'T4 FAIL S5a: victory fired with no enemy ever seen'; end if;
  -- The party drove the field; the enemies ran. Victory is victory.
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, false);
  if v_id is null then raise exception 'T4 FAIL S5b: victory did not fire after a rout'; end if;
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 4 then raise exception 'T4 FAIL S5: dm_events = % (want 4)', n; end if;

  -- ============ S6: no-enemy tracker (non-combat use) =============
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  update public.battle_state
     set terminal_battle_key = null, terminal_result = null
   where campaign_id = v_camp;
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', false, false);
  if v_id is not null then raise exception 'T4 FAIL S6: victory fired on a party-only tracker'; end if;
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'defeat', false, false);
  if v_id is not null then raise exception 'T4 FAIL S6: defeat fired on a party-only tracker'; end if;

  -- ============ S7: enemy standing at clear -> neither ============
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  delete from public.combatants where campaign_id = v_camp;
  insert into public.combatants (campaign_id, name, side, hp, max_hp, character_id, initiative) values
    (v_camp, 'AA Milo', 'party', 10, 21, v_a, 12),
    (v_camp, 'AA Orc', 'enemy', 10, 30, null, 9);
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, false);
  if v_id is not null then raise exception 'T4 FAIL S7: victory fired with an enemy standing'; end if;
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'defeat', true, false);
  if v_id is not null then raise exception 'T4 FAIL S7: defeat fired with the party standing'; end if;
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 4 then raise exception 'T4 FAIL S7: dm_events = % (want 4)', n; end if;

  -- ============ S8: first terminal state wins (marker isolation) ==
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  update public.battle_state
     set terminal_battle_key = null, terminal_result = null
   where campaign_id = v_camp;
  delete from public.combatants where campaign_id = v_camp;
  insert into public.combatants (campaign_id, name, side, hp, max_hp, character_id, initiative) values
    (v_camp, 'AA Milo', 'party', 10, 21, v_a, 12),
    (v_camp, 'AA Orc', 'enemy', 0, 30, null, 9);
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, false);
  if v_id is null then raise exception 'T4 FAIL S8: victory did not fire'; end if;
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 5 then raise exception 'T4 FAIL S8: dm_events = % (want 5)', n; end if;
  -- The fight "resumes": the orc was only playing dead (hp back up)
  -- and now drops the party. Re-verification alone would PASS this
  -- defeat — only the marker may block it.
  update public.combatants set hp = 10 where campaign_id = v_camp and side = 'enemy';
  update public.combatants set hp = 0 where campaign_id = v_camp and side = 'party';
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'defeat', true, true);
  if v_id is not null then raise exception 'T4 FAIL S8: defeat fired after victory for the same battle'; end if;
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 5 then raise exception 'T4 FAIL S8: dm_events = % (want 5)', n; end if;

  -- ============ S11: mutual wipe -> neither =======================
  v_key := to_char(clock_timestamp(), 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
  update public.battle_state
     set terminal_battle_key = null, terminal_result = null
   where campaign_id = v_camp;
  update public.combatants set hp = 0 where campaign_id = v_camp;
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'victory', true, true);
  if v_id is not null then raise exception 'T4 FAIL S11: victory fired on a mutual wipe'; end if;
  v_id := public.fire_battle_terminal_once(v_camp, v_key, 'defeat', true, true);
  if v_id is not null then raise exception 'T4 FAIL S11: defeat fired on a mutual wipe'; end if;

  -- ============ S10: manual Defeat! preset + whitelist intact =====
  perform public.fire_dm_preset(v_camp, 'defeat');
  select count(*) into n from public.dm_events where campaign_id = v_camp;
  if n <> 6 then raise exception 'T4 FAIL S10: dm_events = % (want 6)', n; end if;
  if not exists (select 1 from public.dm_events
                  where campaign_id = v_camp and text = 'Defeat!' and effect = 'down'
                    and kind = 'custom') then
    raise exception 'T4 FAIL S10: manual defeat event missing/wrong';
  end if;
  v_raised := false;
  begin
    perform public.fire_dm_preset(v_camp, 'bogus');
  exception when others then v_raised := true;
  end;
  if not v_raised then raise exception 'T4 FAIL S10: bogus preset did not raise'; end if;
  v_raised := false;
  begin
    perform public.fire_battle_terminal_once(v_camp, '2026-12-11T03:00:00.000Z', 'draw', true, false);
  exception when others then v_raised := true;
  end;
  if not v_raised then raise exception 'T4 FAIL S10: bogus result did not raise'; end if;

  raise notice 'TEST4 (DM parts) ALL PASS';
end
$t$;

-- ============ S9: a non-DM caller is rejected =====================
do $t$
declare
  v_camp uuid := 'aa222222-2222-4222-8222-222222222222';
  v_raised boolean := false;
begin
  perform set_config('request.jwt.claims',
    '{"sub":"55555555-5555-4555-8555-555555555555","role":"authenticated"}', true);
  begin
    perform public.fire_battle_terminal_once(v_camp, '2026-12-11T04:00:00.000Z', 'victory', true, false);
  exception when others then v_raised := true;
  end;
  if not v_raised then raise exception 'T4 FAIL S9: non-DM call did not raise'; end if;
  raise notice 'TEST4 S9 PASS';
end
$t$;

select 'TEST4 DONE' as result;
commit;
