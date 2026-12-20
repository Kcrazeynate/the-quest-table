#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
(async () => {
  const s = await launch("fix173-debug");
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await sleep(1000);
  const home = await s.evalSafe(`(() => ({
    tab: sessionStorage.getItem("hub-current-tab"),
    homeSelect: Array.from((document.querySelector("#home-campaign-select") || {}).options || []).map(o => o.text + "=" + o.value),
    bodyStart: (document.body.innerText || "").slice(0, 300)
  }))()`);
  console.log("HOME", JSON.stringify(home, null, 1));
  await openTab(s, "campaigns");
  await sleep(6000);
  const dump = await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#tab-campaigns .card")).map(c => (c.textContent || "").replace(/\\s+/g, " ").slice(0, 120));
    const tabEl = document.querySelector("#tab-campaigns");
    return { tabHidden: tabEl ? tabEl.classList.contains("hidden") : "no-tab", cardCount: cards.length, cards,
      tabText: tabEl ? (tabEl.innerText || "").slice(0, 400) : "" };
  })()`);
  console.log("CAMPAIGNS", JSON.stringify(dump, null, 1));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
