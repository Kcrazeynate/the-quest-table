#!/usr/bin/env node
// Follow-up standalone (CLONE rig only): fix 157 UI click-through.
// rig-pend joins the Exit Table with ONLY the code RIGEXIT in the
// one box (the Emberford scenario). Extracted from browser-probe.js
// so it can run alone in a healthy window.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
let fails = 0;
function check(name, cond, detail) {
  console.log((cond ? "PASS " : "FAIL ") + name + (detail !== undefined ? " — " + detail : ""));
  if (!cond) fails++;
}
async function waitShell(s, label) {
  for (let i = 0; i < 60; i++) {
    const up = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
    if (up === true) { console.log("shell up (" + label + ") after ~" + (i * 2) + "s"); return true; }
    await sleep(2000);
  }
  console.log("shell NEVER came up (" + label + ")");
  return false;
}
async function openTab2(s, tab) {
  await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="' + "` + tab + `" + '"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 30; i++) {
    const act = await s.evalSafe(`(() => { const p = document.querySelector("#tab-" + "` + tab + `"); return !!p && p.classList.contains("active"); })()`);
    if (act === true) { await sleep(1200); return true; }
    await sleep(700);
  }
  await sleep(800);
  return false;
}
async function dialogState(s) {
  return s.evalSafe(`(() => {
    const m = document.querySelector("#app-dialog-modal");
    if (!m || m.classList.contains("hidden")) return null;
    return { title: document.querySelector("#app-dialog-title").textContent,
             text: document.querySelector("#app-dialog-text").textContent };
  })()`);
}
async function waitDialog(s, tries) {
  for (let i = 0; i < (tries || 20); i++) {
    const d = await dialogState(s);
    if (d) return d;
    await sleep(500);
  }
  return null;
}
async function clickDialog(s, label) {
  await s.evalSafe(`(() => {
    const b = Array.from(document.querySelectorAll("#app-dialog-modal button")).find(x => (x.textContent||"").trim() === ${JSON.stringify(label)});
    if (b) b.click(); return !!b;
  })()`);
  await sleep(600);
}
(async () => {
  const s2 = await launch("group2-join2");
  // Account is env-selectable: rig-pend's clone Auth record rejects
  // its (DB-verified) password with invalid_credentials in this run
  // (infrastructure anomaly), so the follow-up run uses
  // rig-explorer@test.local — also a non-member of the Exit party,
  // which is all the Emberford scenario needs.
  const ACCT = process.env.G2_ACCT || "rig-pend@test.local";
  console.log("account: " + ACCT);
  await signIn(s2, ACCT, "TestRig-2026!");
  if (!(await waitShell(s2, "pend"))) { console.log("NOT-RUN: pend shell never loaded"); process.exit(3); }
  await s2.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await s2.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent||"").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(800);
  await openTab2(s2, "campaigns");
  await s2.evalSafe(`(() => { const b = document.querySelector('[data-campaigns-tab="table"]'); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  const formShape = await s2.evalSafe(`(() => ({
    oneBox: !!document.querySelector("#party-join-code"),
    oldIdBox: !!document.querySelector("#party-join-id"),
    label: (document.querySelector('label[for="party-join-code"]')||{}).textContent || ""
  }))()`);
  check("157 join form is one box labelled Enter your join code", !!formShape && formShape.oneBox && !formShape.oldIdBox && /Enter your join code/.test(formShape.label), JSON.stringify(formShape));
  await s2.setValue("#party-join-code", "party-nope99");
  await s2.evalSafe(`(() => { document.querySelector("#party-join-btn").click(); return true; })()`);
  let d = await waitDialog(s2, 40);
  check("157 wrong code fails plainly", !!d && /did not match/.test(d.text), d && (d.title + " / " + d.text));
  if (d) await clickDialog(s2, "OK");
  await s2.setValue("#party-join-code", "RIGEXIT");
  await s2.evalSafe(`(() => { document.querySelector("#party-join-btn").click(); return true; })()`);
  d = await waitDialog(s2, 40);
  check("157 code-only join succeeds", !!d && /You joined/.test(d.text), d && d.text);
  if (d) await clickDialog(s2, "OK");
  await sleep(3000);
  const member = await s2.evalSafe(`(() => document.body.innerText.includes("TEST RIG — Exit Table"))()`);
  check("157 joined table is present after join", member === true);
  await s2.close();
  console.log(fails ? ("157 PROBE: " + fails + " FAILURES") : "157 PROBE: ALL PASS");
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log("157 PROBE ERROR", e && e.message); process.exit(2); });
