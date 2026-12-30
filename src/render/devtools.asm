; src/render/devtools.asm - Built-In F12 Split-Pane DevTools Drawer
; Elements DOM Inspector, Network Timing Waterfall & Interactive JS Console REPL
; Zero libc, zero external libraries. Pure x86-64 NASM Assembly.

%include "abi.inc"

extern fb_fill_rect, fb_fill_rounded_rect_r, fb_draw_hline, fb_draw_text
extern fb_draw_rect_outline, fb_set_clip, fb_clear_clip
extern font_measure_text
extern mem_copy, mem_zero, str_len, u64_to_dec, u64_to_hex
extern dom_tag_name, dom_get_attr, dom_set_attr
extern css_apply_document, css_parse_inline_prop, css_get_ext
extern js_eval
extern js_jit_get_count, js_jit_get_entry, js_jit_get_page_stats
extern g_sys_syscall_count, g_sys_sandbox_active
extern g_mem_mmap_count, g_mem_mmap_bytes
extern threads_get_count
extern ttf_is_active, ttf_get_cache_stats
extern layout_build, layout_draw_devtools_field
extern iso_get_info, sys_getpid, sys_get_rss_kb

; ============================================================================
; Dark DevTools Color Palette (0xAARRGGBB)
; ============================================================================
%define DT_BG               0xFF0D1117
%define DT_HDR_BG           0xFF161B22
%define DT_ROW_ALT          0xFF121720
%define DT_BORDER           0xFF30363D
%define DT_ACCENT           0xFF58A6FF
%define DT_TEXT             0xFFE6EDF3
%define DT_MUTED            0xFF8B949E
%define DT_DIM              0xFF6E7681
%define DT_TAG_BLUE         0xFF79C0FF
%define DT_ATTR_GREEN       0xFF7EE787
%define DT_ATTR_ORANGE      0xFFFFA657
%define DT_ERR_RED          0xFFFF7B72
%define DT_WARN_YELLOW      0xFFD29922
%define DT_FILE_PURPLE      0xFFD2A8FF
%define DT_CYAN             0xFF39C5CF
%define DT_MAGENTA          0xFFF778BA
%define DT_WF_DNS           0xFF39D353
%define DT_WF_TLS           0xFFA371F7
%define DT_WF_HTTP          0xFF58A6FF
%define DT_SEL_BG           0xFF1C2D42
%define DT_BADGE_BG         0xFF12261E
%define DT_CYAN_BG          0xFF102A33
%define DT_MAGENTA_BG       0xFF2B1626
%define DT_WARN_BG          0xFF2E2210
%define DT_PURPLE_BG        0xFF24173B
%define DT_ERR_BG           0xFF3A1216
%define DT_TIP_BG           0xF2161B22

; Chrome 4-layer Box-Model Overlay colors (alpha=0x70 translucent ARGB)
%define DT_BM_MARGIN        0x70E67E22
%define DT_BM_BORDER        0x70F1C40F
%define DT_BM_PAD           0x702ECC71
%define DT_BM_CONTENT       0x703498DB

%define DT_HDR_H            30
%define DT_CONSOLE_CAP      16384
%define DT_JIT_SPLIT_X      468

section .bss
align 8
g_wgsl_count_fn:    resq 1
g_wgsl_entry_fn:    resq 1
align 4
g_jit_sel_idx:      resd 1
g_elem_row_count:   resd 1
g_elem_row_nodes:   resd 16

section .rodata
s_picker_btn:       db "[+]"
s_tab_elements:     db "Elements"
s_tab_network:      db "Network"
s_tab_console:      db "Console"
s_tab_jit:          db "JIT"
s_tab_sys:          db "Sys"
s_tab_perf:         db "Perf"
s_dom_pre:          db "DOM: "
s_nodes_mid:        db " | Reqs: "
s_attr_id:          db "id"
s_attr_class:       db "class"
s_attr_style:       db "style"
s_lt:               db "<"
s_gt:               db ">"
s_id_eq:            db ' id="'
s_cls_eq:           db ' class="'
s_quote:            db '"'

; Elements/Styles split pane strings
s_sty_hdr:          db "Styles"
s_sty_hint:         db "Click a DOM node to inspect & edit CSS"
s_sty_disp:         db "display: "
s_sty_col:          db "color: #"
s_sty_bg:           db "background: #"
s_sty_bg_tr:        db "background: transparent"
s_sty_mar:          db "margin: "
s_sty_pad:          db "padding: "
s_sty_fs:           db "font-size: "
s_sty_px:           db "px"
s_sty_edit_lbl:     db "Live CSS (Enter to apply):"
s_sty_edit_ph:      db "color: #ff6b6b; background: #1f2937"
s_bm_margin:        db "margin"
s_bm_pad:           db "pad"
s_bm_content:       db "content"
; Display enum names (fixed 12-byte slots for 0..10)
s_disp_tab:
    db "none        "
    db "block       "
    db "inline      "
    db "inline-block"
    db "flex        "
    db "grid        "
    db "table       "
    db "table-row   "
    db "table-cell  "
    db "inline-flex "
    db "contents    "
s_disp_len:         db 4, 5, 6, 12, 4, 4, 5, 9, 10, 11, 8

s_col_status:       db "Status"
s_col_proto:        db "Proto"
s_col_sec:          db "Security"
s_col_size:         db "Size"
s_col_time:         db "Time"
s_col_url:          db "URL"
s_col_wf:           db "Waterfall"
s_net_empty:        db "No network requests recorded yet."
s_dash3:            db "---"
s_proto_h3:         db "h3"
s_proto_h2:         db "h2"
s_proto_h1:         db "h1.1"
s_proto_file:       db "file"
s_sec_ok:           db "X.509 OK"
s_sec_pq:           db "PQ+X.509"
s_sec_local:        db "Local"
s_sec_insec:        db "Insecure"
s_sec_blocked:      db "BLOCKED (MV3)"
s_st_blk:           db "BLK"
s_arrow:            db "->"
s_ms_suf:           db " ms"
s_lt1_ms:           db "<1 ms"

s_con_hint:         db "// Assemblium JS Console - type JS (e.g. document.title, 2+2) and press Enter"
s_con_prompt:       db "> "
s_con_res_pre:      db "< "
s_con_err_pre:      db "! "
s_con_undef:        db "< undefined", 10
s_con_err_fb:       db "! Error", 10
s_nl:               db 10

; JIT Inspector & Disassembler strings and tables
s_jit_hdr_l:        db "Compiled W^X Functions"
s_jit_badge:        db "PROT_READ | PROT_EXEC (W^X)"
s_jit_kind_js:      db "[JS JIT]"
s_jit_kind_wasm:    db "[WASM JIT]"
s_jit_kind_wgsl:    db "[WGSL AVX2 JIT]"
s_dbg_bp:           db "[Breakpoint]"
s_dbg_pause:        db "[Pause]"
s_dbg_resume:       db "[Resume]"
s_dbg_step:         db "[Step Over]"
s_dbg_state:        db "| State: "
s_dbg_running:      db "RUNNING"
s_dbg_paused:       db "PAUSED"
s_dbg_line:         db " | Line: "
s_dbg_bpl:          db " | BP: "

; Perf Flamegraph tab strings & 10-stage tables
s_perf_hdr:         db "Pipeline Perf Flamegraph"
s_perf_tot:         db "Total: "
s_perf_sys:         db " | Syscalls: "
s_perf_rss:         db " | VmRSS: "
s_perf_us:          db " us"
; 10 stage names (fixed 12-byte slots)
s_perf_names:
    db "DNS         "
    db "PQ/TLS      "
    db "HTTP/2-3    "
    db "Brotli/Gzip "
    db "HTML Parse  "
    db "CSS4 Cascade"
    db "Layout      "
    db "JS Exec     "
    db "W^X JIT     "
    db "Paint       "
s_perf_name_len:    db 3, 6, 8, 11, 10, 12, 6, 7, 7, 5
align 4
s_perf_colors:
    dd 0xFF39D353   ; DNS (emerald)
    dd 0xFFA371F7   ; PQ/TLS (violet)
    dd 0xFF58A6FF   ; HTTP/2-3 (sky blue)
    dd 0xFF39C5CF   ; Brotli/Gzip (cyan)
    dd 0xFFFFA657   ; HTML Parse (orange)
    dd 0xFFF778BA   ; CSS4 Cascade (magenta)
    dd 0xFFD29922   ; Layout (amber)
    dd 0xFF79C0FF   ; JS Exec (light blue)
    dd 0xFF7EE787   ; W^X JIT (lime)
    dd 0xFFFF7B72   ; Paint (coral red)
s_jit_empty1:       db "No JIT functions compiled yet."
s_jit_empty2:       db "Run a numeric JS/WASM function or click JIT Benchmark."
s_jit_dis_pre:      db "Disassembly @ 0x"
s_jit_dis_mid:      db " ("
s_jit_dis_suf:      db " B, RX)"
s_jit_dis_idle:     db "Live x86-64 Disassembly"
s_jit_dis_wait:     db "Waiting for W^X machine code..."
s_jit_calls_pre:    db "calls:"
s_jit_us_suf:       db "us"

; Sys Tab OS Telemetry strings
s_sys_hdr_l:        db "Linux x86-64 Kernel & Runtime Telemetry"
s_sys_badge_hdr:    db "ZERO LIBC | RAW SYSCALLS"
s_sys_l0:           db "Linux Syscalls"
s_sys_l1:           db "Memory (mmap)"
s_sys_l2:           db "OS Thread Pool"
s_sys_l3:           db "W^X JIT Pages"
s_sys_l4:           db "TrueType (.ttf)"
s_sys_l_iso:        db "Site Isolation"
s_sys_l5:           db "Sandbox / LSM"
s_sys_l_dsp:        db "Display Wire"
s_sys_l6:           db "CPU SIMD/Crypto"
s_sys_b_raw:        db "RAW ABI"
s_sys_b_mmap:       db "ARENAS"
s_sys_b_thr:        db "CLONE"
s_sys_b_wx:         db "PROT_RX"
s_sys_b_act:        db "ACTIVE"
s_sys_b_fb:         db "FALLBACK"
s_sys_b_inact:      db "INACTIVE"
s_sys_b_sgl:        db "SINGLE"
s_sys_b_cr:         db "CRASHED"
s_sys_b_x11:        db "X11"
s_sys_b_wl:         db "WAYLAND"
s_sys_b_cpu:        db "CPUID"
s_sys_sc_suf:       db " syscalls (direct syscall ABI, 0 libc)"
s_sys_m_mid1:       db " arenas, "
s_sys_m_mid2:       db " KB mapped | VmRSS: "
s_sys_kb_suf:       db " KB"
s_sys_th_suf:       db " workers (raw clone + futex, 0 libpthread)"
s_sys_wx_mid:       db " pages (PROT_READ|PROT_EXEC, 0 RWX) | "
s_sys_wx_suf:       db " B emitted"
s_sys_ttf_on:       db "Bezier scanline AA | cache hits: "
s_sys_ttf_ms:       db ", misses: "
s_sys_ttf_off:      db "Embedded bitmap AA (no .ttf loaded)"
s_sys_iso_pre:      db "ACTIVE | Browser PID "
s_sys_iso_mid1:     db " -> Renderer PID "
s_sys_iso_mid2:     db " ("
s_sys_iso_mid3:     db " tabs) | memfd "
s_sys_iso_suf:      db " KB zero-copy"
s_sys_iso_off:      db "Single-Process (pass --isolate)"
s_sys_lsm_both:     db "seccomp-bpf + Landlock LSM ACTIVE (0 libseccomp)"
s_sys_lsm_only:     db "seccomp-bpf + Landlock LSM ACTIVE"
s_sys_bpf_on:       db "seccomp-bpf ACTIVE (30-syscall BPF allowlist)"
s_sys_bpf_off:      db "pass --sandbox / --isolate for seccomp-bpf + Landlock"
s_sys_dsp_x11:      db "Raw X11 (AF_UNIX, 0 libX11)"
s_sys_dsp_wl:       db "Raw Wayland (wl_shm, 0 libwayland)"
s_cpu_sse2:         db "SSE2"
s_cpu_avx2:         db "AVX2"
s_cpu_aes:          db "AES-NI"
s_cpu_pclmul:       db "PCLMULQDQ"

; Compact x86-64 + SSE2 disassembler tables
da_hex_ch:          db "0123456789abcdef"
da_reg64:           db "raxrcxrdxrbxrsprbprsirdi"
da_reg64_hi:        db "r8 r9 r10r11r12r13r14r15"
da_reg64_hi_len:    db 2, 2, 3, 3, 3, 3, 3, 3
da_reg32:           db "eaxecxedxebxespebpesiedi"
da_reg32_hi:        db "r8d r9d r10dr11dr12dr13dr14dr15d"
da_reg32_hi_len:    db 3, 3, 4, 4, 4, 4, 4, 4
da_reg8:            db "alcldlblahchdhbh"
da_reg8_rex:        db "al cl dl bl splbplsildil"
da_reg8_rex_len:    db 2, 2, 2, 2, 3, 3, 3, 3
da_reg8_hi:         db "r8b r9b r10br11br12br13br14br15b"
da_reg8_hi_len:     db 3, 3, 4, 4, 4, 4, 4, 4
da_alu_tab:         db "add or  adc sbb and sub xor cmp "
da_alu_len:         db 3, 2, 3, 3, 3, 3, 3, 3
da_sh_tab:          db "rol ror rcl rcr shl shr sal sar "
da_f7_tab:          db "testtestnot neg mul imuldiv idiv"
da_f7_len:          db 4, 4, 3, 3, 3, 4, 3, 4
da_cc_tab:          db "o nob aee nebea s nsp npl geleg "
da_cc_len:          db 1, 2, 1, 2, 1, 2, 2, 1, 1, 2, 1, 2, 1, 2, 2, 1

da_s_push:          db "push "
da_s_pop:           db "pop "
da_s_mov:           db "mov "
da_s_movabs:        db "movabs "
da_s_movzx:         db "movzx "
da_s_movsx:         db "movsx "
da_s_lea:           db "lea "
da_s_test:          db "test "
da_s_xor:           db "xor "
da_s_imul:          db "imul "
da_s_call:          db "call "
da_s_jmp:           db "jmp "
da_s_inc:           db "inc "
da_s_dec:           db "dec "
da_s_leave:         db "leave"
da_s_ret:           db "ret"
da_s_cqo:           db "cqo"
da_s_cdq:           db "cdq"
da_s_nop:           db "nop"
da_s_set:           db "set"
da_s_cmov:          db "cmov"
da_s_db:            db "db 0x"
da_s_comma_cl:      db ", cl"
da_s_comma_sp:      db ", "
da_s_rip:           db "rip"
da_s_xmm:           db "xmm"
da_s_movsd:         db "movsd "
da_s_addsd:         db "addsd "
da_s_subsd:         db "subsd "
da_s_mulsd:         db "mulsd "
da_s_divsd:         db "divsd "
da_s_sqrtsd:        db "sqrtsd "
da_s_minsd:         db "minsd "
da_s_maxsd:         db "maxsd "
da_s_cvtsd2ss:      db "cvtsd2ss "
da_s_cvtsi2sd:      db "cvtsi2sd "
da_s_cvttsd2si:     db "cvttsd2si "
da_s_cvtsd2si:      db "cvtsd2si "
da_s_movss:         db "movss "
da_s_addss:         db "addss "
da_s_subss:         db "subss "
da_s_mulss:         db "mulss "
da_s_divss:         db "divss "
da_s_sqrtss:        db "sqrtss "
da_s_minss:         db "minss "
da_s_maxss:         db "maxss "
da_s_cvtss2sd:      db "cvtss2sd "
da_s_cvtsi2ss:      db "cvtsi2ss "
da_s_cvttss2si:     db "cvttss2si "
da_s_cvtss2si:      db "cvtss2si "
da_s_ucomisd:       db "ucomisd "
da_s_comisd:        db "comisd "
da_s_ucomiss:       db "ucomiss "
da_s_comiss:        db "comiss "
da_s_xorpd:         db "xorpd "
da_s_andpd:         db "andpd "
da_s_pxor:          db "pxor "
da_s_xorps:         db "xorps "
da_s_andps:         db "andps "
da_s_movapd:        db "movapd "
da_s_movaps:        db "movaps "
da_s_movdqa:        db "movdqa "
da_s_movd:          db "movd "
da_s_movq:          db "movq "
; AVX2 / FMA VEX mnemonics
da_s_vmovups:       db "vmovups "
da_s_vmovaps:       db "vmovaps "
da_s_vaddps:        db "vaddps "
da_s_vsubps:        db "vsubps "
da_s_vmulps:        db "vmulps "
da_s_vdivps:        db "vdivps "
da_s_vsqrtps:       db "vsqrtps "
da_s_vmaxps:        db "vmaxps "
da_s_vminps:        db "vminps "
da_s_vcmpps:        db "vcmpps "
da_s_vxorps:        db "vxorps "
da_s_vandps:        db "vandps "
da_s_vorps:         db "vorps "
da_s_vfmadd231ps:   db "vfmadd231ps "
da_s_vfmadd132ps:   db "vfmadd132ps "
da_s_vfmadd213ps:   db "vfmadd213ps "
da_s_vfmsub231ps:   db "vfmsub231ps "
da_s_vbroadcastss:  db "vbroadcastss "
da_s_vblendvps:     db "vblendvps "
da_s_vzeroupper:    db "vzeroupper"
da_s_vzeroall:      db "vzeroall"

section .text

global devtools_paint, devtools_handle_click, devtools_handle_key, disasm_x64_one
global devtools_paint_picker_overlay, devtools_pick_node_at
global devtools_apply_style_edit, devtools_set_wgsl_jit_cb

; ============================================================================
; Internal helper: dt_append_log(rdi=state_ptr, rsi=src, edx=len)
; Safely appends bytes to BS_CONSOLE_LOG_PTR (16KB ring-trimmed buffer).
; ============================================================================
dt_append_log:
    test edx, edx
    jle .ret_now
    mov rax, [rdi + BS_CONSOLE_LOG_PTR]
    test rax, rax
    jz .ret_now

    push rbx
    push r12
    push r13
    mov rbx, rdi                ; state
    mov r12, rsi                ; src
    mov r13d, edx               ; len

    cmp r13d, DT_CONSOLE_CAP - 16
    jle .len_ok
    mov r13d, DT_CONSOLE_CAP - 16
.len_ok:
    mov ecx, [rbx + BS_CONSOLE_LOG_LEN]
    lea eax, [ecx + r13d]
    cmp eax, DT_CONSOLE_CAP - 4
    jl .do_copy

    ; Buffer near full: discard oldest half (find next newline after midpoint)
    mov r8, [rbx + BS_CONSOLE_LOG_PTR]
    cmp ecx, 8192
    jle .reset_buf
    mov edx, 8192
.find_nl:
    cmp edx, ecx
    jge .reset_buf
    cmp byte [r8 + rdx], 10
    je .found_nl
    inc edx
    jmp .find_nl
.found_nl:
    inc edx
    sub ecx, edx                ; remaining len
    jle .reset_buf
    ; Check if remaining + new fits
    lea eax, [ecx + r13d]
    cmp eax, DT_CONSOLE_CAP - 4
    jge .reset_buf
    push rcx
    sub rsp, 8
    mov rdi, r8
    lea rsi, [r8 + rdx]
    mov edx, ecx
    call mem_copy
    add rsp, 8
    pop rcx
    mov [rbx + BS_CONSOLE_LOG_LEN], ecx
    jmp .do_copy

.reset_buf:
    xor ecx, ecx
    mov dword [rbx + BS_CONSOLE_LOG_LEN], 0

.do_copy:
    mov rdi, [rbx + BS_CONSOLE_LOG_PTR]
    movsxd rcx, ecx
    add rdi, rcx
    mov rsi, r12
    mov edx, r13d
    push rcx
    sub rsp, 8
    call mem_copy
    add rsp, 8
    pop rcx
    add ecx, r13d
    mov [rbx + BS_CONSOLE_LOG_LEN], ecx
    mov rax, [rbx + BS_CONSOLE_LOG_PTR]
    mov byte [rax + rcx], 0

    pop r13
    pop r12
    pop rbx
.ret_now:
    ret

; ============================================================================
; Internal helper: dt_fmt_bytes(rdi=val, rsi=dst) -> rax = len
; Formats byte count compactly as <n>B, <n>K, or <n>M.
; ============================================================================
dt_fmt_bytes:
    push rbx
    mov rbx, rsi
    cmp rdi, 1024
    jb .fmt_b
    cmp rdi, 1048576
    jb .fmt_k
    shr rdi, 20
    call u64_to_dec
    mov byte [rbx + rax], 'M'
    inc rax
    pop rbx
    ret
.fmt_k:
    shr rdi, 10
    call u64_to_dec
    mov byte [rbx + rax], 'K'
    inc rax
    pop rbx
    ret
.fmt_b:
    call u64_to_dec
    mov byte [rbx + rax], 'B'
    inc rax
    pop rbx
    ret

; ============================================================================
; Internal helper: dt_sanitize_preview(rdi=src, esi=src_len, rdx=dst, ecx=max_out) -> eax = out_len
; Trims leading whitespace and collapses control/whitespace chars into spaces.
; ============================================================================
dt_sanitize_preview:
    xor eax, eax
    test rdi, rdi
    jz .done
    test esi, esi
    jle .done
    test ecx, ecx
    jle .done

    ; Skip leading whitespace
    xor r8d, r8d
.skip_lead:
    cmp r8d, esi
    jge .done
    movzx r9d, byte [rdi + r8]
    cmp r9b, ' '
    ja .copy_loop
    inc r8d
    jmp .skip_lead

.copy_loop:
    xor r10d, r10d              ; prev_was_space = 0
.cl_iter:
    cmp r8d, esi
    jge .trim_tail
    cmp eax, ecx
    jge .trim_tail
    movzx r9d, byte [rdi + r8]
    inc r8d
    cmp r9b, ' '
    jbe .is_ws
    mov [rdx + rax], r9b
    inc eax
    xor r10d, r10d
    jmp .cl_iter
.is_ws:
    test r10d, r10d
    jnz .cl_iter
    mov byte [rdx + rax], ' '
    inc eax
    mov r10d, 1
    jmp .cl_iter

.trim_tail:
    test eax, eax
    jle .done
    cmp byte [rdx + rax - 1], ' '
    jne .done
    dec eax
    jmp .trim_tail

.done:
    ret

; ============================================================================
; Internal: dt_paint_elements(rdi=state_ptr, esi=y0)
; Renders indented DOM tree in DFS order with colored tags, id, class & text preview.
; ============================================================================
dt_paint_elements:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Frame: 2048B DFS stack (256 entries * 8B: [node_idx:4, depth:4]) + 296B locals/scratch
    ; Total = 2344 bytes (2344 % 16 == 8 -> 16-byte aligned after 6 pushes!)
    sub rsp, 2344

    ; Stack layout:
    ; [rbp - 48]        = state_ptr (qword)
    ; [rbp - 56]        = fb_ptr (qword)
    ; [rbp - 64]        = doc_ptr (qword)
    ; [rbp - 72]        = nodes_ptr (qword)
    ; [rbp - 76]        = y0 (dword)
    ; [rbp - 80]        = skip_lines (dword)
    ; [rbp - 84]        = cur_row (dword)
    ; [rbp - 88]        = max_rows (dword)
    ; [rbp - 92]        = node_count (dword)
    ; [rbp - 96]        = dfs_sp (dword, 0..256)
    ; [rbp - 104]       = attr_vp (qword)
    ; [rbp - 112]       = attr_vl (qword)
    ; [rbp - 116]       = cur_x (dword)
    ; [rbp - 120]       = row_y (dword)
    ; [rbp - 124]       = cur_depth (dword)
    ; [rbp - 128]       = has_inline_txt (dword)
    ; [rbp - 136]       = inline_txt_ptr (qword)
    ; [rbp - 140]       = inline_txt_len (dword)
    ; [rbp - 144]       = has_elem_child (dword)
    ; [rbp - 272]       = scratch_buf[128]
    ; [rbp - 280]       = split_x (dword)
    ; [rsp + 16 .. +2063] = dfs_stack[256 * 8]
    mov [rbp - 48], rdi
    mov [rbp - 76], esi
    mov rbx, rdi
    lea rax, [rbx + BS_FB]
    mov [rbp - 56], rax
    ; Compute 60% horizontal split_x = (FB_WIDTH * 3) / 5
    mov ecx, [rax + FB_WIDTH]
    imul ecx, 3
    mov eax, ecx
    xor edx, edx
    mov ecx, 5
    div ecx
    cmp eax, 260
    jge .sx_ok
    mov eax, 260
.sx_ok:
    mov [rbp - 280], eax

    mov dword [rel g_elem_row_count], 0

    ; Clip left DOM tree cleanly to [0 .. split_x - 2)
    mov rdi, [rbp - 56]
    xor esi, esi
    mov edx, [rbp - 76]
    add edx, DT_HDR_H
    mov ecx, [rbp - 280]
    sub ecx, 2
    mov r8d, DEVTOOLS_H - DT_HDR_H
    call fb_set_clip

    lea rcx, [rbx + BS_DOC]
    mov [rbp - 64], rcx
    mov rax, [rcx + DOC_NODES_PTR]
    mov [rbp - 72], rax
    mov edx, [rcx + DOC_NODE_COUNT]
    mov [rbp - 92], edx

    test rax, rax
    jz .done
    test edx, edx
    jle .done

    mov eax, [rbx + BS_DEVTOOLS_SCROLL]
    test eax, eax
    jns .sk_ok
    xor eax, eax
.sk_ok:
    mov [rbp - 80], eax
    mov dword [rbp - 84], 0     ; cur_row = 0
    mov dword [rbp - 88], 13    ; max_rows = 13 (13 * 18 = 234px)

    ; Push root node (0, depth 0)
    lea r12, [rsp + 16]         ; r12 = dfs_stack base
    mov dword [r12], 0          ; node_idx = 0
    mov dword [r12 + 4], 0      ; depth = 0
    mov dword [rbp - 96], 1     ; dfs_sp = 1

.dfs_loop:
    mov eax, [rbp - 96]
    test eax, eax
    jle .done
    mov ecx, [rbp - 84]
    cmp ecx, [rbp - 88]
    jge .done

    ; Pop top of DFS stack
    dec eax
    mov [rbp - 96], eax
    mov r13d, [r12 + rax * 8]       ; r13d = node_idx
    mov r14d, [r12 + rax * 8 + 4]   ; r14d = depth
    mov [rbp - 124], r14d

    test r13d, r13d
    js .dfs_loop
    cmp r13d, [rbp - 92]
    jge .dfs_loop

    movsxd r15, r13d
    shl r15, 7
    add r15, [rbp - 72]             ; r15 = DomNode*

    ; Push next_sibling first (except for root 0)
    test r13d, r13d
    jz .no_sib
    mov ecx, [r15 + NODE_NEXT_SIBLING]
    test ecx, ecx
    js .no_sib
    mov eax, [rbp - 96]
    cmp eax, 255
    jge .no_sib
    mov [r12 + rax * 8], ecx
    mov [r12 + rax * 8 + 4], r14d
    inc eax
    mov [rbp - 96], eax
.no_sib:

    mov eax, [r15 + NODE_TYPE]
    cmp eax, NODE_DOCUMENT
    je .node_doc
    cmp eax, NODE_ELEMENT
    je .node_elem
    cmp eax, NODE_TEXT
    je .node_text
    jmp .dfs_loop

.node_doc:
    mov ecx, [r15 + NODE_FIRST_CHILD]
    test ecx, ecx
    js .dfs_loop
    mov eax, [rbp - 96]
    cmp eax, 255
    jge .dfs_loop
    mov [r12 + rax * 8], ecx
    mov dword [r12 + rax * 8 + 4], 0
    inc eax
    mov [rbp - 96], eax
    jmp .dfs_loop

.node_text:
    ; Sanitize text; skip whitespace-only text nodes
    mov rdi, [r15 + NODE_TEXT_PTR]
    mov esi, [r15 + NODE_TEXT_LEN]
    lea rdx, [rbp - 272]
    mov ecx, 64
    call dt_sanitize_preview
    test eax, eax
    jle .dfs_loop

    ; Honor scroll skip
    cmp dword [rbp - 80], 0
    jle .nt_draw
    dec dword [rbp - 80]
    jmp .dfs_loop

.nt_draw:
    mov r8d, eax                ; preview len
    ; Record row -> node_idx mapping
    mov ecx, [rbp - 84]
    cmp ecx, 16
    jge .nt_norec
    lea rax, [rel g_elem_row_nodes]
    mov [rax + rcx * 4], r13d
    lea eax, [ecx + 1]
    mov [rel g_elem_row_count], eax
