# Track quality investigation — music library static/clicks

Date: 2026-12-11. Analysis only — no file, app, or bucket changes were made.
Local mirror analysed: 127 MP3s in `~/workspace/dnd-hub/assets/music/`. The bucket's 128th file, `travel-voyages-of-the-valiant.mp3`, is not in the local mirror; per the music-move record it is byte-identical to `opening-voyages-of-the-valiant.mp3`, so that file's results cover it.

## Bottom line

**The clicks do not appear to be baked into the song files.** Two independent detectors (a transient/crest-factor scan and a sample-to-sample jump scan) found no click pattern — periodic or otherwise — in either of the two tracks playing during the affected session, in any of the 128 kbps files, or in the clean control tracks. No analysed file clips. That points away from 'a few songs are clicky' and toward something on the playback side (device/browser decoding or streaming), which file analysis cannot test.

**But the sweep did find genuinely damaged goods elsewhere:**

- **4 files contain corrupt MP3 frames** that make a standards decoder stumble ("Header missing" / "Invalid data" / "invalid backstep"). A browser hitting a damaged frame can pop, click, or drop a split-second of audio at that spot. These are one-off glitch risks at the damaged point in each file, not a steady once-a-second click:
  - `town-medieval-kitchen.mp3` (town, 128 kbps)
  - `travel-emerald-spear.mp3` (travel, 128 kbps)
  - `travel-the-valleys-of-death.mp3` (travel, 128 kbps)
  - `town-oarsmarket.mp3` (town, 256 kbps)
- **9 files are 128 kbps** — noticeably lower fidelity than the rest of the library (111 files at ~320 kbps, 4 at 192, 3 at 256). At high volume their compression artefacts are the most plausible file-side contributor to 'low static', although their measured quiet-passage noise floors were **not** worse than the 320 kbps controls (see below), so even this is 'lower fidelity' rather than proven hiss.

## The two tracks from the affected session (town mood, solo Frozen Sick)

| Track | Bitrate | Clicks found | Clipping | Decode errors | Quiet-passage floor |
|---|---|---|---|---|---|
| town-the-ascendancy-festival.mp3 | 128 kbps | none | none | none | −59.9 dB (quiet — one of the cleanest measured) |
| town-town-of-riverton-alt.mp3 | ~320 kbps | none | none | none | −36.3 dB (see note) |

Note on riverton-alt's floor: its quietest passages sit higher than most tracks, but two known-clean control tracks measure higher still (−29.4 dB) — those are constant ambient/drone recordings whose 'quiet' passages are never actually quiet. Riverton-alt is a town ambience track; the raised floor reads as recorded background content, not added hiss. File analysis cannot separate 'recorded room noise' from 'hiss' by level alone.

## Waveform results — suspects and controls

| File | Group | Bitrate | Peak | Noise floor (quietest 5%) | Click candidates | Clipped samples |
|---|---|---|---|---|---|---|
| town-the-ascendancy-festival.mp3 | suspect | 128 kbps | -6.53 dBFS | -59.9 dB | 0 | 0 |
| town-town-of-riverton-alt.mp3 | suspect | 319 kbps | -1.07 dBFS | -36.3 dB | 0 | 0 |
| combat-to-crush-your-enemies.mp3 | suspect | 128 kbps | -1.03 dBFS | -100.3 dB | 2 | 0 |
| opening-louis.mp3 | suspect | 128 kbps | -1.1 dBFS | -78.9 dB | 0 | 0 |
| opening-voyages-of-the-valiant.mp3 | suspect | 128 kbps | -1.24 dBFS | -49.0 dB | 0 | 0 |
| town-lockwood.mp3 | suspect | 128 kbps | -5.4 dBFS | -54.3 dB | 0 | 0 |
| town-medieval-kitchen.mp3 | suspect | 128 kbps | -1.33 dBFS | -47.1 dB | 0 | 0 |
| travel-emerald-spear.mp3 | suspect | 128 kbps | -1.41 dBFS | -37.7 dB | 0 | 0 |
| travel-the-valleys-of-death.mp3 | suspect | 128 kbps | -5.81 dBFS | -46.0 dB | 0 | 0 |
| travel-troubles-theme.mp3 | suspect | 128 kbps | -0.27 dBFS | -48.0 dB | 0 | 0 |
| combat-black-shadow.mp3 | control | 320 kbps | -0.94 dBFS | -46.6 dB | 0 | 0 |
| dungeon-oppressive-gloom.mp3 | control | 320 kbps | -1.29 dBFS | -29.4 dB | 0 | 0 |
| rest-serene.mp3 | control | 320 kbps | -0.09 dBFS | -47.8 dB | 0 | 0 |
| travel-enchanted-valley.mp3 | control | 320 kbps | -0.1 dBFS | -29.4 dB | 0 | 0 |

