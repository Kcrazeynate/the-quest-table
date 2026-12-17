-- Phase 4 - Parties and campaign switching.
-- Run in the Supabase SQL editor. Run the chunks in order: 1, then 2, then 3.
--
-- A party is a persistent group of players with a DM, and it lives
-- across campaigns. When the DM starts a new campaign for the party,
-- the players are already in: no join codes, no rejoining. The DM
-- sets which campaign is active for the whole party. Each player
-- chooses whether to carry their character over or make a new one;
-- a new character still needs DM approval, the same as always.
-- When the DM switches the active campaign, they must choose to end
-- the old campaign or save its place for later, before the new one
-- starts. The server enforces that choice, so a skipped choice
-- cannot slip through.
--
-- Dependencies: chunks 1 and 2 do NOT depend on Phase 3 chunk 3.
-- They only need campaigns.completed_at (Phase 3 chunk 1, already
-- run). Chunk 3 replaces move_character, so Phase 3 chunk 3 had to
-- run FIRST; Nathan ran it 2026-11-29, so the order is satisfied.
-- If Phase 3 chunk 3 ever runs again after this chunk 3, it
-- overwrites the party tweaks below, so re-run this chunk 3 after.
--
-- Chunk 1: parties tables, campaigns.party_id, helpers, RLS, backfill.
-- Chunk 2: the party RPCs (create, join, start a campaign, switch,
-- leave, kick votes, remove, transfer DM, leave a standalone
-- campaign, mark complete) plus the direct-write guard trigger.
-- Chunk 3: move_character keeps party members in the old campaign.

-- Chunk 1: parties, party members, the party link on campaigns.
begin;

