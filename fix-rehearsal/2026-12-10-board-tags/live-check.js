const { chromium } = require("/tmp/tabfix/node_modules/playwright-core");
const EXE = "/home/hatch/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell";
(async () => {
  const browser = await chromium.launch({ executablePath: EXE, args: ["--no-sandbox"] });
  const ctx = await browser.newContext({ viewport: { width: 390, height: 800 } });
  await ctx.addInitScript(() => { try { localStorage.setItem("hub-theme", "light"); } catch (e) {} });
  const p = await ctx.newPage();
  await p.goto("https://kcrazeynate.github.io/the-quest-table/", { waitUntil: "load", timeout: 60000 });
  await p.waitForTimeout(6000);
  const info = await p.evaluate(() => {
    const out = { bodyClass: document.body.className, tags: document.querySelectorAll(".board-tag").length };
    const t = document.querySelector(".board-tag");
    if (t) { const cs = getComputedStyle(t); out.color = cs.color; out.bg = cs.backgroundColor; out.border = cs.borderColor; out.text = t.textContent; out.ancestors = []; let e = t; for (let i = 0; i < 6 && e; i++) { out.ancestors.push(e.tagName + "." + (e.className && e.className.baseVal !== undefined ? "" : e.className)); e = e.parentElement; } }
    return out;
  });
  console.log(JSON.stringify(info, null, 1));
  await browser.close();
})().catch(e => { console.error("ERR", e.message); process.exit(1); });
