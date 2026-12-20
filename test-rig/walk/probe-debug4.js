#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const p1 = await launch("batch-debug4");
  await signIn(p1, "rig-p1@test.local", "TestRig-2026!");
  await p1.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
  // switch to Main via tables card
  await p1.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await p1.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await p1.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await p1.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="dice"]'); if (b) b.click(); return !!b; })()`);
  await sleep(3500);
  const d = await p1.evalSafe(`(() => {
    const roller = document.querySelector("#dice-roller");
    const src = document.querySelector("#dice-mod-source");
    return { tab: sessionStorage.getItem("hub-current-tab"),
      rollerOpts: roller ? Array.from(roller.options).map(o => o.value) : null,
      rollerVal: roller ? roller.value : null,
      srcOpts: src ? Array.from(src.options).map(o => o.value).slice(0, 8) : null,
      trayMsg: (document.querySelector("#dice-tray-msg") || {}).textContent || "" };
  })()`);
  console.log(JSON.stringify(d));
  await p1.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
