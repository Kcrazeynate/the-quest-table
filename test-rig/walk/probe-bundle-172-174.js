#!/usr/bin/env node
// Bundle probe — items 172 (dice design on the Dice tab) and 174
// (hexagon tray fit). Clone only. One session: rig-p1 in Main.
// 172: the Design disclosure lives on the Dice tab (starts
// closed, pickers built), is gone from Settings, and the Dice
// designer pin lands on the Dice tab with the section open.
// 174: screenshots of the tray for each shape at a fixed window,
// analysed afterwards for the tray's pixel span in the frame.
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const PW = "TestRig-2026!";
let fails = 0;
function chk(name, ok, detail) {
  if (!ok) fails++;
  console.log((ok ? "PASS " : "FAIL ") + name + (detail ? " — " + detail : ""));
}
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
  const s = await launch("probe172174", { width: 600, height: 950, deviceScaleFactor: 1, mobile: false });
  try {
    await signIn(s, "rig-p1@test.local", PW);
    chk("enter-main", await goToTable(s, "Main Table"), "profile -> Campaigns -> Main Table card");

    // ---- Dice tab ----
    await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
    // The 3D engine loads lazily through the rig proxy; wait for
    // the tray and the built pickers instead of a fixed sleep.
    // First-start failure is a known rig flake (the v503 baseline
    // walk fails "3D dice tray loads" too): if the tray status
    // offers the app's own retry button, use it, as a user would.
    const trayUp = async () => (await s.evalSafe(`(() => {
      const wrap = document.querySelector("#dice3d-wrap");
      const felt = document.querySelector("#felt-color-select");
      return !!wrap && !wrap.classList.contains("hidden") && !!felt && felt.options.length > 1;
    })()`)) === true;
    let loaded = await waitSoft(trayUp, 45000, 1000);
    for (let attempt = 0; attempt < 2 && loaded !== true; attempt++) {
      const clicked = await s.evalSafe(`(() => { const b = document.querySelector("#dice3d-retry"); if (b && !b.classList.contains("hidden")) { b.click(); return true; } return false; })()`);
      console.log("DIAG tray-retry attempt " + (attempt + 1) + " clicked=" + clicked);
      if (clicked === true) loaded = await waitSoft(trayUp, 45000, 1000);
      else break;
    }
    if (loaded !== true) {
      const diag = await s.evalSafe(`(() => {
        const st = document.querySelector("#dice3d-status-text");
        const ds = document.querySelector("#dice3d-design-status");
        return { trayStatus: st ? st.textContent : null, designStatus: ds ? ds.textContent : null,
                 diceActive: document.querySelector("#tab-dice").classList.contains("active") };
      })()`);
      console.log("DIAG engine-load-timeout " + JSON.stringify(diag));
    }
    const diceState = await s.evalSafe(`(() => {
      const sec = document.querySelector("#dice3d-style");
      const inDice = !!document.querySelector("#tab-dice #dice3d-style");
      const inSettings = !!document.querySelector("#tab-settings #dice3d-style");
      const felt = document.querySelector("#felt-color-select");
      const trayShape = document.querySelector("#tray-shape-select");
      return {
        exists: !!sec, inDice, inSettings,
        open: sec ? sec.open : null,
        hidden: sec ? sec.classList.contains("hidden") : null,
        feltOptions: felt ? felt.options.length : -1,
        trayShapeOptions: trayShape ? trayShape.options.length : -1,
        trayVisible: !document.querySelector("#dice3d-wrap").classList.contains("hidden")
      };
    })()`);
    chk("172-design-on-dice-tab", diceState && diceState.inDice === true && diceState.inSettings === false, JSON.stringify(diceState));
    chk("172-starts-closed", diceState && diceState.open === false, "details.open=" + (diceState && diceState.open));
    chk("172-unhidden-after-load", diceState && diceState.hidden === false, "hidden=" + (diceState && diceState.hidden));
    chk("172-pickers-built", diceState && diceState.feltOptions > 1 && diceState.trayShapeOptions === 3,
      "felt options=" + (diceState && diceState.feltOptions) + ", tray shapes=" + (diceState && diceState.trayShapeOptions));
    chk("172-tray-visible", diceState && diceState.trayVisible === true, "");

    // ---- 174: one screenshot per tray shape ----
    for (const shape of ["rectangle", "square", "hexagon"]) {
      await s.evalSafe(`(() => {
        const sel = document.querySelector("#tray-shape-select");
        sel.value = ${JSON.stringify(shape)};
        sel.dispatchEvent(new Event("change", { bubbles: true }));
        return true;
      })()`);
      await sleep(2500);
      const rect = await s.evalSafe(`(() => {
        const tray = document.querySelector("#dice3d-tray");
        tray.scrollIntoView({ block: "center" });
        const r = tray.getBoundingClientRect();
        return { x: r.x, y: r.y, w: r.width, h: r.height };
      })()`);
      await sleep(700);
      const shotPath = await s.shot("tray174-" + shape);
      console.log("SHOT " + shape + " rect=" + JSON.stringify(rect) + " file=" + shotPath);
    }
    // Back to hexagon for the record and one closer look.
    await s.evalSafe(`(() => { const sel = document.querySelector("#tray-shape-select"); sel.value = "hexagon"; sel.dispatchEvent(new Event("change", { bubbles: true })); return true; })()`);
    await sleep(2000);

    // ---- Settings no longer carries the designer ----
    await s.evalSafe(`(() => { const b = document.querySelector('[data-tab="settings"]') || document.querySelector("#settings-btn"); if (b) b.click(); return !!b; })()`);
    await sleep(2500);
    const settingsState = await s.evalSafe(`(() => {
      const groups = Array.from(document.querySelectorAll("#tab-settings .settings-group"));
      const diceGroup = groups.some(g => (g.querySelector("h3") || {}).textContent === "Dice");
      return { diceGroup, hasStyle: !!document.querySelector("#tab-settings #dice3d-style") };
    })()`);
    chk("172-gone-from-settings", settingsState && settingsState.diceGroup === false && settingsState.hasStyle === false, JSON.stringify(settingsState));

    // ---- Dice designer pin lands on the Dice tab, section open ----
    await s.evalSafe(`(() => { try { localStorage.setItem("hub-pinned-buttons", JSON.stringify(["dicedesigner"])); } catch (e) {} return true; })()`);
    await s.goto("");
    await sleep(4000);
    await dismissAll(s);
    const pinReady = await waitSoft(async () => (await s.evalSafe(`(() => !!document.querySelector('[data-pinned="dicedesigner"]'))()`)) === true, 20000, 800);
    chk("172-pin-rendered", pinReady === true, "");
    if (pinReady === true) {
      await s.evalSafe(`(() => { document.querySelector('[data-pinned="dicedesigner"]').click(); return true; })()`);
      const pinLoaded = await waitSoft(async () => (await s.evalSafe(`(() => {
        const sec = document.querySelector("#dice3d-style");
        const felt = document.querySelector("#felt-color-select");
        return !!sec && sec.open === true && !sec.classList.contains("hidden") && !!felt && felt.options.length > 1;
      })()`)) === true, 60000, 1000);
      const pinState = await s.evalSafe(`(() => {
        const sec = document.querySelector("#dice3d-style");
        return {
          diceActive: document.querySelector("#tab-dice").classList.contains("active"),
          settingsActive: document.querySelector("#tab-settings").classList.contains("active"),
          open: sec ? sec.open : null,
          hidden: sec ? sec.classList.contains("hidden") : null
        };
      })()`);
      chk("172-pin-lands-on-dice", pinState && pinState.diceActive === true && pinState.settingsActive === false, JSON.stringify(pinState));
      chk("172-pin-opens-section", pinState && pinState.open === true && pinLoaded === true, "open=" + (pinState && pinState.open) + ", built+unhidden=" + pinLoaded);
    }
  } catch (e) {
    console.log("FAIL probe-error — " + (e && e.message || e));
    fails++;
  } finally {
    await s.close();
  }
  console.log(fails === 0 ? "ALL PASS" : ("FAILURES: " + fails));
  process.exit(fails === 0 ? 0 : 2);
})();
