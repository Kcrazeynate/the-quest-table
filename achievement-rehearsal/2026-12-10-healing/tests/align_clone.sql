-- CLONE ONLY: align the clone's registry to production's shape before
-- the healing rehearsal. The clone still carries wave-2 rehearsal
-- state (lifesaver was activated there); production has lifesaver
-- INACTIVE with flag_field 'target_was_down'. Mirror that exactly so
-- the chunk's post-checks rehearse against the production shape.
update public.achievement_definitions
   set active = false, flag_field = 'target_was_down'
 where key = 'lifesaver';
delete from public.achievement_definitions where key = 'healing_hands';
select key, active, flag_field from public.achievement_definitions
 where key in ('lifesaver', 'healing_hands');
select count(*) as total, count(*) filter (where active) as active
  from public.achievement_definitions;
