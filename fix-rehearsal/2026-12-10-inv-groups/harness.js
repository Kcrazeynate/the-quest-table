// Harness for the v427 grouped + collapsible inventory.
// Extracts the shipped functions VERBATIM from app.js (brace-matched
// by name) and drives them in vm contexts against a shared
// localStorage stub, using Milo Thornwhistle's real 26-line
// inventory (read from production 2026-12-10) as the fixture.
"use strict";
const fs = require("fs");
const vm = require("vm");
const path = require("path");

const APP = fs.readFileSync(path.join(__dirname, "..", "..", "app.js"), "utf8");

let pass = 0, fail = 0;
function ok(cond, label) {
  if (cond) { pass++; console.log("  PASS " + label); }
  else { fail++; console.log("  FAIL " + label); }
}

// --- verbatim extraction -------------------------------------------------
function extractDecl(src, name) {
  // find "function name(" then brace-match
  let i = src.indexOf("function " + name + "(");
  if (i === -1) throw new Error("not found: " + name);
  let j = src.indexOf("{", i), depth = 0, k = j;
  for (; k < src.length; k++) {
    if (src[k] === "{") depth++;
    else if (src[k] === "}") { depth--; if (!depth) break; }
  }
  return src.slice(i, k + 1);
}
function extractVar(src, name) {
  let i = src.indexOf("var " + name + " =");
  if (i === -1) throw new Error("var not found: " + name);
  let j = src.indexOf(";", i);
  return src.slice(i, j + 1);
}

const PIECES = [
  extractVar(APP, "POTION_HEALS"),
  extractVar(APP, "CONSUMABLE_WORDS"),
  extractVar(APP, "INV_SECTIONS"),
  extractVar(APP, "INV_CONSUMABLE_WORDS"),
  extractVar(APP, "INV_NOTE_WORDS"),
  extractVar(APP, "INV_WEAPON_WORDS"),
  extractVar(APP, "INV_COLLAPSED_KEY"),
  extractVar(APP, "INV_WIDE_LINE"),
  extractDecl(APP, "parseInventoryLine"),
  extractDecl(APP, "potionSpecForLine"),
  extractDecl(APP, "isConsumableLine"),
  extractDecl(APP, "inventoryCategoryFor"),
  extractDecl(APP, "invCollapsedMap"),
  extractDecl(APP, "invSectionCollapsed"),
  extractDecl(APP, "setInvSectionCollapsed"),
  extractDecl(APP, "groupedInventoryHtml"),
  extractDecl(APP, "plainInvRow"),
];

// escapeHtml stub mirrors the app (only & < > " matter for the fixture)
const PRELUDE = `
function escapeHtml(s) {
  return String(s === null || s === undefined ? "" : s)
    .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}
var invCollapsedCache = null;
`;

function makeContext(storage) {
  const ctx = {
    localStorage: {
      getItem: (k) => (k in storage ? storage[k] : null),
      setItem: (k, v) => { storage[k] = String(v); },
      removeItem: (k) => { delete storage[k]; },
    },
    console,
  };
  vm.createContext(ctx);
  vm.runInContext(PRELUDE + "\n" + PIECES.join("\n"), ctx);
  return ctx;
}

// --- fixture: Milo's real inventory (production, 2026-12-10) --------------
const MILO = [
  "Leather armor", "Shortsword", "Shortbow", "20 Arrows", "Quiver",
  "Daggers x4", "Silvered dagger", "Thieves' tools (2 sets)",
  "Burglar's pack", "Crowbar", "Rope", "2 Pouches", "Traveler's clothes",
  "Dark cloak", "Pouch of dried lavender", "Healing potion x3",
  "Potion of Enlargement", "Potion of Climbing", "K's note",
  "Scholar's pages", "Ferol's healer's bundle (dried herbs)",
  "Half-full waterskin", "skinning knife", "1 fur",
  "Cart and draft horse", "Wand of Pyrotechnics",
];
const EXPECTED = {
  "Leather armor": "weapons", "Shortsword": "weapons", "Shortbow": "weapons",
  "20 Arrows": "weapons", "Quiver": "weapons", "Daggers x4": "weapons",
  "Silvered dagger": "weapons", "Dark cloak": "weapons",
  "Healing potion x3": "consumables", "Potion of Enlargement": "consumables",
  "Potion of Climbing": "consumables",
  "K's note": "notes", "Scholar's pages": "notes",
  "Thieves' tools (2 sets)": "gear", "Burglar's pack": "gear",
  "Crowbar": "gear", "Rope": "gear", "2 Pouches": "gear",
  "Traveler's clothes": "gear", "Pouch of dried lavender": "gear",
  "Ferol's healer's bundle (dried herbs)": "gear",
  "Half-full waterskin": "gear", "skinning knife": "gear", "1 fur": "gear",
  "Cart and draft horse": "gear", "Wand of Pyrotechnics": "gear",
};

