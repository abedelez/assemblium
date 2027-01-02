; src/net/mcp.asm - Pure x86-64 Model Context Protocol (MCP) Server over stdio (--mcp)
; Zero C, zero libc, zero external libraries. Newline-delimited JSON-RPC 2.0.

%include "syscall.inc"
%include "abi.inc"

; 1 MB demand-paged workspace layout (allocated once in mcp_serve_loop, freed on EOF)
%define MCP_WORK_SIZE       1048576
%define MCP_RX_OFF          0           ; 64 KB stdin read buffer
%define MCP_RX_CAP          65536
%define MCP_LINE_OFF        65536       ; 64 KB extracted single request line
%define MCP_LINE_CAP        65536
%define MCP_URL_OFF         131072      ; 4 KB decoded URL buffer
%define MCP_URL_CAP         4096
%define MCP_EXPR_OFF        135168      ; 32 KB decoded JS expression buffer
%define MCP_EXPR_CAP        32768
%define MCP_RES_OFF         167936      ; 28 KB JS eval output buffer
%define MCP_RES_CAP         28672
%define MCP_CAP_OFF         196608      ; 256 KB memfd capture buffer (markdown / links)
%define MCP_CAP_CAP         262144
%define MCP_TX_OFF          458752      ; 576 KB JSON-RPC response buffer
%define MCP_TX_CAP          589824

extern sys_read, sys_write_all, sys_close, sys_memfd_create, sys_lseek
extern sys_nanosleep, sys_now_us
extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero, arena_alloc
extern str_len, str_eq, str_eq_ci, str_find_substr, u64_to_dec, i64_to_dec, dec_to_i64
extern url_resolve
extern form_radio_select, form_note_typed
extern browser_navigate, browser_submit_form
extern cli_render_markdown, cli_render_links
extern fb_resize, layout_build, layout_paint
extern png_encode, base64_encode, inflate_raw
extern js_eval, js_trigger_click, js_tick_timers, js_dispatch_key, css_apply_document
extern dom_get_attr, dom_set_attr, dom_get_text_content, dom_query_selector
extern a11y_build, a11y_format_text, a11y_lookup_ref, a11y_paint_som

section .rodata

mcp_hex_lc:         db "0123456789abcdef"
mcp_memfd_name:     db "mcp", 0

; JSON keys
k_id:               db "id"
k_method:           db "method"
k_params:           db "params"
k_name:             db "name"
k_arguments:        db "arguments"
k_url:              db "url"
k_width:            db "width"
k_height:           db "height"
k_expression:       db "expression"
k_som:              db "som"
k_ref:              db "ref"
k_selector:         db "selector"
k_text:             db "text"
k_submit:           db "submit"
k_delta_y:          db "delta_y"
k_direction:        db "direction"
k_timeout_ms:       db "timeout_ms"
k_action:           db "action"

; Attribute & keyword literals
a_href:             db "href"
a_type:             db "type"
a_value:            db "value"
a_checked:          db "checked"
a_oninput:          db "oninput"
a_onchange:         db "onchange"
a_id:               db "id"
v_checkbox:         db "checkbox"
v_radio:            db "radio"
v_submit:           db "submit"
v_button:           db "button"
v_down:             db "down"
v_up:               db "up"
v_top:              db "top"
v_bottom:           db "bottom"
v_back:             db "back"
v_forward:          db "forward"
js_ev_pre:          db 'var _e=document.getElementById("', 0
js_ev_suf:          db '");if(_e&&_e.dispatchEvent){_e.dispatchEvent(new Event("input",{bubbles:true}));_e.dispatchEvent(new Event("change",{bubbles:true}));}', 0

; MCP method names
m_initialize:       db "initialize"
m_initialize_l      equ $ - m_initialize
m_ping:             db "ping"
m_ping_l            equ $ - m_ping
m_tools_list:       db "tools/list"
m_tools_list_l      equ $ - m_tools_list
m_tools_call:       db "tools/call"
m_tools_call_l      equ $ - m_tools_call
m_notif_pre:        db "notifications/"
m_notif_pre_l       equ $ - m_notif_pre

; MCP tool names (10 stateful agent tools)
t_fetch:            db "assemblium_fetch"
t_fetch_l           equ $ - t_fetch
t_links:            db "assemblium_links"
t_links_l           equ $ - t_links
t_screenshot:       db "assemblium_screenshot"
t_screenshot_l      equ $ - t_screenshot
t_eval:             db "assemblium_eval"
t_eval_l            equ $ - t_eval
t_snapshot:         db "assemblium_snapshot"
t_snapshot_l        equ $ - t_snapshot
t_click:            db "assemblium_click"
t_click_l           equ $ - t_click
t_type:             db "assemblium_type"
t_type_l            equ $ - t_type
t_scroll:           db "assemblium_scroll"
t_scroll_l          equ $ - t_scroll
t_wait:             db "assemblium_wait"
t_wait_l            equ $ - t_wait
t_navigate:         db "assemblium_navigate"
t_navigate_l        equ $ - t_navigate

; JSON-RPC 2.0 response fragments (all strictly single-line; caller appends '\n')
j_rpc_pre:          db '{"jsonrpc":"2.0","id":', 0
j_init_res:         db ',"result":{"protocolVersion":"2024-11-05","capabilities":{"tools":{}},"serverInfo":{"name":"assemblium","version":"0.11.0"}}}', 0
j_ping_res:         db ',"result":{}}', 0

; Raw-DEFLATE compressed JSON-RPC schema & response strings (level 9, 2910 -> 726 B)
; Lazily inflated once into mcp_json_bss at mcp_serve_loop entry via inflate_raw.
mcp_json_z:
    db 0xBD,0x56,0x4D,0x6F,0xDB,0x30,0x0C,0xDD,0x4F,0x11,0x74,0x76,0x3F,0xD2,0x0D,0x3D
    db 0xE4,0xB8,0xA2,0x1D,0x36,0xAC,0xC1,0x50,0xB7,0xD8,0xA1,0x28,0x0A,0xC5,0x62,0x62
    db 0x2D,0xB2,0xE4,0x49,0x74,0xB2,0xA0,0xD8,0x7F,0x1F,0xA9,0xA4,0x9D,0xDB,0x38,0x6B
    db 0xD2,0x66,0x05,0x7C,0x22,0x45,0xEA,0x3D,0x3E,0x52,0x66,0x26,0x03,0xC4,0xC6,0xA2
    db 0xEC,0xDF,0x49,0xF4,0xDE,0x46,0xD9,0xBF,0xBE,0x93,0x4E,0x55,0x20,0xFB,0x52,0xC5
    db 0x08,0xD5,0xD0,0x9A,0xA6,0xBA,0x1D,0x01,0x16,0xA5,0xCC,0xA4,0x86,0x58,0x04,0x53
    db 0xA3,0xF1,0x8E,0x0E,0x9C,0xB1,0x55,0x5C,0x5D,0x7C,0x15,0xCA,0x69,0x11,0x00,0x9B
    db 0xE0,0xC4,0xB9,0x0A,0x13,0xED,0x67,0x4E,0xCC,0x0C,0x96,0xA2,0x02,0x54,0x5A,0xA1
    db 0xA2,0x58,0xE3,0xEA,0x06,0xF3,0xA2,0x84,0x4A,0xA5,0xEB,0xE6,0x35,0x5F,0xE2,0x87
    db 0x3F,0xA0,0x40,0x72,0xD7,0xC1,0xD7,0x10,0xD0,0x40,0x64,0x6F,0x13,0x6C,0xEB,0x50
    db 0xC4,0x60,0xDC,0x58,0xFE,0xFE,0x9D,0x11,0xDE,0x9F,0x8D,0x09,0xA0,0x09,0x68,0x3A
    db 0x74,0x43,0xC6,0x2E,0xC4,0xD6,0xB8,0x49,0x7C,0x06,0x31,0xFC,0xC2,0xA0,0x0A,0x24
    db 0xE4,0xD1,0xDB,0x29,0x68,0x51,0xD2,0x75,0xE1,0x3E,0xF2,0x6D,0xF1,0x12,0x4A,0x00
    db 0x17,0x4B,0x8F,0x2B,0xA0,0x2F,0xC0,0x69,0x08,0xA2,0x56,0x63,0x38,0x60,0xE8,0xE8
    db 0xC5,0x47,0x15,0xE1,0xF8,0x83,0xF8,0x36,0xF8,0xB4,0x28,0xB3,0x4F,0x67,0x95,0x15
    db 0x39,0xE0,0x9E,0x1F,0xED,0xB1,0x08,0xBB,0xA1,0x90,0xC9,0x99,0xD1,0x58,0xB6,0x3C
    db 0xC6,0x21,0x8C,0x21,0xB0,0xAB,0x04,0x33,0x2E,0xB1,0xDB,0x17,0x7D,0xD5,0x72,0x0C
    db 0xA9,0xB9,0x40,0xB9,0xA7,0x25,0x59,0x57,0x0D,0x98,0x2A,0xBB,0x52,0x87,0x53,0x32
    db 0x36,0x0A,0x41,0x7C,0xC9,0x49,0xBA,0x9A,0x54,0x8B,0xE4,0x10,0xC6,0x09,0x12,0xD1
    db 0x4C,0x21,0x55,0x48,0xF8,0xC0,0xFA,0xEE,0x8A,0xFC,0xDF,0x7B,0x9E,0x97,0xB7,0x75
    db 0x76,0xAD,0xCA,0x4E,0xD5,0x6B,0x34,0x4E,0xC3,0x53,0xF8,0xAA,0xE6,0x8E,0xE4,0x3A
    db 0x86,0x25,0x2B,0xD5,0xEB,0xCD,0xA9,0x45,0x47,0x02,0xA9,0x43,0xC4,0x35,0xF4,0x6E
    db 0xF6,0xF7,0xAF,0x61,0x70,0xF3,0x3F,0x5A,0x74,0x1D,0xEE,0xC2,0x9A,0x62,0xB2,0x02
    db 0xFA,0x84,0xAD,0x02,0x2C,0x54,0xE0,0x50,0x0C,0x17,0x28,0xA9,0xFE,0x27,0x79,0x2E
    db 0x22,0x99,0x0B,0xF4,0x61,0x5B,0x94,0x94,0xA2,0x53,0x88,0x87,0x7C,0x2F,0xA5,0x90
    db 0x82,0x9E,0x32,0xB8,0x24,0xA3,0x40,0x7A,0x07,0xB8,0xE2,0x5E,0x24,0xA4,0x2D,0x22
    db 0x6F,0x48,0x22,0x93,0x0C,0xA3,0x3B,0xAA,0x19,0x56,0x06,0x9F,0x1F,0xA6,0x45,0x86
    db 0x7F,0x3C,0x30,0xDE,0xAE,0x0E,0x55,0x9E,0xCC,0x8F,0x26,0x68,0xCA,0x44,0x0A,0x65
    db 0xED,0x7C,0x5B,0xDE,0x1A,0x2C,0xAA,0xDB,0x79,0xF7,0x83,0xA0,0x09,0x66,0x81,0x9B
    db 0x4C,0xD2,0x3A,0x0A,0x33,0x65,0x56,0x27,0xE7,0x3B,0x19,0xC5,0xA8,0x25,0x16,0x0B
    db 0x97,0x24,0x9D,0x95,0xC6,0x92,0xBA,0xD4,0xA3,0x74,0x07,0x3F,0x1A,0x68,0x2A,0x08
    db 0x5B,0x3F,0xED,0x2F,0x13,0x8D,0xEF,0xF2,0x0D,0xDE,0x56,0xB1,0xAB,0x1A,0x9B,0xF1
    db 0x75,0x6A,0x6A,0xC6,0xF4,0xE0,0xAD,0x70,0x1E,0x2C,0x1D,0xFC,0x2B,0xE0,0x3F,0x02
    db 0x31,0x2E,0x4D,0x24,0x8C,0x73,0x31,0x54,0xC5,0xE4,0x80,0xCA,0x31,0x53,0x41,0xEF
    db 0xEA,0x11,0x54,0x1B,0xCB,0x46,0xDF,0xBB,0xAC,0xB5,0x53,0x14,0x9E,0x18,0x3B,0x4C
    db 0x5B,0xC5,0x32,0x36,0x55,0xEC,0xBE,0x70,0xF2,0xD1,0x69,0x13,0x4F,0x43,0xE0,0x42
    db 0x63,0x68,0x20,0xDB,0x20,0x58,0x6E,0x72,0xA1,0xA9,0xA8,0xA9,0xB9,0x84,0xBC,0x86
    db 0x70,0x50,0x26,0x2B,0x12,0xE7,0xB2,0xE5,0x3D,0xA8,0x99,0xCD,0xD3,0x5C,0xDB,0xC2
    db 0x39,0x53,0xD4,0x6F,0x9A,0x35,0x19,0xDD,0xAF,0x19,0xAF,0x4F,0x9A,0x3F,0xEC,0x05
    db 0x62,0x94,0xF2,0xBF,0x3E,0xE5,0xE9,0xF2,0xC1,0x76,0x9C,0xD3,0x37,0x6E,0x07,0x29
    db 0xD3,0x10,0x72,0xCB,0x6B,0x41,0x4D,0xFF,0xFA,0x7C,0x03,0xFF,0xD0,0xD0,0x74,0x2E
    db 0xCC,0x17,0x19,0x97,0x0B,0x00,0xFF,0xF4,0x81,0xD3,0xD1,0xEF,0x79,0x91,0x95,0x75
    db 0xD7,0x94,0x65,0xEF,0xFD,0xD1,0xF1,0x61,0x8F,0xF4,0xA5,0xDF,0x30,0x8B,0xDE,0x97
    db 0xE7,0x80,0xA5,0xD7,0x6D,0xAA,0x0C,0xAC,0x2B,0xEC,0xA8,0x1D,0x76,0xE5,0x26,0x8E
    db 0x77,0x58,0xDE,0x89,0xD7,0x87,0x1C,0xB6,0x43,0x3E,0x3B,0x42,0x67,0xB4,0xB8,0xA0
    db 0x81,0x80,0x88,0x1C,0xF5,0x07
