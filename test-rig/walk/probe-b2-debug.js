#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn, openTab, switchToCampaign } = require("./util");
(async () => {
  const s = await launch("group2-debug");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  const dump = async (label) => {
    const d = await s.evalSafe(`(() => ({
      url: location.href,
      bodyClass: document.body.className,
      campaignName: (document.querySelector("#campaign-name") || {}).textContent || (document.querySelector(".campaign-title") || {}).textContent || null,
      headerText: (document.querySelector("header") || {}).innerText ? document.querySelector("header").innerText.slice(0,200) : null,
      tabsVisible: Array.from(document.querySelectorAll(".tab-btn")).map(b => b.dataset.tab + ":" + (b.offsetParent !== null)),
      boardHidden: document.querySelector("#tab-board") ? document.querySelector("#tab-board").classList.contains("hidden") : "no-panel",
      msgListRect: (() => { const el = document.querySelector("#messages-list"); if (!el) return "none"; const r = el.getBoundingClientRect(); return [r.top, r.bottom, r.height].join("/"); })(),
      bodyStart: document.body.innerText.slice(0, 300)
    }))()`);
    console.log("== " + label + " ==");
    console.log(JSON.stringify(d, null, 1));
  };
  await sleep(6000);
  const auth = await s.evalSafe(`(() => ({
    appVisible: (() => { const a = document.querySelector("#app"); return !!a && !a.classList.contains("hidden"); })(),
    lsKeys: Object.keys(localStorage).filter(k => /supabase|auth|sb-/i.test(k)),
    authErr: (document.querySelector("#auth-error") || {}).textContent || null,
    landingVisible: (() => { const l = document.querySelector("#landing"); return !!l && !l.classList.contains("hidden"); })()
  }))()`);
  console.log("AUTH STATE:", JSON.stringify(auth));
  console.log("SESSION SUMMARY:", JSON.stringify(s.summary(), null, 1).slice(0, 3000));
  console.log("SUPABASE REQUESTS:", JSON.stringify(s.requests.filter(u => u.includes("supabase")), null, 1).slice(0, 1500));
  await dump("after signIn");
  const sw = await switchToCampaign(s, "TEST RIG — Main Campaign");
  console.log("switchToCampaign returned:", sw);
  await dump("after switch");
  await openTab(s, "board");
  await sleep(2000);
  await dump("after openTab board");
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR", e && e.message); process.exit(2); });
