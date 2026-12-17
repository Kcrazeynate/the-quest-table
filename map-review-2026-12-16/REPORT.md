# Map review — 2026-12-16 (against live v482)

Nathan's direction (2026-12-16 ~22:31 PT): "Run map review after 482 lands," and his standing view that the map in general needs the most work. Sequencing verified first: `version.json` read **482 on both origins** (quest-table.pages.dev and kcrazeynate.github.io/the-quest-table) before the review began, so everything below is checked against the live v482 code (`~/workspace/dnd-hub/app.js`, `index.html`, `styles.css`) and, read-only, the production data. **Nothing was built or changed.** The one edit outside this report is a fix-batch entry (item 122) logging that this review exists, per convention.

Method note on evidence: findings rest on the live code paths and the production rows quoted under each item. No clone screenshots were taken: the clone holds none of the real campaigns' map data, so a screenshot could not show the lived problems (Emberford's foreign gazetteer, Dragon's stale ★), and the one purely visual item (finding 4) was already screenshot-proven in the v476 safe-area package. Item 121 (the AI DM never writes `party_locations`; Emberford has zero rows) is **not** re-reported here — it is diagnosed already and its fix is in flight inside the Phase 3 build. Finding 2 below is the *other half* of that problem, on the human path, which 121 does not cover.

---

## Ranked findings

### 1. A new campaign can open with another table's explored world — fog, places, and "visited" flags included (data integrity)

**What:** When Emberford was started at a brand-new table, its fresh Valenor map arrived already populated with the *couples table's* Dragon of Icespire Peak gazetteer: Riverton, Gnomengarde, Umbrage Hill, Dwarven Excavation, Icespire Peak, the ruins north of Riverton, Emric's trail, the Toll house — and an "Emberford" marker. Six of them are flagged **visited** in a campaign whose party has never been to any of them, and ~113 squares of fog came pre-lifted. Only two of Emberford's own six story locations got markers; the other four (The Graveyard and Tomas's Hut, The Old Road and the Waystation, The Barrow Field, The Abandoned Mill) sit in "Other places" waiting for a DM tap.

**Evidence:** Production rows — Emberford's 11 markers were inserted in one burst at campaign start (2026-12-16 05:22:02–05:22:05 UTC, seconds after its map row at 05:21:48); the first nine are exactly Dragon's marker set, with visited flags identical to Dragon's, marker for marker. Code: `copyTableWorldState()` (app.js ~10137) finds its source campaigns via the ambient `tableId()` — the table the user is *sitting at* — not the new campaign's own `party_id`. The start flows call `ensureCampaignWorldMap()` (~12453, ~12786, ~13135) *before* the app context switches to the new table, so a start launched from another table copies that table's most-explored state for the world into the new campaign. The load-time "heal" in `loadMaps()` calls the same function. The leak also left a trace in the other direction: Dragon's own map carries an "Emberford" marker (visited), placed while the Emberford story was authored against the Story Creator's merged cross-campaign marker view (`loadStoryMapMarkers`, ~8577: "visited if visited on any row").

**Who it hits:** Anyone who starts a campaign while sitting at a different table — which the v472 "New table…" flow makes the normal way to start fresh. At hundreds of tables this is a cross-group data leak, not a cosmetic bug: one group's explored world, place names, and progress appear inside another group's brand-new game. It also contradicts the site's own Help promise ("Worlds stay explored… across stories **at the same table**").

**Fix size: small–medium.** Pass the new campaign's own party id into the copy (and audit the load-time heal for the same ambient-context assumption); a campaign whose own table has no prior state for the world should start covered, with no markers. Cleaning Emberford's already-copied rows is a separate, Nathan-ruled data decision.

### 2. On the human path, the party marker only moves when someone hand-fills an optional log section — and in the flagship campaign it is a whole adventure leg stale

**What:** The ★ banner, the "Party is here" tooltip lines, the fullscreen "Party location" snap, and the current-area derivation all read `party_locations`, whose only writer is a person saving a Campaign Log entry with the optional location rows filled in (app.js ~16209). Log entries that write themselves — the normal case now, per the site's own Help ("It mostly writes itself") — never carry a location. Item 121 covers the AI DM never writing rows at all; this finding is that the *human* path has the same structural weakness.

