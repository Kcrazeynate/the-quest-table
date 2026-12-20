#!/usr/bin/env node
// Probe G: diagnostics-grade re-drives for 168, 146b, 132, 155.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
function result(item, ok, detail) { console.log("RESULT " + item + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 260)); }
async function dismissCharChoice(s) {
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(500);
}
async function toTable(s, re) {
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => ${re}.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await dismissCharChoice(s);
}

(async () => {
  // ---- 168 with live stylesheet inspection
  const dm = await launch("batchg-dm");
  await signIn(dm, "rig-dm@test.local", PW);
  await dismissCharChoice(dm);
  await toTable(dm, /Main Table/);
  await dm.evalSafe(`(() => { const b = document.querySelector("#music-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  const m = await dm.evalSafe(`(() => {
    const panel = document.querySelector("#music-panel");
    const sel = panel.querySelector("#music-mode-select");
    const row = sel.closest(".music-mode-row");
    const hint = Array.from(panel.querySelectorAll("p.hint")).find(p => (p.textContent || "").includes("Music credits"));
    let ruleFound = null;
    try {
      for (const sheet of document.styleSheets) {
        let rules; try { rules = sheet.cssRules; } catch (e) { continue; }
        for (const r of rules) { if (r.selectorText === ".music-mode-row") ruleFound = r.style.marginBottom || r.cssText; }
      }
    } catch (e) { ruleFound = "ERR " + e; }
    const sr = sel.getBoundingClientRect(), hr = hint.getBoundingClientRect();
    return { gap: Math.round((hr.top - sr.bottom) * 10) / 10, rowMargin: getComputedStyle(row).marginBottom, ruleFound, rowHidden: row.classList.contains("hidden") };
  })()`);
  result("168", !!(m && m.gap >= 5), JSON.stringify(m));
  await dm.close();

  // ---- 146b with forced reflow + rule inspection
  const p1 = await launch("batchg-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissCharChoice(p1);
  await p1.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  const t = await p1.evalSafe(`(() => {
    const b = document.querySelector("[data-aichat-id]");
    if (!b) return { nobtn: true };
    b.click();
    void b.offsetHeight;
    const cs = getComputedStyle(b);
    let ruleFound = null;
    try {
      for (const sheet of document.styleSheets) {
        let rules; try { rules = sheet.cssRules; } catch (e) { continue; }
        for (const r of rules) { if (r.selectorText && r.selectorText.indexOf("aichat-playing") !== -1) ruleFound = r.selectorText + " => " + r.style.background; }
      }
    } catch (e) { ruleFound = "ERR " + e; }
    return { label: b.textContent.trim(), cls: b.className, bg: cs.backgroundColor, color: cs.color, ruleFound };
  })()`);
  result("146b", !!(t && t.label === "Pause" && /aichat-playing/.test(t.cls || "") && t.bg === "rgb(223, 174, 69)"), JSON.stringify(t));
  await p1.close();

  // ---- 132 Rigella, longer waits + button dump
  const p2 = await launch("batchg-p2");
  await signIn(p2, "rig-p2@test.local", PW);
  await dismissCharChoice(p2);
  await p2.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
  await sleep(3500);
  const btnInfo = await p2.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigella")); if (!card) return { nocard: true }; const t = card.querySelector("[data-card-toggle]"); if (t) t.click(); const b = card.querySelector("[data-leave-table]"); return { btn: !!b, val: b ? b.dataset.leaveTable : null }; })()`);
  await sleep(1000);
  if (btnInfo && btnInfo.btn) {
    await p2.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigella")); const b = card && card.querySelector("[data-leave-table]"); if (b) b.click(); return true; })()`);
  }
  await sleep(3000);
  const dlg = await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ").slice(0, 240) : ""; })()`);
  await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); if (!d) return false; const b = Array.from(d.querySelectorAll("button")).find(x => /cancel/i.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
  result("132-rigella", !!dlg && /Rigella/.test(dlg) && !/last character/i.test(dlg), "btn=" + JSON.stringify(btnInfo) + " confirm=" + dlg);
  await p2.close();

  // ---- 155 with gate-state sampling
  const fr = await launch("batchg-fresh");
  await fr.goto("/index.html"); await sleep(3000);
  await fr.evalSafe(`(() => { const t = document.querySelector("#auth-toggle-mode"); if (t) t.click(); return true; })()`);
  await sleep(800);
  const stamp = Date.now();
  const email = "rig-new-" + stamp + "@example.com";
  await fr.setValue("#auth-email", email);
  await fr.setValue("#auth-gamertag", "RigNew" + String(stamp).slice(-5));
  await fr.setValue("#auth-password", "RigSignup-2026!");
  await fr.evalSafe(`(() => { window.__trace = []; const snap = () => { const vis = id => { const el = document.querySelector(id); return !!el && !el.classList.contains("hidden"); }; window.__trace.push({ t: Date.now() % 100000, success: vis("#auth-success"), form: vis("#auth-form"), app: vis("#app"), err: (document.querySelector("#auth-error") || {}).textContent || "", note: (document.querySelector("#auth-note") || {}).textContent || "" }); }; snap(); window.__traceTimer = setInterval(snap, 700); return true; })()`);
  await fr.evalSafe(`(() => { const b = document.querySelector("#auth-signin-btn"); if (b) b.click(); return true; })()`);
  await sleep(8000);
  const trace = await fr.evalSafe(`(() => { clearInterval(window.__traceTimer); return window.__trace || []; })()`);
  const sawSuccess = (trace || []).some(x => x.success);
  const successText = await fr.evalSafe(`(() => (document.querySelector("#auth-success-text") || {}).textContent || "")()`);
  result("155", sawSuccess && successText.indexOf(email) !== -1, "sawSuccess=" + sawSuccess + " text=" + successText.slice(0, 120) + " trace=" + JSON.stringify((trace || []).filter(x => x.success || x.err || x.app).slice(0, 4)));
  await fr.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
