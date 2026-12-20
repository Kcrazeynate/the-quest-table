#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const dm = await launch("batch-debug3");
  await signIn(dm, "rig-dm@test.local", "TestRig-2026!");
  const state = async (label) => {
    const d = await dm.evalSafe(`(() => {
      const m = document.querySelector("#party-char-choice-modal");
      const b = document.querySelector('.tab-btn[data-tab="log"]');
      const p = document.querySelector("#tab-log");
      return {
        modal: !!m && !m.classList.contains("hidden"),
        modalBtns: m ? Array.from(m.querySelectorAll("button")).map(x => (x.textContent || "").trim()) : [],
        tab: sessionStorage.getItem("hub-current-tab"),
        btnVis: !!b && b.offsetParent !== null,
        logHidden: !!p && p.classList.contains("hidden"),
        body: document.body.className
      };
    })()`);
    console.log(label, JSON.stringify(d));
  };
  await state("t0-signin");
  await dm.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(1500);
  await state("t1-after-notyet");
  await dm.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="log"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2000);
  await state("t2-after-log-click");
  await sleep(3000);
  await state("t3-later");
  await dm.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
