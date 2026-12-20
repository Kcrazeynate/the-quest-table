#!/usr/bin/env node
// Debug: one DM session — where does it land, what does music show?
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
(async () => {
  const s = await launch("recheck165-debug");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1500);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(6000);
  const cards = await s.evalSafe(`(() => Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")).map(c => (c.textContent || "").slice(0, 60)))()`);
  console.log("CARDS:", JSON.stringify(cards));
  const clicked = await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const c = cards.find(x => (x.textContent || "").includes("Main Table"));
    if (c) { c.scrollIntoView({ block: "center" }); c.click(); }
    return !!c;
  })()`);
  console.log("CLICKED MAIN TABLE:", clicked);
  await sleep(6000);
  const hdr = await s.evalSafe(`(() => { const el = document.querySelector("#campaign-name, .campaign-title, #current-campaign-name, header .title"); return el ? el.textContent.trim().slice(0, 80) : null; })()`);
  console.log("HEADER:", JSON.stringify(hdr));
  await openTab(s, "music");
  await sleep(4000);
  const status = await s.evalSafe(`(() => { const el = document.querySelector("#tab-music [data-music-status]"); return el ? el.textContent.trim() : null; })()`);
  const tracks = await s.evalSafe(`(() => document.querySelectorAll("#tab-music [data-music-track-play]").length)()`);
  const label = await s.evalSafe(`(() => { const el = document.querySelector("#tab-music [data-music-play-label]"); return el ? el.textContent.trim() : null; })()`);
  console.log("MUSIC STATUS:", JSON.stringify(status), "TRACK BTNS:", tracks, "LABEL:", JSON.stringify(label));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("DEBUG ERROR " + String(e && e.stack || e).slice(0, 500)); process.exit(1); });
