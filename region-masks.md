# Region masks — traced zone shapes for the Story Creator map

Nathan is tracing the zones in his Photoshop-like app so each region is a
real shape instead of a circle plotted at a centre point (2026-12-08).
The app now supports one **filled mask per region per world** (v339):
when a region has a mask, picking it (or hovering it) **fills the traced
area** in gold instead of drawing a ring. Without a mask it falls back
to the large gold ring, exactly as before. Nothing is invented here —
all masks are empty until Nathan's traced files land.

## What to send

**Valenor is done (v342, 2026-12-08).** Nathan sent one picture of
the default map with all zones coloured in
(`workspace/user/media_library/image/generated-image__3.jpg`) and all
14 Valenor regions were traced from it by colour into
`WORLD_MAP_REGION_MASKS` — 534 points total. Colour mapping: red =
The Frostpeaks, yellow = The Dragon's Spine, slate-blue = Stillwater
Lake, orange = The Ember Wastes, dark green = The Westwood, magenta =
The Amethyst Grove, salmon = The Shattered Bay, cyan = Mirror Lake,
bright green = The Verdant Wilds, blue = the five island regions, one
polygon each (Frost Isle, Cinder Isle, West Isles, East Isle, South
Isle). Zoning file (source of truth): `region-masks-valenor.json`.

**Kharadune is done (v344, 2026-12-08).** Nathan sent one picture
of Kharadune with all zones coloured in
(`workspace/user/media_library/image/Kharadune.jpg`) and all 14
Kharadune regions were traced from it by colour into
`WORLD_MAP_REGION_MASKS` — 373 points total. Colour mapping: red =
The Pale Hills, yellow = Mirror Lake, magenta = The Dragon's Spine,
orange = The Ember Wastes, bright green = The Westwood, cyan = The
Amethyst Grove, slate-blue = The Shattered Bay, dark green = The
Verdant Wilds, blue = Stillwater Lake (the bottom-centre bay) plus
the five island regions, one polygon each (Frost Isle, Cinder Isle,
West Isles, East Isle, South Isle). Zoning file (source of truth):
`region-masks-kharadune.json`. One extra painted shape was NOT
loaded: an olive-green (96,169,52) north-central hill belt,
x37.9–73.4, y10.7–34.3, between The Pale Hills, The Dragon's Spine,
Mirror Lake and The Ember Wastes — no Kharadune region centre falls
inside it, so it was left out rather than guessed into a region.
Ask Nathan which region it belongs to, or whether it needs a new
name. The other six worlds still have no masks and fall back to the
ring until Nathan traces them the same way.

For the other worlds, any ONE of these per region is enough. Send
them for one world at a time; the same region name sits in a
different place on each of the other seven worlds, so those need
their own traces.

### Option A (easiest): a list of points — JSON

One traced zone = a list of `[x, y]` points in **percent of the map
image** (x 0–100 left to right, y 0–100 top to bottom), traced
clockwise around the zone. The polygon closes itself, so the last
point does not need to repeat the first. 8–40 points per zone is
plenty — trace the coastline / border, not every pixel.

Example (Cinder Isle on Valenor):

```json
{
  "world": "valenor",
  "region": "region:cinder-isle",
  "points": [[88, 10], [95, 12], [97, 18], [93, 24], [88, 20], [86, 14]]
}
```

Send one such block per region, or one JSON file with all of them.

### Option B: an SVG path

A path in the same percent space (`viewBox="0 0 100 100"`), e.g.
`M 88,10 L 95,12 L 97,18 L 93,24 L 88,20 L 86,14 Z`. Or a path in
the map's pixel space — just say which size it is (Valenor is
1421×947, the other worlds are 1536×1024).

### Option C: a mask image

One PNG per region, the **same pixel size as the map image**
(Valenor 1421×947; other worlds 1536×1024), with the zone in white
and everything else black (or transparent outside, white zone).
That is what most tracing apps export directly as a mask.

### Option D: the traced file as-is

Send the file from the tracing app itself (PSD, or a PNG with one
layer per zone) and the points will be pulled out of it here.

## Rules for a good mask

- **A filled shape, not an outline stroke.** The highlight fills the
  traced area; a thin outline alone would trace nothing to fill.
- One mask per region, per world. Region names are the 14 from the
  Story Creator map: Frost Isle, The Frostpeaks, Cinder Isle,
  The Westwood, Stillwater Lake, The Amethyst Grove,
  The Dragon's Spine, The East Isle, The West Isles,
  The Ember Wastes, The Shattered Bay, Mirror Lake,
  The Verdant Wilds, The South Isle. (Pyravane also has
  The Hollow Rift, Caelumere has The Ashen Scar, Kharadune has
  The Pale Hills instead of The Frostpeaks.)
- Trace the zone as it looks on the map image, hugging the real
  border (coastline, mountain edge, forest edge) — that is the
  whole point of tracing instead of a circle.
- Zones may touch or overlap a little at shared borders; the
  highlight is translucent, so a small overlap still reads fine.

## Where masks live in the code

`WORLD_MAP_REGION_MASKS` in `app.js` (near `WORLD_MAP_REGIONS`):
one entry per world, one polygon per region id. `storyRegionHighlightSvg()`
draws the mask as a filled gold polygon when one exists, else the
large ring. The picked region's name chip sits at the mask's
centroid. No mask data is invented — Valenor's 14 are traced from
Nathan's 2026-12-08 image (see above); the other worlds' tables are
still all empty `{}` until he traces them.
