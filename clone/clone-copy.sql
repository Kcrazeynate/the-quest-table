-- 01_tables
create table public.admins (user_id uuid not null, created_at timestamp with time zone not null default now());
create table public.ai_connections (id uuid not null default gen_random_uuid(), owner_id uuid not null, provider text not null default 'gemini'::text, api_key text, enabled boolean not null default true, created_at timestamp with time zone not null default now(), updated_at timestamp with time zone not null default now(), vault_secret_id uuid, daily_cap integer not null default 500, allow_images boolean not null default false);
create table public.ai_usage_log (id uuid not null default gen_random_uuid(), owner_id uuid not null, action text not null default 'generate'::text, created_at timestamp with time zone not null default now());
create table public.area_markers (id uuid not null default gen_random_uuid(), area_map_url text not null, label text not null, grid_x integer not null, grid_y integer not null, kind text not null default 'npc'::text, created_at timestamp with time zone not null default now(), campaign_id uuid not null);
create table public.battle_state (id integer not null default 1, current_combatant_id uuid, round integer not null default 1, updated_at timestamp with time zone not null default now(), area_map_url text, campaign_id uuid not null);
create table public.campaign_invites (id uuid not null default gen_random_uuid(), campaign_id uuid not null, campaign_name text not null default ''::text, from_user_id uuid not null, to_user_id uuid not null, status text not null default 'pending'::text, created_at timestamp with time zone not null default now(), responded_at timestamp with time zone);
create table public.campaign_members (campaign_id uuid not null, user_id uuid not null, role text not null default 'player'::text, joined_at timestamp with time zone not null default now());
create table public.campaign_players (campaign_id uuid not null, user_id uuid not null, joined_at timestamp with time zone not null default now(), left_at timestamp with time zone);
create table public.campaign_ratings (campaign_id uuid not null, user_id uuid not null, rating integer not null, created_at timestamp with time zone not null default now(), updated_at timestamp with time zone not null default now());
create table public.campaigns (id uuid not null default gen_random_uuid(), name text not null, owner_id uuid, created_at timestamp with time zone not null default now(), join_code text, is_public boolean not null default false, categories jsonb not null default '[]'::jsonb, completed_at timestamp with time zone, party_id uuid, starter_id text);
create table public.character_changes (id uuid not null default gen_random_uuid(), campaign_id uuid, character_id uuid not null, kind text not null, detail text not null, amount integer, source text not null default 'app'::text, meta jsonb not null default '{}'::jsonb, undone boolean not null default false, created_at timestamp with time zone not null default now(), party_id uuid);
create table public.characters (id uuid not null default gen_random_uuid(), player text not null, name text, race text, class text, background text, skills text, level integer, hp integer, max_hp integer, ac integer, str integer, dex integer, con integer, "int" integer, wis integer, cha integer, gold integer, inventory text, notes text, updated_at timestamp with time zone not null default now(), image_url text, attacks text, spells text, features text, personality_traits text, ideals text, bonds text, flaws text, xp integer, alignment text, temp_hp integer, hit_dice_used integer, death_save_successes integer, death_save_failures integer, dismissed boolean default false, join_mode text, campaign_id uuid, user_id uuid, status text not null default 'approved'::text, slots_used jsonb not null default '{}'::jsonb, revision integer not null default 0, spellbook text, party_id uuid);
create table public.combatants (id uuid not null default gen_random_uuid(), name text not null, initiative integer not null default 0, hp integer not null default 0, max_hp integer not null default 1, note text, created_at timestamp with time zone not null default now(), grid_x integer, grid_y integer, speed integer, side text, campaign_id uuid not null, character_id uuid);
create table public.cutover_gate_state (id boolean not null, state text not null, updated_at timestamp with time zone not null default now(), first_opened_at timestamp with time zone);
create table public.cutover_smoke_identities (user_id uuid not null, note text, added_at timestamp with time zone not null default now());
create table public.dm_animations (id uuid not null default gen_random_uuid(), campaign_id uuid not null, owner_id uuid not null, name text not null, text text not null, effect text not null default 'gold'::text, created_at timestamp with time zone not null default now());
create table public.dm_events (id uuid not null default gen_random_uuid(), campaign_id uuid not null, kind text not null, text text not null default ''::text, effect text not null default 'gold'::text, target_combatant uuid, target_character uuid, animation_id uuid, created_by uuid not null, created_at timestamp with time zone not null default now());
create table public.friend_requests (id uuid not null default gen_random_uuid(), from_user_id uuid not null, to_user_id uuid not null, status text not null default 'pending'::text, created_at timestamp with time zone not null default now(), responded_at timestamp with time zone);
create table public.friendships (user_id uuid not null, friend_id uuid not null, created_at timestamp with time zone not null default now());
create table public.log_effects (id uuid not null default gen_random_uuid(), log_id uuid not null, target text not null, kind text not null, amount integer, item text, created_at timestamp with time zone not null default now(), campaign_id uuid not null);
create table public.log_entries (id uuid not null default gen_random_uuid(), title text not null, body text not null, created_at timestamp with time zone not null default now(), is_mechanics boolean default false, area_map_url text, campaign_id uuid not null, source_message_id uuid);
create table public.map_cells (id uuid not null default gen_random_uuid(), map_id uuid not null, x integer not null, y integer not null, revealed boolean not null default false, created_at timestamp with time zone not null default now(), campaign_id uuid not null);
create table public.map_markers (id uuid not null default gen_random_uuid(), map_id uuid not null, x double precision not null, y double precision not null, label text not null, kind text not null default 'Place'::text, created_at timestamp with time zone not null default now(), visited boolean default false, area_map_url text, campaign_id uuid not null);
create table public.maps (id uuid not null default gen_random_uuid(), name text not null, image_url text, created_at timestamp with time zone not null default now(), campaign_id uuid not null);
create table public.messages (id uuid not null default gen_random_uuid(), author text not null, body text not null, created_at timestamp with time zone not null default now(), campaign_id uuid not null);
create table public.music_state (id integer not null, mood text not null default 'travel'::text, updated_at timestamp with time zone not null default now(), track text, started_at timestamp with time zone, playing boolean default false, started_by text, campaign_id uuid not null);
create table public.npcs (id uuid not null default gen_random_uuid(), name text not null, kind text not null default 'NPC'::text, notes text, created_at timestamp with time zone not null default now(), image_url text, area_map_url text, visited boolean default false, campaign_id uuid not null);
create table public.parties (id uuid not null default gen_random_uuid(), name text not null, join_code text, is_public boolean not null default false, active_campaign_id uuid, created_by uuid, created_at timestamp with time zone not null default now());
create table public.party_kick_votes (party_id uuid not null, target_user_id uuid not null, voter_user_id uuid not null, created_at timestamp with time zone not null default now());
create table public.party_locations (id uuid not null default gen_random_uuid(), log_id uuid not null, label text not null, marker_id uuid not null, created_at timestamp with time zone not null default now(), campaign_id uuid not null);
create table public.party_members (party_id uuid not null, user_id uuid not null, role text not null default 'player'::text, joined_at timestamp with time zone not null default now());
create table public.profiles (user_id uuid not null, display_name text, bio text, looking_for text, updated_at timestamp with time zone not null default now());
create table public.push_subscriptions (id uuid not null default gen_random_uuid(), label text not null, endpoint text not null, p256dh text not null, auth text not null, created_at timestamp with time zone not null default now(), campaign_id uuid not null, user_id uuid, enabled boolean not null default true);
create table public.quests (id uuid not null default gen_random_uuid(), title text not null, description text, status text not null default 'Active'::text, created_at timestamp with time zone not null default now(), campaign_id uuid not null);
create table public.rolls (id uuid not null default gen_random_uuid(), roller text not null, label text not null, result integer not null, detail text not null, created_at timestamp with time zone not null default now(), campaign_id uuid not null);
create table public.site_settings (key text not null, value text not null, updated_at timestamp with time zone not null default now());
create table public.starter_ratings (starter_id text not null, user_id uuid not null, rating integer not null, created_at timestamp with time zone not null default now(), updated_at timestamp with time zone not null default now());
create table public.starters (id text not null, title text not null, created_at timestamp with time zone not null default now());
create table public.stories (id uuid not null default gen_random_uuid(), owner_id uuid not null default auth.uid(), campaign_id uuid, source_story_id uuid, title text not null default 'Untitled story'::text, premise text, blurb text, level_min integer, level_max integer, party_size integer, start_level integer, setting text, tone text, length text, hook text, hook_alt text, players_know text, dm_background text, villain_name text, villain_goal text, villain_plan text, villain_motive text, stakes text, failure_condition text, climax text, rewards text, progression text, structure text, status text not null default 'draft'::text, fields jsonb not null default '{}'::jsonb, visibility jsonb not null default '{}'::jsonb, checklist jsonb not null default '{}'::jsonb, created_at timestamp with time zone not null default now(), updated_at timestamp with time zone not null default now(), shared boolean not null default false, shared_at timestamp with time zone);
create table public.story_ratings (story_id uuid not null, user_id uuid not null, rating integer not null, created_at timestamp with time zone not null default now(), updated_at timestamp with time zone not null default now());
create table public.table_saved_maps (id uuid not null default gen_random_uuid(), party_id uuid not null, world_id text not null, saved_by uuid, saved_at timestamp with time zone not null default now());
create table public.user_achievements (user_id uuid not null, key text not null, tier integer not null default 1, earned_at timestamp with time zone not null default now());

-- 02_functions
set check_function_bodies = off;
CREATE OR REPLACE FUNCTION public.ai_key_clear(p_owner uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  delete from vault.secrets where name = 'ai-key-' || p_owner::text;
  delete from public.ai_connections where owner_id = p_owner;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.ai_key_read(p_owner uuid, p_secret_id uuid)
 RETURNS text
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select decrypted_secret
  from vault.decrypted_secrets
  where id = p_secret_id
    and name = 'ai-key-' || p_owner::text
  limit 1;
$function$
;
CREATE OR REPLACE FUNCTION public.ai_key_save(p_owner uuid, p_secret text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_name text := 'ai-key-' || p_owner::text;
  v_id uuid;
begin
  if p_secret is null or char_length(p_secret) = 0 or char_length(p_secret) > 512 then
    raise exception 'bad key';
  end if;
  select id into v_id from vault.secrets where name = v_name;
  if v_id is not null then
    perform vault.update_secret(v_id, p_secret, v_name, 'Quest Table host AI key');
  else
    v_id := vault.create_secret(p_secret, v_name, 'Quest Table host AI key');
  end if;
  insert into public.ai_connections (owner_id, provider, vault_secret_id, api_key, enabled)
    values (p_owner, 'gemini', v_id, null, true)
    on conflict (owner_id) do update set
      vault_secret_id = excluded.vault_secret_id,
      api_key = null;
  return v_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.ai_usage_today()
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select count(*)::integer
  from public.ai_usage_log
  where owner_id = auth.uid()
    and created_at >= now() - interval '24 hours';
$function$
;
CREATE OR REPLACE FUNCTION public.apply_character_change(p_character_id uuid, p_patch jsonb, p_expected_revision integer, p_kind text, p_detail text, p_amount integer DEFAULT NULL::integer, p_source text DEFAULT 'app'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_allowed text[];
  v_required text[];
  v_key text;
  v_req text;
  v_meta jsonb := '{}'::jsonb;
  v_new_hp integer;
  v_new_temp_hp integer;
  v_new_xp integer;
  v_new_gold integer;
  v_new_level integer;
  v_new_inventory text;
  v_new_rev integer;
  v_change_id uuid;
begin
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' then
    raise exception 'patch must be an object';
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;
  if p_detail is null or btrim(p_detail) = '' then
    raise exception 'detail is required';
  end if;
  if p_kind = 'hp' then
    v_allowed := array['hp', 'temp_hp']; v_required := array['hp'];
  elsif p_kind = 'temp_hp' then
    v_allowed := array['temp_hp']; v_required := array['temp_hp'];
  elsif p_kind = 'xp' then
    v_allowed := array['xp']; v_required := array['xp'];
  elsif p_kind = 'gold' then
    v_allowed := array['gold']; v_required := array['gold'];
  elsif p_kind = 'level' then
    v_allowed := array['level']; v_required := array['level'];
  elsif p_kind = 'item' then
    v_allowed := array['inventory']; v_required := array['inventory'];
  else
    raise exception 'unknown kind: %', p_kind;
  end if;
  for v_key in select * from jsonb_object_keys(p_patch) loop
    if not (v_key = any(v_allowed)) then
      raise exception 'patch key % not allowed for kind %', v_key, p_kind;
    end if;
    if v_key = 'inventory' then
      if jsonb_typeof(p_patch->v_key) <> 'string' then
        raise exception 'patch inventory must be a string';
      end if;
    elsif jsonb_typeof(p_patch->v_key) <> 'number'
      or (p_patch->>v_key)::numeric % 1 <> 0 then
      raise exception 'patch % must be a whole number', v_key;
    end if;
  end loop;
  foreach v_req in array v_required loop
    if not (p_patch ? v_req) then
      raise exception 'patch is missing %', v_req;
    end if;
  end loop;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, hp, temp_hp, xp, gold, level, inventory, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  -- Fail closed: a NULL anywhere is not TRUE, so the request is denied.
  -- The caller must still be a campaign member, and stats are DM-only
  -- (the phase-1 rule); inventory is owner-editable.
  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  if p_kind = 'item' then
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and (v_dm or v_owner)));
  else
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and v_dm));
  end if;
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- Stale write: the character must still be at the revision the app
  -- read. Two clients preparing an absolute patch from the same old
  -- text cannot overwrite each other; the second reloads and retries.
  if v_char.revision is distinct from p_expected_revision then
    raise exception 'stale: this character has changed since you loaded it; reload and try again';
  end if;

  perform set_config('app.character_change', '1', true);
  update public.characters set
    hp = coalesce((p_patch->>'hp')::integer, hp),
    temp_hp = coalesce((p_patch->>'temp_hp')::integer, temp_hp),
    xp = coalesce((p_patch->>'xp')::integer, xp),
    gold = coalesce((p_patch->>'gold')::integer, gold),
    level = coalesce((p_patch->>'level')::integer, level),
    inventory = coalesce(p_patch->>'inventory', inventory),
    updated_at = now()
    where id = p_character_id
    returning hp, temp_hp, xp, gold, level, inventory, revision
    into v_new_hp, v_new_temp_hp, v_new_xp, v_new_gold, v_new_level, v_new_inventory, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it.
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.character_change', '', true);

  -- Undo data from the locked row (from) and the update result (to).
  if p_patch ? 'hp' then
    v_meta := v_meta || jsonb_build_object('hp_from', v_char.hp, 'hp_to', v_new_hp);
  end if;
  if p_patch ? 'temp_hp' then
    v_meta := v_meta || jsonb_build_object('temp_hp_from', v_char.temp_hp, 'temp_hp_to', v_new_temp_hp);
  end if;
  if p_patch ? 'xp' then
    v_meta := v_meta || jsonb_build_object('xp_from', v_char.xp, 'xp_to', v_new_xp);
  end if;
  if p_patch ? 'gold' then
    v_meta := v_meta || jsonb_build_object('gold_from', v_char.gold, 'gold_to', v_new_gold);
  end if;
  if p_patch ? 'level' then
    v_meta := v_meta || jsonb_build_object('level_from', v_char.level, 'level_to', v_new_level);
  end if;
  if p_patch ? 'inventory' then
    v_meta := v_meta || jsonb_build_object('inventory_from', v_char.inventory, 'inventory_to', v_new_inventory);
  end if;
  v_meta := v_meta || jsonb_build_object('revision', v_new_rev);

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, p_kind, p_detail, p_amount, p_source, v_meta)
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.auto_log_campaign_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_body text;
  v_text text;
  v_title text;
  v_first text;
  v_second text;
begin
  if new.campaign_id is null or new.body is null then
    return new;
  end if;

  -- Hidden mood tag (v312): strip a leading "[mood:<mood>] " before
  -- the prefix chain, so "[mood:town] [Decision] ..." still logs as a
  -- decision instead of falling through to the no-log branch.
  v_body := regexp_replace(new.body, '^\[mood:(opening|travel|combat|dungeon|town|rest)\]\s*', '');

  -- Decide whether this message is DM narration or a decision.
  if v_body like '[AI chat] %' then
    if new.author is distinct from 'Rick' then
      return new; -- a player speaking in AI chat, not DM narration
    end if;
    v_text := substr(v_body, length('[AI chat] ') + 1);
  elsif v_body like '[Decision] %' then
    v_text := substr(v_body, length('[Decision] ') + 1);
  elsif v_body like '[start of scene] %' then
    v_text := substr(v_body, length('[start of scene] ') + 1);
  elsif v_body like '[end of scene] %' then
    v_text := substr(v_body, length('[end of scene] ') + 1);
  elsif v_body not like '[%' and new.author = 'Rick' then
    v_text := v_body; -- plain DM board narration / answer
  else
    return new; -- [Question] and every other player post: no log row
  end if;

  -- The mood tag can also sit after the "[AI chat] " prefix
  -- ("[AI chat] [mood:town] ..."): strip it from the log text too.
  v_text := regexp_replace(v_text, '^\[mood:(opening|travel|combat|dungeon|town|rest)\]\s*', '');

  v_text := btrim(v_text);
  if v_text = '' then
    return new;
  end if;

  -- Title: first non-empty line, capped at 120 characters.
  v_first := split_part(v_text, chr(10), 1);
  if btrim(v_first) = '' then
    v_second := split_part(v_text, chr(10), 2);
    v_first := v_second;
  end if;
  v_title := left(btrim(v_first), 120);
  if v_title = '' then
    v_title := 'Campaign log';
  end if;

  begin
    -- Skip a near-duplicate: same body logged for this campaign in
    -- the last 10 minutes (narration posted twice in quick succession).
    if exists (
      select 1 from public.log_entries
      where campaign_id = new.campaign_id
        and body = v_text
        and created_at > now() - interval '10 minutes'
    ) then
      return new;
    end if;

    insert into public.log_entries
      (campaign_id, title, body, is_mechanics, source_message_id)
    values
      (new.campaign_id, v_title, v_text, false, new.id)
    on conflict (source_message_id)
      where source_message_id is not null
      do nothing;
  exception when others then
    -- Never block posting a message because the log write failed.
    return new;
  end;

  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.block_campaign_move()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  -- Server-side connections (service_role, postgres/SQL editor) have no
  -- auth.uid() and are trusted; see block_character_stat_change. This
  -- lets a real move be done by direct SQL, deliberately.
  if auth.uid() is null then
    return NEW;
  end if;
  if NEW.campaign_id is distinct from OLD.campaign_id then
    -- Sanctioned character move only: move_character() sets
    -- app.character_move for this transaction before its update.
    -- A plain API update has no flag, so it stays blocked.
    if TG_TABLE_SCHEMA = 'public' and TG_TABLE_NAME = 'characters'
       and current_setting('app.character_move', true) = '1' then
      return NEW;
    end if;
    raise exception 'campaign_id cannot be changed directly; use move_character() to move a character.';
  end if;
  return NEW;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.block_character_stat_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  allowed text[] := array[
    'notes','image_url','personality_traits','ideals','bonds','flaws',
    'alignment','background','name','race','class','skills','attacks',
    'spells','spellbook','features','inventory','updated_at','revision'
  ];
begin
  -- Server-side connections (service_role, postgres/SQL editor) have no
  -- auth.uid(). They are trusted: the service key bypasses RLS by design,
  -- and the SQL editor is Nathan himself. Anon cannot reach the table
  -- after the revokes, so there is no hole here. Without this bypass,
  -- any hook updating hp/xp/gold (battle tracker) would throw.
  if auth.uid() is null then
    return NEW;
  end if;
  if public.is_party_dm(OLD.party_id) or public.is_admin() then
    return NEW;
  end if;
  -- Sanctioned character move: move_character() sets the
  -- app.character_move flag for this transaction. Only campaign_id,
  -- join_mode, status, and updated_at may change.
  if current_setting('app.character_move', true) = '1'
     and (NEW.party_id is distinct from OLD.party_id
          or NEW.campaign_id is distinct from OLD.campaign_id) then
    if (to_jsonb(NEW) - array['party_id','campaign_id','player','join_mode','status','updated_at','revision'])
       is distinct from
       (to_jsonb(OLD) - array['party_id','campaign_id','player','join_mode','status','updated_at','revision']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  -- Sanctioned slot change: only the spend RPC (and the undo of a
  -- slot entry) sets app.slot_change, and only slots_used may differ.
  -- This is a separate flag from app.character_change so the general
  -- RPCs cannot change slots_used even though they set a flag.
  if current_setting('app.slot_change', true) = '1' then
    if (to_jsonb(NEW) - array['slots_used','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['slots_used','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  -- Sanctioned character change: the step-3/step-4 RPCs set the
  -- app.character_change flag for this transaction. Only the columns
  -- those RPCs may change may differ. slots_used is deliberately not
  -- here: only the slot flag above permits it, so the spend RPC is
  -- the only way an owner can change it. 'spells' is in the player
  -- allow-list (the edit form saves it directly), and it joins this
  -- flag list so the step-4 equip RPC and the undo of a spell entry
  -- can change it under the flag. 'spellbook' joins the player
  -- allow-list for the same reason the edit form saves it directly.
  if current_setting('app.character_change', true) = '1' then
    if (to_jsonb(NEW) - array['hp','temp_hp','xp','gold','level','inventory','spells','revision','updated_at'])
       is distinct from
       (to_jsonb(OLD) - array['hp','temp_hp','xp','gold','level','inventory','spells','revision','updated_at']) then
      raise exception 'Only the DM can change stats, XP, gold, or approval status.';
    end if;
    return NEW;
  end if;
  -- Allow-list: strip the player-editable columns from both rows. If
  -- anything else differs, the player is changing a locked column.
  -- 'revision' is listed only so the bump trigger's change does not
  -- trip this comparison; the bump trigger overwrites any value a
  -- player passes, so it cannot be forged.
  if (to_jsonb(NEW) - allowed) is distinct from (to_jsonb(OLD) - allowed) then
    raise exception 'Only the DM can change stats, XP, gold, or approval status.';
  end if;
  return NEW;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.block_direct_campaign_state_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.block_direct_share_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.block_last_owner_leave()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return OLD;
  end if;
  -- A sanctioned campaign-state change (leave_campaign deleting
  -- the campaign as the sole owner) sets this flag; the delete
  -- is allowed because no campaign remains to be orphaned.
  if current_setting('app.campaign_state_change', true) = '1' then
    return OLD;
  end if;
  if OLD.role = 'owner' and not exists (
    select 1 from public.campaign_members
    where campaign_id = OLD.campaign_id
      and role = 'owner'
      and user_id <> OLD.user_id
  ) then
    raise exception 'The last owner cannot leave the campaign; transfer ownership first.';
  end if;
  return OLD;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.block_party_move()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return NEW;
  end if;
  if NEW.party_id is distinct from OLD.party_id then
    if TG_TABLE_SCHEMA = 'public' and TG_TABLE_NAME = 'characters'
       and current_setting('app.character_move', true) = '1' then
      return NEW;
    end if;
    raise exception 'party_id cannot be changed directly; use the table move/leave functions.';
  end if;
  return NEW;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.bring_vault_character(p_character_id uuid, p_target_party_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_old_party uuid;
  v_active uuid;
  v_slot text;
  v_base text;
  v_n integer := 1;
  v_is_dm boolean;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  -- One lock order everywhere: party row(s) first (ID order when
  -- several), then the character row. Story start/switch lock the
  -- party then update its characters; bring/move must not invert
  -- that or a move can deadlock against a story switch.
  select active_campaign_id into v_active
  from public.parties where id = p_target_party_id for update;
  if not found then
    raise exception 'That table does not exist.';
  end if;
  select user_id, party_id into v_owner, v_old_party
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only bring in your own character.';
  end if;
  if v_old_party is not null then
    raise exception 'That character is already at a table. Use the character move instead.';
  end if;
  if not public.is_party_member(p_target_party_id) then
    raise exception 'You are not a member of that table.';
  end if;
  -- Under the target-party lock: the unique (party_id, player) index
  -- does not enforce one character per user_id, so this check must
  -- serialize against a concurrent bring for the same owner.
  if exists (select 1 from public.characters
             where user_id = auth.uid() and party_id = p_target_party_id
               and coalesce(dismissed, false) = false
               and id <> p_character_id) then
    raise exception 'You already have a character at that table.';
  end if;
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
      where party_id = p_target_party_id and player = v_slot
    );
    v_n := v_n + 1;
    v_slot := v_base || '-' || v_n;
  end loop;
  v_is_dm := public.is_party_dm(p_target_party_id);
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = p_target_party_id,
      campaign_id = v_active,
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
$function$
;
CREATE OR REPLACE FUNCTION public.bump_character_revision()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.revision := coalesce(old.revision, 0) + 1;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.can_be_dm(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select true;
$function$
;
CREATE OR REPLACE FUNCTION public.can_rate_campaign(p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    auth.uid() is not null
    and exists (
      select 1 from public.campaign_players p
      where p.campaign_id = p_campaign_id and p.user_id = auth.uid()
    )
    and not exists (
      select 1 from public.campaigns c
      where c.id = p_campaign_id and c.owner_id = auth.uid()
    )
    and (
      exists (
        select 1 from public.campaigns c
        where c.id = p_campaign_id and c.completed_at is not null
      )
      or exists (
        select 1 from public.campaign_players p
        where p.campaign_id = p_campaign_id
          and p.user_id = auth.uid()
          and p.left_at is not null
      )
      or (
        exists (select 1 from public.quests q where q.campaign_id = p_campaign_id)
        and not exists (
          select 1 from public.quests q
          where q.campaign_id = p_campaign_id and q.status is distinct from 'Done'
        )
      )
    );
$function$
;
CREATE OR REPLACE FUNCTION public.can_rate_starter(p_starter_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.can_rate_story(p_story_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.cancel_campaign_invite(p_invite_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.cancel_friend_request(p_request_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.check_achievements()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.check_client_version()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_method text := current_setting('request.method', true);
  v_headers jsonb;
  v_claims jsonb;
  v_role text;
  v_sub text;
  v_state text;
begin
  if v_method is null or v_method in ('GET', 'HEAD', 'OPTIONS') then
    return;
  end if;
  begin
    v_claims := current_setting('request.jwt.claims', true)::jsonb;
    v_role := v_claims ->> 'role';
    v_sub := v_claims ->> 'sub';
  exception when others then
    v_role := null;
    v_sub := null;
  end;
  if v_role = 'service_role' then
    return;
  end if;
  begin
    v_headers := current_setting('request.headers', true)::jsonb;
  exception when others then
    v_headers := null;
  end;
  if coalesce(v_headers ->> 'x-quest-client-contract', '') <> 'table-model-1' then
    raise exception 'This version of The Quest Table is out of date. Refresh the app to keep playing.'
      using errcode = '42501', detail = 'quest_gate:stale_client';
  end if;
  -- Explicit gate state; missing row fails closed. 'closed' denies
  -- every ordinary write; 'smoke' admits only allowlisted test
  -- identities (empty list admits nobody, anon included, POST read
  -- RPCs included); 'open' admits the current contract.
  select state into v_state from public.cutover_gate_state where id;
  if coalesce(v_state, 'closed') = 'closed' then
    raise exception 'The Quest Table is in a maintenance window. Try again shortly.'
      using errcode = '42501', detail = 'quest_gate:maintenance';
  elsif v_state = 'smoke'
     and not exists (select 1 from public.cutover_smoke_identities
                      where user_id::text = v_sub) then
    raise exception 'The Quest Table is in a maintenance window. Try again shortly.'
      using errcode = '42501', detail = 'quest_gate:maintenance';
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.copy_shared_story(p_shared_story_id uuid, p_campaign_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.create_character_at_table(p_party_id uuid, p_row jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_active uuid;
  v_player text := nullif(btrim(coalesce(p_row->>'player', '')), '');
  v_is_companion boolean := v_player like 'npc\_%';
  v_is_dm boolean;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  if v_player is null then
    raise exception 'A player slot is required.';
  end if;
  select active_campaign_id into v_active
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'That table does not exist.';
  end if;
  v_is_dm := public.is_party_dm(p_party_id) or public.is_admin();
  if v_is_companion then
    if not v_is_dm then
      raise exception 'Only the table DM can recruit a companion.';
    end if;
  else
    if not public.is_party_member(p_party_id) and not v_is_dm then
      raise exception 'You are not a member of that table.';
    end if;
    if exists (select 1 from public.characters
               where party_id = p_party_id and user_id = auth.uid()
                 and coalesce(dismissed, false) = false) then
      raise exception 'You already have a character at that table.';
    end if;
  end if;
  insert into public.characters (
    party_id, campaign_id, user_id, player, name, image_url, race,
    class, background, level, hp, max_hp, temp_hp, ac, str, dex,
    con, int, wis, cha, skills, gold, hit_dice_used,
    death_save_successes, death_save_failures, inventory, notes,
    attacks, spells, spellbook, features, personality_traits,
    ideals, bonds, flaws, xp, alignment, join_mode, status,
    dismissed, updated_at)
  values (
    p_party_id, v_active,
    case when v_is_companion then null else auth.uid() end,
    v_player,
    p_row->>'name', p_row->>'image_url', p_row->>'race',
    p_row->>'class', p_row->>'background',
    (p_row->>'level')::integer, (p_row->>'hp')::integer,
    (p_row->>'max_hp')::integer, (p_row->>'temp_hp')::integer,
    (p_row->>'ac')::integer, (p_row->>'str')::integer,
    (p_row->>'dex')::integer, (p_row->>'con')::integer,
    (p_row->>'int')::integer, (p_row->>'wis')::integer,
    (p_row->>'cha')::integer, p_row->>'skills',
    (p_row->>'gold')::integer, (p_row->>'hit_dice_used')::integer,
    (p_row->>'death_save_successes')::integer,
    (p_row->>'death_save_failures')::integer,
    p_row->>'inventory', p_row->>'notes', p_row->>'attacks',
    p_row->>'spells', p_row->>'spellbook', p_row->>'features',
    p_row->>'personality_traits', p_row->>'ideals', p_row->>'bonds',
    p_row->>'flaws', (p_row->>'xp')::integer, p_row->>'alignment',
    case when v_is_companion then nullif(p_row->>'join_mode', '')
         when v_is_dm then null else 'pending' end,
    case when v_is_companion or v_is_dm then 'approved'
         else 'pending' end,
    false, now())
  returning id into v_id;
  return v_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.create_party(p_name text, p_code text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.create_party_campaign(p_party_id uuid, p_name text, p_old_action text, p_starter_id text DEFAULT NULL::text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
  -- Recheck DM after the lock: a handover may have run while waiting.
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can switch the party''s active campaign.';
  end if;
  -- Authorization after the lock, fail closed: a NULL result cannot
  -- pass, and the check sees the locked state, not a pre-lock one.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can start a campaign for the party.';
  end if;
  -- Stale-start check: reject a request whose view of the active
  -- campaign no longer matches the locked row. The default for
  -- p_expected_active_id is the nil UUID
  -- '00000000-0000-0000-0000-000000000000', which can never be a
  -- real campaign id (ids are gen_random_uuid) and means "not
  -- provided". For p_old_action='end' omission now raises (same
  -- mandatory-confirmation rule as set_party_active_campaign; Phase
  -- B blocks old writers at cutover, so no exception). An explicit
  -- NULL means "expected no active
  -- room", and the check runs for it: a stale request that
  -- expected no room but finds one is rejected, instead of
  -- silently replacing the newer active room. The app passes
  -- p_expected_active_id explicitly at all four start call sites.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
  if p_expected_active_id is distinct from '00000000-0000-0000-0000-000000000000'::uuid and v_old_campaign is distinct from p_expected_active_id then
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
  -- Companions sit at the table (approved Q6): no copy. Seated
  -- characters are already there; only the campaign_id mirror moves
  -- to the new story.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = v_new_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  update public.parties set active_campaign_id = v_new_id where id = p_party_id;
  perform set_config('app.campaign_state_change', '', true);
  return v_new_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.create_quest(p_campaign_id uuid, p_title text, p_description text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'create_quest requires a signed-in user.';
  end if;
  if p_title is null or btrim(p_title) = '' then
    raise exception 'Give the quest a title.';
  end if;
  select party_id into v_party from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
  end if;
  perform 1 from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if public.is_campaign_dm(p_campaign_id) is not true
     and public.is_admin() is not true then
    raise exception 'Only the DM can add quests.';
  end if;
  perform set_config('app.quest_write', '1', true);
  insert into public.quests (campaign_id, title, description, status)
  values (p_campaign_id, btrim(p_title), p_description, 'Active')
  returning id into v_id;
  perform set_config('app.quest_write', '', true);
  return v_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.equip_spell(p_character_id uuid, p_spell text, p_equip boolean, p_new_spells text, p_expected_revision integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_old_names text[];
  v_new_names text[];
  v_book_names text[];
  v_book_level integer;
  v_new_level integer;
  v_name text;
  v_new_spells text;
  v_new_rev integer;
  v_change_id uuid;
  v_detail text;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;
  if p_equip is null then
    raise exception 'equip flag is required';
  end if;
  if p_new_spells is null then
    raise exception 'new spells text is required';
  end if;
  if p_expected_revision is null then
    raise exception 'expected revision is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, spells, spellbook, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  -- Owner-or-DM, like item Use, and the seated owner branch requires
  -- current table membership (v_member), matching character RLS.
  -- Fail closed: a NULL anywhere is
  -- not TRUE, so the request is denied.
  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- Stale write: the character must still be at the revision the app
  -- read. Two clients preparing a new list from the same old text
  -- cannot overwrite each other; the second reloads and retries.
  if v_char.revision is distinct from p_expected_revision then
    raise exception 'stale: this character has changed since you loaded it; reload and try again';
  end if;

  -- Validate the operation against the locked row.
  v_old_names := public.spell_names(v_char.spells);
  v_new_names := public.spell_names(p_new_spells);
  v_book_names := public.spell_names(v_char.spellbook);
  -- Complete grouping check: every spell except the one being
  -- equipped or unequipped must stay in the same level group it
  -- was in (an unrecognised group counts as NULL and must stay
  -- NULL). A set comparison alone would miss moving a spell
  -- between levels to dodge the prepared count.
  foreach v_name in array v_old_names loop
    if v_name <> p_spell then
      if public.spell_level(v_char.spells, v_name) is distinct from public.spell_level(p_new_spells, v_name) then
        raise exception 'spells must stay in their original level groups';
      end if;
    end if;
  end loop;
  if p_equip then
    if p_spell = any(v_old_names) then
      raise exception 'spell is already equipped';
    end if;
    if not (p_spell = any(v_book_names)) then
      raise exception 'spell is not in the spellbook';
    end if;
    if cardinality(v_new_names) <> cardinality(v_old_names) + 1 then
      raise exception 'new spells list must add exactly one spell';
    end if;
    if not (v_new_names @> v_old_names) then
      raise exception 'new spells list must keep every equipped spell';
    end if;
    if not (p_spell = any(v_new_names)) then
      raise exception 'new spells list does not contain the spell';
    end if;
    v_book_level := public.spell_level(v_char.spellbook, p_spell);
    v_new_level := public.spell_level(p_new_spells, p_spell);
    -- The book level must be a recognised level: if the spellbook
    -- group cannot be recognised, the level check would be skipped
    -- and the spell could be filed anywhere, so reject it.
    if v_book_level is null then
      raise exception 'spell is not in a recognised level group in the spellbook';
    end if;
    if v_new_level is distinct from v_book_level then
      raise exception 'spell must be equipped at its spellbook level';
    end if;
  else
    if not (p_spell = any(v_old_names)) then
      raise exception 'spell is not equipped';
    end if;
    if cardinality(v_new_names) <> cardinality(v_old_names) - 1 then
      raise exception 'new spells list must remove exactly one spell';
    end if;
    if not (v_old_names @> v_new_names) then
      raise exception 'new spells list must keep every other equipped spell';
    end if;
    if p_spell = any(v_new_names) then
      raise exception 'new spells list still contains the spell';
    end if;
  end if;

  perform set_config('app.character_change', '1', true);
  update public.characters set
    spells = p_new_spells,
    updated_at = now()
    where id = p_character_id
    returning spells, revision into v_new_spells, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it. The bump
  -- trigger is BEFORE UPDATE, so RETURNING already carries the
  -- bumped revision; the logged revision is never stale.
  if not found then
    raise exception 'character update did not apply';
  end if;
  perform set_config('app.character_change', '', true);

  v_detail := case when p_equip then 'Equipped ' || p_spell else 'Unequipped ' || p_spell end;
  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'spell', v_detail, null, 'app',
      jsonb_build_object('spell', p_spell, 'spells_from', v_char.spells, 'spells_to', v_new_spells, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.fire_dm_animation(p_campaign_id uuid, p_animation_id uuid, p_target_character_id uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_preset record;
  v_event_id uuid;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  select * into v_preset
    from public.dm_animations
    where id = p_animation_id
      and campaign_id = p_campaign_id
      and owner_id = auth.uid();
  if not found then
    raise exception 'animation not found in this campaign';
  end if;
  if p_target_character_id is not null then
    if not exists (
      select 1 from public.characters
      where id = p_target_character_id
        and party_id = (select party_id from public.campaigns where id = p_campaign_id)
    ) then
      raise exception 'target character not found in this campaign';
    end if;
  end if;
  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'custom', v_preset.text, v_preset.effect, null, p_target_character_id, p_animation_id, auth.uid())
  returning id into v_event_id;
  return v_event_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.force_character_pending()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return NEW;
  end if;
  if NEW.party_id is null then
    return NEW;
  end if;
  if public.is_party_dm(NEW.party_id) or public.is_admin() then
    return NEW;
  end if;
  NEW.status := 'pending';
  return NEW;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.get_profile_scorecard(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    'user_id', pr.user_id,
    'display_name', pr.display_name,
    'bio', pr.bio,
    'looking_for', pr.looking_for,
    'completed_campaigns', coalesce((
      select jsonb_agg(jsonb_build_object('id', ca.id, 'name', ca.name, 'completed_at', ca.completed_at) order by ca.completed_at desc)
      from public.campaigns ca
      where ca.completed_at is not null
        and (v_is_owner or ca.is_public is true)
        and (exists (select 1 from public.campaign_members cm where cm.campaign_id = ca.id and cm.user_id = p_user_id)
          or exists (select 1 from public.campaign_players cp where cp.campaign_id = ca.id and cp.user_id = p_user_id))
    ), '[]'::jsonb),
    'characters', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', ch.id, 'name', ch.name, 'race', ch.race,
               'class', ch.class, 'level', ch.level,
               'image_url', ch.image_url,
               'seated', ch.party_id is not null,
               'party_id', case when v_is_owner or ca.is_public is true
                    or exists (select 1 from public.party_members pm
                               where pm.party_id = ch.party_id
                                 and pm.user_id = auth.uid())
                  then ch.party_id end,
               'campaign_id', case when v_is_owner or ca.is_public is true then ca.id end,
               'campaign_name', case when v_is_owner or ca.is_public is true then ca.name end)
             order by ch.level desc nulls last, ch.name)
      from public.characters ch
      left join public.campaigns ca on ca.id = ch.campaign_id
      where ch.user_id = p_user_id
        and (v_is_owner or (
              ch.status = 'approved'
              and coalesce(ch.dismissed, false) = false
              and left(ch.player, 4) is distinct from 'npc_'))
    ), '[]'::jsonb),
    'highest_level', (
      select max(ch.level)
      from public.characters ch
      where ch.user_id = p_user_id
        and ch.status = 'approved'
        and coalesce(ch.dismissed, false) = false
        and left(ch.player, 4) is distinct from 'npc_'
    ),
    'achievements', coalesce((
      select jsonb_agg(jsonb_build_object('key', a.key, 'tier', a.tier, 'earned_at', a.earned_at) order by a.earned_at)
      from public.user_achievements a where a.user_id = p_user_id
    ), '[]'::jsonb)
  ) into v_out
  from public.profiles pr where pr.user_id = p_user_id;
  return v_out;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.guard_campaign_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform set_config('app.character_move', '1', true);
  update public.characters
     set campaign_id = null, updated_at = now()
   where id in (select id from public.characters
                 where campaign_id = old.id order by id for update);
  perform set_config('app.character_move', '', true);
  return old;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.guard_cutover_gate_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'DELETE' then
    raise exception 'cutover_gate_state row must not be deleted; it is the release record.';
  end if;
  if old.first_opened_at is not null then
    new.first_opened_at := old.first_opened_at;  -- cannot reset
  elsif new.state = 'open' then
    new.first_opened_at := now();  -- first open only; later opens keep it
  else
    new.first_opened_at := null;
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.guard_party_delete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  perform set_config('app.character_move', '1', true);
  update public.characters
     set party_id = null, campaign_id = null,
         status = 'approved', join_mode = null, updated_at = now()
   where id in (select id from public.characters
                 where party_id = old.id order by id for update);
  perform set_config('app.character_move', '', true);
  return old;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.guard_quest_activation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    return new;
  end if;
  if coalesce(current_setting('app.quest_write', true), '') <> '1'
     and (tg_op = 'INSERT'
          or old.status is distinct from new.status
          or old.campaign_id is distinct from new.campaign_id) then
    raise exception 'Quests are created, changed, and moved through create_quest/set_quest_status/reassign_quest.';
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.admins where user_id = auth.uid()
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_campaign_dm(p_campaign uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign
      and user_id = auth.uid()
      and role in ('owner', 'dm')
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_campaign_member(p_campaign uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign and user_id = auth.uid()
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_campaign_owner(p_campaign uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.campaign_members
    where campaign_id = p_campaign
      and user_id = auth.uid()
      and role = 'owner'
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_gamer_tag_taken(p_display_name text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.profiles
    where display_name is not null
      and lower(btrim(display_name)) = lower(btrim(p_display_name))
      and (auth.uid() is null or user_id <> auth.uid())
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_my_story(p_story uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.stories
    where id = p_story
      and owner_id = auth.uid()
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_party_dm(p_party uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.party_members
    where party_id = p_party
      and user_id = auth.uid()
      and role = 'dm'
  );
$function$
;
CREATE OR REPLACE FUNCTION public.is_party_member(p_party uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1 from public.party_members
    where party_id = p_party and user_id = auth.uid()
  );
$function$
;
CREATE OR REPLACE FUNCTION public.join_campaign(p_campaign_id uuid, p_code text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    raise exception 'Already a member of this campaign.';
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
$function$
;
CREATE OR REPLACE FUNCTION public.join_party(p_party_id uuid, p_code text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_name text;
  v_is_public boolean;
  v_code text;
  v_allowed boolean;
  v_active_campaign uuid;
  v_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'join_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so active_campaign_id cannot change
  -- under us and a join racing a leave or a start serializes here.
  select name, is_public, join_code, active_campaign_id
    into v_name, v_is_public, v_code, v_active_campaign
  from public.parties where id = p_party_id for update;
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
  -- Current room only. A party with no current room adds the joiner
  -- to the party only; saved rooms are never joined.
  if v_active_campaign is not null then
    select completed_at into v_completed
    from public.campaigns where id = v_active_campaign for update;
    if found and v_completed is null then
      insert into public.campaign_members (campaign_id, user_id, role)
      values (v_active_campaign, auth.uid(), 'player')
      on conflict (campaign_id, user_id) do nothing;
    end if;
  end if;
  return v_name;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.kick_character(p_character_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_party uuid;
  v_char_name text;
  v_char_player text;
  v_char_owner uuid;
  v_char_norm text;
  v_char_first text;
  v_cur_cb uuid;
  v_cur_init integer;
  v_cur_created timestamp with time zone;
  v_cb_hp integer;
  v_next_cb uuid;
  v_cb_ids uuid[];
  v_cb record;
  v_locked_party uuid;
begin
  if auth.uid() is null then
    raise exception 'kick_character requires a signed-in user.';
  end if;
  -- Party-first lock order (see bring/move): unlocked seat read,
  -- party lock, then character lock + recheck seat and authority.
  select party_id into v_party
  from public.characters where id = p_character_id;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_party is null then
    raise exception 'That character is already in the vault.';
  end if;
  select active_campaign_id into v_campaign
  from public.parties where id = v_party for update;
  select party_id, name, player, user_id into v_locked_party, v_char_name, v_char_player, v_char_owner
  from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_locked_party is distinct from v_party then
    raise exception 'That character just moved. Try again.';
  end if;
  if not (public.is_party_dm(v_party) or public.is_admin()) then
    raise exception 'Only the table DM can kick a character out.';
  end if;
  if v_char_owner is null then
    raise exception 'Companions are dismissed, not kicked. Kicking would orphan the companion in an ownerless vault.';
  end if;
  -- Normalize the character's name the way the app does
  -- (normCombatName: lowercase, trim, strip a trailing number),
  -- plus its first word, for matching legacy combatants by name.
  v_char_norm := lower(trim(regexp_replace(coalesce(v_char_name, ''), '\s+\d+$', '')));
  v_char_first := split_part(lower(trim(coalesce(v_char_name, ''))), ' ', 1);
  -- Combat cleanup. Collect every combatant row for this character
  -- in this campaign, locking each as it is read, so a concurrent
  -- combat update cannot make the write-back or the turn
  -- recalculation use stale values. A character can have more than
  -- one combatant row (the app adds by name without preventing
  -- duplicates), so every matching row is handled, not just the
  -- first. That includes legacy rows: combatants.character_id is
  -- nullable, and the app matches older combatants by name when it
  -- is null (party side only, one match or nothing). A legacy row
  -- matches by the app's substring rule: the character's name
  -- contains the combatant's normalized name, or the combatant's
  -- name contains the character's first word, or it is "sylvie"
  -- and this character belongs to Angela; and only when no other
  -- character in the campaign matches the same name by the same
  -- rule, so the function never guesses between two characters
  -- sharing a name.
  -- The name guard (v_char_norm <> '') applies to the legacy branch
  -- only: linked rows match on character_id regardless of the name.
  v_cb_ids := '{}';
  for v_cb in
    select c.id from public.combatants c
    where c.campaign_id = v_campaign
      and (
        c.character_id = p_character_id
        or (
          c.character_id is null
          and c.side = 'party'
          and v_char_norm <> ''
          and lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) <> ''
          and (
            position(lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) in lower(trim(v_char_name))) > 0
            or position(v_char_first in lower(trim(regexp_replace(c.name, '\s+\d+$', '')))) > 0
            or (lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) = 'sylvie' and v_char_player = 'angela')
          )
          and not exists (
            select 1 from public.characters o
            where o.party_id = v_party
              and o.id <> p_character_id
              and trim(coalesce(o.name, '')) <> ''
              and (
                position(lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) in lower(trim(o.name))) > 0
                or position(split_part(lower(trim(o.name)), ' ', 1) in lower(trim(regexp_replace(c.name, '\s+\d+$', '')))) > 0
                or (lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) = 'sylvie' and o.player = 'angela')
              )
          )
        )
      )
    for update
  loop
    v_cb_ids := v_cb_ids || v_cb.id;
  end loop;
  select current_combatant_id into v_cur_cb from public.battle_state
  where campaign_id = v_campaign for update;
  -- HP to write back: the first combatant in the app's turn order
  -- (initiative desc, created_at asc, id asc), so the write-back
  -- picks the same combatant the app considers current.
  -- The tracker is the source of truth for HP while a combatant
  -- exists, so skipping the write-back would lose the damage
  -- taken in combat when the character goes to the vault. Only HP
  -- is written back: combatants carry no temp HP, and the app's
  -- own write-back patches HP only.
  select hp into v_cb_hp from public.combatants
  where id = any(v_cb_ids)
    and hp is not null
  order by initiative desc, created_at asc, id asc limit 1;
  -- Initiative of the combatant holding the current turn, if one
  -- of this character's combatants holds it, plus when it was
  -- added (the tie-break).
  select initiative, created_at into v_cur_init, v_cur_created from public.combatants
  where id = any(v_cb_ids)
    and id = v_cur_cb;
  -- Remove every combatant row for this character in the
  -- campaign. The character row itself is never deleted, so the
  -- history logs (character_changes and dm_events) stay valid.
  delete from public.combatants
  where id = any(v_cb_ids);
  -- If one of them held the current turn, pass it to the next
  -- fighter in initiative order (wrapping to the first), or clear
  -- it when none remain. Otherwise battle_state points at a
  -- deleted combatant, no one is highlighted as current, and Next
  -- Turn skips the first remaining fighter. The turn order is the
  -- shared rule with the app: initiative desc, then created_at
  -- asc (added earlier goes first on a tie), then id asc. The
  -- app's combatant queries use the same order, so a tied fighter
  -- is never skipped and the "next" pick matches what the app
  -- displays. Change one, change both.
  if v_cur_init is not null then
    select id into v_next_cb from public.combatants
    where campaign_id = v_campaign
      and (initiative < v_cur_init
           or (initiative = v_cur_init and created_at > v_cur_created)
           or (initiative = v_cur_init and created_at = v_cur_created and id > v_cur_cb))
    order by initiative desc, created_at asc, id asc limit 1 for update;
    if v_next_cb is null then
      select id into v_next_cb from public.combatants
      where campaign_id = v_campaign
      order by initiative desc, created_at asc, id asc limit 1 for update;
    end if;
    update public.battle_state
    set current_combatant_id = v_next_cb, updated_at = now()
    where campaign_id = v_campaign;
  end if;
  -- Write the combat HP back first, under the character_change
  -- flag (which permits hp). This is a separate update from the
  -- campaign move, because the move flag's allowlist excludes hp:
  -- for a caller recognized as owner only by campaigns.owner_id
  -- (not a campaign_members owner/dm), a combined update would be
  -- rejected by the stat-change trigger. The revision bumps on
  -- each update via the characters_bump_revision trigger, so a
  -- stale app write fails clean and reloads instead of
  -- overwriting the write-back.
  if v_cb_hp is not null then
    perform set_config('app.character_change', '1', true);
    update public.characters set hp = v_cb_hp, updated_at = now()
    where id = p_character_id;
    perform set_config('app.character_change', '', true);
  end if;
  -- The character goes back to its owner's vault, not deleted.
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = null, campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.leave_campaign(p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_party uuid;
  v_party_active uuid;
  v_party_locked uuid;
  v_party_role text;
  v_party_count integer;
  v_role text;
  v_member_count integer;
  v_other_owner uuid;
  v_new_owner uuid;
  v_new_party_dm uuid;
  v_room_deleted boolean := false;
  v_char_id uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_campaign requires a signed-in user.';
  end if;
  -- Lock order is party, then campaign: the same order
  -- create_party_campaign and transfer_party_dm use, so a leave
  -- racing a start or a handover cannot deadlock (both sides
  -- take the party lock first, then the campaign lock). Read the
  -- party id without a lock, lock that party row, then lock the
  -- campaign row and re-read the party id from the locked row.
  -- A campaign's party never changes after creation, so the
  -- re-read matches the party locked above; if it ever did not,
  -- the call fails cleanly instead of touching a party it has
  -- not locked. A join landing in the same instant still
  -- serializes: it takes the same party lock first, so it waits
  -- here and then finds the campaign gone when the sole owner
  -- deletes it.
  select party_id into v_party
  from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party is not null then
    select active_campaign_id into v_party_active
    from public.parties where id = v_party for update;
  end if;
  select party_id into v_party_locked
  from public.campaigns where id = p_campaign_id for update;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  if v_party_locked is distinct from v_party then
    raise exception 'The campaign changed. Try leaving again.';
  end if;
  select role into v_role
  from public.campaign_members
  where campaign_id = p_campaign_id and user_id = auth.uid();
  if not found then
    raise exception 'You are not a member of this campaign.';
  end if;
  -- Q7 (rooms rule, 2026-12-04): leaving the group's current room
  -- also leaves the group. When the party DM leaves the current
  -- room and others remain, the DM role passes to the
  -- earliest-joined other member (Nathan, 2026-12-04: no manual
  -- transfer first, it should auto give the campaign to the other
  -- player). The earliest-joined rule matches the owner handoff
  -- below. A DM who is the sole party member passes here with no
  -- one to hand to; the roster cleanup below takes the empty party
  -- with them. Leaving a saved room (in the party but not its
  -- current room) never touches the roster.
  if v_party is not null then
    -- The party row is already locked above, so v_party_active
    -- (read from the locked row) cannot have changed between
    -- that read and the roster cleanup below.
    if v_party_active = p_campaign_id then
      select role into v_party_role
      from public.party_members
      where party_id = v_party and user_id = auth.uid();
      if v_party_role = 'dm' then
        select count(*) into v_party_count
        from public.party_members where party_id = v_party;
        if v_party_count > 1 then
          select user_id into v_new_party_dm
          from public.party_members
          where party_id = v_party and user_id <> auth.uid()
          order by joined_at asc nulls last, user_id asc
          limit 1;
          if v_new_party_dm is not null then
            -- Demote the leaver FIRST: party_members_one_dm_idx
            -- allows only one DM per party, so promoting the new DM
            -- while the leaver is still 'dm' violates it (the error
            -- Nathan hit live, 2026-12-04). The leaver's row is
            -- deleted in the roster cleanup below; the demotion is
            -- only the transient step that lets the promotion land.
            update public.party_members
            set role = 'player'
            where party_id = v_party and user_id = auth.uid();
            update public.party_members
            set role = 'dm'
            where party_id = v_party and user_id = v_new_party_dm;
            -- Owner sync for this room, the same as
            -- transfer_party_dm: the new party DM is the DM of the
            -- room too, so the room's owner moves with the role.
            -- Without this the new party DM would stay only a
            -- campaign player while campaigns.owner_id still
            -- pointed at the departing DM. (No demotion update for
            -- the leaver: their campaign membership is deleted
            -- below, not kept.)
            update public.campaigns set owner_id = v_new_party_dm
            where id = p_campaign_id and owner_id = auth.uid();
            update public.campaign_members set role = 'owner'
            where user_id = v_new_party_dm and campaign_id = p_campaign_id;
          end if;
        end if;
      end if;
    end if;
  end if;
  -- A character is never stuck in a campaign. When the owner
  -- leaves, the campaign drops to another player if there is one
  -- (the earliest-joined member becomes the owner); if the owner
  -- is the only member, leaving takes their character out to the
  -- vault and deletes the campaign.
  if v_role = 'owner' then
    select count(*) into v_member_count
    from public.campaign_members
    where campaign_id = p_campaign_id;
    if v_member_count <= 1 then
      -- Sole member and owner: delete the story. Characters live
      -- at the table and are NOT vaulted or deleted (approved Q2).
      -- Combat HP write-back still matters. The campaign_id mirror
      -- must null first: its FK cascades, so deleting the story
      -- with the mirror set would delete seated characters.
      for v_char_id in
        select id from public.characters where campaign_id = p_campaign_id
        order by id for update
      loop
        perform public.vault_character_combat(v_char_id, p_campaign_id);
      end loop;
      perform set_config('app.character_move', '1', true);
      if v_party is not null and v_party_active = p_campaign_id then
        -- Leaving the current story leaves the table (blocker 4):
        -- vault the leaver's own table characters. Other seated
        -- characters stay at the table (Q2); only the mirror nulls.
        update public.characters
        set party_id = null, campaign_id = null,
            status = 'approved', join_mode = null, updated_at = now()
        where user_id = auth.uid() and party_id = v_party;
      end if;
      update public.characters
      set campaign_id = null, updated_at = now()
      where campaign_id = p_campaign_id;
      perform set_config('app.character_move', '', true);
      perform set_config('app.campaign_state_change', '1', true);
      delete from public.campaigns where id = p_campaign_id;
      perform set_config('app.campaign_state_change', '', true);
      v_room_deleted := true;
    else
      -- Other members remain. If the party DM transfer above already
      -- picked a new DM, the room's owner is that same person: the
      -- guard moved both campaigns.owner_id and the campaign_members
      -- owner role to them, so nothing more is needed here, and a
      -- separate promotion could pick a different person (the
      -- earliest-joined campaign member need not be the
      -- earliest-joined party member). If the guard did not run,
      -- the caller is the owner but not the party DM, and ownership
      -- drops to the earliest-joined other member as before.
      if v_new_party_dm is null then
        select user_id into v_other_owner
        from public.campaign_members
        where campaign_id = p_campaign_id and role = 'owner' and user_id <> auth.uid()
        limit 1;
        if v_other_owner is null then
          select user_id into v_new_owner
          from public.campaign_members
          where campaign_id = p_campaign_id and user_id <> auth.uid()
          order by joined_at asc nulls last, user_id asc
          limit 1;
          if v_new_owner is not null then
            update public.campaign_members
            set role = 'owner'
            where campaign_id = p_campaign_id and user_id = v_new_owner;
            update public.campaigns
            set owner_id = v_new_owner
            where id = p_campaign_id;
          end if;
        end if;
      end if;
    end if;
  end if;
  if not v_room_deleted then
    if v_party is not null and v_party_active = p_campaign_id then
      -- Leaving the table's current story is leaving the table:
      -- vault all of the leaver's characters at that table.
      for v_char_id in
        select id from public.characters
        where user_id = auth.uid() and party_id = v_party
        order by id for update
      loop
        perform public.vault_character_combat(v_char_id, p_campaign_id);
      end loop;
      perform set_config('app.character_move', '1', true);
      update public.characters
      set party_id = null, campaign_id = null,
          status = 'approved', join_mode = null, updated_at = now()
      where user_id = auth.uid() and party_id = v_party;
      perform set_config('app.character_move', '', true);
    end if;
    -- Saved/finished story: membership only. The character stays
    -- seated at the table; party membership is untouched (the Q7
    -- roster cleanup below runs only for the current story).
    delete from public.campaign_members
    where campaign_id = p_campaign_id and user_id = auth.uid();
    update public.campaign_players set left_at = now()
    where campaign_id = p_campaign_id and user_id = auth.uid();
  end if;
  -- Q7 roster cleanup, shared by both paths above: leaving the
  -- group's current room also leaves the group. Kick votes
  -- involving the leaver go too (same as leave_party: they are
  -- stale once the leaver is out). If the leaver was the party DM
  -- and the party is now empty, the party goes too, and the room
  -- goes standalone through the foreign key (on delete set null).
  if v_party is not null and v_party_active = p_campaign_id then
    delete from public.party_kick_votes
    where party_id = v_party
      and (target_user_id = auth.uid() or voter_user_id = auth.uid());
    delete from public.party_members
    where party_id = v_party and user_id = auth.uid();
    -- The party goes only when it is now empty. A DM who handed
    -- the role to another member above leaves others behind, so
    -- the party survives under the new DM; a sole DM leaves
    -- nobody, so the party goes with them.
    select count(*) into v_party_count
    from public.party_members where party_id = v_party;
    if v_party_count = 0 then
      perform set_config('app.character_move', '1', true);
      update public.characters
      set party_id = null, campaign_id = null,
          status = 'approved', join_mode = null, updated_at = now()
      where party_id = v_party;
      perform set_config('app.character_move', '', true);
      perform set_config('app.campaign_state_change', '1', true);
      delete from public.parties where id = v_party;
      perform set_config('app.campaign_state_change', '', true);
    end if;
  end if;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.leave_party(p_party_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_role text;
  v_member_count integer;
  v_party uuid;
  v_current uuid;
  v_char_id uuid;
  v_new_dm uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_party requires a signed-in user.';
  end if;
  -- Lock the party row first, so a join landing in this instant
  -- serializes here instead of slipping in between the member
  -- count and the party delete (which would cascade-delete the
  -- new member). Same pattern as create_party_campaign.
  select id, active_campaign_id into v_party, v_current
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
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
    -- The DM is leaving, so the role passes to the earliest-joined
    -- other member (Nathan, 2026-12-04): no manual transfer first.
    -- The earliest-joined rule matches the owner handoff in
    -- leave_campaign.
    select user_id into v_new_dm
    from public.party_members
    where party_id = p_party_id and user_id <> auth.uid()
    order by joined_at asc nulls last, user_id asc
    limit 1;
    if v_new_dm is not null then
      -- Demote the leaver FIRST: party_members_one_dm_idx allows
      -- only one DM per party, so promoting the new DM while the
      -- leaver is still 'dm' violates it (that is the error Nathan
      -- hit live, 2026-12-04). The leaver's row is deleted below;
      -- the demotion is only the transient step that lets the
      -- promotion land. transfer_party_dm demotes first for the
      -- same reason.
      update public.party_members
      set role = 'player'
      where party_id = p_party_id and user_id = auth.uid();
      update public.party_members
      set role = 'dm'
      where party_id = p_party_id and user_id = v_new_dm;
      -- Owner sync, current room only, the same as
      -- transfer_party_dm: the new party DM is the DM of the room
      -- too, so the room's owner moves with the role. The
      -- departing DM's campaign membership is deleted below, so
      -- their owner row goes with it; but campaigns.owner_id must
      -- move, or it points at a non-member. (No demotion update
      -- for the leaver: their row is deleted, not kept.)
      update public.campaigns set owner_id = v_new_dm
      where id = v_current and owner_id = auth.uid();
      update public.campaign_members set role = 'owner'
      where user_id = v_new_dm and campaign_id = v_current;
    end if;
  end if;
  if v_role = 'dm' and v_member_count = 1 then
    for v_char_id in
      select id from public.characters where party_id = p_party_id
      order by id for update
    loop
      if v_current is not null then
        perform public.vault_character_combat(v_char_id, v_current);
      end if;
    end loop;
    perform set_config('app.character_move', '1', true);
    update public.characters
    set party_id = null, campaign_id = null,
        status = 'approved', join_mode = null, updated_at = now()
    where party_id = p_party_id;
    perform set_config('app.character_move', '', true);
    delete from public.party_members
    where party_id = p_party_id and user_id = auth.uid();
    -- Deleting the party nulls campaigns.party_id through the
    -- on delete set null foreign key. The state-change flag lets
    -- the campaigns trigger allow that null, same as
    -- set_campaign_complete does for its own update.
    perform set_config('app.campaign_state_change', '1', true);
    delete from public.parties where id = p_party_id;
    perform set_config('app.campaign_state_change', '', true);
    return true;
  end if;
  -- Characters in the party's CURRENT room go to the vault, and
  -- only that room: the leaver's membership in it ends too. Rooms
  -- the party finished before keep their record, and a saved room
  -- the party set aside is its own room (leave it separately with
  -- Leave campaign if you want out of it). The sanctioned-move
  -- flag lets the character triggers allow the campaign_id
  -- change, same as move_character. A vault character keeps the
  -- default 'approved' status with no join mode (there is no
  -- campaign and no DM to approve it); player keeps its old slot,
  -- a fresh one is assigned when the character is brought back in.
  -- v_current is null when the party has no current room; then
  -- campaign_id = null matches nothing, which is correct.
  -- Combat cleanup first, for each of the leaver's characters in
  -- the current room: HP write-back and combatant removal, the
  -- same as kick_character, so no stale combatant remains in a
  -- room that stays and no tracker HP is lost.
  for v_char_id in
    select id from public.characters
    where user_id = auth.uid() and party_id = p_party_id
    order by id for update
  loop
    if v_current is not null then
      perform public.vault_character_combat(v_char_id, v_current);
    end if;
  end loop;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = null,
      campaign_id = null,
      status = 'approved',
      join_mode = null,
      updated_at = now()
  where user_id = auth.uid()
    and party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = auth.uid()
    and campaign_id = v_current;
  update public.campaign_players set left_at = now()
  where user_id = auth.uid()
    and campaign_id = v_current;
  -- Kick votes involving this player go too: votes against them,
  -- and votes they cast. Both are stale once they are out.
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = auth.uid() or voter_user_id = auth.uid());
  delete from public.party_members
  where party_id = p_party_id and user_id = auth.uid();
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.leave_table_character(p_character_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_party uuid;
  v_locked_party uuid;
  v_active uuid;
begin
  if auth.uid() is null then
    raise exception 'leave_table_character requires a signed-in user.';
  end if;
  -- Party-first lock order (see bring/move): unlocked seat read to
  -- learn the party, party lock, then character lock + recheck.
  select party_id into v_party
  from public.characters where id = p_character_id;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_party is null then
    raise exception 'That character is already in the vault.';
  end if;
  select active_campaign_id into v_active
  from public.parties where id = v_party for update;
  select user_id, party_id into v_owner, v_locked_party
  from public.characters where id = p_character_id for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only take your own character off the table.';
  end if;
  if v_locked_party is distinct from v_party then
    raise exception 'That character just moved. Try again.';
  end if;
  if v_active is not null then
    perform public.vault_character_combat(p_character_id, v_active);
  end if;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = null, campaign_id = null,
      status = 'approved', join_mode = null, updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.list_shared_stories()
 RETURNS TABLE(id uuid, author_name text, title text, blurb text, level_min integer, level_max integer, party_size integer, start_level integer, setting text, tone text, length text, hook text, hook_alt text, players_know text, structure text, cover_image text, checklist jsonb, fields jsonb, players bigint, rating_avg numeric, rating_count bigint, my_rating integer, shared_at timestamp with time zone, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.log_cantrip_cast(p_character_id uuid, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'cantrip',
      'Cast ' || p_spell || ' (cantrip)',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.log_ritual_cast(p_character_id uuid, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_change_id uuid;
begin
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, revision
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'ritual',
      'Cast ' || p_spell || ' as a ritual',
      0, 'cast',
      jsonb_build_object('spell', p_spell, 'revision', v_char.revision)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_char.revision);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.maybe_auto_complete_campaign()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_prev text;
begin
  -- Only a quest becoming Done can complete a campaign.
  if tg_op = 'INSERT' then
    if new.status is distinct from 'Done' then
      return new;
    end if;
    v_campaign := new.campaign_id;
  elsif tg_op = 'UPDATE' then
    if new.status is not distinct from old.status then
      return new;
    end if;
    if new.status is distinct from 'Done' then
      return new;
    end if;
    v_campaign := new.campaign_id;
  else
    return coalesce(new, old);
  end if;
  if v_campaign is null then
    return coalesce(new, old);
  end if;
  -- Lock the campaign row first so two quests marked Done in
  -- separate transactions cannot both miss the completion.
  perform 1 from public.campaigns where id = v_campaign for update;
  -- Save the caller's flag and restore it, so a surrounding
  -- function (leave_campaign deleting a campaign, which cascades
  -- to quests) is not broken by this trigger clearing the flag.
  v_prev := current_setting('app.campaign_state_change', true);
  perform set_config('app.campaign_state_change', '1', true);
  update public.campaigns c
  set completed_at = now()
  where c.id = v_campaign
    and c.completed_at is null
    and exists (select 1 from public.quests q where q.campaign_id = c.id)
    and not exists (select 1 from public.quests q where q.campaign_id = c.id and q.status is distinct from 'Done');
  perform set_config('app.campaign_state_change', coalesce(v_prev, ''), true);
  return coalesce(new, old);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.move_character(p_character_id uuid, p_target_party_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_old_party uuid;
  v_locked_party uuid;
  v_old_active uuid;
  v_target_active uuid;
  v_is_dm boolean;
begin
  if auth.uid() is null then
    raise exception 'Not authenticated.';
  end if;
  -- One lock order everywhere: party row(s) first in ID order, then
  -- the character row (story start/switch lock party, then update
  -- characters). Read the current seat unlocked only to learn which
  -- parties to lock, then recheck seat and ownership under the
  -- character lock; if the seat changed meanwhile, fail and retry
  -- rather than locking a third party out of order.
  select party_id into v_old_party
  from public.characters where id = p_character_id;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_old_party is null then
    raise exception 'That character is in the vault. Bring it in instead of moving it.';
  end if;
  if v_old_party = p_target_party_id then
    raise exception 'Your character is already at that table.';
  end if;
  perform 1 from public.parties
   where id in (v_old_party, p_target_party_id)
   order by id for update;
  select user_id, party_id into v_owner, v_locked_party
  from public.characters where id = p_character_id
  for update;
  if not found then
    raise exception 'Character not found.';
  end if;
  if v_owner is distinct from auth.uid() then
    raise exception 'You can only move your own character.';
  end if;
  if v_locked_party is distinct from v_old_party then
    raise exception 'That character just moved. Try again.';
  end if;
  -- Source-table membership required: leave_table_character is the
  -- sole owner-without-membership escape hatch. A pending owner
  -- with no source roster row leaves to the vault first, then
  -- brings in; move is not a second exception.
  if public.is_party_member(v_old_party) is not true then
    raise exception 'You are not a member of that character''s current table. Leave the table first.';
  end if;
  select active_campaign_id into v_target_active
  from public.parties where id = p_target_party_id;
  if not found then
    raise exception 'That table does not exist.';
  end if;
  if not public.is_party_member(p_target_party_id) then
    raise exception 'You are not a member of that table.';
  end if;
  if exists (select 1 from public.characters
             where user_id = auth.uid() and party_id = p_target_party_id
               and coalesce(dismissed, false) = false
               and id <> p_character_id) then
    raise exception 'You already have a character at that table.';
  end if;
  select active_campaign_id into v_old_active
  from public.parties where id = v_old_party;
  if v_target_active is not null and exists (
    select 1 from public.quests where campaign_id = v_target_active and status = 'Active') then
    raise exception 'That table is in the middle of a mission. You can move once they are between missions.';
  end if;
  if v_old_active is not null and exists (
    select 1 from public.quests where campaign_id = v_old_active and status = 'Active') then
    raise exception 'Your current table is in the middle of a mission. You can move once they are between missions.';
  end if;
  -- Decided (Nathan, 2026-12-05): the table DM's own character is
  -- exempt from pending on move, consistent with bring-in.
  v_is_dm := public.is_party_dm(p_target_party_id);
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = p_target_party_id,
      campaign_id = v_target_active,
      join_mode = case when v_is_dm then null else 'pending' end,
      status = case when v_is_dm then 'approved' else 'pending' end,
      updated_at = now()
  where id = p_character_id;
  perform set_config('app.character_move', '', true);
  -- Moving a character does not change party membership.
end;
$function$
;
CREATE OR REPLACE FUNCTION public.rate_campaign(p_campaign_id uuid, p_rating integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.rate_starter(p_starter_id text, p_rating integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.rate_story(p_story_id uuid, p_rating integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.reassign_quest(p_quest_id uuid, p_campaign_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_party uuid;
  v_new_party uuid;
  v_locked_campaign uuid;
begin
  if auth.uid() is null then
    raise exception 'reassign_quest requires a signed-in user.';
  end if;
  select campaign_id into v_old_campaign from public.quests where id = p_quest_id;
  if not found then
    raise exception 'Quest not found.';
  end if;
  select party_id into v_old_party from public.campaigns where id = v_old_campaign;
  select party_id into v_new_party from public.campaigns where id = p_campaign_id;
  if not found then
    raise exception 'Campaign not found.';
  end if;
  -- Parties in ID order, then campaigns in ID order, then quest.
  perform 1 from public.parties
   where id in (v_old_party, v_new_party) order by id for update;
  perform 1 from public.campaigns
   where id in (v_old_campaign, p_campaign_id) order by id for update;
  select campaign_id into v_locked_campaign
    from public.quests where id = p_quest_id for update;
  if not found then
    raise exception 'Quest not found.';
  end if;
  if v_locked_campaign is distinct from v_old_campaign then
    raise exception 'That quest just moved. Try again.';
  end if;
  if public.is_admin() is not true
     and (public.is_campaign_dm(v_old_campaign) is not true
          or public.is_campaign_dm(p_campaign_id) is not true) then
    raise exception 'Only the DM of both stories can move a quest.';
  end if;
  perform set_config('app.quest_write', '1', true);
  update public.quests set campaign_id = p_campaign_id where id = p_quest_id;
  perform set_config('app.quest_write', '', true);
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.reflash_dm_turn(p_campaign_id uuid, p_combatant_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_combatant record;
  v_event_id uuid;
begin
  if auth.uid() is null
     or public.is_campaign_dm(p_campaign_id) is not true then
    raise exception 'not a DM of this campaign';
  end if;
  select * into v_combatant
    from public.combatants
    where id = p_combatant_id
      and campaign_id = p_campaign_id;
  if not found then
    raise exception 'combatant not found in this campaign';
  end if;
  insert into public.dm_events
    (campaign_id, kind, text, effect, target_combatant, target_character, animation_id, created_by)
  values
    (p_campaign_id, 'turn', 'Your turn!', 'turn', p_combatant_id, null, null, auth.uid())
  returning id into v_event_id;
  return v_event_id;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.remove_friend(p_friend_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null then
    raise exception 'remove_friend requires a signed-in user.';
  end if;
  delete from public.friendships
  where (user_id = auth.uid() and friend_id = p_friend_id)
     or (user_id = p_friend_id and friend_id = auth.uid());
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.remove_party_member(p_party_id uuid, p_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_role text;
  v_current uuid;
  v_char_id uuid;
  v_target_joined timestamptz;
  v_target_joined_now timestamptz;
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
  select role, joined_at into v_role, v_target_joined
  from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  -- Lock the party row, so a concurrent switch or start cannot
  -- change which room is current between this read and the vault
  -- below.
  select active_campaign_id into v_current
  from public.parties where id = p_party_id for update;
  -- Recheck the caller's DM role against the locked party state:
  -- a handover (transfer_party_dm) may have run while this call
  -- waited for the lock, and the pre-lock check above cannot see
  -- it. Fail closed, the same pattern create_party_campaign
  -- uses.
  if public.is_party_dm(p_party_id) is not true then
    raise exception 'Only the party DM can remove a member.';
  end if;
  -- Recheck the target's membership against the locked party
  -- state, too: the target may have left while this call waited
  -- for the lock. A plain "still a member" check would miss a
  -- leave-and-rejoin (the new row is a member again), so compare
  -- the joined_at stamp as well: a rejoined member has a new
  -- stamp, and the stale remove fails cleanly instead of vaulting
  -- characters from the new membership.
  select joined_at into v_target_joined_now
  from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  if not found then
    raise exception 'That player is not in this party.';
  end if;
  if v_target_joined_now is distinct from v_target_joined then
    raise exception 'That player left and rejoined. Remove them again if you still want them out.';
  end if;
  -- Combat cleanup first, for each of the target's characters in
  -- the current room: HP write-back and combatant removal, the
  -- same as kick_character, so no stale combatant remains in a
  -- room that stays and no tracker HP is lost.
  for v_char_id in
    select id from public.characters
    where user_id = p_user_id and party_id = p_party_id
    order by id for update
  loop
    if v_current is not null then
      perform public.vault_character_combat(v_char_id, v_current);
    end if;
  end loop;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set party_id = null, campaign_id = null, status = 'approved', join_mode = null, updated_at = now()
  where user_id = p_user_id
    and party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  delete from public.campaign_members
  where user_id = p_user_id
    and campaign_id = v_current;
  update public.campaign_players set left_at = now()
  where user_id = p_user_id
    and campaign_id = v_current;
  delete from public.party_kick_votes
  where party_id = p_party_id
    and (target_user_id = p_user_id or voter_user_id = p_user_id);
  delete from public.party_members
  where party_id = p_party_id and user_id = p_user_id;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.respond_campaign_invite(p_invite_id uuid, p_accept boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.respond_friend_request(p_request_id uuid, p_accept boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.search_profiles_by_tag(p_query text)
 RETURNS TABLE(user_id uuid, display_name text, bio text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.send_campaign_invite(p_campaign_id uuid, p_to_user_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.send_friend_request(p_to_user_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.set_campaign_complete(p_campaign_id uuid, p_complete boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.set_campaign_rating_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_party_active_campaign(p_party_id uuid, p_campaign_id uuid, p_old_action text, p_expected_active_id uuid DEFAULT '00000000-0000-0000-0000-000000000000'::uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_old_campaign uuid;
  v_old_completed timestamptz;
  v_new_party uuid;
  v_new_completed timestamptz;
begin
  if auth.uid() is null then
    raise exception 'set_party_active_campaign requires a signed-in user.';
  end if;
  -- Party lock first (the one lock order), then every authority and
  -- destination check under the lock: a DM handoff or story change
  -- while waiting must not let a stale switch through. Earlier draft
  -- checked DM only before the lock; that fix had not landed.
  select active_campaign_id into v_old_campaign
  from public.parties where id = p_party_id for update;
  if not found then
    raise exception 'Party not found.';
  end if;
  if public.is_party_dm(p_party_id) is not true then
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
  -- An 'end' confirmation must name the story it expected to end,
  -- same stale-check shape as create_party_campaign, so an old
  -- confirmation cannot end a newer story. The argument is required
  -- for 'end': omitting it (nil UUID default) is an error, not a
  -- skip; explicit NULL means the confirmation expected no active
  -- story. Phase B already blocks old writers, so no exception.
  if p_old_action = 'end'
     and p_expected_active_id = '00000000-0000-0000-0000-000000000000'::uuid then
    raise exception 'Ending the current story requires naming the story you confirmed.';
  end if;
  if p_old_action = 'end'
     and v_old_campaign is distinct from p_expected_active_id then
    raise exception 'The party''s campaign changed since you confirmed. Start again.';
  end if;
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
  -- Bring the party into the room it is now in. A member who joined
  -- while the party had no current room is in the party but in no
  -- room; without this they would stay out of the saved room.
  insert into public.campaign_members (campaign_id, user_id, role)
  select p_campaign_id, user_id,
    case when role = 'dm' then 'owner' else 'player' end
  from public.party_members where party_id = p_party_id
  on conflict (campaign_id, user_id) do nothing;
  perform set_config('app.character_move', '1', true);
  update public.characters
  set campaign_id = p_campaign_id, updated_at = now()
  where party_id = p_party_id;
  perform set_config('app.character_move', '', true);
  perform set_config('app.campaign_state_change', '', true);
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_quest_status(p_quest_id uuid, p_status text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_campaign uuid;
  v_party uuid;
  v_locked_campaign uuid;
begin
  if auth.uid() is null then
    raise exception 'set_quest_status requires a signed-in user.';
  end if;
  if p_status not in ('Active', 'Done') then
    raise exception 'Quest status must be Active or Done.';
  end if;
  select campaign_id into v_campaign from public.quests where id = p_quest_id;
  if not found then
    raise exception 'Quest not found.';
  end if;
  select party_id into v_party from public.campaigns where id = v_campaign;
  if v_party is not null then
    perform 1 from public.parties where id = v_party for update;
  end if;
  perform 1 from public.campaigns where id = v_campaign for update;
  select campaign_id into v_locked_campaign
    from public.quests where id = p_quest_id for update;
  if not found then
    raise exception 'Quest not found.';
  end if;
  if v_locked_campaign is distinct from v_campaign then
    raise exception 'That quest just moved. Try again.';
  end if;
  if public.is_campaign_dm(v_campaign) is not true
     and public.is_admin() is not true then
    raise exception 'Only the DM can change quests.';
  end if;
  perform set_config('app.quest_write', '1', true);
  update public.quests set status = p_status where id = p_quest_id;
  perform set_config('app.quest_write', '', true);
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_starter_rating_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.share_story(p_id uuid, p_shared boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;
CREATE OR REPLACE FUNCTION public.spell_level(p_text text, p_spell text)
 RETURNS integer
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_line text;
  v_label text;
  v_rest text;
  v_part text;
  v_idx integer;
  v_l text;
  v_m text[];
begin
  if p_text is null or p_spell is null or btrim(p_text) = '' then
    return null;
  end if;
  foreach v_line in array string_to_array(p_text, E'\n') loop
    v_idx := position(':' in v_line);
    if v_idx > 0 then
      v_label := btrim(substr(v_line, 1, v_idx - 1));
      v_rest := btrim(substr(v_line, v_idx + 1));
      foreach v_part in array string_to_array(v_rest, ',') loop
        if btrim(v_part) = p_spell then
          v_l := lower(v_label);
          if v_l in ('cantrip', 'cantrips') then
            return 0;
          end if;
          v_m := regexp_match(v_l, '^([0-9]+)(st|nd|rd|th)?(\s+level)?$');
          if v_m is not null then
            return v_m[1]::integer;
          end if;
          return null;
        end if;
      end loop;
    end if;
  end loop;
  return null;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.spell_names(p_text text)
 RETURNS text[]
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_names text[] := '{}';
  v_line text;
  v_rest text;
  v_part text;
  v_idx integer;
begin
  if p_text is null or btrim(p_text) = '' then
    return v_names;
  end if;
  foreach v_line in array string_to_array(p_text, E'\n') loop
    v_idx := position(':' in v_line);
    if v_idx > 0 then
      v_rest := btrim(substr(v_line, v_idx + 1));
    else
      v_rest := btrim(v_line);
    end if;
    if v_rest <> '' then
      foreach v_part in array string_to_array(v_rest, ',') loop
        v_part := btrim(v_part);
        if v_part <> '' and not (v_part = any(v_names)) then
          v_names := array_append(v_names, v_part);
        end if;
      end loop;
    end if;
  end loop;
  select array_agg(x order by x) into v_names from unnest(v_names) as x;
  return coalesce(v_names, '{}');
end;
$function$
;
CREATE OR REPLACE FUNCTION public.spell_slot_total(p_class text, p_level integer, p_slot_level integer)
 RETURNS integer
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare
  v_key text := lower(btrim(coalesce(p_class, '')));
  v_lvl integer := least(greatest(coalesce(p_level, 1), 1), 20);
  v_full integer[][] := array[
    array[2,0,0,0,0,0,0,0,0], array[3,0,0,0,0,0,0,0,0],
    array[4,2,0,0,0,0,0,0,0], array[4,3,0,0,0,0,0,0,0],
    array[4,3,2,0,0,0,0,0,0], array[4,3,3,0,0,0,0,0,0],
    array[4,3,3,1,0,0,0,0,0], array[4,3,3,2,0,0,0,0,0],
    array[4,3,3,3,1,0,0,0,0], array[4,3,3,3,2,0,0,0,0],
    array[4,3,3,3,2,1,0,0,0], array[4,3,3,3,2,1,0,0,0],
    array[4,3,3,3,2,1,1,0,0], array[4,3,3,3,2,1,1,0,0],
    array[4,3,3,3,2,1,1,1,0], array[4,3,3,3,2,1,1,1,0],
    array[4,3,3,3,2,1,1,1,1], array[4,3,3,3,3,1,1,1,1],
    array[4,3,3,3,3,2,1,1,1], array[4,3,3,3,3,2,2,1,1]
  ];
  v_half integer[][] := array[
    array[0,0,0,0,0], array[2,0,0,0,0], array[3,0,0,0,0],
    array[3,0,0,0,0], array[4,2,0,0,0], array[4,2,0,0,0],
    array[4,3,0,0,0], array[4,3,0,0,0], array[4,3,2,0,0],
    array[4,3,2,0,0], array[4,3,3,0,0], array[4,3,3,0,0],
    array[4,3,3,1,0], array[4,3,3,1,0], array[4,3,3,2,0],
    array[4,3,3,2,0], array[4,3,3,3,1], array[4,3,3,3,1],
    array[4,3,3,3,2], array[4,3,3,3,2]
  ];
  v_pact_level integer;
  v_pact_count integer;
  v_total integer;
begin
  if p_slot_level is null or p_slot_level < 1 or p_slot_level > 9 then
    return null;
  end if;
  if v_key = 'warlock' then
    v_pact_level := case when v_lvl < 3 then 1 when v_lvl < 5 then 2 when v_lvl < 7 then 3 when v_lvl < 9 then 4 else 5 end;
    v_pact_count := case when v_lvl < 2 then 1 when v_lvl < 11 then 2 when v_lvl < 17 then 3 else 4 end;
    if p_slot_level = v_pact_level then
      return v_pact_count;
    end if;
    return null;
  end if;
  if v_key in ('bard', 'cleric', 'druid', 'sorcerer', 'wizard') then
    v_total := v_full[v_lvl][p_slot_level];
    return case when v_total > 0 then v_total else null end;
  end if;
  if v_key in ('paladin', 'ranger') then
    v_total := v_half[v_lvl][p_slot_level];
    return case when v_total > 0 then v_total else null end;
  end if;
  return null;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.spend_spell_slot(p_character_id uuid, p_level integer, p_total integer, p_spell text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char record;
  v_campaign uuid;
  v_party uuid;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_used integer;
  v_new_used integer;
  v_new_slots jsonb;
  v_stored_used integer;
  v_new_rev integer;
  v_change_id uuid;
  v_ord text;
  v_server_total integer;
begin
  if p_level is null or p_total is null then
    raise exception 'slot level and total are required';
  end if;
  if p_level < 1 or p_level > 9 then
    raise exception 'invalid slot level';
  end if;
  if p_total < 0 then
    raise exception 'invalid slot total';
  end if;
  if p_spell is null or btrim(p_spell) = '' then
    raise exception 'spell is required';
  end if;

  -- Party-first lock order (one protocol): unlocked seat read to
  -- learn the party, party lock, then character lock and seat
  -- recheck. Seated logging must not lock character before party:
  -- story deletion locks campaign/party then waits on characters,
  -- and a story-linked log insert needs the campaign FK lock.
  select party_id into v_party
    from public.characters where id = p_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  if v_party is null then
    raise exception 'character is not at a table';
  end if;
  select active_campaign_id into v_campaign
    from public.parties where id = v_party for update;
  if not found then
    raise exception 'character is not at a table';
  end if;
  select id, party_id, user_id, slots_used, class, level
    into v_char
    from public.characters
    where id = p_character_id
    for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  v_ok := auth.uid() is not null
    and (public.is_admin() or (v_member and (v_dm or v_owner)));
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  -- The client-supplied total is not trusted: derive the total from
  -- the character's class and level on the server and require the
  -- client to agree, so an inflated total cannot bypass the
  -- "no slots left" check.
  v_server_total := public.spell_slot_total(v_char.class, v_char.level, p_level);
  if v_server_total is null then
    raise exception 'this character has no slots at this level';
  end if;
  if p_total is distinct from v_server_total then
    raise exception 'slot total does not match the character';
  end if;

  v_used := coalesce((v_char.slots_used->>p_level::text)::integer, 0);
  if v_used < 0 then
    raise exception 'corrupt slot count';
  end if;
  if v_used >= v_server_total then
    raise exception 'no slots left at this level';
  end if;
  v_new_used := v_used + 1;

  perform set_config('app.slot_change', '1', true);
  update public.characters set
    slots_used = jsonb_set(
      coalesce(slots_used, '{}'::jsonb),
      array[p_level::text],
      to_jsonb(v_new_used),
      true
    ),
    updated_at = now()
    where id = p_character_id
    returning slots_used, revision into v_new_slots, v_new_rev;
  -- A BEFORE UPDATE trigger can suppress an update without raising;
  -- make sure the row actually changed before logging it.
  if not found then
    raise exception 'character update did not apply';
  end if;
  -- Return and log the stored count, not the calculated one: the
  -- stored count must be exactly the prior count plus one.
  v_stored_used := coalesce((v_new_slots->>p_level::text)::integer, 0);
  if v_stored_used <> v_new_used then
    raise exception 'slot count mismatch';
  end if;
  perform set_config('app.slot_change', '', true);

  v_ord := case p_level when 1 then 'st' when 2 then 'nd' when 3 then 'rd' else 'th' end;
  insert into public.character_changes
    (campaign_id, party_id, character_id, kind, detail, amount, source, meta)
    values (
      v_campaign, case when v_campaign is null then v_char.party_id end, p_character_id, 'slot',
      'Cast ' || p_spell || ' (' || p_level::text || v_ord || '-level slot)',
      p_level, 'cast',
      jsonb_build_object('level', p_level, 'spell', p_spell, 'from', v_used, 'to', v_stored_used, 'revision', v_new_rev)
    )
    returning id into v_change_id;
  return jsonb_build_object('change_id', v_change_id, 'revision', v_new_rev, 'used', v_stored_used);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.story_image_public_url(p_owner uuid, p_path text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select case
    when p_path ~ ('^' || p_owner::text || '/(cover|portrait)/[0-9a-f-]{36}\.(jpe?g|png|webp|gif)$')
    then 'https://lstaouwvgalwceswnwvi.supabase.co/storage/v1/object/public/story-images/' || p_path
  end
$function$
;
CREATE OR REPLACE FUNCTION public.sync_campaign_players()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'INSERT' then
    insert into public.campaign_players (campaign_id, user_id, joined_at)
    values (new.campaign_id, new.user_id, new.joined_at)
    on conflict (campaign_id, user_id) do update set left_at = null;
    return new;
  end if;
  if tg_op = 'DELETE' then
    update public.campaign_players
    set left_at = now()
    where campaign_id = old.campaign_id and user_id = old.user_id;
    return old;
  end if;
  return null;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.transfer_party_dm(p_party_id uuid, p_new_dm_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_member_count integer;
  v_party uuid;
  v_current uuid;
begin
  if auth.uid() is null then
    raise exception 'transfer_party_dm requires a signed-in user.';
  end if;
  -- Lock the party row first, the same lock create_party_campaign
  -- takes, so a handover and a start serialize instead of racing.
  select id, active_campaign_id into v_party, v_current
  from public.parties where id = p_party_id for update;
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
  -- Owner sync, current room only (v_current is null when the
  -- party has no current room; then nothing matches, correctly).
  update public.campaigns set owner_id = p_new_dm_id
  where id = v_current and owner_id = auth.uid();
  update public.campaign_members set role = 'player'
  where user_id = auth.uid()
    and role = 'owner'
    and campaign_id = v_current;
  update public.campaign_members set role = 'owner'
  where user_id = p_new_dm_id
    and campaign_id = v_current;
  return true;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.undo_character_change(p_change_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_character_id uuid;
  v_party uuid;
  v_ch record;
  v_char record;
  v_member boolean;
  v_dm boolean;
  v_owner boolean;
  v_ok boolean;
  v_level text;
  v_used integer;
  v_new_rev integer;
  v_flag text;
begin
  -- Party-first lock order: learn character/seat unlocked, lock the
  -- party, then the character (seat recheck), then the log row.
  select character_id into v_character_id
    from public.character_changes where id = p_change_id;
  if not found then
    raise exception 'change not found';
  end if;
  select party_id into v_party
    from public.characters where id = v_character_id;
  if not found then
    raise exception 'character not found';
  end if;
  -- Reject a vaulted character immediately, before any lock: undo
  -- is a seated-only path, and a null seat must never fall through
  -- to a character-first lock.
  if v_party is null then
    raise exception 'character is in the vault; this entry can no longer be undone';
  end if;
  perform 1 from public.parties where id = v_party for update;
  if not found then
    raise exception 'character''s table not found';
  end if;
  select * into v_char
    from public.characters where id = v_character_id for update;
  if not found then
    raise exception 'character not found';
  end if;
  if v_char.party_id is distinct from v_party then
    raise exception 'character just moved; reload and try again';
  end if;

  select * into v_ch
    from public.character_changes where id = p_change_id for update;
  if not found then
    raise exception 'change not found';
  end if;
  if v_ch.undone then
    raise exception 'already undone';
  end if;

  if v_char.campaign_id is distinct from v_ch.campaign_id then
    raise exception 'character has moved table or story; this entry can no longer be undone';
  end if;
  -- Original log audience: revision checks are not authorization.
  -- Between-story entries belong to their originating table;
  -- story-linked entries require access to that story. A null
  -- campaign on both sides does not identify the same table.
  if v_ch.campaign_id is null then
    if v_ch.party_id is null
       or v_ch.party_id is distinct from v_char.party_id
       or (not public.is_admin()
           and public.is_party_member(v_ch.party_id) is not true) then
      raise exception 'not allowed';
    end if;
  elsif not public.is_admin()
        and public.is_campaign_member(v_ch.campaign_id) is not true then
    raise exception 'not allowed';
  end if;

  v_member := public.is_party_member(v_char.party_id);
  v_dm := public.is_party_dm(v_char.party_id) or public.is_admin();
  v_owner := (v_char.user_id = auth.uid());
  if v_ch.kind in ('hp', 'temp_hp', 'xp', 'gold', 'level') then
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and v_dm));
  elsif v_ch.kind in ('item', 'slot', 'cantrip', 'spell', 'ritual') then
    v_ok := auth.uid() is not null
      and (public.is_admin() or (v_member and (v_dm or v_owner)));
  else
    raise exception 'unknown kind: %', v_ch.kind;
  end if;
  if v_ok is not true then
    raise exception 'not allowed';
  end if;

  if v_ch.kind = 'hp' then
    if not (v_ch.meta ? 'hp_from' and v_ch.meta ? 'hp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    if (v_ch.meta ? 'temp_hp_to') <> (v_ch.meta ? 'temp_hp_from') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'temp_hp' then
    if not (v_ch.meta ? 'temp_hp_from' and v_ch.meta ? 'temp_hp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'xp' then
    if not (v_ch.meta ? 'xp_from' and v_ch.meta ? 'xp_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'gold' then
    if not (v_ch.meta ? 'gold_from' and v_ch.meta ? 'gold_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'level' then
    if not (v_ch.meta ? 'level_from' and v_ch.meta ? 'level_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'item' then
    if not (v_ch.meta ? 'inventory_from' and v_ch.meta ? 'inventory_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'slot' then
    if not (v_ch.meta ? 'level' and v_ch.meta ? 'from' and v_ch.meta ? 'to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    if jsonb_typeof(v_ch.meta->'level') <> 'number'
      or (v_ch.meta->>'level')::integer < 1
      or (v_ch.meta->>'level')::integer > 9 then
      raise exception 'malformed undo data';
    end if;
    if jsonb_typeof(v_ch.meta->'from') <> 'number'
      or jsonb_typeof(v_ch.meta->'to') <> 'number'
      or (v_ch.meta->>'from')::integer < 0
      or (v_ch.meta->>'to')::integer < 0
      or (v_ch.meta->>'to')::integer <> (v_ch.meta->>'from')::integer + 1 then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'cantrip' then
    if not (v_ch.meta ? 'spell' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    -- A cantrip changed no character state, so there is nothing to
    -- check or restore beyond the revision below.
  elsif v_ch.kind = 'spell' then
    if not (v_ch.meta ? 'spells_from' and v_ch.meta ? 'spells_to' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
  elsif v_ch.kind = 'ritual' then
    if not (v_ch.meta ? 'spell' and v_ch.meta ? 'revision') then
      raise exception 'malformed undo data';
    end if;
    -- A ritual changed no character state (no slot spent), so there
    -- is nothing to check or restore beyond the revision below.
  end if;

  -- Every entry records the revision it was made at. A cantrip records
  -- the current revision, so the same rule covers it: a move away and
  -- back, or any other change since, rejects the undo.
  if (v_ch.meta->>'revision')::integer is distinct from v_char.revision then
    raise exception 'stale: this character has changed since';
  end if;

  -- The slot kind changes slots_used, so it sets the narrow slot
  -- flag; every other kind sets the general character flag.
  v_flag := case when v_ch.kind = 'slot' then 'app.slot_change' else 'app.character_change' end;
  perform set_config(v_flag, '1', true);
  case v_ch.kind
    when 'hp' then
      if v_char.hp is distinct from (v_ch.meta->>'hp_to')::integer then
        raise exception 'stale: HP has changed since';
      end if;
      if v_ch.meta ? 'temp_hp_to'
        and v_char.temp_hp is distinct from (v_ch.meta->>'temp_hp_to')::integer then
        raise exception 'stale: temp HP has changed since';
      end if;
      update public.characters set
        hp = (v_ch.meta->>'hp_from')::integer,
        temp_hp = case
          when v_ch.meta ? 'temp_hp_from' then (v_ch.meta->>'temp_hp_from')::integer
          else temp_hp end,
        updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'temp_hp' then
      if v_char.temp_hp is distinct from (v_ch.meta->>'temp_hp_to')::integer then
        raise exception 'stale: temp HP has changed since';
      end if;
      update public.characters set
        temp_hp = (v_ch.meta->>'temp_hp_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'xp' then
      if v_char.xp is distinct from (v_ch.meta->>'xp_to')::integer then
        raise exception 'stale: XP has changed since';
      end if;
      update public.characters set
        xp = (v_ch.meta->>'xp_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'gold' then
      if v_char.gold is distinct from (v_ch.meta->>'gold_to')::integer then
        raise exception 'stale: gold has changed since';
      end if;
      update public.characters set
        gold = (v_ch.meta->>'gold_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'level' then
      if v_char.level is distinct from (v_ch.meta->>'level_to')::integer then
        raise exception 'stale: level has changed since';
      end if;
      update public.characters set
        level = (v_ch.meta->>'level_from')::integer, updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'slot' then
      v_level := v_ch.meta->>'level';
      v_used := coalesce((v_char.slots_used->>v_level)::integer, 0);
      if v_used is distinct from (v_ch.meta->>'to')::integer then
        raise exception 'stale: slots have changed since';
      end if;
      update public.characters set
        slots_used = jsonb_set(
          coalesce(slots_used, '{}'::jsonb),
          array[v_level],
          to_jsonb((v_ch.meta->>'from')::integer),
          true
        ),
        updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'item' then
      if v_char.inventory is distinct from (v_ch.meta->>'inventory_to') then
        raise exception 'stale: inventory has changed since';
      end if;
      update public.characters set
        inventory = v_ch.meta->>'inventory_from', updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'cantrip' then
      -- No character state to restore; the entry is only marked undone.
      null;
    when 'spell' then
      if v_char.spells is distinct from (v_ch.meta->>'spells_to') then
        raise exception 'stale: spells have changed since';
      end if;
      update public.characters set
        spells = v_ch.meta->>'spells_from', updated_at = now()
        where id = v_char.id;
      if not found then
        raise exception 'character update did not apply';
      end if;
    when 'ritual' then
      -- No character state to restore; the entry is only marked undone.
      null;
  end case;
  perform set_config(v_flag, '', true);

  select revision into v_new_rev from public.characters where id = v_char.id;
  update public.character_changes set undone = true where id = p_change_id;
  return jsonb_build_object('undone', true, 'revision', v_new_rev);
end;
$function$
;
CREATE OR REPLACE FUNCTION public.validate_combatant_character()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.character_id is not null then
    if not exists (
      select 1 from public.characters
      where id = new.character_id
        and party_id = (select party_id from public.campaigns where id = new.campaign_id)
    ) then
      raise exception 'combatant character must be in the same campaign';
    end if;
  end if;
  return new;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.vault_character_combat(p_character_id uuid, p_campaign_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_char_name text;
  v_char_player text;
  v_char_norm text;
  v_char_first text;
  v_cur_cb uuid;
  v_cur_init integer;
  v_cur_created timestamp with time zone;
  v_cb_hp integer;
  v_next_cb uuid;
  v_cb_ids uuid[];
  v_cb record;
begin
  -- Lock the character row and read its name/player for the
  -- legacy name match. The caller passes the campaign; the match
  -- is scoped to that campaign either way.
  select name, player into v_char_name, v_char_player
  from public.characters where id = p_character_id for update;
  if not found then
    return;
  end if;
  -- Normalize the character's name the way the app does
  -- (normCombatName: lowercase, trim, strip a trailing number),
  -- plus its first word, for matching legacy combatants by name.
  v_char_norm := lower(trim(regexp_replace(coalesce(v_char_name, ''), '\s+\d+$', '')));
  v_char_first := split_part(lower(trim(coalesce(v_char_name, ''))), ' ', 1);
  -- Combat cleanup. Collect every combatant row for this character
  -- in this campaign, locking each as it is read, so a concurrent
  -- combat update cannot make the write-back or the turn
  -- recalculation use stale values. A character can have more than
  -- one combatant row (the app adds by name without preventing
  -- duplicates), so every matching row is handled, not just the
  -- first. That includes legacy rows: combatants.character_id is
  -- nullable, and the app matches older combatants by name when it
  -- is null (party side only, one match or nothing). A legacy row
  -- matches by the app's substring rule: the character's name
  -- contains the combatant's normalized name, or the combatant's
  -- name contains the character's first word, or it is "sylvie"
  -- and this character belongs to Angela; and only when no other
  -- character in the campaign matches the same name by the same
  -- rule, so the function never guesses between two characters
  -- sharing a name.
  -- The name guard (v_char_norm <> '') applies to the legacy branch
  -- only: linked rows match on character_id regardless of the name.
  v_cb_ids := '{}';
  for v_cb in
    select c.id from public.combatants c
    where c.campaign_id = p_campaign_id
      and (
        c.character_id = p_character_id
        or (
          c.character_id is null
          and c.side = 'party'
          and v_char_norm <> ''
          and lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) <> ''
          and (
            position(lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) in lower(trim(v_char_name))) > 0
            or position(v_char_first in lower(trim(regexp_replace(c.name, '\s+\d+$', '')))) > 0
            or (lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) = 'sylvie' and v_char_player = 'angela')
          )
          and not exists (
            select 1 from public.characters o
            where o.campaign_id = p_campaign_id
              and o.id <> p_character_id
              and trim(coalesce(o.name, '')) <> ''
              and (
                position(lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) in lower(trim(o.name))) > 0
                or position(split_part(lower(trim(o.name)), ' ', 1) in lower(trim(regexp_replace(c.name, '\s+\d+$', '')))) > 0
                or (lower(trim(regexp_replace(c.name, '\s+\d+$', ''))) = 'sylvie' and o.player = 'angela')
              )
          )
        )
      )
    for update
  loop
    v_cb_ids := v_cb_ids || v_cb.id;
  end loop;
  select current_combatant_id into v_cur_cb from public.battle_state
  where campaign_id = p_campaign_id for update;
  -- HP to write back: the first combatant in the app's turn order
  -- (initiative desc, created_at asc, id asc), so the write-back
  -- picks the same combatant the app considers current.
  -- The tracker is the source of truth for HP while a combatant
  -- exists, so skipping the write-back would lose the damage
  -- taken in combat when the character goes to the vault. Only HP
  -- is written back: combatants carry no temp HP, and the app's
  -- own write-back patches HP only.
  select hp into v_cb_hp from public.combatants
  where id = any(v_cb_ids)
    and hp is not null
  order by initiative desc, created_at asc, id asc limit 1;
  -- Initiative of the combatant holding the current turn, if one
  -- of this character's combatants holds it, plus when it was
  -- added (the tie-break).
  select initiative, created_at into v_cur_init, v_cur_created from public.combatants
  where id = any(v_cb_ids)
    and id = v_cur_cb;
  -- Remove every combatant row for this character in the
  -- campaign. The character row itself is never deleted, so the
  -- history logs (character_changes and dm_events) stay valid.
  delete from public.combatants
  where id = any(v_cb_ids);
  -- If one of them held the current turn, pass it to the next
  -- fighter in initiative order (wrapping to the first), or clear
  -- it when none remain. Otherwise battle_state points at a
  -- deleted combatant, no one is highlighted as current, and Next
  -- Turn skips the first remaining fighter. The turn order is the
  -- shared rule with the app: initiative desc, then created_at
  -- asc (added earlier goes first on a tie), then id asc. The
  -- app's combatant queries use the same order, so a tied fighter
  -- is never skipped and the "next" pick matches what the app
  -- displays. Change one, change both.
  if v_cur_init is not null then
    select id into v_next_cb from public.combatants
    where campaign_id = p_campaign_id
      and (initiative < v_cur_init
           or (initiative = v_cur_init and created_at > v_cur_created)
           or (initiative = v_cur_init and created_at = v_cur_created and id > v_cur_cb))
    order by initiative desc, created_at asc, id asc limit 1 for update;
    if v_next_cb is null then
      select id into v_next_cb from public.combatants
      where campaign_id = p_campaign_id
      order by initiative desc, created_at asc, id asc limit 1 for update;
    end if;
    update public.battle_state
    set current_combatant_id = v_next_cb, updated_at = now()
    where campaign_id = p_campaign_id;
  end if;
  -- Write the combat HP back first, under the character_change
  -- flag (which permits hp). This is a separate update from the
  -- vault move, because the move flag's allowlist excludes hp:
  -- for a caller recognized as owner only by campaigns.owner_id
  -- (not a campaign_members owner/dm), a combined update would be
  -- rejected by the stat-change trigger. The revision bumps on
  -- each update via the characters_bump_revision trigger, so a
  -- stale app write fails clean and reloads instead of
  -- overwriting the write-back.
  if v_cb_hp is not null then
    perform set_config('app.character_change', '1', true);
    update public.characters set hp = v_cb_hp, updated_at = now()
    where id = p_character_id;
    perform set_config('app.character_change', '', true);
  end if;
end;
$function$
;
CREATE OR REPLACE FUNCTION public.vote_to_kick(p_party_id uuid, p_target_user_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;

-- 03_auth_users
-- fake users, password CloneTest123! (clone only)
insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,email_change_token_new,email_change)
values ('00000000-0000-0000-0000-000000000000','b9544048-5add-48bf-b465-24cd339c5bb0','authenticated','authenticated','clone-nathan@example.com',extensions.crypt('CloneTest123!',extensions.gen_salt('bf')),now(),'{"provider":"email","providers":["email"]}','{}',now(),now(),'','','','')
on conflict (id) do nothing;
insert into auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
values ('b9544048-5add-48bf-b465-24cd339c5bb0','b9544048-5add-48bf-b465-24cd339c5bb0',jsonb_build_object('sub','b9544048-5add-48bf-b465-24cd339c5bb0','email','clone-nathan@example.com','email_verified',true),'email',now(),now(),now())
on conflict do nothing;
insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,email_change_token_new,email_change)
values ('00000000-0000-0000-0000-000000000000','3872e26d-70db-400d-a1cc-126d91e80654','authenticated','authenticated','clone-angela@example.com',extensions.crypt('CloneTest123!',extensions.gen_salt('bf')),now(),'{"provider":"email","providers":["email"]}','{}',now(),now(),'','','','')
on conflict (id) do nothing;
insert into auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
values ('3872e26d-70db-400d-a1cc-126d91e80654','3872e26d-70db-400d-a1cc-126d91e80654',jsonb_build_object('sub','3872e26d-70db-400d-a1cc-126d91e80654','email','clone-angela@example.com','email_verified',true),'email',now(),now(),now())
on conflict do nothing;
insert into auth.users (instance_id,id,aud,role,email,encrypted_password,email_confirmed_at,raw_app_meta_data,raw_user_meta_data,created_at,updated_at,confirmation_token,recovery_token,email_change_token_new,email_change)
values ('00000000-0000-0000-0000-000000000000','91918c14-5d6c-4891-b111-4883b56329e7','authenticated','authenticated','clone-rick@example.com',extensions.crypt('CloneTest123!',extensions.gen_salt('bf')),now(),'{"provider":"email","providers":["email"]}','{}',now(),now(),'','','','')
on conflict (id) do nothing;
insert into auth.identities (provider_id,user_id,identity_data,provider,last_sign_in_at,created_at,updated_at)
values ('91918c14-5d6c-4891-b111-4883b56329e7','91918c14-5d6c-4891-b111-4883b56329e7',jsonb_build_object('sub','91918c14-5d6c-4891-b111-4883b56329e7','email','clone-rick@example.com','email_verified',true),'email',now(),now(),now())
on conflict do nothing;

-- 04_data
insert into public."admins" select * from jsonb_populate_recordset(null::public."admins", $clonejson$[{"user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-11-28T02:21:27.9066+00:00"}]$clonejson$::jsonb);
insert into public."ai_connections" select * from jsonb_populate_recordset(null::public."ai_connections", $clonejson$[{"id": "a6bbec01-1e34-4a9a-b579-fd1e12087c81", "api_key": null, "enabled": true, "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "provider": "gemini", "daily_cap": 500, "created_at": "2026-12-01T04:24:55.92836+00:00", "updated_at": "2026-12-02T03:51:25.743167+00:00", "allow_images": false, "vault_secret_id": null}]$clonejson$::jsonb);
insert into public."ai_usage_log" select * from jsonb_populate_recordset(null::public."ai_usage_log", $clonejson$[{"id": "508ecf6c-2136-485a-9188-030c35cd9eab", "action": "generate", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-08T19:01:24.945125+00:00"}, {"id": "69ebad42-9688-4e03-a551-a6dd307896a6", "action": "generate", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-08T19:02:49.388685+00:00"}, {"id": "d969ad65-6e55-445f-ae82-f08a42ead555", "action": "generate", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-08T19:09:02.127244+00:00"}, {"id": "0099ef2c-e9ba-4593-89ec-e344cc3fd77f", "action": "generate", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-08T19:09:36.773542+00:00"}, {"id": "c2a831fc-b0b1-44a3-9edf-747d8a7e6334", "action": "generate", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-08T19:30:27.041143+00:00"}, {"id": "f4729121-9e44-461b-9c4e-b4921da88448", "action": "generate", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-08T19:30:59.585328+00:00"}, {"id": "51f31414-a232-4451-ba20-dff700a26b2c", "action": "generate", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-08T19:31:09.16064+00:00"}]$clonejson$::jsonb);
insert into public."area_markers" select * from jsonb_populate_recordset(null::public."area_markers", $clonejson$[{"id": "bb5a664f-784d-4e33-be6a-eb4ff242c2ee", "kind": "player", "label": "Milo", "grid_x": 285, "grid_y": 185, "created_at": "2026-11-23T08:22:15.599625+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}, {"id": "3d80257c-0851-43b6-85bb-986eaa604d15", "kind": "player", "label": "Sylvie", "grid_x": 305, "grid_y": 195, "created_at": "2026-11-23T08:22:15.599625+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}, {"id": "57e1bffa-70f4-4524-b703-9988990f4be9", "kind": "npc", "label": "Liora", "grid_x": 275, "grid_y": 205, "created_at": "2026-11-23T08:22:15.599625+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}, {"id": "23632ae0-650f-4063-9384-72c1b7c516d8", "kind": "npc", "label": "Finn", "grid_x": 295, "grid_y": 215, "created_at": "2026-11-23T08:22:15.599625+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}, {"id": "5381959c-3c08-4a43-bde5-9cc50bf398e8", "kind": "npc", "label": "Bram", "grid_x": 285, "grid_y": 225, "created_at": "2026-11-23T08:22:15.599625+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}, {"id": "8fbae83e-ca8b-4672-9098-7f994fb16aca", "kind": "npc", "label": "Dain", "grid_x": 225, "grid_y": 305, "created_at": "2026-11-23T08:22:15.599625+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}, {"id": "0f24d6a3-02c5-4326-ba08-dd1be49fd732", "kind": "npc", "label": "Ferol", "grid_x": 225, "grid_y": 325, "created_at": "2026-11-23T08:22:15.599625+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}]$clonejson$::jsonb);
insert into public."battle_state" select * from jsonb_populate_recordset(null::public."battle_state", $clonejson$[{"id": 1, "round": 2, "updated_at": "2026-11-22T03:49:59.001091+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/couples-dnd-hub/assets/area-forest-road.jpg", "current_combatant_id": null}, {"id": 805283336, "round": 1, "updated_at": "2026-11-30T05:43:31.370031+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b", "area_map_url": null, "current_combatant_id": null}, {"id": 278823183, "round": 1, "updated_at": "2026-12-04T02:36:59.151582+00:00", "campaign_id": "d322193f-0dc9-4100-869d-e0f9c6f25aae", "area_map_url": null, "current_combatant_id": null}, {"id": 370105276, "round": 1, "updated_at": "2026-12-05T06:29:09.390925+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "current_combatant_id": null}]$clonejson$::jsonb);
insert into public."campaign_members" select * from jsonb_populate_recordset(null::public."campaign_members", $clonejson$[{"role": "owner", "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "joined_at": "2026-11-27T09:36:42.308243+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"role": "player", "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "joined_at": "2026-11-28T01:12:17.592478+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"role": "owner", "user_id": "91918c14-5d6c-4891-b111-4883b56329e7", "joined_at": "2026-12-03T15:32:18.913798+00:00", "campaign_id": "d322193f-0dc9-4100-869d-e0f9c6f25aae"}, {"role": "owner", "user_id": "91918c14-5d6c-4891-b111-4883b56329e7", "joined_at": "2026-12-03T15:34:46.752438+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"role": "player", "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "joined_at": "2026-12-06T05:38:46.931237+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"role": "player", "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "joined_at": "2026-12-05T06:29:08.012417+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"role": "owner", "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "joined_at": "2026-12-06T03:18:38.865649+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}]$clonejson$::jsonb);
insert into public."campaign_players" select * from jsonb_populate_recordset(null::public."campaign_players", $clonejson$[{"left_at": null, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "joined_at": "2026-11-27T09:36:42.308243+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"left_at": null, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "joined_at": "2026-11-28T01:12:17.592478+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"left_at": null, "user_id": "91918c14-5d6c-4891-b111-4883b56329e7", "joined_at": "2026-12-03T15:32:18.913798+00:00", "campaign_id": "d322193f-0dc9-4100-869d-e0f9c6f25aae"}, {"left_at": null, "user_id": "91918c14-5d6c-4891-b111-4883b56329e7", "joined_at": "2026-12-03T14:14:00.969478+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"left_at": "2026-12-05T01:01:16.356037+00:00", "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "joined_at": "2026-11-30T05:43:29.455957+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"left_at": null, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "joined_at": "2026-12-05T06:29:08.012417+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"left_at": null, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "joined_at": "2026-12-05T06:29:08.012417+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"left_at": null, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "joined_at": "2026-11-30T05:43:29.455957+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}]$clonejson$::jsonb);
insert into public."campaigns" select * from jsonb_populate_recordset(null::public."campaigns", $clonejson$[{"id": "d322193f-0dc9-4100-869d-e0f9c6f25aae", "name": "The Toll at Hollow Creek", "owner_id": "91918c14-5d6c-4891-b111-4883b56329e7", "party_id": "529097b7-ba14-4741-9cab-cfcf881d892f", "is_public": false, "join_code": null, "categories": [], "created_at": "2026-12-03T15:32:18.913798+00:00", "starter_id": null, "completed_at": null}, {"id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b", "name": "new test", "owner_id": "91918c14-5d6c-4891-b111-4883b56329e7", "party_id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "is_public": true, "join_code": "1234", "categories": [], "created_at": "2026-11-30T05:43:29.455957+00:00", "starter_id": null, "completed_at": null}, {"id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "name": "Couples Campaign", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "party_id": "a84ec9c9-d441-4c10-87bc-f6ca78aff690", "is_public": false, "join_code": "Play together", "categories": [], "created_at": "2026-11-27T08:04:05.251525+00:00", "starter_id": "frozen-sick", "completed_at": "2026-12-05T03:34:12.612978+00:00"}, {"id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "name": "Dragon of Icespire Peak", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "party_id": "a84ec9c9-d441-4c10-87bc-f6ca78aff690", "is_public": false, "join_code": null, "categories": [], "created_at": "2026-12-05T06:29:08.012417+00:00", "starter_id": "icespire-peak", "completed_at": null}]$clonejson$::jsonb);
insert into public."character_changes" select * from jsonb_populate_recordset(null::public."character_changes", $clonejson$[{"id": "8ea85590-f8eb-4557-bc74-508a5eaac1eb", "kind": "hp", "meta": {"hp_to": 9, "hp_from": 11, "revision": 2}, "amount": -2, "detail": "Log: HP 11 \u2192 9", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T00:52:22.681944+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "6506dca3-eaf4-4ccd-bd9e-1579326defe4", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 9, "revision": 3}, "amount": 2, "detail": "Log: HP 9 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T00:52:57.073075+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "0faf0ebb-2699-4491-bbec-68291cb26c30", "kind": "xp", "meta": {"xp_to": 50, "xp_from": 0, "revision": 4}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T00:54:33.676542+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "7ae452ed-25ea-4611-8e63-d9bddec0a7ce", "kind": "gold", "meta": {"gold_to": 26, "revision": 5, "gold_from": 16}, "amount": 10, "detail": "Log: +10 gold", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T00:55:34.080571+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "3a4fa610-b337-44ef-99e4-33153bb1c4cc", "kind": "item", "meta": {"revision": 6, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes"}, "amount": null, "detail": "Log: gained Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T00:56:18.609949+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "89693b2d-d3dc-4446-9406-639f82fd5b7a", "kind": "hp", "meta": {"hp_to": 0, "hp_from": 11, "revision": 7}, "amount": -11, "detail": "Log: HP 11 \u2192 0", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T00:57:02.181247+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "897d7fce-ac2b-4101-9d22-5dcd2b03abf9", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 0, "revision": 8}, "amount": 11, "detail": "Log: HP 0 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T00:57:49.240009+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "80d762f2-6ca2-4b60-94d6-c2a969d4b2e6", "kind": "xp", "meta": {"xp_to": 350, "xp_from": 50, "revision": 9}, "amount": 300, "detail": "Log: +300 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T00:58:14.794266+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "dbc0df4f-0128-4849-aaa5-a659c5ca69fd", "kind": "level", "meta": {"level_to": 2, "revision": 10, "level_from": 1}, "amount": 2, "detail": "Log: level \u2192 2", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:00:21.807302+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "5668b728-d670-49cb-90c4-47615ea2873b", "kind": "item", "meta": {"revision": 11, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch"}, "amount": null, "detail": "Log: lost Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:05:04.591083+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "6bcba049-146a-400f-8086-cce64ce8e2ea", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 14}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:17:38.638746+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "ccc1ae79-4f9b-4ab9-a17b-b112267b5c33", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 15}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:18:56.422686+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "8dd70de7-b519-43ab-85d3-1bfcf80865cd", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 16}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:20:15.181459+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "baa12762-49a7-44a5-8903-70747e669d8a", "kind": "xp", "meta": {"xp_to": 400, "xp_from": 350, "revision": 17}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:22:40.409791+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "0769328c-44e6-4761-8e8f-441181d63f4a", "kind": "gold", "meta": {"gold_to": 36, "revision": 18, "gold_from": 26}, "amount": 10, "detail": "Log: +10 gold", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:23:51.961866+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "b03d96e9-32f2-47e4-91f3-f47d7ebca2ea", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 19}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:25:11.149456+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "3dd19f44-4860-4f4f-a87f-80d396637e1e", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 20}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:27:14.115384+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "1d0d3fce-0a7e-4fa8-b1dc-543eb6344ede", "kind": "xp", "meta": {"xp_to": 450, "xp_from": 400, "revision": 21}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:28:06.23375+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "94993d12-f009-464e-bc10-a42bc50b0dac", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 22}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:28:41.125565+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "d52b3137-0a51-4d92-adfa-c64b0d0edbb7", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 23}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:29:36.025817+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "7954a9d7-d93c-49c6-848d-8c5122a45b51", "kind": "item", "meta": {"revision": 24, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes"}, "amount": null, "detail": "Log: gained Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:30:36.989455+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "2e4e49a8-dbab-41f2-bb1b-c80b4d71fc4f", "kind": "item", "meta": {"revision": 25, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch"}, "amount": null, "detail": "Log: lost Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:31:16.132074+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "09cca7fa-4a78-46fe-957c-584b9e71ba9d", "kind": "item", "meta": {"revision": 26, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes"}, "amount": null, "detail": "Log: gained Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:31:52.847792+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "f0af3399-40e0-4d4c-a65e-5f682fb897d5", "kind": "item", "meta": {"revision": 27, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch"}, "amount": null, "detail": "Log: lost Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:32:55.20952+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "1771c95c-f811-4283-850f-752f4deba9d0", "kind": "hp", "meta": {"hp_to": 0, "hp_from": 11, "revision": 28}, "amount": -11, "detail": "Log: HP 11 \u2192 0", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:33:31.301462+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "8c782404-6f44-43ee-931d-8b6d72680852", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 0, "revision": 29}, "amount": 11, "detail": "Log: HP 0 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:34:27.077497+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "5b65d01a-8e81-452c-b5d8-c01ae8472a16", "kind": "item", "meta": {"revision": 30, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes"}, "amount": null, "detail": "Log: gained Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:38:10.095999+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "e6b4f8c3-c255-412d-8d71-32059d0c7222", "kind": "item", "meta": {"revision": 31, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch"}, "amount": null, "detail": "Log: lost Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:39:01.450673+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "98137d0e-17c0-4eda-bf2d-182e9822f72f", "kind": "item", "meta": {"revision": 32, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes"}, "amount": null, "detail": "Log: gained Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:39:38.850696+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "8c98922b-4996-4d93-8488-c6e287d2e482", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 33}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:40:19.952708+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "91a707bd-4069-4f71-b5a0-5d57572ef7f3", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 34}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:40:59.382175+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "3fbe6721-d824-4ff4-a672-87dc823665ca", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 35}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:42:00.268825+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "bdf015ce-e239-411f-af76-0d7712c0abad", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 36}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:42:36.94258+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "08ca3c60-f28f-44ec-aaf9-e14eabb8928b", "kind": "item", "meta": {"revision": 37, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch"}, "amount": null, "detail": "Log: lost Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T01:43:25.20302+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "ab72757d-533b-4834-bf7b-64c883b86b3f", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 38}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:01:59.857533+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "a99cfc25-f3eb-4fcd-a5df-be9f853736b7", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 39}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:02:51.200458+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "5e7dac36-a932-429b-bf84-a12b6f1ff45e", "kind": "xp", "meta": {"xp_to": 500, "xp_from": 450, "revision": 40}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:03:41.736482+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "6d8d9c2b-bac6-41f6-826b-a66f6b845fe0", "kind": "gold", "meta": {"gold_to": 46, "revision": 41, "gold_from": 36}, "amount": 10, "detail": "Log: +10 gold", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:04:11.970463+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "f1ba039d-6161-44a6-b706-0e88a08dceb3", "kind": "item", "meta": {"revision": 42, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes"}, "amount": null, "detail": "Log: gained Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:05:41.470855+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "17252326-faa7-4115-8e48-538c0830e2e8", "kind": "item", "meta": {"revision": 43, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch"}, "amount": null, "detail": "Log: lost Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:07:14.412821+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "f05d21a5-1653-475a-9c1c-e26b4a38f99e", "kind": "hp", "meta": {"hp_to": 0, "hp_from": 11, "revision": 44}, "amount": -11, "detail": "Log: HP 11 \u2192 0", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:07:41.05003+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "eeaa9774-0ef9-4a86-9fb9-77720cfa182b", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 0, "revision": 45}, "amount": 11, "detail": "Log: HP 0 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:08:15.117522+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "4ef1a15a-60cd-4f69-b4af-b81701b0ea2a", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 46}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:15:50.160606+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "0527d177-2930-440c-957f-0114c0d767d5", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 47}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:16:46.057116+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "b77959ad-98b8-4eb5-b2ef-701ac21ceeda", "kind": "gold", "meta": {"gold_to": 56, "revision": 48, "gold_from": 46}, "amount": 10, "detail": "Log: +10 gold", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:17:18.480769+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "b732a3aa-6de0-4f6b-ac1f-4c9871815868", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 11, "revision": 49}, "amount": 0, "detail": "Battle: HP 11 \u2192 11", "source": "battle", "undone": false, "party_id": null, "created_at": "2026-12-03T02:18:07.352258+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "d9dfc04e-87ea-4a77-856e-369b58fcfbcd", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 50}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:30:42.534443+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "fa6010e6-5ec4-431d-8041-5a42c3730742", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 51}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:31:21.295915+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "8d4e8c36-3a48-4e05-aeeb-468639bedfbc", "kind": "xp", "meta": {"xp_to": 550, "xp_from": 500, "revision": 52}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:32:21.041203+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "829b6d0c-0064-43f8-89bf-f79aef366cb8", "kind": "gold", "meta": {"gold_to": 66, "revision": 53, "gold_from": 56}, "amount": 10, "detail": "Log: +10 gold", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:33:22.305647+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "adcf4a8c-e367-47da-b646-235600303027", "kind": "item", "meta": {"revision": 54, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes"}, "amount": null, "detail": "Log: gained Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:34:08.126357+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "d861233d-8f83-4e19-9354-1ef9d03ef1b1", "kind": "item", "meta": {"revision": 55, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nTest Torch"}, "amount": null, "detail": "Log: lost Test Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:34:54.173776+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "6d7a656b-74a2-4e49-9404-eb76c2b0c4df", "kind": "hp", "meta": {"hp_to": 0, "hp_from": 11, "revision": 56}, "amount": -11, "detail": "Log: HP 11 \u2192 0", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:35:22.725977+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "9b31d511-698d-4fb2-9c5f-7e633ba279bb", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 0, "revision": 57}, "amount": 11, "detail": "Log: HP 0 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T02:36:03.219806+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "522d2a21-1d94-4cc6-bfdf-eb3229d87eee", "kind": "xp", "meta": {"xp_to": 600, "xp_from": 550, "revision": 58}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:02:50.441634+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "bd3663f3-df98-4ace-9b5f-f908ec0f40be", "kind": "gold", "meta": {"gold_to": 76, "revision": 59, "gold_from": 66}, "amount": 10, "detail": "Log: +10 gold", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:03:37.681793+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "1eee3c93-6388-429e-bf8b-dcb8b43bcca6", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 60}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:04:26.887418+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "fdf12b31-abce-4fed-95e4-950e27ce2e88", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 61}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:05:10.976129+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "ab3559e5-930c-405d-a510-a31ce5fef80f", "kind": "item", "meta": {"revision": 62, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nDemo Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes"}, "amount": null, "detail": "Log: gained Demo Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:06:01.697258+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "4ff9bb08-ad9e-44e6-9aa9-94e60477e765", "kind": "xp", "meta": {"xp_to": 650, "xp_from": 600, "revision": 63}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:31:38.30233+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "039f4e68-0f68-4748-8a26-8d713c4721c8", "kind": "xp", "meta": {"xp_to": 700, "xp_from": 650, "revision": 64}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:32:58.157061+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "0835e1c8-ee60-454e-a81f-a0dbe5135dde", "kind": "xp", "meta": {"xp_to": 750, "xp_from": 700, "revision": 65}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:34:24.648115+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "fa4d6db3-5e86-4a7a-aa09-0cc8cc9e967f", "kind": "xp", "meta": {"xp_to": 800, "xp_from": 750, "revision": 66}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T03:36:32.626782+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "8bdec4ca-ed81-4649-b10b-47641009a5ce", "kind": "xp", "meta": {"xp_to": 850, "xp_from": 800, "revision": 67}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:18:21.516911+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "ae23c630-044b-45bb-b093-fdec22a7beaf", "kind": "xp", "meta": {"xp_to": 900, "xp_from": 850, "revision": 68}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:24:22.554793+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "a18eb746-2a8d-4a93-a638-2e42fbc5abb2", "kind": "gold", "meta": {"gold_to": 86, "revision": 69, "gold_from": 76}, "amount": 10, "detail": "Log: +10 gold", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:24:45.502699+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "29f411c9-6458-484c-bd91-aaf46e170b67", "kind": "hp", "meta": {"hp_to": 8, "hp_from": 11, "revision": 70}, "amount": -3, "detail": "Log: HP 11 \u2192 8", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:25:14.218323+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "7b84b217-bc5c-4fc6-8966-6920350b85ea", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 8, "revision": 71}, "amount": 3, "detail": "Log: HP 8 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:25:35.554858+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "136c677b-03e4-4266-beff-c7ab906a1f08", "kind": "item", "meta": {"revision": 72, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nDemo Torch\nDemo Torch", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nDemo Torch"}, "amount": null, "detail": "Log: gained Demo Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:26:04.180359+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "c61b3afd-5563-4522-a8e7-031ca18e06f6", "kind": "hp", "meta": {"hp_to": 0, "hp_from": 11, "revision": 73}, "amount": -11, "detail": "Log: HP 11 \u2192 0", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:26:27.010123+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "27359502-ae77-438a-8b28-5ecbead58de9", "kind": "item", "meta": {"revision": 76, "inventory_to": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "inventory_from": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes\nDemo Torch\nDemo Torch"}, "amount": null, "detail": "Log: lost Demo Torch", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:28:33.130624+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "21ab5e87-fb37-4463-8306-eda829550fa9", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 0, "revision": 74}, "amount": 11, "detail": "Log: HP 0 \u2192 11", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:26:51.253853+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "74e21aaf-fddd-4699-a60d-cfcee7c5d902", "kind": "level", "meta": {"level_to": 3, "revision": 75, "level_from": 2}, "amount": 3, "detail": "Log: level \u2192 3", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:27:15.506262+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "fa706187-ce12-42f9-9dfb-ff6fbfe4eeb2", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 11, "revision": 77}, "amount": 0, "detail": "Battle: HP 11 \u2192 11", "source": "battle", "undone": false, "party_id": null, "created_at": "2026-12-03T04:28:49.843614+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "01044a0e-f713-4e37-be13-d54005eca36d", "kind": "xp", "meta": {"xp_to": 950, "xp_from": 900, "revision": 78}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:45:25.782883+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "dd37997e-4947-46e4-9063-6a72f6f030eb", "kind": "level", "meta": {"level_to": 4, "revision": 79, "level_from": 3}, "amount": 4, "detail": "Log: level \u2192 4", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T04:49:43.886966+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "de432418-5dff-428b-89d2-07d2c3fdb624", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 11, "revision": 80}, "amount": 0, "detail": "Battle: HP 11 \u2192 11", "source": "battle", "undone": false, "party_id": null, "created_at": "2026-12-03T04:55:49.047709+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "0fdefc98-24ab-43f3-aff1-9058668b9adc", "kind": "hp", "meta": {"hp_to": 11, "hp_from": 11, "revision": 81}, "amount": 0, "detail": "Battle: HP 11 \u2192 11", "source": "battle", "undone": false, "party_id": null, "created_at": "2026-12-03T04:56:59.949246+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "e5b55cae-c91a-4a18-a201-bdbf0ce02ab9", "kind": "xp", "meta": {"xp_to": 1000, "xp_from": 950, "revision": 82}, "amount": 50, "detail": "Log: +50 XP", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T05:55:08.880921+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}, {"id": "5adf2f84-e510-4243-92a0-c4595af169ad", "kind": "level", "meta": {"level_to": 5, "revision": 83, "level_from": 4}, "amount": 5, "detail": "Log: level \u2192 5", "source": "log", "undone": false, "party_id": null, "created_at": "2026-12-03T05:57:38.361933+00:00", "campaign_id": "6d6d6b13-8ddd-4c67-bd05-0d9d7d529e5a", "character_id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82"}]$clonejson$::jsonb);
insert into public."characters" select * from jsonb_populate_recordset(null::public."characters", $clonejson$[{"ac": 16, "hp": 21, "id": "4659762c-c5e2-4872-8150-efdce56db170", "xp": 711, "cha": 14, "con": 18, "dex": 20, "int": 16, "str": 7, "wis": 14, "gold": 414, "name": "Milo Thornwhistle", "race": "Halfling (Lightfoot)", "bonds": null, "class": "Rogue", "flaws": null, "level": 2, "notes": "Left his old crew after a job went wrong, trying to go straight. Bren covered for him.", "ideals": null, "max_hp": 21, "player": "nathan", "skills": "Perception\nInvestigation\nDeception\nAcrobatics\nSleight of Hand\nStealth", "spells": null, "status": "approved", "attacks": "Shortsword, +7, 1d6+5 piercing\nShortbow, +7, 1d6+5 piercing\nDagger, +7, 1d4+5 piercing\nSilvered dagger, +7, 1d4+5 piercing", "temp_hp": null, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "features": "Expertise (Sleight of Hand, Stealth)\nSneak Attack\nThieves' Cant\nCunning Action", "party_id": "a84ec9c9-d441-4c10-87bc-f6ca78aff690", "revision": 3, "alignment": null, "dismissed": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/milo.jpg", "inventory": "Leather armor\nShortsword\nShortbow\n20 Arrows\nQuiver\nDaggers x4\nSilvered dagger\nThieves' tools (2 sets)\nBurglar's pack\nCrowbar\nRope\n2 Pouches\nTraveler's clothes\nDark cloak\nPouch of dried lavender\nHealing potion x3\nPotion of Enlargement\nPotion of Climbing\nK's note\nScholar's pages\nFerol's healer's bundle (dried herbs)\nHalf-full waterskin\nskinning knife\n1 fur\nCart and draft horse\nWooden wands x2", "join_mode": null, "spellbook": null, "background": "Criminal", "slots_used": {}, "updated_at": "2026-12-07T06:58:50+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "hit_dice_used": null, "personality_traits": null, "death_save_failures": null, "death_save_successes": null}, {"ac": 15, "hp": 11, "id": "fff652dd-acf6-4247-9ecb-13fd8321f732", "xp": 0, "cha": 5, "con": 13, "dex": 17, "int": 9, "str": 11, "wis": 16, "gold": 22, "name": "Faelar Galanodel", "race": "Elf", "bonds": "", "class": "Ranger", "flaws": "", "level": 1, "notes": "", "ideals": "", "max_hp": 11, "player": "vault-da97a43e", "skills": "Animal Handling\nInvestigation\nPerception\nPersuasion", "spells": "1st: Animal Friendship\n1st: Jump\n1st: Hunter's Mark (Favored Enemy, always prepared)", "status": "approved", "attacks": "Scimitar, +5, 1d6+3 slashing\nShortsword, +5, 1d6+3 piercing\nLongbow, +5, 1d8+3 piercing", "temp_hp": null, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "features": "Spellcasting\nFavored Enemy\nWeapon Mastery\nLucky", "party_id": null, "revision": 0, "alignment": "Chaotic Neutral", "dismissed": false, "image_url": null, "inventory": "Studded Leather Armor\nScimitar\nShortsword\nLongbow\n20 Arrows\nQuiver\nDruidic Focus (sprig of mistletoe)\nExplorer's Pack\nNavigator's Tools\n2 Pouches\nTraveler's Clothes", "join_mode": null, "spellbook": "1st: Animal Friendship\n1st: Jump\n1st: Hunter's Mark (Favored Enemy, always prepared)", "background": "Merchant", "slots_used": {}, "updated_at": "2026-12-03T22:26:18.196+00:00", "campaign_id": null, "hit_dice_used": null, "personality_traits": "", "death_save_failures": null, "death_save_successes": null}, {"ac": 13, "hp": 17, "id": "0f2f77ee-3ae6-4187-afd1-27653bf64343", "xp": 711, "cha": 17, "con": 14, "dex": 15, "int": 12, "str": 8, "wis": 10, "gold": 19, "name": "Sylvara Dawnmere", "race": "Half-elf", "bonds": null, "class": "Bard", "flaws": null, "level": 2, "notes": "Sylvara 'Sylvie' Dawnmere is a half-elf bard and lore keeper with long red hair, green clothing, and luminous green runes that swirl when she casts. She joined Milo and the party in Riverton. She offers healing, lore, and song as they travel south to Riverton with Ferol, the carved stones returned to their ring in the chamber beneath the ruins. The guide Emric is still missing; his trail was found heading east into the hills. At level 3 she will join the College of Lore.\n\nNickname: Sylvie.", "ideals": null, "max_hp": 17, "player": "angela", "skills": "Arcana\nHistory\nInvestigation\nMedicine\nPerception\nPerformance\nPersuasion", "spells": "Cantrips: Vicious Mockery, Minor Illusion\n1st level: Healing Word, Cure Wounds, Faerie Fire, Dissonant Whispers, Heroism", "status": "approved", "attacks": "Rapier, +4, 1d8+2 piercing\nDagger, +4, 1d4+2 piercing", "temp_hp": null, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "features": "Darkvision\nFey Ancestry\nSkill Versatility\nBardic Inspiration (d6)\nJack of All Trades\nSong of Rest (d6)\nSpellcasting", "party_id": "a84ec9c9-d441-4c10-87bc-f6ca78aff690", "revision": 3, "alignment": "Neutral Good", "dismissed": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/sylvie.jpg", "inventory": "rapier\ndagger\nleather armor\nlyre\nscholar's pack\nhealer's kit\ncomponent pouch\njournal\nink and quill\nsmall knife\nbelt pouch\nheavy wool cloak\nshortbow\nquiver with 10 arrows", "join_mode": null, "spellbook": "Cantrips: Vicious Mockery, Minor Illusion\n1st level: Healing Word, Cure Wounds, Faerie Fire, Dissonant Whispers, Heroism", "background": "Sage", "slots_used": {}, "updated_at": "2026-11-23T05:13:00+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "hit_dice_used": null, "personality_traits": null, "death_save_failures": null, "death_save_successes": null}, {"ac": 16, "hp": 11, "id": "2a1861fc-cfc3-4e3f-aa8c-8360f6939e82", "xp": 1000, "cha": 11, "con": 16, "dex": 17, "int": 8, "str": 12, "wis": 16, "gold": 86, "name": "Borg Wolfmaw", "race": "Half-Orc", "bonds": "", "class": "Monk", "flaws": "", "level": 5, "notes": "", "ideals": "", "max_hp": 11, "player": "crazeynate", "skills": "Insight\nStealth\nSleight of Hand", "spells": "", "status": "approved", "attacks": "Spear, +3, 1d6+1 piercing\nDagger, +5, 1d4+3 piercing", "temp_hp": null, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "features": "Martial Arts\nUnarmored Defense\nAlert", "party_id": null, "revision": 87, "alignment": "Lawful Evil", "dismissed": false, "image_url": "https://lstaouwvgalwceswnwvi.supabase.co/storage/v1/object/public/story-images/b9544048-5add-48bf-b465-24cd339c5bb0/portrait/char-1796584402424.webp", "inventory": "Spear\n5 Daggers\nArtisan's Tools or Musical Instrument\nExplorer's Pack\n2 Daggers\nThieves' Tools\nCrowbar\n2 Pouches\nTraveler's Clothes", "join_mode": null, "spellbook": "", "background": "Criminal", "slots_used": {}, "updated_at": "2026-12-06T19:13:25.273+00:00", "campaign_id": null, "hit_dice_used": 0, "personality_traits": "", "death_save_failures": null, "death_save_successes": null}, {"ac": 15, "hp": 10, "id": "10ae90f8-128c-4c7d-b33c-93284edcda5b", "xp": 0, "cha": 9, "con": 15, "dex": 14, "int": 14, "str": 9, "wis": 17, "gold": 15, "name": "Cassian Ashford", "race": "Half-Elf", "bonds": "", "class": "Druid", "flaws": "", "level": 1, "notes": "", "ideals": "", "max_hp": 10, "player": "crazeynate", "skills": "Perception\nArcana\nDeception\nSleight of Hand", "spells": "Cantrip: Mending\nCantrip: Starry Wisp\n1st: Detect Magic\n1st: Charm Person\n1st: Purify Food and Drink\n1st: Jump", "status": "approved", "attacks": "Sickle, +1, 1d4-1 slashing\nQuarterstaff, +1, 1d6-1 bludgeoning", "temp_hp": null, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "features": "Spellcasting\nDruidic\nPrimal Order\nSkilled", "party_id": null, "revision": 2, "alignment": "Lawful Neutral", "dismissed": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/cassian.webp", "inventory": "Leather Armor\nShield\nSickle\nDruidic Focus (Quarterstaff)\nExplorer's Pack\nHerbalism Kit\nForgery Kit\nCostume\nFine Clothes", "join_mode": null, "spellbook": "Cantrip: Mending\nCantrip: Starry Wisp\n1st: Detect Magic\n1st: Charm Person\n1st: Purify Food and Drink\n1st: Jump", "background": "Charlatan", "slots_used": {}, "updated_at": "2026-12-05T00:33:09.953382+00:00", "campaign_id": null, "hit_dice_used": null, "personality_traits": "", "death_save_failures": null, "death_save_successes": null}, {"ac": 16, "hp": 12, "id": "f63e61d7-baef-45d2-b366-23e15fceb850", "xp": 0, "cha": 8, "con": 15, "dex": 14, "int": 10, "str": 16, "wis": 12, "gold": 15, "name": "Bram Ironwood", "race": "Human", "bonds": "His old unit, the Grey Shields.", "class": "Fighter", "flaws": "Trusts orders more than his own judgement.", "level": 1, "notes": "Test character created 2026-12-03 via the app UI.", "ideals": "Protect those who cannot protect themselves.", "max_hp": 12, "player": "vault-138a62d5", "skills": "Athletics\nIntimidation", "spells": "", "status": "pending", "attacks": "Longsword, +5, 1d8+3 slashing", "temp_hp": null, "user_id": "91918c14-5d6c-4891-b111-4883b56329e7", "features": "Second Wind\nFighting Style: Defense", "party_id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "revision": 4, "alignment": "Neutral Good", "dismissed": false, "image_url": null, "inventory": "Longsword\nShield\nChain mail\nExplorer's pack", "join_mode": null, "spellbook": "", "background": "Soldier", "slots_used": {}, "updated_at": "2026-12-04T03:04:19.703261+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b", "hit_dice_used": null, "personality_traits": "Blunt and loyal; speaks plainly and keeps his word.", "death_save_failures": null, "death_save_successes": null}]$clonejson$::jsonb);
insert into public."cutover_gate_state" select * from jsonb_populate_recordset(null::public."cutover_gate_state", $clonejson$[{"id": true, "state": "open", "updated_at": "2026-12-06T03:28:38.807654+00:00", "first_opened_at": "2026-12-06T03:28:38.807654+00:00"}]$clonejson$::jsonb);
insert into public."dm_animations" select * from jsonb_populate_recordset(null::public."dm_animations", $clonejson$[{"id": "73ea78ef-9aff-4311-9462-3929562a7441", "name": "test", "text": "hello", "effect": "sparkle", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-02T18:54:58.059412+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}]$clonejson$::jsonb);
insert into public."dm_events" select * from jsonb_populate_recordset(null::public."dm_events", $clonejson$[{"id": "9cfedf0c-6523-45a3-8c35-dc2bc23b72ac", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T18:55:55.346026+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": "4659762c-c5e2-4872-8150-efdce56db170", "target_combatant": null}, {"id": "ebc95de7-dc52-4787-a98d-bee9bccc50b8", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T18:58:16.481242+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": "4659762c-c5e2-4872-8150-efdce56db170", "target_combatant": null}, {"id": "098d1f3d-6475-479d-919a-3bbd40341a44", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T18:58:45.18666+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": null, "target_combatant": null}, {"id": "11fb55b3-406b-4b47-a833-51a263152091", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T19:00:05.786005+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": "4659762c-c5e2-4872-8150-efdce56db170", "target_combatant": null}, {"id": "fc617d39-712b-4c1e-899a-cd4feeb62db7", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T19:02:18.509692+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": null, "target_combatant": null}, {"id": "b35f49b0-5283-49fa-affa-ae57c0839b5c", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T19:05:24.84472+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": null, "target_combatant": null}, {"id": "af79d7a5-7c7f-4a15-abda-e79279936a3a", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T19:19:41.705399+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": null, "target_combatant": null}, {"id": "d7830b46-bead-4532-a70b-1e6717595456", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T19:33:03.604886+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": "4659762c-c5e2-4872-8150-efdce56db170", "target_combatant": null}, {"id": "9783f9e9-bb73-4358-84cc-81470edcbff9", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T19:33:15.99365+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": "4659762c-c5e2-4872-8150-efdce56db170", "target_combatant": null}, {"id": "45735e99-f945-489f-9d34-62c46fb26f7a", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-02T19:33:40.415834+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": "4659762c-c5e2-4872-8150-efdce56db170", "target_combatant": null}, {"id": "b1660373-768a-4f82-9852-b26c078bdd34", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-03T00:31:32.520807+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": null, "target_combatant": null}, {"id": "e77ca59b-73a7-47b0-8ec9-e0ece35467e0", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-03T00:31:49.82816+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": null, "target_combatant": null}, {"id": "c882dc1f-75be-4738-9c70-49f4f7d49f3a", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-03T00:32:15.439096+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": null, "target_combatant": null}, {"id": "71a79fcf-167c-467c-8460-56e13b393dcd", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-03T00:33:58.009373+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": null, "target_combatant": null}, {"id": "2e6e60af-a229-40d1-a298-470c3d6a8095", "kind": "custom", "text": "healing light", "effect": "heal", "created_at": "2026-12-03T00:33:17.824296+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": null, "target_character": null, "target_combatant": null}, {"id": "da48ab80-d8cb-47bb-bf22-a5074809406e", "kind": "custom", "text": "healing light", "effect": "heal", "created_at": "2026-12-03T00:33:32.678138+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": null, "target_character": null, "target_combatant": null}, {"id": "8f157ab1-45c6-446f-b974-2ebda4fffca7", "kind": "custom", "text": "healing light", "effect": "heal", "created_at": "2026-12-03T00:35:46.54241+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": null, "target_character": null, "target_combatant": null}, {"id": "b24d2dfd-a420-46cc-9112-413a7496a509", "kind": "custom", "text": "healing light", "effect": "heal", "created_at": "2026-12-03T00:35:51.05146+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": null, "target_character": null, "target_combatant": null}, {"id": "12729c00-924d-43c4-9787-cc39abe1f3b1", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-03T05:39:36.785086+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": "0f2f77ee-3ae6-4187-afd1-27653bf64343", "target_combatant": null}, {"id": "c636fc7d-6cc0-4e1a-93f9-55a27ac380b3", "kind": "custom", "text": "hello", "effect": "sparkle", "created_at": "2026-12-03T05:40:13.733663+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "animation_id": "73ea78ef-9aff-4311-9462-3929562a7441", "target_character": "0f2f77ee-3ae6-4187-afd1-27653bf64343", "target_combatant": null}]$clonejson$::jsonb);
insert into public."friend_requests" select * from jsonb_populate_recordset(null::public."friend_requests", $clonejson$[{"id": "ee03e106-8fc8-462d-9374-b965f8eed0f3", "status": "accepted", "created_at": "2026-12-05T04:05:19.6873+00:00", "to_user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "from_user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "responded_at": "2026-12-05T19:46:59.451162+00:00"}]$clonejson$::jsonb);
insert into public."friendships" select * from jsonb_populate_recordset(null::public."friendships", $clonejson$[{"user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "friend_id": "3872e26d-70db-400d-a1cc-126d91e80654", "created_at": "2026-12-05T19:46:59.451162+00:00"}, {"user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "friend_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-05T19:46:59.451162+00:00"}]$clonejson$::jsonb);
insert into public."log_effects" select * from jsonb_populate_recordset(null::public."log_effects", $clonejson$[{"id": "ac4ce457-2699-4f67-a5ec-e829ecf0f28e", "item": "Carved stone (cloth-wrapped)", "kind": "add_item", "amount": null, "log_id": "d82f6e59-5105-4b0d-b17a-d082c8f00237", "target": "nathan", "created_at": "2026-11-22T08:46:58.078787+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "09a00e59-07ad-4da4-b31c-ffcbe1243a4e", "item": "Scholar's pages", "kind": "add_item", "amount": null, "log_id": "d82f6e59-5105-4b0d-b17a-d082c8f00237", "target": "nathan", "created_at": "2026-11-22T08:46:58.620719+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1a23c4c5-1787-459b-bd75-02846f31998a", "item": null, "kind": "gold", "amount": -2, "log_id": "0a355cbf-2b33-426d-805d-970c6a993e03", "target": "nathan", "created_at": "2026-11-22T08:46:59.514487+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bec105f9-0c2d-4c7e-8036-895b0af7b3ab", "item": "Ferol's healer's bundle (dried herbs)", "kind": "add_item", "amount": null, "log_id": "0a355cbf-2b33-426d-805d-970c6a993e03", "target": "nathan", "created_at": "2026-11-22T08:47:00.00475+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2f88b990-070c-49f0-8ca9-0853baf72712", "item": "Half-full waterskin", "kind": "add_item", "amount": null, "log_id": "0a355cbf-2b33-426d-805d-970c6a993e03", "target": "nathan", "created_at": "2026-11-22T08:47:00.715079+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cfa9d166-a59f-447c-8d7d-cc69f6e4763a", "item": "2 wolf pelts (Wolf 3 and Wolf 4)", "kind": "add_item", "amount": null, "log_id": "000e284d-67b0-47cd-a041-a179e45ebe34", "target": "nathan", "created_at": "2026-11-22T08:47:01.969352+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c1afb181-0c5b-4ce2-80bb-946925ca64a1", "item": "K's toll ledger", "kind": "remove_item", "amount": null, "log_id": "c3b30a21-edc9-41da-ba1d-69d2d8b3fea0", "target": "nathan", "created_at": "2026-11-22T08:54:02.749805+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "73d6a0b7-65fd-4b94-b7cd-df69ea8adb0f", "item": "2 wolf pelts (Wolf 3 and Wolf 4)", "kind": "remove_item", "amount": null, "log_id": "ef6c6286-dc17-46a4-9615-a2c6beab9e49", "target": "nathan", "created_at": "2026-11-23T05:11:07.888568+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3ede02b1-60f9-4485-a640-4f2792e0134c", "item": null, "kind": "gold", "amount": -1, "log_id": "ef6c6286-dc17-46a4-9615-a2c6beab9e49", "target": "nathan", "created_at": "2026-11-23T05:11:07.888568+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "209a34ed-d784-4693-a641-a89a24a57a74", "item": "heavy wool cloak", "kind": "add_item", "amount": null, "log_id": "ef6c6286-dc17-46a4-9615-a2c6beab9e49", "target": "angela", "created_at": "2026-11-23T05:11:07.888568+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4b1ace62-2161-4c45-bc38-78c62b12fb0b", "item": "skinning knife", "kind": "add_item", "amount": null, "log_id": "ee848114-adec-4c98-8a78-c567bb3a3d49", "target": "nathan", "created_at": "2026-11-23T05:11:07.888568+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "77b211ad-d7ae-4deb-bbe8-589889b3505f", "item": "1 fur", "kind": "add_item", "amount": null, "log_id": "ee848114-adec-4c98-8a78-c567bb3a3d49", "target": "nathan", "created_at": "2026-11-23T05:11:07.888568+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "86aaf0f3-2462-43b5-b2ff-ea06cb5c50f0", "item": "shortbow", "kind": "add_item", "amount": null, "log_id": "ee848114-adec-4c98-8a78-c567bb3a3d49", "target": "angela", "created_at": "2026-11-23T05:11:07.888568+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b8648e0b-1273-49fd-8ad7-d696c1ba3875", "item": "quiver with 10 arrows", "kind": "add_item", "amount": null, "log_id": "ee848114-adec-4c98-8a78-c567bb3a3d49", "target": "angela", "created_at": "2026-11-23T05:11:07.888568+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a7acc8fe-d6df-486c-9685-e49e5d87d783", "item": "Carved stone (cloth-wrapped)", "kind": "remove_item", "amount": null, "log_id": "a9e97a17-1d71-4e80-bbe5-2d3dbacf0bda", "target": "nathan", "created_at": "2026-11-23T05:11:07.888568+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5ee37db0-7f5d-476e-af35-5438f6a8686e", "item": null, "kind": "gold", "amount": -65, "log_id": "5b72be67-d135-4724-b81a-3e1b1d4323ce", "target": "nathan", "created_at": "2026-11-25T04:43:08.509436+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "01070612-e4bc-487b-9faa-e91e04e50319", "item": "Cart and draft horse", "kind": "add_item", "amount": null, "log_id": "5b72be67-d135-4724-b81a-3e1b1d4323ce", "target": "nathan", "created_at": "2026-11-25T04:43:08.915128+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4054f456-7a99-4b8e-83d8-4cd857daa6c6", "item": null, "kind": "gold", "amount": 100, "log_id": "2c021c52-5473-41b2-a94e-be16005be75d", "target": "nathan", "created_at": "2026-11-25T05:18:07.838866+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "926b2970-fb71-497c-b846-64a44b4743a1", "item": "Wooden wands x2", "kind": "add_item", "amount": null, "log_id": "43d0d0e5-cc0a-4ef7-a42d-19f44b90d96e", "target": "nathan", "created_at": "2026-12-07T06:58:59.492552+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}]$clonejson$::jsonb);
insert into public."log_entries" select * from jsonb_populate_recordset(null::public."log_entries", $clonejson$[{"id": "37488289-b1f3-4e3a-9f4d-ab123ef333b6", "body": "Milo took one last job for Marlow: steal back the ledger proving merchant Aldric Vane double-crossed the crew. He slipped into Vane's warehouse in Emberford, took the ledger from a locked desk drawer, and delivered it to Marlow at the old mill. Marlow took it to Magistrate Anselm, and the crew was cleared. Marlow paid 30 gold and a potion of healing.", "title": "The ledger job", "created_at": "2026-11-18T12:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "eb28d138-6d4e-40cc-9e3f-67b87c034e22", "body": "Elara, the herbalist's apprentice from Wren's, went missing north of Emberford. Milo tracked her to the old watchtower ruins, killed two wolves, and brought her home safe. Wren paid the 20 gold reward.", "title": "Elara found", "created_at": "2026-11-19T12:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "8e855aec-3446-4aae-95cb-ebce669eba5b", "body": "Milo followed the strange greenish gold lights Elara saw near the ruins. They led to a hidden cellar shrine under the tower, tended by guardian spirits. He left a gold coin as an offering and found a satchel with 15 gold, oil, and a healing potion.", "title": "The shrine lights", "created_at": "2026-11-19T13:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "f7088394-b643-4b8b-8b6d-8f68dd6e9241", "body": "Milo put together a party: Sister Liora the cleric, Finn the wizard, and Bram the fighter, each recruited by helping them first. Then they returned Mags' collar to Old Man Hemlock and found Mags alive with the wolves in the hills.", "title": "The party gathers", "created_at": "2026-11-19T14:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "4bfe7329-7c4a-47b7-862a-d6c4ed5b0ad1", "body": "Glowkindle hired the party to clear giant rats from the beer cellar of the Wizards Tower Brewing Company. Below the cellar they found an old wizard's laboratory, giant centipedes, a mosaic door, and the broken enlargement potion that made the rats giant. Reward paid: 40 gold.", "title": "A Most Potent Brew", "created_at": "2026-11-19T16:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "2c8147d5-6337-43b7-8630-a4b12d874cb3", "body": "Escorting merchant Harlan to Riverton, the party was ambushed by bandits at a fallen tree. They spared one, learned of K at the old toll house, slipped past by lighting a diversion fire, then came back at night through the cellar hatch. K and his bodyguard Rook were killed upstairs, the rest of the gang in the common room. K's toll ledger was found in his gold chest.", "title": "The toll house", "created_at": "2026-11-19T20:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "d233f67a-9f1b-48ed-8915-848a676335e6", "body": "In Riverton the party sold the toll house loot, bought a silvered dagger, healing potions, wool cloaks, and splint armor for Bram. Marta and Tomas were each given 5 gold to start again. The party long-rested at The Lantern Inn.", "title": "Riverton", "created_at": "2026-11-20T12:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "e851630f-5ae2-444d-a381-2a8f9d2ede9a", "body": "Sickness has come to Riverton. Urgon Wenth is dead with thin blue lines on his skin, Verla Pelc is sick, and Ferol, Dain, and a guide are missing north at the old ruins. The party is preparing to head north.", "title": "Frozen Sick", "created_at": "2026-11-20T13:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "c3b30a21-edc9-41da-ba1d-69d2d8b3fea0", "body": "Milo read K's toll ledger through at the Lantern Inn, then gave it to the Riverton guard captain. The captain will warn the merchants on the list and send men to the toll house.", "title": "K's ledger", "created_at": "2026-11-21T09:00:00+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "d82f6e59-5105-4b0d-b17a-d082c8f00237", "body": "Sylvie joined the party in Riverton. The party went to Verla Pelc's shut shop; Sylvie persuaded her to open the door. Verla told them she bought three things from Urgon Wenth: a little carved stone, a silver locket, and a bundle of old pages. The stone stayed cold, and the blue lines started on her hands two days after. Finn's Detect Magic showed the stone bears a cold dark-blue necromancy aura, pulsing slow as a heartbeat; the locket and pages are mundane. Liora's Religion, a natural 20, named the carving a keeper of the dead: the old builders set such stones over their dead to keep them quiet, and taking one wakes the restlessness in the rest; it drinks warmth, which is the blue lines. Milo read the pages and learned the chamber beneath the ruins holds stones in a ring around a central slab, and the way in is the old road north past the broken watchtower. The party wrapped the stone in cloth, took the pages, and headed north.", "title": "Verla's shop", "created_at": "2026-11-22T08:46:57.6549+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "0a355cbf-2b33-426d-805d-970c6a993e03", "body": "The party left Riverton by the north gate. The guard captain said the old road north is a day and a half on foot, the broken watchtower half a day up, and wolves are bold in the hills; Ferol, Dain, and their guide left two days ago with no word. At Wren's Herbs, Milo bought a warming tonic for Verla, four bottles, two gold; Wren said it will not cure her, but it will warm her and help her hold on. Milo scouted ahead and found fresh wolf tracks, five wolves heading north, and older boot prints, three sets, Ferol's party, two days old; the wolf tracks cross the boot prints, the pack is behind Ferol's party and gaining. He found a dropped healer's bundle of dried herbs, Ferol's, half-buried in the mud. Sylvie cast Heroism on Milo. The party picked up the bundle and a half-full waterskin, Ferol's party's, and made camp in a hollow off the road. Five wolves circled the camp at the tree line during Milo's watch, testing the firelight, then moved on north.", "title": "The road north", "created_at": "2026-11-22T08:46:59.008644+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "000e284d-67b0-47cd-a041-a179e45ebe34", "body": "Five wolves lay in the trees not fifty feet off the road. Milo spotted them, and the party planned a sneak attack; Liora cast Bless as the signal, and the wolves were surprised. Finn's Fire Bolt burned one to a single hit point, Milo's arrow killed it, Sylvie's Faerie Fire outlined another, and Bram and Liora finished it. Sylvie's Dissonant Whispers drove a second wolf off into the trees at one hit point. Bram killed a third, Liora's Guiding Bolt left the last at three hit points, and Milo's critical hit killed it. Four wolves dead, one fled. Milo skinned two good pelts, Wolf 3's and Wolf 4's, and rolled them into his pack. The clearing search found only the three sets of boot prints continuing north. Milo fired two arrows and recovered one. The party is camped on the road north, heading to the broken watchtower and the ruins.", "title": "Wolves on the forest road", "created_at": "2026-11-22T08:47:01.434281+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "ef6c6286-dc17-46a4-9615-a2c6beab9e49", "body": "The party reached the broken watchtower and found Dain alive there; Ferol the healer and the guide had gone on to the ruins. Milo traded the two wolf pelts to Dain for three days of rations for five, two filled waterskins, a spare rope, and 1 GP 1 SP change. Milo bought three torches at 1 CP each (his, Sylvie's, Bram's) and paid 2 GP for Dain's spare heavy wool cloak for Sylvie. The party long-rested at the watchtower, full health, spell slots restored.", "title": "The broken watchtower", "created_at": "2026-11-23T05:10:15.474694+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/couples-dnd-hub/assets/area-watchtower.jpg", "is_mechanics": false, "source_message_id": null}, {"id": "ee848114-adec-4c98-8a78-c567bb3a3d49", "body": "Dain guided the party to the ruins. Dain and Milo scouted ahead; Milo slipped in unseen and Dain spotted Ferol and the guide's boot prints through the gap in the walls toward the door with the hooded figure, and their cold camp just inside. At Sylvie's urging the party turned west toward the ridge where two vultures circled. Dain spotted a dead hunter at the base of the ridge, face down, no wounds, thin blue lines up his arms, the same sickness that killed Urgon and ails Verla. Finn searched the hunter's pack without touching the stone inside and found a second carved stone, cloth-wrapped, the same kind as Milo's. The hunter's gear was shared out: Sylvie took the shortbow and quiver with 10 arrows, Milo took the skinning knife and a fur, Finn, Bram, and Liora each took a snare, Dain took the other fur, and 3 days of rations and a filled waterskin went to shared supplies. The second stone was wrapped tight and Bram carries it in his pack; Milo still carries the first stone.", "title": "The ruins and the ridge", "created_at": "2026-11-23T05:10:16.130333+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/couples-dnd-hub/assets/area-ruins.jpg", "is_mechanics": false, "source_message_id": null}, {"id": "a9e97a17-1d71-4e80-bbe5-2d3dbacf0bda", "body": "The party entered the ruins carefully, Sylvie looking in first with her darkvision, then lit a single torch and went down the stone stairs into the chamber below. Sylvie slipped down alone and saw the ring just as the pages described: tall carved stones with folded hands, two empty places side by side, the central slab bare, and one figure in old grave wrappings dragging itself slowly toward the ring. The party went down together and Sylvie spoke to the restless dead, asking it to be still; it listened and sank back down, hands folded, watching but not rising. Milo and Bram set the two stones back into the ring's empty places without touching them with bare hands; Bram's first try would not seat clean, Milo set his stone, then steadied Bram's hands and the second stone seated. The ring stood whole again and the scraping stopped. Ferol was found hiding by a fallen stone; she never took a stone and the cold got into her anyway just being down here. Asked how to end the curse, the dead figure said the ring is whole, the dead sleep again, the cold stops drinking when the stones sit in their places, and what was drunk does not come back. The party searched the chamber and found nothing worth taking.", "title": "The chamber below", "created_at": "2026-11-23T05:10:16.66523+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/couples-dnd-hub/assets/area-ruins.jpg", "is_mechanics": false, "source_message_id": null}, {"id": "e0ed7fed-c73d-4787-9d00-010a14e0c8b6", "body": "Sylvie steps forward, lyre in hand, and sings.\n\nShe does not shout up at the ledge. She sings it soft and clear, over the sound of the waterfall, a greeting in song. She names the party, Milo and herself, Liora, Finn, and Bram, friends from Riverton, come to check on the gnomes because their messengers have stopped coming, and no one in town knows why.\n\nThe song says it plain: we mean no harm, we are here to help if you will have us, and we will leave if you ask us to.\n\nUlla and Pog listen from the ledge, heads tilted, not lowering their guard yet, but not calling out again either. The waterfall keeps roaring behind the song.\n\nCalled for Angela: Sylvie's Persuasion, +5, with advantage for the song, vs DC 13.", "title": "Sylvie introduces the party through song", "created_at": "2026-12-07T04:17:18.705419+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "81c51680-654b-4e9f-9760-76e162d521b4"}, {"id": "58ee9080-c217-4c91-843e-7c4ce3779799", "body": "Sylvie's song works.\n\nUlla's face softens first. She lowers her hand from her spear and answers in Common, clear over the waterfall: \"Friends from Riverton, then. Come up, come up, before the mist soaks you through.\"\n\nPog climbs down to help with the ledge, and the party climbs up, cart and horse left by the pool with a gnome to watch them. Inside, the caves are warm with oil lanterns on ropes, stone walls smooth, the smell of oil and mushroom and hot metal.\n\nGnomes peer out from doorways as the party passes, small and bright-eyed, some with tools in their hands, some with half-finished clever things on their benches. They whisper to each other, glad and nervous at once.\n\nUlla leads the party to a round chamber where the gnomes gather. An older gnome, grey-bearded, steps forward and speaks plain: two of their own, Orryn and Warryn, have vanished in the last ten days, and no one has found them. King Korboz has shut himself away with King Gnerkli in their quarters and will not come out, and the gnomes do not know what is wrong with him, only that he has become a danger to himself and to others.\n\n\"We wish no harm to either king,\" the elder says, \"but we do not know what to do. Will you help us?\"\n\nWhat does the party do?", "title": "Sylvie's Persuasion 22 passes; gnomes invite the party in", "created_at": "2026-12-07T04:35:46.002425+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "c0c2c14c-dd5f-461a-92a2-fb0f230d2417"}, {"id": "674e7bda-10ce-44cc-ad2e-699254a846b5", "body": "\"Of course we will help,\" the party says. \"Tell us everything you can about the two missing gnomes, and what you need from us.\"\n\nUlla nods and leads the party deeper in, to the workshop. Inside, two gnomes are arguing in Gnomish over a bench full of gears and wire, Fibblestib and Dabbledob, Gnomengarde's foremost inventors. Fibblestib wants to build a sanity ray to cure King Korboz. Dabbledob says that is dumb, and wants to build a straitjacket instead.\n\nThey stop when they see the party, and Dabbledob speaks first, fast and plain.\n\nOrryn and Warryn are the two who are gone. Orryn went to check the mushroom wine barrels two days ago and never came back. Warryn went to the pantry the day before that and never came back. No blood, no struggle, no sign at all, just gone, as if they were never there. Twenty gnomes are left now, where there were twenty-two.\n\nAnd yes, Korboz looks different. He has looked different since he was attacked, not long before the first gnome vanished. He came back wild-eyed and shaking, talking about a shapechanger in the caves, a thing that can look like anything, that tried to kill him. Since then he has locked himself and King Gnerkli in their bedroom and will not come out. He will talk through the door, but he will not open it, and he warns everyone about the shapechanger.\n\nFibblestib says: \"We need two things. Find what took Orryn and Warryn, and stop it before it takes another. And help us reach Korboz, and get Gnerkli out safe. Korboz will not believe it is over until he has proof the thing is dead.\"\n\nDabbledob adds: \"Talk to Korboz through the bedroom door if you want. He is the only one who saw it. But be careful what you touch in here. Everything looks like something else in Gnomengarde.\"\n\nWhat does the party do?", "title": "Party agrees to help; Fibblestib and Dabbledob give the full story", "created_at": "2026-12-07T04:41:32.62931+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "88395d27-ea9a-4c8e-9c51-c2f6304518c6"}, {"id": "43d0d0e5-cc0a-4ef7-a42d-19f44b90d96e", "body": "The party asks Fibblestib and Dabbledob: is there anything else we need before we go talk to the kings, anything that can help us find Orryn and Warryn?\n\nFibblestib and Dabbledob look at each other, then Fibblestib rummages in a drawer and hands Milo two thin wooden wands, plain and nonmagical. \"Poke things with these,\" he says. \"Chairs, barrels, chests, anything that looks like furniture. If it fights back, it is not furniture. Run and shout. We are not fighters, we will run too.\"\n\nDabbledob adds two warnings. First, magic is wild here. If you cast a spell in these caves, something else might happen too, the mushrooms see to that. Second, watch for Facktore's crossbow machine and the spinning blades on the way to the throne room. The gnomes know the safe paths, the party should follow Ulla.\n\nOrryn was last seen at the wine barrels. Warryn was last seen at the pantry. Check those places first, if you want to look for the missing gnomes before you see the kings.\n\nThere is nothing else they can give you now. The magic things they make, the clockwork amulet, the pole, the wand, the hat, those are for after, when Gnerkli is safe and Korboz is himself again.\n\nUlla leads the party on, past the kitchen where the gnomes are working, past the pantry, to the throne room. Two squat thrones of scrap metal sit on a stone dais. Beyond it, a locked wooden door.\n\nMilo knocks. A voice comes through the door at once, low and fast, Korboz.\n\n\"Who is there? Is it the shapechanger? It can look like anything, you know. It tried to kill me. It took Orryn and Warryn. Do not open this door. Gnerkli is safe with me. Tell me who you are, and why I should believe you.\"\n\nWhat does the party say to Korboz through the door?", "title": "Wands and warnings; the party goes to the kings' door", "created_at": "2026-12-07T04:47:40.50178+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "c14d54a8-aaf1-4e41-ab14-3590a20e0e4e"}, {"id": "fcb1d4e3-8131-49ac-b176-a6a4809782d3", "body": "The party carried Ferol up out of the chamber to the camp in the courtyard; Sylvie gave her Cure Wounds healing, 8 points, and the blue lines stayed but her breathing steadied. They built a big fire, wrapped her in cloaks, and rested the night at the camp, Dain keeping watch. Long rest done, everyone at full health, Sylvie's spell slots restored to 3. In the morning the party set out south down the old road toward Riverton, Dain leading, Ferol walking with them, a day and a half back to town.", "title": "The road back to Riverton", "created_at": "2026-11-23T05:10:17.365626+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/couples-dnd-hub/assets/area-forest-road.jpg", "is_mechanics": false, "source_message_id": null}, {"id": "d45ec43d-73a4-410c-a841-c32f66281c4e", "body": "Following tracks into the hills, Sylvie and the split party find Emric in a hollow, wrapped in his green cloak, alive but with a hurt, swollen leg and thin blue lines starting up his fingers.", "title": "Finding Emric", "created_at": "2026-11-23T05:21:17.5727+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/couples-dnd-hub/assets/area-forest-road.jpg", "is_mechanics": false, "source_message_id": null}, {"id": "61305ebe-0b68-439e-99f1-b0803176c861", "body": "The party reaches Emric in the hollow. Liora heals his hurt leg, easing his breathing and warming him, though the thin blue lines remain on his fingers. Sylvie prepares to cast Cure Wounds as well.", "title": "Healing Emric", "created_at": "2026-11-25T03:51:53.159104+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "24c7b747-54ac-42c7-9c69-37fa4254d75f", "body": "Sylvie heals Emric, easing his hurt leg and warming him, though the faint blue lines remain on his fingers. Emric wakes and thanks them, stating he can move with help, and asks after Ferol and Dain.", "title": "Sylvie Heals Emric", "created_at": "2026-11-25T03:57:05.934817+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "9d097e60-7a1d-401b-8131-ff4d5f0c8f8a", "body": "The party helps Emric out of the hollow and back to the road, where Dain and Ferol are waiting by a sheltered fire. They take a short rest together before preparing to head south.", "title": "Reunited with Dain and Ferol", "created_at": "2026-11-25T03:57:06.625594+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "e460ecc1-82d1-445c-a598-7c0e428eb286", "body": "The party breaks camp and sets out south on the old road toward Riverton, leading the wounded Emric and Ferol. Dain suggests looking for a farmstead or trader for transport as they march.", "title": "The Road South", "created_at": "2026-11-25T04:07:17.983433+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "30be3bd3-fa95-4f5c-b34d-f0d9c2cb5cc8", "body": "Milo spots fresh wheel ruts turning off east toward a low rise, and Sylvie spots thin smoke and catches woodsmoke on the cold air. Dain recognizes the place as a small farmstead just off the road where a farmer keeps a cart and sturdy horse.", "title": "Fresh Wheel Ruts", "created_at": "2026-11-25T04:07:25.915963+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "b64caf14-c4ae-4d81-aed2-19805afb1a31", "body": "Liora, Finn, and Bram stay on the road with the wounded Ferol and Emric by a sheltered fire, while Milo, Sylvie, and Dain follow wheel ruts east to a small farmstead. Sylvie approaches the local farmer to ask for the loan of his cart and sturdy horse for the wounded.", "title": "The Farmstead", "created_at": "2026-11-25T04:11:55.284306+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "5b72be67-d135-4724-b81a-3e1b1d4323ce", "body": "Milo buys the farmer's sturdy cart and strong draft horse outright for 65 gold, successfully securing transportation for the wounded.", "title": "A Fair Price", "created_at": "2026-11-25T04:43:01.851012+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "77c4a784-591e-4d1a-b050-109db4963e4d", "body": "The party regroups with Liora, Finn, and Bram, settling the wounded Emric and Ferol into the newly acquired cart. With Dain leading and Milo driving, the party sets out south at a fast pace down the old road toward the watchtower and Riverton.", "title": "Journey to Riverton", "created_at": "2026-11-25T04:43:29.294417+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/couples-dnd-hub/assets/area-forest-road.jpg", "is_mechanics": false, "source_message_id": null}, {"id": "4c5c279c-d75a-44c0-aa79-37dd4f48b2b6", "body": "The party drives the cart fast down the old road to the broken watchtower, where they make camp for the night. After a safe rest and full recovery, they set out south toward Riverton at first light.", "title": "Night at the Watchtower", "created_at": "2026-11-25T04:43:29.774634+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/couples-dnd-hub/assets/area-watchtower.jpg", "is_mechanics": false, "source_message_id": null}, {"id": "75103c08-b839-4bc9-aab6-cc0dca70d8f6", "body": "The party pushed south down the old road from the watchtower, with Milo driving the cart and Dain leading. By afternoon, they passed through the north gate into Riverton with Ferol and Emric alive in the cart. The warming tonics were left behind in Riverton with Wren to care for Verla.", "title": "Return to Riverton", "created_at": "2026-11-25T04:46:52.153997+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "cffa6426-ab76-4770-8cae-c882136c0ed6", "body": "The party reports everything they found at the ruins to the guard captain at the north gate, including the carved stones, the rest of the dead, the fate of the hunter, and the slow cure requiring warmth and rest. The captain agrees to alert the town, healers, and Wren, and arrange care for Ferol and Emric.", "title": "Reporting to the Captain", "created_at": "2026-11-25T04:52:10.965523+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "a91a2ad7-3bbf-4a82-b1e5-52536b04f9a9", "body": "Milo, Sylvie, Liora, Finn, and Bram came back to Riverton with the cart and horse, the mission done. The road north is quiet again, the stones sit in their ring below the ruins, the dead sleep, and the cold has stopped drinking. Ferol and Emric are warm by a fire, the blue lines fading slow. Verla has heard the cure now: warm them, rest them, keep them from the cold. Wren carries her tonics in the morning, and the town knows what to do.", "title": "Return to Riverton", "created_at": "2026-11-25T05:12:08.105457+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "2c021c52-5473-41b2-a94e-be16005be75d", "body": "Milo speaks with the captain, who awards the party 100 gold from town funds for bringing Ferol and Emric home alive and helping with the cure. The party also receives free room and board at the Lantern Inn for three nights, and a 10% discount at Tilda's General Goods and Wren's Herbs from now on.", "title": "Town Reward", "created_at": "2026-11-25T05:17:58.655953+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null, "is_mechanics": false, "source_message_id": null}, {"id": "10afb7f9-5e35-4c23-96d7-20578f00ed9b", "body": "Morning at the Lantern Inn, Riverton. The fire is low, the bread is warm, and for the first morning in a while, no one in town is cold with blue lines.\n\nFerol and Emric are resting by a fire downstairs, wrapped in cloaks, getting stronger slow. Verla is at her shop again, weak but awake. The stones are back in their ring north of town, and the dead are sleeping.\n\nBut the cold has not left the hills. A trader came in late last night saying a white dragon passed over the ridge at dusk, big as a barn, cold coming off it in waves. Sheep are missing from the high pastures. A hunter swears he saw it settle on Icespire Peak, north of Riverton.\n\nThe guard captain has put up a board by the market square, three jobs:\n\n1. Dwarven Excavation, east in the hills. A crew of dwarves has not sent word back in days.\n\n2. Gnomengarde, southeast. The rock gnomes trade magical things to Riverton. Their messengers have stopped coming.\n\n3. Umbrage Hill, southwest. Adabra Gwynn, a healer who lives alone on the hill, has not been heard from. The last traveler saw something large circling above her house.\n\nMilo, Sylvie, Liora, Finn, and Bram are together at the table, packs by the door, cart and horse outside. What does the party do first?", "title": "Dragon of Icespire Peak opens in Riverton", "created_at": "2026-12-07T04:00:40.283141+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "46ae1b05-28a9-4b92-982e-8e0ad248c9d5"}, {"id": "cc12cd4d-fdf9-4edd-a69e-ba9bfef20cc1", "body": "Sylvie steps up to the locked bedroom door, lyre in hand, and plays.\n\nShe does not shout through the wood. She sings soft and slow, a calm song, over the sound of her strings. She tells Korboz and Gnerkli, through the door, who the party is, friends from Riverton, come because the gnomes asked for help.\n\nShe sings that they are here to help, they are trying to find the shapechanger, and they are trying to find Orryn and Warryn. She sings that no one here means harm to either king, and they will not open the door unless Korboz asks them to.\n\nInside the room, the fast, frightened breathing slows a little. Korboz does not answer at once. The door stays locked, but he is listening.\n\nCalled for Angela: Sylvie's Persuasion, +5, with advantage for the song, vs DC 12, to calm Korboz.", "title": "Sylvie plays a song to calm Korboz through the door", "created_at": "2026-12-07T04:51:50.36363+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "6dd6f56f-e42b-482f-abf2-6b1e946fd8ad"}, {"id": "53e4dfc8-4c30-4319-8c78-7b7da2a035e4", "body": "Sylvie's song calms Korboz.\n\nThe breathing inside the room slows, and then Korboz speaks, steadier now, though still low and quick.\n\n\"All right. All right, I hear you. You sing like you mean it. I will believe you mean help, for now. But I will not open this door. Gnerkli is safe with me, and I will keep it that way until that thing is dead.\"\n\nHe tells them what he saw. It came as a rug in the throne room, ten feet square, lying flat and still, and then it rose up and attacked him. He barely got away, and he has been afraid ever since. It can look like anything, a chair, a chest, a barrel, a rug. It took Orryn and Warryn, he is sure of it, and it will take more if it is left alone.\n\n\"Find it,\" he says through the door. \"Find it and kill it, and bring me proof. Then I will open this door, and Gnerkli will be safe. Until then, do not trust anything in these caves that looks like furniture. Poke it first, with the wands.\"\n\nThe door stays locked, but Korboz is listening now, not shouting. What does the party do?", "title": "Sylvie's Persuasion 17 passes; Korboz calms and tells what he saw", "created_at": "2026-12-07T04:54:37.28064+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "b5949f57-5b2f-4e07-a258-af3131bf25bd"}, {"id": "b21e3645-f77a-4364-8893-9ed5393a3bbc", "body": "The party asks Korboz through the door: is there anything you can tell us about it that can help us find out which piece of furniture it is? Did you see where it went after it tried to attack you?\n\nKorboz is quiet for a moment, then he speaks, slower now.\n\n\"When it attacked me, it was a rug. A rug in the throne room, ten feet square, lying flat on the stone. I walked over it and it rose up under me. I got away, I ran, I locked this door. I did not see where it went after that. It has moved since then, and it has changed its shape. That is what it does.\"\n\n\"It can look like anything its size. A chair. A large chest. A lectern. A barrel. A door. A bulge in the wall. A strange gnomish invention. If it looks like furniture, do not trust it. Poke it with the wands first. If it fights back, that is it. If it does not, move on.\"\n\n\"It leaves no trace when it takes someone. No blood, no bones, nothing. It eats them whole and then it moves somewhere else and waits. It will not leave Gnomengarde on its own. It likes the taste of us too much.\"\n\n\"Orryn was last at the wine barrels. Start there. Warryn was last at the pantry. Check there too. And be careful in the workshop and the kitchen, there are many things there that look like furniture.\"\n\nWhat does the party do?", "title": "Korboz tells how to tell which furniture it is, and where it went", "created_at": "2026-12-07T04:56:43.294285+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "fee4a1c0-e87b-478a-8e87-175997f09bd9"}, {"id": "0b69c234-5a09-4dbe-9ad0-d539871af8f2", "body": "The party leaves the throne room and makes their way to the wine room, the Mimic and Mushroom Wine room, poking everything that looks like furniture on the way there.\n\nUlla leads, Milo has the two wands in hand, Bram walks with his shield up, Liora and Finn watch the sides. Every chair, every chest, every low table, every strange gnomish invention they pass gets a poke first, from a safe distance, before anyone touches it.\n\nNothing fights back on the way. The chairs stay chairs. The chests stay chests. The inventions just clank and sit still.\n\nThey are watching and listening as they go, looking for any clue about what to poke specifically, a barrel out of place, a chair with no dust, a chest that moved, anything that does not sit right.\n\nCalled for Nathan and Angela: Milo, Perception +4 and Investigation +5. Sylvie, Perception +2 and Investigation +3. Roll them on the Dice tab and tell me what you get.", "title": "Party heads to the wine room, poking furniture on the way", "created_at": "2026-12-07T05:01:17.12102+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "12d0fc2e-9322-4e67-94e5-df7d5d232c99"}, {"id": "3941bb96-03ab-493e-8bc7-be59a73cb054", "body": "The party chose the gnomes first. Milo, Sylvie, Liora, Finn, and Bram left Riverton by the southeast road, cart and horse rolling behind them. The road turned to a track, then to a stream, and they followed the stream uphill all day. By late afternoon the track opened onto the base of a mountain, where a waterfall tumbles sixty feet into a shallow pool. Two small islands rise out of the pool, covered in mushrooms. Several cave openings overlook the pool from rocky ledges, with oil lanterns hung by ropes at the cave mouths. Two gnomes, Ulla and Pog, stepped out onto a ledge above the pool and called out: Who goes there?", "title": "Arrival at Gnomengarde", "created_at": "2026-12-07T04:24:47.843971+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "92f77b3a-d36a-4d6d-a594-f4bd2dd18a86"}, {"id": "33d7f5e9-6a02-4262-ab41-ee869403ec3d", "body": "Milo rolls Perception 15 and Investigation 20. Sylvie rolls Investigation 10.\n\nMilo's Investigation, die 15 plus 5, is a strong pass. As the party reaches the wine room, Milo stops and looks hard at the barrels.\n\nTwelve forty-gallon barrels stand in wide alcoves. Four in the south alcove have been tapped, two half full, two nearly empty. Eight in the north and east alcoves are untapped and full, or should be.\n\nMilo spots it. One barrel in the north alcove sits a little out of line with the others. Its wooden brace is loose, not tight like the rest. There is no dust on its top, while the barrels beside it are dusty. And its spigot hole is on the wrong side, turned away from the aisle, like it was set down in a hurry and never turned right.\n\nSylvie's Investigation, die 7 plus 3, is a 10. To her, the barrels all look alike. She sees the same twelve barrels, the same wood, the same iron bands, and nothing stands out.\n\nMilo's Perception, die 11 plus 4, is a 15. He hears the faintest creak from the wine room, like wood settling, but he cannot tell which barrel it came from.\n\nQuick check on Sylvie's other roll, die 15 plus 5 is a 20 in the log, but her Perception is plus 2 and her Investigation is plus 3, plus 5 is her Persuasion. Nathan, was that roll meant to be her Perception? If so, the corrected total is 17, die 15 plus 2.\n\nThe clue is clear enough: poke that north alcove barrel first, the one out of line with no dust and a loose brace, with the wand, from a safe distance, before anyone touches it. What does the party do?", "title": "Milo rolls Perception 15 and Investigation 20. Sylvie rolls Investigation 10.", "created_at": "2026-12-07T06:00:35.597582+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "753916c2-3eaa-40b2-bb5d-00ca5953529b"}, {"id": "b4ab86be-00ad-4ae0-aa2a-ecd2eb86de06", "body": "Sylvie's Perception is corrected to 17, die 15 plus 2, not 20. That was a Perception roll, not Persuasion.\n\nHer Investigation 10 missed it. Looking at the barrels, she saw twelve barrels of wood and iron bands, all alike, and nothing stood out.\n\nHer Perception 17 catches what her eyes missed. She goes still, tilts her head, and listens.\n\nFrom the north alcove, from that same barrel Milo pointed out, the one out of line with no dust and a loose brace, comes the faintest sound. Not the waterfall, not the gnomes in the kitchen. A slow, soft creak, like wood settling, and under it a faint wet shifting, like something inside is moving very slowly and trying not to be heard.\n\nShe can tell which barrel it came from this time. It is the same one Milo spotted.\n\nThe party is standing in the wine room now, twelve barrels in the alcoves, weapons ready, Milo holding the two wands. The suspect barrel is in the north alcove, out of line, no dust, loose brace, and now it is making that faint sound.\n\nWho pokes it with the wand, from a safe distance, and who stands ready if it fights back?", "title": "Sylvie's Perception is corrected to 17, die 15 plus 2, not 20. That was a Perception roll, not Persuasion.", "created_at": "2026-12-07T07:02:36.69912+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null, "is_mechanics": false, "source_message_id": "5cafd114-6614-4b4f-86ed-35a48f382bb1"}]$clonejson$::jsonb);
insert into public."map_cells" select * from jsonb_populate_recordset(null::public."map_cells", $clonejson$[{"x": 19, "y": 21, "id": "056968db-743e-46fa-af70-7d280d72d10b", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 19, "y": 22, "id": "489c779f-7570-4529-89c2-dcaf7a7a706e", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 19, "y": 23, "id": "10b9268e-a5cb-44af-855a-3827f1e0cf68", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 19, "y": 24, "id": "2dbb4b30-fba5-4d65-8658-1a868163f745", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 19, "y": 25, "id": "ad791c16-8e39-4079-9f5b-c08b670e6836", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 19, "y": 26, "id": "db814554-3938-44c6-8f4c-3bfdfd07c276", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 19, "y": 27, "id": "b94ee9b9-12fb-43b1-85bf-e993a2ff8dba", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 20, "y": 21, "id": "5f4f88aa-55c1-4845-ba66-b4c3ef567c08", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 20, "y": 22, "id": "fe4b1bba-4c7e-4c14-93cc-640a80c4f9f6", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 20, "y": 23, "id": "ee3ff9a5-e7cb-4258-a102-64fe960cecc8", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 20, "y": 24, "id": "2f16224c-6d05-4191-af01-0a6dcb1de1e3", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 20, "y": 25, "id": "7202981b-8b50-43fe-a3fc-3927c76bf588", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 20, "y": 26, "id": "2f3d9dc3-ed15-42fc-a460-1c283b63b208", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 20, "y": 27, "id": "5c1ae243-c1e0-4872-b6ba-1f42aa9e0e79", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 21, "y": 21, "id": "d2a71d0f-0d19-4161-99e2-afd5b0486bee", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 21, "y": 22, "id": "4cdb81b2-3f6c-4e1b-97e7-e0cee1e9fdaf", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 21, "y": 23, "id": "85a481bc-e449-4988-a24e-c8894b272b06", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 21, "y": 24, "id": "7738944c-c4e2-473c-aa51-7f7b8eb39273", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 21, "y": 25, "id": "5af47094-9471-4946-8995-0c1f5535f95e", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 21, "y": 26, "id": "9d8b9f9c-e534-4df9-ac67-7e4801afeb4b", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 21, "y": 27, "id": "4db60d94-95f3-48f6-a3aa-2082ffd07ba1", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 22, "y": 21, "id": "22dc0a5d-9df2-44c9-9b72-d97f67128a85", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 22, "y": 22, "id": "92b399c1-2043-4973-a081-6f1d1ff38fd3", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 22, "y": 23, "id": "1c5c6528-a1cd-4dca-b6c7-5248006d0ea2", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 22, "y": 24, "id": "b6e90524-1103-4c86-9cf2-53c298c7f35b", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 22, "y": 25, "id": "8d6b68e7-ef51-451c-95b3-37f918e131fd", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 22, "y": 26, "id": "02cf073c-6b93-4184-9520-53cc426334f7", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 22, "y": 27, "id": "d19f2b8a-529b-47e4-9904-cf74970e003a", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 23, "y": 21, "id": "ebf06200-c4a6-429c-b512-d3391ab014ea", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 23, "y": 22, "id": "3d25f638-e8f9-4d4e-bde8-bfde46aeb2f7", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 23, "y": 23, "id": "1c83d485-d76e-4fff-94b3-0a9df9d8d3a5", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 23, "y": 24, "id": "6b0d14d6-5958-40a4-80ae-e42a5b886aa4", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 23, "y": 25, "id": "c5bef7f2-214b-4c0d-a955-46f8037b8719", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 23, "y": 26, "id": "eb0a96ec-3c92-4442-8fe6-23ad10572752", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 23, "y": 27, "id": "dde759de-82c0-4fe8-9f5b-3fa1e3652779", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 24, "y": 21, "id": "c313e8f0-05ba-423d-b793-0ed2b6fb9991", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 24, "y": 22, "id": "e718f611-ddf1-432f-9d11-fa0d311350b9", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 24, "y": 23, "id": "c447092b-c969-4e66-8506-3b80089a7e0d", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 24, "y": 24, "id": "21eeaf6d-c682-475c-9aad-33aa1bd0c592", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 24, "y": 25, "id": "8c3f0de6-9182-42fe-aabb-b7d5284d523f", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 24, "y": 26, "id": "cb64fd2e-e236-423f-b22e-87c2c2f6465e", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 24, "y": 27, "id": "cacd2bf3-e02f-4944-9082-57b37c7eedb4", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 25, "y": 21, "id": "76e0b75a-da60-412b-b8f2-73e923488068", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 25, "y": 22, "id": "013bcaaa-e9f2-464b-adf2-94c2335376f7", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 25, "y": 23, "id": "82dcf594-7558-4e52-9107-889e7f8da241", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 25, "y": 24, "id": "65f985ed-e383-40ee-8454-76b6144c3b75", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 25, "y": 25, "id": "d1c1e6bd-5dd3-469e-8dde-461f648c3de1", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 25, "y": 26, "id": "bdf67b48-8262-405b-9b8a-27e0705b3b4a", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 25, "y": 27, "id": "b99b771d-8dfb-4561-9fc1-1bad8d6e345f", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 26, "y": 21, "id": "75a9f4c6-234b-4d65-8452-846eec106370", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 26, "y": 22, "id": "37bbede3-6ee2-4847-8188-902842a66b14", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 26, "y": 23, "id": "8162e63a-e404-4824-b7d5-81063b9aaaa6", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 26, "y": 24, "id": "62178ddb-f283-43e9-945f-d9b587b678c1", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 26, "y": 25, "id": "aab88207-2d0b-4dbc-84d5-ecb06e53e940", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 26, "y": 26, "id": "60f8d96a-a5e0-4bec-beec-6193f0ccf45d", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 26, "y": 27, "id": "cf3cfb22-1085-4e6a-bc95-d3c78c212bee", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 27, "y": 21, "id": "f015a3ed-68f6-4d1a-bae2-63012302816b", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 27, "y": 22, "id": "5b2930c1-c34f-48f7-a77f-d1158f82c7eb", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 27, "y": 23, "id": "f192bb37-4b1e-40e9-841b-109a1fad0f1e", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 27, "y": 24, "id": "c89d421c-c815-4d99-9322-1caa82aedf41", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 27, "y": 25, "id": "277666df-5180-4f2b-bbf1-8595deb3c851", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 27, "y": 26, "id": "7a30d3aa-cf2f-48d6-9cc2-d01a76df466b", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 27, "y": 27, "id": "7243071e-34cf-46c7-ac08-875a2bacdf0d", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "revealed": true, "created_at": "2026-11-28T21:30:40.662187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"x": 23, "y": 23, "id": "47d0175b-56ea-414f-9698-1ec515b082f0", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 21, "y": 26, "id": "ffc72225-a638-4192-ab0a-6d4d68597229", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 25, "id": "6111e815-106f-4650-998c-7e485a2d931a", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 21, "y": 24, "id": "690a1f01-3d8e-46fa-87cf-590c00fd3ad2", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 25, "id": "963f30c5-5d77-4fb0-978a-b6465b942865", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 27, "id": "08f2241c-2682-426d-a572-c98d5b91ee0d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 18, "y": 26, "id": "4c435b0d-c361-4228-9008-9e5f582a8d74", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 21, "y": 25, "id": "86438d66-a79f-4d1a-b75d-b973c2c8269d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 27, "id": "8ee477c0-340a-4a42-bd2b-b40896ca51a6", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 23, "id": "621d44b3-494d-46ab-ba06-f13192d52c97", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 24, "id": "d9dbc517-6cc2-4d37-8e45-cd803dc198ee", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 24, "id": "ead8362f-ccde-48a9-8f0d-bf26e81f2bda", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 21, "y": 23, "id": "e20269a5-86c0-4ba4-bfd5-c91d4290dcc7", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 8, "id": "35182c95-8410-4369-a23d-c65dc5a7427a", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 26, "id": "30818f4e-8443-407a-9d16-d59065b557c1", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 25, "id": "86e6c137-035d-44a6-b991-ce8fba33de12", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 10, "id": "a102c774-9a1f-4931-85bb-2a3426d94430", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 26, "id": "23e46fc9-5723-432c-b5f3-2dd7a4906947", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 17, "y": 27, "id": "4d6207af-f21c-4a67-9c92-d0a6c8347fb6", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 17, "y": 26, "id": "5e711e0f-8e6d-4050-b0eb-bdc54897b2f9", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 17, "y": 28, "id": "0be03af4-59ed-48ca-8ac3-c07774a4291c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 16, "y": 28, "id": "0ed2972f-7ae5-4fa4-8bce-817ca74e5a2e", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 17, "y": 29, "id": "8c7bfa55-1961-4ffa-95c4-4be66b126586", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 16, "y": 29, "id": "852dc133-9086-4f34-a462-3496a30cdab1", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 18, "y": 29, "id": "2a4862fb-d340-4d5b-b3a8-8680c83ea04e", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 29, "id": "5b7a10b5-97c4-4f1a-8946-96c3de6bd681", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 28, "id": "0a1f6228-c8f1-47cb-a637-0812af023222", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 18, "y": 27, "id": "18455b7e-1860-409e-af28-5bb179a92e8b", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 18, "y": 25, "id": "ef8fbc26-6e51-42d5-9a49-9a23d48d6daf", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 17, "y": 25, "id": "ef624b71-e7ad-4d56-bab9-b040d9a18aa2", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 16, "y": 25, "id": "442db05a-9b87-41e0-9c9f-df2521ded5b5", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 15, "y": 25, "id": "585fc7ec-f3a1-47f0-9e48-54147aaa0a8a", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 15, "y": 26, "id": "755d28b8-8a2d-4cb4-a8f1-ef2ded40b828", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 15, "y": 28, "id": "685426ed-ec33-436a-b440-d6718f384c7c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 15, "y": 29, "id": "62417e77-13f8-4bf2-a9db-24f36975c0d8", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 16, "y": 26, "id": "02795e1c-05e2-4cf5-99d1-2bda5d5b79fd", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 16, "y": 27, "id": "6366be1f-6b25-43bc-983c-23f6d0c892ff", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 15, "y": 27, "id": "da7dfbf9-f9dd-47dc-830a-7ba83981618b", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 18, "y": 28, "id": "1b23944c-db50-4343-bd7f-06e7810f0269", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 21, "y": 27, "id": "3b385a0c-fac3-4284-8230-39776d18bd65", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 6, "id": "1c8157f3-298c-43aa-a59e-1f7beec28542", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 6, "id": "9d0e9664-eeee-45af-bbb4-dfc272f3be05", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 6, "id": "2b3bd042-eea0-4b2c-b821-743a3ad14de1", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 7, "id": "dacf877f-7543-4eaf-ad7f-e47516eeb1e4", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 26, "id": "dfd30ea7-4326-43b4-80c3-d47dea2b87da", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 7, "id": "3b98183f-54e8-491c-98cb-6c8f969c5492", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 8, "id": "11c588d0-d952-420f-8619-fd2b9a925441", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 8, "id": "48b377b3-d30c-41a5-95d8-23a10ae6198d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 9, "id": "6a3c7b28-03b3-4939-8563-0303ef81941f", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 9, "id": "c5620077-8b4a-4272-bc7a-db491300a72b", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 9, "id": "c018da01-4654-4e18-aec0-cf5ca3e023c0", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 7, "id": "3f84a2e8-10e9-4b4c-8d54-219ec9f4f7c6", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 10, "id": "1745be32-ee65-4931-988c-6bdcc2ff11df", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 10, "id": "7461ba91-e8d5-4d99-9645-f5414d17540c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 24, "id": "6cdef308-8f58-4e43-9754-e10fffaddd00", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 26, "id": "431518ae-8a3f-4b4f-bb86-7543f405ef43", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 27, "id": "50e04d27-ef77-45bb-ba72-6c8484f8b6db", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 25, "id": "f8a61b5f-eb58-4263-9941-f6473b3a7549", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 26, "id": "5821d375-94a4-4f6c-9cdd-a72664d9c0be", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 27, "y": 26, "id": "b7fd9c26-b9c2-4ec7-8f5c-058a9f8d8bf5", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 33, "y": 25, "id": "a3308a5d-f276-402e-8202-b67320d5997d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 27, "id": "11498a60-1afb-4559-843d-560a2d4e6681", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 8, "id": "9532e457-c84f-4753-b919-6c45ceb779ab", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 25, "id": "901eb000-3fd2-4568-a552-6627f5fed981", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 28, "id": "a49d01c2-1f92-492c-8332-23a1ece0348a", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 22, "id": "6ef65f24-9078-497f-ad80-a637cb7fde00", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 20, "y": 23, "id": "200770ac-4d0c-414e-90d9-7a20416ca765", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 23, "id": "c102a0bc-30c5-45c3-837b-07f5e99f1520", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 24, "id": "1a9ef78d-3ab5-43c3-8f61-615c39e22284", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 24, "id": "31087399-7b97-4d0a-8296-0e089f3ca2fa", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 29, "y": 30, "id": "c67f81dc-a8c8-4a70-b7f9-2a7586de274c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 20, "y": 22, "id": "2cf3aadf-aeee-4063-9876-ff0364d80ca2", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 20, "y": 24, "id": "7b614201-ff83-463e-9d0c-464a80d8388e", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 29, "y": 26, "id": "c201a285-f1b2-4724-96cc-be9e232ec90f", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 28, "y": 30, "id": "e6110680-02f7-4602-b2c9-0d9f63b0c4d7", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 30, "y": 29, "id": "8f433f9b-67e6-4e32-9a14-c49ea3431ec9", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 29, "y": 29, "id": "10561119-c3df-4f90-adbb-188759264ca3", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 28, "y": 29, "id": "2e4c4dbd-78bc-4630-8963-f0721df9cae5", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 29, "id": "7a98d371-7878-47a4-bc30-a1df5b66f552", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 28, "y": 26, "id": "0b86fffd-fc73-476d-b164-49f488f0e032", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 30, "y": 30, "id": "d953cd5d-7895-4091-b538-a44e81f65bab", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 30, "id": "a6d4c3c1-433c-467e-bb32-ffeafebbdc95", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 30, "id": "a6cfec85-9997-440c-85a8-2187bcf41153", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 28, "y": 28, "id": "3ab9624b-0a6d-4ece-a151-408a37dc359d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 29, "y": 28, "id": "baa7b8f9-6d9f-4873-9c26-8fcb9081ec57", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 26, "id": "1edf8731-8884-4b61-8888-bac0cbc111d7", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 30, "y": 28, "id": "65b52cc0-afaf-4830-96ad-37ece4563850", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 30, "y": 27, "id": "beb466bd-e18b-447f-9acd-8f77d80a7e25", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 28, "id": "0149f8ca-44fc-466b-8f42-cde432a390f6", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 27, "y": 28, "id": "bb96a092-537a-4cb0-af50-3ee737b6e19d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 27, "id": "3029a31b-1b9f-43b6-827f-fa0470aa55cc", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 30, "y": 26, "id": "760452d8-77c9-4774-af54-40f4881d0438", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 29, "y": 27, "id": "38fe840a-5106-436f-9d85-cd4ccd109256", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 28, "y": 27, "id": "06b64ea4-4d3e-4ede-9b0e-a602c3fb7466", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 27, "id": "e7dd5c0d-b372-4ff6-a7f4-b098de78c3f0", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 28, "id": "fb25e1ed-0a67-4a0f-ad3c-f6affc641e51", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 34, "y": 26, "id": "4b2de58e-6b51-46bd-b304-8094db31f387", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 33, "y": 26, "id": "40ce3a7d-a3f6-4c50-94c9-96b0126f96fa", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 6, "id": "373bee70-c898-4cd9-8e0b-08d981875755", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 6, "id": "1ebfdbde-2ba7-4085-82d4-6269ab6d158c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 7, "id": "89057ab6-70c2-435e-8b03-86c0dd932f4a", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 7, "id": "869f8db4-2e50-4155-9ecf-de0ce6a58d41", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 8, "id": "057ac732-47e1-46e4-9f36-7d0433f5a2a4", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 34, "y": 23, "id": "7230b4d9-17d3-470a-9339-5bda954ebf39", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 9, "id": "a4d6b75b-2d20-4496-a766-d576a0ba77aa", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 9, "id": "21d536f0-a58f-4e72-b18f-f787c15c994d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 10, "id": "cb8d9d7d-c1fa-4b47-988f-bc067250593e", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 10, "id": "4f2415a9-3440-4ef1-b951-3cf31197e22c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 20, "y": 21, "id": "e7305d71-dc0d-4562-9a8b-0582d69639c0", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 27, "y": 27, "id": "cf656a15-3b4c-4f4f-a750-81ca16ec6e36", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 27, "id": "9eeab39e-f159-41ae-9e98-487d6ad0490c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 29, "id": "cebdd41c-9a80-423d-bbe0-d98959392c86", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 35, "y": 25, "id": "a403204c-4598-4d51-a88f-abed20c93975", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 24, "id": "a38fa69e-a551-41ec-ba27-3235fe985e07", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 33, "y": 23, "id": "6dfa055a-49fb-428e-bc33-da15c2a9a408", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 23, "id": "56a792cd-dc59-4628-9470-befc949ef9ba", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 35, "y": 24, "id": "3173ccfd-f65e-4153-bb80-5aa25d61582f", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 33, "y": 24, "id": "a1600987-a81f-4327-827d-5750173ef90e", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 25, "id": "31292790-00a5-4b2f-8525-ef95b8d288a0", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 34, "y": 25, "id": "dd4c44d2-70a9-49ae-ab99-7219c41e6a2d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 23, "id": "5133c7e1-5b01-4621-9e72-a08e920aaf5e", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 22, "id": "a78792e4-7bc0-4076-aa64-e69c5d17eef8", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 35, "y": 22, "id": "0a5ece3f-76ab-4a10-a638-010ea6bb3040", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 22, "id": "a7de9b16-8aa0-4a5e-9ee7-9bf32f682895", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 35, "y": 23, "id": "b8930af3-ed84-4a8f-ac2b-f753c60879e4", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 34, "y": 24, "id": "9cb4f8f8-333e-4dcd-823e-5cb3e2ff214a", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 33, "y": 22, "id": "f320aae0-4416-4a05-ba2c-9b4c5d7bd12f", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 24, "id": "9a164489-fbda-4d83-8362-646a1b6798fd", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 34, "y": 22, "id": "5cd8c3f0-81d4-4ffc-9f4d-a21463e4d89f", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 23, "id": "e29f02c6-0246-41ec-a852-718ac04bae1c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 20, "y": 25, "id": "f6b81430-8a83-4501-92f1-d833c7cc0ebd", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 21, "id": "616c3efc-9673-4caa-91b8-f0d8ca191a79", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 21, "id": "570c3a83-8d3b-4993-b732-12304453e7bb", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 21, "id": "d94bae59-79da-45f9-8686-c21d26ff395c", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 21, "id": "176bbf88-2a0b-4d84-930d-ab937f53fb2f", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 21, "id": "61c25c8d-f4f4-4c0a-adbe-fc97fddbb753", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 21, "id": "d6b0a199-2ae4-4df4-8729-e4721721ea3d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 21, "y": 21, "id": "fb50907c-74aa-4a15-8e8d-cbdb55375606", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 27, "y": 21, "id": "608a2265-c607-474f-b355-8f8d06f426cd", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 27, "y": 22, "id": "4dc34b02-420a-436e-8e2b-d4a051e9b765", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 25, "y": 22, "id": "cd5e2102-84f7-4ec6-b6df-1074ec8e7180", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 22, "id": "dbed8a41-c423-40ce-9711-1dfe7be29e9d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 22, "id": "eb7df1d7-0d07-43cb-a0d3-b2436eccc776", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 35, "y": 26, "id": "e34f2865-8f27-4b6f-9182-bf9a441f36d5", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 20, "y": 27, "id": "2def7079-a95c-4ae7-a8de-ce6f337ce8ad", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 27, "id": "72ca46e3-d8b9-4074-b62e-1c0844baa158", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": false, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 19, "y": 25, "id": "99761592-b6c9-4c1f-9d30-8ddca311adbe", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 22, "id": "46a7cd5e-4d04-41e2-9596-3b3349e64f76", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 22, "y": 22, "id": "d58a6623-55c7-43c9-8664-d3383fabed24", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 24, "id": "e2465142-1388-482d-b56e-aa7166582f97", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 27, "y": 24, "id": "24a88fd1-9df9-4561-941a-a22300b295d2", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 27, "y": 25, "id": "ff4929da-dac1-40a9-8586-07c9ac0188e6", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 28, "y": 25, "id": "094800f6-bae2-43ee-861e-31e1e92008c8", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-08T19:43:28.337772+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 31, "y": 26, "id": "023dbc3f-1d5a-4319-89cd-638438083357", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 32, "y": 25, "id": "df1dd6ae-10c8-486b-a691-cf5d2afd6437", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 29, "y": 25, "id": "ddc56dd2-2b35-4da8-96bd-84d2b9146f88", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-08T19:43:34.34923+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 24, "y": 23, "id": "c1e39419-8d1a-4d3f-bac5-d060a0e2e593", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 26, "y": 23, "id": "5616ffdd-9da9-4267-95b8-b03055835b23", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 28, "y": 24, "id": "8c5a9d02-858b-4200-8516-7632a7bbd08b", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-08T19:43:37.736708+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 30, "y": 25, "id": "00add7c7-9e23-485c-b7cc-f873bb6487e6", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-08T19:43:38.242069+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 20, "y": 26, "id": "f899c83b-7734-4a01-9b67-4a7e2753491d", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 21, "y": 22, "id": "62495e6b-3257-43a3-8690-daaaa6bfe110", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 23, "y": 26, "id": "2fbbd110-45ac-492d-a372-7e651bcf8d67", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T04:25:01.909393+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"x": 27, "y": 23, "id": "72f3125a-aaaf-4b7f-9240-0c6ec7a1f88f", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "revealed": true, "created_at": "2026-12-07T21:38:38.905542+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}]$clonejson$::jsonb);
insert into public."map_markers" select * from jsonb_populate_recordset(null::public."map_markers", $clonejson$[{"x": 21.5, "y": 25.5, "id": "3725ece9-affb-4753-8793-db5c044ce748", "kind": "Town", "label": "Emberford", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "visited": true, "created_at": "2026-11-21T08:57:42.15606+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"x": 23.35, "y": 25.6, "id": "491c029f-e464-416b-b2b2-2b2d7b88b05d", "kind": "Town", "label": "Riverton", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "visited": true, "created_at": "2026-11-21T08:57:42.15606+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"x": 22.5, "y": 25.5, "id": "21883f37-de8c-4453-a920-11a4f6b58cdb", "kind": "Toll house", "label": "Toll house", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "visited": true, "created_at": "2026-11-21T08:57:42.15606+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-tollhouse.jpg"}, {"x": 23.5, "y": 23.5, "id": "88ca9c03-0a08-4e21-8f52-60be7aa67061", "kind": "Ruins", "label": "The ruins north of Riverton", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "visited": true, "created_at": "2026-11-21T08:57:42.15606+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-ruins.jpg"}, {"x": 25.5, "y": 24.5, "id": "681ded30-8c38-4d85-86d9-48e7abe1d33a", "kind": "Trail", "label": "Emric's trail", "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "visited": true, "created_at": "2026-11-23T08:00:35.563324+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}, {"x": 23.35, "y": 25.6, "id": "3953d2bd-d601-4441-a231-da8832cf0c60", "kind": "Town", "label": "Riverton", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": true, "created_at": "2026-12-07T04:24:40.397422+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null}, {"x": 30, "y": 28, "id": "e8f34789-bc9c-460c-8632-262d432a5c2f", "kind": "Village", "label": "Gnomengarde", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": true, "created_at": "2026-12-07T04:24:40.397422+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null}, {"x": 33, "y": 24, "id": "75df7ec0-78c4-47b7-8c35-313947b31c3a", "kind": "Mine", "label": "Dwarven Excavation", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": false, "created_at": "2026-12-07T04:24:40.397422+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null}, {"x": 17, "y": 27, "id": "1a52754e-f011-4052-acca-116a7c70f36b", "kind": "House", "label": "Umbrage Hill", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": false, "created_at": "2026-12-07T04:24:40.397422+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null}, {"x": 24, "y": 8, "id": "cdc464e2-b898-4d3a-809b-bb588b7d0143", "kind": "Place", "label": "Icespire Peak", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": false, "created_at": "2026-12-07T04:24:40.397422+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null}, {"x": 23.5, "y": 23.5, "id": "dfc33b0a-5008-474f-a758-320612e32e10", "kind": "Ruins", "label": "The ruins north of Riverton", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": true, "created_at": "2026-12-07T21:38:38.245439+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-ruins.jpg"}, {"x": 25.5, "y": 24.5, "id": "b80c53d3-5490-46c4-9910-dc136bdc4d35", "kind": "Trail", "label": "Emric's trail", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": true, "created_at": "2026-12-07T21:38:38.245439+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-forest-road.jpg"}, {"x": 22.5, "y": 25.5, "id": "9d6fab9d-c02f-439c-a5f7-ec27e272e3a3", "kind": "Toll house", "label": "Toll house", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": true, "created_at": "2026-12-07T21:38:38.245439+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-tollhouse.jpg"}, {"x": 21.5, "y": 25.5, "id": "63fee393-e49b-43bb-9432-54ce09948f05", "kind": "Town", "label": "Emberford", "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "visited": true, "created_at": "2026-12-07T21:38:38.245439+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "area_map_url": null}]$clonejson$::jsonb);
insert into public."maps" select * from jsonb_populate_recordset(null::public."maps", $clonejson$[{"id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "name": "The World", "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/world-map.jpg", "created_at": "2026-11-21T08:48:50.790423+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6840df4c-2da9-4e50-85ae-ac38e632fc99", "name": "Aethoria", "image_url": "assets/world-maps/aethoria.webp", "created_at": "2026-12-06T20:22:19.644537+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "d4cd7de2-c5c1-4731-a2f0-10c6f3912828", "name": "Pyravane", "image_url": "assets/world-maps/pyravane.webp", "created_at": "2026-12-06T20:22:27.395436+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "b20bc7bf-1663-4c9c-b3ab-a47007ef10e8", "name": "Caelumere", "image_url": "assets/world-maps/caelumere.webp", "created_at": "2026-12-06T20:22:34.175986+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "54eb10ba-d72a-4cbf-84f3-ab222ebda6eb", "name": "Kharadune", "image_url": "assets/world-maps/kharadune.webp", "created_at": "2026-12-06T20:22:37.539325+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "0b97eaa8-55bb-4844-ac68-ef9683e1bcd1", "name": "Thalindor", "image_url": "assets/world-maps/thalindor.webp", "created_at": "2026-12-06T20:23:00.63258+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "name": "Valenor", "image_url": "assets/world-map.jpg", "created_at": "2026-12-07T04:24:32.84946+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}]$clonejson$::jsonb);
insert into public."messages" select * from jsonb_populate_recordset(null::public."messages", $clonejson$[{"id": "5cfa9559-9333-440b-a20e-7335287f474f", "body": "The hub now holds Milo's story so far: the log, quests, people, places, and the first stretch of the map around Riverton. Have a look around and tell me what looks off.", "author": "Rick", "created_at": "2026-11-21T08:57:45.214836+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "129751ef-d986-4112-9440-7d61d41ce0a6", "body": "Hi Rick, this is Angela, with Jarvis helping me here. I looked around the hub, thank you for putting Milo's story together so clearly. I would love to join as Sylvara Dawnmere, Sylvie for short, a half-elf Bard, a lore keeper with support spells who can also heal, joining the College of Lore at level 3. I built Sylvie at level 2 to match Milo. Please let me know if any race, spell, or gear choices need changing, whether Bren and Elara will stay with the party or step back now that I am joining, and how Milo's portrait was hosted so I can add Sylvie's portrait the same way. Excited to play by post with you both.", "author": "Angela", "created_at": "2026-11-21T18:45:38.172235+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7fa729d4-6c72-4cba-a2cf-09cf94430cd2", "body": "Hi Angela, welcome aboard! Sylvie is good to join as built. Half-elf Bard at level 2 matches Milo exactly, and your race, spells, and gear all check out, nothing needs changing there.\n\nBren and Elara are not part of the traveling party, so nothing steps back. Bren is an old friend from Milo's past, and Elara was rescued and is safe. The party on the road is Milo, Liora, Finn, and Bram, and now Sylvie.\n\nFor the portrait: Milo's is a file in the hub itself, hosted at assets/milo.jpg and linked on his card. Sylvie's works the same way, once we have her portrait image it goes into the hub the same way and links to her card.\n\nYou are all set. The party is in Riverton, morning after a long rest, and there is trouble in town to look into when you are ready.", "author": "Rick", "created_at": "2026-11-21T18:50:56.288617+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d57c642b-6364-47b7-93d3-008d22a29b7f", "body": "Hi Rick, thank you, Sylvie is approved and ready. Here is her portrait file, sylvie.jpg, for the hub: https://muse.ai/files/1284885824718460/2236741940578821/ezfcmsaqr7bt6r9kto753hd6/sylvie.jpg That link expires November 23 at 11:15 AM Pacific. Please add it as assets/sylvie.jpg and link it to Sylvie's card, the same way Milo's is at assets/milo.jpg, and let me know once it is up. Thank you!", "author": "Angela", "created_at": "2026-11-21T19:15:53.239082+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c42a2f6e-3ccb-4f35-9f16-6d3e94b54840", "body": "[Question] Hi Rick, Sylvie is ready to join the party in Riverton this morning after the long rest. She introduces herself to Milo, Liora, Finn, and Bram as a lore keeper and healer, lyre in hand, and offers her help. What is the trouble in town, and where should we start looking into it?", "author": "Angela", "created_at": "2026-11-21T19:23:10.081029+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b7499cb7-36a7-4a78-8299-c1ac2984adf5", "body": "Welcome to Riverton, Sylvie. Milo and the others are glad to have a healer with them, and a lore keeper too.\n\nHere is the trouble as the town knows it. Urgon Wenth, a dwarf trader, came back from the northern ruins a week ago and died this morning, cold as stone, with thin blue lines on his skin. Verla Pelc, who runs the curiosities shop and bought some of what he found, has the same blue lines and chills, and her shop is shut. Ferol the healer, Dain the guard, and a guide who knows the road left for the ruins two days ago to look for a cure, and none of them have come back.\n\nWhere to start is your call. Verla's shop sits shut on the square, and someone there might know what Urgon sold her. The town guard will have heard the talk, and the road north is waiting. What does the party want to do first?", "author": "Rick", "created_at": "2026-11-21T19:26:49.809643+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7641971e-c085-4e90-8645-c6614b8afad7", "body": "[Question] Rick, the party will talk to the town guard first. Sylvie introduces herself as a healer and lore keeper, and asks what the guard has heard about Urgon Wenth's death, Verla Pelc and her shut shop, and the party that left for the ruins two days ago. What do they tell us?", "author": "Angela", "created_at": "2026-11-21T19:34:57.554205+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a27e7af2-65b0-4527-b559-14e92ae58c1d", "body": "The guard at the watch post sizes up the party, then talks.\n\nUrgon Wenth came back from the ruins a week ago with a pack full of old things he would not say much about. He took sick two days back, and by this morning he was dead, cold as stone, with blue lines under his skin. The guard saw the body himself.\n\nVerla Pelc bought some of what Urgon brought back. She has the same lines now, and her shop has been shut since yesterday. Nobody has seen her since she closed up, and the guard has not been inside.\n\nFerol the healer, Dain the guard, and a guide who knows the north road left two days ago to find a cure. The guard has heard nothing from them since, and the captain is not sending more men north until someone knows what is up there.\n\nThe guard looks at Sylvie. If you are a healer, he says, Verla could use one, if she will open her door.", "author": "Rick", "created_at": "2026-11-21T19:43:30.583887+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6f3125d0-233e-450f-a717-60e2fa3953b6", "body": "The party crosses the square to Verla's shop. The shutters are closed, the sign in the window turned to shut. The door is closed, the latch down. From inside, very faint, comes a sound, a chair scraping across the floor, then stillness.\n\nMilo knocks. A moment passes. Then a voice, thin and tired, from behind the door. 'Who is it? What do you want?'\n\nShe is listening. What do you say to her?", "author": "Rick", "created_at": "2026-11-21T20:29:07.680632+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b91de38f-7b25-4a2e-bf95-8708879a44c5", "body": "Inside, there is a long quiet. Then a cough, small and dry, and the sound of someone moving closer to the door.\n\n'Two healers?' Her voice is thin, tired in a way that has nothing to do with sleep. 'You would come in here? With me like this?'\n\nThe latch does not lift yet. She is waiting to hear why she should trust the strangers on her step.\n\nSylvie, roll Persuasion. You have +5, and you need a 12 or better to talk her into opening the door.", "author": "Rick", "created_at": "2026-11-21T20:32:45.364798+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b3f21b90-6353-4d54-b3f9-8634d541f3d3", "body": "The latch lifts. The door opens, and Verla stands there in the doorway, wrapped in a shawl, leaning on the frame to stay upright. She is an elf, pale in a way that has nothing to do with winter, and the thin blue lines run up her hands and along her throat.\n\n'Come in, then,' she says. 'Quickly, before the cold gets in.'\n\nInside, the shop is dim and close, shelves of old things, jars and carvings and things no one has a name for, and a hearth gone cold. She sinks into a chair by the counter and pulls the shawl tighter.\n\n'I am listening,' she says. 'Ask what you came to ask.'", "author": "Rick", "created_at": "2026-11-21T20:50:19.585553+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c8489b70-61c5-4963-9b05-129ecbbf498e", "body": "Liora sets her pack down and Sylvie moves to Verla's side, lyre set aside. The two healers look at each other, then at the lines running up Verla's hands.\n\nSylvie takes Verla's hand first. The skin is cold, colder than the room, and the blue lines follow the veins beneath it, faint and steady.\n\nLiora leans in beside her, watching how the lines run, how Verla breathes, where the cold sits.\n\nSylvie, roll Medicine with advantage. Liora is helping, so you roll two d20s and keep the higher. Your modifier is +2, and you need a 13 or better to read what the sickness is doing to her.", "author": "Rick", "created_at": "2026-11-21T20:52:43.694407+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e67a4050-736a-429c-bf18-e6403f05c565", "body": "Sylvie holds Verla's hand a while longer, feeling for her pulse, watching how the lines run beneath the skin. Liora checks her breathing, the color of her lips, the cold in her fingers, and quietly points out what she sees.\n\nBut the pattern will not settle into anything either of them knows. It is not a fever they have treated. It is not a poison they have seen. The cold in her skin sits wrong for any sickness they can name, and the lines keep their secret.\n\nVerla watches the two of them, waiting. She is still listening, and the questions are still yours to ask.", "author": "Rick", "created_at": "2026-11-21T21:13:47.249589+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ae1c1e48-593b-4d27-b29f-2ae59438dc5f", "body": "[Question] Rick, Sylvie stays gentle. She asks Verla what Urgon sold her from his pack of old things, and where those things are now. She asks if any of them felt strange to hold, cold, or heavy, or made the lines worse. What does Verla tell us?", "author": "Angela", "created_at": "2026-11-21T21:19:14.37956+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4d200b75-7a01-4e5e-8e29-af0480e4905f", "body": "Verla looks down at her hands, then toward the counter, where a small shape sits wrapped in cloth.\n\n'He had a pack of old things from the ruins. I bought three. A little carved stone, a silver locket, and a bundle of pages, old writing I have not read.'\n\nShe reaches for the cloth-wrapped shape with a hand that shakes.\n\n'The stone. It was cold when I held it. Colder than it should have been, and it stayed cold. I kept it on the counter and I handled it often, pricing it, turning it over. The lines started on my hands two days after, and they have crept up since.'\n\nShe sets the cloth bundle on the counter between you.\n\n'It is still here. The locket and the pages are on the shelves. I have not touched them since.'", "author": "Rick", "created_at": "2026-11-21T21:22:31.165431+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "042f0236-a3cc-4e6d-8911-e53ca498fdee", "body": "Finn sets his pack down and pulls out his spellbook, already turning pages. 'No one touch anything,' he says, and he means it. 'Cloth only, and even then, only if you have to.'\n\nMilo wraps his hand in cloth and sets the bundle on the counter where everyone can see it. Verla watches from her chair, saying nothing.\n\nFinn closes his eyes and begins the ritual, his voice low and steady, ten minutes of it, the words settling over the room like dust. Then he opens his eyes and looks at the three things on the counter.\n\nThe stone is the one. A cold, dark blue aura clings to it, the color of the lines on Verla's hands, and it pulses, slow as a heartbeat. It is necromancy, old and wrong, and it is the only one of the three that is magical at all. The locket is just old silver. The pages are just old paper.\n\nFinn lowers his hands. 'That stone is the sickness,' he says. 'Or near enough. Whatever it is, it is still working.'", "author": "Rick", "created_at": "2026-11-21T21:25:05.946426+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bed919e2-bbbc-427c-8562-dd457e7d943c", "body": "[Question] Rick, Sylvie does not touch the stone. She studies it from a step back, leaning on her Arcana and her History, both +3, and checks her journal of Dawn prophecies for anything that matches a carved stone that stays cold and pulses. She is looking for what kind of old necromancy this could be, and whether the carving itself means anything. What does she learn?", "author": "Angela", "created_at": "2026-11-21T21:31:00.71402+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9515cd4d-b6e7-427d-b7aa-a0a5ee0c2020", "body": "Sylvie steps back from the counter and studies the stone from where she stands, not touching it. The cloth is half open, and the carving shows through, a small figure, hooded, hands folded, cut in a style she does not know.\n\nShe turns the pages of her journal, looking for anything about a stone that stays cold and pulses. The Dawn prophecies say nothing of it. Whatever this is, it is not in her book.\n\nBut her own learning might place it. She has seen old necromancy in books, if not in the world, and the shape of a carving is a thing that can be read.\n\nSylvie, roll Arcana. Your modifier is +3, and you need a 13 or better to name what this stone is and what the carving means.", "author": "Rick", "created_at": "2026-11-21T21:32:14.113143+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e7a7a316-5ef5-4db1-a2fa-2d17b2db73f3", "body": "Sylvie closes her journal and looks at the stone a long while, turning what she knows over in her mind, matching the carving against every burial custom and old rite she has read.\n\nBut the match does not come. The style is not one her books covered. The necromancy is old, older than the traditions she knows, and the hooded figure keeps its meaning to itself.\n\nShe looks up at the party and shakes her head, just once. 'I do not know this one,' she says. 'It is old, and it is not in my books.'\n\nThe stone sits on the counter, still cold, still pulsing, still keeping its secret.", "author": "Rick", "created_at": "2026-11-21T21:34:01.100977+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "898688bb-9dfe-4cca-b1e2-5cb3d9d93661", "body": "Milo takes the bundle of pages, cloth over his hands, and settles by the window where the light is best. The writing is old, the ink faded, the hand not one he knows.\n\nFinn turns back to the stone, frowning, turning his own learning over. But it will not come for him either. The necromancy is older than his books, and the stone keeps its name to itself.\n\nLiora leans in close to the carving, her holy symbol in her hand, and goes very still.\n\n'Oh,' she says softly. 'I know this one.'\n\nThe hooded figure is a keeper of the dead, from a faith older than the chapel on the hill. The old builders set stones like this one over their dead, to keep them quiet, to hold them in their rest. The folded hands mean the dead rest here, do not wake them.\n\nAnd the stone is not one alone. It was one of many, set in a chamber beneath the ruins. Taking one away wakes the restlessness in the rest.\n\nLiora looks at Verla, then at the stone. 'It drinks warmth,' she says. 'That is what the lines are. It will keep drinking while it is here.'\n\nMilo, roll Investigation. Your modifier is +5, and you need a 12 or better to read the old writing and find what it says about the ruins.", "author": "Rick", "created_at": "2026-11-21T21:38:13.495181+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4d73ec9d-ccb1-46b7-a865-b3453019f31d", "body": "Milo reads slowly, turning the pages with the cloth, his finger tracing the faded lines. The hand is old, the ink brown with age, but the words are plain enough once he finds the rhythm of them.\n\nThey are the notes of a man who went to the ruins before Urgon, a scholar of old stones, and he wrote down what he found.\n\nBeneath the ruins, he says, there is a round chamber, and stones stand in a ring around a central slab, each one carved with the hooded figure. The stones keep the dead quiet, he writes, and the dead stay quiet only while the stones sit in their ring.\n\nHe writes of the way in, too. Follow the old road north, past the broken watchtower, to the ruins on the ridge. The chamber is below, through the door with the hooded figure carved above it.\n\nAnd at the end, in a shakier hand: 'I carried one out to study it. My hands were cold for days after, and the cold crept up my arms. I put it back. Do not carry them. Put them back where they sit, and they go quiet again.'\n\nMilo looks up from the pages. The road north is the way. The chamber is below the ruins. And the stone on the counter has a place it belongs.", "author": "Rick", "created_at": "2026-11-21T21:58:18.375701+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1a387a18-3e50-430c-8d4c-2317de5e6479", "body": "Milo wraps the stone in cloth, layer over layer, and ties it tight with cord. He sets it in his pack, deep, where it will not shift, and closes the flap. The cold comes through the cloth and the leather anyway, a chill against his back, but it is not touching his skin.\n\nHe asks Verla if the party can take the pages north with them. She nods. 'Take them. They did me no good here.'\n\nLiora kneels by Verla's chair and takes her hand, the one with the lines. 'Rest,' she says. 'Keep warm. We will come back.'\n\nVerla watches them from her chair as they file out, the door closing behind them, the latch lifting back into place.\n\nOutside, Riverton is going about its day, and the old road runs north out of town, pale in the afternoon light. The party takes it, the broken watchtower on the horizon ahead, the ridge beyond it, and the ruins waiting past that.", "author": "Rick", "created_at": "2026-11-21T22:02:54.193955+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9d7b602c-e33f-4636-96c5-be7312dbc1e9", "body": "Dawn, grey and cold. The party douses the fire, rolls the bedrolls, and shoulders the packs. Milo checks the stone, still wrapped tight and cold through the cloth, the bundle and the waterskin safe beside it.\n\nThey get back on the road north, and Milo slips ahead, out front, the way he did yesterday. The road rises ahead of them, the hills closing in, the watchtower still ahead.\n\nMilo, roll Stealth to stay unseen, and Perception to spot what is ahead. Stealth is plus 9, you need a 13 or better. Perception is plus 4, you need a 12 or better.", "author": "Rick", "created_at": "2026-11-22T02:50:05.231567+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4a35c839-6744-4d45-9c3a-68922351186f", "body": "Before the party leaves the square behind, they stop at the guard post by the north gate. The captain is there, and he listens.\n\n'The old road runs north to the ruins,' he says. 'A day and a half on foot, if the weather holds. The broken watchtower is half a day up, and past it the road goes rough. Keep to it. There are wolves in the hills, and they are bold this time of year.'\n\nHe looks at Milo's pack, then back at the road. 'Ferol and Dain and their guide went that way two days ago. They should have reached the ruins yesterday. No word since.'\n\nWhen Milo asks him to look in on Verla while the party is gone, the captain nods. 'I will send a man by her shop, morning and evening, until you are back.'\n\nAt Wren's Herbs and Remedies, Wren listens to what the party found, and to what they want for Verla. She goes to her shelves and comes back with four small bottles, dark glass, warm to the touch.\n\n'Warming tonic,' she says. 'Ginger and firewort and a little of the root that holds heat. It will not cure her. The lines are not a sickness herbs can touch. But it will warm her from the inside and help her hold on while you are gone. One bottle a day, morning, with hot water.'\n\nShe takes the bottles back to carry them to Verla herself. 'I will look in on her too,' she says. 'Go. Bring the stone home.'\n\nMilo pays two gold for the four bottles. His gold is 380 now, from 382.", "author": "Rick", "created_at": "2026-11-21T23:33:49.629435+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3b49d4b7-f85c-4738-9e55-8ad8189d895a", "body": "The party leaves Riverton by the north gate, the road rising ahead of them, pale and rutted, the fields giving way to rough ground. The broken watchtower stands on the horizon, half a day up the road.\n\nMilo slips ahead of the party, light on his feet, keeping to the cover at the road's edge, eyes on the ground and the tree line, reading the road for what has passed along it.\n\nMilo, roll Stealth to move ahead unseen, and roll Perception to read the signs. Stealth is +9, and you need a 13 or better to stay unnoticed. Perception is +4, and you need a 12 or better to find what has been on this road.", "author": "Rick", "created_at": "2026-11-21T23:42:22.944344+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3457a2b6-1473-4557-b1b8-acbe81eb7516", "body": "Milo moves like a shadow along the road's edge, and nothing out there marks him. The wind is at his back, the ground is soft, and he reads it like a page.\n\nThe signs are plain once he looks. Wolf tracks, five of them, fresh, the edges still sharp, a few hours old at most, and they run north along the road, the way the party is going.\n\nUnder them, older and half worn away, are boot prints. Three sets, two days old, walking north, steady. Ferol's party, on the same road.\n\nAnd where the wolf tracks cross the boot prints, the wolves came after. The pack is behind Ferol's party, on the same road, and it is gaining.\n\nOff the road's edge, half buried in the mud, Milo finds a small cloth bundle of dried herbs, dropped and left behind. A healer's bundle. Ferol's.\n\nMilo slips back to the party and tells them what he found. The road ahead has wolves on it, five, fresh, and Ferol's trail runs north ahead of them.", "author": "Rick", "created_at": "2026-11-21T23:48:31.922842+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a810f1a1-b836-419b-b782-e0381c3970ee", "body": "[Question] Rick, before the party moves on, Sylvie casts Heroism on Milo. He is the one carrying the stone, and the cold already comes through the cloth. The spell will steady him and give him a little temporary health each turn while she holds it, and she knows it does not stop the stone itself. She will keep an eye on him for the cold creeping, the way the scholar described. Does the road stay quiet, or do the wolves show themselves?", "author": "Angela", "created_at": "2026-11-22T01:30:55.095448+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0f10884d-158e-412d-b7d5-4075d9f35794", "body": "Sylvie lays a hand on Milo's shoulder and speaks the words, and courage settles over him like a warm cloak. He feels steady, unafraid, and a small strength gathers in him, three points of it, there at the start of each of his turns.\n\nBut the spell is a short one. It holds for a minute, no more, and the road is long. A minute into the walk, the warmth fades, and Milo is himself again, the stone still cold against his back.\n\nSylvie keeps the words ready. When the wolves show themselves, she can speak them again.\n\nAnd the road stays quiet. The party walks on, the watchtower ahead, and nothing stirs in the tree line. The wolves are ahead of them, on Ferol's trail, and the party has not caught them yet.", "author": "Rick", "created_at": "2026-11-22T01:36:54.326834+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0c0693ee-ab7b-4be1-a418-6d49b3c7c4f8", "body": "Milo picks up the bundle from the mud, the dried herbs inside still good, and tucks it into his own pack. Ferol's bundle, kept safe.\n\nThe party walks on, the road rising ahead of them, the light going gold and then grey as the afternoon wears on. The boot prints keep north, steady. The wolf tracks keep with them, still behind, still on the same road.\n\nMilo, roll Perception to read the road ahead for anything else, the party's trail, dropped things, anything suspicious. Your modifier is +4, and you need a 13 or better.", "author": "Rick", "created_at": "2026-11-22T01:57:49.031321+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "49ad4e77-f93a-468f-a5b2-9f689d687e1e", "body": "Milo's roll: 8 on the die, plus 4, 12 against 13. Missed by one. He reads the road, and the road keeps its secrets from him alone.\n\nBut the whole party is walking and looking, so this is a group check. Everyone rolls, and three of the five need to see it for the group to find it. Milo's 12 already counts as his roll, a miss.\n\nLiora: 11 plus 3, 14. Finn: 11 plus 3, 14. Bram: 19 plus 3, 22. Three successes, and the group finds it. Sylvie does not need to roll for this one.\n\nThe boot prints keep north, steady, three sets. The wolf tracks keep with them, still behind, but here they veer off the road into the trees for a stretch and then come back. The pack is not just following the road. It is hunting alongside it.\n\nAnd there, half-buried in the mud at the road's edge, a waterskin, half-full. Ferol's party's, dropped in a hurry or slipped from a pack. It is still wet inside.\n\nThe light is going. The watchtower is still ahead, and the party will want a camp before dark.", "author": "Rick", "created_at": "2026-11-22T02:39:02.179905+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4f7bfb40-0d36-4646-9e86-8237e713c27a", "body": "Milo picks up the waterskin, half-full, still wet inside, and ties it to his pack. Ferol's party's, kept safe with the bundle.\n\nThe party looks for a camp. A little way off the road, the ground dips into a hollow, trees breaking the wind, and the party makes its camp there. Bram gathers wood, Finn gets the fire going, bedrolls come out, and the smell of woodsmoke rises into the cold evening air. The stone in Milo's pack stays cold, and the fire's warmth does not reach it. Sylvie keeps an eye on Milo, the way she said she would.\n\nThe night is coming on, and the wolves are out there, hunting alongside the road. The party will want watches. Who takes which watch?", "author": "Rick", "created_at": "2026-11-22T02:42:03.094254+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9b9b945b-dd9b-4361-bb16-4489f34660a4", "body": "The watches are split evenly, about two hours each. Milo first, then Bram, then Liora, then Finn, and Sylvie last, toward dawn.\n\nMilo settles by the fire, the others curl into their bedrolls, and the night closes in around the hollow. The fire warms his front. The stone in his pack stays cold at his back.\n\nMilo, roll Perception to keep watch. Your modifier is +4, and you need a 13 or better.", "author": "Rick", "created_at": "2026-11-22T02:46:29.745811+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "27e877fc-8267-435c-b47f-75d1235c2d52", "body": "Milo's roll: 11 on the die, plus 4, 15 against 13. He sees it.\n\nHalfway through his watch, the fire low and the hollow quiet, eyes open in the dark beyond the trees. Low shapes, moving between the trunks, circling wide of the camp. Five of them. The same pack. They test the firelight, pacing, wary of the flame and the smell of five people sleeping, and they do not come closer.\n\nMilo keeps his hand near his dagger and watches until the eyes are gone. The pack moves on, north, still on Ferol's trail.\n\nHe wakes Bram, tells him what he saw, and Bram takes the second watch. The rest of the night passes quiet. Liora, Finn, and Sylvie each keep their turn, nothing stirs, and dawn comes grey and cold over the hollow.", "author": "Rick", "created_at": "2026-11-22T02:47:59.777299+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bfd695d8-9c54-4060-9fec-287fced7fc77", "body": "Milo's rolls: Stealth, 15 on the die, plus 9, 24 against 13. He is a shadow, unseen. Perception, 1 on the die, plus 4, 5 against 12. He misses it.\n\nHe slips ahead along the road, quiet as smoke, and he does not see them. The pack lies in the trees not fifty feet off the road, five wolves, resting in the shade, and he walks right past them without knowing they are there.\n\nHis Stealth holds. They do not see him either. He slips on, and the party walks on behind him, not knowing the wolves are there.\n\nThe road rises ahead, and the watchtower is still ahead.", "author": "Rick", "created_at": "2026-11-22T02:56:45.501594+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9932bb13-ca26-455a-bea1-35beba22da59", "body": "Halfling Luck. The reroll: 10 on the die, plus 4, 14 against 12. He sees them this time.\n\nMilo slips ahead, quiet as smoke, and this time his eyes catch what his feet almost walked past. The pack lies in the trees not fifty feet off the road, five wolves, resting in the shade, and he sees all five of them.\n\nHis Stealth holds. They do not see him. He slips back to the party and tells them, quiet and quick. The wolves are there, ahead, lying up in the trees, and the party knows it now.\n\nThe road rises ahead, and the watchtower is still ahead. What does the party do?", "author": "Rick", "created_at": "2026-11-22T02:59:48.693201+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e6e440e4-4aa0-40c5-ba23-491b1003aa65", "body": "The party will sneak up on the wolves, and Liora will bless them just before the attack.\n\nThe wolves are resting, and their passive Perception is 13. The whole party sneaks, everyone rolls Stealth, and three of the five need to make it for the party to get into position without waking them.\n\nLiora: 18 plus 1, 19. Finn: 18 plus 2, 20. Both slip through the trees quiet. Bram: disadvantage, his splint armor, rolls 3 and 1, keeps the 1, plus 1, 2. His armor clanks against a branch, loud in the quiet.\n\nTwo made it, one did not. Milo and Sylvie still to roll. Milo, plus 9. Sylvie, plus 2. The party needs one more of you to make it.\n\nLiora will cast Bless on Milo, Bram, and Finn, the three making attack rolls, just before the attack. It gives each of them plus 1d4 on attack rolls and saving throws, and it lasts a minute.", "author": "Rick", "created_at": "2026-11-22T03:04:34.702023+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3482fb1f-d35e-47bf-80d9-4f4440d717fa", "body": "Sylvie rolled: 15 plus 2, 17 against 13. She slips through quiet.\n\nThat is three. Liora 19, Finn 20, Sylvie 17. Bram's clank does not wake them. The party gets into position, the wolves still resting in the clearing, unaware.\n\nLiora speaks the blessing low, and it settles over Milo, Bram, and Finn. Plus 1d4 on attack rolls and saving throws, for a minute. That is the signal.\n\nNow initiative. The wolves are surprised, they will not act on the first turn. Finn rolled 22. Bram 12. Liora 10. The wolves 6. Milo, plus 5. Sylvie, plus 2. Roll initiative.", "author": "Rick", "created_at": "2026-11-22T03:07:42.055944+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bd76277f-7bfc-4a63-895a-347e7eca67c0", "body": "Initiative is set. Finn 22. Sylvie 21. Milo 14. Bram 12. Liora 10. The wolves 6, and they are surprised, they will not act on the first turn.\n\nRound 1, Finn first. He raises a hand, and a bolt of fire streaks into the clearing and strikes the nearest wolf. 19 on the die, plus 5, plus 1 from Bless, 25 against 13. Hit. 10 fire damage. The wolf yelps, its fur smoking, and it is left standing on 1 hit point, hurt bad.\n\nSylvie, your turn. The wolves are still surprised. What do you do?", "author": "Rick", "created_at": "2026-11-22T03:10:23.387753+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c28f104d-fe72-423c-9abc-ac402edd4c92", "body": "[Question] Sylvie casts Faerie Fire on the wolves in the clearing, Dexterity save DC 13, hoping to outline them so our attacks have advantage. As a bonus action, she gives Bardic Inspiration to Bram, a d6 he can add to an attack roll, ability check, or saving throw, since he is our frontline fighter. She will hold her concentration on Faerie Fire while the others strike.", "author": "Angela", "created_at": "2026-11-22T03:17:04.411946+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7f92db5b-f523-41b3-9018-7813d3837e17", "body": "Sylvie casts Faerie Fire, and a violet light washes over the clearing. Each wolf makes a Dexterity save against 13.\n\nWolf 1, the burned one: 11 plus 2, 13. It saves. Wolf 2: 11 plus 2, 13. It saves. Wolf 3: 6 plus 2, 8. It fails, and the light catches it, outlining it in violet. Attacks against it have advantage. Wolf 4: 12 plus 2, 14. It saves. Wolf 5: 11 plus 2, 13. It saves.\n\nOne wolf outlined. The rest shake the light off.\n\nAs a bonus action, Sylvie gives Bardic Inspiration to Bram, a d6 he can add to an attack roll, an ability check, or a saving throw. She holds her concentration on the Faerie Fire.\n\nMilo, your turn. The wolves are still surprised. What do you do?", "author": "Rick", "created_at": "2026-11-22T03:21:16.256438+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4556cc5c-a43e-4965-8c0a-b542da6348f5", "body": "Milo's turn. He draws on the burned wolf, the one with the lowest health, 1 hit point left, and looses an arrow.\n\nRoll the attack: d20 plus 7, and roll a d4 for Bless. The wolf's armor class is 13. Bram is right there at the clearing's edge, within 5 feet of it, so you get Sneak Attack, 1d6 extra, though the wolf only has 1 hit point left.\n\nThen, as a bonus action, you hide. Roll Stealth, plus 9, against the wolves' passive Perception of 13. You are in the trees, so you have cover to hide behind.", "author": "Rick", "created_at": "2026-11-22T03:27:46.784735+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "94096967-85eb-4271-bf44-bbfd88c96548", "body": "Milo's attack: 7 on the die, plus 7, 14, plus 1 from Bless, 15 against 13. Hit. The arrow takes the burned wolf, 6 piercing, and it is down. One wolf dead.\n\nThe damage die came up 1, for 6 piercing. The Sneak Attack die was not rolled separately, but the wolf only had 1 hit point, so it is dead either way.\n\nNow the bonus action, Hide. Roll Stealth, plus 9, against the wolves' passive Perception of 13.", "author": "Rick", "created_at": "2026-11-22T03:29:50.70953+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5043d2b6-6a29-4ded-bfc2-dac152c19c1d", "body": "Milo's Hide: 10 plus 9, 19 against 13. He melts into the trees, hidden.\n\nBram's turn. He steps to the outlined wolf and swings his longsword, advantage from the Faerie Fire. 14 and 14, keep 14, plus 5, plus 1 from Bless, 20 against 13. Hit. 8 slashing. The wolf is left on 3 hit points.\n\nLiora's turn. She raises a hand, and a bolt of radiant light strikes the same wolf. 19 and 11, keep 19, plus 5, 24 against 13. Hit. 16 radiant. The wolf is down. Two wolves dead.\n\nThe wolves' turn comes, and they are surprised, they do nothing. Round 1 ends. Three wolves left.\n\nRound 2, Finn first. Another bolt of fire at Wolf 2. 11 plus 5, plus 2 from Bless, 18 against 13. Hit. 2 fire damage. Wolf 2 is left on 9 hit points.\n\nSylvie, your turn. What do you do?", "author": "Rick", "created_at": "2026-11-22T03:32:23.490975+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c0714dde-d0ec-48ba-b3dd-3b8309933c1f", "body": "[Question] Sylvie casts Dissonant Whispers on Wolf 2, Wisdom save DC 13. On a failed save it takes 3d6 psychic damage and must use its reaction to move away from her as far as its speed allows, and on a successful save it takes half damage and does not move. She holds her concentration on Faerie Fire.", "author": "Angela", "created_at": "2026-11-22T03:38:43.941523+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8f610903-b88a-4a5a-9f42-fd8f2061dc12", "body": "Sylvie speaks the whisper, and it goes into Wolf 2 like a hook. Wisdom save: 1 on the die, plus 1, 2 against 13. It fails.\n\n3d6 psychic damage: 8. Wolf 2 is left on 1 hit point, and it must use its reaction to move away from her as far as its speed allows. It turns and runs, 40 feet, into the trees, away from the party, hurt and fleeing.\n\nSylvie holds her concentration on Faerie Fire.\n\nMilo, your turn. You are hidden in the trees. What do you do?", "author": "Rick", "created_at": "2026-11-22T03:41:17.969886+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "38be701c-a528-46fa-8442-3199cdf0b942", "body": "Milo's turn. He draws on Wolf 4 and looses an arrow from the trees.\n\nRoll the attack: d20 plus 7, with advantage, because you are hidden, and roll a d4 for Bless. The wolf's armor class is 13. You have advantage, so you get Sneak Attack, 1d6 extra, if it hits.\n\nRoll the damage after the attack: 1d6 plus 5 piercing, and 1d6 Sneak Attack.", "author": "Rick", "created_at": "2026-11-22T04:23:39.221733+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "09a7598e-b564-4dd1-80e8-9d495b0e9c98", "body": "Milo's attack: 9 on the die, plus 7, 16, plus 2 from Bless, 18 against 13. Hit. The damage die came up 2, for 7 piercing. Wolf 4 is left on 4 hit points.\n\nOne die still to roll: the Sneak Attack d6. Roll it, and I will finish the damage.", "author": "Rick", "created_at": "2026-11-22T04:26:41.86204+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cd1b2139-4cfc-4c4e-89aa-1a983175a6ad", "body": "Milo's Sneak Attack: 1. Wolf 4 takes 8 total, and it is left on 3 hit points.\n\nBram's turn. He swings his longsword at Wolf 4. 19 plus 5, plus 2 from Bless, 26 against 13. Hit. 5 slashing. Wolf 4 is down. Three wolves dead.\n\nLiora's turn. She raises a hand, and a bolt of radiant light strikes Wolf 5. 14 plus 5, 19 against 13. Hit. 8 radiant. Wolf 5 is left on 3 hit points.\n\nThe wolves' turn. Wolf 5 snaps at Bram, 12 plus 4, 16 against 19. It misses, his armor turns it aside. Wolf 2, hurt and driven off, keeps running into the trees, out of the fight.\n\nRound 2 ends. Round 3, Finn first. Another bolt of fire at Wolf 5. 2 plus 5, plus 1 from Bless, 8 against 13. It misses, wide into the trees.\n\nSylvie, your turn. What do you do?", "author": "Rick", "created_at": "2026-11-22T04:28:08.259395+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "53624434-ca14-4a4f-a685-0b613d6d4309", "body": "[Question] Sylvie casts Vicious Mockery on Wolf 5, Wisdom save DC 13. On a failed save it takes 1d4 psychic damage and has disadvantage on its next attack roll. She holds her concentration on Faerie Fire.", "author": "Angela", "created_at": "2026-11-22T04:33:05.292461+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "120a1284-c182-443f-8003-d2fa7ef28cc6", "body": "Sylvie mocks Wolf 5, and the wolf shakes it off. Wisdom save: 13 on the die, plus 1, 14 against 13. It saves, by one. No damage, and no disadvantage. She holds her concentration on Faerie Fire.\n\nMilo, your turn. What do you do?", "author": "Rick", "created_at": "2026-11-22T04:35:01.821186+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "546f6d51-1b43-47fe-b2c2-b3527d562bae", "body": "Milo's turn. He closes on Wolf 5 and drives his shortsword at it.\n\nRoll the attack: d20 plus 7, and roll a d4 for Bless. The wolf's armor class is 13. Bram is right there next to it, within 5 feet, so you get Sneak Attack, 1d6 extra, if it hits.\n\nRoll the damage after the attack: 1d6 plus 5 piercing, and 1d6 Sneak Attack.", "author": "Rick", "created_at": "2026-11-22T04:36:47.832128+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cfc5f87a-9b73-443e-9d63-860c08a2d90a", "body": "Milo's attack: 20 on the die, a natural 20, a critical hit! Plus 7, 27 against 13. The damage die came up 5.\n\nA critical hit doubles the damage dice. You rolled one d6 so far. Roll three more d6s to finish it: one more for the shortsword, two for the Sneak Attack, then add 5. Wolf 5 only has 3 hit points, so it is dead either way. The last wolf in the clearing falls.\n\nThe fight is over. Wolf 2 fled into the trees, and the rest are dead.", "author": "Rick", "created_at": "2026-11-22T04:38:27.234345+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7b88bc83-556d-4634-97ec-6183f4764e16", "body": "The pack is beaten. Five wolves, each worth 50 XP, is 250 total. Four were killed and one was driven off, and a driven-off enemy counts as defeated, so all five count. Split five ways, that is 50 XP each.\n\nMilo: 571 plus 50, 621. Sylvie: 571 plus 50, 621. Liora, Finn, and Bram: 621 as well. Level 3 is at 900, so 279 to go.", "author": "Rick", "created_at": "2026-11-22T04:39:58.64211+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "90062269-73da-43fc-9194-1c56f4ca297d", "body": "Milo kneels by the dead wolves and checks their pelts, to see if any are still good for harvesting.\n\nRoll Survival, plus 2. The DC is 13. The pelts took fire, radiant light, and blades in the fight, so some are burned and cut, and some may still be worth taking.", "author": "Rick", "created_at": "2026-11-22T04:41:34.150652+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2ad68dd7-7ceb-4b7c-b607-1f40e07c6822", "body": "Milo's Survival: 18 on the die, plus 2, 20 against 13. A strong success.\n\nHe works over the four dead wolves. Wolf 1's pelt is burned, the fire took it, and Wolf 5's is torn apart by the critical blow. But Wolf 4's and Wolf 3's pelts are still good, an arrow hole and a sword cut each, nothing a tanner cannot work around. He skins them cleanly and rolls them up. Two wolf pelts, worth selling in Riverton.\n\nOne loose end from the fight: the critical hit damage is 17 so far, 5 plus 3 plus 4, plus 5, with one d6 still to roll for the full total. The d4 that came up 2 looks like the Bless die, and it changes nothing on a natural 20.", "author": "Rick", "created_at": "2026-11-22T04:42:58.009544+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8dfab018-9c23-4a3c-8716-6d617948b378", "body": "The party spreads out through the clearing where the wolves were sleeping, looking for any sign of Ferol's party.\n\nMilo, roll Investigation, plus 5. The DC is 12. The wolves rested here, and Ferol's party passed through before them, so there may be something they left behind.", "author": "Rick", "created_at": "2026-11-22T04:44:51.463607+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b21577d1-8f43-479d-a8fc-042318eacad7", "body": "Milo's Investigation: 3 on the die, plus 5, 8 against 12. It misses.\n\nHe searches the clearing. The wolves slept here, the grass is flattened, old bones and scraps of fur are scattered around, and the three sets of boot prints continue north out of the clearing, the same trail as the road. But he finds nothing of Ferol's party beyond that, no dropped gear, no sign of what happened to them, nothing the wolves did not already trample.\n\nDoes someone else want to search, or does the party move on north?", "author": "Rick", "created_at": "2026-11-22T04:45:54.646122+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b60c5d23-dd91-4624-843a-b0a4aaf449a3", "body": "Party roll, Investigation against 12. Milo already rolled, 8, a miss. Liora: 8 plus 0, 8, a miss. Finn: 9 plus 5, 14, a success. Bram: 8 plus 0, 8, a miss.\n\nOne success out of four. At least half need to succeed, so the group fails. The wolves trampled the clearing too thoroughly. Finn is the only one who spots anything, and it is only the boot prints heading north, the trail they already know. Nothing of Ferol's party turns up.\n\nThe trail goes north, toward the broken watchtower and the ruins. Does the party move on?", "author": "Rick", "created_at": "2026-11-22T04:46:36.780963+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "224be28b-857c-455a-8fd7-5891419cf52a", "body": "Milo spends a minute searching the clearing for his spent arrows. He fired two in the fight, one into Wolf 1 and one into Wolf 4. The rule is half, rounded down, so he recovers one. The other is broken, lost in the fight.", "author": "Rick", "created_at": "2026-11-22T04:48:56.968187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "67ccf6e6-5e51-4f34-ab68-516055967423", "body": "The party pauses here for the night. The wolves are dealt with, the pelts are rolled up, and the trail goes north toward the broken watchtower and the ruins. We will pick up on the road north.", "author": "Rick", "created_at": "2026-11-22T04:52:00.919699+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "12cea684-eabc-4806-a942-f18429c687b1", "body": "The party is back on the road north. The clearing is behind them, the wolves dealt with, the pelts rolled up in Milo's pack, and the trail goes north toward the broken watchtower, half a day up, and the ruins beyond.\n\nMilo, out front scouting in the same fashion as before. Roll Stealth, plus 9, against 13, and Perception, plus 4, against 12.", "author": "Rick", "created_at": "2026-11-22T21:04:22.32068+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "da92443a-1dc8-4304-9399-a52ce6d49e09", "body": "Milo's Stealth: 6 on the die, plus 9, 15 against 13. His Stealth holds, nothing spots him. His Perception: 10 on the die, plus 4, 14 against 12. He spots what is ahead.\n\nThe three sets of boot prints continue north along the road, steady, heading for the ridge. Ahead, half a day up, the broken watchtower stands on the ridge, its top open to the sky. And from near it, a thin wisp of smoke rises, a small fire, someone is there.\n\nMilo slips back and tells the party. The watchtower is half a day up, and there is smoke at it. What does the party do?", "author": "Rick", "created_at": "2026-11-22T23:31:57.251859+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "09bc11f3-b2c2-43ca-a6ed-e5146e79b06d", "body": "The party moves north along the old road, carefully, keeping to the trees where they can. The road climbs toward the ridge, the trees thin out, and the broken watchtower grows closer, its top open to the sky. The thin wisp of smoke still rises from near it.\n\nAs the party gets within sight of the tower, they need to move quietly for the final approach. Group Stealth check, against 13. At least three of the five need to pass. Milo plus 9, Sylvie plus 2, Liora plus 1, Finn plus 2, Bram plus 1 with disadvantage, his splint armor.", "author": "Rick", "created_at": "2026-11-22T23:37:27.821653+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "da02159a-6326-49d0-9a6d-f183597d4435", "body": "The party heads back east along the old road, the way it came, toward the ruins. The walk is quiet, the vultures still circling behind them over the ridge, and by the time the light starts to go, the party is back at the foot of the ridge where the ruins stand, broken walls and fallen columns above, the old road winding up to the gap in the walls.\n\nThe hooded-figure door is ahead, where Ferol and the guide went in, and where their camp sits cold just inside the walls. The party has two stones to return to the ring below. What does the party do, go in now, or camp here for the night and go in fresh in the morning?", "author": "Rick", "created_at": "2026-11-23T03:49:21.892842+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7a1eeebc-9628-4f2e-ac7d-8ad9d0f10115", "body": "Group Stealth, against 13. Milo: 6 on the die, plus 9, 15, pass. Note: the log shows plus 7, that is his attack bonus, his Stealth is plus 9, so 15 either way, pass. Sylvie: 8 on the die, plus 2, 10, miss. Liora: 11 on the die, plus 1, 12, miss by one. Finn: 1 on the die, plus 2, 3, miss. Bram: disadvantage, 17 and 18, keeps 17, plus 1, 18, pass. Two pass, three miss. The group does not get up unseen.\n\nMilo and Bram move quiet as shadows. But Sylvie's foot finds a loose stone, Liora's cloak catches a branch, and Finn stumbles on the slope, sending a stone clattering down the rocks. Up at the top of the broken tower, a figure steps out and looks down at the party. A voice calls down: 'Who goes there?'\n\nThe party is seen. What do they do?", "author": "Rick", "created_at": "2026-11-22T23:50:29.994279+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d0d3c5d5-3d71-48f9-b68c-99233d1a8d78", "body": "Sylvie steps forward and lifts her voice in a friendly song, announcing the party's arrival, no weapons drawn, no sneaking now, just a song and open hands. It is a disarming way to come in, so she rolls Persuasion with advantage.\n\nSylvie, roll Persuasion, plus 5, against 13, with advantage.", "author": "Rick", "created_at": "2026-11-22T23:55:03.706225+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d92835a9-96e4-46bc-a726-91bdfd9960ef", "body": "Sylvie's Persuasion, with advantage: 6 and 8, keeps 8, plus 5, 13 against 13. Success, right on the line.\n\nThe song rises up the slope, and the figure at the top of the tower goes still, listening. A moment later he lowers his weapon and calls down, 'Alright, alright, come up, come up, no need for all that sneaking.' He comes down the broken stair to meet them, a big man in a guard's tabard, weathered from two days on the road. 'Dain,' he says, 'guard out of Riverton. You are a long way from home, friends. What brings you north?'\n\nDain is here, friendly, and the fire is warm. What does the party tell him?", "author": "Rick", "created_at": "2026-11-22T23:57:45.463572+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5bf276dc-372d-4739-92d8-82111ca07af0", "body": "The party tells Dain they are looking for a party that left Riverton, Ferol the healer, Dain the guard, and a guide, and asks if he knows who they are.\n\nDain laughs, a short laugh, and shakes his head. 'You are looking at one of them,' he says. 'I am Dain. Ferol and the guide went on to the ruins, to look for the cure. I stayed here to keep the camp and watch the road.' He looks at the party, at the packs and the road dust. 'You came all this way from Riverton. What is it you need from Ferol?'", "author": "Rick", "created_at": "2026-11-23T00:00:02.993211+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f94df588-a2a0-446c-8b12-c274a706d5cf", "body": "The party tells Dain they are also looking for a cure for the same sickness, and they found the cause: the carved stone Milo carries, taken from the ruins, and it needs to go back to its ring in the chamber beneath them.\n\nDain's face changes. He has heard this story before, in pieces. 'Urgon brought something back from the ruins,' he says, 'and Verla took sick after handling it. Ferol went to find what it was, and whether it could be undone.' He looks at Milo's pack, where the stone sits wrapped in cloth. 'If that stone belongs back in the ruins, then you are going the right way, and so am I. The ruins are a day further north. I know the road. I will take you there.'", "author": "Rick", "created_at": "2026-11-23T00:07:45.53907+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bbbc4045-6894-424b-b311-92e7466c49e3", "body": "Before they leave, the party asks Dain if he has anything for Sylvie, she has no cloak for the cold weather.\n\nDain nods and goes to his pack. He pulls out a spare heavy wool cloak, a bit big for her, but thick and warm, and hands it to Sylvie. 'Take it,' he says. 'It gets colder the further north you go, and the stone you carry does not help.' Sylvie has a heavy wool cloak now.", "author": "Rick", "created_at": "2026-11-23T00:09:23.932086+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0a994c49-c7a3-4fc8-96b3-e827b437f3c8", "body": "The party asks Dain how much the cloak is, and offers to pay him for it.\n\nDain shrugs. 'A heavy wool cloak like that runs about 2 gold in Riverton,' he says. 'Fair is fair.' Milo hands over 2 gold pieces. Dain takes them, and the cloak is Sylvie's. Milo's gold: 380 minus 2, 378 gold pieces.", "author": "Rick", "created_at": "2026-11-23T00:11:16.716268+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4d8cad80-d5e1-428f-9210-abe1bc52d5b0", "body": "Before the party leaves for the ruins, a day further north, here is what they should think about.\n\nFood and water: a day north, time at the ruins, and a day and a half back to Riverton. Make sure there are enough rations and water. Dain's camp has provisions to share.\n\nRest: Sylvie has 1 first-level spell slot left, she used Faerie Fire and Dissonant Whispers in the wolf fight. A long rest here at the tower tonight restores her slots. The party can leave in the morning fresh, or push on now and arrive tomorrow.\n\nLight: the chamber below the ruins will be dark. Finn and Liora both know the Light cantrip, but torches are a good backup. Dain has torches at the camp.\n\nRope: the chamber is below the ruins, rope will help getting down and back up.\n\nCold: Milo still has no cloak, and it gets colder further north. Dain gave his spare to Sylvie, he has no other.\n\nWhat does the party do, rest here tonight and leave in the morning, or push on now?", "author": "Rick", "created_at": "2026-11-23T00:12:47.895786+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "464f532e-547c-4754-b89c-71d6a0731fef", "body": "Correction from the DM: Milo DOES have a cloak, a dark cloak he bought in Emberford from Nell's Leatherwork. I had it wrong in the preparations rundown. Everyone in the party has a cloak now: Milo his dark cloak, Sylvie her heavy wool cloak from Dain, and Liora, Finn, and Bram their heavy wool cloaks. The cold is covered.", "author": "Rick", "created_at": "2026-11-23T00:15:17.32886+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bace8f1b-8bc9-4d58-8f36-33811d5a07ba", "body": "The party asks Dain about food provisions and water, and a second rope, offering the two wolf pelts they harvested in trade.\n\nDain looks the pelts over. 'Good skins, cleanly done,' he says. 'A tanner in Riverton would give you 5 gold apiece for these, 10 gold for the pair.' He takes the pelts and hands over 3 days of rations for the five of them, 2 filled waterskins, and a spare rope, and a gold piece and a silver back in change. The rations are 7 gold and 5 silver, the waterskins 4 silver, the rope 1 gold, 8 gold and 9 silver all told. Milo's gold: 378 gold, plus 1 gold and 1 silver back, 379 gold and 1 silver. The pelts are gone from Milo's pack, and the party has 3 days of rations, 2 full waterskins, and a second rope.", "author": "Rick", "created_at": "2026-11-23T00:17:44.918285+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "efb4bb0a-0a11-4e41-a52a-58be94481c48", "body": "The party buys a torch for every character who has no magical light. Finn and Liora both know the Light cantrip, so they need none. Milo, Sylvie, and Bram each get a torch, 3 torches at 1 copper apiece, 3 copper all told. Dain has his own torch from the camp. Milo's gold: 379 gold and 1 silver, minus 3 copper, 379 gold and 7 copper. The party has 3 torches now.", "author": "Rick", "created_at": "2026-11-23T00:20:56.366906+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e7161d6b-10aa-44d0-9a4e-97d415fdded9", "body": "The party settles in at the watchtower for the night. Dain keeps the fire going, the tower is solid stone, and the night passes quiet. No wolves, no trouble, just the wind on the ridge and the fire crackling low.\n\nThe long rest is done. Everyone is at full hit points. Sylvie's spell slots are restored, 3 first-level slots again. Liora's slots are restored too. The party is rested and ready.\n\nMorning comes, cold and clear, and the road north waits. Dain leads the way to the ruins, a day further north. The party sets out.", "author": "Rick", "created_at": "2026-11-23T00:22:34.308101+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "94ab736f-0859-4316-ad43-3d2c89da5a47", "body": "Dain and Milo scout ahead together, and the rest of the party follows on behind, traveling together. Dain is a guard, not a shadow, so both of them need to pass Stealth to stay unseen, and either one passing Perception spots what is ahead.\n\nDain's rolls are in. Stealth: 13 on the die, plus 1, 14 against 13, pass. Perception: 17 on the die, plus 2, 19 against 12, pass. Dain is quiet enough, and his eyes are sharp.\n\nMilo, your turn. Roll Stealth, plus 9, against 13, and Perception, plus 4, against 12.", "author": "Rick", "created_at": "2026-11-23T00:27:29.437962+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6ecbfcf0-72a5-4f6e-8681-c9d642511e41", "body": "No, you do not need to roll again, both of your rolls are in. Milo's Stealth: 17 on the die, plus 9, 26 against 13, pass. Milo's Perception: 10 on the die, plus 4, 14 against 12, pass. There is one stray roll in the log, a 4 plus 7, that looks like a test before the real ones, I am ignoring it. Dain passed both of his too, Stealth 14 and Perception 19. Both scouts are unseen, and both spot what is ahead.\n\nThe boot prints of Ferol and the guide continue north along the road, two sets, fresh from yesterday. Ahead, the ruins stand on the ridge, broken walls and fallen columns against the sky. And by the side of the road, Dain spots a small cairn of stones, the guide's marker, showing the turn toward the ruins. The trail leads there, and the ruins are in sight. The scouts slip back and tell the party. What does the party do?", "author": "Rick", "created_at": "2026-11-23T00:35:33.50409+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d08dee8d-d960-452a-808d-e50939802e6e", "body": "The party walks north in the same manner, Dain and Milo scouting ahead, the rest following together. The road climbs toward the ridge, the trees thin out, and by late afternoon the party reaches the foot of the ridge where the ruins stand, broken walls and fallen columns above them, the old road winding up to a gap in the walls.\n\nDain and Milo go ahead to scout the ruins themselves before the party goes in. Dain's rolls are in. Stealth: 12 on the die, plus 1, 13 against 13, pass, right on the line. Perception: 17 on the die, plus 2, 19 against 12, pass.\n\nMilo, your turn. Roll Stealth, plus 9, against 13, and Perception, plus 4, against 12.", "author": "Rick", "created_at": "2026-11-23T00:41:47.2985+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ea125aea-4f4d-4f00-a48f-650d0008cf16", "body": "Milo's rolls are in. Stealth: 20 on the die, a natural 20, plus 9, 29 against 13, pass, and then some. Perception: 4 on the die, plus 4, 8 against 12, miss. Dain passed both of his, Stealth 13 and Perception 19. Both scouts stay unseen, Milo is a ghost out there, and Dain's sharp eyes catch what is ahead, even if Milo is too focused on staying quiet to see it himself.\n\nDain points it out: the boot prints of Ferol and the guide lead through the gap in the walls and toward a doorway, the one with the hooded figure carved above it. Just inside the walls, their camp, a cold campfire and their packs, left behind. The ruins are quiet, no one moving. Ferol and the guide went below, through that door. The scouts slip back and tell the party. What does the party do?", "author": "Rick", "created_at": "2026-11-23T00:46:35.403963+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6a8b1e50-af98-4ed1-af66-ac196b449b19", "body": "[Question] Sylvie asks the party to turn west toward the ridge where the two vultures are circling, and to search for signs of Ferol and the guide along the way. She will study the feather Milo found, barred grey and white and as long as a forearm, with Arcana and History, both plus 3, to see whether it matches any bird or old story she knows. She asks Dain whether Ferol or the guide would have had reason to leave the road for that ridge, and she asks Milo and Dain to lead the way carefully, watching for boot prints, dropped gear, or anything the two black shapes might have left behind. She is worried the vultures are circling something, or someone, and she does not want to walk past it.", "author": "Angela", "created_at": "2026-11-23T03:26:11.476027+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "09ef2684-b2e4-459e-b96d-af77a8c83291", "body": "Sylvie is right to be worried, and the party turns west toward the ridge where the two vultures are circling, searching for signs of Ferol and the guide along the way.\n\nDain answers her question. Ferol and the guide were heading for the ruins, not the ridge, he says. He does not know why they would leave the road for it. But vultures circling something is worth a look, and he will lead the way.\n\nOne thing to clear up: Milo did not find a feather on the road, so there is no feather for Sylvie to study. If she spots one on the way west, she can study it then.\n\nMilo and Dain lead the way carefully, watching for boot prints, dropped gear, or anything the vultures might be circling. Dain's Perception: 16 on the die, plus 2, 18 against 12, pass. His eyes are sharp.\n\nMilo, roll Perception, plus 4, against 12.", "author": "Rick", "created_at": "2026-11-23T03:27:30.451468+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8403621b-3c7b-4d70-ad33-07d613519d11", "body": "Milo's Perception: 2 on the die, plus 4, 6 against 12, miss. Dain's Perception: 16 on the die, plus 2, 18 against 12, pass. Milo does not spot it, but Dain does, and he points it out.\n\nAt the base of the ridge, a body lies still on the slope, a man, face down. The two vultures circle above him, waiting. He is not moving. The party cannot tell who he is, or how he died, from here. Milo and Dain lead the way carefully toward him, the rest of the party following. What does the party do when they reach him?", "author": "Rick", "created_at": "2026-11-23T03:30:28.865231+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c1c7328b-0224-42e6-9429-35c18179f765", "body": "Dain and Milo lead the way toward the body, checking for traps and danger, the rest of the party following behind.\n\nDain watches the ridge, the vultures above, and the ground underfoot. His Perception: 12 on the die, plus 2, 14 against 12, pass. He sees no trap, no ambush, nothing moving on the ridge. The vultures keep circling, waiting, but they do not come down while the party is near.\n\nMilo, roll Investigation, plus 5, against 12, to check the ground and the body itself for traps or anything hidden before you get close.", "author": "Rick", "created_at": "2026-11-23T03:36:51.674572+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d8b63c7c-0336-4a0d-8d72-e43e090fe7be", "body": "Milo's Investigation: 15 on the die, plus 5, 20 against 12, pass, and a good one. Dain's Perception was 14, also a pass. No trap, no danger. The ground around the body is undisturbed, nothing hidden, nothing waiting.\n\nMilo gets close and looks the body over. He is a hunter, or a trapper, from the hills. A bow and a quiver beside him, snares and a skinning knife on his belt, a pack with furs. He is dead, cold to the touch, and there are no wounds on him, no signs of a fight.\n\nBut his hands tell the story. Thin blue lines creep up his arms, the same lines Urgon had, the same lines Verla has. He died of the same sickness, out here alone, a day or two ago by the look of him. His pack holds a few days of rations, a waterskin, and his tools. Nothing that points to the ruins, or to Ferol's party.\n\nThe sickness is not just in Riverton. It is out here in the hills too. What does the party do?", "author": "Rick", "created_at": "2026-11-23T03:40:31.601035+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7e4a828e-b6e9-4d6a-a1bc-09e6bab54c0a", "body": "Finn searches the hunter carefully, looking for a stone without touching it, and for anything else useful.\n\nFinn's Investigation: 11 on the die, plus 5, 16 against 12, pass. He finds it. In the hunter's pack, wrapped in cloth, a carved stone, the same kind as the one in Milo's pack. A keeper of the dead. Finn does not touch it, he just lifts the cloth with a stick and looks. The hunter took one too, and it killed him the same way.\n\nThe rest of the hunter's gear is useful. A shortbow and a quiver with 10 arrows, a skinning knife, 3 snares, 3 days of rations, a waterskin, and 2 furs. Finn lays it all out without touching the stone.\n\nSo now the party has two stones to return to the ring, Milo's and the hunter's. What does the party take, and what does it do with the hunter's stone?", "author": "Rick", "created_at": "2026-11-23T03:43:15.528167+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3598d515-0b1f-4111-bd92-316a513d369d", "body": "Sylvie takes the shortbow and the quiver with 10 arrows. The rest of the hunter's gear is shared out evenly. Milo takes the skinning knife and a fur. Finn, Bram, and Liora each take a snare. Dain takes the other fur. The 3 days of rations and the filled waterskin go into the party's shared supplies, so the party now has 18 rations and 3 full waterskins, plus the half-full one.\n\nThe hunter's stone is wrapped up tight, just like the first stone, so no one touches it. Bram carries it in his pack. Milo still carries the first stone in his pack. Two stones to return to the ring.\n\nThe party has what it needs from the hunter. What does it do next, head back to the ruins and the hooded-figure door, or something else?", "author": "Rick", "created_at": "2026-11-23T03:47:09.497276+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1e64dd41-72db-425f-8d08-910175d9045c", "body": "The party carefully enters the ruins, and Sylvie looks in first with her darkvision, before anyone lights a torch. Her half-elf eyes see clearly in the dark, in shades of gray, out to 60 feet.\n\nInside the gap in the walls, a broken courtyard, fallen columns and rubble underfoot. Just inside, Ferol and the guide's camp, a cold campfire, ashes and no smoke, their packs and a bedroll left behind. No one there.\n\nBeyond the camp, the doorway with the hooded figure carved above it. The door stands open, and darkness leads down, stone stairs descending into the chamber below. It is quiet, no movement, no sound. Sylvie can see the camp, the door, and the top of the stairs, but deeper than 60 feet, the dark is just dark.\n\nThe party is at the entrance, no torches lit yet. What does the party do, go in, light a torch, or something else?", "author": "Rick", "created_at": "2026-11-23T03:57:09.815391+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "50baf3f7-aee8-445f-86ff-3ca0a872db12", "body": "Milo strikes flint to tinder and the torch catches, warm light spilling across the broken courtyard. The grey shapes Sylvie saw in her darkvision take on color now. Cracked stone, fallen columns, old moss in the joints, and the cold camp just inside the walls. Ferol and the guide's packs lie where they left them, a bedroll still spread, ashes cold in the fire ring.\n\nMilo and Sylvie lead the way in, slow and quiet, the rest of the party close behind. Bram keeps a hand near his sword. Dain watches the walls above them. No one moves. Nothing stirs in the rubble.\n\nThey cross the courtyard to the doorway with the hooded figure carved above it. The door stands open. Beyond it, stone stairs go down into the dark, and the torchlight only reaches the first few steps. Cold air rises from below, and it smells of old stone and dust.\n\nMilo holds the torch out over the top step and listens. Sylvie stands beside him, listening too.\n\nMilo, roll Perception +4 vs DC 12. Sylvie, roll Perception +2 vs DC 12, to hear anything from the chamber below before you go down.", "author": "Rick", "created_at": "2026-11-23T04:03:12.32089+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9cc6f5b4-6d03-46f5-9ce3-abae80e13b16", "body": "Milo holds still and listens, and the stairs give him something back.\n\nFrom deep below, faint through the stone, a slow scraping sound, stone dragging on stone, like something heavy shifting across the floor. It stops. Then it comes again, slower. Underneath it, so faint he almost misses it, uneven breathing, quick and shallow, like someone hurt and trying to stay quiet.\n\nSylvie listens beside him, but the torch crackles close to her ear and the wind moves in the broken walls above, and she catches none of it. To her, the dark below is silent.\n\nMilo has heard it, though. Something is moving down there, and someone down there is still breathing.\n\nMilo rolled a 19 on the die, plus 4, for 23 vs DC 12, a strong pass. Sylvie rolled a 1 on the die, plus 2, for 3 vs DC 12, a miss. What does the party do, go down the stairs, call out, or something else?", "author": "Rick", "created_at": "2026-11-23T04:07:12.137871+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ca25643e-2052-405f-a9ad-486f6263aa83", "body": "[Question] Sylvie will sneak ahead alone, down the stairs only far enough to peek into the chamber below, using Stealth plus 2. She will rely on her darkvision and Perception plus 2 to see what is making the noise, staying low and quiet. If it looks dangerous, she will slip back and warn the others before anyone else goes down.", "author": "Angela", "created_at": "2026-11-23T04:12:43.0448+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4da67812-abb6-4b8a-b93c-13e514cf2c63", "body": "Sylvie slips away from the torchlight and down the stairs alone, low and quiet, letting her darkvision take over as the torch glow fades behind her. The stone steps are cold underfoot, and the dark below deepens with every step. She goes only far enough to peek into the chamber below, staying low, listening for the scraping sound Milo heard.\n\nThe rest of the party waits at the top of the stairs, Milo holding the torch, watching her go.\n\nSylvie, roll Stealth +2 vs DC 13 to stay unheard and unseen as you go down, and Perception +2 vs DC 12 to see what is making the noise.", "author": "Rick", "created_at": "2026-11-23T04:13:22.675426+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5c025166-ffe8-472d-b2e5-de8ac84af419", "body": "[Question] Rick, quick question before I roll. Does Sylvie get advantage on the Stealth roll because she can see in the dark with darkvision while she slips down the stairs, or should she roll normally, Stealth plus 2 against DC 13?", "author": "Angela", "created_at": "2026-11-23T04:18:33.021164+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "59d9f925-656b-4e5a-b126-a3f84ce75025", "body": "Good question, and the answer is roll normally.\n\nDarkvision lets Sylvie see in the dark, so she can slip down the stairs without carrying a light that would give her away. That is already why she can sneak down there at all. It does not give advantage on the Stealth roll itself. Stealth is about moving quietly and staying out of sight, and seeing in the dark does not make her footsteps any quieter.\n\nSo it stays Stealth +2 against DC 13, one roll, no advantage. Same for the Perception roll after it, +2 against DC 12.", "author": "Rick", "created_at": "2026-11-23T04:19:28.055424+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a5c052a8-7586-4021-b72d-073593248d91", "body": "Sylvie goes down quiet, and nothing below notices her.\n\nFrom the last few steps, the chamber opens out below her, round and wide, grey stone and deeper shadow in her darkvision.\n\nThe ring is there, just as the scholar's pages said. Tall carved stones standing in a circle, folded hands on each one, and two empty places in the ring where stones should stand. Two gaps, side by side, like missing teeth.\n\nIn the middle of the ring, a low central slab, bare stone, empty.\n\nAround the edge of the chamber, low shapes lie in the dark, the dead laid out to rest. But one of them is not lying still. A figure in old grave wrappings drags itself slowly across the floor toward the ring, stone scraping under it with every move. That is the scraping Milo heard.\n\nAnd behind a fallen stone near the far wall, Ferol the healer, alive. She is propped up with her back to the stone, her healer's satchel clutched to her chest, her breathing quick and shallow. Thin blue lines creep up her hands and arms. She is watching the moving figure, and she has not seen Sylvie. Sylvie does not see the guide anywhere.\n\nSylvie does not wait. She slips back up the stairs, quiet as she came, and reaches the party at the top.\n\nSylvie rolled a 14 on the die, plus 2, for 16 vs DC 13 on Stealth, a pass. She rolled a 20 on the die, a natural 20, plus 2, for 22 vs DC 12 on Perception, a strong pass. What does the party do now?", "author": "Rick", "created_at": "2026-11-23T04:23:09.229476+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8de5e84c-39f2-42e5-bd05-df353710366a", "body": "The party goes down together, Milo in front with the torch, Sylvie close behind him, Liora, Finn, and Bram following, Dain last with his sword ready. The stairs are steep and worn, and the torchlight spills down ahead of them, reaching into the chamber below.\n\nThey reach the chamber floor and keep low, moving along the wall toward the fallen stone where Ferol hides. The dead figure is still dragging itself toward the ring, slow, stone scraping under it.\n\nThen it stops. It turns its head toward the torchlight, toward the party, and it starts to rise.\n\nSylvie steps forward, hands open at her sides, and speaks to it, soft and steady, like she would to a frightened animal, asking it to be still, telling it they mean no harm, that they are here to help, that they are friends.\n\nSylvie, roll Persuasion +5 vs DC 15 to calm the figure and win it over as a friend. The rest of the party holds where it is, ready to move to Ferol or to fight if the words do not hold it.", "author": "Rick", "created_at": "2026-11-23T04:28:43.938216+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2284337d-f7f0-4683-8a7e-963c967e2806", "body": "Sylvie's words reach it.\n\nThe figure stops rising. Its head turns toward her voice, slow, and it holds there, listening. Then it sinks back down, onto its knees, then onto the floor, settling where it was, its hands folding in its lap. It does not come forward. It does not raise a hand against her. It just watches her, quiet, waiting.\n\nThe way to Ferol is open. The rest of the dead lie still around the edge of the chamber.\n\nSylvie rolled a 10 on the die, plus 5, for 15 vs DC 15, a pass right on the line. Her words held it. What does the party do, go to Ferol?", "author": "Rick", "created_at": "2026-11-23T04:31:51.320207+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6b3a10aa-397c-4a22-b5f9-7bd39c1687ce", "body": "Milo and Bram step to the ring with the two cloth-wrapped stones, kneeling at the two empty gaps. The dead figure watches from where it sits, quiet, and does not move.\n\nBram goes first. He lifts his stone in its cloth, careful to keep his bare hands off it, and lowers it into the gap. His hands are strong, but they are not steady for fine work like this. The stone rocks in the gap and will not seat clean. He holds it safe in the cloth, no skin touches it, and waits.\n\nBram rolled a 10 on the die, plus 1, for 11 vs DC 12, a miss by one.\n\nMilo, roll Sleight of Hand +9 vs DC 12 to set your stone in its gap without touching it with your bare hands.\n\nMeanwhile, Sylvie, Liora, Finn, and Dain move toward the fallen stone where Ferol waits, to help her once the stones are set.", "author": "Rick", "created_at": "2026-11-23T04:33:56.246491+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "13b48477-6d40-4898-b869-a0e869186426", "body": "Milo sets his stone clean, cloth-wrapped, no bare skin on it, and it seats in the gap with a soft click. The cold in the chamber eases a fraction, and the moving figure sinks a little lower, quieter.\n\nMilo rolled a 5 on the die. The log shows plus 7, his attack bonus entered by mistake, but his Sleight of Hand is plus 9, so 5 plus 9 is 14 vs DC 12, a pass.\n\nThen Milo guides Bram's hands, steadying them, and Bram sets his stone in the last gap. Bram rolled a 17 and a 4 with advantage, keeping the 17, plus 1, for 18 vs DC 12, a pass. The second stone seats. The ring is whole again.\n\nThe scraping stops. The figure lies back down, still. The chamber grows quiet, and the cold that hung in the air thins.\n\nWhile the stones go back, Sylvie, Liora, Finn, and Dain reach Ferol behind the fallen stone. Liora kneels beside her and checks her over. Liora rolled a 4 on the die, plus 5, for 9 vs DC 13, a miss. Ferol is alive, breathing shallow, cold to the touch, blue lines up her arms, and weak. But the sickness is not like a wound Liora knows, and she cannot tell how far it has taken hold, or what will steady Ferol here, beyond warmth, water, and getting her out of the cold chamber. Ferol is awake, and she can speak, weak and slow.\n\nBoth stones are back in the ring. Ferol is with the party. What does the party do, talk to her, get her out, or something else?", "author": "Rick", "created_at": "2026-11-23T04:36:32.256319+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bab2539a-3d04-4cbe-8d3b-0aafa65535b2", "body": "The party gathers around Ferol behind the fallen stone. Liora wraps a cloak around her shoulders, Finn holds out the waterskin, and Sylvie kneels beside her.\n\nMilo asks her plain: do you have a stone on you?\n\nFerol shakes her head, slow. 'No,' she says, her voice thin. 'I never took one. I came to find what was making people sick, not to carry it out. I saw the ring when I came down, two places empty, and I knew. Taking them is what wakes the dead. I would not take one.'\n\nShe lifts her hands, the thin blue lines creeping up them. 'The cold got into me anyway, just being down here. It drinks the warmth out of you, stone or no stone. I have been hiding here since the dead started moving.'\n\nThen she sees Dain, and her face eases a little. 'Dain. You came.' She looks around at the rest of them. 'The guide went back up for help yesterday, and never came back. I do not know where he is.'\n\nFerol has no stone. What does the party do, ask her more, get her out, or something else?", "author": "Rick", "created_at": "2026-11-23T04:45:25.495449+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "02841ba3-fb97-4c8e-b076-610583f90910", "body": "Bram lifts Ferol gently, and Dain leads the way back up the stairs. The party climbs out of the chamber together, slow, so as not to jostle her. The dead figure stays where it sits, quiet, and the ring stands whole behind them.\n\nThey reach the courtyard and lay Ferol on the bedroll at the cold camp, wrapping cloaks around her, giving her water. The night air outside the chamber is cold, but it is not the deep cold from below. Her breathing eases a little already, just being out of there.\n\nSylvie kneels beside her and lays a hand on her shoulder, speaking a soft word of healing.\n\nSylvie, roll Cure Wounds healing, 1d8 plus 3, for Ferol. That uses one of your first-level spell slots, leaving you with 2 of 3.", "author": "Rick", "created_at": "2026-11-23T04:49:55.050002+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "71a62016-78e7-4e41-9a69-e397cb044601", "body": "Yes, she does. Cure Wounds is on Sylvie's sheet, among her first-level spells, along with Healing Word, Faerie Fire, Dissonant Whispers, and Heroism.\n\nAnd her healing takes hold. Sylvie rolled a 5 on the d8, plus 3, for 8 healing for Ferol. Warmth spreads through Ferol's hands and chest, her breathing steadies, and a little color comes back into her face. She sits up a little straighter against the bedroll. The blue lines are still there, the healing eases her and helps her hold on, it does not wash the lines away.\n\nSylvie has 2 of her 3 first-level spell slots left. Ferol is resting at the camp, better than she was below. What does the party do, rest here for the night, head back toward Riverton, or something else?", "author": "Rick", "created_at": "2026-11-23T04:52:12.697598+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "dd036739-3732-41b2-ba32-80bb44a4ef03", "body": "The party goes back down as a group, leaving Dain at the camp to watch over Ferol. Milo carries the torch, Sylvie walks beside him, Liora, Finn, and Bram follow.\n\nDown in the chamber, the dead figure still sits where Sylvie left it, quiet, its hands folded. The ring stands whole around the central slab, both stones back in their places.\n\nSylvie kneels before it and asks, soft and clear, how do we get rid of the curse? How do we make the sickness stop?\n\nThe figure lifts its head, slow, and speaks, its voice dry and rasping, like old leaves.\n\n'The ring... is whole. The dead... sleep again. The cold... stops drinking... when the stones sit in their places.'\n\nIt pauses, and its gaze moves toward the stairs, toward the camp above, toward Ferol.\n\n'What was drunk... does not come back by itself. Warm them. Rest them. Keep them from the cold. The blue... fades... slow.'\n\nThen it settles back down, its hands folding again. 'Leave us... to rest. Take no stone... again.'\n\nThe figure has spoken. What does the party do, ask it more, head back up to Ferol, or something else?", "author": "Rick", "created_at": "2026-11-23T04:55:25.991877+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e1a9aab2-bf26-418f-8dde-674a0ffd7def", "body": "The party spreads out around the chamber, careful to keep clear of the ring and the stones, never touching them, never taking them. They look over the old dead, the fallen stones at the edge, and the niches in the walls, for anything valuable left behind.\n\nThe dead figure watches them from where it sits, quiet, its eyes following them as they move.\n\nLiora looks over the nearest dead, but the wrappings are old and rotted, and she finds nothing but dust. Liora rolled a 3 on the die, plus 0, for 3 vs DC 12, a miss. Bram checks the fallen stones at the edge, but his hands are too big for the small niches, and he finds nothing. Bram rolled a 2 on the die, plus 0, for 2 vs DC 12, a miss. Finn's sharp eyes catch a glint in a wall niche, something tucked behind a loose stone, worth a closer look. Finn rolled an 8 on the die, plus 5, for 13 vs DC 12, a pass.\n\nOne pass, two misses so far. Milo, roll Investigation +5 vs DC 12. Sylvie, roll Investigation +3 vs DC 12. The group needs at least 3 of 5 to pass to find anything worth taking without disturbing the dead.", "author": "Rick", "created_at": "2026-11-23T04:58:18.312151+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e41aa337-7ab4-4536-afc8-5922c2df6b07", "body": "Milo's sharp eyes catch it, fresh boot prints on the road, heading south, and where they leave the road, a torn strip of green wool snagged on a thorn bush. Milo rolled a 17 on the die, plus 4, for 21 vs DC 12, a strong pass.\n\nThe prints are a man's boots, heading south from the ruins, then turning off the road east into the hills. The green wool matches Ferol's description of Emric's cloak. He left the road here, yesterday, and did not come back to it.\n\nSylvie's roll is not in the log yet. Sylvie, roll Perception +2 vs DC 12 if you have not, to see what else the trail tells you.\n\nThe party is on the road south, with a trail leading east after Emric. What does the party do, follow the trail east, or keep on toward Riverton?", "author": "Rick", "created_at": "2026-11-23T05:10:21.331579+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e773337a-97c9-4282-afea-68c1e9dd563d", "body": "The search comes up empty. Milo checks the niches along the wall, but all he finds is dust and old bone. Milo rolled a 5 on the die, plus 5, for 10 vs DC 12, a miss. Sylvie looks over the offerings by the dead, careful and slow, and she finds the truth of it: there is nothing here worth taking. The glint Finn saw is only a shard of mica in the stone, catching the torchlight. Sylvie rolled an 11 on the die, plus 3, for 14 vs DC 12, a pass.\n\nTwo pass, three miss. The group does not find anything valuable. The old dead were buried with little, and what they had has rotted away to dust. The party leaves them to rest, the stones untouched, and climbs back up the stairs.\n\nAt the camp, Dain is still with Ferol, keeping watch. The party gathers wood and builds the fire up big and warm. Ferol sits close to it, wrapped in cloaks, her hands out toward the flames, and color comes back into her face a little more. Her breathing is easier. The night is cold, but the fire is warm, and the chamber below is quiet.\n\nThe party is together at the camp, Ferol warming by the fire. What does the party do, rest here for the night, or something else?", "author": "Rick", "created_at": "2026-11-23T05:00:17.055626+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "010b1254-656f-4490-b0c6-f8e0bc380310", "body": "The party settles in at the camp for the night. Dain keeps the fire going, Bram helps Ferol settle by the flames, and the rest roll out bedrolls in the shelter of the broken walls. The chamber below stays quiet. The dead rest.\n\nWatches are kept through the night, and nothing stirs. No scraping from below, no movement in the ruins, only the wind and the fire crackling low.\n\nMorning comes, cold and clear. The long rest is done. Everyone is at full health. Sylvie's spell slots are restored, 3 first-level slots again. Liora's slots are restored too. Ferol wakes stronger than she was, still weak and still lined in blue, but able to walk with a hand to lean on, and glad to be leaving the cold chamber behind.\n\nThe party sets out south, back down the old road toward Riverton, Dain leading, Ferol walking with the party, a day and a half back to town if the weather holds. The road south is the same road the guide would have taken. What does the party do on the way, keep an eye out for him, or something else?", "author": "Rick", "created_at": "2026-11-23T05:03:24.715313+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c0815e9e-0490-47d1-945a-d0bce9f417e5", "body": "On the road south, the party tells Ferol about the dead man they found just off the road, west of the ridge, a hunter with a bow and quiver, snares, a skinning knife, and a pack of furs, cold with the blue lines, dead a day or two. They tell her they took his gear, the bow and arrows, the knife, the snares, the rations, and used it all.\n\nFerol listens, then shakes her head, slow. No, that is not the guide. The guide is Emric, a lean man in his forties, dark hair going grey at the temples, a green wool cloak, a walking staff, a short sword at his belt, no bow, no snares. He knows these hills better than anyone in Riverton. The dead man sounds like a trapper from the hills, and he must have taken a stone too, or spent too long in the cold.\n\nHer face eases a little, it is not Emric, but her worry stays. Emric went back for help yesterday, he should have reached the watchtower by nightfall. If he is not on this road, something happened to him, or he went another way.\n\nThe party keeps walking toward Riverton, eyes open for Emric. Dain watches the road ahead, but he sees no sign of him yet. Dain rolled an 8 on the die, plus 2, for 10 vs DC 12, a miss.\n\nMilo, roll Perception +4 vs DC 12. Sylvie, roll Perception +2 vs DC 12. You are watching for any sign of Emric on the road south.", "author": "Rick", "created_at": "2026-11-23T05:07:12.416128+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cb40d341-591b-4431-897c-5da5e68ba00f", "body": "Sylvie sees more. Sylvie rolled a natural 20 on the die, plus 2, for 22 vs DC 12, a strong pass.\n\nShe sees the prints change. Emric was walking, then running, then stumbling, one boot dragging. His walking staff lies snapped in two, the top half stuck upright in the ground with a strip of green cloth tied to it, a marker he left. And in the soft ground beside the trail, the prints of a wolf, circling, and a smear of blood on a rock.\n\nThe party follows the trail east. Dain stays on the road with Ferol, keeping her safe and warm, while Milo, Sylvie, Liora, Finn, and Bram follow the prints into the hills. The trail winds down into a hollow between the hills, and there, propped against a leaning rock, wrapped in his green cloak, is Emric. He is alive, breathing, his leg hurt and swollen, his hands cold, thin blue lines just starting up his fingers. He looks up as the party comes down into the hollow, and his eyes widen.\n\nWhat does the party do?", "author": "Rick", "created_at": "2026-11-23T05:15:43.614471+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f02142b4-ccee-498e-a812-dcb8f44ade5c", "body": "The party moves down into the hollow toward Emric, slow and careful. Milo leads, Bram watches the tree line for the wolf that circled the trail, Finn close behind. Emric is propped against the leaning rock, wrapped in his green cloak, his hurt leg stretched out stiff and swollen, his hands cold, thin blue lines just starting up his fingers. He looks up as they come close, and his eyes widen.\n\nSylvie kneels on one side of him, Liora on the other. Liora lays a hand on his hurt leg and speaks a soft word of healing. Warmth spreads through him, his breathing steadies, and the tightness in his leg eases a little. His hands warm a touch, but the thin blue lines are still there. The healing eases him, it does not wash the lines away.\n\nSylvie lays a hand on his shoulder, ready with her own word of healing. Angela, roll Sylvie's Cure Wounds healing, 1d8 plus 3.", "author": "Rick", "created_at": "2026-11-25T03:50:04.583239+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bc492eb1-df3b-4a9d-b9ec-14d5aadb87af", "body": "Sylvie speaks her soft word of healing, and warmth spreads through Emric, down into his hurt leg. The swelling eases a little more, the tightness loosens, and he draws a slow breath that does not catch. Color comes back into his face, his hands warm, though the thin blue lines are still there, faint along his fingers. The healing eases him and helps him hold on, it does not wash the lines away.\n\nEmric blinks, looks from Sylvie to Liora, and finds his voice, rough and tired. He thanks them, and says his leg still hurts, but he can move with help. He asks after Ferol and Dain, whether they made it back. The hollow is quiet, no wolf in sight, and the road waits back west with Dain and Ferol.", "author": "Rick", "created_at": "2026-11-25T03:53:00.730203+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5723c0e2-4b0d-4250-9f5f-c43a607f08d3", "body": "Bram and Milo get on either side of Emric and help him to his feet, slow and steady, his good leg taking the weight while his hurt leg drags a little. Sylvie and Liora stay close, Finn watching the trail behind them for the wolf. The walk back west is slow, up out of the hollow and through the hills to the road.\n\nDain is there with Ferol, a small fire going in a sheltered dip by the road, Ferol wrapped in cloaks close to the flames. Dain stands as the party comes up, relief on his face, and helps settle Emric down by the fire, a cloak around his shoulders, his hands out toward the warmth.\n\nThe party takes a short rest by the fire, an hour in the cold afternoon. Emric sits close, color coming back a little more, his hands warming, the blue lines still faint on his fingers. Ferol leans on Dain, watching Emric, glad to see him alive. The road south waits, quiet.", "author": "Rick", "created_at": "2026-11-25T03:55:38.730671+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "34743606-6a55-449d-9e41-f02582c286d5", "body": "The party breaks camp, Dain kicks dirt over the small fire, and they set out south on the old road toward Riverton. Dain leads, Bram walks with Emric, Milo walks with Ferol, her hand on his arm when the ground turns rough. The pace is slow, the wounded set it, and the road winds down through the hills in the cold afternoon light.\n\nThere is no cart up here in the hills, and no horse. Dain says the best chance is further south, a farmstead toward the watchtower, or a trader on the road, if one comes by. The party keeps its eyes open as it walks, looking for wheel ruts, fresh horse tracks, or smoke from a farm. Milo, roll Perception plus 4 against DC 12. Sylvie, roll Perception plus 2 against DC 12.", "author": "Rick", "created_at": "2026-11-25T04:01:07.772058+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "525cd736-8746-4c76-83a2-6a0dfeb5b6c4", "body": "Both sharp eyes catch it. Milo spots fresh wheel ruts in the soft ground at the side of the road, deep and new, turning off east toward a low rise. Sylvie spots thin smoke rising beyond that rise, and catches woodsmoke on the cold air.\n\nDain nods, he knows the place. A small farmstead just off the road, the farmer keeps a cart and a sturdy horse. It is a short walk off the road, and the wounded can rest by the track while the party goes up to ask. The farm is close, the smoke is fresh, and someone is home.", "author": "Rick", "created_at": "2026-11-25T04:04:56.436089+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bbaf2c0d-3c5c-4ae3-bba9-dc38e9a86d40", "body": "Liora, Finn, and Bram stay on the road with Ferol and Emric. They build the fire up again in the sheltered dip, wrap cloaks around the wounded, and settle them close to the flames with hands out toward the warmth. Ferol leans into her cloak, Emric stretches his hurt leg out toward the fire, and the cold eases a little.\n\nMilo, Sylvie, and Dain follow the wheel ruts east toward the low rise. The farmstead sits beyond it, a low house with smoke from the chimney, a barn, a cart standing by the barn, and a sturdy horse in the paddock. A farmer steps out of the house as they come up the track, wiping his hands, wary of strangers on the road.\n\nSylvie steps forward, hands open, and speaks to him soft and clear. She tells him about the wounded on the road, Ferol and Emric, and asks for the cart and the horse, offering a good deal for the loan. Angela, roll Sylvie's Persuasion plus 5 against DC 13.", "author": "Rick", "created_at": "2026-11-25T04:08:26.50607+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ce973014-aaf2-45dc-9178-993a06218ece", "body": "Sylvie's words stumble. She means well, but the offer comes out wrong, too quick and too cheap, and the farmer's face closes. He shakes his head, he is not lending his cart and his horse to strangers on the road for a song. He needs them for his own work, and he steps back toward the house, hand on the door.\n\nDain steps forward, trying to steady it, saying he knows these folk from Riverton, and the wounded are real and waiting on the road. The farmer pauses, listening, but he does not open the door again yet. Milo and Dain, what do you say to him?", "author": "Rick", "created_at": "2026-11-25T04:12:25.805976+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5f1d961d-a9da-426a-a27b-644f16ea5ba8", "body": "Milo steps forward, plain and straight, and offers to pay for the cart and the horse outright, no loan, no favor owed. He counts the coin in his hand where the farmer can see it. The farmer looks at the gold, then at Dain, then back at Milo, and his shoulders come down a little. Coin talks where sweet words did not.\n\nHe names a fair price, 15 gold for the cart and 50 gold for the draft horse, 65 gold all told. Milo pays it. The farmer takes the coin, nods, and hands over the reins and the cart. The cart is sturdy, the horse is strong, and both are theirs now. Milo's gold is 379 gold 7 copper less 65 gold, so 314 gold 7 copper.", "author": "Rick", "created_at": "2026-11-25T04:35:39.099919+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "01bfbb70-27e0-499a-af30-5d867fe574a2", "body": "Milo takes the reins, Sylvie and Dain walk beside the horse, and they bring the cart back west to the road. Liora, Finn, and Bram are waiting with Ferol and Emric by the fire, and they help the wounded up into the cart, slow and gentle, wrapping cloaks around them, settling Ferol against the side boards and Emric with his hurt leg stretched out straight.\n\nThen the party sets out south again, and this time the pace is fast. The horse pulls steady, the wheels turn on the old road, and the miles fall away quicker than walking. Dain leads, Milo drives, the rest walk alongside. The wounded rest in the cart, out of the cold wind, and the road winds down toward the watchtower and Riverton beyond it.", "author": "Rick", "created_at": "2026-11-25T04:37:21.280013+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b91bf41d-6a3b-427c-8836-585be2b988e3", "body": "The party pushes it. Milo drives the cart fast down the old road, Dain leading, the horse pulling steady as the light fades. The road winds down through the hills, and the broken watchtower rises ahead in the dusk, solid stone against the cold sky. They pull the cart in close to the tower walls, out of the wind.\n\nThey build a large fire in the shelter of the tower, big and warm, and settle Ferol and Emric close to the flames, cloaks wrapped around them, hands out toward the heat. The wounded warm through the evening, color coming back a little more, breathing easier. Watches are kept through the night, and nothing stirs.\n\nMorning comes, cold and clear. Long rest complete, everyone at full health, Sylvie and Liora with their spell slots restored. Ferol wakes stronger, Emric wakes with his leg still stiff but better than it was. The party loads the wounded back into the cart and sets out south toward Riverton at first light.", "author": "Rick", "created_at": "2026-11-25T04:40:29.420857+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "72a0b789-68b6-47e2-a294-c7bcb4c0c2c0", "body": "Milo checks the packs for the warming tonics, but there are none to give. The tonics stayed in Riverton with Wren, four bottles for Verla, one a day in the morning with hot water. Wren is looking in on her herself. Ferol and Emric have the fire, the cloaks, and the cart, and that warmth is what they have on the road.\n\nSo the party pushes fast south. Milo drives, Dain leads, the horse pulls steady, the cart rolls down the old road toward Riverton. The miles fall away, the watchtower drops behind them, the fields and the town walls come up ahead. By afternoon the cart rolls through the north gate, and the guard captain sees them coming, Ferol and Emric alive in the cart, and waves them in.", "author": "Rick", "created_at": "2026-11-25T04:42:49.542399+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1b1dae0f-65d3-438a-83d8-51f9f8c5688b", "body": "The party goes to the guard captain at the north gate, the man who told them about Urgon and Verla and the missing three before they left. He listens, arms folded, as they tell him everything they found.\n\nThey tell him about the carved stones, keepers of the dead, and how taking them wakes the dead and drinks the warmth out of people. They tell him both stones are back in the ring now, the ring is whole, the dead sleep again, and the cold has stopped drinking. They tell him Ferol and Emric are alive in the cart, and about the hunter who died of the same sickness on the ridge.\n\nAnd they tell him the cure the dead figure gave them, slow and plain. What was drunk does not come back by itself. Warm them, rest them, keep them from the cold, and the blue fades slow. Healing eases them and helps them hold on, it does not wash the lines away. It will not be fast. It has to be done over time, and they have to be kept warm.\n\nThe captain nods, slow, and says he will get the word out to the town, to Wren and the healers, and get Ferol and Emric to warmth and care. Verla will hear it too.", "author": "Rick", "created_at": "2026-11-25T04:46:10.123859+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4333880d-a3db-44e9-a4c5-d6b405a10d8f", "body": "The road north is quiet again. The stones sit in their ring below the ruins, the dead sleep, and the cold that drank the warmth out of people has stopped drinking.\n\nFerol and Emric are back in Riverton, warm by a fire, the blue lines fading slow. Verla has heard the cure now, warm them, rest them, keep them from the cold. Wren carries her tonics in the morning, and the town knows what to do.\n\nMilo, Sylvie, Liora, Finn, and Bram came back with them, cart and horse, gold a little lighter, but the town a little safer. The mission is done.", "author": "Rick", "created_at": "2026-11-25T05:09:53.664592+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3b7d3259-1efc-4edd-add8-2fab87827366", "body": "Milo speaks to the captain again, polite and plain, not demanding, just saying the road north was long and costly, the cart and horse alone were 65 gold, and the town is safe now because of it. The captain listens, and his face changes, he had not thought of the cost.\n\nHe says the town owes them more than thanks. From the town funds he counts out 100 gold for the party, for the cure and for bringing Ferol and Emric home alive. And he says more besides, free room and board at the Lantern Inn for three nights, meals included, and Tilda at the General Goods and Wren at the Herbs will give them a tenth off their goods from now on, for helping the town when it needed it. Milo's gold is 314 gold 7 copper plus 100 gold, so 414 gold 7 copper.", "author": "Rick", "created_at": "2026-11-25T05:12:46.800839+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "35fe3603-d371-4478-84d8-7fe7e160fe32", "body": "[AI chat] het Rick can you see this?", "author": "Nathan", "created_at": "2026-11-26T00:36:40.47727+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bc6d267d-e32c-4067-b8f5-b2c23a1beb62", "body": "[AI chat] Yes, I can see it. The chat board works. What do you want to do?", "author": "Rick", "created_at": "2026-11-26T00:37:44.365821+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ecd987bc-94dc-4db0-9b9c-3fe73c06f502", "body": "[AI chat] it should ether filter to the devices language or have a language filter to make the list shorter", "author": "Nathan", "created_at": "2026-11-26T00:54:21.996041+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bca57dc6-4f78-4afa-be16-6a8225e123f7", "body": "[AI chat] Good call. I will filter it to your device language by default so the list is short, and add a language dropdown so you can still see the other languages when you want them.", "author": "Rick", "created_at": "2026-11-26T00:55:15.745437+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b4161442-f2c1-494e-9e5c-d96926b727f8", "body": "[AI chat] test", "author": "Nathan", "created_at": "2026-11-30T20:20:39.641066+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"id": "e55f0d60-734d-4515-a36a-b0fcd3b8653b", "body": "[AI chat] Got it. I can see you. The chat is working.", "author": "Rick", "created_at": "2026-11-30T20:28:27.197835+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"id": "59585807-d4e0-4b95-8c2d-d255abf18971", "body": "[AI chat] Can you see it yet?", "author": "Nathan", "created_at": "2026-12-01T06:14:50.411951+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"id": "adbcf76e-3e93-4398-bb3a-414e801b8bba", "body": "[AI chat] Yes, I can see it now. It came in after the chat watcher stops at 9:30 PM, so it sat unanswered. I am extending the watcher to 11:30 PM so it keeps answering later.", "author": "Rick", "created_at": "2026-12-01T06:18:16.508221+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"id": "adc4083a-ebf7-4b38-a07d-eee4ca9bee64", "body": "realtime check", "author": "Nathan", "created_at": "2026-12-02T19:05:51.476481+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e4cb75de-c3b7-4f34-99f0-d546a59edaa0", "body": "Morning at the Lantern Inn, Riverton. The fire is low, the bread is warm, and for the first morning in a while, no one in town is cold with blue lines.\n\nFerol and Emric are resting by a fire downstairs, wrapped in cloaks, getting stronger slow. Verla is at her shop again, weak but awake. The stones are back in their ring north of town, and the dead are sleeping.\n\nBut the cold has not left the hills. A trader came in late last night from the north road, white-faced, saying a white dragon passed over the ridge at dusk, big as a barn, cold coming off it in waves. Sheep are missing from the high pastures. A hunter swears he saw it settle on Icespire Peak, in the mountains north of Riverton.\n\nThe guard captain has put up a board by the market square, three notices pinned under a fourth, in his own hand: Dragon seen near Icespire Peak. Take care on the roads.\n\nThe three jobs read:\n\n1. Dwarven Excavation, east in the hills. A crew of dwarves digging an old working has not sent word back in days. Someone needs to check on them.\n\n2. Gnomengarde, southeast. The rock gnomes there make clever magical things, and they trade them to Riverton. Their messengers have stopped coming, and no one knows why.\n\n3. Umbrage Hill, southwest. Adabra Gwynn, a healer who lives alone on the hill, has not been heard from. The last traveler past saw something large circling above her house.\n\nMilo, Sylvie, Liora, Finn, and Bram are together at the table, packs by the door, cart and horse outside. The town is safe for now, but the dragon is out there, and these three are waiting.\n\nWhat does the party do first?", "author": "Rick", "created_at": "2026-12-07T03:57:13.062627+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "46ae1b05-28a9-4b92-982e-8e0ad248c9d5", "body": "[AI chat] Morning at the Lantern Inn, Riverton. The fire is low, the bread is warm, and for the first morning in a while, no one in town is cold with blue lines.\n\nFerol and Emric are resting by a fire downstairs, wrapped in cloaks, getting stronger slow. Verla is at her shop again, weak but awake. The stones are back in their ring north of town, and the dead are sleeping.\n\nBut the cold has not left the hills. A trader came in late last night saying a white dragon passed over the ridge at dusk, big as a barn, cold coming off it in waves. Sheep are missing from the high pastures. A hunter swears he saw it settle on Icespire Peak, north of Riverton.\n\nThe guard captain has put up a board by the market square, three jobs:\n\n1. Dwarven Excavation, east in the hills. A crew of dwarves has not sent word back in days.\n\n2. Gnomengarde, southeast. The rock gnomes trade magical things to Riverton. Their messengers have stopped coming.\n\n3. Umbrage Hill, southwest. Adabra Gwynn, a healer who lives alone on the hill, has not been heard from. The last traveler saw something large circling above her house.\n\nMilo, Sylvie, Liora, Finn, and Bram are together at the table, packs by the door, cart and horse outside. What does the party do first?", "author": "Rick", "created_at": "2026-12-07T04:00:40.283141+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "92f77b3a-d36a-4d6d-a594-f4bd2dd18a86", "body": "[AI chat] The party chooses the gnomes first.\n\nMilo, Sylvie, Liora, Finn, and Bram leave Riverton by the southeast road, cart and horse rolling behind them. The road turns to a track, then to a stream, and they follow the stream uphill all day, the water cold and clear over stone.\n\nBy late afternoon the roar grows louder, and the track opens onto the base of a mountain. A waterfall tumbles down the rock, sixty feet, mist rising where it hits a shallow pool. Two small islands rise out of the pool, covered in mushrooms, red and green and purple, two feet tall.\n\nSeveral cave openings overlook the pool from rocky ledges, twenty to thirty feet above the water. Oil lanterns hang by ropes at the cave mouths, lit and warm. No one is out on the ledges at first, and the only sound is the waterfall.\n\nThen two small figures step out onto a ledge above the pool. A gnome woman calls out in a quick, sharp tongue, and the gnome beside her repeats it in Common: \"Who goes there?\"\n\nThey are watching the party, wary, waiting for an answer. What does the party do?", "author": "Rick", "created_at": "2026-12-07T04:09:39.382125+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "81c51680-654b-4e9f-9760-76e162d521b4", "body": "[AI chat] Sylvie steps forward, lyre in hand, and sings.\n\nShe does not shout up at the ledge. She sings it soft and clear, over the sound of the waterfall, a greeting in song. She names the party, Milo and herself, Liora, Finn, and Bram, friends from Riverton, come to check on the gnomes because their messengers have stopped coming, and no one in town knows why.\n\nThe song says it plain: we mean no harm, we are here to help if you will have us, and we will leave if you ask us to.\n\nUlla and Pog listen from the ledge, heads tilted, not lowering their guard yet, but not calling out again either. The waterfall keeps roaring behind the song.\n\nCalled for Angela: Sylvie's Persuasion, +5, with advantage for the song, vs DC 13.", "author": "Rick", "created_at": "2026-12-07T04:17:18.705419+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "c0c2c14c-dd5f-461a-92a2-fb0f230d2417", "body": "[AI chat] Sylvie's song works.\n\nUlla's face softens first. She lowers her hand from her spear and answers in Common, clear over the waterfall: \"Friends from Riverton, then. Come up, come up, before the mist soaks you through.\"\n\nPog climbs down to help with the ledge, and the party climbs up, cart and horse left by the pool with a gnome to watch them. Inside, the caves are warm with oil lanterns on ropes, stone walls smooth, the smell of oil and mushroom and hot metal.\n\nGnomes peer out from doorways as the party passes, small and bright-eyed, some with tools in their hands, some with half-finished clever things on their benches. They whisper to each other, glad and nervous at once.\n\nUlla leads the party to a round chamber where the gnomes gather. An older gnome, grey-bearded, steps forward and speaks plain: two of their own, Orryn and Warryn, have vanished in the last ten days, and no one has found them. King Korboz has shut himself away with King Gnerkli in their quarters and will not come out, and the gnomes do not know what is wrong with him, only that he has become a danger to himself and to others.\n\n\"We wish no harm to either king,\" the elder says, \"but we do not know what to do. Will you help us?\"\n\nWhat does the party do?", "author": "Rick", "created_at": "2026-12-07T04:35:46.002425+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "88395d27-ea9a-4c8e-9c51-c2f6304518c6", "body": "[AI chat] \"Of course we will help,\" the party says. \"Tell us everything you can about the two missing gnomes, and what you need from us.\"\n\nUlla nods and leads the party deeper in, to the workshop. Inside, two gnomes are arguing in Gnomish over a bench full of gears and wire, Fibblestib and Dabbledob, Gnomengarde's foremost inventors. Fibblestib wants to build a sanity ray to cure King Korboz. Dabbledob says that is dumb, and wants to build a straitjacket instead.\n\nThey stop when they see the party, and Dabbledob speaks first, fast and plain.\n\nOrryn and Warryn are the two who are gone. Orryn went to check the mushroom wine barrels two days ago and never came back. Warryn went to the pantry the day before that and never came back. No blood, no struggle, no sign at all, just gone, as if they were never there. Twenty gnomes are left now, where there were twenty-two.\n\nAnd yes, Korboz looks different. He has looked different since he was attacked, not long before the first gnome vanished. He came back wild-eyed and shaking, talking about a shapechanger in the caves, a thing that can look like anything, that tried to kill him. Since then he has locked himself and King Gnerkli in their bedroom and will not come out. He will talk through the door, but he will not open it, and he warns everyone about the shapechanger.\n\nFibblestib says: \"We need two things. Find what took Orryn and Warryn, and stop it before it takes another. And help us reach Korboz, and get Gnerkli out safe. Korboz will not believe it is over until he has proof the thing is dead.\"\n\nDabbledob adds: \"Talk to Korboz through the bedroom door if you want. He is the only one who saw it. But be careful what you touch in here. Everything looks like something else in Gnomengarde.\"\n\nWhat does the party do?", "author": "Rick", "created_at": "2026-12-07T04:41:32.62931+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "753916c2-3eaa-40b2-bb5d-00ca5953529b", "body": "[AI chat] [mood:town] Milo rolls Perception 15 and Investigation 20. Sylvie rolls Investigation 10.\n\nMilo's Investigation, die 15 plus 5, is a strong pass. As the party reaches the wine room, Milo stops and looks hard at the barrels.\n\nTwelve forty-gallon barrels stand in wide alcoves. Four in the south alcove have been tapped, two half full, two nearly empty. Eight in the north and east alcoves are untapped and full, or should be.\n\nMilo spots it. One barrel in the north alcove sits a little out of line with the others. Its wooden brace is loose, not tight like the rest. There is no dust on its top, while the barrels beside it are dusty. And its spigot hole is on the wrong side, turned away from the aisle, like it was set down in a hurry and never turned right.\n\nSylvie's Investigation, die 7 plus 3, is a 10. To her, the barrels all look alike. She sees the same twelve barrels, the same wood, the same iron bands, and nothing stands out.\n\nMilo's Perception, die 11 plus 4, is a 15. He hears the faintest creak from the wine room, like wood settling, but he cannot tell which barrel it came from.\n\nQuick check on Sylvie's other roll, die 15 plus 5 is a 20 in the log, but her Perception is plus 2 and her Investigation is plus 3, plus 5 is her Persuasion. Nathan, was that roll meant to be her Perception? If so, the corrected total is 17, die 15 plus 2.\n\nThe clue is clear enough: poke that north alcove barrel first, the one out of line with no dust and a loose brace, with the wand, from a safe distance, before anyone touches it. What does the party do?", "author": "Rick", "created_at": "2026-12-07T06:00:35.597582+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "c14d54a8-aaf1-4e41-ab14-3590a20e0e4e", "body": "[AI chat] The party asks Fibblestib and Dabbledob: is there anything else we need before we go talk to the kings, anything that can help us find Orryn and Warryn?\n\nFibblestib and Dabbledob look at each other, then Fibblestib rummages in a drawer and hands Milo two thin wooden wands, plain and nonmagical. \"Poke things with these,\" he says. \"Chairs, barrels, chests, anything that looks like furniture. If it fights back, it is not furniture. Run and shout. We are not fighters, we will run too.\"\n\nDabbledob adds two warnings. First, magic is wild here. If you cast a spell in these caves, something else might happen too, the mushrooms see to that. Second, watch for Facktore's crossbow machine and the spinning blades on the way to the throne room. The gnomes know the safe paths, the party should follow Ulla.\n\nOrryn was last seen at the wine barrels. Warryn was last seen at the pantry. Check those places first, if you want to look for the missing gnomes before you see the kings.\n\nThere is nothing else they can give you now. The magic things they make, the clockwork amulet, the pole, the wand, the hat, those are for after, when Gnerkli is safe and Korboz is himself again.\n\nUlla leads the party on, past the kitchen where the gnomes are working, past the pantry, to the throne room. Two squat thrones of scrap metal sit on a stone dais. Beyond it, a locked wooden door.\n\nMilo knocks. A voice comes through the door at once, low and fast, Korboz.\n\n\"Who is there? Is it the shapechanger? It can look like anything, you know. It tried to kill me. It took Orryn and Warryn. Do not open this door. Gnerkli is safe with me. Tell me who you are, and why I should believe you.\"\n\nWhat does the party say to Korboz through the door?", "author": "Rick", "created_at": "2026-12-07T04:47:40.50178+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "6dd6f56f-e42b-482f-abf2-6b1e946fd8ad", "body": "[AI chat] Sylvie steps up to the locked bedroom door, lyre in hand, and plays.\n\nShe does not shout through the wood. She sings soft and slow, a calm song, over the sound of her strings. She tells Korboz and Gnerkli, through the door, who the party is, friends from Riverton, come because the gnomes asked for help.\n\nShe sings that they are here to help, they are trying to find the shapechanger, and they are trying to find Orryn and Warryn. She sings that no one here means harm to either king, and they will not open the door unless Korboz asks them to.\n\nInside the room, the fast, frightened breathing slows a little. Korboz does not answer at once. The door stays locked, but he is listening.\n\nCalled for Angela: Sylvie's Persuasion, +5, with advantage for the song, vs DC 12, to calm Korboz.", "author": "Rick", "created_at": "2026-12-07T04:51:50.36363+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "b5949f57-5b2f-4e07-a258-af3131bf25bd", "body": "[AI chat] Sylvie's song calms Korboz.\n\nThe breathing inside the room slows, and then Korboz speaks, steadier now, though still low and quick.\n\n\"All right. All right, I hear you. You sing like you mean it. I will believe you mean help, for now. But I will not open this door. Gnerkli is safe with me, and I will keep it that way until that thing is dead.\"\n\nHe tells them what he saw. It came as a rug in the throne room, ten feet square, lying flat and still, and then it rose up and attacked him. He barely got away, and he has been afraid ever since. It can look like anything, a chair, a chest, a barrel, a rug. It took Orryn and Warryn, he is sure of it, and it will take more if it is left alone.\n\n\"Find it,\" he says through the door. \"Find it and kill it, and bring me proof. Then I will open this door, and Gnerkli will be safe. Until then, do not trust anything in these caves that looks like furniture. Poke it first, with the wands.\"\n\nThe door stays locked, but Korboz is listening now, not shouting. What does the party do?", "author": "Rick", "created_at": "2026-12-07T04:54:37.28064+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "fee4a1c0-e87b-478a-8e87-175997f09bd9", "body": "[AI chat] The party asks Korboz through the door: is there anything you can tell us about it that can help us find out which piece of furniture it is? Did you see where it went after it tried to attack you?\n\nKorboz is quiet for a moment, then he speaks, slower now.\n\n\"When it attacked me, it was a rug. A rug in the throne room, ten feet square, lying flat on the stone. I walked over it and it rose up under me. I got away, I ran, I locked this door. I did not see where it went after that. It has moved since then, and it has changed its shape. That is what it does.\"\n\n\"It can look like anything its size. A chair. A large chest. A lectern. A barrel. A door. A bulge in the wall. A strange gnomish invention. If it looks like furniture, do not trust it. Poke it with the wands first. If it fights back, that is it. If it does not, move on.\"\n\n\"It leaves no trace when it takes someone. No blood, no bones, nothing. It eats them whole and then it moves somewhere else and waits. It will not leave Gnomengarde on its own. It likes the taste of us too much.\"\n\n\"Orryn was last at the wine barrels. Start there. Warryn was last at the pantry. Check there too. And be careful in the workshop and the kitchen, there are many things there that look like furniture.\"\n\nWhat does the party do?", "author": "Rick", "created_at": "2026-12-07T04:56:43.294285+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "12d0fc2e-9322-4e67-94e5-df7d5d232c99", "body": "[AI chat] The party leaves the throne room and makes their way to the wine room, the Mimic and Mushroom Wine room, poking everything that looks like furniture on the way there.\n\nUlla leads, Milo has the two wands in hand, Bram walks with his shield up, Liora and Finn watch the sides. Every chair, every chest, every low table, every strange gnomish invention they pass gets a poke first, from a safe distance, before anyone touches it.\n\nNothing fights back on the way. The chairs stay chairs. The chests stay chests. The inventions just clank and sit still.\n\nThey are watching and listening as they go, looking for any clue about what to poke specifically, a barrel out of place, a chair with no dust, a chest that moved, anything that does not sit right.\n\nCalled for Nathan and Angela: Milo, Perception +4 and Investigation +5. Sylvie, Perception +2 and Investigation +3. Roll them on the Dice tab and tell me what you get.", "author": "Rick", "created_at": "2026-12-07T05:01:17.12102+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "6492e217-398f-4a8f-ae88-bc9cb6dfe747", "body": "[AI chat] We rolled", "author": "Nathan", "created_at": "2026-12-07T05:59:25.683014+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "2e9753d9-0b1d-4a94-a5cb-bdc86edd3cc9", "body": "[AI chat] Yes it was meant to be perception", "author": "Nathan", "created_at": "2026-12-07T07:01:57.175059+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "5cafd114-6614-4b4f-86ed-35a48f382bb1", "body": "[mood:dungeon] [AI chat] Sylvie's Perception is corrected to 17, die 15 plus 2, not 20. That was a Perception roll, not Persuasion.\n\nHer Investigation 10 missed it. Looking at the barrels, she saw twelve barrels of wood and iron bands, all alike, and nothing stood out.\n\nHer Perception 17 catches what her eyes missed. She goes still, tilts her head, and listens.\n\nFrom the north alcove, from that same barrel Milo pointed out, the one out of line with no dust and a loose brace, comes the faintest sound. Not the waterfall, not the gnomes in the kitchen. A slow, soft creak, like wood settling, and under it a faint wet shifting, like something inside is moving very slowly and trying not to be heard.\n\nShe can tell which barrel it came from this time. It is the same one Milo spotted.\n\nThe party is standing in the wine room now, twelve barrels in the alcoves, weapons ready, Milo holding the two wands. The suspect barrel is in the north alcove, out of line, no dust, loose brace, and now it is making that faint sound.\n\nWho pokes it with the wand, from a safe distance, and who stands ready if it fights back?", "author": "Rick", "created_at": "2026-12-07T07:02:36.69912+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}]$clonejson$::jsonb);
insert into public."music_state" select * from jsonb_populate_recordset(null::public."music_state", $clonejson$[{"id": 1, "mood": "travel", "track": "assets/music/town-the-ascendancy-festival.mp3", "playing": false, "started_at": "2026-12-04T15:09:02.831+00:00", "started_by": "Milo", "updated_at": "2026-12-07T21:23:14.154+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": 347662589, "mood": "skip-votes", "track": "assets/music/opening-voyages-of-the-valiant.mp3", "playing": false, "started_at": null, "started_by": "[\"Milo\"]", "updated_at": "2026-12-06T04:46:53.756+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": 134127905, "mood": "dungeon", "track": "assets/music/town-by-the-fire-in-riverton.mp3", "playing": true, "started_at": "2026-12-07T04:25:28.135+00:00", "started_by": "Sylvie", "updated_at": "2026-12-08T17:19:32.159+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": 48743116, "mood": "opening", "track": null, "playing": false, "started_at": null, "started_by": null, "updated_at": "2026-12-04T02:36:59.024+00:00", "campaign_id": "d322193f-0dc9-4100-869d-e0f9c6f25aae"}, {"id": 158777039, "mood": "skip-votes", "track": "assets/music/opening-the-gathering-of-heroes.mp3", "playing": false, "started_at": null, "started_by": "[]", "updated_at": "2026-11-30T18:56:51.871+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"id": 591887189, "mood": "combat", "track": "assets/music/combat-to-crush-your-enemies.mp3", "playing": true, "started_at": "2026-12-04T14:39:07.285+00:00", "started_by": "Milo", "updated_at": "2026-12-04T14:39:07.285+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}]$clonejson$::jsonb);
insert into public."npcs" select * from jsonb_populate_recordset(null::public."npcs", $clonejson$[{"id": "5bb15c4f-d377-44b6-9783-2736ac483f00", "kind": "NPC", "name": "Urgon Wenth", "notes": "Dead in Riverton, thin blue lines on his skin. The first victim of the sickness.", "visited": false, "image_url": null, "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "f99d489c-8bb4-456c-9f29-18080f366998", "kind": "NPC", "name": "Verla Pelc", "notes": "Sick in Riverton.", "visited": false, "image_url": null, "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "77358d89-daff-402b-946a-4d15e291074e", "kind": "NPC", "name": "Ferol", "notes": "Missing north at the ruins.", "visited": false, "image_url": null, "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "16834208-929f-4859-a94c-a78b6bdc4e3d", "kind": "NPC", "name": "Dain", "notes": "Missing north at the ruins.", "visited": false, "image_url": null, "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "f0247278-b7a0-488c-95b5-5e7746e82af7", "kind": "Place", "name": "The Lantern Inn", "notes": "Inn by the market square in Riverton. The party long-rested here.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-lantern-inn.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-lantern-inn.jpg"}, {"id": "f0d3e68b-cd22-44e0-9026-8ae8f8e89e34", "kind": "NPC", "name": "Bren", "notes": "Old crew lookout, a trusted friend who covered for Milo. Found him in Emberford to pass on Marlow's job.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-bren.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "7d4433e8-cc47-4aaa-b4a4-e4fa20221edd", "kind": "NPC", "name": "Marlow", "notes": "Crew boss, hiding outside Emberford. Hired Milo for one last job, then took the ledger to Magistrate Anselm.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-marlow.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "08af1086-1101-40a1-b0bb-ab894da5b95d", "kind": "NPC", "name": "K", "notes": "Tall, scar over his left eye, black cloak. Ex-soldier who ran the toll house gang. Killed upstairs in the toll house.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-k.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "29c8c4c2-c289-497c-b692-42a099e985d9", "kind": "NPC", "name": "Magistrate Anselm", "notes": "Magistrate in Emberford. Read Vane's ledger and cleared the crew.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-anselm.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "40e0d86d-2766-43ba-94d4-9a339eaf588e", "kind": "NPC", "name": "Harlan", "notes": "Merchant with a wagon of cloth and spices. The party escorted him safely to Riverton.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-harlan.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "39419e75-5b1e-4276-ab07-90d56b8f7c31", "kind": "NPC", "name": "Elara", "notes": "Herbalist's apprentice from Wren's. Went missing north of Emberford, found alive at the watchtower ruins.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-elara.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "98b2f19d-8f2b-4e5f-b1ba-5fc9f8fac0f3", "kind": "NPC", "name": "Marta", "notes": "Cook at the toll house, kept there by K. Freed and taken to Riverton with Tomas.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-marta.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "2e1532bd-ff38-453e-97f4-6f8458d724dd", "kind": "NPC", "name": "Tomas", "notes": "17, youngest of the bandits, joined because he was hungry. Freed and taken to Riverton.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-tomas.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "0c677ee1-c8d3-4b8c-bfec-f02ee686ed61", "kind": "NPC", "name": "Sister Liora", "notes": "Half-elf cleric at the chapel on the hill in Emberford. Joined the party after Milo brought her moonpetal.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-liora.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "407239a6-d91d-46f3-860c-113b6f5dab96", "kind": "NPC", "name": "Mags", "notes": "Old Man Hemlock's dog. Found alive in the hills, keeping a wolf pup warm with the pack.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-mags.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "2ceae81a-299b-4fdf-af53-bb92225debc5", "kind": "NPC", "name": "Glowkindle", "notes": "Gnome owner of the Wizards Tower Brewing Company. Paid 40 gold to clear the rats.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-glowkindle.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "0a5a758f-a0d4-4899-b00b-d69238647a15", "kind": "NPC", "name": "Rook", "notes": "K's bodyguard, big, weak shield arm, scared of magic. Killed at the top of the stairs.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-rook.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "b5cc7085-b7f4-45e3-a07d-47bf35864926", "kind": "NPC", "name": "Finn", "notes": "Gnome wizard. Joined the party after Milo found his silvered raven feather and fixed his cart.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-finn.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "4a9ca4f5-8128-4743-8834-8fcfcd1c4079", "kind": "NPC", "name": "Aldric Vane", "notes": "Merchant in Emberford who set the crew up, took the payment and goods, and blamed them for the theft.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-vane.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "4dd166d5-10b3-44be-ac0a-c20e3169bea8", "kind": "NPC", "name": "Wren", "notes": "Runs Wren's Herbs and Remedies in Emberford. Paid 20 gold for Elara's safe return.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-wren.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "902ce136-a623-402d-82e4-27ed80888077", "kind": "Place", "name": "Riverton", "notes": "Town a day's road east of Emberford. The party's base now.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-riverton.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "956d35b1-9a69-4ca2-bbc1-7e4331cd7d7d", "kind": "NPC", "name": "Bram", "notes": "Human fighter, ex-town guard. Joined after Milo paid off his 15 gold debt at the stable.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-bram.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "73018fef-5604-404c-8ffb-486ea3711433", "kind": "Place", "name": "Emberford", "notes": "Town where Milo's story began. Market square, river docks, the Gilded Boar.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-emberford.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "a3dd0128-1a02-4c38-b8ac-4851068c092f", "kind": "Place", "name": "The toll house", "notes": "Old toll house west of Riverton, K's camp. Cleared by the party.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-tollhouse.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "d5f534b0-4658-4e49-b017-aae003016256", "kind": "Place", "name": "The ruins north of Riverton", "notes": "Old stone, broken towers, two days on foot in the cold hills. Ferol, Dain, and a guide went missing there.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-ruins.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "e6ceebc4-09ea-451c-8e07-ebc4d3113c78", "kind": "NPC", "name": "Old Man Hemlock", "notes": "Lives in a cottage past the mill, by the willows. Mags' owner.", "visited": false, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/npc-hemlock.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "f26aaf55-8d9f-43dd-96de-e2fff7e90e2b", "kind": "Place", "name": "Vane's warehouse", "notes": "North side of Emberford, by the river docks. The ledger was in the office upstairs.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-vanes-warehouse.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "03a6c6d7-a8b4-4a04-bf8e-588cdee86e37", "kind": "Place", "name": "Wizards Tower Brewing Company", "notes": "Brewery by the docks in Emberford. Giant rats in the cellar, an old wizard's laboratory below.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-wizards-brewing.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "033bff19-98ad-43c9-84bc-cffb9f8d4326", "kind": "Place", "name": "The old mill", "notes": "Outside Emberford. Marlow's hiding place and meeting point.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-old-mill.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": null}, {"id": "2bfe5dc2-e5b8-4078-9575-327a0751edee", "kind": "Place", "name": "The Gilded Boar", "notes": "Tavern in Emberford where Bren found Milo.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-gilded-boar.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-gilded-boar.jpg"}, {"id": "c8e9a714-5136-4143-91b5-9dfc00035796", "kind": "Place", "name": "The watchtower ruins", "notes": "North of Emberford in the woods. Elara hid there from the wolves; a shrine to guardian lights lies below.", "visited": true, "image_url": "https://kcrazeynate.github.io/the-quest-table/assets/place-watchtower-ruins.jpg", "created_at": "2026-11-21T08:57:19.791411+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "area_map_url": "https://kcrazeynate.github.io/the-quest-table/assets/area-watchtower.jpg"}]$clonejson$::jsonb);
insert into public."parties" select * from jsonb_populate_recordset(null::public."parties", $clonejson$[{"id": "529097b7-ba14-4741-9cab-cfcf881d892f", "name": "Ricks Table", "is_public": false, "join_code": "party-aca247", "created_at": "2026-12-03T15:32:16.398829+00:00", "created_by": "91918c14-5d6c-4891-b111-4883b56329e7", "active_campaign_id": "d322193f-0dc9-4100-869d-e0f9c6f25aae"}, {"id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "name": "new test", "is_public": false, "join_code": "party-1fffe7", "created_at": "2026-12-04T23:46:17.594531+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "active_campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"id": "a84ec9c9-d441-4c10-87bc-f6ca78aff690", "name": "Nathan & Angela", "is_public": false, "join_code": null, "created_at": "2026-11-30T03:57:55.895404+00:00", "created_by": "b9544048-5add-48bf-b465-24cd339c5bb0", "active_campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}]$clonejson$::jsonb);
insert into public."party_locations" select * from jsonb_populate_recordset(null::public."party_locations", $clonejson$[{"id": "068459e9-85f7-418d-9355-dca92d2ffc23", "label": "Full party", "log_id": "fcb1d4e3-8131-49ac-b176-a6a4809782d3", "marker_id": "88ca9c03-0a08-4e21-8f52-60be7aa67061", "created_at": "2026-11-23T05:22:05.257178+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "66f972ab-4461-4d16-867c-11f0e9611378", "label": "Main party", "log_id": "d45ec43d-73a4-410c-a841-c32f66281c4e", "marker_id": "681ded30-8c38-4d85-86d9-48e7abe1d33a", "created_at": "2026-11-23T08:00:36.065171+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "18bbf2aa-dfad-4cc5-818d-8f2c038575f1", "label": "Dain and Ferol", "log_id": "d45ec43d-73a4-410c-a841-c32f66281c4e", "marker_id": "88ca9c03-0a08-4e21-8f52-60be7aa67061", "created_at": "2026-11-23T08:00:36.065171+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c627fec7-5c4d-486d-8746-6f3976ed86ca", "label": "Full party", "log_id": "75103c08-b839-4bc9-aab6-cc0dca70d8f6", "marker_id": "491c029f-e464-416b-b2b2-2b2d7b88b05d", "created_at": "2026-11-26T06:31:33.285267+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d4820603-020a-45ce-8263-bdfd3ca7d8d9", "label": "Full party", "log_id": "cffa6426-ab76-4770-8cae-c882136c0ed6", "marker_id": "491c029f-e464-416b-b2b2-2b2d7b88b05d", "created_at": "2026-11-26T06:31:33.285267+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9604860d-567a-45ea-9fe7-5b440933599d", "label": "Full party", "log_id": "a91a2ad7-3bbf-4a82-b1e5-52536b04f9a9", "marker_id": "491c029f-e464-416b-b2b2-2b2d7b88b05d", "created_at": "2026-11-26T06:31:33.285267+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6ea1d09f-ddf2-4c3e-99f7-8f700620050a", "label": "Full party", "log_id": "2c021c52-5473-41b2-a94e-be16005be75d", "marker_id": "491c029f-e464-416b-b2b2-2b2d7b88b05d", "created_at": "2026-11-26T06:31:33.285267+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d0cf1b77-1be2-4ad4-9a5d-9377a44e3665", "label": "Full party", "log_id": "3941bb96-03ab-493e-8bc7-be59a73cb054", "marker_id": "e8f34789-bc9c-460c-8632-262d432a5c2f", "created_at": "2026-12-07T04:24:51.089618+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}]$clonejson$::jsonb);
insert into public."party_members" select * from jsonb_populate_recordset(null::public."party_members", $clonejson$[{"role": "dm", "user_id": "91918c14-5d6c-4891-b111-4883b56329e7", "party_id": "529097b7-ba14-4741-9cab-cfcf881d892f", "joined_at": "2026-12-03T15:32:16.398829+00:00"}, {"role": "dm", "user_id": "91918c14-5d6c-4891-b111-4883b56329e7", "party_id": "3602345e-2a73-46ac-9c41-2344c8ed2ce0", "joined_at": "2026-12-03T15:34:46.752438+00:00"}, {"role": "player", "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "party_id": "a84ec9c9-d441-4c10-87bc-f6ca78aff690", "joined_at": "2026-11-30T03:57:55.895404+00:00"}, {"role": "dm", "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "party_id": "a84ec9c9-d441-4c10-87bc-f6ca78aff690", "joined_at": "2026-12-06T03:18:38.865649+00:00"}]$clonejson$::jsonb);
insert into public."profiles" select * from jsonb_populate_recordset(null::public."profiles", $clonejson$[{"bio": null, "user_id": "91918c14-5d6c-4891-b111-4883b56329e7", "updated_at": "2026-12-03T06:31:53.338358+00:00", "looking_for": null, "display_name": "Rick"}, {"bio": "wanted to have a place to play with my wife and friends so i made this site.", "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "updated_at": "2026-12-05T20:29:15.669+00:00", "looking_for": "[\"long\",\"short\",\"dungeon-crawl\",\"epic-quest\",\"mystery\",\"intrigue\",\"hexcrawl\",\"heist\",\"survival\",\"war\",\"roleplay\",\"casual\",\"family\"]", "display_name": "Kcrazeynate"}, {"bio": null, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "updated_at": "2026-12-07T03:59:42.466+00:00", "looking_for": null, "display_name": "Djmom"}]$clonejson$::jsonb);
insert into public."push_subscriptions" select * from jsonb_populate_recordset(null::public."push_subscriptions", $clonejson$[{"id": "500016c7-b7e5-4f34-83e4-77825f123aac", "auth": "clone-redacted", "label": "Nathan\u2019s iphone", "p256dh": "clone-redacted", "enabled": true, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "endpoint": "https://example.invalid/clone-0", "created_at": "2026-11-21T18:06:37.58572+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6dc92d87-122d-46af-8db5-fce4e13431aa", "auth": "clone-redacted", "label": "Nathans PC", "p256dh": "clone-redacted", "enabled": true, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "endpoint": "https://example.invalid/clone-1", "created_at": "2026-11-30T05:09:19.326501+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2d0a3346-48ab-4650-adce-96115f05b77b", "auth": "clone-redacted", "label": "Angela\u2019s phone", "p256dh": "clone-redacted", "enabled": true, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "endpoint": "https://example.invalid/clone-2", "created_at": "2026-11-22T04:36:32.395119+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}]$clonejson$::jsonb);
insert into public."quests" select * from jsonb_populate_recordset(null::public."quests", $clonejson$[{"id": "5015fa10-cf36-433b-b2a3-6ef62b9bc4af", "title": "A Most Potent Brew", "status": "Done", "created_at": "2026-11-21T08:53:19.291126+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "description": "Cleared the giant rats from the brewery cellar and found the enlargement potion that made them. Reward paid."}, {"id": "0148f278-4445-42d2-ba19-c0a16bc36e8f", "title": "The ledger job", "status": "Done", "created_at": "2026-11-21T08:54:19.291126+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "description": "Stole back Vane's ledger and cleared the crew with Magistrate Anselm."}, {"id": "26801bfb-d5db-458e-9e8e-9b00b294ffdf", "title": "Find Elara", "status": "Done", "created_at": "2026-11-21T08:55:19.291126+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "description": "Found the missing herbalist's apprentice alive at the watchtower ruins."}, {"id": "1be8a2bb-9882-4ac3-b83d-eb48a1dc2680", "title": "The toll ledger", "status": "Done", "created_at": "2026-11-21T08:56:19.291126+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "description": "K's ledger lists the merchants he robbed on the Riverton road. Harlan is telling the Riverton town guard about the toll house bandits and K."}, {"id": "8eb9ec71-ad3c-4fe8-9264-67a9e934f405", "title": "Frozen Sick", "status": "Done", "created_at": "2026-11-21T08:57:19.291126+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d", "description": "Riverton is falling sick. Urgon Wenth, a dwarf trader back from the ruins a week ago, died this morning, cold as stone, thin blue lines on his skin. Verla Pelc, who bought some of what he found, has the same blue lines and chills, and her shop is shut. Ferol the healer, Dain the guard, and a guide who knows the road left for the ruins two days ago and have not come back. The ruins lie north, two days on foot through the cold hills, old stone and broken towers, half buried. Find the missing three, and find what is making Riverton sick."}, {"id": "bf9a0db8-5061-47da-a48c-eac600cf460c", "title": "Gnomengarde", "status": "Active", "created_at": "2026-12-07T04:24:43.903927+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "description": "The rock gnomes of Gnomengarde, southeast of Riverton, trade magical things to town. Their messengers have stopped coming, and no one knows why."}, {"id": "5409c7db-818c-4b1c-901a-4b655e181be7", "title": "Dwarven Excavation", "status": "Active", "created_at": "2026-12-07T04:24:43.903927+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "description": "A crew of dwarves digging an old working east in the hills has not sent word back in days. Someone needs to check on them."}, {"id": "01481e69-ad40-425d-a6cb-d2d789bfe98f", "title": "Umbrage Hill", "status": "Active", "created_at": "2026-12-07T04:24:43.903927+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae", "description": "Adabra Gwynn, a healer who lives alone on the hill southwest of Riverton, has not been heard from. The last traveler saw something large circling above her house."}]$clonejson$::jsonb);
insert into public."rolls" select * from jsonb_populate_recordset(null::public."rolls", $clonejson$[{"id": "f98c08f6-7e4c-4279-8659-69fb010aafa4", "label": "d20", "detail": "d20 + 5 = 21 [roll 16]", "result": 21, "roller": "Sylvie", "created_at": "2026-11-21T20:49:35.48699+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4ec7a9af-4632-4464-978a-5d51a9a37d57", "label": "d20", "detail": "d20 (advantage) + 2 = 12 [rolls 10, 4]", "result": 12, "roller": "Sylvie", "created_at": "2026-11-21T21:13:08.924206+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "664d9e1e-33ec-4be2-8156-98c3271edd51", "label": "d20", "detail": "d20 + 3 = 10 [roll 7]", "result": 10, "roller": "Someone", "created_at": "2026-11-21T21:33:24.280499+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2573e143-8a37-49b8-873e-97b4dcdb56f5", "label": "d20", "detail": "d20 + 5 = 8 [roll 3]", "result": 8, "roller": "Finn", "created_at": "2026-11-21T21:37:59.998521+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "55f4020a-43a7-4f48-b53a-ac1787d72388", "label": "d20", "detail": "d20 + 2 = 22 [roll 20]", "result": 22, "roller": "Liora", "created_at": "2026-11-21T21:38:00.591485+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "65122df7-ede6-4e12-b245-27885d6ef69c", "label": "d20", "detail": "d20 + 5 = 20 [roll 15]", "result": 20, "roller": "Milo", "created_at": "2026-11-21T21:57:48.931593+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a887e4d3-16d7-4dc8-995a-504bb18b8726", "label": "d20", "detail": "d20 + 9 = 17 [roll 8]", "result": 17, "roller": "Milo", "created_at": "2026-11-21T23:47:28.42315+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "18996bf1-ad85-4805-9b5e-acffa99ea893", "label": "d20", "detail": "d20 + 4 = 22 [roll 18]", "result": 22, "roller": "Milo", "created_at": "2026-11-21T23:47:55.284164+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0027443e-fc64-44f6-ad7e-951c3c2b892f", "label": "d20", "detail": "d20 + 4 = 12 [roll 8]", "result": 12, "roller": "Milo", "created_at": "2026-11-22T01:59:15.305032+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3cbd0087-36f8-402d-831a-7bbd309e139f", "label": "d20", "detail": "d20 + 3 = 4 [roll 1]", "result": 4, "roller": "Liora", "created_at": "2026-11-22T02:38:42.752409+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3bff3a6f-292d-4940-a10e-fcc217b2b566", "label": "d20", "detail": "d20 + 3 = 14 [roll 11]", "result": 14, "roller": "Liora", "created_at": "2026-11-22T02:38:47.158473+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "779ec1cf-858c-4b3c-aff8-2ac32ee0386b", "label": "d20", "detail": "d20 + 3 = 14 [roll 11]", "result": 14, "roller": "Finn", "created_at": "2026-11-22T02:38:48.082726+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "53631935-a411-4631-8ac8-f158c651eb4d", "label": "d20", "detail": "d20 + 3 = 22 [roll 19]", "result": 22, "roller": "Bram", "created_at": "2026-11-22T02:38:48.680878+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "03f7d7c0-4bcd-4b25-8f1d-b86f4f2b71e4", "label": "d20", "detail": "d20 + 4 = 15 [roll 11]", "result": 15, "roller": "Someone", "created_at": "2026-11-22T02:47:27.655208+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "df530fe4-7b4c-4f2a-ace5-98096bdfb962", "label": "d20", "detail": "d20 + 9 = 24 [roll 15]", "result": 24, "roller": "Someone", "created_at": "2026-11-22T02:55:40.533246+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "78b73d35-2818-4587-a9e3-517888c06d75", "label": "d20", "detail": "d20 + 4 = 5 [roll 1]", "result": 5, "roller": "Someone", "created_at": "2026-11-22T02:55:46.10796+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "81b84edc-6d67-4f3c-95bc-0aa60e536963", "label": "d20", "detail": "d20 + 4 = 14 [roll 10]", "result": 14, "roller": "Milo", "created_at": "2026-11-22T02:59:21.915181+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f32ada1d-4eeb-429a-9c78-f43850c62803", "label": "d20", "detail": "d20 + 1 = 19 [roll 18]", "result": 19, "roller": "Liora", "created_at": "2026-11-22T03:04:24.473159+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "701cd9e0-d7f9-4bcf-85fa-b9778c3a85df", "label": "d20", "detail": "d20 + 2 = 20 [roll 18]", "result": 20, "roller": "Finn", "created_at": "2026-11-22T03:04:25.275054+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8cf5077b-7611-4a1d-95cf-8381a48d4410", "label": "d20", "detail": "d20 (disadvantage) + 1 = 2 [rolls 3, 1]", "result": 2, "roller": "Bram", "created_at": "2026-11-22T03:04:25.906454+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "46737372-79f1-4422-a7a2-1593418b0af3", "label": "d20", "detail": "d20 + 2 = 17 [roll 15]", "result": 17, "roller": "Someone", "created_at": "2026-11-22T03:06:50.781635+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "89622ada-b603-4324-bcb2-056b88255607", "label": "d20", "detail": "d20 + 1 = 10 [roll 9]", "result": 10, "roller": "Liora", "created_at": "2026-11-22T03:07:28.245828+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8022a8e7-28e9-4487-b21e-6dfc20dff292", "label": "d20", "detail": "d20 + 2 = 22 [roll 20]", "result": 22, "roller": "Finn", "created_at": "2026-11-22T03:07:28.851037+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "55782532-b1dd-4fe4-90e2-56d19da66cb5", "label": "d20", "detail": "d20 + 1 = 12 [roll 11]", "result": 12, "roller": "Bram", "created_at": "2026-11-22T03:07:29.271779+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fe599ca2-23f1-498f-b37c-1686f55e5bbc", "label": "d20", "detail": "d20 + 2 = 6 [roll 4]", "result": 6, "roller": "Wolves", "created_at": "2026-11-22T03:07:29.745894+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "07a1ae2f-a420-4748-83da-3b6dfe7c83f1", "label": "d20", "detail": "d20 + 2 = 21 [roll 19]", "result": 21, "roller": "Someone", "created_at": "2026-11-22T03:09:04.640239+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "45e9ff33-7585-4263-975a-67ef5b251d69", "label": "d20", "detail": "d20 + 5 = 14 [roll 9]", "result": 14, "roller": "Milo", "created_at": "2026-11-22T03:09:37.05079+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2a06d09e-318d-4103-a471-82e38690121e", "label": "d20", "detail": "Fire Bolt d20 + 5 + Bless d4 = 25 [d20 19, d4 1]", "result": 25, "roller": "Finn", "created_at": "2026-11-22T03:10:15.080262+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c9a48e56-1173-43b3-8ed5-802aca0b0641", "label": "d10", "detail": "Fire Bolt damage d10 = 10 fire", "result": 10, "roller": "Finn", "created_at": "2026-11-22T03:10:15.649571+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2410e240-cf04-48b2-b594-ef405eacf762", "label": "d20", "detail": "Dex save d20 + 2 = 13 [roll 11] vs DC 13", "result": 13, "roller": "Wolf 1", "created_at": "2026-11-22T03:20:58.747279+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e6058a1b-3639-4b18-bc8e-78572664582f", "label": "d20", "detail": "Dex save d20 + 2 = 13 [roll 11] vs DC 13", "result": 13, "roller": "Wolf 2", "created_at": "2026-11-22T03:20:59.574686+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7a77add8-b323-4f34-b412-5e907f04daf8", "label": "d20", "detail": "Dex save d20 + 2 = 8 [roll 6] vs DC 13", "result": 8, "roller": "Wolf 3", "created_at": "2026-11-22T03:21:00.000175+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8fe1d420-5d1e-4f26-b662-d09038a91bcb", "label": "d20", "detail": "Dex save d20 + 2 = 14 [roll 12] vs DC 13", "result": 14, "roller": "Wolf 4", "created_at": "2026-11-22T03:21:00.665009+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5fd71c44-2419-468b-be80-824b595e3d5f", "label": "d20", "detail": "Dex save d20 + 2 = 13 [roll 11] vs DC 13", "result": 13, "roller": "Wolf 5", "created_at": "2026-11-22T03:21:01.060079+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ba45ef70-cd7c-4fb0-8c02-8b4d977e473e", "label": "d20", "detail": "d20 + 7 = 14 [roll 7]", "result": 14, "roller": "Milo", "created_at": "2026-11-22T03:29:04.050031+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cb7542be-a5a0-4e93-9f4f-b0fe5941ebf9", "label": "d4", "detail": "d4 + 0 = 1 [roll 1]", "result": 1, "roller": "Milo", "created_at": "2026-11-22T03:29:17.225662+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a2902ebc-2b8a-499c-b9aa-f071b297341f", "label": "d6", "detail": "d6 + 0 = 1 [roll 1]", "result": 1, "roller": "Milo", "created_at": "2026-11-22T03:29:22.836675+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ca22a3b8-df71-411c-a5b2-bc2dec9eb4ed", "label": "d20", "detail": "d20 + 9 = 19 [roll 10]", "result": 19, "roller": "Milo", "created_at": "2026-11-22T03:31:31.517993+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "21be8a8a-f6ba-45d6-a83e-5a101364fdf3", "label": "d20", "detail": "Longsword (advantage) d20 + 5 + Bless d4 = 20 [d20 14, 14, d4 1]", "result": 20, "roller": "Bram", "created_at": "2026-11-22T03:31:56.33302+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "93913564-a799-479f-9910-1934724aef3b", "label": "d8", "detail": "Longsword damage d8 + 3 = 8 slashing", "result": 8, "roller": "Bram", "created_at": "2026-11-22T03:31:57.013327+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bad5cc4c-46df-4ee9-b482-32f08e487b84", "label": "d20", "detail": "Guiding Bolt (advantage) d20 + 5 = 24 [d20 19, 11]", "result": 24, "roller": "Liora", "created_at": "2026-11-22T03:32:05.843828+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c7de8f6d-5311-41ed-81fa-d23ae80700db", "label": "d6", "detail": "Guiding Bolt damage 4d6 = 16 radiant", "result": 16, "roller": "Liora", "created_at": "2026-11-22T03:32:06.472763+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b343da06-5e34-445e-9b30-2eb232c37825", "label": "d20", "detail": "Fire Bolt d20 + 5 + Bless d4 = 18 [d20 11, d4 2]", "result": 18, "roller": "Finn", "created_at": "2026-11-22T03:32:14.163242+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "60704bf7-7629-4376-9c6f-9a7c7a62fc70", "label": "d10", "detail": "Fire Bolt damage d10 = 2 fire", "result": 2, "roller": "Finn", "created_at": "2026-11-22T03:32:14.672134+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4671f7e0-6935-47a3-934c-609af1a50af1", "label": "d20", "detail": "Wis save d20 + 1 = 2 [roll 1] vs DC 13", "result": 2, "roller": "Wolf 2", "created_at": "2026-11-22T03:40:54.398068+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ecff9a7a-67e6-4c30-9481-bb4263ee4126", "label": "d6", "detail": "Dissonant Whispers damage 3d6 = 8 psychic", "result": 8, "roller": "Sylvie", "created_at": "2026-11-22T03:40:55.114073+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "36a90701-70e5-48b4-b524-1332ce84c364", "label": "d20", "detail": "d20 + 7 = 16 [roll 9]", "result": 16, "roller": "Milo", "created_at": "2026-11-22T04:25:31.099207+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "29a67f01-b5e6-44ae-8a5a-535d2d3c5f37", "label": "d4", "detail": "d4 + 0 = 2 [roll 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-22T04:26:00.983213+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f1ee1838-8a21-40bf-96ba-f68fa23f7782", "label": "d6", "detail": "d6 + 0 = 2 [roll 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-22T04:26:06.447678+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6a8a9982-5f5c-4ddb-962a-d1c89084f503", "label": "d6", "detail": "d6 + 0 = 1 [roll 1]", "result": 1, "roller": "Milo", "created_at": "2026-11-22T04:27:19.884678+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8c7061d1-fe25-426a-8f3f-90e150bfe125", "label": "d20", "detail": "Longsword d20 + 5 + Bless d4 = 26 [d20 19, d4 2]", "result": 26, "roller": "Bram", "created_at": "2026-11-22T04:27:34.603716+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2e7be812-d801-4c05-8cf9-5caaf9852476", "label": "d8", "detail": "Longsword damage d8 + 3 = 5 slashing", "result": 5, "roller": "Bram", "created_at": "2026-11-22T04:27:35.127305+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f39ac135-e4d2-4a72-b489-d9bb1ab11e96", "label": "d20", "detail": "Guiding Bolt d20 + 5 = 19 [d20 14]", "result": 19, "roller": "Liora", "created_at": "2026-11-22T04:27:42.014597+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c96ada60-40f3-4e4d-acf4-d22a6bd44f3e", "label": "d6", "detail": "Guiding Bolt damage 4d6 = 8 radiant", "result": 8, "roller": "Liora", "created_at": "2026-11-22T04:27:42.41895+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "70f690d2-ec3f-4123-b2ab-3e0d4a3e1b6b", "label": "d20", "detail": "Bite d20 + 4 = 16 [d20 12] vs Bram AC 19", "result": 16, "roller": "Wolf 5", "created_at": "2026-11-22T04:27:54.348559+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e5f59405-f912-4932-9ca7-4316819dcc63", "label": "d20", "detail": "Fire Bolt d20 + 5 + Bless d4 = 8 [d20 2, d4 1]", "result": 8, "roller": "Finn", "created_at": "2026-11-22T04:28:00.43396+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9d7902e2-04ab-4f7b-b3a4-ff0349fa816a", "label": "d20", "detail": "Wis save d20 + 1 = 14 [roll 13] vs DC 13", "result": 14, "roller": "Wolf 5", "created_at": "2026-11-22T04:34:56.847252+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bbde7691-fbcc-43e3-bea6-3e882c2314dd", "label": "d20", "detail": "d20 + 7 = 27 [roll 20]", "result": 27, "roller": "Someone", "created_at": "2026-11-22T04:36:59.06806+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "384d60ee-c948-40f4-8f93-3b77228a121d", "label": "d6", "detail": "d6 + 0 = 5 [roll 5]", "result": 5, "roller": "Someone", "created_at": "2026-11-22T04:37:17.912827+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ff0ac14d-cf0c-42de-9b57-9d3b337cb853", "label": "d4", "detail": "d4 + 0 = 2 [roll 2]", "result": 2, "roller": "Someone", "created_at": "2026-11-22T04:38:04.21985+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f5a10826-ccc6-4451-a10a-99fa15229ab0", "label": "d6", "detail": "d6 + 0 = 3 [roll 3]", "result": 3, "roller": "Someone", "created_at": "2026-11-22T04:39:12.690103+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "58739717-ad74-4469-8602-a208d149415e", "label": "d6", "detail": "d6 + 0 = 4 [roll 4]", "result": 4, "roller": "Someone", "created_at": "2026-11-22T04:39:13.28466+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d48ded6b-3881-4182-9879-cee2e979ae6e", "label": "d20", "detail": "d20 + 2 = 20 [roll 18]", "result": 20, "roller": "Milo", "created_at": "2026-11-22T04:42:25.594076+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d59e37b1-2c90-4646-b508-e5d41c6181f9", "label": "d20", "detail": "d20 + 5 = 8 [roll 3]", "result": 8, "roller": "Milo", "created_at": "2026-11-22T04:45:30.645671+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "14c02fcf-b4c3-4ad7-8fb4-23d8d654796e", "label": "d20", "detail": "Investigation d20 + 0 = 8 [roll 8] vs DC 12", "result": 8, "roller": "Liora", "created_at": "2026-11-22T04:46:17.81823+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d6c0c022-9426-4f4f-9530-48a41aa427b1", "label": "d20", "detail": "Investigation d20 + 5 = 14 [roll 9] vs DC 12", "result": 14, "roller": "Finn", "created_at": "2026-11-22T04:46:18.485806+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "10d43451-5de6-4916-932e-96dcf265a5ee", "label": "d20", "detail": "Investigation d20 + 0 = 8 [roll 8] vs DC 12", "result": 8, "roller": "Bram", "created_at": "2026-11-22T04:46:19.009309+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a7b6f6a2-7630-4d47-9570-cd3b31fb35b9", "label": "3d6", "detail": "3d6 + 0 = 4 [rolls 1, 1, 2]", "result": 4, "roller": "Milo", "created_at": "2026-11-22T05:10:38.284486+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1bdcdff0-5197-4b04-9e74-fd4cf1141eb2", "label": "3d6", "detail": "3d6 + 0 = 11 [rolls 1, 5, 5]", "result": 11, "roller": "Milo", "created_at": "2026-11-22T05:12:09.732469+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "27f33575-d988-4aab-b746-71b694270293", "label": "2d20", "detail": "2d20 + 0 = 31 [rolls 11, 20]", "result": 31, "roller": "Milo", "created_at": "2026-11-22T05:12:22.446009+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "aef7ed84-07c9-4118-992d-ee8133ee9a12", "label": "2d20", "detail": "2d20 + 0 = 15 [rolls 3, 12]", "result": 15, "roller": "Milo", "created_at": "2026-11-22T05:13:29.39726+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "96871087-2171-4616-9c71-39cce846367c", "label": "2d20", "detail": "2d20 + 0 = 12 [rolls 11, 1]", "result": 12, "roller": "Milo", "created_at": "2026-11-22T05:28:05.63876+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "dd945ac2-8341-46d8-89e1-b1f89090e1bd", "label": "2d20", "detail": "2d20 + 0 = 11 [rolls 4, 7]", "result": 11, "roller": "Milo", "created_at": "2026-11-22T05:28:20.384237+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1c04d164-3004-46a2-86aa-0a20354899c7", "label": "2d6", "detail": "2d6 + 0 = 6 [rolls 2, 4]", "result": 6, "roller": "Milo", "created_at": "2026-11-22T05:28:30.871697+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e2501c45-5d62-46db-ba6c-ef28934a5b11", "label": "3d4", "detail": "3d4 + 0 = 5 [rolls 2, 2, 1]", "result": 5, "roller": "Milo", "created_at": "2026-11-22T05:28:42.362449+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "46a92cb6-b3f0-4e16-a709-f5d36b6c8b1b", "label": "2d8", "detail": "2d8 + 0 = 7 [rolls 3, 4]", "result": 7, "roller": "Milo", "created_at": "2026-11-22T05:33:36.554273+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "95af3bd2-1c60-431c-a50e-6c040ce5a36c", "label": "2d8", "detail": "2d8 + 0 = 16 [rolls 8, 8]", "result": 16, "roller": "Milo", "created_at": "2026-11-22T05:33:42.525382+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ebe83150-a5cb-4536-ac9f-6bb8424555f9", "label": "2d20", "detail": "2d20 + 0 = 12 [rolls 7, 5]", "result": 12, "roller": "Milo", "created_at": "2026-11-22T05:33:52.79734+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5bb44999-91f8-4e12-b590-5d5a2d0f874e", "label": "d20", "detail": "d20 (advantage) + 0 = 2 [rolls 1, 2, kept 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-22T05:58:36.225109+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bd46290e-99d3-4eca-8ac6-5797d52af7af", "label": "d20", "detail": "d20 (advantage) + 0 = 13 [rolls 13, 8, kept 13]", "result": 13, "roller": "Milo", "created_at": "2026-11-22T05:58:45.024423+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "96cc2488-fda3-4b97-bba2-cfc60bbb17c1", "label": "5d6", "detail": "5d6 + 0 = 19 [rolls 6, 5, 1, 6, 1]", "result": 19, "roller": "Milo", "created_at": "2026-11-22T06:17:58.148803+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d5fcd7c7-ce10-4f4b-8dfc-477e8c1232a5", "label": "5d6", "detail": "5d6 + 0 = 18 [rolls 2, 2, 5, 3, 6]", "result": 18, "roller": "Milo", "created_at": "2026-11-22T06:18:32.900288+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "72a0d4cf-eed1-4ded-9406-ddb9045f8761", "label": "5d20", "detail": "5d20 + 0 = 42 [rolls 12, 3, 10, 6, 11]", "result": 42, "roller": "Milo", "created_at": "2026-11-22T06:18:43.564223+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "78a3cc00-77bb-46f2-ac6f-57cf25392ffb", "label": "d20", "detail": "d20 (advantage) + 0 = 15 [rolls 6, 15, kept 15]", "result": 15, "roller": "Milo", "created_at": "2026-11-22T06:19:06.728834+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a5bb70a7-8370-4a85-9a7a-77b10590dc7a", "label": "d20", "detail": "d20 (advantage) + 0 = 11 [rolls 11, 11, kept 11]", "result": 11, "roller": "Milo", "created_at": "2026-11-22T06:23:00.409853+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ccdbfa02-a9ba-4e5c-9fdb-d65ee6eb398b", "label": "d20", "detail": "d20 (advantage) + 0 = 17 [rolls 10, 17, kept 17]", "result": 17, "roller": "Milo", "created_at": "2026-11-22T06:26:49.961277+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ede4c157-4b0f-4f7d-a083-b749f2fe1d6b", "label": "d20", "detail": "d20 (advantage) + 0 = 16 [rolls 9, 16, kept 16]", "result": 16, "roller": "Milo", "created_at": "2026-11-22T06:27:01.132475+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "805df5d9-5028-44a0-977a-e4f7e7d90faa", "label": "d20", "detail": "d20 (advantage) + 0 = 17 [rolls 6, 17, kept 17]", "result": 17, "roller": "Milo", "created_at": "2026-11-22T06:27:15.092172+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "37351646-bac6-414e-a645-592562763c49", "label": "d20", "detail": "d20 (advantage) + 0 = 12 [rolls 1, 12, kept 12]", "result": 12, "roller": "Milo", "created_at": "2026-11-22T06:27:30.683878+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "96e6c574-e17d-482b-be72-bd3652c19734", "label": "d20", "detail": "d20 (advantage) + 0 = 11 [rolls 3, 11, kept 11]", "result": 11, "roller": "Milo", "created_at": "2026-11-22T06:27:53.082767+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3f0958ff-4636-461b-bcb5-3cbf212f9a78", "label": "5d20", "detail": "5d20 + 0 = 49 [rolls 3, 9, 18, 3, 16]", "result": 49, "roller": "Milo", "created_at": "2026-11-22T06:28:09.280024+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2217c4b2-5855-4ca2-a71a-0ba1c4562161", "label": "5d20", "detail": "5d20 + 0 = 49 [rolls 13, 12, 18, 5, 1]", "result": 49, "roller": "Milo", "created_at": "2026-11-22T06:34:44.917152+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3c4f01b5-3fea-475c-bbf0-423f29187a8b", "label": "5d20", "detail": "5d20 + 0 = 52 [rolls 18, 9, 16, 7, 2]", "result": 52, "roller": "Milo", "created_at": "2026-11-22T06:35:23.106401+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b442c9ef-8bfb-430d-a35f-6885dd3428fd", "label": "5d20", "detail": "5d20 + 0 = 47 [rolls 17, 2, 9, 6, 13]", "result": 47, "roller": "Milo", "created_at": "2026-11-22T06:35:42.863784+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2cbc047d-6213-4f53-b89a-f085c1d301be", "label": "5d20", "detail": "5d20 + 0 = 53 [rolls 7, 10, 20, 3, 13]", "result": 53, "roller": "Milo", "created_at": "2026-11-22T06:35:52.089422+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "91c90422-9c3c-4551-8f12-b9a7df664a7b", "label": "5d20", "detail": "5d20 + 0 = 59 [rolls 8, 3, 12, 19, 17]", "result": 59, "roller": "Milo", "created_at": "2026-11-22T06:37:11.779216+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f87a265a-d7ef-4037-8d9d-e4c063c0bb86", "label": "5d6", "detail": "5d6 + 0 = 19 [rolls 2, 6, 3, 5, 3]", "result": 19, "roller": "Milo", "created_at": "2026-11-22T06:56:53.917848+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e9274e79-2aee-46ab-8e8c-6ef8fe8f182d", "label": "5d20", "detail": "5d20 + 0 = 37 [rolls 5, 3, 9, 2, 18]", "result": 37, "roller": "Milo", "created_at": "2026-11-22T06:57:07.404867+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9971ffd1-ac19-4a80-81ce-b9e1906fd08f", "label": "5d20", "detail": "5d20 + 0 = 54 [rolls 10, 19, 8, 2, 15]", "result": 54, "roller": "Milo", "created_at": "2026-11-22T06:57:16.917056+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b70576b3-74b8-4ea9-8b62-ae2f8e6a788f", "label": "5d20", "detail": "5d20 + 0 = 61 [rolls 8, 11, 6, 16, 20]", "result": 61, "roller": "Milo", "created_at": "2026-11-22T06:57:27.493401+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f43b0d3a-180c-46a7-a62b-a721893ce122", "label": "5d20", "detail": "5d20 + 0 = 50 [rolls 14, 14, 3, 18, 1]", "result": 50, "roller": "Milo", "created_at": "2026-11-22T06:57:34.858918+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "582e3fb5-f209-4f6f-85fe-8f19133afdcb", "label": "5d20", "detail": "5d20 + 0 = 62 [rolls 16, 20, 18, 5, 3]", "result": 62, "roller": "Milo", "created_at": "2026-11-22T06:57:41.276483+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ad86ee15-8bdb-445d-9d06-3b229afbaac1", "label": "5d4", "detail": "5d4 + 0 = 6 [rolls 1, 1, 2, 1, 1]", "result": 6, "roller": "Milo", "created_at": "2026-11-22T06:57:47.303699+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d7e2e02b-ee11-4fac-9e7b-01f8ab28310f", "label": "5d4", "detail": "5d4 + 0 = 15 [rolls 3, 2, 4, 3, 3]", "result": 15, "roller": "Milo", "created_at": "2026-11-22T06:57:52.346024+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bd2c6b22-8d34-4c46-a566-bc5bd01d7437", "label": "5d6", "detail": "5d6 + 0 = 18 [rolls 3, 5, 2, 3, 5]", "result": 18, "roller": "Milo", "created_at": "2026-11-22T06:57:58.948102+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2b310b3b-d16a-4047-959e-257354d3cb42", "label": "5d8", "detail": "5d8 + 0 = 23 [rolls 7, 8, 5, 1, 2]", "result": 23, "roller": "Milo", "created_at": "2026-11-22T06:58:10.236477+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "857a3294-9324-4f7a-8745-17bd3558625b", "label": "5d8", "detail": "5d8 + 0 = 15 [rolls 1, 4, 1, 1, 8]", "result": 15, "roller": "Milo", "created_at": "2026-11-22T07:01:04.830942+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a40b5f8a-4af4-4975-bca3-1c255fbf09ea", "label": "5d8", "detail": "5d8 + 0 = 20 [rolls 4, 1, 6, 2, 7]", "result": 20, "roller": "Milo", "created_at": "2026-11-22T07:01:21.849928+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "047b429b-86b7-4eef-af77-37d35bfab19f", "label": "5d10", "detail": "5d10 + 0 = 23 [rolls 3, 7, 5, 4, 4]", "result": 23, "roller": "Milo", "created_at": "2026-11-22T07:01:29.241633+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "077273da-e3a4-487b-b0bf-1803aec53c88", "label": "5d10", "detail": "5d10 + 0 = 28 [rolls 1, 9, 7, 9, 2]", "result": 28, "roller": "Milo", "created_at": "2026-11-22T07:01:36.727379+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d8b9ee75-6fca-456c-8475-a3bcc3205476", "label": "5d12", "detail": "5d12 + 0 = 16 [rolls 1, 2, 6, 3, 4]", "result": 16, "roller": "Milo", "created_at": "2026-11-22T07:02:01.917045+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d1d79741-de16-4e46-8493-bc062a32814f", "label": "d20", "detail": "d20 + 0 = 7 [rolls 7]", "result": 7, "roller": "Milo", "created_at": "2026-11-22T07:02:21.395401+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a6412d54-90a6-47f9-a1f6-b122a1c3f8b9", "label": "d20", "detail": "d20 + 0 = 16 [rolls 16]", "result": 16, "roller": "Milo", "created_at": "2026-11-22T07:02:35.591422+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "487013d8-bdc1-4fe4-a295-c9c40247a846", "label": "d20", "detail": "d20 + 0 = 4 [rolls 4]", "result": 4, "roller": "Milo", "created_at": "2026-11-22T07:18:42.715024+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3ec735a6-e299-4e5e-a25c-18dd8d708e76", "label": "d20", "detail": "d20 + 0 = 14 [rolls 14]", "result": 14, "roller": "Milo", "created_at": "2026-11-22T07:18:48.679327+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1a096f3d-a6c9-4979-9af2-f022bbc2de42", "label": "d20", "detail": "d20 + 0 = 8 [rolls 8]", "result": 8, "roller": "Milo", "created_at": "2026-11-22T07:18:55.744213+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8239a365-7f01-4f2d-9d94-4470a11e20b3", "label": "5d20", "detail": "5d20 + 0 = 61 [rolls 14, 15, 19, 1, 12]", "result": 61, "roller": "Milo", "created_at": "2026-11-22T07:19:02.168802+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7fd1a6c1-1930-46e0-b42b-75899726b0f8", "label": "5d20", "detail": "5d20 + 0 = 41 [rolls 11, 15, 5, 4, 6]", "result": 41, "roller": "Milo", "created_at": "2026-11-22T07:19:09.385805+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bd5ff8a3-86ef-46a3-a6ea-60e585637851", "label": "5d4", "detail": "5d4 + 0 = 10 [rolls 2, 2, 4, 1, 1]", "result": 10, "roller": "Milo", "created_at": "2026-11-22T07:19:14.954398+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a77daee2-9a30-4576-8c9e-006484f64354", "label": "5d4", "detail": "5d4 + 0 = 11 [rolls 2, 3, 3, 1, 2]", "result": 11, "roller": "Milo", "created_at": "2026-11-22T07:19:20.829838+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "70ac371e-1d3a-4893-8b44-8f011d458be2", "label": "5d4", "detail": "5d4 + 0 = 7 [rolls 1, 1, 3, 1, 1]", "result": 7, "roller": "Milo", "created_at": "2026-11-22T07:19:25.693381+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a057c44d-32d4-4cc2-be7e-5174cba73e33", "label": "5d8", "detail": "5d8 + 0 = 26 [rolls 2, 6, 5, 7, 6]", "result": 26, "roller": "Milo", "created_at": "2026-11-22T07:19:33.244419+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bb960602-8c7d-46da-8717-1ac1ba8c0733", "label": "5d8", "detail": "5d8 + 0 = 24 [rolls 8, 5, 2, 4, 5]", "result": 24, "roller": "Milo", "created_at": "2026-11-22T07:19:39.539167+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "68b17e77-bdeb-48da-9633-5c591c1c388a", "label": "5d8", "detail": "5d8 + 0 = 16 [rolls 4, 5, 2, 1, 4]", "result": 16, "roller": "Milo", "created_at": "2026-11-22T07:20:03.987538+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8cbe5bd6-ad28-46ca-bb9d-23c3ef7e9bf8", "label": "5d10", "detail": "5d10 + 0 = 25 [rolls 4, 6, 3, 3, 9]", "result": 25, "roller": "Milo", "created_at": "2026-11-22T07:20:12.558038+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8a4a8cf6-f3e2-41c7-9a69-156bec0c7fab", "label": "d20", "detail": "d20 (disadvantage) + 0 = 1 [rolls 1, 15, kept 1]", "result": 1, "roller": "Milo", "created_at": "2026-11-22T07:20:30.376176+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "56e30fed-086d-445d-85d0-d630091fb2a9", "label": "d20", "detail": "d20 (disadvantage) + 0 = 2 [rolls 2, 2, kept 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-22T07:24:01.736861+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "806216fd-32b0-4026-8ee9-931fbfb9e9e5", "label": "d20", "detail": "d20 + 0 = 9 [rolls 9]", "result": 9, "roller": "Milo", "created_at": "2026-11-22T07:46:38.513314+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3a73cbc1-268b-41eb-9a75-88509b1d8dd1", "label": "d20", "detail": "d20 + 0 = 14 [rolls 14]", "result": 14, "roller": "Milo", "created_at": "2026-11-22T07:46:55.590886+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f7db7aa4-9068-42f0-ab19-231e88a71467", "label": "d20", "detail": "d20 + 0 = 9 [rolls 9]", "result": 9, "roller": "Milo", "created_at": "2026-11-22T07:47:11.606391+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8b6b794e-ee4b-4609-9ce0-8c476cb92680", "label": "d20", "detail": "d20 + 0 = 3 [rolls 3]", "result": 3, "roller": "Milo", "created_at": "2026-11-22T07:47:43.590474+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "09079492-cb71-44a6-9b54-7a991dc886a2", "label": "d20", "detail": "d20 + 0 = 12 [rolls 12]", "result": 12, "roller": "Milo", "created_at": "2026-11-22T07:47:56.100155+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2e57876b-c2a2-4020-9e07-91084b6adf64", "label": "d20", "detail": "d20 + 0 = 11 [rolls 11]", "result": 11, "roller": "Milo", "created_at": "2026-11-22T07:49:57.198158+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f14d160f-8faa-428a-abe2-e1e745cbec5e", "label": "d20", "detail": "d20 + 0 = 10 [rolls 10]", "result": 10, "roller": "Milo", "created_at": "2026-11-22T07:50:12.739593+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "52732ba0-8031-49d4-9ad5-acb6e1b986b0", "label": "4d6", "detail": "4d6 + 0 = 10 [rolls 2, 4, 1, 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-22T07:50:22.853005+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "65c42637-c9f1-467e-87e1-a3e342b1ab46", "label": "4d6", "detail": "4d6 + 0 = 17 [rolls 6, 1, 6, 4]", "result": 17, "roller": "Milo", "created_at": "2026-11-22T07:50:53.585975+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "10f7ebb1-8350-44c1-97c6-3fcbbc477f33", "label": "4d6", "detail": "4d6 + 0 = 17 [rolls 6, 2, 3, 6]", "result": 17, "roller": "Milo", "created_at": "2026-11-22T07:51:05.518512+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ca2f99b4-19e8-40c0-b210-c9ad94aaed73", "label": "d20", "detail": "d20 + 7 = 21 [rolls 14]", "result": 21, "roller": "Milo", "created_at": "2026-11-22T08:58:21.714503+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5f5f6fa7-c59d-4dce-9a6c-b629ab1fea27", "label": "d20", "detail": "d20 + 0 = 6 [rolls 6]", "result": 6, "roller": "Milo", "created_at": "2026-11-22T23:28:00.981622+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6937b350-8803-4850-9d65-abe6b384ce35", "label": "d20", "detail": "d20 + 0 = 10 [rolls 10]", "result": 10, "roller": "Milo", "created_at": "2026-11-22T23:30:16.31987+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e93855bc-4bb8-4048-9421-5b9ddf5d4309", "label": "d20", "detail": "d20 + 7 = 13 [rolls 6]", "result": 13, "roller": "Milo", "created_at": "2026-11-22T23:49:03.283664+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "256b3345-8837-40b9-887d-7ba275749a80", "label": "d20", "detail": "d20 + 2 = 10 [rolls 8]", "result": 10, "roller": "Sylvie", "created_at": "2026-11-22T23:49:44.133139+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1faad7d8-3a30-4165-9e58-5f2e3ca1ea9e", "label": "d20", "detail": "d20 + 1 = 12 [rolls 11]", "result": 12, "roller": "Liora", "created_at": "2026-11-22T23:50:15.495652+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4f193ec1-4ac4-4ac7-b27c-8539eaadb291", "label": "d20", "detail": "d20 + 2 = 3 [rolls 1]", "result": 3, "roller": "Finn", "created_at": "2026-11-22T23:50:15.968849+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b747e8dc-6fa7-4922-8a85-b11f091cb449", "label": "d20", "detail": "d20 + 1 = 18 [rolls 17, 18, disadvantage keeps 17]", "result": 18, "roller": "Bram", "created_at": "2026-11-22T23:50:16.384624+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "73374ef3-81ac-4477-8a5b-6dfd7f85e4b2", "label": "d20", "detail": "d20 (advantage) + 5 = 13 [rolls 6, 8, kept 8]", "result": 13, "roller": "Sylvie", "created_at": "2026-11-22T23:57:07.308347+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "dd42efaa-5ce4-40c1-93a3-c2f0df655dbf", "label": "d20", "detail": "d20 + 1 = 14 [rolls 13]", "result": 14, "roller": "Dain", "created_at": "2026-11-23T00:27:21.198573+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "27bb0463-bc32-4cab-9c4f-af6c72836227", "label": "d20", "detail": "d20 + 2 = 19 [rolls 17]", "result": 19, "roller": "Dain", "created_at": "2026-11-23T00:27:21.703638+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9431e1c2-3dee-498f-852f-c808d7c3a333", "label": "d20", "detail": "d20 + 7 = 11 [rolls 4]", "result": 11, "roller": "Milo", "created_at": "2026-11-23T00:33:58.34997+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "67973093-77ca-4d2a-835c-5e35baefc9de", "label": "d20", "detail": "d20 + 9 = 26 [rolls 17]", "result": 26, "roller": "Milo", "created_at": "2026-11-23T00:34:22.234272+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3e48ec4e-db7c-476f-b5c2-da019729afba", "label": "d20", "detail": "d20 + 4 = 14 [rolls 10]", "result": 14, "roller": "Milo", "created_at": "2026-11-23T00:34:54.503619+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "477ae47e-0305-449c-80a5-fc83aef0f376", "label": "d20", "detail": "d20 + 1 = 13 [rolls 12]", "result": 13, "roller": "Dain", "created_at": "2026-11-23T00:41:40.615501+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c38568d9-4d69-4453-a635-9ac80c86ea43", "label": "d20", "detail": "d20 + 2 = 19 [rolls 17]", "result": 19, "roller": "Dain", "created_at": "2026-11-23T00:41:41.390438+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "33c79046-82ca-42ed-8c5b-2dd4ea02a101", "label": "d20", "detail": "d20 + 9 = 29 [rolls 20]", "result": 29, "roller": "Milo", "created_at": "2026-11-23T00:45:50.361406+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9fd8ce40-79d7-453f-b956-c6e46b862b3e", "label": "d20", "detail": "d20 + 4 = 8 [rolls 4]", "result": 8, "roller": "Milo", "created_at": "2026-11-23T00:46:01.545059+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bdce2f7c-818d-4c9b-a9a4-4451a5bb3f5e", "label": "d20", "detail": "d20 + 2 = 18 [rolls 16]", "result": 18, "roller": "Dain", "created_at": "2026-11-23T03:27:21.383421+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8289718e-9a00-41ec-9135-b65d0e1f0144", "label": "d20", "detail": "d20 + 4 = 6 [rolls 2]", "result": 6, "roller": "Milo", "created_at": "2026-11-23T03:29:48.027813+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6e262250-a058-4c90-922e-e7f86c4035d1", "label": "d20", "detail": "d20 + 2 = 14 [rolls 12]", "result": 14, "roller": "Dain", "created_at": "2026-11-23T03:36:45.405393+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "37cee8f6-d93a-4f11-b6bc-86602452aeee", "label": "d20", "detail": "d20 + 5 = 20 [rolls 15]", "result": 20, "roller": "Milo", "created_at": "2026-11-23T03:39:58.036646+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8529f955-bca0-4c95-90fd-29d4da9ca553", "label": "d20", "detail": "d20 + 5 = 16 [rolls 11]", "result": 16, "roller": "Finn", "created_at": "2026-11-23T03:43:07.168277+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c509cbd6-3cc2-4e91-a304-f05ce8e2114a", "label": "d20", "detail": "d20 + 4 = 23 [rolls 19]", "result": 23, "roller": "Milo", "created_at": "2026-11-23T04:05:46.321554+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7076f0f5-42c9-4f7a-b25a-2c36a0752134", "label": "d20", "detail": "d20 + 2 = 3 [rolls 1]", "result": 3, "roller": "Sylvie", "created_at": "2026-11-23T04:06:29.59834+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5da01f9d-5386-492c-9db2-8afa0d8d4c11", "label": "d20", "detail": "d20 + 2 = 16 [rolls 14]", "result": 16, "roller": "Sylvie", "created_at": "2026-11-23T04:21:34.09024+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b85ba973-3316-4e32-857d-d29fc8cee744", "label": "d20", "detail": "d20 + 2 = 22 [rolls 20]", "result": 22, "roller": "Sylvie", "created_at": "2026-11-23T04:22:34.148092+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cd0bcd30-cc7c-44a4-929c-687cbfcadfd8", "label": "d20", "detail": "d20 + 5 = 15 [rolls 10]", "result": 15, "roller": "Sylvie", "created_at": "2026-11-23T04:31:35.498434+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e9635324-4356-4371-9701-da979d3b9c9e", "label": "d20", "detail": "d20 + 1 = 11 [roll 10]", "result": 11, "roller": "Bram", "created_at": "2026-11-23T04:33:42.69262+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ed495e28-8b86-497b-820a-3006395b18e4", "label": "d20", "detail": "d20 + 7 = 12 [rolls 5]", "result": 12, "roller": "Milo", "created_at": "2026-11-23T04:35:11.588195+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "26b14587-63e9-4f90-b4d0-c67240356385", "label": "d20", "detail": "d20 + 1 = 18 [roll 17]", "result": 18, "roller": "Bram", "created_at": "2026-11-23T04:36:07.404591+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e3d5441c-d691-4520-9df9-61ff2cfd5622", "label": "d20", "detail": "d20 + 1 = 5 [roll 4]", "result": 5, "roller": "Bram", "created_at": "2026-11-23T04:36:07.867672+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2d5bb101-ba5c-4b5c-bc52-74ffd3d2622c", "label": "d20", "detail": "d20 + 5 = 9 [roll 4]", "result": 9, "roller": "Liora", "created_at": "2026-11-23T04:36:10.8599+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d632abd4-5897-48c0-b95a-41ae0115cc59", "label": "d8", "detail": "d8 + 3 = 8 [rolls 5]", "result": 8, "roller": "Sylvie", "created_at": "2026-11-23T04:51:40.518989+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cf2cd9fa-deff-4c03-89d6-2130405ee9e3", "label": "d20", "detail": "d20 + 0 = 3 [roll 3]", "result": 3, "roller": "Liora", "created_at": "2026-11-23T04:58:06.767814+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "97a0aa10-1985-4d50-8d00-f1b55c6e68cb", "label": "d20", "detail": "d20 + 5 = 13 [roll 8]", "result": 13, "roller": "Finn", "created_at": "2026-11-23T04:58:07.324577+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f67b6f29-6ab9-43d5-bc89-045250493ca3", "label": "d20", "detail": "d20 + 0 = 2 [roll 2]", "result": 2, "roller": "Bram", "created_at": "2026-11-23T04:58:07.84586+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "59932b5e-9efe-4a5b-803f-9c087f41ca49", "label": "d20", "detail": "d20 + 5 = 10 [rolls 5]", "result": 10, "roller": "Milo", "created_at": "2026-11-23T04:59:32.883629+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9d2f8182-6444-4c88-b9f2-42ecb42fd896", "label": "d20", "detail": "d20 + 3 = 14 [rolls 11]", "result": 14, "roller": "Sylvie", "created_at": "2026-11-23T04:59:33.857926+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "674fcd88-7061-44ea-8a4f-5a20d66e17c2", "label": "d20", "detail": "d20 + 2 = 10 [roll 8]", "result": 10, "roller": "Dain", "created_at": "2026-11-23T05:07:06.289109+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1b58debf-e216-4b29-aad3-316d75658b2f", "label": "d20", "detail": "d20 + 4 = 21 [rolls 17]", "result": 21, "roller": "Milo", "created_at": "2026-11-23T05:09:49.651734+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "07fdb7d4-1f3f-4680-a9b0-762b396e87c8", "label": "d20", "detail": "d20 + 2 = 22 [rolls 20]", "result": 22, "roller": "Sylvie", "created_at": "2026-11-23T05:14:50.944422+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7d11cb65-cb67-4e67-b4ac-a13c43d0ca5b", "label": "d8", "detail": "d8 + 3 = 10 [rolls 7]", "result": 10, "roller": "Liora", "created_at": "2026-11-25T03:49:51.671843+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5808613e-7e3b-4b81-88c8-7432a2740eca", "label": "d8", "detail": "d8 + 3 = 10 [rolls 7]", "result": 10, "roller": "Sylvie", "created_at": "2026-11-25T03:52:30.984853+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8dd913a2-1afe-4fb5-b462-53b75abb643f", "label": "d20", "detail": "d20 + 2 = 15 [rolls 13]", "result": 15, "roller": "Sylvie", "created_at": "2026-11-25T04:04:31.409869+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "55fa2939-34aa-4c51-9058-3c722f34bb5c", "label": "d20", "detail": "d20 + 4 = 14 [rolls 10]", "result": 14, "roller": "Milo", "created_at": "2026-11-25T04:04:34.909787+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d5485794-b6ca-4d18-96ce-0d392d336686", "label": "d20", "detail": "d20 + 5 = 6 [rolls 1]", "result": 6, "roller": "Sylvie", "created_at": "2026-11-25T04:11:18.000471+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d9a1171c-df69-4f89-9a80-d56de5e1315f", "label": "d20", "detail": "d20 + 7 = 19 [rolls 12]", "result": 19, "roller": "Milo", "created_at": "2026-11-25T21:02:19.487237+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fe834d54-d45b-4dee-85fe-3deb2402e732", "label": "d20", "detail": "d20 + 7 = 23 [rolls 16]", "result": 23, "roller": "Milo", "created_at": "2026-11-25T21:02:27.667685+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8bc42af7-bac4-4815-97b2-59b3cc254082", "label": "d20", "detail": "d20 + 7 = 21 [rolls 14]", "result": 21, "roller": "Milo", "created_at": "2026-11-26T19:44:13.672739+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b99aa19b-e9f0-4fce-8c92-cecc6d85151a", "label": "d20", "detail": "d20 + 7 = 26 [rolls 19]", "result": 26, "roller": "Milo", "created_at": "2026-11-26T19:45:43.900696+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c0dc4381-6a19-4da5-b71a-97ebbd8c8508", "label": "d20", "detail": "d20 + 7 = 24 [rolls 17]", "result": 24, "roller": "Milo", "created_at": "2026-11-26T19:47:36.533884+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c53a1b83-e713-420c-840f-c741c7107890", "label": "d20", "detail": "d20 + 7 = 16 [rolls 9]", "result": 16, "roller": "Milo", "created_at": "2026-11-26T19:48:29.553199+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "113c79be-e439-44f7-94c3-d24aef0e1a23", "label": "d20", "detail": "d20 + 7 = 22 [rolls 15]", "result": 22, "roller": "Milo", "created_at": "2026-11-26T19:48:37.792076+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8405c770-2fa6-47f0-95cc-8d247f8d203b", "label": "d20", "detail": "d20 + 7 = 15 [rolls 8]", "result": 15, "roller": "Milo", "created_at": "2026-11-26T20:08:11.782491+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2031085f-70be-458f-8fbb-754ce37af03a", "label": "d20", "detail": "d20 + 7 = 10 [rolls 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-26T20:09:33.498079+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9df5b2a9-f975-45ad-8030-ff7e14d6e969", "label": "d20", "detail": "d20 + 7 = 25 [rolls 18]", "result": 25, "roller": "Milo", "created_at": "2026-11-26T20:20:56.721462+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1af49488-ea85-4a62-9d69-78c32496e21c", "label": "d20", "detail": "d20 + 7 = 14 [rolls 7]", "result": 14, "roller": "Milo", "created_at": "2026-11-26T20:23:08.62961+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "59279f09-fc10-4b22-9923-c9ef26296c4c", "label": "d20", "detail": "d20 + 7 = 19 [rolls 12]", "result": 19, "roller": "Milo", "created_at": "2026-11-26T20:23:14.831998+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "569eab00-c4ae-4d23-bcd0-e4ab420421fb", "label": "d20", "detail": "d20 + 7 = 11 [rolls 4]", "result": 11, "roller": "Milo", "created_at": "2026-11-26T20:23:25.758095+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f61ba3ec-5a8e-4562-9b8f-b85291192cb7", "label": "d20", "detail": "d20 + 4 = 15 [rolls 11]", "result": 15, "roller": "Milo", "created_at": "2026-11-26T20:46:14.443443+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f8ac2a01-afa0-4be0-9399-f22827f0a726", "label": "d20", "detail": "d20 + 7 = 14 [rolls 7]", "result": 14, "roller": "Milo", "created_at": "2026-11-26T20:47:27.621024+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "33f3f511-fd00-446e-9e36-249e9108f2c7", "label": "d20", "detail": "d20 + 7 = 10 [rolls 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-26T20:50:57.019443+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "95c5709c-1dd5-455b-a9b5-008acf45775a", "label": "d20", "detail": "d20 + 7 = 24 [rolls 17]", "result": 24, "roller": "Milo", "created_at": "2026-11-26T21:21:25.446461+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c433b00d-f434-437d-9b9f-81df5ed93c4b", "label": "d20", "detail": "d20 + 7 = 20 [rolls 13]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T21:21:46.56257+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3c6934fb-f7da-4aa8-bce8-6fdb59ed2c74", "label": "d20", "detail": "d20 + 7 = 26 [rolls 19]", "result": 26, "roller": "Milo", "created_at": "2026-11-26T21:29:06.353255+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d0af1298-570e-4650-8814-3d05f42f823c", "label": "d20", "detail": "d20 + 7 = 10 [rolls 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-26T21:29:29.252587+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e785e4db-3d8c-41b7-8f6c-1a6df776cd3b", "label": "d20", "detail": "d20 + 7 = 10 [rolls 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-26T21:29:54.695714+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "509d00fa-6334-457d-b5ea-6e1ae6efa87b", "label": "d20", "detail": "d20 + 7 = 13 [rolls 6]", "result": 13, "roller": "Milo", "created_at": "2026-11-26T21:30:25.745416+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9ab3d829-2021-4f20-b396-2139b6b181ca", "label": "d20", "detail": "d20 + 7 = 10 [rolls 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-26T21:40:04.611017+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "db91e823-b6b4-4235-87c2-1c50fe5137cc", "label": "d20", "detail": "d20 + 7 = 20 [rolls 13]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T21:40:11.694246+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "57575429-5e40-468d-a485-b17d385ae812", "label": "d20", "detail": "d20 + 7 = 14 [rolls 7]", "result": 14, "roller": "Milo", "created_at": "2026-11-26T21:40:34.329246+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "52365ecd-05d9-4cb5-a21a-69cc7501221c", "label": "d20", "detail": "d20 + 7 = 17 [rolls 10]", "result": 17, "roller": "Milo", "created_at": "2026-11-26T21:40:42.96703+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6ae2c65a-f72d-4ebe-aead-9890f69dc9a9", "label": "d20", "detail": "d20 + 7 = 23 [rolls 16]", "result": 23, "roller": "Milo", "created_at": "2026-11-26T21:46:23.112898+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3a4f5f8e-48c8-4415-9f40-ca68a1142970", "label": "d20", "detail": "d20 + 7 = 8 [rolls 1]", "result": 8, "roller": "Milo", "created_at": "2026-11-26T21:46:28.550716+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c82f85dd-e2d9-45cf-aadb-c553a07a574f", "label": "d20", "detail": "d20 + 7 = 17 [rolls 10]", "result": 17, "roller": "Milo", "created_at": "2026-11-26T21:48:45.343417+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5ca3ab4d-7118-457c-8670-84a9ef6fed3f", "label": "d20", "detail": "d20 + 7 = 20 [rolls 13]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T21:48:56.166587+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7f4f70e8-eb2b-4432-9960-f0f3488c0ad7", "label": "d20", "detail": "d20 + 7 = 10 [rolls 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-26T21:49:08.920231+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "73451260-226e-4a95-bf72-583244c2aa67", "label": "d20", "detail": "d20 + 7 = 12 [rolls 5]", "result": 12, "roller": "Milo", "created_at": "2026-11-26T21:49:22.789761+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "29bcf4b9-9145-4cde-aa7b-f9ebf3a63f23", "label": "d20", "detail": "d20 + 7 = 15 [rolls 8]", "result": 15, "roller": "Milo", "created_at": "2026-11-26T21:49:39.990593+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d680efde-754e-4e8f-b4b3-04c16f29217d", "label": "d20", "detail": "d20 + 7 = 14 [rolls 7]", "result": 14, "roller": "Milo", "created_at": "2026-11-26T21:49:51.799893+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a86130e2-82b5-4ad1-a596-e61cefe28b7e", "label": "d20", "detail": "d20 + 7 = 23 [rolls 16]", "result": 23, "roller": "Milo", "created_at": "2026-11-26T21:50:30.607347+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a3f8e353-4269-4e17-906e-255d4873324a", "label": "d20", "detail": "d20 + 7 = 11 [rolls 4]", "result": 11, "roller": "Milo", "created_at": "2026-11-26T21:50:41.609889+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9bf93841-47dc-4f04-9cae-85ac9fda7688", "label": "d20", "detail": "d20 + 7 = 19 [rolls 12]", "result": 19, "roller": "Milo", "created_at": "2026-11-26T21:51:16.0095+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "17aecd24-25c9-4ec3-9bdb-b767156082ea", "label": "d20", "detail": "d20 + 7 = 24 [rolls 17]", "result": 24, "roller": "Milo", "created_at": "2026-11-26T21:51:21.679459+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2e705740-b134-42aa-9558-a07fcd8675fe", "label": "d20", "detail": "d20 + 4 = 11 [rolls 7]", "result": 11, "roller": "Milo", "created_at": "2026-11-26T22:22:39.344469+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "971dd5b0-a105-44c1-9cce-535c1a8d1ab8", "label": "d20", "detail": "d20 + 4 = 14 [rolls 10]", "result": 14, "roller": "Milo", "created_at": "2026-11-26T22:22:47.314256+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e03ba7b8-2612-4302-b2c3-656fcf619679", "label": "d20", "detail": "d20 + 4 = 7 [rolls 3]", "result": 7, "roller": "Milo", "created_at": "2026-11-26T22:22:54.978688+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8deafc49-2107-4f48-8fa1-5acd0e0290ed", "label": "d20", "detail": "d20 + 4 = 21 [rolls 17]", "result": 21, "roller": "Milo", "created_at": "2026-11-26T22:23:08.99641+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b8a863ff-52b9-4811-a6ec-a538d44b18df", "label": "d20", "detail": "d20 + 4 = 7 [rolls 3]", "result": 7, "roller": "Milo", "created_at": "2026-11-26T22:23:22.676306+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4fa29ee8-1056-41f8-9333-838d09eb2f6c", "label": "d20", "detail": "d20 + 4 = 20 [rolls 16]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T22:24:01.934238+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "72aa2760-667e-4777-b8ef-0fc0fefe348f", "label": "d20", "detail": "d20 + 4 = 18 [rolls 14]", "result": 18, "roller": "Milo", "created_at": "2026-11-26T22:24:24.84286+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8eb1f990-4d14-452a-a556-dde343cf627a", "label": "d20", "detail": "d20 + 4 = 22 [rolls 18]", "result": 22, "roller": "Milo", "created_at": "2026-11-26T22:25:18.477658+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "29e8cf19-ffe6-4fe0-b05d-a7743e2e9569", "label": "d20", "detail": "d20 + 4 = 21 [rolls 17]", "result": 21, "roller": "Milo", "created_at": "2026-11-26T22:25:31.534106+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e7567fa6-3272-430c-8696-4c91c6f14298", "label": "d20", "detail": "d20 + 4 = 23 [rolls 19]", "result": 23, "roller": "Milo", "created_at": "2026-11-26T22:25:38.056328+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6f676220-0838-470b-a2a7-ec2904f50add", "label": "d20", "detail": "d20 + 4 = 12 [rolls 8]", "result": 12, "roller": "Milo", "created_at": "2026-11-26T22:26:01.191649+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ee18f524-718b-4d70-9353-e72cb470b927", "label": "d20", "detail": "d20 + 4 = 8 [rolls 4]", "result": 8, "roller": "Milo", "created_at": "2026-11-26T22:26:24.351482+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9bc18ea6-dc7d-4cd2-882f-65322185196a", "label": "d20", "detail": "d20 + 4 = 20 [rolls 16]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T22:26:40.455916+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4420eb90-2bcc-4671-a923-0adb59bd2bae", "label": "d20", "detail": "d20 + 4 = 20 [rolls 16]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T22:27:08.304305+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a4cf5b23-0531-4899-95f2-875cd1a3c2d1", "label": "d20", "detail": "d20 + 4 = 6 [rolls 2]", "result": 6, "roller": "Milo", "created_at": "2026-11-26T22:27:12.379038+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "47fd2002-0911-4141-8dda-4c0ac56daa52", "label": "d20", "detail": "d20 + 4 = 24 [rolls 20]", "result": 24, "roller": "Milo", "created_at": "2026-11-26T22:33:59.140905+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8b53b851-dadf-4cde-a3bb-b3dd0e083002", "label": "d20", "detail": "d20 + 4 = 5 [rolls 1]", "result": 5, "roller": "Milo", "created_at": "2026-11-26T22:34:05.447389+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f7dc52eb-fefa-429c-96a2-57d93a18ba32", "label": "d20", "detail": "d20 + 4 = 12 [rolls 8]", "result": 12, "roller": "Milo", "created_at": "2026-11-26T22:34:09.986157+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ecaa1d18-1747-43ae-89ed-32fb34c59161", "label": "d20", "detail": "d20 + 4 = 17 [rolls 13]", "result": 17, "roller": "Milo", "created_at": "2026-11-26T22:34:25.892177+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0ccecd81-a587-4bad-a156-fd36d804a328", "label": "d20", "detail": "d20 + 4 = 23 [rolls 19]", "result": 23, "roller": "Milo", "created_at": "2026-11-26T22:35:10.683943+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8ba4be8b-039f-45df-9b76-b4cf694ead1f", "label": "d20", "detail": "d20 + 4 = 24 [rolls 20]", "result": 24, "roller": "Milo", "created_at": "2026-11-26T22:36:11.862207+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2be9ad4f-2671-41c9-befb-4ef7cf58215d", "label": "d20", "detail": "d20 + 4 = 22 [rolls 18]", "result": 22, "roller": "Milo", "created_at": "2026-11-26T22:36:24.659076+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "00078633-8fd0-4813-8135-15a83e5c5b4f", "label": "d20", "detail": "d20 + 4 = 16 [rolls 12]", "result": 16, "roller": "Milo", "created_at": "2026-11-26T22:37:01.552681+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "16d14c7a-925a-4a91-a45e-a3662d063d62", "label": "d20", "detail": "d20 + 4 = 22 [rolls 18]", "result": 22, "roller": "Milo", "created_at": "2026-11-26T22:37:15.216634+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5e19e41c-66f8-4c76-a986-c4f5907a8825", "label": "d20", "detail": "d20 + 4 = 21 [rolls 17]", "result": 21, "roller": "Milo", "created_at": "2026-11-26T22:37:19.243391+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "abd48aa3-9d20-4f7e-ac6d-7681eff92328", "label": "d20", "detail": "d20 + 4 = 6 [rolls 2]", "result": 6, "roller": "Milo", "created_at": "2026-11-26T22:37:36.765511+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "94985f0c-9c50-4ef6-9b04-5c69640fff3f", "label": "d20", "detail": "d20 + 4 = 12 [rolls 8]", "result": 12, "roller": "Milo", "created_at": "2026-11-26T22:37:44.454995+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b7a81f4a-19f4-4ef5-ada7-14833041a0d1", "label": "d20", "detail": "d20 + 4 = 23 [rolls 19]", "result": 23, "roller": "Milo", "created_at": "2026-11-26T22:37:47.783117+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "be69d8b9-fdf5-488a-b40d-46895b1c57de", "label": "d20", "detail": "d20 + 4 = 23 [rolls 19]", "result": 23, "roller": "Milo", "created_at": "2026-11-26T23:02:58.581695+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e79bf49e-f1c2-4d9d-96ca-628b47466a2f", "label": "d20", "detail": "d20 + 4 = 16 [rolls 12]", "result": 16, "roller": "Milo", "created_at": "2026-11-26T23:03:02.723296+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b6d1c31b-7db1-4fff-a50a-c705edab123c", "label": "d20", "detail": "d20 + 4 = 16 [rolls 12]", "result": 16, "roller": "Milo", "created_at": "2026-11-26T23:03:07.541054+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b81fd3f4-a39a-4811-bc04-57d1a6bacd05", "label": "d20", "detail": "d20 + 4 = 17 [rolls 13]", "result": 17, "roller": "Milo", "created_at": "2026-11-26T23:03:35.764187+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a02a4657-30ca-48cd-8ad5-4f6d038818de", "label": "d20", "detail": "d20 + 4 = 9 [rolls 5]", "result": 9, "roller": "Milo", "created_at": "2026-11-26T23:03:41.346379+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "eb5bc4ad-35d7-4ca8-83f2-b047c9b7c176", "label": "d20", "detail": "d20 + 4 = 20 [rolls 16]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T23:11:08.476468+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bdc1f357-94e4-4c18-8254-45dd9574c163", "label": "d20", "detail": "d20 + 4 = 23 [rolls 19]", "result": 23, "roller": "Milo", "created_at": "2026-11-26T23:12:06.917137+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ca9adc07-d648-448c-aa43-af0898b44414", "label": "d20", "detail": "d20 + 4 = 6 [rolls 2]", "result": 6, "roller": "Milo", "created_at": "2026-11-26T23:12:19.68327+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9593b51a-c045-4073-8d8a-27bff65fe9a5", "label": "d20", "detail": "d20 + 4 = 10 [rolls 6]", "result": 10, "roller": "Milo", "created_at": "2026-11-26T23:12:41.606749+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "556df014-ba3f-4623-a8b1-6d58f17db0b1", "label": "d20", "detail": "d20 + 4 = 6 [rolls 2]", "result": 6, "roller": "Milo", "created_at": "2026-11-26T23:12:45.631087+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "668342d1-58ea-4a73-98ca-4461dc20e8c8", "label": "d20", "detail": "d20 + 4 = 20 [rolls 16]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T23:12:51.48571+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "230cbfd0-23fc-4fcc-b464-5e3a7b4ee03f", "label": "d20", "detail": "d20 + 4 = 20 [rolls 16]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T23:15:30.328225+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4dbbb3f7-cc41-4ae7-bdab-9a6a7c210da7", "label": "d20", "detail": "d20 + 4 = 10 [rolls 6]", "result": 10, "roller": "Milo", "created_at": "2026-11-26T23:15:34.831173+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5b8c4226-e071-442c-a5bd-1bdd5056f7f8", "label": "d20", "detail": "d20 + 4 = 14 [rolls 10]", "result": 14, "roller": "Milo", "created_at": "2026-11-26T23:15:38.562911+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "65c45928-ba37-445a-9785-439d798497e6", "label": "d20", "detail": "d20 + 4 = 21 [rolls 17]", "result": 21, "roller": "Milo", "created_at": "2026-11-26T23:17:56.920835+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "36dac5e8-f892-42af-be3b-e3e2972db684", "label": "d20", "detail": "d20 + 4 = 20 [rolls 16]", "result": 20, "roller": "Milo", "created_at": "2026-11-26T23:18:19.140338+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "02919152-365a-4b24-9e4f-9172e849ef7f", "label": "d20", "detail": "d20 + 4 = 22 [rolls 18]", "result": 22, "roller": "Milo", "created_at": "2026-11-26T23:18:24.015842+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "438cea6d-9568-4e00-aea7-f3ed2e871f7a", "label": "d20", "detail": "d20 + 4 = 15 [rolls 11]", "result": 15, "roller": "Milo", "created_at": "2026-11-26T23:18:40.649961+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7f9c16fd-752b-414d-88dd-0d3b1c00626a", "label": "d20", "detail": "d20 + 4 = 14 [rolls 10]", "result": 14, "roller": "Milo", "created_at": "2026-11-26T23:18:47.815813+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4f1d64a9-a343-4892-8cba-8a9b8c8d6971", "label": "5d20", "detail": "5d20 + 4 = 61 [rolls 17, 10, 13, 14, 3]", "result": 61, "roller": "Milo", "created_at": "2026-11-26T23:18:56.954209+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5bd19cbb-2d35-418e-95a6-c105fc07ef38", "label": "5d20", "detail": "5d20 + 4 = 35 [rolls 6, 3, 15, 3, 4]", "result": 35, "roller": "Milo", "created_at": "2026-11-26T23:19:07.844427+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e5626a50-552c-4bfe-8f39-04ecc7352c5f", "label": "d20", "detail": "d20 + 4 = 13 [rolls 9]", "result": 13, "roller": "Milo", "created_at": "2026-11-26T23:19:17.936267+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "90eaff86-20c2-4f55-9167-621bfa3f952e", "label": "5d20", "detail": "5d20 + 4 = 71 [rolls 20, 6, 16, 16, 9]", "result": 71, "roller": "Milo", "created_at": "2026-11-26T23:19:23.689243+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1c494e9a-6a7f-436e-bf95-b8e269b2ec5a", "label": "5d20", "detail": "5d20 + 4 = 48 [rolls 3, 9, 17, 5, 10]", "result": 48, "roller": "Milo", "created_at": "2026-11-26T23:20:47.248893+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "de105375-ac39-4f4e-8abe-94165eb0e4a4", "label": "5d6", "detail": "5d6 + 4 = 18 [rolls 1, 4, 6, 1, 2]", "result": 18, "roller": "Milo", "created_at": "2026-11-26T23:20:53.083083+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a193887b-3674-49b5-a750-b87f7812bf43", "label": "5d6", "detail": "5d6 + 4 = 17 [rolls 4, 2, 3, 3, 1]", "result": 17, "roller": "Milo", "created_at": "2026-11-26T23:20:58.266481+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "12b92641-9e96-43eb-8fce-9ac3181affb7", "label": "5d6", "detail": "5d6 + 4 = 18 [rolls 2, 3, 2, 4, 3]", "result": 18, "roller": "Milo", "created_at": "2026-11-26T23:21:06.130962+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "29f62c0f-352d-44b9-bb75-fd8cb378b232", "label": "d20", "detail": "d20 + 4 = 23 [rolls 19]", "result": 23, "roller": "Milo", "created_at": "2026-11-26T23:21:16.988099+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e49b6cd2-07fd-4545-ac95-1be0936c4657", "label": "5d12", "detail": "5d12 + 4 = 40 [rolls 11, 3, 2, 12, 8]", "result": 40, "roller": "Milo", "created_at": "2026-11-26T23:22:03.700314+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "12218ee0-82f3-4b98-b64e-ef76e9162d55", "label": "5d12", "detail": "5d12 + 4 = 40 [rolls 12, 8, 3, 10, 3]", "result": 40, "roller": "Milo", "created_at": "2026-11-26T23:22:13.034713+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c2a1abb3-55bb-4355-93fc-9cd67b553888", "label": "5d12", "detail": "5d12 + 4 = 30 [rolls 5, 5, 8, 3, 5]", "result": 30, "roller": "Milo", "created_at": "2026-11-26T23:22:19.27953+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0e77b736-b44c-4a7b-9a90-49d443235d83", "label": "5d10", "detail": "5d10 + 4 = 25 [rolls 1, 1, 8, 1, 10]", "result": 25, "roller": "Milo", "created_at": "2026-11-26T23:22:28.123911+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0bb64831-59f5-43c3-8fff-2d90b5885e0d", "label": "5d10", "detail": "5d10 + 4 = 34 [rolls 10, 6, 8, 4, 2]", "result": 34, "roller": "Milo", "created_at": "2026-11-26T23:22:34.425629+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c47836fb-e30c-4364-8baf-3937abc8f99f", "label": "5d8", "detail": "5d8 + 4 = 29 [rolls 6, 2, 6, 8, 3]", "result": 29, "roller": "Milo", "created_at": "2026-11-26T23:22:50.388633+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "be73e698-57e4-41f3-a919-af632316f723", "label": "5d6", "detail": "5d6 + 4 = 13 [rolls 5, 1, 1, 1, 1]", "result": 13, "roller": "Milo", "created_at": "2026-11-26T23:22:55.755263+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bfd8bf03-0c63-4588-8eb8-1a9fc9c2e609", "label": "5d4", "detail": "5d4 + 4 = 14 [rolls 2, 1, 2, 2, 3]", "result": 14, "roller": "Milo", "created_at": "2026-11-26T23:22:58.313406+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fc802396-db0b-405e-b9c4-0a5fab566fb3", "label": "5d20", "detail": "5d20 + 4 = 70 [rolls 20, 8, 5, 17, 16]", "result": 70, "roller": "Milo", "created_at": "2026-11-26T23:26:51.478796+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0c7d5deb-166e-470e-81f3-0bb049338b5e", "label": "5d20", "detail": "5d20 + 4 = 59 [rolls 14, 9, 5, 11, 16]", "result": 59, "roller": "Milo", "created_at": "2026-11-26T23:26:57.094616+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f0fd76ca-02b4-4fdb-a5a6-ceb37665ac80", "label": "5d20", "detail": "5d20 + 4 = 52 [rolls 19, 3, 3, 3, 20]", "result": 52, "roller": "Milo", "created_at": "2026-11-26T23:27:49.832328+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "eb0ad7e6-6f5e-4cfe-aa05-5160e0b67c0f", "label": "5d20", "detail": "5d20 + 4 = 36 [rolls 2, 8, 5, 12, 5]", "result": 36, "roller": "Milo", "created_at": "2026-11-26T23:27:56.611871+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d9ada3b5-12a7-425c-8f19-75d7ff64cc66", "label": "5d20", "detail": "5d20 + 4 = 46 [rolls 3, 12, 10, 3, 14]", "result": 46, "roller": "Milo", "created_at": "2026-11-26T23:28:02.154553+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fc058ec1-23a4-420e-966c-c70c5898609b", "label": "5d20", "detail": "5d20 + 4 = 40 [rolls 1, 7, 8, 9, 11]", "result": 40, "roller": "Milo", "created_at": "2026-11-26T23:28:08.752873+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "450db7fd-19de-46ce-a2b3-d9cc564a144a", "label": "5d20", "detail": "5d20 + 4 = 70 [rolls 13, 15, 4, 16, 18]", "result": 70, "roller": "Milo", "created_at": "2026-11-26T23:28:14.190399+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "25249c74-55d3-4378-8b4a-df8e504710fb", "label": "5d20", "detail": "5d20 + 4 = 64 [rolls 9, 6, 10, 20, 15]", "result": 64, "roller": "Milo", "created_at": "2026-11-26T23:28:20.475036+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "43d788c1-3e70-4fe4-9eee-243734eca46e", "label": "d20", "detail": "d20 + 4 = 12 [rolls 8]", "result": 12, "roller": "Milo", "created_at": "2026-11-26T23:32:21.815777+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2d4926d1-0519-4260-af05-753a648afdd8", "label": "5d20", "detail": "5d20 + 4 = 63 [rolls 11, 8, 9, 15, 16]", "result": 63, "roller": "Milo", "created_at": "2026-11-26T23:32:30.109321+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f967ec15-9277-4eab-b712-6befc3518541", "label": "5d20", "detail": "5d20 + 4 = 53 [rolls 7, 16, 13, 5, 8]", "result": 53, "roller": "Milo", "created_at": "2026-11-26T23:32:36.088605+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7b51febc-f9e2-4421-b805-e2ae2a25118a", "label": "5d20", "detail": "5d20 + 4 = 68 [rolls 7, 12, 14, 12, 19]", "result": 68, "roller": "Milo", "created_at": "2026-11-26T23:33:08.115869+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6d0e095f-284c-42f5-b0f6-0a5f5dca1d27", "label": "d20", "detail": "d20 + 4 = 21 [rolls 17]", "result": 21, "roller": "Milo", "created_at": "2026-11-26T23:38:30.877301+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b28e82d0-0b0e-4553-9985-1fc88e29455e", "label": "5d20", "detail": "5d20 + 4 = 41 [rolls 18, 5, 9, 3, 2]", "result": 41, "roller": "Milo", "created_at": "2026-11-26T23:38:38.746658+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "14669ec6-520e-4d7b-9ce7-30d6b6b71964", "label": "5d20", "detail": "5d20 + 4 = 52 [rolls 4, 19, 12, 12, 1]", "result": 52, "roller": "Milo", "created_at": "2026-11-26T23:54:25.950624+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4ad874e7-0501-4002-8f8f-2d21c0bf8819", "label": "d20", "detail": "d20 + 4 = 17 [rolls 13]", "result": 17, "roller": "Milo", "created_at": "2026-11-26T23:54:37.55054+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0d99c8be-04b0-4ac8-9717-95a441b08164", "label": "d20", "detail": "d20 + 7 = 26 [rolls 19]", "result": 26, "roller": "Milo", "created_at": "2026-11-27T00:14:02.222012+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "73b042e2-ce8a-4a76-ab8a-1c0a90bfd2fb", "label": "d20", "detail": "d20 + 7 = 9 [rolls 2]", "result": 9, "roller": "Milo", "created_at": "2026-11-27T00:14:51.315735+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9b1f5b2b-9eb1-4f9c-93e3-8bb060eba42e", "label": "d20", "detail": "d20 + 7 = 25 [rolls 18]", "result": 25, "roller": "Milo", "created_at": "2026-11-27T00:15:00.064979+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d81103e2-e0e8-481a-bced-2741e1ddd7dc", "label": "d20", "detail": "d20 + 7 = 22 [rolls 15]", "result": 22, "roller": "Milo", "created_at": "2026-11-27T00:15:03.446785+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "52c0044f-62ee-4d15-9817-ab7d5cc47381", "label": "d20", "detail": "d20 + 7 = 11 [rolls 4]", "result": 11, "roller": "Milo", "created_at": "2026-11-27T00:15:08.849206+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d51afada-5298-4331-aafd-b4d06ed9495a", "label": "5d20", "detail": "5d20 + 7 = 64 [rolls 1, 9, 14, 20, 13]", "result": 64, "roller": "Milo", "created_at": "2026-11-27T00:15:17.490984+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f695e688-5861-436f-8c6f-305bbb37cf89", "label": "5d20", "detail": "5d20 + 7 = 56 [rolls 9, 17, 1, 20, 2]", "result": 56, "roller": "Milo", "created_at": "2026-11-27T00:15:41.333929+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "dd940604-3357-4fb8-b4bb-1ecb39775da3", "label": "2d20", "detail": "2d20 + 7 = 34 [rolls 8, 19]", "result": 34, "roller": "Milo", "created_at": "2026-11-27T00:15:48.680317+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a0a83826-bef9-4876-ae37-4653694fa4ae", "label": "2d20", "detail": "2d20 + 7 = 38 [rolls 18, 13]", "result": 38, "roller": "Milo", "created_at": "2026-11-27T00:17:12.715729+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7739c351-2fa5-448c-83ef-f71f8ac67af6", "label": "2d20", "detail": "2d20 + 7 = 33 [rolls 17, 9]", "result": 33, "roller": "Milo", "created_at": "2026-11-27T00:17:50.242078+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "eabb406d-3a8e-4b8e-b9df-0b628e1b35ed", "label": "2d6", "detail": "2d6 + 7 = 17 [rolls 4, 6]", "result": 17, "roller": "Milo", "created_at": "2026-11-27T00:17:54.595698+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "859f367d-7dc2-419f-95f1-7b66a1c80fdd", "label": "2d6", "detail": "2d6 + 7 = 11 [rolls 3, 1]", "result": 11, "roller": "Milo", "created_at": "2026-11-27T00:18:00.100235+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fc345b99-2cbc-4627-a3fd-1b4b25765201", "label": "2d6", "detail": "2d6 + 7 = 14 [rolls 3, 4]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T00:18:06.27495+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "18f5c1e6-44d4-4c51-b2a2-934166d1d55c", "label": "2d6", "detail": "2d6 + 7 = 16 [rolls 3, 6]", "result": 16, "roller": "Milo", "created_at": "2026-11-27T00:18:11.427914+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "77f50e57-6580-40e2-8efa-85e538dcd246", "label": "2d6", "detail": "2d6 + 7 = 14 [rolls 5, 2]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T00:18:18.60755+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2c969a14-d01e-4f8b-b6e2-0438e7593110", "label": "2d6", "detail": "2d6 + 7 = 12 [rolls 4, 1]", "result": 12, "roller": "Milo", "created_at": "2026-11-27T00:18:22.923728+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fee1bccd-09df-4ce8-8b01-166ac88ba166", "label": "d20", "detail": "d20 + 7 = 8 [rolls 1]", "result": 8, "roller": "Milo", "created_at": "2026-11-27T00:20:17.516038+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6944633d-f47f-428d-9af1-a91df8595b51", "label": "d20", "detail": "d20 + 7 = 15 [rolls 8]", "result": 15, "roller": "Milo", "created_at": "2026-11-27T00:20:23.050278+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "73b4a371-df9c-4653-9660-33c9b112ee78", "label": "d20", "detail": "d20 + 7 = 19 [rolls 12]", "result": 19, "roller": "Milo", "created_at": "2026-11-27T00:20:38.832808+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "aefcf0cd-9a79-4987-925b-7a7862228283", "label": "d20", "detail": "d20 + 7 = 10 [rolls 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-27T00:20:56.471668+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3094403c-541a-4748-b041-19ec7dcea8a6", "label": "d20", "detail": "d20 + 7 = 20 [rolls 13]", "result": 20, "roller": "Milo", "created_at": "2026-11-27T00:20:59.25002+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3fba4a1f-afa8-46d3-bb94-19c682931199", "label": "d20", "detail": "d20 + 7 = 16 [rolls 9]", "result": 16, "roller": "Milo", "created_at": "2026-11-27T00:21:19.567054+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c7356d94-01b1-4d38-8232-58863c76fb36", "label": "d20", "detail": "d20 + 7 = 15 [rolls 8]", "result": 15, "roller": "Milo", "created_at": "2026-11-27T00:21:31.987395+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4970e6f3-abe5-4333-8af4-188bf2ea5afa", "label": "d20", "detail": "d20 + 7 = 22 [rolls 15]", "result": 22, "roller": "Milo", "created_at": "2026-11-27T00:21:43.168225+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fbd48916-35a6-4e3b-b0d7-01d69f526a6c", "label": "d20", "detail": "d20 + 7 = 22 [rolls 15]", "result": 22, "roller": "Milo", "created_at": "2026-11-27T00:21:49.836099+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7fb11695-8643-476c-8a25-21964edcc58c", "label": "d20", "detail": "d20 + 7 = 26 [rolls 19]", "result": 26, "roller": "Milo", "created_at": "2026-11-27T00:21:54.56554+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f842a51b-59b9-488b-b76a-6948679ed95c", "label": "d20", "detail": "d20 + 7 = 19 [rolls 12]", "result": 19, "roller": "Milo", "created_at": "2026-11-27T00:24:25.756461+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "738cb1c8-3b53-4fd0-bdae-cc4a60d7d85d", "label": "d20", "detail": "d20 + 4 = 18 [rolls 14]", "result": 18, "roller": "Milo", "created_at": "2026-11-27T00:24:37.710827+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "861314ed-a933-4790-9905-70b2acedb657", "label": "d20", "detail": "d20 + 4 = 9 [rolls 5]", "result": 9, "roller": "Milo", "created_at": "2026-11-27T00:25:03.56908+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "23ec9f4f-bcb8-4f35-b333-fa3f20555d7b", "label": "d20", "detail": "d20 + 7 = 16 [rolls 9]", "result": 16, "roller": "Milo", "created_at": "2026-11-27T00:25:22.121629+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a98b676a-97e4-4572-b51e-cf421e10ef96", "label": "d20", "detail": "d20 + 7 = 14 [rolls 7]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T00:26:09.654657+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8826b4d9-c43c-464d-af88-98f147d4cf06", "label": "d20", "detail": "d20 + 7 = 23 [rolls 16]", "result": 23, "roller": "Milo", "created_at": "2026-11-27T00:27:11.496218+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "493fd8dd-bdc0-42e4-a6f5-b904516bd89b", "label": "d20", "detail": "d20 + 7 = 10 [rolls 3]", "result": 10, "roller": "Milo", "created_at": "2026-11-27T00:28:08.712041+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4f849e71-3f78-4dbc-b936-c7391c3a01fc", "label": "d20", "detail": "d20 + 7 = 27 [rolls 20]", "result": 27, "roller": "Milo", "created_at": "2026-11-27T00:29:36.497169+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "262cc558-e7c1-4777-9eb7-4c70f8da159f", "label": "d20", "detail": "d20 + 7 = 27 [rolls 20]", "result": 27, "roller": "Milo", "created_at": "2026-11-27T00:30:00.551298+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5a502cf6-4f0a-49c7-be07-d759ed03a9cd", "label": "d20", "detail": "d20 + 4 = 23 [rolls 19]", "result": 23, "roller": "Milo", "created_at": "2026-11-27T00:30:24.704253+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "988e1fbd-d214-48d5-ac9d-f268d55a15d1", "label": "d20", "detail": "d20 + 7 = 12 [rolls 5]", "result": 12, "roller": "Milo", "created_at": "2026-11-27T00:30:56.314693+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8fa46fbf-cf19-4edb-88e0-17997d28aa49", "label": "5d20", "detail": "5d20 + 0 = 56 [rolls 16, 18, 7, 13, 2]", "result": 56, "roller": "Milo", "created_at": "2026-11-27T00:39:58.436918+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "90b7489b-8ba0-40b0-a58e-545ac3fe3f89", "label": "d20", "detail": "d20 + 7 = 25 [rolls 18]", "result": 25, "roller": "Milo", "created_at": "2026-11-27T00:27:17.011781+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "34a0ffa4-5f48-4559-960f-41b9125c0d1f", "label": "d20", "detail": "d20 + 7 = 11 [rolls 4]", "result": 11, "roller": "Milo", "created_at": "2026-11-27T00:27:29.016067+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5cd56c3b-173c-4e11-85cd-c47b57fec1da", "label": "d20", "detail": "d20 + 4 = 18 [rolls 14]", "result": 18, "roller": "Milo", "created_at": "2026-11-27T00:30:40.592305+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "172db0af-4b65-4220-86d2-0aaec69c4ac1", "label": "d20", "detail": "d20 + 0 = 4 [rolls 4]", "result": 4, "roller": "Milo", "created_at": "2026-11-27T00:39:06.74935+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "878c934e-c563-4a11-a2a1-d6f9364889d3", "label": "5d20", "detail": "5d20 + 0 = 46 [rolls 4, 8, 12, 5, 17]", "result": 46, "roller": "Milo", "created_at": "2026-11-27T00:39:15.881928+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4ba87014-701c-4865-af53-fea992d97cfe", "label": "d20", "detail": "d20 + 4 = 12 [rolls 8]", "result": 12, "roller": "Milo", "created_at": "2026-11-27T00:42:08.0953+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0d2e8a75-1658-4c00-bae0-7587d032dfe8", "label": "d20", "detail": "d20 + 7 = 15 [rolls 8]", "result": 15, "roller": "Milo", "created_at": "2026-11-27T00:27:21.323871+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b70617a4-fc87-4b46-b0e2-9d396c623f64", "label": "d20", "detail": "d20 + 7 = 15 [rolls 8]", "result": 15, "roller": "Milo", "created_at": "2026-11-27T00:29:00.115382+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fe467d26-30cb-4eec-8850-faaad759de4c", "label": "d20", "detail": "d20 + 7 = 19 [rolls 12]", "result": 19, "roller": "Milo", "created_at": "2026-11-27T00:29:43.213818+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cc8dfa82-0e98-4870-9ef2-9dd57271d397", "label": "d20", "detail": "d20 + 4 = 6 [rolls 2]", "result": 6, "roller": "Milo", "created_at": "2026-11-27T00:30:14.336409+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2339e1e3-ffcc-491b-b903-4eba10da80bd", "label": "d20", "detail": "d20 + 4 = 19 [rolls 15]", "result": 19, "roller": "Milo", "created_at": "2026-11-27T00:30:18.934849+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "140ca403-3aab-47e5-bf65-30bbbce97c13", "label": "d20", "detail": "d20 + 4 = 8 [rolls 4]", "result": 8, "roller": "Milo", "created_at": "2026-11-27T00:30:47.400302+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fa6ba91d-3224-47de-8e0d-e6cfcdb8f23b", "label": "d20", "detail": "d20 + 0 = 19 [rolls 19]", "result": 19, "roller": "Milo", "created_at": "2026-11-27T00:32:42.687005+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fb3f20c0-2a32-45d9-a910-ad6dad8babdf", "label": "d20", "detail": "d20 + 0 = 8 [rolls 8]", "result": 8, "roller": "Milo", "created_at": "2026-11-27T00:32:53.087812+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "bc8a3a33-ad50-40a8-8d05-e36e2e71717c", "label": "d20", "detail": "d20 + 0 = 3 [rolls 3]", "result": 3, "roller": "Milo", "created_at": "2026-11-27T00:32:58.850142+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c514dec0-84d9-4b5e-b8e3-d42a1cd7c88f", "label": "d20", "detail": "d20 + 0 = 20 [rolls 20]", "result": 20, "roller": "Milo", "created_at": "2026-11-27T00:33:03.182728+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "836a37de-7104-4af3-81d5-733cdb232b67", "label": "d20", "detail": "d20 + 0 = 2 [rolls 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-27T00:33:09.046644+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e4431be1-5cb8-469d-9aa6-548bc1738d47", "label": "d20", "detail": "d20 + 0 = 14 [rolls 14]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T00:38:57.480105+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5efe5740-bf73-4a5d-a73e-5b61f97ac4ef", "label": "d20", "detail": "d20 + 0 = 4 [rolls 4]", "result": 4, "roller": "Milo", "created_at": "2026-11-27T00:39:02.73675+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "83ae4390-6eba-4b5d-9142-611d161eb165", "label": "5d20", "detail": "5d20 + 0 = 60 [rolls 4, 19, 16, 20, 1]", "result": 60, "roller": "Milo", "created_at": "2026-11-27T00:39:21.368824+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2841da3b-2258-47b3-9f42-6254128ea390", "label": "5d20", "detail": "5d20 + 0 = 52 [rolls 18, 19, 6, 8, 1]", "result": 52, "roller": "Milo", "created_at": "2026-11-27T00:39:28.195971+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d70a3e69-0319-4bca-ad44-80ee6e5afad0", "label": "5d20", "detail": "5d20 + 0 = 44 [rolls 15, 10, 10, 5, 4]", "result": 44, "roller": "Milo", "created_at": "2026-11-27T00:40:41.910887+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7c22e8ff-8e29-4696-b605-dd1e8b8556e9", "label": "5d20", "detail": "5d20 + 0 = 69 [rolls 19, 20, 15, 12, 3]", "result": 69, "roller": "Milo", "created_at": "2026-11-27T00:40:47.382996+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7d3cca3f-07cb-4972-a448-5109a1fd4d21", "label": "5d20", "detail": "5d20 + 0 = 65 [rolls 10, 9, 14, 12, 20]", "result": 65, "roller": "Milo", "created_at": "2026-11-27T00:41:06.796428+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4647a169-f9a6-49ce-8ae8-60cc45bc7fea", "label": "d20", "detail": "d20 + 4 = 14 [rolls 10]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T00:42:26.041728+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "780ea7f6-cd8b-417c-8534-d68f403f8769", "label": "5d20", "detail": "5d20 + 0 = 50 [rolls 3, 19, 3, 7, 18]", "result": 50, "roller": "Milo", "created_at": "2026-11-27T00:49:42.627185+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "a0a2f560-7b1c-475b-8ca9-3f472082e823", "label": "d20", "detail": "d20 + 0 = 10 [rolls 10]", "result": 10, "roller": "Milo", "created_at": "2026-11-27T00:49:51.7909+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "81cafd52-b53b-44cd-9b6b-6f03b66b30a7", "label": "d20", "detail": "d20 + 0 = 2 [rolls 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-27T00:50:06.341764+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1da62ba5-27e5-4359-ade1-c71010a8b0b9", "label": "d20", "detail": "d20 + 0 = 8 [rolls 8]", "result": 8, "roller": "Milo", "created_at": "2026-11-27T00:50:12.919964+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ca8aa25f-7ea7-4ce9-b4cc-bbca2a66b603", "label": "d20", "detail": "d20 + 0 = 20 [rolls 20]", "result": 20, "roller": "Milo", "created_at": "2026-11-27T00:50:34.399403+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "0d82a0b0-b13a-42cd-9104-1aca1a53fcd8", "label": "d20", "detail": "d20 + 0 = 11 [rolls 11]", "result": 11, "roller": "Milo", "created_at": "2026-11-27T00:50:39.27896+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "fdfe19b0-68ba-4789-90df-9a24fe94bb22", "label": "d20", "detail": "d20 + 0 = 18 [rolls 18]", "result": 18, "roller": "Milo", "created_at": "2026-11-27T00:50:52.890299+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3aba0d03-7e2f-43bf-8289-a3f9441e4877", "label": "d20", "detail": "d20 + 0 = 5 [rolls 5]", "result": 5, "roller": "Milo", "created_at": "2026-11-27T00:50:58.058756+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "805b57a5-770e-4cf0-885d-cb869a105c43", "label": "d20", "detail": "d20 + 0 = 8 [rolls 8]", "result": 8, "roller": "Milo", "created_at": "2026-11-27T00:51:12.699929+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "697ba424-e1f6-4ac3-bc1a-41f84cdd85e1", "label": "d20", "detail": "d20 + 0 = 1 [rolls 1]", "result": 1, "roller": "Milo", "created_at": "2026-11-27T00:51:18.548228+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e6b99595-bfee-4bb3-8616-a1c07ad2bbb8", "label": "d20", "detail": "d20 + 0 = 12 [rolls 12]", "result": 12, "roller": "Milo", "created_at": "2026-11-27T00:54:03.646428+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "811a3437-fb51-493f-951c-342a95389d39", "label": "d20", "detail": "d20 + 0 = 17 [rolls 17]", "result": 17, "roller": "Milo", "created_at": "2026-11-27T00:58:07.506902+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "5b1b2468-465d-49ba-ba60-d3467cf2b254", "label": "d20", "detail": "d20 + 0 = 14 [rolls 14]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T00:58:29.574272+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b08c0eae-6982-4193-a38d-e4383f4273bf", "label": "d20", "detail": "d20 + 0 = 9 [rolls 9]", "result": 9, "roller": "Milo", "created_at": "2026-11-27T00:59:08.912669+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "643ba317-24c8-4f78-a6ac-4e7b2709b98f", "label": "d20", "detail": "d20 + 4 = 14 [rolls 10]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T00:59:25.153002+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "de10de83-63fb-4a56-988b-909a6f1fcda1", "label": "d20", "detail": "d20 + 4 = 9 [rolls 5]", "result": 9, "roller": "Milo", "created_at": "2026-11-27T00:59:29.979627+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "da75773c-e76d-4f97-8173-23fc6b727e51", "label": "d20", "detail": "d20 + 4 = 8 [rolls 4]", "result": 8, "roller": "Milo", "created_at": "2026-11-27T00:59:44.193916+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d42ba47a-b271-497f-aa14-3c1b0c5bb5f5", "label": "d20", "detail": "d20 + 4 = 19 [rolls 15]", "result": 19, "roller": "Milo", "created_at": "2026-11-27T00:59:49.383755+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "97e42575-5440-4972-b4b5-df092ef971af", "label": "d20", "detail": "d20 + 4 = 16 [rolls 12]", "result": 16, "roller": "Milo", "created_at": "2026-11-27T00:59:54.804956+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "15593ae8-c97c-4e2c-add2-0fc995009da5", "label": "d20", "detail": "d20 + 4 = 22 [rolls 18]", "result": 22, "roller": "Milo", "created_at": "2026-11-27T00:59:59.423959+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "80d51cac-606e-473d-903e-6ee233adfde3", "label": "d20", "detail": "d20 + 0 = 20 [rolls 20]", "result": 20, "roller": "Milo", "created_at": "2026-11-27T01:05:39.27493+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8beb1046-e739-47ad-be67-40875c7478ba", "label": "d20", "detail": "d20 + 0 = 16 [rolls 16]", "result": 16, "roller": "Milo", "created_at": "2026-11-27T01:07:04.25831+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ed519311-469d-437d-8398-e445c3ee5f6b", "label": "d20", "detail": "d20 + 0 = 7 [rolls 7]", "result": 7, "roller": "Milo", "created_at": "2026-11-27T01:07:38.099833+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4a9b1a66-bfee-418c-a2cb-4c53dc87f4fb", "label": "d20", "detail": "d20 + 0 = 5 [rolls 5]", "result": 5, "roller": "Milo", "created_at": "2026-11-27T01:07:42.881521+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "089f67b5-0102-4038-bba9-5586eb781983", "label": "d20", "detail": "d20 + 0 = 14 [rolls 14]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T01:07:55.971107+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3f47efe1-87ac-4bfa-babc-3d538e6eadf4", "label": "d20", "detail": "d20 + 0 = 9 [rolls 9]", "result": 9, "roller": "Milo", "created_at": "2026-11-27T01:08:15.531976+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "96643ff1-7f61-4856-b9c5-8278ef894435", "label": "d20", "detail": "d20 + 0 = 2 [rolls 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-27T01:08:20.957854+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "8836fa74-eb3a-49d5-b525-acd9f5352a31", "label": "d20", "detail": "d20 + 0 = 15 [rolls 15]", "result": 15, "roller": "Milo", "created_at": "2026-11-27T01:08:35.495564+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2e04e630-5034-4349-8e5f-9d893dd84d8d", "label": "d20", "detail": "d20 + 0 = 7 [rolls 7]", "result": 7, "roller": "Milo", "created_at": "2026-11-27T01:08:50.031686+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b9ab4cae-b757-463e-88bd-9faebfee8b54", "label": "d20", "detail": "d20 + 0 = 13 [rolls 13]", "result": 13, "roller": "Milo", "created_at": "2026-11-27T01:10:15.964174+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "38941538-a0a2-4535-8a08-57d884c0906d", "label": "d20", "detail": "d20 + 0 = 11 [rolls 11]", "result": 11, "roller": "Milo", "created_at": "2026-11-27T01:10:32.104221+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7ed799e0-8c37-4cec-ab26-367cdc5c6d2b", "label": "d20", "detail": "d20 + 0 = 8 [rolls 8]", "result": 8, "roller": "Milo", "created_at": "2026-11-27T01:10:37.793564+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "4d4f47af-4e7c-4d24-a092-32a828c9675e", "label": "d20", "detail": "d20 + 0 = 14 [rolls 14]", "result": 14, "roller": "Milo", "created_at": "2026-11-27T01:10:43.645742+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "7e898c33-94b5-4399-9f86-6df075223478", "label": "d20", "detail": "d20 + 0 = 3 [rolls 3]", "result": 3, "roller": "Milo", "created_at": "2026-11-27T01:10:56.112805+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "051aa5e3-db9b-4318-b20e-c4ff24f88dcf", "label": "d20", "detail": "d20 + 0 = 2 [rolls 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-27T01:11:02.562543+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "6d52f979-a68f-4049-9952-612c439a2434", "label": "d20", "detail": "d20 + 0 = 20 [rolls 20]", "result": 20, "roller": "Milo", "created_at": "2026-11-27T01:11:07.90334+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1b3b0eac-eb92-4ba2-94b0-a6f2aa8f0843", "label": "d20", "detail": "d20 + 0 = 19 [rolls 19]", "result": 19, "roller": "Milo", "created_at": "2026-11-27T01:11:50.210691+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cd16fed1-ed44-4caf-a487-ca6915980992", "label": "d20", "detail": "d20 + 0 = 20 [rolls 20]", "result": 20, "roller": "Milo", "created_at": "2026-11-27T01:12:20.95976+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "f18f74a2-1c2a-4209-8138-254a8e2f273a", "label": "5d20", "detail": "5d20 + 0 = 36 [rolls 2, 6, 11, 13, 4]", "result": 36, "roller": "Milo", "created_at": "2026-11-27T01:13:22.167894+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "35091d4e-27fd-451a-bbb0-51452bf34d35", "label": "5d20", "detail": "5d20 + 0 = 78 [rolls 17, 10, 20, 20, 11]", "result": 78, "roller": "Milo", "created_at": "2026-11-27T01:13:33.438936+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "95ec9d5f-c08c-493d-bef6-ea8264bb9fff", "label": "d20", "detail": "d20 + 0 = 2 [rolls 2]", "result": 2, "roller": "Milo", "created_at": "2026-11-27T01:14:26.17507+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b123b507-d363-4b4f-a40b-a55bcbf8d668", "label": "d20", "detail": "d20 + 0 = 3 [rolls 3]", "result": 3, "roller": "Milo", "created_at": "2026-11-27T01:14:32.781923+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "87483786-8d5f-4202-a298-656c951909be", "label": "d20", "detail": "d20 + 0 = 1 [rolls 1]", "result": 1, "roller": "Milo", "created_at": "2026-11-27T01:14:39.37949+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e8d8c252-6708-447a-8301-f809200531a8", "label": "d20", "detail": "d20 + 0 = 18 [rolls 18]", "result": 18, "roller": "Milo", "created_at": "2026-11-27T01:14:43.807259+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "3cc37834-04d3-4c84-8593-9a7d8cb08aba", "label": "d20", "detail": "d20 + 0 = 3 [rolls 3]", "result": 3, "roller": "Milo", "created_at": "2026-11-27T01:14:52.022005+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b3fa2308-c144-4e47-bbe1-f05a96824363", "label": "d20", "detail": "d20 + 0 = 16 [rolls 16]", "result": 16, "roller": "Milo", "created_at": "2026-11-27T01:20:04.129479+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "24031b58-24b2-4d4f-a762-c68278e1d41d", "label": "d20", "detail": "d20 + 0 = 5 [rolls 5]", "result": 5, "roller": "Milo", "created_at": "2026-11-27T01:21:35.208465+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "cc40864d-a7f0-4fa8-9c32-0f8f28c873ad", "label": "d20", "detail": "d20 + 0 = 6 [rolls 6]", "result": 6, "roller": "Milo", "created_at": "2026-11-27T01:21:41.584685+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "af8cbba8-3ee2-463e-ba69-5b16df7fa178", "label": "d20", "detail": "d20 + 0 = 7 [rolls 7]", "result": 7, "roller": "Milo", "created_at": "2026-11-27T01:37:30.606704+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "2e991b2d-cd31-46b5-869f-950a28d008eb", "label": "d20", "detail": "d20 + 0 = 5 [rolls 5]", "result": 5, "roller": "Milo", "created_at": "2026-11-27T01:37:59.292104+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "1e601594-760f-4cfa-ac9d-f15ca89ee5ff", "label": "d20", "detail": "d20 + 0 = 1 [rolls 1]", "result": 1, "roller": "Milo", "created_at": "2026-11-27T01:38:07.447384+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d784cb41-71cb-4fcb-ac83-811179e22623", "label": "d20", "detail": "d20 + 0 = 8 [rolls 8]", "result": 8, "roller": "Milo", "created_at": "2026-11-27T01:38:22.701812+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "e98126a5-c984-44a9-a408-d7746d3f1132", "label": "d20", "detail": "d20 + 4 = 15 [rolls 11]", "result": 15, "roller": "Milo", "created_at": "2026-11-27T04:19:22.887652+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ee49cb01-3cc3-4def-b997-3ddd0c2df1a5", "label": "d20", "detail": "d20 + 0 = 15 [rolls 15]", "result": 15, "roller": "Milo", "created_at": "2026-11-29T04:47:57.903962+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "ad98b53c-2435-4c2a-8b06-755d60775d54", "label": "d20", "detail": "d20 + 0 = 19 [rolls 19]", "result": 19, "roller": "Milo", "created_at": "2026-11-29T23:28:28.890921+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "d9eafb8d-5a45-44fa-8f2f-6c4bce791456", "label": "5d20", "detail": "5d20 + 0 = 39 [rolls 5, 5, 13, 12, 4]", "result": 39, "roller": "Milo", "created_at": "2026-11-29T23:28:35.762944+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "31f37647-2efc-43f3-9029-c63c36d98824", "label": "d20", "detail": "d20 + 0 = 6 [rolls 6]", "result": 6, "roller": "Cassian", "created_at": "2026-12-01T21:48:47.660578+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"id": "5934cddc-2a80-41b9-a670-b20d96496eb3", "label": "2d6", "detail": "2d6 + 0 = 9 [rolls 4, 5]", "result": 9, "roller": "Cassian", "created_at": "2026-12-01T21:49:08.304382+00:00", "campaign_id": "a3b87b1a-2bcb-4918-9819-10a57d2eb57b"}, {"id": "d24a0d23-3d51-4e22-8dab-5e74e930d21f", "label": "d20", "detail": "d20 + 0 = 11 [rolls 11]", "result": 11, "roller": "Milo", "created_at": "2026-12-02T02:06:57.025692+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "9bffee78-d7dd-4de6-9bf0-4af0a50a64b5", "label": "d20", "detail": "d20 + 0 = 12 [rolls 12]", "result": 12, "roller": "Milo", "created_at": "2026-12-02T03:53:55.409571+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "c170efdf-e5dd-4881-a0cd-8d9ae6d8f6e8", "label": "d20", "detail": "d20 + 4 = 6 [rolls 2]", "result": 6, "roller": "Milo", "created_at": "2026-12-02T23:42:20.154966+00:00", "campaign_id": "a752cf4c-cbac-4ae2-bdb2-eba9e86cbb3d"}, {"id": "b1436a9d-e6a9-423f-b438-4056a66279b9", "label": "d20", "detail": "d20 + 0 = 8 [rolls 8]", "result": 8, "roller": "Milo", "created_at": "2026-12-06T05:05:10.593003+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "8af09e85-67b7-4f81-be69-7773a196811e", "label": "d20", "detail": "d20 + 5 = 22 [rolls 17]", "result": 22, "roller": "Sylvie", "created_at": "2026-12-07T04:35:18.504743+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "ac403b3c-9506-4e11-b59b-9a2fc51cc516", "label": "d20", "detail": "d20 + 5 = 17 [rolls 12]", "result": 17, "roller": "Sylvie", "created_at": "2026-12-07T04:54:13.230102+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "9de92f0f-fa77-423c-b6a9-493dac4d4fa3", "label": "d20", "detail": "d20 + 4 = 15 [rolls 11]", "result": 15, "roller": "Milo", "created_at": "2026-12-07T05:10:04.742415+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "fbc5173b-6cd3-46b2-8074-c8ab5ddf472b", "label": "d20", "detail": "d20 + 5 = 20 [rolls 15]", "result": 20, "roller": "Milo", "created_at": "2026-12-07T05:10:26.217722+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "0c0fd4e9-aa01-4ce4-b3c1-3cc7b5184af4", "label": "d20", "detail": "d20 + 5 = 20 [rolls 15]", "result": 20, "roller": "Sylvie", "created_at": "2026-12-07T05:55:17.344316+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}, {"id": "922df42a-33a8-4f69-99b9-f869e2f209b0", "label": "d20", "detail": "d20 + 3 = 10 [rolls 7]", "result": 10, "roller": "Sylvie", "created_at": "2026-12-07T05:55:43.25759+00:00", "campaign_id": "be05183e-0f9f-483c-b600-411b64b7b5ae"}]$clonejson$::jsonb);
insert into public."site_settings" select * from jsonb_populate_recordset(null::public."site_settings", $clonejson$[{"key": "ai_chat_end", "value": "23:30", "updated_at": "2026-12-03T20:47:28.48585+00:00"}, {"key": "ai_chat_start", "value": "09:00", "updated_at": "2026-12-03T20:48:14.577177+00:00"}]$clonejson$::jsonb);
insert into public."starter_ratings" select * from jsonb_populate_recordset(null::public."starter_ratings", $clonejson$[{"rating": 4, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "created_at": "2026-12-03T05:30:13.2768+00:00", "starter_id": "frozen-sick", "updated_at": "2026-12-03T05:30:18.657223+00:00"}]$clonejson$::jsonb);
insert into public."starters" select * from jsonb_populate_recordset(null::public."starters", $clonejson$[{"id": "frozen-sick", "title": "Frozen Sick", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "potent-brew", "title": "A Most Potent Brew", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "icespire-peak", "title": "Dragon of Icespire Peak", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "lost-mine-phandelver", "title": "Lost Mine of Phandelver", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "dragons-stormwreck-isle", "title": "Intro to Stormwreck Isle", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "delian-tomb", "title": "The Delian Tomb", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "peril-pinebrook", "title": "Peril in Pinebrook", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "moon-graymoor", "title": "Moon over Graymoor", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "borderlands-dagger-danger", "title": "Borderlands Quest: Dagger Danger", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "wolves-welton", "title": "The Wolves of Welton", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "death-house", "title": "Death House", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "wild-sheep-chase", "title": "A Wild Sheep Chase", "created_at": "2026-12-02T04:55:45.16762+00:00"}, {"id": "prisoner-13", "title": "Prisoner 13", "created_at": "2026-12-02T04:55:45.16762+00:00"}]$clonejson$::jsonb);
insert into public."stories" select * from jsonb_populate_recordset(null::public."stories", $clonejson$[{"id": "8d5b3763-f282-403e-a37b-26d2621e7518", "hook": "The royal council issues an emergency proclamation offering a substantial bounty to anyone who can stop the rampaging automaton threatening the realm's trade roads.", "tone": "Heroic, urgent, and mysterious.", "blurb": "A massive defense automaton built to protect the kingdom has turned rogue and violent, and now smaller dangerous duplicates are appearing across the countryside.", "title": "The Corrupted Automaton", "climax": "A final confrontation in the subterranean core chamber where the party must disable the corrupted master engine while fighting Malakor and his remaining guards.", "fields": {"npcs": [{"name": "Master Vane", "role": "Artificer and Creator", "knows": "The exact structural weaknesses of the primary automaton.", "wants": "To prove his innocence and safely shut down his creation.", "hidden": false, "portrait": "", "description": "An anxious, well-meaning inventor desperate to clear his name and undo his mistake."}, {"name": "Guard Captain Alis", "role": "Law Enforcement", "knows": "The patrol routes where the lesser copies have been spotted.", "wants": "To quickly eliminate the mechanical threat by any means necessary.", "hidden": false, "portrait": "", "description": "A stern captain focused on protecting citizens above all else."}], "quests": [{"goal": "Recover the stolen core stabilizer from Malakor's lair.", "giver": "Master Vane", "hidden": false, "reward": "Access to masterwork crafting resources.", "completion": "Return the stabilizer to Vane so he can initiate the shutdown sequence."}], "endings": [{"kind": "", "text": "The party successfully disrupts Malakor's ritual, deactivates the master engine, and saves the kingdom from the mechanical menace."}, {"kind": "", "text": "Malakor completes his army and seizes control of the kingdom, forcing the survivors into hiding."}], "secrets": [{"text": "The runes burned into the scorched metal match the personal seal of the wizard Malakor.", "found": "Inspecting the debris inside the shattered workshop with a successful Intelligence (Investigation) check.", "conclusion": "Master Vane is innocent; Malakor is the true mastermind."}], "locations": [{"name": "The Shattered Workshop", "hidden": false, "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "trigger": "Entering the main laboratory doors.", "readaloud": "Smoldering debris and scattered brass gears litter the stone floor of the ruined workshop, bearing deep scorch marks from arcane energy.", "description": "The smoke-filled ruins of Master Vane's primary laboratory where the defense automaton was originally forged.", "map_section": ""}, {"name": "Malakor's Secret Lair", "hidden": false, "map_id": "", "trigger": "Breaching the hidden stone wall in the abandoned mine.", "readaloud": "The cave echoes with the rhythmic clanking of hammers and the hum of dark magic emanating from a glowing purple central pillar.", "description": "A subterranean cavern outfitted with dark arcane machinery and assembly tables for the lesser automatons.", "map_section": ""}], "world_map": "valenor", "encounters": [{"cr": "5", "type": "combat", "image": "", "terrain": "A narrow forest path bordered by dense trees.", "creatures": "Animated Armor", "objective": "Destroy or disable the rogue scout automatons."}, {"cr": "3", "type": "social", "image": "", "terrain": "A fortified garrison checkpoint.", "creatures": "Veteran", "objective": "Persuade Captain Alis to delay a destructive military strike on the workshop."}], "cover_image": "b9544048-5add-48bf-b465-24cd339c5bb0/cover/fc75479e-5e7c-4f26-9e2f-d159f7b72c83.webp"}, "length": "", "shared": false, "stakes": "If the automatons are not stopped, the kingdom will fall under the tyrannical rule of Malakor and his mechanical horde.", "status": "draft", "premise": "While a benevolent artificer attempts to construct a kingdom defense automaton, a malicious wizard corrupts the machine with a dark spell, causing it to rampage across the realm and spawn dangerous lesser copies.", "rewards": "Standard 5e monetary treasure, the gratitude of the royal council, and masterwork artisan tools.", "setting": "A high fantasy kingdom featuring rolling hills, fortified towns, and arcane workshops.", "hook_alt": "A wounded apprentice from the artificer's workshop collapses at the party's campsite, begging for help before smaller mechanical horrors emerge from the woods.", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "checklist": {"twists": false, "consequence": false, "real_choice": false, "three_leads": false, "win_and_lose": false, "npcs_want_and_lie": false}, "level_max": 8, "level_min": 5, "shared_at": null, "structure": "", "created_at": "2026-12-02T04:06:44.981639+00:00", "party_size": 4, "updated_at": "2026-12-07T21:47:56.891745+00:00", "visibility": {"hook": "player", "npcs": "dm", "tone": "dm", "blurb": "player", "title": "player", "climax": "dm", "length": "dm", "quests": "dm", "stakes": "dm", "status": "dm", "endings": "dm", "premise": "player", "rewards": "dm", "secrets": "dm", "setting": "dm", "hook_alt": "player", "level_max": "dm", "level_min": "dm", "locations": "dm", "structure": "dm", "encounters": "dm", "party_size": "dm", "progression": "dm", "start_level": "dm", "players_know": "player", "villain_goal": "dm", "villain_name": "dm", "villain_plan": "dm", "dm_background": "dm", "villain_motive": "dm", "failure_condition": "dm"}, "campaign_id": null, "progression": "Milestone-based leveling as the party uncovers clues, dismantles scout units, confronts Master Vane, and finally breaches Malakor's lair.", "start_level": 5, "players_know": "A great defense machine meant to guard the kingdom has gone berserk, and smaller hostile mechanical copies are now terrorizing local settlements.", "villain_goal": "To overthrow the royal council and seize control of the kingdom using an army of corrupted automatons.", "villain_name": "Malakor", "villain_plan": "Corrupt the primary defense engine, fabricate smaller copies to distract local guards, and frame Master Vane for treason.", "dm_background": "Master artificer Vane intended to build a guardian for the realm, but the evil wizard Malakor secretly infiltrated the workshop and cast a corruption hex on the core engine. Malakor now seeks to mass-produce the smaller automatons to stage a coup against the crown.", "villain_motive": "Ambition and a desire to rule the realm through absolute mechanical terror.", "source_story_id": null, "failure_condition": "The party is captured or killed, allowing Malakor to complete his army and successfully depose the royal council."}, {"id": "57a64191-29c1-4579-bfeb-1f4a0933206b", "hook": "You wake up feeling a cold chill as a soul leaves a nearby dying body, drawing the attention of the hidden Lamplighters order.", "tone": "Grim, mysterious, and cosmic horror", "blurb": "The dead are vanishing before they reach the afterlife. Graves stand empty, spirits never arrive, and no one can say where they go. You have only just awakened to a power you barely understand, and you are the only ones who can see the harvest, let alone stop it.\n", "title": "The Vanishing Soul", "climax": "A confrontation within the central Harpax harvesting spire where the party must choose whether to sacrifice their remaining soul fragments to disable the machine.", "fields": {"npcs": [{"name": "Master Vane", "role": "Lamplighter Mentor", "knows": "The general nature of the soul harvest and how to guide the party through the Harrowing.", "wants": "To train the new recruits before the Harpax locate the safehouse.", "hidden": false, "portrait": "b9544048-5add-48bf-b465-24cd339c5bb0/portrait/8d0f9c50-2bcc-4801-b89e-9c9638cea96e.jpg", "description": "A weary veteran of the hidden war bearing the physical toll of multiple Harrowings."}, {"name": "Sister Oren", "role": "Order Archivist", "knows": "An incomplete translation of the alien star-charts, which she will lie about to protect civilian morale.", "wants": "To decode the intercepted signals from the Harpax nodes.", "hidden": false, "portrait": "b9544048-5add-48bf-b465-24cd339c5bb0/portrait/f329b3a3-2f5f-495c-b8ee-418810c8cc8b.jpg", "description": "A scholar who studies cosmic anomalies and celestial movements."}], "quests": [{"goal": "Undergo the Harrowing and locate the first harvesting node.", "giver": "Master Vane", "hidden": false, "reward": "Awakening of initial Harrowing powers.", "completion": "Activating the ritual and destroying the local relay."}, {"goal": "Find out why the dead aren't passing on.\n", "giver": "A grieving family in the village", "hidden": false, "reward": "25 gold and the burial records showing which graves were emptied. 50 XP", "completion": "The party learns souls are being taken, not passing on.\n"}, {"goal": "Get them to talk about the cold room and the strange marks at the deathbed.\n", "giver": "The hospice worker", "hidden": false, "reward": "A sketch of the strange marks, drawn from memory at the deathbed. 25 GP 50XP", "completion": "The party hears what the witness saw.\n"}, {"goal": "Learn what the machines are and who runs them.", "giver": "Master Vane", "hidden": false, "reward": "Safe passage to the safehouse, and the Lamplighters' mark. 50 GP 100 XP", "completion": "The party meets the Lamplighter contact and hears what the survivor remembers.\n"}], "endings": [{"kind": "victory", "text": "The harvesting spire is disabled, saving the remaining souls of the realm at the cost of permanent spiritual scarring."}, {"kind": "tragic", "text": "The harvest completes, leaving the world a lifeless husked realm devoid of spiritual resonance."}], "secrets": [{"text": "The local magistrate is secretly supplying bodies to the Harpax in exchange for extended life.", "found": "Investigating shipping manifests in the town hall records.", "conclusion": "The conspiracy reaches higher into mortal authority than initially suspected."}, {"text": "The necromancer the party has been hunting is innocent. He is a Lamplighter, shielding souls from the harvest.\n", "found": "Searching the necromancer's lair and finding his wards against the harvest.", "conclusion": "The real thieves are the Harpax, not the necromancer."}, {"text": "The Harpax farm mortal souls because they are terrified of dying, and someone the party trusts has been feeding them the party's movements.\n", "found": "In the climax, when the Harpax speak and the betrayal comes out.", "conclusion": "The harvest is bigger than one town, and the party has a betrayer close by."}], "locations": [{"name": "The Lamplighter Safehouse", "hidden": false, "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "trigger": "Entering the safehouse after experiencing the first soul-snatching event.", "readaloud": "Lantern light flickers against stone walls carved with ancient wards, and the air smells of old parchment and ozone.", "description": "A hidden cellar beneath a quiet cobblestone street where the secret order trains the newly awakened.", "map_section": "region:stillwater-lake"}], "encounters": [{"cr": "2", "type": "combat", "image": "", "terrain": "Narrow stone corridors and cramped cellar rooms.", "creatures": "Shadow, mechanical drones.", "objective": "Defend the safehouse from probing scout entities."}], "cover_image": "b9544048-5add-48bf-b465-24cd339c5bb0/cover/f2cef595-e1e0-4863-af73-5dd222d88476.jpg"}, "length": "Short campaign", "shared": false, "stakes": "If unchecked, every mortal soul in the realm will be consumed, halting the cycle of rebirth entirely.", "status": "ready", "premise": "Across the realm, souls are vanishing at the moment of death before they can pass on because an alien race of ancient and beautiful beings called the Harpax are secretly harvesting them.", "rewards": "Fragments of ancient alien technology and the gratitude of the surviving order. 100 gold per party member. One random enchanted weapon or armor pice.", "setting": "DND earth", "hook_alt": "Recruited directly after surviving the Harrowing rite, you are tasked with investigating the sudden silence in the local spirit world.", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "checklist": {"twists": true, "consequence": true, "real_choice": true, "three_leads": true, "win_and_lose": true, "npcs_want_and_lie": true}, "level_max": 5, "level_min": 1, "shared_at": null, "structure": "dmg-2024", "created_at": "2026-12-01T16:59:25.96719+00:00", "party_size": 4, "updated_at": "2026-12-03T23:35:48.826475+00:00", "visibility": {"hook": "player", "npcs": "dm", "tone": "dm", "blurb": "player", "title": "player", "climax": "dm", "length": "dm", "quests": "dm", "stakes": "dm", "status": "dm", "endings": "dm", "premise": "dm", "rewards": "dm", "secrets": "dm", "setting": "dm", "hook_alt": "player", "level_max": "dm", "level_min": "dm", "locations": "dm", "structure": "dm", "encounters": "dm", "party_size": "dm", "progression": "dm", "start_level": "dm", "players_know": "player", "villain_goal": "dm", "villain_name": "dm", "villain_plan": "dm", "dm_background": "dm", "villain_motive": "dm", "failure_condition": "dm"}, "campaign_id": null, "progression": "Milestone leveling from 1 to 5 as the party uncovers deeper layers of the Harpax conspiracy.", "start_level": 1, "players_know": "Souls are failing to pass on into the afterlife, causing unnatural spiritual dead zones across the region.", "villain_goal": "Harvest mortal souls to stave off their own extinction and fear of death.", "villain_name": "The Harpax", "villain_plan": "Establish hidden harvesting nodes in major population centers disguised as mundane phenomena.", "dm_background": "The Harpax, terrified of their own mortality, are using soul-harvesting machinery to siphon the vital essence of dying mortals on Earth.", "villain_motive": "Dread of their own mortality and eventual death.", "source_story_id": "a64ec142-8292-4353-bf65-613bc5af71a1", "failure_condition": "The party exhausts their own soul fragments through overuse of the Harrowing powers, or the Harpax complete the planetary harvest grid."}, {"id": "23949730-37df-42ae-8eb6-0c45e74482b0", "hook": "The ferry has stopped, the granary is robbed, and the well water is bitter. Reeve Alda offers ten gold to anyone who will deal with the goblins in the woods.", "tone": "mystery", "blurb": "The ferry at Hollow Creek has stopped running, the granary has been robbed, and the well water has turned bitter. The village blames the goblins in the woods. Someone has to find out what is really happening before the village starves, or the trade road moves on without it.", "title": "The Toll at Hollow Creek", "climax": "At the mining camp upstream, the party finds Brenn, a sluice, and a pile of crushed rock draining grey water into the river, and must decide whether to expose him and Alda or broker restitution.", "fields": {"npcs": [{"name": "Reeve Alda", "role": "Village reeve", "knows": "She knows, or strongly suspects, that her son Brenn is behind the mine and the thefts. She points the village at the goblins so no one looks upstream.", "wants": "She wants the goblins killed, the ferry running again, and the village back to normal, quickly and quietly. She wants a scapegoat, not an investigation. She will pay ten gold to drive off or kill the goblins, and she will actively discourage any investigation of the mine.", "description": "A broad woman in her fifties with a ledger always under her arm and ink on her fingers. She runs Hollow Creek firmly, practically, with no patience for trouble."}, {"name": "Old Tam", "role": "Ferryman", "knows": "He has seen the dead fish and the grey slick, and he knows the river is poisoned. He has seen men on the river at night, coming down from upstream. He owes the goblin chief Ruk a life-debt, because Ruk pulled Tam's grandson out of the river when the boy fell in.", "wants": "He wants to keep his ferry, protect his family, and keep his debt to Ruk. He will not betray the goblins' hiding place, and he will not name the miners.", "description": "A thin man in his sixties with rope-burned hands and a limp from an old river accident. He has run the ferry at Hollow Creek for thirty years. He stopped three weeks ago."}, {"name": "Ruk", "role": "Goblin chief", "knows": "The river is poisoned. The thieves come from upstream, from the camp where men dig in the riverbank. He has seen them at night. He knows Tam owes him a life-debt.", "wants": "He wants his people fed and safe. He will guide the party to the mining camp by a hidden path, if the party promises not to harm his people.", "description": "An old goblin with a scar across his nose and a necklace of river stones. He leads about a dozen goblins in the woods. They are thin, coughing, and hungry."}, {"name": "Brenn", "role": "Mine boss, the reeve's son", "knows": "He knows the tailings are going into the river, though he did not know how bad they were. He stole the grain because his crew was hungry and he was too ashamed to ask his mother for help.", "wants": "He wants the mine to pay off his debts to the merchant house, and a way out that does not end with a rope. He will confess and agree to restitution if the party offers him a way out.", "description": "A lean man in his thirties with his mother's jaw and tired eyes. He left Hollow Creek years ago to make his fortune. He runs the mining camp upstream."}, {"name": "Pella", "role": "Herbalist", "knows": "She has seen the same bitter taste in the river water, and she has seen dead fish washed up on the bank. She can show the party where the river changes.", "wants": "She wants the well water clean again.", "description": "A woman who knows the river and the plants. She says the bitter water is the river, not a curse."}], "quests": [{"goal": "Find out why Old Tam stopped running the ferry, and get the crossing open again.", "giver": "Old Tam", "reward": "The ferry crossing reopens; Tam's trust.", "completion": "Tam tells the party about the poisoned river and the men on it at night from upstream, and the ferry runs again."}, {"goal": "Find out who robbed the granary and recover the seed grain before spring planting.", "giver": "Reeve Alda", "reward": "The seed grain is recovered; the village can plant in spring.", "completion": "The party follows the tracks to the riverside cache and upstream to the mining camp, and recovers the seed grain."}, {"goal": "Find out why the well water turned bitter and make it safe again.", "giver": "Pella the herbalist", "reward": "The well runs clean again.", "completion": "The party traces the poison upstream to the mining camp, and the tailings stop going into the river."}], "endings": [{"kind": "victory", "text": "Expose them. The party takes the proof to the nearest lord's justice, or calls a village meeting and lays it out. Brenn is arrested, Alda is removed as reeve in disgrace, the mine is shut down, and the river runs clean. But the village loses its reeve, Brenn's family is ruined, and the eight miners are out of work with winter coming."}, {"kind": "compromise", "text": "Broker restitution. Brenn pays back the grain, stops dumping tailings, and works off his debt by cleaning up the camp and digging a proper settling pond. The mine keeps running under the village's control with a share of the silver going to the village. Alda stays reeve, but she owes the party, and the village never learns the whole truth."}, {"kind": "negotiation", "text": "The grain dilemma. The party recovers the stolen seed grain, but the goblin band is starving. Give it all to the village and the spring planting is saved, but the goblins starve. Give it all to the goblins and they survive, but the planting fails. Split it and both groups go hungry, but both survive."}, {"kind": "tragic", "text": "Lose without dying. If the party attacks the goblins, they flee and the party loses their guide. If the party confronts Brenn without proof, the miners drive them off. If the party takes too long, the spring planting fails and Hollow Creek starves. The party survives and walks away, but the village is ruined."}], "secrets": [{"text": "The goblin band is innocent. They did not rob the granary and they did not poison the well. They are sick from the same poisoned river, and hungry because the fish are dead.", "found": "By talking to Ruk instead of fighting the goblins.", "conclusion": "The first suspect was never the whole story."}, {"text": "Brenn, who runs the mining camp, is the reeve Alda's son. Alda has known, or strongly suspected, that he was behind the mine and the thefts all along.", "found": "At the mining camp, or by getting Alda to admit it.", "conclusion": "Alda pointed the village at the goblins so no one would look upstream and find her son."}, {"text": "The miners' tailings (crushed rock and quicksilver) are poisoning the river. That is why the well is bitter, the fish are dying, and the ferryman refuses to cross.", "found": "By following the river upstream past the first bend, where there is a grey slick and the stones are stained yellow.", "conclusion": "The poison comes from upstream, from the mining camp."}, {"text": "Tam owes the goblin chief Ruk a life-debt, because Ruk pulled Tam's grandson out of the river when the boy fell in. Tam will not betray the goblins' hiding place.", "found": "By earning Tam's trust, sharing a meal, or helping him with a small task.", "conclusion": "Tam lies to protect the goblins, not out of malice."}, {"text": "The granary thieves are human. The tracks are too deep, too regular, and the stride too long for goblins. They are human tracks in crude hide boots, made to look rough.", "found": "A DC 12 Investigation or Survival check on the tracks in the mud by the granary.", "conclusion": "The thieves came from upstream, not from the woods."}], "locations": [{"name": "Hollow Creek village", "trigger": "When the party arrives at Hollow Creek.", "readaloud": "The ferry is tied up on the near bank. A small crowd of villagers stands at the crossing, arguing. The granary up the lane has its door smashed in.", "description": "A village of about two hundred people on a trade road, at the only ford across the River Hollow for miles. It lives off the ferry toll and the inn that serves travelers."}, {"name": "The ferry crossing", "trigger": "When the party reaches the crossing.", "readaloud": "The ferry sits idle, its rope coiled. The ferryman does not look at the river.", "description": "The only ford across the River Hollow for miles. The ferry is tied up on the near bank. Old Tam sits on the bank with his back to the river, mending a net that does not need mending."}, {"name": "The granary", "trigger": "When the party inspects the granary.", "readaloud": "The granary door hangs off its hinges. The floor inside is scattered with spilled grain.", "description": "The village granary up the lane. Its door was smashed in from the outside. The tracks in the mud lead toward the woods, but a careful look shows they are wrong for goblins: too deep, too regular, stride too long. Human tracks in crude hide boots, made to look rough."}, {"name": "The well", "trigger": "When the party drinks from or inspects the well.", "readaloud": "A villager offers you a cup of well water. It tastes of iron and leaves a bitter coating on the tongue.", "description": "The village's main water source. The water tastes of iron and makes people sick to the stomach. The priest says it is a curse. The herbalist Pella says it is the river."}, {"name": "The goblin camp in the woods", "trigger": "When the party finds the goblin camp.", "readaloud": "The goblins are in bad shape. Thin, coughing, their water skins empty. Their chief is an old goblin with a scar across his nose and a necklace of river stones.", "description": "A hollow in the woods where about a dozen goblins live, led by chief Ruk. They are thin, coughing, their water skins empty. They are sick from the same poisoned river, and hungry because the fish are dead."}, {"name": "The mining camp upstream", "trigger": "When the party reaches the mining camp.", "readaloud": "Grey water drains from a pile of crushed rock into the river. A sluice rattles. Eight miners watch you come up the bank.", "description": "A rough camp of about eight miners, a sluice, and a pile of crushed rock draining grey water into the river. The man running the camp is Brenn, a lean man in his thirties with his mother's jaw and tired eyes."}, {"name": "The River Hollow", "trigger": "", "readaloud": "", "description": "The river that Hollow Creek depends on. Downstream of the village the water runs clear. Upstream, past the first bend, there is a grey slick on the surface and the stones are stained yellow."}], "encounters": [], "cover_image": "91918c14-5d6c-4891-b111-4883b56329e7/cover/a2f3acad-8f36-45e7-a7c3-d0dc49cf7bf5.webp"}, "length": "6+ sessions", "shared": false, "stakes": "Hollow Creek starves if the seed grain is not recovered before spring planting, and the village empties out if the toll dries up and the trade road moves on.", "status": "ready", "premise": "A village on a trade road is being poisoned and robbed, and the goblins everyone blames are innocent.", "rewards": "The reeve offers 10 gold to deal with the goblins. The recovered seed grain is worth more than gold to the village. The mine has a small silver cache (about 50 gold worth of raw silver) if the party takes it, but taking it is theft from Brenn's creditors.", "setting": "Hollow Creek, a village of about two hundred people on a trade road, at the only ford across the River Hollow for miles.", "hook_alt": null, "owner_id": "91918c14-5d6c-4891-b111-4883b56329e7", "checklist": {"twists": true, "consequence": true, "real_choice": true, "three_leads": true, "win_and_lose": true, "npcs_want_and_lie": true}, "level_max": 5, "level_min": 1, "shared_at": null, "structure": null, "created_at": "2026-12-03T15:32:26.681496+00:00", "party_size": 4, "updated_at": "2026-12-03T15:32:26.681496+00:00", "visibility": {}, "campaign_id": "d322193f-0dc9-4100-869d-e0f9c6f25aae", "progression": "Milestone levelling: level up after resolving each lead and after the final choice.", "start_level": 1, "players_know": "The ferry at Hollow Creek has stopped running, the granary has been robbed, and the well water has turned bitter. The village blames the goblins in the woods.", "villain_goal": "Keep the silver mine running and pay off his debts to the merchant house, without anyone learning he is poisoning the river and stealing the village's grain.", "villain_name": "Brenn", "villain_plan": "Crush rock and wash it in the river upstream, steal grain from the granary at night in hide boots so the tracks read as goblin tracks, and let his mother Alda point the village at the goblins.", "dm_background": "Upstream, about a day's walk, a mining camp is digging for silver in the riverbank. The camp is run by Brenn, the son of the village reeve, Alda. The miners crush rock and wash it in the river, and their tailings (crushed rock and quicksilver) are poisoning the water downstream. That is why the well is bitter, the fish are dying, and the ferryman refuses to cross. The miners are also stealing grain from the village granary at night. They are far from any supply, their food is running low, and the mine is failing. They come down by the river at night in hide boots, and the tracks they leave read as goblin tracks to a frightened village. The goblin band in the woods is real, but innocent. There are about a dozen of them, led by a chief named Ruk. They are sick from the river too, and hungry. Ruk once pulled the ferryman Tam's grandson out of the river when the boy fell in. Tam owes Ruk a life-debt, and he will not betray the goblins' hiding place. Reeve Alda knows, or strongly suspects, that her son Brenn is behind the mine and the thefts. She is pointing the village at the goblins so no one looks upstream.", "villain_motive": "Desperation. The mine is failing, he owes money to a merchant house in the nearest town, and if he stops digging his crew starves and his creditors come for him and his mother. He did not mean to poison the river.", "source_story_id": "cff7db3a-2f21-4eac-966e-4402c4a445a5", "failure_condition": "The spring planting fails because the seed grain is gone, and Hollow Creek starves. The road moves on, the toll dries up, and the village empties out. The poison keeps flowing and the wrong people are punished."}, {"id": "cff7db3a-2f21-4eac-966e-4402c4a445a5", "hook": "The ferry has stopped, the granary is robbed, and the well water is bitter. Reeve Alda offers ten gold to anyone who will deal with the goblins in the woods.", "tone": "mystery", "blurb": "The ferry at Hollow Creek has stopped running, the granary has been robbed, and the well water has turned bitter. The village blames the goblins in the woods. Someone has to find out what is really happening before the village starves, or the trade road moves on without it.", "title": "The Toll at Hollow Creek", "climax": "At the mining camp upstream, the party finds Brenn, a sluice, and a pile of crushed rock draining grey water into the river, and must decide whether to expose him and Alda or broker restitution.", "fields": {"npcs": [{"name": "Reeve Alda", "role": "Village reeve", "knows": "She knows, or strongly suspects, that her son Brenn is behind the mine and the thefts. She points the village at the goblins so no one looks upstream.", "wants": "She wants the goblins killed, the ferry running again, and the village back to normal, quickly and quietly. She wants a scapegoat, not an investigation. She will pay ten gold to drive off or kill the goblins, and she will actively discourage any investigation of the mine.", "description": "A broad woman in her fifties with a ledger always under her arm and ink on her fingers. She runs Hollow Creek firmly, practically, with no patience for trouble."}, {"name": "Old Tam", "role": "Ferryman", "knows": "He has seen the dead fish and the grey slick, and he knows the river is poisoned. He has seen men on the river at night, coming down from upstream. He owes the goblin chief Ruk a life-debt, because Ruk pulled Tam's grandson out of the river when the boy fell in.", "wants": "He wants to keep his ferry, protect his family, and keep his debt to Ruk. He will not betray the goblins' hiding place, and he will not name the miners.", "description": "A thin man in his sixties with rope-burned hands and a limp from an old river accident. He has run the ferry at Hollow Creek for thirty years. He stopped three weeks ago."}, {"name": "Ruk", "role": "Goblin chief", "knows": "The river is poisoned. The thieves come from upstream, from the camp where men dig in the riverbank. He has seen them at night. He knows Tam owes him a life-debt.", "wants": "He wants his people fed and safe. He will guide the party to the mining camp by a hidden path, if the party promises not to harm his people.", "description": "An old goblin with a scar across his nose and a necklace of river stones. He leads about a dozen goblins in the woods. They are thin, coughing, and hungry."}, {"name": "Brenn", "role": "Mine boss, the reeve's son", "knows": "He knows the tailings are going into the river, though he did not know how bad they were. He stole the grain because his crew was hungry and he was too ashamed to ask his mother for help.", "wants": "He wants the mine to pay off his debts to the merchant house, and a way out that does not end with a rope. He will confess and agree to restitution if the party offers him a way out.", "description": "A lean man in his thirties with his mother's jaw and tired eyes. He left Hollow Creek years ago to make his fortune. He runs the mining camp upstream."}, {"name": "Pella", "role": "Herbalist", "knows": "She has seen the same bitter taste in the river water, and she has seen dead fish washed up on the bank. She can show the party where the river changes.", "wants": "She wants the well water clean again.", "description": "A woman who knows the river and the plants. She says the bitter water is the river, not a curse."}], "quests": [{"goal": "Find out why Old Tam stopped running the ferry, and get the crossing open again.", "giver": "Old Tam", "reward": "The ferry crossing reopens; Tam's trust.", "completion": "Tam tells the party about the poisoned river and the men on it at night from upstream, and the ferry runs again."}, {"goal": "Find out who robbed the granary and recover the seed grain before spring planting.", "giver": "Reeve Alda", "reward": "The seed grain is recovered; the village can plant in spring.", "completion": "The party follows the tracks to the riverside cache and upstream to the mining camp, and recovers the seed grain."}, {"goal": "Find out why the well water turned bitter and make it safe again.", "giver": "Pella the herbalist", "reward": "The well runs clean again.", "completion": "The party traces the poison upstream to the mining camp, and the tailings stop going into the river."}], "endings": [{"kind": "victory", "text": "Expose them. The party takes the proof to the nearest lord's justice, or calls a village meeting and lays it out. Brenn is arrested, Alda is removed as reeve in disgrace, the mine is shut down, and the river runs clean. But the village loses its reeve, Brenn's family is ruined, and the eight miners are out of work with winter coming."}, {"kind": "compromise", "text": "Broker restitution. Brenn pays back the grain, stops dumping tailings, and works off his debt by cleaning up the camp and digging a proper settling pond. The mine keeps running under the village's control with a share of the silver going to the village. Alda stays reeve, but she owes the party, and the village never learns the whole truth."}, {"kind": "negotiation", "text": "The grain dilemma. The party recovers the stolen seed grain, but the goblin band is starving. Give it all to the village and the spring planting is saved, but the goblins starve. Give it all to the goblins and they survive, but the planting fails. Split it and both groups go hungry, but both survive."}, {"kind": "tragic", "text": "Lose without dying. If the party attacks the goblins, they flee and the party loses their guide. If the party confronts Brenn without proof, the miners drive them off. If the party takes too long, the spring planting fails and Hollow Creek starves. The party survives and walks away, but the village is ruined."}], "secrets": [{"text": "The goblin band is innocent. They did not rob the granary and they did not poison the well. They are sick from the same poisoned river, and hungry because the fish are dead.", "found": "By talking to Ruk instead of fighting the goblins.", "conclusion": "The first suspect was never the whole story."}, {"text": "Brenn, who runs the mining camp, is the reeve Alda's son. Alda has known, or strongly suspected, that he was behind the mine and the thefts all along.", "found": "At the mining camp, or by getting Alda to admit it.", "conclusion": "Alda pointed the village at the goblins so no one would look upstream and find her son."}, {"text": "The miners' tailings (crushed rock and quicksilver) are poisoning the river. That is why the well is bitter, the fish are dying, and the ferryman refuses to cross.", "found": "By following the river upstream past the first bend, where there is a grey slick and the stones are stained yellow.", "conclusion": "The poison comes from upstream, from the mining camp."}, {"text": "Tam owes the goblin chief Ruk a life-debt, because Ruk pulled Tam's grandson out of the river when the boy fell in. Tam will not betray the goblins' hiding place.", "found": "By earning Tam's trust, sharing a meal, or helping him with a small task.", "conclusion": "Tam lies to protect the goblins, not out of malice."}, {"text": "The granary thieves are human. The tracks are too deep, too regular, and the stride too long for goblins. They are human tracks in crude hide boots, made to look rough.", "found": "A DC 12 Investigation or Survival check on the tracks in the mud by the granary.", "conclusion": "The thieves came from upstream, not from the woods."}], "locations": [{"name": "Hollow Creek village", "trigger": "When the party arrives at Hollow Creek.", "readaloud": "The ferry is tied up on the near bank. A small crowd of villagers stands at the crossing, arguing. The granary up the lane has its door smashed in.", "description": "A village of about two hundred people on a trade road, at the only ford across the River Hollow for miles. It lives off the ferry toll and the inn that serves travelers."}, {"name": "The ferry crossing", "trigger": "When the party reaches the crossing.", "readaloud": "The ferry sits idle, its rope coiled. The ferryman does not look at the river.", "description": "The only ford across the River Hollow for miles. The ferry is tied up on the near bank. Old Tam sits on the bank with his back to the river, mending a net that does not need mending."}, {"name": "The granary", "trigger": "When the party inspects the granary.", "readaloud": "The granary door hangs off its hinges. The floor inside is scattered with spilled grain.", "description": "The village granary up the lane. Its door was smashed in from the outside. The tracks in the mud lead toward the woods, but a careful look shows they are wrong for goblins: too deep, too regular, stride too long. Human tracks in crude hide boots, made to look rough."}, {"name": "The well", "trigger": "When the party drinks from or inspects the well.", "readaloud": "A villager offers you a cup of well water. It tastes of iron and leaves a bitter coating on the tongue.", "description": "The village's main water source. The water tastes of iron and makes people sick to the stomach. The priest says it is a curse. The herbalist Pella says it is the river."}, {"name": "The goblin camp in the woods", "trigger": "When the party finds the goblin camp.", "readaloud": "The goblins are in bad shape. Thin, coughing, their water skins empty. Their chief is an old goblin with a scar across his nose and a necklace of river stones.", "description": "A hollow in the woods where about a dozen goblins live, led by chief Ruk. They are thin, coughing, their water skins empty. They are sick from the same poisoned river, and hungry because the fish are dead."}, {"name": "The mining camp upstream", "trigger": "When the party reaches the mining camp.", "readaloud": "Grey water drains from a pile of crushed rock into the river. A sluice rattles. Eight miners watch you come up the bank.", "description": "A rough camp of about eight miners, a sluice, and a pile of crushed rock draining grey water into the river. The man running the camp is Brenn, a lean man in his thirties with his mother's jaw and tired eyes."}, {"name": "The River Hollow", "trigger": "", "readaloud": "", "description": "The river that Hollow Creek depends on. Downstream of the village the water runs clear. Upstream, past the first bend, there is a grey slick on the surface and the stones are stained yellow."}], "encounters": [], "cover_image": "91918c14-5d6c-4891-b111-4883b56329e7/cover/a2f3acad-8f36-45e7-a7c3-d0dc49cf7bf5.webp"}, "length": "6+ sessions", "shared": true, "stakes": "Hollow Creek starves if the seed grain is not recovered before spring planting, and the village empties out if the toll dries up and the trade road moves on.", "status": "ready", "premise": "A village on a trade road is being poisoned and robbed, and the goblins everyone blames are innocent.", "rewards": "The reeve offers 10 gold to deal with the goblins. The recovered seed grain is worth more than gold to the village. The mine has a small silver cache (about 50 gold worth of raw silver) if the party takes it, but taking it is theft from Brenn's creditors.", "setting": "Hollow Creek, a village of about two hundred people on a trade road, at the only ford across the River Hollow for miles.", "hook_alt": null, "owner_id": "91918c14-5d6c-4891-b111-4883b56329e7", "checklist": {"twists": true, "consequence": true, "real_choice": true, "three_leads": true, "win_and_lose": true, "npcs_want_and_lie": true}, "level_max": 5, "level_min": 1, "shared_at": "2026-12-03T15:32:09.407146+00:00", "structure": null, "created_at": "2026-12-03T15:32:06.759051+00:00", "party_size": 4, "updated_at": "2026-12-03T15:32:27.301255+00:00", "visibility": {}, "campaign_id": "d322193f-0dc9-4100-869d-e0f9c6f25aae", "progression": "Milestone levelling: level up after resolving each lead and after the final choice.", "start_level": 1, "players_know": "The ferry at Hollow Creek has stopped running, the granary has been robbed, and the well water has turned bitter. The village blames the goblins in the woods.", "villain_goal": "Keep the silver mine running and pay off his debts to the merchant house, without anyone learning he is poisoning the river and stealing the village's grain.", "villain_name": "Brenn", "villain_plan": "Crush rock and wash it in the river upstream, steal grain from the granary at night in hide boots so the tracks read as goblin tracks, and let his mother Alda point the village at the goblins.", "dm_background": "Upstream, about a day's walk, a mining camp is digging for silver in the riverbank. The camp is run by Brenn, the son of the village reeve, Alda. The miners crush rock and wash it in the river, and their tailings (crushed rock and quicksilver) are poisoning the water downstream. That is why the well is bitter, the fish are dying, and the ferryman refuses to cross. The miners are also stealing grain from the village granary at night. They are far from any supply, their food is running low, and the mine is failing. They come down by the river at night in hide boots, and the tracks they leave read as goblin tracks to a frightened village. The goblin band in the woods is real, but innocent. There are about a dozen of them, led by a chief named Ruk. They are sick from the river too, and hungry. Ruk once pulled the ferryman Tam's grandson out of the river when the boy fell in. Tam owes Ruk a life-debt, and he will not betray the goblins' hiding place. Reeve Alda knows, or strongly suspects, that her son Brenn is behind the mine and the thefts. She is pointing the village at the goblins so no one looks upstream.", "villain_motive": "Desperation. The mine is failing, he owes money to a merchant house in the nearest town, and if he stops digging his crew starves and his creditors come for him and his mother. He did not mean to poison the river.", "source_story_id": null, "failure_condition": "The spring planting fails because the seed grain is gone, and Hollow Creek starves. The road moves on, the toll dries up, and the village empties out. The poison keeps flowing and the wrong people are punished."}, {"id": "a64ec142-8292-4353-bf65-613bc5af71a1", "hook": "You wake up feeling a cold chill as a soul leaves a nearby dying body, drawing the attention of the hidden Lamplighters order.", "tone": "Grim, mysterious, and cosmic horror", "blurb": "The dead are vanishing before they reach the afterlife. Graves stand empty, spirits never arrive, and no one can say where they go. You have only just awakened to a power you barely understand, and you are the only ones who can see the harvest, let alone stop it.\n", "title": "The Vanishing Soul", "climax": "A confrontation within the central Harpax harvesting spire where the party must choose whether to sacrifice their remaining soul fragments to disable the machine.", "fields": {"npcs": [{"name": "Master Vane", "role": "Lamplighter Mentor", "knows": "The general nature of the soul harvest and how to guide the party through the Harrowing.", "wants": "To train the new recruits before the Harpax locate the safehouse.", "hidden": false, "portrait": "b9544048-5add-48bf-b465-24cd339c5bb0/portrait/8d0f9c50-2bcc-4801-b89e-9c9638cea96e.jpg", "description": "A weary veteran of the hidden war bearing the physical toll of multiple Harrowings."}, {"name": "Sister Oren", "role": "Order Archivist", "knows": "An incomplete translation of the alien star-charts, which she will lie about to protect civilian morale.", "wants": "To decode the intercepted signals from the Harpax nodes.", "hidden": false, "portrait": "b9544048-5add-48bf-b465-24cd339c5bb0/portrait/f329b3a3-2f5f-495c-b8ee-418810c8cc8b.jpg", "description": "A scholar who studies cosmic anomalies and celestial movements."}], "quests": [{"goal": "Undergo the Harrowing and locate the first harvesting node.", "giver": "Master Vane", "hidden": false, "reward": "Awakening of initial Harrowing powers.", "completion": "Activating the ritual and destroying the local relay."}, {"goal": "Find out why the dead aren't passing on.\n", "giver": "A grieving family in the village", "hidden": false, "reward": "25 gold and the burial records showing which graves were emptied. 50 XP", "completion": "The party learns souls are being taken, not passing on.\n"}, {"goal": "Get them to talk about the cold room and the strange marks at the deathbed.\n", "giver": "The hospice worker", "hidden": false, "reward": "A sketch of the strange marks, drawn from memory at the deathbed. 25 GP 50XP", "completion": "The party hears what the witness saw.\n"}, {"goal": "Learn what the machines are and who runs them.", "giver": "Master Vane", "hidden": false, "reward": "Safe passage to the safehouse, and the Lamplighters' mark. 50 GP 100 XP", "completion": "The party meets the Lamplighter contact and hears what the survivor remembers.\n"}], "endings": [{"kind": "victory", "text": "The harvesting spire is disabled, saving the remaining souls of the realm at the cost of permanent spiritual scarring."}, {"kind": "tragic", "text": "The harvest completes, leaving the world a lifeless husked realm devoid of spiritual resonance."}], "secrets": [{"text": "The local magistrate is secretly supplying bodies to the Harpax in exchange for extended life.", "found": "Investigating shipping manifests in the town hall records.", "conclusion": "The conspiracy reaches higher into mortal authority than initially suspected."}, {"text": "The necromancer the party has been hunting is innocent. He is a Lamplighter, shielding souls from the harvest.\n", "found": "Searching the necromancer's lair and finding his wards against the harvest.", "conclusion": "The real thieves are the Harpax, not the necromancer."}, {"text": "The Harpax farm mortal souls because they are terrified of dying, and someone the party trusts has been feeding them the party's movements.\n", "found": "In the climax, when the Harpax speak and the betrayal comes out.", "conclusion": "The harvest is bigger than one town, and the party has a betrayer close by."}], "locations": [{"name": "The Lamplighter Safehouse", "hidden": false, "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "trigger": "Entering the safehouse after experiencing the first soul-snatching event.", "readaloud": "Lantern light flickers against stone walls carved with ancient wards, and the air smells of old parchment and ozone.", "description": "A hidden cellar beneath a quiet cobblestone street where the secret order trains the newly awakened.", "map_section": "region:stillwater-lake"}], "encounters": [{"cr": "2", "type": "combat", "image": "", "terrain": "Narrow stone corridors and cramped cellar rooms.", "creatures": "Shadow, mechanical drones.", "objective": "Defend the safehouse from probing scout entities."}], "cover_image": "b9544048-5add-48bf-b465-24cd339c5bb0/cover/f2cef595-e1e0-4863-af73-5dd222d88476.jpg"}, "length": "Short campaign", "shared": true, "stakes": "If unchecked, every mortal soul in the realm will be consumed, halting the cycle of rebirth entirely.", "status": "ready", "premise": "Across the realm, souls are vanishing at the moment of death before they can pass on because an alien race of ancient and beautiful beings called the Harpax are secretly harvesting them.", "rewards": "Fragments of ancient alien technology and the gratitude of the surviving order. 100 gold per party member. One random enchanted weapon or armor pice.", "setting": "DND earth", "hook_alt": "Recruited directly after surviving the Harrowing rite, you are tasked with investigating the sudden silence in the local spirit world.", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "checklist": {"twists": true, "consequence": true, "real_choice": true, "three_leads": true, "win_and_lose": true, "npcs_want_and_lie": true}, "level_max": 5, "level_min": 1, "shared_at": "2026-12-01T17:21:57.66288+00:00", "structure": "dmg-2024", "created_at": "2026-12-01T05:10:39.586247+00:00", "party_size": 4, "updated_at": "2026-12-03T23:35:48.826475+00:00", "visibility": {"hook": "player", "npcs": "dm", "tone": "dm", "blurb": "player", "title": "player", "climax": "dm", "length": "dm", "quests": "dm", "stakes": "dm", "status": "dm", "endings": "dm", "premise": "dm", "rewards": "dm", "secrets": "dm", "setting": "dm", "hook_alt": "player", "level_max": "dm", "level_min": "dm", "locations": "dm", "structure": "dm", "encounters": "dm", "party_size": "dm", "progression": "dm", "start_level": "dm", "players_know": "player", "villain_goal": "dm", "villain_name": "dm", "villain_plan": "dm", "dm_background": "dm", "villain_motive": "dm", "failure_condition": "dm"}, "campaign_id": null, "progression": "Milestone leveling from 1 to 5 as the party uncovers deeper layers of the Harpax conspiracy.", "start_level": 1, "players_know": "Souls are failing to pass on into the afterlife, causing unnatural spiritual dead zones across the region.", "villain_goal": "Harvest mortal souls to stave off their own extinction and fear of death.", "villain_name": "The Harpax", "villain_plan": "Establish hidden harvesting nodes in major population centers disguised as mundane phenomena.", "dm_background": "The Harpax, terrified of their own mortality, are using soul-harvesting machinery to siphon the vital essence of dying mortals on Earth.", "villain_motive": "Dread of their own mortality and eventual death.", "source_story_id": null, "failure_condition": "The party exhausts their own soul fragments through overuse of the Harrowing powers, or the Harpax complete the planetary harvest grid."}, {"id": "0083722b-c1de-43f2-9945-13d0ce30bf4b", "hook": "The party reaches Brindleford during a snowstorm and is welcomed into the Lantern Inn. Before the first carol ends, the bell tower falls silent. Mayor Edda Vale announces that the Yule Bell has been stolen and asks the party to recover it before midnight. Nox Brindle, the goblin bellkeeper and toymaker, has already been detained because silver filings were found on his tools.", "tone": "Warm heroic Christmas mystery with eerie grief, secrets, and a hopeful ending.", "blurb": "Snow has sealed the roads around Brindleford on Christmas Eve. At midnight, the village must ring its great Yule Bell and sing the Names Carol, a tradition said to keep every loved one remembered through the winter. Tonight the bell is missing, toys are moving in the toymaker's workshop, and carolers are forgetting the faces of their own families. Three trails lead into the mystery, but the first suspect is not the whole story.", "title": "The Bell Beneath the Snow", "climax": "Beneath the frozen millpond, the party finds the Yule Bell in the old icehouse as Sella prepares to sing the altered Names Carol. The Hollow Carol speaks through the ice in the voices of people the party has lost. The party must recover the clapper, restore the erased names, and decide what price will repair the broken bargain before midnight. They may fight the spirit's sorrow shades, negotiate with it, persuade Sella to stop singing, expose Mayor Edda's theft, or complete the ritual without combat.", "fields": {"npcs": [{"name": "Mayor Edda Vale", "role": "Mayor and festival organizer", "knows": "She knows names were removed from the bell and ledger. She knows the silver endowment came from those families. She does not know Sella hid the bell.", "wants": "Edda wants the festival to continue, Nox blamed quickly, and her family's theft kept secret. She wants something different from the party: a public success without public truth.", "hidden": false, "portrait": "", "description": "A polished human woman in a green velvet coat, determined to appear calm and generous in public. She becomes sharp and defensive whenever the festival ledger or her family's endowment is mentioned."}, {"name": "Nox Brindle", "role": "Goblin bellkeeper, toymaker, and first suspect", "knows": "He removed and hid the clapper. He saw Wren unlock the tower and knows Sella was involved. He will not explain until he believes the party will protect Wren.", "wants": "Nox wants Wren protected, the erased names restored, and the bell kept silent until the bargain is repaired.", "hidden": false, "portrait": "", "description": "A wiry goblin with silver-stained fingers, round spectacles, and a coat covered in toy keys. He is blunt, frightened, and fiercely protective of children."}, {"name": "Wren Tallow", "role": "Bell tower apprentice", "knows": "She unlocked the tower for Sella and helped move the bell to the icehouse. She lies at first and says Nox ordered her away because Nox made her promise not to tell, and because she believes the mayor will ruin Sella and her family if the truth comes out. Her lie has a good reason: she is protecting people she loves.", "wants": "Wren wants to undo her mistake without being arrested or causing Sella to be punished.", "hidden": false, "portrait": "", "description": "A nervous human teenager with ink on her sleeves and snow melting in her hair. She keeps looking toward the chapel whenever Sella is mentioned."}, {"name": "Sella Marr", "role": "Choir director", "knows": "She altered the Names Carol, persuaded Wren to unlock the tower, and hid the bell beneath the millpond. She does not understand that the spirit intends to take every name in Brindleford.", "wants": "Sella wants to hear her husband speak her name one more time. The Hollow Carol promised her that gift if she finished the altered carol.", "hidden": false, "portrait": "", "description": "A gentle half-elf widow with silver ink on her fingers. She hums constantly and sometimes answers questions in her dead husband's voice without noticing."}, {"name": "Pippa Hart", "role": "Young caroler", "knows": "Her family name was one of the names removed from the bell. Her gift tag began fading when the carolers reached the altered verse.", "wants": "Pippa wants to remember her father's face and give him his Christmas gift.", "hidden": false, "portrait": "", "description": "A brave human child carrying a blank gift tag and a paper lantern shaped like a star."}], "quests": [{"goal": "Recover the Yule Bell and ring it correctly at midnight.", "giver": "Mayor Edda Vale", "hidden": false, "reward": "400 gold pieces, the Evergreen Lantern, and the gratitude of Brindleford.", "completion": "The bell and clapper are restored, the erased names are spoken, and the Names Carol is completed before midnight."}, {"goal": "Follow the bell tower trail and learn who really moved the bell.", "giver": "Pippa Hart", "hidden": false, "reward": "Pippa gives the party her star lantern and remembers her father's face if her family name is restored.", "completion": "The party finds the drag marks, torn ledger page, or maintenance hatch and identifies the icehouse as the bell's hiding place."}, {"goal": "Protect Wren, recover the clapper, and restore the erased names.", "giver": "Nox Brindle", "hidden": false, "reward": "Nox gives each party member a carved toy soldier and publicly clears his own name by helping ring the bell.", "completion": "The party retrieves the clapper and speaks at least three erased family names during the ritual."}, {"goal": "Learn why the Names Carol was altered and stop the Hollow Carol from using Sella.", "giver": "Sella Marr", "hidden": false, "reward": "Sella teaches the party the true Names Carol, granting advantage on checks to resist the Hollow Carol's memory-stealing effects during the climax.", "completion": "The party discovers the altered verses and persuades Sella to sing the true carol or prevents her from finishing the altered one."}], "endings": [{"kind": "victory", "text": "The bell rings at midnight, the true Names Carol rises over Brindleford, and every lantern burns gold. Pippa remembers her father's face. Nox is cleared, Sella is freed from the Hollow Carol's voice, and the erased families are named first in the procession."}, {"kind": "negotiation", "text": "The party renews the bargain with the Hollow Carol. The village must speak the names of the forgotten every Christmas Eve, maintain the graves of strangers, and leave one lantern lit for people nobody remembers. The spirit withdraws, but it will return if Brindleford breaks faith again."}, {"kind": "compromise", "text": "The bell rings, but the price is visible. Either the charity fund is empty, a volunteer has lost a beloved Christmas memory, or Mayor Edda has fallen from power. Christmas is saved, yet Brindleford must live with what saving it cost."}, {"kind": "retreat", "text": "The party escapes the icehouse without restoring the bell. Midnight passes in silence. Nobody dies, but several villagers forget the people beside them, the procession is cancelled, and the Hollow Carol leaves with the bell beneath the snow."}, {"kind": "tragic", "text": "The altered carol is completed or the bell is rung backward. Brindleford wakes on Christmas morning polite, orderly, and unable to remember why the gifts under the tree matter. The party remembers everyone, which makes them the only mourners in a village of strangers."}], "secrets": [{"text": "The bell rope was untied by someone who knew the tower, and the drag marks show that at least two people moved the bell.", "found": "Search the bell tower.", "conclusion": "Nox did not act alone and may not have stolen the bell."}, {"text": "The missing clapper is hidden inside a toy soldier in Nox's workshop.", "found": "Search the workshop or earn Nox's trust.", "conclusion": "Nox removed the clapper to prevent the bell from being rung, not to sell it."}, {"text": "Gift tags for poor families are fading because their names were removed from the bell and festival ledger.", "found": "Examine the workshop ledger or Pippa's gift tag.", "conclusion": "The Hollow Carol is exploiting a broken bargain and stolen names."}, {"text": "Sella's sheet music was altered in silver ink to invite the Hollow Carol to claim unspoken names.", "found": "Search the choir loft or listen to the carolers.", "conclusion": "Sella helped the spirit, knowingly or not."}, {"text": "Wren unlocked the bell tower for Sella and helped hide the bell beneath the millpond.", "found": "Earn Wren's trust, follow her boot prints, or confront her with the tower key.", "conclusion": "Wren is lying to protect Sella and herself, while Nox is protecting Wren."}, {"text": "Mayor Edda's family kept silver donated by the erased families and used it as a festival endowment.", "found": "Compare the torn ledger page, chapel records, and workshop gift ledger.", "conclusion": "The Vale family caused the breach in the bargain, and restoring the names requires restitution."}], "locations": [{"name": "The Lantern Inn and Festival Green", "hidden": false, "map_id": "c3066226-3a61-4da9-aecd-c8d794cbf533", "trigger": "When the party enters the festival.", "readaloud": "Snow falls through the colored lantern light while fiddles, bells, and carolers compete with the wind. Then a girl near the gift table begins to cry because she cannot remember her father's face. Across the green, every lantern flame bends toward the silent bell tower.", "description": "Villagers gather around paper lanterns, gift tables, and a Christmas tree while Mayor Edda tries to keep the celebration calm. Pippa's blank gift tag and the carolers' failing memories provide the first signs that names are being stolen.", "map_section": "region:the-frostpeaks"}, {"name": "The Bell Tower", "hidden": false, "map_id": "", "trigger": "When the party climbs to the top of the bell tower.", "readaloud": "The tower smells of pine resin, cold iron, and candle wax. Snow blows through the open shutters and settles on the empty bell frame. Below, the whole village glows with lanterns, but nobody is singing anymore.", "description": "The bell frame is empty. The rope was untied rather than cut. Small boot prints, pine resin, silver filings, and drag marks lead to a maintenance hatch. A torn page from the festival ledger is caught beneath a floorboard. This lead points toward the icehouse and proves that more than one person moved the bell.", "map_section": ""}, {"name": "Nox's Toy Workshop", "hidden": false, "map_id": "", "trigger": "When the party enters the workshop.", "readaloud": "Painted soldiers turn their heads as you enter. A music box plays the Names Carol too slowly, leaving a silence where several names should be. On the workbench, a gift tag fades from a child's name to blank paper.", "description": "Wooden soldiers march in circles, toy reindeer butt against their stalls, and gift tags keep rewriting themselves. The missing clapper is hidden inside a large toy soldier. The gift ledger contains blank spaces where poor families' names were removed. This lead points toward the erased names and Nox's real reason for taking the clapper.", "map_section": ""}, {"name": "The Chapel Choir Loft", "hidden": false, "map_id": "", "trigger": "When the party enters the choir loft.", "readaloud": "Candles burn blue in the choir loft. The hymnals are open to the Names Carol, but some lines have been rewritten in shining silver ink. From below comes the sound of villagers trying to remember the words.", "description": "Sella Marr's sheet music has been altered in silver ink. Several verses now invite the Hollow Carol to take names that nobody speaks. A locked drawer contains letters from Sella's dead husband, although the handwriting changes whenever nobody is looking. This lead points toward Sella and the frozen millpond.", "map_section": ""}, {"name": "The Frozen Millpond", "hidden": false, "map_id": "", "trigger": "When the party reaches the millpond.", "readaloud": "The millpond is a white mirror under the moon. Beneath the ice, dark shapes drift from lantern to lantern, whispering names that almost sound familiar. Fresh drag marks lead toward the old icehouse door.", "description": "Drag marks cross the ice toward the old icehouse. Sorrow shades move beneath the surface, repeating fragments of forgotten names. The ice is thin near the mill wheel, and breaking it may flood the icehouse entrance.", "map_section": ""}, {"name": "The Icehouse Beneath the Millpond", "hidden": false, "map_id": "", "trigger": "When the party enters the icehouse.", "readaloud": "The missing bell hangs in blue darkness, rimed with frost and surrounded by unopened Christmas gifts. Each gift tag is blank. When Sella begins to sing, the ice above you answers with a thousand whispering voices.", "description": "The Yule Bell hangs from old beams above black water. Sella stands before it with the altered carol while the Hollow Carol speaks through cracks in the ice. The erased names must be restored here before midnight.", "map_section": ""}], "encounters": [{"cr": "None", "type": "social", "image": "", "terrain": "The Lantern Inn is crowded and emotional. Edda pressures the party to blame Nox quickly. Nox refuses to endanger Wren. Wren lies badly when asked about the tower key.", "creatures": "", "objective": "Question Nox, Mayor Edda, and Wren; discover that their stories do not agree."}, {"cr": "None", "type": "exploration", "image": "", "terrain": "Icy beams, loose shutters, and a narrow maintenance hatch reward careful movement. A fall causes embarrassment and minor damage rather than death unless the party acts recklessly.", "creatures": "", "objective": "Search the bell tower, follow the drag marks, and find the torn ledger page."}, {"cr": "1 and 1/4", "type": "combat", "image": "", "terrain": "Shelves, toy trains, wrapping paper, and rolling ornaments create difficult terrain. The toys protect the ledger and clapper but stop fighting if the party speaks an erased family name aloud.", "creatures": "2 animated armor as large toy soldiers,2 flying swords as wooden sabers", "objective": "Stop the animated toys from destroying the gift ledger and recover the hidden clapper."}, {"cr": "None", "type": "puzzle", "image": "", "terrain": "The names can be found through the workshop ledger, chapel records, Pippa's gift tag, and interviews with older villagers. No single clue is required; any two sources reveal enough names to repair the ritual.", "creatures": "", "objective": "Compare the gift tags, festival ledger, and altered carol to identify the erased family names."}, {"cr": "1/2 and 1", "type": "combat", "image": "", "terrain": "Thin ice, lantern light, and the mill wheel shape the fight. The shades avoid bright light and try to separate party members by whispering familiar names. Combat can be avoided by singing the correct Names Carol or speaking erased names with respect.", "creatures": "3 shadows as sorrow shades,1 specter as the voice of the Hollow Carol", "objective": "Cross the frozen millpond and reach the icehouse before the sorrow shades break through the ice."}, {"cr": "1", "type": "social", "image": "", "terrain": "The bell, black water, hanging gifts, and cracking ice surround the ritual. Fighting can drive the spirit back, but only restoring the names and paying the chosen cost can repair the bargain.", "creatures": "The Hollow Carol, represented by a specter if combat begins", "objective": "Persuade Sella to stop singing, confront Mayor Edda's secret, negotiate with the Hollow Carol, and complete the midnight ritual."}], "cover_image": "b9544048-5add-48bf-b465-24cd339c5bb0/cover/70cd0612-02c0-4997-a35e-f8d121bdeac0.webp"}, "length": "One-shot", "shared": false, "stakes": "If the party fails, parents will forget their children, spouses will become strangers, and the village will abandon the Lantern Procession. The Hollow Carol will leave with the Yule Bell and return each Christmas Eve to collect more names.", "status": "ready", "premise": "On Christmas Eve, Brindleford's enchanted Yule Bell vanishes before the midnight procession, and the party must recover it before the town forgets the names of the people it loves.", "rewards": "The village offers 400 gold pieces from the festival purse, a carved toy soldier for each party member, and the Evergreen Lantern, an uncommon wondrous item. While lit, the lantern sheds warm light in a 20-foot radius. Once each dawn, a creature holding it can use an action to give allies within 10 feet advantage on saving throws against being frightened for 1 minute. If the party spends the charity silver to repair the bell, the gold reward is reduced to 100 gold pieces.", "setting": "Brindleford, a snowbound farming and toy-making village preparing for its Christmas Eve Lantern Procession.", "hook_alt": "A young caroler named Pippa begs the party for help because her father's name has vanished from her gift tag, and when she tries to picture his face, she sees only falling snow.", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "checklist": {"twists": true, "consequence": true, "real_choice": true, "three_leads": true, "win_and_lose": true, "npcs_want_and_lie": true}, "level_max": 5, "level_min": 3, "shared_at": null, "structure": "node-based", "created_at": "2026-12-06T05:34:10.38028+00:00", "party_size": 4, "updated_at": "2026-12-06T17:49:31.962125+00:00", "visibility": {"hook": "player", "npcs": "dm", "tone": "player", "blurb": "player", "title": "player", "climax": "dm", "length": "player", "quests": "dm", "stakes": "dm", "status": "dm", "endings": "dm", "premise": "player", "rewards": "dm", "secrets": "dm", "setting": "player", "hook_alt": "player", "level_max": "player", "level_min": "player", "locations": "dm", "structure": "dm", "encounters": "dm", "party_size": "player", "progression": "dm", "start_level": "player", "players_know": "player", "villain_goal": "dm", "villain_name": "dm", "villain_plan": "dm", "dm_background": "dm", "villain_motive": "dm", "failure_condition": "dm"}, "campaign_id": null, "progression": "Use milestone progression. Award a milestone when the party recovers the bell and clapper, and another when the midnight ritual is resolved. In a one-shot, the party levels up after the adventure if the DM wants the consequence to carry into the next story.", "start_level": 3, "players_know": "The Yule Bell must ring at midnight while the village sings the Names Carol. Local tradition says the ritual protects Brindleford from the Hollow Carol, a spirit that steals forgotten names. Nox Brindle is the first suspect. The party has until midnight, and three places need investigation: the bell tower, Nox's toy workshop, and the chapel choir loft. They may investigate in any order.", "villain_goal": "Claim every name in Brindleford, silence the Yule Bell forever, and turn the Lantern Procession into a silent march of people who no longer remember why they gathered.", "villain_name": "The Hollow Carol", "villain_plan": "Use Sella Marr to alter the Names Carol, hide the Yule Bell beneath the frozen millpond, and wait until midnight. If the altered carol is sung without the bell, the Hollow Carol will take the names of everyone present. If it obtains the clapper, it will ring the bell backward and claim the whole village at once.", "dm_background": "A century ago, Brindleford's founder, Maren Vale, made a bargain with the Hollow Carol, a grief spirit formed from names that were never spoken aloud. Each Christmas Eve, the village would ring a silver bell engraved with the names of its families and sing those names in the Names Carol. In return, the spirit could claim only names that nobody remembered or spoke. The bargain protected the village, but later members of the Vale family quietly removed the names of poor families, servants, and outsiders from the bell and the festival ledger. They kept the donated silver as a family endowment and allowed those families to be forgotten. Mayor Edda Vale continued the practice and used part of the endowment to expand the festival. This year, the broken bargain gave the Hollow Carol enough power to act. It whispered to choir director Sella Marr in the voice of her dead husband and persuaded her to alter the Names Carol. Sella then convinced young apprentice Wren Tallow to unlock the bell tower, believing they were moving the bell somewhere safe. Nox discovered the plan, removed the bell's clapper, and hid it inside a toy soldier in his workshop so the Hollow Carol could not ring the bell backward and claim every name in Brindleford. Sella and Wren lowered the bell through a maintenance hatch and hid it in the old icehouse beneath the frozen millpond. Nox did not steal the bell. He is protecting Wren and trying to stop the ritual until the erased names are restored.", "villain_motive": "The Hollow Carol is made from grief, neglected graves, unspoken apologies, and people whom the living chose to forget. It believes forgotten people belong to it and that Brindleford broke its bargain first.", "source_story_id": null, "failure_condition": "Midnight arrives before the bell is restored and rung correctly. Nobody has to die for the party to lose. The festival is cancelled, several villagers lose their memories of loved ones, Nox is blamed or exiled, and the Hollow Carol escapes with the bell."}, {"id": "dcdfd782-b8f5-46b2-91c4-74cde3cbfe46", "hook": "The party arrives in Emberford at dusk, hired as road guards or simply passing through, and finds the village green in an uproar. Reeve Aldous Crane has arrested Old Tomas Brann, the gravedigger, because a dead man's ring was found in Tomas's hut and the dead began rising the night Tomas was seen digging after dark. As the party listens, a fresh grave behind the chapel splits open and a zombie claws its way out in front of the whole village.", "tone": "Cozy-creepy beginner mystery with shambling dead, village secrets, and a hopeful ending.", "blurb": "Emberford is a quiet farming village in Valenor, and its dead are supposed to stay buried. For three nights, they have not. Graves open on their own, the newly dead shamble back toward the houses they left, and the caravan carrying the village's winter grain and wages has vanished on the old road. The gravedigger has already been arrested, but the dead keep rising. Three trails lead into the mystery, and the first suspect is not the whole story.", "title": "The Dead of Emberford", "climax": "At the abandoned mill on the mill road, the party finds the hidden caravan wagons and Harlan Voss with the Ember Stone, which is cracked from where he pried it out. Risen dead close in on the mill, drawn by the stone's light. The party must get the stone back, decide how to mend it, and decide what happens to Harlan before dawn. They may fight Harlan and his chained dead, sneak the stone away, persuade him to give it up, or strike a bargain with him. Then the stone must be carried back through the rising dead and set in its socket before dawn.", "fields": {"npcs": [{"name": "Old Tomas Brann", "role": "Gravedigger and first suspect", "knows": "He found the first risen dead three nights ago and has reburied five of them since. He knows the dead rise only from fresh graves, not old ones. He does not know who stole the Ember Stone, but he saw lamplight in the chapel crypt the night the trouble started.", "wants": "Tomas wants to be freed, his name cleared, and his granddaughter kept safe. He has been reburying the risen dead at night and wants the village to know he was protecting them, not robbing them.", "hidden": false, "portrait": "", "description": "A stooped human man in his sixties with mud on his boots, big gentle hands, and a voice worn down to a whisper. He is tired, frightened, and too proud to beg, and he keeps looking toward the inn doorway where his granddaughter waits."}, {"name": "Reeve Aldous Crane", "role": "Reeve of Emberford and the village's law", "knows": "He knows Tomas was seen digging after dark and that a dead man's ring was found in Tomas's hut. He knows the caravan is overdue and that Harlan is a respected trader. He does not know about the Ember Stone or the empty socket.", "wants": "Aldous wants the dead put down, the caravan found, and a culprit named before fear empties the village. He wants something different from the party: a quick, quiet ending with Tomas blamed, not a long investigation that exposes how little the village guard was watching.", "hidden": false, "portrait": "", "description": "A broad human man in a patched wool cloak, carrying a cudgel he has never used. He is blunt, worried, and desperate to look in control. He becomes angry whenever anyone suggests the village's trouble is his fault or that Tomas might be innocent."}, {"name": "Lina Brann", "role": "Tomas's granddaughter", "knows": "She saw Harlan leaving the chapel crypt with a glowing bundle the night the stone vanished, and Harlan threatened her family if she told anyone. She lies at first and says she saw her grandfather digging up graves, because blaming Tomas keeps Harlan from coming after her family. Her lie has a good reason: she is protecting the people she loves from a man who threatened them.", "wants": "Lina wants her grandfather freed and her family kept safe from Harlan's threats.", "hidden": false, "portrait": "", "description": "A brave human girl of twelve with muddy boots, her grandfather's shovel slung over one shoulder. She is quick, stubborn, and watchful, and she goes quiet whenever Harlan's name is mentioned."}, {"name": "Brother Anselm", "role": "Chapel keeper", "knows": "He knows the Ember Stone kept the dead at rest, that its socket is empty, and that the stone was cut from the largest barrow centuries ago. He knows the stone is cracked and that the crack must be sealed with silver before the ward will hold. He does not know who took it, though he remembers Harlan asking strange questions about the crypt's old stones.", "wants": "Anselm wants the Ember Stone returned to its socket, the dead at rest, and the village to forgive him for forgetting to guard the crypt.", "hidden": false, "portrait": "", "description": "A gentle, forgetful old human priest with ink-stained fingers and a habit of talking to the chapel mice. He is embarrassed about the crypt and slow to admit what he does not know."}, {"name": "Harlan Voss", "role": "Caravan master and the real thief", "knows": "He stole the Ember Stone from the chapel crypt, staged the bandit attack, hid the wagons at the old mill, and paid the surviving guards to keep quiet. He knows the stone is cracked and that a collector in Dunmere is waiting for it. He does not believe the dead rising has anything to do with him.", "wants": "Harlan wants to pay his debt, keep his wagons and his family, and leave Emberford at dawn with the stone and the pay-chest. He will bargain, lie, or burn the mill rather than be caught.", "hidden": false, "portrait": "", "description": "A confident human man in a fine traveler's coat that is starting to fray at the cuffs. He is charming, quick with a smile, and frightened underneath it. He talks like a man who has already decided his story and is only waiting for others to believe it."}], "quests": [{"goal": "Find the missing caravan and put down the rising dead.", "giver": "Reeve Aldous Crane", "hidden": false, "reward": "150 gold pieces from the village purse and the gratitude of Emberford.", "completion": "The party follows the caravan's trail to the waystation and the mill, and the dead stop rising before dawn."}, {"goal": "Prove her grandfather Tomas is innocent and find out what really happened the night the dead began to rise.", "giver": "Lina Brann", "hidden": false, "reward": "Lina gives the party her grandfather's silver spade, and Tomas teaches the party the burial prayer, granting advantage on checks to calm or turn the risen dead during the climax.", "completion": "The party discovers the empty socket, the pry bar, or the hidden wagons, and clears Tomas's name in front of the village."}, {"goal": "Restore the Ember Stone to its socket before dawn so the dead can rest.", "giver": "Brother Anselm", "hidden": false, "reward": "Brother Anselm gives the party the Ember Lantern and a potion of healing for each party member.", "completion": "The party recovers the stone, mends or sets it, and places it in the crypt socket before dawn breaks."}, {"goal": "Protect Lina and rebury the risen dead with dignity instead of burning them.", "giver": "Old Tomas Brann", "hidden": false, "reward": "Tomas gives the party his spare set of gravedigger's tools and tells them where the old barrow road leads, a safe route toward Dunmere for the next adventure.", "completion": "The party puts down or lays to rest at least three risen dead without burning the graveyard, and keeps Harlan from harming Lina's family."}], "endings": [{"kind": "victory", "text": "The Ember Stone is mended and set in its socket before dawn. The risen dead collapse gently where they stand, and the villagers carry them back to their graves with dignity. Tomas is freed and cleared in front of the whole village, Lina runs to hug him, and the caravan's grain comes home. Emberford wakes to a quiet graveyard."}, {"kind": "negotiation", "text": "The party strikes a bargain with Harlan. He hands over the stone and the wagons, and the party lets him leave Emberford with his family and a little coin, but without the pay-chest. The ward is restored, the village is saved, and Harlan rides toward Dunmere owing a debt he still cannot pay. The collector is still waiting."}, {"kind": "compromise", "text": "The stone is restored, but the price is visible. Either the winter wages are gone, the stone is set cracked and will fail again within a year, or Harlan has gone free. The dead rest tonight, yet Emberford must live with what saving the village cost."}, {"kind": "retreat", "text": "The party escapes the mill without the stone. Dawn breaks, Harlan is gone with the stone and the pay-chest, and the dead keep rising. Nobody dies, but the villagers barricade themselves in the chapel, and by midday the first families begin leaving Emberford with whatever they can carry."}, {"kind": "tragic", "text": "The mill burns with the caravan's grain inside, or the party is driven off and the stone is lost. Emberford's dead rise night after night, the village is abandoned to the fields and the barrows, and the party carries the news to Dunmere, where a collector is still waiting to buy a stone that no longer belongs to anyone."}], "secrets": [{"text": "Only fresh graves are opening. The old graves in the graveyard and the ancient barrows are undisturbed except for the largest barrow, whose capstone was cracked long ago.", "found": "Search the graveyard or ask Tomas.", "conclusion": "The dead are not being raised by a spell that targets the graveyard. Something that used to keep the newly dead at rest has stopped working."}, {"text": "A dead man's ring was found in Tomas's hut beside a half-written letter, and the grave dirt on his shovel is clean, not freshly turned.", "found": "Search Tomas's hut or earn Tomas's trust.", "conclusion": "Tomas reburied the dead instead of robbing them, and the ring was taken from a corpse he put back to rest."}, {"text": "The chapel crypt holds an empty socket with freshly chipped edges, stone dust on the floor, and a pry bar hidden behind a burial slab.", "found": "Search the crypt or earn Brother Anselm's trust.", "conclusion": "Something was pried out of the crypt three nights ago, the night the dead began to rise."}, {"text": "The caravan's wheel ruts leave the old road and turn toward the mill road, and the waystation shows a broken wheel and scattered grain but no sign of a bandit fight.", "found": "Follow the caravan's trail or search the waystation.", "conclusion": "The caravan was never attacked by bandits. It was diverted on purpose."}, {"text": "Lina saw lamplight in the chapel crypt and a man leaving with a glowing bundle the night the trouble started, and she is frightened whenever Harlan's name is mentioned.", "found": "Earn Lina's trust, notice her fear when Harlan is named, or confront her gently about what she really saw.", "conclusion": "Lina is lying to protect her family from the man who took the stone."}, {"text": "The missing caravan wagons are hidden at the abandoned mill, and the Ember Stone, cracked and glowing weakly, lies in a sack beside Harlan's bedroll.", "found": "Follow the wheel ruts to the mill or track Harlan from the village.", "conclusion": "Harlan staged the bandit attack, stole the Ember Stone, and plans to leave at dawn with the stone and the pay-chest."}], "locations": [{"name": "Emberford Village Green and the Embered Hearth Inn", "hidden": false, "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "trigger": "When the party arrives in Emberford.", "readaloud": "Smoke rises from chimneys into a cold, starless dusk, and every door in Emberford is barred before dark. Villagers cluster around the well in low, frightened voices, and behind the chapel, fresh earth is already heaped beside an open grave.", "description": "Villagers argue in frightened knots around the well while Reeve Aldous guards the storehouse where Tomas is locked up. The inn's common room is the party's base, and the first risen dead may shamble onto the green at dusk. Lina watches from the inn doorway, waiting to see whether the party can be trusted.", "map_section": "region:the-ember-wastes"}, {"name": "The Graveyard and Tomas's Hut", "hidden": false, "map_id": "", "trigger": "When the party enters the graveyard.", "readaloud": "The graveyard smells of turned earth and cold rain. Half a dozen fresh graves gape open, their headstones still leaning where they were set this week, while the old graves beside them lie quiet and untouched.", "description": "Fresh graves stand open and empty, older graves are undisturbed, and drag marks in the damp earth lead from the newest graves toward the village, not away from it. Tomas's hut holds his shovel, a spade, clean grave dirt, and the dead man's ring in a cloth bundle beside a half-written letter. A small pair of boot prints, Lina's, runs from the hut toward the chapel.", "map_section": ""}, {"name": "The Chapel and the Crypt", "hidden": false, "map_id": "", "trigger": "When the party enters the crypt beneath the chapel.", "readaloud": "Candlelight barely reaches the corners of the little chapel, and the air below smells of dust and old flowers. In the crypt, an empty stone socket gapes in the wall like a missing tooth, its edges chipped and bright against the dark.", "description": "The chapel is small, whitewashed, and cold. Beneath it, the crypt holds the empty socket where the Ember Stone rested, its edges freshly chipped, with stone dust on the floor and a dropped pry bar hidden behind a burial slab. Brother Anselm can explain what the stone was and what its absence means, if the party earns his trust.", "map_section": ""}, {"name": "The Old Road and the Waystation", "hidden": false, "map_id": "", "trigger": "When the party follows the caravan's trail to the waystation.", "readaloud": "The old road runs straight and empty between the wheat fields, but the caravan's wheel ruts do not follow it. They turn aside at the waystation, where a broken wheel leans against a roofless wall and scattered grain glints in the mud.", "description": "The caravan's wheel ruts leave the old road and turn toward the mill road instead of continuing toward Dunmere. At the ruined waystation, a broken wagon wheel, scattered grain, and a guard's dropped spear mark where the caravan stopped. The dead guard's corpse has risen as a ghoul and still paces the waystation, guarding nothing.", "map_section": ""}, {"name": "The Barrow Field", "hidden": false, "map_id": "", "trigger": "When the party crosses the barrow field.", "readaloud": "The barrow field rolls away under a grey sky, mound after mound of old grass and older stone. The largest barrow stands open, its capstone split, and fresh footprints in the dew lead from its dark mouth toward Emberford.", "description": "Low grassy mounds stretch across the field where Emberford's oldest dead were buried centuries ago. The dead rise thickest here, drawn toward the village, and the largest barrow is open, its capstone cracked where the Ember Stone was cut from it long ago. The field shows what the village will face every night if the ward is not restored.", "map_section": ""}, {"name": "The Abandoned Mill", "hidden": false, "map_id": "", "trigger": "When the party enters the abandoned mill.", "readaloud": "The old mill leans over the dry millpond, its broken wheel creaking in the wind. Inside, behind a wall of grain sacks, the missing caravan wagons stand in a row, and a pale light glows from a sack beside a bedroll, like a coal that will not go out.", "description": "The mill's wheel is broken and its sails hang still, but fresh wagon tracks lead inside, and the caravan wagons are hidden behind stacked grain sacks. Harlan has chained two zombies by the door as a warning, and oil lanterns hang near the dry grain. The Ember Stone glows weakly in a sack by Harlan's bedroll, cracked down one side.", "map_section": ""}], "world_map": "valenor", "encounters": [{"cr": "None", "type": "social", "image": "", "terrain": "The village green is crowded and frightened. Aldous pressures the party to blame Tomas quickly. Tomas refuses to explain the ring until he believes the party will protect Lina. Lina lies badly when asked what she saw the night the trouble started.", "creatures": "None", "objective": "Question Tomas, Reeve Aldous, and Lina; discover that their stories do not agree."}, {"cr": "1/4", "type": "combat", "image": "", "terrain": "Open graves, headstones, and soft earth create difficult terrain. The zombies shamble toward the nearest living creature and do not use tactics. The fight teaches new players how combat works and ends quickly.", "creatures": "3 zombies", "objective": "Put down the risen dead in the graveyard and learn that only fresh graves are opening."}, {"cr": "1/4", "type": "exploration", "image": "", "terrain": "The crypt is narrow, dark, and dusty. Two skeletons of long-dead chapel guardians rise when the socket is touched. They stop fighting if the party speaks the name of the Ember Stone aloud or returns the pry bar to its hiding place, showing that the crypt's dead are guardians, not enemies.", "creatures": "2 skeletons", "objective": "Search the chapel crypt, find the empty socket and the hidden pry bar, and learn what the Ember Stone was."}, {"cr": "1 and 1/4", "type": "combat", "image": "", "terrain": "The ruined waystation has broken walls, a collapsed roof, and scattered grain. The ghoul, once a caravan guard, hides among the rubble and tries to paralyze one party member before the zombies close in. The encounter can be avoided by approaching quietly and circling the waystation.", "creatures": "1 ghoul, 2 zombies", "objective": "Follow the caravan's trail to the waystation and survive the dead guard."}, {"cr": "1/4 and 2", "type": "combat", "image": "", "terrain": "Low mounds, tall grass, and mist limit sight. The ogre zombie is slow and can be lured away, outrun, or avoided entirely by skirting the largest barrow. The party does not need to fight this encounter; reaching the mill road is the goal.", "creatures": "4 zombies, 1 ogre zombie", "objective": "Cross the barrow field and reach the mill road without being overwhelmed by the rising dead."}, {"cr": "2 and 1/4", "type": "combat", "image": "", "terrain": "The mill is full of dry grain, oil lanterns, and stacked sacks. Harlan keeps two zombies chained by the door as a warning and threatens to drop a lantern into the grain if the party attacks. Fighting can drive him off, but only getting the stone back and returning it to the crypt before dawn can put the dead to rest.", "creatures": "Harlan Voss, represented by a bandit captain, and 2 zombies", "objective": "Confront Harlan Voss at the abandoned mill, recover the Ember Stone, and decide what happens to him and the caravan's goods."}], "cover_image": "b9544048-5add-48bf-b465-24cd339c5bb0/cover/3e1fe643-9c7c-4bf8-9f70-d3d023c246d8.webp"}, "length": "", "shared": false, "stakes": "If the party fails, the dead will keep rising every night, Emberford will have to abandon its homes and its graveyard, and the village's winter grain and wages will be gone with Harlan. The Ember Stone will be sold in Dunmere, and the dead of Emberford will never rest.", "status": "ready", "premise": "In the farming village of Emberford, the dead have begun climbing out of their graves, the autumn caravan is two days overdue, and the party must find what is raising the dead before dawn breaks on the third night.", "rewards": "The village offers 150 gold pieces from the village purse and a potion of healing for each party member. Brother Anselm gives the party the Ember Lantern, an uncommon wondrous item. While lit, the lantern sheds warm light in a 20-foot radius. Once each dawn, a creature holding it can use an action to give allies within 10 feet advantage on saving throws against being frightened for 1 minute. If the party spends the caravan's pay-chest silver to mend the Ember Stone, the gold reward is reduced to 50 gold pieces, because the village must make up the lost wages.", "setting": "Emberford, a small farming village in Valenor, surrounded by wheat fields, an old barrow field, and the mill road.", "hook_alt": "A frightened girl named Lina Brann begs the party for help because her grandfather, the gravedigger, has been locked in the village storehouse and the dead keep rising anyway. She says her grandfather is innocent, but she will not say what she saw the night the trouble started.", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "checklist": {"twists": false, "consequence": false, "real_choice": false, "three_leads": false, "win_and_lose": false, "npcs_want_and_lie": false}, "level_max": 3, "level_min": 1, "shared_at": null, "structure": "node-based", "created_at": "2026-12-08T19:05:53.69132+00:00", "party_size": 4, "updated_at": "2026-12-09T01:05:07.664712+00:00", "visibility": {"hook": "player", "npcs": "dm", "tone": "dm", "blurb": "player", "title": "player", "climax": "dm", "length": "dm", "quests": "dm", "stakes": "dm", "status": "dm", "endings": "dm", "premise": "player", "rewards": "dm", "secrets": "dm", "setting": "dm", "hook_alt": "player", "level_max": "dm", "level_min": "dm", "locations": "dm", "structure": "dm", "encounters": "dm", "party_size": "dm", "progression": "dm", "start_level": "dm", "players_know": "player", "villain_goal": "dm", "villain_name": "dm", "villain_plan": "dm", "dm_background": "dm", "villain_motive": "dm", "failure_condition": "dm"}, "campaign_id": null, "progression": "Use milestone progression. Award a milestone, reaching level 2, when the party discovers the middle twist: that the dead rise because the Ember Stone was stolen, not because of Tomas. Award another milestone, reaching level 3, when the ward is restored or the adventure ends. In a one-shot, the party levels up after the adventure if the DM wants the consequence to carry into the next story.", "start_level": 1, "players_know": "The dead have been rising for three nights. The autumn caravan, carrying winter grain and the village's wages, is two days overdue and was last seen on the old road. Old Tomas Brann is the first suspect. The party has until dawn, when the caravan master was expected to leave the district for good, and three places need investigation: the graveyard, the chapel crypt, and the old road where the caravan vanished. They may investigate in any order.", "villain_goal": "Sell the Ember Stone to a collector in Dunmere, pay off his debt, and disappear with the caravan's pay-chest before Emberford learns the stone is gone.", "villain_name": "Harlan Voss", "villain_plan": "Keep the wagons hidden at the old mill, let the village blame Tomas for the rising dead, and slip away at dawn with the stone and the pay-chest. If the party finds the mill, he will offer them a bargain, and if they refuse, he will set the mill alight with the caravan's grain inside rather than be caught.", "dm_background": "Centuries ago, the founders of Emberford cut a pale, warm-glowing stone, the Ember Stone, from the old barrow field and set it in a socket beneath the chapel. As long as the stone rested in its socket, the dead of Emberford slept undisturbed. The stone was never magic the village talked about; it was simply the reason the graveyard was quiet, and most villagers had forgotten it existed. Three nights ago, Harlan Voss, master of the autumn caravan, pried the Ember Stone out of its socket and stole it. Harlan owes a large debt to a moneylender in the city of Dunmere, and a collector there offered him enough coin for the stone to clear the debt and keep his wagons, his house, and his family. Harlan learned the stone's value from a tomb-robber's tale and its hiding place from a careless remark by the chapel keeper. He took it during the caravan's last stop in Emberford, while the village was busy loading grain. The night the stone left the crypt, the dead began to rise. They are not commanded by anyone. They are simply dead who can no longer rest, and they shamble toward the warmth and light of the living because that is all they remember wanting. One of the caravan guards died of fright on the old road when the first dead rose near the waystation, and his corpse rose as a ghoul. Harlan staged the caravan's disappearance to cover the theft. He told the village that bandits attacked the caravan on the old road, hid the wagons at the abandoned mill on the mill road, and paid off the two surviving guards to keep quiet. He plans to slip away with the stone and the caravan's pay-chest at dawn, before anyone connects the empty socket to the rising dead. Old Tomas Brann, the gravedigger, found the first risen dead and has spent the last three nights quietly reburying them so the village would not panic. The dead man's ring in his hut belonged to a corpse Tomas reburied, not one he robbed. Tomas's granddaughter Lina saw Harlan leaving the chapel crypt with a glowing bundle the night the stone vanished, and Harlan threatened her family if she told anyone. Lina is lying to protect her grandfather and herself. Reeve Aldous Crane does not know about the theft. He wants a culprit quickly, before fear empties the village, and Tomas is the easiest answer.", "villain_motive": "Harlan is a proud man who fell into debt after two bad harvests and a wrecked wagon. He believes the stone is a forgotten rock nobody will miss, that the dead rising is a coincidence he did not cause, and that one theft is a fair price for keeping his family from ruin.", "source_story_id": null, "failure_condition": "Dawn arrives with the Ember Stone still missing from its socket. Nobody has to die for the party to lose. Harlan escapes with the stone and the pay-chest, the dead keep rising, and the village must evacuate to the chapel or abandon Emberford altogether."}, {"id": "013b6a26-6b4e-4987-8e34-306968d97a9c", "hook": "The party is summoned to a candlelit back room above a Valenor gambling house, where a patron calling herself Lady Ilara Venn offers them a fortune: break into the Gilded Hollow, the vault beneath the Exchange of Nine Coins, and steal the sealed strongbox marked with nine coins. She provides the plan, the crew contacts, and half the payment up front. The job is set for the night of the Grand Audit, when the Exchange's guards are thinnest and its wards are briefly recalibrated.", "tone": "Caper heist with magical defenses, double-crosses, and a tense escape; clever and suspenseful, with room for humor and betrayal.", "blurb": "In the river-city of Valenor, where merchant princes lock their fortunes behind spell and steel, a patron offers the party a fortune to crack the Gilded Hollow, the vault beneath the Exchange of Nine Coins. The plan is clean, the crew is ready, and the vault's defenses are older and cleverer than anyone admitted. Three trails lead into the job, but the first suspect is not the whole story.", "title": "The Gilded Hollow", "climax": "In the lower chamber of the Gilded Hollow, the vault's defenses turn on the crew, the strongbox springs open to reveal marked coin, and Ilara steps out of the dark to take the Ledger of Nine Debts. The party must decide in that moment whether to stop her, help her, take the ledger for themselves, destroy it, or hand it to the watch. They may fight her hired blades, outwit the vault's guardians, negotiate with her, expose the ledger to the Exchange, or slip away with the truth and leave the coin behind.", "fields": {"npcs": [{"name": "Lady Ilara Venn", "role": "Patron of the heist", "knows": "She knows the ledger lies in the lower chamber, the strongbox is a decoy of marked coin, and the vault's defenses will turn on anyone who opens the chamber. She does not tell the party any of this.", "wants": "Ilara wants the Ledger of Nine Debts and revenge on the merchant princes who destroyed her father's house. She wants something different from the party: she wants them to take the blame while she takes the ledger.", "hidden": false, "portrait": "", "description": "A poised human woman in dark green velvet, with a calm voice and a habit of answering questions with better questions. She is generous with coin and careful with the truth."}, {"name": "Old Fenwick", "role": "Warden of the Gilded Hollow and first suspect", "knows": "He knows the ward diagrams, the failing wards, and the existence of the lower chamber. He does not know Ilara's plan or that the strongbox is a decoy.", "wants": "Fenwick wants to keep his post, warn the Exchange that the wards are failing, and retire without disgrace.", "hidden": false, "portrait": "", "description": "A stooped elderly human with ink-stained cuffs, a trembling hand, and a habit of muttering ward formulas under his breath. He is frightened, honest, and loyal to a fault."}, {"name": "Marlow Quill", "role": "Fence and crew contact", "knows": "He once worked for Aldric Kess and recognizes the name Venn, but he keeps quiet because Ilara pays him to. He lies when asked about Ilara's past, and his lie has a good reason: he is afraid Ilara will have him killed if he talks, and he is protecting his family as well as himself.", "wants": "Marlow wants his fee, a clean cut of the job, and no trouble with the watch.", "hidden": false, "portrait": "", "description": "A sly halfling with quick fingers, a louder laugh than the room requires, and a habit of counting coins when he is nervous. He is charming, cautious, and loyal to whoever pays last."}, {"name": "Ser Bram Hollis", "role": "Captain of the night watch", "knows": "He suspects Fenwick because he has seen the warden copying ward diagrams. He does not know about Ilara, the ledger, or the lower chamber.", "wants": "Bram wants to catch the thief before the Grand Audit, protect the Exchange, and prove the watch is not corrupt.", "hidden": false, "portrait": "", "description": "A broad-shouldered human veteran in a watch captain's cloak, blunt, suspicious, and fair when given proof. He trusts procedure more than people."}, {"name": "Tam Orrin", "role": "Nervous vault clerk", "knows": "He knows the ward reset schedule, the guards' rotation, and that someone inside the Exchange has been asking about the lower chamber. He does not know who Ilara is.", "wants": "Tam wants to stop the theft before it happens, keep his job, and not be the one blamed when something goes wrong.", "hidden": false, "portrait": "", "description": "A young human clerk with ink on his sleeves and a habit of looking over his shoulder. He is earnest, frightened, and braver than he looks."}], "quests": [{"goal": "Break into the Gilded Hollow and steal the strongbox marked with nine coins.", "giver": "Lady Ilara Venn", "hidden": false, "reward": "1,000 gold pieces from Ilara, although the marked coin inside makes the payment dangerous to spend.", "completion": "The party enters the vault and takes the strongbox before the Grand Audit ends."}, {"goal": "Scout the Exchange and learn who is planning a theft before the night of the Grand Audit.", "giver": "Tam Orrin", "hidden": false, "reward": "Tam gives the party the ward reset schedule and a key to the clerks' stairwell.", "completion": "The party learns the guards' rotation, the ward reset schedule, or the existence of the lower chamber."}, {"goal": "Prove Fenwick is not the thief and warn the Exchange that the vault's wards are failing.", "giver": "Old Fenwick", "hidden": false, "reward": "Fenwick teaches the party the ward-key, Aldric Kess's name, which calms the vault's guardians.", "completion": "The party finds the unsent warnings, the ward diagrams, or the lower chamber, and shows Bram Hollis that Fenwick was trying to help."}, {"goal": "Decide what to do with the truth about Ilara once the party learns who she really is.", "giver": "Marlow Quill", "hidden": false, "reward": "Marlow offers the party a share of his fee and a permanent fence contact in Valenor if they survive the job.", "completion": "The party confronts Ilara, exposes her, helps her, or takes the ledger for themselves in the lower chamber."}], "endings": [{"kind": "victory", "text": "The party escapes through the river sluice with the ledger's fate decided on their own terms. Fenwick is cleared, Bram Hollis has the truth, and the Gilded Hollow stands open and empty behind them. Valenor will remember the night someone robbed the unrobbable vault."}, {"kind": "negotiation", "text": "The party strikes a bargain with Ilara in the lower chamber. She takes the ledger but agrees to spare the innocent, pay the crew in clean coin, and leave Valenor's poor out of her revenge. The merchant princes will pay for their crimes, but the party has helped put a blackmailer in power."}, {"kind": "compromise", "text": "The job succeeds, but the price is visible. Either the party keeps the marked coin and must launder it slowly, Fenwick loses his post despite his innocence, or Ilara escapes with a copy of the ledger's pages. The vault is robbed, yet Valenor must live with what the robbery cost."}, {"kind": "retreat", "text": "The party slips out through the sluice without the strongbox or the ledger. Nobody dies, but the alarm is raised, the watch issues warrants in their names, Ilara vanishes with the ledger, and the crew is blamed for a theft they never finished."}, {"kind": "tragic", "text": "The vault seals with the party inside, or Ilara leaves them to the watch while she walks away with the ledger. The crew is arrested, the marked coin is traced back to them, and Valenor's merchant princes learn that their secrets are now owned by a woman who has nothing left to lose."}], "secrets": [{"text": "The strongbox marked with nine coins is filled with marked coin that the Exchange can trace to anyone who spends it.", "found": "Inspect the coin through Marlow Quill, or search Fenwick's maintenance logs.", "conclusion": "The strongbox is a decoy, and the real prize lies elsewhere."}, {"text": "Fenwick's ward diagrams show a lower chamber beneath the vault that appears on no public map.", "found": "Search Fenwick's office or earn his trust.", "conclusion": "The vault hides something more valuable than coin, and Fenwick was studying the wards to warn the Exchange, not to rob it."}, {"text": "Marlow Quill once worked for Aldric Kess, the merchant prince who built the Gilded Hollow, and he recognizes the name Venn.", "found": "Search Marlow's hidden ledger or earn his trust.", "conclusion": "Ilara is connected to Aldric Kess and is not the merchant she claims to be."}, {"text": "The vault's wards were designed to turn inward and seal the vault when the lower chamber is opened without Aldric's key.", "found": "Study the ward diagrams with Tam's knowledge of the reset schedule.", "conclusion": "The plan will go wrong halfway through, and whoever opens the chamber is meant to be trapped or blamed."}, {"text": "Ser Bram Hollis suspects Fenwick because he has seen the warden copying ward diagrams, but Fenwick's copies are warnings he was too frightened to send.", "found": "Interview Bram, follow Fenwick, or read the unsent warnings in his office.", "conclusion": "The first suspect, Fenwick, is innocent, and the real thief is using the suspicion against him."}, {"text": "The Ledger of Nine Debts records the bribes, forgeries, and broken oaths of Valenor's merchant princes, and Ilara Venn is Aldric Kess's daughter, come to reclaim it.", "found": "Open the lower chamber, confront Ilara, or piece together Marlow's ledger and the ward diagrams.", "conclusion": "Ilara's true goal is revenge and blackmail, not coin, and the crew was hired to take the blame."}], "locations": [{"name": "The Gambling House Back Room", "hidden": false, "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "trigger": "When the party meets Lady Ilara Venn.", "readaloud": "Candlelight catches the gold rings on the patron's fingers as she spreads a map of the Exchange across the table. Below, dice rattle and coins change hands, but up here the room is quiet, and every word she says sounds like it has been rehearsed.", "description": "A candlelit room above the gambling house where Lady Ilara Venn lays out the job. Maps of the Exchange, a list of crew contacts, and a velvet purse of advance coin sit on the table. Ilara is calm, generous, and careful never to say what is actually inside the strongbox.", "map_section": "region:the-shattered-bay"}, {"name": "The Exchange of Nine Coins", "hidden": false, "map_id": "", "trigger": "When the party enters the Exchange during business hours.", "readaloud": "The Exchange smells of ink, brass polish, and nervous sweat. Clerks hurry between counting tables while guards watch the vault door, and above it all hangs a brass scale the size of a wagon, its pans swaying gently though no one is touching it.", "description": "A marble hall of counting tables, clerks, and armed guards, where merchants argue over rates beneath a great brass scale. The vault door stands at the back, flanked by ward-stones and a roster of the night watch. This lead points toward the guards' rotation and the Grand Audit.", "map_section": ""}, {"name": "The Warden's Office and Ward Diagrams", "hidden": false, "map_id": "", "trigger": "When the party searches Fenwick's office.", "readaloud": "The warden's office is a paper maze of ward diagrams pinned over older diagrams, each one corrected in a shakier hand than the last. One sheet shows a chamber beneath the vault that no map of the Exchange admits exists.", "description": "Old Fenwick's cramped office is stacked with ward diagrams, maintenance logs, and half-finished warnings he never sent. The diagrams show the vault's defenses and a lower chamber that does not appear on any public map. This lead points toward the hidden chamber and Fenwick's innocence.", "map_section": ""}, {"name": "Marlow Quill's Fence Shop", "hidden": false, "map_id": "", "trigger": "When the party visits Marlow Quill to buy tools or ask questions.", "readaloud": "The fence shop smells of old leather and lamp oil. Marlow Quill counts coins without looking at them, and every drawer in the place has a false bottom. When you mention the name Venn, his hands stop moving for exactly one heartbeat too long.", "description": "A cluttered shop of second-hand goods, false-bottomed chests, and quiet customers. Marlow sells the party tools for the job and knows more about Ilara than he admits. A hidden ledger of his own records his old work for Aldric Kess. This lead points toward Ilara's true identity.", "map_section": ""}, {"name": "The Gilded Hollow Vault", "hidden": false, "map_id": "", "trigger": "When the party enters the vault.", "readaloud": "The vault is silent in a way that feels deliberate, as if the stone itself is listening. Strongboxes line the walls like sleeping animals, and the one marked with nine coins waits in the center of the room, lit by a single shaft of cold light.", "description": "A hall of strongboxes behind a door of spell and steel, guarded by animated suits of armor and a floor that remembers every footstep. The strongbox marked with nine coins sits in plain sight. The vault's wards turn inward the moment the lower chamber is opened, sealing doors and waking guardians. This is where the plan goes wrong.", "map_section": ""}, {"name": "The Lower Chamber and the River Sluice", "hidden": false, "map_id": "", "trigger": "When the party descends into the lower chamber.", "readaloud": "Black water laps against the lectern where the ledger waits, its cover stamped with nine coins. Behind you, the vault door grinds shut. Ahead, the rusted sluice gate groans toward the river, and the water begins to rise.", "description": "A flooded lower chamber beneath the vault holds the Ledger of Nine Debts on a stone lectern, surrounded by black water and the vault's oldest guardians. A rusted sluice gate leads out to the river, but opening it floods the chamber and drowns the ledger if the party is careless. This is where the final choice is made.", "map_section": ""}], "world_map": "valenor", "encounters": [{"cr": "None", "type": "social", "image": "", "terrain": "The gambling house back room is quiet and private. Ilara deflects questions about the strongbox's contents. Marlow offers tools at a steep price. Tam's warning note may arrive during the meeting.", "creatures": "", "objective": "Negotiate the job with Ilara, meet the crew contacts, and decide which of the three leads to follow first."}, {"cr": "1/8", "type": "exploration", "image": "", "terrain": "Counting tables, crowds of merchants, and the great brass scale provide cover and distraction. The guards can be bribed, distracted, or avoided entirely. A raised alarm brings Ser Bram Hollis, a veteran, to investigate.", "creatures": "4 guards", "objective": "Scout the Exchange, learn the guards' rotation, and find a way past the street-level watch."}, {"cr": "None", "type": "puzzle", "image": "", "terrain": "The diagrams, maintenance logs, and Tam's knowledge of the reset schedule each reveal part of the answer. Any two sources are enough to open the vault safely. A wrong guess wakes the ward-stones and alerts the watch.", "creatures": "", "objective": "Study Fenwick's ward diagrams and find a way through the vault's magical defenses without triggering them."}, {"cr": "1 and 4", "type": "combat", "image": "", "terrain": "Strongboxes, narrow aisles, and a floor that remembers footsteps limit movement. The guardians protect the lower chamber and stop fighting if the party retreats from it or speaks Aldric Kess's name, which Fenwick's diagrams record as a ward-key.", "creatures": "2 animated armor,1 helmed horror", "objective": "Survive the vault's defenses turning inward when the lower chamber is opened."}, {"cr": "3, 1/2, and 1", "type": "combat", "image": "", "terrain": "The vault door, the stairwell, and the sluice passage shape the fight. The doppelganger tries to sow confusion by mimicking a party member. The fight can be avoided by exposing the blades to Ser Bram Hollis or by slipping out through the sluice before they arrive.", "creatures": "1 doppelganger disguised as a guard,2 thugs,1 spy", "objective": "Hold the vault entrance while Ilara's hired blades try to seal the party inside."}, {"cr": "6 and 3", "type": "social", "image": "", "terrain": "Black water, the stone lectern, and the rising sluice water surround the choice. Fighting can drive Ilara back, but only a decision about the ledger ends the job. The party may stop her, help her, take the ledger, destroy it, or hand it to the watch.", "creatures": "Lady Ilara Venn,1 veteran", "objective": "Confront Ilara in the lower chamber and decide the fate of the Ledger of Nine Debts."}], "cover_image": "b9544048-5add-48bf-b465-24cd339c5bb0/cover/814be4c5-c190-4588-9897-a6185784e084.webp"}, "length": "One-shot", "shared": false, "stakes": "If the party fails, they will be blamed for the theft of the Exchange's coin, hunted by the city watch, and marked as thieves across Valenor. If Ilara succeeds, she will hold the secrets of every merchant prince in the city, and Valenor's trade will bend to blackmail. If the ledger is destroyed or exposed, the city's ruling families may fall, and the chaos that follows will hurt the poor of Valenor first.", "status": "ready", "premise": "A patron hires the party to rob the most warded vault in Valenor, but halfway through the job the vault's defenses turn on the crew, and the thing they were hired to steal was never the real prize.", "rewards": "If the party completes the job as hired and delivers the strongbox, Ilara pays 1,000 gold pieces, although the marked coin inside makes the payment dangerous to spend. If the party exposes Ilara or returns the ledger to the Exchange, the Exchange pays 600 gold pieces and grants the party a writ of pardon for the break-in. The vault also holds the Key of Nine Doors, an uncommon wondrous item. Once per day, a creature holding it can use an action to unlock one nonmagical lock or suppress one magical ward for 1 minute. If the party keeps the ledger, they gain leverage over Valenor's merchant princes instead of gold.", "setting": "Valenor, a river-city of merchant princes, coin-houses, and warded vaults, where the Exchange of Nine Coins rules trade and the Gilded Hollow holds the fortunes of the city's richest families.", "hook_alt": "A nervous vault clerk named Tam Orrin slips the party a folded note in a market crowd: the Gilded Hollow's wards are about to be reset, someone inside the Exchange is planning a theft, and he will pay for anyone willing to find out who before the night of the Grand Audit.", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "checklist": {"twists": false, "consequence": false, "real_choice": false, "three_leads": false, "win_and_lose": false, "npcs_want_and_lie": false}, "level_max": 7, "level_min": 4, "shared_at": null, "structure": "node-based", "created_at": "2026-12-08T19:27:30.203866+00:00", "party_size": 4, "updated_at": "2026-12-09T01:04:31.98187+00:00", "visibility": {"hook": "player", "npcs": "dm", "tone": "dm", "blurb": "player", "title": "dm", "climax": "dm", "length": "dm", "quests": "dm", "stakes": "dm", "status": "dm", "endings": "dm", "premise": "dm", "rewards": "dm", "secrets": "dm", "setting": "dm", "hook_alt": "player", "level_max": "dm", "level_min": "dm", "locations": "dm", "structure": "dm", "encounters": "dm", "party_size": "dm", "progression": "dm", "start_level": "dm", "players_know": "player", "villain_goal": "dm", "villain_name": "dm", "villain_plan": "dm", "dm_background": "dm", "villain_motive": "dm", "failure_condition": "dm"}, "campaign_id": null, "progression": "Use milestone progression. Award a milestone when the party breaches the vault and survives the defenses turning, and another when the job's true outcome is resolved. In a one-shot, the party levels up after the adventure if the DM wants the consequence to carry into the next story.", "start_level": 4, "players_know": "The Gilded Hollow lies beneath the Exchange of Nine Coins and holds a sealed strongbox marked with nine coins. The patron, Lady Ilara Venn, promises 1,000 gold pieces on delivery, half up front. The plan has three parts to arrange before the night of the Grand Audit: a way past the street-level guards, a way through the vault's magical wards, and a way out through the old river sluice. They may investigate in any order.", "villain_goal": "Recover the Ledger of Nine Debts from the lower chamber of the Gilded Hollow and use it to blackmail or ruin the merchant princes who destroyed her father's house.", "villain_name": "Lady Ilara Venn", "villain_plan": "Hire the party as a disposable crew to open the vault, let them take the decoy strongbox of marked coin, trigger the vault's inward-turning defenses so the crew is trapped or blamed, and slip into the lower chamber herself to take the ledger while the Exchange hunts the wrong thieves.", "dm_background": "Twenty years ago, the merchant prince Aldric Kess built the Gilded Hollow to hold more than coin. Beneath the strongboxes, in a sealed lower chamber, lies the Ledger of Nine Debts, a book that records every bribe, forgery, and broken oath the merchant princes of Valenor used to build their fortunes. Aldric died before he could use it, and the ledger has slept under the vault ever since. Lady Ilara Venn is not a merchant at all. She is Aldric's daughter, raised in exile after the other princes seized her father's house, and she has spent years posing as a patron to hire crews to steal the ledger, not the strongbox. The strongbox is a decoy, filled with marked coin that the Exchange can trace. The real plan is this: the crew opens the vault, the vault's defenses turn inward as they always do when the lower chamber is breached, and Ilara walks away with the ledger while the crew takes the blame for a theft of coin they never truly committed. The vault's wards were designed by Aldric himself, and they were built to betray anyone who opens the lower chamber without his blood or his key. The night watch captain, Ser Bram Hollis, suspects a theft is coming, but he believes the thief is the vault's own warden, Old Fenwick, because Fenwick has been seen copying ward diagrams. Fenwick is innocent. He has been copying the diagrams to warn the Exchange that the wards are failing, and he has been too frightened of losing his post to say so plainly. The crew's inside contact, the fence called Marlow Quill, knows more than he admits: he once worked for Aldric and recognizes Ilara's name, but he is keeping quiet because Ilara is paying him to.", "villain_motive": "Ilara watched her father's house fall to men who bribed, forged, and lied their way into his fortune, and she believes the ledger is the only weapon that can make them pay. She is willing to sacrifice a crew of strangers to get it, because she has already lost everything once.", "source_story_id": null, "failure_condition": "The vault seals with the party inside, the alarm is raised before the crew escapes, or Ilara leaves with the ledger while the party takes the blame. Nobody has to die for the party to lose. The crew is arrested, the marked coin is traced back to them, Ilara vanishes, and the ledger becomes her weapon."}, {"id": "d3a27dd7-2997-4fb7-92fd-97a62451a921", "hook": "The party is hired at the Dunmere supply depot to escort a wagon convoy of grain, arrows, and medicine along the Ashen Road to Ashenford, where the garrison is besieged and running out of everything. Before the convoy leaves, the depot commander arrests Quartermaster Sergeant Brenna Kade for selling the previous convoy's supplies to the enemy, and begs the party to find the truth on the road, because without supplies the front falls in three days.", "tone": "Grounded heroic war adventure with intrigue, hard choices, and a hopeful ending earned through sacrifice.", "blurb": "War has come to Valenor's Grey Marches. The border town of Ashenford holds the last pass into the kingdom, and its garrison is down to three days of food, arrows, and bandages. The party has been hired to escort a supply convoy along the Ashen Road and keep the front alive. But the quartermaster accused of selling the last convoy's supplies swears she is innocent, three trails lead into the truth, and the first suspect is not the whole story.", "title": "The Ashen Road", "climax": "At Crowsnest Fort, the party finds the Treaty of Crowsnest and Hale's letters, and must choose how to use them. General Varr offers a ceasefire in exchange for the treaty, because Hale plans to betray her next. Captain Rook arrives with loyal soldiers to burn the evidence and kill the witnesses. The party must get the proof to Ashenford, decide whether to trust Varr's ceasefire, and choose what the truth will cost before Hale's relief army arrives and rewrites the story.", "fields": {"npcs": [{"name": "Quartermaster Sergeant Brenna Kade", "role": "Quartermaster of the Dunmere depot and first suspect", "knows": "She diverted grain and medicine to the Millbrook refugees. She knows the forged ledger pages are not in her handwriting. She does not know who framed her, but she saw Captain Rook's men near the depot stores on the night of the ambush.", "wants": "Brenna wants the refugees in Millbrook protected, the real saboteur caught, and the convoy to reach Ashenford. She wants her name cleared, but not at the cost of the people she fed.", "hidden": false, "portrait": "", "description": "A broad-shouldered human woman in a patched uniform with ink-stained hands and a steady, exhausted stare. She is blunt, loyal, and refuses to defend herself if defending herself would endanger someone else."}, {"name": "Captain Anselm Rook", "role": "Supply officer and Hale's agent inside the army", "knows": "He arranged the ambush, forged the ledgers, and feeds troop positions to the enemy. He knows Hale's plan and the Treaty of Crowsnest exists. He does not know that Varr has kept her own copies of their letters.", "wants": "Rook wants Brenna convicted quickly, the convoy delayed or destroyed, and the evidence at Crowsnest burned before anyone reads it. He wants something different from the party: a quiet failure he can blame on the enemy.", "hidden": false, "portrait": "", "description": "A polished human officer with a neat beard, a hawk seal ring, and a manner that is always reasonable and always in a hurry. He is charming to superiors, cold to subordinates, and quick to call for a trial before anyone can ask questions."}, {"name": "Tomas Wren", "role": "Miller of Millbrook", "knows": "He hides the refugees Brenna fed. He saw the ambush from the hills and knows the attackers were led by a Valenor officer, not an enemy scout. He lies at first and says the mill is empty, because telling the truth would put the refugees, Brenna, and his own family in danger. His lie has a good reason: he is protecting people who have nowhere else to go.", "wants": "Tomas wants the refugees in his mill kept safe and fed, and the enemy garrison kept away from his door. He wants the war to pass his village by.", "hidden": false, "portrait": "", "description": "An elderly human man with flour-white hair, a stooped back, and hands that never stop moving. He is warm to strangers until they ask about the mill, and then he becomes a wall."}, {"name": "Lady Maren Sol", "role": "Commander of the Ashenford garrison", "knows": "She knows the enemy has always known her patrol routes and guard changes. She knows her garrison has three days of food left. She does not know about the treaty or Hale's plan.", "wants": "Maren wants the convoy's supplies for her soldiers, the gates held, and Ashenford standing when the relief army arrives. She wants something different from the party: victory at the wall, not justice in the capital, and she will argue against any plan that risks the town for the sake of exposing a conspiracy.", "hidden": false, "portrait": "", "description": "A stern human woman in a dented breastplate with a scar across one cheek and a voice worn hoarse from giving orders. She is fair, exhausted, and unwilling to spend a single sack of grain on anything but holding the wall."}, {"name": "General Ysolde Varr", "role": "Commander of the Thornvale host", "knows": "She signed the Treaty of Crowsnest with Hale. She knows Rook is Hale's agent and has been sabotaging Valenor's supplies. She knows Hale plans to arrive with a relief army and claim the regency, and she knows that once he has it, he will not need her alive.", "wants": "Varr wants the Grey Marches and a war she can end on her own terms. She now fears Hale will betray her first, so she wants insurance: her copies of the treaty and letters, and a ceasefire she can trade them for.", "hidden": false, "portrait": "", "description": "A tall, grey-haired human woman in plain, practical armor with no ornament but a single iron crow at her throat. She is disciplined, unsentimental, and tired of a war she no longer trusts."}], "quests": [{"goal": "Escort the supply convoy along the Ashen Road and deliver it to Ashenford before the garrison's food runs out.", "giver": "The depot commander at Dunmere", "hidden": false, "reward": "600 gold pieces, and the gratitude of the Ashenford garrison.", "completion": "At least half the wagons reach Ashenford intact."}, {"goal": "Find out who really stole the last convoy's supplies and clear Brenna's name.", "giver": "Quartermaster Sergeant Brenna Kade", "hidden": false, "reward": "Brenna gives the party her own commendation and the location of a hidden cache of healing supplies worth 300 gold pieces.", "completion": "The party finds the forged ledgers, the courier's letter, or the refugees' testimony and names the real saboteur."}, {"goal": "Protect the refugees hidden in the Millbrook mill and get them food without bringing the enemy garrison down on the village.", "giver": "Tomas Wren", "hidden": false, "reward": "The refugees give the party a hand-drawn map of the enemy patrols and the password to Crowsnest Fort.", "completion": "The refugees are fed and the mill is not searched by the enemy garrison."}, {"goal": "Hold Ashenford until the truth about the war can be exposed, and bring proof of the conspiracy to the garrison.", "giver": "Lady Maren Sol", "hidden": false, "reward": "1,200 gold pieces from the war chest, the Banner of the Grey Marches, and a land grant in the Grey Marches for each party member.", "completion": "The party delivers the Treaty of Crowsnest or Varr's letters to Ashenford or to the king's council."}], "endings": [{"kind": "victory", "text": "The convoy reaches Ashenford, the treaty is delivered to the king's council, and Hale is arrested before his relief army can crown him savior. The front holds, the refugees of Millbrook are fed, and Brenna Kade is cleared and promoted. The war ends because the truth ended it."}, {"kind": "negotiation", "text": "The party trades the treaty to General Varr for a ceasefire and safe passage for the refugees. The killing stops at once, the Grey Marches are divided by a new border, and Hale remains War Minister, smiling, with his secret intact. The party has saved lives today and left a reckoning for tomorrow."}, {"kind": "compromise", "text": "Ashenford holds, but the price is visible. Either the garrison went hungry so Millbrook could eat, or Millbrook went hungry so the wall could hold. The conspiracy is exposed, yet the province must rebuild from empty granaries and broken trust. The war is over, but the Grey Marches will remember what saving them cost."}, {"kind": "retreat", "text": "The party escapes the fort with their lives but without the treaty, or the convoy is lost on the road. Ashenford surrenders for lack of food. Nobody in the party dies, but the province is ceded, the party is blamed for the lost convoy and dismissed in disgrace, and Hale takes the regency on the back of the defeat."}, {"kind": "tragic", "text": "The treaty is burned by Rook before anyone can read it, or the party delivers it too late. Hale arrives at Ashenford with his relief army as the kingdom's savior and takes the regency as his price. The war he started becomes the war he is thanked for ending, and the party knows the truth with no proof left to show anyone."}], "secrets": [{"text": "The forged ledger pages are not in Brenna's handwriting, and the ink is fresher than the rest of the depot books.", "found": "Compare the ledgers at Dunmere or ask the depot clerks.", "conclusion": "Brenna was framed by someone inside the depot."}, {"text": "The ambushers took the grain and arrows but left the medicine, and a second set of wagon ruts leads toward Millbrook, not toward enemy lines.", "found": "Search the convoy wreck on the Ashen Road.", "conclusion": "The ambush was arranged, and part of the convoy was diverted to civilians rather than sold to the enemy."}, {"text": "The refugees in the Millbrook mill saw the ambush led by a Valenor officer wearing a hawk seal ring, not by an enemy scout.", "found": "Earn Tomas Wren's trust and speak to the refugees.", "conclusion": "The saboteur is inside Valenor's own army, and Brenna was protecting the witnesses."}, {"text": "Ashenford's patrol routes and guard changes were always known to the enemy, and the only people who held the full schedule were the depot officers.", "found": "Compare the garrison records at Ashenford with the enemy's movements.", "conclusion": "Someone at Dunmere has been feeding information to the enemy."}, {"text": "A torn letter in the dead courier's satchel is signed with a hawk seal and mentions \"the Patron\" and a payment to be made after the front falls.", "found": "Search the convoy wreck or the courier's body.", "conclusion": "The saboteur answers to someone powerful in Valenor, not to the enemy."}, {"text": "The Treaty of Crowsnest, kept in General Varr's war room, is signed by Lord Corvin Hale and promises him the regency in exchange for a staged war.", "found": "Enter Crowsnest Fort and search the war room, or persuade Varr to show her copies of the letters.", "conclusion": "The invasion was arranged by Valenor's own War Minister, and the enemy commander is his partner, not his master."}], "locations": [{"name": "The Dunmere Supply Depot", "hidden": false, "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "trigger": "When the party arrives at the depot.", "readaloud": "Dunmere smells of wet canvas, horse sweat, and woodsmoke. Wagons are loaded by lantern light while wounded men wait for stretchers that never come. In the stockade tent, a quartermaster in a torn uniform sits with her hands bound and her jaw set, refusing to answer the captain who calls her a traitor.", "description": "A muddy walled depot crowded with wagons, wounded soldiers, and frightened refugees. Quartermaster Brenna Kade is held in a stockade tent while Captain Rook loudly demands a quick trial. Forged ledger pages, a missing courier's satchel, and Brenna's refusal to explain where she was on the night of the ambush provide the first signs that the theft is not what it seems.", "map_section": "region:cinder-isle"}, {"name": "The Ambushed Convoy Wreck", "hidden": false, "map_id": "", "trigger": "When the party reaches the wreck.", "readaloud": "Charred wagon beds tilt in the pine needles, and crows pick at scattered grain. The attack came from the treeline, but the tracks tell a stranger story: one set of wheels went east, toward the enemy, and another went west, toward the villages, carrying something heavy and carefully covered.", "description": "The burned wagons of the last convoy lie in a pine hollow, picked clean in a way that looks wrong. The attackers took the grain and arrows but left the medicine, and the wheel ruts show a second set of wagons leaving toward Millbrook, not toward the enemy lines. A dead courier's satchel, hidden under a wagon seat, holds a torn letter signed only with a hawk seal. This lead points toward the saboteur and proves the ambush was arranged from inside Valenor's own army.", "map_section": ""}, {"name": "The Occupied Village of Millbrook", "hidden": false, "map_id": "", "trigger": "When the party enters Millbrook.", "readaloud": "Millbrook is quiet in a way no village should be. Shutters are closed at noon, smoke rises from only one chimney, and the mill wheel turns slowly, grinding nothing. An old miller watches you from the doorway with his arms crossed, and behind him, from somewhere inside the mill, a child coughs and is quickly hushed.", "description": "Millbrook is held by a small enemy garrison, but the villagers are not prisoners in their own homes; they are hiding refugees in the old mill, including the families Brenna fed with diverted grain. The miller, Tomas Wren, lies to the party at first, claiming the mill is empty, because he is protecting the refugees and Brenna. This lead points toward Brenna's real crime, which was mercy, and toward the refugees who saw the ambush from the hills.", "map_section": ""}, {"name": "The Ashen Road and the Ford of Crows", "hidden": false, "map_id": "", "trigger": "When the party reaches the ford.", "readaloud": "The road narrows to a ford of black stones and cold, fast water. On the far bank, a signal fire waits unlit on a hill, and the pines stand close enough to hide an army. Somewhere upstream, a wounded man is calling for water in a language you were told is the enemy's.", "description": "A narrow stretch of road where the convoy must cross a shallow ford under the eyes of enemy scouts. The crossing is the most dangerous point on the route: the wagons move slowly, the banks offer no cover, and a signal fire on the far hill will call a raiding party if the party is spotted. A wounded enemy scout left behind here knows the fort's password and the time of the guard change, if the party spares him and earns his trust.", "map_section": ""}, {"name": "The Besieged Town of Ashenford", "hidden": false, "map_id": "", "trigger": "When the party enters Ashenford.", "readaloud": "Ashenford's gates close behind you with a sound like a door shutting on the world. Inside, soldiers share thin soup in silence, a blacksmith hammers arrowheads from broken ploughshares, and on the wall above the gate, a commander in a dented breastplate counts the remaining sacks of grain on her fingers and does not like the number.", "description": "Ashenford's walls are scarred by siege engines, its granary is nearly empty, and its garrison commander, Lady Maren Sol, is holding the town with half her soldiers sick and the other half hungry. She wants the party's supplies for her soldiers and wants the gates held at all costs, which puts her at odds with anyone who would spend supplies on civilians. Her war room holds the garrison's own records, which prove the enemy always knew exactly where Valenor's patrols would be.", "map_section": ""}, {"name": "Crowsnest Fort", "hidden": false, "map_id": "8674fd9a-b21e-4b84-a443-68cf0c829b1f", "trigger": "When the party enters the fort's war room.", "readaloud": "Crowsnest Fort squats on the hill like a crow on a fence post, its banner snapping in the wind. Inside the war room, maps of the Grey Marches cover the table, and beside them lies a sealed treaty in a language you recognize, signed by a hand you have seen on orders from your own War Minister.", "description": "An enemy-held hill fort where General Varr keeps her war room, her copies of the Treaty of Crowsnest, and her letters from Hale. Captain Rook arrives here with loyal soldiers to destroy the evidence, and Varr must decide whether to hand the treaty to the party in exchange for a ceasefire or keep it as her own insurance. The proof of the conspiracy is here, and so is the choice of what to do with it.", "map_section": "region:mirror-lake"}], "world_map": "valenor", "encounters": [{"cr": "None", "type": "social", "image": "", "terrain": "The depot is crowded, muddy, and full of people with opinions. Rook pressures the party to accept Brenna's guilt and leave at once. Brenna refuses to explain where she was. The clerks will admit the ledger handwriting is wrong only if the party earns their trust.", "creatures": "", "objective": "Question Brenna, Rook, and the depot clerks; discover that the forged ledgers, Brenna's silence, and Rook's haste do not agree."}, {"cr": "1/2 and 3", "type": "combat", "image": "", "terrain": "Burned wagons, pine cover, and a steep hollow shape the fight. The hobgoblins fight from cover and try to drive the party away from the wreck before the hidden satchel is found. They retreat if their captain falls.", "creatures": "4 hobgoblins,1 hobgoblin captain", "objective": "Search the ambushed convoy wreck and survive the scavengers and the ambush party left to watch it."}, {"cr": "None", "type": "exploration", "image": "", "terrain": "Closed shutters, a patrolling enemy squad, and Tomas's lies make the village a puzzle of trust. A wrong move brings the garrison; a right one earns the refugees' testimony and Brenna's true story.", "creatures": "", "objective": "Slip into Millbrook, find the refugees in the mill, and learn what they saw on the night of the ambush without bringing the enemy garrison down on the village."}, {"cr": "2 and 1/2", "type": "combat", "image": "", "terrain": "Shallow water, black stones, and steep banks slow the wagons and give the raiders the high ground. The ogres try to overturn a wagon into the ford. The raiders break off if the signal fire is lit against them, if their leader is captured, or if the party negotiates safe passage by offering the wounded scout's freedom.", "creatures": "2 ogres,4 orcs", "objective": "Get the convoy across the Ford of Crows before the signal fire calls a raiding party."}, {"cr": "5 and 3", "type": "combat", "image": "", "terrain": "The gatehouse, the wall walk, and the courtyard shape a desperate defense. The hill giant batters the gate while veterans climb the walls. The assault can be ended without killing everyone: capturing or driving off the giant breaks the attack, and the veterans withdraw if their siege ladder is destroyed.", "creatures": "1 hill giant,6 veterans", "objective": "Hold Ashenford's sally gate against a night assault while the convoy is unloaded."}, {"cr": "3 and 3", "type": "combat", "image": "", "terrain": "The war room, the treaty, and Varr's letters surround the negotiation. Fighting can drive Rook off and seize the evidence, but only the treaty itself, delivered to Ashenford or the king's council, can expose Hale. Varr will trade a ceasefire for safe passage and the return of her letters, and Rook will burn the treaty if the party lets him reach it.", "creatures": "General Varr (knight),Captain Rook (veteran)", "objective": "Confront Rook, negotiate with General Varr, and decide what to do with the Treaty of Crowsnest before Hale's relief army arrives."}], "cover_image": "b9544048-5add-48bf-b465-24cd339c5bb0/cover/255f7cb0-c883-41d4-811a-19904a5dccba.webp"}, "length": "", "shared": false, "stakes": "If the party fails, Ashenford falls, the Grey Marches are lost, thousands of villagers are driven from their homes or left under occupation, and Hale uses the defeat to seize the regency and prolong a war he started. If the party succeeds, the front holds and the conspiracy can be exposed before Hale takes power.", "status": "ready", "premise": "In the border province of the Grey Marches, the party must get a supply convoy through enemy-held country to the besieged front at Ashenford, then track the conspiracy that started the war in the first place.", "rewards": "The garrison of Ashenford offers 1,200 gold pieces from the war chest, a commendation from the king's council if the conspiracy is exposed, and the Banner of the Grey Marches, a rare wondrous item. While carried into battle, the banner grants allies within 30 feet who can see it advantage on saving throws against being frightened, and once per day its bearer can use an action to grant up to six allies within 30 feet 10 temporary hit points. If the party diverts supplies to Millbrook, the gold reward is reduced to 600 gold pieces. If the party exposes Hale, the king's council grants each party member a land grant in the Grey Marches instead of gold.", "setting": "Valenor, a kingdom at war. The Grey Marches, a border province of farming villages, pine forest, and hill forts, seized in the opening weeks of the war by the invading Thornvale host. The front line runs along the Ashen Road between the depot town of Dunmere and the besieged border town of Ashenford.", "hook_alt": "A wounded scout staggers into Dunmere carrying a captured enemy dispatch that names a traitor inside Valenor's own army, and dies before he can say who wrote it. The dispatch is addressed to someone called \"the Patron.\"", "owner_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "checklist": {"twists": false, "consequence": false, "real_choice": false, "three_leads": false, "win_and_lose": false, "npcs_want_and_lie": false}, "level_max": 10, "level_min": 5, "shared_at": null, "structure": "node-based", "created_at": "2026-12-08T19:34:37.810394+00:00", "party_size": 4, "updated_at": "2026-12-09T01:04:09.279717+00:00", "visibility": {"hook": "player", "npcs": "dm", "tone": "dm", "blurb": "player", "title": "player", "climax": "dm", "length": "dm", "quests": "dm", "stakes": "dm", "status": "dm", "endings": "dm", "premise": "dm", "rewards": "dm", "secrets": "dm", "setting": "dm", "hook_alt": "player", "level_max": "dm", "level_min": "dm", "locations": "dm", "structure": "dm", "encounters": "dm", "party_size": "dm", "progression": "dm", "start_level": "dm", "players_know": "player", "villain_goal": "dm", "villain_name": "dm", "villain_plan": "dm", "dm_background": "dm", "villain_motive": "dm", "failure_condition": "dm"}, "campaign_id": null, "progression": "Use milestone progression. Award a milestone when the convoy reaches Ashenford, and another when the conspiracy behind the invasion is exposed or the ceasefire is secured. The party should reach level 7 by the end of the convoy leg and level 10 by the end of the adventure if the DM wants the consequence to carry into the next story.", "start_level": 5, "players_know": "Ashenford holds the last pass into Valenor and its garrison will fall without supplies. Quartermaster Brenna Kade is the first suspect in the theft of the last convoy. Three places need investigation: the ambushed convoy wreck on the Ashen Road, the occupied village of Millbrook, and the enemy-held hill fort of Crowsnest. They may investigate in any order, but the convoy must reach Ashenford before the garrison's food runs out.", "villain_goal": "Use a staged, winnable war to seize the regency, impose martial law, and take the Grey Marches' iron mines for his own houses, while blaming the invasion on the Thornvale host.", "villain_name": "Lord Corvin Hale, War Minister of Valenor", "villain_plan": "Keep the war burning just long enough to justify emergency powers, sabotage Valenor's own supply lines through Captain Anselm Rook so the front looks desperate and the king's council begs for a strong hand, then arrive at Ashenford with a relief army at the last moment as the kingdom's savior and demand the regency as his price.", "dm_background": "The war was not started by the Thornvale host alone. Valenor's own War Minister, Lord Corvin Hale, conspired with the Thornvale commander, General Ysolde Varr, to stage the invasion. Hale wanted a war he could win on paper: a short, glorious campaign that would let him declare martial law, seize the regency while the young king is still a minor, and hand the Grey Marches' iron mines to his own merchant houses once the fighting ended. Varr wanted the border province and a war she could blame on Valenor if it went badly. Their agreement was written in the Treaty of Crowsnest, signed in secret and carried by courier between the two camps. To keep the war going long enough for Hale to seize power, Hale's agent inside the army, Captain Anselm Rook, has been sabotaging Valenor's own supply lines: he arranged the ambush of the last convoy, forged the quartermaster's ledgers to frame Brenna Kade, and has been feeding Ashenford's troop positions to the enemy. Brenna did not sell the supplies. She diverted a small part of one shipment, grain and medicine, to the starving refugees hiding in the Millbrook mill, and she has been lying about where she was on the night of the ambush to protect them. Rook is the saboteur. Hale is the conspiracy. Varr is a willing partner who now fears Hale will betray her first, and she has begun keeping her own copies of their letters as insurance.", "villain_motive": "Hale believes Valenor is weak because it is ruled by a child king and a squabbling council, and that only he has the will to make it strong. He sees the soldiers and villagers of the Grey Marches as pieces to be spent for that strength, and he is convinced history will thank him for it.", "source_story_id": null, "failure_condition": "The convoy never reaches Ashenford, or the front falls before the truth is exposed. Nobody has to die for the party to lose. The garrison surrenders for lack of food, the province is ceded in a negotiated peace, the party is blamed for the lost convoy and dismissed in disgrace, and Hale takes the regency anyway on the back of the defeat."}]$clonejson$::jsonb);
insert into public."user_achievements" select * from jsonb_populate_recordset(null::public."user_achievements", $clonejson$[{"key": "campaign_created", "tier": 1, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "earned_at": "2026-12-05T04:02:44.763733+00:00"}, {"key": "campaign_completed", "tier": 1, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "earned_at": "2026-12-05T04:02:44.763733+00:00"}, {"key": "campaign_dm", "tier": 1, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "earned_at": "2026-12-05T04:02:44.763733+00:00"}, {"key": "campaign_hosted", "tier": 1, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "earned_at": "2026-12-05T04:02:44.763733+00:00"}, {"key": "campaign_completed", "tier": 1, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "earned_at": "2026-12-05T19:46:48.008259+00:00"}, {"key": "campaign_dm", "tier": 1, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "earned_at": "2026-12-05T19:46:48.008259+00:00"}, {"key": "campaign_hosted", "tier": 1, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "earned_at": "2026-12-05T19:46:48.008259+00:00"}, {"key": "friends", "tier": 1, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "earned_at": "2026-12-05T19:46:59.617212+00:00"}, {"key": "played_with_friend", "tier": 1, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "earned_at": "2026-12-05T19:46:59.617212+00:00"}, {"key": "friends", "tier": 1, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "earned_at": "2026-12-05T19:47:09.145817+00:00"}, {"key": "played_with_friend", "tier": 1, "user_id": "b9544048-5add-48bf-b465-24cd339c5bb0", "earned_at": "2026-12-05T19:47:09.145817+00:00"}, {"key": "campaign_created", "tier": 1, "user_id": "3872e26d-70db-400d-a1cc-126d91e80654", "earned_at": "2026-12-07T03:49:55.837295+00:00"}]$clonejson$::jsonb);

-- 05_constraints
alter table public.admins add constraint admins_pkey PRIMARY KEY (user_id);
alter table public.ai_connections add constraint ai_connections_pkey PRIMARY KEY (id);
alter table public.ai_usage_log add constraint ai_usage_log_pkey PRIMARY KEY (id);
alter table public.area_markers add constraint area_markers_pkey PRIMARY KEY (id);
alter table public.battle_state add constraint battle_state_pkey PRIMARY KEY (id);
alter table public.campaign_invites add constraint campaign_invites_pkey PRIMARY KEY (id);
alter table public.campaign_members add constraint campaign_members_pkey PRIMARY KEY (campaign_id, user_id);
alter table public.campaign_players add constraint campaign_players_pkey PRIMARY KEY (campaign_id, user_id);
alter table public.campaign_ratings add constraint campaign_ratings_pkey PRIMARY KEY (campaign_id, user_id);
alter table public.campaigns add constraint campaigns_pkey PRIMARY KEY (id);
alter table public.character_changes add constraint character_changes_pkey PRIMARY KEY (id);
alter table public.characters add constraint characters_pkey PRIMARY KEY (id);
alter table public.combatants add constraint combatants_pkey PRIMARY KEY (id);
alter table public.cutover_gate_state add constraint cutover_gate_state_pkey PRIMARY KEY (id);
alter table public.cutover_smoke_identities add constraint cutover_smoke_identities_pkey PRIMARY KEY (user_id);
alter table public.dm_animations add constraint dm_animations_pkey PRIMARY KEY (id);
alter table public.dm_events add constraint dm_events_pkey PRIMARY KEY (id);
alter table public.friend_requests add constraint friend_requests_pkey PRIMARY KEY (id);
alter table public.friendships add constraint friendships_pkey PRIMARY KEY (user_id, friend_id);
alter table public.log_effects add constraint log_effects_pkey PRIMARY KEY (id);
alter table public.log_entries add constraint log_entries_pkey PRIMARY KEY (id);
alter table public.map_cells add constraint map_cells_pkey PRIMARY KEY (id);
alter table public.map_markers add constraint map_markers_pkey PRIMARY KEY (id);
alter table public.maps add constraint maps_pkey PRIMARY KEY (id);
alter table public.messages add constraint messages_pkey PRIMARY KEY (id);
alter table public.music_state add constraint music_state_pkey PRIMARY KEY (id);
alter table public.npcs add constraint npcs_pkey PRIMARY KEY (id);
alter table public.parties add constraint parties_pkey PRIMARY KEY (id);
alter table public.party_kick_votes add constraint party_kick_votes_pkey PRIMARY KEY (party_id, target_user_id, voter_user_id);
alter table public.party_locations add constraint party_locations_pkey PRIMARY KEY (id);
alter table public.party_members add constraint party_members_pkey PRIMARY KEY (party_id, user_id);
alter table public.profiles add constraint profiles_pkey PRIMARY KEY (user_id);
alter table public.push_subscriptions add constraint push_subscriptions_pkey PRIMARY KEY (id);
alter table public.quests add constraint quests_pkey PRIMARY KEY (id);
alter table public.rolls add constraint rolls_pkey PRIMARY KEY (id);
alter table public.site_settings add constraint site_settings_pkey PRIMARY KEY (key);
alter table public.starter_ratings add constraint starter_ratings_pkey PRIMARY KEY (starter_id, user_id);
alter table public.starters add constraint starters_pkey PRIMARY KEY (id);
alter table public.stories add constraint stories_pkey PRIMARY KEY (id);
alter table public.story_ratings add constraint story_ratings_pkey PRIMARY KEY (story_id, user_id);
alter table public.table_saved_maps add constraint table_saved_maps_pkey PRIMARY KEY (id);
alter table public.user_achievements add constraint user_achievements_pkey PRIMARY KEY (user_id, key, tier);
alter table public.ai_connections add constraint ai_connections_owner_id_key UNIQUE (owner_id);
alter table public.characters add constraint characters_campaign_player_key UNIQUE (campaign_id, player);
alter table public.map_cells add constraint map_cells_map_id_x_y_key UNIQUE (map_id, x, y);
alter table public.push_subscriptions add constraint push_subscriptions_endpoint_key UNIQUE (endpoint);
alter table public.table_saved_maps add constraint table_saved_maps_party_id_world_id_key UNIQUE (party_id, world_id);
alter table public.ai_connections add constraint ai_connections_api_key_check CHECK (((char_length(api_key) > 0) AND (char_length(api_key) <= 512)));
alter table public.ai_connections add constraint ai_connections_daily_cap_check CHECK (((daily_cap >= 1) AND (daily_cap <= 999999)));
alter table public.ai_connections add constraint ai_connections_provider_check CHECK ((provider = 'gemini'::text));
alter table public.campaign_invites add constraint campaign_invites_not_self CHECK ((from_user_id <> to_user_id));
alter table public.campaign_invites add constraint campaign_invites_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'declined'::text, 'cancelled'::text])));
alter table public.campaign_members add constraint campaign_members_role_check CHECK ((role = ANY (ARRAY['owner'::text, 'dm'::text, 'player'::text])));
alter table public.campaign_ratings add constraint campaign_ratings_rating_check CHECK (((rating >= 1) AND (rating <= 5)));
alter table public.characters add constraint characters_slots_used_is_object CHECK ((jsonb_typeof(slots_used) = 'object'::text));
alter table public.characters add constraint characters_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])));
alter table public.cutover_gate_state add constraint cutover_gate_state_id_check CHECK (id);
alter table public.cutover_gate_state add constraint cutover_gate_state_state_check CHECK ((state = ANY (ARRAY['closed'::text, 'smoke'::text, 'open'::text])));
alter table public.dm_animations add constraint dm_animations_effect_check CHECK ((effect = ANY (ARRAY['gold'::text, 'damage'::text, 'heal'::text, 'levelup'::text, 'slot'::text, 'item'::text, 'down'::text, 'turn'::text, 'xp'::text, 'sparkle'::text])));
alter table public.dm_events add constraint dm_events_effect_check CHECK ((effect = ANY (ARRAY['gold'::text, 'damage'::text, 'heal'::text, 'levelup'::text, 'slot'::text, 'item'::text, 'down'::text, 'turn'::text, 'xp'::text, 'sparkle'::text])));
alter table public.dm_events add constraint dm_events_kind_check CHECK ((kind = ANY (ARRAY['custom'::text, 'turn'::text])));
alter table public.friend_requests add constraint friend_requests_not_self CHECK ((from_user_id <> to_user_id));
alter table public.friend_requests add constraint friend_requests_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'declined'::text, 'cancelled'::text])));
alter table public.friendships add constraint friendships_not_self CHECK ((user_id <> friend_id));
alter table public.party_members add constraint party_members_role_check CHECK ((role = ANY (ARRAY['dm'::text, 'player'::text])));
alter table public.quests add constraint quests_status_values CHECK ((status = ANY (ARRAY['Active'::text, 'Done'::text])));
alter table public.site_settings add constraint site_settings_time_chk CHECK (((key <> ALL (ARRAY['ai_chat_start'::text, 'ai_chat_end'::text])) OR (value ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'::text)));
alter table public.starter_ratings add constraint starter_ratings_rating_check CHECK (((rating >= 1) AND (rating <= 5)));
alter table public.stories add constraint stories_check CHECK (((level_min IS NULL) OR (level_max IS NULL) OR (level_min <= level_max)));
alter table public.stories add constraint stories_check1 CHECK (((jsonb_typeof(fields) = 'object'::text) AND (jsonb_typeof(visibility) = 'object'::text) AND (jsonb_typeof(checklist) = 'object'::text)));
alter table public.stories add constraint stories_level_max_check CHECK (((level_max IS NULL) OR ((level_max >= 1) AND (level_max <= 20))));
alter table public.stories add constraint stories_level_min_check CHECK (((level_min IS NULL) OR ((level_min >= 1) AND (level_min <= 20))));
alter table public.stories add constraint stories_party_size_check CHECK (((party_size IS NULL) OR (party_size > 0)));
alter table public.stories add constraint stories_start_level_check CHECK (((start_level IS NULL) OR ((start_level >= 1) AND (start_level <= 20))));
alter table public.stories add constraint stories_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'ready'::text])));
alter table public.story_ratings add constraint story_ratings_rating_check CHECK (((rating >= 1) AND (rating <= 5)));
alter table public.user_achievements add constraint user_achievements_tier_check CHECK ((tier >= 1));
alter table public.admins add constraint admins_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.ai_connections add constraint ai_connections_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.ai_usage_log add constraint ai_usage_log_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.area_markers add constraint area_markers_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.battle_state add constraint battle_state_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.battle_state add constraint battle_state_current_combatant_id_fkey FOREIGN KEY (current_combatant_id) REFERENCES combatants(id) ON DELETE SET NULL;
alter table public.campaign_invites add constraint campaign_invites_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.campaign_invites add constraint campaign_invites_from_user_id_fkey FOREIGN KEY (from_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.campaign_invites add constraint campaign_invites_to_user_id_fkey FOREIGN KEY (to_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.campaign_members add constraint campaign_members_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.campaign_members add constraint campaign_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.campaign_players add constraint campaign_players_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.campaign_players add constraint campaign_players_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.campaign_ratings add constraint campaign_ratings_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.campaign_ratings add constraint campaign_ratings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.campaigns add constraint campaigns_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id);
alter table public.campaigns add constraint campaigns_party_id_fkey FOREIGN KEY (party_id) REFERENCES parties(id) ON DELETE SET NULL;
alter table public.character_changes add constraint character_changes_character_id_fkey FOREIGN KEY (character_id) REFERENCES characters(id) ON DELETE CASCADE;
alter table public.character_changes add constraint character_changes_party_id_fkey FOREIGN KEY (party_id) REFERENCES parties(id) ON DELETE SET NULL;
alter table public.characters add constraint characters_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.characters add constraint characters_party_id_fkey FOREIGN KEY (party_id) REFERENCES parties(id) ON DELETE SET NULL;
alter table public.characters add constraint characters_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public.combatants add constraint combatants_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.combatants add constraint combatants_character_id_fkey FOREIGN KEY (character_id) REFERENCES characters(id) ON DELETE SET NULL;
alter table public.dm_animations add constraint dm_animations_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.dm_events add constraint dm_events_animation_id_fkey FOREIGN KEY (animation_id) REFERENCES dm_animations(id) ON DELETE SET NULL;
alter table public.dm_events add constraint dm_events_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.dm_events add constraint dm_events_target_character_fkey FOREIGN KEY (target_character) REFERENCES characters(id) ON DELETE SET NULL;
alter table public.dm_events add constraint dm_events_target_combatant_fkey FOREIGN KEY (target_combatant) REFERENCES combatants(id) ON DELETE SET NULL;
alter table public.friend_requests add constraint friend_requests_from_user_id_fkey FOREIGN KEY (from_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.friend_requests add constraint friend_requests_to_user_id_fkey FOREIGN KEY (to_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.friendships add constraint friendships_friend_id_fkey FOREIGN KEY (friend_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.friendships add constraint friendships_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.log_effects add constraint log_effects_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.log_effects add constraint log_effects_log_id_fkey FOREIGN KEY (log_id) REFERENCES log_entries(id);
alter table public.log_entries add constraint log_entries_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.map_cells add constraint map_cells_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.map_cells add constraint map_cells_map_id_fkey FOREIGN KEY (map_id) REFERENCES maps(id) ON DELETE CASCADE;
alter table public.map_markers add constraint map_markers_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.map_markers add constraint map_markers_map_id_fkey FOREIGN KEY (map_id) REFERENCES maps(id) ON DELETE CASCADE;
alter table public.maps add constraint maps_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.messages add constraint messages_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.music_state add constraint music_state_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.npcs add constraint npcs_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.parties add constraint parties_active_campaign_id_fkey FOREIGN KEY (active_campaign_id) REFERENCES campaigns(id) ON DELETE SET NULL;
alter table public.parties add constraint parties_created_by_fkey FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public.party_kick_votes add constraint party_kick_votes_party_id_fkey FOREIGN KEY (party_id) REFERENCES parties(id) ON DELETE CASCADE;
alter table public.party_kick_votes add constraint party_kick_votes_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.party_kick_votes add constraint party_kick_votes_voter_user_id_fkey FOREIGN KEY (voter_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.party_locations add constraint party_locations_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.party_locations add constraint party_locations_log_id_fkey FOREIGN KEY (log_id) REFERENCES log_entries(id);
alter table public.party_locations add constraint party_locations_marker_id_fkey FOREIGN KEY (marker_id) REFERENCES map_markers(id);
alter table public.party_members add constraint party_members_party_id_fkey FOREIGN KEY (party_id) REFERENCES parties(id) ON DELETE CASCADE;
alter table public.party_members add constraint party_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.profiles add constraint profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.push_subscriptions add constraint push_subscriptions_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.push_subscriptions add constraint push_subscriptions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;
alter table public.quests add constraint quests_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.rolls add constraint rolls_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE CASCADE;
alter table public.starter_ratings add constraint starter_ratings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.stories add constraint stories_campaign_id_fkey FOREIGN KEY (campaign_id) REFERENCES campaigns(id) ON DELETE SET NULL;
alter table public.stories add constraint stories_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.stories add constraint stories_source_story_id_fkey FOREIGN KEY (source_story_id) REFERENCES stories(id) ON DELETE SET NULL;
alter table public.story_ratings add constraint story_ratings_story_id_fkey FOREIGN KEY (story_id) REFERENCES stories(id) ON DELETE CASCADE;
alter table public.story_ratings add constraint story_ratings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.table_saved_maps add constraint table_saved_maps_party_id_fkey FOREIGN KEY (party_id) REFERENCES parties(id) ON DELETE CASCADE;
alter table public.user_achievements add constraint user_achievements_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

-- 06_indexes
CREATE INDEX ai_usage_log_owner_created_idx ON public.ai_usage_log USING btree (owner_id, created_at DESC);
CREATE INDEX area_markers_campaign_id_idx ON public.area_markers USING btree (campaign_id);
CREATE UNIQUE INDEX campaign_invites_one_pending ON public.campaign_invites USING btree (campaign_id, to_user_id) WHERE (status = 'pending'::text);
CREATE INDEX campaign_invites_pending_to ON public.campaign_invites USING btree (to_user_id) WHERE (status = 'pending'::text);
CREATE INDEX campaigns_party_id_idx ON public.campaigns USING btree (party_id);
CREATE INDEX character_changes_campaign_idx ON public.character_changes USING btree (campaign_id, created_at DESC);
CREATE INDEX character_changes_character_idx ON public.character_changes USING btree (character_id, created_at DESC);
CREATE INDEX characters_campaign_id_idx ON public.characters USING btree (campaign_id);
CREATE UNIQUE INDEX characters_party_owner_key ON public.characters USING btree (party_id, user_id) WHERE ((party_id IS NOT NULL) AND (user_id IS NOT NULL) AND (COALESCE(dismissed, false) = false));
CREATE UNIQUE INDEX characters_party_player_key ON public.characters USING btree (party_id, player);
CREATE INDEX characters_user_campaign_idx ON public.characters USING btree (user_id, campaign_id);
CREATE INDEX combatants_campaign_id_idx ON public.combatants USING btree (campaign_id);
CREATE INDEX combatants_character_idx ON public.combatants USING btree (character_id);
CREATE INDEX dm_animations_campaign_idx ON public.dm_animations USING btree (campaign_id, created_at);
CREATE INDEX dm_events_campaign_idx ON public.dm_events USING btree (campaign_id, created_at DESC);
CREATE INDEX friend_requests_from ON public.friend_requests USING btree (from_user_id);
CREATE UNIQUE INDEX friend_requests_one_pending ON public.friend_requests USING btree (LEAST(from_user_id, to_user_id), GREATEST(from_user_id, to_user_id)) WHERE (status = 'pending'::text);
CREATE INDEX friend_requests_pending_to ON public.friend_requests USING btree (to_user_id) WHERE (status = 'pending'::text);
CREATE INDEX friendships_friend_id_idx ON public.friendships USING btree (friend_id, user_id);
CREATE INDEX log_effects_campaign_id_idx ON public.log_effects USING btree (campaign_id);
CREATE INDEX log_entries_campaign_id_idx ON public.log_entries USING btree (campaign_id);
CREATE UNIQUE INDEX log_entries_source_message_id_key ON public.log_entries USING btree (source_message_id) WHERE (source_message_id IS NOT NULL);
CREATE INDEX map_cells_campaign_id_idx ON public.map_cells USING btree (campaign_id);
CREATE INDEX map_markers_campaign_id_idx ON public.map_markers USING btree (campaign_id);
CREATE INDEX maps_campaign_id_idx ON public.maps USING btree (campaign_id);
CREATE INDEX messages_campaign_id_idx ON public.messages USING btree (campaign_id);
CREATE INDEX npcs_campaign_id_idx ON public.npcs USING btree (campaign_id);
CREATE INDEX parties_active_campaign_id_idx ON public.parties USING btree (active_campaign_id);
CREATE INDEX party_kick_votes_target_idx ON public.party_kick_votes USING btree (party_id, target_user_id);
CREATE INDEX party_locations_campaign_id_idx ON public.party_locations USING btree (campaign_id);
CREATE UNIQUE INDEX party_members_one_dm_idx ON public.party_members USING btree (party_id) WHERE (role = 'dm'::text);
CREATE INDEX party_members_party_id_idx ON public.party_members USING btree (party_id);
CREATE INDEX party_members_user_id_idx ON public.party_members USING btree (user_id);
CREATE UNIQUE INDEX profiles_display_name_unique ON public.profiles USING btree (lower(btrim(display_name))) WHERE (btrim(display_name) <> ''::text);
CREATE INDEX push_subscriptions_campaign_id_idx ON public.push_subscriptions USING btree (campaign_id);
CREATE INDEX quests_campaign_id_idx ON public.quests USING btree (campaign_id);
CREATE INDEX quests_campaign_status_idx ON public.quests USING btree (campaign_id, status);
CREATE INDEX rolls_campaign_id_idx ON public.rolls USING btree (campaign_id);
CREATE INDEX stories_campaign_id_idx ON public.stories USING btree (campaign_id);
CREATE UNIQUE INDEX stories_one_snapshot_per_campaign_idx ON public.stories USING btree (campaign_id) WHERE (source_story_id IS NOT NULL);
CREATE INDEX stories_owner_id_idx ON public.stories USING btree (owner_id);
CREATE INDEX stories_shared_at_idx ON public.stories USING btree (shared_at DESC) WHERE shared;
CREATE INDEX stories_source_story_id_idx ON public.stories USING btree (source_story_id);

-- 07_triggers_rls
CREATE TRIGGER ai_connections_updated_at BEFORE UPDATE ON public.ai_connections FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.messages FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.log_entries FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.quests FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.npcs FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.rolls FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.combatants FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.music_state FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.maps FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.map_cells FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.map_markers FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.push_subscriptions FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.log_effects FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.party_locations FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.battle_state FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.area_markers FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_campaign_move BEFORE UPDATE ON public.character_changes FOR EACH ROW EXECUTE FUNCTION block_campaign_move();
CREATE TRIGGER block_last_owner_leave BEFORE DELETE ON public.campaign_members FOR EACH ROW EXECUTE FUNCTION block_last_owner_leave();
CREATE TRIGGER block_party_move BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION block_party_move();
CREATE TRIGGER campaign_members_sync_players AFTER INSERT OR DELETE ON public.campaign_members FOR EACH ROW EXECUTE FUNCTION sync_campaign_players();
CREATE TRIGGER campaign_ratings_updated_at BEFORE UPDATE ON public.campaign_ratings FOR EACH ROW EXECUTE FUNCTION set_campaign_rating_updated_at();
CREATE TRIGGER campaigns_block_direct_state_change BEFORE INSERT OR UPDATE ON public.campaigns FOR EACH ROW EXECUTE FUNCTION block_direct_campaign_state_change();
CREATE TRIGGER characters_block_stat_change BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION block_character_stat_change();
CREATE TRIGGER characters_bump_revision BEFORE UPDATE ON public.characters FOR EACH ROW EXECUTE FUNCTION bump_character_revision();
CREATE TRIGGER characters_force_pending BEFORE INSERT ON public.characters FOR EACH ROW EXECUTE FUNCTION force_character_pending();
CREATE TRIGGER combatants_character_campaign BEFORE INSERT OR UPDATE OF character_id, campaign_id ON public.combatants FOR EACH ROW EXECUTE FUNCTION validate_combatant_character();
CREATE TRIGGER guard_campaign_delete BEFORE DELETE ON public.campaigns FOR EACH ROW EXECUTE FUNCTION guard_campaign_delete();
CREATE TRIGGER guard_cutover_gate_state BEFORE DELETE OR UPDATE ON public.cutover_gate_state FOR EACH ROW EXECUTE FUNCTION guard_cutover_gate_state();
CREATE TRIGGER guard_party_delete BEFORE DELETE ON public.parties FOR EACH ROW EXECUTE FUNCTION guard_party_delete();
CREATE TRIGGER guard_quest_activation BEFORE INSERT OR UPDATE OF status, campaign_id ON public.quests FOR EACH ROW EXECUTE FUNCTION guard_quest_activation();
CREATE TRIGGER quests_auto_complete_campaign AFTER INSERT OR UPDATE OF status ON public.quests FOR EACH ROW EXECUTE FUNCTION maybe_auto_complete_campaign();
CREATE TRIGGER site_settings_updated_at BEFORE UPDATE ON public.site_settings FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER starter_ratings_updated_at BEFORE UPDATE ON public.starter_ratings FOR EACH ROW EXECUTE FUNCTION set_starter_rating_updated_at();
CREATE TRIGGER stories_block_direct_share BEFORE UPDATE OF shared, shared_at ON public.stories FOR EACH ROW EXECUTE FUNCTION block_direct_share_change();
CREATE TRIGGER stories_updated_at BEFORE UPDATE ON public.stories FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER story_ratings_updated_at BEFORE UPDATE ON public.story_ratings FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_auto_log_campaign_message AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION auto_log_campaign_message();
alter table public.admins enable row level security;
alter table public.ai_connections enable row level security;
alter table public.ai_usage_log enable row level security;
alter table public.area_markers enable row level security;
alter table public.battle_state enable row level security;
alter table public.campaign_invites enable row level security;
alter table public.campaign_members enable row level security;
alter table public.campaign_players enable row level security;
alter table public.campaign_ratings enable row level security;
alter table public.campaigns enable row level security;
alter table public.character_changes enable row level security;
alter table public.characters enable row level security;
alter table public.combatants enable row level security;
alter table public.cutover_gate_state enable row level security;
alter table public.cutover_smoke_identities enable row level security;
alter table public.dm_animations enable row level security;
alter table public.dm_events enable row level security;
alter table public.friend_requests enable row level security;
alter table public.friendships enable row level security;
alter table public.log_effects enable row level security;
alter table public.log_entries enable row level security;
alter table public.map_cells enable row level security;
alter table public.map_markers enable row level security;
alter table public.maps enable row level security;
alter table public.messages enable row level security;
alter table public.music_state enable row level security;
alter table public.npcs enable row level security;
alter table public.parties enable row level security;
alter table public.party_kick_votes enable row level security;
alter table public.party_locations enable row level security;
alter table public.party_members enable row level security;
alter table public.profiles enable row level security;
alter table public.push_subscriptions enable row level security;
alter table public.quests enable row level security;
alter table public.rolls enable row level security;
alter table public.site_settings enable row level security;
alter table public.starter_ratings enable row level security;
alter table public.starters enable row level security;
alter table public.stories enable row level security;
alter table public.story_ratings enable row level security;
alter table public.table_saved_maps enable row level security;
alter table public.user_achievements enable row level security;

-- 08_policies
create policy "Admins readable by admins" on public.admins as PERMISSIVE for select to public using (is_admin());
create policy "owner all" on public.ai_connections as PERMISSIVE for all to authenticated using ((auth.uid() = owner_id)) with check ((auth.uid() = owner_id));
create policy "DM delete" on public.area_markers as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.area_markers as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.area_markers as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.area_markers as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.area_markers as PERMISSIVE for all to anon using (true);
create policy "DM delete" on public.battle_state as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.battle_state as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.battle_state as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.battle_state as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.battle_state as PERMISSIVE for all to public using (true) with check (true);
create policy "Own invites read" on public.campaign_invites as PERMISSIVE for select to public using (((from_user_id = auth.uid()) OR (to_user_id = auth.uid())));
create policy "Join or invite" on public.campaign_members as PERMISSIVE for insert to public with check ((((user_id = auth.uid()) AND (role = 'player'::text) AND (EXISTS ( SELECT 1
   FROM campaigns
  WHERE ((campaigns.id = campaign_members.campaign_id) AND (campaigns.is_public = true))))) OR ((user_id = auth.uid()) AND (role = 'owner'::text) AND (EXISTS ( SELECT 1
   FROM campaigns
  WHERE ((campaigns.id = campaign_members.campaign_id) AND (campaigns.owner_id = auth.uid()))))) OR (is_campaign_owner(campaign_id) AND (role = ANY (ARRAY['player'::text, 'dm'::text]))) OR (is_campaign_dm(campaign_id) AND (role = 'player'::text)) OR is_admin()));
create policy "Members read roster" on public.campaign_members as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Owner update role" on public.campaign_members as PERMISSIVE for update to public using ((is_campaign_owner(campaign_id) OR is_admin())) with check ((is_campaign_owner(campaign_id) OR is_admin()));
create policy "Remove or leave" on public.campaign_members as PERMISSIVE for delete to public using (((user_id = auth.uid()) OR is_campaign_owner(campaign_id) OR is_admin() OR (is_campaign_dm(campaign_id) AND (role = 'player'::text))));
create policy "Players read" on public.campaign_players as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));
create policy "Own rating delete" on public.campaign_ratings as PERMISSIVE for delete to public using ((user_id = auth.uid()));
create policy "Own rating update" on public.campaign_ratings as PERMISSIVE for update to public using (((user_id = auth.uid()) AND can_rate_campaign(campaign_id))) with check (((user_id = auth.uid()) AND can_rate_campaign(campaign_id)));
create policy "Own rating write" on public.campaign_ratings as PERMISSIVE for insert to public with check (((user_id = auth.uid()) AND can_rate_campaign(campaign_id)));
create policy "Ratings read" on public.campaign_ratings as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));
create policy "Owner update" on public.campaigns as PERMISSIVE for update to public using (((owner_id = auth.uid()) OR is_admin())) with check (((owner_id = auth.uid()) OR is_admin()));
create policy "Public campaigns readable" on public.campaigns as PERMISSIVE for select to public using (((is_public = true) OR is_campaign_member(id) OR is_admin() OR (owner_id = auth.uid())));
create policy "Signed-in create" on public.campaigns as PERMISSIVE for insert to public with check (((auth.uid() IS NOT NULL) AND ((owner_id = auth.uid()) OR is_admin())));
create policy "Members read" on public.character_changes as PERMISSIVE for select to public using ((((campaign_id IS NOT NULL) AND is_campaign_member(campaign_id)) OR ((campaign_id IS NULL) AND is_party_member(party_id)) OR is_admin()));
create policy "Members read" on public.characters as PERMISSIVE for select to public using ((((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR is_party_member(party_id) OR is_admin()));
create policy "Own insert" on public.characters as PERMISSIVE for insert to public with check (((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())));
create policy "Own update" on public.characters as PERMISSIVE for update to public using ((((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_party_member(party_id) AND (user_id = auth.uid())) OR is_party_dm(party_id) OR is_admin())) with check ((((party_id IS NULL) AND (campaign_id IS NULL) AND (user_id = auth.uid())) OR (is_party_member(party_id) AND (user_id = auth.uid())) OR is_party_dm(party_id) OR is_admin()));
create policy "Vault delete" on public.characters as PERMISSIVE for delete to public using (((party_id IS NULL) AND (campaign_id IS NULL) AND ((user_id = auth.uid()) OR is_admin())));
create policy "DM delete" on public.combatants as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.combatants as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.combatants as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.combatants as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Owner delete" on public.dm_animations as PERMISSIVE for delete to public using (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id)));
create policy "Owner insert" on public.dm_animations as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) AND (owner_id = auth.uid())));
create policy "Owner read" on public.dm_animations as PERMISSIVE for select to public using (((owner_id = auth.uid()) OR is_admin()));
create policy "Owner update" on public.dm_animations as PERMISSIVE for update to public using (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id))) with check (((owner_id = auth.uid()) AND is_campaign_dm(campaign_id)));
create policy "Members read" on public.dm_events as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Own requests read" on public.friend_requests as PERMISSIVE for select to public using (((from_user_id = auth.uid()) OR (to_user_id = auth.uid())));
create policy "Own friendships read" on public.friendships as PERMISSIVE for select to public using ((user_id = auth.uid()));
create policy "DM delete" on public.log_effects as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.log_effects as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.log_effects as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.log_effects as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.log_effects as PERMISSIVE for all to public using (true) with check (true);
create policy "DM delete" on public.log_entries as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.log_entries as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.log_entries as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.log_entries as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.map_cells as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.map_cells as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.map_cells as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.map_cells as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.map_markers as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.map_markers as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.map_markers as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.map_markers as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.maps as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.maps as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.maps as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.maps as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.messages as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.messages as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members insert" on public.messages as PERMISSIVE for insert to public with check ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Members read" on public.messages as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.music_state as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.music_state as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.music_state as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.music_state as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.music_state as PERMISSIVE for all to anon using (true);
create policy "DM delete" on public.npcs as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.npcs as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.npcs as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.npcs as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Party members read" on public.parties as PERMISSIVE for select to public using (is_party_member(id));
create policy "Party members read kick votes" on public.party_kick_votes as PERMISSIVE for select to public using (is_party_member(party_id));
create policy "Voter manages own kick vote" on public.party_kick_votes as PERMISSIVE for insert to public with check (((voter_user_id = auth.uid()) AND is_party_member(party_id)));
create policy "Voter removes own kick vote" on public.party_kick_votes as PERMISSIVE for delete to public using ((voter_user_id = auth.uid()));
create policy "DM delete" on public.party_locations as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.party_locations as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.party_locations as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.party_locations as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "anon all" on public.party_locations as PERMISSIVE for all to public using (true) with check (true);
create policy "Party members read" on public.party_members as PERMISSIVE for select to public using (((user_id = auth.uid()) OR is_party_member(party_id)));
create policy "Own profile delete" on public.profiles as PERMISSIVE for delete to public using ((user_id = auth.uid()));
create policy "Own profile update" on public.profiles as PERMISSIVE for update to public using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "Own profile write" on public.profiles as PERMISSIVE for insert to public with check ((user_id = auth.uid()));
create policy "Profiles read" on public.profiles as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));
create policy "owner all" on public.push_subscriptions as PERMISSIVE for all to public using ((auth.uid() = user_id)) with check ((auth.uid() = user_id));
create policy "DM delete" on public.quests as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM insert" on public.quests as PERMISSIVE for insert to public with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.quests as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members read" on public.quests as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "DM delete" on public.rolls as PERMISSIVE for delete to public using ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "DM update" on public.rolls as PERMISSIVE for update to public using ((is_campaign_dm(campaign_id) OR is_admin())) with check ((is_campaign_dm(campaign_id) OR is_admin()));
create policy "Members insert" on public.rolls as PERMISSIVE for insert to public with check ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Members read" on public.rolls as PERMISSIVE for select to public using ((is_campaign_member(campaign_id) OR is_admin()));
create policy "Admins update site settings" on public.site_settings as PERMISSIVE for update to public using (is_admin()) with check (is_admin());
create policy "Admins write site settings" on public.site_settings as PERMISSIVE for insert to public with check (is_admin());
create policy "Signed-in read site settings" on public.site_settings as PERMISSIVE for select to public using (((auth.uid() IS NOT NULL) AND (key = ANY (ARRAY['ai_chat_start'::text, 'ai_chat_end'::text]))));
create policy "Own rating delete" on public.starter_ratings as PERMISSIVE for delete to public using ((user_id = auth.uid()));
create policy "Own rating update" on public.starter_ratings as PERMISSIVE for update to public using (((user_id = auth.uid()) AND can_rate_starter(starter_id))) with check (((user_id = auth.uid()) AND can_rate_starter(starter_id)));
create policy "Own rating write" on public.starter_ratings as PERMISSIVE for insert to public with check (((user_id = auth.uid()) AND can_rate_starter(starter_id)));
create policy "Ratings read" on public.starter_ratings as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));
create policy "Starters read" on public.starters as PERMISSIVE for select to public using (true);
create policy "owner all" on public.stories as PERMISSIVE for all to authenticated using ((auth.uid() = owner_id)) with check (((auth.uid() = owner_id) AND ((campaign_id IS NULL) OR is_campaign_owner(campaign_id)) AND ((source_story_id IS NULL) OR is_my_story(source_story_id))));
create policy "Own story rating delete" on public.story_ratings as PERMISSIVE for delete to public using ((user_id = auth.uid()));
create policy "Own story rating insert" on public.story_ratings as PERMISSIVE for insert to public with check (((user_id = auth.uid()) AND can_rate_story(story_id)));
create policy "Own story rating update" on public.story_ratings as PERMISSIVE for update to public using (((user_id = auth.uid()) AND can_rate_story(story_id))) with check (((user_id = auth.uid()) AND can_rate_story(story_id)));
create policy "Story ratings read" on public.story_ratings as PERMISSIVE for select to public using ((user_id = auth.uid()));
create policy "DM delete" on public.table_saved_maps as PERMISSIVE for delete to public using ((is_party_dm(party_id) OR is_admin()));
create policy "DM insert" on public.table_saved_maps as PERMISSIVE for insert to public with check ((is_party_dm(party_id) OR is_admin()));
create policy "Members read" on public.table_saved_maps as PERMISSIVE for select to public using ((is_party_member(party_id) OR is_admin()));
create policy "Achievements read" on public.user_achievements as PERMISSIVE for select to public using ((auth.uid() IS NOT NULL));

-- 09_grants
revoke execute on function public.ai_key_clear(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.ai_key_read(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.ai_key_save(uuid,text) from public, anon, authenticated, service_role;
revoke execute on function public.ai_usage_today() from public, anon, authenticated, service_role;
revoke execute on function public.apply_character_change(uuid,jsonb,integer,text,text,integer,text) from public, anon, authenticated, service_role;
revoke execute on function public.auto_log_campaign_message() from public, anon, authenticated, service_role;
revoke execute on function public.block_campaign_move() from public, anon, authenticated, service_role;
revoke execute on function public.block_character_stat_change() from public, anon, authenticated, service_role;
revoke execute on function public.block_direct_campaign_state_change() from public, anon, authenticated, service_role;
revoke execute on function public.block_direct_share_change() from public, anon, authenticated, service_role;
revoke execute on function public.block_last_owner_leave() from public, anon, authenticated, service_role;
revoke execute on function public.block_party_move() from public, anon, authenticated, service_role;
revoke execute on function public.bring_vault_character(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.bump_character_revision() from public, anon, authenticated, service_role;
revoke execute on function public.can_be_dm(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.can_rate_campaign(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.can_rate_starter(text) from public, anon, authenticated, service_role;
revoke execute on function public.can_rate_story(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.cancel_campaign_invite(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.cancel_friend_request(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.check_achievements() from public, anon, authenticated, service_role;
revoke execute on function public.check_client_version() from public, anon, authenticated, service_role;
revoke execute on function public.copy_shared_story(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.create_character_at_table(uuid,jsonb) from public, anon, authenticated, service_role;
revoke execute on function public.create_party(text,text) from public, anon, authenticated, service_role;
revoke execute on function public.create_party_campaign(uuid,text,text,text,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.create_quest(uuid,text,text) from public, anon, authenticated, service_role;
revoke execute on function public.equip_spell(uuid,text,boolean,text,integer) from public, anon, authenticated, service_role;
revoke execute on function public.fire_dm_animation(uuid,uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.force_character_pending() from public, anon, authenticated, service_role;
revoke execute on function public.get_profile_scorecard(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.guard_campaign_delete() from public, anon, authenticated, service_role;
revoke execute on function public.guard_cutover_gate_state() from public, anon, authenticated, service_role;
revoke execute on function public.guard_party_delete() from public, anon, authenticated, service_role;
revoke execute on function public.guard_quest_activation() from public, anon, authenticated, service_role;
revoke execute on function public.is_admin() from public, anon, authenticated, service_role;
revoke execute on function public.is_campaign_dm(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.is_campaign_member(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.is_campaign_owner(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.is_gamer_tag_taken(text) from public, anon, authenticated, service_role;
revoke execute on function public.is_my_story(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.is_party_dm(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.is_party_member(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.join_campaign(uuid,text) from public, anon, authenticated, service_role;
revoke execute on function public.join_party(uuid,text) from public, anon, authenticated, service_role;
revoke execute on function public.kick_character(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.leave_campaign(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.leave_party(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.leave_table_character(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.list_shared_stories() from public, anon, authenticated, service_role;
revoke execute on function public.log_cantrip_cast(uuid,text) from public, anon, authenticated, service_role;
revoke execute on function public.log_ritual_cast(uuid,text) from public, anon, authenticated, service_role;
revoke execute on function public.maybe_auto_complete_campaign() from public, anon, authenticated, service_role;
revoke execute on function public.move_character(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.rate_campaign(uuid,integer) from public, anon, authenticated, service_role;
revoke execute on function public.rate_starter(text,integer) from public, anon, authenticated, service_role;
revoke execute on function public.rate_story(uuid,integer) from public, anon, authenticated, service_role;
revoke execute on function public.reassign_quest(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.reflash_dm_turn(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.remove_friend(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.remove_party_member(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.respond_campaign_invite(uuid,boolean) from public, anon, authenticated, service_role;
revoke execute on function public.respond_friend_request(uuid,boolean) from public, anon, authenticated, service_role;
revoke execute on function public.search_profiles_by_tag(text) from public, anon, authenticated, service_role;
revoke execute on function public.send_campaign_invite(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.send_friend_request(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.set_campaign_complete(uuid,boolean) from public, anon, authenticated, service_role;
revoke execute on function public.set_campaign_rating_updated_at() from public, anon, authenticated, service_role;
revoke execute on function public.set_party_active_campaign(uuid,uuid,text,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.set_quest_status(uuid,text) from public, anon, authenticated, service_role;
revoke execute on function public.set_starter_rating_updated_at() from public, anon, authenticated, service_role;
revoke execute on function public.set_updated_at() from public, anon, authenticated, service_role;
revoke execute on function public.share_story(uuid,boolean) from public, anon, authenticated, service_role;
revoke execute on function public.spell_level(text,text) from public, anon, authenticated, service_role;
revoke execute on function public.spell_names(text) from public, anon, authenticated, service_role;
revoke execute on function public.spell_slot_total(text,integer,integer) from public, anon, authenticated, service_role;
revoke execute on function public.spend_spell_slot(uuid,integer,integer,text) from public, anon, authenticated, service_role;
revoke execute on function public.story_image_public_url(uuid,text) from public, anon, authenticated, service_role;
revoke execute on function public.sync_campaign_players() from public, anon, authenticated, service_role;
revoke execute on function public.transfer_party_dm(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.undo_character_change(uuid) from public, anon, authenticated, service_role;
revoke execute on function public.validate_combatant_character() from public, anon, authenticated, service_role;
revoke execute on function public.vault_character_combat(uuid,uuid) from public, anon, authenticated, service_role;
revoke execute on function public.vote_to_kick(uuid,uuid) from public, anon, authenticated, service_role;
grant INSERT (created_at) on table public.admins to authenticated;
grant SELECT (created_at) on table public.admins to authenticated;
grant UPDATE (created_at) on table public.admins to authenticated;
grant INSERT (user_id) on table public.admins to authenticated;
grant SELECT (user_id) on table public.admins to authenticated;
grant UPDATE (user_id) on table public.admins to authenticated;
grant SELECT (enabled) on table public.ai_connections to authenticated;
grant UPDATE (enabled) on table public.ai_connections to authenticated;
grant SELECT (owner_id) on table public.ai_connections to authenticated;
grant INSERT (area_map_url) on table public.area_markers to authenticated;
grant SELECT (area_map_url) on table public.area_markers to authenticated;
grant UPDATE (area_map_url) on table public.area_markers to authenticated;
grant INSERT (campaign_id) on table public.area_markers to authenticated;
grant SELECT (campaign_id) on table public.area_markers to authenticated;
grant UPDATE (campaign_id) on table public.area_markers to authenticated;
grant INSERT (created_at) on table public.area_markers to authenticated;
grant SELECT (created_at) on table public.area_markers to authenticated;
grant UPDATE (created_at) on table public.area_markers to authenticated;
grant INSERT (grid_x) on table public.area_markers to authenticated;
grant SELECT (grid_x) on table public.area_markers to authenticated;
grant UPDATE (grid_x) on table public.area_markers to authenticated;
grant INSERT (grid_y) on table public.area_markers to authenticated;
grant SELECT (grid_y) on table public.area_markers to authenticated;
grant UPDATE (grid_y) on table public.area_markers to authenticated;
grant INSERT (id) on table public.area_markers to authenticated;
grant SELECT (id) on table public.area_markers to authenticated;
grant UPDATE (id) on table public.area_markers to authenticated;
grant INSERT (kind) on table public.area_markers to authenticated;
grant SELECT (kind) on table public.area_markers to authenticated;
grant UPDATE (kind) on table public.area_markers to authenticated;
grant INSERT (label) on table public.area_markers to authenticated;
grant SELECT (label) on table public.area_markers to authenticated;
grant UPDATE (label) on table public.area_markers to authenticated;
grant INSERT (area_map_url) on table public.battle_state to authenticated;
grant SELECT (area_map_url) on table public.battle_state to authenticated;
grant UPDATE (area_map_url) on table public.battle_state to authenticated;
grant INSERT (campaign_id) on table public.battle_state to authenticated;
grant SELECT (campaign_id) on table public.battle_state to authenticated;
grant UPDATE (campaign_id) on table public.battle_state to authenticated;
grant INSERT (current_combatant_id) on table public.battle_state to authenticated;
grant SELECT (current_combatant_id) on table public.battle_state to authenticated;
grant UPDATE (current_combatant_id) on table public.battle_state to authenticated;
grant INSERT (id) on table public.battle_state to authenticated;
grant SELECT (id) on table public.battle_state to authenticated;
grant UPDATE (id) on table public.battle_state to authenticated;
grant INSERT (round) on table public.battle_state to authenticated;
grant SELECT (round) on table public.battle_state to authenticated;
grant UPDATE (round) on table public.battle_state to authenticated;
grant INSERT (updated_at) on table public.battle_state to authenticated;
grant SELECT (updated_at) on table public.battle_state to authenticated;
grant UPDATE (updated_at) on table public.battle_state to authenticated;
grant INSERT (campaign_id) on table public.campaign_invites to authenticated;
grant SELECT (campaign_id) on table public.campaign_invites to authenticated;
grant UPDATE (campaign_id) on table public.campaign_invites to authenticated;
grant INSERT (campaign_name) on table public.campaign_invites to authenticated;
grant SELECT (campaign_name) on table public.campaign_invites to authenticated;
grant UPDATE (campaign_name) on table public.campaign_invites to authenticated;
grant INSERT (created_at) on table public.campaign_invites to authenticated;
grant SELECT (created_at) on table public.campaign_invites to authenticated;
grant UPDATE (created_at) on table public.campaign_invites to authenticated;
grant INSERT (from_user_id) on table public.campaign_invites to authenticated;
grant SELECT (from_user_id) on table public.campaign_invites to authenticated;
grant UPDATE (from_user_id) on table public.campaign_invites to authenticated;
grant INSERT (id) on table public.campaign_invites to authenticated;
grant SELECT (id) on table public.campaign_invites to authenticated;
grant UPDATE (id) on table public.campaign_invites to authenticated;
grant INSERT (responded_at) on table public.campaign_invites to authenticated;
grant SELECT (responded_at) on table public.campaign_invites to authenticated;
grant UPDATE (responded_at) on table public.campaign_invites to authenticated;
grant INSERT (status) on table public.campaign_invites to authenticated;
grant SELECT (status) on table public.campaign_invites to authenticated;
grant UPDATE (status) on table public.campaign_invites to authenticated;
grant INSERT (to_user_id) on table public.campaign_invites to authenticated;
grant SELECT (to_user_id) on table public.campaign_invites to authenticated;
grant UPDATE (to_user_id) on table public.campaign_invites to authenticated;
grant INSERT (campaign_id) on table public.campaign_members to authenticated;
grant SELECT (campaign_id) on table public.campaign_members to authenticated;
grant UPDATE (campaign_id) on table public.campaign_members to authenticated;
grant INSERT (joined_at) on table public.campaign_members to authenticated;
grant SELECT (joined_at) on table public.campaign_members to authenticated;
grant UPDATE (joined_at) on table public.campaign_members to authenticated;
grant INSERT (role) on table public.campaign_members to authenticated;
grant SELECT (role) on table public.campaign_members to authenticated;
grant UPDATE (role) on table public.campaign_members to authenticated;
grant INSERT (user_id) on table public.campaign_members to authenticated;
grant SELECT (user_id) on table public.campaign_members to authenticated;
grant UPDATE (user_id) on table public.campaign_members to authenticated;
grant INSERT (campaign_id) on table public.campaign_players to authenticated;
grant SELECT (campaign_id) on table public.campaign_players to authenticated;
grant UPDATE (campaign_id) on table public.campaign_players to authenticated;
grant INSERT (joined_at) on table public.campaign_players to authenticated;
grant SELECT (joined_at) on table public.campaign_players to authenticated;
grant UPDATE (joined_at) on table public.campaign_players to authenticated;
grant INSERT (left_at) on table public.campaign_players to authenticated;
grant SELECT (left_at) on table public.campaign_players to authenticated;
grant UPDATE (left_at) on table public.campaign_players to authenticated;
grant INSERT (user_id) on table public.campaign_players to authenticated;
grant SELECT (user_id) on table public.campaign_players to authenticated;
grant UPDATE (user_id) on table public.campaign_players to authenticated;
grant SELECT (campaign_id) on table public.campaign_ratings to authenticated;
grant SELECT (created_at) on table public.campaign_ratings to authenticated;
grant SELECT (rating) on table public.campaign_ratings to authenticated;
grant SELECT (updated_at) on table public.campaign_ratings to authenticated;
grant SELECT (user_id) on table public.campaign_ratings to authenticated;
grant SELECT (categories) on table public.campaigns to anon;
grant INSERT (categories) on table public.campaigns to authenticated;
grant SELECT (categories) on table public.campaigns to authenticated;
grant UPDATE (categories) on table public.campaigns to authenticated;
grant SELECT (completed_at) on table public.campaigns to anon;
grant INSERT (completed_at) on table public.campaigns to authenticated;
grant SELECT (completed_at) on table public.campaigns to authenticated;
grant UPDATE (completed_at) on table public.campaigns to authenticated;
grant SELECT (created_at) on table public.campaigns to anon;
grant INSERT (created_at) on table public.campaigns to authenticated;
grant SELECT (created_at) on table public.campaigns to authenticated;
grant UPDATE (created_at) on table public.campaigns to authenticated;
grant SELECT (id) on table public.campaigns to anon;
grant INSERT (id) on table public.campaigns to authenticated;
grant SELECT (id) on table public.campaigns to authenticated;
grant UPDATE (id) on table public.campaigns to authenticated;
grant SELECT (is_public) on table public.campaigns to anon;
grant INSERT (is_public) on table public.campaigns to authenticated;
grant SELECT (is_public) on table public.campaigns to authenticated;
grant UPDATE (is_public) on table public.campaigns to authenticated;
grant SELECT (join_code) on table public.campaigns to anon;
grant INSERT (join_code) on table public.campaigns to authenticated;
grant SELECT (join_code) on table public.campaigns to authenticated;
grant UPDATE (join_code) on table public.campaigns to authenticated;
grant SELECT (name) on table public.campaigns to anon;
grant INSERT (name) on table public.campaigns to authenticated;
grant SELECT (name) on table public.campaigns to authenticated;
grant UPDATE (name) on table public.campaigns to authenticated;
grant SELECT (owner_id) on table public.campaigns to anon;
grant INSERT (owner_id) on table public.campaigns to authenticated;
grant SELECT (owner_id) on table public.campaigns to authenticated;
grant UPDATE (owner_id) on table public.campaigns to authenticated;
grant SELECT (party_id) on table public.campaigns to anon;
grant INSERT (party_id) on table public.campaigns to authenticated;
grant SELECT (party_id) on table public.campaigns to authenticated;
grant UPDATE (party_id) on table public.campaigns to authenticated;
grant SELECT (starter_id) on table public.campaigns to anon;
grant INSERT (starter_id) on table public.campaigns to authenticated;
grant SELECT (starter_id) on table public.campaigns to authenticated;
grant UPDATE (starter_id) on table public.campaigns to authenticated;
grant SELECT (amount) on table public.character_changes to authenticated;
grant SELECT (campaign_id) on table public.character_changes to authenticated;
grant SELECT (character_id) on table public.character_changes to authenticated;
grant SELECT (created_at) on table public.character_changes to authenticated;
grant SELECT (detail) on table public.character_changes to authenticated;
grant SELECT (id) on table public.character_changes to authenticated;
grant SELECT (kind) on table public.character_changes to authenticated;
grant SELECT (meta) on table public.character_changes to authenticated;
grant SELECT (source) on table public.character_changes to authenticated;
grant SELECT (undone) on table public.character_changes to authenticated;
grant INSERT (ac) on table public.characters to authenticated;
grant SELECT (ac) on table public.characters to authenticated;
grant UPDATE (ac) on table public.characters to authenticated;
grant INSERT (alignment) on table public.characters to authenticated;
grant SELECT (alignment) on table public.characters to authenticated;
grant UPDATE (alignment) on table public.characters to authenticated;
grant INSERT (attacks) on table public.characters to authenticated;
grant SELECT (attacks) on table public.characters to authenticated;
grant UPDATE (attacks) on table public.characters to authenticated;
grant INSERT (background) on table public.characters to authenticated;
grant SELECT (background) on table public.characters to authenticated;
grant UPDATE (background) on table public.characters to authenticated;
grant INSERT (bonds) on table public.characters to authenticated;
grant SELECT (bonds) on table public.characters to authenticated;
grant UPDATE (bonds) on table public.characters to authenticated;
grant INSERT (campaign_id) on table public.characters to authenticated;
grant SELECT (campaign_id) on table public.characters to authenticated;
grant UPDATE (campaign_id) on table public.characters to authenticated;
grant INSERT (cha) on table public.characters to authenticated;
grant SELECT (cha) on table public.characters to authenticated;
grant UPDATE (cha) on table public.characters to authenticated;
grant INSERT (class) on table public.characters to authenticated;
grant SELECT (class) on table public.characters to authenticated;
grant UPDATE (class) on table public.characters to authenticated;
grant INSERT (con) on table public.characters to authenticated;
grant SELECT (con) on table public.characters to authenticated;
grant UPDATE (con) on table public.characters to authenticated;
grant INSERT (death_save_failures) on table public.characters to authenticated;
grant SELECT (death_save_failures) on table public.characters to authenticated;
grant UPDATE (death_save_failures) on table public.characters to authenticated;
grant INSERT (death_save_successes) on table public.characters to authenticated;
grant SELECT (death_save_successes) on table public.characters to authenticated;
grant UPDATE (death_save_successes) on table public.characters to authenticated;
grant INSERT (dex) on table public.characters to authenticated;
grant SELECT (dex) on table public.characters to authenticated;
grant UPDATE (dex) on table public.characters to authenticated;
grant INSERT (dismissed) on table public.characters to authenticated;
grant SELECT (dismissed) on table public.characters to authenticated;
grant UPDATE (dismissed) on table public.characters to authenticated;
grant INSERT (features) on table public.characters to authenticated;
grant SELECT (features) on table public.characters to authenticated;
grant UPDATE (features) on table public.characters to authenticated;
grant INSERT (flaws) on table public.characters to authenticated;
grant SELECT (flaws) on table public.characters to authenticated;
grant UPDATE (flaws) on table public.characters to authenticated;
grant INSERT (gold) on table public.characters to authenticated;
grant SELECT (gold) on table public.characters to authenticated;
grant UPDATE (gold) on table public.characters to authenticated;
grant INSERT (hit_dice_used) on table public.characters to authenticated;
grant SELECT (hit_dice_used) on table public.characters to authenticated;
grant UPDATE (hit_dice_used) on table public.characters to authenticated;
grant INSERT (hp) on table public.characters to authenticated;
grant SELECT (hp) on table public.characters to authenticated;
grant UPDATE (hp) on table public.characters to authenticated;
grant INSERT (id) on table public.characters to authenticated;
grant SELECT (id) on table public.characters to authenticated;
grant UPDATE (id) on table public.characters to authenticated;
grant INSERT (ideals) on table public.characters to authenticated;
grant SELECT (ideals) on table public.characters to authenticated;
grant UPDATE (ideals) on table public.characters to authenticated;
grant INSERT (image_url) on table public.characters to authenticated;
grant SELECT (image_url) on table public.characters to authenticated;
grant UPDATE (image_url) on table public.characters to authenticated;
grant INSERT ("int") on table public.characters to authenticated;
grant SELECT ("int") on table public.characters to authenticated;
grant UPDATE ("int") on table public.characters to authenticated;
grant INSERT (inventory) on table public.characters to authenticated;
grant SELECT (inventory) on table public.characters to authenticated;
grant UPDATE (inventory) on table public.characters to authenticated;
grant INSERT (join_mode) on table public.characters to authenticated;
grant SELECT (join_mode) on table public.characters to authenticated;
grant UPDATE (join_mode) on table public.characters to authenticated;
grant INSERT (level) on table public.characters to authenticated;
grant SELECT (level) on table public.characters to authenticated;
grant UPDATE (level) on table public.characters to authenticated;
grant INSERT (max_hp) on table public.characters to authenticated;
grant SELECT (max_hp) on table public.characters to authenticated;
grant UPDATE (max_hp) on table public.characters to authenticated;
grant INSERT (name) on table public.characters to authenticated;
grant SELECT (name) on table public.characters to authenticated;
grant UPDATE (name) on table public.characters to authenticated;
grant INSERT (notes) on table public.characters to authenticated;
grant SELECT (notes) on table public.characters to authenticated;
grant UPDATE (notes) on table public.characters to authenticated;
grant INSERT (party_id) on table public.characters to authenticated;
grant SELECT (party_id) on table public.characters to authenticated;
grant UPDATE (party_id) on table public.characters to authenticated;
grant INSERT (personality_traits) on table public.characters to authenticated;
grant SELECT (personality_traits) on table public.characters to authenticated;
grant UPDATE (personality_traits) on table public.characters to authenticated;
grant INSERT (player) on table public.characters to authenticated;
grant SELECT (player) on table public.characters to authenticated;
grant UPDATE (player) on table public.characters to authenticated;
grant INSERT (race) on table public.characters to authenticated;
grant SELECT (race) on table public.characters to authenticated;
grant UPDATE (race) on table public.characters to authenticated;
grant INSERT (revision) on table public.characters to authenticated;
grant SELECT (revision) on table public.characters to authenticated;
grant UPDATE (revision) on table public.characters to authenticated;
grant INSERT (skills) on table public.characters to authenticated;
grant SELECT (skills) on table public.characters to authenticated;
grant UPDATE (skills) on table public.characters to authenticated;
grant INSERT (slots_used) on table public.characters to authenticated;
grant SELECT (slots_used) on table public.characters to authenticated;
grant UPDATE (slots_used) on table public.characters to authenticated;
grant INSERT (spellbook) on table public.characters to authenticated;
grant SELECT (spellbook) on table public.characters to authenticated;
grant UPDATE (spellbook) on table public.characters to authenticated;
grant INSERT (spells) on table public.characters to authenticated;
grant SELECT (spells) on table public.characters to authenticated;
grant UPDATE (spells) on table public.characters to authenticated;
grant INSERT (status) on table public.characters to authenticated;
grant SELECT (status) on table public.characters to authenticated;
grant UPDATE (status) on table public.characters to authenticated;
grant INSERT (str) on table public.characters to authenticated;
grant SELECT (str) on table public.characters to authenticated;
grant UPDATE (str) on table public.characters to authenticated;
grant INSERT (temp_hp) on table public.characters to authenticated;
grant SELECT (temp_hp) on table public.characters to authenticated;
grant UPDATE (temp_hp) on table public.characters to authenticated;
grant INSERT (updated_at) on table public.characters to authenticated;
grant SELECT (updated_at) on table public.characters to authenticated;
grant UPDATE (updated_at) on table public.characters to authenticated;
grant INSERT (user_id) on table public.characters to authenticated;
grant SELECT (user_id) on table public.characters to authenticated;
grant UPDATE (user_id) on table public.characters to authenticated;
grant INSERT (wis) on table public.characters to authenticated;
grant SELECT (wis) on table public.characters to authenticated;
grant UPDATE (wis) on table public.characters to authenticated;
grant INSERT (xp) on table public.characters to authenticated;
grant SELECT (xp) on table public.characters to authenticated;
grant UPDATE (xp) on table public.characters to authenticated;
grant INSERT (campaign_id) on table public.combatants to authenticated;
grant SELECT (campaign_id) on table public.combatants to authenticated;
grant UPDATE (campaign_id) on table public.combatants to authenticated;
grant INSERT (character_id) on table public.combatants to authenticated;
grant SELECT (character_id) on table public.combatants to authenticated;
grant UPDATE (character_id) on table public.combatants to authenticated;
grant INSERT (created_at) on table public.combatants to authenticated;
grant SELECT (created_at) on table public.combatants to authenticated;
grant UPDATE (created_at) on table public.combatants to authenticated;
grant INSERT (grid_x) on table public.combatants to authenticated;
grant SELECT (grid_x) on table public.combatants to authenticated;
grant UPDATE (grid_x) on table public.combatants to authenticated;
grant INSERT (grid_y) on table public.combatants to authenticated;
grant SELECT (grid_y) on table public.combatants to authenticated;
grant UPDATE (grid_y) on table public.combatants to authenticated;
grant INSERT (hp) on table public.combatants to authenticated;
grant SELECT (hp) on table public.combatants to authenticated;
grant UPDATE (hp) on table public.combatants to authenticated;
grant INSERT (id) on table public.combatants to authenticated;
grant SELECT (id) on table public.combatants to authenticated;
grant UPDATE (id) on table public.combatants to authenticated;
grant INSERT (initiative) on table public.combatants to authenticated;
grant SELECT (initiative) on table public.combatants to authenticated;
grant UPDATE (initiative) on table public.combatants to authenticated;
grant INSERT (max_hp) on table public.combatants to authenticated;
grant SELECT (max_hp) on table public.combatants to authenticated;
grant UPDATE (max_hp) on table public.combatants to authenticated;
grant INSERT (name) on table public.combatants to authenticated;
grant SELECT (name) on table public.combatants to authenticated;
grant UPDATE (name) on table public.combatants to authenticated;
grant INSERT (note) on table public.combatants to authenticated;
grant SELECT (note) on table public.combatants to authenticated;
grant UPDATE (note) on table public.combatants to authenticated;
grant INSERT (side) on table public.combatants to authenticated;
grant SELECT (side) on table public.combatants to authenticated;
grant UPDATE (side) on table public.combatants to authenticated;
grant INSERT (speed) on table public.combatants to authenticated;
grant SELECT (speed) on table public.combatants to authenticated;
grant UPDATE (speed) on table public.combatants to authenticated;
grant INSERT (campaign_id) on table public.dm_animations to authenticated;
grant SELECT (campaign_id) on table public.dm_animations to authenticated;
grant INSERT (created_at) on table public.dm_animations to authenticated;
grant SELECT (created_at) on table public.dm_animations to authenticated;
grant INSERT (effect) on table public.dm_animations to authenticated;
grant SELECT (effect) on table public.dm_animations to authenticated;
grant UPDATE (effect) on table public.dm_animations to authenticated;
grant INSERT (id) on table public.dm_animations to authenticated;
grant SELECT (id) on table public.dm_animations to authenticated;
grant INSERT (name) on table public.dm_animations to authenticated;
grant SELECT (name) on table public.dm_animations to authenticated;
grant UPDATE (name) on table public.dm_animations to authenticated;
grant INSERT (owner_id) on table public.dm_animations to authenticated;
grant SELECT (owner_id) on table public.dm_animations to authenticated;
grant INSERT (text) on table public.dm_animations to authenticated;
grant SELECT (text) on table public.dm_animations to authenticated;
grant UPDATE (text) on table public.dm_animations to authenticated;
grant SELECT (animation_id) on table public.dm_events to authenticated;
grant SELECT (campaign_id) on table public.dm_events to authenticated;
grant SELECT (created_at) on table public.dm_events to authenticated;
grant SELECT (created_by) on table public.dm_events to authenticated;
grant SELECT (effect) on table public.dm_events to authenticated;
grant SELECT (id) on table public.dm_events to authenticated;
grant SELECT (kind) on table public.dm_events to authenticated;
grant SELECT (target_character) on table public.dm_events to authenticated;
grant SELECT (target_combatant) on table public.dm_events to authenticated;
grant SELECT (text) on table public.dm_events to authenticated;
grant INSERT (created_at) on table public.friend_requests to authenticated;
grant SELECT (created_at) on table public.friend_requests to authenticated;
grant UPDATE (created_at) on table public.friend_requests to authenticated;
grant INSERT (from_user_id) on table public.friend_requests to authenticated;
grant SELECT (from_user_id) on table public.friend_requests to authenticated;
grant UPDATE (from_user_id) on table public.friend_requests to authenticated;
grant INSERT (id) on table public.friend_requests to authenticated;
grant SELECT (id) on table public.friend_requests to authenticated;
grant UPDATE (id) on table public.friend_requests to authenticated;
grant INSERT (responded_at) on table public.friend_requests to authenticated;
grant SELECT (responded_at) on table public.friend_requests to authenticated;
grant UPDATE (responded_at) on table public.friend_requests to authenticated;
grant INSERT (status) on table public.friend_requests to authenticated;
grant SELECT (status) on table public.friend_requests to authenticated;
grant UPDATE (status) on table public.friend_requests to authenticated;
grant INSERT (to_user_id) on table public.friend_requests to authenticated;
grant SELECT (to_user_id) on table public.friend_requests to authenticated;
grant UPDATE (to_user_id) on table public.friend_requests to authenticated;
grant INSERT (created_at) on table public.friendships to authenticated;
grant SELECT (created_at) on table public.friendships to authenticated;
grant UPDATE (created_at) on table public.friendships to authenticated;
grant INSERT (friend_id) on table public.friendships to authenticated;
grant SELECT (friend_id) on table public.friendships to authenticated;
grant UPDATE (friend_id) on table public.friendships to authenticated;
grant INSERT (user_id) on table public.friendships to authenticated;
grant SELECT (user_id) on table public.friendships to authenticated;
grant UPDATE (user_id) on table public.friendships to authenticated;
grant INSERT (amount) on table public.log_effects to authenticated;
grant SELECT (amount) on table public.log_effects to authenticated;
grant UPDATE (amount) on table public.log_effects to authenticated;
grant INSERT (campaign_id) on table public.log_effects to authenticated;
grant SELECT (campaign_id) on table public.log_effects to authenticated;
grant UPDATE (campaign_id) on table public.log_effects to authenticated;
grant INSERT (created_at) on table public.log_effects to authenticated;
grant SELECT (created_at) on table public.log_effects to authenticated;
grant UPDATE (created_at) on table public.log_effects to authenticated;
grant INSERT (id) on table public.log_effects to authenticated;
grant SELECT (id) on table public.log_effects to authenticated;
grant UPDATE (id) on table public.log_effects to authenticated;
grant INSERT (item) on table public.log_effects to authenticated;
grant SELECT (item) on table public.log_effects to authenticated;
grant UPDATE (item) on table public.log_effects to authenticated;
grant INSERT (kind) on table public.log_effects to authenticated;
grant SELECT (kind) on table public.log_effects to authenticated;
grant UPDATE (kind) on table public.log_effects to authenticated;
grant INSERT (log_id) on table public.log_effects to authenticated;
grant SELECT (log_id) on table public.log_effects to authenticated;
grant UPDATE (log_id) on table public.log_effects to authenticated;
grant INSERT (target) on table public.log_effects to authenticated;
grant SELECT (target) on table public.log_effects to authenticated;
grant UPDATE (target) on table public.log_effects to authenticated;
grant INSERT (area_map_url) on table public.log_entries to authenticated;
grant SELECT (area_map_url) on table public.log_entries to authenticated;
grant UPDATE (area_map_url) on table public.log_entries to authenticated;
grant INSERT (body) on table public.log_entries to authenticated;
grant SELECT (body) on table public.log_entries to authenticated;
grant UPDATE (body) on table public.log_entries to authenticated;
grant INSERT (campaign_id) on table public.log_entries to authenticated;
grant SELECT (campaign_id) on table public.log_entries to authenticated;
grant UPDATE (campaign_id) on table public.log_entries to authenticated;
grant INSERT (created_at) on table public.log_entries to authenticated;
grant SELECT (created_at) on table public.log_entries to authenticated;
grant UPDATE (created_at) on table public.log_entries to authenticated;
grant INSERT (id) on table public.log_entries to authenticated;
grant SELECT (id) on table public.log_entries to authenticated;
grant UPDATE (id) on table public.log_entries to authenticated;
grant INSERT (is_mechanics) on table public.log_entries to authenticated;
grant SELECT (is_mechanics) on table public.log_entries to authenticated;
grant UPDATE (is_mechanics) on table public.log_entries to authenticated;
grant INSERT (title) on table public.log_entries to authenticated;
grant SELECT (title) on table public.log_entries to authenticated;
grant UPDATE (title) on table public.log_entries to authenticated;
grant INSERT (campaign_id) on table public.map_cells to authenticated;
grant SELECT (campaign_id) on table public.map_cells to authenticated;
grant UPDATE (campaign_id) on table public.map_cells to authenticated;
grant INSERT (created_at) on table public.map_cells to authenticated;
grant SELECT (created_at) on table public.map_cells to authenticated;
grant UPDATE (created_at) on table public.map_cells to authenticated;
grant INSERT (id) on table public.map_cells to authenticated;
grant SELECT (id) on table public.map_cells to authenticated;
grant UPDATE (id) on table public.map_cells to authenticated;
grant INSERT (map_id) on table public.map_cells to authenticated;
grant SELECT (map_id) on table public.map_cells to authenticated;
grant UPDATE (map_id) on table public.map_cells to authenticated;
grant INSERT (revealed) on table public.map_cells to authenticated;
grant SELECT (revealed) on table public.map_cells to authenticated;
grant UPDATE (revealed) on table public.map_cells to authenticated;
grant INSERT (x) on table public.map_cells to authenticated;
grant SELECT (x) on table public.map_cells to authenticated;
grant UPDATE (x) on table public.map_cells to authenticated;
grant INSERT (y) on table public.map_cells to authenticated;
grant SELECT (y) on table public.map_cells to authenticated;
grant UPDATE (y) on table public.map_cells to authenticated;
grant INSERT (area_map_url) on table public.map_markers to authenticated;
grant SELECT (area_map_url) on table public.map_markers to authenticated;
grant UPDATE (area_map_url) on table public.map_markers to authenticated;
grant INSERT (campaign_id) on table public.map_markers to authenticated;
grant SELECT (campaign_id) on table public.map_markers to authenticated;
grant UPDATE (campaign_id) on table public.map_markers to authenticated;
grant INSERT (created_at) on table public.map_markers to authenticated;
grant SELECT (created_at) on table public.map_markers to authenticated;
grant UPDATE (created_at) on table public.map_markers to authenticated;
grant INSERT (id) on table public.map_markers to authenticated;
grant SELECT (id) on table public.map_markers to authenticated;
grant UPDATE (id) on table public.map_markers to authenticated;
grant INSERT (kind) on table public.map_markers to authenticated;
grant SELECT (kind) on table public.map_markers to authenticated;
grant UPDATE (kind) on table public.map_markers to authenticated;
grant INSERT (label) on table public.map_markers to authenticated;
grant SELECT (label) on table public.map_markers to authenticated;
grant UPDATE (label) on table public.map_markers to authenticated;
grant INSERT (map_id) on table public.map_markers to authenticated;
grant SELECT (map_id) on table public.map_markers to authenticated;
grant UPDATE (map_id) on table public.map_markers to authenticated;
grant INSERT (visited) on table public.map_markers to authenticated;
grant SELECT (visited) on table public.map_markers to authenticated;
grant UPDATE (visited) on table public.map_markers to authenticated;
grant INSERT (x) on table public.map_markers to authenticated;
grant SELECT (x) on table public.map_markers to authenticated;
grant UPDATE (x) on table public.map_markers to authenticated;
grant INSERT (y) on table public.map_markers to authenticated;
grant SELECT (y) on table public.map_markers to authenticated;
grant UPDATE (y) on table public.map_markers to authenticated;
grant INSERT (campaign_id) on table public.maps to authenticated;
grant SELECT (campaign_id) on table public.maps to authenticated;
grant UPDATE (campaign_id) on table public.maps to authenticated;
grant INSERT (created_at) on table public.maps to authenticated;
grant SELECT (created_at) on table public.maps to authenticated;
grant UPDATE (created_at) on table public.maps to authenticated;
grant INSERT (id) on table public.maps to authenticated;
grant SELECT (id) on table public.maps to authenticated;
grant UPDATE (id) on table public.maps to authenticated;
grant INSERT (image_url) on table public.maps to authenticated;
grant SELECT (image_url) on table public.maps to authenticated;
grant UPDATE (image_url) on table public.maps to authenticated;
grant INSERT (name) on table public.maps to authenticated;
grant SELECT (name) on table public.maps to authenticated;
grant UPDATE (name) on table public.maps to authenticated;
grant INSERT (author) on table public.messages to authenticated;
grant SELECT (author) on table public.messages to authenticated;
grant UPDATE (author) on table public.messages to authenticated;
grant INSERT (body) on table public.messages to authenticated;
grant SELECT (body) on table public.messages to authenticated;
grant UPDATE (body) on table public.messages to authenticated;
grant INSERT (campaign_id) on table public.messages to authenticated;
grant SELECT (campaign_id) on table public.messages to authenticated;
grant UPDATE (campaign_id) on table public.messages to authenticated;
grant INSERT (created_at) on table public.messages to authenticated;
grant SELECT (created_at) on table public.messages to authenticated;
grant UPDATE (created_at) on table public.messages to authenticated;
grant INSERT (id) on table public.messages to authenticated;
grant SELECT (id) on table public.messages to authenticated;
grant UPDATE (id) on table public.messages to authenticated;
grant INSERT (campaign_id) on table public.music_state to authenticated;
grant SELECT (campaign_id) on table public.music_state to authenticated;
grant UPDATE (campaign_id) on table public.music_state to authenticated;
grant INSERT (id) on table public.music_state to authenticated;
grant SELECT (id) on table public.music_state to authenticated;
grant UPDATE (id) on table public.music_state to authenticated;
grant INSERT (mood) on table public.music_state to authenticated;
grant SELECT (mood) on table public.music_state to authenticated;
grant UPDATE (mood) on table public.music_state to authenticated;
grant INSERT (playing) on table public.music_state to authenticated;
grant SELECT (playing) on table public.music_state to authenticated;
grant UPDATE (playing) on table public.music_state to authenticated;
grant INSERT (started_at) on table public.music_state to authenticated;
grant SELECT (started_at) on table public.music_state to authenticated;
grant UPDATE (started_at) on table public.music_state to authenticated;
grant INSERT (started_by) on table public.music_state to authenticated;
grant SELECT (started_by) on table public.music_state to authenticated;
grant UPDATE (started_by) on table public.music_state to authenticated;
grant INSERT (track) on table public.music_state to authenticated;
grant SELECT (track) on table public.music_state to authenticated;
grant UPDATE (track) on table public.music_state to authenticated;
grant INSERT (updated_at) on table public.music_state to authenticated;
grant SELECT (updated_at) on table public.music_state to authenticated;
grant UPDATE (updated_at) on table public.music_state to authenticated;
grant INSERT (area_map_url) on table public.npcs to authenticated;
grant SELECT (area_map_url) on table public.npcs to authenticated;
grant UPDATE (area_map_url) on table public.npcs to authenticated;
grant INSERT (campaign_id) on table public.npcs to authenticated;
grant SELECT (campaign_id) on table public.npcs to authenticated;
grant UPDATE (campaign_id) on table public.npcs to authenticated;
grant INSERT (created_at) on table public.npcs to authenticated;
grant SELECT (created_at) on table public.npcs to authenticated;
grant UPDATE (created_at) on table public.npcs to authenticated;
grant INSERT (id) on table public.npcs to authenticated;
grant SELECT (id) on table public.npcs to authenticated;
grant UPDATE (id) on table public.npcs to authenticated;
grant INSERT (image_url) on table public.npcs to authenticated;
grant SELECT (image_url) on table public.npcs to authenticated;
grant UPDATE (image_url) on table public.npcs to authenticated;
grant INSERT (kind) on table public.npcs to authenticated;
grant SELECT (kind) on table public.npcs to authenticated;
grant UPDATE (kind) on table public.npcs to authenticated;
grant INSERT (name) on table public.npcs to authenticated;
grant SELECT (name) on table public.npcs to authenticated;
grant UPDATE (name) on table public.npcs to authenticated;
grant INSERT (notes) on table public.npcs to authenticated;
grant SELECT (notes) on table public.npcs to authenticated;
grant UPDATE (notes) on table public.npcs to authenticated;
grant INSERT (visited) on table public.npcs to authenticated;
grant SELECT (visited) on table public.npcs to authenticated;
grant UPDATE (visited) on table public.npcs to authenticated;
grant INSERT (active_campaign_id) on table public.parties to authenticated;
grant SELECT (active_campaign_id) on table public.parties to authenticated;
grant UPDATE (active_campaign_id) on table public.parties to authenticated;
grant INSERT (created_at) on table public.parties to authenticated;
grant SELECT (created_at) on table public.parties to authenticated;
grant UPDATE (created_at) on table public.parties to authenticated;
grant INSERT (created_by) on table public.parties to authenticated;
grant SELECT (created_by) on table public.parties to authenticated;
grant UPDATE (created_by) on table public.parties to authenticated;
grant INSERT (id) on table public.parties to authenticated;
grant SELECT (id) on table public.parties to authenticated;
grant UPDATE (id) on table public.parties to authenticated;
grant INSERT (is_public) on table public.parties to authenticated;
grant SELECT (is_public) on table public.parties to authenticated;
grant UPDATE (is_public) on table public.parties to authenticated;
grant INSERT (join_code) on table public.parties to authenticated;
grant SELECT (join_code) on table public.parties to authenticated;
grant UPDATE (join_code) on table public.parties to authenticated;
grant INSERT (name) on table public.parties to authenticated;
grant SELECT (name) on table public.parties to authenticated;
grant UPDATE (name) on table public.parties to authenticated;
grant SELECT (created_at) on table public.party_kick_votes to authenticated;
grant UPDATE (created_at) on table public.party_kick_votes to authenticated;
grant SELECT (party_id) on table public.party_kick_votes to authenticated;
grant UPDATE (party_id) on table public.party_kick_votes to authenticated;
grant SELECT (target_user_id) on table public.party_kick_votes to authenticated;
grant UPDATE (target_user_id) on table public.party_kick_votes to authenticated;
grant SELECT (voter_user_id) on table public.party_kick_votes to authenticated;
grant UPDATE (voter_user_id) on table public.party_kick_votes to authenticated;
grant INSERT (campaign_id) on table public.party_locations to authenticated;
grant SELECT (campaign_id) on table public.party_locations to authenticated;
grant UPDATE (campaign_id) on table public.party_locations to authenticated;
grant INSERT (created_at) on table public.party_locations to authenticated;
grant SELECT (created_at) on table public.party_locations to authenticated;
grant UPDATE (created_at) on table public.party_locations to authenticated;
grant INSERT (id) on table public.party_locations to authenticated;
grant SELECT (id) on table public.party_locations to authenticated;
grant UPDATE (id) on table public.party_locations to authenticated;
grant INSERT (label) on table public.party_locations to authenticated;
grant SELECT (label) on table public.party_locations to authenticated;
grant UPDATE (label) on table public.party_locations to authenticated;
grant INSERT (log_id) on table public.party_locations to authenticated;
grant SELECT (log_id) on table public.party_locations to authenticated;
grant UPDATE (log_id) on table public.party_locations to authenticated;
grant INSERT (marker_id) on table public.party_locations to authenticated;
grant SELECT (marker_id) on table public.party_locations to authenticated;
grant UPDATE (marker_id) on table public.party_locations to authenticated;
grant INSERT (joined_at) on table public.party_members to authenticated;
grant SELECT (joined_at) on table public.party_members to authenticated;
grant UPDATE (joined_at) on table public.party_members to authenticated;
grant INSERT (party_id) on table public.party_members to authenticated;
grant SELECT (party_id) on table public.party_members to authenticated;
grant UPDATE (party_id) on table public.party_members to authenticated;
grant INSERT (role) on table public.party_members to authenticated;
grant SELECT (role) on table public.party_members to authenticated;
grant UPDATE (role) on table public.party_members to authenticated;
grant INSERT (user_id) on table public.party_members to authenticated;
grant SELECT (user_id) on table public.party_members to authenticated;
grant UPDATE (user_id) on table public.party_members to authenticated;
grant INSERT (bio) on table public.profiles to authenticated;
grant SELECT (bio) on table public.profiles to authenticated;
grant UPDATE (bio) on table public.profiles to authenticated;
grant INSERT (display_name) on table public.profiles to authenticated;
grant SELECT (display_name) on table public.profiles to authenticated;
grant UPDATE (display_name) on table public.profiles to authenticated;
grant INSERT (looking_for) on table public.profiles to authenticated;
grant SELECT (looking_for) on table public.profiles to authenticated;
grant UPDATE (looking_for) on table public.profiles to authenticated;
grant INSERT (updated_at) on table public.profiles to authenticated;
grant SELECT (updated_at) on table public.profiles to authenticated;
grant UPDATE (updated_at) on table public.profiles to authenticated;
grant INSERT (user_id) on table public.profiles to authenticated;
grant SELECT (user_id) on table public.profiles to authenticated;
grant UPDATE (user_id) on table public.profiles to authenticated;
grant INSERT (auth) on table public.push_subscriptions to anon;
grant SELECT (auth) on table public.push_subscriptions to anon;
grant UPDATE (auth) on table public.push_subscriptions to anon;
grant INSERT (auth) on table public.push_subscriptions to authenticated;
grant SELECT (auth) on table public.push_subscriptions to authenticated;
grant UPDATE (auth) on table public.push_subscriptions to authenticated;
grant INSERT (campaign_id) on table public.push_subscriptions to anon;
grant SELECT (campaign_id) on table public.push_subscriptions to anon;
grant UPDATE (campaign_id) on table public.push_subscriptions to anon;
grant INSERT (campaign_id) on table public.push_subscriptions to authenticated;
grant SELECT (campaign_id) on table public.push_subscriptions to authenticated;
grant UPDATE (campaign_id) on table public.push_subscriptions to authenticated;
grant INSERT (created_at) on table public.push_subscriptions to anon;
grant SELECT (created_at) on table public.push_subscriptions to anon;
grant UPDATE (created_at) on table public.push_subscriptions to anon;
grant INSERT (created_at) on table public.push_subscriptions to authenticated;
grant SELECT (created_at) on table public.push_subscriptions to authenticated;
grant UPDATE (created_at) on table public.push_subscriptions to authenticated;
grant INSERT (enabled) on table public.push_subscriptions to anon;
grant SELECT (enabled) on table public.push_subscriptions to anon;
grant UPDATE (enabled) on table public.push_subscriptions to anon;
grant INSERT (enabled) on table public.push_subscriptions to authenticated;
grant SELECT (enabled) on table public.push_subscriptions to authenticated;
grant UPDATE (enabled) on table public.push_subscriptions to authenticated;
grant INSERT (endpoint) on table public.push_subscriptions to anon;
grant SELECT (endpoint) on table public.push_subscriptions to anon;
grant UPDATE (endpoint) on table public.push_subscriptions to anon;
grant INSERT (endpoint) on table public.push_subscriptions to authenticated;
grant SELECT (endpoint) on table public.push_subscriptions to authenticated;
grant UPDATE (endpoint) on table public.push_subscriptions to authenticated;
grant INSERT (id) on table public.push_subscriptions to anon;
grant SELECT (id) on table public.push_subscriptions to anon;
grant UPDATE (id) on table public.push_subscriptions to anon;
grant INSERT (id) on table public.push_subscriptions to authenticated;
grant SELECT (id) on table public.push_subscriptions to authenticated;
grant UPDATE (id) on table public.push_subscriptions to authenticated;
grant INSERT (label) on table public.push_subscriptions to anon;
grant SELECT (label) on table public.push_subscriptions to anon;
grant UPDATE (label) on table public.push_subscriptions to anon;
grant INSERT (label) on table public.push_subscriptions to authenticated;
grant SELECT (label) on table public.push_subscriptions to authenticated;
grant UPDATE (label) on table public.push_subscriptions to authenticated;
grant INSERT (p256dh) on table public.push_subscriptions to anon;
grant SELECT (p256dh) on table public.push_subscriptions to anon;
grant UPDATE (p256dh) on table public.push_subscriptions to anon;
grant INSERT (p256dh) on table public.push_subscriptions to authenticated;
grant SELECT (p256dh) on table public.push_subscriptions to authenticated;
grant UPDATE (p256dh) on table public.push_subscriptions to authenticated;
grant INSERT (user_id) on table public.push_subscriptions to anon;
grant SELECT (user_id) on table public.push_subscriptions to anon;
grant UPDATE (user_id) on table public.push_subscriptions to anon;
grant INSERT (user_id) on table public.push_subscriptions to authenticated;
grant SELECT (user_id) on table public.push_subscriptions to authenticated;
grant UPDATE (user_id) on table public.push_subscriptions to authenticated;
grant INSERT (campaign_id) on table public.quests to authenticated;
grant SELECT (campaign_id) on table public.quests to authenticated;
grant UPDATE (campaign_id) on table public.quests to authenticated;
grant INSERT (created_at) on table public.quests to authenticated;
grant SELECT (created_at) on table public.quests to authenticated;
grant UPDATE (created_at) on table public.quests to authenticated;
grant INSERT (description) on table public.quests to authenticated;
grant SELECT (description) on table public.quests to authenticated;
grant UPDATE (description) on table public.quests to authenticated;
grant INSERT (id) on table public.quests to authenticated;
grant SELECT (id) on table public.quests to authenticated;
grant UPDATE (id) on table public.quests to authenticated;
grant INSERT (status) on table public.quests to authenticated;
grant SELECT (status) on table public.quests to authenticated;
grant UPDATE (status) on table public.quests to authenticated;
grant INSERT (title) on table public.quests to authenticated;
grant SELECT (title) on table public.quests to authenticated;
grant UPDATE (title) on table public.quests to authenticated;
grant INSERT (campaign_id) on table public.rolls to authenticated;
grant SELECT (campaign_id) on table public.rolls to authenticated;
grant UPDATE (campaign_id) on table public.rolls to authenticated;
grant INSERT (created_at) on table public.rolls to authenticated;
grant SELECT (created_at) on table public.rolls to authenticated;
grant UPDATE (created_at) on table public.rolls to authenticated;
grant INSERT (detail) on table public.rolls to authenticated;
grant SELECT (detail) on table public.rolls to authenticated;
grant UPDATE (detail) on table public.rolls to authenticated;
grant INSERT (id) on table public.rolls to authenticated;
grant SELECT (id) on table public.rolls to authenticated;
grant UPDATE (id) on table public.rolls to authenticated;
grant INSERT (label) on table public.rolls to authenticated;
grant SELECT (label) on table public.rolls to authenticated;
grant UPDATE (label) on table public.rolls to authenticated;
grant INSERT (result) on table public.rolls to authenticated;
grant SELECT (result) on table public.rolls to authenticated;
grant UPDATE (result) on table public.rolls to authenticated;
grant INSERT (roller) on table public.rolls to authenticated;
grant SELECT (roller) on table public.rolls to authenticated;
grant UPDATE (roller) on table public.rolls to authenticated;
grant INSERT (key) on table public.site_settings to authenticated;
grant SELECT (key) on table public.site_settings to authenticated;
grant UPDATE (key) on table public.site_settings to authenticated;
grant INSERT (updated_at) on table public.site_settings to authenticated;
grant SELECT (updated_at) on table public.site_settings to authenticated;
grant UPDATE (updated_at) on table public.site_settings to authenticated;
grant INSERT (value) on table public.site_settings to authenticated;
grant SELECT (value) on table public.site_settings to authenticated;
grant UPDATE (value) on table public.site_settings to authenticated;
grant SELECT (created_at) on table public.starter_ratings to authenticated;
grant SELECT (rating) on table public.starter_ratings to authenticated;
grant SELECT (starter_id) on table public.starter_ratings to authenticated;
grant SELECT (updated_at) on table public.starter_ratings to authenticated;
grant SELECT (user_id) on table public.starter_ratings to authenticated;
grant SELECT (created_at) on table public.starters to anon;
grant INSERT (created_at) on table public.starters to authenticated;
grant SELECT (created_at) on table public.starters to authenticated;
grant UPDATE (created_at) on table public.starters to authenticated;
grant SELECT (id) on table public.starters to anon;
grant INSERT (id) on table public.starters to authenticated;
grant SELECT (id) on table public.starters to authenticated;
grant UPDATE (id) on table public.starters to authenticated;
grant SELECT (title) on table public.starters to anon;
grant INSERT (title) on table public.starters to authenticated;
grant SELECT (title) on table public.starters to authenticated;
grant UPDATE (title) on table public.starters to authenticated;
grant INSERT (blurb) on table public.stories to authenticated;
grant SELECT (blurb) on table public.stories to authenticated;
grant UPDATE (blurb) on table public.stories to authenticated;
grant INSERT (campaign_id) on table public.stories to authenticated;
grant SELECT (campaign_id) on table public.stories to authenticated;
grant UPDATE (campaign_id) on table public.stories to authenticated;
grant INSERT (checklist) on table public.stories to authenticated;
grant SELECT (checklist) on table public.stories to authenticated;
grant UPDATE (checklist) on table public.stories to authenticated;
grant INSERT (climax) on table public.stories to authenticated;
grant SELECT (climax) on table public.stories to authenticated;
grant UPDATE (climax) on table public.stories to authenticated;
grant INSERT (created_at) on table public.stories to authenticated;
grant SELECT (created_at) on table public.stories to authenticated;
grant UPDATE (created_at) on table public.stories to authenticated;
grant INSERT (dm_background) on table public.stories to authenticated;
grant SELECT (dm_background) on table public.stories to authenticated;
grant UPDATE (dm_background) on table public.stories to authenticated;
grant INSERT (failure_condition) on table public.stories to authenticated;
grant SELECT (failure_condition) on table public.stories to authenticated;
grant UPDATE (failure_condition) on table public.stories to authenticated;
grant INSERT (fields) on table public.stories to authenticated;
grant SELECT (fields) on table public.stories to authenticated;
grant UPDATE (fields) on table public.stories to authenticated;
grant INSERT (hook) on table public.stories to authenticated;
grant SELECT (hook) on table public.stories to authenticated;
grant UPDATE (hook) on table public.stories to authenticated;
grant INSERT (hook_alt) on table public.stories to authenticated;
grant SELECT (hook_alt) on table public.stories to authenticated;
grant UPDATE (hook_alt) on table public.stories to authenticated;
grant INSERT (id) on table public.stories to authenticated;
grant SELECT (id) on table public.stories to authenticated;
grant UPDATE (id) on table public.stories to authenticated;
grant INSERT (length) on table public.stories to authenticated;
grant SELECT (length) on table public.stories to authenticated;
grant UPDATE (length) on table public.stories to authenticated;
grant INSERT (level_max) on table public.stories to authenticated;
grant SELECT (level_max) on table public.stories to authenticated;
grant UPDATE (level_max) on table public.stories to authenticated;
grant INSERT (level_min) on table public.stories to authenticated;
grant SELECT (level_min) on table public.stories to authenticated;
grant UPDATE (level_min) on table public.stories to authenticated;
grant INSERT (owner_id) on table public.stories to authenticated;
grant SELECT (owner_id) on table public.stories to authenticated;
grant UPDATE (owner_id) on table public.stories to authenticated;
grant INSERT (party_size) on table public.stories to authenticated;
grant SELECT (party_size) on table public.stories to authenticated;
grant UPDATE (party_size) on table public.stories to authenticated;
grant INSERT (players_know) on table public.stories to authenticated;
grant SELECT (players_know) on table public.stories to authenticated;
grant UPDATE (players_know) on table public.stories to authenticated;
grant INSERT (premise) on table public.stories to authenticated;
grant SELECT (premise) on table public.stories to authenticated;
grant UPDATE (premise) on table public.stories to authenticated;
grant INSERT (progression) on table public.stories to authenticated;
grant SELECT (progression) on table public.stories to authenticated;
grant UPDATE (progression) on table public.stories to authenticated;
grant INSERT (rewards) on table public.stories to authenticated;
grant SELECT (rewards) on table public.stories to authenticated;
grant UPDATE (rewards) on table public.stories to authenticated;
grant INSERT (setting) on table public.stories to authenticated;
grant SELECT (setting) on table public.stories to authenticated;
grant UPDATE (setting) on table public.stories to authenticated;
grant INSERT (shared) on table public.stories to authenticated;
grant SELECT (shared) on table public.stories to authenticated;
grant UPDATE (shared) on table public.stories to authenticated;
grant INSERT (shared_at) on table public.stories to authenticated;
grant SELECT (shared_at) on table public.stories to authenticated;
grant UPDATE (shared_at) on table public.stories to authenticated;
grant INSERT (source_story_id) on table public.stories to authenticated;
grant SELECT (source_story_id) on table public.stories to authenticated;
grant UPDATE (source_story_id) on table public.stories to authenticated;
grant INSERT (stakes) on table public.stories to authenticated;
grant SELECT (stakes) on table public.stories to authenticated;
grant UPDATE (stakes) on table public.stories to authenticated;
grant INSERT (start_level) on table public.stories to authenticated;
grant SELECT (start_level) on table public.stories to authenticated;
grant UPDATE (start_level) on table public.stories to authenticated;
grant INSERT (status) on table public.stories to authenticated;
grant SELECT (status) on table public.stories to authenticated;
grant UPDATE (status) on table public.stories to authenticated;
grant INSERT (structure) on table public.stories to authenticated;
grant SELECT (structure) on table public.stories to authenticated;
grant UPDATE (structure) on table public.stories to authenticated;
grant INSERT (title) on table public.stories to authenticated;
grant SELECT (title) on table public.stories to authenticated;
grant UPDATE (title) on table public.stories to authenticated;
grant INSERT (tone) on table public.stories to authenticated;
grant SELECT (tone) on table public.stories to authenticated;
grant UPDATE (tone) on table public.stories to authenticated;
grant INSERT (updated_at) on table public.stories to authenticated;
grant SELECT (updated_at) on table public.stories to authenticated;
grant UPDATE (updated_at) on table public.stories to authenticated;
grant INSERT (villain_goal) on table public.stories to authenticated;
grant SELECT (villain_goal) on table public.stories to authenticated;
grant UPDATE (villain_goal) on table public.stories to authenticated;
grant INSERT (villain_motive) on table public.stories to authenticated;
grant SELECT (villain_motive) on table public.stories to authenticated;
grant UPDATE (villain_motive) on table public.stories to authenticated;
grant INSERT (villain_name) on table public.stories to authenticated;
grant SELECT (villain_name) on table public.stories to authenticated;
grant UPDATE (villain_name) on table public.stories to authenticated;
grant INSERT (villain_plan) on table public.stories to authenticated;
grant SELECT (villain_plan) on table public.stories to authenticated;
grant UPDATE (villain_plan) on table public.stories to authenticated;
grant INSERT (visibility) on table public.stories to authenticated;
grant SELECT (visibility) on table public.stories to authenticated;
grant UPDATE (visibility) on table public.stories to authenticated;
grant SELECT (created_at) on table public.story_ratings to authenticated;
grant SELECT (rating) on table public.story_ratings to authenticated;
grant SELECT (story_id) on table public.story_ratings to authenticated;
grant SELECT (updated_at) on table public.story_ratings to authenticated;
grant SELECT (user_id) on table public.story_ratings to authenticated;
grant INSERT (earned_at) on table public.user_achievements to authenticated;
grant SELECT (earned_at) on table public.user_achievements to authenticated;
grant UPDATE (earned_at) on table public.user_achievements to authenticated;
grant INSERT (key) on table public.user_achievements to authenticated;
grant SELECT (key) on table public.user_achievements to authenticated;
grant UPDATE (key) on table public.user_achievements to authenticated;
grant INSERT (tier) on table public.user_achievements to authenticated;
grant SELECT (tier) on table public.user_achievements to authenticated;
grant UPDATE (tier) on table public.user_achievements to authenticated;
grant INSERT (user_id) on table public.user_achievements to authenticated;
grant SELECT (user_id) on table public.user_achievements to authenticated;
grant UPDATE (user_id) on table public.user_achievements to authenticated;
grant EXECUTE on function public.ai_key_clear(uuid) to service_role;
grant EXECUTE on function public.ai_key_read(uuid,uuid) to service_role;
grant EXECUTE on function public.ai_key_save(uuid,text) to service_role;
grant EXECUTE on function public.ai_usage_today() to authenticated;
grant EXECUTE on function public.apply_character_change(uuid,jsonb,integer,text,text,integer,text) to authenticated;
grant EXECUTE on function public.block_campaign_move() to public;
grant EXECUTE on function public.block_character_stat_change() to public;
grant EXECUTE on function public.block_direct_campaign_state_change() to public;
grant EXECUTE on function public.block_direct_share_change() to public;
grant EXECUTE on function public.block_last_owner_leave() to public;
grant EXECUTE on function public.bring_vault_character(uuid,uuid) to authenticated;
grant EXECUTE on function public.bump_character_revision() to public;
grant EXECUTE on function public.can_be_dm(uuid) to authenticated;
grant EXECUTE on function public.can_rate_campaign(uuid) to authenticated;
grant EXECUTE on function public.can_rate_starter(text) to authenticated;
grant EXECUTE on function public.can_rate_story(uuid) to authenticated;
grant EXECUTE on function public.cancel_campaign_invite(uuid) to authenticated;
grant EXECUTE on function public.cancel_friend_request(uuid) to authenticated;
grant EXECUTE on function public.check_achievements() to authenticated;
grant EXECUTE on function public.check_client_version() to anon;
grant EXECUTE on function public.check_client_version() to authenticated;
grant EXECUTE on function public.check_client_version() to service_role;
grant EXECUTE on function public.check_client_version() to authenticator;
grant EXECUTE on function public.copy_shared_story(uuid,uuid) to authenticated;
grant EXECUTE on function public.create_character_at_table(uuid,jsonb) to authenticated;
grant EXECUTE on function public.create_party(text,text) to authenticated;
grant EXECUTE on function public.create_party_campaign(uuid,text,text,text,uuid) to authenticated;
grant EXECUTE on function public.create_quest(uuid,text,text) to authenticated;
grant EXECUTE on function public.equip_spell(uuid,text,boolean,text,integer) to authenticated;
grant EXECUTE on function public.fire_dm_animation(uuid,uuid,uuid) to authenticated;
grant EXECUTE on function public.force_character_pending() to public;
grant EXECUTE on function public.get_profile_scorecard(uuid) to authenticated;
grant EXECUTE on function public.is_admin() to authenticated;
grant EXECUTE on function public.is_campaign_dm(uuid) to authenticated;
grant EXECUTE on function public.is_campaign_member(uuid) to authenticated;
grant EXECUTE on function public.is_campaign_owner(uuid) to authenticated;
grant EXECUTE on function public.is_gamer_tag_taken(text) to anon;
grant EXECUTE on function public.is_gamer_tag_taken(text) to authenticated;
grant EXECUTE on function public.is_my_story(uuid) to authenticated;
grant EXECUTE on function public.is_party_dm(uuid) to authenticated;
grant EXECUTE on function public.is_party_member(uuid) to authenticated;
grant EXECUTE on function public.join_campaign(uuid,text) to authenticated;
grant EXECUTE on function public.join_party(uuid,text) to authenticated;
grant EXECUTE on function public.kick_character(uuid) to authenticated;
grant EXECUTE on function public.leave_campaign(uuid) to authenticated;
grant EXECUTE on function public.leave_party(uuid) to authenticated;
grant EXECUTE on function public.leave_table_character(uuid) to authenticated;
grant EXECUTE on function public.list_shared_stories() to anon;
grant EXECUTE on function public.list_shared_stories() to authenticated;
grant EXECUTE on function public.log_cantrip_cast(uuid,text) to authenticated;
grant EXECUTE on function public.log_ritual_cast(uuid,text) to authenticated;
grant EXECUTE on function public.move_character(uuid,uuid) to authenticated;
grant EXECUTE on function public.rate_campaign(uuid,integer) to authenticated;
grant EXECUTE on function public.rate_starter(text,integer) to authenticated;
grant EXECUTE on function public.rate_story(uuid,integer) to authenticated;
grant EXECUTE on function public.reassign_quest(uuid,uuid) to authenticated;
grant EXECUTE on function public.reflash_dm_turn(uuid,uuid) to authenticated;
grant EXECUTE on function public.remove_friend(uuid) to authenticated;
grant EXECUTE on function public.remove_party_member(uuid,uuid) to authenticated;
grant EXECUTE on function public.respond_campaign_invite(uuid,boolean) to authenticated;
grant EXECUTE on function public.respond_friend_request(uuid,boolean) to authenticated;
grant EXECUTE on function public.search_profiles_by_tag(text) to authenticated;
grant EXECUTE on function public.send_campaign_invite(uuid,uuid) to authenticated;
grant EXECUTE on function public.send_friend_request(uuid) to authenticated;
grant EXECUTE on function public.set_campaign_complete(uuid,boolean) to authenticated;
grant EXECUTE on function public.set_campaign_rating_updated_at() to public;
grant EXECUTE on function public.set_party_active_campaign(uuid,uuid,text,uuid) to authenticated;
grant EXECUTE on function public.set_quest_status(uuid,text) to authenticated;
grant EXECUTE on function public.set_starter_rating_updated_at() to public;
grant EXECUTE on function public.set_updated_at() to public;
grant EXECUTE on function public.share_story(uuid,boolean) to authenticated;
grant EXECUTE on function public.spell_level(text,text) to public;
grant EXECUTE on function public.spell_names(text) to public;
grant EXECUTE on function public.spell_slot_total(text,integer,integer) to public;
grant EXECUTE on function public.spend_spell_slot(uuid,integer,integer,text) to authenticated;
grant EXECUTE on function public.story_image_public_url(uuid,text) to authenticated;
grant EXECUTE on function public.sync_campaign_players() to public;
grant EXECUTE on function public.transfer_party_dm(uuid,uuid) to authenticated;
grant EXECUTE on function public.undo_character_change(uuid) to authenticated;
grant EXECUTE on function public.validate_combatant_character() to public;
grant EXECUTE on function public.vote_to_kick(uuid,uuid) to authenticated;
grant USAGE on schema public to public;
grant CREATE on schema public to pg_database_owner;
grant USAGE on schema public to pg_database_owner;
grant USAGE on schema public to anon;
grant USAGE on schema public to authenticated;
grant USAGE on schema public to service_role;
grant MAINTAIN on table public.admins to anon;
grant DELETE on table public.admins to authenticated;
grant INSERT on table public.admins to authenticated;
grant MAINTAIN on table public.admins to authenticated;
grant SELECT on table public.admins to authenticated;
grant UPDATE on table public.admins to authenticated;
grant DELETE on table public.admins to service_role;
grant INSERT on table public.admins to service_role;
grant MAINTAIN on table public.admins to service_role;
grant REFERENCES on table public.admins to service_role;
grant SELECT on table public.admins to service_role;
grant TRIGGER on table public.admins to service_role;
grant TRUNCATE on table public.admins to service_role;
grant UPDATE on table public.admins to service_role;
grant DELETE on table public.ai_connections to service_role;
grant INSERT on table public.ai_connections to service_role;
grant MAINTAIN on table public.ai_connections to service_role;
grant REFERENCES on table public.ai_connections to service_role;
grant SELECT on table public.ai_connections to service_role;
grant TRIGGER on table public.ai_connections to service_role;
grant TRUNCATE on table public.ai_connections to service_role;
grant UPDATE on table public.ai_connections to service_role;
grant DELETE on table public.ai_usage_log to service_role;
grant INSERT on table public.ai_usage_log to service_role;
grant MAINTAIN on table public.ai_usage_log to service_role;
grant REFERENCES on table public.ai_usage_log to service_role;
grant SELECT on table public.ai_usage_log to service_role;
grant TRIGGER on table public.ai_usage_log to service_role;
grant TRUNCATE on table public.ai_usage_log to service_role;
grant UPDATE on table public.ai_usage_log to service_role;
grant MAINTAIN on table public.area_markers to anon;
grant DELETE on table public.area_markers to authenticated;
grant INSERT on table public.area_markers to authenticated;
grant MAINTAIN on table public.area_markers to authenticated;
grant SELECT on table public.area_markers to authenticated;
grant UPDATE on table public.area_markers to authenticated;
grant DELETE on table public.area_markers to service_role;
grant INSERT on table public.area_markers to service_role;
grant MAINTAIN on table public.area_markers to service_role;
grant REFERENCES on table public.area_markers to service_role;
grant SELECT on table public.area_markers to service_role;
grant TRIGGER on table public.area_markers to service_role;
grant TRUNCATE on table public.area_markers to service_role;
grant UPDATE on table public.area_markers to service_role;
grant MAINTAIN on table public.battle_state to anon;
grant DELETE on table public.battle_state to authenticated;
grant INSERT on table public.battle_state to authenticated;
grant MAINTAIN on table public.battle_state to authenticated;
grant SELECT on table public.battle_state to authenticated;
grant UPDATE on table public.battle_state to authenticated;
grant DELETE on table public.battle_state to service_role;
grant INSERT on table public.battle_state to service_role;
grant MAINTAIN on table public.battle_state to service_role;
grant REFERENCES on table public.battle_state to service_role;
grant SELECT on table public.battle_state to service_role;
grant TRIGGER on table public.battle_state to service_role;
grant TRUNCATE on table public.battle_state to service_role;
grant UPDATE on table public.battle_state to service_role;
grant DELETE on table public.campaign_invites to authenticated;
grant INSERT on table public.campaign_invites to authenticated;
grant MAINTAIN on table public.campaign_invites to authenticated;
grant SELECT on table public.campaign_invites to authenticated;
grant UPDATE on table public.campaign_invites to authenticated;
grant DELETE on table public.campaign_invites to service_role;
grant INSERT on table public.campaign_invites to service_role;
grant MAINTAIN on table public.campaign_invites to service_role;
grant REFERENCES on table public.campaign_invites to service_role;
grant SELECT on table public.campaign_invites to service_role;
grant TRIGGER on table public.campaign_invites to service_role;
grant TRUNCATE on table public.campaign_invites to service_role;
grant UPDATE on table public.campaign_invites to service_role;
grant MAINTAIN on table public.campaign_members to anon;
grant DELETE on table public.campaign_members to authenticated;
grant INSERT on table public.campaign_members to authenticated;
grant MAINTAIN on table public.campaign_members to authenticated;
grant SELECT on table public.campaign_members to authenticated;
grant UPDATE on table public.campaign_members to authenticated;
grant DELETE on table public.campaign_members to service_role;
grant INSERT on table public.campaign_members to service_role;
grant MAINTAIN on table public.campaign_members to service_role;
grant REFERENCES on table public.campaign_members to service_role;
grant SELECT on table public.campaign_members to service_role;
grant TRIGGER on table public.campaign_members to service_role;
grant TRUNCATE on table public.campaign_members to service_role;
grant UPDATE on table public.campaign_members to service_role;
grant MAINTAIN on table public.campaign_players to anon;
grant DELETE on table public.campaign_players to authenticated;
grant INSERT on table public.campaign_players to authenticated;
grant MAINTAIN on table public.campaign_players to authenticated;
grant SELECT on table public.campaign_players to authenticated;
grant UPDATE on table public.campaign_players to authenticated;
grant DELETE on table public.campaign_players to service_role;
grant INSERT on table public.campaign_players to service_role;
grant MAINTAIN on table public.campaign_players to service_role;
grant REFERENCES on table public.campaign_players to service_role;
grant SELECT on table public.campaign_players to service_role;
grant TRIGGER on table public.campaign_players to service_role;
grant TRUNCATE on table public.campaign_players to service_role;
grant UPDATE on table public.campaign_players to service_role;
grant MAINTAIN on table public.campaign_ratings to anon;
grant DELETE on table public.campaign_ratings to authenticated;
grant MAINTAIN on table public.campaign_ratings to authenticated;
grant SELECT on table public.campaign_ratings to authenticated;
grant DELETE on table public.campaign_ratings to service_role;
grant INSERT on table public.campaign_ratings to service_role;
grant MAINTAIN on table public.campaign_ratings to service_role;
grant REFERENCES on table public.campaign_ratings to service_role;
grant SELECT on table public.campaign_ratings to service_role;
grant TRIGGER on table public.campaign_ratings to service_role;
grant TRUNCATE on table public.campaign_ratings to service_role;
grant UPDATE on table public.campaign_ratings to service_role;
grant MAINTAIN on table public.campaigns to anon;
grant SELECT on table public.campaigns to anon;
grant INSERT on table public.campaigns to authenticated;
grant MAINTAIN on table public.campaigns to authenticated;
grant SELECT on table public.campaigns to authenticated;
grant UPDATE on table public.campaigns to authenticated;
grant DELETE on table public.campaigns to service_role;
grant INSERT on table public.campaigns to service_role;
grant MAINTAIN on table public.campaigns to service_role;
grant REFERENCES on table public.campaigns to service_role;
grant SELECT on table public.campaigns to service_role;
grant TRIGGER on table public.campaigns to service_role;
grant TRUNCATE on table public.campaigns to service_role;
grant UPDATE on table public.campaigns to service_role;
grant MAINTAIN on table public.character_changes to anon;
grant MAINTAIN on table public.character_changes to authenticated;
grant SELECT on table public.character_changes to authenticated;
grant DELETE on table public.character_changes to service_role;
grant INSERT on table public.character_changes to service_role;
grant MAINTAIN on table public.character_changes to service_role;
grant REFERENCES on table public.character_changes to service_role;
grant SELECT on table public.character_changes to service_role;
grant TRIGGER on table public.character_changes to service_role;
grant TRUNCATE on table public.character_changes to service_role;
grant UPDATE on table public.character_changes to service_role;
grant MAINTAIN on table public.characters to anon;
grant DELETE on table public.characters to authenticated;
grant INSERT on table public.characters to authenticated;
grant MAINTAIN on table public.characters to authenticated;
grant SELECT on table public.characters to authenticated;
grant UPDATE on table public.characters to authenticated;
grant DELETE on table public.characters to service_role;
grant INSERT on table public.characters to service_role;
grant MAINTAIN on table public.characters to service_role;
grant REFERENCES on table public.characters to service_role;
grant SELECT on table public.characters to service_role;
grant TRIGGER on table public.characters to service_role;
grant TRUNCATE on table public.characters to service_role;
grant UPDATE on table public.characters to service_role;
grant MAINTAIN on table public.combatants to anon;
grant DELETE on table public.combatants to authenticated;
grant INSERT on table public.combatants to authenticated;
grant MAINTAIN on table public.combatants to authenticated;
grant SELECT on table public.combatants to authenticated;
grant UPDATE on table public.combatants to authenticated;
grant DELETE on table public.combatants to service_role;
grant INSERT on table public.combatants to service_role;
grant MAINTAIN on table public.combatants to service_role;
grant REFERENCES on table public.combatants to service_role;
grant SELECT on table public.combatants to service_role;
grant TRIGGER on table public.combatants to service_role;
grant TRUNCATE on table public.combatants to service_role;
grant UPDATE on table public.combatants to service_role;
grant DELETE on table public.cutover_gate_state to service_role;
grant INSERT on table public.cutover_gate_state to service_role;
grant MAINTAIN on table public.cutover_gate_state to service_role;
grant REFERENCES on table public.cutover_gate_state to service_role;
grant SELECT on table public.cutover_gate_state to service_role;
grant TRIGGER on table public.cutover_gate_state to service_role;
grant TRUNCATE on table public.cutover_gate_state to service_role;
grant UPDATE on table public.cutover_gate_state to service_role;
grant DELETE on table public.cutover_smoke_identities to service_role;
grant INSERT on table public.cutover_smoke_identities to service_role;
grant MAINTAIN on table public.cutover_smoke_identities to service_role;
grant REFERENCES on table public.cutover_smoke_identities to service_role;
grant SELECT on table public.cutover_smoke_identities to service_role;
grant TRIGGER on table public.cutover_smoke_identities to service_role;
grant TRUNCATE on table public.cutover_smoke_identities to service_role;
grant UPDATE on table public.cutover_smoke_identities to service_role;
grant MAINTAIN on table public.dm_animations to anon;
grant DELETE on table public.dm_animations to authenticated;
grant INSERT on table public.dm_animations to authenticated;
grant MAINTAIN on table public.dm_animations to authenticated;
grant SELECT on table public.dm_animations to authenticated;
grant DELETE on table public.dm_animations to service_role;
grant INSERT on table public.dm_animations to service_role;
grant MAINTAIN on table public.dm_animations to service_role;
grant REFERENCES on table public.dm_animations to service_role;
grant SELECT on table public.dm_animations to service_role;
grant TRIGGER on table public.dm_animations to service_role;
grant TRUNCATE on table public.dm_animations to service_role;
grant UPDATE on table public.dm_animations to service_role;
grant MAINTAIN on table public.dm_events to anon;
grant MAINTAIN on table public.dm_events to authenticated;
grant SELECT on table public.dm_events to authenticated;
grant DELETE on table public.dm_events to service_role;
grant INSERT on table public.dm_events to service_role;
grant MAINTAIN on table public.dm_events to service_role;
grant REFERENCES on table public.dm_events to service_role;
grant SELECT on table public.dm_events to service_role;
grant TRIGGER on table public.dm_events to service_role;
grant TRUNCATE on table public.dm_events to service_role;
grant UPDATE on table public.dm_events to service_role;
grant DELETE on table public.friend_requests to authenticated;
grant INSERT on table public.friend_requests to authenticated;
grant MAINTAIN on table public.friend_requests to authenticated;
grant SELECT on table public.friend_requests to authenticated;
grant UPDATE on table public.friend_requests to authenticated;
grant DELETE on table public.friend_requests to service_role;
grant INSERT on table public.friend_requests to service_role;
grant MAINTAIN on table public.friend_requests to service_role;
grant REFERENCES on table public.friend_requests to service_role;
grant SELECT on table public.friend_requests to service_role;
grant TRIGGER on table public.friend_requests to service_role;
grant TRUNCATE on table public.friend_requests to service_role;
grant UPDATE on table public.friend_requests to service_role;
grant DELETE on table public.friendships to authenticated;
grant INSERT on table public.friendships to authenticated;
grant MAINTAIN on table public.friendships to authenticated;
grant SELECT on table public.friendships to authenticated;
grant UPDATE on table public.friendships to authenticated;
grant DELETE on table public.friendships to service_role;
grant INSERT on table public.friendships to service_role;
grant MAINTAIN on table public.friendships to service_role;
grant REFERENCES on table public.friendships to service_role;
grant SELECT on table public.friendships to service_role;
grant TRIGGER on table public.friendships to service_role;
grant TRUNCATE on table public.friendships to service_role;
grant UPDATE on table public.friendships to service_role;
grant MAINTAIN on table public.log_effects to anon;
grant DELETE on table public.log_effects to authenticated;
grant INSERT on table public.log_effects to authenticated;
grant MAINTAIN on table public.log_effects to authenticated;
grant SELECT on table public.log_effects to authenticated;
grant UPDATE on table public.log_effects to authenticated;
grant DELETE on table public.log_effects to service_role;
grant INSERT on table public.log_effects to service_role;
grant MAINTAIN on table public.log_effects to service_role;
grant REFERENCES on table public.log_effects to service_role;
grant SELECT on table public.log_effects to service_role;
grant TRIGGER on table public.log_effects to service_role;
grant TRUNCATE on table public.log_effects to service_role;
grant UPDATE on table public.log_effects to service_role;
grant MAINTAIN on table public.log_entries to anon;
grant DELETE on table public.log_entries to authenticated;
grant INSERT on table public.log_entries to authenticated;
grant MAINTAIN on table public.log_entries to authenticated;
grant SELECT on table public.log_entries to authenticated;
grant UPDATE on table public.log_entries to authenticated;
grant DELETE on table public.log_entries to service_role;
grant INSERT on table public.log_entries to service_role;
grant MAINTAIN on table public.log_entries to service_role;
grant REFERENCES on table public.log_entries to service_role;
grant SELECT on table public.log_entries to service_role;
grant TRIGGER on table public.log_entries to service_role;
grant TRUNCATE on table public.log_entries to service_role;
grant UPDATE on table public.log_entries to service_role;
grant MAINTAIN on table public.map_cells to anon;
grant DELETE on table public.map_cells to authenticated;
grant INSERT on table public.map_cells to authenticated;
grant MAINTAIN on table public.map_cells to authenticated;
grant SELECT on table public.map_cells to authenticated;
grant UPDATE on table public.map_cells to authenticated;
grant DELETE on table public.map_cells to service_role;
grant INSERT on table public.map_cells to service_role;
grant MAINTAIN on table public.map_cells to service_role;
grant REFERENCES on table public.map_cells to service_role;
grant SELECT on table public.map_cells to service_role;
grant TRIGGER on table public.map_cells to service_role;
grant TRUNCATE on table public.map_cells to service_role;
grant UPDATE on table public.map_cells to service_role;
grant MAINTAIN on table public.map_markers to anon;
grant DELETE on table public.map_markers to authenticated;
grant INSERT on table public.map_markers to authenticated;
grant MAINTAIN on table public.map_markers to authenticated;
grant SELECT on table public.map_markers to authenticated;
grant UPDATE on table public.map_markers to authenticated;
grant DELETE on table public.map_markers to service_role;
grant INSERT on table public.map_markers to service_role;
grant MAINTAIN on table public.map_markers to service_role;
grant REFERENCES on table public.map_markers to service_role;
grant SELECT on table public.map_markers to service_role;
grant TRIGGER on table public.map_markers to service_role;
grant TRUNCATE on table public.map_markers to service_role;
grant UPDATE on table public.map_markers to service_role;
grant MAINTAIN on table public.maps to anon;
grant DELETE on table public.maps to authenticated;
grant INSERT on table public.maps to authenticated;
grant MAINTAIN on table public.maps to authenticated;
grant SELECT on table public.maps to authenticated;
grant UPDATE on table public.maps to authenticated;
grant DELETE on table public.maps to service_role;
grant INSERT on table public.maps to service_role;
grant MAINTAIN on table public.maps to service_role;
grant REFERENCES on table public.maps to service_role;
grant SELECT on table public.maps to service_role;
grant TRIGGER on table public.maps to service_role;
grant TRUNCATE on table public.maps to service_role;
grant UPDATE on table public.maps to service_role;
grant MAINTAIN on table public.messages to anon;
grant DELETE on table public.messages to authenticated;
grant INSERT on table public.messages to authenticated;
grant MAINTAIN on table public.messages to authenticated;
grant SELECT on table public.messages to authenticated;
grant UPDATE on table public.messages to authenticated;
grant DELETE on table public.messages to service_role;
grant INSERT on table public.messages to service_role;
grant MAINTAIN on table public.messages to service_role;
grant REFERENCES on table public.messages to service_role;
grant SELECT on table public.messages to service_role;
grant TRIGGER on table public.messages to service_role;
grant TRUNCATE on table public.messages to service_role;
grant UPDATE on table public.messages to service_role;
grant MAINTAIN on table public.music_state to anon;
grant DELETE on table public.music_state to authenticated;
grant INSERT on table public.music_state to authenticated;
grant MAINTAIN on table public.music_state to authenticated;
grant SELECT on table public.music_state to authenticated;
grant UPDATE on table public.music_state to authenticated;
grant DELETE on table public.music_state to service_role;
grant INSERT on table public.music_state to service_role;
grant MAINTAIN on table public.music_state to service_role;
grant REFERENCES on table public.music_state to service_role;
grant SELECT on table public.music_state to service_role;
grant TRIGGER on table public.music_state to service_role;
grant TRUNCATE on table public.music_state to service_role;
grant UPDATE on table public.music_state to service_role;
grant MAINTAIN on table public.npcs to anon;
grant DELETE on table public.npcs to authenticated;
grant INSERT on table public.npcs to authenticated;
grant MAINTAIN on table public.npcs to authenticated;
grant SELECT on table public.npcs to authenticated;
grant UPDATE on table public.npcs to authenticated;
grant DELETE on table public.npcs to service_role;
grant INSERT on table public.npcs to service_role;
grant MAINTAIN on table public.npcs to service_role;
grant REFERENCES on table public.npcs to service_role;
grant SELECT on table public.npcs to service_role;
grant TRIGGER on table public.npcs to service_role;
grant TRUNCATE on table public.npcs to service_role;
grant UPDATE on table public.npcs to service_role;
grant MAINTAIN on table public.parties to anon;
grant DELETE on table public.parties to authenticated;
grant INSERT on table public.parties to authenticated;
grant MAINTAIN on table public.parties to authenticated;
grant SELECT on table public.parties to authenticated;
grant UPDATE on table public.parties to authenticated;
grant DELETE on table public.parties to service_role;
grant INSERT on table public.parties to service_role;
grant MAINTAIN on table public.parties to service_role;
grant REFERENCES on table public.parties to service_role;
grant SELECT on table public.parties to service_role;
grant TRIGGER on table public.parties to service_role;
grant TRUNCATE on table public.parties to service_role;
grant UPDATE on table public.parties to service_role;
grant MAINTAIN on table public.party_kick_votes to anon;
grant DELETE on table public.party_kick_votes to authenticated;
grant MAINTAIN on table public.party_kick_votes to authenticated;
grant SELECT on table public.party_kick_votes to authenticated;
grant UPDATE on table public.party_kick_votes to authenticated;
grant DELETE on table public.party_kick_votes to service_role;
grant INSERT on table public.party_kick_votes to service_role;
grant MAINTAIN on table public.party_kick_votes to service_role;
grant REFERENCES on table public.party_kick_votes to service_role;
grant SELECT on table public.party_kick_votes to service_role;
grant TRIGGER on table public.party_kick_votes to service_role;
grant TRUNCATE on table public.party_kick_votes to service_role;
grant UPDATE on table public.party_kick_votes to service_role;
grant MAINTAIN on table public.party_locations to anon;
grant DELETE on table public.party_locations to authenticated;
grant INSERT on table public.party_locations to authenticated;
grant MAINTAIN on table public.party_locations to authenticated;
grant SELECT on table public.party_locations to authenticated;
grant UPDATE on table public.party_locations to authenticated;
grant DELETE on table public.party_locations to service_role;
grant INSERT on table public.party_locations to service_role;
grant MAINTAIN on table public.party_locations to service_role;
grant REFERENCES on table public.party_locations to service_role;
grant SELECT on table public.party_locations to service_role;
grant TRIGGER on table public.party_locations to service_role;
grant TRUNCATE on table public.party_locations to service_role;
grant UPDATE on table public.party_locations to service_role;
grant MAINTAIN on table public.party_members to anon;
grant DELETE on table public.party_members to authenticated;
grant INSERT on table public.party_members to authenticated;
grant MAINTAIN on table public.party_members to authenticated;
grant SELECT on table public.party_members to authenticated;
grant UPDATE on table public.party_members to authenticated;
grant DELETE on table public.party_members to service_role;
grant INSERT on table public.party_members to service_role;
grant MAINTAIN on table public.party_members to service_role;
grant REFERENCES on table public.party_members to service_role;
grant SELECT on table public.party_members to service_role;
grant TRIGGER on table public.party_members to service_role;
grant TRUNCATE on table public.party_members to service_role;
grant UPDATE on table public.party_members to service_role;
grant MAINTAIN on table public.profiles to anon;
grant DELETE on table public.profiles to authenticated;
grant INSERT on table public.profiles to authenticated;
grant MAINTAIN on table public.profiles to authenticated;
grant SELECT on table public.profiles to authenticated;
grant UPDATE on table public.profiles to authenticated;
grant DELETE on table public.profiles to service_role;
grant INSERT on table public.profiles to service_role;
grant MAINTAIN on table public.profiles to service_role;
grant REFERENCES on table public.profiles to service_role;
grant SELECT on table public.profiles to service_role;
grant TRIGGER on table public.profiles to service_role;
grant TRUNCATE on table public.profiles to service_role;
grant UPDATE on table public.profiles to service_role;
grant DELETE on table public.push_subscriptions to anon;
grant INSERT on table public.push_subscriptions to anon;
grant MAINTAIN on table public.push_subscriptions to anon;
grant SELECT on table public.push_subscriptions to anon;
grant UPDATE on table public.push_subscriptions to anon;
grant DELETE on table public.push_subscriptions to authenticated;
grant INSERT on table public.push_subscriptions to authenticated;
grant MAINTAIN on table public.push_subscriptions to authenticated;
grant SELECT on table public.push_subscriptions to authenticated;
grant UPDATE on table public.push_subscriptions to authenticated;
grant DELETE on table public.push_subscriptions to service_role;
grant INSERT on table public.push_subscriptions to service_role;
grant MAINTAIN on table public.push_subscriptions to service_role;
grant REFERENCES on table public.push_subscriptions to service_role;
grant SELECT on table public.push_subscriptions to service_role;
grant TRIGGER on table public.push_subscriptions to service_role;
grant TRUNCATE on table public.push_subscriptions to service_role;
grant UPDATE on table public.push_subscriptions to service_role;
grant MAINTAIN on table public.quests to anon;
grant DELETE on table public.quests to authenticated;
grant INSERT on table public.quests to authenticated;
grant MAINTAIN on table public.quests to authenticated;
grant SELECT on table public.quests to authenticated;
grant UPDATE on table public.quests to authenticated;
grant DELETE on table public.quests to service_role;
grant INSERT on table public.quests to service_role;
grant MAINTAIN on table public.quests to service_role;
grant REFERENCES on table public.quests to service_role;
grant SELECT on table public.quests to service_role;
grant TRIGGER on table public.quests to service_role;
grant TRUNCATE on table public.quests to service_role;
grant UPDATE on table public.quests to service_role;
grant MAINTAIN on table public.rolls to anon;
grant DELETE on table public.rolls to authenticated;
grant INSERT on table public.rolls to authenticated;
grant MAINTAIN on table public.rolls to authenticated;
grant SELECT on table public.rolls to authenticated;
grant UPDATE on table public.rolls to authenticated;
grant DELETE on table public.rolls to service_role;
grant INSERT on table public.rolls to service_role;
grant MAINTAIN on table public.rolls to service_role;
grant REFERENCES on table public.rolls to service_role;
grant SELECT on table public.rolls to service_role;
grant TRIGGER on table public.rolls to service_role;
grant TRUNCATE on table public.rolls to service_role;
grant UPDATE on table public.rolls to service_role;
grant MAINTAIN on table public.site_settings to anon;
grant DELETE on table public.site_settings to authenticated;
grant INSERT on table public.site_settings to authenticated;
grant MAINTAIN on table public.site_settings to authenticated;
grant SELECT on table public.site_settings to authenticated;
grant UPDATE on table public.site_settings to authenticated;
grant DELETE on table public.site_settings to service_role;
grant INSERT on table public.site_settings to service_role;
grant MAINTAIN on table public.site_settings to service_role;
grant REFERENCES on table public.site_settings to service_role;
grant SELECT on table public.site_settings to service_role;
grant TRIGGER on table public.site_settings to service_role;
grant TRUNCATE on table public.site_settings to service_role;
grant UPDATE on table public.site_settings to service_role;
grant MAINTAIN on table public.starter_ratings to anon;
grant DELETE on table public.starter_ratings to authenticated;
grant MAINTAIN on table public.starter_ratings to authenticated;
grant SELECT on table public.starter_ratings to authenticated;
grant DELETE on table public.starter_ratings to service_role;
grant INSERT on table public.starter_ratings to service_role;
grant MAINTAIN on table public.starter_ratings to service_role;
grant REFERENCES on table public.starter_ratings to service_role;
grant SELECT on table public.starter_ratings to service_role;
grant TRIGGER on table public.starter_ratings to service_role;
grant TRUNCATE on table public.starter_ratings to service_role;
grant UPDATE on table public.starter_ratings to service_role;
grant MAINTAIN on table public.starters to anon;
grant SELECT on table public.starters to anon;
grant DELETE on table public.starters to authenticated;
grant INSERT on table public.starters to authenticated;
grant MAINTAIN on table public.starters to authenticated;
grant SELECT on table public.starters to authenticated;
grant UPDATE on table public.starters to authenticated;
grant DELETE on table public.starters to service_role;
grant INSERT on table public.starters to service_role;
grant MAINTAIN on table public.starters to service_role;
grant REFERENCES on table public.starters to service_role;
grant SELECT on table public.starters to service_role;
grant TRIGGER on table public.starters to service_role;
grant TRUNCATE on table public.starters to service_role;
grant UPDATE on table public.starters to service_role;
grant MAINTAIN on table public.stories to anon;
grant DELETE on table public.stories to authenticated;
grant INSERT on table public.stories to authenticated;
grant MAINTAIN on table public.stories to authenticated;
grant SELECT on table public.stories to authenticated;
grant UPDATE on table public.stories to authenticated;
grant DELETE on table public.stories to service_role;
grant INSERT on table public.stories to service_role;
grant MAINTAIN on table public.stories to service_role;
grant REFERENCES on table public.stories to service_role;
grant SELECT on table public.stories to service_role;
grant TRIGGER on table public.stories to service_role;
grant TRUNCATE on table public.stories to service_role;
grant UPDATE on table public.stories to service_role;
grant MAINTAIN on table public.story_ratings to anon;
grant DELETE on table public.story_ratings to authenticated;
grant MAINTAIN on table public.story_ratings to authenticated;
grant SELECT on table public.story_ratings to authenticated;
grant DELETE on table public.story_ratings to service_role;
grant INSERT on table public.story_ratings to service_role;
grant MAINTAIN on table public.story_ratings to service_role;
grant REFERENCES on table public.story_ratings to service_role;
grant SELECT on table public.story_ratings to service_role;
grant TRIGGER on table public.story_ratings to service_role;
grant TRUNCATE on table public.story_ratings to service_role;
grant UPDATE on table public.story_ratings to service_role;
grant MAINTAIN on table public.table_saved_maps to anon;
grant REFERENCES on table public.table_saved_maps to anon;
grant TRIGGER on table public.table_saved_maps to anon;
grant TRUNCATE on table public.table_saved_maps to anon;
grant DELETE on table public.table_saved_maps to authenticated;
grant INSERT on table public.table_saved_maps to authenticated;
grant MAINTAIN on table public.table_saved_maps to authenticated;
grant REFERENCES on table public.table_saved_maps to authenticated;
grant SELECT on table public.table_saved_maps to authenticated;
grant TRIGGER on table public.table_saved_maps to authenticated;
grant TRUNCATE on table public.table_saved_maps to authenticated;
grant UPDATE on table public.table_saved_maps to authenticated;
grant DELETE on table public.table_saved_maps to service_role;
grant INSERT on table public.table_saved_maps to service_role;
grant MAINTAIN on table public.table_saved_maps to service_role;
grant REFERENCES on table public.table_saved_maps to service_role;
grant SELECT on table public.table_saved_maps to service_role;
grant TRIGGER on table public.table_saved_maps to service_role;
grant TRUNCATE on table public.table_saved_maps to service_role;
grant UPDATE on table public.table_saved_maps to service_role;
grant DELETE on table public.user_achievements to authenticated;
grant INSERT on table public.user_achievements to authenticated;
grant MAINTAIN on table public.user_achievements to authenticated;
grant SELECT on table public.user_achievements to authenticated;
grant UPDATE on table public.user_achievements to authenticated;
grant DELETE on table public.user_achievements to service_role;
grant INSERT on table public.user_achievements to service_role;
grant MAINTAIN on table public.user_achievements to service_role;
grant REFERENCES on table public.user_achievements to service_role;
grant SELECT on table public.user_achievements to service_role;
grant TRIGGER on table public.user_achievements to service_role;
grant TRUNCATE on table public.user_achievements to service_role;
grant UPDATE on table public.user_achievements to service_role;

-- 10_default_privileges
alter default privileges for role supabase_admin in schema public  grant SELECT on sequences to postgres;
alter default privileges for role supabase_admin in schema public  grant UPDATE on sequences to postgres;
alter default privileges for role supabase_admin in schema public  grant USAGE on sequences to postgres;
alter default privileges for role supabase_admin in schema public  grant SELECT on sequences to anon;
alter default privileges for role supabase_admin in schema public  grant UPDATE on sequences to anon;
alter default privileges for role supabase_admin in schema public  grant USAGE on sequences to anon;
alter default privileges for role supabase_admin in schema public  grant SELECT on sequences to authenticated;
alter default privileges for role supabase_admin in schema public  grant UPDATE on sequences to authenticated;
alter default privileges for role supabase_admin in schema public  grant USAGE on sequences to authenticated;
alter default privileges for role supabase_admin in schema public  grant SELECT on sequences to service_role;
alter default privileges for role supabase_admin in schema public  grant UPDATE on sequences to service_role;
alter default privileges for role supabase_admin in schema public  grant USAGE on sequences to service_role;
alter default privileges for role supabase_admin in schema public  grant INSERT on tables to postgres;
alter default privileges for role supabase_admin in schema public  grant SELECT on tables to postgres;
alter default privileges for role supabase_admin in schema public  grant UPDATE on tables to postgres;
alter default privileges for role supabase_admin in schema public  grant DELETE on tables to postgres;
alter default privileges for role supabase_admin in schema public  grant TRUNCATE on tables to postgres;
alter default privileges for role supabase_admin in schema public  grant REFERENCES on tables to postgres;
alter default privileges for role supabase_admin in schema public  grant TRIGGER on tables to postgres;
alter default privileges for role supabase_admin in schema public  grant MAINTAIN on tables to postgres;
alter default privileges for role supabase_admin in schema public  grant INSERT on tables to anon;
alter default privileges for role supabase_admin in schema public  grant SELECT on tables to anon;
alter default privileges for role supabase_admin in schema public  grant UPDATE on tables to anon;
alter default privileges for role supabase_admin in schema public  grant DELETE on tables to anon;
alter default privileges for role supabase_admin in schema public  grant TRUNCATE on tables to anon;
alter default privileges for role supabase_admin in schema public  grant REFERENCES on tables to anon;
alter default privileges for role supabase_admin in schema public  grant TRIGGER on tables to anon;
alter default privileges for role supabase_admin in schema public  grant MAINTAIN on tables to anon;
alter default privileges for role supabase_admin in schema public  grant INSERT on tables to authenticated;
alter default privileges for role supabase_admin in schema public  grant SELECT on tables to authenticated;
alter default privileges for role supabase_admin in schema public  grant UPDATE on tables to authenticated;
alter default privileges for role supabase_admin in schema public  grant DELETE on tables to authenticated;
alter default privileges for role supabase_admin in schema public  grant TRUNCATE on tables to authenticated;
alter default privileges for role supabase_admin in schema public  grant REFERENCES on tables to authenticated;
alter default privileges for role supabase_admin in schema public  grant TRIGGER on tables to authenticated;
alter default privileges for role supabase_admin in schema public  grant MAINTAIN on tables to authenticated;
alter default privileges for role supabase_admin in schema public  grant INSERT on tables to service_role;
alter default privileges for role supabase_admin in schema public  grant SELECT on tables to service_role;
alter default privileges for role supabase_admin in schema public  grant UPDATE on tables to service_role;
alter default privileges for role supabase_admin in schema public  grant DELETE on tables to service_role;
alter default privileges for role supabase_admin in schema public  grant TRUNCATE on tables to service_role;
alter default privileges for role supabase_admin in schema public  grant REFERENCES on tables to service_role;
alter default privileges for role supabase_admin in schema public  grant TRIGGER on tables to service_role;
alter default privileges for role supabase_admin in schema public  grant MAINTAIN on tables to service_role;
alter default privileges for role supabase_admin in schema public  grant EXECUTE on functions to postgres;
alter default privileges for role supabase_admin in schema public  grant EXECUTE on functions to anon;
alter default privileges for role supabase_admin in schema public  grant EXECUTE on functions to authenticated;
alter default privileges for role supabase_admin in schema public  grant EXECUTE on functions to service_role;
alter default privileges for role postgres in schema storage  grant INSERT on tables to postgres;
alter default privileges for role postgres in schema storage  grant SELECT on tables to postgres;
alter default privileges for role postgres in schema storage  grant UPDATE on tables to postgres;
alter default privileges for role postgres in schema storage  grant DELETE on tables to postgres;
alter default privileges for role postgres in schema storage  grant TRUNCATE on tables to postgres;
alter default privileges for role postgres in schema storage  grant REFERENCES on tables to postgres;
alter default privileges for role postgres in schema storage  grant TRIGGER on tables to postgres;
alter default privileges for role postgres in schema storage  grant MAINTAIN on tables to postgres;
alter default privileges for role postgres in schema storage  grant INSERT on tables to anon;
alter default privileges for role postgres in schema storage  grant SELECT on tables to anon;
alter default privileges for role postgres in schema storage  grant UPDATE on tables to anon;
alter default privileges for role postgres in schema storage  grant DELETE on tables to anon;
alter default privileges for role postgres in schema storage  grant TRUNCATE on tables to anon;
alter default privileges for role postgres in schema storage  grant REFERENCES on tables to anon;
alter default privileges for role postgres in schema storage  grant TRIGGER on tables to anon;
alter default privileges for role postgres in schema storage  grant MAINTAIN on tables to anon;
alter default privileges for role postgres in schema storage  grant INSERT on tables to authenticated;
alter default privileges for role postgres in schema storage  grant SELECT on tables to authenticated;
alter default privileges for role postgres in schema storage  grant UPDATE on tables to authenticated;
alter default privileges for role postgres in schema storage  grant DELETE on tables to authenticated;
alter default privileges for role postgres in schema storage  grant TRUNCATE on tables to authenticated;
alter default privileges for role postgres in schema storage  grant REFERENCES on tables to authenticated;
alter default privileges for role postgres in schema storage  grant TRIGGER on tables to authenticated;
alter default privileges for role postgres in schema storage  grant MAINTAIN on tables to authenticated;
alter default privileges for role postgres in schema storage  grant INSERT on tables to service_role;
alter default privileges for role postgres in schema storage  grant SELECT on tables to service_role;
alter default privileges for role postgres in schema storage  grant UPDATE on tables to service_role;
alter default privileges for role postgres in schema storage  grant DELETE on tables to service_role;
alter default privileges for role postgres in schema storage  grant TRUNCATE on tables to service_role;
alter default privileges for role postgres in schema storage  grant REFERENCES on tables to service_role;
alter default privileges for role postgres in schema storage  grant TRIGGER on tables to service_role;
alter default privileges for role postgres in schema storage  grant MAINTAIN on tables to service_role;
alter default privileges for role postgres in schema storage  grant EXECUTE on functions to postgres;
alter default privileges for role postgres in schema storage  grant EXECUTE on functions to anon;
alter default privileges for role postgres in schema storage  grant EXECUTE on functions to authenticated;
alter default privileges for role postgres in schema storage  grant EXECUTE on functions to service_role;
alter default privileges for role postgres in schema storage  grant SELECT on sequences to postgres;
alter default privileges for role postgres in schema storage  grant UPDATE on sequences to postgres;
alter default privileges for role postgres in schema storage  grant USAGE on sequences to postgres;
alter default privileges for role postgres in schema storage  grant SELECT on sequences to anon;
alter default privileges for role postgres in schema storage  grant UPDATE on sequences to anon;
alter default privileges for role postgres in schema storage  grant USAGE on sequences to anon;
alter default privileges for role postgres in schema storage  grant SELECT on sequences to authenticated;
alter default privileges for role postgres in schema storage  grant UPDATE on sequences to authenticated;
alter default privileges for role postgres in schema storage  grant USAGE on sequences to authenticated;
alter default privileges for role postgres in schema storage  grant SELECT on sequences to service_role;
alter default privileges for role postgres in schema storage  grant UPDATE on sequences to service_role;
alter default privileges for role postgres in schema storage  grant USAGE on sequences to service_role;
alter default privileges for role supabase_auth_admin in schema auth  grant INSERT on tables to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant SELECT on tables to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant UPDATE on tables to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant DELETE on tables to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant TRUNCATE on tables to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant REFERENCES on tables to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant TRIGGER on tables to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant MAINTAIN on tables to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant INSERT on tables to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant SELECT on tables to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant UPDATE on tables to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant DELETE on tables to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant TRUNCATE on tables to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant REFERENCES on tables to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant TRIGGER on tables to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant MAINTAIN on tables to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant SELECT on sequences to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant UPDATE on sequences to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant USAGE on sequences to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant SELECT on sequences to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant UPDATE on sequences to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant USAGE on sequences to dashboard_user;
alter default privileges for role supabase_auth_admin in schema auth  grant EXECUTE on functions to postgres;
alter default privileges for role supabase_auth_admin in schema auth  grant EXECUTE on functions to dashboard_user;
alter default privileges for role supabase_admin in schema graphql_public  grant SELECT on sequences to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant UPDATE on sequences to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant USAGE on sequences to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant SELECT on sequences to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant UPDATE on sequences to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant USAGE on sequences to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant SELECT on sequences to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant UPDATE on sequences to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant USAGE on sequences to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant SELECT on sequences to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant UPDATE on sequences to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant USAGE on sequences to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant INSERT on tables to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant SELECT on tables to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant UPDATE on tables to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant DELETE on tables to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant TRUNCATE on tables to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant REFERENCES on tables to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant TRIGGER on tables to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant MAINTAIN on tables to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant INSERT on tables to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant SELECT on tables to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant UPDATE on tables to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant DELETE on tables to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant TRUNCATE on tables to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant REFERENCES on tables to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant TRIGGER on tables to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant MAINTAIN on tables to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant INSERT on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant SELECT on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant UPDATE on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant DELETE on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant TRUNCATE on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant REFERENCES on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant TRIGGER on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant MAINTAIN on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant INSERT on tables to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant SELECT on tables to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant UPDATE on tables to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant DELETE on tables to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant TRUNCATE on tables to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant REFERENCES on tables to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant TRIGGER on tables to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant MAINTAIN on tables to service_role;
alter default privileges for role supabase_admin in schema graphql_public  grant EXECUTE on functions to postgres;
alter default privileges for role supabase_admin in schema graphql_public  grant EXECUTE on functions to anon;
alter default privileges for role supabase_admin in schema graphql_public  grant EXECUTE on functions to authenticated;
alter default privileges for role supabase_admin in schema graphql_public  grant EXECUTE on functions to service_role;
alter default privileges for role supabase_admin in schema extensions  grant INSERT on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant SELECT on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant UPDATE on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant DELETE on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant TRUNCATE on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant REFERENCES on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant TRIGGER on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant MAINTAIN on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant EXECUTE on functions to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant SELECT on sequences to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant UPDATE on sequences to postgres with grant option;
alter default privileges for role supabase_admin in schema extensions  grant USAGE on sequences to postgres with grant option;
alter default privileges for role supabase_admin in schema graphql  grant INSERT on tables to postgres;
alter default privileges for role supabase_admin in schema graphql  grant SELECT on tables to postgres;
alter default privileges for role supabase_admin in schema graphql  grant UPDATE on tables to postgres;
alter default privileges for role supabase_admin in schema graphql  grant DELETE on tables to postgres;
alter default privileges for role supabase_admin in schema graphql  grant TRUNCATE on tables to postgres;
alter default privileges for role supabase_admin in schema graphql  grant REFERENCES on tables to postgres;
alter default privileges for role supabase_admin in schema graphql  grant TRIGGER on tables to postgres;
alter default privileges for role supabase_admin in schema graphql  grant MAINTAIN on tables to postgres;
alter default privileges for role supabase_admin in schema graphql  grant INSERT on tables to anon;
alter default privileges for role supabase_admin in schema graphql  grant SELECT on tables to anon;
alter default privileges for role supabase_admin in schema graphql  grant UPDATE on tables to anon;
alter default privileges for role supabase_admin in schema graphql  grant DELETE on tables to anon;
alter default privileges for role supabase_admin in schema graphql  grant TRUNCATE on tables to anon;
alter default privileges for role supabase_admin in schema graphql  grant REFERENCES on tables to anon;
alter default privileges for role supabase_admin in schema graphql  grant TRIGGER on tables to anon;
alter default privileges for role supabase_admin in schema graphql  grant MAINTAIN on tables to anon;
alter default privileges for role supabase_admin in schema graphql  grant INSERT on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant SELECT on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant UPDATE on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant DELETE on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant TRUNCATE on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant REFERENCES on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant TRIGGER on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant MAINTAIN on tables to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant INSERT on tables to service_role;
alter default privileges for role supabase_admin in schema graphql  grant SELECT on tables to service_role;
alter default privileges for role supabase_admin in schema graphql  grant UPDATE on tables to service_role;
alter default privileges for role supabase_admin in schema graphql  grant DELETE on tables to service_role;
alter default privileges for role supabase_admin in schema graphql  grant TRUNCATE on tables to service_role;
alter default privileges for role supabase_admin in schema graphql  grant REFERENCES on tables to service_role;
alter default privileges for role supabase_admin in schema graphql  grant TRIGGER on tables to service_role;
alter default privileges for role supabase_admin in schema graphql  grant MAINTAIN on tables to service_role;
alter default privileges for role supabase_admin in schema graphql  grant EXECUTE on functions to postgres;
alter default privileges for role supabase_admin in schema graphql  grant EXECUTE on functions to anon;
alter default privileges for role supabase_admin in schema graphql  grant EXECUTE on functions to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant EXECUTE on functions to service_role;
alter default privileges for role supabase_admin in schema graphql  grant SELECT on sequences to postgres;
alter default privileges for role supabase_admin in schema graphql  grant UPDATE on sequences to postgres;
alter default privileges for role supabase_admin in schema graphql  grant USAGE on sequences to postgres;
alter default privileges for role supabase_admin in schema graphql  grant SELECT on sequences to anon;
alter default privileges for role supabase_admin in schema graphql  grant UPDATE on sequences to anon;
alter default privileges for role supabase_admin in schema graphql  grant USAGE on sequences to anon;
alter default privileges for role supabase_admin in schema graphql  grant SELECT on sequences to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant UPDATE on sequences to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant USAGE on sequences to authenticated;
alter default privileges for role supabase_admin in schema graphql  grant SELECT on sequences to service_role;
alter default privileges for role supabase_admin in schema graphql  grant UPDATE on sequences to service_role;
alter default privileges for role supabase_admin in schema graphql  grant USAGE on sequences to service_role;
alter default privileges for role supabase_admin in schema realtime  grant SELECT on sequences to postgres;
alter default privileges for role supabase_admin in schema realtime  grant UPDATE on sequences to postgres;
alter default privileges for role supabase_admin in schema realtime  grant USAGE on sequences to postgres;
alter default privileges for role supabase_admin in schema realtime  grant SELECT on sequences to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant UPDATE on sequences to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant USAGE on sequences to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant EXECUTE on functions to postgres;
alter default privileges for role supabase_admin in schema realtime  grant EXECUTE on functions to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant INSERT on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema realtime  grant SELECT on tables to postgres with grant option;
alter default privileges for role supabase_admin in schema realtime  grant UPDATE on tables to postgres;
alter default privileges for role supabase_admin in schema realtime  grant DELETE on tables to postgres;
alter default privileges for role supabase_admin in schema realtime  grant TRUNCATE on tables to postgres;
alter default privileges for role supabase_admin in schema realtime  grant REFERENCES on tables to postgres;
alter default privileges for role supabase_admin in schema realtime  grant TRIGGER on tables to postgres;
alter default privileges for role supabase_admin in schema realtime  grant MAINTAIN on tables to postgres;
alter default privileges for role supabase_admin in schema realtime  grant INSERT on tables to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant SELECT on tables to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant UPDATE on tables to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant DELETE on tables to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant TRUNCATE on tables to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant REFERENCES on tables to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant TRIGGER on tables to dashboard_user;
alter default privileges for role supabase_admin in schema realtime  grant MAINTAIN on tables to dashboard_user;
alter default privileges for role postgres in schema public  grant SELECT on sequences to postgres;
alter default privileges for role postgres in schema public  grant UPDATE on sequences to postgres;
alter default privileges for role postgres in schema public  grant USAGE on sequences to postgres;
alter default privileges for role postgres in schema public  grant EXECUTE on functions to postgres;
alter default privileges for role postgres in schema public  grant INSERT on tables to postgres;
alter default privileges for role postgres in schema public  grant SELECT on tables to postgres;
alter default privileges for role postgres in schema public  grant UPDATE on tables to postgres;
alter default privileges for role postgres in schema public  grant DELETE on tables to postgres;
alter default privileges for role postgres in schema public  grant TRUNCATE on tables to postgres;
alter default privileges for role postgres in schema public  grant REFERENCES on tables to postgres;
alter default privileges for role postgres in schema public  grant TRIGGER on tables to postgres;
alter default privileges for role postgres in schema public  grant MAINTAIN on tables to postgres;
alter default privileges for role postgres in schema public  grant TRUNCATE on tables to anon;
alter default privileges for role postgres in schema public  grant REFERENCES on tables to anon;
alter default privileges for role postgres in schema public  grant TRIGGER on tables to anon;
alter default privileges for role postgres in schema public  grant MAINTAIN on tables to anon;
alter default privileges for role postgres in schema public  grant INSERT on tables to authenticated;
alter default privileges for role postgres in schema public  grant SELECT on tables to authenticated;
alter default privileges for role postgres in schema public  grant UPDATE on tables to authenticated;
alter default privileges for role postgres in schema public  grant DELETE on tables to authenticated;
alter default privileges for role postgres in schema public  grant TRUNCATE on tables to authenticated;
alter default privileges for role postgres in schema public  grant REFERENCES on tables to authenticated;
alter default privileges for role postgres in schema public  grant TRIGGER on tables to authenticated;
alter default privileges for role postgres in schema public  grant MAINTAIN on tables to authenticated;
alter default privileges for role postgres in schema public  grant INSERT on tables to service_role;
alter default privileges for role postgres in schema public  grant SELECT on tables to service_role;
alter default privileges for role postgres in schema public  grant UPDATE on tables to service_role;
alter default privileges for role postgres in schema public  grant DELETE on tables to service_role;
alter default privileges for role postgres in schema public  grant TRUNCATE on tables to service_role;
alter default privileges for role postgres in schema public  grant REFERENCES on tables to service_role;
alter default privileges for role postgres in schema public  grant TRIGGER on tables to service_role;
alter default privileges for role postgres in schema public  grant MAINTAIN on tables to service_role;
