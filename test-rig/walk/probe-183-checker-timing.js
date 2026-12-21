#!/usr/bin/env node
// Checker timing diagnostic: when do the profile campaign cards
// actually render, and what does their textContent hold?
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const t0 = Date.now();
  const ts = () => Math.round((Date.now() - t0) / 100) / 10;
  const s = await launch("fix183-checker-timing");
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  console.log(ts(), "signed in");
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  console.log(ts(), "tab clicked");
  for (let i = 0; i < 40; i++) {
    const st = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
      return {
        n: cards.length,
        hit: cards.some(c => (c.textContent || "").includes("AI Table")),
        first: cards.length ? (cards[0].textContent || "").replace(/\\s+/g, " ").slice(0, 60) : "",
        listHtml: (() => { const l = document.querySelector("#profile-campaigns-list"); return l ? (l.textContent || "").replace(/\\s+/g, " ").slice(0, 80) : "no-list"; })()
      };
    })()`);
    console.log(ts(), JSON.stringify(st));
    if (st && st.hit) break;
    await sleep(5000);
  }
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
