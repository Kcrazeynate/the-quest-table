-- Story images (DM tools, fix-batch #19 and #29). Two Supabase
-- Storage buckets hold the images a DM uploads for a story.
-- story-images is public: it holds ONLY the cover photo and NPC
-- portraits, the images the public Mission Board shows.
-- story-images-private is private: it holds enemy images and
-- unshared maps, which never leave the author's account. Private
-- images are viewed through signed URLs the app generates at
-- render time.
-- Run this whole file in the Supabase SQL editor (same project,
-- lstaouwvgalwceswnwvi). Run the chunks in order: 1, then 2. Run
-- it after migrations/stage5-board-sharing.sql: chunk 2 drops and
-- recreates list_shared_stories, which that file created.
--
-- Chunk 1: the buckets and their storage policies.
-- Chunk 2: the board projection learns the cover photo and NPC
-- portraits (the projection is dropped first, because its return
-- type changes and CREATE OR REPLACE cannot change a return type).
--
-- The cover photo lives in the story's fields jsonb
-- (fields ->> 'cover_image'), not a column, so saving a story
-- never breaks before this runs: there is no column to be missing.
-- NPC portraits and enemy images live on their list rows
-- (portrait on an NPC, image on an encounter), also in fields.
-- The app stores the object PATH in fields, never a full URL:
-- <account id>/<kind>/<random uuid>.<ext>. The board projection
-- builds the public URL from a validated path, so an author
-- cannot point the board at an external URL or at another DM's
-- image: the path must be the story owner's own folder, the
-- cover or portrait kind, a random UUID filename, and an allowed
-- extension. The board projection returns the cover and the
-- portrait only for items that are not hidden from the board,
-- and hidden is fail-closed: an item shows only when hidden is
-- explicitly false or missing, so an odd value hides the item
-- instead of publishing it. Encounters are never shared, so
-- enemy images never leave the author's account.
--
-- There is no public select policy on storage.objects: a public
-- bucket serves files by URL without one, and a select policy
-- open to everyone would let anyone enumerate every object
-- through the Storage list API. Chunk 1 does add one owner-only
-- select policy on the public bucket (authenticated, the
-- caller's own folder): the Storage API's remove() also checks
-- that the caller can see the object, so without it a DM could
-- not delete their own cover or portrait. Scoped to the owner's
-- own folder it cannot expose anything to anyone else. Chunk 1
-- also drops the old "Story images public read" policy from the
-- first version of this file, in case that version ever ran.
-- Uploads go into a folder named with the DM's own account id,
-- so one DM cannot overwrite another DM's images, and the
-- policies check the kind folder too: only cover and portrait
-- kinds in the public bucket, only enemy and map kinds in the
-- private one.

-- Chunk 1: the buckets and their storage policies.
begin;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('story-images', 'story-images', true, 5242880, array['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('story-images-private', 'story-images-private', false, 5242880, array['image/jpeg', 'image/png', 'image/webp', 'image/gif'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

-- The old public listing policy from the first version of this
-- file is dropped here, in case that version ever ran: without
-- the drop it would keep letting anyone enumerate the public
-- bucket even though this version never creates it.
drop policy if exists "Story images public read" on storage.objects;

-- Only a signed-in DM may upload, and only into a folder named
-- with their own account id, and only the kinds that belong in
-- that bucket: covers and portraits in the public bucket, enemy
-- images and maps in the private one. A client bug cannot put
-- an enemy image where the board can see it.
drop policy if exists "Story images own upload" on storage.objects;
create policy "Story images own upload" on storage.objects
  for insert to authenticated
  with check (
    (bucket_id = 'story-images' and array_length(storage.foldername(name), 1) = 2 and (storage.foldername(name))[1] = auth.uid()::text and (storage.foldername(name))[2] in ('cover', 'portrait'))
    or (bucket_id = 'story-images-private' and array_length(storage.foldername(name), 1) = 2 and (storage.foldername(name))[1] = auth.uid()::text and (storage.foldername(name))[2] in ('enemy', 'map'))
  );

-- There is no update policy: the app only uploads new objects
-- (upsert is false), it never updates one, so nothing can move
-- an object between buckets or rename it in place. The old
-- policy is dropped here, in case it exists.
drop policy if exists "Story images own update" on storage.objects;

drop policy if exists "Story images own delete" on storage.objects;
create policy "Story images own delete" on storage.objects
  for delete to authenticated
  using (bucket_id in ('story-images', 'story-images-private') and (storage.foldername(name))[1] = auth.uid()::text);

-- Private images are read only by their owner, through signed
-- URLs the app generates at render time. The public bucket has
-- one owner-only select policy just below (authenticated, the
-- caller's own folder) so a DM can delete their own cover or
-- portrait; it is not open to everyone, so it cannot be used to
-- list the bucket.
drop policy if exists "Story private images own read" on storage.objects;
create policy "Story private images own read" on storage.objects
  for select to authenticated
  using (bucket_id = 'story-images-private' and (storage.foldername(name))[1] = auth.uid()::text and (storage.foldername(name))[2] in ('enemy', 'map'));

-- A DM can read (and therefore delete) only their own public
-- images. The Storage API's remove() checks visibility, so
-- without this a DM could not delete their own cover or
-- portrait. Scoped to the caller's own folder, it cannot be
-- used to list or read anyone else's images.
drop policy if exists "Story public images own read" on storage.objects;
create policy "Story public images own read" on storage.objects
  for select to authenticated
  using (bucket_id = 'story-images' and (storage.foldername(name))[1] = auth.uid()::text);

commit;

-- Chunk 2: the board projection learns the cover photo and NPC
-- portraits. The cover is player-facing by design: it is the
-- picture on the story's board card. An NPC portrait is shared
-- only when that NPC is not hidden from the board (hidden NPCs
-- stay out of the projection entirely, as before).
-- The function is dropped first because its return type changes.
begin;

-- One strict allowlist for story image paths, used by the cover
-- and the NPC portrait so the two cannot drift apart. A path is
-- valid only when it is the story owner's own folder, the cover
-- or portrait kind, a random UUID filename, and one of the four
-- allowed image extensions. Anything else returns null, so a bad
-- value never points a visitor's browser at an external address
-- or at another DM's image.
create or replace function public.story_image_public_url(p_owner uuid, p_path text)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when p_path ~ ('^' || p_owner::text || '/(cover|portrait)/[0-9a-f-]{36}\.(jpe?g|png|webp|gif)$')
    then 'https://lstaouwvgalwceswnwvi.supabase.co/storage/v1/object/public/story-images/' || p_path
  end
$$;

-- The helper is only called by the security definer projection
-- (which runs as the owner) and by signed-in app code, so it
-- does not need to be callable by anyone: revoke it from public
-- and grant it only to signed-in users.
revoke execute on function public.story_image_public_url(uuid, text) from public;
grant execute on function public.story_image_public_url(uuid, text) to authenticated;

drop function if exists public.list_shared_stories();

create function public.list_shared_stories()
returns table (
  id uuid, author_name text, title text, blurb text,
  level_min int, level_max int, party_size int, start_level int,
  setting text, tone text, length text, hook text, hook_alt text,
  players_know text, structure text, cover_image text, checklist jsonb, fields jsonb,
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
    -- The stored cover is an object path, never a URL. The
    -- helper builds the public URL only for a path the story
    -- owner actually owns; anything else returns null.
    public.story_image_public_url(s.owner_id, s.fields ->> 'cover_image'),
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
        where jsonb_typeof(v) = 'object' and coalesce(lower(v ->> 'hidden'), 'false') = 'false'
      ), '[]'::jsonb) else '[]'::jsonb end,
      'npcs', case when jsonb_typeof(s.fields -> 'npcs') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'name', v ->> 'name',
          'role', v ->> 'role',
          -- The portrait is validated the same way as the cover,
          -- through the same helper, so the two cannot drift.
          'portrait', public.story_image_public_url(s.owner_id, v ->> 'portrait')
        ))
        from jsonb_array_elements(s.fields -> 'npcs') as npc(v)
        where jsonb_typeof(v) = 'object' and coalesce(lower(v ->> 'hidden'), 'false') = 'false'
      ), '[]'::jsonb) else '[]'::jsonb end,
      'quests', case when jsonb_typeof(s.fields -> 'quests') = 'array' then coalesce((
        select jsonb_agg(jsonb_build_object(
          'giver', v ->> 'giver',
          'goal', v ->> 'goal',
          'reward', v ->> 'reward'
        ))
        from jsonb_array_elements(s.fields -> 'quests') as q(v)
        where jsonb_typeof(v) = 'object' and coalesce(lower(v ->> 'hidden'), 'false') = 'false'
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
    (select round(avg(r.rating), 2) from public.story_ratings r where r.story_id = s.id),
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

commit;

-- Sanity checks (run after both chunks):
-- select id, name, public from storage.buckets where id in ('story-images', 'story-images-private');
-- select * from public.list_shared_stories();
