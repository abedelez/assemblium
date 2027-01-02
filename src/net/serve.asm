; src/net/serve.asm - Pure x86-64 Assembly Warm HTTP/1.1 JSON API Server (assemblium serve)
; Binds strictly to 127.0.0.1:<port> with SO_REUSEADDR & TCP_NODELAY.
; Zero C, zero libc, zero external libraries. System V AMD64 ABI.
;
; Export:
;   serve_run_loop(rdi=bs_ptr, esi=port, edx=workers) -> eax = 0 ok, -1 err
;
; Endpoints:
;   GET  /health
;   POST /v1/fetch
;   POST /v1/markdown
;   POST /v1/screenshot
;   POST /v1/a11y
;   POST /v1/extract

%include "syscall.inc"
%include "abi.inc"

%define MSG_NOSIGNAL        0x4000

; 2 MB demand-paged workspace layout (allocated once per serve_run_loop)
%define SRV_WORK_SIZE       2097152
%define SRV_RX_OFF          0           ; 128 KB HTTP request buffer
%define SRV_RX_CAP          131072
%define SRV_URL_OFF         131072      ; 4 KB decoded URL
%define SRV_PRX_OFF         135168      ; 4 KB decoded proxy URL
%define SRV_SEL_OFF         139264      ; 4 KB decoded CSS selector / wait_for
%define SRV_HDR_OFF         143360      ; 4 KB temp header buffer
%define SRV_CAP_OFF         147456      ; 512 KB capture buffer (markdown / select / a11y)
%define SRV_CAP_CAP         524288
%define SRV_TX_OFF          671744      ; 1376 KB HTTP response + JSON buffer
%define SRV_TX_CAP          1409024

extern sys_socket, sys_setsockopt, sys_bind, sys_listen, sys_accept
extern sys_close, sys_poll, sys_read, sys_sendto, sys_write_all, sys_now_us
extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern str_len, str_casecmp, str_find_substr, str_find_substr_ci
extern u64_to_dec, dec_to_i64
extern browser_navigate
extern cli_render_markdown_ex, cli_render_select
extern a11y_build, a11y_format_text, a11y_paint_som
extern fb_resize, layout_build, layout_paint
extern png_encode, base64_encode
extern http_set_proxy, http_add_header, http_clear_custom_headers

section .rodata

srv_hex_lc:         db "0123456789abcdef"
srv_crlf2:          db 13, 10, 13, 10
srv_hdr_clen:       db "content-length:"
srv_hdr_clen_l      equ $ - srv_hdr_clen

; Startup stderr notice
srv_msg_listen:     db "Assemblium serve listening on http://127.0.0.1:", 0
srv_msg_nl:         db 10

; Routes
rt_get_health:      db "GET /health"
rt_get_health_l     equ $ - rt_get_health
rt_post_fetch:      db "POST /v1/fetch"
rt_post_fetch_l     equ $ - rt_post_fetch
rt_post_md:         db "POST /v1/markdown"
rt_post_md_l        equ $ - rt_post_md
rt_post_shot:       db "POST /v1/screenshot"
rt_post_shot_l      equ $ - rt_post_shot
rt_post_a11y:       db "POST /v1/a11y"
rt_post_a11y_l      equ $ - rt_post_a11y
rt_post_extract:    db "POST /v1/extract"
rt_post_extract_l   equ $ - rt_post_extract

; JSON request keys
k_url:              db "url"
k_proxy:            db "proxy"
k_headers:          db "headers"
k_block_assets:     db "block_assets"
k_wait_for:         db "wait_for"
k_main_only:        db "main_only"
k_som:              db "som"
k_select:           db "select"
k_width:            db "width"
k_height:           db "height"

; HTTP status & headers
http_200_hdr:       db "HTTP/1.1 200 OK", 13, 10
                    db "Content-Type: application/json", 13, 10
                    db "Connection: close", 13, 10
                    db "Content-Length: ", 0
http_400_resp:      db "HTTP/1.1 400 Bad Request", 13, 10
                    db "Content-Type: application/json", 13, 10
                    db "Connection: close", 13, 10
                    db "Content-Length: 27", 13, 10, 13, 10
                    db '{"error":"missing url key"}'
http_400_len        equ $ - http_400_resp
http_404_resp:      db "HTTP/1.1 404 Not Found", 13, 10
                    db "Content-Type: application/json", 13, 10
                    db "Connection: close", 13, 10
                    db "Content-Length: 21", 13, 10, 13, 10
                    db '{"error":"not found"}'
http_404_len        equ $ - http_404_resp
http_502_resp:      db "HTTP/1.1 502 Bad Gateway", 13, 10
                    db "Content-Type: application/json", 13, 10
                    db "Connection: close", 13, 10
                    db "Content-Length: 29", 13, 10, 13, 10
                    db '{"error":"navigation failed"}'
http_502_len        equ $ - http_502_resp

http_health_resp:   db "HTTP/1.1 200 OK", 13, 10
                    db "Content-Type: application/json", 13, 10
                    db "Connection: close", 13, 10
                    db "Content-Length: 56", 13, 10, 13, 10
                    db '{"status":"ok","version":"0.11.0","engine":"assemblium"}'
http_health_len     equ $ - http_health_resp

; JSON response fragments
j_url_open:         db '{"url":"', 0
j_final_url:        db '","final_url":"', 0
j_status:           db '","status":', 0
j_title_after_num:  db ',"title":"', 0
j_title_after_str:  db '","title":"', 0
j_html_len:         db '","html_len":', 0
j_timing_ms:        db ',"timing_ms":', 0
j_markdown:         db '","markdown":"', 0
j_width:            db '","width":', 0
j_height:           db ',"height":', 0
j_png_b64:          db ',"png_base64":"', 0
j_a11y:             db '","a11y":"', 0
j_refs:             db '","refs":', 0
j_select:           db '","select":"', 0
j_main_only:        db '","main_only":', 0
j_text:             db ',"text":"', 0
j_q_timing:         db '","timing_ms":', 0
j_true:             db "true", 0
j_false:            db "false", 0
j_close_brace:      db "}", 0
s_crlf2_nul:        db 13, 10, 13, 10, 0

section .text

global serve_run_loop

; ============================================================================
; 1. Socket, Buffer & JSON Helpers
; ============================================================================

; srv_send_all(edi=fd, rsi=buf, rdx=len) -> rax = 0 ok, -1 err
srv_send_all:
    push rbx
    push r12
    push r13
    mov ebx, edi
    mov r12, rsi
    mov r13, rdx
.lp:
    test r13, r13
    jz .ok
    mov edi, ebx
    mov rsi, r12
    mov rdx, r13
    mov ecx, MSG_NOSIGNAL
    xor r8d, r8d
    xor r9d, r9d
    call sys_sendto
    cmp rax, -EINTR
    je .lp
    cmp rax, -EAGAIN
    je .lp
    test rax, rax
    jle .err
    add r12, rax
    sub r13, rax
    jmp .lp
