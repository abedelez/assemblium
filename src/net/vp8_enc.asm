; src/net/vp8_enc.asm - Pure x86-64 NASM RFC 6386 VP8 Keyframe Encoder
; Implements:
;   - BT.601 studio-swing BGRA -> YUV420 converter with edge padding
;   - RFC 6386 Section 7.2 Boolean Arithmetic Range Encoder with carry propagation
;   - Closed-loop 16x16 Y & 8x8 UV Intra Prediction (DC, V, H, TM) with SAD selection
;   - Exact RFC 6386 Forward/Inverse 4x4 DCT & 4x4 Walsh-Hadamard Transform (Y2)
;   - Quantization, Zigzag Scan, RFC 6386 Section 13.2 Token Encoding (default probs)
;   - Animated Virtual Camera Test Pattern Generator (vp8_enc_test_pattern)
; Zero C, zero libc, zero libvpx, zero external libraries. System V AMD64 ABI.

%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero, mem_set
extern vp8_ensure_tables

; ============================================================================
; Constants & Struct Layouts
; ============================================================================
%define VP8E_MAX_DIM            4096

; Default quantizer index = 10 (y1_dc=13, y1_ac=14, y2_dc=26, y2_ac=21, uv_dc=13, uv_ac=14)
%define VP8E_Q_IDX              10
%define VP8E_Q_Y1_DC            13
%define VP8E_Q_Y1_AC            14
%define VP8E_Q_Y2_DC            26
%define VP8E_Q_Y2_AC            21
%define VP8E_Q_UV_DC            13
%define VP8E_Q_UV_AC            14

; Intra prediction modes (RFC 6386 Section 11)
%define DC_PRED                 0
%define V_PRED                  1
%define H_PRED                  2
%define TM_PRED                 3

; BoolEnc struct (48 bytes)
%define BE_BUF                  0       ; qword
%define BE_POS                  8       ; qword
%define BE_CAP                  16      ; qword
%define BE_LOW                  24      ; dword
%define BE_RANGE                28      ; dword
%define BE_COUNT                32      ; dword (signed, starts at -24)
%define BE_ERR                  36      ; dword
%define BE_SIZE                 48

; Vp8EncCtx struct (2048 bytes at base of single mmap slab)
%define VE_WIDTH                0       ; dword
%define VE_HEIGHT               4       ; dword
%define VE_MB_COLS              8       ; dword
%define VE_MB_ROWS              12      ; dword
%define VE_Y_STRIDE             16      ; dword
%define VE_UV_STRIDE            20      ; dword
%define VE_SLAB_SIZE            24      ; qword
%define VE_SRC_Y_PIX            32      ; qword
%define VE_SRC_U_PIX            40      ; qword
%define VE_SRC_V_PIX            48      ; qword
%define VE_REC_Y_PIX            56      ; qword
%define VE_REC_U_PIX            64      ; qword
%define VE_REC_V_PIX            72      ; qword
%define VE_ABOVE_NZY            80      ; qword
%define VE_ABOVE_NZY2           88      ; qword
%define VE_ABOVE_NZU            96      ; qword
%define VE_ABOVE_NZV            104     ; qword
%define VE_LEFT_NZY             112     ; 4 bytes
%define VE_LEFT_NZY2            116     ; 4 bytes
%define VE_LEFT_NZU             120     ; 4 bytes
%define VE_LEFT_NZV             124     ; 4 bytes
%define VE_PART0                128     ; BoolEnc (48B: 128..175)
%define VE_PART1                176     ; BoolEnc (48B: 176..223)
%define VE_Y2_DC_IN             256     ; 16 dwords (64B)
%define VE_Y2_WHT               320     ; 16 dwords (64B)
%define VE_Y2_RECON             384     ; 16 dwords (64B)
%define VE_Y1_COEFFS            448     ; 16*16 dwords (1024B: 448..1471)
%define VE_TMP_BLK              1472    ; 16 dwords (64B: 1472..1535)
%define VE_PRED_CAND            1536    ; 256B (16x16 or 8x8 candidate)
%define VE_PRED_CAND2           1792    ; 64B (8x8 V candidate)
%define VE_CTX_SIZE             2048

; ============================================================================
; Read-only RFC 6386 Probability & Scan Tables
; ============================================================================
section .rodata
align 16

vp8e_zigzag:
    db 0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15

vp8e_coeff_bands:
    db 0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7

; Extra-bit probability tables for token categories 1..6 (0-terminated)
vp8e_pcat1: db 159, 0
vp8e_pcat2: db 165, 145, 0
vp8e_pcat3: db 173, 148, 140, 0
vp8e_pcat4: db 176, 155, 140, 135, 0
vp8e_pcat5: db 180, 157, 141, 134, 130, 0
vp8e_pcat6: db 254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129, 0

; Coefficient probability tables (vp8_default_coeff_probs + vp8_coeff_update_probs,
; 2112 B) are shared with src/render/vp8.asm via vp8_ensure_tables.

; Color bar palette (BGRA) for virtual camera test pattern
vp8e_bars_bgra:
    dd 0xFFE8E8E8, 0xFFE8D820, 0xFF20D8D8, 0xFF28D040
    dd 0xFFD830D8, 0xFFE03030, 0xFF3050E8, 0xFF182030

section .bss
align 8
vp8e_probs_ptr: resq 1

section .text

global vp8_encode_keyframe
global vp8_enc_test_pattern

; ============================================================================
; SECTION 1: Boolean Arithmetic Range Encoder (RFC 6386 Section 7.2)
; ============================================================================

; vp8e_bool_init(rdi=be, rsi=buf, rdx=cap)
vp8e_bool_init:
    mov [rdi + BE_BUF], rsi
    mov qword [rdi + BE_POS], 0
    mov [rdi + BE_CAP], rdx
    mov dword [rdi + BE_LOW], 0
    mov dword [rdi + BE_RANGE], 255
    mov dword [rdi + BE_COUNT], -24
    mov dword [rdi + BE_ERR], 0
    ret

; vp8e_write_bool(rdi=be, esi=bit(0|1), edx=prob(1..255))
vp8e_write_bool:
    mov r8d, [rdi + BE_RANGE]
    mov r9d, [rdi + BE_LOW]
    mov r10d, [rdi + BE_COUNT]

    lea eax, [r8d - 1]
    imul eax, edx
    shr eax, 8
    inc eax                     ; split = 1 + (((range - 1) * prob) >> 8)

    test esi, esi
    jz .bit_zero
    add r9d, eax                ; low += split
    sub r8d, eax                ; range -= split
    jmp .renorm
.bit_zero:
    mov r8d, eax                ; range = split

.renorm:
    cmp r8d, 128
    jae .done
    shl r8d, 1

    ; Check carry out of bit 31 before shifting low left
    test r9d, 0x80000000
    jz .no_carry
    mov rcx, [rdi + BE_POS]
    mov r11, [rdi + BE_BUF]
.carry_lp:
    test rcx, rcx
    jz .no_carry
    dec rcx
    cmp byte [r11 + rcx], 0xFF
    jne .carry_inc
    mov byte [r11 + rcx], 0
    jmp .carry_lp
.carry_inc:
    inc byte [r11 + rcx]

.no_carry:
    shl r9d, 1
    inc r10d
    jnz .renorm

    ; count == 0: emit top byte (r9d >> 24), reset count = -8, mask low &= 0xFFFFFF
    mov r10d, -8
    mov rcx, [rdi + BE_POS]
    cmp rcx, [rdi + BE_CAP]
    jae .ovf
    mov r11, [rdi + BE_BUF]
    mov eax, r9d
    shr eax, 24
    mov [r11 + rcx], al
    inc rcx
    mov [rdi + BE_POS], rcx
    and r9d, 0x00FFFFFF
    jmp .renorm
.ovf:
    mov dword [rdi + BE_ERR], 1
    and r9d, 0x00FFFFFF
    jmp .renorm

.done:
    mov [rdi + BE_RANGE], r8d
    mov [rdi + BE_LOW], r9d
    mov [rdi + BE_COUNT], r10d
    ret

; vp8e_write_lit(rdi=be, esi=val, edx=num_bits)
vp8e_write_lit:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
.lp:
    test r13d, r13d
    jle .done
    dec r13d
    mov esi, r12d
    mov ecx, r13d
    shr esi, cl
    and esi, 1
    mov rdi, rbx
    mov edx, 128
    call vp8e_write_bool
    jmp .lp
.done:
    pop r13
    pop r12
    pop rbx
    ret

; vp8e_flush_bool(rdi=be)
vp8e_flush_bool:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, 32
.lp:
    mov rdi, rbx
    xor esi, esi
    mov edx, 128
    call vp8e_write_bool
    dec r12d
    jnz .lp
    pop r12
    pop rbx
    ret

; vp8e_write_cat(rdi=be, esi=extra_val, rdx=pcat_ptr, ecx=nbits)
vp8e_write_cat:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12d, esi
    mov r13, rdx
    mov r14d, ecx
.lp:
    test r14d, r14d
    jle .done
    dec r14d
    mov esi, r12d
    mov ecx, r14d
    shr esi, cl
    and esi, 1
    movzx edx, byte [r13]
    inc r13
    mov rdi, rbx
    call vp8e_write_bool
    jmp .lp
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; SECTION 2: Forward/Inverse 4x4 WHT & 4x4 DCT (RFC 6386 Section 14)
; ============================================================================

; vp8e_wht4x4(rdi=in_i32_16, rsi=out_i32_16, edx=is_inv)
; Unified 4x4 Walsh-Hadamard: forward (edx=0: round+sar 1) or inverse (edx=1: +3, sar 3).
vp8e_wht4x4:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; tmp[16] (64B) + align
    mov ebx, edx                ; is_inv

    ; Column pass (c = 0..3)
    xor ecx, ecx
