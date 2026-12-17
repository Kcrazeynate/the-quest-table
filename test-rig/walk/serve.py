#!/usr/bin/env python3
# Threaded static server for the rehearsal site (python -m
# http.server is single-threaded and starves a second browser).
import http.server, socketserver, sys
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8911
Handler = http.server.SimpleHTTPRequestHandler
class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True
with Server(("127.0.0.1", PORT), Handler) as httpd:
    httpd.serve_forever()
