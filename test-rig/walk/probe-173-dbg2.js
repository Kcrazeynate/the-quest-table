const { launch, sleep, waitFor } = require("./drive");
const { signIn } = require("./util");
const waitSoft = (fn, timeout, step) => waitFor(fn, timeout, step).catch(() => false);
async function dismissNotice(s) { await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return !!b; })()`); }
async function dismissCharChoice(s) {
  let quiet = 0;
  for (let i = 0; i < 24 && quiet < 5; i++) {
    const hit = await s.evalSafe(`(() => {
      const box = document.querySelector("#party-char-choice-modal");
      if (!box || box.classList.contains("hidden")) return false;
      const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet");
      if (b) { b.click(); return true; } return false;
    })()`);
    quiet = hit === true ? 0 : quiet + 1;
    await sleep(600);
  }
}
(async () => {
  const s = await launch("fix173-dbg2");
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s); await dismissCharChoice(s);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const ready = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes("AI Table"));
  })()`)) === true, 45000, 800);
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes("AI Table"));
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); } return !!card;
  })()`);
  await sleep(3500); await dismissCharChoice(s);
  const st1 = await s.evalSafe(`(() => ({ input: !!document.querySelector("#aichat-input"), openBtn: !!document.querySelector("[data-open-aichat]"), panel: !!document.querySelector("#aichat-panel") }))()`);
  console.log("BEFORE-DICE", JSON.stringify(st1));
  await s.evalSafe(`(() => { const b = document.querySelector("#dice-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(3000);
  const st2 = await s.evalSafe(`(() => {
    const p = document.querySelector("#aichat-panel");
    return { input: !!document.querySelector("#aichat-input"), panelHidden: p ? p.classList.contains("hidden") : "nopanel",
      panelHtmlHead: p ? p.innerHTML.slice(0, 200) : "", bodyClass: document.body.className };
  })()`);
  console.log("AFTER-DICE+OPEN", JSON.stringify(st2, null, 1));
  await s.close(); process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