.col:
    cmp ecx, 4
    jae .row_init
    mov r8d,  [rdi + rcx*4 + 0]
    mov r9d,  [rdi + rcx*4 + 16]
    mov r10d, [rdi + rcx*4 + 32]
    mov r11d, [rdi + rcx*4 + 48]

    lea eax, [r8d + r11d]       ; a = ip[0] + ip[12]
    lea edx, [r9d + r10d]       ; b = ip[4] + ip[8]
    mov r12d, r9d
    sub r12d, r10d              ; c = ip[4] - ip[8]
    mov r13d, r8d
    sub r13d, r11d              ; d = ip[0] - ip[12]

    lea r14d, [eax + edx]
    mov [rsp + rcx*4 + 0], r14d
    lea r14d, [r12d + r13d]
    mov [rsp + rcx*4 + 16], r14d
    mov r14d, eax
    sub r14d, edx
    mov [rsp + rcx*4 + 32], r14d
    mov r14d, r13d
    sub r14d, r12d
    mov [rsp + rcx*4 + 48], r14d
    inc ecx
    jmp .col

.row_init:
    xor ecx, ecx
.row:
    cmp ecx, 4
    jae .done
    mov eax, ecx
    shl eax, 4
    mov r8d,  [rsp + rax + 0]
    mov r9d,  [rsp + rax + 4]
    mov r10d, [rsp + rax + 8]
    mov r11d, [rsp + rax + 12]

    lea r15d, [r8d + r11d]      ; a
    lea edx,  [r9d + r10d]      ; b
    mov r12d, r9d
    sub r12d, r10d              ; c
    mov r13d, r8d
    sub r13d, r11d              ; d

    test ebx, ebx
    jnz .row_inv

    ; Forward WHT: divide by 2 (round toward zero: (v + (v < 0 ? 1 : 0)) >> 1)
    lea r14d, [r15d + edx]
    mov r8d, r14d
    shr r8d, 31
    add r14d, r8d
    sar r14d, 1
    mov [rsi + rax + 0], r14d

    lea r14d, [r12d + r13d]
    mov r8d, r14d
    shr r8d, 31
    add r14d, r8d
    sar r14d, 1
    mov [rsi + rax + 4], r14d

    mov r14d, r15d
    sub r14d, edx
    mov r8d, r14d
    shr r8d, 31
    add r14d, r8d
    sar r14d, 1
    mov [rsi + rax + 8], r14d

    mov r14d, r13d
    sub r14d, r12d
    mov r8d, r14d
    shr r8d, 31
    add r14d, r8d
    sar r14d, 1
    mov [rsi + rax + 12], r14d
    jmp .row_next

.row_inv:
    ; Exact RFC 6386 IWHT: (val + 3) >> 3
    lea r14d, [r15d + edx + 3]
    sar r14d, 3
    mov [rsi + rax + 0], r14d

    lea r14d, [r12d + r13d + 3]
    sar r14d, 3
    mov [rsi + rax + 4], r14d

    mov r14d, r15d
    sub r14d, edx
    add r14d, 3
    sar r14d, 3
    mov [rsi + rax + 8], r14d

    mov r14d, r13d
    sub r14d, r12d
    add r14d, 3
    sar r14d, 3
    mov [rsi + rax + 12], r14d

.row_next:
    inc ecx
    jmp .row

.done:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; vp8e_fdct4x4(rdi=src_u8, esi=src_stride, rdx=pred_u8, ecx=pred_stride, r8=out_i32_16)
; Computes 4x4 residual (src - pred) and exact VP8 Forward 4x4 DCT into out_i32_16.
vp8e_fdct4x4:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; tmp[16] (64B) + align (6 pushes+ret=56, +72=128)

    movsxd rbx, esi             ; src_stride
    movsxd rbp, ecx             ; pred_stride
    mov r15, r8                 ; out_i32_16

    ; Pass 1: rows (r = 0..3)
    xor ecx, ecx
.row:
    cmp ecx, 4
    jae .col_init
    movzx r8d,  byte [rdi + 0]
    movzx eax,  byte [rdx + 0]
    sub r8d, eax                ; d0
    movzx r9d,  byte [rdi + 1]
    movzx eax,  byte [rdx + 1]
    sub r9d, eax                ; d1
    movzx r10d, byte [rdi + 2]
    movzx eax,  byte [rdx + 2]
    sub r10d, eax               ; d2
    movzx r11d, byte [rdi + 3]
    movzx eax,  byte [rdx + 3]
    sub r11d, eax               ; d3

    lea r12d, [r8d + r11d]
    shl r12d, 3                 ; a1 = (d0 + d3) * 8
    lea r13d, [r9d + r10d]
    shl r13d, 3                 ; b1 = (d1 + d2) * 8
    mov r14d, r9d
    sub r14d, r10d
    shl r14d, 3                 ; c1 = (d1 - d2) * 8
    sub r8d, r11d
    shl r8d, 3                  ; d1 = (d0 - d3) * 8

    mov eax, ecx
    shl eax, 4
    lea r9d, [r12d + r13d]
    mov [rsp + rax + 0], r9d    ; tmp[0] = a1 + b1
    mov r9d, r12d
    sub r9d, r13d
    mov [rsp + rax + 8], r9d    ; tmp[2] = a1 - b1

    ; tmp[1] = (c1 * 2217 + d1 * 5352 + 14500) >> 12
    imul r9d,  r14d, 2217
    imul r10d, r8d,  5352
    lea r9d, [r9d + r10d + 14500]
    sar r9d, 12
    mov [rsp + rax + 4], r9d

    ; tmp[3] = (d1 * 2217 - c1 * 5352 + 7500) >> 12
    imul r9d,  r8d,  2217
    imul r10d, r14d, 5352
    sub r9d, r10d
    add r9d, 7500
    sar r9d, 12
    mov [rsp + rax + 12], r9d

    add rdi, rbx
    add rdx, rbp
    inc ecx
    jmp .row

.col_init:
    xor ecx, ecx
.col:
    cmp ecx, 4
    jae .done
    mov r8d,  [rsp + rcx*4 + 0]
    mov r9d,  [rsp + rcx*4 + 16]
    mov r10d, [rsp + rcx*4 + 32]
    mov r11d, [rsp + rcx*4 + 48]

    lea r12d, [r8d + r11d]      ; a1 = t[0] + t[12]
    lea r13d, [r9d + r10d]      ; b1 = t[4] + t[8]
    mov r14d, r9d
    sub r14d, r10d              ; c1 = t[4] - t[8]
    sub r8d, r11d               ; d1 = t[0] - t[12]

    lea eax, [r12d + r13d + 7]
    sar eax, 4
    mov [r15 + rcx*4 + 0], eax

    mov eax, r12d
    sub eax, r13d
    add eax, 7
    sar eax, 4
    mov [r15 + rcx*4 + 32], eax

    ; out[4] = ((c1 * 2217 + d1 * 5352 + 12000) >> 16) + (d1 != 0)
    imul eax, r14d, 2217
    imul edx, r8d,  5352
    lea eax, [eax + edx + 12000]
    sar eax, 16
    xor edx, edx
    test r8d, r8d
    setnz dl
    add eax, edx
    mov [r15 + rcx*4 + 16], eax

    ; out[12] = (d1 * 2217 - c1 * 5352 + 51000) >> 16
    imul eax, r8d,  2217
    imul edx, r14d, 5352
    sub eax, edx
    add eax, 51000
    sar eax, 16
    mov [r15 + rcx*4 + 48], eax

    inc ecx
    jmp .col

.done:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; vp8e_idct4x4_add(rdi=coeffs_i32_16, rsi=dst_u8, edx=stride)
; Exact RFC 6386 Section 14.3 Inverse 4x4 DCT + saturating add (matches decoder bit-for-bit).
vp8e_idct4x4_add:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72
    movsxd rbx, edx

    xor ecx, ecx
.col:
    cmp ecx, 4
    jae .row_init
    mov r8d,  [rdi + rcx*4 + 0]
    mov r9d,  [rdi + rcx*4 + 16]
    mov r10d, [rdi + rcx*4 + 32]
    mov r11d, [rdi + rcx*4 + 48]

    lea r12d, [r8d + r10d]
    mov r13d, r8d
    sub r13d, r10d

    imul eax, r9d, 35468
    sar eax, 16
    imul edx, r11d, 20091
    sar edx, 16
    add edx, r11d
    mov r14d, eax
    sub r14d, edx

    imul eax, r9d, 20091
    sar eax, 16
    add eax, r9d
    imul edx, r11d, 35468
    sar edx, 16
    lea r15d, [eax + edx]

    lea eax, [r12d + r15d]
    mov [rsp + rcx*4 + 0], eax
    mov eax, r12d
    sub eax, r15d
    mov [rsp + rcx*4 + 48], eax
    lea eax, [r13d + r14d]
    mov [rsp + rcx*4 + 16], eax
    mov eax, r13d
    sub eax, r14d
    mov [rsp + rcx*4 + 32], eax
    inc ecx
    jmp .col

.row_init:
    xor ecx, ecx
