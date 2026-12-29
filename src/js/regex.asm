; src/js/regex.asm - Pure x86-64 NFA/Backtracking RegExp Engine
; Zero C, zero libc, zero external libraries.
;
; Supports:
;   - Literals, '.' (any non-newline), '^', '$'
;   - Escapes: \d, \D, \w, \W, \s, \S, \n, \r, \t, \., \\, etc.
;   - Character classes [...] and negated [^...] with ranges & escapes
;   - Quantifiers *, +, ? (greedy and lazy *?, +?, ??)
;   - Alternation a|b and grouping (...) / (?:...) with up to 8 capture groups
;   - Flags: 'i' (case-insensitive, bit 0), 'g' (global, bit 1)
;
; Exports:
;   regex_test(rdi=pat, esi=pat_len, rdx=flags, rcx=str, r8d=str_len) -> eax (1/0)
;   regex_find(rdi=pat, esi=pat_len, rdx=flags, rcx=str, r8d=str_len,
;              r9=match_start_out, [rsp+8]=match_end_out) -> eax (1/0)
;   regex_replace(rdi=pat, esi=pat_len, rdx=flags, rcx=str, r8d=str_len,
;                 r9=repl_ptr, [rsp+8]=repl_len, [rsp+16]=out_buf, [rsp+24]=out_cap) -> rax=out_len
;   regex_get_captures(rdi=starts_8d, rsi=ends_8d) -> eax (group_count)

%include "syscall.inc"

; ============================================================================
; Constants & NFA Bytecode Definitions
; ============================================================================
%define REGEX_FLAG_I        1
%define REGEX_FLAG_G        2

%define ROP_CHAR            1       ; arg1 = byte
%define ROP_ANY             2       ; any byte except \n, \r
%define ROP_CLASS           3       ; arg1 = class_idx (0..31)
%define ROP_BOL             4       ; sp == 0
%define ROP_EOL             5       ; sp == str_len
%define ROP_JMP             6       ; arg1 = target pc
%define ROP_SPLIT           7       ; arg1 = first pc, arg2 = second pc
%define ROP_SAVE            8       ; arg1 = capture slot (0..15)
%define ROP_MATCH           9       ; accept
%define ROP_LA_POS          10      ; positive lookahead: arg1 = sub_pc, arg2 = next_pc
%define ROP_LA_NEG          11      ; negative lookahead: arg1 = sub_pc, arg2 = next_pc
%define ROP_WB              12      ; \b word boundary
%define ROP_NWB             13      ; \B non-word boundary

%define RE_MAX_INSNS        256
%define RE_MAX_CLASSES      32
%define RE_MAX_GROUPS       8
%define RE_CAP_SLOTS        16      ; 8 groups * 2 (start, end)
%define RE_BT_MAX           2048
%define RE_STEP_BUDGET      1000000

; Backtrack stack entry (72 bytes)
%define BT_PC               0       ; dword
%define BT_SP               4       ; dword
%define BT_CAPS             8       ; 16 * 4 = 64 bytes
%define BT_SIZE             72

; Stack-allocated RegexCtx layout (~12608 bytes)
%define RC_PAT              0       ; qword
%define RC_PAT_LEN          8       ; dword
%define RC_POS              12      ; dword
%define RC_FLAGS            16      ; dword
%define RC_ERR              20      ; dword
%define RC_INSN_CNT         24      ; dword
%define RC_CLS_CNT          28      ; dword
%define RC_GRP_CNT          32      ; dword
%define RC_STR              40      ; qword
%define RC_STR_LEN          48      ; dword
%define RC_BT_SP            52      ; dword
%define RC_CAPS             64      ; 16 * 4 = 64 bytes (64..127)
%define RC_INSNS            128     ; 256 * 8 = 2048 bytes (128..2175)
%define RC_CLASSES          2176    ; 32 * 32 = 1024 bytes (2176..3199)
%define RC_SIZE             3200

section .bss
alignb 8
g_regex_last_grp_cnt:   resd 1
g_regex_last_caps:      resd RE_CAP_SLOTS
alignb 16
g_regex_bt:             resb RE_BT_MAX * BT_SIZE

section .text

global regex_test, regex_find, regex_replace, regex_get_captures

; ============================================================================
; Internal: re_parse_flags(rdi=flags_arg) -> eax = bitmask (bit0=i, bit1=g)
; Accepts either a numeric bitmask (< 4096) or a NUL-terminated flags string.
; ============================================================================
re_parse_flags:
    xor eax, eax
    test rdi, rdi
    jz .done
    cmp rdi, 4096
    jae .str_flags
    mov eax, edi
    and eax, 3
    ret
.str_flags:
    xor ecx, ecx
.loop:
    cmp ecx, 8
    jae .done
    movzx edx, byte [rdi + rcx]
    test dl, dl
    jz .done
    cmp dl, 'i'
    je .set_i
    cmp dl, 'I'
    je .set_i
    cmp dl, 'g'
    je .set_g
    cmp dl, 'G'
    je .set_g
    jmp .next
.set_i:
    or eax, REGEX_FLAG_I
    jmp .next
.set_g:
    or eax, REGEX_FLAG_G
.next:
    inc ecx
    jmp .loop
.done:
    ret

; ============================================================================
; Internal: re_emit(rbx=ctx, al=op, dx=arg1, cx=arg2) -> eax = insn_idx or -1
; ============================================================================
re_emit:
    mov r8d, [rbx + RC_INSN_CNT]
    cmp r8d, RE_MAX_INSNS
    jae .full
    mov byte [rbx + RC_INSNS + r8*8 + 0], al
    mov byte [rbx + RC_INSNS + r8*8 + 1], 0
    mov word [rbx + RC_INSNS + r8*8 + 2], dx
    mov word [rbx + RC_INSNS + r8*8 + 4], cx
    mov word [rbx + RC_INSNS + r8*8 + 6], 0
    mov eax, r8d
    inc r8d
    mov [rbx + RC_INSN_CNT], r8d
    ret
.full:
    mov dword [rbx + RC_ERR], 1
    mov eax, -1
    ret

