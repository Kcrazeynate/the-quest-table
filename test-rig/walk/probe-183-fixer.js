#!/usr/bin/env node
// Fixer 183 probe (clone only) — the checker consolidated probe
// plus a QT183_PAUSE_GO pause between the endorse tap and the
// withdraw tap, so the intermediate state can be read back. Navigation uses
// manual evalSafe loops (the pattern proven in the timing
// diagnostic); the scenario/tap logic mirrors the builder's
// probe-183.js: real coordinate tap on the top element (the
// haptic label), dialog + banner capture, DB read-back outside.
//   QT183_MODE=fresh|m2|m1|endorse   QT183_GO=/tmp/f183/go-<mode>
const fs = require("fs");
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const MODE = process.env.QT183_MODE || "fresh";
const GO = process.env.QT183_GO || "";
const AIC = "TEST RIG — AI Campaign";
const CARD = "AI Table";
async function pollUntil(s, expr, timeoutS, label) {
  const t0 = Date.now();
  for (let i = 0; i < timeoutS; i++) {
    const v = await s.evalSafe(expr);
    if (v === true) { console.log(label, "ok after", Math.round((Date.now() - t0) / 100) / 10 + "s"); return true; }
    await sleep(2000);
  }
  console.log(label, "TIMEOUT after", timeoutS * 2 + "s");
  return false;
}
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
async function stateDump(s) {
  return await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    const dlg = document.querySelector("#app-dialog-modal");
    const dlgText = (dlg && !dlg.classList.contains("hidden")) ? (document.querySelector("#app-dialog-text") || {}).textContent || "" : "";
    const eb = document.querySelector("[data-ai-dm-endorse]");
    return { banner: el ? (el.textContent || "").replace(/\\s+/g, " ").slice(0, 220) : "no banner", dialog: dlgText, endorsePressed: eb ? eb.getAttribute("aria-pressed") : "no-endorse-btn", errs: window.__errs || [] };
  })()`);
}
async function coordTap(s, selector) {
  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector(${JSON.stringify(selector)});
    if (!b) return null;
    b.scrollIntoView({ block: "center" });
    const r = b.getBoundingClientRect();
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    const top = document.elementFromPoint(cx, cy);
    return { cx, cy, topEl: top ? top.tagName + "." + (top.className || "") : "none" };
  })()`);
  console.log("GEOM", JSON.stringify(geom));
  if (geom && geom.cx) {
    await s.send("Input.dispatchMouseEvent", { type: "mousePressed", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
    await s.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
  }
  return geom;
}
(async () => {
  const s = await launch("chk183-" + MODE + "-" + Date.now());
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const cardOk = await pollUntil(s, `(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes(${JSON.stringify(CARD)}));
  })()`, 60, "CARD-READY");
  if (!cardOk) { console.log("ABORT no card"); await s.close(); process.exit(2); }
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes(${JSON.stringify(CARD)}));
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
  const targetSel = MODE === "endorse" ? "[data-ai-dm-endorse]" : "#aichat-collection [data-ai-dm-follow]";
  const hasTarget = await pollUntil(s, `!!document.querySelector(${JSON.stringify(targetSel)})`, 45, "TARGET-READY");
  if (!hasTarget) { console.log("ABORT no target"); await s.close(); process.exit(2); }
  console.log("BEFORE", JSON.stringify(await stateDump(s)));
  console.log("READY");
  if (MODE !== "fresh") {
    for (let i = 0; i < 90 && !fs.existsSync(GO); i++) await sleep(1000);
    console.log("GO", fs.existsSync(GO));
    await sleep(600);
  }
  await coordTap(s, targetSel);
  await sleep(5000);
  console.log("AFTER", JSON.stringify(await stateDump(s)));
  await s.evalSafe(`(() => { const b = document.querySelector("#app-dialog-ok"); if (b) b.click(); return !!b; })()`);
  await sleep(800);
  if (process.env.QT183_PAUSE_GO) {
    console.log("PAUSED");
    for (let i = 0; i < 180 && !fs.existsSync(process.env.QT183_PAUSE_GO); i++) await sleep(1000);
    console.log("RESUMED", fs.existsSync(process.env.QT183_PAUSE_GO));
  }
  if (MODE === "endorse") {
    await coordTap(s, targetSel);
    await sleep(5000);
    console.log("AFTER-WITHDRAW", JSON.stringify(await stateDump(s)));
    await s.evalSafe(`(() => { const b = document.querySelector("#app-dialog-ok"); if (b) b.click(); return !!b; })()`);
  }
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
