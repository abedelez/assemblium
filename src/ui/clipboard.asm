; src/ui/clipboard.asm - Clipboard manager with local UTF-8 fallback
; Pure x86-64 NASM (Linux). Dispatches to raw X11 or Wayland selection backends.
;
; Exports:
;   clipboard_init(edi=backend)                 backend: 0=X11, 1=Wayland
;   clipboard_set(edi=which, rsi=ptr, edx=len)  which: 0=CLIPBOARD, 1=PRIMARY
;   clipboard_get(edi=which, rsi=out, edx=cap) -> eax=len or -1
;   clipboard_set_text(rdi=ptr, esi=len)
;   clipboard_get_text(rdi=out, rsi=cap) -> eax=len or -1
;   clipboard_has_text() -> eax=1/0
;   clipboard_poll_event(rdi=ev) -> eax=0 (platform modules handle events)
;   clipboard_local_get(edi=which) -> rax=ptr, edx=len

%include "abi.inc"

extern mem_copy, mem_zero
extern x11_clipboard_set, x11_clipboard_get
extern wl_clipboard_set, wl_clipboard_get

%define CB_CAP      16384

section .bss
alignb 16
g_cb_buf:        resb CB_CAP + 1
g_cb_len:        resd 1
alignb 16
g_cb_prim_buf:   resb CB_CAP + 1
g_cb_prim_len:   resd 1
g_cb_backend:    resd 1

section .text

global clipboard_init, clipboard_set, clipboard_get
global clipboard_set_text, clipboard_get_text
global clipboard_has_text, clipboard_poll_event, clipboard_local_get

; ============================================================================
; clipboard_init(edi=backend)
; ============================================================================
clipboard_init:
    mov [rel g_cb_backend], edi
    mov dword [rel g_cb_len], 0
    mov dword [rel g_cb_prim_len], 0
    mov byte [rel g_cb_buf], 0
    mov byte [rel g_cb_prim_buf], 0
    ret

; ============================================================================
; clipboard_local_get(edi=which) -> rax=buf ptr, edx=len
; ============================================================================
clipboard_local_get:
    test edi, edi
    jnz .prim
    lea rax, [rel g_cb_buf]
    mov edx, [rel g_cb_len]
    ret
.prim:
    lea rax, [rel g_cb_prim_buf]
    mov edx, [rel g_cb_prim_len]
    ret

; ============================================================================
; clipboard_set(edi=which, rsi=ptr, edx=len) -> eax=0
; Stores text in local fallback and publishes it to the display backend.
; ============================================================================
clipboard_set:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov ebx, edi                ; which
    mov r12, rsi                ; src ptr
    mov r13d, edx               ; len
    test r12, r12
    jnz .ptr_ok
    xor r13d, r13d
.ptr_ok:
    test r13d, r13d
    jns .len_pos
    xor r13d, r13d
.len_pos:
    cmp r13d, CB_CAP
    jbe .len_ok
    mov r13d, CB_CAP
.len_ok:
    test ebx, ebx
    jnz .store_primary
    lea r14, [rel g_cb_buf]
    mov [rel g_cb_len], r13d
    jmp .do_copy
.store_primary:
    lea r14, [rel g_cb_prim_buf]
    mov [rel g_cb_prim_len], r13d
.do_copy:
    mov rdi, r14
    mov rsi, r12
    mov edx, r13d
    call mem_copy
    mov byte [r14 + r13], 0

    ; Publish to platform selection (ignore failures; local fallback stays)
    mov edi, ebx
    mov rsi, r14
    mov edx, r13d
    mov eax, [rel g_cb_backend]
    cmp eax, 1
    je .pub_wl
    call x11_clipboard_set
    jmp .done
.pub_wl:
    call wl_clipboard_set
.done:
    xor eax, eax
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; clipboard_get(edi=which, rsi=out, edx=cap) -> eax=len or -1
; Tries system selection first, falls back to local buffer.
; ============================================================================
clipboard_get:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov ebx, edi                ; which
    mov r12, rsi                ; out
    mov r13d, edx               ; cap
    test r12, r12
    jz .fail
    test r13d, r13d
    jle .fail
    cmp r13d, CB_CAP
    jbe .cap_ok
    mov r13d, CB_CAP
.cap_ok:
    mov eax, [rel g_cb_backend]
    cmp eax, 1
    je .try_wl
    mov edi, ebx
    mov rsi, r12
    mov edx, r13d
    call x11_clipboard_get
    jmp .after_plat
.try_wl:
    test ebx, ebx
    jnz .fail                   ; Wayland core has no primary selection
    mov edi, ebx
    mov rsi, r12
    mov edx, r13d
    call wl_clipboard_get
.after_plat:
    test eax, eax
    js .use_fallback
    ; Cache external text into local fallback buffer
    mov r14d, eax
    test ebx, ebx
    jnz .cache_prim
    lea rdi, [rel g_cb_buf]
    jmp .cache_go
.cache_prim:
    lea rdi, [rel g_cb_prim_buf]
.cache_go:
    mov [rsp], rdi
    mov rsi, r12
    mov edx, r14d
    call mem_copy
    mov rdi, [rsp]
    mov byte [rdi + r14], 0
    test ebx, ebx
    jnz .cache_set_prim
    mov [rel g_cb_len], r14d
    jmp .ret_len
.cache_set_prim:
    mov [rel g_cb_prim_len], r14d
.ret_len:
    mov eax, r14d
    jmp .out

.use_fallback:
    test ebx, ebx
    jnz .fb_prim
    lea rsi, [rel g_cb_buf]
    mov ecx, [rel g_cb_len]
    jmp .fb_copy
.fb_prim:
    lea rsi, [rel g_cb_prim_buf]
    mov ecx, [rel g_cb_prim_len]
.fb_copy:
    test ecx, ecx
    jle .fail
    cmp ecx, r13d
    jbe .fb_len_ok
    mov ecx, r13d
.fb_len_ok:
    mov rdi, r12
    mov edx, ecx
    mov [rsp], ecx
    call mem_copy
    mov eax, [rsp]
    jmp .out
.fail:
    mov eax, -1
.out:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; clipboard_set_text(rdi=ptr, esi=len) -> eax=0
; ============================================================================
clipboard_set_text:
    mov edx, esi
    mov rsi, rdi
    xor edi, edi
    jmp clipboard_set

; ============================================================================
; clipboard_get_text(rdi=out, rsi=cap) -> eax=len or -1
; ============================================================================
clipboard_get_text:
    mov edx, esi
    mov rsi, rdi
    xor edi, edi
    jmp clipboard_get

; ============================================================================
; clipboard_has_text() -> eax=1 if local clipboard buffer non-empty
; ============================================================================
clipboard_has_text:
    xor eax, eax
    cmp dword [rel g_cb_len], 0
    jle .ret
    mov eax, 1
.ret:
    ret

; ============================================================================
; clipboard_poll_event(rdi=ev) -> eax=0
; Selection protocol events are handled inside the display backends.
; ============================================================================
clipboard_poll_event:
    xor eax, eax
    ret
