-- Rating write RPCs (v237).
-- Run in the Supabase SQL editor. One file, idempotent.
--
-- The app saves ratings with Supabase .upsert(), which PostgREST turns
-- into INSERT ... ON CONFLICT DO UPDATE SET over every column in the
-- payload, including the id columns. Postgres checks update privilege
-- on each column in SET, so a column-limited grant like
-- update (rating) makes the conflict path (re-rating) fail with 42501,
-- even though the first rating works. starter_ratings already has the
-- column-limited grant, so re-rating a starter fails today; campaign
-- ratings would fail the same way once campaign-ratings-grants.sql
-- runs; story_ratings only works today because it still has the full
-- update grant.
--
-- These three RPCs do the upsert as security definer after calling the
-- matching can_rate_* check, so the app no longer writes the rating
-- tables directly and the column-limited grants are no longer a problem.
-- The board read still uses the table select grant.
-- The rating range (1-5) is enforced both here and by the table check
-- constraint. updated_at is maintained by the existing trigger, and is
-- also set explicitly in the upsert.
--
-- Error codes: '42501' when the caller cannot rate (same code the
-- table denial used, so the app can tell it apart), '22023' for an
-- invalid rating. The explicit auth.uid() null check is defense in
-- depth; execute is already revoked from anon.

create or replace function public.rate_campaign(p_campaign_id uuid, p_rating integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in to rate.';
  end if;
  if p_rating is null or p_rating < 1 or p_rating > 5 then
    raise exception 'Rating must be between 1 and 5' using errcode = '22023';
  end if;
  if not public.can_rate_campaign(p_campaign_id) then
    raise exception 'You cannot rate this campaign' using errcode = '42501';
  end if;
  insert into public.campaign_ratings (campaign_id, user_id, rating)
  values (p_campaign_id, auth.uid(), p_rating)
  on conflict (campaign_id, user_id)
  do update set rating = excluded.rating, updated_at = now();
end;
$$;

revoke execute on function public.rate_campaign(uuid, integer) from public, anon;
grant execute on function public.rate_campaign(uuid, integer) to authenticated;

create or replace function public.rate_starter(p_starter_id text, p_rating integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in to rate.';
  end if;
  if p_rating is null or p_rating < 1 or p_rating > 5 then
    raise exception 'Rating must be between 1 and 5' using errcode = '22023';
  end if;
  if not public.can_rate_starter(p_starter_id) then
    raise exception 'You cannot rate this starter' using errcode = '42501';
  end if;
  insert into public.starter_ratings (starter_id, user_id, rating)
  values (p_starter_id, auth.uid(), p_rating)
  on conflict (starter_id, user_id)
  do update set rating = excluded.rating, updated_at = now();
end;
$$;

revoke execute on function public.rate_starter(text, integer) from public, anon;
grant execute on function public.rate_starter(text, integer) to authenticated;

create or replace function public.rate_story(p_story_id uuid, p_rating integer)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Sign in to rate.';
  end if;
  if p_rating is null or p_rating < 1 or p_rating > 5 then
    raise exception 'Rating must be between 1 and 5' using errcode = '22023';
  end if;
  if not public.can_rate_story(p_story_id) then
    raise exception 'You cannot rate this story' using errcode = '42501';
  end if;
  insert into public.story_ratings (story_id, user_id, rating)
  values (p_story_id, auth.uid(), p_rating)
  on conflict (story_id, user_id)
  do update set rating = excluded.rating, updated_at = now();
end;
$$;

revoke execute on function public.rate_story(uuid, integer) from public, anon;
grant execute on function public.rate_story(uuid, integer) to authenticated;

-- Close the direct write path. Run ONLY after the v237 app deploy, when
-- the app calls the RPCs instead of writing the tables directly; a user
-- on the old cached app version would get a denied write until they
-- reload. Keep select (the board read) and delete (removing a rating).
revoke insert, update on public.campaign_ratings from authenticated;
revoke insert, update on public.starter_ratings from authenticated;
revoke insert, update on public.story_ratings from authenticated;
