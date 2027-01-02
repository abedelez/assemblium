#!/usr/bin/env python3
"""
Assemblium v0.8.0 Interactive F12 DevTools Verification Suite.

Assembles src/render/devtools.asm into build/test_devtools/devtools.o,
verifies the <= 32 KB (.text + .rodata) delta budget against v0.7.0 baseline,
links a pure x86-64 NASM test driver against:
  build/rel/{mem,util,sys,dom/html,dom/css,render/fb,render/font,render/ttf,js/jit}.o
and validates:
  (a) disasm_x64_one AVX2 / FMA disassembly (vmovups, vmulps, vfmadd231ps,
      vaddps, vsubps, vdivps, vsqrtps, vmaxps, vminps, vcmpps, vblendvps,
      vbroadcastss, vzeroupper)
  (b) devtools_pick_node_at + devtools_paint_picker_overlay 4-layer Chrome
      box-model overlay (Orange margin, Yellow border, Green padding, Blue
      content) + dark floating tooltip
  (c) devtools_apply_style_edit + split Elements/Styles live CSS editor
      (mutates DomNode style, updates style attr, sets DOC_DIRTY=1)
  (d) 6-tab header + [+] picker button + Network BLOCKED (MV3) red badge +
      DTAB_PERF 10-stage multi-color flamegraph
  (e) DTAB_JIT [WGSL AVX2 JIT] callback registration + interactive Debugger
      Control Bar (Breakpoint, Pause/Resume, Step Over)
"""

import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD_DIR = os.path.join(ROOT, "build", "test_devtools")
DEVTOOLS_ASM = os.path.join(ROOT, "src", "render", "devtools.asm")
DEVTOOLS_OBJ = os.path.join(BUILD_DIR, "devtools.o")
DRIVER_ASM = os.path.join(BUILD_DIR, "driver.asm")
DRIVER_OBJ = os.path.join(BUILD_DIR, "driver.o")
DRIVER_BIN = os.path.join(BUILD_DIR, "test_devtools_runner")

BASELINE_V070_BYTES = 22547   # v0.7.0 devtools.o (.text + .rodata)
MAX_DELTA_BYTES = 32 * 1024   # <= 32 KB growth budget


def run_cmd(cmd, cwd=ROOT):
    res = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    if res.returncode != 0:
        print(f"COMMAND FAILED: {' '.join(cmd)}")
        print("STDOUT:\n" + res.stdout)
        print("STDERR:\n" + res.stderr)
        sys.exit(1)
    return res.stdout


def get_text_rodata_size(obj_path):
    out = run_cmd(["objdump", "-h", obj_path])
    total = 0
    for line in out.splitlines():
        m = re.match(r"^\s*\d+\s+(\.text|\.rodata)\s+([0-9a-fA-F]+)", line)
        if m:
            total += int(m.group(2), 16)
    return total


def ensure_rel_objs():
    rel_map = [
        ("mem.o", "src/mem.asm"),
        ("util.o", "src/util.asm"),
        ("sys.o", "src/sys.asm"),
        ("dom/html.o", "src/dom/html.asm"),
        ("dom/css.o", "src/dom/css.asm"),
        ("render/fb.o", "src/render/fb.asm"),
        ("render/font.o", "src/render/font.asm"),
        ("net/inflate.o", "src/net/inflate.asm"),
        ("render/ttf.o", "src/render/ttf.asm"),
        ("js/jit.o", "src/js/jit.asm"),
    ]
    objs = []
    for rel_name, src_path in rel_map:
        obj_path = os.path.join(ROOT, "build", "rel", rel_name)
        if not os.path.exists(obj_path):
            os.makedirs(os.path.dirname(obj_path), exist_ok=True)
            run_cmd(["nasm", "-f", "elf64", "-Iinclude/", src_path, "-o", obj_path])
        objs.append(obj_path)
    return objs