create table if not exists public.parties (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  join_code text,
  is_public boolean not null default false,
  active_campaign_id uuid references public.campaigns(id) on delete set null,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.party_members (
  party_id uuid not null references public.parties(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'player' check (role in ('dm', 'player')),
  joined_at timestamptz not null default now(),
  primary key (party_id, user_id)
);

alter table public.campaigns
  add column if not exists party_id uuid references public.parties(id) on delete set null;

create index if not exists party_members_party_id_idx on public.party_members (party_id);
create index if not exists party_members_user_id_idx on public.party_members (user_id);
create index if not exists campaigns_party_id_idx on public.campaigns (party_id);
create index if not exists parties_active_campaign_id_idx on public.parties (active_campaign_id);

-- Helpers: is the current user a member / the DM of a party.
-- SECURITY DEFINER with an empty search_path and fully qualified
-- names, the same pattern as the campaign helpers, so they cannot
-- be hijacked through a shadowed schema and so the RLS policies
-- below can call them without recursing.
create or replace function public.is_party_member(p_party uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.party_members
    where party_id = p_party and user_id = auth.uid()
  );
$$;

create or replace function public.is_party_dm(p_party uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.party_members
    where party_id = p_party
      and user_id = auth.uid()
      and role = 'dm'
  );
$$;

revoke execute on function public.is_party_member(uuid) from public, anon;
revoke execute on function public.is_party_dm(uuid) from public, anon;
grant execute on function public.is_party_member(uuid) to authenticated;
grant execute on function public.is_party_dm(uuid) to authenticated;

-- Stub: can this user be the DM of a party? Only paying
-- subscribers (or Founders Pass holders) can be DM, but there is no
-- subscription system yet, so this returns true for everyone. It
-- must be wired to the subscription and Founders Pass status once
-- that system is built. The party-size gate lives in
-- transfer_party_dm (chunk 2): a party of two or fewer is the free
-- tier, so anyone can be DM there; above two, this helper decides.
create or replace function public.can_be_dm(p_user uuid)
returns boolean
language sql
security definer
stable
set search_path = ''
as $$
  select true;
$$;

revoke execute on function public.can_be_dm(uuid) from public, anon;
grant execute on function public.can_be_dm(uuid) to authenticated;

-- RLS. Party rows are readable by their members only. Membership
-- rows are readable by the member themself and by fellow party
-- members. All writes go through the RPCs in chunk 2, so there are
-- no insert/update/delete policies for clients here.
grant select on public.parties to authenticated;
grant select on public.party_members to authenticated;

alter table public.parties enable row level security;
alter table public.party_members enable row level security;

drop policy if exists "Party members read" on public.parties;
create policy "Party members read" on public.parties for select
  using (public.is_party_member(id));

drop policy if exists "Party members read" on public.party_members;
create policy "Party members read" on public.party_members for select
  using (user_id = auth.uid() or public.is_party_member(party_id));

-- Backfill: the couples campaign becomes a party with its members
-- carried over. Nathan (owner) becomes the party DM, Angela stays a
-- player. The couples campaign is the party's active campaign.
-- Idempotent: running it twice creates no second party. The DM is
-- picked once (owner first, then first co-DM, then first member),
-- because the one-DM index below allows at most one DM per party.
do $$
declare
  v_party_id uuid;
  v_dm_id uuid;
begin
  select id into v_party_id
  from public.parties
  where active_campaign_id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
  limit 1;
  if v_party_id is null then
    insert into public.parties (name, created_by, active_campaign_id)
    select c.name,
      coalesce(c.owner_id, (select user_id from public.campaign_members where campaign_id = c.id and role = 'owner' limit 1)),
      c.id
    from public.campaigns c
    where c.id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
    returning id into v_party_id;
  end if;
  if v_party_id is not null then
    select user_id into v_dm_id
    from public.campaign_members
    where campaign_id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
      and role = 'owner'
    limit 1;
    if v_dm_id is null then
      select user_id into v_dm_id
      from public.campaign_members
      where campaign_id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
        and role = 'dm'
      limit 1;
    end if;
    if v_dm_id is null then
      select user_id into v_dm_id
      from public.campaign_members
      where campaign_id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
      order by joined_at
      limit 1;
    end if;
    insert into public.party_members (party_id, user_id, role)
    select v_party_id, user_id,
      case when user_id = v_dm_id then 'dm' else 'player' end
    from public.campaign_members
    where campaign_id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
    on conflict (party_id, user_id) do nothing;
    update public.campaigns
    set party_id = v_party_id
    where id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d'
      and party_id is distinct from v_party_id;
  end if;
end $$;

-- One DM per party. A partial unique index: at most one
-- party_members row with role 'dm' per party. Added after the
-- backfill so a campaign with an owner and a co-DM cannot fail it.
create unique index if not exists party_members_one_dm_idx
  on public.party_members (party_id) where role = 'dm';

commit;

-- Chunk 2: the party RPCs.
begin;

-- Create a party. The creator becomes its DM. A blank join code
-- gets one made up, so the DM can share it right away.
create or replace function public.create_party(p_name text, p_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
  v_code text;
begin
  if auth.uid() is null then
    raise exception 'create_party requires a signed-in user.';
  end if;
  if p_name is null or btrim(p_name) = '' then
    raise exception 'Give the party a name.';
  end if;
  v_code := nullif(btrim(coalesce(p_code, '')), '');
  if v_code is null then
    v_code := 'party-' || lower(substr(md5(gen_random_uuid()::text), 1, 6));
  end if;
  insert into public.parties (name, join_code, created_by)
  values (btrim(p_name), v_code, auth.uid())
  returning id into v_id;
  insert into public.party_members (party_id, user_id, role)
  values (v_id, auth.uid(), 'dm');
  return v_id;
end;
$$;

-- Join a party with its join code. A new member is in the party's
-- campaigns too, so they play wherever the party plays. Ended
-- campaigns stay closed.
create or replace function public.join_party(p_party_id uuid, p_code text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
  v_is_public boolean;
  v_code text;
  v_allowed boolean;
begin
  if auth.uid() is null then
    raise exception 'join_party requires a signed-in user.';
  end if;
  select name, is_public, join_code into v_name, v_is_public, v_code
  from public.parties where id = p_party_id;
  if not found then
    raise exception 'Party not found.';
  end if;
  if exists (
    select 1 from public.party_members
    where party_id = p_party_id and user_id = auth.uid()
  ) then
    raise exception 'Already a member of this party.';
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
  insert into public.party_members (party_id, user_id, role)
  values (p_party_id, auth.uid(), 'player')
  on conflict (party_id, user_id) do nothing;
  insert into public.campaign_members (campaign_id, user_id, role)
  select c.id, auth.uid(), 'player'
  from public.campaigns c
  where c.party_id = p_party_id and c.completed_at is null
  on conflict (campaign_id, user_id) do nothing;
  return v_name;
end;
$$;

-- Start a new campaign for a party (DM only). Every party member is
-- added to the new campaign, so nobody rejoins and nobody needs an
-- invite code. When the party has a current campaign still going,
-- p_old_action must say what happens to it ('end' or 'save'); the
-- new campaign does not start until the DM picks one.
create or replace function public.create_party_campaign(p_party_id uuid, p_name text, p_old_action text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_id uuid;
begin
  if auth.uid() is null then
    raise exception 'create_party_campaign requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can start a campaign for the party.';
  end if;
  if p_name is null or btrim(p_name) = '' then
    raise exception 'Give the campaign a name.';
  end if;
  -- Lock the party row first, so two double-clicks from the DM
  -- serialize here instead of creating two campaigns.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  -- Sanctioned campaign-state changes (the guard trigger in this
  -- chunk rejects direct completed_at / party_id writes). Set the
  -- flag for the rest of this call and clear it before returning.
  perform set_config('app.campaign_state_change', '1', true);
  if v_old_campaign is not null then
    select completed_at into v_old_completed
    from public.campaigns where id = v_old_campaign;
    if v_old_completed is null then
      if p_old_action is null or p_old_action not in ('end', 'save') then
        raise exception 'Choose what happens to the current campaign first.';
      end if;
      if p_old_action = 'end' then
        update public.campaigns set completed_at = now() where id = v_old_campaign;
      end if;
    end if;
  end if;
  insert into public.campaigns (name, owner_id, party_id)
  values (btrim(p_name), auth.uid(), p_party_id)
  returning id into v_new_id;
  insert into public.campaign_members (campaign_id, user_id, role)
  select v_new_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$$;

-- Switch the party's active campaign (DM only). When the current
-- active campaign is still going, p_old_action must say what happens
-- to it ('end' or 'save'). An ended campaign cannot be made active
-- again, and a campaign from another party cannot be picked.
create or replace function public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_party uuid;
  v_new_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'set_party_active_campaign requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  select party_id, completed_at into v_new_party, v_new_completed
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_new_party is distinct from p_party_id then
    raise exception 'That campaign is not in this party.';
  end if;
  if v_new_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
  -- Lock the party row first, so two double-clicks from the DM
  -- serialize here instead of racing the active campaign.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  -- Sanctioned campaign-state changes (the guard trigger in this
  -- chunk rejects direct completed_at / party_id writes).
  perform set_config('app.campaign_state_change', '1', true);
  if v_old_campaign is not null and v_old_campaign is distinct from p_campaign_id then
    select completed_at into v_old_completed
    from public.campaigns where id = v_old_campaign;
    if v_old_completed is null then
      if p_old_action is null or p_old_action not in ('end', 'save') then
        raise exception 'Choose what happens to the current campaign first.';
      end if;
      if p_old_action = 'end' then
        update public.campaigns set completed_at = now() where id = v_old_campaign;
      end if;
    end if;
  end if;
  update public.parties set active_campaign_id = p_campaign_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$$;

revoke execute on function public.create_party(text, text) from public, anon;
revoke execute on function public.join_party(uuid, text) from public, anon;
revoke execute on function public.create_party_campaign(uuid, text, text) from public, anon;
revoke execute on function public.set_party_active_campaign(uuid, uuid, text) from public, anon;
grant execute on function public.create_party(text, text) to authenticated;
grant execute on function public.join_party(uuid, text) to authenticated;
grant execute on function public.create_party_campaign(uuid, text, text) to authenticated;
grant execute on function public.set_party_active_campaign(uuid, uuid, text) to authenticated;

-- Votes to kick a player out of a party. A vote is a nudge to the
-- DM, not a kick by itself: players vote, the DM sees the count and
-- decides. The DM cannot be voted on, and a player cannot vote on
-- themself; vote_to_kick below enforces both. RLS lets party
-- members read the votes in their party, and a voter may insert or
-- delete only their own vote.
create table if not exists public.party_kick_votes (
  party_id uuid not null references public.parties(id) on delete cascade,
  target_user_id uuid not null references auth.users(id) on delete cascade,
  voter_user_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (party_id, target_user_id, voter_user_id)
);

create index if not exists party_kick_votes_target_idx
  on public.party_kick_votes (party_id, target_user_id);

grant select, insert, delete on public.party_kick_votes to authenticated;

alter table public.party_kick_votes enable row level security;

drop policy if exists "Party members read kick votes" on public.party_kick_votes;
create policy "Party members read kick votes" on public.party_kick_votes for select
  using (public.is_party_member(party_id));

drop policy if exists "Voter manages own kick vote" on public.party_kick_votes;
create policy "Voter manages own kick vote" on public.party_kick_votes for insert
  with check (voter_user_id = auth.uid() and public.is_party_member(party_id));

drop policy if exists "Voter removes own kick vote" on public.party_kick_votes;
create policy "Voter removes own kick vote" on public.party_kick_votes for delete
  using (voter_user_id = auth.uid());

-- Vote to kick a player (players only; the DM kicks directly).
-- Toggles the caller's vote for that target: insert if absent,
-- delete if present. Returns true when a vote now stands, false
-- when it was withdrawn. The DM cannot be voted on, and a player
-- cannot vote on themself.
create or replace function public.vote_to_kick(p_party_id uuid, p_target_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_target_role text;
begin
  if auth.uid() is null then
    raise exception 'vote_to_kick requires a signed-in user.';
  end if;
  if p_target_user_id = auth.uid() then
    raise exception 'You cannot vote to kick yourself.';
  end if;
  if public.is_party_dm(p_party_id) then
    raise exception 'The DM kicks directly. Voting is for players.';
  end if;
  if not public.is_party_member(p_party_id) then
    raise exception 'You are not a member of this party.';
  end if;
  select role into v_target_role
  from public.party_members
  where party_id = p_party_id and user_id = p_target_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  if v_target_role = 'dm' then
    raise exception 'The DM cannot be voted on.';
  end if;
  if exists (
    select 1 from public.party_kick_votes
    where party_id = p_party_id
      and target_user_id = p_target_user_id
      and voter_user_id = auth.uid()
  ) then
    delete from public.party_kick_votes
    where party_id = p_party_id
      and target_user_id = p_target_user_id
      and voter_user_id = auth.uid();
    return false;
  end if;
  insert into public.party_kick_votes (party_id, target_user_id, voter_user_id)
  values (p_party_id, p_target_user_id, auth.uid());
  return true;
end;
$$;

revoke execute on function public.vote_to_kick(uuid, uuid) from public, anon;
grant execute on function public.vote_to_kick(uuid, uuid) to authenticated;

-- Leave a party (any member). The caller is removed from the party
-- and from every campaign in it, left_at is stamped on their player
-- records, and their characters in those campaigns go to the vault
-- so they are not left in campaigns they can no longer play. The
-- DM cannot leave while other members remain; transfer the DM role
-- first. If the DM is the last member left, leaving disbands the
-- party: its campaigns become standalone and the DM stays in them
-- as owner, with characters untouched.
create or replace function public.leave_party(p_party_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
  v_member_count integer;
begin
  if auth.uid() is null then
    raise exception 'leave_party requires a signed-in user.';
  end if;
  select role into v_role
  from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this party.';
  end if;
  select count(*) into v_member_count
  from public.party_members where party_id = p_party_id;
  if v_role = 'dm' and v_member_count > 1 then
    raise exception 'Transfer the DM role first. The party needs a DM.';
  end if;
  if v_role = 'dm' then
    delete from public.party_members
    where party_id = p_party_id and user_id = auth.uid();
    delete from public.parties where id = p_party_id;
    return true;
  end if;
  -- Characters in this party's campaigns go to the vault. The
  -- sanctioned-move flag lets the character triggers allow the
  -- campaign_id change, same as move_character.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, updated_at = now()
  where user_id = auth.uid()
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = auth.uid()
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  update public.campaign_players set left_at = now()
  where user_id = auth.uid()
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  -- Kick votes involving this player go too: votes against them,
  -- and votes they cast. Both are stale once they are out.
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = auth.uid() or voter_user_id = auth.uid());
  delete from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  return true;
end;
$$;

-- Remove a member from a party (DM only). Same cleanup as leaving:
-- their characters in the party's campaigns go to the vault, their
-- memberships go, left_at is stamped. The DM cannot remove themself
-- this way; transfer the role or leave instead.
create or replace function public.remove_party_member(p_party_id uuid, p_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
begin
  if auth.uid() is null then
    raise exception 'remove_party_member requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can remove a member.';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'Use leave to step out yourself, or transfer the DM role first.';
  end if;
  select role into v_role
  from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, updated_at = now()
  where user_id = p_user_id
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = p_user_id
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  update public.campaign_players set left_at = now()
  where user_id = p_user_id
    and campaign_id in (select id from public.campaigns where party_id = p_party_id);
  -- Kick votes involving this player go too: votes against them,
  -- and votes they cast. Both are stale once they are out.
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = p_user_id or voter_user_id = p_user_id);
  delete from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  return true;
end;
$$;

-- Leave one campaign that is not in a party. There is no existing
-- client leave path for a standalone campaign (only the RLS policy
-- "Remove or leave", which deletes the membership row but would
-- orphan the character), so this RPC does the full cleanup, the
-- same as leave_party does for a party: the character goes to the
-- vault, the membership goes, left_at is stamped. A party campaign
-- is left by leaving the party instead. The last owner cannot
-- leave; the block_last_owner_leave trigger stops that delete.
create or replace function public.leave_campaign(p_campaign_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_party uuid;
  v_role text;
  v_owner_count integer;
begin
  if auth.uid() is null then
    raise exception 'leave_campaign requires a signed-in user.';
  end if;
  select party_id into v_party
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    raise exception 'That campaign is in a party. Leave the party instead.';
  end if;
  select role into v_role
  from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this campaign.';
  end if;
  if v_role = 'owner' then
    select count(*) into v_owner_count
    from public.campaign_members
    where campaign_id = p_campaign_id and role = 'owner';
    if v_owner_count <= 1 then
      raise exception 'You are the only owner. Hand the campaign to someone else first.';
    end if;
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = null, updated_at = now()
  where user_id = auth.uid() and campaign_id = p_campaign_id;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  update public.campaign_players set left_at = now()
  where campaign_id = p_campaign_id and user_id = auth.uid();
  return true;
end;
$$;

-- Hand the DM role to another party member (current DM only). The
-- new DM becomes owner of the party's unfinished campaigns too, so
-- they can run them; the old DM drops to player in the party and in
-- each campaign. Demote first, then promote, so the one-DM index
-- never sees two DMs at once. Finished campaigns keep their old
-- owner; they are done and need no DM.
create or replace function public.transfer_party_dm(p_party_id uuid, p_new_dm_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_count integer;
begin
  if auth.uid() is null then
    raise exception 'transfer_party_dm requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can hand over the DM role.';
  end if;
  if p_new_dm_id = auth.uid() then
    raise exception 'You are already the DM.';
  end if;
  if not exists (
    select 1 from public.party_members
    where party_id = p_party_id and user_id = p_new_dm_id
  ) then
    raise exception 'That player is not in this party.';
  end if;
  -- Being DM is a privilege: only a paying subscriber (or a
  -- Founders Pass holder) can be DM of a party with more than two
  -- people. A party of two or fewer is the free tier, so anyone
  -- can be DM there. can_be_dm is a stub until the subscription
  -- system is built; it returns true for everyone for now.
  select count(*) into v_member_count
  from public.party_members where party_id = p_party_id;
  if v_member_count > 2 and not public.can_be_dm(p_new_dm_id) then
    raise exception 'Only a paying subscriber can be the DM of a party with more than two players.';
  end if;
  -- Votes against the new DM go: the DM cannot be voted on.
  delete from public.party_kick_votes
  where party_id = p_party_id and target_user_id = p_new_dm_id;
  update public.party_members set role = 'player'
  where party_id = p_party_id and user_id = auth.uid();
  update public.party_members set role = 'dm'
  where party_id = p_party_id and user_id = p_new_dm_id;
  update public.campaigns set owner_id = p_new_dm_id
  where party_id = p_party_id and owner_id = auth.uid() and completed_at is null;
  update public.campaign_members set role = 'player'
  where user_id = auth.uid()
    and role = 'owner'
    and campaign_id in (select id from public.campaigns where party_id = p_party_id and completed_at is null);
  update public.campaign_members set role = 'owner'
  where user_id = p_new_dm_id
    and campaign_id in (select id from public.campaigns where party_id = p_party_id and completed_at is null);
  return true;
end;
$$;

-- Mark a campaign complete or reopen it (owner only). This is the
-- client path for the Campaign Settings "Mark campaign complete"
-- button: the guard trigger below blocks direct completed_at writes,
-- so the button calls this instead.
create or replace function public.set_campaign_complete(p_campaign_id uuid, p_complete boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'set_campaign_complete requires a signed-in user.';
  end if;
  if not public.is_campaign_owner(p_campaign_id)
     and not public.is_admin()
     and not exists (
       select 1 from public.campaigns
       where id = p_campaign_id and owner_id = auth.uid()
     ) then
    raise exception 'Only the campaign owner can change this.';
  end if;
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns
  set completed_at = case when p_complete then now() else null end
  where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$$;

-- Guard: completed_at and party_id on campaigns may only change
-- through the party RPCs or set_campaign_complete, never by a direct
-- client update. The "Owner update" policy lets the owner write any
-- column, so this trigger is what enforces the end-or-save choice.
-- Same flag pattern as the character move: only a function in this
-- file can set app.campaign_state_change, PostgREST cannot.
create or replace function public.block_direct_campaign_state_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  -- Server-side connections (service_role, postgres/SQL editor) have
  -- no auth.uid(). They are trusted; the SQL editor is Nathan.
  if auth.uid() is null then
    return new;
  end if;
  if tg_op = 'INSERT' then
    if new.party_id is not null
       and current_setting('app.campaign_state_change', true) is distinct from '1' then
      raise exception 'Campaigns join a party only through the party tools.';
    end if;
    return new;
  end if;
  if old.completed_at is distinct from new.completed_at
     or old.party_id is distinct from new.party_id then
    if current_setting('app.campaign_state_change', true) is distinct from '1' then
      raise exception 'Campaign completion and party assignment change only through the party tools.';
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists campaigns_block_direct_state_change on public.campaigns;
create trigger campaigns_block_direct_state_change
  before insert or update on public.campaigns
  for each row execute function public.block_direct_campaign_state_change();

revoke execute on function public.leave_party(uuid) from public, anon;
revoke execute on function public.remove_party_member(uuid, uuid) from public, anon;
revoke execute on function public.leave_campaign(uuid) from public, anon;
revoke execute on function public.transfer_party_dm(uuid, uuid) from public, anon;
revoke execute on function public.set_campaign_complete(uuid, boolean) from public, anon;
grant execute on function public.leave_party(uuid) to authenticated;
grant execute on function public.remove_party_member(uuid, uuid) to authenticated;
grant execute on function public.leave_campaign(uuid) to authenticated;
grant execute on function public.transfer_party_dm(uuid, uuid) to authenticated;
grant execute on function public.set_campaign_complete(uuid, boolean) to authenticated;

commit;

-- Chunk 3: move_character keeps party members in the old campaign,
-- plus the review fixes: left_at is stamped when a player really
-- leaves a campaign, the target must not be finished, neither
-- campaign may be mid-mission, and the DM may carry a character
-- between two campaigns in the same party. This is the Phase 3
-- version of move_character with those changes; moving your
-- character out of a campaign normally leaves that campaign, but
-- inside a party it does not. The party keeps you in all of its
-- campaigns, so you can play the old one again later and the DM can
-- switch the party back to it.
begin;

create or replace function public.move_character(p_character_id uuid, p_target_campaign_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_old_campaign uuid;
  v_old_party uuid;
  v_target_party uuid;
  v_target_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  select user_id, campaign_id into v_owner, v_old_campaign
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only move your own character.';
  end if;
  if v_old_campaign = p_target_campaign_id then
    raise exception 'Your character is already in that campaign.';
  end if;
  -- The target must exist and not be finished.
  select party_id, completed_at into v_target_party, v_target_completed
  from public.campaigns where id = p_target_campaign_id;
  if not found then
    raise exception 'That campaign does not exist.';
  end if;
  if v_target_completed is not null then
    raise exception 'That campaign is finished.';
  end if;
  -- The DM owns each party campaign, so the plain owner check would
  -- block the DM from carrying a character between the party's own
  -- campaigns. Allow it inside one party; the party keeps the player
  -- in all its campaigns anyway. Moving out of the party to a
  -- campaign outside it stays blocked, as does moving out of a
  -- campaign that is in no party at all.
  if public.is_campaign_owner(v_old_campaign) then
    select party_id into v_old_party from public.campaigns where id = v_old_campaign;
    if v_old_party is null or v_old_party is distinct from v_target_party then
      raise exception 'You own this campaign, so you cannot abandon it. Transfer ownership or delete the campaign first.';
    end if;
  end if;
  if not public.is_campaign_member(p_target_campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  -- Neither campaign may be in the middle of a mission: the target
  -- must be between missions, and the character cannot be pulled out
  -- of the old one mid-mission either.
  if exists (select 1 from public.quests where campaign_id = p_target_campaign_id and status = 'Active') then
    raise exception 'That campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  if exists (select 1 from public.quests where campaign_id = v_old_campaign and status = 'Active') then
    raise exception 'Your current campaign is in the middle of a mission. You can move once they are between missions.';
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_target_campaign_id,
      join_mode = 'pending',
      status = 'pending',
      updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  if not exists (
    select 1 from public.characters
    where user_id = auth.uid()
      and campaign_id = v_old_campaign
      and id <> p_character_id
  ) then
    -- Moving your character out of a campaign normally leaves that
    -- campaign. Inside a party it does not: the party keeps you in
    -- all of its campaigns.
    if not exists (
      select 1 from public.campaigns c
      where c.id = v_old_campaign
        and c.party_id is not null
        and public.is_party_member(c.party_id)
    ) then
      delete from public.campaign_members
      where campaign_id = v_old_campaign and user_id = auth.uid();
      update public.campaign_players set left_at = now()
      where campaign_id = v_old_campaign and user_id = auth.uid();
    end if;
  end if;
end;
$$;

revoke execute on function public.move_character(uuid, uuid) from public, anon;
grant execute on function public.move_character(uuid, uuid) to authenticated;

commit;
