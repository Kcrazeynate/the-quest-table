# Character for Every Occasion fix — rehearsal + production record

Run 2026-12-11 ~02:03–02:11 PT on Nathan's Go ("Yes run the Angela fix", 02:02 PT).
The build agent ended without writing its own report; this record was assembled by
Rick from the run's own artifacts (snapshots/, tests/, prod-run/post_checks.json,
the v436 version-log entry) and Rick's independent live checks. Where a claim rests
on the agent's artifacts rather than Rick's own check, it says so.

## What was wrong (verified in the 2026-12-10 investigation)

- The character_created trigger recorded the RAW class text. Three copy inserts of
  Sylvie during the 2026-12-10 testing window emitted "Bard (College of Lore)" as a
  second class, and two throwaway level-1 Rogues (created and deleted in the same
  window) supplied a third. The evaluator's verbatim distinct count hit 3 and
  awarded Angela tier 3 on 2026-12-11T05:39:36Z. Angela has exactly one real
  character: Sylvie, a Bard.

## The fix (migration: migrations/achievement-occasion-fix.sql, one transaction)

1. The trigger now records the BASE class: a trailing " (...)" subclass suffix is
   stripped before the event is written. There is no insert-time marker separating
   a pasted copy from a fresh seated creation, so normalisation, not suppression,
   is the mechanism. first_character (the only other character_created consumer)
   never reads the class.
2. One-time cleanup of Angela's bogus events, addressed by idempotency key: the
   three copy events normalised to "Bard"; the two Rogue events voided (class key
   removed, original preserved as class_original with a void note). No event rows
   deleted; nobody else's events touched.
3. Angela's award row deleted, then her events re-evaluated inside the same
   transaction to prove the recount cannot restore it.

## Clone rehearsal (per the run's version-log record)

- Caught one bug in the fix itself before production (a regprocedure cast in the
  migration's own post-check) — the chunk rolled back cleanly, nothing half-applied.
- Legitimate path proven both ways on the clone: Nathan's award, deleted there,
  was re-earned by evaluation; Angela legitimately re-earned the badge on the
  clone from two genuine new-class creations.

## Production post-checks (prod-run/post_checks.json, read by Rick)

- Total awards 22 -> 21 (exactly the one revocation).
- Angela: award 0, distinct base classes 1, awards total 8.
- Nathan: tier 3 award intact, byte-identical (earned 2026-12-09).
- Rick: 0. Definition row unchanged. Trigger normalisation present.

## Label fix ("Level III" removed for this badge)

- app.js v436: achievementTierLabel and the in-app pop fallback return this
  badge's name alone. Local app.js lines verified by Rick (4884, 16863).
- Push sender mirror updated the same way (send-badge-push.js line 97, verified
  by Rick; node --check passes). Label harness 16/16 per the version log.
- Repo state verified by Rick: app.js, index.html, version-log.md blob SHAs in
  the repo match the local v436 tree exactly.
- SERVED state at Rick's check (02:11 PT): GitHub Pages build for the v436
  commit was still "building" (started 10:07:37Z); the live site still served
  app.js?v=435 at that moment. The v436 version-log entry's "live byte-verified"
  wording was written before the build finished — the accurate statement is:
  repo-verified, Pages build in flight. No shake-loose pushed (that needs
  Nathan's one-time approval and he was asleep); recheck on waking.

## Push safety

- Angela's badge push never fired and will not: badge-state.json already holds
  her award key, so the sender sees nothing new for it (verified by Rick in the
  sender source + state file, 2026-12-11 ~02:02 PT).
