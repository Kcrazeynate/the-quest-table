#!/usr/bin/env node
// Fix 198 end-to-end battle proof (CLONE rig only).
// Built by the proof runner: the builder left fix 198's e2e as a
// described scenario, not a script. This is the smallest probe that
// executes it against the rig:
//   Phase V (victory): DM loads the seeded Main Campaign battle
//     (tracker memory built from full rows), visits the Characters
//     tab (the app's own refreshCombatantList replaces the shared
//     combatant rows with the narrow {id,name,hp,max_hp} select —
//     the exact narrowed-rows condition of the defect), returns to
//     the battle, adds a priced enemy (Goblin Minion, in the enemy
//     reference), damages every enemy to 0 through the real HP
//     controls, and checks: the terminal RPC fired exactly one
//     "Victory!" dm_event and set battle_state.terminal_result.
//     Then Clear Battle (two taps) must surface the "Award battle
//     XP" offer dialog; accepting it must write exactly ONE new
//     Campaign Log entry titled "Battle won" with xp effect rows.
//   Phase D (defeat): after a rig reseed (done by the caller
//     between phases via argv phase), DM drops one priced enemy,
//     then drops both party members to 0 while an enemy still
//     stands; checks exactly one "Defeat!" dm_event +
//     terminal_result='defeat'; Clear Battle must surface the XP
//     offer (a defeat still pays for enemies dropped) and write
//     exactly ONE new log entry titled "Battle lost".
// DB assertions are NOT done here; the caller runs the companion
// SQL (fix198-assert.sql) after each phase and reads the verdicts.
// Run from test-rig/walk:  node ../../fix-rehearsal/2026-12-22-small-fix-batch-2/proof/fix198-battle-probe.js victory|defeat
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
// PROOF-RUNNER HARNESS: util.openTab never clicks (panels switch via
// .active, not .hidden); click directly and poll for .active. Also
// poll for the app shell, which appears only at the end of the
// clone startup chain.
async function openTab(s, tab) {
  await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="' + "` + tab + `" + '"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 30; i++) {
    const act = await s.evalSafe(`(() => { const p = document.querySelector("#tab-" + "` + tab + `"); return !!p && p.classList.contains("active"); })()`);
    if (act === true) { await sleep(1200); return true; }
    await sleep(700);
  }
  await sleep(800);
  return false;
}
async function waitShell(s) {
  for (let i = 0; i < 60; i++) {
    const up = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
    if (up === true) return true;
    await sleep(2000);
  }
  return false;
}
async function goMain(s) {
  await openTab(s, "campaigns");
  for (let i = 0; i < 40; i++) {
    const clicked = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
      const card = cards.find(c => (c.textContent || "").includes("TEST RIG — Main Campaign") && (c.textContent || "").includes("Switch to this campaign"));
      if (!card) return false;
      const btn = Array.from(card.querySelectorAll("button")).find(b => (b.textContent || "").includes("Switch to this campaign"));
      if (!btn) return false;
      btn.click(); return true;
    })()`);
    if (clicked === true) break;
    const current = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
      return cards.some(c => (c.textContent || "").includes("TEST RIG — Main Campaign") && (c.textContent || "").includes("Current campaign"));
    })()`);
    if (current === true) break;
    await sleep(900);
  }
  await sleep(2500);
}
const phase = process.argv[2];
let fails = 0;
function check(name, cond, detail) {
  console.log((cond ? "PASS " : "FAIL ") + name + (detail !== undefined ? " — " + detail : ""));
  if (!cond) fails++;
}
async function dialogState(s) {
  return s.evalSafe(`(() => {
    const m = document.querySelector("#app-dialog-modal");
    if (!m || m.classList.contains("hidden")) return null;
    const t = document.querySelector("#app-dialog-title");
    const x = document.querySelector("#app-dialog-text");
    const inp = document.querySelector("#app-dialog-input");
    return { title: t ? t.textContent : "", text: x ? x.textContent : "", hasInput: !!inp && !inp.classList.contains("hidden") };
  })()`);
}
async function waitDialog(s, tries) {
  for (let i = 0; i < (tries || 24); i++) {
    const d = await dialogState(s);
    if (d) return d;
    await sleep(500);
  }
  return null;
}
async function clickDialogBtn(s, re) {
  const ok = await s.evalSafe(`(() => {
    const b = Array.from(document.querySelectorAll("#app-dialog-modal button")).find(x => ${re}.test((x.textContent||"").trim()));
    if (b) { b.click(); return true; } return false;
  })()`);
  await sleep(700);
  return ok;
}
// Damage the combatant whose card shows `name` by `amount` via the
// real amount input + Damage button on its card.
async function damageByName(s, name, amount) {
  const ok = await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#combatants-list .card.combatant"));
    const card = cards.find(c => (c.querySelector(".title")||{}).textContent && c.querySelector(".title").textContent.includes(${JSON.stringify(name)}));
    if (!card) return false;
    const amt = card.querySelector("[data-amount-id]");
    const btn = card.querySelector("[data-combat-damage]");
    if (!amt || !btn) return false;
    amt.value = ${JSON.stringify(String(amount))};
    amt.dispatchEvent(new Event("input", { bubbles: true }));
    btn.click();
    return true;
  })()`);
  await sleep(2200);
  return ok;
}
async function hpOf(s, name) {
  return s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#combatants-list .card.combatant"));
    const card = cards.find(c => (c.querySelector(".title")||{}).textContent && c.querySelector(".title").textContent.includes(${JSON.stringify(name)}));
    if (!card) return null;
    const hp = card.querySelector(".hp");
    return hp ? hp.textContent.trim() : null;
  })()`);
}

