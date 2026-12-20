#!/usr/bin/env node
// CHECKER 132 diagnostic: what does P2's Main Characters tab actually render?
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
async function dismissCharChoice(s) {
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(500);
}
(async () => {
  const s = await launch("chk4-132diag");
  await signIn(s, "rig-p2@test.local", PW);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  const clicked = await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) { c.click(); return c.textContent.slice(0, 80); } return "nocard:" + cards.length; })()`);
  console.log("campaign card:", JSON.stringify(clicked));
  await sleep(3500);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 10; i++) {
    const st = await s.evalSafe(`(() => {
      const panel = document.querySelector("#tab-characters");
      return {
        tab: sessionStorage.getItem("hub-current-tab"),
        campaign: (document.querySelector("#campaign-name") || {}).textContent || "",
        leaveBtns: document.querySelectorAll("[data-leave-table]").length,
        cards: panel ? panel.querySelectorAll(".card").length : -1,
        hasRigella: panel ? (panel.innerText || "").includes("Rigella") : false,
        snippet: panel ? (panel.innerText || "").slice(0, 200) : ""
      };
    })()`);
    console.log("poll " + i + ": " + JSON.stringify(st));
    if (st && st.leaveBtns > 0) break;
    await sleep(2500);
  }
  await s.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
