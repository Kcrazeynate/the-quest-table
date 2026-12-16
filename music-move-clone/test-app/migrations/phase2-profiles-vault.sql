-- Phase 2 — Player profiles and the character vault.
-- Run in the Supabase SQL editor. One file, idempotent where it can be.
--
-- 1. Vault characters: characters.campaign_id becomes nullable, so a
--    character can live in the vault with no campaign attached.
-- 2. RLS: a player can read, insert, update, and delete their OWN vault
--    characters (campaign_id IS NULL and user_id = auth.uid()).
-- 3. The force_character_pending trigger skips vault characters, so a
--    vault character keeps the default 'approved' status (there is no DM
--    to approve it in the vault). When it is brought into a campaign it
--    goes 'pending' for DM approval, like a new character.
-- 4. A profiles table for the player profile: display name, short bio,
--    and the "what kind of quest are you looking to play" field that the
--    Looking for a Campaign Boards will read later. Only the owner can
--    write their row; any signed-in player can read profiles.
-- 5. A bring_vault_character function: the ONLY way to bring a vault
--    character into a campaign. It checks ownership, target membership,
--    locks the campaign row so two players joining at once cannot take
--    the same slot, assigns the next free player slot (the player's
--    name slugified, like the app's "Add another player" form, falling
--    back to player-N), and sets the character pending for DM approval.
--    A DM bringing their own vault character into their own campaign is
--    auto-approved (they are the approver). It uses the same
--    transaction-scoped flag as move_character so the trigger allows the
--    campaign_id change. Unlike move_character it does NOT require the
--    target to be between missions: joining is like creating a new
--    character, and the DM approves it whenever they choose. There is no
--    archived/closed campaign state to check (campaigns have no status
--    column), and no player cap is enforced here: the DM approval gate
--    is the control, and the character limits are a pricing rule with no
--    billing enforcement built yet.

begin;

-- 1. Vault characters: campaign_id nullable.
alter table public.characters alter column campaign_id drop not null;

-- 2. RLS for vault characters. The existing policies use
-- is_campaign_member(campaign_id), which is false for NULL, so vault
-- rows need their own owner clause.
drop policy if exists "Members read" on public.characters;
create policy "Members read" on public.characters for select
  using (
    (campaign_id is null and user_id = auth.uid())
    or public.is_campaign_member(campaign_id)
    or public.is_admin()
  );

drop policy if exists "Own insert" on public.characters;
create policy "Own insert" on public.characters for insert
  with check (
    (
      campaign_id is null and user_id = auth.uid()
    )
    or (
      public.is_campaign_member(campaign_id) and user_id = auth.uid()
      and status = 'pending'
    )
    or public.is_campaign_dm(campaign_id)
    or public.is_admin()
  );

drop policy if exists "Own update" on public.characters;
create policy "Own update" on public.characters for update
  using (
    (campaign_id is null and user_id = auth.uid())
    or (public.is_campaign_member(campaign_id) and user_id = auth.uid())
    or public.is_campaign_dm(campaign_id)
    or public.is_admin()
  )
  with check (
    (campaign_id is null and user_id = auth.uid())
    or (public.is_campaign_member(campaign_id) and user_id = auth.uid())
    or public.is_campaign_dm(campaign_id)
    or public.is_admin()
  );

drop policy if exists "DM delete" on public.characters;
create policy "DM delete" on public.characters for delete
  using (
    (campaign_id is null and user_id = auth.uid())
    or public.is_campaign_dm(campaign_id)
    or public.is_admin()
  );

-- 3. Vault characters keep 'approved': the pending force only applies
-- when the character is being created inside a campaign.
create or replace function public.force_character_pending()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null then
    return NEW;
  end if;
  -- A vault character has no campaign and no DM to approve it, so it
  -- keeps the default 'approved' status.
  if NEW.campaign_id is null then
    return NEW;
  end if;
  if public.is_campaign_dm(NEW.campaign_id) or public.is_admin() then
    return NEW;
  end if;
  NEW.status := 'pending';
  return NEW;
end;
$$;

-- 4. Profiles table.
create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  bio text,
  looking_for text,
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "Profiles read" on public.profiles;
create policy "Profiles read" on public.profiles for select
  using (auth.uid() is not null);

drop policy if exists "Own profile write" on public.profiles;
create policy "Own profile write" on public.profiles for insert
  with check (user_id = auth.uid());
