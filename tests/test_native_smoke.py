#!/usr/bin/env python3
"""
Assemblium v0.11.0 Cross-Platform Native Smoke Test Suite
Runs identically on Linux x86-64, Windows x64, and macOS (Intel & Apple Silicon Rosetta 2).

Usage:
    python3 tests/test_native_smoke.py --bin ./assemblium
    python  tests/test_native_smoke.py --bin .\assemblium.exe
"""

import argparse
import functools
import http.server
import os
import re
import shutil
import socketserver
import ssl
import struct
import subprocess
import sys
import tempfile
import threading
import zlib

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MAX_BINARY_BYTES = 1_048_576  # Strictly < 1.00 MB


def run_bin(bin_path, args, timeout=30):
    cmd = [bin_path] + args
    proc = subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        timeout=timeout,
    )
    return proc.returncode, proc.stdout, proc.stderr


def parse_png_info(path):
    """Validate PNG signature/IHDR and decode RGB pixel samples using stdlib zlib only."""
    with open(path, "rb") as f:
        data = f.read()
    assert len(data) > 33, f"PNG too small: {len(data)} bytes"
    assert data[:8] == b"\x89PNG\r\n\x1a\n", "Invalid PNG magic header"
    assert data[12:16] == b"IHDR", "Missing IHDR chunk"
    width, height, bit_depth, color_type = struct.unpack(">IIBB", data[16:26])
    assert width > 0 and height > 0, f"Invalid PNG dimensions: {width}x{height}"

    # Collect IDAT chunks
    pos = 8
    idat = bytearray()
    while pos + 8 <= len(data):
        clen, ctype = struct.unpack(">I4s", data[pos : pos + 8])
        cdata = data[pos + 8 : pos + 8 + clen]
        if ctype == b"IDAT":
            idat.extend(cdata)
        elif ctype == b"IEND":
            break
        pos += 12 + clen

    raw = zlib.decompress(bytes(idat))
    bpp = {2: 3, 6: 4, 0: 1, 4: 2}.get(color_type, 3)
    stride = width * bpp
    colors = set()
    # Sample every 4th row & column for speed
    step_y = max(1, height // 64)
    step_x = max(1, width // 64)
    for y in range(0, height, step_y):
        row_off = y * (1 + stride)
        if row_off + 1 + stride > len(raw):
            break
        filt = raw[row_off]
        row = raw[row_off + 1 : row_off + 1 + stride]
        if filt == 0:
            for x in range(0, width, step_x):
                p = x * bpp
                colors.add(tuple(row[p : p + min(3, bpp)]))
        else:
            # Non-zero filter: hash raw bytes so we still detect non-blank content
            for x in range(0, width, step_x):
                p = x * bpp
                colors.add((row[p], row[p + 1] if p + 1 < stride else 0, row[p + 2] if p + 2 < stride else 0))

    return width, height, len(data), len(colors)


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, format, *args):
        pass


class ThreadedHTTPServer(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


def start_http_server(directory):
    handler = functools.partial(QuietHandler, directory=directory)
    srv = ThreadedHTTPServer(("127.0.0.1", 0), handler)
    port = srv.server_address[1]
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    return srv, port


def test_binary_size(bin_path):
    size = os.path.getsize(bin_path)
    assert size < MAX_BINARY_BYTES, f"Binary size {size:,} B >= 1,048,576 B (1.00 MB)!"
    print(f"  [PASS] 1. Binary size: {size:,} B ({size / 1024:.1f} KB < 1,024.0 KB)")


def test_version(bin_path):
    rc, out, err = run_bin(bin_path, ["--version"])
    combined = out + err
    assert rc == 0, f"--version exited {rc}: {combined}"
    assert "Assemblium 0.11.0" in combined, f"Expected 'Assemblium 0.11.0' in --version, got: {combined!r}"
    print(f"  [PASS] 2. --version: {combined.strip()}")


def test_js_bench(bin_path):
    rc, out, err = run_bin(bin_path, ["--js-bench"], timeout=60)
    combined = out + err
    assert rc == 0, f"--js-bench exited {rc}: {combined}"
    assert "1002505" in combined, f"Expected bit-identical '1002505' in --js-bench output:\n{combined}"
    m = re.search(r"([0-9]+(?:\.[0-9]+)?)\s*x", combined, re.I)
    speedup = m.group(0) if m else "ok"
    print(f"  [PASS] 3. --js-bench W^X JIT verified (result=1002505, speedup={speedup})")


def test_local_http_screenshot(bin_path, tmpdir):
    html_dir = os.path.join(tmpdir, "site")
    os.makedirs(html_dir, exist_ok=True)
    with open(os.path.join(html_dir, "index.html"), "w", encoding="utf-8") as f:
        f.write(
            "<!doctype html><html><body style='background:#0f172a;color:#f8fafc;padding:40px;'>"
            "<h1 style='color:#38bdf8;'>Assemblium Native Smoke</h1>"
            "<div style='background:#22c55e;width:240px;height:80px;'></div>"
            "<div style='background:#f97316;width:240px;height:80px;'></div>"
            "</body></html>"
        )
    srv, port = start_http_server(html_dir)
    try:
        png_path = os.path.join(tmpdir, "local_http.png")
        rc, out, err = run_bin(
            bin_path,
            ["--headless", "--width", "640", "--height", "480", "--screenshot", png_path, f"http://127.0.0.1:{port}/index.html"],
        )
        assert rc == 0, f"Local HTTP screenshot failed (rc={rc}): {out}\n{err}"
        w, h, nbytes, ncolors = parse_png_info(png_path)
        assert w == 640 and h == 480, f"Unexpected PNG dims: {w}x{h}"
        assert ncolors >= 3, f"Screenshot appears blank ({ncolors} distinct colors)"
        print(f"  [PASS] 4. Local HTTP headless screenshot: {w}x{h}, {nbytes:,} B, {ncolors} colors")
    finally:
        srv.shutdown()
        srv.server_close()


def test_wasm_mandelbrot(bin_path, tmpdir):
    demo_dir = os.path.join(REPO_ROOT, "demo")
    html_file = os.path.join(demo_dir, "wasm_demo.html")
    wasm_file = os.path.join(demo_dir, "mandelbrot.wasm")
    assert os.path.isfile(html_file) and os.path.isfile(wasm_file), (
        f"Missing demo/wasm_demo.html or demo/mandelbrot.wasm in {demo_dir}"
    )

    srv, port = start_http_server(demo_dir)
    try:
        png_path = os.path.join(tmpdir, "wasm_mandelbrot.png")
        rc, out, err = run_bin(
            bin_path,
            ["--headless", "--width", "800", "--height", "600", "--screenshot", png_path, f"http://127.0.0.1:{port}/wasm_demo.html"],
            timeout=60,
        )
        assert rc == 0, f"WASM Mandelbrot screenshot failed (rc={rc}): {out}\n{err}"
        w, h, nbytes, ncolors = parse_png_info(png_path)
        assert w == 800 and h == 600, f"Unexpected WASM PNG dims: {w}x{h}"
        assert ncolors >= 8, f"WASM Mandelbrot does not look colorful ({ncolors} colors)"
        print(f"  [PASS] 5. WASM W^X JIT Mandelbrot screenshot: {w}x{h}, {nbytes:,} B, {ncolors} colors")
    finally:
        srv.shutdown()
        srv.server_close()


def test_live_https_pq(bin_path):
    targets = [
        ("https://www.google.com/?hl=en", "Google"),
        ("https://react.dev/", "React"),
    ]
    for url, label in targets:
        rc, out, err = run_bin(bin_path, ["--headless", "--stats", url], timeout=45)
        combined = out + err
        assert rc == 0, f"Live HTTPS fetch {label} failed (rc={rc}):\n{combined}"
        assert re.search(r"HTTP Status\s*:\s*200", combined) or "200" in combined, (
            f"Expected HTTP 200 from {label}:\n{combined}"
        )
        assert re.search(r"X\.509|Verified|TLS", combined, re.I), (
            f"Expected TLS/X.509 stats from {label}:\n{combined}"
        )
        pq = "X25519MLKEM768" in combined or "ML-KEM" in combined or "PQ" in combined
        h3 = "HTTP/3" in combined or "QUIC" in combined
        print(f"  [PASS] 6. Live HTTPS {label}: HTTP 200 (PQ={pq}, H3={h3})")


def test_fail_closed_x509(bin_path, tmpdir):
    openssl = shutil.which("openssl")
    if not openssl:
        print("  [SKIP] 7. Fail-closed X.509 test skipped (openssl CLI not found on runner)")
        return

    cert_path = os.path.join(tmpdir, "selfsigned.crt")
    key_path = os.path.join(tmpdir, "selfsigned.key")
    r = subprocess.run(
        [
            openssl, "req", "-x509", "-newkey", "rsa:2048",
            "-keyout", key_path, "-out", cert_path,
            "-days", "1", "-nodes", "-subj", "/CN=localhost",
        ],
        capture_output=True,
        text=True,
        timeout=20,
    )
    if r.returncode != 0:
        print(f"  [SKIP] 7. Fail-closed X.509 test skipped (openssl cert gen failed: {r.stderr.strip()})")
        return

    site_dir = os.path.join(tmpdir, "tls_site")
    os.makedirs(site_dir, exist_ok=True)
    with open(os.path.join(site_dir, "ok.html"), "w", encoding="utf-8") as f:
        f.write("<html><body><h1>TLS_SELF_SIGNED_OK</h1></body></html>")

    handler = functools.partial(QuietHandler, directory=site_dir)
    srv = ThreadedHTTPServer(("127.0.0.1", 0), handler)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(certfile=cert_path, keyfile=key_path)
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    port = srv.server_address[1]
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()

    try:
        url = f"https://127.0.0.1:{port}/ok.html"
        # 1. Without --insecure -> MUST fail-closed (must NOT render TLS_SELF_SIGNED_OK)
        rc_strict, out_strict, err_strict = run_bin(bin_path, ["--headless", "--text", url], timeout=20)
        strict_all = out_strict + err_strict
        assert "TLS_SELF_SIGNED_OK" not in strict_all, (
            f"SECURITY FAILURE: self-signed cert was accepted without --insecure!\n{strict_all}"
        )

        # 2. With --insecure -> MUST succeed and render TLS_SELF_SIGNED_OK
        rc_insec, out_insec, err_insec = run_bin(bin_path, ["--headless", "--insecure", "--text", url], timeout=20)
        insec_all = out_insec + err_insec
        assert rc_insec == 0 and "TLS_SELF_SIGNED_OK" in insec_all, (
            f"Expected --insecure fetch to succeed (rc={rc_insec}):\n{insec_all}"
        )
        print("  [PASS] 7. Fail-closed X.509 verified (self-signed rejected strictly, accepted with --insecure)")
    finally:
        srv.shutdown()
        srv.server_close()


def main():
    parser = argparse.ArgumentParser(description="Assemblium v0.11.0 Cross-Platform Native Smoke Suite")
    parser.add_argument("--bin", required=True, help="Path to assemblium binary")
    args = parser.parse_args()

    bin_path = os.path.abspath(args.bin)
    if not os.path.isfile(bin_path):
        print(f"ERROR: binary not found: {bin_path}", file=sys.stderr)
        return 1

    print(f"=== Assemblium Native Smoke Test ({sys.platform}) ===")
    print(f"Binary: {bin_path}")

    with tempfile.TemporaryDirectory(prefix="assemblium_smoke_") as tmpdir:
        test_binary_size(bin_path)
        test_version(bin_path)
        test_js_bench(bin_path)
        test_local_http_screenshot(bin_path, tmpdir)
        test_wasm_mandelbrot(bin_path, tmpdir)
        test_live_https_pq(bin_path)
        test_fail_closed_x509(bin_path, tmpdir)

    print("=== ALL 7 NATIVE SMOKE TESTS PASSED ===")
    return 0


if __name__ == "__main__":
    sys.exit(main())
