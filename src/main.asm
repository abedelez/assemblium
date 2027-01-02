; src/main.asm - Assemblium v0.6.0 Entry Point, Multi-Process Site Isolation,
;                Post-Quantum X25519MLKEM768 + HTTP/3 + Brotli, ES2022+ JS,
;                WASI + Full wasm32 JIT, WebRTC, ServiceWorker/IDB, Raw X11/Wayland,
;                VP8 WebP/WebM, WOFF/WOFF2 @font-face, Raw ALSA, CDP, MCP & DevTools
; Pure x86-64 Linux Assembly (authored directly in NASM, zero libc)

%include "syscall.inc"
%include "abi.inc"

extern sys_openat, sys_close, sys_write_all, sys_exit, sys_nanosleep
extern sys_now_us, sys_get_rss_kb, sys_get_self_size, sys_stat
extern sys_install_seccomp_sandbox, sys_test_seccomp_violation, g_sys_sandbox_active
extern threads_init, threads_shutdown, threads_get_count
extern iso_init_browser, iso_spawn_renderer, iso_renderer_ping
extern iso_renderer_render_html, iso_renderer_inject_crash, iso_renderer_test_sandbox
extern iso_get_info, iso_get_shm_pixels, iso_kill_renderer, iso_shutdown_all
extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern str_len, str_cmp, str_ncmp, str_casecmp, str_eq_ci, str_find_substr_ci
extern u64_to_dec, dec_to_i64, url_parse, url_resolve, url_encode
extern print_str, print_cstr, print_u64

extern g_tls_insecure
extern http_fetch, http_fetch_batch_same_origin, http_fetch_parallel, http_response_free, http_set_prefer_h3
extern http_set_proxy, http_init_env_proxy, http_add_header, http_clear_custom_headers
extern http_set_user_agent, http_set_timeout_ms, http_cookie_init, http_cookie_save
extern serve_run_loop
extern dom_init, dom_reset, dom_free, html_parse, dom_get_attr, dom_query_selector
extern dom_get_text_content, arena_alloc
extern css_apply_document, css_parse_external_sheet, css_get_fontface_url, css_get_ext
extern css_set_viewport, css_get_import_url
extern js_vm_init, js_vm_free, js_run_scripts, js_eval, js_trigger_click, js_vm_get_jit_used, g_js_trace
extern js_has_raf, js_tick_timers, js_dispatch_key
extern js_jit_bench, js_jit_reset_wasm
extern cli_render_markdown, cli_render_markdown_ex, cli_render_text, cli_render_links
extern cli_render_select, cli_render_json
extern a11y_build, a11y_format_text, a11y_paint_som
extern png_decode, png_encode, jpeg_decode
extern gif_decode, gif_tick_animations, gif_reset_animations
extern svg_decode_xml, svg_render_dom_node
extern webp_decode, webm_decode, webm_tick_videos, webm_reset_videos
extern mp4_is_mp4, mp4_decode, mp4_tick_videos, mp4_reset_videos, mp4_video_control, mp4_video_get_state
extern mse_reset_all
extern woff_load, woff2_load
extern storage_init, sw_intercept_fetch
extern ext_init, ext_load_dir, ext_get_loaded_count, ext_get_blocked_count, ext_reset_page_stats
extern ext_match_content_css, ext_match_content_js
extern alsa_init, wasi_set_wad_path
extern ttf_init, ttf_is_active
extern canvas_reset_all
extern webgl_reset
extern webgpu_reset, webgpu_get_jit_count, webgpu_get_jit_entry
extern audio_reset, audio_write_wav
extern pdf_export_file
extern pdf_view_is_pdf, pdf_view_load, pdf_view_render_page, pdf_view_handle_click, pdf_view_handle_key, pdf_view_close
extern fb_init, fb_resize, fb_free
extern layout_init, layout_free, layout_build, layout_paint, layout_hit_test
extern devtools_handle_click, devtools_handle_key
extern devtools_set_wgsl_jit_cb, devtools_pick_node_at, devtools_paint_picker_overlay, devtools_apply_style_edit
extern x11_connect, x11_set_title, x11_present, x11_poll_event, x11_close
extern wl_is_available, wl_connect, wl_set_title, wl_present, wl_poll_event, wl_close
extern cdp_init, cdp_close, cdp_serve_once
extern mcp_serve_loop
extern te_utf8_prev, te_utf8_next, te_utf8_align
extern te_word_left, te_word_right
extern te_delete_sel, te_insert_text, te_backspace, te_delete
extern te_hist_record, te_hist_undo, te_hist_redo, te_hist_clear_field
extern clipboard_init, clipboard_set, clipboard_get
extern clipboard_set_text, clipboard_get_text, clipboard_has_text
extern clipboard_poll_event, clipboard_local_get
extern fb_measure_text
extern layout_item_geom, layout_draw_devtools_field

%define SUBRES_MAX              96

section .rodata
str_version:
    db "Assemblium 0.11.0 (x86-64, pure NASM assembly, 0 C/libc)", 10, 0
str_usage:
    db "Usage: assemblium [OPTIONS] [URL] | assemblium serve --port <N> [--workers <K>]", 10
    db "Options:", 10
    db "  --version                     Print version and exit", 10
    db "  --help                        Show this help message", 10
    db "  --headless                    Run without GUI (seccomp sandbox ON by default)", 10
    db "  --markdown                    Output page as Markdown (headless)", 10
    db "  --main-only                   Extract main article content only (Readability)", 10
    db "  --text                        Output page as plain text (headless)", 10
    db "  --links                       Output extracted links (headless)", 10
    db "  --a11y                        Output compact accessibility ref tree [e1]..[eN]", 10
    db "  --select <css>                Extract elements matching CSS selector", 10
    db "  --json                        Output structured JSON (url/title/markdown/links/a11y)", 10
    db "  --stats                       Output fetch/PQ/HTTP3/Brotli/Sandbox/memory telemetry", 10
    db "  --screenshot <file.png>       Render software framebuffer to PNG", 10
    db "  --screenshot-som <file.png>   Render PNG with Set-of-Mark [1],[2] visual tags", 10
    db "  --som                         Overlay Set-of-Mark badges on --screenshot", 10
    db "  --proxy <url>                 Proxy (http://, socks5://, socks5h:// with optional user:pass)", 10
    db "  --header <Name: Value>        Add custom HTTP request header (repeatable)", 10
    db "  --user-agent <ua>             Override HTTP User-Agent", 10
    db "  --timeout <ms>                Network request timeout in ms", 10
    db "  --block-assets                Block images, fonts, CSS, and media for fast scraping", 10
    db "  --block-images                Block image subresources", 10
    db "  --block-fonts                 Block @font-face web font downloads", 10
    db "  --block-media                 Block audio/video subresources", 10
    db "  --wait-for <css>              Wait for CSS selector to appear (async JS/timers)", 10
    db "  --wait-network-idle <ms>      Wait for timers/network idle before extracting", 10
    db "  --pdf <file.pdf>              Export laid-out page to PDF 1.4", 10
    db "  --audio-out <file.wav>        Export Web Audio DSP synthesis to 16-bit PCM WAV", 10
    db "  --font <file.ttf>             Load TrueType vector font (pure-ASM rasterizer)", 10
    db "  --data-dir <dir>              Persistent HTTP cache / Cookies / SW / IDB directory", 10
    db "  --wad <file.wad>              IWAD path for WASI/DOOM demos", 10
    db "  --width <px>                  Viewport width (default 1280)", 10
    db "  --height <px>                 Viewport height (default 800)", 10
    db "  --http3 / --no-http3          Prefer or disable HTTP/3 QUIC v1", 10
    db "  --isolate                     Enable Chrome multi-process site isolation", 10
    db "  --display <auto|x11|wayland>  Select raw display wire protocol backend", 10
    db "  --sandbox / --no-sandbox      Force or opt-out of seccomp-bpf sandbox", 10
    db "  --insecure                    Disable X.509 cert verification (opt-in)", 10
    db "  --js-bench                    Benchmark pure-ASM JS interpreter vs x86-64 JIT", 10
    db "  --devtools / --devtools-tab   Open GUI with F12 DevTools drawer active", 10
    db "  --load-extension=<dir>        Load unpacked Chrome Manifest V3 extension(s)", 10
    db "  --find <query>                Open Ctrl+F Find Bar with query", 10
    db "  --mcp                         Run 10-tool stateful stdio MCP server", 10
    db "  --remote-debugging-port=<N>   Start Playwright-compatible CDP server on 127.0.0.1:N", 10, 0

opt_version:    db "--version", 0
opt_help:       db "--help", 0
opt_headless:   db "--headless", 0
opt_markdown:   db "--markdown", 0
opt_text:       db "--text", 0
opt_links:      db "--links", 0
opt_stats:      db "--stats", 0
opt_screenshot: db "--screenshot", 0
opt_pdf:        db "--pdf", 0
opt_audio_out:  db "--audio-out", 0
opt_font:       db "--font", 0
opt_data_dir:   db "--data-dir", 0
opt_wad:        db "--wad", 0
opt_load_ext:   db "--load-extension", 0
opt_load_ext_eq:db "--load-extension=", 0
opt_width:      db "--width", 0
opt_height:     db "--height", 0
opt_http3:      db "--http3", 0
opt_no_http3:   db "--no-http3", 0
opt_isolate:    db "--isolate", 0
opt_test_iso:   db "--test-isolation", 0
opt_display:    db "--display", 0
opt_disp_wl:    db "wayland", 0
opt_disp_x11:   db "x11", 0
opt_sandbox:    db "--sandbox", 0
opt_sec_test:   db "--test-seccomp-violation", 0
opt_insecure:   db "--insecure", 0
opt_js_bench:   db "--js-bench", 0
opt_devtools:   db "--devtools", 0
opt_dt_tab:     db "--devtools-tab", 0
opt_find:       db "--find", 0
opt_mcp:        db "--mcp", 0
opt_cdp_eq:     db "--remote-debugging-port=", 0
opt_cdp:        db "--remote-debugging-port", 0
opt_serve:      db "serve", 0
opt_port:       db "--port", 0
opt_workers:    db "--workers", 0
opt_a11y:       db "--a11y", 0
opt_shot_som:   db "--screenshot-som", 0
opt_som:        db "--som", 0
opt_main_only:  db "--main-only", 0
opt_select:     db "--select", 0
opt_json:       db "--json", 0
opt_proxy:      db "--proxy", 0
opt_header:     db "--header", 0
opt_ua:         db "--user-agent", 0
opt_timeout:    db "--timeout", 0
opt_blk_assets: db "--block-assets", 0
opt_blk_imgs:   db "--block-images", 0
opt_blk_fonts:  db "--block-fonts", 0
opt_blk_media:  db "--block-media", 0
opt_wait_for:   db "--wait-for", 0
opt_wait_idle:  db "--wait-network-idle", 0
opt_no_sandbox: db "--no-sandbox", 0
opt_trace_js:   db "--trace-js", 0

str_iso_ok:     db "ISOLATION_TEST_PASS: 2 isolated renderers (Landlock+seccomp+memfd), Tab 0 ud2 crash caught, Tab 1 alive", 10, 0
str_iso_fail:   db "ISOLATION_TEST_FAIL", 10, 0

str_err_fetch:  db "assemblium: failed to fetch URL (TLS/X.509 or network error)", 10, 0
str_err_x11:    db "assemblium: failed to connect to X11/Wayland display (use --headless for CLI)", 10, 0
str_err_cdp:    db "assemblium: failed to bind CDP port on 127.0.0.1", 10, 0
str_err_png:    db "assemblium: failed to write screenshot PNG", 10, 0
str_err_pdf:    db "assemblium: failed to write PDF 1.4 file", 10, 0
str_err_wav:    db "assemblium: failed to write WAV audio file", 10, 0
str_err_sbx:    db "assemblium: failed to install seccomp-bpf sandbox", 10, 0
str_cdp_ready:  db "DevTools listening on ws://127.0.0.1:", 0
str_cdp_tail:   db "/devtools/browser/1", 10, 0

str_bench_hdr:  db "=== Assemblium Pure-ASM x86-64 JS JIT Benchmark ===", 10, 0
str_bench_int:  db "Interpreter (ASM): ", 0
str_bench_jit:  db "Native JIT (W^X):  ", 0
str_bench_us:   db " us  (result=", 0
str_bench_end:  db ")", 10, 0
str_bench_spd:  db "Speedup:           ", 0
str_bench_x:    db "x  (bit-identical: ", 0
str_bench_eq:   db "YES)", 10, 0
str_bench_neq:  db "NO)", 10, 0

str_stats_url:  db "URL:      ", 0
str_stats_st:   db "Status:   ", 0
str_stats_proto:db "Protocol: ", 0
str_proto_h3:   db "HTTP/3 (QUIC v1 over UDP + QPACK + AES-NI)", 10, 0
str_proto_h2:   db "HTTP/2 (h2 multiplexed)", 10, 0
str_proto_h1:   db "HTTP/1.1", 10, 0
str_stats_tls:  db "TLS 1.3:  ", 0
str_stats_yes:  db "yes (pure ASM X25519 + AES-128-GCM / ChaCha20-Poly1305)", 10, 0
str_stats_no:   db "no", 10, 0
str_stats_pq:   db "PQ KEM:   ", 0
str_pq_yes:     db "X25519MLKEM768 (FIPS 203 Post-Quantum Hybrid)", 10, 0
str_pq_no:      db "X25519 (classical)", 10, 0
str_stats_x509: db "X.509:    ", 0
str_x509_ok:    db "verified (host CA store, fail-closed)", 10, 0
str_x509_skip:  db "unverified (--insecure or non-HTTPS)", 10, 0
str_stats_elf:  db "ELF Size: ", 0
str_stats_bytes:db " bytes", 10, 0
str_stats_boot: db "Boot:     ", 0
str_stats_load: db "Load:     ", 0
str_stats_us:   db " us", 10, 0
str_stats_rss:  db "Peak RSS: ", 0
str_stats_kb:   db " KB", 10, 0
str_stats_nodes:db "DOM:      ", 0
str_stats_ncnt: db " nodes", 10, 0
str_stats_ttf:  db "Font:     ", 0
str_ttf_yes:    db "TrueType (.ttf) Bezier AA (pure ASM, 0 FreeType)", 10, 0
str_ttf_no:     db "Embedded bitmap AA fallback", 10, 0
str_stats_thr:  db "Threads:  ", 0
str_thr_sfx:    db " raw clone+futex workers (0 libpthread)", 10, 0
str_stats_sbx:  db "Sandbox:  ", 0
str_sbx_yes:    db "seccomp-bpf ACTIVE (30-syscall allowlist)", 10, 0
str_sbx_no:     db "inactive (pass --sandbox to enable)", 10, 0
str_stats_iso:  db "Isolate:  ", 0
str_iso_yes:    db "Multi-process Site Isolation (Landlock + seccomp + memfd)", 10, 0
str_iso_no:     db "Single-process (pass --isolate to enable)", 10, 0
str_stats_br:   db "Brotli:   ", 0
str_br_yes:     db "yes (RFC 7932 pure ASM)", 10, 0
str_br_no:      db "no", 10, 0
str_stats_cache:db "Cache:    ", 0
str_cache_yes:  db "HIT (ServiceWorker / persistent HTTP disk cache)", 10, 0
str_cache_no:   db "MISS (live network or file)", 10, 0
str_stats_alsa: db "ALSA:     ", 0
str_alsa_yes:   db "raw kernel /dev/snd/pcm ioctl active (0 libasound)", 10, 0
str_alsa_no:    db "silent/WAV fallback (headless or device busy)", 10, 0
str_nl:         db 10, 0

attr_href:      db "href"
attr_src:       db "src"
attr_rel:       db "rel"
attr_media:     db "media"
attr_disabled:  db "disabled"
attr_action:    db "action"
attr_method:    db "method"
attr_name:      db "name"
attr_type:      db "type"
attr_value:     db "value"
attr_srcset:    db "srcset"
str_stylesheet: db "stylesheet"
str_print:      db "print"
str_dark_media: db "dark"
str_picture:    db "picture"
str_source:     db "source"
str_img_png:    db "image/png"
str_img_jpeg:   db "image/jpeg"
str_max_width:  db "max-width"
str_submit:     db "submit"
str_post:       db "post"
str_https_pre:  db "https://"
str_file_pre:   db "file://"
str_about_url:  db "assemblium://about", 0
str_console_wel:db "Assemblium v0.11.0 JS Console (Shadow DOM, Custom Elements, MSE H.264 Main + AAC-LC, W^X JS/WASM/WGSL JIT, Agent MCP/CDP)", 10, 0
str_err_html_1: db "<html><body style='background:#fff;color:#1f2328;padding:32px'><h1>Connection / TLS Error</h1><p>Assemblium could not load: <b>", 0
str_err_html_2: db "</b></p><p>Possible cause: TLS X.509 certificate verification failed (fail-closed), DNS error, or network unreachable.</p></body></html>", 0

; Built-in assemblium://about v0.6.0 page template
about_html_p1:
    db "<!DOCTYPE html><html><head><title>assemblium://about</title><style>"
    db "body{background-color:#0d1117;color:#e6edf3;margin:14px;padding:8px;}"
    db ".hero{background-color:#161b22;border-color:#30363d;border-radius:12px;padding:16px;margin-bottom:10px;}"
    db ".grid{display:grid;grid-template-columns:1fr 1fr;gap:10px;margin-bottom:10px;}"
    db ".card{background-color:#161b22;border-color:#30363d;border-radius:10px;padding:12px;}"
    db ".ok{color:#7ee787;font-weight:bold;}"
    db ".pq{color:#d2a8ff;font-weight:bold;}"
    db ".cy{color:#79c0ff;font-weight:bold;}"
    db ".dim{color:#8b949e;}"
    db "a{color:#58a6ff;}"
    db "</style></head><body>"
    db "<div class='hero'><center>"
    db "<h1>Assemblium v0.11.0</h1>"
    db "<p class='dim'>Experimental Pure x86-64 NASM Assembly Web Browser (Not a Chrome Replacement) &mdash; Under 1 MB Static ELF, Zero C/Rust, Zero libc, Zero Shared Libraries</p>"
    db "<p class='ok'>Static ELF: ", 0
about_html_p2:
    db " KB (", 0
about_html_p3:
    db " bytes) &middot; 0 Shared Libraries &middot; CPU: ", 0
about_html_simd_full: db "SSE2 + AVX2 + AES-NI + PCLMULQDQ", 0
about_html_simd_avx2: db "SSE2 + AVX2", 0
about_html_simd_sse2: db "SSE2", 0
about_html_p3b:
    db " &middot; Threads: ", 0
about_html_p3c:
    db " raw clone+futex</p></center></div>"
    db "<div class='grid'>"
    db "<div class='card'><h2>Security, Isolation &amp; Modern Net</h2>"
    db "<p><span class='pq'>Post-Quantum TLS 1.3:</span> FIPS 203 ML-KEM-768 + X25519 (0x11EC) over QUIC v1 / HTTP/3</p>"
    db "<p><span class='ok'>MV3 Extensions &amp; WebRTC Video:</span> Chrome Manifest V3 DNR (&lt;1 us), 2-Process VP8 + DTLS-SRTP Video Call</p>"
    db "<p><span class='ok'>Site Isolation &amp; Storage:</span> Landlock + seccomp-bpf + memfd SHM, Brotli, WOFF2, ServiceWorker &amp; IndexedDB</p>"
    db "<p><span class='ok'>AI Agents &amp; Scraping:</span> Set-of-Mark (--screenshot-som), 10-Tool MCP, Playwright CDP, Serve API &amp; Proxies</p>"
    db "</div>"
    db "<div class='card'><h2>JIT Compilers, Media &amp; Web Standards</h2>"
    db "<p><span class='cy'>WebGPU AVX2 + WASI + JS JIT:</span> 3 strict W^X JITs &mdash; WGSL AVX2/FMA 3D, DOOM (1,614 FPS), SQLite 3.55, 99.87% WASM</p>"
    db "<p><span class='cy'>Real Web Media &amp; PDF:</span> H.264 Main CABAC + AAC-LC + fMP4 MSE + Built-In PDF 1.4-1.7 Renderer</p>"
    db "<p><span class='cy'>ES2022+ &amp; Frameworks:</span> 89.0% TC39 Test262 (178/200), unmodified React 18, Preact 10, htmx 2 &amp; live SPAs</p>"
    db "<p><span class='cy'>Chrome-Grade CSS4 &amp; Acid2:</span> @layer/@supports/Nesting/oklch/RTL Arabic BiDi + Canonical Acid2 (0 red px)</p>"
    db "</div></div>"
    db "<div class='grid'>"
    db "<div class='card'><h2>Live Post-Quantum HTTPS / HTTP/3 / Brotli Sites</h2>"
    db "<p><a href='https://www.google.com/?hl=en'>Google Search (Live PQ X25519MLKEM768 + HTTP/3 + RTL Arabic)</a></p>"
    db "<p><a href='https://react.dev/'>React.dev</a> &middot; <a href='https://github.com/torvalds/linux'>GitHub Linux</a> &middot; <a href='https://en.wikipedia.org/wiki/X86-64'>Wikipedia x86-64</a></p>"
    db "<p><a href='https://svelte.dev/'>Svelte.dev</a> &middot; <a href='https://preactjs.com/'>PreactJS</a> &middot; <a href='https://news.ycombinator.com/'>Hacker News</a> &middot; <a href='https://lobste.rs/'>Lobsters</a></p>"
    db "<p><a href='https://cloudflare.com/'>Cloudflare (Live HTTP/3 + Brotli)</a> &middot; <a href='https://htmx.org/'>htmx.org</a></p>"
    db "</div>"
    db "<div class='card'><h2>Third-Party Proofs &amp; Built-In Demos</h2>"
    db "<p><a href='file://demo/doom_real.html'>Real Unmodified DOOM</a> &middot; <a href='file://demo/webgpu.html'>WebGPU AVX2 3D</a> &middot; <a href='file://demo/video_mp4.html'>H.264 MP4 Video</a></p>"
    db "<p><a href='file://demo/webrtc_video.html'>WebRTC Video Call</a> &middot; <a href='file://tests/fixtures/acid2_w3c.html'>Canonical W3C Acid2</a> &middot; <a href='file://demo/offline_pwa.html'>Offline PWA</a></p>"
    db "<p><a href='file://demo/webgl.html'>SSE2 3D WebGL</a> &middot; <a href='file://demo/wasm_demo.html'>WASM Mandelbrot</a> &middot; <a href='file://demo/raycaster.html'>3D Raycaster</a></p>"
    db "<p><a href='file://demo/audio.html'>Web Audio DSP</a> &middot; <a href='file://demo/video.html'>VP8 WebM</a> &middot; <a href='file://tests/fixtures/acid1_w3c.htm'>Canonical W3C Acid1</a></p>"
    db "</div></div></body></html>", 0

section .bss
align 16
g_state:        resb BS_SIZE
g_tabs:         resb (MAX_TABS * TAB_SIZE)
g_envp:         resq 1
g_opt_headless: resd 1
g_opt_markdown: resd 1
g_opt_text:     resd 1
g_opt_links:    resd 1
g_opt_stats:    resd 1
g_opt_width:    resd 1
g_opt_height:   resd 1
g_opt_cdp_port: resd 1
g_opt_devtools: resd 1
g_opt_dt_tab:   resd 1
g_opt_mcp:      resd 1
g_opt_sandbox:  resd 1
g_opt_sec_test: resd 1
g_opt_isolate:  resd 1
g_opt_test_iso: resd 1
g_opt_disp_mode:resd 1          ; 0=auto, 1=x11, 2=wayland
g_opt_h3_mode:  resd 1
g_opt_shot:     resq 1
g_opt_pdf:      resq 1
g_opt_audio:    resq 1
g_opt_font:     resq 1
g_opt_data_dir: resq 1
g_opt_wad:      resq 1
g_opt_find:     resq 1
g_opt_url:      resq 1
g_opt_serve:    resd 1
g_opt_srv_port: resd 1
g_opt_srv_wrks: resd 1
g_opt_a11y:     resd 1
g_opt_json:     resd 1
g_opt_no_sbx:   resd 1
g_opt_proxy_set:resd 1
g_opt_pad_v10:  resd 1
g_url_snap:     resb URL_MAX_LEN
g_url_snap_len: resd 1
g_click_field:  resd 1
g_gui_clip_tmp: resb 16384
g_gui_ins_buf:  resb 8

; Scratch arrays for subresource loading
g_sub_resps:    resb (SUBRES_MAX * RESP_SIZE)
g_sub_urls:     resb (SUBRES_MAX * URL_MAX_LEN)
g_sub_nodes:    resd SUBRES_MAX
g_sub_kinds:    resd SUBRES_MAX
g_sub_url_lens: resd SUBRES_MAX
g_sub_ptrs:     resq SUBRES_MAX
g_sub_plens:    resd SUBRES_MAX
g_sub_rptrs:    resq SUBRES_MAX
g_sub_map:      resd SUBRES_MAX

section .text

%ifidn __OUTPUT_FORMAT__, elf64
global _start
%endif
global assemblium_main
global browser_navigate
global browser_submit_form

%ifidn __OUTPUT_FORMAT__, elf64
; ============================================================================
; _start - Linux ELF entry point
; ============================================================================
_start:
    xor ebp, ebp
    mov rdi, [rsp]              ; argc
    lea rsi, [rsp + 8]          ; argv
    lea rdx, [rsi + rdi*8 + 8]  ; envp
    and rsp, ~15
    jmp assemblium_main
%endif

; ============================================================================
; assemblium_main(rdi=argc, rsi=argv, rdx=envp) - Cross-OS entry point
; ============================================================================
assemblium_main:
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx

    call sys_now_us
    mov [rel g_state + BS_BOOT_START_US], rax
    mov [rel g_envp], r14

    mov dword [rel g_opt_width], ASSEMBLIUM_DEFAULT_W
    mov dword [rel g_opt_height], ASSEMBLIUM_DEFAULT_H
    mov dword [rel g_opt_cdp_port], 0
    mov dword [rel g_opt_h3_mode], 1
    mov dword [rel g_state + BS_PREFER_H3], 1
    mov dword [rel g_state + BS_FOCUSED_NODE], -1
    mov dword [rel g_state + BS_HOVER_NODE], -1
    mov dword [rel g_state + BS_PICKER_NODE], -1
    mov dword [rel g_state + BS_SELECTED_NODE], -1
    mov dword [rel g_state + BS_HIST_POS], -1
    call ext_init
    lea rdi, [rel webgpu_get_jit_count]
    lea rsi, [rel webgpu_get_jit_entry]
    call devtools_set_wgsl_jit_cb
    mov dword [rel g_state + BS_CDP + CDP_LISTEN_FD], -1
    mov dword [rel g_state + BS_CDP + CDP_CLIENT_FD], -1
    mov dword [rel g_state + BS_TAB_COUNT], 1
    mov dword [rel g_state + BS_ACTIVE_TAB], 0
    lea rax, [rel g_tabs]
    mov [rel g_state + BS_TABS_PTR], rax

    mov rbx, 1
.arg_loop:
    cmp rbx, r12
    jae .args_done
    mov r15, [r13 + rbx*8]

    mov rdi, r15
    lea rsi, [rel opt_version]
    call str_cmp
    test rax, rax
    jnz .chk_help
    mov edi, STDOUT_FD
    lea rsi, [rel str_version]
    call print_cstr
    xor edi, edi
    call sys_exit

.chk_help:
    mov rdi, r15
    lea rsi, [rel opt_help]
    call str_cmp
    test rax, rax
    jnz .chk_js_bench
    mov edi, STDOUT_FD
    lea rsi, [rel str_usage]
    call print_cstr
    xor edi, edi
    call sys_exit

.chk_js_bench:
    mov rdi, r15
    lea rsi, [rel opt_js_bench]
    call str_cmp
    test rax, rax
    jnz .chk_mcp
    call run_cli_js_bench
    xor edi, edi
    call sys_exit

.chk_mcp:
    mov rdi, r15
    lea rsi, [rel opt_mcp]
    call str_cmp
    test rax, rax
    jnz .chk_insecure
    mov dword [rel g_opt_mcp], 1
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_insecure:
    mov rdi, r15
    lea rsi, [rel opt_insecure]
    call str_cmp
    test rax, rax
    jnz .chk_devtools
    mov dword [rel g_tls_insecure], 1
    jmp .arg_next

