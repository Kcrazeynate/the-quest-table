#!/usr/bin/env node
// CHECKER 132, third attempt — walk-style: click the leave control
// by character id from the Characters tab, read #app-dialog-text,
// then CANCEL (never confirm).
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
const RIGELLA = "71570000-0000-4000-8000-000000000111";
function result(tag, ok, detail) {
  console.log("RESULT " + tag + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 420));
}
async function dismissCharChoice(s) {
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(500);
}
(async () => {
  try {
    const s = await launch("chk3-132");
    await signIn(s, "rig-p2@test.local", PW);
    await dismissCharChoice(s);
    // go to Main campaign via profile campaigns (same route as before)
    await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
    await sleep(1200);
    await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
    await sleep(2500);
    await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
    await sleep(3500);
    await dismissCharChoice(s);
    await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
    await sleep(2500);
    const exists = await s.evalSafe(`!!document.querySelector('[data-leave-table="${RIGELLA}"]')`);
    if (exists !== true) { result("CHK3-132-scenario", false, "leave control not in DOM, exists=" + JSON.stringify(exists)); await s.close(); process.exit(0); }
    await s.clickSel(`[data-leave-table="${RIGELLA}"]`);
    let dlg = null;
    for (let i = 0; i < 14; i++) {
      dlg = await s.evalSafe(`(() => {
        const m = document.querySelector("#app-dialog-modal");
        if (!m || m.classList.contains("hidden")) return { visible: false };
        const t = document.querySelector("#app-dialog-text");
        const ok = document.querySelector("#app-dialog-ok");
        return { visible: true, text: t ? t.textContent : "", okLabel: ok ? ok.textContent : "" };
      })()`);
      if (dlg && dlg.visible) break;
      await sleep(1000);
    }
    // Cancel — never confirm.
    await s.evalSafe(`(() => { const c = document.querySelector("#app-dialog-cancel"); if (c) c.click(); return true; })()`);
    const fullExit = dlg && /last character/i.test(dlg.text || "");
    result("CHK3-132-scenario", !!(dlg && dlg.visible && !fullExit), "dialog=" + JSON.stringify(dlg));
    await s.close();
  } catch (e) { result("CHK3-132-scenario", false, "ERROR " + String(e).slice(0, 250)); }
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
