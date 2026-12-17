-- =====================================================================
-- THE QUEST TABLE — STANDING TEST RIG SEED (CLONE ONLY)
-- Project: yenjnwgshqattyxbsnra (quest-table-clone). NEVER production.
--
-- Idempotent: running this file resets the rig to the exact same known
-- state. It deletes (a) every rig-block row (ID prefix 7157...),
-- (b) any table/campaign whose name starts with 'TEST RIG' (catches
-- rows the walk itself created through the UI), and (c) the rig users'
-- rows in user-scoped tables, then re-inserts the fixture.
--
-- Rig users (clone-only test accounts, password for all four):
--   rig-dm@test.local / rig-p1@test.local / rig-p2@test.local /
--   rig-pend@test.local  —  password: TestRig-2026!
-- =====================================================================

-- ---------- (b) stray walk-created tables/campaigns named 'TEST RIG%'
do $$
declare
  stray_c uuid[];
  stray_p uuid[];
begin
  select array_agg(id) into stray_p from parties
    where name like 'TEST RIG%' and id not in (
      '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
      '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402');
  select array_agg(id) into stray_c from campaigns
    where (name like 'TEST RIG%'
           or party_id = any(coalesce(stray_p, '{}'))
           or owner_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                           '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041'))
      and id not in (
      '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
      '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
      '71570000-0000-4000-8000-000000000503');
  if stray_c is not null then
    update parties set active_campaign_id = null where active_campaign_id = any(stray_c);
    delete from ai_dm_collection_answers where round_id in (select id from ai_dm_collection_rounds where campaign_id = any(stray_c));
    delete from ai_dm_collection_rounds where campaign_id = any(stray_c);
    delete from ai_dm_turns where campaign_id = any(stray_c);
    delete from ai_dm_roll_requests where campaign_id = any(stray_c);
    delete from ai_dm_challenges where campaign_id = any(stray_c);
    delete from ai_dm_state_versions where campaign_id = any(stray_c);
    delete from ai_dm_state where campaign_id = any(stray_c);
    delete from party_locations where campaign_id = any(stray_c);
    delete from log_effects where campaign_id = any(stray_c);
    delete from log_entries where campaign_id = any(stray_c);
    delete from map_cells where campaign_id = any(stray_c);
    delete from map_markers where campaign_id = any(stray_c);
    delete from maps where campaign_id = any(stray_c);
    delete from combatants where campaign_id = any(stray_c);
    delete from battle_state where campaign_id = any(stray_c);
    delete from music_state where campaign_id = any(stray_c);
    delete from messages where campaign_id = any(stray_c);
    delete from quests where campaign_id = any(stray_c);
    delete from npcs where campaign_id = any(stray_c);
    delete from rolls where campaign_id = any(stray_c);
    delete from stories where campaign_id = any(stray_c);
    delete from characters where campaign_id = any(stray_c);
    delete from campaign_invites where campaign_id = any(stray_c);
    delete from campaign_members where campaign_id = any(stray_c);
    delete from push_subscriptions where campaign_id = any(stray_c);
    delete from campaigns where id = any(stray_c);
  end if;
  if stray_p is not null then
    update parties set active_campaign_id = null where id = any(stray_p);
    delete from characters where party_id = any(stray_p);
    delete from party_discord_settings where party_id = any(stray_p);
    delete from party_members where party_id = any(stray_p);
    delete from parties where id = any(stray_p);
  end if;
end $$;

-- ---------- (a)+(c) rig-block and rig-user rows, FK-safe order
delete from ai_dm_collection_answers where round_id in (
  select id from ai_dm_collection_rounds where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503'));
delete from ai_dm_collection_rounds where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from ai_dm_turns where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from ai_dm_roll_requests where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from ai_dm_challenges where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from ai_dm_state_versions where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from ai_dm_state where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from party_locations where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from log_effects where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from log_entries where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from map_cells where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from map_markers where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from maps where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from combatants where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from battle_state where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from music_state where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from messages where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from quests where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from npcs where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from rolls where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from stories where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503')
   or id in ('71570000-0000-4000-8000-000000000204','71570000-0000-4000-8000-000000000205',
             '71570000-0000-4000-8000-000000000404','71570000-0000-4000-8000-000000000405');
delete from character_level_ups where character_id in (
  select id from characters where party_id in (
    '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
    '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402')
   or user_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                  '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041'));
