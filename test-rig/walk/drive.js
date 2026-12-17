#!/usr/bin/env node
// Buffer-player clone rehearsal driver: headless Chromium over CDP,
// no deps. Adapted from the level-up Stage 4 driver, with two
// additions:
//  1. Full console capture (all types, warnings included).
//  2. CDP Fetch interception for the R2 bucket host. The bucket's
//     CORS only allows the production origin into Web Audio, so a
//     locally served app could never decode from it. Here every
//     bucket request is fulfilled locally with the REAL MP3 bytes
//     from ~/workspace/dnd-hub/assets/music/ plus
//     Access-Control-Allow-Origin, so fetch() + decodeAudioData run
//     the true buffer path against the true files. Rules can delay a
//     file's fetch (pause-in-flight scenario) or 404 its fetch()
//     while still serving its <audio> element load (fallback
//     scenario). Every intercepted request is logged.
// As a hard guardrail, any request to the PRODUCTION Supabase host is
// recorded (and would fail the run).
const { spawn } = require("child_process");
const fs = require("fs");
const path = require("path");

const CHROME = process.env.HOME + "/.cache/ms-playwright/chromium_headless_shell-1200/chrome-headless-shell-linux64/chrome-headless-shell";
const SITE_DIR = process.env.QT_SITE || path.join(__dirname, "site-staged");
const SHOT_DIR = path.join(__dirname, "shots");
const MUSIC_DIR = path.join(process.env.HOME, "workspace/dnd-hub/assets/music");
const HTTP_PORT = Number(process.env.QT_PORT || 8959);
const BASE = `http://127.0.0.1:${HTTP_PORT}`;
const PROD_HOST = "lstaouwvgalwceswnwvi.supabase.co";
const BUCKET_HOST = "pub-bb3758ec51924f839933b4f58fc6b523.r2.dev";

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// ---- interception state (shared across sessions; one browser run) ----
const intercept = {
  log: [],               // {basename, resourceType, action}
  delayMs: new Map(),    // basename -> ms to hold the fetch() before fulfilling
  blockFetch: new Set(), // basename -> 404 for fetch()/XHR, bytes for Media
  missing: [],           // basenames requested but not found locally
  // (fix-batch 95 harness) Corrupt-bytes fault injection: fetch()/XHR
  // requests for these basenames get HTTP 200 with garbage bytes, so
  // decodeAudioData rejects and musicGetBuffer resolves null — the
  // iOS memory-pressure decode failure, simulated. Media (element)
  // loads of the same file still get the real bytes. corruptOnce
  // counts down per fetch; corruptAlways never does.
  corruptOnce: new Map(),   // basename -> remaining corrupt fetches
  corruptAlways: new Set(), // basename -> every fetch corrupt
};
function resetInterceptLog() { intercept.log.length = 0; }
function fulfillFor(session, params) {
  const { requestId, request, resourceType } = params;
  const url = request.url;
  const basename = decodeURIComponent(url.split("/").pop().split("?")[0]);
  const isFetchy = resourceType === "Fetch" || resourceType === "XHR";
  const reply = (responseCode, headers, bodyB64) => {
    session.send("Fetch.fulfillRequest", {
      requestId, responseCode,
      responseHeaders: headers.map(([name, value]) => ({ name, value })),
      body: bodyB64 || "",
    }).catch(() => {});
  };
  if (isFetchy && (intercept.corruptAlways.has(basename) || (intercept.corruptOnce.get(basename) || 0) > 0)) {
    if ((intercept.corruptOnce.get(basename) || 0) > 0) intercept.corruptOnce.set(basename, intercept.corruptOnce.get(basename) - 1);
    intercept.log.push({ basename, resourceType, action: "corrupt-bytes" });
    reply(200, [["Access-Control-Allow-Origin", "*"], ["Content-Type", "audio/mpeg"]],
      Buffer.from("this is not an mp3 file at all, just rehearsal garbage").toString("base64"));
    return;
  }
  if (isFetchy && intercept.blockFetch.has(basename)) {
    intercept.log.push({ basename, resourceType, action: "404-fetch" });
    reply(404, [["Access-Control-Allow-Origin", "*"], ["Content-Type", "text/plain"]],
      Buffer.from("blocked by rehearsal").toString("base64"));
    return;
  }
  const file = path.join(MUSIC_DIR, basename);
  if (!fs.existsSync(file)) {
    intercept.missing.push(basename);
    intercept.log.push({ basename, resourceType, action: "missing-local-404" });
    reply(404, [["Access-Control-Allow-Origin", "*"]], Buffer.from("nf").toString("base64"));
    return;
  }
  const send = () => {
    const bytes = fs.readFileSync(file);
    intercept.log.push({ basename, resourceType, action: isFetchy ? "bytes-fetch" : "bytes-media" });
    reply(200, [
      ["Access-Control-Allow-Origin", "*"],
      ["Content-Type", "audio/mpeg"],
      ["Accept-Ranges", "bytes"],
      ["Content-Length", String(bytes.length)],
    ], bytes.toString("base64"));
  };
  if (isFetchy && intercept.delayMs.has(basename)) {
    const ms = intercept.delayMs.get(basename);
    intercept.log.push({ basename, resourceType, action: "delayed-" + ms + "ms" });
    setTimeout(send, ms);
    return;
  }
  send();
}

