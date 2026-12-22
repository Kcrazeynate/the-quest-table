#!/usr/bin/env node
// Debug 3: sign in, then read performance resource entries to see
// exactly which clone requests completed, their status and duration.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const s = await launch("group2-debug3");
  try { await signIn(s, "rig-explorer@test.local", "TestRig-2026!"); console.log("signIn returned"); }
  catch (e) { console.log("signIn threw:", e.message); }
  for (let i = 0; i < 12; i++) {
    const st = await s.evalSafe(`(() => {
      const a = document.querySelector("#app");
      const res = performance.getEntriesByType("resource")
        .filter(e => e.name.includes("supabase.co"))
        .map(e => ({ u: e.name.split("supabase.co")[1].slice(0, 90), ms: Math.round(e.duration), st: e.responseStatus || 0, size: e.transferSize }));
      return { appHidden: a ? a.classList.contains("hidden") : "no-app",
               gateHidden: (document.querySelector("#gate") || {}).classList ? document.querySelector("#gate").classList.contains("hidden") : "?",
               n: res.length, res: res.slice(-14) };
    })()`);
    console.log("t+" + (i * 10) + "s appHidden=" + (st && st.appHidden) + " gateHidden=" + (st && st.gateHidden) + " nRes=" + (st && st.n));
    if (st && st.res) for (const r of st.res) console.log("   ", r.ms + "ms", "st=" + r.st, r.u);
    if (st && st.appHidden === false) break;
    await sleep(10000);
  }
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR", e && e.message); process.exit(2); });
