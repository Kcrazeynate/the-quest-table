#!/usr/bin/env node
// Focused retest: pause-bookmark resume, done on the ACTIVE element
// exactly as the Play handler's resume block does it (the earlier run
// pointed the idle element by mistake and proved only the lookup).
const { spawn } = require('child_process');
const CHROME = process.env.HOME + '/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell';
const DEBUG_PORT = 9223;
const APP_URL = 'https://kcrazeynate.github.io/index.html';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function waitForDevTools(tries = 40) {
  for (let i = 0; i < tries; i++) {
    try { const r = await fetch(`http://127.0.0.1:${DEBUG_PORT}/json/version`); if (r.ok) return true; } catch (e) {}
    await sleep(500);
  }
  throw new Error('devtools never came up');
}
class Page {
  constructor(wsUrl) {
    this.ws = new WebSocket(wsUrl); this.id = 0; this.pending = new Map();
    this.ready = new Promise((res, rej) => { this.ws.onopen = res; this.ws.onerror = rej; });
    this.ws.onmessage = (m) => { const msg = JSON.parse(m.data);
      if (msg.id && this.pending.has(msg.id)) { const { res, rej } = this.pending.get(msg.id); this.pending.delete(msg.id); msg.error ? rej(new Error(JSON.stringify(msg.error))) : res(msg.result); } };
  }
  send(method, params = {}) { const id = ++this.id; return new Promise((res, rej) => { this.pending.set(id, { res, rej }); this.ws.send(JSON.stringify({ id, method, params })); }); }
  async eval(expr) { const r = await this.send('Runtime.evaluate', { expression: expr, returnByValue: true }); if (r.exceptionDetails) throw new Error(JSON.stringify(r.exceptionDetails).slice(0, 800)); return r.result.value; }
  close() { try { this.ws.close(); } catch (e) {} }
}
(async () => {
  const chrome = spawn(CHROME, ['--no-sandbox', '--disable-gpu', `--remote-debugging-port=${DEBUG_PORT}`,
    '--user-data-dir=/tmp/qt-profile2', '--autoplay-policy=no-user-gesture-required',
    '--ignore-certificate-errors', '--host-resolver-rules=MAP kcrazeynate.github.io 127.0.0.1',
    '--proxy-server=http://127.0.0.1:3129', '--proxy-bypass-list=kcrazeynate.github.io', APP_URL],
    { stdio: 'ignore', env: { ...process.env, NO_PROXY: (process.env.NO_PROXY || '') + ',kcrazeynate.github.io', no_proxy: (process.env.no_proxy || '') + ',kcrazeynate.github.io' } });
  try {
    await waitForDevTools();
    const targets = await (await fetch(`http://127.0.0.1:${DEBUG_PORT}/json/list`)).json();
    const t = targets.find((x) => x.type === 'page' && x.url.startsWith('https://kcrazeynate.github.io'));
    const page = new Page(t.webSocketDebuggerUrl);
    await page.ready;
    await page.send('Page.enable'); await page.send('Runtime.enable');
    await sleep(6000);
    await page.eval(`__musicTest.musicEnsureAudio(); 'ok'`);
    await page.eval(`(function(){ window.__anA=__musicTest.musicAudioCtx.createAnalyser(); window.__anA.fftSize=2048; window.__anB=__musicTest.musicAudioCtx.createAnalyser(); window.__anB.fftSize=2048; __musicTest.musicGainA.connect(window.__anA); __musicTest.musicGainB.connect(window.__anB); return 1; })()`);
    // 1. Play a combat track so there is a real "paused" state to resume from.
    await page.eval(`(function(){ var MT=__musicTest; MT.musicMood='combat'; MT.musicPlaying=true; MT.musicPlayTrack(MT.MUSIC_TRACKS.combat[0],0,true); return 1; })()`);
    await sleep(4000);
    const before = await page.eval(`(function(){ var MT=__musicTest; var el=MT.musicActive==='A'?MT.musicAudioA:MT.musicAudioB; return {active:MT.musicActive, file:MT.musicCurrentFile, ct:el.currentTime}; })()`);
    // 2. Pause (bookmark the position), then resume a DIFFERENT track from
    //    the bookmark at 30s — the resume block from the Play handler.
    const resume = await page.eval(`(function(){ var MT=__musicTest;
      var resumeEl = MT.musicActive==='A'?MT.musicAudioA:MT.musicAudioB;
      try { resumeEl.pause(); } catch(e){}
      var resumeFile = MT.MUSIC_TRACKS.combat[0].file;   // SAME file as paused: a bookmark always names the track that was playing
      var resumePos = 30;
      MT.musicPausedFile = resumeFile; MT.musicPausedPos = resumePos;
      var resumeTrack = MT.musicTrackByFile(resumeFile);
      if (!resumeEl.paused) { try { resumeEl.pause(); } catch(e){} }
      if (resumeEl.error || resumeEl.readyState === 0) { try { resumeEl.src = resumeFile; resumeEl.load(); } catch(e){} }
      try { resumeEl.currentTime = resumePos; } catch(e){}
      MT.musicCurrentFile = resumeFile;
      MT.musicCurrentTitle = resumeTrack.title || resumeTrack.file;
      MT.musicCurrentGain = (typeof resumeTrack.gain === 'number' && resumeTrack.gain > 0) ? resumeTrack.gain : 1;
      var p = resumeEl.play(); if (p && p.catch) p.catch(function(){});
      return { resumeFile: resumeFile, found: !!resumeTrack, title: resumeTrack && resumeTrack.title, elHadError: !!resumeEl.error, readyState: resumeEl.readyState };
    })()`);
    await sleep(5000);
    const s1 = await page.eval(`(function(){ var MT=__musicTest; var el=MT.musicActive==='A'?MT.musicAudioA:MT.musicAudioB; return {active:MT.musicActive, src:el.src, ct:el.currentTime, dur:el.duration, paused:el.paused, rs:el.readyState, err:el.error?el.error.code:null, file:MT.musicCurrentFile}; })()`);
    const rms = await page.eval(`(function(){ var r=function(an){ var b=new Uint8Array(2048); an.getByteTimeDomainData(b); var s=0; for(var i=0;i<b.length;i++){var v=(b[i]-128)/128; s+=v*v;} return Math.sqrt(s/b.length); }; return Math.max(r(window.__anA), r(window.__anB)); })()`);
    await sleep(1500);
    const s2 = await page.eval(`(function(){ var MT=__musicTest; var el=MT.musicActive==='A'?MT.musicAudioA:MT.musicAudioB; return {ct:el.currentTime, paused:el.paused}; })()`);
    console.log(JSON.stringify({ before, resume, after: { ...s1, ct2: s2.ct, paused2: s2.paused, advanced: s2.ct > s1.ct + 0.5, rms } }, null, 2));
    process.exit(0);
  } catch (e) {
    console.log(JSON.stringify({ fatalError: String(e && e.stack || e) }));
    process.exit(1);
  } finally { try { chrome.kill('SIGKILL'); } catch (e) {} }
})();
