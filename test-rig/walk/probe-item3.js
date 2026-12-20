// Probe: where does a PEND sign-in actually land, and what does
// the DM's profile Tables panel offer for opening another table's
// campaign? Dumps DOM state only; changes nothing.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";

(async () => {
  let s = await launch("item3probe-pend");
  try {
    await signIn(s, "rig-pend@test.local", PW);
    await sleep(12000);
    const dump = await s.evalSafe(`(() => {
      const vis = (el) => !!el && !el.classList.contains("hidden");
      const gate = document.querySelector("#gate");
      const app = document.querySelector("#app");
      const gj = document.querySelector("#gate-join");
      const err = document.querySelector("#auth-error");
      const note = document.querySelector("#auth-note");
      return {
        gateVisible: vis(gate), appVisible: vis(app), gateJoinVisible: vis(gj),
        authError: err ? err.textContent : null,
        authNote: note ? note.textContent : null,
        bodyStart: (document.body.innerText || "").slice(0, 600)
      };
    })()`);
    console.log("PEND DUMP " + JSON.stringify(dump, null, 1));
    await s.shot("probe-pend");
  } catch (e) { console.log("PEND PROBE ERROR " + e.message); }
  try { await s.close(); } catch (e) {}

  s = await launch("item3probe-dm");
  try {
    await signIn(s, "rig-dm@test.local", PW);
    await sleep(8000);
    // Click the profile "Tables" panel button if present.
    const clicked = await s.evalSafe(`(() => {
      const b = Array.from(document.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Tables" && x.offsetParent !== null);
      if (b) { b.click(); return true; }
      return false;
    })()`);
    console.log("DM tables-panel button clicked: " + clicked);
    await sleep(6000);
    const dump = await s.evalSafe(`(() => {
      const panels = Array.from(document.querySelectorAll("[id*=profile], [id*=tables]")).map(el => el.id).slice(0, 20);
      const cards = Array.from(document.querySelectorAll(".card")).filter(c => (c.textContent || "").includes("ITEM3")).map(c => ({
        text: (c.textContent || "").replace(/\\s+/g, " ").slice(0, 300),
        buttons: Array.from(c.querySelectorAll("button")).map(b => (b.textContent || "").trim()).slice(0, 10)
      }));
      return { panels, item3Cards: cards };
    })()`);
    console.log("DM DUMP " + JSON.stringify(dump, null, 1));
    await s.shot("probe-dm-tables");
  } catch (e) { console.log("DM PROBE ERROR " + e.message); }
  try { await s.close(); } catch (e) {}
})().catch(e => { console.error("PROBE CRASHED", e); process.exit(1); });
