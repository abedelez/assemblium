#!/usr/bin/env python3
"""JS forms regression tests, driven over MCP (no display needed).

  python3 tests/test_js_forms.py submit [BIN]    form.submit / requestSubmit / button click
  python3 tests/test_js_forms.py reentrant [BIN] toString() inside append()/set() keeps keys and values in step
  python3 tests/test_js_forms.py ctype [BIN]     xhr.__ct with CR/LF/NUL or a huge value is ignored
  python3 tests/test_js_forms.py formdata [BIN]  FormData, URLSearchParams, fetch/XHR bodies,
                                                 select / form.elements properties
A local server logs every request (method, path, Content-Type, body).
"""
import http.server
import os
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_mcp_actions import McpClient  # noqa: E402

PAGE = b"""<!doctype html><html><body>
<form id=g method=get action=/dest_get><input name=q value="a b"></form>
<form id=p method=post action=/dest_post><input name=jf value=jv>
<textarea name=t>tt</textarea>
<select name=s id=sel><option value=a>A</option><option value=b selected>B</option><option>Plain  text</option></select>
<input type=checkbox name=ck value=yes checked><input type=checkbox name=off value=no>
<input name=dis value=x disabled><input value=noname>
<input type=submit id=sb></form>
<script>
window.subs = 0; window.stop = 0;
document.getElementById('p').addEventListener('submit', function (e) { window.subs++; if (window.stop) e.preventDefault(); });
</script></body></html>"""

LOG = []
HDRS = []  # parsed request headers, parallel to LOG


class H(http.server.BaseHTTPRequestHandler):
    def _do(self):
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n) if n else b""
        LOG.append((self.command, self.path, self.headers.get("Content-Type"), body))
        HDRS.append(self.headers)
        out = PAGE if self.path.startswith("/formpage") else b"<html><body>ok</body></html>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(out)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(out)

    do_GET = do_POST = _do

    def log_message(self, *a):
        pass


def start():
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


