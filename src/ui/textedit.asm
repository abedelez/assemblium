; src/ui/textedit.asm - Shared single-line text editing primitives & undo history
; Pure x86-64 NASM. No syscalls, no libc.

%include "abi.inc"

%define TE_HIST_SLOTS       32
%define TE_HIST_MAX_TEXT    1024
%define TE_HIST_REC_SIZE    (16 + TE_HIST_MAX_TEXT)
%define TE_HIST_FIELDS      5
%define TE_HIST_FIELD_STRIDE (TE_HIST_SLOTS * TE_HIST_REC_SIZE)
%define TE_HIST_TOTAL       (TE_HIST_FIELDS * TE_HIST_FIELD_STRIDE)

; History record layout
%define HR_LEN              0
%define HR_CURSOR           4
%define HR_ANCHOR           8
%define HR_TEXT             16

section .bss
align 16
g_te_tmp:           resb 1088
align 8
g_te_undo_head:     resd TE_HIST_FIELDS
g_te_redo_head:     resd TE_HIST_FIELDS
g_te_undo_cnt:      resd TE_HIST_FIELDS
g_te_redo_cnt:      resd TE_HIST_FIELDS
align 16
g_te_undo_buf:      resb TE_HIST_TOTAL
g_te_redo_buf:      resb TE_HIST_TOTAL

section .text

global te_utf8_prev, te_utf8_next, te_utf8_align
global te_word_left, te_word_right
global te_delete_sel, te_insert_text, te_backspace, te_delete
global te_hist_record, te_hist_undo, te_hist_redo, te_hist_clear_field

; ============================================================================
; te_utf8_prev(rdi=buf, esi=pos) -> eax = previous code-point byte offset
; ============================================================================
te_utf8_prev:
    test esi, esi
    jle .zero
    dec esi
.loop:
    test esi, esi
    jle .ret
    movzx eax, byte [rdi + rsi]
    and eax, 0xC0
    cmp eax, 0x80
    jne .ret
    dec esi
    jmp .loop
.ret:
    mov eax, esi
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; te_utf8_next(rdi=buf, esi=pos, edx=len) -> eax = next code-point byte offset
; ============================================================================
te_utf8_next:
    cmp esi, edx
    jge .at_end
    inc esi
.loop:
    cmp esi, edx
    jge .at_end
    movzx eax, byte [rdi + rsi]
    and eax, 0xC0
    cmp eax, 0x80
    jne .done
    inc esi
    jmp .loop
.done:
    mov eax, esi
    ret
.at_end:
    mov eax, edx
    ret

; ============================================================================
; te_utf8_align(rdi=buf, esi=pos, edx=len) -> eax = code-point boundary <= pos
; ============================================================================
te_utf8_align:
    cmp esi, edx
    jl .chk_neg
    mov eax, edx
    ret
.chk_neg:
    test esi, esi
    jns .loop
    xor eax, eax
    ret
.loop:
    test esi, esi
    jle .done
    movzx eax, byte [rdi + rsi]
    and eax, 0xC0
    cmp eax, 0x80
    jne .done
    dec esi
    jmp .loop
.done:
    mov eax, esi
    ret

; ============================================================================
; Internal: te_is_word_byte(eax=byte) -> eax = 1 if word character
; Clobbers eax only.
; ============================================================================
te_is_word_byte:
    cmp eax, 0x80
    jae .yes
    cmp eax, '0'
    jb .chk_u
    cmp eax, '9'
    jbe .yes
    cmp eax, 'A'
    jb .chk_u
    cmp eax, 'Z'
    jbe .yes
    cmp eax, 'a'
    jb .chk_u
    cmp eax, 'z'
    jbe .yes
.chk_u:
    cmp eax, '_'
    je .yes
    xor eax, eax
    ret
.yes:
    mov eax, 1
    ret

; ============================================================================
; te_word_left(rdi=buf, esi=len, edx=pos) -> eax = previous word boundary
; ============================================================================
te_word_left:
    push rbx
    push r12
    push r13
    mov rbx, rdi                ; buf
    mov r12d, esi               ; len
    mov r13d, edx               ; pos
    cmp r13d, r12d
    jle .p_ok
    mov r13d, r12d
