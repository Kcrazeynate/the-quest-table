#!/usr/bin/env node
// Harness for the v424 achievement pop. Extracts the relevant code
// VERBATIM from app.js (the badge def table, toRoman +
// achievementTierLabel, the v424 achv block, and showDmAnimation +
// runDmAnimationQueue) and drives it against a fake Supabase query
// builder and a fake DOM overlay.
// Scenarios:
//   T1 own new award pops with the right image / name / sub
//   T2 another user's award never pops on this client
//   T3 an award predating client load never pops (watermark)
//   T4 two awards in one poll queue in earned order behind the one
//      showing, and the queue renders them one at a time
//   T5 re-poll / replay of the same rows never re-pops (dedupe)
const fs = require("fs");
const app = fs.readFileSync("/home/hatch/workspace/dnd-hub/app.js", "utf8");

function extract(startMarker, endMarker) {
  const a = app.indexOf(startMarker);
  if (a < 0) throw new Error("start marker not found: " + startMarker);
  const b = app.indexOf(endMarker, a);
  if (b < 0) throw new Error("end marker not found: " + endMarker);
  return app.slice(a, b);
}

const defsBlock = extract('  var ACHIEVEMENT_DEFS = [', "\n  ];") + "\n  ];";
const labelBlock = extract("  function toRoman(n) {", "  function renderScorecardAchievements");
const achvBlock = extract("  function achvAppDef(key) {", "  // Poll fallback for character_changes (v230)");
const queueBlock = extract("  function showDmAnimation(opts) {", "  // A character change row just arrived over Realtime.");

// ---------- fake DOM ----------
function fakeEl() {
  const el = {
    children: [], className: "", style: {}, textContent: "", removed: false,
    _html: "",
    classList: {
      _s: new Set(),
      add: function (c) { this._s.add(c); },
      remove: function (c) { this._s.delete(c); },
      contains: function (c) { return this._s.has(c); }
    },
    appendChild: function (c) { this.children.push(c); },
    addEventListener: function () {},
    remove: function () { this.removed = true; },
    querySelector: function (sel) { return (this._q || {})[sel] || null; }
  };
  Object.defineProperty(el, "innerHTML", {
    get: function () { return this._html; },
    set: function (v) { this._html = v; if (v === "") this.children = []; }
  });
  return el;
}
const innerEl = fakeEl();
const edgeEl = fakeEl();
const overlayEl = fakeEl();
overlayEl._q = { "[data-dm-anim-inner]": innerEl, "[data-dm-anim-edge]": edgeEl };
overlayEl.classList.add("hidden");

// ---------- fake db ----------
const DB = { user_achievements: [], achievement_definitions: [
  { key: "natural_20", name: "Natural 20", image: "natural-20", tier_steps: null },
  { key: "questing", name: "Questing", image: "questing", tier_steps: [1, 5, 10] },
  { key: "healing_hands", name: "Healing Hands", image: "healing-hands", tier_steps: [25, 50, 100] }
] };
function query(table) {
  const q = {
    rows: DB[table].slice(),
    select: function () { return q; },
    eq: function (k, v) { q.rows = q.rows.filter(function (r) { return r[k] === v; }); return q; },
    gte: function (k, v) { q.rows = q.rows.filter(function (r) { return r[k] >= v; }); return q; },
    order: function (k) { q.rows.sort(function (a, b) { return a[k] < b[k] ? -1 : 1; }); return q; },
    limit: function (n) { q.rows = q.rows.slice(0, n); return q; },
    then: function (res, rej) { return Promise.resolve({ data: q.rows, error: null }).then(res, rej); }
  };
  return q;
}

// ---------- assemble the test script ----------
const src = `
"use strict";
const document = {
  hidden: false,
  createElement: function () { return __fakeEl(); },
  querySelector: function () { return null; }
};
const $ = function (id) {
  if (id === "dm-anim-overlay") return __overlayEl;
  return null;
};
let configured = true;
let currentUser = { id: "user-me" };
const db = { from: function (t) { return __query(t); } };
let dmAnimQueue = [];
let dmAnimShowing = false;
let dmAnimTimer = null;
let achvSeenKeys = {};
let achvLastSeen = null;
let achvDefsCache = null;
function spawnDmParticles() {}
function playDmSound() {}
function clearDmParticles() {}
const setTimeout = function (fn, ms) { __pendingTimer = { fn: fn, ms: ms }; return 1; };
const clearTimeout = function () {};
${defsBlock}
${labelBlock}
${queueBlock}
${achvBlock}
module.exports = {
  pollMyAchievements: pollMyAchievements,
  playAchievementRow: playAchievementRow,
  queue: dmAnimQueue,
  showing: function () { return dmAnimShowing; }
};
`;
const mod = { exports: {} };
const fn = new Function("module", "exports", "__fakeEl", "__overlayEl", "__query",
  "let __pendingTimer = null;\n" + src +
  "\n;module.exports.__timer = function () { return __pendingTimer; };" +
  "\n;module.exports.__fireTimer = function () { const t = __pendingTimer; __pendingTimer = null; if (t) t.fn(); };");