.nt_norec:
    ; row_y = y0 + 34 + cur_row * 18
    mov eax, [rbp - 84]
    imul eax, 18
    add eax, [rbp - 76]
    add eax, 34
    mov [rbp - 120], eax

    ; Selection highlight if r13d == BS_SELECTED_NODE
    cmp r13d, [rbx + BS_SELECTED_NODE]
    jne .nt_nosel
    push r8
    sub rsp, 8
    mov rdi, [rbp - 56]
    mov esi, 2
    mov edx, [rbp - 120]
    sub edx, 1
    mov ecx, [rbp - 280]
    sub ecx, 6
    mov r8d, 18
    mov r9d, DT_SEL_BG
    call fb_fill_rect
    mov rdi, [rbp - 56]
    mov esi, 2
    mov edx, [rbp - 120]
    sub edx, 1
    mov ecx, 3
    mov r8d, 18
    mov r9d, DT_ACCENT
    call fb_fill_rect
    add rsp, 8
    pop r8
.nt_nosel:
    mov edx, [rbp - 120]

    ; x = 12 + min(depth, 14) * 14
    mov esi, r14d
    cmp esi, 14
    jle .nt_d_ok
    mov esi, 14
.nt_d_ok:
    imul esi, 14
    add esi, 12

    mov rdi, [rbp - 56]         ; fb_ptr
    lea rcx, [rbp - 272]
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    inc dword [rbp - 84]
    jmp .dfs_loop

.node_elem:
    ; Inspect direct children to check if element has only text children (compact inline display)
    mov dword [rbp - 128], 0    ; has_inline_txt = 0
    mov qword [rbp - 136], 0
    mov dword [rbp - 140], 0
    mov dword [rbp - 144], 0    ; has_elem_child = 0

    mov ecx, [r15 + NODE_FIRST_CHILD]
.chk_ch:
    test ecx, ecx
    js .chk_ch_done
    cmp ecx, [rbp - 92]
    jge .chk_ch_done
    movsxd rax, ecx
    shl rax, 7
    add rax, [rbp - 72]
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .chk_ch_txt
    mov dword [rbp - 144], 1
    jmp .chk_ch_next
.chk_ch_txt:
    cmp dword [rax + NODE_TYPE], NODE_TEXT
    jne .chk_ch_next
    cmp dword [rbp - 128], 0
    jne .chk_ch_next
    ; Check if non-whitespace
    push rcx
    push rax
    mov rdi, [rax + NODE_TEXT_PTR]
    mov esi, [rax + NODE_TEXT_LEN]
    lea rdx, [rbp - 272]
    mov ecx, 48
    call dt_sanitize_preview
    mov edx, eax
    pop rax
    pop rcx
    test edx, edx
    jle .chk_ch_next
    mov dword [rbp - 128], 1
    mov r8, [rax + NODE_TEXT_PTR]
    mov [rbp - 136], r8
    mov r8d, [rax + NODE_TEXT_LEN]
    mov [rbp - 140], r8d
.chk_ch_next:
    mov ecx, [rax + NODE_NEXT_SIBLING]
    jmp .chk_ch
.chk_ch_done:

    ; If element has child elements, push first_child at depth + 1
    ; (If it only had text children, we display text inline on this row!)
    cmp dword [rbp - 144], 0
    je .elem_no_push
    mov ecx, [r15 + NODE_FIRST_CHILD]
    test ecx, ecx
    js .elem_no_push
    mov eax, [rbp - 96]
    cmp eax, 255
    jge .elem_no_push
    mov [r12 + rax * 8], ecx
    lea edx, [r14d + 1]
    mov [r12 + rax * 8 + 4], edx
    inc eax
    mov [rbp - 96], eax
.elem_no_push:

    ; Honor scroll skip
    cmp dword [rbp - 80], 0
    jle .elem_draw
    dec dword [rbp - 80]
    jmp .dfs_loop

.elem_draw:
    ; Record row -> node_idx mapping
    mov ecx, [rbp - 84]
    cmp ecx, 16
    jge .el_norec
    lea rax, [rel g_elem_row_nodes]
    mov [rax + rcx * 4], r13d
    lea eax, [ecx + 1]
    mov [rel g_elem_row_count], eax
.el_norec:
    ; Compute row_y and cur_x
    mov eax, [rbp - 84]
    imul eax, 18
    add eax, [rbp - 76]
    add eax, 34
    mov [rbp - 120], eax

    ; Highlight bar if r13d == BS_SELECTED_NODE
    cmp r13d, [rbx + BS_SELECTED_NODE]
    jne .el_nosel
    mov rdi, [rbp - 56]
    mov esi, 2
    mov edx, [rbp - 120]
    sub edx, 1
    mov ecx, [rbp - 280]
    sub ecx, 6
    mov r8d, 18
    mov r9d, DT_SEL_BG
    call fb_fill_rect
    mov rdi, [rbp - 56]
    mov esi, 2
    mov edx, [rbp - 120]
    sub edx, 1
    mov ecx, 3
    mov r8d, 18
    mov r9d, DT_ACCENT
    call fb_fill_rect
.el_nosel:

    mov eax, r14d
    cmp eax, 14
    jle .ed_ok
    mov eax, 14
.ed_ok:
    imul eax, 14
    add eax, 12
    mov [rbp - 116], eax

    ; 1. Build "<tag" in scratch_buf
    mov byte [rbp - 272], '<'
    mov edi, [r15 + NODE_TAG_ID]
    cmp edi, TAG_UNKNOWN
    jne .known_tag
    mov rsi, [r15 + NODE_TEXT_PTR]
    mov eax, [r15 + NODE_TEXT_LEN]
    test rsi, rsi
    jnz .got_tname
.known_tag:
    call dom_tag_name
    mov rsi, rax
    push rsi
    sub rsp, 8
    mov rdi, rax
    call str_len
    add rsp, 8
    pop rsi
.got_tname:
    cmp eax, 24
    jle .tlen_ok
    mov eax, 24
.tlen_ok:
    push rax
    sub rsp, 8
    lea rdi, [rbp - 271]
    mov edx, eax
    call mem_copy
    add rsp, 8
    pop rax
    inc eax                     ; include '<'
    push rax
    sub rsp, 8
    mov rdi, [rbp - 56]
    mov esi, [rbp - 116]
    mov edx, [rbp - 120]
    lea rcx, [rbp - 272]
    mov r8d, eax
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    add rsp, 8
    pop rax
    shl eax, 3
    add [rbp - 116], eax

    ; 2. Optional id="val" in #7EE787
    mov qword [rbp - 104], 0
    mov qword [rbp - 112], 0
    mov rdi, [rbp - 64]
    mov esi, r13d
    lea rdx, [rel s_attr_id]
    mov ecx, 2
    lea r8, [rbp - 104]
    lea r9, [rbp - 112]
    call dom_get_attr
    test eax, eax
    jz .chk_class
    mov rax, [rbp - 112]
    test rax, rax
    jle .chk_class
    cmp rax, 24
    jle .id_l_ok
    mov rax, 24
.id_l_ok:
    push rax
    sub rsp, 8
    lea rdi, [rbp - 272]
    lea rsi, [rel s_id_eq]
    mov edx, 5
    call mem_copy
    add rsp, 8
    pop rax
    push rax
    sub rsp, 8
    lea rdi, [rbp - 272 + 5]
    mov rsi, [rbp - 104]
    mov edx, eax
    call mem_copy
    add rsp, 8
    pop rax
    mov byte [rbp - 272 + 5 + rax], '"'
    add eax, 6
    push rax
    sub rsp, 8
    mov rdi, [rbp - 56]
    mov esi, [rbp - 116]
    mov edx, [rbp - 120]
    lea rcx, [rbp - 272]
    mov r8d, eax
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    add rsp, 8
    pop rax
    shl eax, 3
    add [rbp - 116], eax

    ; 3. Optional class="val" in #FFA657
.chk_class:
    mov qword [rbp - 104], 0
    mov qword [rbp - 112], 0
    mov rdi, [rbp - 64]
    mov esi, r13d
    lea rdx, [rel s_attr_class]
    mov ecx, 5
    lea r8, [rbp - 104]
    lea r9, [rbp - 112]
    call dom_get_attr
    test eax, eax
    jz .draw_gt
    mov rax, [rbp - 112]
    test rax, rax
    jle .draw_gt
    cmp rax, 28
    jle .cls_l_ok
    mov rax, 28
.cls_l_ok:
    push rax
    sub rsp, 8
    lea rdi, [rbp - 272]
    lea rsi, [rel s_cls_eq]
    mov edx, 8
    call mem_copy
    add rsp, 8
    pop rax
    push rax
    sub rsp, 8
    lea rdi, [rbp - 272 + 8]
    mov rsi, [rbp - 104]
    mov edx, eax
    call mem_copy
    add rsp, 8
    pop rax
    mov byte [rbp - 272 + 8 + rax], '"'
    add eax, 9
    push rax
    sub rsp, 8
    mov rdi, [rbp - 56]
    mov esi, [rbp - 116]
    mov edx, [rbp - 120]
    lea rcx, [rbp - 272]
    mov r8d, eax
    mov r9d, DT_ATTR_ORANGE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    add rsp, 8
    pop rax
    shl eax, 3
    add [rbp - 116], eax

    ; 4. Draw ">" in #79C0FF
.draw_gt:
    mov rdi, [rbp - 56]
    mov esi, [rbp - 116]
    mov edx, [rbp - 120]
    lea rcx, [rel s_gt]
    mov r8d, 1
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    add dword [rbp - 116], 12

    ; 5. Inline text preview (if leaf element had non-whitespace text)
    cmp dword [rbp - 144], 0
    jne .elem_next_row
    cmp dword [rbp - 128], 0
    je .elem_next_row
    mov rdi, [rbp - 136]
    mov esi, [rbp - 140]
    lea rdx, [rbp - 272]
    mov ecx, 48
    call dt_sanitize_preview
    test eax, eax
    jle .elem_next_row

    ; Clamp to left split_x width
    mov edx, [rbp - 280]
    sub edx, [rbp - 116]
    sub edx, 10
    sar edx, 3
    cmp edx, 1
    jl .elem_next_row
    cmp eax, edx
    jle .prev_ok
    mov eax, edx
.prev_ok:
    mov rdi, [rbp - 56]
    mov esi, [rbp - 116]
    mov edx, [rbp - 120]
    lea rcx, [rbp - 272]
    mov r8d, eax
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

.elem_next_row:
    inc dword [rbp - 84]
    jmp .dfs_loop

.done:
    mov rdi, [rbp - 56]
    call fb_clear_clip

    ; Vertical divider at split_x
    mov rdi, [rbp - 56]
    mov esi, [rbp - 280]
    mov edx, [rbp - 76]
    add edx, DT_HDR_H
    mov ecx, 1
    mov r8d, DEVTOOLS_H - DT_HDR_H
    mov r9d, DT_BORDER
    call fb_fill_rect

    ; Paint Right 40% Styles & Live CSS Editor pane
    mov rdi, [rbp - 48]
    mov esi, [rbp - 76]
    mov edx, [rbp - 280]
    call dt_paint_styles_pane

    add rsp, 2344
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: dt_paint_styles_pane(rdi=state_ptr, esi=y0, edx=split_x)
; Right 40% pane in Elements tab: computed metrics, mini box-model & live CSS editor.
; ============================================================================
dt_paint_styles_pane:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 216                ; 6 pushes + 216 + ret = 272 (16B aligned)

    ; Locals:
    ; [rbp - 48]  = state_ptr
    ; [rbp - 56]  = fb_ptr
    ; [rbp - 60]  = y0
    ; [rbp - 64]  = split_x
    ; [rbp - 68]  = right_w
    ; [rbp - 72]  = sel_idx
    ; [rbp - 80]  = node_ptr
    ; [rbp - 88]  = ext_ptr
    ; [rbp - 92]  = row_y
    ; [rbp - 224] = fmt_buf[128]
    mov [rbp - 48], rdi
    mov [rbp - 60], esi
    mov [rbp - 64], edx
    mov rbx, rdi
    lea r12, [rbx + BS_FB]
    mov [rbp - 56], r12

    mov eax, [r12 + FB_WIDTH]
    sub eax, edx
    mov [rbp - 68], eax         ; right_w
    cmp eax, 80
    jl .sp_done

    ; Sub-header: "Styles" at (split_x + 10, y0 + 34)
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 60]
    add edx, 34
    lea rcx, [rel s_sty_hdr]
    mov r8d, 6
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Sub-header divider at y0 + 52
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 1
    mov edx, [rbp - 60]
    add edx, 52
    mov ecx, [rbp - 68]
    dec ecx
    mov r8d, DT_BORDER
    call fb_draw_hline

    ; Validate BS_SELECTED_NODE
    mov r13d, [rbx + BS_SELECTED_NODE]
    mov [rbp - 72], r13d
    test r13d, r13d
    js .sp_no_node
    cmp r13d, [rbx + BS_DOC + DOC_NODE_COUNT]
    jge .sp_no_node
    mov rax, [rbx + BS_DOC + DOC_NODES_PTR]
    test rax, rax
    jz .sp_no_node
    movsxd r14, r13d
    shl r14, 7
    add r14, rax                ; r14 = DomNode*
    mov [rbp - 80], r14

    mov edi, r13d
    call css_get_ext
    mov [rbp - 88], rax

    ; Show selected tag next to "Styles" at split_x + 68
    mov byte [rbp - 224], '<'
    mov edi, [r14 + NODE_TAG_ID]
    call dom_tag_name
    mov r15, rax
    mov rdi, rax
    call str_len
    cmp eax, 20
    jle .st_tl_ok
    mov eax, 20
.st_tl_ok:
    push rax
    sub rsp, 8
    lea rdi, [rbp - 223]
    mov rsi, r15
    mov edx, eax
    call mem_copy
    add rsp, 8
    pop rax
    mov byte [rbp - 223 + rax], '>'
    add eax, 2
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 68
    mov edx, [rbp - 60]
    add edx, 34
    lea rcx, [rbp - 224]
    mov r8d, eax
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Row 0 (y0 + 58): display: <name>
    mov eax, [rbp - 60]
    add eax, 58
    mov [rbp - 92], eax
    lea r15, [rbp - 224]
    mov rdi, r15
    lea rsi, [rel s_sty_disp]
    mov edx, 9
    call mem_copy
    add r15, 9
    movzx eax, byte [r14 + NODE_STYLE_DISPLAY]
    cmp eax, 10
    jbe .dp_ok
    mov eax, 1
.dp_ok:
    lea rcx, [rel s_disp_len]
    movzx edx, byte [rcx + rax]
    imul eax, 12
    lea rsi, [rel s_disp_tab]
    add rsi, rax
    push rdx
    sub rsp, 8
    mov rdi, r15
    call mem_copy
    add rsp, 8
    pop rdx
    add r15, rdx
    lea rcx, [rbp - 224]
    sub r15, rcx
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 92]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Row 1 (+18): color: #RRGGBB + swatch
    add dword [rbp - 92], 18
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 92]
    add edx, 2
    mov ecx, 10
    mov r8d, 10
    mov r9d, [r14 + NODE_STYLE_FG]
    or r9d, 0xFF000000
    call fb_fill_rect
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 92]
    add edx, 2
    mov ecx, 10
    mov r8d, 10
    mov r9d, DT_BORDER
    call fb_draw_rect_outline

    lea r15, [rbp - 224]
    mov rdi, r15
    lea rsi, [rel s_sty_col]
    mov edx, 8
    call mem_copy
    mov edi, [r14 + NODE_STYLE_FG]
    and edi, 0x00FFFFFF
    lea rsi, [rbp - 224 + 8]
    mov edx, 6
    call u64_to_hex
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 26
    mov edx, [rbp - 92]
    lea rcx, [rbp - 224]
    mov r8d, 14
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Row 2 (+18): background: #RRGGBB or transparent
    add dword [rbp - 92], 18
    test byte [r14 + NODE_STYLE_FLAGS], SFLAG_HAS_BG
    jz .bg_trans
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 92]
    add edx, 2
    mov ecx, 10
    mov r8d, 10
    mov r9d, [r14 + NODE_STYLE_BG]
    or r9d, 0xFF000000
    call fb_fill_rect
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 92]
    add edx, 2
    mov ecx, 10
    mov r8d, 10
    mov r9d, DT_BORDER
    call fb_draw_rect_outline

    lea rdi, [rbp - 224]
    lea rsi, [rel s_sty_bg]
    mov edx, 13
    call mem_copy
    mov edi, [r14 + NODE_STYLE_BG]
    and edi, 0x00FFFFFF
    lea rsi, [rbp - 224 + 13]
    mov edx, 6
    call u64_to_hex
    lea rcx, [rbp - 224]
    mov r8d, 19
    mov esi, [rbp - 64]
    add esi, 26
    jmp .bg_draw
.bg_trans:
    lea rcx, [rel s_sty_bg_tr]
    mov r8d, 23
    mov esi, [rbp - 64]
    add esi, 10
.bg_draw:
    mov rdi, r12
    mov edx, [rbp - 92]
    mov r9d, DT_ATTR_ORANGE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Row 3 (+18): margin: T R B L
    add dword [rbp - 92], 18
    lea r15, [rbp - 224]
    mov rdi, r15
    lea rsi, [rel s_sty_mar]
    mov edx, 8
    call mem_copy
    add r15, 8
    mov edi, [r14 + NODE_STYLE_M_TOP]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov byte [r15], ' '
    inc r15
    mov edi, [r14 + NODE_STYLE_M_RIGHT]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov byte [r15], ' '
    inc r15
    mov edi, [r14 + NODE_STYLE_M_BOT]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov byte [r15], ' '
    inc r15
    mov edi, [r14 + NODE_STYLE_M_LEFT]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    lea rcx, [rbp - 224]
    sub r15, rcx
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 92]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Row 4 (+18): padding: T R B L
    add dword [rbp - 92], 18
    lea r15, [rbp - 224]
    mov rdi, r15
    lea rsi, [rel s_sty_pad]
    mov edx, 9
    call mem_copy
    add r15, 9
    mov edi, [r14 + NODE_STYLE_P_TOP]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov byte [r15], ' '
    inc r15
    mov edi, [r14 + NODE_STYLE_P_RIGHT]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov byte [r15], ' '
    inc r15
    mov edi, [r14 + NODE_STYLE_P_BOT]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov byte [r15], ' '
    inc r15
    mov edi, [r14 + NODE_STYLE_P_LEFT]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    lea rcx, [rbp - 224]
    sub r15, rcx
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 92]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Row 5 (+18): font-size: <N>px
    add dword [rbp - 92], 18
    lea r15, [rbp - 224]
    mov rdi, r15
    lea rsi, [rel s_sty_fs]
    mov edx, 11
    call mem_copy
    add r15, 11
    mov edi, 16
    mov rax, [rbp - 88]
    test rax, rax
    jz .fs_fmt
    mov ecx, [rax + CE_FONT_SIZE]
    test ecx, ecx
    jle .fs_fmt
    mov edi, ecx
.fs_fmt:
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov byte [r15], 'p'
    mov byte [r15 + 1], 'x'
    add r15, 2
    lea rcx, [rbp - 224]
    sub r15, rcx
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 92]
    mov r8d, r15d
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Mini Chrome Box-Model Diagram on right side if right_w >= 400
    cmp dword [rbp - 68], 400
    jl .sp_editor
    mov r13d, [r12 + FB_WIDTH]
    sub r13d, 184               ; bx = FB_WIDTH - 184
    mov r15d, [rbp - 60]
    add r15d, 58                ; by = y0 + 58

    ; Outer orange margin rect (172 x 108)
    mov rdi, r12
    mov esi, r13d
    mov edx, r15d
    mov ecx, 172
    mov r8d, 108
    mov r9d, 0xFF4A2B12
    call fb_fill_rect
    mov rdi, r12
    mov esi, r13d
    mov edx, r15d
    mov ecx, 172
    mov r8d, 108
    mov r9d, 0xFFE67E22
    call fb_draw_rect_outline
    mov rdi, r12
    lea esi, [r13d + 4]
    lea edx, [r15d + 1]
    lea rcx, [rel s_bm_margin]
    mov r8d, 6
    mov r9d, 0xFFE67E22
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Yellow border rect (+14, +16, 144 x 76)
    mov rdi, r12
    lea esi, [r13d + 14]
    lea edx, [r15d + 16]
    mov ecx, 144
    mov r8d, 76
    mov r9d, 0xFF4D3F0A
    call fb_fill_rect
    mov rdi, r12
    lea esi, [r13d + 14]
    lea edx, [r15d + 16]
    mov ecx, 144
    mov r8d, 76
    mov r9d, 0xFFF1C40F
    call fb_draw_rect_outline

    ; Green padding rect (+24, +24, 124 x 60)
    mov rdi, r12
    lea esi, [r13d + 24]
    lea edx, [r15d + 24]
    mov ecx, 124
    mov r8d, 60
    mov r9d, 0xFF144227
    call fb_fill_rect
    mov rdi, r12
    lea esi, [r13d + 24]
    lea edx, [r15d + 24]
    mov ecx, 124
    mov r8d, 60
    mov r9d, 0xFF2ECC71
    call fb_draw_rect_outline
    mov rdi, r12
    lea esi, [r13d + 28]
    lea edx, [r15d + 25]
    lea rcx, [rel s_bm_pad]
    mov r8d, 3
    mov r9d, 0xFF2ECC71
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Inner blue content rect (+38, +40, 96 x 28)
    mov rdi, r12
    lea esi, [r13d + 38]
    lea edx, [r15d + 40]
    mov ecx, 96
    mov r8d, 28
    mov r9d, 0xFF153B59
    call fb_fill_rect
    mov rdi, r12
    lea esi, [r13d + 38]
    lea edx, [r15d + 40]
    mov ecx, 96
    mov r8d, 28
    mov r9d, 0xFF3498DB
    call fb_draw_rect_outline
    mov rdi, r12
    lea esi, [r13d + 58]
    lea edx, [r15d + 47]
    lea rcx, [rel s_bm_content]
    mov r8d, 7
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .sp_editor

.sp_no_node:
    mov r8d, 38
    mov eax, [rbp - 68]
    sub eax, 20
    sar eax, 3
    cmp r8d, eax
    jle .nh_ok
    mov r8d, eax
.nh_ok:
    test r8d, r8d
    jle .sp_editor
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, [rbp - 60]
    add edx, 64
    lea rcx, [rel s_sty_hint]
    mov r9d, DT_DIM
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; --- Live Inline CSS Editor Box at bottom of Styles pane ---
.sp_editor:
    mov r13d, [rbp - 60]
    add r13d, DEVTOOLS_H - 38   ; box_y

    ; Label above box
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    lea edx, [r13d - 18]
    lea rcx, [rel s_sty_edit_lbl]
    mov r8d, 26
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Input box fill
    mov r14d, [rbp - 68]
    sub r14d, 20                ; box_w
    cmp r14d, 40
    jl .sp_done
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, r13d
    mov ecx, r14d
    mov r8d, 28
    mov r9d, DT_HDR_BG
    call fb_fill_rect

    ; Border (blue if focused)
    mov r9d, DT_BORDER
    cmp dword [rbx + BS_STYLE_EDIT_FOCUSED], 0
    je .eb_ok
    mov r9d, DT_ACCENT
.eb_ok:
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 10
    mov edx, r13d
    mov ecx, r14d
    mov r8d, 28
    call fb_draw_rect_outline

    ; Placeholder when empty and unfocused; otherwise shared editable field renderer
    cmp dword [rbx + BS_STYLE_EDIT_LEN], 0
    jg .ed_draw_field
    cmp dword [rbx + BS_STYLE_EDIT_FOCUSED], 0
    jne .ed_draw_field
    mov eax, r14d
    sub eax, 16
    sar eax, 3
    cmp eax, 4
    jl .sp_done
    mov r8d, 35
    cmp r8d, eax
    jle .ph_ok
    mov r8d, eax
.ph_ok:
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, 16
    lea edx, [r13d + 6]
    lea rcx, [rel s_sty_edit_ph]
    mov r9d, DT_DIM
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .sp_done

.ed_draw_field:
    mov rdi, rbx
    mov esi, TE_FIELD_STYLE
    call layout_draw_devtools_field

.sp_done:
    add rsp, 216
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; devtools_apply_style_edit(rdi=state_ptr, rsi=css_decl_ptr, edx=css_decl_len) -> eax
; Parses "prop: val; ..." declarations, applies via css_parse_inline_prop to
; BS_SELECTED_NODE, updates inline style attribute, sets DOC_DIRTY=1 & BS_NEEDS_REPAINT=1.
; Returns 1 if at least one declaration applied, 0 otherwise.
; ============================================================================
devtools_apply_style_edit:
    test rdi, rdi
    jz .ret0
    test rsi, rsi
    jz .ret0
    test edx, edx
    jle .ret0

    mov eax, [rdi + BS_SELECTED_NODE]
    test eax, eax
    js .ret0
    cmp eax, [rdi + BS_DOC + DOC_NODE_COUNT]
    jge .ret0
    mov rcx, [rdi + BS_DOC + DOC_NODES_PTR]
    test rcx, rcx
    jz .ret0

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Stack: 1024B merged style buf + 72B locals = 1096B (1096 % 16 == 8 -> aligned!)
    sub rsp, 1096

    ; [rbp - 48] = state_ptr
    ; [rbp - 56] = decl_ptr
    ; [rbp - 60] = decl_len
    ; [rbp - 64] = node_idx
    ; [rbp - 72] = node_ptr
    ; [rbp - 76] = applied_cnt
    ; [rbp - 84] = attr_vp (qword at -88)
    ; [rbp - 96] = attr_vl (qword)
    ; [rsp .. rsp+1023] = style_merge_buf[1024]
    mov [rbp - 48], rdi
    mov [rbp - 56], rsi
    mov [rbp - 60], edx
    mov [rbp - 64], eax
    movsxd r14, eax
    shl r14, 7
    add r14, rcx
    mov [rbp - 72], r14         ; node_ptr
    mov dword [rbp - 76], 0     ; applied_cnt = 0

    mov rbx, rsi                ; cur_ptr
    lea r12, [rsi + rdx]        ; end_ptr

.decl_loop:
    cmp rbx, r12
    jae .decl_done

    ; Skip leading whitespace and ';'
.skip_lead:
    cmp rbx, r12
    jae .decl_done
    movzx eax, byte [rbx]
    cmp al, ' '
    jbe .sl_inc
    cmp al, ';'
    je .sl_inc
    jmp .find_semi
.sl_inc:
    inc rbx
    jmp .skip_lead

.find_semi:
    mov r13, rbx                ; seg_start
    xor r15, r15                ; colon_ptr = 0
.scan_seg:
    cmp rbx, r12
    jae .got_seg
    movzx eax, byte [rbx]
    cmp al, ';'
    je .got_seg
    cmp al, ':'
    jne .ss_inc
    test r15, r15
    jnz .ss_inc
    mov r15, rbx
.ss_inc:
    inc rbx
    jmp .scan_seg

.got_seg:
    ; r13 = seg_start, rbx = seg_end, r15 = colon_ptr
    mov r8, rbx                 ; seg_end
    cmp rbx, r12
    jae .chk_colon
    inc rbx                     ; skip ';' for next iter
.chk_colon:
    test r15, r15
    jz .decl_loop

    ; prop = [r13 .. r15), trim trailing spaces
    mov rsi, r13
    mov rdx, r15
    sub rdx, r13
.trim_p:
    test rdx, rdx
    jle .decl_loop
    cmp byte [rsi + rdx - 1], ' '
    ja .p_ok
    dec rdx
    jmp .trim_p
.p_ok:

    ; val = [r15+1 .. r8), trim leading & trailing spaces
    lea rcx, [r15 + 1]
    mov r9, r8
    sub r9, rcx
.trim_vl:
    test r9, r9
    jle .decl_loop
    cmp byte [rcx], ' '
    ja .trim_vr
    inc rcx
    dec r9
    jmp .trim_vl
.trim_vr:
    test r9, r9
    jle .decl_loop
    cmp byte [rcx + r9 - 1], ' '
    ja .v_ok
    dec r9
    jmp .trim_vr
.v_ok:
    ; Call css_parse_inline_prop(node_ptr, prop_ptr, prop_len, val_ptr, val_len)
    mov rdi, [rbp - 72]
    mov r8, r9
    call css_parse_inline_prop
    inc dword [rbp - 76]
    jmp .decl_loop

.decl_done:
    cmp dword [rbp - 76], 0
    je .fail_pop

    ; Update inline "style" attribute if doc arena & attr table exist
    mov rbx, [rbp - 48]
    cmp qword [rbx + BS_DOC + DOC_ATTRS_PTR], 0
    je .mark_dirty
    cmp qword [rbx + BS_DOC + DOC_ARENA + ARENA_BASE], 0
    je .mark_dirty

    mov qword [rbp - 88], 0
    mov qword [rbp - 96], 0
    lea rdi, [rbx + BS_DOC]
    mov esi, [rbp - 64]
    lea rdx, [rel s_attr_style]
    mov ecx, 5
    lea r8, [rbp - 88]
    lea r9, [rbp - 96]
    call dom_get_attr

    xor r13d, r13d              ; out_len = 0
    test eax, eax
    jz .append_new
    mov r14, [rbp - 96]
    test r14, r14
    jle .append_new
    cmp r14, 700
    jle .ex_ok
    mov r14, 700
