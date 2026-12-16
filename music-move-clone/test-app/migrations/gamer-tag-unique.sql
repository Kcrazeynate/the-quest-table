-- Gamer tag uniqueness (v185, fix-batch item 12).
-- A gamer tag must be unique across accounts, case-insensitive,
-- ignoring leading and trailing spaces: QuestMage and " QuestMage "
-- count as the same tag (Nathan's call, 2026-11-30).
-- Run chunk 1, report the result, then run chunk 2.
--
-- Chunk 1: is_gamer_tag_taken(p_display_name text) returns true when
-- another account already uses that tag (case-insensitive, spaces
-- ignored, ignoring the caller's own row so saving your own tag
-- passes). SECURITY DEFINER so it can read profiles. Granted to anon
-- (the sign-up check runs before sign-in) and authenticated.
-- Chunk 2: unique index on lower(btrim(display_name)), the backstop
-- that stops two accounts ever holding the same tag. Partial index
-- (where btrim(display_name) <> ''), so blank names never collide:
-- NULLs are distinct, but '' and whitespace-only both become '' and
-- would collide. REVISED 2026-12-03 per the Perplexity verdict.
-- Verified 2026-12-03: live table holds only Djmom, Kcrazeynate,
-- Rick, all distinct and non-blank, so no existing duplicates
-- block it.

-- Chunk 1
begin;
create or replace function public.is_gamer_tag_taken(p_display_name text)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where display_name is not null
      and lower(btrim(display_name)) = lower(btrim(p_display_name))
      and (auth.uid() is null or user_id <> auth.uid())
  );
$$;
revoke execute on function public.is_gamer_tag_taken(text) from public;
grant execute on function public.is_gamer_tag_taken(text) to anon, authenticated;
commit;

-- Chunk 2
begin;
create unique index if not exists profiles_display_name_unique
  on public.profiles (lower(btrim(display_name)))
  where btrim(display_name) <> '';
commit;

-- Duplicate check (run before chunk 2; must return zero rows):
-- select lower(btrim(display_name)) as n, count(*), array_agg(user_id)
-- from public.profiles
-- where btrim(display_name) <> ''
-- group by 1 having count(*) > 1;
