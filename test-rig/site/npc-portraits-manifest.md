# NPC Portraits Manifest

Sweep run 2026-12-10 ~21:20 PT under Nathan's directive "Make pics for all the NPCs."
Portraits generated in the hub's locked style (realistic but painterly, square JPG),
saved to `assets/`, and set on each NPC row's `image_url` (the column the app renders).

Base URL: `https://kcrazeynate.github.io/the-quest-table/assets/`

## Newly placed (15)

| NPC | Table | Asset | Grounding |
|---|---|---|---|
| Dabbledob | Nathan & Angela | npc-dabbledob.jpg | Partial — rock gnome inventor at Gnomengarde is recorded; age/gender/facial details invented (elderly male with spectacles and soot-smudged apron) — UNGROUNDED details, veto-able |
| Dain | Nathan & Angela | npc-dain.jpg | Grounded — male guard (log: "Dain has his own [torch] from camp"); runs the watchtower camp; heavy wool cloak matches play (he sold Sylvie hers) |
| Emric | Nathan & Angela | npc-emric.jpg | Partial — male Riverton guide with a hurt leg is recorded; human race assumed (not recorded) — race UNGROUNDED |
| Ferol | Nathan & Angela | npc-ferol.jpg | Partial — female healer is recorded (Frozen Sick log beats 79–84); human race and features not recorded — race UNGROUNDED |
| Fibblestib | Nathan & Angela | npc-fibblestib.jpg | Partial — rock gnome inventor, foremost at Gnomengarde, gave the wooden wands (all recorded, wands shown); gender/facial details invented — UNGROUNDED details, veto-able |
| Gnomengarde elder | Nathan & Angela | npc-elder.jpg | Grounded — "older grey-bearded gnome" is exactly what the row records |
| King Korboz | Nathan & Angela | npc-korboz.jpg | Grounded — gnome king of Gnomengarde; "Korboz thin, grey-faced" per the campaign log when the door opened |
| Pog | Nathan & Angela | npc-pog.jpg | Partial — gnome guard at the waterfall pool is recorded; gender/facial details invented — UNGROUNDED details, veto-able |
| Urgon Wenth | Nathan & Angela | npc-urgon.jpg | Grounded — dwarf trader (Frozen Sick hook in the log); thin blue lines on his skin recorded (shown faintly on one hand) |
| Verla Pelc | Nathan & Angela | npc-verla.jpg | Grounded — elf curiosities shop owner (Frozen Sick hook); sick with the same blue lines (shown at her temple) |
| Brenn | Ricks Table (Toll) | npc-brenn.jpg | Grounded — lean man in his thirties, his mother's jaw, tired eyes, runs the mining camp (all in his row notes) |
| Old Tam | Ricks Table (Toll) | npc-tam.jpg | Grounded — thin man in his sixties, rope-burned hands, ferryman for thirty years (row notes) |
| Pella | Ricks Table (Toll) | npc-pella.jpg | Partial — woman herbalist who knows the river is recorded; age (shown ~forties) and features invented — UNGROUNDED details, veto-able |
| Reeve Alda | Ricks Table (Toll) | npc-alda.jpg | Grounded — broad woman in her fifties, ledger under her arm, ink on her fingers (row notes) |
| Ruk | Ricks Table (Toll) | npc-ruk.jpg | Grounded — old goblin chief, scar across his nose, necklace of river stones (row notes) |

## Already had portraits (18, untouched)

Couples table: Aldric Vane, Bram, Bren, Elara, Finn, Glowkindle, Harlan, K,
Magistrate Anselm, Mags, Marlow, Marta, Old Man Hemlock, Rook, Sister Liora,
Tomas, Wren — plus Ulla, whose Nathan-supplied portrait was placed by a
separate agent during this same window (row read back with image set; this
sweep did not touch her row).

## Tables with no NPCs

new test (3602345e) and Frozen Sick solo (90f0dc2c): zero NPC rows — nothing to do.

## Verification

- All 15 asset files committed to Kcrazeynate/the-quest-table (GitHub Contents
  API confirmed each PUT; npc-ruk.jpg read back at 607,035 bytes, matching the
  generated file).
- All 15 NPC rows read back with `image_url` set; a full re-scan of both
  tables shows **zero NPCs without an image** (33/33).
- Live HTTP check: **15/15 serve HTTP 200** (verified 2026-12-10 ~21:33 PT).
  GitHub Pages errored several builds in a row first — tonight's degraded
  Pages pattern — then the build from the manifest commit (05:28:14Z) landed
  as "built" and every new portrait went live.

## Notes

- No NPC text, no PC/character rows, and Ulla's row were touched — images only.
- Ungrounded/partial portraits (Dabbledob, Fibblestib, Pog, Pella details;
  Emric and Ferol's assumed human race) are flagged above for Nathan's veto.
