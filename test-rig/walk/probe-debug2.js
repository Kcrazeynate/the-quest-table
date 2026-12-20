#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const dm = await launch("batch-debug2");
  await signIn(dm, "rig-dm@test.local", "TestRig-2026!");
  await sleep(1500);
  const d = await dm.evalSafe(`(() => {
    const vis = [];
    document.querySelectorAll(".modal, [id*=modal], [id*=dialog], [id*=notice], [id*=overlay]").forEach(el => {
      if (el.offsetParent !== null || getComputedStyle(el).position === "fixed") {
        const cs = getComputedStyle(el);
        if (cs.display !== "none" && cs.visibility !== "hidden" && !el.classList.contains("hidden")) vis.push(el.id + "|" + el.className + "|" + (el.textContent || "").replace(/\\s+/g, " ").slice(0, 90));
      }
    });
    return { body: document.body.className, vis };
  })()`);
  console.log(JSON.stringify(d, null, 1));
  await dm.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
