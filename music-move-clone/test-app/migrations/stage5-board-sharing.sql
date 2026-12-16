-- Stage 5 — Board sharing (DM tools, design DM-STORY-CREATOR-DESIGN.md,
-- Decision 2). A DM shares a finished story to the Mission Board, and
-- another DM starts a campaign from it.
-- Run this whole file in the Supabase SQL editor (same project,
-- lstaouwvgalwceswnwvi). Run the chunks in order: 1, then 2.
--
-- Run order guard: set_updated_at comes from story-creator.sql, which
-- already ran (2026-11-30). This file must run after it; the
-- story_ratings trigger in chunk 2 reuses that function.
--
-- ADDITIVE ONLY, except for one guard: a trigger in chunk 1 blocks
-- direct writes to the stories shared and shared_at columns, so the
-- flag and its timestamp always come from the share_story function.
-- The app (v199) shares through that function. No behaviour change
-- until the app code that uses these objects deploys, and the app
-- degrades gracefully until this runs: the board shows no shared
-- stories and the Share button says the update is needed instead of
-- crashing.
--
-- Chunk 1: the shared flag on stories, the shared-story read path,
-- the share control (share_story plus the trigger that blocks direct
-- writes to the flag), and the copy used when a campaign starts from
-- a shared story.
-- Chunk 2: ratings for shared stories, played-it-only like campaigns.
--
-- The shared-story read path (list_shared_stories) is a security
-- definer function because the stories table is owner-only: only the
-- DM who created a story can read it, and players never read the
-- table directly. The function returns a player-facing projection
-- only: never dm_background, premise, villain goal/plan/motive,
-- stakes, failure condition, climax, rewards, progression, or
-- secrets, and never the author's account id: attribution is the
-- display name from profiles, falling back to 'Host'. Level range,
-- party size, and starting level are mechanical cover facts and are
-- always shown; every other scalar is shown only when the author
-- marked it player-facing (the blurb, hook, alternative hook, and
-- what the players know default to player-facing). List fields are
-- projected the same way: locations show name, read-aloud text, and
-- map link only; NPCs show name and role only; quests show giver,
-- goal, and reward only. A list item the author marked hidden stays
-- out of the projection entirely. Encounters, secrets, and endings
-- are never shared. The checklist is returned whole because the
-- board's Start review reads it to name missing items; it holds
-- booleans only, no text. Rating averages and counts are computed
-- here, so the board never reads the ratings table. The function is
-- granted to anon as well as authenticated because the board is
-- public content: what it returns is safe for anyone to read.
--
-- The copy (copy_shared_story) is also a function, because the board
-- never holds the full story: the new DM's copy is made by the
-- database, which checks the story is still shared and the caller
-- owns the new campaign. The campaign id is required: a null
-- campaign used to skip the ownership check and hand out a full
-- copy, secrets included. The copy is the new DM's own story
-- (source_story_id points at the original), hidden from the story
-- list like every snapshot, so later edits to the original or
-- unpublishing it never change the running campaign. One campaign
-- holds at most one snapshot copy (partial unique index below).
-- The stories policy's WITH CHECK (a source story must be the
-- caller's own) does not apply here: the function runs as its owner
-- and reads past RLS, the same pattern as create_party_campaign.

-- Chunk 1: shared flag, shared-story read path, share control, copy on start.
begin;

alter table public.stories
  add column if not exists shared boolean not null default false,
  add column if not exists shared_at timestamptz;

create index if not exists stories_shared_at_idx on public.stories (shared_at desc) where shared;

-- One campaign holds at most one snapshot copy of a shared story.
create unique index if not exists stories_one_snapshot_per_campaign_idx on public.stories (campaign_id) where source_story_id is not null;

