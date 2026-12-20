#!/usr/bin/env node
// Fix-batch 173 — docked-layout inspection (clone only).
// Desktop viewport: enter the rig AI campaign, open the AI Chat
// floating, snapshot the collection banner; dock the panel,
// snapshot again; coordinate-click a Roll button while docked;
// undock, snapshot again.
const { launch, sleep, waitFor } = require("./drive");
const { signIn } = require("./util");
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
async function snap(s, label) {
  const r = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    const panel = document.querySelector("#aichat-panel");
    if (!el) return { missing: true };
    return {
      buttons: el.querySelectorAll("[data-ai-dm-roll]").length,
      docked: panel.classList.contains("docked"),
      panelParent: panel.parentElement ? (panel.parentElement.id || panel.parentElement.className) : "?",
      panelHidden: panel.classList.contains("hidden"),
      text: (el.textContent || "").replace(/\\s+/g, " ").slice(0, 160)
    };
  })()`);
  console.log(label, JSON.stringify(r));
  return r;
}

(async () => {
  const s = await launch("fix173-dock", { width: 1400, height: 900, deviceScaleFactor: 1, mobile: false });
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s);
  await dismissCharChoice(s);
  // Enter the AI campaign via the profile campaigns list.
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const ready = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes("AI Table"));
  })()`)) === true, 45000, 800);
  console.log("CARD-READY", ready);
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes("AI Table"));
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); }
    return !!card;
  })()`);
  await sleep(3500);
  await dismissCharChoice(s);
  const inAi = await s.evalSafe(`(document.body.innerText || "").slice(0, 200).includes(${JSON.stringify(AIC)})`);
  console.log("IN-AI-CAMPAIGN", inAi);

  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(4000);
  await snap(s, "FLOATING");

  // Dock the panel.
  await s.evalSafe(`(() => { const b = document.querySelector('[data-dock-btn="aichat"]'); if (b) b.click(); return !!b; })()`);
  await sleep(3500);
  await snap(s, "DOCKED");

  // Coordinate-click the first Roll button while docked.
  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-roll]");
    if (!b) return null;
    b.scrollIntoView({ block: "center" });
    const r = b.getBoundingClientRect();
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    const top = document.elementFromPoint(cx, cy);
    return { cx, cy, topEl: top ? top.tagName : "none" };
  })()`);
  console.log("DOCK-GEOM", JSON.stringify(geom));
  if (geom && geom.cx) {
    await s.send("Input.dispatchMouseEvent", { type: "mousePressed", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
    await s.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
    await sleep(2000);
    const after = await s.evalSafe(`(() => ({
      mark: localStorage.getItem("qtPendingRollRequest"),
      tab: sessionStorage.getItem("hub-current-tab")
    }))()`);
    console.log("DOCK-AFTER-CLICK", JSON.stringify(after));
  }

  // Undock and snapshot again.
  await s.evalSafe(`(() => { const b = document.querySelector('[data-dock-btn="aichat"]'); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  await snap(s, "UNDOCKED");
  console.log("PAGE", JSON.stringify(s.summary()).slice(0, 500));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
