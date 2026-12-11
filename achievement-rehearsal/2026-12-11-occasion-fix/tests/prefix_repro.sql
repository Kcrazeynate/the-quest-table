-- CLONE ONLY. Pre-fix bug reproduction: remove Angela's occasion award,
-- then evaluate her award-triggering Rogue event exactly as a recheck
-- would. BEFORE the fix the award must come back (distinct = 3:
-- Bard / Bard (College of Lore) / Rogue). If it does not come back,
-- the clone is not reproducing production and the rehearsal stops.
delete from public.user_achievements
 where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
   and key = 'character_for_every_occasion';

select public.evaluate_achievements(e.id)
  from public.achievement_events e
 where e.idempotency_key = 'character:1c20870c-df83-4d6e-8459-9b289d04fece';

select jsonb_build_object(
  'bug_reproduced', exists (select 1 from public.user_achievements
                             where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                               and key = 'character_for_every_occasion' and tier = 3)
) as verdict;