.row:
    cmp ecx, 4
    jae .done
    mov eax, ecx
    shl eax, 4
    mov r8d,  [rsp + rax + 0]
    mov r9d,  [rsp + rax + 4]
    mov r10d, [rsp + rax + 8]
    mov r11d, [rsp + rax + 12]

    lea r12d, [r8d + r10d]
    mov r13d, r8d
    sub r13d, r10d

    imul eax, r9d, 35468
    sar eax, 16
    imul edx, r11d, 20091
    sar edx, 16
    add edx, r11d
    mov r14d, eax
    sub r14d, edx

    imul eax, r9d, 20091
    sar eax, 16
    add eax, r9d
    imul edx, r11d, 35468
    sar edx, 16
    lea r15d, [eax + edx]

    ; col 0
    lea eax, [r12d + r15d + 4]
    sar eax, 3
    movzx edx, byte [rsi + 0]
    add eax, edx
    call vp8e_clamp_u8
    mov [rsi + 0], al

    ; col 1
    lea eax, [r13d + r14d + 4]
    sar eax, 3
    movzx edx, byte [rsi + 1]
    add eax, edx
    call vp8e_clamp_u8
    mov [rsi + 1], al

    ; col 2
    mov eax, r13d
    sub eax, r14d
    add eax, 4
    sar eax, 3
    movzx edx, byte [rsi + 2]
    add eax, edx
    call vp8e_clamp_u8
    mov [rsi + 2], al

    ; col 3
    mov eax, r12d
    sub eax, r15d
    add eax, 4
    sar eax, 3
    movzx edx, byte [rsi + 3]
    add eax, edx
    call vp8e_clamp_u8
    mov [rsi + 3], al

    add rsi, rbx
    inc ecx
    jmp .row

.done:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Helper: clamp eax -> [0..255]
vp8e_clamp_u8:
    test eax, eax
    jns .hi
    xor eax, eax
    ret
.hi:
    cmp eax, 255
    jle .ok
    mov eax, 255
.ok:
    ret

; ============================================================================
; SECTION 3: Intra Prediction (DC, V, H, TM) & SAD Mode Selection
; ============================================================================

; vp8e_pred_nxn(rdi=dst, esi=dst_stride, rdx=ref_mb, ecx=ref_stride,
;               r8d=mode, r9d=mb_x, [rsp+8]=mb_y, [rsp+16]=N)
vp8e_pred_nxn:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    movsxd rbx, esi             ; dst_stride
    movsxd r12, ecx             ; ref_stride
    mov r13d, [rbp + 24]        ; N (16 or 8)
    mov r14d, [rbp + 16]        ; mb_y

    cmp r8d, DC_PRED
    je .m_dc
    cmp r8d, V_PRED
    je .m_v
    cmp r8d, H_PRED
    je .m_h
    jmp .m_tm

.m_dc:
    xor eax, eax
    mov r11d, 3
    cmp r13d, 16
    jne .dc_chk
    mov r11d, 4
.dc_chk:
    test r14d, r14d
    jnz .dc_has_top
    test r9d, r9d
    jnz .dc_left_only
    mov eax, 128
    jmp .dc_fill

.dc_has_top:
    mov r10, rdx
    sub r10, r12
    xor ecx, ecx
.dc_tlp:
    cmp ecx, r13d
    jae .dc_top_done
    movzx r15d, byte [r10 + rcx]
    add eax, r15d
    inc ecx
    jmp .dc_tlp
.dc_top_done:
    test r9d, r9d
    jz .dc_div
    inc r11d

.dc_left_only:
    mov r10, rdx
    xor ecx, ecx
.dc_llp:
    cmp ecx, r13d
    jae .dc_div
    movzx r15d, byte [r10 - 1]
    add eax, r15d
    add r10, r12
    inc ecx
    jmp .dc_llp

.dc_div:
    mov ecx, r11d
    mov r10d, 1
    shl r10d, cl
    shr r10d, 1
    add eax, r10d
    shr eax, cl

.dc_fill:
    xor ecx, ecx
.dcf_r:
    cmp ecx, r13d
    jae .done
    xor r15d, r15d
.dcf_c:
    cmp r15d, r13d
    jae .dcf_rn
    mov [rdi + r15], al
    inc r15d
    jmp .dcf_c
.dcf_rn:
    add rdi, rbx
    inc ecx
    jmp .dcf_r

.m_v:
    mov r10, rdx
    sub r10, r12                ; above row
    xor ecx, ecx
.v_r:
    cmp ecx, r13d
    jae .done
    cmp r13d, 16
    jne .v_8
    movdqu xmm0, [r10]
    movdqu [rdi], xmm0
    jmp .v_rn
.v_8:
    mov rax, [r10]
    mov [rdi], rax
.v_rn:
    add rdi, rbx
    inc ecx
    jmp .v_r

.m_h:
    mov r10, rdx
    xor ecx, ecx
.h_r:
    cmp ecx, r13d
    jae .done
    movzx eax, byte [r10 - 1]
    xor r15d, r15d
.h_c:
    cmp r15d, r13d
    jae .h_rn
    mov [rdi + r15], al
    inc r15d
    jmp .h_c
.h_rn:
    add r10, r12
    add rdi, rbx
    inc ecx
    jmp .h_r

.m_tm:
    mov r10, rdx
    sub r10, r12                ; above row A[0..N-1]
    movzx r8d, byte [r10 - 1]   ; P = A[-1]
    mov r11, rdx                ; left cursor
    xor ecx, ecx
.tm_r:
    cmp ecx, r13d
    jae .done
    movzx r9d, byte [r11 - 1]
    sub r9d, r8d                ; L[r] - P
    xor r15d, r15d
.tm_c:
    cmp r15d, r13d
    jae .tm_rn
    movzx eax, byte [r10 + r15]
    add eax, r9d
    call vp8e_clamp_u8
    mov [rdi + r15], al
    inc r15d
    jmp .tm_c
.tm_rn:
    add r11, r12
    add rdi, rbx
    inc ecx
    jmp .tm_r

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; vp8e_sad_nxn(rdi=src, esi=src_stride, rdx=pred, ecx=pred_stride, r8d=N) -> eax = SAD
vp8e_sad_nxn:
    movsxd rsi, esi
    movsxd rcx, ecx
    xor eax, eax
    xor r9d, r9d                ; r
.rlp:
    cmp r9d, r8d
    jae .done
    xor r10d, r10d              ; c
.clp:
    cmp r10d, r8d
    jae .rnext
    movzx r11d, byte [rdi + r10]
    push rcx
    movzx ecx, byte [rdx + r10]
    sub r11d, ecx
    pop rcx
    jns .pos
    neg r11d
.pos:
    add eax, r11d
    inc r10d
    jmp .clp
.rnext:
    add rdi, rsi
    add rdx, rcx
    inc r9d
    jmp .rlp
.done:
    ret

; vp8e_write_ymode(rdi=be, esi=mode(0..3))
vp8e_write_ymode:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi
    ; Not B_PRED -> bit 1 with prob 145
    mov rdi, rbx
    mov esi, 1
    mov edx, 145
    call vp8e_write_bool
    ; bit 1 of mode (0=DC/V, 1=H/TM) with prob 156
    mov esi, r12d
    shr esi, 1
    and esi, 1
    mov rdi, rbx
    mov edx, 156
    call vp8e_write_bool
    ; bit 0 of mode with prob 163 (DC/V) or 128 (H/TM)
    mov edx, 163
    test r12d, 2
    jz .p_ok
    mov edx, 128
.p_ok:
    mov esi, r12d
    and esi, 1
    mov rdi, rbx
    call vp8e_write_bool
    pop r12
    pop rbx
    ret

; vp8e_write_uvmode(rdi=be, esi=mode(0..3))
vp8e_write_uvmode:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi
    ; node 0 (prob 142): 0 -> DC_PRED
    test r12d, r12d
    jnz .not_dc
    mov rdi, rbx
    xor esi, esi
    mov edx, 142
    call vp8e_write_bool
    jmp .done
.not_dc:
    mov rdi, rbx
    mov esi, 1
    mov edx, 142
    call vp8e_write_bool
    ; node 2 (prob 114): 0 -> V_PRED
    cmp r12d, 1
    jne .not_v
    mov rdi, rbx
    xor esi, esi
    mov edx, 114
    call vp8e_write_bool
    jmp .done
.not_v:
    mov rdi, rbx
    mov esi, 1
    mov edx, 114
    call vp8e_write_bool
    ; node 4 (prob 183): 0 -> H_PRED (2), 1 -> TM_PRED (3)
    mov esi, r12d
    sub esi, 2
    mov rdi, rbx
    mov edx, 183
    call vp8e_write_bool
.done:
    pop r12
    pop rbx
    ret

; ============================================================================
; SECTION 4: Quantize + Token Encode + Dequantize (RFC 6386 Section 13.2)
; vp8e_encode_block(rdi=be, rsi=coeffs_i32_16, edx=plane, ecx=first_coeff,
;                   r8d=init_ctx, r9d=dc_q, [rsp+8]=ac_q) -> eax (has_nz)
; Overwrites coeffs_i32_16[first_coeff..15] with dequantized coefficients!
; ============================================================================
vp8e_encode_block:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 104                ; [0..63] qcoeffs[16] (in zigzag order), [64] plane_probs
                                ; [72] skip_eob(d), [76] has_nz(d), [80] last_nz(d), [84] first_coeff(d)
                                ; [88] coeffs_ptr
                                ; 6 pushes+ret=56, +104=160 (16B aligned)

    mov rbx, rdi                ; be
    mov [rsp + 88], rsi         ; coeffs_ptr
    mov [rsp + 84], ecx         ; first_coeff
    mov r13d, r8d               ; tok_ctx

    imul eax, edx, 264
    mov r10, [rel vp8e_probs_ptr]
    add r10, rax
    mov [rsp + 64], r10         ; plane_probs_base

    ; Quantize coeffs[first_coeff..15] in zigzag order -> qcoeffs[i], and dequantize back into coeffs[]
    mov dword [rsp + 80], -1    ; last_nz = -1
    mov r12d, ecx               ; i = first_coeff
.q_lp:
    cmp r12d, 16
    jae .q_done
    lea r10, [rel vp8e_zigzag]
    movzx r11d, byte [r10 + r12] ; zig = zigzag[i]
    mov r10, [rsp + 88]
    mov eax, [r10 + r11*4]      ; c = coeffs[zig]

    ; Pick quantizer q = (i == 0 ? dc_q : ac_q)
    mov r14d, [rbp + 16]        ; ac_q
    test r12d, r12d
    jnz .q_have_q
    mov r14d, r9d               ; dc_q
