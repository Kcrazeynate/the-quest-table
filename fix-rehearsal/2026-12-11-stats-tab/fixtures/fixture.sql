-- Stats tab rehearsal fixtures — CLONE ONLY (yenjnwgshqattyxbsnra).
-- Disposable users F1/F2/F3, all ids f-prefixed fixed UUIDs.
-- Re-runnable: deletes fixture-owned rows first, then recreates.
--
-- Hand-computed expectations (see REPORT.md):
-- F1: chars 3, highest 7 'Fixture Wizard', classes 3,
--     completed 1, published 2, dm 2, hosted 3,
--     quests 3, friends 2, gold 400, healed 20
-- F2: chars 0, highest null, top null, classes 0,
--     completed 2, published 1, dm 1, hosted 1,
--     quests 0, friends 1, gold 0, healed 0
-- F3: completed 1, everything else 0 / null
begin;

insert into auth.users (id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
values
  ('f1111111-1111-4111-8111-111111111111', 'authenticated', 'authenticated', 'stats-f1@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('f2222222-2222-4222-8222-222222222222', 'authenticated', 'authenticated', 'stats-f2@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('f3333333-3333-4333-8333-333333333333', 'authenticated', 'authenticated', 'stats-f3@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb)
on conflict (id) do nothing;

-- Clean any prior fixture run.
delete from public.achievement_events where user_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222','f3333333-3333-4333-8333-333333333333');
delete from public.user_achievements where user_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222','f3333333-3333-4333-8333-333333333333');
delete from public.friendships where user_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222','f3333333-3333-4333-8333-333333333333')
   or friend_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222','f3333333-3333-4333-8333-333333333333');
delete from public.stories where owner_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222');
delete from public.characters where user_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222','f3333333-3333-4333-8333-333333333333');
delete from public.campaign_members where campaign_id in
  ('fc111111-1111-4111-8111-111111111111','fc222222-2222-4222-8222-222222222222','fc333333-3333-4333-8333-333333333333','fc444444-4444-4444-8444-444444444444');
delete from public.campaign_players where campaign_id in
  ('fc111111-1111-4111-8111-111111111111','fc222222-2222-4222-8222-222222222222','fc333333-3333-4333-8333-333333333333','fc444444-4444-4444-8444-444444444444');
delete from public.campaigns where id in
  ('fc111111-1111-4111-8111-111111111111','fc222222-2222-4222-8222-222222222222','fc333333-3333-4333-8333-333333333333','fc444444-4444-4444-8444-444444444444');
delete from public.party_members where party_id in
  ('fa111111-1111-4111-8111-111111111111','fa222222-2222-4222-8222-222222222222');
delete from public.parties where id in
  ('fa111111-1111-4111-8111-111111111111','fa222222-2222-4222-8222-222222222222');
delete from public.profiles where user_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222','f3333333-3333-4333-8333-333333333333');

insert into public.profiles (user_id, display_name, bio, looking_for)
values
  ('f1111111-1111-4111-8111-111111111111', 'Stats Fixture One', '', '[]'::jsonb),
  ('f2222222-2222-4222-8222-222222222222', 'Stats Fixture Two', '', '[]'::jsonb),
  ('f3333333-3333-4333-8333-333333333333', 'Stats Fixture Three', '', '[]'::jsonb);

insert into public.parties (id, name, is_public, created_by)
values
  ('fa111111-1111-4111-8111-111111111111', 'STATS Table One', false, 'f1111111-1111-4111-8111-111111111111'),
  ('fa222222-2222-4222-8222-222222222222', 'STATS Table Two', false, 'f2222222-2222-4222-8222-222222222222');

insert into public.party_members (party_id, user_id, role)
values
  ('fa111111-1111-4111-8111-111111111111', 'f1111111-1111-4111-8111-111111111111', 'dm'),
  ('fa111111-1111-4111-8111-111111111111', 'f2222222-2222-4222-8222-222222222222', 'player'),
  ('fa222222-2222-4222-8222-222222222222', 'f1111111-1111-4111-8111-111111111111', 'dm'),
  ('fa222222-2222-4222-8222-222222222222', 'f2222222-2222-4222-8222-222222222222', 'player'),
  ('fa222222-2222-4222-8222-222222222222', 'f3333333-3333-4333-8333-333333333333', 'player');

insert into public.campaigns (id, name, owner_id, party_id, is_public, completed_at)
values
  ('fc111111-1111-4111-8111-111111111111', 'STATS Story C1', 'f1111111-1111-4111-8111-111111111111', 'fa111111-1111-4111-8111-111111111111', false, now()),
  ('fc222222-2222-4222-8222-222222222222', 'STATS Story C2', 'f2222222-2222-4222-8222-222222222222', 'fa222222-2222-4222-8222-222222222222', false, now()),
  ('fc333333-3333-4333-8333-333333333333', 'STATS Story C3', 'f1111111-1111-4111-8111-111111111111', 'fa111111-1111-4111-8111-111111111111', false, now()),
  ('fc444444-4444-4444-8444-444444444444', 'STATS Story C4', 'f1111111-1111-4111-8111-111111111111', 'fa111111-1111-4111-8111-111111111111', false, null);

insert into public.campaign_members (campaign_id, user_id, role)
values
  ('fc111111-1111-4111-8111-111111111111', 'f1111111-1111-4111-8111-111111111111', 'owner'),
  ('fc111111-1111-4111-8111-111111111111', 'f2222222-2222-4222-8222-222222222222', 'player'),
  ('fc222222-2222-4222-8222-222222222222', 'f2222222-2222-4222-8222-222222222222', 'owner'),
  ('fc222222-2222-4222-8222-222222222222', 'f3333333-3333-4333-8333-333333333333', 'player'),
  ('fc333333-3333-4333-8333-333333333333', 'f1111111-1111-4111-8111-111111111111', 'owner'),
  ('fc444444-4444-4444-8444-444444444444', 'f1111111-1111-4111-8111-111111111111', 'owner'),
  ('fc444444-4444-4444-8444-444444444444', 'f2222222-2222-4222-8222-222222222222', 'player');

-- F1 characters: pool = Wizard (approved), Bard (approved), Squire
-- (pending). Rogue is dismissed (excluded), Companion is npc_
-- (excluded).
insert into public.characters (id, user_id, player, name, class, level, status, dismissed, party_id)
values
  ('fd111111-1111-4111-8111-111111111111', 'f1111111-1111-4111-8111-111111111111', 'fxone', 'Fixture Wizard', 'Wizard', 7, 'approved', false, 'fa111111-1111-4111-8111-111111111111'),
  ('fd222222-2222-4222-8222-222222222222', 'f1111111-1111-4111-8111-111111111111', 'fxone', 'Fixture Bard', 'Bard (College of Lore)', 3, 'approved', false, null),
  ('fd333333-3333-4333-8333-333333333333', 'f1111111-1111-4111-8111-111111111111', 'fxone', 'Fixture Rogue', 'Rogue', 3, 'approved', true, null),
  ('fd444444-4444-4444-8444-444444444444', 'f1111111-1111-4111-8111-111111111111', 'npc_fx', 'Fixture Companion', 'Cleric', 9, 'approved', false, null),
  ('fd555555-5555-4555-8555-555555555555', 'f1111111-1111-4111-8111-111111111111', 'fxone', 'Fixture Squire', 'Fighter', 2, 'pending', false, 'fa222222-2222-4222-8222-222222222222');

insert into public.stories (id, owner_id, title, status, shared)
values
  ('fe111111-1111-4111-8111-111111111111', 'f1111111-1111-4111-8111-111111111111', 'Fixture Story A', 'ready', true),
  ('fe222222-2222-4222-8222-222222222222', 'f1111111-1111-4111-8111-111111111111', 'Fixture Story B', 'ready', true),
  ('fe333333-3333-4333-8333-333333333333', 'f1111111-1111-4111-8111-111111111111', 'Fixture Story C', 'ready', false),
  ('fe444444-4444-4444-8444-444444444444', 'f2222222-2222-4222-8222-222222222222', 'Fixture Story D', 'ready', true);

insert into public.friendships (user_id, friend_id)
values
  ('f1111111-1111-4111-8111-111111111111', 'f2222222-2222-4222-8222-222222222222'),
  ('f1111111-1111-4111-8111-111111111111', 'f3333333-3333-4333-8333-333333333333'),
  ('f2222222-2222-4222-8222-222222222222', 'f1111111-1111-4111-8111-111111111111');

-- Wipe whatever events the inserts' triggers emitted for the
-- fixture users, then lay down exactly the controlled event set.
delete from public.achievement_events where user_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222','f3333333-3333-4333-8333-333333333333');
delete from public.user_achievements where user_id in
  ('f1111111-1111-4111-8111-111111111111','f2222222-2222-4222-8222-222222222222','f3333333-3333-4333-8333-333333333333');

insert into public.achievement_events (user_id, event_type, payload, idempotency_key)
values
  -- classes: Wizard, Bard, Rogue, Rogue -> 3 distinct base classes;
  -- the class-less event must be skipped.
  ('f1111111-1111-4111-8111-111111111111', 'character_created', '{"class": "Wizard"}'::jsonb, 'stats-fx:cc1'),
  ('f1111111-1111-4111-8111-111111111111', 'character_created', '{"class": "Bard (College of Lore)"}'::jsonb, 'stats-fx:cc2'),
  ('f1111111-1111-4111-8111-111111111111', 'character_created', '{"class": "Rogue (Thief)"}'::jsonb, 'stats-fx:cc3'),
  ('f1111111-1111-4111-8111-111111111111', 'character_created', '{"class": "Rogue"}'::jsonb, 'stats-fx:cc4'),
  ('f1111111-1111-4111-8111-111111111111', 'character_created', '{"gold": 0}'::jsonb, 'stats-fx:cc5'),
  ('f1111111-1111-4111-8111-111111111111', 'quest_done', '{}'::jsonb, 'stats-fx:q1'),
  ('f1111111-1111-4111-8111-111111111111', 'quest_done', '{}'::jsonb, 'stats-fx:q2'),
  ('f1111111-1111-4111-8111-111111111111', 'quest_done', '{}'::jsonb, 'stats-fx:q3'),
  -- gold: 100 + 250 + 50 = 400; the amount-less event adds nothing.
  ('f1111111-1111-4111-8111-111111111111', 'gold_gained', '{"amount": 100}'::jsonb, 'stats-fx:g1'),
  ('f1111111-1111-4111-8111-111111111111', 'gold_gained', '{"amount": 250}'::jsonb, 'stats-fx:g2'),
  ('f1111111-1111-4111-8111-111111111111', 'gold_gained', '{"amount": 50}'::jsonb, 'stats-fx:g3'),
  ('f1111111-1111-4111-8111-111111111111', 'gold_gained', '{"gold_to": 999}'::jsonb, 'stats-fx:g4'),
  -- healing: 12 + 8 count; self-heal (99) and unattributed (50) do not.
  ('f1111111-1111-4111-8111-111111111111', 'heal', '{"attributed": true, "healed_other": true, "hp_healed": 12}'::jsonb, 'stats-fx:h1'),
  ('f1111111-1111-4111-8111-111111111111', 'heal', '{"attributed": true, "healed_other": true, "hp_healed": 8}'::jsonb, 'stats-fx:h2'),
  ('f1111111-1111-4111-8111-111111111111', 'heal', '{"attributed": true, "healed_other": false, "hp_healed": 99}'::jsonb, 'stats-fx:h3'),
  ('f1111111-1111-4111-8111-111111111111', 'heal', '{"attributed": false, "healed_other": true, "hp_healed": 50}'::jsonb, 'stats-fx:h4'),
  -- decoys: story_published events must NOT drive the published stat
  -- (the stories table does).
  ('f1111111-1111-4111-8111-111111111111', 'story_published', '{}'::jsonb, 'stats-fx:sp1'),
  ('f1111111-1111-4111-8111-111111111111', 'story_published', '{}'::jsonb, 'stats-fx:sp2'),
  ('f1111111-1111-4111-8111-111111111111', 'story_published', '{}'::jsonb, 'stats-fx:sp3');

commit;