// The charCard row builder, replicated exactly as shipped in charCard
// (canUseItem = true, player "nathan"); source anchors below assert
// the shipped code still carries this exact shape.
function sheetRow(ctx, l) {
  return vm.runInContext(`(function (l) {
    var canUseItem = true, p = { player: "nathan" };
    var usable = canUseItem && isConsumableLine(l);
    return "<li>" +
      (usable ? '<button type="button" class="small" data-mode="interact" data-use-item="' + escapeHtml(l) + '" data-player="' + p.player + '">Use</button>'
        : (canUseItem ? '<span class="inv-use-gap" aria-hidden="true"></span>' : '')) +
      '<span>' + escapeHtml(l) + '</span></li>';
  })`, ctx)(l);
}

const storage = {};
let ctx = makeContext(storage);

console.log("== categories ==");
for (const line of MILO) {
  const got = vm.runInContext("inventoryCategoryFor", ctx)(line);
  ok(got === EXPECTED[line], `category ${JSON.stringify(line)} -> ${got}`);
}

console.log("== grouped render (sheet rows) ==");
let html = vm.runInContext("groupedInventoryHtml", ctx)(MILO, (l) => sheetRow(ctx, l), "inventory inventory-use");
fs.writeFileSync(path.join(__dirname, "fixture-sheet.html"), html);
// every line exactly once (sheet rows wrap the line in <span>)
for (const line of MILO) {
  const esc = line.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  const n = html.split("<span>" + esc + "</span>").length - 1;
  ok(n === 1, `line appears exactly once: ${JSON.stringify(line)} (x${n})`);
}
// section order + counts
const order = [...html.matchAll(/data-inv-section="(\w+)"/g)].map((m) => m[1]);
ok(JSON.stringify(order) === JSON.stringify(["consumables", "weapons", "gear", "notes"]), "section order consumables,weapons,gear,notes: " + order.join(","));
const counts = [...html.matchAll(/<span class="inv-sec-count">(\d+)<\/span>/g)].map((m) => +m[1]);
ok(JSON.stringify(counts) === JSON.stringify([3, 8, 13, 2]), "header counts 3/8/13/2: " + counts.join("/"));
// Use buttons only on the three consumables (Use-fix scope intact)
const useBtns = (html.match(/data-use-item=/g) || []).length;
ok(useBtns === 3, `Use buttons on exactly the 3 consumables (got ${useBtns})`);
ok(!/data-use-item="[^"]*(armor|Shortsword|Wand|Daggers)/.test(html), "no Use button on gear/weapons");
// default state: expanded everywhere
ok(!html.includes("inv-collapsed"), "default render: nothing collapsed");
ok((html.match(/aria-expanded="true"/g) || []).length === 4, "default render: 4 headers aria-expanded=true");
ok((html.match(/▴/g) || []).length === 4, "default render: 4 open chevrons");
// no section marked wide on Milo's real lines (longest is 37 chars)
ok(!html.includes("inv-sec-wide"), "no wide section on Milo's real inventory");

console.log("== plain render (pending / roster surfaces) ==");
let plain = vm.runInContext("groupedInventoryHtml", ctx)(MILO, vm.runInContext("plainInvRow", ctx), "inventory");
ok(!plain.includes("data-use-item"), "plain render has no Use buttons (header toggles only)");
ok((plain.match(/<li>/g) || []).length === 26, "plain render lists all 26 lines");