The only click candidates anywhere were 2 isolated transients in `combat-to-crush-your-enemies.mp3` (at 0.1 s and 50.8 s — a drum-hit-like attack and one mid-track hit, 50.7 s apart, not a repeating pattern), and the stricter jump-scan found nothing even there. No file showed any near-1-second repeating interval. Noise floors of the 128 kbps suspects (−47 to −100 dB) sit in the same range as the 320 kbps controls (−29 to −48 dB): no file stands out as hissy by this measure.

## The 128 kbps files (flagged by mood)

- `combat-to-crush-your-enemies.mp3` — combat, 44.1 kHz stereo, 1:44
- `opening-louis.mp3` — opening, 44.1 kHz stereo, 1:07
- `opening-voyages-of-the-valiant.mp3` — opening, 44.1 kHz stereo, 1:58
- `town-lockwood.mp3` — town, 44.1 kHz stereo, 2:17
- `town-medieval-kitchen.mp3` — town, 44.1 kHz stereo, 1:48
- `town-the-ascendancy-festival.mp3` — town, 44.1 kHz stereo, 0:58
- `travel-emerald-spear.mp3` — travel, 44.1 kHz stereo, 2:31
- `travel-the-valleys-of-death.mp3` — travel, 44.1 kHz stereo, 3:08
- `travel-troubles-theme.mp3` — travel, 44.1 kHz stereo, 2:48

## Full library survey (127 local files)

Bitrates: 82 files at 320 kbps, 29 at ~319 kbps (VBR, effectively 320), 9 at 128 kbps, 4 at 192 kbps, 3 at 256 kbps. All stereo. Sample rates are a mix of 48 kHz (60 files) and 44.1 kHz (67 files) with no pattern tying rate to the complaints.

