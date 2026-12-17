-- Post-walk database assertions for the test rig (CLONE ONLY).
-- Run AFTER walk/run.js, BEFORE the reseed. ONE statement on purpose:
-- the Management API query endpoint returns only the LAST result set
-- of a multi-statement file, so every verdict rides in one UNION ALL.
-- Columns: check | value | expect ('1', '0', '>=1', or a literal).
select * from (
  select 'party at Rig Ruins (log location write)' as check_name,
    (select count(*) from party_locations pl
      where pl.campaign_id = '71570000-0000-4000-8000-000000000103'
        and pl.created_at = (select max(created_at) from party_locations where campaign_id = pl.campaign_id)
        and pl.marker_id = '71570000-0000-4000-8000-000000000132')::text as value, '1' as expect
  union all select 'Discord test send reached the mock inbox',
    (select count(*) from discord_mock_inbox)::text, '>=1'
  union all select 'AI DM turn resolved (ai_dm_turns)',
    (select count(*) from ai_dm_turns where campaign_id = '71570000-0000-4000-8000-000000000203' and status = 'resolved')::text, '>=1'
  union all select 'AI DM State version written',
    (select count(*) from ai_dm_state_versions where campaign_id = '71570000-0000-4000-8000-000000000203')::text, '>=1'
  union all select 'seeded push subscription removed (trash-can Remove)',
    (select count(*) from push_subscriptions where id = '71570000-0000-4000-8000-000000000192')::text, '0'
  union all select 'Rigella XP reached 2700 (log effect award)',
    (select xp::text from characters where id = '71570000-0000-4000-8000-000000000111'), '2700'
  union all select 'Rigwald HP edited to 30 (sheet +/- buttons)',
    (select hp::text from characters where id = '71570000-0000-4000-8000-000000000110'), '30'
  union all select 'walk quest deleted',
    (select count(*) from quests where id = '71570000-0000-4000-8000-000000000171')::text, '0'
  union all select 'Pendina approved (no longer pending)',
    (select coalesce(join_mode, 'approved') from characters where id = '71570000-0000-4000-8000-000000000113'), 'not pending'
  union all select 'board post persisted',
    (select count(*) from messages where campaign_id = '71570000-0000-4000-8000-000000000103' and body like '%Rig board post%')::text, '>=1'
  union all select 'a fresh roll was recorded during the walk',
    (select count(*) from rolls where campaign_id = '71570000-0000-4000-8000-000000000103' and id::text not like '71570000-%')::text, '>=1'
  union all select 'P2 rejoined the Exit Table (friend invite)',
    (select count(*) from party_members where party_id = '71570000-0000-4000-8000-000000000302' and user_id = '71570000-0000-4000-8000-000000000031')::text, '1'
  union all select 'walk-created character exists (Rignew)',
    (select count(*) from characters where name = 'Rignew')::text, '>=1'
  union all select 'live starter start wrote a framework (stories)',
    (select count(*) from stories s join campaigns c on c.id = s.campaign_id
      where c.name = 'Frozen Sick' and c.owner_id = '71570000-0000-4000-8000-000000000001')::text, '>=1'
  union all select 'live starter campaign has the AI DM on',
    (select coalesce((select ai_dm_enabled::text from campaigns where name = 'Frozen Sick' and owner_id = '71570000-0000-4000-8000-000000000001' limit 1), 'missing')), 'true'
) v;
