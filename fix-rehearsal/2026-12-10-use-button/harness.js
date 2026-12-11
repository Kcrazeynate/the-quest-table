// Harness for the v426 Use-button fix. Extracts the REAL item
// functions from app.js (verbatim) and runs them against a
// stubbed character store, so the fixtures exercise the shipped
// code, not a copy of it.
"use strict";
const fs = require("fs");
const vm = require("vm");
const src = fs.readFileSync(__dirname + "/../../app.js", "utf8");

function extractFn(name) {
  let start = src.indexOf("function " + name + "(");
  if (start === -1) throw new Error("not found: " + name);
  if (src.slice(Math.max(0, start - 6), start) === "async ") start -= 6;
  let i = src.indexOf("{", start), depth = 0, j = i;
  for (; j < src.length; j++) {
    if (src[j] === "{") depth++;
    else if (src[j] === "}") { depth--; if (depth === 0) break; }
  }
  return src.slice(start, j + 1);
}
function extractVar(name, closer) {
  const start = src.indexOf("var " + name + " =");
  if (start === -1) throw new Error("var not found: " + name);
  const end = src.indexOf(closer, start);
  return src.slice(start, end + closer.length);
}

const code = [
  extractVar("POTION_HEALS", "};"),
  extractVar("CONSUMABLE_WORDS", "];"),
  extractFn("parseInventoryLine"),
  extractFn("formatInventoryLine"),
  extractFn("potionSpecForLine"),
  extractFn("isConsumableLine"),
  extractFn("removeOneInventoryLine"),
  extractFn("itemNameOf"),
  extractFn("rollDiceExpr"),
  extractFn("hpPatchFor"),
  extractFn("textLines"),
  extractFn("useItem"),
  extractFn("useHealingPotion"),
  extractFn("givePotion"),
].join("\n");

const stubs = `
var configured = true;
var STORE = {};        // player -> row (mutated by callApplyChange)
var CHANGES = [];       // every callApplyChange, in order
var ALERTS = [];
var ACTING_DM = false;
var MY_KEY = "nathan";
function setupNeeded() { throw new Error("setupNeeded called"); }
function isActingDm() { return ACTING_DM; }
function myPlayerKey() { return MY_KEY; }
function appAlert(m) { ALERTS.push(String(m)); }
function loadCharacters() {}
function loadHomeParty() {}
async function appPrompt() { return null; }
async function pickFromList(title, text, rows) { return rows[0] || null; }
async function readCharRow(player) {
  var r = STORE[player];
  return r ? JSON.parse(JSON.stringify(r)) : null;
}
async function tableRosterRows() {
  return Object.keys(STORE).map(function (k) {
    var r = STORE[k];
    return { id: r.id, player: r.player, name: r.name, hp: r.hp, max_hp: r.max_hp,
             user_id: r.user_id || null, inventory: r.inventory, dismissed: false, join_mode: null };
  });
}
async function callApplyChange(id, patch, rev, kind, detail, amount, source, attribution) {
  var key = Object.keys(STORE).filter(function (k) { return STORE[k].id === id; })[0];
  if (!key) return { ok: false, error: "no row" };
  var row = STORE[key];
  if (rev !== null && rev !== undefined && row.revision !== rev) return { ok: false, stale: true };
  Object.keys(patch).forEach(function (f) { row[f] = patch[f]; });
  row.revision = (row.revision || 0) + 1;
  CHANGES.push({ id: id, patch: patch, kind: kind, detail: detail, amount: amount,
                 source: source, attribution: attribution || null });
  return { ok: true };
}
`;

