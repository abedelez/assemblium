; src/sys/macos/macos_clipboard.asm - Clipboard API stubs for macOS build
; Full macOS clipboard support is out of scope; local in-process fallback works.

default rel

section .bss
align 16
g_mcb_buf:      resb 16385
g_mcb_len:      resd 1

section .text

global clipboard_init, clipboard_set, clipboard_get
global clipboard_set_text, clipboard_get_text
global clipboard_has_text, clipboard_poll_event, clipboard_local_get

clipboard_init:
    mov dword [rel g_mcb_len], 0
    mov byte [rel g_mcb_buf], 0
    ret

clipboard_local_get:
    lea rax, [rel g_mcb_buf]
    mov edx, [rel g_mcb_len]
    ret

; clipboard_set(edi=which, rsi=ptr, edx=len) -> eax=0
clipboard_set:
    push rbx
    push r12
    push r13
    mov rbx, rsi
    mov r12d, edx
    test rbx, rbx
    jnz .p_ok
    xor r12d, r12d
.p_ok:
    test r12d, r12d
    jns .l_ok
    xor r12d, r12d
.l_ok:
    cmp r12d, 16384
    jbe .c_ok
    mov r12d, 16384
.c_ok:
    lea rdi, [rel g_mcb_buf]
    mov rsi, rbx
    xor eax, eax
    mov ecx, r12d
.cl:
    cmp eax, ecx
    jge .cl_done
    mov r13b, [rsi + rax]
    mov [rdi + rax], r13b
    inc eax
    jmp .cl
.cl_done:
    mov [rel g_mcb_len], r12d
    mov byte [rdi + r12], 0
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

; clipboard_get(edi=which, rsi=out, edx=cap) -> eax=len or -1
clipboard_get:
    test rsi, rsi
    jz .fail
    test edx, edx
    jle .fail
    mov ecx, [rel g_mcb_len]
    test ecx, ecx
    jle .fail
    cmp ecx, edx
    jbe .len_ok
    mov ecx, edx
.len_ok:
    lea r9, [rel g_mcb_buf]
    xor eax, eax
.cp:
    cmp eax, ecx
    jge .cp_done
    mov r8b, [r9 + rax]
    mov [rsi + rax], r8b
    inc eax
    jmp .cp
.cp_done:
    ret
.fail:
    mov eax, -1
    ret

clipboard_set_text:
    mov edx, esi
    mov rsi, rdi
    xor edi, edi
    jmp clipboard_set

clipboard_get_text:
    mov edx, esi
    mov rsi, rdi
    xor edi, edi
    jmp clipboard_get

clipboard_has_text:
    xor eax, eax
    cmp dword [rel g_mcb_len], 0
    jle .ret
    mov eax, 1
.ret:
    ret

clipboard_poll_event:
    xor eax, eax
    ret
