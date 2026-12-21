#!/usr/bin/env node
// Checker diagnostic: why doesn't the endorse button render on
// the seeded message? Dumps the AI chat DOM state.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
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
  const s = await launch("chk183-endorse-debug-" + Date.now());
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await dismissNotice(s);
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return !!b; })()`);
  await sleep(1500);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  for (let i = 0; i < 60; i++) {
    const ok = await s.evalSafe(`(() => {
      const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
      return cards.some(c => (c.textContent || "").includes("AI Table"));
    })()`);
    if (ok === true) break;
    await sleep(2000);
  }
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const card = cards.find(c => (c.textContent || "").includes("AI Table"));
    if (card) { card.scrollIntoView({ block: "center" }); card.click(); }
    return !!card;
  })()`);
  await sleep(3500);
  await dismissCharChoice(s);
  await s.evalSafe(`(() => { const b = document.querySelector("[data-open-aichat]"); if (b) b.click(); return !!b; })()`);
  await sleep(20000);
  const dump = await s.evalSafe(`(() => {
    const panel = document.querySelector("#aichat-panel") || document.body;
    const txt = (panel.textContent || "").replace(/\\s+/g, " ");
    const msgEls = Array.from(document.querySelectorAll("[data-message-id], .aichat-msg, .ai-chat-msg, .message"));
    return {
      hasTargetText: txt.includes("Checker183 endorse target"),
      endorseBtns: document.querySelectorAll("[data-ai-dm-endorse]").length,
      banner: (() => { const el = document.querySelector("#aichat-collection"); return el ? (el.textContent || "").replace(/\\s+/g, " ").slice(0, 200) : "none"; })(),
      msgEls: msgEls.slice(0, 6).map(e => (e.className || "") + " :: " + (e.textContent || "").replace(/\\s+/g, " ").slice(0, 70)),
      panelSnippet: txt.slice(0, 600)
    };
  })()`);
  console.log(JSON.stringify(dump, null, 1));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
