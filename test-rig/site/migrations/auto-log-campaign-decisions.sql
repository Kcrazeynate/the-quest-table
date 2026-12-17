-- Auto-log campaign decisions (2026-12-06, Nathan approved ~21:20 PT)
--
-- Problem: the Campaign Log (log_entries) was manual-only. Dragon of
-- Icespire Peak had a single entry while ten beats of play happened on
-- the board / in AI chat, because nobody hand-wrote them.
--
-- Design (per Nathan's 21:21 PT constraint): the trigger watches the
-- messages/board table itself. It does NOT depend on the Gemini key,
-- the gemini-ai Edge Function, or in-app AI chat. Any DM narration post
-- that lands in messages logs itself, however it got there: the Couples
-- Campaign chat worker posting as Rick, a human DM posting on the board,
-- or an in-app AI-chat reply. If there is no AI key connected, there is
-- no AI narration to log; the trigger only logs what actually gets posted.
--
-- What logs (one log_entries row per messages row):
--   1. "[AI chat] " posts by author Rick — DM narration, whatever source
--      posted it (worker, in-app AI chat, manual).
--   2. "[Decision] " posts, any author — the board's explicit decision
--      marker (Nathan posts decisions as a player).
--   3. "[start of scene] " / "[end of scene] " posts, any author.
--   4. Plain (untagged) posts by author Rick — DM board narration and
--      DM answers on the board.
-- What does NOT log:
--   - "[Question] " posts and any other player post. Questions are not
--     decisions; player chatter is not narration.
--   - AI-chat posts by anyone other than Rick (player questions to the DM).
--
-- Dedupe: log_entries.source_message_id records the messages row that
-- produced the entry (partial unique index, so the trigger and any
-- backfill can both insert ON CONFLICT DO NOTHING). A second guard skips
-- an entry whose identical body was already logged for the same campaign
-- within the last 10 minutes, covering a narration posted twice in
-- quick succession.
--
-- The function is SECURITY DEFINER so the insert bypasses the DM-only
-- log_entries INSERT policy: a player posting a [Decision] must still
-- produce a log row, and the worker posts with the service key, not as
-- the campaign DM. The trigger only ever inserts; it never updates or
-- deletes, and it returns NEW so the message insert is unaffected.
-- A failure inside the trigger must never block posting a message, so
-- the insert is wrapped in its own exception block.
--
-- Run order: apply this migration, then backfill the Dragon beats
-- 107-116 (one row per beat, source_message_id = the messages row id).

alter table public.log_entries
  add column if not exists source_message_id uuid;

create unique index if not exists log_entries_source_message_id_key
  on public.log_entries (source_message_id)
  where source_message_id is not null;

create or replace function public.auto_log_campaign_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_text text;
  v_title text;
  v_first text;
  v_second text;
begin
  if new.campaign_id is null or new.body is null then
    return new;
  end if;

  -- Decide whether this message is DM narration or a decision.
  if new.body like '[AI chat] %' then
    if new.author is distinct from 'Rick' then
      return new; -- a player speaking in AI chat, not DM narration
    end if;
    v_text := substr(new.body, length('[AI chat] ') + 1);
  elsif new.body like '[Decision] %' then
    v_text := substr(new.body, length('[Decision] ') + 1);
  elsif new.body like '[start of scene] %' then
    v_text := substr(new.body, length('[start of scene] ') + 1);
  elsif new.body like '[end of scene] %' then
    v_text := substr(new.body, length('[end of scene] ') + 1);
  elsif new.body not like '[%' and new.author = 'Rick' then
    v_text := new.body; -- plain DM board narration / answer
  else
    return new; -- [Question] and every other player post: no log row
  end if;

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

-- Post-checks (fail loudly if any of these is wrong):
-- 1. Column + index exist.
-- 2. Trigger exists and calls the function.
-- 3. Function is security definer.
do $do$
declare
  v_col boolean;
  v_idx boolean;
  v_trg boolean;
  v_secdef boolean;
begin
  select exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'log_entries'
      and column_name = 'source_message_id'
  ) into v_col;
  select exists (
    select 1 from pg_indexes
    where schemaname = 'public'
      and indexname = 'log_entries_source_message_id_key'
  ) into v_idx;
  select exists (
    select 1 from pg_trigger
    where tgname = 'trg_auto_log_campaign_message'
  ) into v_trg;
  select prosecdef from pg_proc
    where proname = 'auto_log_campaign_message'
      and pronamespace = 'public'::regnamespace
  into v_secdef;
  if not (v_col and v_idx and v_trg and coalesce(v_secdef, false)) then
    raise exception 'auto-log post-check failed: col=% idx=% trg=% secdef=%',
      v_col, v_idx, v_trg, v_secdef;
  end if;
end;
$do$;
