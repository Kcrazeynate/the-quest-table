#!/usr/bin/env node
// Follow-up rest probe (CLONE rig only), one DM session:
//  C2) fix 149 panel-children enumeration: heights of every direct
//      child of the three panels (why the lists measure 0px tall),
//      plus Quest Logs geometry with edit mode ON (form visible).
//  B2) fix 140 dice-design remove title, this time opening the Dice
//      tab first so dice3d.js actually loads and wires the button.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
let fails = 0;
function check(name, cond, detail) {
  console.log((cond ? "PASS " : "FAIL ") + name + (detail !== undefined ? " — " + detail : ""));
  if (!cond) fails++;
}
async function waitShell(s) {
  for (let i = 0; i < 60; i++) {
    const up = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
    if (up === true) { console.log("shell up after ~" + (i * 2) + "s"); return true; }
    await sleep(2000);
  }
  console.log("shell NEVER came up");
  return false;
}
async function openTab2(s, tab) {
  await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="' + "` + tab + `" + '"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 30; i++) {
    const act = await s.evalSafe(`(() => { const p = document.querySelector("#tab-" + "` + tab + `"); return !!p && p.classList.contains("active"); })()`);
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
async function dialogState(s) {
  return s.evalSafe(`(() => {
    const m = document.querySelector("#app-dialog-modal");
    if (!m || m.classList.contains("hidden")) return null;
    return { title: document.querySelector("#app-dialog-title").textContent,
             text: document.querySelector("#app-dialog-text").textContent };
  })()`);
}
async function waitDialog(s, tries) {
  for (let i = 0; i < (tries || 20); i++) {
    const d = await dialogState(s);
    if (d) return d;
    await sleep(500);
  }
  return null;
}
(async () => {
  const s = await launch("group2-rest");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  if (!(await waitShell(s))) { console.log("NOT-RUN: shell never loaded"); process.exit(3); }
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await goMain(s);

  // ---- C2: children enumeration ----
  for (const tab of ["board", "log", "quests"]) {
    if (tab === "quests") {
      await openTab2(s, "quests");
      await s.evalSafe(`(() => { const t = document.querySelector("#quests-edit-toggle"); if (t && t.getAttribute("aria-pressed") !== "true" && (t.textContent||"").includes("Edit")) t.click(); return true; })()`);
      await sleep(1000);
    } else {
      await openTab2(s, tab);
    }
    await sleep(1200);
    const kids = await s.evalSafe(`(() => {
      const panel = document.querySelector("#tab-${tab}");
      const out = { vh: window.innerHeight, panelH: Math.round(panel.getBoundingClientRect().height), children: [] };
      for (const el of panel.children) {
        const r = el.getBoundingClientRect();
        out.children.push({ id: el.id || "", cls: (el.className || "").toString().slice(0, 40), tag: el.tagName,
          display: getComputedStyle(el).display, top: Math.round(r.top), bottom: Math.round(r.bottom), h: Math.round(r.height) });
      }
      return out;
    })()`);
    console.log("CHILDREN " + tab + " " + JSON.stringify(kids));
  }

  // ---- B2: dice remove with the dice module loaded ----
  await openTab2(s, "dice");
  await sleep(4000);
  const diceState = await s.evalSafe(`(() => ({
    loaded: performance.getEntriesByType("resource").some(e => e.name.includes("dice3d.js")),
    canvas: !!document.querySelector("#tab-dice canvas"),
    rmExists: !!document.querySelector("#design-remove")
  }))()`);
  console.log("DICE STATE " + JSON.stringify(diceState));
  await s.evalSafe(`(() => {
    try { window.localStorage.setItem("hub-dice3d-custom-design", "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII="); } catch (e) {}
    const rm = document.querySelector("#design-remove");
    if (rm) rm.classList.remove("hidden");
    return true;
  })()`);
  await s.evalSafe(`(() => { const rm = document.querySelector("#design-remove"); if (rm) rm.click(); return !!rm; })()`);
  const d = await waitDialog(s, 40);
  check("140 dice-design remove confirm title is 'Remove this design?'", !!d && d.title === "Remove this design?", d && d.title);
  check("140 dice-design remove body matches", !!d && d.text === "Remove your custom dice design? You can upload it again any time.", d && d.text);
  if (d) {
    await s.evalSafe(`(() => { const b = Array.from(document.querySelectorAll("#app-dialog-modal button")).find(x => (x.textContent||"").trim() === "Keep it"); if (b) b.click(); return !!b; })()`);
    await sleep(600);
    const kept = await s.evalSafe(`(() => { try { return !!window.localStorage.getItem("hub-dice3d-custom-design"); } catch (e) { return null; } })()`);
    check("140 dice: Keep it leaves the design in place", kept === true);
  }
  await s.close();
  console.log(fails ? ("REST PROBE: " + fails + " FAILURES") : "REST PROBE: ALL PASS");
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log("REST PROBE ERROR", e && e.message); process.exit(2); });