mcp_json_z_len      equ $ - mcp_json_z

; Fetch / agent response fragments (JSON-escaped inside string literal)
hdr_title:          db "Title: ", 0
hdr_url:            db "\nURL: ", 0
hdr_status:         db "\nStatus: ", 0
hdr_nl2:            db "\n\n", 0
hdr_proto_h2:       db "\nProtocol: HTTP/2\nTLS 1.3: ", 0
hdr_proto_h1:       db "\nProtocol: HTTP/1.1\nTLS 1.3: ", 0
hdr_tls_verified:   db "yes (X.509 verified)\n\n", 0
hdr_tls_unver:      db "yes (unverified)\n\n", 0
hdr_tls_no:         db "no\n\n", 0
s_typed_ok:         db "Typed OK", 0
s_wait_ok:          db "OK", 0
s_scr_p1:           db '{\"scroll_y\":', 0
s_scr_p2:           db ',\"content_height\":', 0
s_scr_p3:           db '}', 0
s_nav_p1:           db '{\"url\":\"', 0
s_nav_p2:           db '\",\"title\":\"', 0
s_nav_p3:           db '\",\"status\":', 0
s_nav_p4:           db '}', 0

section .bss
mcp_json_bss:
j_tools_list_res:   resb 2132
j_txt_pre:          resb 46
j_err_txt_pre:      resb 61
j_txt_suf:          resb 6
j_img_pre:          resb 47
j_img_suf:          resb 29
j_fetch_err:        resb 85
j_shot_err:         resb 83
j_notfound_err:     resb 83
j_wait_err:         resb 80
j_hist_err:         resb 82
j_eval_def_err:     resb 16
j_eval_def_err_l    equ $ - j_eval_def_err
j_err_method:       resb 55
j_err_tool:         resb 51
j_err_req:          resb 54
MCP_JSON_RAW_LEN    equ $ - mcp_json_bss    ; 2910 bytes
mcp_json_inflated:  resb 1

section .text

global mcp_serve_loop

; ============================================================================
; 1. Buffer & JSON Helpers
; ============================================================================

; ----------------------------------------------------------------------------
; mcp_buf_append(rdi=dst, rsi=pos, rdx=cap, rcx=src, r8=len) -> rax = new_pos
; ----------------------------------------------------------------------------
mcp_buf_append:
    cmp rsi, rdx
    jae .done
    mov rax, rdx
    sub rax, rsi
    cmp r8, rax
    jbe .copy
    mov r8, rax
.copy:
    test r8, r8
    jz .done
    push rsi
    push r8
    sub rsp, 8
    lea rdi, [rdi + rsi]
    mov rsi, rcx
    mov rdx, r8
    call mem_copy
    add rsp, 8
    pop r8
    pop rsi
    lea rax, [rsi + r8]
    ret
.done:
    mov rax, rsi
    ret

; ----------------------------------------------------------------------------
; mcp_buf_cstr(rdi=dst, rsi=pos, rdx=cap, rcx=cstr) -> rax = new_pos
; ----------------------------------------------------------------------------
mcp_buf_cstr:
    push rdi
    push rsi
    push rdx
    push rcx
    sub rsp, 8                  ; 4 pushes + ret = 40B -> +8 = 48B (16B aligned)
    mov rdi, rcx
    call str_len
    mov r8, rax
    add rsp, 8
    pop rcx
    pop rdx
    pop rsi
    pop rdi
    jmp mcp_buf_append

; ----------------------------------------------------------------------------
; mcp_buf_u64(rdi=dst, rsi=pos, rdx=cap, rcx=val) -> rax = new_pos
; ----------------------------------------------------------------------------
mcp_buf_u64:
    push rbx
    push r12
    push r13
    sub rsp, 32                 ; 3 pushes + ret = 32B -> +32 = 64B (16B aligned)
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rcx
    mov rsi, rsp
    call u64_to_dec
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, rsp
    mov r8, rax
    call mcp_buf_append
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; mcp_json_escape(rdi=dst, rsi=pos, rdx=cap, rcx=src, r8=src_len) -> rax = new_pos
; Escapes JSON string bytes so stdout responses never contain raw newlines/quotes.
; ----------------------------------------------------------------------------
mcp_json_escape:
    test rcx, rcx
    jz .ret_pos
    test r8, r8
    jz .ret_pos
    push rbx
    lea r11, [rel mcp_hex_lc]
    xor r9, r9
.loop:
    cmp r9, r8
    jae .done
    movzx eax, byte [rcx + r9]
    cmp al, '"'
    je .esc2
    cmp al, '\'
    je .esc2
    cmp al, 10
    je .en
    cmp al, 13
    je .er
    cmp al, 9
    je .et
    cmp al, 8
    je .eb
    cmp al, 12
    je .ef
    cmp al, 0x20
    jb .ectrl
    cmp rsi, rdx
    jae .done
    mov [rdi + rsi], al
    inc rsi
    jmp .next
.en:
    mov al, 'n'
    jmp .esc2
.er:
    mov al, 'r'
    jmp .esc2
.et:
    mov al, 't'
    jmp .esc2
.eb:
    mov al, 'b'
    jmp .esc2
.ef:
    mov al, 'f'
.esc2:
    lea r10, [rsi + 2]
    cmp r10, rdx
    ja .done
    mov byte [rdi + rsi], '\'
    mov [rdi + rsi + 1], al
    add rsi, 2
    jmp .next
.ectrl:
    lea r10, [rsi + 6]
    cmp r10, rdx
    ja .done
    mov byte [rdi + rsi], '\'
    mov byte [rdi + rsi + 1], 'u'
    mov byte [rdi + rsi + 2], '0'
    mov byte [rdi + rsi + 3], '0'
    mov ebx, eax
    shr ebx, 4
    and ebx, 15
    mov bl, [r11 + rbx]
    mov [rdi + rsi + 4], bl
    and eax, 15
    mov al, [r11 + rax]
    mov [rdi + rsi + 5], al
    add rsi, 6
.next:
    inc r9
    jmp .loop
.done:
    pop rbx
.ret_pos:
    mov rax, rsi
    ret

; ----------------------------------------------------------------------------
; mcp_skip_ws(rdi=buf, rsi=len, rdx=pos) -> rax = new_pos
; ----------------------------------------------------------------------------
mcp_skip_ws:
    mov rax, rdx
.loop:
    cmp rax, rsi
    jae .done
    movzx ecx, byte [rdi + rax]
    cmp cl, ' '
    je .inc
    cmp cl, 9
    je .inc
    cmp cl, 10
    je .inc
    cmp cl, 13
    je .inc
    ret
.inc:
    inc rax
    jmp .loop
.done:
    ret

; ----------------------------------------------------------------------------
; mcp_skip_str(rdi=buf, rsi=len, rdx=pos) -> rax = pos after closing '"'
; ----------------------------------------------------------------------------
mcp_skip_str:
    lea rax, [rdx + 1]
.loop:
    cmp rax, rsi
    jae .done
    movzx ecx, byte [rdi + rax]
    cmp cl, '\'
    je .esc
    cmp cl, '"'
    je .end_q
    inc rax
    jmp .loop
.esc:
    add rax, 2
    cmp rax, rsi
    jbe .loop
    mov rax, rsi
    ret
.end_q:
    inc rax
.done:
    ret

; ----------------------------------------------------------------------------
; mcp_skip_value(rdi=buf, rsi=len, rdx=pos) -> rax = pos after value
; ----------------------------------------------------------------------------
mcp_skip_value:
    call mcp_skip_ws
    cmp rax, rsi
    jae .done
    movzx ecx, byte [rdi + rax]
    cmp cl, '"'
    jne .chk_nest
    mov rdx, rax
    jmp mcp_skip_str
.chk_nest:
    cmp cl, '{'
    je .nested
    cmp cl, '['
    je .nested
