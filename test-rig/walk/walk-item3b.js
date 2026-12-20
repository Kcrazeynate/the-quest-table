// Item 3 UI rehearsal, follow-up (clone only). Walk 1 proved the
// join-link prompt end to end. This run covers what walk 1's
// driving missed:
//   U3  party join form -> password prompt (wrong, then right),
//       with a verified sign-in first (walk 1's PEND session never
//       actually signed in, so its form drive no-opped).
//   U2  DM reaches the UI Room through the Home story picker (the
//       campaigns-tab card switcher only lists the current table),
//       checks the settings state line, changes the password,
//       proves the change with a fresh P2 join, then removes it.
const fs = require("fs");
const path = require("path");
const { launch, sleep, waitFor } = require("./drive");
const { signIn, openTab } = require("./util");

const PW = "TestRig-2026!";
const DM = "rig-dm@test.local", P2 = "rig-p2@test.local", PEND = "rig-pend@test.local";
const U = "71580000-0000-4000-8000-000000002004";
const Y = "71580000-0000-4000-8000-000000001002";
const OUT = path.join(__dirname, "item3-walk-b-results.txt");

const results = [];
const t0 = Date.now();
function chk(name, ok, detail) {
  results.push({ name, ok: !!ok, detail: String(detail || "").slice(0, 300) });
  console.log((ok ? "PASS " : "FAIL ") + name + (detail ? " — " + String(detail).slice(0, 220) : ""));
}
async function shot(s, name) { try { await s.shot("item3b-" + name); } catch (e) {} }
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
async function signedIn(s) {
  try {
    await waitFor(async () => {
      const v = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
      return v === true;
    }, 45000);
    return true;
  } catch (e) { return false; }
}
async function signInVerified(s, email) {
  await signIn(s, email, PW);
  if (await signedIn(s)) return true;
  await signIn(s, email, PW);
  return signedIn(s);
}
function promptState(s) {
  return s.evalSafe(`(() => {
    const box = document.querySelector("#invite-code-prompt");
    if (!box) return null;
    const q = (id) => document.querySelector(id);
    return {
      hidden: box.classList.contains("hidden"),
      title: (q("#invite-code-title") || {}).textContent || "",
      hint: (q("#invite-code-hint") || {}).textContent || "",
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
async function waitRefusal(s) {
  try {
    await waitFor(async () => { const p = await promptState(s); return p && !p.hidden && /did not match/.test(p.err); }, 45000);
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
  // ---------- U3: PEND joins party Y through the join form ----------
  let s = await launch("item3b-pend");
  try {
    const ok = await signInVerified(s, PEND);
    chk("U3 PEND sign-in verified", ok, "");
    await settle(s);
    await openTab(s, "campaigns");
    await sleep(2500);
    await s.setValue("#party-join-id", Y);
    await s.setValue("#party-join-code", "item3-ui-party");
    await s.clickSel("#party-join-btn");
    let st = await waitPrompt(s);
    chk("U3 party form asks for the room password", !!st && !st.hidden && /has a password/.test(st.hint || ""), st ? JSON.stringify(st) : "no prompt");
    if (st && !st.hidden) {
      await s.setValue("#invite-code-input", "nope");
      await s.clickSel("#invite-code-join");
      const stW = await waitRefusal(s);
      chk("U3 wrong password refused in the prompt", !!stW && /did not match/.test(stW.err), stW ? stW.err : "no refusal");
      if (stW && !stW.hidden) {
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
    }
    await shot(s, "u3-done");
  } catch (e) { chk("U3 session completed", false, e.message); await shot(s, "u3-error"); }
  try { await s.close(); } catch (e) {}

  // ---------- U2: DM settings via the Home story picker ----------
  s = await launch("item3b-dm");
  let dmOk = false;
  try {
    const ok = await signInVerified(s, DM);
    chk("U2 DM sign-in verified", ok, "");
    await settle(s);
    let picked = false;
    try {
      await waitFor(async () => {
        picked = await s.evalSafe(`(() => {
          const sels = Array.from(document.querySelectorAll("#dm-campaign-picker select, #home-campaign-picker select"));
          const sel = sels.find(x => Array.from(x.options).some(o => o.value === "${U}"));
          if (!sel) return false;
          if (sel.value === "${U}") return true;
          sel.value = "${U}";
          sel.dispatchEvent(new Event("change", { bubbles: true }));
          return true;
        })()`);
        return picked === true;
      }, 60000);
    } catch (e) {}
    chk("U2 story picker offers the UI Room", picked === true, "");
    let onRoom = false;
    try {
      await waitFor(async () => {
        const t = await s.evalSafe(`(() => { const a = document.querySelector("#dm-campaign-name"); const b = document.querySelector("#home-campaign-name"); const c = document.querySelector(".app-subtitle, #campaign-subtitle"); return ((a||{}).textContent || "") + "|" + ((b||{}).textContent || "") + "|" + ((c||{}).textContent || ""); })()`);
        return /ITEM3 UI Room/.test(t || "");
      }, 60000);
      onRoom = true;
    } catch (e) {}
    chk("U2 DM is viewing the UI Room", onRoom, "");
    await settle(s);
    await openTab(s, "campaigns");
    let noteText = "";
    try {
      await waitFor(async () => {
        noteText = await s.evalSafe(`(document.querySelector("#campaign-join-password-note") || {}).textContent || ""`);
        return !!noteText;
      }, 60000);
    } catch (e) {}
    if (!noteText) {
      await s.goto("/index.html");
      await sleep(4000);
      await settle(s);
      await openTab(s, "campaigns");
      try {
        await waitFor(async () => {
          noteText = await s.evalSafe(`(document.querySelector("#campaign-join-password-note") || {}).textContent || ""`);
          return !!noteText;
        }, 60000);
      } catch (e) {}
    }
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
    dmOk = savedNote === "Invite settings saved.";
    await shot(s, "u2-changed");
  } catch (e) { chk("U2 DM session completed", false, e.message); await shot(s, "u2-error"); }

  // P2 proves the changed password on U.
  if (dmOk) {
    let s2 = await launch("item3b-p2");
    try {
      const ok = await signInVerified(s2, P2);
      chk("U2 P2 sign-in verified", ok, "");
      await settle(s2);
      await s2.goto("/?join=" + U);
      await sleep(3000);
      await settle(s2);
      let st = await waitPrompt(s2);
      chk("U2 P2 is asked for a password", !!st && !st.hidden, st ? JSON.stringify(st) : "no prompt");
      if (st && !st.hidden) {
        await s2.setValue("#invite-code-input", "swordfish");
        await s2.clickSel("#invite-code-join");
        const stW = await waitRefusal(s2);
        chk("U2 the old password no longer works", !!stW && /did not match/.test(stW.err), stW ? stW.err : "no refusal");
        if (stW && !stW.hidden) {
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
