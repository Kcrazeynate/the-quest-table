#!/usr/bin/env node
// Fix-batch 173 — docked-from-start inspection (clone only).
// Sets the persisted dock layout (hub-dock-grid) with the AI Chat
// docked right, reloads so applyDockLayout places it at startup,
// then inspects the collection banner in the DOCKED panel and
// coordinate-clicks a Roll button there.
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
  const s = await launch("fix173-dock2", { width: 1400, height: 900, deviceScaleFactor: 1, mobile: false });
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s);
  await dismissCharChoice(s);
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
  console.log("IN-AI-CAMPAIGN", await s.evalSafe(`(document.body.innerText || "").slice(0, 200).includes(${JSON.stringify(AIC)})`));

  // Persist a docked layout for the chat, then reload so startup
  // placement docks it (restoreDockedPanels -> applyDockLayout).
  await s.evalSafe(`(() => { localStorage.setItem("hub-dock-grid", JSON.stringify({ aichat: { side: "right", col: 0, row: 0, cols: 1, rows: 2 } })); return localStorage.getItem("hub-dock-grid"); })()`);
  await s.goto("/index.html");
  await sleep(6000);
  await dismissCharChoice(s);
  console.log("IN-AI-AFTER-RELOAD", await s.evalSafe(`(document.body.innerText || "").slice(0, 200).includes(${JSON.stringify(AIC)})`));
  await snap(s, "DOCKED-AT-START");
  // Give the 15s poll a chance too, in case the first render raced
  // the character load.
  await sleep(17000);
  await snap(s, "DOCKED-AFTER-POLL");

  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-roll]");
    if (!b) return null;
    b.scrollIntoView({ block: "center" });
    const r = b.getBoundingClientRect();
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    const top = document.elementFromPoint(cx, cy);
    return { cx, cy, topEl: top ? top.tagName + (top.classList && String(top.classList).includes("haptic") ? ".haptic" : "") : "none" };
  })()`);
  console.log("DOCK-GEOM", JSON.stringify(geom));
  if (geom && geom.cx) {
    await s.send("Input.dispatchMouseEvent", { type: "mousePressed", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
    await s.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
    await sleep(2000);
    console.log("DOCK-AFTER-CLICK", JSON.stringify(await s.evalSafe(`(() => ({
      mark: localStorage.getItem("qtPendingRollRequest"),
      tab: sessionStorage.getItem("hub-current-tab")
    }))()`)));
  }
  console.log("PAGE", JSON.stringify(s.summary()).slice(0, 500));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