| File | kbps | Sample rate | Duration |
|---|---|---|---|
| combat-battle-against-unrivaled-combatants.mp3 | 319 | 48000 Hz | 2:35 |
| combat-black-shadow.mp3 | 320 | 48000 Hz | 2:04 |
| combat-brawl-at-the-castle-gates-danger-lurks-on-the-path.mp3 | 320 | 48000 Hz | 2:46 |
| combat-brawl-at-the-castle-gates-the-endless-path.mp3 | 320 | 48000 Hz | 2:58 |
| combat-brawl-at-the-castle-gates-the-tipsy-tankard.mp3 | 320 | 48000 Hz | 2:35 |
| combat-brawl-at-the-castle-gates-trial-of-the-undead-sentinels.mp3 | 320 | 48000 Hz | 3:02 |
| combat-chase.mp3 | 320 | 44100 Hz | 2:09 |
| combat-egmont-overture-finale.mp3 | 320 | 48000 Hz | 1:39 |
| combat-march-of-the-heroes.mp3 | 320 | 44100 Hz | 2:12 |
| combat-mistake-the-getaway.mp3 | 320 | 48000 Hz | 2:00 |
| combat-protecting-neverwinter.mp3 | 320 | 48000 Hz | 2:08 |
| combat-quasi-motion.mp3 | 320 | 48000 Hz | 2:29 |
| combat-riverton.mp3 | 319 | 48000 Hz | 2:07 |
| combat-stoneworld-battle.mp3 | 320 | 44100 Hz | 3:51 |
| combat-the-siege-of-night-battle-at-the-gates.mp3 | 320 | 48000 Hz | 2:22 |
| combat-the-siege-of-night-shadows-over-the-erdtree.mp3 | 320 | 48000 Hz | 0:44 |
| combat-the-siege-of-night-siege-of-the-undead.mp3 | 320 | 48000 Hz | 1:52 |
| combat-the-skirmish-in-the-keep.mp3 | 319 | 48000 Hz | 2:58 |
| combat-to-crush-your-enemies.mp3 | 128 | 44100 Hz | 1:44 |
| combat-trollocs.mp3 | 192 | 44100 Hz | 1:44 |
| combat-volatile-reaction.mp3 | 320 | 44100 Hz | 2:44 |
| dungeon-as-they-settle-in.mp3 | 319 | 48000 Hz | 3:11 |
| dungeon-blood-magic.mp3 | 320 | 48000 Hz | 3:26 |
| dungeon-brawl-at-the-castle-gates-gather-round-the-table.mp3 | 320 | 48000 Hz | 4:00 |
| dungeon-dream-culture.mp3 | 320 | 44100 Hz | 3:31 |
| dungeon-dripping-through-the-catacombs.mp3 | 319 | 48000 Hz | 4:08 |
| dungeon-movement-proposition.mp3 | 320 | 44100 Hz | 2:17 |
| dungeon-oppressive-gloom.mp3 | 320 | 44100 Hz | 3:17 |
| dungeon-oubliette-echoes.mp3 | 319 | 48000 Hz | 3:58 |
| dungeon-relentless.mp3 | 319 | 48000 Hz | 3:05 |
| dungeon-riverton-hearth.mp3 | 319 | 48000 Hz | 3:45 |
| dungeon-spiralling-down.mp3 | 320 | 44100 Hz | 2:15 |
| dungeon-the-damp-halls-of-durnholm.mp3 | 319 | 48000 Hz | 1:55 |
| dungeon-the-dungeon.mp3 | 319 | 48000 Hz | 2:16 |
| dungeon-the-gatekeepers-halls.mp3 | 319 | 48000 Hz | 2:07 |
| dungeon-the-hearth-of-riverton.mp3 | 319 | 48000 Hz | 4:45 |
| dungeon-the-house-of-pleasures.mp3 | 320 | 48000 Hz | 2:13 |
| dungeon-the-siege-of-night-desolate-battlefield.mp3 | 319 | 48000 Hz | 2:30 |
| dungeon-the-siege-of-night-ominous-presence.mp3 | 319 | 48000 Hz | 2:28 |
| dungeon-the-siege-of-night-the-witch.mp3 | 320 | 48000 Hz | 2:51 |
| dungeon-underworld.mp3 | 192 | 44100 Hz | 2:24 |
| opening-adventures-in-adventureland.mp3 | 320 | 44100 Hz | 4:18 |
| opening-americana.mp3 | 320 | 44100 Hz | 3:18 |
| opening-at-launch.mp3 | 320 | 44100 Hz | 3:02 |
| opening-bathed-in-the-light.mp3 | 320 | 44100 Hz | 2:44 |
| opening-brawl-at-the-castle-gates-the-inn-at-dawn.mp3 | 320 | 48000 Hz | 4:24 |
| opening-call-to-adventure.mp3 | 320 | 44100 Hz | 4:02 |
| opening-dark-star.mp3 | 320 | 44100 Hz | 0:52 |
| opening-fanfare-for-space.mp3 | 320 | 44100 Hz | 0:58 |
| opening-louis.mp3 | 128 | 44100 Hz | 1:07 |
| opening-mighty-and-meek.mp3 | 320 | 44100 Hz | 1:36 |
| opening-out-of-the-nest.mp3 | 320 | 48000 Hz | 1:58 |
| opening-procession-of-the-king.mp3 | 320 | 44100 Hz | 2:59 |
| opening-royal-coupling.mp3 | 320 | 44100 Hz | 2:09 |
| opening-second-coming-no-percussion.mp3 | 320 | 44100 Hz | 2:08 |
| opening-thaxted.mp3 | 320 | 44100 Hz | 2:22 |
| opening-the-gathering-light.mp3 | 319 | 48000 Hz | 3:25 |
| opening-the-gathering-of-heroes.mp3 | 319 | 48000 Hz | 2:20 |
| opening-the-snow-queen.mp3 | 320 | 44100 Hz | 3:40 |
| opening-virtutes-instrumenti.mp3 | 320 | 44100 Hz | 4:17 |
| opening-voyages-of-the-valiant.mp3 | 128 | 44100 Hz | 1:58 |
| opening-while-you-settle-in.mp3 | 319 | 48000 Hz | 2:48 |
| rest-a-moments-rest-on-the-road.mp3 | 319 | 48000 Hz | 4:31 |
| rest-by-the-campfire.mp3 | 319 | 48000 Hz | 1:52 |
| rest-cattails.mp3 | 320 | 44100 Hz | 2:36 |
| rest-danse-morialta.mp3 | 320 | 44100 Hz | 3:55 |
| rest-descent-into-the-forgotten-crypt.mp3 | 319 | 48000 Hz | 3:33 |
| rest-dreamer.mp3 | 320 | 44100 Hz | 3:22 |
| rest-evening.mp3 | 320 | 44100 Hz | 3:04 |
| rest-gymnopedie-no-1.mp3 | 320 | 44100 Hz | 3:05 |
| rest-gymnopedie-no-2.mp3 | 320 | 44100 Hz | 2:34 |
| rest-immersed.mp3 | 320 | 44100 Hz | 4:06 |
| rest-longing-and-concern.mp3 | 320 | 44100 Hz | 1:11 |
| rest-magical-forest.mp3 | 192 | 44100 Hz | 2:31 |
| rest-memory-lane.mp3 | 320 | 44100 Hz | 1:47 |
| rest-midnight-tale.mp3 | 320 | 44100 Hz | 2:34 |
| rest-morning.mp3 | 320 | 44100 Hz | 2:27 |
| rest-old-creek-grove.mp3 | 320 | 48000 Hz | 2:41 |
| rest-overture.mp3 | 320 | 44100 Hz | 3:41 |
| rest-prelude-in-c-bwv-846.mp3 | 320 | 44100 Hz | 2:56 |
| rest-ranz-des-vaches.mp3 | 320 | 48000 Hz | 1:23 |
| rest-reunited.mp3 | 320 | 44100 Hz | 1:10 |
| rest-serene.mp3 | 320 | 44100 Hz | 2:07 |
| rest-stoic-morning.mp3 | 320 | 44100 Hz | 2:32 |
| rest-summer-day.mp3 | 320 | 44100 Hz | 3:16 |
| rest-the-parting.mp3 | 320 | 44100 Hz | 3:00 |
| town-ave-marimba.mp3 | 320 | 44100 Hz | 2:46 |
| town-brawl-at-the-castle-gates-the-deepest-dungeons.mp3 | 320 | 48000 Hz | 2:59 |
| town-by-the-fire-in-riverton.mp3 | 319 | 48000 Hz | 3:13 |
| town-eldemmors-market.mp3 | 320 | 48000 Hz | 1:45 |
| town-fiddles-mcginty.mp3 | 320 | 44100 Hz | 3:24 |
| town-galway.mp3 | 320 | 44100 Hz | 3:38 |
| town-lockwood.mp3 | 128 | 44100 Hz | 2:17 |
| town-lord-of-the-land.mp3 | 320 | 44100 Hz | 3:04 |
| town-master-of-the-feast.mp3 | 320 | 44100 Hz | 3:43 |
| town-medieval-kitchen.mp3 | 128 | 44100 Hz | 1:48 |
| town-monkeys-spinning-monkeys.mp3 | 320 | 44100 Hz | 2:05 |
| town-oarsmarket.mp3 | 256 | 44100 Hz | 1:33 |
| town-rainbows.mp3 | 320 | 44100 Hz | 3:34 |
| town-riverton-celebration.mp3 | 319 | 48000 Hz | 2:59 |
| town-riverton-revelry.mp3 | 319 | 48000 Hz | 2:28 |
| town-thatched-villagers.mp3 | 320 | 48000 Hz | 4:05 |
| town-the-ascendancy-festival.mp3 | 128 | 44100 Hz | 0:58 |
| town-the-hearth-at-riverton.mp3 | 319 | 48000 Hz | 4:22 |
| town-the-ogier.mp3 | 192 | 44100 Hz | 1:42 |
| town-town-of-riverton-alt.mp3 | 319 | 48000 Hz | 1:52 |
| town-town-of-riverton.mp3 | 319 | 48000 Hz | 4:23 |
| town-village-consort.mp3 | 256 | 44100 Hz | 3:34 |
| travel-brawl-at-the-castle-gates-walking-road-music.mp3 | 320 | 48000 Hz | 3:51 |
| travel-cello-suite-1-in-g-prelude.mp3 | 320 | 48000 Hz | 2:06 |
| travel-emerald-spear.mp3 | 128 | 44100 Hz | 2:31 |
| travel-enchanted-journey.mp3 | 320 | 44100 Hz | 4:26 |
| travel-enchanted-valley.mp3 | 320 | 44100 Hz | 3:08 |
| travel-journey-to-ascend.mp3 | 320 | 44100 Hz | 3:35 |
| travel-old-road.mp3 | 320 | 48000 Hz | 1:53 |
| travel-on-my-way.mp3 | 320 | 44100 Hz | 4:09 |
| travel-pennsylvania-rose.mp3 | 320 | 48000 Hz | 1:16 |
| travel-pine-forests-in-the-morning-sun.mp3 | 319 | 48000 Hz | 4:07 |
| travel-scholars-of-mysterious-arts.mp3 | 320 | 48000 Hz | 1:38 |
| travel-the-herd.mp3 | 256 | 48000 Hz | 2:53 |
| travel-the-north-wind.mp3 | 320 | 48000 Hz | 2:21 |
| travel-the-path-of-the-goblin-king.mp3 | 320 | 44100 Hz | 3:26 |
| travel-the-road-goes-ever-on-north-by-foot.mp3 | 319 | 48000 Hz | 3:23 |
| travel-the-road-goes-ever-on.mp3 | 319 | 48000 Hz | 3:17 |
| travel-the-valleys-of-death.mp3 | 128 | 44100 Hz | 3:08 |
| travel-troubles-theme.mp3 | 128 | 44100 Hz | 2:48 |
| travel-windswept.mp3 | 320 | 48000 Hz | 3:26 |

## What could not be checked

- No spectral (frequency) analysis: only ffmpeg and Python's standard library were used, so hiss was judged by quiet-passage level, not by its frequency character. A hiss concentrated in the high frequencies at the same overall level would not stand out in these numbers.
- Playback-side causes (the phone's decoder, streaming stalls, the player's gain/crossfade path) cannot be assessed from the files; this report only rules on what's in the files.
- The corrupt-frame files were flagged from decoder error messages; the exact timestamp of each damaged frame was not pinpointed.

## Verdict

Mostly 'a few bad files', but not the ones on stage: the evidence does **not** support baked-in clicks or unusual hiss in the tracks Nathan actually heard clicking — those files measure clean. The library's real file-side problems are (1) four files with corrupt frames that can pop or glitch at the damaged spot, three of them in the 128 kbps set, and (2) nine 128 kbps files that are simply lower fidelity than the rest and will sound rougher turned up. If a steady once-a-second click shows up again on a track that measures clean here, the cause is almost certainly in playback, not in the file.
