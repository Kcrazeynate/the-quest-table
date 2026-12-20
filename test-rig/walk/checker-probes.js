#!/usr/bin/env node
// INDEPENDENT CHECKER probes for the 2026-12-19 small-fix batch.
// Covers G2 (146b dark), G4 (169 full sequence), G5 (143),
// G3 (132 core scenario), G9 (142 retry path), G1 (155 attempt).
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
function result(tag, ok, detail) {
  console.log("RESULT " + tag + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 400));
}
async function dismissCharChoice(s) {
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(500);
}
async function gotoMain(s) {
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /Main Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await dismissCharChoice(s);
}

(async () => {
  // ---------- G2: 146b in the DARK theme (rig-p1, hub-theme=dark)
  try {
    const s = await launch("chk-dark");
    await s.goto("/index.html");
    await sleep(1200);
    await s.evalSafe(`localStorage.setItem("hub-theme", "dark")`);
    await signIn(s, "rig-p1@test.local", PW);
    await dismissCharChoice(s);
    await gotoMain(s);
    await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
    await sleep(3000);
    const before = await s.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); if (!b) return { nobtn: true, bodyCls: document.body.className }; const cs = getComputedStyle(b); return { label: b.textContent.trim(), cls: b.className, bg: cs.backgroundColor, color: cs.color, bodyCls: document.body.className }; })()`);
    await s.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); if (b) b.click(); return true; })()`);
    await sleep(900);
    const t = await s.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); if (!b) return { nobtn: true }; const cs = getComputedStyle(b); return { label: b.textContent.trim(), cls: b.className, bg: cs.backgroundColor, color: cs.color, bodyCls: document.body.className }; })()`);
    const gold = t && t.bg === "rgb(223, 174, 69)" && t.color === "rgb(33, 25, 16)";
    result("CHK-146b-dark", !!(t && !t.nobtn && /aichat-playing/.test(t.cls || "") && gold),
      "before=" + JSON.stringify(before) + " playing=" + JSON.stringify(t));
    await s.close();
  } catch (e) { result("CHK-146b-dark", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- G4: 169 full sequence (rig-p1, dice tab)
  try {
    const s = await launch("chk-dice");
    await signIn(s, "rig-p1@test.local", PW);
    await dismissCharChoice(s);
    await gotoMain(s);
    await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
    await sleep(3500);
    const dz = await s.evalSafe(`(async () => {
      const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click();
      await new Promise(r => setTimeout(r, 600));
      const roller = document.querySelector("#dice-roller");
      const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod");
      if (!src || !mod) return { missing: true };
      async function pick(v) { src.value = v; src.dispatchEvent(new Event("change", { bubbles: true })); await new Promise(r => setTimeout(r, 700)); return mod.value; }
      // find a non-zero auto-filled source
      let nz = null, nzVal = null;
      for (const o of Array.from(src.options)) {
        if (o.value === "manual") continue;
        const v = await pick(o.value);
        if (v !== "0" && v !== "" && v !== null) { nz = o.value; nzVal = v; break; }
      }
      if (!nz) return { noNonZero: true, roller: roller ? roller.value : null, options: Array.from(src.options).map(o => o.value) };
      const afterManual = await pick("manual");
      const refill = await pick(nz);
      const afterManual2 = await pick("manual");
      return { roller: roller ? roller.value : null, nzSource: nz, nzVal, afterManual, refill, afterManual2 };
    })()`);
    const ok = !!(dz && dz.nzVal && dz.afterManual === "0" && dz.refill === dz.nzVal && dz.afterManual2 === "0");
    result("CHK-169-sequence", ok, JSON.stringify(dz));
    await s.close();
  } catch (e) { result("CHK-169-sequence", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- G5: 143 computed style (DM, Story tab, both themes)
  try {
    const s = await launch("chk-143");
    await signIn(s, "rig-dm@test.local", PW);
    await dismissCharChoice(s);
    await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="story"]'); if (b) b.click(); return !!b; })()`);
    await sleep(4500);
    const readBtn = `(() => {
      const b = document.querySelector(".story-help-btn");
      if (!b) return { nobtn: true };
      const cs = getComputedStyle(b);
      const pa = getComputedStyle(b, "::after");
      const r = b.getBoundingClientRect();
      return { borderStyle: cs.borderStyle, borderWidth: cs.borderWidth, bg: cs.backgroundColor,
               shadow: cs.boxShadow, w: Math.round(r.width), h: Math.round(r.height),
               afterInset: pa.inset, afterContent: pa.content, theme: document.body.classList.contains("light") ? "light" : "dark" };
    })()`;
    const st1 = await s.evalSafe(readBtn);
    await s.evalSafe(`localStorage.setItem("hub-theme", "dark"); location.reload()`);
    await sleep(5000);
    await dismissCharChoice(s);
    await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="story"]'); if (b) b.click(); return !!b; })()`);
    await sleep(4500);
    const st2 = await s.evalSafe(readBtn);
    const judge = (st) => !!(st && !st.nobtn && (st.borderStyle === "none" || st.borderWidth === "0px") &&
      (st.bg === "transparent" || st.bg === "rgba(0, 0, 0, 0)") && st.w === 20 && st.h === 20);
    result("CHK-143-style", judge(st1) && judge(st2), "first=" + JSON.stringify(st1) + " second=" + JSON.stringify(st2));
    const shadowFree = (st) => st && (st.shadow === "none" || st.shadow === "");
    result("CHK-143-shadow", shadowFree(st1) && shadowFree(st2),
      "shadow1=" + (st1 && st1.shadow) + " shadow2=" + (st2 && st2.shadow));
    await s.close();
  } catch (e) { result("CHK-143-style", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- G9: 142 failure/retry path (DM, offline emulation)
  try {
    const s = await launch("chk-142");
    await signIn(s, "rig-dm@test.local", PW);
    await dismissCharChoice(s);
    await s.send("Network.enable");
    await s.send("Network.emulateNetworkConditions", { offline: true, latency: 0, downloadThroughput: 0, uploadThroughput: 0 });
    await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="story"]'); if (b) b.click(); return !!b; })()`);
    await sleep(6000);
    const off = await s.evalSafe(`(() => { const list = document.querySelector("#story-list"); const ov = document.querySelector("#story-loading-overlay"); const r = document.querySelector("#story-load-retry"); return { listText: list ? (list.innerText || "").slice(0, 120) : "nolist", retry: !!r, ovHidden: ov ? ov.classList.contains("hidden") : null }; })()`);
    await s.send("Network.emulateNetworkConditions", { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
    await s.evalSafe(`(() => { const r = document.querySelector("#story-load-retry"); if (r) r.click(); return true; })()`);
    await sleep(6000);
    const on = await s.evalSafe(`(() => { const list = document.querySelector("#story-list"); return { kids: list ? list.children.length : -1, text: list ? (list.innerText || "").slice(0, 100) : "" }; })()`);
    result("CHK-142-retry", !!(off && off.retry && /Could not load stories/.test(off.listText || "") && on && on.kids > 0),
      "offline=" + JSON.stringify(off) + " afterRetry=" + JSON.stringify(on));
    await s.close();
  } catch (e) { result("CHK-142-retry", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- G3: 132 core scenario (rig-p2: Rigella active + Rigold dismissed)
  try {
    const s = await launch("chk-132");
    await signIn(s, "rig-p2@test.local", PW);
    await dismissCharChoice(s);
    await gotoMain(s);
    await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
    await sleep(2500);
    const opened = await s.evalSafe(`(() => {
      const card = Array.from(document.querySelectorAll(".card")).find(c => (c.textContent || "").includes("Rigella"));
      if (!card) return { nocard: true, cards: document.querySelectorAll(".card").length };
      const head = card.querySelector("[data-card-toggle]") || card.querySelector(".card-head") || card;
      head.click();
      return { opened: true };
    })()`);
    await sleep(1500);
    const clicked = await s.evalSafe(`(() => {
      const btns = Array.from(document.querySelectorAll("[data-leave-table]"));
      const vis = btns.filter(b => b.offsetParent !== null);
      if (!vis.length) return { noleave: true, total: btns.length };
      vis[0].click();
      return { clicked: true };
    })()`);
    await sleep(2500);
    const dlg = await s.evalSafe(`(() => {
      const m = document.querySelector("#app-dialog-modal");
      const t = document.querySelector("#app-dialog-title");
      const b = document.querySelector("#app-dialog-body") || (m ? m.querySelector("p") : null);
      return { visible: !!m && !m.classList.contains("hidden"), title: t ? t.textContent : "", body: b ? b.textContent : (m ? (m.innerText || "").slice(0, 300) : "") };
    })()`);
    // Cancel out — never confirm the leave.
    await s.evalSafe(`(() => { const m = document.querySelector("#app-dialog-modal"); if (!m) return false; const b = Array.from(m.querySelectorAll("button")).find(x => /Cancel/.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
    const fullExitWording = dlg && /last character/i.test(dlg.body || "");
    result("CHK-132-scenario", !!(dlg && dlg.visible && !fullExitWording),
      "opened=" + JSON.stringify(opened) + " clicked=" + JSON.stringify(clicked) + " dialog=" + JSON.stringify(dlg));
    await s.close();
  } catch (e) { result("CHK-132-scenario", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- G1: 155 sign-up attempt (fresh session, gmail address)
  try {
    const s = await launch("chk-155");
    await s.goto("/index.html");
    await sleep(3000);
    await s.evalSafe(`(() => { const t = document.querySelector("#auth-toggle-mode"); if (t) t.click(); return true; })()`);
    await sleep(800);
    const stamp = Date.now();
    const email = "rigcheck" + stamp + "@gmail.com";
    await s.setValue("#auth-email", email);
    const gt = await s.evalSafe(`!!document.querySelector("#auth-gamertag")`);
    if (gt === true) await s.setValue("#auth-gamertag", "RigCheck" + String(stamp).slice(-5));
    await s.setValue("#auth-password", "RigSignup-2026!");
    await s.evalSafe(`(() => { const b = document.querySelector("#auth-signin-btn"); if (b) b.click(); return true; })()`);
    await sleep(7000);
    const su = await s.evalSafe(`(() => { const p = document.querySelector("#auth-success"); const tx = document.querySelector("#auth-success-text"); const e = document.querySelector("#auth-error"); const n = document.querySelector("#auth-note"); return { panel: !!p && !p.classList.contains("hidden"), text: tx ? tx.textContent : "", err: e && !e.classList.contains("hidden") ? e.textContent : "", note: n && !n.classList.contains("hidden") ? n.textContent : "" }; })()`);
    let dismissOk = "";
    if (su && su.panel) {
      await s.evalSafe(`(() => { const b = document.querySelector("#auth-success-btn"); if (b) b.click(); return true; })()`);
      await sleep(900);
      dismissOk = await s.evalSafe(`(() => { const f = document.querySelector("#auth-form"); const p = document.querySelector("#auth-success"); return "formBack=" + (!!f && !f.classList.contains("hidden")) + " panelGone=" + (!!p && p.classList.contains("hidden")); })()`);
    }
    result("CHK-155-signup", !!(su && su.panel && su.text.indexOf(email) !== -1), JSON.stringify(su) + " " + dismissOk);
    await s.close();
  } catch (e) { result("CHK-155-signup", false, "ERROR " + String(e).slice(0, 200)); }

  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
