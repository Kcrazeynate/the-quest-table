-- CLONE ONLY. The trigger fixtures legitimately earned Angela the
-- badge mid-test (genuine Wizard + Sorcerer creations took her to 3
-- distinct base classes). The evaluator never revokes awards when
-- events are removed, so the fixture-earned row is deleted by hand
-- to restore the aligned end state; a final evaluation pass must
-- then leave it absent (distinct is back to 1).
delete from public.user_achievements
 where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
   and key = 'character_for_every_occasion';

select public.evaluate_achievements(e.id)
  from public.achievement_events e
 where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
   and e.event_type = 'character_created'
 order by e.created_at;

select jsonb_build_object(
  'angela_award_restored', (select count(*) from public.user_achievements
                             where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                               and key = 'character_for_every_occasion'),
  'angela_distinct_restored', (select count(distinct (e.payload ->> 'class'))
                                 from public.achievement_events e
                                where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                                  and e.event_type = 'character_created'
                                  and nullif(e.payload ->> 'class', '') is not null)
) as verdict;