.ok:
    xor eax, eax
    jmp .ret
.err:
    mov rax, -1
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; srv_buf_append(rdi=dst, rsi=pos, rdx=cap, rcx=src, r8=len) -> rax = new_pos
srv_buf_append:
    cmp rsi, rdx
    jae .done
    mov rax, rdx
    sub rax, rsi
    cmp r8, rax
    jbe .cp
    mov r8, rax
.cp:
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

; srv_buf_cstr(rdi=dst, rsi=pos, rdx=cap, rcx=cstr) -> rax = new_pos
srv_buf_cstr:
    push rdi
    push rsi
    push rdx
    push rcx
    sub rsp, 8
    mov rdi, rcx
    call str_len
    add rsp, 8
    pop rcx
    pop rdx
    pop rsi
    pop rdi
    mov r8, rax
    jmp srv_buf_append

; srv_buf_u64(rdi=dst, rsi=pos, rdx=cap, rcx=val) -> rax = new_pos
srv_buf_u64:
    push rdi
    push rsi
    push rdx
    sub rsp, 40                 ; [0..31]=dec_buf + align
    mov rdi, rcx
    mov rsi, rsp
    call u64_to_dec
    mov r8, rax
    mov rcx, rsp
    mov rdx, [rsp + 40]
    mov rsi, [rsp + 48]
    mov rdi, [rsp + 56]
    call srv_buf_append
    add rsp, 40
    add rsp, 24                 ; discard saved rdx, rsi, rdi
    ret

; srv_json_escape(rdi=dst, rsi=pos, rdx=cap, rcx=src, r8=slen) -> rax = new_pos
srv_json_escape:
    push rbx
    push r12
    push r13
    mov rax, rsi                ; pos
    xor r9, r9                  ; i = 0
    lea r12, [rel srv_hex_lc]
.lp:
    cmp r9, r8
    jae .done
    movzx r10d, byte [rcx + r9]
    cmp r10b, '"'
    je .esc_ch
    cmp r10b, '\'
    je .esc_ch
    cmp r10b, 10
    je .esc_n
    cmp r10b, 13
    je .esc_r
    cmp r10b, 9
    je .esc_t
    cmp r10b, 0x20
    jb .esc_u
    lea r11, [rax + 1]
    cmp r11, rdx
    jae .done
    mov [rdi + rax], r10b
    inc rax
    jmp .next
.esc_ch:
    mov r13b, r10b
    jmp .emit_2
.esc_n:
    mov r13b, 'n'
    jmp .emit_2
.esc_r:
    mov r13b, 'r'
    jmp .emit_2
.esc_t:
    mov r13b, 't'
.emit_2:
    lea r11, [rax + 2]
    cmp r11, rdx
    jae .done
    mov byte [rdi + rax], '\'
    mov [rdi + rax + 1], r13b
    add rax, 2
    jmp .next
.esc_u:
    lea r11, [rax + 6]
    cmp r11, rdx
    jae .done
    mov dword [rdi + rax], "\u00"
    mov ebx, r10d
    shr ebx, 4
    mov bl, [r12 + rbx]
    mov [rdi + rax + 4], bl
    and r10d, 0x0F
    mov bl, [r12 + r10]
    mov [rdi + rax + 5], bl
    add rax, 6
.next:
    inc r9
    jmp .lp
.done:
    pop r13
    pop r12
    pop rbx
    ret

; srv_find_key(rdi=json, rsi=jlen, rdx=key, ecx=klen) -> rax = offset of value start, or -1
; Properly skips string values and finds top-level or nested "key": <val>
srv_find_key:
    push rbx
    push r12
    push r13
    xor r8, r8                  ; i = 0
.scan:
    cmp r8, rsi
    jae .not_found
    cmp byte [rdi + r8], '"'
    jne .inc_scan
    ; String starts at r8 + 1
    lea r9, [r8 + 1]
    mov r10, r9
.str_end:
    cmp r10, rsi
    jae .not_found
    movzx eax, byte [rdi + r10]
    cmp al, '\'
    je .esc_skip
    cmp al, '"'
    je .got_str
    inc r10
    jmp .str_end
.esc_skip:
    add r10, 2
    jmp .str_end
.got_str:
    ; Key candidate is [r9 .. r10), next pos after '"' is r10 + 1
    mov r11, r10
    sub r11, r9                 ; cand_len
    lea r8, [r10 + 1]
    ; Skip whitespace after closing '"'
.ws1:
    cmp r8, rsi
    jae .not_found
    movzx eax, byte [rdi + r8]
    cmp al, ' '
    je .ws1_n
    cmp al, 9
    je .ws1_n
    cmp al, 10
    je .ws1_n
    cmp al, 13
    je .ws1_n
    jmp .chk_colon
.ws1_n:
    inc r8
    jmp .ws1
.chk_colon:
    cmp byte [rdi + r8], ':'
    jne .scan                   ; this string was a value, not a key!
    ; It IS a key! Compare length & bytes
    mov eax, ecx
    cmp r11, rax
    jne .inc_scan
    lea r13, [rdi + r9]
    xor r12d, r12d
.k_cmp:
    cmp r12d, ecx
    jae .k_matched
    mov bl, [r13 + r12]
    cmp bl, [rdx + r12]
    jne .inc_scan
    inc r12d
    jmp .k_cmp
.k_matched:
    inc r8                      ; skip ':'
.ws2:
    cmp r8, rsi
    jae .not_found
    movzx eax, byte [rdi + r8]
    cmp al, ' '
    je .ws2_n
    cmp al, 9
    je .ws2_n
    cmp al, 10
    je .ws2_n
    cmp al, 13
    je .ws2_n
    mov rax, r8
    jmp .ret
.ws2_n:
    inc r8
    jmp .ws2
.inc_scan:
    inc r8
    jmp .scan
.not_found:
    mov rax, -1
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; srv_parse_string(rdi=src, rsi=slen, rdx=dst, ecx=dcap) -> rax = decoded_len or -1
; Decodes JSON string literal starting at '"' into dst (NUL-terminated).
srv_parse_string:
    test rsi, rsi
    jz .err
    cmp byte [rdi], '"'
    jne .err
    test ecx, ecx
    jz .err
    dec ecx                     ; reserve NUL
    mov r8d, 1                  ; src pos (after opening '"')
    xor r9d, r9d                ; dst pos
.lp:
    cmp r8, rsi
    jae .err
    movzx eax, byte [rdi + r8]
    cmp al, '"'
    je .done
    cmp al, '\'
    jne .emit
    inc r8
    cmp r8, rsi
    jae .err
    movzx eax, byte [rdi + r8]
    cmp al, 'n'
    je .c_n
    cmp al, 'r'
    je .c_r
    cmp al, 't'
    je .c_t
    cmp al, 'u'
    je .c_u
    jmp .emit
