#!/usr/bin/env node
const { launch, sleep } = require("./drive");
(async () => {
  const s = await launch("recheck165-debug4");
  await s.goto("/index.html");
  await sleep(2500);
  let ready = false;
  for (let i = 0; i < 14 && !ready; i++) {
    ready = (await s.evalSafe(`!!document.querySelector("#auth-email")`)) === true;
    if (!ready) {
      await s.evalSafe(`(() => { const b = document.querySelector("#home-signin-link") || document.querySelector("#auth-signin-btn"); if (b) b.click(); return !!b; })()`);
      await sleep(1400);
    }
  }
  console.log("FORM READY:", ready);
  await s.setValue("#auth-email", "rig-dm@test.local");
  await s.setValue("#auth-password", "TestRig-2026!");
  await s.clickSel("#auth-signin-btn");
  for (let i = 0; i < 6; i++) {
    await sleep(5000);
    const st = await s.evalSafe(`(() => {
      const keys = Object.keys(localStorage).filter(k => k.includes("supabase") || k.includes("auth"));
      const err = document.querySelector("#auth-error, .auth-error, #signin-error");
      return {
        tokenKeys: keys,
        authFormStillThere: !!document.querySelector("#auth-email"),
        errText: err ? err.textContent.trim().slice(0, 200) : null,
        bodyHead: (document.body.innerText || "").slice(0, 120)
      };
    })()`);
    console.log("T+" + (i + 1) * 5 + "s:", JSON.stringify(st));
    if (st && !st.authFormStillThere) break;
  }
  console.log("CONSOLE ERRORS:", JSON.stringify(s.consoleErrors || []).slice(0, 1200));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("DEBUG ERROR " + String(e && e.stack || e).slice(0, 500)); process.exit(1); });
