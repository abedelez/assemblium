; src/js/forms.asm - HTML forms for the JS VM
;
;   - URLSearchParams / FormData methods, constructors, x-www-form-urlencoded
;     and multipart/form-data encoding
;   - new FormData(form): the successful controls of a form
;   - form.elements / form.length, select.value / selectedIndex / options /
;     selectedOptions, option.value / selected / text, control.form
;   - form.submit(), form.requestSubmit(), submit-button click(): they only
;     record a request (js_take_nav); the browser loop navigates later, because
;     the JS VM is freed when a page changes.
;   - body / Content-Type helpers for fetch() and XMLHttpRequest
;
; Constants below must stay synchronized with src/js/vm.asm.

%include "syscall.inc"
%include "abi.inc"

extern mem_copy, str_eq, str_eq_ci, sys_getrandom, i64_to_dec
extern dom_get_attr, dom_set_attr, dom_get_text_content
extern vm_arena_alloc, vm_arena_strdup
extern vm_harr_new, vm_harr_push, vm_harr_get, vm_harr_set
extern vm_hobj_new, vm_hobj_set, vm_hobj_get, vm_hobj_has_own
extern js_call_val, val_to_str, val_copy, val_set_null, val_set_js_null
extern es_dispatch_event

global forms_urlsp_method, forms_ctor, forms_urlsp_parse, forms_spread
global forms_dom_get, forms_dom_set, forms_dom_method, forms_after_click
global forms_encode_body, forms_find_ct, forms_xhr_set_header, forms_xhr_get_ct
global js_take_nav, forms_reset

%define JVT_NULL        0
%define JVT_INT         1
%define JVT_STR         2
%define JVT_BOOL        3
%define JVT_NODE        4
%define JVT_HOBJ        8
%define JVT_ARR         9

%define VAL_TYPE        0
%define VAL_DATA        8
%define VAL_LEN         16
%define VAL_SIZE        24

%define PF_ARGS         0
%define PF_OBJ          384
%define PF_MPTR         432
%define PF_MLEN         440
%define PF_ARGC         448

%define OBJF_URLSP      0x1000
%define OBJF_FORMDATA   0x2000
%define OBJF_EVENT      0x00200000
%define OBJF_HEADERS    0x01000000

%define PROP_KEY_PTR    0
%define PROP_KEY_LEN    8
%define PROP_VAL        16
%define PROP_SIZE       40
%define HOBJ_PROP_COUNT 0
%define HOBJ_FLAGS      4
%define HOBJ_EXTRA      8
%define HOBJ_EXTRA2     16
%define HOBJ_PROPS      24
%define HOBJ_SIZE       3872
%define HOBJ_MAX_PROPS  96
%define HARR_LEN        0
%define HARR_DATA       8
%define VM_MAX_OBJS     16384
%define NODE_COMMENT_UNUSED 0
%define VM_DOC          0
%define VM_ARRS_OFF     3689728
%define VM_OBJS_OFF     4288512

section .rodata
fs_hex:         db "0123456789ABCDEF"
fs_m_toString:  db "toString", 0
fs_m_append:    db "append", 0
fs_m_set:       db "set", 0
fs_m_get:       db "get", 0
fs_m_getAll:    db "getAll", 0
fs_m_has:       db "has", 0
fs_m_delete:    db "delete", 0
fs_m_forEach:   db "forEach", 0
fs_m_keys:      db "keys", 0
fs_m_values:    db "values", 0
fs_m_entries:   db "entries", 0
fs_a_name:      db "name", 0
fs_a_id:        db "id", 0
fs_a_type:      db "type", 0
fs_a_value:     db "value", 0
fs_a_checked:   db "checked", 0
fs_a_disabled:  db "disabled", 0
fs_a_selected:  db "selected", 0
fs_a_multiple:  db "multiple", 0
fs_t_submit:    db "submit", 0
fs_t_image:     db "image", 0
fs_t_reset:     db "reset", 0
fs_t_button:    db "button", 0
fs_t_file:      db "file", 0
fs_t_checkbox:  db "checkbox", 0
fs_t_radio:     db "radio", 0
fs_s_on:        db "on", 0
fs_s_option:    db "option", 0
fs_p_elements:  db "elements", 0
fs_p_length:    db "length", 0
fs_p_value:     db "value", 0
fs_p_selIndex:  db "selectedIndex", 0
fs_p_options:   db "options", 0
fs_p_selOpts:   db "selectedOptions", 0
fs_p_form:      db "form", 0
fs_p_selected:  db "selected", 0
fs_p_text:      db "text", 0
fs_p_index:     db "index", 0
fs_p_type:      db "type", 0
fs_p_bubbles:   db "bubbles", 0
fs_p_cancel:    db "cancelable", 0
fs_p_submitter: db "submitter", 0
fs_m_submit:    db "submit", 0
fs_m_reqSubmit: db "requestSubmit", 0
fs_ct_urlenc:   db "application/x-www-form-urlencoded;charset=UTF-8", 0
fs_ct_text:     db "text/plain;charset=UTF-8", 0
fs_ct_mp:       db "multipart/form-data; boundary=", 0
fs_h_ctype:     db "content-type", 0
fs_k_ct:        db "__ct", 0
fs_dd:          db "--", 0
fs_cd1:         db 13, 10, "Content-Disposition: form-data; name=", 34
fs_cd1_len      equ $ - fs_cd1
fs_cd2:         db 34, 13, 10, 13, 10
fs_cd2_len      equ $ - fs_cd2

section .bss
fs_nav_form:    resd 1          ; form node index + 1 (0 = no request)

section .text

; ----------------------------------------------------------------------------
; Navigation request (set by form.submit() & co, taken by the browser loop)
; ----------------------------------------------------------------------------
; js_take_nav() -> eax = form node index, or -1 when nothing was requested
js_take_nav:
    mov eax, [rel fs_nav_form]
    mov dword [rel fs_nav_form], 0
    dec eax
    ret

; forms_reset(): a new VM starts, so an old request is stale
forms_reset:
    mov dword [rel fs_nav_form], 0
    ret

; ----------------------------------------------------------------------------
; fs_pct_enc(rdi=src, rsi=len, rdx=dst) -> rax = out length
; application/x-www-form-urlencoded byte serializer: space -> '+', keep
; A-Z a-z 0-9 * - . _ and escape everything else.
; ----------------------------------------------------------------------------
fs_pct_enc:
    xor eax, eax
    xor ecx, ecx
    lea r8, [rel fs_hex]
.l:
    cmp rcx, rsi
    jae .ret
    movzx r9d, byte [rdi + rcx]
    inc rcx
    cmp r9b, '0'
    jb .special
    cmp r9b, '9'
    jbe .safe
    cmp r9b, 'A'
    jb .esc
    cmp r9b, 'Z'
    jbe .safe
    cmp r9b, '_'
    je .safe
    cmp r9b, 'a'
    jb .esc
    cmp r9b, 'z'
    jbe .safe
    jmp .esc
.special:
    cmp r9b, ' '
    je .plus
    cmp r9b, '*'
    je .safe
    cmp r9b, '-'
    je .safe
    cmp r9b, '.'
    je .safe
.esc:
    mov byte [rdx + rax], '%'
    mov r10d, r9d
    shr r10d, 4
    mov r10b, [r8 + r10]
    mov [rdx + rax + 1], r10b
    and r9d, 15
    mov r9b, [r8 + r9]
    mov [rdx + rax + 2], r9b
    add rax, 3
    jmp .l
.plus:
    mov byte [rdx + rax], '+'
    inc rax
    jmp .l
.safe:
    mov [rdx + rax], r9b
    inc rax
    jmp .l
.ret:
    ret

; fs_hexval(al) -> eax = 0..15 or -1
fs_hexval:
    movzx eax, al
    sub eax, '0'
    cmp eax, 9
    jbe .ok
    sub eax, 'A' - '0'
    cmp eax, 5
    jbe .a
    sub eax, 'a' - 'A'
    cmp eax, 5
    ja .bad
.a:
    add eax, 10
.ok:
    ret
.bad:
    mov eax, -1
    ret

; fs_pct_dec(rdi=src, rsi=len, rdx=dst) -> rax = out length ('+' -> space, %XX)
fs_pct_dec:
    push rbx
    push r12
    xor ebx, ebx                ; in
    xor r12d, r12d              ; out
.l:
    cmp rbx, rsi
    jae .ret
    movzx eax, byte [rdi + rbx]
    inc rbx
    cmp al, '+'
    jne .pct
    mov al, ' '
    jmp .put
.pct:
    cmp al, '%'
    jne .put
    lea rcx, [rbx + 2]
    cmp rcx, rsi
    ja .lit
    mov al, [rdi + rbx]
    call fs_hexval
    test eax, eax
    js .lit
    mov r8d, eax
    mov al, [rdi + rbx + 1]
    call fs_hexval
    test eax, eax
    js .lit
    shl r8d, 4
    or eax, r8d
    add rbx, 2
    jmp .put
.lit:
    mov al, '%'
.put:
    mov [rdx + r12], al
    inc r12
    jmp .l
.ret:
    mov rax, r12
    pop r12
    pop rbx
    ret

; fs_push_str(rdi=vm, esi=arr, rdx=ptr, rcx=len): push a JS string (ptr must stay valid)
fs_push_str:
    sub rsp, 24
    mov dword [rsp + VAL_TYPE], JVT_STR
    mov [rsp + VAL_DATA], rdx
    mov [rsp + VAL_LEN], rcx
    mov rdx, rsp
    call vm_harr_push
    add rsp, 24
    ret

; fs_push_dup(rdi=vm, esi=arr, rdx=ptr, rcx=len): copy into the arena, then push
fs_push_dup:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12d, esi
    mov r13, rcx
    mov rsi, rdx
    mov rdx, rcx
    call vm_arena_strdup
    mov rdx, rax
    mov rdi, rbx
    mov esi, r12d
    mov rcx, r13
    call fs_push_str
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_push_val(rdi=vm, esi=arr, rdx=val*): stringify any value, copy, push
fs_push_val:
    push rbx
    push r12
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi
    mov rsi, rdx
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, r12d
    mov rdx, [rsp]
    mov rcx, [rsp + 8]
    call fs_push_dup
    add rsp, 24
    pop r12
    pop rbx
    ret

; fs_elem(rdx=HARR data ptr, rax=byte offset) -> rdi = string ptr, rsi = length (0, 0 unless the element is a string)
fs_elem:
    xor edi, edi
    xor esi, esi
    cmp dword [rdx + rax + VAL_TYPE], JVT_STR
    jne .r
    mov rdi, [rdx + rax + VAL_DATA]
    mov rsi, [rdx + rax + VAL_LEN]
.r:
    ret

