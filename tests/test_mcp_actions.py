#!/usr/bin/env python3
"""Stateful 10-Tool AI-Agent MCP Action Loop E2E Test for Assemblium v0.11.0.

Tests the full stateful agent workflow over stdio JSON-RPC 2.0:
  initialize -> tools/list (all 10 tools) -> assemblium_navigate ->
  assemblium_snapshot ([e1]..[eN]) -> assemblium_type -> assemblium_click ->
  assemblium_wait (timer tick) -> assemblium_screenshot (som: true red badges!) ->
  assemblium_scroll -> assemblium_click (link nav) -> assemblium_navigate (back/forward)
"""

import base64
import http.server
import io
import json
import re
import select
import subprocess
import sys
import threading
from PIL import Image


PAGE1_HTML = """<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <title>Agent Home</title>
  <style>
    body { background: #ffffff; color: #111827; font-family: sans-serif; padding: 24px; }
    #q { display: block; width: 320px; height: 34px; margin-bottom: 12px; }
    #remember { display: inline-block; width: 18px; height: 18px; margin-bottom: 12px; }
    #go-btn { display: block; width: 140px; height: 36px; background: #1d4ed8; color: #ffffff; margin-bottom: 12px; }
    #next-pg { display: inline-block; padding: 6px 12px; color: #0369a1; }
    .tall { height: 1600px; }
  </style>
</head>
<body>
  <h1>Assemblium Agent Loop</h1>
  <input id="q" type="text" placeholder="Search query" />
  <input id="remember" type="checkbox" aria-label="Remember session" />
  <button id="go-btn" onclick="triggerAsync()">Run Action</button>
  <p><a id="next-pg" href="/page2">Next Page</a></p>
  <div id="output">idle</div>
  <div class="tall"></div>
  <script>
    function triggerAsync() {
      var val = document.getElementById("q").getAttribute("value") || "";
      setTimeout(function() {
        var el = document.createElement("div");
        el.id = "async-done";
        el.textContent = "ASYNC_READY:" + val;
        document.getElementById("output").appendChild(el);
      }, 40);
    }
  </script>
</body>
</html>
""".encode("utf-8")

PAGE2_HTML = """<!doctype html>
<html>
<head><meta charset="utf-8"><title>Agent Page 2</title></head>
<body>
  <h1>Second Destination</h1>
  <a href="/page1">Back Home</a>
</body>
</html>
""".encode("utf-8")


class _AgentHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGE2_HTML if self.path.startswith("/page2") else PAGE1_HTML
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        pass


