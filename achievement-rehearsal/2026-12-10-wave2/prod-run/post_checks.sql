select jsonb_build_object(
 'active_keys', (select jsonb_agg(key order by key) from public.achievement_definitions where active),
 'inactive_keys', (select jsonb_agg(key order by key) from public.achievement_definitions where not active),
 'rpc_acl', (select proacl::text from pg_proc where proname='record_combat_outcome'),
 'rpc_count', (select count(*) from pg_proc where proname='record_combat_outcome'),
 'validator', (select public.validate_achievement_definitions()),
 'rolls_natural_check', (select count(*) from pg_constraint where conname='rolls_natural_range' and conrelid='public.rolls'::regclass),
 'wave2_awards', (select count(*) from public.user_achievements ua join public.achievement_definitions d on d.key=ua.key where d.key in ('natural_20','natural_1','boss_slayer','flawless_victory','lifesaver','back_from_the_brink','last_one_standing'))
) as checks;
