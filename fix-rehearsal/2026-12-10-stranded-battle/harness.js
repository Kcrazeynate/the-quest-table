// Stranded-battle fix harness (node).
// Extracts the new pure helpers AND writeBackOne VERBATIM from the
// live tree app.js and drives them against stubs:
//   - mood: battleDecidedFrom / battleDrivesMood over fixture rows
//   - guard: writeBackGuardSkip over fixture card/combatant/ctx
//   - integration: writeBackOne with a stubbed db (character_changes
//     query), readCharRow, callApplyChange and appConfirm, proving
//     the guard wiring: skip keeps the card + records the name;
//     a normal clear still writes the tracker HP; the undecided
//     conflict still goes to the DM dialog.
// (No "use strict": the eval'd app functions must land in this
// scope, the same trick the v420 client harness uses.)
const fs = require("fs");
const src = fs.readFileSync(process.env.HOME + "/workspace/dnd-hub/app.js", "utf8");

function extract(from, to) {
  const a = src.indexOf(from);
  const b = src.indexOf(to);
  if (a < 0 || b < 0 || b <= a) { console.error("EXTRACTION FAILED:", from, "->", to); process.exit(1); }
  return src.slice(a, b);
}

// Pure helpers + global wrappers (globals stubbed below).
const helpers = extract("function battleKeyOfRows", "// Deadlock retry (Phase B)");
// writeBackOne block (includes the writeBackSkips declaration).
const wb = extract("// Names of characters whose write-back", "// Write back every player combatant's HP");

// ---- stubs -------------------------------------------------------------
let combatants = [];
let battleTrack = null;
let battleState = { round: 1, current_combatant_id: null };
let battleActive = false;
let battleBaseline = {};
let changeRows = [];        // what the character_changes stub returns
let changeQuerySeen = null; // last character_changes query filters
const applied = [];         // callApplyChange invocations
let confirmAnswer = false;

const db = {
  from(table) {
    if (table !== "character_changes") throw new Error("unexpected table " + table);
    const q = { filters: {} };
    const chain = {
      select() { return chain; },
      eq(k, v) { q.filters[k] = v; return chain; },
      in(k, v) { q.filters[k] = v; return chain; },
      gt(k, v) { q.filters.createdAfter = v; return chain; },
      order() { return chain; },
      limit() { changeQuerySeen = q; return Promise.resolve({ data: changeRows, error: null }); }
    };
    return chain;
  }
};
async function readCharRow() { return readCharRow.fixture; }
async function callApplyChange(id, patch) { applied.push({ id, patch }); return { ok: true }; }
async function appConfirm() { return confirmAnswer; }

eval(helpers);
eval(wb);

// ---- tiny test kit -------------------------------------------------------
let pass = 0, fail = 0;
function check(name, cond) {
  if (cond) { pass++; console.log("  PASS", name); }
  else { fail++; console.log("  FAIL", name); }
}
function C(side, hp, created, extra) {
  return Object.assign({ id: "c-" + created + "-" + side + "-" + hp, side, hp, max_hp: 20, is_boss: false, character_id: null, created_at: created }, extra || {});
}
const K = "2026-12-10T18:46:00.000Z"; // battle key: earliest combatant
function tonightRows() {
  return [
    C("party", 30, K, { name: "Milo" }),
    C("party", 24, "2026-12-10T18:46:05.000Z", { name: "Sylvie" }),
    C("party", 21, "2026-12-10T18:46:06.000Z", { name: "Bram" }),
    C("enemy", 0, "2026-12-10T18:46:07.000Z", { name: "Mimic" })
  ];
}

