#!/usr/bin/env node
// Local unauthenticated forward proxy for the music-move clone test.
// Chrome drops proxy credentials from env vars (Chromium bug 16709), so
// its requests through the sandbox egress proxy fail at the tunnel.
// This relay listens on 127.0.0.1:3129 with NO auth of its own, and
// adds the upstream proxy's Authorization header itself, read from the
// process environment (never printed, never in argv). Localhost only;
// started for the test run and killed afterwards.
const http = require('http');
const net = require('net');

const upstream = new URL(process.env.https_proxy || process.env.HTTPS_PROXY || '');
if (!upstream.hostname) { console.error('no upstream proxy in env'); process.exit(2); }
const auth = 'Basic ' + Buffer.from(
  decodeURIComponent(upstream.username) + ':' + decodeURIComponent(upstream.password)
).toString('base64');
const UP_HOST = upstream.hostname;
const UP_PORT = Number(upstream.port) || 3128;
const LISTEN_PORT = 3129;

const server = http.createServer();

server.on('connect', (req, clientSock, head) => {
  // CONNECT target: ask the upstream proxy to open the tunnel for us.
  const up = net.connect(UP_PORT, UP_HOST, () => {
    up.write(`CONNECT ${req.url} HTTP/1.1\r\nHost: ${req.url}\r\nProxy-Authorization: ${auth}\r\nProxy-Connection: keep-alive\r\n\r\n`);
  });
  let buf = Buffer.alloc(0);
  const onUpData = (chunk) => {
    buf = Buffer.concat([buf, chunk]);
    const idx = buf.indexOf('\r\n\r\n');
    if (idx === -1) return;
    up.removeListener('data', onUpData);
    const statusLine = buf.subarray(0, idx).toString().split('\r\n')[0];
    const rest = buf.subarray(idx + 4);
    if (!/^HTTP\/\d\.\d 200/.test(statusLine)) {
      try { clientSock.end('HTTP/1.1 502 Bad Gateway\r\n\r\nUpstream CONNECT failed: ' + statusLine); } catch (e) {}
      up.destroy();
      return;
    }
    try { clientSock.write('HTTP/1.1 200 Connection Established\r\n\r\n'); } catch (e) {}
    if (rest.length) up.write(rest);
    up.pipe(clientSock);
    clientSock.pipe(up);
  };
  up.on('data', onUpData);
  up.on('error', () => { try { clientSock.destroy(); } catch (e) {} });
  clientSock.on('error', () => { try { up.destroy(); } catch (e) {} });
  if (head && head.length) { /* CONNECT has no body; ignore */ }
});

server.on('request', (req, res) => {
  // Plain-HTTP request: forward verbatim to the upstream proxy with auth.
  const chunks = [];
  req.on('data', (c) => chunks.push(c));
  req.on('end', () => {
    const headers = { ...req.headers };
    delete headers['proxy-authorization'];
    delete headers['proxy-connection'];
    headers['proxy-authorization'] = auth;
    const path = req.url.startsWith('http://') ? req.url : `http://${req.headers.host}${req.url}`;
    const up = net.connect(UP_PORT, UP_HOST, () => {
      up.write(`${req.method} ${path} HTTP/1.1\r\n`);
      for (const [k, v] of Object.entries(headers)) up.write(`${k}: ${v}\r\n`);
      up.write('\r\n');
      for (const c of chunks) up.write(c);
    });
    up.on('data', (chunk) => { try { res.socket.write(chunk); } catch (e) {} });
    up.on('error', () => { try { res.writeHead(502); res.end(); } catch (e) {} });
  });
});

server.on('clientError', (err, sock) => { try { sock.end('HTTP/1.1 400 Bad Request\r\n\r\n'); } catch (e) {} });
server.listen(LISTEN_PORT, '127.0.0.1', () => {
  console.error(`relay listening on 127.0.0.1:${LISTEN_PORT} -> ${UP_HOST}:${UP_PORT}`);
});
