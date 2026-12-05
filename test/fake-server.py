#!/usr/bin/env python3
"""A tiny stand-in for a local model server, for the tests only.

usage: fake-server.py <state.json> <port-file>
The state file is read on every request, so a test changes behaviour by rewriting it:
  {"models": <body of /v1/models>, "props": <body of /props or null>,
   "key": "<required key or empty>", "tools": true|false, "messages_status": 200,
   "delay": <seconds to wait before answering /v1/messages>}
"""
import json, sys, time
from http.server import BaseHTTPRequestHandler, HTTPServer

STATE, PORT_FILE = sys.argv[1], sys.argv[2]


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def state(self):
        with open(STATE) as f:
            return json.load(f)

    def send(self, code, body):
        raw = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def authed(self, st):
        key = st.get("key") or ""
        if not key:
            return True
        return self.headers.get("x-api-key") == key or self.headers.get("Authorization") == "Bearer " + key

    def do_GET(self):
        st = self.state()
        if not self.authed(st):
            return self.send(401, {"error": "bad key"})
        if self.path == "/v1/models":
            return self.send(200, st.get("models", {"data": []}))
        if self.path == "/props" and st.get("props") is not None:
            return self.send(200, st["props"])
        self.send(404, {"error": "not found"})

    def do_POST(self):
        st = self.state()
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
        if not self.authed(st):
            return self.send(401, {"error": "bad key"})
        if self.path != "/v1/messages":
            return self.send(404, {"error": "not found"})
        if st.get("delay"):
            time.sleep(st["delay"])
        if st.get("messages_status", 200) != 200:
            return self.send(st["messages_status"], {"error": "no messages api"})
        if body.get("tools") and st.get("tools", True):
            content = [{"type": "tool_use", "id": "t1", "name": body["tools"][0]["name"], "input": {}}]
        else:
            content = [{"type": "text", "text": "pong"}]
        self.send(200, {"id": "m1", "type": "message", "role": "assistant", "content": content, "model": body.get("model")})


srv = HTTPServer(("127.0.0.1", 0), H)
with open(PORT_FILE, "w") as f:
    f.write(str(srv.server_address[1]))
srv.serve_forever()
