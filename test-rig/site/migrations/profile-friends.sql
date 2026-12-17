-- Profile + Friends (item 65), 2026-12-04.
--
-- The profile is a scorecard in tabs (Achievements, Completed
-- campaigns, Highest levels, Characters) plus a Friends tab, and a
-- notification section where friend requests and campaign invites
-- land to accept or decline. Decisions (Nathan, 2026-12-04):
--   * Finding friends: search by gamer tag.
--   * Friends: send a request, they accept. No direct add.
--   * Campaign invites: the host/DM sends an invite, the friend
--     accepts if they want to join. On accept they go right into
--     the campaign AND the party (both). Their character still needs
--     DM approval (the existing pending flow, unchanged).
--   * Only the host/DM invites for now. Players inviting people to
--     a campaign someone else hosts is LATER.
--   * Profile visibility: anyone can see a profile.
--   * Block list and Discord link are LATER, not in this file.
--
-- New tables: friend_requests, friendships, campaign_invites,
-- user_achievements. No notifications table: the notification
-- section reads the pending rows of friend_requests and
-- campaign_invites addressed to you.
--
-- Writes go through the SECURITY DEFINER RPCs only; the tables
-- have SELECT policies for the reads the app does directly, and no
-- INSERT/UPDATE/DELETE policies, so a direct write is refused.
-- The block-list check slots into the two send functions later.
--
-- Review fixes (Copilot review, 2026-12-04, verified by Rick):
--   * get_profile_scorecard is privacy-scoped: your own profile
--     shows everything; anyone else's shows only public campaigns
--     and public-campaign characters, never vault characters or
--     private campaign names. Highest level excludes a fresh vault
--     character created at a high level with 0 XP.
--   * Table SELECT grants for authenticated (no INSERT/UPDATE/
--     DELETE), so the direct reads do not fail with 42501.
--   * Invites: send requires an unfinished campaign, the party's
--     active campaign, and friendship; accept re-checks expiry
--     (14 days), the inviter's host rights, unfinished, and the
--     active room, and locks the campaign row first. A decline
--     cools down for 7 days on both send functions, and pending
--     outgoing friend requests are capped at 20.
--   * Friend search goes through search_profiles_by_tag (escaped
--     ilike, capped at 10) instead of a direct profiles read.
--   * Achievements only count campaigns with at least 2 members,
--     so solo campaigns cannot be farmed for tiers.
--
-- Review fixes, round 2 (Copilot review, 2026-12-04, verified by Rick):
--   * search_profiles_by_tag escapes the backslash first, then %
--     and _, with single backslashes, and returns nothing for a
--     query shorter than 2 characters.
--   * cancel_friend_request and cancel_campaign_invite let the
--     sender withdraw a pending request or invite; the 20-request
--     cap counts only requests from the last 30 days.
--   * respond_campaign_invite locks the party first, then the
--     campaign, matching join_party.
--   * Highest level on a public profile counts only approved
--     characters with XP in a public campaign with at least 2
--     members; pending characters never show to non-owners.
--   * Partial indexes for the notification reads and the cap query.
--
-- Review fixes, round 3 (Copilot review, 2026-12-04, verified by Rick):
--   * Cancelling marks the row 'cancelled' instead of deleting
--     it, and both send functions rate-limit the caller to 10
--     sends per hour (any status), so a send/cancel loop cannot
--     spam notifications. The 20-pending cap still counts only
--     pending rows from the last 30 days.
--   * respond_campaign_invite fails safe if the campaign moved
--     to a different party between the two party_id reads.
--
-- Achievements starter set (Nathan, 2026-12-04):
--   * campaign_created: 1, then every 5 up to 100.
--   * campaign_completed: 1, then every 5 up to 100.
--   * campaign_dm: 1, then every 5 up to 100. Only completed
--     campaigns count; you have to finish the campaign as the DM
--     (Nathan, 2026-12-04).
--   * campaign_hosted: 1, then every 5 up to 100. Completed
--     campaigns you host (owner or party DM). Anyone can host, it
--     does not have to be your own campaign, and even a solo
--     campaign counts, but it has to be completed (Nathan,
--     2026-12-04). No 2-member minimum, unlike the other campaign
--     keys.
--   * friends: 1, then every 5 up to 100.
--   * played_with_friend: share a campaign with a friend.
--   * played_full_party_friends: a campaign with at least 3
--     members where every other member is a friend.
-- check_achievements() computes all of these for the caller and
-- awards newly earned tiers, idempotently. The app calls it on
-- profile load (backfill) and after each event that can earn one.
--
-- Run as one chunk in the SQL editor. Expect "Success. No rows returned".
-- Safe to re-run: tables use if not exists, functions are
-- CREATE OR REPLACE, policies are dropped and recreated.

