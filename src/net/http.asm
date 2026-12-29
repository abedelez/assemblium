; src/net/http.asm - Pure x86-64 Assembly HTTP/1.1 + HTTP/2 + HTTP/3 + TLS 1.3 + Proxy + RFC 6265 Cookie Jar
; Supports GET/POST, redirects (301/302/303/307/308), chunked transfer-encoding,
; br/gzip/deflate decompression, HTTP & SOCKS5/SOCKS5H proxies (RFC 1928/1929),
; custom headers/User-Agent/timeouts, persistent RFC 6265 cookie jar,
; thread-safe multi-origin keep-alive pool, and parallel subresource fetching.

%include "syscall.inc"
%include "abi.inc"

extern sys_openat, sys_close, sys_fstat, sys_read, sys_read_full, sys_write_all
extern sys_socket, sys_connect, sys_setsockopt, sys_poll, sys_fcntl
extern sys_now_us, sys_now_unix_sec
extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern url_parse, url_resolve
extern str_len, str_casecmp, str_eq_ci, str_find_substr, str_find_substr_ci
extern u64_to_dec, dec_to_i64, hex_to_u64
extern dns_resolve
extern inflate_gzip, inflate_zlib, inflate_raw, crc32_compute
extern brotli_decompress
extern storage_cache_lookup, storage_cache_store, storage_cache_revalidate
extern ext_check_request, ext_get_loaded_count
extern tls_connect, tls_write, tls_read, tls_close
extern x509_load_trust_store, g_tls_insecure
extern h2_init_conn, h2_close_conn, h2_fetch_multi
extern h3_fetch
extern base64_encode
extern threads_init, threads_get_count, threads_parallel_for

section .rodata
str_get:            db "GET "
str_post:           db "POST "
str_connect:        db "CONNECT "
str_http_pre:       db "http://"
str_http11:         db " HTTP/1.1", 13, 10, "Host: "
str_http11_len      equ $ - str_http11
str_ua_hdr:         db 13, 10, "User-Agent: "
str_ua_hdr_len      equ $ - str_ua_hdr
str_default_ua:     db "Assemblium/0.10.1 (Linux x86_64; Pure ASM)"
str_default_ua_len  equ $ - str_default_ua
str_std_hdrs_rest:
    db 13, 10
    db "Accept: text/html,image/png,*/*;q=0.8", 13, 10
    db "Accept-Encoding: br, gzip", 13, 10
    db "Accept-Language: en-US,en;q=0.9", 13, 10
    db "Connection: keep-alive", 13, 10
str_std_hdrs_rest_len equ $ - str_std_hdrs_rest
str_proxy_auth_hdr: db "Proxy-Authorization: Basic "
str_proxy_auth_len  equ $ - str_proxy_auth_hdr
str_post_hdrs:
    db "Content-Type: application/x-www-form-urlencoded", 13, 10
    db "Content-Length: "
str_post_hdrs_len   equ $ - str_post_hdrs
str_ct_name:        db "Content-Type: "
str_ct_name_len     equ $ - str_ct_name
str_cl_after_ct:    db 13, 10, "Content-Length: "
str_cl_after_ct_len equ $ - str_cl_after_ct
str_crlf:           db 13, 10
str_crlf2:          db 13, 10, 13, 10
str_lf2:            db 10, 10
str_http10:         db "HTTP/1.0"

hdr_location:       db "Location"
hdr_ctype:          db "Content-Type"
hdr_clen:           db "Content-Length"
hdr_te:             db "Transfer-Encoding"
hdr_ce:             db "Content-Encoding"
hdr_conn:           db "Connection"
hdr_set_cookie:     db "Set-Cookie"
hdr_etag:           db "ETag"
hdr_cc:             db "Cache-Control"
hdr_ua_prefix:      db "user-agent:"
str_cookie_hdr:     db "Cookie: "
str_inm_hdr:        db "If-None-Match: "
str_loopback:       db "127.0.0.1"
str_localhost:      db "localhost"
tok_chunked:        db "chunked"
tok_br:             db "br"
tok_gzip:           db "gzip"
tok_deflate:        db "deflate"
tok_nostore:        db "no-store"
tok_maxage:         db "max-age="
tok_close:          db "close"
tok_keepalive:      db "keep-alive"

; Proxy scheme & env prefixes
sch_http:           db "http://"
sch_socks5:         db "socks5://"
sch_socks5h:        db "socks5h://"
env_p1:             db "HTTPS_PROXY=", 0
env_p2:             db "https_proxy=", 0
env_p3:             db "HTTP_PROXY=", 0
env_p4:             db "http_proxy=", 0
env_p5:             db "ALL_PROXY=", 0
env_p6:             db "all_proxy=", 0

; Cookie attribute names & persistence strings
ck_attr_domain:     db "domain"
ck_attr_path:       db "path"
ck_attr_maxage:     db "max-age"
ck_attr_expires:    db "expires"
ck_attr_secure:     db "secure"
ck_attr_httponly:   db "httponly"
ck_attr_samesite:   db "samesite"
ck_ss_lax:          db "lax"
ck_ss_strict:       db "strict"
ck_ss_none:         db "none"
ck_file_suffix:     db "/cookies.txt", 0
ck_file_hdr:        db "# Assemblium RFC 6265 Cookie Jar", 10
ck_file_hdr_len     equ $ - ck_file_hdr
ck_slash:           db "/"

; HTTP date month names (3 bytes each x 12 = 36 bytes) and cumulative days before month (non-leap)
ck_months:          db "janfebmaraprmayjunjulaugsepoctnovdec"
align 2
ck_mdays:           dw 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334

; Cookie JSON fragments
j_ck_name:          db '{"name":"'
j_ck_val:           db '","value":"'
j_ck_dom:           db '","domain":"'
j_ck_path:          db '","path":"'
j_ck_sec:           db '","secure":'
j_ck_ho:            db ',"httpOnly":'
j_true:             db "true"
j_false:            db "false"

ext_png:            db ".png"
ctype_png:          db "image/png"
ctype_html:         db "text/html"

%define HTTP_INIT_CAP       (256 * 1024)
%define HTTP_MAX_CAP        (4 * 1024 * 1024)
%define HTTP_MAX_REDIR      8

%define HFL_REUSED          0x01
%define HFL_RETRY_DONE      0x02
%define HFL_HDRS_PARSED     0x04
%define HFL_BODY_COMPLETE   0x08
%define HFL_CONN_CLOSE      0x10
%define HFL_EXTRA_BYTES     0x20

; Proxy types
%define PROXY_NONE          0
%define PROXY_HTTP          1
%define PROXY_SOCKS5        2
%define PROXY_SOCKS5H       3

; Custom headers (up to 16 x 256 bytes)
%define MAX_CUSTOM_HDRS     16
%define CHDR_LEN            0       ; dword
%define CHDR_STR            4       ; 252 bytes
%define CHDR_SIZE           256

; RFC 6265 Cookie Jar (256 entries x 1024 bytes = 256 KB in .bss, 0 bytes on disk)
%define CK_MAX_ENTRIES      256
%define CK_USED             0       ; dword (1=active)
%define CK_FLAGS            4       ; dword (CKF_*)
%define CK_EXPIRES          8       ; qword (0=session, >0=unix sec)
%define CK_DOM_LEN          16      ; dword
%define CK_PATH_LEN         20      ; dword
%define CK_NAME_LEN         24      ; dword
%define CK_VAL_LEN          28      ; dword
%define CK_DOM              32      ; 128 bytes (lowercase, no leading '.')
%define CK_PATH             160     ; 128 bytes (starts with '/')
%define CK_NAME             288     ; 128 bytes
%define CK_VAL              416     ; 608 bytes
%define CK_ENTRY_SIZE       1024

%define CKF_SECURE          0x01
%define CKF_HTTPONLY        0x02
%define CKF_HOSTONLY        0x04
%define CKF_SS_SHIFT        4

; Multi-origin Keep-Alive Pool (6 slots x 800 bytes = 4.8 KB in .bss)
%define KA_POOL_SLOTS       6
%define KAS_STATE           0       ; dword: 0=FREE, 1=IDLE, 2=BUSY_H2
%define KAS_SCHEME          4       ; dword
%define KAS_PORT            8       ; dword
%define KAS_FD              12      ; dword
%define KAS_HOST_LEN        16      ; dword
%define KAS_IS_H2           20      ; dword (1 if HTTP/2)
%define KAS_STAMP           24      ; qword (LRU timestamp)
%define KAS_HOST            32      ; 256 bytes
%define KAS_TLS             288     ; TLS_SIZE (448 bytes -> 736)
%define KAS_H2              736     ; H2CONN_SIZE (64 bytes -> 800)
%define KAS_SIZE            800

%define KAS_FREE            0
%define KAS_IDLE            1
%define KAS_BUSY_H2         2

section .data
align 4
g_prefer_h3:        dd 1            ; default 1: auto-prefer HTTP/3 (QUIC v1) on public HTTPS:443

section .bss
global g_http_post_ctype
g_http_post_ctype: resq 1   ; NUL-terminated Content-Type for the next POST (0 = urlencoded)
align 8
; Spinlocks (0 = unlocked, 1 = locked)
g_cookie_lock:      resd 1
g_ka_lock:          resd 1
g_dns_lock:         resd 1
g_br_lock:          resd 1
g_br_primed:        resd 1
g_storage_lock:     resd 1
g_parallel_active:  resd 1
g_timeout_ms:       resd 1

; Proxy config
align 8
g_proxy_type:       resd 1          ; PROXY_*
g_proxy_port:       resd 1
g_proxy_host_len:   resd 1
g_proxy_user_len:   resd 1
g_proxy_pass_len:   resd 1
g_proxy_has_auth:   resd 1
g_proxy_b64_len:    resd 1
g_proxy_explicit:   resd 1
g_proxy_host:       resb 256
g_proxy_user:       resb 128
g_proxy_pass:       resb 128
g_proxy_auth_b64:   resb 384

; Custom User-Agent & Custom Headers
align 8
g_custom_ua_len:    resd 1
g_custom_hdr_count: resd 1
g_custom_ua:        resb 256
g_custom_hdrs:      resb (MAX_CUSTOM_HDRS * CHDR_SIZE)

; RFC 6265 Cookie Jar + Persistence Path
align 8
g_cookie_rr:        resd 1
g_cookie_file_len:  resd 1
g_cookie_file_path: resb 512
align 8
g_cookie_jar:       resb (CK_MAX_ENTRIES * CK_ENTRY_SIZE)

; Thread-safe 6-slot Keep-Alive Connection Pool
align 8
g_ka_stamp_ctr:     resq 1
g_ka_pool:          resb (KA_POOL_SLOTS * KAS_SIZE)

section .text

global http_post_ctype_len
global http_fetch, http_response_free, http_fetch_batch_same_origin
global http_set_prefer_h3, http_cookie_set, http_cookie_get, http_cookie_get_path
global http_set_proxy, http_init_env_proxy
global http_add_header, http_clear_custom_headers
global http_set_user_agent, http_set_timeout_ms
global http_cookie_init, http_cookie_save
global http_cookie_get_all_json, http_cookie_set_cdp, http_cookie_delete_cdp
global http_fetch_parallel

; ============================================================================
; Tiny Atomic Spinlock Helpers (rdi = lock_ptr)
; ============================================================================
spin_lock:
.try:
    mov eax, 1
    xchg [rdi], eax
    test eax, eax
    jz .acquired
.spin:
    pause
    cmp dword [rdi], 0
    jne .spin
    jmp .try
.acquired:
    ret

spin_unlock:
    mov dword [rdi], 0
    ret

; Thread-safe DNS wrapper (guards dns.asm static dns_cache)
dns_resolve_locked:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    lea rdi, [rel g_dns_lock]
    call spin_lock
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call dns_resolve
    mov rbx, rax
    lea rdi, [rel g_dns_lock]
    call spin_unlock
    mov rax, rbx
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Configuration Exports: H3, Timeout, User-Agent, Custom Headers, Proxy
; ============================================================================
http_set_prefer_h3:
    mov [rel g_prefer_h3], edi
    ret

http_set_timeout_ms:
    mov [rel g_timeout_ms], edi
    ret

http_set_user_agent:
    push rbx
    push r12
    sub rsp, 8
    test rdi, rdi
    jz .clear
    mov rbx, rdi
    call str_len
    test rax, rax
    jz .clear
    cmp rax, 255
    jbe .len_ok
    mov eax, 255
.len_ok:
    mov r12, rax
    lea rdi, [rel g_custom_ua]
    mov rsi, rbx
    mov rdx, r12
    call mem_copy
    lea rdi, [rel g_custom_ua]
    mov byte [rdi + r12], 0
    mov [rel g_custom_ua_len], r12d
    jmp .done
.clear:
    mov dword [rel g_custom_ua_len], 0
    mov byte [rel g_custom_ua], 0
.done:
    add rsp, 8
    pop r12
    pop rbx
    ret

http_clear_custom_headers:
    mov dword [rel g_custom_hdr_count], 0
    ret

; http_add_header(rdi=hdr_cstr) -> eax = 0 ok, -1 err
http_add_header:
    push rbx
    push r12
    sub rsp, 8
    test rdi, rdi
    jz .err
    mov eax, [rel g_custom_hdr_count]
    cmp eax, MAX_CUSTOM_HDRS
    jae .err
    mov rbx, rdi
    call str_len
    ; Strip trailing CR/LF
.trim_end:
    test rax, rax
    jz .err
    movzx ecx, byte [rbx + rax - 1]
    cmp cl, 13
    je .dec_len
    cmp cl, 10
    je .dec_len
    jmp .chk_colon
.dec_len:
    dec rax
    jmp .trim_end
.chk_colon:
    cmp rax, 251
    jbe .len_ok
    mov eax, 251
.len_ok:
    mov r12, rax
    ; Verify ':' present and no embedded CR/LF
    xor ecx, ecx
    xor edx, edx                ; saw_colon = 0
.scan:
    cmp rcx, r12
    jae .scan_done
    movzx eax, byte [rbx + rcx]
    cmp al, 13
    je .err
    cmp al, 10
    je .err
    cmp al, ':'
    jne .scan_next
    mov edx, 1
.scan_next:
    inc rcx
    jmp .scan
.scan_done:
    test edx, edx
    jz .err

    mov eax, [rel g_custom_hdr_count]
    shl rax, 8                  ; * CHDR_SIZE (256)
    lea rdi, [rel g_custom_hdrs]
    add rdi, rax
    mov [rdi + CHDR_LEN], r12d
    add rdi, CHDR_STR
    mov rsi, rbx
    mov rdx, r12
    push rdi
    call mem_copy
    pop rdi
    mov byte [rdi + r12], 0
    inc dword [rel g_custom_hdr_count]
    xor eax, eax
    jmp .ret
.err:
    mov eax, -1
.ret:
    add rsp, 8
    pop r12
    pop rbx
    ret

; Internal: http_set_proxy_ex(rdi=proxy_url_cstr, esi=is_explicit) -> eax = 0 ok, -1 err
http_set_proxy:
    mov esi, 1
http_set_proxy_ex:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 312                ; [0..255] cred_buf, [256] is_explicit, [264] tmp_num, [272] ptype, [276] def_port
    mov [rsp + 256], esi

    test rdi, rdi
    jz .clear_proxy
    mov rbx, rdi
    call str_len
    mov r12, rax                ; len
    ; Trim leading/trailing whitespace
.tl:
    test r12, r12
    jz .clear_proxy
    movzx eax, byte [rbx]
    cmp al, ' '
    je .tl_inc
    cmp al, 9
    je .tl_inc
    jmp .tr
.tl_inc:
    inc rbx
    dec r12
    jmp .tl
.tr:
    test r12, r12
    jz .clear_proxy
    movzx eax, byte [rbx + r12 - 1]
    cmp al, ' '
    je .tr_dec
    cmp al, 9
    je .tr_dec
    cmp al, 13
    je .tr_dec
    cmp al, 10
    je .tr_dec
    jmp .parse_scheme
.tr_dec:
    dec r12
    jmp .tr

.clear_proxy:
    mov dword [rel g_proxy_type], PROXY_NONE
    mov dword [rel g_proxy_has_auth], 0
    mov dword [rel g_proxy_host_len], 0
    mov dword [rel g_proxy_b64_len], 0
    cmp dword [rsp + 256], 0
    je .clr_ka
    mov dword [rel g_proxy_explicit], 0
.clr_ka:
    call ka_close_all
    xor eax, eax
    jmp .ret

.parse_scheme:
    ; Check "socks5h://" (10), "socks5://" (9), "http://" (7)
    cmp r12, 10
    jb .chk_s5
    mov rdi, rbx
    lea rsi, [rel sch_socks5h]
    mov edx, 10
    call str_casecmp
    test rax, rax
    jnz .chk_s5
    mov dword [rsp + 272], PROXY_SOCKS5H
    mov dword [rsp + 276], 1080
    add rbx, 10
    sub r12, 10
    jmp .parse_auth
.chk_s5:
    cmp r12, 9
    jb .chk_http
    mov rdi, rbx
    lea rsi, [rel sch_socks5]
    mov edx, 9
    call str_casecmp
    test rax, rax
    jnz .chk_http
    mov dword [rsp + 272], PROXY_SOCKS5
    mov dword [rsp + 276], 1080
    add rbx, 9
    sub r12, 9
    jmp .parse_auth
.chk_http:
    cmp r12, 7
    jb .err
    mov rdi, rbx
    lea rsi, [rel sch_http]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .err
    mov dword [rsp + 272], PROXY_HTTP
    mov dword [rsp + 276], 80
    add rbx, 7
    sub r12, 7

.parse_auth:
    ; Truncate authority at first '/', '?', '#'
    xor ecx, ecx
.auth_end_lp:
    cmp rcx, r12
    jae .auth_end_got
    movzx eax, byte [rbx + rcx]
    cmp al, '/'
    je .auth_end_got
    cmp al, '?'
    je .auth_end_got
    cmp al, '#'
    je .auth_end_got
    inc rcx
    jmp .auth_end_lp
.auth_end_got:
    mov r12, rcx
    test r12, r12
    jz .err

    ; Find last '@' in authority [rbx .. rbx+r12)
    mov r13, -1                 ; at_pos
    xor ecx, ecx
.find_at:
    cmp rcx, r12
    jae .at_done
    cmp byte [rbx + rcx], '@'
    jne .at_next
    mov r13, rcx
.at_next:
    inc rcx
    jmp .find_at
.at_done:
    mov dword [rel g_proxy_has_auth], 0
    mov dword [rel g_proxy_user_len], 0
    mov dword [rel g_proxy_pass_len], 0
    mov dword [rel g_proxy_b64_len], 0
    test r13, r13
    js .parse_hostport

    ; Credentials in [rbx .. rbx+r13); find first ':'
    xor r14, r14
.find_c_colon:
    cmp r14, r13
    jae .no_c_colon
    cmp byte [rbx + r14], ':'
    je .got_c_colon
    inc r14
    jmp .find_c_colon
.no_c_colon:
    mov r14, r13                ; user = whole cred, pass = ""
    xor r15, r15
    jmp .copy_creds
.got_c_colon:
    mov r15, r13
    sub r15, r14
    dec r15                     ; pass_len
.copy_creds:
    cmp r14, 127
    jbe .ul_ok
    mov r14d, 127
.ul_ok:
    cmp r15, 127
    jbe .pl_ok
    mov r15d, 127
.pl_ok:
    lea rdi, [rel g_proxy_user]
    mov rsi, rbx
    mov rdx, r14
    call mem_copy
    lea rdi, [rel g_proxy_user]
    mov byte [rdi + r14], 0
    mov [rel g_proxy_user_len], r14d

    lea rdi, [rel g_proxy_pass]
    lea rsi, [rbx + r14 + 1]
    mov rdx, r15
    test r15, r15
    jz .pass_nul
    call mem_copy
.pass_nul:
    lea rdi, [rel g_proxy_pass]
    mov byte [rdi + r15], 0
    mov [rel g_proxy_pass_len], r15d

    ; Build "user:pass" in [rsp+0..255] and Base64-encode to g_proxy_auth_b64
    mov rdi, rsp
    lea rsi, [rel g_proxy_user]
    mov rdx, r14
    call mem_copy
    mov byte [rsp + r14], ':'
    lea rdi, [rsp + r14 + 1]
    lea rsi, [rel g_proxy_pass]
    mov rdx, r15
    test r15, r15
    jz .b64_go
    call mem_copy
.b64_go:
    lea rsi, [r14 + r15 + 1]
    mov rdi, rsp
    lea rdx, [rel g_proxy_auth_b64]
    mov ecx, 383
    call base64_encode
    mov [rel g_proxy_b64_len], eax
    mov dword [rel g_proxy_has_auth], 1

    ; Advance past '@'
    lea rbx, [rbx + r13 + 1]
    sub r12, r13
    dec r12
    test r12, r12
    jz .err

.parse_hostport:
    ; Scan [rbx .. rbx+r12) for ':'
    xor r13, r13
.find_hp_colon:
    cmp r13, r12
    jae .no_port
    cmp byte [rbx + r13], ':'
    je .got_port
    inc r13
    jmp .find_hp_colon
.no_port:
    mov r14, r12                ; host_len
    mov eax, [rsp + 276]        ; default port
    mov r15d, eax
    jmp .store_proxy
.got_port:
    mov r14, r13                ; host_len
    mov rsi, r12
    sub rsi, r13
    dec rsi
    test rsi, rsi
    jz .err
    lea rdi, [rbx + r13 + 1]
    lea rdx, [rsp + 264]
    call dec_to_i64
    test rax, rax
    jz .err
    mov rax, [rsp + 264]
    cmp rax, 1
    jl .err
    cmp rax, 65535
    jg .err
    mov r15d, eax

.store_proxy:
    test r14, r14
    jz .err
    cmp r14, 255
    ja .err
    lea rdi, [rel g_proxy_host]
    mov rsi, rbx
    mov rdx, r14
    call mem_copy
    lea rdi, [rel g_proxy_host]
    mov byte [rdi + r14], 0
    mov [rel g_proxy_host_len], r14d
    mov [rel g_proxy_port], r15d
    mov eax, [rsp + 272]
    mov [rel g_proxy_type], eax
    cmp dword [rsp + 256], 0
    je .done_ka
    mov dword [rel g_proxy_explicit], 1
.done_ka:
    call ka_close_all
    xor eax, eax
    jmp .ret
.err:
    mov eax, -1
.ret:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; http_init_env_proxy(rdi=envp)
http_init_env_proxy:
    cmp dword [rel g_proxy_explicit], 0
    jne .ret_fast
    test rdi, rdi
    jz .ret_fast
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; 6 env key pointers + align
    mov r12, rdi                ; envp
    lea rax, [rel env_p1]
    mov [rsp + 0], rax
    lea rax, [rel env_p2]
    mov [rsp + 8], rax
    lea rax, [rel env_p3]
    mov [rsp + 16], rax
    lea rax, [rel env_p4]
    mov [rsp + 24], rax
    lea rax, [rel env_p5]
    mov [rsp + 32], rax
    lea rax, [rel env_p6]
    mov [rsp + 40], rax

    xor r13d, r13d              ; key idx 0..5
.key_lp:
    cmp r13d, 6
    jae .done
    mov r14, [rsp + r13*8]      ; key_cstr
    mov rdi, r14
    call str_len
    mov r15, rax                ; key_len

    mov rbx, r12                ; scan envp
.env_lp:
    mov rdi, [rbx]
    test rdi, rdi
    jz .next_key
    xor ecx, ecx
.cmp_lp:
    cmp rcx, r15
    jae .matched
    mov al, [rdi + rcx]
    cmp al, [r14 + rcx]
    jne .env_next
    inc rcx
    jmp .cmp_lp
.matched:
    lea rdi, [rdi + r15]        ; value after '='
    cmp byte [rdi], 0
    je .env_next
    xor esi, esi                ; is_explicit = 0
    call http_set_proxy_ex
    test eax, eax
    jz .done                    ; configured!
.env_next:
    add rbx, 8
    jmp .env_lp