; fs_push_kv(rdi=vm, esi=keys, edx=vals, rcx=key val*, r8=value val*)
; Both arguments become strings BEFORE anything is pushed: toString()/valueOf() run page JS that may
; touch these arrays, and a half-pushed pair would leave the two arrays with different lengths.
fs_push_kv:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 56                 ; [0..23] key str, [24..47] value str
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14, r8
    mov rsi, rcx
    lea rdx, [rsp]
    call fs_str_val
    mov rdi, rbx
    mov rsi, r14
    lea rdx, [rsp + 24]
    call fs_str_val
    cmp qword [rsp + VAL_DATA], 0   ; arena full: push nothing
    je .ret
    cmp qword [rsp + 24 + VAL_DATA], 0
    je .ret
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call vm_harr_push
    test eax, eax
    jz .ret
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rsp + 24]
    call vm_harr_push
    test eax, eax
    jnz .ret
    mov rdi, rbx                ; the value did not fit: take the key back
    mov esi, r12d
    call fs_harr
    mov rdi, rax
    mov esi, [rax + HARR_LEN]
    dec esi
    call fs_remove
.ret:
    add rsp, 56
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_harr(rdi=vm, esi=arr) -> rax = HARR*
fs_harr:
    mov esi, esi
    shl rsi, 5
    lea rax, [rdi + VM_ARRS_OFF + rsi]
    ret

; ----------------------------------------------------------------------------
; forms_urlsp_parse(rdi=vm, esi=keys, edx=vals, rcx=str, r8=len)
; Parse "a=1&b=2" (a leading '?' is skipped) with percent decoding.
; ----------------------------------------------------------------------------
forms_urlsp_parse:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdi
    mov [rsp], esi
    mov [rsp + 4], edx
    mov r12, rcx                ; cursor
    lea r13, [rcx + r8]         ; end
    cmp r12, r13
    jae .done
    cmp byte [r12], '?'
    jne .seg
    inc r12
.seg:
    cmp r12, r13
    jae .done
    mov r14, r12                ; segment start
.find_amp:
    cmp r12, r13
    jae .have
    cmp byte [r12], '&'
    je .have
    inc r12
    jmp .find_amp
.have:
    mov r15, r12                ; segment end
    cmp r12, r13
    jae .noskip
    inc r12                     ; skip '&'
.noskip:
    cmp r14, r15
    je .seg                     ; empty segment
    mov rax, r14                ; find '='
.find_eq:
    cmp rax, r15
    jae .no_eq
    cmp byte [rax], '='
    je .got_eq
    inc rax
    jmp .find_eq
.no_eq:
    mov [rsp + 8], r15          ; name end
    mov [rsp + 16], r15         ; value start (empty)
    jmp .push
.got_eq:
    mov [rsp + 8], rax
    inc rax
    mov [rsp + 16], rax
.push:
    ; name
    mov rsi, [rsp + 8]
    sub rsi, r14
    lea rax, [rsi + 1]
    push rsi
    mov rdi, rbx
    mov rsi, rax
    call vm_arena_alloc
    pop rsi
    mov rdi, r14
    mov rdx, rax
    push rax
    call fs_pct_dec
    pop rdx
    mov byte [rdx + rax], 0
    mov rcx, rax
    mov rdi, rbx
    mov esi, [rsp]
    call fs_push_str
    ; value
    mov rdi, [rsp + 16]
    mov rsi, r15
    sub rsi, rdi
    lea rax, [rsi + 1]
    push rsi
    push rdi
    mov rdi, rbx
    mov rsi, rax
    call vm_arena_alloc
    pop rdi
    pop rsi
    mov rdx, rax
    push rax
    call fs_pct_dec
    pop rdx
    mov byte [rdx + rax], 0
    mov rcx, rax
    mov rdi, rbx
    mov esi, [rsp + 4]
    call fs_push_str
    jmp .seg
.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fs_serialize(rdi=vm, esi=keys, edx=vals) -> rax = ptr (arena, NUL-terminated), rdx = len
; ----------------------------------------------------------------------------
fs_serialize:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16
    mov rbx, rdi
    call fs_harr                ; rdi=vm, esi=keys
    mov r12, rax
    mov rdi, rbx
    mov esi, edx
    call fs_harr
    mov r13, rax
    mov eax, [r12 + HARR_LEN]   ; entries = min(keys, vals): never read past either array
    mov edx, [r13 + HARR_LEN]
    cmp eax, edx
    cmova eax, edx
    mov [rsp + 8], eax
    ; size = 1 + sum(3*klen + 3*vlen + 2)
    mov r14d, 1
    xor ecx, ecx
.sz:
    cmp ecx, [rsp + 8]
    jae .alloc
    imul rax, rcx, VAL_SIZE
    mov rdx, [r12 + HARR_DATA]
    call fs_elem
    lea r14, [r14 + rsi * 2 + 2]
    add r14, rsi
    mov rdx, [r13 + HARR_DATA]
    call fs_elem
    lea r14, [r14 + rsi * 2]
    add r14, rsi
    inc ecx
    jmp .sz
.alloc:
    mov rdi, rbx
    mov rsi, r14
    call vm_arena_alloc
    test rax, rax
    jz .fail
    mov r14, rax                ; base
    xor r15d, r15d              ; out pos
    xor ecx, ecx
    mov [rsp], rcx
.loop:
    mov ecx, [rsp]
    cmp ecx, [rsp + 8]
    jae .fin
    test ecx, ecx
    jz .key
    mov byte [r14 + r15], '&'
    inc r15
.key:
    imul rax, rcx, VAL_SIZE
    mov rdx, [r12 + HARR_DATA]
    call fs_elem
    lea rdx, [r14 + r15]
    call fs_pct_enc
    add r15, rax
    mov byte [r14 + r15], '='
    inc r15
    mov ecx, [rsp]
    imul rax, rcx, VAL_SIZE
    mov rdx, [r13 + HARR_DATA]
    call fs_elem
    lea rdx, [r14 + r15]
    call fs_pct_enc
    add r15, rax
    inc dword [rsp]
    jmp .loop
.fin:
    mov byte [r14 + r15], 0
    mov rax, r14
    mov rdx, r15
    jmp .ret
.fail:
    xor eax, eax
    xor edx, edx
.ret:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fs_multipart(rdi=vm, esi=keys, edx=vals) -> rax = body ptr, rdx = body len,
;                                              rcx = Content-Type string (NUL-terminated)
; Text parts only: this engine has no Blob/File objects.
; ----------------------------------------------------------------------------
fs_multipart:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    mov rbx, rdi
    mov [rsp], esi
    mov [rsp + 4], edx
    ; boundary = "----AssembliumFormBoundary" + 16 hex digits of random
    lea rdi, [rsp + 16]
    mov esi, 8
    xor edx, edx
    call sys_getrandom
    mov rdi, rbx
    mov esi, 128
    call vm_arena_alloc
    test rax, rax
    jz .fail
    mov r14, rax                ; r14 = boundary string "----...XXXXXXXXXXXXXXXX"
    mov dword [r14], '----'
    mov dword [r14 + 4], 'Asse'
    mov dword [r14 + 8], 'mbli'
    mov dword [r14 + 12], 'umFo'
    mov dword [r14 + 16], 'rmBo'
    mov dword [r14 + 20], 'unda'
    mov word [r14 + 24], 'ry'
    lea rdi, [r14 + 26]
    lea r8, [rel fs_hex]
    xor ecx, ecx
.bd:
    movzx eax, byte [rsp + 16 + rcx]
    mov edx, eax
    shr edx, 4
    mov dl, [r8 + rdx]
    mov [rdi + rcx * 2], dl
    and eax, 15
    mov al, [r8 + rax]
    mov [rdi + rcx * 2 + 1], al
    inc ecx
    cmp ecx, 8
    jb .bd
    mov byte [r14 + 42], 0      ; boundary length = 42
    ; Content-Type string
    mov rdi, rbx
    mov esi, 96
    call vm_arena_alloc
    test rax, rax
    jz .fail
    mov r15, rax
    mov rdi, rax
    lea rsi, [rel fs_ct_mp]
    mov edx, 30
    call mem_copy
    lea rdi, [r15 + 30]
    mov rsi, r14
    mov edx, 43                 ; boundary + NUL
    call mem_copy
    mov [rsp + 8], r15          ; ct
    ; size = sum(2 + 42 + cd1 + 3*klen + cd2 + vlen + 2) + 2 + 42 + 4 + 1
    mov rdi, rbx
    mov esi, [rsp]
    call fs_harr
    mov r12, rax
    mov rdi, rbx
    mov esi, [rsp + 4]
    call fs_harr
    mov r13, rax
    mov eax, [r12 + HARR_LEN]   ; entries = min(keys, vals): never read past either array
    mov edx, [r13 + HARR_LEN]
    cmp eax, edx
    cmova eax, edx
    mov [rsp + 56], eax
    mov r15d, 64
    xor ecx, ecx
.sz:
    cmp ecx, [rsp + 56]
    jae .alloc
    imul rax, rcx, VAL_SIZE
    mov rdx, [r12 + HARR_DATA]
    call fs_elem
    lea r15, [r15 + rsi * 2 + 100]
    add r15, rsi
    mov rdx, [r13 + HARR_DATA]
    call fs_elem
    add r15, rsi
    inc ecx
    jmp .sz
.alloc:
    mov rdi, rbx
    mov rsi, r15
    call vm_arena_alloc
    test rax, rax
    jz .fail
    mov [rsp + 48], rax         ; body base
    mov r15, rax                ; write cursor
    xor ecx, ecx
    mov [rsp + 40], rcx         ; index
.part:
    mov ecx, [rsp + 40]
    cmp ecx, [rsp + 56]
    jae .close
    ; "--" boundary CRLF? Layout: --B CRLF Content-Disposition... CRLF CRLF value CRLF
    mov word [r15], '--'
    add r15, 2
    mov rdi, r15
    mov rsi, r14
    mov edx, 42
    call mem_copy
    add r15, 42
    ; fs_cd1 begins with CRLF
    mov rdi, r15
    lea rsi, [rel fs_cd1]
    mov edx, fs_cd1_len
    call mem_copy
    add r15, fs_cd1_len
    mov ecx, [rsp + 40]
    imul rax, rcx, VAL_SIZE
    mov rdx, [r12 + HARR_DATA]
    call fs_elem
    ; name: escape '"' -> %22, CR -> %0D, LF -> %0A
    xor ecx, ecx
.nm:
    cmp rcx, rsi
    jae .nm_done
    movzx eax, byte [rdi + rcx]
    inc rcx
    cmp al, 34
    je .nm_q
    cmp al, 13
    je .nm_cr
    cmp al, 10
    je .nm_lf
    mov [r15], al
    inc r15
    jmp .nm
.nm_q:
    mov dword [r15], '%22'
    jmp .nm_esc
.nm_cr:
    mov dword [r15], '%0D'
    jmp .nm_esc
.nm_lf:
    mov dword [r15], '%0A'
.nm_esc:
    add r15, 3
    jmp .nm