-- ---------- Tables ----------

create table if not exists public.friend_requests (
  id uuid primary key default gen_random_uuid(),
  from_user_id uuid not null references auth.users(id) on delete cascade,
  to_user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined', 'cancelled')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  constraint friend_requests_not_self check (from_user_id <> to_user_id)
);
-- One pending request per pair, in either direction.
create unique index if not exists friend_requests_one_pending
  on public.friend_requests (least(from_user_id, to_user_id), greatest(from_user_id, to_user_id))
  where status = 'pending';
-- Notification reads filter on the recipient and pending status,
-- and the cap query counts pending outgoing requests by sender.
create index if not exists friend_requests_pending_to
  on public.friend_requests (to_user_id)
  where status = 'pending';
create index if not exists friend_requests_from
  on public.friend_requests (from_user_id);

create table if not exists public.friendships (
  user_id uuid not null references auth.users(id) on delete cascade,
  friend_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, friend_id),
  constraint friendships_not_self check (user_id <> friend_id)
);
-- Two rows per friendship (A to B and B to A), so "my friends" is a
-- simple query on user_id.

create table if not exists public.campaign_invites (
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.campaigns(id) on delete cascade,
  campaign_name text not null default '',
  from_user_id uuid not null references auth.users(id) on delete cascade,
  to_user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined', 'cancelled')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  constraint campaign_invites_not_self check (from_user_id <> to_user_id)
);
-- One pending invite per (campaign, person).
create unique index if not exists campaign_invites_one_pending
  on public.campaign_invites (campaign_id, to_user_id)
  where status = 'pending';
-- Notification reads filter on the recipient and pending status.
create index if not exists campaign_invites_pending_to
  on public.campaign_invites (to_user_id)
  where status = 'pending';

create table if not exists public.user_achievements (
  user_id uuid not null references auth.users(id) on delete cascade,
  key text not null,
  tier integer not null default 1 check (tier >= 1),
  earned_at timestamptz not null default now(),
  primary key (user_id, key, tier)
);

-- ---------- Row level security ----------

alter table public.friend_requests enable row level security;
alter table public.friendships enable row level security;
alter table public.campaign_invites enable row level security;
alter table public.user_achievements enable row level security;

drop policy if exists "Own requests read" on public.friend_requests;
create policy "Own requests read" on public.friend_requests
  for select using (from_user_id = auth.uid() or to_user_id = auth.uid());

drop policy if exists "Own friendships read" on public.friendships;
create policy "Own friendships read" on public.friendships
  for select using (user_id = auth.uid());

drop policy if exists "Own invites read" on public.campaign_invites;
create policy "Own invites read" on public.campaign_invites
  for select using (from_user_id = auth.uid() or to_user_id = auth.uid());

drop policy if exists "Achievements read" on public.user_achievements;
create policy "Achievements read" on public.user_achievements
  for select using (auth.uid() is not null);

-- ---------- Friend requests ----------