class McpClient:
    def __init__(self, binary: str):
        self.proc = subprocess.Popen(
            [binary, "--mcp"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        )
        self._id = 0

    def send_raw(self, obj: dict) -> None:
        line = (json.dumps(obj, separators=(",", ":")) + "\n").encode("utf-8")
        assert self.proc.stdin is not None
        self.proc.stdin.write(line)
        self.proc.stdin.flush()

    def recv(self, timeout: float = 10.0) -> dict:
        assert self.proc.stdout is not None
        rlist, _, _ = select.select([self.proc.stdout], [], [], timeout)
        assert rlist, "Timed out waiting for MCP stdout"
        raw = self.proc.stdout.readline()
        assert raw and raw.endswith(b"\n"), f"Bad MCP line: {raw!r}"
        return json.loads(raw.decode("utf-8"))

    def rpc(self, method: str, params: dict | None = None) -> dict:
        self._id += 1
        req = {"jsonrpc": "2.0", "id": self._id, "method": method}
        if params is not None:
            req["params"] = params
        self.send_raw(req)
        r = self.recv()
        assert r.get("id") == self._id, r
        return r

    def call_tool(self, name: str, arguments: dict) -> dict:
        r = self.rpc("tools/call", {"name": name, "arguments": arguments})
        assert "result" in r, r
        return r["result"]

    def close(self) -> int:
        if self.proc.stdin and not self.proc.stdin.closed:
            self.proc.stdin.close()
        return self.proc.wait(timeout=5)

    def terminate(self) -> None:
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                self.proc.kill()


def find_ref(snapshot_text: str, role: str, needle: str) -> str:
    for line in snapshot_text.splitlines():
        if f"] {role} " in line and needle in line:
            m = re.match(r"\[(e\d+)\]", line.strip())
            if m:
                return m.group(1)
    raise AssertionError(f"Could not find ref for role={role!r} needle={needle!r} in:\n{snapshot_text}")


def run_mcp_actions_test(binary: str = "./assemblium") -> None:
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _AgentHandler)
    port = srv.server_address[1]
    base = f"http://127.0.0.1:{port}"
    threading.Thread(target=srv.serve_forever, daemon=True).start()

    client = McpClient(binary)
    try:
        # 1. initialize
        init = client.rpc("initialize", {
            "protocolVersion": "2024-11-05",
            "capabilities": {},
            "clientInfo": {"name": "test_mcp_actions", "version": "1.0"},
        })
        assert init["result"]["serverInfo"]["version"] == "0.11.0", init
        client.send_raw({"jsonrpc": "2.0", "method": "notifications/initialized"})

        # 2. tools/list -> verify all 10 tools
        tl = client.rpc("tools/list")
        tool_names = {t["name"] for t in tl["result"]["tools"]}
        expected = {
            "assemblium_fetch",
            "assemblium_links",
            "assemblium_screenshot",
            "assemblium_eval",
            "assemblium_snapshot",
            "assemblium_click",
            "assemblium_type",
            "assemblium_scroll",
            "assemblium_wait",
            "assemblium_navigate",
        }
        assert tool_names == expected, f"Expected 10 tools, got: {tool_names}"

        # 3. assemblium_navigate -> /page1
        nav = client.call_tool("assemblium_navigate", {"url": f"{base}/page1"})
        assert not nav.get("isError"), nav
        nav_obj = json.loads(nav["content"][0]["text"])
        assert nav_obj["status"] == 200 and nav_obj["title"] == "Agent Home", nav_obj
        assert f"{base}/page1" in nav_obj["url"], nav_obj

        # 4. assemblium_snapshot -> verify [e1]..[eN]
        snap_res = client.call_tool("assemblium_snapshot", {})
        assert not snap_res.get("isError"), snap_res
        snap = snap_res["content"][0]["text"]
        ref_input = find_ref(snap, "textbox", "Search query")
        ref_chk = find_ref(snap, "checkbox", "Remember session")
        ref_btn = find_ref(snap, "button", "Run Action")
        ref_link = find_ref(snap, "link", "Next Page")

        # 5. assemblium_type -> enter text into ref_input
        t_res = client.call_tool("assemblium_type", {"ref": ref_input, "text": "assemblium-ai"})
        assert not t_res.get("isError"), t_res

        # Verify value appears in updated snapshot
        snap2 = client.call_tool("assemblium_snapshot", {})["content"][0]["text"]
        assert 'value="assemblium-ai"' in snap2, snap2

        # 6. assemblium_click -> toggle checkbox, then click action button
        c_chk = client.call_tool("assemblium_click", {"ref": ref_chk})
        assert not c_chk.get("isError"), c_chk
        assert "checked" in c_chk["content"][0]["text"], c_chk

        c_btn = client.call_tool("assemblium_click", {"ref": ref_btn})
        assert not c_btn.get("isError"), c_btn

        # 7. assemblium_wait -> ticks JS setTimeout until #async-done appears with text
        w_res = client.call_tool("assemblium_wait", {
            "selector": "#async-done",
            "text": "ASYNC_READY:assemblium-ai",
            "timeout_ms": 2000,
        })
        assert not w_res.get("isError"), w_res

        # 8. assemblium_screenshot with som: true (stateful, no url!)
        shot = client.call_tool("assemblium_screenshot", {"som": True, "width": 800, "height": 600})
        assert not shot.get("isError"), shot
        item = shot["content"][0]
        assert item["type"] == "image" and item["mimeType"] == "image/png", item
        png_bytes = base64.b64decode(item["data"])
        assert png_bytes[:8] == b"\x89PNG\r\n\x1a\n"
        img = Image.open(io.BytesIO(png_bytes)).convert("RGB")
        assert img.size == (800, 600), img.size
        # Verify Set-of-Mark bright red badge pixels (#DC2626 -> R>=210, G<=50, B<=50)
        pixels = img.get_flattened_data() if hasattr(img, "get_flattened_data") else img.getdata()
        red_pixels = sum(1 for r, g, b in pixels if r >= 210 and g <= 50 and b <= 50)
        assert red_pixels >= 200, f"Expected Set-of-Mark red badge pixels, found only {red_pixels}"

        # 9. assemblium_scroll (delta_y & direction)
        sc1 = json.loads(client.call_tool("assemblium_scroll", {"delta_y": 350})["content"][0]["text"])
        assert sc1["scroll_y"] == 350, sc1
        sc2 = json.loads(client.call_tool("assemblium_scroll", {"direction": "top"})["content"][0]["text"])
        assert sc2["scroll_y"] == 0, sc2

        # 10. assemblium_click on link -> navigate to /page2
        c_lnk = client.call_tool("assemblium_click", {"ref": ref_link})
        assert not c_lnk.get("isError"), c_lnk
        assert "Agent Page 2" in c_lnk["content"][0]["text"], c_lnk
        assert "/page2" in c_lnk["content"][0]["text"], c_lnk

        # 11. assemblium_navigate(back) -> returns to /page1
        back = json.loads(client.call_tool("assemblium_navigate", {"action": "back"})["content"][0]["text"])
        assert "/page1" in back["url"] and back["title"] == "Agent Home", back

        fwd = json.loads(client.call_tool("assemblium_navigate", {"action": "forward"})["content"][0]["text"])
        assert "/page2" in fwd["url"] and fwd["title"] == "Agent Page 2", fwd

        rc = client.close()
        assert rc == 0, f"Expected clean exit 0, got {rc}"
        print(
            f"[PASS] Stateful 10-tool MCP agent loop: "
            f"tools=10, refs=[{ref_input},{ref_chk},{ref_btn},{ref_link}], "
            f"wait=OK, som_red_px={red_pixels}, scroll=OK, back/fwd=OK"
        )
    finally:
        client.terminate()
        srv.shutdown()
        srv.server_close()


if __name__ == "__main__":
    run_mcp_actions_test(sys.argv[1] if len(sys.argv) > 1 else "./assemblium")