**Evidence:** Production — Dragon of Icespire Peak has exactly **one** `party_locations` row, dated **2026-12-07**, pointing at Gnomengarde. The party has since completed Gnomengarde, travelled to Riverton, and long-rested at the Lantern Inn (log entries of 2026-12-11, e.g. "A long rest at the Lantern Inn, Riverton") — none carried a location row, so the map still announces the party is at Gnomengarde, and `partyMapPoint()` centres zoom there. The Couples Campaign (ended) has 7 rows; Emberford has 0 (item 121).

**Who it hits:** Every table whose DM doesn't hand-build log entries — i.e. most tables, most of the time. The map's single most-glanced fact ("where are we?") is wrong in the site's flagship campaign right now.

**Fix size: medium.** The map itself needs a party-move path that doesn't route through the log form: e.g. a "Party is here" action on a place's tooltip (DM, or the AI DM per 121), writing the same rows. The log form can stay as the record; the map should not depend on it.

### 3. Fog of war hides the terrain but not the places — every player sees the whole gazetteer from minute one

**What:** Place markers render in a layer *above* the fog canvas (`#map-markers` after `#map-fog-canvas` in index.html) and `renderMapMarkers()` draws every marker with no revealed/visited gating. A player opening a fresh campaign sees every place name and its exact position across the whole world — including unvisited quest destinations — while the terrain under them sits at 90% fog. Auto-placement makes it stronger: `autoPlaceStoryMarkers()` also uncovers a 3×3 terrain patch around every story location it plants, visited or not.

**Evidence:** Code as above (app.js ~27288 grid/fog, ~27970 markers, ~9895 auto-place); production — Emberford's map opened with Icespire Peak, Dwarven Excavation, and Umbrage Hill all named, positioned, and locally uncovered before the party had left the village (compounding finding 1, but the visibility rule is independent of it: Dragon's own map shows the same for its unvisited places).

**Who it hits:** Every player, in every campaign. Fog of war is the map's headline feature ("One world map with fog of war" is a landing-page promise); as built, the fog is a dimmer on the artwork, not a veil on knowledge. Whether Nathan *wants* names hidden is a design call — but right now the site promises fog and delivers a labelled atlas, and nobody chose that explicitly.

**Fix size: medium.** For players, suppress (or veil to an unlabelled dot) markers whose square is unrevealed; DM view unchanged. The pre-revealed 3×3 patches around unvisited auto-placed places should go with it, or be a stated exception.

### 4. Full-screen map controls still sit inside the iOS status-bar strip (flagged in v476, still unfixed in v482)

**What:** The v476 safe-area package fixed the header, pill, and bell, and explicitly flagged three map surfaces as the same pattern, deliberately unchanged. Verified still unfixed in the live v482 stylesheet: `.map-fs-controls { top: 0.75rem }` (styles.css ~2810), `.lightbox-close { top: 12px }` (~3846), `.area-fs-toggle { top: 8px }` (~2519) — none adds the capped `env(safe-area-inset-top)` term v476 used elsewhere.

**Who it hits:** Anyone using the maps full screen in the home-screen app — which is the main way to read a world map on a phone. The compass button is the *only* control in world-map full screen (it carries zoom, lock, jump-to-place, and exit), and the lightbox close is the only exit from a tapped area image; both rest in the frost strip where v476 proved controls render blurred and hard to tap.

**Fix size: small.** The same capped-inset formula as v476, applied to the three rules (plus `.area-popup .map-fs-controls`, ~3800).

### 5. Live updates rebuild the whole map under the user's fingers

**What:** The Realtime handlers route *every* `map_cells` or `map_markers` event to a full `loadMapView()` (app.js ~29269): six-plus queries, the 1,536-cell grid rebuilt div by div (1,536 individual click listeners), fog canvas redrawn, the open tooltip closed, measure points reset to null, chain pop-ups folded. A DM painting a fog stroke writes one row per square — and receives their own writes back as events, so a single brush drag queues repeated full rebuilds on the DM's own phone mid-stroke. The same pattern on the area side: `log_entries` / `party_locations` events run `loadCurrentArea()` → `renderAreaMapView()`, which rebuilds the area DOM from scratch and resets `areaMapCentered`, so during active play — when auto-log entries land constantly — a player who panned away to look at the map gets snapped back to the Follow target on every entry.

**Evidence:** `subscribeLive()` table map (~29256–29272); `loadMapView()` resetting `measureA`/`measureB` and calling `closeMapTooltip()` (~27227); `renderAreaMapView()` setting `areaMapCentered = false` on every render (~17148).

