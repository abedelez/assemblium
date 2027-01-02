#!/usr/bin/env python3
"""Form submission tests (MCP interface + a local server that logs requests).

Usage: test_forms.py BIN [test_name ...]
Every request body is compared byte for byte with what Python builds from the
same data.
"""

import base64
import email
import email.policy
import http.server
import io
import json
import os
import select
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from urllib.parse import quote_plus


class Mcp:
    def __init__(self, binary):
        self.proc = subprocess.Popen([binary, "--mcp"], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self._id = 0

    def call(self, name, args):
        self._id += 1
        req = {"jsonrpc": "2.0", "id": self._id, "method": "tools/call",
               "params": {"name": name, "arguments": args}}
        self.proc.stdin.write((json.dumps(req) + "\n").encode())
        self.proc.stdin.flush()
        r, _, _ = select.select([self.proc.stdout], [], [], 15)
        assert r, "MCP timeout"
        resp = json.loads(self.proc.stdout.readline().decode())
        assert resp["id"] == self._id, resp
        return resp["result"]

    def close(self):
        try:
            self.proc.stdin.close()
            self.proc.wait(timeout=5)
        except Exception:
            self.proc.kill()


class Site:
    """Serves PAGES[path] for GET and records every request."""

    def __init__(self, pages):
        site = self
        self.pages = pages
        self.log = []

        class H(http.server.BaseHTTPRequestHandler):
            def _do(self):
                n = int(self.headers.get("Content-Length") or 0)
                body = self.rfile.read(n) if n else b""
                site.log.append((self.command, self.path,
                                 self.headers.get("Content-Type"), body))
                page = site.pages.get(self.path.split("?")[0])
                if page is None:
                    page = b"<html><body>ok</body></html>"
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(page)))
                self.send_header("Connection", "close")
                self.end_headers()
                self.wfile.write(page)

            do_GET = do_POST = _do

            def log_message(self, *a):
                pass

        self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
        self.base = "http://127.0.0.1:%d" % self.srv.server_address[1]
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()

    def close(self):
        self.srv.shutdown()


def run_page(binary, html, steps, file_cache=[0]):
    """Open html (served at /f), run steps [(tool, args)], return the request log
    entries made after the page load."""
    site = Site({"/f": html.encode()})
    mcp = Mcp(binary)
    try:
        r = mcp.call("assemblium_navigate", {"url": site.base + "/f"})
        assert not r.get("isError"), r
        before = len(site.log)
        for tool, args in steps:
            r = mcp.call(tool, args)
            assert not r.get("isError"), (tool, args, r)
        return site.log[before:]
    finally:
        mcp.close()
        site.close()


def enc(pairs):
    """application/x-www-form-urlencoded as WHATWG defines it (* kept, ~ escaped)."""
    return "&".join(quote_plus(k, safe="*").replace("~", "%7E") + "=" +
                    quote_plus(v, safe="*").replace("~", "%7E")
                    for k, v in pairs).encode()


def click(sel):
    return ("assemblium_click", {"selector": sel})


def typ(sel, text):
    return ("assemblium_type", {"selector": sel, "text": text})


# ---------------------------------------------------------------- stage 1 --
FORM1 = """<!doctype html><html><body>
<form method=post action=/post>
<input name=user>
<input type=hidden name=h value="a&b=c~*">
<input type=password name=pw value=sekret>
<textarea name=msg></textarea>
<textarea name=pre>
line1
line2&amp;x</textarea>
<textarea name=dis disabled>no</textarea>
<select name=sel><option value=a>A</option><option value=b selected>B</option></select>
<select name=s2><option>First   text</option><option>Second</option></select>
<select name=ms multiple><option value=1 selected>1</option><option value=2>2</option><option value=3 selected>3</option><option value=4 selected disabled>4</option></select>
<select name=nameless_off disabled><option value=x>x</option></select>
<input value=nonamed>
<input name=off disabled value=no>
<input type=reset name=rs value=r>
<input type=button name=bt value=b>
<input type=submit name=go value=Go>
<button type=submit name=b1 value=B1>One</button>
<button name=b2 value=B2>Two</button>
<button type=button name=b3 value=B3>Three</button>
</form></body></html>"""


