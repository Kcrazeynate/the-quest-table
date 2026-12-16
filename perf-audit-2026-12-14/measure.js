#!/usr/bin/env node
// Perf audit driver: headless Chromium (playwright headless shell) over CDP,
// no deps. Loads the LIVE Quest Table site under phone-class conditions and
// records: per-request wire bytes, navigation/paint timing, long tasks,
// DOM size, JS heap. Runs: cold-throttled x2, warm reload, cold-unthrottled.
const { spawn } = require("child_process");
const fs = require("fs");

const CHROME = process.env.HOME + "/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell";
const URL = "https://quest-table.pages.dev/";
const PROXY = "http://127.0.0.1:3129"; // local no-auth relay that adds egress-proxy credentials (Chrome drops creds from proxy URLs)
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function waitFor(fn, timeout = 60000, step = 250) {
  const t0 = Date.now();
  for (;;) {
    const v = await fn();
    if (v) return v;
    if (Date.now() - t0 > timeout) throw new Error("waitFor timed out");
    await sleep(step);
  }
}

class Session {
  constructor(port, proc, profileDir) {
    this.port = port; this.proc = proc; this.profileDir = profileDir;
    this.reqs = new Map(); // requestId -> record
    this.order = [];
  }
  async connect() {
    const targets = await waitFor(async () => {
      try {
        const r = await fetch(`http://127.0.0.1:${this.port}/json/list`);
        const j = await r.json();
        return j.find((t) => t.type === "page") ? j : null;
      } catch (e) { return null; }
    });
    const page = targets.find((t) => t.type === "page");
    this.ws = new WebSocket(page.webSocketDebuggerUrl);
    this.id = 0; this.pending = new Map();
    await new Promise((res, rej) => { this.ws.onopen = res; this.ws.onerror = rej; });
    this.ws.onmessage = (m) => {
      const msg = JSON.parse(m.data);
      if (msg.id && this.pending.has(msg.id)) {
        const { res, rej } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.error) rej(new Error(JSON.stringify(msg.error))); else res(msg.result);
      } else if (msg.method === "Network.requestWillBeSent") {
        const p = msg.params;
        if (!this.reqs.has(p.requestId)) { this.reqs.set(p.requestId, { url: p.request.url, type: p.type, start: p.timestamp, encoded: 0, decoded: 0, status: 0, fromCache: false, protocol: "" }); this.order.push(p.requestId); }
      } else if (msg.method === "Network.responseReceived") {
        const rec = this.reqs.get(msg.params.requestId);
        if (rec) { rec.status = msg.params.response.status; rec.protocol = msg.params.response.protocol; rec.mime = msg.params.response.mimeType; }
      } else if (msg.method === "Network.dataReceived") {
        const rec = this.reqs.get(msg.params.requestId);
        if (rec) { rec.encoded += msg.params.encodedDataLength || 0; rec.decoded += msg.params.dataLength || 0; }
      } else if (msg.method === "Network.loadingFinished") {
        const rec = this.reqs.get(msg.params.requestId);
        if (rec) { rec.encoded = msg.params.encodedDataLength || rec.encoded; rec.end = msg.params.timestamp; }
      } else if (msg.method === "Network.loadingFailed") {
        const rec = this.reqs.get(msg.params.requestId);
        if (rec) rec.failed = msg.params.errorText;
      }
    };
    await this.send("Page.enable");
    await this.send("Runtime.enable");
    await this.send("Network.enable");
  }
  send(method, params = {}) {
    const id = ++this.id;
    return new Promise((res, rej) => { this.pending.set(id, { res, rej }); this.ws.send(JSON.stringify({ id, method, params })); });
  }
  async eval(expr) {
    const r = await this.send("Runtime.evaluate", { expression: expr, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) throw new Error("eval failed: " + JSON.stringify(r.exceptionDetails).slice(0, 300));
    return r.result ? r.result.value : undefined;
  }
  async close() { try { this.ws.close(); } catch (e) {} try { this.proc.kill(); } catch (e) {} await sleep(300); }
}

let portSeq = 9700;
async function launch(profileDir) {
  const port = ++portSeq;
  const args = [
    "--headless", "--disable-gpu", "--no-sandbox",
    `--remote-debugging-port=${port}`,
    `--user-data-dir=${profileDir}`,
    "--window-size=390,844",
    "--ignore-certificate-errors",
  ];
  if (PROXY) args.push(`--proxy-server=${PROXY}`);
  args.push("about:blank");
  const proc = spawn(CHROME, args, { stdio: "ignore" });
  const s = new Session(port, proc, profileDir);
  await s.connect();
  // phone-class viewport: iPhone-ish CSS pixels, DSF 2
  await s.send("Emulation.setDeviceMetricsOverride", { width: 390, height: 844, deviceScaleFactor: 2, mobile: true });
  await s.send("Emulation.setTouchEmulationEnabled", { enabled: true });
  // long-task + LCP observer installed before any navigation
  await s.send("Page.addScriptToEvaluateOnNewDocument", { source: `
    window.__longtasks = []; window.__lcp = 0; window.__cls = 0;
    try { new PerformanceObserver((l) => { for (const e of l.getEntries()) window.__longtasks.push({start: Math.round(e.startTime), dur: Math.round(e.duration)}); }).observe({entryTypes: ["longtask"]}); } catch (e) {}
    try { new PerformanceObserver((l) => { const es = l.getEntries(); if (es.length) window.__lcp = Math.round(es[es.length-1].startTime); }).observe({entryTypes: ["largest-contentful-paint"]}); } catch (e) {}
    try { new PerformanceObserver((l) => { for (const e of l.getEntries()) if (!e.hadRecentInput) window.__cls += e.value; }).observe({entryTypes: ["layout-shift"]}); } catch (e) {}
  `});
  return s;
}