.ex_ok:
    mov rdi, rsp
    mov rsi, [rbp - 88]
    mov edx, r14d
    call mem_copy
    mov r13d, r14d
    mov byte [rsp + r13], ';'
    inc r13d

.append_new:
    mov edx, [rbp - 60]
    lea eax, [r13d + edx]
    cmp eax, 1020
    jle .an_ok
    mov edx, 1020
    sub edx, r13d
.an_ok:
    test edx, edx
    jle .set_attr_now
    lea rdi, [rsp + r13]
    mov rsi, [rbp - 56]
    push rdx
    sub rsp, 8
    call mem_copy
    add rsp, 8
    pop rdx
    add r13d, edx

.set_attr_now:
    lea rdi, [rbx + BS_DOC]
    mov esi, [rbp - 64]
    lea rdx, [rel s_attr_style]
    mov ecx, 5
    mov r8, rsp
    mov r9d, r13d
    call dom_set_attr

.mark_dirty:
    mov rbx, [rbp - 48]
    mov dword [rbx + BS_DOC + DOC_DIRTY], 1
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    mov eax, 1
    add rsp, 1096
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

.fail_pop:
    xor eax, eax
    add rsp, 1096
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.ret0:
    xor eax, eax
    ret

; ============================================================================
; Internal: dt_paint_network(rdi=state_ptr, esi=y0)
; Renders Network request table + DNS/TLS/HTTP visual timing waterfall bars.
; ============================================================================
dt_paint_network:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 200                ; 200 % 16 == 8 -> aligned after 6 pushes

    ; Locals:
    ; [rbp - 48]  = state_ptr
    ; [rbp - 56]  = fb_ptr
    ; [rbp - 60]  = y0
    ; [rbp - 64]  = track_x
    ; [rbp - 68]  = track_w (180)
    ; [rbp - 72]  = max_total_us
    ; [rbp - 76]  = row_idx (0..10)
    ; [rbp - 80]  = entry_idx
    ; [rbp - 84]  = entry_count
    ; [rbp - 88]  = row_y
    ; [rbp - 96]  = netlog_ptr
    ; [rbp - 224] = fmt_buf[128]
    mov [rbp - 48], rdi
    mov [rbp - 60], esi
    mov rbx, rdi
    lea r12, [rbx + BS_FB]
    mov [rbp - 56], r12

    mov eax, [r12 + FB_WIDTH]
    sub eax, 196
    cmp eax, 440
    jge .tx_ok
    mov eax, 440
.tx_ok:
    mov [rbp - 64], eax         ; track_x
    mov dword [rbp - 68], 180   ; track_w

    ; Column Header Row at y0 + 34
    mov r13d, esi
    add r13d, 34

    mov rdi, r12
    mov esi, 12
    mov edx, r13d
    lea rcx, [rel s_col_status]
    mov r8d, 6
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 72
    mov edx, r13d
    lea rcx, [rel s_col_proto]
    mov r8d, 5
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 128
    mov edx, r13d
    lea rcx, [rel s_col_sec]
    mov r8d, 8
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 236
    mov edx, r13d
    lea rcx, [rel s_col_size]
    mov r8d, 4
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 344
    mov edx, r13d
    lea rcx, [rel s_col_time]
    mov r8d, 4
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 418
    mov edx, r13d
    lea rcx, [rel s_col_url]
    mov r8d, 3
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, [rbp - 64]
    mov edx, r13d
    lea rcx, [rel s_col_wf]
    mov r8d, 9
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Divider line at y0 + 52
    mov rdi, r12
    xor esi, esi
    mov edx, [rbp - 60]
    add edx, 52
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, DT_BORDER
    call fb_draw_hline

    ; Check if we have any network entries
    mov r14, [rbx + BS_NETLOG_PTR]
    mov [rbp - 96], r14
    mov r15d, [rbx + BS_NETLOG_COUNT]
    cmp r15d, NETLOG_MAX
    jle .cnt_ok
    mov r15d, NETLOG_MAX
.cnt_ok:
    mov [rbp - 84], r15d
    test r14, r14
    jz .empty
    test r15d, r15d
    jg .calc_max

.empty:
    mov rdi, r12
    mov esi, 12
    mov edx, [rbp - 60]
    add edx, 62
    lea rcx, [rel s_net_empty]
    mov r8d, 33
    mov r9d, DT_DIM
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .done

.calc_max:
    ; Compute max_total_us (floor 1000 us) for waterfall normalization
    mov eax, 1000
    xor ecx, ecx
.max_loop:
    cmp ecx, r15d
    jge .max_done
    mov rdx, rcx
    shl rdx, 7                  ; * NETLOG_ENTRY_SIZE (128)
    mov r8d, [r14 + rdx + NLOG_TOTAL_US]
    cmp r8d, eax
    jbe .max_next
    mov eax, r8d
.max_next:
    inc ecx
    jmp .max_loop
.max_done:
    mov [rbp - 72], eax

    ; Starting entry from BS_DEVTOOLS_SCROLL
    mov eax, [rbx + BS_DEVTOOLS_SCROLL]
    test eax, eax
    jns .st_ok
    xor eax, eax
.st_ok:
    mov [rbp - 80], eax
    mov dword [rbp - 76], 0     ; row_idx = 0

.row_loop:
    mov eax, [rbp - 76]
    cmp eax, 11
    jge .done
    mov ecx, [rbp - 80]
    cmp ecx, [rbp - 84]
    jge .done

    ; row_y = y0 + 56 + row_idx * 19
    imul eax, 19
    add eax, [rbp - 60]
    add eax, 56
    mov [rbp - 88], eax

    ; Alternating subtle row tint
    test dword [rbp - 76], 1
    jz .no_alt
    mov rdi, r12
    xor esi, esi
    mov edx, [rbp - 88]
    sub edx, 1
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 19
    mov r9d, DT_ROW_ALT
    call fb_fill_rect
.no_alt:

    ; r15 = NetLogEntry*
    movsxd r15, dword [rbp - 80]
    shl r15, 7
    add r15, [rbp - 96]

    ; 1. Status (x = 12): red BLK if MV3 blocked (NLOG_CERT_OK & 4 or status == 0)
    mov eax, [r15 + NLOG_STATUS]
    test dword [r15 + NLOG_CERT_OK], 4
    jnz .st_blk
    test eax, eax
    jnz .st_num
.st_blk:
    lea rcx, [rel s_st_blk]
    mov r8d, 3
    mov r9d, DT_ERR_RED
    jmp .draw_status
.st_num:
    mov r9d, DT_ATTR_GREEN
    cmp eax, 300
    jb .st_col_ok
    mov r9d, DT_WARN_YELLOW
    cmp eax, 400
    jb .st_col_ok
    mov r9d, DT_ERR_RED
.st_col_ok:
    push r9
    sub rsp, 8
    mov edi, eax
    lea rsi, [rbp - 224]
    call u64_to_dec
    add rsp, 8
    pop r9
    lea rcx, [rbp - 224]
    mov r8d, eax
.draw_status:
    mov rdi, r12
    mov esi, 12
    mov edx, [rbp - 88]
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; 2. Protocol (x = 72): h3=purple/cyan badge, h2=green, h1.1=gray, file=blue
    mov eax, [r15 + NLOG_PROTO]
    cmp eax, 3
    je .p_h3
    cmp eax, 1
    je .p_h2
    cmp eax, 2
    je .p_file
    lea rcx, [rel s_proto_h1]
    mov r8d, 4
    mov r9d, DT_MUTED
    mov r10d, LFLAG_MONO
    jmp .draw_proto
.p_h3:
    ; Bright purple/cyan h3 badge pill
    mov rdi, r12
    mov esi, 68
    mov edx, [rbp - 88]
    sub edx, 1
    mov ecx, 28
    mov r8d, 17
    mov r9d, DT_PURPLE_BG
    call fb_fill_rect
    lea rcx, [rel s_proto_h3]
    mov r8d, 2
    mov r9d, DT_CYAN
    mov r10d, LFLAG_MONO | LFLAG_BOLD
    jmp .draw_proto
.p_h2:
    lea rcx, [rel s_proto_h2]
    mov r8d, 2
    mov r9d, DT_ATTR_GREEN
    mov r10d, LFLAG_MONO | LFLAG_BOLD
    jmp .draw_proto
.p_file:
    lea rcx, [rel s_proto_file]
    mov r8d, 4
    mov r9d, DT_ACCENT
    mov r10d, LFLAG_MONO
.draw_proto:
    mov rdi, r12
    mov esi, 72
    mov edx, [rbp - 88]
    sub rsp, 16
    mov [rsp], r10
    call fb_draw_text
    add rsp, 16

    ; 3. Security (x = 122): BLOCKED (MV3) red badge if (NLOG_CERT_OK & 4) or status == 0
    mov eax, [r15 + NLOG_CERT_OK]
    test eax, 4
    jnz .sec_blocked
    cmp dword [r15 + NLOG_STATUS], 0
    je .sec_blocked
    cmp dword [r15 + NLOG_USED_H2], 2
    je .sec_loc
    test eax, 2
    jnz .sec_pq
    test eax, 1
    jnz .sec_v
    lea rcx, [rel s_sec_insec]
    mov r8d, 8
    mov r9d, DT_WARN_YELLOW
    mov r10d, LFLAG_MONO
    jmp .draw_sec
.sec_blocked:
    ; Crisp red BLOCKED (MV3) pill badge
    mov rdi, r12
    mov esi, 118
    mov edx, [rbp - 88]
    sub edx, 1
    mov ecx, 112
    mov r8d, 17
    mov r9d, DT_ERR_BG
    call fb_fill_rect
    lea rcx, [rel s_sec_blocked]
    mov r8d, 13
    mov r9d, DT_ERR_RED
    mov r10d, LFLAG_MONO | LFLAG_BOLD
    jmp .draw_sec
.sec_loc:
    lea rcx, [rel s_sec_local]
    mov r8d, 5
    mov r9d, DT_MUTED
    mov r10d, LFLAG_MONO
    jmp .draw_sec
.sec_pq:
    ; Bright violet/cyan pill badge for Post-Quantum X25519MLKEM768 + X.509
    mov rdi, r12
    mov esi, 118
    mov edx, [rbp - 88]
    sub edx, 1
    mov ecx, 72
    mov r8d, 17
    mov r9d, DT_PURPLE_BG
    call fb_fill_rect
    lea rcx, [rel s_sec_pq]
    mov r8d, 8
    mov r9d, DT_CYAN
    mov r10d, LFLAG_MONO | LFLAG_BOLD
    jmp .draw_sec
.sec_v:
    lea rcx, [rel s_sec_ok]
    mov r8d, 8
    mov r9d, DT_ATTR_GREEN
    mov r10d, LFLAG_MONO
.draw_sec:
    mov rdi, r12
    mov esi, 122
    mov edx, [rbp - 88]
    sub rsp, 16
    mov [rsp], r10
    call fb_draw_text
    add rsp, 16

    ; 4. Size: "<wire>-><raw>" (x = 236)
    mov edi, [r15 + NLOG_WIRE_BYTES]
    lea rsi, [rbp - 224]
    call dt_fmt_bytes
    mov r13d, eax
    mov byte [rbp - 224 + r13], '-'
    mov byte [rbp - 224 + r13 + 1], '>'
    add r13d, 2
    mov edi, [r15 + NLOG_BODY_BYTES]
    lea rsi, [rbp - 224 + r13]
    call dt_fmt_bytes
    add r13d, eax

    mov rdi, r12
    mov esi, 236
    mov edx, [rbp - 88]
    lea rcx, [rbp - 224]
    mov r8d, r13d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 5. Time (x = 344)
    mov eax, [r15 + NLOG_TOTAL_US]
    test eax, eax
    jz .t_zero
    cmp eax, 1000
    jae .t_ms
    lea rcx, [rel s_lt1_ms]
    mov r8d, 5
    jmp .draw_time
.t_zero:
    xor eax, eax
.t_ms:
    xor edx, edx
    mov ecx, 1000
    div ecx
    mov edi, eax
    lea rsi, [rbp - 224]
    call u64_to_dec
    mov byte [rbp - 224 + rax], ' '
    mov byte [rbp - 224 + rax + 1], 'm'
    mov byte [rbp - 224 + rax + 2], 's'
    lea r8d, [eax + 3]
    lea rcx, [rbp - 224]
.draw_time:
    mov rdi, r12
    mov esi, 344
    mov edx, [rbp - 88]
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 6. Truncated URL (x = 418 .. track_x - 12)
    mov eax, [rbp - 64]
    sub eax, 430
    sar eax, 3
    cmp eax, 1
    jl .draw_wf
    mov r8d, [r15 + NLOG_URL_LEN]
    cmp r8d, 91
    jle .ul_cap1
    mov r8d, 91
.ul_cap1:
    cmp r8d, eax
    jle .ul_cap2
    mov r8d, eax
.ul_cap2:
    test r8d, r8d
    jle .draw_wf
    mov rdi, r12
    mov esi, 418
    mov edx, [rbp - 88]
    lea rcx, [r15 + NLOG_URL]
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 7. Visual Timing Waterfall Bar (DNS=teal, TLS=purple, HTTP=blue)
.draw_wf:
    ; Background track
    mov rdi, r12
    mov esi, [rbp - 64]
    mov edx, [rbp - 88]
    add edx, 3
    mov ecx, [rbp - 68]
    mov r8d, 10
    mov r9d, DT_HDR_BG
    call fb_fill_rect

    mov r13d, [rbp - 64]        ; cur bar x
    mov r14d, [rbp - 68]        ; remaining track px (180)
    mov ecx, [rbp - 72]         ; max_total_us

    ; DNS segment
    mov eax, [r15 + NLOG_DNS_US]
    test eax, eax
    jz .wf_tls
    imul rax, 180
    xor edx, edx
    div rcx
    cmp eax, 2
    jge .dns_min
    mov eax, 2
.dns_min:
    cmp eax, r14d
    jle .dns_cap
    mov eax, r14d
.dns_cap:
    test eax, eax
    jle .wf_tls
    push rax
    sub rsp, 8
    mov rdi, r12
    mov esi, r13d
    mov edx, [rbp - 88]
    add edx, 3
    mov ecx, eax
    mov r8d, 10
    mov r9d, DT_WF_DNS
    call fb_fill_rect
    add rsp, 8
    pop rax
    add r13d, eax
    sub r14d, eax

.wf_tls:
    mov ecx, [rbp - 72]
    mov eax, [r15 + NLOG_TLS_US]
    test eax, eax
    jz .wf_http
    imul rax, 180
    xor edx, edx
    div rcx
    cmp eax, 2
    jge .tls_min
    mov eax, 2
.tls_min:
    cmp eax, r14d
    jle .tls_cap
    mov eax, r14d
.tls_cap:
    test eax, eax
    jle .wf_http
    push rax
    sub rsp, 8
    mov rdi, r12
    mov esi, r13d
    mov edx, [rbp - 88]
    add edx, 3
    mov ecx, eax
    mov r8d, 10
    mov r9d, DT_WF_TLS
    call fb_fill_rect
    add rsp, 8
    pop rax
    add r13d, eax
    sub r14d, eax

.wf_http:
    mov ecx, [rbp - 72]
    mov eax, [r15 + NLOG_TOTAL_US]
    mov edx, [r15 + NLOG_DNS_US]
    add edx, [r15 + NLOG_TLS_US]
    sub eax, edx
    jns .http_pos
    xor eax, eax
.http_pos:
    test eax, eax
    jnz .http_scale
    cmp dword [r15 + NLOG_TOTAL_US], 0
    je .row_next
    mov eax, 3
    jmp .http_cap
.http_scale:
    imul rax, 180
    xor edx, edx
    div rcx
    cmp eax, 3
    jge .http_cap
    mov eax, 3
.http_cap:
    cmp eax, r14d
    jle .http_draw
    mov eax, r14d
.http_draw:
    test eax, eax
    jle .row_next
    mov rdi, r12
    mov esi, r13d
    mov edx, [rbp - 88]
    add edx, 3
    mov ecx, eax
    mov r8d, 10
    mov r9d, DT_WF_HTTP
    call fb_fill_rect

.row_next:
    inc dword [rbp - 76]
    inc dword [rbp - 80]
    jmp .row_loop

.done:
    add rsp, 200
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: dt_paint_console(rdi=state_ptr, esi=y0)
; Renders scrollable JS Console output log + interactive bottom REPL prompt.
; ============================================================================
dt_paint_console:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; 72 % 16 == 8 -> aligned after 6 pushes

    ; Locals:
    ; [rbp - 48] = state_ptr
    ; [rbp - 56] = fb_ptr
    ; [rbp - 60] = y0
    ; [rbp - 64] = total_lines
    ; [rbp - 68] = start_line
    ; [rbp - 72] = max_cols
    mov [rbp - 48], rdi
    mov [rbp - 60], esi
    mov rbx, rdi
    lea r12, [rbx + BS_FB]
    mov [rbp - 56], r12

    mov eax, [r12 + FB_WIDTH]
    sub eax, 24
    sar eax, 3
    cmp eax, 8
    jge .mc_ok
    mov eax, 8
.mc_ok:
    mov [rbp - 72], eax

    ; Check if console log has content
    mov r13, [rbx + BS_CONSOLE_LOG_PTR]
    mov r14d, [rbx + BS_CONSOLE_LOG_LEN]
    test r13, r13
    jz .show_hint
    test r14d, r14d
    jg .count_lines

.show_hint:
    mov r8d, 77
    cmp r8d, [rbp - 72]
    jle .hint_l_ok
    mov r8d, [rbp - 72]
.hint_l_ok:
    mov rdi, r12
    mov esi, 12
    mov edx, [rbp - 60]
    add edx, 40
    lea rcx, [rel s_con_hint]
    mov r9d, DT_DIM
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .paint_prompt

.count_lines:
    ; Count '\n'-separated lines in r13[0..r14d-1]
    xor eax, eax                ; line_count = 0
    xor ecx, ecx                ; i = 0
.cnt_l:
    cmp ecx, r14d
    jge .cnt_end
    cmp byte [r13 + rcx], 10
    jne .cnt_n
    inc eax
.cnt_n:
    inc ecx
    jmp .cnt_l
.cnt_end:
    ; If last byte is not '\n', count partial trailing line
    cmp byte [r13 + r14 - 1], 10
    je .cnt_set
    inc eax
.cnt_set:
    mov [rbp - 64], eax

    ; start_line = max(0, total_lines - 11 - scroll)
    sub eax, 11
    sub eax, [rbx + BS_DEVTOOLS_SCROLL]
    test eax, eax
    jns .sl_ok
    xor eax, eax
.sl_ok:
    mov [rbp - 68], eax

    ; Walk lines and draw [start_line .. start_line + 11)
    xor r15d, r15d              ; cur_line_idx = 0
    xor ecx, ecx                ; pos = 0
    xor edx, edx                ; drawn_rows = 0
.line_loop:
    cmp ecx, r14d
    jge .paint_prompt
    cmp edx, 11
    jge .paint_prompt

    mov r8d, ecx                ; line_start
.scan_eol:
    cmp ecx, r14d
    jge .got_eol
    cmp byte [r13 + rcx], 10
    je .got_eol
    inc ecx
    jmp .scan_eol
.got_eol:
    mov r9d, ecx
    sub r9d, r8d                ; line_len
    cmp ecx, r14d
    jge .chk_draw_line
    inc ecx                     ; skip '\n'

.chk_draw_line:
    cmp r15d, [rbp - 68]
    jl .next_line

    ; Color by prefix: '>' blue, '<' green, '!' red, else text
    mov eax, DT_TEXT
    test r9d, r9d
    jle .l_col_ok
    movzx r10d, byte [r13 + r8]
    cmp r10b, '>'
    jne .chk_lt
    mov eax, DT_ACCENT
    jmp .l_col_ok
.chk_lt:
    cmp r10b, '<'
    jne .chk_bang
    mov eax, DT_ATTR_GREEN
    jmp .l_col_ok
.chk_bang:
    cmp r10b, '!'
    jne .l_col_ok
    mov eax, DT_ERR_RED
.l_col_ok:
    cmp r9d, [rbp - 72]
    jle .ll_ok
    mov r9d, [rbp - 72]
.ll_ok:
    test r9d, r9d
    jle .inc_drawn

    push rcx
    push rdx
    mov r10d, edx
    imul r10d, 18
    add r10d, [rbp - 60]
    add r10d, 36                ; y = y0 + 36 + row * 18

    mov rdi, r12
    mov esi, 12
    mov edx, r10d
    lea rcx, [r13 + r8]
    mov r8d, r9d
    mov r9d, eax
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    pop rdx
    pop rcx

.inc_drawn:
    inc edx
.next_line:
    inc r15d
    jmp .line_loop

    ; --- Interactive Prompt Bar at bottom (y0 + DEVTOOLS_H - 32, h = 32) ---
.paint_prompt:
    mov r13d, [rbp - 60]
    add r13d, DEVTOOLS_H - 32   ; prompt_y

    mov rdi, r12
    xor esi, esi
    mov edx, r13d
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 32
    mov r9d, DT_HDR_BG
    call fb_fill_rect

    ; Top 1px border (blue if focused, muted otherwise)
    mov r8d, DT_BORDER
    cmp dword [rbx + BS_CONSOLE_FOCUSED], 0
    je .pb_ok
    mov r8d, DT_ACCENT
.pb_ok:
    mov rdi, r12
    xor esi, esi
    mov edx, r13d
    mov ecx, [r12 + FB_WIDTH]
    call fb_draw_hline

    ; Prompt "> "
    mov rdi, r12
    mov esi, 12
    lea edx, [r13d + 8]
    lea rcx, [rel s_con_prompt]
    mov r8d, 2
    mov r9d, DT_ACCENT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Editable console input via shared field renderer (selection, caret, scroll)
    mov rdi, rbx
    mov esi, TE_FIELD_CONSOLE
    call layout_draw_devtools_field

.done:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Compact Pure-ASM x86-64 Machine-Code Disassembler
; ============================================================================

; da_puts(rdi=out, rsi=src, ecx=len) -> rax=new_out (clobbers rcx, rsi, rdi)
da_puts:
    mov rax, rdi
.cp:
    test ecx, ecx
    jz .done
    mov dl, [rsi]
    mov [rax], dl
    inc rsi
    inc rax
    dec ecx
    jmp .cp
.done:
    ret

; da_put_hex(rdi=out, rsi=val, edx=min_digits) -> rax=new_out
da_put_hex:
    push rdi
    mov byte [rdi], '0'
    mov byte [rdi + 1], 'x'
    mov rdi, rsi
    mov rsi, [rsp]
    add rsi, 2
    ; edx = min_digits
    call u64_to_hex
    pop rdi
    lea rax, [rdi + rax + 2]
    ret

; da_put_shex(rdi=out, rsi=signed_val, edx=always_plus) -> rax=new_out
da_put_shex:
    test rsi, rsi
    jns .pos
    mov byte [rdi], '-'
    inc rdi
    neg rsi
    mov edx, 1
    jmp da_put_hex
.pos:
    test edx, edx
    jz .no_plus
    mov byte [rdi], '+'
    inc rdi
.no_plus:
    mov edx, 1
    jmp da_put_hex

; da_put_reg64(rdi=out, esi=reg 0..15) -> rax=new_out
da_put_reg64:
    and esi, 15
    cmp esi, 8
    jae .hi
    lea ecx, [esi + esi * 2]
    lea rsi, [rel da_reg64]
    add rsi, rcx
    mov ecx, 3
    jmp da_puts
.hi:
    sub esi, 8
    lea rdx, [rel da_reg64_hi_len]
    movzx ecx, byte [rdx + rsi]
    lea eax, [esi + esi * 2]
    lea rsi, [rel da_reg64_hi]
    add rsi, rax
    jmp da_puts

; da_put_reg32(rdi=out, esi=reg 0..15) -> rax=new_out
da_put_reg32:
    and esi, 15
    cmp esi, 8
    jae .hi
    lea ecx, [esi + esi * 2]
    lea rsi, [rel da_reg32]
    add rsi, rcx
    mov ecx, 3
    jmp da_puts
.hi:
    sub esi, 8
    lea rdx, [rel da_reg32_hi_len]
    movzx ecx, byte [rdx + rsi]
    lea rdx, [rel da_reg32_hi]
    lea rsi, [rdx + rsi * 4]
    jmp da_puts

; da_put_reg8(rdi=out, esi=reg 0..15, edx=has_rex) -> rax=new_out
da_put_reg8:
    and esi, 15
    cmp esi, 8
    jae .hi
    test edx, edx
    jnz .rex_lo
    lea rdx, [rel da_reg8]
    lea rsi, [rdx + rsi * 2]
    mov ecx, 2
    jmp da_puts
.rex_lo:
    lea rdx, [rel da_reg8_rex_len]
    movzx ecx, byte [rdx + rsi]
    lea eax, [esi + esi * 2]
    lea rsi, [rel da_reg8_rex]
    add rsi, rax
    jmp da_puts
.hi:
    sub esi, 8
    lea rdx, [rel da_reg8_hi_len]
    movzx ecx, byte [rdx + rsi]
    lea rdx, [rel da_reg8_hi]
    lea rsi, [rdx + rsi * 4]
    jmp da_puts

; da_put_gpr(rdi=out, esi=reg 0..15, edx=rex) -> rax=new_out (64-bit if REX.W else 32-bit)
da_put_gpr:
    test edx, 8
    jnz da_put_reg64
    jmp da_put_reg32

; da_put_xmm(rdi=out, esi=reg 0..15) -> rax=new_out
da_put_xmm:
    xor edx, edx
; da_put_vec(rdi=out, esi=reg 0..15, edx=is_ymm) -> rax=new_out
da_put_vec:
    and esi, 15
    mov al, 'x'
    test edx, edx
    jz .vec_x
    mov al, 'y'
.vec_x:
    mov [rdi], al
    mov byte [rdi + 1], 'm'
    mov byte [rdi + 2], 'm'
    cmp esi, 10
    jae .two
    add sil, '0'
    mov [rdi + 3], sil
    lea rax, [rdi + 4]
    ret
.two:
    mov byte [rdi + 3], '1'
    sub esi, 10
    add sil, '0'
    mov [rdi + 4], sil
    lea rax, [rdi + 5]
    ret

; ============================================================================
; disasm_x64_one(rdi=code_base, rsi=offset, rdx=max_len, rcx=out_buf) -> rax=insn_len
; Decodes one x86-64 + SSE2 instruction at code_base+offset into NUL-terminated
; Intel syntax in out_buf (caller supplies >= 80 bytes). Never reads past max_len;
; falls back to "db 0xXX" (len=1) for any unrecognized or truncated byte.
; ============================================================================
disasm_x64_one:
    cmp rsi, rdx
    jb .start
    mov byte [rcx], 0
    xor eax, eax
    ret
.start:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; 6 pushes + 40 + 8 ret = 96 (16-byte aligned!)

    ; Stack locals:
    ; [rsp + 0]  = dword op (primary opcode after prefixes)
    ; [rsp + 4]  = dword modrm_or_op2
    ; [rsp + 8]  = qword tmp1
    ; [rsp + 16] = qword tmp2
    ; [rsp + 24] = dword pfx (0, 0x66, 0xF2, 0xF3)
    ; [rsp + 28] = dword rex (0 or 0x40..0x4F)
    ; [rsp + 32] = dword op2 (saved for SSE/0F)
    mov r12, rdi                ; code_base
    mov r13, rsi                ; start_off
    mov r14, rdx                ; max_len
    mov r15, rcx                ; out_buf_start
    mov rbx, rsi                ; cur_off
    mov rbp, rcx                ; out_cur

    mov dword [rsp + 24], 0     ; pfx = 0
    mov dword [rsp + 28], 0     ; rex = 0

    movzx eax, byte [r12 + rbx]
    inc rbx

    ; --- VEX 2-byte (0xC5) / 3-byte (0xC4) AVX2 / FMA prefix ---
    cmp al, 0xC5
    je .vex2
    cmp al, 0xC4
    je .vex3

    ; --- Optional SSE/operand legacy prefix: 0x66, 0xF2, 0xF3 ---
    cmp al, 0xF2
    je .got_pfx
    cmp al, 0xF3
    je .got_pfx
    cmp al, 0x66
    jne .chk_rex
.got_pfx:
    mov [rsp + 24], eax
    cmp rbx, r14
    jae .unknown
    movzx eax, byte [r12 + rbx]
    inc rbx

    ; --- Optional REX prefix: 0x40..0x4F ---
.chk_rex:
    cmp al, 0x40
    jb .got_op
    cmp al, 0x4F
    ja .got_op
    mov [rsp + 28], eax
    cmp rbx, r14
    jae .unknown
    movzx eax, byte [r12 + rbx]
    inc rbx

