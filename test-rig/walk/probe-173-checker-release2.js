#!/usr/bin/env node
// CHECKER release proof, attempt 2 (clone only). Mirrors the
// navigation rhythm that demonstrably boots a rig-dm session:
// sign in, open the profile immediately, then poll patiently,
// re-clicking the campaigns tab as the app settles.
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
  const s = await launch("fix173-checker-release2");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  let ready = false;
  for (let i = 0; i < 10 && !ready; i++) {
    await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
    ready = await waitSoft(async () => (await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
      return cards.some(c => (c.textContent || "").includes("AI Table"));
    })()`)) === true, 20000, 1000);
    console.log("CARD-POLL", i + 1, ready, JSON.stringify(s.summary()).slice(0, 120));
  }
  if (!ready) { console.log("NAV-FAIL"); await s.close(); process.exit(2); }
  await dismissNotice(s);
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes("AI Table"));
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); }
    return !!card;
  })()`);
  const inAi = await waitSoft(async () => (await s.evalSafe(`(document.body.innerText || "").slice(0, 300).includes(${JSON.stringify(AIC)})`)) === true, 45000, 1200);
  console.log("IN-AI", inAi);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-tab="state"]'); if (b) b.click(); return !!b; })()`);
  await sleep(5000);
  await s.evalSafe(`(() => {
    window.__errs = [];
    window.addEventListener("error", (e) => window.__errs.push("error: " + e.message));
    window.addEventListener("unhandledrejection", (e) => window.__errs.push("rejection: " + (e.reason && (e.reason.message || String(e.reason)))));
    return true;
  })()`);
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  const hasRel = await waitSoft(async () => (await s.evalSafe(`!!document.querySelector("#aichat-collection [data-ai-dm-release]")`)) === true, 40000, 1000);
  const before = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    const b = el ? el.querySelector("[data-ai-dm-release]") : null;
    return { text: el ? (el.textContent || "").replace(/\s+/g, " ").slice(0, 220) : "no banner", hasRelease: !!b, btnText: b ? (b.textContent || "").replace(/\s+/g, " ").trim() : "" };
  })()`);
  console.log("BEFORE", JSON.stringify(before), "hasRel:", hasRel);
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
  await sleep(1500);
  const mid = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-release]");
    return { btnTextNow: b ? (b.textContent || "").replace(/\s+/g, " ").trim() : "(button gone)", hasTickLabel: b ? !!b.querySelector("label.haptic-tick") : null };
  })()`);
  console.log("MID", JSON.stringify(mid));
  await sleep(4000);
  const after = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    return { text: el ? (el.textContent || "").replace(/\s+/g, " ").slice(0, 220) : "no banner", errs: window.__errs || [] };
  })()`);
  console.log("AFTER", JSON.stringify(after));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
