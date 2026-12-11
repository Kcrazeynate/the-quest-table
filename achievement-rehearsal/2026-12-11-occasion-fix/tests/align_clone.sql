-- CLONE ONLY (yenjnwgshqattyxbsnra). Align the clone's character_created
-- history for Angela / Nathan / Rick with production (snapshot
-- snapshots/prod_snapshot.json, taken 2026-12-11 ~02:05 PT), so the
-- rehearsal runs against the same facts as the production run.
-- Production events NOT already on the clone: Angela's 3 Sylvie copy
-- events ("Bard (College of Lore)"), her 2 throwaway Rogue events, her
-- tier-3 occasion award, and Rick's 2 Fighter copy events.
-- Direct INSERTs do not run the evaluator; awards are inserted as rows.
insert into public.achievement_events
  (user_id, event_type, campaign_id, party_id, character_id, payload,
   idempotency_key, created_at, origin)
values
  ('3872e26d-70db-400d-a1cc-126d91e80654', 'character_created', null, null, null,
   '{"gold": 28, "class": "Bard (College of Lore)", "level": 3, "party_id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}'::jsonb,
   'character:4ed762e4-d6de-4818-bbe4-232822a0778a', '2026-12-11T05:25:10.501437+00:00', 'live'),
  ('3872e26d-70db-400d-a1cc-126d91e80654', 'character_created', null, null, null,
   '{"gold": 28, "class": "Bard (College of Lore)", "level": 3, "party_id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}'::jsonb,
   'character:c4530b07-66a4-408c-b39f-be3c46a6b557', '2026-12-11T05:26:31.374435+00:00', 'live'),
  ('3872e26d-70db-400d-a1cc-126d91e80654', 'character_created', null, null, null,
   '{"gold": 28, "class": "Bard (College of Lore)", "level": 3, "party_id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}'::jsonb,
   'character:e68df041-d101-4348-8aee-598315a3a7d3', '2026-12-11T05:27:05.334252+00:00', 'live'),
  ('3872e26d-70db-400d-a1cc-126d91e80654', 'character_created', null, null, null,
   '{"gold": 0, "class": "Rogue", "level": 1, "party_id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}'::jsonb,
   'character:1c20870c-df83-4d6e-8459-9b289d04fece', '2026-12-11T05:39:36.046485+00:00', 'live'),
  ('3872e26d-70db-400d-a1cc-126d91e80654', 'character_created', null, null, null,
   '{"gold": 0, "class": "Rogue", "level": 1, "party_id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}'::jsonb,
   'character:60e8e53e-5186-47b2-874d-2c812280d3b7', '2026-12-11T05:42:20.792199+00:00', 'live'),
  ('91918c14-5d6c-4891-b111-4883b56329e7', 'character_created', null, null, null,
   '{"gold": 15, "class": "Fighter", "level": 1, "party_id": "529097b7-ba14-4741-9cab-cfcf881d892f", "campaign_id": "d322193f-0dc9-4100-869d-e0f9c6f25aae"}'::jsonb,
   'character:cd36334f-7a72-4e73-9cd4-a63639a3a2e0', '2026-12-11T05:25:51.375142+00:00', 'live'),
  ('91918c14-5d6c-4891-b111-4883b56329e7', 'character_created', null, null, null,
   '{"gold": 0, "class": "Fighter", "level": 1, "party_id": "90f0dc2c-1658-4da1-af59-5f902aedbd56"}'::jsonb,
   'character:181c97ae-5164-4e39-8211-af44e779f5d7', '2026-12-11T05:40:06.977257+00:00', 'live')
on conflict (idempotency_key) where idempotency_key is not null do nothing;

insert into public.user_achievements (user_id, key, tier, earned_at)
values ('3872e26d-70db-400d-a1cc-126d91e80654', 'character_for_every_occasion', 3,
        '2026-12-11T05:39:36.046485+00:00')
on conflict do nothing;

select jsonb_build_object(
  'angela_distinct_prefix', (select count(distinct (e.payload ->> 'class'))
                               from public.achievement_events e
                              where e.user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                                and e.event_type = 'character_created'
                                and nullif(e.payload ->> 'class', '') is not null),
  'angela_award', (select count(*) from public.user_achievements
                    where user_id = '3872e26d-70db-400d-a1cc-126d91e80654'
                      and key = 'character_for_every_occasion'),
  'nathan_distinct', (select count(distinct (e.payload ->> 'class'))
                        from public.achievement_events e
                       where e.user_id = 'b9544048-5add-48bf-b465-24cd339c5bb0'
                         and e.event_type = 'character_created'
                         and nullif(e.payload ->> 'class', '') is not null),
  'rick_distinct', (select count(distinct (e.payload ->> 'class'))
                      from public.achievement_events e
                     where e.user_id = '91918c14-5d6c-4891-b111-4883b56329e7'
                       and e.event_type = 'character_created'
                       and nullif(e.payload ->> 'class', '') is not null)
) as aligned;
