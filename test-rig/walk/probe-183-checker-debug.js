#!/usr/bin/env node
const { launch, sleep, waitFor } = require("./drive");
const { signIn } = require("./util");
const waitSoft = (fn, timeout, step) => waitFor(fn, timeout, step).catch(() => false);
(async () => {
  const s = await launch("fix183-debug");
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const got = await waitSoft(async () => (await s.evalSafe(`document.querySelectorAll("#profile-campaigns-list .profile-campaign-card").length > 0`)) === true, 45000, 1000);
  console.log("CARDS-PRESENT:", got);
  const txt = await s.evalSafe(`(() => Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")).map(c => (c.textContent || "").replace(/\\s+/g, " ").slice(0, 110)).join(" || "))()`);
  console.log("CARDS:", JSON.stringify(txt));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
