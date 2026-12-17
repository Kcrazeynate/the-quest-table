const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
async function dismissCharChoice(s) {
  let quiet = 0;
  for (let i = 0; i < 24 && quiet < 5; i++) {
    const hit = await s.evalSafe(`(() => {
      const box = document.querySelector("#party-char-choice-modal");
      if (!box || box.classList.contains("hidden")) return false;
      const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet");
      if (b) { b.click(); return true; }
      return false;
    })()`);
    quiet = hit === true ? 0 : quiet + 1;
    await sleep(600);
  }
}
(async () => {
  const s = await launch("probe2");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  await dismissCharChoice(s);
  await openTab(s, "campaigns");
  await sleep(6000);
  const c1 = await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
    return cards.map(c => (c.textContent || "").replace(/\\s+/g, " ").slice(0, 110));
  })()`);
  console.log("CAMPAIGN CARDS:", JSON.stringify(c1, null, 1));
  await openTab(s, "home");
  await sleep(5000);
  const h = await s.evalSafe(`(() => {
    const dmv = document.querySelector("#home-dm-view");
    return {
      dmName: (document.querySelector("#dm-campaign-name") || {}).textContent || "",
      dmViewHidden: dmv ? dmv.classList.contains("hidden") : null,
      dmViewText: dmv ? (dmv.textContent || "").replace(/\\s+/g, " ").slice(0, 300) : null,
      pending: (document.querySelector("#pending-list") || {}).textContent ? (document.querySelector("#pending-list").textContent || "").replace(/\\s+/g, " ").slice(0, 150) : null,
      hpBtns: Array.from(document.querySelectorAll("[data-hp-delta]")).map(b => b.getAttribute("data-player")),
      bodyClass: document.body.className
    };
  })()`);
  console.log("HOME:", JSON.stringify(h, null, 1));
  await openTab(s, "log");
  await sleep(4000);
  const l = await s.evalSafe(`(() => {
    const sel = document.querySelector("#log-location");
    const fx = document.querySelector("#log-effects") || document.querySelector("#log-effect-rows");
    return {
      locOpts: sel ? Array.from(sel.options).map(o => o.textContent) : null,
      effectAdd: !!document.querySelector("#log-effect-add"),
      formVisible: !!document.querySelector("#log-form")
    };
  })()`);
  console.log("LOG:", JSON.stringify(l, null, 1));
  await s.evalSafe(`(() => { const b = document.querySelector("#log-effect-add"); if (b) b.click(); return !!b; })()`);
  await sleep(2500);
  const l2 = await s.evalSafe(`document.querySelectorAll("#log-effect-rows .effect-row").length`);
  console.log("EFFECT ROWS AFTER CLICK:", l2);
  process.exit(0);
})().catch(e => { console.error(e); process.exit(1); });
