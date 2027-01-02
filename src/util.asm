; src/util.asm - String, integer conversion, URL parsing/resolution, I/O helpers

%include "syscall.inc"
%include "abi.inc"

extern sys_write_all, mem_copy, mem_zero

section .rodata
hex_digits:     db "0123456789abcdef"
hex_digits_uc:  db "0123456789ABCDEF"
str_http_pre:   db "http://"
str_https_pre:  db "https://"
str_file_pre:   db "file://"

section .text

global str_len, str_cmp, str_ncmp, str_casecmp, str_eq, str_eq_ci
global str_find_char, str_find_substr, str_find_substr_ci
global u64_to_dec, i64_to_dec, u64_to_hex, dec_to_i64, hex_to_u64
global url_parse, url_resolve, url_encode
global print_str, print_cstr, print_u64

; ----------------------------------------------------------------------------
; str_len(rdi=cstr) -> rax = length
; ----------------------------------------------------------------------------
str_len:
    xor eax, eax
.loop:
    cmp byte [rdi + rax], 0
    je .done
    inc rax
    jmp .loop
.done:
    ret

; ----------------------------------------------------------------------------
; str_cmp(rdi=a, rsi=b) -> rax
; ----------------------------------------------------------------------------
str_cmp:
.loop:
    movzx eax, byte [rdi]
    movzx ecx, byte [rsi]
    cmp eax, ecx
    jne .diff
    test eax, eax
    jz .eq
    inc rdi
    inc rsi
    jmp .loop
.eq:
    xor eax, eax
    ret
.diff:
    sub eax, ecx
    movsxd rax, eax
    ret

; ----------------------------------------------------------------------------
; str_ncmp(rdi=a, rsi=b, rdx=n) -> rax
; ----------------------------------------------------------------------------
str_ncmp:
    xor eax, eax
    test rdx, rdx
    jz .done
.loop:
    movzx eax, byte [rdi]
    movzx ecx, byte [rsi]
    cmp eax, ecx
    jne .diff
    test eax, eax
    jz .eq
    inc rdi
    inc rsi
    dec rdx
    jnz .loop
.eq:
    xor eax, eax
    ret
.diff:
    sub eax, ecx
    movsxd rax, eax
.done:
    ret

; ----------------------------------------------------------------------------
; str_casecmp(rdi=a, rsi=b, rdx=n) -> rax = 0 if equal (ASCII CI)
; ----------------------------------------------------------------------------
str_casecmp:
    xor eax, eax
    test rdx, rdx
    jz .done
.loop:
    movzx eax, byte [rdi]
    movzx ecx, byte [rsi]
    ; lowercase al
    cmp al, 'A'
    jb .a_ok
    cmp al, 'Z'
    ja .a_ok
    add al, 32
.a_ok:
    cmp cl, 'A'
    jb .c_ok
    cmp cl, 'Z'
    ja .c_ok
    add cl, 32
.c_ok:
    cmp eax, ecx
    jne .diff
    inc rdi
    inc rsi
    dec rdx
    jnz .loop
    xor eax, eax
    ret
.diff:
    sub eax, ecx
    movsxd rax, eax
.done:
    ret

; ----------------------------------------------------------------------------
; str_eq(rdi=a, rsi=alen, rdx=b, rcx=blen) -> rax = 1 if equal else 0
; ----------------------------------------------------------------------------
str_eq:
    cmp rsi, rcx
    jne .no
    test rsi, rsi
    jz .yes
.loop:
    mov al, [rdi]
    cmp al, [rdx]
    jne .no
    inc rdi
    inc rdx
    dec rsi
    jnz .loop
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; str_eq_ci(rdi=a, rsi=alen, rdx=b, rcx=blen) -> rax = 1 if equal CI else 0
; ----------------------------------------------------------------------------
str_eq_ci:
    cmp rsi, rcx
    jne .no
    mov r8, rsi
    mov rsi, rdx
    mov rdx, r8
    call str_casecmp
    test rax, rax
    jnz .no
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; str_find_char(rdi=buf, rsi=len, rdx=ch) -> rax = index or -1
; ----------------------------------------------------------------------------
str_find_char:
    xor ecx, ecx
