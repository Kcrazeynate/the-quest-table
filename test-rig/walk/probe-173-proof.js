#!/usr/bin/env node
// Fix-batch 173 PROOF probe (clone only). Assumes the 173 seed
// (one or two open requests for Rigbot) is applied and the rig
// site carries the staged app.js.
// Flow: sign in as rig-p1, enter the AI campaign, open the AI
// Chat, coordinate-click the FIRST request's Roll button, assert
// every designed sign (mark with THAT request's id, roller and
// modifier set, panel closed, Dice tab active), then roll on the
// Dice tab the way the walk does. DB assertions happen outside
// (mgmt queries) so the fulfilment can be watched over time.
const { launch, sleep, waitFor } = require("./drive");
const { signIn } = require("./util");
const AIC = "TEST RIG — AI Campaign";
const waitSoft = (fn, timeout, step) => waitFor(fn, timeout, step).catch(() => false);
const out = { checks: [] };
const chk = (name, ok, extra) => { out.checks.push({ name, ok: !!ok, extra: extra || "" }); console.log((ok ? "PASS " : "FAIL ") + name + (extra ? " — " + extra : "")); };

async function dismissNotice(s) {
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`);
}
async function dismissCharChoice(s) {
  let quiet = 0;
  for (let i = 0; i < 24 && quiet < 5; i++) {
    const hit = await s.evalSafe(`(() => {
      const box = document.querySelector("#party-char-choice-modal");
      if (!box || box.classList.contains("hidden")) return false;
      const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet");
      if (b) { b.click(); return true; }
      return false;
    })()`);
    quiet = hit === true ? 0 : quiet + 1;
    await sleep(600);
  }
}
async function enterAiCampaign(s) {
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const ready = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes("AI Table"));
  })()`)) === true, 45000, 800);
  if (ready !== true) return false;
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes("AI Table"));
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); }
    return !!card;
  })()`);
  await sleep(3500);
  await dismissCharChoice(s);
  return (await s.evalSafe(`(document.body.innerText || "").slice(0, 200).includes(${JSON.stringify(AIC)})`)) === true;
}

(async () => {
  const s = await launch("fix173-proof");
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s);
  await dismissCharChoice(s);
  chk("entered AI campaign", await enterAiCampaign(s));
  await s.evalSafe(`(() => {
    window.__errs = [];
    window.addEventListener("error", (e) => window.__errs.push("error: " + e.message));
    window.addEventListener("unhandledrejection", (e) => window.__errs.push("rejection: " + (e.reason && (e.reason.message || String(e.reason)))));
    return true;
  })()`);
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(4000);
  const render = await s.evalSafe(`(() => {
    const el = document.querySelector("#aichat-collection");
    return { buttons: Array.from(el.querySelectorAll("[data-ai-dm-roll]")).map(b => b.getAttribute("data-ai-dm-roll")) };
  })()`);
  chk("roll buttons rendered", render && render.buttons.length >= 1, JSON.stringify(render));
  const firstId = render.buttons[0];

  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-roll]");
    if (!b) return null;
    b.scrollIntoView({ block: "center" });
    const r = b.getBoundingClientRect();
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    const top = document.elementFromPoint(cx, cy);
    return { cx, cy, topEl: top ? top.tagName : "none" };
  })()`);
  chk("tap lands on the haptic label (real-tap conditions)", geom && geom.topEl === "LABEL", JSON.stringify(geom));
  await s.send("Input.dispatchMouseEvent", { type: "mousePressed", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
  await s.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
  await sleep(2500);

  const after = await s.evalSafe(`(() => {
    const sel = document.querySelector("#dice-roller");
    const opt = sel && sel.selectedIndex >= 0 ? sel.options[sel.selectedIndex] : null;
    return {
      mark: localStorage.getItem("qtPendingRollRequest"),
      rollerText: opt ? opt.textContent : null,
      mod: (document.querySelector("#dice-mod") || {}).value || null,
      panelHidden: document.querySelector("#aichat-panel").classList.contains("hidden"),
      tab: sessionStorage.getItem("hub-current-tab")
    };
  })()`);
  let mark = null;
  try { mark = JSON.parse(after.mark || "null"); } catch (e) {}
  chk("mark set by the tap", !!mark, JSON.stringify(after));
  chk("mark names the tapped request", mark && mark.id === firstId, mark ? mark.id : "no mark");
  chk("roller set to the named character", after.rollerText === "Rigbot", String(after.rollerText));
  chk("modifier set from the request", after.mod === "1", String(after.mod));
  chk("chat panel closed", after.panelHidden === true);
  chk("dice tab active", after.tab === "dice", String(after.tab));

  // Roll on the Dice tab the way the walk does: pick the d20,
  // then the form's Roll button.
  await sleep(1500);
  await s.evalSafe(`(() => {
    const b = Array.from(document.querySelectorAll("#dice-buttons button")).find(x => (x.textContent || "").trim() === "d20");
    if (b) b.click();
    return !!b;
  })()`);
  await sleep(600);
  await s.evalSafe(`(() => { const f = document.querySelector("#dice-form"); const b = f && f.querySelector(".roll-btn"); if (b) b.click(); return !!b; })()`);
  const rolled = await waitSoft(async () => {
    const t = await s.evalSafe(`(document.querySelector("#dice-result") || {}).textContent || ""`);
    return /\d/.test(String(t)) && String(t).length > 2;
  }, 20000, 700);
  chk("dice roll produced a result", rolled === true);
  await sleep(8000);
  const markAfter = await s.evalSafe(`localStorage.getItem("qtPendingRollRequest")`);
  chk("mark consumed by saveRoll (intake invoked)", markAfter === null, String(markAfter));
  const errs = await s.evalSafe(`window.__errs || []`);
  console.log("PAGE-ERRORS", JSON.stringify(errs));
  const alertText = await s.evalSafe(`(() => { const m = document.querySelector("#app-alert-modal, .app-alert"); return m ? (m.textContent || "").slice(0, 200) : ""; })()`);
  console.log("ALERT", JSON.stringify(alertText));
  console.log("PAGE", JSON.stringify(s.summary()).slice(0, 500));
  await s.close();
  const failed = out.checks.filter(c => !c.ok).length;
  console.log(failed ? `PROOF: ${failed} CHECK(S) FAILED` : "PROOF: ALL IN-PAGE CHECKS PASSED");
  process.exit(failed ? 2 : 0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