.p_ok:
    test r13d, r13d
    jle .zero

.skip_nonword:
    test r13d, r13d
    jle .zero
    mov rdi, rbx
    mov esi, r13d
    call te_utf8_prev
    mov r13d, eax
    movzx eax, byte [rbx + r13]
    call te_is_word_byte
    test eax, eax
    jz .skip_nonword

.skip_word:
    test r13d, r13d
    jle .done
    mov rdi, rbx
    mov esi, r13d
    call te_utf8_prev
    mov ecx, eax
    movzx eax, byte [rbx + rcx]
    push rcx
    call te_is_word_byte
    pop rcx
    test eax, eax
    jz .done
    mov r13d, ecx
    jmp .skip_word
.done:
    mov eax, r13d
    pop r13
    pop r12
    pop rbx
    ret
.zero:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; te_word_right(rdi=buf, esi=len, edx=pos) -> eax = next word boundary
; ============================================================================
te_word_right:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    test r13d, r13d
    jns .p_ok
    xor r13d, r13d
.p_ok:
    cmp r13d, r12d
    jl .skip_nonword
    mov eax, r12d
    jmp .ret

.skip_nonword:
    cmp r13d, r12d
    jge .at_end
    movzx eax, byte [rbx + r13]
    call te_is_word_byte
    test eax, eax
    jnz .skip_word
    mov rdi, rbx
    mov esi, r13d
    mov edx, r12d
    call te_utf8_next
    mov r13d, eax
    jmp .skip_nonword

.skip_word:
    cmp r13d, r12d
    jge .at_end
    movzx eax, byte [rbx + r13]
    call te_is_word_byte
    test eax, eax
    jz .done
    mov rdi, rbx
    mov esi, r13d
    mov edx, r12d
    call te_utf8_next
    mov r13d, eax
    jmp .skip_word
.at_end:
    mov eax, r12d
    jmp .ret
.done:
    mov eax, r13d
.ret:
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; te_delete_sel(rdi=buf, rsi=len_ptr, rdx=cursor_ptr, rcx=anchor_ptr)
;   -> eax = 1 if selection existed and was deleted, 0 otherwise
; Normalizes cursor/anchor to selection start when deletion happens.
; ============================================================================
te_delete_sel:
    mov eax, [rdx]              ; cursor
    mov r8d, [rcx]              ; anchor
    mov r9d, [rsi]              ; len
    test eax, eax
    jns .c0
    xor eax, eax
.c0:
    cmp eax, r9d
    jle .c1
    mov eax, r9d
.c1:
    test r8d, r8d
    jns .a0
    xor r8d, r8d
.a0:
    cmp r8d, r9d
    jle .a1
    mov r8d, r9d
.a1:
    cmp eax, r8d
    je .none
    mov r10d, eax
    cmp r10d, r8d
    jle .s0
    mov r10d, r8d               ; start = min(cursor, anchor)
.s0:
    mov r11d, eax
    cmp r11d, r8d
    jge .e0
    mov r11d, r8d               ; end = max(cursor, anchor)
.e0:
    mov eax, r11d               ; src idx
    mov r8d, r10d               ; dst idx
.mv:
    cmp eax, r9d
    jge .done
    mov r11b, [rdi + rax]
    mov [rdi + r8], r11b
    inc eax
    inc r8d
    jmp .mv
.done:
    mov r9d, r8d                ; new len
    mov [rsi], r9d
    mov byte [rdi + r9], 0
    mov [rdx], r10d             ; cursor = start
    mov [rcx], r10d             ; anchor = start
    mov eax, 1
    ret
.none:
    xor eax, eax
    ret

; ============================================================================
; te_backspace(rdi=buf, rsi=len_ptr, rdx=cursor_ptr, rcx=anchor_ptr)
;   -> eax = 1 if text changed
; ============================================================================
te_backspace:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    mov eax, [r13]
    cmp eax, [r14]
    je .no_sel
    call te_delete_sel
    test eax, eax
    setnz al
    movzx eax, al
    jmp .out
