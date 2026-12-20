// Item 3 UI rehearsal (clone only). Drives the staged app through
// the three new client surfaces:
//   U1  join link -> campaign password prompt (wrong, then right)
//   U3  party join form -> password prompt for the table's room
//   U2  Campaign Settings invite section: state line, change the
//       password (proven by a fresh join), then remove it.
// Run from the rig walk dir with QT_SITE pointing at the rig site:
//   QT_SITE=$HOME/workspace/dnd-hub/test-rig/site node walk-item3.js
const fs = require("fs");
const path = require("path");
const { launch, sleep, waitFor } = require("./drive");
const { signIn, openTab, switchToCampaign } = require("./util");

const PW = "TestRig-2026!";
const DM = "rig-dm@test.local", P1 = "rig-p1@test.local", P2 = "rig-p2@test.local", PEND = "rig-pend@test.local";
const U = "71580000-0000-4000-8000-000000002004";
const Y = "71580000-0000-4000-8000-000000001002";
const OUT = path.join(__dirname, "item3-walk-results.txt");

const results = [];
const t0 = Date.now();
function chk(name, ok, detail) {
  results.push({ name, ok: !!ok, detail: String(detail || "").slice(0, 300) });
  console.log((ok ? "PASS " : "FAIL ") + name + (detail ? " — " + String(detail).slice(0, 220) : ""));
}
async function shot(s, name) { try { await s.shot("item3-" + name); } catch (e) {} }
async function dismissNotice(s) {
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
}
async function dismissCharChoice(s) {
  for (let i = 0; i < 16; i++) {
    const hit = await s.evalSafe(`(() => {
      const box = document.querySelector("#party-char-choice-modal");
      if (!box || box.classList.contains("hidden")) return false;
      const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet");
      if (b) { b.click(); return true; }
      return false;
    })()`);
    if (hit !== true) break;
    await sleep(700);
  }
}
async function settle(s) { await dismissNotice(s); await dismissCharChoice(s); }
function promptState(s) {
  return s.evalSafe(`(() => {
    const box = document.querySelector("#invite-code-prompt");
    if (!box) return null;
    const q = (id) => document.querySelector(id);
    return {
      hidden: box.classList.contains("hidden"),
      title: (q("#invite-code-title") || {}).textContent || "",
      hint: (q("#invite-code-hint") || {}).textContent || "",
      label: (q("#invite-code-label") || {}).textContent || "",
      type: (q("#invite-code-input") || {}).type || "",
      err: (q("#invite-code-error") || {}).textContent || ""
    };
  })()`);
}
async function waitPrompt(s, timeout) {
  try {
    await waitFor(async () => { const st = await promptState(s); return st && !st.hidden; }, timeout || 60000);
    return await promptState(s);
  } catch (e) { return await promptState(s); }
}
async function clickDialogOk(s) {
  return s.evalSafe(`(() => {
    const m = document.querySelector("#app-dialog-modal");
    if (!m || m.classList.contains("hidden")) return false;
    const b = Array.from(m.querySelectorAll("button")).find(x => x.offsetParent !== null);
    if (b) { b.click(); return true; }
    return false;
  })()`);
}