.chk_devtools:
    mov rdi, r15
    lea rsi, [rel opt_devtools]
    call str_cmp
    test rax, rax
    jnz .chk_dt_tab
    mov dword [rel g_opt_devtools], 1
    jmp .arg_next

.chk_dt_tab:
    mov rdi, r15
    lea rsi, [rel opt_dt_tab]
    call str_cmp
    test rax, rax
    jnz .chk_http3
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call str_len
    mov rsi, rax
    mov rdi, [r13 + rbx*8]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    cmp eax, 0
    jl .arg_next
    cmp eax, DTAB_PERF
    jg .arg_next
    mov [rel g_opt_dt_tab], eax
    mov dword [rel g_opt_devtools], 1
    jmp .arg_next

.chk_http3:
    mov rdi, r15
    lea rsi, [rel opt_http3]
    call str_cmp
    test rax, rax
    jnz .chk_no_http3
    mov dword [rel g_opt_h3_mode], 2
    jmp .arg_next

.chk_no_http3:
    mov rdi, r15
    lea rsi, [rel opt_no_http3]
    call str_cmp
    test rax, rax
    jnz .chk_isolate
    mov dword [rel g_opt_h3_mode], 0
    jmp .arg_next

.chk_isolate:
    mov rdi, r15
    lea rsi, [rel opt_isolate]
    call str_cmp
    test rax, rax
    jnz .chk_test_iso
    mov dword [rel g_opt_isolate], 1
    jmp .arg_next

.chk_test_iso:
    mov rdi, r15
    lea rsi, [rel opt_test_iso]
    call str_cmp
    test rax, rax
    jnz .chk_display
    mov dword [rel g_opt_test_iso], 1
    jmp .arg_next

.chk_display:
    mov rdi, r15
    lea rsi, [rel opt_display]
    call str_cmp
    test rax, rax
    jnz .chk_sandbox
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    lea rsi, [rel opt_disp_wl]
    call str_cmp
    test rax, rax
    jnz .chk_disp_x11
    mov dword [rel g_opt_disp_mode], 2
    jmp .arg_next
.chk_disp_x11:
    mov rdi, [r13 + rbx*8]
    lea rsi, [rel opt_disp_x11]
    call str_cmp
    test rax, rax
    jnz .arg_next
    mov dword [rel g_opt_disp_mode], 1
    jmp .arg_next

.chk_sandbox:
    mov rdi, r15
    lea rsi, [rel opt_sandbox]
    call str_cmp
    test rax, rax
    jnz .chk_sec_test
    mov dword [rel g_opt_sandbox], 1
    jmp .arg_next

.chk_sec_test:
    mov rdi, r15
    lea rsi, [rel opt_sec_test]
    call str_cmp
    test rax, rax
    jnz .chk_pdf
    mov dword [rel g_opt_sec_test], 1
    mov dword [rel g_opt_sandbox], 1
    jmp .arg_next

.chk_pdf:
    mov rdi, r15
    lea rsi, [rel opt_pdf]
    call str_cmp
    test rax, rax
    jnz .chk_audio_out
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_opt_pdf], rax
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_audio_out:
    mov rdi, r15
    lea rsi, [rel opt_audio_out]
    call str_cmp
    test rax, rax
    jnz .chk_font
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_opt_audio], rax
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_font:
    mov rdi, r15
    lea rsi, [rel opt_font]
    call str_cmp
    test rax, rax
    jnz .chk_data_dir
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_opt_font], rax
    jmp .arg_next

.chk_data_dir:
    mov rdi, r15
    lea rsi, [rel opt_data_dir]
    call str_cmp
    test rax, rax
    jnz .chk_wad
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_opt_data_dir], rax
    jmp .arg_next

.chk_wad:
    mov rdi, r15
    lea rsi, [rel opt_wad]
    call str_cmp
    test rax, rax
    jnz .chk_load_ext
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_opt_wad], rax
    jmp .arg_next

.chk_load_ext:
    mov rdi, r15
    lea rsi, [rel opt_load_ext]
    call str_cmp
    test rax, rax
    jnz .chk_load_ext_eq
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call ext_load_dir
    call ext_get_loaded_count
    mov [rel g_state + BS_EXT_LOADED], eax
    jmp .arg_next

.chk_load_ext_eq:
    mov rdi, r15
    lea rsi, [rel opt_load_ext_eq]
    mov edx, 17
    call str_casecmp
    test rax, rax
    jnz .chk_find
    lea rdi, [r15 + 17]
    call ext_load_dir
    call ext_get_loaded_count
    mov [rel g_state + BS_EXT_LOADED], eax
    jmp .arg_next

.chk_find:
    mov rdi, r15
    lea rsi, [rel opt_find]
    call str_cmp
    test rax, rax
    jnz .chk_headless
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_opt_find], rax
    jmp .arg_next

.chk_headless:
    mov rdi, r15
    lea rsi, [rel opt_headless]
    call str_cmp
    test rax, rax
    jnz .chk_markdown
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_markdown:
    mov rdi, r15
    lea rsi, [rel opt_markdown]
    call str_cmp
    test rax, rax
    jnz .chk_text
    mov dword [rel g_opt_markdown], 1
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_text:
    mov rdi, r15
    lea rsi, [rel opt_text]
    call str_cmp
    test rax, rax
    jnz .chk_links
    mov dword [rel g_opt_text], 1
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_links:
    mov rdi, r15
    lea rsi, [rel opt_links]
    call str_cmp
    test rax, rax
    jnz .chk_stats
    mov dword [rel g_opt_links], 1
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_stats:
    mov rdi, r15
    lea rsi, [rel opt_stats]
    call str_cmp
    test rax, rax
    jnz .chk_screenshot
    mov dword [rel g_opt_stats], 1
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_screenshot:
    mov rdi, r15
    lea rsi, [rel opt_screenshot]
    call str_cmp
    test rax, rax
    jnz .chk_width
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_opt_shot], rax
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_width:
    mov rdi, r15
    lea rsi, [rel opt_width]
    call str_cmp
    test rax, rax
    jnz .chk_height
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call str_len
    mov rsi, rax
    mov rdi, [r13 + rbx*8]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    cmp eax, 320
    jl .arg_next
    cmp eax, 3840
    jg .arg_next
    mov [rel g_opt_width], eax
    jmp .arg_next

.chk_height:
    mov rdi, r15
    lea rsi, [rel opt_height]
    call str_cmp
    test rax, rax
    jnz .chk_cdp_eq
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call str_len
    mov rsi, rax
    mov rdi, [r13 + rbx*8]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    cmp eax, 240
    jl .arg_next
    cmp eax, 2160
    jg .arg_next
    mov [rel g_opt_height], eax
    jmp .arg_next

.chk_cdp_eq:
    mov rdi, r15
    lea rsi, [rel opt_cdp_eq]
    mov edx, 24
    call str_ncmp
    test rax, rax
    jnz .chk_cdp
    lea rdi, [r15 + 24]
    call str_len
    mov rsi, rax
    lea rdi, [r15 + 24]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    mov [rel g_opt_cdp_port], eax
    jmp .arg_next

.chk_cdp:
    mov rdi, r15
    lea rsi, [rel opt_cdp]
    call str_cmp
    test rax, rax
    jnz .chk_serve
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call str_len
    mov rsi, rax
    mov rdi, [r13 + rbx*8]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    mov [rel g_opt_cdp_port], eax
    jmp .arg_next

.chk_serve:
    mov rdi, r15
    lea rsi, [rel opt_serve]
    call str_cmp
    test rax, rax
    jnz .chk_port
    mov dword [rel g_opt_serve], 1
    mov dword [rel g_opt_headless], 1
    cmp dword [rel g_opt_srv_port], 0
    jne .arg_next
    mov dword [rel g_opt_srv_port], 8080
    jmp .arg_next

.chk_port:
    mov rdi, r15
    lea rsi, [rel opt_port]
    call str_cmp
    test rax, rax
    jnz .chk_workers
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call str_len
    mov rsi, rax
    mov rdi, [r13 + rbx*8]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    mov [rel g_opt_srv_port], eax
    jmp .arg_next

.chk_workers:
    mov rdi, r15
    lea rsi, [rel opt_workers]
    call str_cmp
    test rax, rax
    jnz .chk_a11y
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call str_len
    mov rsi, rax
    mov rdi, [r13 + rbx*8]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    mov [rel g_opt_srv_wrks], eax
    jmp .arg_next

.chk_a11y:
    mov rdi, r15
    lea rsi, [rel opt_a11y]
    call str_cmp
    test rax, rax
    jnz .chk_shot_som
    mov dword [rel g_opt_a11y], 1
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_shot_som:
    mov rdi, r15
    lea rsi, [rel opt_shot_som]
    call str_cmp
    test rax, rax
    jnz .chk_som
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_opt_shot], rax
    mov dword [rel g_state + BS_SOM_ACTIVE], 1
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_som:
    mov rdi, r15
    lea rsi, [rel opt_som]
    call str_cmp
    test rax, rax
    jnz .chk_main_only
    mov dword [rel g_state + BS_SOM_ACTIVE], 1
    jmp .arg_next

.chk_main_only:
    mov rdi, r15
    lea rsi, [rel opt_main_only]
    call str_cmp
    test rax, rax
    jnz .chk_select
    mov dword [rel g_state + BS_MAIN_ONLY], 1
    jmp .arg_next

.chk_select:
    mov rdi, r15
    lea rsi, [rel opt_select]
    call str_cmp
    test rax, rax
    jnz .chk_json
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_state + BS_SELECT_PTR], rax
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_json:
    mov rdi, r15
    lea rsi, [rel opt_json]
    call str_cmp
    test rax, rax
    jnz .chk_proxy
    mov dword [rel g_opt_json], 1
    mov dword [rel g_opt_headless], 1
    jmp .arg_next

.chk_proxy:
    mov rdi, r15
    lea rsi, [rel opt_proxy]
    call str_cmp
    test rax, rax
    jnz .chk_header
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call http_set_proxy
    mov dword [rel g_opt_proxy_set], 1
    jmp .arg_next

.chk_header:
    mov rdi, r15
    lea rsi, [rel opt_header]
    call str_cmp
    test rax, rax
    jnz .chk_ua
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call http_add_header
    jmp .arg_next

.chk_ua:
    mov rdi, r15
    lea rsi, [rel opt_ua]
    call str_cmp
    test rax, rax
    jnz .chk_timeout
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call http_set_user_agent
    jmp .arg_next

.chk_timeout:
    mov rdi, r15
    lea rsi, [rel opt_timeout]
    call str_cmp
    test rax, rax
    jnz .chk_blk_assets
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call str_len
    mov rsi, rax
    mov rdi, [r13 + rbx*8]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    mov [rel g_state + BS_TIMEOUT_MS], eax
    mov edi, eax
    call http_set_timeout_ms
    jmp .arg_next

.chk_blk_assets:
    mov rdi, r15
    lea rsi, [rel opt_blk_assets]
    call str_cmp
    test rax, rax
    jnz .chk_blk_imgs
    or dword [rel g_state + BS_BLOCK_FLAGS], BS_BLOCK_ALL
    jmp .arg_next

.chk_blk_imgs:
    mov rdi, r15
    lea rsi, [rel opt_blk_imgs]
    call str_cmp
    test rax, rax
    jnz .chk_blk_fonts
    or dword [rel g_state + BS_BLOCK_FLAGS], BS_BLOCK_IMG
    jmp .arg_next

.chk_blk_fonts:
    mov rdi, r15
    lea rsi, [rel opt_blk_fonts]
    call str_cmp
    test rax, rax
    jnz .chk_blk_media
    or dword [rel g_state + BS_BLOCK_FLAGS], BS_BLOCK_FONT
    jmp .arg_next

.chk_blk_media:
    mov rdi, r15
    lea rsi, [rel opt_blk_media]
    call str_cmp
    test rax, rax
    jnz .chk_wait_for
    or dword [rel g_state + BS_BLOCK_FLAGS], BS_BLOCK_MEDIA
    jmp .arg_next

.chk_wait_for:
    mov rdi, r15
    lea rsi, [rel opt_wait_for]
    call str_cmp
    test rax, rax
    jnz .chk_wait_idle
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rax, [r13 + rbx*8]
    mov [rel g_state + BS_WAIT_SEL_PTR], rax
    jmp .arg_next

.chk_wait_idle:
    mov rdi, r15
    lea rsi, [rel opt_wait_idle]
    call str_cmp
    test rax, rax
    jnz .chk_no_sandbox
    inc rbx
    cmp rbx, r12
    jae .args_done
    mov rdi, [r13 + rbx*8]
    call str_len
    mov rsi, rax
    mov rdi, [r13 + rbx*8]
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    mov [rel g_state + BS_WAIT_IDLE_MS], eax
    jmp .arg_next

.chk_no_sandbox:
    mov rdi, r15
    lea rsi, [rel opt_no_sandbox]
    call str_cmp
    test rax, rax
    jnz .chk_trace_js
    mov dword [rel g_opt_no_sbx], 1
    mov dword [rel g_state + BS_NO_SANDBOX], 1
    jmp .arg_next

.chk_trace_js:
    mov rdi, r15
    lea rsi, [rel opt_trace_js]
    call str_cmp
    test rax, rax
    jnz .chk_url
    mov dword [rel g_js_trace], 1
    jmp .arg_next

.chk_url:
    cmp byte [r15], '-'
    je .arg_next
    mov [rel g_opt_url], r15

.arg_next:
    inc rbx
    jmp .arg_loop

.args_done:
    lea rdi, [rel g_state + BS_DOC]
    call dom_init
    test rax, rax
    js .fatal_exit

    lea rdi, [rel g_state + BS_LAYOUT]
    call layout_init
    test rax, rax
    js .fatal_exit

    lea rdi, [rel g_state + BS_FB]
    mov esi, [rel g_opt_width]
    mov edx, [rel g_opt_height]
    call fb_init
    test rax, rax
    js .fatal_exit

    mov edi, [rel g_opt_width]
    mov esi, [rel g_opt_height]
    call css_set_viewport

    mov rdi, HISTORY_MAX * URL_MAX_LEN
    call mem_alloc_pages
    mov [rel g_state + BS_HIST_BUF], rax

    mov rdi, NETLOG_MAX * NETLOG_ENTRY_SIZE
    call mem_alloc_pages
    mov [rel g_state + BS_NETLOG_PTR], rax
    mov dword [rel g_state + BS_NETLOG_COUNT], 0

    mov rdi, 16384
    call mem_alloc_pages
    mov [rel g_state + BS_CONSOLE_LOG_PTR], rax
    test rax, rax
    jz .skip_cwel
    lea rdi, [rel str_console_wel]
    call str_len
    mov [rel g_state + BS_CONSOLE_LOG_LEN], eax
    mov rdi, [rel g_state + BS_CONSOLE_LOG_PTR]
    lea rsi, [rel str_console_wel]
    mov edx, eax
    call mem_copy
.skip_cwel:

    mov dword [rel g_tabs + TAB_ACTIVE], 1

    call sys_get_self_size
    mov [rel g_state + BS_ELF_SIZE], rax
    call sys_now_us
    sub rax, [rel g_state + BS_BOOT_START_US]
    mov [rel g_state + BS_BOOT_US], rax

    mov eax, [rel g_opt_headless]
    mov [rel g_state + BS_HEADLESS], eax
    xor eax, 1
    mov [rel g_state + BS_DRAW_CHROME], eax
    mov eax, [rel g_opt_devtools]
    mov [rel g_state + BS_DEVTOOLS_OPEN], eax
    mov eax, [rel g_opt_dt_tab]
    mov [rel g_state + BS_DEVTOOLS_TAB], eax

    ; Configure HTTP/3 preference & environment proxies (HTTP_PROXY/HTTPS_PROXY/ALL_PROXY)
    mov edi, [rel g_opt_h3_mode]
    mov [rel g_state + BS_PREFER_H3], edi
    call http_set_prefer_h3
    cmp dword [rel g_opt_proxy_set], 0
    jne .skip_env_proxy
    mov rdi, [rel g_envp]
    call http_init_env_proxy
.skip_env_proxy:

    ; Initialize persistent storage (HTTP disk cache / ServiceWorker / IndexedDB / Cookie Jar)
    mov rdi, [rel g_opt_data_dir]
    mov [rel g_state + BS_DATA_DIR_PTR], rdi
    test rdi, rdi
    jnz .do_storage_init
    cmp dword [rel g_opt_links], 0
    jne .skip_storage_init
.do_storage_init:
    mov rdi, [rel g_opt_data_dir]
    mov rsi, [rel g_envp]
    call storage_init
    mov rdi, [rel g_opt_data_dir]
    call http_cookie_init
.skip_storage_init:

    ; Pass --wad path to WASI/DOOM runtime if provided
    mov rdi, [rel g_opt_wad]
    mov [rel g_state + BS_WAD_PATH_PTR], rdi
    test rdi, rdi
    jz .no_cli_wad
    call wasi_set_wad_path
.no_cli_wad:

    ; Pre-populate Ctrl+F find query if --find was passed
    mov rsi, [rel g_opt_find]
    test rsi, rsi
    jz .no_cli_find
    mov rdi, rsi
    call str_len
    cmp rax, 126
    jbe .cf_ok
    mov rax, 126
.cf_ok:
    mov [rel g_state + BS_FIND_LEN], eax
    mov dword [rel g_state + BS_FIND_OPEN], 1
    lea rdi, [rel g_state + BS_FIND_BUF]
    mov rsi, [rel g_opt_find]
    mov edx, eax
    push rdi
    push rax
    call mem_copy
    pop rax
    pop rdi
    mov byte [rdi + rax], 0
.no_cli_find:

    ; Initialize TrueType (.ttf) Bezier rasterizer & raw clone+futex workers
    ; (skip on pure text-only --links/--text/--markdown CLI for sub-12ms extraction!)
    cmp dword [rel g_opt_headless], 0
    je .init_gfx_thr
    cmp qword [rel g_opt_shot], 0
    jne .init_gfx_thr
    cmp qword [rel g_opt_pdf], 0
    jne .init_gfx_thr
    cmp qword [rel g_opt_audio], 0
    jne .init_gfx_thr
    cmp dword [rel g_opt_stats], 0
    jne .init_gfx_thr
    cmp dword [rel g_opt_cdp_port], 0
    jne .init_gfx_thr
    cmp dword [rel g_opt_mcp], 0
    jne .init_gfx_thr
    cmp dword [rel g_opt_serve], 0
    jne .init_gfx_thr
    cmp dword [rel g_opt_a11y], 0
    jne .init_gfx_thr
    cmp dword [rel g_opt_json], 0
    jne .init_gfx_thr
    jmp .skip_thr
.init_gfx_thr:
    mov rdi, [rel g_opt_font]
    call ttf_init
    mov [rel g_state + BS_TTF_ACTIVE], eax

    mov edi, 4
    call threads_init
    call threads_get_count
    mov [rel g_state + BS_THREAD_COUNT], eax

    ; Probe raw Linux kernel ALSA PCM ioctl (clean 0 fallback on headless hosts)
    mov edi, 44100
    mov esi, 2
    call alsa_init
    mov [rel g_state + BS_ALSA_ACTIVE], eax
.skip_thr:

    ; Handle --test-isolation self-test (spawns 2 isolated renderers, checks Landlock, crashes Tab 0, verifies Tab 1 alive!)
    cmp dword [rel g_opt_test_iso], 0
    je .chk_iso_flag
    call run_isolation_self_test
    mov edi, eax
    call sys_exit

.chk_iso_flag:
    cmp dword [rel g_opt_isolate], 0
    je .after_iso_init
    call iso_init_browser
    xor edi, edi
    mov esi, [rel g_opt_width]
    mov edx, [rel g_opt_height]
    call iso_spawn_renderer
    test rax, rax
    js .after_iso_init
    mov dword [rel g_state + BS_ISOLATION_ACTIVE], 1
    sub rsp, 32
    xor edi, edi
    lea rsi, [rsp]              ; pid_out
    lea rdx, [rsp + 8]          ; crashed_out
    lea rcx, [rsp + 16]         ; memfd_bytes_out
    lea r8,  [rsp + 24]         ; landlock_out
    call iso_get_info
    mov eax, [rsp]
    mov [rel g_state + BS_RENDERER_PID], eax
    mov eax, [rsp + 8]
    mov [rel g_state + BS_RENDERER_CRASHED], eax
    mov rax, [rsp + 16]
    mov [rel g_state + BS_MEMFD_BYTES], rax
    mov eax, [rsp + 24]
    mov [rel g_state + BS_LANDLOCK_ACTIVE], eax
    add rsp, 32
.after_iso_init:

    ; Sandbox-by-default in --headless, --mcp, and serve modes (unless --no-sandbox);
    ; explicit --sandbox fails closed on error, default auto-sandbox degrades cleanly on nested containers.
    cmp dword [rel g_opt_sandbox], 0
    jne .do_explicit_sbx
    cmp dword [rel g_opt_no_sbx], 0
    jne .after_sandbox
    cmp dword [rel g_opt_headless], 0
    jne .do_auto_sbx
    cmp dword [rel g_opt_mcp], 0
    jne .do_auto_sbx
    cmp dword [rel g_opt_serve], 0
    jne .do_auto_sbx
    jmp .after_sandbox
.do_auto_sbx:
    call sys_install_seccomp_sandbox
    test rax, rax
    js .after_sandbox
    mov dword [rel g_state + BS_SANDBOX_ACTIVE], 1
    jmp .after_sandbox
.do_explicit_sbx:
    call sys_install_seccomp_sandbox
    test rax, rax
    js .sbx_err
    mov dword [rel g_state + BS_SANDBOX_ACTIVE], 1
    cmp dword [rel g_opt_sec_test], 0
    je .after_sandbox
    call sys_test_seccomp_violation
    mov edi, 99
    call sys_exit
.after_sandbox:

    ; assemblium serve --port <N> [--workers <K>] warm HTTP API daemon!
    cmp dword [rel g_opt_serve], 0
    je .not_serve
    lea rdi, [rel g_state]
    mov esi, [rel g_opt_srv_port]
    mov edx, [rel g_opt_srv_wrks]
    call serve_run_loop
    xor edi, edi
    call sys_exit
.not_serve:

    ; --mcp stdio server mode!
    cmp dword [rel g_opt_mcp], 0
    je .not_mcp
    lea rdi, [rel g_state]
    call mcp_serve_loop
    xor edi, edi
    call sys_exit
.not_mcp:

    ; Initialize CDP server if requested
    mov esi, [rel g_opt_cdp_port]
    test esi, esi
    jz .after_cdp_init
    lea rdi, [rel g_state + BS_CDP]
    call cdp_init
    test rax, rax
    js .cdp_err
    mov edi, STDERR_FD
    lea rsi, [rel str_cdp_ready]
    call print_cstr
    mov edi, STDERR_FD
    mov esi, [rel g_opt_cdp_port]
    call print_u64
    mov edi, STDERR_FD
    lea rsi, [rel str_cdp_tail]
    call print_cstr
