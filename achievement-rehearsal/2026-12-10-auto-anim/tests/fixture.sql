-- Auto-anim rehearsal fixtures — CLONE ONLY (yenjnwgshqattyxbsnra).
-- Disposable users/table/campaign/characters, all names prefixed AA.
--   DM  44444444-4444-4444-8444-444444444444
--   A   55555555-5555-4555-8555-555555555555  char aa333333 (key aaa)
--   B   66666666-6666-4666-8666-666666666666  char aa444444 (key aab)
--   V   vault char aa555555 (key aav, user A, no table)
--   party aa111111-..., campaign aa222222-...
begin;

insert into auth.users (id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
values
  ('44444444-4444-4444-8444-444444444444', 'authenticated', 'authenticated', 'aa-dm@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('55555555-5555-4555-8555-555555555555', 'authenticated', 'authenticated', 'aa-a@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('66666666-6666-4666-8666-666666666666', 'authenticated', 'authenticated', 'aa-b@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb)
on conflict (id) do nothing;

delete from public.achievement_events where user_id in
  ('44444444-4444-4444-8444-444444444444','55555555-5555-4555-8555-555555555555','66666666-6666-4666-8666-666666666666');
delete from public.user_achievements where user_id in
  ('44444444-4444-4444-8444-444444444444','55555555-5555-4555-8555-555555555555','66666666-6666-4666-8666-666666666666');
delete from public.rolls           where campaign_id = 'aa222222-2222-4222-8222-222222222222';
delete from public.dm_events       where campaign_id = 'aa222222-2222-4222-8222-222222222222';
delete from public.combatants      where campaign_id = 'aa222222-2222-4222-8222-222222222222';
delete from public.battle_state    where campaign_id = 'aa222222-2222-4222-8222-222222222222';
delete from public.character_changes where character_id in
  ('aa333333-3333-4333-8333-333333333333','aa444444-4444-4444-8444-444444444444','aa555555-5555-4555-8555-555555555555');
delete from public.characters      where id in
  ('aa333333-3333-4333-8333-333333333333','aa444444-4444-4444-8444-444444444444','aa555555-5555-4555-8555-555555555555');
delete from public.campaign_members where campaign_id = 'aa222222-2222-4222-8222-222222222222';
delete from public.campaigns       where id = 'aa222222-2222-4222-8222-222222222222';
delete from public.parties         where id = 'aa111111-1111-4111-8111-111111111111';

insert into public.parties (id, name, is_public, created_by)
values ('aa111111-1111-4111-8111-111111111111', 'AA Table', false,
        '44444444-4444-4444-8444-444444444444');

insert into public.campaigns (id, name, owner_id, party_id, is_public)
values ('aa222222-2222-4222-8222-222222222222', 'AA Campaign',
        '44444444-4444-4444-8444-444444444444',
        'aa111111-1111-4111-8111-111111111111', false);

update public.parties
   set active_campaign_id = 'aa222222-2222-4222-8222-222222222222'
 where id = 'aa111111-1111-4111-8111-111111111111';

insert into public.campaign_members (campaign_id, user_id, role, joined_at)
values
  ('aa222222-2222-4222-8222-222222222222', '44444444-4444-4444-8444-444444444444', 'dm', now()),
  ('aa222222-2222-4222-8222-222222222222', '55555555-5555-4555-8555-555555555555', 'player', now()),
  ('aa222222-2222-4222-8222-222222222222', '66666666-6666-4666-8666-666666666666', 'player', now())
on conflict do nothing;

delete from public.party_members where party_id = 'aa111111-1111-4111-8111-111111111111';
insert into public.party_members (party_id, user_id, role)
values
  ('aa111111-1111-4111-8111-111111111111', '44444444-4444-4444-8444-444444444444', 'dm'),
  ('aa111111-1111-4111-8111-111111111111', '55555555-5555-4555-8555-555555555555', 'player'),
  ('aa111111-1111-4111-8111-111111111111', '66666666-6666-4666-8666-666666666666', 'player');

insert into public.characters
  (id, party_id, campaign_id, player, name, user_id, class, level, hp, max_hp, gold,
   xp, inventory, death_save_successes, death_save_failures)
values
  ('aa333333-3333-4333-8333-333333333333',
   'aa111111-1111-4111-8111-111111111111', 'aa222222-2222-4222-8222-222222222222',
   'aaa', 'AA Milo', '55555555-5555-4555-8555-555555555555', 'Rogue', 2, 21, 21, 100,
   711, '', 0, 0),
  ('aa444444-4444-4444-8444-444444444444',
   'aa111111-1111-4111-8111-111111111111', 'aa222222-2222-4222-8222-222222222222',
   'aab', 'AA Sylvie', '66666666-6666-4666-8666-666666666666', 'Bard', 2, 17, 17, 50,
   711, '', 0, 0),
  ('aa555555-5555-4555-8555-555555555555',
   null, null,
   'aav', 'AA Vault', '55555555-5555-4555-8555-555555555555', 'Fighter', 1, 10, 10, 0,
   100, '', 0, 0);

insert into public.battle_state (id, campaign_id, current_combatant_id, round, area_map_url)
values (987001, 'aa222222-2222-4222-8222-222222222222', null, 1, null);

select 'FIXTURE DONE' as result;
commit;