.c_n:
    mov eax, 10
    jmp .emit
.c_r:
    mov eax, 13
    jmp .emit
.c_t:
    mov eax, 9
    jmp .emit
.c_u:
    ; Parse 4 hex digits \uXXXX -> low byte if < 128, else '?'
    lea r10, [r8 + 4]
    cmp r10, rsi
    jae .err
    xor eax, eax
    mov r11d, 4
.uh_lp:
    inc r8
    movzx r10d, byte [rdi + r8]
    shl eax, 4
    cmp r10b, '0'
    jb .uh_n
    cmp r10b, '9'
    jbe .uh_d
    or r10b, 0x20
    cmp r10b, 'a'
    jb .uh_n
    cmp r10b, 'f'
    ja .uh_n
    sub r10d, 'a' - 10
    or eax, r10d
    jmp .uh_n
.uh_d:
    sub r10d, '0'
    or eax, r10d
.uh_n:
    dec r11d
    jnz .uh_lp
    cmp eax, 128
    jb .emit
    mov eax, '?'
.emit:
    cmp r9d, ecx
    jae .skip_st
    mov [rdx + r9], al
    inc r9d
.skip_st:
    inc r8
    jmp .lp
.done:
    mov byte [rdx + r9], 0
    mov eax, r9d
    ret
.err:
    mov rax, -1
    ret

; srv_parse_bool(rdi=src, rsi=slen) -> eax = 1 if "true", 0 otherwise
srv_parse_bool:
    xor eax, eax
    cmp rsi, 4
    jb .ret
    cmp dword [rdi], "true"
    jne .ret
    mov eax, 1
.ret:
    ret

; srv_apply_headers_array(rdi=src, rsi=slen, rdx=tmp_buf) -> eax = count added
; Parses JSON string array ["H1: V1", ...] and calls http_add_header for each.
srv_apply_headers_array:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx                ; tmp_buf (4 KB)
    xor r15d, r15d              ; added count

    test r13, r13
    jz .done
    cmp byte [r12], '['
    jne .done
    mov ebx, 1                  ; pos after '['
.lp:
    cmp rbx, r13
    jae .done
    movzx eax, byte [r12 + rbx]
    cmp al, ']'
    je .done
    cmp al, '"'
    je .parse_item
    inc rbx
    jmp .lp
.parse_item:
    lea rdi, [r12 + rbx]
    mov rsi, r13
    sub rsi, rbx
    mov rdx, r14
    mov ecx, 255
    call srv_parse_string
    test rax, rax
    js .done
    test rax, rax
    jz .skip_str
    mov rdi, r14
    call http_add_header
    test eax, eax
    jnz .skip_str
    inc r15d
.skip_str:
    ; Advance rbx past closing '"' of string
    inc rbx
.adv:
    cmp rbx, r13
    jae .done
    movzx eax, byte [r12 + rbx]
    cmp al, '\'
    je .adv_esc
    cmp al, '"'
    je .adv_end
    inc rbx
    jmp .adv
.adv_esc:
    add rbx, 2
    jmp .adv
.adv_end:
    inc rbx
    jmp .lp
.done:
    mov eax, r15d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; srv_send_json_200(edi=client_fd, rsi=work_ptr, rdx=json_ptr, rcx=json_len)
; Wraps json_ptr[0..json_len) with HTTP/1.1 200 OK headers and sends to client_fd.
srv_send_json_200:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 152                ; [0..127]=hdr_buf + align
    mov ebx, edi                ; fd
    mov r12, rdx                ; json_ptr
    mov r13, rcx                ; json_len

    mov rdi, rsp
    xor esi, esi
    mov edx, 128
    lea rcx, [rel http_200_hdr]
    call srv_buf_cstr
    mov rdi, rsp
    mov rsi, rax
    mov edx, 128
    mov rcx, r13
    call srv_buf_u64
    mov rdi, rsp
    mov rsi, rax
    mov edx, 128
    lea rcx, [rel s_crlf2_nul]
    call srv_buf_cstr
    mov r14, rax                ; hdr_len

    mov edi, ebx
    mov rsi, rsp
    mov rdx, r14
    call srv_send_all
    test rax, rax
    js .done
    mov edi, ebx
    mov rsi, r12
    mov rdx, r13
    call srv_send_all
.done:
    add rsp, 152
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; 2. Shared Request Preparation & Navigation Helper
; ============================================================================
; srv_prep_and_navigate(rdi=bs_ptr, rsi=work_ptr, rdx=body_ptr, rcx=body_len,
;                       r8=out_url_len_ptr, r9=out_timing_ms_ptr) -> rax:
;   0  = navigated ok (url in work+SRV_URL_OFF, *out_url_len_ptr set, *out_timing_ms_ptr set)
;   -1 = missing/invalid url (caller should return 400)
;   -2 = browser_navigate failed (caller should return 502)
%define PN_BS           0
%define PN_WORK         8
%define PN_BODY         16
%define PN_BLEN         24
%define PN_ULEN_PTR     32
%define PN_TMS_PTR      40
%define PN_T0           48
%define PN_SAVED_BLK    56
%define PN_SAVED_WAIT   64
%define PN_DID_PROXY    72
%define PN_DID_HDRS     76
%define PN_URL_LEN      80
%define PN_FRAME        88      ; 5 pushes + ret + 88 = 136 -> wait: 5*8+8=48 -> +88 = 136! Use 96 (48+96=144)!

