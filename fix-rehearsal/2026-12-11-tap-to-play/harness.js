// Tap-to-play harness: runs the REAL extracted SFX + Music code from
// the patched app.js (work copy by default; TAP_APP env overrides)
// under mocked audio, a recording db stub, and a minimal fake DOM
// for the Music tab render. Fake clock drives timers and Date.now().
// Exercises the shipped renderMusicTab markup + wiring verbatim:
// the tap handler under test is the one the render itself attaches.
"use strict";
const fs = require("fs");
const path = require("path");
const APP = process.env.TAP_APP || path.join(__dirname, "work", "app.js");
const src = fs.readFileSync(APP, "utf8");
const lines = src.split("\n");
function lineIdx(sub, from) { for (let i = from || 0; i < lines.length; i++) if (lines[i].includes(sub)) return i; throw new Error("anchor missing: " + sub); }
const sfxChunk = lines.slice(lineIdx("// Audio (fetch -> decodeAudioData"), lineIdx("async function onTestSoundClick")).join("\n");
const musicChunk = lines.slice(lineIdx("// ---------- Music ----------"), lineIdx("// ---------- Maps ----------")).join("\n");
if (!musicChunk.includes("function musicPlayPickedTrack")) throw new Error("tap-to-play handler missing from chunk");
if (!musicChunk.includes("data-music-track-play")) throw new Error("tap-to-play render missing from chunk");
if (!musicChunk.includes("mood: musicMood")) throw new Error("mood-carrying share write missing from chunk");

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
  this.volume = 1; this.preload = ""; this.crossOrigin = null; this._ls = {};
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
  this.resumeCalls = 0;
}
MockAC.prototype.resume = function () {
  this.resumeCalls++;
  if (this.state !== "running") { this.state = "running"; (this._ls["statechange"] || []).slice().forEach(fn => fn()); }
  return Promise.resolve();
};
MockAC.prototype.addEventListener = function (t, fn) { (this._ls[t] = this._ls[t] || []).push(fn); };
MockAC.prototype.createMediaElementSource = function () { return { connect() {} }; };
MockAC.prototype.createGain = function () { return { gain: { value: 1 }, connect() {} }; };
MockAC.prototype.createBufferSource = function () { return { connect() {}, start() {}, disconnect() {}, buffer: null, onended: null }; };
MockAC.prototype.decodeAudioData = function () { return Promise.resolve({}); };

// ---------- fake DOM box (innerHTML -> parsed button stubs) ----------
function camel(s) { return s.replace(/-([a-z])/g, (m, c) => c.toUpperCase()); }
function FakeBox() { this._html = ""; this._buttons = []; }
Object.defineProperty(FakeBox.prototype, "innerHTML", {
  get() { return this._html; },
  set(v) {
    this._html = String(v);
    this._buttons = [];
    const tags = this._html.match(/<button\b[^>]*>/g) || [];
    for (const tag of tags) {
      const btn = { dataset: {}, listeners: {}, textContent: "",
        classList: { toggle() {}, add() {}, remove() {}, contains: () => false },
        addEventListener(t, f) { (this.listeners[t] = this.listeners[t] || []).push(f); },
        click() { (this.listeners.click || []).slice().forEach(f => f.call(this)); } };
      const attrRe = /([a-zA-Z-]+)="([^"]*)"/g;
      let m;
      while ((m = attrRe.exec(tag)) !== null) {
        if (m[1].indexOf("data-") === 0) btn.dataset[camel(m[1].slice(5))] = m[2];
        else if (m[1] === "class") btn.className = m[2];
      }
      btn._tag = tag;
      this._buttons.push(btn);
    }
  }
});
FakeBox.prototype.querySelectorAll = function (sel) {
  const m = /^\[data-([a-z-]+)\]$/.exec(sel);
  if (!m) return [];
  const key = camel(m[1]);
  return this._buttons.filter(b => b.dataset[key] !== undefined);
};
FakeBox.prototype.querySelector = function () { return null; };