.nm_done:
    mov rdi, r15
    lea rsi, [rel fs_cd2]
    mov edx, fs_cd2_len
    call mem_copy
    add r15, fs_cd2_len
    mov ecx, [rsp + 40]
    imul rax, rcx, VAL_SIZE
    mov rdx, [r13 + HARR_DATA]
    call fs_elem
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, r15
    push rdx
    call mem_copy
    pop rdx
    add r15, rdx
    mov word [r15], 0x0A0D
    add r15, 2
    inc dword [rsp + 40]
    jmp .part
.close:
    mov word [r15], '--'
    add r15, 2
    mov rdi, r15
    mov rsi, r14
    mov edx, 42
    call mem_copy
    add r15, 42
    mov dword [r15], '--' | (13 << 16) | (10 << 24)
    add r15, 4
    mov byte [r15], 0
    mov rax, [rsp + 48]
    mov rdx, r15
    sub rdx, rax
    mov rcx, [rsp + 8]
    jmp .ret
.fail:
    xor eax, eax
    xor edx, edx
    xor ecx, ecx
.ret:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_find(rdi=HARR*, rsi=kptr, rdx=klen, ecx=start) -> eax = index or -1
fs_find:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, ecx
.l:
    cmp r14d, [rbx + HARR_LEN]
    jae .no
    imul rax, r14, VAL_SIZE
    mov rdx, [rbx + HARR_DATA]
    add rdx, rax
    cmp dword [rdx + VAL_TYPE], JVT_STR
    jne .n
    mov rdi, [rdx + VAL_DATA]
    mov rsi, [rdx + VAL_LEN]
    mov rdx, r12
    mov rcx, r13
    call str_eq
    test eax, eax
    jnz .hit
.n:
    inc r14d
    jmp .l
.hit:
    mov eax, r14d
    jmp .ret
.no:
    mov eax, -1
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_remove(rdi=HARR*, esi=idx): delete one element, shifting the rest down
fs_remove:
    mov eax, [rdi + HARR_LEN]
    cmp esi, eax
    jae .ret
    dec eax
    mov [rdi + HARR_LEN], eax
    sub eax, esi                ; elements after idx
    imul rdx, rax, VAL_SIZE
    imul rcx, rsi, VAL_SIZE
    mov rax, [rdi + HARR_DATA]
    lea rdi, [rax + rcx]
    lea rsi, [rdi + VAL_SIZE]
    jmp mem_copy
.ret:
    ret

; fs_str_val(rdi=vm, rsi=src val*, rdx=out val*): out = JS string copy of src
fs_str_val:
    push rbx
    push r12
    sub rsp, 24
    mov rbx, rdi
    mov r12, rdx
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    call vm_arena_strdup
    mov dword [r12 + VAL_TYPE], JVT_STR
    mov [r12 + VAL_DATA], rax
    mov rcx, [rsp + 8]
    mov [r12 + VAL_LEN], rcx
    add rsp, 24
    pop r12
    pop rbx
    ret

; fs_copy_arr(rdi=vm, esi=dst arr, edx=src arr): push every element of src to dst
fs_copy_arr:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    xor r14d, r14d
.l:
    mov rdi, rbx
    mov esi, r13d
    call fs_harr
    cmp r14d, [rax + HARR_LEN]
    jae .done
    mov rdi, rbx
    mov esi, r13d
    mov edx, r14d
    mov rcx, rsp
    call vm_harr_get
    mov rdi, rbx
    mov esi, r12d
    mov rdx, rsp
    call vm_harr_push
    inc r14d
    jmp .l
.done:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_snapshot_pairs(rdi=vm, esi=dst arr, edx=keys, ecx=vals): push [key, value] arrays
fs_snapshot_pairs:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; [0..23] val, [24..47] pair val, [48] pair id
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14d, ecx
    xor r15d, r15d
.l:
    mov rdi, rbx
    mov esi, r13d
    call fs_harr
    cmp r15d, [rax + HARR_LEN]
    jae .done
    mov rdi, rbx
    mov esi, 2
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 48], eax
    mov rdi, rbx
    mov esi, r13d
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 48]
    mov rdx, rsp
    call vm_harr_push
    mov rdi, rbx
    mov esi, r14d
    mov edx, r15d
    mov rcx, rsp
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 48]
    mov rdx, rsp
    call vm_harr_push
    mov dword [rsp + 24 + VAL_TYPE], JVT_ARR
    mov eax, [rsp + 48]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 24]
    call vm_harr_push
    inc r15d
    jmp .l
.done:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; forms_urlsp_method(rdi=vm, rsi=pf, rdx=out_val, rcx=hobj*)
; URLSearchParams and FormData: keys array = HOBJ_EXTRA, values array = HOBJ_EXTRA2
; ----------------------------------------------------------------------------
%macro FS_MATCH 3               ; name label, name length, target
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel %1]
    mov ecx, %2
    call str_eq
    test eax, eax
    jnz %3
%endmacro

; the key argument of get/has/set/getAll/delete -> [rsp+24] ptr, [rsp+32] len
%macro FS_KEY 0
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str
%endmacro

; first match of the key in the keys array from index %1 -> eax
%macro FS_FIND_KEY 1
    mov rdi, rbx
    mov esi, r14d
    call fs_harr
    mov rdi, rax
    mov rsi, [rsp + 24]
    mov rdx, [rsp + 32]
    mov ecx, %1
    call fs_find
%endmacro

; remove element [rsp+44] from both arrays
%macro FS_REMOVE_PAIR 0
    mov rdi, rbx
    mov esi, r14d
    call fs_harr
    mov rdi, rax
    mov esi, [rsp + 44]
    call fs_remove
    mov rdi, rbx
    mov esi, r15d
    call fs_harr
    mov rdi, rax
    mov esi, [rsp + 44]
    call fs_remove
%endmacro

forms_urlsp_method:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88                 ; [0..23] tmp val, [24] kptr, [32] klen, [40] idx, [44] idx2, [48] arr, [56] kind
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14d, [rcx + HOBJ_EXTRA]
    mov r15d, [rcx + HOBJ_EXTRA2]
    mov rdi, r13
    call val_set_null
    FS_MATCH fs_m_toString, 8, .toString
    FS_MATCH fs_m_append, 6, .append
    FS_MATCH fs_m_get, 3, .get
    FS_MATCH fs_m_set, 3, .set
    FS_MATCH fs_m_has, 3, .has
    FS_MATCH fs_m_getAll, 6, .getAll
    FS_MATCH fs_m_delete, 6, .delete
    FS_MATCH fs_m_forEach, 7, .forEach
    FS_MATCH fs_m_keys, 4, .keys
    FS_MATCH fs_m_values, 6, .values
    FS_MATCH fs_m_entries, 7, .entries
    jmp .done

.toString:
    mov rdi, rbx
    mov esi, r14d
    mov edx, r15d
    call fs_serialize
    test rax, rax
    jz .done
    mov dword [r13 + VAL_TYPE], JVT_STR
    mov [r13 + VAL_DATA], rax
    mov [r13 + VAL_LEN], rdx
    jmp .done

.append:
    cmp qword [r12 + PF_ARGC], 2
    jb .done
    mov rdi, rbx
    mov esi, r14d
    mov edx, r15d
    lea rcx, [r12 + PF_ARGS]
    lea r8, [r12 + PF_ARGS + VAL_SIZE]
    call fs_push_kv
    jmp .done

.get:
    FS_KEY
    FS_FIND_KEY 0
    test eax, eax
    js .ret_null
    mov rdi, rbx
    mov esi, r15d
    mov edx, eax
    mov rcx, r13
    call vm_harr_get
    jmp .done
.ret_null:
    mov rdi, r13
    call val_set_js_null
    jmp .done

.has:
    FS_KEY
    FS_FIND_KEY 0
    shr eax, 31
    xor eax, 1
    mov dword [r13 + VAL_TYPE], JVT_BOOL
    mov [r13 + VAL_DATA], rax
    jmp .done

.set:
    cmp qword [r12 + PF_ARGC], 2
    jb .done
    ; page JS (toString) runs in both conversions: do them first, then look the key up and store
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp]
    call fs_str_val
    cmp qword [rsp + VAL_DATA], 0
    je .done
    FS_KEY
    FS_FIND_KEY 0
    test eax, eax
    js .set_new
    mov [rsp + 40], eax
    mov rdi, rbx
    mov esi, r15d
    mov edx, [rsp + 40]
    mov rcx, rsp
    call vm_harr_set
.set_dups:
    mov eax, [rsp + 40]
    inc eax
    mov [rsp + 52], eax
    FS_FIND_KEY [rsp + 52]
    test eax, eax
    js .done
    mov [rsp + 44], eax
    FS_REMOVE_PAIR
    jmp .set_dups
.set_new:                       ; the converted key and value are strings now: no JS runs in fs_push_kv
    mov dword [rsp + 64 + VAL_TYPE], JVT_STR
    mov rax, [rsp + 24]
    mov [rsp + 64 + VAL_DATA], rax
    mov rax, [rsp + 32]
    mov [rsp + 64 + VAL_LEN], rax
    mov rdi, rbx
    mov esi, r14d
    mov edx, r15d
    lea rcx, [rsp + 64]
    mov r8, rsp
    call fs_push_kv
    jmp .done

.delete:
    FS_KEY
.del_next:
    FS_FIND_KEY 0
    test eax, eax
    js .done
    mov [rsp + 44], eax
    FS_REMOVE_PAIR
    jmp .del_next

.getAll:
    FS_KEY
    mov rdi, rbx
    mov esi, 4
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 48], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    mov dword [rsp + 40], 0
.ga_l:
    FS_FIND_KEY [rsp + 40]
    test eax, eax
    js .done
    lea ecx, [rax + 1]
    mov [rsp + 40], ecx
    mov rdi, rbx
    mov esi, r15d
    mov edx, eax
    lea rcx, [rsp]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rsp]
    call vm_harr_push
    jmp .ga_l

; keys()/values()/entries() return iterator objects over a snapshot array
.keys:
    mov dword [rsp + 56], 1
    jmp .snap
.values:
    mov dword [rsp + 56], 2
    jmp .snap
.entries:
    mov dword [rsp + 56], 0
.snap:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 48], eax
    mov dword [r13 + VAL_TYPE], JVT_ARR
    mov [r13 + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 48]
    mov edx, r14d
    mov ecx, r15d
    cmp dword [rsp + 56], 0
    je .snap_pairs
    cmp dword [rsp + 56], 2
    jne .snap_copy
    mov edx, r15d
.snap_copy:
    call fs_copy_arr
    jmp .wrap
.snap_pairs:
    call fs_snapshot_pairs
.wrap:                          ; an iterator object (OBJF_ITER): it has next() and works in for..of / spread
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    imul rcx, rax, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], 0x40000000
    mov edx, [rsp + 48]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rdx
    mov qword [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], 0
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], rax
    jmp .done

.forEach:
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov dword [rsp + 40], 0
    sub rsp, 112                ; [0..71] args, [72..95] return value
