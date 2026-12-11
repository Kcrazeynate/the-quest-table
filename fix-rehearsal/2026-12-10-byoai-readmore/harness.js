const path = require("path");
const { chromium } = require("/tmp/tabfix/node_modules/playwright-core");
const EXE = "/home/hatch/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell";
const URL = "http://127.0.0.1:8931/index.html";
(async () => {
  const browser = await chromium.launch({ executablePath: EXE });
  const results = [];
  for (const cfg of [
    { name: "phone-dark", w: 390, h: 844, light: false },
    { name: "phone-light", w: 390, h: 844, light: true },
    { name: "desktop-dark", w: 1280, h: 900, light: false },
    { name: "desktop-light", w: 1280, h: 900, light: true },
  ]) {
    const p = await browser.newPage({ viewport: { width: cfg.w, height: cfg.h } });
    await p.goto(URL, { waitUntil: "load" });
    await p.waitForTimeout(2500);
    const state = await p.evaluate((light) => {
      const home = document.getElementById("home");
      // Force the signed-out store window state for the shot if the
      // app's own init did not get there (offline Supabase etc.).
      document.body.classList.add("store");
      if (light) document.body.classList.add("light"); else document.body.classList.remove("light");
      home.classList.remove("hidden");
      const btn = document.getElementById("home-ai-readmore-btn");
      const box = document.getElementById("home-ai-readmore");
      const card = btn ? btn.closest(".home-do-card") : null;
      const before = {
        homeVisible: !home.classList.contains("hidden"),
        btnText: btn ? btn.textContent.trim() : null,
        aria: btn ? btn.getAttribute("aria-expanded") : null,
        boxHidden: box ? box.classList.contains("hidden") : null,
        btnColor: btn ? getComputedStyle(btn).color : null,
        subtitle: document.querySelector(".home-hero .subtitle").textContent.trim(),
      };
      if (btn) btn.click();
      const afterOpen = {
        btnText: btn.textContent.trim(),
        aria: btn.getAttribute("aria-expanded"),
        boxHidden: box.classList.contains("hidden"),
        boxTextStart: box.textContent.trim().slice(0, 60),
        boxParas: box.querySelectorAll("p").length,
      };
      if (card) card.scrollIntoView({ block: "center" });
      return { before, afterOpen };
    }, cfg.light);
    await p.waitForTimeout(250);
    const card = await p.$("#home-ai-readmore-btn");
    const cardEl = await p.evaluateHandle(() => document.getElementById("home-ai-readmore-btn").closest(".home-do-card"));
    await cardEl.asElement().screenshot({ path: path.join(__dirname, `shot-${cfg.name}-open.png`) });
    // collapse again and screenshot
    await p.evaluate(() => document.getElementById("home-ai-readmore-btn").click());
    await p.waitForTimeout(150);
    const afterClose = await p.evaluate(() => {
      const btn = document.getElementById("home-ai-readmore-btn");
      const box = document.getElementById("home-ai-readmore");
      return { btnText: btn.textContent.trim(), aria: btn.getAttribute("aria-expanded"), boxHidden: box.classList.contains("hidden") };
    });
    await cardEl.asElement().screenshot({ path: path.join(__dirname, `shot-${cfg.name}-closed.png`) });
    results.push({ cfg: cfg.name, ...state, afterClose });
    await p.close();
  }
  console.log(JSON.stringify(results, null, 1));
  await browser.close();
})().catch(e => { console.error("HARNESS FAIL", e); process.exit(1); });