.got_op:
    mov [rsp], eax              ; primary opcode

    ; If a legacy SSE prefix (66/F2/F3) was present, require 0x0F escape
    cmp dword [rsp + 24], 0
    je .no_pfx_dispatch
    cmp al, 0x0F
    jne .unknown
    jmp .sse_0f

.no_pfx_dispatch:
    ; --- 0x0F two-byte escape (with or without REX) ---
    cmp al, 0x0F
    je .esc_0f

    ; --- 0x50..0x57: push r64 (respects REX.B) ---
    cmp al, 0x50
    jb .chk_single
    cmp al, 0x57
    ja .chk_pop
    mov rdi, rbp
    lea rsi, [rel da_s_push]
    mov ecx, 5
    call da_puts
    mov rdi, rax
    mov esi, [rsp]
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 1
    shl edx, 3
    or esi, edx
    call da_put_reg64
    mov rbp, rax
    jmp .finish

    ; --- 0x58..0x5F: pop r64 (respects REX.B) ---
.chk_pop:
    cmp al, 0x5F
    ja .chk_single
    mov rdi, rbp
    lea rsi, [rel da_s_pop]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp]
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 1
    shl edx, 3
    or esi, edx
    call da_put_reg64
    mov rbp, rax
    jmp .finish

.chk_single:
    ; --- 0x90: nop ---
    cmp al, 0x90
    jne .chk_cqo
    mov rdi, rbp
    lea rsi, [rel da_s_nop]
    mov ecx, 3
    call da_puts
    mov rbp, rax
    jmp .finish

.chk_cqo:
    ; --- 0x99: cqo (REX.W) / cdq (no REX.W) ---
    cmp al, 0x99
    jne .chk_ret
    mov rdi, rbp
    lea rsi, [rel da_s_cdq]
    test dword [rsp + 28], 8
    jz .cqo_put
    lea rsi, [rel da_s_cqo]
.cqo_put:
    mov ecx, 3
    call da_puts
    mov rbp, rax
    jmp .finish

.chk_ret:
    ; --- 0xC3: ret ---
    cmp al, 0xC3
    jne .chk_leave
    mov rdi, rbp
    lea rsi, [rel da_s_ret]
    mov ecx, 3
    call da_puts
    mov rbp, rax
    jmp .finish

.chk_leave:
    ; --- 0xC9: leave ---
    cmp al, 0xC9
    jne .chk_push8
    mov rdi, rbp
    lea rsi, [rel da_s_leave]
    mov ecx, 5
    call da_puts
    mov rbp, rax
    jmp .finish

.chk_push8:
    ; --- 0x6A imm8: push imm8 ---
    cmp al, 0x6A
    jne .chk_mov_imm
    cmp rbx, r14
    jae .unknown
    movsx rsi, byte [r12 + rbx]
    inc rbx
    mov [rsp + 8], rsi
    mov rdi, rbp
    lea rsi, [rel da_s_push]
    mov ecx, 5
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 8]
    xor edx, edx
    call da_put_shex
    mov rbp, rax
    jmp .finish

.chk_mov_imm:
    ; --- 0xB8..0xBF: movabs r64, imm64 (if REX.W) or mov r32, imm32 ---
    cmp al, 0xB8
    jb .chk_mov_mr
    cmp al, 0xBF
    ja .chk_mov_mr
    test dword [rsp + 28], 8
    jnz .movabs64
    lea rcx, [rbx + 4]
    cmp rcx, r14
    ja .unknown
    mov eax, [r12 + rbx]
    add rbx, 4
    mov [rsp + 8], rax
    mov rdi, rbp
    lea rsi, [rel da_s_mov]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp]
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 1
    shl edx, 3
    or esi, edx
    call da_put_reg32
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 8]
    mov edx, 1
    call da_put_hex
    mov rbp, rax
    jmp .finish
.movabs64:
    lea rcx, [rbx + 8]
    cmp rcx, r14
    ja .unknown
    mov rax, [r12 + rbx]
    add rbx, 8
    mov [rsp + 8], rax
    mov rdi, rbp
    lea rsi, [rel da_s_movabs]
    mov ecx, 7
    call da_puts
    mov rdi, rax
    mov esi, [rsp]
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 1
    shl edx, 3
    or esi, edx
    call da_put_reg64
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 8]
    mov edx, 1
    call da_put_hex
    mov rbp, rax
    jmp .finish

.chk_mov_mr:
    ; --- 0x89 /r: mov r/m, r ---
    cmp al, 0x89
    jne .chk_mov_rm
    cmp rbx, r14
    jae .unknown
    movzx eax, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], eax
    mov rdi, rbp
    lea rsi, [rel da_s_mov]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rbp, rax
    jmp .finish

.chk_mov_rm:
    ; --- 0x8B /r: mov r, r/m ---
    cmp al, 0x8B
    jne .chk_lea
    cmp rbx, r14
    jae .unknown
    movzx eax, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], eax
    mov rdi, rbp
    lea rsi, [rel da_s_mov]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.chk_lea:
    ; --- 0x8D /r: lea r, m ---
    cmp al, 0x8D
    jne .chk_test
    cmp rbx, r14
    jae .unknown
    movzx eax, byte [r12 + rbx]
    mov ecx, eax
    and ecx, 0xC0
    cmp ecx, 0xC0
    je .unknown
    inc rbx
    mov [rsp + 4], eax
    mov rdi, rbp
    lea rsi, [rel da_s_lea]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.chk_test:
    ; --- 0x85 /r: test r/m, r ---
    cmp al, 0x85
    jne .chk_alu_mr
    cmp rbx, r14
    jae .unknown
    movzx eax, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], eax
    mov rdi, rbp
    lea rsi, [rel da_s_test]
    mov ecx, 5
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rbp, rax
    jmp .finish

.chk_alu_mr:
    ; --- {01,09,11,19,21,29,31,39} /r: alu r/m, r ---
    mov ecx, eax
    and ecx, 0xC7
    cmp ecx, 0x01
    jne .chk_alu_rm
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx
    shr eax, 3
    and eax, 7
    lea rcx, [rel da_alu_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_alu_tab]
    lea rsi, [rsi + rax * 4]
    mov rdi, rbp
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rbp, rax
    jmp .finish

.chk_alu_rm:
    ; --- {03,0B,13,1B,23,2B,33,3B} /r: alu r, r/m ---
    mov ecx, eax
    and ecx, 0xC7
    cmp ecx, 0x03
    jne .chk_alu_i8
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx
    shr eax, 3
    and eax, 7
    lea rcx, [rel da_alu_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_alu_tab]
    lea rsi, [rsi + rax * 4]
    mov rdi, rbp
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.chk_alu_i8:
    ; --- 0x83 /reg imm8: alu r/m, imm8 ---
    cmp al, 0x83
    jne .chk_alu_i32
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx
    mov eax, edx
    shr eax, 3
    and eax, 7
    lea rcx, [rel da_alu_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_alu_tab]
    lea rsi, [rsi + rax * 4]
    mov rdi, rbp
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    cmp rbx, r14
    jae .unknown
    movsx rcx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 16], rcx
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 16]
    xor edx, edx
    call da_put_shex
    mov rbp, rax
    jmp .finish

.chk_alu_i32:
    ; --- 0x81 /reg imm32: alu r/m, imm32 ---
    cmp al, 0x81
    jne .chk_mov_i32
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx
    mov eax, edx
    shr eax, 3
    and eax, 7
    lea rcx, [rel da_alu_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_alu_tab]
    lea rsi, [rsi + rax * 4]
    mov rdi, rbp
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    lea rcx, [rbx + 4]
    cmp rcx, r14
    ja .unknown
    movsxd rcx, dword [r12 + rbx]
    add rbx, 4
    mov [rsp + 16], rcx
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 16]
    xor edx, edx
    call da_put_shex
    mov rbp, rax
    jmp .finish

.chk_mov_i32:
    ; --- 0xC7 /0 imm32: mov r/m, imm32 ---
    cmp al, 0xC7
    jne .chk_f7
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov eax, edx
    shr eax, 3
    and eax, 7
    test eax, eax
    jnz .unknown
    mov [rsp + 4], edx
    mov rdi, rbp
    lea rsi, [rel da_s_mov]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    lea rcx, [rbx + 4]
    cmp rcx, r14
    ja .unknown
    movsxd rcx, dword [r12 + rbx]
    add rbx, 4
    mov [rsp + 16], rcx
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 16]
    xor edx, edx
    call da_put_shex
    mov rbp, rax
    jmp .finish

.chk_f7:
    ; --- 0xFF /2 (call r/m64), /4 (jmp r/m64), /6 (push r/m64) ---
    cmp al, 0xFF
    jne .chk_f7_real
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx
    mov eax, edx
    shr eax, 3
    and eax, 7
    cmp eax, 6
    je .ff_push_op
    cmp eax, 2
    je .ff_call_op
    jmp .unknown
.ff_push_op:
    mov rdi, rbp
    lea rsi, [rel da_s_push]
    mov ecx, 5
    call da_puts
    jmp .ff_emit_op
.ff_call_op:
    mov rdi, rbp
    lea rsi, [rel da_s_call]
    mov ecx, 5
    call da_puts
.ff_emit_op:
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.chk_f7_real:
    ; --- 0xF7 /2..7: not/neg/mul/imul/div/idiv r/m ---
    cmp al, 0xF7
    jne .chk_shift_cl
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx
    mov eax, edx
    shr eax, 3
    and eax, 7
    cmp eax, 2
    jb .unknown
    lea rcx, [rel da_f7_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_f7_tab]
    lea rsi, [rsi + rax * 4]
    mov rdi, rbp
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.chk_shift_cl:
    ; --- 0xD3 /reg: shl/shr/sar r/m, cl ---
    cmp al, 0xD3
    jne .chk_shift_i8
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx
    mov eax, edx
    shr eax, 3
    and eax, 7
    lea rsi, [rel da_sh_tab]
    lea rsi, [rsi + rax * 4]
    mov rdi, rbp
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rdi, rax
    lea rsi, [rel da_s_comma_cl]
    mov ecx, 4
    call da_puts
    mov rbp, rax
    jmp .finish

.chk_shift_i8:
    ; --- 0xC1 /reg imm8: shl/shr/sar r/m, imm8 ---
    cmp al, 0xC1
    jne .chk_jcc8
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx
    mov eax, edx
    shr eax, 3
    and eax, 7
    lea rsi, [rel da_sh_tab]
    lea rsi, [rsi + rax * 4]
    mov rdi, rbp
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    cmp rbx, r14
    jae .unknown
    movzx rcx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 16], rcx
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 16]
    mov edx, 1
    call da_put_hex
    mov rbp, rax
    jmp .finish

.chk_jcc8:
    ; --- 0x70..0x7F rel8: jcc rel8 ---
    cmp al, 0x70
    jb .chk_jmp8
    cmp al, 0x7F
    ja .chk_jmp8
    cmp rbx, r14
    jae .unknown
    movsx rsi, byte [r12 + rbx]
    inc rbx
    mov [rsp + 8], rsi
    mov byte [rbp], 'j'
    inc rbp
    mov eax, [rsp]
    and eax, 0x0F
    lea rcx, [rel da_cc_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_cc_tab]
    lea rsi, [rsi + rax * 2]
    mov rdi, rbp
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov rsi, [rsp + 8]
    mov edx, 1
    call da_put_shex
    mov rbp, rax
    jmp .finish

.chk_jmp8:
    ; --- 0xEB rel8: jmp rel8 ---
    cmp al, 0xEB
    jne .chk_call32
    cmp rbx, r14
    jae .unknown
    movsx rsi, byte [r12 + rbx]
    inc rbx
    mov [rsp + 8], rsi
    mov rdi, rbp
    lea rsi, [rel da_s_jmp]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 8]
    mov edx, 1
    call da_put_shex
    mov rbp, rax
    jmp .finish

.chk_call32:
    ; --- 0xE8 rel32: call rel32 ---
    cmp al, 0xE8
    jne .chk_jmp32
    lea rcx, [rbx + 4]
    cmp rcx, r14
    ja .unknown
    movsxd rsi, dword [r12 + rbx]
    add rbx, 4
    mov [rsp + 8], rsi
    mov rdi, rbp
    lea rsi, [rel da_s_call]
    mov ecx, 5
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 8]
    mov edx, 1
    call da_put_shex
    mov rbp, rax
    jmp .finish

.chk_jmp32:
    ; --- 0xE9 rel32: jmp rel32 ---
    cmp al, 0xE9
    jne .chk_ff
    lea rcx, [rbx + 4]
    cmp rcx, r14
    ja .unknown
    movsxd rsi, dword [r12 + rbx]
    add rbx, 4
    mov [rsp + 8], rsi
    mov rdi, rbp
    lea rsi, [rel da_s_jmp]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov rsi, [rsp + 8]
    mov edx, 1
    call da_put_shex
    mov rbp, rax
    jmp .finish

.chk_ff:
    ; --- 0xFF /0 (inc), /1 (dec), /2 (call r/m64), /4 (jmp r/m64) ---
    cmp al, 0xFF
    jne .unknown
    cmp rbx, r14
    jae .unknown
    movzx eax, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], eax
    mov ecx, eax
    shr ecx, 3
    and ecx, 7
    cmp ecx, 0
    je .ff_inc
    cmp ecx, 1
    je .ff_dec
    cmp ecx, 2
    je .ff_call
    cmp ecx, 4
    je .ff_jmp
    jmp .unknown
.ff_inc:
    mov rdi, rbp
    lea rsi, [rel da_s_inc]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish
.ff_dec:
    mov rdi, rbp
    lea rsi, [rel da_s_dec]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish
.ff_call:
    mov rdi, rbp
    lea rsi, [rel da_s_call]
    mov ecx, 5
    call da_puts
    jmp .ff_rm64
.ff_jmp:
    mov rdi, rbp
    lea rsi, [rel da_s_jmp]
    mov ecx, 4
    call da_puts
.ff_rm64:
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    or edx, 8                   ; call/jmp r/m64 is always 64-bit
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

    ; ========================================================================
    ; 0x0F Two-Byte Escape (No 66/F2/F3 prefix; optional REX in [rsp+28])
    ; ========================================================================
.esc_0f:
    cmp rbx, r14
    jae .unknown
    movzx eax, byte [r12 + rbx]
    inc rbx
    mov [rsp + 32], eax         ; op2

    ; 0x0F 0x80..0x8F rel32: jcc rel32
    cmp al, 0x80
    jb .esc_0f_cmov
    cmp al, 0x8F
    ja .esc_0f_setcc
    lea rcx, [rbx + 4]
    cmp rcx, r14
    ja .unknown
    movsxd rsi, dword [r12 + rbx]
    add rbx, 4
    mov [rsp + 8], rsi
    mov byte [rbp], 'j'
    inc rbp
    mov eax, [rsp + 32]
    and eax, 0x0F
    lea rcx, [rel da_cc_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_cc_tab]
    lea rsi, [rsi + rax * 2]
    mov rdi, rbp
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov rsi, [rsp + 8]
    mov edx, 1
    call da_put_shex
    mov rbp, rax
    jmp .finish

.esc_0f_cmov:
    ; 0x0F 0x40..0x4F /r: cmovcc r, r/m
    cmp al, 0x40
    jb .esc_0f_sse_np
    cmp al, 0x4F
    ja .esc_0f_sse_np
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], ecx
    mov rdi, rbp
    lea rsi, [rel da_s_cmov]
    mov ecx, 4
    call da_puts
    mov rdi, rax
    mov eax, [rsp + 32]
    and eax, 0x0F
    lea rcx, [rel da_cc_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_cc_tab]
    lea rsi, [rsi + rax * 2]
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.esc_0f_sse_np:
    ; Unprefixed 0F SSE ops: ucomiss(2E), comiss(2F), xorps(57), andps(54), movaps(28/29)
    cmp al, 0x2E
    je .np_ucomiss
    cmp al, 0x2F
    je .np_comiss
    cmp al, 0x57
    je .np_xorps
    cmp al, 0x54
    je .np_andps
    cmp al, 0x28
    je .np_movaps_ld
    cmp al, 0x29
    je .np_movaps_st
    jmp .unknown
.np_ucomiss:
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], ecx
    lea rsi, [rel da_s_ucomiss]
    mov ecx, 8
    jmp .sse_fmt_xmm_rm
.np_comiss:
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], ecx
    lea rsi, [rel da_s_comiss]
    mov ecx, 7
    jmp .sse_fmt_xmm_rm
.np_xorps:
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], ecx
    lea rsi, [rel da_s_xorps]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.np_andps:
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], ecx
    lea rsi, [rel da_s_andps]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.np_movaps_ld:
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], ecx
    lea rsi, [rel da_s_movaps]
    mov ecx, 7
    jmp .sse_fmt_xmm_rm
.np_movaps_st:
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], ecx
    lea rsi, [rel da_s_movaps]
    mov ecx, 7
    jmp .sse_fmt_rm_xmm

.esc_0f_setcc:
    ; 0x0F 0x90..0x9F /r (reg): setcc r8
    cmp al, 0x90
    jb .unknown
    cmp al, 0x9F
    ja .esc_0f_imul
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    mov edx, ecx
    and edx, 0xC0
    cmp edx, 0xC0
    jne .unknown
    inc rbx
    mov [rsp + 4], ecx
    mov rdi, rbp
    lea rsi, [rel da_s_set]
    mov ecx, 3
    call da_puts
    mov rdi, rax
    mov eax, [rsp + 32]
    and eax, 0x0F
    lea rcx, [rel da_cc_len]
    movzx ecx, byte [rcx + rax]
    lea rsi, [rel da_cc_tab]
    lea rsi, [rsi + rax * 2]
    call da_puts
    mov byte [rax], ' '
    lea rdi, [rax + 1]
    mov esi, [rsp + 4]
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 1
    shl ecx, 3
    or esi, ecx
    call da_put_reg8
    mov rbp, rax
    jmp .finish

.esc_0f_imul:
    ; 0x0F 0xAF /r: imul r, r/m
    cmp al, 0xAF
    jne .esc_0f_movzx
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], ecx
    mov rdi, rbp
    lea rsi, [rel da_s_imul]
    mov ecx, 5
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.esc_0f_movzx:
    ; 0x0F 0xB6 /r (reg): movzx r, r8
    cmp al, 0xB6
    je .do_mvzx
    cmp al, 0xBE
    jne .unknown
    lea rsi, [rel da_s_movsx]
    jmp .do_mvx_go
.do_mvzx:
    lea rsi, [rel da_s_movzx]
.do_mvx_go:
    cmp rbx, r14
    jae .unknown
    movzx ecx, byte [r12 + rbx]
    mov edx, ecx
    and edx, 0xC0
    cmp edx, 0xC0
    jne .unknown
    inc rbx
    mov [rsp + 4], ecx
    mov rdi, rbp
    mov ecx, 6
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 1
    shl ecx, 3
    or esi, ecx
    call da_put_reg8
    mov rbp, rax
    jmp .finish

    ; ========================================================================
    ; SSE / SSE2 Prefixed Instructions: {F2, F3, 66} [REX] 0F <op2> <modrm>
    ; ========================================================================
.sse_0f:
    lea rcx, [rbx + 2]
    cmp rcx, r14
    ja .unknown
    movzx eax, byte [r12 + rbx]
    movzx edx, byte [r12 + rbx + 1]
    add rbx, 2
    mov [rsp + 32], eax         ; op2
    mov [rsp + 4], edx          ; modrm

    mov ecx, [rsp + 24]         ; pfx
    cmp ecx, 0xF2
    je .sse_f2
    cmp ecx, 0xF3
    je .sse_f3
    cmp ecx, 0x66
    je .sse_66
    jmp .unknown

.sse_f2:
    cmp al, 0x10
    je .f2_movsd_ld
    cmp al, 0x11
    je .f2_movsd_st
    cmp al, 0x51
    je .f2_sqrtsd
    cmp al, 0x58
    je .f2_addsd
    cmp al, 0x59
    je .f2_mulsd
    cmp al, 0x5A
    je .f2_cvtsd2ss
    cmp al, 0x5C
    je .f2_subsd
    cmp al, 0x5D
    je .f2_minsd
    cmp al, 0x5E
    je .f2_divsd
    cmp al, 0x5F
    je .f2_maxsd
    cmp al, 0x2A
    je .f2_cvtsi2sd
    cmp al, 0x2C
    je .f2_cvttsd2si
    cmp al, 0x2D
    je .f2_cvtsd2si
    jmp .unknown
