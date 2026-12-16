# World Map Catalog — 8 worlds (Valenor + 7 Drive variants)

**Status (2026-12-06, v285): shipped.** The 7 Drive variants are live as
optimized WebP under `assets/world-maps/`, with a world-map picker in the
Story Creator (Basics), in the start review, and a DM-only switcher on the
Maps tab. World names below are the shipped names.

## The primary world: Valenor

The live map (`assets/world-map.jpg`) is named **Valenor**. It is the
default world everywhere: every existing story and campaign already plays
on it, a story with no world pick is Valenor, and starting a campaign
defaults to Valenor. Nothing already running is re-pointed: a new campaign
only gets a world-map row for the world picked at its start, and the Maps
tab switcher only ever adds a world's map — it never removes or replaces
another map.

## The 8 worlds

| # | World | File | Size | View | Standout feature |
|---|-------|------|------|------|------------------|
| 0 | **Valenor** (primary) | `assets/world-map.jpg` | 447 KB | Flat top-down | The original Quest Table world |
| 1 | **Aethoria** | `assets/world-maps/aethoria.webp` | 595 KB | 3/4 perspective | Floating sky-isles, great tree |
| 2 | **Thalindor** | `assets/world-maps/thalindor.webp` | 567 KB | True top-down | Floating-isle chasm, desert west |
| 3 | **Pyravane** | `assets/world-maps/pyravane.webp` | 505 KB | 3/4 perspective | Huge volcano, purple void rift |
| 4 | **Sylvaris** | `assets/world-maps/sylvaris.webp` | 512 KB | 3/4 perspective | Jungle-dominant, red-canyon desert |
| 5 | **Caelumere** | `assets/world-maps/caelumere.webp` | 459 KB | True top-down | Big central lake, snowy south isles |
| 6 | **Kharadune** | `assets/world-maps/kharadune.webp` | 447 KB | Flat top-down | Vast eastern desert, river delta |
| 7 | **Isilmere** | `assets/world-maps/isilmere.webp` | 422 KB | 3/4 perspective | Western archipelago, teal forest |

Source files (pre-optimization) live in `~/workspace/dnd-hub/world-maps/`:
`fantasy-world-map.png` (Aethoria), `fantasy-world-map-topdown.png`
(Thalindor), `fantasy-world-map-v4.png` (Pyravane),
`fantasy-world-map-v5.png` (Sylvaris), `fantasy-world-map-v6.png`
(Caelumere), `fantasy-world-map-v10.png` (Kharadune), and
`fantasy-world-map-v7.png` (Isilmere — renamed from the Drive file name
`5b5c66cb-8b7d-438b-855a-b42cd1cf0746.png`). All 7 are 1536×1024 PNG,
~3.7–4.3 MB each; the shipped WebPs are quality 80, same dimensions,
422–595 KB each (3.5 MB total).

## How they relate to the live map

The live map (`assets/world-map.jpg`) is a **different, plainer map**: flatter top-down,
muted greens, no floating isles, no crescent isle, no purple grove visible, one small
volcano island far NE. None of the 7 Drive variants matches it. They are richer,
more detailed generations of the same world idea, not edits of the live map.

## Zone names — the short answer

Yes, the zone names can mostly stay the same. Every variant repeats the same biome
set in roughly the same relative positions: frozen north, volcano north-east (plus an
offshore volcanic isle), purple magical grove, blue crystal field, great tree, desert /
red canyons, jungle / wilds in the south, a river delta, a crescent-shaped isle
south-east, a misty mountain isle east, an ice isle north-west, and a southern isle.

So the existing 14 region names (Frost Isle, The Frostpeaks, Cinder Isle, The Westwood,
Stillwater Lake, The Amethyst Grove, The Dragon's Spine, The East Isle, The West Isles,
The Ember Wastes, The Shattered Bay, Mirror Lake, The Verdant Wilds, The South Isle)
fit all 7 maps **as names**. What does NOT carry over is **position**: each world has
its own measured region coordinates in `app.js` (`WORLD_MAP_REGIONS`, measured from
each map image; Valenor keeps the original `STORY_WORLD_REGIONS`). Two exceptions,
both shipped:

- **Pyravane:** the black void rift with floating isles on the east side has no
  equivalent in the current 14 names. It ships as a 15th region, "The Hollow Rift".
- **Caelumere:** the grey blighted land with purple crystals east-center is a
  distinct zone with no current name either. It ships as a 15th region, "The Ashen Scar".

Kharadune also differs: its north is low hills, not great peaks, so it ships
"The Pale Hills" in place of "The Frostpeaks" (14 regions, one swapped).

## Per-map notes

### 1. fantasy-world-map.png — proposed: Aethoria
- 3/4 perspective, the most detailed of the seven.
- North: ice floes and snow peaks. North-east: large volcano plus a separate
  offshore volcanic isle. North-west: blue crystal field. West-center: floating
  sky-isles above clouds. Center: great tree, with the purple grove just north-west
  of it. East-center: desert dunes. South: dense jungle, river delta, waterfall.
  South-east: crescent isle. South-west: misty peaks.
- All 14 current zone names fit; positions are closest to the live map's layout,
  but still need re-measuring.
- Best all-rounder; the obvious first extra world.

### 2. fantasy-world-map-topdown.png — proposed: Thalindor
- True top-down (flattest view along with v10).
- North: ice shelf. North-east: volcano plus offshore volcanic isle. East-center:
  blue crystal field. Center: purple grove and great tree, with a floating-isle
  chasm just south of center. West-center: desert with red canyons (desert is on
  the west here, unlike the live map). South: jungle and river delta. South-east:
  crescent isle. East: misty mountain isle. South-west: island archipelago.
