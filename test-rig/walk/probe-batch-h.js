#!/usr/bin/env node
// Probe H: last three — 132 via the button's own name attribute
// (after an explicit Main Table switch), 146b cascade winner,
// 155 with a gmail-domain address.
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

(async () => {
  // ---- 132: P2 on Main, leave button found by its name attr
  const p2 = await launch("batchh-p2");
  await signIn(p2, "rig-p2@test.local", PW);
  await dismissCharChoice(p2);
  await p2.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await p2.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await p2.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await dismissCharChoice(p2);
  await p2.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
  await sleep(3500);
  const btns = await p2.evalSafe(`(() => Array.from(document.querySelectorAll("[data-leave-table]")).map(b => b.dataset.leaveName))()`);
  await p2.evalSafe(`(() => { const b = Array.from(document.querySelectorAll("[data-leave-table]")).find(x => x.dataset.leaveName === "Rigella"); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  const dlg = await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ").slice(0, 240) : ""; })()`);
  await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); if (!d) return false; const b = Array.from(d.querySelectorAll("button")).find(x => /cancel/i.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
  result("132-rigella", !!dlg && /Rigella/.test(dlg) && !/last character/i.test(dlg), "leaveBtns=" + JSON.stringify(btns) + " confirm=" + dlg);
  await p2.close();

  // ---- 146b cascade: which rule wins the background?
  const p1 = await launch("batchh-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissCharChoice(p1);
  await p1.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  const cas = await p1.evalSafe(`(() => {
    const b = document.querySelector("[data-aichat-id]");
    if (!b) return { nobtn: true };
    if (!b.classList.contains("aichat-playing")) b.classList.add("aichat-playing");
    const hits = [];
    for (const sheet of document.styleSheets) {
      let rules; try { rules = sheet.cssRules; } catch (e) { continue; }
      for (const r of rules) {
        if (!r.selectorText || !r.style || !r.style.background) continue;
        let match = false;
        try { match = b.matches(r.selectorText); } catch (e) {}
        if (match) hits.push(r.selectorText.slice(0, 80) + " => " + r.style.background);
      }
    }
    void b.offsetHeight;
    return { bg: getComputedStyle(b).backgroundColor, hits: hits.slice(-6) };
  })()`);
  console.log("CASCADE " + JSON.stringify(cas).slice(0, 500));
  await p1.close();

  // ---- 155 with @gmail.com
  const fr = await launch("batchh-fresh");
  await fr.goto("/index.html"); await sleep(3000);
  await fr.evalSafe(`(() => { const t = document.querySelector("#auth-toggle-mode"); if (t) t.click(); return true; })()`);
  await sleep(800);
  const stamp = Date.now();
  const email = "rignew" + stamp + "@gmail.com";
  await fr.setValue("#auth-email", email);
  await fr.setValue("#auth-gamertag", "RigNew" + String(stamp).slice(-5));
  await fr.setValue("#auth-password", "RigSignup-2026!");
  await fr.evalSafe(`(() => { const b = document.querySelector("#auth-signin-btn"); if (b) b.click(); return true; })()`);
  await sleep(6000);
  const su = await fr.evalSafe(`(() => { const p = document.querySelector("#auth-success"); const t = document.querySelector("#auth-success-text"); const e = document.querySelector("#auth-error"); return { panel: !!p && !p.classList.contains("hidden"), text: t ? t.textContent : "", err: e && !e.classList.contains("hidden") ? e.textContent : "" }; })()`);
  let dismissOk = "";
  if (su && su.panel) {
    await fr.evalSafe(`(() => { const b = document.querySelector("#auth-success-btn"); if (b) b.click(); return true; })()`);
    await sleep(900);
    dismissOk = await fr.evalSafe(`(() => { const f = document.querySelector("#auth-form"); return "formBack=" + (!!f && !f.classList.contains("hidden")); })()`);
  }
  result("155", !!(su && su.panel && su.text.indexOf(email) !== -1), JSON.stringify(su) + " " + dismissOk);
  await fr.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