; ============================================================================
; Internal: re_shift_insns(rbx=ctx, edi=start_idx)
; Shifts instructions [start_idx .. insn_cnt-1] right by 1 slot and adjusts
; any JMP/SPLIT targets >= start_idx by +1. Leaves slot start_idx free.
; ============================================================================
re_shift_insns:
    mov ecx, [rbx + RC_INSN_CNT]
    cmp ecx, RE_MAX_INSNS
    jae .full
    inc dword [rbx + RC_INSN_CNT]
.sh_loop:
    cmp ecx, edi
    jbe .sh_done
    dec ecx
    mov rax, [rbx + RC_INSNS + rcx*8]
    ; Adjust targets inside shifted instruction if JMP, SPLIT, LA_POS, or LA_NEG
    cmp al, ROP_JMP
    je .adj1
    cmp al, ROP_SPLIT
    je .adj2
    cmp al, ROP_LA_POS
    je .adj2
    cmp al, ROP_LA_NEG
    jne .store
.adj2:
    movzx edx, word [rbx + RC_INSNS + rcx*8 + 4]
    cmp edx, edi
    jb .adj1
    inc edx
    mov [rbx + RC_INSNS + rcx*8 + 4], dx
.adj1:
    movzx edx, word [rbx + RC_INSNS + rcx*8 + 2]
    cmp edx, edi
    jb .reload
    inc edx
    mov [rbx + RC_INSNS + rcx*8 + 2], dx
.reload:
    mov rax, [rbx + RC_INSNS + rcx*8]
.store:
    mov [rbx + RC_INSNS + rcx*8 + 8], rax
    jmp .sh_loop
.sh_done:
    ret
.full:
    mov dword [rbx + RC_ERR], 1
    ret

; ============================================================================
; Internal: re_alloc_class(rbx=ctx) -> eax = class_idx (0..31) or -1
; Zeroes the 32-byte bitmap for the allocated class.
; ============================================================================
re_alloc_class:
    mov eax, [rbx + RC_CLS_CNT]
    cmp eax, RE_MAX_CLASSES
    jae .full
    inc dword [rbx + RC_CLS_CNT]
    mov ecx, eax
    shl ecx, 5
    lea rdx, [rbx + RC_CLASSES + rcx]
    mov qword [rdx + 0], 0
    mov qword [rdx + 8], 0
    mov qword [rdx + 16], 0
    mov qword [rdx + 24], 0
    ret
.full:
    mov dword [rbx + RC_ERR], 1
    mov eax, -1
    ret

; ============================================================================
; Internal: re_cls_set_bit(rdi=bitmap_ptr, esi=ch_byte)
; ============================================================================
re_cls_set_bit:
    and esi, 0xFF
    mov eax, esi
    shr eax, 3
    mov ecx, esi
    and ecx, 7
    mov edx, 1
    shl edx, cl
    or byte [rdi + rax], dl
    ret

; ============================================================================
; Internal: re_cls_set_range(rdi=bitmap_ptr, esi=lo, edx=hi)
; ============================================================================
re_cls_set_range:
    push rbx
    mov ebx, esi
    and ebx, 0xFF
    and edx, 0xFF
.loop:
    cmp ebx, edx
    ja .done
    mov eax, ebx
    shr eax, 3
    mov ecx, ebx
    and ecx, 7
    mov r8d, 1
    shl r8d, cl
    or byte [rdi + rax], r8b
    inc ebx
    jmp .loop
.done:
    pop rbx
    ret

; ============================================================================
; Internal: re_cls_add_shorthand(rdi=bitmap_ptr, sil=esc_char) -> eax (1 if shorthand, 0 if literal)
; Handles \d, \D, \w, \W, \s, \S
; ============================================================================
re_cls_add_shorthand:
    push rbx
    push r12
    sub rsp, 32
    mov r12, rdi
    movzx ebx, sil

    cmp bl, 'd'
    je .is_d
    cmp bl, 'D'
    je .is_D
    cmp bl, 'w'
    je .is_w
    cmp bl, 'W'
    je .is_W
    cmp bl, 's'
    je .is_s
    cmp bl, 'S'
    je .is_S
    xor eax, eax
    jmp .ret

.is_d:
    mov rdi, r12
    mov esi, '0'
    mov edx, '9'
    call re_cls_set_range
    mov eax, 1
    jmp .ret

.is_D:
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov rdi, rsp
    mov esi, '0'
    mov edx, '9'
    call re_cls_set_range
    jmp .or_not

.is_w:
    mov rdi, r12
    mov esi, '0'
    mov edx, '9'
    call re_cls_set_range
    mov rdi, r12
    mov esi, 'A'
    mov edx, 'Z'
    call re_cls_set_range
    mov rdi, r12
    mov esi, 'a'
    mov edx, 'z'
    call re_cls_set_range
    mov rdi, r12
    mov esi, '_'
    call re_cls_set_bit
    mov eax, 1
    jmp .ret

.is_W:
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov rdi, rsp
    mov esi, '0'
    mov edx, '9'
    call re_cls_set_range
    mov rdi, rsp
    mov esi, 'A'
    mov edx, 'Z'
    call re_cls_set_range
    mov rdi, rsp
    mov esi, 'a'
    mov edx, 'z'
    call re_cls_set_range
    mov rdi, rsp
    mov esi, '_'
    call re_cls_set_bit
    jmp .or_not

.is_s:
    mov rdi, r12
    mov esi, ' '
    call re_cls_set_bit
    mov rdi, r12
    mov esi, 9                  ; \t
    call re_cls_set_bit
    mov rdi, r12
    mov esi, 10                 ; \n
    call re_cls_set_bit
    mov rdi, r12
    mov esi, 11                 ; \v
    call re_cls_set_bit
    mov rdi, r12
    mov esi, 12                 ; \f
    call re_cls_set_bit
    mov rdi, r12
    mov esi, 13                 ; \r
    call re_cls_set_bit
    mov eax, 1
    jmp .ret

.is_S:
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov rdi, rsp
    mov esi, ' '
    call re_cls_set_bit
    mov rdi, rsp
    mov esi, 9
    call re_cls_set_bit
    mov rdi, rsp
    mov esi, 10
    call re_cls_set_bit
    mov rdi, rsp
    mov esi, 11
    call re_cls_set_bit
    mov rdi, rsp
    mov esi, 12
    call re_cls_set_bit
    mov rdi, rsp
    mov esi, 13
    call re_cls_set_bit

