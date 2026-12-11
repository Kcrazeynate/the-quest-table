// Layout check for the v427 grouped inventory: real styles.css +
// the harness-generated grouped HTML for Milo's real inventory,
// measured in headless Chromium at 390px and 1280px, dark + light.
"use strict";
const fs = require("fs");
const path = require("path");
const { chromium } = require("/tmp/tabfix/node_modules/playwright-core");

const HUB = path.join(__dirname, "..", "..");
const fixture = fs.readFileSync(path.join(__dirname, "fixture-sheet.html"), "utf8");

function pageHtml(light) {
  const html = `<!DOCTYPE html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="stylesheet" href="../../styles.css"></head>
<body class="${light ? "light" : ""}"><div id="app"><div class="card sheet"><div class="npc-details">
<p><strong>Inventory</strong></p>${fixture}
</div></div></div></body></html>`;
  const file = path.join(__dirname, light ? "layout-light.html" : "layout-dark.html");
  fs.writeFileSync(file, html);
  return "file://" + file;
}

let pass = 0, fail = 0;
function ok(cond, label) {
  if (cond) { pass++; console.log("  PASS " + label); }
  else { fail++; console.log("  FAIL " + label); }
}

(async () => {
  const browser = await chromium.launch({
    executablePath: "/home/hatch/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell",
  });
  for (const light of [false, true]) {
    for (const width of [390, 1280]) {
      const page = await browser.newPage({ viewport: { width, height: 900 } });
      await page.goto(pageHtml(light), { waitUntil: "load" });
      const m = await page.evaluate(() => {
        const groups = document.querySelector(".inv-groups");
        const cols = getComputedStyle(groups).gridTemplateColumns.split(" ").filter(Boolean).length;
        const pageOverflow = document.documentElement.scrollWidth - window.innerWidth;
        let clipped = [];
        document.querySelectorAll(".inv-groups li > span:last-child").forEach((s) => {
          if (s.scrollWidth > s.clientWidth + 1) clipped.push(s.textContent + " sw" + s.scrollWidth + " cw" + s.clientWidth);
        });
        const sections = [...document.querySelectorAll(".inv-section")].map((sec) => ({
          key: sec.dataset.invSection,
          w: Math.round(sec.getBoundingClientRect().width),
          headH: Math.round(sec.querySelector(".inv-sec-head").getBoundingClientRect().height),
          count: sec.querySelector(".inv-sec-count").textContent,
        }));
        const groupsW = Math.round(groups.getBoundingClientRect().width);
        return { cols, pageOverflow, clipped, sections, groupsW };
      });
      const tag = `${light ? "light" : "dark"} @${width}px`;
      console.log("== " + tag + " ==");
      if (width === 390) ok(m.cols === 1, `one column (got ${m.cols})`);
      else ok(m.cols === 2, `two columns (got ${m.cols})`);
      ok(m.pageOverflow <= 1, `no horizontal page overflow (${m.pageOverflow}px)`);
      ok(m.clipped.length === 0, "no item name clipped" + (m.clipped.length ? ": " + m.clipped.join("; ") : ""));
      ok(m.sections.length === 4, `4 sections render (${m.sections.length})`);
      ok(m.sections.every((s) => s.headH > 0), "all section headers visible");
      if (width === 1280) {
        const narrow = m.sections.filter((s) => s.w < m.groupsW * 0.75);
        ok(narrow.length === m.sections.length, "all sections sit in half-width columns at desktop (none spans on Milo's lines)");
      } else {
        ok(m.sections.every((s) => Math.abs(s.w - m.groupsW) <= 2), "sections full width on phone");
      }

      // collapse behaviour in the real CSS: add the class the toggle adds
      await page.evaluate(() => {
        document.querySelector('.inv-section[data-inv-section="notes"]').classList.add("inv-collapsed");
      });
      await page.waitForTimeout(400); // let the 0.25s ease finish
      const c = await page.evaluate(() => {
        const sec = document.querySelector('.inv-section[data-inv-section="notes"]');
        const body = sec.querySelector(".inv-sec-body");
        const head = sec.querySelector(".inv-sec-head");
        return {
          bodyH: Math.round(body.getBoundingClientRect().height),
          headVisible: head.getBoundingClientRect().height > 0,
          countText: sec.querySelector(".inv-sec-count").textContent,
          itemsInDom: sec.querySelectorAll("li").length,
        };
      });
      ok(c.bodyH <= 1, `collapsed notes body height ~0 (got ${c.bodyH})`);
      ok(c.headVisible && c.countText === "2", "collapsed header stays visible with its count");
      ok(c.itemsInDom === 2, "collapsed items remain in the DOM");

      // wide section spans at desktop only
      if (width === 1280) {
        const w = await page.evaluate(() => {
          const sec = document.querySelector('.inv-section[data-inv-section="gear"]');
          const li = document.createElement("li");
          li.innerHTML = "<span>Ceremonial greatsword of the seventh dawn, inscribed at length</span>";
          sec.querySelector("ul").appendChild(li);
          sec.classList.add("inv-sec-wide");
          const groups = document.querySelector(".inv-groups");
          return { secW: Math.round(sec.getBoundingClientRect().width), groupsW: Math.round(groups.getBoundingClientRect().width) };
        });
        ok(Math.abs(w.secW - w.groupsW) <= 2, `wide section spans both columns (${w.secW}/${w.groupsW})`);
      }
      await page.close();
    }
  }
  await browser.close();
  console.log(`\n${pass} passed, ${fail} failed`);
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(2); });