-- The ratings table lives here, not in chunk 2, because the
-- projection below reads it: a SQL function cannot be created
-- while a table it reads does not exist yet. Its policies and the
-- can_rate_story check stay in chunk 2.
create table if not exists public.story_ratings (
  story_id uuid not null references public.stories(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  rating integer not null check (rating between 1 and 5),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (story_id, user_id)
);

alter table public.story_ratings enable row level security;

-- Reuses the generic set_updated_at from story-creator.sql, which
-- already ran. This file must run after it.
drop trigger if exists story_ratings_updated_at on public.story_ratings;
create trigger story_ratings_updated_at
  before update on public.story_ratings
  for each row execute function public.set_updated_at();

-- Player-facing projection of every story shared on the Mission
-- Board, plus the number of distinct players across all campaigns
-- started from each story (for the Most popular row), plus the
-- rating average and count and the caller's own rating.
create or replace function public.list_shared_stories()
returns table (
  id uuid, author_name text, title text, blurb text,
  level_min int, level_max int, party_size int, start_level int,
  setting text, tone text, length text, hook text, hook_alt text,
  players_know text, structure text, checklist jsonb, fields jsonb,
  players bigint, rating_avg numeric, rating_count bigint, my_rating int,
  shared_at timestamptz, created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    s.id, coalesce(nullif(pr.display_name, ''), 'Host'), s.title,
    case when coalesce(s.visibility ->> 'blurb', 'player') = 'player' then s.blurb end,
    s.level_min, s.level_max, s.party_size, s.start_level,
    case when s.visibility ->> 'setting' = 'player' then s.setting end,
    case when s.visibility ->> 'tone' = 'player' then s.tone end,
    case when s.visibility ->> 'length' = 'player' then s.length end,
    case when coalesce(s.visibility ->> 'hook', 'player') = 'player' then s.hook end,
    case when coalesce(s.visibility ->> 'hook_alt', 'player') = 'player' then s.hook_alt end,
    case when coalesce(s.visibility ->> 'players_know', 'player') = 'player' then s.players_know end,
    case when s.visibility ->> 'structure' = 'player' then s.structure end,
    coalesce(s.checklist, '{}'::jsonb),
    jsonb_build_object(
      'locations', case when jsonb_typeof(s.fields -> 'locations') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'name', v ->> 'name',
          'readaloud', v ->> 'readaloud',
          'map_id', v ->> 'map_id',
          'map_section', v ->> 'map_section'
        ))
        from jsonb_array_elements(s.fields -> 'locations') as loc(v)
        where coalesce((v ->> 'hidden')::boolean, false) = false
      ), '[]'::jsonb) else '[]'::jsonb end,
      'npcs', case when jsonb_typeof(s.fields -> 'npcs') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'name', v ->> 'name',
          'role', v ->> 'role'
        ))
        from jsonb_array_elements(s.fields -> 'npcs') as npc(v)
        where coalesce((v ->> 'hidden')::boolean, false) = false
      ), '[]'::jsonb) else '[]'::jsonb end,
      'quests', case when jsonb_typeof(s.fields -> 'quests') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'giver', v ->> 'giver',
          'goal', v ->> 'goal',
          'reward', v ->> 'reward'
        ))
        from jsonb_array_elements(s.fields -> 'quests') as q(v)
        where coalesce((v ->> 'hidden')::boolean, false) = false
      ), '[]'::jsonb) else '[]'::jsonb end
    ),
    (
      select count(distinct p.user_id)
      from public.campaign_players p
      where p.campaign_id in (
        select snap.campaign_id from public.stories snap
        where snap.source_story_id = s.id and snap.campaign_id is not null
      )
    ),
    (select avg(r.rating) from public.story_ratings r where r.story_id = s.id),
    (select count(*) from public.story_ratings r where r.story_id = s.id),
    (select r.rating from public.story_ratings r where r.story_id = s.id and r.user_id = auth.uid()),
    s.shared_at, s.created_at
  from public.stories s
  left join public.profiles pr on pr.user_id = s.owner_id
  where s.shared = true
  order by s.shared_at desc nulls last, s.created_at desc;
$$;

revoke execute on function public.list_shared_stories() from public;
grant execute on function public.list_shared_stories() to anon, authenticated;

