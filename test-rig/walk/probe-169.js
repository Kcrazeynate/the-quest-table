#!/usr/bin/env node
// Item 169 manual-zero drive (P1, Main campaign, Dice tab via
// the header dice button).
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const p1 = await launch("batch-169");
  await signIn(p1, "rig-p1@test.local", "TestRig-2026!");
  await p1.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`);
  for (let i = 0; i < 8; i++) {
    const hit = await p1.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await p1.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await p1.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await p1.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await p1.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(3500);
  const dz = await p1.evalSafe(`(async () => {
    const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click();
    await new Promise(r => setTimeout(r, 600));
    const roller = document.querySelector("#dice-roller");
    const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod");
    if (!src || !mod) return { missing: true, tab: sessionStorage.getItem("hub-current-tab") };
    const seen = [];
    for (const o of Array.from(src.options)) {
      src.value = o.value; src.dispatchEvent(new Event("change", { bubbles: true }));
      await new Promise(r => setTimeout(r, 350));
      seen.push(o.value + "=" + mod.value);
      if (mod.value !== "0" && mod.value !== "") break;
    }
    src.value = "manual"; src.dispatchEvent(new Event("change", { bubbles: true }));
    await new Promise(r => setTimeout(r, 600));
    const afterManual = mod.value;
    // Rebuild path: leave and return to the Dice tab with Manual
    // remembered as the current source.
    return { tab: sessionStorage.getItem("hub-current-tab"), roller: roller ? roller.value : null, seen, afterManual };
  })()`);
  const ok = !!(dz && dz.afterManual === "0" && (dz.seen || []).some(x => !/=0$/.test(x) && !/=$/.test(x)));
  console.log("RESULT 169 " + (ok ? "PASS" : "FAIL") + " " + JSON.stringify(dz).slice(0, 240));
  // Rebuild-with-manual: switch away and back; picker rebuilds and
  // applyModSource runs with Manual selected.
  await p1.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="home"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await p1.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(3500);
  const rb = await p1.evalSafe(`(() => { const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod"); return { source: src ? src.value : null, mod: mod ? mod.value : null }; })()`);
  console.log("RESULT 169-rebuild " + ((rb && rb.source === "manual" && rb.mod === "0") ? "PASS" : "FAIL") + " " + JSON.stringify(rb));
  await p1.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
