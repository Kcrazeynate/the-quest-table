// v421 harness: runs the REAL extracted SFX + Music code from app.js
// under a mocked iOS-style audio model. Fake clock drives both the
// timers and Date.now(), so the watchdog, grace windows and the
// rate limit can be exercised deterministically.
"use strict";
const fs = require("fs");
const src = fs.readFileSync("/home/hatch/workspace/dnd-hub/fix-rehearsal/2026-12-11-tap-to-play/work/app.js", "utf8");
const lines = src.split("\n");
function lineIdx(sub, from) { for (let i = from || 0; i < lines.length; i++) if (lines[i].includes(sub)) return i; throw new Error("anchor missing: " + sub); }
const sfxChunk = lines.slice(lineIdx("// Audio (fetch -> decodeAudioData"), lineIdx("async function onTestSoundClick")).join("\n");
const musicChunk = lines.slice(lineIdx("// ---------- Music ----------"), lineIdx("// ---------- Maps ----------")).join("\n");
if (!sfxChunk.includes("async function sfxUnlock")) throw new Error("sfx chunk wrong");
if (!musicChunk.includes("function musicReloadCurrentTrack")) throw new Error("v421 code missing");
if (!musicChunk.includes("function musicRevive")) throw new Error("v421 toggle missing");

// ---------- fake clock ----------
const RealDate = Date;
let fakeNow = RealDate.now();
let timers = [];
let nextTimerId = 1;
class FakeDate extends RealDate {
  constructor(...a) { super(...(a.length ? a : [fakeNow])); }
  static now() { return fakeNow; }
}
function fakeSetTimeout(cb, ms) { const id = nextTimerId++; timers.push({ id, at: fakeNow + (ms || 0), cb, interval: 0 }); return id; }
function fakeSetInterval(cb, ms) { const id = nextTimerId++; timers.push({ id, at: fakeNow + (ms || 0), cb, interval: ms || 0 }); return id; }
function fakeClear(id) { timers = timers.filter(t => t.id !== id); }
function advance(ms) {
  const end = fakeNow + ms;
  let guard = 0;
  for (;;) {
    if (++guard > 20000) throw new Error("timer runaway");
    timers.sort((a, b) => a.at - b.at);
    const t = timers[0];
    if (!t || t.at > end) break;
    fakeNow = t.at;
    if (t.interval) { t.at = fakeNow + t.interval; } else { timers.shift(); }
    t.cb();
  }
  fakeNow = end;
}

// ---------- mock audio element ----------
function MockAudio() {
  this.paused = true; this.currentTime = 0; this.duration = 200;
  this.readyState = 4; this.error = null; this.seeking = false; this.ended = false;
  this.volume = 1; this.preload = ""; this._ls = {};
  this.playCalls = 0; this.loadCalls = 0; this.pauseCalls = 0; this.srcSets = [];
  this._src = "";
}
Object.defineProperty(MockAudio.prototype, "src", {
  get() { return this._src; },
  set(v) { this._src = v; this.srcSets.push(v); if (v) { this.error = null; this.readyState = 4; } }
});
MockAudio.prototype.play = function () { this.playCalls++; this.paused = false; return Promise.resolve(); };
MockAudio.prototype.pause = function () { this.pauseCalls++; this.paused = true; };
MockAudio.prototype.load = function () { this.loadCalls++; this.error = null; this.readyState = 4; };
MockAudio.prototype.addEventListener = function (t, fn) { (this._ls[t] = this._ls[t] || []).push(fn); };
MockAudio.prototype.removeEventListener = function (t, fn) { const a = this._ls[t] || []; const i = a.indexOf(fn); if (i >= 0) a.splice(i, 1); };
MockAudio.prototype.dispatch = function (t) { (this._ls[t] || []).slice().forEach(fn => fn({ target: this, currentTarget: this })); };

