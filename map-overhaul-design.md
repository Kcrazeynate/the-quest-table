# Map overhaul — design and batch plan

Status: DESIGN ONLY, no code changed. Written 2026-12-16; amended the same night
(~23:23 PT) with the character-memory layer Nathan approved — see governing
direction 8 and the memory subsections under Character knowledge. Source: the map review
(`~/workspace/dnd-hub/map-review-2026-12-16/REPORT.md`, fix-batch item 122, run against live
v482) and Nathan's ruling 2026-12-16 ~23:05 PT — "I want all this": all 18 findings approved
in scope, in the review's suggested order, governed by his directions on findings 1–7
(recorded in `~/memory/topics/quest-table-design.md`). Builds remain report-first, launches
on Nathan's Go, one launch at a time.

## Governing directions (Nathan, 2026-12-16)

1. **Knowledge starts with characters, not tables.** A travelled character (his example:
   Milo) legitimately brings the places they know in a world; an untravelled one (Borg)
   starts fresh. Discoveries made together become that campaign party's shared knowledge.
   A new table must not erase a travelled character's knowledge, and the table a user
   happens to be sitting at must never donate its explored world to a new campaign.
2. **A direct party-move control on the map** for human-run games — the human companion to
   fix-batch 121 (the AI DM location effect, already building inside AI DM Phase 3).
3. **Video-game fog and travel.** Quest objective markers show through fog as their own
   layer; fog lifts when the party arrives and along the path they actually travelled;
   routes are tracked by coordinates. Terrain rules: mountains slow travel, lakes are
   impassable without a boat (route around), cliffs are impassable (route around),
   rivers can be crossed.
4. **Fullscreen controls safe-area fix is an easy first fix.**
5. **Realtime updates must be efficient and incremental**, preserving fine placement and
   control feel — no full rebuilds that wipe pan/zoom/measure/tooltip/brush state.
6. **Measurement scale is shared canonical map data** (distance per grid square stored
   with the map), not a per-device setting. Zoom stays per-device.
7. **More generated area-map variety** via the prior generator/blueprint approach;
   templates stay generic, instances bind per campaign/table — no global hard-coded
   named locations.
8. **Character memory governs what travels, never what the party knows at home**
   (approved 2026-12-16 ~23:23 PT). A character's stats and training decide how much
   of a world they *carry* into another campaign or table — portable memory. Inside
   a campaign, the shared party map records where the party has been, full stop:
   nobody forgets the adventure they are currently playing. Memory is never erased:
   what falls out of a character's carried set fades to half-remembered instead of
   vanishing, recent and repeated visits hold memory up, going back refreshes it,
   and even the lowest-stat character keeps a floor that leaves them fully playable
   solo.

## Data model — the new pieces

Everything below extends the existing tables (`maps`, `map_cells` on a 48×32 grid,
`map_markers`, `party_locations`); nothing replaces them. All SQL ships as idempotent
migrations in the owning batch, rehearsed on the clone first, per standing practice.

### Character knowledge (finding 1)

Knowledge has to survive marker rows being per-campaign copies, so it keys on the
**world + place identity**, never on a marker id from another campaign.

- `character_map_knowledge` — one row per character per world:
  `character_id`, `world_key` (the map's world name, normalised — the same identity the
  catalogue worlds already use), `known_places` (jsonb array of
  `{label, x, y, kind, memory_state, last_visited, visit_count, learned_via}` — place
  identity is the normalised label, coordinates as a sanity check; the four memory
  fields are the character-memory layer, below), `revealed_cells` (jsonb array of
  `[x, y]` pairs the character has seen uncovered), `updated_at`.
- **Seeding is materialised, not live-joined.** At campaign start (and when a character
  joins a campaign mid-stream, with a DM confirm), the union of the seated characters'
  knowledge for that world is written into the campaign's own map state: matching
  story/catalogue places become markers flagged visited, known places not in the story
  are added as ordinary markers, and known cells are written revealed. From then on the
  campaign's map is self-contained — if a character leaves, the party keeps what it
  learned together (direction 1, second half).
- **Write-back is continuous.** Whenever a campaign reveals cells or a marker becomes
  visited, the same write also updates the knowledge rows of the player characters
  currently seated in that campaign. DM-run companions have no character rows; they
  neither bring nor take knowledge (stated limit, not a bug).
- A character who has never been in a world has no row — Borg's Emberford starts
  covered with only the story's own unvisited places, exactly as Nathan described.

