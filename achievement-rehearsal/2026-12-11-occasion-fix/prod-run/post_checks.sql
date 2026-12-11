-- Production post-checks for the occasion fix (run AFTER the
-- migration, outside its transaction). The evaluate pass over
-- Angela's character_created events is the recheck proof: if the
-- recount could restore her award, it would happen here.
select public.evaluate_achievements(e.id)
  from public.achievement_events e
 where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
   and e.event_type = 'character_created'
 order by e.created_at;

select jsonb_build_object(
  'total_awards', (select count(*) from public.user_achievements),
  'total_events', (select count(*) from public.achievement_events),
  'angela_award', (select count(*) from public.user_achievements
                    where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                      and key = 'character_for_every_occasion'),
  'angela_awards_total', (select count(*) from public.user_achievements
                           where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'),
  'angela_distinct', (select count(distinct (e.payload ->> 'class'))
                        from public.achievement_events e
                       where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                         and e.event_type = 'character_created'
                         and nullif(e.payload ->> 'class', '') is not null),
  'nathan_award', (select to_jsonb(a) from public.user_achievements a
                    where a.user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
                      and a.key = 'character_for_every_occasion'),
  'rick_award', (select count(*) from public.user_achievements
                  where user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                    and key = 'character_for_every_occasion'),
  'trigger_has_normalisation', position('regexp_replace' in pg_get_functiondef(
      'public.trg_achievement_character_created()'::regprocedure)) > 0,
  'definition', (select to_jsonb(d) from public.achievement_definitions d
                  where d.key = 'character_for_every_occasion'),
  'angela_events', (select coalesce(jsonb_agg(jsonb_build_object(
        'key', e.idempotency_key, 'class', e.payload ->> 'class',
        'class_original', e.payload ->> 'class_original') order by e.created_at), '[]'::jsonb)
      from public.achievement_events e
     where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
       and e.event_type = 'character_created')
) as post;