def test_form_textarea_select(binary):
    base = [("user", "alice"), ("h", "a&b=c~*"), ("pw", "sekret"),
            ("msg", "line one"), ("pre", "line1\r\nline2&x"),
            ("sel", "b"), ("s2", "First text"), ("ms", "1"), ("ms", "3")]
    for button, extra in (("input[name=go]", ("go", "Go")),
                          ("button[name=b1]", ("b1", "B1")),
                          ("button[name=b2]", ("b2", "B2"))):
        log = run_page(binary, FORM1, [typ("input[name=user]", "alice"),
                                       typ("textarea[name=msg]", "line one"),
                                       click(button)])
        assert len(log) == 1, log
        method, path, ctype, body = log[0]
        assert method == "POST" and path == "/post", log
        assert ctype == "application/x-www-form-urlencoded", ctype
        want = enc(base + [extra])
        assert body == want, (button, body, want)
    # a type=button never submits its own name (the click still submits the form)
    log = run_page(binary, FORM1, [click("button[name=b3]")])
    assert b"b3=" not in log[0][3], log
    # GET form: query string, no body
    get = FORM1.replace("method=post", "method=get")
    log = run_page(binary, get, [typ("textarea[name=msg]", "x y"), click("input[name=go]")])
    assert len(log) == 1 and log[0][0] == "GET", log
    q = log[0][1].split("?", 1)[1].encode()
    assert q.startswith(b"user=&h=a%26b%3Dc%7E*&pw=sekret&msg=x+y&pre=line1%0D%0Aline2%26x&sel=b"), q
    # one newline after <textarea> is dropped, a second one is kept; unclosed
    # <option> tags and <optgroup> work; submit without a value sends "go="
    edge = """<form method=post action=/p><textarea name=a>

x</textarea><textarea name=b></textarea><textarea name=c>
</textarea>
<select name=u><option value=1>one<option value=2 selected>two<option value=3>three</select>
<select name=g><optgroup label=L><option>in group</option></optgroup></select>
<input type=submit name=go></form>"""
    log = run_page(binary, edge, [click("input[name=go]")])
    want = enc([("a", "\r\nx"), ("b", ""), ("c", ""), ("u", "2"), ("g", "in group"), ("go", "")])
    assert log[0][3] == want, (log, want)


# ---------------------------------------------------------------- stage 2 --
FORM2 = """<!doctype html><html><body>
<form method=%s action=/p>
<input name=q>
<input type=checkbox name=c1 value=yes>
<input type=checkbox name=c2 value=yes checked>
<input type=checkbox name=c3>
<input type=checkbox name=c4 checked>
<input type=radio name=r value=1><input type=radio name=r value=2 checked><input type=radio name=r value=3>
<input type=radio name=s value=a><input type=radio name=s value=b>
<input type=submit name=go value=Go>
</form>
<form method=%s action=/p2>
<input type=radio name=r value=other checked>
<input type=submit name=go2 value=Go2>
</form>
</body></html>"""


