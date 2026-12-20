// CHECKER drive for item 3 U2 + U3 (clone only, staged app).
// Deterministic fixture: UI Room U has password 'swordfish'; party
// Y's active room is U; P1 is a member of neither.
//   U2  DM opens Campaign Settings for U: state line + remove row
//       render; DM sets a NEW password ('brandnew2') via the UI Save.
//   U3  P1 uses the party join form for Y: prompt appears, wrong
//       password refused, the NEW password joins (also proving U2's
//       set-new-password-then-prove-it through the UI).
//   U2b DM ticks remove + saves: state line flips to "No password
//       is set." and the remove row hides.
const fs = require("fs");
const path = require("path");
const { launch, sleep, waitFor } = require("./drive");
const { signIn, openTab } = require("./util");

const PW = "TestRig-2026!";
const DM = "rig-dm@test.local", P1 = "rig-p1@test.local";
const Y = "71580000-0000-4000-8000-000000001002";
const OUT = path.join(__dirname, "checker-u2u3-results.txt");

const results = [];
const t0 = Date.now();
function chk(name, ok, detail) {
  results.push({ name, ok: !!ok, detail: String(detail || "").slice(0, 300) });
  console.log((ok ? "PASS " : "FAIL ") + name + (detail ? " — " + String(detail).slice(0, 220) : ""));
}
async function shot(s, name) { try { await s.shot("checker-" + name); } catch (e) {} }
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
    }, 60000);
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
      label: (q("#invite-code-label") || {}).textContent || "",
      type: (q("#invite-code-input") || {}).type || "",
      err: (q("#invite-code-error") || {}).textContent || ""
    };
  })()`);
}
async function waitPrompt(s, timeout) {
  try {
    await waitFor(async () => { const st = await promptState(s); return st && !st.hidden; }, timeout || 90000);
    return await promptState(s);
  } catch (e) { return await promptState(s); }
}
async function waitRefusal(s) {
  try {
    await waitFor(async () => { const p = await promptState(s); return p && !p.hidden && /did not match/.test(p.err); }, 60000);
    return await promptState(s);
  } catch (e) { return await promptState(s); }
}
async function pwNote(s) {
  return s.evalSafe(`(document.querySelector("#campaign-join-password-note") || {}).textContent || ""`);
}
async function waitPwNote(s, want, timeout) {
  let got = "";
  try {
    await waitFor(async () => { got = await pwNote(s); return got === want; }, timeout || 90000);
  } catch (e) {}
  return got;
}
async function waitSaved(s, timeout) {
  let got = "";
  try {
    await waitFor(async () => {
      got = await s.evalSafe(`(document.querySelector("#campaign-invite-note") || {}).textContent || ""`);
      return got === "Invite settings saved.";
    }, timeout || 60000);
  } catch (e) {}
  return got;
}

(async () => {
  // ---------- U2 part 1: DM settings, password known set ----------
  let s = await launch("checker-dm");
  let dmReady = false;
  try {
    const ok = await signInVerified(s, DM);
    chk("U2 DM sign-in verified", ok, "");
    await settle(s);
    let switched = false;
    try {
      await waitFor(async () => {
        switched = await s.evalSafe(`(() => {
          const panelBtn = Array.from(document.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Tables" && x.offsetParent !== null);
          const cards = Array.from(document.querySelectorAll(".card"));
          const card = cards.find(c => (c.textContent || "").includes("ITEM3 UI Room") && (c.textContent || "").includes("Switch to this campaign"));
          if (!card) { if (panelBtn) panelBtn.click(); return false; }
          const btn = Array.from(card.querySelectorAll("button")).find(b => (b.textContent || "").includes("Switch to this campaign"));
          if (!btn) { if (panelBtn) panelBtn.click(); return false; }
          btn.click();
          return true;
        })()`);
        return switched === true;
      }, 90000);
    } catch (e) {}
    chk("U2 Tables panel switch to the UI Room clicked", switched === true, "");
    let onRoom = false;
    try {
      await waitFor(async () => {
        const t = await s.evalSafe(`(document.querySelector("#campaign-subtitle") || {}).textContent || ""`);
        return /ITEM3 UI Room/.test(t || "");
      }, 90000);
      onRoom = true;
    } catch (e) {}
    chk("U2 DM is viewing the UI Room", onRoom, "");
    await settle(s);
    await openTab(s, "campaigns");
    await sleep(3000);
    await settle(s);
    const note = await waitPwNote(s, "A password is set. Players must enter it to join.");
    chk("U2 settings state line says a password is set", note === "A password is set. Players must enter it to join.", note);
    const removeVisible = await s.evalSafe(`(() => { const r = document.querySelector("#campaign-join-password-remove-row"); return !!r && !r.classList.contains("hidden"); })()`);
    chk("U2 remove tick-box row is visible", removeVisible === true, "");
    await shot(s, "u2-set-state");
    // Set a NEW password through the UI save.
    await s.setValue("#campaign-join-password", "brandnew2");
    await s.clickSel("#campaign-invite-save");
    const saved = await waitSaved(s);
    chk("U2 set-new-password saves through the invite Save button", saved === "Invite settings saved.", saved);
    const note2 = await waitPwNote(s, "A password is set. Players must enter it to join.", 30000);
    chk("U2 state line still says a password is set after the change", note2 === "A password is set. Players must enter it to join.", note2);
    dmReady = saved === "Invite settings saved.";
    await shot(s, "u2-changed");
  } catch (e) { chk("U2 DM session completed", false, e.message); await shot(s, "u2-error"); }

  // ---------- U3: P1 party join form, proving the new password ----------
  if (dmReady) {
    let s2 = await launch("checker-p1");
    try {
      const ok = await signInVerified(s2, P1);
      chk("U3 P1 sign-in verified", ok, "");
      await settle(s2);
      await openTab(s2, "campaigns");
      await sleep(2500);
      await s2.setValue("#party-join-id", Y);
      await s2.setValue("#party-join-code", "item3-ui-party");
      await s2.clickSel("#party-join-btn");
      const st = await waitPrompt(s2);
      chk("U3 party form asks for the room password", !!st && !st.hidden && /has a password/.test(st.hint || ""), st ? JSON.stringify(st) : "no prompt");
      if (st && !st.hidden) {
        chk("U3 prompt label/input are the password ones", st.label === "Campaign password" && st.type === "password", JSON.stringify(st));
        await s2.setValue("#invite-code-input", "swordfish");
        await s2.clickSel("#invite-code-join");
        const stW = await waitRefusal(s2);
        chk("U3 the OLD password is refused after the DM's change", !!stW && /did not match/.test(stW.err), stW ? stW.err : "no refusal");
        if (stW && !stW.hidden) {
          await s2.setValue("#invite-code-input", "brandnew2");
          await s2.clickSel("#invite-code-join");
          let joined = false, how = "";
          try {
            await waitFor(async () => {
              const dlg = await s2.evalSafe(`(() => { const el = document.querySelector("#app-dialog-modal"); return !!el && !el.classList.contains("hidden") && (el.innerText || "").includes("You joined"); })()`);
              if (dlg === true) { joined = true; how = "joined dialog"; return true; }
              const p = await promptState(s2);
              if (p && p.hidden) { joined = true; how = "prompt closed"; return true; }
              return false;
            }, 60000);
          } catch (e) {}
          chk("U3 the NEW password joins through the party form", joined, how);
          await s2.evalSafe(`(() => { const m = document.querySelector("#app-dialog-modal"); if (m && !m.classList.contains("hidden")) { const b = Array.from(m.querySelectorAll("button")).find(x => x.offsetParent !== null); if (b) b.click(); } return true; })()`);
          await sleep(4000);
          await settle(s2);
        }
      }
      await shot(s2, "u3-done");
    } catch (e) { chk("U3 session completed", false, e.message); await shot(s2, "u3-error"); }
    try { await s2.close(); } catch (e) {}

    // ---------- U2 part 2: DM removes the password ----------
    try {
      await settle(s);
      const ticked = await s.evalSafe(`(() => { const c = document.querySelector("#campaign-join-password-remove"); if (!c) return false; c.checked = true; c.dispatchEvent(new Event("change", { bubbles: true })); c.dispatchEvent(new Event("click", { bubbles: true })); return c.checked; })()`);
      chk("U2 remove tick-box ticked", ticked === true, "");
      await s.clickSel("#campaign-invite-save");
      const saved2 = await waitSaved(s);
      chk("U2 remove saves through the invite Save button", saved2 === "Invite settings saved.", saved2);
      const note3 = await waitPwNote(s, "No password is set.");
      chk("U2 state line flips to no-password after remove", note3 === "No password is set.", note3);
      const removeHidden = await s.evalSafe(`(() => { const r = document.querySelector("#campaign-join-password-remove-row"); return !!r && r.classList.contains("hidden"); })()`);
      chk("U2 remove row hides once no password is set", removeHidden === true, "");
      await shot(s, "u2-removed");
    } catch (e) { chk("U2 remove step completed", false, e.message); await shot(s, "u2-remove-error"); }
  }
  try { await s.close(); } catch (e) {}

  const lines = results.map(r => (r.ok ? "PASS " : "FAIL ") + r.name + (r.detail ? " — " + r.detail : ""));
  lines.push("elapsed_s=" + Math.round((Date.now() - t0) / 1000));
  fs.writeFileSync(OUT, lines.join("\n") + "\n");
  console.log("WROTE " + OUT);
})().catch(e => { console.error("WALK CRASHED", e); process.exit(1); });
