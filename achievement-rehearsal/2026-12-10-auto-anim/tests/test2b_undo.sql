-- Auto-anim rehearsal — CLONE ONLY. Test 2b: a synthesised row is
-- undoable through the existing undo_character_change RPC.
-- Phase 1 runs with NO claims (server-side PATCH creates the row);
-- phase 2 sets DM claims and undoes it. Run AFTER test2.
-- Char A after test2: xp 950, hp 18; 8 change rows, 6 of them 'auto'.

begin;

do $t$
declare
  v_a uuid := 'aa333333-3333-4333-8333-333333333333';
  n integer;
  v_row uuid;
begin
  -- Phase 1: server-side PATCH 950 -> 1040 creates one 'auto' row.
  update public.characters set xp = 1040 where id = v_a;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 9 then raise exception 'T2b FAIL P1: changes = % (want 9)', n; end if;
  select id into v_row from public.character_changes
   where character_id = v_a and source = 'auto' and kind = 'xp'
   order by created_at desc limit 1;

  -- Phase 2: the DM undoes it.
  perform set_config('request.jwt.claims',
    '{"sub":"44444444-4444-4444-8444-444444444444","role":"authenticated"}', true);
  perform public.undo_character_change(v_row);

  select xp into n from public.characters where id = v_a;
  if n <> 950 then raise exception 'T2b FAIL P2: xp after undo = % (want 950)', n; end if;
  select count(*) into n from public.character_changes where character_id = v_a;
  if n <> 9 then raise exception 'T2b FAIL P2: changes = % (want 9, undo wrote a row)', n; end if;
  if not exists (select 1 from public.character_changes
                  where id = v_row and undone) then
    raise exception 'T2b FAIL P2: row not marked undone';
  end if;

  raise notice 'TEST2B ALL PASS';
end
$t$;

select 'TEST2B DONE' as result;
commit;