**Who it hits:** The DM painting fog (jank on the busiest map interaction), and every player reading an area map during a session (view yanked, repeatedly).

**Fix size: medium.** Debounce/coalesce map reloads, re-render only what changed (cells/markers), preserve measure/tooltip/scroll state across a reload, and never re-centre an area map that has already centred once for this area.

### 6. The map scale is stored per device, so two people measuring the same road get different answers

**What:** Miles-per-square lives in the device's localStorage (`hub-map-scale`); the scale input under the map writes only there (app.js ~31621). A DM who sets 20 miles to a square on their phone changes nothing for anyone else — every player still measures at their own value (12 by default), and the same device applies that one value to every world and campaign it opens. The area view's scale line ("One world square (12 miles) holds exactly N area maps across…") likewise uses each device's own number (`worldMilesPerSquare()`, ~16372).

**Who it hits:** Any table that changes the scale — travel time is a table-level fact the party plans by, and right now it silently disagrees between phones.

**Fix size: small–medium.** Store the scale on the map row (DM edits; everyone reads), falling back to 12.

### 7. Area maps are a hard-coded catalogue from the first campaign, and it leaks into every table's log form

**What:** `AREA_MAP_OPTIONS` (app.js ~16263) is a client-side constant: six hand-made maps with world-square anchors from the couples campaign ("Lantern Inn", "Gilded Boar", "Toll house", "Ruins to the north", "Watchtower ruins", "Forest road") plus the 30 settlement stand-ins. Three consequences: **(a)** the Campaign Log's "Area map for this scene" picker is populated from this constant for *every* campaign (`setupLogAreaMap()`, ~16397) — every table on the site is offered the couples campaign's named inns as scene maps, alongside ten identically-labelled "Village layout (stand-in)" entries (a generic-copy failure as well as a usability one); **(b)** grid dimensions come from the same lookup — any area-map URL not in the list (custom art, anything future-generated) falls back to a 14×14 grid (`areaGridFor()`, ~16632), so tokens and scale are silently wrong on it; **(c)** the world-square anchoring (and the explanatory scale line) exists only for the six.

**Who it hits:** Every table except the one the catalogue was built from; any DM who brings their own area art.

**Fix size: medium–large.** Grid size/rows belong on the data (the marker, the battle state, or a small area-map record), not in a client constant; the log picker should list the campaign's *own* places' maps. This is the most structural item in the review — it is the difference between "maps as content the site ships" and "maps as something a table has."

### 8. Two of six campaigns have no map at all — and the empty state points at a form that isn't there

**What:** A world map is only seeded by the three story start flows (`ensureCampaignWorldMap` callers: ~12453, ~12786, ~13135). A campaign created from Campaign Settings → "Create campaign" (`createCampaign`, handler ~31082) never gets one. Production: **"new test" and "The Toll at Hollow Creek" have zero `maps` rows.** Their Maps tab shows "No maps yet. Add the first one above." — but the add form is DM-only (`data-mode="dm"`), so a player sees instructions pointing at nothing, and even the DM's form asks for an image *URL* to paste, with no upload path, on a phone.

**Who it hits:** Anyone who creates a campaign the plain way rather than through a story start — the first thing a new group does.

**Fix size: small.** Seed a world map on every campaign-creation path; make the empty-state copy role-aware (players: "The DM hasn't added a map yet").

### 9. A map, once added, can never be renamed, re-imaged, or removed

**What:** The client only ever inserts and selects `maps` rows — there is no update or delete path for a map anywhere in app.js. The Dragon campaign's switcher now lists **all eight catalogue worlds** (production rows), every experimental switch a permanent resident. The only management verb that exists is "Clear" a world — table-wide, destructive, fog-and-visited only. A mistyped name or a wrong image URL is forever.

**Who it hits:** DMs, cumulatively — the switcher fills with dead maps and there's no recovery from a mistake.

**Fix size: small–medium.** DM controls to rename and to remove a campaign's map row (with the standing delete pattern: small control, are-you-sure naming the target), refusing or warning when the map holds state.

### 10. The map's visual language has no legend, and its cleverest interaction is undiscoverable

**What:** Nothing on the Maps tab, and nothing in Help's Maps page, explains: the ★ party banner (its "Party here" label stays hidden until the party's own place is tapped — v353/v393 behaviour a new player has no way to learn), the gold ring that means "active quest destination," the count badge that means "places inside this one," or that a chain-top marker needs a **three-tap cycle** (open the pop-up → show info → fold it away). Help covers fog, measuring, worlds, and tokens — never chains, the banner tap, the quest ring, or the Follow picker.

