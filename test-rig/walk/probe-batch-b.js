#!/usr/bin/env node
// Small-fix batch per-item drives, part B: AI-campaign items
// (127, 146, 147), P2 items (132, 153), fresh-session items
// (155), and 161/162 on a P1 session. Run after probe-setup.sql.
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const PW = "TestRig-2026!";
const MAIN = "71570000-0000-4000-8000-000000000103";
const AIC = "71570000-0000-4000-8000-000000000203";
function result(item, ok, detail) { console.log("RESULT " + item + " " + (ok ? "PASS" : "FAIL") + " " + String(detail || "").slice(0, 240)); }

async function dismissCharChoice(s) {
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await sleep(500);
}
async function goTab(s, name) {
  if (name === "dice") { await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`); }
  else { await s.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="${name}"]'); if (b) b.click(); return !!b; })()`); }
  await sleep(3000);
  await dismissCharChoice(s);
}
async function dismissNotice(s) { await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`); }
async function switchViaTables(s, nameRe) {
  await goTab(s, "home"); await sleep(1200);
  await s.evalSafe(`(() => { const v = document.querySelector("#home-profile-view"); if (v && v.classList.contains("hidden")) { const b = document.querySelector(".profile-avatar-btn, #profile-pill"); if (b) b.click(); } return true; })()`);
  await sleep(1000);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(1800);
  await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => ${nameRe}.test(x.textContent || "")); if (c) c.click(); return true; })()`);
  await sleep(3500);
}
async function makeRoll(s) {
  await s.evalSafe(`(() => { const f = document.querySelector("#dice-form"); if (f) f.requestSubmit(); return true; })()`);
  await sleep(3000);
}

