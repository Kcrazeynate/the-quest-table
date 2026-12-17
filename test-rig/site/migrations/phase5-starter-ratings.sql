-- Phase 5, step 2 — Starter start + ratings.
-- Run in the Supabase SQL editor. One file, idempotent where it can be.
-- Run the split files phase5-starter-ratings-chunk1.sql through
-- chunk4.sql, in order; this combined file is the reference copy.
--
-- Chunk 1: the starters catalog, campaigns.starter_id, the
-- starter_ratings table, and the rating check. The check mirrors
-- can_rate_campaign (phase 3): the caller played in a campaign
-- started from this starter, and any of these is true: the DM marked
-- that campaign complete, all of its quests are Done, or the caller
-- left after playing in it. One rating per player per starter.
-- Unlike the campaign rule, the check does NOT exclude the campaign
-- owner (Nathan, 2026-12-01): the starter's DM did not write it,
-- they are just hosting it while the AI DMs, so they rate like any
-- player. The DM gets a campaign_players row like everyone else: the
-- phase 3 sync trigger inserts one for every campaign_members row,
-- and create_party_campaign adds the DM as the campaign owner.
-- Verified live 2026-12-01: the couples campaign has player rows for
-- both Nathan (owner) and Angela, both with left_at null.
-- Chunk 2: backfill. The couples campaign played Frozen Sick, so it
-- gets starter_id 'frozen-sick'. The update only touches a row whose
-- starter_id is still null, so a rerun preserves a later correction.
-- Chunk 3: create_party_campaign takes an optional starter id and an
-- optional expected-active id. The starter id is validated against
-- the catalog and recorded at creation, so a campaign's source is
-- server-owned from the start (Nathan, 2026-12-01: that attribution
-- is what later lets plays and ratings count toward a creator, for
-- tipping or charging). The expected-active id rejects a stale second
-- start: two requests that both saw campaign A serialize on the party
-- lock, but without it the second would end the first's new campaign
-- B and create C. Old 3-arg calls keep working: both new params have
-- defaults, and a missing expected-active id simply skips the stale
-- check during the transition. The DM check is fail-closed
-- (IS NOT TRUE) and runs after the party lock is held. The guard
-- trigger is extended so starter_id cannot change by ordinary edit.
-- Chunk 4: transfer_party_dm takes the same party lock, so a DM
-- handover serializes with starts instead of racing them.
--
-- Notes:
-- - starter_id is plain text, validated against the starters catalog
--   at creation, not a hardcoded list in the function. New starters
--   are added to the catalog; the app only ever writes ids from
--   STARTER_CAMPAIGNS.
-- - Table grants are explicit. RLS policies decide which rows a user
--   may access; they do not grant table access. (Phase 3 never
--   granted campaign_ratings, and a live anon read returns 42501
--   permission denied, so campaign ratings may be silently failing
--   today. That is a separate one-line fix, not done here.)
-- - Rating edits are limited to the score: UPDATE (rating) only, so
--   a user cannot move a rating to another starter or alter its
--   creation timestamp. The trigger still maintains updated_at.
-- - The board reads starter_ratings the same way it reads
--   campaign_ratings (select starter_id, user_id, rating, aggregate
--   in the app), so every signed-in user sees individual user ids and
--   scores, as with campaign ratings. No rating-aggregate function
--   is needed here.
-- - The all-quests-done check uses IS DISTINCT FROM 'Done', so a
--   null status counts as unfinished. quests.status is NOT NULL
--   today, so this is robustness, not a live fix. can_rate_campaign
--   uses <> in the same spot; aligning it is a one-line follow-up.
-- - Eligibility is recalculated on insert and update, as with
--   campaign ratings. If a campaign is reopened or its qualifying
--   play history disappears, an existing rating can still be deleted
--   but may no longer be editable. That matches the campaign rule.
-- - left_at is stamped on any membership removal (join-then-leave
--   counts), as with the campaign rule. If "actually played" should
--   mean more than that, it is a change to both rating types.

-- Chunk 1: starters catalog, starter column, ratings table, rating check.
begin;

-- 1. The starter catalog: the server-owned list of starter ids.
-- The RPC validates against this, so attribution never depends on
-- client-supplied text. Public reference data, readable by everyone,
-- writable only from the server side (no write policies).
create table if not exists public.starters (
  id text primary key,
  title text not null,
  created_at timestamptz not null default now()
);

alter table public.starters enable row level security;