.after_cdp_init:

    ; Determine initial URL (default = assemblium://about!)
    mov rdi, [rel g_opt_url]
    test rdi, rdi
    jnz .have_url
    cmp dword [rel g_opt_headless], 0
    je .use_default_url
    cmp dword [rel g_opt_cdp_port], 0
    jne .run_headless_cdp
.use_default_url:
    lea rdi, [rel str_about_url]
    mov [rel g_opt_url], rdi
.have_url:
    sub rsp, URL_MAX_LEN
    mov rsi, rsp
    call normalize_input_url
    lea rdi, [rel g_state]
    mov rsi, rsp
    mov rdx, rax
    call browser_navigate
    add rsp, URL_MAX_LEN
    test rax, rax
    jns .nav_ok
    cmp dword [rel g_opt_headless], 0
    je .nav_ok
    cmp dword [rel g_opt_cdp_port], 0
    jne .nav_ok
    mov edi, STDERR_FD
    lea rsi, [rel str_err_fetch]
    call print_cstr
    mov edi, 1
    call sys_exit

.nav_ok:
    call sys_get_rss_kb
    mov [rel g_state + BS_RSS_KB], rax

    cmp dword [rel g_opt_headless], 0
    je .run_gui

    cmp dword [rel g_opt_markdown], 0
    je .chk_out_text
    cmp dword [rel g_state + BS_MAIN_ONLY], 0
    jne .do_md_main_only
    lea rdi, [rel g_state + BS_DOC]
    mov esi, STDOUT_FD
    call cli_render_markdown
    jmp .chk_out_text
.do_md_main_only:
    mov rdi, 1048576
    call mem_alloc_pages
    test rax, rax
    jz .chk_out_text
    push rax
    lea rdi, [rel g_state + BS_DOC]
    mov rsi, rax
    mov rdx, 1048576
    mov ecx, 1
    call cli_render_markdown_ex
    mov rdx, rax
    pop rsi
    push rsi
    mov edi, STDOUT_FD
    call sys_write_all
    pop rdi
    mov rsi, 1048576
    call mem_free_pages
.chk_out_text:
    cmp dword [rel g_opt_text], 0
    je .chk_out_links
    lea rdi, [rel g_state + BS_DOC]
    mov esi, STDOUT_FD
    call cli_render_text
.chk_out_links:
    cmp dword [rel g_opt_links], 0
    je .chk_out_select
    lea rdi, [rel g_state + BS_DOC]
    mov esi, STDOUT_FD
    call cli_render_links
.chk_out_select:
    cmp qword [rel g_state + BS_SELECT_PTR], 0
    je .chk_out_a11y
    mov rdi, 1048576
    call mem_alloc_pages
    test rax, rax
    jz .chk_out_a11y
    push rax
    lea rdi, [rel g_state + BS_DOC]
    mov rsi, [rel g_state + BS_SELECT_PTR]
    mov rdx, rax
    mov rcx, 1048576
    call cli_render_select
    mov rdx, rax
    pop rsi
    push rsi
    mov edi, STDOUT_FD
    call sys_write_all
    pop rdi
    mov rsi, 1048576
    call mem_free_pages
.chk_out_a11y:
    cmp dword [rel g_opt_a11y], 0
    je .chk_out_json
    lea rdi, [rel g_state + BS_DOC]
    lea rsi, [rel g_state + BS_LAYOUT]
    call a11y_build
    mov rdi, 524288
    call mem_alloc_pages
    test rax, rax
    jz .chk_out_json
    push rax
    mov rdi, rax
    mov esi, 524288
    call a11y_format_text
    mov edx, eax
    pop rsi
    push rsi
    mov edi, STDOUT_FD
    call sys_write_all
    pop rdi
    mov rsi, 524288
    call mem_free_pages
.chk_out_json:
    cmp dword [rel g_opt_json], 0
    je .chk_out_stats
    mov rdi, 1048576
    call mem_alloc_pages
    test rax, rax
    jz .chk_out_stats
    push rax
    lea rdi, [rel g_state]
    mov rsi, rax
    mov rdx, 1048576
    call cli_render_json
    mov rdx, rax
    pop rsi
    push rsi
    mov edi, STDOUT_FD
    call sys_write_all
    pop rdi
    mov rsi, 1048576
    call mem_free_pages
.chk_out_stats:
    cmp dword [rel g_opt_stats], 0
    je .chk_out_shot
    call print_stats_stdout
.chk_out_shot:
    mov rdi, [rel g_opt_shot]
    test rdi, rdi
    jz .chk_out_pdf
    call save_screenshot_png
    test rax, rax
    jns .chk_out_pdf
    mov edi, STDERR_FD
    lea rsi, [rel str_err_png]
    call print_cstr
    mov edi, 1
    call sys_exit

.chk_out_pdf:
    mov rsi, [rel g_opt_pdf]
    test rsi, rsi
    jz .chk_out_audio
    lea rdi, [rel g_state]
    call pdf_export_file
    test rax, rax
    jns .chk_out_audio
    mov edi, STDERR_FD
    lea rsi, [rel str_err_pdf]
    call print_cstr
    mov edi, 1
    call sys_exit

.chk_out_audio:
    mov rdi, [rel g_opt_audio]
    test rdi, rdi
    jz .chk_headless_cdp
    mov esi, 500
    mov edx, 44100
    call audio_write_wav
    test rax, rax
    jns .chk_headless_cdp
    mov edi, STDERR_FD
    lea rsi, [rel str_err_wav]
    call print_cstr
    mov edi, 1
    call sys_exit

.chk_headless_cdp:
    cmp dword [rel g_opt_cdp_port], 0
    jne .run_headless_cdp
    xor edi, edi
    call sys_exit

.run_headless_cdp:
    lea rdi, [rel g_state + BS_CDP]
    lea rsi, [rel g_state]
    mov edx, 100
    call cdp_serve_once
    jmp .run_headless_cdp

; ============================================================================
; Interactive Raw X11 / Raw Wayland GUI Mode
; ============================================================================
.run_gui:
    lea rdi, [rel g_state + BS_X11]
    mov esi, [rel g_opt_width]
    mov edx, [rel g_opt_height]
    mov rcx, [rel g_envp]
    call disp_connect
    test rax, rax
    js .x11_err

    mov edi, [rel g_state + BS_DISPLAY_BACKEND]
    call clipboard_init
    lea rdi, [rel g_state]
    call gui_refresh_url_snap
    call gui_update_title
    lea rdi, [rel g_state]
    call tab_sync_active_meta
    mov dword [rel g_state + BS_NEEDS_REPAINT], 1

.gui_loop:
    ; Tick animated GIFs and VP8 WebM <video> elements if present
    cmp dword [rel g_state + BS_DOC + DOC_IMAGE_COUNT], 0
    je .gui_chk_raf
    call sys_now_us
    xor edx, edx
    mov rcx, 1000
    div rcx
    push rax
    mov rsi, rax
    lea rdi, [rel g_state + BS_DOC]
    call gif_tick_animations
    test eax, eax
    jz .tick_webm
    mov dword [rel g_state + BS_NEEDS_REPAINT], 1
.tick_webm:
    pop rsi
    lea rdi, [rel g_state + BS_DOC]
    call webm_tick_videos
    test eax, eax
    jz .tick_mp4
    mov dword [rel g_state + BS_NEEDS_REPAINT], 1
.tick_mp4:
    lea rdi, [rel g_state + BS_DOC]
    call mp4_tick_videos
    test eax, eax
    jz .gui_chk_raf
    mov dword [rel g_state + BS_NEEDS_REPAINT], 1

.gui_chk_raf:
    ; Tick JS requestAnimationFrame / setTimeout timers
    lea rdi, [rel g_state + BS_DOC]
    call js_has_raf
    test rax, rax
    jz .gui_chk_paint
    call sys_now_us
    xor edx, edx
    mov rcx, 1000
    div rcx                     ; now_ms
    mov rsi, rax
    lea rdi, [rel g_state + BS_DOC]
    call js_tick_timers
    test rax, rax
    jz .gui_chk_paint
    lea rdi, [rel g_state + BS_DOC]
    call js_vm_get_jit_used
    mov [rel g_state + BS_JIT_USED], eax
    cmp dword [rel g_state + BS_DOC + DOC_DIRTY], 0
    je .raf_paint_only
    lea rdi, [rel g_state + BS_DOC]
    call css_apply_document
    mov dword [rel g_state + BS_DOC + DOC_DIRTY], 0
    lea rdi, [rel g_state]
    call layout_build
.raf_paint_only:
    mov dword [rel g_state + BS_NEEDS_REPAINT], 1

.gui_chk_paint:
    cmp dword [rel g_state + BS_NEEDS_REPAINT], 0
    je .gui_poll
    call sys_get_rss_kb
    mov [rel g_state + BS_RSS_KB], rax
    lea rdi, [rel g_state + BS_DOC]
    call js_vm_get_jit_used
    mov [rel g_state + BS_JIT_USED], eax
    lea rdi, [rel g_state]
    call tab_sync_active_meta
    lea rdi, [rel g_state]
    mov esi, 1
    call layout_paint
    lea rdi, [rel g_state + BS_X11]
    lea rsi, [rel g_state + BS_FB]
    call disp_present
    mov dword [rel g_state + BS_NEEDS_REPAINT], 0

.gui_poll:
    ; Use 14ms poll timeout (~60 FPS) when rAF/timer is active, else 50ms
    lea rdi, [rel g_state + BS_DOC]
    call js_has_raf
    mov edx, 50
    test rax, rax
    jz .poll_fd
    mov edx, 14
.poll_fd:
    mov esi, [rel g_state + BS_CDP + CDP_CLIENT_FD]
    cmp esi, 0
    jge .have_extra_fd
    mov esi, [rel g_state + BS_CDP + CDP_LISTEN_FD]
.have_extra_fd:
    sub rsp, EV_SIZE
    lea rdi, [rel g_state + BS_X11]
    mov rcx, rsp
    call disp_poll_event
    cmp rax, 0
    jl .gui_quit_pop
    je .gui_timeout_pop
    cmp rax, 2
    je .gui_cdp_pop

    mov rdi, rsp
    call gui_handle_event
    add rsp, EV_SIZE
    test rax, rax
    jnz .gui_quit
    jmp .gui_loop

.gui_cdp_pop:
    add rsp, EV_SIZE
    lea rdi, [rel g_state + BS_CDP]
    lea rsi, [rel g_state]
    xor edx, edx
    call cdp_serve_once
    jmp .gui_loop

.gui_timeout_pop:
    add rsp, EV_SIZE
    cmp dword [rel g_state + BS_CDP + CDP_LISTEN_FD], 0
    jl .gui_loop
    lea rdi, [rel g_state + BS_CDP]
    lea rsi, [rel g_state]
    xor edx, edx
    call cdp_serve_once
    jmp .gui_loop

.gui_quit_pop:
    add rsp, EV_SIZE
.gui_quit:
    cmp dword [rel g_state + BS_ISOLATION_ACTIVE], 0
    je .no_iso_down
    call iso_shutdown_all
.no_iso_down:
    lea rdi, [rel g_state + BS_X11]
    call disp_close
    cmp dword [rel g_state + BS_CDP + CDP_LISTEN_FD], 0
    jl .clean_exit
    lea rdi, [rel g_state + BS_CDP]
    call cdp_close
.clean_exit:
    xor edi, edi
    call sys_exit

.cdp_err:
    mov edi, STDERR_FD
    lea rsi, [rel str_err_cdp]
    call print_cstr
    mov edi, 1
    call sys_exit

.x11_err:
    mov edi, STDERR_FD
    lea rsi, [rel str_err_x11]
    call print_cstr
    mov edi, 1
    call sys_exit

.sbx_err:
    mov edi, STDERR_FD
    lea rsi, [rel str_err_sbx]
    call print_cstr
    mov edi, 1
    call sys_exit

.fatal_exit:
    mov edi, 1
    call sys_exit

; ============================================================================
; Display Backend Dispatch (Raw X11 vs Raw Wayland)
; ============================================================================
disp_connect:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14, rcx
    mov eax, [rel g_opt_disp_mode]
    cmp eax, 1
    je .use_x11
    cmp eax, 2
    je .use_wl
    ; Auto: try Wayland if available, else X11
    mov rdi, r14
    call wl_is_available
    test eax, eax
    jz .use_x11
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov rcx, r14
    call wl_connect
    test rax, rax
    jns .wl_ok
.use_x11:
    mov dword [rel g_state + BS_DISPLAY_BACKEND], 0
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov rcx, r14
    call x11_connect
    jmp .d_ret
.use_wl:
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov rcx, r14
    call wl_connect
    test rax, rax
    js .d_ret
.wl_ok:
    mov dword [rel g_state + BS_DISPLAY_BACKEND], 1
.d_ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

disp_set_title:
    cmp dword [rel g_state + BS_DISPLAY_BACKEND], 1
    je wl_set_title
    jmp x11_set_title

disp_present:
    cmp dword [rel g_state + BS_DISPLAY_BACKEND], 1
    je wl_present
    jmp x11_present

disp_poll_event:
    cmp dword [rel g_state + BS_DISPLAY_BACKEND], 1
    je wl_poll_event
    jmp x11_poll_event

disp_close:
    cmp dword [rel g_state + BS_DISPLAY_BACKEND], 1
    je wl_close
    jmp x11_close

; ============================================================================
; run_isolation_self_test() -> eax (0 pass, 1 fail)
; ============================================================================
run_isolation_self_test:
    call iso_init_browser
    xor edi, edi
    mov esi, 320
    mov edx, 240
    call iso_spawn_renderer
    test rax, rax
    js .iso_fail
    mov edi, 1
    mov esi, 320
    mov edx, 240
    call iso_spawn_renderer
    test rax, rax
    js .iso_fail
    ; Verify Landlock + seccomp sandbox blocks /etc/shadow inside Tab 0
    xor edi, edi
    call iso_renderer_test_sandbox
    test rax, rax
    js .iso_fail
    ; Inject ud2 crash into Tab 0 -> must isolate cleanly!
    xor edi, edi
    call iso_renderer_inject_crash
    test rax, rax
    js .iso_fail
    ; Verify Tab 1 is still alive!
    mov edi, 1
    call iso_renderer_ping
    test rax, rax
    js .iso_fail
    call iso_shutdown_all
    mov edi, STDOUT_FD
    lea rsi, [rel str_iso_ok]
    call print_cstr
    xor eax, eax
    ret
.iso_fail:
    call iso_shutdown_all
    mov edi, STDERR_FD
    lea rsi, [rel str_iso_fail]
    call print_cstr
    mov eax, 1
    ret

; ============================================================================
; detect_cpu_features() -> eax = bit0:AVX2, bit1:AES-NI+PCLMULQDQ
; ============================================================================
detect_cpu_avx2:
    push rbx
    xor r8d, r8d
    mov eax, 1
    cpuid
    bt ecx, 25                  ; AES-NI
    jnc .chk_leaf7
    bt ecx, 1                   ; PCLMULQDQ
    jnc .chk_leaf7
    or r8d, 2
.chk_leaf7:
    xor eax, eax
    cpuid
    cmp eax, 7
    jb .done_cpu
    mov eax, 7
    xor ecx, ecx
    cpuid
    bt ebx, 5                   ; AVX2
    jnc .done_cpu
    or r8d, 1
.done_cpu:
    mov eax, r8d
    pop rbx
    ret

; ============================================================================
; build_about_html(rdi=out_buf) -> rax = length
; Generates the live assemblium://about HTML page with ELF size & CPUID SIMD.
; ============================================================================
build_about_html:
    push rbx
    push r12
    push r13
    mov rbx, rdi                ; cursor
    mov r12, rdi                ; start

    ; Helper macro-like appends using str_len + mem_copy
    lea rdi, [rel about_html_p1]
    call str_len
    mov r13, rax
    mov rdi, rbx
    lea rsi, [rel about_html_p1]
    mov rdx, r13
    call mem_copy
    add rbx, r13

    ; ELF size in KB
    mov rdi, [rel g_state + BS_ELF_SIZE]
    shr rdi, 10
    mov rsi, rbx
    call u64_to_dec
    add rbx, rax

    lea rdi, [rel about_html_p2]
    call str_len
    mov r13, rax
    mov rdi, rbx
    lea rsi, [rel about_html_p2]
    mov rdx, r13
    call mem_copy
    add rbx, r13

    ; ELF size in bytes
    mov rdi, [rel g_state + BS_ELF_SIZE]
    mov rsi, rbx
    call u64_to_dec
    add rbx, rax

    lea rdi, [rel about_html_p3]
    call str_len
    mov r13, rax
    mov rdi, rbx
    lea rsi, [rel about_html_p3]
    mov rdx, r13
    call mem_copy
    add rbx, r13

    ; CPUID SIMD + AES-NI string
    call detect_cpu_avx2
    lea rsi, [rel about_html_simd_full]
    cmp eax, 3
    je .copy_simd
    lea rsi, [rel about_html_simd_avx2]
    test eax, 1
    jnz .copy_simd
    lea rsi, [rel about_html_simd_sse2]
.copy_simd:
    push rsi
    mov rdi, rsi
    call str_len
    mov r13, rax
    pop rsi
    mov rdi, rbx
    mov rdx, r13
    call mem_copy
    add rbx, r13

    lea rdi, [rel about_html_p3b]
    call str_len
    mov r13, rax
    mov rdi, rbx
    lea rsi, [rel about_html_p3b]
    mov rdx, r13
    call mem_copy
    add rbx, r13

    mov edi, [rel g_state + BS_THREAD_COUNT]
    mov rsi, rbx
    call u64_to_dec
    add rbx, rax

    lea rdi, [rel about_html_p3c]
    call str_len
    mov r13, rax
    mov rdi, rbx
    lea rsi, [rel about_html_p3c]
    mov rdx, r13
    call mem_copy
    add rbx, r13

    mov byte [rbx], 0
    mov rax, rbx
    sub rax, r12
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; run_cli_js_bench()
; ============================================================================
run_cli_js_bench:
    sub rsp, 48
    lea rdi, [rsp]
    lea rsi, [rsp + 8]
    lea rdx, [rsp + 16]
    lea rcx, [rsp + 24]
    call js_jit_bench

    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_hdr]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_int]
    call print_cstr
    mov edi, STDOUT_FD
    mov rsi, [rsp]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_us]
    call print_cstr
    mov edi, STDOUT_FD
    mov rsi, [rsp + 16]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_end]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_jit]
    call print_cstr
    mov edi, STDOUT_FD
    mov rsi, [rsp + 8]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_us]
    call print_cstr
    mov edi, STDOUT_FD
    mov rsi, [rsp + 24]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_end]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_spd]
    call print_cstr
    mov rax, [rsp]
    mov rcx, [rsp + 8]
    test rcx, rcx
    jnz .div_spd
    mov ecx, 1
.div_spd:
    xor edx, edx
    div rcx
    mov edi, STDOUT_FD
    mov rsi, rax
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_bench_x]
    call print_cstr
    mov rax, [rsp + 16]
    cmp rax, [rsp + 24]
    jne .neq
    lea rsi, [rel str_bench_eq]
    jmp .p_eq
.neq:
    lea rsi, [rel str_bench_neq]
.p_eq:
    mov edi, STDOUT_FD
    call print_cstr

    add rsp, 48
    ret

; ============================================================================
; netlog_record(rdi=state_ptr, rsi=url_ptr, rdx=url_len, rcx=resp_ptr)
; ============================================================================
netlog_record:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rcx
    mov r8, [rbx + BS_NETLOG_PTR]
    test r8, r8
    jz .done
    mov eax, [rbx + BS_NETLOG_COUNT]
    cmp eax, NETLOG_MAX
    jae .done
    inc dword [rbx + BS_NETLOG_COUNT]
    shl rax, 7
    lea r13, [r8 + rax]

    mov eax, [r12 + RESP_STATUS]
    mov [r13 + NLOG_STATUS], eax
    mov eax, [r12 + RESP_USED_H2]
    cmp dword [r12 + RESP_USED_H3], 0
    je .chk_file_proto
    mov eax, 3
    jmp .proto_set
.chk_file_proto:
    cmp dword [r12 + RESP_USED_TLS], 0
    jne .proto_set
    cmp rdx, 7
    jb .proto_set
    cmp dword [rsi], "file"
    jne .proto_set
    mov eax, 2
.proto_set:
    mov [r13 + NLOG_USED_H2], eax
    mov eax, [r12 + RESP_CERT_VERIFIED]
    cmp dword [r12 + RESP_USED_PQ], 0
    je .cert_flags_ok
    or eax, 2                   ; bit1 = PQ X25519MLKEM768
.cert_flags_ok:
    mov [r13 + NLOG_CERT_OK], eax
    mov eax, [r12 + RESP_DNS_US]
    mov [r13 + NLOG_DNS_US], eax
    mov eax, [r12 + RESP_TLS_US]
    mov [r13 + NLOG_TLS_US], eax
    mov rax, [r12 + RESP_ELAPSED_US]
    mov [r13 + NLOG_TOTAL_US], eax
    mov rax, [r12 + RESP_RAW_WIRE_LEN]
    test rax, rax
    jnz .w_ok
    mov rax, [r12 + RESP_BODY_LEN]
.w_ok:
    mov [r13 + NLOG_WIRE_BYTES], eax
    mov rax, [r12 + RESP_BODY_LEN]
    mov [r13 + NLOG_BODY_BYTES], eax

    cmp rdx, 91
    jbe .ul_ok
    mov rdx, 91
.ul_ok:
    mov [r13 + NLOG_URL_LEN], edx
    lea rdi, [r13 + NLOG_URL]
    push rdx
    call mem_copy
    pop rdx
    mov byte [r13 + NLOG_URL + rdx], 0

.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; normalize_input_url(rdi=cstr, rsi=out_buf) -> rax = len
; ============================================================================
normalize_input_url:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    call str_len
    mov r13, rax
    xor ecx, ecx
.scan:
    lea rdx, [rcx + 3]
    cmp rdx, r13
    ja .no_scheme
    cmp byte [rbx + rcx], ':'
    jne .scan_next
    cmp word [rbx + rcx + 1], "//"
    je .copy_verbatim
.scan_next:
    inc rcx
    jmp .scan

.copy_verbatim:
    cmp r13, URL_MAX_LEN - 1
    jb .cv_ok
    mov r13, URL_MAX_LEN - 1
.cv_ok:
    mov rdi, r12
    mov rsi, rbx
    mov rdx, r13
    call mem_copy
    mov byte [r12 + r13], 0
    mov rax, r13
    jmp .done

.no_scheme:
    sub rsp, STAT_SIZE + 8
    mov rdi, rbx
    mov rsi, rsp
    call sys_stat
    add rsp, STAT_SIZE + 8
    test rax, rax
    jns .prepend_file
    mov rdi, r12
    lea rsi, [rel str_https_pre]
    mov edx, 8
    call mem_copy
    mov rcx, r13
    cmp rcx, URL_MAX_LEN - 9
    jb .h_ok
    mov rcx, URL_MAX_LEN - 9
.h_ok:
    lea rdi, [r12 + 8]
    mov rsi, rbx
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    add rcx, 8
    mov byte [r12 + rcx], 0
    mov rax, rcx
    jmp .done

.prepend_file:
    mov rdi, r12
    lea rsi, [rel str_file_pre]
    mov edx, 7
    call mem_copy
    mov rcx, r13
    cmp rcx, URL_MAX_LEN - 8
    jb .f_ok
    mov rcx, URL_MAX_LEN - 8
.f_ok:
    lea rdi, [r12 + 7]
    mov rsi, rbx
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    add rcx, 7
    mov byte [r12 + rcx], 0
    mov rax, rcx
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; browser_navigate(rdi=state_ptr, rsi=url_ptr, rdx=url_len) -> rax
; ============================================================================
browser_navigate:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword [rsp], 1
    mov ecx, HTTP_GET
    xor r8d, r8d
    xor r9d, r9d
    call browser_navigate_ex
    add rsp, 16
    pop rbp
    ret

browser_navigate_ex:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rax, [rsp + 48]         ; push_history
    sub rsp, RESP_SIZE + 32
    mov [rsp + RESP_SIZE], rax
    mov [rsp + RESP_SIZE + 8], rcx  ; method (HTTP_GET / HTTP_POST)
    mov [rsp + RESP_SIZE + 16], r8  ; post_body
    mov [rsp + RESP_SIZE + 24], r9  ; post_len
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov r14, r13
    cmp r14, URL_MAX_LEN - 1
    jb .u_ok
    mov r14, URL_MAX_LEN - 1
.u_ok:
    lea rdi, [rbx + BS_URL_BUF]
    mov rsi, r12
    mov rdx, r14
    call mem_copy
    mov byte [rbx + BS_URL_BUF + r14], 0
    mov [rbx + BS_URL_LEN], r14d
    mov dword [rbx + BS_NETLOG_COUNT], 0

    ; Built-in assemblium://about handler!
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_about_url]
    mov ecx, 18
    call str_eq_ci
    test eax, eax
    jnz .serve_about

    ; Fetch via HTTP/1.1, HTTP/2, HTTP/3, or file://
    mov rdi, r12
    mov rsi, r13
    mov edx, [rsp + RESP_SIZE + 8]
    mov rcx, [rsp + RESP_SIZE + 16]
    mov r8,  [rsp + RESP_SIZE + 24]
    mov r9, rsp
    call http_fetch
    test rax, rax
    jns .fetch_ok

    ; Offline ServiceWorker CacheStorage fallback on GET failure!
    cmp dword [rsp + RESP_SIZE + 8], HTTP_GET
    jne .after_sw_fallback
    mov rdi, r12
    mov esi, r13d
    mov rdx, rsp
    call sw_intercept_fetch
    test eax, eax
    jnz .fetch_ok
.after_sw_fallback:

    cmp dword [rbx + BS_HEADLESS], 0
    jne .fetch_fail
    call canvas_reset_all
    lea rdi, [rbx + BS_DOC]
    call dom_reset
    lea rdi, [rbx + BS_DOC]
    call js_vm_free
    lea rdi, [rbx + BS_DOC]
    call js_vm_init
    sub rsp, 1536
    lea rdi, [rel str_err_html_1]
    call str_len
    mov r15, rax
    mov rdi, rsp
    lea rsi, [rel str_err_html_1]
    mov rdx, r15
    call mem_copy
    mov rcx, r14
    cmp rcx, 512
    jb .ec_ok
    mov rcx, 512
.ec_ok:
    lea rdi, [rsp + r15]
    lea rsi, [rbx + BS_URL_BUF]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    add r15, rcx
    lea rdi, [rel str_err_html_2]
    call str_len
    mov rdx, rax
    lea rdi, [rsp + r15]
    lea rsi, [rel str_err_html_2]
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    lea rdi, [rbx + BS_DOC]
    mov rsi, rsp
    mov rdx, r15
    call html_parse
    add rsp, 1536
    lea rdi, [rbx + BS_DOC]
    call css_apply_document
    call sys_now_us
    push rax
    mov rdi, rbx
    call layout_build
    call sys_now_us
    pop rcx
    sub rax, rcx
    mov [rbx + BS_PERF_LAYOUT_US], eax
    mov dword [rbx + BS_SCROLL_Y], 0
    mov dword [rbx + BS_NEEDS_REPAINT], 1
.fetch_fail:
    mov rax, -1
    jmp .ret

.serve_about:
    mov dword [rbx + BS_HTTP_STATUS], 200
    mov dword [rbx + BS_USED_TLS], 0
    mov dword [rbx + BS_USED_H2], 0
    mov dword [rbx + BS_USED_H3], 0
    mov dword [rbx + BS_USED_PQ], 0
    mov dword [rbx + BS_CERT_VERIFIED], 0
    mov dword [rbx + BS_USED_BR], 0
    mov dword [rbx + BS_FROM_CACHE], 0
    mov qword [rbx + BS_LOAD_US], 10
    cmp qword [rsp + RESP_SIZE], 0
    je .about_no_hist
    mov rdi, rbx
    call history_push
.about_no_hist:
    call canvas_reset_all
    call gif_reset_animations
    call webm_reset_videos
    call mp4_reset_videos
    call mse_reset_all
    call webgl_reset
    call webgpu_reset
    call pdf_view_close
    mov dword [rbx + BS_PDF_MODE], 0
    mov dword [rbx + BS_PICKER_NODE], -1
    mov dword [rbx + BS_SELECTED_NODE], -1
    call ext_reset_page_stats
    mov dword [rbx + BS_EXT_BLOCKED], 0
    call audio_reset
    call js_jit_reset_wasm
    lea rdi, [rbx + BS_DOC]
    call dom_reset
    lea rdi, [rbx + BS_DOC]
    call js_vm_free
    lea rdi, [rbx + BS_DOC]
    call js_vm_init
    ; Set base URL to file:// so relative demo links resolve cleanly
    lea rdi, [rel str_file_pre]
    mov esi, 7
    lea rdx, [rbx + BS_CUR_URL]
    call url_parse
    lea rax, [rbx + BS_CUR_URL]
    mov [rbx + BS_DOC + DOC_BASE_URL_PTR], rax

    sub rsp, 8192
    mov rdi, rsp
    call build_about_html
    mov rdx, rax
    lea rdi, [rbx + BS_DOC]
    mov rsi, rsp
    call html_parse
    add rsp, 8192

    lea rdi, [rbx + BS_DOC]
    call css_apply_document
    mov dword [rbx + BS_DOC + DOC_DIRTY], 0
    mov dword [rbx + BS_SCROLL_Y], 0
    mov dword [rbx + BS_FOCUSED_NODE], -1
    mov dword [rbx + BS_HOVER_NODE], -1
    mov dword [rbx + BS_HOVER_URL_LEN], 0
    mov dword [rbx + BS_URL_FOCUSED], 0
    call sys_now_us
    push rax
    mov rdi, rbx
    call layout_build
    call sys_now_us
    pop rcx
    sub rax, rcx
    mov [rbx + BS_PERF_LAYOUT_US], eax
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    call sys_get_rss_kb
    mov [rbx + BS_RSS_KB], rax
    cmp dword [rbx + BS_X11 + X11_FD], 0
    jle .done_ok
    call gui_update_title
    jmp .done_ok

.fetch_ok:
    mov eax, [rsp + RESP_STATUS]
    mov [rbx + BS_HTTP_STATUS], eax
    mov eax, [rsp + RESP_USED_TLS]
    mov [rbx + BS_USED_TLS], eax
    mov eax, [rsp + RESP_USED_H2]
    mov [rbx + BS_USED_H2], eax
    mov eax, [rsp + RESP_USED_H3]
    mov [rbx + BS_USED_H3], eax
    mov eax, [rsp + RESP_USED_PQ]
    mov [rbx + BS_USED_PQ], eax
    mov eax, [rsp + RESP_CERT_VERIFIED]
    mov [rbx + BS_CERT_VERIFIED], eax
    mov eax, [rsp + RESP_USED_BR]
    mov [rbx + BS_USED_BR], eax
    mov eax, [rsp + RESP_FROM_CACHE]
    mov [rbx + BS_FROM_CACHE], eax
    mov rax, [rsp + RESP_ELAPSED_US]
    mov [rbx + BS_LOAD_US], rax

    mov r14d, [rsp + RESP_FINAL_URL_LEN]
    test r14d, r14d
    jz .parse_orig_url
    lea rdi, [rbx + BS_URL_BUF]
    lea rsi, [rsp + RESP_FINAL_URL]
    mov edx, r14d
    call mem_copy
    mov byte [rbx + BS_URL_BUF + r14], 0
    mov [rbx + BS_URL_LEN], r14d
.parse_orig_url:
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_LEN]
    lea rdx, [rbx + BS_CUR_URL]
    call url_parse

    mov rdi, rbx
    lea rsi, [rbx + BS_URL_BUF]
    mov edx, [rbx + BS_URL_LEN]
    mov rcx, rsp
    call netlog_record

    cmp qword [rsp + RESP_SIZE], 0
    je .skip_hist
    mov rdi, rbx
    call history_push
.skip_hist:
    ; Record network stage timings for F12 Perf Flamegraph
    mov eax, [rsp + RESP_DNS_US]
    mov [rbx + BS_PERF_DNS_US], eax
    mov eax, [rsp + RESP_TLS_US]
    mov [rbx + BS_PERF_TLS_US], eax
    mov eax, [rsp + RESP_ELAPSED_US]
    sub eax, [rsp + RESP_DNS_US]
    sub eax, [rsp + RESP_TLS_US]
    test eax, eax
    jns .perf_http_ok
    xor eax, eax
.perf_http_ok:
    mov [rbx + BS_PERF_HTTP_US], eax
    mov dword [rbx + BS_PERF_DECOMP_US], 0
    mov dword [rbx + BS_PERF_HTML_US], 0
    mov dword [rbx + BS_PERF_CSS_US], 0
    mov dword [rbx + BS_PERF_LAYOUT_US], 0
    mov dword [rbx + BS_PERF_JS_US], 0
    mov dword [rbx + BS_PERF_JIT_US], 0

    call canvas_reset_all
    call gif_reset_animations
    call webm_reset_videos
    call mp4_reset_videos
    call mse_reset_all
    call webgl_reset
    call webgpu_reset
    call pdf_view_close
    mov dword [rbx + BS_PDF_MODE], 0
    mov dword [rbx + BS_PICKER_NODE], -1
    mov dword [rbx + BS_SELECTED_NODE], -1
    call ext_reset_page_stats
    call audio_reset
    call js_jit_reset_wasm
    lea rdi, [rbx + BS_DOC]
    call dom_reset
    lea rdi, [rbx + BS_DOC]
    call js_vm_free
    lea rdi, [rbx + BS_DOC]
    call js_vm_init

    ; Native Built-In PDF 1.4-1.7 Viewer check (%PDF- header)
    mov rdi, [rsp + RESP_BODY_PTR]
    mov rsi, [rsp + RESP_BODY_LEN]
    call pdf_view_is_pdf
    test eax, eax
    jz .not_pdf_doc
    mov rdi, [rsp + RESP_BODY_PTR]
    mov rsi, [rsp + RESP_BODY_LEN]
    lea rdx, [rbx + BS_URL_BUF]
    mov ecx, [rbx + BS_URL_LEN]
    call pdf_view_load
    test eax, eax
    jnz .not_pdf_doc
    mov dword [rbx + BS_PDF_MODE], 1
    mov dword [rbx + BS_SCROLL_Y], 0
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    mov rdi, rsp
    call http_response_free
    call sys_get_rss_kb
    mov [rbx + BS_RSS_KB], rax
    jmp .done_ok