delete from character_owed_choices where character_id in (
  select id from characters where party_id in (
    '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
    '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402')
   or user_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                  '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041'));
delete from character_changes where character_id in (
  select id from characters where party_id in (
    '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
    '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402')
   or user_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                  '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041'));
delete from characters where party_id in (
    '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
    '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402')
   or user_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                  '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041')
   or id::text like '71570000-%';
delete from campaign_invites where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503')
   or from_user_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                       '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041')
   or to_user_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                     '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from campaign_members where campaign_id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
update parties set active_campaign_id = null where id in (
    '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
    '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402');
delete from campaigns where id in (
    '71570000-0000-4000-8000-000000000103','71570000-0000-4000-8000-000000000203',
    '71570000-0000-4000-8000-000000000303','71570000-0000-4000-8000-000000000403',
    '71570000-0000-4000-8000-000000000503');
delete from party_discord_settings where party_id in (
    '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
    '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402');
delete from party_members where party_id in (
    '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
    '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402');
delete from parties where id in (
    '71570000-0000-4000-8000-000000000102','71570000-0000-4000-8000-000000000202',
    '71570000-0000-4000-8000-000000000302','71570000-0000-4000-8000-000000000402');
delete from push_subscriptions where user_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from user_achievements where user_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from achievement_events where user_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from friendships where user_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041')
   or friend_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from friend_requests where from_user_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041')
   or to_user_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                     '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from ai_usage_log where owner_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041')
   or actor_id in ('71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
                   '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from ai_connections where owner_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from vault.secrets where name = 'ai-key-71570000-0000-4000-8000-000000000001';
delete from profiles where user_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from auth.identities where user_id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from auth.users where id in (
    '71570000-0000-4000-8000-000000000001','71570000-0000-4000-8000-000000000021',
    '71570000-0000-4000-8000-000000000031','71570000-0000-4000-8000-000000000041');
delete from discord_mock_inbox;

-- ============================ INSERTS ============================

insert into auth.users (id, instance_id, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, aud, role, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change)
values
 ('71570000-0000-4000-8000-000000000001', '00000000-0000-0000-0000-000000000000',
  'rig-dm@test.local', crypt('TestRig-2026!', gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
  'authenticated', 'authenticated', now(), now(), '', '', '', ''),
 ('71570000-0000-4000-8000-000000000021', '00000000-0000-0000-0000-000000000000',
  'rig-p1@test.local', crypt('TestRig-2026!', gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
  'authenticated', 'authenticated', now(), now(), '', '', '', ''),
 ('71570000-0000-4000-8000-000000000031', '00000000-0000-0000-0000-000000000000',
  'rig-p2@test.local', crypt('TestRig-2026!', gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
  'authenticated', 'authenticated', now(), now(), '', '', '', ''),
 ('71570000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-000000000000',
  'rig-pend@test.local', crypt('TestRig-2026!', gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}'::jsonb, '{}'::jsonb,
  'authenticated', 'authenticated', now(), now(), '', '', '', '');

insert into auth.identities (id, user_id, identity_data, provider, provider_id, last_sign_in_at, created_at, updated_at)
values
 ('71570000-0000-4000-8000-000000000005', '71570000-0000-4000-8000-000000000001',
  jsonb_build_object('sub', '71570000-0000-4000-8000-000000000001', 'email', 'rig-dm@test.local', 'email_verified', true),
  'email', '71570000-0000-4000-8000-000000000001', now(), now(), now()),
 ('71570000-0000-4000-8000-000000000025', '71570000-0000-4000-8000-000000000021',
  jsonb_build_object('sub', '71570000-0000-4000-8000-000000000021', 'email', 'rig-p1@test.local', 'email_verified', true),
  'email', '71570000-0000-4000-8000-000000000021', now(), now(), now()),
 ('71570000-0000-4000-8000-000000000035', '71570000-0000-4000-8000-000000000031',
  jsonb_build_object('sub', '71570000-0000-4000-8000-000000000031', 'email', 'rig-p2@test.local', 'email_verified', true),
  'email', '71570000-0000-4000-8000-000000000031', now(), now(), now()),
 ('71570000-0000-4000-8000-000000000045', '71570000-0000-4000-8000-000000000041',
  jsonb_build_object('sub', '71570000-0000-4000-8000-000000000041', 'email', 'rig-pend@test.local', 'email_verified', true),
  'email', '71570000-0000-4000-8000-000000000041', now(), now(), now());

insert into profiles (user_id, display_name) values
 ('71570000-0000-4000-8000-000000000001', 'Rig DM'),
 ('71570000-0000-4000-8000-000000000021', 'Rig Player One'),
 ('71570000-0000-4000-8000-000000000031', 'Rig Player Two'),
 ('71570000-0000-4000-8000-000000000041', 'Rig Pending');

insert into friendships (user_id, friend_id) values
 ('71570000-0000-4000-8000-000000000001', '71570000-0000-4000-8000-000000000021'),
 ('71570000-0000-4000-8000-000000000021', '71570000-0000-4000-8000-000000000001'),
 ('71570000-0000-4000-8000-000000000001', '71570000-0000-4000-8000-000000000031'),
 ('71570000-0000-4000-8000-000000000031', '71570000-0000-4000-8000-000000000001'),
 ('71570000-0000-4000-8000-000000000021', '71570000-0000-4000-8000-000000000031'),
 ('71570000-0000-4000-8000-000000000031', '71570000-0000-4000-8000-000000000021');

-- The rig DM's AI connection: a clone-vault secret copied (inside SQL,
-- the value never leaves the database) from the existing rehearsal key,
-- named exactly as the app names its own secrets.
select vault.create_secret(
  (select decrypted_secret from vault.decrypted_secrets
    where name like 'ai-key-%'
      and name <> 'ai-key-71570000-0000-4000-8000-000000000001'
    limit 1),
  'ai-key-71570000-0000-4000-8000-000000000001',
  'test rig clone key (copy of the clone rehearsal key)');

insert into ai_connections (owner_id, provider, enabled, daily_cap, allow_images, vault_secret_id)
values ('71570000-0000-4000-8000-000000000001', 'gemini', true, 500, false,
  (select id from vault.secrets where name = 'ai-key-71570000-0000-4000-8000-000000000001'));

-- ---------- tables (parties)
insert into parties (id, name, join_code, is_public, created_by, active_campaign_id, discord_voice_url)
values
 ('71570000-0000-4000-8000-000000000102', 'TEST RIG — Main Table', 'RIGMAIN', false,
  '71570000-0000-4000-8000-000000000001', null, 'https://discord.gg/test-rig-voice'),
 ('71570000-0000-4000-8000-000000000202', 'TEST RIG — AI Table', 'RIGAI01', false,
  '71570000-0000-4000-8000-000000000001', null, null),
 ('71570000-0000-4000-8000-000000000302', 'TEST RIG — Exit Table', 'RIGEXIT', false,
  '71570000-0000-4000-8000-000000000001', null, null),
 ('71570000-0000-4000-8000-000000000402', 'TEST RIG — Starter Table', 'RIGSTAR', false,
  '71570000-0000-4000-8000-000000000001', null, null);

insert into party_members (party_id, user_id, role) values
 ('71570000-0000-4000-8000-000000000102', '71570000-0000-4000-8000-000000000001', 'dm'),
 ('71570000-0000-4000-8000-000000000102', '71570000-0000-4000-8000-000000000021', 'player'),
 ('71570000-0000-4000-8000-000000000102', '71570000-0000-4000-8000-000000000031', 'player'),
 ('71570000-0000-4000-8000-000000000202', '71570000-0000-4000-8000-000000000001', 'dm'),
 ('71570000-0000-4000-8000-000000000202', '71570000-0000-4000-8000-000000000021', 'player'),
 ('71570000-0000-4000-8000-000000000202', '71570000-0000-4000-8000-000000000031', 'player'),
 ('71570000-0000-4000-8000-000000000302', '71570000-0000-4000-8000-000000000001', 'dm'),
 ('71570000-0000-4000-8000-000000000302', '71570000-0000-4000-8000-000000000031', 'player'),
 ('71570000-0000-4000-8000-000000000402', '71570000-0000-4000-8000-000000000001', 'dm'),
 ('71570000-0000-4000-8000-000000000102', '71570000-0000-4000-8000-000000000041', 'player');

insert into party_discord_settings (party_id, webhook_url, notify_board_posts, notify_approvals, notify_story_start, notify_music_start, updated_by)
values ('71570000-0000-4000-8000-000000000102',
  'https://yenjnwgshqattyxbsnra.supabase.co/functions/v1/discord-mock',
  true, true, false, false, '71570000-0000-4000-8000-000000000001');

-- ---------- campaigns
insert into campaigns (id, name, owner_id, party_id, is_public, categories, ai_dm_enabled, ai_dm_books_enabled, ai_dm_books_explicit_off, starter_id, completed_at, first_started_at)
values
 ('71570000-0000-4000-8000-000000000103', 'TEST RIG — Main Campaign',
  '71570000-0000-4000-8000-000000000001', '71570000-0000-4000-8000-000000000102', false, '[]'::jsonb,
  false, false, false, null, null, now() - interval '10 days'),
 ('71570000-0000-4000-8000-000000000203', 'TEST RIG — AI Campaign',
  '71570000-0000-4000-8000-000000000001', '71570000-0000-4000-8000-000000000202', false, '[]'::jsonb,
  true, true, false, null, null, now() - interval '6 days'),
 ('71570000-0000-4000-8000-000000000403', 'TEST RIG — Starter Campaign',
  '71570000-0000-4000-8000-000000000001', '71570000-0000-4000-8000-000000000402', false, '[]'::jsonb,
  true, true, false, 'delian-tomb', null, now() - interval '3 days'),
 ('71570000-0000-4000-8000-000000000503', 'TEST RIG — Ended Campaign',
  '71570000-0000-4000-8000-000000000001', '71570000-0000-4000-8000-000000000102', false, '[]'::jsonb,
  false, false, false, null, now() - interval '1 day', now() - interval '30 days'),
 ('71570000-0000-4000-8000-000000000303', 'TEST RIG — Exit Campaign',
  '71570000-0000-4000-8000-000000000001', '71570000-0000-4000-8000-000000000302', false, '[]'::jsonb,
  false, false, false, null, null, now() - interval '2 days');

update parties set active_campaign_id = '71570000-0000-4000-8000-000000000103'
  where id = '71570000-0000-4000-8000-000000000102';
update parties set active_campaign_id = '71570000-0000-4000-8000-000000000203'
  where id = '71570000-0000-4000-8000-000000000202';
update parties set active_campaign_id = '71570000-0000-4000-8000-000000000303'
  where id = '71570000-0000-4000-8000-000000000302';
update parties set active_campaign_id = '71570000-0000-4000-8000-000000000403'
  where id = '71570000-0000-4000-8000-000000000402';

insert into campaign_members (campaign_id, user_id, role) values
 ('71570000-0000-4000-8000-000000000103', '71570000-0000-4000-8000-000000000001', 'owner'),
 ('71570000-0000-4000-8000-000000000103', '71570000-0000-4000-8000-000000000021', 'player'),
 ('71570000-0000-4000-8000-000000000103', '71570000-0000-4000-8000-000000000031', 'player'),
 ('71570000-0000-4000-8000-000000000203', '71570000-0000-4000-8000-000000000001', 'owner'),
 ('71570000-0000-4000-8000-000000000203', '71570000-0000-4000-8000-000000000021', 'player'),
 ('71570000-0000-4000-8000-000000000203', '71570000-0000-4000-8000-000000000031', 'player'),
 ('71570000-0000-4000-8000-000000000103', '71570000-0000-4000-8000-000000000041', 'player'),
 ('71570000-0000-4000-8000-000000000403', '71570000-0000-4000-8000-000000000001', 'owner'),
 ('71570000-0000-4000-8000-000000000503', '71570000-0000-4000-8000-000000000001', 'owner'),
 ('71570000-0000-4000-8000-000000000303', '71570000-0000-4000-8000-000000000001', 'owner'),
 ('71570000-0000-4000-8000-000000000303', '71570000-0000-4000-8000-000000000031', 'player');

-- ---------- characters
insert into characters (id, player, name, race, class, level, hp, max_hp, ac, str, dex, con, int, wis, cha, gold, inventory, xp, user_id, party_id, campaign_id, image_url, spells, features)
values
 ('71570000-0000-4000-8000-000000000110', 'rigwald', 'Rigwald', 'Human', 'Fighter', 5, 32, 44, 16,
  16, 12, 14, 10, 13, 8, 120, 'Longsword, Shield, Rope, Rations x5', 6500,
  '71570000-0000-4000-8000-000000000021', '71570000-0000-4000-8000-000000000102',
  '71570000-0000-4000-8000-000000000103', 'assets/npc-bram.jpg', '', 'Second Wind, Action Surge'),
 ('71570000-0000-4000-8000-000000000111', 'rigella', 'Rigella', 'Elf', 'Wizard', 3, 17, 20, 12,
  8, 14, 12, 16, 10, 11, 45, 'Spellbook, Wand, Component pouch', 2600,
  '71570000-0000-4000-8000-000000000031', '71570000-0000-4000-8000-000000000102',
  '71570000-0000-4000-8000-000000000103', 'assets/npc-pip.jpg', 'Magic Missile, Shield, Fireball', 'Arcane Recovery'),
 ('71570000-0000-4000-8000-000000000112', 'npc_rigpip', 'Rigpip', 'Halfling', 'Rogue', 3, 21, 24, 14,
  10, 16, 12, 11, 13, 14, 0, 'Shortbow, Thieves tools', 900,
  null, '71570000-0000-4000-8000-000000000102',
  '71570000-0000-4000-8000-000000000103', 'assets/npc-pip.jpg', '', 'Sneak Attack 2d6'),
 ('71570000-0000-4000-8000-000000000113', 'rigpend', 'Pendina', 'Dwarf', 'Cleric', 2, 15, 17, 16,
  12, 10, 14, 9, 15, 13, 10, 'Mace, Holy symbol', 300,
  '71570000-0000-4000-8000-000000000041', '71570000-0000-4000-8000-000000000102',
  '71570000-0000-4000-8000-000000000103', 'assets/npc-liora.jpg', 'Cure Wounds', ''),
 ('71570000-0000-4000-8000-000000000114', 'rigvault', 'Rigvault', 'Elf', 'Ranger', 2, 18, 20, 13,
  12, 15, 12, 10, 14, 9, 30, 'Longbow, Quiver', 300,
  '71570000-0000-4000-8000-000000000021', null, null, 'assets/npc-pip.jpg', '', 'Favored Enemy'),
 ('71570000-0000-4000-8000-000000000210', 'rigbot', 'Rigbot', 'Half-Orc', 'Monk', 2, 16, 17, 13,
  14, 15, 13, 10, 12, 8, 15, 'Quarterstaff', 300,
  '71570000-0000-4000-8000-000000000021', '71570000-0000-4000-8000-000000000202',
  '71570000-0000-4000-8000-000000000203', 'assets/npc-bram.jpg', '', 'Ki'),
 ('71570000-0000-4000-8000-000000000211', 'rigbota', 'Rigbota', 'Human', 'Cleric', 2, 15, 17, 15,
  11, 10, 13, 10, 15, 12, 20, 'Warhammer, Shield', 300,
  '71570000-0000-4000-8000-000000000031', '71570000-0000-4000-8000-000000000202',
  '71570000-0000-4000-8000-000000000203', 'assets/npc-liora.jpg', 'Bless, Cure Wounds', ''),
 ('71570000-0000-4000-8000-000000000410', 'rigstart', 'Rigstart', 'Human', 'Fighter', 1, 12, 12, 15,
  15, 12, 14, 10, 11, 10, 25, 'Sword, Chain shirt', 0,
  '71570000-0000-4000-8000-000000000001', '71570000-0000-4000-8000-000000000402',
  '71570000-0000-4000-8000-000000000403', 'assets/npc-bram.jpg', '', ''),
 ('71570000-0000-4000-8000-000000000310', 'rigexit', 'Rigexit', 'Tiefling', 'Bard', 1, 9, 10, 12,
  9, 13, 11, 10, 12, 15, 12, 'Lute, Dagger', 0,
  '71570000-0000-4000-8000-000000000031', '71570000-0000-4000-8000-000000000302',
  '71570000-0000-4000-8000-000000000303', 'assets/npc-pip.jpg', 'Vicious Mockery', '');

update characters set join_mode = 'pending'
  where id = '71570000-0000-4000-8000-000000000113';

-- ---------- story frameworks (AI campaign + starter campaign)
insert into stories (id, owner_id, campaign_id, source_story_id, title, premise, blurb, setting, tone, length,
  level_min, level_max, start_level, party_size, hook, players_know, dm_background,
  villain_name, villain_goal, villain_plan, villain_motive, stakes, climax, rewards, structure, status)
values
 ('71570000-0000-4000-8000-000000000204', '71570000-0000-4000-8000-000000000001', null, null,
  'The Rig Bell Tolls', 'A test framework for the rig AI campaign.',
  'The bell of Rigford tolls for no one.', 'The village of Rigford', 'Light, test-sized', 'One session',
  1, 3, 2, 3, 'The innkeeper begs the party to learn why the bell tolls at midnight.',
  'The bell has tolled three nights running; nobody admits to climbing the tower.',
  'The tower ghost is the old ringer, who wants his name cleared.',
  'The Old Ringer', 'Be remembered kindly', 'Toll until someone investigates', 'Loneliness',
  'The village stops trusting the tower', 'The party names the ringer at dawn', '50 gold and the village''s thanks',
  'Arrival, investigation, dawn naming', 'ready'),
 ('71570000-0000-4000-8000-000000000404', '71570000-0000-4000-8000-000000000001', null, null,
  'The Delian Tomb (rig copy)', 'A rig-authored stand-in for the Delian Tomb starter framework.',
  'An old tomb, a newer goblin problem.', 'The Delian Tomb approach', 'Classic', 'One session',
  1, 2, 1, 4, 'Goblins have taken the tomb road.',
  'The tomb is old and the goblins are new.', 'The goblins flee a worse thing below.',
  'The Thing Below', 'Wake undisturbed', 'Let the goblins take the blame', 'Fear',
  'The road stays closed', 'The party clears the tomb', 'A knight''s old sword',
  'Road, tomb, depths', 'ready');

insert into stories (id, owner_id, campaign_id, source_story_id, title, premise, blurb, setting, tone, length,
  level_min, level_max, start_level, party_size, hook, players_know, dm_background,
  villain_name, villain_goal, villain_plan, villain_motive, stakes, climax, rewards, structure, status,
  generated_from_starter_id, framework_origin)
values
 ('71570000-0000-4000-8000-000000000205', '71570000-0000-4000-8000-000000000001',
  '71570000-0000-4000-8000-000000000203', '71570000-0000-4000-8000-000000000204',
  'The Rig Bell Tolls', 'A test framework for the rig AI campaign.',
  'The bell of Rigford tolls for no one.', 'The village of Rigford', 'Light, test-sized', 'One session',
  1, 3, 2, 3, 'The innkeeper begs the party to learn why the bell tolls at midnight.',
  'The bell has tolled three nights running; nobody admits to climbing the tower.',
  'The tower ghost is the old ringer, who wants his name cleared.',
  'The Old Ringer', 'Be remembered kindly', 'Toll until someone investigates', 'Loneliness',
  'The village stops trusting the tower', 'The party names the ringer at dawn', '50 gold and the village''s thanks',
  'Arrival, investigation, dawn naming', 'ready', null, 'authored'),
 ('71570000-0000-4000-8000-000000000405', '71570000-0000-4000-8000-000000000001',
  '71570000-0000-4000-8000-000000000403', '71570000-0000-4000-8000-000000000404',
  'The Delian Tomb (rig copy)', 'A rig-authored stand-in for the Delian Tomb starter framework.',
  'An old tomb, a newer goblin problem.', 'The Delian Tomb approach', 'Classic', 'One session',
  1, 2, 1, 4, 'Goblins have taken the tomb road.',
  'The tomb is old and the goblins are new.', 'The goblins flee a worse thing below.',
  'The Thing Below', 'Wake undisturbed', 'Let the goblins take the blame', 'Fear',
  'The road stays closed', 'The party clears the tomb', 'A knight''s old sword',
  'Road, tomb, depths', 'ready', 'delian-tomb', 'starter_generated');

insert into ai_dm_state (campaign_id, stands_note, last_scene_label, party_location_seed)
values
 ('71570000-0000-4000-8000-000000000203',
  'The party (Rigbot and Rigbota) stands at the gates of Rigford at dusk. The bell has just tolled once, out of hours. The innkeeper waits by the well, wringing his hands.',
  'Arrival at Rigford', '{"label":"Rigford"}'::jsonb),
 ('71570000-0000-4000-8000-000000000403',
  'Rigstart has just reached the Delian Tomb approach at first light. Goblin tracks cross the road.',
  'The tomb road', '{"label":"Delian Tomb approach"}'::jsonb);

-- ---------- main campaign mid-game state
insert into messages (id, author, body, campaign_id, user_id) values
 ('71570000-0000-4000-8000-000000000160', 'Rig DM',
  'Welcome to the test rig table. Everything here is fictional and exists so the whole site can be exercised end to end.',
  '71570000-0000-4000-8000-000000000103', '71570000-0000-4000-8000-000000000001'),
 ('71570000-0000-4000-8000-000000000161', 'Rig Player One',
  'Rigwald is ready. The goblins at the ruins will not clear themselves.',
  '71570000-0000-4000-8000-000000000103', '71570000-0000-4000-8000-000000000021');

insert into quests (id, title, description, status, campaign_id) values
 ('71570000-0000-4000-8000-000000000170', 'Clear the Rig Ruins', 'Drive the goblins out of the ruins east of Rigford.', 'Active',
  '71570000-0000-4000-8000-000000000103'),
 ('71570000-0000-4000-8000-000000000171', 'Find the Rig Bell', 'Recover the chapel bell from the river.', 'Done',
  '71570000-0000-4000-8000-000000000103');

insert into log_entries (id, title, body, campaign_id) values
 ('71570000-0000-4000-8000-000000000150', 'Rig Arrival',
  'The party reached the valley and saw Rigford below them.', '71570000-0000-4000-8000-000000000103'),
 ('71570000-0000-4000-8000-000000000151', 'Rig Camp at Rigford',
  'The party made camp at Rigford and met the innkeeper.', '71570000-0000-4000-8000-000000000103');

insert into maps (id, name, image_url, campaign_id) values
 ('71570000-0000-4000-8000-000000000130', 'TEST RIG World', 'assets/world-maps/aethoria.webp',
  '71570000-0000-4000-8000-000000000103');

insert into map_markers (id, map_id, x, y, label, kind, visited, area_map_url, campaign_id) values
 ('71570000-0000-4000-8000-000000000131', '71570000-0000-4000-8000-000000000130', 20, 30,
  'Rigford', 'Town', true, 'assets/area-tollhouse.jpg', '71570000-0000-4000-8000-000000000103'),
 ('71570000-0000-4000-8000-000000000132', '71570000-0000-4000-8000-000000000130', 55, 40,
  'Rig Ruins', 'Ruins', false, null, '71570000-0000-4000-8000-000000000103'),
 ('71570000-0000-4000-8000-000000000133', '71570000-0000-4000-8000-000000000130', 70, 65,
  'Rig Falls', 'Place', false, null, '71570000-0000-4000-8000-000000000103');

insert into map_cells (map_id, x, y, revealed, campaign_id)
select '71570000-0000-4000-8000-000000000130', gx, gy, true, '71570000-0000-4000-8000-000000000103'
from generate_series(17, 23) as gx, generate_series(27, 33) as gy;

insert into party_locations (id, log_id, label, marker_id, campaign_id) values
 ('71570000-0000-4000-8000-000000000140', '71570000-0000-4000-8000-000000000151', 'Rigford',
  '71570000-0000-4000-8000-000000000131', '71570000-0000-4000-8000-000000000103');

insert into npcs (id, name, kind, notes, image_url, visited, met, met_where, campaign_id) values
 ('71570000-0000-4000-8000-000000000180', 'Rig Innkeeper', 'NPC', 'Runs the Rigford inn; worried about the bell.',
  'assets/npc-liora.jpg', true, true, 'Rigford', '71570000-0000-4000-8000-000000000103'),
 ('71570000-0000-4000-8000-000000000181', 'Rig Stranger', 'NPC', 'A hooded figure seen near the ruins.',
  'assets/npc-pip.jpg', false, false, null, '71570000-0000-4000-8000-000000000103');

insert into combatants (id, name, initiative, hp, max_hp, side, campaign_id, character_id) values
 ('71570000-0000-4000-8000-000000000120', 'Rigwald', 18, 32, 44, 'party',
  '71570000-0000-4000-8000-000000000103', '71570000-0000-4000-8000-000000000110'),
 ('71570000-0000-4000-8000-000000000121', 'Rigella', 15, 17, 20, 'party',
  '71570000-0000-4000-8000-000000000103', '71570000-0000-4000-8000-000000000111'),
 ('71570000-0000-4000-8000-000000000122', 'Rig Goblin A', 12, 7, 7, 'enemy',
  '71570000-0000-4000-8000-000000000103', null),
 ('71570000-0000-4000-8000-000000000123', 'Rig Goblin B', 9, 3, 7, 'enemy',
  '71570000-0000-4000-8000-000000000103', null);

insert into battle_state (id, campaign_id, round, current_combatant_id)
values (715700101, '71570000-0000-4000-8000-000000000103', 2, '71570000-0000-4000-8000-000000000121');

insert into music_state (id, campaign_id, mood, track, playing)
values (715700102, '71570000-0000-4000-8000-000000000103', 'travel', null, false);

insert into rolls (id, roller, label, result, detail, "natural", campaign_id) values
 ('71570000-0000-4000-8000-000000000190', 'Rigwald', 'Longsword attack', 17, '1d20+5', 12,
  '71570000-0000-4000-8000-000000000103'),
 ('71570000-0000-4000-8000-000000000191', 'Rigella', 'Arcana', 14, '1d20+5', 9,
  '71570000-0000-4000-8000-000000000103');

insert into push_subscriptions (id, label, endpoint, p256dh, auth, campaign_id, user_id, enabled)
values ('71570000-0000-4000-8000-000000000192', 'Rig Phone (test)', 'https://example.test/push/rig-dm',
  'rigtestp256dh', 'rigtestauth', '71570000-0000-4000-8000-000000000103',
  '71570000-0000-4000-8000-000000000001', true);

-- on conflict: the achievement engine may award first_character itself
-- when the rig characters are inserted above.
insert into user_achievements (user_id, key, tier) values
 ('71570000-0000-4000-8000-000000000001', 'first_character', 1),
 ('71570000-0000-4000-8000-000000000001', 'boss_slayer', 1),
 ('71570000-0000-4000-8000-000000000021', 'first_character', 1)
on conflict do nothing;

select 'rig seeded' as result;
