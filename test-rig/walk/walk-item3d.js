// Item 3 UI rehearsal, final targeted pass (clone only).
// PEND's sign-in kept failing the "#app visible" check. This run
// dumps where PEND actually lands after sign-in; if it is the
// gate's join step, it takes the gate's own "explore first" exit,
// then drives the party join form (U3) in the same session.
const fs = require("fs");
const path = require("path");
const { launch, sleep, waitFor } = require("./drive");
const { signIn, openTab } = require("./util");

const PW = "TestRig-2026!";
const PEND = "rig-pend@test.local";
const Y = "71580000-0000-4000-8000-000000001002";
const OUT = path.join(__dirname, "item3-walk-d-results.txt");
const results = [];
function chk(name, ok, detail) {
  results.push({ name, ok: !!ok });
  console.log((ok ? "PASS " : "FAIL ") + name + (detail ? " — " + String(detail).slice(0, 400) : ""));
}
function promptState(s) {
  return s.evalSafe(`(() => {
    const box = document.querySelector("#invite-code-prompt");
    if (!box) return null;
    const q = (id) => document.querySelector(id);
    return { hidden: box.classList.contains("hidden"), hint: (q("#invite-code-hint") || {}).textContent || "", err: (q("#invite-code-error") || {}).textContent || "" };
  })()`);
}

(async () => {
  const s = await launch("item3d-pend");
  try {
    await signIn(s, PEND, PW);
    await sleep(10000);
    let dump = await s.evalSafe(`(() => {
      const vis = (el) => !!el && !el.classList.contains("hidden");
      return {
        gate: vis(document.querySelector("#gate")),
        app: vis(document.querySelector("#app")),
        gateJoin: vis(document.querySelector("#gate-join")),
        authError: (document.querySelector("#auth-error") || {}).textContent || "",
        gateText: (document.querySelector("#gate") || {}).innerText ? document.querySelector("#gate").innerText.slice(0, 300) : ""
      };
    })()`);
    console.log("PEND LANDING " + JSON.stringify(dump));
    if (!dump.app) {
      // Try the gate's own exits, in the app's own words.
      const clicked = await s.evalSafe(`(() => {
        const ids = ["#gate-explore-btn", "#gate-back-btn"];
        for (const id of ids) { const b = document.querySelector(id); if (b && b.offsetParent !== null) { b.click(); return id; } }
        return "";
      })()`);
      console.log("gate exit clicked: " + clicked);
      await sleep(6000);
      dump = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return { app: !!a && !a.classList.contains("hidden") }; })()`);
      console.log("after gate exit, app visible: " + JSON.stringify(dump));
    }
    chk("U3 PEND reaches the app", !!(dump && dump.app), JSON.stringify(dump || {}));
    if (dump && dump.app) {
      await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
      await openTab(s, "campaigns");
      await sleep(2500);
      await s.setValue("#party-join-id", Y);
      await s.setValue("#party-join-code", "item3-ui-party");
      await s.clickSel("#party-join-btn");
      let st = null;
      try {
        await waitFor(async () => { const p = await promptState(s); return p && !p.hidden; }, 60000);
        st = await promptState(s);
      } catch (e) { st = await promptState(s); }
      chk("U3 party form asks for the room password", !!st && !st.hidden && /has a password/.test(st.hint || ""), st ? JSON.stringify(st) : "no prompt");
      if (st && !st.hidden) {
        await s.setValue("#invite-code-input", "nope");
        await s.clickSel("#invite-code-join");
        let stW = null;
        try {
          await waitFor(async () => { const p = await promptState(s); return p && !p.hidden && /did not match/.test(p.err); }, 45000);
          stW = await promptState(s);
        } catch (e) { stW = await promptState(s); }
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
          if (dlg) await s.evalSafe(`(() => { const m = document.querySelector("#app-dialog-modal"); const b = Array.from(m.querySelectorAll("button")).find(x => x.offsetParent !== null); if (b) b.click(); return !!b; })()`);
          await sleep(4000);
        }
      }
    }
    await s.shot("item3d-u3-done");
  } catch (e) { chk("U3 session completed", false, e.message); try { await s.shot("item3d-u3-error"); } catch (e2) {} }
  try { await s.close(); } catch (e) {}
  fs.writeFileSync(OUT, results.map(r => (r.ok ? "PASS " : "FAIL ") + r.name).join("\n") + "\n");
  console.log("WROTE " + OUT);
})().catch(e => { console.error("WALK CRASHED", e); process.exit(1); });