.no_sel:
    mov esi, [r13]
    test esi, esi
    jle .unchanged
    mov rdi, rbx
    call te_utf8_prev
    mov r11d, eax               ; prev offset
    mov edx, [r12]              ; len
    mov r8d, r11d               ; dst
    mov r9d, [r13]              ; src
.shift_loop:
    cmp r9d, edx
    jge .shift_done
    mov al, [rbx + r9]
    mov [rbx + r8], al
    inc r9d
    inc r8d
    jmp .shift_loop
.shift_done:
    mov [r12], r8d
    mov byte [rbx + r8], 0
    mov [r13], r11d
    mov [r14], r11d
    mov eax, 1
    jmp .out
.unchanged:
    xor eax, eax
.out:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; te_delete(rdi=buf, rsi=len_ptr, rdx=cursor_ptr, rcx=anchor_ptr)
;   -> eax = 1 if text changed
; ============================================================================
te_delete:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx

    mov eax, [r13]
    cmp eax, [r14]
    je .no_sel
    call te_delete_sel
    test eax, eax
    setnz al
    movzx eax, al
    jmp .out
.no_sel:
    mov edx, [r12]              ; len
    mov esi, [r13]              ; pos
    cmp esi, edx
    jge .unchanged
    mov rdi, rbx
    call te_utf8_next
    mov r11d, eax               ; next offset
    mov r8d, r11d               ; src
    mov r9d, [r13]              ; dst
.del_loop:
    cmp r8d, edx
    jge .del_done
    mov al, [rbx + r8]
    mov [rbx + r9], al
    inc r8d
    inc r9d
    jmp .del_loop
.del_done:
    mov [r12], r9d
    mov byte [rbx + r9], 0
    mov eax, [r13]
    mov [r14], eax              ; anchor = cursor
    mov eax, 1
    jmp .out
.unchanged:
    xor eax, eax
.out:
    add rsp, 8
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; te_insert_text(rdi=buf, rsi=len_ptr, rdx=cursor_ptr, rcx=anchor_ptr,
;                r8=src, r9d=src_len, [rsp+8]=cap)
; Normalizes CR/LF/TAB to space, drops other controls and invalid UTF-8,
; replaces selection, truncates at cap (excluding NUL) without splitting
; code points. Returns eax = new length.
; ============================================================================
te_insert_text:
    mov r10d, [rsp + 8]         ; cap (7th arg)
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; locals: [rsp]=cap, [rsp+4]=avail

    mov [rsp + 0], r10d
    mov rbx, rdi                ; buf
    mov rbp, rsi                ; len_ptr
    mov r12, rdx                ; cursor_ptr
    mov r13, rcx                ; anchor_ptr
    mov r14, r8                 ; src
    mov r15d, r9d               ; src_len

    ; Replace selection first (cursor/anchor become selection start)
    mov rdi, rbx
    mov rsi, rbp
    mov rdx, r12
    mov rcx, r13
    call te_delete_sel

    mov eax, [rbp]              ; len after selection removal
    mov ecx, [rsp + 0]          ; cap
    sub ecx, eax                ; available
    test ecx, ecx
    jle .done_no_room
    mov [rsp + 4], ecx

    xor r8d, r8d                ; i
    xor r9d, r9d                ; tmp_len
.norm_loop:
    cmp r8d, r15d
    jge .norm_done
    movzx eax, byte [r14 + r8]
    cmp eax, 0x80
    jae .utf8
    cmp eax, 0x0D               ; CR
    je .ascii_cr
    cmp eax, 0x0A               ; LF
    je .ascii_space
    cmp eax, 0x09               ; TAB
    je .ascii_space
    cmp eax, 0x20
    jb .norm_next
    cmp eax, 0x7F
    je .norm_next
    cmp r9d, [rsp + 4]
    jge .norm_done
    lea rcx, [rel g_te_tmp]
    mov [rcx + r9], al
    inc r9d
    inc r8d
    jmp .norm_loop