const tests = `
var failures = 0, passes = 0;
function ok(cond, label, extra) {
  if (cond) { passes++; console.log("PASS  " + label); }
  else { failures++; console.log("FAIL  " + label + (extra !== undefined ? "  -> " + JSON.stringify(extra) : "")); }
}
function specEq(spec, count, die, bonus) {
  return !!spec && spec.count === count && spec.die === die && spec.bonus === bonus;
}

(async function () {
  // ---- 1. Healing-potion recognition ----
  ok(specEq(potionSpecForLine("Healing potion x3"), 2, 4, 2), 'recognise "Healing potion x3" as standard 2d4+2', potionSpecForLine("Healing potion x3"));
  ok(specEq(potionSpecForLine("3x Potion of Healing"), 2, 4, 2), 'recognise "3x Potion of Healing"');
  ok(specEq(potionSpecForLine("Potion of Greater Healing"), 4, 4, 4), 'recognise "Potion of Greater Healing" as 4d4+4');
  ok(specEq(potionSpecForLine("Healing Potion"), 2, 4, 2), 'recognise "Healing Potion" (case, word order)');
  ok(specEq(potionSpecForLine("greater healing potion"), 4, 4, 4), 'recognise "greater healing potion" (lowercase, reversed)');
  ok(specEq(potionSpecForLine("Potion of Superior Healing (x2)"), 8, 4, 8), 'recognise "Potion of Superior Healing (x2)" as 8d4+8');
  ok(specEq(potionSpecForLine("Supreme Healing Potion"), 10, 4, 20), 'recognise "Supreme Healing Potion" as 10d4+20');
  ok(specEq(potionSpecForLine("Healing potions x5"), 2, 4, 2), 'recognise plural "Healing potions x5"');
  ok(potionSpecForLine("Potion of Enlargement") === null, '"Potion of Enlargement" is NOT a healing potion');
  ok(potionSpecForLine("Healing potion x3") !== null && itemNameOf("Healing potion x3") === "Healing potion", 'itemNameOf strips the suffix count', itemNameOf("Healing potion x3"));
  ok(itemNameOf("3x Potion of Healing") === "Potion of Healing", "itemNameOf strips the prefix count");
  ok(itemNameOf("Potion of Healing (x3)") === "Potion of Healing", "itemNameOf strips the paren count");
  ok(itemNameOf("Thieves' tools (2 sets)") === "Thieves' tools (2 sets)", 'itemNameOf leaves "(2 sets)" alone (not a count)');

  // ---- 2. Button scope (isConsumableLine is the render gate) ----
  ok(isConsumableLine("Healing potion x3") === true, 'Use button: "Healing potion x3"');
  ok(isConsumableLine("Potion of Enlargement") === true, 'Use button: "Potion of Enlargement" (potion, consume-and-log)');
  ok(isConsumableLine("Potion of Climbing") === true, 'Use button: "Potion of Climbing"');
  ok(isConsumableLine("Daggers x4") === false, 'NO button: "Daggers x4"');
  ok(isConsumableLine("Leather armor") === false, 'NO button: "Leather armor"');
  ok(isConsumableLine("Wand of Pyrotechnics") === false, 'NO button: "Wand of Pyrotechnics"');
  ok(isConsumableLine("20 Arrows") === false, 'NO button: "20 Arrows" (ammunition)');
  ok(isConsumableLine("Shortsword") === false, 'NO button: "Shortsword"');
  ok(isConsumableLine("Rope") === false, 'NO button: "Rope"');
  ok(isConsumableLine("Thieves' tools (2 sets)") === false, "NO button: Thieves' tools");
  ok(isConsumableLine("K's note") === false, "NO button: K's note");
  ok(isConsumableLine("Silvered dagger") === false, 'NO button: "Silvered dagger"');
  ok(isConsumableLine("Half-full waterskin") === false, 'NO button: "Half-full waterskin"');
  ok(isConsumableLine("Trail rations x5") === true, 'Use button: "Trail rations x5" (genuine consumable)');

  // ---- 3. Count handling: exactly one, same format ----
  ok(removeOneInventoryLine("Healing potion x3", "Healing potion x3") === "Healing potion x2", '"Healing potion x3" -> x2');
  ok(removeOneInventoryLine("Healing potion x2", "Healing potion x2") === "Healing potion x1", '"Healing potion x2" -> x1');
  ok(removeOneInventoryLine("Healing potion x1", "Healing potion x1") === "", '"Healing potion x1" -> line gone');
  ok(removeOneInventoryLine("3x Potion of Healing", "3x Potion of Healing") === "2x Potion of Healing", '"3x Potion of Healing" -> "2x ..."');
  ok(removeOneInventoryLine("Potion of Healing (x3)", "Potion of Healing (x3)") === "Potion of Healing (x2)", '"...(x3)" -> "(x2)"');
  ok(removeOneInventoryLine("Rope\\nHealing potion x3\\nDaggers x4", "Healing potion x3") === "Rope\\nHealing potion x2\\nDaggers x4", "other lines untouched in a mixed inventory");
  ok(removeOneInventoryLine("Daggers x4", "Daggers x4") === "Daggers x3", '"Daggers x4" consumption (if ever called) removes ONE, never the stack');
  ok(removeOneInventoryLine("Rope", "Potion of Healing") === null, "missing line -> null");

  // ---- 4. Full Use flow on Milo's real line ----
  STORE = {}; CHANGES = []; ALERTS = []; ACTING_DM = false; MY_KEY = "nathan";
  STORE["nathan"] = { id: "milo-id", player: "nathan", name: "Milo", hp: 10, max_hp: 30, temp_hp: 0,
    revision: 1, inventory: "Leather armor\\nHealing potion x3\\nDaggers x4" };
  await useItem("nathan", "Healing potion x3");
  var milo = STORE["nathan"];
  ok(milo.hp > 10 && milo.hp <= 20, "Milo healed by 2d4+2 (4..10)", milo.hp);
  ok(milo.inventory === "Leather armor\\nHealing potion x2\\nDaggers x4", "Milo's line is now x2, gear untouched", milo.inventory);
  var hpChange = CHANGES.filter(function (c) { return c.kind === "hp"; })[0];
  ok(!!hpChange && hpChange.attribution && hpChange.attribution.method === "potion_self" && hpChange.attribution.actorId === "milo-id",
     "heal attributed potion_self to the drinker", hpChange && hpChange.attribution);
  var itemChange = CHANGES.filter(function (c) { return c.kind === "item"; })[0];
  ok(!!itemChange && itemChange.detail === "Used Healing potion", 'item change reads "Used Healing potion"', itemChange && itemChange.detail);

  // ---- 5. Refusals consume nothing ----
  STORE = {}; CHANGES = []; ALERTS = [];
  STORE["nathan"] = { id: "milo-id", player: "nathan", name: "Milo", hp: 0, max_hp: 30, temp_hp: 0,
    revision: 1, inventory: "Healing potion x3" };
  await useItem("nathan", "Healing potion x3");
  ok(STORE["nathan"].inventory === "Healing potion x3" && CHANGES.length === 0 && ALERTS.length === 1,
     "0 HP: refused, nothing consumed", ALERTS);
  STORE = {}; CHANGES = []; ALERTS = [];
  STORE["nathan"] = { id: "milo-id", player: "nathan", name: "Milo", hp: 30, max_hp: 30, temp_hp: 0,
    revision: 1, inventory: "Healing potion x3" };
  await useItem("nathan", "Healing potion x3");
  ok(STORE["nathan"].inventory === "Healing potion x3" && CHANGES.length === 0 && ALERTS.length === 1,
     "full HP: refused, nothing consumed", ALERTS);

  // ---- 6. Counted potion at x1 / plain: line removed on use ----
  STORE = {}; CHANGES = []; ALERTS = [];
  STORE["nathan"] = { id: "milo-id", player: "nathan", name: "Milo", hp: 5, max_hp: 30, temp_hp: 0,
    revision: 1, inventory: "Healing potion\\nRope" };
  await useItem("nathan", "Healing potion");
  ok(STORE["nathan"].inventory === "Rope" && STORE["nathan"].hp > 5, "plain single potion: healed, line removed", STORE["nathan"]);

  // ---- 7. Non-healing potion: consume one + log, no HP effect ----
  STORE = {}; CHANGES = []; ALERTS = [];
  STORE["nathan"] = { id: "milo-id", player: "nathan", name: "Milo", hp: 12, max_hp: 30, temp_hp: 0,
    revision: 1, inventory: "Potion of Enlargement x2" };
  await useItem("nathan", "Potion of Enlargement x2");
  ok(STORE["nathan"].inventory === "Potion of Enlargement x1" && STORE["nathan"].hp === 12 &&
     CHANGES.length === 1 && CHANGES[0].kind === "item" && CHANGES[0].detail === "Used Potion of Enlargement",
     "Enlargement: one consumed, logged, no HP change", { inv: STORE["nathan"].inventory, changes: CHANGES });

  // ---- 8. Give potion with a play-written line on the giver ----
  STORE = {}; CHANGES = []; ALERTS = []; ACTING_DM = false; MY_KEY = "nathan";
  STORE["nathan"] = { id: "milo-id", player: "nathan", name: "Milo", hp: 30, max_hp: 30, temp_hp: 0,
    revision: 1, inventory: "Healing potion x3" };
  STORE["angela"] = { id: "sylvie-id", player: "angela", name: "Sylvie", hp: 5, max_hp: 24, temp_hp: 0,
    revision: 1, inventory: "Shortsword" };
  await givePotion("angela");
  ok(STORE["nathan"].inventory === "Healing potion x2", "Give: giver's stack drops to x2", STORE["nathan"].inventory);
  ok(STORE["angela"].hp > 5 && STORE["angela"].hp <= 15, "Give: target healed 2d4+2", STORE["angela"].hp);
  var given = CHANGES.filter(function (c) { return c.kind === "hp"; })[0];
  ok(!!given && given.attribution && given.attribution.method === "potion_given" && given.attribution.actorId === "milo-id",
     "Give: heal attributed potion_given to the giver", given && given.attribution);
  var gave = CHANGES.filter(function (c) { return c.kind === "item"; })[0];
  ok(!!gave && gave.detail.indexOf("Gave Healing potion to") === 0, 'Give: giver change reads "Gave Healing potion to ..."', gave && gave.detail);

  console.log("\\n" + passes + " passed, " + failures + " failed");
  if (failures) process.exitCode = 1;
})().catch(function (e) { console.log("HARNESS ERROR: " + (e && e.stack || e)); process.exitCode = 1; });
`;

const sandbox = { console, process };
vm.createContext(sandbox);
vm.runInContext(stubs + "\n" + code + "\n" + tests, sandbox, { filename: "harness-assembled.js" });
