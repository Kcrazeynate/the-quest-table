#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
(async () => {
  const s = await launch("group2-debug2");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  await sleep(4000);
  const st = await s.evalSafe(`(() => {
    const sel = document.querySelector("#home-campaign-select");
    return {
      bodyClass: document.body.className,
      picker: sel ? { value: sel.value, options: Array.from(sel.options).map(o => o.textContent) } : null,
      mainCardBtn: (() => {
        const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
        const c = cards.find(x => (x.textContent||"").includes("Main Campaign"));
        return c ? c.textContent.replace(/\\s+/g," ").slice(0,200) : "no card yet";
      })()
    };
  })()`);
  console.log("STATE:", JSON.stringify(st, null, 1));
  await openTab(s, "campaigns");
  await sleep(4000);
  const cards = await s.evalSafe(`(() => Array.from(document.querySelectorAll("#tab-campaigns .card")).map(c => (c.textContent||"").replace(/\\s+/g," ").slice(0,90)))()`);
  console.log("CAMPAIGN CARDS:", JSON.stringify(cards, null, 1));
  await openTab(s, "board");
  await sleep(4000);
  const g = await s.evalSafe(`(() => {
    const list = document.getElementById("messages-list");
    const form = document.getElementById("message-form");
    const panel = document.getElementById("tab-board");
    if (!list || !form) return null;
    const lr = list.getBoundingClientRect(), fr = form.getBoundingClientRect();
    return { panelHidden: panel.classList.contains("hidden"), listRect: [lr.top, lr.bottom, lr.height], formRect: [fr.top, fr.bottom, fr.height],
             listOverflow: getComputedStyle(list).overflowY, dockOn: document.body.classList.contains("composer-dock-on"),
             listTextLen: (list.innerText||"").length };
  })()`);
  console.log("BOARD GEOMETRY:", JSON.stringify(g));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR", e && e.message); process.exit(2); });