async function throttle(s, on) {
  if (on) {
    await s.send("Network.emulateNetworkConditions", { offline: false, latency: 150, downloadThroughput: (1.6 * 1024 * 1024) / 8, uploadThroughput: (750 * 1024) / 8 });
    await s.send("Emulation.setCPUThrottlingRate", { rate: 4 });
  } else {
    await s.send("Network.emulateNetworkConditions", { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
    await s.send("Emulation.setCPUThrottlingRate", { rate: 1 });
  }
}

async function measureLoad(s, label, waitMs) {
  s.reqs.clear(); s.order = [];
  const t0 = Date.now();
  await s.send("Page.navigate", { url: URL });
  // wait for load event + settle
  await waitFor(async () => {
    try { return await s.eval("document.readyState") === "complete"; } catch (e) { return false; }
  }, 60000).catch(() => {});
  await sleep(waitMs);
  const wallMs = Date.now() - t0;
  console.log(`[${label}] load event done at ${Date.now() - t0}ms, settling...`);
  const data = await s.eval(`(() => {
    const nav = performance.getEntriesByType("navigation")[0] || {};
    const paints = {}; for (const p of performance.getEntriesByType("paint")) paints[p.name] = Math.round(p.startTime);
    return {
      nav: { ttfb: Math.round(nav.responseStart || 0), domContentLoaded: Math.round(nav.domContentLoadedEventEnd || 0), loadEvent: Math.round(nav.loadEventEnd || 0), transferSize: nav.transferSize || 0, decodedBodySize: nav.decodedBodySize || 0 },
      paints, lcp: window.__lcp || 0, cls: Math.round((window.__cls || 0) * 1000) / 1000,
      longtasks: (window.__longtasks || []).slice(0, 60),
      longtaskTotal: (window.__longtasks || []).reduce((a, t) => a + t.dur, 0),
      longtaskCount: (window.__longtasks || []).length,
      domNodes: document.getElementsByTagName("*").length,
      heapMB: (performance.memory ? Math.round(performance.memory.usedJSHeapSize / 1048576 * 10) / 10 : null),
      title: document.title,
      bodyChildren: document.body ? document.body.children.length : 0,
    };
  })()`).catch((e) => ({ error: String(e) }));
  const reqs = s.order.map((id) => s.reqs.get(id)).filter(Boolean);
  const totalEncoded = reqs.reduce((a, r) => a + (r.encoded || 0), 0);
  const totalDecoded = reqs.reduce((a, r) => a + (r.decoded || 0), 0);
  return { label, wallMs, ...data, requestCount: reqs.length, totalEncoded, totalDecoded,
    requests: reqs.map((r) => ({ url: r.url, type: r.type, status: r.status, encoded: r.encoded, decoded: r.decoded, ms: r.end && r.start ? Math.round((r.end - r.start) * 1000) : null, failed: r.failed || undefined })) };
}

(async () => {
  const results = [];
  const save = () => fs.writeFileSync(__dirname + "/evidence/load-results.json", JSON.stringify(results, null, 1));
  const origPush = results.push.bind(results);
  results.push = (...a) => { const r = origPush(...a); save(); return r; };
  // Cold throttled, fresh profile, two runs
  for (const label of ["cold-throttled-1", "cold-throttled-2"]) {
    const prof = `/tmp/perfprof-${label}-${Date.now()}`;
    const s = await launch(prof);
    await throttle(s, true);
    results.push(await measureLoad(s, label, 6000));
    await s.close();
    fs.rmSync(prof, { recursive: true, force: true });
  }
  // Warm: fresh profile, load once (prime), then reload with cache on
  {
    const prof = `/tmp/perfprof-warm-${Date.now()}`;
    const s = await launch(prof);
    await throttle(s, true);
    await measureLoad(s, "warm-prime (not reported)", 4000);
    results.push(await measureLoad(s, "warm-reload-throttled", 6000));
    await s.close();
    fs.rmSync(prof, { recursive: true, force: true });
  }
  // Cold unthrottled for contrast
  {
    const prof = `/tmp/perfprof-fast-${Date.now()}`;
    const s = await launch(prof);
    await throttle(s, false);
    results.push(await measureLoad(s, "cold-unthrottled", 5000));
    await s.close();
    fs.rmSync(prof, { recursive: true, force: true });
  }
  for (const r of results) {
    console.log(`== ${r.label}: wall ${r.wallMs}ms, ${r.requestCount} reqs, wire ${(r.totalEncoded/1024).toFixed(0)} KB, decoded ${(r.totalDecoded/1024).toFixed(0)} KB, TTFB ${r.nav && r.nav.ttfb}ms, DCL ${r.nav && r.nav.domContentLoaded}ms, load ${r.nav && r.nav.loadEvent}ms, FP ${r.paints && r.paints["first-paint"]}ms, FCP ${r.paints && r.paints["first-contentful-paint"]}ms, LCP ${r.lcp}ms, CLS ${r.cls}, longtasks ${r.longtaskCount} totalling ${r.longtaskTotal}ms, DOM nodes ${r.domNodes}, heap ${r.heapMB}MB`);
  }
})().catch((e) => { console.error("FATAL", e); process.exit(1); });
