-- ===========================================================================
-- Achievement Tracker — Healing phase ACTIVATION chunk
-- ===========================================================================
-- Status: CLONE-REHEARSED 2026-12-10 (clone only). NOT APPROVED FOR
-- PRODUCTION — runs only on Nathan's separate Go, AFTER the healing
-- chunk and AFTER the app build that feeds it is live (the Wave 2
-- J1 lesson: never activate a rule before its capture path ships).
--
-- Design: healing-tracking-design.md §3 / §7 Step 4 (LOCKED).
--   * lifesaver: flag_field target_was_down -> lifesave, active.
--     This one change is the retroactivity lock: every heal event
--     recorded before the attribution system landed has NO lifesave
--     flag, so no recheck can ever award Lifesaver from them.
--   * healing_hands: active (sum_payload over attributed,
--     healed-other heal events; pre-system events carry neither
--     hp_healed nor attributed:true, so they contribute nothing).
-- Post-check: 23 definitions, 22 active (a_story_worth_playing
-- stays deferred), validator clean.
-- Idempotent: safe to re-run. One transaction.
-- ===========================================================================

begin;

update public.achievement_definitions
   set flag_field = 'lifesave', active = true
 where key = 'lifesaver';

update public.achievement_definitions
   set active = true
 where key = 'healing_hands';

do $do$
declare
  v_total integer;
  v_active integer;
begin
  perform public.validate_achievement_definitions();
  select count(*), count(*) filter (where active)
    into v_total, v_active
    from public.achievement_definitions;
  if v_total <> 23 then
    raise exception 'achievement_definitions has % rows, expected 23.', v_total;
  end if;
  if v_active <> 22 then
    raise exception 'achievement_definitions has % active rows, expected 22 (a_story_worth_playing stays deferred).', v_active;
  end if;
  if (select flag_field from public.achievement_definitions
       where key = 'lifesaver') <> 'lifesave' then
    raise exception 'lifesaver flag_field must be lifesave after activation.';
  end if;
  if exists (select 1 from public.achievement_definitions
              where key = 'a_story_worth_playing' and active is true) then
    raise exception 'a_story_worth_playing must stay inactive (deferred).';
  end if;
end
$do$;

commit;
