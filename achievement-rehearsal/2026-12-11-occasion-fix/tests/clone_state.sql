select jsonb_build_object(
  'trigger_has_normalisation', position('regexp_replace' in pg_get_functiondef(
      'public.trg_achievement_character_created()'::regprocedure)) > 0,
  'angela_events', (select coalesce(jsonb_agg(jsonb_build_object(
        'key', e.idempotency_key, 'class', e.payload ->> 'class',
        'class_original', e.payload ->> 'class_original',
        'voided', e.payload ->> 'voided') order by e.created_at), '[]'::jsonb)
      from public.achievement_events e
     where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
       and e.event_type = 'character_created'),
  'angela_distinct', (select count(distinct (e.payload ->> 'class'))
                        from public.achievement_events e
                       where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                         and e.event_type = 'character_created'
                         and nullif(e.payload ->> 'class', '') is not null),
  'angela_award', (select count(*) from public.user_achievements
                    where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                      and key = 'character_for_every_occasion'),
  'nathan_award', (select count(*) from public.user_achievements
                    where user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
                      and key = 'character_for_every_occasion'),
  'rick_award', (select count(*) from public.user_achievements
                    where user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                      and key = 'character_for_every_occasion')
) as state;