.f2_movsd_ld:
    lea rsi, [rel da_s_movsd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f2_movsd_st:
    lea rsi, [rel da_s_movsd]
    mov ecx, 6
    jmp .sse_fmt_rm_xmm
.f2_sqrtsd:
    lea rsi, [rel da_s_sqrtsd]
    mov ecx, 7
    jmp .sse_fmt_xmm_rm
.f2_addsd:
    lea rsi, [rel da_s_addsd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f2_mulsd:
    lea rsi, [rel da_s_mulsd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f2_cvtsd2ss:
    lea rsi, [rel da_s_cvtsd2ss]
    mov ecx, 9
    jmp .sse_fmt_xmm_rm
.f2_subsd:
    lea rsi, [rel da_s_subsd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f2_minsd:
    lea rsi, [rel da_s_minsd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f2_divsd:
    lea rsi, [rel da_s_divsd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f2_maxsd:
    lea rsi, [rel da_s_maxsd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f2_cvtsi2sd:
    lea rsi, [rel da_s_cvtsi2sd]
    mov ecx, 9
    jmp .sse_fmt_xmm_gpr
.f2_cvttsd2si:
    lea rsi, [rel da_s_cvttsd2si]
    mov ecx, 10
    jmp .sse_fmt_gpr_xmm
.f2_cvtsd2si:
    lea rsi, [rel da_s_cvtsd2si]
    mov ecx, 9
    jmp .sse_fmt_gpr_xmm

.sse_f3:
    cmp al, 0x10
    je .f3_movss_ld
    cmp al, 0x11
    je .f3_movss_st
    cmp al, 0x51
    je .f3_sqrtss
    cmp al, 0x58
    je .f3_addss
    cmp al, 0x59
    je .f3_mulss
    cmp al, 0x5A
    je .f3_cvtss2sd
    cmp al, 0x5C
    je .f3_subss
    cmp al, 0x5D
    je .f3_minss
    cmp al, 0x5E
    je .f3_divss
    cmp al, 0x5F
    je .f3_maxss
    cmp al, 0x2A
    je .f3_cvtsi2ss
    cmp al, 0x2C
    je .f3_cvttss2si
    cmp al, 0x2D
    je .f3_cvtss2si
    jmp .unknown
.f3_movss_ld:
    lea rsi, [rel da_s_movss]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f3_movss_st:
    lea rsi, [rel da_s_movss]
    mov ecx, 6
    jmp .sse_fmt_rm_xmm
.f3_sqrtss:
    lea rsi, [rel da_s_sqrtss]
    mov ecx, 7
    jmp .sse_fmt_xmm_rm
.f3_addss:
    lea rsi, [rel da_s_addss]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f3_mulss:
    lea rsi, [rel da_s_mulss]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f3_cvtss2sd:
    lea rsi, [rel da_s_cvtss2sd]
    mov ecx, 9
    jmp .sse_fmt_xmm_rm
.f3_subss:
    lea rsi, [rel da_s_subss]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f3_minss:
    lea rsi, [rel da_s_minss]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f3_divss:
    lea rsi, [rel da_s_divss]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f3_maxss:
    lea rsi, [rel da_s_maxss]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.f3_cvtsi2ss:
    lea rsi, [rel da_s_cvtsi2ss]
    mov ecx, 9
    jmp .sse_fmt_xmm_gpr
.f3_cvttss2si:
    lea rsi, [rel da_s_cvttss2si]
    mov ecx, 10
    jmp .sse_fmt_gpr_xmm
.f3_cvtss2si:
    lea rsi, [rel da_s_cvtss2si]
    mov ecx, 9
    jmp .sse_fmt_gpr_xmm

.sse_66:
    cmp al, 0x2E
    je .s66_ucomisd
    cmp al, 0x2F
    je .s66_comisd
    cmp al, 0x54
    je .s66_andpd
    cmp al, 0x57
    je .s66_xorpd
    cmp al, 0xEF
    je .s66_pxor
    cmp al, 0x28
    je .s66_movapd_ld
    cmp al, 0x29
    je .s66_movapd_st
    cmp al, 0x6F
    je .s66_movdqa_ld
    cmp al, 0x7F
    je .s66_movdqa_st
    cmp al, 0x6E
    je .s66_movdq_ld
    cmp al, 0x7E
    je .s66_movdq_st
    jmp .unknown
.s66_ucomisd:
    lea rsi, [rel da_s_ucomisd]
    mov ecx, 8
    jmp .sse_fmt_xmm_rm
.s66_comisd:
    lea rsi, [rel da_s_comisd]
    mov ecx, 7
    jmp .sse_fmt_xmm_rm
.s66_andpd:
    lea rsi, [rel da_s_andpd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.s66_xorpd:
    lea rsi, [rel da_s_xorpd]
    mov ecx, 6
    jmp .sse_fmt_xmm_rm
.s66_pxor:
    lea rsi, [rel da_s_pxor]
    mov ecx, 5
    jmp .sse_fmt_xmm_rm
.s66_movapd_ld:
    lea rsi, [rel da_s_movapd]
    mov ecx, 7
    jmp .sse_fmt_xmm_rm
.s66_movapd_st:
    lea rsi, [rel da_s_movapd]
    mov ecx, 7
    jmp .sse_fmt_rm_xmm
.s66_movdqa_ld:
    lea rsi, [rel da_s_movdqa]
    mov ecx, 7
    jmp .sse_fmt_xmm_rm
.s66_movdqa_st:
    lea rsi, [rel da_s_movdqa]
    mov ecx, 7
    jmp .sse_fmt_rm_xmm
.s66_movdq_ld:
    lea rsi, [rel da_s_movd]
    test dword [rsp + 28], 8
    jz .s66_mdq_l1
    lea rsi, [rel da_s_movq]
.s66_mdq_l1:
    mov ecx, 5
    jmp .sse_fmt_xmm_gpr
.s66_movdq_st:
    lea rsi, [rel da_s_movd]
    test dword [rsp + 28], 8
    jz .s66_mdq_s1
    lea rsi, [rel da_s_movq]
.s66_mdq_s1:
    mov ecx, 5
    jmp .sse_fmt_gprrm_xmm

    ; --- Shared SSE2 operand formatters (rsi=mnem, ecx=len, [rsp+4]=modrm, [rsp+28]=rex) ---
.sse_fmt_xmm_rm:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    call da_put_xmm
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_xmm
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.sse_fmt_rm_xmm:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_xmm
    test rax, rax
    jz .unknown
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    call da_put_xmm
    mov rbp, rax
    jmp .finish

.sse_fmt_xmm_gpr:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    call da_put_xmm
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.sse_fmt_gpr_xmm:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    mov ecx, edx
    and ecx, 4
    shl ecx, 1
    or esi, ecx
    call da_put_gpr
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_xmm
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

.sse_fmt_gprrm_xmm:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    call .emit_rm_gpr
    test rax, rax
    jz .unknown
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    call da_put_xmm
    mov rbp, rax
    jmp .finish

    ; --- Internal ModRM r/m emitters (rdi=out, esi=modrm, edx=rex; uses r12/rbx/r14) ---
.emit_rm_gpr:
    mov ecx, esi
    shr ecx, 6
    and ecx, 3
    cmp ecx, 3
    jne .emit_rm_mem
    and esi, 7
    mov ecx, edx
    and ecx, 1
    shl ecx, 3
    or esi, ecx
    jmp da_put_gpr

.emit_rm_xmm:
    xor ecx, ecx
.emit_rm_vec:
    mov r8d, ecx                ; save is_ymm (0=xmm, 1=ymm)
    mov ecx, esi
    shr ecx, 6
    and ecx, 3
    cmp ecx, 3
    jne .emit_rm_mem
    and esi, 7
    mov ecx, edx
    and ecx, 1
    shl ecx, 3
    or esi, ecx
    mov edx, r8d
    jmp da_put_vec

    ; ========================================================================
    ; VEX 2-byte (0xC5) & 3-byte (0xC4) AVX2 / FMA Decoder
    ; Normalized state:
    ;   [rsp + 28] = rex (bit3=W, bit2=!R, bit1=!X, bit0=!B)
    ;   [rsp + 8]  = vex_v (0..15)
    ;   [rsp + 12] = vex_L (0=xmm, 1=ymm)
    ;   [rsp + 16] = vex_m (1=0F, 2=0F38, 3=0F3A)
    ;   [rsp + 20] = vex_pp (0=none, 1=66, 2=F3, 3=F2)
    ;   [rsp + 32] = vex_op
    ; ========================================================================
.vex2:
    lea rcx, [rbx + 2]
    cmp rcx, r14
    ja .unknown
    movzx eax, byte [r12 + rbx]         ; b1 = R vvvv L pp
    movzx edx, byte [r12 + rbx + 1]     ; op
    add rbx, 2
    mov [rsp + 32], edx
    mov dword [rsp + 16], 1             ; mmmmm = 1 (0F)
    ; rex = ((!R) << 2)
    xor ecx, ecx
    test eax, 0x80
    jnz .v2_r_ok
    or ecx, 4
.v2_r_ok:
    mov [rsp + 28], ecx
    mov ecx, eax
    shr ecx, 3
    not ecx
    and ecx, 15
    mov [rsp + 8], ecx                  ; vvvv
    mov ecx, eax
    shr ecx, 2
    and ecx, 1
    mov [rsp + 12], ecx                 ; L
    and eax, 3
    mov [rsp + 20], eax                 ; pp
    jmp .vex_dispatch

.vex3:
    lea rcx, [rbx + 3]
    cmp rcx, r14
    ja .unknown
    movzx eax, byte [r12 + rbx]         ; b1 = R X B mmmmm
    movzx edx, byte [r12 + rbx + 1]     ; b2 = W vvvv L pp
    movzx ecx, byte [r12 + rbx + 2]     ; op
    add rbx, 3
    mov [rsp + 32], ecx
    mov ecx, eax
    and ecx, 0x1F
    mov [rsp + 16], ecx                 ; mmmmm
    ; Build normalized rex: bit3=W, bit2=!R, bit1=!X, bit0=!B
    xor r8d, r8d
    test eax, 0x80
    jnz .v3_r
    or r8d, 4
.v3_r:
    test eax, 0x40
    jnz .v3_x
    or r8d, 2
.v3_x:
    test eax, 0x20
    jnz .v3_b
    or r8d, 1
.v3_b:
    test edx, 0x80
    jz .v3_w
    or r8d, 8
.v3_w:
    mov [rsp + 28], r8d
    mov ecx, edx
    shr ecx, 3
    not ecx
    and ecx, 15
    mov [rsp + 8], ecx                  ; vvvv
    mov ecx, edx
    shr ecx, 2
    and ecx, 1
    mov [rsp + 12], ecx                 ; L
    and edx, 3
    mov [rsp + 20], edx                 ; pp

.vex_dispatch:
    mov eax, [rsp + 32]                 ; op
    mov ecx, [rsp + 16]                 ; mmmmm
    mov edx, [rsp + 20]                 ; pp

    cmp ecx, 1
    je .vex_m1
    cmp ecx, 2
    je .vex_m2
    cmp ecx, 3
    je .vex_m3
    jmp .unknown

.vex_m1:
    ; Map 0F, pp == 0 (packed single-precision AVX + vzeroupper)
    test edx, edx
    jnz .unknown
    cmp al, 0x77
    jne .vm1_modrm
    ; vzeroupper (L=0) / vzeroall (L=1) — NO ModRM!
    lea rsi, [rel da_s_vzeroupper]
    mov ecx, 10
    cmp dword [rsp + 12], 0
    je .vzu_put
    lea rsi, [rel da_s_vzeroall]
    mov ecx, 8
.vzu_put:
    mov rdi, rbp
    call da_puts
    mov rbp, rax
    jmp .finish

.vm1_modrm:
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx                  ; modrm

    cmp al, 0x10
    je .vx_vmovups_ld
    cmp al, 0x11
    je .vx_vmovups_st
    cmp al, 0x28
    je .vx_vmovaps_ld
    cmp al, 0x29
    je .vx_vmovaps_st
    cmp al, 0x51
    je .vx_vsqrtps
    cmp al, 0x54
    je .vx_vandps
    cmp al, 0x56
    je .vx_vorps
    cmp al, 0x57
    je .vx_vxorps
    cmp al, 0x58
    je .vx_vaddps
    cmp al, 0x59
    je .vx_vmulps
    cmp al, 0x5C
    je .vx_vsubps
    cmp al, 0x5D
    je .vx_vminps
    cmp al, 0x5E
    je .vx_vdivps
    cmp al, 0x5F
    je .vx_vmaxps
    cmp al, 0xC2
    je .vx_vcmpps
    jmp .unknown

.vx_vmovups_ld:
    lea rsi, [rel da_s_vmovups]
    mov ecx, 8
    jmp .vex_fmt_2op
.vx_vmovups_st:
    lea rsi, [rel da_s_vmovups]
    mov ecx, 8
    jmp .vex_fmt_2op_st
.vx_vmovaps_ld:
    lea rsi, [rel da_s_vmovaps]
    mov ecx, 8
    jmp .vex_fmt_2op
.vx_vmovaps_st:
    lea rsi, [rel da_s_vmovaps]
    mov ecx, 8
    jmp .vex_fmt_2op_st
.vx_vsqrtps:
    lea rsi, [rel da_s_vsqrtps]
    mov ecx, 8
    jmp .vex_fmt_2op
.vx_vandps:
    lea rsi, [rel da_s_vandps]
    mov ecx, 7
    jmp .vex_fmt_3op
.vx_vorps:
    lea rsi, [rel da_s_vorps]
    mov ecx, 6
    jmp .vex_fmt_3op
.vx_vxorps:
    lea rsi, [rel da_s_vxorps]
    mov ecx, 7
    jmp .vex_fmt_3op
.vx_vaddps:
    lea rsi, [rel da_s_vaddps]
    mov ecx, 7
    jmp .vex_fmt_3op
.vx_vmulps:
    lea rsi, [rel da_s_vmulps]
    mov ecx, 7
    jmp .vex_fmt_3op
.vx_vsubps:
    lea rsi, [rel da_s_vsubps]
    mov ecx, 7
    jmp .vex_fmt_3op
.vx_vminps:
    lea rsi, [rel da_s_vminps]
    mov ecx, 7
    jmp .vex_fmt_3op
.vx_vdivps:
    lea rsi, [rel da_s_vdivps]
    mov ecx, 7
    jmp .vex_fmt_3op
.vx_vmaxps:
    lea rsi, [rel da_s_vmaxps]
    mov ecx, 7
    jmp .vex_fmt_3op
.vx_vcmpps:
    lea rsi, [rel da_s_vcmpps]
    mov ecx, 7
    jmp .vex_fmt_3op_i8

.vex_m2:
    ; Map 0F38, pp == 1 (66): FMA3 & vbroadcastss
    cmp edx, 1
    jne .unknown
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx                  ; modrm

    cmp al, 0x18
    je .vx_vbroadcastss
    test dword [rsp + 28], 8            ; W=0 for single-precision ps
    jnz .unknown
    cmp al, 0xB8
    je .vx_vfmadd231ps
    cmp al, 0x98
    je .vx_vfmadd132ps
    cmp al, 0xA8
    je .vx_vfmadd213ps
    cmp al, 0xBA
    je .vx_vfmsub231ps
    jmp .unknown

.vx_vbroadcastss:
    lea rsi, [rel da_s_vbroadcastss]
    mov ecx, 13
    jmp .vex_fmt_bcast
.vx_vfmadd231ps:
    lea rsi, [rel da_s_vfmadd231ps]
    mov ecx, 12
    jmp .vex_fmt_3op
.vx_vfmadd132ps:
    lea rsi, [rel da_s_vfmadd132ps]
    mov ecx, 12
    jmp .vex_fmt_3op
.vx_vfmadd213ps:
    lea rsi, [rel da_s_vfmadd213ps]
    mov ecx, 12
    jmp .vex_fmt_3op
.vx_vfmsub231ps:
    lea rsi, [rel da_s_vfmsub231ps]
    mov ecx, 12
    jmp .vex_fmt_3op

.vex_m3:
    ; Map 0F3A, pp == 1 (66): vblendvps
    cmp edx, 1
    jne .unknown
    cmp al, 0x4A
    jne .unknown
    cmp rbx, r14
    jae .unknown
    movzx edx, byte [r12 + rbx]
    inc rbx
    mov [rsp + 4], edx                  ; modrm
    lea rsi, [rel da_s_vblendvps]
    mov ecx, 10
    jmp .vex_fmt_4op_reg

    ; --- Shared VEX operand formatters ---
    ; 2-op: mnem reg, r/m
.vex_fmt_2op:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    mov edx, [rsp + 12]                 ; is_ymm
    call da_put_vec
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    mov ecx, [rsp + 12]
    call .emit_rm_vec
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

    ; 2-op store: mnem r/m, reg
.vex_fmt_2op_st:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    mov ecx, [rsp + 12]
    call .emit_rm_vec
    test rax, rax
    jz .unknown
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    mov edx, [rsp + 12]
    call da_put_vec
    mov rbp, rax
    jmp .finish

    ; vbroadcastss: mnem ymm/xmm, xmm/m32
.vex_fmt_bcast:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    mov edx, [rsp + 12]
    call da_put_vec
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    xor ecx, ecx                        ; source reg is xmm
    call .emit_rm_vec
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

    ; 3-op: mnem reg, vvvv, r/m
.vex_fmt_3op:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    mov edx, [rsp + 12]
    call da_put_vec
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 8]                  ; vvvv
    mov edx, [rsp + 12]
    call da_put_vec
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    mov ecx, [rsp + 12]
    call .emit_rm_vec
    test rax, rax
    jz .unknown
    mov rbp, rax
    jmp .finish

    ; 3-op + imm8: mnem reg, vvvv, r/m, imm8 (vcmpps)
.vex_fmt_3op_i8:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    mov edx, [rsp + 12]
    call da_put_vec
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 8]
    mov edx, [rsp + 12]
    call da_put_vec
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    mov ecx, [rsp + 12]
    call .emit_rm_vec
    test rax, rax
    jz .unknown
    cmp rbx, r14
    jae .unknown
    movzx r8d, byte [r12 + rbx]
    inc rbx
    push r8
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    pop rsi
    mov rdi, rax
    mov edx, 1
    call da_put_hex
    mov rbp, rax
    jmp .finish

    ; 4-op reg (vblendvps): mnem reg, vvvv, r/m, imm4_reg
.vex_fmt_4op_reg:
    mov rdi, rbp
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    shr esi, 3
    and esi, 7
    mov edx, [rsp + 28]
    and edx, 4
    shl edx, 1
    or esi, edx
    mov edx, [rsp + 12]
    call da_put_vec
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 8]
    mov edx, [rsp + 12]
    call da_put_vec
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    mov rdi, rax
    mov esi, [rsp + 4]
    mov edx, [rsp + 28]
    mov ecx, [rsp + 12]
    call .emit_rm_vec
    test rax, rax
    jz .unknown
    cmp rbx, r14
    jae .unknown
    movzx r8d, byte [r12 + rbx]
    inc rbx
    shr r8d, 4
    and r8d, 15
    push r8
    mov rdi, rax
    lea rsi, [rel da_s_comma_sp]
    mov ecx, 2
    call da_puts
    pop rsi
    mov rdi, rax
    mov edx, [rsp + 12]
    call da_put_vec
    mov rbp, rax
    jmp .finish

.emit_rm_mem:
    ; ecx = mod (0..2), esi = modrm, edx = rex
    push r9
    push r10
    push r11                    ; 3 pushes + ret = 32B (16B aligned)
    mov r9d, ecx                ; mod
    mov r10d, esi
    and r10d, 7                 ; rm (0..7)
    mov r11d, edx               ; rex

    cmp r10d, 4
    je .rm_sib

    ; Non-SIB addressing
    cmp r9d, 0
    jne .rm_nonsib_disp
    cmp r10d, 5
    je .rm_rip_rel
    mov byte [rdi], '['
    inc rdi
    mov esi, r10d
    mov ecx, r11d
    and ecx, 1
    shl ecx, 3
    or esi, ecx
    call da_put_reg64
    mov byte [rax], ']'
    inc rax
    jmp .rm_ret

.rm_rip_rel:
    lea rax, [rbx + 4]
    cmp rax, r14
    ja .rm_bad
    movsxd r9, dword [r12 + rbx]
    add rbx, 4
    mov byte [rdi], '['
    inc rdi
    lea rsi, [rel da_s_rip]
    mov ecx, 3
    call da_puts
    test r9, r9
    jz .rm_close
    mov rdi, rax
    mov rsi, r9
    mov edx, 1
    call da_put_shex
    jmp .rm_close

.rm_nonsib_disp:
    cmp r9d, 1
    jne .rm_d32
    cmp rbx, r14
    jae .rm_bad
    movsx r9, byte [r12 + rbx]
    inc rbx
    jmp .rm_emit_base
.rm_d32:
    lea rax, [rbx + 4]
    cmp rax, r14
    ja .rm_bad
    movsxd r9, dword [r12 + rbx]
    add rbx, 4
.rm_emit_base:
    mov byte [rdi], '['
    inc rdi
    mov esi, r10d
    mov ecx, r11d
    and ecx, 1
    shl ecx, 3
    or esi, ecx
    call da_put_reg64
    test r9, r9
    jz .rm_close
    mov rdi, rax
    mov rsi, r9
    mov edx, 1
    call da_put_shex
    jmp .rm_close

.rm_sib:
    cmp rbx, r14
    jae .rm_bad
    movzx r10d, byte [r12 + rbx]    ; r10d = sib
    inc rbx
    ; mod==0 && base==5 (disp32 without base) -> fallback cleanly
    mov eax, r10d
    and eax, 7
    cmp r9d, 0
    jne .sib_disp
    cmp eax, 5
    je .rm_bad
    xor r8d, r8d                    ; disp = 0
    jmp .sib_emit
.sib_disp:
    cmp r9d, 1
    jne .sib_d32
    cmp rbx, r14
    jae .rm_bad
    movsx r8, byte [r12 + rbx]
    inc rbx
    jmp .sib_emit
.sib_d32:
    lea rax, [rbx + 4]
    cmp rax, r14
    ja .rm_bad
    movsxd r8, dword [r12 + rbx]
    add rbx, 4
.sib_emit:
    ; Save disp in r9 (r9 was mod, no longer needed!)
    mov r9, r8
    mov byte [rdi], '['
    inc rdi
    ; Base register = (sib & 7) | ((rex & 1) << 3)
    mov esi, r10d
    and esi, 7
    mov ecx, r11d
    and ecx, 1
    shl ecx, 3
    or esi, ecx
    call da_put_reg64
    ; Index register = ((sib >> 3) & 7) | ((rex & 2) << 2); index==4 means no index
    mov esi, r10d
    shr esi, 3
    and esi, 7
    mov ecx, r11d
    and ecx, 2
    shl ecx, 2
    or esi, ecx
    cmp esi, 4
    je .sib_chk_disp
    mov byte [rax], '+'
    lea rdi, [rax + 1]
    call da_put_reg64
    mov ecx, r10d
    shr ecx, 6
    test ecx, ecx
    jz .sib_chk_disp
    mov byte [rax], '*'
    mov dl, '2'
    cmp ecx, 1
    je .sib_sc
    mov dl, '4'
    cmp ecx, 2
    je .sib_sc
    mov dl, '8'
.sib_sc:
    mov [rax + 1], dl
    add rax, 2
.sib_chk_disp:
    test r9, r9
    jz .rm_close
    mov rdi, rax
    mov rsi, r9
    mov edx, 1
    call da_put_shex
.rm_close:
    mov byte [rax], ']'
    inc rax
.rm_ret:
    pop r11
    pop r10
    pop r9
    ret
.rm_bad:
    xor eax, eax
    pop r11
    pop r10
    pop r9
    ret

.unknown:
    ; Fallback: "db 0xXX" and consume exactly 1 byte
    mov rdi, r15
    lea rsi, [rel da_s_db]
    mov ecx, 5
    call da_puts
    movzx edi, byte [r12 + r13]
    mov rsi, rax
    mov edx, 2
    call u64_to_hex
    lea rbp, [r15 + 7]
    lea rbx, [r13 + 1]

.finish:
    mov byte [rbp], 0
    mov rax, rbx
    sub rax, r13
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; devtools_set_wgsl_jit_cb(rdi=count_fn, rsi=entry_fn)
; Registers optional WebGPU WGSL AVX2 JIT inspection callbacks without circular deps.
; ============================================================================
devtools_set_wgsl_jit_cb:
    mov [rel g_wgsl_count_fn], rdi
    mov [rel g_wgsl_entry_fn], rsi
    ret

; Internal: dt_jit_total_count() -> eax = js_jit_count + wgsl_jit_count
dt_jit_total_count:
    push rbx
    call js_jit_get_count
    mov ebx, eax
    mov rax, [rel g_wgsl_count_fn]
    test rax, rax
    jz .done
    call rax
    add ebx, eax
.done:
    mov eax, ebx
    pop rbx
    ret

; Internal: dt_jit_get_entry(edi=idx, rsi=out_jitinfo) -> rax (0 ok, -1 err)
dt_jit_get_entry:
    push rbx
    push r12
    sub rsp, 8
    mov ebx, edi
    mov r12, rsi
    call js_jit_get_count
    cmp ebx, eax
    jl .is_js
    sub ebx, eax
    mov rdx, [rel g_wgsl_entry_fn]
    test rdx, rdx
    jz .err
    mov edi, ebx
    mov rsi, r12
    call rdx
    add rsp, 8
    pop r12
    pop rbx
    ret
.is_js:
    mov edi, ebx
    mov rsi, r12
    call js_jit_get_entry
    add rsp, 8
    pop r12
    pop rbx
    ret
.err:
    mov rax, -1
    add rsp, 8
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: dt_paint_jit(rdi=state_ptr, esi=y0)
; Renders 4th DevTools tab: Compiled W^X Functions (JS/WASM/WGSL AVX2) + Disasm + Debugger Bar.
; ============================================================================
dt_paint_jit:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 392                ; 392 % 16 == 8 -> 16-byte aligned!

    ; Locals:
    ; [rbp - 48]  = state_ptr
    ; [rbp - 56]  = fb_ptr
    ; [rbp - 60]  = y0
    ; [rbp - 64]  = fn_count
    ; [rbp - 68]  = sel_idx
    ; [rbp - 72]  = row_i
    ; [rbp - 76]  = row_y
    ; [rbp - 80]  = code_off
    ; [rbp - 84]  = insn_idx
    ; [rbp - 88]  = drawn_rows
    ; [rbp - 92]  = insn_len
    ; [rbp - 96]  = scroll_off
    ; [rbp - 160] = jitinfo (64B)
    ; [rbp - 224] = sel_jitinfo (64B)
    ; [rbp - 320] = mnem_buf (96B)
    ; [rbp - 432] = fmt_buf (112B)
    mov [rbp - 48], rdi
    mov [rbp - 60], esi
    mov rbx, rdi
    lea r12, [rbx + BS_FB]
    mov [rbp - 56], r12

    ; Vertical column divider at x = DT_JIT_SPLIT_X (468), stops above 28px Debugger bar
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X
    mov edx, [rbp - 60]
    add edx, DT_HDR_H
    mov ecx, 1
    mov r8d, DEVTOOLS_H - DT_HDR_H - 28
    mov r9d, DT_BORDER
    call fb_fill_rect

    ; Horizontal sub-header divider across full width at y0 + 54
    mov rdi, r12
    xor esi, esi
    mov edx, [rbp - 60]
    add edx, 54
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, DT_BORDER
    call fb_draw_hline

    ; Left column header: "Compiled W^X Functions"
    mov rdi, r12
    mov esi, 12
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rel s_jit_hdr_l]
    mov r8d, 22
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; W^X badge pill: "PROT_READ | PROT_EXEC (W^X)" in #7EE787
    mov rdi, r12
    mov esi, 200
    mov edx, [rbp - 60]
    add edx, 34
    mov ecx, 232
    mov r8d, 18
    mov r9d, DT_BADGE_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 208
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rel s_jit_badge]
    mov r8d, 27
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Query live compiled JIT function count (JS + WASM + WGSL AVX2)
    call dt_jit_total_count
    mov [rbp - 64], eax
    test eax, eax
    jg .has_fns

    ; Empty state: left & right hints
    mov rdi, r12
    mov esi, 12
    mov edx, [rbp - 60]
    add edx, 68
    lea rcx, [rel s_jit_empty1]
    mov r8d, 30
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 12
    mov edx, [rbp - 60]
    add edx, 90
    lea rcx, [rel s_jit_empty2]
    mov r8d, 54
    mov r9d, DT_DIM
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 8
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rel s_jit_dis_idle]
    mov r8d, 23
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 8
    mov edx, [rbp - 60]
    add edx, 68
    lea rcx, [rel s_jit_dis_wait]
    mov r8d, 31
    mov r9d, DT_DIM
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .paint_dbg_bar

.has_fns:
    ; Clamp selected function index to [0..fn_count-1]
    mov ecx, [rel g_jit_sel_idx]
    test ecx, ecx
    jns .sel_ge0
    xor ecx, ecx
.sel_ge0:
    cmp ecx, eax
    jl .sel_ok
    lea ecx, [eax - 1]
.sel_ok:
    mov [rel g_jit_sel_idx], ecx
    mov [rbp - 68], ecx

    ; --- Left Column: List up to 8 compiled functions ---
    mov dword [rbp - 72], 0
.fn_loop:
    mov r13d, [rbp - 72]
    cmp r13d, [rbp - 64]
    jge .paint_disasm
    cmp r13d, 8
    jge .paint_disasm

    mov edi, r13d
    lea rsi, [rbp - 160]
    call dt_jit_get_entry
    test rax, rax
    js .fn_next

    ; row_y = y0 + 58 + row_i * 24
    mov eax, r13d
    imul eax, 24
    add eax, [rbp - 60]
    add eax, 58
    mov [rbp - 76], eax

    ; Row highlight or alternating tint
    cmp r13d, [rbp - 68]
    jne .fn_not_sel
    mov rdi, r12
    mov esi, 4
    mov edx, [rbp - 76]
    sub edx, 2
    mov ecx, DT_JIT_SPLIT_X - 8
    mov r8d, 22
    mov r9d, DT_SEL_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 4
    mov edx, [rbp - 76]
    sub edx, 2
    mov ecx, 3
    mov r8d, 22
    mov r9d, DT_ACCENT
    call fb_fill_rect
    jmp .fn_draw_cols

.fn_not_sel:
    test r13d, 1
    jz .fn_draw_cols
    mov rdi, r12
    mov esi, 4
    mov edx, [rbp - 76]
    sub edx, 2
    mov ecx, DT_JIT_SPLIT_X - 8
    mov r8d, 22
    mov r9d, DT_ROW_ALT
    call fb_fill_rect

.fn_draw_cols:
    ; 0. Kind badge pill at x = 8: [JS JIT], [WASM JIT], or [WGSL AVX2 JIT]
    mov eax, [rbp - 160 + JITINFO_KIND]
    cmp eax, JITKIND_WGSL
    je .fn_kind_wgsl
    cmp eax, JITKIND_WASM
    je .fn_kind_wasm
    mov rdi, r12
    mov esi, 8
    mov edx, [rbp - 76]
    sub edx, 1
    mov ecx, 126
    mov r8d, 17
    mov r9d, DT_CYAN_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 14
    mov edx, [rbp - 76]
    lea rcx, [rel s_jit_kind_js]
    mov r8d, 8
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    jmp .fn_name

.fn_kind_wgsl:
    mov rdi, r12
    mov esi, 8
    mov edx, [rbp - 76]
    sub edx, 1
    mov ecx, 126
    mov r8d, 17
    mov r9d, DT_PURPLE_BG
    call fb_fill_rect
    mov rdi, r12
    mov esi, 8
    mov edx, [rbp - 76]
    sub edx, 1
    mov ecx, 126
    mov r8d, 17
    mov r9d, DT_MAGENTA
    call fb_draw_rect_outline

    mov rdi, r12
    mov esi, 11
    mov edx, [rbp - 76]
    lea rcx, [rel s_jit_kind_wgsl]
    mov r8d, 15
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    jmp .fn_name

.fn_kind_wasm:
    mov rdi, r12
    mov esi, 8
    mov edx, [rbp - 76]
    sub edx, 1
    mov ecx, 126
    mov r8d, 17
    mov r9d, DT_MAGENTA_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 14
    mov edx, [rbp - 76]
    lea rcx, [rel s_jit_kind_wasm]
    mov r8d, 10
    mov r9d, DT_MAGENTA
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; 1. Function name at x = 140 (#79C0FF, max 10 chars)
.fn_name:
    mov rcx, [rbp - 160 + JITINFO_NAME_PTR]
    mov r8d, [rbp - 160 + JITINFO_NAME_LEN]
    test rcx, rcx
    jz .fn_addr
    test r8d, r8d
    jle .fn_addr
    cmp r8d, 10
    jle .fn_nlen_ok
    mov r8d, 10
.fn_nlen_ok:
    mov eax, LFLAG_MONO
    cmp r13d, [rbp - 68]
    jne .fn_nfl_ok
    or eax, LFLAG_BOLD
.fn_nfl_ok:
    mov rdi, r12
    mov esi, 140
    mov edx, [rbp - 76]
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16

    ; 2. mmap address "0x<12-hex>" at x = 224 (#D2A8FF)
.fn_addr:
    mov byte [rbp - 432], '0'
    mov byte [rbp - 432 + 1], 'x'
    mov rdi, [rbp - 160 + JITINFO_CODE_PTR]
    lea rsi, [rbp - 432 + 2]
    mov edx, 12
    call u64_to_hex
    lea r8d, [eax + 2]
    cmp r8d, 14
    jle .fn_alen_ok
    mov r8d, 14
.fn_alen_ok:
    mov rdi, r12
    mov esi, 224
    mov edx, [rbp - 76]
    lea rcx, [rbp - 432]
    mov r9d, DT_FILE_PURPLE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 3. Byte size "<N>B" at x = 340 (#FFA657)
    mov edi, [rbp - 160 + JITINFO_CODE_SIZE]
    lea rsi, [rbp - 432]
    call u64_to_dec
    mov byte [rbp - 432 + rax], 'B'
    lea r8d, [eax + 1]
    mov rdi, r12
    mov esi, 340
    mov edx, [rbp - 76]
    lea rcx, [rbp - 432]
    mov r9d, DT_ATTR_ORANGE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 4. Call count "c:<N>" at x = 382 (#E6EDF3)
    mov byte [rbp - 432], 'c'
    mov byte [rbp - 432 + 1], ':'
    mov rdi, [rbp - 160 + JITINFO_CALL_COUNT]
    lea rsi, [rbp - 432 + 2]
    call u64_to_dec
    lea r8d, [eax + 2]
    cmp r8d, 5
    jle .fn_clen_ok
    mov r8d, 5
.fn_clen_ok:
    mov rdi, r12
    mov esi, 382
    mov edx, [rbp - 76]
    lea rcx, [rbp - 432]
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 5. Timing "<us>us" at x = 424 (#7EE787)
    mov rdi, [rbp - 160 + JITINFO_LAST_US]
    lea rsi, [rbp - 432]
    call u64_to_dec
    mov byte [rbp - 432 + rax], 'u'
    mov byte [rbp - 432 + rax + 1], 's'
    lea r8d, [eax + 2]
    cmp r8d, 5
    jle .fn_tlen_ok
    mov r8d, 5
.fn_tlen_ok:
    mov rdi, r12
    mov esi, 424
    mov edx, [rbp - 76]
    lea rcx, [rbp - 432]
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

.fn_next:
    inc dword [rbp - 72]
    jmp .fn_loop

    ; ========================================================================
    ; Right Column: Live x86-64 + SSE2 + AVX2/FMA Machine-Code Disassembler
    ; ========================================================================
.paint_disasm:
    mov edi, [rbp - 68]
    lea rsi, [rbp - 224]
    call dt_jit_get_entry
    test rax, rax
    js .paint_dbg_bar

    ; Kind badge pill in disassembly header at x = DT_JIT_SPLIT_X + 8
    mov eax, [rbp - 224 + JITINFO_KIND]
    cmp eax, JITKIND_WGSL
    je .dh_wgsl_badge
    cmp eax, JITKIND_WASM
    je .dh_wasm_badge
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 8
    mov edx, [rbp - 60]
    add edx, 34
    mov ecx, 126
    mov r8d, 18
    mov r9d, DT_CYAN_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 14
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rel s_jit_kind_js]
    mov r8d, 8
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    jmp .dh_build_hdr

.dh_wgsl_badge:
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 8
    mov edx, [rbp - 60]
    add edx, 34
    mov ecx, 126
    mov r8d, 18
    mov r9d, DT_PURPLE_BG
    call fb_fill_rect
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 8
    mov edx, [rbp - 60]
    add edx, 34
    mov ecx, 126
    mov r8d, 18
    mov r9d, DT_MAGENTA
    call fb_draw_rect_outline

    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 11
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rel s_jit_kind_wgsl]
    mov r8d, 15
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    jmp .dh_build_hdr

.dh_wasm_badge:
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 8
    mov edx, [rbp - 60]
    add edx, 34
    mov ecx, 126
    mov r8d, 18
    mov r9d, DT_MAGENTA_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 14
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rel s_jit_kind_wasm]
    mov r8d, 10
    mov r9d, DT_MAGENTA
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Build header: "Disassembly @ 0x<addr> (<N> B, RX)"
.dh_build_hdr:
    lea r15, [rbp - 432]
    mov rdi, r15
    lea rsi, [rel s_jit_dis_pre]
    mov edx, 16
    call mem_copy
    add r15, 16

    mov rdi, [rbp - 224 + JITINFO_CODE_PTR]
    mov rsi, r15
    mov edx, 12
    call u64_to_hex
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_jit_dis_mid]
    mov edx, 2
    call mem_copy
    add r15, 2

    mov edi, [rbp - 224 + JITINFO_CODE_SIZE]
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_jit_dis_suf]
    mov edx, 7
    call mem_copy
    add r15, 7

    lea rcx, [rbp - 432]
    sub r15, rcx                ; header len

    ; Clamp header to available right-column width (starts at DT_JIT_SPLIT_X + 140)
    mov eax, [r12 + FB_WIDTH]
    sub eax, DT_JIT_SPLIT_X + 148
    sar eax, 3
    cmp eax, 8
    jl .paint_dbg_bar
    cmp r15d, eax
    jle .dh_len_ok
    mov r15d, eax
.dh_len_ok:
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 140
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rbp - 432]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Validate live RX code pointer & size
    mov r13, [rbp - 224 + JITINFO_CODE_PTR]
    mov r14d, [rbp - 224 + JITINFO_CODE_SIZE]
    test r13, r13
    jz .paint_dbg_bar
    test r14d, r14d
    jle .paint_dbg_bar
    cmp r14d, 4096
    jle .csz_ok
    mov r14d, 4096
.csz_ok:

    mov eax, [rbx + BS_DEVTOOLS_SCROLL]
    test eax, eax
    jns .sc_ok
    xor eax, eax
.sc_ok:
    mov [rbp - 96], eax         ; scroll_off
    mov dword [rbp - 80], 0     ; code_off = 0
    mov dword [rbp - 84], 0     ; insn_idx = 0
    mov dword [rbp - 88], 0     ; drawn_rows = 0

.dis_loop:
    mov eax, [rbp - 88]
    cmp eax, 10                 ; 10 rows * 18px = 180px (leaves 28px bottom Debugger bar)
    jge .paint_dbg_bar
    mov esi, [rbp - 80]
    cmp esi, r14d
    jge .paint_dbg_bar

    ; Decode one instruction straight from live PROT_RX memory!
    mov rdi, r13
    mov edx, r14d
    lea rcx, [rbp - 320]
    call disasm_x64_one
    test eax, eax
    jle .paint_dbg_bar
    mov [rbp - 92], eax         ; insn_len

    ; Honor vertical scroll offset
    mov ecx, [rbp - 84]
    cmp ecx, [rbp - 96]
    jl .dis_advance

    ; row_y = y0 + 58 + drawn_rows * 18
    mov eax, [rbp - 88]
    imul eax, 18
    add eax, [rbp - 60]
    add eax, 58
    mov [rbp - 76], eax

    ; Subtle alternating row tint
    test dword [rbp - 88], 1
    jz .dis_no_alt
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 2
    mov edx, [rbp - 76]
    sub edx, 1
    mov ecx, [r12 + FB_WIDTH]
    sub ecx, DT_JIT_SPLIT_X + 2
    mov r8d, 18
    mov r9d, DT_ROW_ALT
    call fb_fill_rect
.dis_no_alt:

    ; 1. Offset "+0000:" at x = DT_JIT_SPLIT_X + 8 (#6E7681)
    mov byte [rbp - 432], '+'
    mov edi, [rbp - 80]
    lea rsi, [rbp - 432 + 1]
    mov edx, 4
    call u64_to_hex
    mov byte [rbp - 432 + 5], ':'
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 8
    mov edx, [rbp - 76]
    lea rcx, [rbp - 432]
    mov r8d, 6
    mov r9d, DT_DIM
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 2. Raw hex bytes at x = DT_JIT_SPLIT_X + 66 (#FFA657), up to 8 bytes
    lea rdi, [rbp - 432]
    lea r10, [rel da_hex_ch]
    mov ecx, [rbp - 92]         ; insn_len
    xor r11d, r11d              ; trunc_flag = 0
    cmp ecx, 8
    jle .hb_cnt_ok
    mov ecx, 7
    mov r11d, 1
.hb_cnt_ok:
    mov r8d, [rbp - 80]         ; start code_off
    xor r9d, r9d                ; i = 0
.hb_loop:
    cmp r9d, ecx
    jge .hb_end
    lea eax, [r8d + r9d]
    movzx edx, byte [r13 + rax]
    mov eax, edx
    shr eax, 4
    mov al, [r10 + rax]
    mov [rdi], al
    and edx, 0x0F
    mov dl, [r10 + rdx]
    mov [rdi + 1], dl
    mov byte [rdi + 2], ' '
    add rdi, 3
    inc r9d
    jmp .hb_loop
.hb_end:
    test r11d, r11d
    jz .hb_len
    mov byte [rdi], '.'
    mov byte [rdi + 1], '.'
    add rdi, 2
.hb_len:
    lea rcx, [rbp - 432]
    sub rdi, rcx
    mov r8d, edi
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 66
    mov edx, [rbp - 76]
    mov r9d, DT_ATTR_ORANGE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 3. Decoded mnemonic (split at first space: opcode #7EE787 bold, operands #E6EDF3)
    lea rdi, [rbp - 320]
    call str_len
    mov r15d, eax               ; total mnem len
    test r15d, r15d
    jle .dis_row_inc

    ; Find first space in mnem_buf
    xor ecx, ecx
.find_sp:
    cmp ecx, r15d
    jge .sp_done
    cmp byte [rbp - 320 + rcx], ' '
    je .sp_done
    inc ecx
    jmp .find_sp
.sp_done:
    ; Draw opcode part [0..ecx) in #7EE787
    push rcx
    sub rsp, 8
    mov rdi, r12
    mov esi, DT_JIT_SPLIT_X + 268
    mov edx, [rbp - 76]
    lea rcx, [rbp - 320]
    mov r8d, [rsp + 8]
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    add rsp, 8
    pop rcx

    ; Draw operands part [ecx..r15d) in #E6EDF3 if present
    cmp ecx, r15d
    jge .dis_row_inc
    mov r8d, r15d
    sub r8d, ecx
    ; Clamp to right edge
    mov eax, [r12 + FB_WIDTH]
    mov esi, ecx
    shl esi, 3
    add esi, DT_JIT_SPLIT_X + 268   ; operand x
    sub eax, esi
    sub eax, 12
    sar eax, 3
    cmp eax, 1
    jl .dis_row_inc
    cmp r8d, eax
    jle .op_len_ok
    mov r8d, eax
.op_len_ok:
    mov rdi, r12
    mov edx, [rbp - 76]
    lea rax, [rbp - 320]
    add rax, rcx
    mov rcx, rax
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

.dis_row_inc:
    inc dword [rbp - 88]
.dis_advance:
    mov eax, [rbp - 92]
    add [rbp - 80], eax
    inc dword [rbp - 84]
    jmp .dis_loop

    ; ========================================================================
    ; Compact Interactive Debugger Control Bar (bottom 28px of JIT tab)
    ; ========================================================================
.paint_dbg_bar:
    mov r13d, [rbp - 60]
    add r13d, DEVTOOLS_H - 28   ; dbg_y

    mov rdi, r12
    xor esi, esi
    mov edx, r13d
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 28
    mov r9d, DT_HDR_BG
    call fb_fill_rect

    mov rdi, r12
    xor esi, esi
    mov edx, r13d
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, DT_BORDER
    call fb_draw_hline

    ; Button 1: [Breakpoint] (x=12..120, y=dbg_y+4, w=108, h=20)
    mov r9d, DT_BG
    cmp dword [rbx + BS_DBG_BP_LINE], 0
    je .bp_bg_ok
    mov r9d, DT_ERR_BG
.bp_bg_ok:
    mov rdi, r12
    mov esi, 12
    lea edx, [r13d + 4]
    mov ecx, 108
    mov r8d, 20
    call fb_fill_rect
    mov r9d, DT_TEXT
    cmp dword [rbx + BS_DBG_BP_LINE], 0
    je .bp_tx_ok
    mov r9d, DT_ERR_RED
.bp_tx_ok:
    mov rdi, r12
    mov esi, 18
    lea edx, [r13d + 6]
    lea rcx, [rel s_dbg_bp]
    mov r8d, 12
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Button 2: [Pause] / [Resume] (x=128..224, w=96, h=20)
    cmp dword [rbx + BS_DBG_PAUSED], 0
    jne .dbg_btn_res
    mov rdi, r12
    mov esi, 128
    lea edx, [r13d + 4]
    mov ecx, 96
    mov r8d, 20
    mov r9d, DT_WARN_BG
    call fb_fill_rect
    mov rdi, r12
    mov esi, 148
    lea edx, [r13d + 6]
    lea rcx, [rel s_dbg_pause]
    mov r8d, 7
    mov r9d, DT_WARN_YELLOW
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    jmp .dbg_btn_step

.dbg_btn_res:
    mov rdi, r12
    mov esi, 128
    lea edx, [r13d + 4]
    mov ecx, 96
    mov r8d, 20
    mov r9d, DT_BADGE_BG
    call fb_fill_rect
    mov rdi, r12
    mov esi, 144
    lea edx, [r13d + 6]
    lea rcx, [rel s_dbg_resume]
    mov r8d, 8
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

.dbg_btn_step:
    ; Button 3: [Step Over] (x=232..336, w=104, h=20)
    mov rdi, r12
    mov esi, 232
    lea edx, [r13d + 4]
    mov ecx, 104
    mov r8d, 20
    mov r9d, DT_CYAN_BG
    call fb_fill_rect
    mov rdi, r12
    mov esi, 240
    lea edx, [r13d + 6]
    lea rcx, [rel s_dbg_step]
    mov r8d, 11
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Status readout: "| State: RUNNING/PAUSED | Line: N | BP: M"
    lea r15, [rbp - 432]
    mov rdi, r15
    lea rsi, [rel s_dbg_state]
    mov edx, 9
    call mem_copy
    add r15, 9
    cmp dword [rbx + BS_DBG_PAUSED], 0
    jne .st_p
    mov rdi, r15
    lea rsi, [rel s_dbg_running]
    mov edx, 7
    call mem_copy
    add r15, 7
    mov r14d, DT_ATTR_GREEN
    jmp .st_line
.st_p:
    mov rdi, r15
    lea rsi, [rel s_dbg_paused]
    mov edx, 6
    call mem_copy
    add r15, 6
    mov r14d, DT_WARN_YELLOW
.st_line:
    mov rdi, r15
    lea rsi, [rel s_dbg_line]
    mov edx, 9
    call mem_copy
    add r15, 9
    mov edi, [rbx + BS_DBG_LINE]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_dbg_bpl]
    mov edx, 7
    call mem_copy
    add r15, 7
    mov edi, [rbx + BS_DBG_BP_LINE]
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    lea rcx, [rbp - 432]
    sub r15, rcx
    mov rdi, r12
    mov esi, 348
    lea edx, [r13d + 6]
    mov r8d, r15d
    mov r9d, r14d
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

.done:
    add rsp, 392
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: dt_paint_sys(rdi=state_ptr, esi=y0)
; Renders 5th DevTools sub-tab: Live Linux Kernel & Runtime Telemetry Dashboard.
; ============================================================================
dt_paint_sys:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 328                ; 6 pushes + 328 + ret = 384 (16-byte aligned!)

    ; Locals:
    ; [rbp - 48]  = state_ptr
    ; [rbp - 56]  = fb_ptr
    ; [rbp - 60]  = y0
    ; [rbp - 64]  = row_y
    ; [rbp - 72]  = stat_a (qword)
    ; [rbp - 80]  = stat_b (qword)
    ; [rbp - 84]  = cpu_flags (dword: bit0=SSE2, bit1=AVX2, bit2=AES-NI, bit3=PCLMULQDQ)
    ; [rbp - 88]  = max_val_cols
    ; [rbp - 96]  = iso_pid (qword)
    ; [rbp - 104] = iso_crashed (qword)
    ; [rbp - 112] = iso_memfd (qword)
    ; [rbp - 120] = iso_landlock (qword)
    ; [rbp - 128] = iso_active (qword)
    ; [rbp - 136] = browser_pid (qword)
    ; [rbp - 328] = fmt_buf[192]
    mov [rbp - 48], rdi
    mov [rbp - 60], esi
    mov rbx, rdi
    lea r12, [rbx + BS_FB]
    mov [rbp - 56], r12

    mov eax, [r12 + FB_WIDTH]
    sub eax, 264
    sar eax, 3
    cmp eax, 8
    jge .mc_ok
    mov eax, 8
.mc_ok:
    mov [rbp - 88], eax

    ; Query Chrome Multi-Process Site Isolation & Browser PID upfront
    mov qword [rbp - 96], 0
    mov qword [rbp - 104], 0
    mov qword [rbp - 112], 0
    mov qword [rbp - 120], 0
    mov edi, [rbx + BS_ACTIVE_TAB]
    lea rsi, [rbp - 96]
    lea rdx, [rbp - 104]
    lea rcx, [rbp - 112]
    lea r8, [rbp - 120]
    call iso_get_info
    mov [rbp - 128], rax
    call sys_getpid
    mov [rbp - 136], rax

    ; Sub-header row at y0 + 35
    mov rdi, r12
    mov esi, 14
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rel s_sys_hdr_l]
    mov r8d, 39
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Sub-header right pill badge: "ZERO LIBC | RAW SYSCALLS"
    mov rdi, r12
    mov esi, 340
    mov edx, [rbp - 60]
    add edx, 34
    mov ecx, 208
    mov r8d, 18
    mov r9d, DT_BADGE_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 348
    mov edx, [rbp - 60]
    add edx, 35
    lea rcx, [rel s_sys_badge_hdr]
    mov r8d, 24
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Horizontal divider at y0 + 54
    mov rdi, r12
    xor esi, esi
    mov edx, [rbp - 60]
    add edx, 54
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, DT_BORDER
    call fb_draw_hline

    ; ========================================================================
    ; Row 0: Linux Syscalls (y0 + 58)
    ; ========================================================================
    mov r13d, [rbp - 60]
    add r13d, 58
    mov [rbp - 64], r13d

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l0]
    mov r8d, 14
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_BADGE_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 168
    mov edx, r13d
    lea rcx, [rel s_sys_b_raw]
    mov r8d, 7
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    lea r15, [rbp - 328]
    mov rdi, [rel g_sys_syscall_count]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_sys_sc_suf]
    mov edx, 38
    call mem_copy
    add r15, 38
    lea rcx, [rbp - 328]
    sub r15, rcx
    cmp r15d, [rbp - 88]
    jle .r0_len_ok
    mov r15d, [rbp - 88]
