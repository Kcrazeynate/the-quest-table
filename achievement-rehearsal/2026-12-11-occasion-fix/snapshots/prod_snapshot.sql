select jsonb_build_object(
  'definition', (select to_jsonb(d) from public.achievement_definitions d where d.key = 'character_for_every_occasion'),
  'angela_events', (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at), '[]'::jsonb)
                      from public.achievement_events e
                     where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                       and e.event_type = 'character_created'),
  'nathan_events', (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at), '[]'::jsonb)
                      from public.achievement_events e
                     where e.user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
                       and e.event_type = 'character_created'),
  'rick_events', (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at), '[]'::jsonb)
                      from public.achievement_events e
                     where e.user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                       and e.event_type = 'character_created'),
  'angela_awards', (select coalesce(jsonb_agg(to_jsonb(a) order by a.earned_at), '[]'::jsonb)
                      from public.user_achievements a
                     where a.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'),
  'nathan_awards', (select coalesce(jsonb_agg(to_jsonb(a) order by a.earned_at), '[]'::jsonb)
                      from public.user_achievements a
                     where a.user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'),
  'rick_awards', (select coalesce(jsonb_agg(to_jsonb(a) order by a.earned_at), '[]'::jsonb)
                      from public.user_achievements a
                     where a.user_id = '91918c14-5d6c-4891-b111-4883b56329e7'),
  'total_awards', (select count(*) from public.user_achievements),
  'total_events', (select count(*) from public.achievement_events),
  'trigger_fn', (select pg_get_functiondef(p.oid) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                  where n.nspname = 'public' and p.proname = 'trg_achievement_character_created'),
  'all_created_events_by_user', (select coalesce(jsonb_agg(x), '[]'::jsonb) from (
        select user_id, payload->>'class' as class, count(*) as n
          from public.achievement_events
         where event_type = 'character_created'
         group by user_id, payload->>'class' order by user_id, class) x)
) as snapshot;