.not_pdf_doc:

    lea rax, [rbx + BS_CUR_URL]
    mov [rbx + BS_DOC + DOC_BASE_URL_PTR], rax

    call sys_now_us
    push rax
    lea rdi, [rbx + BS_DOC]
    mov rsi, [rsp + 8 + RESP_BODY_PTR]
    mov rdx, [rsp + 8 + RESP_BODY_LEN]
    call html_parse
    call sys_now_us
    pop rcx
    sub rax, rcx
    mov [rbx + BS_PERF_HTML_US], eax

    mov rdi, rsp
    call http_response_free

    call sys_now_us
    push rax
    lea rdi, [rbx + BS_DOC]
    call js_run_scripts
    ; Inject matching Manifest V3 extension content_scripts JS
    call ext_get_loaded_count
    test eax, eax
    jz .mv3_js_done
    sub rsp, 32
    xor r14d, r14d
.mv3_js_loop:
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_LEN]
    mov edx, r14d
    lea rcx, [rsp + 0]
    lea r8, [rsp + 8]
    call ext_match_content_js
    test eax, eax
    jz .mv3_js_pop
    lea rdi, [rbx + BS_DOC]
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    lea rcx, [rsp + 16]
    mov r8d, 16
    xor r9d, r9d
    call js_eval
    inc r14d
    jmp .mv3_js_loop
.mv3_js_pop:
    add rsp, 32
.mv3_js_done:
    call sys_now_us
    pop rcx
    sub rax, rcx
    mov [rbx + BS_PERF_JS_US], eax

    lea rdi, [rbx + BS_DOC]
    call js_vm_get_jit_used
    mov [rbx + BS_JIT_USED], eax

    ; Optional --wait-for <css> (up to 3000ms) followed by optional --wait-network-idle <ms>
    cmp qword [rbx + BS_WAIT_SEL_PTR], 0
    jne .do_wait_loop
    cmp dword [rbx + BS_WAIT_IDLE_MS], 0
    je .after_wait_loop
.do_wait_loop:
    sub rsp, 32                 ; [rsp..15]=timespec(15ms), [rsp+16]=start_us, [rsp+24]=max_wait_us
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 15000000 ; 15 ms sleep step

    ; Phase A: wait for --wait-for selector (up to 3000 ms or --timeout)
    cmp qword [rbx + BS_WAIT_SEL_PTR], 0
    je .wl_idle_phase
    call sys_now_us
    mov [rsp + 16], rax
    mov eax, [rbx + BS_TIMEOUT_MS]
    test eax, eax
    jnz .wl_have_to
    mov eax, 3000
.wl_have_to:
    imul rax, 1000
    mov [rsp + 24], rax
.wl_sel_iter:
    mov rdi, [rbx + BS_WAIT_SEL_PTR]
    call str_len
    mov rdx, rax
    lea rdi, [rbx + BS_DOC]
    mov rsi, [rbx + BS_WAIT_SEL_PTR]
    call dom_query_selector
    test eax, eax
    jns .wl_idle_phase
    call sys_now_us
    mov rcx, rax
    sub rcx, [rsp + 16]
    cmp rcx, [rsp + 24]
    jae .wl_idle_phase
    xor edx, edx
    mov rcx, 1000
    div rcx
    mov rsi, rax
    lea rdi, [rbx + BS_DOC]
    call js_tick_timers
    mov rdi, rsp
    xor esi, esi
    call sys_nanosleep
    jmp .wl_sel_iter

    ; Phase B: wait --wait-network-idle <ms> while ticking timers
.wl_idle_phase:
    mov eax, [rbx + BS_WAIT_IDLE_MS]
    test eax, eax
    jz .wl_done
    imul rax, 1000
    mov [rsp + 24], rax
    call sys_now_us
    mov [rsp + 16], rax
.wl_idle_iter:
    call sys_now_us
    mov rcx, rax
    sub rcx, [rsp + 16]
    cmp rcx, [rsp + 24]
    jae .wl_done
    xor edx, edx
    mov rcx, 1000
    div rcx
    mov rsi, rax
    lea rdi, [rbx + BS_DOC]
    call js_tick_timers
    mov rdi, rsp
    xor esi, esi
    call sys_nanosleep
    jmp .wl_idle_iter
.wl_done:
    add rsp, 32
.after_wait_loop:

    cmp dword [rbx + BS_HEADLESS], 0
    je .do_subres
    cmp qword [rel g_opt_shot], 0
    jne .do_subres
    cmp qword [rel g_opt_pdf], 0
    jne .do_subres
    cmp dword [rel g_opt_cdp_port], 0
    jne .do_subres
    cmp dword [rel g_opt_mcp], 0
    jne .do_subres
    cmp dword [rel g_opt_serve], 0
    jne .do_subres
    cmp dword [rel g_opt_a11y], 0
    jne .do_subres
    cmp dword [rel g_opt_json], 0
    jne .do_subres
    cmp dword [rel g_opt_links], 0
    je .headless_css
    cmp dword [rel g_opt_markdown], 0
    jne .headless_css
    cmp dword [rel g_opt_text], 0
    jne .headless_css
    jmp .headless_fast_done
.headless_css:
    lea rdi, [rbx + BS_DOC]
    call css_apply_document
    mov dword [rbx + BS_DOC + DOC_DIRTY], 0
.headless_fast_done:
    call sys_get_rss_kb
    mov [rbx + BS_RSS_KB], rax
    jmp .done_ok

.do_subres:
    mov rdi, rbx
    call browser_load_subresources

    ; Inject matching Manifest V3 extension content_scripts CSS before cascade
    call ext_get_loaded_count
    test eax, eax
    jz .mv3_css_done
    sub rsp, 16
    xor r14d, r14d
.mv3_css_loop:
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_LEN]
    mov edx, r14d
    lea rcx, [rsp + 0]
    lea r8, [rsp + 8]
    call ext_match_content_css
    test eax, eax
    jz .mv3_css_pop
    lea rdi, [rbx + BS_DOC]
    mov rsi, [rsp + 0]
    mov rdx, [rsp + 8]
    call css_parse_external_sheet
    inc r14d
    jmp .mv3_css_loop
.mv3_css_pop:
    add rsp, 16
.mv3_css_done:
    call ext_get_blocked_count
    mov [rbx + BS_EXT_BLOCKED], eax

    call sys_now_us
    push rax
    lea rdi, [rbx + BS_DOC]
    call css_apply_document
    mov dword [rbx + BS_DOC + DOC_DIRTY], 0
    call sys_now_us
    pop rcx
    sub rax, rcx
    mov [rbx + BS_PERF_CSS_US], eax

    ; Fetch any @import url(...) stylesheets collected by css.asm (up to 8)
    sub rsp, URL_MAX_LEN + RESP_SIZE + 544
    mov dword [rsp + URL_MAX_LEN + RESP_SIZE + 512], 0  ; idx
    mov dword [rsp + URL_MAX_LEN + RESP_SIZE + 516], 0  ; any_loaded
.imp_loop:
    mov edi, [rsp + URL_MAX_LEN + RESP_SIZE + 512]
    cmp edi, 8
    jae .imp_done
    lea rsi, [rsp + URL_MAX_LEN + RESP_SIZE]            ; 512-byte out_buf
    mov edx, 512
    call css_get_import_url
    test eax, eax
    jz .imp_done
    lea rdi, [rsp + URL_MAX_LEN + RESP_SIZE]
    call str_len
    test rax, rax
    jz .imp_next
    lea rdi, [rbx + BS_CUR_URL]
    lea rsi, [rsp + URL_MAX_LEN + RESP_SIZE]
    mov rdx, rax
    mov rcx, rsp
    mov r8d, URL_MAX_LEN
    call url_resolve
    test rax, rax
    jle .imp_next
    mov rdi, rsp
    mov rsi, rax
    mov edx, HTTP_GET
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + URL_MAX_LEN]
    call http_fetch
    test rax, rax
    js .imp_next
    cmp dword [rsp + URL_MAX_LEN + RESP_STATUS], 200
    jne .imp_free
    cmp qword [rsp + URL_MAX_LEN + RESP_BODY_PTR], 0
    je .imp_free
    lea rdi, [rbx + BS_DOC]
    mov rsi, [rsp + URL_MAX_LEN + RESP_BODY_PTR]
    mov rdx, [rsp + URL_MAX_LEN + RESP_BODY_LEN]
    call css_parse_external_sheet
    mov dword [rsp + URL_MAX_LEN + RESP_SIZE + 516], 1
.imp_free:
    lea rdi, [rsp + URL_MAX_LEN]
    call http_response_free
.imp_next:
    inc dword [rsp + URL_MAX_LEN + RESP_SIZE + 512]
    jmp .imp_loop
.imp_done:
    cmp dword [rsp + URL_MAX_LEN + RESP_SIZE + 516], 0
    je .imp_after_reapply
    lea rdi, [rbx + BS_DOC]
    call css_apply_document
    mov dword [rbx + BS_DOC + DOC_DIRTY], 0
.imp_after_reapply:
    add rsp, URL_MAX_LEN + RESP_SIZE + 544

    ; Fetch external CSS mask-image: url(...) SVGs/PNGs AFTER CSS cascade!
    mov rdi, rbx
    call browser_load_css_masks

    ; Render visible inline <svg> nodes AFTER CSS cascade so currentColor & CSS sizing apply!
    mov rdi, rbx
    call browser_render_inline_svgs

    ; Load @font-face WOFF/TTF web font if declared in CSS (unless --block-fonts)
    test dword [rbx + BS_BLOCK_FLAGS], BS_BLOCK_FONT
    jnz .skip_webfont_outer
    sub rsp, URL_MAX_LEN + RESP_SIZE + 544
    lea rdi, [rsp + URL_MAX_LEN + RESP_SIZE]
    mov esi, 512
    call css_get_fontface_url
    test eax, eax
    jz .no_webfont
    mov edx, eax
    lea rdi, [rbx + BS_CUR_URL]
    lea rsi, [rsp + URL_MAX_LEN + RESP_SIZE]
    mov rcx, rsp
    mov r8d, URL_MAX_LEN
    call url_resolve
    test rax, rax
    jle .no_webfont
    mov rdi, rsp
    mov rsi, rax
    mov edx, HTTP_GET
    xor ecx, ecx
    xor r8d, r8d
    lea r9, [rsp + URL_MAX_LEN]
    call http_fetch
    test rax, rax
    js .no_webfont
    cmp dword [rsp + URL_MAX_LEN + RESP_STATUS], 200
    jne .wf_free
    mov rdi, [rsp + URL_MAX_LEN + RESP_BODY_PTR]
    mov rsi, [rsp + URL_MAX_LEN + RESP_BODY_LEN]
    cmp rsi, 4
    jb .wf_try_woff1
    cmp dword [rdi], 0x32464F77 ; 'wOF2'
    jne .wf_try_woff1
    call woff2_load
    jmp .wf_chk_res
.wf_try_woff1:
    call woff_load
.wf_chk_res:
    test rax, rax
    jz .wf_free
    mov dword [rbx + BS_TTF_ACTIVE], 1
.wf_free:
    lea rdi, [rsp + URL_MAX_LEN]
    call http_response_free
.no_webfont:
    add rsp, URL_MAX_LEN + RESP_SIZE + 544
.skip_webfont_outer:

    mov dword [rbx + BS_SCROLL_Y], 0
    mov dword [rbx + BS_FOCUSED_NODE], -1
    mov dword [rbx + BS_HOVER_NODE], -1
    mov dword [rbx + BS_HOVER_URL_LEN], 0
    mov dword [rbx + BS_URL_FOCUSED], 0

    call sys_now_us
    push rax
    mov rdi, rbx
    call layout_build
    call sys_now_us
    pop rcx
    sub rax, rcx
    mov [rbx + BS_PERF_LAYOUT_US], eax
    mov dword [rbx + BS_NEEDS_REPAINT], 1

    call sys_get_rss_kb
    mov [rbx + BS_RSS_KB], rax

    cmp dword [rbx + BS_X11 + X11_FD], 0
    jle .done_ok
    call gui_update_title

.done_ok:
    mov rdi, rbx
    call gui_on_navigate
    xor eax, eax
.ret:
    add rsp, RESP_SIZE + 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; browser_load_subresources(rdi=state_ptr)
; ============================================================================
browser_load_subresources:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, URL_SIZE + 64
    mov rbx, rdi
    lea r12, [rbx + BS_DOC]
    mov dword [rsp + URL_SIZE + 16], 0
    mov dword [rsp + URL_SIZE + 20], 0
    mov dword [rsp + URL_SIZE + 24], 0
    mov dword [rsp + URL_SIZE + 28], 0

    xor r13d, r13d
.scan_loop:
    cmp r13d, [r12 + DOC_NODE_COUNT]
    jae .fetch_phase
    mov eax, [rsp + URL_SIZE + 24]
    cmp eax, SUBRES_MAX
    jae .fetch_phase

    mov r14, r13
    shl r14, 7
    add r14, [r12 + DOC_NODES_PTR]
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .scan_next
    mov ecx, [r14 + NODE_TAG_ID]

    cmp ecx, TAG_LINK
    je .chk_blk_css
    cmp ecx, TAG_IMG
    je .chk_blk_img
    cmp ecx, TAG_VIDEO
    je .chk_blk_med
    cmp ecx, TAG_AUDIO
    je .chk_blk_med
    jmp .scan_next
.chk_blk_css:
    test dword [rbx + BS_BLOCK_FLAGS], BS_BLOCK_CSS
    jnz .scan_next
    jmp .is_link
.chk_blk_img:
    test dword [rbx + BS_BLOCK_FLAGS], BS_BLOCK_IMG
    jnz .scan_next
    jmp .is_img
.chk_blk_med:
    test dword [rbx + BS_BLOCK_FLAGS], BS_BLOCK_MEDIA
    jnz .scan_next
    jmp .is_video

.is_video:
    cmp dword [rsp + URL_SIZE + 20], 12
    jae .scan_next
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel attr_src]
    mov ecx, 3
    lea r8, [rsp + URL_SIZE]
    lea r9, [rsp + URL_SIZE + 8]
    call dom_get_attr
    test rax, rax
    jz .scan_next
    mov r15d, 3                 ; kind 3 = video (WebM VP8)
    jmp .queue_res

.is_inline_svg:
    cmp dword [r12 + DOC_IMAGE_COUNT], DOM_MAX_IMAGES
    jae .scan_next
    mov eax, [r12 + DOC_IMAGE_COUNT]
    imul rax, IMG_SIZE
    add rax, [r12 + DOC_IMAGES_PTR]
    mov rdi, r12
    mov esi, r13d
    mov rdx, rax
    sub rsp, 16
    mov [rsp], rax
    call svg_render_dom_node
    mov rcx, [rsp]
    add rsp, 16
    test rax, rax
    js .scan_next
    mov dword [rcx + IMG_VALID], 1
    mov edx, [r12 + DOC_IMAGE_COUNT]
    mov [r14 + NODE_IMG_INDEX], edx
    or dword [r14 + NODE_FLAGS], NFLAG_IMG_LOADED
    inc dword [r12 + DOC_IMAGE_COUNT]
    jmp .scan_next

.is_link:
    cmp dword [rsp + URL_SIZE + 16], 32
    jae .scan_next
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel attr_rel]
    mov ecx, 3
    lea r8, [rsp + URL_SIZE]
    lea r9, [rsp + URL_SIZE + 8]
    call dom_get_attr
    test rax, rax
    jz .scan_next
    mov rdi, [rsp + URL_SIZE]
    mov rsi, [rsp + URL_SIZE + 8]
    lea rdx, [rel str_stylesheet]
    mov ecx, 10
    call str_eq_ci
    test rax, rax
    jz .scan_next
    ; Skip disabled stylesheets (<link rel="stylesheet" disabled>)
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel attr_disabled]
    mov ecx, 8
    lea r8, [rsp + URL_SIZE]
    lea r9, [rsp + URL_SIZE + 8]
    call dom_get_attr
    test rax, rax
    jnz .scan_next
    ; Skip print-only stylesheets (<link rel="stylesheet" media="print">)
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel attr_media]
    mov ecx, 5
    lea r8, [rsp + URL_SIZE]
    lea r9, [rsp + URL_SIZE + 8]
    call dom_get_attr
    test rax, rax
    jz .link_get_href
    mov rdi, [rsp + URL_SIZE]
    mov rsi, [rsp + URL_SIZE + 8]
    lea rdx, [rel str_print]
    mov ecx, 5
    call str_eq_ci
    test rax, rax
    jnz .scan_next
    ; Also skip dark-color-scheme-only stylesheets (viewport defaults to light scheme)
    mov rdi, [rsp + URL_SIZE]
    mov rsi, [rsp + URL_SIZE + 8]
    lea rdx, [rel str_dark_media]
    mov ecx, 4
    call str_find_substr_ci
    test rax, rax
    jns .scan_next
.link_get_href:
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel attr_href]
    mov ecx, 4
    lea r8, [rsp + URL_SIZE]
    lea r9, [rsp + URL_SIZE + 8]
    call dom_get_attr
    test rax, rax
    jz .scan_next
    mov r15d, 1
    jmp .queue_res

.is_img:
    cmp dword [rsp + URL_SIZE + 20], 64
    jae .scan_next

    ; HTML5 <picture><source srcset="..." type="image/png|jpeg" media="..."> selection
    mov eax, [r14 + NODE_PARENT]
    test eax, eax
    js .img_plain_src
    cmp eax, [r12 + DOC_NODE_COUNT]
    jae .img_plain_src
    mov rdx, rax
    shl rdx, 7
    add rdx, [r12 + DOC_NODES_PTR]
    cmp dword [rdx + NODE_TYPE], NODE_ELEMENT
    jne .img_plain_src
    cmp dword [rdx + NODE_TAG_ID], TAG_PICTURE
    jne .img_plain_src

    ; Walk children of <picture> looking for first matching <source> (PNG/JPEG, light/desktop media)
    mov r15d, [rdx + NODE_FIRST_CHILD]
.pic_src_lp:
    test r15d, r15d
    js .img_plain_src
    cmp r15d, r13d
    je .img_plain_src
    cmp r15d, [r12 + DOC_NODE_COUNT]
    jae .img_plain_src
    mov rax, r15
    shl rax, 7
    add rax, [r12 + DOC_NODES_PTR]
    mov edx, [rax + NODE_NEXT_SIBLING]
    push rdx                        ; save next_sib
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .pic_src_next
    cmp dword [rax + NODE_TAG_ID], TAG_SOURCE
    jne .pic_src_next

    ; Check type attr (if present, accept image/png or image/jpeg only)
    mov rdi, r12
    mov esi, r15d
    lea rdx, [rel attr_type]
    mov ecx, 4
    lea r8, [rsp + URL_SIZE + 8]
    lea r9, [rsp + URL_SIZE + 16]
    call dom_get_attr
    test rax, rax
    jz .pic_chk_media
    mov rdi, [rsp + URL_SIZE + 8]
    mov rsi, [rsp + URL_SIZE + 16]
    lea rdx, [rel str_img_png]
    mov ecx, 9
    call str_eq_ci
    test rax, rax
    jnz .pic_chk_media
    mov rdi, [rsp + URL_SIZE + 8]
    mov rsi, [rsp + URL_SIZE + 16]
    lea rdx, [rel str_img_jpeg]
    mov ecx, 10
    call str_eq_ci
    test rax, rax
    jz .pic_src_next

.pic_chk_media:
    ; Check media attr: skip dark-scheme or narrow max-width sources on desktop viewport
    mov rdi, r12
    mov esi, r15d
    lea rdx, [rel attr_media]
    mov ecx, 5
    lea r8, [rsp + URL_SIZE + 8]
    lea r9, [rsp + URL_SIZE + 16]
    call dom_get_attr
    test rax, rax
    jz .pic_get_srcset
    mov rdi, [rsp + URL_SIZE + 8]
    mov rsi, [rsp + URL_SIZE + 16]
    lea rdx, [rel str_dark_media]
    mov ecx, 4
    call str_find_substr_ci
    test rax, rax
    jns .pic_src_next
    mov rdi, [rsp + URL_SIZE + 8]
    mov rsi, [rsp + URL_SIZE + 16]
    lea rdx, [rel str_max_width]
    mov ecx, 9
    call str_find_substr_ci
    test rax, rax
    jns .pic_src_next

.pic_get_srcset:
    mov rdi, r12
    mov esi, r15d
    lea rdx, [rel attr_srcset]
    mov ecx, 6
    lea r8, [rsp + URL_SIZE + 8]
    lea r9, [rsp + URL_SIZE + 16]
    call dom_get_attr
    test rax, rax
    jz .pic_src_next
    mov rsi, [rsp + URL_SIZE + 8]
    mov rcx, [rsp + URL_SIZE + 16]
.ps_trim:
    test rcx, rcx
    jz .pic_src_next
    movzx eax, byte [rsi]
    cmp al, ' '
    je .ps_tadv
    cmp al, 9
    je .ps_tadv
    cmp al, 10
    je .ps_tadv
    cmp al, 13
    jne .ps_tok
.ps_tadv:
    inc rsi
    dec rcx
    jmp .ps_trim
.ps_tok:
    xor edx, edx
.ps_scan:
    cmp rdx, rcx
    jae .ps_done
    movzx eax, byte [rsi + rdx]
    cmp al, ' '
    je .ps_done
    cmp al, 9
    je .ps_done
    cmp al, 10
    je .ps_done
    cmp al, 13
    je .ps_done
    cmp al, ','
    je .ps_done
    inc rdx
    jmp .ps_scan
.ps_done:
    test rdx, rdx
    jz .pic_src_next
    pop rax                         ; discard saved next_sib
    mov [rsp + URL_SIZE], rsi
    mov [rsp + URL_SIZE + 8], rdx
    mov r15d, 2
    jmp .queue_res

.pic_src_next:
    pop r15                         ; next_sib
    jmp .pic_src_lp

.img_plain_src:
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel attr_src]
    mov ecx, 3
    lea r8, [rsp + URL_SIZE]
    lea r9, [rsp + URL_SIZE + 8]
    call dom_get_attr
    test rax, rax
    jz .scan_next
    mov r15d, 2

.queue_res:
    mov rsi, [rsp + URL_SIZE]
    mov rdx, [rsp + URL_SIZE + 8]
    test rdx, rdx
    jz .scan_next
    cmp rdx, 5
    jb .q_resolve
    cmp dword [rsi], "data"
    jne .q_resolve
    cmp byte [rsi + 4], ':'
    je .scan_next
.q_resolve:
.do_res_url:
    mov eax, [rsp + URL_SIZE + 24]
    lea rcx, [rel g_sub_urls]
    imul r8, rax, URL_MAX_LEN
    add rcx, r8
    lea rdi, [rbx + BS_CUR_URL]
    mov r8d, URL_MAX_LEN
    call url_resolve
    test rax, rax
    jle .scan_next

    mov ecx, [rsp + URL_SIZE + 24]
    lea r8, [rel g_sub_url_lens]
    mov [r8 + rcx*4], eax
    lea r8, [rel g_sub_nodes]
    mov [r8 + rcx*4], r13d
    lea r8, [rel g_sub_kinds]
    mov [r8 + rcx*4], r15d
    inc dword [rsp + URL_SIZE + 24]
    cmp r15d, 1
    jne .inc_img
    inc dword [rsp + URL_SIZE + 16]
    jmp .scan_next
.inc_img:
    inc dword [rsp + URL_SIZE + 20]

.scan_next:
    inc r13d
    jmp .scan_loop

.fetch_phase:
    mov r14d, [rsp + URL_SIZE + 24]
    test r14d, r14d
    jz .done

    lea rdi, [rel g_sub_resps]
    imul rsi, r14, RESP_SIZE
    call mem_zero

    ; Build NUL-terminated URL pointer table for parallel multi-origin fetcher
    xor r13d, r13d
.build_par_ptrs:
    cmp r13d, r14d
    jae .run_par_chunks
    imul rax, r13, URL_MAX_LEN
    lea rcx, [rel g_sub_urls]
    add rcx, rax
    lea r8, [rel g_sub_ptrs]
    mov [r8 + r13*8], rcx
    inc r13d
    jmp .build_par_ptrs

.run_par_chunks:
    ; Dispatch subresources concurrently in chunks of up to 64 via http_fetch_parallel!
    xor r13d, r13d
.par_chunk_lp:
    cmp r13d, r14d
    jae .process_resps
    mov edx, r14d
    sub edx, r13d
    cmp edx, 64
    jbe .par_cnt_ok
    mov edx, 64
.par_cnt_ok:
    push rdx
    lea rdi, [rel g_sub_ptrs]
    lea rdi, [rdi + r13*8]
    imul rax, r13, RESP_SIZE
    lea rsi, [rel g_sub_resps]
    add rsi, rax
    mov ecx, [rel g_tls_insecure]
    call http_fetch_parallel
    pop rdx
    add r13d, edx
    jmp .par_chunk_lp

.process_resps:
    xor r13d, r13d
.proc_loop:
    cmp r13d, r14d
    jae .done
    imul r15, r13, RESP_SIZE
    lea rax, [rel g_sub_resps]
    add r15, rax

    cmp dword [r15 + RESP_STATUS], 0
    jne .proc_log_sub
    test dword [r15 + RESP_CERT_VERIFIED], 4
    jz .proc_next
.proc_log_sub:

    imul rax, r13, URL_MAX_LEN
    lea rsi, [rel g_sub_urls]
    add rsi, rax
    lea r8, [rel g_sub_url_lens]
    mov edx, [r8 + r13*4]
    mov rdi, rbx
    mov rcx, r15
    call netlog_record

    cmp dword [r15 + RESP_STATUS], 200
    jne .proc_free
    cmp qword [r15 + RESP_BODY_PTR], 0
    je .proc_free
    cmp qword [r15 + RESP_BODY_LEN], 4
    jb .proc_free

    lea r8, [rel g_sub_kinds]
    cmp dword [r8 + r13*4], 1
    je .handle_css
    cmp dword [r8 + r13*4], 3
    je .handle_video

    cmp dword [r12 + DOC_IMAGE_COUNT], DOM_MAX_IMAGES
    jae .proc_free
    mov rdi, [r15 + RESP_BODY_PTR]
    mov eax, [r12 + DOC_IMAGE_COUNT]
    imul rax, IMG_SIZE
    add rax, [r12 + DOC_IMAGES_PTR]
    push rax
    cmp dword [rdi], 0x474E5089
    je .try_png
    cmp word [rdi], 0xD8FF
    je .try_jpeg
    cmp dword [rdi], 0x38464947 ; "GIF8"
    je .try_gif
    cmp dword [rdi], "RIFF"
    jne .chk_svg_sig
    cmp qword [r15 + RESP_BODY_LEN], 16
    jb .chk_svg_sig
    cmp dword [rdi + 8], "WEBP"
    je .try_webp
.chk_svg_sig:
    ; Check for SVG XML ("<svg" or "<?xml")
    cmp dword [rdi], "<svg"
    je .try_svg
    cmp dword [rdi], "<?xm"
    je .try_svg
    cmp byte [rdi], '<'
    je .try_svg
    pop rax
    jmp .proc_free

.handle_video:
    cmp dword [r12 + DOC_IMAGE_COUNT], DOM_MAX_IMAGES
    jae .proc_free
    mov rdi, [r15 + RESP_BODY_PTR]
    mov eax, [r12 + DOC_IMAGE_COUNT]
    imul rax, IMG_SIZE
    add rax, [r12 + DOC_IMAGES_PTR]
    push rax
    mov rsi, [r15 + RESP_BODY_LEN]
    push rdi
    push rsi
    call mp4_is_mp4
    pop rsi
    pop rdi
    test eax, eax
    jz .hv_webm
    mov rdx, [rsp]
    mov ecx, [r12 + DOC_IMAGE_COUNT]
    call mp4_decode
    jmp .img_decoded
.hv_webm:
    mov rdx, [rsp]
    mov ecx, [r12 + DOC_IMAGE_COUNT]
    call webm_decode
    jmp .img_decoded

