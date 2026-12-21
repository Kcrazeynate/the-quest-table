#!/usr/bin/env node
// Fix-batch 183 probe (clone only). rig-p1 opens the AI Chat on
// the staged collecting round (seed-183-base.sql), waits until
// the "Follow along" button is rendered, prints READY, then —
// in modes m1/m2 — waits for the go-flag file so the operator
// can land the server-side mutation that makes the client's
// snapshot stale (round resolved / a current action answer the
// cache has not seen). Finally it coordinate-clicks the Follow
// button ON ITS HAPTIC LABEL and reports the banner text and
// any app dialog text. DB read-back is done outside.
//   QT183_MODE=fresh|m1|m2  QT183_GO=/tmp/f183/go-<mode>
const fs = require("fs");
const { launch, sleep, waitFor } = require("./drive");
const { signIn } = require("./util");
const MODE = process.env.QT183_MODE || "fresh";
const GO = process.env.QT183_GO || "";
const AIC = process.env.QT183_CAMPAIGN || "TEST RIG — AI Campaign";
const CARD = process.env.QT183_CARD || "AI Table";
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
  const s = await launch("fix183-" + MODE);
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const ready = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes(CARD));
  })()`)) === true, 240000, 1000);
  console.log("CARD-READY", ready);
  if (!ready) {
    const dump = await s.evalSafe(`(() => ({
      url: location.href,
      bodyHead: (document.body.innerText || "").replace(/\s+/g, " ").slice(0, 300),
      profileOpen: !!document.querySelector("#profile-panel:not(.hidden), #profile-modal:not(.hidden)"),
      cards: Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")).length,
      modal: (() => { const b = document.querySelector("#party-char-choice-modal"); return b ? (b.className + " :: " + (b.textContent || "").replace(/\s+/g, " ").slice(0, 150)) : "absent"; })()
    }))()`);
    console.log("FAIL-DUMP", JSON.stringify(dump));
  }
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes(CARD));
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); }
    return !!card;
  })()`);
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes(CARD));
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
    return { text: el ? (el.textContent || "").replace(/\\s+/g, " ").slice(0, 220) : "no banner", hasFollow: !!document.querySelector("#aichat-collection [data-ai-dm-follow]") };
  })()`);
  console.log("BEFORE", JSON.stringify(before), "hasFollow:", hasFollow);
  if (!hasFollow) { console.log("NO-FOLLOW-BUTTON"); await s.close(); process.exit(2); }
  console.log("READY");
  if (MODE !== "fresh") {
    // Wait for the operator's mutation + go flag (up to ~90s).
    for (let i = 0; i < 90 && !fs.existsSync(GO); i++) await sleep(1000);
    console.log("GO", fs.existsSync(GO));
    await sleep(600);
  }
  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-follow]");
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
  await sleep(5000);
  const after = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    const dlg = document.querySelector("#app-dialog-modal");
    const dlgText = (dlg && !dlg.classList.contains("hidden")) ? (document.querySelector("#app-dialog-text") || {}).textContent || "" : "";
    return { banner: el ? (el.textContent || "").replace(/\\s+/g, " ").slice(0, 220) : "no banner", dialog: dlgText, errs: window.__errs || [] };
  })()`);
  console.log("AFTER", JSON.stringify(after));
  await s.evalSafe(`(() => { const b = document.querySelector("#app-dialog-ok"); if (b) b.click(); return !!b; })()`);
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
