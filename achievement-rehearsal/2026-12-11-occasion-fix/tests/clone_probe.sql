select jsonb_build_object(
  'definition', (select to_jsonb(d) from public.achievement_definitions d where d.key = 'character_for_every_occasion'),
  'defs_total', (select count(*) from public.achievement_definitions),
  'defs_active', (select count(*) from public.achievement_definitions where active),
  'trigger_fn', (select pg_get_functiondef(p.oid) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                  where n.nspname = 'public' and p.proname = 'trg_achievement_character_created'),
  'events_for_users', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
        select user_id, event_type, payload->>'class' as class, count(*) as n
          from public.achievement_events
         where user_id in ('3872e26d-70db-400d-a1cc-126d91e80654','b9544048-5add-48bf-b465-24cd339c5bb0','91918c14-5d6c-4891-b111-4883b56329e7')
         group by user_id, event_type, payload->>'class' order by user_id, event_type, class) x),
  'awards_for_users', (select coalesce(jsonb_agg(to_jsonb(a)), '[]'::jsonb)
                         from public.user_achievements a
                        where a.user_id in ('3872e26d-70db-400d-a1cc-126d91e80654','b9544048-5add-48bf-b465-24cd339c5bb0','91918c14-5d6c-4891-b111-4883b56329e7')),
  'total_awards', (select count(*) from public.user_achievements),
  'total_events', (select count(*) from public.achievement_events),
  'fks', (select coalesce(jsonb_agg(jsonb_build_object('table', tc.table_name, 'col', kcu.column_name, 'ref', ccu.table_name)), '[]'::jsonb)
            from information_schema.table_constraints tc
            join information_schema.key_column_usage kcu on kcu.constraint_name = tc.constraint_name
            join information_schema.constraint_column_usage ccu on ccu.constraint_name = tc.constraint_name
           where tc.constraint_type = 'FOREIGN KEY'
             and tc.table_name in ('achievement_events','user_achievements','characters')
             and kcu.column_name in ('user_id','character_id'))
) as probe;
