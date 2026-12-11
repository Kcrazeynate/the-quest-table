const path = require("path");
const { chromium } = require("/tmp/tabfix/node_modules/playwright-core");
const EXE = "/home/hatch/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell";
(async () => {
  const tag = process.argv[2] || "before";
  const browser = await chromium.launch({ executablePath: EXE });
  for (const theme of ["light", "dark"]) {
    const p = await browser.newPage({ viewport: { width: 390, height: 700 } });
    await p.goto("file://" + path.join(__dirname, `fixture-${theme}.html`), { waitUntil: "load" });
    await p.waitForTimeout(200);
    const info = await p.evaluate(() => {
      const t = document.querySelector(".board-tag");
      const card = document.querySelector(".campaign-card");
      const cs = getComputedStyle(t), cc = getComputedStyle(card), cm = getComputedStyle(document.querySelector(".board-meta")), cp = getComputedStyle(document.querySelector(".campaign-card-body p"));
      return { tagColor: cs.color, tagBg: cs.backgroundColor, tagBorder: cs.borderColor, cardBg: cc.backgroundColor, metaColor: cm.color, bodyColor: cp.color };
    });
    console.log(theme, JSON.stringify(info));
    const el = await p.$(".campaign-card");
    await el.screenshot({ path: path.join(__dirname, `shot-${theme}-${tag}.png`) });
    await p.close();
  }
  await browser.close();
})();