.q_have_q:
    ; Signed rounded division: sign = (c < 0), abs_c = |c|, qv = (abs_c + (q >> 1)) / q
    xor r15d, r15d              ; neg_flag
    test eax, eax
    jns .q_pos
    neg eax
    mov r15d, 1
.q_pos:
    mov edx, r14d
    shr edx, 1
    add eax, edx
    xor edx, edx
    div r14d                    ; eax = qv
    cmp eax, 2048
    jbe .q_clamp_ok
    mov eax, 2048
.q_clamp_ok:
    test r15d, r15d
    jz .q_store
    neg eax
.q_store:
    mov [rsp + r12*4], eax      ; qcoeffs[i] = qv (signed)
    test eax, eax
    jz .q_dq
    mov [rsp + 80], r12d        ; last_nz = i
.q_dq:
    imul eax, r14d              ; dequant = qv * q
    mov [r10 + r11*4], eax
    inc r12d
    jmp .q_lp

.q_done:
    mov dword [rsp + 72], 0     ; skip_eob = 0
    mov dword [rsp + 76], 0     ; has_nz = 0
    mov r12d, [rsp + 84]        ; i = first_coeff

.tok_lp:
    cmp r12d, 16
    jae .done

    ; cur_probs = plane_probs_base + band[i]*33 + tok_ctx*11
    lea rax, [rel vp8e_coeff_bands]
    movzx eax, byte [rax + r12]
    imul eax, 33
    imul ecx, r13d, 11
    add eax, ecx
    add rax, [rsp + 64]
    mov r14, rax                ; cur_probs

    ; EOB check if skip_eob == 0
    cmp dword [rsp + 72], 0
    jne .chk_val
    cmp r12d, [rsp + 80]
    jg .emit_eob
    ; Not EOB: write bit 1 with prob[0]
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 0]
    call vp8e_write_bool
    jmp .chk_val

.emit_eob:
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 0]
    call vp8e_write_bool
    jmp .done

.chk_val:
    mov r15d, [rsp + r12*4]     ; v = qcoeffs[i]
    test r15d, r15d
    jnz .nonzero

    ; v == 0 -> DCT_0
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 1]
    call vp8e_write_bool
    xor r13d, r13d              ; tok_ctx = 0
    mov dword [rsp + 72], 1     ; skip_eob = 1
    inc r12d
    jmp .tok_lp

.nonzero:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 1]
    call vp8e_write_bool
    mov dword [rsp + 72], 0     ; skip_eob = 0
    mov dword [rsp + 76], 1     ; has_nz = 1

    ; Extract sign (saved in [rsp + 96]) and abs_v in r15d
    xor eax, eax
    test r15d, r15d
    jns .abs_ok
    neg r15d
    mov eax, 1
.abs_ok:
    mov [rsp + 96], eax         ; sign

    cmp r15d, 1
    jne .gt1
    ; val == 1
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 2]
    call vp8e_write_bool
    mov r13d, 1                 ; tok_ctx = 1
    jmp .emit_sign

.gt1:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 2]
    call vp8e_write_bool
    mov r13d, 2                 ; tok_ctx = 2

    cmp r15d, 4
    ja .gt4
    ; 2..4
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 3]
    call vp8e_write_bool
    cmp r15d, 2
    jne .is_3_4
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 4]
    call vp8e_write_bool
    jmp .emit_sign
.is_3_4:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 4]
    call vp8e_write_bool
    mov rdi, rbx
    lea esi, [r15d - 3]
    movzx edx, byte [r14 + 5]
    call vp8e_write_bool
    jmp .emit_sign

.gt4:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 3]
    call vp8e_write_bool

    cmp r15d, 10
    ja .gt10
    ; cat1 (5..6) or cat2 (7..10)
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 6]
    call vp8e_write_bool
    cmp r15d, 6
    ja .cat2
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 7]
    call vp8e_write_bool
    mov rdi, rbx
    lea esi, [r15d - 5]
    lea rdx, [rel vp8e_pcat1]
    mov ecx, 1
    call vp8e_write_cat
    jmp .emit_sign
.cat2:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 7]
    call vp8e_write_bool
    mov rdi, rbx
    lea esi, [r15d - 7]
    lea rdx, [rel vp8e_pcat2]
    mov ecx, 2
    call vp8e_write_cat
    jmp .emit_sign

.gt10:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 6]
    call vp8e_write_bool

    cmp r15d, 34
    ja .gt34
    ; cat3 (11..18) or cat4 (19..34)
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 8]
    call vp8e_write_bool
    cmp r15d, 18
    ja .cat4
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 9]
    call vp8e_write_bool
    mov rdi, rbx
    lea esi, [r15d - 11]
    lea rdx, [rel vp8e_pcat3]
    mov ecx, 3
    call vp8e_write_cat
    jmp .emit_sign
.cat4:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 9]
    call vp8e_write_bool
    mov rdi, rbx
    lea esi, [r15d - 19]
    lea rdx, [rel vp8e_pcat4]
    mov ecx, 4
    call vp8e_write_cat
    jmp .emit_sign

.gt34:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 8]
    call vp8e_write_bool
    cmp r15d, 66
    ja .cat6
    ; cat5 (35..66)
    mov rdi, rbx
    xor esi, esi
    movzx edx, byte [r14 + 10]
    call vp8e_write_bool
    mov rdi, rbx
    lea esi, [r15d - 35]
    lea rdx, [rel vp8e_pcat5]
    mov ecx, 5
    call vp8e_write_cat
    jmp .emit_sign
.cat6:
    mov rdi, rbx
    mov esi, 1
    movzx edx, byte [r14 + 10]
    call vp8e_write_bool
    mov rdi, rbx
    lea esi, [r15d - 67]
    lea rdx, [rel vp8e_pcat6]
    mov ecx, 11
    call vp8e_write_cat

.emit_sign:
    mov rdi, rbx
    mov esi, [rsp + 96]
    mov edx, 128
    call vp8e_write_bool

    inc r12d
    jmp .tok_lp

.done:
    mov eax, [rsp + 76]         ; has_nz
    add rsp, 104
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; SECTION 5: BGRA -> YUV420 BT.601 Studio Swing Conversion
; vp8e_bgra_to_yuv420(rdi=ctx, rsi=bgra_pixels)
; ============================================================================
vp8e_bgra_to_yuv420:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [0]=w, [4]=h, [8]=y_w, [12]=y_h, [16]=uv_w, [20]=uv_h, [24]=bgra
    ; 6 pushes+ret=56, +40=96 (16B aligned)

    mov rbx, rdi
    mov [rsp + 24], rsi
    mov eax, [rbx + VE_WIDTH]
    mov [rsp + 0], eax
    mov eax, [rbx + VE_HEIGHT]
    mov [rsp + 4], eax
    mov eax, [rbx + VE_MB_COLS]
    shl eax, 4
    mov [rsp + 8], eax          ; y_w = mb_cols * 16
    shr eax, 1
    mov [rsp + 16], eax         ; uv_w = mb_cols * 8
    mov eax, [rbx + VE_MB_ROWS]
    shl eax, 4
    mov [rsp + 12], eax         ; y_h = mb_rows * 16
    shr eax, 1
    mov [rsp + 20], eax         ; uv_h = mb_rows * 8

    ; --- Y Plane (y = 0 .. y_h-1, x = 0 .. y_w-1, edge-clamped to w-1, h-1) ---
    xor r12d, r12d              ; y
.y_row:
    cmp r12d, [rsp + 12]
    jae .uv_start
    mov r13d, r12d
    mov eax, [rsp + 4]
    dec eax
    cmp r13d, eax
    jle .yr_ok
    mov r13d, eax
.yr_ok:
    ; bgra row ptr = bgra + clamped_y * w * 4
    mov eax, [rsp + 0]
    imul rax, r13
    shl rax, 2
    add rax, [rsp + 24]
    mov r14, rax                ; bgra_row

    ; dst y row = VE_SRC_Y_PIX + y * y_stride
    mov eax, [rbx + VE_Y_STRIDE]
    imul rax, r12
    add rax, [rbx + VE_SRC_Y_PIX]
    mov r15, rax

    xor ecx, ecx                ; x
.y_col:
    cmp ecx, [rsp + 8]
    jae .y_rn
    mov edx, ecx
    mov eax, [rsp + 0]
    dec eax
    cmp edx, eax
    jle .yc_ok
    mov edx, eax
.yc_ok:
    movzx r8d,  byte [r14 + rdx*4 + 0]  ; B
    movzx r9d,  byte [r14 + rdx*4 + 1]  ; G
    movzx r10d, byte [r14 + rdx*4 + 2]  ; R
    ; Y = ((66*R + 129*G + 25*B + 128) >> 8) + 16
    imul r10d, 66
    imul r9d,  129
    imul r8d,  25
    lea eax, [r10d + r9d + 128]
    add eax, r8d
    sar eax, 8
    add eax, 16
    call vp8e_clamp_u8
    mov [r15 + rcx], al
    inc ecx
    jmp .y_col
.y_rn:
    inc r12d
    jmp .y_row

    ; --- U & V Planes (2x2 box average, cy = 0..uv_h-1, cx = 0..uv_w-1) ---
.uv_start:
    xor r12d, r12d              ; cy
.uv_row:
    cmp r12d, [rsp + 20]
    jae .done
    ; y0 = min(cy*2, h-1), y1 = min(cy*2+1, h-1)
    mov r8d, r12d
    shl r8d, 1
    mov r9d, r8d
    inc r9d
    mov eax, [rsp + 4]
    dec eax
    cmp r8d, eax
    jle .uy0_ok
    mov r8d, eax
.uy0_ok:
    cmp r9d, eax
    jle .uy1_ok
    mov r9d, eax
