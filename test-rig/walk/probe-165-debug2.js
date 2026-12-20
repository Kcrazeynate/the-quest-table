#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
async function dismissAll(s) {
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`);
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
}
(async () => {
  const s = await launch("recheck165-debug2");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  await dismissAll(s);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1500);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  let cards = [];
  for (let i = 0; i < 20; i++) {
    await sleep(2000);
    cards = await s.evalSafe(`(() => Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")).map(c => (c.textContent || "").slice(0, 50)))()`);
    if (cards && cards.length) break;
  }
  console.log("CARDS AFTER WAIT:", JSON.stringify(cards));
  const clicked = await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const c = cards.find(x => (x.textContent || "").includes("Main Table"));
    if (c) { c.scrollIntoView({ block: "center" }); c.click(); }
    return !!c;
  })()`);
  console.log("CLICKED:", clicked);
  await sleep(6000);
  await dismissAll(s);
  await openTab(s, "music");
  await sleep(4000);
  const status = await s.evalSafe(`(() => { const el = document.querySelector("#tab-music [data-music-status]"); return el ? el.textContent.trim() : null; })()`);
  const tracks = await s.evalSafe(`(() => document.querySelectorAll("#tab-music [data-music-track-play]").length)()`);
  console.log("MUSIC STATUS:", JSON.stringify(status), "TRACK BTNS:", tracks);
  await s.close();
  process.exit(0);
})().catch(e => { console.log("DEBUG ERROR " + String(e && e.stack || e).slice(0, 500)); process.exit(1); });
