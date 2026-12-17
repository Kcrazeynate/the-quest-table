# Whole-Site Sweep — 2026-12-17

**Ordered by Nathan 2026-12-16** ("run all the smoke checks you can on the whole
site after Phase 3 and the smaller fixes — holes, feature gaps including things
we haven't even promised or thought of, and connection/automation gaps").
**Report only — no site code, data, or settings were changed.**

How it ran: a standing test rig was built on the clone
(`~/workspace/dnd-hub/test-rig/`, seeded fixture + scripted browser walk), the
walk was run against it (ten runs over the day, calibrated — see §4), and three
independent code passes read the live v490 tree, one per lens. Full lens
reports: `findings-holes.md` (Lens 1), `findings-features.md` (Lens 2),
`findings-connections.md` (Lens 3). Defects are logged as fix-batch items
**125–133**.

## Headline counts

| Lens | Findings | Top of the pile |
| --- | --- | --- |
| 1 — Holes (defects) | 8 (+1 known-open, +1 minor risk note) | Update notice that Reload can never clear after a styles-only release |
| 2 — Feature gaps | 16 (4 broken promises, 12 never-thought-of) | Conditions & concentration tracking; one-tap rests; the campaign password that enforces nothing |
| 3 — Connection/automation gaps | 12 (+11 verified-connected paths) | Achievements never checked during play; every push sender lives outside the product |

## The merged top 10 (all lenses, by user impact)

1. **Conditions & concentration tracking doesn't exist** (Lens 2, B1, M) — the
   app's own DM-screen comment admits it: "There is no conditions field on
   characters." Poisoned/stunned/concentration are tracked in heads and
   chat scrollback; the AI DM can't honour them either. Table stakes on
   every comparable platform, and the dual-audience payoff is direct
   (a condition chip that explains itself in the player's own numbers).
2. **The update notice can never be satisfied after a styles-only release**
   (Lens 1 #1, S; fix-batch 125) — version.json says 490, the app.js stamp
   says 489, so every current user is told an update awaits and Reload
   cannot clear it. The test rig hit this on every run. It also trains
   users to dismiss a notice that is sometimes real.
3. **The campaign password enforces nothing** (Lens 2, A1, S–M) — the
   create form's own hint confesses it: "anyone who can sign in can join."
   A host who set a password believes the game is gated. It isn't.
4. **Achievements are never checked during play** (Lens 3 #2, S) —
   `noteAchievements()` is called from profile/admin paths only, never
   from quest completion, battle clear, log effects, level-ups, or AI DM
   turns. Badges land silently hours later, when someone opens a Profile.
5. **One-tap Short/Long Rest doesn't exist** (Lens 2, B2, M) — every
   counter a rest resets is already tracked; restoring them is manual
   field-editing, some of it DM-only, every session.
6. **Silent delete failures** (Lens 1 #2, S; fix-batch 126) — six delete
   handlers from the v485 sweep never check their result; a failed
   delete looks exactly like one that "didn't take," with no message.
7. **Every push sender — and the Campaign State publisher — lives
   outside the product** (Lens 3 #3, L) — subscriptions are registered
   by the site but sent by Node scripts on this one VM, on a clock,
   gated 09:00–21:30 PT. Notifications are a feature of this machine
   being awake, not of the site; at hundreds of tables that's the
   scale principle failing quietly.
8. **Quest completion is a dead end** (Lens 3 #7, M) — marking a quest
   Done pays nothing, logs nothing, checks no achievements, notifies
   nobody; and the Story Creator's quest fields (giver, goal, reward)
   are dropped at creation — quests are stored as title + description.
9. **Battle endings are inconsistent, and no human battle writes to
   the Log** (Lens 3 #6, M) — XP is offered only via Clear Battle (the
   delete-the-last-fighter path skips it; enemies removed mid-fight are
   priced at nothing), and the campaign's official record never learns
   a human-run fight happened.
10. **Human play is invisible to the AI DM** (Lens 3 #5, M; Lens 1 #5 /
    fix-batch 129) — regular AI turns never read the Campaign Log, and
    `npcs.met` has exactly one writer (the function): no human can mark
    an NPC met, so a human-run stretch reports "People met: nobody."

## Lens 1 — Holes (defects in shipped code) → fix-batch 125–133

1. Update notice unsatisfiable after styles-only releases (S) — #125.
2. Six delete handlers never check the delete result (S) — #126.
3. Pending AI DM roll request never expires, isn't campaign-tied, and
   is consumed before its fulfilment call lands (S–M) — #127.
4. Battle deletes ignore the retry helper's error return; a failed
   Clear Battle resurrects the battle at round 1, silently (S) — #128.
   Possibly the mechanism behind the parked fix-batch 55 report.
5. NPC met flag has no client surface at all (S–M) — #129.
6. State tools vanish when an AI DM campaign has no DB State version
   yet (S) — #130.
7. Ended campaigns still offer "Leave table" on Profile cards (S) —
   #131 (was already flagged in the v482 report as needing a ruling).
8. Latent: full-exit confirm's last-character count can disagree with
   the server's when a pending character is involved (S) — #132.
9. From the test-rig walk: in Player mode, DM forms stay visible but
   silently no-op (S–M) — #133.

Known-open, not new: fix-batch 97 Part B (music pause bookmark still
in-memory; diagnosed 2026-12-17, decision pending with Nathan).
CORRECTION (2026-12-17, after the sweep ran): Part B was approved and
SHIPPED as v491 on 2026-12-17 — item 97 is fully closed. The line above
was stale when written.
Minor risk note: `class-data.js` / `levelup-logic.js` are lazy-loaded
at `?v=1` under 30-day immutable caching — safe today, one forgotten
stamp bump away from a month of stale rules data.

Checked and clean (Lens 1): all DOM wiring resolves; the v486 confirm
placement math, the v489 CR filter, and the v490 card scoping all
verify; Phase 2/3 RPC backing is complete; Discord section handlers
all check their results; no modal traps found.

## Lens 2 — Feature gaps

Broken promises: **A1** campaign password enforces nothing (S–M);
**A2** the Settings "allow pictures" toggle is dead — `generate_image`
always answers "not available yet" (S to label honestly, L to build);
**A3** the landing's "and other tabletop roleplaying games" vs a
hard-coded 5e-only build (L to build, S to scope the copy); **A4** no
privacy policy, terms, account deletion, or data export — the
business plan itself flags the pages as required and never added
(S pages / M self-serve delete+export).

Never-thought-of, ranked by the lens: **B1** conditions &
concentration (M); **B2** one-tap rests (M); **B3** session scheduling
on the existing push system (M); **B4** a player-facing "Where we left
off" recap (S–M); **B5** safety tools / Session Zero — zero traces,
and the Mission Board invites strangers (S); **B6** whispers &
handouts (M); **B7** character export/print, D&D Beyond import later
(M); **B8** a player-side opt-out for DM-fired full-screen Moment
flashes + basic accessibility settings (S–M); **B9** party stash
(S–M, nice-to-have); **B10** private player journal (S, nice-to-have);
**B11** one search across the whole campaign (S–M, nice-to-have);
**B12** multiclassing (L, speculative — a known ceiling, not a build).

Checked and deliberately NOT flagged: the protected landing AI-DM
line (Nathan's ruling — Phases 1–3 have since launched, the line
stays as-is).

## Lens 3 — Connection / automation gaps

1. **Discord event path — CORRECTED on merge.** The lens reported the
   four event toggles as having no sender, from repo evidence alone.
   Production fact the lens could not see: Nathan created the four
   database webhooks himself at the v468 launch, verified via
   `pg_trigger`, and his live board-post test reached his channel.
   What survives of the finding: the sender path lives entirely in
   dashboard configuration — there is no `discord-notify` source in
   the repo and no code-level inventory of the webhooks, so a future
   host (or a dashboard cleanup) loses the events silently. Recorded
   as a portability note, not a live defect.
2. Achievements never checked on play paths (S) — merged top 10 #4.
3. Push senders + State publisher live outside the product (L) — #7.
4. Home reads the State *file*, the State tab reads the *database* —
   they can disagree by a publisher cycle (S).
5. Human play invisible to the AI DM (M) — #10.
6. Battle endings inconsistent; no Log entry for human battles (M) — #9.
7. Quest Done is a dead end; quest reward/giver fields dropped (M) — #8.
8. The AI DM's mood reaches `music_state` only if a privileged human
   device is in the room — the function never writes it; the pre-121
   pattern again (S–M).
9. AI DM play is invisible to push and Discord by construction — the
   `[AI chat]` exclusion covers narration, quest completions, and
   battle resolutions alike (M).
10. Quest ↔ map linking is a name-string match; rename either side
    and the gold ring silently vanishes (M).
11. Arriving somewhere never lifts fog — neither location writer
    touches `map_cells` (S). (Map overhaul Batch D covers travel
    reveal for routed movement; the plain arrival case is this gap.)
12. Discord's event vocabulary is only the original four toggles —
    no level-ups, achievements, quest or battle milestones even once
    the path works (S per event).

Verified connected (the lens checked, and the path exists): AI DM →
party locations / Log / sheets / quests / State; battle → music,
sheet write-back, terminal animations; the human Log → effects,
music Auto, DM screen (the best-connected writer in the app);
`character_changes` as the one event bus all four writers share.

## §4 — The test rig and the walk

The rig stands at `~/workspace/dnd-hub/test-rig/` (README there):
an idempotent seed on the clone (4 accounts, 4 tables, 5 campaigns in
a rich mid-game state), one command (`bash run_walk.sh`) that builds
the clone-config site, seeds, walks ~90 feature checks in four
browser sessions, runs post-walk database assertions, and reseeds.

Walk results, honestly: the walk was calibrated over **ten runs**.
The clone's latency varied enough that full-run scores ranged
24/90–59/90 on identical code (best full run 59/90 in 571.6s; best
refactored run 47/91 in 191.7s). Verified end-to-end at least once
across the runs, by UI or by the database assertions: sign-in (all
four accounts), campaign list + the ended-card no-Leave rule, item
124's card behaviour, party sheets, the log location write moving
the party ★ (DB-proven in three runs), fresh dice rolls recorded,
the item-102 friend rejoin restoring table membership (DB-proven in
four runs), music playback, map grid/markers/fog, the seeded battle,
the quest list, the role-flip override, and the AI Chat reply on the
clone key.

What the walk could NOT prove, and why — all environment, not site:
(a) starter framework generation — the clone key's generation model
call returns "Gemini returned an error" (proven by direct API calls;
the same key answers chat); (b) a full AI DM resolution — it depends
on the same generation path; (c) 3D dice — no WebGL in headless
Chromium, and the app's honest fallback line appears instead;
(d) the DM pending-approval click — approvals render only through
the player campaign view's party loader and resisted headless
navigation (the data assertion stands ready in `verify.sql`).
Production traffic guard: no session made production API calls in
any run (prod-host *image* URLs stored in clone data are ignored by
the guard and noted in the rig README).

The walk also produced one genuine site finding of its own — the
Player-mode inert forms, logged as fix-batch 133 — and corroborated
Lens 1 #1 live (the update notice fired on the rig for exactly the
stated reason).

## What this sweep did not cover

- iOS/home-screen behaviour (the clone cannot replicate Nathan's
  phone; his device checks remain the verdict there).
- The map review's 18 findings — owned by the approved map overhaul
  (batches A–J), not re-reported here.
- Server SQL bodies (RPC internals are not in the repo; Lens 3 flags
  the two places where that limits certainty).
- Performance — owned by the perf batches (A/B launched, C pending).

*Sweep compiled 2026-12-17. No site code, production data, or
settings were changed. Defects: fix-batch 125–133. Everything else
above is proposals for Nathan's ruling, in his usual order.*

---

## Nathan's rulings (2026-12-17 ~08:24–08:29 PT, by voice, walking this report item by item)

These are MUST-FIX rulings and design decisions — NOT build gos. Builds start when he orders them.

**All merged top items are MUST-FIX**, each confirmed as walked: conditions/concentration tracking; the stuck update notice (#125); the campaign password that enforces nothing; achievements never checked during play; one-tap rests; silent delete failures (#126); push senders living outside the product; quest completion dead end + battle log/XP gaps; human play invisible to the AI DM.

Specific decisions inside those:

1. **Rests** — the rest button must PROMPT the player to roll their hit dice if they need to, on BOTH short and long rest ("it should prompt you to roll if you need to your hit dice when you hit that rest button, whether it's a long or short rest"). A prompt, never auto-rolled.
2. **Server-side move** — bigger than the single finding: move BOTH the push senders AND the Campaign State publisher server-side. His principle: "I want to take off what load I can off of your machine, you shouldn't have to be running the site anymore at this point. You should just be doing the work updating and changing code and adding features." Target state: Rick's VM runs nothing the product depends on.
3. **Quest completion** — automate it: marking a quest complete pays out its reward, writes to the Log, notifies everyone at the table, and lets them know they're back in a holding pattern until the next campaign. XP must be allocated on EVERY battle-ending path, never lost — including human-run battles, which must also write to the Log.

**Pinned for later (his words: "pin that for a little bit later" — do not build now):** a short purpose-built TEST CAMPAIGN for the AI DM full cycle — three or four turns, a short battle, then awards; nice and short, not a multi-day campaign; covering all the basic steps the AI DM should handle. It must also exercise the new status effects (e.g. a character gets poisoned), so it is built/run AFTER the conditions tracker exists, specifically to prove conditions work end to end.

**Settled from his side:** the 3D dice work great on his phone — the sweep's headless-WebGL caveat is closed by his device verdict.
