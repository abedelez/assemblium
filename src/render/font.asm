; src/render/font.asm - Dual Font Engine:
;   1. 8x16 1-bit monospace bitmap font (for <pre>, <code>, DevTools via LFLAG_MONO)
;   2. 12x16 4-bit anti-aliased proportional sans-serif atlas (95 glyphs x 96 bytes)
; Baseline at row 12, caps rows 2..12, descenders rows 13..15.
; Pure x86-64 NASM Assembly - zero C, zero libc.

%include "abi.inc"

extern inflate_raw

section .text

global font_get_glyph
global font_prop_advance, font_prop_glyph, font_measure_text

; ----------------------------------------------------------------------------
; Internal: _font_ensure_init()
; Lazily inflates compressed font tables into .bss once on first font call.
; Preserves all argument & scratch registers (rdi..r11) and callee-saved regs.
; ----------------------------------------------------------------------------
_font_ensure_init:
    cmp byte [rel font_inflated], 0
    jne .ok
    push rdi
    push rsi
    push rdx
    push rcx
    push r8
    push r9
    push r10
    push r11
    lea rdi, [rel font_tables_z]
    mov esi, font_tables_z_len
    lea rdx, [rel font_tables_bss]
    mov ecx, FONT_TABLES_RAW_LEN
    xor r8d, r8d
    call inflate_raw
    mov byte [rel font_inflated], 1
    pop r11
    pop r10
    pop r9
    pop r8
    pop rcx
    pop rdx
    pop rsi
    pop rdi
.ok:
    ret

; ----------------------------------------------------------------------------
; Internal: _font_resolve_ext(edi=byte) -> eax=base_ascii_or_0, edx=diac_or_sym
; Preserves: rsi, rbx, r8..r15, rbp. Clobbers: rax, rcx, rdx, rdi.
; ----------------------------------------------------------------------------
_font_resolve_ext:
    cmp edi, 0x97
    je .em_dash
    cmp edi, 0x96
    je .en_dash
    cmp edi, 0x95
    je .bullet
    cmp edi, 0x80
    je .euro
    cmp edi, 0xA0
    jb .fallback
    sub edi, 0xA0
    lea rcx, [rel font_latin1_desc]
    movzx eax, byte [rcx + rdi * 2]
    movzx edx, byte [rcx + rdi * 2 + 1]
    ret
.em_dash:
    xor eax, eax
    xor edx, edx
    ret
.en_dash:
    xor eax, eax
    mov edx, 1
    ret
.bullet:
    xor eax, eax
    mov edx, 2
    ret
.euro:
    xor eax, eax
    mov edx, 3
    ret
.fallback:
    mov eax, 0x20
    xor edx, edx
    ret

; ----------------------------------------------------------------------------
; Internal: _font_prop_adv_raw(edi=byte) -> eax=natural advance px
; Preserves: rsi, rbx, r8..r15, rbp. Clobbers: rax, rcx, rdx, rdi.
; ----------------------------------------------------------------------------
_font_prop_adv_raw:
    and edi, 0xFF
    lea eax, [edi - 0x20]
    cmp eax, 94
    ja .ext
    lea rcx, [rel font_prop_advances]
    movzx eax, byte [rcx + rax]
    ret
.ext:
    call _font_resolve_ext
    test eax, eax
    jz .sym
    sub eax, 0x20
    cmp eax, 94
    ja .sp
    lea rcx, [rel font_prop_advances]
    movzx eax, byte [rcx + rax]
    ret
.sym:
    cmp edx, 24
    jae .sp
    lea rcx, [rel font_sym_meta]
    lea edx, [edx + edx * 2]
    movzx eax, byte [rcx + rdx * 2]
    ret
.sp:
    mov eax, 4
    ret

; ----------------------------------------------------------------------------
; font_get_glyph(rdi=ascii_byte) -> rax = pointer to 16-byte 8x16 glyph bitmap
; Maps ASCII 0x20..0x7E directly and Latin-1/CP1252 extended bytes to readable base.
; ----------------------------------------------------------------------------
font_get_glyph:
    call _font_ensure_init
    and edi, 0xFF
    cmp edi, 0x20
    jb .space
    cmp edi, 0x7E
    jbe .ascii
    cmp edi, 0x96
    je .dash
    cmp edi, 0x97
    je .dash
    cmp edi, 0x95
    je .star
    cmp edi, 0xA0
    jb .space
    sub edi, 0xA0
    lea rax, [rel font_latin1_desc]
    movzx edi, byte [rax + rdi * 2]
    cmp edi, 0x20
    jb .space
    cmp edi, 0x7E
    ja .space
.ascii:
    sub edi, 0x20
    shl rdi, 4
    lea rax, [rel font_8x16_data]
    add rax, rdi
    ret
.dash:
    mov edi, '-'
    jmp .ascii
.star:
    mov edi, '*'
    jmp .ascii
.space:
    lea rax, [rel font_8x16_data]
    ret