(async () => {
  // ================= P1 on the AI campaign =================
  const p1 = await launch("batchb-p1");
  await signIn(p1, "rig-p1@test.local", PW);
  await dismissNotice(p1); await dismissCharChoice(p1);
  await switchViaTables(p1, /AI Table/);

  // ---- 127: pending roll request marks
  await goTab(p1, "dice"); await sleep(2200);
  async function setMark(v) { await p1.evalSafe(`(() => { try { localStorage.setItem("qtPendingRollRequest", ${JSON.stringify(JSON.stringify(v))}); } catch (e) {} return true; })()`); }
  async function getMark() { return p1.evalSafe(`(() => { try { return localStorage.getItem("qtPendingRollRequest"); } catch (e) { return "ERR"; } })()`); }
  await setMark({ id: "req-foreign", campaign_id: MAIN, at: Date.now() });
  await makeRoll(p1);
  const afterForeign = await getMark();
  await setMark({ id: "req-stale", campaign_id: AIC, at: Date.now() - 31 * 60000 });
  await makeRoll(p1);
  const afterStale = await getMark();
  await setMark("legacy-plain-string");
  await makeRoll(p1);
  const afterLegacy = await getMark();
  await setMark({ id: "req-fresh", campaign_id: AIC, at: Date.now() });
  await makeRoll(p1);
  const afterFresh = await getMark();
  const dlg = await p1.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ").slice(0, 140) : ""; })()`);
  result("127", afterForeign === null && afterStale === null && afterLegacy === null,
    "foreign=" + afterForeign + " stale=" + afterStale + " legacy=" + afterLegacy + " freshOutcome=" + (afterFresh === null ? "spent (invoke ok)" : "kept") + " dlg=" + dlg);

  // ---- 146 + 147: AI Chat (messages are on the MAIN campaign;
  // switch back first)
  await switchViaTables(p1, /Main Table/);
  await p1.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  const clip = await p1.evalSafe(`(() => {
    const list = document.querySelector("#aichat-list");
    if (!list) return { nolist: true };
    const bubbles = Array.from(list.querySelectorAll(".aichat-bubble"));
    let worst = 0, clippedP = 0;
    bubbles.forEach(b => { b.querySelectorAll("p").forEach(p => { const d = p.scrollHeight - p.clientHeight; if (d > worst) worst = d; if (d > 2) clippedP++; }); });
    list.scrollTop = list.scrollHeight;
    const last = bubbles[bubbles.length - 1];
    const lr = last ? last.getBoundingClientRect() : null;
    const box = list.getBoundingClientRect();
    return { bubbles: bubbles.length, worstPOverflow: worst, clippedP, lastVisible: !!lr && lr.bottom <= box.bottom + 2 && lr.top >= box.top - 2, gap: Math.round(list.scrollHeight - list.scrollTop - list.clientHeight) };
  })()`);
  result("146a", !!(clip && !clip.nolist && clip.clippedP === 0 && clip.lastVisible), JSON.stringify(clip));
  await p1.shot("batch-aichat-long");
  // 147: scroll to top, one tap on the jump button
  await p1.evalSafe(`(() => { const l = document.querySelector("#aichat-list"); if (l) l.scrollTop = 0; return true; })()`);
  await sleep(800);
  const btnShown = await p1.evalSafe(`(() => { const b = document.querySelector("#aichat-new-btn"); return !!b && !b.classList.contains("hidden"); })()`);
  await p1.evalSafe(`(() => { const b = document.querySelector("#aichat-new-btn"); if (b) b.click(); return true; })()`);
  await sleep(1500);
  const landed = await p1.evalSafe(`(() => { const l = document.querySelector("#aichat-list"); const b = document.querySelector("#aichat-new-btn"); return { gap: Math.round(l.scrollHeight - l.scrollTop - l.clientHeight), btnHidden: !!b && b.classList.contains("hidden") }; })()`);
  result("147", !!(btnShown && landed && landed.gap <= 80 && landed.btnHidden), "btnShown=" + btnShown + " landed=" + JSON.stringify(landed));
  // 146b: Play state styling
  await p1.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); if (b) b.click(); return true; })()`);
  await sleep(250);
  const playState = await p1.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); if (!b) return { nobtn: true }; const cs = getComputedStyle(b); return { label: b.textContent.trim(), cls: b.className, bg: cs.backgroundColor, color: cs.color }; })()`);
  result("146b", !!(playState && playState.label === "Pause" && /aichat-playing/.test(playState.cls || "")),
    JSON.stringify(playState));
  // 146c: backgrounding reconcile
  await p1.evalSafe(`(() => {
    Object.defineProperty(document, "hidden", { configurable: true, get: function () { return true; } });
    document.dispatchEvent(new Event("visibilitychange"));
    Object.defineProperty(document, "hidden", { configurable: true, get: function () { return false; } });
    document.dispatchEvent(new Event("visibilitychange"));
    return true;
  })()`);
  await sleep(600);
  const afterBg = await p1.evalSafe(`(() => { const b = document.querySelector("[data-aichat-id]"); return b ? b.textContent.trim() : "nobtn"; })()`);
  result("146c", afterBg === "Play", "label after background cycle=" + afterBg + " (state before: " + (playState && playState.label) + ")");

  // ---- 161: the update-notice reload URL keeps the session
  await p1.evalSafe(`(() => { try { const u = new URL(window.location.href); u.searchParams.set("_v", "999"); window.location.replace(u.toString()); } catch (e) { window.location.reload(); } return true; })()`);
  await sleep(5000);
  const sess = await p1.evalSafe(`(() => { const app = document.querySelector("#app"); const gate = document.querySelector("#gate"); return { appUp: !!app && !app.classList.contains("hidden"), gateUp: !!gate && !gate.classList.contains("hidden") }; })()`);
  result("161", !!(sess && sess.appUp && !sess.gateUp), JSON.stringify(sess));

  // ---- 162: catch a live placeholder in the vault list
  await goTab(p1, "home"); await sleep(1000);
  await p1.evalSafe(`(() => { window.__samples = []; const t = setInterval(() => { const el = document.querySelector("#vault-list"); if (el) window.__samples.push((el.textContent || "").trim().slice(0, 60)); }, 40); setTimeout(() => clearInterval(t), 4000); return true; })()`);
  await p1.evalSafe(`(() => { const v = document.querySelector("#home-profile-view"); if (v && v.classList.contains("hidden")) { const b = document.querySelector(".profile-avatar-btn, #profile-pill"); if (b) b.click(); } return true; })()`);
  await sleep(800);
  await p1.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="vault"]'); if (b) b.click(); return !!b; })()`);
  await sleep(4200);
  const samples = await p1.evalSafe(`(() => window.__samples || [])()`);
  const funny = (samples || []).filter(t => /Rolling for initiative|Bribing|Polishing|Waking the dragon|Herding|Sharpening|Unrolling|Feeding|Counting|Consulting|Checking for traps|Asking the bard|Rolling up|Measuring fifty|Brewing|Shaking out|Lighting|Stoking|Negotiating|Saddling|Reading the quest|Hiding the treasure|Teaching the skeleton|Oiling|Warming/.test(t));
  const bare = (samples || []).filter(t => t === "Loading...");
  result("162", bare.length === 0, "samples=" + (samples || []).length + " funnyCaught=" + funny.length + " bareLoading=" + bare.length + " first=" + JSON.stringify((samples || [])[0] || ""));
  await p1.close();

  // ================= P2: 132 + 153 =================
  const p2 = await launch("batchb-p2");
  await signIn(p2, "rig-p2@test.local", PW);
  await dismissNotice(p2); await dismissCharChoice(p2);
  // 132: Rigella's Leave confirm must NOT be the full-exit wording
  // (probe-setup gave P2 a pending character at the same table).
  await goTab(p2, "characters"); await sleep(2000);
  await p2.evalSafe(`(() => { const card = Array.from(document.querySelectorAll(".card.sheet")).find(c => (c.textContent || "").includes("Rigella")); const head = card && card.querySelector("[data-card-toggle]"); if (head) head.click(); return true; })()`);
  await sleep(900);
  await p2.evalSafe(`(() => { const b = document.querySelector('[data-leave-table]'); if (b) b.click(); return true; })()`);
  await sleep(1000);
  const dlg132 = await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); return d ? (d.textContent || "").replace(/\\s+/g, " ").slice(0, 260) : ""; })()`);
  await p2.evalSafe(`(() => { const d = document.querySelector("#app-dialog-modal:not(.hidden)"); if (!d) return false; const b = Array.from(d.querySelectorAll("button")).find(x => /cancel/i.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
  result("132", !!dlg132 && !/last character/i.test(dlg132) && /vault/i.test(dlg132), "confirm=" + dlg132);
  // 153: Settings -> Account change password (there and back)
  await goTab(p2, "settings"); await sleep(1500);
  await p2.evalSafe(`(() => { const b = document.querySelector('[data-settings-tab="account"]'); if (b) b.click(); return !!b; })()`);
  await sleep(900);
  await p2.setValue("#settings-new-password", "RigNew-2026!");
  await p2.setValue("#settings-new-password-confirm", "Mismatch-2026!");
  await p2.evalSafe(`(() => { const b = document.querySelector("#settings-password-btn"); if (b) b.click(); return true; })()`);
  await sleep(700);
  const noteMismatch = await p2.evalSafe(`(() => (document.querySelector("#settings-password-note") || {}).textContent || "")()`);
  await p2.setValue("#settings-new-password-confirm", "RigNew-2026!");
  await p2.evalSafe(`(() => { const b = document.querySelector("#settings-password-btn"); if (b) b.click(); return true; })()`);
  await sleep(2500);
  const noteChanged = await p2.evalSafe(`(() => (document.querySelector("#settings-password-note") || {}).textContent || "")()`);
  await p2.setValue("#settings-new-password", PW);
  await p2.setValue("#settings-new-password-confirm", PW);
  await p2.evalSafe(`(() => { const b = document.querySelector("#settings-password-btn"); if (b) b.click(); return true; })()`);
  await sleep(2500);
  const noteBack = await p2.evalSafe(`(() => (document.querySelector("#settings-password-note") || {}).textContent || "")()`);
  result("153", /do not match/.test(String(noteMismatch)) && /Password changed/.test(String(noteChanged)) && /signed out/.test(String(noteChanged)) && /Password changed/.test(String(noteBack)),
    "mismatch=" + noteMismatch + " | changed=" + noteChanged + " | back=" + noteBack);
  await p2.close();
  // Prove the restored password signs in fresh.
  const p2b = await launch("batchb-p2b");
  await signIn(p2b, "rig-p2@test.local", PW);
  const backIn = await p2b.evalSafe(`(() => { const app = document.querySelector("#app"); return !!app && !app.classList.contains("hidden"); })()`);
  result("153-signin", backIn === true, "fresh sign-in with restored password, appUp=" + backIn);
  await p2b.close();

  // ================= Fresh session: 155 =================
  const fr = await launch("batchb-fresh");
  await fr.goto("/index.html"); await sleep(3000);
  await fr.evalSafe(`(() => { const t = document.querySelector("#auth-toggle-mode"); if (t) t.click(); return true; })()`);
  await sleep(800);
  const stamp = Date.now();
  await fr.setValue("#auth-email", "rig-new-" + stamp + "@test.local");
  await fr.setValue("#auth-gamertag", "RigNew" + String(stamp).slice(-5));
  await fr.setValue("#auth-password", "RigSignup-2026!");
  await fr.evalSafe(`(() => { const b = document.querySelector("#auth-signin-btn"); if (b) b.click(); return true; })()`);
  await sleep(4000);
  const su = await fr.evalSafe(`(() => { const p = document.querySelector("#auth-success"); const app = document.querySelector("#app"); return { panel: !!p && !p.classList.contains("hidden"), text: p ? (p.textContent || "").replace(/\\s+/g, " ").slice(0, 200) : "", appUp: !!app && !app.classList.contains("hidden"), err: (document.querySelector("#auth-error") || {}).textContent || "" }; })()`);
  let noteVoice = "";
  if (su && su.panel) {
    await fr.evalSafe(`(() => { const b = document.querySelector("#auth-success-btn"); if (b) b.click(); return true; })()`);
    await sleep(800);
    await fr.evalSafe(`(() => { const b = document.querySelector("#auth-signin-btn"); if (b) b.click(); return true; })()`);
    await sleep(3000);
    noteVoice = await fr.evalSafe(`(() => { const n = document.querySelector("#auth-note"); const e = document.querySelector("#auth-error"); return "note[" + (n && !n.classList.contains("hidden") ? n.textContent : "") + "] err[" + (e && !e.classList.contains("hidden") ? e.textContent : "") + "]"; })()`);
  }
  result("155", !!(su && su.panel && /confirmation link/.test(su.text) && /rig-new-/.test(su.text)),
    JSON.stringify(su) + " signinAfter=" + noteVoice);
  await fr.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
