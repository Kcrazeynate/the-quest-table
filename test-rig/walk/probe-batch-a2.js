#!/usr/bin/env node
// Small-fix batch fix-up drives: same items as probe-batch-a but
// with the walk's char-choice dismissal and longer waits.
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const PW = "TestRig-2026!";
function result(item, ok, detail) { console.log("RESULT " + item + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 240)); }
async function dismissNotice(s) { await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`); }
async function dismissCharChoice(s) {
  for (let i = 0; i < 10; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(800);
}
async function openProfileTab(s, tab) {
  await openTab(s, "home"); await sleep(1000);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const v = document.querySelector("#home-profile-view"); if (v && v.classList.contains("hidden")) { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); } return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="${tab}"]'); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
}

(async () => {
  // ================= DM =================
  const dm = await launch("batch2-dm");
  await signIn(dm, "rig-dm@test.local", PW);
  await dismissNotice(dm);
  await dismissCharChoice(dm);

  await openProfileTab(dm, "campaigns");
  const cards = await dm.evalSafe(`(() => Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")).map(c => ({ text: (c.textContent || "").replace(/\\s+/g, " ").slice(0, 100), hasLeave: !!c.querySelector("[data-profile-leave]") })))()`);
  const endedCard = (cards || []).find(c => /Ended Campaign/.test(c.text));
  const mainCard = (cards || []).find(c => /Main Table/.test(c.text));
  result("131", !!(endedCard && !endedCard.hasLeave && mainCard && mainCard.hasLeave),
    "ended leave=" + (endedCard ? endedCard.hasLeave : "nocard") + " main leave=" + (mainCard ? mainCard.hasLeave : "nocard") + " ended=" + (endedCard ? endedCard.text : ""));
  result("137", !!(cards && cards.length > 1 && /Main Table/.test(cards[0].text)),
    "order=" + (cards || []).map(c => c.text.split("(")[0].trim()).join(" | "));

  await openTab(dm, "log"); await sleep(2500); await dismissCharChoice(dm);
  const dmForm = await dm.evalSafe(`(() => { const f = document.querySelector("#log-form"); return !!f && f.offsetParent !== null; })()`);
  result("133-dm-control", dmForm === true, "DM sees #log-form=" + dmForm);

  await openTab(dm, "quests"); await sleep(2500);
  const dmHint = await dm.evalSafe(`(() => (document.querySelector("#quests-hint") || {}).textContent || "")()`);
  result("139-dm", /Edit list/.test(String(dmHint)), "DM hint=" + dmHint);

  // 145 with verified open state
  await openTab(dm, "characters"); await sleep(2500);
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const t = card && card.querySelector("[data-card-toggle]"); if (t) t.click(); return true; })()`);
  await sleep(1000);
  const openState = await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const d = card && card.querySelector("[data-npc-details]"); const b = card && card.querySelector("[data-card-close]"); return { detailsOpen: !!d && !d.classList.contains("hidden"), btnVisible: !!b && b.offsetParent !== null }; })()`);
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const b = card && card.querySelector("[data-card-close]"); if (b) b.click(); return true; })()`);
  await sleep(800);
  const afterClose = await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const d = card && card.querySelector("[data-npc-details]"); return { hidden: !!d && d.classList.contains("hidden"), open: !!card && card.classList.contains("card-open") }; })()`);
  result("145", !!(openState && openState.detailsOpen && openState.btnVisible && afterClose.hidden && !afterClose.open),
    "open=" + JSON.stringify(openState) + " after=" + JSON.stringify(afterClose));

  // 151 re-drive
  await openTab(dm, "log"); await sleep(2500);
  await dm.evalSafe(`(() => { window.scrollTo(0, 0); return true; })()`);
  await sleep(600);
  await openTab(dm, "characters"); await sleep(1500);
  await openTab(dm, "log"); await sleep(3000);
  const land = await dm.evalSafe(`(() => { const list = document.querySelector("#log-list"); const last = list && list.lastElementChild; if (!last) return { nolast: true, kids: list ? list.children.length : -1 }; const r = last.getBoundingClientRect(); return { lastBottom: Math.round(r.bottom), vh: window.innerHeight }; })()`);
  result("151", !!(land && !land.nolast && land.lastBottom <= land.vh + 40 && land.lastBottom > land.vh - 500), JSON.stringify(land));

  // 130: switch to the AI campaign via the Tables cards (state
  // rows for it were deleted by probe-setup.sql)
  await openProfileTab(dm, "campaigns");
  await dm.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /AI Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(4000);
  await dismissCharChoice(dm);
  await openTab(dm, "state"); await sleep(3500);
  const st = await dm.evalSafe(`(() => { const w = document.querySelector("#state-current"); return { text: w ? (w.textContent || "").replace(/\\s+/g, " ").slice(0, 300) : "", editBtn: !!document.querySelector("#state-edit-btn"), histBtn: !!document.querySelector("#state-history-btn") }; })()`);
  result("130", !!(st && /no database State version yet/.test(st.text) && st.editBtn), JSON.stringify(st));

  // 142 throttled: stretch the stories fetch so the overlay shows
  try { await dm.send("Network.enable"); await dm.send("Network.emulateNetworkConditions", { offline: false, latency: 700, downloadThroughput: 60000, uploadThroughput: 60000 }); } catch (e) {}
  await dm.evalSafe(`(() => { window.__ovSeen = false; const t = setInterval(() => { const ov = document.querySelector("#story-loading-overlay"); if (ov && !ov.classList.contains("hidden")) window.__ovSeen = true; }, 30); setTimeout(() => clearInterval(t), 12000); return true; })()`);
  await openTab(dm, "story"); await sleep(5000);
  const ov = await dm.evalSafe(`(() => { const ov = document.querySelector("#story-loading-overlay"); return { seen: !!window.__ovSeen, hiddenNow: !!ov && ov.classList.contains("hidden") }; })()`);
  try { await dm.send("Network.emulateNetworkConditions", { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 }); } catch (e) {}
  result("142-overlay", !!(ov && ov.seen && ov.hiddenNow), JSON.stringify(ov));
  await dm.close();

  // ================= P1 =================
  const p1 = await launch("batch2-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissNotice(p1);
  await dismissCharChoice(p1);

  await openTab(p1, "log"); await sleep(2500);
  const plForm = await p1.evalSafe(`(() => { const f = document.querySelector("#log-form"); const list = document.querySelector("#log-list"); return { formVisible: !!f && f.offsetParent !== null, listVisible: !!list && list.offsetParent !== null, listKids: list ? list.children.length : -1 }; })()`);
  result("133", !!(plForm && !plForm.formVisible && plForm.listVisible), JSON.stringify(plForm));

  await openTab(p1, "quests"); await sleep(2500);
  const plHint = await p1.evalSafe(`(() => (document.querySelector("#quests-hint") || {}).textContent || "")()`);
  result("139-quests", /Your DM keeps this list/.test(String(plHint)), "player hint=" + plHint);

  await openTab(p1, "characters"); await sleep(2000);
  const jvChars = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return !!r && !r.classList.contains("hidden"); })()`);
  await openTab(p1, "story"); await sleep(2000);
  const jvStory = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return !!r && !r.classList.contains("hidden"); })()`);
  await openTab(p1, "settings"); await sleep(1500);
  const jvSettings = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return !!r && !r.classList.contains("hidden"); })()`);
  result("136", jvChars === true && jvStory === false && jvSettings === false, "characters=" + jvChars + " story=" + jvStory + " settings=" + jvSettings);

  // 169 improved: find a skill source that yields a non-zero bonus
  await openTab(p1, "dice"); await sleep(2500);
  const mz = await p1.evalSafe(`(async () => {
    const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click();
    await new Promise(r => setTimeout(r, 600));
    const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod");
    if (!src || !mod) return { missing: true };
    let best = null;
    for (const o of Array.from(src.options)) {
      if (o.value.indexOf("skill:") !== 0 && o.value.indexOf("save:") !== 0 && o.value.indexOf("ability:") !== 0) continue;
      src.value = o.value; src.dispatchEvent(new Event("change", { bubbles: true }));
      await new Promise(r => setTimeout(r, 500));
      if (mod.value !== "0" && mod.value !== "") { best = { source: o.value, val: mod.value }; break; }
    }
    if (!best) return { noNonZeroSource: true };
    src.value = "manual"; src.dispatchEvent(new Event("change", { bubbles: true }));
    await new Promise(r => setTimeout(r, 700));
    return { best, afterManual: mod.value };
  })()`);
  result("169", !!(mz && mz.best && mz.afterManual === "0"), JSON.stringify(mz));
  await p1.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