.fe_l:
    mov rdi, rbx
    mov esi, r14d
    call fs_harr
    mov ecx, [rsp + 112 + 40]
    cmp ecx, [rax + HARR_LEN]
    jae .fe_end
    cmp dword [rbx + 36], 0     ; VM_ERROR
    jne .fe_end
    mov rdi, rbx
    mov esi, r15d
    mov edx, ecx
    mov rcx, rsp
    call vm_harr_get
    mov rdi, rbx
    mov esi, r14d
    mov edx, [rsp + 112 + 40]
    lea rcx, [rsp + VAL_SIZE]
    call vm_harr_get
    lea rdi, [rsp + VAL_SIZE * 2]
    lea rsi, [r12 + PF_OBJ]
    call val_copy
    xor edx, edx
    cmp qword [r12 + PF_ARGC], 2
    jb .fe_c
    lea rdx, [r12 + PF_ARGS + VAL_SIZE]
.fe_c:
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    mov rcx, rsp
    mov r8d, 3
    lea r9, [rsp + 72]
    call js_call_val
    inc dword [rsp + 112 + 40]
    jmp .fe_l
.fe_end:
    add rsp, 112
.done:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ----------------------------------------------------------------------------
; DOM helpers
; ----------------------------------------------------------------------------
%macro NODEP 2                  ; dst = &doc->nodes[idx]; doc in r13? no: %1 = dst, %2 = idx reg, rdi = doc
    movsxd %1, %2
    shl %1, 7
    add %1, [rdi + DOC_NODES_PTR]
%endmacro

; fs_has_attr(rdi=doc, esi=idx, rdx=name, ecx=len) -> eax = 1 if the attribute exists
fs_has_attr:
    sub rsp, 24
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    add rsp, 24
    ret

; fs_next(rdi=doc, esi=root, edx=cur) -> eax = next node in document order inside root, or -1
fs_next:
    mov rcx, [rdi + DOC_NODES_PTR]
    movsxd rax, edx
    shl rax, 7
    mov eax, [rcx + rax + NODE_FIRST_CHILD]
    cmp eax, -1
    jne .ret
.up:
    cmp edx, esi
    je .none
    movsxd rax, edx
    shl rax, 7
    add rax, rcx
    mov r8d, [rax + NODE_NEXT_SIBLING]
    cmp r8d, -1
    jne .sib
    mov edx, [rax + NODE_PARENT]
    cmp edx, -1
    je .none
    jmp .up
.sib:
    mov eax, r8d
.ret:
    ret
.none:
    mov eax, -1
    ret

; fs_is_option(rdi=doc, esi=idx) -> eax = 1 if the node is an <option> element
fs_is_option:
    NODEP rax, esi
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .no
    cmp dword [rax + NODE_TAG_ID], TAG_UNKNOWN
    jne .no
    mov esi, [rax + NODE_TEXT_LEN]
    mov rdi, [rax + NODE_TEXT_PTR]
    lea rdx, [rel fs_s_option]
    mov ecx, 6
    jmp str_eq
.no:
    xor eax, eax
    ret

; fs_option_text(rdi=vm, esi=idx) -> rax = ptr, rdx = len : text content, stripped,
; runs of white space collapsed (the "text" of an <option>)
fs_option_text:
    push rbx
    push r12
    push r13
    sub rsp, 4096
    mov rbx, rdi
    mov rdi, [rbx + VM_DOC]
    mov rdx, rsp
    mov ecx, 4096
    call dom_get_text_content   ; esi already = idx
    xor ecx, ecx                ; read
    xor edx, edx                ; write
    xor r8d, r8d                ; pending space
.l:
    cmp rcx, rax
    jae .end
    movzx r9d, byte [rsp + rcx]
    inc rcx
    cmp r9b, ' '
    je .ws
    cmp r9b, 9
    jb .ch
    cmp r9b, 13
    ja .ch
.ws:
    mov r8d, 1
    jmp .l
.ch:
    test r8d, r8d
    jz .put
    test edx, edx
    jz .put
    mov byte [rsp + rdx], ' '
    inc rdx
.put:
    xor r8d, r8d
    mov [rsp + rdx], r9b
    inc rdx
    jmp .l
.end:
    mov r12, rdx
    mov rdi, rbx
    mov rsi, rsp
    call vm_arena_strdup
    mov rdx, r12
    add rsp, 4096
    pop r13
    pop r12
    pop rbx
    ret

; fs_text_dup(rdi=vm, esi=idx) -> rax = ptr (arena), rdx = len : full text content
fs_text_dup:
    push rbx
    push r12
    sub rsp, 32776
    mov rbx, rdi
    mov rdi, [rbx + VM_DOC]
    mov rdx, rsp
    mov ecx, 32768
    call dom_get_text_content
    mov r12, rax
    mov rdi, rbx
    mov rsi, rsp
    mov rdx, rax
    call vm_arena_strdup
    mov rdx, r12
    add rsp, 32776
    pop r12
    pop rbx
    ret

; fs_option_value(rdi=vm, esi=idx) -> rax = ptr, rdx = len : the value attribute or the text
fs_option_value:
    push rbx
    push r12
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel fs_a_value]
    mov ecx, 5
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .text
    mov rax, [rsp]
    mov rdx, [rsp + 8]
    jmp .ret
.text:
    mov rdi, rbx
    mov esi, r12d
    call fs_option_text
.ret:
    add rsp, 24
    pop r12
    pop rbx
    ret

; fs_sel_chosen(rdi=vm, esi=select idx) -> eax = chosen option node (or -1), edx = its ordinal
; Several options with "selected": the last wins (single select), the first (multiple).
; No option selected in a single select: the first enabled option.
fs_sel_chosen:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [0] chosen, [4] chosen ord, [8] first, [12] first ord, [16] ord, [20] multiple
    mov r12, [rdi + VM_DOC]
    mov r13d, esi
    mov dword [rsp], -1
    mov dword [rsp + 4], -1
    mov dword [rsp + 8], -1
    mov dword [rsp + 12], -1
    mov dword [rsp + 16], 0
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel fs_a_multiple]
    mov ecx, 8
    call fs_has_attr
    mov [rsp + 20], eax
    mov r14d, r13d
.l:
    mov rdi, r12
    mov esi, r13d
    mov edx, r14d
    call fs_next
    cmp eax, -1
    je .end
    mov r14d, eax
    mov rdi, r12
    mov esi, r14d
    call fs_is_option
    test eax, eax
    jz .l
    mov rdi, r12
    mov esi, r14d
    lea rdx, [rel fs_a_selected]
    mov ecx, 8
    call fs_has_attr
    test eax, eax
    jz .not_sel
    cmp dword [rsp + 20], 0
    je .take
    cmp dword [rsp], -1
    jne .next
.take:
    mov [rsp], r14d
    mov eax, [rsp + 16]
    mov [rsp + 4], eax
    jmp .next
.not_sel:
    cmp dword [rsp + 8], -1
    jne .next
    mov rdi, r12
    mov esi, r14d
    lea rdx, [rel fs_a_disabled]
    mov ecx, 8
    call fs_has_attr
    test eax, eax
    jnz .next
    mov [rsp + 8], r14d
    mov eax, [rsp + 16]
    mov [rsp + 12], eax
.next:
    inc dword [rsp + 16]
    jmp .l
.end:
    mov eax, [rsp]
    mov edx, [rsp + 4]
    cmp eax, -1
    jne .ret
    cmp dword [rsp + 20], 0
    jne .ret
    mov eax, [rsp + 8]
    mov edx, [rsp + 12]
.ret:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_push_pair(rdi=vm, esi=keys, edx=vals, rcx=&{name ptr, name len, value ptr, value len})
fs_push_pair:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    mov r14, rcx
    mov rdx, [r14]
    mov rcx, [r14 + 8]
    call fs_push_dup
    mov rdi, rbx
    mov esi, r13d
    mov rdx, [r14 + 16]
    mov rcx, [r14 + 24]
    call fs_push_dup
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fs_collect(rdi=vm, esi=form idx, edx=keys, ecx=vals)
; The entry list of a form: named, enabled input / textarea / select controls inside
; the form element. Not covered: file inputs, controls bound with the form="" attribute,
; controls inside a disabled fieldset, newline normalization.
; ----------------------------------------------------------------------------
fs_collect:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; [0] keys, [4] vals, [8..39] name+value block, [40] type ptr, [48] type len
    mov rbx, rdi
    mov r12d, esi
    mov [rsp], edx
    mov [rsp + 4], ecx
    mov r13, [rbx + VM_DOC]
    mov r14d, r12d
.walk:
    mov rdi, r13
    mov esi, r12d
    mov edx, r14d
    call fs_next
    cmp eax, -1
    je .done
    mov r14d, eax
    mov rdi, r13
    NODEP r15, r14d
    cmp dword [r15 + NODE_TYPE], NODE_ELEMENT
    jne .walk
    mov eax, [r15 + NODE_TAG_ID]
    cmp eax, TAG_INPUT
    je .ctrl
    cmp eax, TAG_TEXTAREA
    je .ctrl
    cmp eax, TAG_SELECT
    je .ctrl
    jmp .walk
.ctrl:
    ; name (non-empty) and not disabled
    mov rdi, r13
    mov esi, r14d
    lea rdx, [rel fs_a_name]
    mov ecx, 4
    lea r8, [rsp + 8]
    lea r9, [rsp + 16]
    call dom_get_attr
    test eax, eax
    jz .walk
    cmp qword [rsp + 16], 0
    je .walk
    mov rdi, r13
    mov esi, r14d
    lea rdx, [rel fs_a_disabled]
    mov ecx, 8
    call fs_has_attr
    test eax, eax
    jnz .walk
    mov eax, [r15 + NODE_TAG_ID]
    cmp eax, TAG_SELECT
    je .select
    cmp eax, TAG_TEXTAREA
    je .textarea
    ; <input>: type
    mov rdi, r13
    mov esi, r14d
    lea rdx, [rel fs_a_type]
    mov ecx, 4
    lea r8, [rsp + 40]
    lea r9, [rsp + 48]
    call dom_get_attr
    test eax, eax
    jz .text_input
%macro TYPE_IS 3                ; label, length, target
    mov rdi, [rsp + 40]
    mov rsi, [rsp + 48]
    lea rdx, [rel %1]
    mov ecx, %2
    call str_eq_ci
    test eax, eax
    jnz %3
%endmacro
    TYPE_IS fs_t_submit, 6, .walk
    TYPE_IS fs_t_image, 5, .walk
    TYPE_IS fs_t_reset, 5, .walk
    TYPE_IS fs_t_button, 6, .walk
    TYPE_IS fs_t_file, 4, .walk
    TYPE_IS fs_t_checkbox, 8, .checkable
    TYPE_IS fs_t_radio, 5, .checkable
.text_input:
    mov rax, [r15 + NODE_INPUT_BUF]
    test rax, rax
    jz .in_attr
    mov [rsp + 24], rax
    mov eax, [r15 + NODE_INPUT_LEN]
    mov [rsp + 32], rax
    jmp .push