.try_webp:
    mov rsi, [r15 + RESP_BODY_LEN]
    mov rdx, rax
    call webp_decode
    jmp .img_decoded

.try_png:
    mov rsi, [r15 + RESP_BODY_LEN]
    lea rdx, [rax + IMG_PIXELS]
    lea rcx, [rax + IMG_WIDTH]
    lea r8,  [rax + IMG_HEIGHT]
    lea r9,  [rax + IMG_ALLOC_SIZE]
    call png_decode
    jmp .img_decoded

.try_jpeg:
    mov rsi, [r15 + RESP_BODY_LEN]
    lea rdx, [rax + IMG_PIXELS]
    lea rcx, [rax + IMG_WIDTH]
    lea r8,  [rax + IMG_HEIGHT]
    lea r9,  [rax + IMG_ALLOC_SIZE]
    call jpeg_decode
    jmp .img_decoded

.try_gif:
    mov rsi, [r15 + RESP_BODY_LEN]
    mov rdx, rax
    mov ecx, [r12 + DOC_IMAGE_COUNT]
    call gif_decode
    jmp .img_decoded

.try_svg:
    mov rsi, [r15 + RESP_BODY_LEN]
    mov rdx, rax
    xor ecx, ecx
    xor r8d, r8d
    call svg_decode_xml

.img_decoded:
    pop rcx
    test rax, rax
    js .proc_free
    mov dword [rcx + IMG_VALID], 1
    lea r8, [rel g_sub_nodes]
    mov eax, [r8 + r13*4]
    shl rax, 7
    add rax, [r12 + DOC_NODES_PTR]
    mov edx, [r12 + DOC_IMAGE_COUNT]
    mov [rax + NODE_IMG_INDEX], edx
    or dword [rax + NODE_FLAGS], NFLAG_IMG_LOADED
    inc dword [r12 + DOC_IMAGE_COUNT]
    jmp .proc_free

.handle_css:
    mov rdi, r12
    mov rsi, [r15 + RESP_BODY_PTR]
    mov rdx, [r15 + RESP_BODY_LEN]
    call css_parse_external_sheet

.proc_free:
    mov rdi, r15
    call http_response_free

.proc_next:
    inc r13d
    jmp .proc_loop

.done:
    add rsp, URL_SIZE + 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; browser_load_css_masks(rdi=state_ptr)
; Fetches external CSS mask-image / -webkit-mask-image url(...) assets (up to 24
; unique URLs, batched over same-origin HTTP/2) AFTER css_apply_document, decodes
; SVG/PNG/GIF masks into DOC_IMAGES_PTR, and populates CE_MASK_IMG_IDX = idx + 1!
; ============================================================================
%define MASK_BATCH_MAX          24
%define CEPM_HAS_MASK_MAIN      0x04000000

browser_load_css_masks:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, URL_SIZE + (MASK_BATCH_MAX * 16) + 64
    ; Stack layout:
    ; [rsp + 0 .. URL_SIZE-1]                    = scratch Url struct
    ; [rsp + URL_SIZE + 0]                       = raw_ptrs/lens[MASK_BATCH_MAX] (qword ptr, qword len)
    ; [rsp + URL_SIZE + MASK_BATCH_MAX*16 + 0]   = mask_cnt (dword)
    ; [rsp + URL_SIZE + MASK_BATCH_MAX*16 + 4]   = h2_cnt (dword)
    ; [rsp + URL_SIZE + MASK_BATCH_MAX*16 + 8]   = tmp_url_ptr (qword)
    ; [rsp + URL_SIZE + MASK_BATCH_MAX*16 + 16]  = tmp_url_len (qword)
    mov rbx, rdi
    lea r12, [rbx + BS_DOC]
    mov dword [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 0], 0
    mov dword [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 4], 0

    ; 1. Scan visible elements for external mask-image URLs (deduped by raw URL string)
    xor r13d, r13d
.m_scan:
    cmp r13d, [r12 + DOC_NODE_COUNT]
    jae .m_fetch
    cmp dword [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 0], MASK_BATCH_MAX
    jae .m_fetch

    mov r14, r13
    shl r14, 7
    add r14, [r12 + DOC_NODES_PTR]
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .m_snext

    mov edi, r13d
    call css_get_ext
    test rax, rax
    jz .m_snext
    test dword [rax + CE_POS_MASK], CEPM_HAS_MASK_MAIN
    jz .m_chk_bgurl
    mov rsi, [rax + CE_MASK_URL_PTR]
    mov edx, [rax + CE_MASK_URL_LEN]
    jmp .m_have_url
.m_chk_bgurl:
    mov edx, [rax + CE_BG_URL_LEN]
    cmp edx, 5
    jl .m_snext
    mov rsi, [rax + CE_BG_URL_PTR]
.m_have_url:
    test rsi, rsi
    jz .m_snext
    cmp edx, 5
    jl .m_snext
    ; Skip data: URIs (decoded instantaneously in-memory by layout.asm!)
    cmp dword [rsi], "data"
    jne .m_chk_vis
    cmp byte [rsi + 4], ':'
    je .m_snext

.m_chk_vis:
    ; Check visibility of self + ancestors so display:none icons don't trigger HTTP fetches
    mov r15d, r13d
.m_vis:
    test r15d, r15d
    js .m_vis_ok
    cmp r15d, [r12 + DOC_NODE_COUNT]
    jae .m_vis_ok
    mov rcx, r15
    shl rcx, 7
    add rcx, [r12 + DOC_NODES_PTR]
    cmp byte [rcx + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .m_snext
    test dword [rcx + NODE_FLAGS], NFLAG_HIDDEN | NFLAG_SR_ONLY
    jnz .m_snext
    cmp dword [rcx + NODE_TAG_ID], TAG_TEMPLATE
    je .m_snext
    mov r15d, [rcx + NODE_PARENT]
    jmp .m_vis

.m_vis_ok:
    mov [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 8], rsi
    movsxd rdx, edx
    mov [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 16], rdx

    ; Deduplicate against already-queued mask URLs
    mov ecx, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 0]
    xor r15d, r15d
.m_dedup:
    cmp r15d, ecx
    jae .m_queue
    mov rax, r15
    shl rax, 4
    cmp rdx, [rsp + URL_SIZE + rax + 8]
    jne .m_dd_next
    push rcx
    push rdx
    push rsi
    mov rdi, [rsp + 24 + URL_SIZE + rax + 0]
    ; str_ncmp(rdi=queued_ptr, rsi=current_ptr, rdx=len)
    call str_ncmp
    pop rsi
    pop rdx
    pop rcx
    test eax, eax
    jz .m_snext                 ; already queued!
.m_dd_next:
    inc r15d
    jmp .m_dedup

.m_queue:
    ; Resolve URL into g_sub_urls[mask_cnt]
    mov eax, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 0]
    lea rcx, [rel g_sub_urls]
    imul r8, rax, URL_MAX_LEN
    add rcx, r8
    lea rdi, [rbx + BS_CUR_URL]
    mov rsi, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 8]
    mov rdx, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 16]
    mov r8d, URL_MAX_LEN
    call url_resolve
    test rax, rax
    jle .m_snext

    mov ecx, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 0]
    lea r8, [rel g_sub_url_lens]
    mov [r8 + rcx * 4], eax
    mov r8, rcx
    shl r8, 4
    mov rax, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 8]
    mov [rsp + URL_SIZE + r8 + 0], rax
    mov rax, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 16]
    mov [rsp + URL_SIZE + r8 + 8], rax
    inc dword [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 0]

.m_snext:
    inc r13d
    jmp .m_scan

.m_fetch:
    mov r14d, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 0]
    test r14d, r14d
    jz .m_done

    lea rdi, [rel g_sub_resps]
    imul rsi, r14, RESP_SIZE
    call mem_zero

    xor r13d, r13d
.m_part:
    cmp r13d, r14d
    jae .m_run_batch
    imul rax, r13, URL_MAX_LEN
    lea rdi, [rel g_sub_urls]
    add rdi, rax
    lea r8, [rel g_sub_url_lens]
    mov esi, [r8 + r13 * 4]
    mov rdx, rsp
    call url_parse
    test rax, rax
    js .m_pnext

    cmp dword [rbx + BS_CUR_URL + URL_SCHEME], SCHEME_HTTPS
    jne .m_single
    mov eax, [rsp + URL_SCHEME]
    cmp eax, [rbx + BS_CUR_URL + URL_SCHEME]
    jne .m_single
    mov eax, [rsp + URL_PORT]
    cmp eax, [rbx + BS_CUR_URL + URL_PORT]
    jne .m_single
    lea rdi, [rsp + URL_HOST]
    mov esi, [rsp + URL_HOST_LEN]
    lea rdx, [rbx + BS_CUR_URL + URL_HOST]
    mov ecx, [rbx + BS_CUR_URL + URL_HOST_LEN]
    call str_eq_ci
    test eax, eax
    jz .m_single

    imul rax, r13, URL_MAX_LEN
    lea r8, [rel g_sub_urls]
    add r8, rax
    lea r9, [rel g_sub_url_lens]
    mov r9d, [r9 + r13 * 4]
    mov ecx, 8
.m_slash:
    cmp ecx, r9d
    jae .m_single
    cmp byte [r8 + rcx], '/'
    je .m_got_path
    inc ecx
    jmp .m_slash
.m_got_path:
    mov eax, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 4]
    lea r10, [rel g_sub_ptrs]
    lea r11, [r8 + rcx]
    mov [r10 + rax * 8], r11
    lea r10, [rel g_sub_plens]
    mov r11d, r9d
    sub r11d, ecx
    mov [r10 + rax * 4], r11d
    lea r10, [rel g_sub_rptrs]
    imul r11, r13, RESP_SIZE
    lea rdx, [rel g_sub_resps]
    add rdx, r11
    mov [r10 + rax * 8], rdx
    inc dword [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 4]
    jmp .m_pnext

.m_single:
    imul rax, r13, URL_MAX_LEN
    lea rdi, [rel g_sub_urls]
    add rdi, rax
    lea r8, [rel g_sub_url_lens]
    mov esi, [r8 + r13 * 4]
    mov edx, HTTP_GET
    xor ecx, ecx
    xor r8d, r8d
    imul r9, r13, RESP_SIZE
    lea rax, [rel g_sub_resps]
    add r9, rax
    call http_fetch

.m_pnext:
    inc r13d
    jmp .m_part

.m_run_batch:
    mov r8d, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 4]
    test r8d, r8d
    jz .m_decode
    lea rdi, [rbx + BS_CUR_URL]
    lea rsi, [rel g_sub_ptrs]
    lea rdx, [rel g_sub_plens]
    lea rcx, [rel g_sub_rptrs]
    call http_fetch_batch_same_origin

.m_decode:
    xor r13d, r13d
.m_dloop:
    cmp r13d, r14d
    jae .m_done
    imul r15, r13, RESP_SIZE
    lea rax, [rel g_sub_resps]
    add r15, rax

    cmp dword [r15 + RESP_STATUS], 200
    jne .m_dfree
    cmp qword [r15 + RESP_BODY_PTR], 0
    je .m_dfree
    cmp qword [r15 + RESP_BODY_LEN], 4
    jb .m_dfree
    cmp dword [r12 + DOC_IMAGE_COUNT], DOM_MAX_IMAGES
    jae .m_dfree

    mov eax, [r12 + DOC_IMAGE_COUNT]
    imul rax, IMG_SIZE
    add rax, [r12 + DOC_IMAGES_PTR]
    mov rdi, [r15 + RESP_BODY_PTR]
    mov rsi, [r15 + RESP_BODY_LEN]
    push rax
    cmp dword [rdi], 0x474E5089
    je .m_png
    cmp word [rdi], 0xD8FF
    je .m_jpeg
    cmp dword [rdi], 0x46464952 ; "RIFF" (WebP)
    je .m_webp
    cmp dword [rdi], 0x38464947
    je .m_gif
    ; SVG XML (skip leading ws)
    xor rcx, rcx
.m_svg_ws:
    cmp rcx, rsi
    jae .m_bad_img
    cmp byte [rdi + rcx], ' '
    ja .m_svg_lt
    inc rcx
    jmp .m_svg_ws
.m_svg_lt:
    cmp byte [rdi + rcx], '<'
    jne .m_bad_img
    add rdi, rcx
    sub rsi, rcx
    mov rdx, rax
    xor ecx, ecx
    xor r8d, r8d
    call svg_decode_xml
    jmp .m_dec_done
.m_png:
    lea rdx, [rax + IMG_PIXELS]
    lea rcx, [rax + IMG_WIDTH]
    lea r8,  [rax + IMG_HEIGHT]
    lea r9,  [rax + IMG_ALLOC_SIZE]
    call png_decode
    jmp .m_dec_done
.m_jpeg:
    lea rdx, [rax + IMG_PIXELS]
    lea rcx, [rax + IMG_WIDTH]
    lea r8,  [rax + IMG_HEIGHT]
    lea r9,  [rax + IMG_ALLOC_SIZE]
    call jpeg_decode
    jmp .m_dec_done
.m_webp:
    mov rdx, rax
    call webp_decode
    jmp .m_dec_done
.m_gif:
    mov rdx, rax
    mov ecx, [r12 + DOC_IMAGE_COUNT]
    call gif_decode
    jmp .m_dec_done
.m_bad_img:
    pop rax
    jmp .m_dfree

.m_dec_done:
    pop rcx                     ; ImageAsset*
    test rax, rax
    js .m_dfree
    mov dword [rcx + IMG_VALID], 1
    mov eax, [r12 + DOC_IMAGE_COUNT]
    inc dword [r12 + DOC_IMAGE_COUNT]
    inc eax                     ; img_idx_plus_1
    mov [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 24], eax

    ; Assign CE_MASK_IMG_IDX = img_idx + 1 to every element matching raw URL [r13]
    mov r8, r13
    shl r8, 4
    mov r9, [rsp + URL_SIZE + r8 + 0]   ; raw_ptr
    mov r10, [rsp + URL_SIZE + r8 + 8]  ; raw_len
    xor ecx, ecx
.m_bind:
    cmp ecx, [r12 + DOC_NODE_COUNT]
    jae .m_dfree
    push rcx
    push r9
    push r10
    mov edi, ecx
    call css_get_ext
    pop r10
    pop r9
    pop rcx
    test rax, rax
    jz .m_bnext
    test dword [rax + CE_POS_MASK], CEPM_HAS_MASK_MAIN
    jz .m_bind_bg
    cmp [rax + CE_MASK_URL_LEN], r10d
    jne .m_bind_bg
    push rax
    push rcx
    push r9
    push r10
    mov rdi, [rax + CE_MASK_URL_PTR]
    mov rsi, r9
    mov rdx, r10
    call str_ncmp
    mov edx, eax
    pop r10
    pop r9
    pop rcx
    pop rax
    test edx, edx
    jnz .m_bind_bg
    mov edx, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 24]
    mov [rax + CE_MASK_IMG_IDX], edx
.m_bind_bg:
    cmp [rax + CE_BG_URL_LEN], r10d
    jne .m_bnext
    push rax
    push rcx
    push r9
    push r10
    mov rdi, [rax + CE_BG_URL_PTR]
    mov rsi, r9
    mov rdx, r10
    call str_ncmp
    mov edx, eax
    pop r10
    pop r9
    pop rcx
    pop rax
    test edx, edx
    jnz .m_bnext
    ; Bind decoded CSS background-image index into NODE_IMG_INDEX (for non-IMG/SVG elements)
    mov r8, rcx
    shl r8, 7
    add r8, [r12 + DOC_NODES_PTR]
    cmp dword [r8 + NODE_TAG_ID], TAG_IMG
    je .m_bnext
    cmp dword [r8 + NODE_TAG_ID], TAG_SVG
    je .m_bnext
    mov edx, [rsp + URL_SIZE + (MASK_BATCH_MAX * 16) + 24]
    dec edx
    mov [r8 + NODE_IMG_INDEX], edx
    or dword [r8 + NODE_FLAGS], NFLAG_IMG_LOADED
.m_bnext:
    inc ecx
    jmp .m_bind

.m_dfree:
    mov rdi, r15
    call http_response_free
    inc r13d
    jmp .m_dloop

.m_done:
    add rsp, URL_SIZE + (MASK_BATCH_MAX * 16) + 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; browser_render_inline_svgs(rdi=state_ptr)
; Renders visible inline <svg> elements AFTER css_apply_document so computed
; currentColor (NODE_STYLE_FG) and CSS width/height apply, skipping SVGs inside
; display:none / sr-only / hidden / <template> / closed <details> ancestors.
; ============================================================================
browser_render_inline_svgs:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    lea r12, [rbx + BS_DOC]
    xor r13d, r13d
.svg_loop:
    cmp r13d, [r12 + DOC_NODE_COUNT]
    jae .svg_done
    cmp dword [r12 + DOC_IMAGE_COUNT], DOM_MAX_IMAGES
    jae .svg_done
    mov r14, r13
    shl r14, 7
    add r14, [r12 + DOC_NODES_PTR]
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .svg_next
    cmp dword [r14 + NODE_TAG_ID], TAG_SVG
    jne .svg_next
    ; Walk self + ancestors to skip SVGs inside hidden subtrees
    mov r15d, r13d
.vis_chk:
    test r15d, r15d
    js .vis_ok
    cmp r15d, [r12 + DOC_NODE_COUNT]
    jae .vis_ok
    mov rax, r15
    shl rax, 7
    add rax, [r12 + DOC_NODES_PTR]
    cmp byte [rax + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .svg_next
    test dword [rax + NODE_FLAGS], NFLAG_HIDDEN | NFLAG_SR_ONLY
    jnz .svg_next
    cmp dword [rax + NODE_TAG_ID], TAG_TEMPLATE
    je .svg_next
    mov r15d, [rax + NODE_PARENT]
    jmp .vis_chk
.vis_ok:
    mov eax, [r12 + DOC_IMAGE_COUNT]
    imul rax, IMG_SIZE
    add rax, [r12 + DOC_IMAGES_PTR]
    mov rdi, r12
    mov esi, r13d
    mov rdx, rax
    sub rsp, 16
    mov [rsp], rax
    call svg_render_dom_node
    mov rcx, [rsp]
    add rsp, 16
    test rax, rax
    js .svg_next
    mov dword [rcx + IMG_VALID], 1
    mov edx, [r12 + DOC_IMAGE_COUNT]
    mov [r14 + NODE_IMG_INDEX], edx
    or dword [r14 + NODE_FLAGS], NFLAG_IMG_LOADED
    inc dword [r12 + DOC_IMAGE_COUNT]
.svg_next:
    inc r13d
    jmp .svg_loop
.svg_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Multi-Tab State Management
; ============================================================================
tab_sync_active_meta:
    push rbx
    push r12
    mov rbx, rdi
    mov eax, [rbx + BS_ACTIVE_TAB]
    imul rax, TAB_SIZE
    lea r12, [rel g_tabs]
    add r12, rax
    mov dword [r12 + TAB_ACTIVE], 1
    mov rsi, [rbx + BS_DOC + DOC_TITLE_PTR]
    mov ecx, [rbx + BS_DOC + DOC_TITLE_LEN]
    test rsi, rsi
    jz .use_url_t
    test ecx, ecx
    jnz .copy_t
.use_url_t:
    lea rsi, [rbx + BS_URL_BUF]
    mov ecx, [rbx + BS_URL_LEN]
.copy_t:
    cmp ecx, 120
    jbe .tl_ok
    mov ecx, 120
.tl_ok:
    mov [r12 + TAB_TITLE_LEN], ecx
    lea rdi, [r12 + TAB_TITLE]
    mov edx, ecx
    push rcx
    call mem_copy
    pop rcx
    mov byte [r12 + TAB_TITLE + rcx], 0
    pop r12
    pop rbx
    ret

tab_save_active:
    push rbx
    push r12
    mov rbx, rdi
    call tab_sync_active_meta
    mov eax, [rbx + BS_ACTIVE_TAB]
    imul rax, TAB_SIZE
    lea r12, [rel g_tabs]
    add r12, rax

    mov eax, [rbx + BS_SCROLL_Y]
    mov [r12 + TAB_SCROLL_Y], eax
    mov eax, [rbx + BS_USED_TLS]
    mov [r12 + TAB_USED_TLS], eax
    mov eax, [rbx + BS_USED_H2]
    mov [r12 + TAB_USED_H2], eax
    mov eax, [rbx + BS_USED_H3]
    mov [r12 + TAB_USED_H3], eax
    mov eax, [rbx + BS_USED_PQ]
    mov [r12 + TAB_USED_PQ], eax
    mov eax, [rbx + BS_CERT_VERIFIED]
    mov [r12 + TAB_CERT_VERIFIED], eax
    mov eax, [rbx + BS_HTTP_STATUS]
    mov [r12 + TAB_HTTP_STATUS], eax
    mov rax, [rbx + BS_LOAD_US]
    mov [r12 + TAB_LOAD_US], rax
    mov eax, [rbx + BS_HIST_POS]
    mov [r12 + TAB_HIST_POS], eax
    mov eax, [rbx + BS_HIST_COUNT]
    mov [r12 + TAB_HIST_COUNT], eax
    mov rax, [rbx + BS_HIST_BUF]
    mov [r12 + TAB_HIST_BUF], rax
    mov rax, [rbx + BS_NETLOG_PTR]
    mov [r12 + TAB_NETLOG_PTR], rax
    mov eax, [rbx + BS_NETLOG_COUNT]
    mov [r12 + TAB_NETLOG_COUNT], eax
    mov eax, [rbx + BS_URL_LEN]
    mov [r12 + TAB_URL_LEN], eax
    lea rdi, [r12 + TAB_URL]
    lea rsi, [rbx + BS_URL_BUF]
    mov edx, URL_MAX_LEN
    call mem_copy
    lea rdi, [r12 + TAB_DOC]
    lea rsi, [rbx + BS_DOC]
    mov edx, DOC_SIZE
    call mem_copy

    pop r12
    pop rbx
    ret

tab_switch:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r13d, esi
    cmp r13d, 0
    jl .done
    cmp r13d, [rbx + BS_TAB_COUNT]
    jge .done
    cmp r13d, [rbx + BS_ACTIVE_TAB]
    je .done

    mov rdi, rbx
    call tab_save_active

    mov [rbx + BS_ACTIVE_TAB], r13d
    imul rax, r13, TAB_SIZE
    lea r12, [rel g_tabs]
    add r12, rax

    mov eax, [r12 + TAB_SCROLL_Y]
    mov [rbx + BS_SCROLL_Y], eax
    mov eax, [r12 + TAB_USED_TLS]
    mov [rbx + BS_USED_TLS], eax
    mov eax, [r12 + TAB_USED_H2]
    mov [rbx + BS_USED_H2], eax
    mov eax, [r12 + TAB_USED_H3]
    mov [rbx + BS_USED_H3], eax
    mov eax, [r12 + TAB_USED_PQ]
    mov [rbx + BS_USED_PQ], eax
    mov eax, [r12 + TAB_CERT_VERIFIED]
    mov [rbx + BS_CERT_VERIFIED], eax
    mov eax, [r12 + TAB_HTTP_STATUS]
    mov [rbx + BS_HTTP_STATUS], eax
    mov rax, [r12 + TAB_LOAD_US]
    mov [rbx + BS_LOAD_US], rax
    mov eax, [r12 + TAB_HIST_POS]
    mov [rbx + BS_HIST_POS], eax
    mov eax, [r12 + TAB_HIST_COUNT]
    mov [rbx + BS_HIST_COUNT], eax
    mov rax, [r12 + TAB_HIST_BUF]
    mov [rbx + BS_HIST_BUF], rax
    mov rax, [r12 + TAB_NETLOG_PTR]
    mov [rbx + BS_NETLOG_PTR], rax
    mov eax, [r12 + TAB_NETLOG_COUNT]
    mov [rbx + BS_NETLOG_COUNT], eax
    mov eax, [r12 + TAB_URL_LEN]
    mov [rbx + BS_URL_LEN], eax
    lea rdi, [rbx + BS_URL_BUF]
    lea rsi, [r12 + TAB_URL]
    mov edx, URL_MAX_LEN
    call mem_copy
    lea rdi, [rbx + BS_DOC]
    lea rsi, [r12 + TAB_DOC]
    mov edx, DOC_SIZE
    call mem_copy

    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_LEN]
    lea rdx, [rbx + BS_CUR_URL]
    call url_parse
    lea rax, [rbx + BS_CUR_URL]
    mov [rbx + BS_DOC + DOC_BASE_URL_PTR], rax

    mov dword [rbx + BS_FOCUSED_NODE], -1
    mov dword [rbx + BS_HOVER_NODE], -1
    mov dword [rbx + BS_HOVER_URL_LEN], 0
    mov dword [rbx + BS_URL_FOCUSED], 0
    mov rdi, rbx
    call gui_on_navigate

    call sys_now_us
    push rax
    mov rdi, rbx
    call layout_build
    call sys_now_us
    pop rcx
    sub rax, rcx
    mov [rbx + BS_PERF_LAYOUT_US], eax
    call gui_update_title
    mov dword [rbx + BS_NEEDS_REPAINT], 1

.done:
    pop r13
    pop r12
    pop rbx
    ret

tab_new:
    push rbx
    push r12
    mov rbx, rdi
    mov eax, [rbx + BS_TAB_COUNT]
    cmp eax, MAX_TABS
    jae .done

    call tab_save_active

    mov r12d, [rbx + BS_TAB_COUNT]
    inc dword [rbx + BS_TAB_COUNT]
    mov [rbx + BS_ACTIVE_TAB], r12d

    lea rdi, [rbx + BS_DOC]
    call dom_init
    mov rdi, HISTORY_MAX * URL_MAX_LEN
    call mem_alloc_pages
    mov [rbx + BS_HIST_BUF], rax
    mov dword [rbx + BS_HIST_POS], -1
    mov dword [rbx + BS_HIST_COUNT], 0
    mov rdi, NETLOG_MAX * NETLOG_ENTRY_SIZE
    call mem_alloc_pages
    mov [rbx + BS_NETLOG_PTR], rax
    mov dword [rbx + BS_NETLOG_COUNT], 0

    lea rdi, [rel str_about_url]
    call str_len
    mov rdx, rax
    mov rdi, rbx
    lea rsi, [rel str_about_url]
    call browser_navigate
    mov rdi, rbx
    call tab_save_active
    mov dword [rbx + BS_NEEDS_REPAINT], 1

.done:
    pop r12
    pop rbx
    ret

tab_close:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov ecx, [rbx + BS_TAB_COUNT]
    cmp ecx, 1
    jle .done
    cmp r12d, 0
    jl .done
    cmp r12d, ecx
    jge .done

    mov rdi, rbx
    call tab_save_active

    imul rax, r12, TAB_SIZE
    lea r13, [rel g_tabs]
    add r13, rax
    lea rdi, [r13 + TAB_DOC]
    call js_vm_free
    lea rdi, [r13 + TAB_DOC]
    call dom_free
    mov rdi, [r13 + TAB_HIST_BUF]
    mov rsi, HISTORY_MAX * URL_MAX_LEN
    call mem_free_pages
    mov rdi, [r13 + TAB_NETLOG_PTR]
    mov rsi, NETLOG_MAX * NETLOG_ENTRY_SIZE
    call mem_free_pages

    mov ecx, r12d
    inc ecx
.shift_loop:
    cmp ecx, [rbx + BS_TAB_COUNT]
    jge .shift_done
    imul rax, rcx, TAB_SIZE
    lea rsi, [rel g_tabs]
    add rsi, rax
    lea rdi, [rsi - TAB_SIZE]
    mov edx, TAB_SIZE
    push rcx
    call mem_copy
    pop rcx
    inc ecx
    jmp .shift_loop
.shift_done:
    dec dword [rbx + BS_TAB_COUNT]

    mov eax, [rbx + BS_ACTIVE_TAB]
    cmp eax, [rbx + BS_TAB_COUNT]
    jl .act_ok
    mov eax, [rbx + BS_TAB_COUNT]
    dec eax