.or_not:
    xor ecx, ecx
.on_l:
    cmp ecx, 4
    jae .on_d
    mov rax, [rsp + rcx*8]
    not rax
    or [r12 + rcx*8], rax
    inc ecx
    jmp .on_l
.on_d:
    mov eax, 1

.ret:
    add rsp, 32
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: re_decode_esc_char(al=ch) -> al=decoded char
; ============================================================================
re_decode_esc_char:
    cmp al, 'n'
    je .nl
    cmp al, 'r'
    je .cr
    cmp al, 't'
    je .tab
    cmp al, 'f'
    je .ff
    cmp al, 'v'
    je .vt
    ret
.nl:  mov al, 10
      ret
.cr:  mov al, 13
      ret
.tab: mov al, 9
      ret
.ff:  mov al, 12
      ret
.vt:  mov al, 11
      ret

; ============================================================================
; Recursive-Descent Compiler:
;   re_parse_alt(rbx=ctx)
;   re_parse_concat(rbx=ctx)
;   re_parse_atom(rbx=ctx)
; ============================================================================
re_parse_alt:
    push r12
    push r13
    push r14

    ; Parse first branch
    mov r12d, [rbx + RC_INSN_CNT]
    call re_parse_concat
    cmp dword [rbx + RC_ERR], 0
    jne .done

.alt_loop:
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .done
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], '|'
    jne .done
    inc dword [rbx + RC_POS]    ; consume '|'

    ; Insert SPLIT (r12+1), L_rhs at r12
    mov edi, r12d
    call re_shift_insns
    cmp dword [rbx + RC_ERR], 0
    jne .done
    ; Emit JMP placeholder after LHS
    mov al, ROP_JMP
    xor edx, edx
    xor ecx, ecx
    call re_emit
    test eax, eax
    js .done
    mov r13d, eax               ; jmp_idx
    mov r14d, [rbx + RC_INSN_CNT] ; rhs_start

    ; Patch SPLIT at r12
    mov byte [rbx + RC_INSNS + r12*8 + 0], ROP_SPLIT
    lea eax, [r12d + 1]
    mov word [rbx + RC_INSNS + r12*8 + 2], ax
    mov word [rbx + RC_INSNS + r12*8 + 4], r14w

    ; Parse RHS branch (as concat; loop handles additional '|')
    call re_parse_concat
    cmp dword [rbx + RC_ERR], 0
    jne .done

    ; Patch JMP at r13 to end of RHS
    mov eax, [rbx + RC_INSN_CNT]
    mov word [rbx + RC_INSNS + r13*8 + 2], ax
    jmp .alt_loop

.done:
    pop r14
    pop r13
    pop r12
    ret

re_parse_concat:
    push r12
    push r13
    push r14

.loop:
    cmp dword [rbx + RC_ERR], 0
    jne .done
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .done
    mov rdx, [rbx + RC_PAT]
    movzx ecx, byte [rdx + rax]
    cmp cl, '|'
    je .done
    cmp cl, ')'
    je .done

    mov r12d, [rbx + RC_INSN_CNT] ; atom_start
    call re_parse_atom
    cmp dword [rbx + RC_ERR], 0
    jne .done

    ; Check quantifier (*, +, ?) with optional lazy modifier (?)
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .loop
    mov rdx, [rbx + RC_PAT]
    movzx ecx, byte [rdx + rax]
    cmp cl, '*'
    je .q_star
    cmp cl, '+'
    je .q_plus
    cmp cl, '?'
    je .q_quest
    jmp .loop

.q_star:
    inc dword [rbx + RC_POS]
    xor r14d, r14d              ; lazy = 0
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .qs_emit
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], '?'
    jne .qs_emit
    inc dword [rbx + RC_POS]
    mov r14d, 1
.qs_emit:
    ; Shift atom right by 1 -> SPLIT at r12, body at r12+1..end, trailing SPLIT at end
    mov edi, r12d
    call re_shift_insns
    cmp dword [rbx + RC_ERR], 0
    jne .done
    mov r13d, [rbx + RC_INSN_CNT]
    inc r13d                    ; L_after = trailing_split_idx + 1
    lea edx, [r12d + 1]         ; L_body
    mov ecx, r13d               ; L_after
    test r14d, r14d
    jz .qs_greedy
    xchg edx, ecx
.qs_greedy:
    mov byte [rbx + RC_INSNS + r12*8 + 0], ROP_SPLIT
    mov word [rbx + RC_INSNS + r12*8 + 2], dx
    mov word [rbx + RC_INSNS + r12*8 + 4], cx
    mov al, ROP_SPLIT
    call re_emit
    jmp .loop

.q_plus:
    inc dword [rbx + RC_POS]
    xor r14d, r14d
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .qp_emit
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], '?'
    jne .qp_emit
    inc dword [rbx + RC_POS]
    mov r14d, 1
.qp_emit:
    mov edx, r12d               ; L_body
    mov ecx, [rbx + RC_INSN_CNT]
    inc ecx                     ; L_after
    test r14d, r14d
    jz .qp_greedy
    xchg edx, ecx
.qp_greedy:
    mov al, ROP_SPLIT
    call re_emit
    jmp .loop

.q_quest:
    inc dword [rbx + RC_POS]
    xor r14d, r14d
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .qq_emit
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], '?'
    jne .qq_emit
    inc dword [rbx + RC_POS]
    mov r14d, 1
.qq_emit:
    mov edi, r12d
    call re_shift_insns
    cmp dword [rbx + RC_ERR], 0
    jne .done
    lea edx, [r12d + 1]         ; L_body
    mov ecx, [rbx + RC_INSN_CNT] ; L_after
    test r14d, r14d
    jz .qq_greedy
    xchg edx, ecx
.qq_greedy:
    mov byte [rbx + RC_INSNS + r12*8 + 0], ROP_SPLIT
    mov word [rbx + RC_INSNS + r12*8 + 2], dx
    mov word [rbx + RC_INSNS + r12*8 + 4], cx
    jmp .loop

.done:
    pop r14
    pop r13
    pop r12
    ret