// ---------- mock audio context ----------
function MockAC() {
  this.state = "suspended"; this.destination = {}; this._ls = {};
  this.resumeCalls = 0; this.resumeMode = "run"; // "run" | "stick"
}
MockAC.prototype.resume = function () {
  this.resumeCalls++;
  if (this.resumeMode === "run" && this.state !== "running") { this.state = "running"; (this._ls["statechange"] || []).slice().forEach(fn => fn()); }
  return Promise.resolve();
};
MockAC.prototype.addEventListener = function (t, fn) { (this._ls[t] = this._ls[t] || []).push(fn); };
MockAC.prototype.createMediaElementSource = function () { return { connect() {} }; };
MockAC.prototype.createGain = function () { return { gain: { value: 1 }, connect() {} }; };
MockAC.prototype.createBufferSource = function () { return { connect() {}, start() {}, disconnect() {}, buffer: null, onended: null }; };
MockAC.prototype.decodeAudioData = function () { return Promise.resolve({}); };

// ---------- scope builder ----------
const BLACK_SHADOW = "assets/music/combat-black-shadow.mp3";
function buildScope() {
  timers = []; nextTimerId = 1; fakeNow = RealDate.now();
  const store = {};
  const localStorage = {
    getItem: k => (k in store ? store[k] : null),
    setItem: (k, v) => { store[k] = String(v); },
    removeItem: k => { delete store[k]; },
  };
  const windowStub = { AudioContext: MockAC, addEventListener() {}, localStorage };
  const documentStub = { addEventListener() {}, hidden: false, querySelector: () => null, querySelectorAll: () => [] };
  const sharedRow = { mood: "combat", track: BLACK_SHADOW, started_at: new FakeDate(fakeNow).toISOString(), playing: true };
  const chain = {
    select() { return chain; }, update() { return chain; }, insert() { return chain; }, upsert() { return chain; },
    eq() { return chain; },
    single: async () => ({ data: Object.assign({}, sharedRow), error: null }),
  };
  const extras = {
    $: () => null, db: { from: () => chain },
    campaignId: () => "couples-id", campaignIntId: () => 1,
    musicMainRowId: () => 1, musicSkipRowId: () => 2, COUPLES_CAMPAIGN_ID: "couples-id",
    charPlayers: [], charByPlayer: {}, currentUser: null,
    isNpcPlayer: () => false, shortCharName: n => String(n || "").split(" ")[0],
    myPlayerKey: () => "nathan", loadCharacters: async () => {}, applyBackground: () => {},
    escapeHtml: s => String(s),
  };
  const api = {};
  const body = `
    var $ = extras.$, db = extras.db;
    var campaignId = extras.campaignId, campaignIntId = extras.campaignIntId;
    var musicMainRowId = extras.musicMainRowId, musicSkipRowId = extras.musicSkipRowId;
    var COUPLES_CAMPAIGN_ID = extras.COUPLES_CAMPAIGN_ID;
    var charPlayers = extras.charPlayers, charByPlayer = extras.charByPlayer, currentUser = extras.currentUser;
    var isNpcPlayer = extras.isNpcPlayer, shortCharName = extras.shortCharName, myPlayerKey = extras.myPlayerKey;
    var loadCharacters = extras.loadCharacters, applyBackground = extras.applyBackground, escapeHtml = extras.escapeHtml;
    ${sfxChunk}
    ${musicChunk}
    api.state = function () {
      return {
        musicPlaying, musicCurrentFile, musicActive, musicPausedFile, musicPausedPos, musicStallTicks,
        ctx: musicAudioCtx, elA: musicAudioA, elB: musicAudioB,
        activeEl: musicActive === "A" ? musicAudioA : musicAudioB,
        otherEl: musicActive === "A" ? musicAudioB : musicAudioA,
      };
    };
    api.fns = { musicStart, musicPause, musicToggle, musicResumeIfInterrupted, loadMusicState, playDmSound, sfxUnlock };
  `;
  const fn = new Function("api", "extras", "window", "document", "navigator", "localStorage", "Audio", "Date",
    "setTimeout", "setInterval", "clearTimeout", "clearInterval", "fetch", body);
  fn(api, extras, windowStub, documentStub, {}, localStorage, MockAudio, FakeDate,
    fakeSetTimeout, fakeSetInterval, fakeClear, fakeClear,
    () => Promise.resolve({ ok: true, arrayBuffer: () => Promise.resolve(new ArrayBuffer(8)) }));
  return api;
}