srv_prep_and_navigate:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96

    mov [rsp + PN_BS], rdi
    mov [rsp + PN_WORK], rsi
    mov [rsp + PN_BODY], rdx
    mov [rsp + PN_BLEN], rcx
    mov [rsp + PN_ULEN_PTR], r8
    mov [rsp + PN_TMS_PTR], r9
    mov dword [rsp + PN_DID_PROXY], 0
    mov dword [rsp + PN_DID_HDRS], 0

    ; Save BS_BLOCK_FLAGS and BS_WAIT_SEL_PTR
    mov eax, [rdi + BS_BLOCK_FLAGS]
    mov [rsp + PN_SAVED_BLK], eax
    mov rax, [rdi + BS_WAIT_SEL_PTR]
    mov [rsp + PN_SAVED_WAIT], rax

    ; 1. Required "url"
    mov rdi, rdx
    mov rsi, rcx
    lea rdx, [rel k_url]
    mov ecx, 3
    call srv_find_key
    test rax, rax
    js .err_400
    mov rdi, [rsp + PN_BODY]
    add rdi, rax
    mov rsi, [rsp + PN_BLEN]
    sub rsi, rax
    mov rdx, [rsp + PN_WORK]
    add rdx, SRV_URL_OFF
    mov ecx, URL_MAX_LEN
    call srv_parse_string
    test rax, rax
    jle .err_400
    mov [rsp + PN_URL_LEN], rax
    mov rcx, [rsp + PN_ULEN_PTR]
    mov [rcx], rax

    ; 2. Optional "proxy"
    mov rdi, [rsp + PN_BODY]
    mov rsi, [rsp + PN_BLEN]
    lea rdx, [rel k_proxy]
    mov ecx, 5
    call srv_find_key
    test rax, rax
    js .chk_headers
    mov rdi, [rsp + PN_BODY]
    add rdi, rax
    mov rsi, [rsp + PN_BLEN]
    sub rsi, rax
    mov rdx, [rsp + PN_WORK]
    add rdx, SRV_PRX_OFF
    mov ecx, 1024
    call srv_parse_string
    test rax, rax
    jle .chk_headers
    mov rdi, [rsp + PN_WORK]
    add rdi, SRV_PRX_OFF
    call http_set_proxy
    test eax, eax
    jnz .chk_headers
    mov dword [rsp + PN_DID_PROXY], 1

.chk_headers:
    ; 3. Optional "headers": ["Name: Value", ...]
    mov rdi, [rsp + PN_BODY]
    mov rsi, [rsp + PN_BLEN]
    lea rdx, [rel k_headers]
    mov ecx, 7
    call srv_find_key
    test rax, rax
    js .chk_block
    sub rsp, 8
    push rax
    call http_clear_custom_headers
    pop rax
    add rsp, 8
    mov rdi, [rsp + PN_BODY]
    add rdi, rax
    mov rsi, [rsp + PN_BLEN]
    sub rsi, rax
    mov rdx, [rsp + PN_WORK]
    add rdx, SRV_HDR_OFF
    call srv_apply_headers_array
    mov dword [rsp + PN_DID_HDRS], 1

.chk_block:
    ; 4. Optional "block_assets": bool
    mov rdi, [rsp + PN_BODY]
    mov rsi, [rsp + PN_BLEN]
    lea rdx, [rel k_block_assets]
    mov ecx, 12
    call srv_find_key
    test rax, rax
    js .chk_wait_for
    mov rdi, [rsp + PN_BODY]
    add rdi, rax
    mov rsi, [rsp + PN_BLEN]
    sub rsi, rax
    call srv_parse_bool
    mov rcx, [rsp + PN_BS]
    mov dword [rcx + BS_BLOCK_FLAGS], 0
    test eax, eax
    jz .chk_wait_for
    mov dword [rcx + BS_BLOCK_FLAGS], BS_BLOCK_ALL

.chk_wait_for:
    ; 5. Optional "wait_for": "<css>"
    mov rdi, [rsp + PN_BODY]
    mov rsi, [rsp + PN_BLEN]
    lea rdx, [rel k_wait_for]
    mov ecx, 8
    call srv_find_key
    test rax, rax
    js .do_nav
    mov rdi, [rsp + PN_BODY]
    add rdi, rax
    mov rsi, [rsp + PN_BLEN]
    sub rsi, rax
    mov rdx, [rsp + PN_WORK]
    add rdx, SRV_SEL_OFF
    mov ecx, 1024
    call srv_parse_string
    test rax, rax
    jle .do_nav
    mov rcx, [rsp + PN_BS]
    mov rdx, [rsp + PN_WORK]
    add rdx, SRV_SEL_OFF
    mov [rcx + BS_WAIT_SEL_PTR], rdx

.do_nav:
    call sys_now_us
    mov [rsp + PN_T0], rax

    mov rdi, [rsp + PN_BS]
    mov rsi, [rsp + PN_WORK]
    add rsi, SRV_URL_OFF
    mov rdx, [rsp + PN_URL_LEN]
    call browser_navigate
    mov r12, rax                ; nav_rc

    call sys_now_us
    sub rax, [rsp + PN_T0]
    xor edx, edx
    mov rcx, 1000
    div rcx
    mov rcx, [rsp + PN_TMS_PTR]
    mov [rcx], rax

    ; Restore per-request overrides cleanly
    mov rcx, [rsp + PN_BS]
    mov eax, [rsp + PN_SAVED_BLK]
    mov [rcx + BS_BLOCK_FLAGS], eax
    mov rax, [rsp + PN_SAVED_WAIT]
    mov [rcx + BS_WAIT_SEL_PTR], rax

    cmp dword [rsp + PN_DID_PROXY], 0
    je .rst_hdrs
    xor edi, edi
    call http_set_proxy
.rst_hdrs:
    cmp dword [rsp + PN_DID_HDRS], 0
    je .chk_rc
    call http_clear_custom_headers

.chk_rc:
    test r12, r12
    js .err_502
    xor eax, eax
    jmp .ret
.err_400:
    mov rax, -1
    jmp .ret
.err_502:
    mov rax, -2
.ret:
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; 3. HTTP Request Handler
; ============================================================================
; srv_handle_client(rdi=bs_ptr, rsi=work_ptr, edx=client_fd)
%define HC_BS           0
%define HC_WORK         8
%define HC_FD           16
%define HC_RX_LEN       24
%define HC_BODY_PTR     32
%define HC_BODY_LEN     40
%define HC_URL_LEN      48
%define HC_TIMING_MS    56
%define HC_FLAG0        64      ; main_only / som
%define HC_SEL_LEN      72
%define HC_TMP0         80
%define HC_TMP1         88
%define HC_TMP2         96
%define HC_TMP3         104
%define HC_TMP4         112
%define HC_POLLFD       120
%define HC_FRAME        136     ; 5 pushes + ret = 48 -> +136 = 184 -> use 144 (48+144=192)!

srv_handle_client:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 144

    mov [rsp + HC_BS], rdi
    mov [rsp + HC_WORK], rsi
    mov [rsp + HC_FD], edx
    mov qword [rsp + HC_RX_LEN], 0

    mov r12, rsi                ; rx_buf = work + 0
    xor r13, r13                ; rx_len = 0
    mov r14, -1                 ; body_off (-1 until headers parsed)
    xor r15, r15                ; expected content_length