**Who it hits:** New players, exactly the audience the dual-audience rule protects — on the site's most visual surface. A seasoned user learned these by living through the versions that added them; a stranger gets a map full of unexplained symbols.

**Fix size: small.** A short legend on the Maps tab (★ = the party, ring = active quest, number = places inside) plus a Help paragraph for chains and the banner tap.

### 11. "Follow" doesn't follow — and the token tap the hint promises does nothing for players

**What:** The Follow picker only chooses the *opening* centring of the area map. Token moves arriving live (`combatants` events → `renderAreaTokens()`) never re-centre, while log/location events rebuild the whole view and *do* re-centre (finding 5) — so the map follows the paperwork, not the people. Separately, the area view's own hint tells everyone "Tap a token to see who it is," but `onTokenPointerDown()` returns immediately unless Edit list is on (~16946) — and Edit list is a DM-only toggle — so for every player, tapping a token does nothing at all.

**Who it hits:** Players tracking a fight or a scene on their phones.

**Fix size: small.** Let a token tap show its details for everyone (the read-only branch already exists below the Edit gate); either make Follow re-centre on the followed token's moves or rename the promise to match ("the map opens on…").

### 12. A place can't be edited — and deleting one can silently un-home the party

**What:** A marker's label and kind are set at creation (via two `appPrompt` boxes, the kind typed freehand against a 27-kind list) and can never be changed afterwards: move, chain overrides, and delete are the only operations. Fixing a typo means delete + recreate, which loses the visited flag and area-map link, and any `party_locations` rows pointing at the deleted marker are silently skipped by `renderPartyMarkers()` — the party banner just vanishes, with nothing telling anyone why. The delete confirm also reads a generic "Delete this place?", which breaks the site's own delete pattern (the confirm must name the target).

**Who it hits:** DMs maintaining a living map over a long campaign.

**Fix size: small–medium.** Edit label/kind in the Places list (Edit list mode), name the place in its delete confirm, and warn when the place being deleted is where the party currently stands.

### 13. A fresh load always opens on Valenor if the campaign has a Valenor row

**What:** `loadMaps()`'s default-map rule (v304, ~27180) prefers a Valenor row over the campaign's actual current world on every fresh load. Dragon is unaffected (it plays on Valenor), but any campaign playing in another world that also has a Valenor row — trivially acquired via one switch — opens on the wrong world every time, with the party banner and current area computed against a map the party isn't on.