.uy1_ok:
    mov eax, [rsp + 0]
    imul r8, rax
    shl r8, 2
    add r8, [rsp + 24]          ; row0 ptr
    imul r9, rax
    shl r9, 2
    add r9, [rsp + 24]          ; row1 ptr

    mov eax, [rbx + VE_UV_STRIDE]
    imul rax, r12
    mov r14, [rbx + VE_SRC_U_PIX]
    add r14, rax                ; dst U row
    mov r15, [rbx + VE_SRC_V_PIX]
    add r15, rax                ; dst V row

    xor ecx, ecx                ; cx
.uv_col:
    cmp ecx, [rsp + 16]
    jae .uv_rn
    mov r10d, ecx
    shl r10d, 1
    mov r11d, r10d
    inc r11d
    mov eax, [rsp + 0]
    dec eax
    cmp r10d, eax
    jle .ux0_ok
    mov r10d, eax
.ux0_ok:
    cmp r11d, eax
    jle .ux1_ok
    mov r11d, eax
.ux1_ok:
    ; Average B, G, R over 4 pixels (row0[x0], row0[x1], row1[x0], row1[x1])
    ; B_avg -> ebp, G_avg -> r13d, R_avg -> edx
    movzx ebp, byte [r8 + r10*4 + 0]
    movzx eax, byte [r8 + r11*4 + 0]
    add ebp, eax
    movzx eax, byte [r9 + r10*4 + 0]
    add ebp, eax
    movzx eax, byte [r9 + r11*4 + 0]
    lea ebp, [ebp + eax + 2]
    shr ebp, 2                  ; B

    movzx r13d, byte [r8 + r10*4 + 1]
    movzx eax,  byte [r8 + r11*4 + 1]
    add r13d, eax
    movzx eax,  byte [r9 + r10*4 + 1]
    add r13d, eax
    movzx eax,  byte [r9 + r11*4 + 1]
    lea r13d, [r13d + eax + 2]
    shr r13d, 2                 ; G

    movzx edx, byte [r8 + r10*4 + 2]
    movzx eax, byte [r8 + r11*4 + 2]
    add edx, eax
    movzx eax, byte [r9 + r10*4 + 2]
    add edx, eax
    movzx eax, byte [r9 + r11*4 + 2]
    lea edx, [edx + eax + 2]
    shr edx, 2                  ; R

    ; U = ((-38*R - 74*G + 112*B + 128) >> 8) + 128
    imul eax, edx, -38
    imul r10d, r13d, -74
    add eax, r10d
    imul r10d, ebp, 112
    lea eax, [eax + r10d + 128]
    sar eax, 8
    add eax, 128
    call vp8e_clamp_u8
    mov [r14 + rcx], al

    ; V = ((112*R - 94*G - 18*B + 128) >> 8) + 128
    imul eax, edx, 112
    imul r10d, r13d, -94
    add eax, r10d
    imul r10d, ebp, -18
    lea eax, [eax + r10d + 128]
    sar eax, 8
    add eax, 128
    call vp8e_clamp_u8
    mov [r15 + rcx], al

    inc ecx
    jmp .uv_col
.uv_rn:
    inc r12d
    jmp .uv_row

.done:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; ============================================================================
; SECTION 6: Public Export — vp8_encode_keyframe
; vp8_encode_keyframe(rdi=bgra_pixels, esi=w, edx=h, rcx=out_buf, r8=out_cap) -> rax
; Returns encoded VP8 bitstream length in bytes, or -1 on error.
; ============================================================================
vp8_encode_keyframe:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 136                ; locals (6 pushes+ret=56, +136=192, 16B aligned)
    ; Locals:
    ; [rsp + 0]   = bgra_pixels
    ; [rsp + 8]   = out_buf
    ; [rsp + 16]  = out_cap
    ; [rsp + 24]  = width (d), [28] = height (d)
    ; [rsp + 32]  = mb_y (d), [36] = mb_x (d)
    ; [rsp + 40]  = src_y_mb, [48] = rec_y_mb
    ; [rsp + 56]  = src_u_mb, [64] = rec_u_mb
    ; [rsp + 72]  = src_v_mb, [80] = rec_v_mb
    ; [rsp + 88]  = best_mode (d), [92] = best_sad (d)
    ; [rsp + 96]  = part0_buf, [104] = part1_buf
    ; [rsp + 112] = part0_cap, [120] = part1_cap

    mov [rsp + 0], rdi
    mov [rsp + 24], esi
    mov [rsp + 28], edx
    mov [rsp + 8], rcx
    mov [rsp + 16], r8
    xor ebx, ebx                ; ctx = 0

    test rdi, rdi
    jz .fail
    test rcx, rcx
    jz .fail
    cmp esi, 1
    jl .fail
    cmp edx, 1
    jl .fail
    cmp esi, VP8E_MAX_DIM
    jg .fail
    cmp edx, VP8E_MAX_DIM
    jg .fail

    call vp8_ensure_tables
    mov [rel vp8e_probs_ptr], rax
    cmp r8, 32
    jb .fail

    ; Compute MB grid & strides
    lea r12d, [esi + 15]
    shr r12d, 4                 ; mb_cols
    lea r13d, [edx + 15]
    shr r13d, 4                 ; mb_rows

    mov r14d, r12d
    shl r14d, 4
    add r14d, 32                ; y_stride
    mov r15d, r12d
    shl r15d, 3
    add r15d, 16                ; uv_stride

    ; Compute single slab size:
    ;   VE_CTX_SIZE (2048)
    ;   + 2 * Y plane ((mb_rows*16 + 2) * y_stride)
    ;   + 4 * UV plane ((mb_rows*8 + 2) * uv_stride)
    ;   + above_nz (mb_cols * 16)
    ;   + part0_cap (mb_cols * mb_rows * 4 + 4096)
    ;   + part1_cap (max(out_cap, 65536))
    mov eax, r13d
    shl eax, 4
    add eax, 2
    imul rax, r14               ; y_plane_bytes
    push rax                    ; [save1]
    mov ecx, r13d
    shl ecx, 3
    add ecx, 2
    imul rcx, r15               ; uv_plane_bytes
    push rcx                    ; [save2]

    mov rdx, r12
    imul rdx, r13
    shl rdx, 2
    add rdx, 4096               ; part0_cap
    mov [rsp + 112 + 16], rdx

    mov r8, [rsp + 16 + 16]     ; out_cap
    cmp r8, 65536
    jae .p1c_ok
    mov r8, 65536
.p1c_ok:
    mov [rsp + 120 + 16], r8    ; part1_cap

    mov rdi, VE_CTX_SIZE
    lea rdi, [rdi + rax*2]      ; + 2*Y
    lea rdi, [rdi + rcx*4]      ; + 4*UV
    mov r9, r12
    shl r9, 4                   ; above_nz (mb_cols*16)
    add rdi, r9
    add rdi, rdx                ; + part0_cap
    add rdi, r8                 ; + part1_cap
    add rdi, 4095
    and rdi, ~4095              ; page-aligned slab_size
    push rdi                    ; [save3 = slab_size]

    call mem_alloc_pages
    pop r10                     ; slab_size
    pop r9                      ; uv_plane_bytes
    pop r8                      ; y_plane_bytes
    test rax, rax
    jz .fail
    mov rbx, rax

    ; Zero header + above context (only need to zero ctx)
    mov rdi, rbx
    mov esi, VE_CTX_SIZE
    push r8
    push r9
    push r10
    call mem_zero
    pop r10
    pop r9
    pop r8

    mov eax, [rsp + 24]
    mov [rbx + VE_WIDTH], eax
    mov eax, [rsp + 28]
    mov [rbx + VE_HEIGHT], eax
    mov [rbx + VE_MB_COLS], r12d
    mov [rbx + VE_MB_ROWS], r13d
    mov [rbx + VE_Y_STRIDE], r14d
    mov [rbx + VE_UV_STRIDE], r15d
    mov [rbx + VE_SLAB_SIZE], r10

    ; Carve pointers from slab (rcx = running cursor)
    lea rcx, [rbx + VE_CTX_SIZE]
    ; src_y
    lea rax, [rcx + r14 + 16]
    mov [rbx + VE_SRC_Y_PIX], rax
    add rcx, r8
    ; rec_y (top row = 127, left col = 129)
    lea rax, [rcx + r14 + 16]
    mov [rbx + VE_REC_Y_PIX], rax
    push rcx
    push r8
    push r9
    mov rdi, rcx
    mov esi, 127
    mov edx, r14d
    call mem_set
    pop r9
    pop r8
    pop rcx
    add rcx, r8

    ; src_u
    lea rax, [rcx + r15 + 8]
    mov [rbx + VE_SRC_U_PIX], rax
    add rcx, r9
    ; rec_u (top row = 127)
    lea rax, [rcx + r15 + 8]
    mov [rbx + VE_REC_U_PIX], rax
    push rcx
    push r8
    push r9
    mov rdi, rcx
    mov esi, 127
    mov edx, r15d
    call mem_set
    pop r9
    pop r8
    pop rcx
    add rcx, r9

    ; src_v
    lea rax, [rcx + r15 + 8]
    mov [rbx + VE_SRC_V_PIX], rax
    add rcx, r9
    ; rec_v (top row = 127)
    lea rax, [rcx + r15 + 8]
    mov [rbx + VE_REC_V_PIX], rax
    push rcx
    push r8
    push r9
    mov rdi, rcx
    mov esi, 127
    mov edx, r15d
    call mem_set
    pop r9
    pop r8
    pop rcx
    add rcx, r9

    ; Fill left border column (-1) of rec_y, rec_u, rec_v with 129
    mov eax, r13d
    shl eax, 4
    mov rdi, [rbx + VE_REC_Y_PIX]
.ry_lb:
    mov byte [rdi - 1], 129
    add rdi, r14
    dec eax
    jnz .ry_lb

    mov eax, r13d
    shl eax, 3
    mov rdi, [rbx + VE_REC_U_PIX]
    mov rsi, [rbx + VE_REC_V_PIX]