.in_attr:
    mov rdi, r13
    mov esi, r14d
    lea rdx, [rel fs_a_value]
    mov ecx, 5
    lea r8, [rsp + 24]
    lea r9, [rsp + 32]
    call dom_get_attr
    test eax, eax
    jnz .push
    lea rax, [rel fs_s_on]      ; any valid pointer: the length is 0
    mov [rsp + 24], rax
    mov qword [rsp + 32], 0
    jmp .push
.checkable:
    mov rdi, r13
    mov esi, r14d
    lea rdx, [rel fs_a_checked]
    mov ecx, 7
    call fs_has_attr
    test eax, eax
    jz .walk
    mov rdi, r13
    mov esi, r14d
    lea rdx, [rel fs_a_value]
    mov ecx, 5
    lea r8, [rsp + 24]
    lea r9, [rsp + 32]
    call dom_get_attr
    test eax, eax
    jnz .push
    lea rax, [rel fs_s_on]
    mov [rsp + 24], rax
    mov qword [rsp + 32], 2
    jmp .push
.textarea:
    mov rax, [r15 + NODE_INPUT_BUF]
    test rax, rax
    jz .ta_attr
    mov [rsp + 24], rax
    mov eax, [r15 + NODE_INPUT_LEN]
    mov [rsp + 32], rax
    jmp .push
.ta_attr:
    mov rdi, r13
    mov esi, r14d
    lea rdx, [rel fs_a_value]
    mov ecx, 5
    lea r8, [rsp + 24]
    lea r9, [rsp + 32]
    call dom_get_attr
    test eax, eax
    jnz .push
    mov rdi, rbx
    mov esi, r14d
    call fs_text_dup
    mov [rsp + 24], rax
    mov [rsp + 32], rdx
.push:
    mov rdi, rbx
    mov esi, [rsp]
    mov edx, [rsp + 4]
    lea rcx, [rsp + 8]
    call fs_push_pair
    jmp .walk
.select:
    ; one entry per selected option (a single select: the chosen option)
    mov rdi, rbx
    mov esi, r14d
    call fs_sel_chosen
    mov [rsp + 56], eax         ; chosen (single) or first selected
    mov rdi, r13
    mov esi, r14d
    lea rdx, [rel fs_a_multiple]
    mov ecx, 8
    call fs_has_attr
    test eax, eax
    jnz .multi
    mov esi, [rsp + 56]
    cmp esi, -1
    je .walk
    call .opt_entry
    jmp .walk
.multi:
    mov dword [rsp + 60], r14d  ; cursor
.ml:
    mov rdi, r13
    mov esi, r14d
    mov edx, [rsp + 60]
    call fs_next
    cmp eax, -1
    je .walk
    mov [rsp + 60], eax
    mov rdi, r13
    mov esi, eax
    call fs_is_option
    test eax, eax
    jz .ml
    mov rdi, r13
    mov esi, [rsp + 60]
    lea rdx, [rel fs_a_selected]
    mov ecx, 8
    call fs_has_attr
    test eax, eax
    jz .ml
    mov esi, [rsp + 60]
    call .opt_entry
    jmp .ml

; esi = option node: push (select name, option value) unless the option is disabled
.opt_entry:
    push rsi
    mov rdi, r13
    lea rdx, [rel fs_a_disabled]
    mov ecx, 8
    call fs_has_attr
    pop rsi
    test eax, eax
    jnz .oe_ret
    mov rdi, rbx
    call fs_option_value
    mov [rsp + 8 + 24], rax
    mov [rsp + 8 + 32], rdx
    mov rdi, rbx
    mov esi, [rsp + 8]
    mov edx, [rsp + 8 + 4]
    lea rcx, [rsp + 8 + 8]
    call fs_push_pair
.oe_ret:
    ret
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
; forms_ctor(rdi=vm, rsi=pf, rdx=out_val, ecx=kind: 0 URLSearchParams, 1 FormData)
; URLSearchParams(string | object | pairs array | URLSearchParams | FormData)
; FormData(form)
; ----------------------------------------------------------------------------
forms_ctor:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 104                ; [0] k val, [24] v val, [48] ptr, [56] len, [64] idx, [68] keys, [72] vals, [76] kind, [80] outer arr
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov [rsp + 76], ecx
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .done
    mov r14d, eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 68], eax
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .done
    mov [rsp + 72], eax
    imul rcx, r14, HOBJ_SIZE
    mov eax, OBJF_URLSP
    cmp dword [rsp + 76], 0
    je .flags
    mov eax, OBJF_FORMDATA
.flags:
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], eax
    mov eax, [rsp + 68]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA], rax
    mov eax, [rsp + 72]
    mov [rbx + VM_OBJS_OFF + rcx + HOBJ_EXTRA2], rax
    mov dword [r13 + VAL_TYPE], JVT_HOBJ
    mov [r13 + VAL_DATA], r14
    mov qword [r13 + VAL_LEN], 0
    cmp qword [r12 + PF_ARGC], 1
    jb .done
    mov eax, [r12 + PF_ARGS + VAL_TYPE]
    cmp dword [rsp + 76], 0
    jne .fd
    ; --- URLSearchParams ---
    cmp eax, JVT_NULL
    je .done
    cmp eax, JVT_HOBJ
    je .hobj
    cmp eax, JVT_ARR
    je .arr
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 48]
    lea rcx, [rsp + 56]
    call val_to_str
    mov rdi, rbx
    mov esi, [rsp + 68]
    mov edx, [rsp + 72]
    mov rcx, [rsp + 48]
    mov r8, [rsp + 56]
    call forms_urlsp_parse
    jmp .done
.fd:
    cmp eax, JVT_NODE
    jne .done
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    mov rdi, [rbx + VM_DOC]
    cmp eax, [rdi + DOC_NODE_COUNT]
    jae .done
    NODEP rcx, eax
    cmp dword [rcx + NODE_TAG_ID], TAG_FORM
    jne .done
    mov rdi, rbx
    mov esi, eax
    mov edx, [rsp + 68]
    mov ecx, [rsp + 72]
    call fs_collect
    jmp .done
.hobj:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .done
    imul rcx, rax, HOBJ_SIZE
    lea r15, [rbx + VM_OBJS_OFF + rcx]
    test dword [r15 + HOBJ_FLAGS], OBJF_URLSP | OBJF_FORMDATA
    jz .plain
    mov rdi, rbx
    mov esi, [rsp + 68]
    mov edx, [r15 + HOBJ_EXTRA]
    call fs_copy_arr
    mov rdi, rbx
    mov esi, [rsp + 72]
    mov edx, [r15 + HOBJ_EXTRA2]
    call fs_copy_arr
    jmp .done
.plain:
    mov dword [rsp + 64], 0
.pl:
    mov eax, [rsp + 64]
    cmp eax, [r15 + HOBJ_PROP_COUNT]
    jae .done
    imul rax, rax, PROP_SIZE
    mov rdx, [r15 + HOBJ_PROPS + rax + PROP_KEY_PTR]
    mov rcx, [r15 + HOBJ_PROPS + rax + PROP_KEY_LEN]
    test rdx, rdx
    jz .pl_next
    cmp rcx, 2
    jb .pl_ok
    cmp word [rdx], '__'        ; internal slots (__proto__, ...)
    je .pl_next
.pl_ok:
    mov rdi, rbx
    mov esi, [rsp + 68]
    call fs_push_dup
    mov eax, [rsp + 64]
    imul rax, rax, PROP_SIZE
    lea rdx, [r15 + HOBJ_PROPS + rax + PROP_VAL]
    mov rdi, rbx
    mov esi, [rsp + 72]
    call fs_push_val
.pl_next:
    inc dword [rsp + 64]
    jmp .pl
.arr:
    mov eax, [r12 + PF_ARGS + VAL_DATA]
    mov [rsp + 80], eax
    mov dword [rsp + 64], 0
.al:
    mov rdi, rbx
    mov esi, [rsp + 80]
    call fs_harr
    mov ecx, [rsp + 64]
    cmp ecx, [rax + HARR_LEN]
    jae .done
    mov rdi, rbx
    mov esi, [rsp + 80]
    mov edx, ecx
    lea rcx, [rsp]
    call vm_harr_get
    inc dword [rsp + 64]
    cmp dword [rsp + VAL_TYPE], JVT_ARR
    jne .al
    mov r15d, [rsp + VAL_DATA]
    mov rdi, rbx
    mov esi, r15d
    xor edx, edx
    lea rcx, [rsp]
    call vm_harr_get
    mov rdi, rbx
    mov esi, r15d
    mov edx, 1
    lea rcx, [rsp + 24]
    call vm_harr_get
    mov rdi, rbx
    mov esi, [rsp + 68]
    lea rdx, [rsp]
    call fs_push_val
    mov rdi, rbx
    mov esi, [rsp + 72]
    lea rdx, [rsp + 24]
    call fs_push_val
    jmp .al
.done:
    add rsp, 104
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ----------------------------------------------------------------------------
; forms_spread(rdi=vm, esi=dst arr, edx=hobj id) -> eax = 1 if the object was expanded
; for..of / spread over URLSearchParams, FormData (pairs) and array-likes (length + 0..n-1)
; ----------------------------------------------------------------------------
forms_spread:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 56                 ; [0] val, [24] key buf, [48] i
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    cmp edx, VM_MAX_OBJS
    jae .no
    imul rcx, rdx, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    test dword [r8 + HOBJ_FLAGS], OBJF_URLSP | OBJF_FORMDATA
    jz .chk_iter
    mov edx, [r8 + HOBJ_EXTRA]
    mov ecx, [r8 + HOBJ_EXTRA2]
    mov rdi, rbx
    mov esi, r12d
    call fs_snapshot_pairs
    jmp .yes
.chk_iter:
    test dword [r8 + HOBJ_FLAGS], 0x40000000    ; OBJF_ITER: the items not yet returned by next()
    jz .arraylike
    mov r14d, [r8 + HOBJ_EXTRA]
    mov rax, [r8 + HOBJ_EXTRA2]
    mov [rsp + 48], rax
.il:
    mov rdi, rbx
    mov esi, r14d
    call fs_harr
    mov ecx, [rsp + 48]
    cmp ecx, [rax + HARR_LEN]
    jae .yes
    mov rdi, rbx
    mov esi, r14d
    mov edx, ecx
    lea rcx, [rsp]
    call vm_harr_get
    inc qword [rsp + 48]
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp]
    call vm_harr_push
    jmp .il
.arraylike:
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rel fs_p_length]
    mov ecx, 6
    lea r8, [rsp]
    call vm_hobj_get
    test eax, eax
    jz .no
    cmp dword [rsp + VAL_TYPE], JVT_INT
    jne .no
    mov r14, [rsp + VAL_DATA]
    cmp r14, 65536
    ja .no
    mov qword [rsp + 48], 0
.al:
    mov rax, [rsp + 48]
    cmp rax, r14
    jae .yes
    mov rdi, rax
    lea rsi, [rsp + 24]
    call i64_to_dec
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rsp + 24]
    mov rcx, rax
    lea r8, [rsp]
    call vm_hobj_get
    inc qword [rsp + 48]
    test eax, eax
    jz .al
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp]
    call vm_harr_push
    jmp .al