.next_key:
    inc r13d
    jmp .key_lp
.done:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_fast:
    ret

; ============================================================================
; RFC 6265 Persistent Cookie Jar (256 entries, Domain/Path/Secure/HttpOnly/Expires/Max-Age)
; ============================================================================

; Internal: cookie_host_matches(rdi=req_host, esi=req_len, rdx=ck_dom, ecx=ck_len, r8d=hostonly) -> eax
cookie_host_matches:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14d, ecx

    test r14d, r14d
    jz .no
    cmp r12d, r14d
    jb .no
    je .exact
    test r8d, r8d
    jnz .no                     ; host-only cookie requires exact host match
    mov eax, r12d
    sub eax, r14d
    cmp byte [rbx + rax - 1], '.'
    jne .no
    lea rdi, [rbx + rax]
    mov rsi, r13
    mov edx, r14d
    call str_casecmp
    test rax, rax
    jnz .no
    mov eax, 1
    jmp .ret
.exact:
    mov rdi, rbx
    mov rsi, r13
    mov edx, r14d
    call str_casecmp
    test rax, rax
    jnz .no
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: cookie_path_matches(rdi=req_path, esi=req_len, rdx=ck_path, ecx=ck_len) -> eax
; RFC 6265 Section 5.1.4 path-match
cookie_path_matches:
    ; Strip query '?' from req_len
    xor r8d, r8d
.q_lp:
    cmp r8d, esi
    jae .q_done
    cmp byte [rdi + r8], '?'
    je .q_cut
    inc r8d
    jmp .q_lp
.q_cut:
    mov esi, r8d
.q_done:
    test ecx, ecx
    jz .yes
    cmp esi, ecx
    jb .no
    ; Compare prefix [0..ecx)
    xor r8d, r8d
.cmp_lp:
    cmp r8d, ecx
    jae .prefix_ok
    mov al, [rdi + r8]
    cmp al, [rdx + r8]
    jne .no
    inc r8d
    jmp .cmp_lp
.prefix_ok:
    cmp esi, ecx
    je .yes                     ; exact match
    cmp byte [rdx + rcx - 1], '/'
    je .yes                     ; ck_path ends with '/'
    cmp byte [rdi + rcx], '/'
    je .yes                     ; next char in req_path is '/'
.no:
    xor eax, eax
    ret
.yes:
    mov eax, 1
    ret

; Internal: cookie_parse_http_date(rdi=str, rsi=len) -> rax = unix_sec (>= 1) or 0 on parse fail
; Parses RFC 1123/850 HTTP-date e.g. "Wed, 21 Oct 2026 07:28:00 GMT"
cookie_parse_http_date:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [0]=day, [8]=mon(0..11), [16]=year, [24]=hms_sec, [32]=tmp
    mov rbx, rdi
    lea r12, [rdi + rsi]        ; end

    ; Find first digit (day of month)
.find_d:
    cmp rbx, r12
    jae .fail
    movzx eax, byte [rbx]
    sub eax, '0'
    cmp eax, 9
    jbe .got_d
    inc rbx
    jmp .find_d
.got_d:
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    lea rdx, [rsp + 0]
    call dec_to_i64
    test rax, rax
    jz .fail
    add rbx, rax
    ; Skip separators (' ', '-')
.skip_m:
    cmp rbx, r12
    jae .fail
    movzx eax, byte [rbx]
    cmp al, ' '
    je .sm_n
    cmp al, '-'
    je .sm_n
    jmp .got_m
.sm_n:
    inc rbx
    jmp .skip_m
.got_m:
    lea rax, [rbx + 3]
    cmp rax, r12
    ja .fail
    ; Match 3-letter month name
    xor r13d, r13d
.mon_lp:
    cmp r13d, 12
    jae .fail
    mov rdi, rbx
    lea rsi, [rel ck_months]
    imul rax, r13, 3
    add rsi, rax
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .mon_ok
    inc r13d
    jmp .mon_lp
.mon_ok:
    mov [rsp + 8], r13          ; month 0..11
    add rbx, 3
    ; Skip to year digits
.find_y:
    cmp rbx, r12
    jae .fail
    movzx eax, byte [rbx]
    sub eax, '0'
    cmp eax, 9
    jbe .got_y
    inc rbx
    jmp .find_y
.got_y:
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    lea rdx, [rsp + 16]
    call dec_to_i64
    test rax, rax
    jz .fail
    add rbx, rax
    mov rax, [rsp + 16]
    cmp rax, 100
    jae .y_ok
    cmp rax, 70
    jae .y_1900
    add rax, 2000
    jmp .y_set
.y_1900:
    add rax, 1900
.y_set:
    mov [rsp + 16], rax
.y_ok:
    ; Parse HH:MM:SS (optional; default 0)
    mov qword [rsp + 24], 0
.find_h:
    cmp rbx, r12
    jae .calc_ts
    movzx eax, byte [rbx]
    sub eax, '0'
    cmp eax, 9
    jbe .got_h
    inc rbx
    jmp .find_h
.got_h:
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    lea rdx, [rsp + 32]
    call dec_to_i64
    test rax, rax
    jz .calc_ts
    add rbx, rax
    mov r14, [rsp + 32]
    imul r14, 3600
    cmp rbx, r12
    jae .hms_done
    cmp byte [rbx], ':'
    jne .hms_done
    inc rbx
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    lea rdx, [rsp + 32]
    call dec_to_i64
    add rbx, rax
    mov rcx, [rsp + 32]
    imul rcx, 60
    add r14, rcx
    cmp rbx, r12
    jae .hms_done
    cmp byte [rbx], ':'
    jne .hms_done
    inc rbx
    mov rdi, rbx
    mov rsi, r12
    sub rsi, rbx
    lea rdx, [rsp + 32]
    call dec_to_i64
    add r14, [rsp + 32]
.hms_done:
    mov [rsp + 24], r14

.calc_ts:
    mov r14, [rsp + 16]         ; year
    cmp r14, 1970
    jge .y_ge_1970
    mov eax, 1                  ; pre-1970 -> immediately expired (1 <= now)
    jmp .ret
.y_ge_1970:
    ; Days from 1970 to year: (y-1970)*365 + leap_days(1970..y-1)
    ; leap_days(y-1) - leap_days(1969) where leap_days(n) = n/4 - n/100 + n/400 (for 1969: 477)
    mov rcx, r14
    sub rcx, 1970
    imul rcx, 365
    lea rax, [r14 - 1]
    mov r8, rax
    shr r8, 2                   ; (y-1)/4
    xor edx, edx
    mov r9, 100
    div r9                      ; rax = (y-1)/100
    sub r8, rax
    shr rax, 2                  ; (y-1)/400
    add r8, rax
    sub r8, 477                 ; minus leap_days(1969)
    add rcx, r8

    ; Add cumulative days for month
    mov r13, [rsp + 8]          ; mon 0..11
    lea r8, [rel ck_mdays]
    movzx eax, word [r8 + r13*2]
    add rcx, rax

    ; Leap day if mon >= 2 and year is leap
    cmp r13, 2
    jb .add_day
    test r14, 3
    jnz .add_day
    mov rax, r14
    xor edx, edx
    mov r9, 100
    div r9
    test rdx, rdx
    jnz .is_leap
    test rax, 3
    jnz .add_day
.is_leap:
    inc rcx
.add_day:
    mov rax, [rsp + 0]          ; day 1..31
    dec rax
    add rcx, rax
    imul rcx, 86400
    add rcx, [rsp + 24]
    test rcx, rcx
    jnz .ts_ok
    mov ecx, 1                  ; 1970-01-01 00:00:00 -> return 1 (expired, not 0=session!)
.ts_ok:
    mov rax, rcx
    jmp .ret
.fail:
    xor eax, eax
.ret:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: cookie_store_locked(rdi=dom, esi=dlen, rdx=path, ecx=plen, r8=name, r9d=nlen,
;                               [rbp+16]=val, [rbp+24]=vlen, [rbp+32]=flags, [rbp+40]=expires, [rbp+48]=delete_now, [rbp+56]=from_http)
; Caller MUST hold g_cookie_lock!
cookie_store_locked:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72
    ; Save reg args
    mov [rsp + 0], rdi          ; dom
    mov [rsp + 8], rsi          ; dlen
    mov [rsp + 16], rdx         ; path
    mov [rsp + 24], rcx         ; plen
    mov [rsp + 32], r8          ; name
    mov [rsp + 40], r9          ; nlen

    ; Search existing slot matching (dom, path, name) + track first free slot
    lea rbx, [rel g_cookie_jar]
    mov r12d, -1                ; match_slot
    mov r13d, -1                ; free_slot
    xor r14d, r14d              ; i = 0
.scan:
    cmp r14d, CK_MAX_ENTRIES
    jae .scan_done
    mov rax, r14
    shl rax, 10                 ; * CK_ENTRY_SIZE (1024)
    lea r15, [rbx + rax]
    cmp dword [r15 + CK_USED], 0
    jne .chk_slot
    cmp r13d, -1
    jne .s_next
    mov r13d, r14d
    jmp .s_next
.chk_slot:
    mov eax, [rsp + 8]
    cmp [r15 + CK_DOM_LEN], eax
    jne .s_next
    mov eax, [rsp + 24]
    cmp [r15 + CK_PATH_LEN], eax
    jne .s_next
    mov eax, [rsp + 40]
    cmp [r15 + CK_NAME_LEN], eax
    jne .s_next
    lea rdi, [r15 + CK_DOM]
    mov rsi, [rsp + 0]
    mov edx, [rsp + 8]
    call str_casecmp
    test rax, rax
    jnz .s_next
    ; Exact compare path and name
    lea rdi, [r15 + CK_PATH]
    mov rsi, [rsp + 16]
    mov ecx, [rsp + 24]
    xor eax, eax
.p_cmp:
    cmp eax, ecx
    jae .p_eq
    mov dl, [rdi + rax]
    cmp dl, [rsi + rax]
    jne .s_next
    inc eax
    jmp .p_cmp
.p_eq:
    lea rdi, [r15 + CK_NAME]
    mov rsi, [rsp + 32]
    mov ecx, [rsp + 40]
    xor eax, eax
.n_cmp:
    cmp eax, ecx
    jae .found_match
    mov dl, [rdi + rax]
    cmp dl, [rsi + rax]
    jne .s_next
    inc eax
    jmp .n_cmp
.found_match:
    mov r12d, r14d
    jmp .scan_done
.s_next:
    inc r14d
    jmp .scan

.scan_done:
    ; If deleting, clear matched slot and return
    cmp dword [rbp + 48], 0
    je .not_del
    cmp r12d, -1
    je .done
    mov rax, r12
    shl rax, 10
    lea r15, [rbx + rax]
    ; JS cannot delete an HttpOnly cookie
    cmp dword [rbp + 56], 0
    jne .do_del
    test dword [r15 + CK_FLAGS], CKF_HTTPONLY
    jnz .done
.do_del:
    mov dword [r15 + CK_USED], 0
    jmp .done

.not_del:
    cmp r12d, -1
    jne .use_match
    cmp r13d, -1
    jne .use_free
    ; Round-robin eviction
    mov r13d, [rel g_cookie_rr]
    inc dword [rel g_cookie_rr]
    and r13d, (CK_MAX_ENTRIES - 1)
.use_free:
    mov r12d, r13d
    jmp .write_slot
.use_match:
    ; RFC 6265: JS (from_http==0) cannot overwrite an existing HttpOnly cookie
    cmp dword [rbp + 56], 0
    jne .write_slot
    mov rax, r12
    shl rax, 10
    test dword [rbx + rax + CK_FLAGS], CKF_HTTPONLY
    jnz .done

.write_slot:
    mov rax, r12
    shl rax, 10
    lea r15, [rbx + rax]
    mov dword [r15 + CK_USED], 1
    mov eax, [rbp + 32]
    mov [r15 + CK_FLAGS], eax
    mov rax, [rbp + 40]
    mov [r15 + CK_EXPIRES], rax

    ; Copy dom
    mov rcx, [rsp + 8]
    cmp rcx, 127
    jbe .dl_ok
    mov ecx, 127
.dl_ok:
    mov [r15 + CK_DOM_LEN], ecx
    lea rdi, [r15 + CK_DOM]
    mov rsi, [rsp + 0]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov byte [r15 + CK_DOM + rcx], 0

    ; Copy path
    mov rcx, [rsp + 24]
    cmp rcx, 127
    jbe .pl_ok
    mov ecx, 127
.pl_ok:
    mov [r15 + CK_PATH_LEN], ecx
    lea rdi, [r15 + CK_PATH]
    mov rsi, [rsp + 16]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov byte [r15 + CK_PATH + rcx], 0

    ; Copy name
    mov rcx, [rsp + 40]
    cmp rcx, 127
    jbe .nl_ok
    mov ecx, 127
.nl_ok:
    mov [r15 + CK_NAME_LEN], ecx
    lea rdi, [r15 + CK_NAME]
    mov rsi, [rsp + 32]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov byte [r15 + CK_NAME + rcx], 0

    ; Copy val
    mov rcx, [rbp + 24]
    cmp rcx, 607
    jbe .vl_ok
    mov ecx, 607
.vl_ok:
    mov [r15 + CK_VAL_LEN], ecx
    test rcx, rcx
    jz .val_nul
    lea rdi, [r15 + CK_VAL]
    mov rsi, [rbp + 16]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
.val_nul:
    mov byte [r15 + CK_VAL + rcx], 0

.done:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ----------------------------------------------------------------------------
; http_cookie_set(rdi=host, esi=host_len, rdx=cookie, ecx=cookie_len)
; Public API for JS document.cookie (from_http = 0, default path = "/")
; ----------------------------------------------------------------------------
http_cookie_set:
    push rbp
    mov rbp, rsp
    mov r8, rdx                 ; cookie
    mov r9d, ecx                ; cookie_len
    lea rdx, [rel ck_slash]     ; default path "/"
    mov ecx, 1
    sub rsp, 16
    mov qword [rsp], 0          ; from_http = 0
    call http_cookie_set_ex
    add rsp, 16
    pop rbp
    ret

; ----------------------------------------------------------------------------
; Internal: http_cookie_set_ex(rdi=host, esi=hlen, rdx=req_path, ecx=rplen,
;                              r8=cookie, r9d=clen, [rbp+16]=from_http)
; Full RFC 6265 Set-Cookie parser: Domain, Path, Max-Age, Expires, Secure, HttpOnly, SameSite.
; ----------------------------------------------------------------------------
%define CKS_HOST        48      ; qword
%define CKS_HLEN        56      ; dword
%define CKS_FROM_HTTP   60      ; dword
%define CKS_END         64      ; qword (cookie + clen)
%define CKS_NAME_PTR    72      ; qword
%define CKS_NAME_LEN    80      ; qword
%define CKS_VAL_PTR     88      ; qword
%define CKS_VAL_LEN     96      ; qword
%define CKS_FLAGS       104     ; dword
%define CKS_DEL_NOW     108     ; dword
%define CKS_HAS_MAXAGE  112     ; dword
%define CKS_DOM_LEN     116     ; dword
%define CKS_PATH_LEN    120     ; dword
%define CKS_EXPIRES     128     ; qword
%define CKS_TMP_NUM     136     ; qword
%define CKS_DOM_BUF     264     ; 128 bytes
%define CKS_PATH_BUF    392     ; 128 bytes
%define CKS_FRAME       360     ; 40 + 360 = 400 (divisible by 16)

http_cookie_set_ex:
    test rdi, rdi
    jz .ret_fast
    test esi, esi
    jz .ret_fast
    test r8, r8
    jz .ret_fast
    test r9d, r9d
    jz .ret_fast

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, CKS_FRAME

    mov [rbp - CKS_HOST], rdi
    mov [rbp - CKS_HLEN], esi
    mov eax, [rbp + 16]
    mov [rbp - CKS_FROM_HTTP], eax
    lea rax, [r8 + r9]
    mov [rbp - CKS_END], rax
    mov dword [rbp - CKS_FLAGS], CKF_HOSTONLY
    mov dword [rbp - CKS_DEL_NOW], 0
    mov dword [rbp - CKS_HAS_MAXAGE], 0
    mov qword [rbp - CKS_EXPIRES], 0

    ; Initialize default domain = lowercase(host)
    cmp esi, 127
    jbe .dl_init
    mov esi, 127
.dl_init:
    mov [rbp - CKS_DOM_LEN], esi
    xor ecx, ecx
    lea r10, [rbp - CKS_DOM_BUF]
.lc_h:
    cmp ecx, esi
    jae .lc_h_done
    movzx eax, byte [rdi + rcx]
    cmp al, 'A'
    jb .lc_h_st
    cmp al, 'Z'
    ja .lc_h_st
    add al, 32
.lc_h_st:
    mov [r10 + rcx], al
    inc ecx
    jmp .lc_h
.lc_h_done:
    mov byte [r10 + rcx], 0

    ; Compute RFC 6265 default path from req_path (rdx, ecx)
    lea r10, [rbp - CKS_PATH_BUF]
    test rdx, rdx
    jz .def_slash
    test ecx, ecx
    jz .def_slash
    cmp byte [rdx], '/'
    jne .def_slash
    ; Strip query '?'
    xor eax, eax
.dp_q:
    cmp eax, ecx
    jae .dp_q_done
    cmp byte [rdx + rax], '?'
    je .dp_q_cut
    inc eax
    jmp .dp_q
.dp_q_cut:
    mov ecx, eax
.dp_q_done:
    ; Find last '/' in [0..ecx)
    mov eax, ecx
    dec eax
.dp_sl:
    cmp eax, 0
    jle .def_slash
    cmp byte [rdx + rax], '/'
    je .dp_use
    dec eax
    jmp .dp_sl
.dp_use:
    cmp eax, 127
    jbe .dp_len_ok
    mov eax, 127
.dp_len_ok:
    mov [rbp - CKS_PATH_LEN], eax
    push r8
    push r9
    mov rdi, r10
    mov rsi, rdx
    mov edx, eax
    push rax
    call mem_copy
    pop rax
    pop r9
    pop r8
    lea r10, [rbp - CKS_PATH_BUF]
    mov byte [r10 + rax], 0
    jmp .parse_nv
.def_slash:
    mov byte [r10], '/'
    mov byte [r10 + 1], 0
    mov dword [rbp - CKS_PATH_LEN], 1

.parse_nv:
    ; Parse first segment "name=value" up to ';'
    mov r12, r8                 ; seg_start
    mov r13, [rbp - CKS_END]
    mov r14, r12
.find_s1:
    cmp r14, r13
    jae .got_s1
    cmp byte [r14], ';'
    je .got_s1
    inc r14
    jmp .find_s1
.got_s1:
    mov r15, r14                ; next_attr_pos
    ; Find '=' inside [r12..r14)
    mov rbx, r12
.eq_lp:
    cmp rbx, r14
    jae .done                   ; no '=' -> invalid
    cmp byte [rbx], '='
    je .got_eq
    inc rbx
    jmp .eq_lp
.got_eq:
    ; Trim name [r12..rbx)
    mov r8, r12
    mov r9, rbx
.nt_l:
    cmp r8, r9
    jae .done
    mov al, [r8]
    cmp al, ' '
    je .nt_li
    cmp al, 9
    je .nt_li
    jmp .nt_r
.nt_li:
    inc r8
    jmp .nt_l
.nt_r:
    cmp r9, r8
    jbe .done
    mov al, [r9 - 1]
    cmp al, ' '
    je .nt_rd
    cmp al, 9
    je .nt_rd
    jmp .nt_ok
.nt_rd:
    dec r9
    jmp .nt_r
.nt_ok:
    sub r9, r8
    test r9, r9
    jz .done
    mov [rbp - CKS_NAME_PTR], r8
    mov [rbp - CKS_NAME_LEN], r9

    ; Trim val [rbx+1..r14)
    lea r8, [rbx + 1]
    mov r9, r14
.vt_l:
    cmp r8, r9
    jae .vt_ok
    mov al, [r8]
    cmp al, ' '
    je .vt_li
    cmp al, 9
    je .vt_li
    jmp .vt_r
.vt_li:
    inc r8
    jmp .vt_l
.vt_r:
    cmp r9, r8
    jbe .vt_ok
    mov al, [r9 - 1]
    cmp al, ' '
    je .vt_rd
    cmp al, 9
    je .vt_rd
    jmp .vt_ok
.vt_rd:
    dec r9
    jmp .vt_r
.vt_ok:
    sub r9, r8
    mov [rbp - CKS_VAL_PTR], r8
    mov [rbp - CKS_VAL_LEN], r9

    ; Parse attributes loop (r15 points at ';' or end)
.attr_loop:
    mov r13, [rbp - CKS_END]
    cmp r15, r13
    jae .attrs_done
    cmp byte [r15], ';'
    jne .attr_seg
    inc r15
.attr_seg:
    mov r12, r15                ; attr start
.attr_semi:
    cmp r15, r13
    jae .attr_got
    cmp byte [r15], ';'
    je .attr_got
    inc r15
    jmp .attr_semi
.attr_got:
    ; Segment is [r12..r15); split on optional '=' into aname and aval
    mov r14, r15                ; seg_end
    mov rbx, r12
.attr_eq:
    cmp rbx, r14
    jae .attr_no_eq
    cmp byte [rbx], '='
    je .attr_has_eq
    inc rbx
    jmp .attr_eq
.attr_no_eq:
    mov r8, r12                 ; aname_start
    mov r9, r14                 ; aname_end
    xor r10, r10                ; aval_start = 0
    xor r11, r11                ; aval_len = 0
    jmp .trim_aname
.attr_has_eq:
    mov r8, r12
    mov r9, rbx
    lea r10, [rbx + 1]
    mov r11, r14
    ; Trim aval [r10..r11)
.avl:
    cmp r10, r11
    jae .av_done
    mov al, [r10]
    cmp al, ' '
    je .avli
    cmp al, 9
    je .avli
    jmp .avr
.avli:
    inc r10
    jmp .avl
.avr:
    cmp r11, r10
    jbe .av_done
    mov al, [r11 - 1]
    cmp al, ' '
    je .avrd
    cmp al, 9
    je .avrd
    jmp .av_done
.avrd:
    dec r11
    jmp .avr
.av_done:
    sub r11, r10

.trim_aname:
.anl:
    cmp r8, r9
    jae .attr_loop
    mov al, [r8]
    cmp al, ' '
    je .anli
    cmp al, 9
    je .anli
    jmp .anr
.anli:
    inc r8
    jmp .anl
.anr:
    cmp r9, r8
    jbe .attr_loop
    mov al, [r9 - 1]
    cmp al, ' '
    je .anrd
    cmp al, 9
    je .anrd
    jmp .an_ready
.anrd:
    dec r9
    jmp .anr
.an_ready:
    sub r9, r8                  ; r9 = aname_len, r8 = aname_ptr, r10 = aval_ptr, r11 = aval_len
    ; Dispatch by length
    cmp r9, 6
    je .chk_a6
    cmp r9, 4
    je .chk_a4
    cmp r9, 7
    je .chk_a7
    cmp r9, 8
    je .chk_a8
    jmp .attr_loop

.chk_a4:
    ; "Path"
    mov rdi, r8
    lea rsi, [rel ck_attr_path]
    mov edx, 4
    push r10
    push r11
    call str_casecmp
    pop r11
    pop r10
    test rax, rax
    jnz .attr_loop
    test r11, r11
    jz .attr_loop
    cmp byte [r10], '/'
    jne .attr_loop
    cmp r11, 127
    jbe .ap_ok
    mov r11d, 127
.ap_ok:
    mov [rbp - CKS_PATH_LEN], r11d
    lea rdi, [rbp - CKS_PATH_BUF]
    mov rsi, r10
    mov rdx, r11
    push r11
    call mem_copy
    pop r11
    lea rdi, [rbp - CKS_PATH_BUF]
    mov byte [rdi + r11], 0
    jmp .attr_loop