def test_form_unchecked_radio(binary):
    # unchecked checkbox/radio are not sent; checked checkbox without value is "on"
    log = run_page(binary, FORM2 % ("post", "post"), [typ("input[name=q]", "hello"),
                                                      click("input[name=go]")])
    want = enc([("q", "hello"), ("c2", "yes"), ("c4", "on"), ("r", "2"), ("go", "Go")])
    assert log[0][3] == want, (log, want)
    # GET: same rule in the query string
    log = run_page(binary, FORM2 % ("get", "get"), [typ("input[name=q]", "hello"),
                                                    click("input[name=go]")])
    assert log[0][1] == "/p?" + enc([("q", "hello"), ("c2", "yes"), ("c4", "on"), ("r", "2"),
                                     ("go", "Go")]).decode(), log
    # clicking a radio clears the others of the group; other forms are untouched
    steps = [click("input[value='1']"), click("input[name=s][value=a]"),
             click("input[name=c1]"), click("input[name=c2]"), click("input[name=go]")]
    log = run_page(binary, FORM2 % ("post", "post"), steps)
    want = enc([("q", ""), ("c1", "yes"), ("c4", "on"), ("r", "1"), ("s", "a"), ("go", "Go")])
    assert log[0][3] == want, (log, want)
    # clicking the same radio again keeps it checked; clicking another moves the group
    steps = [click("input[value='3']"), click("input[value='3']"), click("input[name=go]")]
    log = run_page(binary, FORM2 % ("post", "post"), steps)
    assert b"r=3&" in log[0][3] and b"r=2" not in log[0][3] and b"r=1" not in log[0][3], log
    # the second form keeps its own radio of the same name
    steps = [click("input[value='1']"), click("input[name=go2]")]
    log = run_page(binary, FORM2 % ("post", "post"), steps)
    assert log[0][1] == "/p2" and log[0][3] == enc([("r", "other"), ("go2", "Go2")]), log


# ---------------------------------------------------------------- stage 3 --
def multipart_expected(ctype, parts):
    """Body Python would build: parts = [(name, filename|None, mime|None, bytes)]."""
    b = ctype.split("boundary=", 1)[1].encode()
    out = b""
    for name, fname, mime, data in parts:
        out += b"--" + b + b"\r\n"
        out += b'Content-Disposition: form-data; name="' + name.encode() + b'"'
        if fname is not None:
            out += b'; filename="' + fname.encode() + b'"'
        out += b"\r\n"
        if mime:
            out += b"Content-Type: " + mime.encode() + b"\r\n"
        out += b"\r\n" + data + b"\r\n"
    return out + b"--" + b + b"--\r\n"


def parse_multipart(ctype, body):
    """Cross-check with the stdlib MIME parser: [(name, filename, bytes)]."""
    msg = email.message_from_bytes(b"Content-Type: " + ctype.encode() + b"\r\n\r\n" + body,
                                   policy=email.policy.HTTP)
    return [(p.get_param("name", header="content-disposition"), p.get_filename(),
             p.get_payload(decode=True)) for p in msg.iter_parts()]


FORM3 = """<!doctype html><html><body>
<form method=post action=/up enctype="multipart/form-data">
<input name=note> <textarea name=ta>t1
t2</textarea>
<input type=file name=doc> <input type=file name=img> <input type=file name=none>
<input type=checkbox name=c checked>
<input type=hidden name='we"ird&#10;name' value=v>
<input type=submit name=go value=Go>
</form></body></html>"""