(async () => {
  // ---------- U1: P1 joins the UI Room through its invite link ----------
  let s = await launch("item3-p1");
  try {
    await signIn(s, P1, PW);
    await settle(s);
    await s.goto("/?join=" + U);
    await sleep(3000);
    await settle(s);
    let st = await waitPrompt(s);
    chk("U1 password prompt appears on the join link", !!st && !st.hidden, st ? JSON.stringify(st) : "no prompt");
    if (st && !st.hidden) {
      chk("U1 prompt title names the campaign", st.title === "Join ITEM3 UI Room", st.title);
      chk("U1 prompt hint speaks of a password", /has a password/.test(st.hint), st.hint);
      chk("U1 prompt label is Campaign password", st.label === "Campaign password", st.label);
      chk("U1 prompt input is a password field", st.type === "password", st.type);
      await s.setValue("#invite-code-input", "nope");
      await s.clickSel("#invite-code-join");
      let st2 = null;
      try {
        await waitFor(async () => { const p = await promptState(s); return p && !p.hidden && /did not match/.test(p.err); }, 45000);
        st2 = await promptState(s);
      } catch (e) { st2 = await promptState(s); }
      chk("U1 wrong password is refused in the prompt", !!st2 && /did not match/.test(st2.err), st2 ? st2.err : "no re-prompt");
      if (st2 && !st2.hidden) {
        await s.setValue("#invite-code-input", "swordfish");
        await s.clickSel("#invite-code-join");
        await sleep(6000);
        await settle(s);
        const after = await promptState(s);
        chk("U1 right password joins (prompt gone)", !after || after.hidden, after ? JSON.stringify(after) : "prompt element gone");
      }
    }
    await shot(s, "u1-done");
  } catch (e) { chk("U1 session completed", false, e.message); await shot(s, "u1-error"); }
  try { await s.close(); } catch (e) {}

  // ---------- U3: PEND joins party Y through the join form ----------
  s = await launch("item3-pend");
  try {
    await signIn(s, PEND, PW);
    await settle(s);
    await openTab(s, "campaigns");
    await sleep(2500);
    await s.setValue("#party-join-id", Y);
    await s.setValue("#party-join-code", "item3-ui-party");
    await s.clickSel("#party-join-btn");
    let st = await waitPrompt(s);
    chk("U3 party form asks for the room password", !!st && !st.hidden && /has a password/.test(st.hint || ""), st ? JSON.stringify(st) : "no prompt");
    if (st && !st.hidden) {
      await s.setValue("#invite-code-input", "swordfish");
      await s.clickSel("#invite-code-join");
      let dlg = false;
      try {
        await waitFor(async () => {
          const m = await s.evalSafe(`(() => { const el = document.querySelector("#app-dialog-modal"); return !!el && !el.classList.contains("hidden") && (el.innerText || "").includes("You joined"); })()`);
          return m === true;
        }, 45000);
        dlg = true;
      } catch (e) {}
      chk("U3 joined alert names the party", dlg, "");
      if (dlg) await clickDialogOk(s);
      await sleep(5000);
      await settle(s);
    }
    await shot(s, "u3-done");
  } catch (e) { chk("U3 session completed", false, e.message); await shot(s, "u3-error"); }
  try { await s.close(); } catch (e) {}

  // ---------- U2: DM settings — state, change, remove ----------
  s = await launch("item3-dm");
  let dmOk = false;
  try {
    await signIn(s, DM, PW);
    await settle(s);
    const switched = await switchToCampaign(s, "ITEM3 UI Room");
    chk("U2 DM switched to the UI Room", switched === true, "");
    await settle(s);
    await openTab(s, "campaigns");
    let noteText = "";
    try {
      await waitFor(async () => {
        noteText = await s.evalSafe(`(document.querySelector("#campaign-join-password-note") || {}).textContent || ""`);
        return !!noteText;
      }, 60000);
    } catch (e) {}
    chk("U2 settings say a password is set", noteText === "A password is set. Players must enter it to join.", noteText);
    const removeVisible = await s.evalSafe(`(() => { const r = document.querySelector("#campaign-join-password-remove-row"); return !!r && !r.classList.contains("hidden"); })()`);
    chk("U2 remove option is offered", removeVisible === true, "");
    await s.setValue("#campaign-join-password", "brandnew");
    await s.clickSel("#campaign-invite-save");
    let savedNote = "";
    try {
      await waitFor(async () => {
        savedNote = await s.evalSafe(`(document.querySelector("#campaign-invite-note") || {}).textContent || ""`);
        return savedNote === "Invite settings saved.";
      }, 45000);
    } catch (e) {}
    chk("U2 change saves through the invite Save button", savedNote === "Invite settings saved.", savedNote);
    dmOk = true;
    await shot(s, "u2-changed");
  } catch (e) { chk("U2 DM session completed", false, e.message); await shot(s, "u2-error"); }

  // P2 proves the changed password: old one refused, new one joins.
  if (dmOk) {
    let s2 = await launch("item3-p2");
    try {
      await signIn(s2, P2, PW);
      await settle(s2);
      await s2.goto("/?join=" + U);
      await sleep(3000);
      await settle(s2);
      let st = await waitPrompt(s2);
      chk("U2 P2 is asked for a password", !!st && !st.hidden, st ? JSON.stringify(st) : "no prompt");
      if (st && !st.hidden) {
        await s2.setValue("#invite-code-input", "swordfish");
        await s2.clickSel("#invite-code-join");
        let st2 = null;
        try {
          await waitFor(async () => { const p = await promptState(s2); return p && !p.hidden && /did not match/.test(p.err); }, 45000);
          st2 = await promptState(s2);
        } catch (e) { st2 = await promptState(s2); }
        chk("U2 the old password no longer works", !!st2 && /did not match/.test(st2.err), st2 ? st2.err : "no refusal");
        if (st2 && !st2.hidden) {
          await s2.setValue("#invite-code-input", "brandnew");
          await s2.clickSel("#invite-code-join");
          await sleep(6000);
          await settle(s2);
          const after = await promptState(s2);
          chk("U2 the new password joins", !after || after.hidden, "");
        }
      }
      await shot(s2, "u2-p2-done");
    } catch (e) { chk("U2 P2 session completed", false, e.message); await shot(s2, "u2-p2-error"); }
    try { await s2.close(); } catch (e) {}

    // DM removes the password.
    try {
      await s.evalSafe(`(() => { const c = document.querySelector("#campaign-join-password-remove"); if (c) { c.checked = true; c.dispatchEvent(new Event("change", { bubbles: true })); } return !!c; })()`);
      await s.clickSel("#campaign-invite-save");
      let savedNote = "";
      try {
        await waitFor(async () => {
          savedNote = await s.evalSafe(`(document.querySelector("#campaign-invite-note") || {}).textContent || ""`);
          return savedNote === "Invite settings saved.";
        }, 45000);
      } catch (e) {}
      chk("U2 remove saves through the invite Save button", savedNote === "Invite settings saved.", savedNote);
      await shot(s, "u2-removed");
    } catch (e) { chk("U2 remove step completed", false, e.message); }
  }
  try { await s.close(); } catch (e) {}

  const lines = results.map(r => (r.ok ? "PASS " : "FAIL ") + r.name + (r.detail ? " — " + r.detail : ""));
  lines.push("elapsed_s=" + Math.round((Date.now() - t0) / 1000));
  fs.writeFileSync(OUT, lines.join("\n") + "\n");
  console.log("WROTE " + OUT);
})().catch(e => { console.error("WALK CRASHED", e); process.exit(1); });
