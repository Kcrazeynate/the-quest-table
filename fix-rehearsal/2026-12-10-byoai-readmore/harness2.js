// Extract-verbatim harness: loads the real index.html (scripts stripped),
// injects the exact Read more wiring block from the shipped app.js, and
// exercises the toggle + screenshots in both themes at phone + desktop.
const fs = require("fs");
const path = require("path");
const { chromium } = require("/tmp/tabfix/node_modules/playwright-core");
const EXE = "/home/hatch/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell";
const HUB = path.join(__dirname, "..", "..");
const appjs = fs.readFileSync(path.join(HUB, "app.js"), "utf8");
const m = appjs.match(/var aiMoreBtn[\s\S]*?\n    \}\);\n/);
if (!m) { console.error("WIRING BLOCK NOT FOUND"); process.exit(1); }
const wiring = m[0];
console.log("--- extracted wiring (verbatim from app.js) ---\n" + wiring + "---");
let html = fs.readFileSync(path.join(HUB, "index.html"), "utf8");
html = html.replace(/<script[\s\S]*?<\/script>/g, "");
(async () => {
  const browser = await chromium.launch({ executablePath: EXE });
  const out = [];
  for (const cfg of [
    { name: "phone-dark", w: 390, h: 844, light: false },
    { name: "phone-light", w: 390, h: 844, light: true },
    { name: "desktop-dark", w: 1280, h: 900, light: false },
    { name: "desktop-light", w: 1280, h: 900, light: true },
  ]) {
    const p = await browser.newPage({ viewport: { width: cfg.w, height: cfg.h } });
    await p.goto("http://127.0.0.1:8931/index.html", { waitUntil: "domcontentloaded" });
    await p.setContent(html, { waitUntil: "load" });
    const res = await p.evaluate(({ wiring, light }) => {
      const $ = (id) => document.getElementById(id);
      document.body.classList.add("store");
      if (light) document.body.classList.add("light");
      $("home").classList.remove("hidden");
      eval(wiring);
      const btn = $("home-ai-readmore-btn"), box = $("home-ai-readmore");
      const snap = () => ({ text: btn.textContent.trim(), aria: btn.getAttribute("aria-expanded"), hidden: box.classList.contains("hidden") });
      const closed = snap();
      btn.click(); const open = snap();
      const card = btn.closest(".home-do-card");
      card.scrollIntoView({ block: "center" });
      const cs = getComputedStyle(btn);
      const openInfo = { ...open, btnColor: cs.color, boxParas: box.querySelectorAll("p").length,
        lastPara: box.querySelector("p:last-child").textContent.trim().slice(0, 80) };
      btn.click(); const closedAgain = snap();
      return { closed, openInfo, closedAgain };
    }, { wiring, light: cfg.light });
    await p.waitForTimeout(200);
    // screenshots: open state
    await p.evaluate(() => {
      const btn = document.getElementById("home-ai-readmore-btn");
      if (document.getElementById("home-ai-readmore").classList.contains("hidden")) btn.click();
      btn.closest(".home-do-card").scrollIntoView({ block: "center" });
    });
    await p.waitForTimeout(150);
    const cardEl = await p.evaluateHandle(() => document.getElementById("home-ai-readmore-btn").closest(".home-do-card"));
    await cardEl.asElement().screenshot({ path: path.join(__dirname, `shot2-${cfg.name}-open.png`) });
    out.push({ cfg: cfg.name, ...res });
    await p.close();
  }
  console.log(JSON.stringify(out, null, 1));
  await browser.close();
})().catch(e => { console.error("HARNESS FAIL", e); process.exit(1); });