.rx_loop:
    ; Poll up to 5000 ms for client data
    mov eax, [rsp + HC_FD]
    mov [rsp + HC_POLLFD], eax
    mov word [rsp + HC_POLLFD + 4], POLLIN
    mov word [rsp + HC_POLLFD + 6], 0
    lea rdi, [rsp + HC_POLLFD]
    mov esi, 1
    mov edx, 5000
    call sys_poll
    cmp rax, -EINTR
    je .rx_loop
    test rax, rax
    jle .done

    mov edx, SRV_RX_CAP - 1
    sub rdx, r13
    jle .rx_ready
    mov edi, [rsp + HC_FD]
    lea rsi, [r12 + r13]
    call sys_read
    cmp rax, -EINTR
    je .rx_loop
    test rax, rax
    jle .rx_ready
    add r13, rax
    mov byte [r12 + r13], 0

    cmp r14, 0
    jge .chk_clen_done

    ; Search for "\r\n\r\n"
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel srv_crlf2]
    mov ecx, 4
    call str_find_substr
    test rax, rax
    js .rx_loop
    lea r14, [rax + 4]          ; body_off

    ; Parse Content-Length if present in headers [0..rax)
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel srv_hdr_clen]
    mov ecx, srv_hdr_clen_l
    call str_find_substr_ci
    test rax, rax
    js .rx_ready                ; no Content-Length -> done reading!
    lea rdi, [r12 + rax + srv_hdr_clen_l]
    mov rsi, r14
    sub rsi, rax
    sub rsi, srv_hdr_clen_l
.cl_ws:
    test rsi, rsi
    jz .rx_ready
    cmp byte [rdi], ' '
    je .cl_wsi
    cmp byte [rdi], 9
    je .cl_wsi
    jmp .cl_num
.cl_wsi:
    inc rdi
    dec rsi
    jmp .cl_ws
.cl_num:
    lea rdx, [rsp + HC_TMP0]
    call dec_to_i64
    test rax, rax
    jz .rx_ready
    mov r15, [rsp + HC_TMP0]
    test r15, r15
    js .rx_ready

.chk_clen_done:
    lea rax, [r14 + r15]
    cmp r13, rax
    jb .rx_loop

.rx_ready:
    test r13, r13
    jz .done
    cmp r14, 0
    jl .done
    mov [rsp + HC_RX_LEN], r13
    lea rax, [r12 + r14]
    mov [rsp + HC_BODY_PTR], rax
    mov rax, r13
    sub rax, r14
    mov [rsp + HC_BODY_LEN], rax

    ; Route dispatch by request-line prefix
    ; 1. GET /health
    cmp r13, rt_get_health_l
    jb .send_404
    mov rdi, r12
    lea rsi, [rel rt_get_health]
    mov edx, rt_get_health_l
    call str_casecmp
    test rax, rax
    jnz .chk_fetch
    mov al, [r12 + rt_get_health_l]
    cmp al, ' '
    je .ep_health
    cmp al, '?'
    je .ep_health

.chk_fetch:
    ; 2. POST /v1/fetch
    cmp r13, rt_post_fetch_l
    jb .chk_md
    mov rdi, r12
    lea rsi, [rel rt_post_fetch]
    mov edx, rt_post_fetch_l
    call str_casecmp
    test rax, rax
    jnz .chk_md
    cmp byte [r12 + rt_post_fetch_l], ' '
    je .ep_fetch

.chk_md:
    ; 3. POST /v1/markdown
    cmp r13, rt_post_md_l
    jb .chk_shot
    mov rdi, r12
    lea rsi, [rel rt_post_md]
    mov edx, rt_post_md_l
    call str_casecmp
    test rax, rax
    jnz .chk_shot
    cmp byte [r12 + rt_post_md_l], ' '
    je .ep_markdown

.chk_shot:
    ; 4. POST /v1/screenshot
    cmp r13, rt_post_shot_l
    jb .chk_a11y
    mov rdi, r12
    lea rsi, [rel rt_post_shot]
    mov edx, rt_post_shot_l
    call str_casecmp
    test rax, rax
    jnz .chk_a11y
    cmp byte [r12 + rt_post_shot_l], ' '
    je .ep_screenshot

.chk_a11y:
    ; 5. POST /v1/a11y
    cmp r13, rt_post_a11y_l
    jb .chk_extract
    mov rdi, r12
    lea rsi, [rel rt_post_a11y]
    mov edx, rt_post_a11y_l
    call str_casecmp
    test rax, rax
    jnz .chk_extract
    cmp byte [r12 + rt_post_a11y_l], ' '
    je .ep_a11y

.chk_extract:
    ; 6. POST /v1/extract
    cmp r13, rt_post_extract_l
    jb .send_404
    mov rdi, r12
    lea rsi, [rel rt_post_extract]
    mov edx, rt_post_extract_l
    call str_casecmp
    test rax, rax
    jnz .send_404
    cmp byte [r12 + rt_post_extract_l], ' '
    je .ep_extract

.send_404:
    mov edi, [rsp + HC_FD]
    lea rsi, [rel http_404_resp]
    mov edx, http_404_len
    call srv_send_all
    jmp .done

.send_400:
    mov edi, [rsp + HC_FD]
    lea rsi, [rel http_400_resp]
    mov edx, http_400_len
    call srv_send_all
    jmp .done

.send_502:
    mov edi, [rsp + HC_FD]
    lea rsi, [rel http_502_resp]
    mov edx, http_502_len
    call srv_send_all
    jmp .done

; ----------------------------------------------------------------------------
; GET /health
; ----------------------------------------------------------------------------
.ep_health:
    mov edi, [rsp + HC_FD]
    lea rsi, [rel http_health_resp]
    mov edx, http_health_len
    call srv_send_all
    jmp .done

; ----------------------------------------------------------------------------
; POST /v1/fetch
; ----------------------------------------------------------------------------
.ep_fetch:
    mov rdi, [rsp + HC_BS]
    mov rsi, [rsp + HC_WORK]
    mov rdx, [rsp + HC_BODY_PTR]
    mov rcx, [rsp + HC_BODY_LEN]
    lea r8, [rsp + HC_URL_LEN]
    lea r9, [rsp + HC_TIMING_MS]
    call srv_prep_and_navigate
    cmp rax, -1
    je .send_400
    cmp rax, -2
    je .send_502

    mov rbx, [rsp + HC_BS]
    mov r12, [rsp + HC_WORK]
    add r12, SRV_TX_OFF
    mov r14d, SRV_TX_CAP

    ; {"url":"...","final_url":"...","status":N,"title":"...","html_len":N,"timing_ms":N}
    mov rdi, r12
    xor esi, esi
    mov rdx, r14
    lea rcx, [rel j_url_open]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_WORK]
    add rcx, SRV_URL_OFF
    mov r8, [rsp + HC_URL_LEN]
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_final_url]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rbx + BS_URL_BUF]
    mov r8d, [rbx + BS_URL_LEN]
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_status]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov ecx, [rbx + BS_HTTP_STATUS]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_title_after_num]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rbx + BS_DOC + DOC_TITLE_PTR]
    mov r8d, [rbx + BS_DOC + DOC_TITLE_LEN]
    test rcx, rcx
    jnz .f_t_esc
    xor r8d, r8d