.prim:
    cmp rax, rsi
    jae .done
    movzx ecx, byte [rdi + rax]
    cmp cl, ','
    je .done
    cmp cl, '}'
    je .done
    cmp cl, ']'
    je .done
    cmp cl, ' '
    je .done
    cmp cl, 9
    je .done
    cmp cl, 10
    je .done
    cmp cl, 13
    je .done
    inc rax
    jmp .prim
.nested:
    mov r8d, 1
    inc rax
.nloop:
    cmp rax, rsi
    jae .done
    test r8d, r8d
    jz .done
    movzx ecx, byte [rdi + rax]
    cmp cl, '"'
    jne .n_other
    push r8
    mov rdx, rax
    call mcp_skip_str
    pop r8
    jmp .nloop
.n_other:
    cmp cl, '{'
    je .n_inc
    cmp cl, '['
    je .n_inc
    cmp cl, '}'
    je .n_dec
    cmp cl, ']'
    je .n_dec
    inc rax
    jmp .nloop
.n_inc:
    inc r8d
    inc rax
    jmp .nloop
.n_dec:
    dec r8d
    inc rax
    jmp .nloop
.done:
    ret

; ----------------------------------------------------------------------------
; mcp_find_key(rdi=obj, rsi=len, rdx=key, rcx=key_len) -> rax = val offset or -1
; Matches top-level keys of the JSON object at obj.
; ----------------------------------------------------------------------------
mcp_find_key:
    test rdi, rdi
    jz .nf_early
    test rsi, rsi
    jz .nf_early
    push rbx
    push r12
    push r13
    push r14
    push r15                    ; 5 pushes + ret = 48B (16B aligned)
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    xor edx, edx
    call mcp_skip_ws
    cmp rax, r12
    jae .not_found
    cmp byte [rbx + rax], '{'
    jne .not_found
    inc rax

.pair:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rax
    call mcp_skip_ws
    cmp rax, r12
    jae .not_found
    movzx ecx, byte [rbx + rax]
    cmp cl, ','
    jne .chk_end
    inc rax
    jmp .pair
.chk_end:
    cmp cl, '}'
    je .not_found
    cmp cl, '"'
    jne .not_found

    lea r15, [rax + 1]          ; key start
    mov rdi, rbx
    mov rsi, r12
    mov rdx, rax
    call mcp_skip_str
    mov r8, rax
    sub r8, r15
    dec r8                      ; key content len

    mov rdi, rbx
    mov rsi, r12
    mov rdx, rax
    push r8
    sub rsp, 8
    call mcp_skip_ws
    add rsp, 8
    pop r8
    cmp rax, r12
    jae .not_found
    cmp byte [rbx + rax], ':'
    jne .not_found
    inc rax

    mov rdi, rbx
    mov rsi, r12
    mov rdx, rax
    push r8
    sub rsp, 8
    call mcp_skip_ws
    add rsp, 8
    pop r8
    cmp rax, r12
    jae .not_found

    push rax
    sub rsp, 8
    lea rdi, [rbx + r15]
    mov rsi, r8
    mov rdx, r13
    mov rcx, r14
    call str_eq
    mov edx, eax
    add rsp, 8
    pop rax
    test edx, edx
    jnz .found

    mov rdi, rbx
    mov rsi, r12
    mov rdx, rax
    call mcp_skip_value
    jmp .pair

.found:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.nf_early:
    mov rax, -1
    ret

; ----------------------------------------------------------------------------
; mcp_parse_string(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap) -> rax = len or -1
; Decodes a JSON string literal: \", \\, \/, \n, \r, \t, \b, \f, \uXXXX.
; ----------------------------------------------------------------------------
mcp_parse_string:
    test rdi, rdi
    jz .fail_early
    test rcx, rcx
    jz .fail_early
    push rbx
    push r12
    push r13
    push r14
    push r15                    ; 16B aligned
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    lea r14, [rcx - 1]          ; reserve 1 byte for NUL

    xor edx, edx
    call mcp_skip_ws
    cmp rax, r12
    jae .fail
    cmp byte [rbx + rax], '"'
    jne .fail
    inc rax
    mov r15, rax
    xor r8, r8                  ; out_pos

.loop:
    cmp r15, r12
    jae .finish
    movzx eax, byte [rbx + r15]
    inc r15
    cmp al, '"'
    je .finish
    cmp al, '\'
    je .esc
    cmp r8, r14
    jae .loop
    mov [r13 + r8], al
    inc r8
    jmp .loop

.esc:
    cmp r15, r12
    jae .finish
    movzx eax, byte [rbx + r15]
    inc r15
    cmp al, 'n'
    je .e_n
    cmp al, 'r'
    je .e_r
    cmp al, 't'
    je .e_t
    cmp al, 'b'
    je .e_b
    cmp al, 'f'
    je .e_f
    cmp al, 'u'
    je .e_u
    ; '"', '\', '/' -> emit literally
    jmp .emit1
.e_n:
    mov al, 10
    jmp .emit1
.e_r:
    mov al, 13
    jmp .emit1
.e_t:
    mov al, 9
    jmp .emit1
.e_b:
    mov al, 8
    jmp .emit1
.e_f:
    mov al, 12
.emit1:
    cmp r8, r14
    jae .loop
    mov [r13 + r8], al
    inc r8
    jmp .loop

.e_u:
    lea rax, [r15 + 4]
    cmp rax, r12
    ja .loop
    ; Inline 4-hex-digit decoder -> eax = BMP codepoint
    lea r9, [rbx + r15]
    xor eax, eax
    xor ecx, ecx
.hex_loop:
    movzx edx, byte [r9 + rcx]
    shl eax, 4
    cmp dl, '0'
    jb .hex_next
    cmp dl, '9'
    jbe .hex_dig
    or dl, 0x20                 ; fold ASCII A-F -> a-f
    cmp dl, 'a'
    jb .hex_next
    cmp dl, 'f'
    ja .hex_next
    sub edx, 'a' - 10
    jmp .hex_add
.hex_dig:
    sub edx, '0'
.hex_add:
    or eax, edx
.hex_next:
    inc ecx
    cmp ecx, 4
    jb .hex_loop
    add r15, 4

    cmp eax, 0x80
    jb .emit1
    cmp eax, 0x800
    jb .utf8_2
    lea rcx, [r8 + 3]
    cmp rcx, r14
    ja .loop
    mov ecx, eax
    shr ecx, 12
    or ecx, 0xE0
    mov [r13 + r8], cl
    mov ecx, eax
    shr ecx, 6
    and ecx, 0x3F
    or ecx, 0x80
    mov [r13 + r8 + 1], cl
    and eax, 0x3F
    or eax, 0x80
    mov [r13 + r8 + 2], al
    add r8, 3
    jmp .loop
.utf8_2:
    lea rcx, [r8 + 2]
    cmp rcx, r14
    ja .loop
    mov ecx, eax
    shr ecx, 6
    or ecx, 0xC0
    mov [r13 + r8], cl
    and eax, 0x3F
    or eax, 0x80
    mov [r13 + r8 + 1], al
    add r8, 2
    jmp .loop

.finish:
    mov byte [r13 + r8], 0
    mov rax, r8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.fail_early:
    mov rax, -1
    ret

; ============================================================================
; 2. Anonymous memfd Capture Helper
; ============================================================================

; ----------------------------------------------------------------------------
; mcp_capture_memfd(rdi=doc_ptr, rsi=render_fn, rdx=dst_buf, rcx=dst_cap) -> rax = len
; Captures cli_render_markdown / cli_render_links output via memfd_create + lseek.
; ----------------------------------------------------------------------------
mcp_capture_memfd:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8                  ; 6 pushes + ret = 56B -> +8 = 64B (16B aligned)

    mov rbx, rdi                ; doc_ptr
    mov r13, rsi                ; render_fn
    mov rbp, rdx                ; dst_buf
    mov r14, rcx                ; dst_cap

    lea rdi, [rel mcp_memfd_name]
    xor esi, esi                ; flags = 0
    call sys_memfd_create
    test rax, rax
    js .fail
    mov r12, rax                ; memfd

    mov rdi, rbx
    mov rsi, r12
    call r13                    ; render_fn(doc_ptr, memfd)

    ; lseek(memfd, 0, SEEK_SET)
    mov rdi, r12
    xor esi, esi
    xor edx, edx
    call sys_lseek

    ; Read captured bytes back into dst_buf
    xor r15, r15                ; total = 0
.rd_loop:
    cmp r15, r14
    jae .rd_done
    mov rdi, r12
    lea rsi, [rbp + r15]
    mov rdx, r14
    sub rdx, r15
    call sys_read
    cmp rax, -EINTR
    je .rd_loop
    test rax, rax
    jle .rd_done
    add r15, rax
    jmp .rd_loop

.rd_done:
    mov rdi, r12
    call sys_close
    mov rax, r15
    jmp .ret

.fail:
    xor eax, eax
.ret:
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; 3. JSON-RPC 2.0 Request Dispatcher
; ============================================================================

; Stack layout for mcp_dispatch_line (5 pushes -> 16B aligned; sub rsp, 384):
;   [rsp + 0]    qword: id_len
;   [rsp + 8]    qword: method_len
;   [rsp + 16]   qword: params_ptr
;   [rsp + 24]   qword: params_len
;   [rsp + 32]   qword: args_ptr
;   [rsp + 40]   qword: args_len
;   [rsp + 48]   qword: tx_buf (work + MCP_TX_OFF)
;   [rsp + 56]   qword: tmp0 (res_len / png_ptr / new_w)
;   [rsp + 64]   qword: tmp1 (eval_rc / png_len / new_h)
;   [rsp + 72]   qword: tmp2 (png_alloc)
;   [rsp + 80]   qword: tmp3 (b64_buf)
;   [rsp + 88]   qword: tmp4 (b64_cap)
;   [rsp + 96]   qword: scratch_i64
;   [rsp + 104]  qword: work_ptr
;   [rsp + 112]  qword: line_ptr
;   [rsp + 120]  qword: line_len
;   [rsp + 128]  128 bytes: id_buf (raw JSON token of "id")
;   [rsp + 256]  64 bytes:  method_buf
;   [rsp + 320]  64 bytes:  tool_name_buf
%define DL_ID_LEN       0
%define DL_METH_LEN     8
%define DL_PAR_PTR      16
%define DL_PAR_LEN      24
%define DL_ARGS_PTR     32
%define DL_ARGS_LEN     40
%define DL_TX_BUF       48
%define DL_TMP0         56
%define DL_TMP1         64
%define DL_TMP2         72
%define DL_TMP3         80
%define DL_TMP4         88
%define DL_I64          96
%define DL_WORK         104
%define DL_LINE         112
%define DL_LINE_LEN     120
%define DL_ID_BUF       128
%define DL_METH_BUF     256
%define DL_TOOL_BUF     320
%define DL_FRAME        384