.ruv_lb:
    mov byte [rdi - 1], 129
    mov byte [rsi - 1], 129
    add rdi, r15
    add rsi, r15
    dec eax
    jnz .ruv_lb

    ; Above-row nz arrays (zeroed)
    mov rax, r12
    shl rax, 4
    push rcx
    push rax
    mov rdi, rcx
    mov rsi, rax
    call mem_zero
    pop rax
    pop rcx
    mov [rbx + VE_ABOVE_NZY], rcx
    lea rdx, [rcx + r12*4]
    mov [rbx + VE_ABOVE_NZY2], rdx
    lea rdx, [rdx + r12]
    mov [rbx + VE_ABOVE_NZU], rdx
    lea rdx, [rdx + r12*2]
    mov [rbx + VE_ABOVE_NZV], rdx
    add rcx, rax

    ; Part0 & Part1 scratch buffers
    mov [rsp + 96], rcx
    add rcx, [rsp + 112]
    mov [rsp + 104], rcx

    ; 1. Convert BGRA -> YUV420 source planes
    mov rdi, rbx
    mov rsi, [rsp + 0]
    call vp8e_bgra_to_yuv420

    ; 2. Initialize Partition 0 & Partition 1 boolean encoders
    lea rdi, [rbx + VE_PART0]
    mov rsi, [rsp + 96]
    mov rdx, [rsp + 112]
    call vp8e_bool_init

    lea rdi, [rbx + VE_PART1]
    mov rsi, [rsp + 104]
    mov rdx, [rsp + 120]
    call vp8e_bool_init

    ; 3. Write Partition 0 Keyframe Frame Header (RFC 6386 Section 9)
    lea r12, [rbx + VE_PART0]
    ; color_space(1)=0, clamping(1)=0, seg_en(1)=0, filter_type(1)=0,
    ; lf_level(6)=0, sharpness(3)=0, lf_delta_en(1)=0, log2_parts(2)=0 -> 16 zero bits!
    mov rdi, r12
    xor esi, esi
    mov edx, 16
    call vp8e_write_lit

    ; y_ac_qi (7 bits) = VP8E_Q_IDX
    mov rdi, r12
    mov esi, VP8E_Q_IDX
    mov edx, 7
    call vp8e_write_lit

    ; 5 quant delta flags (0) + refresh_entropy_probs (0) -> 6 zero bits
    mov rdi, r12
    xor esi, esi
    mov edx, 6
    call vp8e_write_lit

    ; Token probability updates: 1056 zero-bits with vp8_coeff_update_probs[i]
    xor r13d, r13d
    mov r14, [rel vp8e_probs_ptr]
    add r14, 1056
.pupd_lp:
    cmp r13d, 1056
    jae .pupd_done
    mov rdi, r12
    xor esi, esi
    movzx edx, byte [r14 + r13]
    call vp8e_write_bool
    inc r13d
    jmp .pupd_lp
.pupd_done:

    ; mb_no_skip_coeff (1 bit) = 0
    mov rdi, r12
    xor esi, esi
    mov edx, 1
    call vp8e_write_lit

    ; ------------------------------------------------------------------------
    ; 4. Main Macroblock Encoding Loop
    ; ------------------------------------------------------------------------
    mov dword [rsp + 32], 0     ; mb_y = 0
.mb_row:
    mov eax, [rsp + 32]
    cmp eax, [rbx + VE_MB_ROWS]
    jae .enc_done

    ; Reset left-column nz contexts at start of each MB row
    mov dword [rbx + VE_LEFT_NZY], 0
    mov dword [rbx + VE_LEFT_NZY2], 0
    mov dword [rbx + VE_LEFT_NZU], 0
    mov dword [rbx + VE_LEFT_NZV], 0

    mov dword [rsp + 36], 0     ; mb_x = 0
.mb_col:
    mov eax, [rsp + 36]
    cmp eax, [rbx + VE_MB_COLS]
    jae .mb_row_next

    ; Compute src/rec MB pointers for Y, U, V
    mov ecx, [rbx + VE_Y_STRIDE]
    mov eax, [rsp + 32]
    shl eax, 4
    imul rax, rcx
    mov edx, [rsp + 36]
    shl edx, 4
    add rax, rdx
    mov r8, [rbx + VE_SRC_Y_PIX]
    add r8, rax
    mov [rsp + 40], r8          ; src_y_mb
    add rax, [rbx + VE_REC_Y_PIX]
    mov [rsp + 48], rax         ; rec_y_mb

    mov ecx, [rbx + VE_UV_STRIDE]
    mov eax, [rsp + 32]
    shl eax, 3
    imul rax, rcx
    mov edx, [rsp + 36]
    shl edx, 3
    add rax, rdx
    mov r8, [rbx + VE_SRC_U_PIX]
    add r8, rax
    mov [rsp + 56], r8          ; src_u_mb
    mov r8, [rbx + VE_REC_U_PIX]
    add r8, rax
    mov [rsp + 64], r8          ; rec_u_mb
    mov r8, [rbx + VE_SRC_V_PIX]
    add r8, rax
    mov [rsp + 72], r8          ; src_v_mb
    add rax, [rbx + VE_REC_V_PIX]
    mov [rsp + 80], rax         ; rec_v_mb

    ; --- 4a. Select Best 16x16 Y Intra Mode (0..3) by SAD ---
    mov dword [rsp + 88], 0     ; best_mode = DC_PRED
    mov dword [rsp + 92], 0x7FFFFFFF
    xor r13d, r13d              ; m = 0..3
.ym_lp:
    cmp r13d, 4
    jae .ym_done
    sub rsp, 16
    mov eax, [rsp + 32 + 16]    ; mb_y
    mov [rsp + 0], rax
    mov qword [rsp + 8], 16     ; N = 16
    lea rdi, [rbx + VE_PRED_CAND]
    mov esi, 16
    mov rdx, [rsp + 48 + 16]    ; rec_y_mb
    mov ecx, [rbx + VE_Y_STRIDE]
    mov r8d, r13d               ; mode
    mov r9d, [rsp + 36 + 16]    ; mb_x
    call vp8e_pred_nxn
    add rsp, 16

    mov rdi, [rsp + 40]         ; src_y_mb
    mov esi, [rbx + VE_Y_STRIDE]
    lea rdx, [rbx + VE_PRED_CAND]
    mov ecx, 16
    mov r8d, 16
    call vp8e_sad_nxn
    cmp eax, [rsp + 92]
    jge .ym_next
    mov [rsp + 92], eax
    mov [rsp + 88], r13d
.ym_next:
    inc r13d
    jmp .ym_lp
.ym_done:
    ; Write winning Y prediction directly into rec_y_mb & encode y_mode into Part0
    sub rsp, 16
    mov eax, [rsp + 32 + 16]
    mov [rsp + 0], rax
    mov qword [rsp + 8], 16
    mov rdi, [rsp + 48 + 16]    ; rec_y_mb
    mov esi, [rbx + VE_Y_STRIDE]
    mov rdx, rdi
    mov ecx, esi
    mov r8d, [rsp + 88 + 16]    ; best_ymode
    mov r9d, [rsp + 36 + 16]
    call vp8e_pred_nxn
    add rsp, 16

    lea rdi, [rbx + VE_PART0]
    mov esi, [rsp + 88]
    call vp8e_write_ymode

    ; --- 4b. Select Best 8x8 UV Intra Mode (0..3) by combined U+V SAD ---
    mov dword [rsp + 88], 0
    mov dword [rsp + 92], 0x7FFFFFFF
    xor r13d, r13d
.uvm_lp:
    cmp r13d, 4
    jae .uvm_done
    sub rsp, 16
    mov eax, [rsp + 32 + 16]
    mov [rsp + 0], rax
    mov qword [rsp + 8], 8
    lea rdi, [rbx + VE_PRED_CAND]
    mov esi, 8
    mov rdx, [rsp + 64 + 16]    ; rec_u_mb
    mov ecx, [rbx + VE_UV_STRIDE]
    mov r8d, r13d
    mov r9d, [rsp + 36 + 16]
    call vp8e_pred_nxn
    add rsp, 16

    mov rdi, [rsp + 56]
    mov esi, [rbx + VE_UV_STRIDE]
    lea rdx, [rbx + VE_PRED_CAND]
    mov ecx, 8
    mov r8d, 8
    call vp8e_sad_nxn
    mov r14d, eax               ; sad_u

    sub rsp, 16
    mov eax, [rsp + 32 + 16]
    mov [rsp + 0], rax
    mov qword [rsp + 8], 8
    lea rdi, [rbx + VE_PRED_CAND2]
    mov esi, 8
    mov rdx, [rsp + 80 + 16]    ; rec_v_mb
    mov ecx, [rbx + VE_UV_STRIDE]
    mov r8d, r13d
    mov r9d, [rsp + 36 + 16]
    call vp8e_pred_nxn
    add rsp, 16

    mov rdi, [rsp + 72]
    mov esi, [rbx + VE_UV_STRIDE]
    lea rdx, [rbx + VE_PRED_CAND2]
    mov ecx, 8
    mov r8d, 8
    call vp8e_sad_nxn
    add eax, r14d
    cmp eax, [rsp + 92]
    jge .uvm_next
    mov [rsp + 92], eax
    mov [rsp + 88], r13d
.uvm_next:
    inc r13d
    jmp .uvm_lp
