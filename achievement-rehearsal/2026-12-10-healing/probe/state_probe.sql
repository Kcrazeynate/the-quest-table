select jsonb_build_object(
  'defs_total', (select count(*) from public.achievement_definitions),
  'defs_active', (select count(*) from public.achievement_definitions where active),
  'lifesaver_active', (select active from public.achievement_definitions where key='lifesaver'),
  'healing_hands_exists', (exists (select 1 from public.achievement_definitions where key='healing_hands')),
  'apply_args', (select pg_get_function_identity_arguments(oid) from pg_proc where pronamespace='public'::regnamespace and proname='apply_character_change' limit 1),
  'heal_trg_body_matches_wave2', (select pg_get_functiondef(oid) ilike '%target_was_down%' and pg_get_functiondef(oid) not ilike '%actor_character_id%' from pg_proc where pronamespace='public'::regnamespace and proname='trg_achievement_heal' limit 1),
  'evaluate_has_sum_payload', (select pg_get_functiondef(oid) ilike '%sum_payload%' from pg_proc where pronamespace='public'::regnamespace and proname='evaluate_achievements' limit 1),
  'rule_type_check', (select pg_get_constraintdef(oid) from pg_constraint where conrelid='public.achievement_definitions'::regclass and conname like '%rule_type%' limit 1),
  'has_stabilize_rpc', (exists (select 1 from pg_proc where pronamespace='public'::regnamespace and proname='stabilize_character')),
  'has_record_heal_rpc', (exists (select 1 from pg_proc where pronamespace='public'::regnamespace and proname='record_heal_attribution')),
  'events', (select count(*) from public.achievement_events),
  'awards', (select count(*) from public.user_achievements)
) as state;
