#!/usr/bin/env node
// Fix-batch 173 — fallback matcher regression check (clone only).
// Assumes seed-173-single.sql is applied (one open request for
// Rigbot). Makes a PLAIN Dice-tab roll as Rigbot (no Roll-button
// tap, no qtPendingRollRequest mark), then posts in the AI Chat
// to trigger an intake. The request must be fulfilled by the
// server fallback matcher (fulfilled_roll_id set by the roll,
// launched_roll_id NULL) — Sera's item 6 path, unchanged.
const { launch, sleep, waitFor } = require("./drive");
const { signIn, openTab } = require("./util");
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
  const s = await launch("fix173-fallback");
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
  console.log("MARK-BEFORE", await s.evalSafe(`localStorage.getItem("qtPendingRollRequest")`));

  // Plain Dice-tab roll as Rigbot (the walk's way: #dice-btn).
  await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(2000);
  const optsReady = await waitSoft(async () => (await s.evalSafe(`(() => {
    const sel = document.querySelector("#dice-roller");
    return !!sel && Array.from(sel.options).some(o => o.value === "Rigbot");
  })()`)) === true, 30000, 800);
  console.log("ROLLER-OPTIONS-READY", optsReady);
  await s.evalSafe(`(() => {
    const sel = document.querySelector("#dice-roller");
    if (sel) { sel.value = "Rigbot"; sel.dispatchEvent(new Event("change", { bubbles: true })); }
    const b = Array.from(document.querySelectorAll("#dice-buttons button")).find(x => (x.textContent || "").trim() === "d20");
    if (b) b.click();
    return true;
  })()`);
  await sleep(600);
  await s.evalSafe(`(() => { const f = document.querySelector("#dice-form"); const b = f && f.querySelector(".roll-btn"); if (b) b.click(); return !!b; })()`);
  const rolled = await waitSoft(async () => {
    const t = await s.evalSafe(`(document.querySelector("#dice-result") || {}).textContent || ""`);
    return /\d/.test(String(t)) && String(t).length > 2;
  }, 20000, 700);
  console.log("ROLLED", rolled);
  console.log("MARK-AFTER-ROLL", await s.evalSafe(`localStorage.getItem("qtPendingRollRequest")`));
  await sleep(3000);

  // Post in the AI Chat to trigger an intake (webhook door).
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  const inputReady = await waitSoft(async () => (await s.evalSafe(`!!document.querySelector("#aichat-body")`)) === true, 20000, 700);
  console.log("CHAT-INPUT-READY", inputReady);
  await s.setValue("#aichat-body", "Rigbot listens at the gate and reports what he hears.");
  await s.evalSafe(`(() => { const f = document.querySelector("#aichat-form"); const b = f && f.querySelector("button[type=submit]"); if (b) b.click(); return !!b; })()`);
  console.log("POSTED — waiting 45s for the intake/fallback");
  await sleep(45000);
  console.log("PAGE", JSON.stringify(s.summary()).slice(0, 400));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
