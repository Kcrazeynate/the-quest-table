const path = require("path");
const { chromium } = require("/tmp/tabfix/node_modules/playwright-core");
const EXE = "/home/hatch/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell";
(async () => {
  const browser = await chromium.launch({ executablePath: EXE });
  for (const theme of ["dark", "light"]) {
    const p = await browser.newPage({ viewport: { width: 390, height: 844 } });
    await p.goto("file://" + path.join(__dirname, `fixture-${theme}.html`), { waitUntil: "load" });
    await p.waitForTimeout(200);
    const info = await p.evaluate(() => {
      const tile = document.querySelector(".stat-tile");
      const val = document.querySelector(".stat-value");
      const grid = document.querySelector(".stat-grid");
      const cs = getComputedStyle(tile), cv = getComputedStyle(val);
      const tiles = document.querySelectorAll(".stat-tile").length;
      const overflow = grid.scrollWidth > grid.clientWidth;
      const cols = getComputedStyle(grid).gridTemplateColumns.split(" ").length;
      return { tiles, cols, overflow, tileBg: cs.backgroundColor, tileBorder: cs.borderColor, valueColor: cv.color };
    });
    console.log(theme, JSON.stringify(info));
    await p.screenshot({ path: path.join(__dirname, `shot-${theme}.png`) });
    await p.close();
  }
  await browser.close();
})().catch(e => { console.error(e); process.exit(1); });