; ----------------------------------------------------------------------------
; font_prop_advance(rdi=byte, rsi=flags) -> rax = advance in pixels
; If flags & LFLAG_MONO: returns 16 (LFLAG_SCALE2) or 8.
; Otherwise: returns proportional advance (+1 if LFLAG_BOLD), *2 if LFLAG_SCALE2.
; ----------------------------------------------------------------------------
font_prop_advance:
    call _font_ensure_init
    test esi, LFLAG_MONO
    jz .prop
    mov eax, 8
    test esi, LFLAG_SCALE2
    jz .done
    mov eax, 16
    ret
.prop:
    call _font_prop_adv_raw
    test esi, LFLAG_BOLD
    jz .no_bold
    inc eax
.no_bold:
    test esi, LFLAG_SCALE2
    jz .done
    shl eax, 1
.done:
    ret

; ----------------------------------------------------------------------------
; font_prop_glyph(rdi=byte, rsi=out_w_ptr) -> rax = ptr to 96-byte 4-bit AA glyph
; Supports ASCII 0x20..0x7E directly and composes Latin-1 (0xA0..0xFF) + CP1252
; punctuation (0x80, 0x95..0x97) on the fly into font_compose_buf.
; ----------------------------------------------------------------------------
font_prop_glyph:
    call _font_ensure_init
    and edi, 0xFF
    lea eax, [edi - 0x20]
    cmp eax, 94
    ja .ext
    test rsi, rsi
    jz .no_w
    lea rcx, [rel font_prop_advances]
    movzx edx, byte [rcx + rax]
    mov [rsi], edx
.no_w:
    ; offset = idx * 96 = (idx * 3) << 5
    lea rax, [rax + rax * 2]
    shl rax, 5
    lea rcx, [rel font_prop_atlas]
    add rax, rcx
    ret

.ext:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rsi                ; out_w_ptr

    call _font_resolve_ext      ; eax = base_or_0, edx = diac_or_sym
    test eax, eax
    jz .do_sym

    ; Composed base ASCII + optional diacritic
    mov r12d, eax               ; base ASCII char
    mov r13d, edx               ; diacritic id (0..9)
    sub eax, 0x20
    cmp eax, 94
    ja .ext_space

    lea rcx, [rel font_prop_advances]
    movzx r14d, byte [rcx + rax] ; base_adv
    test rbx, rbx
    jz .cmp_no_w
    mov [rbx], r14d
.cmp_no_w:
    ; Base glyph ptr = font_prop_atlas + (base - 0x20) * 96
    lea r8, [rax + rax * 2]
    shl r8, 5
    lea rcx, [rel font_prop_atlas]
    add r8, rcx                 ; r8 = base glyph ptr

    ; If diacritic == 0, return base glyph pointer directly
    test r13d, r13d
    jz .ret_base
    cmp r13d, 9
    ja .ret_base

    ; Copy 96 bytes (12 qwords) from r8 into font_compose_buf
    lea r9, [rel font_compose_buf]
    mov ecx, 12
.copy_base:
    mov rax, [r8 + rcx * 8 - 8]
    mov [r9 + rcx * 8 - 8], rax
    dec ecx
    jnz .copy_base

    ; For accented lowercase 'i', clear dot in rows 0..4 (30 bytes)
    cmp r12d, 'i'
    jne .diac_setup
    xor eax, eax
    mov [r9], rax
    mov [r9 + 8], rax
    mov [r9 + 16], rax
    mov [r9 + 24], eax
    mov [r9 + 28], ax

.diac_setup:
    ; Load diacritic metadata: font_diac_meta[(diac_id - 1) * 6]
    lea eax, [r13d - 1]
    lea eax, [eax + eax * 2]    ; * 3
    lea r10, [rel font_diac_meta]
    lea r10, [r10 + rax * 2]    ; * 6
    movzx ecx, byte [r10]       ; diac_w
    movzx edx, byte [r10 + 1]   ; diac_h
    movzx eax, byte [r10 + 3]   ; lo_y
    cmp r12d, 'Z'
    ja .y0_ok
    movzx eax, byte [r10 + 2]   ; up_y
.y0_ok:
    mov r11d, eax               ; y0
    movzx eax, word [r10 + 4]   ; data_off
    lea r10, [rel font_diac_data]
    add r10, rax                ; r10 = src_row ptr

    ; dx = (diac_id == 9) ? 0 : max(0, (base_adv - diac_w) >> 1)
    xor r15d, r15d
    cmp r13d, 9
    je .dx_ok
    mov eax, r14d
    sub eax, ecx
    sar eax, 1
    test eax, eax
    js .dx_ok
    mov r15d, eax               ; dx
.dx_ok:
    ; Overlay diac_h rows x diac_w pixels onto font_compose_buf using max()
    ; r9=compose_buf, r10=src_row, r11d=yy, ecx=diac_w, edx=rows_left, r15d=dx
.d_row:
    test edx, edx
    jz .ret_buf
    cmp r11d, 16
    jae .d_next_row

    ; dst_row = r9 + yy * 6
    lea r8d, [r11d + r11d * 2]
    lea r8, [r9 + r8 * 2]

    xor ebx, ebx                ; x = 0..diac_w-1