re_parse_atom:
    push r12
    push r13
    push r14
    push r15

    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .done
    mov rdx, [rbx + RC_PAT]
    movzx ecx, byte [rdx + rax]
    inc dword [rbx + RC_POS]

    cmp cl, '^'
    je .a_bol
    cmp cl, '$'
    je .a_eol
    cmp cl, '.'
    je .a_any
    cmp cl, '('
    je .a_group
    cmp cl, '['
    je .a_class
    cmp cl, '\'
    je .a_escape

    ; Literal char
    mov al, ROP_CHAR
    mov dx, cx
    xor ecx, ecx
    call re_emit
    jmp .done

.a_bol:
    mov al, ROP_BOL
    xor edx, edx
    xor ecx, ecx
    call re_emit
    jmp .done

.a_eol:
    mov al, ROP_EOL
    xor edx, edx
    xor ecx, ecx
    call re_emit
    jmp .done

.a_any:
    mov al, ROP_ANY
    xor edx, edx
    xor ecx, ecx
    call re_emit
    jmp .done

.a_escape:
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .esc_lit_bs
    mov rdx, [rbx + RC_PAT]
    movzx r12d, byte [rdx + rax]
    inc dword [rbx + RC_POS]

    ; Check word boundaries \b and \B
    cmp r12b, 'b'
    je .esc_wb
    cmp r12b, 'B'
    je .esc_nwb

    ; Check shorthand classes \d \D \w \W \s \S
    cmp r12b, 'd'
    je .esc_cls
    cmp r12b, 'D'
    je .esc_cls
    cmp r12b, 'w'
    je .esc_cls
    cmp r12b, 'W'
    je .esc_cls
    cmp r12b, 's'
    je .esc_cls
    cmp r12b, 'S'
    je .esc_cls

    mov al, r12b
    call re_decode_esc_char
    movzx edx, al
    mov al, ROP_CHAR
    xor ecx, ecx
    call re_emit
    jmp .done

.esc_wb:
    mov al, ROP_WB
    xor edx, edx
    xor ecx, ecx
    call re_emit
    jmp .done

.esc_nwb:
    mov al, ROP_NWB
    xor edx, edx
    xor ecx, ecx
    call re_emit
    jmp .done

.esc_lit_bs:
    mov al, ROP_CHAR
    mov dx, '\'
    xor ecx, ecx
    call re_emit
    jmp .done

.esc_cls:
    call re_alloc_class
    test eax, eax
    js .done
    mov r13d, eax
    mov ecx, eax
    shl ecx, 5
    lea rdi, [rbx + RC_CLASSES + rcx]
    mov sil, r12b
    call re_cls_add_shorthand
    mov al, ROP_CLASS
    mov dx, r13w
    xor ecx, ecx
    call re_emit
    jmp .done

.a_group:
    ; Check non-capturing (?:...), positive lookahead (?=...), negative lookahead (?!...)
    mov r12d, -1                ; group_idx (-1 = non-capturing)
    mov eax, [rbx + RC_POS]
    lea ecx, [eax + 1]
    cmp ecx, [rbx + RC_PAT_LEN]
    jae .grp_cap
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], '?'
    jne .grp_cap
    movzx ecx, byte [rdx + rax + 1]
    cmp cl, ':'
    je .grp_noncap
    cmp cl, '='
    je .grp_la_pos
    cmp cl, '!'
    je .grp_la_neg
    jmp .grp_cap
.grp_noncap:
    add dword [rbx + RC_POS], 2
    jmp .grp_body
.grp_la_pos:
    mov r13d, ROP_LA_POS
    jmp .grp_la_emit
.grp_la_neg:
    mov r13d, ROP_LA_NEG
.grp_la_emit:
    add dword [rbx + RC_POS], 2
    mov eax, r13d
    xor edx, edx
    xor ecx, ecx
    call re_emit                ; eax = la_pc
    test eax, eax
    js .done
    mov r12d, eax               ; la_pc
    mov r13d, [rbx + RC_INSN_CNT] ; sub_pc
    call re_parse_alt
    cmp dword [rbx + RC_ERR], 0
    jne .done
    ; Consume matching ')'
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .grp_la_m
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], ')'
    jne .grp_la_m
    inc dword [rbx + RC_POS]
.grp_la_m:
    mov al, ROP_MATCH
    xor edx, edx
    xor ecx, ecx
    call re_emit
    mov eax, [rbx + RC_INSN_CNT] ; next_pc
    mov [rbx + RC_INSNS + r12*8 + 2], r13w
    mov [rbx + RC_INSNS + r12*8 + 4], ax
    jmp .done
.grp_cap:
    mov eax, [rbx + RC_GRP_CNT]
    cmp eax, RE_MAX_GROUPS
    jae .grp_body
    mov r12d, eax
    inc dword [rbx + RC_GRP_CNT]
    mov al, ROP_SAVE
    mov edx, r12d
    shl edx, 1                  ; start slot = 2*g
    xor ecx, ecx
    call re_emit
.grp_body:
    call re_parse_alt
    cmp dword [rbx + RC_ERR], 0
    jne .done
    ; Consume matching ')'
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .grp_end_save
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], ')'
    jne .grp_end_save
    inc dword [rbx + RC_POS]
.grp_end_save:
    test r12d, r12d
    js .done
    mov al, ROP_SAVE
    mov edx, r12d
    shl edx, 1
    inc edx                     ; end slot = 2*g + 1
    xor ecx, ecx
    call re_emit
    jmp .done

.a_class:
    call re_alloc_class
    test eax, eax
    js .done
    mov r12d, eax               ; cls_idx
    shl eax, 5
    lea r13, [rbx + RC_CLASSES + rax] ; bitmap ptr
    xor r14d, r14d              ; negated = 0

    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .cls_err
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], '^'
    jne .cls_first
    mov r14d, 1
    inc dword [rbx + RC_POS]

.cls_first:
    ; Allow literal ']' as first char inside class
    mov r15d, 1                 ; is_first = 1
.cls_loop:
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .cls_err
    mov rdx, [rbx + RC_PAT]
    movzx ecx, byte [rdx + rax]
    test r15d, r15d
    jnz .cls_not_end
    cmp cl, ']'
    je .cls_close
