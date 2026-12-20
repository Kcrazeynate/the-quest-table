#!/usr/bin/env node
// Item 168 measurement: music pop-out, Music mode row vs Music credits row.
const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
const PW = "TestRig-2026!";
(async () => {
  const dm = await launch("m168");
  await signIn(dm, "rig-dm@test.local", PW);
  await dm.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`);
  // Open the music panel (nav music button).
  await dm.evalSafe(`(() => { const b = document.querySelector("[data-open-music], .music-open-btn, #music-open-btn") || Array.from(document.querySelectorAll("button")).find(x => /music/i.test(x.getAttribute("aria-label") || "") || /music/i.test(x.textContent || "")); if (b) b.click(); return !!b; })()`);
  await sleep(1800);
  const m = await dm.evalSafe(`(() => {
    const panel = document.querySelector("#music-panel");
    if (!panel) return { panel: false };
    const row = panel.querySelector(".music-mode-row");
    const sel = panel.querySelector("#music-mode-select");
    const hint = Array.from(panel.querySelectorAll("p.hint")).find(p => (p.textContent || "").includes("Music credits"));
    const creditsBtn = panel.querySelector("[data-music-credits]");
    function rect(el) { if (!el) return null; const r = el.getBoundingClientRect(); return { top: Math.round(r.top * 10) / 10, bottom: Math.round(r.bottom * 10) / 10, height: Math.round(r.height * 10) / 10 }; }
    const cs = sel ? getComputedStyle(sel) : null;
    const ch = hint ? getComputedStyle(hint) : null;
    return {
      panelVisible: !panel.classList.contains("hidden"),
      rowHidden: row ? row.classList.contains("hidden") : null,
      sel: rect(sel), hint: rect(hint), creditsBtn: rect(creditsBtn),
      gapSelToHint: (sel && hint) ? Math.round((hint.getBoundingClientRect().top - sel.getBoundingClientRect().bottom) * 10) / 10 : null,
      gapSelToBtn: (sel && creditsBtn) ? Math.round((creditsBtn.getBoundingClientRect().top - sel.getBoundingClientRect().bottom) * 10) / 10 : null,
      selPadding: cs ? cs.paddingTop + "/" + cs.paddingBottom : null,
      selMargin: cs ? cs.marginTop + "/" + cs.marginBottom : null,
      hintMargin: ch ? ch.marginTop + "/" + ch.marginBottom : null,
      selFontSize: cs ? cs.fontSize : null, selLineHeight: cs ? cs.lineHeight : null,
    };
  })()`);
  console.log(JSON.stringify(m, null, 1));
  await dm.shot("m168-music-panel");
  await dm.close();
  process.exit(0);
})();