.uvm_done:
    ; Write winning UV prediction into rec_u_mb & rec_v_mb & encode uv_mode
    sub rsp, 16
    mov eax, [rsp + 32 + 16]
    mov [rsp + 0], rax
    mov qword [rsp + 8], 8
    mov rdi, [rsp + 64 + 16]
    mov esi, [rbx + VE_UV_STRIDE]
    mov rdx, rdi
    mov ecx, esi
    mov r8d, [rsp + 88 + 16]
    mov r9d, [rsp + 36 + 16]
    call vp8e_pred_nxn
    add rsp, 16

    sub rsp, 16
    mov eax, [rsp + 32 + 16]
    mov [rsp + 0], rax
    mov qword [rsp + 8], 8
    mov rdi, [rsp + 80 + 16]
    mov esi, [rbx + VE_UV_STRIDE]
    mov rdx, rdi
    mov ecx, esi
    mov r8d, [rsp + 88 + 16]
    mov r9d, [rsp + 36 + 16]
    call vp8e_pred_nxn
    add rsp, 16

    lea rdi, [rbx + VE_PART0]
    mov esi, [rsp + 88]
    call vp8e_write_uvmode

    ; --- 4c. Forward 4x4 DCT on all 16 Y subblocks, gather DC into VE_Y2_DC_IN ---
    xor r13d, r13d              ; by = 0..3
.fdct_y_r:
    cmp r13d, 4
    jae .do_y2
    xor r14d, r14d              ; bx = 0..3
.fdct_y_c:
    cmp r14d, 4
    jae .fdct_y_rn
    mov ecx, [rbx + VE_Y_STRIDE]
    mov eax, r13d
    shl eax, 2
    imul rax, rcx
    lea rax, [rax + r14*4]
    mov rdi, [rsp + 40]
    add rdi, rax                ; src_y_blk
    mov rdx, [rsp + 48]
    add rdx, rax                ; pred (in rec_y_blk)
    mov esi, ecx
    mov r15d, r13d
    shl r15d, 2
    add r15d, r14d              ; idx = by*4 + bx
    mov eax, r15d
    shl eax, 6                  ; * 64 bytes
    lea r8, [rbx + VE_Y1_COEFFS + rax]
    call vp8e_fdct4x4
    ; Store DC into VE_Y2_DC_IN[idx]
    mov eax, r15d
    shl eax, 6
    mov eax, [rbx + VE_Y1_COEFFS + rax]
    mov [rbx + VE_Y2_DC_IN + r15*4], eax
    inc r14d
    jmp .fdct_y_c
.fdct_y_rn:
    inc r13d
    jmp .fdct_y_r

.do_y2:
    ; Forward 4x4 WHT on VE_Y2_DC_IN -> VE_Y2_WHT
    lea rdi, [rbx + VE_Y2_DC_IN]
    lea rsi, [rbx + VE_Y2_WHT]
    xor edx, edx                ; is_inv = 0
    call vp8e_wht4x4

    ; Quantize & encode Y2 (plane 1, first_coeff=0)
    mov r8, [rbx + VE_ABOVE_NZY2]
    mov eax, [rsp + 36]
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VE_LEFT_NZY2]
    add r8d, ecx
    sub rsp, 16
    mov qword [rsp], VP8E_Q_Y2_AC
    lea rdi, [rbx + VE_PART1]
    lea rsi, [rbx + VE_Y2_WHT]
    mov edx, 1                  ; plane = 1 (Y2)
    xor ecx, ecx                ; first_coeff = 0
    mov r9d, VP8E_Q_Y2_DC
    call vp8e_encode_block
    add rsp, 16

    mov r8, [rbx + VE_ABOVE_NZY2]
    mov ecx, [rsp + 36]
    mov [r8 + rcx], al
    mov [rbx + VE_LEFT_NZY2], al

    test eax, eax
    jz .y2_is_zero
    lea rdi, [rbx + VE_Y2_WHT]
    lea rsi, [rbx + VE_Y2_RECON]
    mov edx, 1                  ; is_inv = 1 (exact IWHT)
    call vp8e_wht4x4
    jmp .do_y1
.y2_is_zero:
    lea rdi, [rbx + VE_Y2_RECON]
    mov esi, 64
    call mem_zero

    ; --- 4d. Encode & Reconstruct 16 Y1 Subblocks (plane 0, first_coeff=1) ---
.do_y1:
    xor r13d, r13d              ; by = 0..3
.y1_r:
    cmp r13d, 4
    jae .do_u
    xor r14d, r14d              ; bx = 0..3
.y1_c:
    cmp r14d, 4
    jae .y1_rn
    mov r8, [rbx + VE_ABOVE_NZY]
    mov eax, [rsp + 36]
    shl eax, 2
    add eax, r14d
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VE_LEFT_NZY + r13]
    add r8d, ecx

    mov r15d, r13d
    shl r15d, 2
    add r15d, r14d              ; idx
    mov eax, r15d
    shl eax, 6
    lea rsi, [rbx + VE_Y1_COEFFS + rax]

    sub rsp, 16
    mov qword [rsp], VP8E_Q_Y1_AC
    lea rdi, [rbx + VE_PART1]
    xor edx, edx                ; plane = 0 (Y after Y2)
    mov ecx, 1                  ; first_coeff = 1
    mov r9d, VP8E_Q_Y1_DC
    call vp8e_encode_block
    add rsp, 16

    mov r8, [rbx + VE_ABOVE_NZY]
    mov ecx, [rsp + 36]
    shl ecx, 2
    add ecx, r14d
    mov [r8 + rcx], al
    mov [rbx + VE_LEFT_NZY + r13], al

    ; Insert reconstructed Y2 DC into coeff[0] & IDCT add onto rec_y_blk
    mov ecx, r15d
    shl ecx, 6
    lea rdi, [rbx + VE_Y1_COEFFS + rcx]
    mov edx, [rbx + VE_Y2_RECON + r15*4]
    mov [rdi], edx
    or eax, edx
    jz .y1_cn

    mov edx, [rbx + VE_Y_STRIDE]
    mov eax, r13d
    shl eax, 2
    imul rax, rdx
    lea rsi, [rax + r14*4]
    add rsi, [rsp + 48]         ; rec_y_blk
    call vp8e_idct4x4_add
.y1_cn:
    inc r14d
    jmp .y1_c
.y1_rn:
    inc r13d
    jmp .y1_r

    ; --- 4e. Encode & Reconstruct 4 U Subblocks (plane 2, first_coeff=0) ---
.do_u:
    xor r13d, r13d              ; by = 0..1
.u_r:
    cmp r13d, 2
    jae .do_v
    xor r14d, r14d              ; bx = 0..1
.u_c:
    cmp r14d, 2
    jae .u_rn
    mov ecx, [rbx + VE_UV_STRIDE]
    mov eax, r13d
    shl eax, 2
    imul rax, rcx
    lea rax, [rax + r14*4]
    mov rdi, [rsp + 56]
    add rdi, rax                ; src_u_blk
    mov rdx, [rsp + 64]
    add rdx, rax                ; rec_u_blk
    mov esi, ecx
    lea r8, [rbx + VE_TMP_BLK]
    push rdx                    ; save rec_u_blk
    call vp8e_fdct4x4

    mov r8, [rbx + VE_ABOVE_NZU]
    mov eax, [rsp + 36 + 8]
    shl eax, 1
    add eax, r14d
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VE_LEFT_NZU + r13]
    add r8d, ecx
    sub rsp, 16
    mov qword [rsp], VP8E_Q_UV_AC
    lea rdi, [rbx + VE_PART1]
    lea rsi, [rbx + VE_TMP_BLK]
    mov edx, 2                  ; plane = 2 (chroma)
    xor ecx, ecx
    mov r9d, VP8E_Q_UV_DC
    call vp8e_encode_block
    add rsp, 16
    pop rsi                     ; rec_u_blk

    mov r8, [rbx + VE_ABOVE_NZU]
    mov ecx, [rsp + 36]
    shl ecx, 1
    add ecx, r14d
    mov [r8 + rcx], al
    mov [rbx + VE_LEFT_NZU + r13], al

    test eax, eax
    jz .u_cn
    lea rdi, [rbx + VE_TMP_BLK]
    mov edx, [rbx + VE_UV_STRIDE]
    call vp8e_idct4x4_add
.u_cn:
    inc r14d
    jmp .u_c
.u_rn:
    inc r13d
    jmp .u_r

    ; --- 4f. Encode & Reconstruct 4 V Subblocks (plane 2, first_coeff=0) ---
.do_v:
    xor r13d, r13d
.v_r:
    cmp r13d, 2
    jae .mb_col_next
    xor r14d, r14d
.v_c:
    cmp r14d, 2
    jae .v_rn
    mov ecx, [rbx + VE_UV_STRIDE]
    mov eax, r13d
    shl eax, 2
    imul rax, rcx
    lea rax, [rax + r14*4]
    mov rdi, [rsp + 72]
    add rdi, rax
    mov rdx, [rsp + 80]
    add rdx, rax
    mov esi, ecx
    lea r8, [rbx + VE_TMP_BLK]
    push rdx
    call vp8e_fdct4x4

    mov r8, [rbx + VE_ABOVE_NZV]
    mov eax, [rsp + 36 + 8]
    shl eax, 1
    add eax, r14d
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VE_LEFT_NZV + r13]
    add r8d, ecx
    sub rsp, 16
    mov qword [rsp], VP8E_Q_UV_AC
    lea rdi, [rbx + VE_PART1]
    lea rsi, [rbx + VE_TMP_BLK]
    mov edx, 2
    xor ecx, ecx
    mov r9d, VP8E_Q_UV_DC
    call vp8e_encode_block
    add rsp, 16
    pop rsi

    mov r8, [rbx + VE_ABOVE_NZV]
    mov ecx, [rsp + 36]
    shl ecx, 1
    add ecx, r14d
    mov [r8 + rcx], al
    mov [rbx + VE_LEFT_NZV + r13], al

    test eax, eax
    jz .v_cn
    lea rdi, [rbx + VE_TMP_BLK]
    mov edx, [rbx + VE_UV_STRIDE]
    call vp8e_idct4x4_add
.v_cn:
    inc r14d
    jmp .v_c
.v_rn:
    inc r13d
    jmp .v_r

