#!/usr/bin/env node
// Debug 2: probe the clone project API from INSIDE the page (same
// proxy path the app uses), timed, and inspect sign-in state.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const s = await launch("group2-debug2");
  await s.goto("/index.html");
  await sleep(4000);
  const probe = await s.evalSafe(`(async () => {
    const out = {};
    const key = "sb_publishable_lb5jLYch9MNN_X7CBaesxw_uJP5kL48";
    const base = "https://yenjnwgshqattyxbsnra.supabase.co";
    async function timed(name, url, opts) {
      const t0 = Date.now();
      try {
        const r = await fetch(url, opts);
        const txt = await r.text();
        out[name] = { status: r.status, ms: Date.now() - t0, body: txt.slice(0, 120) };
      } catch (e) { out[name] = { error: String(e), ms: Date.now() - t0 }; }
    }
    await timed("rest_campaigns", base + "/rest/v1/campaigns?select=id&limit=1", { headers: { apikey: key } });
    await timed("auth_token", base + "/auth/v1/token?grant_type=password", {
      method: "POST", headers: { apikey: key, "Content-Type": "application/json" },
      body: JSON.stringify({ email: "rig-dm@test.local", password: "TestRig-2026!" })
    });
    return out;
  })()`);
  console.log("in-page probes:", JSON.stringify(probe, null, 1));
  try { await signIn(s, "rig-dm@test.local", "TestRig-2026!"); console.log("signIn returned"); }
  catch (e) { console.log("signIn threw:", e.message); }
  for (let i = 0; i < 20; i++) {
    const st = await s.evalSafe(`(() => {
      const a = document.querySelector("#app");
      const ls = Object.keys(window.localStorage || {}).filter(k => k.includes("supabase") || k.includes("sb-"));
      return { appHidden: a ? a.classList.contains("hidden") : "no-app", lsKeys: ls,
               authMsg: (document.querySelector("#auth-message") || {}).textContent || "" };
    })()`);
    console.log("t+" + (i * 6) + "s", JSON.stringify(st));
    if (st && st.appHidden === false) break;
    await sleep(6000);
  }
  console.log("consoleErrors:", JSON.stringify(s.consoleErrors.slice(0, 8)));
  console.log("exceptions:", JSON.stringify(s.exceptions.slice(0, 3)));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR", e && e.message); process.exit(2); });