.chk_a6:
    ; "Domain" or "Secure"
    mov rdi, r8
    lea rsi, [rel ck_attr_secure]
    mov edx, 6
    push r8
    push r10
    push r11
    call str_casecmp
    pop r11
    pop r10
    pop r8
    test rax, rax
    jnz .chk_dom
    or dword [rbp - CKS_FLAGS], CKF_SECURE
    jmp .attr_loop
.chk_dom:
    mov rdi, r8
    lea rsi, [rel ck_attr_domain]
    mov edx, 6
    push r10
    push r11
    call str_casecmp
    pop r11
    pop r10
    test rax, rax
    jnz .attr_loop
    test r11, r11
    jz .attr_loop
    cmp byte [r10], '.'
    jne .dom_chk
    inc r10
    dec r11
    test r11, r11
    jz .attr_loop
.dom_chk:
    ; Verify request host matches this Domain= (reject cross-site cookie set!)
    push r10
    push r11
    mov rdi, [rbp - CKS_HOST]
    mov esi, [rbp - CKS_HLEN]
    mov rdx, r10
    mov ecx, r11d
    xor r8d, r8d                ; allow suffix match
    call cookie_host_matches
    pop r11
    pop r10
    test eax, eax
    jz .done                    ; RFC 6265: ignore entire cookie on invalid Domain!
    cmp r11, 127
    jbe .dl_set
    mov r11d, 127
.dl_set:
    mov [rbp - CKS_DOM_LEN], r11d
    and dword [rbp - CKS_FLAGS], ~CKF_HOSTONLY
    lea rdi, [rbp - CKS_DOM_BUF]
    xor ecx, ecx
.dlc_lp:
    cmp rcx, r11
    jae .dlc_done
    movzx eax, byte [r10 + rcx]
    cmp al, 'A'
    jb .dlc_st
    cmp al, 'Z'
    ja .dlc_st
    add al, 32
.dlc_st:
    mov [rdi + rcx], al
    inc rcx
    jmp .dlc_lp
.dlc_done:
    mov byte [rdi + r11], 0
    jmp .attr_loop

.chk_a7:
    ; "Max-Age" or "Expires"
    mov rdi, r8
    lea rsi, [rel ck_attr_maxage]
    mov edx, 7
    push r8
    push r10
    push r11
    call str_casecmp
    pop r11
    pop r10
    pop r8
    test rax, rax
    jnz .chk_exp
    test r11, r11
    jz .attr_loop
    mov rdi, r10
    mov rsi, r11
    lea rdx, [rbp - CKS_TMP_NUM]
    call dec_to_i64
    test rax, rax
    jz .attr_loop
    mov dword [rbp - CKS_HAS_MAXAGE], 1
    mov r12, [rbp - CKS_TMP_NUM]
    cmp r12, 0
    jg .ma_pos
    mov dword [rbp - CKS_DEL_NOW], 1
    jmp .attr_loop
.ma_pos:
    call sys_now_unix_sec
    add rax, r12
    mov [rbp - CKS_EXPIRES], rax
    mov dword [rbp - CKS_DEL_NOW], 0
    jmp .attr_loop

.chk_exp:
    mov rdi, r8
    lea rsi, [rel ck_attr_expires]
    mov edx, 7
    push r10
    push r11
    call str_casecmp
    pop r11
    pop r10
    test rax, rax
    jnz .attr_loop
    cmp dword [rbp - CKS_HAS_MAXAGE], 0
    jne .attr_loop              ; Max-Age takes precedence over Expires
    test r11, r11
    jz .attr_loop
    mov rdi, r10
    mov rsi, r11
    call cookie_parse_http_date
    test rax, rax
    jz .attr_loop
    mov [rbp - CKS_EXPIRES], rax
    push rax
    call sys_now_unix_sec
    pop rcx
    cmp rcx, rax
    ja .attr_loop
    mov dword [rbp - CKS_DEL_NOW], 1
    jmp .attr_loop

.chk_a8:
    ; "HttpOnly" or "SameSite"
    mov rdi, r8
    lea rsi, [rel ck_attr_httponly]
    mov edx, 8
    push r8
    push r10
    push r11
    call str_casecmp
    pop r11
    pop r10
    pop r8
    test rax, rax
    jnz .chk_ss
    cmp dword [rbp - CKS_FROM_HTTP], 0
    je .attr_loop               ; JS cannot set HttpOnly
    or dword [rbp - CKS_FLAGS], CKF_HTTPONLY
    jmp .attr_loop
.chk_ss:
    mov rdi, r8
    lea rsi, [rel ck_attr_samesite]
    mov edx, 8
    push r10
    push r11
    call str_casecmp
    pop r11
    pop r10
    test rax, rax
    jnz .attr_loop
    cmp r11, 3
    jne .ss_chk6
    mov rdi, r10
    lea rsi, [rel ck_ss_lax]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jnz .attr_loop
    or dword [rbp - CKS_FLAGS], (1 << CKF_SS_SHIFT)
    jmp .attr_loop
.ss_chk6:
    cmp r11, 6
    jne .ss_chk4
    mov rdi, r10
    lea rsi, [rel ck_ss_strict]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .attr_loop
    or dword [rbp - CKS_FLAGS], (2 << CKF_SS_SHIFT)
    jmp .attr_loop
.ss_chk4:
    cmp r11, 4
    jne .attr_loop
    mov rdi, r10
    lea rsi, [rel ck_ss_none]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jnz .attr_loop
    or dword [rbp - CKS_FLAGS], (3 << CKF_SS_SHIFT)
    jmp .attr_loop

.attrs_done:
    lea rdi, [rel g_cookie_lock]
    call spin_lock

    ; Stack args for cookie_store_locked (6 qwords = 48B, keeps 16B align!)
    sub rsp, 48
    mov rax, [rbp - CKS_VAL_PTR]
    mov [rsp + 0], rax
    mov rax, [rbp - CKS_VAL_LEN]
    mov [rsp + 8], rax
    mov eax, [rbp - CKS_FLAGS]
    mov [rsp + 16], rax
    mov rax, [rbp - CKS_EXPIRES]
    mov [rsp + 24], rax
    mov eax, [rbp - CKS_DEL_NOW]
    mov [rsp + 32], rax
    mov eax, [rbp - CKS_FROM_HTTP]
    mov [rsp + 40], rax

    lea rdi, [rbp - CKS_DOM_BUF]
    mov esi, [rbp - CKS_DOM_LEN]
    lea rdx, [rbp - CKS_PATH_BUF]
    mov ecx, [rbp - CKS_PATH_LEN]
    mov r8, [rbp - CKS_NAME_PTR]
    mov r9d, [rbp - CKS_NAME_LEN]
    call cookie_store_locked
    add rsp, 48

    lea rdi, [rel g_cookie_lock]
    call spin_unlock

    ; Auto-persist to cookies.txt if initialized
    cmp dword [rel g_cookie_file_len], 0
    je .done
    call http_cookie_save

.done:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_fast:
    ret

; ----------------------------------------------------------------------------
; Internal: http_cookie_build_ex(rdi=host, esi=hlen, rdx=path_or_null, ecx=plen,
;                                r8d=flags(bit0=is_https, bit1=include_httponly),
;                                r9=out_buf, [rbp+16]=out_cap) -> rax = len
; ----------------------------------------------------------------------------
http_cookie_build_ex:
    xor eax, eax
    test rdi, rdi
    jz .ret_fast
    test esi, esi
    jz .ret_fast
    test r9, r9
    jz .ret_fast
    cmp dword [rsp + 8], 0      ; out_cap before push rbp
    jle .ret_fast

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    ; [0]=host, [8]=hlen, [16]=path, [24]=plen, [32]=flags, [40]=out_cap, [48]=now_sec
    mov [rsp + 0], rdi
    mov [rsp + 8], esi
    mov [rsp + 16], rdx
    mov [rsp + 24], ecx
    mov [rsp + 32], r8d
    mov eax, [rbp + 16]
    mov [rsp + 40], eax
    mov r12, r9                 ; out_buf
    xor r13d, r13d              ; pos = 0

    call sys_now_unix_sec
    mov [rsp + 48], rax

    lea rdi, [rel g_cookie_lock]
    call spin_lock

    lea rbx, [rel g_cookie_jar]
    xor r14d, r14d
.lp:
    cmp r14d, CK_MAX_ENTRIES
    jae .done
    mov rax, r14
    shl rax, 10
    lea r15, [rbx + rax]
    cmp dword [r15 + CK_USED], 0
    je .next

    ; Check expiry
    mov rax, [r15 + CK_EXPIRES]
    test rax, rax
    jz .chk_flags
    cmp rax, [rsp + 48]
    ja .chk_flags
    mov dword [r15 + CK_USED], 0    ; lazily expire
    jmp .next

.chk_flags:
    mov eax, [r15 + CK_FLAGS]
    ; Secure check: if cookie is Secure and request is not HTTPS -> skip (note: for JS include_httponly==0, allow or check?)
    test eax, CKF_SECURE
    jz .chk_ho
    test dword [rsp + 32], 1        ; is_https
    jz .next
.chk_ho:
    ; HttpOnly check: strictly hide from JS (bit1 == 0)!
    test eax, CKF_HTTPONLY
    jz .chk_dom
    test dword [rsp + 32], 2        ; include_httponly
    jz .next

.chk_dom:
    mov rdi, [rsp + 0]
    mov esi, [rsp + 8]
    lea rdx, [r15 + CK_DOM]
    mov ecx, [r15 + CK_DOM_LEN]
    mov r8d, [r15 + CK_FLAGS]
    and r8d, CKF_HOSTONLY
    call cookie_host_matches
    test eax, eax
    jz .next

    ; Path check (if path_or_null != 0)
    mov rdi, [rsp + 16]
    test rdi, rdi
    jz .emit_ck
    mov esi, [rsp + 24]
    lea rdx, [r15 + CK_PATH]
    mov ecx, [r15 + CK_PATH_LEN]
    call cookie_path_matches
    test eax, eax
    jz .next

.emit_ck:
    ; Need space for optional "; " + name + "=" + val
    mov eax, [r15 + CK_NAME_LEN]
    add eax, [r15 + CK_VAL_LEN]
    inc eax                     ; '='
    mov ecx, r13d
    test ecx, ecx
    jz .no_sep
    add ecx, 2
.no_sep:
    add ecx, eax
    cmp ecx, [rsp + 40]
    jae .done
    test r13d, r13d
    jz .cp_name
    mov byte [r12 + r13], ';'
    mov byte [r12 + r13 + 1], ' '
    add r13d, 2
.cp_name:
    lea rdi, [r12 + r13]
    lea rsi, [r15 + CK_NAME]
    mov edx, [r15 + CK_NAME_LEN]
    push rdx
    call mem_copy
    pop rdx
    add r13d, edx
    mov byte [r12 + r13], '='
    inc r13d
    mov edx, [r15 + CK_VAL_LEN]
    test edx, edx
    jz .next
    lea rdi, [r12 + r13]
    lea rsi, [r15 + CK_VAL]
    push rdx
    call mem_copy
    pop rdx
    add r13d, edx
.next:
    inc r14d
    jmp .lp

.done:
    lea rdi, [rel g_cookie_lock]
    call spin_unlock
    cmp r13d, [rsp + 40]
    jae .ret
    mov byte [r12 + r13], 0
.ret:
    mov eax, r13d
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_fast:
    ret

; ----------------------------------------------------------------------------
; http_cookie_get(rdi=host, esi=host_len, rdx=out_buf, ecx=out_cap) -> rax = len
; Public API for JS document.cookie: STRICTLY hides HttpOnly cookies!
; ----------------------------------------------------------------------------
http_cookie_get:
    push rbp
    mov rbp, rsp
    mov r9, rdx                 ; out_buf
    sub rsp, 16
    mov [rsp], rcx              ; out_cap
    xor edx, edx                ; path = NULL (any path for host)
    xor ecx, ecx
    mov r8d, 1                  ; bit0=1 (allow reading Secure in JS), bit1=0 (HIDE HttpOnly!)
    call http_cookie_build_ex
    add rsp, 16
    pop rbp
    ret

; http_cookie_get_path(rdi=host, rsi=host_len, rdx=path, rcx=path_len, r8=out_buf, r9=out_cap) -> rax=len
http_cookie_get_path:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov [rsp], r9               ; out_cap
    mov r9, r8                  ; out_buf
    mov r8d, 1                  ; bit0=1 (allow Secure), bit1=0 (HIDE HttpOnly!)
    call http_cookie_build_ex
    add rsp, 16
    pop rbp
    ret

; ----------------------------------------------------------------------------
; http_cookie_init(rdi=data_dir_cstr)
; Sets <data_dir>/cookies.txt path and loads existing non-expired cookies.
; ----------------------------------------------------------------------------
http_cookie_init:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 104                ; [0..63]=field ptrs/lens (8x8? use stack), [64]=buf, [72]=len, [80]=now, [88]=tmp

    test rdi, rdi
    jz .clear_path
    mov rbx, rdi
    call str_len
    test rax, rax
    jz .clear_path
    cmp rax, 490
    ja .clear_path
    ; Strip trailing '/'
.strip:
    cmp rax, 1
    jbe .build_path
    cmp byte [rbx + rax - 1], '/'
    jne .build_path
    dec rax
    jmp .strip

.build_path:
    mov r12, rax
    lea rdi, [rel g_cookie_file_path]
    mov rsi, rbx
    mov rdx, r12
    call mem_copy
    lea rdi, [rel g_cookie_file_path]
    add rdi, r12
    lea rsi, [rel ck_file_suffix]
    mov edx, 13                 ; "/cookies.txt\0"
    call mem_copy
    add r12d, 12
    mov [rel g_cookie_file_len], r12d

    ; Open cookies.txt for reading
    mov edi, AT_FDCWD
    lea rsi, [rel g_cookie_file_path]
    xor edx, edx                ; O_RDONLY
    xor ecx, ecx
    call sys_openat
    test rax, rax
    js .done
    mov r12d, eax               ; fd

    ; Allocate 128 KB temporary read buffer
    mov edi, 131072
    call mem_alloc_pages
    test rax, rax
    jz .close_fd
    mov [rsp + 64], rax
    mov r13, rax

    mov edi, r12d
    mov rsi, r13
    mov edx, 131071
    call sys_read_full
    mov r14, rax
    mov edi, r12d
    call sys_close
    test r14, r14
    jle .free_buf
    mov byte [r13 + r14], 0

    call sys_now_unix_sec
    mov [rsp + 80], rax

    lea rdi, [rel g_cookie_lock]
    call spin_lock

    ; Parse lines: domain\thostonly\tpath\tsecure\thttponly\texpires\tname\tvalue\n
    mov rbx, r13                ; p
    lea r15, [r13 + r14]        ; end
.line_lp:
    cmp rbx, r15
    jae .parse_done
    mov r12, rbx                ; line_start
.eol_lp:
    cmp rbx, r15
    jae .got_line
    cmp byte [rbx], 10
    je .got_line
    inc rbx
    jmp .eol_lp
.got_line:
    mov r13, rbx                ; line_end
    cmp rbx, r15
    jae .chk_cr
    inc rbx
.chk_cr:
    cmp r13, r12
    jbe .line_lp
    cmp byte [r13 - 1], 13
    jne .chk_comment
    dec r13
.chk_comment:
    cmp r13, r12
    jbe .line_lp
    cmp byte [r12], '#'
    je .line_lp

    ; Split 8 tab-separated fields: f0=dom, f1=hostonly, f2=path, f3=secure, f4=httponly, f5=exp, f6=name, f7=val
    ; Store ptrs at [rsp+0..56] (wait: only 8 ptrs needed, lengths derived from next-1!)
    xor ecx, ecx                ; field idx 0..7
    mov r8, r12                 ; cur
.f_lp:
    mov [rsp + rcx*8], r8
    cmp ecx, 7
    je .f_done
.f_tab:
    cmp r8, r13
    jae .line_lp                ; malformed (< 8 fields)
    cmp byte [r8], 9
    je .f_got_tab
    inc r8
    jmp .f_tab
.f_got_tab:
    mov byte [r8], 0            ; NUL-terminate field in-place!
    inc r8
    inc ecx
    jmp .f_lp
.f_done:
    mov byte [r13], 0           ; NUL-terminate value

    ; Parse expires (f5)
    mov rdi, [rsp + 40]
    call str_len
    mov rdi, [rsp + 40]
    mov rsi, rax
    lea rdx, [rsp + 88]
    call dec_to_i64
    mov rax, [rsp + 88]
    test rax, rax
    jz .exp_ok
    cmp rax, [rsp + 80]
    jbe .line_lp                ; already expired!
.exp_ok:
    mov r14, rax                ; expires

    ; Build flags from f1 (hostonly), f3 (secure), f4 (httponly)
    xor r10d, r10d
    mov rcx, [rsp + 8]
    cmp byte [rcx], '1'
    jne .fl_sec
    or r10d, CKF_HOSTONLY
.fl_sec:
    mov rcx, [rsp + 24]
    cmp byte [rcx], '1'
    jne .fl_ho
    or r10d, CKF_SECURE
.fl_ho:
    mov rcx, [rsp + 32]
    cmp byte [rcx], '1'
    jne .fl_done
    or r10d, CKF_HTTPONLY
.fl_done:
    ; Compute lengths into callee-saved/stack slots safely (never hold across call!)
    mov [rsp + 72], r10         ; save flags
    mov [rsp + 96], r14         ; save expires (preserve [rsp+80]=now_sec!)
    mov rdi, [rsp + 0]          ; dom
    call str_len
    mov r12, rax                ; r12 = dlen
    mov rdi, [rsp + 16]         ; path
    call str_len
    mov r13, rax                ; r13 = plen
    mov rdi, [rsp + 48]         ; name
    call str_len
    mov r14, rax                ; r14 = nlen
    mov rdi, [rsp + 56]         ; val
    call str_len                ; rax = vlen

    test r12, r12
    jz .line_lp
    test r14, r14
    jz .line_lp

    sub rsp, 48
    mov rcx, [rsp + 48 + 56]    ; val
    mov [rsp + 0], rcx
    mov [rsp + 8], rax          ; vlen
    mov rcx, [rsp + 48 + 72]    ; flags
    mov [rsp + 16], rcx
    mov rcx, [rsp + 48 + 96]    ; expires
    mov [rsp + 24], rcx
    mov qword [rsp + 32], 0     ; delete_now = 0
    mov qword [rsp + 40], 1     ; from_http = 1
    mov rdi, [rsp + 48 + 0]     ; dom
    mov rsi, r12                ; dlen
    mov rdx, [rsp + 48 + 16]    ; path
    mov rcx, r13                ; plen
    mov r8, [rsp + 48 + 48]     ; name
    mov r9, r14                 ; nlen
    call cookie_store_locked
    add rsp, 48
    jmp .line_lp

.parse_done:
    lea rdi, [rel g_cookie_lock]
    call spin_unlock
.free_buf:
    mov rdi, [rsp + 64]
    mov esi, 131072
    call mem_free_pages
    jmp .done
.close_fd:
    mov edi, r12d
    call sys_close
    jmp .done
.clear_path:
    mov dword [rel g_cookie_file_len], 0
.done:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ----------------------------------------------------------------------------
; http_cookie_save()
; Writes all active non-expired cookies to <data_dir>/cookies.txt.
; ----------------------------------------------------------------------------
http_cookie_save:
    cmp dword [rel g_cookie_file_len], 0
    je .ret_fast
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; [0]=buf, [8]=now, [16..47]=num_str

    mov edi, 131072
    call mem_alloc_pages
    test rax, rax
    jz .done
    mov [rsp + 0], rax
    mov r12, rax                ; out_buf
    xor r13, r13                ; pos = 0

    call sys_now_unix_sec
    mov [rsp + 8], rax

    ; Header line
    mov rdi, r12
    lea rsi, [rel ck_file_hdr]
    mov edx, ck_file_hdr_len
    call mem_copy
    mov r13d, ck_file_hdr_len

    lea rdi, [rel g_cookie_lock]
    call spin_lock

    lea rbx, [rel g_cookie_jar]
    xor r14d, r14d
.lp:
    cmp r14d, CK_MAX_ENTRIES
    jae .unlock
    mov rax, r14
    shl rax, 10
    lea r15, [rbx + rax]
    cmp dword [r15 + CK_USED], 0
    je .next
    mov rax, [r15 + CK_EXPIRES]
    test rax, rax
    jz .fmt
    cmp rax, [rsp + 8]
    jbe .next
.fmt:
    ; Ensure room (worst case line < 1050 bytes)
    lea rax, [r13 + 1100]
    cmp rax, 131072
    jae .unlock
    ; dom \t
    lea rdi, [r12 + r13]
    lea rsi, [r15 + CK_DOM]
    mov edx, [r15 + CK_DOM_LEN]
    push rdx
    call mem_copy
    pop rdx
    add r13, rdx
    mov byte [r12 + r13], 9
    inc r13
    ; hostonly ('1'/'0') \t
    mov al, '0'
    test dword [r15 + CK_FLAGS], CKF_HOSTONLY
    jz .ho_st
    mov al, '1'
.ho_st:
    mov [r12 + r13], al
    mov byte [r12 + r13 + 1], 9
    add r13, 2
    ; path \t
    lea rdi, [r12 + r13]
    lea rsi, [r15 + CK_PATH]
    mov edx, [r15 + CK_PATH_LEN]
    push rdx
    call mem_copy
    pop rdx
    add r13, rdx
    mov byte [r12 + r13], 9
    inc r13
    ; secure \t httponly \t
    mov al, '0'
    test dword [r15 + CK_FLAGS], CKF_SECURE
    jz .sc_st
    mov al, '1'
.sc_st:
    mov [r12 + r13], al
    mov byte [r12 + r13 + 1], 9
    mov al, '0'
    test dword [r15 + CK_FLAGS], CKF_HTTPONLY
    jz .ht_st
    mov al, '1'
.ht_st:
    mov [r12 + r13 + 2], al
    mov byte [r12 + r13 + 3], 9
    add r13, 4
    ; expires \t
    mov rdi, [r15 + CK_EXPIRES]
    lea rsi, [rsp + 16]
    call u64_to_dec
    lea rdi, [r12 + r13]
    lea rsi, [rsp + 16]
    mov rdx, rax
    push rax
    call mem_copy
    pop rax
    add r13, rax
    mov byte [r12 + r13], 9
    inc r13
    ; name \t val \n
    lea rdi, [r12 + r13]
    lea rsi, [r15 + CK_NAME]
    mov edx, [r15 + CK_NAME_LEN]
    push rdx
    call mem_copy
    pop rdx
    add r13, rdx
    mov byte [r12 + r13], 9
    inc r13
    mov edx, [r15 + CK_VAL_LEN]
    test edx, edx
    jz .nl
    lea rdi, [r12 + r13]
    lea rsi, [r15 + CK_VAL]
    push rdx
    call mem_copy
    pop rdx
    add r13, rdx
.nl:
    mov byte [r12 + r13], 10
    inc r13
.next:
    inc r14d
    jmp .lp

.unlock:
    lea rdi, [rel g_cookie_lock]
    call spin_unlock

    ; Write out_buf[0..r13) to cookies.txt
    mov edi, AT_FDCWD
    lea rsi, [rel g_cookie_file_path]
    mov edx, (O_WRONLY | O_CREAT | O_TRUNC)
    mov ecx, 0x1A4              ; 0644
    call sys_openat
    test rax, rax
    js .free_buf
    mov r14d, eax
    mov edi, r14d
    mov rsi, r12
    mov rdx, r13
    call sys_write_all
    mov edi, r14d
    call sys_close

.free_buf:
    mov rdi, [rsp + 0]
    mov esi, 131072
    call mem_free_pages
.done:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_fast:
    ret

; Internal: ck_json_esc(rdi=dst, rsi=pos, rdx=cap, rcx=src, r8d=slen) -> rax=new_pos
ck_json_esc:
    mov rax, rsi
    xor r9d, r9d
.lp:
    cmp r9d, r8d
    jae .done
    movzx r10d, byte [rcx + r9]
    cmp r10b, '"'
    je .esc
    cmp r10b, '\'
    je .esc
    cmp r10b, 0x20
    jb .skip
    lea r11, [rax + 1]
    cmp r11, rdx
    jae .done
    mov [rdi + rax], r10b
    inc rax
    jmp .skip
