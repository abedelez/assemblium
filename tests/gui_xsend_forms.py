#!/usr/bin/env python3
"""Real-window click test for checkboxes, radios and submit buttons (issues #42, #43).

Starts Assemblium on the X display (WAYLAND_DISPLAY removed, so it uses X11) and
sends ButtonPress/ButtonRelease/KeyPress with XSendEvent to the app window only.
It does not move the real mouse. The window shows for a few seconds per scenario.
Skipped (exit 0) when there is no X display, python-xlib or PIL.
Usage: gui_xsend_forms.py [binary]     env: DISPLAY (default :0), GUI_OUT=<dir for screenshots>
"""
import http.server, os, subprocess, sys, tempfile, threading, time, urllib.parse

try:
    import Xlib.display, Xlib.X as X, Xlib.protocol.event as XE, Xlib.XK as XK
    from PIL import Image
    DISP_NAME = os.environ.get("DISPLAY") or ":0"
    disp = Xlib.display.Display(DISP_NAME)
except Exception as e:
    print("[SKIP] gui_xsend_forms: no X display or python-xlib/PIL:", e)
    sys.exit(0)

BIN = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "./assemblium")
OUT = os.environ.get("GUI_OUT") or tempfile.mkdtemp(prefix="guixsend")
os.makedirs(OUT, exist_ok=True)
TOP = 74  # page content starts this many px below the top of the client window
LOG = []

# preventDefault through addEventListener (inline onclick="event.preventDefault()" is not supported by the JS engine)
PD = "<script>document.getElementById('pd').addEventListener('click',function(e){e.preventDefault()})</script>"
def box(x, y, extra):  # absolutely placed control, so coordinates do not depend on layout
    return f'<div style="position:absolute;left:{x}px;top:{y}px">{extra}</div>'

# scenario "chk": checkboxes and radio groups (state compared with the "ref*" pages)
def chk_page(a1=0, a2=1, b1=0, b2=1, l1=0, l2=1, c1=0, c2=1, c3=0):
    ck = lambda v: " checked" if v else ""
    return ("<form id=f1 method=get action=/get>"
        + box(20, 20, f"<input type=checkbox name=c1{ck(c1)}>") + box(60, 20, f"<input type=checkbox name=c2{ck(c2)}>")
        + box(20, 60, f"<input type=radio name=r value=a1{ck(a1)}>") + box(60, 60, f"<input type=radio name=r value=a2{ck(a2)}>")
        + "</form><form id=f2 method=get action=/get>"
        + box(20, 100, f"<input type=radio name=r value=b1{ck(b1)}>") + box(60, 100, f"<input type=radio name=r value=b2{ck(b2)}>")
        + "</form>"
        + box(20, 140, f"<input type=radio name=r value=l1{ck(l1)}>") + box(60, 140, f"<input type=radio name=r value=l2{ck(l2)}>")
        + box(20, 180, f"<input type=checkbox id=pd name=c3{ck(c3)}>")
        + PD)
# controls: name -> (x, y) of the control centre in css px
CTRL = {"c1": (26, 26), "c2": (66, 26), "a1": (26, 66), "a2": (66, 66), "b1": (26, 106), "b2": (66, 106),
        "l1": (26, 146), "l2": (66, 146), "c3": (26, 186)}

# scenario "sub": every submit variant is its own form at a fixed place
SUB = ("<form method=get action=/get>" + box(20, 20, "<input name=q type=text style='width:120px'>")
       + box(160, 20, "<input type=submit value=GoGet>") + "</form>"
       + "<form method=post action=/post>" + box(20, 60, "<input name=u type=text style='width:120px'>")
       + box(160, 60, "<input type=submit value=GoPost>") + "</form>"
       + "<form method=post action=/btn_default>" + box(20, 100, "<button>Default</button>") + "</form>"
       + "<form method=post action=/btn_submit>" + box(20, 140, "<button type=submit>BSubmit</button>") + "</form>"
       + "<form method=post action=/btn_button>" + box(20, 180, "<button type=button>BButton</button>") + "</form>"
       + "<form method=post action=/btn_reset>" + box(20, 220, "<button type=reset>BReset</button>") + "</form>"
       + "<form method=post action=/btn_prevent>" + box(20, 260, "<button id=pd>Prevent</button>" + PD) + "</form>"
       + "<form method=post action=/in_prevent>" + box(20, 300, "<input id=pd2 type=submit value=InPrevent>") + "</form>" + PD.replace("'pd'", "'pd2'")
       + "<form method=post action=/in_button>" + box(20, 340, "<input type=button value=InButton>") + "</form>"
       + "<form method=post action=/btn_dom>" + box(20, 380, "<button type=button onclick=\"document.title='GuiDomClicked'\">DomBtn</button>") + "</form>")
SUBCTRL = {"get_in": (60, 26), "get_btn": (190, 26), "post_in": (60, 66), "post_btn": (190, 66), "btn_default": (45, 106),
           "btn_submit": (45, 146), "btn_button": (45, 186), "btn_reset": (45, 226), "btn_prevent": (45, 266),
           "in_prevent": (45, 306), "in_button": (45, 346), "btn_dom": (45, 386)}

