l,               -- assets/achievements/<image>.webp
  how text not null,                 -- popup text, matches app def
  rule_type text not null,           -- see rule types below
  event_type text,                   -- which event this rule listens to
  threshold integer,                 -- count / level / gold, per rule
  tier_steps integer[] ,             -- e.g. {1,5,10,...100} or {5,10,15,20}
  active boolean not null default true,
  created_at timestamptz not null default now()
);
```

Rule types — a fixed, small set. Every current and foreseeable badge
fits one of these; a badge that fits none is a design smell, not a
reason to add a one-off branch:

| `rule_type` | Meaning | Example |
|---|---|---|
| `first_event` | First time this event happens for this user | `first_character`, `first_spell`, `natural_20`, `natural_1`, `published_storyteller`, `first_review` |
| `count_events` | Nth event of this type (tiered) | `questing` (quests done), `new_tables_new_friends` is `count_distinct` instead |
| `count_distinct` | N distinct values of a payload field | `new_tables_new_friends` (distinct `party_id`), `character_for_every_occasion` (distinct `class`) |
| `threshold` | A payload value reaches a number | `seasoned_adventurer` (`level >= 5`, tiers 5/10/15/20), `treasure_hunter` (current gold on hand, tiers every 500 GP — LOCKED) |
| `event_flag` | An event arrives with a flag true | `boss_slayer` (`boss_defeated`), `flawless_victory` (`anyone_dropped = false`), `last_one_standing` (`survivors = [me]`), `lifesaver` (`target_was_down`), `back_from_the_brink` (`stabilized`) |
| `state_check` | A state condition, evaluated on a trigger event | `both_sides_of_the_screen` (on `campaign_completed`: have I completed one as player AND one as DM?), `the_story_continues`, `table_regular`, `five_star_story`, `welcoming_table` (plus `a_story_worth_playing`, DEFERRED — seventh hold review, 2026-12-06) |

The evaluator is one generic function, `evaluate_achievements(p_event_id)`:

1. Load the event.
2. Load all `active` definitions whose `event_type` matches it
   (plus `state_check` definitions triggered by that event type).
3. For each, run the matching rule-type query — a count, a distinct
   count, a threshold compare, a flag check — against the event log
   (and, for `state_check`, against the existing tables: campaigns,
   parties, stories, ratings).
4. Insert any newly earned `(user_id, key, tier)` into
   `user_achievements` with `on conflict do nothing`, and return the
   newly earned rows (so the app can toast "Achievement earned!"
   — display only, the badge grid already shows earned badges).

No `if key = 'boss_slayer'` anywhere in the evaluator. The `key`
only appears in the definitions table and in the app's display list.

### 3. Event sources — emit at the point the thing already happens

Events are emitted **server-side, inside the RPC / trigger that
already performs the action** — never by trusting the browser to
report its own achievement. Where the action is a direct table
write today, a trigger emits the event.

| Event | Source (existing code) | Notes |
|---|---|---|
| `character_created` | `create_character_at_table` RPC (Phase B) + vault insert trigger on `characters` | Vault creation counts too; a character is a character. Companion rows (`player` like `npc_*` / no owner) do not emit — companions are not a player's character. |
| `level_changed` | `apply_character_change` RPC, kind `level` | Payload: new level. Fires `seasoned_adventurer` thresholds. |
| `spell_cast` | `spend_spell_slot`, `log_cantrip_cast`, `log_ritual_cast` RPCs | One event per cast; `first_spell` is first of any kind. |
| `roll` | Trigger on `rolls` insert | `rolls` is a direct browser insert today, so only a trigger can see it reliably. Payload needs the natural d20 value: the app must store it (see Decision 5 — the current `result` column may be total-with-modifier). |
| `quest_done` | `set_quest_status` RPC | Only on transition to `Done` (not on every status write, not on reopen). |
| `campaign_completed` | The existing auto-complete path (quest Done → all Done → `completed_at`) | One event per user in the campaign, with `role` (`player` / `dm` / `owner`) in payload — feeds `both_sides_of_the_screen`, `table_regular`, `the_story_continues`. |
| `story_published` | `share_story` RPC | `stories.shared` flips to true. |
| `story_started` | Party activation trigger (start RPCs `create_party_campaign` / `set_party_active_campaign`, chunk-1 §5c/§5d) | Roster events feed `the_story_continues` (snapshot rosters, `author_id` NULL — sixth hold review, 2026-12-06). There is NO author event in wave 1 — `a_story_worth_playing` is DEFERRED (seventh hold review, 2026-12-06): a copy row cannot prove the initiator SELECTED that story, so no author event is emitted from either path, and the copy trigger is removed. The activation row is still recorded in `achievement_story_activations` (source story + campaign + initiating account `auth.uid()`, never the campaign owner) as an audit record for the day the badge returns with a start-flow binding. A copy alone never emits anything; an ambiguous pre-launch activation carries no author_id (fourth hold review, 2026-12-06). |
| `rating_received` | Trigger on `story_ratings` insert/update | Payload: rating value, story author. Only 5-star counts for `five_star_story`. |
| `review_submitted` | Trigger on `campaign_ratings` insert | `first_review`. (Story ratings are a separate table; a story rating is also a review — see Decision 6.) |
| `table_joined` | Join RPC / `party_members` insert trigger | Payload: party id, join method (`invite` / `code` / `board`). Feeds `new_tables_new_friends` and `welcoming_table` (inviter gets the event, not the joiner). |
| `invite_accepted` | `respond_campaign_invite` RPC (accept path) | The inviter is the earner for `welcoming_table`; store `inviter_user_id` in payload. Proof is `campaign_invites.membership_created` (the party_members INSERT's actual row count), never a timestamp comparison (fourth hold review, 2026-12-06). |
| `gold_gained` / `item_gained` | `apply_character_change` RPC, kinds `gold` / `item` | Payload: amount / item rarity if known. Feeds `treasure_hunter` (see Decision 1 — current gold on hand, tiered every 500 GP, LOCKED). |
| `heal` | `apply_character_change` RPC, kind `hp`, positive delta | Only earns when the target was at 0 HP before the heal (payload `target_was_down`). A heal on a healthy ally is not a lifesave. |
| `death_save` | `apply_character_change` / death-save setter | Payload: successes/failures after the change, `stabilized` flag. |
| `combat_ended` | **New** RPC `record_combat_outcome`, called by the app when a battle is cleared/ended | The app already knows the combatants and who dropped; the RPC records one event per surviving player character with `anyone_dropped`, `survivors`, `boss_defeated`. This is the one genuinely new call site. DM-only (or acting DM), one event per combat per campaign — idempotency key `combat:<campaign_id>:<battle_state round/ended_at>` so double-taps and retries cannot farm it. |

**What is deliberately NOT an event:** anything the browser could
fake for free (a button that says "I did it"), and anything with no
server-side record (a roll that was never saved, a combat the app
never ended). If it is not in the log, it did not happen.

## Combat achievements need two small facts the app does not store today

`boss_slayer`, `flawless_victory`, and `last_one_standing` all hang
off the `combat_ended` event, and that event needs to know:

1. **Was there a boss?** `combatants` has no boss flag today.
   Proposal: add `combatants.is_boss boolean default false`, set by
   the DM when adding a combatant (or by the encounter import when
   an encounter names a boss). `boss_defeated` is true when the
   combat ends with every `is_boss` combatant at 0 HP / removed.
   Alternative: infer "boss" from max HP or CR — rejected, it
   would misfire on every big brute.
2. **Did anyone drop?** The app tracks HP live but does not keep a
   per-combat "anyone hit 0 HP" flag. Proposal: the app keeps a
   per-battle flag (set whenever a player character's HP hits 0
   during the battle, cleared on battle start) and sends it in
   `record_combat_outcome`. If the flag is lost (page reload mid
   battle), the combat simply does not award `flawless_victory` —
   fail closed, no free badge. `last_one_standing` needs the
   survivor list at end: characters with HP > 0 when the battle
   ends; exactly one survivor who is the earner.

## Backfill: what history can (and cannot) give us

Backfill runs once, at migration time, by replaying existing tables
into `achievement_events` (with `created_at` = the original row's
time, so `earned_at` ordering stays honest), then running the
evaluator over them. Only events with a trustworthy source row are
backfilled.

| Achievement | Backfillable? | Source |
|---|---|---|
| `first_character`, `character_for_every_occasion` | Yes | `characters` rows (owner, class, created_at). Companions excluded. |
| `seasoned_adventurer` | Yes | Snapshot at backfill time from current `characters.level` (a character now at 7 was once at 5, so tier 5 is earned; tiers above current level are not). Live: a character CREATED at level 5+ emits a starting-level event and earns the tier at creation (fourth hold review, 2026-12-06 — creation at level 5+ DOES qualify). |
| `first_spell` | No — earns from launch day | The cast log (`character_changes` kind `slot` / `cantrip` / `ritual`) proves a cast happened but has no cast-time actor column: it cannot prove who owned the character or whether it was a companion at the time, and the backfill assigned it to the character's CURRENT `user_id` and current player slot. Omitted by the twelfth hold review (2026-12-07); `first_spell` now earns from launch only. Prod has 0 logged casts, so nobody's prod awards change. |
| `questing` | No — earns from launch day | `quests` has no completion time, so current membership cannot prove who was a member when a Done quest completed. Removed by the second hold review (2026-12-06). |
| `published_storyteller` | Yes | `stories` with `shared = true` (`shared_at`). |
| `five_star_story` | Yes | `story_ratings` rating 5, author via story owner. |
| `first_review` | Yes | `campaign_ratings` rows (and `story_ratings` — see Decision 6). |
| `a_story_worth_playing` | No — DEFERRED (seventh hold review, 2026-12-06): inactive in wave 1, no live award either | NOT backfilled at all (sixth hold review, 2026-12-06) and now not awarded live either (seventh hold review, 2026-12-06): no copy row can prove the initiator SELECTED the story, so there is no author event from either path. The `story_started` backfill section stays deleted. Verified on prod: the only non-null copy is Rick starting his own story, so this earns NOBODY from backfill in any case. |
| `new_tables_new_friends` | Yes | `party_members` / `campaign_players` distinct parties per user. |
| `welcoming_table` | Partial | `campaign_invites` with `status = 'accepted'` and an inviter, AND `membership_created` IS TRUE — the flag `respond_campaign_invite` sets from the party_members INSERT's actual row count (fourth hold review, 2026-12-06: a timestamp comparison is not proof of the insert). Invites answered before the flag existed (NULL) are omitted as unprovable. Only invites that went through the invite table (join-code joins have no inviter). PARTY ATTRIBUTION OMITTED (fourteenth hold review, 2026-12-07): the backfill candidate's party_id is NULL — the campaign's party at freeze time is not acceptance-time evidence (`campaign_invites` has no party column; `campaigns.party_id` was changed once by the Phase A backfill and no constraint forbids a privileged change). `welcoming_table` never reads party_id. |
| `both_sides_of_the_screen`, `table_regular` | No — earn from live events only | Both need completion-time facts (role, member count) and the surviving tables hold only CURRENT role / count. `campaign_members.role` is updated by DM handoff paths. Removed by the second hold review (2026-12-06). |
| `the_story_continues` | **No — earns from launch day** | Surviving data cannot prove start sequence or the roster at each start. The backfill writes no generic `story_started` events. An unmarked pre-launch campaign's first post-launch activation is ambiguous too: recorded with no predecessor and no author, so it cannot earn this badge (third hold review, 2026-12-06; author blanked by the fourth, 2026-12-06; `a_story_worth_playing` itself is deferred outright by the seventh, 2026-12-06). |
| `natural_20`, `natural_1` | Partial | `rolls` rows — **only if** the natural die value is recoverable (see Decision 5). Rolls saved as totals cannot be un-mixed from their modifier. |
| `treasure_hunter` | Yes, from live balances | Snapshot at backfill time (created_at = backfill run, payload `snapshot: true`), not a gain from zero dated to the last sheet edit. Current `characters.gold` per user (richest non-companion, non-dismissed character). No one reaches 500 on live data (max: Nathan 414, Angela 19, Rick 15), so backfill awards no Treasure Hunter. |
| `lifesaver`, `back_from_the_brink` | No | No historical record of "was at 0 HP then healed" or death-save sequences survives in a queryable form (`characters` holds current death-save counts, not the moment of stabilizing). These start earning from launch day. |
| `boss_s