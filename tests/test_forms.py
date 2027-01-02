#!/usr/bin/env python3
"""Form submission tests (MCP interface + a local server that logs requests).

Usage: test_forms.py BIN [test_name ...]
Every request body is compared byte for byte with what Python builds from the
same data.
"""

import http.server
import json
import os
import select
import subprocess
import sys
import threading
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


TESTS = {
    "test_form_textarea_select": test_form_textarea_select,
}

if __name__ == "__main__":
    binary = sys.argv[1]
    names = sys.argv[2:] or list(TESTS)
    for n in names:
        TESTS[n](binary)
        print("[PASS]", n)
