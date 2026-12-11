#!/usr/bin/env python3
"""Serve the patched test app over HTTPS on 443, for the music-move clone test.
Serves only the isolated copy under music-move-clone/test-app. Nothing here
touches production. Run as root (port 443)."""
import http.server, ssl, os, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "test-app")
CERT = "/tmp/qt-test/cert.pem"
KEY = "/tmp/qt-test/key.pem"

class H(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=ROOT, **kw)
    def log_message(self, fmt, *args):
        sys.stderr.write("HTTPS %s - %s\n" % (self.address_string(), fmt % args))

httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 443), H)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(CERT, KEY)
httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
print("serving", ROOT, "on https://127.0.0.1:443", flush=True)
httpd.serve_forever()