.yes:
    mov eax, 1
    jmp .ret
.no:
    xor eax, eax
.ret:
    add rsp, 56
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Form control properties
; ----------------------------------------------------------------------------

; fs_remove_attr(rdi=doc, esi=idx, rdx=name, ecx=len)
fs_remove_attr:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rdx
    mov r13d, ecx
    NODEP rax, esi
    lea r14, [rax + NODE_FIRST_ATTR]
.lp:
    mov eax, [r14]
    test eax, eax
    js .done
    mov rcx, [rbx + DOC_ATTRS_PTR]
    movsxd rax, eax
    shl rax, 5
    add rcx, rax
    push rcx
    mov rdi, [rcx + ATTR_NAME_PTR]
    mov esi, [rcx + ATTR_NAME_LEN]
    mov rdx, r12
    mov ecx, r13d
    call str_eq_ci
    pop rcx
    test eax, eax
    jnz .unlink
    lea r14, [rcx + ATTR_NEXT]
    jmp .lp
.unlink:
    mov eax, [rcx + ATTR_NEXT]
    mov [r14], eax
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_ancestor(rdi=doc, esi=idx, edx=tag) -> eax = nearest ancestor element with that tag, or -1
fs_ancestor:
    mov rcx, [rdi + DOC_NODES_PTR]
.l:
    movsxd rax, esi
    shl rax, 7
    mov esi, [rcx + rax + NODE_PARENT]
    cmp esi, -1
    je .none
    movsxd rax, esi
    shl rax, 7
    cmp [rcx + rax + NODE_TAG_ID], edx
    jne .l
    mov eax, esi
    ret
.none:
    mov eax, -1
    ret

; fs_is_ctrl(eax = tag) -> ZF set if input / textarea / select / button
fs_is_ctrl:
    cmp eax, TAG_INPUT
    je .y
    cmp eax, TAG_TEXTAREA
    je .y
    cmp eax, TAG_SELECT
    je .y
    cmp eax, TAG_BUTTON
.y:
    ret

; fs_list_ctrls(rdi=vm, esi=form idx) -> eax = array id of the form's controls (JVT_NODE values)
fs_list_ctrls:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi
    mov esi, 16
    call vm_harr_new
    test eax, eax
    js .ret
    mov r13d, eax
    mov r14d, r12d
    mov r15, [rbx + VM_DOC]
.l:
    mov rdi, r15
    mov esi, r12d
    mov edx, r14d
    call fs_next
    cmp eax, -1
    je .end
    mov r14d, eax
    mov rdi, r15
    NODEP rcx, r14d
    cmp dword [rcx + NODE_TYPE], NODE_ELEMENT
    jne .l
    mov eax, [rcx + NODE_TAG_ID]
    call fs_is_ctrl
    jne .l
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r13d
    mov rdx, rsp
    call vm_harr_push
    jmp .l
.end:
    mov eax, r13d
.ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_list_options(rdi=vm, esi=select idx, edx=only_selected) -> eax = array id of <option> nodes
fs_list_options:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [0] val, [24] select, [28] only_sel, [32] chosen ord, [36] ord
    mov rbx, rdi
    mov [rsp + 24], esi
    mov [rsp + 28], edx
    mov r12, [rbx + VM_DOC]
    cmp edx, 0
    je .nochosen
    mov rdi, rbx
    call fs_sel_chosen
    mov [rsp + 32], edx
    jmp .go
.nochosen:
    mov dword [rsp + 32], -1
.go:
    mov rdi, rbx
    mov esi, 8
    call vm_harr_new
    test eax, eax
    js .ret
    mov r13d, eax
    mov r14d, [rsp + 24]
    mov dword [rsp + 36], 0
.l:
    mov rdi, r12
    mov esi, [rsp + 24]
    mov edx, r14d
    call fs_next
    cmp eax, -1
    je .end
    mov r14d, eax
    mov rdi, r12
    mov esi, r14d
    call fs_is_option
    test eax, eax
    jz .l
    cmp dword [rsp + 28], 0
    je .add
    ; only selected: multiple -> those with the selected attribute, single -> the chosen one
    mov rdi, r12
    mov esi, [rsp + 24]
    lea rdx, [rel fs_a_multiple]
    mov ecx, 8
    call fs_has_attr
    test eax, eax
    jz .single
    mov rdi, r12
    mov esi, r14d
    lea rdx, [rel fs_a_selected]
    mov ecx, 8
    call fs_has_attr
    test eax, eax
    jz .skip
    jmp .add
.single:
    mov eax, [rsp + 36]
    cmp eax, [rsp + 32]
    jne .skip
.add:
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r13d
    mov rdx, rsp
    call vm_harr_push
.skip:
    inc dword [rsp + 36]
    jmp .l
.end:
    mov eax, r13d
.ret:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_out_str(r15=out, rax=ptr, rdx=len)
%macro FS_OUT_STR 0
    mov dword [r15 + VAL_TYPE], JVT_STR
    mov [r15 + VAL_DATA], rax
    mov [r15 + VAL_LEN], rdx
%endmacro

; PN: property name test (r13 = name, r14 = length)
%macro FS_PN 3
    mov rdi, r13
    mov rsi, r14
    lea rdx, [rel %1]
    mov ecx, %2
    call str_eq
    test eax, eax
    jnz %3
%endmacro

; ----------------------------------------------------------------------------
; forms_dom_get(rdi=vm, esi=node, rdx=name, rcx=name_len, r8=out_val) -> eax = 1 if handled
; ----------------------------------------------------------------------------
forms_dom_get:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88                 ; [0] val, [24] arr, [28] obj, [32] ptr, [40] len, [48] node, [52] pass, [56] key buf
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    mov rdi, [rbx + VM_DOC]
    cmp esi, [rdi + DOC_NODE_COUNT]
    jae .miss
    NODEP rax, r12d
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .miss
    mov eax, [rax + NODE_TAG_ID]
    cmp eax, TAG_SELECT
    je .select
    cmp eax, TAG_FORM
    je .form
    cmp eax, TAG_TEXTAREA
    je .textarea
    cmp eax, TAG_INPUT
    je .ctrl_form
    cmp eax, TAG_BUTTON
    je .ctrl_form
    cmp eax, TAG_UNKNOWN
    jne .miss
    ; <option>?
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    call fs_is_option
    test eax, eax
    jz .miss
    jmp .option

.ctrl_form:
    FS_PN fs_p_form, 4, .get_form
    jmp .miss
.get_form:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov edx, TAG_FORM
    call fs_ancestor
    cmp eax, -1
    je .null
    mov dword [r15 + VAL_TYPE], JVT_NODE
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    jmp .hit
.null:
    mov rdi, r15
    call val_set_js_null
    jmp .hit

.textarea:
    FS_PN fs_p_form, 4, .get_form
    FS_PN fs_p_value, 5, .ta_value
    jmp .miss
.ta_value:
    mov rdi, [rbx + VM_DOC]
    NODEP rax, r12d
    mov rcx, [rax + NODE_INPUT_BUF]
    test rcx, rcx
    jz .ta_attr
    mov eax, [rax + NODE_INPUT_LEN]
    mov rdx, rax
    mov rax, rcx
    FS_OUT_STR
    jmp .hit
.ta_attr:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel fs_a_value]
    mov ecx, 5
    lea r8, [rsp + 24]
    lea r9, [rsp + 32]
    call dom_get_attr
    test eax, eax
    jz .ta_text
    mov rax, [rsp + 24]
    mov rdx, [rsp + 32]
    FS_OUT_STR
    jmp .hit
.ta_text:
    mov rdi, rbx
    mov esi, r12d
    call fs_text_dup
    FS_OUT_STR
    jmp .hit

.form:
    FS_PN fs_p_elements, 8, .elements
    FS_PN fs_p_length, 6, .form_len
    jmp .miss
.form_len:
    mov rdi, rbx
    mov esi, r12d
    call fs_list_ctrls
    shl rax, 5
    mov eax, [rbx + VM_ARRS_OFF + rax + HARR_LEN]
    jmp .ret_int
.elements:
    mov rdi, rbx
    mov esi, r12d
    call fs_list_ctrls
    test eax, eax
    js .miss
    mov [rsp + 24], eax
    mov dword [r15 + VAL_TYPE], JVT_ARR
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    ; named access needs an object: length, 0..n-1 and the names / ids (limit: 95 properties)
    shl rax, 5
    mov r14d, [rbx + VM_ARRS_OFF + rax + HARR_LEN]
    lea eax, [r14 * 2 + 1]
    cmp eax, 90
    ja .hit
    mov rdi, rbx
    call vm_hobj_new
    test eax, eax
    js .hit
    mov [rsp + 28], eax
    mov dword [rsp + VAL_TYPE], JVT_INT
    mov [rsp + VAL_DATA], r14
    mov qword [rsp + VAL_LEN], 0
    mov rdi, rbx
    mov esi, [rsp + 28]
    lea rdx, [rel fs_p_length]
    mov ecx, 6
    mov r8, rsp
    call vm_hobj_set
    xor r13d, r13d
.el_l:
    cmp r13d, r14d
    jae .el_done
    mov rdi, rbx
    mov esi, [rsp + 24]
    mov edx, r13d
    mov rcx, rsp
    call vm_harr_get
    ; index key
    movsxd rdi, r13d
    lea rsi, [rsp + 56]
    call i64_to_dec
    mov rdi, rbx
    lea rsi, [rsp + 56]
    mov rdx, rax
    push rdx
    call vm_arena_strdup
    pop rcx
    mov rdx, rax
    mov rdi, rbx
    mov esi, [rsp + 28]
    mov r8, rsp
    call vm_hobj_set
    ; name, then id (first one wins)
    mov eax, [rsp + VAL_DATA]
    mov [rsp + 48], eax
    mov dword [rsp + 52], 0
.el_attr:
    mov rdi, [rbx + VM_DOC]
    mov esi, [rsp + 48]
    cmp dword [rsp + 52], 0
    jne .el_idattr
    lea rdx, [rel fs_a_name]
    mov ecx, 4
    jmp .el_get
.el_idattr:
    lea rdx, [rel fs_a_id]
    mov ecx, 2
.el_get:
    lea r8, [rsp + 32]
    lea r9, [rsp + 40]
    call dom_get_attr
    test eax, eax
    jz .el_next_attr
    cmp qword [rsp + 40], 0
    je .el_next_attr
    mov rdi, rbx
    mov esi, [rsp + 28]
    mov rdx, [rsp + 32]
    mov rcx, [rsp + 40]
    call vm_hobj_has_own
    test eax, eax
    jnz .el_next_attr
    mov eax, [rsp + 28]
    imul rcx, rax, HOBJ_SIZE
    cmp dword [rbx + VM_OBJS_OFF + rcx + HOBJ_PROP_COUNT], HOBJ_MAX_PROPS - 1
    jae .el_next_attr
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov eax, [rsp + 48]
    mov [rsp + VAL_DATA], rax
    mov rdi, rbx
    mov esi, [rsp + 28]
    mov rdx, [rsp + 32]
    mov rcx, [rsp + 40]
    mov r8, rsp
    call vm_hobj_set
