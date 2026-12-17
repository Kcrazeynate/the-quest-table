-- Party / campaign redesign, step 1 of 2: split the shared party.
-- Run this FIRST, in the Supabase SQL editor, before
-- party-redesign-rules.sql. (Nathan runs it; nothing here runs
-- from the app, and nothing here is deployed.)
--
-- The problem (Nathan, 2026-12-04): one party object, "Nathan &
-- Angela" (a84ec9c9), is the party for TWO live campaigns, "Nathan
-- & Angela" (a752cf4c) and "new test" (a3b87b1a). Because leaving
-- operated on the party, tapping Leave on "new test" removed you
-- from the whole party, which meant both campaigns. The rooms rule
-- (Nathan, 2026-12-04): a campaign is a room, a party is the group
-- in that ONE room, and leaving a campaign only leaves that room.
--
-- What this does, in order:
--   1. Creates a NEW party named "new test" for the "new test"
--      campaign, with its current room pointer set to "new test".
--      Its join code is generated the same way create_party does
--      ('party-' plus 6 hex chars). It is private, like the old
--      party. Its id is captured in a variable and reused below,
--      never hardcoded in two places.
--   2. Inserts three party_members rows for the new party: Nathan
--      as DM, Angela as player, Rick as player. Their join dates
--      are copied from their "new test" campaign membership dates
--      (Nathan and Angela 2026-11-30, Rick 2026-12-03), so the
--      earliest-joined order stays meaningful. This also fixes the
--      live inconsistency where Rick is a member of "new test" but
--      not of its party.
--   3. Re-points the "new test" campaign at the new party
--      (campaigns.party_id changes from a84ec9c9 to the new party).
--      "Nathan & Angela" keeps party a84ec9c9, unchanged.
--
-- What does NOT change: no rows are deleted. No character moves:
-- Milo and Sylvie stay in "Nathan & Angela"; Cassian and Bram stay
-- in "new test". No campaign_members rows change: each room keeps
-- its members. No campaign_players rows change. "Ricks Table" and
-- The Toll at Hollow Creek are untouched. Vault characters are
-- untouched.
--
-- Undo: before anyone acts under the new model, this is easy to
-- undo by hand: re-point "new test" back to a84ec9c9 and delete
-- the new party and its three member rows. Once someone leaves or
-- joins under the new model, undoing it by hand stops being clean,
-- which is why the split and the new rules ship together.
--
-- Safety: the whole split is guarded. If "new test" is no longer
-- on party a84ec9c9 (already split, or the data changed), the
-- block does nothing and says so instead of failing. Running this
-- file twice is safe.
--
-- The campaigns trigger that guards party_id changes
-- (block_direct_campaign_state_change) lets this through: in the
-- SQL editor there is no signed-in user, so auth.uid() is null
-- and the trigger trusts the write. That is the same pattern the
-- earlier migrations used.

do $$
declare
  v_new_party uuid := gen_random_uuid();
  v_new_code text := 'party-' || lower(substr(md5(gen_random_uuid()::text), 1, 6));
begin
  if exists (
    select 1 from public.campaigns
    where id = 'a3b87b1a-2bcb-4918-9819-10a57d2eb57b'
      and party_id = 'a84ec9c9-d441-4c10-87bc-f6ca78aff690'
  ) then
    insert into public.parties (id, name, join_code, is_public, active_campaign_id, created_by)
    values (
      v_new_party,
      'new test',
      v_new_code,
      false,
      'a3b87b1a-2bcb-4918-9819-10a57d2eb57b',
      'b9544048-5add-48bf-b465-24cd339c5bb0'
    );
    insert into public.party_members (party_id, user_id, role, joined_at) values
      (v_new_party, 'b9544048-5add-48bf-b465-24cd339c5bb0', 'dm',     '2026-11-30 05:43:29.455957+00'),
      (v_new_party, '3872e26d-70db-400d-a1cc-126d91e80654', 'player', '2026-11-30 05:43:29.455957+00'),
      (v_new_party, '91918c14-5d6c-4891-b111-4883b56329e7', 'player', '2026-12-03 15:34:46.752438+00');
    update public.campaigns
    set party_id = v_new_party
    where id = 'a3b87b1a-2bcb-4918-9819-10a57d2eb57b';
    raise notice 'Split done. New party for "new test": % (join code %)', v_new_party, v_new_code;
  else
    raise notice 'Nothing to split: "new test" is not on party a84ec9c9 (already split, or the data changed).';
  end if;
end $$;

-- Verification (read-only; run these after the split, before the
-- rules file, and stop if any check fails):
--
-- 1. Two parties exist, each with exactly one unfinished campaign:
--    select p.id, p.name, count(c.id) as live_rooms
--    from public.parties p
--    left join public.campaigns c
--      on c.party_id = p.id and c.completed_at is null
--    group by p.id, p.name order by p.name;
--    Expect: "Nathan & Angela" 1, "new test" 1, "Ricks Table" 1.
--
-- 2. "new test" has Nathan (DM), Angela, and Rick in its new party:
--    select pm.user_id, pm.role, pm.joined_at
--    from public.party_members pm
--    join public.parties p on p.id = pm.party_id
--    where p.name = 'new test' order by pm.joined_at;
--    Expect: three rows, Nathan dm, Angela player, Rick player.
--
-- 3. No characters moved:
--    select name, campaign_id from public.characters
--    where campaign_id is not null order by campaign_id, name;
--    Expect: Milo and Sylvie in a752cf4c; Cassian and Bram in a3b87b1a.
--
-- 4. No rows deleted: campaign_members still has the same members
--    per campaign as before the split.
