#!/usr/bin/env node
// Final fix-up drives: 155 retry with a valid-domain address,
// 146b same-tick label read, 132 leaving the ACTIVE character
// (the discriminating case for the count fix).
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
function result(item, ok, detail) { console.log("RESULT " + item + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 240)); }
async function dismissCharChoice(s) {
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(500);
}

(async () => {
  // ---- 155 retry (@example.com passes the clone's validator)
  const fr = await launch("batchf-fresh");
  await fr.goto("/index.html"); await sleep(3000);
  await fr.evalSafe(`(() => { const t = document.querySelector("#auth-toggle-mode"); if (t) t.click(); return true; })()`);
  await sleep(800);
  const stamp = Date.now();
  const email = "rig-new-" + stamp + "@example.com";
  await fr.setValue("#auth-email", email);
  await fr.setValue("#auth-gamertag", "RigNew" + String(stamp).slice(-5));
  await fr.setValue("#auth-password", "RigSignup-2026!");
  await fr.evalSafe(`(() => { const b = document.querySelector("#auth-signin-btn"); if (b) b.click(); return true; })()`);
  await sleep(4500);
  const su = await fr.evalSafe(`(() => { const p = document.querySelector("#auth-success"); const t = document.querySelector("#auth-success-text"); const form = document.querySelector("#auth-form"); return { panel: !!p && !p.classList.contains("hidden"), text: t ? t.textContent : "", formHidden: !!form && form.classList.contains("hidden"), err: (document.querySelector("#auth-error") || {}).textContent || "" }; })()`);
  let voice = "";
  if (su && su.panel) {
    await fr.evalSafe(`(() => { const b = document.querySelector("#auth-success-btn"); if (b) b.click(); return true; })()`);
    await sleep(800);
    const back = await fr.evalSafe(`(() => { const form = document.querySelector("#auth-form"); const p = document.querySelector("#auth-success"); return { formBack: !!form && !form.classList.contains("hidden"), panelGone: !!p && p.classList.contains("hidden") }; })()`);
    await fr.evalSafe(`(() => { const b = document.querySelector("#auth-signin-btn"); if (b) b.click(); return true; })()`);
    await sleep(3000);
    voice = await fr.evalSafe(`(() => { const n = document.querySelector("#auth-note"); const e = document.querySelector("#auth-error"); return "back=" + JSON.stringify(${JSON.stringify("x")}) + " note[" + (n && !n.classList.contains("hidden") ? n.textContent : "") + "] errVisible=" + (!!e && !e.classList.contains("hidden")) + " backState=" + ""; })()`);
    voice = "back=" + JSON.stringify(back) + " " + voice;
  }
  result("155", !!(su && su.panel && su.formHidden && su.text.indexOf(email) !== -1), JSON.stringify(su) + " " + voice);
  await fr.close();

  // ---- 132 discriminating case: P2 leaves RIGELLA (the active
  // one); the dismissed Rigold row must make it a plain vault
  // leave, NOT a full exit.
  const p2 = await launch("batchf-p2");
  await signIn(p2, "rig-p2@test.local", PW);
  await dismissCharChoice(p2);
  await p2.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  await p2.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigella")); const t = card && card.querySelector("[data-card-toggle]"); if (t) t.click(); return true; })()`);
  await sleep(1000);
  await p2.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigella")); const b = card && card.querySelector("[data-leave-table]"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  const dlg = await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ").slice(0, 240) : ""; })()`);
  await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); if (!d) return false; const b = Array.from(d.querySelectorAll("button")).find(x => /cancel/i.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
  result("132-rigella", !!dlg && /Rigella/.test(dlg) && !/last character/i.test(dlg), "confirm=" + dlg);
  await p2.close();

  // ---- 146b same-tick: click Play and read the label in the
  // same synchronous eval (headless TTS dies too fast to read
  // later; the state is set synchronously by the handler).
  const p1 = await launch("batchf-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissCharChoice(p1);
  await p1.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  const tick = await p1.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); if (!b) return { nobtn: true }; b.click(); const cs = getComputedStyle(b); return { label: b.textContent.trim(), cls: b.className, bg: cs.backgroundColor, color: cs.color }; })()`);
  result("146b", !!(tick && tick.label === "Pause" && /aichat-playing/.test(tick.cls || "")), JSON.stringify(tick));
  await p1.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
