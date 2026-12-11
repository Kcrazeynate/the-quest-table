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
