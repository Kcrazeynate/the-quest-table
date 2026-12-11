// Stats tab harness: pulls the REAL renderScorecardStats() out of
// the patched work/app.js and renders it against fixture scorecard
// data — the actual stats objects the extended get_profile_scorecard
// returned on the clone for the three real accounts and the two
// synthetic fixture users (fixtures/test_results.json, captured
// during the clone rehearsal) — and asserts every tile.
"use strict";
const fs = require("fs");

const DIR = process.env.HOME + "/workspace/dnd-hub/fix-rehearsal/2026-12-11-stats-tab";
const app = fs.readFileSync(DIR + "/work/app.js", "utf8");
const indexHtml = fs.readFileSync(DIR + "/work/index.html", "utf8");

function extract(src, startMarker, endMarker) {
  const a = src.indexOf(startMarker);
  if (a < 0) throw new Error("start marker not found: " + startMarker);
  const b = src.indexOf(endMarker, a);
  if (b < 0) throw new Error("end marker not found: " + endMarker);
  return src.slice(a, b);
}

const fns = extract(app, "function escapeHtml", "\n  function ")
  + extract(app, "function renderScorecardStats", "\n  function renderScorecardCharacters");

let box = null;
const scope = new Function(
  "$", "scorecardData",
  fns + "\nreturn { renderScorecardStats };"
);

function render(stats) {
  box = { innerHTML: "" };
  const $ = function (id) { return id === "scorecard-stats" ? box : null; };
  const data = stats === undefined ? {} : { stats: stats };
  scope($, data).renderScorecardStats();
  return box.innerHTML;
}

function tiles(html) {
  const out = [];
  const re = /<div class="stat-tile"><p class="stat-value">([^<]*)<\/p><p class="stat-label">([^<]*)<\/p>(?:<p class="stat-sub">([^<]*)<\/p>)?<\/div>/g;
  let m;
  while ((m = re.exec(html)) !== null) out.push({ value: m[1], label: m[2], sub: m[3] || "" });
  return out;
}

let pass = 0, fail = 0;
function check(what, got, want) {
  const g = JSON.stringify(got), w = JSON.stringify(want);
  if (g === w) { pass++; console.log("PASS  " + what); }
  else { fail++; console.log("FAIL  " + what + "\n  got  " + g + "\n  want " + w); }
}

// Stats objects exactly as the clone RPC returned them.
const results = {};
JSON.parse(fs.readFileSync(DIR + "/fixtures/test_results.json", "utf8"))
  .forEach(function (r) { results[r.case_name] = r.stats; });

const LABELS = ["Highest level reached", "Characters created", "Classes played",
  "Stories completed", "Stories published", "Stories DM'd", "Stories hosted",
  "Quests completed", "Friends", "Lifetime gold earned", "Lifetime HP healed"];

function expectTiles(caseName, stats, values, topSub) {
  const t = tiles(render(stats));
  check(caseName + ": 11 tiles", t.length, 11);
  check(caseName + ": labels in order", t.map(function (x) { return x.label; }), LABELS);
  check(caseName + ": values", t.map(function (x) { return x.value; }), values);
  check(caseName + ": top character sub", t.length ? t[0].sub : null, topSub);
  check(caseName + ": no other subs", t.slice(1).every(function (x) { return x.sub === ""; }), true);
  return t;
}

// Nathan (clone): Borg 5, 4 chars, 4 classes, 1/1/1/1 stories,
// 0 quests, 1 friend, 0 gold, 0 healed.
const nathanTiles = expectTiles("nathan", results.nathan_as_self,
  ["5", "4", "4", "1", "1", "1", "1", "0", "1", "0", "0"], "Borg Wolfmaw");
check("nathan: no other character named", /Milo|Cassian|Faelar/.test(JSON.stringify(nathanTiles)), false);

// Angela (clone): Sylvie 2, 1 char, 1 class, completed 1, rest 0
// except 1 friend.
expectTiles("angela", results.angela_as_self,
  ["2", "1", "1", "1", "0", "0", "0", "0", "1", "0", "0"], "Sylvara Dawnmere");

// Rick (clone): Bram 1, 1 char, 1 class, published 1, rest 0.
expectTiles("rick", results.rick_as_self,
  ["1", "1", "1", "0", "1", "0", "0", "0", "0", "0", "0"], "Bram Ironwood");

// Fixture F1: every formula exercised (400 gold, 20 healed, dm 2,
// hosted 3, friends 2, quests 3).
expectTiles("fixture-f1", results.f1_as_self,
  ["7", "3", "3", "1", "2", "2", "3", "3", "2", "400", "20"], "Fixture Wizard");

// Fixture F2: empty character state -> "-" and no sub; story and
// friend counts still land.
expectTiles("fixture-f2", results.f2_as_self,
  ["-", "0", "0", "2", "1", "1", "1", "0", "1", "0", "0"], "");

// Missing stats object (old RPC response): honest placeholder.
check("missing stats placeholder", render(undefined),
  '<p class="empty">Stats are not available yet.</p>');

// Static wiring checks on the patched files.
check("index: stats tab button", indexHtml.includes('data-scorecard-tab="stats">Stats</button>'), true);
check("index: stats panel", indexHtml.includes('id="scorecard-panel-stats"') && indexHtml.includes('id="scorecard-stats"'), true);
check("index: completed stories label", indexHtml.includes('data-scorecard-tab="completed">Completed stories</button>'), true);
check("index: no Highest levels tab", indexHtml.includes("Highest levels"), false);
check("index: no levels panel", indexHtml.includes("scorecard-panel-levels"), false);
check("app: no scorecard-levels refs", app.includes("scorecard-levels"), false);
check("app: no renderScorecardLevels", app.includes("renderScorecardLevels"), false);
check("app: clear list uses stats", (app.match(/\["achievements", "completed", "stats", "characters"\]/g) || []).length, 2);
check("app: completed empty text", app.includes("No completed stories yet."), true);

console.log("\n" + pass + " passed, " + fail + " failed");
process.exit(fail ? 1 : 0);
