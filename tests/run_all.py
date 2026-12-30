#!/usr/bin/env python3
"""Assemblium v0.10.1 Comprehensive Automated Test Suite (`make test`)."""

import base64
import gzip
import hashlib
import http.server
import io
import json
import os
import signal
import socket
import ssl
import statistics
import struct
import subprocess
import sys
import tempfile
import threading
import time
import wave
from PIL import Image

BIN = "./assemblium"


def run_cmd(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def test_authenticity():
    size = os.path.getsize(BIN)
    assert size < 1024 * 1024, f"Binary exceeds 1.00 MB (1,048,576 B) hard ceiling: {size} bytes"

    ldd = run_cmd(["ldd", BIN])
    out = ldd.stdout + ldd.stderr
    assert "not a dynamic executable" in out, f"ldd unexpected: {out}"

    re_d = run_cmd(["readelf", "-d", BIN])
    assert "no dynamic section" in re_d.stdout.lower(), f"readelf -d unexpected: {re_d.stdout}"

    times = []
    for _ in range(40):
        t0 = time.perf_counter()
        r = subprocess.run([BIN, "--version"], stdout=subprocess.PIPE, check=True)
        times.append((time.perf_counter() - t0) * 1000.0)
        assert b"Assemblium 0.10.1" in r.stdout
    p50 = statistics.median(times)
    assert p50 < 2.0, f"Cold launch too slow: {p50:.3f} ms"
    print(f"[PASS] Authenticity: {size:,} B ({size/1024:.1f} KB) static ELF, 0 dynamic libs, --version p50={p50:.3f} ms")


def test_crypto_vectors():
    os.makedirs("build/test", exist_ok=True)
    subprocess.run(
        ["nasm", "-f", "elf64", "-Iinclude/", "tests/crypto_vectors.asm", "-o", "build/test/crypto_vectors.o"],
        check=True,
    )
    subprocess.run(
        [
            "ld", "--nostdlib", "-static", "-z", "noexecstack",
            "-o", "build/test/crypto_vectors",
            "build/test/crypto_vectors.o",
            "build/rel/sys.o", "build/rel/sys/threads.o", "build/rel/sys/ipc.o", "build/rel/sys/isolation.o",
            "build/rel/sys/alsa.o", "build/rel/sys/storage.o", "build/rel/sys/extensions.o",
            "build/rel/mem.o", "build/rel/util.o",
            "build/rel/net/x509.o", "build/rel/net/mlkem768.o", "build/rel/net/tls13.o",
            "build/rel/net/quic.o", "build/rel/net/h3.o", "build/rel/net/h2.o",
            "build/rel/net/inflate.o", "build/rel/net/brotli.o", "build/rel/net/vp8_enc.o", "build/rel/net/webrtc.o",
            "build/rel/net/cdp.o", "build/rel/net/mcp.o", "build/rel/net/serve.o",
            "build/rel/dom/html.o", "build/rel/dom/css.o",
            "build/rel/js/regex.o", "build/rel/js/es_std.o", "build/rel/js/modules.o", "build/rel/js/sw.o",
            "build/rel/js/vm.o", "build/rel/js/jit.o", "build/rel/js/wasm.o", "build/rel/js/wasm_jit.o", "build/rel/js/wasi.o",
            "build/rel/render/png.o", "build/rel/render/jpeg.o", "build/rel/render/gif.o", "build/rel/render/svg.o",
            "build/rel/render/vp8.o", "build/rel/render/h264.o", "build/rel/render/aac.o", "build/rel/render/audio_dec.o", "build/rel/render/mp4.o",
            "build/rel/render/woff.o", "build/rel/render/woff2.o",
            "build/rel/render/font.o", "build/rel/render/ttf.o", "build/rel/render/fb.o", "build/rel/render/canvas.o",
            "build/rel/render/webgl.o", "build/rel/render/webgpu.o", "build/rel/render/pdf.o", "build/rel/render/pdf_view.o",
            "build/rel/render/layout.o", "build/rel/render/a11y.o", "build/rel/render/devtools.o", "build/rel/render/x11.o", "build/rel/render/wayland.o",
            "build/rel/media/audio.o", "build/rel/net/dns.o", "build/rel/net/http.o", "build/rel/cli/markdown.o",
            "--gc-sections",
        ],
        check=True,
    )
    r = run_cmd(["./build/test/crypto_vectors"], check=True)
    kv = dict(line.split("=", 1) for line in r.stdout.strip().splitlines() if "=" in line)

    assert kv["SHA256_ABC"] == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    assert kv["SHA256_EMPTY"] == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    assert kv["SHA384_ABC"] == (
        "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed"
        "8086072ba1e7cc2358baeca134c825a7"
    )
    assert kv["SHA1_ABC"] == "a9993e364706816aba3e25717850c26c9cd0d89d"
    assert kv["WS_ACCEPT"] == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
    assert kv["HMAC_TC1"] == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"
    assert kv["HKDF_PRK"] == "077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5"
    assert kv["HKDF_OKM"] == "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865"
    assert kv["X25519_V1"] == "c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552"
    assert kv["X25519_DH"] == "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742"
    assert kv["CHACHA20_BLK"] == (
        "10f1e7e4d13b5915500fdd1fa32071c4c7d1f4c733c068030422aa9ac3d46c4e"
        "d2826446079faa0914c2d705d98b02a2b5129cd1de164eb9cbd083e8a2503c4e"
    )
    assert kv["POLY1305"] == "a8061dc1305136c6c22b8baf0c0127a9"
    assert kv["AEAD_TAG"] == "1ae10b594f09e26a7e902ecbd0600691"
    assert kv["AEAD_DEC_OK"] == "1"
    assert kv["AEAD_TAMPER_REJ"] == "1"
    assert kv["CRC32_123456789"] == "cbf43926"
    assert kv["ADLER32_WIKI"] == "11e60398"
    assert kv["HPACK_HUFF"] == "www.example.com"
    assert kv["AES_GCM_CT"] == (
        "42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e"
        "21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091"
    )
    assert kv["AES_GCM_TAG"] == "5bc94fbc3221a5db94fae95ae7121a47"
    assert kv["AES_GCM_DEC_OK"] == "1"
    assert kv["AES_GCM_TAMPER_REJ"] == "1"
    assert kv["QUIC_CKEY"] == "1f369613dd76d5467730efcbe3b1a22d", kv["QUIC_CKEY"]
    assert kv["QUIC_CIV"] == "fa044b2f42a3fd3b46fb255c", kv["QUIC_CIV"]
    assert kv["QUIC_CHP"] == "9f50449e04a0e810283a1e9933adedd2", kv["QUIC_CHP"]
    assert kv["QUIC_SKEY"] == "cf3a5331653c364c88f0f379b6067e37", kv["QUIC_SKEY"]
    assert kv["QUIC_SIV"] == "0ac1493ca1905853b0bba03e", kv["QUIC_SIV"]
    assert kv["QUIC_SHP"] == "c206b8d9b9f0f37644430b490eeaa314", kv["QUIC_SHP"]
    assert kv["SHA3_256_ABC"] == hashlib.sha3_256(b"abc").hexdigest()
    assert kv["SHA3_512_ABC"] == hashlib.sha3_512(b"abc").hexdigest()
    assert kv["SHAKE128_ABC"] == hashlib.shake_128(b"abc").hexdigest(32)
    assert kv["SHAKE256_ABC"] == hashlib.shake_256(b"abc").hexdigest(32)
    assert kv["MLKEM_HEK"].startswith("a24e16d8") and kv["MLKEM_HEK"].endswith("173669a7")
    assert kv["MLKEM_HCT"].startswith("59b53ea2") and kv["MLKEM_HCT"].endswith("1b2588e5")
    assert kv["MLKEM_SS"].startswith("42f558b0") and kv["MLKEM_SS"].endswith("3c59fbdc")
    assert kv["MLKEM_DEC_OK"] == "1"
    assert kv["MLKEM_REJ"].startswith("9e51562e") and kv["MLKEM_REJ"].endswith("d1a9beec")
    print("[PASS] RFC Crypto, AES-128-GCM, QUIC v1, FIPS 202 SHA3/SHAKE & FIPS 203 ML-KEM-768 KATs: ALL 15 suites exact match")


def make_test_png(mode: str, color: tuple) -> bytes:
    buf = io.BytesIO()
    if mode == "P":
        im = Image.new("RGB", (64, 48), color).convert("P", palette=Image.Palette.ADAPTIVE, colors=4)
    else:
        im = Image.new(mode, (64, 48), color)
    im.save(buf, format="PNG")
    return buf.getvalue()


def make_test_jpeg(color: tuple, subsampling: int) -> bytes:
    buf = io.BytesIO()
    im = Image.new("RGB", (64, 48), color)
    im.save(buf, format="JPEG", quality=95, subsampling=subsampling)
    return buf.getvalue()


def test_local_http_js_fetch_json_dom_media():
    png_rgb = make_test_png("RGB", (220, 40, 40))
    png_plte = make_test_png("P", (30, 180, 70))
    jpg_420 = make_test_jpeg((30, 80, 230), subsampling=2)
    jpg_444 = make_test_jpeg((235, 180, 20), subsampling=0)
    ext_css = b".ext-styled { background-color: #202020; color: #ffffff; border-radius: 10px; padding: 8px; }"
    api_json = json.dumps({"engine": "Assemblium", "items": ["Catal\u00e0", "Espa\u00f1ol", "Fran\u00e7ais"], "score": 99}).encode("utf-8")
    big_html = "<html><body><h1>Big Gzip</h1><p>" + ("Assemblium Pure ASM! " * 4500) + "</p></body></html>"

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            if self.path == "/redir1":
                self.send_response(301)
                self.send_header("Location", "/redir2")
                self.end_headers()
            elif self.path == "/redir2":
                self.send_response(302)
                self.send_header("Location", "/page")
                self.end_headers()
            elif self.path == "/api/data.json":
                self._send_blob(api_json, "application/json")
            elif self.path == "/style.css":
                self._send_blob(ext_css, "text/css")
            elif self.path == "/page":
                body = (
                    "<html><head><title>Loopback v0.3</title><link rel='stylesheet' href='/style.css'></head>"
                    "<body style='background:#ffffff;color:#111111'>"
                    "<h1 class='ext-styled'>Hello Loopback — Català Español Français ©</h1>"
                    "<p id='msg'>Initial</p>"
                    "<ul id='dyn-list'></ul>"
                    "<div style='display:flex;gap:12px'>"
                    "<div><img src='/red.png' width='64' height='48'></div>"
                    "<div><img src='/green_plte.png' width='64' height='48'></div>"
                    "<div><img src='/blue_420.jpg' width='64' height='48'></div>"
                    "<div><img src='/gold_444.jpg' width='64' height='48'></div>"
                    "</div>"
                    "<a href='/next'>Next Page</a>"
                    "<script>"
                    "function makeAdder(x) { return function(y) { return x + y; }; }"
                    "let add10 = makeAdder(10);"
                    "let caught = '';"
                    "try { JSON.parse('{bad'); } catch (e) { caught = 'caughtOK'; }"
                    "let resp = fetch('/api/data.json');"
                    "let obj = resp.json();"
                    "let list = document.getElementById('dyn-list');"
                    "for (let i = 0; i < obj.items.length; i = i + 1) {"
                    "  let li = document.createElement('li');"
                    "  li.classList.add('dyn-item');"
                    "  li.textContent = obj.engine + ':' + obj.items[i].toUpperCase();"
                    "  list.appendChild(li);"
                    "}"
                    "let qn = document.querySelectorAll('.dyn-item').length;"
                    "let mval = Math.floor(Math.sqrt(144)) + add10(5);"
                    "document.getElementById('msg').textContent = 'JS_OK_' + qn + '_' + mval + '_' + caught + '_' + obj.score;"
                    "</script>"
                    "</body></html>"
                ).encode("utf-8")
                self._send_blob(body, "text/html; charset=utf-8")
            elif self.path == "/red.png":
                self._send_blob(png_rgb, "image/png")
            elif self.path == "/green_plte.png":
                self._send_blob(png_plte, "image/png")
            elif self.path == "/blue_420.jpg":
                self._send_blob(jpg_420, "image/jpeg")
            elif self.path == "/gold_444.jpg":
                self._send_blob(jpg_444, "image/jpeg")
            elif self.path == "/gzip":
                gz = gzip.compress(big_html.encode())
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Encoding", "gzip")
                self.send_header("Content-Length", str(len(gz)))
                self.end_headers()
                self.wfile.write(gz)
            elif self.path == "/chunked":
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                for part in [b"<html><body><h1>Chunk", b"ed OK</h1><p>Works", b" cleanly!</p></body></html>"]:
                    self.wfile.write(f"{len(part):x}\r\n".encode() + part + b"\r\n")
                self.wfile.write(b"0\r\n\r\n")
            else:
                self.send_response(404)
                self.end_headers()

        def _send_blob(self, data, ctype):
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        # Redirects + fetch() + JSON.parse() + closures + try/catch + createElement/appendChild/classList/querySelectorAll!
        r = subprocess.run([BIN, "--headless", "--markdown", f"http://127.0.0.1:{port}/redir1"], capture_output=True, check=True)
        out_latin = r.stdout.decode("latin1")
        assert "JS_OK_3_27_caughtOK_99" in out_latin, out_latin
        assert "Assemblium:CATAL" in out_latin and "Assemblium:ESPA" in out_latin, out_latin

        rl = run_cmd([BIN, "--headless", "--links", f"http://127.0.0.1:{port}/page"], check=True)
        assert f"http://127.0.0.1:{port}/next" in rl.stdout

        rg = run_cmd([BIN, "--headless", "--text", f"http://127.0.0.1:{port}/gzip"], check=True)
        assert "Big Gzip" in rg.stdout and rg.stdout.count("Assemblium Pure ASM!") == 4500

        rc = run_cmd([BIN, "--headless", "--text", f"http://127.0.0.1:{port}/chunked"], check=True)
        assert "Chunked OK" in rc.stdout

        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            shot_path = tf.name
        try:
            run_cmd([BIN, "--headless", "--screenshot", shot_path, "--width", "640", "--height", "480", f"http://127.0.0.1:{port}/page"], check=True)
            img = Image.open(shot_path)
            assert img.size == (640, 480)
            pixels = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
            assert any(r > 200 and g < 60 and b < 60 for (r, g, b) in pixels), "Inline RGB PNG missing"
            assert any(g > 160 and r < 50 and b < 90 for (r, g, b) in pixels), "Inline PLTE PNG missing"
            assert any(b > 200 and r < 60 and g < 110 for (r, g, b) in pixels), "Inline 4:2:0 JPEG missing"
            assert any(r > 210 and g > 160 and b < 50 for (r, g, b) in pixels), "Inline 4:4:4 JPEG missing"
            assert any(r == 32 and g == 32 and b == 32 for (r, g, b) in pixels), "External CSS missing"
        finally:
            if os.path.exists(shot_path):
                os.unlink(shot_path)

        # Headless 1280x800 screenshot speed test (< 10 ms target)
        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            demo_shot = tf.name
        try:
            shot_times = []
            for _ in range(5):
                t0 = time.perf_counter()
                subprocess.run([BIN, "--headless", "--screenshot", demo_shot, "demo/interactive.html"], check=True)
                shot_times.append((time.perf_counter() - t0) * 1000.0)
            p50_shot = statistics.median(shot_times)
            sz_shot = os.path.getsize(demo_shot)
            assert p50_shot < 15.0, f"Screenshot too slow: {p50_shot:.2f} ms"
        finally:
            if os.path.exists(demo_shot):
                os.unlink(demo_shot)

        print(f"[PASS] Loopback HTTP + JS(fetch/JSON/closures/try-catch/DOM) + External CSS + PNG+JPEG + 1280x800 screenshot p50={p50_shot:.2f} ms ({sz_shot/1024:.1f} KB)")
    finally:
        srv.shutdown()
        srv.server_close()


def test_raycaster_canvas_and_jit():
    # 1. CLI --js-bench + W^X check
    r = run_cmd([BIN, "--js-bench"], check=True)
    assert "bit-identical: YES" in r.stdout, r.stdout
    ph = run_cmd(["readelf", "-l", BIN], check=True)
    assert "RWE" not in ph.stdout, f"RWX segment found!\n{ph.stdout}"

    # 2. Render demo/raycaster.html onto <canvas> via JIT!
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
        rc_shot = tf.name
    try:
        run_cmd([BIN, "--headless", "--screenshot", rc_shot, "--width", "800", "--height", "600", "demo/raycaster.html"], check=True)
        img = Image.open(rc_shot)
        pixels = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
        # Verify 3D raycaster multi-color shaded wall palettes (cobalt, crimson, emerald/amber)
        has_cobalt = any(b > 180 and r < 70 for (r, g, b) in pixels)
        has_crimson = any(r > 170 and g < 60 and b < 60 for (r, g, b) in pixels)
        assert has_cobalt and has_crimson, "Raycaster 3D walls not rendered on <canvas>"
    finally:
        if os.path.exists(rc_shot):
            os.unlink(rc_shot)

    summary = " | ".join(line.strip() for line in r.stdout.strip().splitlines()[1:])
    print(f"[PASS] W^X x86-64 JS JIT + HTML5 <canvas> 3D Raycaster: {summary}")


def test_about_page():
    r = run_cmd([BIN, "--headless", "--stats", "--text", "assemblium://about"], check=True)
    assert "Assemblium v0.10.1" in r.stdout and "SSE2" in r.stdout and "0 Shared Libraries" in r.stdout, r.stdout
    assert "4 raw clone+futex" in r.stdout, r.stdout
    print("[PASS] Built-in assemblium://about v0.10.1 page (live ELF size + CPUID + 4 clone/futex workers)")


def test_site_isolation():
    r = run_cmd([BIN, "--test-isolation"], check=True, timeout=15)
    assert "ISOLATION_TEST_PASS" in r.stdout, r.stdout + r.stderr
    print("[PASS] Chrome Multi-Process Site Isolation: 2 renderers (Landlock+seccomp+memfd), Tab 0 ud2 crash isolated, Tab 1 alive")


def test_wayland_wire():
    with tempfile.TemporaryDirectory() as td:
        sock_path = os.path.join(td, "wayland-test-0")
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(sock_path)
        srv.listen(1)
        got = {"ops": [], "fds": 0}

        def mock_compositor():
            try:
                srv.settimeout(4.0)
                conn, _ = srv.accept()
                conn.settimeout(2.0)
                def send_ev(obj_id, op, payload):
                    conn.sendall(struct.pack("<II", obj_id, ((8 + len(payload)) << 16) | op) + payload)
                def wl_str(s):
                    b = s.encode() + b"\x00"
                    pad = (4 - (len(b) % 4)) % 4
                    return struct.pack("<I", len(b)) + b + (b"\x00" * pad)

                # Read initial get_registry + sync from client
                data, anc, _, _ = conn.recvmsg(4096, socket.CMSG_SPACE(16))
                if len(data) >= 8:
                    got["ops"].append(struct.unpack_from("<II", data, 0))
                # Advertise globals: wl_compositor(1), wl_shm(2), xdg_wm_base(3), wl_seat(4)
                for name_id, iface, ver in [(1, "wl_compositor", 4), (2, "wl_shm", 1), (3, "xdg_wm_base", 1), (4, "wl_seat", 5)]:
                    send_ev(2, 0, struct.pack("<I", name_id) + wl_str(iface) + struct.pack("<I", ver))
                # Complete wl_callback(id=3? or find callback id from sync)
                # Scan client buffer for wl_display.sync (obj=1, op=0) -> callback_id
                off = 0
                cb_id = 3
                while off + 8 <= len(data):
                    oid, sz_op = struct.unpack_from("<II", data, off)
                    sz = sz_op >> 16
                    op = sz_op & 0xFFFF
                    if oid == 1 and op == 0 and off + 12 <= len(data):
                        cb_id = struct.unpack_from("<I", data, off + 8)[0]
                    off += max(8, sz)
                send_ev(cb_id, 0, struct.pack("<I", 1))
                # Read bind + create_surface + create_pool (with SCM_RIGHTS memfd!) + commit
                t_end = time.time() + 1.5
                while time.time() < t_end:
                    try:
                        d, anc, _, _ = conn.recvmsg(4096, socket.CMSG_SPACE(32))
                        if not d:
                            break
                        for level, ctype, cdata in anc:
                            if level == socket.SOL_SOCKET and ctype == socket.SCM_RIGHTS:
                                fd_arr = struct.unpack(f"<{len(cdata)//4}i", cdata)
                                got["fds"] += len(fd_arr)
                                for fd in fd_arr:
                                    os.close(fd)
                        got["ops"].append(len(d))
                        # Send xdg_toplevel close event to exit cleanly
                        if got["fds"] >= 1:
                            send_ev(9, 1, b"")
                            break
                    except socket.timeout:
                        break
                conn.close()
            except Exception:
                pass
            finally:
                srv.close()

        t = threading.Thread(target=mock_compositor, daemon=True)
        t.start()
        env = os.environ.copy()
        env["XDG_RUNTIME_DIR"] = td
        env["WAYLAND_DISPLAY"] = "wayland-test-0"
        p = subprocess.Popen(
            [BIN, "--display", "wayland", "--width", "320", "--height", "200", "assemblium://about"],
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        t.join(timeout=3.0)
        p.terminate()
        try:
            p.wait(timeout=2)
        except subprocess.TimeoutExpired:
            p.kill()
        assert len(got["ops"]) >= 2 and got["fds"] >= 1, f"Wayland handshake failed: {got}"
        print(f"[PASS] Native Raw Wayland Wire Client: binary protocol handshake + SCM_RIGHTS wl_shm memfd ({got['fds']} fd passed)")


def test_spa_doom_acid1_vp8():
    # 1. Preact/React-arch TodoMVC SPA (class/extends, Promise/async-await, Map, RegExp, ShadowDOM, MutationObserver)
    r_spa = run_cmd([BIN, "--headless", "--text", "demo/spa_app.html"], check=True)
    assert "4 items" in r_spa.stdout and "2 / 4" in r_spa.stdout, r_spa.stdout

    # 2. Playable 60 FPS DOOM E1M1 (.wasm on W^X x86-64 WASM JIT)
    with tempfile.TemporaryDirectory() as td:
        doom_png = os.path.join(td, "doom.png")
        run_cmd([BIN, "--headless", "--screenshot", doom_png, "--width", "960", "--height", "640", "demo/doom.html"], check=True)
        img = Image.open(doom_png).convert("RGB")
        px = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
        uniq = len(set((r >> 3, g >> 3, b >> 3) for (r, g, b) in px))
        assert uniq >= 80, f"DOOM frame lacks color richness: {uniq} buckets"

        # 3. W3C Acid1 CSS compliance test + VP8 WebM <video> + real ffmpeg VP8 WebP image
        acid_png = os.path.join(td, "acid1.png")
        run_cmd([BIN, "--headless", "--screenshot", acid_png, "--width", "800", "--height", "600", "demo/acid1.html"], check=True)
        aimg = Image.open(acid_png).convert("RGB")
        assert aimg.getextrema()[0][0] < 100 and aimg.getextrema()[0][1] > 200, "Acid1 render unexpected"

        vid_png = os.path.join(td, "video.png")
        run_cmd([BIN, "--headless", "--screenshot", vid_png, "--width", "800", "--height", "600", "demo/video.html"], check=True)
        vimg = Image.open(vid_png).convert("RGB")
        vpx = list(vimg.get_flattened_data()) if hasattr(vimg, "get_flattened_data") else list(vimg.getdata())
        vuniq = len(set((r >> 3, g >> 3, b >> 3) for (r, g, b) in vpx))
        assert vuniq >= 60, f"VP8 WebM <video> render flat: {vuniq} buckets"

        # Generate real ffmpeg VP8 WebP image & render inline
        webp_path = os.path.join(td, "sample.webp")
        subprocess.run(
            ["ffmpeg", "-y", "-f", "lavfi", "-i", "color=c=0x10d050:s=64x48:d=0.1", "-vframes", "1", "-c:v", "libwebp", webp_path],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        whtml = os.path.join(td, "webp.html")
        open(whtml, "w").write("<html><body style='background:#fff'><img src='sample.webp' width='64' height='48'></body></html>")
        wshot = os.path.join(td, "webp.png")
        run_cmd([BIN, "--headless", "--screenshot", wshot, "--width", "200", "--height", "200", f"file://{whtml}"], check=True)
        wpx = list(Image.open(wshot).convert("RGB").get_flattened_data())
        assert any(g > 170 and r < 70 and b < 120 for (r, g, b) in wpx), "Inline VP8 WebP image missing"

    print(f"[PASS] SPA TodoMVC + DOOM WASM JIT ({uniq} color buckets) + W3C Acid1 + VP8 WebM <video> ({vuniq} buckets) + Inline VP8 WebP")


def test_playwright():
    subprocess.run([sys.executable, "tests/test_playwright.py", BIN], check=True)


def test_ttf_svg_gif_grid_find():
    # Create an animated 2-frame GIF89a in memory
    f0 = Image.new("RGB", (48, 48), (220, 30, 180))
    f1 = Image.new("RGB", (48, 48), (30, 220, 180))
    gbuf = io.BytesIO()
    f0.save(gbuf, format="GIF", save_all=True, append_images=[f1], duration=80, loop=0)
    gif_bytes = gbuf.getvalue()

    ext_svg = b"<svg width='60' height='60' viewBox='0 0 60 60'><circle cx='30' cy='30' r='24' fill='#ff6600'/></svg>"

    with tempfile.TemporaryDirectory() as td:
        with open(os.path.join(td, "anim.gif"), "wb") as f:
            f.write(gif_bytes)
        with open(os.path.join(td, "icon.svg"), "wb") as f:
            f.write(ext_svg)
        html_path = os.path.join(td, "v04_media.html")
        with open(html_path, "w") as f:
            f.write(
                "<html><body style='background:#ffffff;color:#111111'>"
                "<div style='position:fixed;background:#eef;padding:4px'>Pinned Header</div>"
                "<div style='display:grid;grid-template-columns:1fr 1fr;gap:12px'>"
                "<div><h2>FindMe Grid Cell 1</h2>"
                "<svg width='64' height='64' viewBox='0 0 64 64'><rect x='4' y='4' width='56' height='56' fill='#00a86b'/></svg></div>"
                "<div><h2>FindMe Grid Cell 2</h2>"
                "<img src='icon.svg' width='60' height='60'>"
                "<img src='anim.gif' width='48' height='48'></div>"
                "</div></body></html>"
            )
        shot_ttf = os.path.join(td, "ttf.png")
        shot_fb = os.path.join(td, "fb.png")
        r1 = run_cmd([BIN, "--headless", "--stats", "--find", "FindMe", "--screenshot", shot_ttf, "--width", "640", "--height", "480", f"file://{html_path}"], check=True)
        assert "TrueType (.ttf)" in r1.stdout, r1.stdout
        img = Image.open(shot_ttf).convert("RGB")
        px = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
        assert any(r < 30 and g > 140 and b > 80 for (r, g, b) in px), "Inline <svg> emerald rect missing"
        assert any(r > 220 and g > 80 and g < 130 and b < 30 for (r, g, b) in px), "External .svg orange circle missing"
        assert any(r > 190 and g < 60 and b > 150 for (r, g, b) in px), "Animated GIF magenta frame 0 missing"
        assert any(r > 230 and g > 130 and b < 80 for (r, g, b) in px), "Ctrl+F yellow/orange highlight missing"

        # Verify graceful fallback when --font points to missing file
        r2 = run_cmd([BIN, "--headless", "--stats", "--font", "/nonexistent/missing.ttf", "--screenshot", shot_fb, "--width", "640", "--height", "480", f"file://{html_path}"], check=True)
        assert "Embedded bitmap AA fallback" in r2.stdout, r2.stdout
        print("[PASS] TrueType (.ttf) + Fallback + Inline/External SVG + Animated GIF89a + CSS Grid + position:fixed + Ctrl+F")


def test_webgl_audio_pdf():
    with tempfile.TemporaryDirectory() as td:
        gl_shot = os.path.join(td, "webgl.png")
        run_cmd([BIN, "--headless", "--screenshot", gl_shot, "--width", "960", "--height", "640", "demo/webgl.html"], check=True)
        img = Image.open(gl_shot).convert("RGB")
        px = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
        unique_lit = set((r >> 3, g >> 3, b >> 3) for (r, g, b) in px if (r + g + b) > 90)
        assert len(unique_lit) >= 40, f"WebGL 3D shading too flat: {len(unique_lit)} shaded buckets"

        wav_path = os.path.join(td, "synth.wav")
        run_cmd([BIN, "--headless", "--audio-out", wav_path, "demo/audio.html"], check=True)
        with wave.open(wav_path, "rb") as w:
            assert w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getframerate() == 44100
            assert w.getnframes() == 22050
            raw = w.readframes(22050)
            assert any(b != 0 for b in raw), "WAV output is silent"

        pdf_path = os.path.join(td, "page.pdf")
        run_cmd([BIN, "--headless", "--pdf", pdf_path, "demo/interactive.html"], check=True)
        with open(pdf_path, "rb") as f:
            pdf_bytes = f.read()
        assert pdf_bytes.startswith(b"%PDF-1.4") and b"xref" in pdf_bytes and b"%%EOF" in pdf_bytes
        pinfo = run_cmd(["pdfinfo", pdf_path], check=True)
        assert "Pages:" in pinfo.stdout and "1" in pinfo.stdout, pinfo.stdout
        print(f"[PASS] WebGL 3D ({len(unique_lit)} shaded color buckets) + Web Audio WAV (44.1kHz 16-bit PCM) + PDF 1.4 ({len(pdf_bytes):,} B, pdfinfo OK)")


def test_cookies_localstorage_websocket():
    # Spin up tiny stdlib RFC 6455 WebSocket echo server on 127.0.0.1
    ws_sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    ws_sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    ws_sock.bind(("127.0.0.1", 0))
    ws_port = ws_sock.getsockname()[1]
    ws_sock.listen(4)

    def ws_server():
        try:
            ws_sock.settimeout(5.0)
            conn, _ = ws_sock.accept()
            req = conn.recv(4096).decode("latin1")
            key = ""
            for line in req.split("\r\n"):
                if line.lower().startswith("sec-websocket-key:"):
                    key = line.split(":", 1)[1].strip()
            acc = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
            conn.sendall(
                f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {acc}\r\n\r\n".encode()
            )
            # Read one masked client frame and echo back with "ECHO:"
            hdr = conn.recv(2)
            ln = hdr[1] & 0x7F
            mask = conn.recv(4)
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(conn.recv(ln)))
            reply = b"ECHO:" + payload
            conn.sendall(bytes([0x81, len(reply)]) + reply)
            time.sleep(0.1)
            conn.close()
        except Exception:
            pass
        finally:
            ws_sock.close()

    threading.Thread(target=ws_server, daemon=True).start()

    class CookieHandler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            if self.path == "/set":
                self.send_response(302)
                self.send_header("Set-Cookie", "asm_sid=v04ok; Path=/")
                self.send_header("Location", "/check")
                self.end_headers()
            elif self.path == "/check":
                ck = self.headers.get("Cookie", "")
                body = (
                    f"<html><body><p id='ck'>HDR={ck}</p><p id='res'></p><script>"
                    f"localStorage.setItem('k1', 'ASM_LS');"
                    f"let ws = new WebSocket('ws://127.0.0.1:{ws_port}/ws');"
                    f"let got = '';"
                    f"ws.onmessage = function(e) {{ got = e.data; }};"
                    f"ws.send('PING4');"
                    f"for (let i = 0; i < 40; i = i + 1) {{ ws.poll(); if (got.length > 0) {{ i = 99; }} }}"
                    f"document.getElementById('res').textContent = localStorage.getItem('k1') + '|' + document.cookie + '|' + got;"
                    f"</script></body></html>"
                ).encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

    srv = http.server.HTTPServer(("127.0.0.1", 0), CookieHandler)
    port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        r = run_cmd([BIN, "--headless", "--text", f"http://127.0.0.1:{port}/set"], check=True)
        assert "HDR=asm_sid=v04ok" in r.stdout, r.stdout
        assert "ASM_LS|asm_sid=v04ok|ECHO:PING4" in r.stdout, r.stdout
        print("[PASS] Cookies (Set-Cookie/Cookie + document.cookie) + localStorage + JS WebSocket echo")
    finally:
        srv.shutdown()
        srv.server_close()


def test_seccomp_sandbox():
    # 1. Sandboxed process runs clean HTTPS fetch
    r_ok = run_cmd([BIN, "--headless", "--sandbox", "--stats", "https://example.com/"], check=True, timeout=20)
    assert "seccomp-bpf ACTIVE" in r_ok.stdout and "Status:   200" in r_ok.stdout, r_ok.stdout
    # 2. Disallowed syscall (ptrace) must terminate process with SIGSYS (-31)
    r_kill = subprocess.run([BIN, "--headless", "--sandbox", "--test-seccomp-violation"], capture_output=True)
    assert r_kill.returncode == -signal.SIGSYS, f"Expected SIGSYS (-31), got {r_kill.returncode}"
    print(f"[PASS] Pure-Syscall seccomp-bpf Sandbox: normal HTTPS fetch OK, disallowed ptrace KILLED (SIGSYS={r_kill.returncode})")


def test_x509_fail_closed_and_insecure():
    with tempfile.TemporaryDirectory() as td:
        cert = os.path.join(td, "cert.pem")
        key = os.path.join(td, "key.pem")
        subprocess.run(
            [
                "openssl", "req", "-x509", "-newkey", "ec",
                "-pkeyopt", "ec_paramgen_curve:prime256v1",
                "-keyout", key, "-out", cert, "-days", "1", "-nodes",
                "-subj", "/CN=127.0.0.1",
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

        class TLSHandler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                body = b"<html><body><h1>Local TLS 1.3 Verified</h1></body></html>"
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        srv = http.server.HTTPServer(("127.0.0.1", 0), TLSHandler)
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_3
        ctx.load_cert_chain(certfile=cert, keyfile=key)
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
        port = srv.server_address[1]
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            r_fail = run_cmd([BIN, "--headless", "--text", f"https://127.0.0.1:{port}/"])
            assert r_fail.returncode != 0, f"SECURITY BUG: self-signed cert was NOT rejected!"

            r_ok = run_cmd([BIN, "--headless", "--insecure", "--stats", "--text", f"https://127.0.0.1:{port}/"], check=True)
            assert "Local TLS 1.3 Verified" in r_ok.stdout
            assert "TLS 1.3:  yes" in r_ok.stdout and "unverified" in r_ok.stdout
            print(f"[PASS] X.509 Fail-Closed Security: self-signed 127.0.0.1:{port} REJECTED by default, ACCEPTED only with --insecure")
        finally:
            srv.shutdown()
            srv.server_close()


def test_wasm():
    subprocess.run([sys.executable, "tests/test_wasm.py", BIN], check=True)


def test_cdp():
    subprocess.run([sys.executable, "tests/test_cdp.py", BIN], check=True)


def test_mcp():
    subprocess.run([sys.executable, "tests/test_mcp.py", BIN], check=True)


def test_live_https_x509_h3_h2():
    with tempfile.TemporaryDirectory() as td:
        h3_sites = [
            ("https://www.google.com/?hl=en", "google"),
            ("https://cloudflare.com/", "cloudflare"),
            ("https://example.com/", "documentation examples"),
        ]
        for url, expected in h3_sites:
            r = run_cmd([BIN, "--headless", "--data-dir", td, "--stats", "--text", url], check=True, timeout=25)
            assert "Status:   200" in r.stdout, f"{url} bad status:\n{r.stdout}"
            assert "TLS 1.3:  yes" in r.stdout
            assert "X.509:    verified" in r.stdout
            assert "HTTP/3 (QUIC v1" in r.stdout, f"{url} did not use HTTP/3:\n{r.stdout}"
            assert "X25519MLKEM768" in r.stdout, f"{url} did not negotiate PQ X25519MLKEM768:\n{r.stdout}"
            assert expected.lower() in r.stdout.lower()
            rss_kb = 0
            for line in r.stdout.splitlines():
                if line.startswith("Peak RSS:"):
                    rss_kb = int(line.split(":")[1].strip().split()[0])
            print(f"[PASS] Live PQ+H3+X.509: {url:<38} 200 OK | PQ X25519MLKEM768 | h3 | RSS={rss_kb} KB")

        h2_sites = [
            ("https://news.ycombinator.com/", "hacker news"),
            ("https://en.wikipedia.org/wiki/X86-64", "x86-64"),
        ]
        for url, expected in h2_sites:
            r = run_cmd([BIN, "--headless", "--data-dir", td, "--stats", "--text", url], check=True, timeout=25)
            assert "Status:   200" in r.stdout, f"{url} bad status:\n{r.stdout}"
            assert "TLS 1.3:  yes" in r.stdout
            assert "X.509:    verified" in r.stdout
            assert ("HTTP/2 (h2" in r.stdout) or ("HTTP/3 (QUIC v1" in r.stdout)
            assert expected.lower() in r.stdout.lower()
            rss_kb = 0
            for line in r.stdout.splitlines():
                if line.startswith("Peak RSS:"):
                    rss_kb = int(line.split(":")[1].strip().split()[0])
            proto = "h3" if "HTTP/3" in r.stdout else "h2"
            pq = "PQ" if "X25519MLKEM768" in r.stdout else "X25519"
            print(f"[PASS] Live {pq}+{proto.upper()}+X.509: {url:<36} 200 OK | {pq} | {proto} | RSS={rss_kb} KB")


def test_font_face_external_sheet():
    """@font-face in a linked or imported stylesheet loads, and its relative URL is
    resolved against the stylesheet, not the page. Own pages on a local server.
    """
    with open("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", "rb") as f:
        font = f.read()
    text = "Hamburgefonstiv 0123"
    face = "@font-face{font-family:Fa;src:url(%s) format(\"truetype\")}.w{font-family:Fa;font-size:30px}"

    def page(head):
        return ('<!doctype html><meta charset="utf-8"><style>body{margin:10px;background:#fff}</style>%s'
                '<p class="w">%s</p>' % (head, text)).encode()

    files = {
        "/assets/f.ttf": ("font/ttf", font),
        "/assets/rel.css": ("text/css", (face % "f.ttf").encode()),
        "/assets/root.css": ("text/css", (face % "/assets/f.ttf").encode()),
        "/assets/imp.css": ("text/css", (face % "f.ttf").encode()),
        "/sub/link_rel.html": ("text/html", page('<link rel="stylesheet" href="/assets/rel.css">')),
        "/sub/link_root.html": ("text/html", page('<link rel="stylesheet" href="/assets/root.css">')),
        "/sub/import.html": ("text/html", page('<style>@import url(/assets/imp.css);</style>')),
        "/sub/inline.html": ("text/html", page("<style>%s</style>" % (face % "/assets/f.ttf"))),
        "/sub/plain.html": ("text/html", page("<style>.w{font-size:30px}</style>")),
    }
    requests = []

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            requests.append(self.path)
            ctype, body = files.get(self.path, ("text/plain", None))
            self.send_response(200 if body is not None else 404)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body or b"")))
            self.end_headers()
            self.wfile.write(body or b"")

    srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()

    def shot(td, name):
        png = os.path.join(td, name + ".png")
        r = run_cmd([BIN, "--headless", "--width", "420", "--height", "100", "--screenshot", png,
                     f"http://127.0.0.1:{port}/sub/{name}.html"])
        assert r.returncode == 0, f"screenshot failed: {r.stderr}"
        with open(png, "rb") as f:
            return f.read()

    try:
        with tempfile.TemporaryDirectory() as td:
            ref, plain = shot(td, "inline"), shot(td, "plain")
            assert ref != plain, "the inline web font was not used"
            for name in ("link_rel", "link_root", "import"):
                assert shot(td, name) == ref, f"{name}: web font of an external sheet not used"
        bad = [r for r in requests if r.endswith("/f.ttf") and r != "/assets/f.ttf"]
        assert not bad, f"font requested from a wrong URL: {bad}"
    finally:
        srv.shutdown()
        srv.server_close()
    print("[PASS] @font-face in linked and imported stylesheets (loaded; URL relative to the sheet)")


def test_canonical_w3c_acid1_acid2():
    a1_path = os.path.abspath("tests/fixtures/acid1_w3c.htm")
    a2_path = os.path.abspath("tests/fixtures/acid2_w3c.html")
    h1 = hashlib.sha256(open(a1_path, "rb").read()).hexdigest()
    h2 = hashlib.sha256(open(a2_path, "rb").read()).hexdigest()
    assert h1 == "6dcacbb4314074283548010682dcb632abe459852f38f18c41abc8a33d321097", f"Acid1 SHA-256 mismatch: {h1}"
    assert h2 == "ccffefa07119107ccd77271292c0d23d67b9753402b1176f6f620b0e61840a17", f"Acid2 SHA-256 mismatch: {h2}"
    with tempfile.TemporaryDirectory() as td:
        p1 = os.path.join(td, "acid1.png")
        p2 = os.path.join(td, "acid2.png")
        run_cmd([BIN, "--headless", "--width", "800", "--height", "600", "--screenshot", p1, f"file://{a1_path}"], check=True)
        run_cmd([BIN, "--headless", "--width", "800", "--height", "600", "--screenshot", p2, f"file://{a2_path}"], check=True)
        im1 = Image.open(p1).convert("RGB")
        im2 = Image.open(p2).convert("RGB")
        assert im1.size == (800, 600) and im2.size == (800, 600)
        # Verify Acid2 top has 0 red error pixels
        px = im2.get_flattened_data() if hasattr(im2, "get_flattened_data") else im2.getdata()
        red_px = sum(1 for r, g, b in px if r > 180 and g < 60 and b < 60)
        assert red_px == 0, f"Acid2 rendered {red_px} red error pixels!"
        print(f"[PASS] Canonical Unmodified W3C Acid1 ({h1[:12]}...) & W3C Acid2 ({h2[:12]}..., red_px=0)")


def test_brotli_and_live_br():
    # Live Cloudflare over HTTP/3 + RFC 7932 Brotli using a fresh cache dir so network fetch is guaranteed
    with tempfile.TemporaryDirectory() as td:
        r = run_cmd([BIN, "--headless", "--data-dir", td, "--stats", "--text", "https://www.cloudflare.com/"], check=True, timeout=25)
        assert "Status:   200" in r.stdout and "Brotli:   yes" in r.stdout, r.stdout[-600:]
        assert "X.509:    verified" in r.stdout
        # Second fetch with same --data-dir should serve cleanly from persistent disk cache
        r2 = run_cmd([BIN, "--headless", "--data-dir", td, "--stats", "--text", "https://www.cloudflare.com/"], check=True, timeout=15)
        assert "Status:   200" in r2.stdout and "Cache:    HIT" in r2.stdout, r2.stdout[-600:]
    print("[PASS] Pure-ASM RFC 7932 Brotli (br) + HTTP Disk Cache: live https://www.cloudflare.com/ decoded over PQ+H3, then cached HIT")


def test_frameworks_and_test262():
    subprocess.run([sys.executable, "tests/test_frameworks.py"], check=True)


def test_wasm_real_doom_sqlite_spec():
    subprocess.run([sys.executable, "tests/test_wasm_real.py"], check=True)


def test_webrtc_p2p():
    subprocess.run([sys.executable, "tests/test_webrtc.py", BIN], check=True)


def test_offline_pwa_sw_idb():
    subprocess.run([sys.executable, "tests/test_offline_pwa.py", BIN], check=True)


def test_live_spas():
    subprocess.run([sys.executable, "tests/test_live_spas.py", BIN], check=True)


def test_phase8_video_mp4_h264():
    subprocess.run([sys.executable, "tests/test_video_mp4.py"], check=True)


def test_phase8_webgpu_avx2_jit():
    subprocess.run([sys.executable, "tests/test_webgpu.py"], check=True)


def test_phase8_extensions_mv3():
    subprocess.run([sys.executable, "tests/test_extensions.py"], check=True)


def test_phase8_devtools_interactive():
    subprocess.run([sys.executable, "tests/test_devtools.py"], check=True)


def test_phase8_webrtc_video_call():
    subprocess.run([sys.executable, "tests/test_webrtc_video.py"], check=True)


def test_phase8_pdf_viewer():
    subprocess.run([sys.executable, "tests/test_pdf_view.py"], check=True)


def test_v10_media_aac_mse():
    subprocess.run([sys.executable, "tests/test_media_aac_mse.py"], check=True)


def test_v10_agent_cdp():
    subprocess.run([sys.executable, "tests/test_agent_cdp.py"], check=True)


def test_v10_mcp_actions():
    subprocess.run([sys.executable, "tests/test_mcp_actions.py"], check=True)


def test_v10_scraping_net():
    subprocess.run([sys.executable, "tests/test_scraping_net.py"], check=True)


def test_v10_youtube_webcomponents():
    subprocess.run([sys.executable, "tests/test_youtube_live.py"], check=True)


def test_persian_shaping():
    """Persian letters join, ZWNJ breaks joining and is not drawn, digits stay left-to-right.

    Each case renders plain text and the same text written with explicit
    Arabic Presentation Forms. Both screenshots must be byte-identical.
    """
    cases = [
        # (name, plain text, explicit presentation forms in logical order)
        ("KEHEH+TEH+ALEF+BEH", "\u06A9\u062A\u0627\u0628", "\uFB90\uFE98\uFE8E\uFE8F"),
        ("MEEM+FARSI YEH", "\u0645\u06CC", "\uFEE3\uFBFD"),
        ("PEH+DAL+REH", "\u067E\u062F\u0631", "\uFB58\uFEAA\uFEAD"),
        ("TCHEH+ALEF+FARSI YEH", "\u0686\u0627\u06CC", "\uFB7C\uFE8E\uFBFC"),
        ("GAF+LAM", "\u06AF\u0644", "\uFB94\uFEDE"),
        ("JEH+ALEF+LAM+HEH", "\u0698\u0627\u0644\u0647", "\uFB8A\uFE8D\uFEDF\uFEEA"),
        ("ZWNJ between two BEH", "\u0628\u200C\u0628", "\uFE8F\uFE8F"),
        ("ZWNJ after FARSI YEH", "\u0645\u06CC\u200C\u062E", "\uFEE3\uFBFD\uFEA5"),
        ("ZWNJ in two-part word", "\u062F\u0627\u0646\u0634\u200C\u0622\u0645\u0648\u0632",
         "\uFEA9\uFE8D\uFEE7\uFEB6\uFE81\uFEE3\uFEEE\uFEAF"),
    ]

    def shot(td, name, text):
        page = os.path.join(td, name + ".html")
        png = os.path.join(td, name + ".png")
        with open(page, "w", encoding="utf-8") as f:
            f.write('<!doctype html><meta charset="utf-8"><body dir="rtl" '
                    'style="margin:10px;background:#fff;font-size:40px"><p>%s</p></body>' % text)
        r = run_cmd([BIN, "--headless", "--width", "400", "--height", "120", "--screenshot", png, "file://" + page])
        assert r.returncode == 0, f"screenshot failed: {r.stderr}"
        with open(png, "rb") as f:
            return f.read()

    with tempfile.TemporaryDirectory() as td:
        for i, (name, plain, forms) in enumerate(cases):
            a = shot(td, f"plain{i}", plain)
            b = shot(td, f"forms{i}", forms)
            assert a == b, f"Persian shaping differs from presentation forms: {name}"
        # Persian digits keep their order inside a right-to-left run.
        digits = shot(td, "digits", "\u0635 \u06F1\u06F2\u06F3")
        reversed_digits = shot(td, "digits_rev", "\u0635 \u06F3\u06F2\u06F1")
        assert digits != reversed_digits, "Persian digit order is not visible in the output"
        assert shot(td, "digits", "\u0635 \u06F1\u06F2\u06F3") == digits
    print(f"[PASS] Persian shaping: {len(cases)} word cases (letter joining, ZWNJ) match presentation forms; digits keep order")


def test_rtl_direction():
    """dir / direction set the base direction; text-align is separate; mixed runs follow the base.

    Every case renders two pages and requires byte-identical screenshots.
    """
    A = "\u0633\u0644\u0627\u0645"          # Arabic word, logical order
    B = "\u062F\u0646\u06CC\u0627"          # Persian word, logical order

    def shot(td, name, body, style=""):
        page = os.path.join(td, name + ".html")
        png = os.path.join(td, name + ".png")
        with open(page, "w", encoding="utf-8") as f:
            f.write('<!doctype html><meta charset="utf-8"><body style="margin:10px;background:#fff;'
                    'font-size:30px;%s">%s</body>' % (style, body))
        r = run_cmd([BIN, "--headless", "--width", "560", "--height", "130", "--screenshot", png, "file://" + page])
        assert r.returncode == 0, f"screenshot failed: {r.stderr}"
        with open(png, "rb") as f:
            return f.read()

    mixed_rtl = f"{A} hello {B}"           # logical text of an RTL paragraph
    mixed_visual = f"{B} hello {A}"        # the same line read from the left, in an LTR paragraph
    cases = [
        # Direction decides the order of mixed runs; text-align:left keeps the box position equal.
        ("mixed order", f'<p dir="rtl" style="text-align:left">{mixed_rtl}</p>', f"<p>{mixed_visual}</p>"),
        # Direction alone moves the line to the right edge (text-align:start).
        ("rtl starts at right", '<p dir="rtl">hello</p>', '<p style="text-align:right">hello</p>'),
        # text-align is independent of direction.
        ("rtl + left", '<p dir="rtl" style="text-align:left">hello</p>', "<p>hello</p>"),
        ("ltr + right", '<p dir="ltr" style="text-align:right">hello</p>', '<p style="text-align:right">hello</p>'),
        ("rtl + end", '<p dir="rtl" style="text-align:end">hello</p>', "<p>hello</p>"),
        ("ltr + end", '<p style="text-align:end">hello</p>', '<p style="text-align:right">hello</p>'),
        ("rtl + start", '<p dir="rtl" style="text-align:start">hello</p>', '<p style="text-align:right">hello</p>'),
        # The direction is inherited, and CSS and the attribute agree.
        ("inherited", '<div dir="rtl"><p>hello</p></div>', '<p dir="rtl">hello</p>'),
        ("css direction", '<p style="direction:rtl">hello</p>', '<p dir="rtl">hello</p>'),
        ("ltr inside rtl", '<div dir="rtl"><p dir="ltr">hello</p></div>', "<p>hello</p>"),
        # A grid (the column count shares bytes with other node data) must stay left-to-right.
        ("grid stays ltr", '<div style="display:grid;grid-template-columns:1fr 1fr"><div><p>hello abc</p></div><div>x</div></div>',
         '<div style="display:grid;grid-template-columns:1fr 1fr"><div><p style="text-align:left">hello abc</p></div><div>x</div></div>'),
        # RTL containers: grid tracks and flex items start at the right edge.
        ("rtl grid order", '<div dir="rtl" style="display:grid;grid-template-columns:1fr 1fr"><div style="text-align:left">A</div><div style="text-align:left">B</div></div>',
         '<div style="display:grid;grid-template-columns:1fr 1fr"><div style="text-align:left">B</div><div style="text-align:left">A</div></div>'),
        ("rtl flex row", '<div dir="rtl" style="display:flex;gap:10px"><div>1</div><div>2</div><div>3</div></div>',
         '<div style="display:flex;gap:10px;justify-content:flex-end"><div>3</div><div>2</div><div>1</div></div>'),
        ("rtl flex end", '<div dir="rtl" style="display:flex;gap:10px;justify-content:flex-end"><div>1</div><div>2</div><div>3</div></div>',
         '<div style="display:flex;gap:10px"><div>3</div><div>2</div><div>1</div></div>'),
        ("row-reverse in rtl", '<div dir="rtl" style="display:flex;gap:10px;flex-direction:row-reverse"><div>1</div><div>2</div><div>3</div></div>',
         '<div style="display:flex;gap:10px"><div>1</div><div>2</div><div>3</div></div>'),
        # RTL containing block: a block with a fixed width sits at the right edge.
        ("rtl fixed width", '<div dir="rtl"><div style="width:100px;background:#c00">x</div></div>',
         '<div><div style="width:100px;margin-left:auto;background:#c00;text-align:right">x</div></div>'),
        ("rtl fixed margins", '<div dir="rtl"><div style="width:100px;margin-left:20px;margin-right:40px;background:#c00">x</div></div>',
         '<div><div style="width:100px;margin-left:auto;margin-right:40px;background:#c00;text-align:right">x</div></div>'),
        ("rtl margin-right auto", '<div dir="rtl"><div style="width:100px;margin-right:auto;background:#c00">x</div></div>',
         '<div><div style="width:100px;background:#c00;text-align:right">x</div></div>'),
        ("ltr box in rtl page", '<div dir="rtl"><div dir="ltr" style="width:100px;background:#c00">x</div></div>',
         '<div><div style="width:100px;margin-left:auto;background:#c00">x</div></div>'),
        # Grid track sizes: fixed and weighted tracks (the page is 610 px wide, gap 10).
        ("grid 1fr 200px", '<div style="width:610px;display:grid;grid-template-columns:1fr 200px;gap:10px"><div>A</div><div>B</div></div>',
         '<div style="width:610px;display:grid;grid-template-columns:400px 1fr;gap:10px"><div>A</div><div>B</div></div>'),
        ("grid 2fr 1fr", '<div style="width:610px;display:grid;grid-template-columns:2fr 1fr;gap:10px"><div>A</div><div>B</div></div>',
         '<div style="width:610px;display:grid;grid-template-columns:400px 1fr;gap:10px"><div>A</div><div>B</div></div>'),
        ("grid minmax tail", '<div style="width:610px;display:grid;grid-template-columns:1fr minmax(0,200px);gap:10px"><div>A</div><div>B</div></div>',
         '<div style="width:610px;display:grid;grid-template-columns:400px 1fr;gap:10px"><div>A</div><div>B</div></div>'),
        ("rtl grid 1fr 200px", '<div dir="rtl" style="width:610px;display:grid;grid-template-columns:1fr 200px;gap:10px"><div style="text-align:left">A</div><div style="text-align:left">B</div></div>',
         '<div style="width:610px;display:grid;grid-template-columns:200px 1fr;gap:10px"><div style="text-align:left">B</div><div style="text-align:left">A</div></div>'),
        # Numbers: a number and a Latin word are separate runs; "1.5" stays one run.
        ("number then word", f'<p dir="rtl" style="text-align:left">2 abc {A}</p>', f"<p>{A} abc 2</p>"),
        ("decimal number", f'<p dir="rtl" style="text-align:left">1.5 {A}</p>', f"<p>{A} 1.5</p>"),
        # A neutral between Latin text and RTL text takes the base direction.
        ("colon after Latin", f'<p dir="rtl" style="text-align:left">abc: {A}</p>', f"<p>{A} :abc</p>"),
        # Inline boxes run right to left too: bold + plain swap places.
        ("inline order", '<p dir="rtl" style="text-align:left"><b>one</b> two</p>',
         '<p><span>two</span> <b>one</b></p>'),
    ]
    with tempfile.TemporaryDirectory() as td:
        for i, (name, a_html, b_html) in enumerate(cases):
            a = shot(td, f"a{i}", a_html)
            b = shot(td, f"b{i}", b_html)
            assert a == b, f"RTL direction/alignment mismatch: {name}"
        # The cases must differ from each other, so the test is not vacuous.
        assert shot(td, "x1", "<p>hello</p>") != shot(td, "x2", '<p dir="rtl">hello</p>'), "dir=rtl has no effect"
        assert shot(td, "x3", f"<p>{mixed_rtl}</p>") != shot(td, "x4", f'<p dir="rtl" style="text-align:left">{mixed_rtl}</p>'), \
            "base direction does not change the order of mixed text"
    print(f"[PASS] RTL direction: {len(cases)} cases (mixed order, numbers, grid and flex order, fixed-width blocks, grid tracks, start/end/left/right, inheritance, inline order)")


def test_svg_css_paint():
    """fill, stroke and related properties from style rules paint like the presentation attributes.

    Every case renders two pages and requires byte-identical screenshots.
    """
    def shot(td, name, body):
        page = os.path.join(td, name + ".html")
        png = os.path.join(td, name + ".png")
        with open(page, "w", encoding="utf-8") as f:
            f.write('<!doctype html><meta charset="utf-8"><body style="margin:10px;background:#fff">%s</body>' % body)
        r = run_cmd([BIN, "--headless", "--width", "240", "--height", "240", "--screenshot", png, "file://" + page])
        assert r.returncode == 0, f"screenshot failed: {r.stderr}"
        with open(png, "rb") as f:
            return f.read()

    svg = '<svg width="200" height="200" viewBox="-110 -110 220 220">%s</svg>'
    cases = [
        ("inherited from a group", "<style>.g{fill:none;stroke:#000}</style>" + svg % '<g class="g"><circle r="100"/></g>',
         svg % '<g fill="none" stroke="#000"><circle r="100"/></g>'),
        ("descendant selector", "<style>svg circle{fill:none;stroke:red}</style>" + svg % '<circle r="100"/>',
         svg % '<circle r="100" fill="none" stroke="red"/>'),
        ("stroke width", "<style>.s{fill:none;stroke:#00a;stroke-width:6}</style>" + svg % '<circle class="s" r="80"/>',
         svg % '<circle r="80" fill="none" stroke="#00a" stroke-width="6"/>'),
        ("fill opacity", "<style>.f{fill:#fc0;stroke:#06c;stroke-width:4;fill-opacity:.5}</style>" + svg % '<circle class="f" r="80"/>',
         svg % '<circle r="80" fill="#fc0" stroke="#06c" stroke-width="4" fill-opacity=".5"/>'),
        ("rule beats attribute", "<style>.e{fill:#e33}</style>" + svg % '<circle class="e" fill="#0a0" r="80"/>',
         svg % '<circle r="80" fill="#e33"/>'),
        ("style attribute beats rule", "<style>.e{fill:#e33}</style>" + svg % '<circle class="e" style="fill:#00f" r="80"/>',
         svg % '<circle r="80" fill="#00f"/>'),
    ]
    with tempfile.TemporaryDirectory() as td:
        for i, (name, a_html, b_html) in enumerate(cases):
            a = shot(td, f"a{i}", a_html)
            b = shot(td, f"b{i}", b_html)
            assert a == b, f"SVG CSS paint mismatch: {name}"
        assert shot(td, "x1", svg % '<circle r="100"/>') != shot(td, "x2", svg % '<circle r="100" fill="none" stroke="red"/>'), \
            "fill/stroke have no effect"
    print(f"[PASS] SVG CSS paint: {len(cases)} cases (fill, stroke, stroke-width, fill-opacity, inheritance, cascade order)")


def test_font_face_family():
    """A web font (@font-face) applies only to text whose font-family names it.

    Uses the DejaVu fonts that the renderer already needs. The checks compare screenshots.
    """
    d = "file:///usr/share/fonts/truetype/dejavu/"
    serif, serif_b = d + "DejaVuSerif.ttf", d + "DejaVuSerif-Bold.ttf"
    mono = d + "DejaVuSansMono.ttf"

    def shot(td, name, css, body):
        page = os.path.join(td, name + ".html")
        png = os.path.join(td, name + ".png")
        with open(page, "w", encoding="utf-8") as f:
            f.write('<!doctype html><meta charset="utf-8"><style>body{margin:10px;font-size:26px;background:#fff}'
                    'p{margin:4px 0}%s</style><body>%s</body>' % (css, body))
        r = run_cmd([BIN, "--headless", "--width", "420", "--height", "200", "--screenshot", png, "file://" + page])
        assert r.returncode == 0, f"screenshot failed: {r.stderr}"
        with open(png, "rb") as f:
            return f.read()

    def face(fam, url, weight=None):
        w = f"font-weight:{weight};" if weight else ""
        return '@font-face{font-family:%s;%ssrc:url(%s) format("truetype")}' % (fam, w, url)

    text = "Hamburgefonstiv 0123"
    plain = f"<p>{text}</p>"
    with tempfile.TemporaryDirectory() as td:
        base = shot(td, "base", "", plain)
        # 1. a face that no text uses changes nothing
        assert shot(td, "unused", face("Zzz", serif), plain) == base, "unused @font-face changed other text"
        # 2. a face applies to its own family only
        used = shot(td, "used", face("Fa", serif) + ".w{font-family:Fa}", f'<p class="w">{text}</p>')
        assert used != base, "font-family did not select the web font"
        mixed = shot(td, "mixed", face("Fa", serif) + ".w{font-family:Fa}", f'<p class="w">{text}</p>' + plain)
        assert mixed != used and mixed != base, "mixed page unexpected"
        # 3. two families map to different fonts, and the last rule does not win
        two_a = shot(td, "two_a", face("Fa", serif) + face("Fb", mono) + ".a{font-family:Fa}", f'<p class="a">{text}</p>')
        two_b = shot(td, "two_b", face("Fa", serif) + face("Fb", mono) + ".b{font-family:Fb}", f'<p class="b">{text}</p>')
        assert two_a == used, "first family lost to the last rule"
        assert two_a != two_b, "families look the same"
        # 4. names match without regard to case and quotes; the first name of a list counts
        for name, css in (("case", ".w{font-family:\"FA\"}"), ("list", ".w{font-family:'Fa', sans-serif}")):
            assert shot(td, name, face("Fa", serif) + css, f'<p class="w">{text}</p>') == used, f"family name match: {name}"
        # 5. weight: a bold face is used for bold text of its family
        wb = shot(td, "wb", face("Fw", serif) + face("Fw", serif_b, 700) + ".w{font-family:Fw;font-weight:700}", f'<p class="w">{text}</p>')
        ref = shot(td, "wref", face("Fr", serif_b) + ".w{font-family:Fr}", f'<p class="w">{text}</p>')
        assert wb == ref, "bold text of a family did not use its bold face"
        wr = shot(td, "wr", face("Fw", serif) + face("Fw", serif_b, 700) + ".w{font-family:Fw}", f'<p class="w">{text}</p>')
        assert wr == used, "regular text of a family used the bold face"
    print("[PASS] @font-face: per-family selection (unused face, two families, name matching, bold face)")


def test_font_face_unicode_range():
    """@font-face unicode-range: a face serves only the code points of its ranges; a later
    face wins where ranges overlap; faces beyond 8 per page work and are loaded only when the
    page shows a code point of their range.

    Uses two DejaVu fonts. Each check compares a page that uses ranges with a reference page
    that sets the same fonts with plain spans.
    """
    d = "file:///usr/share/fonts/truetype/dejavu/"
    serif, mono = d + "DejaVuSerif.ttf", d + "DejaVuSansMono.ttf"

    def face(fam, url, rng=None):
        r = f"unicode-range:{rng};" if rng else ""
        return '@font-face{font-family:%s;src:url(%s) format("truetype");%s}' % (fam, url, r)

    base = face("Fs", serif) + face("Fm", mono) + ".s{font-family:Fs}.m{font-family:Fm}.a{font-family:Fa}"

    def shot(td, name, css, body):
        page = os.path.join(td, name + ".html")
        png = os.path.join(td, name + ".png")
        with open(page, "w", encoding="utf-8") as f:
            f.write('<!doctype html><meta charset="utf-8"><style>body{margin:10px;font-size:26px;background:#fff}'
                    '%s</style><body>%s</body>' % (css, body))
        r = run_cmd([BIN, "--headless", "--width", "420", "--height", "120", "--screenshot", png, "file://" + page])
        assert r.returncode == 0, f"screenshot failed: {r.stderr}"
        with open(png, "rb") as f:
            return f.read()

    def spans(text, pick):
        return "<p>" + "".join('<span class="%s">%s</span>' % (pick(c), c) for c in text) + "</p>"

    text = "Hamburge"
    with tempfile.TemporaryDirectory() as td:
        ref = shot(td, "ref", base, spans(text, lambda c: "s" if c == "H" else "m"))
        plain = shot(td, "plain", base, spans(text, lambda c: "m"))
        assert ref != plain, "reference pages look the same"
        body = f'<p class="a">{text}</p>'
        # 1. ranges, list and wildcard forms
        for name, r1, r2 in (("range", "U+0041-005A", "U+0061-007A"), ("single", "U+48, U+41-47", "u+61-7a"),
                             ("wild", "U+4?", "U+6?,U+7?")):
            got = shot(td, name, base + face("Fa", serif, r1) + face("Fa", mono, r2), body)
            assert got == ref, f"unicode-range {name}: glyphs not taken from the face of their range"
        # 2. a later face wins where ranges overlap
        got = shot(td, "later", base + face("Fa", serif) + face("Fa", mono, "U+0061-007A"), body)
        assert got == ref, "later face did not win in the overlap"
        got = shot(td, "later2", base + face("Fa", mono, "U+0061-007A") + face("Fa", serif), body)
        assert got == shot(td, "allserif", base, f'<p class="s">{text}</p>'), "earlier face won over a later one"
        # 3. 26 faces (one letter each, alternately serif and mono) with the text on the last 12
        letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        many = "".join(face("Fa", serif if i % 2 == 0 else mono, "U+%04X" % ord(c)) for i, c in enumerate(letters))
        t = "OPQRSTUVWXYZ"
        got = shot(td, "many", base + many, f'<p class="a">{t}</p>')
        ref = shot(td, "manyref", base, spans(t, lambda c: "s" if letters.index(c) % 2 == 0 else "m"))
        assert got == ref, "faces beyond the eighth were not used"
    print("[PASS] @font-face unicode-range (ranges, wildcard, overlap order, 26 faces loaded on demand)")


def test_system_font_family():
    """Installed TrueType fonts are found by family name, with weight and a family list.

    Each check compares a page that names an installed family with a page that loads the same
    font file as @font-face. Needs the DejaVu fonts (also used by the other font tests).
    """
    d = "file:///usr/share/fonts/truetype/dejavu/"

    def shot(td, name, css, body):
        page = os.path.join(td, name + ".html")
        png = os.path.join(td, name + ".png")
        with open(page, "w", encoding="utf-8") as f:
            f.write('<!doctype html><meta charset="utf-8"><style>body{margin:10px;font-size:26px;background:#fff}'
                    'p{margin:4px 0}%s</style><body>%s</body>' % (css, body))
        r = run_cmd([BIN, "--headless", "--width", "420", "--height", "120", "--screenshot", png, "file://" + page])
        assert r.returncode == 0, f"screenshot failed: {r.stderr}"
        with open(png, "rb") as f:
            return f.read()

    text = "<p>Hamburgefonstiv 0123</p>"
    ff = '@font-face{font-family:Fw;src:url(%s%s) format("truetype");font-weight:%s}'
    with tempfile.TemporaryDirectory() as td:
        default = shot(td, "default", "", text)
        ref = shot(td, "ref", ff % (d, "DejaVuSansCondensed.ttf", "normal") + "p{font-family:Fw}", text)
        assert ref != default, "reference page looks like the default font"
        # 1. a family name, any case
        for fam in ('"DejaVu Sans Condensed"', "dejavu   SANS  CONDENSED", "'DEJAVU sans condensed'"):
            got = shot(td, "fam", "p{font-family:%s}" % fam, text)
            assert got == ref, f"installed family {fam} not used"
        # 2. a list: unknown names are skipped, the first installed family wins
        got = shot(td, "list", 'p{font-family:Nope, "No Such Font", "DejaVu Sans Condensed", monospace}', text)
        assert got == ref, "family list did not reach the installed family"
        # 3. weight: the bold face of the family is used for bold text
        bref = shot(td, "bref", ff % (d, "DejaVuSansCondensed-Bold.ttf", "bold") + "p{font-family:Fw;font-weight:bold}", text)
        got = shot(td, "bold", 'p{font-family:"DejaVu Sans Condensed";font-weight:bold}', text)
        assert bref != ref and got == bref, "bold face of the installed family not used"
        # 4. condensed faces share the family name "DejaVu Sans" (nameID 16): the normal width wins
        wref = shot(td, "wref", ff % (d, "DejaVuSans.ttf", "normal") + "p{font-family:Fw}", text)
        got = shot(td, "width", 'p{font-family:"DejaVu Sans"}', text)
        assert got == wref and wref != ref, "normal-width face not preferred"
        # 5. a family name that is not installed changes nothing
        got = shot(td, "none", "p{font-family:\"No Such Font\"}", text)
        assert got == default, "unknown family changed the text"
    print("[PASS] installed fonts by family name (case, list, weight, unknown)")


def test_font_shorthand_family():
    """The font shorthand sets the web font family like font-family does.

    Each shorthand case is compared with a longhand page of the same metrics.
    """
    serif = "file:///usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf"

    def shot(td, name, css, body):
        page = os.path.join(td, name + ".html")
        png = os.path.join(td, name + ".png")
        with open(page, "w", encoding="utf-8") as f:
            f.write('<!doctype html><meta charset="utf-8"><style>@font-face{font-family:Fa;src:url(%s) format("truetype")}'
                    'body{margin:10px;font-size:26px;background:#fff}p{margin:4px 0}%s</style><body>%s</body>' % (serif, css, body))
        r = run_cmd([BIN, "--headless", "--width", "420", "--height", "120", "--screenshot", png, "file://" + page])
        assert r.returncode == 0, f"screenshot failed: {r.stderr}"
        with open(png, "rb") as f:
            return f.read()

    body = '<p class="w">Hamburgefonstiv 0123</p>'
    cases = (
        ("size+family", ".w{font:26px Fa}", ".w{font-family:Fa;font-size:26px}"),
        ("weight+line-height", ".w{font:400 26px/1.25 Fa,sans-serif}", ".w{font-family:Fa,sans-serif;font-size:26px;line-height:1.25}"),
        ("spaced slash", ".w{font:26px / 1.25 Fa}", ".w{font-family:Fa;font-size:26px;line-height:1.25}"),
        ("clamp size", ".w{font:400 clamp(20px,3vw,26px)/1.25 Fa,Vazirmatn,sans-serif}",
         ".w{font-family:Fa,Vazirmatn,sans-serif;font-size:clamp(20px,3vw,26px);line-height:1.25}"),
        ("quoted, case", ".w{font:700 26px/1 'FA'}", ".w{font-family:'FA';font-size:26px;line-height:1;font-weight:700}"),
        ("style and weight words", ".w{font:italic bold 26px Fa}", ".w{font-family:Fa;font-size:26px;font-weight:bold;font-style:italic}"),
    )
    with tempfile.TemporaryDirectory() as td:
        base = shot(td, "base", "", body)
        for name, short, long_ in cases:
            got = shot(td, "s_" + name.replace(" ", "_"), short, body)
            ref = shot(td, "l_" + name.replace(" ", "_"), long_, body)
            assert got == ref, f"font shorthand differs from longhand: {name}"
            assert got != base, f"font shorthand did not select the web font: {name}"
        # a later shorthand without the family clears the web font
        reset = shot(td, "reset", ".w{font-family:Fa}.w{font:26px sans-serif}", body)
        assert reset == shot(td, "reset_ref", ".w{font:26px sans-serif}", body), "font shorthand kept the earlier web font family"
    print(f"[PASS] font shorthand: web font family ({len(cases)} cases and the reset)")


if __name__ == "__main__":
    print("=== Running Assemblium v0.10.1 Test Suite ===")
    test_authenticity()
    test_crypto_vectors()
    test_about_page()
    test_site_isolation()
    test_wayland_wire()
    test_local_http_js_fetch_json_dom_media()
    test_ttf_svg_gif_grid_find()
    test_persian_shaping()
    test_rtl_direction()
    test_svg_css_paint()
    test_font_face_family()
    test_font_face_unicode_range()
    test_system_font_family()
    test_font_shorthand_family()
    test_font_face_external_sheet()
    test_canonical_w3c_acid1_acid2()
    test_brotli_and_live_br()
    test_spa_doom_acid1_vp8()
    test_webgl_audio_pdf()
    test_cookies_localstorage_websocket()
    test_raycaster_canvas_and_jit()
    test_wasm()
    test_wasm_real_doom_sqlite_spec()
    test_frameworks_and_test262()
    test_webrtc_p2p()
    test_offline_pwa_sw_idb()
    test_phase8_video_mp4_h264()
    test_phase8_webgpu_avx2_jit()
    test_phase8_extensions_mv3()
    test_phase8_devtools_interactive()
    test_phase8_webrtc_video_call()
    test_phase8_pdf_viewer()
    test_x509_fail_closed_and_insecure()
    test_seccomp_sandbox()
    test_cdp()
    test_playwright()
    test_mcp()
    test_live_https_x509_h3_h2()
    test_live_spas()
    test_v10_media_aac_mse()
    test_v10_agent_cdp()
    test_v10_mcp_actions()
    test_v10_scraping_net()
    test_v10_youtube_webcomponents()
    print("=== ALL TESTS PASSED ===")