.el_next_attr:
    inc dword [rsp + 52]
    cmp dword [rsp + 52], 2
    jb .el_attr
    inc r13d
    jmp .el_l
.el_done:
    mov dword [r15 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 28]
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    jmp .hit

.select:
    FS_PN fs_p_value, 5, .sel_value
    FS_PN fs_p_selIndex, 13, .sel_index
    FS_PN fs_p_options, 7, .sel_options
    FS_PN fs_p_selOpts, 15, .sel_selopts
    FS_PN fs_p_length, 6, .sel_length
    FS_PN fs_p_form, 4, .get_form
    jmp .miss
.sel_value:
    mov rdi, rbx
    mov esi, r12d
    call fs_sel_chosen
    cmp eax, -1
    je .empty
    mov rdi, rbx
    mov esi, eax
    call fs_option_value
    FS_OUT_STR
    jmp .hit
.empty:
    lea rax, [rel fs_s_on]
    xor edx, edx
    FS_OUT_STR
    jmp .hit
.sel_index:
    mov rdi, rbx
    mov esi, r12d
    call fs_sel_chosen
    movsxd rax, edx
    jmp .ret_int64
.sel_options:
    xor edx, edx
    jmp .sel_list
.sel_selopts:
    mov edx, 1
.sel_list:
    mov rdi, rbx
    mov esi, r12d
    call fs_list_options
    test eax, eax
    js .miss
    mov dword [r15 + VAL_TYPE], JVT_ARR
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    jmp .hit
.sel_length:
    mov rdi, rbx
    mov esi, r12d
    xor edx, edx
    call fs_list_options
    shl rax, 5
    mov eax, [rbx + VM_ARRS_OFF + rax + HARR_LEN]
    jmp .ret_int

.option:
    FS_PN fs_p_value, 5, .opt_value
    FS_PN fs_p_text, 4, .opt_text
    FS_PN fs_p_selected, 8, .opt_selected
    jmp .miss
.opt_value:
    mov rdi, rbx
    mov esi, r12d
    call fs_option_value
    FS_OUT_STR
    jmp .hit
.opt_text:
    mov rdi, rbx
    mov esi, r12d
    call fs_option_text
    FS_OUT_STR
    jmp .hit
.opt_selected:
    ; the option the parent select reports as chosen (or the attribute without a select)
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov edx, TAG_SELECT
    call fs_ancestor
    cmp eax, -1
    je .opt_attr
    mov rdi, rbx
    mov esi, eax
    call fs_sel_chosen
    xor ecx, ecx
    cmp eax, r12d
    sete cl
    mov eax, ecx
    jmp .ret_bool
.opt_attr:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel fs_a_selected]
    mov ecx, 8
    call fs_has_attr
    jmp .ret_bool

.ret_int:
    mov eax, eax
.ret_int64:
    mov dword [r15 + VAL_TYPE], JVT_INT
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
    jmp .hit
.ret_bool:
    movzx eax, al
    mov dword [r15 + VAL_TYPE], JVT_BOOL
    mov [r15 + VAL_DATA], rax
    mov qword [r15 + VAL_LEN], 0
.hit:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; fs_select_set(rdi=vm, esi=select idx, edx=mode (0 value / 1 index), rcx=value ptr, r8=len or index)
; Marks exactly one option as selected (the first match) and clears "selected" on the others.
fs_select_set:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [0] sel, [4] mode, [8] ptr, [16] len, [24] ord, [28] matched
    mov rbx, rdi
    mov r12, [rbx + VM_DOC]
    mov [rsp], esi
    mov [rsp + 4], edx
    mov [rsp + 8], rcx
    mov [rsp + 16], r8
    mov dword [rsp + 24], 0
    mov dword [rsp + 28], 0
    mov r13d, esi
.l:
    mov rdi, r12
    mov esi, [rsp]
    mov edx, r13d
    call fs_next
    cmp eax, -1
    je .done
    mov r13d, eax
    mov rdi, r12
    mov esi, r13d
    call fs_is_option
    test eax, eax
    jz .l
    xor r14d, r14d              ; want
    cmp dword [rsp + 28], 0
    jne .apply
    cmp dword [rsp + 4], 0
    jne .by_index
    mov rdi, rbx
    mov esi, r13d
    call fs_option_value
    mov rdi, rax
    mov rsi, rdx
    mov rdx, [rsp + 8]
    mov rcx, [rsp + 16]
    call str_eq
    mov r14d, eax
    jmp .apply
.by_index:
    movsxd rax, dword [rsp + 24]
    cmp rax, [rsp + 16]
    sete r14b
    movzx r14d, r14b
.apply:
    test r14d, r14d
    jz .clear
    mov dword [rsp + 28], 1
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel fs_a_selected]
    mov ecx, 8
    lea r8, [rel fs_a_selected]
    mov r9d, 8
    call dom_set_attr
    jmp .next
.clear:
    mov rdi, r12
    mov esi, r13d
    lea rdx, [rel fs_a_selected]
    mov ecx, 8
    call fs_remove_attr
.next:
    inc dword [rsp + 24]
    jmp .l
.done:
    mov dword [r12 + DOC_DIRTY], 1
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; forms_dom_set(rdi=vm, esi=node, rdx=name, rcx=name_len, r8=val*) -> eax = 1 if handled
; select.value, select.selectedIndex, option.selected
; ----------------------------------------------------------------------------
forms_dom_set:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    mov rdi, [rbx + VM_DOC]
    cmp esi, [rdi + DOC_NODE_COUNT]
    jae .miss
    NODEP rax, r12d
    cmp dword [rax + NODE_TYPE], NODE_ELEMENT
    jne .miss
    mov eax, [rax + NODE_TAG_ID]
    cmp eax, TAG_SELECT
    je .select
    cmp eax, TAG_UNKNOWN
    jne .miss
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    call fs_is_option
    test eax, eax
    jz .miss
    FS_PN fs_p_selected, 8, .opt_selected
    jmp .miss
.select:
    FS_PN fs_p_value, 5, .sel_value
    FS_PN fs_p_selIndex, 13, .sel_index
    jmp .miss
.sel_value:
    mov rdi, rbx
    mov rsi, r15
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call val_to_str
    mov rdi, rbx
    mov esi, r12d
    xor edx, edx
    mov rcx, [rsp]
    mov r8, [rsp + 8]
    call fs_select_set
    jmp .hit
.sel_index:
    mov rdi, r15
    cmp dword [rdi + VAL_TYPE], JVT_INT
    mov r8, -1
    jne .si_go
    mov r8, [rdi + VAL_DATA]
.si_go:
    mov rdi, rbx
    mov esi, r12d
    mov edx, 1
    xor ecx, ecx
    call fs_select_set
    jmp .hit
.opt_selected:
    mov rdi, r15
    call val_is_truthy_local
    test eax, eax
    jz .opt_clear
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov edx, TAG_SELECT
    call fs_ancestor
    cmp eax, -1
    je .opt_set_only
    ; single select: the option becomes the only selected one (matched by its ordinal)
    mov r13d, eax
    mov rdi, rbx
    mov esi, r13d
    mov edx, 0
    call .ordinal
    mov r8, rax
    mov rdi, rbx
    mov esi, r13d
    mov edx, 1
    xor ecx, ecx
    call fs_select_set
    jmp .hit
.opt_set_only:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel fs_a_selected]
    mov ecx, 8
    lea r8, [rel fs_a_selected]
    mov r9d, 8
    call dom_set_attr
    jmp .dirty
.opt_clear:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel fs_a_selected]
    mov ecx, 8
    call fs_remove_attr
.dirty:
    mov rdi, [rbx + VM_DOC]
    mov dword [rdi + DOC_DIRTY], 1
.hit:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; .ordinal: rbx = vm, esi = select idx, r12d = option node -> rax = ordinal of the option in the select
.ordinal:
    push r14
    push r15
    mov r14d, esi
    mov r15d, esi
    xor eax, eax
    push rax
.ol:
    mov rdi, [rbx + VM_DOC]
    mov esi, r14d
    mov edx, r15d
    call fs_next
    cmp eax, -1
    je .od
    mov r15d, eax
    cmp eax, r12d
    je .od
    mov rdi, [rbx + VM_DOC]
    mov esi, r15d
    call fs_is_option
    add [rsp], rax
    jmp .ol
.od:
    pop rax
    pop r15
    pop r14
    ret

; val_is_truthy_local(rdi=val*) -> eax : booleans, numbers and non-empty strings (enough for option.selected = x)
val_is_truthy_local:
    mov eax, [rdi + VAL_TYPE]
    cmp eax, JVT_NULL
    je .no
    cmp eax, JVT_STR
    je .str
    cmp eax, JVT_BOOL
    je .data
    cmp eax, JVT_INT
    je .data
    mov eax, 1
    ret
.str:
    cmp qword [rdi + VAL_LEN], 0
    setne al
    movzx eax, al
    ret
.data:
    cmp qword [rdi + VAL_DATA], 0
    setne al
    movzx eax, al
    ret
.no:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; Submission
; ----------------------------------------------------------------------------

; fs_fire_submit(rdi=vm, esi=form idx, edx=submitter node or -1) -> eax = 1 if not canceled
fs_fire_submit:
    push rbx
    push r12
    push r13
    sub rsp, 56                 ; [0] val, [24] event val
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    call vm_hobj_new
    test eax, eax
    js .fail
    mov r8d, eax
    imul rcx, r8, HOBJ_SIZE
    or dword [rbx + VM_OBJS_OFF + rcx + HOBJ_FLAGS], OBJF_EVENT
    mov [rsp + 48], r8d
    mov dword [rsp + VAL_TYPE], JVT_STR
    lea rax, [rel fs_t_submit]
    mov [rsp + VAL_DATA], rax
    mov qword [rsp + VAL_LEN], 6
    mov rdi, rbx
    mov esi, r8d
    lea rdx, [rel fs_p_type]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
    mov dword [rsp + VAL_TYPE], JVT_BOOL
    mov qword [rsp + VAL_DATA], 1
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel fs_p_bubbles]
    mov ecx, 7
    mov r8, rsp
    call vm_hobj_set
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel fs_p_cancel]
    mov ecx, 10
    mov r8, rsp
    call vm_hobj_set
    cmp r13d, 0
    jl .dispatch
    mov dword [rsp + VAL_TYPE], JVT_NODE
    mov [rsp + VAL_DATA], r13
    mov rdi, rbx
    mov esi, [rsp + 48]
    lea rdx, [rel fs_p_submitter]
    mov ecx, 9
    mov r8, rsp
    call vm_hobj_set