.r0_len_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rbp - 328]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; ========================================================================
    ; Row 1: Memory (mmap Arenas) (y0 + 82)
    ; ========================================================================
    add r13d, 24
    mov [rbp - 64], r13d

    mov rdi, r12
    xor esi, esi
    lea edx, [r13d - 3]
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 23
    mov r9d, DT_ROW_ALT
    call fb_fill_rect

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l1]
    mov r8d, 13
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_SEL_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 172
    mov edx, r13d
    lea rcx, [rel s_sys_b_mmap]
    mov r8d, 6
    mov r9d, DT_ACCENT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    lea r15, [rbp - 328]
    mov rdi, [rel g_mem_mmap_count]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_sys_m_mid1]
    mov edx, 9
    call mem_copy
    add r15, 9
    mov rdi, [rel g_mem_mmap_bytes]
    shr rdi, 10                 ; bytes -> KB
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_sys_m_mid2]
    mov edx, 20
    call mem_copy
    add r15, 20
    mov rdi, [rbx + BS_RSS_KB]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_sys_kb_suf]
    mov edx, 3
    call mem_copy
    add r15, 3
    lea rcx, [rbp - 328]
    sub r15, rcx
    cmp r15d, [rbp - 88]
    jle .r1_len_ok
    mov r15d, [rbp - 88]
.r1_len_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rbp - 328]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; ========================================================================
    ; Row 2: OS Thread Pool (y0 + 106)
    ; ========================================================================
    add r13d, 24
    mov [rbp - 64], r13d

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l2]
    mov r8d, 14
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_CYAN_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 176
    mov edx, r13d
    lea rcx, [rel s_sys_b_thr]
    mov r8d, 5
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    call threads_get_count
    mov edi, eax
    lea r15, [rbp - 328]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_sys_th_suf]
    mov edx, 42
    call mem_copy
    add r15, 42
    lea rcx, [rbp - 328]
    sub r15, rcx
    cmp r15d, [rbp - 88]
    jle .r2_len_ok
    mov r15d, [rbp - 88]
.r2_len_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rbp - 328]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; ========================================================================
    ; Row 3: W^X JIT Pages (y0 + 130)
    ; ========================================================================
    add r13d, 24
    mov [rbp - 64], r13d

    mov rdi, r12
    xor esi, esi
    lea edx, [r13d - 3]
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 23
    mov r9d, DT_ROW_ALT
    call fb_fill_rect

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l3]
    mov r8d, 13
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_BADGE_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 168
    mov edx, r13d
    lea rcx, [rel s_sys_b_wx]
    mov r8d, 7
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov qword [rbp - 72], 0
    mov qword [rbp - 80], 0
    lea rdi, [rbp - 72]
    lea rsi, [rbp - 80]
    call js_jit_get_page_stats

    lea r15, [rbp - 328]
    mov rdi, [rbp - 72]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_sys_wx_mid]
    mov edx, 38
    call mem_copy
    add r15, 38
    mov rdi, [rbp - 80]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_sys_wx_suf]
    mov edx, 10
    call mem_copy
    add r15, 10
    lea rcx, [rbp - 328]
    sub r15, rcx
    cmp r15d, [rbp - 88]
    jle .r3_len_ok
    mov r15d, [rbp - 88]
.r3_len_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rbp - 328]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; ========================================================================
    ; Row 4: TrueType (.ttf) Engine (y0 + 154)
    ; ========================================================================
    add r13d, 24
    mov [rbp - 64], r13d

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l4]
    mov r8d, 15
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    call ttf_is_active
    test eax, eax
    jz .ttf_fallback

    ; Active TrueType engine
    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_BADGE_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 172
    mov edx, r13d
    lea rcx, [rel s_sys_b_act]
    mov r8d, 6
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov qword [rbp - 72], 0
    mov qword [rbp - 80], 0
    lea rdi, [rbp - 72]
    lea rsi, [rbp - 80]
    call ttf_get_cache_stats

    lea r15, [rbp - 328]
    mov rdi, r15
    lea rsi, [rel s_sys_ttf_on]
    mov edx, 33
    call mem_copy
    add r15, 33
    mov rdi, [rbp - 72]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov rdi, r15
    lea rsi, [rel s_sys_ttf_ms]
    mov edx, 10
    call mem_copy
    add r15, 10
    mov rdi, [rbp - 80]
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    lea rcx, [rbp - 328]
    sub r15, rcx
    cmp r15d, [rbp - 88]
    jle .r4_on_ok
    mov r15d, [rbp - 88]
.r4_on_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rbp - 328]
    mov r8d, r15d
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .row5_iso

.ttf_fallback:
    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_WARN_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 164
    mov edx, r13d
    lea rcx, [rel s_sys_b_fb]
    mov r8d, 8
    mov r9d, DT_WARN_YELLOW
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov r8d, 35
    cmp r8d, [rbp - 88]
    jle .r4_off_ok
    mov r8d, [rbp - 88]
.r4_off_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rel s_sys_ttf_off]
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; ========================================================================
    ; Row 5: Site Isolation (Chrome Multi-Process + memfd) (y0 + 178)
    ; ========================================================================
.row5_iso:
    add r13d, 24
    mov [rbp - 64], r13d

    mov rdi, r12
    xor esi, esi
    lea edx, [r13d - 3]
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 23
    mov r9d, DT_ROW_ALT
    call fb_fill_rect

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l_iso]
    mov r8d, 14
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rax, [rbp - 128]        ; iso_active count
    test rax, rax
    jg .iso_on
    cmp dword [rbx + BS_ISOLATION_ACTIVE], 0
    jne .iso_on

    ; Single-process mode
    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_WARN_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 172
    mov edx, r13d
    lea rcx, [rel s_sys_b_sgl]
    mov r8d, 6
    mov r9d, DT_WARN_YELLOW
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov r8d, 31
    cmp r8d, [rbp - 88]
    jle .iso_off_ok
    mov r8d, [rbp - 88]
.iso_off_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rel s_sys_iso_off]
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .row6_bpf

.iso_on:
    ; Check crashed flag
    mov eax, [rbp - 104]
    or eax, [rbx + BS_RENDERER_CRASHED]
    test eax, eax
    jnz .iso_crashed

    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_BADGE_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 172
    mov edx, r13d
    lea rcx, [rel s_sys_b_act]
    mov r8d, 6
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    jmp .iso_fmt

.iso_crashed:
    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_MAGENTA_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 168
    mov edx, r13d
    lea rcx, [rel s_sys_b_cr]
    mov r8d, 7
    mov r9d, DT_ERR_RED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

.iso_fmt:
    ; "ACTIVE | Browser PID <B> -> Renderer PID <R> (<N> tabs) | memfd <KB> KB zero-copy"
    lea r15, [rbp - 328]
    mov rdi, r15
    lea rsi, [rel s_sys_iso_pre]
    mov edx, 21
    call mem_copy
    add r15, 21

    mov rdi, [rbp - 136]        ; browser_pid
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_sys_iso_mid1]
    mov edx, 17
    call mem_copy
    add r15, 17

    mov edi, [rbp - 96]         ; iso_pid
    test edi, edi
    jnz .iso_pid_ok
    mov edi, [rbx + BS_RENDERER_PID]
.iso_pid_ok:
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_sys_iso_mid2]
    mov edx, 2
    call mem_copy
    add r15, 2

    mov rdi, [rbp - 128]        ; active_count
    test rdi, rdi
    jg .iso_cnt_ok
    mov edi, [rbx + BS_TAB_COUNT]
.iso_cnt_ok:
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_sys_iso_mid3]
    mov edx, 15
    call mem_copy
    add r15, 15

    mov rdi, [rbp - 112]        ; iso_memfd bytes
    test rdi, rdi
    jnz .iso_mfd_ok
    mov rdi, [rbx + BS_MEMFD_BYTES]
.iso_mfd_ok:
    shr rdi, 10                 ; KB
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_sys_iso_suf]
    mov edx, 13
    call mem_copy
    add r15, 13

    lea rcx, [rbp - 328]
    sub r15, rcx
    cmp r15d, [rbp - 88]
    jle .r5_iso_ok
    mov r15d, [rbp - 88]
.r5_iso_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rbp - 328]
    mov r8d, r15d
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; ========================================================================
    ; Row 6: Sandbox / LSM (seccomp-bpf + Landlock LSM) (y0 + 202)
    ; ========================================================================
.row6_bpf:
    add r13d, 24
    mov [rbp - 64], r13d

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l5]
    mov r8d, 13
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov eax, [rbx + BS_LANDLOCK_ACTIVE]
    or eax, [rbp - 120]         ; iso_landlock
    mov ecx, [rel g_sys_sandbox_active]
    or ecx, [rbx + BS_SANDBOX_ACTIVE]
    mov edx, eax
    or edx, ecx
    test edx, edx
    jz .bpf_off

    push rax
    push rcx
    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_BADGE_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 172
    mov edx, r13d
    lea rcx, [rel s_sys_b_act]
    mov r8d, 6
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    pop rcx
    pop rax

    test eax, eax
    jz .bpf_only
    test ecx, ecx
    jz .lsm_only
    lea rcx, [rel s_sys_lsm_both]
    mov r8d, 48
    jmp .r6_draw
.lsm_only:
    lea rcx, [rel s_sys_lsm_only]
    mov r8d, 33
    jmp .r6_draw
.bpf_only:
    lea rcx, [rel s_sys_bpf_on]
    mov r8d, 45
.r6_draw:
    cmp r8d, [rbp - 88]
    jle .r6_on_ok
    mov r8d, [rbp - 88]
.r6_on_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    mov r9d, DT_ATTR_GREEN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .row7_dsp

.bpf_off:
    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_WARN_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 164
    mov edx, r13d
    lea rcx, [rel s_sys_b_inact]
    mov r8d, 8
    mov r9d, DT_WARN_YELLOW
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov r8d, 53
    cmp r8d, [rbp - 88]
    jle .r6_off_ok
    mov r8d, [rbp - 88]
.r6_off_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rel s_sys_bpf_off]
    mov r9d, DT_WARN_YELLOW
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; ========================================================================
    ; Row 7: Display Wire (Raw X11 / Raw Wayland) (y0 + 226)
    ; ========================================================================
.row7_dsp:
    add r13d, 24
    mov [rbp - 64], r13d

    mov rdi, r12
    xor esi, esi
    lea edx, [r13d - 3]
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 23
    mov r9d, DT_ROW_ALT
    call fb_fill_rect

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l_dsp]
    mov r8d, 12
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    cmp dword [rbx + BS_DISPLAY_BACKEND], 1
    je .dsp_wl

    ; Raw X11 backend
    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_SEL_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 184
    mov edx, r13d
    lea rcx, [rel s_sys_b_x11]
    mov r8d, 3
    mov r9d, DT_ACCENT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov r8d, 27
    cmp r8d, [rbp - 88]
    jle .dsp_x11_ok
    mov r8d, [rbp - 88]
.dsp_x11_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rel s_sys_dsp_x11]
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    jmp .row8_cpu

.dsp_wl:
    ; Raw Wayland backend
    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_CYAN_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 168
    mov edx, r13d
    lea rcx, [rel s_sys_b_wl]
    mov r8d, 7
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov r8d, 34
    cmp r8d, [rbp - 88]
    jle .dsp_wl_ok
    mov r8d, [rbp - 88]
.dsp_wl_ok:
    mov rdi, r12
    mov esi, 252
    mov edx, r13d
    lea rcx, [rel s_sys_dsp_wl]
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; ========================================================================
    ; Row 8: CPU Hardware SIMD / Crypto (live cpuid) (y0 + 250)
    ; ========================================================================
.row8_cpu:
    add r13d, 24
    mov [rbp - 64], r13d

    mov rdi, r12
    mov esi, 14
    mov edx, r13d
    lea rcx, [rel s_sys_l6]
    mov r8d, 15
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    mov rdi, r12
    mov esi, 156
    lea edx, [r13d - 1]
    mov ecx, 82
    mov r8d, 17
    mov r9d, DT_PURPLE_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, 176
    mov edx, r13d
    lea rcx, [rel s_sys_b_cpu]
    mov r8d, 5
    mov r9d, DT_FILE_PURPLE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Live CPUID feature detection (preserve rbx!)
    push rbx
    xor r14d, r14d              ; bit0=SSE2, bit1=AVX2, bit2=AES-NI, bit3=PCLMULQDQ
    xor eax, eax
    cpuid
    mov r15d, eax               ; max standard leaf
    cmp r15d, 1
    jb .cpu_done
    mov eax, 1
    xor ecx, ecx
    cpuid
    test edx, (1 << 26)         ; SSE2
    jz .no_sse2
    or r14d, 1
.no_sse2:
    test ecx, (1 << 25)         ; AES-NI
    jz .no_aes
    or r14d, 4
.no_aes:
    test ecx, (1 << 1)          ; PCLMULQDQ
    jz .no_pclmul
    or r14d, 8
.no_pclmul:
    cmp r15d, 7
    jb .cpu_done
    mov eax, 7
    xor ecx, ecx
    cpuid
    test ebx, (1 << 5)          ; AVX2
    jz .cpu_done
    or r14d, 2
.cpu_done:
    pop rbx
    mov [rbp - 84], r14d

    ; Pill 1: SSE2 (x = 252, w = 54)
    mov r9d, DT_HDR_BG
    test dword [rbp - 84], 1
    jz .p_sse2_bg
    mov r9d, DT_BADGE_BG
.p_sse2_bg:
    mov rdi, r12
    mov esi, 252
    lea edx, [r13d - 1]
    mov ecx, 54
    mov r8d, 17
    call fb_fill_rect
    mov r9d, DT_DIM
    mov eax, LFLAG_MONO
    test dword [rbp - 84], 1
    jz .p_sse2_tx
    mov r9d, DT_ATTR_GREEN
    or eax, LFLAG_BOLD
.p_sse2_tx:
    mov rdi, r12
    mov esi, 263
    mov edx, r13d
    lea rcx, [rel s_cpu_sse2]
    mov r8d, 4
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16

    ; Pill 2: AVX2 (x = 316, w = 54)
    mov r9d, DT_HDR_BG
    test dword [rbp - 84], 2
    jz .p_avx2_bg
    mov r9d, DT_BADGE_BG
