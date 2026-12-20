#!/usr/bin/env node
// Bundle probe — item 165 shared music stop (clone only).
// Two sessions: rig-dm (campaign DM) and rig-p1 (player), Main
// Campaign. The music row is first set (SQL) to the legacy
// shape every existing campaign has: playing=false, no stop
// time, a track already shared — a follower playing along must
// NOT halt for it. Then the DM's Stop must halt the follower,
// the DM's Play must clear the stop, and a player's Play past a
// stop must be a local listen only (exemption; row stays
// stopped).
const { launch, sleep } = require("./drive");
const { signIn, openTab } = require("./util");
const { execSync } = require("child_process");
const fs = require("fs");
const PW = "TestRig-2026!";
const MGMT = "python3 " + process.env.HOME + "/workspace/custom-connectors/custom.supabase-clone/bin/mgmt.py query ";
let qn = 0;
function sql(q) {
  const f = "/tmp/bundle165-" + (qn++) + ".sql";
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
const stopBtn = (s) => s.evalSafe(`(() => { const b = document.querySelector("#tab-music [data-music-stop]"); return b ? { hidden: b.classList.contains("hidden") } : null; })()`);
const stopCount = (s) => s.evalSafe(`(() => document.querySelectorAll("[data-music-stop]").length)()`);
const statusText = (s) => s.evalSafe(`(() => { const el = document.querySelector("#tab-music [data-music-status]"); return el ? el.textContent.trim() : null; })()`);
async function clickToggle(s) { await s.evalSafe(`(() => { const b = document.querySelector("#tab-music [data-music-toggle]"); if (b) b.click(); return true; })()`); }
async function clickStop(s) { await s.evalSafe(`(() => { const b = document.querySelector("#tab-music [data-music-stop]"); if (b) b.click(); return true; })()`); }
// The app addresses its music row by a hashed per-campaign id
// (campaignIntId); the seed's row 715700102 is an orphan the app
// never reads. Assert on the app's row: the campaign's other row.
const rowState = () => sql("select playing, stopped_at is not null as has_stop, track from public.music_state where campaign_id = '71570000-0000-4000-8000-000000000103' and id <> 715700102 order by id limit 1;")[0];

(async () => {
  const out = [];
  // Legacy row shape on the app's row: a track shared, flag
  // false, no stop time — what every existing campaign has.
  sql("update public.music_state set playing = false, stopped_at = null, started_at = now() where campaign_id = '71570000-0000-4000-8000-000000000103' and id <> 715700102;");
  const dm = await launch("bundle-165-dm");
  const p1 = await launch("bundle-165-p1");
  await signIn(dm, "rig-dm@test.local", PW); await dismissAll(dm);
  await signIn(p1, "rig-p1@test.local", PW); await dismissAll(p1);
  await goToTable(dm, "Main Table"); await goToTable(p1, "Main Table");
  await openTab(dm, "music"); await openTab(p1, "music");
  await sleep(2500);
  // 1. Stop exists in both surfaces; DM sees it, player does not.
  out.push(["stop-count-2", (await stopCount(dm)) === 2, await stopCount(dm)]);
  const dmStop = await stopBtn(dm), p1Stop = await stopBtn(p1);
  out.push(["dm-sees-stop", !!(dmStop && !dmStop.hidden), JSON.stringify(dmStop)]);
  out.push(["player-no-stop", !!(p1Stop && p1Stop.hidden), JSON.stringify(p1Stop)]);
  // 2. Player follows the shared track; the legacy row (playing
  // false, no stop time) must never halt them, resyncs included.
  await clickToggle(p1);
  const playing = await waitSoft(async () => (await playLabel(p1)) === "Pause", 40000, 1000);
  out.push(["player-playing", playing === true, await playLabel(p1)]);
  await sleep(18000); // at least one 15s resync tick
  out.push(["legacy-row-no-halt", (await playLabel(p1)) === "Pause", await playLabel(p1)]);
  // 3. DM Stop: row flips; the follower halts; status says so.
  await clickStop(dm);
  await sleep(2500);
  const rs1 = rowState();
  out.push(["row-stopped", rs1 && rs1.playing === false && rs1.has_stop === true, JSON.stringify(rs1)]);
  const halted = await waitSoft(async () => (await playLabel(p1)) === "Play", 30000, 1000);
  out.push(["follower-halted", halted === true, await playLabel(p1)]);
  out.push(["status-stopped", /Stopped for the table/.test(String(await statusText(p1))), await statusText(p1)]);
  // 4. DM Play restarts the table: the stop clears server-side.
  await clickToggle(dm);
  await sleep(6000);
  const rs2 = rowState();
  out.push(["dm-play-clears-stop", rs2 && rs2.playing === true && rs2.has_stop === false, JSON.stringify(rs2)]);
  // 5. Second stop: player halts again, then plays locally past
  // it — the exemption holds across resyncs and the row stays
  // stopped for the table.
  await clickStop(dm);
  await sleep(2500);
  const halted2 = await waitSoft(async () => (await playLabel(p1)) === "Play", 30000, 1000);
  out.push(["follower-halted-2", halted2 === true, await playLabel(p1)]);
  await clickToggle(p1);
  const localPlay = await waitSoft(async () => (await playLabel(p1)) === "Pause", 40000, 1000);
  out.push(["player-local-play", localPlay === true, await playLabel(p1)]);
  await sleep(18000);
  out.push(["exemption-holds", (await playLabel(p1)) === "Pause", await playLabel(p1)]);
  const rs3 = rowState();
  out.push(["row-stays-stopped", rs3 && rs3.playing === false && rs3.has_stop === true, JSON.stringify(rs3)]);
  let fail = 0;
  for (const [name, ok, extra] of out) { console.log("RESULT 165 " + name + " " + (ok ? "PASS" : "FAIL") + (extra !== undefined ? " " + extra : "")); if (!ok) fail++; }
  console.log("RESULT 165 TOTAL " + (fail ? "FAIL (" + fail + ")" : "PASS"));
  await dm.close(); await p1.close();
  process.exit(fail ? 1 : 0);
})().catch(e => { console.log("PROBE ERROR " + String(e && e.stack || e).slice(0, 400)); process.exit(1); });
