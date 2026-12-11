const path = require("path");
const { chromium } = require("/tmp/tabfix/node_modules/playwright-core");
(async () => {
  const browser = await chromium.launch({ executablePath: "/home/hatch/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell" });
  for (const [name, w] of [["shot-390", 390], ["shot-1280", 1280]]) {
    const page = await browser.newPage({ viewport: { width: w, height: 1100 } });
    await page.goto("file://" + path.join(__dirname, "layout-dark.html"), { waitUntil: "load" });
    const el = await page.$(".inv-groups");
    await el.scrollIntoViewIfNeeded();
    await page.waitForTimeout(150);
    await el.screenshot({ path: path.join(__dirname, name + ".png") });
    await page.close();
  }
  await browser.close();
  console.log("done");
})();