.act_ok:
    mov [rbx + BS_ACTIVE_TAB], eax
    imul rcx, rax, TAB_SIZE
    lea r13, [rel g_tabs]
    add r13, rcx
    mov edx, [r13 + TAB_SCROLL_Y]
    mov [rbx + BS_SCROLL_Y], edx
    mov edx, [r13 + TAB_USED_TLS]
    mov [rbx + BS_USED_TLS], edx
    mov edx, [r13 + TAB_USED_H2]
    mov [rbx + BS_USED_H2], edx
    mov edx, [r13 + TAB_USED_H3]
    mov [rbx + BS_USED_H3], edx
    mov edx, [r13 + TAB_USED_PQ]
    mov [rbx + BS_USED_PQ], edx
    mov edx, [r13 + TAB_CERT_VERIFIED]
    mov [rbx + BS_CERT_VERIFIED], edx
    mov edx, [r13 + TAB_HTTP_STATUS]
    mov [rbx + BS_HTTP_STATUS], edx
    mov rdx, [r13 + TAB_LOAD_US]
    mov [rbx + BS_LOAD_US], rdx
    mov edx, [r13 + TAB_HIST_POS]
    mov [rbx + BS_HIST_POS], edx
    mov edx, [r13 + TAB_HIST_COUNT]
    mov [rbx + BS_HIST_COUNT], edx
    mov rdx, [r13 + TAB_HIST_BUF]
    mov [rbx + BS_HIST_BUF], rdx
    mov rdx, [r13 + TAB_NETLOG_PTR]
    mov [rbx + BS_NETLOG_PTR], rdx
    mov edx, [r13 + TAB_NETLOG_COUNT]
    mov [rbx + BS_NETLOG_COUNT], edx
    mov edx, [r13 + TAB_URL_LEN]
    mov [rbx + BS_URL_LEN], edx
    lea rdi, [rbx + BS_URL_BUF]
    lea rsi, [r13 + TAB_URL]
    mov edx, URL_MAX_LEN
    call mem_copy
    lea rdi, [rbx + BS_DOC]
    lea rsi, [r13 + TAB_DOC]
    mov edx, DOC_SIZE
    call mem_copy
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_LEN]
    lea rdx, [rbx + BS_CUR_URL]
    call url_parse
    lea rax, [rbx + BS_CUR_URL]
    mov [rbx + BS_DOC + DOC_BASE_URL_PTR], rax
    mov rdi, rbx
    call gui_on_navigate
    call sys_now_us
    push rax
    mov rdi, rbx
    call layout_build
    call sys_now_us
    pop rcx
    sub rax, rcx
    mov [rbx + BS_PERF_LAYOUT_US], eax
    call gui_update_title
    mov dword [rbx + BS_NEEDS_REPAINT], 1

.done:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; browser_submit_form(rdi=state_ptr, rsi=trigger_node_idx) -> rax
; ============================================================================
browser_submit_form:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 4096
    mov rbx, rdi
    lea r12, [rbx + BS_DOC]
    mov r13d, esi

.find_form:
    cmp r13d, 0
    jl .no_form
    mov rax, r13
    shl rax, 7
    add rax, [r12 + DOC_NODES_PTR]
    cmp dword [rax + NODE_TAG_ID], TAG_FORM
    je .found_form
    mov r13d, [rax + NODE_PARENT]
    jmp .find_form

.found_form:
    xor r14d, r14d
    xor r15d, r15d
.scan_inputs:
    cmp r15d, [r12 + DOC_NODE_COUNT]
    jae .inputs_done
    mov rax, r15
    shl rax, 7
    add rax, [r12 + DOC_NODES_PTR]
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .next_in
    cmp dword [rax + NODE_TAG_ID], TAG_INPUT
    jne .next_in
    mov ecx, [rax + NODE_PARENT]
.anc_loop:
    cmp ecx, 0
    jl .next_in
    cmp ecx, r13d
    je .is_desc
    mov rdx, rcx
    shl rdx, 7
    add rdx, [r12 + DOC_NODES_PTR]
    mov ecx, [rdx + NODE_PARENT]
    jmp .anc_loop

.is_desc:
    push rax
    mov rdi, r12
    mov esi, r15d
    lea rdx, [rel attr_type]
    mov ecx, 4
    lea r8, [rsp + 8 + 3072]
    lea r9, [rsp + 8 + 3080]
    call dom_get_attr
    pop rdx
    test rax, rax
    jz .get_name
    push rdx
    mov rdi, [rsp + 8 + 3072]
    mov rsi, [rsp + 8 + 3080]
    lea rdx, [rel str_submit]
    mov ecx, 6
    call str_eq_ci
    pop rdx
    test rax, rax
    jnz .next_in

.get_name:
    push rdx
    mov rdi, r12
    mov esi, r15d
    lea rdx, [rel attr_name]
    mov ecx, 4
    lea r8, [rsp + 8 + 3072]
    lea r9, [rsp + 8 + 3080]
    call dom_get_attr
    pop rdx
    test rax, rax
    jz .next_in
    cmp qword [rsp + 3080], 0
    je .next_in

    test r14d, r14d
    jz .enc_name
    cmp r14d, 2000
    jae .inputs_done
    mov byte [rsp + r14], '&'
    inc r14d
.enc_name:
    push rdx
    mov rdi, [rsp + 8 + 3072]
    mov rsi, [rsp + 8 + 3080]
    lea rdx, [rsp + 8 + r14]
    mov rcx, 2000
    sub rcx, r14
    call url_encode
    pop rdx
    add r14d, eax
    cmp r14d, 2000
    jae .inputs_done
    mov byte [rsp + r14], '='
    inc r14d

    mov rdi, [rdx + NODE_INPUT_BUF]
    test rdi, rdi
    jz .val_from_attr
    mov esi, [rdx + NODE_INPUT_LEN]
    jmp .enc_val
.val_from_attr:
    mov rdi, r12
    mov esi, r15d
    lea rdx, [rel attr_value]
    mov ecx, 5
    lea r8, [rsp + 3072]
    lea r9, [rsp + 3080]
    call dom_get_attr
    test rax, rax
    jz .next_in
    mov rdi, [rsp + 3072]
    mov rsi, [rsp + 3080]
.enc_val:
    lea rdx, [rsp + r14]
    mov rcx, 2040
    sub rcx, r14
    call url_encode
    add r14d, eax

.next_in:
    inc r15d
    jmp .scan_inputs

.inputs_done:
    mov byte [rsp + r14], 0

    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel attr_action]
    mov ecx, 6
    lea r8, [rsp + 3072]
    lea r9, [rsp + 3080]
    call dom_get_attr
    test rax, rax
    jnz .have_action
    lea rsi, [rsp + 3072]
    xor edx, edx
    jmp .resolve_action
.have_action:
    mov rsi, [rsp + 3072]
    mov rdx, [rsp + 3080]
.resolve_action:
    lea rdi, [rbx + BS_CUR_URL]
    lea rcx, [rsp + 2048]
    mov r8d, URL_MAX_LEN
    call url_resolve
    mov r15, rax

    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel attr_method]
    mov ecx, 6
    lea r8, [rsp + 3072]
    lea r9, [rsp + 3080]
    call dom_get_attr
    test rax, rax
    jz .do_get
    mov rdi, [rsp + 3072]
    mov rsi, [rsp + 3080]
    lea rdx, [rel str_post]
    mov ecx, 4
    call str_eq_ci
    test rax, rax
    jz .do_get

    sub rsp, 16
    mov qword [rsp], 1
    mov rdi, rbx
    lea rsi, [rsp + 16 + 2048]
    mov rdx, r15
    mov ecx, HTTP_POST
    lea r8, [rsp + 16]
    mov r9d, r14d
    call browser_navigate_ex
    add rsp, 16
    jmp .done

.do_get:
    test r14d, r14d
    jz .nav_get
    mov byte [rsp + 2048 + r15], '?'
    inc r15
    mov rcx, URL_MAX_LEN - 1
    sub rcx, r15
    cmp r14, rcx
    cmova r14, rcx
    lea rdi, [rsp + 2048 + r15]
    mov rsi, rsp
    mov rdx, r14
    call mem_copy
    add r15, r14
    mov byte [rsp + 2048 + r15], 0
.nav_get:
    mov rdi, rbx
    lea rsi, [rsp + 2048]
    mov rdx, r15
    call browser_navigate
    jmp .done

.no_form:
    xor eax, eax
.done:
    add rsp, 4096
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; History helpers
; ============================================================================
history_push:
    mov rax, [rdi + BS_HIST_BUF]
    test rax, rax
    jz .ret
    mov ecx, [rdi + BS_HIST_POS]
    inc ecx
    cmp ecx, HISTORY_MAX
    jl .slot_ok
    mov ecx, HISTORY_MAX - 1
.slot_ok:
    mov [rdi + BS_HIST_POS], ecx
    lea edx, [ecx + 1]
    mov [rdi + BS_HIST_COUNT], edx
    imul rcx, URL_MAX_LEN
    add rax, rcx
    push rdi
    mov rdx, [rdi + BS_URL_LEN]
    and edx, 0x3FF
    lea rsi, [rdi + BS_URL_BUF]
    mov rdi, rax
    push rax
    push rdx
    call mem_copy
    pop rdx
    pop rax
    mov byte [rax + rdx], 0
    pop rdi
.ret:
    ret

history_go:
    mov eax, [rdi + BS_HIST_POS]
    add eax, esi
    test eax, eax
    js .ret
    cmp eax, [rdi + BS_HIST_COUNT]
    jge .ret
    mov [rdi + BS_HIST_POS], eax
    imul rax, URL_MAX_LEN
    add rax, [rdi + BS_HIST_BUF]
    push rdi
    push rax
    mov rdi, rax
    call str_len
    mov rdx, rax
    pop rsi
    pop rdi
    sub rsp, 16
    mov qword [rsp], 0
    mov ecx, HTTP_GET
    xor r8d, r8d
    xor r9d, r9d
    call browser_navigate_ex
    add rsp, 16
.ret:
    ret

; ============================================================================
; GUI Event Handling
; ============================================================================
gui_handle_event:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    lea r12, [rel g_state]
    mov eax, [rbx + EV_TYPE]

    cmp eax, EV_CLOSE
    je .quit
    cmp eax, EV_EXPOSE
    je .on_expose
    cmp eax, EV_RESIZE
    je .on_resize
    cmp eax, EV_MOUSE_MOVE
    je .on_mouse_move
    cmp eax, EV_MOUSE_DOWN
    je .on_mouse_down
    cmp eax, EV_MOUSE_UP
    je .on_mouse_up
    cmp eax, EV_KEYPRESS
    je .on_keypress
    jmp .cont

.on_expose:
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.on_resize:
    mov esi, [rbx + EV_W]
    mov edx, [rbx + EV_H]
    cmp esi, 200
    jl .cont
    cmp edx, 150
    jl .cont
    cmp esi, [r12 + BS_FB + FB_WIDTH]
    jne .do_resize
    cmp edx, [r12 + BS_FB + FB_HEIGHT]
    je .cont
.do_resize:
    lea rdi, [r12 + BS_FB]
    call fb_resize
    mov rdi, r12
    call layout_build
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.on_mouse_move:
    mov eax, [rbx + EV_X]
    mov [r12 + BS_MOUSE_X], eax
    mov eax, [rbx + EV_Y]
    mov [r12 + BS_MOUSE_Y], eax
    ; Active drag selection in a text field?
    mov esi, [r12 + BS_MOUSE_DRAG_FIELD]
    test esi, esi
    jz .mm_not_drag
    mov rdi, r12
    mov edx, [rbx + EV_X]
    call gui_field_drag_to
    jmp .cont
.mm_not_drag:
    ; Live Chrome Box-Model DOM Picker hover!
    cmp dword [r12 + BS_PICKER_ACTIVE], 0
    je .mm_normal
    mov rdi, r12
    mov esi, [rbx + EV_X]
    mov edx, [rbx + EV_Y]
    mov ecx, CHROME_HEADER_H
    call devtools_pick_node_at
    cmp eax, [r12 + BS_PICKER_NODE]
    je .cont
    mov [r12 + BS_PICKER_NODE], eax
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.mm_normal:
    sub rsp, 16
    mov rdi, r12
    mov esi, [rbx + EV_X]
    mov edx, [rbx + EV_Y]
    mov rcx, rsp
    lea r8, [rsp + 8]
    call layout_hit_test
    mov ecx, [rsp]
    mov edx, [rsp + 8]
    add rsp, 16
    test rax, rax
    jz .clear_hover
    cmp ecx, HKIND_LINK
    jne .clear_hover
    cmp edx, [r12 + BS_HOVER_NODE]
    je .cont
    mov [r12 + BS_HOVER_NODE], edx
    sub rsp, 16
    lea rdi, [r12 + BS_DOC]
    mov esi, edx
    lea rdx, [rel attr_href]
    mov ecx, 4
    mov r8, rsp
    lea r9, [rsp + 8]
    call dom_get_attr
    test rax, rax
    jz .clr_h_pop
    lea rdi, [r12 + BS_CUR_URL]
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    lea rcx, [r12 + BS_HOVER_URL]
    mov r8d, 512
    call url_resolve
    mov [r12 + BS_HOVER_URL_LEN], eax
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    add rsp, 16
    jmp .cont
.clr_h_pop:
    add rsp, 16
.clear_hover:
    cmp dword [r12 + BS_HOVER_NODE], -1
    je .cont
    mov dword [r12 + BS_HOVER_NODE], -1
    mov dword [r12 + BS_HOVER_URL_LEN], 0
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.on_mouse_up:
    mov esi, [r12 + BS_MOUSE_DRAG_FIELD]
    test esi, esi
    jz .cont
    mov dword [r12 + BS_MOUSE_DRAG_FIELD], 0
    mov rdi, r12
    call gui_publish_primary
    jmp .cont

.on_mouse_down:
    mov eax, [rbx + EV_BUTTON]
    cmp eax, 4
    je .wheel_up
    cmp eax, 5
    je .wheel_down
    cmp eax, 2
    jne .md_chk_left
    ; Middle click: paste X11 PRIMARY selection into active field
    mov rdi, r12
    call gui_active_field
    test eax, eax
    jz .cont
    mov esi, eax
    mov rdi, r12
    mov edx, 1
    call gui_field_paste
    jmp .cont
.md_chk_left:
    cmp eax, 1
    jne .cont

    ; Find Bar hit-test (overlay at top-right of viewport) takes priority over page
    cmp dword [r12 + BS_FIND_OPEN], 0
    je .md_chk_devtools
    mov eax, [r12 + BS_FB + FB_WIDTH]
    sub eax, 338
    cmp eax, 12
    jge .md_fbx_ok
    mov eax, 12
.md_fbx_ok:
    mov ecx, eax                ; bar_x
    mov edx, CHROME_HEADER_H + 10 ; bar_y
    mov r8d, [rbx + EV_X]
    lea r9d, [ecx - 1]
    cmp r8d, r9d
    jl .md_chk_devtools
    add ecx, 321
    cmp r8d, ecx
    jge .md_chk_devtools
    mov r8d, [rbx + EV_Y]
    lea r9d, [edx - 1]
    cmp r8d, r9d
    jl .md_chk_devtools
    add edx, 35
    cmp r8d, edx
    jge .md_chk_devtools
    mov rdi, r12
    call gui_clear_focus
    mov rdi, r12
    mov esi, TE_FIELD_FIND
    mov edx, [rbx + EV_X]
    mov ecx, [rbx + EV_Y]
    call gui_field_click
    jmp .cont

.md_chk_devtools:
    cmp dword [r12 + BS_DEVTOOLS_OPEN], 0
    je .hit_browser
    mov rdi, r12
    mov esi, [rbx + EV_X]
    mov edx, [rbx + EV_Y]
    call devtools_handle_click
    test rax, rax
    jz .hit_browser
    mov dword [r12 + BS_FIND_OPEN], 0
    mov dword [r12 + BS_URL_FOCUSED], 0
    mov dword [r12 + BS_FOCUSED_NODE], -1
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    ; Map clicks below DevTools header into Console/CSS field if focused
    mov eax, [r12 + BS_FB + FB_HEIGHT]
    sub eax, CHROME_BOT_H + DEVTOOLS_H
    cmp eax, CHROME_HEADER_H
    jge .dt_y0_ok
    mov eax, CHROME_HEADER_H
.dt_y0_ok:
    add eax, 30
    cmp [rbx + EV_Y], eax
    jl .dt_no_map
    mov rdi, r12
    call gui_active_field
    cmp eax, TE_FIELD_CONSOLE
    je .dt_map
    cmp eax, TE_FIELD_STYLE
    jne .dt_no_map
.dt_map:
    mov esi, eax
    mov rdi, r12
    mov edx, [rbx + EV_X]
    mov ecx, [rbx + EV_Y]
    call gui_field_click
    jmp .cont
.dt_no_map:
    mov rdi, r12
    call gui_active_field
    mov dword [r12 + BS_MOUSE_DRAG_FIELD], 0
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.hit_browser:
    mov dword [r12 + BS_FIND_OPEN], 0
    mov dword [r12 + BS_MOUSE_DRAG_FIELD], 0
    ; If Box-Model Picker is active and user clicks in viewport, select that DOM node in Elements/Styles!
    cmp dword [r12 + BS_PICKER_ACTIVE], 0
    je .hb_chk_pdf
    cmp dword [rbx + EV_Y], CHROME_HEADER_H
    jl .hb_chk_pdf
    mov rdi, r12
    mov esi, [rbx + EV_X]
    mov edx, [rbx + EV_Y]
    mov ecx, CHROME_HEADER_H
    call devtools_pick_node_at
    mov [r12 + BS_SELECTED_NODE], eax
    mov [r12 + BS_PICKER_NODE], eax
    mov dword [r12 + BS_PICKER_ACTIVE], 0
    mov dword [r12 + BS_DEVTOOLS_OPEN], 1
    mov dword [r12 + BS_DEVTOOLS_TAB], DTAB_ELEMENTS
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.hb_chk_pdf:
    ; If native PDF viewer is active and user clicks below browser header, forward to PDF toolbar/nav!
    cmp dword [r12 + BS_PDF_MODE], 0
    je .hb_normal
    cmp dword [rbx + EV_Y], CHROME_HEADER_H
    jl .hb_normal
    mov edi, [rbx + EV_X]
    mov esi, [rbx + EV_Y]
    mov edx, CHROME_HEADER_H
    mov ecx, [r12 + BS_FB + FB_WIDTH]
    call pdf_view_handle_click
    test eax, eax
    jz .cont
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.hb_normal:
    mov dword [r12 + BS_CONSOLE_FOCUSED], 0
    mov dword [r12 + BS_STYLE_EDIT_FOCUSED], 0
    sub rsp, 16
    mov rdi, r12
    mov esi, [rbx + EV_X]
    mov edx, [rbx + EV_Y]
    mov rcx, rsp
    lea r8, [rsp + 8]
    call layout_hit_test
    mov ecx, [rsp]
    mov r13d, [rsp + 8]
    add rsp, 16
    test rax, rax
    jz .unfocus_all

    cmp ecx, HKIND_CHROME_BACK
    je .click_back
    cmp ecx, HKIND_CHROME_FWD
    je .click_fwd
    cmp ecx, HKIND_CHROME_URL
    je .click_url
    cmp ecx, HKIND_CHROME_DEVTOOLS
    je .toggle_devtools
    cmp ecx, HKIND_CHROME_TAB
    je .click_tab
    cmp ecx, HKIND_CHROME_TAB_CLOSE
    je .click_tab_close
    cmp ecx, HKIND_CHROME_TAB_NEW
    je .click_tab_new
    cmp ecx, HKIND_LINK
    je .click_link
    cmp ecx, HKIND_INPUT
    je .click_input
    cmp ecx, HKIND_BUTTON
    je .click_button
    cmp ecx, HKIND_VIDEO_PLAY
    je .click_vid_play
    cmp ecx, HKIND_VIDEO_MUTE
    je .click_vid_mute
    cmp ecx, HKIND_VIDEO_SEEK
    je .click_vid_seek
    jmp .unfocus_all

.click_vid_play:
    mov edi, r13d
    xor esi, esi                ; cmd=0 toggle play/pause
    xor edx, edx
    call mp4_video_control
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.click_vid_mute:
    mov edi, r13d
    mov esi, 4                  ; cmd=4 toggle mute
    xor edx, edx
    call mp4_video_control
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.click_vid_seek:
    mov edi, r13d
    mov esi, 3                  ; cmd=3 seek
    mov edx, 500
    call mp4_video_control
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.wheel_up:
    cmp dword [r12 + BS_DEVTOOLS_OPEN], 0
    je .wu_page
    mov eax, [r12 + BS_FB + FB_HEIGHT]
    sub eax, CHROME_BOT_H + DEVTOOLS_H
    cmp [rbx + EV_Y], eax
    jl .wu_page
    mov eax, [r12 + BS_DEVTOOLS_SCROLL]
    sub eax, 3
    test eax, eax
    jns .wu_dt_ok
    xor eax, eax
.wu_dt_ok:
    mov [r12 + BS_DEVTOOLS_SCROLL], eax
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.wu_page:
    mov edi, -64
    call gui_scroll_by
    jmp .cont

.wheel_down:
    cmp dword [r12 + BS_DEVTOOLS_OPEN], 0
    je .wd_page
    mov eax, [r12 + BS_FB + FB_HEIGHT]
    sub eax, CHROME_BOT_H + DEVTOOLS_H
    cmp [rbx + EV_Y], eax
    jl .wd_page
    add dword [r12 + BS_DEVTOOLS_SCROLL], 3
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.wd_page:
    mov edi, 64
    call gui_scroll_by
    jmp .cont

.toggle_devtools:
    xor dword [r12 + BS_DEVTOOLS_OPEN], 1
    mov dword [r12 + BS_DEVTOOLS_SCROLL], 0
    mov dword [r12 + BS_CONSOLE_FOCUSED], 0
    mov dword [r12 + BS_STYLE_EDIT_FOCUSED], 0
    mov dword [r12 + BS_MOUSE_DRAG_FIELD], 0
    mov rdi, r12
    call gui_active_field
    mov rdi, r12
    call layout_build
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.click_tab:
    mov rdi, r12
    call gui_clear_focus
    mov rdi, r12
    mov esi, r13d
    call tab_switch
    jmp .cont

.click_tab_close:
    mov rdi, r12
    call gui_clear_focus
    mov rdi, r12
    mov esi, r13d
    call tab_close
    jmp .cont

.click_tab_new:
    mov rdi, r12
    call gui_clear_focus
    mov rdi, r12
    call tab_new
    jmp .cont

.click_back:
    mov rdi, r12
    mov esi, -1
    call history_go
    jmp .cont

.click_fwd:
    mov rdi, r12
    mov esi, 1
    call history_go
    jmp .cont

.click_url:
    mov rdi, r12
    call gui_url_begin_focus
    mov rdi, r12
    mov esi, TE_FIELD_URL
    mov edx, [rbx + EV_X]
    mov ecx, [rbx + EV_Y]
    call gui_field_click
    jmp .cont

.click_input:
    mov dword [r12 + BS_URL_FOCUSED], 0
    mov dword [r12 + BS_CONSOLE_FOCUSED], 0
    mov dword [r12 + BS_STYLE_EDIT_FOCUSED], 0
    mov dword [r12 + BS_FIND_OPEN], 0
    mov dword [r12 + BS_SEL_FIELD], 0
    mov dword [r12 + BS_MOUSE_DRAG_FIELD], 0
    mov [r12 + BS_FOCUSED_NODE], r13d
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    mov rdi, r12
    mov esi, TE_FIELD_INPUT
    mov edx, [rbx + EV_X]
    mov ecx, [rbx + EV_Y]
    call gui_field_click
    jmp .cont

.click_button:
    mov rdi, r12
    call gui_clear_focus
    lea rdi, [r12 + BS_DOC]
    mov esi, r13d
    call js_trigger_click
    test rax, rax
    jz .try_form_submit
    lea rdi, [r12 + BS_DOC]
    call js_vm_get_jit_used
    mov [r12 + BS_JIT_USED], eax
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    je .btn_repaint
    lea rdi, [r12 + BS_DOC]
    call css_apply_document
    mov dword [r12 + BS_DOC + DOC_DIRTY], 0
    mov rdi, r12
    call layout_build
    call gui_update_title
.btn_repaint:
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.try_form_submit:
    mov rdi, r12
    mov esi, r13d
    call browser_submit_form
    jmp .cont

.click_link:
    mov rdi, r12
    call gui_clear_focus
    lea rdi, [r12 + BS_DOC]
    mov esi, r13d
    call js_trigger_click
    test rax, rax
    jz .follow_href
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    je .cont
    lea rdi, [r12 + BS_DOC]
    call css_apply_document
    mov dword [r12 + BS_DOC + DOC_DIRTY], 0
    mov rdi, r12
    call layout_build
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.follow_href:
    sub rsp, URL_MAX_LEN + 16
    lea rdi, [r12 + BS_DOC]
    mov esi, r13d
    lea rdx, [rel attr_href]
    mov ecx, 4
    lea r8, [rsp + URL_MAX_LEN]
    lea r9, [rsp + URL_MAX_LEN + 8]
    call dom_get_attr
    test rax, rax
    jz .link_done
    lea rdi, [r12 + BS_CUR_URL]
    mov rsi, [rsp + URL_MAX_LEN]
    mov rdx, [rsp + URL_MAX_LEN + 8]
    mov rcx, rsp
    mov r8d, URL_MAX_LEN
    call url_resolve
    test rax, rax
    jle .link_done
    mov rdi, r12
    mov rsi, rsp
    mov rdx, rax
    call browser_navigate
.link_done:
    add rsp, URL_MAX_LEN + 16
    jmp .cont

.unfocus_all:
    mov rdi, r12
    call gui_clear_focus
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

; --- Keyboard handling ---
.on_keypress:
    mov eax, [rbx + EV_KEY]
    mov ecx, [rbx + EV_MODS]

    cmp eax, UIKEY_F12
    je .toggle_devtools

    test ecx, MOD_CTRL
    jz .chk_alt_nav
    cmp eax, 'q'
    je .quit
    cmp eax, 'Q'
    je .quit
    cmp eax, 't'
    je .click_tab_new
    cmp eax, 'T'
    je .click_tab_new
    cmp eax, 'w'
    je .ctrl_w
    cmp eax, 'W'
    je .ctrl_w
    cmp eax, 'l'
    je .ctrl_l_select
    cmp eax, 'L'
    je .ctrl_l_select
    cmp eax, 'f'
    je .ctrl_f_open
    cmp eax, 'F'
    je .ctrl_f_open
    cmp eax, 'c'
    je .chk_ctrl_shift_c
    cmp eax, 'C'
    je .chk_ctrl_shift_c
    jmp .chk_alt_nav
.chk_ctrl_shift_c:
    test ecx, MOD_SHIFT
    jz .chk_alt_nav
    mov rdi, r12
    call gui_active_field
    test eax, eax
    jz .toggle_picker
    mov esi, eax
    mov rdi, r12
    xor edx, edx
    call gui_field_copy
    jmp .cont

.toggle_picker:
    xor dword [r12 + BS_PICKER_ACTIVE], 1
    mov dword [r12 + BS_DEVTOOLS_OPEN], 1
    mov dword [r12 + BS_DEVTOOLS_TAB], DTAB_ELEMENTS
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.ctrl_f_open:
    mov rdi, r12
    call gui_clear_focus
    mov dword [r12 + BS_FIND_OPEN], 1
    mov dword [r12 + BS_SEL_FIELD], TE_FIELD_FIND
    mov eax, [r12 + BS_FIND_LEN]
    test eax, eax
    jns .cf_len_ok
    xor eax, eax
.cf_len_ok:
    cmp eax, 126
    jbe .cf_len_cl
    mov eax, 126
.cf_len_cl:
    mov [r12 + BS_FIND_LEN], eax
    mov byte [r12 + BS_FIND_BUF + rax], 0
    mov dword [r12 + BS_FIND_ANCHOR], 0
    mov [r12 + BS_FIND_CURSOR], eax
    mov dword [r12 + BS_FIND_MATCH_IDX], 0
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.ctrl_l_select:
    mov rdi, r12
    call gui_url_begin_focus
    mov rdi, r12
    mov esi, TE_FIELD_URL
    call gui_field_select_all
    jmp .cont

.ctrl_w:
    mov rdi, r12
    mov esi, [r12 + BS_ACTIVE_TAB]
    call tab_close
    jmp .cont

.chk_alt_nav:
    mov eax, [rbx + EV_KEY]
    mov ecx, [rbx + EV_MODS]
    test ecx, MOD_ALT
    jz .route_field
    cmp eax, UIKEY_LEFT
    je .click_back
    cmp eax, UIKEY_RIGHT
    je .click_fwd

.route_field:
    mov rdi, r12
    call gui_active_field
    test eax, eax
    jz .chk_pdf_keys
    mov rdi, r12
    mov esi, [rbx + EV_KEY]
    mov edx, [rbx + EV_MODS]
    call gui_field_handle_key
    jmp .cont

