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
name.

**Aethoria is PARTLY done (v364, 2026-12-09).** Nathan sent one
picture of Aethoria with all zones coloured in
(`workspace/user/media_library/image/Aethoria.jpg`). Unlike
Valenor and Kharadune, this painting does not line up one shape
to one region centre, so only the **8 regions with exactly one
centre in exactly one shape** were loaded into
`WORLD_MAP_REGION_MASKS` — 321 points total. Colour mapping:
bright blue (0,48,255) = the three island regions with a centre
in them, one polygon each (Frost Isle, Cinder Isle, The West
Isles); red = The Frostpeaks; yellow = The Westwood; magenta =
The Amethyst Grove; dark green = The Verdant Wilds; olive-green
(south-east mainland) = Mirror Lake. Zoning file (source of
truth): `region-masks-aethoria.json`. NOT loaded, all listed
under `"unmapped"` in that file with their traced points kept,
for Nathan to name, assign, or split:

- The **purple** shape (centre-south) holds TWO centres:
  Stillwater Lake and The Dragon's Spine. One shape was not
  loaded as two regions, and it was not split — splitting would
  invent a border Nathan did not draw.
- The **orange** shape (east) holds TWO centres: The Ember
  Wastes and The East Isle. Same treatment, same reason.
- Seven shapes hold **no** centre: the pure-blue (0,0,254)
  north-centre mainland shape (with a second lobe at the
  north-east joined by a thin neck), the cyan shape on the west
  coast (the floating sky-isles area), the bright-green shape at
  the centre (the great tree area), the flat grey shape
  (centre-east), an olive-green shape (north-east, the same
  situation as Kharadune's olive shape), the bright-blue
  crescent island in the eastern sea, and the bright-blue island
  in the southern sea.
- Two regions have **no painted shape at their centre at all**:
  The Shattered Bay (18,68 — shoreline at the north-west tip of
  the Verdant Wilds landmass, open water) and The South Isle
  (70,90 — open sea just south of the Mirror Lake mainland).
  Neither was assumed to be one of the unassigned blue island
  shapes.

**Isilmere is DONE (v365, completed v367, 2026-12-09).**
Nathan sent one picture of Isilmere with all zones coloured in
(`workspace/user/media_library/image/Isilmere.jpg`). Like
Aethoria, this painting does not line up one shape to one region
centre everywhere, so v365 loaded only the **12 regions with
exactly one centre in exactly one shape** into
`WORLD_MAP_REGION_MASKS` — 509 points. Colour mapping for those:
red = five island/coastal regions, one polygon each (The
Frostpeaks, The West Isles, Cinder Isle, The East Isle, The
South Isle); bright green = The Westwood and The Verdant Wilds;
grey = The Amethyst Grove; purple = The Dragon's Spine;
slate-blue = Stillwater Lake; orange = The Ember Wastes; blue =
The Shattered Bay. Zoning file (source of truth):
`region-masks-isilmere.json`.

The six remaining shapes were completed in **v367** under
Nathan's ruling of 2026-12-09: "Give them new names if you have
to", named by comparing each shape to the land it covers on the
clean map art (Nathan also confirmed the olive shape was
painted mostly over swamp land). Isilmere now has **18 regions,
every one with a traced mask — 763 points total**:

- The **dark-green** shape (north-east), which held TWO old
  centres (Frost Isle and Mirror Lake), is ONE new region:
  **The Frostwood** — on the clean art it covers the snowy
  northern forest (the Frost Isle centre sits on its icy
  north-east coast, the Mirror Lake centre on its forested
  hills). **Frost Isle and Mirror Lake are retired as Isilmere
  region names** (Isilmere only; other worlds keep theirs).
- The **purple enclave** inside the grey Amethyst Grove shape
  is its own region: **The Amethyst Heart** — on the art it
  covers the purple amethyst crystal cluster in the mountain
  valley at the grove's heart.
- The **pale-yellow** centre shape is **The Golden Plains**
  (golden open plains crossed by the river south of Stillwater
  Lake).
- The **cyan** centre-south belt is **The Sunlit Savanna**
  (open savanna with scattered flat-top trees).
- The **olive-green** southern mainland is **The Murkwater
  Swamp** (the southern wetlands and channels; Nathan's swamp
  call).
- The **red island** in the south-western sea is **The Lone
  Isle** (a single lone hilly island).

Each new region's centre is the centroid of its traced shape
(verified inside the shape), in Isilmere's `worldRegions` list,
so the Story Creator picker and the auto-placer use the same
18 names as the masks.

**Pyravane is PARTLY done (v366, 2026-12-09).** Nathan sent one
picture of Pyravane with all zones coloured in
(`workspace/user/media_library/image/Pyravane.jpg`). Like
Aethoria and Isilmere, this painting does not line up one shape
to one region centre everywhere, so only the **11 regions with
exactly one centre in exactly one shape** were loaded into
`WORLD_MAP_REGION_MASKS` — 643 points total. Colour mapping:
red = four island regions, one polygon each (Frost Isle, Cinder
Isle, The East Isle, The West Isles); cyan (north) = The
Frostpeaks; salmon = The Westwood; orange = The Ember Wastes;
magenta = The Amethyst Grove; purple = The Hollow Rift; dark
green = The Verdant Wilds; olive-green = Mirror Lake. Zoning
file (source of truth): `region-masks-pyravane.json`. NOT
loaded, all listed under `"unmapped"` in that file with their
traced points kept, for Nathan to name, assign, or split:

- The **blue** shape (centre) holds TWO centres: Stillwater
  Lake and The Dragon's Spine. One shape was not loaded as two
  regions, and it was not split — splitting would invent a
  border Nathan did not draw.
- Five shapes hold **no** centre: the yellow shape in the
  north-east (the volcano corner), the yellow strip down the
  western side (The Westwood centre falls in the salmon shape
  and The Ember Wastes centre in the orange shape beside it),
  the small cyan shape at the centre-south (The Dragon's Spine
  centre falls just west of it, inside the blue shape), the
  grey shape at the centre-east, and the red crescent island
  in the south-eastern sea.
- Two regions have **no painted shape at their centre at
  all**: The Shattered Bay (6,68 — open water just off the
  western shore of the orange Ember Wastes shape) and The
  South Isle (89,78 — open water in the bay of the red
  crescent island; the crescent was not assumed to be The
  South Isle even though it is the only unassigned island
  shape in that sea).

**Caelumere is PARTLY done (v367, 2026-12-09).** Nathan sent one
picture of Caelumere with all zones coloured in
(`workspace/user/media_library/image/Caelumere.jpg`). Like
Aethoria, Isilmere and Pyravane, this painting does not line up
one shape to one region centre everywhere, so only the **10
regions with exactly one centre in exactly one shape** were
loaded into `WORLD_MAP_REGION_MASKS` — 658 points total. Colour
mapping: yellow = five regions, one polygon each (Frost Isle,
Cinder Isle, The East Isle, The West Isles, The Shattered Bay —
the long western strip and spiral); cyan = The Frostpeaks;
red = The Westwood; bright green = Mirror Lake; orange = The
Verdant Wilds (the southern mainland shape); grey = The Ashen
Scar. Zoning file (source of truth):
`region-masks-caelumere.json`. One tracing note: the grey
Ashen Scar shape's eastern edge feathers out into the sea
texture in thin tendrils, so its loaded polygon follows the
solid painted body, not every tendril. NOT loaded, all listed
under `"unmapped"` in that file with their traced points kept,
for Nathan to name, assign, or split:

- The **dark-green** shape (centre) holds TWO centres:
  Stillwater Lake and The Amethyst Grove. One shape was not
  loaded as two regions, and it was not split — splitting would
  invent a border Nathan did not draw.
- The **orange** shape (centre-west) holds TWO centres: The
  Ember Wastes and The Dragon's Spine. Same treatment, same
  reason. (The other orange shape, the southern mainland, held
  exactly one centre, The Verdant Wilds, and was loaded.)
- Five shapes hold **no** centre: the purple shape
  north-east of centre (The Amethyst Grove centre falls just
  south-west of it, inside the dark-green shape, about 1.4
  percent of the map width from its edge), the blue shape at
  the centre-north, the blue island in the southern sea, the
  small bright-green enclave at the centre-south (an enclave
  on the southern edge of the dark-green shape; the same
  bright green is Mirror Lake's colour on the western
  mainland), and the yellow crescent island in the
  south-eastern sea.
- One region has **no painted shape at its centre at all**:
  The South Isle (86,72 — open water in the bay of the yellow
  crescent island, about 1.1 percent of the map width from the
  nearest painted shore). The crescent was NOT assumed to be
  The South Isle, even though it is the only unassigned island
  shape in that sea.

**Thalindor is PARTLY done (v368, 2026-12-09).** Nathan sent
one picture of Thalindor with all zones coloured in
(`workspace/user/media_library/image/Thalindor.jpg`). Like
Aethoria, Isilmere, Pyravane and Caelumere, this painting does
not line up one shape to one region centre everywhere, so only
the **11 regions with exactly one centre in exactly one shape**
were loaded into `WORLD_MAP_REGION_MASKS` — 298 points total.
Colour mapping: yellow = five regions, one polygon each (Frost
Isle, Cinder Isle, The East Isle, The West Isles, The South
Isle — the south-eastern crescent genuinely holds The South
Isle centre, unlike the crescents on Aethoria, Pyravane and
Caelumere); red = The Frostpeaks (the northern strip) and
Stillwater Lake (the centre-south shape); dark green = The
Westwood; purple = The Amethyst Grove; grey = The Dragon's
Spine; orange = The Ember Wastes. Zoning file (source of
truth): `region-masks-thalindor.json`. One tracing note: the
grey Dragon's Spine polygon follows the shape's solid painted
body; the colour alone also catches grey sea-cliff texture
tendrils down the east coast, which were excluded by interior
flatness, the same method as Isilmere. NOT loaded, all listed
under `"unmapped"` in that file with their traced points kept,
for Nathan to name, assign, or split:

- The **bright green** southern mainland shape holds TWO
  centres: Mirror Lake and The Verdant Wilds. One shape was
  not loaded as two regions, and it was not split — splitting
  would invent a border Nathan did not draw.
- Three shapes hold **no** centre: the cyan round shape at
  the centre (ringed by The Westwood's dark green shape), the
  blue shape at the centre-east, and the olive-green mainland
  shape at the south-east (The Verdant Wilds centre falls in
  the bright green shape about 4.5 percent of the map width
  west of the olive shape's edge at that height — the same
  situation as the unmapped olive shapes on Kharadune and
  Aethoria).
- One region has **no painted shape at its centre at all**:
  The Shattered Bay (16,68 — open water in the channel
  between the orange Ember Wastes mainland and the yellow
  West Isles island, about 1.7 percent of the map width from
  the nearest painted shore). It was not assumed to be either
  neighbouring shape.
- Two loaded centres sit right at their shape's edge:
  Stillwater Lake's centre pixel is the red paint itself,
  just inside the red centre-south shape's southern edge, and
  The South Isle's centre pixel is the yellow paint itself,
  just inside the crescent's inner edge.

The one remaining world (Sylvaris) still has no masks and
falls back to the ring until Nathan traces it the same way.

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
centroid. No mask data is invented — Valenor's 14 and
Kharadune's 14 are traced from Nathan's 2026-12-08 images,
Aethoria's 8, Isilmere's 18, Pyravane's 11, Caelumere's
10 and Thalindor's 11 from his 2026-12-09 images (see above);
Sylvaris's table is still empty `{}`
until he traces it.