.f_t_esc:
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_html_len]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov ecx, [rbx + BS_DOC + DOC_RAW_HTML_LEN]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_timing_ms]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_TIMING_MS]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_close_brace]
    call srv_buf_cstr
    mov rcx, rax

    mov edi, [rsp + HC_FD]
    mov rsi, [rsp + HC_WORK]
    mov rdx, r12
    call srv_send_json_200
    jmp .done

; ----------------------------------------------------------------------------
; POST /v1/markdown (supports "main_only": true/false)
; ----------------------------------------------------------------------------
.ep_markdown:
    mov qword [rsp + HC_FLAG0], 0
    mov rdi, [rsp + HC_BODY_PTR]
    mov rsi, [rsp + HC_BODY_LEN]
    lea rdx, [rel k_main_only]
    mov ecx, 9
    call srv_find_key
    test rax, rax
    js .md_nav
    mov rdi, [rsp + HC_BODY_PTR]
    add rdi, rax
    mov rsi, [rsp + HC_BODY_LEN]
    sub rsi, rax
    call srv_parse_bool
    mov [rsp + HC_FLAG0], rax

.md_nav:
    mov rdi, [rsp + HC_BS]
    mov rsi, [rsp + HC_WORK]
    mov rdx, [rsp + HC_BODY_PTR]
    mov rcx, [rsp + HC_BODY_LEN]
    lea r8, [rsp + HC_URL_LEN]
    lea r9, [rsp + HC_TIMING_MS]
    call srv_prep_and_navigate
    cmp rax, -1
    je .send_400
    cmp rax, -2
    je .send_502

    mov rbx, [rsp + HC_BS]
    mov r13, [rsp + HC_WORK]
    add r13, SRV_CAP_OFF
    lea rdi, [rbx + BS_DOC]
    mov rsi, r13
    mov edx, SRV_CAP_CAP
    mov ecx, [rsp + HC_FLAG0]
    call cli_render_markdown_ex
    mov r15, rax                ; md_len

    mov r12, [rsp + HC_WORK]
    add r12, SRV_TX_OFF
    mov r14d, SRV_TX_CAP

    ; {"url":"...","title":"...","markdown":"...","timing_ms":N}
    mov rdi, r12
    xor esi, esi
    mov rdx, r14
    lea rcx, [rel j_url_open]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_WORK]
    add rcx, SRV_URL_OFF
    mov r8, [rsp + HC_URL_LEN]
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_title_after_str]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rbx + BS_DOC + DOC_TITLE_PTR]
    mov r8d, [rbx + BS_DOC + DOC_TITLE_LEN]
    test rcx, rcx
    jnz .md_t_esc
    xor r8d, r8d
.md_t_esc:
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_markdown]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, r13
    mov r8, r15
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_q_timing]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_TIMING_MS]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_close_brace]
    call srv_buf_cstr
    mov rcx, rax

    mov edi, [rsp + HC_FD]
    mov rsi, [rsp + HC_WORK]
    mov rdx, r12
    call srv_send_json_200
    jmp .done

; ----------------------------------------------------------------------------
; POST /v1/screenshot (supports "som": true/false, optional "width"/"height")
; ----------------------------------------------------------------------------
.ep_screenshot:
    mov qword [rsp + HC_FLAG0], 0
    mov rdi, [rsp + HC_BODY_PTR]
    mov rsi, [rsp + HC_BODY_LEN]
    lea rdx, [rel k_som]
    mov ecx, 3
    call srv_find_key
    test rax, rax
    js .shot_wh
    mov rdi, [rsp + HC_BODY_PTR]
    add rdi, rax
    mov rsi, [rsp + HC_BODY_LEN]
    sub rsi, rax
    call srv_parse_bool
    mov [rsp + HC_FLAG0], rax

.shot_wh:
    mov rbx, [rsp + HC_BS]
    mov eax, [rbx + BS_FB + FB_WIDTH]
    test eax, eax
    jnz .w_init
    mov eax, ASSEMBLIUM_DEFAULT_W
.w_init:
    mov [rsp + HC_TMP0], rax    ; target w
    mov eax, [rbx + BS_FB + FB_HEIGHT]
    test eax, eax
    jnz .h_init
    mov eax, ASSEMBLIUM_DEFAULT_H
.h_init:
    mov [rsp + HC_TMP1], rax    ; target h

    mov rdi, [rsp + HC_BODY_PTR]
    mov rsi, [rsp + HC_BODY_LEN]
    lea rdx, [rel k_width]
    mov ecx, 5
    call srv_find_key
    test rax, rax
    js .shot_chk_h
    mov rdi, [rsp + HC_BODY_PTR]
    add rdi, rax
    mov rsi, [rsp + HC_BODY_LEN]
    sub rsi, rax
    lea rdx, [rsp + HC_TMP2]
    call dec_to_i64
    test rax, rax
    jz .shot_chk_h
    mov rax, [rsp + HC_TMP2]
    cmp rax, 320
    jl .shot_chk_h
    cmp rax, 2560
    jg .shot_chk_h
    mov [rsp + HC_TMP0], rax

.shot_chk_h:
    mov rdi, [rsp + HC_BODY_PTR]
    mov rsi, [rsp + HC_BODY_LEN]
    lea rdx, [rel k_height]
    mov ecx, 6
    call srv_find_key
    test rax, rax
    js .shot_resize
    mov rdi, [rsp + HC_BODY_PTR]
    add rdi, rax
    mov rsi, [rsp + HC_BODY_LEN]
    sub rsi, rax
    lea rdx, [rsp + HC_TMP2]
    call dec_to_i64
    test rax, rax
    jz .shot_resize
    mov rax, [rsp + HC_TMP2]
    cmp rax, 240
    jl .shot_resize
    cmp rax, 1600
    jg .shot_resize
    mov [rsp + HC_TMP1], rax

.shot_resize:
    lea rdi, [rbx + BS_FB]
    mov esi, [rsp + HC_TMP0]
    mov edx, [rsp + HC_TMP1]
    call fb_resize

    mov rdi, [rsp + HC_BS]
    mov rsi, [rsp + HC_WORK]
    mov rdx, [rsp + HC_BODY_PTR]
    mov rcx, [rsp + HC_BODY_LEN]
    lea r8, [rsp + HC_URL_LEN]
    lea r9, [rsp + HC_TIMING_MS]
    call srv_prep_and_navigate
    cmp rax, -1
    je .send_400
    cmp rax, -2
    je .send_502

    mov rbx, [rsp + HC_BS]
    mov rdi, rbx
    call layout_build
    mov rdi, rbx
    xor esi, esi                ; draw_chrome = 0
    call layout_paint

    ; Optional Set-of-Mark badges overlay
    cmp qword [rsp + HC_FLAG0], 0
    je .shot_encode
    lea rdi, [rbx + BS_DOC]
    lea rsi, [rbx + BS_LAYOUT]
    call a11y_build
    lea rdi, [rbx + BS_FB]
    xor esi, esi                ; scroll_y = 0
    call a11y_paint_som