-- Share or unshare a story. This is the only way to change the
-- shared flag: the trigger below blocks direct writes to shared
-- and shared_at, so the flag and its timestamp always come from
-- here. Sharing needs a finished story (status Ready to run) whose
-- adventure checklist has been reviewed: every one of the six keys
-- must be present. The checklist is never a hard gate on the ticks
-- themselves (Decision 4): a key may be true or false, it must
-- only be there. Unsharing needs nothing but ownership.
create or replace function public.share_story(p_id uuid, p_shared boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_status text;
  v_checklist jsonb;
  v_keys text[] := array['three_leads', 'twists', 'real_choice', 'win_and_lose', 'npcs_want_and_lie', 'consequence'];
  v_key text;
begin
  select owner_id, status, checklist into v_owner, v_status, v_checklist
  from public.stories where id = p_id;
  if v_owner is null then
    raise exception 'Story not found.';
  end if;
  if v_owner <> auth.uid() then
    raise exception 'You can only share your own story.';
  end if;
  if p_shared then
    if v_status <> 'ready' then
      raise exception 'Mark the story Ready to run before sharing it.';
    end if;
    foreach v_key in array v_keys loop
      if not (coalesce(v_checklist, '{}'::jsonb) ? v_key) then
        raise exception 'Review the adventure checklist before sharing it.';
      end if;
    end loop;
    perform set_config('app.share_story_bypass', '1', true);
    update public.stories set shared = true, shared_at = now() where id = p_id;
  else
    perform set_config('app.share_story_bypass', '1', true);
    update public.stories set shared = false, shared_at = null where id = p_id;
  end if;
end;
$$;

revoke execute on function public.share_story(uuid, boolean) from public, anon;
grant execute on function public.share_story(uuid, boolean) to authenticated;

-- Blocks direct writes to the share columns. The Share button is
-- the only way to share or unshare: share_story sets a
-- transaction-local flag (app.share_story_bypass) before it writes,
-- and this trigger lets that one write through. The flag is local
-- to the transaction, so it resets when the call commits and cannot
-- leak into another request. A normal story save never touches
-- these columns, so it never fires there; and a write that leaves
-- the values unchanged is let through, so an app update that
-- happens to carry the same values cannot break saving.
create or replace function public.block_direct_share_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (new.shared is distinct from old.shared)
     or (new.shared_at is distinct from old.shared_at) then
    if current_setting('app.share_story_bypass', true) = '1' then
      return new;
    end if;
    raise exception 'Use the Share button in the Story Creator to share or unshare a story.';
  end if;
  return new;
end;
$$;

drop trigger if exists stories_block_direct_share on public.stories;
create trigger stories_block_direct_share
  before update of shared, shared_at on public.stories
  for each row execute function public.block_direct_share_change();

-- Copy a shared story for a campaign started from the board. The
-- caller must own the campaign, and the campaign id is required:
-- a null campaign used to skip the ownership check and hand a full
-- copy, secrets included, to any signed-in user. The story must
-- still be shared at the moment of the call: unpublishing between
-- loading the board and tapping Start makes this fail with a plain
-- error instead of copying a story the author took down. Returns
-- the new story id.
create or replace function public.copy_shared_story(p_shared_story_id uuid, p_campaign_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_new_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in to start a campaign from a shared story.';
  end if;
  if p_campaign_id is null or not public.is_campaign_owner(p_campaign_id) then
    raise exception 'You can only start a campaign you own.';
  end if;
  insert into public.stories (
    owner_id, source_story_id, campaign_id,
    title, premise, blurb, level_min, level_max, party_size, start_level,
    setting, tone, length, hook, hook_alt, players_know, dm_background,
    villain_name, villain_goal, villain_plan, villain_motive,
    stakes, failure_condition, climax, rewards, progression, structure, status,
    fields, visibility, checklist
  )
  select
    auth.uid(), s.id, p_campaign_id,
    s.title, s.premise, s.blurb, s.level_min, s.level_max, s.party_size, s.start_level,
    s.setting, s.tone, s.length, s.hook, s.hook_alt, s.players_know, s.dm_background,
    s.villain_name, s.villain_goal, s.villain_plan, s.villain_motive,
    s.stakes, s.failure_condition, s.climax, s.rewards, s.progression, s.structure, s.status,
    s.fields, s.visibility, s.checklist
  from public.stories s
  where s.id = p_shared_story_id and s.shared = true
  returning id into v_new_id;
  if v_new_id is null then
    raise exception 'This story is no longer shared on the Mission Board.';
  end if;
  return v_new_id;
end;
$$;

revoke execute on function public.copy_shared_story(uuid, uuid) from public, anon;
grant execute on function public.copy_shared_story(uuid, uuid) to authenticated;

commit;

-- Chunk 2: played-it-only ratings for shared stories. The table
-- itself was created in chunk 1, because the projection reads it.
-- Mirrors campaign_ratings (Phase 3): 1 to 5 stars, one rating per
-- player per story, and can_rate_story mirrors can_rate_campaign:
-- the caller played in a campaign started from this story, is not
-- its author, is not the DM of that campaign, and that campaign is
-- complete, or the caller left it, or all of its quests are Done.
begin;

create or replace function public.can_rate_story(p_story_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and exists (select 1 from public.stories s where s.id = p_story_id)
    and not exists (
      select 1 from public.stories s
      where s.id = p_story_id and s.owner_id = auth.uid()
    )
    and exists (
      select 1
      from public.stories snap
      join public.campaigns c on c.id = snap.campaign_id
      join public.campaign_players p on p.campaign_id = c.id and p.user_id = auth.uid()
      where snap.source_story_id = p_story_id
        and snap.campaign_id is not null
        and not public.is_campaign_dm(snap.campaign_id)
        and (
          c.completed_at is not null
          or p.left_at is not null
          or (
            exists (select 1 from public.quests q where q.campaign_id = c.id)
            and not exists (
              select 1 from public.quests q
              where q.campaign_id = c.id and q.status <> 'Done'
            )
          )
        )
    );
$$;

revoke execute on function public.can_rate_story(uuid) from public, anon;
grant execute on function public.can_rate_story(uuid) to authenticated;

-- Ratings are read through the board projection (averages, counts,
-- and the caller's own rating), never by reading this table. A
-- caller may read only their own rows here.
drop policy if exists "Story ratings read" on public.story_ratings;
create policy "Story ratings read" on public.story_ratings for select
  using (user_id = auth.uid());

drop policy if exists "Own story rating write" on public.story_ratings;
create policy "Own story rating insert" on public.story_ratings for insert
  with check (
    user_id = auth.uid()
    and public.can_rate_story(story_id)
  );
drop policy if exists "Own story rating update" on public.story_ratings;
create policy "Own story rating update" on public.story_ratings for update
  using (
    user_id = auth.uid()
    and public.can_rate_story(story_id)
  )
  with check (
    user_id = auth.uid()
    and public.can_rate_story(story_id)
  );
drop policy if exists "Own story rating delete" on public.story_ratings;
create policy "Own story rating delete" on public.story_ratings for delete
  using (user_id = auth.uid());

grant select, insert, update, delete on public.story_ratings to authenticated;

commit;

-- Sanity checks (run after both chunks):
-- select count(*) from public.stories where shared = true;
-- select * from public.list_shared_stories();