.cls_not_end:
    xor r15d, r15d
    inc dword [rbx + RC_POS]

    ; Escape inside class?
    cmp cl, '\'
    jne .cls_chk_range
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .cls_err
    mov rdx, [rbx + RC_PAT]
    movzx ecx, byte [rdx + rax]
    inc dword [rbx + RC_POS]
    push rcx
    mov rdi, r13
    mov sil, cl
    call re_cls_add_shorthand
    pop rcx
    test eax, eax
    jnz .cls_loop
    mov al, cl
    call re_decode_esc_char
    movzx ecx, al

.cls_chk_range:
    ; Check if followed by '-' and non-']'
    mov eax, [rbx + RC_POS]
    lea r8d, [eax + 1]
    cmp r8d, [rbx + RC_PAT_LEN]
    jae .cls_single
    mov rdx, [rbx + RC_PAT]
    cmp byte [rdx + rax], '-'
    jne .cls_single
    cmp byte [rdx + rax + 1], ']'
    je .cls_single
    ; Range lo=cl .. hi
    inc dword [rbx + RC_POS]    ; skip '-'
    mov eax, [rbx + RC_POS]
    movzx r8d, byte [rdx + rax]
    inc dword [rbx + RC_POS]
    cmp r8b, '\'
    jne .cls_do_range
    mov eax, [rbx + RC_POS]
    cmp eax, [rbx + RC_PAT_LEN]
    jae .cls_err
    movzx eax, byte [rdx + rax]
    inc dword [rbx + RC_POS]
    call re_decode_esc_char
    movzx r8d, al
.cls_do_range:
    mov rdi, r13
    mov esi, ecx
    mov edx, r8d
    cmp esi, edx
    jbe .cdr_ok
    xchg esi, edx
.cdr_ok:
    call re_cls_set_range
    jmp .cls_loop

.cls_single:
    mov rdi, r13
    mov esi, ecx
    call re_cls_set_bit
    jmp .cls_loop

.cls_close:
    inc dword [rbx + RC_POS]    ; consume ']'
    ; Apply case-insensitive mirroring if REGEX_FLAG_I is set
    test dword [rbx + RC_FLAGS], REGEX_FLAG_I
    jz .cls_chk_neg
    mov ecx, 'A'
.ci_l:
    cmp ecx, 'Z'
    ja .cls_chk_neg
    ; Mirror uppercase (ecx) and lowercase (ecx+32) bits in bitmap
    push rcx
    mov edx, ecx
    shr edx, 3
    mov r8d, ecx
    and r8d, 7
    mov r9d, 1
    push rcx
    mov ecx, r8d
    shl r9d, cl
    pop rcx
    test [r13 + rdx], r9b
    setnz r10b
    lea eax, [ecx + 32]
    mov edx, eax
    shr edx, 3
    mov r8d, eax
    and r8d, 7
    mov r11d, 1
    push rcx
    mov ecx, r8d
    shl r11d, cl
    pop rcx
    test [r13 + rdx], r11b
    setnz r8b
    or r10b, r8b
    jz .ci_n
    ; Set both upper and lower
    mov edi, ecx
    shr edi, 3
    or [r13 + rdi], r9b
    or [r13 + rdx], r11b
.ci_n:
    pop rcx
    inc ecx
    jmp .ci_l

.cls_chk_neg:
    test r14d, r14d
    jz .cls_emit
    not qword [r13 + 0]
    not qword [r13 + 8]
    not qword [r13 + 16]
    not qword [r13 + 24]
.cls_emit:
    mov al, ROP_CLASS
    mov dx, r12w
    xor ecx, ecx
    call re_emit
    jmp .done

.cls_err:
    mov dword [rbx + RC_ERR], 1

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    ret

; ============================================================================
; Internal: re_compile(rbx=ctx, rdi=pat, esi=pat_len, edx=flags_mask) -> eax (1 ok, 0 err)
; ============================================================================
re_compile:
    mov [rbx + RC_PAT], rdi
    mov [rbx + RC_PAT_LEN], esi
    mov dword [rbx + RC_POS], 0
    mov [rbx + RC_FLAGS], edx
    mov dword [rbx + RC_ERR], 0
    mov dword [rbx + RC_INSN_CNT], 0
    mov dword [rbx + RC_CLS_CNT], 0
    mov dword [rbx + RC_GRP_CNT], 1

    ; Group 0 start
    mov al, ROP_SAVE
    xor edx, edx
    xor ecx, ecx
    call re_emit

    call re_parse_alt
    cmp dword [rbx + RC_ERR], 0
    jne .fail

    ; Group 0 end + MATCH
    mov al, ROP_SAVE
    mov dx, 1
    xor ecx, ecx
    call re_emit
    mov al, ROP_MATCH
    xor edx, edx
    xor ecx, ecx
    call re_emit

    cmp dword [rbx + RC_ERR], 0
    jne .fail
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

; ============================================================================
; Internal: re_exec_at(rbx=ctx, edi=start_sp) -> eax (1 match, 0 no match)
; Runs compiled NFA bytecode with explicit backtracking stack & step budget.
; ============================================================================
re_exec_at:
    push r12
    push r13
    push r14
    push r15

    ; Initialize captures to -1
    xor ecx, ecx
.init_c:
    cmp ecx, RE_CAP_SLOTS
    jae .start
    mov dword [rbx + RC_CAPS + rcx*4], -1
    inc ecx
    jmp .init_c

.start:
    xor esi, esi                ; start_pc = 0
    mov dword [rbx + RC_BT_SP], 0
    call re_exec_sub
    pop r15
    pop r14
    pop r13
    pop r12
    ret

; Internal: re_exec_sub(rbx=ctx, edi=start_sp, esi=start_pc) -> eax (1 matched, 0 no)
; Preserves outer backtrack stack entries via base_bt saved on stack!
re_exec_sub:
    push r12
    push r13
    push r14
    push r15
    push rbp
    mov eax, [rbx + RC_BT_SP]
    push rax                    ; [rsp] = base_bt
    mov r12d, esi               ; pc = start_pc
    mov r13d, edi               ; sp = start_sp
    mov r14, [rbx + RC_STR]     ; str_ptr
    mov r15d, [rbx + RC_STR_LEN] ; str_len
    mov ebp, RE_STEP_BUDGET

