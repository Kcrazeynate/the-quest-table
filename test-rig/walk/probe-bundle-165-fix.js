#!/usr/bin/env node
// Bundle fix-pass probe — item 165 checker break scenarios (clone only).
// Scenario A (the checker's stale-clock repro): a DM stop whose
// shared track clock is 700s older than the stop. A player's local
// Play past it must NOT move started_at, and a fresh device must
// still judge the stop in force afterwards; a fresh player's Play
// must stay a local listen and must NOT clear the stop.
// Scenario B (track advance during a local listen): a fresh stop
// with a current clock; the player plays locally past it, then
// advances to another track (tap-to-play — the same
// musicPlayTrack -> musicWriteTrackState funnel the natural
// advance uses). The write must land (track changes) without
// moving started_at or weakening the stop, and a fresh device
// must still judge the stop in force.
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const { execSync } = require("child_process");
const fs = require("fs");
const PW = "TestRig-2026!";
const MGMT = "python3 " + process.env.HOME + "/workspace/custom-connectors/custom.supabase-clone/bin/mgmt.py query ";
const CAMP = "71570000-0000-4000-8000-000000000103";
let qn = 0;
function sql(q) {
  const f = "/tmp/bundle165fix-" + (qn++) + ".sql";
  fs.writeFileSync(f, q);
  let out = "";
  try { out = execSync(MGMT + f, { encoding: "utf8" }); }
  catch (e) { out = e.stdout || ""; } // the mgmt helper exits 1 even on success
  return JSON.parse(out);
}
async function dismissAll(s) {
  await s.evalSafe(`(() => { const b = document.querySelector(".qt-update-close"); if (b) b.click(); return true; })()`);
  for (let i = 0; i < 8; i++) {
    const hit = await s.evalSafe(`(() => { const box = document.querySelector("#party-char-choice-modal"); if (!box || box.classList.contains("hidden")) return false; const b = Array.from(box.querySelectorAll("button")).find(x => (x.textContent || "").trim() === "Not yet"); if (b) { b.click(); return true; } return false; })()`);
    if (hit !== true) break;
    await sleep(600);
  }
}
async function waitSoft(fn, timeout, step) {
  const t0 = Date.now();
  let v = false;
  while (Date.now() - t0 < timeout) { v = await fn(); if (v === true) return true; await sleep(step || 800); }
  return v;
}
async function goToTable(s, tableName) {
  await s.evalSafe(`(() => { const b = document.querySelector("#profile-avatar-btn"); if (b) b.click(); return true; })()`);
  await sleep(1200);
  await s.evalSafe(`(() => { const b = document.querySelector('[data-profile-tab="campaigns"]'); if (b) b.click(); return !!b; })()`);
  const ready = await waitSoft(async () => (await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    return cards.some(c => (c.textContent || "").includes(${JSON.stringify(tableName)}));
  })()`)) === true, 30000, 800);
  if (ready !== true) return false;
  await s.evalSafe(`(() => {
    const cards = Array.from(document.querySelectorAll("#profile-campaigns-list .profile-campaign-card"));
    const c = cards.find(x => (x.textContent || "").includes(${JSON.stringify(tableName)}));
    if (c) { c.scrollIntoView({ block: "center" }); c.click(); }
    return !!c;
  })()`);
  await sleep(4500);
  await dismissAll(s);
  return true;
}
const playLabel = (s) => s.evalSafe(`(() => { const el = document.querySelector("#tab-music [data-music-play-label]"); return el ? el.textContent.trim() : null; })()`);
const statusText = (s) => s.evalSafe(`(() => { const el = document.querySelector("#tab-music [data-music-status]"); return el ? el.textContent.trim() : null; })()`);
async function clickToggle(s) { await s.evalSafe(`(() => { const b = document.querySelector("#tab-music [data-music-toggle]"); if (b) b.click(); return true; })()`); }
// The app addresses its music row by a hashed per-campaign id; the
// seed's row 715700102 is an orphan. Assert on the app's row.
const rowState = () => sql("select playing, stopped_at is not null as has_stop, track, mood, (started_at < stopped_at) as start_before_stop from public.music_state where campaign_id = '" + CAMP + "' and id <> 715700102 order by id limit 1;")[0];
const stoppedStatus = async (s) => /Stopped for the table/.test(String(await statusText(s)));

(async () => {
  const out = [];
  // ---------- Scenario A: stale-clock stop ----------
  sql("update public.music_state set playing = false, stopped_at = now(), started_at = now() - interval '700 seconds' where campaign_id = '" + CAMP + "' and id <> 715700102;");
  const dm = await launch("bundle-165fix-dm");
  const p1 = await launch("bundle-165fix-p1");
  await signIn(dm, "rig-dm@test.local", PW); await dismissAll(dm);
  await signIn(p1, "rig-p1@test.local", PW); await dismissAll(p1);
  await goToTable(dm, "Main Table"); await goToTable(p1, "Main Table");
  await openTab(dm, "music"); await openTab(p1, "music");
  await sleep(2500);
  // A1. A fresh DM session judges the stale-clock stop in force.
  out.push(["A-dm-judges-stop", await stoppedStatus(dm), await statusText(dm)]);
  // A2. Player Play: a local listen past the stop (the stale
  // clock makes the old code restart the shared track and write
  // started_at = now).
  await clickToggle(p1);
  const aPlaying = await waitSoft(async () => (await playLabel(p1)) === "Pause", 40000, 1000);
  out.push(["A-player-local-play", aPlaying === true, await playLabel(p1)]);
  await sleep(5000); // let the track-state write land
  const ra = rowState();
  out.push(["A-row-clock-unmoved", !!(ra && ra.start_before_stop === true && ra.has_stop === true && ra.playing === false), JSON.stringify(ra)]);
  // A3. A fresh player device still judges the stop in force.
  const p2 = await launch("bundle-165fix-p2");
  await signIn(p2, "rig-p2@test.local", PW); await dismissAll(p2);
  await goToTable(p2, "Main Table");
  await openTab(p2, "music");
  await sleep(2500);
  out.push(["A-fresh-judges-stop", await stoppedStatus(p2), await statusText(p2)]);
  // A4. The fresh player's Play is a local listen only: it must
  // not clear the stop for anyone (the old code's second act).
  await clickToggle(p2);
  const a2Playing = await waitSoft(async () => (await playLabel(p2)) === "Pause", 40000, 1000);
  out.push(["A-fresh-local-play", a2Playing === true, await playLabel(p2)]);
  await sleep(5000);
  const ra2 = rowState();
  out.push(["A-stop-survives-fresh-play", !!(ra2 && ra2.has_stop === true && ra2.playing === false), JSON.stringify(ra2)]);
  // A5. Capstone: a fresh DM session still sees the stop standing.
  const dm2 = await launch("bundle-165fix-dm2");
  await signIn(dm2, "rig-dm@test.local", PW); await dismissAll(dm2);
  await goToTable(dm2, "Main Table");
  await openTab(dm2, "music");
  await sleep(2500);
  out.push(["A-dm2-judges-stop", await stoppedStatus(dm2), await statusText(dm2)]);
  await p2.close(); await dm2.close();

  // ---------- Scenario B: advance during a local listen ----------
  // A fresh stop with a current clock. (P1 may be halted by the
  // newer stop first — expected; its Play below is the local
  // listen.)
  sql("update public.music_state set playing = false, stopped_at = now(), started_at = now() - interval '5 seconds' where campaign_id = '" + CAMP + "' and id <> 715700102;");
  await sleep(16000); // let p1's resync judge the new stop
  await clickToggle(p1);
  const bPlaying = await waitSoft(async () => (await playLabel(p1)) === "Pause", 40000, 1000);
  out.push(["B-player-local-play", bPlaying === true, await playLabel(p1)]);
  await sleep(3000);
  const rb0 = rowState();
  // The track list renders via the tab loader (switchTab); the
  // rig's openTab short-circuits when the panel lacks a hidden
  // class, so click the tab button for real to render the list.
  await p1.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="music"]'); if (b) b.click(); return true; })()`);
  const listReady = await waitSoft(async () => (await p1.evalSafe(`(() => document.querySelectorAll("#tab-music [data-music-track-play]").length)()`)) > 1, 20000, 800);
  out.push(["B-track-list-rendered", listReady === true, ""]);
  // Advance: tap a different track in the list (same write
  // funnel as the natural advance).
  const tapped = await p1.evalSafe(`(() => {
    const cur = ${JSON.stringify(rb0 ? rb0.track : "")};
    const btns = Array.from(document.querySelectorAll("#tab-music [data-music-track-play]"));
    const b = btns.find(x => x.dataset.musicTrackPlay && x.dataset.musicTrackPlay !== cur);
    if (!b) return null;
    b.scrollIntoView({ block: "center" }); b.click();
    return b.dataset.musicTrackPlay;
  })()`);
  out.push(["B-advance-tapped", !!tapped, String(tapped)]);
  await sleep(6000); // let the advance's track-state write land
  const rb1 = rowState();
  out.push(["B-write-landed", !!(rb1 && tapped && rb1.track === tapped), JSON.stringify(rb1)]);
  out.push(["B-clock-unmoved-stop-stands", !!(rb1 && rb1.start_before_stop === true && rb1.has_stop === true && rb1.playing === false), JSON.stringify(rb1)]);
  await sleep(14000); // a resync cycle: the local listen survives
  out.push(["B-local-listen-survives", (await playLabel(p1)) === "Pause", await playLabel(p1)]);
  // A fresh device still judges the stop in force.
  const p2b = await launch("bundle-165fix-p2b");
  await signIn(p2b, "rig-p2@test.local", PW); await dismissAll(p2b);
  await goToTable(p2b, "Main Table");
  await openTab(p2b, "music");
  await sleep(2500);
  out.push(["B-fresh-judges-stop", await stoppedStatus(p2b), await statusText(p2b)]);
  await p2b.close();

  let fail = 0;
  for (const [name, ok, extra] of out) { console.log("RESULT 165FIX " + name + " " + (ok ? "PASS" : "FAIL") + (extra !== undefined ? " " + extra : "")); if (!ok) fail++; }
  console.log("RESULT 165FIX TOTAL " + (fail ? "FAIL (" + fail + ")" : "PASS"));
  await dm.close(); await p1.close();
  process.exit(fail ? 1 : 0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
