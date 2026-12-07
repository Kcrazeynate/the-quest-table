ge
   earns from NO activation in wave 1.

## Sixth hold review fixes (Perplexity, 2026-12-06 ~12:24 PT)

The wave 1 draft was held a sixth time. All fixes below are in
`migrations/achievement-tracker-wave1-chunk1.sql`,
`migrations/achievement-backfill-wave1.sql`,
`achievement-tracker-wave1-app-diff.md`, and this doc; nothing
was run or deployed.

1. **Transaction-wide recipient lock order.** Per-emitter sorting
   was not enough: the end-and-switch transaction runs TWO
   emitters (completion, then activation) in one RPC
   (`create_party_campaign` / `set_party_active_campaign` with
   `p_old_action = 'end'`), and the second emitter's recipients
   are not known when the first locks. Fix: a single
   transaction-scoped emitter lock (`achievement:emitter`).
   Every multi-recipient emitter takes it FIRST, before its first
   per-user lock, via `achievement_lock_recipients()`, which
   takes the emitter lock and then the emitter's FULL recipient
   list, sorted, before recording anything. Two multi-recipient
   transactions serialize on it; single-recipient emitters never
   take it. The backfill runs each section in its OWN transaction
   and takes the emitter lock per section -- and still requires
   the operator to pause writers and drain in-flight transactions
   before Part 1; if pause/drain cannot be established, the
   backfill does not run concurrently with live play.
2. **A Story Worth Playing needs a server-recorded association.**
   The author award is now awarded ONLY from
   `achievement_story_activations`, one row per campaign written
   by the activation trigger: source story + campaign +
   INITIATING account (`auth.uid()` at activation time, never
   `campaigns.owner_id`, never the catalog `starter_id`). The
   source is resolved deterministically -- exactly one copy row
   may point at the campaign; zero means no board start, more
   than one means ambiguous and no author event fires, never an
   unordered LIMIT 1 pick. The backfill's `story_started`
   section is DELETED: no copy row can prove the initiating
   account, so the badge earns NOTHING in wave 1 — it is
   DEFERRED outright (seventh hold review, 2026-12-06: no author
   event is emitted from any activation, live or backfilled).
   `the_story_continues` stays separate and roster-based; roster
   events carry `author_id` NULL and can never earn the author
   badge. SUPERSEDED by the seventh hold review, 2026-12-06: the
   badge is DEFERRED outright — no author event is emitted from
   any activation, live or otherwise.
   `achievement_story_activations` is now an AUDIT row only; the
   association it records is kept for the day the badge returns
   with a start-flow binding.
3. **Dismissed-character gold is one event per update.** The
   stats trigger is a single gold decision: final-row eligibility
   (owned, not `npc_*`, not dismissed after the update) is
   computed once, and at most ONE `gold_gained` event fires -- the
   eligibility event when eligibility was restored (carrying the
   old balance as `gold_from` and the new balance as `gold_to`,
   so an increase in the same update is inside it), otherwise
   the gain event when gold increased while eligible. The
   npc-slot exit branch now applies the same final-row check as
   creation and increases: leaving an `npc_*` slot while still
   dismissed earns nothing.
4. **Backfill audit: sealed contents, one run id, per-run report.**
   The freeze seal now stores `candidates_hash` (a deterministic
   hash of the whole frozen candidate set) and `candidate_count`;
   Part 1 and Part 2 refuse to proceed when the candidate table
   no longer hashes to the sealed value. Part 1 is one RUN:
   `begin_backfill_run()` opens it (one `run_id`, status
   `running`), every section row carries that `run_id`, and
   `finish_backfill_run()` closes it (`complete` only when every
   section has a row, otherwise `failed`). Part 2 reports each
   section UNDER ITS RUN ID, and the rerun criterion (0 inserted,
   0 new awards) is judged per `run_id`. The operator report
   reads the freeze timestamp from the SEAL row (an empty freeze
   still reports when it froze); live skip diagnostics are
   labelled as live reads at report time and are never compared
   against frozen counts; the cumulative-totals query is deleted
   -- live awards are never derived by subtracting section totals
   from cumulative badge totals.
