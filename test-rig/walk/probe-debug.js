#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const PW = "TestRig-2026!";
(async () => {
  const dm = await launch("batch-debug");
  await signIn(dm, "rig-dm@test.local", PW);
  await dm.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`);
  const dump = async (label) => {
    const d = await dm.evalSafe(`(() => ({
      tab: sessionStorage.getItem("hub-current-tab"),
      bodyClass: document.body.className,
      profileHidden: (document.querySelector("#home-profile-view") || {}).classList ? document.querySelector("#home-profile-view").classList.contains("hidden") : "?",
      tablesCount: document.querySelectorAll("#profile-campaigns-list .profile-campaign-card").length,
      tablesHtmlLen: (document.querySelector("#profile-campaigns-list") || {}).innerHTML ? document.querySelector("#profile-campaigns-list").innerHTML.length : -1,
      logKids: document.querySelectorAll("#log-list > *").length,
      logFormVis: (() => { const f = document.querySelector("#log-form"); return !!f && f.offsetParent !== null; })(),
      questsHint: (document.querySelector("#quests-hint") || {}).textContent || "",
      questKids: document.querySelectorAll("#quests-list > *").length
    }))()`);
    console.log(label, JSON.stringify(d));
  };
  await dump("after-signin");
  await openTab(dm, "home"); await sleep(1200);
  await dm.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  await dump("after-pill");
  await dm.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await dump("after-tables-tab");
  await openTab(dm, "log"); await sleep(2500);
  await dump("after-log-tab");
  await openTab(dm, "quests"); await sleep(2500);
  await dump("after-quests-tab");
  await dm.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
