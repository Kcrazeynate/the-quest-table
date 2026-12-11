-- Healing rehearsal fixtures — CLONE ONLY (yenjnwgshqattyxbsnra).
-- Disposable users/table/campaign/characters, all names prefixed HL.
--   DM  33333333-3333-4333-8333-333333333333
--   H (healer, Sylvie analogue)   a1a1a1a1-... char c1111111-... key hlh
--   T (target, Milo analogue)     b2b2b2b2-... char c2222222-... key hlt
--   G (giver, non-healer fighter) c3c3c3c3-... char c3333333-... key hlg
--   Liora (companion, npc_*)      char c4444444-... user_id NULL
--   party d1111111-..., campaign d2222222-...
begin;

insert into auth.users (id, aud, role, email, email_confirmed_at, created_at, updated_at, raw_app_meta_data, raw_user_meta_data)
values
  ('33333333-3333-4333-8333-333333333333', 'authenticated', 'authenticated', 'hl-dm@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'authenticated', 'authenticated', 'hl-h@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2', 'authenticated', 'authenticated', 'hl-t@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb),
  ('c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3', 'authenticated', 'authenticated', 'hl-g@clone.test', now(), now(), now(), '{}'::jsonb, '{}'::jsonb)
on conflict (id) do nothing;

delete from public.combatants  where campaign_id = 'd2222222-2222-4222-8222-222222222222';
delete from public.characters  where party_id    = 'd1111111-1111-4111-8111-111111111111';
delete from public.campaign_members where campaign_id = 'd2222222-2222-4222-8222-222222222222';
delete from public.campaigns   where id = 'd2222222-2222-4222-8222-222222222222';
delete from public.parties     where id = 'd1111111-1111-4111-8111-111111111111';

insert into public.parties (id, name, is_public, created_by)
values ('d1111111-1111-4111-8111-111111111111', 'HL Table', false,
        '33333333-3333-4333-8333-333333333333');

insert into public.campaigns (id, name, owner_id, party_id, is_public)
values ('d2222222-2222-4222-8222-222222222222', 'HL Campaign',
        '33333333-3333-4333-8333-333333333333',
        'd1111111-1111-4111-8111-111111111111', false);

update public.parties
   set active_campaign_id = 'd2222222-2222-4222-8222-222222222222'
 where id = 'd1111111-1111-4111-8111-111111111111';

insert into public.campaign_members (campaign_id, user_id, role, joined_at)
values
  ('d2222222-2222-4222-8222-222222222222', '33333333-3333-4333-8333-333333333333', 'dm', now()),
  ('d2222222-2222-4222-8222-222222222222', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'player', now()),
  ('d2222222-2222-4222-8222-222222222222', 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2', 'player', now()),
  ('d2222222-2222-4222-8222-222222222222', 'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3', 'player', now())
on conflict do nothing;

delete from public.party_members where party_id = 'd1111111-1111-4111-8111-111111111111';
insert into public.party_members (party_id, user_id, role)
values
  ('d1111111-1111-4111-8111-111111111111', '33333333-3333-4333-8333-333333333333', 'dm'),
  ('d1111111-1111-4111-8111-111111111111', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'player'),
  ('d1111111-1111-4111-8111-111111111111', 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2', 'player'),
  ('d1111111-1111-4111-8111-111111111111', 'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3', 'player');

insert into public.characters
  (id, party_id, campaign_id, player, name, user_id, class, level, hp, max_hp, gold,
   inventory, death_save_successes, death_save_failures)
values
  ('c1111111-1111-4111-8111-111111111111',
   'd1111111-1111-4111-8111-111111111111', 'd2222222-2222-4222-8222-222222222222',
   'hlh', 'HL Healer', 'a1a1a1a1-a1a1-4a1a-8a1a-a1a1a1a1a1a1', 'Cleric', 3, 14, 14, 0,
   '', 0, 0),
  ('c2222222-2222-4222-8222-222222222222',
   'd1111111-1111-4111-8111-111111111111', 'd2222222-2222-4222-8222-222222222222',
   'hlt', 'HL Target', 'b2b2b2b2-b2b2-4b2b-8b2b-b2b2b2b2b2b2', 'Rogue', 3, 12, 12, 0,
   '', 0, 0),
  ('c3333333-3333-4333-8333-333333333333',
   'd1111111-1111-4111-8111-111111111111', 'd2222222-2222-4222-8222-222222222222',
   'hlg', 'HL Giver', 'c3c3c3c3-c3c3-4c3c-8c3c-c3c3c3c3c3c3', 'Fighter', 3, 18, 18, 0,
   '4x Potion of Healing', 0, 0),
  ('c4444444-4444-4444-8444-444444444444',
   'd1111111-1111-4111-8111-111111111111', 'd2222222-2222-4222-8222-222222222222',
   'npc_liora', 'HL Liora', null, 'Cleric', 3, 12, 12, 0,
   '', 0, 0);

commit;

select 'fixture ready' as status,
  (select count(*) from public.characters where party_id = 'd1111111-1111-4111-8111-111111111111') as chars;
