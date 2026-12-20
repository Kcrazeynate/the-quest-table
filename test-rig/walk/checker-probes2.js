#!/usr/bin/env node
// CHECKER probes round 2 — better staging for 146b-dark, 169, 143, 142, 132.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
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
  // ---------- 146b dark: real click with same-turn read + forced-class cascade read
  try {
    const s = await launch("chk2-dark");
    await s.goto("/index.html");
    await sleep(1200);
    await s.evalSafe(`localStorage.setItem("hub-theme", "dark")`);
    await signIn(s, "rig-p1@test.local", PW);
    await dismissCharChoice(s);
    await gotoMain(s);
    await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
    await sleep(3000);
    // (a) forced class: pure cascade question
    const forced = await s.evalSafe(`(() => {
      const b = document.querySelector("[data-aichat-id]");
      if (!b) return { nobtn: true, bodyCls: document.body.className };
      b.classList.add("aichat-playing");
      const cs = getComputedStyle(b);
      const out = { bg: cs.backgroundColor, color: cs.color, bodyCls: document.body.className };
      b.classList.remove("aichat-playing");
      return out;
    })()`);
    // (b) real click, read in the same JS turn, then poll for the Pause window
    const clickRead = await s.evalSafe(`(() => {
      const b = document.querySelector("[data-aichat-id]");
      if (!b) return { nobtn: true };
      b.click();
      const cs = getComputedStyle(b);
      return { label: b.textContent.trim(), cls: b.className, bg: cs.backgroundColor, color: cs.color };
    })()`);
    let poll = null;
    for (let i = 0; i < 10; i++) {
      poll = await s.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); if (!b) return null; const cs = getComputedStyle(b); return { label: b.textContent.trim(), cls: b.className, bg: cs.backgroundColor, color: cs.color }; })()`);
      if (poll && poll.label === "Pause") break;
      await sleep(200);
    }
    const goldOf = (x) => x && x.bg === "rgb(223, 174, 69)" && x.color === "rgb(33, 25, 16)";
    result("CHK2-146b-dark-cascade", goldOf(forced), "forced=" + JSON.stringify(forced));
    result("CHK2-146b-dark-click", !!(poll && poll.label === "Pause" && /aichat-playing/.test(poll.cls) && goldOf(poll)),
      "clickRead=" + JSON.stringify(clickRead) + " poll=" + JSON.stringify(poll));
    await s.close();
  } catch (e) { result("CHK2-146b-dark-cascade", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- 169: poll until the picker populates
  try {
    const s = await launch("chk2-dice");
    await signIn(s, "rig-p1@test.local", PW);
    await dismissCharChoice(s);
    await gotoMain(s);
    await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
    let ready = null;
    for (let i = 0; i < 24; i++) {
      ready = await s.evalSafe(`(() => { const src = document.querySelector("#dice-mod-source"); const roller = document.querySelector("#dice-roller"); return { n: src ? src.options.length : -1, roller: roller ? roller.value : null, tab: sessionStorage.getItem("hub-current-tab") }; })()`);
      if (ready && ready.n > 1) break;
      await sleep(1200);
    }
    const dz = await s.evalSafe(`(async () => {
      const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click();
      await new Promise(r => setTimeout(r, 600));
      const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod");
      if (!src || !mod) return { missing: true };
      async function pick(v) { src.value = v; src.dispatchEvent(new Event("change", { bubbles: true })); await new Promise(r => setTimeout(r, 700)); return mod.value; }
      let nz = null, nzVal = null;
      for (const o of Array.from(src.options)) {
        if (o.value === "manual") continue;
        const v = await pick(o.value);
        if (v !== "0" && v !== "" && v !== null) { nz = o.value; nzVal = v; break; }
      }
      if (!nz) return { noNonZero: true, seen: Array.from(src.options).map(o => o.value) };
      const afterManual = await pick("manual");
      const refill = await pick(nz);
      const afterManual2 = await pick("manual");
      return { nzSource: nz, nzVal, afterManual, refill, afterManual2 };
    })()`);
    const ok = !!(dz && dz.nzVal && dz.afterManual === "0" && dz.refill === dz.nzVal && dz.afterManual2 === "0");
    result("CHK2-169-sequence", ok, "ready=" + JSON.stringify(ready) + " seq=" + JSON.stringify(dz));
    await s.close();
  } catch (e) { result("CHK2-169-sequence", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- 143: open the story editor so help buttons exist
  try {
    const s = await launch("chk2-143");
    await signIn(s, "rig-dm@test.local", PW);
    await dismissCharChoice(s);
    await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="story"]'); if (b) b.click(); return !!b; })()`);
    await sleep(4000);
    // open the first story's editor (or New story)
    await s.evalSafe(`(() => {
      const edit = Array.from(document.querySelectorAll("#story-list button")).find(b => /Edit|Open/.test(b.textContent || ""));
      const nw = Array.from(document.querySelectorAll("button")).find(b => (b.textContent || "").trim() === "New story");
      if (edit) { edit.click(); return "edit"; }
      if (nw) { nw.click(); return "new"; }
      return "none";
    })()`);
    await sleep(3000);
    const readBtn = `(() => {
      const b = document.querySelector(".story-help-btn");
      if (!b) return { nobtn: true, editorKids: (document.querySelector("#story-editor") || {}).children ? document.querySelector("#story-editor").children.length : -1 };
      const cs = getComputedStyle(b);
      const pa = getComputedStyle(b, "::after");
      const r = b.getBoundingClientRect();
      return { borderStyle: cs.borderStyle, borderWidth: cs.borderWidth, bg: cs.backgroundColor,
               shadow: cs.boxShadow, w: Math.round(r.width), h: Math.round(r.height),
               afterInset: pa.inset, theme: document.body.classList.contains("light") ? "light" : "dark" };
    })()`;
    const st1 = await s.evalSafe(readBtn);
    result("CHK2-143-style", !!(st1 && !st1.nobtn && (st1.borderStyle === "none" || st1.borderWidth === "0px") &&
      (st1.bg === "transparent" || st1.bg === "rgba(0, 0, 0, 0)") && st1.w === 20 && st1.h === 20),
      JSON.stringify(st1));
    result("CHK2-143-shadow", !!(st1 && (st1.shadow === "none" || st1.shadow === "")), "shadow=" + (st1 && st1.shadow) + " afterInset=" + (st1 && st1.afterInset));
    await s.close();
  } catch (e) { result("CHK2-143-style", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- 142 retry: longer polling under offline emulation
  try {
    const s = await launch("chk2-142");
    await signIn(s, "rig-dm@test.local", PW);
    await dismissCharChoice(s);
    await s.send("Network.enable");
    await s.send("Network.emulateNetworkConditions", { offline: true, latency: 0, downloadThroughput: 0, uploadThroughput: 0 });
    await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="story"]'); if (b) b.click(); return !!b; })()`);
    let off = null;
    for (let i = 0; i < 20; i++) {
      off = await s.evalSafe(`(() => { const list = document.querySelector("#story-list"); const ov = document.querySelector("#story-loading-overlay"); const r = document.querySelector("#story-load-retry"); return { listText: list ? (list.innerText || "").slice(0, 120) : "nolist", retry: !!r, ovHidden: ov ? ov.classList.contains("hidden") : null }; })()`);
      if (off && off.retry) break;
      await sleep(1500);
    }
    await s.send("Network.emulateNetworkConditions", { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
    await s.evalSafe(`(() => { const r = document.querySelector("#story-load-retry"); if (r) r.click(); return true; })()`);
    let on = null;
    for (let i = 0; i < 16; i++) {
      on = await s.evalSafe(`(() => { const list = document.querySelector("#story-list"); return { kids: list ? list.children.length : -1, err: list ? /Could not load/.test(list.innerText || "") : null }; })()`);
      if (on && on.kids > 0 && !on.err) break;
      await sleep(1500);
    }
    result("CHK2-142-retry", !!(off && off.retry && /Could not load stories/.test(off.listText || "") && on && on.kids > 0 && !on.err),
      "offline=" + JSON.stringify(off) + " afterRetry=" + JSON.stringify(on));
    await s.close();
  } catch (e) { result("CHK2-142-retry", false, "ERROR " + String(e).slice(0, 200)); }

  // ---------- 132: careful card open + poll for the dialog
  try {
    const s = await launch("chk2-132");
    await signIn(s, "rig-p2@test.local", PW);
    await dismissCharChoice(s);
    await gotoMain(s);
    await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="characters"]'); if (b) b.click(); return !!b; })()`);
    await sleep(2500);
    let opened = null;
    for (let i = 0; i < 10; i++) {
      opened = await s.evalSafe(`(() => {
        const card = Array.from(document.querySelectorAll(".card")).find(c => (c.textContent || "").includes("Rigella"));
        if (!card) return { nocard: true };
        const det = card.querySelector("[data-npc-details]");
        const open = det && !det.classList.contains("hidden");
        if (!open) { const head = card.querySelector("[data-card-toggle]"); if (head) head.click(); }
        const btn = card.querySelector("[data-leave-table]");
        return { open: !!open, btnVisible: !!(btn && btn.offsetParent !== null) };
      })()`);
      if (opened && opened.btnVisible) break;
      await sleep(1200);
    }
    const clicked = await s.evalSafe(`(() => {
      const card = Array.from(document.querySelectorAll(".card")).find(c => (c.textContent || "").includes("Rigella"));
      const btn = card && card.querySelector("[data-leave-table]");
      if (!btn) return { nobtn: true };
      btn.click();
      return { clicked: true };
    })()`);
    let dlg = null;
    for (let i = 0; i < 12; i++) {
      dlg = await s.evalSafe(`(() => {
        const m = document.querySelector("#app-dialog-modal");
        if (!m || m.classList.contains("hidden")) return { visible: false };
        return { visible: true, text: (m.innerText || "").slice(0, 320) };
      })()`);
      if (dlg && dlg.visible) break;
      await sleep(1000);
    }
    await s.evalSafe(`(() => { const m = document.querySelector("#app-dialog-modal"); if (!m) return false; const b = Array.from(m.querySelectorAll("button")).find(x => /Cancel/.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
    const fullExit = dlg && /last character/i.test(dlg.text || "");
    result("CHK2-132-scenario", !!(dlg && dlg.visible && !fullExit),
      "opened=" + JSON.stringify(opened) + " clicked=" + JSON.stringify(clicked) + " dialog=" + JSON.stringify(dlg));
    await s.close();
  } catch (e) { result("CHK2-132-scenario", false, "ERROR " + String(e).slice(0, 200)); }

  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
