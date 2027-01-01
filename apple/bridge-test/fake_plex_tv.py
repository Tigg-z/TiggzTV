#!/usr/bin/env python3
"""A stand-in for plex.tv, so sign-in can be tested without a Plex account.
usage: fake_plex_tv.py <port> <address of the test Plex server>"""
import json
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs

port, server = int(sys.argv[1]), sys.argv[2]


class Handler(BaseHTTPRequestHandler):
    def answer(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/api/v2/user":
            self.answer({"id": 7, "username": "tester", "friendlyName": "Tester"})
        elif path == "/api/v2/resources":
            self.answer([{"provides": "server", "name": "Test Plex", "clientIdentifier": "lab", "accessToken": "lab-token",
                          "owned": True, "connections": [{"uri": server, "local": True, "relay": False}]}])
        elif path.startswith("/api/v2/pins/"):
            self.answer({"id": 1, "code": "ABCD", "authToken": "account-token"})
        else:
            self.answer({}, 404)

    def do_POST(self):
        path = self.path.split("?")[0]
        sent = parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode())
        if path == "/api/v2/pins":
            self.answer({"id": 1, "code": "ABCD"}, 201)
        elif path == "/api/v2/users/signin" and sent.get("password") == ["testpass"]:
            self.answer({"authToken": "account-token"}, 201)
        elif path == "/api/v2/users/signin":
            self.answer({"errors": []}, 401)
        else:
            self.answer({}, 404)


ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()
