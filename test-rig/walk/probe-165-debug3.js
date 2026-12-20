#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const s = await launch("recheck165-debug3");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  await sleep(3000);
  const diag = await s.evalSafe(`(() => {
    const out = {};
    out.url = location.href;
    out.avatarBtn = !!document.querySelector("#profile-avatar-btn");
    out.authFormVisible = !!document.querySelector("#auth-email");
    out.bodyTextHead = (document.body.innerText || "").slice(0, 300);
    out.modal = (() => { const m = document.querySelector("#party-char-choice-modal"); return m ? { hidden: m.classList.contains("hidden"), text: (m.innerText || "").slice(0, 200) } : null; })();
    out.gateVisible = !!document.querySelector("#no-campaign-gate:not(.hidden), .gate-screen:not(.hidden)");
    return out;
  })()`);
  console.log("DIAG:", JSON.stringify(diag, null, 1));
  console.log("CONSOLE ERRORS:", JSON.stringify(s.consoleErrors || []).slice(0, 1500));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("DEBUG ERROR " + String(e && e.stack || e).slice(0, 500)); process.exit(1); });
