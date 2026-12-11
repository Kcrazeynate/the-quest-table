#!/usr/bin/env node
// Headless playback test for the music-move clone stage (part 2).
// Loads the patched test app served as https://kcrazeynate.github.io
// (local TLS server on 127.0.0.1:443 + Chrome host-resolver remap),
// drives the app's own music functions via the test-only
// window.__musicTest hook in the isolated copy, and proves per-mood
// playback from the R2 bucket with real audio flowing through Web Audio.
// Writes results JSON to stdout. Exits non-zero on any hard failure.
const { spawn } = require('child_process');

const CHROME = process.env.HOME + '/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell';
const DEBUG_PORT = 9222;
const APP_URL = 'https://kcrazeynate.github.io/index.html';
const R2 = 'https://pub-bb3758ec51924f839933b4f58fc6b523.r2.dev/';
const MOODS = ['opening', 'travel', 'combat', 'dungeon', 'town', 'rest'];
const OUT = { startedAt: new Date().toISOString(), pages: {}, consoleErrors: [], exceptions: [], r2Requests: [], otherMusicRequests: [] };

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitForDevTools(tries = 40) {
  for (let i = 0; i < tries; i++) {
    try {
      const r = await fetch(`http://127.0.0.1:${DEBUG_PORT}/json/version`);
      if (r.ok) return true;
    } catch (e) { /* not up yet */ }
    await sleep(500);
  }
  throw new Error('devtools never came up');
}

async function listTargets() {
  const r = await fetch(`http://127.0.0.1:${DEBUG_PORT}/json/list`);
  return r.json();
}