.ascii_cr:
    ; Collapse CRLF or CR to a single space
    lea ecx, [r8d + 1]
    cmp ecx, r15d
    jge .ascii_space
    cmp byte [r14 + rcx], 0x0A
    jne .ascii_space
    inc r8d                     ; skip LF following CR
.ascii_space:
    cmp r9d, [rsp + 4]
    jge .norm_done
    lea rcx, [rel g_te_tmp]
    mov byte [rcx + r9], ' '
    inc r9d
    inc r8d
    jmp .norm_loop

.utf8:
    mov ecx, 0
    cmp eax, 0xC2
    jb .norm_next               ; invalid lead / overlong / continuation
    cmp eax, 0xDF
    jbe .u2
    cmp eax, 0xEF
    jbe .u3
    cmp eax, 0xF4
    jbe .u4
    jmp .norm_next
.u2:
    mov ecx, 2
    jmp .u_chk
.u3:
    mov ecx, 3
    jmp .u_chk
.u4:
    mov ecx, 4
.u_chk:
    lea edx, [r8d + ecx]
    cmp edx, r15d
    jg .norm_next
    mov r10d, 1
.u_val:
    cmp r10d, ecx
    jge .u_valid
    lea edx, [r8d + r10d]
    movzx eax, byte [r14 + rdx]
    and eax, 0xC0
    cmp eax, 0x80
    jne .norm_next
    inc r10d
    jmp .u_val
.u_valid:
    lea edx, [r9d + ecx]
    cmp edx, [rsp + 4]
    jg .norm_done
    lea r10, [rel g_te_tmp]
    xor edx, edx
.u_copy:
    cmp edx, ecx
    jge .u_copied
    lea eax, [r8d + edx]
    movzx eax, byte [r14 + rax]
    lea r11d, [r9d + edx]
    mov [r10 + r11], al
    inc edx
    jmp .u_copy
.u_copied:
    add r9d, ecx
    add r8d, ecx
    jmp .norm_loop

.norm_next:
    inc r8d
    jmp .norm_loop

.norm_done:
    test r9d, r9d
    jle .done_no_room

    ; Shift existing tail [pos .. len) right by tmp_len, backwards
    mov eax, [rbp]              ; len
    mov ecx, [r12]              ; pos
    mov edx, eax
    dec edx                     ; src = len-1
    lea r10d, [eax + r9d]       ; new_len
    mov r11d, r10d
    dec r11d                    ; dst = new_len-1
.tail_loop:
    cmp edx, ecx
    jl .tail_done
    mov al, [rbx + rdx]
    mov [rbx + r11], al
    dec edx
    dec r11d
    jmp .tail_loop
.tail_done:
    lea r10, [rel g_te_tmp]
    xor edx, edx
.ins_loop:
    cmp edx, r9d
    jge .ins_done
    mov al, [r10 + rdx]
    lea r11d, [ecx + edx]
    mov [rbx + r11], al
    inc edx
    jmp .ins_loop
.ins_done:
    mov eax, [rbp]
    add eax, r9d
    mov [rbp], eax
    mov byte [rbx + rax], 0
    mov ecx, [r12]
    add ecx, r9d
    mov [r12], ecx
    mov [r13], ecx
    jmp .out

.done_no_room:
    mov eax, [rbp]
    mov ecx, [r12]
    mov [r13], ecx
    mov byte [rbx + rax], 0
.out:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal history helpers
; ============================================================================
; hist_push_record(rdi=base, rsi=head_arr, rdx=cnt_arr, ecx=slot,
;                  r8=buf, r9d=len, [rsp+8]=cursor, [rsp+16]=anchor)
hist_push_record:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r10d, [rsp + 48]        ; cursor (40 pushes + ret 8)
    mov r11d, [rsp + 56]        ; anchor
    mov rbx, rdi                ; base
    mov r12d, ecx               ; slot
    mov r13, r8                 ; buf
    mov r14d, r9d               ; len
    mov r15d, [rdx + r12*4]     ; count
    mov eax, [rsi + r12*4]      ; head
    cmp r15d, TE_HIST_SLOTS
    jb .have_space
    ; Full: overwrite oldest at head, advance head, count stays
    mov ecx, eax                ; idx = head
    inc eax
    and eax, TE_HIST_SLOTS - 1
    mov [rsi + r12*4], eax
    jmp .have_idx
