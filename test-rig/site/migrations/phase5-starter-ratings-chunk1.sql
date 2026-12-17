-- Phase 5, step 2 — chunk 1 of 4. Run first.
-- Starters catalog, campaigns.starter_id, starter_ratings table,
-- rating check, policies, and explicit table grants.
-- Expected: Success. No rows returned.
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
