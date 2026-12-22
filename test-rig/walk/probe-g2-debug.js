#!/usr/bin/env node
// Debug: sign in as DM, watch startup, dump session diagnostics.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const s = await launch("group2-debug");
  try { await signIn(s, "rig-dm@test.local", "TestRig-2026!"); console.log("signIn returned"); }
  catch (e) { console.log("signIn threw:", e.message); }
  for (let i = 0; i < 40; i++) {
    const st = await s.evalSafe(`(() => {
      const a = document.querySelector("#app");
      return { appHidden: a ? a.classList.contains("hidden") : "no-app",
               authHidden: (document.querySelector("#auth-section")||{}).classList ? document.querySelector("#auth-section").classList.contains("hidden") : "?",
               bodySnippet: (document.body.innerText || "").slice(0, 200).split(String.fromCharCode(10)).join(" | ") };
    })()`);
    console.log("t+" + (i * 6) + "s", JSON.stringify(st));
    if (st && st.appHidden === false) break;
    await sleep(6000);
  }
  console.log("consoleErrors:", JSON.stringify(s.consoleErrors.slice(0, 10), null, 1));
  console.log("exceptions:", JSON.stringify(s.exceptions.slice(0, 5), null, 1));
  console.log("failedRequests:", JSON.stringify(s.failedRequests.slice(0, 15), null, 1));
  console.log("prodRequests:", s.prodRequests.length);
  const supa = s.requests.filter(u => u.includes("supabase.co"));
  console.log("supabase requests:", supa.length);
  console.log(supa.slice(0, 25).join("\n"));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR", e && e.message); process.exit(2); });
