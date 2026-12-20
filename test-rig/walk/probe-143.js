#!/usr/bin/env node
// Item 143: .story-help-btn computed style (borderless, clear
// background, 40px hit area via ::after) on the Story tab.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const dm = await launch("batch-143");
  await signIn(dm, "rig-dm@test.local", "TestRig-2026!");
  for (let i = 0; i < 8; i++) {
    const hit = await dm.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
  await dm.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="story"]'); if (b) b.click(); return !!b; })()`);
  await sleep(4000);
  const st = await dm.evalSafe(`(() => {
    const b = document.querySelector(".story-help-btn");
    if (!b) return { nobtn: true };
    const cs = getComputedStyle(b);
    const r = b.getBoundingClientRect();
    return { borderStyle: cs.borderStyle, borderWidth: cs.borderWidth, bg: cs.backgroundColor, w: Math.round(r.width), h: Math.round(r.height), text: b.textContent.trim() };
  })()`);
  const ok = !!(st && !st.nobtn && (st.borderStyle === "none" || st.borderWidth === "0px") && (st.bg === "transparent" || st.bg === "rgba(0, 0, 0, 0)"));
  console.log("RESULT 143 " + (ok ? "PASS" : "FAIL") + " " + JSON.stringify(st));
  await dm.shot("batch-143-story");
  await dm.close();
  process.exit(0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
