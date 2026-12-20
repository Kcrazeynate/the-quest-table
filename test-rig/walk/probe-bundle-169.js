#!/usr/bin/env node
// Bundle probe — item 169 main piece (clone only).
// P1 (rig-p1) owns Rigwald in Main Campaign, Rigbot in AI Campaign.
// Checks: fresh-load default, dropdown-change modifier refresh,
// Back to mine (visibility, feedback, effect), reload reset,
// campaign-switch reset.
const { launch, sleep } = require("./drive");
const { signIn, openTab, switchToCampaign } = require("./util");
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
// Entering a table the way a user does it: profile -> Campaigns
// -> the table's card (one card per table, its active campaign
// inside). P1 is in several campaigns, so Home opens on the
// profile view and this is the front door.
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
async function openDice(s) {
  await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  await s.evalSafe(`(() => { const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click(); return true; })()`);
  await sleep(600);
}
const rollerVal = (s) => s.evalSafe(`(() => { const r = document.querySelector("#dice-roller"); return r ? r.value : null; })()`);
const mineBtn = (s) => s.evalSafe(`(() => { const b = document.querySelector("#dice-roller-mine"); return b ? { hidden: b.classList.contains("hidden"), text: b.textContent.trim() } : null; })()`);
async function setRoller(s, name) {
  await s.evalSafe(`(() => { const r = document.querySelector("#dice-roller"); r.value = ${JSON.stringify(name)}; r.dispatchEvent(new Event("change", { bubbles: true })); return true; })()`);
  await sleep(1200);
}
async function setSource(s, val) {
  await s.evalSafe(`(() => { const src = document.querySelector("#dice-mod-source"); src.value = ${JSON.stringify(val)}; src.dispatchEvent(new Event("change", { bubbles: true })); return true; })()`);
  await sleep(900);
}
const modVal = (s) => s.evalSafe(`(() => { const m = document.querySelector("#dice-mod"); return m ? m.value : null; })()`);

(async () => {
  const out = [];
  const p1 = await launch("bundle-169");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissAll(p1);
  out.push(["enter-main", await goToTable(p1, "Main Table")]);
  await openDice(p1);
  // 1. Fresh-load default: P1's own character at this table.
  out.push(["fresh-default", (await rollerVal(p1)) === "Rigwald", await rollerVal(p1)]);
  // 2. Modifier refresh on roller change (Rigwald DEX +1 -> Rigella DEX +2).
  await setSource(p1, "ab:dex");
  out.push(["mod-rigwald-dex", (await modVal(p1)) === "1", await modVal(p1)]);
  await setRoller(p1, "Rigella");
  out.push(["mod-rigella-dex-after-switch", (await modVal(p1)) === "2", await modVal(p1)]);
  // 3. Back to mine: visible while on someone else, feedback + effect.
  const mb1 = await mineBtn(p1);
  out.push(["mine-btn-visible-on-other", !!(mb1 && !mb1.hidden), JSON.stringify(mb1)]);
  await p1.evalSafe(`(() => { const b = document.querySelector("#dice-roller-mine"); if (b) b.click(); return true; })()`);
  await sleep(500);
  const mb2 = await mineBtn(p1);
  out.push(["mine-feedback", !!(mb2 && /Rolling as Rigwald/.test(mb2.text)), JSON.stringify(mb2)]);
  out.push(["mine-effect", (await rollerVal(p1)) === "Rigwald", await rollerVal(p1)]);
  await sleep(1800);
  const mb3 = await mineBtn(p1);
  out.push(["mine-btn-hidden-on-mine", !!(mb3 && mb3.hidden), JSON.stringify(mb3)]);
  out.push(["mod-back-to-rigwald", (await modVal(p1)) === "1", await modVal(p1)]);
  // 4. Reload reset: leave it on Rigella, reload, expect Rigwald.
  await setRoller(p1, "Rigella");
  await p1.goto("/index.html");
  await sleep(5000);
  await dismissAll(p1);
  await openDice(p1);
  out.push(["reload-reset", (await rollerVal(p1)) === "Rigwald", await rollerVal(p1)]);
  // 5. Campaign-switch reset: AI Campaign -> P1's character there is Rigbot.
  out.push(["enter-ai", await goToTable(p1, "AI Table")]);
  await openDice(p1);
  out.push(["switch-reset", (await rollerVal(p1)) === "Rigbot", await rollerVal(p1)]);
  let fail = 0;
  for (const [name, ok, extra] of out) { console.log("RESULT 169 " + name + " " + (ok ? "PASS" : "FAIL") + (extra !== undefined ? " " + extra : "")); if (!ok) fail++; }
  console.log("RESULT 169 TOTAL " + (fail ? "FAIL (" + fail + ")" : "PASS"));
  await p1.close();
  process.exit(fail ? 1 : 0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