.chk_pdf_keys:
    mov eax, [rbx + EV_KEY]
    mov ecx, [rbx + EV_MODS]
    cmp dword [r12 + BS_PDF_MODE], 0
    je .chk_dt_legacy
    mov edi, eax
    call pdf_view_handle_key
    test eax, eax
    jz .chk_dt_legacy
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.chk_dt_legacy:
    cmp dword [r12 + BS_DEVTOOLS_OPEN], 0
    je .chk_js_keydown
    cmp dword [r12 + BS_DEVTOOLS_TAB], DTAB_JIT
    jne .chk_js_keydown
    push rax
    push rcx
    mov rdi, r12
    mov esi, eax
    mov edx, ecx
    call devtools_handle_key
    mov edx, eax
    pop rcx
    pop rax
    test edx, edx
    jnz .cont
    mov eax, [rbx + EV_KEY]
    mov ecx, [rbx + EV_MODS]

.chk_js_keydown:
    ; Dispatch keydown to page JS listeners (e.g. 3D raycaster WASD / Arrows!)
    push rax
    lea rdi, [r12 + BS_DOC]
    mov esi, eax
    mov edx, 1
    call js_dispatch_key
    mov edx, eax
    pop rax
    test edx, edx
    jz .nav_keys
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    je .kd_repaint
    lea rdi, [r12 + BS_DOC]
    call css_apply_document
    mov dword [r12 + BS_DOC + DOC_DIRTY], 0
    mov rdi, r12
    call layout_build
.kd_repaint:
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont

.nav_keys:
    cmp eax, 'q'
    je .quit
    cmp eax, UIKEY_UP
    je .k_up
    cmp eax, 'k'
    je .k_up
    cmp eax, UIKEY_DOWN
    je .k_down
    cmp eax, 'j'
    je .k_down
    cmp eax, UIKEY_PGUP
    je .k_pgup
    cmp eax, UIKEY_PGDN
    je .k_pgdn
    cmp eax, ' '
    je .k_pgdn
    cmp eax, UIKEY_HOME
    je .k_home
    cmp eax, UIKEY_END
    je .k_end
    jmp .cont

.k_up:
    mov edi, -48
    call gui_scroll_by
    jmp .cont
.k_down:
    mov edi, 48
    call gui_scroll_by
    jmp .cont
.k_pgup:
    mov edi, -500
    call gui_scroll_by
    jmp .cont
.k_pgdn:
    mov edi, 500
    call gui_scroll_by
    jmp .cont
.k_home:
    mov dword [r12 + BS_SCROLL_Y], 0
    mov dword [r12 + BS_NEEDS_REPAINT], 1
    jmp .cont
.k_end:
    mov edi, 1000000
    call gui_scroll_by
    jmp .cont

.cont:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.quit:
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret

gui_scroll_by:
    lea rsi, [rel g_state]
    mov eax, [rsi + BS_SCROLL_Y]
    add eax, edi
    test eax, eax
    jns .chk_max
    xor eax, eax
.chk_max:
    mov ecx, [rsi + BS_FB + FB_HEIGHT]
    sub ecx, CHROME_HEADER_H + CHROME_BOT_H
    cmp dword [rsi + BS_DEVTOOLS_OPEN], 0
    je .no_dt_h
    sub ecx, DEVTOOLS_H
.no_dt_h:
    mov edx, [rsi + BS_LAYOUT + LAY_CONTENT_H]
    sub edx, ecx
    test edx, edx
    jns .clamp
    xor edx, edx
.clamp:
    cmp eax, edx
    cmovg eax, edx
    cmp eax, [rsi + BS_SCROLL_Y]
    je .ret
    mov [rsi + BS_SCROLL_Y], eax
    mov dword [rsi + BS_NEEDS_REPAINT], 1
.ret:
    ret

gui_update_title:
    lea rdi, [rel g_state]
    mov rsi, [rdi + BS_DOC + DOC_TITLE_PTR]
    mov edx, [rdi + BS_DOC + DOC_TITLE_LEN]
    test rsi, rsi
    jz .ret
    test edx, edx
    jz .ret
    add rdi, BS_X11
    jmp disp_set_title
.ret:
    ret

; ============================================================================
; save_screenshot_png(rdi=out_path_cstr) -> rax = 0 ok, -1 err
; ============================================================================
save_screenshot_png:
    push rbx
    push r12
    sub rsp, 32
    mov rbx, rdi

    lea rdi, [rel g_state]
    xor esi, esi
    call layout_paint

    cmp dword [rel g_state + BS_SOM_ACTIVE], 0
    je .shot_no_som
    lea rdi, [rel g_state + BS_DOC]
    lea rsi, [rel g_state + BS_LAYOUT]
    call a11y_build
    lea rdi, [rel g_state + BS_FB]
    mov esi, [rel g_state + BS_SCROLL_Y]
    call a11y_paint_som
.shot_no_som:

    lea r12, [rel g_state + BS_FB]
    mov rdi, [r12 + FB_PIXELS]
    mov esi, [r12 + FB_WIDTH]
    mov edx, [r12 + FB_HEIGHT]
    mov ecx, [r12 + FB_STRIDE]
    lea r8, [rsp]
    lea r9, [rsp + 8]
    lea rax, [rsp + 16]
    sub rsp, 16
    mov [rsp], rax
    call png_encode
    add rsp, 16
    test rax, rax
    js .fail

    mov edi, AT_FDCWD
    mov rsi, rbx
    mov edx, O_WRONLY | O_CREAT | O_TRUNC
    mov ecx, 0644o
    call sys_openat
    test rax, rax
    js .fail_free
    mov r12, rax
    mov rdi, r12
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    call sys_write_all
    push rax
    mov rdi, r12
    call sys_close
    pop rax
    push rax
    mov rdi, [rsp + 8]
    mov rsi, [rsp + 24]
    call mem_free_pages
    pop rax
    test rax, rax
    js .fail
    xor eax, eax
    jmp .ret

.fail_free:
    mov rdi, [rsp]
    mov rsi, [rsp + 16]
    call mem_free_pages
.fail:
    mov rax, -1
.ret:
    add rsp, 32
    pop r12
    pop rbx
    ret

; ============================================================================
; print_stats_stdout()
; ============================================================================
print_stats_stdout:
    push rbx
    lea rbx, [rel g_state]

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_url]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rbx + BS_URL_BUF]
    mov edx, [rbx + BS_URL_LEN]
    call print_str
    mov edi, STDOUT_FD
    lea rsi, [rel str_nl]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_st]
    call print_cstr
    mov edi, STDOUT_FD
    mov esi, [rbx + BS_HTTP_STATUS]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_nl]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_proto]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_proto_h3]
    cmp dword [rbx + BS_USED_H3], 0
    jne .p_proto
    lea rsi, [rel str_proto_h2]
    cmp dword [rbx + BS_USED_H2], 0
    jne .p_proto
    lea rsi, [rel str_proto_h1]
.p_proto:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_tls]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_yes]
    cmp dword [rbx + BS_USED_TLS], 0
    jne .p_tls
    lea rsi, [rel str_stats_no]
.p_tls:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_pq]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_pq_yes]
    cmp dword [rbx + BS_USED_PQ], 0
    jne .p_pq
    lea rsi, [rel str_pq_no]
.p_pq:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_x509]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_x509_ok]
    cmp dword [rbx + BS_CERT_VERIFIED], 0
    jne .p_x509
    lea rsi, [rel str_x509_skip]
.p_x509:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_elf]
    call print_cstr
    mov edi, STDOUT_FD
    mov rsi, [rbx + BS_ELF_SIZE]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_bytes]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_boot]
    call print_cstr
    mov edi, STDOUT_FD
    mov rsi, [rbx + BS_BOOT_US]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_us]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_load]
    call print_cstr
    mov edi, STDOUT_FD
    mov rsi, [rbx + BS_LOAD_US]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_us]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_rss]
    call print_cstr
    mov edi, STDOUT_FD
    mov rsi, [rbx + BS_RSS_KB]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_kb]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_nodes]
    call print_cstr
    mov edi, STDOUT_FD
    mov esi, [rbx + BS_DOC + DOC_NODE_COUNT]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_ncnt]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_ttf]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_ttf_yes]
    cmp dword [rbx + BS_TTF_ACTIVE], 0
    jne .p_ttf
    lea rsi, [rel str_ttf_no]
.p_ttf:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_thr]
    call print_cstr
    mov edi, STDOUT_FD
    mov esi, [rbx + BS_THREAD_COUNT]
    call print_u64
    mov edi, STDOUT_FD
    lea rsi, [rel str_thr_sfx]
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_sbx]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_sbx_yes]
    cmp dword [rbx + BS_SANDBOX_ACTIVE], 0
    jne .p_sbx
    lea rsi, [rel str_sbx_no]
.p_sbx:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_iso]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_iso_yes]
    cmp dword [rbx + BS_ISOLATION_ACTIVE], 0
    jne .p_iso
    lea rsi, [rel str_iso_no]
.p_iso:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_br]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_br_yes]
    cmp dword [rbx + BS_USED_BR], 0
    jne .p_br
    lea rsi, [rel str_br_no]
.p_br:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_cache]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_cache_yes]
    cmp dword [rbx + BS_FROM_CACHE], 0
    jne .p_cache
    lea rsi, [rel str_cache_no]
.p_cache:
    call print_cstr

    mov edi, STDOUT_FD
    lea rsi, [rel str_stats_alsa]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_alsa_yes]
    cmp dword [rbx + BS_ALSA_ACTIVE], 0
    jne .p_alsa
    lea rsi, [rel str_alsa_no]
.p_alsa:
    call print_cstr

    pop rbx
    ret

; ============================================================================
; Shared GUI text field helpers
; ============================================================================
%define TE_DESC_BUF     0
%define TE_DESC_LEN     8
%define TE_DESC_CUR     16
%define TE_DESC_ANC     24
%define TE_DESC_CAP     32
%define TE_DESC_SIZE    40

; gui_get_field(rdi=state, esi=field, rdx=out_desc) -> eax=1 if valid, 0 otherwise
; Fills a 40-byte descriptor with buffer/len/cursor/anchor pointers and capacity,
; lazily initializing <input>/<textarea> storage on the DOM node when needed.
gui_get_field:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    test r13, r13
    jz .fail
    ; clear descriptor
    mov qword [r13 + 0], 0
    mov qword [r13 + 8], 0
    mov qword [r13 + 16], 0
    mov qword [r13 + 24], 0
    mov dword [r13 + 32], 0

    cmp r12d, TE_FIELD_URL
    je .f_url
    cmp r12d, TE_FIELD_FIND
    je .f_find
    cmp r12d, TE_FIELD_INPUT
    je .f_input
    cmp r12d, TE_FIELD_CONSOLE
    je .f_console
    cmp r12d, TE_FIELD_STYLE
    je .f_style
    jmp .fail

.f_url:
    lea rax, [rbx + BS_URL_BUF]
    mov [r13 + TE_DESC_BUF], rax
    lea rax, [rbx + BS_URL_LEN]
    mov [r13 + TE_DESC_LEN], rax
    lea rax, [rbx + BS_URL_CURSOR]
    mov [r13 + TE_DESC_CUR], rax
    lea rax, [rbx + BS_URL_ANCHOR]
    mov [r13 + TE_DESC_ANC], rax
    mov dword [r13 + TE_DESC_CAP], 1022
    jmp .clamp

.f_find:
    lea rax, [rbx + BS_FIND_BUF]
    mov [r13 + TE_DESC_BUF], rax
    lea rax, [rbx + BS_FIND_LEN]
    mov [r13 + TE_DESC_LEN], rax
    lea rax, [rbx + BS_FIND_CURSOR]
    mov [r13 + TE_DESC_CUR], rax
    lea rax, [rbx + BS_FIND_ANCHOR]
    mov [r13 + TE_DESC_ANC], rax
    mov dword [r13 + TE_DESC_CAP], 126
    jmp .clamp

.f_console:
    lea rax, [rbx + BS_CONSOLE_IN]
    mov [r13 + TE_DESC_BUF], rax
    lea rax, [rbx + BS_CONSOLE_IN_LEN]
    mov [r13 + TE_DESC_LEN], rax
    lea rax, [rbx + BS_CONSOLE_CURSOR]
    mov [r13 + TE_DESC_CUR], rax
    lea rax, [rbx + BS_CONSOLE_ANCHOR]
    mov [r13 + TE_DESC_ANC], rax
    mov dword [r13 + TE_DESC_CAP], 254
    jmp .clamp

.f_style:
    lea rax, [rbx + BS_STYLE_EDIT_BUF]
    mov [r13 + TE_DESC_BUF], rax
    lea rax, [rbx + BS_STYLE_EDIT_LEN]
    mov [r13 + TE_DESC_LEN], rax
    lea rax, [rbx + BS_STYLE_CURSOR]
    mov [r13 + TE_DESC_CUR], rax
    lea rax, [rbx + BS_STYLE_ANCHOR]
    mov [r13 + TE_DESC_ANC], rax
    mov dword [r13 + TE_DESC_CAP], 254
    jmp .clamp

.f_input:
    mov r14d, [rbx + BS_FOCUSED_NODE]
    test r14d, r14d
    js .fail
    cmp r14d, [rbx + BS_DOC + DOC_NODE_COUNT]
    jge .fail
    mov rax, [rbx + BS_DOC + DOC_NODES_PTR]
    test rax, rax
    jz .fail
    mov rcx, r14
    shl rcx, 7
    add rax, rcx
    mov r15, rax                ; DomNode*
    cmp qword [r15 + NODE_INPUT_BUF], 0
    jne .in_have_buf
    ; Lazy init: allocate 256 bytes and load text content
    lea rdi, [rbx + BS_DOC + DOC_ARENA]
    mov esi, 256
    call arena_alloc
    test rax, rax
    jz .fail
    mov [r15 + NODE_INPUT_BUF], rax
    lea rdi, [rbx + BS_DOC]
    mov esi, r14d
    mov rdx, rax
    mov ecx, 250
    call dom_get_text_content
    mov [r15 + NODE_INPUT_LEN], eax
    mov [rbx + BS_INPUT_CURSOR], eax
    mov [rbx + BS_INPUT_ANCHOR], eax
.in_have_buf:
    mov rax, [r15 + NODE_INPUT_BUF]
    test rax, rax
    jz .fail
    mov [r13 + TE_DESC_BUF], rax
    lea rax, [r15 + NODE_INPUT_LEN]
    mov [r13 + TE_DESC_LEN], rax
    lea rax, [rbx + BS_INPUT_CURSOR]
    mov [r13 + TE_DESC_CUR], rax
    lea rax, [rbx + BS_INPUT_ANCHOR]
    mov [r13 + TE_DESC_ANC], rax
    mov dword [r13 + TE_DESC_CAP], 250

.clamp:
    mov r8, [r13 + TE_DESC_BUF]
    mov r9, [r13 + TE_DESC_LEN]
    mov eax, [r9]
    test eax, eax
    jns .len_nn
    xor eax, eax
.len_nn:
    mov ecx, [r13 + TE_DESC_CAP]
    cmp eax, ecx
    jbe .len_ok
    mov eax, ecx
.len_ok:
    mov [r9], eax
    mov byte [r8 + rax], 0
    ; align cursor
    mov r10, [r13 + TE_DESC_CUR]
    mov esi, [r10]
    mov rdi, r8
    mov edx, eax
    call te_utf8_align
    mov [r10], eax
    ; align anchor
    mov r10, [r13 + TE_DESC_ANC]
    mov esi, [r10]
    mov rdi, r8
    mov edx, [r13 + 8]
    mov edx, [r9]
    call te_utf8_align
    mov [r10], eax
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_active_field(rdi=state) -> eax = active TE_FIELD_* and stores BS_SEL_FIELD
gui_active_field:
    mov ecx, TE_FIELD_NONE
    cmp dword [rdi + BS_FIND_OPEN], 0
    je .not_find
    mov ecx, TE_FIELD_FIND
    jmp .set
.not_find:
    cmp dword [rdi + BS_DEVTOOLS_OPEN], 0
    je .chk_url
    cmp dword [rdi + BS_DEVTOOLS_TAB], DTAB_CONSOLE
    jne .chk_style
    cmp dword [rdi + BS_CONSOLE_FOCUSED], 0
    je .chk_url
    mov ecx, TE_FIELD_CONSOLE
    jmp .set
.chk_style:
    cmp dword [rdi + BS_DEVTOOLS_TAB], DTAB_ELEMENTS
    jne .chk_url
    cmp dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    je .chk_url
    mov ecx, TE_FIELD_STYLE
    jmp .set
.chk_url:
    cmp dword [rdi + BS_URL_FOCUSED], 0
    je .chk_input
    mov ecx, TE_FIELD_URL
    jmp .set
.chk_input:
    cmp dword [rdi + BS_FOCUSED_NODE], 0
    jl .set
    mov ecx, TE_FIELD_INPUT
.set:
    mov [rdi + BS_SEL_FIELD], ecx
    mov eax, ecx
    ret

; gui_clear_focus(rdi=state)
gui_clear_focus:
    mov dword [rdi + BS_URL_FOCUSED], 0
    mov dword [rdi + BS_FOCUSED_NODE], -1
    mov dword [rdi + BS_CONSOLE_FOCUSED], 0
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    mov dword [rdi + BS_SEL_FIELD], 0
    mov dword [rdi + BS_MOUSE_DRAG_FIELD], 0
    ret

; gui_refresh_url_snap(rdi=state) - snapshot current BS_URL_BUF into g_url_snap
gui_refresh_url_snap:
    push rbx
    sub rsp, 16
    mov rbx, rdi
    mov ecx, [rbx + BS_URL_LEN]
    test ecx, ecx
    jns .len_ok
    xor ecx, ecx
.len_ok:
    cmp ecx, URL_MAX_LEN - 1
    jbe .len_clamped
    mov ecx, URL_MAX_LEN - 1
.len_clamped:
    mov [rsp], ecx
    lea rdi, [rel g_url_snap]
    lea rsi, [rbx + BS_URL_BUF]
    mov edx, ecx
    call mem_copy
    mov ecx, [rsp]
    lea rax, [rel g_url_snap]
    mov byte [rax + rcx], 0
    mov [rel g_url_snap_len], ecx
    add rsp, 16
    pop rbx
    ret

; gui_url_begin_focus(rdi=state) - enter URL focus; snapshot current URL on transition
gui_url_begin_focus:
    push rbx
    mov rbx, rdi
    cmp dword [rbx + BS_URL_FOCUSED], 0
    jne .already
    call gui_refresh_url_snap
    mov dword [rbx + BS_URL_SCROLL_PX], 0
.already:
    mov dword [rbx + BS_FIND_OPEN], 0
    mov dword [rbx + BS_URL_FOCUSED], 1
    mov dword [rbx + BS_FOCUSED_NODE], -1
    mov dword [rbx + BS_CONSOLE_FOCUSED], 0
    mov dword [rbx + BS_STYLE_EDIT_FOCUSED], 0
    mov dword [rbx + BS_SEL_FIELD], TE_FIELD_URL
    mov dword [rbx + BS_MOUSE_DRAG_FIELD], 0
    ; clamp URL length and cursor/anchor
    mov eax, [rbx + BS_URL_LEN]
    test eax, eax
    jns .ul_ok
    xor eax, eax
.ul_ok:
    cmp eax, 1022
    jbe .ul_cl
    mov eax, 1022
.ul_cl:
    mov [rbx + BS_URL_LEN], eax
    mov byte [rbx + BS_URL_BUF + rax], 0
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_CURSOR]
    mov edx, eax
    call te_utf8_align
    mov [rbx + BS_URL_CURSOR], eax
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_ANCHOR]
    mov edx, [rbx + BS_URL_LEN]
    call te_utf8_align
    mov [rbx + BS_URL_ANCHOR], eax
    pop rbx
    ret

; gui_url_restore_unfocus(rdi=state) - restore snap URL and clear URL focus
gui_url_restore_unfocus:
    push rbx
    sub rsp, 16
    mov rbx, rdi
    mov ecx, [rel g_url_snap_len]
    test ecx, ecx
    jns .l_ok
    xor ecx, ecx
.l_ok:
    cmp ecx, URL_MAX_LEN - 1
    jbe .l_cl
    mov ecx, URL_MAX_LEN - 1
.l_cl:
    mov [rsp], ecx
    lea rdi, [rbx + BS_URL_BUF]
    lea rsi, [rel g_url_snap]
    mov edx, ecx
    call mem_copy
    mov ecx, [rsp]
    mov [rbx + BS_URL_LEN], ecx
    mov byte [rbx + BS_URL_BUF + rcx], 0
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_CURSOR]
    mov edx, ecx
    call te_utf8_align
    mov [rbx + BS_URL_CURSOR], eax
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_ANCHOR]
    mov edx, [rbx + BS_URL_LEN]
    call te_utf8_align
    mov [rbx + BS_URL_ANCHOR], eax
    mov dword [rbx + BS_URL_FOCUSED], 0
    mov dword [rbx + BS_SEL_FIELD], 0
    mov dword [rbx + BS_MOUSE_DRAG_FIELD], 0
    mov dword [rbx + BS_URL_SCROLL_PX], 0
    add rsp, 16
    pop rbx
    ret

; gui_on_navigate(rdi=state) - reset editing focus/cursors and snapshot current URL
gui_on_navigate:
    push rbx
    mov rbx, rdi
    mov rdi, rbx
    call gui_clear_focus
    mov eax, [rbx + BS_URL_LEN]
    test eax, eax
    jns .n_l_ok
    xor eax, eax
.n_l_ok:
    cmp eax, URL_MAX_LEN - 1
    jbe .n_l_cl
    mov eax, URL_MAX_LEN - 1
.n_l_cl:
    mov [rbx + BS_URL_LEN], eax
    mov byte [rbx + BS_URL_BUF + rax], 0
    mov dword [rbx + BS_URL_CURSOR], 0
    mov dword [rbx + BS_URL_ANCHOR], 0
    mov dword [rbx + BS_URL_SCROLL_PX], 0
    mov dword [rbx + BS_INP_SCROLL_PX], 0
    mov dword [rbx + BS_FIND_MATCH_IDX], 0
    mov rdi, rbx
    call gui_refresh_url_snap
    mov rdi, rbx
    call gui_active_field
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    pop rbx
    ret

; gui_field_geom(rdi=state, esi=field, rdx=out16)
; out16: [0]=text_x [4]=text_y [8]=scroll_px [12]=avail_w
; Computes current field text geometry from state/layout. Returns eax=1 ok.
gui_field_geom:
    push rbx
    push r12
    push r13
    sub rsp, 16
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    test r13, r13
    jz .fail

    cmp r12d, TE_FIELD_URL
    je .g_url
    cmp r12d, TE_FIELD_FIND
    je .g_find
    cmp r12d, TE_FIELD_INPUT
    je .g_input
    cmp r12d, TE_FIELD_CONSOLE
    je .g_console
    cmp r12d, TE_FIELD_STYLE
    je .g_style
    jmp .fail

.g_url:
    mov eax, [rbx + BS_FB + FB_WIDTH]
    sub eax, 156
    cmp eax, 64
    jge .gu_w_ok
    mov eax, 64
.gu_w_ok:
    mov ecx, 100                ; normal text start
    cmp dword [rbx + BS_USED_TLS], 0
    je .gu_tx_ok
    mov ecx, 136                ; unverified badge
    cmp dword [rbx + BS_CERT_VERIFIED], 0
    je .gu_tx_ok
    mov ecx, 158                ; verified X.509 badge
.gu_tx_ok:
    mov [r13 + 0], ecx
    mov dword [r13 + 4], 44
    mov edx, [rbx + BS_URL_SCROLL_PX]
    mov [r13 + 8], edx
    add eax, 86
    sub eax, ecx
    sub eax, 14
    cmp eax, 16
    jge .gu_av_ok
    mov eax, 16
.gu_av_ok:
    mov [r13 + 12], eax
    jmp .ok

.g_find:
    mov eax, [rbx + BS_FB + FB_WIDTH]
    sub eax, 338
    cmp eax, 12
    jge .gf_bx_ok
    mov eax, 12
.gf_bx_ok:
    add eax, 54
    mov [r13 + 0], eax
    mov dword [r13 + 4], CHROME_HEADER_H + 19
    mov eax, [rbx + BS_FIND_SCROLL_PX]
    mov [r13 + 8], eax
    mov dword [r13 + 12], 180
    jmp .ok

.g_input:
    mov eax, [rbx + BS_FOCUSED_NODE]
    test eax, eax
    js .fail
    mov rdi, rbx
    mov esi, eax
    mov edx, LKIND_INPUT
    mov rcx, rsp
    call layout_item_geom
    test eax, eax
    jz .fail
    mov eax, [rsp + 0]          ; item doc x
    add eax, 10
    mov [r13 + 0], eax
    mov eax, [rsp + 4]          ; item doc y
    sub eax, [rbx + BS_SCROLL_Y]
    add eax, CHROME_HEADER_H
    mov ecx, [rsp + 12]         ; item h
    cmp ecx, 50
    jge .gi_top
    sub ecx, 16
    sar ecx, 1
    cmp ecx, 3
    jge .gi_yoff_ok
    mov ecx, 3
    jmp .gi_yoff_ok
.gi_top:
    mov ecx, 8
.gi_yoff_ok:
    add eax, ecx
    mov [r13 + 4], eax
    mov eax, [rbx + BS_INP_SCROLL_PX]
    mov [r13 + 8], eax
    mov eax, [rsp + 8]          ; item w
    sub eax, 20
    cmp eax, 16
    jge .gi_av_ok
    mov eax, 16
.gi_av_ok:
    mov [r13 + 12], eax
    jmp .ok

.g_console:
    mov eax, [rbx + BS_FB + FB_HEIGHT]
    sub eax, CHROME_BOT_H + DEVTOOLS_H
    cmp eax, CHROME_HEADER_H
    jge .gc_y0_ok
    mov eax, CHROME_HEADER_H
.gc_y0_ok:
    add eax, DEVTOOLS_H - 24
    mov [r13 + 4], eax
    mov dword [r13 + 0], 28
    mov eax, [rbx + BS_CONSOLE_SCROLL_PX]
    mov [r13 + 8], eax
    mov eax, [rbx + BS_FB + FB_WIDTH]
    sub eax, 44
    cmp eax, 16
    jge .gc_av_ok
    mov eax, 16
.gc_av_ok:
    mov [r13 + 12], eax
    jmp .ok

.g_style:
    mov eax, [rbx + BS_FB + FB_WIDTH]
    imul eax, 3
    xor edx, edx
    mov ecx, 5
    div ecx
    cmp eax, 260
    jge .gs_sx_ok
    mov eax, 260
.gs_sx_ok:
    mov ecx, eax                ; split_x
    mov edx, [rbx + BS_FB + FB_WIDTH]
    sub edx, ecx
    sub edx, 20                 ; box_w
    cmp edx, 40
    jl .fail
    lea eax, [ecx + 26]
    mov [r13 + 0], eax
    mov eax, [rbx + BS_FB + FB_HEIGHT]
    sub eax, CHROME_BOT_H + DEVTOOLS_H
    cmp eax, CHROME_HEADER_H
    jge .gs_y0_ok
    mov eax, CHROME_HEADER_H
.gs_y0_ok:
    add eax, DEVTOOLS_H - 32
    mov [r13 + 4], eax
    mov eax, [rbx + BS_STYLE_SCROLL_PX]
    mov [r13 + 8], eax
    sub edx, 16
    cmp edx, 16
    jge .gs_av_ok
    mov edx, 16
.gs_av_ok:
    mov [r13 + 12], edx
    jmp .ok

.ok:
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_store_geom(rdi=state, esi=field) - persist computed geometry into BS_* block
gui_field_store_geom:
    push rbx
    push r12
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_field_geom
    test eax, eax
    jz .done
    cmp r12d, TE_FIELD_URL
    je .st_url
    cmp r12d, TE_FIELD_FIND
    je .st_find
    cmp r12d, TE_FIELD_INPUT
    je .st_inp
    cmp r12d, TE_FIELD_CONSOLE
    je .st_con
    cmp r12d, TE_FIELD_STYLE
    je .st_sty
    jmp .done
.st_url:
    lea rdx, [rbx + BS_URL_TEXT_X]
    jmp .copy
.st_find:
    lea rdx, [rbx + BS_FIND_TEXT_X]
    jmp .copy
.st_inp:
    lea rdx, [rbx + BS_INP_TEXT_X]
    jmp .copy