class Page {
  constructor(wsUrl) {
    this.ws = new WebSocket(wsUrl);
    this.id = 0;
    this.pending = new Map();
    this.events = [];
    this.ready = new Promise((res, rej) => {
      this.ws.onopen = res;
      this.ws.onerror = rej;
    });
    this.ws.onmessage = (m) => {
      const msg = JSON.parse(m.data);
      if (msg.id && this.pending.has(msg.id)) {
        const { res, rej } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        msg.error ? rej(new Error(JSON.stringify(msg.error))) : res(msg.result);
      } else if (msg.method) {
        this.events.push(msg);
      }
    };
  }
  send(method, params = {}) {
    const id = ++this.id;
    return new Promise((res, rej) => {
      this.pending.set(id, { res, rej });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }
  async eval(expr, awaitPromise = false) {
    const r = await this.send('Runtime.evaluate', { expression: expr, awaitPromise, returnByValue: true });
    if (r.exceptionDetails) throw new Error('eval exception: ' + JSON.stringify(r.exceptionDetails).slice(0, 800));
    return r.result.value;
  }
  close() { try { this.ws.close(); } catch (e) {} }
}

function rmsExpr(an) {
  return `(function(){var b=new Uint8Array(2048);${an}.getByteTimeDomainData(b);var s=0;for(var i=0;i<b.length;i++){var v=(b[i]-128)/128;s+=v*v;}return Math.sqrt(s/b.length);})()`;
}

async function attachAnalysers(page) {
  await page.eval(`(function(){
    if (!window.__anA) {
      window.__anA = __musicTest.musicAudioCtx.createAnalyser(); window.__anA.fftSize = 2048;
      window.__anB = __musicTest.musicAudioCtx.createAnalyser(); window.__anB.fftSize = 2048;
      __musicTest.musicGainA.connect(window.__anA); __musicTest.musicGainB.connect(window.__anB);
    }
    return __musicTest.musicAudioCtx.state;
  })()`);
}

async function samplePlayback(page) {
  const s1 = await page.eval(`(function(){var MT=__musicTest;var el=MT.musicActive==='A'?MT.musicAudioA:MT.musicAudioB;return {active:MT.musicActive,src:el.src,ct:el.currentTime,dur:el.duration,paused:el.paused,rs:el.readyState,err:el.error?el.error.code:null,ctx:MT.musicAudioCtx.state,file:MT.musicCurrentFile,gain:MT.musicCurrentGain};})()`);
  const rmsA1 = await page.eval(rmsExpr('window.__anA'));
  const rmsB1 = await page.eval(rmsExpr('window.__anB'));
  await sleep(1500);
  const s2 = await page.eval(`(function(){var MT=__musicTest;var el=MT.musicActive==='A'?MT.musicAudioA:MT.musicAudioB;return {ct:el.currentTime,paused:el.paused};})()`);
  const rmsA2 = await page.eval(rmsExpr('window.__anA'));
  const rmsB2 = await page.eval(rmsExpr('window.__anB'));
  return { ...s1, ct2: s2.ct, paused2: s2.paused, advanced: s2.ct > s1.ct + 0.5, rms: Math.max(rmsA1, rmsB1, rmsA2, rmsB2) };
}

function harvest(page, store) {
  for (const ev of page.events.splice(0)) {
    if (ev.method === 'Network.requestWillBeSent') {
      const url = ev.params.request.url;
      if (url.startsWith(R2)) store.r2Requests.push({ url, at: new Date().toISOString(), requestId: ev.params.requestId });
      else if (url.includes('assets/music')) store.otherMusicRequests.push(url);
    }
    if (ev.method === 'Network.responseReceived') {
      const resp = ev.params.response;
      if (resp.url.startsWith(R2)) {
        const rec = store.r2Requests.find((x) => x.requestId === ev.params.requestId);
        if (rec) { rec.status = resp.status; rec.acao = resp.headers['access-control-allow-origin'] || null; rec.contentRange = resp.headers['content-range'] || null; rec.acceptRanges = resp.headers['accept-ranges'] || null; }
      }
    }
    if (ev.method === 'Network.loadingFailed') {
      const rec = store.r2Requests.find((x) => x.requestId === ev.params.requestId);
      if (rec) rec.failed = ev.params.errorText;
    }
    if (ev.method === 'Runtime.exceptionThrown') {
      store.exceptions.push(JSON.stringify(ev.params.exceptionDetails).slice(0, 500));
    }
    if (ev.method === 'Runtime.consoleAPICalled' && (ev.params.type === 'error' || ev.params.type === 'warning')) {
      store.consoleErrors.push(ev.params.type + ': ' + ev.params.args.map((a) => a.value || a.description || '').join(' ').slice(0, 300));
    }
  }
}

async function newPage(url) {
  const r = await fetch(`http://127.0.0.1:${DEBUG_PORT}/json/new?${encodeURIComponent(url)}`, { method: 'PUT' });
  const t = await r.json();
  const p = new Page(t.webSocketDebuggerUrl);
  await p.ready;
  await p.send('Page.enable');
  await p.send('Runtime.enable');
  await p.send('Network.enable');
  return p;
}

(async () => {
  const chrome = spawn(CHROME, [
    '--no-sandbox', '--disable-gpu',
    `--remote-debugging-port=${DEBUG_PORT}`,
    '--user-data-dir=/tmp/qt-profile',
    '--autoplay-policy=no-user-gesture-required',
    '--ignore-certificate-errors',
    '--host-resolver-rules=MAP kcrazeynate.github.io 127.0.0.1',
    '--proxy-server=http://127.0.0.1:3129',
    '--proxy-bypass-list=kcrazeynate.github.io',
    APP_URL,
  ], { stdio: 'ignore', env: { ...process.env,
    NO_PROXY: (process.env.NO_PROXY || '') + ',kcrazeynate.github.io',
    no_proxy: (process.env.no_proxy || '') + ',kcrazeynate.github.io' } });
  const cleanup = () => { try { chrome.kill('SIGKILL'); } catch (e) {} };
  process.on('exit', cleanup);
  try {
    await waitForDevTools();
    let targets = await listTargets();
    let pageTarget = targets.find((t) => t.type === 'page' && t.url.startsWith('https://kcrazeynate.github.io'));
    if (!pageTarget) throw new Error('no app page target; targets=' + JSON.stringify(targets.map((t) => t.url)));
    const page = new Page(pageTarget.webSocketDebuggerUrl);
    await page.ready;
    await page.send('Page.enable');
    await page.send('Runtime.enable');
    await page.send('Network.enable');
    await sleep(6000); // let app.js evaluate + supabase-js load
    harvest(page, OUT);

    // --- Boot checks: is this the patched test copy, and did the transform run? ---
    const boot = await page.eval(`(function(){var MT=window.__musicTest;return {
      location: location.href, origin: location.origin,
      hookPresent: typeof MT !== 'undefined',
      base: MT ? MT.MUSIC_BASE_URL : null,
      counts: MT ? Object.fromEntries(Object.keys(MT.MUSIC_TRACKS).map(function(k){return [k, MT.MUSIC_TRACKS[k].length];})) : null,
      sampleFile: MT ? MT.MUSIC_TRACKS.opening[0].file : null,
      sampleTitle: MT ? MT.MUSIC_TRACKS.opening[0].title : null,
      sampleGain: MT ? MT.MUSIC_TRACKS.opening[0].gain : null,
      allR2: MT ? Object.keys(MT.MUSIC_TRACKS).every(function(k){return MT.MUSIC_TRACKS[k].every(function(t){return t.file.indexOf(MT.MUSIC_BASE_URL)===0;});}) : false,
      anyRelative: MT ? Object.keys(MT.MUSIC_TRACKS).some(function(k){return MT.MUSIC_TRACKS[k].some(function(t){return t.file.indexOf('assets/music/')===0;});}) : null,
      musicReady: MT ? MT.musicReady : null,
      supabaseJsLoaded: typeof window.supabase !== 'undefined'
    };})()`);
    OUT.pages.main = { boot };
    if (!boot.hookPresent) throw new Error('test hook missing — page is not the patched test copy (or app.js failed)');
    if (!boot.allR2) throw new Error('MUSIC_TRACKS transform did not apply to every entry');

    // --- Element setup + crossOrigin ---
    await page.eval(`__musicTest.musicEnsureAudio(); 'ok'`);
    const xo = await page.eval(`({a: __musicTest.musicAudioA.crossOrigin, b: __musicTest.musicAudioB.crossOrigin, ctx: __musicTest.musicAudioCtx ? __musicTest.musicAudioCtx.state : null})`);
    OUT.pages.main.crossOrigin = xo;
    await attachAnalysers(page);

    // --- Per-mood playback (first track of each mood, via the real musicPlayTrack) ---
    OUT.pages.main.moods = {};
    for (const mood of MOODS) {
      await page.eval(`(function(){ var MT=__musicTest; MT.musicMood='${mood}'; MT.musicPlaying=true; var t=MT.MUSIC_TRACKS['${mood}'][0]; MT.musicPlayTrack(t,0,true); return t.file; })()`);
      await sleep(5000);
      const sample = await samplePlayback(page);
      OUT.pages.main.moods[mood] = sample;
      harvest(page, OUT);
    }
    harvest(page, OUT);

    // --- Page 2: shared-track follow + bookmark resume + wedge recovery ---
    const page2 = await newPage(APP_URL);
    await sleep(6000);
    harvest(page2, OUT);
    const follow = await page2.eval(`(function(){ var MT=__musicTest;
      MT.musicMood='combat'; MT.musicPlaying=true;
      MT.musicSharedTrack = MT.MUSIC_TRACKS.combat[1].file;
      MT.musicSharedStartedAt = Date.now()-45000;
      var ok = MT.musicFollowShared();
      return { ok: ok, shared: MT.musicSharedTrack };
    })()`);
    await page2.eval(`__musicTest.musicEnsureAudio(); 'ok'`);
    await attachAnalysers(page2);
    await sleep(5000);
    const followSample = await samplePlayback(page2);
    OUT.pages.follow = { setup: follow, sample: followSample };
    harvest(page2, OUT);

    // Bookmark resume: the exact operations the Play handler's resume path performs
    const bookmark = await page2.eval(`(function(){ var MT=__musicTest;
      try { MT.musicAudioA.pause(); MT.musicAudioB.pause(); } catch(e) {}
      var file = MT.MUSIC_TRACKS.rest[0].file;
      MT.musicPausedFile = file; MT.musicPausedPos = 30;
      var found = MT.musicTrackByFile(file);
      var el = MT.musicAudioA;
      if (el.error || el.readyState === 0) { try { el.src = file; el.load(); } catch(e){} }
      try { el.currentTime = 30; } catch(e){}
      MT.musicPlaying = true;
      var p = el.play(); if (p && p.catch) p.catch(function(){});
      return { file: file, found: found ? { title: found.title, gain: found.gain } : null };
    })()`);
    await sleep(5000);
    const bookmarkSample = await samplePlayback(page2);
    OUT.pages.bookmark = { setup: bookmark, sample: bookmarkSample };
    harvest(page2, OUT);

    // Wedge recovery: the real musicReloadCurrentTrack() on the playing track
    const wedgeBefore = await page2.eval(`(function(){ var MT=__musicTest; var el=MT.musicActive==='A'?MT.musicAudioA:MT.musicAudioB; return { active: MT.musicActive, ct: el.currentTime, file: MT.musicCurrentFile }; })()`);
    const wedge = await page2.eval(`(function(){ var MT=__musicTest; var ok = MT.musicReloadCurrentTrack(); return { ok: ok }; })()`);
    await sleep(5000);
    const wedgeSample = await samplePlayback(page2);
    OUT.pages.wedgeRecovery = { before: wedgeBefore, reload: wedge, sample: wedgeSample };
    harvest(page2, OUT);
    page2.close();

    // --- Page 3: disabled-list one-time remap ---
    const page3 = await newPage(APP_URL);
    await sleep(4000);
    await page3.eval(`localStorage.setItem('hub-music-disabled', JSON.stringify(['assets/music/combat-chase.mp3'])); 'seeded'`);
    await page3.send('Page.reload', { ignoreCache: true });
    await sleep(5000);
    const disabled = await page3.eval(`(function(){ var MT=__musicTest;
      var url = MT.MUSIC_BASE_URL + 'combat-chase.mp3';
      MT.musicShuffleQueue('combat');
      var chaseIdx = MT.MUSIC_TRACKS.combat.findIndex(function(t){ return t.file === url; });
      return {
        stored: localStorage.getItem('hub-music-disabled'),
        inMemory: MT.musicDisabled,
        isDisabledUrl: MT.musicIsDisabled(url),
        isDisabledOld: MT.musicIsDisabled('assets/music/combat-chase.mp3'),
        chaseIdx: chaseIdx,
        queueHasChase: MT.musicQueue.indexOf(chaseIdx) !== -1,
        queueLen: MT.musicQueue.length
      };
    })()`);
    OUT.pages.disabledRemap = disabled;
    harvest(page3, OUT);
    page3.close();

    OUT.finishedAt = new Date().toISOString();
    console.log(JSON.stringify(OUT, null, 2));
    process.exit(0);
  } catch (e) {
    OUT.fatalError = String(e && e.stack || e);
    console.log(JSON.stringify(OUT, null, 2));
    process.exit(1);
  }
})();