.esc:
    lea r11, [rax + 2]
    cmp r11, rdx
    jae .done
    mov byte [rdi + rax], '\'
    mov [rdi + rax + 1], r10b
    add rax, 2
.skip:
    inc r9d
    jmp .lp
.done:
    ret

; ----------------------------------------------------------------------------
; http_cookie_get_all_json(rdi=out_buf, esi=cap) -> eax = len
; Returns JSON array [{"name":...,"value":...,"domain":...,"path":...,"secure":...,"httpOnly":...}]
; ----------------------------------------------------------------------------
http_cookie_get_all_json:
    xor eax, eax
    test rdi, rdi
    jz .ret_fast
    cmp esi, 3
    jl .ret_fast
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [0]=cap, [8]=now, [16]=cnt

    mov r12, rdi                ; out_buf
    movsxd rax, esi
    dec rax                     ; reserve NUL
    mov [rsp + 0], rax
    mov qword [rsp + 16], 0
    call sys_now_unix_sec
    mov [rsp + 8], rax

    mov byte [r12], '['
    mov r13d, 1                 ; pos = 1

    lea rdi, [rel g_cookie_lock]
    call spin_lock

    lea rbx, [rel g_cookie_jar]
    xor r14d, r14d
.lp:
    cmp r14d, CK_MAX_ENTRIES
    jae .done
    mov rax, r14
    shl rax, 10
    lea r15, [rbx + rax]
    cmp dword [r15 + CK_USED], 0
    je .next
    mov rax, [r15 + CK_EXPIRES]
    test rax, rax
    jz .emit
    cmp rax, [rsp + 8]
    jbe .next
.emit:
    ; Check minimum headroom (~128B + fields)
    mov rax, [rsp + 0]
    sub rax, r13
    cmp rax, 64
    jb .done
    cmp qword [rsp + 16], 0
    je .no_comma
    mov byte [r12 + r13], ','
    inc r13
.no_comma:
    inc qword [rsp + 16]
    ; {"name":"
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel j_ck_name]
    mov ecx, 9
    mov r8, [rsp + 0]
    call buf_append
    mov rdi, r12
    mov rsi, rax
    mov rdx, [rsp + 0]
    lea rcx, [r15 + CK_NAME]
    mov r8d, [r15 + CK_NAME_LEN]
    call ck_json_esc
    ; ","value":"
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel j_ck_val]
    mov ecx, 11
    mov r8, [rsp + 0]
    call buf_append
    mov rdi, r12
    mov rsi, rax
    mov rdx, [rsp + 0]
    lea rcx, [r15 + CK_VAL]
    mov r8d, [r15 + CK_VAL_LEN]
    call ck_json_esc
    ; ","domain":"
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel j_ck_dom]
    mov ecx, 12
    mov r8, [rsp + 0]
    call buf_append
    mov rdi, r12
    mov rsi, rax
    mov rdx, [rsp + 0]
    lea rcx, [r15 + CK_DOM]
    mov r8d, [r15 + CK_DOM_LEN]
    call ck_json_esc
    ; ","path":"
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel j_ck_path]
    mov ecx, 10
    mov r8, [rsp + 0]
    call buf_append
    mov rdi, r12
    mov rsi, rax
    mov rdx, [rsp + 0]
    lea rcx, [r15 + CK_PATH]
    mov r8d, [r15 + CK_PATH_LEN]
    call ck_json_esc
    ; ","secure":
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel j_ck_sec]
    mov ecx, 11
    mov r8, [rsp + 0]
    call buf_append
    lea rdx, [rel j_false]
    mov ecx, 5
    test dword [r15 + CK_FLAGS], CKF_SECURE
    jz .sec_emit
    lea rdx, [rel j_true]
    mov ecx, 4
.sec_emit:
    mov rdi, r12
    mov rsi, rax
    mov r8, [rsp + 0]
    call buf_append
    ; ,"httpOnly":
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel j_ck_ho]
    mov ecx, 12
    mov r8, [rsp + 0]
    call buf_append
    lea rdx, [rel j_false]
    mov ecx, 5
    test dword [r15 + CK_FLAGS], CKF_HTTPONLY
    jz .ho_emit
    lea rdx, [rel j_true]
    mov ecx, 4
.ho_emit:
    mov rdi, r12
    mov rsi, rax
    mov r8, [rsp + 0]
    call buf_append
    mov r13, rax
    cmp r13, [rsp + 0]
    jae .done
    mov byte [r12 + r13], '}'
    inc r13
.next:
    inc r14d
    jmp .lp

.done:
    lea rdi, [rel g_cookie_lock]
    call spin_unlock
    cmp r13, [rsp + 0]
    jae .nul
    mov byte [r12 + r13], ']'
    inc r13
.nul:
    mov byte [r12 + r13], 0
    mov eax, r13d
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_fast:
    ret

; ----------------------------------------------------------------------------
; http_cookie_set_cdp(rdi=domain, rsi=path, rdx=name, rcx=val, r8d=flags) -> eax = 0 ok, -1 err
; flags: bit0=Secure, bit1=HttpOnly
; ----------------------------------------------------------------------------
http_cookie_set_cdp:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 168                ; [0..127]=dom_lc, [128]=path, [136]=name, [144]=val, [152]=flags, [160]=dlen

    test rdi, rdi
    jz .err
    test rdx, rdx
    jz .err
    mov rbx, rdi                ; domain
    cmp byte [rbx], '.'
    jne .dom_len
    inc rbx
.dom_len:
    mov [rsp + 128], rsi        ; path
    mov [rsp + 136], rdx        ; name
    mov [rsp + 144], rcx        ; val
    and r8d, (CKF_SECURE | CKF_HTTPONLY)
    mov [rsp + 152], r8d

    mov rdi, rbx
    call str_len
    test rax, rax
    jz .err
    cmp rax, 127
    jbe .dl_ok
    mov eax, 127
.dl_ok:
    mov [rsp + 160], eax
    xor ecx, ecx
.lc:
    cmp ecx, eax
    jae .lc_done
    movzx edx, byte [rbx + rcx]
    cmp dl, 'A'
    jb .lc_st
    cmp dl, 'Z'
    ja .lc_st
    add dl, 32
.lc_st:
    mov [rsp + rcx], dl
    inc ecx
    jmp .lc
.lc_done:
    mov byte [rsp + rax], 0

    mov r12, [rsp + 128]
    test r12, r12
    jz .use_sl
    cmp byte [r12], 0
    je .use_sl
    mov rdi, r12
    call str_len
    mov r13, rax
    jmp .get_nl
.use_sl:
    lea r12, [rel ck_slash]
    mov r13d, 1
.get_nl:
    mov rdi, [rsp + 136]
    call str_len
    test rax, rax
    jz .err
    mov r14, rax                ; nlen
    mov r15, [rsp + 144]
    xor eax, eax
    test r15, r15
    jz .go_store
    mov rdi, r15
    call str_len
.go_store:
    mov rbx, rax                ; vlen
    lea rdi, [rel g_cookie_lock]
    call spin_lock

    sub rsp, 48
    mov [rsp + 0], r15          ; val
    mov [rsp + 8], rbx          ; vlen
    mov eax, [rsp + 48 + 152]
    mov [rsp + 16], rax         ; flags
    mov qword [rsp + 24], 0     ; expires = 0 (session)
    mov qword [rsp + 32], 0     ; delete_now = 0
    mov qword [rsp + 40], 1     ; from_http = 1
    lea rdi, [rsp + 48]         ; dom_lc
    mov esi, [rsp + 48 + 160]   ; dlen
    mov rdx, r12                ; path
    mov rcx, r13                ; plen
    mov r8, [rsp + 48 + 136]    ; name
    mov r9, r14                 ; nlen
    call cookie_store_locked
    add rsp, 48

    lea rdi, [rel g_cookie_lock]
    call spin_unlock

    cmp dword [rel g_cookie_file_len], 0
    je .ok
    call http_cookie_save
.ok:
    xor eax, eax
    jmp .ret
.err:
    mov eax, -1
.ret:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ----------------------------------------------------------------------------
; http_cookie_delete_cdp(rdi=name, rsi=domain) -> eax = 0
; ----------------------------------------------------------------------------
http_cookie_delete_cdp:
    test rdi, rdi
    jz .ret_zero
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [0]=name, [8]=nlen, [16]=dlen

    mov [rsp + 0], rdi
    mov r12, rsi                ; domain (may be NULL)
    call str_len
    mov [rsp + 8], rax
    xor eax, eax
    test r12, r12
    jz .dlen_set
    cmp byte [r12], '.'
    jne .dlen_go
    inc r12
.dlen_go:
    mov rdi, r12
    call str_len
.dlen_set:
    mov [rsp + 16], rax

    lea rdi, [rel g_cookie_lock]
    call spin_lock

    lea rbx, [rel g_cookie_jar]
    xor r14d, r14d
.lp:
    cmp r14d, CK_MAX_ENTRIES
    jae .unlock
    mov rax, r14
    shl rax, 10
    lea r15, [rbx + rax]
    cmp dword [r15 + CK_USED], 0
    je .next
    mov eax, [rsp + 8]
    cmp [r15 + CK_NAME_LEN], eax
    jne .next
    ; Exact name match
    mov rdi, [rsp + 0]
    lea rsi, [r15 + CK_NAME]
    xor ecx, ecx
.nc:
    cmp ecx, eax
    jae .name_ok
    mov dl, [rdi + rcx]
    cmp dl, [rsi + rcx]
    jne .next
    inc ecx
    jmp .nc
.name_ok:
    mov ecx, [rsp + 16]
    test ecx, ecx
    jz .del_slot
    mov rdi, r12
    mov esi, ecx
    lea rdx, [r15 + CK_DOM]
    mov ecx, [r15 + CK_DOM_LEN]
    xor r8d, r8d
    call cookie_host_matches
    test eax, eax
    jz .next
.del_slot:
    mov dword [r15 + CK_USED], 0
.next:
    inc r14d
    jmp .lp

.unlock:
    lea rdi, [rel g_cookie_lock]
    call spin_unlock
    cmp dword [rel g_cookie_file_len], 0
    je .done
    call http_cookie_save
.done:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_zero:
    xor eax, eax
    ret

; ============================================================================
; Response Cleanup & Low-Level I/O / Timeout / Proxy Helpers
; ============================================================================

http_response_free:
    test rdi, rdi
    jz .done
    push rbx
    mov rbx, rdi
    mov rdi, [rbx + RESP_BODY_PTR]
    mov rsi, [rbx + RESP_BODY_CAP]
    test rdi, rdi
    jz .clear
    test rsi, rsi
    jz .clear
    call mem_free_pages
.clear:
    mov qword [rbx + RESP_BODY_PTR], 0
    mov qword [rbx + RESP_BODY_LEN], 0
    mov qword [rbx + RESP_BODY_CAP], 0
    pop rbx
.done:
    ret

; buf_append(rdi=dst, rsi=pos, rdx=src, rcx=len, r8=cap) -> rax=new_pos
; http_post_ctype_len() -> rax = length of g_http_post_ctype when it is a safe header value
; (1..200 bytes, no CR / LF), else 0. The pointer comes from page JS: never trust it. Uses rax, rcx, rdx only.
http_post_ctype_len:
    mov rax, [rel g_http_post_ctype]
    test rax, rax
    jz .ret
    xor ecx, ecx
.l:
    movzx edx, byte [rax + rcx]
    test dl, dl
    jz .end
    cmp dl, 10
    je .bad
    cmp dl, 13
    je .bad
    inc ecx
    cmp ecx, 200
    jbe .l
.bad:
    xor eax, eax
    ret
.end:
    mov eax, ecx                ; empty -> 0 -> default Content-Type
.ret:
    ret

buf_append:
    mov r9, r8
    sub r9, rsi
    cmp rcx, r9
    cmova rcx, r9
    test rcx, rcx
    jz .ret_pos
    push rsi
    push rcx
    add rdi, rsi
    mov rsi, rdx
    mov rdx, rcx
    call mem_copy
    pop rcx
    pop rsi
    add rsi, rcx
.ret_pos:
    mov rax, rsi
    ret

; http_send_all(rdi=fd, rsi=tls_or_null, rdx=buf, rcx=len) -> rax (0 ok, -1 err)
http_send_all:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    test r12, r12
    jnz .tls_loop
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r14
    call sys_write_all
    test rax, rax
    js .err
    xor eax, eax
    jmp .ret
.tls_loop:
    test r14, r14
    jz .ok
    mov rdi, r12
    mov rsi, r13
    mov rdx, r14
    call tls_write
    test rax, rax
    jle .err
    add r13, rax
    sub r14, rax
    jmp .tls_loop
.ok:
    xor eax, eax
    jmp .ret
.err:
    mov rax, -1
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; http_poll_read(edi=fd) -> eax = 0 ready, -1 timeout/err
; If g_timeout_ms == 0, returns 0 immediately.
http_poll_read:
    mov eax, [rel g_timeout_ms]
    test eax, eax
    jz .ok_fast
    push rbx
    sub rsp, 16                 ; pollfd (8B) + align
    mov ebx, eax
    mov [rsp + 0], edi          ; fd
    mov word [rsp + 4], POLLIN
    mov word [rsp + 6], 0
.retry:
    mov rdi, rsp
    mov esi, 1
    mov edx, ebx
    call sys_poll
    cmp rax, -EINTR
    je .retry
    test rax, rax
    jle .err
    xor eax, eax
    jmp .ret
.err:
    mov eax, -1
.ret:
    add rsp, 16
    pop rbx
    ret
.ok_fast:
    xor eax, eax
    ret

; http_read_exact_fd(edi=fd, rsi=buf, rdx=len) -> rax = 0 ok, -1 err
http_read_exact_fd:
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
    call http_poll_read
    test eax, eax
    js .err
    mov edi, ebx
    mov rsi, r12
    mov rdx, r13
    call sys_read
    cmp rax, -EINTR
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

; http_connect_tcp(edi=ipv4_netorder, esi=port_hostorder) -> eax = fd or -1
; Enables TCP_NODELAY and honors g_timeout_ms via O_NONBLOCK + sys_poll(POLLOUT).
http_connect_tcp:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 40                 ; [0..15]=sockaddr, [16..23]=pollfd, [24]=tmp_num, [28]=saved_fl
    mov r12d, edi               ; ipv4
    mov r13d, esi               ; port

    mov edi, AF_INET
    mov esi, SOCK_STREAM
    xor edx, edx
    call sys_socket
    test rax, rax
    js .fail
    mov ebx, eax                ; fd

    mov dword [rsp + 24], 1
    mov edi, ebx
    mov esi, IPPROTO_TCP
    mov edx, TCP_NODELAY
    lea rcx, [rsp + 24]
    mov r8d, 4
    call sys_setsockopt

    ; Non-blocking connect when g_timeout_ms > 0
    xor r14d, r14d              ; used_nonblock = 0
    cmp dword [rel g_timeout_ms], 0
    je .do_conn
    mov edi, ebx
    mov esi, F_GETFL
    xor edx, edx
    call sys_fcntl
    test rax, rax
    js .do_conn
    mov [rsp + 28], eax
    mov r14d, 1
    mov edi, ebx
    mov esi, F_SETFL
    mov edx, eax
    or edx, O_NONBLOCK
    call sys_fcntl

.do_conn:
    mov word [rsp + 0], AF_INET
    mov eax, r13d
    rol ax, 8                   ; htons(port)
    mov [rsp + 2], ax
    mov [rsp + 4], r12d
    mov qword [rsp + 8], 0

    mov edi, ebx
    mov rsi, rsp
    mov edx, 16
    call sys_connect
    test rax, rax
    jz .conn_ok
    test r14d, r14d
    jz .close_fail
    cmp rax, -EINPROGRESS
    je .poll_conn
    cmp rax, -EAGAIN
    jne .close_fail

.poll_conn:
    mov [rsp + 16], ebx
    mov word [rsp + 20], POLLOUT
    mov word [rsp + 22], 0
.poll_retry:
    lea rdi, [rsp + 16]
    mov esi, 1
    mov edx, [rel g_timeout_ms]
    call sys_poll
    cmp rax, -EINTR
    je .poll_retry
    test rax, rax
    jle .close_fail
    movzx eax, word [rsp + 22]
    test eax, (POLLERR | POLLHUP)
    jnz .close_fail

.conn_ok:
    test r14d, r14d
    jz .ret_fd
    mov edi, ebx
    mov esi, F_SETFL
    mov edx, [rsp + 28]
    call sys_fcntl
.ret_fd:
    mov eax, ebx
    jmp .ret
.close_fail:
    mov edi, ebx
    call sys_close
.fail:
    mov eax, -1
.ret:
    add rsp, 40
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Proxy Handshakes: HTTP CONNECT & RFC 1928/1929 SOCKS5 / SOCKS5H
; ----------------------------------------------------------------------------

; proxy_http_connect(edi=fd, rsi=url_struct) -> rax = 0 ok, -1 err
proxy_http_connect:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 1088               ; [0..1023]=io_buf, [1024..1055]=num_str, [1056]=tmp
    mov ebx, edi                ; fd
    mov r12, rsi                ; Url*

    mov r13, rsp                ; buf
    xor r14, r14                ; pos = 0

    ; "CONNECT " + host + ":" + port + " HTTP/1.1\r\nHost: " + host + ":" + port + "\r\n"
    mov rdi, r13
    xor esi, esi
    lea rdx, [rel str_connect]
    mov ecx, 8
    mov r8d, 1024
    call buf_append
    mov r14, rax

    mov rdi, r13
    mov rsi, r14
    lea rdx, [r12 + URL_HOST]
    mov ecx, [r12 + URL_HOST_LEN]
    mov r8d, 1024
    call buf_append
    mov r14, rax
    mov byte [r13 + r14], ':'
    inc r14
    mov edi, [r12 + URL_PORT]
    lea rsi, [rsp + 1024]
    call u64_to_dec
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rsp + 1024]
    mov rcx, rax
    mov r8d, 1024
    call buf_append
    mov r14, rax

    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel str_http11]
    mov ecx, str_http11_len
    mov r8d, 1024
    call buf_append
    mov r14, rax

    mov rdi, r13
    mov rsi, r14
    lea rdx, [r12 + URL_HOST]
    mov ecx, [r12 + URL_HOST_LEN]
    mov r8d, 1024
    call buf_append
    mov r14, rax
    mov byte [r13 + r14], ':'
    inc r14
    mov edi, [r12 + URL_PORT]
    lea rsi, [rsp + 1024]
    call u64_to_dec
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rsp + 1024]
    mov rcx, rax
    mov r8d, 1024
    call buf_append
    mov r14, rax

    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8d, 1024
    call buf_append
    mov r14, rax

    ; Optional Proxy-Authorization: Basic <b64>\r\n
    cmp dword [rel g_proxy_has_auth], 0
    je .end_conn_hdrs
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel str_proxy_auth_hdr]
    mov ecx, str_proxy_auth_len
    mov r8d, 1024
    call buf_append
    mov rdi, r13
    mov rsi, rax
    lea rdx, [rel g_proxy_auth_b64]
    mov ecx, [rel g_proxy_b64_len]
    mov r8d, 1024
    call buf_append
    mov rdi, r13
    mov rsi, rax
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8d, 1024
    call buf_append
    mov r14, rax

.end_conn_hdrs:
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8d, 1024
    call buf_append
    mov r14, rax

    mov edi, ebx
    xor esi, esi
    mov rdx, r13
    mov rcx, r14
    call http_send_all
    test rax, rax
    js .fail

    ; Read proxy response 1 byte at a time until "\r\n\r\n" (never over-read into TLS!)
    xor r14d, r14d
.rd_hdr:
    cmp r14d, 1023
    jae .fail
    mov edi, ebx
    lea rsi, [r13 + r14]
    mov edx, 1
    call http_read_exact_fd
    test rax, rax
    js .fail
    inc r14d
    cmp r14d, 4
    jb .rd_hdr
    cmp dword [r13 + r14 - 4], 0x0A0D0A0D  ; "\r\n\r\n"
    jne .rd_hdr

    ; Parse HTTP status code (must be 200)
    xor ecx, ecx
.sp_lp:
    cmp ecx, r14d
    jae .fail
    mov al, [r13 + rcx]
    cmp al, 10
    je .fail
    cmp al, ' '
    je .got_sp
    inc ecx
    jmp .sp_lp
.got_sp:
    inc ecx
    lea rdi, [r13 + rcx]
    mov esi, r14d
    sub esi, ecx
    lea rdx, [rsp + 1056]
    call dec_to_i64
    test rax, rax
    jz .fail
    cmp qword [rsp + 1056], 200
    jne .fail
    xor eax, eax
    jmp .ret
.fail:
    mov rax, -1
.ret:
    add rsp, 1088
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; proxy_socks5_handshake(edi=fd, rsi=url_struct, edx=is_socks5h) -> rax = 0 ok, -1 err
; Full RFC 1928 + RFC 1929 SOCKS5 / SOCKS5H client handshake.
proxy_socks5_handshake:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 304                ; [0..287]=pkt, [288]=ipv4
    mov ebx, edi                ; fd
    mov r12, rsi                ; Url*
    mov r13d, edx               ; is_socks5h

    ; 1. RFC 1928 Greeting
    mov byte [rsp + 0], 0x05    ; VER=5
    cmp dword [rel g_proxy_has_auth], 0
    jne .greet_auth
    mov byte [rsp + 1], 0x01    ; NMETHODS=1
    mov byte [rsp + 2], 0x00    ; NO AUTH
    mov ecx, 3
    jmp .send_greet
.greet_auth:
    mov byte [rsp + 1], 0x02    ; NMETHODS=2
    mov byte [rsp + 2], 0x00    ; NO AUTH
    mov byte [rsp + 3], 0x02    ; USER/PASS (RFC 1929)
    mov ecx, 4
.send_greet:
    mov edi, ebx
    xor esi, esi
    mov rdx, rsp
    call http_send_all
    test rax, rax
    js .fail

    ; Read 2-byte method selection [VER, METHOD]
    mov edi, ebx
    mov rsi, rsp
    mov edx, 2
    call http_read_exact_fd
    test rax, rax
    js .fail
    cmp byte [rsp + 0], 0x05
    jne .fail
    movzx eax, byte [rsp + 1]
    test eax, eax
    jz .do_connect              ; 0x00 = No auth required
    cmp eax, 0x02
    jne .fail                   ; unsupported / 0xFF rejected

    ; 2. RFC 1929 Username/Password sub-negotiation
    cmp dword [rel g_proxy_has_auth], 0
    je .fail
    mov byte [rsp + 0], 0x01    ; auth sub-negotiation VER=1
    mov r14d, [rel g_proxy_user_len]
    mov [rsp + 1], r14b
    lea rdi, [rsp + 2]
    lea rsi, [rel g_proxy_user]
    mov edx, r14d
    test edx, edx
    jz .auth_pass
    call mem_copy
.auth_pass:
    lea r8d, [r14d + 2]
    mov ecx, [rel g_proxy_pass_len]
    mov [rsp + r8], cl
    inc r8d
    lea rdi, [rsp + r8]
    lea rsi, [rel g_proxy_pass]
    mov edx, ecx
    push r8
    push rcx
    test edx, edx
    jz .auth_send
    call mem_copy
.auth_send:
    pop rcx
    pop r8
    add ecx, r8d                ; total auth packet len
    mov edi, ebx
    xor esi, esi
    mov rdx, rsp
    call http_send_all
    test rax, rax
    js .fail

    ; Read 2-byte auth reply [VER, STATUS]
    mov edi, ebx
    mov rsi, rsp
    mov edx, 2
    call http_read_exact_fd
    test rax, rax
    js .fail
    cmp byte [rsp + 1], 0x00    ; STATUS == 0x00 -> auth success
    jne .fail

