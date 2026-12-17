-- Phase 5, step 2 — chunk 3 of 4. Run after chunk 2.
-- create_party_campaign with an optional starter id and an optional
-- expected-active id, plus the guard trigger extended to starter_id.
-- Expected: Success. No rows returned.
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