.step:
    dec ebp
    jz .no_match
    cmp r12d, [rbx + RC_INSN_CNT]
    jae .backtrack

    movzx eax, byte [rbx + RC_INSNS + r12*8 + 0]
    cmp al, ROP_CHAR
    je .op_char
    cmp al, ROP_ANY
    je .op_any
    cmp al, ROP_CLASS
    je .op_class
    cmp al, ROP_BOL
    je .op_bol
    cmp al, ROP_EOL
    je .op_eol
    cmp al, ROP_JMP
    je .op_jmp
    cmp al, ROP_SPLIT
    je .op_split
    cmp al, ROP_SAVE
    je .op_save
    cmp al, ROP_MATCH
    je .matched
    cmp al, ROP_LA_POS
    je .op_la_pos
    cmp al, ROP_LA_NEG
    je .op_la_neg
    cmp al, ROP_WB
    je .op_wb
    cmp al, ROP_NWB
    je .op_nwb
    jmp .backtrack

.op_wb:
    call .calc_wb
    test eax, eax
    jz .backtrack
    inc r12d
    jmp .step

.op_nwb:
    call .calc_wb
    test eax, eax
    jnz .backtrack
    inc r12d
    jmp .step

.calc_wb:
    xor ecx, ecx
    test r13d, r13d
    jz .cw_r
    movzx eax, byte [r14 + r13 - 1]
    call .is_wch
    mov ecx, eax
.cw_r:
    xor edx, edx
    cmp r13d, r15d
    jae .cw_xor
    movzx eax, byte [r14 + r13]
    call .is_wch
    mov edx, eax
.cw_xor:
    mov eax, ecx
    xor eax, edx
    ret

.is_wch:
    cmp al, '_'
    je .iw_y
    cmp al, '0'
    jb .iw_n
    cmp al, '9'
    jbe .iw_y
    cmp al, 'A'
    jb .iw_n
    cmp al, 'Z'
    jbe .iw_y
    cmp al, 'a'
    jb .iw_n
    cmp al, 'z'
    jbe .iw_y
.iw_n:
    xor eax, eax
    ret
.iw_y:
    mov eax, 1
    ret

.op_la_pos:
    mov edi, r13d
    movzx esi, word [rbx + RC_INSNS + r12*8 + 2]
    call re_exec_sub
    test eax, eax
    jz .backtrack
    movzx r12d, word [rbx + RC_INSNS + r12*8 + 4]
    jmp .step

.op_la_neg:
    mov edi, r13d
    movzx esi, word [rbx + RC_INSNS + r12*8 + 2]
    call re_exec_sub
    test eax, eax
    jnz .backtrack
    movzx r12d, word [rbx + RC_INSNS + r12*8 + 4]
    jmp .step

.op_char:
    cmp r13d, r15d
    jae .backtrack
    movzx ecx, byte [r14 + r13]
    movzx edx, word [rbx + RC_INSNS + r12*8 + 2]
    cmp cl, dl
    je .char_ok
    test dword [rbx + RC_FLAGS], REGEX_FLAG_I
    jz .backtrack
    ; Case-insensitive ASCII compare
    mov eax, ecx
    cmp al, 'A'
    jb .ci_c2
    cmp al, 'Z'
    ja .ci_c2
    add al, 32
.ci_c2:
    mov r8d, edx
    cmp r8b, 'A'
    jb .ci_cmp
    cmp r8b, 'Z'
    ja .ci_cmp
    add r8b, 32
.ci_cmp:
    cmp al, r8b
    jne .backtrack
.char_ok:
    inc r13d
    inc r12d
    jmp .step

.op_any:
    cmp r13d, r15d
    jae .backtrack
    movzx ecx, byte [r14 + r13]
    cmp cl, 10
    je .backtrack
    cmp cl, 13
    je .backtrack
    inc r13d
    inc r12d
    jmp .step

.op_class:
    cmp r13d, r15d
    jae .backtrack
    movzx ecx, byte [r14 + r13]
    movzx edx, word [rbx + RC_INSNS + r12*8 + 2]
    shl edx, 5
    lea r8, [rbx + RC_CLASSES + rdx]
    mov eax, ecx
    shr eax, 3
    and ecx, 7
    mov r9d, 1
    shl r9d, cl
    test [r8 + rax], r9b
    jz .backtrack
    inc r13d
    inc r12d
    jmp .step

.op_bol:
    test r13d, r13d
    jnz .backtrack
    inc r12d
    jmp .step

.op_eol:
    cmp r13d, r15d
    jne .backtrack
    inc r12d
    jmp .step

.op_jmp:
    movzx r12d, word [rbx + RC_INSNS + r12*8 + 2]
    jmp .step

.op_save:
    movzx eax, word [rbx + RC_INSNS + r12*8 + 2]
    cmp eax, RE_CAP_SLOTS
    jae .save_skip
    mov [rbx + RC_CAPS + rax*4], r13d
.save_skip:
    inc r12d
    jmp .step

.op_split:
    movzx eax, word [rbx + RC_INSNS + r12*8 + 2] ; primary pc
    movzx edx, word [rbx + RC_INSNS + r12*8 + 4] ; fallback pc

    ; Zero-width backward loop guard: if jumping backwards and top BT entry already
    ; has (fallback pc == edx && sp == r13d), avoid infinite 0-width repetition.
    cmp eax, r12d
    jae .push_bt
    mov ecx, [rbx + RC_BT_SP]
    test ecx, ecx
    jz .push_bt
    dec ecx
    imul r8, rcx, BT_SIZE
    lea r9, [rel g_regex_bt]
    cmp [r9 + r8 + BT_PC], edx
    jne .push_bt
    cmp [r9 + r8 + BT_SP], r13d
    jne .push_bt
    ; Zero-width cycle detected -> take exit branch directly
    mov r12d, edx
    jmp .step

.push_bt:
    mov ecx, [rbx + RC_BT_SP]
    cmp ecx, RE_BT_MAX
    jae .take_primary
    inc dword [rbx + RC_BT_SP]
    imul r8, rcx, BT_SIZE
    lea r9, [rel g_regex_bt]
    add r9, r8
    mov [r9 + BT_PC], edx
    mov [r9 + BT_SP], r13d
    ; Snapshot 64 bytes of capture slots
    xor r10d, r10d
