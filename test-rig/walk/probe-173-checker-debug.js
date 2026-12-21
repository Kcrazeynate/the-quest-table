#!/usr/bin/env node
// CHECKER debug for 173: which app.js is served, how many
// #aichat-collection roots exist, which are bound, and what a
// coordinate tap on the label actually does.
const { launch, sleep, waitFor } = require("./drive");
const { signIn } = require("./util");
const AIC = "TEST RIG — AI Campaign";
const waitSoft = (fn, timeout, step) => waitFor(fn, timeout, step).catch(() => false);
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
(async () => {
  const s = await launch("fix173-checker-debug");
  const src = await s.evalSafe(`fetch("app.js", { cache: "no-store" }).then(r => r.text()).then(t => ({ has173: t.includes("Fix-batch 173"), hasOld: t.includes('t.dataset.aiDmFollow'), len: t.length })).catch(e => String(e))`);
  console.log("SERVED-APPJS", JSON.stringify(src));
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const ready = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes("AI Table"));
  })()`)) === true, 45000, 800);
  console.log("CARD-READY", ready);
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes("AI Table"));
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); }
    return !!card;
  })()`);
  await sleep(3500);
  await dismissCharChoice(s);
  console.log("IN-AI", await s.evalSafe(`(document.body.innerText || "").slice(0, 200).includes(${JSON.stringify(AIC)})`));
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(4000);
  const dom = await s.evalSafe(`(() => {
    const all = document.querySelectorAll("#aichat-collection");
    return Array.from(all).map((el, i) => ({
      i, bound: el.dataset.bound475 || null, hidden: el.classList.contains("hidden"),
      buttons: el.querySelectorAll("[data-ai-dm-roll]").length,
      inDock: !!el.closest(".dock, [data-dock], #dock-zone, .docked"),
      parentId: el.parentElement ? (el.parentElement.id || el.parentElement.className) : ""
    }));
  })()`);
  console.log("COLLECTION-ROOTS", JSON.stringify(dom));
  // Spy on clicks at document level (bubble) and on localStorage writes.
  await s.evalSafe(`(() => {
    window.__clicks = [];
    document.addEventListener("click", (e) => {
      const path = [];
      let n = e.target;
      for (let i = 0; i < 6 && n; i++) { path.push(n.tagName + (n.id ? "#" + n.id : "") + (n.getAttribute && n.getAttribute("data-ai-dm-roll") ? "[roll]" : "")); n = n.parentElement; }
      window.__clicks.push(path.join(" < "));
    }, false);
    return true;
  })()`);
  const geom = await s.evalSafe(`(() => {
    const b = document.querySelector("#aichat-collection [data-ai-dm-roll]");
    if (!b) return null;
    b.scrollIntoView({ block: "center" });
    const r = b.getBoundingClientRect();
    const cx = r.left + r.width / 2, cy = r.top + r.height / 2;
    const top = document.elementFromPoint(cx, cy);
    return { cx, cy, topEl: top ? top.tagName : "none" };
  })()`);
  console.log("GEOM", JSON.stringify(geom));
  await s.send("Input.dispatchMouseEvent", { type: "mousePressed", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
  await s.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: geom.cx, y: geom.cy, button: "left", clickCount: 1 });
  await sleep(3000);
  console.log("CLICKS-SEEN", JSON.stringify(await s.evalSafe(`window.__clicks || []`)));
  console.log("MARK", JSON.stringify(await s.evalSafe(`localStorage.getItem("qtPendingRollRequest")`)));
  console.log("TAB", JSON.stringify(await s.evalSafe(`sessionStorage.getItem("hub-current-tab")`)));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
