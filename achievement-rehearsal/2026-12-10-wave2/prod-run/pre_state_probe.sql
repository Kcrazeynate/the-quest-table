select jsonb_build_object(
 'definitions', (select jsonb_agg(jsonb_build_object('key',key,'rule_type',rule_type,'event_type',event_type,'flag_field',flag_field,'payload_filter',payload_filter,'active',active) order by key) from public.achievement_definitions where key in ('natural_20','natural_1','boss_slayer','flawless_victory','lifesaver','back_from_the_brink','last_one_standing')),
 'def_total', (select count(*) from public.achievement_definitions),
 'def_active', (select count(*) from public.achievement_definitions where active),
 'rolls_cols', (select jsonb_agg(column_name order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='rolls'),
 'combatant_cols', (select jsonb_agg(column_name order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='combatants'),
 'has_record_combat_outcome', (select count(*) from pg_proc where proname='record_combat_outcome'),
 'triggers_rolls', (select jsonb_agg(trigger_name) from information_schema.triggers where event_object_table='rolls'),
 'triggers_characters', (select jsonb_agg(distinct trigger_name) from information_schema.triggers where event_object_table='characters'),
 'triggers_changes', (select jsonb_agg(distinct trigger_name) from information_schema.triggers where event_object_table='character_changes'),
 'rls', (select jsonb_build_object('rolls', (select relrowsecurity from pg_class where oid='public.rolls'::regclass), 'combatants', (select relrowsecurity from pg_class where oid='public.combatants'::regclass))),
 'counts', (select jsonb_build_object('campaigns',(select count(*) from public.campaigns),'characters',(select count(*) from public.characters),'combatants',(select count(*) from public.combatants),'rolls',(select count(*) from public.rolls),'events',(select count(*) from public.achievement_events),'awards',(select count(*) from public.user_achievements),'users',(select count(*) from auth.users),'parties',(select count(*) from public.parties)))
) as state;
