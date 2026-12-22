-- Fix 198 DB assertions (CLONE ONLY). Run after each phase of
-- fix198-battle-probe.js. $PHASE is substituted by the caller
-- (victory|defeat) via sed before running; expected event text and
-- log title differ per phase.
select
  (select count(*) from public.dm_events
    where campaign_id = '71570000-0000-4000-8000-000000000103'
      and kind = 'custom' and text = 'Defeat!') as terminal_events,
  (select terminal_result from public.battle_state
    where campaign_id = '71570000-0000-4000-8000-000000000103') as terminal_result,
  (select count(*) from public.log_entries
    where campaign_id = '71570000-0000-4000-8000-000000000103'
      and title = 'Battle lost') as battle_log_entries,
  (select count(*) from public.log_effects le
     join public.log_entries e on e.id = le.log_id
    where e.campaign_id = '71570000-0000-4000-8000-000000000103'
      and e.title = 'Battle lost' and le.kind = 'xp') as xp_effect_rows;
