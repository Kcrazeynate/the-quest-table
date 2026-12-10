# DM indicator sound candidates (from Nathan's Drive folder, 2026-12-09)

Source: Google Drive folder shared 2026-12-09 ~19:35 PT. Files downloaded (never linked).
Originals in `original/` (untouched), silence-trimmed copies in `trimmed/`.
Trimming: dead air cut at -50dB boundaries both ends, 10ms fade-in / 30ms fade-out, re-encoded MP3.

WIRED IN as v399 (2026-12-09): Nathan approved the mapping 19:37 PT ("Wire them in, but
shorten Downed first"). The final wiring copies live in `wired/` and were copied to
`assets/sfx/<effect>.mp3`, the exact paths the app's loader already used, so the automatic
fires and the DM presets picked them up with no code change. Final mapping:
Turn→turn, Level_up→levelup, Victory→sparkle, Treasure_found→gold, Iten_found→item,
XP_gained→xp, Healing→heal, Damage→damage, Downed→down, magic_used→slot.
Wiring copies were re-encoded at ≤128kbps where the source ran hotter (largest: Level_up,
103 KB; set totals ~440 KB). Downed shortening: original 19.25s → trimmed 10.07s →
shortened 4.00s (impact body kept; the decaying tail after ~3.25s cut, 1s fade-out from
3.0s). The full 10.07s trimmed Downed remains in `trimmed/` untouched. The old
code-generated sounds are preserved at `assets/sfx/generated/`.

| File | Drive size | Original dur. | Dead start | Dead end | Trimmed dur. | Proposed indicator |
|---|---|---|---|---|---|---|
| Turn.mp3 | 76,904 B | 2.40s | 0 | 0.38s | 2.02s | turn — "Your turn!" |
| Level_up.mp3 | 257,280 B | 8.04s | 0 | 1.66s | 6.38s | levelup — "Level up!" |
| Victory.mp3 | 122,044 B | 3.81s | 0 | 0.32s | 3.49s | sparkle — "Victory!" |
| Treasure_found.mp3 | 180,558 B | 5.64s | 0.52s | ~0 | 5.13s | gold — "Treasure found!" |
| Iten_found.mp3 | 10,560 B | 0.53s | 0 | 0 | 0.53s | item — "Item found!" (filename typo is Nathan's own) |
| XP_gained.mp3 | 193,097 B | 6.03s | 0 | 3.93s | 2.10s | xp — "XP gained!" |
| Healing.mp3 | 257,280 B | 8.04s | 0 | 6.50s | 1.55s | heal — "Healed!" |
| Damage.mp3 | 17,760 B | 0.89s | 0 | 0.20s | 0.69s | damage — "Damage!" |
| Downed.mp3 | 384,960 B | 19.25s | 1.15s | 8.03s | 10.07s | down — "Down!" |
| magic_used.mp3 | 79,872 B | 2.50s | 0 | 0.32s | 2.18s | slot — "Spell slot used!" (by elimination — inference) |

Flags:
- Downed is still 10.07s of real content after trimming (quiet internal gaps, faint tail). Long for an indicator; Nathan may want a shorter cut.
- Level_up (6.38s) and Treasure_found (5.13s) are longish, but that is real content, not dead air.
- Healing was 81% dead air: 6.50s of trailing silence in an 8.04s file.
- Every indicator has exactly one candidate; no orphan files.