.loop:
    cmp rcx, rsi
    jae .not_found
    movzx eax, byte [rdi + rcx]
    cmp al, dl
    je .found
    inc rcx
    jmp .loop
.found:
    mov rax, rcx
    ret
.not_found:
    mov rax, -1
    ret

; ----------------------------------------------------------------------------
; str_find_substr(rdi=hay, rsi=hay_len, rdx=needle, rcx=needle_len) -> rax = idx or -1
; ----------------------------------------------------------------------------
str_find_substr:
    test rcx, rcx
    jz .zero
    cmp rcx, rsi
    ja .not_found
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                ; hay
    mov r12, rsi
    sub r12, rcx                ; max start index
    mov r13, rdx                ; needle
    mov r14, rcx                ; needle_len
    xor r8, r8                  ; i
.outer:
    cmp r8, r12
    ja .fail
    xor r9, r9                  ; j
.inner:
    cmp r9, r14
    jae .match
    mov al, [rbx + r8]
    ; wait: need [rbx + r8 + r9]
    lea r10, [rbx + r8]
    mov al, [r10 + r9]
    cmp al, [r13 + r9]
    jne .next
    inc r9
    jmp .inner
.next:
    inc r8
    jmp .outer
.match:
    mov rax, r8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    pop r14
    pop r13
    pop r12
    pop rbx
.not_found:
    mov rax, -1
    ret
.zero:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; str_find_substr_ci(rdi=hay, rsi=hay_len, rdx=needle, rcx=needle_len) -> rax = idx or -1
; ----------------------------------------------------------------------------
str_find_substr_ci:
    test rcx, rcx
    jz .zero
    cmp rcx, rsi
    ja .not_found
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi
    mov r12, rsi
    sub r12, rcx
    mov r13, rdx
    mov r14, rcx
    xor r15, r15
.outer:
    cmp r15, r12
    ja .fail
    lea rdi, [rbx + r15]
    mov rsi, r13
    mov rdx, r14
    call str_casecmp
    test rax, rax
    jz .match
    inc r15
    jmp .outer
.match:
    mov rax, r15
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
.not_found:
    mov rax, -1
    ret
.zero:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; u64_to_dec(rdi=val, rsi=buf) -> rax = length (writes NUL-terminated ASCII)
; ----------------------------------------------------------------------------
u64_to_dec:
    sub rsp, 32
    mov rax, rdi
    lea r8, [rsp + 31]
    xor ecx, ecx                ; digit count
    mov r9, 10
    test rax, rax
    jnz .div_loop
    mov byte [rsi], '0'
    mov byte [rsi + 1], 0
    mov eax, 1
    add rsp, 32
    ret
.div_loop:
    xor edx, edx
    div r9
    add dl, '0'
    mov [r8], dl
    dec r8
    inc rcx
    test rax, rax
    jnz .div_loop
    ; Copy digits forward into rsi
    inc r8
    mov rax, rcx
    xor edx, edx
.copy:
    cmp rdx, rcx
    jae .done
    mov r10b, [r8 + rdx]
    mov [rsi + rdx], r10b
    inc rdx
    jmp .copy
.done:
    mov byte [rsi + rcx], 0
    add rsp, 32
    ret

; ----------------------------------------------------------------------------
; i64_to_dec(rdi=val, rsi=buf) -> rax = length
; ----------------------------------------------------------------------------
i64_to_dec:
    test rdi, rdi
    jns u64_to_dec
    mov byte [rsi], '-'
    inc rsi
    neg rdi
    call u64_to_dec
    inc rax
    ret

; ----------------------------------------------------------------------------
; u64_to_hex(rdi=val, rsi=buf, rdx=min_digits) -> rax = length
; ----------------------------------------------------------------------------
u64_to_hex:
    sub rsp, 32
    lea r9, [rel hex_digits]
    mov rax, rdi
    lea r8, [rsp + 31]
    xor ecx, ecx
    cmp rdx, 1
    jge .loop
    mov rdx, 1