.d_col:
    cmp ebx, ecx
    jae .d_next_row
    ; Extract 4-bit src nibble at pixel ebx in r10
    mov eax, ebx
    shr eax, 1
    movzx eax, byte [r10 + rax]
    test ebx, 1
    jnz .d_slo
    shr eax, 4
    jmp .d_sgot
.d_slo:
    and eax, 0x0F
.d_sgot:
    test eax, eax
    jz .d_next_col

    ; Destination pixel xx = dx + x
    lea r12d, [r15d + ebx]
    cmp r12d, 12
    jae .d_next_col
    mov r13d, r12d
    shr r13d, 1                 ; dst byte offset
    movzx r14d, byte [r8 + r13]
    test r12d, 1
    jnz .d_dlo
    ; High nibble
    mov r12d, r14d
    shr r12d, 4
    cmp eax, r12d
    jbe .d_next_col
    and r14d, 0x0F
    shl eax, 4
    or eax, r14d
    mov [r8 + r13], al
    jmp .d_next_col
.d_dlo:
    ; Low nibble
    mov r12d, r14d
    and r12d, 0x0F
    cmp eax, r12d
    jbe .d_next_col
    and r14d, 0xF0
    or eax, r14d
    mov [r8 + r13], al
.d_next_col:
    inc ebx
    jmp .d_col

.d_next_row:
    add r10, 3
    inc r11d
    dec edx
    jmp .d_row

.do_sym:
    cmp edx, 24
    jae .ext_space
    lea r9, [rel font_compose_buf]
    ; Zero 96 bytes (12 qwords)
    xor eax, eax
    mov ecx, 12
.z_sym:
    mov [r9 + rcx * 8 - 8], rax
    dec ecx
    jnz .z_sym

    ; Load sym_meta[sym_id * 6]: adv, y_start, num_rows, pad, data_off(word)
    lea eax, [edx + edx * 2]
    lea r10, [rel font_sym_meta]
    lea r10, [r10 + rax * 2]
    movzx eax, byte [r10]       ; adv
    test rbx, rbx
    jz .sym_no_w
    mov [rbx], eax
.sym_no_w:
    movzx r11d, byte [r10 + 1]  ; y_start
    movzx ecx, byte [r10 + 2]   ; num_rows
    movzx eax, word [r10 + 4]   ; data_off
    lea r8, [rel font_sym_data]
    add r8, rax                 ; src
    lea r11d, [r11d + r11d * 2]
    lea r12, [r9 + r11 * 2]     ; dst = compose_buf + y_start * 6
    lea ecx, [ecx + ecx * 2]
    shl ecx, 1                  ; byte_count = num_rows * 6
.sym_copy:
    test ecx, ecx
    jz .ret_buf
    mov al, [r8]
    mov [r12], al
    inc r8
    inc r12
    dec ecx
    jmp .sym_copy

.ext_space:
    test rbx, rbx
    jz .es_ret
    mov dword [rbx], 4
.es_ret:
    lea rax, [rel font_prop_atlas]
    jmp .ext_pop

.ret_base:
    mov rax, r8
    jmp .ext_pop

.ret_buf:
    lea rax, [rel font_compose_buf]
.ext_pop:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; font_measure_text(rdi=str_ptr, rsi=str_len, rdx=flags) -> rax = total width px
; ----------------------------------------------------------------------------
font_measure_text:
    call _font_ensure_init
    xor eax, eax
    test rdi, rdi
    jz .done
    test rsi, rsi
    jle .done

    test edx, LFLAG_MONO
    jz .prop_measure
    mov rax, rsi
    shl rax, 3                  ; * 8
    test edx, LFLAG_SCALE2
    jz .done
    shl rax, 1                  ; * 16
    ret

.prop_measure:
    mov r10, rdi                ; str_ptr
    mov r11d, edx               ; flags
    xor r8, r8                  ; total = 0
    xor r9d, r9d                ; bold_add = (flags & LFLAG_BOLD) ? 1 : 0
    test r11d, LFLAG_BOLD
    jz .loop
    mov r9d, 1
.loop:
    movzx edi, byte [r10]
    lea eax, [edi - 0x20]
    cmp eax, 94
    ja .ext_ch
    lea rcx, [rel font_prop_advances]
    movzx eax, byte [rcx + rax]
    jmp .add_w
.ext_ch:
    call _font_prop_adv_raw
.add_w:
    add eax, r9d
    add r8, rax
    inc r10
    dec rsi
    jnz .loop

    mov rax, r8
    test r11d, LFLAG_SCALE2
    jz .done
    shl rax, 1
.done:
    ret

section .rodata
%include "src/render/font_data.inc"

section .bss
align 16
font_tables_bss:
font_8x16_data:     resb 1520
font_prop_advances: resb 96         ; 95 bytes + 1 padding byte (align 16 for atlas)
font_prop_atlas:    resb 9120
font_latin1_desc:   resb 192
font_diac_meta:     resb 54
font_diac_data:     resb 72
font_sym_meta:      resb 144
font_sym_data:      resb 1062
FONT_TABLES_RAW_LEN equ $ - font_tables_bss  ; 12260 bytes
alignb 16
font_compose_buf:   resb 96
font_inflated:      resb 1