create or replace function public.send_friend_request(p_to_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'send_friend_request requires a signed-in user.';
  end if;
  if p_to_user_id = auth.uid() then
    raise exception 'You cannot friend yourself.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_to_user_id) then
    raise exception 'That player does not exist.';
  end if;
  if exists (select 1 from public.friendships where user_id = auth.uid() and friend_id = p_to_user_id) then
    raise exception 'You are already friends.';
  end if;
  if exists (select 1 from public.friend_requests
             where status = 'pending'
               and ((from_user_id = auth.uid() and to_user_id = p_to_user_id)
                 or (from_user_id = p_to_user_id and to_user_id = auth.uid()))) then
    raise exception 'There is already a pending friend request between you.';
  end if;
  -- A declined request cools down for 7 days before a fresh one
  -- can be sent, so a decline cannot be followed by an immediate
  -- repeat request.
  if exists (select 1 from public.friend_requests
             where from_user_id = auth.uid() and to_user_id = p_to_user_id
               and status = 'declined' and responded_at > now() - interval '7 days') then
    raise exception 'Wait a little before sending another request.';
  end if;
  -- Rate limit: count every row the caller sent in the last hour,
  -- whatever its status. Cancelling keeps the row now, so a
  -- send/cancel loop still counts toward this limit and cannot
  -- spam notifications without ever reaching the pending cap.
  if (select count(*) from public.friend_requests
      where from_user_id = auth.uid()
        and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'You are sending too many requests. Wait a little before sending another.';
  end if;
  -- Cap pending outgoing requests so one account cannot spray
  -- requests at every player on the board. Only requests from the
  -- last 30 days count, so old ignored requests do not trap the
  -- sender at the cap forever; the sender can also withdraw one
  -- with cancel_friend_request.
  if (select count(*) from public.friend_requests
      where from_user_id = auth.uid() and status = 'pending'
        and created_at > now() - interval '30 days') >= 20 then
    raise exception 'You have too many friend requests waiting.';
  end if;
  insert into public.friend_requests (from_user_id, to_user_id)
  values (auth.uid(), p_to_user_id)
  returning id into v_id;
  return v_id;
end;
$function$;

create or replace function public.respond_friend_request(p_request_id uuid, p_accept boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_from uuid;
  v_to uuid;
begin
  if auth.uid() is null then
    raise exception 'respond_friend_request requires a signed-in user.';
  end if;
  select from_user_id, to_user_id into v_from, v_to
  from public.friend_requests where id = p_request_id for update;
  if not found then
    raise exception 'Friend request not found.';
  end if;
  if v_to <> auth.uid() then
    raise exception 'Only the player it was sent to can answer it.';
  end if;
  if exists (select 1 from public.friend_requests where id = p_request_id and status <> 'pending') then
    raise exception 'That friend request was already answered.';
  end if;
  if p_accept then
    insert into public.friendships (user_id, friend_id)
    values (v_from, v_to), (v_to, v_from)
    on conflict do nothing;
    update public.friend_requests
    set status = 'accepted', responded_at = now()
    where id = p_request_id;
  else
    update public.friend_requests
    set status = 'declined', responded_at = now()
    where id = p_request_id;
  end if;
  return true;
end;
$function$;

create or replace function public.remove_friend(p_friend_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null then
    raise exception 'remove_friend requires a signed-in user.';
  end if;
  delete from public.friendships
  where (user_id = auth.uid() and friend_id = p_friend_id)
     or (user_id = p_friend_id and friend_id = auth.uid());
  return true;
end;
$function$;

-- Lets the sender withdraw a pending friend request. Only the
-- sender may call it, and only while the request is still pending;
-- the recipient answers with respond_friend_request instead.
create or replace function public.cancel_friend_request(p_request_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_from uuid;
begin
  if auth.uid() is null then
    raise exception 'cancel_friend_request requires a signed-in user.';
  end if;
  select from_user_id into v_from
  from public.friend_requests where id = p_request_id for update;
  if not found then
    raise exception 'Friend request not found.';
  end if;
  if v_from <> auth.uid() then
    raise exception 'Only the player who sent it can cancel it.';
  end if;
  if exists (select 1 from public.friend_requests where id = p_request_id and status <> 'pending') then
    raise exception 'That friend request was already answered.';
  end if;
  -- Keep the row as 'cancelled' instead of deleting it, so a
  -- send/cancel loop still counts toward the hourly rate limit
  -- in send_friend_request.
  update public.friend_requests
  set status = 'cancelled', responded_at = now()
  where id = p_request_id;
  return true;
end;
$function$;

-- ---------- Campaign invites ----------

create or replace function public.send_campaign_invite(p_campaign_id uuid, p_to_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_id uuid;
  v_owner uuid;
  v_party uuid;
  v_name text;
  v_completed timestamptz;
  v_active uuid;
begin
  if auth.uid() is null then
    raise exception 'send_campaign_invite requires a signed-in user.';
  end if;
  select owner_id, party_id, name, completed_at into v_owner, v_party, v_name, v_completed
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
  -- Only the host/DM invites for now: the campaign owner, a
  -- campaign owner/dm role, or the party DM. Players inviting
  -- people to a campaign someone else hosts is a later feature.
  if not (v_owner = auth.uid()
       or public.is_campaign_dm(p_campaign_id)
       or (v_party is not null and public.is_party_dm(v_party))) then
    raise exception 'Only the host of the campaign can invite players to it.';
  end if;
  -- A party is the group in one room. An invite must be to the
  -- room the party is currently playing, never to a saved room,
  -- or the invitee would be in the party but not in its room.
  if v_party is not null then
    select active_campaign_id into v_active
    from public.parties where id = v_party;
    if not found or v_active is distinct from p_campaign_id then
      raise exception 'You can only invite players to the campaign the party is currently playing.';
    end if;
  end if;
  if p_to_user_id = auth.uid() then
    raise exception 'You cannot invite yourself.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_to_user_id) then
    raise exception 'That player does not exist.';
  end if;
  -- Invites are friends-only: only someone you are already
  -- friends with can be invited to your campaign.
  if not exists (select 1 from public.friendships where user_id = auth.uid() and friend_id = p_to_user_id) then
    raise exception 'You can only invite friends to your campaign.';
  end if;
  if exists (select 1 from public.campaign_members where campaign_id = p_campaign_id and user_id = p_to_user_id) then
    raise exception 'That player is already in the campaign.';
  end if;
  if exists (select 1 from public.campaign_invites
             where campaign_id = p_campaign_id and to_user_id = p_to_user_id and status = 'pending') then
    raise exception 'That player already has a pending invite to this campaign.';
  end if;
  -- A declined invite cools down for 7 days, same as a friend
  -- request, so a decline cannot be followed by an immediate
  -- repeat invite.
  if exists (select 1 from public.campaign_invites
             where campaign_id = p_campaign_id and from_user_id = auth.uid() and to_user_id = p_to_user_id
               and status = 'declined' and responded_at > now() - interval '7 days') then
    raise exception 'Wait a little before sending another invite.';
  end if;
  -- Rate limit: count every invite the caller sent in the last
  -- hour, whatever its status, so a send/cancel loop cannot spam
  -- notifications. Cancelled invites are kept as rows.
  if (select count(*) from public.campaign_invites
      where from_user_id = auth.uid()
        and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'You are sending too many invites. Wait a little before sending another.';
  end if;
  -- The campaign name is copied onto the invite, because the
  -- invitee cannot read a private campaign they are not in yet,
  -- and the notification still has to say which campaign it is.
  insert into public.campaign_invites (campaign_id, campaign_name, from_user_id, to_user_id)
  values (p_campaign_id, v_name, auth.uid(), p_to_user_id)
  returning id into v_id;
  return v_id;
end;
$function$;

create or replace function public.respond_campaign_invite(p_invite_id uuid, p_accept boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_campaign uuid;
  v_to uuid;
  v_from uuid;
  v_created timestamptz;
  v_party uuid;
  v_party_first uuid;
  v_owner uuid;
  v_completed timestamptz;
  v_active uuid;
begin
  if auth.uid() is null then
    raise exception 'respond_campaign_invite requires a signed-in user.';
  end if;
  select campaign_id, to_user_id, from_user_id, created_at into v_campaign, v_to, v_from, v_created
  from public.campaign_invites where id = p_invite_id for update;
  if not found then
    raise exception 'Campaign invite not found.';
  end if;
  if v_to <> auth.uid() then
    raise exception 'Only the player it was sent to can answer it.';
  end if;
  if exists (select 1 from public.campaign_invites where id = p_invite_id and status <> 'pending') then
    raise exception 'That campaign invite was already answered.';
  end if;
  if p_accept then
    -- Re-check everything at accept time. The invite may be old,
    -- the DM role may have moved, or the room may have finished
    -- or changed since it was sent. Any failure raises here, so
    -- nothing is inserted.
    if v_created < now() - interval '14 days' then
      raise exception 'That invite has expired. Ask the host to send a fresh one.';
    end if;
    -- Lock order is party first, then campaign, the same order
    -- join_party uses. Locking the campaign first and the party
    -- after would deadlock against it. Read the party id first
    -- (plain read, just to know which party to lock).
    select party_id into v_party
    from public.campaigns where id = v_campaign;
    if not found then
      raise exception 'Campaign not found.';
    end if;
    -- Remember which party was locked, so the re-read below can
    -- tell whether the campaign moved to a different party.
    v_party_first := v_party;
    if v_party is not null then
      select active_campaign_id into v_active
      from public.parties where id = v_party for update;
      if not found then
        raise exception 'Party not found.';
      end if;
    end if;
    -- Now lock the campaign row and re-read the room state from
    -- it. The party id is overwritten with the re-read value for
    -- the inserts below.
    select owner_id, party_id, completed_at into v_owner, v_party, v_completed
    from public.campaigns where id = v_campaign for update;
    if not found then
      raise exception 'Campaign not found.';
    end if;
    -- If the campaign moved to a different party between the two
    -- reads, the active room was read from the old party and is
    -- meaningless. Fail safe and make the caller try again.
    if v_party is distinct from v_party_first then
      raise exception 'The campaign changed. Try again.';
    end if;
    -- The inviter must still have host rights. is_campaign_dm and
    -- is_party_dm check the caller, so the same rule is written
    -- out here for the inviter (v_from): the campaign owner, a
    -- campaign owner/dm role, or the party DM.
    if not (v_owner = v_from
         or exists (select 1 from public.campaign_members
                    where campaign_id = v_campaign and user_id = v_from and role in ('owner', 'dm'))
         or (v_party is not null and exists (select 1 from public.party_members
                    where party_id = v_party and user_id = v_from and role = 'dm'))) then
      raise exception 'The host no longer runs this campaign. Ask them to send a fresh invite.';
    end if;
    if v_completed is not null then
      raise exception 'That campaign is finished.';
    end if;
    -- The room must still be the one the party is playing. The
    -- active room was read from the locked party row above, so it
    -- cannot have moved between the check and the inserts.
    if v_party is not null then
      if v_active is distinct from v_campaign then
        raise exception 'That campaign is no longer the one the party is playing.';
      end if;
    end if;
    -- They go right into the campaign AND the party (both). The
    -- character they bring still needs DM approval through the
    -- existing pending flow; nothing here touches characters.
    insert into public.campaign_members (campaign_id, user_id, role)
    values (v_campaign, auth.uid(), 'player')
    on conflict (campaign_id, user_id) do nothing;
    if v_party is not null then
      insert into public.party_members (party_id, user_id, role)
      values (v_party, auth.uid(), 'player')
      on conflict (party_id, user_id) do nothing;
    end if;
    update public.campaign_invites
    set status = 'accepted', responded_at = now()
    where id = p_invite_id;
  else
    update public.campaign_invites
    set status = 'declined', responded_at = now()
    where id = p_invite_id;
  end if;
  return true;
end;
$function$;

-- Lets the host withdraw a pending campaign invite, for example
-- after mis-inviting someone. Only the sender may call it, and
-- only while the invite is still pending; the recipient answers
-- with respond_campaign_invite instead.
create or replace function public.cancel_campaign_invite(p_invite_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_from uuid;
begin
  if auth.uid() is null then
    raise exception 'cancel_campaign_invite requires a signed-in user.';
  end if;
  select from_user_id into v_from
  from public.campaign_invites where id = p_invite_id for update;
  if not found then
    raise exception 'Campaign invite not found.';
  end if;
  if v_from <> auth.uid() then
    raise exception 'Only the player who sent it can cancel it.';
  end if;
  if exists (select 1 from public.campaign_invites where id = p_invite_id and status <> 'pending') then
    raise exception 'That campaign invite was already answered.';
  end if;
  -- Keep the row as 'cancelled' instead of deleting it, so a
  -- send/cancel loop still counts toward the hourly rate limit
  -- in send_campaign_invite.
  update public.campaign_invites
  set status = 'cancelled', responded_at = now()
  where id = p_invite_id;
  return true;
end;
$function$;

-- ---------- Achievements ----------

-- Computes every achievement count for the caller and awards newly
-- earned tiers, idempotently (on conflict do nothing). Returns the
-- tiers earned by this call as a JSON array of {key, tier}, so the
-- app can refresh the Achievements tab. The app calls it on profile
-- load (backfill for progress earned before this feature) and after
-- each event that can earn one (campaign created, campaign
-- completed, friend added, invite accepted).
--
-- Count definitions (judgment calls, see the plan):
--   campaign_created: campaigns you own (owner_id). There is no
--     separate creator column; the creator is the owner.
--   campaign_completed: completed campaigns you are or were a
--     member of (campaign_members or campaign_players).
--   campaign_dm: COMPLETED campaigns where you are the owner or the
--     party DM. You have to finish the campaign as the DM to earn
--     it (Nathan, 2026-12-04). That matches the app's own notion
--     of DM (owner or dm role).
--   campaign_hosted: COMPLETED campaigns where you are the owner or
--     the party DM. Anyone can host, it does not have to be your
--     own campaign, and even a solo campaign counts, but it has to
--     be completed (Nathan, 2026-12-04). No 2-member minimum.
--   friends: your friendship rows (one per friend).
--   played_with_friend: you share a campaign with a friend.
--   played_full_party_friends: a campaign with at least 3 members
--     where every other member is a friend. Three is the smallest
--     party that is more than a duo; a two-person party would make
--     this identical to played_with_friend.
-- Anti-farm rule (review fix): campaign_created, campaign_completed
-- and campaign_dm only count campaigns with at least 2 members
-- (count in campaign_members), so one user cannot create and
-- complete 100 solo campaigns alone to farm tiers. Judgment call,
-- flagged: Nathan plays duo with Angela, so 2-member campaigns
-- still count; a truly solo campaign would not. campaign_hosted is
-- exempt: a solo campaign counts for hosting as long as it is
-- completed (Nathan, 2026-12-04).
-- Tiered keys award at 1, then every 5 up to 100.
create or replace function public.check_achievements()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_created int;
  v_completed int;
  v_dm int;
  v_hosted int;
  v_friends int;
  v_played_friend boolean;
  v_played_full boolean;
  v_new jsonb := '[]'::jsonb;
  v_key text;
  v_count int;
  v_tier int;
  v_rk text;
  v_rt int;
begin
  if auth.uid() is null then
    raise exception 'check_achievements requires a signed-in user.';
  end if;

  select count(*) into v_created
  from public.campaigns c
  where c.owner_id = auth.uid()
    and (select count(*) from public.campaign_members cm where cm.campaign_id = c.id) >= 2;

  select count(distinct c.id) into v_completed
  from public.campaigns c
  where c.completed_at is not null
    and (select count(*) from public.campaign_members cm where cm.campaign_id = c.id) >= 2
    and (exists (select 1 from public.campaign_members cm where cm.campaign_id = c.id and cm.user_id = auth.uid())
      or exists (select 1 from public.campaign_players cp where cp.campaign_id = c.id and cp.user_id = auth.uid()));

  select count(distinct c.id) into v_dm
  from public.campaigns c
  where c.completed_at is not null
    and (c.owner_id = auth.uid()
     or exists (select 1 from public.party_members pm
                where pm.party_id = c.party_id and pm.user_id = auth.uid() and pm.role = 'dm'))
    and (select count(*) from public.campaign_members cm where cm.campaign_id = c.id) >= 2;

  select count(distinct c.id) into v_hosted
  from public.campaigns c
  where c.completed_at is not null
    and (c.owner_id = auth.uid()
     or exists (select 1 from public.party_members pm
                where pm.party_id = c.party_id and pm.user_id = auth.uid() and pm.role = 'dm'));

  select count(*) into v_friends
  from public.friendships where user_id = auth.uid();

  select exists (
    select 1 from public.campaign_members cm
    join public.campaign_members other
      on other.campaign_id = cm.campaign_id and other.user_id <> auth.uid()
    join public.friendships f
      on f.user_id = auth.uid() and f.friend_id = other.user_id
    where cm.user_id = auth.uid()
  ) into v_played_friend;

  select exists (
    select 1 from public.campaign_members cm
    where cm.user_id = auth.uid()
      and (select count(*) from public.campaign_members m where m.campaign_id = cm.campaign_id) >= 3
      and not exists (
        select 1 from public.campaign_members other
        where other.campaign_id = cm.campaign_id and other.user_id <> auth.uid()
          and not exists (select 1 from public.friendships f where f.user_id = auth.uid() and f.friend_id = other.user_id)
      )
  ) into v_played_full;

  -- Tiered keys: 1, then every 5 up to 100.
  for v_key, v_count in
    select * from (values
      ('campaign_created', v_created),
      ('campaign_completed', v_completed),
      ('campaign_dm', v_dm),
      ('campaign_hosted', v_hosted),
      ('friends', v_friends)) as t(k, c)
  loop
    for v_tier in select unnest(array[1,5,10,15,20,25,30,35,40,45,50,55,60,65,70,75,80,85,90,95,100]) loop
      if v_count >= v_tier then
        insert into public.user_achievements (user_id, key, tier)
        values (auth.uid(), v_key, v_tier)
        on conflict do nothing
        returning key, tier into v_rk, v_rt;
        if found then
          v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
        end if;
      end if;
    end loop;
  end loop;

  -- Single-tier keys.
  if v_played_friend then
    insert into public.user_achievements (user_id, key, tier)
    values (auth.uid(), 'played_with_friend', 1)
    on conflict do nothing
    returning key, tier into v_rk, v_rt;
    if found then
      v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
    end if;
  end if;
  if v_played_full then
    insert into public.user_achievements (user_id, key, tier)
    values (auth.uid(), 'played_full_party_friends', 1)
    on conflict do nothing
    returning key, tier into v_rk, v_rt;
    if found then
      v_new := v_new || jsonb_build_object('key', v_rk, 'tier', v_rt);
    end if;
  end if;

  return v_new;
end;
$function$;

-- ---------- Profile scorecard ----------

-- One read for the whole scorecard, for any profile. Profiles are
-- public, but what you see depends on whose it is. Your own profile
-- shows everything, including vault characters and private
-- campaigns. Anyone else's shows only what is public: completed
-- campaigns in public campaigns, and characters in public
-- campaigns. Vault characters never show to anyone else, and a
-- private campaign's name never leaks. Highest level for your own
-- profile counts characters that are in a campaign or have earned
-- XP, so a fresh vault character created at level 20 with 0 XP
-- does not inflate it; a vaulted character that earned XP still
-- counts. For anyone else's profile it is the highest level among
-- their public-campaign characters only.
create or replace function public.get_profile_scorecard(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_out jsonb;
  v_is_owner boolean;
begin
  if auth.uid() is null then
    raise exception 'get_profile_scorecard requires a signed-in user.';
  end if;
  if not exists (select 1 from public.profiles where user_id = p_user_id) then
    raise exception 'Profile not found.';
  end if;
  v_is_owner := (p_user_id = auth.uid());
  select jsonb_build_object(
    'user_id', p.user_id,
    'display_name', p.display_name,
    'bio', p.bio,
    'looking_for', p.looking_for,
    'completed_campaigns', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'completed_at', c.completed_at) order by c.completed_at desc)
      from public.campaigns c
      where c.completed_at is not null
        and (v_is_owner or c.is_public is true)
        and (exists (select 1 from public.campaign_members cm where cm.campaign_id = c.id and cm.user_id = p_user_id)
          or exists (select 1 from public.campaign_players cp where cp.campaign_id = c.id and cp.user_id = p_user_id))
    ), '[]'::jsonb),
    'characters', coalesce((
      select jsonb_agg(jsonb_build_object('id', ch.id, 'name', ch.name, 'race', ch.race, 'class', ch.class, 'level', ch.level, 'campaign_id', ch.campaign_id, 'campaign_name', c.name) order by ch.level desc nulls last, ch.name)
      from public.characters ch
      left join public.campaigns c on c.id = ch.campaign_id
      where ch.user_id = p_user_id
        and (v_is_owner or ch.status = 'approved')
        and (v_is_owner or (ch.campaign_id is not null and c.is_public is true))
    ), '[]'::jsonb),
    'highest_level', case when v_is_owner then
      (select max(level) from public.characters where user_id = p_user_id and status = 'approved' and (campaign_id is not null or coalesce(xp, 0) > 0))
    else
      (select max(ch.level) from public.characters ch join public.campaigns c on c.id = ch.campaign_id where ch.user_id = p_user_id and c.is_public is true and ch.status = 'approved' and coalesce(ch.xp, 0) > 0 and (select count(*) from public.campaign_members cm where cm.campaign_id = c.id) >= 2)
    end,
    'achievements', coalesce((
      select jsonb_agg(jsonb_build_object('key', a.key, 'tier', a.tier, 'earned_at', a.earned_at) order by a.earned_at)
      from public.user_achievements a where a.user_id = p_user_id
    ), '[]'::jsonb)
  ) into v_out
  from public.profiles p where p.user_id = p_user_id;
  return v_out;
end;
$function$;

-- ---------- Profile search ----------

-- Friend search by gamer tag. The app must not query profiles
-- directly (any signed-in user could list every profile), so the
-- search goes through this RPC: an ilike match on display_name,
-- capped at 10 results. % and _ in the query are escaped so they
-- match literally instead of acting as wildcards.
create or replace function public.search_profiles_by_tag(p_query text)
returns table(user_id uuid, display_name text, bio text)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_pattern text;
begin
  if auth.uid() is null then
    raise exception 'search_profiles_by_tag requires a signed-in user.';
  end if;
  -- Minimum length is defense in depth (the app already enforces
  -- it): a one-letter probe is a cheap way to list names, ten at
  -- a time. Short queries simply return nothing.
  if length(btrim(coalesce(p_query, ''))) < 2 then
    return;
  end if;
  -- Escape the backslash FIRST, then % and _, with single
  -- backslashes (standard_conforming_strings is on, so '\' is one
  -- backslash and '\\' is two). With ESCAPE '\', \\ is a literal
  -- backslash, \% a literal %, \_ a literal _.
  v_pattern := '%' || replace(replace(replace(coalesce(p_query,''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
  return query
  select p.user_id, p.display_name, p.bio
  from public.profiles p
  where p.display_name ilike v_pattern escape '\'
  order by p.display_name
  limit 10;
end;
$function$;

-- ---------- Grants ----------

revoke execute on function public.search_profiles_by_tag(text) from public, anon;
grant execute on function public.search_profiles_by_tag(text) to authenticated;

revoke execute on function public.send_friend_request(uuid) from public, anon;
grant execute on function public.send_friend_request(uuid) to authenticated;
revoke execute on function public.respond_friend_request(uuid, boolean) from public, anon;
grant execute on function public.respond_friend_request(uuid, boolean) to authenticated;
revoke execute on function public.remove_friend(uuid) from public, anon;
grant execute on function public.remove_friend(uuid) to authenticated;
revoke execute on function public.cancel_friend_request(uuid) from public, anon;
grant execute on function public.cancel_friend_request(uuid) to authenticated;
revoke execute on function public.send_campaign_invite(uuid, uuid) from public, anon;
grant execute on function public.send_campaign_invite(uuid, uuid) to authenticated;
revoke execute on function public.respond_campaign_invite(uuid, boolean) from public, anon;
grant execute on function public.respond_campaign_invite(uuid, boolean) to authenticated;
revoke execute on function public.cancel_campaign_invite(uuid) from public, anon;
grant execute on function public.cancel_campaign_invite(uuid) to authenticated;
revoke execute on function public.check_achievements() from public, anon;
grant execute on function public.check_achievements() to authenticated;
revoke execute on function public.get_profile_scorecard(uuid) from public, anon;
grant execute on function public.get_profile_scorecard(uuid) to authenticated;

-- Table reads. The app reads these tables directly (friends list,
-- notifications, achievements), so authenticated needs SELECT, or
-- the reads fail with 42501, the same failure campaign_ratings
-- had. No INSERT/UPDATE/DELETE grants: writes go through the RPCs
-- only, so a direct write is refused.
grant select on public.friend_requests, public.friendships, public.campaign_invites, public.user_achievements to authenticated;
revoke all on public.friend_requests, public.friendships, public.campaign_invites, public.user_achievements from anon;

-- Verification (read-only; run after, stop if it does not match):
--
--   select tablename from pg_tables where schemaname = 'public'
--   and tablename in ('friend_requests','friendships',
--   'campaign_invites','user_achievements');
--   Expect all four rows.
--
--   select proname from pg_proc where proname in
--   ('send_friend_request','respond_friend_request','remove_friend',
--   'cancel_friend_request',
--   'send_campaign_invite','respond_campaign_invite',
--   'cancel_campaign_invite',
--   'check_achievements','get_profile_scorecard',
--   'search_profiles_by_tag');
--   Expect all ten rows.
--
--   select indexname from pg_indexes where schemaname = 'public'
--   and indexname in ('friend_requests_pending_to',
--   'campaign_invites_pending_to','friend_requests_from');
--   Expect all three rows.
--
--   select proacl from pg_proc where proname = 'send_friend_request';
--   Expect execute for authenticated only (postgres is the owner).
