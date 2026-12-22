#!/usr/bin/env node
// Quick check: with battle_state.terminal_result already recorded
// (defeat phase just ran), does the tracker face render the decided
// banner "Defeat — that fight is over." on a fresh battle-tab visit?
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
async function waitShell(s) {
  for (let i = 0; i < 60; i++) {
    const up = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
    if (up === true) return true;
    await sleep(2000);
  }
  return false;
}
async function openTab2(s, tab) {
  await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="' + "` + tab + `" + '"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 30; i++) {
    const act = await s.evalSafe(`(() => { const p = document.querySelector("#tab-" + "` + tab + `"); return !!p && p.classList.contains("active"); })()`);
    if (act === true) { await sleep(1200); return true; }
    await sleep(700);
  }
  return false;
}
(async () => {
  const s = await launch("group2-banner");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  if (!(await waitShell(s))) { console.log("NOT-RUN: shell never loaded"); process.exit(3); }
  await openTab2(s, "campaigns");
  for (let i = 0; i < 40; i++) {
    const clicked = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
      const card = cards.find(c => (c.textContent || "").includes("TEST RIG — Main Campaign") && (c.textContent || "").includes("Switch to this campaign"));
      if (!card) return false;
      const btn = Array.from(card.querySelectorAll("button")).find(b => (b.textContent || "").includes("Switch to this campaign"));
      if (!btn) return false;
      btn.click(); return true;
    })()`);
    if (clicked === true) break;
    const current = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
      return cards.some(c => (c.textContent || "").includes("TEST RIG — Main Campaign") && (c.textContent || "").includes("Current campaign"));
    })()`);
    if (current === true) break;
    await sleep(900);
  }
  await sleep(2500);
  await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent||"").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await openTab2(s, "battle");
  let found = false, snippet = "";
  for (let i = 0; i < 20 && !found; i++) {
    const r = await s.evalSafe(`(() => {
      const t = document.querySelector("#tab-battle") ? document.querySelector("#tab-battle").innerText : "";
      const idx = t.indexOf("that fight is over");
      return { found: idx !== -1, snippet: idx !== -1 ? t.slice(Math.max(0, idx - 30), idx + 30) : t.slice(0, 200) };
    })()`);
    if (r && r.found) { found = true; snippet = r.snippet; }
    else if (r) snippet = r.snippet;
    if (!found) await sleep(1500);
  }
  console.log((found ? "PASS " : "FAIL ") + "198 banner renders on fresh battle-tab visit — " + snippet.replace(/\n/g, " | "));
  await s.close();
  process.exit(found ? 0 : 1);
})().catch(e => { console.log("BANNER PROBE ERROR", e && e.message); process.exit(2); });