- All 14 zone names fit, but several move sides: desert west, crystal east,
  Westwood becomes the big northern forest. Needs its own coordinates.
- Best pick for players who want a clean top-down read.

### 3. fantasy-world-map-v4.png — proposed: Pyravane
- 3/4 perspective, the boldest / most dramatic.
- North: ice peaks. North-east: the biggest volcano of any variant, dominating
  that corner, plus a small volcanic isle. East-center: purple grove spilling into
  a black void rift with floating isles — the map's signature feature, with no
  current zone name. Center-south: blue crystal field. West: desert and red
  canyons. Center: large inland lake. South: jungle and river delta. South-east:
  crescent isle. East: misty mountain isle.
- 13 of 14 zone names fit; add "The Hollow Rift" (proposal) for the void rift.
  "The Shattered Bay" fits the central lake poorly — consider "Stillwater Lake"
  there instead and drop Shattered Bay for this world.
- Best pick for a darker / high-stakes campaign feel.

### 4. fantasy-world-map-v5.png — proposed: Sylvaris
- 3/4 perspective, the greenest — jungle dominates.
- North: ice peaks. North-east: small volcano plus offshore volcanic isle.
  East-center: purple grove. Center-east: red-canyon desert (smaller than on
  other maps). Center: great tree. South-center: savanna. South: jungle, river
  delta, palm crescent isle south-east. South-west: waterfall isles. East: misty
  mountain isle.
- All 14 zone names fit; the desert ("Ember Wastes") is a smaller red-canyon
  pocket rather than a dune sea, which still reads fine.
- Best pick for a jungle / exploration campaign.

### 5. fantasy-world-map-v6.png — proposed: Caelumere
- True top-down.
- North-west and north: ice isle and ice shelf. North-east: volcano plus offshore
  volcanic isle. North-east-center: purple grove. West-center: desert with red
  canyons. Center: large inland lake ("Stillwater Lake" fits well here). East-center:
  grey blighted land with purple crystals — no current zone name (proposal:
  "The Ashen Scar"). South: jungle, savanna, river delta. South-east: crescent
  isle. South: snowy mountain isles (unique to this variant). East: misty isle.
- 13 of 14 zone names fit; add "The Ashen Scar" (proposal) for the blight.
- Best pick for a lake / seafaring campaign; the only one with snowy southern isles.

### 6. fantasy-world-map-v10.png — proposed: Kharadune
- Flat top-down, the most muted / painterly, least detailed.
- North: low ice peaks. North-east: volcano plus offshore volcanic isle.
  East-center: a vast desert with canyons — the largest desert of any variant.
  West: small purple grove and a dead-tree blight. Center: mountain spine with a
  river running south to a delta. South: jungle. South-east: crescent isle.
  East: misty mountain isle.
- All 14 zone names fit, but "The Frostpeaks" is a stretch — the north is low
  hills, not great peaks. Either keep the name for consistency or rename it for
  this world (proposal: "The Pale Hills").
- Best pick for a desert / frontier campaign; also the easiest to read at small size.

### 7. 5b5c66cb-8b7d-438b-855a-b42cd1cf0746.png — proposed: Isilmere
- 3/4 perspective, the most island-heavy.
- North-center: ice peaks. East: volcano range plus offshore volcanic isle.
  North-west-center: purple crystal peaks. East-center: teal-blue forest
  (unique color among the seven). South-west-center: desert with red mesas.
  Center: savanna. South: jungle and river delta. West: a large island
  archipelago. South: scattered isles.
- All 14 zone names fit; the archipelago west makes "The West Isles" a bigger
  feature here than on any other map.
- Needs a human-friendly file name before shipping (proposal:
  `fantasy-world-map-v7.png`, matching the family naming).
- Best pick for an island-hopping / pirate campaign.

## What adding them takes (done in v285)

1. ~~Nathan approves / renames the 7 proposed world names.~~ Shipped as named above; Valenor named as the primary.
2. ~~Optimize each PNG to WebP and place in `assets/` (or a `world-maps/` folder).~~ Done: `assets/world-maps/*.webp`, quality 80, 422–595 KB each.
3. ~~Add a world-map picker to campaign/story creation (currently the map list has one world map, "Quest Table map" / `assets/world-map.jpg`).~~ Done: picker in the Story Creator (Basics, stored in `fields.world_map`, no table change), in the start review for own and shared stories, and a DM-only switcher on the Maps tab for campaigns already running.
4. ~~Measure region-label coordinates per map (the 14 names reuse, positions don't). Two new zone names needed only if v4 and v6 ship (Hollow Rift, Ashen Scar).~~ Done: `WORLD_MAP_REGIONS` in `app.js`, measured per map from the images; Hollow Rift on Pyravane, Ashen Scar on Caelumere, Pale Hills instead of Frostpeaks on Kharadune. Valenor keeps its original coordinates and its baked regions overlay; the new worlds draw visible region-name chips on their own map art (they have no baked labels).
5. ~~Existing stories/campaigns keep the current live map as their world unless the DM switches it — do not re-point anything automatically.~~ Done: `ensureCampaignWorldMap` only inserts a world-map row when a new campaign has none, and the Maps tab switcher only adds a world's map, never removes or re-points one.

Caveats (v285): region coordinates were measured by eye from the map images (percent positions), not pixel-surveyed — a label may sit slightly off its feature on some worlds. A region picked on one world and then viewed on another shows a note instead of a wrong ring, and keeps its name in the section list so it is not wiped. The starter-campaign start path has no world picker (it starts on whatever the starter brings); the DM can switch its world from the Maps tab afterwards.
