-- CLONE ONLY. Remove the trigger fixtures and restore Angela / Rick
-- to their aligned end state, then run one last full evaluation pass
-- over both users' character_created events.
delete from public.characters
 where id in ('f1111111-1111-4111-8111-111111111111',
              'f2222222-2222-4222-8222-222222222222',
              'f3333333-3333-4333-8333-333333333333');

delete from public.achievement_events
 where idempotency_key in ('character:f1111111-1111-4111-8111-111111111111',
                           'character:f2222222-2222-4222-8222-222222222222',
                           'character:f3333333-3333-4333-8333-333333333333',
                           'character-gold:f1111111-1111-4111-8111-111111111111',
                           'character-gold:f2222222-2222-4222-8222-222222222222',
                           'character-gold:f3333333-3333-4333-8333-333333333333',
                           'level-start:f1111111-1111-4111-8111-111111111111',
                           'level-start:f2222222-2222-4222-8222-222222222222',
                           'level-start:f3333333-3333-4333-8333-333333333333');

select public.evaluate_achievements(e.id)
  from public.achievement_events e
 where e.user_id in ('3872e26d-70db-400d-a1cc-126d91e80654',
                     '91918c14-5d6c-4891-b111-4883b56329e7')
   and e.event_type = 'character_created'
 order by e.created_at;

select jsonb_build_object(
  'angela_distinct_final', (select count(distinct (e.payload ->> 'class'))
                              from public.achievement_events e
                             where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                               and e.event_type = 'character_created'
                               and nullif(e.payload ->> 'class', '') is not null),
  'angela_award_final', (select count(*) from public.user_achievements
                          where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                            and key = 'character_for_every_occasion'),
  'rick_distinct_final', (select count(distinct (e.payload ->> 'class'))
                            from public.achievement_events e
                           where e.user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                             and e.event_type = 'character_created'
                             and nullif(e.payload ->> 'class', '') is not null),
  'rick_award_final', (select count(*) from public.user_achievements
                        where user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                          and key = 'character_for_every_occasion'),
  'fixture_chars_left', (select count(*) from public.characters
                          where id in ('f1111111-1111-4111-8111-111111111111',
                                       'f2222222-2222-4222-8222-222222222222',
                                       'f3333333-3333-4333-8333-333333333333'))
) as final_state;