.do_connect:
    ; 3. RFC 1928 CONNECT request
    mov byte [rsp + 0], 0x05    ; VER=5
    mov byte [rsp + 1], 0x01    ; CMD=CONNECT
    mov byte [rsp + 2], 0x00    ; RSV=0
    test r13d, r13d
    jnz .atyp_domain

    ; socks5:// -> resolve target locally, ATYP=0x01 (IPv4)
    lea rdi, [r12 + URL_HOST]
    mov esi, [r12 + URL_HOST_LEN]
    lea rdx, [rsp + 288]
    call dns_resolve_locked
    test rax, rax
    js .fail
    mov byte [rsp + 3], 0x01
    mov eax, [rsp + 288]
    mov [rsp + 4], eax
    mov eax, [r12 + URL_PORT]
    rol ax, 8
    mov [rsp + 8], ax
    mov ecx, 10
    jmp .send_conn

.atyp_domain:
    ; socks5h:// -> ATYP=0x03 (remote DNS domain)
    mov r14d, [r12 + URL_HOST_LEN]
    cmp r14d, 255
    ja .fail
    mov byte [rsp + 3], 0x03
    mov [rsp + 4], r14b
    lea rdi, [rsp + 5]
    lea rsi, [r12 + URL_HOST]
    mov edx, r14d
    call mem_copy
    mov eax, [r12 + URL_PORT]
    rol ax, 8
    mov [rsp + r14 + 5], ax
    lea ecx, [r14d + 7]

.send_conn:
    mov edi, ebx
    xor esi, esi
    mov rdx, rsp
    call http_send_all
    test rax, rax
    js .fail

    ; Read 4-byte reply header [VER, REP, RSV, ATYP]
    mov edi, ebx
    mov rsi, rsp
    mov edx, 4
    call http_read_exact_fd
    test rax, rax
    js .fail
    cmp byte [rsp + 0], 0x05
    jne .fail
    cmp byte [rsp + 1], 0x00    ; REP == 0x00 (succeeded)
    jne .fail

    ; Drain BND.ADDR + BND.PORT cleanly
    movzx eax, byte [rsp + 3]
    cmp eax, 0x01
    je .drain_v4
    cmp eax, 0x04
    je .drain_v6
    cmp eax, 0x03
    jne .fail
    ; Domain: read 1 byte len, then len + 2
    mov edi, ebx
    mov rsi, rsp
    mov edx, 1
    call http_read_exact_fd
    test rax, rax
    js .fail
    movzx edx, byte [rsp + 0]
    add edx, 2
    jmp .drain_go
.drain_v4:
    mov edx, 6
    jmp .drain_go
.drain_v6:
    mov edx, 18
.drain_go:
    mov edi, ebx
    mov rsi, rsp
    call http_read_exact_fd
    test rax, rax
    js .fail

    xor eax, eax
    jmp .ret
.fail:
    mov rax, -1
.ret:
    add rsp, 304
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Thread-Safe 6-Slot Multi-Origin Keep-Alive Connection Pool
; ============================================================================

; Internal: ka_close_slot_unlocked(rdi=slot_ptr)
; Closes H2, TLS, and TCP fd of a single slot and marks KAS_FREE.
ka_close_slot_unlocked:
    push rbx
    mov rbx, rdi
    cmp dword [rbx + KAS_STATE], KAS_FREE
    je .done
    mov dword [rbx + KAS_STATE], KAS_FREE
    cmp dword [rbx + KAS_IS_H2], 0
    je .chk_tls
    cmp dword [rbx + KAS_H2 + H2CONN_ACTIVE], 0
    je .chk_tls
    lea rdi, [rbx + KAS_H2]
    call h2_close_conn
.chk_tls:
    mov dword [rbx + KAS_IS_H2], 0
    cmp dword [rbx + KAS_SCHEME], SCHEME_HTTPS
    jne .close_fd
    cmp qword [rbx + KAS_TLS + TLS_IO_BUF], 0
    je .close_fd
    lea rdi, [rbx + KAS_TLS]
    call tls_close
.close_fd:
    mov edi, [rbx + KAS_FD]
    mov dword [rbx + KAS_FD], -1
    test edi, edi
    js .done
    call sys_close
.done:
    pop rbx
    ret

; Internal: ka_close_all() - closes all IDLE slots in g_ka_pool
ka_close_all:
    push rbx
    push r12
    sub rsp, 8
    lea rdi, [rel g_ka_lock]
    call spin_lock
    lea rbx, [rel g_ka_pool]
    xor r12d, r12d
.lp:
    cmp r12d, KA_POOL_SLOTS
    jae .unlock
    imul rax, r12, KAS_SIZE
    lea rdi, [rbx + rax]
    cmp dword [rdi + KAS_STATE], KAS_IDLE
    jne .next
    call ka_close_slot_unlocked
.next:
    inc r12d
    jmp .lp
.unlock:
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    add rsp, 8
    pop r12
    pop rbx
    ret