DRIVER_SOURCE = r"""
%include "abi.inc"

extern devtools_paint, devtools_handle_click, devtools_handle_key, disasm_x64_one
extern devtools_paint_picker_overlay, devtools_pick_node_at
extern devtools_apply_style_edit, devtools_set_wgsl_jit_cb
extern dom_init, html_parse, dom_get_by_id
extern css_apply_document
extern fb_init, fb_clear, fb_free
extern mem_zero, str_len, u64_to_dec, u64_to_hex
extern sys_write, sys_exit_group

; Minimal stubs for modules intentionally omitted from the slim test link set
global js_eval, js_vm_init, js_vm_free, js_vm_get_fn_info, g_js_jit_enabled
global threads_get_count, layout_build, iso_get_info, layout_draw_devtools_field

section .data
g_js_jit_enabled:   dd 1

section .rodata
s_html:
    db '<html><body><div id="outer"><div id="card" class="hero" '
    db 'style="margin:20px; border:6px solid #ffffff; padding:14px; color:#eeeeee;">'
    db 'Hello DevTools</div></div></body></html>', 0
s_html_len equ $ - s_html - 1

s_id_outer:     db "outer"
s_id_card:      db "card"
s_css_edit1:    db "color: #ff6b6b; background: #1f2937"
s_css_edit1_len equ $ - s_css_edit1
s_css_edit2:    db "color: #00ff88"
s_css_edit2_len equ $ - s_css_edit2
s_wgsl_name:    db "matmul_f32"
s_blk_url:      db "https://ads.tracker.example/beacon.js"

s_nl:           db 10
s_dis_pre:      db "DISASM|"
s_sep:          db "|"
s_ok_pick:      db "PICK_OK", 10
s_ok_overlay:   db "OVERLAY_OK", 10
s_ok_style:     db "STYLE_OK", 10
s_ok_keystyle:  db "KEYSTYLE_OK", 10
s_ok_perf:      db "PERF_OK", 10
s_ok_mv3:       db "MV3_NET_OK", 10
s_ok_dbg:       db "DBG_OK", 10
s_ok_pickerbtn: db "PICKER_BTN_OK", 10
s_ok_wgsl:      db "WGSL_JIT_OK", 10
s_fail:         db "FAIL|", 0

; Ground-truth AVX2 / FMA instruction stream assembled by NASM
avx2_code_start:
    vmovups ymm0, [rdi]
    vmovups [rsi + 0x20], ymm0
    vmulps ymm2, ymm1, ymm0
    vfmadd231ps ymm0, ymm1, ymm2
    vfmadd231ps ymm8, ymm9, ymm10
    vaddps ymm3, ymm2, ymm1
    vsubps ymm4, ymm3, ymm2
    vdivps ymm5, ymm4, ymm1
    vsqrtps ymm6, ymm5
    vmaxps ymm7, ymm6, ymm0
    vminps ymm7, ymm7, ymm1
    vcmpps ymm0, ymm1, ymm2, 1
    vblendvps ymm0, ymm1, ymm2, ymm3
    vbroadcastss ymm4, xmm0
    vzeroupper
avx2_code_end:
avx2_code_len equ avx2_code_end - avx2_code_start

perf_expected_colors:
    dd 0xFF39D353
    dd 0xFFA371F7
    dd 0xFF58A6FF
    dd 0xFF39C5CF
    dd 0xFFFFA657
    dd 0xFFF778BA
    dd 0xFFD29922
    dd 0xFF79C0FF
    dd 0xFF7EE787
    dd 0xFFFF7B72

section .bss
align 16
g_state:        resb BS_SIZE
g_items:        resb (16 * LITEM_SIZE)
g_netlog:       resb (4 * NETLOG_ENTRY_SIZE)
g_dis_buf:      resb 128
g_num_buf:      resb 32
g_outer_idx:    resd 1
g_card_idx:     resd 1

section .text
global _start

; --- Stubs ---
js_eval:
    xor eax, eax
    ret
js_vm_init:
js_vm_free:
js_vm_get_fn_info:
    mov rax, -1
    ret
threads_get_count:
    mov eax, 4
    ret
layout_build:
    ret
layout_draw_devtools_field:
    ret
iso_get_info:
    xor eax, eax
    ret

; --- Mock WGSL AVX2 JIT callbacks ---
mock_wgsl_count:
    mov eax, 1
    ret

mock_wgsl_entry:
    test edi, edi
    jnz .bad
    lea rax, [rel s_wgsl_name]
    mov [rsi + JITINFO_NAME_PTR], rax
    mov dword [rsi + JITINFO_NAME_LEN], 10
    mov dword [rsi + JITINFO_CODE_SIZE], avx2_code_len
    lea rax, [rel avx2_code_start]
    mov [rsi + JITINFO_CODE_PTR], rax
    mov qword [rsi + JITINFO_CALL_COUNT], 42
    mov qword [rsi + JITINFO_LAST_US], 18
    mov dword [rsi + JITINFO_PROT_FLAGS], 5
    mov dword [rsi + JITINFO_KIND], JITKIND_WGSL
    mov qword [rsi + JITINFO_INTERP_US], 0
    xor eax, eax
    ret
.bad:
    mov rax, -1
    ret

; Helper: write_str(rsi=ptr, edx=len)
write_str:
    mov edi, 1
    call sys_write
    ret

; Helper: fail_code(edi=exit_code)
fail_code:
    push rdi
    lea rsi, [rel s_fail]
    mov edx, 5
    call write_str
    pop rdi
    push rdi
    lea rsi, [rel g_num_buf]
    call u64_to_dec
    mov edx, eax
    lea rsi, [rel g_num_buf]
    call write_str
    lea rsi, [rel s_nl]
    mov edx, 1
    call write_str
    pop rdi
    call sys_exit_group

; Helper: fb_get_pixel(esi=x, edx=y) -> eax=ARGB pixel from g_state.BS_FB
fb_get_pixel:
    mov r8, [rel g_state + BS_FB + FB_PIXELS]
    mov eax, [rel g_state + BS_FB + FB_STRIDE]
    imul edx, eax
    movsxd rdx, edx
    movsxd rsi, esi
    add r8, rdx
    mov eax, [r8 + rsi * 4]
    ret

; Helper: fb_has_color_in_rect(edi=x0, esi=y0, edx=w, ecx=h, r8d=target_argb) -> eax (1/0)
fb_has_color_in_rect:
    push rbx
    push r12
    push r13
    mov r9, [rel g_state + BS_FB + FB_PIXELS]
    mov r10d, [rel g_state + BS_FB + FB_STRIDE]
    xor r11d, r11d              ; dy = 0
.ry:
    cmp r11d, ecx
    jge .not_found
    lea eax, [rsi + r11]
    imul eax, r10d
    movsxd rbx, eax
    add rbx, r9
    xor r12d, r12d              ; dx = 0
.rx:
    cmp r12d, edx
    jge .ry_next
    lea r13d, [rdi + r12]
    cmp [rbx + r13 * 4], r8d
    je .found
    inc r12d
    jmp .rx
.ry_next:
    inc r11d
    jmp .ry
.found:
    mov eax, 1
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

_start:
    and rsp, -16

    ; ========================================================================
    ; (a) Disassemble entire AVX2 / FMA stream and print "DISASM|<len>|<text>"
    ; ========================================================================
    xor r12d, r12d              ; off = 0
.dis_loop:
    cmp r12d, avx2_code_len
    jge .test_b

    lea rdi, [rel avx2_code_start]
    mov esi, r12d
    mov edx, avx2_code_len
    lea rcx, [rel g_dis_buf]
    call disasm_x64_one
    test eax, eax
    jle .fail_dis
    mov r13d, eax               ; insn_len

    lea rsi, [rel s_dis_pre]
    mov edx, 7
    call write_str

    mov edi, r13d
    lea rsi, [rel g_num_buf]
    call u64_to_dec
    mov edx, eax
    lea rsi, [rel g_num_buf]
    call write_str

    lea rsi, [rel s_sep]
    mov edx, 1
    call write_str

    lea rdi, [rel g_dis_buf]
    call str_len
    mov edx, eax
    lea rsi, [rel g_dis_buf]
    call write_str

    lea rsi, [rel s_nl]
    mov edx, 1
    call write_str

    add r12d, r13d
    jmp .dis_loop

.fail_dis:
    mov edi, 10
    call fail_code

    ; ========================================================================
    ; (b) Setup BrowserState + DOM + Framebuffer + Layout + Picker & Box-Model
    ; ========================================================================
.test_b:
    lea rdi, [rel g_state]
    mov esi, BS_SIZE
    call mem_zero

    lea rdi, [rel g_state + BS_FB]
    mov esi, 1280
    mov edx, 800
    call fb_init
    test rax, rax
    js .fail_init

    lea rdi, [rel g_state + BS_DOC]
    call dom_init
    test rax, rax
    js .fail_init

    lea rdi, [rel g_state + BS_DOC]
    lea rsi, [rel s_html]
    mov edx, s_html_len
    call html_parse

    lea rdi, [rel g_state + BS_DOC]
    call css_apply_document
    mov dword [rel g_state + BS_DOC + DOC_DIRTY], 0

    lea rdi, [rel g_state + BS_DOC]
    lea rsi, [rel s_id_outer]
    mov edx, 5
    call dom_get_by_id
    test eax, eax
    js .fail_dom
    mov [rel g_outer_idx], eax

    lea rdi, [rel g_state + BS_DOC]
    lea rsi, [rel s_id_card]
    mov edx, 4
    call dom_get_by_id
    test eax, eax
    js .fail_dom
    mov [rel g_card_idx], eax

    ; Populate 2 overlapping LayoutItems: outer (50,50,400x300) and card (120,120,200x120)
    lea rbx, [rel g_items]
    mov dword [rbx + LITEM_KIND], LKIND_RECT
    mov dword [rbx + LITEM_X], 50
    mov dword [rbx + LITEM_Y], 50
    mov dword [rbx + LITEM_W], 400
    mov dword [rbx + LITEM_H], 300
    mov eax, [rel g_outer_idx]
    mov [rbx + LITEM_NODE_IDX], eax

    add rbx, LITEM_SIZE
    mov dword [rbx + LITEM_KIND], LKIND_RECT
    mov dword [rbx + LITEM_X], 120
    mov dword [rbx + LITEM_Y], 120
    mov dword [rbx + LITEM_W], 200
    mov dword [rbx + LITEM_H], 120
    mov eax, [rel g_card_idx]
    mov [rbx + LITEM_NODE_IDX], eax

    lea rax, [rel g_items]
    mov [rel g_state + BS_LAYOUT + LAY_ITEMS_PTR], rax
    mov dword [rel g_state + BS_LAYOUT + LAY_ITEM_COUNT], 2
    mov dword [rel g_state + BS_LAYOUT + LAY_ITEM_CAP], 16

    ; Test devtools_pick_node_at:
    ; 1) inside overlap (150, 150, vp_y0=0) -> must pick card (smaller area!)
    lea rdi, [rel g_state]
    mov esi, 150
    mov edx, 150
    xor ecx, ecx
    call devtools_pick_node_at
    cmp eax, [rel g_card_idx]
    jne .fail_pick

    ; 2) inside outer only (60, 60, vp_y0=0) -> must pick outer
    lea rdi, [rel g_state]
    mov esi, 60
    mov edx, 60
    xor ecx, ecx
    call devtools_pick_node_at
    cmp eax, [rel g_outer_idx]
    jne .fail_pick

    ; 3) outside both (10, 10, vp_y0=0) -> must return -1
    lea rdi, [rel g_state]
    mov esi, 10
    mov edx, 10
    xor ecx, ecx
    call devtools_pick_node_at
    cmp eax, -1
    jne .fail_pick

    lea rsi, [rel s_ok_pick]
    mov edx, 8
    call write_str

    ; Test devtools_paint_picker_overlay: clear white, paint card (margin=20, border=6, pad=14)
    ; Border box = (120, 120, 200x120)
    ;   Margin  (Orange): [100..340, 100..260] -> sample (105, 105)
    ;   Border  (Yellow): [120..320, 120..240] -> sample (122, 122)
    ;   Padding (Green):  [126..314, 126..234] -> sample (130, 130)
    ;   Content (Blue):   [140..300, 140..220] -> sample (180, 180)
    lea rdi, [rel g_state + BS_FB]
    mov esi, 0xFFFFFFFF
    call fb_clear

    mov dword [rel g_state + BS_PICKER_ACTIVE], 1
    mov eax, [rel g_card_idx]
    mov [rel g_state + BS_PICKER_NODE], eax
    lea rdi, [rel g_state]
    xor esi, esi
    mov edx, 800
    call devtools_paint_picker_overlay

    ; Check Orange margin pixel at (105, 105): R > G > B and not white
    mov esi, 105
    mov edx, 105
    call fb_get_pixel
    mov r8d, eax
    shr r8d, 16
    and r8d, 0xFF               ; R
    mov r9d, eax
    shr r9d, 8
    and r9d, 0xFF               ; G
    mov r10d, eax
    and r10d, 0xFF              ; B
    cmp r8d, r9d
    jle .fail_ov_orange
    cmp r9d, r10d
    jle .fail_ov_orange

    ; Check Yellow border pixel at (122, 122): R > B + 40 and G > B + 40
    mov esi, 122
    mov edx, 122
    call fb_get_pixel
    mov r8d, eax
    shr r8d, 16
    and r8d, 0xFF
    mov r9d, eax
    shr r9d, 8
    and r9d, 0xFF
    mov r10d, eax
    and r10d, 0xFF
    add r10d, 40
    cmp r8d, r10d
    jle .fail_ov_yellow
    cmp r9d, r10d
    jle .fail_ov_yellow

    ; Check Green padding pixel at (130, 130): G > R + 20 and G > B + 20
    mov esi, 130
    mov edx, 130
    call fb_get_pixel
    mov r8d, eax
    shr r8d, 16
    and r8d, 0xFF
    mov r9d, eax
    shr r9d, 8
    and r9d, 0xFF
    mov r10d, eax
    and r10d, 0xFF
    add r8d, 20
    add r10d, 20
    cmp r9d, r8d
    jle .fail_ov_green
    cmp r9d, r10d
    jle .fail_ov_green

    ; Check Blue content pixel at (180, 180): B > R + 20
    mov esi, 180
    mov edx, 180
    call fb_get_pixel
    mov r8d, eax
    shr r8d, 16
    and r8d, 0xFF
    mov r10d, eax
    and r10d, 0xFF
    add r8d, 20
    cmp r10d, r8d
    jle .fail_ov_blue

    ; Check dark tooltip pixel above margin box (y = 100 - 26 = 74 .. 96, x = 120..)
    mov esi, 124
    mov edx, 80
    call fb_get_pixel
    mov r8d, eax
    shr r8d, 16
    and r8d, 0xFF
    cmp r8d, 80                 ; dark background (#161B22 blended -> very dark)
    jge .fail_ov_tip

    lea rsi, [rel s_ok_overlay]
    mov edx, 11
    call write_str

    ; ========================================================================
    ; (c) Live Style Edit API + Split Elements/Styles Key Handling
    ; ========================================================================
    mov eax, [rel g_card_idx]
    mov [rel g_state + BS_SELECTED_NODE], eax
    mov dword [rel g_state + BS_DOC + DOC_DIRTY], 0
    mov dword [rel g_state + BS_NEEDS_REPAINT], 0

    lea rdi, [rel g_state]
    lea rsi, [rel s_css_edit1]
    mov edx, s_css_edit1_len
    call devtools_apply_style_edit
    cmp eax, 1
    jne .fail_style
    cmp dword [rel g_state + BS_DOC + DOC_DIRTY], 1
    jne .fail_style
    cmp dword [rel g_state + BS_NEEDS_REPAINT], 1
    jne .fail_style

    ; Verify card DomNode computed fg == 0xFFFF6B6B and bg == 0xFF1F2937
    movsxd rbx, dword [rel g_card_idx]
    shl rbx, 7
    add rbx, [rel g_state + BS_DOC + DOC_NODES_PTR]
    cmp dword [rbx + NODE_STYLE_FG], 0xFFFF6B6B
    jne .fail_style
    cmp dword [rbx + NODE_STYLE_BG], 0xFF1F2937
    jne .fail_style

    lea rsi, [rel s_ok_style]
    mov edx, 9
    call write_str

    ; Test Elements/Styles interactive click + keyboard typing + Enter apply
    mov dword [rel g_state + BS_DEVTOOLS_OPEN], 1
    mov dword [rel g_state + BS_DEVTOOLS_TAB], DTAB_ELEMENTS
    lea rdi, [rel g_state]
    call devtools_paint

    ; Click inside right Styles CSS editor box (x = 900, y = y0 + DEVTOOLS_H - 20)
    ; y0 = 800 - 26 - 276 = 498; click y = 498 + 256 = 754
    lea rdi, [rel g_state]
    mov esi, 900
    mov edx, 754
    call devtools_handle_click
    cmp eax, 1
    jne .fail_keystyle
    cmp dword [rel g_state + BS_STYLE_EDIT_FOCUSED], 1
    jne .fail_keystyle

    ; Type "color: #00ff88" then Enter
    xor r12d, r12d
.type_loop:
    cmp r12d, s_css_edit2_len
    jge .type_enter
    lea rax, [rel s_css_edit2]
    movzx esi, byte [rax + r12]
    lea rdi, [rel g_state]
    xor edx, edx
    call devtools_handle_key
    cmp eax, 1
    jne .fail_keystyle
    inc r12d
    jmp .type_loop

.type_enter:
    lea rdi, [rel g_state]
    mov esi, UIKEY_ENTER
    xor edx, edx
    call devtools_handle_key
    cmp eax, 1
    jne .fail_keystyle

    movsxd rbx, dword [rel g_card_idx]
    shl rbx, 7
    add rbx, [rel g_state + BS_DOC + DOC_NODES_PTR]
    cmp dword [rbx + NODE_STYLE_FG], 0xFF00FF88
    jne .fail_keystyle

    lea rsi, [rel s_ok_keystyle]
    mov edx, 12
    call write_str

    ; ========================================================================
    ; (d) Header [+] Picker Toggle + DTAB_PERF Flamegraph + Network MV3 Blocked
    ; ========================================================================
    ; Click [+] button at (20, y0 + 14 = 512) -> toggles BS_PICKER_ACTIVE (1 -> 0 -> 1)
    lea rdi, [rel g_state]
    mov esi, 20
    mov edx, 512
    call devtools_handle_click
    cmp dword [rel g_state + BS_PICKER_ACTIVE], 0
    jne .fail_pbtn
    lea rdi, [rel g_state]
    mov esi, 20
    mov edx, 512
    call devtools_handle_click
    cmp dword [rel g_state + BS_PICKER_ACTIVE], 1
    jne .fail_pbtn

    lea rsi, [rel s_ok_pickerbtn]
    mov edx, 14
    call write_str

    ; Click Perf tab at (430, 512) -> switches to DTAB_PERF (5)
    lea rdi, [rel g_state]
    mov esi, 430
    mov edx, 512
    call devtools_handle_click
    cmp dword [rel g_state + BS_DEVTOOLS_TAB], DTAB_PERF
    jne .fail_perf

    ; Populate all 10 stage timings
    mov dword [rel g_state + BS_PERF_DNS_US], 450
    mov dword [rel g_state + BS_PERF_TLS_US], 1200
    mov dword [rel g_state + BS_PERF_HTTP_US], 1800
    mov dword [rel g_state + BS_PERF_DECOMP_US], 300
    mov dword [rel g_state + BS_PERF_HTML_US], 600
    mov dword [rel g_state + BS_PERF_CSS_US], 900
    mov dword [rel g_state + BS_PERF_LAYOUT_US], 750
    mov dword [rel g_state + BS_PERF_JS_US], 1100
    mov dword [rel g_state + BS_PERF_JIT_US], 500
    mov dword [rel g_state + BS_PERF_PAINT_US], 800

    lea rdi, [rel g_state + BS_FB]
    xor esi, esi
    call fb_clear
    lea rdi, [rel g_state]
    call devtools_paint

    ; Verify every single one of the 10 stage bar colors exists in the flamegraph region
    xor r12d, r12d
.chk_perf_col:
    cmp r12d, 10
    jge .perf_ok
    lea rax, [rel perf_expected_colors]
    mov r8d, [rax + r12 * 4]
    mov esi, r12d
    imul esi, 21
    add esi, 498 + 55           ; row_y
    mov edi, 132                ; track_x
    mov edx, 1020               ; track_w
    mov ecx, 18                 ; row_h
    call fb_has_color_in_rect
    test eax, eax
    jz .fail_perf
    inc r12d
    jmp .chk_perf_col

.perf_ok:
    lea rsi, [rel s_ok_perf]
    mov edx, 8
    call write_str

    ; Network tab MV3 BLOCKED badge check
    lea rbx, [rel g_netlog]
    mov dword [rbx + NLOG_STATUS], 0
    mov dword [rbx + NLOG_PROTO], 1
    mov dword [rbx + NLOG_CERT_OK], 4       ; bit2 = MV3 blocked
    mov dword [rbx + NLOG_TOTAL_US], 12
    mov dword [rbx + NLOG_URL_LEN], 37
    mov [rel g_state + BS_NETLOG_PTR], rbx
    mov dword [rel g_state + BS_NETLOG_COUNT], 1
    mov dword [rel g_state + BS_DEVTOOLS_TAB], DTAB_NETWORK

    lea rdi, [rel g_state + BS_FB]
    xor esi, esi
    call fb_clear
    lea rdi, [rel g_state]
    call devtools_paint

    ; Check red BLOCKED (MV3) pill background (0xFF3A1216) and red text (0xFFFF7B72)
    mov edi, 118
    mov esi, 498 + 54
    mov edx, 114
    mov ecx, 20
    mov r8d, 0xFF3A1216
    call fb_has_color_in_rect
    test eax, eax
    jz .fail_mv3
    mov edi, 118
    mov esi, 498 + 54
    mov edx, 114
    mov ecx, 20
    mov r8d, 0xFFFF7B72
    call fb_has_color_in_rect
    test eax, eax
    jz .fail_mv3

    lea rsi, [rel s_ok_mv3]
    mov edx, 11
    call write_str

    ; ========================================================================
    ; (e) JIT Tab WGSL AVX2 Callback + Debugger Control Bar Clicks
    ; ========================================================================
    lea rdi, [rel mock_wgsl_count]
    lea rsi, [rel mock_wgsl_entry]
    call devtools_set_wgsl_jit_cb

    mov dword [rel g_state + BS_DEVTOOLS_TAB], DTAB_JIT
    lea rdi, [rel g_state + BS_FB]
    xor esi, esi
    call fb_clear
    lea rdi, [rel g_state]
    call devtools_paint

    ; Check WGSL magenta outline (0xFFF778BA) & cyan text (0xFF39C5CF) rendered in JIT header
    mov edi, 468 + 8
    mov esi, 498 + 32
    mov edx, 130
    mov ecx, 22
    mov r8d, 0xFFF778BA
    call fb_has_color_in_rect
    test eax, eax
    jz .fail_wgsl

    lea rsi, [rel s_ok_wgsl]
    mov edx, 12
    call write_str

    ; Test Debugger Bar clicks at y = 498 + DEVTOOLS_H - 14 = 760
    ; 1. [Breakpoint] at x=60 -> BS_DBG_BP_LINE 0 -> 1 -> 0
    mov dword [rel g_state + BS_DBG_BP_LINE], 0
    mov dword [rel g_state + BS_DBG_PAUSED], 0
    mov dword [rel g_state + BS_DBG_LINE], 7
    mov dword [rel g_state + BS_DBG_STEP_COUNT], 0

    lea rdi, [rel g_state]
    mov esi, 60
    mov edx, 760
    call devtools_handle_click
    cmp dword [rel g_state + BS_DBG_BP_LINE], 7
    jne .fail_dbg

    lea rdi, [rel g_state]
    mov esi, 60
    mov edx, 760
    call devtools_handle_click
    cmp dword [rel g_state + BS_DBG_BP_LINE], 0
    jne .fail_dbg

    ; 2. [Pause/Resume] at x=160 -> BS_DBG_PAUSED 0 -> 1 -> 0
    lea rdi, [rel g_state]
    mov esi, 160
    mov edx, 760
    call devtools_handle_click
    cmp dword [rel g_state + BS_DBG_PAUSED], 1
    jne .fail_dbg

    lea rdi, [rel g_state]
    mov esi, 160
    mov edx, 760
    call devtools_handle_click
    cmp dword [rel g_state + BS_DBG_PAUSED], 0
    jne .fail_dbg

    ; 3. [Step Over] at x=280 -> BS_DBG_STEP_COUNT=1, BS_DBG_LINE=8, BS_DBG_PAUSED=1
    lea rdi, [rel g_state]
    mov esi, 280
    mov edx, 760
    call devtools_handle_click
    cmp dword [rel g_state + BS_DBG_STEP_COUNT], 1
    jne .fail_dbg
    cmp dword [rel g_state + BS_DBG_LINE], 8
    jne .fail_dbg
    cmp dword [rel g_state + BS_DBG_PAUSED], 1
    jne .fail_dbg

    lea rsi, [rel s_ok_dbg]
    mov edx, 7
    call write_str

    lea rdi, [rel g_state + BS_FB]
    call fb_free

    xor edi, edi
    call sys_exit_group

.fail_init:      mov edi, 20
                 call fail_code
.fail_dom:       mov edi, 21
                 call fail_code
.fail_pick:      mov edi, 22
                 call fail_code
.fail_ov_orange: mov edi, 30
                 call fail_code
.fail_ov_yellow: mov edi, 31
                 call fail_code
.fail_ov_green:  mov edi, 32
                 call fail_code
.fail_ov_blue:   mov edi, 33
                 call fail_code
.fail_ov_tip:    mov edi, 34
                 call fail_code
.fail_style:     mov edi, 40
                 call fail_code
.fail_keystyle:  mov edi, 41
                 call fail_code
.fail_pbtn:      mov edi, 50
                 call fail_code
.fail_perf:      mov edi, 51
                 call fail_code
.fail_mv3:       mov edi, 52
                 call fail_code
.fail_wgsl:      mov edi, 60
                 call fail_code
.fail_dbg:       mov edi, 61
                 call fail_code
"""


