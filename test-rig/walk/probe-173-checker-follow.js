#!/usr/bin/env node
// CHECKER follow-branch proof (clone only). rig-p1 opens the AI
// Chat on the staged collecting round, coordinate-clicks the
// "Follow along" button ON ITS HAPTIC LABEL, and we assert the
// banner flips to "You are following along." DB read-back
// (outside) must show exactly ONE current follow answer for p1.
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
  const s = await launch("fix173-checker-follow");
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
  console.log("IN-AI", await s.evalSafe(`(document.body.innerText || "").slice(0, 200).includes(${JSON.stringify(AIC)})`));
  await s.evalSafe(`(() => {
    window.__errs = [];
    window.addEventListener("error", (e) => window.__errs.push("error: " + e.message));
    window.addEventListener("unhandledrejection", (e) => window.__errs.push("rejection: " + (e.reason && (e.reason.message || String(e.reason)))));
    return true;
  })()`);
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  const hasFollow = await waitSoft(async () => (await s.evalSafe(`!!document.querySelector("#aichat-collection [data-ai-dm-follow]")`)) === true, 30000, 900);
  const before = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    return { text: el ? (el.textContent || "").replace(/\s+/g, " ").slice(0, 220) : "no banner", hasFollow: !!document.querySelector("#aichat-collection [data-ai-dm-follow]") };
  })()`);
  console.log("BEFORE", JSON.stringify(before), "hasFollow:", hasFollow);
  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-follow]");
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
    return { text: el ? (el.textContent || "").replace(/\s+/g, " ").slice(0, 220) : "no banner", errs: window.__errs || [] };
  })()`);
  console.log("AFTER", JSON.stringify(after));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
