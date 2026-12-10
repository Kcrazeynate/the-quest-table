-- Wave 2 rehearsal fixtures — CLONE ONLY (yenjnwgshqattyxbsnra).
-- Disposable users/table/campaign/characters, all names prefixed W2R.
-- Safe to re-run: fixed ids + on conflict do nothing where a unique
-- key exists; delete-and-recreate for the fixture-owned rows.
begin;

insert into auth.users (id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
values
  ('22222222-2222-4222-8222-222222222222', 'authenticated', 'authenticated', 'w2r-dm@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'authenticated', 'authenticated', 'w2r-a@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'authenticated', 'authenticated', 'w2r-b@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb)
on conflict (id) do nothing;

delete from public.combatants  where campaign_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
delete from public.characters  where party_id    = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
delete from public.campaign_members where campaign_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
delete from public.campaigns   where id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd';
delete from public.parties     where id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

insert into public.parties (id, name, is_public, created_by)
values ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'W2R Table', false,
        '22222222-2222-4222-8222-222222222222');

insert into public.campaigns (id, name, owner_id, party_id, is_public)
values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'W2R Campaign',
        '22222222-2222-4222-8222-222222222222',
        'cccccccc-cccc-4ccc-8ccc-cccccccccccc', false);

insert into public.campaign_members (campaign_id, user_id, role, joined_at)
values
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', '22222222-2222-4222-8222-222222222222', 'dm', now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'player', now()),
  ('dddddddd-dddd-4ddd-8ddd-dddddddddddd', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'player', now())
on conflict do nothing;

delete from public.party_members where party_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
insert into public.party_members (party_id, user_id, role)
values
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', '22222222-2222-4222-8222-222222222222', 'dm'),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'player'),
  ('cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'player');

insert into public.characters
  (id, party_id, campaign_id, player, name, user_id, class, level, hp, max_hp, gold,
   death_save_successes, death_save_failures)
values
  ('e1111111-1111-4111-8111-111111111111',
   'cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
   'w2a', 'W2 Alpha', 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'Fighter', 3, 20, 20, 0, 0, 0),
  ('e2222222-2222-4222-8222-222222222222',
   'cccccccc-cccc-4ccc-8ccc-cccccccccccc', 'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
   'w2b', 'W2 Bravo', 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', 'Cleric', 3, 12, 12, 0, 0, 0);

commit;

select 'fixture ready' as status,
  (select count(*) from public.characters where party_id = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc') as chars,
  (select count(*) from public.campaign_members where campaign_id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd') as members;
