-- CLONE ONLY. Post-migration recount proof, outside the migration
-- transaction. Nathan's award is deleted first and must be RE-EARNED
-- by evaluation (proves the legitimate path still works); Angela's
-- and Rick's events are all evaluated and must earn nothing.
delete from public.user_achievements
 where user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
   and key = 'character_for_every_occasion';

select public.evaluate_achievements(e.id)
  from public.achievement_events e
 where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
   and e.event_type = 'character_created'
 order by e.created_at;

select public.evaluate_achievements(e.id)
  from public.achievement_events e
 where e.user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
   and e.event_type = 'character_created'
 order by e.created_at;

select public.evaluate_achievements(e.id)
  from public.achievement_events e
 where e.user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
   and e.event_type = 'character_created'
 order by e.created_at;

select jsonb_build_object(
  'angela_award_after_recheck', (select count(*) from public.user_achievements
                                  where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                                    and key = 'character_for_every_occasion'),
  'nathan_award_reearned', (select count(*) from public.user_achievements
                             where user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
                               and key = 'character_for_every_occasion' and tier = 3),
  'rick_award_after_recheck', (select count(*) from public.user_achievements
                                where user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                                  and key = 'character_for_every_occasion')
) as verdict;