let serverProc = null;
let relayProc = null;
function ensureServer() {
  if (serverProc) return;
  serverProc = spawn("python3", [path.join(__dirname, "serve.py"), String(HTTP_PORT)], { cwd: SITE_DIR, stdio: "ignore" });
  relayProc = spawn("node", [path.join(__dirname, "proxy_auth.js")], { stdio: "ignore" });
  process.on("exit", () => { try { serverProc.kill(); } catch (e) {} try { relayProc.kill(); } catch (e) {} });
}

async function waitFor(fn, timeout = 20000, step = 250) {
  const t0 = Date.now();
  for (;;) {
    const v = await fn();
    if (v) return v;
    if (Date.now() - t0 > timeout) throw new Error("waitFor timed out");
    await sleep(step);
  }
}

class Session {
  constructor(name, port, proc, profileDir) {
    this.name = name;
    this.port = port;
    this.proc = proc;
    this.profileDir = profileDir;
    this.consoleErrors = [];
    this.consoleLog = [];
    this.exceptions = [];
    this.failedRequests = [];
    this.prodRequests = [];
    this.requests = [];
  }
  async connect() {
    const targets = await waitFor(async () => {
      try {
        const r = await fetch(`http://127.0.0.1:${this.port}/json/list`);
        const j = await r.json();
        return j.find((t) => t.type === "page") ? j : null;
      } catch (e) { return null; }
    }, 90000);
    const page = targets.find((t) => t.type === "page");
    this.ws = new WebSocket(page.webSocketDebuggerUrl);
    this.id = 0;
    this.pending = new Map();
    await new Promise((res, rej) => { this.ws.onopen = res; this.ws.onerror = rej; });
    this.ws.onmessage = (m) => {
      const msg = JSON.parse(m.data);
      if (msg.id && this.pending.has(msg.id)) {
        const { res, rej } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.error) rej(new Error(JSON.stringify(msg.error))); else res(msg.result);
      } else if (msg.method === "Runtime.consoleAPICalled") {
        const args = (msg.params.args || []).map((a) => a.value !== undefined ? String(a.value) : (a.description || a.type)).join(" ");
        this.consoleLog.push({ type: msg.params.type, text: args });
        if (msg.params.type === "error") this.consoleErrors.push(args);
      } else if (msg.method === "Runtime.exceptionThrown") {
        const d = msg.params.exceptionDetails;
        this.exceptions.push((d.exception && d.exception.description) || d.text || "exception");
      } else if (msg.method === "Network.requestWillBeSent") {
        const u = msg.params.request.url;
        this.requests.push(u);
        if (u.includes(PROD_HOST)) this.prodRequests.push(u);
      } else if (msg.method === "Network.loadingFailed") {
        this.failedRequests.push(msg.params.errorText + " " + (msg.params.type || ""));
      } else if (msg.method === "Fetch.requestPaused") {
        try { fulfillFor(this, msg.params); }
        catch (e) { this.send("Fetch.continueRequest", { requestId: msg.params.requestId }).catch(() => {}); }
      }
    };
    await this.send("Page.enable");
    await this.send("Runtime.enable");
    await this.send("Network.enable");
    await this.send("Fetch.enable", { patterns: [{ urlPattern: "*" + BUCKET_HOST + "*", requestStage: "Request" }] });
    const vp = this.viewport || { width: 390, height: 844, deviceScaleFactor: 2, mobile: true };
    await this.send("Emulation.setDeviceMetricsOverride", vp);
  }
  send(method, params = {}) {
    const id = ++this.id;
    return new Promise((res, rej) => {
      this.pending.set(id, { res, rej });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }
  async goto(p) {
    await this.send("Page.navigate", { url: BASE + p });
    await sleep(1500);
  }
  async eval(expr) {
    const r = await Promise.race([
      this.send("Runtime.evaluate", { expression: expr, awaitPromise: true, returnByValue: true }),
      new Promise((_, rej) => setTimeout(() => rej(new Error("eval timeout 45s: " + expr.slice(0, 80))), 45000)),
    ]);
    if (r.exceptionDetails) {
      const d = r.exceptionDetails;
      throw new Error("eval failed: " + ((d.exception && d.exception.description) || d.text));
    }
    return r.result ? r.result.value : undefined;
  }
  async evalSafe(expr) {
    try { return await this.eval(expr); } catch (e) { return { __error: String(e) }; }
  }
  async clickText(text, selector) {
    const found = await this.eval(`(() => {
      const els = Array.from(document.querySelectorAll(${JSON.stringify(selector || "button, a, [role=button], .tab-btn, select, input[type=button], input[type=submit]")}));
      const el = els.find(e => e.offsetParent !== null && (e.textContent || "").includes(${JSON.stringify(text)}));
      if (!el) return false;
      el.scrollIntoView({ block: "center" });
      el.click();
      return true;
    })()`);
    if (!found) throw new Error("clickText not found: " + text);
    await sleep(600);
  }
  async clickSel(sel) {
    const found = await this.eval(`(() => { const el = document.querySelector(${JSON.stringify(sel)}); if (!el) return false; el.scrollIntoView({block:"center"}); el.click(); return true; })()`);
    if (!found) throw new Error("clickSel not found: " + sel);
    await sleep(600);
  }
  async setValue(sel, value) {
    const ok = await this.eval(`(() => {
      const el = document.querySelector(${JSON.stringify(sel)});
      if (!el) return false;
      el.focus();
      el.value = ${JSON.stringify(value)};
      el.dispatchEvent(new Event("input", { bubbles: true }));
      el.dispatchEvent(new Event("change", { bubbles: true }));
      return true;
    })()`);
    if (!ok) throw new Error("setValue not found: " + sel);
    await sleep(150);
  }
  async waitText(text, timeout = 20000) {
    return waitFor(async () => {
      const t = await this.evalSafe(`document.body ? document.body.innerText.includes(${JSON.stringify(text)}) : false`);
      return t === true;
    }, timeout);
  }
  async shot(label) {
    fs.mkdirSync(SHOT_DIR, { recursive: true });
    const r = await this.send("Page.captureScreenshot", { format: "png" });
    const file = path.join(SHOT_DIR, `${this.name}-${label}.png`);
    fs.writeFileSync(file, Buffer.from(r.data, "base64"));
    return file;
  }
  summary() {
    return {
      consoleErrors: this.consoleErrors,
      exceptions: this.exceptions,
      failedRequests: this.failedRequests.slice(0, 20),
      prodRequests: this.prodRequests,
      requestCount: this.requests.length,
      cloneRequests: this.requests.filter((u) => u.includes("yenjnwgshqattyxbsnra")).length,
    };
  }
  async close() {
    try { this.ws.close(); } catch (e) {}
    try { this.proc.kill(); } catch (e) {}
    await sleep(300);
  }
}

let portSeq = 9700 + Math.floor(Math.random() * 200);
async function launch(name, viewport) {
  ensureServer();
  await waitFor(async () => {
    try { const r = await fetch(BASE + "/index.html"); return r.ok; } catch (e) { return false; }
  }, 15000);
  // Wait until the proxy relay accepts TCP connections; without this,
  // Chromium's first external request can race the relay's bind and
  // fail with ERR_PROXY_CONNECTION_FAILED (seen in the item-90 runs).
  const net = require("net");
  await waitFor(() => new Promise((res) => {
    const sock = net.connect(3179, "127.0.0.1");
    sock.once("connect", () => { sock.end(); res(true); });
    sock.once("error", () => res(false));
  }), 15000);
  const port = ++portSeq;
  const profileDir = `/tmp/bufprofile-${name}-${Date.now()}`;
  const args = [
    "--headless", "--disable-gpu", "--no-sandbox",
    `--remote-debugging-port=${port}`,
    `--user-data-dir=${profileDir}`,
    `--window-size=${viewport ? viewport.width : 390},${viewport ? viewport.height : 844}`,
    "--proxy-server=http://127.0.0.1:3179",
    "--proxy-bypass-list=127.0.0.1;localhost",
    "--ignore-certificate-errors",
    "--autoplay-policy=no-user-gesture-required",
  ];
  args.push("about:blank");
  const proc = spawn(CHROME, args, { stdio: "ignore" });
  const s = new Session(name, port, proc, profileDir);
  if (viewport) s.viewport = viewport;
  await s.connect();
  return s;
}

module.exports = { launch, sleep, waitFor, BASE, intercept, resetInterceptLog };
