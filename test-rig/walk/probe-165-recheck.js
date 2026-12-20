#!/usr/bin/env node
// INDEPENDENT RE-CHECK probe — item 165 fix (clone only).
// Written by the re-checker; does not reuse the fixer's probe.
// Scenario A reproduces the ORIGINAL checker break with exact
// timestamp assertions: a DM stop whose shared track clock is
// 700s older than the stop. A player's local Play (which in the
// broken build restarted the shared track and wrote started_at =
// now) must leave started_at EXACTLY unchanged; a fresh player
// must still judge the stop; that fresh player's Play must also
// leave the row untouched; a second fresh DM session must still
// read the stopped status.
// Scenario B: fresh stop, current clock; the player plays locally
// past it and advances tracks (tap-to-play — the musicPlayTrack ->
// musicWriteTrackState funnel the natural advance uses). The
// track write must land while started_at stays EXACTLY unchanged
// and the stop stands; the local listen survives a resync; a
// fresh device still judges the stop.
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const { execSync } = require("child_process");
const fs = require("fs");
const PW = "TestRig-2026!";
const MGMT = "python3 " + process.env.HOME + "/workspace/custom-connectors/custom.supabase-clone/bin/mgmt.py query ";
const CAMP = "71570000-0000-4000-8000-000000000103";
let qn = 0;
function sql(q) {
  const f = "/tmp/recheck165-" + (qn++) + ".sql";
  fs.writeFileSync(f, q);
  let out = "";
  try { out = execSync(MGMT + f, { encoding: "utf8" }); }
  catch (e) { out = e.stdout || ""; } // mgmt helper exits 1 even on success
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
async function freshSession(name, email) {
  const s = await launch(name);
  await signIn(s, email, PW); await dismissAll(s);
  await goToTable(s, "Main Table");
  await openTab(s, "music");
  // Patience under clone load: wait until the music UI shows real
  // content (a status that is not the empty-library placeholder, or
  // rendered track buttons) instead of assuming a fixed settle time.
  await waitSoft(async () => {
    const st = String((await statusText(s)) || "");
    const n = await s.evalSafe(`(() => document.querySelectorAll("#tab-music [data-music-track-play]").length)()`);
    return (st && !st.includes("No tracks yet")) || n > 0;
  }, 120000, 2000);
  return s;
}
const playLabel = (s) => s.evalSafe(`(() => { const el = document.querySelector("#tab-music [data-music-play-label]"); return el ? el.textContent.trim() : null; })()`);
const statusText = (s) => s.evalSafe(`(() => { const el = document.querySelector("#tab-music [data-music-status]"); return el ? el.textContent.trim() : null; })()`);
const stoppedStatus = async (s) => /Stopped for the table/.test(String(await statusText(s)));
async function clickToggle(s) { await s.evalSafe(`(() => { const b = document.querySelector("#tab-music [data-music-toggle]"); if (b) b.click(); return true; })()`); }
const rowState = () => sql("select playing, stopped_at::text as sat, started_at::text as tat, track, mood from public.music_state where campaign_id = '" + CAMP + "' and id <> 715700102 order by id limit 1;")[0];

(async () => {
  const out = [];
  // Setup: make sure the app's music row exists (created on first load).
  const dm0 = await freshSession("recheck165-dm0", "rig-dm@test.local");
  let r0 = rowState();
  for (let i = 0; i < 40 && !r0; i++) { await sleep(3000); r0 = rowState(); }
  out.push(["setup-app-row-exists", !!r0, JSON.stringify(r0)]);
  await dm0.close();
  if (!r0) { console.log("PROBE ERROR no app music row"); process.exit(1); }

  // ---------- Scenario A: the original break, stale clock ----------
  sql("update public.music_state set playing = false, stopped_at = now(), started_at = now() - interval '700 seconds', track = 'opening-americana.mp3', mood = 'opening' where campaign_id = '" + CAMP + "' and id <> 715700102;");
  const S0 = rowState();
  out.push(["A-row-armed", !!(S0 && S0.sat && S0.tat && S0.playing === false), JSON.stringify(S0)]);
  const dmA = await freshSession("recheck165-dmA", "rig-dm@test.local");
  out.push(["A-fresh-dm-judges-stop", await stoppedStatus(dmA), await statusText(dmA)]);
  const p1A = await freshSession("recheck165-p1A", "rig-p1@test.local");
  await clickToggle(p1A);
  const aPlay = await waitSoft(async () => (await playLabel(p1A)) === "Pause", 40000, 1000);
  out.push(["A-player-local-play", aPlay === true, await playLabel(p1A)]);
  await sleep(6000); // let any track-state write land
  const S1 = rowState();
  out.push(["A-clock-exactly-unmoved", !!(S1 && S1.tat === S0.tat), "before=" + (S0 && S0.tat) + " after=" + (S1 && S1.tat)]);
  out.push(["A-stop-fields-intact", !!(S1 && S1.sat === S0.sat && S1.playing === false), JSON.stringify(S1)]);
  const p2A = await freshSession("recheck165-p2A", "rig-p2@test.local");
  out.push(["A-fresh-player-judges-stop", await stoppedStatus(p2A), await statusText(p2A)]);
  await clickToggle(p2A);
  const a2Play = await waitSoft(async () => (await playLabel(p2A)) === "Pause", 40000, 1000);
  out.push(["A-fresh-player-local-play", a2Play === true, await playLabel(p2A)]);
  await sleep(6000);
  const S2 = rowState();
  out.push(["A-stop-survives-fresh-play", !!(S2 && S2.tat === S0.tat && S2.sat === S0.sat && S2.playing === false), JSON.stringify(S2)]);
  const dmA2 = await freshSession("recheck165-dmA2", "rig-dm@test.local");
  out.push(["A-second-fresh-dm-judges-stop", await stoppedStatus(dmA2), await statusText(dmA2)]);
  await p1A.close(); await p2A.close(); await dmA.close(); await dmA2.close();

  // ---------- Scenario B: advance during a local listen ----------
  sql("update public.music_state set playing = false, stopped_at = now(), started_at = now() - interval '5 seconds' where campaign_id = '" + CAMP + "' and id <> 715700102;");
  const T0 = rowState();
  const p1B = await freshSession("recheck165-p1B", "rig-p1@test.local");
  out.push(["B-fresh-player-judges-stop", await stoppedStatus(p1B), await statusText(p1B)]);
  await clickToggle(p1B);
  const bPlay = await waitSoft(async () => (await playLabel(p1B)) === "Pause", 40000, 1000);
  out.push(["B-player-local-play", bPlay === true, await playLabel(p1B)]);
  await sleep(3000);
  await p1B.evalSafe(`(() => { const b = document.querySelector('.tab-btn[data-tab="music"]'); if (b) b.click(); return true; })()`);
  const listReady = await waitSoft(async () => (await p1B.evalSafe(`(() => document.querySelectorAll("#tab-music [data-music-track-play]").length)()`)) > 1, 20000, 800);
  out.push(["B-track-list-rendered", listReady === true, ""]);
  const tapped = await p1B.evalSafe(`(() => {
    const cur = ${JSON.stringify(T0 ? T0.track : "")};
    const btns = Array.from(document.querySelectorAll("#tab-music [data-music-track-play]"));
    const b = btns.find(x => x.dataset.musicTrackPlay && x.dataset.musicTrackPlay !== cur);
    if (!b) return null;
    b.scrollIntoView({ block: "center" }); b.click();
    return b.dataset.musicTrackPlay;
  })()`);
  out.push(["B-advance-tapped", !!tapped, String(tapped)]);
  await sleep(6000);
  const T1 = rowState();
  out.push(["B-track-write-landed", !!(T1 && tapped && T1.track === tapped), JSON.stringify(T1)]);
  out.push(["B-clock-exactly-unmoved", !!(T1 && T1.tat === T0.tat), "before=" + (T0 && T0.tat) + " after=" + (T1 && T1.tat)]);
  out.push(["B-stop-fields-intact", !!(T1 && T1.sat === T0.sat && T1.playing === false), JSON.stringify(T1)]);
  await sleep(14000); // a resync cycle: the local listen must survive
  out.push(["B-local-listen-survives-resync", (await playLabel(p1B)) === "Pause", await playLabel(p1B)]);
  const p2B = await freshSession("recheck165-p2B", "rig-p2@test.local");
  out.push(["B-fresh-device-judges-stop", await stoppedStatus(p2B), await statusText(p2B)]);
  await p1B.close(); await p2B.close();

  let fail = 0;
  for (const [name, ok, extra] of out) { console.log("RESULT RECHECK165 " + name + " " + (ok ? "PASS" : "FAIL") + (extra !== undefined && extra !== "" ? " " + extra : "")); if (!ok) fail++; }
  console.log("RESULT RECHECK165 TOTAL " + (fail ? "FAIL (" + fail + ")" : "PASS"));
  process.exit(fail ? 1 : 0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
