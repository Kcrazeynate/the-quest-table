#!/usr/bin/env node
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
(async () => {
  const s = await launch("group2-debug3");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  await sleep(4000);
  await openTab(s, "board");
  await sleep(3000);
  const d = await s.evalSafe(`(() => {
    const btns = Array.from(document.querySelectorAll('.tab-btn[data-tab="board"]')).map(b => {
      const r = b.getBoundingClientRect();
      return { rect: [r.width, r.height], cls: b.className, parentCls: b.parentElement ? b.parentElement.className : "" };
    });
    const lists = document.querySelectorAll("#messages-list").length;
    const panel = document.getElementById("tab-board");
    let chain = [];
    let el = panel;
    while (el && chain.length < 8) {
      const cs = getComputedStyle(el);
      chain.push(el.tagName + "#" + (el.id||"") + "." + (typeof el.className === "string" ? el.className : "") + " display=" + cs.display + " vis=" + cs.visibility);
      el = el.parentElement;
    }
    return { btns, lists, chain, bodyClass: document.body.className,
             activePanel: (document.querySelector(".tab-panel:not(.hidden)") || {}).id || null,
             visibleTextStart: document.body.innerText.slice(0, 200) };
  })()`);
  console.log(JSON.stringify(d, null, 1));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR", e && e.message); process.exit(2); });