fn(mod, mod.exports, fakeEl, overlayEl, query);
const M = mod.exports;

let failures = 0;
function check(name, cond, extra) {
  console.log((cond ? "PASS" : "FAIL") + "  " + name + (extra ? "  — " + extra : ""));
  if (!cond) failures++;
}
const iso = function (ms) { return new Date(ms).toISOString(); };
const T0 = Date.now();
function bannerKids() { return innerEl.children; }

(async function () {
  // T3: a pre-load award exists before the client's first poll.
  DB.user_achievements.push({ user_id: "user-me", key: "questing", tier: 1, earned_at: iso(T0 - 86400000) });
  await M.pollMyAchievements(); // first poll: watermark = load time
  check("T3 pre-load award does not pop", M.queue.length === 0 && !M.showing(),
    "queue=" + M.queue.length + " showing=" + M.showing());

  // T1: a fresh award for the signed-in user pops immediately
  // (queue empty because the first pop goes straight to the banner).
  DB.user_achievements.push({ user_id: "user-me", key: "natural_20", tier: 1, earned_at: iso(Date.now() + 1000) });
  await M.pollMyAchievements();
  const kids = bannerKids();
  check("T1 own award pops (banner showing, queue empty)", M.showing() === true && M.queue.length === 0,
    "queue=" + M.queue.length + " showing=" + M.showing());
  check("T1 banner carries img + name + sub", kids.length === 3 && kids[0].className === "dm-anim-badge-img" &&
    kids[1].textContent === "Natural 20" && kids[2].textContent === "Achievement earned",
    "children=" + kids.map(function (k) { return k.className || k.textContent; }).join(","));
  check("T1 banner img is the badge artwork", kids[0] && kids[0].src === "assets/achievements/natural-20.webp?v=267",
    kids[0] && kids[0].src);
  check("T1 banner uses the sparkle look", innerEl.className.indexOf("dm-anim-sparkle") >= 0, innerEl.className);

  // T2: another user's award, newer than the watermark.
  DB.user_achievements.push({ user_id: "user-other", key: "natural_20", tier: 1, earned_at: iso(Date.now() + 2000) });
  await M.pollMyAchievements();
  check("T2 other user's award does not pop", M.queue.length === 0 && bannerKids()[1].textContent === "Natural 20",
    "queue=" + M.queue.length);

  // T5a: replaying the same poll result does not re-pop.
  await M.pollMyAchievements();
  check("T5 re-poll does not re-pop", M.queue.length === 0, "queue=" + M.queue.length);

  // T4: two awards in one poll queue behind the showing one, in
  // earned order.
  DB.user_achievements.push({ user_id: "user-me", key: "questing", tier: 5, earned_at: iso(Date.now() + 3000) });
  DB.user_achievements.push({ user_id: "user-me", key: "healing_hands", tier: 50, earned_at: iso(Date.now() + 4000) });
  await M.pollMyAchievements();
  check("T4 two pops queue behind the showing one", M.queue.length === 2, "queue=" + M.queue.length);
  check("T4 queue order is earned order", M.queue[0].text === "Questing" && M.queue[1].text === "Healing Hands",
    (M.queue[0] || {}).text + " / " + (M.queue[1] || {}).text);
  check("T4 questing sub uses the unit label", M.queue[0].sub === "V quests completed", M.queue[0].sub);
  check("T4 healing hands sub is the amount", M.queue[1].sub === "50 HP healed", M.queue[1].sub);
  check("T4 healing hands image from the DB def", M.queue[1].image === "assets/achievements/healing-hands.webp?v=267", M.queue[1].image);

  // T4b: firing each banner timer advances the queue one pop at a
  // time.
  M.__fireTimer();
  const kids2 = bannerKids();
  check("T4 second pop renders after the first", kids2.length === 3 && kids2[1].textContent === "Questing" &&
    kids2[2].textContent === "V quests completed",
    kids2.map(function (k) { return k.textContent; }).join(","));
  M.__fireTimer();
  const kids3 = bannerKids();
  check("T4 third pop renders after the second", kids3.length === 3 && kids3[1].textContent === "Healing Hands" &&
    kids3[2].textContent === "50 HP healed" && kids3[0].src === "assets/achievements/healing-hands.webp?v=267",
    kids3.map(function (k) { return k.textContent; }).join(","));
  M.__fireTimer();
  check("T4 queue drained, nothing showing", M.queue.length === 0 && M.showing() === false,
    "queue=" + M.queue.length + " showing=" + M.showing());

  // T5b: direct replay of an already-popped row is deduped.
  M.playAchievementRow({ user_id: "user-me", key: "natural_20", tier: 1, earned_at: iso(Date.now() + 5000) },
    { natural_20: { key: "natural_20", name: "Natural 20", image: "natural-20" } });
  check("T5 replayed row does not re-pop", M.queue.length === 0 && M.showing() === false, "queue=" + M.queue.length);

  console.log(failures ? "\n" + failures + " FAILURE(S)" : "\nALL PASS");
  process.exit(failures ? 1 : 0);
})().catch(function (e) { console.error(e); process.exit(1); });