.dispatch:
    mov dword [rsp + 24 + VAL_TYPE], JVT_HOBJ
    mov eax, [rsp + 48]
    mov [rsp + 24 + VAL_DATA], rax
    mov qword [rsp + 24 + VAL_LEN], 0
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 24]
    call es_dispatch_event
    test eax, eax
    setne al
    movzx eax, al
    jmp .ret
.fail:
    mov eax, 1
.ret:
    add rsp, 56
    pop r13
    pop r12
    pop rbx
    ret

; fs_request(esi=form idx): ask the browser loop to submit the form
fs_request:
    lea eax, [rsi + 1]
    mov [rel fs_nav_form], eax
    ret

; forms_dom_method(rdi=vm, rsi=pf, rdx=out_val) -> eax = 1 if handled: form.submit(), form.requestSubmit()
forms_dom_method:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13d, [rsi + PF_OBJ + VAL_DATA]
    mov rdi, [rbx + VM_DOC]
    cmp r13d, [rdi + DOC_NODE_COUNT]
    jae .miss
    NODEP rax, r13d
    cmp dword [rax + NODE_TAG_ID], TAG_FORM
    jne .miss
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel fs_m_submit]
    mov ecx, 6
    call str_eq
    test eax, eax
    jnz .submit
    mov rdi, [r12 + PF_MPTR]
    mov rsi, [r12 + PF_MLEN]
    lea rdx, [rel fs_m_reqSubmit]
    mov ecx, 13
    call str_eq
    test eax, eax
    jz .miss
    ; requestSubmit([submitter]): the cancelable submit event comes first
    mov edx, -1
    cmp qword [r12 + PF_ARGC], 1
    jb .fire
    cmp dword [r12 + PF_ARGS + VAL_TYPE], JVT_NODE
    jne .fire
    mov edx, [r12 + PF_ARGS + VAL_DATA]
.fire:
    mov rdi, rbx
    mov esi, r13d
    call fs_fire_submit
    test eax, eax
    jz .handled
.submit:
    mov esi, r13d
    call fs_request
.handled:
    mov eax, 1
    jmp .ret
.miss:
    xor eax, eax
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; forms_after_click(rdi=vm, esi=node, edx=click not canceled): the default action of a
; submit button is: fire "submit" on its form, then submit unless canceled
forms_after_click:
    push rbx
    push r12
    push r13
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi
    test edx, edx
    jz .ret
    mov rdi, [rbx + VM_DOC]
    cmp esi, [rdi + DOC_NODE_COUNT]
    jae .ret
    NODEP rax, r12d
    mov eax, [rax + NODE_TAG_ID]
    cmp eax, TAG_BUTTON
    je .check
    cmp eax, TAG_INPUT
    jne .ret
.check:
    mov r13d, eax
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel fs_a_disabled]
    mov ecx, 8
    call fs_has_attr
    test eax, eax
    jnz .ret
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    lea rdx, [rel fs_a_type]
    mov ecx, 4
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jnz .have_type
    cmp r13d, TAG_BUTTON        ; <button> without type submits, <input> without type is text
    je .form
    jmp .ret
.have_type:
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel fs_t_submit]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .form
    cmp r13d, TAG_INPUT
    jne .ret
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel fs_t_image]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jz .ret
.form:
    mov rdi, [rbx + VM_DOC]
    mov esi, r12d
    mov edx, TAG_FORM
    call fs_ancestor
    cmp eax, -1
    je .ret
    mov r13d, eax
    mov rdi, rbx
    mov esi, r13d
    mov edx, r12d
    call fs_fire_submit
    test eax, eax
    jz .ret
    mov esi, r13d
    call fs_request
.ret:
    add rsp, 24
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fetch() / XMLHttpRequest bodies
; ----------------------------------------------------------------------------

; forms_encode_body(rdi=vm, rsi=val*, rdx=&ptr, rcx=&len, r8=&ct) -> eax
;   1: URLSearchParams / FormData -> *ptr, *len, *ct (C string) are set
;   2: string -> only *ct (text/plain) is set; the caller keeps its own ptr / len
;   0: any other value, nothing set
forms_encode_body:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rdx
    mov r13, rcx
    mov r14, r8
    mov eax, [rsi + VAL_TYPE]
    cmp eax, JVT_STR
    je .str
    cmp eax, JVT_HOBJ
    jne .none
    mov eax, [rsi + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .none
    imul rcx, rax, HOBJ_SIZE
    lea r8, [rbx + VM_OBJS_OFF + rcx]
    mov edx, [r8 + HOBJ_EXTRA2]
    mov esi, [r8 + HOBJ_EXTRA]
    mov rdi, rbx
    test dword [r8 + HOBJ_FLAGS], OBJF_URLSP
    jnz .urlenc
    test dword [r8 + HOBJ_FLAGS], OBJF_FORMDATA
    jz .none
    call fs_multipart
    test rax, rax
    jz .none
    mov [r12], rax
    mov [r13], rdx
    mov [r14], rcx
    jmp .one
.urlenc:
    call fs_serialize
    test rax, rax
    jz .none
    mov [r12], rax
    mov [r13], rdx
    lea rax, [rel fs_ct_urlenc]
    mov [r14], rax
.one:
    mov eax, 1
    jmp .ret
.str:
    lea rax, [rel fs_ct_text]
    mov [r14], rax
    mov eax, 2
    jmp .ret
.none:
    xor eax, eax
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; fs_ct_ok(rdi=ptr, rsi=len) -> eax = 1 when the header value has no CR, LF or NUL
fs_ct_ok:
    xor eax, eax
    test rsi, rsi
    jz .ret
    cmp rsi, 200                ; the h2 header buffer is small
    ja .ret
    xor ecx, ecx
.l:
    cmp rcx, rsi
    jae .good
    movzx edx, byte [rdi + rcx]
    inc rcx
    test dl, dl
    jz .ret
    cmp dl, 10
    je .ret
    cmp dl, 13
    je .ret
    jmp .l
.good:
    mov eax, 1
.ret:
    ret

; forms_find_ct(rdi=vm, rsi=headers val*) -> rax = Content-Type value (C string in the arena) or 0
; headers: a plain object or a Headers object; the name matches case-insensitively.
forms_find_ct:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [0] val, [24] idx
    mov rbx, rdi
    xor r15d, r15d
    cmp dword [rsi + VAL_TYPE], JVT_HOBJ
    jne .ret
    mov eax, [rsi + VAL_DATA]
    cmp eax, VM_MAX_OBJS
    jae .ret
    imul rcx, rax, HOBJ_SIZE
    lea r12, [rbx + VM_OBJS_OFF + rcx]
    test dword [r12 + HOBJ_FLAGS], OBJF_HEADERS
    jnz .headers
    mov dword [rsp + 24], 0
.pl:
    mov eax, [rsp + 24]
    cmp eax, [r12 + HOBJ_PROP_COUNT]
    jae .ret
    imul rax, rax, PROP_SIZE
    lea r13, [r12 + HOBJ_PROPS + rax]
    inc dword [rsp + 24]
    mov rdi, [r13 + PROP_KEY_PTR]
    test rdi, rdi
    jz .pl
    mov rsi, [r13 + PROP_KEY_LEN]
    lea rdx, [rel fs_h_ctype]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jz .pl
    lea r14, [r13 + PROP_VAL]
    jmp .take
.headers:
    mov dword [rsp + 24], 0
.hl:
    mov rdi, rbx
    mov esi, [r12 + HOBJ_EXTRA]
    call fs_harr
    mov ecx, [rsp + 24]
    cmp ecx, [rax + HARR_LEN]
    jae .ret
    imul rdx, rcx, VAL_SIZE
    mov rax, [rax + HARR_DATA]
    lea r13, [rax + rdx]
    inc dword [rsp + 24]
    cmp dword [r13 + VAL_TYPE], JVT_STR
    jne .hl
    mov rdi, [r13 + VAL_DATA]
    mov rsi, [r13 + VAL_LEN]
    lea rdx, [rel fs_h_ctype]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jz .hl
    mov rdi, rbx
    mov esi, [r12 + HOBJ_EXTRA2]
    mov edx, [rsp + 24]
    dec edx
    lea rcx, [rsp]
    call vm_harr_get
    mov r14, rsp
.take:
    mov rdi, rbx
    mov rsi, r14
    lea rdx, [rsp + 8]
    lea rcx, [rsp + 16]
    call val_to_str
    mov rdi, [rsp + 8]
    mov rsi, [rsp + 16]
    call fs_ct_ok
    test eax, eax
    jz .ret
    mov rdi, rbx
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    call vm_arena_strdup
    mov r15, rax
.ret:
    mov rax, r15
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; forms_xhr_set_header(rdi=vm, rsi=pf): xhr.setRequestHeader(name, value) keeps Content-Type
forms_xhr_set_header:
    push rbx
    push r12
    sub rsp, 56                 ; [0] val, [24] ptr, [32] len
    mov rbx, rdi
    mov r12, rsi
    cmp qword [r12 + PF_ARGC], 2
    jb .ret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS]
    lea rdx, [rsp + 24]
    lea rcx, [rsp + 32]
    call val_to_str
    mov rdi, [rsp + 24]
    mov rsi, [rsp + 32]
    lea rdx, [rel fs_h_ctype]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jz .ret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    lea rdx, [rsp + 24 + 0]
    lea rcx, [rsp + 32]
    call val_to_str
    mov rdi, [rsp + 24]
    mov rsi, [rsp + 32]
    call fs_ct_ok
    test eax, eax
    jz .ret
    mov rdi, rbx
    lea rsi, [r12 + PF_ARGS + VAL_SIZE]
    mov rdx, rsp
    call fs_str_val
    mov rdi, rbx
    mov esi, [r12 + PF_OBJ + VAL_DATA]
    lea rdx, [rel fs_k_ct]
    mov ecx, 4
    mov r8, rsp
    call vm_hobj_set
.ret:
    add rsp, 56
    pop r12
    pop rbx
    ret

; forms_xhr_get_ct(rdi=vm, esi=xhr obj id) -> rax = Content-Type C string or 0
; "__ct" is an ordinary property that page JS can write, so it is checked like a header value
; (no CR / LF / NUL, 1..200 bytes) and copied to a NUL-terminated arena string.
forms_xhr_get_ct:
    push rbx
    sub rsp, 32
    mov rbx, rdi
    lea r8, [rsp]
    lea rdx, [rel fs_k_ct]
    mov ecx, 4
    call vm_hobj_get
    test eax, eax
    jz .none
    cmp dword [rsp + VAL_TYPE], JVT_STR
    jne .none
    mov rdi, [rsp + VAL_DATA]
    mov rsi, [rsp + VAL_LEN]
    call fs_ct_ok
    test eax, eax
    jz .none
    mov rdi, rbx
    mov rsi, [rsp + VAL_DATA]
    mov rdx, [rsp + VAL_LEN]
    call vm_arena_strdup
    jmp .ret
.none:
    xor eax, eax
.ret:
    add rsp, 32
    pop rbx
    ret
