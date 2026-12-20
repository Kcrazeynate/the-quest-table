#!/usr/bin/env node
// Probe D: direct-click tab navigation (util.openTab early-exits
// on a fresh session because inactive panels do not carry the
// hidden class until the first real switchTab runs).
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
function result(item, ok, detail) { console.log("RESULT " + item + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 240)); }
async function dismissNotice(s) { await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`); }
async function dismissCharChoice(s) {
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(500);
}
async function goTab(s, name) {
  await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="${name}"]'); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  await dismissCharChoice(s);
}
async function switchToTable(s, nameRe) {
  await goTab(s, "home");
  await s.evalSafe(`(() => { const v = document.querySelector("#home-profile-view"); if (v && v.classList.contains("hidden")) { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => ${nameRe}.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await dismissCharChoice(s);
}

(async () => {
  // ================= DM on Main =================
  const dm = await launch("batchd-dm");
  await signIn(dm, "rig-dm@test.local", PW);
  await dismissNotice(dm); await dismissCharChoice(dm);
  await switchToTable(dm, /Main Table/);

  await goTab(dm, "log");
  const logCtx = await dm.evalSafe(`(() => ({ tab: sessionStorage.getItem("hub-current-tab"), body: document.body.className, formVis: (() => { const f = document.querySelector("#log-form"); return !!f && f.offsetParent !== null; })(), kids: document.querySelectorAll("#log-list > *").length }))()`);
  result("133-dm-control", !!(logCtx && logCtx.tab === "log" && /mode-dm/.test(logCtx.body) && logCtx.formVis), JSON.stringify(logCtx));
  await dm.evalSafe(`(() => { window.scrollTo(0, 0); return true; })()`);
  await sleep(500);
  await goTab(dm, "characters");
  await goTab(dm, "log");
  const land = await dm.evalSafe(`(() => { const list = document.querySelector("#log-list"); const last = list && list.lastElementChild; if (!last) return { nolast: true, kids: list ? list.children.length : -1 }; const r = last.getBoundingClientRect(); return { lastBottom: Math.round(r.bottom), vh: window.innerHeight, kids: list.children.length }; })()`);
  result("151", !!(land && !land.nolast && land.lastBottom <= land.vh + 40 && land.lastBottom > land.vh - 500), JSON.stringify(land));

  await goTab(dm, "quests");
  const q = await dm.evalSafe(`(() => ({ tab: sessionStorage.getItem("hub-current-tab"), hint: (document.querySelector("#quests-hint") || {}).textContent || "", kids: document.querySelectorAll("#quests-list > *").length }))()`);
  result("139-dm", /Edit list/.test(String(q && q.hint)), JSON.stringify(q));

  await goTab(dm, "characters");
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const t = card && card.querySelector("[data-card-toggle]"); if (t) t.click(); return true; })()`);
  await sleep(1000);
  const openState = await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const d = card && card.querySelector("[data-npc-details]"); const b = card && card.querySelector("[data-card-close]"); return { tab: sessionStorage.getItem("hub-current-tab"), detailsOpen: !!d && !d.classList.contains("hidden"), btnVis: !!b && b.offsetParent !== null }; })()`);
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const b = card && card.querySelector("[data-card-close]"); if (b) b.click(); return true; })()`);
  await sleep(800);
  const afterClose = await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const d = card && card.querySelector("[data-npc-details]"); return { hidden: !!d && d.classList.contains("hidden"), open: !!card && card.classList.contains("card-open") }; })()`);
  result("145", !!(openState && openState.detailsOpen && openState.btnVis && afterClose.hidden && !afterClose.open), "open=" + JSON.stringify(openState) + " after=" + JSON.stringify(afterClose));

  // 142 throttled first story open (this session has not opened it)
  try { await dm.send("Network.enable"); await dm.send("Network.emulateNetworkConditions", { offline: false, latency: 900, downloadThroughput: 40000, uploadThroughput: 40000 }); } catch (e) {}
  await dm.evalSafe(`(() => { window.__ovSeen = false; const t = setInterval(() => { const ov = document.querySelector("#story-loading-overlay"); if (ov && !ov.classList.contains("hidden")) window.__ovSeen = true; }, 30); setTimeout(() => clearInterval(t), 15000); return true; })()`);
  await goTab(dm, "story");
  await sleep(2500);
  const ov = await dm.evalSafe(`(() => { const ov = document.querySelector("#story-loading-overlay"); return { seen: !!window.__ovSeen, hiddenNow: !!ov && ov.classList.contains("hidden"), tab: sessionStorage.getItem("hub-current-tab") }; })()`);
  try { await dm.send("Network.emulateNetworkConditions", { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 }); } catch (e) {}
  result("142-overlay", !!(ov && ov.seen && ov.hiddenNow), JSON.stringify(ov));

  // 130 on the AI campaign
  await switchToTable(dm, /AI Table/);
  await goTab(dm, "state");
  await sleep(1500);
  const st = await dm.evalSafe(`(() => { const w = document.querySelector("#state-current"); return { tab: sessionStorage.getItem("hub-current-tab"), text: w ? (w.textContent || "").replace(/\\s+/g, " ").slice(0, 300) : "", editBtn: !!document.querySelector("#state-edit-btn") }; })()`);
  result("130", !!(st && /no database State version yet/.test(st.text) && st.editBtn), JSON.stringify(st));
  await dm.close();

  // ================= P1 on Main =================
  const p1 = await launch("batchd-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissNotice(p1); await dismissCharChoice(p1);
  await switchToTable(p1, /Main Table/);
  await goTab(p1, "log");
  const pl = await p1.evalSafe(`(() => ({ tab: sessionStorage.getItem("hub-current-tab"), body: document.body.className, formVis: (() => { const f = document.querySelector("#log-form"); return !!f && f.offsetParent !== null; })(), listVis: (() => { const l = document.querySelector("#log-list"); return !!l && l.offsetParent !== null; })() }))()`);
  result("133", !!(pl && pl.tab === "log" && /mode-player/.test(pl.body) && !pl.formVis && pl.listVis), JSON.stringify(pl));
  await goTab(p1, "quests");
  const pq = await p1.evalSafe(`(() => (document.querySelector("#quests-hint") || {}).textContent || "")()`);
  result("139-quests", /Your DM keeps this list/.test(String(pq)), "hint=" + pq);
  await goTab(p1, "characters");
  const jv1 = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return { vis: !!r && !r.classList.contains("hidden"), tab: sessionStorage.getItem("hub-current-tab") }; })()`);
  await goTab(p1, "story");
  const jv2 = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return { vis: !!r && !r.classList.contains("hidden"), tab: sessionStorage.getItem("hub-current-tab") }; })()`);
  await goTab(p1, "settings");
  const jv3 = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return { vis: !!r && !r.classList.contains("hidden"), tab: sessionStorage.getItem("hub-current-tab") }; })()`);
  result("136", !!(jv1 && jv1.vis && jv2 && !jv2.vis && jv3 && !jv3.vis), "characters=" + JSON.stringify(jv1) + " story=" + JSON.stringify(jv2) + " settings=" + JSON.stringify(jv3));
  await goTab(p1, "dice");
  const dz = await p1.evalSafe(`(async () => {
    const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click();
    await new Promise(r => setTimeout(r, 600));
    const roller = document.querySelector("#dice-roller");
    const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod");
    if (!src || !mod) return { missing: true };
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