console.log("== empty sections do not render ==");
let gearOnly = vm.runInContext("groupedInventoryHtml", ctx)(["Rope", "Crowbar"], vm.runInContext("plainInvRow", ctx), "inventory");
ok(gearOnly.includes('data-inv-section="gear"') && !gearOnly.includes('data-inv-section="weapons"') && !gearOnly.includes('data-inv-section="consumables"') && !gearOnly.includes('data-inv-section="notes"'), "gear-only inventory renders only the Gear section");

console.log("== wide section rule ==");
const LONG = "Ceremonial greatsword of the seventh dawn, inscribed at length";
let wideHtml = vm.runInContext("groupedInventoryHtml", ctx)([LONG, "Rope"], vm.runInContext("plainInvRow", ctx), "inventory");
ok(/inv-section inv-sec-wide[^>]*data-inv-section="weapons"/.test(wideHtml) || /inv-section[^>]*inv-sec-wide/.test(wideHtml), "section with a 60-char line is marked inv-sec-wide");

console.log("== collapse persistence ==");
vm.runInContext("setInvSectionCollapsed", ctx)("notes", true);
ok(storage["hub-inv-collapsed"] === JSON.stringify(["notes"]), "collapsed set written to localStorage: " + storage["hub-inv-collapsed"]);
let html2 = vm.runInContext("groupedInventoryHtml", ctx)(MILO, (l) => sheetRow(ctx, l), "inventory inventory-use");
ok(/data-inv-section="notes"[^>]*$/.test(html2.split('data-inv-section="notes"')[0].slice(-200)) || html2.includes('inv-section inv-collapsed" data-inv-section="notes"'), "notes section renders collapsed after set");
// collapsed section: header + count still present, items still in the HTML
const notesSlice = html2.split('data-inv-section="notes"')[1];
ok(notesSlice.includes('<span class="inv-sec-count">2</span>'), "collapsed notes header still shows count 2");
ok(notesSlice.includes("K&#39;s note") || notesSlice.includes("K's note"), "collapsed notes items still in the DOM");
ok(notesSlice.includes('aria-expanded="false"'), "collapsed notes header aria-expanded=false");
ok(notesSlice.includes("▾"), "collapsed notes chevron is the closed chevron");
ok((html2.match(/inv-collapsed/g) || []).length === 1, "exactly one collapsed section");
// reload: fresh vm context, same storage -> state survives
let ctx2 = makeContext(storage);
ok(vm.runInContext("invSectionCollapsed", ctx2)("notes") === true, "after reload, notes still collapsed");
ok(vm.runInContext("invSectionCollapsed", ctx2)("gear") === false, "after reload, gear still expanded");
let html3 = vm.runInContext("groupedInventoryHtml", ctx2)(MILO, (l) => sheetRow(ctx2, l), "inventory inventory-use");
ok(html3 === html2, "render after reload is identical to render before");
// expand again -> storage clears the key
vm.runInContext("setInvSectionCollapsed", ctx2)("notes", false);
ok(storage["hub-inv-collapsed"] === "[]", "expanding writes the empty set back");
ok(vm.runInContext("invSectionCollapsed", ctx2)("notes") === false, "notes expanded again in the live context");

console.log("== source anchors (shipped wiring) ==");
ok(APP.includes('groupedInventoryHtml(items, function (l) {'), "charCard builds its inventory through groupedInventoryHtml");
ok(APP.includes('"inventory inventory-use")'), "charCard passes the inventory-use list class");
ok(APP.includes('groupedInventoryHtml(textLines(c.inventory), plainInvRow, "inventory")'), "pending card uses groupedInventoryHtml");
ok(APP.includes('groupedInventoryHtml(invLines, plainInvRow, "inventory")'), "NPC roster uses groupedInventoryHtml");
ok(APP.includes('initInvSectionToggles();'), "toggle listener is initialised in initApp");
ok(APP.includes('data-use-item="') && APP.includes("isConsumableLine(l)"), "Use-button scope code still present (v426 intact)");
ok(APP.includes('escapeHtml(l) + \'" data-player="\''), "sheet row builder shape unchanged");

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