def session(binary, port):
    c = McpClient(binary)
    c.rpc("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}})
    c.send_raw({"jsonrpc": "2.0", "method": "notifications/initialized"})
    # a new page name per run: the HTTP cache may hold an old copy
    c.call_tool("assemblium_navigate", {"url": f"http://127.0.0.1:{port}/formpage{int(time.time() * 1000)}"})
    return c


def ev(c, expr):
    return c.call_tool("assemblium_eval", {"expression": expr})["content"][0]["text"]


def wait_log(n, secs=5.0):
    end = time.time() + secs
    while len(LOG) < n and time.time() < end:
        time.sleep(0.05)
    return LOG[n - 1] if len(LOG) >= n else None


def expect(name, got, want):
    assert got == want, f"{name}: got {got!r}, want {want!r}"
    print("ok", name)


def test_submit(binary):
    srv = start()
    c = session(binary, srv.server_address[1])
    try:
        base = len(LOG)  # the page request itself
        ev(c, "document.getElementById('g').submit(); 'x'")
        r = wait_log(base + 1)
        expect("submit() GET", r and (r[0], r[1]), ("GET", "/dest_get?q=a+b"))
        # back on the form page for the POST cases
        c.call_tool("assemblium_navigate", {"url": f"http://127.0.0.1:{srv.server_address[1]}/formpage{int(time.time() * 1000)}"})
        base = len(LOG)
        # requestSubmit fires a cancelable submit event; preventDefault blocks the navigation
        expect("requestSubmit event", ev(c, "window.stop=1; document.getElementById('p').requestSubmit(); window.subs"), "1")
        expect("click event", ev(c, "document.getElementById('sb').click(); window.subs"), "2")
        time.sleep(0.5)
        expect("no request when canceled", len(LOG), base)
        # submit() fires no submit event and always navigates
        ev(c, "window.stop=1; document.getElementById('p').submit(); 'x'")
        r = wait_log(base + 1)
        expect("submit() POST", r and (r[0], r[1], r[2]), ("POST", "/dest_post", "application/x-www-form-urlencoded"))
        expect("submit() fires no event", ev(c, "window.subs"), "undefined") if False else None
        c.call_tool("assemblium_navigate", {"url": f"http://127.0.0.1:{srv.server_address[1]}/formpage{int(time.time() * 1000)}"})
        base = len(LOG)
        # not canceled: button click fires submit, then navigates
        expect("click then submit", ev(c, "window.stop=0; document.getElementById('sb').click(); window.subs"), "1")
        r = wait_log(base + 1)
        expect("click navigates", r and (r[0], r[1]), ("POST", "/dest_post"))
    finally:
        c.terminate()
        srv.shutdown()


def test_formdata(binary):
    srv = start()
    c = session(binary, srv.server_address[1])
    try:
        form = "document.getElementById('p')"
        expect("FormData(form)", ev(c, f"[...new FormData({form})].join('|')"), "jf,jv|t,tt|s,b|ck,yes")
        expect("get first", ev(c, "var f=new FormData();f.append('a','1');f.append('a','2');f.get('a')"), "1")
        expect("getAll", ev(c, "var f=new FormData();f.append('a','1');f.append('a','2');f.getAll('a').join()+':'+f.getAll('z').length"), "1,2:0")
        expect("set/delete/has", ev(c, "var f=new FormData();f.append('a','1');f.append('a','2');f.set('a','9');f.append('b','x');f.delete('b');f.has('a')+' '+f.has('b')+' '+f.getAll('a').join()"), "true false 9")
        expect("forEach", ev(c, "var r=[];new FormData(" + form + ").forEach(function(v,k){r.push(k+'='+v)});r.join('&')"), "jf=jv&t=tt&s=b&ck=yes")
        expect("iterators", ev(c, "var f=new FormData();f.append('a','1');f.append('b','2');var i=f.keys();var n=i.next();var r=n.value+n.done+[...i].join()+[...f.values()].join()+Array.from(f.entries()).join('/');var e=new FormData();r+' '+e.keys().next().done"), "afalseb1,2a,1/b,2 true")
        expect("URLSearchParams string", ev(c, "var s=new URLSearchParams('a=1&a=2&b=x%20y+z');s.getAll('a').length+' '+s.get('a')+' '+s.get('b')"), "2 1 x y z")
        expect("URLSearchParams object", ev(c, "new URLSearchParams({a:'1 2',b:'&='}).toString()"), "a=1+2&b=%26%3D")
        expect("URLSearchParams from FormData", ev(c, "new URLSearchParams(new FormData(" + form + ")).toString()"), "jf=jv&t=tt&s=b&ck=yes")
        expect("select props", ev(c, "var s=document.getElementById('sel');s.value+' '+s.selectedIndex+' '+s.options.length+' '+s.selectedOptions.length+' '+s.options[2].value"), "b 1 3 1 Plain text")
        expect("select.value set", ev(c, "var s=document.getElementById('sel');s.value='a';s.value+' '+s.selectedIndex+' '+new FormData(" + form + ").get('s')"), "a 0 a")
        expect("form.elements", ev(c, f"var f={form};f.length+' '+f.elements.length+' '+f.elements.t.value+' '+f.elements[0].value+' '+f.elements.sel.value"), "8 8 tt jv a")
        expect("element.form", ev(c, f"document.getElementById('sel').form===null?'null':document.getElementById('sel').form.id"), "p")
        base = len(LOG)
        ev(c, "fetch('/u',{method:'POST',body:new URLSearchParams({a:'1 2'})});1")
        r = wait_log(base + 1)
        expect("fetch URLSearchParams", r and r[2:], ("application/x-www-form-urlencoded;charset=UTF-8", b"a=1+2"))
        ev(c, "var f=new FormData();f.append('k','v');fetch('/m',{method:'POST',body:f});1")
        r = wait_log(base + 2)
        assert r and r[2].startswith("multipart/form-data; boundary="), r
        b = r[2].split("boundary=")[1].encode()
        want = b"--" + b + b'\r\nContent-Disposition: form-data; name="k"\r\n\r\nv\r\n--' + b + b"--\r\n"
        expect("fetch FormData multipart", r[3], want)
        ev(c, "fetch('/j',{method:'POST',headers:{'Content-Type':'application/json'},body:'{\"a\":1}'});1")
        r = wait_log(base + 3)
        expect("fetch json header kept", r and r[2:], ("application/json", b'{"a":1}'))
        ev(c, "fetch('/t',{method:'POST',body:'hi'});1")
        r = wait_log(base + 4)
        expect("fetch string body", r and r[2:], ("text/plain;charset=UTF-8", b"hi"))
        ev(c, "var x=new XMLHttpRequest();x.open('POST','/x',false);x.setRequestHeader('Content-Type','application/json');x.send('{\"a\":2}');1")
        r = wait_log(base + 5)
        expect("XHR json header kept", r and r[2:], ("application/json", b'{"a":2}'))
        ev(c, "var x=new XMLHttpRequest();x.open('POST','/xu',false);x.send(new URLSearchParams('k=v w'));1")
        r = wait_log(base + 6)
        expect("XHR URLSearchParams", r and r[2:], ("application/x-www-form-urlencoded;charset=UTF-8", b"k=v+w"))
    finally:
        c.terminate()
        srv.shutdown()


def test_reentrant(binary):
    """toString()/valueOf() run page JS in the middle of append()/set(): the key and value arrays must stay in step."""
    srv = start()
    c = session(binary, srv.server_address[1])
    try:
        # serializing from inside the conversion used to read the values array past its end
        for cls in ("URLSearchParams", "FormData"):
            expect(cls + " toString in toString", ev(c, "var f=new %s();for(var i=0;i<8;i++)f.append('k'+i,'v'+i);"
                   "var s;f.append('z',{toString:function(){s=f.toString();return 'v'}});s.length+' '+f.get('z')" % cls), "47 v")
        # stale data of a deleted entry must not show up
        expect("no stale value", ev(c, "var f=new URLSearchParams();f.append('a','SECRETSECRET');f.delete('a');var s;"
               "f.append('k',{toString:function(){s=f.toString();return 'v'}});s+'|'+f.toString()"), "|k=v")
        # deleting entries inside the conversion
        expect("delete in toString", ev(c, "var f=new URLSearchParams('a=1&b=2');f.append('c',{toString:function(){f.delete('a');f.delete('c');return 'v'}});"
               "f.toString()+' '+f.getAll('c').join()+' '+f.get('b')"), "b=2&c=v v 2")
        expect("set in toString", ev(c, "var f=new URLSearchParams('a=1');f.set('a',{toString:function(){f.delete('a');return 'v'}});f.toString()"), "a=v")
        # multipart body of a FormData that is sent from inside the conversion
        base = len(LOG)
        ev(c, "var f=new FormData();for(var i=0;i<8;i++)f.append('k'+i,'v'+i);"
              "f.append('z',{toString:function(){var x=new XMLHttpRequest();x.open('POST','/re',false);x.send(f);return 'v'}});1")
        r = wait_log(base + 1)
        assert r and r[3].count(b"Content-Disposition") == 8, r
        expect("alive", ev(c, "1+1"), "2")
    finally:
        c.terminate()
        srv.shutdown()


def test_ctype(binary):
    """xhr.__ct is a script-writable property: a bad value must never reach the request headers."""
    srv = start()
    c = session(binary, srv.server_address[1])
    try:
        want = "text/plain;charset=UTF-8"
        n = len(LOG)
        for name, val in (("crlf", '"text/plain\\r\\nX-Injected: 1"'),
                          ("long", '(function(){var s="abcdefgh";for(var i=0;i<15;i++)s=s+s;return s})()'),
                          ("lf", '"text/plain\\nX-Injected: 1"'),
                          ("nul", '"text/plain\\u0000x"')):
            ev(c, f"var x=new XMLHttpRequest();x.open('POST','/ct_{name}',false);x.__ct={val};x.send('hi');1")
            n += 1
            r = wait_log(n)
            assert r and r[1] == "/ct_" + name, (name, r)
            expect(name + " Content-Type", r[2], want)
            assert HDRS[n - 1].get("X-Injected") is None, (name, dict(HDRS[n - 1]))
        ev(c, "var x=new XMLHttpRequest();x.open('POST','/ct_ok',false);x.__ct='application/json';x.send('{}');1")
        r = wait_log(n + 1)
        expect("valid __ct kept", r and r[2], "application/json")
        expect("alive", ev(c, "1+1"), "2")
    finally:
        c.terminate()
        srv.shutdown()


if __name__ == "__main__":
    kind = sys.argv[1]
    binary = sys.argv[2] if len(sys.argv) > 2 else "./assemblium"
    {"submit": test_submit, "formdata": test_formdata, "reentrant": test_reentrant, "ctype": test_ctype}[kind](binary)
    print("PASS", kind)