.have_space:
    lea ecx, [eax + r15d]
    and ecx, TE_HIST_SLOTS - 1  ; idx = head + count
    inc r15d
    mov [rdx + r12*4], r15d
.have_idx:
    imul eax, r12d, TE_HIST_SLOTS
    add eax, ecx
    imul rax, rax, TE_HIST_REC_SIZE
    add rax, rbx                ; rec ptr
    cmp r14d, TE_HIST_MAX_TEXT
    jle .len_ok
    mov r14d, TE_HIST_MAX_TEXT
.len_ok:
    mov [rax + HR_LEN], r14d
    mov [rax + HR_CURSOR], r10d
    mov [rax + HR_ANCHOR], r11d
    lea rdi, [rax + HR_TEXT]
    mov rsi, r13
    xor ecx, ecx
.cp_loop:
    cmp ecx, r14d
    jge .cp_done
    mov dl, [rsi + rcx]
    mov [rdi + rcx], dl
    inc ecx
    jmp .cp_loop
.cp_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; hist_pop_record(rdi=base, rsi=head_arr, rdx=cnt_arr, ecx=slot,
;                 r8=out_buf, r9d=cap)
;   -> eax = restored length (or -1 if empty), edx = cursor, ecx = anchor
hist_pop_record:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r10d, ecx               ; slot
    mov r11d, [rdx + r10*4]     ; count
    test r11d, r11d
    jle .empty
    dec r11d
    mov [rdx + r10*4], r11d
    mov eax, [rsi + r10*4]      ; head
    lea eax, [eax + r11d]
    and eax, TE_HIST_SLOTS - 1  ; idx
    imul ecx, r10d, TE_HIST_SLOTS
    add ecx, eax
    imul rcx, rcx, TE_HIST_REC_SIZE
    add rcx, rdi                ; rec ptr
    mov r12d, [rcx + HR_LEN]
    cmp r12d, r9d
    jle .len_ok
    mov r12d, r9d
.len_ok:
    lea rsi, [rcx + HR_TEXT]
    mov rdi, r8
    xor r13d, r13d
.cp_loop:
    cmp r13d, r12d
    jge .cp_done
    mov al, [rsi + r13]
    mov [rdi + r13], al
    inc r13d
    jmp .cp_loop
.cp_done:
    mov byte [rdi + r12], 0
    mov eax, r12d
    mov edx, [rcx + HR_CURSOR]
    test edx, edx
    jns .c0
    xor edx, edx
.c0:
    cmp edx, eax
    jle .c_ok
    mov edx, eax
.c_ok:
    mov r10d, [rcx + HR_ANCHOR]
    test r10d, r10d
    jns .a0
    xor r10d, r10d
.a0:
    cmp r10d, eax
    jle .a_ok
    mov r10d, eax
.a_ok:
    mov ecx, r10d
    jmp .out
.empty:
    mov eax, -1
    xor edx, edx
    xor ecx, ecx
