-- Strip the hidden mood tag in the auto-log trigger (2026-12-06, v312)
--
-- DM narration now carries a hidden "[mood:town]" tag (see
-- mood-tag-convention.md): "[AI chat] [mood:town] ..." in AI chat, or
-- "[mood:town] ..." first on a board post. The tag is stripped before
-- any player sees a post, so it must also be stripped here, or the
-- Campaign Log would show "[mood:town]" at the start of its entries.
--
-- Change vs auto-log-campaign-decisions.sql: the trigger strips a
-- leading mood tag from the message body before the prefix chain runs
-- (so a mood-tagged [Decision] still logs), and again from v_text
-- after the "[AI chat] " prefix is removed. Everything else is
-- verbatim. CREATE OR REPLACE, trigger re-created, no column change.

create or replace function public.auto_log_campaign_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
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
$function$;

drop trigger if exists trg_auto_log_campaign_message on public.messages;

create trigger trg_auto_log_campaign_message
  after insert on public.messages
  for each row
  execute function public.auto_log_campaign_message();

-- Post-checks (run these, expect all true / the trigger present):
-- select count(*) from pg_trigger where tgname = 'trg_auto_log_campaign_message';
-- select pg_get_functiondef(oid) like '%mood:%' from pg_proc where proname = 'auto_log_campaign_message';
