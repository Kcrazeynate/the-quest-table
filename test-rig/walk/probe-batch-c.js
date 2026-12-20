#!/usr/bin/env node
// Probe C: context-first drives. Every session explicitly
// switches to a named campaign and verifies mode/tab state
// before measuring.
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const PW = "TestRig-2026!";
function result(item, ok, detail) { console.log("RESULT " + item + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 240)); }
async function dismissNotice(s) { await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`); }
async function dismissCharChoice(s) {
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(600);
}
async function headerText(s) { return s.evalSafe(`(() => { const el = document.querySelector("#campaign-subtitle, #header-subtitle, .header-subtitle"); return el ? el.textContent : ""; })()`); }
async function switchToTable(s, nameRe, expectCampaignRe) {
  await openTab(s, "home"); await sleep(800);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const v = document.querySelector("#home-profile-view"); if (v && v.classList.contains("hidden")) { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => ${nameRe}.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await dismissCharChoice(s);
  const h = await headerText(s);
  return h;
}

(async () => {
  // ================= DM on Main =================
  const dm = await launch("batchc-dm");
  await signIn(dm, "rig-dm@test.local", PW);
  await dismissNotice(dm); await dismissCharChoice(dm);
  const h1 = await switchToTable(dm, /Main Table/, /Main Campaign/);
  const mode1 = await dm.evalSafe(`(() => document.body.className)()`);
  console.log("CTX dm-main header=" + JSON.stringify(h1) + " body=" + mode1);

  // 131: Starter Table card (fully finished via probe-C setup)
  await openTab(dm, "home"); await sleep(800);
  await dm.evalSafe(`(() => { const v = document.querySelector("#home-profile-view"); if (v && v.classList.contains("hidden")) { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
  await dm.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  const cards = await dm.evalSafe(`(() => Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")).map(c => ({ head: (c.textContent || "").replace(/\\s+/g, " ").slice(0, 60), hasLeave: !!c.querySelector("[data-profile-leave]") })))()`);
  const starter = (cards || []).find(c => /Starter Table/.test(c.head));
  const mainT = (cards || []).find(c => /Main Table/.test(c.head));
  result("131", !!(starter && !starter.hasLeave && mainT && mainT.hasLeave), "starter=" + JSON.stringify(starter) + " main=" + JSON.stringify(mainT));

  // 133 DM + 151 on the log tab (mode must be DM)
  await openTab(dm, "log"); await sleep(3000); await dismissCharChoice(dm);
  const logCtx = await dm.evalSafe(`(() => ({ tab: sessionStorage.getItem("hub-current-tab"), body: document.body.className, panelHidden: document.querySelector("#tab-log").classList.contains("hidden"), formVis: (() => { const f = document.querySelector("#log-form"); return !!f && f.offsetParent !== null; })(), kids: document.querySelectorAll("#log-list > *").length }))()`);
  result("133-dm-control", !!(logCtx && logCtx.tab === "log" && /mode-dm/.test(logCtx.body) && logCtx.formVis), JSON.stringify(logCtx));
  await dm.evalSafe(`(() => { window.scrollTo(0, 0); return true; })()`);
  await sleep(500);
  await openTab(dm, "characters"); await sleep(1500);
  await openTab(dm, "log"); await sleep(3000);
  const land = await dm.evalSafe(`(() => { const list = document.querySelector("#log-list"); const last = list && list.lastElementChild; if (!last) return { nolast: true, kids: list ? list.children.length : -1 }; const r = last.getBoundingClientRect(); return { lastBottom: Math.round(r.bottom), vh: window.innerHeight, kids: list.children.length }; })()`);
  result("151", !!(land && !land.nolast && land.lastBottom <= land.vh + 40 && land.lastBottom > land.vh - 500), JSON.stringify(land));

  // 139 DM hint
  await openTab(dm, "quests"); await sleep(3000);
  const q = await dm.evalSafe(`(() => ({ tab: sessionStorage.getItem("hub-current-tab"), hint: (document.querySelector("#quests-hint") || {}).textContent || "", kids: document.querySelectorAll("#quests-list > *").length }))()`);
  result("139-dm", /Edit list/.test(String(q && q.hint)), JSON.stringify(q));

  // 145 re-measure with the panel active
  await openTab(dm, "characters"); await sleep(3000);
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const t = card && card.querySelector("[data-card-toggle]"); if (t) t.click(); return true; })()`);
  await sleep(1000);
  const openState = await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const d = card && card.querySelector("[data-npc-details]"); const b = card && card.querySelector("[data-card-close]"); return { tab: sessionStorage.getItem("hub-current-tab"), detailsOpen: !!d && !d.classList.contains("hidden"), btnVis: !!b && b.offsetParent !== null }; })()`);
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const b = card && card.querySelector("[data-card-close]"); if (b) b.click(); return true; })()`);
  await sleep(800);
  const afterClose = await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const d = card && card.querySelector("[data-npc-details]"); return { hidden: !!d && d.classList.contains("hidden"), open: !!card && card.classList.contains("card-open") }; })()`);
  result("145", !!(openState && openState.detailsOpen && openState.btnVis && afterClose.hidden && !afterClose.open), "open=" + JSON.stringify(openState) + " after=" + JSON.stringify(afterClose));

  // 130: AI Table (state deleted by setup)
  const h2 = await switchToTable(dm, /AI Table/, /AI Campaign/);
  console.log("CTX dm-ai header=" + JSON.stringify(h2));
  await openTab(dm, "state"); await sleep(4000);
  const st = await dm.evalSafe(`(() => { const w = document.querySelector("#state-current"); return { tab: sessionStorage.getItem("hub-current-tab"), text: w ? (w.textContent || "").replace(/\\s+/g, " ").slice(0, 300) : "", editBtn: !!document.querySelector("#state-edit-btn") }; })()`);
  result("130", !!(st && /no database State version yet/.test(st.text) && st.editBtn), JSON.stringify(st));
  await dm.close();

  // ================= DM fresh: 142 throttled first-open =================
  const dm2 = await launch("batchc-dm2");
  await signIn(dm2, "rig-dm@test.local", PW);
  await dismissNotice(dm2); await dismissCharChoice(dm2);
  await switchToTable(dm2, /Main Table/, /Main Campaign/);
  try { await dm2.send("Network.enable"); await dm2.send("Network.emulateNetworkConditions", { offline: false, latency: 900, downloadThroughput: 40000, uploadThroughput: 40000 }); } catch (e) { console.log("throttle failed " + e); }
  await dm2.evalSafe(`(() => { window.__ovSeen = false; const t = setInterval(() => { const ov = document.querySelector("#story-loading-overlay"); if (ov && !ov.classList.contains("hidden")) window.__ovSeen = true; }, 30); setTimeout(() => clearInterval(t), 15000); return true; })()`);
  await openTab(dm2, "story"); await sleep(6000);
  const ov = await dm2.evalSafe(`(() => { const ov = document.querySelector("#story-loading-overlay"); return { seen: !!window.__ovSeen, hiddenNow: !!ov && ov.classList.contains("hidden"), tab: sessionStorage.getItem("hub-current-tab") }; })()`);
  try { await dm2.send("Network.emulateNetworkConditions", { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 }); } catch (e) {}
  result("142-overlay", !!(ov && ov.seen && ov.hiddenNow), JSON.stringify(ov));
  await dm2.close();

  // ================= P1 on Main =================
  const p1 = await launch("batchc-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissNotice(p1); await dismissCharChoice(p1);
  const hp = await switchToTable(p1, /Main Table/, /Main Campaign/);
  console.log("CTX p1-main header=" + JSON.stringify(hp));
  await openTab(p1, "log"); await sleep(3000);
  const pl = await p1.evalSafe(`(() => ({ tab: sessionStorage.getItem("hub-current-tab"), body: document.body.className, formVis: (() => { const f = document.querySelector("#log-form"); return !!f && f.offsetParent !== null; })(), listVis: (() => { const l = document.querySelector("#log-list"); return !!l && l.offsetParent !== null; })() }))()`);
  result("133", !!(pl && pl.tab === "log" && /mode-player/.test(pl.body) && !pl.formVis && pl.listVis), JSON.stringify(pl));
  await openTab(p1, "quests"); await sleep(3000);
  const pq = await p1.evalSafe(`(() => (document.querySelector("#quests-hint") || {}).textContent || "")()`);
  result("139-quests", /Your DM keeps this list/.test(String(pq)), "hint=" + pq);
  await openTab(p1, "characters"); await sleep(2500);
  const jv1 = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return { vis: !!r && !r.classList.contains("hidden"), tab: sessionStorage.getItem("hub-current-tab") }; })()`);
  await openTab(p1, "story"); await sleep(2500);
  const jv2 = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return { vis: !!r && !r.classList.contains("hidden"), tab: sessionStorage.getItem("hub-current-tab") }; })()`);
  result("136", !!(jv1 && jv1.vis && jv2 && !jv2.vis), "characters=" + JSON.stringify(jv1) + " story=" + JSON.stringify(jv2));
  // 169 with full dice state dump
  await openTab(p1, "dice"); await sleep(3000);
  const dz = await p1.evalSafe(`(async () => {
    const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click();
    await new Promise(r => setTimeout(r, 600));
    const roller = document.querySelector("#dice-roller");
    const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod");
    if (!src || !mod) return { missing: true, roller: roller ? roller.value : null };
    const seen = [];
    for (const o of Array.from(src.options)) {
      src.value = o.value; src.dispatchEvent(new Event("change", { bubbles: true }));
      await new Promise(r => setTimeout(r, 350));
      seen.push(o.value + "=" + mod.value);
      if (mod.value !== "0" && mod.value !== "") break;
    }
    src.value = "manual"; src.dispatchEvent(new Event("change", { bubbles: true }));
    await new Promise(r => setTimeout(r, 600));
    return { roller: roller ? roller.value : null, seen, afterManual: mod.value };
  })()`);
  result("169", !!(dz && dz.afterManual === "0" && (dz.seen || []).some(x => !/=0$/.test(x) && !/=$/.test(x))), JSON.stringify(dz));
  await p1.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
