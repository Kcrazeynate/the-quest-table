#!/usr/bin/env node
// CHECKER 132 diagnostic 2: dump leave-control ids + active campaign over time.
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
  const s = await launch("chk6-132diag");
  await signIn(s, "rig-p2@test.local", PW);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 8; i++) {
    const st = await s.evalSafe(`(() => {
      const hdr = document.querySelector("#campaign-title, .campaign-name, #current-campaign-name");
      return {
        lsCampaign: localStorage.getItem("hub-campaign") || sessionStorage.getItem("hub-campaign") || "",
        headerText: (document.querySelector("header") || {}).innerText ? document.querySelector("header").innerText.slice(0, 90) : "",
        leaveIds: Array.from(document.querySelectorAll("[data-leave-table]")).map(b => b.getAttribute("data-leave-table")),
        hasRigella: (document.querySelector("#tab-characters") || {}).innerText ? document.querySelector("#tab-characters").innerText.includes("Rigella") : false
      };
    })()`);
    console.log("poll " + i + ": " + JSON.stringify(st));
    if (st && st.leaveIds && st.leaveIds.length) break;
    await sleep(2500);
  }
  await s.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
