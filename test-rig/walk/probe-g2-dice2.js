#!/usr/bin/env node
// Fix 140 dice-design remove title, v2 (CLONE rig only): enter the
// Dice tab via the floating #dice-btn (switchTab('dice') ->
// loadRolls -> initDice3D -> ensureDice3D loads dice3d.js), wait for
// the module, then seed a custom design in localStorage, unhide and
// click #design-remove, and read the app dialog.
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
  const s = await launch("group2-dice2");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  if (!(await waitShell(s))) { console.log("NOT-RUN: shell never loaded"); process.exit(3); }
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent||"").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(800);
  await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
  let loaded = false;
  for (let i = 0; i < 40 && !loaded; i++) {
    loaded = (await s.evalSafe(`(() => performance.getEntriesByType("resource").some(e => e.name.includes("dice3d.js")) && typeof window.HubDice3D !== "undefined")()`)) === true;
    if (!loaded) await sleep(1500);
  }
  check("140 dice: dice3d.js module loaded via the Dice tab", loaded === true);
  if (!loaded) { console.log("NOT-RUN: dice module never loaded"); process.exit(3); }
  await sleep(2000);
  // Headless has no WebGL, so HubDice3D.init() fails and the app's
  // own showDiceDesign() -> buildPickers() path never runs (the rig
  // README records this environment limit). Call the module's real
  // exported buildPickers() — the same function the app calls — so
  // the genuine staged click handler is wired, then click for real.
  const wired = await s.evalSafe(`(() => { try { window.HubDice3D.buildPickers(); return "wired"; } catch (e) { return "err:" + e.message; } })()`);
  console.log("buildPickers: " + wired);
  await sleep(800);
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
  console.log(fails ? ("DICE2 PROBE: " + fails + " FAILURES") : "DICE2 PROBE: ALL PASS");
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log("DICE2 PROBE ERROR", e && e.message); process.exit(2); });