async function flush() { for (let i = 0; i < 30; i++) await Promise.resolve(); }
async function startedScope() {
  const api = buildScope();
  await api.fns.loadMusicState();
  await api.fns.musicStart();
  await flush();
  const st = api.state();
  if (!st.musicPlaying) throw new Error("setup: not playing");
  st.activeEl.currentTime = 42;
  return api;
}

let pass = 0, fail = 0;
function check(name, cond) {
  if (cond) { pass++; console.log("  ok  " + name); }
  else { fail++; console.log("  FAIL " + name); }
}

(async function main() {
  console.log("S1: stalled (not paused, clock frozen) element is reloaded by the watchdog");
  {
    const api = await startedScope();
    let st = api.state();
    const wedged = st.activeEl, other = st.otherEl;
    wedged.readyState = 2; // fetch stalled; currentTime stays 42, paused stays false
    const otherSrcSets = other.srcSets.length, otherPlays = other.playCalls;
    advance(9000);           // grace window after track start passes (watchdog ticks at 3s)
    advance(9000);           // baseline + frozen ticks
    st = api.state();
    check("reload set the track src on the other element", other.srcSets.length > otherSrcSets && other.srcSets[other.srcSets.length - 1] === BLACK_SHADOW);
    check("other element was played", other.playCalls > otherPlays);
    check("still playing (no honest-drop, no lie)", st.musicPlaying === true);
    check("active element flipped away from the wedged one", st.activeEl === other);
    check("resumed near the wedged position", Math.abs(st.activeEl.currentTime - 42) < 1.5);
  }

  console.log("S2: errored active element is reloaded on the error event");
  {
    const api = await startedScope();
    const st0 = api.state();
    const dead = st0.activeEl, other = st0.otherEl;
    const otherSrcSets = other.srcSets.length, otherPlays = other.playCalls;
    dead.error = { code: 2 };
    dead.dispatch("error");
    const st = api.state();
    check("reload set src on the other element", other.srcSets.length > otherSrcSets);
    check("other element played", other.playCalls > otherPlays);
    check("still playing", st.musicPlaying === true);
    check("active element is the healthy one", st.activeEl === other);
  }

  console.log("S2b: a second death inside the rate limit drops honestly, bookmark kept");
  {
    const api = await startedScope();
    let st = api.state();
    st.activeEl.error = { code: 2 };
    st.activeEl.dispatch("error");       // reload #1 lands
    st = api.state();
    st.activeEl.error = { code: 2 };
    st.activeEl.dispatch("error");       // rate-limited -> honest pause
    st = api.state();
    check("dropped to paused", st.musicPlaying === false);
    check("bookmark kept for the retry", st.musicPausedFile === BLACK_SHADOW);
  }

  console.log("S3: toggle tap revives an interrupted player instead of pausing it");
  {
    const api = await startedScope();
    let st = api.state();
    const ctx = st.ctx;
    ctx.resumeMode = "stick";            // non-gesture resumes do not take (iOS)
    ctx.state = "interrupted";
    st.activeEl.paused = true;           // iOS paused the element in the interruption
    api.fns.musicResumeIfInterrupted();  // watchdog attempt: cannot fix it
    check("watchdog alone could not revive (context still interrupted)", ctx.state === "interrupted");
    ctx.resumeMode = "run";              // a real gesture's resume is honoured
    api.fns.musicToggle();
    st = api.state();
    check("toggle did NOT pause", st.musicPlaying === true);
    check("context resumed inside the tap", ctx.state === "running");
    check("element is playing again", st.activeEl.paused === false);
    advance(2000);                       // the revive recheck must not drop a healthy player
    st = api.state();
    check("still playing after the recheck", st.musicPlaying === true);
  }

  console.log("S4: toggle pauses a genuinely playing player, with the v405 bookmark");
  {
    const api = await startedScope();
    api.fns.musicToggle();
    const st = api.state();
    check("paused", st.musicPlaying === false);
    check("bookmark is the track at the paused position", st.musicPausedFile === BLACK_SHADOW && Math.abs(st.musicPausedPos - 42) < 0.01);
  }

  console.log("S5: v405 regression — Play resumes the same element at the bookmarked position");
  {
    const api = await startedScope();
    let st = api.state();
    const el = st.activeEl;
    api.fns.musicPause();
    const playsBefore = el.playCalls;
    await api.fns.musicStart();
    await flush();
    st = api.state();
    check("playing again", st.musicPlaying === true);
    check("same element resumed", st.activeEl === el && el.playCalls > playsBefore);
    check("resumed at the paused position", Math.abs(el.currentTime - 42) < 0.01);
    check("current file is the bookmarked track", st.musicCurrentFile === BLACK_SHADOW);
  }

  console.log("S6: bookmark resume re-fetches an element that died while paused");
  {
    const api = await startedScope();
    let st = api.state();
    const el = st.activeEl;
    api.fns.musicPause();
    el.error = { code: 2 }; el.readyState = 0;
    const srcSetsBefore = el.srcSets.length, loadsBefore = el.loadCalls;
    await api.fns.musicStart();
    await flush();
    st = api.state();
    check("playing again", st.musicPlaying === true);
    check("src re-pointed and load() called before play", el.srcSets.length > srcSetsBefore && el.loadCalls > loadsBefore);
    check("resumed at the bookmarked position", Math.abs(el.currentTime - 42) < 0.01);
  }

  console.log("S7: regression — a DM preset sound during playback leaves the music alone");
  {
    const api = await startedScope();
    let st = api.state();
    const el = st.activeEl, other = st.otherEl;
    const otherSrcSets = other.srcSets.length;
    await api.fns.playDmSound("sparkle");
    await flush();
    st = api.state();
    check("still playing", st.musicPlaying === true);
    check("active element untouched", st.activeEl === el && el.paused === false);
    check("no reload was triggered", other.srcSets.length === otherSrcSets);
  }

  console.log("S8: a second wedge inside the rate-limit window still recovers once the window opens (no loop, no lie)");
  {
    const api = await startedScope();
    let st = api.state();
    const firstEl = st.activeEl;
    st.activeEl.readyState = 2;          // wedge #1 (clock frozen at 42)
    advance(9000); advance(9000);        // watchdog reloads onto the other element
    st = api.state();
    check("first wedge recovered by reload", st.musicPlaying === true && st.activeEl !== firstEl);
    st.activeEl.readyState = 2;          // wedge #2 on the new element
    st.activeEl.currentTime = 42;
    advance(10000);                      // grace window passes; first re-detection is rate-limited
    advance(9000); advance(9000);        // window opens; the next detection reloads
    st = api.state();
    check("second wedge recovered too", st.musicPlaying === true);
    check("back on the first element, healthy", st.activeEl === firstEl && st.activeEl.readyState === 4);
    check("resumed near the wedged position", Math.abs(st.activeEl.currentTime - 42) < 1.5);
  }

  console.log("S9: a healthy player is never mistaken for wedged");
  {
    const api = await startedScope();
    let st = api.state();
    const other = st.otherEl;
    const otherSrcSets = other.srcSets.length;
    for (let i = 0; i < 6; i++) { st.activeEl.currentTime += 3; advance(3000); }
    st = api.state();
    check("no reload fired", other.srcSets.length === otherSrcSets);
    check("still playing", st.musicPlaying === true);
  }

  console.log("\n" + pass + " passed, " + fail + " failed");
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error("HARNESS ERROR:", e); process.exit(2); });
