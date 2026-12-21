#!/usr/bin/env node
// Fix-batch 173 — Release ("Continue without them") button proof
// (clone only). Assumes seed-173-release.sql. Signs in as the rig
// DM, opens the AI Chat in the rig AI campaign, coordinate-clicks
// the Release button (the tap lands on its haptic label), and
// reports the button text swap. Round state is asserted via mgmt
// queries outside.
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
(async () => {
  const s = await launch("fix173-release");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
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
  console.log("IN-AI", await s.evalSafe(`(document.body.innerText || "").slice(0, 200).includes(${JSON.stringify(AIC)})`));
  // Warm aiDmInfoCache the way a real DM session does: the State
  // tab's tools loader asks get_ai_dm_info when the cache is cold
  // (the banner's Release gate reads that cache).
  await s.evalSafe(`(() => { const b = document.querySelector('[data-tab="state"]') || Array.from(document.querySelectorAll("button")).find(x => (x.getAttribute("data-open-state") !== null)); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  await s.evalSafe(`(() => { const b = document.querySelector("#state-btn, [data-open-state]"); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await s.evalSafe(`(() => {
    window.__errs = [];
    window.addEventListener("unhandledrejection", (e) => window.__errs.push("rejection: " + (e.reason && (e.reason.message || String(e.reason)))));
    return true;
  })()`);
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(4500);
  const before = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    const b = el.querySelector("[data-ai-dm-release]");
    return { text: (el.textContent || "").replace(/\\s+/g, " ").slice(0, 200), hasRelease: !!b };
  })()`);
  console.log("BEFORE", JSON.stringify(before));
  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-release]");
    if (!b) return null;
    b.scrollIntoView({ block: "center" });
    const r = b.getBoundingClientRect();
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    const top = document.elementFromPoint(cx, cy);
    return { cx, cy, topEl: top ? top.tagName : "none" };
  })()`);
  console.log("GEOM", JSON.stringify(geom));
  if (geom && geom.cx) {
    await s.send("Input.dispatchMouseEvent", { type: "mousePressed", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
    await s.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
  }
  await sleep(4000);
  const after = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    return { text: (el.textContent || "").replace(/\\s+/g, " ").slice(0, 200), errs: window.__errs || [] };
  })()`);
  console.log("AFTER", JSON.stringify(after));
  console.log("PAGE", JSON.stringify(s.summary()).slice(0, 400));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