; Internal: ka_checkout_match(rdi=url_struct, esi=want_h2_only) -> rax = slot_idx (0..5) or -1
; If matched H1 slot: caller takes ownership (slot set KAS_FREE, caller copies fd+tls before unlock?
; Better: for H1, copy into caller's stack inside ka_checkout_h1_or_h2!)
;
; ka_checkout_any(rdi=url_struct, rsi=out_fd_ptr, rdx=out_tls_ptr) -> eax =
;   -1 = miss
;   0..5 = checked out H2 slot index (marked KAS_BUSY_H2, caller uses &g_ka_pool[idx])
;   0x100 = checked out H1 connection (copied into *out_fd_ptr and *out_tls_ptr)
ka_checkout_any:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                ; Url*
    mov r13, rsi                ; out_fd_ptr
    mov r14, rdx                ; out_tls_ptr

    lea rdi, [rel g_ka_lock]
    call spin_lock

    lea rbx, [rel g_ka_pool]
    xor r15d, r15d
.lp:
    cmp r15d, KA_POOL_SLOTS
    jae .miss
    imul rax, r15, KAS_SIZE
    lea rdi, [rbx + rax]
    cmp dword [rdi + KAS_STATE], KAS_IDLE
    jne .next
    mov eax, [r12 + URL_SCHEME]
    cmp eax, [rdi + KAS_SCHEME]
    jne .next
    mov eax, [r12 + URL_PORT]
    cmp eax, [rdi + KAS_PORT]
    jne .next
    ; Ensure 16B alignment when saving rdi across calls
    sub rsp, 8
    push rdi
    lea rdi, [rdi + KAS_HOST]
    mov esi, [rdi - KAS_HOST + KAS_HOST_LEN]
    lea rdx, [r12 + URL_HOST]
    mov ecx, [r12 + URL_HOST_LEN]
    call str_eq_ci
    pop rdi
    add rsp, 8
    test rax, rax
    jz .next

    ; Match! Is it H2 or H1?
    cmp dword [rdi + KAS_IS_H2], 1
    jne .take_h1
    cmp dword [rdi + KAS_H2 + H2CONN_ACTIVE], 1
    jne .next
    mov dword [rdi + KAS_STATE], KAS_BUSY_H2
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    mov eax, r15d               ; H2 slot idx (0..5)
    jmp .ret

.take_h1:
    mov dword [rdi + KAS_STATE], KAS_FREE
    mov eax, [rdi + KAS_FD]
    mov [r13], eax
    mov dword [rdi + KAS_FD], -1
    cmp dword [r12 + URL_SCHEME], SCHEME_HTTPS
    jne .h1_done
    sub rsp, 8
    push rdi
    mov rsi, rdi
    add rsi, KAS_TLS
    mov rdi, r14
    mov edx, TLS_SIZE
    call mem_copy
    pop rdi
    add rsp, 8
    mov qword [rdi + KAS_TLS + TLS_IO_BUF], 0
.h1_done:
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    mov eax, 0x100              ; H1 checkout marker
    jmp .ret

.next:
    inc r15d
    jmp .lp

.miss:
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    mov eax, -1
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: ka_alloc_slot_locked() -> rax = slot_idx (0..5) or -1 (if all BUSY_H2)
; Caller MUST hold g_ka_lock! Picks FREE slot or evicts oldest IDLE slot.
ka_alloc_slot_locked:
    push rbx
    push r12
    push r13
    lea rbx, [rel g_ka_pool]
    mov r12d, -1                ; best_idle_idx
    mov r13, -1                 ; oldest_stamp (u64 max)
    xor ecx, ecx
.lp:
    cmp ecx, KA_POOL_SLOTS
    jae .evict
    imul rax, rcx, KAS_SIZE
    lea rdi, [rbx + rax]
    mov eax, [rdi + KAS_STATE]
    cmp eax, KAS_FREE
    je .found_free
    cmp eax, KAS_IDLE
    jne .next
    mov rax, [rdi + KAS_STAMP]
    cmp rax, r13
    jae .next
    mov r13, rax
    mov r12d, ecx
.next:
    inc ecx
    jmp .lp
.found_free:
    mov eax, ecx
    jmp .ret
.evict:
    cmp r12d, -1
    je .none
    imul rax, r12, KAS_SIZE
    lea rdi, [rbx + rax]
    call ka_close_slot_unlocked
    mov eax, r12d
    jmp .ret
.none:
    mov eax, -1
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; Internal: ka_store_h1(rdi=url_struct, esi=fd, rdx=tls_ptr_or_null) -> eax = 0 stored, -1 full
ka_store_h1:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov r12, rdi                ; Url*
    mov r13d, esi               ; fd
    mov r14, rdx                ; tls_ptr

    lea rdi, [rel g_ka_lock]
    call spin_lock
    call ka_alloc_slot_locked
    test eax, eax
    js .full
    imul rbx, rax, KAS_SIZE
    lea rdx, [rel g_ka_pool]
    add rbx, rdx

    mov eax, [r12 + URL_SCHEME]
    mov [rbx + KAS_SCHEME], eax
    mov eax, [r12 + URL_PORT]
    mov [rbx + KAS_PORT], eax
    mov [rbx + KAS_FD], r13d
    mov dword [rbx + KAS_IS_H2], 0
    mov ecx, [r12 + URL_HOST_LEN]
    mov [rbx + KAS_HOST_LEN], ecx
    lea rdi, [rbx + KAS_HOST]
    lea rsi, [r12 + URL_HOST]
    mov edx, ecx
    call mem_copy
    test r14, r14
    jz .mark_idle
    lea rdi, [rbx + KAS_TLS]
    mov rsi, r14
    mov edx, TLS_SIZE
    call mem_copy
    mov qword [r14 + TLS_IO_BUF], 0
.mark_idle:
    inc qword [rel g_ka_stamp_ctr]
    mov rax, [rel g_ka_stamp_ctr]
    mov [rbx + KAS_STAMP], rax
    mov dword [rbx + KAS_STATE], KAS_IDLE
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    xor eax, eax
    jmp .ret
.full:
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    mov eax, -1
.ret:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: ka_install_h2(rdi=url_struct, esi=fd, rdx=tls_ptr) -> eax = slot_idx (0..5, BUSY_H2) or -1
ka_install_h2:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13d, esi
    mov r14, rdx

    lea rdi, [rel g_ka_lock]
    call spin_lock
    call ka_alloc_slot_locked
    test eax, eax
    js .full
    mov r15d, eax
    imul rbx, rax, KAS_SIZE
    lea rdx, [rel g_ka_pool]
    add rbx, rdx

    mov eax, [r12 + URL_SCHEME]
    mov [rbx + KAS_SCHEME], eax
    mov eax, [r12 + URL_PORT]
    mov [rbx + KAS_PORT], eax
    mov [rbx + KAS_FD], r13d
    mov dword [rbx + KAS_IS_H2], 1
    mov ecx, [r12 + URL_HOST_LEN]
    mov [rbx + KAS_HOST_LEN], ecx
    lea rdi, [rbx + KAS_HOST]
    lea rsi, [r12 + URL_HOST]
    mov edx, ecx
    call mem_copy
    lea rdi, [rbx + KAS_TLS]
    mov rsi, r14
    mov edx, TLS_SIZE
    call mem_copy
    mov qword [r14 + TLS_IO_BUF], 0
    mov dword [rbx + KAS_STATE], KAS_BUSY_H2
    lea rdi, [rel g_ka_lock]
    call spin_unlock

    ; Initialize H2 outside lock (we own KAS_BUSY_H2 exclusively!)
    lea rdi, [rbx + KAS_H2]
    lea rsi, [rbx + KAS_TLS]
    call h2_init_conn
    test rax, rax
    jns .ok
    ; Init failed -> release slot
    mov edi, r15d
    xor esi, esi                ; force close
    call ka_release_h2
    mov eax, -1
    jmp .ret
.ok:
    mov eax, r15d
    jmp .ret
.full:
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    mov eax, -1
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: ka_release_h2(edi=slot_idx, esi=keep_alive)
ka_release_h2:
    push rbx
    push r12
    sub rsp, 8
    mov ebx, edi
    mov r12d, esi
    lea rdi, [rel g_ka_lock]
    call spin_lock
    imul rax, rbx, KAS_SIZE
    lea rdi, [rel g_ka_pool]
    add rdi, rax
    test r12d, r12d
    jz .close
    cmp dword [rdi + KAS_H2 + H2CONN_ACTIVE], 1
    jne .close
    inc qword [rel g_ka_stamp_ctr]
    mov rax, [rel g_ka_stamp_ctr]
    mov [rdi + KAS_STAMP], rax
    mov dword [rdi + KAS_STATE], KAS_IDLE
    jmp .unlock
.close:
    call ka_close_slot_unlocked
.unlock:
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    add rsp, 8
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal helper: chunked_is_complete(rdi=body_ptr, rsi=body_len) -> rax
; ----------------------------------------------------------------------------
chunked_is_complete:
    mov r8, rdi
    lea r9, [rdi + rsi]
.chunk_loop:
    cmp r8, r9
    jae .incomplete
    mov r10, r8
.find_lf:
    cmp r10, r9
    jae .incomplete
    cmp byte [r10], 10
    je .got_lf
    inc r10
    jmp .find_lf
.got_lf:
    mov rdx, r8
.skip_ws:
    cmp rdx, r10
    jae .incomplete
    movzx eax, byte [rdx]
    cmp al, ' '
    je .ws_next
    cmp al, 9
    je .ws_next
    jmp .parse_hex
.ws_next:
    inc rdx
    jmp .skip_ws
.parse_hex:
    xor ecx, ecx
    xor r11d, r11d
.hex_loop:
    cmp rdx, r10
    jae .hex_done
    movzx eax, byte [rdx]
    cmp al, '0'
    jb .hex_done
    cmp al, '9'
    jbe .hex_dig
    cmp al, 'a'
    jb .hex_upper
    cmp al, 'f'
    ja .hex_done
    sub eax, 'a' - 10
    jmp .hex_acc
.hex_upper:
    cmp al, 'A'
    jb .hex_done
    cmp al, 'F'
    ja .hex_done
    sub eax, 'A' - 10
    jmp .hex_acc
.hex_dig:
    sub eax, '0'
.hex_acc:
    shl rcx, 4
    or rcx, rax
    cmp rcx, HTTP_MAX_CAP
    ja .incomplete
    inc r11d
    inc rdx
    jmp .hex_loop
.hex_done:
    test r11d, r11d
    jz .incomplete
    lea r8, [r10 + 1]
    test rcx, rcx
    jz .trailer_loop
    mov rax, r9
    sub rax, r8
    cmp rax, rcx
    jbe .incomplete
    add r8, rcx
    cmp byte [r8], 13
    jne .chk_lf
    inc r8
    cmp r8, r9
    jae .incomplete
    cmp byte [r8], 10
    jne .incomplete
    inc r8
    jmp .chunk_loop
.chk_lf:
    cmp byte [r8], 10
    jne .incomplete
    inc r8
    jmp .chunk_loop
.trailer_loop:
    cmp r8, r9
    jae .incomplete
    movzx eax, byte [r8]
    cmp al, 10
    je .done_lf
    cmp al, 13
    je .chk_done_crlf
.tr_scan:
    inc r8
    cmp r8, r9
    jae .incomplete
    cmp byte [r8], 10
    jne .tr_scan
    inc r8
    jmp .trailer_loop
.chk_done_crlf:
    lea rax, [r8 + 1]
    cmp rax, r9
    jae .incomplete
    cmp byte [rax], 10
    jne .incomplete
    lea r8, [rax + 1]
    jmp .complete
.done_lf:
    inc r8
.complete:
    mov rax, r8
    sub rax, rdi
    ret
.incomplete:
    xor eax, eax
    ret

; ============================================================================
; http_fetch(rdi=url_str, rsi=url_len, rdx=method, rcx=post_body, r8=post_len, r9=out_resp_ptr) -> rax
; Returns 0 on success, -1 on error, -2 if blocked by MV3 DNR.
; Thread-safe: all per-request state is on stack; shared pools/caches are locked.
; ============================================================================
%define H_START_US      48      ; qword
%define H_METHOD        56      ; qword
%define H_POST_BODY     64      ; qword
%define H_POST_LEN      72      ; qword
%define H_RESP          80      ; qword
%define H_CUR_URL_LEN   88      ; qword
%define H_REDIR_CNT     96      ; dword
%define H_FD            100     ; dword
%define H_USED_TLS      104     ; dword
%define H_IPV4          108     ; dword
%define H_STATUS        112     ; dword
%define H_IS_CHUNKED    116     ; dword
%define H_CONTENT_ENC   120     ; dword
%define H_HAS_CLEN      124     ; dword
%define H_FLAGS         128     ; dword
%define H_CLEN          136     ; qword
%define H_LOC_OFF       144     ; qword
%define H_LOC_LEN       152     ; qword
%define H_BUF_PTR       160     ; qword
%define H_BUF_CAP       168     ; qword
%define H_BUF_LEN       176     ; qword
%define H_HDR_END       184     ; qword
%define H_BODY_OFF      192     ; qword
%define H_DEC_LEN       200     ; qword
%define H_TMP_NUM       208     ; qword
%define H_WIRE_LEN      216     ; qword
%define H_DNS_US        220     ; dword
%define H_TLS_US        224     ; dword
%define H_CERT_OK       228     ; dword
%define H_USED_PQ       232     ; dword
%define H_H2_SLOT       236     ; dword (-1 if none)
%define H_DNS_T0        248     ; qword
%define H_H2REQ         296     ; 48 bytes
%define H_NUM_STR       328     ; 32 bytes
%define H_TLS           776     ; 448 bytes (TLS_SIZE)
%define H_URL_STRUCT    1864    ; 1088 bytes (URL_SIZE)
%define H_CUR_URL       2888    ; 1024 bytes
%define H_NEXT_URL      3912    ; 1024 bytes
%define H_REQ_BUF       8008    ; 4096 bytes (also used for stat_buf in file://)
%define H_BR_PTR        8016    ; qword
%define H_BR_CAP        8024    ; qword
%define H_USED_BR       8028    ; dword
%define H_CACHE_STALE   8032    ; dword
%define H_CACHE_MAXAGE  8036    ; dword
%define H_CACHE_ETAG_LEN 8040   ; dword
%define H_RESP_ETAG_LEN 8044    ; dword
%define H_PROXY_MODE    8048    ; dword (snapshot of g_proxy_type)
%define H_CACHE_ETAG    8304    ; 256 bytes
%define H_RESP_ETAG     8560    ; 256 bytes
%define H_FRAME         8520    ; 40 + 8520 = 8560 (divisible by 16)

http_fetch:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, H_FRAME

    mov r12, rdi
    mov r13, rsi
    mov [rbp - H_METHOD], rdx
    mov [rbp - H_POST_BODY], rcx
    mov [rbp - H_POST_LEN], r8
    mov [rbp - H_RESP], r9
    mov dword [rbp - H_REDIR_CNT], 0
    mov dword [rbp - H_FD], -1
    mov dword [rbp - H_H2_SLOT], -1
    mov dword [rbp - H_USED_TLS], 0
    mov dword [rbp - H_DNS_US], 0
    mov dword [rbp - H_TLS_US], 0
    mov dword [rbp - H_CERT_OK], 0
    mov dword [rbp - H_USED_PQ], 0
    mov qword [rbp - H_WIRE_LEN], 0
    mov qword [rbp - H_BUF_PTR], 0
    mov qword [rbp - H_BUF_CAP], 0

    test r12, r12
    jz .fail
    test r13, r13
    jz .fail
    test r9, r9
    jz .fail

    mov rdi, r9
    mov esi, RESP_SIZE
    call mem_zero

    call sys_now_us
    mov [rbp - H_START_US], rax

    cmp r13, URL_MAX_LEN - 1
    jb .u_ok
    mov r13, URL_MAX_LEN - 1
.u_ok:
    lea rdi, [rbp - H_CUR_URL]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    lea rdi, [rbp - H_CUR_URL]
    mov byte [rdi + r13], 0
    mov [rbp - H_CUR_URL_LEN], r13

.fetch_loop:
    mov dword [rbp - H_FD], -1
    mov dword [rbp - H_H2_SLOT], -1
    mov dword [rbp - H_USED_TLS], 0
    mov qword [rbp - H_BUF_PTR], 0
    mov qword [rbp - H_BUF_CAP], 0

    ; Chrome Manifest V3 declarativeNetRequest filter
    call ext_get_loaded_count
    test eax, eax
    jz .mv3_allow
    sub rsp, URL_MAX_LEN
    lea rdi, [rbp - H_CUR_URL]
    mov rsi, [rbp - H_CUR_URL_LEN]
    mov edx, 5
    mov rcx, rsp
    mov r8d, URL_MAX_LEN
    call ext_check_request
    cmp eax, 1
    je .mv3_blocked
    cmp eax, 2
    jne .mv3_allow_pop
    mov rdi, rsp
    call str_len
    cmp rax, URL_MAX_LEN - 1
    jb .mv3_rlen_ok
    mov rax, URL_MAX_LEN - 1
.mv3_rlen_ok:
    mov [rbp - H_CUR_URL_LEN], rax
    lea rdi, [rbp - H_CUR_URL]
    mov rsi, rsp
    mov rdx, rax
    push rax
    call mem_copy
    pop rax
    lea rdi, [rbp - H_CUR_URL]
    mov byte [rdi + rax], 0
.mv3_allow_pop:
    add rsp, URL_MAX_LEN
    jmp .mv3_allow
.mv3_blocked:
    add rsp, URL_MAX_LEN
    mov r9, [rbp - H_RESP]
    mov dword [r9 + RESP_STATUS], 0
    mov dword [r9 + RESP_CERT_VERIFIED], 4
    mov rax, [rbp - H_CUR_URL_LEN]
    mov [r9 + RESP_FINAL_URL_LEN], eax
    lea rdi, [r9 + RESP_FINAL_URL]
    lea rsi, [rbp - H_CUR_URL]
    mov rdx, rax
    call mem_copy
    mov rax, -2
    jmp .ret
.mv3_allow:

    lea rdi, [rbp - H_CUR_URL]
    mov rsi, [rbp - H_CUR_URL_LEN]
    lea rdx, [rbp - H_URL_STRUCT]
    call url_parse
    test rax, rax
    js .fail

    lea rbx, [rbp - H_URL_STRUCT]
    mov eax, [rbx + URL_SCHEME]
    cmp eax, SCHEME_FILE
    je .handle_file
    cmp eax, SCHEME_HTTP
    je .handle_net
    cmp eax, SCHEME_HTTPS
    je .handle_net
    jmp .fail

; ----------------------------------------------------------------------------
; file:// handler
; ----------------------------------------------------------------------------
.handle_file:
    mov edi, AT_FDCWD
    lea rsi, [rbx + URL_PATH]
    xor edx, edx
    xor ecx, ecx
    call sys_openat
    test rax, rax
    js .fail
    mov r12d, eax

    mov edi, r12d
    lea rsi, [rbp - H_REQ_BUF]
    call sys_fstat
    test rax, rax
    js .file_close_fail
    mov r13, [rbp - H_REQ_BUF + STAT_ST_SIZE]
    test r13, r13
    js .file_close_fail
    cmp r13, HTTP_MAX_CAP
    ja .file_close_fail

    lea r14, [r13 + 1]
    add r14, 4095
    and r14, ~4095
    mov rdi, r14
    call mem_alloc_pages
    test rax, rax
    jz .file_close_fail
    mov r15, rax

    test r13, r13
    jz .file_read_done
    mov edi, r12d
    mov rsi, r15
    mov rdx, r13
    call sys_read_full
    test rax, rax
    js .file_free_fail
    mov r13, rax
.file_read_done:
    mov edi, r12d
    call sys_close
    mov byte [r15 + r13], 0

    mov r12, [rbp - H_RESP]
    mov dword [r12 + RESP_STATUS], 200
    mov [r12 + RESP_RAW_WIRE_LEN], r13
    mov [r12 + RESP_BODY_PTR], r15
    mov [r12 + RESP_BODY_LEN], r13
    mov [r12 + RESP_BODY_CAP], r14

    mov rcx, [rbp - H_CUR_URL_LEN]
    lea rdi, [r12 + RESP_FINAL_URL]
    lea rsi, [rbp - H_CUR_URL]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov byte [r12 + RESP_FINAL_URL + rcx], 0
    mov [r12 + RESP_FINAL_URL_LEN], ecx

    mov eax, [rbx + URL_PATH_LEN]
    cmp eax, 4
    jb .file_html
    lea rdi, [rbx + URL_PATH]
    add rdi, rax
    sub rdi, 4
    lea rsi, [rel ext_png]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jnz .file_html
    lea rdi, [r12 + RESP_CTYPE]
    lea rsi, [rel ctype_png]
    mov edx, 9
    call mem_copy
    mov byte [r12 + RESP_CTYPE + 9], 0
    mov dword [r12 + RESP_CTYPE_LEN], 9
    jmp .file_done
.file_html:
    lea rdi, [r12 + RESP_CTYPE]
    lea rsi, [rel ctype_html]
    mov edx, 9
    call mem_copy
    mov byte [r12 + RESP_CTYPE + 9], 0
    mov dword [r12 + RESP_CTYPE_LEN], 9
.file_done:
    call sys_now_us
    sub rax, [rbp - H_START_US]
    mov [r12 + RESP_ELAPSED_US], rax
    xor eax, eax
    jmp .ret

.file_free_fail:
    mov rdi, r15
    mov rsi, r14
    call mem_free_pages
.file_close_fail:
    mov edi, r12d
    call sys_close
    jmp .fail

; ----------------------------------------------------------------------------
; http:// and https:// handler
; ----------------------------------------------------------------------------
.handle_net:
    mov dword [rbp - H_FLAGS], 0
    mov dword [rbp - H_USED_BR], 0
    mov dword [rbp - H_CACHE_STALE], 0
    mov dword [rbp - H_CACHE_MAXAGE], 300
    mov dword [rbp - H_CACHE_ETAG_LEN], 0
    mov dword [rbp - H_RESP_ETAG_LEN], 0
    mov byte [rbp - H_CACHE_ETAG], 0
    mov byte [rbp - H_RESP_ETAG], 0
    mov eax, [rel g_proxy_type]
    mov [rbp - H_PROXY_MODE], eax

    ; Persistent disk cache lookup for GET (skip if custom headers, custom UA, or proxy set)
    cmp qword [rbp - H_METHOD], HTTP_GET
    jne .chk_h3_pref
    cmp dword [rel g_custom_hdr_count], 0
    jne .chk_h3_pref
    cmp dword [rel g_proxy_type], 0
    jne .chk_h3_pref
    cmp dword [rel g_custom_ua_len], 0
    jne .chk_h3_pref
    lea rdi, [rbp - H_CUR_URL]
    mov esi, [rbp - H_CUR_URL_LEN]
    mov rdx, [rbp - H_RESP]
    lea rcx, [rbp - H_CACHE_ETAG]
    mov r8d, 256
    call storage_cache_lookup
    cmp eax, 1
    jne .chk_cache_stale
    mov r15, [rbp - H_RESP]
    call sys_now_us
    sub rax, [rbp - H_START_US]
    mov [r15 + RESP_ELAPSED_US], rax
    xor eax, eax
    jmp .ret
.chk_cache_stale:
    cmp eax, 2
    jne .chk_h3_pref
    mov dword [rbp - H_CACHE_STALE], 1
    lea rdi, [rbp - H_CACHE_ETAG]
    call str_len
    mov [rbp - H_CACHE_ETAG_LEN], eax
    test eax, eax
    jnz .connect_try

.chk_h3_pref:
    ; Disable UDP QUIC/H3 whenever a proxy, custom header, custom UA, timeout, or parallel worker is active!
    cmp dword [rbp - H_PROXY_MODE], PROXY_NONE
    jne .connect_try
    cmp dword [rel g_custom_hdr_count], 0
    jne .connect_try
    cmp dword [rel g_custom_ua_len], 0
    jne .connect_try
    cmp dword [rel g_timeout_ms], 0
    jne .connect_try
    cmp dword [rel g_parallel_active], 0
    jne .connect_try

    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .connect_try
    cmp dword [rbx + URL_PORT], 443
    jne .connect_try
    mov eax, [rel g_prefer_h3]
    test eax, eax
    jz .connect_try
    cmp eax, 2
    jae .try_h3
    lea rdi, [rbx + URL_HOST]
    mov esi, [rbx + URL_HOST_LEN]
    lea rdx, [rel str_loopback]
    mov ecx, 9
    call str_eq_ci
    test rax, rax
    jnz .connect_try
    lea rdi, [rbx + URL_HOST]
    mov esi, [rbx + URL_HOST_LEN]
    lea rdx, [rel str_localhost]
    mov ecx, 9
    call str_eq_ci
    test rax, rax
    jnz .connect_try

.try_h3:
    lea rdi, [rbp - H_CUR_URL]
    mov esi, [rbp - H_METHOD]
    mov rdx, [rbp - H_POST_BODY]
    mov rcx, [rbp - H_POST_LEN]
    mov r8,  [rbp - H_RESP]
    mov r9d, [rel g_tls_insecure]
    call h3_fetch
    test rax, rax
    jns .h3_ok
    mov rdi, [rbp - H_RESP]
    call http_response_free
    mov rdi, [rbp - H_RESP]
    mov esi, RESP_SIZE
    call mem_zero
    jmp .connect_try

.h3_ok:
    mov r15, [rbp - H_RESP]
    mov eax, [r15 + RESP_STATUS]
    cmp eax, 301
    je .h3_is_redir
    cmp eax, 302
    je .h3_is_redir
    cmp eax, 303
    je .h3_is_redir
    cmp eax, 307
    je .h3_is_redir
    cmp eax, 308
    jne .h3_finish
.h3_is_redir:
    cmp dword [r15 + RESP_FINAL_URL_LEN], 0
    je .h3_finish
    cmp dword [rbp - H_REDIR_CNT], HTTP_MAX_REDIR
    jae .h3_finish
    jmp .h2_is_redir

.h3_finish:
    mov rcx, [rbp - H_CUR_URL_LEN]
    lea rdi, [r15 + RESP_FINAL_URL]
    lea rsi, [rbp - H_CUR_URL]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov byte [r15 + RESP_FINAL_URL + rcx], 0
    mov [r15 + RESP_FINAL_URL_LEN], ecx
    call sys_now_us
    sub rax, [rbp - H_START_US]
    mov [r15 + RESP_ELAPSED_US], rax
    cmp qword [rbp - H_METHOD], HTTP_GET
    jne .h3_ret_ok
    cmp dword [r15 + RESP_STATUS], 200
    jne .h3_ret_ok
    lea rdi, [rel g_storage_lock]
    call spin_lock
    lea rdi, [rbp - H_CUR_URL]
    mov esi, [rbp - H_CUR_URL_LEN]
    mov rdx, [r15 + RESP_BODY_PTR]
    mov rcx, [r15 + RESP_BODY_LEN]
    xor r8d, r8d
    mov r9d, 300
    call storage_cache_store
    lea rdi, [rel g_storage_lock]
    call spin_unlock
.h3_ret_ok:
    xor eax, eax
    jmp .ret

.connect_try:
    lea rbx, [rbp - H_URL_STRUCT]
    mov dword [rbp - H_FD], -1
    mov dword [rbp - H_H2_SLOT], -1
    mov dword [rbp - H_USED_TLS], 0
    mov dword [rbp - H_TLS_US], 0
    mov dword [rbp - H_CERT_OK], 0
    mov dword [rbp - H_USED_PQ], 0
    and byte [rbp - H_FLAGS], HFL_RETRY_DONE

    ; 0. Try thread-safe keep-alive pool (only when no proxy configured & not retrying)
    cmp dword [rbp - H_PROXY_MODE], PROXY_NONE
    jne .do_fresh_connect
    test byte [rbp - H_FLAGS], HFL_RETRY_DONE
    jnz .do_fresh_connect

    mov rdi, rbx
    lea rsi, [rbp - H_FD]
    lea rdx, [rbp - H_TLS]
    call ka_checkout_any
    cmp eax, -1
    je .do_fresh_connect
    cmp eax, 0x100
    je .ka_h1_hit

    ; Checked out H2 pool slot (eax = 0..5, marked BUSY_H2)
    mov [rbp - H_H2_SLOT], eax
    imul rcx, rax, KAS_SIZE
    lea rdx, [rel g_ka_pool]
    add rdx, rcx
    or byte [rbp - H_FLAGS], HFL_REUSED
    mov dword [rbp - H_USED_TLS], 1
    mov eax, [rdx + KAS_TLS + TLS_CERT_VERIFIED]
    mov [rbp - H_CERT_OK], eax
    mov eax, [rdx + KAS_TLS + TLS_USED_PQ]
    mov [rbp - H_USED_PQ], eax
    mov eax, [rdx + KAS_TLS + TLS_HS_US]
    mov [rbp - H_TLS_US], eax
    jmp .do_h2_fetch

.ka_h1_hit:
    or byte [rbp - H_FLAGS], HFL_REUSED
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .build_req
    mov dword [rbp - H_USED_TLS], 1
    mov eax, [rbp - H_TLS + TLS_CERT_VERIFIED]
    mov [rbp - H_CERT_OK], eax
    mov eax, [rbp - H_TLS + TLS_USED_PQ]
    mov [rbp - H_USED_PQ], eax
    mov eax, [rbp - H_TLS + TLS_HS_US]
    mov [rbp - H_TLS_US], eax
    jmp .build_req

.do_fresh_connect:
    ; Check proxy mode!
    mov eax, [rbp - H_PROXY_MODE]
    cmp eax, PROXY_NONE
    jne .connect_via_proxy

    ; Direct TCP connection: DNS + connect
    call sys_now_us
    mov [rbp - H_DNS_T0], rax
    lea rdi, [rbx + URL_HOST]
    mov esi, [rbx + URL_HOST_LEN]
    lea rdx, [rbp - H_IPV4]
    call dns_resolve_locked
    test rax, rax
    js .fail
    call sys_now_us
    sub rax, [rbp - H_DNS_T0]
    add [rbp - H_DNS_US], eax

    mov edi, [rbp - H_IPV4]
    mov esi, [rbx + URL_PORT]
    call http_connect_tcp
    test eax, eax
    js .fail
    mov [rbp - H_FD], eax
    jmp .after_tcp_connect

.connect_via_proxy:
    ; Resolve proxy host & connect TCP to proxy
    call sys_now_us
    mov [rbp - H_DNS_T0], rax
    lea rdi, [rel g_proxy_host]
    mov esi, [rel g_proxy_host_len]
    lea rdx, [rbp - H_IPV4]
    call dns_resolve_locked
    test rax, rax
    js .fail
    call sys_now_us
    sub rax, [rbp - H_DNS_T0]
    add [rbp - H_DNS_US], eax

    mov edi, [rbp - H_IPV4]
    mov esi, [rel g_proxy_port]
    call http_connect_tcp
    test eax, eax
    js .fail
    mov [rbp - H_FD], eax

    mov eax, [rbp - H_PROXY_MODE]
    cmp eax, PROXY_HTTP
    je .px_http
    ; SOCKS5 or SOCKS5H
    mov edi, [rbp - H_FD]
    mov rsi, rbx
    xor edx, edx
    cmp eax, PROXY_SOCKS5H
    sete dl
    call proxy_socks5_handshake
    test rax, rax
    js .cleanup_fail
    jmp .after_tcp_connect

.px_http:
    ; For HTTPS over HTTP proxy, establish CONNECT tunnel; for plain HTTP, skip CONNECT and use absolute-URI!
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .build_req
    mov edi, [rbp - H_FD]
    mov rsi, rbx
    call proxy_http_connect
    test rax, rax
    js .cleanup_fail

.after_tcp_connect:
    ; If HTTPS, perform fail-closed TLS 1.3 + X.509 handshake (with target hostname SNI!)
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .build_req
    lea rdi, [rbp - H_TLS]
    mov esi, TLS_SIZE
    call mem_zero
    lea rdi, [rbp - H_TLS]
    mov esi, [rbp - H_FD]
    lea rdx, [rbx + URL_HOST]
    mov ecx, [rbx + URL_HOST_LEN]
    call tls_connect
    test rax, rax
    js .cleanup_fail
    mov dword [rbp - H_USED_TLS], 1
    mov eax, [rbp - H_TLS + TLS_CERT_VERIFIED]
    mov [rbp - H_CERT_OK], eax
    mov eax, [rbp - H_TLS + TLS_USED_PQ]
    mov [rbp - H_USED_PQ], eax
    mov eax, [rbp - H_TLS + TLS_HS_US]
    mov [rbp - H_TLS_US], eax

    ; Check ALPN: if h2 (1) and not revalidating stale cache ETag, install H2 in pool
    cmp dword [rbp - H_CACHE_ETAG_LEN], 0
    jne .build_req
    cmp dword [rbp - H_TLS + TLS_ALPN_PROTO], 1
    jne .build_req

    mov rdi, rbx
    mov esi, [rbp - H_FD]
    lea rdx, [rbp - H_TLS]
    call ka_install_h2
    test eax, eax
    js .cleanup_fail
    mov [rbp - H_H2_SLOT], eax
    mov dword [rbp - H_FD], -1  ; pool slot owns fd + tls now

; ----------------------------------------------------------------------------
; HTTP/2 single-request execution
; ----------------------------------------------------------------------------
.do_h2_fetch:
    lea rbx, [rbp - H_URL_STRUCT]
    lea r12, [rbp - H_H2REQ]
    lea rax, [rbx + URL_PATH]
    mov [r12 + H2REQ_PATH_PTR], rax
    mov eax, [rbx + URL_PATH_LEN]
    mov [r12 + H2REQ_PATH_LEN], eax
    mov eax, [rbp - H_METHOD]
    mov [r12 + H2REQ_METHOD], eax
    mov rax, [rbp - H_POST_BODY]
    mov [r12 + H2REQ_BODY_PTR], rax
    mov rax, [rbp - H_POST_LEN]
    mov [r12 + H2REQ_BODY_LEN], rax
    mov rax, [rbp - H_RESP]
    mov [r12 + H2REQ_RESP_PTR], rax
    mov dword [r12 + H2REQ_STREAM_ID], 0
    mov dword [r12 + H2REQ_DONE], 0

    mov eax, [rbp - H_H2_SLOT]
    imul rcx, rax, KAS_SIZE
    lea rdi, [rel g_ka_pool]
    add rdi, rcx
    add rdi, KAS_H2
    lea rsi, [rbx + URL_HOST]
    mov edx, [rbx + URL_HOST_LEN]
    mov rcx, r12
    mov r8d, 1
    call h2_fetch_multi
    mov r13, rax

    ; Release H2 slot back to IDLE (unless proxy active or GOAWAY/error)
    mov edi, [rbp - H_H2_SLOT]
    mov dword [rbp - H_H2_SLOT], -1
    xor esi, esi
    test r13, r13
    js .h2_rel
    cmp dword [rbp - H_PROXY_MODE], PROXY_NONE
    jne .h2_rel
    mov esi, 1
.h2_rel:
    call ka_release_h2

    test r13, r13
    jns .h2_chk_redir
    mov al, [rbp - H_FLAGS]
    and al, (HFL_REUSED | HFL_RETRY_DONE)
    cmp al, HFL_REUSED
    jne .fail
    mov dword [rbp - H_FLAGS], HFL_RETRY_DONE
    jmp .connect_try

.h2_chk_redir:
    mov r15, [rbp - H_RESP]
    mov eax, [r15 + RESP_STATUS]
    cmp eax, 301
    je .h2_is_redir
    cmp eax, 302
    je .h2_is_redir
    cmp eax, 303
    je .h2_is_redir
    cmp eax, 307
    je .h2_is_redir
    cmp eax, 308
    jne .h2_finish
.h2_is_redir:
    cmp dword [r15 + RESP_FINAL_URL_LEN], 0
    je .h2_finish
    cmp dword [rbp - H_REDIR_CNT], HTTP_MAX_REDIR
    jae .h2_finish

    lea rdi, [rbp - H_URL_STRUCT]
    lea rsi, [r15 + RESP_FINAL_URL]
    mov edx, [r15 + RESP_FINAL_URL_LEN]
    lea rcx, [rbp - H_NEXT_URL]
    mov r8d, URL_MAX_LEN
    call url_resolve
    mov r14, rax

    lea rdi, [rbp - H_CUR_URL]
    lea rsi, [rbp - H_NEXT_URL]
    mov rdx, r14
    call mem_copy
    lea rdi, [rbp - H_CUR_URL]
    mov byte [rdi + r14], 0
    mov [rbp - H_CUR_URL_LEN], r14

    mov eax, [r15 + RESP_STATUS]
    cmp eax, 303
    ja .h2_redir_go
    mov qword [rbp - H_METHOD], HTTP_GET
    mov qword [rbp - H_POST_BODY], 0
    mov qword [rbp - H_POST_LEN], 0
.h2_redir_go:
    mov rdi, r15
    call http_response_free
    inc dword [rbp - H_REDIR_CNT]
    jmp .fetch_loop

.h2_finish:
    mov eax, [rbp - H_USED_PQ]
    mov [r15 + RESP_USED_PQ], eax
    mov eax, [rbp - H_DNS_US]
    mov [r15 + RESP_DNS_US], eax
    mov rcx, [rbp - H_CUR_URL_LEN]
    lea rdi, [r15 + RESP_FINAL_URL]
    lea rsi, [rbp - H_CUR_URL]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov byte [r15 + RESP_FINAL_URL + rcx], 0
    mov [r15 + RESP_FINAL_URL_LEN], ecx
    call sys_now_us
    sub rax, [rbp - H_START_US]
    mov [r15 + RESP_ELAPSED_US], rax
    cmp qword [rbp - H_METHOD], HTTP_GET
    jne .h2_ret_ok
    cmp dword [r15 + RESP_STATUS], 200
    jne .h2_ret_ok
    lea rdi, [rel g_storage_lock]
    call spin_lock
    lea rdi, [rbp - H_CUR_URL]
    mov esi, [rbp - H_CUR_URL_LEN]
    mov rdx, [r15 + RESP_BODY_PTR]
    mov rcx, [r15 + RESP_BODY_LEN]
    xor r8d, r8d
    mov r9d, 300
    call storage_cache_store
    lea rdi, [rel g_storage_lock]
    call spin_unlock
.h2_ret_ok:
    xor eax, eax
    jmp .ret

; ----------------------------------------------------------------------------
; 4. Build HTTP/1.1 request headers into H_REQ_BUF (4096 bytes)
; ----------------------------------------------------------------------------
.build_req:
    lea r12, [rbp - H_REQ_BUF]
    xor r13, r13
    mov r14d, 4096

    cmp qword [rbp - H_METHOD], HTTP_POST
    je .m_post
    lea rdx, [rel str_get]
    mov ecx, 4
    jmp .m_emit
.m_post:
    lea rdx, [rel str_post]
    mov ecx, 5
.m_emit:
    mov rdi, r12
    mov rsi, r13
    mov r8, r14
    call buf_append
    mov r13, rax

    ; If plain HTTP via HTTP proxy, emit absolute-URI: "http://host[:port]" before path!
    cmp dword [rbp - H_PROXY_MODE], PROXY_HTTP
    jne .emit_path
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTP
    jne .emit_path
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_http_pre]
    mov ecx, 7
    mov r8, r14
    call buf_append
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rbx + URL_HOST]
    mov ecx, [rbx + URL_HOST_LEN]
    mov r8, r14
    call buf_append
    mov r13, rax
    mov eax, [rbx + URL_PORT]
    cmp eax, 80
    je .emit_path
    mov byte [r12 + r13], ':'
    inc r13
    mov edi, eax
    lea rsi, [rbp - H_NUM_STR]
    call u64_to_dec
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rbp - H_NUM_STR]
    mov rcx, rax
    mov r8, r14
    call buf_append
    mov r13, rax

.emit_path:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rbx + URL_PATH]
    mov ecx, [rbx + URL_PATH_LEN]
    mov r8, r14
    call buf_append
    mov r13, rax

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_http11]
    mov ecx, str_http11_len
    mov r8, r14
    call buf_append
    mov r13, rax

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rbx + URL_HOST]
    mov ecx, [rbx + URL_HOST_LEN]
    mov r8, r14
    call buf_append
    mov r13, rax

    mov eax, [rbx + URL_PORT]
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .chk_p80
    cmp eax, 443
    je .std_hdrs
    jmp .emit_port
.chk_p80:
    cmp eax, 80
    je .std_hdrs
.emit_port:
    cmp r13, r14
    jae .std_hdrs
    mov byte [r12 + r13], ':'
    inc r13
    mov edi, eax
    lea rsi, [rbp - H_NUM_STR]
    call u64_to_dec
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rbp - H_NUM_STR]
    mov rcx, rax
    mov r8, r14
    call buf_append
    mov r13, rax

.std_hdrs:
    ; Emit User-Agent (unless overridden by a custom "User-Agent:" header)
    xor r15d, r15d              ; has_custom_ua_hdr = 0
    xor ecx, ecx
.chk_ua_ov:
    cmp ecx, [rel g_custom_hdr_count]
    jae .emit_ua_hdr
    mov rax, rcx
    shl rax, 8
    lea rdi, [rel g_custom_hdrs]
    add rdi, rax
    cmp dword [rdi + CHDR_LEN], 11
    jb .chk_ua_n
    push rcx
    add rdi, CHDR_STR
    lea rsi, [rel hdr_ua_prefix]
    mov edx, 11
    call str_casecmp
    pop rcx
    test rax, rax
    jnz .chk_ua_n
    mov r15d, 1
    jmp .emit_ua_hdr
.chk_ua_n:
    inc ecx
    jmp .chk_ua_ov

.emit_ua_hdr:
    test r15d, r15d
    jnz .emit_std_rest
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_ua_hdr]
    mov ecx, str_ua_hdr_len
    mov r8, r14
    call buf_append
    mov r13, rax
    lea rdx, [rel str_default_ua]
    mov ecx, str_default_ua_len
    cmp dword [rel g_custom_ua_len], 0
    je .ua_cp
    lea rdx, [rel g_custom_ua]
    mov ecx, [rel g_custom_ua_len]
.ua_cp:
    mov rdi, r12
    mov rsi, r13
    mov r8, r14
    call buf_append
    mov r13, rax

.emit_std_rest:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_std_hdrs_rest]
    mov ecx, str_std_hdrs_rest_len
    mov r8, r14
    call buf_append
    mov r13, rax

    ; If plain HTTP via HTTP proxy with auth, emit Proxy-Authorization: Basic <b64>\r\n
    cmp dword [rbp - H_PROXY_MODE], PROXY_HTTP
    jne .emit_custom_hdrs
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTP
    jne .emit_custom_hdrs
    cmp dword [rel g_proxy_has_auth], 0
    je .emit_custom_hdrs
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_proxy_auth_hdr]
    mov ecx, str_proxy_auth_len
    mov r8, r14
    call buf_append
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel g_proxy_auth_b64]
    mov ecx, [rel g_proxy_b64_len]
    mov r8, r14
    call buf_append
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8, r14
    call buf_append
    mov r13, rax

.emit_custom_hdrs:
    xor r15d, r15d