(async () => {
  if (phase !== "victory" && phase !== "defeat") { console.log("usage: victory|defeat"); process.exit(2); }
  const s = await launch("group2-198-" + phase);
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  // FOLLOW-UP RUNNER: abort as NOT-RUN (exit 3) if the shell never loads.
  if (!(await waitShell(s))) { console.log("NOT-RUN: DM shell never loaded (clone project API)"); process.exit(3); }
  await goMain(s);
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent||"").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(1000);

  // Load the seeded battle: tracker memory builds from full rows.
  await openTab(s, "battle");
  await sleep(2500);
  const live = await s.evalSafe(`(() => document.body.innerText.includes("Rig Goblin A"))()`);
  check("198 " + phase + ": seeded battle loaded (tracker memory built)", live === true);

  // Narrowed-rows step: Characters tab runs refreshCombatantList(),
  // replacing the shared combatant rows with {id,name,hp,max_hp}.
  await openTab(s, "characters");
  await sleep(2000);
  await openTab(s, "battle");
  await sleep(2500);

  // Add a priced enemy so the XP offer has something to price.
  await s.setValue("#combatant-name", "Goblin Minion");
  await s.setValue("#combatant-initiative", "6");
  await s.setValue("#combatant-hp", "7");
  await s.setValue("#combatant-max-hp", "7");
  await s.evalSafe(`(() => { const sel = document.querySelector("#combatant-side"); if (sel) sel.value = "enemy"; return true; })()`);
  await s.evalSafe(`(() => { document.querySelector("#combatant-form").requestSubmit(); return true; })()`);
  await sleep(2500);
  const added = await s.evalSafe(`(() => document.body.innerText.includes("Goblin Minion"))()`);
  check("198 " + phase + ": priced enemy added to the battle", added === true);

  if (phase === "victory") {
    check("198 victory: damage Rig Goblin A to 0", (await damageByName(s, "Rig Goblin A", 99)) === true, await hpOf(s, "Rig Goblin A"));
    check("198 victory: damage Rig Goblin B to 0", (await damageByName(s, "Rig Goblin B", 99)) === true, await hpOf(s, "Rig Goblin B"));
    check("198 victory: damage Goblin Minion to 0", (await damageByName(s, "Goblin Minion", 99)) === true, await hpOf(s, "Goblin Minion"));
    await sleep(2000);
    const banner = await s.evalSafe(`(() => document.body.innerText.includes("Victory — that fight is over."))()`);
    check("198 victory: tracker reads decided (Victory banner)", banner === true);
  } else {
    check("198 defeat: damage Goblin Minion to 0 (a dropped enemy to price)", (await damageByName(s, "Goblin Minion", 99)) === true, await hpOf(s, "Goblin Minion"));
    check("198 defeat: damage Rigwald to 0", (await damageByName(s, "Rigwald", 99)) === true, await hpOf(s, "Rigwald"));
    check("198 defeat: damage Rigella to 0", (await damageByName(s, "Rigella", 99)) === true, await hpOf(s, "Rigella"));
    await sleep(2000);
    const banner = await s.evalSafe(`(() => document.body.innerText.includes("Defeat — that fight is over."))()`);
    check("198 defeat: tracker reads decided (Defeat banner)", banner === true);
  }

  // Clear Battle: first tap arms, second tap clears. The XP offer
  // (a prompt titled "Award battle XP") must appear during the clear.
  await s.evalSafe(`(() => { const b = document.querySelector("#clear-battle-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(900);
  await s.evalSafe(`(() => { const b = document.querySelector("#clear-battle-btn"); if (b) b.click(); return !!b; })()`);
  let d = await waitDialog(s, 30);
  check("198 " + phase + ": XP offer dialog appears on clear", !!d && d.title === "Award battle XP", d && (d.title + " / " + d.text.slice(0, 120)));
  if (d && d.title === "Award battle XP") {
    // Accept the pre-filled amount (OK button of the prompt).
    await clickDialogBtn(s, /^(OK|Award|Confirm)$/i);
  }
  // Any follow-up alert (write-back skips etc.) — dismiss it.
  for (let i = 0; i < 3; i++) {
    const dd = await dialogState(s);
    if (!dd) break;
    await clickDialogBtn(s, /^(OK|Done)$/i);
  }
  await sleep(2500);
  const cleared = await s.evalSafe(`(() => { const el = document.querySelector("#combatants-list"); return !!el && el.textContent.includes("No combatants yet"); })()`);
  check("198 " + phase + ": battle cleared after the ending sequence", cleared === true);
  await s.close();
  console.log(fails ? ("198 " + phase.toUpperCase() + " PROBE: " + fails + " FAILURES") : ("198 " + phase.toUpperCase() + " PROBE: ALL PASS"));
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log("198 PROBE ERROR", e && e.message); process.exit(2); });