def test_form_multipart(binary):
    tmp = tempfile.mkdtemp()
    f1 = os.path.join(tmp, "up.txt")
    data1 = b"line1\r\nline2\n\x00\xff\x80 tail"
    open(f1, "wb").write(data1)
    f2 = os.path.join(tmp, "pic.PNG")
    data2 = bytes(range(256)) * 4
    open(f2, "wb").write(data2)
    steps = [typ("input[name=note]", "my note"), typ("input[name=doc]", f1),
             typ("input[name=img]", f2), click("input[name=go]")]
    log = run_page(binary, FORM3, steps)
    assert len(log) == 1, log
    method, path, ctype, body = log[0]
    assert method == "POST" and path == "/up", log
    assert ctype.startswith("multipart/form-data; boundary="), ctype
    boundary = ctype.split("boundary=", 1)[1]
    assert len(boundary) >= 16 and '"' not in boundary and body.count(b"--" + boundary.encode()) == 9, boundary
    want = multipart_expected(ctype, [
        ("note", None, None, b"my note"),
        ("ta", None, None, b"t1\r\nt2"),
        ("doc", "up.txt", "text/plain", data1),
        ("img", "pic.PNG", "image/png", data2),
        ("none", "", "application/octet-stream", b""),
        ("c", None, None, b"on"),
        ('we%22ird%0Aname', None, None, b"v"),
        ("go", None, None, b"Go"),
    ])
    assert body == want, (body[:300], want[:300])
    got = parse_multipart(ctype, body)
    assert got[2] == ("doc", "up.txt", data1) and got[3] == ("img", "pic.PNG", data2), got
    assert got[4] == ("none", "", b""), got
    # two submissions use different boundaries
    log2 = run_page(binary, FORM3, steps)
    assert log2[0][2] != ctype

    # formenctype on the submit button wins over the form's urlencoded enctype
    page = FORM3.replace(' enctype="multipart/form-data"', "").replace(
        "<input type=submit name=go value=Go>",
        "<button name=go formenctype='multipart/form-data' value=Go>x</button>")
    page = page.replace("<form ", "<form enctype='application/x-www-form-urlencoded' ", 1)
    log = run_page(binary, page, [typ("input[name=doc]", f1), click("button[name=go]")])
    assert log[0][2].startswith("multipart/form-data; boundary="), log
    # without multipart enctype a file input sends only the file name (HTML spec)
    page = FORM3.replace(' enctype="multipart/form-data"', "")
    log = run_page(binary, page, [typ("input[name=doc]", f1), click("input[name=go]")])
    assert log[0][2] == "application/x-www-form-urlencoded", log
    assert log[0][3] == enc([("note", ""), ("ta", "t1\r\nt2"), ("doc", "up.txt"), ("img", ""),
                             ("none", ""), ("c", "on"), ("we\"ird\nname", "v"), ("go", "Go")]), log
    # GET never sends file bytes either, only the file name
    page = page.replace("method=post", "method=get")
    log = run_page(binary, page, [typ("input[name=doc]", f1), click("input[name=go]")])
    assert log[0][0] == "GET" and "doc=up.txt&img=&none=&" in log[0][1], log

    # a value attribute is not a file choice: nothing from disk is sent
    secret = os.path.join(tmp, "secret.txt")
    open(secret, "wb").write(b"TOPSECRET")
    page = FORM3.replace("<input type=file name=doc>",
                         "<input type=file name=doc value='%s'>" % secret)
    log = run_page(binary, page, [click("input[name=go]")])
    assert b"TOPSECRET" not in log[0][3] and b'name="doc"; filename=""' in log[0][3], log

    # unreadable, missing, too large (> 8 MiB): no request is sent
    for bad in (os.path.join(tmp, "missing.bin"), tmp):
        log = run_page(binary, FORM3, [typ("input[name=doc]", bad), click("input[name=go]")])
        assert log == [], log
    big = os.path.join(tmp, "big.bin")
    with open(big, "wb") as f:
        f.truncate(8 * 1024 * 1024 + 1)
    log = run_page(binary, FORM3, [typ("input[name=doc]", big), click("input[name=go]")])
    assert log == [], len(log)
    with open(big, "wb") as f:
        f.truncate(8 * 1024 * 1024)
    log = run_page(binary, FORM3, [typ("input[name=doc]", big), click("input[name=go]")])
    assert len(log) == 1 and len(log[0][3]) > 8 * 1024 * 1024, len(log)
    # clearing the choice (empty text) sends an empty part again
    log = run_page(binary, FORM3, [typ("input[name=doc]", f1), typ("input[name=doc]", ""),
                                   click("input[name=go]")])
    assert b'name="doc"; filename=""' in log[0][3], log