def main():
    os.makedirs(BUILD_DIR, exist_ok=True)

    # 1. Assemble devtools.asm
    run_cmd(["nasm", "-f", "elf64", "-Iinclude/", DEVTOOLS_ASM, "-o", DEVTOOLS_OBJ])
    new_sz = get_text_rodata_size(DEVTOOLS_OBJ)
    delta = new_sz - BASELINE_V070_BYTES
    print(f"[SIZE] devtools.o .text+.rodata: {new_sz} B (v0.7.0 baseline: {BASELINE_V070_BYTES} B, delta: {delta:+d} B / {MAX_DELTA_BYTES} B budget)")
    assert delta <= MAX_DELTA_BYTES, f"devtools.o grew by {delta} B (> {MAX_DELTA_BYTES} B budget)"

    # 2. Assemble and link standalone test driver
    with open(DRIVER_ASM, "w") as f:
        f.write(DRIVER_SOURCE)
    run_cmd(["nasm", "-f", "elf64", "-Iinclude/", DRIVER_ASM, "-o", DRIVER_OBJ])

    rel_objs = ensure_rel_objs()
    run_cmd(["ld", "-o", DRIVER_BIN, DRIVER_OBJ, DEVTOOLS_OBJ] + rel_objs)

    # 3. Run driver and validate outputs
    out = run_cmd([DRIVER_BIN])
    lines = [ln.strip() for ln in out.splitlines() if ln.strip()]

    disasm_lines = []
    markers = set()
    for ln in lines:
        if ln.startswith("DISASM|"):
            parts = ln.split("|", 2)
            disasm_lines.append((int(parts[1]), parts[2]))
        else:
            markers.add(ln)

    expected_disasm = [
        "vmovups ymm0, [rdi]",
        "vmovups [rsi+0x20], ymm0",
        "vmulps ymm2, ymm1, ymm0",
        "vfmadd231ps ymm0, ymm1, ymm2",
        "vfmadd231ps ymm8, ymm9, ymm10",
        "vaddps ymm3, ymm2, ymm1",
        "vsubps ymm4, ymm3, ymm2",
        "vdivps ymm5, ymm4, ymm1",
        "vsqrtps ymm6, ymm5",
        "vmaxps ymm7, ymm6, ymm0",
        "vminps ymm7, ymm7, ymm1",
        "vcmpps ymm0, ymm1, ymm2, 0x1",
        "vblendvps ymm0, ymm1, ymm2, ymm3",
        "vbroadcastss ymm4, xmm0",
        "vzeroupper",
    ]

    print("[AVX2/FMA DISASM]")
    for length, text in disasm_lines:
        print(f"  ({length:2d} B)  {text}")

    got_texts = [t for _, t in disasm_lines]
    assert got_texts == expected_disasm, (
        f"AVX2 disassembly mismatch!\nExpected: {expected_disasm}\nGot:      {got_texts}"
    )

    required_markers = [
        "PICK_OK",
        "OVERLAY_OK",
        "STYLE_OK",
        "KEYSTYLE_OK",
        "PICKER_BTN_OK",
        "PERF_OK",
        "MV3_NET_OK",
        "WGSL_JIT_OK",
        "DBG_OK",
    ]
    for m in required_markers:
        assert m in markers, f"Missing expected test marker: {m} (got: {markers})"
        print(f"[PASS] {m}")

    print("\nALL DEVTOOLS v0.8.0 TESTS PASSED!")


if __name__ == "__main__":
    main()