.mb_col_next:
    inc dword [rsp + 36]
    jmp .mb_col
.mb_row_next:
    inc dword [rsp + 32]
    jmp .mb_row

    ; ------------------------------------------------------------------------
    ; 5. Flush Both Partitions & Assemble Complete RFC 6386 VP8 Keyframe
    ; ------------------------------------------------------------------------
.enc_done:
    lea rdi, [rbx + VE_PART0]
    call vp8e_flush_bool
    lea rdi, [rbx + VE_PART1]
    call vp8e_flush_bool

    cmp dword [rbx + VE_PART0 + BE_ERR], 0
    jne .fail
    cmp dword [rbx + VE_PART1 + BE_ERR], 0
    jne .fail

    mov r12, [rbx + VE_PART0 + BE_POS] ; p0_len
    mov r13, [rbx + VE_PART1 + BE_POS] ; p1_len
    cmp r12, 0x7FFFF                   ; 19-bit first_part_size limit
    ja .fail

    lea r14, [r12 + r13 + 10]          ; total_len = 10 + p0_len + p1_len
    cmp r14, [rsp + 16]                ; <= out_cap?
    ja .fail

    mov r15, [rsp + 8]                 ; out_buf
    ; 3-byte uncompressed frame tag: (p0_len << 5) | 0x10 (keyframe, v0, show=1)
    mov eax, r12d
    shl eax, 5
    or  eax, 0x10
    mov [r15 + 0], al
    shr eax, 8
    mov [r15 + 1], al
    shr eax, 8
    mov [r15 + 2], al

    ; Keyframe start code 0x9D 0x01 0x2A
    mov byte [r15 + 3], 0x9D
    mov byte [r15 + 4], 0x01
    mov byte [r15 + 5], 0x2A

    ; 14-bit width & height (LE)
    mov eax, [rsp + 24]
    and eax, 0x3FFF
    mov [r15 + 6], ax
    mov eax, [rsp + 28]
    and eax, 0x3FFF
    mov [r15 + 8], ax

    ; Copy Partition 0
    lea rdi, [r15 + 10]
    mov rsi, [rsp + 96]
    mov rdx, r12
    call mem_copy

    ; Copy Partition 1
    lea rdi, [r15 + 10 + r12]
    mov rsi, [rsp + 104]
    mov rdx, r13
    call mem_copy

    mov r15, r14                ; return total_len
    jmp .cleanup

.fail:
    mov r15, -1

.cleanup:
    test rbx, rbx
    jz .ret
    mov rdi, rbx
    mov rsi, [rbx + VE_SLAB_SIZE]
    call mem_free_pages
.ret:
    mov rax, r15
    add rsp, 136
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; SECTION 7: Public Export — vp8_enc_test_pattern
; vp8_enc_test_pattern(rdi=bgra_pixels, esi=w, edx=h, ecx=frame_num) -> void
; Draws a crisp animated virtual-camera test pattern:
;   - Smooth colorful shifting gradient background
;   - Top SMPTE-style 8 color bars
;   - Moving bright orange/cyan filled circle + sliding magenta rectangle
;   - Bottom animated timestamp progress bar + binary frame counter blocks
; ============================================================================
vp8_enc_test_pattern:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40
    ; Locals: [0]=cx, [4]=cy, [8]=rx, [12]=ry, [16]=bar_h, [20]=ts_y, [24]=prog_x, [28]=rad2

    test rdi, rdi
    jz .done
    cmp esi, 1
    jl .done
    cmp edx, 1
    jl .done

    mov rbx, rdi                ; bgra
    mov r12d, esi               ; w
    mov r13d, edx               ; h
    mov r14d, ecx               ; frame_num

    ; bar_h = (h / 7) & ~1 (2px aligned for crisp 4:2:0 chroma edges)
    mov eax, r13d
    xor edx, edx
    mov ecx, 7
    div ecx
    and eax, ~1
    mov [rsp + 16], eax

    ; ts_y = (h - bar_h) & ~1 (bottom timestamp bar region)
    mov eax, r13d
    sub eax, [rsp + 16]
    and eax, ~1
    mov [rsp + 20], eax

    ; Circle center cx = ((frame_num * 17 + 40) % max(1, w - 32)) + 16
    mov eax, r14d
    imul eax, 17
    add eax, 40
    mov ecx, r12d
    sub ecx, 32
    cmp ecx, 1
    jge .cx_mod
    mov ecx, 1
.cx_mod:
    xor edx, edx
    div ecx
    add edx, 16
    mov [rsp + 0], edx          ; cx

    ; cy = ((frame_num * 11 + 36) % max(1, h - 48)) + 24
    mov eax, r14d
    imul eax, 11
    add eax, 36
    mov ecx, r13d
    sub ecx, 48
    cmp ecx, 1
    jge .cy_mod
    mov ecx, 1
.cy_mod:
    xor edx, edx
    div ecx
    add edx, 24
    mov [rsp + 4], edx          ; cy

    ; rad = min(w, h) / 6; rad2 = rad * rad
    mov eax, r12d
    cmp eax, r13d
    jle .r_min
    mov eax, r13d
.r_min:
    xor edx, edx
    mov ecx, 6
    div ecx
    imul eax, eax
    mov [rsp + 28], eax         ; rad2

    ; Sliding rect rx = (((frame_num * 23 + 12) % max(1, w - 40)) + 8) & ~1, ry = (h/2 - 12) & ~1
    mov eax, r14d
    imul eax, 23
    add eax, 12
    mov ecx, r12d
    sub ecx, 40
    cmp ecx, 1
    jge .rx_mod
    mov ecx, 1
.rx_mod:
    xor edx, edx
    div ecx
    add edx, 8
    and edx, ~1
    mov [rsp + 8], edx          ; rx
    mov eax, r13d
    shr eax, 1
    sub eax, 12
    and eax, ~1
    mov [rsp + 12], eax         ; ry

    ; Progress bar width = (((frame_num * 13) % max(1, w))) & ~1
    mov eax, r14d
    imul eax, 13
    xor edx, edx
    div r12d
    and edx, ~1
    mov [rsp + 24], edx         ; prog_x

    ; Pixel loop: y = 0..h-1, x = 0..w-1
    xor r15d, r15d              ; y
.y_lp:
    cmp r15d, r13d
    jae .done
    xor ebp, ebp                ; x
.x_lp:
    cmp ebp, r12d
    jae .y_next

    ; 1. Top color bars (y < bar_h)
    cmp r15d, [rsp + 16]
    jae .chk_ts
    mov eax, ebp
    shl eax, 3
    xor edx, edx
    div r12d                    ; bar index 0..7
    and eax, 7
    lea rcx, [rel vp8e_bars_bgra]
    mov eax, [rcx + rax*4]
    jmp .put_pix

.chk_ts:
    ; 2. Bottom timestamp & binary frame counter bar (y >= ts_y)
    cmp r15d, [rsp + 20]
    jb .bg_grad
    ; Dark bar background with cyan progress fill + bright green bit blocks for frame_num
    mov eax, 0xFF121A2A
    cmp ebp, [rsp + 24]
    jae .ts_bits
    mov eax, 0xFF28B8E8
.ts_bits:
    ; Upper half of timestamp bar: 8 binary bit cells of (frame_num + 1)
    mov ecx, r15d
    sub ecx, [rsp + 20]
    cmp ecx, 6
    jae .put_pix
    mov ecx, ebp
    shr ecx, 4                  ; bit cell index = x / 16
    cmp ecx, 8
    jae .put_pix
    mov edx, r14d
    inc edx
    shr edx, cl
    test edx, 1
    jz .put_pix
    mov eax, 0xFF34E888
    jmp .put_pix

.bg_grad:
    ; 3. Smooth colorful animated gradient background
    ; R = clamp(x * 160 / w + (frame_num % 16) * 5, 0, 255)
    mov eax, ebp
    imul eax, 160
    xor edx, edx
    div r12d
    mov r8d, r14d
    and r8d, 15
    imul r8d, 5
    add eax, r8d
    call vp8e_clamp_u8
    mov r9d, eax                ; R

    ; G = (y * 190 / h + 30) & 255
    mov eax, r15d
    imul eax, 190
    xor edx, edx
    div r13d
    add eax, 30
    and eax, 255
    mov r10d, eax               ; G

    ; B = (220 - (x * 160 / w) + (y * 60 / h)) clamped
    mov eax, ebp
    imul eax, 160
    xor edx, edx
    div r12d
    mov r11d, 220
    sub r11d, eax
    mov eax, r15d
    imul eax, 60
    xor edx, edx
    div r13d
    add r11d, eax
    mov eax, r11d
    call vp8e_clamp_u8
    mov r11d, eax               ; B

    ; Pack 0xFF000000 | (R<<16) | (G<<8) | B
    shl r9d, 16
    shl r10d, 8
    mov eax, 0xFF000000
    or  eax, r9d
    or  eax, r10d
    or  eax, r11d

    ; 4. Sliding colored rectangle (width=32, height=24)
    mov ecx, ebp
    sub ecx, [rsp + 8]
    cmp ecx, 32
    jae .chk_circ
    mov ecx, r15d
    sub ecx, [rsp + 12]
    cmp ecx, 24
    jae .chk_circ
    mov eax, 0xFFE840B8         ; bright magenta/pink rectangle

.chk_circ:
    ; 5. Moving bright golden-orange circle
    mov ecx, ebp
    sub ecx, [rsp + 0]
    imul ecx, ecx
    mov edx, r15d
    sub edx, [rsp + 4]
    imul edx, edx
    add ecx, edx
    cmp ecx, [rsp + 28]
    ja .put_pix
    mov eax, 0xFFFFB020         ; bright gold circle

.put_pix:
    mov [rbx], eax
    add rbx, 4
    inc ebp
    jmp .x_lp
.y_next:
    inc r15d
    jmp .y_lp

.done:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
