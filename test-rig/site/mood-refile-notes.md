# Mood refile notes

Tracks Nathan has ruled are in the wrong mood in the base lists.
The per-table, DM-gated mood editor is the fast follow to the music
move; these rulings are the base-list corrections to make regardless
(and the first entries the editor's defaults should reflect).

## Rulings

- 2026-12-11 ~11:48 PT — `town-the-ascendancy-festival.mp3`
  ("The Ascendancy Festival"): town -> rest. Nathan, listening track
  by track on his PC: it does not sound like a town/tavern song; it
  sounds like a camp song (rest mood) "for sure."
- 2026-12-11 ~11:56 PT — `town-eldemmors-market.mp3`
  ("Eldemmor's Market"; Nathan named it "Eldon Moore's Market"):
  town -> rest. Nathan, from his track-by-track PC listen: it is a
  camp song.
- 2026-12-11 ~12:03 PT — `town-riverton-celebration.mp3`
  ("Riverton Celebration"): town -> rest. Nathan confirmed
  2026-12-11 ~12:03 PT ("Riverton celebration is a camp song").

## Removals (not refiles)

- 2026-12-11 ~12:13 PT — `town-monkeys-spinning-monkeys.mp3`
  ("Monkeys Spinning Monkeys"): REMOVE from the library entirely.
  Nathan: "Just needs to be removed it does not sound like the right
  type of music for this." Removal means: out of MUSIC_TRACKS, and
  the file deleted from the bucket (and from GitHub in the deletion
  stage) when the refile build ships. If it is playing/shared anywhere
  at ship time, the player must skip past it cleanly (it simply stops
  being a pickable track).

## Town standards (Nathan, 2026-12-11 ~12:15 PT)

These two tracks define what town music should sound like — the
calibration anchors for judging every other town track, in the audit
and in any future sorting:

- `town-galway.mp3` ("Galway")
- `town-town-of-riverton-alt.mp3` ("Town of Riverton (Violin)")

Both are already filed under town and stay there. Nathan's words:
they "should be the standards for town music."
- 2026-12-11 ~12:21 PT —
  `combat-brawl-at-the-castle-gates-trial-of-the-undead-sentinels.mp3`
  ("Brawl at the Castle Gates - Trial of the Undead Sentinels"):
  combat -> town. Nathan, listening through the combat list: it
  sounds much more like a tavern song. (He named it as two fragments,
  "broad the castle gates" and "Trial of the undead Sentinels" —
  it is one track; the two halves of its title.)
- 2026-12-11 ~12:22 PT —
  `combat-brawl-at-the-castle-gates-danger-lurks-on-the-path.mp3`
  ("Brawl at the Castle Gates - Danger Lurks on the Path"):
  combat -> travel. Nathan: it sounds like a travel song.
  Update ~12:23 PT: Nathan refined it — "definitely not a combat
  song maybe a traveling song probably a tavern song." Recorded as
  town on his lean, flagged UNSETTLED between travel and town; he
  settles it with a fresh listen on the audit page.
- 2026-12-11 ~12:24 PT —
  `combat-brawl-at-the-castle-gates-the-endless-path.mp3`
  ("Brawl at the Castle Gates - The Endless Path"):
  combat -> dungeon. Nathan: a "crazy motion cavern song."
- CORRECTION 2026-12-11 ~12:25 PT: the "cavern song" call belongs to
  `combat-quasi-motion.mp3` ("Quasi Motion"): combat -> dungeon.
  Nathan's "crazy motion" was voice-recognition mangling "Quasi
  Motion" — he spelled it out (Q-U-A-S-I, M-O-T-I-O-N) to correct it.
  The Endless Path entry above was built on that misread and is
  WITHDRAWN: The Endless Path is undecided again, on the audit page
  and in the data file.
- 2026-12-11 ~12:45 PT — `travel-voyages-of-the-valiant.mp3`:
  REMOVE. It is the same recording as the opening copy
  (md5-identical). Nathan: keep it in Opening only; the Travel copy
  (added this morning in v437) goes. Applies with the corrections
  build, same as the Monkeys removal.

## AUDIT FINAL (2026-12-11 ~16:17 PT)

Nathan completed the full audit on the Track Audit page, including
a second culling pass over Rest as regrouped. Final tallies:
26 removed, library 128 -> 102 tracks. Final lists: Opening 20,
Travel 16, Combat 14, Dungeon 14, Town 20, Rest/Camp 18
(Rest went 29 -> 18 in the cull).

The audit SUPERSEDES the three in-chat rulings at the top of this
file — on the full listen he reversed all three:
- The Ascendancy Festival: rest -> back to TOWN (final: town)
- Eldemmor's Market: rest -> TRAVEL (final: travel)
- Riverton Celebration: rest -> REMOVED entirely
The full decision set lives on the audit page (get_audit_results)
and is the corrections build's source of truth, cross-checked
against the tallies above.
