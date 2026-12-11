const path = require("path");
const { webkit } = require("/tmp/tabfix/node_modules/playwright-core");
(async () => {
  const browser = await webkit.launch({ executablePath: "/home/hatch/.cache/ms-playwright/webkit-2227/pw_run.sh" });
  for (const theme of ["light", "dark"]) {
    const p = await browser.newPage({ viewport: { width: 390, height: 700 } });
    await p.goto("file://" + path.join(__dirname, `fixture-${theme}.html`), { waitUntil: "load" });
    await p.waitForTimeout(200);
    const info = await p.evaluate(() => {
      const t = document.querySelector(".board-tag");
      const cs = getComputedStyle(t);
      return { tagColor: cs.color, tagBg: cs.backgroundColor, tagBorder: cs.borderColor };
    });
    console.log("webkit", theme, JSON.stringify(info));
    await p.close();
  }
  await browser.close();
})().catch(e => { console.error("ERR", e.message); process.exit(1); });