# scenario "ta": a textarea in a GET form and one in a POST form, and a DOM button that reads textarea.value
def ta_page(method):
    return (f"<form method={method} action=/{method}>" + box(20, 20, "<textarea id=ta name=t style='width:200px;height:80px'></textarea>")
            + box(20, 120, "<input type=submit value=Send>") + "</form>"
            + box(120, 120, "<button type=button onclick=\"document.title='TaLen'+document.getElementById('ta').value.length\">Len</button>")
            + "<form method=get action=/enter>" + box(20, 170, "<input name=q type=text style='width:120px'>") + "</form>")
TA = {"ta": (100, 60), "send": (45, 126), "len": (140, 126), "enter_in": (60, 176)}

class H(http.server.BaseHTTPRequestHandler):
    def _r(self):
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n) if n else b""
        path = urllib.parse.urlsplit(self.path)
        LOG.append((self.command, self.path, body.decode("latin1")))
        parts = path.path.strip("/").split("/")
        q = dict(urllib.parse.parse_qsl(path.query))
        if parts[0] == "chk":
            html = chk_page(**{k: int(v) for k, v in q.items()})
        elif parts[0] == "ta":
            html = ta_page(parts[1][:-len(NONCE)] if parts[1].endswith(NONCE) else "get")
        elif parts[0] == "sub":
            html = SUB
        else:
            html = "<p>got " + self.path + "</p>"
        title = f"Gui{parts[0]}{parts[1] if len(parts) > 1 else ''}"
        out = f"<!doctype html><html><head><meta charset=utf-8><title>{title}</title></head><body style='margin:0'>{html}</body></html>".encode()
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(out))); self.end_headers(); self.wfile.write(out)
    do_GET = do_POST = _r
    def log_message(self, *a): pass

srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
PORT = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()
ENV = dict(os.environ); ENV.pop("WAYLAND_DISPLAY", None); ENV["DISPLAY"] = DISP_NAME; ENV["XDG_SESSION_TYPE"] = "x11"
NONCE = str(os.getpid())  # makes every window title unique to this run

def find_win(title):
    def walk(w, depth=0):
        try: kids = w.query_tree().children
        except Exception: return None
        for k in kids:
            try:
                nm = k.get_full_property(disp.intern_atom("_NET_WM_NAME"), 0)
                nm = nm.value.decode() if nm else (k.get_wm_name() or "")
            except Exception: nm = ""
            if title in nm: return k
            r = walk(k, depth + 1) if depth < 2 else None
            if r: return r
        return None
    return walk(disp.screen().root)