drop policy if exists "Own profile update" on public.profiles;
create policy "Own profile update" on public.profiles for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());
drop policy if exists "Own profile delete" on public.profiles;
create policy "Own profile delete" on public.profiles for delete
  using (user_id = auth.uid());

-- 5. Bring a vault character into a campaign. The ONLY way to do it.
-- Also widens the sanctioned-move exception in
-- block_character_stat_change so a move may reassign the player slot:
-- bring_vault_character assigns the next free slot in the target
-- campaign, and that column was not in the original move exception.
create or replace function public.block_character_stat_change()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  allowed text[] := array[
    'notes','image_url','personality_traits','ideals','bonds','flaws',
    'alignment','background','name','race','class','skills','attacks',
    'spells','features','inventory','updated_at'
  ];
begin
  if auth.uid() is null then
    return NEW;
  end if;
  if public.is_campaign_dm(OLD.campaign_id) or public.is_admin() then
    return NEW;
  end if;
  -- Sanctioned character move: move_character() and
  -- bring_vault_character() set the app.character_move flag for this
  -- transaction. Only campaign_id, player, join_mode, status, and
  -- updated_at may change.
  if current_setting('app.character_move', true) = '1'
     and NEW.campaign_id is distinct from OLD.campaign_id then
    if (to_jsonb(NEW) - array['campaign_id','player','join_mode','status','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['campaign_id','player','join_mode','status','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  if (to_jsonb(NEW) - allowed) is distinct from (to_jsonb(OLD) - allowed) then
    raise exception 'Only the DM can change stats, XP, gold, or approval status.';
  end if;
  return NEW;
end;
$$;

create or replace function public.bring_vault_character(p_character_id uuid, p_target_campaign_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid;
  v_old_campaign uuid;
  v_slot text;
  v_base text;
  v_n integer := 1;
  v_is_dm boolean;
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
    raise exception 'You can only bring in your own character.';
  end if;
  if v_old_campaign is not null then
    raise exception 'That character is already in a campaign. Use the character move instead.';
  end if;
  if not public.is_campaign_member(p_target_campaign_id) then
    raise exception 'You are not a member of that campaign.';
  end if;
  -- Lock the campaign row before assigning a slot, so two players
  -- bringing characters into the same campaign at once cannot read the
  -- same free slot. The unique index on (campaign_id, player) is the
  -- backstop; this lock keeps it from ever firing.
  perform 1 from public.campaigns where id = p_target_campaign_id for update;
  -- Slot format matches the app: the player's name slugified
  -- (lowercase, non-alphanumeric to "-", trimmed), the same way the
  -- "Add another player" form builds a slot. Fall back to player-N
  -- when there is no profile display name to slug.
  select lower(regexp_replace(coalesce(display_name, ''), '[^a-z0-9]+', '-', 'g'))
  into v_base from public.profiles where user_id = auth.uid();
  v_base := btrim(v_base, '-');
  if v_base is null or v_base = '' then
    v_base := 'player';
  end if;
  v_slot := v_base;
  loop
    exit when not exists (
      select 1 from public.characters
      where campaign_id = p_target_campaign_id and player = v_slot
    );
    v_n := v_n + 1;
    v_slot := v_base || '-' || v_n;
  end loop;
  -- A DM bringing their own vault character into their own campaign is
  -- auto-approved (they are the approver); anyone else goes pending
  -- for the DM to approve, like a new character.
  v_is_dm := public.is_campaign_dm(p_target_campaign_id);
  -- Mark this transaction as a sanctioned character move, so the
  -- triggers allow the campaign_id change. PostgREST clients cannot
  -- set this flag themselves; only SECURITY DEFINER functions in the
  -- database can. The flag is transaction-scoped, so it vanishes when
  -- this call commits.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_target_campaign_id,
      player = v_slot,
      join_mode = case when v_is_dm then null else 'pending' end,
      status = case when v_is_dm then 'approved' else 'pending' end,
      updated_at = now()
  where id = p_character_id;
  if not found then
    raise exception 'Character not found.';
  end if;
  perform set_config('app.character_move', '', true);
end;
$$;

revoke execute on function public.bring_vault_character(uuid, uuid) from public, anon;
grant execute on function public.bring_vault_character(uuid, uuid) to authenticated;

commit;
