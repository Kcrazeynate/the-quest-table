#!/usr/bin/env node
// CHECKER diagnostic: where does a rig-dm session stall?
const { launch, sleep, waitFor } = require("./drive");
const { signIn } = require("./util");
const waitSoft = (fn, timeout, step) => waitFor(fn, timeout, step).catch(() => false);
(async () => {
  const s = await launch("fix173-checker-dm");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  console.log("SIGNED-IN, summary:", JSON.stringify(s.summary()).slice(0, 300));
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 6; i++) {
    await sleep(10000);
    const st = await s.evalSafe(`(() => {
      const list = document.querySelector("#profile-campaigns-list");
      return {
        cards: list ? list.querySelectorAll(".profile-campaign-card").length : -1,
        text: list ? (list.textContent || "").replace(/\s+/g, " ").slice(0, 160) : "no list",
        bodyHead: (document.body.innerText || "").slice(0, 120).replace(/\s+/g, " ")
      };
    })()`);
    console.log("T+" + (i + 1) * 10 + "s", JSON.stringify(st), "reqs:", JSON.stringify(s.summary()).slice(0, 200));
    if (st && st.cards > 0) break;
  }
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
