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
  const s = await launch("probe3");
  await signIn(s, "rig-dm@test.local", "TestRig-2026!");
  await dismissCharChoice(s);
  await openTab(s, "campaigns");
  await sleep(5000);
  // Tap the Main list card (the one carrying "Current campaign").
  const tapped = await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#tab-campaigns .card"));
    const card = cards.find(c => (c.textContent || "").includes("TEST RIG — Main Campaign") && (c.textContent || "").includes("Current campaign"));
    if (!card) return false;
    card.scrollIntoView({ block: "center" }); card.click(); return true;
  })()`);
  console.log("card tapped:", tapped);
  await sleep(6000);
  const info = await s.evalSafe(`(() => {
    const pl = document.querySelector("#pending-list");
    return {
      dmViewHidden: (document.querySelector("#home-dm-view") || {}).classList ? document.querySelector("#home-dm-view").classList.contains("hidden") : null,
      campViewHidden: document.querySelector("#home-campaign-view") ? document.querySelector("#home-campaign-view").classList.contains("hidden") : null,
      pendingHTML: pl ? pl.innerHTML.slice(0, 240) : null,
      partyRows: document.querySelectorAll("#home-party > *").length,
      approveBtns: document.querySelectorAll("[data-pending-approve]").length,
      homeName: (document.querySelector("#home-campaign-name") || {}).textContent || "",
      dmName: (document.querySelector("#dm-campaign-name") || {}).textContent || ""
    };
  })()`);
  console.log(JSON.stringify(info, null, 1));
  process.exit(0);
})().catch(e => { console.error(e); process.exit(1); });
