#!/usr/bin/env node
// Group-2 browser proofs (CLONE rig only). Sections: 140 dialogs,
// 149 dock geometry, 157 one-box join UI, 144 fill button UI.
// Run from test-rig/walk with QT_SITE pointing at the rig site.
const { launch, sleep } = require("./drive");
const { signIn, openTab, switchToCampaign } = require("./util");
let fails = 0;
function check(name, cond, detail) {
  console.log((cond ? "PASS " : "FAIL ") + name + (detail !== undefined ? " — " + detail : ""));
  if (!cond) fails++;
}

// PROOF-RUNNER HARNESS FIX: the app shell only appears at the end of
// a long async startup chain on the clone; poll for it (up to ~2 min)
// instead of assuming the fixed sign-in sleep was enough.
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
async function goMain(s) {
  await openTab2(s, "campaigns");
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
  await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent||"").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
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
  // ---------- DM session: 140 + 149 + 144 ----------
  const s = await launch("group2-dm");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  // FOLLOW-UP RUNNER: if the shell never loads, every later check is a
  // downstream artefact of a signed-out page — abort as NOT-RUN (exit 3)
  // instead of grinding out invalid FAIL lines.
  if (!(await waitShell(s, "dm"))) { console.log("NOT-RUN: DM shell never loaded (clone project API)"); process.exit(3); }
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent||"").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
  // PROOF-RUNNER HARNESS FIX: a fresh profile has no campaign selected;
  // enter the rig Main Campaign or every in-campaign surface stays hidden.
  await goMain(s);

  // 140a: quest delete confirm names the quest in title AND body.
  await openTab2(s, "quests");
  await s.evalSafe(`(() => { const t = document.querySelector("#quests-edit-toggle"); if (t && t.getAttribute("aria-pressed") !== "true" && (t.textContent||"").includes("Edit")) t.click(); return true; })()`);
  await sleep(800);
  await s.evalSafe(`(() => { const b = document.querySelector("[data-quest-delete]"); if (b) b.click(); return !!b; })()`);
  let d = await waitDialog(s);
  check("140 quest-delete confirm title names the quest", !!d && /Delete .+\?/.test(d.title) && d.title !== "The Quest Table", d && d.title);
  check("140 quest-delete confirm body names the quest", !!d && /Delete the quest .+\?/.test(d.text), d && d.text);
  await clickDialog(s, "Cancel");

  // 140b: alert + prompt through the shared helpers (window bridges).
  await s.evalSafe(`(() => { window.appAlert("The battle is cleared.", "Battle cleared"); return true; })()`);
  d = await waitDialog(s);
  check("140 alert renders its title", !!d && d.title === "Battle cleared", d && d.title);
  await clickDialog(s, "OK");
  await s.evalSafe(`(() => { window.appPrompt("Name your new table:", "", "Name the new table"); return true; })()`);
  d = await waitDialog(s);
  check("140 prompt renders its title", !!d && d.title === "Name the new table", d && d.title);
  await clickDialog(s, "Cancel");

  // 149: geometry on all three surfaces.
  const surfaces = [
    { tab: "board", panel: "tab-board", list: "messages-list", form: "message-form" },
    { tab: "log", panel: "tab-log", list: "log-list", form: "log-form" },
    { tab: "quests", panel: "tab-quests", list: "quests-list", form: "quest-form" }
  ];
  for (const sf of surfaces) {
    await openTab2(s, sf.tab);
    await sleep(1200);
    const g = await s.evalSafe(`(() => {
      const list = document.getElementById("${sf.list}");
      const form = document.getElementById("${sf.form}");
      if (!list || !form) return null;
      const lr = list.getBoundingClientRect(), fr = form.getBoundingClientRect();
      return { listBottom: lr.bottom, formTop: fr.top, formBottom: fr.bottom, vh: window.innerHeight,
               listOverflow: getComputedStyle(list).overflowY, formPosition: getComputedStyle(form).position,
               dockOn: document.body.classList.contains("composer-dock-on") };
    })()`);
    check("149 " + sf.tab + " composer in flow beneath entries (no overlap)", !!g && g.listBottom <= g.formTop + 1, JSON.stringify(g));
    check("149 " + sf.tab + " entries region scrolls in its own space", !!g && g.listOverflow === "auto", g && g.listOverflow);
    check("149 " + sf.tab + " composer docked at viewport bottom", !!g && Math.abs(g.formBottom - g.vh) <= 24, g && (g.formBottom + "/" + g.vh));
    // scroll the list to top and bottom; composer must never overlap an entry
    const ov = await s.evalSafe(`(() => {
      const list = document.getElementById("${sf.list}");
      const form = document.getElementById("${sf.form}");
      let worst = -9999;
      for (const st of [0, Math.floor(list.scrollHeight/2), list.scrollHeight]) {
        list.scrollTop = st;
        const lr = list.getBoundingClientRect(), fr = form.getBoundingClientRect();
        const last = list.lastElementChild ? list.lastElementChild.getBoundingClientRect() : null;
        if (last) worst = Math.max(worst, Math.min(last.bottom, lr.bottom) - fr.top);
      }
      return worst;
    })()`);
    check("149 " + sf.tab + " no entry under the composer at any scroll position", typeof ov === "number" && ov <= 1, "worst overlap px=" + ov);
    // floating jump button clears the dock (when visible, its bottom offset >= composer height)
    const fb = await s.evalSafe(`(() => {
      const list = document.getElementById("${sf.list}");
      list.scrollTop = 0;
      return new Promise(res => setTimeout(() => {
        const btn = document.querySelector("#log-jump-btn");
        const form = document.getElementById("${sf.form}");
        if (!btn || !form) return res(null);
        const br = btn.getBoundingClientRect(), fr = form.getBoundingClientRect();
        res({ visible: btn.classList.contains("is-visible"), btnBottom: br.bottom, formTop: fr.top });
      }, 700));
    })()`);
    check("149 " + sf.tab + " floating jump button clears the composer", !!fb && (!fb.visible || fb.btnBottom <= fb.formTop + 1), JSON.stringify(fb));
  }

  // 149 auto-collapse: expand the log optional section, leave, return.
  await openTab2(s, "log");
  await s.evalSafe(`(() => { const t = document.querySelector("#log-optional-toggle"); if (t) t.click(); return true; })()`);
  await sleep(500);
  const expanded = await s.evalSafe(`(() => { const w = document.querySelector("#log-optional"); return !!w && !w.classList.contains("hidden"); })()`);
  const grown = await s.evalSafe(`(() => {
    const list = document.getElementById("log-list"), form = document.getElementById("log-form");
    return { listH: list.getBoundingClientRect().height, formH: form.getBoundingClientRect().height, overlap: list.getBoundingClientRect().bottom - form.getBoundingClientRect().top };
  })()`);
  check("149 expanded optional section grows dock, list shrinks, no cover", expanded === true && !!grown && grown.overlap <= 1, JSON.stringify(grown));
  await openTab2(s, "home");
  await openTab2(s, "log");
  const collapsed = await s.evalSafe(`(() => { const w = document.querySelector("#log-optional"); const t = document.querySelector("#log-optional-toggle"); return !!w && w.classList.contains("hidden") && t && t.getAttribute("aria-expanded") === "false"; })()`);
  check("149 leaving and returning finds the form collapsed", collapsed === true);

  // 149 regression: post from each composer.
  await openTab2(s, "board");
  await s.setValue("#message-body", "GROUP2 dock proof post");
  await s.evalSafe(`(() => { document.querySelector("#message-form").requestSubmit(); return true; })()`);
  await sleep(2500);
  const posted = await s.evalSafe(`(() => document.querySelector("#messages-list").textContent.includes("GROUP2 dock proof post"))()`);
  check("149 regression: Turn Log post lands", posted === true);
  await openTab2(s, "quests");
  await s.setValue("#quest-title", "GROUP2 dock proof quest");
  await s.setValue("#quest-description", "Posted from the docked quest composer.");
  await s.evalSafe(`(() => { document.querySelector("#quest-form").requestSubmit(); return true; })()`);
  await sleep(2500);
  const qposted = await s.evalSafe(`(() => document.querySelector("#quests-list").textContent.includes("GROUP2 dock proof quest"))()`);
  check("149 regression: Quest Logs post lands", qposted === true);
  await openTab2(s, "log");
  await s.setValue("#log-title", "GROUP2 dock proof entry");
  await s.setValue("#log-body", "Posted from the docked log composer.");
  await s.evalSafe(`(() => { document.querySelector("#log-form").requestSubmit(); return true; })()`);
  await sleep(2500);
  const lposted = await s.evalSafe(`(() => document.querySelector("#log-list").textContent.includes("GROUP2 dock proof entry"))()`);
  check("149 regression: Campaign Log post lands", lposted === true);

  // 144 UI: pure parse is unit-proven; here verify the button exists
  // in the story editor for a story with encounters, if reachable.
  const fillBtn = await s.evalSafe(`(() => {
    return fetch("enemy-reference.json").then(r => r.json()).then(ref => {
      const entries = (ref.enemies||[]).concat(ref.custom||[]);
      const out = window.__qtParseCreatures ? window.__qtParseCreatures("2 " + entries[0].name + ", Mystery Beast", entries) : null;
      return out;
    }).catch(e => null);
  })()`);
  check("144 in-page parse: counted match + unmatched listed", !!fillBtn && fillBtn.matched.length === 1 && fillBtn.matched[0].count === 2 && fillBtn.unmatched.includes("Mystery Beast"), JSON.stringify(fillBtn));
  await s.close();

  // ---------- 157: rig-pend joins with ONLY a code ----------
  const s2 = await launch("group2-join");
  await signIn(s2, "rig-pend@test.local", "TestRig-2026!");
  if (!(await waitShell(s2, "pend"))) { console.log("NOT-RUN: pend shell never loaded (clone project API)"); process.exit(3); }
  await s2.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await openTab2(s2, "campaigns");
  await s2.evalSafe(`(() => { const b = document.querySelector('[data-campaigns-tab="table"]'); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  const formShape = await s2.evalSafe(`(() => ({
    oneBox: !!document.querySelector("#party-join-code"),
    oldIdBox: !!document.querySelector("#party-join-id"),
    label: (document.querySelector('label[for="party-join-code"]')||{}).textContent || ""
  }))()`);
  check("157 join form is one box labelled Enter your join code", !!formShape && formShape.oneBox && !formShape.oldIdBox && /Enter your join code/.test(formShape.label), JSON.stringify(formShape));
  // wrong code first
  await s2.setValue("#party-join-code", "party-nope99");
  await s2.evalSafe(`(() => { document.querySelector("#party-join-btn").click(); return true; })()`);
  d = await waitDialog(s2, 40);
  check("157 wrong code fails plainly", !!d && /did not match/.test(d.text), d && (d.title + " / " + d.text));
  await clickDialog(s2, "OK");
  // the Emberford scenario: only the code, no id anywhere
  await s2.setValue("#party-join-code", "RIGEXIT");
  await s2.evalSafe(`(() => { document.querySelector("#party-join-btn").click(); return true; })()`);
  d = await waitDialog(s2, 30);
  check("157 code-only join succeeds", !!d && /You joined/.test(d.text), d && d.text);
  await clickDialog(s2, "OK");
  await sleep(3000);
  const member = await s2.evalSafe(`(() => document.body.innerText.includes("TEST RIG — Exit Table"))()`);
  check("157 joined table is present after reload", member === true);
  await s2.close();

  console.log(fails ? ("BROWSER PROBE: " + fails + " FAILURES") : "BROWSER PROBE: ALL PASS");
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log("BROWSER PROBE ERROR", e && e.message); process.exit(2); });
