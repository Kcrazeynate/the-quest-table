const { launch, sleep } = require("./drive");
const { signIn } = require("./util");
(async () => {
  const s = await launch("group2-debug5");
  try { await signIn(s, "rig-explorer@test.local", "TestRig-2026!"); console.log("signIn returned"); }
  catch (e) { console.log("signIn threw:", e.message); }
  await sleep(12000);
  const st = await s.evalSafe(`(() => {
    const vis = [];
    for (const el of document.body.children) {
      if (!el.classList.contains("hidden") && el.id) vis.push(el.tagName + "#" + el.id);
    }
    const modals = Array.from(document.querySelectorAll(".modal")).filter(m => !m.classList.contains("hidden")).map(m => m.id);
    return { vis, modals, text: (document.body.innerText || "").slice(0, 700) };
  })()`);
  console.log(JSON.stringify(st, null, 1));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR", e && e.message); process.exit(2); });