.ch_lp:
    cmp r15d, [rel g_custom_hdr_count]
    jae .emit_cookies
    mov rax, r15
    shl rax, 8
    lea rdx, [rel g_custom_hdrs]
    add rdx, rax
    mov ecx, [rdx + CHDR_LEN]
    add rdx, CHDR_STR
    mov rdi, r12
    mov rsi, r13
    mov r8, r14
    call buf_append
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8, r14
    call buf_append
    mov r13, rax
    inc r15d
    jmp .ch_lp

.emit_cookies:
    ; RFC 6265 Cookie: header (includes HttpOnly, checks Domain/Path/Secure/Expires)
    mov rax, r14
    sub rax, r13
    cmp rax, 32
    jbe .chk_post_h1
    sub rax, 16
    cmp rax, 1024
    jbe .ck_cap_ok
    mov eax, 1024
.ck_cap_ok:
    sub rsp, 16
    mov [rsp], rax              ; out_cap
    lea rdi, [rbx + URL_HOST]
    mov esi, [rbx + URL_HOST_LEN]
    lea rdx, [rbx + URL_PATH]
    mov ecx, [rbx + URL_PATH_LEN]
    mov r8d, 2                  ; bit1=1 (include HttpOnly!)
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .ck_no_s
    or r8d, 1                   ; bit0=1 (is_https)
.ck_no_s:
    lea r9, [r12 + r13 + 8]
    call http_cookie_build_ex
    add rsp, 16
    test rax, rax
    jz .chk_post_h1
    push rax
    lea rdi, [r12 + r13]
    lea rsi, [rel str_cookie_hdr]
    mov edx, 8
    call mem_copy
    pop rax
    lea r13, [r13 + rax + 8]
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8, r14
    call buf_append
    mov r13, rax

.chk_post_h1:
    cmp dword [rbp - H_CACHE_STALE], 0
    je .chk_post_hdrs
    mov ecx, [rbp - H_CACHE_ETAG_LEN]
    test ecx, ecx
    jz .chk_post_hdrs
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_inm_hdr]
    mov ecx, 15
    mov r8, r14
    call buf_append
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rbp - H_CACHE_ETAG]
    mov ecx, [rbp - H_CACHE_ETAG_LEN]
    mov r8, r14
    call buf_append
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8, r14
    call buf_append
    mov r13, rax

.chk_post_hdrs:
    cmp qword [rbp - H_METHOD], HTTP_POST
    jne .end_hdrs
    call http_post_ctype_len
    test rax, rax
    jnz .post_ctype_custom
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_post_hdrs]
    mov ecx, str_post_hdrs_len
    mov r8, r14
    call buf_append
    mov r13, rax
    jmp .post_ctype_done
.post_ctype_custom:             ; Content-Type chosen by the caller (fetch / XHR)
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_ct_name]
    mov ecx, str_ct_name_len
    mov r8, r14
    call buf_append
    mov r13, rax
    mov rdi, [rel g_http_post_ctype]
    call str_len
    mov rcx, rax
    mov rdi, r12
    mov rsi, r13
    mov rdx, [rel g_http_post_ctype]
    mov r8, r14
    call buf_append
    mov r13, rax
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_cl_after_ct]
    mov ecx, str_cl_after_ct_len
    mov r8, r14
    call buf_append
    mov r13, rax
.post_ctype_done:

    mov rdi, [rbp - H_POST_LEN]
    lea rsi, [rbp - H_NUM_STR]
    call u64_to_dec
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rbp - H_NUM_STR]
    mov rcx, rax
    mov r8, r14
    call buf_append
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8, r14
    call buf_append
    mov r13, rax

.end_hdrs:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel str_crlf]
    mov ecx, 2
    mov r8, r14
    call buf_append
    mov r13, rax

    ; 5. Send request headers (+ POST body if any)
    mov edi, [rbp - H_FD]
    xor esi, esi
    cmp dword [rbp - H_USED_TLS], 0
    je .send_hdrs
    lea rsi, [rbp - H_TLS]
.send_hdrs:
    mov rdx, r12
    mov rcx, r13
    call http_send_all
    test rax, rax
    js .maybe_stale_retry

    cmp qword [rbp - H_METHOD], HTTP_POST
    jne .recv_init
    mov rcx, [rbp - H_POST_LEN]
    test rcx, rcx
    jz .recv_init
    mov rdx, [rbp - H_POST_BODY]
    test rdx, rdx
    jz .recv_init
    mov edi, [rbp - H_FD]
    xor esi, esi
    cmp dword [rbp - H_USED_TLS], 0
    je .send_post
    lea rsi, [rbp - H_TLS]
.send_post:
    call http_send_all
    test rax, rax
    js .maybe_stale_retry

    ; 6. Read HTTP response with timeout & incremental keep-alive framing
.recv_init:
    mov edi, HTTP_INIT_CAP
    call mem_alloc_pages
    test rax, rax
    jz .cleanup_fail
    mov [rbp - H_BUF_PTR], rax
    mov qword [rbp - H_BUF_CAP], HTTP_INIT_CAP
    mov qword [rbp - H_BUF_LEN], 0
    and byte [rbp - H_FLAGS], (HFL_REUSED | HFL_RETRY_DONE)
    mov dword [rbp - H_IS_CHUNKED], 0
    mov dword [rbp - H_CONTENT_ENC], 0
    mov dword [rbp - H_HAS_CLEN], 0
    mov qword [rbp - H_CLEN], 0
    mov qword [rbp - H_LOC_OFF], 0
    mov qword [rbp - H_LOC_LEN], 0
    mov rax, [rbp - H_RESP]
    mov dword [rax + RESP_CTYPE_LEN], 0
    mov byte [rax + RESP_CTYPE], 0

.recv_loop:
    ; Enforce overall request timeout if g_timeout_ms > 0
    mov eax, [rel g_timeout_ms]
    test eax, eax
    jz .no_tot_to
    push rax
    call sys_now_us
    pop rcx
    sub rax, [rbp - H_START_US]
    imul rcx, 1000
    cmp rax, rcx
    jae .cleanup_fail
.no_tot_to:

    mov r12, [rbp - H_BUF_PTR]
    mov r13, [rbp - H_BUF_CAP]
    mov r14, [rbp - H_BUF_LEN]

    mov rax, r13
    sub rax, r14
    cmp rax, 16384
    jae .do_read
    cmp r13, HTTP_MAX_CAP
    jae .do_read
    lea r15, [r13 * 2]
    cmp r15, HTTP_MAX_CAP
    jbe .grow_alloc
    mov r15, HTTP_MAX_CAP
.grow_alloc:
    mov rdi, r15
    call mem_alloc_pages
    test rax, rax
    jz .do_read
    push rax
    mov rdi, rax
    mov rsi, r12
    mov rdx, r14
    call mem_copy
    mov rdi, r12
    mov rsi, r13
    call mem_free_pages
    pop rax
    mov r12, rax
    mov r13, r15
    mov [rbp - H_BUF_PTR], r12
    mov [rbp - H_BUF_CAP], r13

.do_read:
    mov rdx, r13
    sub rdx, r14
    dec rdx
    jle .recv_done
    cmp dword [rbp - H_USED_TLS], 0
    jne .read_tls
    ; Poll before blocking read when timeout set
    mov edi, [rbp - H_FD]
    call http_poll_read
    test eax, eax
    js .cleanup_fail
    lea rsi, [r12 + r14]
    mov rdx, r13
    sub rdx, r14
    dec rdx
.read_tcp:
    mov edi, [rbp - H_FD]
    call sys_read
    cmp rax, -EINTR
    je .read_tcp
    jmp .read_chk
.read_tls:
    cmp dword [rbp - H_TLS + TLS_PT_LEN], 0
    jne .read_tls_go
    mov edi, [rbp - H_FD]
    call http_poll_read
    test eax, eax
    js .cleanup_fail
.read_tls_go:
    lea rdi, [rbp - H_TLS]
    lea rsi, [r12 + r14]
    mov rdx, r13
    sub rdx, r14
    dec rdx
    call tls_read
.read_chk:
    test rax, rax
    jg .read_add
    test r14, r14
    jz .maybe_stale_retry
    or byte [rbp - H_FLAGS], HFL_CONN_CLOSE
    jmp .recv_done

.read_add:
    add r14, rax
    mov [rbp - H_BUF_LEN], r14

    test byte [rbp - H_FLAGS], HFL_HDRS_PARSED
    jnz .chk_body_complete

    mov rdi, r12
    mov rsi, r14
    lea rdx, [rel str_crlf2]
    mov ecx, 4
    call str_find_substr
    test rax, rax
    jns .found_crlf2
    mov rdi, r12
    mov rsi, r14
    lea rdx, [rel str_lf2]
    mov ecx, 2
    call str_find_substr
    test rax, rax
    js .recv_loop
    mov [rbp - H_HDR_END], rax
    add rax, 2
    mov [rbp - H_BODY_OFF], rax
    jmp .parse_status
.found_crlf2:
    mov [rbp - H_HDR_END], rax
    add rax, 4
    mov [rbp - H_BODY_OFF], rax

.parse_status:
    mov r14, [rbp - H_HDR_END]
    cmp r14, 8
    jb .find_sp_init
    mov rdi, r12
    lea rsi, [rel str_http10]
    mov edx, 8
    call str_casecmp
    test rax, rax
    jnz .find_sp_init
    or byte [rbp - H_FLAGS], HFL_CONN_CLOSE
.find_sp_init:
    xor rcx, rcx
.find_sp:
    cmp rcx, r14
    jae .cleanup_fail
    movzx eax, byte [r12 + rcx]
    cmp al, 10
    je .cleanup_fail
    cmp al, ' '
    je .got_sp
    inc rcx
    jmp .find_sp
.got_sp:
    inc rcx
    lea rdi, [r12 + rcx]
    mov rsi, r14
    sub rsi, rcx
    lea rdx, [rbp - H_TMP_NUM]
    call dec_to_i64
    mov eax, [rbp - H_TMP_NUM]
    mov [rbp - H_STATUS], eax

    xor r15, r15
.skip_first_line:
    cmp r15, r14
    jae .hdrs_done_parse
    cmp byte [r12 + r15], 10
    je .hdr_line_start
    inc r15
    jmp .skip_first_line
.hdr_line_start:
    inc r15

.hdr_loop:
    cmp r15, r14
    jae .hdrs_done_parse
    mov r8, r15
.hdr_eol:
    cmp r15, r14
    jae .hdr_got_eol
    cmp byte [r12 + r15], 10
    je .hdr_got_eol
    inc r15
    jmp .hdr_eol
.hdr_got_eol:
    mov r9, r15
    cmp r15, r14
    jae .hdr_strip_cr
    inc r15
.hdr_strip_cr:
    cmp r9, r8
    jbe .hdr_loop
    cmp byte [r12 + r9 - 1], 13
    jne .hdr_find_colon
    dec r9
.hdr_find_colon:
    mov r10, r8
.colon_lp:
    cmp r10, r9
    jae .hdr_loop
    cmp byte [r12 + r10], ':'
    je .got_colon
    inc r10
    jmp .colon_lp
.got_colon:
    mov r11, r10
    sub r11, r8
    inc r10
.val_tl:
    cmp r10, r9
    jae .val_tr
    movzx eax, byte [r12 + r10]
    cmp al, ' '
    je .val_tl_inc
    cmp al, 9
    je .val_tl_inc
    jmp .val_tr
.val_tl_inc:
    inc r10
    jmp .val_tl
.val_tr:
    cmp r9, r10
    jbe .val_ready
    movzx eax, byte [r12 + r9 - 1]
    cmp al, ' '
    je .val_tr_dec
    cmp al, 9
    je .val_tr_dec
    jmp .val_ready
.val_tr_dec:
    dec r9
    jmp .val_tr
.val_ready:
    sub r9, r10
    lea r10, [r12 + r10]
    lea r8, [r12 + r8]

    cmp r11, 8
    jne .chk_ctype
    mov rdi, r8
    lea rsi, [rel hdr_location]
    mov edx, 8
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .hdr_loop
    mov rax, r10
    sub rax, r12
    mov [rbp - H_LOC_OFF], rax
    mov [rbp - H_LOC_LEN], r9
    jmp .hdr_loop

.chk_ctype:
    cmp r11, 12
    jne .chk_clen
    mov rdi, r8
    lea rsi, [rel hdr_ctype]
    mov edx, 12
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .hdr_loop
    mov rax, [rbp - H_RESP]
    cmp r9, CTYPE_MAX_LEN - 1
    jb .ct_len_ok
    mov r9, CTYPE_MAX_LEN - 1
.ct_len_ok:
    lea rdi, [rax + RESP_CTYPE]
    mov rsi, r10
    mov rdx, r9
    push rax
    push r9
    call mem_copy
    pop r9
    pop rax
    mov byte [rax + RESP_CTYPE + r9], 0
    mov [rax + RESP_CTYPE_LEN], r9d
    jmp .hdr_loop

.chk_clen:
    cmp r11, 14
    jne .chk_te
    mov rdi, r8
    lea rsi, [rel hdr_clen]
    mov edx, 14
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .hdr_loop
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rbp - H_TMP_NUM]
    call dec_to_i64
    test rax, rax
    jz .hdr_loop
    mov rax, [rbp - H_TMP_NUM]
    test rax, rax
    js .hdr_loop
    mov [rbp - H_CLEN], rax
    mov dword [rbp - H_HAS_CLEN], 1
    jmp .hdr_loop

.chk_te:
    cmp r11, 17
    jne .chk_ce
    mov rdi, r8
    lea rsi, [rel hdr_te]
    mov edx, 17
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .hdr_loop
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rel tok_chunked]
    mov ecx, 7
    call str_find_substr_ci
    test rax, rax
    js .hdr_loop
    mov dword [rbp - H_IS_CHUNKED], 1
    jmp .hdr_loop

.chk_ce:
    cmp r11, 16
    jne .chk_conn
    mov rdi, r8
    lea rsi, [rel hdr_ce]
    mov edx, 16
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .hdr_loop
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rel tok_br]
    mov ecx, 2
    push r9
    push r10
    call str_find_substr_ci
    pop r10
    pop r9
    test rax, rax
    js .chk_gzip
    mov dword [rbp - H_CONTENT_ENC], 3
    jmp .hdr_loop
.chk_gzip:
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rel tok_gzip]
    mov ecx, 4
    push r9
    push r10
    call str_find_substr_ci
    pop r10
    pop r9
    test rax, rax
    js .chk_deflate
    mov dword [rbp - H_CONTENT_ENC], 1
    jmp .hdr_loop
.chk_deflate:
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rel tok_deflate]
    mov ecx, 7
    call str_find_substr_ci
    test rax, rax
    js .hdr_loop
    mov dword [rbp - H_CONTENT_ENC], 2
    jmp .hdr_loop

.chk_conn:
    cmp r11, 10
    jne .chk_etag
    mov rdi, r8
    lea rsi, [rel hdr_conn]
    mov edx, 10
    push r8
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    pop r8
    test rax, rax
    jnz .chk_set_cookie
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rel tok_close]
    mov ecx, 5
    push r9
    push r10
    call str_find_substr_ci
    pop r10
    pop r9
    test rax, rax
    js .chk_conn_ka
    or byte [rbp - H_FLAGS], HFL_CONN_CLOSE
    jmp .hdr_loop
.chk_conn_ka:
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rel tok_keepalive]
    mov ecx, 10
    call str_find_substr_ci
    test rax, rax
    js .hdr_loop
    and byte [rbp - H_FLAGS], ~HFL_CONN_CLOSE
    jmp .hdr_loop
.chk_set_cookie:
    mov rdi, r8
    lea rsi, [rel hdr_set_cookie]
    mov edx, 10
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .hdr_loop
    sub rsp, 16
    mov qword [rsp], 1          ; from_http = 1
    lea rdi, [rbp - H_URL_STRUCT + URL_HOST]
    mov esi, [rbp - H_URL_STRUCT + URL_HOST_LEN]
    lea rdx, [rbp - H_URL_STRUCT + URL_PATH]
    mov ecx, [rbp - H_URL_STRUCT + URL_PATH_LEN]
    mov r8, r10
    mov r9d, r9d
    call http_cookie_set_ex
    add rsp, 16
    jmp .hdr_loop

.chk_etag:
    cmp r11, 4
    jne .chk_cc
    mov rdi, r8
    lea rsi, [rel hdr_etag]
    mov edx, 4
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .hdr_loop
    cmp r9, 255
    jbe .et_ok
    mov r9, 255
.et_ok:
    lea rdi, [rbp - H_RESP_ETAG]
    mov rsi, r10
    mov rdx, r9
    push r9
    call mem_copy
    pop r9
    lea rdi, [rbp - H_RESP_ETAG]
    mov byte [rdi + r9], 0
    mov [rbp - H_RESP_ETAG_LEN], r9d
    jmp .hdr_loop

.chk_cc:
    cmp r11, 13
    jne .hdr_loop
    mov rdi, r8
    lea rsi, [rel hdr_cc]
    mov edx, 13
    push r9
    push r10
    call str_casecmp
    pop r10
    pop r9
    test rax, rax
    jnz .hdr_loop
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rel tok_nostore]
    mov ecx, 8
    push r9
    push r10
    call str_find_substr_ci
    pop r10
    pop r9
    test rax, rax
    js .cc_maxage
    mov dword [rbp - H_CACHE_MAXAGE], -1
    jmp .hdr_loop
.cc_maxage:
    mov rdi, r10
    mov rsi, r9
    lea rdx, [rel tok_maxage]
    mov ecx, 8
    push r9
    push r10
    call str_find_substr_ci
    pop r10
    pop r9
    test rax, rax
    js .hdr_loop
    lea rdi, [r10 + rax + 8]
    mov rsi, r9
    sub rsi, rax
    sub rsi, 8
    lea rdx, [rbp - H_TMP_NUM]
    call dec_to_i64
    test rax, rax
    jz .hdr_loop
    mov eax, [rbp - H_TMP_NUM]
    test eax, eax
    js .hdr_loop
    mov [rbp - H_CACHE_MAXAGE], eax
    jmp .hdr_loop

.hdrs_done_parse:
    or byte [rbp - H_FLAGS], HFL_HDRS_PARSED
    cmp dword [rbp - H_IS_CHUNKED], 0
    jne .chk_body_complete
    cmp dword [rbp - H_HAS_CLEN], 0
    jne .chk_body_complete
    mov eax, [rbp - H_STATUS]
    cmp eax, 204
    je .no_body_status
    cmp eax, 304
    jne .chk_body_complete
.no_body_status:
    mov dword [rbp - H_HAS_CLEN], 1
    mov qword [rbp - H_CLEN], 0

.chk_body_complete:
    mov r12, [rbp - H_BUF_PTR]
    mov r14, [rbp - H_BUF_LEN]
    cmp dword [rbp - H_IS_CHUNKED], 0
    jne .chk_chunked_done
    cmp dword [rbp - H_HAS_CLEN], 0
    je .recv_loop
    mov rax, [rbp - H_BODY_OFF]
    add rax, [rbp - H_CLEN]
    cmp r14, rax
    jb .recv_loop
    ja .body_extra
    or byte [rbp - H_FLAGS], HFL_BODY_COMPLETE
    jmp .recv_done

.chk_chunked_done:
    mov rcx, [rbp - H_BODY_OFF]
    lea rdi, [r12 + rcx]
    mov r15, r14
    sub r15, rcx
    mov rsi, r15
    call chunked_is_complete
    test rax, rax
    jz .recv_loop
    cmp rax, r15
    jne .body_extra
    or byte [rbp - H_FLAGS], HFL_BODY_COMPLETE
    jmp .recv_done

.body_extra:
    or byte [rbp - H_FLAGS], (HFL_BODY_COMPLETE | HFL_EXTRA_BYTES)
    jmp .recv_done

.maybe_stale_retry:
    mov al, [rbp - H_FLAGS]
    and al, (HFL_REUSED | HFL_RETRY_DONE)
    cmp al, HFL_REUSED
    jne .cleanup_fail
    cmp dword [rbp - H_USED_TLS], 0
    je .sr_sock
    cmp dword [rbp - H_FD], 0
    jl .sr_buf
    lea rdi, [rbp - H_TLS]
    call tls_close
.sr_sock:
    mov edi, [rbp - H_FD]
    test edi, edi
    js .sr_buf
    call sys_close
    mov dword [rbp - H_FD], -1
.sr_buf:
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_CAP]
    test rdi, rdi
    jz .sr_go
    call mem_free_pages
    mov qword [rbp - H_BUF_PTR], 0
    mov qword [rbp - H_BUF_CAP], 0
.sr_go:
    mov dword [rbp - H_USED_TLS], 0
    mov dword [rbp - H_FLAGS], HFL_RETRY_DONE
    jmp .connect_try

.recv_done:
    ; Return clean HTTP/1.1 connection to thread-safe keep-alive pool (if no proxy)
    cmp dword [rbp - H_PROXY_MODE], PROXY_NONE
    jne .close_conn
    mov al, [rbp - H_FLAGS]
    and al, (HFL_HDRS_PARSED | HFL_BODY_COMPLETE | HFL_CONN_CLOSE | HFL_EXTRA_BYTES)
    cmp al, (HFL_HDRS_PARSED | HFL_BODY_COMPLETE)
    jne .close_conn
    cmp dword [rbp - H_FD], 0
    jl .close_conn
    cmp dword [rbp - H_USED_TLS], 0
    je .save_ka
    cmp dword [rbp - H_TLS + TLS_PT_LEN], 0
    jne .close_conn

.save_ka:
    lea rdi, [rbp - H_URL_STRUCT]
    mov esi, [rbp - H_FD]
    xor edx, edx
    cmp dword [rbp - H_USED_TLS], 0
    je .save_ka_go
    lea rdx, [rbp - H_TLS]
.save_ka_go:
    call ka_store_h1
    test eax, eax
    js .close_conn
    mov dword [rbp - H_FD], -1
    jmp .after_conn_finish

.close_conn:
    cmp dword [rbp - H_USED_TLS], 0
    je .close_sock_only
    lea rdi, [rbp - H_TLS]
    call tls_close
.close_sock_only:
    mov edi, [rbp - H_FD]
    test edi, edi
    js .after_conn_finish
    call sys_close
    mov dword [rbp - H_FD], -1

.after_conn_finish:
    test byte [rbp - H_FLAGS], HFL_HDRS_PARSED
    jz .cleanup_fail
    mov r12, [rbp - H_BUF_PTR]
    mov r13, [rbp - H_BUF_LEN]
    mov byte [r12 + r13], 0

    ; 304 Not Modified revalidation
    cmp dword [rbp - H_STATUS], 304
    jne .chk_redir_h1
    cmp dword [rbp - H_CACHE_STALE], 0
    je .chk_redir_h1
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_CAP]
    test rdi, rdi
    jz .reval_go
    call mem_free_pages
    mov qword [rbp - H_BUF_PTR], 0
.reval_go:
    lea rdi, [rbp - H_CUR_URL]
    mov esi, [rbp - H_CUR_URL_LEN]
    mov rdx, [rbp - H_RESP]
    mov ecx, [rbp - H_CACHE_MAXAGE]
    test ecx, ecx
    jns .reval_age_ok
    mov ecx, 300
.reval_age_ok:
    call storage_cache_revalidate
    cmp eax, 1
    jne .fail
    mov r15, [rbp - H_RESP]
    call sys_now_us
    sub rax, [rbp - H_START_US]
    mov [r15 + RESP_ELAPSED_US], rax
    xor eax, eax
    jmp .ret

.chk_redir_h1:
    mov eax, [rbp - H_STATUS]
    cmp eax, 301
    je .is_redir
    cmp eax, 302
    je .is_redir
    cmp eax, 303
    je .is_redir
    cmp eax, 307
    je .is_redir
    cmp eax, 308
    jne .process_body
