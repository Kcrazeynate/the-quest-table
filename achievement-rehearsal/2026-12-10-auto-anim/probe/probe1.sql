select jsonb_build_object(
 'character_changes_cols', (select jsonb_agg(column_name order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='character_changes'),
 'characters_cols', (select jsonb_agg(column_name order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='characters' and column_name in ('hp','max_hp','temp_hp','xp','gold','level','revision','death_save_successes','death_save_failures','party_id','campaign_id','player','user_id','id')),
 'battle_state_cols', (select jsonb_agg(column_name order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='battle_state'),
 'combatants_cols', (select jsonb_agg(column_name order by ordinal_position) from information_schema.columns where table_schema='public' and table_name='combatants'),
 'characters_triggers', (select jsonb_agg(trigger_name) from information_schema.triggers where event_object_schema='public' and event_object_table='characters'),
 'combatants_triggers', (select jsonb_agg(trigger_name) from information_schema.triggers where event_object_schema='public' and event_object_table='combatants'),
 'defs', (select jsonb_build_object('total', count(*), 'active', count(*) filter (where active)) from public.achievement_definitions)
) as probe;
