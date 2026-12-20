#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const p2 = await launch("batch-debug5");
  await signIn(p2, "rig-p2@test.local", "TestRig-2026!");
  for (let i = 0; i < 8; i++) {
    const hit = await p2.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await p2.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await p2.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await p2.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await p2.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
  await sleep(3500);
  const dump = await p2.evalSafe(`(() => Array.from(document.querySelectorAll("#tab-characters .card")).map(c => ({
    head: (c.querySelector(".npc-summary, .sheet-head, h3, h4") || {}).textContent ? (c.querySelector(".npc-summary, .sheet-head, h3, h4").textContent || "").replace(/\\s+/g, " ").slice(0, 40) : (c.textContent || "").replace(/\\s+/g, " ").slice(0, 40),
    edit: !!c.querySelector("[data-edit]"), leave: !!c.querySelector("[data-leave-table]"), kick: !!c.querySelector("[data-kick-character]")
  })))()`);
  console.log(JSON.stringify(dump, null, 1));
  await p2.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
