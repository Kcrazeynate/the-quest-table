-- Auto-anim rehearsal — CLONE ONLY. Test 2: Item 1 in the SIGNED-IN
-- context (DM claims set): the RPC paths must keep writing exactly
-- their own rows (no synthesised twins), and a direct authenticated
-- UPDATE (the editor's shape) must synthesise nothing.
-- Run AFTER test1. Char A after test1: xp 811, hp 7, gold 200,
-- level 3, temp_hp 5; 6 change rows, all source 'auto'.

begin;

select set_config('request.jwt.claims',
  '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);

do $t$
declare
  v_a uuid := 'aa333333-3333-4333-8333-333333333333';
  v_rev integer;
  n integer;
begin
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 6 then raise exception 'T2 FAIL: baseline = % (want 6 from test1)', n; end if;

  -- S1: RPC XP change (the app path) -> exactly its own row.
  select revision into v_rev from public.characters where id = v_a;
  perform public.apply_character_change(v_a, '{"xp":901}'::jsonb, v_rev,
    'xp', 'XP 811 -> 901', 90, 'manual');
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 7 then raise exception 'T2 FAIL S1: changes = % (want 7)', n; end if;
  select count(*) into n from public.character_changes
   where character_id = v_a and source = 'auto';
  if n <> 6 then raise exception 'T2 FAIL S1: auto rows = % (want 6, RPC double-logged)', n; end if;

  -- S2: battle write-back shape (RPC, source 'battle') -> its own row only.
  select revision into v_rev from public.characters where id = v_a;
  perform public.apply_character_change(v_a, '{"hp":15}'::jsonb, v_rev,
    'hp', 'Battle: HP 7 -> 15', 8, 'battle');
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 8 then raise exception 'T2 FAIL S2: changes = % (want 8)', n; end if;
  select count(*) into n from public.character_changes
   where character_id = v_a and source = 'auto';
  if n <> 6 then raise exception 'T2 FAIL S2: auto rows = % (want 6)', n; end if;

  -- S3: editor save shape — direct UPDATE with a uid present.
  update public.characters set hp = 18, xp = 950 where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 8 then raise exception 'T2 FAIL S3: changes = % (want 8, editor synthesised)', n; end if;

  raise notice 'TEST2 ALL PASS';
end
$t$;

select 'TEST2 DONE' as result;
commit;
