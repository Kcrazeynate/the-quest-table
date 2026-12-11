-- Auto-anim rehearsal — CLONE ONLY. Test 1: Item 1 synthesis trigger,
-- SERVER-SIDE context. This file deliberately never sets
-- request.jwt.claims, so auth.uid() is NULL throughout — exactly the
-- scene-end hook / DM-agent writer context. Run AFTER fixture.sql.
-- Char A (aa333333): starts xp 711, hp 21, gold 100, level 2, temp 0.

begin;

do $t$
declare
  v_a uuid := 'aa333333-3333-4333-8333-333333333333';
  v_v uuid := 'aa555555-5555-4555-8555-555555555555';
  n integer;
  n_heal0 integer;
  r record;
begin
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 0 then raise exception 'T1 FAIL: baseline changes for A = % (want 0)', n; end if;
  select count(*) into n_heal0 from public.achievement_events
   where event_type = 'heal' and payload ->> 'target_character_id' = v_a::text;

  -- S1: worker XP PATCH 711 -> 801 (tonight's exact gap).
  update public.characters set xp = 801 where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 1 then raise exception 'T1 FAIL S1: changes after XP patch = % (want 1)', n; end if;
  select * into r from public.character_changes where character_id = v_a;
  if r.kind <> 'xp' or r.amount <> 90 or r.source <> 'auto'
     or (r.meta ->> 'xp_from')::int <> 711 or (r.meta ->> 'xp_to')::int <> 801
     or r.campaign_id <> 'aa222222-2222-4222-8222-222222222222'::uuid
     or r.party_id is not null
     or r.detail <> 'XP 711 -> 801 (auto)' then
    raise exception 'T1 FAIL S1: row shape wrong: kind=% amount=% source=% meta=% camp=% party=% detail=%',
      r.kind, r.amount, r.source, r.meta, r.campaign_id, r.party_id, r.detail;
  end if;

  -- S2: worker HP PATCH 21 -> 0 (a "down" moment).
  update public.characters set hp = 0 where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 2 then raise exception 'T1 FAIL S2: changes = % (want 2)', n; end if;
  select * into r from public.character_changes
   where character_id = v_a and kind = 'hp';
  if r.amount <> -21 or (r.meta ->> 'hp_to')::int <> 0 or r.source <> 'auto' then
    raise exception 'T1 FAIL S2: hp row wrong: amount=% meta=%', r.amount, r.meta;
  end if;
  select count(*) into n from public.achievement_events
   where event_type = 'heal' and payload ->> 'target_character_id' = v_a::text;
  if n <> n_heal0 then raise exception 'T1 FAIL S2: heal events moved (% -> %)', n_heal0, n; end if;

  -- S3: worker heal 0 -> 7. Row yes; heal event NO (null-uid guard).
  update public.characters set hp = 7 where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 3 then raise exception 'T1 FAIL S3: changes = % (want 3)', n; end if;
  select count(*) into n from public.achievement_events
   where event_type = 'heal' and payload ->> 'target_character_id' = v_a::text;
  if n <> n_heal0 then raise exception 'T1 FAIL S3: heal events moved (% -> %)', n_heal0, n; end if;

  -- S4: multi-field PATCH (xp +10, gold +50) -> exactly two rows.
  update public.characters set xp = 811, gold = 150 where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 5 then raise exception 'T1 FAIL S4: changes = % (want 5)', n; end if;
  select count(*) into n from public.character_changes
   where character_id = v_a and kind = 'xp' and amount = 10 and source = 'auto';
  if n <> 1 then raise exception 'T1 FAIL S4: xp +10 auto rows = % (want 1)', n; end if;
  select count(*) into n from public.character_changes
   where character_id = v_a and kind = 'gold' and amount = 50 and source = 'auto';
  if n <> 1 then raise exception 'T1 FAIL S4: gold +50 auto rows = % (want 1)', n; end if;

  -- S5: no-op PATCH and a non-stat PATCH -> no rows.
  update public.characters set xp = 811 where id = v_a;
  update public.characters set name = 'AA Milo' where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 5 then raise exception 'T1 FAIL S5: changes = % (want 5)', n; end if;

  -- S6: level 2 -> 3. amount is the NEW level (RPC convention).
  update public.characters set level = 3 where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 6 then raise exception 'T1 FAIL S6: changes = % (want 6)', n; end if;
  select * into r from public.character_changes
   where character_id = v_a and kind = 'level';
  if r.amount <> 3 or (r.meta ->> 'level_from')::int <> 2
     or (r.meta ->> 'level_to')::int <> 3 then
    raise exception 'T1 FAIL S6: level row wrong: amount=% meta=%', r.amount, r.meta;
  end if;

  -- S7: repair opt-out GUC suppresses synthesis.
  perform set_config('app.suppress_change_synth', '1', true);
  update public.characters set gold = 200 where id = v_a;
  perform set_config('app.suppress_change_synth', '', true);
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 6 then raise exception 'T1 FAIL S7: changes = % (want 6, opt-out leaked)', n; end if;

  -- S8: temp_hp alone is out of v1 scope -> no row.
  update public.characters set temp_hp = 5 where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 6 then raise exception 'T1 FAIL S8: changes = % (want 6)', n; end if;

  -- S9: vault character (no table) -> no row.
  update public.characters set xp = 150 where id = v_v;
  select count(*) into n from public.character_changes where character_id = v_v;
  if n <> 0 then raise exception 'T1 FAIL S9: vault changes = % (want 0)', n; end if;

  raise notice 'TEST1 ALL PASS';
end
$t$;

select 'TEST1 DONE' as result;
commit;
