layer`, `flawless_victory`, `last_one_standing` | No | No boss flag and no per-combat drop record exist historically. Start from launch day. |

Backfill rule: **never award on a guess.** If the source row does
not prove the moment happened, no event is written. A player who
actually did it before launch and gets no badge is annoying; a
player who gets a badge they did not earn breaks trust in every
badge. The backfill report lists per-achievement counts so Nathan
can see exactly what was and was not recovered.

## Keeping the old 7 working

`check_achievements()` stays as the entry point the app already
calls (fire-and-forget after profile loads and campaign events).
Inside, it becomes a thin shim:

1. Run the state-derived rules that need no event (the existing 7
   are all state-derived: counts of campaigns / friends /
   completions). These stay exactly as they are — same anti-farm
   rules (campaign awards need ≥ 2 members; hosted is exempt;
   tiers 1 then every 5 to 100).
2. Call the generic evaluator for the caller's most recent
   unprocessed events (or simply: the evaluator runs on event
   insert, and `recheck_achievements` re-evaluates recent events
   in case an insert-time evaluation was missed). `recheck` is
   event replay only — strictly event-only: even Treasure Hunter
   reads the balance from the event payload (`gold_to`), never the
   live balance (third hold review, 2026-12-06) — and it is NOT a
   recovery path for events that were never recorded, and there is
   no reconcile to fall back on (deleted by the second hold review,
   2026-12-06; see Review fixes §5). A missing event stays missing
   unless authoritative evidence reconstructs it.

Either way, the app does not change its call, the scorecard does
not change its read (`user_achievements` via `get_profile_scorecard`),
and earned-only display is untouched. The 7 existing badges keep
their exact current behaviour; their definitions can move into
`achievement_definitions` as `state_check` rows in a later pass,
but that migration is optional — do not churn working code to
prove a point.

## Anti-farm / trust rules (carried over + new)

- Campaign-based awards keep the ≥ 2 member rule; a solo table
  cannot farm completions, stories, or tables.
- `five_star_story`: the rater must not be the author (already
  enforced by `can_rate_story`) and must have played the story.
- `a_story_worth_playing`: DEFERRED (seventh hold review, 2026-12-06) — the starter-must-not-be-author rule is moot until the badge returns with a start-flow binding.
- `welcoming_table`: the joiner must not be the inviter, and the
  join must be a real join (membership row created).
- `natural_20` / `natural_1`: only rolls saved through the dice
  roller / 3D dice count. A hand-typed roll row inserted directly
  is still a `rolls` row — the trigger cannot tell them apart
  today; if farming becomes a problem, add a `source` column to
  `rolls` (`roller` vs `manual`) and only count `roller` rows.
  Flagged, not built in v1.
- One combat = at most one `combat_ended` event set, enforced by
  the idempotency key. Replaying the same battle (clear, re-add,
  clear again) creates a new battle only if the app starts a new
  battle; a DM clearing the same battle twice does not double-award.
- `flawless_victory` requires at least one enemy combatant and at
  least 2 player characters in the battle — a solo "fight" against
  nothing is not a victory.
- Events are server-written only. The browser can request
  `record_combat_outcome`, but the RPC re-checks DM authority and
  that the combatants actually exist in that campaign.

## Adding a new achievement later (the test)

1. Make the badge art, drop it in `assets/achievements/`.
2. Add one line to `ACHIEVEMENT_DEFS` in `app.js` (display only).
3. `insert into achievement_definitions (...) values (...)` —
   pick a `rule_type`, an `event_type`, a threshold. No code.
4. If the moment has no event yet, add the emission at the one
   place that already performs the action (one RPC or one trigger).
   That is the only code change, and it is the same change any
   logging feature would need.
5. Backfill if the history supports it; if not, it earns from
   launch day and the design says so in the row's `how` text.

If step 3 ever needs a new `rule_type`, that is a deliberate
extension of the evaluator — one new generic rule, usable by every
future badge, not a per-badge branch.

## Decisions — all 10 locked (Nathan, 2026-12-06; Decision 10 decided in the fourth hold review, 2026-12-06)

### Decision 1 — Treasure Hunter threshold
**LOCKED (Nathan, 2026-12-06): current gold on hand, tiered every 500 GP (500, 1000, 1500, …).**
Not lifetime earned, not a single gain. The badge is about what the
player has saved up and is holding: the richest character's current
gold balance. Tiers are every multiple of 500 GP, capped at 10,000 GP
(20 tiers) in the evaluator so the tier list stays bounded. Awards are
permanent once earned — spending the gold afterwards does not remove
the badge. The evaluator reads the balance from the gold event's
payload (`gold_to`), never a fresh read of live balances — so
recheck is strictly event-only (third hold review, 2026-12-06).
Backfill is honest from live balances: any player whose
richest character holds 500+ GP today earns the matching tiers.

### Decision 2 — Questing tiers
`questing` is the only tiered badge in the 22. Options: tiers at
1, 5, 10, 15, 20… (matching the existing tiered keys), or 1, 10,
25, 50, 100. **LOCKED (Nathan, 2026-12-06):** match the existing pattern (1, then
every 5 to 100) so the tier label code already in the app works
unchanged.

### Decision 3 — Table Regular threshold
"Complete multiple stories with the same party." How many is
"multiple"? Options: 2 stories, 3 stories. **LOCKED (Nathan, 2026-12-06): 3 stories.** The third completed
story at the same table earns it; a tier at 5 could follow later.

### Decision 4 — The Story Continues, exact trigger
"Finish a story, then start the next story at the same table with
the same party." Does the next story have to start *after* the
previous one completed (yes, by definition), and does the party
have to be identical, or just the same table with at least the
same players? **LOCKED (Nathan, 2026-12-06): same table + at least 2 of the same
players** (parties change; the table is the continuity). Strict
identity would almost never fire.

### Decision 5 — Natural 20 / Natural 1: what is a "roll"?
The `rolls` table stores `result` — is that the natural die, or
the total with modifier? The dice roller saves both in `detail`
text today, which is not queryable. Options: (a) add a
`natural` integer column to `rolls` and have the app save it
(small app + migration change, backfill only for rolls whose
`detail` parses cleanly); (b) count only 3D-dice rolls, which
already log the die faces. **LOCKED (Nathan, 2026-12-06): (a) — add the `rolls.natural` column,**
and the trigger reads it. Without this, nat 20 / nat 1 cannot be
tracked honestly at all.

### Decision 6 — Does a story rating count as a "review"?
**LOCKED (Nathan, 2026-12-06, clarified): either counts.**
A story is the template — the written adventure in Story Creator /
on the Mission Board. A campaign is the played instance of that
story on a table. So they are not the same thing, but a rating is
a rating: `first_review` ("Rate a campaign you played") is earned
by either a campaign rating or a story rating. Story authors need
the feedback loop. The `how` text should say a rating of a story
or a campaign counts.

### Decision 7 — Back from the Brink: what counts as surviving?
Options: (a) reach 3 death-save successes after having at least
1 failure; (b) stabilize from 0 HP by any means (including being
healed — but that overlaps Lifesaver for the healer, not the
patient, so no double-count problem); (c) succeed on a death save
while at 2 failures (the closest call). **LOCKED (Nathan, 2026-12-06): (a) — 3 successes with at least 1
failure on the way.** It is checkable from the death-save counts
the app already keeps.

### Decision 8 — Boss definition
Is a boss a DM-flagged combatant (`is_boss`, Decision: add the
column and a toggle in the combatant form), or is it "any
combatant the DM names as the boss in the encounter"? 
**LOCKED (Nathan, 2026-12-06): the flag.** One checkbox on the
combatant form, explicit, and the only definition that cannot be
gamed by renaming a goblin "Boss".

### Decision 9 — Launch scope: all 22 at once, or in waves?
Options: (a) all 22 in one build (bigger review, one launch);
(b) wave 1 = the 14 that need no new app data (character, level,
spell, quest, story, review, rating, tables, invites, gold) and
wave 2 = the 7 that need the `rolls.natural` column, the boss flag,
and the combat-outcome call (natural 20, natural 1, boss slayer,
flawless victory, lifesaver, back from the brink, last one
standing). **LOCKED (Nathan, 2026-12-06): waves, whichever is easiest — (b).**
Wave 1 proves the event log + evaluator on real data before the
combat plumbing lands.

### Decision 10 — Creation at level 5+: does it qualify for Seasoned Adventurer?
The third hold review (2026-12-06) flagged it as an open question:
a character created at level 5+ emitted a gold event but no
starting-level event, so no Seasoned Adventurer until a later
level change. **DECIDED (fourth hold review, 2026-12-06): YES, it
qualifies.** A starting level is a level reached. The creation
trigger emits a `level_changed` event (`level-start:<id>`,
`level_from` null) when level ≥ 5, and the threshold evaluator
awards tier 5 (and 10/15/20 for a higher starting level) at
creation. See Fourth hold review fixes §5.

## Build order (after approval)

1. Migration chunk 1: `achievement_events`, `achievement_definitions`
   (22 rows), `campaign_completion_snapshots`,
   `campaigns.first_started_at`, `achievement_tracker_launch`,
   `record_achievement_event` /
   `evaluate_achievements` / `recheck_achievements` /
   `validate_achievement_definitions` /
   `validate_achievement_definition_row`, RLS + grants. (No
   `reconcile_achievements` — deleted by the second hold review,
   2026-12-06.)
   **Clone-test first on a clone freshly re-copied from production**
   (the existing clone is pre-Phase-B and cannot prove Phase B
   behaviour). Migrations go to Nathan + a reviewer before anything
   runs on production.
   **Wave 1 draft note (2026-12-06; RPC count corrected by the
   tenth hold review, 2026-12-07):** emission is trigger-based (see
   `migrations/achievement-tracker-wave1-chunk1.sql` §5), so exactly
   SEVEN existing RPC bodies are rewritten in chunk 1:
   `respond_campaign_invite` (§5b, fourth hold review, 2026-12-06),
   which is replaced verbatim from `profile-friends.sql` plus the
   `membership_created` flag and the upfront sorted advisory locks;
   `create_party_campaign` + `set_party_active_campaign`
   (§5c/§5d, seventh hold review, 2026-12-06), replaced verbatim
   from `table-model-phase-b.sql` plus the story-switch pre-lock;
   `set_campaign_complete` (§5e, tenth hold review, 2026-12-07),
   replaced verbatim from `phase4-parties.sql` plus the
   party-first lock; and `spend_spell_slot` +
   `log_cantrip_cast` + `log_ritual_cast` (§5f, tenth hold
   review, 2026-12-07), replaced verbatim from
   `table-model-phase-b.sql` plus the campaign lock before the
   character lock. No other RPC body is rewritten. Only the app
   changes are display wording + the `recheck_achievements` call
   (see `achievement-tracker-wave1-app-diff.md`).
   `check_achievements` is left untouched.
2. Emission points: add event writes inside the existing RPCs
   (spell, quest, character, story, invite) + triggers on `rolls`,
   `story_ratings`, `campaign_ratings`. Small, reviewable diffs.
3. Backfill script (read-only dry run first, counts per
   achievement, then the real run) + report.
4. Migration chunk 2 (wave 2, if approved): `rolls.natural`,
   `combatants.is_boss`, `record_combat_outcome`, app combat flag
   + call site, app saves `natural` on rolls.
5. App: nothing except the `natural` save, the combat-outcome
   call, the boss checkbox, and (optionally) an "Achievement
   earned!" toast from the evaluator's return value. The badge
   grid, popup, and scorecard read are unchanged.

## Open risks / notes

- `rolls` history: **verified in code** — `saveRoll` stores
  `result = natural + modifier` (e.g. kept d20 + mod) and the raw
  faces only inside the free-text `detail` string (`[rolls 20, 4,
  kept 20]`). So `result` is *not* the natural die, and nat 20/1
  backfill from history would need fragile text parsing of
  `detail`. The `rolls.natural` column (Decision 5) is required;
  do not promise historical nat 20/1 awards.
- `character_changes` history only goes back to when the log
  table was created (Step 3, late November); spell/gold backfill
  is bounded by that.
- The evaluator runs on event insert (inside the same transaction
  as the action, so an event and its award are atomic). If the
  evaluator ever gets slow, move it to a deferred call — but at
  one event at a time with indexed counts, it will not be slow at
  this scale. Do not pre-optimise it.
- `user_achievements` primary key `(user_id, key, tier)` already
  makes awards idempotent; the evaluator's `on conflict do
  nothing` is the second layer, and the event idempotency key is
  the third. Three layers is deliberate: a double-award bug would
  be visible on profiles.
