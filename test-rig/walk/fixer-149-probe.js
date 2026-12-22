#!/usr/bin/env node
// Fix 149 FIXER proofs (CLONE rig only). Geometry/collapse/expansion/
// landing/posting for the two-region dock at 390x844, 360x740 and a
// desktop regression size. Run from test-rig/walk with QT_SITE
// pointing at the rig site. Exit 3 = NOT-RUN (shell never loaded:
// clone window not healthy, no verdict implied).
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
let fails = 0;
function check(name, cond, detail) {
  console.log((cond ? "PASS " : "FAIL ") + name + (detail !== undefined ? " — " + detail : ""));
  if (!cond) fails++;
}
async function waitShell(s) {
  for (let i = 0; i < 45; i++) {
    const up = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
    if (up === true) { console.log("shell up after ~" + (i * 2) + "s"); return true; }
    await sleep(2000);
  }
  console.log("shell NEVER came up");
  return false;
}
async function openTab2(s, tab) {
  await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="${tab}"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 30; i++) {
    const act = await s.evalSafe(`(() => { const p = document.querySelector("#tab-${tab}"); return !!p && p.classList.contains("active"); })()`);
    if (act === true) { await sleep(1200); return true; }
    await sleep(700);
  }
  await sleep(800);
  return false;
}
async function goMain(s) {
  await openTab2(s, "campaigns");
  for (let i = 0; i < 40; i++) {
    const clicked = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
      const card = cards.find(c => (c.textContent || "").includes("TEST RIG — Main Campaign") && (c.textContent || "").includes("Switch to this campaign"));
      if (!card) return false;
      const btn = Array.from(card.querySelectorAll("button")).find(b => (b.textContent || "").includes("Switch to this campaign"));
      if (!btn) return false;
      btn.click(); return true;
    })()`);
    if (clicked === true) break;
    const current = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
      return cards.some(c => (c.textContent || "").includes("TEST RIG — Main Campaign") && (c.textContent || "").includes("Current campaign"));
    })()`);
    if (current === true) break;
    await sleep(900);
  }
  await sleep(2500);
  await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent||"").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
}
const SURFACES = [
  { tab: "board", panel: "tab-board", list: "messages-list", form: "message-form" },
  { tab: "log", panel: "tab-log", list: "log-list", form: "log-form" },
  { tab: "quests", panel: "tab-quests", list: "quests-list", form: "quest-form" }
];
async function measure(s, sf) {
  return s.evalSafe(`(() => {
    const R = el => el ? { top: Math.round(el.getBoundingClientRect().top), bottom: Math.round(el.getBoundingClientRect().bottom), h: Math.round(el.getBoundingClientRect().height) } : null;
    const app = document.getElementById("app");
    const header = app.querySelector(":scope > header");
    const panel = document.getElementById("${sf.panel}");
    const list = document.getElementById("${sf.list}");
    const form = document.getElementById("${sf.form}");
    return {
      vh: window.innerHeight, docScrollH: document.documentElement.scrollHeight,
      dockOn: document.body.classList.contains("composer-dock-on"),
      header: R(header), panel: R(panel), list: R(list), form: R(form),
      listOverflow: getComputedStyle(list).overflowY,
      listScrollH: list.scrollHeight, listClientH: list.clientHeight,
      formScrollH: form.scrollHeight, formClientH: form.clientHeight,
      formDisplay: getComputedStyle(form).display,
      introInList: "${sf.list}" === "log-list" ? !!list.querySelector(".log-intro") : null,
      introInPanelChrome: "${sf.list}" === "log-list" ? !!document.querySelector("#tab-log > .log-intro") : null
    };
  })()`);
}
async function questsEditOn(s) {
  await s.evalSafe(`(() => { const f = document.querySelector("#quest-form"); if (f && f.classList.contains("hidden")) { const t = document.querySelector("#quests-edit-toggle"); if (t) t.click(); } return true; })()`);
  await sleep(900);
}
async function geometry(s, label, minList, bottomMode) {
  for (const sf of SURFACES) {
    await openTab2(s, sf.tab);
    if (sf.tab === "quests") await questsEditOn(s);
    await sleep(600);
    const g = await measure(s, sf);
    console.log("MEASURE " + label + " " + sf.tab + " " + JSON.stringify(g));
    if (!g) { check(label + " " + sf.tab + " measured", false, "null"); continue; }
    check(label + " " + sf.tab + " dock on", g.dockOn === true);
    check(label + " " + sf.tab + " entries region has real height (>= " + minList + "px or >=25% of panel)",
      g.list.h >= minList || g.list.h >= Math.round(0.25 * g.panel.h), "listH=" + g.list.h + " panelH=" + g.panel.h);
    check(label + " " + sf.tab + " entries region scrolls in its own space", g.listOverflow === "auto", g.listOverflow);
    // Phone: the composer must sit at the VIEWPORT bottom. Desktop
    // regression: the pre-existing frame reserves the app bottom
    // padding there, so the criterion is the PANEL bottom (the
    // original desktop acceptance: in flow, no overlap, no doc
    // scroll past the viewport).
    const bottomOk = bottomMode === "panel"
      ? Math.abs(g.form.bottom - g.panel.bottom) <= 2 && g.docScrollH <= g.vh + 1
      : g.form.bottom <= g.vh + 1 && g.form.bottom >= g.vh - 24 && g.docScrollH <= g.vh + 1;
    check(label + " " + sf.tab + " composer fully visible at panel bottom (no doc scroll)",
      g.formDisplay !== "none" && bottomOk,
      "formBottom=" + g.form.bottom + " panelBottom=" + g.panel.bottom + " vh=" + g.vh + " docScrollH=" + g.docScrollH);
    if (bottomMode !== "panel") {
      check(label + " " + sf.tab + " collapsed composer not internally scrolled (every control visible)",
        g.formScrollH <= g.formClientH + 2, "scrollH=" + g.formScrollH + " clientH=" + g.formClientH);
    }
    check(label + " " + sf.tab + " composer in flow beneath entries",
      g.form.top >= g.list.bottom - 1 && g.form.top - g.list.bottom <= 20,
      "listBottom=" + g.list.bottom + " formTop=" + g.form.top);
    if (sf.tab === "log") {
      check(label + " log intro lives inside the scrolling list", g.introInList === true && g.introInPanelChrome === false,
        "inList=" + g.introInList + " inChrome=" + g.introInPanelChrome);
    }
    const ov = await s.evalSafe(`(() => {
      const list = document.getElementById("${sf.list}");
      const form = document.getElementById("${sf.form}");
      let worst = -9999;
      for (const st of [0, Math.floor(list.scrollHeight/2), list.scrollHeight]) {
        list.scrollTop = st;
        const lr = list.getBoundingClientRect(), fr = form.getBoundingClientRect();
        const last = list.lastElementChild ? list.lastElementChild.getBoundingClientRect() : null;
        if (last) worst = Math.max(worst, Math.min(last.bottom, lr.bottom) - fr.top);
      }
      list.scrollTop = list.scrollHeight;
      return worst;
    })()`);
    check(label + " " + sf.tab + " no entry under the composer at any scroll position", typeof ov === "number" && ov <= 1, "worst=" + ov);
    const fb = await s.evalSafe(`(() => {
      const list = document.getElementById("${sf.list}");
      list.scrollTop = 0;
      return new Promise(res => setTimeout(() => {
        const btn = document.querySelector("#log-jump-btn");
        const form = document.getElementById("${sf.form}");
        if (!btn || !form) return res(null);
        const br = btn.getBoundingClientRect(), fr = form.getBoundingClientRect();
        res({ visible: btn.classList.contains("is-visible"), btnBottom: Math.round(br.bottom), formTop: Math.round(fr.top) });
      }, 700));
    })()`);
    check(label + " " + sf.tab + " floating jump button clears the composer", !!fb && (!fb.visible || fb.btnBottom <= fb.formTop + 1), JSON.stringify(fb));
  }
}
async function landingAndExpansion(s, label, floor) {
  // Item 151: opening Campaign Log lands on the newest entry, parked
  // at the bottom of the entries region, above the composer.
  await openTab2(s, "log");
  await sleep(1800);
  const land = await s.evalSafe(`(() => {
    const list = document.getElementById("log-list");
    const form = document.getElementById("log-form");
    const last = list.lastElementChild;
    if (!last) return null;
    const lr = list.getBoundingClientRect(), er = last.getBoundingClientRect(), fr = form.getBoundingClientRect();
    return { lastBottom: Math.round(er.bottom), listBottom: Math.round(lr.bottom), formTop: Math.round(fr.top), listTop: Math.round(lr.top) };
  })()`);
  console.log("LANDING " + label + " " + JSON.stringify(land));
  check(label + " item151 newest entry parked above the composer on open",
    !!land && land.lastBottom <= land.formTop + 1 && land.lastBottom <= land.listBottom + 1 && land.lastBottom > land.listTop,
    JSON.stringify(land));
  // Expansion: grows the dock, shrinks the list by the same amount,
  // list keeps a floor, composer stays fully visible, submit reachable.
  const before = await measure(s, SURFACES[1]);
  await s.evalSafe(`(() => { const t = document.querySelector("#log-optional-toggle"); if (t) t.click(); return true; })()`);
  await sleep(700);
  const after = await measure(s, SURFACES[1]);
  const expanded = await s.evalSafe(`(() => { const w = document.querySelector("#log-optional"); return !!w && !w.classList.contains("hidden"); })()`);
  console.log("EXPAND " + label + " before=" + JSON.stringify({ formH: before.form.h, listH: before.list.h }) + " after=" + JSON.stringify({ formH: after.form.h, listH: after.list.h, formScrollH: after.formScrollH, formClientH: after.formClientH }));
  const grew = after.form.h - before.form.h, shrank = before.list.h - after.list.h;
  check(label + " expanded optional section grows dock and shrinks list by the same amount (until the list floor)",
    expanded === true && grew > 0 && (Math.abs(grew - shrank) <= 4 || after.list.h >= floor),
    "grew=" + grew + " shrank=" + shrank + " listAfter=" + after.list.h);
  check(label + " expanded: list never negative/small, composer fully visible",
    after.list.h >= floor && after.form.bottom <= after.panel.bottom + 1 && after.docScrollH <= after.vh + 1,
    "listH=" + after.list.h + " formBottom=" + after.form.bottom + " panelBottom=" + after.panel.bottom + " vh=" + after.vh);
  const reach = await s.evalSafe(`(() => {
    const form = document.getElementById("log-form");
    form.scrollTop = form.scrollHeight;
    const btn = form.querySelector('button[type="submit"]');
    const fr = form.getBoundingClientRect(), br = btn.getBoundingClientRect();
    return { btnBottom: Math.round(br.bottom), btnTop: Math.round(br.top), formTop: Math.round(fr.top), formBottom: Math.round(fr.bottom) };
  })()`);
  check(label + " expanded: Add entry button reachable inside the dock",
    !!reach && reach.btnBottom <= reach.formBottom + 1 && reach.btnTop >= reach.formTop - 1, JSON.stringify(reach));
  // Auto-collapse on leave/return.
  await openTab2(s, "home");
  await openTab2(s, "log");
  const collapsed = await s.evalSafe(`(() => { const w = document.querySelector("#log-optional"); const t = document.querySelector("#log-optional-toggle"); return !!w && w.classList.contains("hidden") && t && t.getAttribute("aria-expanded") === "false"; })()`);
  check(label + " leaving and returning finds the form collapsed", collapsed === true);
}
async function posting(s, label, tag) {
  await openTab2(s, "board");
  await s.setValue("#message-body", tag + " board post");
  await s.evalSafe(`(() => { document.querySelector("#message-form").requestSubmit(); return true; })()`);
  await sleep(2800);
  check(label + " Turn Log post lands", (await s.evalSafe(`(() => document.querySelector("#messages-list").textContent.includes("${tag} board post"))()`)) === true);
  await openTab2(s, "quests");
  await questsEditOn(s);
  await s.setValue("#quest-title", tag + " quest");
  await s.setValue("#quest-description", "Posted from the docked quest composer.");
  await s.evalSafe(`(() => { document.querySelector("#quest-form").requestSubmit(); return true; })()`);
  await sleep(2800);
  check(label + " Quest Logs post lands", (await s.evalSafe(`(() => document.querySelector("#quests-list").textContent.includes("${tag} quest"))()`)) === true);
  await openTab2(s, "log");
  await s.setValue("#log-title", tag + " entry");
  await s.setValue("#log-body", "Posted from the docked log composer.");
  await s.evalSafe(`(() => { document.querySelector("#log-form").requestSubmit(); return true; })()`);
  await sleep(2800);
  check(label + " Campaign Log post lands", (await s.evalSafe(`(() => document.querySelector("#log-list").textContent.includes("${tag} entry"))()`)) === true);
}
async function session(name, viewport, label, opts) {
  const s = await launch(name, viewport);
  try {
    await signIn(s, "rig-dm@test.local", "TestRig-2026!");
    if (!(await waitShell(s))) { console.log("NOT-RUN " + label + ": shell never loaded"); process.exitCode = 3; return false; }
    await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
    await goMain(s);
    await geometry(s, label, opts.minList, opts.bottomMode);
    if (opts.full) { await landingAndExpansion(s, label, opts.floor); await posting(s, label, opts.tag); }
    return true;
  } finally { await s.close(); }
}
(async () => {
  const only = process.argv[2] || "";
  if (!only || only === "844") {
    const ok1 = await session("fix149-844", { width: 390, height: 844, deviceScaleFactor: 2, mobile: true }, "390x844", { minList: 150, full: true, tag: "FIX149F 844", bottomMode: "vh", floor: 100 });
    if (!ok1) process.exit(3);
  }
  if (!only || only === "740") {
    const ok2 = await session("fix149-740", { width: 360, height: 740, deviceScaleFactor: 2, mobile: true }, "360x740", { minList: 150, full: false, bottomMode: "vh", floor: 100 });
    if (!ok2) process.exit(3);
  }
  if (!only || only === "desktop") {
    const ok3 = await session("fix149-desktop", { width: 1280, height: 900, deviceScaleFactor: 1, mobile: false }, "desktop-1280x900", { minList: 80, full: true, tag: "FIX149F DESK", bottomMode: "panel", floor: 80 });
    if (!ok3) process.exit(3);
  }
  if (!ok3) process.exit(3);
  console.log(fails ? ("FIXER 149 PROBE: " + fails + " FAILURES") : "FIXER 149 PROBE: ALL PASS");
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log("FIXER 149 PROBE ERROR", e && e.message); process.exit(2); });