.out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; te_hist_record(edi=field, rsi=buf, edx=len, ecx=cursor, r8d=anchor)
; Records current state on the field's undo stack and clears redo.
; ============================================================================
te_hist_record:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov ebx, edi
    dec ebx
    cmp ebx, TE_HIST_FIELDS
    jae .done
    mov r12, rsi                ; buf
    mov r13d, edx               ; len
    mov r14d, ecx               ; cursor
    mov r15d, r8d               ; anchor
    push r15                    ; arg8: anchor
    push r14                    ; arg7: cursor
    lea rdi, [rel g_te_undo_buf]
    lea rsi, [rel g_te_undo_head]
    lea rdx, [rel g_te_undo_cnt]
    mov ecx, ebx
    mov r8, r12
    mov r9d, r13d
    call hist_push_record
    add rsp, 16
    lea rax, [rel g_te_redo_cnt]
    mov dword [rax + rbx*4], 0
    lea rax, [rel g_te_redo_head]
    mov dword [rax + rbx*4], 0
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; te_hist_undo(edi=field, rsi=buf, rdx=len_ptr, rcx=cursor_ptr, r8=anchor_ptr,
;              r9d=cap) -> eax = new length, or -1 if nothing to undo
; ============================================================================
te_hist_undo:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov [rsp], r9d              ; cap
    mov ebx, edi
    dec ebx
    cmp ebx, TE_HIST_FIELDS
    jae .fail
    mov r12, rsi                ; buf
    mov r13, rdx                ; len_ptr
    mov r14, rcx                ; cursor_ptr
    mov r15, r8                 ; anchor_ptr
    lea rax, [rel g_te_undo_cnt]
    mov eax, [rax + rbx*4]
    test eax, eax
    jle .fail

    ; Push current state onto redo stack
    mov eax, [r13]
    mov ecx, [r14]
    mov edx, [r15]
    push rdx                    ; arg8: anchor
    push rcx                    ; arg7: cursor
    lea rdi, [rel g_te_redo_buf]
    lea rsi, [rel g_te_redo_head]
    lea rdx, [rel g_te_redo_cnt]
    mov ecx, ebx
    mov r8, r12
    mov r9d, eax
    call hist_push_record
    add rsp, 16

    ; Pop undo top
    lea rdi, [rel g_te_undo_buf]
    lea rsi, [rel g_te_undo_head]
    lea rdx, [rel g_te_undo_cnt]
    mov ecx, ebx
    mov r8, r12
    mov r9d, [rsp]
    call hist_pop_record        ; eax=len, edx=cursor, ecx=anchor
    test eax, eax
    js .fail
    mov [r13], eax
    mov [r14], edx
    mov [r15], ecx
    jmp .out
.fail:
    mov eax, -1
.out:
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; te_hist_redo(edi=field, rsi=buf, rdx=len_ptr, rcx=cursor_ptr, r8=anchor_ptr,
;              r9d=cap) -> eax = new length, or -1 if nothing to redo
; ============================================================================
te_hist_redo:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 8
    mov [rsp], r9d
    mov ebx, edi
    dec ebx
    cmp ebx, TE_HIST_FIELDS
    jae .fail
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    mov r15, r8
    lea rax, [rel g_te_redo_cnt]
    mov eax, [rax + rbx*4]
    test eax, eax
    jle .fail

    ; Push current state onto undo stack
    mov eax, [r13]
    mov ecx, [r14]
    mov edx, [r15]
    push rdx
    push rcx
    lea rdi, [rel g_te_undo_buf]
    lea rsi, [rel g_te_undo_head]
    lea rdx, [rel g_te_undo_cnt]
    mov ecx, ebx
    mov r8, r12
    mov r9d, eax
    call hist_push_record
    add rsp, 16

    ; Pop redo top
    lea rdi, [rel g_te_redo_buf]
    lea rsi, [rel g_te_redo_head]
    lea rdx, [rel g_te_redo_cnt]
    mov ecx, ebx
    mov r8, r12
    mov r9d, [rsp]
    call hist_pop_record
    test eax, eax
    js .fail
    mov [r13], eax
    mov [r14], edx
    mov [r15], ecx
    jmp .out
.fail:
    mov eax, -1
.out:
    add rsp, 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; te_hist_clear_field(edi=field) - clear undo and redo stacks for a field
; ============================================================================
te_hist_clear_field:
    mov eax, edi
    dec eax
    cmp eax, TE_HIST_FIELDS
    jae .ret
    lea rcx, [rel g_te_undo_head]
    mov dword [rcx + rax*4], 0
    lea rcx, [rel g_te_redo_head]
    mov dword [rcx + rax*4], 0
    lea rcx, [rel g_te_undo_cnt]
    mov dword [rcx + rax*4], 0
    lea rcx, [rel g_te_redo_cnt]
    mov dword [rcx + rax*4], 0
.ret:
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
