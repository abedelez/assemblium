#!/usr/bin/env python3
"""Real unmodified stock Playwright connectOverCDP end-to-end test for Assemblium.

Uses stock `playwright-core` (installed into gitignored `build/pw-node/` with
PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 — zero Chromium binaries downloaded) and
connects directly to `./assemblium --headless --remote-debugging-port=<port>`
via `chromium.connectOverCDP("http://127.0.0.1:<port>")`.
"""

import base64
import http.server
import io
import json
import os
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.request
from PIL import Image


REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PW_NODE_DIR = os.path.join(REPO_ROOT, "build", "pw-node")
PW_PKG_DIR = os.path.join(PW_NODE_DIR, "node_modules", "playwright-core")

TEST_TITLE = "Assemblium Playwright E2E"
TEST_HTML = f"""<!doctype html>
<html>
<head>
  <meta charset="utf-8">
  <title>{TEST_TITLE}</title>
  <style>
    body {{ background: #0d1117; color: #e6edf3; font-family: sans-serif; padding: 24px; }}
    h1 {{ color: #58a6ff; }}
    .card {{ background: #161b22; border: 2px solid #30363d; padding: 16px; }}
  </style>
</head>
<body>
  <div class="card">
    <h1 id="headline">Assemblium v0.11.0 Stock Playwright</h1>
    <p id="status">Pure x86-64 NASM Assembly Browser connected via CDP.</p>
  </div>
</body>
</html>
""".encode("utf-8")


def pick_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def ensure_playwright_core() -> str:
    """Install stock playwright-core into gitignored build/pw-node if absent."""
    if os.path.isdir(PW_PKG_DIR):
        return PW_PKG_DIR
    npm = shutil.which("npm")
    if not npm:
        raise RuntimeError("npm is required to install stock playwright-core")
    os.makedirs(PW_NODE_DIR, exist_ok=True)
    env = os.environ.copy()
    env["PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD"] = "1"
    subprocess.run(
        [npm, "install", "--prefix", PW_NODE_DIR, "playwright-core"],
        env=env,
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    assert os.path.isdir(PW_PKG_DIR), f"playwright-core missing in {PW_PKG_DIR}"
    return PW_PKG_DIR


class _TestHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(TEST_HTML)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(TEST_HTML)

    def log_message(self, fmt, *args):
        pass


def run_playwright_test(binary: str = "./assemblium") -> None:
    node = shutil.which("node")
    if not node:
        raise RuntimeError("node is required to run stock playwright-core test")
    pw_pkg = ensure_playwright_core()

    # Start local HTTP test server
    http_server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _TestHandler)
    http_port = http_server.server_address[1]
    http_thread = threading.Thread(target=http_server.serve_forever, daemon=True)
    http_thread.start()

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
        # Wait for Assemblium CDP HTTP endpoint to listen
        ver = None
        for _ in range(60):
            try:
                with urllib.request.urlopen(
                    f"http://127.0.0.1:{cdp_port}/json/version", timeout=1
                ) as resp:
                    ver = json.loads(resp.read().decode("utf-8"))
                    break
            except Exception:
                time.sleep(0.05)
        assert ver is not None, "Assemblium CDP server did not start"
        assert "Assemblium/0.11.0" in ver.get("Browser", ""), ver
        assert "/devtools/browser/1" in ver.get("webSocketDebuggerUrl", ""), ver

        # Run unmodified stock playwright-core connectOverCDP workflow
        pw_script = f"""
const {{ chromium }} = require({json.dumps(pw_pkg)});
(async () => {{
  const browser = await chromium.connectOverCDP("http://127.0.0.1:{cdp_port}");
  const contexts = browser.contexts();
  if (!contexts.length) throw new Error("No browser contexts");
  const pages = contexts[0].pages();
  if (!pages.length) throw new Error("No page targets");
  const page = pages[0];

  await page.goto("http://127.0.0.1:{http_port}/", {{ timeout: 10000 }});
  const title = await page.title();
  const evalVal = await page.evaluate("21 * 2");
  const evalFnVal = await page.evaluate(() => 21 * 2);
  const shotBuf = await page.screenshot();
  await browser.close();

  process.stdout.write(JSON.stringify({{
    title,
    evalVal,
    evalType: typeof evalVal,
    evalFnVal,
    pngB64: shotBuf.toString("base64"),
  }}));
}})().catch((err) => {{
  console.error(err);
  process.exit(1);
}});
"""
        res = subprocess.run(
            [node, "-e", pw_script],
            timeout=20,
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            raise AssertionError(
                f"Stock Playwright failed (rc={res.returncode}):\n"
                f"STDOUT: {res.stdout}\nSTDERR: {res.stderr}"
            )

        out = json.loads(res.stdout)
        assert out["title"] == TEST_TITLE, f"Unexpected title: {out['title']!r}"
        assert out["evalVal"] == 42 and out["evalType"] == "number", (
            f"Unexpected evaluate('21 * 2'): {out['evalVal']!r} ({out['evalType']})"
        )
        assert out["evalFnVal"] == 42, f"Unexpected evaluate(() => 21 * 2): {out['evalFnVal']!r}"

        png_bytes = base64.b64decode(out["pngB64"])
        assert png_bytes[:8] == b"\x89PNG\r\n\x1a\n", "Invalid PNG signature"
        img = Image.open(io.BytesIO(png_bytes))
        assert img.size == (800, 600), f"Unexpected screenshot dimensions: {img.size}"

        # Verify screenshot is non-blank (contains multiple distinct pixel colors)
        extrema = img.convert("RGB").getextrema()
        assert any(lo != hi for lo, hi in extrema), f"Blank screenshot: {extrema}"

        print(
            f"[PASS] Stock Playwright connectOverCDP E2E: "
            f"goto=OK, title={out['title']!r}, evaluate('21 * 2')={out['evalVal']}, "
            f"screenshot={len(png_bytes)}B {img.size[0]}x{img.size[1]} PNG"
        )
    finally:
        http_server.shutdown()
        http_server.server_close()
        proc.terminate()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()


if __name__ == "__main__":
    run_playwright_test(sys.argv[1] if len(sys.argv) > 1 else "./assemblium")