console.log("== mood: battleDecidedFrom / battleDrivesMood ==");
(function () {
  const termV = { terminal_battle_key: K, terminal_result: "victory" };
  check("M1 tonight: terminal victory + rows lingering -> decided", battleDecidedFrom(termV, tonightRows(), 1) === true);
  check("M2 stale marker (other battle) + enemy standing -> not decided",
    battleDecidedFrom({ terminal_battle_key: "2026-12-01T00:00:00.000Z", terminal_result: "victory" },
      [C("party", 10, K), C("enemy", 5, K)], 1) === false);
  check("M3 no marker, all enemies down -> decided (field rule)",
    battleDecidedFrom({}, [C("party", 10, K), C("enemy", 0, K)], 1) === true);
  check("M4 no marker, enemy standing -> not decided",
    battleDecidedFrom({}, [C("party", 10, K), C("enemy", 3, K)], 1) === false);
  check("M5 party-only tracker, no enemies ever -> not decided",
    battleDecidedFrom({}, [C("party", 10, K), C("party", 9, K)], 0) === false);
  check("M6 enemies removed after being seen -> decided",
    battleDecidedFrom({}, [C("party", 10, K)], 2) === true);
  check("M7 empty tracker -> not decided", battleDecidedFrom(termV, [], 0) === false);
  check("M8 terminal defeat, enemy up, party all down -> decided",
    battleDecidedFrom({ terminal_battle_key: K, terminal_result: "defeat" },
      [C("party", 0, K), C("enemy", 5, K)], 1) === true);
  check("M9 victory marker + reinforcement standing, party up -> fight resumed, not decided",
    battleDecidedFrom(termV, tonightRows().concat([C("enemy", 12, "2026-12-10T21:00:00.000Z")]), 1) === false);
  check("M10 defeat marker + party back up, enemy standing -> not decided",
    battleDecidedFrom({ terminal_battle_key: K, terminal_result: "defeat" },
      [C("party", 8, K), C("enemy", 5, K)], 1) === false);

  battleActive = false; combatants = tonightRows(); battleState = termV; battleTrack = null;
  check("M11 drives=false when no battle", battleDrivesMood() === false);
  battleActive = true;
  check("M12 drives=false for decided lingering battle", battleDrivesMood() === false);
  battleState = {}; combatants = [C("party", 10, K), C("enemy", 5, K)];
  check("M13 drives=true for a live battle", battleDrivesMood() === true);
})();

console.log("== battleLastActivityFrom ==");
(function () {
  check("L1 turn save newest wins", battleLastActivityFrom({ updated_at: "2026-12-10T19:12:00.000Z" }, tonightRows()) === "2026-12-10T19:12:00.000Z");
  check("L2 fighter added after last save wins", battleLastActivityFrom({ updated_at: "2026-12-10T19:12:00.000Z" },
    tonightRows().concat([C("enemy", 9, "2026-12-10T19:30:00.000Z")])) === "2026-12-10T19:30:00.000Z");
  check("L3 nothing -> null", battleLastActivityFrom({}, []) === null);
})();

console.log("== write-back guard: writeBackGuardSkip ==");
(function () {
  const trackerMilo = { hp: 21, max_hp: 21 };
  check("W1 tonight, DM client present since start: baseline re-based -> skip",
    writeBackGuardSkip({ hp: 30, max_hp: 30, level: 3 }, trackerMilo,
      { baseline: { hp: 21, max_hp: 21, level: 2 }, decided: true, postBattleChange: true }) === true);
  check("W2 tonight, fresh client: baseline retaken, logged change -> skip",
    writeBackGuardSkip({ hp: 30, max_hp: 30, level: 3 }, trackerMilo,
      { baseline: { hp: 30, max_hp: 30, level: 3 }, decided: true, postBattleChange: true }) === true);
  check("W3 normal clear: no re-base, no logged change -> write back",
    writeBackGuardSkip({ hp: 30, max_hp: 30, level: 3 }, { hp: 21, max_hp: 30 },
      { baseline: { hp: 30, max_hp: 30, level: 3 }, decided: true, postBattleChange: false }) === false);
  check("W4 undecided abort-clear: dialog flow preserved -> no skip",
    writeBackGuardSkip({ hp: 30, max_hp: 30, level: 3 }, { hp: 21, max_hp: 30 },
      { baseline: { hp: 30, max_hp: 30, level: 3 }, decided: false, postBattleChange: false }) === false);
  check("W5 mid-fight spell cast (no hp/level change rows) -> no skip",
    writeBackGuardSkip({ hp: 30, max_hp: 30, level: 3 }, { hp: 21, max_hp: 30 },
      { baseline: { hp: 30, max_hp: 30, level: 3 }, decided: true, postBattleChange: false }) === false);
  check("W6 long-rest-only trap: scale unchanged, logged rest HP -> skip",
    writeBackGuardSkip({ hp: 21, max_hp: 21, level: 2 }, { hp: 13, max_hp: 21 },
      { baseline: { hp: 21, max_hp: 21, level: 2 }, decided: true, postBattleChange: true }) === true);
  check("W7 card HP already equals tracker HP -> never skip",
    writeBackGuardSkip({ hp: 21, max_hp: 30, level: 3 }, trackerMilo,
      { baseline: { hp: 21, max_hp: 21, level: 2 }, decided: true, postBattleChange: true }) === false);
  check("W8 mid-fight level-up (undecided): re-based baseline -> skip",
    writeBackGuardSkip({ hp: 30, max_hp: 30, level: 3 }, trackerMilo,
      { baseline: { hp: 21, max_hp: 21, level: 2 }, decided: false, postBattleChange: false }) === true);
  check("W9 null safety", writeBackGuardSkip(null, trackerMilo, null) === false &&
    writeBackGuardSkip({ hp: 1, max_hp: 9, level: 1 }, null, null) === false);
})();