5. **Invite flag write boundary.** The migration post-check no
   longer settles for a column-name match: it asserts the exact
   writes (`membership_created = (v_party_inserted > 0)` on
   accept, `= false` on decline, `GET DIAGNOSTICS` after the
   party_members INSERT), that exactly two functions mention the
   flag at all (`respond_campaign_invite`, the invite trigger),
   that `send_campaign_invite` never sets it, and that no
   INSERT / UPDATE / DELETE policy exists on `campaign_invites`
   (a table grant is not the effective privilege under RLS -- the
   behavioural probe, a signed-in session actually attempting
   the write and being denied, is in the clone plan). A CHECK
   constraint backstops it in the database: `membership_created`
   may be TRUE only on an accepted invite, and must be NULL
   while the invite is pending, so a stale TRUE can never sit
   on a pending row and be carried into a later acceptance.
   The section 5b copy was re-diffed against the deployed
   `respond_campaign_invite` in `profile-friends.sql` on
   2026-12-06: the bodies match apart from the three CHANGE
   additions (flag, locks, diagnostics).
6. **Canonical author-award event identity.** The author event's
   key is ALWAYS `story-copy:<source>:<campaign>`, whether the
   author is on the roster or off it. The old on-roster
   roster-keyed event carrying `author_id` is gone: it let the
   copy path emit a second, copy-keyed event for the same author
   + campaign when the copy arrived after the activation.
   Exactly one `story_started` event per (campaign, author) ever
   carries `author_id`; whichever of (copy, activation) runs
   second dedupes on the key. SUPERSEDED by the seventh hold
   review, 2026-12-06: there is NO author event at all in wave 1
   — the `story-copy:` key is retired, the copy trigger is
   removed, and no event per (campaign, author) carries
   `author_id`.
7. **Clone plan: fresh sign-in vs token refresh, both fetches
   delayed, UI after the transition.** The stale-session tests
   now cover same-account fresh sign-in separately from token
   refresh, delay the scorecard response at BOTH the initial
   fetch and the optional refetch, and verify the UI after the
   auth transition: a stale refetch rejection must not clear the
   rendered scorecard, and a stale initial-load rejection must
   not drop the fresh load that follows under the new session.

Open judgment call (sixth hold review, 2026-12-06): pre-locking
the union (predecessor members + new roster + author) inside
`create_party_campaign` / `set_party_active_campaign` before
the end step is the cleaner long-term form of the
transaction-wide lock order -- it would establish the full
recipient order before the first live emitter in those RPCs
instead of relying on the emitter lock. It requires rewriting
both RPCs, so it is NOT done in this chunk; the emitter lock
is what makes their end-and-switch transaction safe for now.
Nathan / reviewer to decide whether the rewrite is wanted.
CLOSED by the seventh hold review, 2026-12-06: both RPCs ARE
rewritten in this chunk (§5c/§5d) with the pre-lock — the
"requires rewriting both RPCs" objection is exactly what
happened. The eighth hold review, 2026-12-06, then split that
pre-lock into two phases (source rows before the new row exists,
emitter lock + recipients after) and moved the INSERT in create
above the completion block; see "Eighth hold review fixes" item 1.

## The 22 unbuilt achievements

From `ACHIEVEMENT_DEFS` in `app.js` (the 7 already awarded are
`campaign_created`, `campaign_completed`, `campaign_dm`,
`campaign_hosted`, `friends`, `played_with_friend`,
`played_full_party_friends`):

