#!/usr/bin/env python3
"""GET form whose action URL fills the URL buffer: the query must not overflow the stack.

Usage: test_form_get_clamp.py BINARY
"""
import http.server
import os
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_mcp_actions import McpClient, find_ref  # noqa: E402

URL_MAX_LEN = 1024  # include/abi.inc
INPUTS = 9          # 9 * ~205 bytes of query: well past the end of the 4096-byte frame


def run(binary):
    seen = []

    class H(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            seen.append(self.path)
            host = f"http://127.0.0.1:{self.server.server_port}"
            if self.path.startswith("/form"):
                act = host + "/a"
                act += "b" * (ACTION_LEN - len(act))
                inputs = "".join(f'<input name="q{i}" value="{"x" * 200}">' for i in range(INPUTS))
                body = (f'<html><body><form action="{act}">{inputs}'
                        '<input type="submit" value="Go"></form></body></html>')
            else:
                body = "<html><title>landed</title><body>landed</body></html>"
            data = body.encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, *a):
            pass

    srv = http.server.HTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    global ACTION_LEN
    # URL_MAX_LEN-1 is the longest action url_resolve returns; test it and its neighbours
    for ACTION_LEN in (URL_MAX_LEN - 3, URL_MAX_LEN - 2, URL_MAX_LEN - 1):
        seen.clear()
        c = McpClient(binary)
        try:
            c.rpc("initialize", {"protocolVersion": "2024-11-05", "capabilities": {},
                                 "clientInfo": {"name": "t", "version": "1"}})
            c.send_raw({"jsonrpc": "2.0", "method": "notifications/initialized"})
            c.call_tool("assemblium_navigate", {"url": f"http://127.0.0.1:{srv.server_port}/form{ACTION_LEN}"})
            snap = c.call_tool("assemblium_snapshot", {})["content"][0]["text"]
            r = c.call_tool("assemblium_click", {"ref": find_ref(snap, "button", "Go")})
            assert not r.get("isError"), r
            time.sleep(0.5)
            assert c.proc.poll() is None, f"browser died (rc={c.proc.poll()}) with action length {ACTION_LEN}"
            assert any(p.startswith("/ab") for p in seen), (ACTION_LEN, seen)
        finally:
            c.terminate()
    srv.shutdown()
    print("[PASS] test_form_get_clamp")


if __name__ == "__main__":
    run(sys.argv[1] if len(sys.argv) > 1 else "./assemblium")
