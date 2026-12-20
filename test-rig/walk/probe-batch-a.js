#!/usr/bin/env node
// Small-fix batch per-item drives (clone only). Run AFTER the rig
// reseed + rehearsal/probe-setup.sql. Prints RESULT lines.
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const PW = "TestRig-2026!";
const MAIN = "71570000-0000-4000-8000-000000000103";
const AIC = "71570000-0000-4000-8000-000000000203";
const P2 = "71570000-0000-4000-8000-000000000031";
function result(item, ok, detail) { console.log("RESULT " + item + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 220)); }
async function dismissNotice(s) { await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`); }
async function openProfileTab(s, tab) {
  // Home hosts the profile view; the pill/avatar opens it.
  await openTab(s, "home"); await sleep(1200);
  await s.evalSafe(`(() => { const v = document.querySelector("#home-profile-view"); if (v && v.classList.contains("hidden")) { const b = document.querySelector(".profile-avatar-btn, #profile-pill"); if (b) b.click(); } return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="${tab}"]'); if (b) b.click(); return !!b; })()`);
  await sleep(1800);
}

(async () => {
  // ================= DM session =================
  const dm = await launch("batch-dm");
  await signIn(dm, "rig-dm@test.local", PW);
  await dismissNotice(dm);

  // ---- 131 + 137: Profile -> Tables cards
  await openProfileTab(dm, "campaigns");
  const cards = await dm.evalSafe(`(() => Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")).map(c => ({
    text: (c.textContent || "").replace(/\\s+/g, " ").slice(0, 90),
    hasLeave: !!c.querySelector("[data-profile-leave]")
  })))()`);
  const endedCard = (cards || []).find(c => /Ended Campaign/.test(c.text));
  const mainCard = (cards || []).find(c => /Main Table/.test(c.text));
  result("131", !!(endedCard && !endedCard.hasLeave && mainCard && mainCard.hasLeave),
    "ended leave=" + (endedCard ? endedCard.hasLeave : "nocard") + " main leave=" + (mainCard ? mainCard.hasLeave : "nocard") + " ended text=" + (endedCard ? endedCard.text : ""));
  result("137", !!(cards && cards.length > 1 && /Main Table/.test(cards[0].text)),
    "first card=" + (cards && cards[0] ? cards[0].text : "none") + " order=" + (cards || []).map(c => c.text.split("(")[0].trim()).join(" | "));

  // ---- 135: Friends chooser (DM view)
  await openProfileTab(dm, "friends");
  const fr1 = await dm.evalSafe(`(() => {
    const sel = document.querySelector("[data-friend-invite-campaign]");
    const openBtn = document.querySelector("[data-friend-invite]");
    return { selectPresentAtRest: !!sel, selectVisibleAtRest: !!(sel && sel.offsetParent !== null), openBtn: !!openBtn };
  })()`);
  await dm.evalSafe(`(() => { const b = document.querySelector("[data-friend-invite]"); if (b) b.click(); return true; })()`);
  await sleep(700);
  const fr2 = await dm.evalSafe(`(() => {
    const sel = document.querySelector("[data-friend-invite-campaign]");
    const send = document.querySelector("[data-friend-invite-send]");
    return { chooserVisible: !!(sel && sel.offsetParent !== null), sendVisible: !!(send && send.offsetParent !== null),
             options: sel ? Array.from(sel.options).map(o => o.textContent) : [] };
  })()`);
  result("135", !!(fr1 && fr1.openBtn && !fr1.selectVisibleAtRest && fr2 && fr2.chooserVisible && fr2.sendVisible && !fr2.options.some(o => /Ended/.test(o))),
    "atRest=" + JSON.stringify(fr1) + " afterOpen options=" + JSON.stringify(fr2 && fr2.options));

  // ---- 133 (DM control): log form visible for the DM
  await openTab(dm, "log"); await sleep(1500);
  const dmForm = await dm.evalSafe(`(() => { const f = document.querySelector("#log-form"); return !!f && f.offsetParent !== null; })()`);
  result("133-dm-control", dmForm === true, "DM sees #log-form=" + dmForm);

  // ---- 139 (DM half): quests hint, DM wording
  await openTab(dm, "quests"); await sleep(1500);
  const dmHint = await dm.evalSafe(`(() => (document.querySelector("#quests-hint") || {}).textContent || "")()`);
  result("139-dm", /Edit list/.test(String(dmHint)), "DM hint=" + dmHint);

  // ---- 145: Close sheet at the foot of an open character sheet
  await openTab(dm, "characters"); await sleep(1800);
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const head = card && card.querySelector("[data-card-toggle]"); if (head) head.click(); return true; })()`);
  await sleep(900);
  const closeBtn = await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const b = card && card.querySelector("[data-card-close]"); return { found: !!b, visible: !!(b && b.offsetParent !== null), label: b ? b.textContent.trim() : "" }; })()`);
  await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const b = card && card.querySelector("[data-card-close]"); if (b) b.click(); return true; })()`);
  await sleep(700);
  const afterClose = await dm.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigwald")); const d = card && card.querySelector("[data-npc-details]"); return { hidden: !!d && d.classList.contains("hidden"), open: !!card && card.classList.contains("card-open") }; })()`);
  result("145", !!(closeBtn && closeBtn.found && closeBtn.visible && afterClose && afterClose.hidden && !afterClose.open),
    "btn=" + JSON.stringify(closeBtn) + " after=" + JSON.stringify(afterClose));

  // ---- 142: Story Creator loading overlay
  await dm.evalSafe(`(() => { window.__ovSeen = false; const t = setInterval(() => { const ov = document.querySelector("#story-loading-overlay"); if (ov && !ov.classList.contains("hidden")) window.__ovSeen = true; }, 40); setTimeout(() => clearInterval(t), 6000); return true; })()`);
  await openTab(dm, "story"); await sleep(3500);
  const ov = await dm.evalSafe(`(() => { const ov = document.querySelector("#story-loading-overlay"); return { seen: !!window.__ovSeen, exists: !!ov, hasD20: !!(ov && ov.querySelector("svg")), text: ov ? (ov.textContent || "").trim() : "", hiddenNow: !!ov && ov.classList.contains("hidden"), listHasStories: (document.querySelector("#story-list") || {}).children ? document.querySelector("#story-list").children.length : -1 }; })()`);
  result("142", !!(ov && ov.exists && ov.hasD20 && /Loading stories/.test(ov.text) && ov.hiddenNow),
    JSON.stringify(ov));
  await dm.shot("batch-story-overlay-after");

  // ---- 151: Campaign Log lands on newest on EVERY open
  await openTab(dm, "log"); await sleep(2000);
  await dm.evalSafe(`(() => { window.scrollTo(0, 0); return true; })()`);
  await sleep(600);
  await openTab(dm, "characters"); await sleep(1200);
  await openTab(dm, "log"); await sleep(2500);
  const land = await dm.evalSafe(`(() => { const list = document.querySelector("#log-list"); const last = list && list.lastElementChild; if (!last) return { nolast: true }; const r = last.getBoundingClientRect(); return { lastBottom: Math.round(r.bottom), vh: window.innerHeight, scrollY: Math.round(window.scrollY) }; })()`);
  result("151", !!(land && !land.nolast && land.lastBottom <= land.vh + 40 && land.lastBottom > land.vh - 500),
    JSON.stringify(land));

  // ---- 130: State tools on an AI DM campaign with NO database State
  // (probe-setup.sql deleted ai_dm_state + versions for the AI campaign)
  await openProfileTab(dm, "campaigns");
  await dm.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => /AI Table/.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
  await openTab(dm, "state"); await sleep(3000);
  const st = await dm.evalSafe(`(() => { const w = document.querySelector("#state-current"); return { text: w ? (w.textContent || "").replace(/\\s+/g, " ").slice(0, 260) : "", tools: !!document.querySelector("#state-tools"), editBtn: !!document.querySelector("#state-edit-btn") }; })()`);
  result("130", !!(st && /no database State version yet/.test(st.text) && st.editBtn),
    JSON.stringify(st));
  await dm.close();

  // ================= P1 session =================
  const p1 = await launch("batch-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissNotice(p1);

  // ---- 133 (player): log form hidden in Player mode
  await openTab(p1, "log"); await sleep(1800);
  const plForm = await p1.evalSafe(`(() => { const f = document.querySelector("#log-form"); const list = document.querySelector("#log-list"); return { formVisible: !!f && f.offsetParent !== null, listVisible: !!list && list.offsetParent !== null, mode: document.body.className }; })()`);
  result("133", !!(plForm && !plForm.formVisible && plForm.listVisible), JSON.stringify(plForm));

  // ---- 139 (player halves): quests hint + vault trash button
  await openTab(p1, "quests"); await sleep(1500);
  const plHint = await p1.evalSafe(`(() => (document.querySelector("#quests-hint") || {}).textContent || "")()`);
  result("139-quests", /Your DM keeps this list/.test(String(plHint)), "player hint=" + plHint);
  await openProfileTab(p1, "vault");
  const vt = await p1.evalSafe(`(() => { const b = document.querySelector("[data-vault-delete]"); if (!b) return { found: false }; const r = b.getBoundingClientRect(); return { found: true, visible: b.offsetParent !== null, w: Math.round(r.width), h: Math.round(r.height), label: b.getAttribute("aria-label") }; })()`);
  result("139-vault", !!(vt && vt.found && vt.visible && vt.w >= 10 && vt.h >= 10), JSON.stringify(vt));

  // ---- 150: Turn Log Posting as includes tablemates
  await openTab(p1, "board"); await sleep(1800);
  const authors = await p1.evalSafe(`(() => { const sel = document.querySelector("#message-author"); return sel ? Array.from(sel.options).map(o => o.textContent) : []; })()`);
  result("150", !!(authors && authors.some(a => /Rig Player Two/.test(a)) && authors.some(a => /Rig DM/.test(a)) && authors.includes("Guest")),
    "options=" + JSON.stringify(authors));

  // ---- 164: send then cancel a friend request (P1 -> Rig Pending)
  await openProfileTab(p1, "friends");
  await p1.setValue("#friends-search", "Rig Pending");
  await p1.evalSafe(`(() => { const b = document.querySelector("#friends-search-btn") || Array.from(document.querySelectorAll("button")).find(x => /search/i.test(x.textContent || "")); if (b) b.click(); return true; })()`);
  await sleep(2500);
  const sendBtn = await p1.evalSafe(`(() => { const b = document.querySelector("[data-friend-request]"); return !!b; })()`);
  if (sendBtn) { await p1.evalSafe(`(() => { document.querySelector("[data-friend-request]").click(); return true; })()`); await sleep(2000); }
  const sentState = await p1.evalSafe(`(() => { const box = document.querySelector("#friends-search-results"); return { text: box ? (box.textContent || "").replace(/\\s+/g, " ").slice(0, 160) : "", cancelBtn: !!document.querySelector("[data-friend-cancel]") }; })()`);
  let cancelWorked = false, dlgText = "";
  if (sentState && sentState.cancelBtn) {
    await p1.evalSafe(`(() => { document.querySelector("[data-friend-cancel]").click(); return true; })()`);
    await sleep(900);
    dlgText = await p1.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ").slice(0, 160) : ""; })()`);
    await p1.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); if (!d) return false; const b = Array.from(d.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "OK"); if (b) b.click(); return !!b; })()`);
    await sleep(2000);
    const backState = await p1.evalSafe(`(() => { const box = document.querySelector("#friends-search-results"); return box ? (box.textContent || "").replace(/\\s+/g, " ").slice(0, 160) : ""; })()`);
    cancelWorked = /Send friend request/.test(String(backState));
  }
  result("164", !!(sendBtn && sentState && sentState.cancelBtn && cancelWorked), "sent=" + JSON.stringify(sentState) + " dlg=" + dlgText + " backToSend=" + cancelWorked);

  // ---- 136: Join Voice only in campaign context (Main table has a voice URL)
  await openTab(p1, "characters"); await sleep(1500);
  const jvChars = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return !!r && !r.classList.contains("hidden"); })()`);
  await openTab(p1, "story"); await sleep(1500);
  const jvStory = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return !!r && !r.classList.contains("hidden"); })()`);
  await openTab(p1, "settings"); await sleep(1200);
  const jvSettings = await p1.evalSafe(`(() => { const r = document.querySelector("#join-voice-row"); return !!r && !r.classList.contains("hidden"); })()`);
  result("136", jvChars === true && jvStory === false && jvSettings === false,
    "characters=" + jvChars + " story=" + jvStory + " settings=" + jvSettings);

  // ---- 169: Manual-zero on the dice roller (Main campaign)
  await openTab(p1, "dice"); await sleep(2000);
  const mz = await p1.evalSafe(`(async () => {
    const t = document.querySelector("#dice-options-toggle"); if (t && t.getAttribute("aria-expanded") !== "true") t.click();
    await new Promise(r => setTimeout(r, 600));
    const src = document.querySelector("#dice-mod-source"); const mod = document.querySelector("#dice-mod");
    if (!src || !mod) return { missing: true };
    const skill = Array.from(src.options).find(o => o.value.indexOf("skill:") === 0);
    if (skill) { src.value = skill.value; src.dispatchEvent(new Event("change", { bubbles: true })); }
    await new Promise(r => setTimeout(r, 900));
    const afterSkill = mod.value;
    src.value = "manual"; src.dispatchEvent(new Event("change", { bubbles: true }));
    await new Promise(r => setTimeout(r, 900));
    return { afterSkill, afterManual: mod.value };
  })()`);
  result("169", !!(mz && mz.afterManual === "0" && mz.afterSkill !== "0" && mz.afterSkill !== ""), JSON.stringify(mz));

  await p1.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