drop policy if exists "Starters read" on public.starters;
create policy "Starters read" on public.starters for select using (true);

grant select on public.starters to anon, authenticated;

insert into public.starters (id, title) values
  ('frozen-sick', 'Frozen Sick'),
  ('potent-brew', 'A Most Potent Brew'),
  ('icespire-peak', 'Dragon of Icespire Peak'),
  ('lost-mine-phandelver', 'Lost Mine of Phandelver'),
  ('dragons-stormwreck-isle', 'Intro to Stormwreck Isle'),
  ('delian-tomb', 'The Delian Tomb'),
  ('peril-pinebrook', 'Peril in Pinebrook'),
  ('moon-graymoor', 'Moon over Graymoor'),
  ('borderlands-dagger-danger', 'Borderlands Quest: Dagger Danger'),
  ('wolves-welton', 'The Wolves of Welton'),
  ('death-house', 'Death House'),
  ('wild-sheep-chase', 'A Wild Sheep Chase'),
  ('prisoner-13', 'Prisoner 13')
on conflict (id) do nothing;

-- 2. Which starter a campaign was started from, if any.
alter table public.campaigns
  add column if not exists starter_id text;

-- 3. Ratings, one per player per starter.
create table if not exists public.starter_ratings (
  starter_id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  rating integer not null check (rating between 1 and 5),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (starter_id, user_id)
);

alter table public.starter_ratings enable row level security;

-- Auto-update updated_at on rating changes.
create or replace function public.set_starter_rating_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists starter_ratings_updated_at on public.starter_ratings;
create trigger starter_ratings_updated_at
  before update on public.starter_ratings
  for each row execute function public.set_starter_rating_updated_at();