class App:
    def __init__(self, path, title):
        self.proc = subprocess.Popen([BIN, f"http://127.0.0.1:{PORT}{path}"], env=ENV,
                                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.win = None
        for _ in range(60):
            time.sleep(0.5)
            w = find_win(title)
            if w:
                kids = w.query_tree().children
                self.win = max(kids, key=lambda k: k.get_geometry().width * k.get_geometry().height) if kids else w
                break
        time.sleep(1.0)
        assert self.win, f"window {title} not found"
    def close(self):
        self.proc.terminate()
        try: self.proc.wait(5)
        except Exception: self.proc.kill()
    def shot(self, name=None):
        g = self.win.get_geometry()
        d = self.win.get_image(0, 0, g.width, g.height, X.ZPixmap, 0xffffffff)
        img = Image.frombytes("RGB", (g.width, g.height), d.data, "raw", "BGRX")
        if name: img.save(os.path.join(OUT, name + ".png"))
        return img
    def click(self, xy, wait=0.8):
        x, y = xy[0], xy[1] + TOP
        root = disp.screen().root
        for T, st in ((XE.ButtonPress, 0), (XE.ButtonRelease, 0x100)):
            ev = T(time=X.CurrentTime, root=root, window=self.win, same_screen=1, child=X.NONE,
                   root_x=x, root_y=y, event_x=x, event_y=y, state=st, detail=1)
            self.win.send_event(ev, event_mask=X.ButtonPressMask | X.ButtonReleaseMask, propagate=True)
        disp.sync(); time.sleep(wait)
    def type(self, s):
        root = disp.screen().root
        for ch in s:
            kc = disp.keysym_to_keycode(XK.string_to_keysym({" ": "space", "\n": "Return", "\b": "BackSpace"}.get(ch, ch)))
            for T in (XE.KeyPress, XE.KeyRelease):
                ev = T(time=X.CurrentTime, root=root, window=self.win, same_screen=1, child=X.NONE,
                       root_x=0, root_y=0, event_x=0, event_y=0, state=0, detail=kc)
                self.win.send_event(ev, event_mask=X.KeyPressMask | X.KeyReleaseMask, propagate=True)
            disp.sync(); time.sleep(0.05)
        time.sleep(0.3)

RESULTS = []
def check(name, expected, actual):
    ok = expected == actual
    RESULTS.append((name, expected, actual, ok))
    print(("PASS " if ok else "FAIL ") + f"{name}: expected {expected!r} actual {actual!r}", flush=True)

def crop(img, name):
    cx, cy = CTRL[name]
    return img.crop((cx - 9, cy + TOP - 9, cx + 9, cy + TOP + 9)).tobytes()

def chk_scenario():
    def ref(tag, **kw):
        q = urllib.parse.urlencode(kw)
        a = App(f"/chk/{tag}{NONCE}?{q}", f"Guichk{tag}{NONCE}")
        try: return a.shot("ref_" + tag)
        finally: a.close()
    # references: the state the page must reach, drawn by the same renderer from the checked attributes
    r1 = ref("r1", a1=1, a2=0, c1=1, c2=0)
    r2 = ref("r2", a1=1, a2=0, c1=1, c2=0, b1=1, b2=0, l1=1, l2=0)
    a = App(f"/chk/run{NONCE}", f"Guichkrun{NONCE}")
    try:
        start = a.shot("chk_0")
        for n in ("c1", "c2", "a1"): a.click(CTRL[n])
        s1 = a.shot("chk_1")
        # step 1 (click c1, c2, a1): c1 on, c2 off, a1 on, a2 off; the other forms are untouched
        for n in CTRL:
            check(f"chk step1 {n} pixels equal reference", True, crop(s1, n) == crop(r1, n))
        check("chk step1 c1 changed", True, crop(s1, "c1") != crop(start, "c1"))
        check("chk step1 a1 changed", True, crop(s1, "a1") != crop(start, "a1"))
        for n in ("b1", "l1", "c3"): a.click(CTRL[n])
        s2 = a.shot("chk_2")
        for n in CTRL:
            check(f"chk final {n} pixels equal reference", True, crop(s2, n) == crop(r2, n))
        check("chk final c3 (preventDefault) unchanged", True, crop(s2, "c3") == crop(start, "c3"))
    finally:
        a.close()

def sub_scenario(name, actions, want_requests, want_title=None):
    LOG.clear()
    a = App(f"/sub/{name}{NONCE}", f"Guisub{name}{NONCE}")
    try:
        for act in actions:
            if isinstance(act, str): a.type(act)
            else: a.click(act)
        time.sleep(1.2)
        a.shot("sub_" + name)
        check(f"sub {name} requests", want_requests, [(m, p.split("?")[0] + ("?" + p.split("?", 1)[1] if "?" in p else ""), b) for m, p, b in LOG if not p.startswith("/sub/")])
        if want_title:
            w = find_win(want_title)
            check(f"sub {name} title", True, w is not None)
    finally:
        a.close()

def ta_scenario(method):
    LOG.clear()
    a = App(f"/ta/{method}{NONCE}", f"Guita{method}{NONCE}")
    try:
        a.click(TA["ta"])
        a.type("abc\b\ncd")  # abc, Backspace, Enter, cd -> "ab" LF "cd"
        a.shot("ta_" + method)
        check(f"ta {method} Enter in textarea does not submit", [], [p for m, p, b in LOG if not p.startswith("/ta/")])
        a.click(TA["len"])
        check(f"ta {method} textarea.value length in JS", True, find_win("TaLen5") is not None)
        a.click(TA["send"]); time.sleep(1.2)
        want = [("GET", "/get?t=ab%0D%0Acd", "")] if method == "get" else [("POST", "/post", "t=ab%0D%0Acd")]
        check(f"ta {method} request", want, [(m, p, b) for m, p, b in LOG if not p.startswith("/ta/")])
    finally:
        a.close()

def enter_scenario():
    LOG.clear()
    a = App(f"/ta/enter{NONCE}", f"Guitaenter{NONCE}")
    try:
        a.click(TA["enter_in"]); a.type("hi\n"); time.sleep(1.2)
        check("input Enter still submits", [("GET", "/enter?q=hi", "")], [(m, p, b) for m, p, b in LOG if not p.startswith("/ta/")])
    finally:
        a.close()

def main():
    S = SUBCTRL
    chk_scenario()
    sub_scenario("get", [S["get_in"], "hello", S["get_btn"]], [("GET", "/get?q=hello", "")])
    sub_scenario("post", [S["post_in"], "alice", S["post_btn"]], [("POST", "/post", "u=alice")])
    sub_scenario("bdefault", [S["btn_default"]], [("POST", "/btn_default", "")])
    sub_scenario("bsubmit", [S["btn_submit"]], [("POST", "/btn_submit", "")])
    sub_scenario("bbutton", [S["btn_button"]], [])
    sub_scenario("breset", [S["btn_reset"]], [])
    sub_scenario("bprevent", [S["btn_prevent"]], [])
    sub_scenario("inprevent", [S["in_prevent"]], [])
    sub_scenario("inbutton", [S["in_button"]], [])
    sub_scenario("bdom", [S["btn_dom"]], [], want_title="GuiDomClicked")
    ta_scenario("get")
    ta_scenario("post")
    enter_scenario()
    bad = [r for r in RESULTS if not r[3]]
    print(f"{len(RESULTS) - len(bad)}/{len(RESULTS)} checks passed; screenshots in {OUT}")
    srv.shutdown()
    sys.exit(1 if bad else 0)

main()