.loop:
    mov r10, rax
    and r10d, 0xF
    mov r10b, [r9 + r10]
    mov [r8], r10b
    dec r8
    inc rcx
    shr rax, 4
    test rax, rax
    jnz .loop
    cmp rcx, rdx
    jb .loop
    inc r8
    mov rax, rcx
    xor r10d, r10d
.copy:
    cmp r10, rcx
    jae .done
    mov r11b, [r8 + r10]
    mov [rsi + r10], r11b
    inc r10
    jmp .copy
.done:
    mov byte [rsi + rcx], 0
    add rsp, 32
    ret

; ----------------------------------------------------------------------------
; dec_to_i64(rdi=buf, rsi=len, rdx=out_val_ptr) -> rax = chars consumed
; ----------------------------------------------------------------------------
dec_to_i64:
    xor r8, r8                  ; idx
    xor r9d, r9d                ; neg flag
    xor rax, rax                ; acc
    ; skip leading spaces
.ws:
    cmp r8, rsi
    jae .finish
    movzx ecx, byte [rdi + r8]
    cmp cl, ' '
    je .ws_inc
    cmp cl, 9
    je .ws_inc
    jmp .sign
.ws_inc:
    inc r8
    jmp .ws
.sign:
    cmp cl, '-'
    jne .plus
    mov r9d, 1
    inc r8
    jmp .digits
.plus:
    cmp cl, '+'
    jne .digits
    inc r8
.digits:
    mov r10, r8                 ; start of digits
.dloop:
    cmp r8, rsi
    jae .finish
    movzx ecx, byte [rdi + r8]
    sub ecx, '0'
    cmp ecx, 9
    ja .finish
    imul rax, 10
    add rax, rcx
    inc r8
    jmp .dloop
.finish:
    test r9d, r9d
    jz .store
    neg rax
.store:
    test rdx, rdx
    jz .ret
    mov [rdx], rax
.ret:
    mov rax, r8
    ret

; ----------------------------------------------------------------------------
; hex_to_u64(rdi=buf, rsi=len, rdx=out_val_ptr) -> rax = chars consumed
; ----------------------------------------------------------------------------
hex_to_u64:
    xor r8, r8
    xor rax, rax
.ws:
    cmp r8, rsi
    jae .done
    movzx ecx, byte [rdi + r8]
    cmp cl, ' '
    je .ws_inc
    cmp cl, 9
    je .ws_inc
    jmp .loop
.ws_inc:
    inc r8
    jmp .ws
.loop:
    cmp r8, rsi
    jae .done
    movzx ecx, byte [rdi + r8]
    cmp cl, '0'
    jb .done
    cmp cl, '9'
    jbe .dig
    cmp cl, 'a'
    jb .upper
    cmp cl, 'f'
    ja .done
    sub ecx, 'a' - 10
    jmp .acc
.upper:
    cmp cl, 'A'
    jb .done
    cmp cl, 'F'
    ja .done
    sub ecx, 'A' - 10
    jmp .acc
.dig:
    sub ecx, '0'
.acc:
    shl rax, 4
    or rax, rcx
    inc r8
    jmp .loop
.done:
    test rdx, rdx
    jz .ret
    mov [rdx], rax
.ret:
    mov rax, r8
    ret

; ----------------------------------------------------------------------------
; url_parse(rdi=url_str, rsi=url_len, rdx=out_url_struct) -> rax = 0 ok, -1 err
; Parses http://, https://, file:// into Url struct. Strips #fragment.
; ----------------------------------------------------------------------------
url_parse:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                ; url_str
    mov r13, rsi                ; url_len
    mov rbx, rdx                ; out Url*

    ; Zero struct
    mov rdi, rbx
    mov rsi, URL_SIZE
    call mem_zero

    ; Trim leading whitespace
.trim_l:
    test r13, r13
    jz .fail
    movzx eax, byte [r12]
    cmp al, ' '
    je .tl_next
    cmp al, 9
    je .tl_next
    cmp al, 10
    je .tl_next
    cmp al, 13
    je .tl_next
    jmp .trim_r
