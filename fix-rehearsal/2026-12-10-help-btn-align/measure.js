// Measure "?" help-button alignment against the real styles.css.
// Usage: node measure.js <dark|light> <spellClass> <tag>
// Builds a fixture page in this folder (so ../../styles.css resolves),
// loads it at 390px, reports label-centre vs button-centre offsets and
// the spell "?" computed style vs the story "?" computed style, and
// saves a screenshot.
"use strict";
const fs = require("fs");
const path = require("path");
const { chromium } = require("/tmp/tabfix/node_modules/playwright-core");

const theme = process.argv[2] || "dark";
const spellClass = process.argv[3] || "small spell-help";
const tag = process.argv[4] || "base";
const DIR = __dirname;
const tpl = fs.readFileSync(path.join(DIR, "fixture.html"), "utf8");
const html = tpl.replace("THEME", theme === "light" ? "light" : "").split("SPELLHELP").join(spellClass);
const file = path.join(DIR, `page-${tag}-${theme}.html`);
fs.writeFileSync(file, html);

(async () => {
  const browser = await chromium.launch({ executablePath: "/home/hatch/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell" });
  const page = await browser.newPage({ viewport: { width: 390, height: 1000 } });
  await page.goto("file://" + file, { waitUntil: "load" });
  await page.waitForTimeout(200);
  const res = await page.evaluate(() => {
    function centreY(el) { const r = el.getBoundingClientRect(); return r.top + r.height / 2; }
    function textCentreY(el) {
      const node = [...el.childNodes].find(n => n.nodeType === 3 && n.textContent.trim());
      if (!node) return centreY(el);
      const range = document.createRange();
      range.selectNodeContents(node);
      const r = range.getClientRects()[0];
      return r.top + r.height / 2;
    }
    const out = { pairs: [], spell: [], story: null };
    document.querySelectorAll("[data-story-help]").forEach(btn => {
      const wrap = btn.parentElement;
      const lab = wrap.querySelector("label");
      const sel = wrap.querySelector("select");
      const ref = lab ? textCentreY(lab) : (sel ? centreY(sel) : null);
      out.pairs.push({
        key: btn.getAttribute("data-story-help"),
        refKind: lab ? "label" : "select",
        dy: ref === null ? null : +(centreY(btn) - ref).toFixed(2),
        btnH: btn.getBoundingClientRect().height
      });
    });
    const story = document.querySelector(".story-help-btn");
    if (story) {
      const cs = getComputedStyle(story);
      out.story = { w: cs.width, h: cs.height, radius: cs.borderRadius, bg: cs.backgroundColor, color: cs.color, border: cs.borderColor, fontSize: cs.fontSize };
    }
    document.querySelectorAll("[data-spell-desc]").forEach(btn => {
      const cs = getComputedStyle(btn);
      out.spell.push({
        cls: btn.getAttribute("class"),
        w: cs.width, h: cs.height, radius: cs.borderRadius, bg: cs.backgroundColor, color: cs.color, border: cs.borderColor, fontSize: cs.fontSize,
        active: btn.classList.contains("active")
      });
    });
    return out;
  });
  console.log(JSON.stringify({ theme, spellClass, tag, ...res }, null, 1));
  await page.screenshot({ path: path.join(DIR, `shot-${tag}-${theme}.png`), fullPage: true });
  await browser.close();
})();
