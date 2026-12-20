#!/usr/bin/env node
// Item 168 re-measure: music pop-out, gap between the Music
// mode select and the credits line beneath it (DM, Main table).
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const dm = await launch("batch-168");
  await signIn(dm, "rig-dm@test.local", "TestRig-2026!");
  await dm.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`);
  for (let i = 0; i < 8; i++) {
    const hit = await dm.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await dm.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await dm.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await dm.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await dm.evalSafe(`(() => { const b = document.querySelector("#music-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  const m = await dm.evalSafe(`(() => {
    const panel = document.querySelector("#music-panel");
    const sel = document.querySelector("#music-mode-select");
    const hint = document.querySelector("#music-credits-hint");
    const row = sel ? sel.closest(".music-mode-row") : null;
    const cs = row ? getComputedStyle(row) : null;
    return {
      panelVisible: !!panel && !panel.classList.contains("hidden"),
      selBottom: sel ? Math.round(sel.getBoundingClientRect().bottom * 10) / 10 : null,
      hintTop: hint ? Math.round(hint.getBoundingClientRect().top * 10) / 10 : null,
      gap: (sel && hint) ? Math.round((hint.getBoundingClientRect().top - sel.getBoundingClientRect().bottom) * 10) / 10 : null,
      rowMarginBottom: cs ? cs.marginBottom : null
    };
  })()`);
  console.log("RESULT 168 " + ((m && m.panelVisible && m.gap >= 5) ? "PASS" : "FAIL") + " " + JSON.stringify(m));
  await dm.shot("batch-168-after");
  await dm.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
