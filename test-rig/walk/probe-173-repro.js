#!/usr/bin/env node
// Fix-batch 173 REPRODUCTION probe (clone only, rig AI campaign).
// Scenario seeded by rehearsal/seed-173.sql: two awaiting_rolls
// rounds, TWO open Perception requests for the SAME character
// (Rigbot, rig-p1's), split one per round — the item 6 shape.
//
// Signs in as rig-p1, enters the AI Campaign the way the walk
// does, opens the AI Chat (overlay, phone viewport), inspects the
// collection banner, instruments click delivery, then clicks the
// FIRST request's Roll button with a REAL coordinate mouse click
// (CDP Input) and records every designed sign of the handler: the
// qtPendingRollRequest mark, the dice roller/mod values, the
// panel closing, the tab switch.
const { launch, sleep, waitFor } = require("./drive");
const { signIn, openTab, switchToCampaign } = require("./util");

const AIC = "TEST RIG — AI Campaign";
const waitSoft = (fn, timeout, step) => waitFor(fn, timeout, step).catch(() => false);

async function dismissNotice(s) {
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
}
async function dismissCharChoice(s) {
  let quiet = 0;
  for (let i = 0; i < 24 && quiet < 5; i++) {
    const hit = await s.evalSafe(`(() => {
      const box = document.querySelector("#party-char-choice-modal");
      if (!box || box.classList.contains("hidden")) return false;
      const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet");
      if (b) { b.click(); return true; }
      return false;
    })()`);
    quiet = hit === true ? 0 : quiet + 1;
    await sleep(600);
  }
}
async function campaignIsCurrent(s, name) {
  // The app header names the active campaign (seen at the top of
  // the home view); the profile campaign cards also mark it.
  return s.evalSafe(`(() => {
    const head = (document.body.innerText || "").slice(0, 200);
    return head.includes(${JSON.stringify(name)});
  })()`);
}
async function goToCampaign(s, name, tableText) {
  await dismissNotice(s);
  if ((await campaignIsCurrent(s, name)) === true) return true;
  // v499+: campaign switching lives in the profile's campaigns
  // list (probe-169's route).
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const cardReady = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes(${JSON.stringify(tableText)}));
  })()`)) === true, 45000, 800);
  if (cardReady !== true) return false;
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes(${JSON.stringify(tableText)}));
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); }
    return !!card;
  })()`);
  await sleep(3500);
  await dismissCharChoice(s);
  const ok = await waitSoft(async () => (await campaignIsCurrent(s, name)) === true, 30000, 800);
  return ok === true;
}

(async () => {
  const s = await launch("fix173-repro");
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s);
  await dismissCharChoice(s);
  const entered = await goToCampaign(s, AIC, "AI Table");
  console.log("ENTERED-AI-CAMPAIGN", entered);
  if (!entered) { console.log("PAGE", JSON.stringify(s.summary()).slice(0, 600)); await s.close(); process.exit(2); }
  await sleep(1500);

  // Open the AI Chat panel (overlay).
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(4000);

  const render = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    if (!el) return { missing: true };
    const btns = Array.from(el.querySelectorAll("[data-ai-dm-roll]")).map(b => ({
      id: b.getAttribute("data-ai-dm-roll"), char: b.getAttribute("data-roll-char"),
      mod: b.getAttribute("data-roll-mod"), visible: b.offsetParent !== null,
      text: (b.parentElement.textContent || "").trim().slice(0, 90)
    }));
    return {
      hidden: el.classList.contains("hidden"),
      bound475: el.dataset.bound475 || null,
      html: el.innerHTML.slice(0, 500),
      buttons: btns,
      panelHidden: document.querySelector("#aichat-panel").classList.contains("hidden")
    };
  })()`);
  console.log("RENDER", JSON.stringify(render, null, 1));

  // Instrument: capture-phase click log + mark writes.
  await s.evalSafe(`(() => {
    window.__clickLog = [];
    document.addEventListener("click", (e) => {
      const path = [];
      let n = e.target;
      for (let i = 0; i < 5 && n; i++) { path.push(n.tagName + (n.id ? "#" + n.id : "") + (n.getAttribute && n.getAttribute("data-ai-dm-roll") ? "[roll=" + n.getAttribute("data-ai-dm-roll") + "]" : "")); n = n.parentElement; }
      window.__clickLog.push(path.join(" < "));
    }, true);
    window.__markLog = [];
    const orig = localStorage.setItem.bind(localStorage);
    localStorage.setItem = (k, v) => { if (k === "qtPendingRollRequest") window.__markLog.push(v); return orig(k, v); };
    return true;
  })()`);

  // Real coordinate click on the first Roll button.
  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-roll]");
    if (!b) return null;
    b.scrollIntoView({ block: "center" });
    const r = b.getBoundingClientRect();
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    const top = document.elementFromPoint(cx, cy);
    return { cx, cy, w: r.width, h: r.height,
      topEl: top ? top.tagName + (top.id ? "#" + top.id : "") + (top.getAttribute && top.getAttribute("data-ai-dm-roll") ? "[roll]" : "") : "none",
      topIsButton: top === b };
  })()`);
  console.log("GEOM", JSON.stringify(geom));
  if (geom && geom.cx) {
    await s.send("Input.dispatchMouseEvent", { type: "mousePressed", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
    await s.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
  }
  await sleep(2500);

  const after = await s.evalSafe(`(() => ({
    mark: localStorage.getItem("qtPendingRollRequest"),
    markLog: window.__markLog || [],
    clickLog: window.__clickLog || [],
    roller: (document.querySelector("#dice-roller") || {}).value || null,
    rollerOptions: Array.from((document.querySelector("#dice-roller") || {}).options || []).map(o => o.value),
    mod: (document.querySelector("#dice-mod") || {}).value || null,
    panelHidden: document.querySelector("#aichat-panel").classList.contains("hidden"),
    tab: sessionStorage.getItem("hub-current-tab"),
    diceTabVisible: (() => { const p = document.querySelector("#tab-dice"); return !!p && !p.classList.contains("hidden"); })()
  }))()`);
  console.log("AFTER-CLICK", JSON.stringify(after, null, 1));
  console.log("PAGE", JSON.stringify(s.summary(), null, 1).slice(0, 1200));
  await s.shot("after-click");
  await s.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