-- Who may rate a starter: the caller played in a campaign started
-- from it, and any of these is true: the DM marked it complete, all
-- of its quests are Done, or the caller left after playing in it.
-- The campaign owner is NOT excluded here, unlike can_rate_campaign:
-- the starter's DM did not write the starter, they are just hosting
-- it while the AI DMs, so they rate like any player (Nathan,
-- 2026-12-01). This is the campaign rule otherwise, so the app and
-- the policy enforce the same thing.
create or replace function public.can_rate_starter(p_starter_id text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and p_starter_id is not null
    and exists (
      select 1
      from public.campaign_players p
      join public.campaigns c on c.id = p.campaign_id
      where c.starter_id = p_starter_id
        and p.user_id = auth.uid()
        and (
          c.completed_at is not null
          or p.left_at is not null
          or (
            exists (select 1 from public.quests q where q.campaign_id = c.id)
            and not exists (
              select 1 from public.quests q
              where q.campaign_id = c.id and q.status is distinct from 'Done'
            )
          )
        )
    );
$$;

revoke execute on function public.can_rate_starter(text) from public, anon;
grant execute on function public.can_rate_starter(text) to authenticated;

drop policy if exists "Ratings read" on public.starter_ratings;
create policy "Ratings read" on public.starter_ratings for select
  using (auth.uid() is not null);

drop policy if exists "Own rating write" on public.starter_ratings;
create policy "Own rating write" on public.starter_ratings for insert
  with check (
    user_id = auth.uid()
    and public.can_rate_starter(starter_id)
  );
drop policy if exists "Own rating update" on public.starter_ratings;
create policy "Own rating update" on public.starter_ratings for update
  using (
    user_id = auth.uid()
    and public.can_rate_starter(starter_id)
  )
  with check (
    user_id = auth.uid()
    and public.can_rate_starter(starter_id)
  );
drop policy if exists "Own rating delete" on public.starter_ratings;
create policy "Own rating delete" on public.starter_ratings for delete
  using (user_id = auth.uid());

-- Explicit table grants. Policies alone do not grant access.
grant select, insert, delete on public.starter_ratings to authenticated;
grant update (rating) on public.starter_ratings to authenticated;

commit;

-- Chunk 2: backfill the couples campaign to Frozen Sick.
-- Only touches a row whose starter_id is still null, so a rerun
-- preserves a later correction. RETURNING shows exactly what changed.
begin;

update public.campaigns set starter_id = 'frozen-sick'
where id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d' and starter_id is null
returning id, name, starter_id;

commit;

-- If chunk 2 returns no row, run this to tell "already backfilled"
-- apart from "missing or assigned to another starter":
-- select id, name, starter_id from public.campaigns
-- where id = 'a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d';
-- starter_id 'frozen-sick' means already backfilled; another value
-- means it was assigned elsewhere, leave it; null or no row means
-- the campaign is missing, investigate before continuing.

-- Chunk 3: create_party_campaign with an optional starter id and an
-- optional expected-active id. The old 3-arg version is dropped; the
-- new params have defaults, so existing 3-arg calls keep working.
-- The guard trigger is extended so starter_id cannot change by
-- ordinary edit after creation.
begin;

drop function if exists public.create_party_campaign(uuid, text, text);

create or replace function public.create_party_campaign(p_party_id uuid, p_name text, p_old_action text, p_starter_id text default null, p_expected_active_id uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_id uuid;
  v_starter_id text;
begin
  if auth.uid() is null then
    raise exception 'create_party_campaign requires a signed-in user.';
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
  -- Authorization after the lock, fail closed: a NULL result cannot
  -- pass, and the check sees the locked state, not a pre-lock one.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can start a campaign for the party.';
  end if;
  -- Stale-start check: reject a request whose view of the active
  -- campaign no longer matches the locked row. Only enforced when
  -- the caller passed what it saw; old clients that omit it get no
  -- protection during the transition.
  if p_expected_active_id is not null and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
  end if;
  -- Starter attribution is server-owned: the id must be in the
  -- catalog. A valid id proves selection, not actual play; play is
  -- what can_rate_starter checks.
  v_starter_id := nullif(btrim(coalesce(p_starter_id, '')), '');
  if v_starter_id is not null and not exists (select 1 from public.starters where id = v_starter_id) then
    raise exception 'Unknown starter.';
  end if;
  -- Sanctioned campaign-state changes (the guard trigger in phase 4
  -- rejects direct completed_at / party_id writes). Set the flag for
  -- the rest of this call and clear it before returning.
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
  insert into public.campaigns (name, owner_id, party_id, starter_id)
  values (btrim(p_name), auth.uid(), p_party_id, v_starter_id)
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

revoke execute on function public.create_party_campaign(uuid, text, text, text, uuid) from public, anon;
grant execute on function public.create_party_campaign(uuid, text, text, text, uuid) to authenticated;

-- Guard: completed_at, party_id, and starter_id on campaigns may
-- only change through the party RPCs or set_campaign_complete, never
-- by a direct client update. The "Owner update" policy lets the owner
-- write any column, so this trigger is what enforces the end-or-save
-- choice and protects starter attribution. Same flag pattern as the
-- character move: only a function can set app.campaign_state_change,
-- PostgREST cannot. Replacing the function is enough; the trigger
-- calls it by name.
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
     or old.party_id is distinct from new.party_id
     or old.starter_id is distinct from new.starter_id then
    if current_setting('app.campaign_state_change', true) is distinct from '1' then
      raise exception 'Campaign completion, party assignment, and starter attribution change only through the party tools.';
    end if;
  end if;
  return new;
end;
$$;

commit;

-- Chunk 4: transfer_party_dm takes the same party lock, so a DM
-- handover serializes with starts instead of racing them. The
-- signature is unchanged, so existing grants persist.
begin;

create or replace function public.transfer_party_dm(p_party_id uuid, p_new_dm_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_count integer;
  v_party uuid;
begin
  if auth.uid() is null then
    raise exception 'transfer_party_dm requires a signed-in user.';
  end if;
  -- Lock the party row first, the same lock create_party_campaign
  -- takes, so a handover and a start serialize instead of racing.
  select id into v_party from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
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

commit;

-- Verify (run after chunk 4):
-- select id, name, starter_id from public.campaigns where starter_id is not null;
-- Expected: one row, the couples campaign, starter_id 'frozen-sick'.
-- select * from public.starter_ratings; -- Expected: no rows yet.
-- select count(*) from public.starters; -- Expected: 13.
-- select proname, pg_get_function_arguments(oid) from pg_proc where proname = 'create_party_campaign';
-- Expected: one row, (p_party_id uuid, p_name text, p_old_action text, p_starter_id text DEFAULT NULL, p_expected_active_id uuid DEFAULT NULL).
--
-- App checks after the build (through Supabase, not just the SQL
-- editor): the existing 3-arg create_party_campaign call and the new
-- 5-arg call; a hosting DM and a regular player on a qualifying
-- campaign can both rate; a player who has not qualified cannot; a
-- second rating for the same starter updates the first instead of
-- adding one; editing someone else's rating fails; two overlapping
-- starts from the same party state create only one campaign.