**Fix size: small.** Remember the last-viewed map per campaign (or default to the story's `world_map`).

### 14. The log form's party-location picker mixes every map in the campaign

**What:** `loadLocationOptions()` (~17326) lists all of the campaign's markers across all its maps with no map filter, and `party_locations` rows aren't map-scoped on read either. A location row can point at a marker on another world; the banner then silently never renders on the map being viewed, and `loadCurrentArea()`'s marker lookups fail the same quiet way.

**Fix size: small.** Scope the picker (and the reads) to the current map, or label each option with its map.

### 15. The "current area" and the ★ banner can disagree

**What:** `loadCurrentArea()` (~17251) decides the current area by scanning only the **last 20 log entries** for one carrying a map or locations. If the party's last located entry is older than that, the area view reports "No area map for where the party is right now" while the ★ banner — read straight from `party_locations` — still shows the party standing somewhere. Two parts of the same tab give opposite answers.

**Fix size: small.** Derive the current area from the latest `party_locations` row's log entry directly, as `loadPartyLocations()` already does for the banner.

### 16. A DM-added map image is cropped to 3:2 whether it is or not

**What:** `.map-wrap` is a fixed 3:2 frame with `background-size: cover` (styles.css ~2978) and a fixed 48×32 grid. The eight catalogue worlds are 3:2, so they're fine; any other image a DM adds by URL is centre-cropped, its edges lost, and its geography no longer matches the grid squares and marker positions laid over it.

**Fix size: small–medium.** Fit (letterbox) instead of cover, or record the image's aspect and size the frame to it.

### 17. Inside a settlement popup, the "pins" for places inside are decorative, not locational

**What:** In the settlement area popup, child places are pinned at positions computed from their *compass direction* from the parent on the world map (50 + dx·16%, `openAreaMapPopup()` ~29511), scattered over a generic stand-in layout. They read as "this building is here in town"; they are actually "this place lies roughly north-east of town." The popup does honestly disclose the shared layout ("Every settlement of this size shares this layout"), but not that the pins are directional. (The tappable list under the map is the reliable path and works well.)

**Fix size: small.** Label the pins as directional ("toward …"), or drop the pins and keep the list.

### 18. Absent, not defective: there is no way to share a view of a map

There is no link, deep or otherwise, to a specific map, place, or moment ("look at where we are") — sharing stops at the table invite. For a remote-play tool this is a real gap, but nothing is broken; noted so it isn't re-litigated as a bug later. **Fix size: medium** if ever wanted.

### Minor notes (not ranked)

- A stale code comment at `worldCoord()` claims "The world map is 12 columns by 8 rows" — it is 48×32 (`MAP_COLS`/`MAP_ROWS`, ~27109). Player-facing coordinates are computed from the real values and are correct; comment only.
- Auto-placement guesses a marker's kind from its *name* (`apGuessKind`), so "Emric's trail" is stored as kind "Trail" — not one of the 27 icon kinds — and draws as a plain dot; name-guessed kinds will keep producing dots for anything the guesser doesn't recognise.
- `loadTableWorlds()` runs a per-map marker/cell counting queries loop (N+1) every time the Maps tab loads — fine at today's size, worth folding into finding 5's rework at scale.
- The world-map tooltip's coordinate readout ("World F3") is described in code as DM-only geography, but the tooltip — coordinates included — is what players see too. Harmless, but the code's stated intent and the behaviour differ.

---

## What's actually fine (don't re-litigate)

- **The fog itself.** The painted-mask rendering (one continuous blurred mask over per-cell rows, brush strokes that can't leave gaps, DM see-through at 0.45 vs player 0.9) is the product of several Nathan-approved iterations and works well. Finding 3 is about what sits *on top of* the fog, not the fog.
- **Marker dragging** is careful work: precise fractional placement, a pointer-cancel path that never saves, and an optimistic-concurrency guard that refuses to overwrite another device's move and re-fetches instead.
- **Chains** (automatic nesting by square + declared parents, seniority ranking, loop-breaking, pop-up presentation instead of fake pins) solve a real stacking problem well. Finding 10 is that nobody is * told* about them, not that they work badly.
- **The party banner's design** (pulsing ring + star, tap-transparent since v393 so it never swallows the place's own taps, label raised by the place's tooltip) is good — again, finding 10 is discoverability, and finding 2 is its data supply.
- **Zoom by resizing** (not transform) keeps the grid and markers crisp at every level; pinch centres on the pinch point; full-screen fit re-fits on rotation, with the settled-orientation refit.
- **Area tokens' rules checks**: distance vs speed and opportunity-attack warnings in plain language, confirmed *before* an illegal move lands; the token key with tap-to-glide; token faces from the party's own portraits.
- **Settlement stand-ins**: a stable per-place variant (the same town always gets the same layout), honest disclosure copy in the popup, and a DM tier swap.
- **The Story Creator side of maps** — region masks for all eight worlds, the enlarged region-picking view, and the merged-world preview — is the strongest map surface in the app.
- **Worlds on this table** list with per-world counts, and Clear world's confirm, which names the target and the consequences properly (the pattern finding 12 asks the Places list to match).
- **Realtime coverage** exists for every map table — the plumbing is all there; finding 5 is about how much each event rebuilds, not about missing sync.

## Suggested order

1. **Finding 1** (cross-table copy) — data integrity first; small, and every new-table start is exposed until it lands.
2. **Finding 4** (full-screen safe area) — small, phone-critical, already diagnosed once.
3. **Finding 2** (party-move path on the map itself) — pairs with item 121 already building in Phase 3; together they close "the map knows where the party is" from both sides.
4. **Finding 3** (fog vs places) — a design ruling before a build: how much should fog hide?
5. **Finding 5** (rebuild-under-fingers) — the play-feel fix; also absorbs the minor N+1 note.
6. **Findings 8 + 9** (seed every campaign; rename/remove maps) — the management basics.
7. **Finding 6** (scale on the map row).
8. **Findings 10 + 11** (legend, Help, token tap, Follow honesty) — the new-player pass, all small.
9. **Finding 7** (area maps as data, not a constant) — the structural one; schedule it as its own design, not a patch.
10. Findings 12–17 as a tidy-up batch; 13/14/15 are each a few lines and could ride with 5 or 6.

*Review only — no code, data, or settings were changed. Logged as fix-batch item 122.*
