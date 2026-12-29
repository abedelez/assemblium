#!/usr/bin/env python3
"""Radio groups and checkboxes through the MCP click path (no display needed).

The GUI mouse handler and the MCP click handler call the same function
(dom_toggle_checked in src/dom/html.asm), so this covers the group logic for both.
What only a real window covers: the mouse-down hit test and the preventDefault /
submit-button decisions in main.asm (tests/gui_xsend_forms.py).
"""
import http.server
import json
import os
import sys
import threading

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_mcp_actions import McpClient

PAGE = b"""<!doctype html><html><head><title>Radios</title></head><body>
<form id=f1 method=post action=/post>
<input type=radio name=r value=a1 aria-label=A1><input type=radio name=r value=a2 checked aria-label=A2>
<input type=checkbox name=c aria-label=C1><input type=checkbox name=d checked aria-label=C2>
</form>
<form id=f2 method=post action=/post>
<input type=radio name=r value=b1 aria-label=B1><input type=radio name=r value=b2 checked aria-label=B2>
</form>
<input type=radio name=r value=l1 aria-label=L1><input type=radio name=r value=l2 checked aria-label=L2>
</body></html>"""


class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(PAGE)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(PAGE)

    def log_message(self, *a):
        pass


def state(client):
    """label -> checked, parsed from the snapshot lines."""
    snap = client.call_tool("assemblium_snapshot", {})["content"][0]["text"]
    out, refs = {}, {}
    for line in snap.splitlines():
        for lab in ("A1", "A2", "B1", "B2", "L1", "L2", "C1", "C2"):
            if f'"{lab}"' in line or f"{lab}" == line.split()[-1]:
                out[lab] = "checked" in line
                refs[lab] = line.strip().split("]")[0].lstrip("[")
    return out, refs, snap


def run(binary="./assemblium"):
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    c = McpClient(binary)
    try:
        c.rpc("initialize", {"protocolVersion": "2024-11-05", "capabilities": {},
                             "clientInfo": {"name": "t", "version": "1"}})
        c.send_raw({"jsonrpc": "2.0", "method": "notifications/initialized"})
        c.call_tool("assemblium_navigate", {"url": f"http://127.0.0.1:{srv.server_address[1]}/radios"})
        st, refs, snap = state(c)
        assert len(st) == 8, snap
        assert st == {"A1": False, "A2": True, "B1": False, "B2": True,
                      "L1": False, "L2": True, "C1": False, "C2": True}, snap
        c.call_tool("assemblium_click", {"ref": refs["A1"]})
        st, refs, snap = state(c)
        # own form changes; the other form and the form-less radios keep their state
        assert (st["A1"], st["A2"], st["B2"], st["L2"]) == (True, False, True, True), snap
        c.call_tool("assemblium_click", {"ref": refs["A1"]})  # a checked radio stays checked
        st, refs, snap = state(c)
        assert st["A1"] and not st["A2"], snap
        c.call_tool("assemblium_click", {"ref": refs["L1"]})
        st, refs, snap = state(c)
        assert (st["L1"], st["L2"], st["B2"], st["A1"]) == (True, False, True, True), snap
        c.call_tool("assemblium_click", {"ref": refs["C1"]})
        c.call_tool("assemblium_click", {"ref": refs["C2"]})
        st, refs, snap = state(c)
        assert (st["C1"], st["C2"]) == (True, False), snap
        c.close()
        print("[PASS] radio groups and checkboxes (MCP click path)")
    finally:
        c.terminate()
        srv.shutdown()


if __name__ == "__main__":
    run(sys.argv[1] if len(sys.argv) > 1 else "./assemblium")
