<div align="center">

<img src="demo/banner.png" alt="Assemblium — A Full Modern Web Browser in Under 1 MB of Pure x86-64 Assembly" width="100%">

<br><br>

**An experimental web &amp; AI-agent browser authored 100% directly in pure x86-64 NASM assembly — `< 1 MB` static binary, zero libc, zero C/C++/Rust, zero external libraries — shipping natively for Linux, Windows (Authenticode-signed), and macOS.**

> **Note:** Assemblium is an experimental browser engine built to explore how much of the modern web can fit in under 1 MB of pure assembly — it is **not** a Chrome/Chromium replacement for daily browsing. See [Honest Scope &amp; Explicit Limitations](#honest-scope) below for exact boundaries.

[![Binary Size](https://img.shields.io/badge/Linux%20ELF-944.6%20KB-0ea5e9?style=for-the-badge)](BENCHMARKS.md)
[![Dependencies](https://img.shields.io/badge/Shared%20Libs-0-10b981?style=for-the-badge)](#verify-zero-dependencies)
[![Platforms](https://img.shields.io/badge/OS-Linux%20%7C%20Windows%20%7C%20macOS-6366f1?style=for-the-badge)](#quick-start)
[![WASM Spec](https://img.shields.io/badge/WASM%20Spec-99.87%25-22d3ee?style=for-the-badge)](#verified-third-party-proofs)
[![Fuzzing](https://img.shields.io/badge/Fuzz%20Suite-185k%20Inputs%20%C2%B7%200%20Faults-f59e0b?style=for-the-badge)](#security-fuzzing--wx-verification)

<p>
  <a href="#live-demo">Demo</a> &middot;
  <a href="#assemblium-vs-headless-chromium">Benchmarks</a> &middot;
  <a href="#ai-agent--scraping-superpowers">AI Agents &amp; Scraping</a> &middot;
  <a href="#what-fits-in-under-1-mb">Features</a> &middot;
  <a href="#quick-start">Quick Start</a> &middot;
  <a href="#full-screenshot-gallery">Gallery</a> &middot;
  <a href="#under-the-hood">Under the Hood</a>
</p>

</div>

---

## Live Demo

<div align="center">
  <img src="demo/assemblium-demo.gif" alt="Assemblium v0.11.0 Live Demo" width="100%">
</div>

<br>

Everything below was fetched, parsed, hydrated via real unmodified page scripts, laid out, rasterized, and encoded into PNG **entirely by a 944.6 KB pure x86-64 assembly executable** — zero Chromium, zero WebKit, zero FreeType, zero OpenSSL, zero FFmpeg, zero libc, and **zero site-specific hacks**:

<table>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/youtube_watch.png" alt="Live YouTube Watch rendered by Assemblium"><br>
      <sub><b>Live YouTube Watch (<code>Me at the zoo</code>)</b> &mdash; Real unmodified JS + Polymer/Web Components, <code>cover</code> poster, 2-column related videos &amp; RTL Arabic (0 site-specific code)</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/youtube_search.png" alt="Live YouTube Search rendered by Assemblium"><br>
      <sub><b>Live YouTube Search (<code>x86 assembly</code>)</b> &mdash; Full 500&times;281 rounded thumbnails, duration badges, circular avatar &amp; filter chips</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/spa_github_linux.png" alt="GitHub torvalds/linux rendered by Assemblium"><br>
      <sub><b>Live GitHub (<code>torvalds/linux</code>)</b> &mdash; Parallel H2/H3 fetch, CSS Grid, Flexbox &amp; SVG masks</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/doom_real_wasm.png" alt="Unmodified DOOM running in Assemblium WASM JIT"><br>
      <sub><b>Real Unmodified DOOM (<code>doomgeneric.wasm</code>)</b> &mdash; 1,580+ FPS on W^X WASM JIT</sub>
    </td>
  </tr>
</table>

---

## Assemblium vs. Headless Chromium

100% live head-to-head measurements against **Google Chrome 158** (`--headless=new` with optimal headless flags) on the exact same machine (`AMD Ryzen 9 9955HX`, Linux `7.0.0`), measuring **full process-tree Kernel PSS memory** (avoiding double-counting Chrome's shared libraries) and **full process-tree CPU**, with strict output-parity assertions on every single run.

<div align="center">
  <img src="benchmarks/charts/hero_summary.png" alt="Assemblium vs Headless Chromium Live Scorecard" width="100%">
</div>

| Benchmark (All 100% Live-Measured) | Assemblium v0.10.1 | Headless Chrome 158 | Result |
|---|---:|---:|---:|
| **Binary Size (ELF / Runtime Dir)** | **`896.9 KB`** (`0` `.so`) | `295.3 MB` (`458.3 MB` dir, `80` `.so`) | **`337×` / `523×` smaller** |
| **Cold Start (`--version`, p50)** | **`0.21 ms`** | `31.35 ms` | **`148×` faster** |
| **Cold-Start &rarr; 1280&times;800 PNG (p50)** | **`10.60 ms`** (`12.6 MB`) | `409.73 ms` (`370.8 MB`) | **`38.7×` faster &middot; `29.5×` less RAM** |
| **1,000-Page Warm CDP Crawl (1 Worker)** | **`1.27 s`** (`784 p/s`, `6.4 MB`, `1.13 s` CPU) | `23.53 s` (`42 p/s`, `576 MB`, `54.0 s` CPU) | **`18.4×` faster &middot; `90.0×` less RAM &middot; `48×` less CPU** |
| **50-Step Warm CDP Loop (Nav+Eval+PNG)** | **`0.53 s`** (`10.2 ms/op`, `13.0 MB`) | `3.72 s` (`68.7 ms/op`, `421.1 MB`) | **`7.0×` faster &middot; `32.4×` less RAM** |
| **12,000-Row Table Extract (`108k` Nodes)** | **`14.6 ms`** cold (`19.2 ms` warm CDP) | `820 ms` cold (`633 ms` warm CDP) | **`56.1×` faster cold &middot; `32.9×` warm** |
| **Concurrent Isolated Agents / 16 GB RAM** | **`~3,640`** (`4.50 MB/inst`, `N=100` live) | `~89` (`182.5 MB/inst`, `N=15` live) | **`40.6×` higher density** |
| **WASM Mandelbrot Warm (Honest V8 Check)** | `20.5 ms` (single-pass W^X baseline JIT) | **`3.3 ms`** (V8 TurboFan) | **Chrome V8 `6.2×` faster warm** |

> **Full 8-suite report, all 4 charts, raw `results.json`, and candid Chrome/V8 scope caveats:** [**Read `BENCHMARKS.md`**](BENCHMARKS.md) (reproduce locally with `make bench-chromium`).

---

## AI-Agent, Scraping &amp; Real Web Media

Built directly into the `< 1 MB` binary (with **sandbox-by-default** `seccomp-bpf` + Landlock on headless/MCP/serve):

<table>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/som_agent.png" alt="Set-of-Mark AI Agent Visual Grounding on react.dev"><br>
      <sub><b>AI-Agent Set-of-Mark (<code>--screenshot-som</code>)</b> &mdash; Collision-free <code>[1]..[12]</code> grounding badges + <code>--a11y</code> refs on <code>react.dev</code></sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/webcomponents_mse_video.png" alt="Shadow DOM Web Components and H.264 Main CABAC + AAC-LC MSE Video"><br>
      <sub><b>Web Components + MSE Video</b> &mdash; Shadow DOM <code>&lt;slot&gt;</code>, <code>:host</code> CSS, H.264 Main CABAC + AAC-LC fMP4</sub>
    </td>
  </tr>
</table>

- **Token-Efficient Accessibility Ref Tree (`--a11y`) &amp; Set-of-Mark (`--screenshot-som`):** Assigns sequential `[e1]..[eN]` refs with roles, accessible names, values, and bounding boxes — and paints collision-avoided `[1]`, `[2]` badges cleanly outside element text for vision models.
- **10-Tool Stateful MCP Server (`--mcp`):** `assemblium_fetch`, `assemblium_links`, `assemblium_screenshot` (supports `som: true`), `assemblium_eval`, `assemblium_snapshot`, `assemblium_click`, `assemblium_type`, `assemblium_scroll`, `assemblium_wait`, and `assemblium_navigate` (URL / `back` / `forward`).
- **Interactive Stock Playwright (`connectOverCDP`):** Full `Input.dispatchMouseEvent`, `Input.dispatchKeyEvent`, `Input.insertText`, `DOM.getBoxModel`, `Accessibility.getFullAXTree`, `Emulation.setDeviceMetricsOverride`, `Network.*Cookies`, and multi-tab `Target.createTarget` / `closeTarget`.
- **Warm JSON REST Daemon (`assemblium serve --port 8080`):** Persistent zero-cold-start HTTP microservice (`GET /health`, `POST /v1/fetch`, `/v1/markdown`, `/v1/screenshot`, `/v1/a11y`, `/v1/extract`).
- **Real Scraping Networking:** `--proxy` (`http://` + `HTTPS CONNECT` + Basic Auth, `socks5://` / `socks5h://` RFC 1928/1929 auth, `HTTP_PROXY`/`HTTPS_PROXY`/`ALL_PROXY`), `--header`, `--user-agent`, `--timeout`, persistent **RFC 6265 Cookie Jar** (`Set-Cookie` + `document.cookie`), parallel subresource fetching (`http_fetch_parallel` — cut live GitHub load time **-40%** and Wikipedia **-37%**!), `--main-only` Readability mode, `--select "<css>"`, `--json`, `--block-assets`, `--wait-for "<css>"`, and `--wait-network-idle <ms>`.

---

## What Fits in Under 1 MB?

Everything below is built from **54 shared pure-NASM core modules** + native OS backends — zero external libraries:

| Category | What's Inside `< 1 MB` |
|---|---|
| **Modern Web, Shadow DOM &amp; CSS4** | HTML5 parser, CSS4 cascade (`@layer`, `@supports`, nesting, CSS variables, `calc()`/`clamp()`, `oklch()`), Flexbox, CSS Grid, Floats, SVG + `mask-image`, **Web Components (Custom Elements v1 + Shadow DOM v1 + `<slot>` + `:host` CSS)**, canonical **W3C Acid1 &amp; Acid2 (`0` red pixels)**, TrueType Bezier rasterizer (no FreeType), WOFF/WOFF2, BiDi/RTL Arabic &amp; CJK shaping. |
| **Encrypted Networking &amp; Scraping** | **Post-Quantum Hybrid TLS 1.3** (`X25519MLKEM768`, FIPS 203), fail-closed X.509 certificate verification (ECDSA P-256 + RSA), **QUIC v1 / HTTP/3**, **HTTP/2**, RFC 7932 **Brotli** + gzip/DEFLATE, HTTP/SOCKS5 proxies, RFC 6265 cookies, parallel subresource pool, warm `serve` HTTP API, live WebRTC DTLS-SRTP video calls. |
| **JS, WASM &amp; Triple W^X JITs** | ES2022+ JS engine (**live YouTube hydration**, **React 18**, **Preact**, **htmx**, `178/200` Test262 `89.0%`, `ResizeObserver`/`IntersectionObserver`/`TextEncoder`/`structuredClone`/`trustedTypes`/`matchMedia`), **WebAssembly + WASI** (**99.87%** Core Spec — runs unmodified **DOOM** at 1,580+ FPS &amp; **SQLite 3.55.0**), plus 3 strict **W^X** (`0` RWX) native compilers: JS &rarr; x86-64, WASM &rarr; x86-64, and **WebGPU WGSL &rarr; 8-wide AVX2/FMA3**. |
| **Real Web Media, PDF &amp; Extensions** | Pure-ASM **H.264/AVC Main Profile (CABAC + B-frames) &amp; Baseline MP4**, **ISO/IEC 14496-3 AAC-LC audio decoder** (`74.7–79.4 dB SNR`, `1.000000` Pearson correlation vs FFmpeg), **Fragmented MP4 (`moof`/`trun`) + `MediaSource` (MSE)**, VP8 WebP/WebM, PNG/JPEG/GIF, built-in **PDF 1.4–1.7 viewer** + Print-to-PDF, and **Chrome Manifest V3 Extensions** (`--load-extension`). |
| **AI Agents, DevTools &amp; Desktop GUI** | Multi-tab GUI (raw X11/Wayland, Win32 GDI, macOS AppKit), interactive **`F12` DevTools** (box-model inspector, live CSS editor, live JIT x86-64/AVX2 disassembler, Perf flamegraph), **`--a11y` + `--screenshot-som`**, **10-tool stateful MCP (`--mcp`)**, and **interactive stock Playwright `connectOverCDP()`**. |

---

## Quick Start

### Install Prebuilt Binary (Linux x64, Windows x64 Authenticode-Signed, macOS x64 / Rosetta 2)

```bash
# Linux x86-64 & macOS x86-64 (Intel & Apple Silicon via Rosetta 2) — SHA-256 verified
curl -fsSL https://raw.githubusercontent.com/abedelez/assemblium/main/scripts/install.sh | bash
```

```powershell
# Windows x86-64 — Authenticode-signed (Certum) & SHA-256 verified (zero msvcrt/ucrt)
irm https://raw.githubusercontent.com/abedelez/assemblium/main/scripts/install.ps1 | iex
```

```bash
# Optional: Verify official GitHub Build Provenance Attestation on any release archive
gh attestation verify assemblium-v0.11.0-linux-x86_64.tar.gz --repo abedelez/assemblium
```

### Everyday CLI, Scraping &amp; AI-Agent Usage

```bash
./assemblium                                                    # Launch desktop browser (assemblium://about)
./assemblium https://github.com/torvalds/linux                  # Open a live website
./assemblium --headless --screenshot shot.png https://react.dev # Render 1280x800 PNG in ~10 ms
./assemblium --headless --a11y --screenshot-som som.png https://react.dev/
./assemblium --headless --main-only --markdown --block-assets https://en.wikipedia.org/wiki/X86-64
./assemblium --headless --json --select "h1, a" --proxy socks5h://127.0.0.1:1080 https://example.com
./assemblium serve --port 8080                                  # Start warm zero-cold-start JSON scraping API
```

### Drive with Stock Playwright (`connectOverCDP`)

```javascript
const { chromium } = require("playwright-core");

// Start Assemblium: ./assemblium --headless --remote-debugging-port=9222
const browser = await chromium.connectOverCDP("http://127.0.0.1:9222");
const page = browser.contexts()[0].pages()[0];
await page.goto("https://example.com/");
await page.fill("#q", "pure assembly");
await page.click("#submit");
console.log(await page.title(), await page.evaluate("21 * 2"));
await page.screenshot({ path: "assemblium_pw.png" });
await browser.close();
```

### Use as a Sub-1 MB Stateful MCP Server for Claude Code / Cursor / Codex (`--mcp`)

Exposes 10 stdio JSON-RPC 2.0 tools (`fetch`, `links`, `screenshot` w/ `som:true`, `eval`, `snapshot`, `click`, `type`, `scroll`, `wait`, `navigate`):

```json
{
  "mcpServers": {
    "assemblium": {
      "command": "/path/to/assemblium",
      "args": ["--mcp"]
    }
  }
}
```

### `FROM scratch` Docker Container (`944.6 KB`)

```bash
docker build -t assemblium:v0.11.0 .
docker run --rm -v /etc/ssl/certs/ca-certificates.crt:/etc/ssl/certs/ca-certificates.crt:ro \
  assemblium:v0.11.0 --headless --markdown https://example.com/
```

---

## Full Screenshot Gallery

Every screenshot below was rendered directly by `./assemblium` (`v0.11.0`):

<table>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/youtube_home.png" alt="youtube.com Home rendered by Assemblium"><br>
      <sub><b><code>youtube.com</code> (Home)</b> &mdash; Live PQ HTTP/3 + Real Unmodified JS &amp; Web Components</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/wiki_pq_h3.png" alt="Wikipedia x86-64 rendered by Assemblium"><br>
      <sub><b><code>en.wikipedia.org/wiki/X86-64</code></b> &mdash; 3-Column Vector 2022 Layout &amp; Inline Photos</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/webgpu_avx2_jit.png" alt="WebGPU 3D SDF Raymarcher with live AVX2 JIT disassembly"><br>
      <sub><b>WebGPU 3D SDF + <code>F12</code> DevTools</b> &mdash; WGSL &rarr; Live 8-Wide AVX2/FMA3 JIT</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/spa_react_dev.png" alt="react.dev"><br>
      <sub><b><code>react.dev</code></b> &mdash; Live PQ TLS 1.3 + HTTP/2 + Brotli</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/spa_preactjs.png" alt="preactjs.com"><br>
      <sub><b><code>preactjs.com</code></b> &mdash; Live PQ HTTP/3 + Flexbox</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/spa_svelte_dev.png" alt="svelte.dev"><br>
      <sub><b><code>svelte.dev</code></b> &mdash; Bold TrueType Serif + SVG + Grid</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/google_pq_h3.png" alt="google.com/?hl=en"><br>
      <sub><b><code>google.com/?hl=en</code></b> &mdash; Live PQ HTTP/3 + Connected RTL Arabic</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/hn_gui.png" alt="news.ycombinator.com"><br>
      <sub><b><code>news.ycombinator.com</code></b> &mdash; Clean Table Layout</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/lobsters_gui.png" alt="lobste.rs"><br>
      <sub><b><code>lobste.rs</code></b> &mdash; Live PQ HTTP/3 Render</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/video_h264_mp4.png" alt="Pure-ASM H.264 MP4 Video"><br>
      <sub><b>HTML5 <code>&lt;video&gt;</code></b> &mdash; Pure-ASM H.264/AVC Main &amp; Baseline MP4 + AAC-LC</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/extensions_mv3.png" alt="Chrome Manifest V3 Extensions"><br>
      <sub><b>Manifest V3 Extensions</b> &mdash; <code>MV3:5</code> Badge &amp; Adblock + Dark Mode</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/devtools_interactive.png" alt="F12 DevTools Box Model and Live CSS Editor"><br>
      <sub><b>Interactive <code>F12</code> DevTools</b> &mdash; 4-Layer Box-Model Overlay &amp; Live CSS</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/devtools_perf.png" alt="F12 Pipeline Perf Flamegraph"><br>
      <sub><b><code>F12</code> Perf Tab</b> &mdash; 10-Stage Browser Pipeline Flamegraph</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/pdf_viewer.png" alt="Built-in PDF 1.4-1.7 Viewer"><br>
      <sub><b>Native PDF 1.4–1.7 Viewer</b> &mdash; Bezier Paths, JPEG XObjects &amp; TrueType</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="demo/screenshots/webrtc_video_call.png" alt="2-Process WebRTC Video Call"><br>
      <sub><b>2-Process WebRTC Video Call</b> &mdash; VP8 over DTLS-SRTP AES-128-GCM</sub>
    </td>
    <td width="50%" align="center">
      <img src="demo/screenshots/acid2_real.png" alt="Canonical W3C Acid2 with 0 Red Pixels"><br>
      <sub><b>Canonical W3C Acid2</b> &mdash; Exact Upstream HTML, <b>0 Red Pixels</b></sub>
    </td>
  </tr>
  <tr>
    <td width="100%" colspan="2" align="center">
      <img src="demo/screenshots/about_gui.png" alt="assemblium://about v0.11.0" width="70%"><br>
      <sub><b><code>assemblium://about</code></b> &mdash; Full X11 Multi-Tab GUI &amp; Live Telemetry HUD (<code>v0.11.0</code>)</sub>
    </td>
  </tr>
</table>

---

## Chrome-Like Text Editing &amp; Clipboard

The address/search bar, Find Bar, HTML `<input>` / `<textarea>`, and DevTools Console / CSS editor share one editable single-line field model (`src/ui/textedit.asm`, `src/ui/clipboard.asm`, `src/render/layout.asm`):

| Keys | Action in a focused field |
|---|---|
| `Ctrl+A` | Select all text (also `Ctrl+L` focuses the address bar and selects the current URL) |
| `Ctrl+C`, `Ctrl+Insert`, `Ctrl+Shift+C` | Copy selection (no selection = no-op); `Ctrl+Shift+C` runs the DOM picker only outside fields |
| `Ctrl+X` | Cut selection to clipboard |
| `Ctrl+V`, `Shift+Insert`, `Ctrl+Shift+V` | Paste clipboard text (UTF-8 supported, truncated at the field limit without splitting code points) |
| `Left` / `Right` / `Home` / `End`, `Shift` + move, `Ctrl+Left` / `Ctrl+Right` | Move caret, extend selection, word movement |
| `Backspace` / `Delete`, `Ctrl+Backspace` / `Ctrl+Delete` | Delete character / selection / word |
| `Ctrl+Z`, `Ctrl+Y`, `Ctrl+Shift+Z` | Undo / redo (32 steps per field) |
| `Enter` | Address bar: normalize and navigate; Find Bar: next match (`Shift+Enter`: previous); `<input>`: submit form (`<textarea>` inserts a newline) |
| `Escape` | Unfocus field (address bar restores the current page URL; Find Bar closes) |

Mouse editing works in the address bar, Find Bar, and form fields: click to place the caret, drag to select, double-click a word, triple-click all; selection is highlighted and scrolls horizontally with the caret. On Linux/X11, selections publish to `PRIMARY` (middle-click pastes) and copies publish to `CLIPBOARD` via `SetSelectionOwner` with `UTF8_STRING`/`STRING` targets and a local fallback buffer. Wayland uses `wl_data_device` / `wl_data_source` with `text/plain;charset=utf-8` and `text/plain`. Windows and macOS clipboard providers are currently stubs; the internal fallback keeps copy/paste working.

---

## Under the Hood

### Verify Zero Dependencies

```console
$ ldd ./assemblium
	not a dynamic executable
$ readelf -d ./assemblium

There is no dynamic section in this file.
$ wc -c ./assemblium
967224 ./assemblium
```

| Platform | Output Format | System Libraries Linked | Build Command |
|---|---|---|---|
| **Linux x86-64** | Static ELF (`944.6 KB` / `967,224 B`) | **0 shared libraries** (raw Linux syscalls only) | `make assemblium` |
| **Windows x86-64** | Native PE with `.rsrc` metadata + **Certum Authenticode signature** (`< 1.00 MB`) | Windows OS DLLs only (`kernel32`, `ws2_32`, `user32`, `gdi32`, `bcrypt`, `crypt32`, `winmm` — **0 `msvcrt`/`ucrt`**) | `make windows` |
| **macOS x86-64 (Intel & Apple Silicon via Rosetta 2)** | Ad-hoc signed Mach-O (`< 1.00 MB`, verified on `macos-15`) | Apple system frameworks only (`libSystem`, `libobjc`, `AppKit`, `CoreGraphics`, `Foundation`, `AudioToolbox`) | `make macos` |

<details>
<summary><strong>Verified Third-Party Proofs &amp; Exact SHA-256 Checksums (Zero Self-Authored Substitutes)</strong></summary>

<br>

Every unmodified third-party proof artifact is fetched into gitignored `build/third_party/` and verified by exact SHA-256 hash (`scripts/fetch_third_party.sh`, `make test`). Zero C code or copyrighted WADs are linked into `./assemblium` or committed to git.

| Artifact | Upstream Source | Exact SHA-256 | Verified Result in Assemblium v0.11.0 |
|---|---|---|---|
| **W3C Acid1** | `w3.org/Style/CSS/Test/CSS1/current/test5526c.htm` | `6dcacbb4314074283548010682dcb632abe459852f38f18c41abc8a33d321097` | Visual &amp; layout pass (`acid1_real.png`) |
| **W3C Acid2** | `webstandards.org/files/acid2/test.html` | `ccffefa07119107ccd77271292c0d23d67b9753402b1176f6f620b0e61840a17` | Iconic yellow smiley face, **`0` red pixels** (`acid2_real.png`) |
| **DOOM (`doomgeneric.wasm`)** | `github.com/ozkl/doomgeneric` (`wasm32-wasip1`, 774,516 B) | `f21b53e9e9282a9ef0e9c0ba80f224a5da50f8df0e4c73f9ee010bf21ad22608` | **836/836 funcs** W^X JIT (2.0 ms), **1,627.7 FPS** (`--wad` supports `DOOM1.WAD`) |
| **Freedoom Phase 1 IWAD** | `freedoom/freedoom` v0.13.0 (BSD-3-Clause, 28.8 MB) | `7323bcc168c5a45ff10749b339960e98314740a734c30d4b9f3337001f9e703d` | Loaded via pure-ASM WASI Preview1 |
| **SQLite 3.55.0 (`sqlite3.wasm`)** | `sqlite.org/2026/sqlite-amalgamation-3550000.zip` (1.41 MB) | `aa2db0c12d96317eaf06ad396c4ae023ebfe9d9ba42e6da258bd6ea0ec8e0e74` | **1,451/1,451 funcs** W^X JIT (8.2 ms), `CREATE`/`INSERT`/`JOIN`/`SUM` in **0.3 ms** |
| **React 18.3.1** | `unpkg.com/react@18.3.1/umd/react.production.min.js` | `d949f1c3687aedadcedac85261865f29b17cd273997e7f6b2bfc53b2f9d4c4dd` | Fiber `createRoot` + `useState` + delegated click verified |
| **ReactDOM 18.3.1** | `unpkg.com/react-dom@18.3.1/umd/react-dom.production.min.js` | `35f4f974f4b2bcd44da73963347f8952e341f83909e4498227d4e26b98f66f0d` | 131.8 KB unmodified production bundle (`react18_real.png`) |
| **Preact 10.24.3 + Hooks** | `unpkg.com/preact@10.24.3/dist/preact.umd.js` | `690684b754dba8c5fa319e0961e4720a8b97157cc532ef8fee98dd1783391df5` | Stateful `useState` mount, click &amp; VDOM diff (`Count:1 -> Count:2`) |
| **htmx 2.0.4** | `unpkg.com/htmx.org@2.0.4/dist/htmx.min.js` | `e209dda5c8235479f1066defc7750e1dbcd5a5c1808b7792fc2e6733768fb447` | Live `hx-get` XHR + `DOMParser` fragment swap |
| **WebAssembly Core Spec** | `github.com/WebAssembly/spec` (45 official `.wast` suites) | Official upstream checkout | **14,499 / 14,518 assertions passed (99.87%)** |
| **TC39 Test262 (200-Test Suite)** | `github.com/tc39/test262` (200 unmodified tests / 22 categories) | Official upstream checkout | **178 / 200 passed (89.0%) &middot; `0` crashes** (16/22 categories at 100%) |
| **H.264 Main CABAC + AAC-LC + fMP4 MSE** | Real `ffmpeg -c:v libx264 -profile:v main -bf 2 -c:a aac` | Generated per test run | **33.3–45.0 dB video PSNR** (Baseline `44.9–46.2 dB`), **74.7–79.4 dB AAC SNR** (`1.000000` Pearson corr) |
| **RFC 7932 Brotli Dict** | Official 122,784-byte RFC 7932 Appendix A dictionary | `20e42eb1b511c21806d4d227d07e5dd06877d8ce7b3a817f378f13653f35c70` | DEFLATE-compressed to 58.1 KB in `.rodata`; 35/35 byte-identical to Node `zlib` |

</details>

<details>
<summary><strong>Security, Supply-Chain Provenance, Fuzzing &amp; W^X Verification</strong></summary>

<br>

- **Windows Authenticode Code-Signing &amp; Build Provenance:** Tag releases embed standard PE `VERSIONINFO` + UAC `asInvoker` manifest resources (`windows/assemblium.rc`), sign `assemblium.exe` inside an isolated approval-gated `windows-signing` environment via Certum SimplySign (`CN=Abdallah Abu-Elezz`, RFC 3161 timestamped), and publish official GitHub Build Provenance Attestations (`gh attestation verify`) for all release archives.
- **Post-Quantum Fail-Closed TLS 1.3:** Hybrid `X25519MLKEM768` (FIPS 203 `0x11EC`) + hardware `AES-NI`/`PCLMULQDQ` AES-128-GCM + SSE2 ChaCha20-Poly1305 + strict X.509 hostname/expiry/chain verification against system trust stores (`/etc/ssl/certs/ca-certificates.crt`, Windows `"ROOT"` via `Crypt32`, macOS `/etc/ssl/cert.pem`). Forged, expired, self-signed, and wrong-host certs fail closed (`--insecure` is strictly opt-in).
- **Sandbox-by-Default + Multi-Process Site Isolation (`--isolate`):** Headless, `--mcp`, and `serve` modes automatically apply `seccomp-bpf` + Landlock lockdown (`--no-sandbox` opt-out; graceful fallback on nested containers), while `--isolate` runs per-origin isolated renderer processes over `AF_UNIX` `SOCK_SEQPACKET` + zero-copy `memfd_create` shared framebuffers (Job Objects on Windows, Seatbelt on macOS).
- **Strict `W^X` Enforcement:** Zero `RWX` (`rwxp`) memory mappings across all 3 native JITs (JS x86-64 JIT, WASM x86-64 JIT, and WebGPU WGSL AVX2/FMA3 JIT) — every code buffer allocates `PROT_READ|PROT_WRITE` and flips to `PROT_READ|PROT_EXEC` before execution.
- **185,000-Input Adversarial Fuzz Suite (`tests/fuzz/run_fuzz.py`):** 185,000 malformed inputs across **29 subsystems** (including AAC-LC, fMP4/MSE, proxy/cookie parsers, and Shadow DOM) with `PROT_NONE` guard pages in `6.01 s` &rarr; **`0` faults, `0` hangs, `0` RWX mappings**.

</details>

<details>
<summary><strong>Cross-OS Pure-NASM Architecture (79 Assembly Files, 283,500+ Lines)</strong></summary>

<br>

1. **54 Shared Core Modules (`SRCS_COMMON` — zero raw `syscall` instructions, internal System V AMD64 ABI, assembles identically under `nasm -f elf64`, `nasm -f win64`, and `nasm -f macho64`):**
   - `src/net/`: `mlkem768.asm`, `x509.asm`, `tls13.asm`, `quic.asm`, `h3.asm`, `h2.asm`, `http.asm`, `dns.asm`, `inflate.asm`, `brotli.asm`, `vp8_enc.asm`, `webrtc.asm`, `cdp.asm`, `mcp.asm`, `serve.asm`
   - `src/dom/`: `html.asm`, `css.asm`
   - `src/js/`: `vm.asm`, `es_std.asm`, `regex.asm`, `modules.asm`, `sw.asm`, `jit.asm`, `wasm.asm`, `wasm_jit.asm`, `wasi.asm`
   - `src/render/`: `layout.asm`, `a11y.asm`, `fb.asm`, `ttf.asm`, `font.asm`, `woff.asm`, `woff2.asm`, `png.asm`, `jpeg.asm`, `gif.asm`, `svg.asm`, `vp8.asm`, `h264.asm`, `aac.asm`, `audio_dec.asm`, `mp4.asm`, `canvas.asm`, `webgl.asm`, `webgpu.asm`, `pdf.asm`, `pdf_view.asm`, `devtools.asm`
   - `src/sys/extensions.asm`, `src/media/audio.asm`, `src/cli/markdown.asm`, `src/main.asm`, `src/mem.asm`, `src/util.asm`
2. **3 Native OS Backends (80-symbol OS contract):**
   - **Linux (`src/sys.asm`, `src/sys/{threads,ipc,isolation,alsa,storage}.asm`, `src/render/{x11,wayland}.asm`):** 100% raw Linux syscalls, 0 shared libraries.
   - **Windows x64 (`src/sys/win64/`, `windows/assemblium.{rc,manifest}`):** System V &harr; Microsoft x64 ABI bridge, `VirtualAlloc`/`VirtualProtect` W^X, Winsock2, `BCryptGenRandom`, live Windows `"ROOT"` CA store via `crypt32`, Win32 GDI `StretchDIBits` GUI, `CreateThread`, `winmm` audio, Job Objects, embedded PE `VERSIONINFO` + UAC `asInvoker` manifest.
   - **macOS x64 / Rosetta 2 (`src/sys/macos/`, `macos/entitlements.plist`):** Apple `libSystem` Darwin translation, `/etc/ssl/cert.pem`, AppKit/CoreGraphics `objc_msgSend` GUI, `pthread`, `AudioQueue`, `fork`+Seatbelt.

</details>

<details>
<summary><strong>Build from Source, Test Suite &amp; Benchmark Commands</strong></summary>

<br>

```bash
make                                  # Linux x64: builds stripped ./assemblium (944.6 KB) & ./assemblium-debug
make windows                          # Windows x64: pure NASM assemblium.exe (< 1.00 MB, lld-link /nodefaultlib)
make macos                            # macOS x64 (Rosetta 2): pure NASM assemblium-macos-x64 (< 1.00 MB)
make verify                           # Verifies ELF size (< 1.00 MB), ldd, and readelf -d
bash scripts/fetch_third_party.sh     # Fetches/builds unmodified DOOM, Freedoom, SQLite, WASM spec, & Test262
make test                             # Runs all 36 automated test suites
make bench-chromium                   # Runs all 8 live Assemblium vs Headless Chromium suites -> benchmarks/results.json
python3 benchmarks/render_charts.py   # Regenerates all 4 charts + hero banner from benchmarks/results.json
python3 tests/fuzz/run_fuzz.py        # Runs 185,000-input adversarial fuzz suite across 29 subsystems
make release                          # Packages build/release/assemblium-v0.11.0-linux-x86_64.tar.gz + SHA256SUMS
```

</details>

<a id="honest-scope"></a>
<details>
<summary><strong>Honest Scope &amp; Explicit Limitations (v0.11.0)</strong></summary>

<br>

Assemblium is an experimental pure-assembly browser engine — **not** a drop-in Blink/Gecko/V8 replacement for arbitrary multi-megabyte enterprise web apps:

- **Platform notes:** Linux x86-64 uses raw Linux syscalls with `0` shared libraries. Windows x64 imports only standard Windows OS DLLs (`kernel32`/`ws2_32`/`user32`/`gdi32`/`bcrypt`/`crypt32`/`winmm`, `0` `msvcrt`/`ucrt`) and is Authenticode-signed on official tag releases. macOS ships x86-64 Mach-O running natively on Intel Macs and transparently via **Rosetta 2** on Apple Silicon (not native ARM64 assembly) using only Apple system frameworks.
- **Live YouTube &amp; Mega-SPA honesty:** `https://www.youtube.com/`, `https://www.youtube.com/results?search_query=x86+assembly`, and `https://www.youtube.com/watch?v=jNQXAC9IVRw` now download, parse, and execute YouTube's real unmodified `<script>` bundles (Web Components, Custom Elements, Shadow DOM, `<template>`, CSS4, Flexbox, `matchMedia`, Closure Protobuf, and JPEG/WebP/SVG thumbnails) over fail-closed Post-Quantum `X25519MLKEM768` + HTTP/3 QUIC v1 + `seccomp-bpf` with **zero YouTube-specific code anywhere in `src/` or `include/`**. Minor visual polish items remain (e.g., a duplicate search input row on Watch, left-rail guide icons on Home, and active chip contrast on Search), and live encrypted/PO-token `googlevideo` streaming on datacenter IPs remains outside scope. End-to-end Web Components (`<video-card>`, Shadow DOM v1 `<slot>`, `:host` CSS) + `MediaSource` (MSE) + real FFmpeg H.264 Main Profile CABAC + AAC-LC video playback is verified in `tests/test_youtube_live.py`.
- **Media subset:** `h264.asm` implements ITU-T H.264/AVC **Baseline (CAVLC, I/P) and Main (`profile_idc=77`, CABAC + B-frames, 8-bit 4:2:0)** — High 10-bit/4:4:4, AV1, and HEVC are not supported. `aac.asm` + `audio_dec.asm` decode **AAC-LC** (ADTS &amp; MP4 `mp4a` mono/stereo, 1024-sample IMDCT + TNS + M/S stereo), PCM, µ-law/A-law, IMA ADPCM, and WAV (no Opus/HE-AAC SBR yet). `vp8.asm`/`vp8_enc.asm` implement intra keyframes (`VP8 ` WebP and WebM/SRTP keyframes; no VP9).
- **WebGPU / WGSL subset:** `webgpu.asm` compiles a structured WGSL compute + SDF fragment subset to native 8-wide AVX2/FMA3 (`PROT_RX` W^X) on CPU (software SIMD — no hardware Vulkan/Metal/D3D12 driver submission).
- **MV3 &amp; PDF subsets:** MV3 supports unpacked `declarativeNetRequest`, `content_scripts`, and `chrome.storage.local`/`runtime`/`declarativeNetRequest` (no background extension service workers or `.crx` signing). PDF viewer renders unencrypted PDF 1.4–1.7 pages (no encrypted PDFs, CFF/Type0 CID subset fonts, JBIG2/JPX, or PDF JS forms).
- **JS / WASM / CSS4 / WebRTC subsets:** Honest TC39 Test262 score is **178 / 200 (89.0%, `0` crashes)**; generators (`function*`), `eval()`, and `Intl` remain partial. WebAssembly passes **14,499 / 14,518 (99.87%)** Core Spec assertions (no SIMD128, threads/atomics, EH, or GC proposals). CSS Subgrid, multi-column layout, 3D perspective transforms, and `backdrop-filter` remain partial. WebRTC uses host-candidate loopback UDP STUN/ICE + DTLS-SRTP + SCTP/DCEP (no TURN relays or mDNS).

</details>

---

## License

MIT — see [LICENSE](LICENSE).
