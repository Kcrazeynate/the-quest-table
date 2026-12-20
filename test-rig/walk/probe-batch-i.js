#!/usr/bin/env node
// Final drives: 171 (Initiative source) + 146b (light-twin gold
// background) + 155 retry (clone rate limit may have cooled).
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
  const p1 = await launch("batchi-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissCharChoice(p1);
  await p1.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await p1.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await p1.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await dismissCharChoice(p1);
  // 171
  await p1.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(3500);
  const dz = await p1.evalSafe(`(async () => {
    const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click();
    await new Promise(r => setTimeout(r, 600));
    const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod");
    if (!src || !mod) return { missing: true };
    const labels = Array.from(src.options).map(o => o.value + "|" + o.textContent);
    async function pick(v) { src.value = v; src.dispatchEvent(new Event("change", { bubbles: true })); await new Promise(r => setTimeout(r, 600)); return mod.value; }
    const dex = await pick("ab:dex");
    const init = await pick("initiative");
    return { labels: labels.filter(x => /initiative|^ab:dex/.test(x)), dex, init };
  })()`);
  result("171", !!(dz && dz.init !== undefined && dz.init === dz.dex && (dz.labels || []).some(x => /^initiative\|Initiative/.test(x))), JSON.stringify(dz));
  // 146b re-check (light theme is the rig default)
  await p1.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  const t = await p1.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); if (!b) return { nobtn: true }; b.click(); void b.offsetHeight; const cs = getComputedStyle(b); return { label: b.textContent.trim(), cls: b.className, bg: cs.backgroundColor, color: cs.color, theme: document.body.className }; })()`);
  result("146b", !!(t && t.label === "Pause" && t.bg === "rgb(223, 174, 69)" && t.color === "rgb(33, 25, 16)"), JSON.stringify(t));
  await p1.close();

  // 155 retry
  const fr = await launch("batchi-fresh");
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
  const su = await fr.evalSafe(`(() => { const p = document.querySelector("#auth-success"); const tx = document.querySelector("#auth-success-text"); const e = document.querySelector("#auth-error"); return { panel: !!p && !p.classList.contains("hidden"), text: tx ? tx.textContent : "", err: e && !e.classList.contains("hidden") ? e.textContent : "" }; })()`);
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