.tl_next:
    inc r12
    dec r13
    jmp .trim_l
.trim_r:
    test r13, r13
    jz .fail
    movzx eax, byte [r12 + r13 - 1]
    cmp al, ' '
    je .tr_next
    cmp al, 9
    je .tr_next
    cmp al, 10
    je .tr_next
    cmp al, 13
    je .tr_next
    jmp .strip_frag
.tr_next:
    dec r13
    jmp .trim_r

.strip_frag:
    ; Truncate at '#'
    mov rdi, r12
    mov rsi, r13
    mov edx, '#'
    call str_find_char
    test rax, rax
    js .check_scheme
    mov r13, rax

.check_scheme:
    ; Check "https://"
    cmp r13, 8
    jb .chk_http
    mov rdi, r12
    lea rsi, [rel str_https_pre]
    mov edx, 8
    call str_casecmp
    test rax, rax
    jnz .chk_http
    mov dword [rbx + URL_SCHEME], SCHEME_HTTPS
    mov dword [rbx + URL_PORT], 443
    add r12, 8
    sub r13, 8
    jmp .parse_authority

.chk_http:
    cmp r13, 7
    jb .chk_file
    mov rdi, r12
    lea rsi, [rel str_http_pre]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .chk_file
    mov dword [rbx + URL_SCHEME], SCHEME_HTTP
    mov dword [rbx + URL_PORT], 80
    add r12, 7
    sub r13, 7
    jmp .parse_authority

.chk_file:
    cmp r13, 7
    jb .fail
    mov rdi, r12
    lea rsi, [rel str_file_pre]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .fail
    mov dword [rbx + URL_SCHEME], SCHEME_FILE
    mov dword [rbx + URL_PORT], 0
    add r12, 7
    sub r13, 7
    ; Entire remainder is path
    cmp r13, PATH_MAX_LEN - 1
    jb .file_len_ok
    mov r13, PATH_MAX_LEN - 1
.file_len_ok:
    lea rdi, [rbx + URL_PATH]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    mov byte [rbx + URL_PATH + r13], 0
    mov [rbx + URL_PATH_LEN], r13d
    xor eax, eax
    jmp .ret

.parse_authority:
    ; Find first '/' or '?' to split host[:port] from path
    xor r14, r14                ; i = 0
.find_slash:
    cmp r14, r13
    jae .auth_end
    movzx eax, byte [r12 + r14]
    cmp al, '/'
    je .auth_end
    cmp al, '?'
    je .auth_end
    inc r14
    jmp .find_slash
.auth_end:
    ; Authority is r12[0..r14)
    test r14, r14
    jz .fail
    ; Check for ':' (port) inside authority
    mov rdi, r12
    mov rsi, r14
    mov edx, ':'
    call str_find_char
    test rax, rax
    js .no_port
    mov r15, rax                ; host_len = colon idx
    ; Parse port after colon
    lea rdi, [r12 + r15 + 1]
    mov rsi, r14
    sub rsi, r15
    dec rsi
    sub rsp, 16
    mov rdx, rsp
    call dec_to_i64
    mov eax, [rsp]
    add rsp, 16
    test eax, eax
    jle .fail
    cmp eax, 65535
    ja .fail
    mov [rbx + URL_PORT], eax
    jmp .copy_host
.no_port:
    mov r15, r14
.copy_host:
    test r15, r15
    jz .fail
    cmp r15, HOST_MAX_LEN - 1
    jae .fail
    lea rdi, [rbx + URL_HOST]
    mov rsi, r12
    mov rdx, r15
    call mem_copy
    mov byte [rbx + URL_HOST + r15], 0
    mov [rbx + URL_HOST_LEN], r15d

    ; Copy path
    mov rcx, r13
    sub rcx, r14                ; rem path len
    test rcx, rcx
    jz .default_path
    cmp byte [r12 + r14], '?'
    je .query_only
    cmp rcx, PATH_MAX_LEN - 1
    jb .plen_ok
    mov rcx, PATH_MAX_LEN - 1