.st_con:
    lea rdx, [rbx + BS_CONSOLE_TEXT_X]
    jmp .copy
.st_sty:
    lea rdx, [rbx + BS_STYLE_TEXT_X]
.copy:
    mov eax, [rsp + 0]
    mov [rdx + 0], eax
    mov eax, [rsp + 4]
    mov [rdx + 4], eax
    mov eax, [rsp + 8]
    mov [rdx + 8], eax
    mov eax, [rsp + 12]
    mov [rdx + 12], eax
.done:
    add rsp, 24
    pop r12
    pop rbx
    ret

; gui_x_to_offset(rdi=buf, esi=len, edx=rel_px, ecx=flags) -> eax byte offset
; Chooses nearest UTF-8 code-point boundary to rel_px.
gui_x_to_offset:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    test r12d, r12d
    jle .zero
    test r13d, r13d
    jle .zero
    mov dword [rsp + 0], 0      ; best offset
    mov dword [rsp + 4], 0      ; best width
.loop:
    mov rdi, rbx
    mov esi, [rsp + 0]
    mov edx, r12d
    call te_utf8_next
    cmp eax, [rsp + 0]
    jle .ret_best
    mov [rsp + 8], eax          ; next offset
    mov rdi, rbx
    mov esi, eax
    mov edx, r14d
    call fb_measure_text
    mov [rsp + 12], eax         ; next width
    mov ecx, [rsp + 4]
    mov edx, eax
    sub edx, ecx
    sar edx, 1
    add ecx, edx                ; midpoint
    cmp r13d, ecx
    jl .ret_best
    mov eax, [rsp + 8]
    mov [rsp + 0], eax
    mov ecx, [rsp + 12]
    mov [rsp + 4], ecx
    cmp eax, r12d
    jl .loop
    mov eax, r12d
    jmp .out
.ret_best:
    mov eax, [rsp + 0]
    jmp .out
.zero:
    xor eax, eax
.out:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_click_count(rdi=state, esi=x, edx=y, ecx=field) -> eax count 1..3
gui_click_count:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    call sys_now_us
    mov r15, rax                ; now
    mov r8d, 1                  ; default count
    cmp dword [rbx + BS_LAST_CLICK_FIELD], r14d
    jne .store
    mov rax, r15
    sub rax, [rbx + BS_LAST_CLICK_US]
    cmp rax, 500000
    jg .store
    mov eax, r12d
    sub eax, [rbx + BS_LAST_CLICK_X]
    mov edx, eax
    cmp edx, 0
    jge .dx_ok
    neg edx
.dx_ok:
    cmp edx, 4
    jg .store
    mov eax, r13d
    sub eax, [rbx + BS_LAST_CLICK_Y]
    mov edx, eax
    cmp edx, 0
    jge .dy_ok
    neg edx
.dy_ok:
    cmp edx, 4
    jg .store
    mov r8d, [rbx + BS_CLICK_COUNT]
    inc r8d
    cmp r8d, 3
    jle .store
    mov r8d, 3
.store:
    mov [rbx + BS_LAST_CLICK_US], r15
    mov [rbx + BS_LAST_CLICK_X], r12d
    mov [rbx + BS_LAST_CLICK_Y], r13d
    mov [rbx + BS_LAST_CLICK_FIELD], r14d
    mov [rbx + BS_CLICK_COUNT], r8d
    mov eax, r8d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_delete(rdi=state, esi=field, edx=kind) -> eax=1 if changed
; kind: 0=backspace, 1=delete, 2=word backspace, 3=word delete
gui_field_delete:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov r14, [rsp + TE_DESC_BUF]
    mov r15, [rsp + TE_DESC_LEN]
    mov rax, [rsp + TE_DESC_CUR]
    mov edx, [rax]
    mov rax, [rsp + TE_DESC_ANC]
    mov ecx, [rax]
    cmp edx, ecx
    jne .has_sel
    mov [rsp + 44], edx         ; remember cursor (te_word_* clobbers edx)
    ; no selection: validate operation can change text
    cmp r13d, 0
    je .chk_bs
    cmp r13d, 1
    je .chk_del
    cmp r13d, 2
    je .chk_wbs
    ; word delete right
    mov rdi, r14
    mov esi, [r15]
    mov edx, [rsp + 44]
    call te_word_right
    cmp eax, [rsp + 44]
    je .fail
    mov [rsp + 40], eax
    jmp .do_record
.chk_wbs:
    mov rdi, r14
    mov esi, [r15]
    mov edx, [rsp + 44]
    call te_word_left
    cmp eax, [rsp + 44]
    je .fail
    mov [rsp + 40], eax
    jmp .do_record
.chk_bs:
    test edx, edx
    jle .fail
    jmp .do_record
.chk_del:
    cmp edx, [r15]
    jge .fail
    jmp .do_record
.has_sel:
    mov dword [rsp + 40], -1    ; selection path marker

.do_record:
    mov edi, r12d
    mov rsi, r14
    mov edx, [r15]
    mov rax, [rsp + TE_DESC_CUR]
    mov ecx, [rax]
    mov rax, [rsp + TE_DESC_ANC]
    mov r8d, [rax]
    call te_hist_record

    cmp dword [rsp + 40], -1
    jne .not_plain_sel
    mov rdi, r14
    mov rsi, r15
    mov rdx, [rsp + TE_DESC_CUR]
    mov rcx, [rsp + TE_DESC_ANC]
    call te_delete_sel
    jmp .after_op
.not_plain_sel:
    cmp r13d, 0
    je .do_bs
    cmp r13d, 1
    je .do_del
    ; word op: anchor = target stored in [rsp+40], then delete selection range
    mov rax, [rsp + TE_DESC_ANC]
    mov ecx, [rsp + 40]
    mov [rax], ecx
    mov rdi, r14
    mov rsi, r15
    mov rdx, [rsp + TE_DESC_CUR]
    mov rcx, [rsp + TE_DESC_ANC]
    call te_delete_sel
    jmp .after_op
.do_bs:
    mov rdi, r14
    mov rsi, r15
    mov rdx, [rsp + TE_DESC_CUR]
    mov rcx, [rsp + TE_DESC_ANC]
    call te_backspace
    jmp .after_op
.do_del:
    mov rdi, r14
    mov rsi, r15
    mov rdx, [rsp + TE_DESC_CUR]
    mov rcx, [rsp + TE_DESC_ANC]
    call te_delete
.after_op:
    test eax, eax
    jz .fail
    mov rdi, rbx
    mov esi, r12d
    call gui_field_changed
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_undo_redo(rdi=state, esi=field, edx=redo) -> eax=1 if applied
gui_field_undo_redo:
    push rbx
    push r12
    push r13
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov edi, r12d
    mov rsi, [rsp + TE_DESC_BUF]
    mov rdx, [rsp + TE_DESC_LEN]
    mov rcx, [rsp + TE_DESC_CUR]
    mov r8, [rsp + TE_DESC_ANC]
    mov r9d, [rsp + TE_DESC_CAP]
    test r13d, r13d
    jnz .do_redo
    call te_hist_undo
    jmp .after
.do_redo:
    call te_hist_redo
.after:
    test eax, eax
    js .fail
    mov rdi, rbx
    mov esi, r12d
    call gui_field_changed
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_select_all(rdi=state, esi=field) -> eax=1
gui_field_select_all:
    push rbx
    push r12
    sub rsp, 56
    mov rbx, rdi
    mov r12d, esi
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov rax, [rsp + TE_DESC_ANC]
    mov dword [rax], 0
    mov rax, [rsp + TE_DESC_LEN]
    mov ecx, [rax]
    mov rax, [rsp + TE_DESC_CUR]
    mov [rax], ecx
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 56
    pop r12
    pop rbx
    ret

; gui_field_changed(rdi=state, esi=field) - post-edit notifications
gui_field_changed:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12d, esi
    cmp r12d, TE_FIELD_FIND
    jne .not_find
    mov dword [rbx + BS_FIND_MATCH_IDX], 0
.not_find:
    cmp r12d, TE_FIELD_INPUT
    jne .not_input
    mov rdi, rbx
    call layout_build
.not_input:
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    add rsp, 8
    pop r12
    pop rbx
    ret

; gui_field_copy(rdi=state, esi=field, edx=cut) -> eax=1 if copied
; No selection is a strict no-op (does not touch clipboard).
gui_field_copy:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov r14, [rsp + TE_DESC_BUF]
    mov r15, [rsp + TE_DESC_LEN]
    mov rax, [rsp + TE_DESC_CUR]
    mov edx, [rax]
    mov rax, [rsp + TE_DESC_ANC]
    mov ecx, [rax]
    cmp edx, ecx
    je .fail
    cmp edx, ecx
    jge .cur_ge
    mov [rsp + 40], edx
    mov [rsp + 44], ecx
    jmp .range_ok
.cur_ge:
    mov [rsp + 40], ecx
    mov [rsp + 44], edx
.range_ok:
    mov edi, [rsp + 40]
    lea rdi, [r14 + rdi]
    mov esi, [rsp + 44]
    sub esi, [rsp + 40]
    call clipboard_set_text
    test r13d, r13d
    jz .success
    mov edi, r12d
    mov rsi, r14
    mov edx, [r15]
    mov rax, [rsp + TE_DESC_CUR]
    mov ecx, [rax]
    mov rax, [rsp + TE_DESC_ANC]
    mov r8d, [rax]
    call te_hist_record
    mov rdi, r14
    mov rsi, r15
    mov rdx, [rsp + TE_DESC_CUR]
    mov rcx, [rsp + TE_DESC_ANC]
    call te_delete_sel
    mov rdi, rbx
    mov esi, r12d
    call gui_field_changed
.success:
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_insert_bytes(rdi=state, esi=field, rdx=src, ecx=len) -> eax=1
gui_field_insert_bytes:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14d, ecx
    test r13, r13
    jz .fail
    test r14d, r14d
    jle .fail
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov r15, [rsp + TE_DESC_BUF]
    mov edi, r12d
    mov rsi, r15
    mov rax, [rsp + TE_DESC_LEN]
    mov edx, [rax]
    mov rax, [rsp + TE_DESC_CUR]
    mov ecx, [rax]
    mov rax, [rsp + TE_DESC_ANC]
    mov r8d, [rax]
    call te_hist_record
    mov rdi, r15
    mov rsi, [rsp + TE_DESC_LEN]
    mov rdx, [rsp + TE_DESC_CUR]
    mov rcx, [rsp + TE_DESC_ANC]
    mov r8, r13
    mov r9d, r14d
    mov r10d, [rsp + TE_DESC_CAP]
    sub rsp, 16
    mov [rsp], r10d
    call te_insert_text
    add rsp, 16
    mov rdi, rbx
    mov esi, r12d
    call gui_field_changed
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_insert_byte(rdi=state, esi=field, edx=byte) -> eax=1
gui_field_insert_byte:
    mov [rel g_gui_ins_buf], dl
    lea rdx, [rel g_gui_ins_buf]
    mov ecx, 1
    jmp gui_field_insert_bytes

; gui_field_paste(rdi=state, esi=field, edx=which) -> eax=1 if inserted
gui_field_paste:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov edi, r13d
    lea rsi, [rel g_gui_clip_tmp]
    mov edx, 16383
    call clipboard_get
    test eax, eax
    jle .fail
    mov r14d, eax
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel g_gui_clip_tmp]
    mov ecx, r14d
    call gui_field_insert_bytes
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_move_key(rdi=state, esi=field, edx=key, ecx=mods) -> eax=1
gui_field_move_key:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov rdi, [rsp + TE_DESC_BUF]
    mov rsi, [rsp + TE_DESC_LEN]
    mov esi, [rsi]              ; len
    mov rax, [rsp + TE_DESC_CUR]
    mov edx, [rax]              ; cur
    mov r8, [rsp + TE_DESC_ANC]
    mov ecx, [r8]               ; anc

    cmp r13d, UIKEY_HOME
    je .home
    cmp r13d, UIKEY_END
    je .end

    test r14d, MOD_SHIFT
    jnz .keep_anchor
    ; no shift: collapse selection on plain left/right
    cmp edx, ecx
    je .keep_anchor
    cmp r13d, UIKEY_LEFT
    jne .no_shift_collapse_right
    cmp edx, ecx
    jle .keep_anchor
    mov edx, ecx
    jmp .keep_anchor
.no_shift_collapse_right:
    cmp edx, ecx
    jge .keep_anchor
    mov edx, ecx
.keep_anchor:
    cmp r13d, UIKEY_LEFT
    je .left
    ; RIGHT
    test r14d, MOD_CTRL
    jz .right_plain
    ; te_word_right(buf,len,pos)
    mov edx, edx
    mov rdi, [rsp + TE_DESC_BUF]
    mov rsi, [rsp + TE_DESC_LEN]
    mov esi, [rsi]
    ; pos in edx already? reload from cursor ptr to be safe
    mov rax, [rsp + TE_DESC_CUR]
    mov edx, [rax]
    call te_word_right
    jmp .have_new
.right_plain:
    mov rdi, [rsp + TE_DESC_BUF]
    mov esi, edx
    mov rdx, [rsp + TE_DESC_LEN]
    mov edx, [rdx]
    call te_utf8_next
    jmp .have_new
.left:
    test r14d, MOD_CTRL
    jz .left_plain
    mov rdi, [rsp + TE_DESC_BUF]
    mov rsi, [rsp + TE_DESC_LEN]
    mov esi, [rsi]
    mov rax, [rsp + TE_DESC_CUR]
    mov edx, [rax]
    call te_word_left
    jmp .have_new
.left_plain:
    mov rdi, [rsp + TE_DESC_BUF]
    mov rax, [rsp + TE_DESC_CUR]
    mov esi, [rax]
    call te_utf8_prev
    jmp .have_new
.home:
    xor eax, eax
    jmp .have_new
.end:
    mov rax, [rsp + TE_DESC_LEN]
    mov eax, [rax]
.have_new:
    mov r15d, eax
    mov rax, [rsp + TE_DESC_CUR]
    mov [rax], r15d
    test r14d, MOD_SHIFT
    jnz .no_anchor
    mov rax, [rsp + TE_DESC_ANC]
    mov [rax], r15d
.no_anchor:
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_insert_lf(rdi=state, esi=field) -> eax=1 if changed
; Raw LF insertion (used by <textarea> Enter), preserves multi-line content.
gui_field_insert_lf:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov r13, [rsp + TE_DESC_BUF]
    mov r14, [rsp + TE_DESC_LEN]
    mov rax, [rsp + TE_DESC_CUR]
    mov ecx, [rax]
    mov rax, [rsp + TE_DESC_ANC]
    mov edx, [rax]
    cmp ecx, edx
    jne .can_change
    mov eax, [r14]
    cmp eax, [rsp + TE_DESC_CAP]
    jae .fail
.can_change:
    ; record undo
    mov edi, r12d
    mov rsi, r13
    mov edx, [r14]
    mov rax, [rsp + TE_DESC_CUR]
    mov ecx, [rax]
    mov rax, [rsp + TE_DESC_ANC]
    mov r8d, [rax]
    call te_hist_record
    ; delete selection if any
    mov rdi, r13
    mov rsi, r14
    mov rdx, [rsp + TE_DESC_CUR]
    mov rcx, [rsp + TE_DESC_ANC]
    call te_delete_sel
    mov rax, [rsp + TE_DESC_LEN]
    mov ecx, [rax]              ; len
    cmp ecx, [rsp + TE_DESC_CAP]
    jae .after
    mov r8, [rsp + TE_DESC_CUR]
    mov edx, [r8]               ; cursor
    ; shift [cursor..len) right by 1, backwards
    mov r9d, ecx
    dec r9d                     ; src = len-1
.shift:
    cmp r9d, edx
    jl .ins
    mov r10b, [r13 + r9]
    mov [r13 + r9 + 1], r10b
    dec r9d
    jmp .shift
.ins:
    mov byte [r13 + rdx], 10
    inc ecx
    mov [rax], ecx
    mov byte [r13 + rcx], 0
    inc edx
    mov [r8], edx
    mov r9, [rsp + TE_DESC_ANC]
    mov [r9], edx
.after:
    mov rdi, rbx
    mov esi, r12d
    call gui_field_changed
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_handle_key(rdi=state, esi=key, edx=mods) -> eax=1 if consumed
gui_field_handle_key:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi               ; key
    mov r13d, edx               ; mods
    mov rdi, rbx
    call gui_active_field
    test eax, eax
    jz .not_handled
    mov r14d, eax               ; field

    ; ---- Escape ----
    cmp r12d, UIKEY_ESCAPE
    jne .chk_enter
    cmp r14d, TE_FIELD_FIND
    je .esc_find
    cmp r14d, TE_FIELD_URL
    je .esc_url
    cmp r14d, TE_FIELD_INPUT
    je .esc_input
    ; Console/Style: delegate to devtools
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call devtools_handle_key
    mov dword [rbx + BS_MOUSE_DRAG_FIELD], 0
    mov rdi, rbx
    call gui_active_field
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    jmp .handled
.esc_find:
    mov dword [rbx + BS_FIND_OPEN], 0
    mov dword [rbx + BS_SEL_FIELD], 0
    mov dword [rbx + BS_MOUSE_DRAG_FIELD], 0
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    jmp .handled
.esc_url:
    mov rdi, rbx
    call gui_url_restore_unfocus
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    jmp .handled
.esc_input:
    mov rdi, rbx
    call gui_clear_focus
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    jmp .handled

    ; ---- Enter ----
.chk_enter:
    cmp r12d, UIKEY_ENTER
    jne .chk_updown
    cmp r14d, TE_FIELD_FIND
    je .enter_find
    cmp r14d, TE_FIELD_URL
    je .enter_url
    cmp r14d, TE_FIELD_INPUT
    je .enter_input
    ; Console/Style: delegate to devtools
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call devtools_handle_key
    test eax, eax
    jz .not_handled
    cmp r14d, TE_FIELD_CONSOLE
    jne .enter_dev_ok
    mov dword [rbx + BS_CONSOLE_CURSOR], 0
    mov dword [rbx + BS_CONSOLE_ANCHOR], 0
.enter_dev_ok:
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    jmp .handled
.enter_find:
    mov edx, [rbx + BS_FIND_MATCH_CNT]
    test edx, edx
    jz .handled
    mov r8d, [rbx + BS_FIND_MATCH_IDX]
    test r13d, MOD_SHIFT
    jnz .enter_find_prev
    inc r8d
    cmp r8d, edx
    jb .enter_find_set
    xor r8d, r8d
    jmp .enter_find_set
.enter_find_prev:
    dec r8d
    jns .enter_find_set
    lea r8d, [edx - 1]
.enter_find_set:
    mov [rbx + BS_FIND_MATCH_IDX], r8d
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    jmp .handled
.enter_url:
    sub rsp, URL_MAX_LEN
    lea rdi, [rbx + BS_URL_BUF]
    mov rsi, rsp
    call normalize_input_url
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, rax
    call browser_navigate
    add rsp, URL_MAX_LEN
    mov dword [rbx + BS_URL_FOCUSED], 0
    mov dword [rbx + BS_SEL_FIELD], 0
    mov dword [rbx + BS_MOUSE_DRAG_FIELD], 0
    mov rdi, rbx
    call gui_refresh_url_snap
    ; clamp URL cursor/anchor to navigation result
    mov eax, [rbx + BS_URL_LEN]
    test eax, eax
    jns .eur_l_ok
    xor eax, eax
.eur_l_ok:
    cmp eax, 1022
    jbe .eur_l_cl
    mov eax, 1022
.eur_l_cl:
    mov [rbx + BS_URL_LEN], eax
    mov byte [rbx + BS_URL_BUF + rax], 0
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_CURSOR]
    mov edx, eax
    call te_utf8_align
    mov [rbx + BS_URL_CURSOR], eax
    lea rdi, [rbx + BS_URL_BUF]
    mov esi, [rbx + BS_URL_ANCHOR]
    mov edx, [rbx + BS_URL_LEN]
    call te_utf8_align
    mov [rbx + BS_URL_ANCHOR], eax
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    jmp .handled
.enter_input:
    mov eax, [rbx + BS_FOCUSED_NODE]
    test eax, eax
    js .handled
    mov rdx, rax
    shl rdx, 7
    add rdx, [rbx + BS_DOC + DOC_NODES_PTR]
    cmp dword [rdx + NODE_TAG_ID], TAG_TEXTAREA
    jne .enter_input_submit
    mov rdi, rbx
    mov esi, TE_FIELD_INPUT
    call gui_field_insert_lf
    jmp .handled
.enter_input_submit:
    mov rdi, rbx
    mov esi, [rbx + BS_FOCUSED_NODE]
    call browser_submit_form
    jmp .handled

    ; ---- Up / Down ----
.chk_updown:
    cmp r12d, UIKEY_UP
    je .do_updown
    cmp r12d, UIKEY_DOWN
    je .do_updown
    cmp r12d, UIKEY_LEFT
    je .do_move
    cmp r12d, UIKEY_RIGHT
    je .do_move
    cmp r12d, UIKEY_HOME
    je .do_move
    cmp r12d, UIKEY_END
    je .do_move
    cmp r12d, UIKEY_BACKSPACE
    je .do_backspace
    cmp r12d, UIKEY_DELETE
    je .do_delete
    cmp r12d, UIKEY_INSERT
    je .do_insert
    jmp .chk_ctrl

.do_move:
    mov rdi, rbx
    mov esi, r14d
    mov edx, r12d
    mov ecx, r13d
    call gui_field_move_key
    jmp .handled

.do_updown:
    cmp r14d, TE_FIELD_CONSOLE
    jne .handled
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call devtools_handle_key
    jmp .handled

.do_backspace:
    xor edx, edx
    test r13d, MOD_CTRL
    jz .bs_go
    mov edx, 2
.bs_go:
    mov rdi, rbx
    mov esi, r14d
    call gui_field_delete
    jmp .handled

.do_delete:
    mov edx, 1
    test r13d, MOD_CTRL
    jz .del_go
    mov edx, 3
.del_go:
    mov rdi, rbx
    mov esi, r14d
    call gui_field_delete
    jmp .handled

.do_insert:
    test r13d, MOD_SHIFT
    jz .ins_chk_ctrl
    mov rdi, rbx
    mov esi, r14d
    xor edx, edx
    call gui_field_paste
    jmp .handled
.ins_chk_ctrl:
    test r13d, MOD_CTRL
    jz .not_handled
    mov rdi, rbx
    mov esi, r14d
    xor edx, edx
    call gui_field_copy
    jmp .handled

.chk_ctrl:
    test r13d, MOD_CTRL
    jz .chk_printable
    mov eax, r12d
    cmp al, 'A'
    jb .ctrl_norm_ok
    cmp al, 'Z'
    ja .ctrl_norm_ok
    or al, 0x20
.ctrl_norm_ok:
    cmp al, 'a'
    je .ctrl_a
    cmp al, 'c'
    je .ctrl_c
    cmp al, 'x'
    je .ctrl_x
    cmp al, 'v'
    je .ctrl_v
    cmp al, 'z'
    je .ctrl_z
    cmp al, 'y'
    je .ctrl_y
    jmp .not_handled
.ctrl_a:
    mov rdi, rbx
    mov esi, r14d
    call gui_field_select_all
    jmp .handled
.ctrl_c:
    mov rdi, rbx
    mov esi, r14d
    xor edx, edx
    call gui_field_copy
    jmp .handled
.ctrl_x:
    mov rdi, rbx
    mov esi, r14d
    mov edx, 1
    call gui_field_copy
    jmp .handled
.ctrl_v:
    mov rdi, rbx
    mov esi, r14d
    xor edx, edx
    call gui_field_paste
    jmp .handled
.ctrl_z:
    mov rdi, rbx
    mov esi, r14d
    xor edx, edx
    test r13d, MOD_SHIFT
    jz .ctrl_z_go
    mov edx, 1
.ctrl_z_go:
    call gui_field_undo_redo
    jmp .handled
.ctrl_y:
    mov rdi, rbx
    mov esi, r14d
    mov edx, 1
    call gui_field_undo_redo
    jmp .handled

.chk_printable:
    cmp r12d, 32
    jl .not_handled
    cmp r12d, 126
    jg .not_handled
    mov rdi, rbx
    mov esi, r14d
    mov edx, r12d
    call gui_field_insert_byte
    jmp .handled

.handled:
    mov eax, 1
    jmp .out
.not_handled:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_offset_at(rdi=state, esi=field, edx=mouse_x) -> eax byte offset
gui_field_offset_at:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    ; descriptor at rsp+0 (40 bytes), geom at rsp+40 (16 bytes)
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .zero
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 40]
    call gui_field_geom
    test eax, eax
    jz .zero
    mov rdi, [rsp + TE_DESC_BUF]
    mov rax, [rsp + TE_DESC_LEN]
    mov esi, [rax]
    mov edx, r13d
    sub edx, [rsp + 40]         ; mouse_x - text_x
    add edx, [rsp + 48]         ; + scroll_px
    xor ecx, ecx
    cmp r12d, TE_FIELD_CONSOLE
    je .mono
    cmp r12d, TE_FIELD_STYLE
    jne .flags_ok
.mono:
    mov ecx, LFLAG_MONO
.flags_ok:
    call gui_x_to_offset
    jmp .out
.zero:
    xor eax, eax
.out:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_click(rdi=state, esi=field, edx=x, ecx=y) -> eax click count
; Applies caret/word/all selection, stores geometry and starts drag for field.
gui_field_click:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    mov rdi, rbx
    mov esi, r12d
    call gui_field_store_geom
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call gui_field_offset_at
    mov [rsp + 44], eax         ; offset
    mov rdi, rbx
    mov esi, r13d
    mov edx, r14d
    mov ecx, r12d
    call gui_click_count
    mov [rsp + 40], eax         ; count
    cmp eax, 2
    je .double
    jae .triple
    ; single click: caret only
    mov rax, [rsp + TE_DESC_CUR]
    mov ecx, [rsp + 44]
    mov [rax], ecx
    mov rax, [rsp + TE_DESC_ANC]
    mov [rax], ecx
    jmp .done_sel
.double:
    mov rdi, [rsp + TE_DESC_BUF]
    mov rax, [rsp + TE_DESC_LEN]
    mov esi, [rax]
    mov edx, [rsp + 44]
    call te_word_left
    mov r15d, eax               ; start
    mov rdi, [rsp + TE_DESC_BUF]
    mov rax, [rsp + TE_DESC_LEN]
    mov esi, [rax]
    mov edx, r15d
    call te_word_right          ; end
    mov rcx, [rsp + TE_DESC_ANC]
    mov [rcx], r15d
    mov rcx, [rsp + TE_DESC_CUR]
    mov [rcx], eax
    jmp .done_sel
.triple:
    mov rax, [rsp + TE_DESC_ANC]
    mov dword [rax], 0
    mov rax, [rsp + TE_DESC_LEN]
    mov ecx, [rax]
    mov rax, [rsp + TE_DESC_CUR]
    mov [rax], ecx
.done_sel:
    mov [rbx + BS_SEL_FIELD], r12d
    mov [rbx + BS_MOUSE_DRAG_FIELD], r12d
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    mov eax, [rsp + 40]
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_field_drag_to(rdi=state, esi=field, edx=mouse_x)
gui_field_drag_to:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call gui_field_offset_at
    mov r15d, eax
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .done
    mov rax, [rsp + TE_DESC_CUR]
    mov [rax], r15d
    mov dword [rbx + BS_NEEDS_REPAINT], 1
.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; gui_publish_primary(rdi=state, esi=field) -> eax=1 if selection published
gui_publish_primary:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    mov rbx, rdi
    mov r12d, esi
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call gui_get_field
    test eax, eax
    jz .fail
    mov rax, [rsp + TE_DESC_CUR]
    mov edx, [rax]
    mov rax, [rsp + TE_DESC_ANC]
    mov ecx, [rax]
    cmp edx, ecx
    je .fail
    cmp edx, ecx
    jge .ge
    mov [rsp + 40], edx
    mov [rsp + 44], ecx
    jmp .go
.ge:
    mov [rsp + 40], ecx
    mov [rsp + 44], edx
.go:
    mov rsi, [rsp + TE_DESC_BUF]
    mov eax, [rsp + 40]
    add rsi, rax
    mov edx, [rsp + 44]
    sub edx, [rsp + 40]
    mov edi, 1                  ; PRIMARY
    call clipboard_set
    mov eax, 1
    jmp .out
.fail:
    xor eax, eax
.out:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
