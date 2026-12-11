-- CLONE ONLY. New-trigger fixtures: fresh character inserts must emit
-- BASE classes. Inserting fires the trigger + evaluator immediately.
--   F1 Angela, vault insert, "Wizard (School of Evocation)" -> "Wizard"
--   F2 Rick,   vault insert, "Fighter (Champion)"           -> "Fighter"
--      (and Rick's distinct count must stay 1: no award)
--   F3 Angela, vault insert, "Sorcerer"                     -> "Sorcerer"
-- Fixture characters use fixed ids f1111111/f2222222/f3333333-...
insert into public.characters
  (id, party_id, campaign_id, player, name, user_id, class, level, hp, max_hp, gold,
   inventory, death_save_successes, death_save_failures)
values
  ('f1111111-1111-4111-8111-111111111111', null, null, 'fixtureocc', 'FX Wizard',
   '3872e26d-70db-400d-a1cc-126d91e80654', 'Wizard (School of Evocation)', 1, 6, 6, 0, '', 0, 0),
  ('f2222222-2222-4222-8222-222222222222', null, null, 'fixtureocc', 'FX Fighter',
   '91918c14-5d6c-4891-b111-4883b56329e7', 'Fighter (Champion)', 1, 10, 10, 0, '', 0, 0),
  ('f3333333-3333-4333-8333-333333333333', null, null, 'fixtureocc', 'FX Sorcerer',
   '3872e26d-70db-400d-a1cc-126d91e80654', 'Sorcerer', 1, 6, 6, 0, '', 0, 0);

select jsonb_build_object(
  'f1_wizard_emitted', (select e.payload ->> 'class' from public.achievement_events e
                         where e.idempotency_key = 'character:f1111111-1111-4111-8111-111111111111'),
  'f2_fighter_emitted', (select e.payload ->> 'class' from public.achievement_events e
                          where e.idempotency_key = 'character:f2222222-2222-4222-8222-222222222222'),
  'f3_sorcerer_emitted', (select e.payload ->> 'class' from public.achievement_events e
                           where e.idempotency_key = 'character:f3333333-3333-4333-8333-333333333333'),
  'rick_award', (select count(*) from public.user_achievements
                  where user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                    and key = 'character_for_every_occasion'),
  'angela_award', (select count(*) from public.user_achievements
                    where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                      and key = 'character_for_every_occasion')
) as fixtures;
