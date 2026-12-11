-- rename-party.sql
-- Table (party) rename: the table's DM renames their table
-- (Nathan's directive, 2026-12-10 ~22:54 PT).
--
-- Background (verified in the live code and schema, 2026-12-10):
--   * A party's name is set once by create_party and can never be
--     edited afterwards. Campaigns have a rename (Campaign Settings
--     -> Campaign name, a direct campaigns update under the "Owner
--     update" RLS policy); parties have no equivalent.
--   * parties carries SELECT-only RLS for clients ("Party members
--     read"); every party write goes through a SECURITY DEFINER RPC
--     (create_party, transfer_party_dm, leave_party, ...). So the
--     party equivalent of the campaign rename is an RPC in that
--     family, not a new update policy.
--   * Nothing caches the party name: the app reads parties.name on
--     every load (Parties cards, Profile -> Tables), and the push
--     senders fetch parties.name fresh from REST on every run
--     (push-common.js watchedCampaigns), so a rename shows up
--     everywhere on the next read with no other change.
--
-- What this adds: public.rename_party(p_party_id, p_name), gated on
-- public.is_party_dm (party_members role 'dm', the same gate
-- transfer_party_dm uses). The name is trimmed; blank names are
-- rejected with create_party's own message, and names are capped
-- at 60 characters (the app's longest name-field cap, the DM
-- animation name input; every real table name is far under it).
--
-- Idempotent: create or replace + drop-if-exists grants pattern
-- from the party RPC family; running it twice changes nothing the
-- second time.
--
-- Run in the Supabase SQL editor. Expect "Success. No rows returned".

begin;

create or replace function public.rename_party(p_party_id uuid, p_name text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  if auth.uid() is null then
    raise exception 'rename_party requires a signed-in user.';
  end if;
  if not public.is_party_dm(p_party_id) then
    raise exception 'Only the party DM can rename the party.';
  end if;
  v_name := btrim(coalesce(p_name, ''));
  if v_name = '' then
    raise exception 'Give the party a name.';
  end if;
  if char_length(v_name) > 60 then
    raise exception 'Party names are limited to 60 characters.';
  end if;
  update public.parties set name = v_name where id = p_party_id;
  return true;
end;
$$;

revoke execute on function public.rename_party(uuid, text) from public, anon;
grant execute on function public.rename_party(uuid, text) to authenticated;

commit;