// ---------- scope builder ----------
function buildScope(opts) {
  opts = opts || {};
  timers = []; nextTimerId = 1; fakeNow = RealDate.now();
  const store = {};
  const localStorage = {
    getItem: k => (k in store ? store[k] : null),
    setItem: (k, v) => { store[k] = String(v); },
    removeItem: k => { delete store[k]; },
  };
  const windowStub = { AudioContext: MockAC, addEventListener() {}, localStorage };
  const documentStub = { addEventListener() {}, hidden: false, querySelector: () => null, querySelectorAll: () => [] };
  const boxes = { "music-mood-tabs": new FakeBox(), "music-mood-list": new FakeBox(), "music-credits-list": new FakeBox() };
  const writes = []; // every music_state update payload, in order
  const sharedRow = opts.sharedRow || { mood: "opening", track: null, started_at: new FakeDate(fakeNow).toISOString(), playing: true };
  const chain = {
    _payload: null,
    select() { return chain; },
    update(p) { chain._payload = p; return chain; },
    insert(p) { chain._payload = p; return chain; },
    upsert(p) { chain._payload = p; return chain; },
    eq() { if (chain._payload) { writes.push(chain._payload); chain._payload = null; } return chain; },
    single: async () => ({ data: Object.assign({}, sharedRow), error: null }),
  };
  const extras = {
    $: id => boxes[id] || null,
    db: { from: () => chain },
    campaignId: opts.campaignId || (() => "campaign-1"),
    campaignIntId: () => 1,
    musicMainRowId: () => 1, musicSkipRowId: () => 2, COUPLES_CAMPAIGN_ID: "couples-id",
    charPlayers: [], charByPlayer: {}, currentUser: null,
    isNpcPlayer: () => false, shortCharName: n => String(n || "").split(" ")[0],
    myPlayerKey: () => "nathan", loadCharacters: async () => {}, applyBackground: () => {},
    escapeHtml: s => String(s),
  };
  const api = { boxes, writes, sharedRow };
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
        musicPlaying, musicCurrentFile, musicMood, musicReady, musicActive,
        musicPausedFile, musicPausedPos, musicLastFile, musicQueuePos,
        musicSharedTrack, MUSIC_TRACKS, MUSIC_MOODS,
        elA: musicAudioA, elB: musicAudioB,
        activeEl: musicActive === "A" ? musicAudioA : musicAudioB,
        otherEl: musicActive === "A" ? musicAudioB : musicAudioA,
      };
    };
    api.fns = { musicStart, musicPause, loadMusicState, renderMusicTab, musicPlayPickedTrack, musicSetDisabled, musicIsDisabled };
  `;
  const fn = new Function("api", "extras", "window", "document", "navigator", "localStorage", "Audio", "Date",
    "setTimeout", "setInterval", "clearTimeout", "clearInterval", "fetch", body);
  fn(api, extras, windowStub, documentStub, {}, localStorage, MockAudio, FakeDate,
    fakeSetTimeout, fakeSetInterval, fakeClear, fakeClear,
    () => Promise.resolve({ ok: true, arrayBuffer: () => Promise.resolve(new ArrayBuffer(8)) }));
  return api;
}

async function flush() { for (let i = 0; i < 40; i++) await Promise.resolve(); }
function playBtn(api, file) { return api.boxes["music-mood-list"]._buttons.find(b => b.dataset.musicTrackPlay === file); }
function liFor(api, file) {
  const parts = api.boxes["music-mood-list"]._html.split("<li");
  return parts.find(p => p.includes('data-music-track-play="' + file + '"')) || "";
}

let pass = 0, fail = 0;
function check(name, cond) {
  if (cond) { pass++; console.log("  ok  " + name); }
  else { fail++; console.log("  FAIL " + name); }
}

(async function main() {
  // ===== Scope A: signed into a campaign, state loaded, playing =====
  const api = buildScope();
  let st = api.state();
  const OPEN = st.MUSIC_TRACKS.opening;
  const first = OPEN[0], second = OPEN[1], third = OPEN[2];
  api.sharedRow.track = first.file;
  await api.fns.loadMusicState();
  await api.fns.musicStart();
  await flush();
  st = api.state();
  check("setup: playing the shared opening track", st.musicPlaying && st.musicCurrentFile === first.file);

  console.log("A1: render — one play button per track, Playing tag on the current row only");
  api.fns.renderMusicTab();
  {
    const btns = api.boxes["music-mood-list"]._buttons.filter(b => b.dataset.musicTrackPlay !== undefined);
    check("play buttons == opening track count", btns.length === OPEN.length);
    check("every play button carries its mood", btns.every(b => b.dataset.musicTrackMood === "opening"));
    const toggles = api.boxes["music-mood-list"]._buttons.filter(b => b.dataset.musicTrackToggle !== undefined);
    check("On/Off toggles still rendered for every track", toggles.length === OPEN.length);
    check("Playing tag on the current track's row", liFor(api, first.file).includes("music-now-tag"));
    check("no Playing tag on another row", !liFor(api, second.file).includes("music-now-tag"));
    check("exactly one Playing tag in the list", (api.boxes["music-mood-list"]._html.match(/music-now-tag/g) || []).length === 1);
  }

  console.log("A2: tap a normal track — shared write + local cut play");
  {
    const before = api.writes.length;
    const outgoing = api.state().activeEl;
    playBtn(api, second.file).click();
    await flush();
    st = api.state();
    const w = api.writes.slice(before);
    check("one share write", w.length === 1);
    check("write names the tapped track", !!w[0] && w[0].track === second.file);
    check("write carries the current mood", !!w[0] && w[0].mood === "opening");
    check("write carries a fresh started_at", !!w[0] && typeof w[0].started_at === "string" && w[0].started_at.length > 0);
    check("this phone now plays the tapped track", st.musicCurrentFile === second.file && st.musicPlaying);
    check("active element src is the tapped track", st.activeEl._src === second.file && st.activeEl.playCalls > 0);
    check("cut, not crossfade: outgoing element paused at once", outgoing.paused === true);
    check("Playing tag moved to the tapped row after the tap", liFor(api, second.file).includes("music-now-tag"));
  }

  console.log("A3: tap a turned-Off track — the deliberate pick still plays and shares");
  {
    api.fns.musicSetDisabled(third.file, true);
    api.fns.renderMusicTab();
    check("row renders as off", liFor(api, third.file).includes("music-track-off"));
    advance(500); // out of the previous tap's double-tap guard window
    const before = api.writes.length;
    playBtn(api, third.file).click();
    await flush();
    st = api.state();
    const w = api.writes.slice(before);
    check("off track shared like any pick", w.length === 1 && w[0].track === third.file);
    check("off track playing locally", st.musicCurrentFile === third.file && st.musicPlaying);
    api.fns.musicSetDisabled(third.file, false);
  }

  console.log("A4: tap the currently playing track — restart from the top, re-shared");
  {
    advance(5000); // out of the double-tap guard window
    const before = api.writes.length;
    const prevStarted = api.writes[api.writes.length - 1].started_at;
    const srcSetsBefore = api.state().elA.srcSets.length + api.state().elB.srcSets.length;
    playBtn(api, third.file).click();
    await flush();
    st = api.state();
    const w = api.writes.slice(before);
    check("restart wrote the same track again", w.length === 1 && w[0].track === third.file);
    check("restart carried a FRESH started_at", !!w[0] && w[0].started_at !== prevStarted);
    const srcSetsAfter = st.elA.srcSets.length + st.elB.srcSets.length;
    check("element re-pointed at the track (restart)", srcSetsAfter > srcSetsBefore && st.activeEl._src === third.file);
    check("still playing, no pause bookmark", st.musicPlaying && st.musicPausedFile === null);
  }

  console.log("A5: tap a track from another mood — mood switches inside the same single write");
  {
    const tabBtn = api.boxes["music-mood-tabs"]._buttons.find(b => b.dataset.musicTab === "travel");
    check("travel mood tab exists", !!tabBtn);
    tabBtn.click();
    await flush();
    const travel = api.state().MUSIC_TRACKS.travel;
    const t1 = travel[0];
    check("list now shows travel tracks", !!playBtn(api, t1.file));
    advance(5000);
    const before = api.writes.length;
    playBtn(api, t1.file).click();
    await flush();
    st = api.state();
    const w = api.writes.slice(before);
    check("exactly one share write for the cross-mood pick", w.length === 1);
    check("the one write carries BOTH the new mood and the track", !!w[0] && w[0].mood === "travel" && w[0].track === t1.file);
    check("local mood switched", st.musicMood === "travel");
    check("playing the tapped travel track", st.musicCurrentFile === t1.file && st.musicPlaying);
  }

  console.log("A6: paused phone — a tap is a play command and clears the old bookmark");
  {
    const travel = api.state().MUSIC_TRACKS.travel;
    const t2 = travel[1];
    api.fns.musicPause();
    await flush();
    st = api.state();
    check("setup: paused with a bookmark on the old track", !st.musicPlaying && st.musicPausedFile === travel[0].file);
    advance(5000);
    const before = api.writes.length;
    playBtn(api, t2.file).click();
    await flush();
    st = api.state();
    const w = api.writes.slice(before);
    check("tap shared the new pick", w.length === 1 && w[0].track === t2.file);
    check("phone is playing again", st.musicPlaying && st.musicCurrentFile === t2.file);
    check("old pause bookmark cleared", st.musicPausedFile === null && st.musicPausedPos === 0);
  }

  console.log("A7: rapid double-tap on two tracks — first pick stands, later tap works");
  {
    const travel = api.state().MUSIC_TRACKS.travel;
    const t3 = travel[2], t4 = travel[3];
    advance(500); // out of the previous tap's guard window, so the pair below starts clean
    const before = api.writes.length;
    playBtn(api, t3.file).click();
    playBtn(api, t4.file).click(); // same fake instant: inside the guard window
    await flush();
    st = api.state();
    const w = api.writes.slice(before);
    check("only the first pick was shared", w.length === 1 && w[0].track === t3.file);
    check("playing the first pick", st.musicCurrentFile === t3.file);
    advance(500); // past the 400ms guard
    playBtn(api, t4.file).click();
    await flush();
    st = api.state();
    check("a tap after the guard window takes effect", st.musicCurrentFile === t4.file);
  }

  // ===== Scope B: no campaign open — the tap does nothing =====
  console.log("B: no campaign selected — tap is a no-op");
  {
    const apiB = buildScope({ campaignId: () => null });
    apiB.fns.renderMusicTab();
    const anyTrack = apiB.state().MUSIC_TRACKS.opening[0];
    const btn = playBtn(apiB, anyTrack.file);
    check("rows still render without a campaign", !!btn);
    btn.click();
    await flush();
    const stB = apiB.state();
    check("nothing shared", apiB.writes.length === 0);
    check("nothing played (no audio elements created)", stB.elA === null && !stB.musicPlaying);
  }

  // ===== Scope C: campaign open but shared state not loaded yet =====
  console.log("C: music not ready — pick plays locally, share write no-ops");
  {
    const apiC = buildScope();
    const stC0 = apiC.state();
    check("setup: not ready", stC0.musicReady === false);
    apiC.fns.renderMusicTab();
    const target = apiC.state().MUSIC_TRACKS.opening[1];
    playBtn(apiC, target.file).click();
    await flush();
    const stC = apiC.state();
    check("track plays on this phone", stC.musicPlaying && stC.musicCurrentFile === target.file);
    check("no share write while not ready", apiC.writes.length === 0);
  }

  console.log("\n" + pass + " passed, " + fail + " failed");
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error(e); process.exit(1); });