.snap_c:
    cmp r10d, 8
    jae .take_primary
    mov r11, [rbx + RC_CAPS + r10*8]
    mov [r9 + BT_CAPS + r10*8], r11
    inc r10d
    jmp .snap_c
.take_primary:
    mov r12d, eax
    jmp .step

.backtrack:
    mov ecx, [rbx + RC_BT_SP]
    cmp ecx, [rsp]
    jbe .no_match
    dec ecx
    mov [rbx + RC_BT_SP], ecx
    imul r8, rcx, BT_SIZE
    lea r9, [rel g_regex_bt]
    add r9, r8
    mov r12d, [r9 + BT_PC]
    mov r13d, [r9 + BT_SP]
    xor r10d, r10d
.rest_c:
    cmp r10d, 8
    jae .step
    mov r11, [r9 + BT_CAPS + r10*8]
    mov [rbx + RC_CAPS + r10*8], r11
    inc r10d
    jmp .rest_c

.matched:
    mov eax, 1
    jmp .ret
.no_match:
    xor eax, eax
.ret:
    pop rcx                     ; restore base_bt
    mov [rbx + RC_BT_SP], ecx
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    ret

; ============================================================================
; Internal: re_search_from(rbx=ctx, edi=from_pos) -> eax (1 found, 0 not found)
; Scans start positions from_pos .. str_len.
; ============================================================================
re_search_from:
    push r12
    mov r12d, edi
.loop:
    cmp r12d, [rbx + RC_STR_LEN]
    ja .miss
    mov edi, r12d
    call re_exec_at
    test eax, eax
    jnz .hit
    inc r12d
    jmp .loop
.hit:
    mov eax, 1
    pop r12
    ret
.miss:
    xor eax, eax
    pop r12
    ret

; ============================================================================
; Internal: re_save_last_captures(rbx=ctx)
; ============================================================================
re_save_last_captures:
    mov eax, [rbx + RC_GRP_CNT]
    mov [rel g_regex_last_grp_cnt], eax
    lea rdx, [rel g_regex_last_caps]
    xor ecx, ecx
.loop:
    cmp ecx, 8
    jae .done
    mov rax, [rbx + RC_CAPS + rcx*8]
    mov [rdx + rcx*8], rax
    inc ecx
    jmp .loop
.done:
    ret

; ============================================================================
; regex_get_captures(rdi=starts_8d, rsi=ends_8d) -> eax (group_count)
; ============================================================================
regex_get_captures:
    mov eax, [rel g_regex_last_grp_cnt]
    lea rdx, [rel g_regex_last_caps]
    xor ecx, ecx
.loop:
    cmp ecx, RE_MAX_GROUPS
    jae .done
    mov r8d, [rdx + rcx*8 + 0]
    mov r9d, [rdx + rcx*8 + 4]
    test rdi, rdi
    jz .no_s
    mov [rdi + rcx*4], r8d
.no_s:
    test rsi, rsi
    jz .no_e
    mov [rsi + rcx*4], r9d
.no_e:
    inc ecx
    jmp .loop
.done:
    ret

; ============================================================================
; regex_test(rdi=pat, esi=pat_len, rdx=flags, rcx=str, r8d=str_len) -> eax (1/0)
; ============================================================================
regex_test:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, RC_SIZE + 8
    mov rbx, rsp

    mov r12, rdi                ; pat
    mov r13d, esi               ; pat_len
    mov r14, rcx                ; str
    mov r15d, r8d               ; str_len

    test r12, r12
    jz .ret0
    test r14, r14
    jz .ret0

    mov rdi, rdx
    call re_parse_flags
    mov edx, eax

    mov rdi, r12
    mov esi, r13d
    call re_compile
    test eax, eax
    jz .ret0

    mov [rbx + RC_STR], r14
    mov [rbx + RC_STR_LEN], r15d
    xor edi, edi
    call re_search_from
    test eax, eax
    jz .ret0
    call re_save_last_captures
    mov eax, 1
    jmp .done
.ret0:
    xor eax, eax
.done:
    add rsp, RC_SIZE + 8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; regex_find(rdi=pat, esi=pat_len, rdx=flags, rcx=str, r8d=str_len,
;            r9=match_start_out, [rsp+8]=match_end_out) -> eax (1 if found)
; ============================================================================
regex_find:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, RC_SIZE + 24
    mov rbx, rsp
    mov [rbx + RC_SIZE + 0], r9       ; match_start_out
    mov rax, [rbp + 16]               ; caller [rsp+8] = match_end_out
    mov [rbx + RC_SIZE + 8], rax

    mov r12, rdi
    mov r13d, esi
    mov r14, rcx
    mov r15d, r8d

    test r12, r12
    jz .ret0
    test r14, r14
    jz .ret0

    mov rdi, rdx
    call re_parse_flags
    mov edx, eax

    mov rdi, r12
    mov esi, r13d
    call re_compile
    test eax, eax
    jz .ret0

    mov [rbx + RC_STR], r14
    mov [rbx + RC_STR_LEN], r15d
    xor edi, edi
    call re_search_from
    test eax, eax
    jz .ret0

    call re_save_last_captures
    mov r8, [rbx + RC_SIZE + 0]
    test r8, r8
    jz .no_st
    mov eax, [rbx + RC_CAPS + 0]
    mov [r8], eax
.no_st:
    mov r8, [rbx + RC_SIZE + 8]
    test r8, r8
    jz .ret1
    mov eax, [rbx + RC_CAPS + 4]
    mov [r8], eax
.ret1:
    mov eax, 1
    jmp .done
.ret0:
    xor eax, eax