; ----------------------------------------------------------------------------
; mcp_dispatch_line(rdi=state_ptr, rsi=work_ptr, rdx=line_ptr, rcx=line_len)
; Parses one JSON-RPC 2.0 request line and writes a single-line JSON reply to stdout.
; ----------------------------------------------------------------------------
mcp_dispatch_line:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, DL_FRAME

    mov r12, rdi                ; r12 = state_ptr
    mov [rsp + DL_WORK], rsi    ; work_ptr
    mov [rsp + DL_LINE], rdx    ; line_ptr
    mov [rsp + DL_LINE_LEN], rcx
    lea rax, [rsi + MCP_TX_OFF]
    mov [rsp + DL_TX_BUF], rax

    ; Skip blank / whitespace-only lines
    mov rdi, rdx
    mov rsi, rcx
    xor edx, edx
    call mcp_skip_ws
    cmp rax, [rsp + DL_LINE_LEN]
    jae .done
    mov rdx, [rsp + DL_LINE]
    cmp byte [rdx + rax], '{'
    jne .done

    ; 1. Extract raw JSON token of "id" (if absent -> notification -> NO output!)
    mov rdi, [rsp + DL_LINE]
    mov rsi, [rsp + DL_LINE_LEN]
    lea rdx, [rel k_id]
    mov ecx, 2
    call mcp_find_key
    test rax, rax
    js .done                    ; notification: no reply!
    mov r13, rax                ; id_start

    mov rdi, [rsp + DL_LINE]
    mov rsi, [rsp + DL_LINE_LEN]
    mov rdx, r13
    call mcp_skip_value
    sub rax, r13                ; id_len
    test rax, rax
    jz .done
    cmp rax, 128
    ja .done
    mov [rsp + DL_ID_LEN], rax

    lea rdi, [rsp + DL_ID_BUF]
    mov rsi, [rsp + DL_LINE]
    add rsi, r13
    mov rdx, rax
    call mem_copy

    ; 2. Start standard JSON-RPC 2.0 prefix in tx_buf: '{"jsonrpc":"2.0","id":<ID>'
    mov rdi, [rsp + DL_TX_BUF]
    xor esi, esi
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_rpc_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rsp + DL_ID_BUF]
    mov r8, [rsp + DL_ID_LEN]
    call mcp_buf_append
    mov r15, rax                ; r15 = tx_pos

    ; 3. Extract "method"
    mov rdi, [rsp + DL_LINE]
    mov rsi, [rsp + DL_LINE_LEN]
    lea rdx, [rel k_method]
    mov ecx, 6
    call mcp_find_key
    test rax, rax
    js .err_invalid_req

    mov rdi, [rsp + DL_LINE]
    add rdi, rax
    mov rsi, [rsp + DL_LINE_LEN]
    sub rsi, rax
    lea rdx, [rsp + DL_METH_BUF]
    mov ecx, 64
    call mcp_parse_string
    test rax, rax
    js .err_invalid_req
    mov [rsp + DL_METH_LEN], rax

    ; Silently ignore any notifications/* method
    cmp rax, m_notif_pre_l
    jb .find_params
    lea rdi, [rsp + DL_METH_BUF]
    mov esi, m_notif_pre_l
    lea rdx, [rel m_notif_pre]
    mov ecx, m_notif_pre_l
    call str_eq
    test rax, rax
    jnz .done

.find_params:
    ; 4. Locate optional "params" object
    mov qword [rsp + DL_PAR_PTR], 0
    mov qword [rsp + DL_PAR_LEN], 0
    mov rdi, [rsp + DL_LINE]
    mov rsi, [rsp + DL_LINE_LEN]
    lea rdx, [rel k_params]
    mov ecx, 6
    call mcp_find_key
    test rax, rax
    js .dispatch_method
    mov r13, rax                ; params start offset
    mov rdi, [rsp + DL_LINE]
    mov rsi, [rsp + DL_LINE_LEN]
    mov rdx, r13
    call mcp_skip_value
    sub rax, r13
    mov rcx, [rsp + DL_LINE]
    add rcx, r13
    mov [rsp + DL_PAR_PTR], rcx
    mov [rsp + DL_PAR_LEN], rax

.dispatch_method:
    ; Method 1: initialize
    lea rdi, [rsp + DL_METH_BUF]
    mov rsi, [rsp + DL_METH_LEN]
    lea rdx, [rel m_initialize]
    mov ecx, m_initialize_l
    call str_eq
    test rax, rax
    jnz .h_initialize

    ; Method 2: ping
    lea rdi, [rsp + DL_METH_BUF]
    mov rsi, [rsp + DL_METH_LEN]
    lea rdx, [rel m_ping]
    mov ecx, m_ping_l
    call str_eq
    test rax, rax
    jnz .h_ping

    ; Method 3: tools/list
    lea rdi, [rsp + DL_METH_BUF]
    mov rsi, [rsp + DL_METH_LEN]
    lea rdx, [rel m_tools_list]
    mov ecx, m_tools_list_l
    call str_eq
    test rax, rax
    jnz .h_tools_list

    ; Method 4: tools/call
    lea rdi, [rsp + DL_METH_BUF]
    mov rsi, [rsp + DL_METH_LEN]
    lea rdx, [rel m_tools_call]
    mov ecx, m_tools_call_l
    call str_eq
    test rax, rax
    jnz .h_tools_call

    ; Unknown method -> -32601
    lea rcx, [rel j_err_method]
    jmp .append_and_send

.err_invalid_req:
    lea rcx, [rel j_err_req]
    jmp .append_and_send

; --- initialize ---
.h_initialize:
    lea rcx, [rel j_init_res]
    jmp .append_and_send

; --- ping ---
.h_ping:
    lea rcx, [rel j_ping_res]
    jmp .append_and_send

; --- tools/list ---
.h_tools_list:
    lea rcx, [rel j_tools_list_res]
    jmp .append_and_send

; --- tools/call ---
.h_tools_call:
    mov rdi, [rsp + DL_PAR_PTR]
    mov rsi, [rsp + DL_PAR_LEN]
    lea rdx, [rel k_name]
    mov ecx, 4
    call mcp_find_key
    test rax, rax
    js .err_unknown_tool

    mov rdi, [rsp + DL_PAR_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_PAR_LEN]
    sub rsi, rax
    lea rdx, [rsp + DL_TOOL_BUF]
    mov ecx, 64
    call mcp_parse_string
    test rax, rax
    jle .err_unknown_tool
    mov r14, rax                ; r14 = tool_name_len

    ; Locate params.arguments (optional object)
    mov qword [rsp + DL_ARGS_PTR], 0
    mov qword [rsp + DL_ARGS_LEN], 0
    mov rdi, [rsp + DL_PAR_PTR]
    mov rsi, [rsp + DL_PAR_LEN]
    lea rdx, [rel k_arguments]
    mov ecx, 9
    call mcp_find_key
    test rax, rax
    js .match_tool
    mov r13, rax
    mov rdi, [rsp + DL_PAR_PTR]
    mov rsi, [rsp + DL_PAR_LEN]
    mov rdx, r13
    call mcp_skip_value
    sub rax, r13
    mov rcx, [rsp + DL_PAR_PTR]
    add rcx, r13
    mov [rsp + DL_ARGS_PTR], rcx
    mov [rsp + DL_ARGS_LEN], rax

.match_tool:
    ; Tool 1: assemblium_fetch
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_fetch]
    mov ecx, t_fetch_l
    call str_eq
    test rax, rax
    jnz .tool_fetch

    ; Tool 2: assemblium_links
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_links]
    mov ecx, t_links_l
    call str_eq
    test rax, rax
    jnz .tool_links

    ; Tool 3: assemblium_screenshot
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_screenshot]
    mov ecx, t_screenshot_l
    call str_eq
    test rax, rax
    jnz .tool_screenshot

    ; Tool 4: assemblium_eval
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_eval]
    mov ecx, t_eval_l
    call str_eq
    test rax, rax
    jnz .tool_eval

    ; Tool 5: assemblium_snapshot
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_snapshot]
    mov ecx, t_snapshot_l
    call str_eq
    test rax, rax
    jnz .tool_snapshot

    ; Tool 6: assemblium_click
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_click]
    mov ecx, t_click_l
    call str_eq
    test rax, rax
    jnz .tool_click

    ; Tool 7: assemblium_type
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_type]
    mov ecx, t_type_l
    call str_eq
    test rax, rax
    jnz .tool_type

    ; Tool 8: assemblium_scroll
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_scroll]
    mov ecx, t_scroll_l
    call str_eq
    test rax, rax
    jnz .tool_scroll

    ; Tool 9: assemblium_wait
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_wait]
    mov ecx, t_wait_l
    call str_eq
    test rax, rax
    jnz .tool_wait

    ; Tool 10: assemblium_navigate
    lea rdi, [rsp + DL_TOOL_BUF]
    mov rsi, r14
    lea rdx, [rel t_navigate]
    mov ecx, t_navigate_l
    call str_eq
    test rax, rax
    jnz .tool_navigate

.err_unknown_tool:
    lea rcx, [rel j_err_tool]
    jmp .append_and_send

; ============================================================================
; Tool 1: assemblium_fetch
; ============================================================================
.tool_fetch:
    ; Parse arguments.url -> url_buf
    mov rbx, [rsp + DL_WORK]
    add rbx, MCP_URL_OFF
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_url]
    mov ecx, 3
    call mcp_find_key
    test rax, rax
    js .fetch_failed
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    mov rdx, rbx
    mov ecx, URL_MAX_LEN
    call mcp_parse_string
    test rax, rax
    jle .fetch_failed

    ; Navigate
    mov rdi, r12
    mov rsi, rbx
    mov rdx, rax
    call browser_navigate
    test rax, rax
    js .fetch_failed

    ; Capture cli_render_markdown via memfd
    mov r13, [rsp + DL_WORK]
    add r13, MCP_CAP_OFF
    lea rdi, [r12 + BS_DOC]
    lea rsi, [rel cli_render_markdown]
    mov rdx, r13
    mov ecx, MCP_CAP_CAP
    call mcp_capture_memfd
    mov r14, rax                ; r14 = captured markdown length

    ; Emit JSON text envelope + metadata header + escaped markdown
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov r15, rax

    ; "Title: <title>"
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel hdr_title]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov rcx, [r12 + BS_DOC + DOC_TITLE_PTR]
    mov r8d, [r12 + BS_DOC + DOC_TITLE_LEN]
    call mcp_json_escape
    mov r15, rax

    ; "\nURL: <final_url>"
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel hdr_url]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [r12 + BS_URL_BUF]
    mov r8d, [r12 + BS_URL_LEN]
    call mcp_json_escape
    mov r15, rax

    ; "\nStatus: <status>"
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel hdr_status]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov ecx, [r12 + BS_HTTP_STATUS]
    call mcp_buf_u64
    mov r15, rax

    ; "\nProtocol: HTTP/2|HTTP/1.1\nTLS 1.3: "
    lea rcx, [rel hdr_proto_h1]
    cmp dword [r12 + BS_USED_H2], 0
    je .proto_ok
    lea rcx, [rel hdr_proto_h2]
.proto_ok:
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    call mcp_buf_cstr
    mov r15, rax

    ; TLS 1.3 status + "\n\n"
    lea rcx, [rel hdr_tls_no]
    cmp dword [r12 + BS_USED_TLS], 0
    je .tls_ok
    lea rcx, [rel hdr_tls_unver]
    cmp dword [r12 + BS_CERT_VERIFIED], 0
    je .tls_ok
    lea rcx, [rel hdr_tls_verified]
.tls_ok:
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    call mcp_buf_cstr
    mov r15, rax

    ; Escaped Markdown body
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    mov rcx, r13
    mov r8, r14
    call mcp_json_escape
    mov r15, rax

    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

.fetch_failed:
    lea rcx, [rel j_fetch_err]
    jmp .append_and_send

; ============================================================================
; Tool 2: assemblium_links
; ============================================================================
.tool_links:
    mov rbx, [rsp + DL_WORK]
    add rbx, MCP_URL_OFF
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_url]
    mov ecx, 3
    call mcp_find_key
    test rax, rax
    js .fetch_failed
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    mov rdx, rbx
    mov ecx, URL_MAX_LEN
    call mcp_parse_string
    test rax, rax
    jle .fetch_failed

    mov rdi, r12
    mov rsi, rbx
    mov rdx, rax
    call browser_navigate
    test rax, rax
    js .fetch_failed

    ; Capture cli_render_links via memfd
    mov r13, [rsp + DL_WORK]
    add r13, MCP_CAP_OFF
    lea rdi, [r12 + BS_DOC]
    lea rsi, [rel cli_render_links]
    mov rdx, r13
    mov ecx, MCP_CAP_CAP
    call mcp_capture_memfd
    mov r14, rax

    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov rcx, r13
    mov r8, r14
    call mcp_json_escape
    mov r15, rax

    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

; ============================================================================
; Tool 3: assemblium_screenshot (optional url, width, height, som)
; ============================================================================
.tool_screenshot:
    ; Optional arguments.url -> url_buf (if omitted, screenshot current stateful page!)
    mov rbx, [rsp + DL_WORK]
    add rbx, MCP_URL_OFF
    xor r14, r14                ; url_len = 0 (no nav)
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_url]
    mov ecx, 3
    call mcp_find_key
    test rax, rax
    js .shot_chk_som
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    mov rdx, rbx
    mov ecx, URL_MAX_LEN
    call mcp_parse_string
    test rax, rax
    jle .shot_chk_som
    mov r14, rax                ; save url_len

.shot_chk_som:
    ; Check optional "som": true -> store in [rsp + DL_TMP2]
    mov qword [rsp + DL_TMP2], 0
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_som]
    mov ecx, 3
    call mcp_find_key
    test rax, rax
    js .shot_dims
    mov rcx, [rsp + DL_ARGS_PTR]
    cmp byte [rcx + rax], 't'
    jne .shot_dims
    mov qword [rsp + DL_TMP2], 1

.shot_dims:
    ; Check optional width (320..2560) and height (240..1600)
    mov eax, [r12 + BS_FB + FB_WIDTH]
    mov [rsp + DL_TMP0], rax    ; new_w
    mov eax, [r12 + BS_FB + FB_HEIGHT]
    mov [rsp + DL_TMP1], rax    ; new_h

    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_width]
    mov ecx, 5
    call mcp_find_key
    test rax, rax
    js .shot_chk_h
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    lea rdx, [rsp + DL_I64]
    call dec_to_i64
    test rax, rax
    jz .shot_chk_h
    mov rax, [rsp + DL_I64]
    cmp rax, 320
    jl .shot_chk_h
    cmp rax, 2560
    jg .shot_chk_h
    mov [rsp + DL_TMP0], rax

.shot_chk_h:
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_height]
    mov ecx, 6
    call mcp_find_key
    test rax, rax
    js .shot_resize
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    lea rdx, [rsp + DL_I64]
    call dec_to_i64
    test rax, rax
    jz .shot_resize
    mov rax, [rsp + DL_I64]
    cmp rax, 240
    jl .shot_resize
    cmp rax, 1600
    jg .shot_resize
    mov [rsp + DL_TMP1], rax

.shot_resize:
    mov esi, [rsp + DL_TMP0]
    mov edx, [rsp + DL_TMP1]
    cmp esi, [r12 + BS_FB + FB_WIDTH]
    jne .do_fb_resize
    cmp edx, [r12 + BS_FB + FB_HEIGHT]
    je .shot_nav
.do_fb_resize:
    lea rdi, [r12 + BS_FB]
    call fb_resize

.shot_nav:
    test r14, r14
    jz .shot_paint
    mov rdi, r12
    mov rsi, rbx                ; url_buf
    mov rdx, r14                ; url_len
    call browser_navigate
    test rax, rax
    js .fetch_failed

.shot_paint:
    ; Build layout for current viewport and paint without GUI chrome (draw_chrome=0)
    mov rdi, r12
    call layout_build
    mov rdi, r12
    xor esi, esi
    call layout_paint

    ; Optional Set-of-Mark visual grounding overlay
    cmp qword [rsp + DL_TMP2], 0
    je .shot_encode
    lea rdi, [r12 + BS_DOC]
    lea rsi, [r12 + BS_LAYOUT]
    call a11y_build
    lea rdi, [r12 + BS_FB]
    mov esi, [r12 + BS_SCROLL_Y]
    call a11y_paint_som

.shot_encode:
    ; Encode software framebuffer to PNG
    mov qword [rsp + DL_TMP0], 0    ; png_ptr
    mov qword [rsp + DL_TMP1], 0    ; png_len
    mov qword [rsp + DL_TMP2], 0    ; png_alloc

    mov rdi, [r12 + BS_FB + FB_PIXELS]
    test rdi, rdi
    jz .shot_failed
    mov esi, [r12 + BS_FB + FB_WIDTH]
    mov edx, [r12 + BS_FB + FB_HEIGHT]
    mov ecx, [r12 + BS_FB + FB_STRIDE]
    test esi, esi
    jz .shot_failed
    test edx, edx
    jz .shot_failed
    lea r8, [rsp + DL_TMP0]
    lea r9, [rsp + DL_TMP1]
    lea rax, [rsp + DL_TMP2]
    sub rsp, 16                 ; 7th arg at [rsp] -> [rsp+8] in callee; keeps 16B align
    mov [rsp], rax
    call png_encode
    add rsp, 16

    test rax, rax
    jnz .shot_free_png_fail
    mov r13, [rsp + DL_TMP0]    ; png_ptr
    mov r14, [rsp + DL_TMP1]    ; png_len
    test r13, r13
    jz .shot_free_png_fail
    test r14, r14
    jz .shot_free_png_fail

    ; Dynamically allocate Base64 + JSON envelope: ((png_len + 2) / 3) * 4 + 512
    mov rax, r14
    add rax, 2
    xor edx, edx
    mov rcx, 3
    div rcx
    shl rax, 2
    add rax, 512
    mov [rsp + DL_TMP4], rax    ; b64_cap
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .shot_free_png_fail
    mov [rsp + DL_TMP3], rax    ; b64_buf

    ; Assemble '{"jsonrpc":"2.0","id":<ID>,"result":{"content":[{"type":"image","data":"<B64>","mimeType":"image/png"}]}}\n'
    mov rdi, rax
    xor esi, esi
    mov rdx, [rsp + DL_TMP4]
    lea rcx, [rel j_rpc_pre]
    call mcp_buf_cstr

    mov rdi, [rsp + DL_TMP3]
    mov rsi, rax
    mov rdx, [rsp + DL_TMP4]
    lea rcx, [rsp + DL_ID_BUF]
    mov r8, [rsp + DL_ID_LEN]
    call mcp_buf_append

    mov rdi, [rsp + DL_TMP3]
    mov rsi, rax
    mov rdx, [rsp + DL_TMP4]
    lea rcx, [rel j_img_pre]
    call mcp_buf_cstr
    mov r15, rax

    mov rdi, r13                ; png_ptr
    mov rsi, r14                ; png_len
    mov rdx, [rsp + DL_TMP3]
    add rdx, r15                ; dst
    mov rcx, [rsp + DL_TMP4]
    sub rcx, r15
    sub rcx, 64
    call base64_encode
    add r15, rax

    mov rdi, [rsp + DL_TMP3]
    mov rsi, r15
    mov rdx, [rsp + DL_TMP4]
    lea rcx, [rel j_img_suf]
    call mcp_buf_cstr
    mov r15, rax

    ; Append single terminating '\n'
    mov rdi, [rsp + DL_TMP3]
    mov byte [rdi + r15], 10
    inc r15

    ; Write single-line response to STDOUT_FD
    mov edi, STDOUT_FD
    mov rsi, [rsp + DL_TMP3]
    mov rdx, r15
    call sys_write_all

    ; Free Base64 and PNG allocations cleanly
    mov rdi, [rsp + DL_TMP3]
    mov rsi, [rsp + DL_TMP4]
    call mem_free_pages
    mov rdi, [rsp + DL_TMP0]
    mov rsi, [rsp + DL_TMP2]
    call mem_free_pages
    jmp .done

.shot_free_png_fail:
    mov rdi, [rsp + DL_TMP0]
    test rdi, rdi
    jz .shot_failed
    mov rsi, [rsp + DL_TMP2]
    call mem_free_pages
.shot_failed:
    lea rcx, [rel j_shot_err]
    jmp .append_and_send

; ============================================================================
; Tool 4: assemblium_eval
; ============================================================================
.tool_eval:
    ; Navigate only if arguments.url is present and non-empty
    mov rbx, [rsp + DL_WORK]
    add rbx, MCP_URL_OFF
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_url]
    mov ecx, 3
    call mcp_find_key
    test rax, rax
    js .eval_parse_expr
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    mov rdx, rbx
    mov ecx, URL_MAX_LEN
    call mcp_parse_string
    test rax, rax
    jle .eval_parse_expr

    mov rdi, r12
    mov rsi, rbx
    mov rdx, rax
    call browser_navigate
    test rax, rax
    js .fetch_failed

.eval_parse_expr:
    mov r13, [rsp + DL_WORK]
    add r13, MCP_EXPR_OFF       ; expr_buf
    mov r14, [rsp + DL_WORK]
    add r14, MCP_RES_OFF        ; res_buf
    mov qword [rsp + DL_TMP0], 0    ; res_len = 0
    xor eax, eax                ; expr_len = 0

    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_expression]
    mov ecx, 10
    call mcp_find_key
    test rax, rax
    js .eval_run
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    mov rdx, r13
    mov ecx, MCP_EXPR_CAP - 1
    call mcp_parse_string
    test rax, rax
    jns .eval_run
    xor eax, eax

.eval_run:
    lea rdi, [r12 + BS_DOC]
    mov rsi, r13                ; code_ptr
    mov rdx, rax                ; code_len
    mov rcx, r14                ; out_buf
    mov r8d, MCP_RES_CAP - 1    ; out_cap
    lea r9, [rsp + DL_TMP0]     ; &res_len
    call js_eval
    mov [rsp + DL_TMP1], rax    ; save eval_rc

    ; If JS mutated the DOM/styles, re-apply CSS & rebuild layout
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    je .eval_reply
    lea rdi, [r12 + BS_DOC]
    call css_apply_document
    mov rdi, r12
    call layout_build
    mov dword [r12 + BS_DOC + DOC_DIRTY], 0

.eval_reply:
    mov rax, [rsp + DL_TMP1]
    test rax, rax
    js .eval_is_err

    ; Success
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov rcx, r14
    mov r8, [rsp + DL_TMP0]
    call mcp_json_escape
    mov r15, rax
    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

.eval_is_err:
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_err_txt_pre]
    call mcp_buf_cstr
    mov rcx, r14
    mov r8, [rsp + DL_TMP0]
    test r8, r8
    jnz .eval_err_esc
    lea rcx, [rel j_eval_def_err]
    mov r8d, j_eval_def_err_l
.eval_err_esc:
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    call mcp_json_escape
    mov r15, rax
    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

; ============================================================================
; Tool 5: assemblium_snapshot (optional url)
; ============================================================================
.tool_snapshot:
    mov rbx, [rsp + DL_WORK]
    add rbx, MCP_URL_OFF
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_url]
    mov ecx, 3
    mov r8, rbx
    mov r9d, URL_MAX_LEN
    call mcp_arg_str
    test rax, rax
    jle .snap_build
    mov rdi, r12
    mov rsi, rbx
    mov rdx, rax
    call browser_navigate
    test rax, rax
    js .fetch_failed

.snap_build:
    cmp dword [r12 + BS_DOC + DOC_NODE_COUNT], 0
    je .snap_fmt
    mov rdi, r12
    call layout_build
.snap_fmt:
    lea rdi, [r12 + BS_DOC]
    lea rsi, [r12 + BS_LAYOUT]
    call a11y_build
    mov r13, [rsp + DL_WORK]
    add r13, MCP_CAP_OFF
    mov rdi, r13
    mov esi, MCP_CAP_CAP
    call a11y_format_text
    mov r14d, eax

    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov rcx, r13
    mov r8, r14
    call mcp_json_escape
    mov r15, rax
    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

; ============================================================================
; Tool 6: assemblium_click (ref or selector)
; ============================================================================
.tool_click:
    mov rdi, r12
    mov rsi, [rsp + DL_ARGS_PTR]
    mov rdx, [rsp + DL_ARGS_LEN]
    mov rcx, [rsp + DL_WORK]
    add rcx, MCP_URL_OFF
    call mcp_resolve_target
    test eax, eax
    js .notfound_err
    mov r14d, eax               ; target node_idx

    ; Inspect target node tag
    mov rax, [r12 + BS_DOC + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    mov ebx, [rax + rcx + NODE_TAG_ID]

    cmp ebx, TAG_INPUT
    je .clk_input
    cmp ebx, TAG_TEXTAREA
    je .clk_focus
    cmp ebx, TAG_SELECT
    je .clk_focus
    cmp ebx, TAG_A
    je .clk_link
    cmp ebx, TAG_BUTTON
    je .clk_button
    ; Generic clickable element
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    call js_trigger_click
    jmp .clk_finish

.clk_input:
    ; Check type attribute for checkbox / radio / submit / button
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    lea rdx, [rel a_type]
    mov ecx, 4
    lea r8, [rsp + DL_TMP0]
    lea r9, [rsp + DL_TMP1]
    call dom_get_attr
    test eax, eax
    jz .clk_focus
    mov rdi, [rsp + DL_TMP0]
    mov rsi, [rsp + DL_TMP1]
    lea rdx, [rel v_checkbox]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .clk_toggle
    mov rdi, [rsp + DL_TMP0]
    mov rsi, [rsp + DL_TMP1]
    lea rdx, [rel v_radio]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .clk_radio
    mov rdi, [rsp + DL_TMP0]
    mov rsi, [rsp + DL_TMP1]
    lea rdx, [rel v_submit]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .clk_button
    mov rdi, [rsp + DL_TMP0]
    mov rsi, [rsp + DL_TMP1]
    lea rdx, [rel v_button]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .clk_button
    jmp .clk_focus

.clk_toggle:
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    call mcp_toggle_checked
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    call js_trigger_click
    jmp .clk_finish

.clk_radio:
    ; a radio is only ever checked by a click; the others of its group are cleared
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    call form_radio_select
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    call js_trigger_click
    jmp .clk_finish

.clk_focus:
    mov [r12 + BS_FOCUSED_NODE], r14d
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    call js_trigger_click
    jmp .clk_finish

.clk_button:
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    call js_trigger_click
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    jne .clk_finish
    mov rdi, r12
    mov esi, r14d
    call browser_submit_form
    jmp .clk_finish

.clk_link:
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    call js_trigger_click
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    jne .clk_finish
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    lea rdx, [rel a_href]
    mov ecx, 4
    lea r8, [rsp + DL_TMP0]
    lea r9, [rsp + DL_TMP1]
    call dom_get_attr
    test eax, eax
    jz .clk_finish
    cmp qword [rsp + DL_TMP1], 0
    je .clk_finish
    mov rax, [rsp + DL_TMP0]
    cmp byte [rax], '#'
    je .clk_finish
    mov rbx, [rsp + DL_WORK]
    add rbx, MCP_URL_OFF
    lea rdi, [r12 + BS_CUR_URL]
    mov rsi, [rsp + DL_TMP0]
    mov rdx, [rsp + DL_TMP1]
    mov rcx, rbx
    mov r8d, URL_MAX_LEN
    call url_resolve
    test rax, rax
    jle .clk_finish
    mov rdi, r12
    mov rsi, rbx
    mov rdx, rax
    call browser_navigate

.clk_finish:
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    je .clk_relayout
    lea rdi, [r12 + BS_DOC]
    call css_apply_document
    mov dword [r12 + BS_DOC + DOC_DIRTY], 0
.clk_relayout:
    mov rdi, r12
    call layout_build
    lea rdi, [r12 + BS_DOC]
    lea rsi, [r12 + BS_LAYOUT]
    call a11y_build
    mov r13, [rsp + DL_WORK]
    add r13, MCP_CAP_OFF
    mov rdi, r13
    mov esi, MCP_CAP_CAP
    call a11y_format_text
    mov r14d, eax

    ; Emit "Title: ...\nURL: ...\n\n<snapshot>"
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel hdr_title]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov rcx, [r12 + BS_DOC + DOC_TITLE_PTR]
    mov r8d, [r12 + BS_DOC + DOC_TITLE_LEN]
    call mcp_json_escape
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel hdr_url]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [r12 + BS_URL_BUF]
    mov r8d, [r12 + BS_URL_LEN]
    call mcp_json_escape
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel hdr_nl2]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov rcx, r13
    mov r8, r14
    call mcp_json_escape
    mov r15, rax
    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

; ============================================================================
; Tool 7: assemblium_type (ref or selector, text, optional submit)
; ============================================================================
.tool_type:
    mov rdi, r12
    mov rsi, [rsp + DL_ARGS_PTR]
    mov rdx, [rsp + DL_ARGS_LEN]
    mov rcx, [rsp + DL_WORK]
    add rcx, MCP_URL_OFF
    call mcp_resolve_target
    test eax, eax
    jns .type_have_node
    mov eax, [r12 + BS_FOCUSED_NODE]
    test eax, eax
    js .notfound_err
.type_have_node:
    mov r14d, eax               ; target node_idx

    ; Parse text -> MCP_EXPR_OFF
    mov r13, [rsp + DL_WORK]
    add r13, MCP_EXPR_OFF
    mov byte [r13], 0
    xor ebx, ebx                ; text_len = 0
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_text]
    mov ecx, 4
    mov r8, r13
    mov r9d, 251
    call mcp_arg_str
    test rax, rax
    js .type_write
    mov rbx, rax

.type_write:
    ; Ensure NODE_INPUT_BUF is allocated (256 bytes in DOC_ARENA)
    mov rax, [r12 + BS_DOC + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    lea rdx, [rax + rcx]
    mov rdi, [rdx + NODE_INPUT_BUF]
    test rdi, rdi
    jnz .type_copy
    push rdx
    sub rsp, 8
    lea rdi, [r12 + BS_DOC + DOC_ARENA]
    mov esi, 256
    call arena_alloc
    add rsp, 8
    pop rdx
    test rax, rax
    jz .notfound_err
    mov [rdx + NODE_INPUT_BUF], rax
    mov rdi, rax
.type_copy:
    cmp rbx, 250
    jbe .type_len_ok
    mov ebx, 250
.type_len_ok:
    push rdx
    push rdi
    mov rsi, r13
    mov rdx, rbx
    call mem_copy
    pop rdi
    pop rdx
    mov byte [rdi + rbx], 0
    mov [rdx + NODE_INPUT_LEN], ebx
    mov [r12 + BS_FOCUSED_NODE], r14d

    ; <input type=file>: the typed text is the path of the file to upload
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    mov rdx, r13
    mov rcx, rbx
    call form_note_typed

    ; Sync "value" attribute so JS/a11y see typed text
    lea rdi, [r12 + BS_DOC]
    mov esi, r14d
    lea rdx, [rel a_value]
    mov ecx, 5
    mov r8, r13
    mov r9, rbx
    call dom_set_attr

    ; Dispatch oninput / onchange handlers & DOM events
    mov rdi, r12
    mov esi, r14d
    mov rdx, [rsp + DL_WORK]
    add rdx, MCP_RES_OFF
    call mcp_fire_input_events

    ; Check optional "submit": true
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_submit]
    mov ecx, 6
    call mcp_find_key
    test rax, rax
    js .type_finish
    mov rcx, [rsp + DL_ARGS_PTR]
    cmp byte [rcx + rax], 't'
    jne .type_finish
    lea rdi, [r12 + BS_DOC]
    mov esi, UIKEY_ENTER
    mov edx, 1
    call js_dispatch_key
    mov rdi, r12
    mov esi, r14d
    call browser_submit_form

.type_finish:
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    je .type_relayout
    lea rdi, [r12 + BS_DOC]
    call css_apply_document
    mov dword [r12 + BS_DOC + DOC_DIRTY], 0
.type_relayout:
    mov rdi, r12
    call layout_build

    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_typed_ok]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel hdr_url]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [r12 + BS_URL_BUF]
    mov r8d, [r12 + BS_URL_LEN]
    call mcp_json_escape
    mov r15, rax
    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

; ============================================================================
; Tool 8: assemblium_scroll (delta_y or direction: down|up|top|bottom)
; ============================================================================
.tool_scroll:
    ; Compute max_scroll = max(0, LAY_CONTENT_H - FB_HEIGHT)
    mov r13d, [r12 + BS_LAYOUT + LAY_CONTENT_H]
    mov eax, [r12 + BS_FB + FB_HEIGHT]
    sub r13d, eax
    test r13d, r13d
    jns .scr_max_ok
    xor r13d, r13d
.scr_max_ok:
    mov r14d, [r12 + BS_SCROLL_Y]

    ; Check optional delta_y
    mov qword [rsp + DL_TMP0], 0    ; has_delta = 0
    mov qword [rsp + DL_I64], 0
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_delta_y]
    mov ecx, 7
    call mcp_find_key
    test rax, rax
    js .scr_chk_dir
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    lea rdx, [rsp + DL_I64]
    call dec_to_i64
    test rax, rax
    jz .scr_chk_dir
    mov qword [rsp + DL_TMP0], 1

.scr_chk_dir:
    mov rbx, [rsp + DL_WORK]
    add rbx, MCP_URL_OFF
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_direction]
    mov ecx, 9
    mov r8, rbx
    mov r9d, 32
    call mcp_arg_str
    test rax, rax
    jle .scr_apply_delta
    mov [rsp + DL_TMP1], rax    ; dir_len

    mov rdi, rbx
    mov rsi, [rsp + DL_TMP1]
    lea rdx, [rel v_top]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jnz .scr_top

    mov rdi, rbx
    mov rsi, [rsp + DL_TMP1]
    lea rdx, [rel v_bottom]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .scr_bottom

    mov eax, [r12 + BS_FB + FB_HEIGHT]
    sub eax, 80
    cmp eax, 200
    jge .scr_step_ok
    mov eax, 400
.scr_step_ok:
    cmp qword [rsp + DL_TMP0], 0
    je .scr_dir_du
    mov eax, [rsp + DL_I64]
.scr_dir_du:
    push rax
    sub rsp, 8
    mov rdi, rbx
    mov rsi, [rsp + DL_TMP1 + 16]
    lea rdx, [rel v_up]
    mov ecx, 2
    call str_eq_ci
    add rsp, 8
    pop rcx
    test eax, eax
    jnz .scr_sub
    add r14d, ecx
    jmp .scr_clamp
.scr_sub:
    sub r14d, ecx
    jmp .scr_clamp
.scr_top:
    xor r14d, r14d
    jmp .scr_clamp
.scr_bottom:
    mov r14d, r13d
    jmp .scr_clamp

.scr_apply_delta:
    add r14d, [rsp + DL_I64]

.scr_clamp:
    test r14d, r14d
    jns .scr_lo_ok
    xor r14d, r14d
.scr_lo_ok:
    cmp r14d, r13d
    jle .scr_hi_ok
    mov r14d, r13d
.scr_hi_ok:
    mov [r12 + BS_SCROLL_Y], r14d

    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_scr_p1]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov ecx, r14d
    call mcp_buf_u64
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_scr_p2]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov ecx, [r12 + BS_LAYOUT + LAY_CONTENT_H]
    call mcp_buf_u64
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_scr_p3]
    call mcp_buf_cstr
    mov r15, rax
    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

; ============================================================================
; Tool 9: assemblium_wait (selector, text, timeout_ms)
; ============================================================================
.tool_wait:
    ; Parse optional selector -> MCP_URL_OFF (len in DL_TMP0)
    mov qword [rsp + DL_TMP0], 0
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_selector]
    mov ecx, 8
    mov r8, [rsp + DL_WORK]
    add r8, MCP_URL_OFF
    mov r9d, 1024
    call mcp_arg_str
    test rax, rax
    jle .wait_parse_txt
    mov [rsp + DL_TMP0], rax

.wait_parse_txt:
    ; Parse optional text -> MCP_EXPR_OFF (len in DL_TMP1)
    mov qword [rsp + DL_TMP1], 0
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_text]
    mov ecx, 4
    mov r8, [rsp + DL_WORK]
    add r8, MCP_EXPR_OFF
    mov r9d, 1024
    call mcp_arg_str
    test rax, rax
    jle .wait_parse_to
    mov [rsp + DL_TMP1], rax

.wait_parse_to:
    ; Optional timeout_ms (default 2000, max 30000) -> DL_TMP2
    mov qword [rsp + DL_TMP2], 2000
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_timeout_ms]
    mov ecx, 10
    call mcp_find_key
    test rax, rax
    js .wait_start
    mov rdi, [rsp + DL_ARGS_PTR]
    add rdi, rax
    mov rsi, [rsp + DL_ARGS_LEN]
    sub rsi, rax
    lea rdx, [rsp + DL_I64]
    call dec_to_i64
    test rax, rax
    jz .wait_start
    mov rax, [rsp + DL_I64]
    test rax, rax
    js .wait_start
    cmp rax, 30000
    jle .wait_set_to
    mov eax, 30000
.wait_set_to:
    mov [rsp + DL_TMP2], rax

.wait_start:
    call sys_now_us
    mov [rsp + DL_TMP3], rax    ; start_us

.wait_loop:
    ; Check selector condition if provided
    cmp qword [rsp + DL_TMP0], 0
    je .wait_chk_txt
    lea rdi, [r12 + BS_DOC]
    mov rsi, [rsp + DL_WORK]
    add rsi, MCP_URL_OFF
    mov rdx, [rsp + DL_TMP0]
    call dom_query_selector
    test rax, rax
    js .wait_not_met

.wait_chk_txt:
    cmp qword [rsp + DL_TMP1], 0
    je .wait_met
    mov r13, [rsp + DL_WORK]
    add r13, MCP_CAP_OFF
    lea rdi, [r12 + BS_DOC]
    mov esi, [r12 + BS_DOC + DOC_BODY_NODE]
    test esi, esi
    jns .wait_gt
    xor esi, esi
.wait_gt:
    mov rdx, r13
    mov ecx, MCP_CAP_CAP
    call dom_get_text_content
    mov rdi, r13
    mov rsi, rax
    mov rdx, [rsp + DL_WORK]
    add rdx, MCP_EXPR_OFF
    mov rcx, [rsp + DL_TMP1]
    call str_find_substr
    test rax, rax
    js .wait_not_met

.wait_met:
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_wait_ok]
    call mcp_buf_cstr
    mov r15, rax
    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

.wait_not_met:
    call sys_now_us
    mov r13, rax                ; now_us
    sub rax, [rsp + DL_TMP3]
    xor edx, edx
    mov rcx, 1000
    div rcx                     ; elapsed_ms
    cmp rax, [rsp + DL_TMP2]
    jae .wait_timeout

    ; Tick JS timers
    mov rax, r13
    xor edx, edx
    mov rcx, 1000
    div rcx                     ; now_ms
    lea rdi, [r12 + BS_DOC]
    mov rsi, rax
    call js_tick_timers
    cmp dword [r12 + BS_DOC + DOC_DIRTY], 0
    je .wait_sleep
    lea rdi, [r12 + BS_DOC]
    call css_apply_document
    mov rdi, r12
    call layout_build
    mov dword [r12 + BS_DOC + DOC_DIRTY], 0

.wait_sleep:
    ; Sleep 15 ms via sys_nanosleep
    sub rsp, 16
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 15000000
    mov rdi, rsp
    xor esi, esi
    call sys_nanosleep
    add rsp, 16
    jmp .wait_loop

.wait_timeout:
    lea rcx, [rel j_wait_err]
    jmp .append_and_send

; ============================================================================
; Tool 10: assemblium_navigate (url OR action: back|forward)
; ============================================================================
.tool_navigate:
    mov rbx, [rsp + DL_WORK]
    add rbx, MCP_URL_OFF

    ; Check optional "action": "back" | "forward"
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_action]
    mov ecx, 6
    mov r8, rbx
    mov r9d, 32
    call mcp_arg_str
    test rax, rax
    jle .nav_url
    mov r14, rax

    mov rdi, rbx
    mov rsi, r14
    lea rdx, [rel v_back]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .nav_back

    mov rdi, rbx
    mov rsi, r14
    lea rdx, [rel v_forward]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jz .nav_url
    mov r13d, 1                 ; delta = +1
    jmp .nav_hist
.nav_back:
    mov r13d, -1                ; delta = -1
.nav_hist:
    mov rax, [r12 + BS_HIST_BUF]
    test rax, rax
    jz .hist_err
    mov ecx, [r12 + BS_HIST_POS]
    add ecx, r13d
    test ecx, ecx
    js .hist_err
    cmp ecx, [r12 + BS_HIST_COUNT]
    jge .hist_err
    mov [rsp + DL_TMP0], rcx    ; new_pos
    mov edx, [r12 + BS_HIST_COUNT]
    mov [rsp + DL_TMP1], rdx    ; saved_count
    mov [rsp + DL_TMP2], rax    ; saved_hist_buf

    ; Copy target history URL to url_buf
    imul rcx, URL_MAX_LEN
    add rax, rcx
    mov rdi, rax
    push rax
    sub rsp, 8
    call str_len
    add rsp, 8
    pop rsi
    mov r14, rax                ; url_len
    mov rdi, rbx
    mov rdx, r14
    call mem_copy
    mov byte [rbx + r14], 0

    ; Navigate without clobbering history stack (temporarily hide BS_HIST_BUF)
    mov qword [r12 + BS_HIST_BUF], 0
    mov rdi, r12
    mov rsi, rbx
    mov rdx, r14
    call browser_navigate
    mov rcx, [rsp + DL_TMP2]
    mov [r12 + BS_HIST_BUF], rcx
    mov ecx, [rsp + DL_TMP0]
    mov [r12 + BS_HIST_POS], ecx
    mov ecx, [rsp + DL_TMP1]
    mov [r12 + BS_HIST_COUNT], ecx
    test rax, rax
    js .fetch_failed
    jmp .nav_ok

.nav_url:
    mov rdi, [rsp + DL_ARGS_PTR]
    mov rsi, [rsp + DL_ARGS_LEN]
    lea rdx, [rel k_url]
    mov ecx, 3
    mov r8, rbx
    mov r9d, URL_MAX_LEN
    call mcp_arg_str
    test rax, rax
    jle .fetch_failed
    mov rdi, r12
    mov rsi, rbx
    mov rdx, rax
    call browser_navigate
    test rax, rax
    js .fetch_failed

.nav_ok:
    mov rdi, r12
    call layout_build

    ; Return JSON text {"url":"...","title":"...","status":200}
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP
    lea rcx, [rel j_txt_pre]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_nav_p1]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [r12 + BS_URL_BUF]
    mov r8d, [r12 + BS_URL_LEN]
    call mcp_json_escape
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_nav_p2]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov rcx, [r12 + BS_DOC + DOC_TITLE_PTR]
    mov r8d, [r12 + BS_DOC + DOC_TITLE_LEN]
    call mcp_json_escape
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_nav_p3]
    call mcp_buf_cstr
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    mov ecx, [r12 + BS_HTTP_STATUS]
    call mcp_buf_u64
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, rax
    mov edx, MCP_TX_CAP
    lea rcx, [rel s_nav_p4]
    call mcp_buf_cstr
    mov r15, rax
    lea rcx, [rel j_txt_suf]
    jmp .append_and_send

.notfound_err:
    lea rcx, [rel j_notfound_err]
    jmp .append_and_send

.hist_err:
    lea rcx, [rel j_hist_err]
    jmp .append_and_send

.append_and_send:
    mov rdi, [rsp + DL_TX_BUF]
    mov rsi, r15
    mov edx, MCP_TX_CAP - 1     ; leave 1 byte for '\n'
    call mcp_buf_cstr
    mov r15, rax
    mov rdi, [rsp + DL_TX_BUF]
    mov byte [rdi + r15], 10    ; terminating '\n'
    inc r15
    mov edi, STDOUT_FD
    mov rsi, [rsp + DL_TX_BUF]
    mov rdx, r15
    call sys_write_all

.done:
    add rsp, DL_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; 4. Public Entry Point: mcp_serve_loop(rdi=state_ptr) -> rax = 0 on clean EOF
; ============================================================================
mcp_serve_loop:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8                  ; 6 pushes + ret = 56B -> +8 = 64B (16B aligned)

    mov r12, rdi                ; r12 = state_ptr

    cmp byte [rel mcp_json_inflated], 0
    jne .json_ready
    lea rdi, [rel mcp_json_z]
    mov esi, mcp_json_z_len
    lea rdx, [rel mcp_json_bss]
    mov ecx, MCP_JSON_RAW_LEN
    xor r8d, r8d
    call inflate_raw
    mov byte [rel mcp_json_inflated], 1
.json_ready:

    mov edi, MCP_WORK_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .oom
    mov r13, rax                ; r13 = work_ptr (rx_buf at offset 0)
    xor r14, r14                ; r14 = rx_len (unread bytes in rx_buf)

.scan_nl:
    ; Scan rx_buf[0 .. r14-1] for '\n'
    xor rbx, rbx
.nl_loop:
    cmp rbx, r14
    jae .need_read
    cmp byte [r13 + rbx], 10
    je .found_nl
    inc rbx
    jmp .nl_loop

.found_nl:
    ; Extract line [0 .. rbx-1], stripping optional trailing '\r'
    mov r15, rbx                ; line_len
    test r15, r15
    jz .copy_line
    cmp byte [r13 + r15 - 1], 13
    jne .copy_line
    dec r15

.copy_line:
    lea rbp, [r13 + MCP_LINE_OFF]
    test r15, r15
    jz .nul_line
    mov rdi, rbp
    mov rsi, r13
    mov rdx, r15
    call mem_copy
.nul_line:
    mov byte [rbp + r15], 0

    ; Shift remaining unread bytes down to rx_buf[0] (dst < src -> forward rep movsb is overlap-safe)
    lea rcx, [rbx + 1]          ; consumed bytes (including '\n')
    mov rax, r14
    sub rax, rcx                ; rem = rx_len - (rbx + 1)
    mov r14, rax
    test rax, rax
    jz .dispatch
    mov rdi, r13
    lea rsi, [r13 + rcx]
    mov rcx, rax
    cld
    rep movsb

.dispatch:
    test r15, r15
    jz .scan_nl
    mov rdi, r12                ; state_ptr
    mov rsi, r13                ; work_ptr
    mov rdx, rbp                ; line_ptr
    mov rcx, r15                ; line_len
    call mcp_dispatch_line
    jmp .scan_nl

.need_read:
    ; If line filled 64 KB without a newline, discard overflow and continue
    cmp r14, MCP_RX_CAP - 1
    jb .do_read
    xor r14, r14

.do_read:
    mov edi, STDIN_FD
    lea rsi, [r13 + r14]
    mov rdx, MCP_RX_CAP - 1
    sub rdx, r14
    call sys_read
    cmp rax, -EINTR
    je .do_read
    test rax, rax
    js .eof_cleanup
    jz .eof_flush
    add r14, rax
    jmp .scan_nl

.eof_flush:
    ; Process any trailing unterminated line before clean EOF exit
    test r14, r14
    jz .eof_cleanup
    mov r15, r14
    cmp byte [r13 + r15 - 1], 13
    jne .eof_copy
    dec r15
.eof_copy:
    test r15, r15
    jz .eof_cleanup
    lea rbp, [r13 + MCP_LINE_OFF]
    mov rdi, rbp
    mov rsi, r13
    mov rdx, r15
    call mem_copy
    mov byte [rbp + r15], 0
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbp
    mov rcx, r15
    call mcp_dispatch_line

.eof_cleanup:
    mov rdi, r13
    mov rsi, MCP_WORK_SIZE
    call mem_free_pages
    xor eax, eax
    jmp .ret

.oom:
    mov rax, -1
.ret:
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; 5. Stateful Agent Helpers (arg parser, ref/selector lookup, checkbox, events)
; ============================================================================

; mcp_arg_str(rdi=args, rsi=alen, rdx=key, ecx=klen, r8=dst, r9d=cap) -> rax=len or -1
mcp_arg_str:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, r8
    mov r14d, r9d
    call mcp_find_key
    test rax, rax
    js .fail
    lea rdi, [rbx + rax]
    mov rsi, r12
    sub rsi, rax
    mov rdx, r13
    mov ecx, r14d
    call mcp_parse_string
    jmp .ret
.fail:
    mov rax, -1
.ret:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; mcp_resolve_target(rdi=state_ptr, rsi=args_ptr, rdx=args_len, rcx=tmp_buf) -> eax=node_idx or -1
mcp_resolve_target:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24                 ; [0]=ref_i64, [8]=out_node_idx
    mov rbx, rdi                ; state_ptr
    mov r12, rsi                ; args_ptr
    mov r13, rdx                ; args_len
    mov r14, rcx                ; tmp_buf

    ; 1. Try "ref" (string "e3"/"3" OR integer 3)
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel k_ref]
    mov ecx, 3
    call mcp_find_key
    test rax, rax
    js .try_sel
    cmp byte [r12 + rax], '"'
    jne .ref_num
    lea rdi, [r12 + rax]
    mov rsi, r13
    sub rsi, rax
    mov rdx, r14
    mov ecx, 64
    call mcp_parse_string
    test rax, rax
    jle .try_sel
    mov rdi, r14
    mov rsi, rax
    movzx ecx, byte [rdi]
    cmp cl, 'e'
    je .skip_e
    cmp cl, 'E'
    jne .parse_ref_str
.skip_e:
    inc rdi
    dec rsi
.parse_ref_str:
    lea rdx, [rsp]
    call dec_to_i64
    test rax, rax
    jz .try_sel
    jmp .do_lookup
.ref_num:
    lea rdi, [r12 + rax]
    mov rsi, r13
    sub rsi, rax
    lea rdx, [rsp]
    call dec_to_i64
    test rax, rax
    jz .try_sel
.do_lookup:
    mov edi, [rsp]
    lea rsi, [rsp + 8]
    xor edx, edx
    call a11y_lookup_ref
    test eax, eax
    jnz .ret_node
    ; Rebuild a11y table once in case snapshot wasn't called yet
    lea rdi, [rbx + BS_DOC]
    lea rsi, [rbx + BS_LAYOUT]
    call a11y_build
    mov edi, [rsp]
    lea rsi, [rsp + 8]
    xor edx, edx
    call a11y_lookup_ref
    test eax, eax
    jz .try_sel
.ret_node:
    mov eax, [rsp + 8]
    jmp .done

.try_sel:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel k_selector]
    mov ecx, 8
    call mcp_find_key
    test rax, rax
    js .not_found
    lea rdi, [r12 + rax]
    mov rsi, r13
    sub rsi, rax
    mov rdx, r14
    mov ecx, 1024
    call mcp_parse_string
    test rax, rax
    jle .not_found
    lea rdi, [rbx + BS_DOC]
    mov rsi, r14
    mov rdx, rax
    call dom_query_selector
    jmp .done

.not_found:
    mov eax, -1
.done:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; mcp_toggle_checked(rdi=doc_ptr, esi=node_idx)
; Unlinks "checked" attribute if present, else adds checked="true".
mcp_toggle_checked:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi                ; doc
    mov r12d, esi               ; node_idx
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    lea r13, [rax + rcx + NODE_FIRST_ATTR] ; prev_ptr = &node->first_attr
.lp:
    mov r14d, [r13]
    test r14d, r14d
    js .add_checked
    mov rax, [rbx + DOC_ATTRS_PTR]
    movsxd rcx, r14d
    shl rcx, 5
    add rax, rcx
    push rax
    mov rdi, [rax + ATTR_NAME_PTR]
    mov esi, [rax + ATTR_NAME_LEN]
    lea rdx, [rel a_checked]
    mov ecx, 7
    call str_eq_ci
    pop rcx
    test eax, eax
    jnz .unlink
    lea r13, [rcx + ATTR_NEXT]
    jmp .lp
.unlink:
    mov eax, [rcx + ATTR_NEXT]
    mov [r13], eax
    jmp .done
.add_checked:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel a_checked]
    mov ecx, 7
    lea r8, [rel a_checked]
    mov r9d, 7
    call dom_set_attr
.done:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; mcp_fire_input_events(rdi=state_ptr, esi=node_idx, rdx=scratch_buf)
; Evaluates oninput/onchange attributes and dispatches input/change DOM events.
mcp_fire_input_events:
    push rbx
    push r12
    push r13
    sub rsp, 32                 ; [0]=vp, [8]=vl
    mov rbx, rdi                ; state
    mov r12d, esi               ; node_idx
    mov r13, rdx                ; scratch_buf

    ; 1. Inline oninput attribute
    lea rdi, [rbx + BS_DOC]
    mov esi, r12d
    lea rdx, [rel a_oninput]
    mov ecx, 7
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .chk_onchange
    cmp qword [rsp + 8], 0
    je .chk_onchange
    lea rdi, [rbx + BS_DOC]
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call js_eval

.chk_onchange:
    lea rdi, [rbx + BS_DOC]
    mov esi, r12d
    lea rdx, [rel a_onchange]
    mov ecx, 8
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .chk_id_ev
    cmp qword [rsp + 8], 0
    je .chk_id_ev
    lea rdi, [rbx + BS_DOC]
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call js_eval

.chk_id_ev:
    ; 2. If element has an id, dispatch standard input + change Events via JS
    lea rdi, [rbx + BS_DOC]
    mov esi, r12d
    lea rdx, [rel a_id]
    mov ecx, 2
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .done
    cmp qword [rsp + 8], 0
    je .done
    mov rdi, r13
    xor esi, esi
    mov edx, 512
    lea rcx, [rel js_ev_pre]
    call mcp_buf_cstr
    mov rdi, r13
    mov rsi, rax
    mov edx, 512
    mov rcx, [rsp]
    mov r8, [rsp + 8]
    call mcp_json_escape
    mov rdi, r13
    mov rsi, rax
    mov edx, 512
    lea rcx, [rel js_ev_suf]
    call mcp_buf_cstr
    lea rdi, [rbx + BS_DOC]
    mov rsi, r13
    mov rdx, rax
    xor ecx, ecx
    xor r8d, r8d
    xor r9d, r9d
    call js_eval

.done:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