.p_avx2_bg:
    mov rdi, r12
    mov esi, 316
    lea edx, [r13d - 1]
    mov ecx, 54
    mov r8d, 17
    call fb_fill_rect
    mov r9d, DT_DIM
    mov eax, LFLAG_MONO
    test dword [rbp - 84], 2
    jz .p_avx2_tx
    mov r9d, DT_ATTR_GREEN
    or eax, LFLAG_BOLD
.p_avx2_tx:
    mov rdi, r12
    mov esi, 327
    mov edx, r13d
    lea rcx, [rel s_cpu_avx2]
    mov r8d, 4
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16

    ; Pill 3: AES-NI (x = 380, w = 70)
    mov r9d, DT_HDR_BG
    test dword [rbp - 84], 4
    jz .p_aes_bg
    mov r9d, DT_BADGE_BG
.p_aes_bg:
    mov rdi, r12
    mov esi, 380
    lea edx, [r13d - 1]
    mov ecx, 70
    mov r8d, 17
    call fb_fill_rect
    mov r9d, DT_DIM
    mov eax, LFLAG_MONO
    test dword [rbp - 84], 4
    jz .p_aes_tx
    mov r9d, DT_ATTR_GREEN
    or eax, LFLAG_BOLD
.p_aes_tx:
    mov rdi, r12
    mov esi, 391
    mov edx, r13d
    lea rcx, [rel s_cpu_aes]
    mov r8d, 6
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16

    ; Pill 4: PCLMULQDQ (x = 460, w = 94)
    mov r9d, DT_HDR_BG
    test dword [rbp - 84], 8
    jz .p_pcl_bg
    mov r9d, DT_BADGE_BG
.p_pcl_bg:
    mov rdi, r12
    mov esi, 460
    lea edx, [r13d - 1]
    mov ecx, 94
    mov r8d, 17
    call fb_fill_rect
    mov r9d, DT_DIM
    mov eax, LFLAG_MONO
    test dword [rbp - 84], 8
    jz .p_pcl_tx
    mov r9d, DT_ATTR_GREEN
    or eax, LFLAG_BOLD
.p_pcl_tx:
    mov rdi, r12
    mov esi, 471
    mov edx, r13d
    lea rcx, [rel s_cpu_pclmul]
    mov r8d, 9
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16

    add rsp, 328
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: dt_paint_perf(rdi=state_ptr, esi=y0)
; Renders 6th DevTools sub-tab: Live 10-Stage Chrome-Style Perf Flamegraph,
; Total Pipeline Time, Live Linux Syscall Count & Live VmRSS.
; ============================================================================
dt_paint_perf:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 216                ; 6 pushes + 216 + ret = 272 (16B aligned)

    ; Locals:
    ; [rbp - 48]  = state_ptr
    ; [rbp - 56]  = fb_ptr
    ; [rbp - 60]  = y0
    ; [rbp - 64]  = track_x (132)
    ; [rbp - 68]  = track_w
    ; [rbp - 76]  = total_us (qword)
    ; [rbp - 84]  = cum_us (qword)
    ; [rbp - 88]  = stage_idx (0..9)
    ; [rbp - 92]  = row_y
    ; [rbp - 224] = fmt_buf[128]
    mov [rbp - 48], rdi
    mov [rbp - 60], esi
    mov rbx, rdi
    lea r12, [rbx + BS_FB]
    mov [rbp - 56], r12

    mov dword [rbp - 64], 132
    mov eax, [r12 + FB_WIDTH]
    sub eax, 260
    cmp eax, 120
    jge .tw_ok
    mov eax, 120
.tw_ok:
    mov [rbp - 68], eax

    ; Sum all 10 stage durations (BS_PERF_DNS_US .. BS_PERF_PAINT_US)
    xor rax, rax
    xor ecx, ecx
.sum_loop:
    cmp ecx, 10
    jge .sum_done
    mov edx, [rbx + BS_PERF_DNS_US + rcx * 4]
    add rax, rdx
    inc ecx
    jmp .sum_loop
.sum_done:
    mov [rbp - 76], rax         ; real total_us (may be 0)

    ; Sub-header left: "Pipeline Perf Flamegraph"
    mov rdi, r12
    mov esi, 12
    mov edx, [rbp - 60]
    add edx, 34
    lea rcx, [rel s_perf_hdr]
    mov r8d, 24
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Sub-header right summary: "Total: <T> us | Syscalls: <S> | VmRSS: <R> KB"
    lea r15, [rbp - 224]
    mov rdi, r15
    lea rsi, [rel s_perf_tot]
    mov edx, 7
    call mem_copy
    add r15, 7

    mov rdi, [rbp - 76]
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_perf_us]
    mov edx, 3
    call mem_copy
    add r15, 3

    mov rdi, r15
    lea rsi, [rel s_perf_sys]
    mov edx, 13
    call mem_copy
    add r15, 13

    mov rdi, [rel g_sys_syscall_count]
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_perf_rss]
    mov edx, 10
    call mem_copy
    add r15, 10

    mov rdi, [rbx + BS_RSS_KB]
    test rdi, rdi
    jnz .rss_ok
    call sys_get_rss_kb
    mov rdi, rax
.rss_ok:
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_sys_kb_suf]
    mov edx, 3
    call mem_copy
    add r15, 3

    lea rcx, [rbp - 224]
    sub r15, rcx                ; len
    mov eax, r15d
    shl eax, 3
    mov esi, [r12 + FB_WIDTH]
    sub esi, eax
    sub esi, 14
    cmp esi, 220
    jge .sum_x_ok
    mov esi, 220
.sum_x_ok:
    mov rdi, r12
    mov edx, [rbp - 60]
    add edx, 34
    lea rcx, [rbp - 224]
    mov r8d, r15d
    mov r9d, DT_CYAN
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; Divider at y0 + 52
    mov rdi, r12
    xor esi, esi
    mov edx, [rbp - 60]
    add edx, 52
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, DT_BORDER
    call fb_draw_hline

    ; Draw 10 horizontal flamegraph bars (row_y = y0 + 56 + i * 21)
    mov qword [rbp - 84], 0     ; cum_us = 0
    mov dword [rbp - 88], 0     ; stage_idx = 0

.stage_loop:
    mov r13d, [rbp - 88]
    cmp r13d, 10
    jge .perf_done

    mov eax, r13d
    imul eax, 21
    add eax, [rbp - 60]
    add eax, 56
    mov [rbp - 92], eax         ; row_y

    ; Alternating subtle row tint
    test r13d, 1
    jz .p_no_alt
    mov rdi, r12
    xor esi, esi
    lea edx, [eax - 2]
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 20
    mov r9d, DT_ROW_ALT
    call fb_fill_rect
.p_no_alt:

    ; Stage label at x = 12
    lea rcx, [rel s_perf_name_len]
    movzx r8d, byte [rcx + r13]
    mov eax, r13d
    imul eax, 12
    lea rcx, [rel s_perf_names]
    add rcx, rax
    mov rdi, r12
    mov esi, 12
    mov edx, [rbp - 92]
    mov r9d, DT_TEXT
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16

    ; Background bar track
    mov rdi, r12
    mov esi, [rbp - 64]
    mov edx, [rbp - 92]
    add edx, 1
    mov ecx, [rbp - 68]
    mov r8d, 14
    mov r9d, DT_HDR_BG
    call fb_fill_rect

    ; Duration in us for this stage
    mov r14d, [rbx + BS_PERF_DNS_US + r13 * 4]
    test r14d, r14d
    jz .p_fmt_dur

    ; Compute proportional flamegraph bar position & width
    mov rcx, [rbp - 76]
    test rcx, rcx
    jnz .p_tot_nz
    mov rcx, 1
.p_tot_nz:
    movsxd r15, dword [rbp - 68] ; track_w

    ; bar_x_off = (cum_us * track_w) / total_us
    mov rax, [rbp - 84]
    imul rax, r15
    xor edx, edx
    div rcx
    mov r8d, eax                ; x_off
    cmp r8d, r15d
    jl .px_ok
    lea r8d, [r15d - 4]
.px_ok:

    ; bar_w = max(4, (dur_us * track_w) / total_us)
    mov eax, r14d
    imul rax, r15
    xor edx, edx
    div rcx
    cmp eax, 4
    jge .pw_min
    mov eax, 4
.pw_min:
    ; Clamp x_off + bar_w <= track_w
    mov edx, r15d
    sub edx, r8d
    cmp eax, edx
    jle .pw_ok
    mov eax, edx
.pw_ok:
    test eax, eax
    jle .p_adv_cum

    ; Draw colored flamegraph bar
    lea rcx, [rel s_perf_colors]
    mov r9d, [rcx + r13 * 4]
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, r8d
    mov edx, [rbp - 92]
    add edx, 1
    mov ecx, eax
    mov r8d, 14
    call fb_fill_rect

.p_adv_cum:
    mov eax, r14d
    add [rbp - 84], rax

    ; Format exact duration on right: "<N> us" or "<ms>.<d> ms"
.p_fmt_dur:
    lea r15, [rbp - 224]
    cmp r14d, 1000
    jae .p_dur_ms
    mov edi, r14d
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    mov byte [r15], ' '
    mov byte [r15 + 1], 'u'
    mov byte [r15 + 2], 's'
    add r15, 3
    jmp .p_draw_dur
.p_dur_ms:
    mov eax, r14d
    xor edx, edx
    mov ecx, 1000
    div ecx                     ; eax = ms, edx = rem_us (0..999)
    push rdx
    sub rsp, 8
    mov edi, eax
    mov rsi, r15
    call u64_to_dec
    add r15, rax
    add rsp, 8
    pop rax                     ; rem_us
    xor edx, edx
    mov ecx, 100
    div ecx                     ; eax = tenths (0..9)
    mov byte [r15], '.'
    add al, '0'
    mov [r15 + 1], al
    mov byte [r15 + 2], ' '
    mov byte [r15 + 3], 'm'
    mov byte [r15 + 4], 's'
    add r15, 5

.p_draw_dur:
    lea rcx, [rbp - 224]
    sub r15, rcx
    mov rdi, r12
    mov esi, [rbp - 64]
    add esi, [rbp - 68]
    add esi, 10
    mov edx, [rbp - 92]
    mov r8d, r15d
    mov r9d, DT_MUTED
    test r14d, r14d
    jz .p_d_col
    mov r9d, DT_TEXT
.p_d_col:
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    inc dword [rbp - 88]
    jmp .stage_loop

.perf_done:
    add rsp, 216
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; devtools_pick_node_at(rdi=state_ptr, esi=win_x, edx=win_y, ecx=vp_y0) -> eax
; Hit-tests the smallest-area LayoutItem containing (win_x, doc_y) and returns
; its DOM node_idx (or -1 if none).
; ============================================================================
devtools_pick_node_at:
    test rdi, rdi
    jz .none
    cmp edx, ecx
    jl .none

    mov r8, [rdi + BS_LAYOUT + LAY_ITEMS_PTR]
    mov r9d, [rdi + BS_LAYOUT + LAY_ITEM_COUNT]
    test r8, r8
    jz .none
    test r9d, r9d
    jle .none

    push rbx
    push r12
    push r13

    ; doc_y = win_y - vp_y0 + BS_SCROLL_Y
    mov r10d, edx
    sub r10d, ecx
    add r10d, [rdi + BS_SCROLL_Y]

    mov r11d, [rdi + BS_DOC + DOC_NODE_COUNT]
    mov eax, -1                 ; best_node = -1
    mov rbx, 0x7FFFFFFFFFFFFFFF ; best_area
    xor r12d, r12d              ; i = 0

.scan:
    cmp r12d, r9d
    jge .done
    movsxd rdx, r12d
    shl rdx, 6                  ; * LITEM_SIZE (64)
    lea r13, [r8 + rdx]

    mov ecx, [r13 + LITEM_NODE_IDX]
    test ecx, ecx
    js .next
    cmp ecx, r11d
    jge .next

    mov edx, [r13 + LITEM_W]
    test edx, edx
    jle .next
    mov ecx, [r13 + LITEM_H]
    test ecx, ecx
    jle .next

    ; Check X containment: LITEM_X <= win_x < LITEM_X + LITEM_W
    cmp esi, [r13 + LITEM_X]
    jl .next
    mov edi, [r13 + LITEM_X]
    add edi, edx
    cmp esi, edi
    jge .next

    ; Check Y containment: LITEM_Y <= doc_y < LITEM_Y + LITEM_H
    cmp r10d, [r13 + LITEM_Y]
    jl .next
    mov edi, [r13 + LITEM_Y]
    add edi, ecx
    cmp r10d, edi
    jge .next

    ; area = w * h; prefer smallest area (<= so deeper/later wins ties)
    movsxd rdx, edx
    movsxd rcx, ecx
    imul rdx, rcx
    cmp rdx, rbx
    ja .next
    mov rbx, rdx
    mov eax, [r13 + LITEM_NODE_IDX]

.next:
    inc r12d
    jmp .scan

.done:
    pop r13
    pop r12
    pop rbx
    ret
.none:
    mov eax, -1
    ret

; ============================================================================
; Internal: dt_fill_band(rdi=fb_ptr, rsi=outer4_ptr, rdx=inner4_ptr, ecx=color)
; Fills the 4 non-overlapping strips between outer [x,y,w,h] and inner [x,y,w,h]
; so alpha-blended box-model layers never double-blend over inner layers.
; ============================================================================
dt_fill_band:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24                 ; 6 pushes + 24 + ret = 80 (16B aligned)

    mov rbx, rdi                ; fb
    mov r12, rsi                ; outer ptr
    mov r13, rdx                ; inner ptr
    mov r14d, ecx               ; color

    mov eax, [r12 + 8]          ; ow
    test eax, eax
    jle .fb_done
    mov ecx, [r12 + 12]         ; oh
    test ecx, ecx
    jle .fb_done

    ; If inner rect is empty (iw<=0 || ih<=0), fill full outer rect
    cmp dword [r13 + 8], 0
    jle .fill_full
    cmp dword [r13 + 12], 0
    jle .fill_full

    ; Top strip: (ox, oy, ow, iy - oy)
    mov r8d, [r13 + 4]
    sub r8d, [r12 + 4]
    jle .chk_bot
    mov rdi, rbx
    mov esi, [r12 + 0]
    mov edx, [r12 + 4]
    mov ecx, [r12 + 8]
    mov r9d, r14d
    call fb_fill_rect

.chk_bot:
    ; Bottom strip: (ox, iy + ih, ow, (oy + oh) - (iy + ih))
    mov edx, [r13 + 4]
    add edx, [r13 + 12]         ; iy2
    mov r8d, [r12 + 4]
    add r8d, [r12 + 12]         ; oy2
    sub r8d, edx
    jle .chk_left
    mov rdi, rbx
    mov esi, [r12 + 0]
    mov ecx, [r12 + 8]
    mov r9d, r14d
    call fb_fill_rect

.chk_left:
    ; Left strip: (ox, iy, ix - ox, ih)
    mov ecx, [r13 + 0]
    sub ecx, [r12 + 0]
    jle .chk_right
    mov rdi, rbx
    mov esi, [r12 + 0]
    mov edx, [r13 + 4]
    mov r8d, [r13 + 12]
    mov r9d, r14d
    call fb_fill_rect

.chk_right:
    ; Right strip: (ix + iw, iy, (ox + ow) - (ix + iw), ih)
    mov esi, [r13 + 0]
    add esi, [r13 + 8]          ; ix2
    mov ecx, [r12 + 0]
    add ecx, [r12 + 8]          ; ox2
    sub ecx, esi
    jle .fb_done
    mov rdi, rbx
    mov edx, [r13 + 4]
    mov r8d, [r13 + 12]
    mov r9d, r14d
    call fb_fill_rect
    jmp .fb_done

.fill_full:
    mov rdi, rbx
    mov esi, [r12 + 0]
    mov edx, [r12 + 4]
    mov ecx, [r12 + 8]
    mov r8d, [r12 + 12]
    mov r9d, r14d
    call fb_fill_rect

.fb_done:
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; devtools_paint_picker_overlay(rdi=state_ptr, esi=vp_y0, edx=vp_h)
; Paints Chrome's 4-layer translucent box-model overlay (Orange margin, Yellow
; border, Green padding, Blue content) + floating dark <tag>#id.class WxH tooltip.
; ============================================================================
devtools_paint_picker_overlay:
    test rdi, rdi
    jz .po_ret
    cmp dword [rdi + BS_PICKER_ACTIVE], 0
    je .po_ret
    mov eax, [rdi + BS_PICKER_NODE]
    test eax, eax
    js .po_ret
    cmp eax, [rdi + BS_DOC + DOC_NODE_COUNT]
    jge .po_ret
    test edx, edx
    jle .po_ret

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 344                ; 6 pushes + 344 + ret = 400 (16B aligned)

    ; Stack layout:
    ; [rbp - 48]  = state_ptr
    ; [rbp - 56]  = fb_ptr
    ; [rbp - 60]  = vp_y0
    ; [rbp - 64]  = vp_h
    ; [rbp - 68]  = node_idx
    ; [rbp - 76]  = node_ptr
    ; [rbp - 84]  = attr_vp
    ; [rbp - 92]  = attr_vl
    ; [rbp - 112] = margin_rect[4 dwords]
    ; [rbp - 128] = border_rect[4 dwords]
    ; [rbp - 144] = pad_rect[4 dwords]
    ; [rbp - 160] = content_rect[4 dwords]
    ; [rbp - 176] = bt, br, bb, bl (4 dwords)
    ; [rbp - 320] = tip_buf[144]
    mov [rbp - 48], rdi
    mov [rbp - 60], esi
    mov [rbp - 64], edx
    mov [rbp - 68], eax
    mov rbx, rdi
    lea r12, [rbx + BS_FB]
    mov [rbp - 56], r12

    mov r8, [rbx + BS_LAYOUT + LAY_ITEMS_PTR]
    mov r9d, [rbx + BS_LAYOUT + LAY_ITEM_COUNT]
    test r8, r8
    jz .po_done
    test r9d, r9d
    jle .po_done

    ; Union bounding rect of all LayoutItems belonging to node_idx
    mov r10d, 0x7FFFFFFF        ; min_x
    mov r11d, 0x7FFFFFFF        ; min_y
    mov r13d, 0x80000000        ; max_x
    mov r14d, 0x80000000        ; max_y
    xor r15d, r15d              ; found = 0
    xor ecx, ecx                ; i = 0
.po_find:
    cmp ecx, r9d
    jge .po_find_done
    movsxd rdx, ecx
    shl rdx, 6
    cmp [r8 + rdx + LITEM_NODE_IDX], eax
    jne .po_f_next
    cmp dword [r8 + rdx + LITEM_W], 0
    jle .po_f_next
    cmp dword [r8 + rdx + LITEM_H], 0
    jle .po_f_next
    mov r15d, 1
    mov edi, [r8 + rdx + LITEM_X]
    cmp edi, r10d
    cmovl r10d, edi
    add edi, [r8 + rdx + LITEM_W]
    cmp edi, r13d
    cmovg r13d, edi
    mov edi, [r8 + rdx + LITEM_Y]
    cmp edi, r11d
    cmovl r11d, edi
    add edi, [r8 + rdx + LITEM_H]
    cmp edi, r14d
    cmovg r14d, edi
.po_f_next:
    inc ecx
    jmp .po_find

.po_find_done:
    test r15d, r15d
    jz .po_done

    ; Convert doc coords -> screen coords for border_rect
    sub r11d, [rbx + BS_SCROLL_Y]
    add r11d, [rbp - 60]        ; sy = min_y - scroll_y + vp_y0
    sub r13d, r10d              ; bw
    sub r14d, r11d
    sub r14d, [rbx + BS_SCROLL_Y]
    add r14d, [rbp - 60]        ; bh = max_y - min_y (wait: recalc cleanly!)
    ; Let's recompute bh = (max_y - scroll + vp_y0) - sy = exact!
    ; Actually compute sy_end = max_y - scroll + vp_y0, then bh = sy_end - sy:
    ; Restore from original: above did r14d -= r11d; r14d -= scroll; r14d += vp_y0
    ; Wait: r11d = min_y - scroll + vp_y0, so max_y - (min_y - scroll + vp_y0) - scroll + vp_y0 = max_y - min_y!
    ; Double check: (max_y - min_y + scroll - vp_y0) - scroll + vp_y0 = max_y - min_y! Exact!
    test r13d, r13d
    jle .po_done
    test r14d, r14d
    jle .po_done

    mov [rbp - 128 + 0], r10d   ; border.x
    mov [rbp - 128 + 4], r11d   ; border.y
    mov [rbp - 128 + 8], r13d   ; border.w
    mov [rbp - 128 + 12], r14d  ; border.h

    ; Fetch DomNode* & CssExt*
    mov rax, [rbx + BS_DOC + DOC_NODES_PTR]
    test rax, rax
    jz .po_done
    movsxd r15, dword [rbp - 68]
    shl r15, 7
    add r15, rax
    mov [rbp - 76], r15

    ; Extract border widths (bt, br, bb, bl) from css_get_ext or SFLAG_HAS_BORDER
    mov edi, [rbp - 68]
    call css_get_ext
    xor r8d, r8d                ; bt
    xor r9d, r9d                ; br
    xor r10d, r10d              ; bb
    xor r11d, r11d              ; bl
    test rax, rax
    jz .chk_bdr_flag
    mov r8d, [rax + CE_BT_W]
    mov r9d, [rax + CE_BR_W]
    mov r10d, [rax + CE_BB_W]
    mov r11d, [rax + CE_BL_W]
    mov ecx, r8d
    or ecx, r9d
    or ecx, r10d
    or ecx, r11d
    jnz .bdr_ok
    mov ecx, [rax + CE_BORDER_W]
    test ecx, ecx
    jle .chk_bdr_flag
    mov r8d, ecx
    mov r9d, ecx
    mov r10d, ecx
    mov r11d, ecx
    jmp .bdr_ok
.chk_bdr_flag:
    test byte [r15 + NODE_STYLE_FLAGS], SFLAG_HAS_BORDER
    jz .bdr_ok
    mov r8d, 1
    mov r9d, 1
    mov r10d, 1
    mov r11d, 1
.bdr_ok:
    mov [rbp - 176 + 0], r8d    ; bt
    mov [rbp - 176 + 4], r9d    ; br
    mov [rbp - 176 + 8], r10d   ; bb
    mov [rbp - 176 + 12], r11d  ; bl

    ; Compute margin_rect from border_rect + clamped margins
    mov eax, [r15 + NODE_STYLE_M_TOP]
    test eax, eax
    jns .mt_ok
    xor eax, eax
.mt_ok:
    mov ecx, [r15 + NODE_STYLE_M_BOT]
    test ecx, ecx
    jns .mb_ok
    xor ecx, ecx
.mb_ok:
    mov edx, [r15 + NODE_STYLE_M_LEFT]
    test edx, edx
    jns .ml_ok
    xor edx, edx
.ml_ok:
    mov esi, [r15 + NODE_STYLE_M_RIGHT]
    test esi, esi
    jns .mr_ok
    xor esi, esi
.mr_ok:
    mov edi, [rbp - 128 + 0]
    sub edi, edx
    mov [rbp - 112 + 0], edi    ; margin.x
    mov edi, [rbp - 128 + 4]
    sub edi, eax
    mov [rbp - 112 + 4], edi    ; margin.y
    mov edi, [rbp - 128 + 8]
    add edi, edx
    add edi, esi
    mov [rbp - 112 + 8], edi    ; margin.w
    mov edi, [rbp - 128 + 12]
    add edi, eax
    add edi, ecx
    mov [rbp - 112 + 12], edi   ; margin.h

    ; Compute pad_rect = border_rect inset by (bt, br, bb, bl)
    mov eax, [rbp - 128 + 0]
    add eax, [rbp - 176 + 12]   ; + bl
    mov [rbp - 144 + 0], eax
    mov eax, [rbp - 128 + 4]
    add eax, [rbp - 176 + 0]    ; + bt
    mov [rbp - 144 + 4], eax
    mov eax, [rbp - 128 + 8]
    sub eax, [rbp - 176 + 12]
    sub eax, [rbp - 176 + 4]
    jns .pw_ok
    xor eax, eax
.pw_ok:
    mov [rbp - 144 + 8], eax
    mov eax, [rbp - 128 + 12]
    sub eax, [rbp - 176 + 0]
    sub eax, [rbp - 176 + 8]
    jns .ph_ok
    xor eax, eax
.ph_ok:
    mov [rbp - 144 + 12], eax

    ; Compute content_rect = pad_rect inset by (pt, pr, pb, pl)
    mov eax, [r15 + NODE_STYLE_P_TOP]
    test eax, eax
    jns .pt_ok
    xor eax, eax
.pt_ok:
    mov ecx, [r15 + NODE_STYLE_P_BOT]
    test ecx, ecx
    jns .pb_ok
    xor ecx, ecx
.pb_ok:
    mov edx, [r15 + NODE_STYLE_P_LEFT]
    test edx, edx
    jns .pl_ok
    xor edx, edx
.pl_ok:
    mov esi, [r15 + NODE_STYLE_P_RIGHT]
    test esi, esi
    jns .pr_ok
    xor esi, esi
.pr_ok:
    mov edi, [rbp - 144 + 0]
    add edi, edx
    mov [rbp - 160 + 0], edi
    mov edi, [rbp - 144 + 4]
    add edi, eax
    mov [rbp - 160 + 4], edi
    mov edi, [rbp - 144 + 8]
    sub edi, edx
    sub edi, esi
    jns .cw_ok
    xor edi, edi
.cw_ok:
    mov [rbp - 160 + 8], edi
    mov edi, [rbp - 144 + 12]
    sub edi, eax
    sub edi, ecx
    jns .ch_ok
    xor edi, edi
.ch_ok:
    mov [rbp - 160 + 12], edi

    ; Clip strictly to viewport [0..FB_WIDTH, vp_y0..vp_y0+vp_h]
    mov rdi, r12
    xor esi, esi
    mov edx, [rbp - 60]
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, [rbp - 64]
    call fb_set_clip

    ; Layer 1: Orange margin band
    mov rdi, r12
    lea rsi, [rbp - 112]
    lea rdx, [rbp - 128]
    mov ecx, DT_BM_MARGIN
    call dt_fill_band

    ; Layer 2: Yellow border band
    mov rdi, r12
    lea rsi, [rbp - 128]
    lea rdx, [rbp - 144]
    mov ecx, DT_BM_BORDER
    call dt_fill_band

    ; Layer 3: Green padding band
    mov rdi, r12
    lea rsi, [rbp - 144]
    lea rdx, [rbp - 160]
    mov ecx, DT_BM_PAD
    call dt_fill_band

    ; Layer 4: Blue inner content box
    mov rdi, r12
    mov esi, [rbp - 160 + 0]
    mov edx, [rbp - 160 + 4]
    mov ecx, [rbp - 160 + 8]
    mov r8d, [rbp - 160 + 12]
    mov r9d, DT_BM_CONTENT
    call fb_fill_rect

    ; --- Build floating tooltip string: "<tag>#id.class  WxH" ---
    lea r14, [rbp - 320]        ; write cursor
    mov r15, [rbp - 76]
    mov edi, [r15 + NODE_TAG_ID]
    call dom_tag_name
    mov r13, rax
    mov rdi, rax
    call str_len
    cmp eax, 20
    jle .tt_tl_ok
    mov eax, 20
.tt_tl_ok:
    push rax
    sub rsp, 8
    mov rdi, r14
    mov rsi, r13
    mov edx, eax
    call mem_copy
    add rsp, 8
    pop rax
    add r14, rax

    ; Optional #id
    mov qword [rbp - 84], 0
    mov qword [rbp - 92], 0
    lea rdi, [rbx + BS_DOC]
    mov esi, [rbp - 68]
    lea rdx, [rel s_attr_id]
    mov ecx, 2
    lea r8, [rbp - 84]
    lea r9, [rbp - 92]
    call dom_get_attr
    test eax, eax
    jz .tt_cls
    mov rax, [rbp - 92]
    test rax, rax
    jle .tt_cls
    cmp rax, 24
    jle .tt_idl_ok
    mov rax, 24
.tt_idl_ok:
    mov byte [r14], '#'
    inc r14
    push rax
    sub rsp, 8
    mov rdi, r14
    mov rsi, [rbp - 84]
    mov edx, eax
    call mem_copy
    add rsp, 8
    pop rax
    add r14, rax

    ; Optional .class
.tt_cls:
    mov qword [rbp - 84], 0
    mov qword [rbp - 92], 0
    lea rdi, [rbx + BS_DOC]
    mov esi, [rbp - 68]
    lea rdx, [rel s_attr_class]
    mov ecx, 5
    lea r8, [rbp - 84]
    lea r9, [rbp - 92]
    call dom_get_attr
    test eax, eax
    jz .tt_dim
    mov rax, [rbp - 92]
    test rax, rax
    jle .tt_dim
    cmp rax, 24
    jle .tt_cl_ok
    mov rax, 24
.tt_cl_ok:
    mov byte [r14], '.'
    inc r14
    push rax
    sub rsp, 8
    mov rdi, r14
    mov rsi, [rbp - 84]
    mov edx, eax
    call mem_copy
    add rsp, 8
    pop rax
    add r14, rax

    ; "  WxH"
