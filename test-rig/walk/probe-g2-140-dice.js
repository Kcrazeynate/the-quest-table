#!/usr/bin/env node
// Follow-up supplementary probe (CLONE rig only): fix 140 dice-design
// remove confirm title. The staged browser-probe.js covers the quest
// delete confirm, a representative alert and a prompt, but not the
// dice3d.js bridge call. The remove button (#design-remove) only
// unhides when a custom design exists in localStorage; we seed that
// key with a 1x1 png data URL, unhide the button the same way
// updateCustomDesignUI does, click it, and read the app dialog.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
let fails = 0;
function check(name, cond, detail) {
  console.log((cond ? "PASS " : "FAIL ") + name + (detail !== undefined ? " — " + detail : ""));
  if (!cond) fails++;
}
async function waitShell(s) {
  for (let i = 0; i < 60; i++) {
    const up = await s.evalSafe(`(() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })()`);
    if (up === true) { console.log("shell up after ~" + (i * 2) + "s"); return true; }
    await sleep(2000);
  }
  console.log("shell NEVER came up");
  return false;
}
(async () => {
  const s = await launch("group2-140-dice");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  const up = await waitShell(s);
  if (!up) { console.log("NOT-RUN: shell never loaded (clone project API)"); process.exit(3); }
  check("140 dice: app shell loaded (surface genuinely reached)", true);
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
  await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (box && !box.classList.contains("hidden")) { const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent||"").trim() === "Not yet"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
  const armed = await s.evalSafe(`(() => {
    try { window.localStorage.setItem("hub-dice3d-custom-design", "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8Xw8AAwMCAO+ip1sAAAAASUVORK5CYII="); } catch (e) { return "no-ls"; }
    const rm = document.querySelector("#design-remove");
    if (!rm) return "no-btn";
    rm.classList.remove("hidden");
    return "armed";
  })()`);
  check("140 dice: remove-design button present in DOM", armed === "armed", armed);
  await s.evalSafe(`(() => { const rm = document.querySelector("#design-remove"); if (rm) rm.click(); return !!rm; })()`);
  let d = null;
  for (let i = 0; i < 24 && !d; i++) {
    d = await s.evalSafe(`(() => {
      const m = document.querySelector("#app-dialog-modal");
      if (!m || m.classList.contains("hidden")) return null;
      return { title: document.querySelector("#app-dialog-title").textContent,
               text: document.querySelector("#app-dialog-text").textContent };
    })()`);
    if (!d) await sleep(500);
  }
  check("140 dice-design remove confirm title is 'Remove this design?'", !!d && d.title === "Remove this design?", d && d.title);
  check("140 dice-design remove body matches", !!d && d.text === "Remove your custom dice design? You can upload it again any time.", d && d.text);
  // Cancel via "Keep it" — the design must survive.
  await s.evalSafe(`(() => { const b = Array.from(document.querySelectorAll("#app-dialog-modal button")).find(x => (x.textContent||"").trim() === "Keep it"); if (b) b.click(); return !!b; })()`);
  await sleep(600);
  const kept = await s.evalSafe(`(() => { try { return !!window.localStorage.getItem("hub-dice3d-custom-design"); } catch (e) { return null; } })()`);
  check("140 dice: Keep it leaves the design in place", kept === true);
  await s.close();
  console.log(fails ? ("140 DICE PROBE: " + fails + " FAILURES") : "140 DICE PROBE: ALL PASS");
  process.exit(fails ? 1 : 0);
})().catch(e => { console.log("140 DICE PROBE ERROR", e && e.message); process.exit(2); });
