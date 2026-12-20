const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
(async () => {
  const s = await launch("domcheck-p1");
  await signIn(s, "rig-p1@test.local", "TestRig-2026!");
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  await sleep(4000);
  await s.evalSafe(`(() => { const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card")); const c = cards.find(x => (x.textContent || "").includes("Main Table")); if (c) { c.scrollIntoView({ block: "center" }); c.click(); } return !!c; })()`);
  await sleep(4500);
  await openTab(s, "music");
  await sleep(2500);
  const info = await s.evalSafe(`(() => {
    const list = document.querySelector("#music-mood-list");
    return {
      tabMusicExists: !!document.querySelector("#tab-music"),
      listExists: !!list,
      listHtmlLen: list ? list.innerHTML.length : -1,
      playBtnsInTab: document.querySelectorAll("#tab-music [data-music-track-play]").length,
      playBtnsAnywhere: document.querySelectorAll("[data-music-track-play]").length,
      firstBtn: (document.querySelector("[data-music-track-play]") || {}).dataset ? document.querySelector("[data-music-track-play]").dataset.musicTrackPlay : null,
      status: (document.querySelector("#tab-music [data-music-status]") || {}).textContent || null
    };
  })()`);
  console.log(JSON.stringify(info, null, 1));
  await s.close();
  process.exit(0);
})().catch(e => { console.log("ERR " + String(e && e.stack || e).slice(0, 300)); process.exit(1); });
