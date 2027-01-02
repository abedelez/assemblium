#!/usr/bin/env python3
"""Interactive CDP + Stock Playwright E2E Test Suite for Assemblium v0.11.0.

Part A: Direct WebSocket CDP tests for:
  - Accessibility.getFullAXTree
  - DOM.getBoxModel
  - Input.dispatchMouseEvent (mouseMoved, mousePressed, mouseReleased, mouseWheel)
  - Input.insertText & Input.dispatchKeyEvent (typing + Backspace)
  - Emulation.setDeviceMetricsOverride
  - Network.setCookie / Network.getCookies / Network.deleteCookies
  - Target.createTarget / Target.getTargets / Target.closeTarget

Part B: Real unmodified stock `playwright-core` connectOverCDP tests for:
  - page.fill(), page.keyboard.type(), page.click(), page.locator().textContent()
  - context.addCookies() / context.cookies()
  - context.newPage() / newPage.close()
"""

import base64
import hashlib
import http.server
import io
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import threading
import time
import urllib.request
from PIL import Image


REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PW_NODE_DIR = os.path.join(REPO_ROOT, "build", "pw-node")
PW_PKG_DIR = os.path.join(PW_NODE_DIR, "node_modules", "playwright-core")

PAGE_HTML = """<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <title>Assemblium Interactive CDP</title>
  <style>
    body { background: #ffffff; color: #111827; font-family: sans-serif; padding: 20px; }
    #username { display: block; width: 260px; height: 32px; margin-bottom: 12px; }
    #submit-btn { display: block; width: 120px; height: 34px; background: #2563eb; color: #ffffff; margin-bottom: 12px; }
    .spacer { height: 1400px; }
  </style>
</head>
<body>
  <h1>Agent Interactive Page</h1>
  <input id="username" type="text" placeholder="Username" />
  <input id="agree" type="checkbox" aria-label="Accept terms" />
  <button id="submit-btn" onclick="handleSubmit()">Submit Form</button>
  <a id="next-link" href="/page2">Go Page 2</a>
  <div id="result">pending</div>
  <div class="spacer"></div>
  <script>
    function handleSubmit() {
      var u = document.getElementById("username");
      var v = u ? (u.getAttribute("value") || u.value || "") : "";
      document.getElementById("result").textContent = "HELLO:" + v;
    }
  </script>
</body>
</html>
""".encode("utf-8")

PAGE2_HTML = """<!doctype html>
<html>
<head><meta charset="utf-8"><title>Second Tab</title></head>
<body><h1 id="p2">Page Two Loaded</h1></body>
</html>
""".encode("utf-8")


class _Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = PAGE2_HTML if self.path.startswith("/page2") else PAGE_HTML
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        pass


def pick_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class MinimalCdpWs:
    """Zero-dependency RFC 6455 WebSocket client for direct CDP testing."""

    def __init__(self, host: str, port: int, path: str):
        self.sock = socket.create_connection((host, port), timeout=10)
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            f"Upgrade: websocket\r\n"
            f"Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            f"Sec-WebSocket-Version: 13\r\n\r\n"
        ).encode("ascii")
        self.sock.sendall(req)
        buf = b""
        while b"\r\n\r\n" not in buf:
            chunk = self.sock.recv(4096)
            assert chunk, "EOF during WebSocket handshake"
            buf += chunk
        hdr, self._extra = buf.split(b"\r\n\r\n", 1)
        assert b"101 Switching Protocols" in hdr, hdr
        expected = base64.b64encode(
            hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
        ).decode("ascii")
        assert expected.encode("ascii") in hdr, hdr
        self._id = 0

    def _recv_exact(self, n: int) -> bytes:
        while len(self._extra) < n:
            chunk = self.sock.recv(max(4096, n - len(self._extra)))
            assert chunk, "Unexpected EOF on WebSocket"
            self._extra += chunk
        out, self._extra = self._extra[:n], self._extra[n:]
        return out

    def send_text(self, text: str) -> None:
        payload = text.encode("utf-8")
        mask = os.urandom(4)
        hdr = bytearray([0x81])
        n = len(payload)
        if n < 126:
            hdr.append(0x80 | n)
        elif n < 65536:
            hdr.append(0x80 | 126)
            hdr.extend(struct.pack("!H", n))
        else:
            hdr.append(0x80 | 127)
            hdr.extend(struct.pack("!Q", n))
        hdr.extend(mask)
        masked = bytes(b ^ mask[i & 3] for i, b in enumerate(payload))
        self.sock.sendall(bytes(hdr) + masked)

    def recv_json(self) -> dict:
        while True:
            b0, b1 = self._recv_exact(2)
            opcode = b0 & 0x0F
            length = b1 & 0x7F
            if length == 126:
                length = struct.unpack("!H", self._recv_exact(2))[0]
            elif length == 127:
                length = struct.unpack("!Q", self._recv_exact(8))[0]
            data = self._recv_exact(length)
            if opcode == 1:
                return json.loads(data.decode("utf-8"))

    def call(self, method: str, params: dict | None = None) -> dict:
        self._id += 1
        cid = self._id
        msg = {"id": cid, "method": method}
        if params is not None:
            msg["params"] = params
        self.send_text(json.dumps(msg, separators=(",", ":")))
        while True:
            reply = self.recv_json()
            if reply.get("id") == cid:
                assert "error" not in reply, f"CDP error for {method}: {reply}"
                return reply["result"]

    def close(self) -> None:
        self.sock.close()