.plen_ok:
    mov [rbx + URL_PATH_LEN], ecx
    lea rdi, [rbx + URL_PATH]
    lea rsi, [r12 + r14]
    mov rdx, rcx
    call mem_copy
    mov eax, [rbx + URL_PATH_LEN]
    mov byte [rbx + URL_PATH + rax], 0
    xor eax, eax
    jmp .ret

.query_only:
    ; Prepend '/' before '?...'
    cmp rcx, PATH_MAX_LEN - 2
    jb .qlen_ok
    mov rcx, PATH_MAX_LEN - 2
.qlen_ok:
    mov byte [rbx + URL_PATH], '/'
    lea rdi, [rbx + URL_PATH + 1]
    lea rsi, [r12 + r14]
    mov rdx, rcx
    push rcx
    call mem_copy
    pop rcx
    inc rcx
    mov [rbx + URL_PATH_LEN], ecx
    mov byte [rbx + URL_PATH + rcx], 0
    xor eax, eax
    jmp .ret

.default_path:
    mov byte [rbx + URL_PATH], '/'
    mov byte [rbx + URL_PATH + 1], 0
    mov dword [rbx + URL_PATH_LEN], 1
    xor eax, eax
    jmp .ret

.fail:
    mov rax, -1
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; url_resolve(rdi=base_url_struct, rsi=rel_str, rdx=rel_len, rcx=out_buf, r8=out_cap) -> rax = out_len
; Resolves absolute, protocol-relative (//), root-relative (/), query (?...),
; and directory-relative URLs against base_url_struct.
; ----------------------------------------------------------------------------
url_resolve:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; base Url*
    mov r12, rsi                ; rel_str
    mov r13, rdx                ; rel_len
    mov r14, rcx                ; out_buf
    mov r15, r8                 ; out_cap
    dec r15                     ; leave room for NUL

    ; Guard against NULL rel_str pointer
    test r12, r12
    jz .empty_rel

    ; Trim leading whitespace from rel
.tl:
    test r13, r13
    jz .empty_rel
    movzx eax, byte [r12]
    cmp al, ' '
    je .tl_inc
    cmp al, 9
    je .tl_inc
    cmp al, 10
    je .tl_inc
    cmp al, 13
    je .tl_inc
    jmp .check_abs
.tl_inc:
    inc r12
    dec r13
    jmp .tl

.check_abs:
    ; Check http://, https://, file://
    cmp r13, 8
    jb .chk_abs_7
    mov rdi, r12
    lea rsi, [rel str_https_pre]
    mov edx, 8
    call str_casecmp
    test rax, rax
    jz .copy_raw
.chk_abs_7:
    cmp r13, 7
    jb .chk_proto_rel
    mov rdi, r12
    lea rsi, [rel str_http_pre]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jz .copy_raw
    mov rdi, r12
    lea rsi, [rel str_file_pre]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jz .copy_raw

.chk_proto_rel:
    ; Check "//host/..."
    cmp r13, 2
    jb .chk_root_rel
    cmp word [r12], "//"
    jne .chk_root_rel
    ; Emit base scheme + ":" + rel
    xor r8, r8                  ; out_pos
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTP
    je .pr_http
    mov dword [r14], "http"
    mov word [r14 + 4], "s:"
    mov r8, 6
    jmp .pr_append
.pr_http:
    mov dword [r14], "http"
    mov byte [r14 + 4], ':'
    mov r8, 5
.pr_append:
    mov rdx, r15
    sub rdx, r8
    cmp r13, rdx
    cmovb rdx, r13
    lea rdi, [r14 + r8]
    mov rsi, r12
    push rdx
    push r8
    call mem_copy
    pop r8
    pop rdx
    add r8, rdx
    mov byte [r14 + r8], 0
    mov rax, r8
    jmp .ret

.copy_raw:
    cmp r13, r15
    cmova r13, r15
    mov rdi, r14
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    mov byte [r14 + r13], 0
    mov rax, r13
    jmp .ret

.empty_rel:
    ; Just reconstruct base URL
    xor r13, r13

.chk_root_rel:
    ; First emit scheme://host[:port] into r14
    xor r8, r8                  ; out_pos
    mov eax, [rbx + URL_SCHEME]
    cmp eax, SCHEME_FILE
    je .emit_file_pre
    cmp eax, SCHEME_HTTP
    je .emit_http_pre
    ; https://
    mov dword [r14], "http"
    mov dword [r14 + 4], "s://"
    mov r8, 8
    jmp .emit_host
.emit_http_pre:
    mov dword [r14], "http"
    mov dword [r14 + 4], ":// "
    mov r8, 7
    jmp .emit_host
.emit_file_pre:
    mov dword [r14], "file"
    mov dword [r14 + 4], ":// "
    mov r8, 7
    jmp .emit_path

.emit_host:
    mov ecx, [rbx + URL_HOST_LEN]
    mov rdx, r15
    sub rdx, r8
    cmp rcx, rdx
    cmova rcx, rdx
    lea rdi, [r14 + r8]
    lea rsi, [rbx + URL_HOST]
    mov rdx, rcx
    push rcx
    push r8
    call mem_copy
    pop r8
    pop rcx
    add r8, rcx
    ; Emit :port if non-default
    mov eax, [rbx + URL_PORT]
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .chk_http_port
    cmp eax, 443
    je .emit_path
    jmp .write_port
.chk_http_port:
    cmp eax, 80
    je .emit_path
.write_port:
    cmp r8, r15
    jae .finish_pos
    mov byte [r14 + r8], ':'
    inc r8
    sub rsp, 32
    mov edi, eax
    mov rsi, rsp
    push r8
    call u64_to_dec
    pop r8
    mov rcx, rax
    mov rdx, r15
    sub rdx, r8
    cmp rcx, rdx
    cmova rcx, rdx
    lea rdi, [r14 + r8]
    mov rsi, rsp
    mov rdx, rcx
    push rcx
    push r8
    call mem_copy
    pop r8
    pop rcx
    add rsp, 32
    add r8, rcx

.emit_path:
    ; Strip leading "./" segments from directory-relative URLs (e.g. "./_app/...")
.strip_dot_slash:
    cmp r13, 2
    jb .after_dot_slash
    cmp word [r12], "./"
    jne .after_dot_slash
    add r12, 2
    sub r13, 2
    jmp .strip_dot_slash
.after_dot_slash:
    test r13, r13
    jz .emit_base_path
    cmp byte [r12], '/'
    je .append_rel
    cmp byte [r12], '?'
    je .append_base_no_query
    ; Directory-relative: copy base path up to and including last '/'
    mov ecx, [rbx + URL_PATH_LEN]
    lea rsi, [rbx + URL_PATH]
    ; Strip query from base path first
    xor r9d, r9d
    xor r10d, r10d              ; last slash pos + 1
.find_dir:
    cmp r9d, ecx
    jae .got_dir
    movzx eax, byte [rsi + r9]
    cmp al, '?'
    je .got_dir
    cmp al, '/'
    jne .fd_next
    lea r10d, [r9d + 1]
.fd_next:
    inc r9d
    jmp .find_dir
.got_dir:
    test r10d, r10d
    jnz .copy_dir
    ; No slash in base path -> emit '/'
    cmp r8, r15
    jae .finish_pos
    mov byte [r14 + r8], '/'
    inc r8
    jmp .append_rel
.copy_dir:
    mov rdx, r15
    sub rdx, r8
    cmp r10, rdx
    cmova r10, rdx
    lea rdi, [r14 + r8]
    lea rsi, [rbx + URL_PATH]
    mov rdx, r10
    push r10
    push r8
    call mem_copy
    pop r8
    pop r10
    add r8, r10
    jmp .append_rel

.append_base_no_query:
    mov ecx, [rbx + URL_PATH_LEN]
    lea rsi, [rbx + URL_PATH]
    xor r9d, r9d
.fq:
    cmp r9d, ecx
    jae .fq_done
    cmp byte [rsi + r9], '?'
    je .fq_done
    inc r9d
    jmp .fq
.fq_done:
    mov rdx, r15
    sub rdx, r8
    cmp r9, rdx
    cmova r9, rdx
    lea rdi, [r14 + r8]
    lea rsi, [rbx + URL_PATH]
    mov rdx, r9
    push r9
    push r8
    call mem_copy
    pop r8
    pop r9
    add r8, r9
    jmp .append_rel

.emit_base_path:
    mov ecx, [rbx + URL_PATH_LEN]
    mov rdx, r15
    sub rdx, r8
    cmp rcx, rdx
    cmova rcx, rdx
    lea rdi, [r14 + r8]
    lea rsi, [rbx + URL_PATH]
    mov rdx, rcx
    push rcx
    push r8
    call mem_copy
    pop r8
    pop rcx
    add r8, rcx
    jmp .finish_pos

.append_rel:
    mov rdx, r15
    sub rdx, r8
    cmp r13, rdx
    cmova r13, rdx
    lea rdi, [r14 + r8]
    mov rsi, r12
    mov rdx, r13
    push r13
    push r8
    call mem_copy
    pop r8
    pop r13
    add r8, r13

.finish_pos:
    mov byte [r14 + r8], 0
    mov rax, r8
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; url_encode(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap) -> rax = out_len
; ----------------------------------------------------------------------------
url_encode:
    xor r8, r8                  ; in idx
    xor r9, r9                  ; out idx
    lea r10, [rel hex_digits_uc]  ; uppercase like WHATWG/Chrome
    dec rcx                     ; reserve NUL
.loop:
    cmp r8, rsi
    jae .done
    movzx eax, byte [rdi + r8]
    ; Safe: A-Z a-z 0-9 - _ . * (WHATWG application/x-www-form-urlencoded)
    cmp al, 'A'
    jb .chk_dig
    cmp al, 'Z'
    jbe .safe
    cmp al, 'a'
    jb .chk_special
    cmp al, 'z'
    jbe .safe
    jmp .esc
.chk_dig:
    cmp al, '0'
    jb .chk_special2
    cmp al, '9'
    jbe .safe
    jmp .esc
.chk_special:
    cmp al, '_'
    je .safe
    jmp .esc
.chk_special2:
    cmp al, '-'
    je .safe
    cmp al, '.'
    je .safe
    cmp al, '*'                 ; WHATWG form-urlencoded keeps * and escapes ~
    je .safe
    cmp al, ' '
    je .space
    jmp .esc
.space:
    cmp r9, rcx
    jae .done
    mov byte [rdx + r9], '+'
    inc r9
    inc r8
    jmp .loop
.safe:
    cmp r9, rcx
    jae .done
    mov [rdx + r9], al
    inc r9
    inc r8
    jmp .loop
.esc:
    lea r11, [r9 + 3]
    cmp r11, rcx
    ja .done
    mov byte [rdx + r9], '%'
    mov r11d, eax
    shr r11d, 4
    and r11d, 0xF
    mov r11b, [r10 + r11]
    mov [rdx + r9 + 1], r11b
    and eax, 0xF
    mov al, [r10 + rax]
    mov [rdx + r9 + 2], al
    add r9, 3
    inc r8
    jmp .loop
.done:
    mov byte [rdx + r9], 0
    mov rax, r9
    ret

; ----------------------------------------------------------------------------
; print_str(rdi=fd, rsi=ptr, rdx=len)
; ----------------------------------------------------------------------------
print_str:
    jmp sys_write_all

; ----------------------------------------------------------------------------
; print_cstr(rdi=fd, rsi=cstr)
; ----------------------------------------------------------------------------
print_cstr:
    push rdi
    push rsi
    mov rdi, rsi
    call str_len
    mov rdx, rax
    pop rsi
    pop rdi
    jmp sys_write_all

; ----------------------------------------------------------------------------
; print_u64(rdi=fd, rsi=val)
; ----------------------------------------------------------------------------
print_u64:
    push rbx
    sub rsp, 32
    mov rbx, rdi
    mov rdi, rsi
    mov rsi, rsp
    call u64_to_dec
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, rax
    call sys_write_all
    add rsp, 32
    pop rbx
    ret
