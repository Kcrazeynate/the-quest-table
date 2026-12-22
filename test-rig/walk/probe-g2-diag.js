#!/usr/bin/env node
// Follow-up diagnostics (CLONE rig only), one DM session:
//  A) fix 140 prompt title re-check (the full probe's prompt check
//     returned null — dialog never appeared in 10s).
//  B) fix 140 dice-design remove title (bridge in dice3d.js).
//  C) fix 149 geometry diagnostics: full rect/computed-style chain
//     for each surface, to judge the earlier "composer docked at
//     viewport bottom" FAILs (formBottom 796/1159/963 vs vh 844).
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
async function clickDialog(s, label) {
  await s.evalSafe(`(() => {
    const b = Array.from(document.querySelectorAll("#app-dialog-modal button")).find(x => (x.textContent||"").trim() === ${JSON.stringify(label)});
    if (b) b.click(); return !!b;
  })()`);
  await sleep(600);
}

(async () => {
  const s = await launch("group2-diag");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  if (!(await waitShell(s))) { console.log("NOT-RUN: shell never loaded"); process.exit(3); }
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await goMain(s);

  // ---- A) prompt re-check, standalone, generous waits ----
  await s.evalSafe(`(() => { window.appPrompt("Name your new table:", "", "Name the new table"); return true; })()`);
  let d = await waitDialog(s, 40);
  check("140 prompt renders its title (re-check)", !!d && d.title === "Name the new table", d && d.title);
  if (d) await clickDialog(s, "Cancel");

  // ---- B) dice-design remove title ----
  const armed = await s.evalSafe(`(() => {
    try { window.localStorage.setItem("hub-dice3d-custom-design", "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII="); } catch (e) { return "no-ls"; }
    const rm = document.querySelector("#design-remove");
    if (!rm) return "no-btn";
    rm.classList.remove("hidden");
    return "armed";
  })()`);
  check("140 dice: remove-design button present in DOM", armed === "armed", armed);
  if (armed === "armed") {
    await s.evalSafe(`(() => { const rm = document.querySelector("#design-remove"); if (rm) rm.click(); return !!rm; })()`);
    d = await waitDialog(s, 40);
    check("140 dice-design remove confirm title is 'Remove this design?'", !!d && d.title === "Remove this design?", d && d.title);
    check("140 dice-design remove body matches", !!d && d.text === "Remove your custom dice design? You can upload it again any time.", d && d.text);
    if (d) await clickDialog(s, "Keep it");
    const kept = await s.evalSafe(`(() => { try { return !!window.localStorage.getItem("hub-dice3d-custom-design"); } catch (e) { return null; } })()`);
    check("140 dice: Keep it leaves the design in place", kept === true);
  }

  // ---- C) 149 geometry diagnostics per surface ----
  const surfaces = [
    { tab: "board", panel: "tab-board", list: "messages-list", form: "message-form" },
    { tab: "log", panel: "tab-log", list: "log-list", form: "log-form" },
    { tab: "quests", panel: "tab-quests", list: "quests-list", form: "quest-form" }
  ];
  for (const sf of surfaces) {
    await openTab2(s, sf.tab);
    await sleep(1500);
    const diag = await s.evalSafe(`(() => {
      const app = document.getElementById("app");
      const main = app.querySelector(":scope > main");
      const header = app.querySelector(":scope > header");
      const panel = document.getElementById("${sf.panel}");
      const list = document.getElementById("${sf.list}");
      const form = document.getElementById("${sf.form}");
      const R = el => el ? { top: Math.round(el.getBoundingClientRect().top), bottom: Math.round(el.getBoundingClientRect().bottom), h: Math.round(el.getBoundingClientRect().height) } : null;
      const CS = el => el ? { display: getComputedStyle(el).display, height: getComputedStyle(el).height, overflowY: getComputedStyle(el).overflowY, flex: getComputedStyle(el).flex } : null;
      return {
        vh: window.innerHeight,
        docScrollH: document.documentElement.scrollHeight,
        bodyScrollH: document.body.scrollHeight,
        winScrollY: Math.round(window.scrollY),
        dockOn: document.body.classList.contains("composer-dock-on"),
        app: R(app), appCS: CS(app),
        header: R(header),
        main: R(main), mainCS: CS(main),
        panel: R(panel), panelCS: CS(panel), panelParent: panel.parentElement ? (panel.parentElement.id || panel.parentElement.tagName) : null,
        list: R(list), listCS: CS(list), listScrollH: list ? list.scrollHeight : null, listClientH: list ? list.clientHeight : null,
        form: R(form), formCS: CS(form)
      };
    })()`);
    console.log("DIAG " + sf.tab + " " + JSON.stringify(diag));
    check("149 " + sf.tab + " composer bottom at viewport bottom (diag)", !!diag && Math.abs(diag.form.bottom - diag.vh) <= 24, diag && (diag.form.bottom + "/" + diag.vh));
    check("149 " + sf.tab + " app height equals viewport (diag)", !!diag && Math.abs(diag.app.h - diag.vh) <= 2, diag && diag.app.h);
    try { await s.shot("g2-diag-" + sf.tab); } catch (e) {}
  }
  await s.close();
  console.log(fails ? ("DIAG PROBE: " + fails + " FAILURES") : "DIAG PROBE: ALL PASS");
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log("DIAG PROBE ERROR", e && e.message); process.exit(2); });
