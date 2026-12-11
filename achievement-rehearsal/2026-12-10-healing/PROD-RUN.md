# Healing & Revival Tracking — PRODUCTION RUN (2026-12-10)

Nathan's Go: 2026-12-10 ~19:48 PT ("Go — run both production runs,
auto-anim, then healing"). Executed 2026-12-11 ~03:55–04:20Z, after
Run 1 (auto-anim, v420) fully verified. **Verdict: PASS, all 3 steps.**

## Pre-state
23-chunk absent: 22 definitions / 20 active, inactive exactly
[lifesaver, a_story_worth_playing]; `apply_character_change` 7-arg
only; `stabilize_character` / `record_heal_attribution` absent;
lifesaver flag_field `target_was_down`; 21 awards; 20 events;
0 heal events; 0 lifesaver / 0 healing_hands awards.

## Step 1 — Migration `migrations/achievement-tracker-healing-chunk.sql`
Applied via the Management-API helper. Post-checks — **ALL PASS**:
- Definitions **23 total / 20 active** (healing_hands present, inactive;
  lifesaver still inactive, flag still `target_was_down`).
- `apply_character_change` resolves to the **single 9-arg signature**
  (no 7-arg overload).
- `stabilize_character` + `record_heal_attribution` exist.
- Events/awards unchanged (20/21).
- **Backward-compat (first check, per runbook):** the live app's exact
  call shape (PostgREST RPC with only the original 7 named params)
  resolved against the new 9-arg function — no PGRST202 — and reached
  the function's own permission gate (P0001 "not allowed" for the
  user-less service context, as designed). Zero residue: Milo HP 21,
  revision 5, change rows 0 before and after. The full DM-uid path is
  the clone-rehearsed one (fixtures 1–14 PASS on clone).

## Step 2 — App deploy (v422)
The healing staging was built against v419; since then the tree took
v420 (auto-anim, this session) and v421 (music wedged-element fix,
landed mid-run by its own build). The healing unified patches were
applied onto the **current v421 tree** in scratch: all 16 app.js
hunks applied (offsets only; the one fuzz hunk is the one-line
`healLog: []` insert into `battleTrack`, verified sitting alongside
the auto-anim fields `enemySeen`/`partyDownSeen`/`terminalSent`),
index.html and styles.css hunks clean. Verified: `node --check`
passes; merged-vs-tree diff is exactly the healing patch (543 lines);
healing markers match the staged build's counts; merged-vs-staged
diff is exactly the auto-anim + music additions. Deployed as **v422**
(index bump + version-log entry, `upload_hub.py`). One upload race:
index.html's first PUT hit a 409 (a concurrent walker's PUT landed
mid-flight); retried directly against the fresh repo SHA — clean.
**Live-verified byte-for-byte:** live index serves `app.js?v=422`;
live app.js md5 `c0d0ffd1…` == tree; live styles.css contains the
healing picker rules; live index contains the heal-picker modal.

## Step 3 — Activation `migrations/achievement-activation-healing.sql`
Applied; its built-in assertions passed (no exception): **23
definitions / 22 active**, inactive exactly [`a_story_worth_playing`],
lifesaver `flag_field = 'lifesave'`, healing_hands active.
**Retroactivity proof:** full awards set snapshotted before
activation; `recheck_achievements(7)` then run as Nathan (the
function requires a signed-in user; claims set for the call) →
returned no new awards; the full awards set after is **byte-identical**
(21 awards; lifesaver 0; healing_hands 0). There are 0 heal events in
the system, and pre-system events carry no `lifesave`/`hp_healed`
payload — neither badge can ever be awarded from old play.

## Nathan's device re-check (owed)
Cast Cure Wounds → target picker appears BEFORE the slot spends,
heal lands with the caster named in the change log; drink a healing
potion below full HP → HP rises and the potion is consumed; Give
potion / Help up visible on the right cards; tracker heal in a
battle → Clear Battle → heal credited to the acting character;
badge list shows Lifesaver + Healing Hands as earnable.