.shot_encode:
    mov qword [rsp + HC_TMP0], 0    ; png_ptr
    mov qword [rsp + HC_TMP1], 0    ; png_len
    mov qword [rsp + HC_TMP2], 0    ; png_alloc
    mov rdi, [rbx + BS_FB + FB_PIXELS]
    test rdi, rdi
    jz .send_502
    mov esi, [rbx + BS_FB + FB_WIDTH]
    mov edx, [rbx + BS_FB + FB_HEIGHT]
    mov ecx, [rbx + BS_FB + FB_STRIDE]
    lea r8, [rsp + HC_TMP0]
    lea r9, [rsp + HC_TMP1]
    lea rax, [rsp + HC_TMP2]
    sub rsp, 16
    mov [rsp], rax
    call png_encode
    add rsp, 16
    test rax, rax
    jnz .shot_fail_free
    mov r13, [rsp + HC_TMP0]    ; png_ptr
    mov r14, [rsp + HC_TMP1]    ; png_len
    test r13, r13
    jz .shot_fail_free

    ; Dynamically allocate JSON+Base64 buffer: ((png_len+2)/3)*4 + 2048
    mov rax, r14
    add rax, 2
    xor edx, edx
    mov rcx, 3
    div rcx
    shl rax, 2
    add rax, 2048
    mov [rsp + HC_TMP4], rax    ; b64_cap
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .shot_fail_free
    mov [rsp + HC_TMP3], rax    ; json_buf
    mov r12, rax
    mov r15, [rsp + HC_TMP4]    ; cap

    ; {"url":"...","width":W,"height":H,"png_base64":"...","timing_ms":N}
    mov rdi, r12
    xor esi, esi
    mov rdx, r15
    lea rcx, [rel j_url_open]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r15
    mov rcx, [rsp + HC_WORK]
    add rcx, SRV_URL_OFF
    mov r8, [rsp + HC_URL_LEN]
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r15
    lea rcx, [rel j_width]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r15
    mov ecx, [rbx + BS_FB + FB_WIDTH]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r15
    lea rcx, [rel j_height]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r15
    mov ecx, [rbx + BS_FB + FB_HEIGHT]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r15
    lea rcx, [rel j_png_b64]
    call srv_buf_cstr
    mov rbx, rax                ; pos

    mov rdi, r13                ; png_ptr
    mov rsi, r14                ; png_len
    lea rdx, [r12 + rbx]
    mov rcx, r15
    sub rcx, rbx
    sub rcx, 64
    call base64_encode
    add rbx, rax

    mov rdi, r12
    mov rsi, rbx
    mov rdx, r15
    lea rcx, [rel j_q_timing]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r15
    mov rcx, [rsp + HC_TIMING_MS]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r15
    lea rcx, [rel j_close_brace]
    call srv_buf_cstr
    mov rcx, rax

    mov edi, [rsp + HC_FD]
    mov rsi, [rsp + HC_WORK]
    mov rdx, r12
    call srv_send_json_200

    mov rdi, [rsp + HC_TMP3]
    mov rsi, [rsp + HC_TMP4]
    call mem_free_pages
    mov rdi, [rsp + HC_TMP0]
    mov rsi, [rsp + HC_TMP2]
    call mem_free_pages
    jmp .done

.shot_fail_free:
    mov rdi, [rsp + HC_TMP0]
    test rdi, rdi
    jz .send_502
    mov rsi, [rsp + HC_TMP2]
    call mem_free_pages
    jmp .send_502

; ----------------------------------------------------------------------------
; POST /v1/a11y
; ----------------------------------------------------------------------------
.ep_a11y:
    mov rdi, [rsp + HC_BS]
    mov rsi, [rsp + HC_WORK]
    mov rdx, [rsp + HC_BODY_PTR]
    mov rcx, [rsp + HC_BODY_LEN]
    lea r8, [rsp + HC_URL_LEN]
    lea r9, [rsp + HC_TIMING_MS]
    call srv_prep_and_navigate
    cmp rax, -1
    je .send_400
    cmp rax, -2
    je .send_502

    mov rbx, [rsp + HC_BS]
    mov rdi, rbx
    call layout_build
    lea rdi, [rbx + BS_DOC]
    lea rsi, [rbx + BS_LAYOUT]
    call a11y_build
    mov [rsp + HC_TMP0], rax    ; refs count

    mov r13, [rsp + HC_WORK]
    add r13, SRV_CAP_OFF
    mov rdi, r13
    mov esi, SRV_CAP_CAP
    call a11y_format_text
    mov r15d, eax               ; a11y_len

    mov r12, [rsp + HC_WORK]
    add r12, SRV_TX_OFF
    mov r14d, SRV_TX_CAP

    ; {"url":"...","title":"...","a11y":"...","refs":N}
    mov rdi, r12
    xor esi, esi
    mov rdx, r14
    lea rcx, [rel j_url_open]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_WORK]
    add rcx, SRV_URL_OFF
    mov r8, [rsp + HC_URL_LEN]
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_title_after_str]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rbx + BS_DOC + DOC_TITLE_PTR]
    mov r8d, [rbx + BS_DOC + DOC_TITLE_LEN]
    test rcx, rcx
    jnz .a11y_t_esc
    xor r8d, r8d
.a11y_t_esc:
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_a11y]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, r13
    mov r8, r15
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_refs]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_TMP0]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_close_brace]
    call srv_buf_cstr
    mov rcx, rax

    mov edi, [rsp + HC_FD]
    mov rsi, [rsp + HC_WORK]
    mov rdx, r12
    call srv_send_json_200
    jmp .done

; ----------------------------------------------------------------------------
; POST /v1/extract (supports "select":"<css>" and "main_only":bool)
; ----------------------------------------------------------------------------
.ep_extract:
    mov qword [rsp + HC_FLAG0], 0
    mov qword [rsp + HC_SEL_LEN], 0

    mov rdi, [rsp + HC_BODY_PTR]
    mov rsi, [rsp + HC_BODY_LEN]
    lea rdx, [rel k_main_only]
    mov ecx, 9
    call srv_find_key
    test rax, rax
    js .ext_nav
    mov rdi, [rsp + HC_BODY_PTR]
    add rdi, rax
    mov rsi, [rsp + HC_BODY_LEN]
    sub rsi, rax
    call srv_parse_bool
    mov [rsp + HC_FLAG0], rax