def test_form_file_render(binary):
    """The file control is drawn like a button with its label (same pixels)."""
    from PIL import Image
    tmp = tempfile.mkdtemp()
    f1 = os.path.join(tmp, "up.txt")
    open(f1, "wb").write(b"x")

    def shot(html, steps):
        site = Site({"/f": html.encode()})
        mcp = Mcp(binary)
        try:
            mcp.call("assemblium_navigate", {"url": site.base + "/f"})
            for tool, args in steps:
                mcp.call(tool, args)
            r = mcp.call("assemblium_screenshot", {"width": 400, "height": 200})
            return Image.open(io.BytesIO(base64.b64decode(r["content"][0]["data"]))).convert("RGB")
        finally:
            mcp.close()
            site.close()

    page = "<body><form><input type=%s %s></form></body>"
    for label, steps in (("Choose File - No file chosen", []),
                         ("Choose File - up.txt", [typ("input", f1)])):
        a = shot(page % ("file", ""), steps)
        b = shot(page % ("button", "value='%s'" % label), [])
        assert a.tobytes() == b.tobytes(), label
    # and it is not a text box any more
    plain = shot(page % ("text", ""), [])
    assert plain.tobytes() != shot(page % ("file", ""), []).tobytes()


def test_form_file_cdp(binary):
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from test_cdp import MinimalWSClient, pick_free_port
    tmp = tempfile.mkdtemp()
    f1 = os.path.join(tmp, "cdp.json")
    data = b'{"a": 1}\r\n'
    open(f1, "wb").write(data)
    site = Site({"/f": FORM3.encode()})
    port = pick_free_port()
    proc = subprocess.Popen([binary, "--headless", "--remote-debugging-port=%d" % port,
                             "--width", "800", "--height", "600"],
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    try:
        for _ in range(100):
            try:
                urllib.request.urlopen("http://127.0.0.1:%d/json/version" % port, timeout=1).read()
                break
            except Exception:
                time.sleep(0.05)
        ws = MinimalWSClient("127.0.0.1", port, "/devtools/page/1")
        ws.call("Page.enable")
        ws.call("Page.navigate", {"url": site.base + "/f"})
        ws.call("DOM.getDocument")
        q = ws.call("DOM.querySelector", {"nodeId": 1, "selector": "input[name=doc]"})
        nid = q["result"]["nodeId"]
        assert nid > 0, q
        r = ws.call("DOM.setFileInputFiles", {"files": [f1], "nodeId": nid})
        assert "error" not in r, r
        g = ws.call("DOM.querySelector", {"nodeId": 1, "selector": "input[name=go]"})["result"]["nodeId"]
        q = ws.call("DOM.getContentQuads", {"nodeId": g})["result"]["quads"][0]
        x = (q[0] + q[4]) / 2
        y = (q[1] + q[5]) / 2
        for t in ("mousePressed", "mouseReleased"):
            ws.call("Input.dispatchMouseEvent", {"type": t, "x": x, "y": y, "button": "left",
                                                 "clickCount": 1})
        for _ in range(100):
            if len(site.log) > 1:
                break
            time.sleep(0.05)
        site.log.pop(0)  # the page load
        assert len(site.log) == 1, site.log
        assert site.log[0][0] == "POST", site.log
        ctype, body = site.log[0][2], site.log[0][3]
        got = parse_multipart(ctype, body)
        assert ("doc", "cdp.json", data) in got, got
        assert b"Content-Type: application/json\r\n" in body
        ws.close()
    finally:
        proc.terminate()
        proc.wait(timeout=5)
        site.close()


TESTS = {
    "test_form_textarea_select": test_form_textarea_select,
    "test_form_unchecked_radio": test_form_unchecked_radio,
    "test_form_multipart": test_form_multipart,
    "test_form_file_render": test_form_file_render,
    "test_form_file_cdp": test_form_file_cdp,
}

if __name__ == "__main__":
    binary = sys.argv[1]
    names = sys.argv[2:] or list(TESTS)
    for n in names:
        TESTS[n](binary)
        print("[PASS]", n)