def wait_cdp_version(cdp_port: int) -> dict:
    for _ in range(80):
        try:
            with urllib.request.urlopen(
                f"http://127.0.0.1:{cdp_port}/json/version", timeout=1
            ) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except Exception:
            time.sleep(0.05)
    raise RuntimeError("Assemblium CDP server did not start")


def run_direct_cdp_tests(binary: str, http_port: int) -> None:
    cdp_port = pick_free_port()
    proc = subprocess.Popen(
        [
            binary,
            "--headless",
            f"--remote-debugging-port={cdp_port}",
            "--width", "800",
            "--height", "600",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    try:
        ver = wait_cdp_version(cdp_port)
        assert "Assemblium/0.11.0" in ver.get("Browser", ""), ver

        ws = MinimalCdpWs("127.0.0.1", cdp_port, "/devtools/page/1")
        try:
            # 1. Navigate to test page
            ws.call("Page.navigate", {"url": f"http://127.0.0.1:{http_port}/"})

            # 2. Accessibility.getFullAXTree
            ax = ws.call("Accessibility.getFullAXTree")
            nodes = ax.get("nodes", [])
            roles = [n["role"]["value"] for n in nodes]
            assert "textbox" in roles, nodes
            assert "checkbox" in roles, nodes
            assert "button" in roles, nodes
            assert "link" in roles, nodes
            names = [n["name"]["value"] for n in nodes]
            assert any("Username" in s for s in names), names
            assert any("Submit Form" in s for s in names), names

            # 3. DOM.querySelector + DOM.getBoxModel
            inp_q = ws.call("DOM.querySelector", {"selector": "#username"})
            btn_q = ws.call("DOM.querySelector", {"selector": "#submit-btn"})
            assert inp_q["nodeId"] > 0 and btn_q["nodeId"] > 0, (inp_q, btn_q)

            inp_box = ws.call("DOM.getBoxModel", {"nodeId": inp_q["nodeId"]})["model"]
            btn_box = ws.call("DOM.getBoxModel", {"nodeId": btn_q["nodeId"]})["model"]
            assert len(inp_box["content"]) == 8 and inp_box["width"] > 0 and inp_box["height"] > 0, inp_box
            assert len(btn_box["content"]) == 8 and btn_box["width"] > 0 and btn_box["height"] > 0, btn_box

            # 4. Input.dispatchMouseEvent (focus #username) + Input.insertText + Backspace + click #submit-btn
            ix = inp_box["content"][0] + inp_box["width"] // 2
            iy = inp_box["content"][1] + inp_box["height"] // 2
            ws.call("Input.dispatchMouseEvent", {"type": "mouseMoved", "x": ix, "y": iy})
            ws.call("Input.dispatchMouseEvent", {"type": "mousePressed", "x": ix, "y": iy, "button": "left", "clickCount": 1})
            ws.call("Input.dispatchMouseEvent", {"type": "mouseReleased", "x": ix, "y": iy, "button": "left", "clickCount": 1})

            ws.call("Input.insertText", {"text": "bobX"})
            ws.call("Input.dispatchKeyEvent", {"type": "keyDown", "key": "Backspace"})
            ws.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": "Backspace"})
            ws.call("Input.dispatchKeyEvent", {"type": "keyDown", "key": "9", "text": "9"})
            ws.call("Input.dispatchKeyEvent", {"type": "keyUp", "key": "9"})

            bx = btn_box["content"][0] + btn_box["width"] // 2
            by = btn_box["content"][1] + btn_box["height"] // 2
            ws.call("Input.dispatchMouseEvent", {"type": "mousePressed", "x": bx, "y": by, "button": "left", "clickCount": 1})
            ws.call("Input.dispatchMouseEvent", {"type": "mouseReleased", "x": bx, "y": by, "button": "left", "clickCount": 1})

            ev = ws.call("Runtime.evaluate", {"expression": 'document.getElementById("result").textContent', "returnByValue": True})
            assert ev["result"]["value"] == "HELLO:bob9", ev

            # 5. Input.dispatchMouseEvent mouseWheel
            ws.call("Input.dispatchMouseEvent", {"type": "mouseWheel", "x": 100, "y": 100, "deltaX": 0, "deltaY": 200})

            # 6. Emulation.setDeviceMetricsOverride -> verify screenshot dimensions
            ws.call("Emulation.setDeviceMetricsOverride", {"width": 1024, "height": 768, "deviceScaleFactor": 1, "mobile": False})
            met = ws.call("Page.getLayoutMetrics")
            assert met["layoutViewport"]["clientWidth"] == 1024, met
            assert met["layoutViewport"]["clientHeight"] == 768, met
            shot = ws.call("Page.captureScreenshot")
            img = Image.open(io.BytesIO(base64.b64decode(shot["data"])))
            assert img.size == (1024, 768), img.size

            # 7. Network.setCookie / getCookies / deleteCookies
            set_res = ws.call("Network.setCookie", {
                "name": "session_id",
                "value": "tok_abc123",
                "domain": "127.0.0.1",
                "path": "/",
            })
            assert set_res.get("success") is True, set_res
            ck = ws.call("Network.getCookies")["cookies"]
            assert any(c["name"] == "session_id" and c["value"] == "tok_abc123" for c in ck), ck

            ws.call("Network.deleteCookies", {"name": "session_id", "domain": "127.0.0.1"})
            ck2 = ws.call("Network.getCookies")["cookies"]
            assert not any(c["name"] == "session_id" for c in ck2), ck2

            # 8. Target.createTarget / getTargets / closeTarget
            created = ws.call("Target.createTarget", {"url": f"http://127.0.0.1:{http_port}/page2"})
            tid = created["targetId"]
            assert tid.startswith("page-"), created
            tgts = ws.call("Target.getTargets")["targetInfos"]
            assert any(t["targetId"] == tid for t in tgts), tgts
            assert len(tgts) >= 2, tgts

            closed = ws.call("Target.closeTarget", {"targetId": tid})
            assert closed.get("success") is True, closed
            tgts_after = ws.call("Target.getTargets")["targetInfos"]
            assert not any(t["targetId"] == tid for t in tgts_after), tgts_after

            print("[PASS] Direct CDP interactive suite (AXTree, BoxModel, Mouse, Keyboard, Emulation, Cookies, Targets)")
        finally:
            ws.close()
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()


def run_playwright_interactive_tests(binary: str, http_port: int) -> None:
    node = shutil.which("node")
    if not node or not os.path.isdir(PW_PKG_DIR):
        print("[SKIP] Stock playwright-core not installed in build/pw-node")
        return

    cdp_port = pick_free_port()
    proc = subprocess.Popen(
        [
            binary,
            "--headless",
            f"--remote-debugging-port={cdp_port}",
            "--width", "800",
            "--height", "600",
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    try:
        wait_cdp_version(cdp_port)
        pw_script = f"""
const {{ chromium }} = require({json.dumps(PW_PKG_DIR)});
(async () => {{
  const browser = await chromium.connectOverCDP("http://127.0.0.1:{cdp_port}");
  const context = browser.contexts()[0];
  const page = context.pages()[0];

  await page.goto("http://127.0.0.1:{http_port}/", {{ timeout: 10000 }});
  await page.fill("#username", "alice");
  await page.keyboard.type("_42");
  await page.click("#submit-btn");
  const resultText = await page.locator("#result").textContent();

  await context.addCookies([{{
    name: "pw_cookie",
    value: "val99",
    url: "http://127.0.0.1:{http_port}/",
  }}]);
  const cookies = await context.cookies();

  const p2 = await context.newPage();
  await p2.goto("http://127.0.0.1:{http_port}/page2", {{ timeout: 10000 }});
  const p2Title = await p2.title();
  await p2.close();

  await browser.close();
  process.stdout.write(JSON.stringify({{ resultText, cookies, p2Title }}));
}})().catch((err) => {{
  console.error(err);
  process.exit(1);
}});
"""
        res = subprocess.run([node, "-e", pw_script], timeout=25, capture_output=True, text=True)
        if res.returncode != 0:
            raise AssertionError(f"Playwright interactive test failed:\nSTDOUT:{res.stdout}\nSTDERR:{res.stderr}")
        out = json.loads(res.stdout)
        assert out["resultText"] == "HELLO:alice_42", out
        assert any(c["name"] == "pw_cookie" and c["value"] == "val99" for c in out["cookies"]), out["cookies"]
        assert out["p2Title"] == "Second Tab", out
        print(f"[PASS] Stock Playwright interactive E2E: fill+type+click={out['resultText']!r}, cookies={len(out['cookies'])}, newPage={out['p2Title']!r}")
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()


def main() -> None:
    binary = sys.argv[1] if len(sys.argv) > 1 else "./assemblium"
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
    http_port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        run_direct_cdp_tests(binary, http_port)
        run_playwright_interactive_tests(binary, http_port)
    finally:
        srv.shutdown()
        srv.server_close()


if __name__ == "__main__":
    main()