#### Character memory: full, faded, and never gone (direction 8)

Each known place carries a `memory_state` — `full` or `faded` — plus the fields the
ranking runs on: `last_visited` (date of the most recent visit), `visit_count`, and
`learned_via` (`visited`, `campaign` for places discovered with a party, or `told`
for places only heard about). Being told about a place can raise it to `faded`,
never to `full` — only going there does that.

- **What memory governs is portability only.** The capacity and ranking below run
  over `character_map_knowledge` — what a character carries between campaigns and
  tables. They never touch a live campaign's own map state: inside a campaign the
  party map is complete (direction 8), so a demotion in a character's carried set
  can never un-reveal a square or un-visit a place in a campaign underway.
- **Capacity** is computed from the character sheet: memory points from ability
  modifiers plus relevant proficiencies and features (Survival and History
  proficiency, cartographer's tools, and their like — defaults below). Places cost
  points by kind: major settlements and minor landmarks are cheap, dungeons and
  hidden places dearer. **Essentials never count and never fade**: the character's
  current location, home/base, the last safe settlement they rested in, and active
  quest objectives.
- **Ranking** decides what stays `full` when a character is over capacity. It
  weighs, in order: essentials (exempt), story/quest importance, **recency**
  (`last_visited`), **frequency** (`visit_count`), and stat/skill affinity (a
  Survival-trained character holds routes, trails, and natural landmarks longer;
  a History-trained one holds settlements and ruins). The lowest-ranked places
  over capacity demote to `faded` — name and approximate area still known, but no
  exact pin precision and no revealed route. Nothing is ever deleted for capacity.
- **Revisiting refreshes.** Any visit sets `memory_state` back to `full`, updates
  `last_visited`, and increments `visit_count` — for every seated character, via
  the same write-back that records the visit. A faded place is always still on
  the map as a vague marker, so a character can navigate back to refresh it; the
  system can never strand anyone away from a place they half-remember.
- **Where the computation lives:** one routine, `computeMapMemory(character)`,
  reading the character row (ability scores, proficiencies, features), run at
  exactly two moments — materialisation (Batch A: campaign start / mid-campaign
  join) and the write-back ranking pass after a visit. All knowledge writes flow
  through those client paths, so one routine is the seam; the AI DM function
  never recomputes capacity, it only reads the stored `memory_state`.
- **Materialisation with memory (Batch A):** a place materialises exactly
  (visited marker, revealed cells, revealed route) only if at least one seated
  character holds it `full`. If the best any seated character holds is `faded`,
  it materialises as a faded marker — approximate position, no cells revealed, no
  route — layered with the campaign's own party knowledge, which always wins
  where the party has actually been in this campaign.
- **One shared map, memory shown (Batch D rendering, Batch H legend):** there
  are no per-player maps. A place renders as a solid pin when the party knows it
  well (campaign knowledge, or any seated character's `full` memory) and as a
  faded pin when the best memory of it is `faded`. The tooltip says so in plain
  words and names the rememberer: "Milo remembers this place well." / "Milo
  half-remembers this — somewhere near here." Faded pins are a second sanctioned
  sight through fog, weaker than objectives: they show an approximate area only,
  never the terrain or the places around it.
- **Solo floor:** effective capacity never drops below the floor in the defaults,
  whatever a character's modifiers say — and between the floor, the exempt
  essentials, and faded markers that never disappear, a solo character with the
  worst stats in the world can always find their way back to anywhere they have
  ever been. Unplayable-by-forgetting is a designed-out failure mode.
- **What the AI DM may claim:** for a `full` place, normal knowledge — it can
  give directions and treat the place as known. For a `faded` place, only
  half-knowledge colour: "Borg half-remembers a ruin somewhere north of the
  river" — no exact directions, distances, or routes, and never narrating the
  place as visited or precisely located. For a place nobody holds at all, the AI
  treats it as unknown (rumours and NPC directions can raise it to `faded` via
  `learned_via: told`, which is the honest way new half-knowledge arrives).

### Campaign party knowledge (findings 1, 2, 14, 15)

The campaign's own `map_cells` / `map_markers` / `party_locations` remain the party's
shared record — that part of today's model is right. Changes:

- `party_locations` gains nullable `map_id`, `x`, `y`, and `route_id`; `marker_id` and
  `log_id` become nullable. A location can now be a coordinate on a map (not only a
  marker), written by the map itself (not only by a log entry). Existing rows backfill
  `map_id` from their marker's map.
- One writer core: a single `recordPartyLocation()` path used by the log form, the new
  map party-move control (finding 2), the AI DM effect (item 121), and the travel
  system (finding 3). It writes the location row, flags the destination marker visited,
  reveals the arrival area, and writes back character knowledge. Four callers, one
  behaviour — this is the seam that keeps 121, finding 2, and finding 3 from drifting
  into three different ideas of "where the party is."

### Objective markers (finding 3)

- `map_objectives` — `campaign_id`, `map_id`, nullable `marker_id`, nullable `x`/`y`
  (an objective can point at a place or at bare coordinates), `label`, nullable
  `quest_ref` (free-text quest name for now; a real quest foreign key is out of scope),
  `active` boolean, `created_by`, `created_at`. Set by the DM (tap a place → "Set as
  objective") and, later, by the AI DM when it assigns a destination — the AI writer
  rides the same table, no second mechanism.
- Rendered in their **own layer above the fog**, using the existing gold quest-ring
  visual language, pin + label always visible to players. Objectives are the one
  sanctioned exception to fog gating (below).

### Fog gating (finding 3)

- Player rendering: a marker whose square is unrevealed renders as nothing (not even a
  dot) — the labelled atlas is the defect being fixed. DM view unchanged (DM sees all,
  as with fog itself). Objective markers exempt (above). The party banner exempt
  (it sits on revealed ground by construction). Faded-memory markers exempt in
  their weaker form (direction 8): an approximate pin only, no terrain, no
  neighbouring places.
- `autoPlaceStoryMarkers()` stops pre-revealing its 3×3 patches for unvisited places.
  A place's patch is revealed when the party arrives (via `recordPartyLocation`) or
  when a character who knows it seeds the campaign.

### Routes, terrain, and travel (finding 3)

- **Terrain** lives on the map, not on cells: `maps.terrain` — a single text value of
  48×32 = 1,536 characters, one code per square, row-major. Codes: `.` open ground,
  `M` mountain, `W` lake/deep water, `C` cliff, `R` river. One row per map, one read
  per map load, no 1,536-row table. Unpainted maps are all `.` — terrain is opt-in
  geography, and an unpainted square is open ground.
- Terrain is painted by the DM with a terrain mode on the existing fog brush (same
  tool, second paintbox). Nothing auto-derives terrain from the artwork in v1.
- **Pathfinding** is client-side A* over the 48×32 grid (1,536 nodes — trivial).
  Costs per square entered: open 1, river 2, mountain 3, lake impassable (cost 1 when
  the party has a boat), cliff impassable always. Travel time = path cost in squares ×
  miles per square (finding 6's shared scale) ÷ party pace.
- `party_routes` — `campaign_id`, `map_id`, `from_x/y`, `to_x/y`, `path` (jsonb array
  of `[x, y]`), `cost`, `travel_hours`, `source` (`dm` / `ai` / `log`), `created_at`.
  A route is written when the party actually travels (a party-move to a different
  square), not when someone measures. The travelled path is drawn on the map
  (a faint line layer) and its squares are revealed.
- **Reveal rule:** travelling reveals every square within radius 1 of the path
  (a 3×3 brush along the route — the same footprint auto-placement used to give away
  for free), plus radius 1 around the destination.
- The measure tool reuses the same cost model when both points are set and terrain
  exists: it reports straight-line distance (as today) and, when a route exists,
  route distance + travel time. Measuring never writes a route.

### Shared scale (finding 6)

- `maps.miles_per_square` numeric, default 12 (today's default). DM edits it in the
  map's settings row; every client reads it. The `hub-map-scale` localStorage key is
  retired (read once at migration time by nothing — devices simply start following
  the map; a DM who had a custom scale re-enters it once, on the map, for everyone).
  The area view's scale line reads the same field. Zoom remains per-device view state.

### Area maps: template / instance split (finding 7)

- `area_map_templates` — `id`, `name` (generic: "Walled town", "Forest road camp"),
  `tier` (Village/Town/City/Other), `image_url`, `cols`, `rows`, `source`
  (`builtin` / `generated` / `uploaded`), `created_at`. The 30 settlement stand-ins
  and any future generated art live here, nameless as places.
- `area_map_instances` — `campaign_id`, `marker_id`, `template_id` (nullable when a
  one-off image is used), `image_url` (the effective image), `cols`, `rows`. Grid
  dimensions live on the instance — `areaGridFor()` reads data, never a constant.
- The couples campaign's six hand-made maps become instances bound to their own
  markers by a one-off data migration (they keep working, they just stop being a
  global catalogue). `AREA_MAP_OPTIONS` is deleted. The log form's area picker lists
  the campaign's own places that have area maps.
- **Variety production** is a step inside the area-map batch, not this design: a run
  of the prior blueprint/generator approach producing additional generic templates
  (more settlement variants per tier, plus cave/ruin/forest/coast interiors), each
  registered as a template row. Coverage beats uniqueness (Nathan's standing ruling
  from the settlement build): repeats across different tables are fine; the same
  settlement always gets the same template (stable per-place pick, as today).

### Map row additions (findings 9, 13, 16)

- `maps.miles_per_square` (above), `maps.terrain` (above), `maps.image_aspect`
  numeric (width ÷ height, measured client-side when an image is set; null → 3:2
  fallback). Rename/re-image/delete are plain updates/deletes on the row — the
  client paths simply don't exist yet.
- Last-viewed map per campaign is a **device view preference** and stays in
  localStorage (`hub-map-last-<campaign_id>`) — unlike scale, it is legitimately
  personal. Fallback: the story's `world_map`, then the first map.

## Defaults chosen for open details (Nathan can override any)

- **Boat:** a campaign transport toggle, "Party has a boat," DM-set on the Maps tab,
  stored on the campaign. Default off. The AI DM does not auto-grant one in v1 —
  if the story gives the party a boat, the DM flips the toggle (one tap, named in
  the travel report). A boat makes lake squares cost 1; without one they are
  impassable and routes go around.
- **Mountain factor:** a mountain square costs **3×** an open square (the party
  moves at one-third pace through it). Cliffs are impassable at any cost in v1
  (no climbing rule). River squares cost 2 (crossable, a slight slow — wading/
  fording), per "rivers are fine to cross."
- **Reveal radius:** **1 square** around the travelled path and around an arrival
  (3×3 footprint), matching the patch size the site already uses.
- **Party pace for travel-time display:** 24 miles/day (standard normal overland
  pace). It only feeds the displayed estimate; nothing enforces it.
- **Objective marker content:** pin + place label visible through fog (that is
  what "mark where they need to go" means in a video game); the terrain and any
  other places around it stay hidden.
- **Marker delete while the party stands there:** allowed after a warning that
  names the place and says the party is there; the party's current location falls
  back to the most recent remaining location row, and the deletion is written to
  the campaign log so the fall-back is never silent.
- **Mid-campaign character join:** their knowledge merge is offered, not forced —
  the DM confirms "Add what <character> knows of this world?" once, at seating.
- **Memory capacity (direction 8):** memory points = 8 + Intelligence modifier +
  Wisdom modifier, **floored at 8 points** whatever the modifiers say (the solo
  floor), +2 each for Survival proficiency, History proficiency, and cartographer's
  tools proficiency. Place costs: settlement 1, minor landmark 1, other place 2,
  dungeon or hidden place 3. Essentials (current location, home/base, last safe
  settlement, active objectives) cost nothing and never fade. These numbers are a
  starting tune, not a balance verdict — the rehearsal pass in Batch A includes a
  worked example on Milo's and Borg's real sheets so Nathan sees the counts before
  anything ships.
- **Memory traits:** a character with Keen Mind holds everything seen in the last
  30 days at `full` regardless of capacity (the feat's own terms). A character
  with an Outlander-style map-memory background feature gets +4 points and their
  travelled routes never fade. Traits are detected by name match against the
  character's features/background text, with a DM-settable override flag on the
  character row for the cases the text match misses — a missed trait costs a
  smaller carry set, never a broken one.
- **Faded rendering:** a faded place shows as a translucent pin at its square
  with no label precision beyond its name — "approximate area" in v1 means the
  right square, uncertain footing: no revealed cells, no route line, and the
  tooltip's "somewhere near here" wording. (A coarser rendering — snapping the
  pin to a 3×3 block centre — is a one-line change if the exact square reads as
  too precise in rehearsal.)

## Per-finding fix shapes

**1. Cross-table world copy (Batch A).** `copyTableWorldState()` takes the new
campaign's own `party_id` explicitly at every call site (three start flows + the
`loadMaps()` heal, which is audited for the same ambient assumption and loses its
copy behaviour entirely if it cannot prove same-campaign provenance). What a fresh
campaign receives changes from "the sitting table's explored world" to: world
geography only (map row + catalogue/story places, all unvisited, all fogged) +
materialised character knowledge (above) + item 121's seeded starting location.
The Story Creator's merged marker view (`loadStoryMapMarkers`) stops stamping
"visited if visited on any row" across campaigns — visited is read per campaign.
**Consequence Nathan should see:** the Help line "Worlds stay explored… across
stories at the same table" is retired by his ruling — carry-over now travels with
characters, and the Help copy is rewritten in this batch to say so. The
character-memory layer (direction 8) is part of this batch's materialisation:
`computeMapMemory` runs here, full places materialise exactly, faded places
materialise as faded markers, and this batch's rehearsal carries the worked
capacity example from the defaults. **Emberford's
already-copied rows are a separate data decision**: Batch A's report will offer a
one-off reset (clear the foreign markers/visited/revealed squares, keep Borg's
campaign state) for his separate Go; nothing is cleaned silently.
Risks: start flows are also Phase 3 territory (see sequencing); the knowledge
materialisation must be idempotent (re-running a start/heal never duplicates
markers — match on normalised label + map).

**2. Party-move control (Batch C).** A "Party is here" action on a place's
tooltip and Places-list row (DM seat; in an AI DM campaign the AI writes its own
moves and the control remains available to the DM as an override). It calls
`recordPartyLocation()` — the same core item 121's AI effect calls — writing the
row, flagging visited, revealing the arrival radius, and (Batch D) recording the
route from the previous location. The log form keeps working as a writer; it
stops being the only one. Riders from the tidy-up list that share this seam:
finding 14 (picker and reads scoped to the current map, using `party_locations.
map_id`) and finding 15 (current area derives from the latest `party_locations`
row directly, not a 20-entry log scan) — both are a few lines inside this batch's
files, so they ride here instead of waiting for Batch J.

**3. Fog, objectives, travel (Batch D, two slices).** D1: fog gating for player
marker rendering + objectives table/layer + DM "Set as objective" + arrival/path
reveal using the *recorded straight route* (the squares between the previous and
new location, walked by the router in pass-through mode — no terrain yet). D1
also renders the memory layer's faded pins (direction 8): solid vs faded is a
rendering state computed from campaign knowledge + seated characters' stored
`memory_state`, with the naming tooltip — no new storage in this batch.
D2: terrain storage + DM terrain brush + A* costs + boat toggle + travel-time
display + measure-tool route readout. Splitting keeps the fog ruling (the visible
behaviour change) from waiting on the terrain tooling.
Risks: fog gating is the most player-visible change in the overhaul — D1's
rehearsal must include a player-view pass, not only DM view; objectives through
fog are Nathan's explicit exception, stated in the legend (Batch H) so players
read the gold ring as "where to go," not as a fog bug.

**4. Fullscreen safe area (Batch B).** The v476 capped-inset formula applied to
`.map-fs-controls`, `.lightbox-close`, `.area-fs-toggle`, and
`.area-popup .map-fs-controls`. Styles only. (Sequencing: this is the batch that
must wait for the plaque-frame button build — see below.)

**5. Incremental realtime (Batch E).** Cell DOM nodes become addressable by
coordinate and are updated in place from the realtime payload (class flip for a
revealed square, marker diff by id) instead of `loadMapView()`; bursts are
coalesced (~150 ms) so a brush stroke lands as one repaint; the fog canvas
redraws from state without touching the grid DOM. View state (scroll, zoom,
measure points, open tooltip, brush-in-progress) lives outside the render path
and is never reset by a remote event; a device ignores the echo of its own
in-flight brush writes. Area view: `combatants` events re-render tokens only;
`log_entries`/`party_locations` events update data without re-centring — the
area centres once per area, full stop. The `loadTableWorlds()` N+1 counting loop
folds into one aggregate query in the same batch.
Risks: this is the batch most likely to introduce subtle desync; its rehearsal
needs a two-client pass (DM paints on one, player watches on the other) — the
clone rehearsal harness has done multi-client before (Phase 2/3 pattern).

**6. Shared scale (Batch G).** `maps.miles_per_square` + DM edit in the map
settings row + all readers (measure tool, area scale line, Batch D travel math)
switched to the field. Small; deliberately scheduled after Batch D so travel
time ships against the shared field from day one rather than being reworked.

**7. Area maps as data (Batch I).** Template/instance tables, instance-bound
grid dimensions, campaign-scoped log picker, deletion of `AREA_MAP_OPTIONS`,
the six couples-campaign maps migrated to instances, and the generated-variety
production run (generic templates, registered as rows). The structural batch;
it gets its own build package and its own rehearsal (a table with a custom,
unlisted area image must get its true grid — the 14×14 fallback is the
regression test).

**8. Seed every campaign + role-aware empty state (Batch F).** Every
campaign-creation path (including Campaign Settings → Create campaign) runs the
same world-map seeding as the story flows, in the new campaign's own context
(Batch A's fixed path). Empty-state copy splits by role: players see "The DM
hasn't added a map yet"; the DM's add form gains a file-upload path alongside
the URL field (phone-first: nobody should have to paste an image URL on a
phone).

**9. Map management (Batch F).** DM controls on each map row: Rename,
Change image (URL or upload; measures and stores `image_aspect`), Remove —
small trash-can control, are-you-sure naming the map, and a state warning when
the map holds markers/revealed squares ("This map has 9 places and 113 explored
squares"), per the standing delete pattern. Removing the map the party stands
on is refused with a plain explanation (move the party first) — a map with a
live party location is the one destructive case with no safe fall-back.

**10. Legend + Help (Batch H).** A compact legend on the Maps tab (★ the party;
gold ring: objective — where the current quest points; number badge: places
inside this one; fog: places show once the party has seen the ground; faded
pin: a place someone in the party half-remembers) and a
Help paragraph covering chains and their three-tap cycle, the banner tap, and
the Follow picker. Generic copy throughout, per the standing rule.

**11. Follow + token tap (Batch H).** Token tap shows the token's details for
everyone (the read-only branch below the Edit gate becomes the player path;
Edit stays DM-only). Follow becomes real: when the followed token moves, the
area view re-centres on it — unless the viewer has panned since, which pauses
following and shows a small "Following paused — tap to resume" chip. (The
review's alternative — rename Follow to match the weaker behaviour — is NOT
built; Nathan's direction is that Follow should follow. Flagged in the report
section below as a deliberate non-build of that variant.)

**12. Marker editing (Batch J).** Label/kind editing in the Places list (Edit
list mode) with a proper kind picker (the 27 kinds as a select, not a freehand
prompt); delete confirm names the place; party-standing warning + log note +
location fall-back per the default above. The name-guesser (`apGuessKind`) is
restricted to known kinds, falling back to "Place" — a guessed non-kind never
reaches the row again.

**13. Default map on load (Batch J; may ride Batch F).** Last-viewed map per
campaign (device preference) → story `world_map` → first map. The Valenor-first
rule is deleted.

**14. Location picker scoping (rides Batch C).** See finding 2.

**15. Current-area derivation (rides Batch C).** See finding 2.

**16. Custom image aspect (Batch J).** Frame sizes to `maps.image_aspect`
(letterbox fit within the frame, grid overlay matched to the image's own
rectangle) instead of cover-cropping to 3:2. Catalogue worlds are 3:2 and are
unaffected.

**17. Settlement pins (Batch J).** Pins stay; their meaning is labelled —
each pin carries its compass wording ("toward the north-east") and the popup
gains one line: "Pins point the way from <settlement>; the list below is the
way in." The reviewed alternative of dropping the pins is NOT built (flagged
below): the pins are useful orientation once they're honest, and the list
already carries the precise path.

**18. Map sharing / deep link (Batch J, last slice).** A "Share this view"
action producing a link with campaign + map + place/coordinates in the URL;
opening it (as a signed-in member of that table — the link locates, it does
not grant access) opens the Maps tab centred on the spot, with the place's
tooltip open. Absent-not-defective in the review; included because Nathan
approved all 18.

**Minor notes from the review** are swept into Batch J: the stale `worldCoord`
comment, the kind-guesser restriction (with finding 12), the tooltip
coordinate readout (kept as-is for everyone — the code comment is corrected to
match the behaviour, since coordinates are what the travel system runs on).
The N+1 counting loop rides Batch E, not J.

## Batches and sequencing

Report order preserved: 1 → 4 → 2 → 3 → 5 → 8+9 → 6 → 10+11 → 7 → tidy-up.

| Batch | Findings | Scope in one line | Size |
|---|---|---|---|
| A | 1 | Campaign start seeds geography + character knowledge only; copy source fixed to the campaign's own party; Story Creator visited leak closed; Help carry-over copy rewritten | M |
| B | 4 | Capped safe-area inset on the four fullscreen map control rules | S |
| C | 2 (+14, 15 ride) | `recordPartyLocation()` core + "Party is here" control; location reads/picker map-scoped; current area from the latest location row | M |
| D1 | 3 (fog + objectives) | Player fog gating, objectives layer + DM set-objective, arrival/path reveal | M |
| D2 | 3 (travel) | Terrain storage + brush, A* routing with terrain costs, boat toggle, route records + path line, travel-time display | L |
| E | 5 | Incremental realtime rendering, view-state preservation, area no-recentre, N+1 fold-in | M |
| F | 8, 9 (13 may ride) | Seed a map on every creation path; role-aware empty state + image upload; rename/re-image/remove with the delete pattern | S–M |
| G | 6 | `miles_per_square` on the map row; all readers switched; per-device scale retired | S |
| H | 10, 11 | Legend + Help; token tap for everyone; real Follow with pan-pause | S |
| I | 7 | Area-map template/instance split, campaign-scoped picker, catalogue constant deleted, generated template variety run | L |
| J | 12–18 + minors | Marker editing, default-map rule, image aspect, settlement pin labels, deep link, comment/guesser clean-ups | M |

**In-flight coordination (read before starting any batch):**

- **AI DM Phase 3 (in flight)** owns the current client/SQL/function tree and
  contains item 121: the AI location effect and a seeded starting-location row
  at campaign start. Batch A touches the same start flows
  (`ensureCampaignWorldMap` call sites) and Batch C defines the writer core
  121's effect must call. **No map batch bases on the pre-Phase-3 tree.**
  Order of operations: Phase 3 lands (or at minimum its report is accepted) →
  Batch A rebases onto that tree and its start sequence becomes: geography →
  character knowledge → 121's starting location, in that order → Batch C
  refactors 121's writer and the log writer onto `recordPartyLocation()`
  (a refactor of shipped code, rehearsed as such). If Phase 3's shipped 121
  writer differs in shape from this design, Batch C's first job is to report
  the difference, not to silently fork a second writer.
- **Plaque-frame button build (in flight)** owns `styles.css`. Batch B is
  styles-only and **must rebase onto the plaque-frame tree** (or be folded into
  that build's next launch if Nathan prefers one trip). Any later batch
  touching `styles.css` (D1/D2 layers, H legend/chip) takes the then-live
  styles as its base, per the standing rebase discipline.
- Launches serialize as always: one `upload_hub.py` run at a time, each batch
  report-first with its own Go. Batches A–J are buildable in parallel only
  where their files don't overlap; in practice A → C → D is a chain (shared
  start/location code), B is independent once styles settle, E after D,
  F/G/H independent of each other, I and J last and independent of each other.

**Cross-batch risks, stated once:** (i) knowledge materialisation duplicates —
mitigated by label+map matching and an idempotency rehearsal case in Batch A;
(ii) fog gating (D1) will make familiar maps look emptier to players on day
one — that is the ruling working as intended, and Batch H's legend copy should
ideally land before or with D1 if Nathan wants players pre-taught (the batch
order puts H after D; flagged here so he can swap H earlier with one word);
(iii) terrain painting is DM labour — D2 ships the brush and the router, but
existing worlds stay all-open-ground until a DM paints them, so travel times
on unpainted maps equal today's straight-line behaviour (no silent change).

## Deliberately NOT built as reviewed (flagged, not dropped)

- **Finding 3's reviewed fix shape** (veil unrevealed markers to an unlabelled
  dot, nothing more) is superseded by Nathan's video-game direction: full
  suppression for ordinary places, a through-fog objective layer, and the
  travel/reveal system. Building the reviewed version first would be throwaway
  work; Batch D builds the ruled version.
- **Finding 11's rename-the-promise alternative** ("the map opens on…") is
  not built; Follow becomes real, with pan-pause.
- **Finding 17's drop-the-pins alternative** is not built; pins stay, labelled
  as directional.
- **Finding 1's data clean-up** (Emberford's copied rows) is not part of any
  build batch — it is a production data change offered in Batch A's report
  for Nathan's separate Go.
- Nothing else in the 18 is dropped, deferred beyond its batch, or reduced
  in scope.
