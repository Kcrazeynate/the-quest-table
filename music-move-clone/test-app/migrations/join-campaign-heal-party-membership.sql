-- join_campaign: heal a split campaign/table membership (2026-12-06).
--
-- The bug (Nathan, 2026-12-06 ~18:07 PT): "why is it telling me that
-- I'm not a member of New Test campaign if I can see it? If I can see
-- it, I should be a member of it. Or if I'm not a member, I shouldn't
-- be able to see it anymore."
--
-- What happened: Nathan rejoined 'new test' on 2026-12-05 evening
-- (campaign_members.joined_at 2026-12-06 05:38:46 UTC) through the
-- Mission Board join path. The app's joinCampaign() inserted a
-- campaign_members row directly and never touched party_members, so
-- Nathan could see the campaign (it is public, and he is a campaign
-- member) while the 'new test' table listed only Rick as a member.
-- The server-side join_campaign() RPC already inserts both rows when
-- the campaign is the party's active room (Q5), but the app never
-- called it. A full-database check on 2026-12-06 found exactly one
-- split row: Nathan / new test. Every other campaign member has a
-- matching party row. Bram Ironwood's pending character row is
-- untouched by this migration.
--
-- This migration does two things:
--   1. join_campaign() becomes idempotent for existing members: an
--      already-member call heals a missing party row (active room
--      only) instead of raising 'Already a member'. The app now
--      calls this RPC for every join, and calls it on sign-in for
--      any campaign whose table row is missing, so a split heals
--      itself on next sign-in.
--   2. A one-time backfill inserts the missing party row for every
--      campaign member of a party's active, unfinished campaign.
--      Role is always 'player': the party DM is whoever already
--      holds the DM seat, and this must not create a second DM.
--
-- The RPC body below is otherwise verbatim from
-- migrations/party-redesign-rules.sql (the deployed body matches
-- that file exactly). The only change is the already-member block.
-- Grants are unchanged: authenticated only.
--
-- Run as one chunk in the SQL editor. Expect "Success. No rows
-- returned". The DO block at the end fails the chunk if any
-- active-room split remains after the backfill.

create or replace function public.join_campaign(p_campaign_id uuid, p_code text)
 returns boolean
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_is_public boolean;
  v_code text;
  v_completed timestamptz;
  v_party uuid;
  v_party_active uuid;
  v_party_locked uuid;
  v_allowed boolean;
  v_inserted uuid;
begin
  if auth.uid() is null then
    raise exception 'join_campaign requires a signed-in user.';
  end if;
  -- Lock order is party, then campaign: the same order
  -- create_party_campaign and transfer_party_dm use, so a join
  -- racing a leave or a start cannot deadlock. Read the party id
  -- without a lock, lock that party row, then lock the campaign
  -- row and re-read its fields from the locked row. A campaign's
  -- party never changes after creation, so the re-read matches
  -- the party locked above; if it ever did not, the call fails
  -- cleanly instead of touching a party it has not locked.
  select party_id into v_party
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    select active_campaign_id into v_party_active
    from public.parties where id = v_party for update;
  end if;
  select is_public, join_code, completed_at, party_id
    into v_is_public, v_code, v_completed, v_party_locked
    from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party_locked is distinct from v_party then
    raise exception 'The campaign changed. Try joining again.';
  end if;
  if v_completed is not null then
    raise exception 'This campaign is finished.';
  end if;
  if exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign_id and user_id = auth.uid()
  ) then
    -- Already in the room: heal a missing party row instead of
    -- failing. Split rows exist from the old app join path, which
    -- inserted campaign_members directly and never touched
    -- party_members, so a player could see a campaign (Mission
    -- Board / campaign member) while the table did not list them
    -- as a member. Only when this campaign is the party's current
    -- room (the Q5 rule above); a saved or standalone room stays
    -- room-only. The completed check above still applies, so a
    -- finished room is never healed into the party. No code check
    -- here: the caller is already a member of this campaign.
    if v_party is not null and v_party_active = p_campaign_id then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
    end if;
    return true;
  end if;
  if v_is_public then
    v_allowed := true;
  else
    v_allowed := v_code is not null
      and p_code is not null
      and btrim(p_code) = btrim(v_code);
  end if;
  if not v_allowed then
    raise exception 'Wrong join code.';
  end if;
  insert into public.campaign_members (campaign_id, user_id, role)
  values (p_campaign_id, auth.uid(), 'player')
  on conflict (campaign_id, user_id) do nothing
  returning campaign_id into v_inserted;
  if v_inserted is null then
    raise exception 'Already a member of this campaign.';
  end if;
  -- Q5: this campaign is the party's current room, so the joiner
  -- joins the group too. The party row is already locked above,
  -- so v_party_active (read from the locked row) cannot have
  -- changed between that read and the roster insert. A saved room
  -- or a standalone room inserts nothing. on conflict covers
  -- someone already on the roster (in the party but not yet in
  -- the room).
  if v_party is not null then
    if v_party_active = p_campaign_id then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
    end if;
  end if;
  return true;
end;
$function$;

revoke execute on function public.join_campaign(uuid, text) from public, anon;
grant execute on function public.join_campaign(uuid, text) to authenticated;

-- One-time backfill: every campaign member of a party's active,
-- unfinished campaign gets a party row if they do not have one.
insert into public.party_members (party_id, user_id, role)
select c.party_id, cm.user_id, 'player'
from public.campaign_members cm
join public.campaigns c on c.id = cm.campaign_id
join public.parties p on p.id = c.party_id and p.active_campaign_id = c.id
where c.completed_at is null
  and not exists (
    select 1 from public.party_members pm
    where pm.party_id = c.party_id and pm.user_id = cm.user_id
  )
on conflict (party_id, user_id) do nothing;

-- Post-check: no active-room split may remain. (Members of saved /
-- standalone rooms legitimately have no party row, so they are not
-- counted here.)
do $$
declare
  v_splits int;
begin
  select count(*) into v_splits
  from public.campaign_members cm
  join public.campaigns c on c.id = cm.campaign_id
  join public.parties p on p.id = c.party_id and p.active_campaign_id = c.id
  where c.completed_at is null
    and not exists (
      select 1 from public.party_members pm
      where pm.party_id = c.party_id and pm.user_id = cm.user_id
    );
  if v_splits <> 0 then
    raise exception 'join_campaign heal: % active-room split membership(s) remain', v_splits;
  end if;
end
$$;