console.log("== integration: writeBackOne guard wiring ==");
(async function () {
  const miloChar = { name: "Milo Thornwhistle", player: "nathan" };
  const miloCombatant = { name: "Milo", hp: 21, max_hp: 21 };

  // I1: tonight on a fresh client. Terminal victory recorded, cards
  // levelled at 04:07Z, battle last acted 02:46Z; the change log
  // holds the synthesised level + hp rows from the worker's writes.
  battleState = { terminal_battle_key: K, terminal_result: "victory", updated_at: "2026-12-11T02:46:00.000Z", round: 2 };
  combatants = tonightRows(); battleTrack = { enemySeen: { x: true } };
  battleBaseline = { nathan: { hp: 30, temp_hp: 0, max_hp: 30, level: 3 } }; // retaken on load
  readCharRow.fixture = { id: "char-milo", player: "nathan", hp: 30, max_hp: 30, temp_hp: 0, level: 3, revision: 10 };
  changeRows = [
    { kind: "level", meta: { level_from: 2, level_to: 3 }, source: "auto" },
    { kind: "hp", meta: { hp_from: 21, hp_to: 30 }, source: "auto" }
  ];
  applied.length = 0; writeBackSkips = [];
  let r = await writeBackOne(miloCombatant, miloChar);
  check("I1 trap: returns kept, nothing applied, name recorded",
    r === "kept" && applied.length === 0 && writeBackSkips.join() === "Milo Thornwhistle");
  check("I1 change-log query was scoped to after the battle's last activity",
    !!changeQuerySeen && changeQuerySeen.filters.createdAfter === "2026-12-11T02:46:00.000Z");

  // I2: a normal same-session clear. No terminal yet, enemies down
  // on the field, card untouched since before the fight.
  battleState = { updated_at: "2026-12-11T03:12:00.000Z", round: 2 };
  battleBaseline = { nathan: { hp: 30, temp_hp: 0, max_hp: 30, level: 3 } };
  readCharRow.fixture = { id: "char-milo", player: "nathan", hp: 30, max_hp: 30, temp_hp: 0, level: 3, revision: 10 };
  changeRows = [];
  applied.length = 0; writeBackSkips = [];
  r = await writeBackOne({ name: "Milo", hp: 21, max_hp: 30 }, miloChar);
  check("I2 normal clear: tracker HP written, no skip",
    r === "written" && applied.length === 1 && applied[0].patch.hp === 21 && writeBackSkips.length === 0);

  // I3: undecided battle, card HP diverged with no baseline cover:
  // the old DM dialog still owns it (Cancel keeps the card).
  battleState = { updated_at: "2026-12-11T03:12:00.000Z", round: 1 };
  combatants = [C("party", 30, K), C("enemy", 9, K)];
  battleBaseline = { nathan: { hp: 30, temp_hp: 0, max_hp: 30, level: 3 } };
  readCharRow.fixture = { id: "char-milo", player: "nathan", hp: 17, max_hp: 30, temp_hp: 0, level: 3, revision: 11 };
  changeRows = []; confirmAnswer = false;
  applied.length = 0; writeBackSkips = [];
  r = await writeBackOne({ name: "Milo", hp: 21, max_hp: 30 }, miloChar);
  check("I3 undecided divergence: dialog Cancel keeps card, no guard skip",
    r === "kept" && applied.length === 0 && writeBackSkips.length === 0);

  console.log("\n" + pass + " passed, " + fail + " failed");
  process.exit(fail ? 1 : 0);
})();