.is_redir:
    cmp qword [rbp - H_LOC_LEN], 0
    je .process_body
    cmp dword [rbp - H_REDIR_CNT], HTTP_MAX_REDIR
    jae .process_body

    lea rdi, [rbp - H_URL_STRUCT]
    mov rsi, [rbp - H_BUF_PTR]
    add rsi, [rbp - H_LOC_OFF]
    mov rdx, [rbp - H_LOC_LEN]
    lea rcx, [rbp - H_NEXT_URL]
    mov r8d, URL_MAX_LEN
    call url_resolve
    mov r14, rax

    lea rdi, [rbp - H_CUR_URL]
    lea rsi, [rbp - H_NEXT_URL]
    mov rdx, r14
    call mem_copy
    lea rdi, [rbp - H_CUR_URL]
    mov byte [rdi + r14], 0
    mov [rbp - H_CUR_URL_LEN], r14

    mov eax, [rbp - H_STATUS]
    cmp eax, 303
    ja .redir_keep_method
    mov qword [rbp - H_METHOD], HTTP_GET
    mov qword [rbp - H_POST_BODY], 0
    mov qword [rbp - H_POST_LEN], 0
.redir_keep_method:
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_CAP]
    call mem_free_pages
    mov qword [rbp - H_BUF_PTR], 0
    inc dword [rbp - H_REDIR_CNT]
    jmp .fetch_loop

.process_body:
    mov r12, [rbp - H_BUF_PTR]
    mov r13, [rbp - H_BODY_OFF]
    mov r14, [rbp - H_BUF_LEN]

    cmp dword [rbp - H_IS_CHUNKED], 0
    jne .decode_chunked

    mov r15, r14
    sub r15, r13
    cmp dword [rbp - H_HAS_CLEN], 0
    je .shift_plain
    mov rax, [rbp - H_CLEN]
    test rax, rax
    js .shift_plain
    cmp rax, r15
    jae .shift_plain
    mov r15, rax
.shift_plain:
    mov rdi, r12
    lea rsi, [r12 + r13]
    mov rdx, r15
    call mem_copy
    mov [rbp - H_BUF_LEN], r15
    jmp .maybe_decompress

.decode_chunked:
    lea rsi, [r12 + r13]
    lea r8, [r12 + r14]
    mov rdi, r12
    xor r15, r15
.chk_loop:
    cmp rsi, r8
    jae .chk_done
    mov r9, rsi
.chk_eol:
    cmp r9, r8
    jae .chk_parse_sz
    cmp byte [r9], 10
    je .chk_parse_sz
    inc r9
    jmp .chk_eol
.chk_parse_sz:
    push rdi
    push rsi
    push r8
    push r9
    mov rdi, rsi
    mov rsi, r9
    sub rsi, rdi
    lea rdx, [rbp - H_TMP_NUM]
    call hex_to_u64
    pop r9
    pop r8
    pop rsi
    pop rdi
    test rax, rax
    jz .chk_done
    mov rsi, r9
    cmp rsi, r8
    jae .chk_done
    inc rsi
    mov rcx, [rbp - H_TMP_NUM]
    test rcx, rcx
    jz .chk_done
    mov rax, r8
    sub rax, rsi
    cmp rcx, rax
    cmova rcx, rax
    add r15, rcx
    cld
    rep movsb
    cmp rsi, r8
    jae .chk_done
    cmp byte [rsi], 13
    jne .chk_skip_lf
    inc rsi
    cmp rsi, r8
    jae .chk_done
.chk_skip_lf:
    cmp byte [rsi], 10
    jne .chk_loop
    inc rsi
    jmp .chk_loop
.chk_done:
    mov [rbp - H_BUF_LEN], r15

.maybe_decompress:
    mov rax, [rbp - H_BUF_LEN]
    mov [rbp - H_WIRE_LEN], rax
    mov eax, [rbp - H_CONTENT_ENC]
    test eax, eax
    jz .finish_resp
    mov r13, [rbp - H_BUF_LEN]
    test r13, r13
    jz .finish_resp

    cmp eax, 3
    jne .dec_gz_def

    ; Brotli (guard first-time static dictionary init with g_br_lock)
    cmp dword [rel g_br_primed], 0
    jne .br_unlocked
    lea rdi, [rel g_br_lock]
    call spin_lock
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_LEN]
    lea rdx, [rbp - H_BR_PTR]
    lea rcx, [rbp - H_DEC_LEN]
    lea r8,  [rbp - H_BR_CAP]
    call brotli_decompress
    mov r12, rax
    mov dword [rel g_br_primed], 1
    lea rdi, [rel g_br_lock]
    call spin_unlock
    mov rax, r12
    jmp .br_chk
.br_unlocked:
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_LEN]
    lea rdx, [rbp - H_BR_PTR]
    lea rcx, [rbp - H_DEC_LEN]
    lea r8,  [rbp - H_BR_CAP]
    call brotli_decompress
.br_chk:
    test rax, rax
    js .cleanup_fail
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_CAP]
    call mem_free_pages
    mov rax, [rbp - H_BR_PTR]
    mov [rbp - H_BUF_PTR], rax
    mov rax, [rbp - H_BR_CAP]
    mov [rbp - H_BUF_CAP], rax
    mov rax, [rbp - H_DEC_LEN]
    mov [rbp - H_BUF_LEN], rax
    mov dword [rbp - H_USED_BR], 1
    jmp .finish_resp

.dec_gz_def:
    lea r14, [r13 * 8]
    cmp r14, 512 * 1024
    jae .dec_cap_chk
    mov r14, 512 * 1024
.dec_cap_chk:
    cmp r14, HTTP_MAX_CAP
    jbe .dec_round
    mov r14, HTTP_MAX_CAP
.dec_round:
    add r14, 4095
    and r14, ~4095

.dec_try:
    mov rdi, r14
    call mem_alloc_pages
    test rax, rax
    jz .cleanup_fail
    mov r15, rax

    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_LEN]
    mov rdx, r15
    lea rcx, [r14 - 1]
    lea r8, [rbp - H_DEC_LEN]
    cmp dword [rbp - H_CONTENT_ENC], 1
    je .do_gzip
    call inflate_zlib
    test rax, rax
    jns .dec_ok
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_LEN]
    mov rdx, r15
    lea rcx, [r14 - 1]
    lea r8, [rbp - H_DEC_LEN]
    call inflate_raw
    test rax, rax
    jns .dec_ok
    jmp .dec_retry
.do_gzip:
    call inflate_gzip
    test rax, rax
    jns .dec_ok

.dec_retry:
    mov rdi, r15
    mov rsi, r14
    call mem_free_pages
    cmp r14, HTTP_MAX_CAP
    jae .cleanup_fail
    mov r14, HTTP_MAX_CAP
    jmp .dec_try

.dec_ok:
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_CAP]
    call mem_free_pages
    mov [rbp - H_BUF_PTR], r15
    mov [rbp - H_BUF_CAP], r14
    mov rax, [rbp - H_DEC_LEN]
    mov [rbp - H_BUF_LEN], rax

.finish_resp:
    mov r12, [rbp - H_BUF_PTR]
    mov r13, [rbp - H_BUF_LEN]
    mov r14, [rbp - H_BUF_CAP]
    cmp r13, r14
    jae .skip_nul
    mov byte [r12 + r13], 0
.skip_nul:
    mov r15, [rbp - H_RESP]
    mov eax, [rbp - H_STATUS]
    mov [r15 + RESP_STATUS], eax
    mov eax, [rbp - H_USED_TLS]
    mov [r15 + RESP_USED_TLS], eax
    mov dword [r15 + RESP_USED_H2], 0
    mov dword [r15 + RESP_USED_H3], 0
    mov eax, [rbp - H_USED_PQ]
    mov [r15 + RESP_USED_PQ], eax
    mov eax, [rbp - H_USED_BR]
    mov [r15 + RESP_USED_BR], eax
    mov eax, [rbp - H_CERT_OK]
    mov [r15 + RESP_CERT_VERIFIED], eax
    mov eax, [rbp - H_DNS_US]
    mov [r15 + RESP_DNS_US], eax
    mov eax, [rbp - H_TLS_US]
    mov [r15 + RESP_TLS_US], eax
    mov rax, [rbp - H_WIRE_LEN]
    mov [r15 + RESP_RAW_WIRE_LEN], rax
    mov [r15 + RESP_BODY_PTR], r12
    mov [r15 + RESP_BODY_LEN], r13
    mov [r15 + RESP_BODY_CAP], r14

    mov rcx, [rbp - H_CUR_URL_LEN]
    lea rdi, [r15 + RESP_FINAL_URL]
    lea rsi, [rbp - H_CUR_URL]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    mov byte [r15 + RESP_FINAL_URL + rcx], 0
    mov [r15 + RESP_FINAL_URL_LEN], ecx

    call sys_now_us
    sub rax, [rbp - H_START_US]
    mov [r15 + RESP_ELAPSED_US], rax

    cmp qword [rbp - H_METHOD], HTTP_GET
    jne .h1_ret_ok
    cmp dword [r15 + RESP_STATUS], 200
    jne .h1_ret_ok
    lea rdi, [rel g_storage_lock]
    call spin_lock
    lea rdi, [rbp - H_CUR_URL]
    mov esi, [rbp - H_CUR_URL_LEN]
    mov rdx, [r15 + RESP_BODY_PTR]
    mov rcx, [r15 + RESP_BODY_LEN]
    xor r8d, r8d
    cmp dword [rbp - H_RESP_ETAG_LEN], 0
    je .h1_store_go
    lea r8, [rbp - H_RESP_ETAG]
.h1_store_go:
    mov r9d, [rbp - H_CACHE_MAXAGE]
    call storage_cache_store
    lea rdi, [rel g_storage_lock]
    call spin_unlock
.h1_ret_ok:
    xor eax, eax
    jmp .ret

.cleanup_fail:
    cmp dword [rbp - H_H2_SLOT], 0
    jl .cf_tls
    mov edi, [rbp - H_H2_SLOT]
    xor esi, esi
    call ka_release_h2
.cf_tls:
    cmp dword [rbp - H_USED_TLS], 0
    je .cf_sock
    cmp dword [rbp - H_FD], 0
    jl .cf_buf
    lea rdi, [rbp - H_TLS]
    call tls_close
.cf_sock:
    mov edi, [rbp - H_FD]
    test edi, edi
    js .cf_buf
    call sys_close
.cf_buf:
    mov rdi, [rbp - H_BUF_PTR]
    mov rsi, [rbp - H_BUF_CAP]
    test rdi, rdi
    jz .fail
    call mem_free_pages
.fail:
    mov rax, -1
.ret:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; http_fetch_batch_same_origin(rdi=base_url_ptr, rsi=paths_ptrs_arr,
;                              rdx=paths_lens_arr, rcx=resps_arr_ptrs, r8=count) -> rax
; ============================================================================
%define B_BASE_URL      48
%define B_PATHS         56
%define B_PLENS         64
%define B_RESPS         72
%define B_COUNT         80
%define B_OK_CNT        84
%define B_H2_SLOT       88
%define B_USED_PQ       92
%define B_START_US      96
%define B_ELAPSED_US    104
%define B_URL_BUF       1136
%define B_REQS          2672
%define B_FRAME         2632

http_fetch_batch_same_origin:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, B_FRAME

    test r8, r8
    jz .ret_zero
    test rdi, rdi
    jz .ret_err
    test rsi, rsi
    jz .ret_err
    test rdx, rdx
    jz .ret_err
    test rcx, rcx
    jz .ret_err

    cmp r8, 32
    jbe .cnt_ok
    mov r8d, 32
.cnt_ok:
    mov [rbp - B_BASE_URL], rdi
    mov [rbp - B_PATHS], rsi
    mov [rbp - B_PLENS], rdx
    mov [rbp - B_RESPS], rcx
    mov [rbp - B_COUNT], r8d
    mov dword [rbp - B_OK_CNT], 0
    mov dword [rbp - B_H2_SLOT], -1

    ; Try to check out an IDLE same-origin H2 slot from g_ka_pool
    cmp dword [rel g_proxy_type], PROXY_NONE
    jne .seq_fallback
    mov rbx, rdi
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .seq_fallback

    lea rdi, [rel g_ka_lock]
    call spin_lock
    lea r12, [rel g_ka_pool]
    xor r13d, r13d
.find_h2:
    cmp r13d, KA_POOL_SLOTS
    jae .h2_miss
    imul rax, r13, KAS_SIZE
    lea r14, [r12 + rax]
    cmp dword [r14 + KAS_STATE], KAS_IDLE
    jne .fh2_n
    cmp dword [r14 + KAS_IS_H2], 1
    jne .fh2_n
    cmp dword [r14 + KAS_H2 + H2CONN_ACTIVE], 1
    jne .fh2_n
    mov eax, [rbx + URL_PORT]
    cmp eax, [r14 + KAS_PORT]
    jne .fh2_n
    lea rdi, [r14 + KAS_HOST]
    mov esi, [r14 + KAS_HOST_LEN]
    lea rdx, [rbx + URL_HOST]
    mov ecx, [rbx + URL_HOST_LEN]
    call str_eq_ci
    test rax, rax
    jz .fh2_n
    mov dword [r14 + KAS_STATE], KAS_BUSY_H2
    mov [rbp - B_H2_SLOT], r13d
    mov eax, [r14 + KAS_TLS + TLS_USED_PQ]
    mov [rbp - B_USED_PQ], eax
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    jmp .got_h2
.fh2_n:
    inc r13d
    jmp .find_h2
.h2_miss:
    lea rdi, [rel g_ka_lock]
    call spin_unlock
    jmp .seq_fallback

.got_h2:
    call sys_now_us
    mov [rbp - B_START_US], rax

    xor r12d, r12d
    mov r13, [rbp - B_PATHS]
    mov r14, [rbp - B_PLENS]
    mov r15, [rbp - B_RESPS]
.build_reqs:
    cmp r12d, [rbp - B_COUNT]
    jae .run_h2_batch
    imul rcx, r12, H2REQ_SIZE
    lea rdx, [rbp - B_REQS + rcx]
    mov rax, [r13 + r12*8]
    mov [rdx + H2REQ_PATH_PTR], rax
    mov eax, [r14 + r12*4]
    mov [rdx + H2REQ_PATH_LEN], eax
    mov dword [rdx + H2REQ_METHOD], HTTP_GET
    mov qword [rdx + H2REQ_BODY_PTR], 0
    mov qword [rdx + H2REQ_BODY_LEN], 0
    mov rax, [r15 + r12*8]
    mov [rdx + H2REQ_RESP_PTR], rax
    mov dword [rdx + H2REQ_STREAM_ID], 0
    mov dword [rdx + H2REQ_DONE], 0
    inc r12d
    jmp .build_reqs

.run_h2_batch:
    mov rbx, [rbp - B_BASE_URL]
    mov eax, [rbp - B_H2_SLOT]
    imul rcx, rax, KAS_SIZE
    lea rdi, [rel g_ka_pool]
    add rdi, rcx
    add rdi, KAS_H2
    lea rsi, [rbx + URL_HOST]
    mov edx, [rbx + URL_HOST_LEN]
    lea rcx, [rbp - B_REQS]
    mov r8d, [rbp - B_COUNT]
    call h2_fetch_multi
    mov r12, rax

    mov edi, [rbp - B_H2_SLOT]
    mov dword [rbp - B_H2_SLOT], -1
    mov esi, 1
    test r12, r12
    jns .rel_h2_b
    xor esi, esi
.rel_h2_b:
    call ka_release_h2
    test r12, r12
    js .seq_fallback

    call sys_now_us
    sub rax, [rbp - B_START_US]
    mov [rbp - B_ELAPSED_US], rax

    xor r12d, r12d
.post_lp:
    cmp r12d, [rbp - B_COUNT]
    jae .batch_done
    mov r15, [rbp - B_RESPS]
    mov r14, [r15 + r12*8]
    mov eax, [r14 + RESP_STATUS]
    test eax, eax
    jz .retry_item
    cmp eax, 301
    je .item_redir_chk
    cmp eax, 302
    je .item_redir_chk
    cmp eax, 303
    je .item_redir_chk
    cmp eax, 307
    je .item_redir_chk
    cmp eax, 308
    jne .item_ok

.item_redir_chk:
    cmp dword [r14 + RESP_FINAL_URL_LEN], 0
    je .item_ok
    mov rdi, [rbp - B_BASE_URL]
    lea rsi, [r14 + RESP_FINAL_URL]
    mov edx, [r14 + RESP_FINAL_URL_LEN]
    lea rcx, [rbp - B_URL_BUF]
    mov r8d, URL_MAX_LEN
    call url_resolve
    mov r13, rax
    mov rdi, r14
    call http_response_free
    lea rdi, [rbp - B_URL_BUF]
    mov rsi, r13
    mov edx, HTTP_GET
    xor ecx, ecx
    xor r8d, r8d
    mov r9, r14
    call http_fetch
    test rax, rax
    js .post_next
    inc dword [rbp - B_OK_CNT]
    jmp .post_next

.retry_item:
    mov rdi, [rbp - B_BASE_URL]
    mov rax, [rbp - B_PATHS]
    mov rsi, [rax + r12*8]
    mov rax, [rbp - B_PLENS]
    mov edx, [rax + r12*4]
    lea rcx, [rbp - B_URL_BUF]
    mov r8d, URL_MAX_LEN
    call url_resolve
    lea rdi, [rbp - B_URL_BUF]
    mov rsi, rax
    mov edx, HTTP_GET
    xor ecx, ecx
    xor r8d, r8d
    mov r9, r14
    call http_fetch
    test rax, rax
    js .post_next
    inc dword [rbp - B_OK_CNT]
    jmp .post_next

.item_ok:
    mov eax, [rbp - B_USED_PQ]
    mov [r14 + RESP_USED_PQ], eax
    mov rax, [rbp - B_ELAPSED_US]
    mov [r14 + RESP_ELAPSED_US], rax
    mov dword [r14 + RESP_DNS_US], 0
    mov rdi, [rbp - B_BASE_URL]
    mov rax, [rbp - B_PATHS]
    mov rsi, [rax + r12*8]
    mov rax, [rbp - B_PLENS]
    mov edx, [rax + r12*4]
    lea rcx, [r14 + RESP_FINAL_URL]
    mov r8d, URL_MAX_LEN
    call url_resolve
    mov [r14 + RESP_FINAL_URL_LEN], eax
    inc dword [rbp - B_OK_CNT]

.post_next:
    inc r12d
    jmp .post_lp

.seq_fallback:
    xor r12d, r12d
.seq_lp:
    cmp r12d, [rbp - B_COUNT]
    jae .batch_done
    mov rdi, [rbp - B_BASE_URL]
    mov rax, [rbp - B_PATHS]
    mov rsi, [rax + r12*8]
    mov rax, [rbp - B_PLENS]
    mov edx, [rax + r12*4]
    lea rcx, [rbp - B_URL_BUF]
    mov r8d, URL_MAX_LEN
    call url_resolve
    mov r13, rax
    mov rax, [rbp - B_RESPS]
    mov r9, [rax + r12*8]
    lea rdi, [rbp - B_URL_BUF]
    mov rsi, r13
    mov edx, HTTP_GET
    xor ecx, ecx
    xor r8d, r8d
    call http_fetch
    test rax, rax
    js .seq_next
    inc dword [rbp - B_OK_CNT]
.seq_next:
    inc r12d
    jmp .seq_lp

.batch_done:
    cmp dword [rbp - B_OK_CNT], 0
    je .ret_err
.ret_zero:
    xor eax, eax
    jmp .batch_ret
.ret_err:
    mov rax, -1
.batch_ret:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; http_fetch_parallel(rdi=url_ptrs_array, rsi=resp_array, edx=count, ecx=insecure_flag) -> eax = ok_count
; Dispatches up to 64 cross-origin/same-origin URLs concurrently across the
; worker thread pool using atomic work-stealing + 6-slot keep-alive/H2 reuse!
; ============================================================================
%define PF_URLS         0       ; qword
%define PF_RESPS        8       ; qword
%define PF_COUNT        16      ; dword
%define PF_NEXT_IDX     20      ; dword (atomic work-stealing cursor)
%define PF_OK_COUNT     24      ; dword (atomic success counter)
%define PF_SIZE         32

; Worker callback invoked by threads_parallel_for(edi=start, esi=end, rdx=ctx)
http_pf_worker:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdx                ; PF_CTX*

.steal_lp:
    mov eax, 1
    lock xadd [r12 + PF_NEXT_IDX], eax
    cmp eax, [r12 + PF_COUNT]
    jae .done
    mov r13d, eax               ; job_idx

    mov rbx, [r12 + PF_URLS]
    mov r14, [rbx + r13*8]      ; url_cstr
    imul r15, r13, RESP_SIZE
    add r15, [r12 + PF_RESPS]   ; &resp_array[job_idx]

    test r14, r14
    jz .zero_slot
    mov rdi, r14
    call str_len
    test rax, rax
    jz .zero_slot

    mov rdi, r14
    mov rsi, rax
    mov edx, HTTP_GET
    xor ecx, ecx
    xor r8d, r8d
    mov r9, r15
    call http_fetch
    test rax, rax
    jnz .steal_lp
    lock inc dword [r12 + PF_OK_COUNT]
    jmp .steal_lp

.zero_slot:
    mov rdi, r15
    mov esi, RESP_SIZE
    call mem_zero
    jmp .steal_lp

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

http_fetch_parallel:
    xor eax, eax
    test rdi, rdi
    jz .ret_fast
    test rsi, rsi
    jz .ret_fast
    test edx, edx
    jle .ret_fast

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; [0..31]=PF_CTX, [32]=saved_insecure, [36]=dummy_byte

    cmp edx, 64
    jbe .cnt_ok
    mov edx, 64
.cnt_ok:
    mov [rsp + PF_URLS], rdi
    mov [rsp + PF_RESPS], rsi
    mov [rsp + PF_COUNT], edx
    mov dword [rsp + PF_NEXT_IDX], 0
    mov dword [rsp + PF_OK_COUNT], 0
    mov r12d, edx               ; count

    ; Temporarily honor insecure_flag if non-zero
    mov eax, [rel g_tls_insecure]
    mov [rsp + 32], eax
    test ecx, ecx
    jz .chk_single
    mov dword [rel g_tls_insecure], 1

.chk_single:
    cmp r12d, 1
    jne .multi
    ; Single URL fast path (no thread dispatch overhead)
    xor edi, edi
    mov esi, 1
    mov rdx, rsp
    call http_pf_worker
    jmp .restore_insec

.multi:
    ; Ensure worker pool is initialized (up to 4 workers + calling thread = 5 concurrent!)
    call threads_get_count
    test eax, eax
    jnz .warm_caches
    mov edi, 4
    call threads_init

.warm_caches:
    ; Pre-warm single-init global caches on main thread before spawning parallel workers!
    ; 1) X.509 system CA trust store (only if at least one URL uses https://, avoiding ~8ms on plain HTTP)
    xor ecx, ecx
.chk_any_https:
    cmp ecx, r12d
    jae .skip_x509_warm
    mov rax, [rsp + PF_URLS]
    mov rdx, [rax + rcx*8]
    test rdx, rdx
    jz .cah_next
    cmp byte [rdx + 4], 's'
    je .do_x509_warm
    cmp byte [rdx + 4], 'S'
    je .do_x509_warm
.cah_next:
    inc ecx
    jmp .chk_any_https
.do_x509_warm:
    call x509_load_trust_store
.skip_x509_warm:
    ; 2) CRC-32 lookup table (avoids lazy-init race in inflate.asm)
    mov byte [rsp + 36], 0
    lea rdi, [rsp + 36]
    xor esi, esi
    call crc32_compute

    ; Dispatch across all workers + calling thread using range [0, 16) (>= 8 threshold in threads_parallel_for!)
    ; Each thread runs http_pf_worker and steals jobs atomically via lock xadd.
    lock inc dword [rel g_parallel_active]
    xor edi, edi
    mov esi, 16
    lea rdx, [rel http_pf_worker]
    mov rcx, rsp
    call threads_parallel_for
    lock dec dword [rel g_parallel_active]

.restore_insec:
    mov eax, [rsp + 32]
    mov [rel g_tls_insecure], eax
    mov eax, [rsp + PF_OK_COUNT]

    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_fast:
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