| Key | Badge | What should earn it (proposed — see Decisions) |
|---|---|---|
| `first_character` | First Character | Create your first character |
| `seasoned_adventurer` | Seasoned Adventurer | A character reaches level 5 (tiers 10 / 15 / 20) |
| `published_storyteller` | Published Storyteller | Publish a story to the Mission Board |
| `both_sides_of_the_screen` | Both Sides of the Screen | Complete one campaign as a player and one as DM |
| `the_story_continues` | The Story Continues | Finish a story, then start the next story at the same table with the same party |
| `welcoming_table` | Welcoming Table | Someone you invited joins your table |
| `natural_20` | Natural 20 | Roll a natural 20 |
| `first_spell` | First Spell | Cast your first spell (slot, cantrip, or ritual) |
| `questing` | Questing | Complete quests (tiered: 1, then every 5 to 100 — LOCKED) |
| `boss_slayer` | Boss Slayer | Defeat a boss |
| `treasure_hunter` | Treasure Hunter | Hold 500+ GP on one character (tiered every 500 GP — LOCKED) |
| `lifesaver` | Lifesaver | Heal or revive a downed party member |
| `flawless_victory` | Flawless Victory | Win a combat without anyone dropping to 0 HP |
| `first_review` | First Review | Rate a campaign you played |
| `five_star_story` | Five-Star Story | Receive a five-star rating on a story you published |
| `a_story_worth_playing` | A Story Worth Playing | Other people start your published story | **DEFERRED — seventh hold review, 2026-12-06: inactive in wave 1, no author event emitted.** | **DEFERRED — seventh hold review, 2026-12-06: inactive in wave 1, no author event emitted.** |
| `new_tables_new_friends` | New Tables, New Friends | Play at five different tables |
| `table_regular` | Table Regular | Complete 3 stories at the same table (LOCKED) |
| `character_for_every_occasion` | Character for Every Occasion | Create characters from several different classes |
| `natural_1` | It Could Have Gone Better | Roll a natural 1 |
| `back_from_the_brink` | Back from the Brink | Survive death saving throws: 3 successes after at least 1 failure (LOCKED) |
| `last_one_standing` | Last One Standing | Be the only party member still conscious at the end of a fight |

## Design: three pieces

### 1. An event log — `achievement_events` (append-only)

One row per thing that *could* earn an achievement. The log is the
memory; the evaluator reads it. Nothing is ever updated or deleted
in it (corrections are new rows, e.g. an undone character change
emits a compensating event, it does not erase the original).

```sql
create table public.achievement_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  event_type text not null,          -- e.g. 'roll', 'spell_cast'
  campaign_id uuid references public.campaigns(id) on delete set null,
  party_id uuid references public.parties(id) on delete set null,
  character_id uuid references public.characters(id) on delete set null,
  payload jsonb not null default '{}'::jsonb,  -- event facts, see below
  idempotency_key text,              -- one event per real moment
  origin text not null default 'live'
    check (origin in ('live', 'backfill')),
                                        -- provenance, stored separately
                                        -- from the key (review fix 2026-12-06)
  created_at timestamptz not null default now(),
  unique (idempotency_key)           -- where not null
);
```

- `payload` carries the facts the rule needs, nothing more:
  `roll` → `{"die": 20, "natural": 20, "label": "Attack"}`;
  `spell_cast` → `{"spell": "Fireball", "kind": "slot"|"cantrip"|"ritual", "level": 3}`;
  `quest_done` → `{"quest_id": ..., "title": ...}`;
  `combat_ended` → `{"anyone_dropped": false, "survivors": ["Milo"], "boss_defeated": true}`;
  `heal` → `{"target_character_id": ..., "target_was_down": true, "hp_before": 0, "hp_after": 8}`;
  `gold_gained` → `{"amount": 40, "gold_to": 540, "gold_from": 500}` — the
  evaluator reads **current gold on hand** as recorded in the event
  (`gold_to`), not the gain — and never a fresh read of the live
  character balance, so recheck is strictly event-only (third hold
  review, 2026-12-06).
  `death_save` → `{"successes": 3, "failures": 1, "stabilized": true}`.
- RLS: no direct browser writes at all. Only `security definer`
  functions write it (same pattern as `character_changes`: the app
  reads, RPCs write). Reads: own rows only; the scorecard never
  needs to read the log, it reads `user_achievements` as today.
- Indexes: `(user_id, event_type, created_at)`,
  `(user_id, event_type, (payload->>'...'))` only where a rule
  needs it — keep the index list short and add per rule.
- Retention: no expiry in v1. At Quest Table scale (hundreds of
  events per active player per year) this is cheap; revisit if a
  player passes ~100k rows. Old events are still the audit trail
  for "how did I earn this?" so do not delete them to save space.

### 2. A rule registry — `achievement_definitions` (data, not code)

One row per achievement. Adding a badge = one `INSERT` here (+ art
+ one line in the app's `ACHIEVEMENT_DEFS`, which stays the display
list). No migration, no new function.

```sql
create table public.achievement_definitions (
  key text primary key,              -- matches app ACHIEVEMENT_DEFS key
  name text not null,
  image text not nul