.tt_dim:
    mov byte [r14], ' '
    mov byte [r14 + 1], ' '
    add r14, 2
    mov edi, [rbp - 128 + 8]
    mov rsi, r14
    call u64_to_dec
    add r14, rax
    mov byte [r14], 'x'
    inc r14
    mov edi, [rbp - 128 + 12]
    mov rsi, r14
    call u64_to_dec
    add r14, rax

    lea rcx, [rbp - 320]
    sub r14, rcx                ; tip_len
    mov r13d, r14d
    shl r13d, 3
    add r13d, 16                ; tip_w = len * 8 + 16

    ; Position tooltip above margin box, or below if clipped at top
    mov r10d, [rbp - 128 + 0]   ; tip_x = border.x
    mov eax, [r12 + FB_WIDTH]
    sub eax, r13d
    sub eax, 4
    cmp r10d, eax
    jle .tx_r_ok
    mov r10d, eax
.tx_r_ok:
    cmp r10d, 4
    jge .tx_l_ok
    mov r10d, 4
.tx_l_ok:

    mov r11d, [rbp - 112 + 4]   ; margin.y
    sub r11d, 26
    mov eax, [rbp - 60]
    add eax, 4
    cmp r11d, eax
    jge .ty_ok
    mov r11d, [rbp - 112 + 4]
    add r11d, [rbp - 112 + 12]
    add r11d, 4
    mov eax, [rbp - 60]
    add eax, [rbp - 64]
    sub eax, 26
    cmp r11d, eax
    jle .ty_ok
    mov r11d, eax
.ty_ok:

    ; Draw floating dark tooltip (#161B22) + #30363D border + crisp text
    push r10
    push r11
    mov rdi, r12
    mov esi, r10d
    mov edx, r11d
    mov ecx, r13d
    mov r8d, 22
    mov r9d, DT_TIP_BG
    call fb_fill_rect

    mov rdi, r12
    mov esi, [rsp + 8]
    mov edx, [rsp]
    mov ecx, r13d
    mov r8d, 22
    mov r9d, DT_BORDER
    call fb_draw_rect_outline

    mov rdi, r12
    mov esi, [rsp + 8]
    add esi, 8
    mov edx, [rsp]
    add edx, 4
    lea rcx, [rbp - 320]
    mov r8d, r14d
    mov r9d, DT_TAG_BLUE
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO | LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    pop r11
    pop r10

    mov rdi, r12
    call fb_clear_clip

.po_done:
    add rsp, 344
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.po_ret:
    ret

; ============================================================================
; devtools_paint(rdi=state_ptr)
; Paints the full F12 split-pane DevTools drawer (picker + 6 sub-tabs + active pane).
; ============================================================================
devtools_paint:
    cmp dword [rdi + BS_DEVTOOLS_OPEN], 0
    je .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120                ; 120 % 16 == 8 -> aligned after 6 pushes

    ; Locals:
    ; [rbp - 48]  = y0 (dword)
    ; [rbp - 56]  = cur_ptr (qword)
    ; [rbp - 152] = hdr_buf[96]
    mov rbx, rdi                ; state_ptr
    lea r12, [rbx + BS_FB]      ; fb_ptr

    mov r13d, [r12 + FB_HEIGHT]
    sub r13d, CHROME_BOT_H + DEVTOOLS_H
    cmp r13d, CHROME_HEADER_H
    jge .y0_ok
    mov r13d, CHROME_HEADER_H
.y0_ok:
    mov [rbp - 48], r13d

    ; 1. Pane dark background
    mov rdi, r12
    xor esi, esi
    mov edx, r13d
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, DEVTOOLS_H
    mov r9d, DT_BG
    call fb_fill_rect

    ; 2. 2px blue top splitter bar
    mov rdi, r12
    xor esi, esi
    mov edx, r13d
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 2
    mov r9d, DT_ACCENT
    call fb_fill_rect

    ; 3. Sub-tab header bar (y0 + 2 .. y0 + 30)
    mov rdi, r12
    xor esi, esi
    lea edx, [r13d + 2]
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, 28
    mov r9d, DT_HDR_BG
    call fb_fill_rect

    ; Header bottom 1px border
    mov rdi, r12
    xor esi, esi
    lea edx, [r13d + 29]
    mov ecx, [r12 + FB_WIDTH]
    mov r8d, DT_BORDER
    call fb_draw_hline

    ; 4. Far-left Inspect Picker toggle button [+] (x=8..34) + 6 sub-tabs
    mov r9d, DT_BG
    cmp dword [rbx + BS_PICKER_ACTIVE], 0
    je .pk_bg_ok
    mov r9d, DT_SEL_BG
.pk_bg_ok:
    mov rdi, r12
    mov esi, 8
    lea edx, [r13d + 5]
    mov ecx, 28
    mov r8d, 20
    call fb_fill_rect
    mov r9d, DT_BORDER
    cmp dword [rbx + BS_PICKER_ACTIVE], 0
    je .pk_bd_ok
    mov r9d, DT_ACCENT
.pk_bd_ok:
    mov rdi, r12
    mov esi, 8
    lea edx, [r13d + 5]
    mov ecx, 28
    mov r8d, 20
    call fb_draw_rect_outline
    mov r9d, DT_MUTED
    mov eax, LFLAG_MONO
    cmp dword [rbx + BS_PICKER_ACTIVE], 0
    je .pk_tx_ok
    mov r9d, DT_ACCENT
    or eax, LFLAG_BOLD
.pk_tx_ok:
    mov rdi, r12
    mov esi, 10
    lea edx, [r13d + 8]
    lea rcx, [rel s_picker_btn]
    mov r8d, 3
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16

    mov r14d, [rbx + BS_DEVTOOLS_TAB]

    ; --- Tab 0: Elements (x=40..124) ---
    mov r9d, DT_MUTED
    xor eax, eax
    cmp r14d, DTAB_ELEMENTS
    jne .t0_draw
    mov r9d, DT_TEXT
    mov eax, LFLAG_BOLD
.t0_draw:
    mov rdi, r12
    mov esi, 50
    lea edx, [r13d + 8]
    lea rcx, [rel s_tab_elements]
    mov r8d, 8
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16
    cmp r14d, DTAB_ELEMENTS
    jne .t1
    mov rdi, r12
    mov esi, 40
    lea edx, [r13d + 28]
    mov ecx, 84
    mov r8d, 2
    mov r9d, DT_ACCENT
    call fb_fill_rect

    ; --- Tab 1: Network (x=128..206) ---
.t1:
    mov r9d, DT_MUTED
    xor eax, eax
    cmp r14d, DTAB_NETWORK
    jne .t1_draw
    mov r9d, DT_TEXT
    mov eax, LFLAG_BOLD
.t1_draw:
    mov rdi, r12
    mov esi, 139
    lea edx, [r13d + 8]
    lea rcx, [rel s_tab_network]
    mov r8d, 7
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16
    cmp r14d, DTAB_NETWORK
    jne .t2
    mov rdi, r12
    mov esi, 128
    lea edx, [r13d + 28]
    mov ecx, 78
    mov r8d, 2
    mov r9d, DT_ACCENT
    call fb_fill_rect

    ; --- Tab 2: Console (x=210..288) ---
.t2:
    mov r9d, DT_MUTED
    xor eax, eax
    cmp r14d, DTAB_CONSOLE
    jne .t2_draw
    mov r9d, DT_TEXT
    mov eax, LFLAG_BOLD
.t2_draw:
    mov rdi, r12
    mov esi, 221
    lea edx, [r13d + 8]
    lea rcx, [rel s_tab_console]
    mov r8d, 7
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16
    cmp r14d, DTAB_CONSOLE
    jne .t3
    mov rdi, r12
    mov esi, 210
    lea edx, [r13d + 28]
    mov ecx, 78
    mov r8d, 2
    mov r9d, DT_ACCENT
    call fb_fill_rect

    ; --- Tab 3: JIT (x=292..344) ---
.t3:
    mov r9d, DT_MUTED
    xor eax, eax
    cmp r14d, DTAB_JIT
    jne .t3_draw
    mov r9d, DT_ATTR_GREEN
    mov eax, LFLAG_BOLD
.t3_draw:
    mov rdi, r12
    mov esi, 306
    lea edx, [r13d + 8]
    lea rcx, [rel s_tab_jit]
    mov r8d, 3
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16
    cmp r14d, DTAB_JIT
    jne .t4
    mov rdi, r12
    mov esi, 292
    lea edx, [r13d + 28]
    mov ecx, 52
    mov r8d, 2
    mov r9d, DT_ATTR_GREEN
    call fb_fill_rect

    ; --- Tab 4: Sys (x=348..400) ---
.t4:
    mov r9d, DT_MUTED
    xor eax, eax
    cmp r14d, DTAB_SYS
    jne .t4_draw
    mov r9d, DT_CYAN
    mov eax, LFLAG_BOLD
.t4_draw:
    mov rdi, r12
    mov esi, 362
    lea edx, [r13d + 8]
    lea rcx, [rel s_tab_sys]
    mov r8d, 3
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16
    cmp r14d, DTAB_SYS
    jne .t5
    mov rdi, r12
    mov esi, 348
    lea edx, [r13d + 28]
    mov ecx, 52
    mov r8d, 2
    mov r9d, DT_CYAN
    call fb_fill_rect

    ; --- Tab 5: Perf (x=404..464) ---
.t5:
    mov r9d, DT_MUTED
    xor eax, eax
    cmp r14d, DTAB_PERF
    jne .t5_draw
    mov r9d, DT_ATTR_ORANGE
    mov eax, LFLAG_BOLD
.t5_draw:
    mov rdi, r12
    mov esi, 418
    lea edx, [r13d + 8]
    lea rcx, [rel s_tab_perf]
    mov r8d, 4
    sub rsp, 16
    mov [rsp], rax
    call fb_draw_text
    add rsp, 16
    cmp r14d, DTAB_PERF
    jne .hdr_summary
    mov rdi, r12
    mov esi, 404
    lea edx, [r13d + 28]
    mov ecx, 60
    mov r8d, 2
    mov r9d, DT_ATTR_ORANGE
    call fb_fill_rect

    ; 5. Right-side live summary: "DOM: <N> | Reqs: <M>"
.hdr_summary:
    lea r15, [rbp - 152]        ; write cursor
    mov rdi, r15
    lea rsi, [rel s_dom_pre]
    mov edx, 5
    call mem_copy
    add r15, 5

    mov edi, [rbx + BS_DOC + DOC_NODE_COUNT]
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    mov rdi, r15
    lea rsi, [rel s_nodes_mid]
    mov edx, 9
    call mem_copy
    add r15, 9

    mov edi, [rbx + BS_NETLOG_COUNT]
    mov rsi, r15
    call u64_to_dec
    add r15, rax

    lea rcx, [rbp - 152]
    sub r15, rcx                ; total summary len

    ; Measure summary width in fixed-width monospace (8px/char, immune to TTF metrics)
    mov eax, r15d
    shl eax, 3                  ; text_w = len * 8
    mov esi, [r12 + FB_WIDTH]
    sub esi, eax
    sub esi, 18                 ; 18px right margin -> never clips at right edge
    cmp esi, 472
    jl .dispatch_tab

    mov rdi, r12
    lea edx, [r13d + 8]
    lea rcx, [rbp - 152]
    mov r8d, r15d
    mov r9d, DT_MUTED
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16

    ; 6. Dispatch active DevTools sub-tab
.dispatch_tab:
    mov rdi, rbx
    mov esi, r13d
    cmp r14d, DTAB_NETWORK
    je .call_net
    cmp r14d, DTAB_CONSOLE
    je .call_con
    cmp r14d, DTAB_JIT
    je .call_jit
    cmp r14d, DTAB_SYS
    je .call_sys
    cmp r14d, DTAB_PERF
    je .call_perf
    call dt_paint_elements
    jmp .done
.call_net:
    call dt_paint_network
    jmp .done
.call_con:
    call dt_paint_console
    jmp .done
.call_jit:
    call dt_paint_jit
    jmp .done
.call_sys:
    call dt_paint_sys
    jmp .done
.call_perf:
    call dt_paint_perf

.done:
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ============================================================================
; devtools_handle_click(rdi=state_ptr, rsi=mouse_x, rdx=mouse_y) -> rax (1 handled, 0 outside)
; ============================================================================
devtools_handle_click:
    cmp dword [rdi + BS_DEVTOOLS_OPEN], 0
    je .outside

    mov eax, [rdi + BS_FB + FB_HEIGHT]
    sub eax, CHROME_BOT_H       ; y1
    mov ecx, eax
    sub ecx, DEVTOOLS_H         ; y0
    cmp ecx, CHROME_HEADER_H
    jge .y0_ok
    mov ecx, CHROME_HEADER_H
.y0_ok:
    cmp edx, ecx
    jl .outside
    cmp edx, eax
    jge .outside

    ; Inside DevTools pane: clear page/URL focus
    mov dword [rdi + BS_URL_FOCUSED], 0
    mov dword [rdi + BS_FOCUSED_NODE], -1

    ; Check header sub-tab & picker clicks (y0 .. y0 + 30)
    lea r8d, [ecx + DT_HDR_H]
    cmp edx, r8d
    jge .body_click

    ; Far-left [+] Inspect Picker toggle (8..36)
    cmp esi, 8
    jl .handled
    cmp esi, 36
    jge .chk_t0
    xor dword [rdi + BS_PICKER_ACTIVE], 1
    cmp dword [rdi + BS_PICKER_ACTIVE], 0
    jne .handled
    mov dword [rdi + BS_PICKER_NODE], -1
    jmp .handled

.chk_t0:
    ; Tab 0: Elements (40..124)
    cmp esi, 40
    jl .handled
    cmp esi, 124
    jge .chk_t1
    mov dword [rdi + BS_DEVTOOLS_TAB], DTAB_ELEMENTS
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    mov dword [rdi + BS_CONSOLE_FOCUSED], 0
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    jmp .handled

.chk_t1:
    ; Tab 1: Network (128..206)
    cmp esi, 128
    jl .handled
    cmp esi, 206
    jge .chk_t2
    mov dword [rdi + BS_DEVTOOLS_TAB], DTAB_NETWORK
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    mov dword [rdi + BS_CONSOLE_FOCUSED], 0
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    jmp .handled

.chk_t2:
    ; Tab 2: Console (210..288)
    cmp esi, 210
    jl .handled
    cmp esi, 288
    jge .chk_t3
    mov dword [rdi + BS_DEVTOOLS_TAB], DTAB_CONSOLE
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    mov dword [rdi + BS_CONSOLE_FOCUSED], 1
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    jmp .handled

.chk_t3:
    ; Tab 3: JIT (292..344)
    cmp esi, 292
    jl .handled
    cmp esi, 344
    jge .chk_t4
    mov dword [rdi + BS_DEVTOOLS_TAB], DTAB_JIT
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    mov dword [rdi + BS_CONSOLE_FOCUSED], 0
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    jmp .handled

.chk_t4:
    ; Tab 4: Sys (348..400)
    cmp esi, 348
    jl .handled
    cmp esi, 400
    jge .chk_t5
    mov dword [rdi + BS_DEVTOOLS_TAB], DTAB_SYS
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    mov dword [rdi + BS_CONSOLE_FOCUSED], 0
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    jmp .handled

.chk_t5:
    ; Tab 5: Perf (404..464)
    cmp esi, 404
    jl .handled
    cmp esi, 464
    jge .handled
    mov dword [rdi + BS_DEVTOOLS_TAB], DTAB_PERF
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    mov dword [rdi + BS_CONSOLE_FOCUSED], 0
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    jmp .handled

.body_click:
    cmp dword [rdi + BS_DEVTOOLS_TAB], DTAB_CONSOLE
    je .focus_con
    mov dword [rdi + BS_CONSOLE_FOCUSED], 0
    cmp dword [rdi + BS_DEVTOOLS_TAB], DTAB_ELEMENTS
    je .elem_click
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    cmp dword [rdi + BS_DEVTOOLS_TAB], DTAB_JIT
    jne .handled

    ; --- JIT Tab: Bottom 28px Debugger Control Bar ---
    lea r8d, [ecx + DEVTOOLS_H - 28]
    cmp edx, r8d
    jl .jit_row_click
    ; Button 1: [Breakpoint] (12..120)
    cmp esi, 12
    jl .handled
    cmp esi, 120
    jge .dbg_chk_pause
    cmp dword [rdi + BS_DBG_BP_LINE], 0
    jne .dbg_bp_clr
    mov eax, [rdi + BS_DBG_LINE]
    test eax, eax
    jnz .dbg_bp_set
    mov eax, 1
.dbg_bp_set:
    mov [rdi + BS_DBG_BP_LINE], eax
    jmp .handled
.dbg_bp_clr:
    mov dword [rdi + BS_DBG_BP_LINE], 0
    jmp .handled

.dbg_chk_pause:
    ; Button 2: [Pause/Resume] (128..224)
    cmp esi, 128
    jl .handled
    cmp esi, 224
    jge .dbg_chk_step
    xor dword [rdi + BS_DBG_PAUSED], 1
    jmp .handled

.dbg_chk_step:
    ; Button 3: [Step Over] (232..336)
    cmp esi, 232
    jl .handled
    cmp esi, 336
    jge .handled
    inc dword [rdi + BS_DBG_STEP_COUNT]
    inc dword [rdi + BS_DBG_LINE]
    mov dword [rdi + BS_DBG_PAUSED], 1
    jmp .handled

.jit_row_click:
    ; Left column function row selection (x < DT_JIT_SPLIT_X, y >= y0 + 56)
    cmp esi, DT_JIT_SPLIT_X
    jge .handled
    lea r8d, [ecx + 56]
    cmp edx, r8d
    jl .handled
    mov eax, edx
    sub eax, r8d
    xor edx, edx
    mov r9d, 24
    div r9d                     ; eax = clicked row index (0..7)
    cmp eax, 8
    jae .handled
    push rdi
    push rax
    sub rsp, 8
    call dt_jit_total_count
    add rsp, 8
    pop rcx                     ; clicked row
    pop rdi                     ; state_ptr
    cmp ecx, eax
    jge .handled
    mov [rel g_jit_sel_idx], ecx
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    jmp .handled

.elem_click:
    ; Compute split_x = max(260, (FB_WIDTH * 3) / 5)
    push rdx
    mov eax, [rdi + BS_FB + FB_WIDTH]
    imul eax, 3
    xor edx, edx
    mov r9d, 5
    div r9d
    pop rdx
    cmp eax, 260
    jge .esx_ok
    mov eax, 260
.esx_ok:
    cmp esi, eax
    jge .elem_right_click
    ; Left 60% DOM tree row click -> select BS_SELECTED_NODE
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    lea r8d, [ecx + 34]
    cmp edx, r8d
    jl .handled
    mov eax, edx
    sub eax, r8d
    xor edx, edx
    mov r9d, 18
    div r9d
    cmp eax, [rel g_elem_row_count]
    jae .handled
    lea r9, [rel g_elem_row_nodes]
    mov eax, [r9 + rax * 4]
    mov [rdi + BS_SELECTED_NODE], eax
    jmp .handled

.elem_right_click:
    ; Right 40% Styles pane: clicking bottom CSS editor input focuses it
    lea r8d, [ecx + DEVTOOLS_H - 46]
    cmp edx, r8d
    jl .elem_unfocus
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 1
    jmp .handled
.elem_unfocus:
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    jmp .handled

.focus_con:
    mov dword [rdi + BS_CONSOLE_FOCUSED], 1
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0

.handled:
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret

.outside:
    xor eax, eax
    ret

; ============================================================================
; devtools_handle_key(rdi=state_ptr, rsi=key, rdx=mods) -> rax (1 handled, 0 ignored)
; Handles Console REPL typing, Backspace, Enter (js_eval + live DOM repaint), Escape.
; ============================================================================
devtools_handle_key:
    cmp dword [rdi + BS_DEVTOOLS_OPEN], 0
    je .not_handled
    cmp dword [rdi + BS_DEVTOOLS_TAB], DTAB_ELEMENTS
    je .elem_keys
    cmp dword [rdi + BS_DEVTOOLS_TAB], DTAB_JIT
    je .jit_keys
    cmp dword [rdi + BS_DEVTOOLS_TAB], DTAB_CONSOLE
    jne .not_handled
    cmp dword [rdi + BS_CONSOLE_FOCUSED], 0
    je .not_handled
    jmp .con_keys

.elem_keys:
    cmp dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    je .not_handled
    test edx, MOD_CTRL
    jnz .not_handled
    cmp esi, 0x20
    jb .ek_special
    cmp esi, 0x7E
    ja .ek_special
    mov eax, [rdi + BS_STYLE_EDIT_LEN]
    cmp eax, 254
    jae .ret_handled
    mov [rdi + BS_STYLE_EDIT_BUF + rax], sil
    inc eax
    mov [rdi + BS_STYLE_EDIT_LEN], eax
    mov byte [rdi + BS_STYLE_EDIT_BUF + rax], 0
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret
.ek_special:
    cmp esi, UIKEY_BACKSPACE
    je .ek_bs
    cmp esi, UIKEY_ESCAPE
    je .ek_esc
    cmp esi, UIKEY_ENTER
    je .ek_enter
    jmp .not_handled
.ek_bs:
    mov eax, [rdi + BS_STYLE_EDIT_LEN]
    test eax, eax
    jle .ret_handled
    dec eax
    mov [rdi + BS_STYLE_EDIT_LEN], eax
    mov byte [rdi + BS_STYLE_EDIT_BUF + rax], 0
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret
.ek_esc:
    mov dword [rdi + BS_STYLE_EDIT_FOCUSED], 0
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret
.ek_enter:
    push rbx
    mov rbx, rdi
    lea rsi, [rbx + BS_STYLE_EDIT_BUF]
    mov edx, [rbx + BS_STYLE_EDIT_LEN]
    call devtools_apply_style_edit
    test eax, eax
    jz .ek_ent_done
    ; Re-layout immediately if layout buffer is initialized
    cmp qword [rbx + BS_LAYOUT + LAY_ITEMS_PTR], 0
    je .ek_ent_done
    lea rdi, [rbx + BS_DOC]
    call css_apply_document
    mov rdi, rbx
    call layout_build
    mov dword [rbx + BS_DOC + DOC_DIRTY], 0
.ek_ent_done:
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    pop rbx
    mov eax, 1
    ret

.jit_keys:
    ; Up/Down cycles selected compiled JIT function; PgUp/PgDn scrolls disassembly
    test edx, MOD_CTRL
    jnz .not_handled
    cmp esi, UIKEY_UP
    je .jit_up
    cmp esi, UIKEY_DOWN
    je .jit_down
    cmp esi, UIKEY_PGUP
    je .jit_pgup
    cmp esi, UIKEY_PGDN
    je .jit_pgdn
    jmp .not_handled
.jit_up:
    mov eax, [rel g_jit_sel_idx]
    test eax, eax
    jle .jit_handled
    dec eax
    mov [rel g_jit_sel_idx], eax
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    jmp .jit_handled
.jit_down:
    push rdi
    call dt_jit_total_count
    pop rdi
    mov ecx, [rel g_jit_sel_idx]
    inc ecx
    cmp ecx, eax
    jge .jit_handled
    mov [rel g_jit_sel_idx], ecx
    mov dword [rdi + BS_DEVTOOLS_SCROLL], 0
    jmp .jit_handled
.jit_pgup:
    mov eax, [rdi + BS_DEVTOOLS_SCROLL]
    sub eax, 6
    jns .jit_sc_set
    xor eax, eax
    jmp .jit_sc_set
.jit_pgdn:
    mov eax, [rdi + BS_DEVTOOLS_SCROLL]
    add eax, 6
.jit_sc_set:
    mov [rdi + BS_DEVTOOLS_SCROLL], eax
.jit_handled:
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret

.con_keys:

    ; Ignore Ctrl+key combos so global shortcuts (Ctrl+Q, Ctrl+T, etc.) still work
    test edx, MOD_CTRL
    jnz .not_handled

    ; Printable ASCII 0x20..0x7E
    cmp esi, 0x20
    jb .chk_special
    cmp esi, 0x7E
    ja .chk_special

    mov eax, [rdi + BS_CONSOLE_IN_LEN]
    cmp eax, 254
    jae .ret_handled
    mov [rdi + BS_CONSOLE_IN + rax], sil
    inc eax
    mov [rdi + BS_CONSOLE_IN_LEN], eax
    mov byte [rdi + BS_CONSOLE_IN + rax], 0
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret

.chk_special:
    cmp esi, UIKEY_BACKSPACE
    je .do_bs
    cmp esi, UIKEY_ESCAPE
    je .do_esc
    cmp esi, UIKEY_UP
    je .do_up
    cmp esi, UIKEY_DOWN
    je .do_down
    cmp esi, UIKEY_ENTER
    je .do_enter
    jmp .not_handled

.do_bs:
    mov eax, [rdi + BS_CONSOLE_IN_LEN]
    test eax, eax
    jle .ret_handled
    dec eax
    mov [rdi + BS_CONSOLE_IN_LEN], eax
    mov byte [rdi + BS_CONSOLE_IN + rax], 0
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret

.do_esc:
    mov dword [rdi + BS_CONSOLE_FOCUSED], 0
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret

.do_up:
    inc dword [rdi + BS_DEVTOOLS_SCROLL]
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret

.do_down:
    cmp dword [rdi + BS_DEVTOOLS_SCROLL], 0
    jle .ret_handled
    dec dword [rdi + BS_DEVTOOLS_SCROLL]
    mov dword [rdi + BS_NEEDS_REPAINT], 1
    mov eax, 1
    ret

.do_enter:
    push rbx
    push r12
    ; 2 pushes + ret = 24 bytes -> sub rsp, 536 makes 560 (16-byte aligned!)
    ; [rsp..rsp+511] = res_buf[512], [rsp+512] = res_len (qword)
    sub rsp, 536

    mov rbx, rdi
    mov dword [rbx + BS_DEVTOOLS_SCROLL], 0
    mov r12d, [rbx + BS_CONSOLE_IN_LEN]
    test r12d, r12d
    jle .enter_done

    ; 1. Append "> " + input + "\n" to console log
    mov rdi, rbx
    lea rsi, [rel s_con_prompt]
    mov edx, 2
    call dt_append_log

    mov rdi, rbx
    lea rsi, [rbx + BS_CONSOLE_IN]
    mov edx, r12d
    call dt_append_log

    mov rdi, rbx
    lea rsi, [rel s_nl]
    mov edx, 1
    call dt_append_log

    ; 2. Evaluate JS via js_eval(doc, code, len, res_buf, 512, &res_len)
    mov qword [rsp + 512], 0
    lea rdi, [rbx + BS_DOC]
    lea rsi, [rbx + BS_CONSOLE_IN]
    mov edx, r12d
    mov rcx, rsp
    mov r8d, 512
    lea r9, [rsp + 512]
    call js_eval

    mov r12, [rsp + 512]        ; res_len
    test rax, rax
    js .eval_err

    ; Success
    test r12, r12
    jle .eval_undef
    mov rdi, rbx
    lea rsi, [rel s_con_res_pre]
    mov edx, 2
    call dt_append_log

    mov rdi, rbx
    mov rsi, rsp
    mov edx, r12d
    call dt_append_log

    mov rdi, rbx
    lea rsi, [rel s_nl]
    mov edx, 1
    call dt_append_log
    jmp .chk_dirty

.eval_undef:
    mov rdi, rbx
    lea rsi, [rel s_con_undef]
    mov edx, 12
    call dt_append_log
    jmp .chk_dirty

.eval_err:
    test r12, r12
    jle .eval_err_fb
    mov rdi, rbx
    lea rsi, [rel s_con_err_pre]
    mov edx, 2
    call dt_append_log

    mov rdi, rbx
    mov rsi, rsp
    mov edx, r12d
    call dt_append_log

    mov rdi, rbx
    lea rsi, [rel s_nl]
    mov edx, 1
    call dt_append_log
    jmp .chk_dirty

.eval_err_fb:
    mov rdi, rbx
    lea rsi, [rel s_con_err_fb]
    mov edx, 8
    call dt_append_log

    ; 3. If JS mutated DOM/style, restyle & relayout immediately!
.chk_dirty:
    cmp dword [rbx + BS_DOC + DOC_DIRTY], 0
    je .clear_in
    lea rdi, [rbx + BS_DOC]
    call css_apply_document
    mov rdi, rbx
    call layout_build
    mov dword [rbx + BS_DOC + DOC_DIRTY], 0

.clear_in:
    mov dword [rbx + BS_CONSOLE_IN_LEN], 0
    mov byte [rbx + BS_CONSOLE_IN], 0

.enter_done:
    mov dword [rbx + BS_NEEDS_REPAINT], 1
    add rsp, 536
    pop r12
    pop rbx
.ret_handled:
    mov eax, 1
    ret

.not_handled:
    xor eax, eax
    ret
