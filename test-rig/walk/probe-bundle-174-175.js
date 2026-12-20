#!/usr/bin/env node
// Bundle visual probe — items 174 (tray fit per shape) and 175
// (Roses felt over two felt colours). Clone only. Reload flow:
// the rig's first-load 3D start is a known flake (the v503
// baseline walk fails the tray-load check the same way); after
// a page reload the engine starts, as the 172 probe's pin flow
// showed. Screenshots are analysed afterwards in Python.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
async function dismissAll(s) {
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`);
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
}
async function waitSoft(fn, timeout, step) {
  const t0 = Date.now();
  let v = false;
  while (Date.now() - t0 < timeout) { v = await fn(); if (v === true) return true; await sleep(step || 700); }
  return v;
}
async function goToTable(s, tableName) {
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const ready = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes(${JSON.stringify(tableName)}));
  })()`)) === true, 30000, 800);
  if (ready !== true) return false;
  const clicked = await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const c = cards.find(x => (x.textContent || "").includes(${JSON.stringify(tableName)}));
    if (c) { c.scrollIntoView({ block: "center" }); c.click(); }
    return !!c;
  })()`);
  await sleep(4500);
  await dismissAll(s);
  return clicked === true;
}

(async () => {
  const s = await launch("probe174175", { width: 600, height: 950, deviceScaleFactor: 1, mobile: false });
  try {
    await signIn(s, "rig-p1@test.local", PW);
    console.log("enter-main " + (await goToTable(s, "Main Table")));
    await s.goto("");
    await sleep(4000);
    await dismissAll(s);
    await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
    const trayUp = async () => (await s.evalSafe(`(() => {
      const wrap = document.querySelector("#dice3d-wrap");
      const felt = document.querySelector("#felt-color-select");
      return !!wrap && !wrap.classList.contains("hidden") && !!felt && felt.options.length > 1;
    })()`)) === true;
    let loaded = await waitSoft(trayUp, 45000, 1000);
    for (let attempt = 0; attempt < 2 && loaded !== true; attempt++) {
      const clicked = await s.evalSafe(`(() => { const b = document.querySelector("#dice3d-retry"); if (b && !b.classList.contains("hidden")) { b.click(); return true; } return false; })()`);
      console.log("tray-retry " + (attempt + 1) + " clicked=" + clicked);
      if (clicked === true) loaded = await waitSoft(trayUp, 45000, 1000);
      else break;
    }
    console.log("TRAY-UP " + (loaded === true));
    if (loaded === true) {
      const shotTray = async (label) => {
        const rect = await s.evalSafe(`(() => {
          const tray = document.querySelector("#dice3d-tray");
          tray.scrollIntoView({ block: "center" });
          const r = tray.getBoundingClientRect();
          return { x: r.x, y: r.y, w: r.width, h: r.height };
        })()`);
        await sleep(700);
        const p = await s.shot(label);
        console.log("SHOT " + label + " rect=" + JSON.stringify(rect) + " file=" + p);
      };
      // 174: one screenshot per tray shape (default felt).
      for (const shape of ["rectangle", "square", "hexagon"]) {
        await s.evalSafe(`(() => {
          const sel = document.querySelector("#tray-shape-select");
          sel.value = ${JSON.stringify(shape)};
          sel.dispatchEvent(new Event("change", { bubbles: true }));
          return true;
        })()`);
        await sleep(2500);
        await shotTray("tray174-" + shape);
      }
      // 175: Roses felt over two felt colours (hexagon shape kept).
      for (const fc of ["forest", "royal"]) {
        await s.evalSafe(`(() => {
          if (window.HubDice3D) HubDice3D.setStyle({ feltColor: ${JSON.stringify(fc)}, feltDesign: "roses" });
          return !!(window.HubDice3D);
        })()`);
        await sleep(3500);
        await shotTray("roses175-" + fc);
      }
      const st = await s.evalSafe(`(() => window.HubDice3D ? HubDice3D.getStyle() : null)()`);
      console.log("STYLE-NOW " + JSON.stringify(st));
    } else {
      const diag = await s.evalSafe(`(() => { const t = document.querySelector("#dice3d-status-text"); return t ? t.textContent : null; })()`);
      console.log("DIAG tray-status " + JSON.stringify(diag));
    }
  } catch (e) {
    console.log("FAIL probe-error — " + (e && e.message || e));
  } finally {
    await s.close();
  }
  console.log("PROBE-DONE");
})();
