#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn, openTab, switchToCampaign } = require("./util");
(async () => {
  const s = await launch("group2-debug4");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  for (let i = 0; i < 60; i++) {
    const up = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
    if (up === true) break;
    await sleep(2000);
  }
  const sw = await switchToCampaign(s, "TEST RIG — Main Campaign");
  console.log("switch:", sw);
  await sleep(2000);
  const before = await s.evalSafe(`(() => {
    const p = document.getElementById("tab-board");
    return { cls: p.className, display: getComputedStyle(p).display,
             current: (document.querySelector("#campaign-settings-name") || {}).value || (document.querySelector("#tab-campaigns h3") || {}).textContent || null,
             homePicker: (() => { const sel = document.querySelector("#home-campaign-select"); return sel ? sel.value : null; })() };
  })()`);
  console.log("BEFORE TAB:", JSON.stringify(before));
  await openTab(s, "board");
  await sleep(3000);
  const after = await s.evalSafe(`(() => {
    const p = document.getElementById("tab-board");
    const list = document.getElementById("messages-list");
    const r = list.getBoundingClientRect();
    return { cls: p.className, display: getComputedStyle(p).display, listRect: [r.top, r.bottom, r.height],
             listTextLen: (list.innerText || "").length, dockOn: document.body.classList.contains("composer-dock-on") };
  })()`);
  console.log("AFTER TAB board:", JSON.stringify(after));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR", e && e.message); process.exit(2); });
