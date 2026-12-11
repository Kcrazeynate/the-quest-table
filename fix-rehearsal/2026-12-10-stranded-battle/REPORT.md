# Stranded-battle fix — design, build, rehearsal

Nathan's directive 2026-12-10 ~20:41 PT ("That needs to be fixed"), on the
failure diagnosed the same evening on Dragon of Icespire Peak (be05183e):
the mimic fight ended in narration, the tracker was never cleared, and —

1. the shared music mood stranded on "combat" for the rest of the night
   (through the trip to Riverton and a long rest at the Lantern Inn);
2. the obvious remedy was a trap — Clear Battle's HP write-back would
   have pushed stale level-2 tracker HP over the levelled, rested cards
   (Milo 30→21, Sylvie 24→17), silently on any device that had loaded
   after the fight, because the write-back baseline re-snapshots from
   the current cards on load;
3. battle_state already knew the truth (terminal_result='victory',
   recorded by v420's fire_battle_terminal_once) and nothing read it.

App-only fix. No database change was needed: every signal already
exists (battle_state.terminal_battle_key / terminal_result /
updated_at, combatants.created_at, characters + the baseline
snapshot, and the character_changes log). Shipped as **v423**.

## The rules now

**Decided.** A battle is decided when any of these holds for the rows
currently in the tracker (pure helper `battleDecidedFrom`, wrappers
`battleDecided` / `battleDrivesMood` in app.js):

- battle_state's terminal marker names this battle's key (earliest
  combatant created_at) — unless a live fight has plainly resumed
  (an enemy standing AND a party member standing: reinforcements
  after a victory, the party back up after a defeat);
- or every enemy-side combatant present is at 0 HP;
- or no enemy rows remain but this battle was seen to have enemies
  (they were killed or removed — kills, flees, surrenders and
  removals all count, matching Nathan's Victory ruling).

A tracker that never held enemies is never "decided" by these rules.

**Mood (requirement A).** Every mood consumer now follows
`battleDrivesMood()` (= battle present AND not decided) instead of
raw battleActive: the flip logic in loadCombatants (now a small
state machine on the drives-mood state, so the fallback fires at the
moment of decision, not only when rows are deleted), `deriveAutoMood`
(so Auto derives the scene mood again), the log-keyword auto-mood and
the mood-tag path (both un-blocked), and the background art. The
fallback honours the existing order: the DM's manual pick wins, else
the remembered pre-fight mood / log-derived scene mood. Lingering
rows can never pull the mood back to combat: the enter-combat
transition only fires when the battle is undecided. A device that
loads into a decided battle's leftovers un-strands the shared mood on
first sight, gated on canControlMusic() (the same rule the log-mood
path already used: only DM/owner/host writes the shared mood);
other devices follow music_state as always.

**Write-back (requirement B).** `writeBackOne` runs a moved-on guard
before the existing baseline/dialog flow. It skips (keeps the card,
returns "kept", never blocks the clear) when the card's HP differs
from the tracker's AND either:

- (A) this session's battle baseline — now snapshotting max_hp and
  level alongside hp/temp_hp — shows the card was re-based since
  the battle started (max HP or level changed: a level-up), or
- (B) the battle is decided, and the character_changes log holds an
  HP or level change, not sourced from a battle write-back, that
  postdates the battle's last activity (newest battle_state
  turn/round save, or newest combatant created_at — combatants has
  no updated_at column) and landed on the card's current HP.

Clause B is what saves the fresh device: app writes log through
apply_character_change and server-side writes synthesise their rows
(v420), so the level-up + long rest are on the record no matter
which device presses Clear. Skips are named in `writeBackSkips`;
Clear Battle and the last-fighter removal both end with a visible
note ("Battle cleared. The tracker HP was not written back for … —
that card changed after the fight …, so the current HP on the card
stands.") plus a console line. Normal same-session clears are
untouched: no re-base and no post-battle change rows means the
write-back runs exactly as before, and an undecided battle's
divergence still goes to the DM conflict dialog. record_combat_outcome
and the v420 terminal behaviour are byte-untouched.

Signals considered and rejected, for the record:

- *characters.updated_at as the skip trigger* — it moves on non-HP
  writes too (spell slots, XP, inventory; the stat-guard trigger's
  ignore-list is the proof), so it cannot tell a long rest from a
  spell cast. It survives only as the change log's implicit clock:
  every logged change is an updated_at-class write with a kind.
- *characters.revision vs a battle-observed revision* — no observed
  revision is persisted anywhere; the in-memory baseline is exactly
  that idea for one session, and it is clause A's ancestor. The
  change log covers the cross-device case revision cannot.

**Residue (requirement C).** Two cases remain, argued acceptable:

- *All enemies down, never cleared, no terminal event* (DM device
  closed early): covered — the field rule (every enemy at 0) makes
  the battle decided for mood on any device that loads it, and for
  write-back whenever it is eventually cleared. No ageing rule was
  needed for the case as specified.
- *Enemies still standing in an abandoned tracker* (the fight fled
  in narration with the enemies alive in the tracker): the mood
  stays combat. Nothing in the data says that fight is over — the
  rows genuinely describe a live fight — so ageing it out would
  need a guess (how old is "abandoned"? an hour? a day? tables
  pause mid-fight overnight legitimately). The DM's exits are one
  tap each and already exist: pick a mood by hand (manual wins over
  everything) or clear the tracker. If Nathan wants an age-out rule
  later, the decided helpers are the one place it would go.

Known pre-existing edge, unchanged in kind: on a campaign switch, a
client whose old campaign had a live battle can run the mood-restore
branch during the new campaign's first combatant load (v422 did the
same on the battleActive transition). The music loader's force-follow
resync on switch is the flow that owns the final word there.

## Verification

- `node --check app.js` — clean.
- New harness (harness.js, this folder) drives the extracted helpers
  and writeBackOne verbatim against stubs: **29/29** — M1–M13 mood
  (tonight's case, stale marker, field rule, flee/removal, resumed
  fight after both results), L1–L3 last-activity, W1–W9 guard
  (tonight on both device paths, normal clear writes, undecided
  dialog preserved, mid-fight spell cast does not skip, long-rest-only
  trap skips, mid-fight level-up skips), I1–I3 integration (skip
  wiring + query scoping, normal write, dialog Cancel).
- Regression: the v420 terminal client harness
  (regression-v420-client.js, the auto-anim harness repointed at the
  new file) — **ALL PASS**; the v421 music harness
  (regression-v421-music.js, anchor-adapted extraction, code under
  test verbatim from the new file) — **34/34**. The healing phase's
  fixtures are clone-side SQL; this change touches no SQL and no
  heal path (the baseline select only gained two columns).
- The concurrent cleanup of be05183e's combatant rows was not
  touched: no data operations were run against that campaign; the
  only production reads were read-only schema/row checks via the
  management API before the design was settled.

## Live verification

PASS, 2026-12-10 ~20:57 PT. The upload walk hit the 280s wrapper
while still walking rehearsal subdirectories, but root files go
first: the live index serves `app.js?v=423`, the live app.js md5
(`95e1f2bcd2d8c7236780716f7a640f7b`) matches the tree file
byte-for-byte, the new functions are present in the served file,
and the live version-log carries the v423 entry. (Some
fix-rehearsal record files in this folder may not have ridden that
upload; they are records, not app files, and will skip/upload on a
later run.)

## Nathan's re-check

1. Open the Dragon table (tracker now cleared by the one-off
   cleanup): start any test battle, drop the last enemy, and watch
   the music leave Combat on its own — no Clear Battle needed.
   Set Music mode to Auto: it should show the scene mood, not Combat.
2. Stale-clear safety: after any fight, level a character up (or
   long-rest) before clearing the tracker; Clear Battle should end
   with the "tracker HP was not written back" note and the card's
   HP unchanged.
3. Normal clear unchanged: run a fresh fight and clear it in the
   same session — HP writes back exactly as before, no note.