.done:
    add rsp, RC_SIZE + 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; regex_replace(rdi=pat, esi=pat_len, rdx=flags, rcx=str, r8d=str_len,
;               r9=repl_ptr, [rsp+8]=repl_len, [rsp+16]=out_buf, [rsp+24]=out_cap) -> rax=out_len
; Supports $& (full match), $1..$7 (capture groups), $$ (literal '$'), and 'g' flag.
; ============================================================================
regex_replace:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Locals above RC_SIZE:
    ;   +0: repl_ptr, +8: repl_len, +16: out_buf, +24: out_cap, +32: out_pos
    ;   +40: copy_pos (dword), +44: search_pos (dword)
    sub rsp, RC_SIZE + 56
    mov rbx, rsp

    mov [rbx + RC_SIZE + 0], r9       ; repl_ptr
    mov rax, [rbp + 16]               ; repl_len
    mov [rbx + RC_SIZE + 8], rax
    mov rax, [rbp + 24]               ; out_buf
    mov [rbx + RC_SIZE + 16], rax
    mov rax, [rbp + 32]               ; out_cap
    mov [rbx + RC_SIZE + 24], rax
    mov qword [rbx + RC_SIZE + 32], 0 ; out_pos = 0
    mov dword [rbx + RC_SIZE + 40], 0 ; copy_pos = 0
    mov dword [rbx + RC_SIZE + 44], 0 ; search_pos = 0

    mov r12, rdi                      ; pat
    mov r13d, esi                     ; pat_len
    mov r14, rcx                      ; str
    mov r15d, r8d                     ; str_len

    test r14, r14
    jz .ret_zero
    cmp qword [rbx + RC_SIZE + 16], 0
    je .ret_zero
    cmp qword [rbx + RC_SIZE + 24], 0
    je .ret_zero

    test r12, r12
    jz .copy_tail

    mov rdi, rdx
    call re_parse_flags
    mov edx, eax

    mov rdi, r12
    mov esi, r13d
    call re_compile
    test eax, eax
    jz .copy_tail

    mov [rbx + RC_STR], r14
    mov [rbx + RC_STR_LEN], r15d

.rep_loop:
    mov edi, [rbx + RC_SIZE + 44]     ; search_pos
    call re_search_from
    test eax, eax
    jz .copy_tail

    mov r12d, [rbx + RC_CAPS + 0]     ; match_start
    mov r13d, [rbx + RC_CAPS + 4]     ; match_end

    ; Copy unmatched prefix str[copy_pos .. match_start]
    mov eax, [rbx + RC_SIZE + 40]
    cmp r12d, eax
    jbe .emit_repl
    mov ecx, r12d
    sub ecx, eax
    lea rsi, [r14 + rax]
    call .append_slice

.emit_repl:
    ; Copy replacement string, expanding $&, $1..$7, $$
    mov rsi, [rbx + RC_SIZE + 0]
    mov rcx, [rbx + RC_SIZE + 8]
    test rsi, rsi
    jz .after_repl
    xor r8, r8
.rl_loop:
    cmp r8, rcx
    jae .after_repl
    movzx eax, byte [rsi + r8]
    cmp al, '$'
    jne .rl_lit
    lea r9, [r8 + 1]
    cmp r9, rcx
    jae .rl_lit
    movzx edx, byte [rsi + r9]
    cmp dl, '$'
    je .rl_dollar
    cmp dl, '&'
    je .rl_grp0
    cmp dl, '1'
    jb .rl_lit
    cmp dl, '7'
    ja .rl_lit
    sub edx, '0'
    jmp .rl_grp
.rl_grp0:
    xor edx, edx
.rl_grp:
    cmp edx, [rbx + RC_GRP_CNT]
    jae .rl_skip2
    mov r10d, [rbx + RC_CAPS + rdx*8 + 0]
    mov r11d, [rbx + RC_CAPS + rdx*8 + 4]
    test r10d, r10d
    js .rl_skip2
    cmp r11d, r10d
    jbe .rl_skip2
    push rsi
    push rcx
    push r8
    lea rsi, [r14 + r10]
    mov ecx, r11d
    sub ecx, r10d
    call .append_slice
    pop r8
    pop rcx
    pop rsi
.rl_skip2:
    add r8, 2
    jmp .rl_loop
.rl_dollar:
    mov al, '$'
    call .append_byte
    add r8, 2
    jmp .rl_loop
.rl_lit:
    call .append_byte
    inc r8
    jmp .rl_loop

.after_repl:
    mov [rbx + RC_SIZE + 40], r13d    ; copy_pos = match_end

    ; If not global ('g'), stop after first replacement
    test dword [rbx + RC_FLAGS], REGEX_FLAG_G
    jz .copy_tail

    ; Advance search_pos (handle empty match without infinite loop)
    cmp r13d, r12d
    ja .adv_normal
    cmp r13d, r15d
    jae .copy_tail
    movzx eax, byte [r14 + r13]
    call .append_byte
    inc r13d
    mov [rbx + RC_SIZE + 40], r13d
.adv_normal:
    mov [rbx + RC_SIZE + 44], r13d
    jmp .rep_loop

.copy_tail:
    mov eax, [rbx + RC_SIZE + 40]
    cmp eax, r15d
    jae .finish
    mov ecx, r15d
    sub ecx, eax
    lea rsi, [r14 + rax]
    call .append_slice

.finish:
    mov rax, [rbx + RC_SIZE + 32]     ; out_pos
    mov rdi, [rbx + RC_SIZE + 16]
    mov rcx, [rbx + RC_SIZE + 24]
    cmp rax, rcx
    jae .done
    mov byte [rdi + rax], 0
    jmp .done

.ret_zero:
    xor eax, eax
.done:
    add rsp, RC_SIZE + 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; Local helper: .append_byte(al=byte, rbx=ctx)
.append_byte:
    mov rdx, [rbx + RC_SIZE + 32]
    mov r9, [rbx + RC_SIZE + 24]
    dec r9                            ; reserve 1 byte for NUL terminator if cap > 0
    cmp rdx, r9
    jae .ab_done
    mov rdi, [rbx + RC_SIZE + 16]
    mov [rdi + rdx], al
    inc rdx
    mov [rbx + RC_SIZE + 32], rdx
.ab_done:
    ret

; Local helper: .append_slice(rsi=src, ecx=len, rbx=ctx)
.append_slice:
    mov rdx, [rbx + RC_SIZE + 32]
    mov r9, [rbx + RC_SIZE + 24]
    test r9, r9
    jz .as_done
    dec r9                            ; leave space for NUL
    mov rdi, [rbx + RC_SIZE + 16]
.as_l:
    test ecx, ecx
    jz .as_st
    cmp rdx, r9
    jae .as_st
    mov al, [rsi]
    mov [rdi + rdx], al
    inc rsi
    inc rdx
    dec ecx
    jmp .as_l
.as_st:
    mov [rbx + RC_SIZE + 32], rdx
.as_done:
    ret