.ext_nav:
    mov rdi, [rsp + HC_BS]
    mov rsi, [rsp + HC_WORK]
    mov rdx, [rsp + HC_BODY_PTR]
    mov rcx, [rsp + HC_BODY_LEN]
    lea r8, [rsp + HC_URL_LEN]
    lea r9, [rsp + HC_TIMING_MS]
    call srv_prep_and_navigate
    cmp rax, -1
    je .send_400
    cmp rax, -2
    je .send_502

    ; Parse "select" AFTER navigate (since srv_prep_and_navigate may use SRV_SEL_OFF for wait_for!)
    mov rdi, [rsp + HC_BODY_PTR]
    mov rsi, [rsp + HC_BODY_LEN]
    lea rdx, [rel k_select]
    mov ecx, 6
    call srv_find_key
    test rax, rax
    js .ext_run_md
    mov rdi, [rsp + HC_BODY_PTR]
    add rdi, rax
    mov rsi, [rsp + HC_BODY_LEN]
    sub rsi, rax
    mov rdx, [rsp + HC_WORK]
    add rdx, SRV_SEL_OFF
    mov ecx, 1024
    call srv_parse_string
    test rax, rax
    jle .ext_run_md
    mov [rsp + HC_SEL_LEN], rax

    mov rbx, [rsp + HC_BS]
    mov r13, [rsp + HC_WORK]
    add r13, SRV_CAP_OFF
    lea rdi, [rbx + BS_DOC]
    mov rsi, [rsp + HC_WORK]
    add rsi, SRV_SEL_OFF
    mov rdx, r13
    mov ecx, SRV_CAP_CAP
    call cli_render_select
    mov r15, rax
    jmp .ext_emit

.ext_run_md:
    mov rbx, [rsp + HC_BS]
    mov r13, [rsp + HC_WORK]
    add r13, SRV_CAP_OFF
    lea rdi, [rbx + BS_DOC]
    mov rsi, r13
    mov edx, SRV_CAP_CAP
    mov ecx, [rsp + HC_FLAG0]
    call cli_render_markdown_ex
    mov r15, rax

.ext_emit:
    mov r12, [rsp + HC_WORK]
    add r12, SRV_TX_OFF
    mov r14d, SRV_TX_CAP

    ; {"url":"...","title":"...","select":"...","main_only":bool,"text":"...","timing_ms":N}
    mov rdi, r12
    xor esi, esi
    mov rdx, r14
    lea rcx, [rel j_url_open]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_WORK]
    add rcx, SRV_URL_OFF
    mov r8, [rsp + HC_URL_LEN]
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_title_after_str]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rbx + BS_DOC + DOC_TITLE_PTR]
    mov r8d, [rbx + BS_DOC + DOC_TITLE_LEN]
    test rcx, rcx
    jnz .ext_t_esc
    xor r8d, r8d
.ext_t_esc:
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_select]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_WORK]
    add rcx, SRV_SEL_OFF
    mov r8, [rsp + HC_SEL_LEN]
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_main_only]
    call srv_buf_cstr
    lea rcx, [rel j_false]
    cmp qword [rsp + HC_FLAG0], 0
    je .ext_mo_emit
    lea rcx, [rel j_true]
.ext_mo_emit:
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_text]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, r13
    mov r8, r15
    call srv_json_escape
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_q_timing]
    call srv_buf_cstr
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    mov rcx, [rsp + HC_TIMING_MS]
    call srv_buf_u64
    mov rdi, r12
    mov rsi, rax
    mov rdx, r14
    lea rcx, [rel j_close_brace]
    call srv_buf_cstr
    mov rcx, rax

    mov edi, [rsp + HC_FD]
    mov rsi, [rsp + HC_WORK]
    mov rdx, r12
    call srv_send_json_200

.done:
    add rsp, 144
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; 4. Public Entry Point: serve_run_loop(rdi=bs_ptr, esi=port, edx=workers) -> eax
; ============================================================================
serve_run_loop:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 104                ; [0..15]=sockaddr, [16]=optval, [24..87]=banner_buf (64B), [88]=port

    mov r12, rdi                ; bs_ptr
    test esi, esi
    jg .port_ok
    mov esi, 9333               ; default port
.port_ok:
    mov r13d, esi               ; port

    ; Allocate 2 MB workspace
    mov edi, SRV_WORK_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .err
    mov r14, rax                ; work_ptr

    ; Create TCP listen socket on 127.0.0.1:<port>
    mov edi, AF_INET
    mov esi, SOCK_STREAM
    xor edx, edx
    call sys_socket
    test rax, rax
    js .err_free
    mov r15d, eax               ; listen_fd

    ; SO_REUSEADDR = 1
    mov dword [rsp + 16], 1
    mov edi, r15d
    mov esi, SOL_SOCKET
    mov edx, SO_REUSEADDR
    lea rcx, [rsp + 16]
    mov r8d, 4
    call sys_setsockopt

    ; Bind strictly to 127.0.0.1:<port>
    mov word [rsp + 0], AF_INET
    mov eax, r13d
    rol ax, 8                   ; htons(port)
    mov [rsp + 2], ax
    mov dword [rsp + 4], 0x0100007F ; 127.0.0.1
    mov qword [rsp + 8], 0

    mov edi, r15d
    mov rsi, rsp
    mov edx, 16
    call sys_bind
    test rax, rax
    js .err_close

    mov edi, r15d
    mov esi, 32                 ; backlog = 32
    call sys_listen
    test rax, rax
    js .err_close

    ; Print clean startup message to STDERR_FD
    lea rdi, [rsp + 24]
    xor esi, esi
    mov edx, 63
    lea rcx, [rel srv_msg_listen]
    call srv_buf_cstr
    lea rdi, [rsp + 24]
    mov rsi, rax
    mov edx, 63
    mov ecx, r13d
    call srv_buf_u64
    mov byte [rsp + 24 + rax], 10
    inc rax
    mov edi, STDERR_FD
    lea rsi, [rsp + 24]
    mov rdx, rax
    call sys_write_all

.accept_loop:
    mov edi, r15d
    xor esi, esi
    xor edx, edx
    call sys_accept
    cmp rax, -EINTR
    je .accept_loop
    test rax, rax
    js .accept_loop
    mov ebx, eax                ; client_fd

    ; Enable TCP_NODELAY on accepted socket
    mov dword [rsp + 16], 1
    mov edi, ebx
    mov esi, IPPROTO_TCP
    mov edx, TCP_NODELAY
    lea rcx, [rsp + 16]
    mov r8d, 4
    call sys_setsockopt

    mov rdi, r12                ; bs_ptr
    mov rsi, r14                ; work_ptr
    mov edx, ebx                ; client_fd
    call srv_handle_client

    mov edi, ebx
    call sys_close
    jmp .accept_loop

.err_close:
    mov edi, r15d
    call sys_close
.err_free:
    mov rdi, r14
    mov rsi, SRV_WORK_SIZE
    call mem_free_pages
.err:
    mov eax, -1
    add rsp, 104
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
