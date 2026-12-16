-- ===========================================================================
-- Achievement Tracker — Wave 2, chunk 2
-- ===========================================================================
-- Status: APPROVED FOR PRODUCTION. Clone-rehearsed 2026-12-10
-- (project yenjnwgshqattyxbsnra; see
-- achievement-rehearsal/2026-12-10-wave2/REPORT.md); Nathan's
-- rulings on J1/J2/J3/J6 given 2026-12-10 ~13:25 PT and his
-- production Go ~13:27 PT. Run on production 2026-12-10 (see
-- achievement-rehearsal/2026-12-10-wave2/PROD-RUN.md).
--
-- Scope (design: achievement-tracker-design.md, Decision 5, Decision 8,
-- Decision 9 wave split, Build order step 4): the 7 wave-2 badges —
--   natural_20, natural_1        (first_event on 'roll', payload_filter
--                                 {"natural": 20} / {"natural": 1})
--   boss_slayer                  (event_flag on 'combat_ended',
--                                 flag_field 'boss_defeated')
--   flawless_victory             (event_flag on 'combat_ended',
--                                 flag_field 'flawless')
--   last_one_standing            (event_flag on 'combat_ended',
--                                 flag_field 'last_one_standing')
--   lifesaver                    (event_flag on 'heal',
--                                 flag_field 'target_was_down')
--   back_from_the_brink          (event_flag on 'death_save',
--                                 flag_field 'stabilized')
-- The 7 definitions already exist in the registry (inserted inactive by
-- wave 1 chunk 1, verified on production 2026-12-10: 22 rows, 14
-- active). This chunk adds the missing data paths and flips them
-- active. The evaluator itself does NOT change: every wave-2 rule
-- shape was already implemented and validated in wave 1.
--
-- PRODUCTION-RUN AMENDMENT (2026-12-10, Nathan's ruling on J1):
-- SIX definitions activate, not seven. lifesaver stays INACTIVE.
-- Nathan's reasoning: it doesn't have to be a healer who brings a
-- downed player back — anyone can give them a healing potion or a
-- hand up — and the app has no healing/revival attribution tracking,
-- so Lifesaver credit cannot be assigned fairly yet. The §4 heal
-- trigger still ships (it records heal events; the inactive
-- definition simply never awards), but those recorded events must
-- NOT be retroactively rechecked for lifesaver if/when attribution
-- tracking lands later — Lifesaver starts counting from that day
-- forward unless Nathan rules otherwise. The other rulings stand as
-- built: J2 (dropped players don't earn boss_slayer), J3
-- (last_one_standing needs >= 2 participants), J6 (a boss removed
-- from the tracker counts as down).
--
-- Contents:
--   §1  rolls.natural column (+ range check). NO backfill: the design
--       forbids promising historical nat awards from parsing the
--       free-text detail column ("Rolls saved as totals cannot be
--       un-mixed from their modifier"). Naturals earn from launch.
--   §2  combatants.is_boss column (Decision 8 LOCKED: the explicit
--       checkbox is the ONLY definition of a boss).
--   §3  'roll' event trigger on rolls insert.
--   §4  'heal' event trigger on character_changes insert (kind 'hp').
--   §5  'death_save' event trigger on characters update of the
--       death-save columns.
--   §6  record_combat_outcome RPC (the one genuinely new call site).
--   §7  Activation of 6 of the 7 definitions + post-checks
--       (lifesaver held inactive — see the production-run amendment
--       above, Nathan's 2026-12-10 J1 ruling).
--
-- Judgement calls made where the design is silent (flagged for
-- Nathan in the rehearsal report; none changes a locked rule):
--   J1  Lifesaver earner = the account that applied the HP change
--       (auth.uid() at the character_changes insert). The app records
--       no "healed by" character anywhere, and HP edits are DM-only,
--       so in practice this credits the DM's account. The event is
--       only emitted for source <> 'battle' rows (tracker write-back
--       at battle end is a sync, not a heal) with hp rising from
--       exactly 0. Undo never inserts a change row, so an undone heal
--       cannot double-emit; like every badge, an earned Lifesaver is
--       not revoked by a later undo (the log is append-only).
--   J2  combat_ended events are recorded for SURVIVING player
--       characters only (design, Event sources table: "one event
--       per surviving player character"). A player who dropped in
--       the fight therefore does not earn boss_slayer from it;
--       flawless_victory is unaffected (it requires nobody dropped,
--       so every participant is a survivor when it can fire).
--   J3  last_one_standing additionally requires >= 2 participant
--       player characters (mirrors the locked flawless gate): a
--       one-character "fight" cannot trivially award it.
--   J4  boss_defeated arrives from the app (it alone can know a boss
--       was removed from the tracker after falling — the auto-
--       tracker removes dead enemies). The RPC overrides it to false
--       if any is_boss combatant is still standing (hp > 0) in the
--       table at call time, and the app is expected to call BEFORE
--       clearing the combatants.
--   J5  The combat_ended payload stores survivors as user ids (the
--       design's example payload showed character names; the seeded
--       evaluator reads only the precomputed boolean flags, and ids
--       are the auditable form).
--
-- Idempotent: safe to re-run. One transaction: any failure rolls the
-- whole chunk back.
-- ===========================================================================

begin;

-- ===========================================================================
-- §1. rolls.natural
-- ===========================================================================

alter table public.rolls
  add column if not exists "natural" integer;

do $do$
begin
  if not exists (
    select 1 from pg_constraint
     where conname = 'rolls_natural_range'
       and conrelid = 'public.rolls'::regclass) then
    alter table public.rolls
      add constraint rolls_natural_range
      check ("natural" is null or "natural" between 1 and 20);
  end if;
end
$do$;

comment on column public.rolls."natural" is
  'The kept natural d20 face for a single-d20 roll (advantage/disadvantage: the kept die). NULL for non-d20 rolls, multi-dice rolls, and every roll saved before wave 2. Written by the app (saveRoll); read by the achievements roll trigger.';

-- ===========================================================================
-- §2. combatants.is_boss
-- ===========================================================================

alter table public.combatants
  add column if not exists is_boss boolean not null default false;

comment on column public.combatants.is_boss is
  'DM-flagged boss (achievement design Decision 8, LOCKED: this checkbox is the only definition of a boss). Set from the combatant form; read by the app when it reports a combat outcome.';

-- ===========================================================================
-- §3. 'roll' events — trigger on rolls insert
-- ===========================================================================
-- rolls is a direct browser insert, so only a trigger sees every roll
-- (design, Event sources). Attribution: rolls.roller is the player
-- key; the character is found at the campaign's table (party) by that
-- key. A roll whose key matches no owned, non-companion character at
-- the table records nothing (fail closed — e.g. the default "Someone"
-- roller, or a DM rolling for an NPC).

create or replace function public.trg_achievement_roll()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
  v_char record;
begin
  if new."natural" is null then
    return new;
  end if;
  select party_id into v_party
    from public.campaigns where id = new.campaign_id;
  if v_party is null then
    return new;
  end if;
  select id, user_id into v_char
    from public.characters
   where party_id = v_party
     and player = new.roller
     and user_id is not null
     and left(coalesce(player, ''), 4) <> 'npc_'
   limit 1;
  if not found then
    return new;
  end if;
  -- Same chain backstop ordering as the spell-cast trigger (the
  -- recorder itself inserts NULL parent FKs; ids travel in payload).
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    v_char.user_id, 'roll',
    new.campaign_id, v_party, v_char.id,
    jsonb_build_object(
      'die', 20,
      'natural', new."natural",
      'label', new.label),
    'roll:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_roll on public.rolls;
create trigger achievements_roll
  after insert on public.rolls
  for each row execute function public.trg_achievement_roll();

-- ===========================================================================
-- §4. 'heal' events — trigger on character_changes insert (kind 'hp')
-- ===========================================================================
-- apply_character_change is the only writer of kind 'hp' rows, and
-- its meta carries hp_from / hp_to from the locked character row, so
-- "target was down" is provable from the row itself (design: heal
-- earns only when the target was at 0 HP before the heal). Excluded:
--   * source 'battle' — the battle tracker's end-of-battle write-back
--     syncs tracker HP onto sheets; it is not a heal act (J1).
--   * undone rows — undo_character_change never inserts a row (it
--     marks the original undone), so this is belt-and-braces only.
--   * rows with no acting account (auth.uid() null — background /
--     service writes): an unattributable heal records nothing.
-- Every other HP increase emits, with target_was_down computed; the
-- evaluator's flag check decides the badge.

create or replace function public.trg_achievement_heal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_from integer;
  v_to integer;
  v_actor uuid;
  v_target record;
begin
  if new.kind <> 'hp' then
    return new;
  end if;
  if coalesce(new.undone, false) then
    return new;
  end if;
  if coalesce(new.source, '') = 'battle' then
    return new;
  end if;
  v_from := public.achievement_safe_int(new.meta, 'hp_from');
  v_to := public.achievement_safe_int(new.meta, 'hp_to');
  if v_from is null or v_to is null or v_to <= v_from then
    return new;
  end if;
  v_actor := auth.uid();
  if v_actor is null then
    return new;
  end if;
  select user_id, player into v_target
    from public.characters where id = new.character_id;
  if not found or v_target.user_id is null then
    return new;
  end if;
  if left(coalesce(v_target.player, ''), 4) = 'npc_' then
    return new;
  end if;
  perform public.achievement_pre_lock_campaign_chain(new.campaign_id);
  perform public.record_achievement_event(
    v_actor, 'heal',
    new.campaign_id, null, new.character_id,
    jsonb_build_object(
      'target_character_id', new.character_id,
      'target_was_down', (v_from = 0),
      'hp_before', v_from,
      'hp_after', v_to),
    'heal:' || new.id::text);
  return new;
end;
$function$;

drop trigger if exists achievements_heal on public.character_changes;
create trigger achievements_heal
  after insert on public.character_changes
  for each row execute function public.trg_achievement_heal();

-- ===========================================================================
-- §5. 'death_save' events — trigger on characters death-save updates
-- ===========================================================================
-- Death saves are direct browser UPDATEs of characters
-- (death_save_successes / death_save_failures), so — exactly like
-- level/gold in wave 1 — one UPDATE trigger sees every writer (the
-- DM's dots, the character editor). LOCKED rule (design table):
-- stabilized = 3 successes after at least 1 failure. The trigger
-- fires on the transition INTO that state (either the third success
-- landing while a failure exists, or the first failure landing after
-- three successes — in play the first is the real path; the second
-- cannot occur once stable, but the transition test covers both
-- without double-firing).

create or replace function public.trg_achievement_death_save()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.user_id is null then
    return new;
  end if;
  if left(coalesce(new.player, ''), 4) = 'npc_' then
    return new;
  end if;
  if coalesce(new.dismissed, false) then
    return new;
  end if;
  if coalesce(new.death_save_successes, 0) >= 3
     and coalesce(new.death_save_failures, 0) >= 1
     and not (coalesce(old.death_save_successes, 0) >= 3
              and coalesce(old.death_save_failures, 0) >= 1) then
    perform public.record_achievement_event(
      new.user_id, 'death_save',
      new.campaign_id, new.party_id, new.id,
      jsonb_build_object(
        'successes', coalesce(new.death_save_successes, 0),
        'failures', coalesce(new.death_save_failures, 0),
        'stabilized', true),
      'death-save:' || new.id::text
        || ':' || coalesce(new.death_save_successes, 0)::text
        || ':' || coalesce(new.death_save_failures, 0)::text
        || ':' || txid_current()::text);
  end if;
  return new;
end;
$function$;

drop trigger if exists achievements_death_save on public.characters;
create trigger achievements_death_save
  after update of death_save_successes, death_save_failures
    on public.characters
  for each row execute function public.trg_achievement_death_save();

-- ===========================================================================
-- §6. record_combat_outcome — the one genuinely new call site
-- ===========================================================================
-- Called by the app (DM only) when a battle ends, BEFORE the
-- combatants are cleared. The app reports the facts only it can know
-- (anyone_dropped across the whole battle, boss_defeated including
-- removed bosses, who is still standing); the RPC re-checks DM
-- authority, resolves the reported character ids against the
-- campaign's table (real, owned, non-companion, seated characters
-- only — anything else is dropped from the lists), applies the
-- anti-farm gates, and records one combat_ended event per SURVIVING
-- player character (J2), each payload carrying the three precomputed
-- flags the seeded definitions read:
--   boss_defeated      — as reported, overridden false if a flagged
--                        boss is still standing in the table (J4)
--   flawless           — nobody dropped AND >= 1 enemy combatant
--                        AND >= 2 participant player characters
--                        (design anti-farm rule, LOCKED shape)
--   last_one_standing  — this recipient is the ONLY survivor AND
--                        >= 2 participants (J3)
-- Idempotency: the app passes a battle key (the battle's earliest
-- combatant created_at); the per-user event key is
-- 'combat:<campaign>:<battle key>:<user>', so a retried or
-- double-tapped clear records nothing twice (design: one combat =
-- at most one combat_ended event set).

create or replace function public.record_combat_outcome(
  p_campaign_id uuid,
  p_battle_key text,
  p_anyone_dropped boolean,
  p_boss_defeated boolean,
  p_survivor_character_ids uuid[],
  p_participant_character_ids uuid[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_party uuid;
  v_participants uuid[];
  v_participant_users uuid[];
  v_survivors uuid[];
  v_survivor_users uuid[];
  v_enemy_count integer;
  v_boss_defeated boolean;
  v_flawless boolean;
  v_events integer := 0;
  v_awards jsonb := '[]'::jsonb;
  v_rec record;
  v_result jsonb;
begin
  if auth.uid() is null then
    raise exception 'record_combat_outcome requires a signed-in caller.';
  end if;
  if not (public.is_campaign_dm(p_campaign_id) or public.is_admin()) then
    raise exception 'record_combat_outcome: caller is not the campaign DM.';
  end if;
  if p_battle_key is null or btrim(p_battle_key) = '' then
    raise exception 'record_combat_outcome requires a battle key.';
  end if;
  select party_id into v_party
    from public.campaigns where id = p_campaign_id;
  if not found or v_party is null then
    raise exception 'record_combat_outcome: campaign % not found.', p_campaign_id;
  end if;

  -- Resolve the reported ids against the table: only real player
  -- characters seated at this campaign's party count. Companions
  -- (npc_* slots), dismissed and pending characters never earn.
  select coalesce(array_agg(id order by user_id), '{}'::uuid[]),
         coalesce(array_agg(user_id order by user_id), '{}'::uuid[])
    into v_participants, v_participant_users
    from public.characters
   where party_id = v_party
     and id = any (coalesce(p_participant_character_ids, '{}'::uuid[]))
     and user_id is not null
     and left(coalesce(player, ''), 4) <> 'npc_'
     and coalesce(dismissed, false) = false
     and coalesce(join_mode, '') <> 'pending';

  select coalesce(array_agg(id order by user_id), '{}'::uuid[]),
         coalesce(array_agg(user_id order by user_id), '{}'::uuid[])
    into v_survivors, v_survivor_users
    from public.characters
   where party_id = v_party
     and id = any (coalesce(p_survivor_character_ids, '{}'::uuid[]))
     and id = any (v_participants)
     and user_id is not null
     and left(coalesce(player, ''), 4) <> 'npc_'
     and coalesce(dismissed, false) = false
     and coalesce(join_mode, '') <> 'pending';

  if coalesce(array_length(v_participants, 1), 0) = 0 then
    return jsonb_build_object(
      'recorded', 0, 'awards', '[]'::jsonb,
      'note', 'no eligible participant player characters');
  end if;

  -- Server-side re-checks against the still-present combatants.
  select count(*) into v_enemy_count
    from public.combatants
   where campaign_id = p_campaign_id and side = 'enemy';

  v_boss_defeated := coalesce(p_boss_defeated, false);
  if v_boss_defeated and exists (
    select 1 from public.combatants
     where campaign_id = p_campaign_id
       and is_boss and hp > 0) then
    v_boss_defeated := false;
  end if;

  v_flawless := not coalesce(p_anyone_dropped, true)
    and v_enemy_count >= 1
    and coalesce(array_length(v_participants, 1), 0) >= 2;

  -- Multi-recipient emitter: emitter lock + full recipient list in
  -- ascending order before the first event (wave 1 lock protocol).
  perform public.achievement_acquire_emitter_lock();
  perform public.achievement_lock_recipients(v_survivor_users);

  for v_rec in
    select c.id as character_id, c.user_id
      from public.characters c
     where c.id = any (v_survivors)
     order by c.user_id
  loop
    v_result := public.record_achievement_event(
      v_rec.user_id, 'combat_ended',
      p_campaign_id, v_party, v_rec.character_id,
      jsonb_build_object(
        'anyone_dropped', coalesce(p_anyone_dropped, true),
        'boss_defeated', v_boss_defeated,
        'flawless', v_flawless,
        'last_one_standing',
          (coalesce(array_length(v_survivors, 1), 0) = 1
           and coalesce(array_length(v_participants, 1), 0) >= 2),
        'survivors', to_jsonb(v_survivor_users),
        'participants', coalesce(array_length(v_participants, 1), 0),
        'enemy_count', v_enemy_count),
      'combat:' || p_campaign_id::text
        || ':' || p_battle_key
        || ':' || v_rec.user_id::text);
    if coalesce((v_result ->> 'inserted')::boolean, false) then
      v_events := v_events + 1;
      v_awards := v_awards || coalesce(v_result -> 'awards', '[]'::jsonb);
    end if;
  end loop;

  return jsonb_build_object(
    'recorded', v_events,
    'participants', coalesce(array_length(v_participants, 1), 0),
    'survivors', coalesce(array_length(v_survivors, 1), 0),
    'boss_defeated', v_boss_defeated,
    'flawless', v_flawless,
    'awards', v_awards);
end;
$function$;

revoke execute on function public.record_combat_outcome(
  uuid, text, boolean, boolean, uuid[], uuid[])
  from public, anon;
grant execute on function public.record_combat_outcome(
  uuid, text, boolean, boolean, uuid[], uuid[])
  to authenticated;

-- ===========================================================================
-- §7. Activation + post-checks
-- ===========================================================================
-- lifesaver is deliberately NOT in this list (Nathan's 2026-12-10 J1
-- ruling — see the header amendment). It stays inactive until a
-- healing/revival attribution system exists.

update public.achievement_definitions
   set active = true
 where key in ('natural_20', 'natural_1', 'boss_slayer',
               'flawless_victory', 'back_from_the_brink',
               'last_one_standing');

do $do$
declare
  v_total integer;
  v_active integer;
begin
  perform public.validate_achievement_definitions();
  select count(*), count(*) filter (where active)
    into v_total, v_active
    from public.achievement_definitions;
  if v_total <> 22 then
    raise exception 'achievement_definitions has % rows, expected 22.', v_total;
  end if;
  if v_active <> 20 then
    raise exception 'achievement_definitions has % active rows, expected 20 (14 wave 1 + 6 wave 2; lifesaver held inactive per Nathan''s 2026-12-10 J1 ruling; a_story_worth_playing stays deferred).', v_active;
  end if;
  if exists (
    select 1 from public.achievement_definitions
     where key = 'lifesaver' and active is true) then
    raise exception 'lifesaver must stay inactive (held by Nathan''s 2026-12-10 J1 ruling until healing/revival attribution tracking exists).';
  end if;
  if exists (
    select 1 from public.achievement_definitions
     where key = 'a_story_worth_playing' and active is true) then
    raise exception 'a_story_worth_playing must stay inactive (deferred).';
  end if;
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'rolls'
       and column_name = 'natural') then
    raise exception 'rolls.natural is missing.';
  end if;
  if not exists (
    select 1 from information_schema.columns
     where table_schema = 'public' and table_name = 'combatants'
       and column_name = 'is_boss') then
    raise exception 'combatants.is_boss is missing.';
  end if;
  -- The snapshots lesson (2026-12-10): every achievement table must
  -- keep RLS enabled; this chunk adds no tables, but assert the two
  -- tables it extends still have it on.
  if not (select relrowsecurity from pg_class
           where oid = 'public.rolls'::regclass) then
    raise exception 'rolls must have RLS enabled.';
  end if;
  if not (select relrowsecurity from pg_class
           where oid = 'public.combatants'::regclass) then
    raise exception 'combatants must have RLS enabled.';
  end if;
end
$do$;

commit;
