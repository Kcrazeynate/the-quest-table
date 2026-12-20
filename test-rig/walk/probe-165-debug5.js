#!/usr/bin/env node
const { launch, sleep } = require("./drive");
(async () => {
  const s = await launch("recheck165-debug5");
  await s.goto("/index.html");
  await sleep(2500);
  for (let i = 0; i < 14; i++) {
    const ready = (await s.evalSafe(`!!document.querySelector("#auth-email")`)) === true;
    if (ready) break;
    await s.evalSafe(`(() => { const b = document.querySelector("#home-signin-link") || document.querySelector("#auth-signin-btn"); if (b) b.click(); return !!b; })()`);
    await sleep(1400);
  }
  await s.setValue("#auth-email", "rig-dm@test.local");
  await s.setValue("#auth-password", "TestRig-2026!");
  await s.clickSel("#auth-signin-btn");
  await sleep(45000);
  const res = await s.evalSafe(`(() => performance.getEntriesByType("resource")
    .filter(e => e.name.includes("supabase.co"))
    .map(e => ({ url: e.name.replace("https://yenjnwgshqattyxbsnra.supabase.co", ""), dur: Math.round(e.duration), size: e.transferSize }))
    .slice(-40))()`);
  console.log("RESOURCES:", JSON.stringify(res, null, 1));
  const st = await s.evalSafe(`(() => ({ authForm: !!document.querySelector("#auth-email"), shell: !!document.querySelector("#profile-avatar-btn"), tabs: document.querySelectorAll(".tab-btn, [data-tab]").length }))()`);
  console.log("STATE:", JSON.stringify(st));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("DEBUG ERROR " + String(e && e.stack || e).slice(0, 500)); process.exit(1); });
