; src/render/fb.asm - 32-bit BGRA Software Framebuffer & 2D Drawing Primitives
; Zero libc, zero external libraries. Pure x86-64 NASM Assembly.

%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, font_get_glyph
extern font_prop_advance, font_prop_glyph, font_measure_text
extern ttf_is_active, ttf_draw_char, ttf_measure_char, ttf_measure_text
extern ttf_set_style, ttf_get_style, ttf_has_bold_font, ttf_has_mono_font
extern ttf_set_clip, ttf_clear_clip, ttf_shape_bidi, ttf_draw_text
extern utf8_decode_next

section .rodata
align 8
fb_dbl_half:        dq 0.5
fb_dbl_one:         dq 1.0
fb_dbl_256:         dq 256.0
fb_dbl_65536:       dq 65536.0
fb_shadow_weights:  db 4, 8, 12, 16, 20, 25, 30, 35

; Exact quarter-wave sine table: round(sin(deg) * 16384) for deg = 0..90
align 2
fb_sin_q14:
    dw 0, 286, 572, 857, 1143, 1428, 1713, 1997, 2280, 2563
    dw 2845, 3126, 3406, 3686, 3964, 4240, 4516, 4790, 5063, 5334
    dw 5604, 5872, 6138, 6402, 6664, 6924, 7182, 7438, 7692, 7943
    dw 8192, 8438, 8682, 8923, 9162, 9397, 9630, 9860, 10087, 10311
    dw 10531, 10749, 10963, 11174, 11381, 11585, 11786, 11982, 12176, 12365
    dw 12551, 12733, 12911, 13085, 13255, 13421, 13583, 13741, 13894, 14044
    dw 14189, 14330, 14466, 14598, 14726, 14849, 14968, 15082, 15191, 15296
    dw 15396, 15491, 15582, 15668, 15749, 15826, 15897, 15964, 16026, 16083
    dw 16135, 16182, 16225, 16262, 16294, 16322, 16344, 16362, 16374, 16382
    dw 16384

section .bss
align 8
g_fb_clip_active:   resd 1
g_fb_clip_x0:       resd 1
g_fb_clip_y0:       resd 1
g_fb_clip_x1:       resd 1
g_fb_clip_y1:       resd 1

section .text

global fb_init, fb_resize, fb_free, fb_clear
global fb_set_clip, fb_clear_clip
global fb_fill_rect, fb_fill_rect_clipped, fb_draw_rect_outline
global fb_fill_rounded_rect, fb_fill_rounded_rect_r, fb_draw_rounded_rect_outline, fb_draw_hline, fb_draw_slant_line
global fb_fill_linear_gradient, fb_fill_radial_gradient, fb_draw_box_shadow
global fb_draw_char, fb_draw_text, fb_draw_text_bold, fb_draw_text_scaled, fb_draw_text_mono
global fb_draw_text_styled, fb_measure_text_styled
global fb_measure_text, fb_measure_text_scaled, fb_blit_image_scaled, fb_blit_image_scaled_r, fb_blit_image_tiled, fb_blit_alpha_mask

; ----------------------------------------------------------------------------
; fb_init(rdi=fb_ptr, rsi=width, rdx=height) -> rax (0 ok, -1 err)
; ----------------------------------------------------------------------------
fb_init:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    test r12d, r12d
    jle .fail
    test r13d, r13d
    jle .fail
    cmp r12d, 8192
    ja .fail
    cmp r13d, 8192
    ja .fail

    mov eax, r12d
    imul rax, r13
    shl rax, 2                  ; width * height * 4
    add rax, 4095
    and rax, ~4095
    push rax                    ; save alloc_size
    mov rdi, rax
    call mem_alloc_pages
    pop rcx                     ; alloc_size
    test rax, rax
    jz .fail

    mov [rbx + FB_PIXELS], rax
    mov [rbx + FB_ALLOC_SIZE], rcx
    mov [rbx + FB_WIDTH], r12d
    mov [rbx + FB_HEIGHT], r13d
    mov eax, r12d
    shl eax, 2
    mov [rbx + FB_STRIDE], eax
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    mov qword [rbx + FB_PIXELS], 0
    mov qword [rbx + FB_ALLOC_SIZE], 0
    mov dword [rbx + FB_WIDTH], 0
    mov dword [rbx + FB_HEIGHT], 0
    mov dword [rbx + FB_STRIDE], 0
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fb_free(rdi=fb_ptr)
; ----------------------------------------------------------------------------
fb_free:
    push rbx
    mov rbx, rdi
    mov rdi, [rbx + FB_PIXELS]
    mov rsi, [rbx + FB_ALLOC_SIZE]
    test rdi, rdi
    jz .clear_fields
    call mem_free_pages
.clear_fields:
    mov qword [rbx + FB_PIXELS], 0
    mov qword [rbx + FB_ALLOC_SIZE], 0
    mov dword [rbx + FB_WIDTH], 0
    mov dword [rbx + FB_HEIGHT], 0
    mov dword [rbx + FB_STRIDE], 0
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fb_resize(rdi=fb_ptr, rsi=width, rdx=height) -> rax (0 ok, -1 err)
; ----------------------------------------------------------------------------
fb_resize:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    mov r13d, edx
    ; If dimensions unchanged and buffer exists, nothing to do
    cmp dword [rbx + FB_WIDTH], r12d
    jne .realloc
    cmp dword [rbx + FB_HEIGHT], r13d
    jne .realloc
    cmp qword [rbx + FB_PIXELS], 0
    je .realloc
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.realloc:
    mov rdi, rbx
    call fb_free
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    call fb_init
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; fb_clear(rdi=fb_ptr, rsi=color_argb)
; SSE2 vectorized fill: 64 bytes (16 pixels) per iteration + clean tail.
; ----------------------------------------------------------------------------
fb_clear:
    mov rdx, [rdi + FB_PIXELS]
    test rdx, rdx
    jz .done
    mov ecx, [rdi + FB_WIDTH]
    mov eax, [rdi + FB_HEIGHT]
    imul rcx, rax
    test rcx, rcx
    jz .done
    movd xmm0, esi
    pshufd xmm0, xmm0, 0
    mov r8, rcx
    shr r8, 4                   ; 16-pixel (64-byte) blocks
    jz .tail4
.loop16:
    movdqu [rdx], xmm0
    movdqu [rdx + 16], xmm0
    movdqu [rdx + 32], xmm0
    movdqu [rdx + 48], xmm0
    add rdx, 64
    dec r8
    jnz .loop16
.tail4:
    and ecx, 15
    mov r8d, ecx
    shr r8d, 2                  ; 4-pixel (16-byte) blocks
    jz .tail1
.loop4:
    movdqu [rdx], xmm0
    add rdx, 16
    dec r8d
    jnz .loop4
.tail1:
    and ecx, 3
    jz .done
.loop1:
    mov [rdx], esi
    add rdx, 4
    dec ecx
    jnz .loop1
.done:
    ret

; ----------------------------------------------------------------------------
; fb_set_clip(rdi=fb, esi=x, edx=y, ecx=w, r8d=h)
; Activates viewport/box clip rect clamped to [0..FB_WIDTH, 0..FB_HEIGHT].
; Syncs clip bounds with TrueType rasterizer via ttf_set_clip.
; ----------------------------------------------------------------------------
fb_set_clip:
    test rdi, rdi
    jz .empty
    test ecx, ecx
    jle .empty
    test r8d, r8d
    jle .empty

    mov eax, esi                ; x0
    lea r9d, [esi + ecx]        ; x1
    mov r10d, edx               ; y0
    lea r11d, [edx + r8d]       ; y1

    test eax, eax
    jns .x0_ok
    xor eax, eax
.x0_ok:
    cmp r9d, [rdi + FB_WIDTH]
    jle .x1_ok
    mov r9d, [rdi + FB_WIDTH]
.x1_ok:
    test r10d, r10d
    jns .y0_ok
    xor r10d, r10d
.y0_ok:
    cmp r11d, [rdi + FB_HEIGHT]
    jle .y1_ok
    mov r11d, [rdi + FB_HEIGHT]
.y1_ok:
    cmp eax, r9d
    jge .empty
    cmp r10d, r11d
    jge .empty

    mov [rel g_fb_clip_x0], eax
    mov [rel g_fb_clip_y0], r10d
    mov [rel g_fb_clip_x1], r9d
    mov [rel g_fb_clip_y1], r11d
    mov dword [rel g_fb_clip_active], 1

    mov edi, eax
    mov esi, r10d
    mov edx, r9d
    mov ecx, r11d
    jmp ttf_set_clip

.empty:
    xor eax, eax
    mov [rel g_fb_clip_x0], eax
    mov [rel g_fb_clip_y0], eax
    mov [rel g_fb_clip_x1], eax
    mov [rel g_fb_clip_y1], eax
    mov dword [rel g_fb_clip_active], 1
    xor edi, edi
    xor esi, esi
    xor edx, edx
    xor ecx, ecx
    jmp ttf_set_clip

; ----------------------------------------------------------------------------
; fb_clear_clip(rdi=fb)
; Resets active clip rect to full framebuffer bounds.
; ----------------------------------------------------------------------------
fb_clear_clip:
    mov dword [rel g_fb_clip_active], 0
    mov dword [rel g_fb_clip_x0], 0
    mov dword [rel g_fb_clip_y0], 0
    test rdi, rdi
    jz .no_fb
    mov eax, [rdi + FB_WIDTH]
    mov [rel g_fb_clip_x1], eax
    mov eax, [rdi + FB_HEIGHT]
    mov [rel g_fb_clip_y1], eax
.no_fb:
    jmp ttf_clear_clip

; ----------------------------------------------------------------------------
; Internal: _fb_get_clip(rdi=fb) -> eax=cx0, edx=cy0, r10d=cx1, r11d=cy1
; Returns active clip bounds clamped to [0..FB_WIDTH, 0..FB_HEIGHT].
; Clobbers only eax, edx, r10d, r11d.
; ----------------------------------------------------------------------------
_fb_get_clip:
    xor eax, eax
    xor edx, edx
    mov r10d, [rdi + FB_WIDTH]
    mov r11d, [rdi + FB_HEIGHT]
    cmp dword [rel g_fb_clip_active], 0
    je .done
    cmp [rel g_fb_clip_x0], eax
    cmovg eax, [rel g_fb_clip_x0]
    cmp [rel g_fb_clip_y0], edx
    cmovg edx, [rel g_fb_clip_y0]
    cmp [rel g_fb_clip_x1], r10d
    cmovl r10d, [rel g_fb_clip_x1]
    cmp [rel g_fb_clip_y1], r11d
    cmovl r11d, [rel g_fb_clip_y1]
.done:
    ret

; ----------------------------------------------------------------------------
; fb_fill_rect_clipped(rdi=fb_ptr, rsi=x, rdx=y, rcx=w, r8=h, r9=color_argb,
;                      [rsp+8]=clip_y0, [rsp+16]=clip_y1)
; ----------------------------------------------------------------------------
fb_fill_rect_clipped:
    mov r10d, [rsp + 8]         ; clip_y0
    mov r11d, [rsp + 16]        ; clip_y1
    jmp _fb_fill_rect_core

; ----------------------------------------------------------------------------
; fb_fill_rect(rdi=fb_ptr, rsi=x, rdx=y, rcx=w, r8=h, r9=color_argb)
; Clips cleanly to active clip rect & [0..FB_WIDTH) x [0..FB_HEIGHT).
; Supports full ARGB alpha: a==0 skip, a==255 SSE2 opaque, 1..254 SSE2 blend.
; ----------------------------------------------------------------------------
fb_fill_rect:
    xor r10d, r10d              ; clip_y0 = 0
    mov r11d, [rdi + FB_HEIGHT] ; clip_y1 = FB_HEIGHT

_fb_fill_rect_core:
    ; Extract alpha = (color >> 24) & 0xFF; return immediately if transparent (0)
    mov eax, r9d
    shr eax, 24
    test eax, eax
    jz .ret_early

    ; Check pixels & positive w, h
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_early
    movsxd rsi, esi             ; x0
    movsxd rdx, edx             ; y0
    movsxd rcx, ecx             ; w
    movsxd r8, r8d              ; h
    test rcx, rcx
    jle .ret_early
    test r8, r8
    jle .ret_early

    ; Clamp clip_y0/clip_y1 to [0..FB_HEIGHT] and intersect with active clip rect
    test r10d, r10d
    jns .cy0_ok
    xor r10d, r10d
.cy0_ok:
    cmp r11d, [rdi + FB_HEIGHT]
    jle .cy1_ok
    mov r11d, [rdi + FB_HEIGHT]
.cy1_ok:

    ; Compute clip_x0 (in rbx? preserve rbx!) -> push rbx early so we have scratch
    push rbx
    xor eax, eax                ; clip_x0 = 0
    mov ebx, [rdi + FB_WIDTH]   ; clip_x1 = FB_WIDTH
    cmp dword [rel g_fb_clip_active], 0
    je .clip_done
    cmp [rel g_fb_clip_x0], eax
    cmovg eax, [rel g_fb_clip_x0]
    cmp [rel g_fb_clip_x1], ebx
    cmovl ebx, [rel g_fb_clip_x1]
    cmp [rel g_fb_clip_y0], r10d
    cmovg r10d, [rel g_fb_clip_y0]
    cmp [rel g_fb_clip_y1], r11d
    cmovl r11d, [rel g_fb_clip_y1]
.clip_done:
    cmp eax, ebx
    jge .ret_pop
    cmp r10d, r11d
    jge .ret_pop

    ; x1 = x0 + w, y1 = y0 + h
    lea rcx, [rsi + rcx]        ; x1
    add r8, rdx                 ; y1

    ; Clip X to [clip_x0..clip_x1]
    movsxd rax, eax
    cmp rsi, rax
    jge .x0_ok
    mov rsi, rax
.x0_ok:
    movsxd rax, ebx
    cmp rcx, rax
    jle .x1_ok
    mov rcx, rax
.x1_ok:
    sub rcx, rsi                ; clipped_w = x1 - x0
    jle .ret_pop

    ; Clip Y to [clip_y0..clip_y1]
    movsxd r10, r10d
    movsxd r11, r11d
    cmp rdx, r10
    jge .y0_ok
    mov rdx, r10
.y0_ok:
    cmp r8, r11
    jle .y1_ok
    mov r8, r11
.y1_ok:
    sub r8, rdx                 ; clipped_h = y1 - y0
    jle .ret_pop

    ; Setup scanline base
    ; rdi=fb, rsi=x0, rdx=y0, rcx=clipped_w, r8=clipped_h, r9d=color
    movsxd rbx, dword [rdi + FB_STRIDE]
    mov r10, rdx
    imul r10, rbx
    add r10, [rdi + FB_PIXELS]
    lea r10, [r10 + rsi * 4]    ; row_ptr
    mov r11, rcx                ; clipped_w

    ; Branch on alpha: 0xFF = blazing-fast SSE2 opaque fill, 1..254 = SSE2 alpha blend
    mov eax, r9d
    mov ecx, eax
    shr ecx, 24
    cmp ecx, 0xFF
    jne .alpha_blend_fill

    movd xmm0, eax
    pshufd xmm0, xmm0, 0
.row_loop:
    mov rdi, r10
    mov rcx, r11
    cmp rcx, 16
    jb .row_4
.px16_loop:
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm0
    movdqu [rdi + 32], xmm0
    movdqu [rdi + 48], xmm0
    add rdi, 64
    sub rcx, 16
    cmp rcx, 16
    jae .px16_loop
.row_4:
    cmp rcx, 4
    jb .row_1
.px4_loop:
    movdqu [rdi], xmm0
    add rdi, 16
    sub rcx, 4
    cmp rcx, 4
    jae .px4_loop
.row_1:
    test rcx, rcx
    jz .next_row
.px1_loop:
    mov [rdi], eax
    add rdi, 4
    dec rcx
    jnz .px1_loop
.next_row:
    add r10, rbx
    dec r8
    jnz .row_loop
    pop rbx
    ret

.alpha_blend_fill:
    ; SSE2 2-pixel + 1-pixel exact alpha blend:
    ; out = (src * a + dst * (255 - a) + 128) / 255
    pxor xmm6, xmm6
    movd xmm1, eax              ; color (B, G, R, A)
    punpcklbw xmm1, xmm6        ; [B, G, R, A, 0, 0, 0, 0]
    movd xmm3, ecx              ; alpha (1..254)
    pshuflw xmm3, xmm3, 0       ; [a, a, a, a, 0, ...]
    pmullw xmm1, xmm3           ; src * a
    mov edx, 128
    movd xmm4, edx
    pshuflw xmm4, xmm4, 0
    paddw xmm1, xmm4            ; src * a + 128
    punpcklqdq xmm1, xmm1       ; duplicate for 2 pixels

    mov edx, 255
    sub edx, ecx                ; inv_a = 255 - a
    movd xmm2, edx
    pshuflw xmm2, xmm2, 0
    punpcklqdq xmm2, xmm2       ; [inv_a x 8]

    mov edx, 0xFF000000
    movd xmm5, edx
    pshufd xmm5, xmm5, 0        ; opaque alpha mask

.ab_row_loop:
    mov rdi, r10
    mov rcx, r11
    cmp rcx, 2
    jb .ab_tail1
.ab_px2_loop:
    movq xmm0, [rdi]
    punpcklbw xmm0, xmm6
    pmullw xmm0, xmm2           ; dst * (255 - a)
    paddw xmm0, xmm1            ; + src * a + 128
    movdqa xmm3, xmm0
    psrlw xmm3, 8
    paddw xmm0, xmm3
    psrlw xmm0, 8
    packuswb xmm0, xmm6
    por xmm0, xmm5
    movq [rdi], xmm0
    add rdi, 8
    sub rcx, 2
    cmp rcx, 2
    jae .ab_px2_loop
.ab_tail1:
    test rcx, rcx
    jz .ab_next_row
    movd xmm0, [rdi]
    punpcklbw xmm0, xmm6
    pmullw xmm0, xmm2
    paddw xmm0, xmm1
    movdqa xmm3, xmm0
    psrlw xmm3, 8
    paddw xmm0, xmm3
    psrlw xmm0, 8
    packuswb xmm0, xmm6
    movd edx, xmm0
    or edx, 0xFF000000
    mov [rdi], edx
.ab_next_row:
    add r10, rbx
    dec r8
    jnz .ab_row_loop

.ret_pop:
    pop rbx
.ret_early:
    ret

; ----------------------------------------------------------------------------
; fb_draw_hline(rdi=fb_ptr, rsi=x, rdx=y, rcx=w, r8=color_argb)
; ----------------------------------------------------------------------------
fb_draw_hline:
    mov r9d, r8d                ; color
    mov r8d, 1                  ; h = 1
    jmp fb_fill_rect

; ----------------------------------------------------------------------------
; fb_draw_rect_outline(rdi=fb_ptr, rsi=x, rdx=y, rcx=w, r8=h, r9=color_argb)
; ----------------------------------------------------------------------------
fb_draw_rect_outline:
    test ecx, ecx
    jle .done
    test r8d, r8d
    jle .done
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    mov rbx, rdi                ; fb
    mov r12d, esi               ; x
    mov r13d, edx               ; y
    mov r14d, ecx               ; w
    mov r15d, r8d               ; h
    mov ebp, r9d                ; color

    ; Top edge: (x, y, w, 1)
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov ecx, r14d
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect

    ; Bottom edge: (x, y + h - 1, w, 1)
    cmp r15d, 1
    jle .out_done
    mov rdi, rbx
    mov esi, r12d
    lea edx, [r13d + r15d - 1]
    mov ecx, r14d
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect

    ; Left edge: (x, y + 1, 1, h - 2) (avoids corner double-blend for alpha!)
    cmp r15d, 2
    jle .out_done
    mov rdi, rbx
    mov esi, r12d
    lea edx, [r13d + 1]
    mov ecx, 1
    lea r8d, [r15d - 2]
    mov r9d, ebp
    call fb_fill_rect

    ; Right edge: (x + w - 1, y + 1, 1, h - 2)
    cmp r14d, 1
    jle .out_done
    mov rdi, rbx
    lea esi, [r12d + r14d - 1]
    lea edx, [r13d + 1]
    mov ecx, 1
    lea r8d, [r15d - 2]
    mov r9d, ebp
    call fb_fill_rect

.out_done:
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.done:
    ret

; ----------------------------------------------------------------------------
; fb_fill_rounded_rect(rdi=fb_ptr, rsi=x, rdx=y, rcx=w, r8=h, r9=color_argb)
; Smooth rounded rectangle with default radius = 4px.
; ----------------------------------------------------------------------------
fb_fill_rounded_rect:
    mov r10d, 4
    jmp _fb_fill_rounded_core

; ----------------------------------------------------------------------------
; fb_fill_rounded_rect_r(rdi=fb_ptr, rsi=x, rdx=y, rcx=w, r8=h, r9=color_argb,
;                        [rsp+8]=radius)
; Smooth circular rounded rectangle for arbitrary radius (clamped to min(w/2,h/2,24)).
; Exact pixel-center circle chord: dx = (2*r - isqrt(4*r^2 - (2*r - 2*i - 1)^2)) >> 1.
; ----------------------------------------------------------------------------
fb_fill_rounded_rect_r:
    mov r10d, [rsp + 8]         ; radius

_fb_fill_rounded_core:
    test ecx, ecx
    jle .done_early
    test r8d, r8d
    jle .done_early
    test r10d, r10d
    jle fb_fill_rect

    ; Clamp radius to min(w/2, h/2, 64)
    mov eax, ecx
    shr eax, 1
    cmp r10d, eax
    cmovg r10d, eax
    mov eax, r8d
    shr eax, 1
    cmp r10d, eax
    cmovg r10d, eax
    cmp r10d, 127
    jle .r_clamped
    mov r10d, 127
.r_clamped:
    test r10d, r10d
    jle fb_fill_rect

    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24                 ; 16-byte aligned

    mov rbx, rdi                ; fb
    mov r12d, esi               ; x
    mov r13d, edx               ; y
    mov r14d, ecx               ; w
    mov r15d, r8d               ; h
    mov ebp, r9d                ; color
    mov [rsp], r10d             ; r
    lea eax, [r10d + r10d]      ; 2*r
    mov [rsp + 4], eax          ; two_r
    imul eax, eax               ; 4*r*r
    mov [rsp + 8], eax          ; four_r2
    mov dword [rsp + 12], 0     ; i = 0

.corner_loop:
    mov eax, [rsp + 12]         ; i
    cmp eax, [rsp]              ; i < r
    jge .middle_band

    ; dy = 2*r - 2*i - 1
    mov edx, [rsp + 4]          ; 2*r
    lea ecx, [eax + eax + 1]    ; 2*i + 1
    sub edx, ecx                ; dy
    imul edx, edx               ; dy^2
    mov eax, [rsp + 8]          ; 4*r^2
    sub eax, edx                ; 4*r^2 - dy^2
    cvtsi2sd xmm0, eax
    sqrtsd xmm0, xmm0
    cvttsd2si eax, xmm0         ; s = isqrt(4*r^2 - dy^2)
    mov edx, [rsp + 4]          ; 2*r
    sub edx, eax                ; 2*r - s
    shr edx, 1                  ; dx
    mov [rsp + 16], edx         ; save dx

    lea ecx, [edx + edx]        ; 2*dx
    mov eax, r14d
    sub eax, ecx                ; span_w = w - 2*dx
    jle .next_corner
    mov [rsp + 20], eax         ; save span_w

    ; Top scanline: (x + dx, y + i, span_w, 1)
    mov rdi, rbx
    lea esi, [r12d + edx]
    mov edx, r13d
    add edx, [rsp + 12]
    mov ecx, eax
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect

    ; Bottom scanline: (x + dx, y + h - 1 - i, span_w, 1)
    mov rdi, rbx
    mov edx, [rsp + 16]
    lea esi, [r12d + edx]
    lea edx, [r13d + r15d - 1]
    sub edx, [rsp + 12]
    mov ecx, [rsp + 20]
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect

.next_corner:
    inc dword [rsp + 12]
    jmp .corner_loop

.middle_band:
    mov eax, [rsp + 4]          ; 2*r
    mov r8d, r15d
    sub r8d, eax                ; h - 2*r
    jle .done
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    add edx, [rsp]              ; y + r
    mov ecx, r14d
    mov r9d, ebp
    call fb_fill_rect

.done:
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.done_early:
    ret

; ----------------------------------------------------------------------------
; Internal helper: _fb_blend_px
; Alpha-blends fg (in xmm5, 4x16-bit [B,G,R,A]) onto [rdi] using 4-bit alpha
; in eax (1..14). Uses preloaded constants:
;   xmm6 = 0, xmm7 = [8,8,8,8], xmm8 = [4369,4369,4369,4369], xmm9 = [15,15,15,15]
; Exact rounded division by 15: ((fg*a + bg*(15-a) + 8) * 4369) >> 16.
; Clobbers: eax, xmm0, xmm1, xmm2.
; ----------------------------------------------------------------------------
_fb_blend_px:
    movd xmm0, [rdi]
    punpcklbw xmm0, xmm6        ; [bgB, bgG, bgR, bgA]
    movd xmm1, eax
    pshuflw xmm1, xmm1, 0       ; [a, a, a, a]
    movdqa xmm2, xmm9
    psubw xmm2, xmm1            ; [15-a, 15-a, 15-a, 15-a]
    pmullw xmm0, xmm2           ; bg * (15 - a)
    pmullw xmm1, xmm5           ; fg * a
    paddw xmm0, xmm1            ; fg*a + bg*(15-a)
    paddw xmm0, xmm7            ; + 8
    pmulhuw xmm0, xmm8          ; * 4369 >> 16 (100% exact / 15)
    packuswb xmm0, xmm6
    movd eax, xmm0
    or eax, 0xFF000000
    mov [rdi], eax
    ret

; ----------------------------------------------------------------------------
; Internal helper: _fb_plot_aa_px
; Clips x=rsi against [eff_x0..r10d) and plots/blends at [r8 + rsi*4] with
; alpha=eax (1..15) and opaque color ebp.
; ----------------------------------------------------------------------------
_fb_plot_aa_px:
    test rsi, rsi
    js .skip
    cmp dword [rel g_fb_clip_active], 0
    je .x0_ok
    cmp esi, [rel g_fb_clip_x0]
    jl .skip
.x0_ok:
    cmp esi, r10d
    jge .skip
    lea rdi, [r8 + rsi * 4]
    cmp eax, 15
    je .opaque
    jmp _fb_blend_px
.opaque:
    mov [rdi], ebp
.skip:
    ret

; ----------------------------------------------------------------------------
; Internal: _fb_byte_to_cp(edi=byte) -> eax=unicode_codepoint
; ----------------------------------------------------------------------------
_fb_byte_to_cp:
    and edi, 0xFF
    cmp edi, 0x20
    jb .sp
    cmp edi, 0x7E
    jbe .direct
    cmp edi, 0xA0
    jae .direct
    cmp edi, 0x80
    je .euro
    cmp edi, 0x95
    je .bullet
    cmp edi, 0x96
    je .ndash
    cmp edi, 0x97
    je .mdash
.sp:
    mov eax, 0x20
    ret
.direct:
    mov eax, edi
    ret
.euro:
    mov eax, 0x20AC
    ret
.bullet:
    mov eax, 0x2022
    ret
.ndash:
    mov eax, 0x2013
    ret
.mdash:
    mov eax, 0x2014
    ret

; ----------------------------------------------------------------------------
; fb_measure_text(rdi=str_ptr, rsi=str_len, rdx=flags) -> rax (width px)
; Uses TrueType when active and non-monospace; seamlessly falls back to font.asm.
; Uses real Bold TTF when loaded (avoids faux-bold inflation); shapes BiDi/Arabic.
; ----------------------------------------------------------------------------
fb_measure_text:
    test rdi, rdi
    jz .ret_zero
    test rsi, rsi
    jle .ret_zero
    test edx, LFLAG_MONO
    jnz font_measure_text

    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13d, edx
    call ttf_is_active
    test eax, eax
    jz .fallback

    test r13d, LFLAG_BOLD
    jz .style_ok
    mov edi, 1
    call ttf_set_style
.style_ok:
    mov edx, 15                 ; body/UI TrueType size
    test r13d, LFLAG_SCALE2
    jz .px_ok
    mov edx, 26                 ; H1/scaled TrueType size
.px_ok:
    mov rdi, rbx
    mov esi, r12d
    call ttf_measure_text
    push rax                    ; save measured width (stack: 3+1 pushes = 4 -> sub rsp, 8 if calling!)
    sub rsp, 8
    test r13d, LFLAG_BOLD
    jz .restore_done
    call ttf_has_bold_font
    test eax, eax
    jnz .reset_style            ; real Bold TTF loaded -> exact width, no faux bold!
    ; Bold TTF missing: add +1px synthetic bold per codepoint
    mov rdi, rbx
    mov rsi, r12
    xor ecx, ecx
.bold_cnt:
    test rsi, rsi
    jle .bold_add
    push rcx
    push rdi
    push rsi
    sub rsp, 8
    call utf8_decode_next
    add rsp, 8
    pop rsi
    pop rdi
    pop rcx
    test edx, edx
    jle .bold_add
    add rdi, rdx
    sub rsi, rdx
    inc ecx
    jmp .bold_cnt
.bold_add:
    add [rsp + 8], rcx
.reset_style:
    xor edi, edi
    call ttf_set_style
.restore_done:
    add rsp, 8
    pop rax
    pop r13
    pop r12
    pop rbx
    ret
.fallback:
    mov rdi, rbx
    mov rsi, r12
    mov edx, r13d
    pop r13
    pop r12
    pop rbx
    jmp font_measure_text
.ret_zero:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; fb_measure_text_scaled(rdi=str_ptr, rsi=str_len, rdx=flags) -> rax (width px)
; ----------------------------------------------------------------------------
fb_measure_text_scaled:
    or edx, LFLAG_SCALE2
    jmp fb_measure_text

; ----------------------------------------------------------------------------
; fb_draw_char(rdi=fb_ptr, rsi=x, rdx=y, rcx=ch, r8=fg_color, r9=flags) -> rax (advance_px)
; flags: bit0=bold, bit2=scale2, bit5=LFLAG_MONO (8x16 1-bit monospace)
; Proportional text uses TrueType (.ttf) when active, else 12x16 AA atlas.
; Honors active clip rect (fb_set_clip) in all paths!
; ----------------------------------------------------------------------------
fb_draw_char:
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_zero
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 56                 ; 6 pushes + 56 = 104 + 8 ret = 112 (16-byte aligned)

    mov rbx, rdi                ; fb_ptr
    mov [rsp], esi              ; base_x
    mov [rsp + 4], edx          ; base_y
    mov [rsp + 8], r8d          ; fg_color
    mov [rsp + 12], r9d         ; flags
    mov [rsp + 16], ecx         ; ch

    test r9d, LFLAG_MONO
    jnz .bitmap_char
    call ttf_is_active
    test eax, eax
    jz .bitmap_char

    ; TrueType proportional glyph path (accepts full 32-bit Unicode codepoints!)
    mov eax, [rsp + 16]
    cmp eax, 0xFF
    ja .ttf_cp_ready
    mov edi, eax
    call _fb_byte_to_cp
.ttf_cp_ready:
    mov r12d, eax               ; codepoint
    mov r13d, 15                ; px_size
    test dword [rsp + 12], LFLAG_SCALE2
    jz .ttf_px_ok
    mov r13d, 26
.ttf_px_ok:
    call ttf_get_style
    mov [rsp + 40], eax         ; save previous style
    test dword [rsp + 12], LFLAG_BOLD
    jz .ttf_draw_now
    mov edi, 1
    call ttf_set_style
.ttf_draw_now:
    mov rdi, rbx
    mov esi, [rsp]
    mov edx, [rsp + 4]
    mov ecx, r12d
    mov r8d, r13d
    mov r9d, [rsp + 8]
    call ttf_draw_char
    mov [rsp + 20], eax         ; adv
    test dword [rsp + 12], LFLAG_BOLD
    jz .ttf_restore
    call ttf_has_bold_font
    test eax, eax
    jnz .ttf_restore            ; real Bold TTF -> no synthetic overstrike!
    ; Subtle 1px horizontal overstrike only if Bold TTF missing
    mov rdi, rbx
    mov esi, [rsp]
    inc esi
    mov edx, [rsp + 4]
    mov ecx, r12d
    mov r8d, r13d
    mov r9d, [rsp + 8]
    call ttf_draw_char
    inc dword [rsp + 20]
.ttf_restore:
    mov edi, [rsp + 40]
    call ttf_set_style
    jmp .done

.bitmap_char:
    ; Compute advance width in [rsp + 20] (returned in rax)
    movzx edi, byte [rsp + 16]
    mov esi, [rsp + 12]
    call font_prop_advance
    mov [rsp + 20], eax         ; advance_px

    ; Load effective clip bounds into [rsp+40..52]
    mov rdi, rbx
    call _fb_get_clip
    cmp eax, r10d
    jge .done
    cmp edx, r11d
    jge .done
    mov [rsp + 40], eax         ; eff_x0
    mov [rsp + 44], edx         ; eff_y0
    mov [rsp + 48], r10d        ; eff_x1
    mov [rsp + 52], r11d        ; eff_y1

    mov esi, [rsp]              ; base_x
    mov edx, [rsp + 4]          ; base_y
    mov r9d, [rsp + 12]         ; flags

    test r9d, LFLAG_MONO
    jnz .mono_path

    ; ========================================================================
    ; Proportional 4-bit Anti-Aliased Sans-Serif Path
    ; ========================================================================
    ; Quick reject if completely outside effective clip rect
    mov eax, 13                 ; max glyph draw width (12 + 1 bold)
    mov ecx, 16                 ; glyph draw height
    test r9d, LFLAG_SCALE2
    jz .prop_vis
    mov eax, 26
    mov ecx, 32
.prop_vis:
    lea r10d, [esi + eax]
    cmp r10d, [rsp + 40]
    jle .done
    cmp esi, [rsp + 48]
    jge .done
    lea r10d, [edx + ecx]
    cmp r10d, [rsp + 44]
    jle .done
    cmp edx, [rsp + 52]
    jge .done

    ; Get 96-byte 4-bit AA glyph pointer
    movzx edi, byte [rsp + 16]
    xor esi, esi
    call font_prop_glyph
    mov r12, rax                ; glyph_row_ptr

    mov r13, [rbx + FB_PIXELS]
    movsxd r14, dword [rbx + FB_STRIDE]
    mov ebp, [rsp + 8]          ; fg_color

    ; Preload SSE2 alpha-blending constants (xmm5..xmm9)
    pxor xmm6, xmm6
    movd xmm5, ebp
    punpcklbw xmm5, xmm6        ; [fgB, fgG, fgR, fgA]
    mov eax, 8
    movd xmm7, eax
    pshuflw xmm7, xmm7, 0       ; [8, 8, 8, 8]
    mov eax, 4369
    movd xmm8, eax
    pshuflw xmm8, xmm8, 0       ; [4369, 4369, 4369, 4369]
    mov eax, 15
    movd xmm9, eax
    pshuflw xmm9, xmm9, 0       ; [15, 15, 15, 15]

    ; max_cols = 13 if bold else 12
    mov eax, 12
    test dword [rsp + 12], LFLAG_BOLD
    jz .set_cols
    mov eax, 13
.set_cols:
    mov [rsp + 24], eax         ; max_cols

    test dword [rsp + 12], LFLAG_SCALE2
    jnz .prop_scale2

    ; --- Proportional 1x rendering ---
    xor r15d, r15d              ; gy = 0..15
.prow1:
    ; Skip completely empty glyph rows (6 bytes)
    mov eax, [r12]
    movzx edx, word [r12 + 4]
    or eax, edx
    jz .pnext_row1

    movsxd rdx, dword [rsp + 4]
    add rdx, r15                ; py = base_y + gy
    cmp edx, [rsp + 44]
    jl .pnext_row1
    cmp edx, [rsp + 52]
    jge .done

    mov r8, rdx
    imul r8, r14
    add r8, r13                 ; row_ptr = pixels + py * stride

    movsxd r9, dword [rsp]      ; px = base_x
    mov r10d, [rsp + 48]        ; eff_x1
    xor ecx, ecx                ; gx = 0..max_cols-1
    xor r11d, r11d              ; prev_a = 0 (for bold)

.pcol1:
    cmp ecx, 12
    jae .pcol1_tail
    mov edx, ecx
    shr edx, 1
    movzx eax, byte [r12 + rdx]
    test ecx, 1
    jnz .pcol1_lo
    shr eax, 4
    jmp .pcol1_alpha
.pcol1_lo:
    and eax, 0x0F
    jmp .pcol1_alpha
.pcol1_tail:
    xor eax, eax
.pcol1_alpha:
    test dword [rsp + 12], LFLAG_BOLD
    jz .pcol1_nobold
    mov edx, eax                ; save raw a
    cmp eax, r11d
    cmovb eax, r11d             ; eff_a = max(a, prev_a)
    mov r11d, edx               ; prev_a = raw a
.pcol1_nobold:
    test eax, eax
    jz .pcol1_next
    cmp r9d, [rsp + 40]
    jl .pcol1_next
    cmp r9d, r10d
    jge .pnext_row1
    lea rdi, [r8 + r9 * 4]
    cmp eax, 15
    je .pcol1_opaque
    call _fb_blend_px
    jmp .pcol1_next
.pcol1_opaque:
    mov [rdi], ebp
.pcol1_next:
    inc r9
    inc ecx
    cmp ecx, [rsp + 24]
    jb .pcol1

.pnext_row1:
    add r12, 6
    inc r15
    cmp r15, 16
    jb .prow1
    jmp .done

    ; --- Proportional 2x (scale2) rendering ---
.prop_scale2:
    xor r15d, r15d              ; gy = 0..15
.prow2:
    mov eax, [r12]
    movzx edx, word [r12 + 4]
    or eax, edx
    jz .pnext_row2

    movsxd rdx, dword [rsp + 4]
    lea rdx, [rdx + r15 * 2]    ; py0 = base_y + gy*2
    mov [rsp + 32], rdx         ; save py0
    cmp edx, [rsp + 52]
    jge .done

    movsxd r9, dword [rsp]      ; px = base_x
    mov r10d, [rsp + 48]        ; eff_x1
    xor ecx, ecx                ; gx = 0..max_cols-1
    xor r11d, r11d              ; prev_a = 0

.pcol2:
    cmp ecx, 12
    jae .pcol2_tail
    mov edx, ecx
    shr edx, 1
    movzx eax, byte [r12 + rdx]
    test ecx, 1
    jnz .pcol2_lo
    shr eax, 4
    jmp .pcol2_alpha
.pcol2_lo:
    and eax, 0x0F
    jmp .pcol2_alpha
.pcol2_tail:
    xor eax, eax
.pcol2_alpha:
    test dword [rsp + 12], LFLAG_BOLD
    jz .pcol2_nobold
    mov edx, eax
    cmp eax, r11d
    cmovb eax, r11d
    mov r11d, edx
.pcol2_nobold:
    test eax, eax
    jz .pcol2_next
    mov [rsp + 28], eax         ; save eff_a

    ; Row py0
    mov rdx, [rsp + 32]
    cmp edx, [rsp + 44]
    jl .pcol2_r1
    cmp edx, [rsp + 52]
    jge .pcol2_r1
    mov r8, rdx
    imul r8, r14
    add r8, r13
    mov rsi, r9
    mov eax, [rsp + 28]
    call _fb_plot_aa_px
    lea rsi, [r9 + 1]
    mov eax, [rsp + 28]
    call _fb_plot_aa_px

.pcol2_r1:
    ; Row py0 + 1
    mov rdx, [rsp + 32]
    inc rdx
    cmp edx, [rsp + 44]
    jl .pcol2_next
    cmp edx, [rsp + 52]
    jge .pcol2_next
    mov r8, rdx
    imul r8, r14
    add r8, r13
    mov rsi, r9
    mov eax, [rsp + 28]
    call _fb_plot_aa_px
    lea rsi, [r9 + 1]
    mov eax, [rsp + 28]
    call _fb_plot_aa_px

.pcol2_next:
    add r9, 2
    inc ecx
    cmp ecx, [rsp + 24]
    jb .pcol2

.pnext_row2:
    add r12, 6
    inc r15
    cmp r15, 16
    jb .prow2
    jmp .done

    ; ========================================================================
    ; Monospace 8x16 1-bit Path (LFLAG_MONO)
    ; ========================================================================
.mono_path:
    ; Quick reject if completely outside effective clip rect
    mov eax, 8
    test r9d, LFLAG_SCALE2
    jz .chk_vis
    mov eax, 16
.chk_vis:
    lea r10d, [esi + eax]
    cmp r10d, [rsp + 40]
    jle .done
    cmp esi, [rsp + 48]
    jge .done
    lea r10d, [eax + eax]       ; char_h = 16 or 32
    add r10d, edx
    cmp r10d, [rsp + 44]
    jle .done
    cmp edx, [rsp + 52]
    jge .done

    ; Get glyph pointer
    movzx edi, byte [rsp + 16]
    call font_get_glyph
    mov r12, rax                ; glyph_ptr (16 bytes)

    mov r13, [rbx + FB_PIXELS]  ; pixels
    movsxd r14, dword [rbx + FB_STRIDE]
    mov ebp, [rsp + 8]          ; fg_color
    test dword [rsp + 12], LFLAG_SCALE2
    jnz .draw_scale2

    ; --- Normal 8x16 rendering ---
    xor r15d, r15d              ; row = 0..15
.row1:
    movzx eax, byte [r12 + r15]
    test eax, eax
    jz .next_row1
    test dword [rsp + 12], LFLAG_BOLD
    jz .no_bold1
    mov edx, eax
    shr edx, 1
    or eax, edx
.no_bold1:
    movsxd rdx, dword [rsp + 4]
    add rdx, r15                ; py = base_y + row
    cmp edx, [rsp + 44]
    jl .next_row1
    cmp edx, [rsp + 52]
    jge .done

    ; row_base = pixels + py * stride
    mov r8, rdx
    imul r8, r14
    add r8, r13

    movsxd r9, dword [rsp]      ; px = base_x
    mov r10d, [rsp + 48]        ; eff_x1
    mov ecx, 8                  ; 8 columns (bit 7 down to bit 0)
.col1:
    test al, 0x80
    jz .skip_px1
    cmp r9d, [rsp + 40]
    jl .skip_px1
    cmp r9d, r10d
    jge .next_row1
    mov [r8 + r9 * 4], ebp
.skip_px1:
    shl al, 1
    inc r9
    dec ecx
    jnz .col1
.next_row1:
    inc r15
    cmp r15, 16
    jb .row1
    jmp .done

    ; --- Scale2 16x32 rendering (each glyph bit = 2x2 block) ---
.draw_scale2:
    xor r15d, r15d              ; row = 0..15
.row2:
    movzx eax, byte [r12 + r15]
    test eax, eax
    jz .next_row2
    test dword [rsp + 12], LFLAG_BOLD
    jz .no_bold2
    mov edx, eax
    shr edx, 1
    or eax, edx
.no_bold2:
    movsxd rdx, dword [rsp + 4]
    lea rdx, [rdx + r15 * 2]    ; py0 = base_y + row*2
    mov r10d, [rsp + 48]        ; eff_x1
    mov r11d, [rsp + 52]        ; eff_y1

    movsxd r9, dword [rsp]      ; px = base_x
    mov ecx, 8
.col2:
    test al, 0x80
    jz .skip_px2
    ; Plot 2x2 at (r9, rdx), (r9+1, rdx), (r9, rdx+1), (r9+1, rdx+1)
    cmp edx, [rsp + 44]
    jl .s2_row1
    cmp edx, r11d
    jge .s2_row1
    mov r8, rdx
    imul r8, r14
    add r8, r13
    cmp r9d, [rsp + 40]
    jl .s2_r0_c1
    cmp r9d, r10d
    jge .s2_row1
    mov [r8 + r9 * 4], ebp
.s2_r0_c1:
    lea rsi, [r9 + 1]
    cmp esi, [rsp + 40]
    jl .s2_row1
    cmp esi, r10d
    jge .s2_row1
    mov [r8 + rsi * 4], ebp
.s2_row1:
    lea rdi, [rdx + 1]
    cmp edi, [rsp + 44]
    jl .skip_px2
    cmp edi, r11d
    jge .skip_px2
    mov r8, rdi
    imul r8, r14
    add r8, r13
    cmp r9d, [rsp + 40]
    jl .s2_r1_c1
    cmp r9d, r10d
    jge .skip_px2
    mov [r8 + r9 * 4], ebp
.s2_r1_c1:
    lea rsi, [r9 + 1]
    cmp esi, [rsp + 40]
    jl .skip_px2
    cmp esi, r10d
    jge .skip_px2
    mov [r8 + rsi * 4], ebp
.skip_px2:
    shl al, 1
    add r9, 2
    dec ecx
    jnz .col2
.next_row2:
    inc r15
    cmp r15, 16
    jb .row2

.done:
    mov eax, [rsp + 20]         ; return advance_px
    add rsp, 56
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ret_zero:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; fb_draw_text(rdi=fb_ptr, rsi=x, rdx=y, rcx=str_ptr, r8=str_len, r9=fg_color,
;              [rsp+8]=flags) -> rax (total_advance_px)
; flags: bit0=bold, bit1=underline, bit2=scale2, bit5=mono
; ----------------------------------------------------------------------------
fb_draw_text:
    mov eax, [rsp + 8]          ; flags (before pushes)
    test rcx, rcx
    jz .ret_zero
    test r8, r8
    jle .ret_zero

    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24                 ; 16-byte aligned

    mov rbx, rdi                ; fb_ptr
    mov [rsp], esi              ; start_x
    mov r12d, esi               ; cur_x
    mov r13d, edx               ; y
    mov r14, rcx                ; str_ptr
    mov r15, r8                 ; str_len
    mov [rsp + 4], r9d          ; fg_color
    mov [rsp + 8], eax          ; flags
    xor ebp, ebp                ; total_adv = 0

    test eax, LFLAG_MONO
    jnz .ch_loop
    call ttf_is_active
    test eax, eax
    jz .ch_loop

    ; TrueType text loop with fast-path ASCII/Latin & BiDi/Arabic shaping
    ; Scan for any byte >= 0xD6; if found, shape via ttf_shape_bidi!
    xor ecx, ecx
.bidi_scan:
    cmp rcx, r15
    jae .ttf_loop
    cmp byte [r14 + rcx], 0xD6
    jae .ttf_bidi_path
    inc rcx
    jmp .bidi_scan

.ttf_bidi_path:
    sub rsp, 2048               ; 512 u32 shaped codepoints (keeps 16-byte align!)
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    mov ecx, 512
    call ttf_shape_bidi         ; eax = num_cps
    mov r14d, eax               ; num_cps
    xor r15d, r15d              ; idx = 0
.ttf_bd_loop:
    cmp r15d, r14d
    jge .ttf_bd_done
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov ecx, [rsp + r15 * 4]
    mov r8d, [rsp + 2048 + 4]
    mov r9d, [rsp + 2048 + 8]
    call fb_draw_char
    add r12d, eax
    add ebp, eax
    inc r15d
    jmp .ttf_bd_loop
.ttf_bd_done:
    add rsp, 2048
    jmp .after_chars

.ttf_loop:
    test r15, r15
    jle .after_chars
    cmp r12d, [rbx + FB_WIDTH]
    jge .ttf_measure_tail
    mov rdi, r14
    mov rsi, r15
    call utf8_decode_next       ; eax = codepoint, edx = bytes_consumed
    test edx, edx
    jle .after_chars
    add r14, rdx
    sub r15, rdx
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov ecx, eax                ; full Unicode codepoint
    mov r8d, [rsp + 4]
    mov r9d, [rsp + 8]
    call fb_draw_char
    add r12d, eax
    add ebp, eax
    jmp .ttf_loop

.ttf_measure_tail:
    mov rdi, r14
    mov rsi, r15
    mov edx, [rsp + 8]
    call fb_measure_text
    add ebp, eax
    jmp .after_chars

.ch_loop:
    test r15, r15
    jle .after_chars

    ; If cur_x is past right edge of fb, fast-measure remaining tail & stop drawing
    cmp r12d, [rbx + FB_WIDTH]
    jge .measure_tail

    mov rdi, r14
    mov rsi, r15
    call utf8_decode_next       ; eax = cp, edx = consumed
    test edx, edx
    jle .after_chars
    add r14, rdx
    sub r15, rdx
    ; Map BMP codepoint to internal bitmap byte for 8x16/12x16 fallback
    cmp eax, 0xFF
    jbe .bm_ch_ok
    cmp eax, 0x2013
    je .bm_ndash
    cmp eax, 0x2014
    je .bm_mdash
    cmp eax, 0x2022
    je .bm_bull
    cmp eax, 0x20AC
    je .bm_euro
    mov eax, '?'
    jmp .bm_ch_ok
.bm_ndash: mov eax, 0x96
    jmp .bm_ch_ok
.bm_mdash: mov eax, 0x97
    jmp .bm_ch_ok
.bm_bull: mov eax, 0x95
    jmp .bm_ch_ok
.bm_euro: mov eax, 0x80
.bm_ch_ok:
    mov [rsp + 12], eax         ; save mapped byte
    mov edi, eax
    mov esi, [rsp + 8]
    call font_prop_advance
    mov [rsp + 16], eax         ; char_adv

    ; Skip drawing if glyph is completely left of viewport (margin for bold/scale2)
    lea ecx, [r12d + eax + 4]
    test ecx, ecx
    jle .adv_char

    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov ecx, [rsp + 12]
    mov r8d, [rsp + 4]
    mov r9d, [rsp + 8]
    call fb_draw_char

.adv_char:
    mov eax, [rsp + 16]
    add r12d, eax
    add ebp, eax
    jmp .ch_loop

.measure_tail:
    mov rdi, r14
    mov rsi, r15
    mov edx, [rsp + 8]
    call font_measure_text
    add ebp, eax

.after_chars:
    test dword [rsp + 8], LFLAG_UNDERLINE
    jz .done
    test ebp, ebp
    jle .done
    mov edx, r13d
    add edx, 14                 ; y + 14 for normal
    test dword [rsp + 8], LFLAG_SCALE2
    jz .ul_draw
    add edx, 14                 ; y + 28 for scale2
.ul_draw:
    mov rdi, rbx
    mov esi, [rsp]              ; start_x
    mov ecx, ebp                ; exact proportional/mono width
    mov r8d, [rsp + 4]          ; fg_color
    mov [rsp + 16], edx         ; save uy
    call fb_draw_hline
    test dword [rsp + 8], LFLAG_SCALE2
    jz .done
    ; Thicker 2px underline for scale2
    mov rdi, rbx
    mov esi, [rsp]
    mov edx, [rsp + 16]
    inc edx
    mov ecx, ebp
    mov r8d, [rsp + 4]
    call fb_draw_hline

.done:
    mov eax, ebp                ; return total_advance_px
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ret_zero:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; Convenience wrappers: fb_draw_text_bold, fb_draw_text_scaled, fb_draw_text_mono
; Signature: (rdi=fb, rsi=x, rdx=y, rcx=str, r8=len, r9=fg) -> rax (advance_px)
; ----------------------------------------------------------------------------
fb_draw_text_bold:
    sub rsp, 16
    mov qword [rsp], LFLAG_BOLD
    call fb_draw_text
    add rsp, 16
    ret

fb_draw_text_scaled:
    sub rsp, 16
    mov qword [rsp], LFLAG_SCALE2
    call fb_draw_text
    add rsp, 16
    ret

fb_draw_text_mono:
    sub rsp, 16
    mov qword [rsp], LFLAG_MONO
    call fb_draw_text
    add rsp, 16
    ret

; ----------------------------------------------------------------------------
; fb_blit_image_scaled(rdi=fb_ptr, rsi=dst_x, rdx=dst_y, rcx=dst_w, r8=dst_h,
;                      r9=src_pixels, [rsp+8]=src_w, [rsp+16]=src_h)
; Nearest-neighbor scaling with proper alpha blending (fast path for a==255,
; skip for a==0). Clips cleanly to framebuffer bounds.
; ----------------------------------------------------------------------------
fb_blit_image_scaled:
    mov r10d, [rsp + 8]         ; src_w
    mov r11d, [rsp + 16]        ; src_h
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_now
    test r9, r9
    jz .ret_now
    test ecx, ecx
    jle .ret_now
    test r8d, r8d
    jle .ret_now
    test r10d, r10d
    jle .ret_now
    test r11d, r11d
    jle .ret_now

    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 56

    ; Stack layout:
    ; [rsp+0]  = fb_ptr
    ; [rsp+8]  = src_pixels
    ; [rsp+16] = dst_x (i32)
    ; [rsp+20] = dst_y (i32)
    ; [rsp+24] = dst_w (i32)
    ; [rsp+28] = dst_h (i32)
    ; [rsp+32] = src_w (i32)
    ; [rsp+36] = src_h (i32)
    ; [rsp+40] = eff_x0 (i32)
    ; [rsp+44] = eff_x1 (i32)
    ; [rsp+48] = eff_y0 (i32)
    ; [rsp+52] = eff_y1 (i32)
    mov [rsp], rdi
    mov [rsp + 8], r9
    mov [rsp + 16], esi
    mov [rsp + 20], edx
    mov [rsp + 24], ecx
    mov [rsp + 28], r8d
    mov [rsp + 32], r10d
    mov [rsp + 36], r11d
    call _fb_get_clip           ; eax=cx0, edx=cy0, r10d=cx1, r11d=cy1
    cmp eax, r10d
    jge .done
    cmp edx, r11d
    jge .done
    mov [rsp + 40], eax         ; eff_x0
    mov [rsp + 44], r10d        ; eff_x1
    mov [rsp + 48], edx         ; eff_y0
    mov [rsp + 52], r11d        ; eff_y1

    xor r12d, r12d              ; dy = 0
.y_loop:
    cmp r12d, [rsp + 28]        ; dy < dst_h
    jge .done
    mov eax, [rsp + 20]
    add eax, r12d               ; py = dst_y + dy
    cmp eax, [rsp + 48]         ; py < eff_y0
    jl .next_y
    cmp eax, [rsp + 52]         ; py >= eff_y1
    jge .done

    ; dst_row = fb_pixels + py * stride
    mov rbx, [rsp]
    movsxd rdx, dword [rbx + FB_STRIDE]
    movsxd r13, eax
    imul r13, rdx
    add r13, [rbx + FB_PIXELS]  ; r13 = dst_row

    ; sy = (dy * src_h) / dst_h
    mov eax, r12d
    imul eax, [rsp + 36]
    xor edx, edx
    div dword [rsp + 28]
    ; src_row = src_pixels + sy * src_w * 4
    mov ecx, [rsp + 32]
    imul rax, rcx
    shl rax, 2
    add rax, [rsp + 8]
    mov r14, rax                ; r14 = src_row

    xor r15d, r15d              ; dx = 0
.x_loop:
    cmp r15d, [rsp + 24]        ; dx < dst_w
    jge .next_y
    mov ebx, [rsp + 16]
    add ebx, r15d               ; px = dst_x + dx
    cmp ebx, [rsp + 40]         ; px < eff_x0
    jl .next_x
    cmp ebx, [rsp + 44]         ; px >= eff_x1
    jge .next_y

    ; sx = (dx * src_w) / dst_w
    mov eax, r15d
    imul eax, [rsp + 32]
    xor edx, edx
    div dword [rsp + 24]

    mov esi, [r14 + rax * 4]    ; src_pix (B, G, R, A)
    mov ecx, esi
    shr ecx, 24                 ; alpha = 0..255
    test ecx, ecx
    jz .next_x                  ; fully transparent
    cmp ecx, 255
    je .opaque

    ; Alpha blend: out_c = (src_c * a + dst_c * (255 - a) + 127) / 255
    ; Exact div 255 for v in [0..65152]: (v + 1 + (v >> 8)) >> 8
    mov ebp, 255
    sub ebp, ecx                ; inv_a = 255 - a
    movsxd rbx, ebx
    mov edi, [r13 + rbx * 4]    ; dst_pix

    ; Blue (bits 0..7)
    mov eax, esi
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    mov r9d, eax                ; out_b

    ; Green (bits 8..15)
    mov eax, esi
    shr eax, 8
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    shr edx, 8
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    shl eax, 8
    or r9d, eax

    ; Red (bits 16..23)
    mov eax, esi
    shr eax, 16
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    shr edx, 16
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    shl eax, 16
    or r9d, eax
    or r9d, 0xFF000000

    mov [r13 + rbx * 4], r9d
    jmp .next_x

.opaque:
    movsxd rbx, ebx
    mov [r13 + rbx * 4], esi

.next_x:
    inc r15d
    jmp .x_loop

.next_y:
    inc r12d
    jmp .y_loop

.done:
    add rsp, 56
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_now:
    ret

; ----------------------------------------------------------------------------
; fb_blit_alpha_mask(rdi=fb_ptr, rsi=dst_x, rdx=dst_y, rcx=dst_w, r8=dst_h,
;                    r9=src_pixels, [rsp+8]=src_w, [rsp+16]=src_h, [rsp+24]=tint_argb)
; Composites tint_argb through the aspect-fitted (contain+center) alpha channel
; of src_pixels onto the framebuffer. Used for CSS mask-image / -webkit-mask-image.
; ----------------------------------------------------------------------------
fb_blit_alpha_mask:
    mov r10d, [rsp + 8]         ; src_w
    mov r11d, [rsp + 16]        ; src_h
    mov eax, [rsp + 24]         ; tint_argb
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_now
    test r9, r9
    jz .ret_now
    test ecx, ecx
    jle .ret_now
    test r8d, r8d
    jle .ret_now
    test r10d, r10d
    jle .ret_now
    test r11d, r11d
    jle .ret_now
    test eax, 0xFF000000
    jz .ret_now

    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 72                 ; 6 pushes + ret = 56; + 72 = 128 (16-byte aligned!)

    ; Preserve tint_argb, src_w, src_h, fb, src_pixels
    mov [rsp + 0], rdi          ; fb_ptr
    mov [rsp + 8], r9           ; src_pixels
    mov [rsp + 32], r10d        ; src_w
    mov [rsp + 36], r11d        ; src_h
    mov [rsp + 56], eax         ; tint_argb
    shr eax, 24
    mov [rsp + 60], eax         ; tint_alpha (1..255)

    ; Aspect-fit (contain + center) src_w x src_h into dst_w x dst_h
    ; Compare dst_w * src_h vs dst_h * src_w
    mov r12d, ecx               ; fit_w = dst_w
    mov r13d, r8d               ; fit_h = dst_h
    mov eax, ecx
    imul eax, r11d              ; dst_w * src_h
    mov ebx, r8d
    imul ebx, r10d              ; dst_h * src_w
    cmp eax, ebx
    je .fit_ok
    jg .fit_by_h
    ; Width-constrained: fit_h = max(1, (dst_w * src_h) / src_w)
    push rdx
    xor edx, edx
    div r10d
    pop rdx
    cmp eax, 1
    jge .fh_ok
    mov eax, 1
.fh_ok:
    mov r13d, eax
    jmp .fit_ok
.fit_by_h:
    ; Height-constrained: fit_w = max(1, (dst_h * src_w) / src_h)
    push rdx
    mov eax, ebx
    xor edx, edx
    div r11d
    pop rdx
    cmp eax, 1
    jge .fw_ok
    mov eax, 1
.fw_ok:
    mov r12d, eax
.fit_ok:
    ; Center fitted rect inside [dst_x, dst_y, dst_w, dst_h)
    mov eax, ecx
    sub eax, r12d
    sar eax, 1
    add esi, eax                ; fit_x
    mov eax, r8d
    sub eax, r13d
    sar eax, 1
    add edx, eax                ; fit_y
    mov [rsp + 16], esi         ; fit_x
    mov [rsp + 20], edx         ; fit_y
    mov [rsp + 24], r12d        ; fit_w
    mov [rsp + 28], r13d        ; fit_h

    mov rdi, [rsp + 0]
    call _fb_get_clip           ; eax=cx0, edx=cy0, r10d=cx1, r11d=cy1
    cmp eax, r10d
    jge .done
    cmp edx, r11d
    jge .done
    mov [rsp + 40], eax         ; eff_x0
    mov [rsp + 44], r10d        ; eff_x1
    mov [rsp + 48], edx         ; eff_y0
    mov [rsp + 52], r11d        ; eff_y1

    xor r12d, r12d              ; dy = 0
.my_loop:
    cmp r12d, [rsp + 28]
    jge .done
    mov eax, [rsp + 20]
    add eax, r12d               ; py = fit_y + dy
    cmp eax, [rsp + 48]
    jl .m_next_y
    cmp eax, [rsp + 52]
    jge .done

    mov rbx, [rsp + 0]
    movsxd rdx, dword [rbx + FB_STRIDE]
    movsxd r13, eax
    imul r13, rdx
    add r13, [rbx + FB_PIXELS]  ; dst_row

    mov eax, r12d
    imul eax, [rsp + 36]        ; dy * src_h
    xor edx, edx
    div dword [rsp + 28]        ; sy
    mov ecx, [rsp + 32]
    imul rax, rcx
    shl rax, 2
    add rax, [rsp + 8]
    mov r14, rax                ; src_row

    xor r15d, r15d              ; dx = 0
.mx_loop:
    cmp r15d, [rsp + 24]
    jge .m_next_y
    mov ebx, [rsp + 16]
    add ebx, r15d               ; px = fit_x + dx
    cmp ebx, [rsp + 40]
    jl .m_next_x
    cmp ebx, [rsp + 44]
    jge .m_next_y

    mov eax, r15d
    imul eax, [rsp + 32]
    xor edx, edx
    div dword [rsp + 24]        ; sx

    mov ecx, [r14 + rax * 4]
    shr ecx, 24                 ; mask_a (0..255)
    test ecx, ecx
    jz .m_next_x
    ; eff_a = (mask_a * tint_alpha + 127) / 255
    imul ecx, [rsp + 60]
    add ecx, 127
    mov eax, ecx
    shr eax, 8
    lea ecx, [ecx + eax + 1]
    shr ecx, 8
    test ecx, ecx
    jz .m_next_x

    mov esi, [rsp + 56]         ; tint_argb
    cmp ecx, 255
    je .m_opaque

    mov ebp, 255
    sub ebp, ecx                ; inv_a
    movsxd rbx, ebx
    mov edi, [r13 + rbx * 4]    ; dst_pix

    ; Blue
    mov eax, esi
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    mov r9d, eax

    ; Green
    mov eax, esi
    shr eax, 8
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    shr edx, 8
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    shl eax, 8
    or r9d, eax

    ; Red
    mov eax, esi
    shr eax, 16
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    shr edx, 16
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    shl eax, 16
    or r9d, eax
    or r9d, 0xFF000000
    mov [r13 + rbx * 4], r9d
    jmp .m_next_x

.m_opaque:
    movsxd rbx, ebx
    or esi, 0xFF000000
    mov [r13 + rbx * 4], esi

.m_next_x:
    inc r15d
    jmp .mx_loop

.m_next_y:
    inc r12d
    jmp .my_loop

.done:
    add rsp, 72
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_now:
    ret

; ----------------------------------------------------------------------------
; fb_blit_image_tiled(rdi=fb_ptr, rsi=dst_x, rdx=dst_y, rcx=dst_w, r8=dst_h,
;                     r9=src_pixels, [rsp+8]=src_w, [rsp+16]=src_h,
;                     [rsp+24]=origin_x, [rsp+32]=origin_y, [rsp+40]=flags,
;                     [rsp+48]=clip_y0, [rsp+56]=clip_y1)
; Tiles (or draws no-repeat if flags&1) src_pixels over [dst_x..dst_x+dst_w) x
; [dst_y..dst_y+dst_h) aligned to (origin_x, origin_y), clipped to [clip_y0..clip_y1).
; Proper alpha blending (skip a==0, direct store a==255).
; ----------------------------------------------------------------------------
fb_blit_image_tiled:
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_now
    test r9, r9
    jz .ret_now
    test ecx, ecx
    jle .ret_now
    test r8d, r8d
    jle .ret_now
    mov r10d, [rsp + 8]         ; src_w
    mov r11d, [rsp + 16]        ; src_h
    test r10d, r10d
    jle .ret_now
    test r11d, r11d
    jle .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64

    ; Args relative to rbp:
    ; [rbp+16] = src_w, [rbp+24] = src_h, [rbp+32] = origin_x, [rbp+40] = origin_y
    ; [rbp+48] = flags (bit0 = no_repeat), [rbp+56] = clip_y0, [rbp+64] = clip_y1
    ; Locals:
    ; [rsp+0]  = fb_ptr
    ; [rsp+8]  = src_pixels
    ; [rsp+16] = x0 (clipped)
    ; [rsp+20] = x1 (clipped)
    ; [rsp+24] = y0 (clipped)
    ; [rsp+28] = y1 (clipped)
    ; [rsp+32] = src_w
    ; [rsp+36] = src_h
    ; [rsp+40] = origin_x
    ; [rsp+44] = origin_y
    ; [rsp+48] = flags
    mov [rsp + 0], rdi
    mov [rsp + 8], r9
    mov [rsp + 32], r10d
    mov [rsp + 36], r11d
    mov eax, [rbp + 32]
    mov [rsp + 40], eax
    mov eax, [rbp + 40]
    mov [rsp + 44], eax
    mov eax, [rbp + 48]
    mov [rsp + 48], eax

    ; Clip X to active clip rect & [0..FB_WIDTH]
    lea eax, [esi + ecx]        ; x1
    xor r10d, r10d
    mov r11d, [rdi + FB_WIDTH]
    cmp dword [rel g_fb_clip_active], 0
    je .tx_c_ok
    cmp [rel g_fb_clip_x0], r10d
    cmovg r10d, [rel g_fb_clip_x0]
    cmp [rel g_fb_clip_x1], r11d
    cmovl r11d, [rel g_fb_clip_x1]
.tx_c_ok:
    cmp esi, r10d
    jge .tx0_ok
    mov esi, r10d
.tx0_ok:
    cmp eax, r11d
    jle .tx1_ok
    mov eax, r11d
.tx1_ok:
    cmp esi, eax
    jge .tdone
    mov [rsp + 16], esi
    mov [rsp + 20], eax

    ; Clip Y to [max(0, clip_y0) .. min(FB_HEIGHT, clip_y1)] intersected with active clip
    mov r10d, [rbp + 56]
    test r10d, r10d
    jns .tc0_ok
    xor r10d, r10d
.tc0_ok:
    mov r11d, [rbp + 64]
    cmp r11d, [rdi + FB_HEIGHT]
    jle .tc1_ok
    mov r11d, [rdi + FB_HEIGHT]
.tc1_ok:
    cmp dword [rel g_fb_clip_active], 0
    je .ty_c_ok
    cmp [rel g_fb_clip_y0], r10d
    cmovg r10d, [rel g_fb_clip_y0]
    cmp [rel g_fb_clip_y1], r11d
    cmovl r11d, [rel g_fb_clip_y1]
.ty_c_ok:
    lea eax, [edx + r8d]        ; y1
    cmp edx, r10d
    jge .ty0_ok
    mov edx, r10d
.ty0_ok:
    cmp eax, r11d
    jle .ty1_ok
    mov eax, r11d
.ty1_ok:
    cmp edx, eax
    jge .tdone
    mov [rsp + 24], edx
    mov [rsp + 28], eax

    ; Loop py from y0 to y1 - 1
    mov r12d, [rsp + 24]        ; py
.ty_loop:
    cmp r12d, [rsp + 28]
    jge .tdone

    ; sy = py - origin_y
    mov eax, r12d
    sub eax, [rsp + 44]
    test dword [rsp + 48], 1    ; no_repeat?
    jz .ty_mod
    test eax, eax
    js .tnext_y
    cmp eax, [rsp + 36]
    jge .tnext_y
    jmp .ty_got_sy
.ty_mod:
    cdq
    idiv dword [rsp + 36]       ; edx = sy % src_h (may be negative)
    test edx, edx
    jns .ty_mod_ok
    add edx, [rsp + 36]
.ty_mod_ok:
    mov eax, edx
.ty_got_sy:
    ; src_row = src_pixels + sy * src_w * 4
    mov ecx, [rsp + 32]
    imul rax, rcx
    shl rax, 2
    add rax, [rsp + 8]
    mov r14, rax

    ; dst_row = fb_pixels + py * stride
    mov rbx, [rsp + 0]
    movsxd rdx, dword [rbx + FB_STRIDE]
    movsxd r13, r12d
    imul r13, rdx
    add r13, [rbx + FB_PIXELS]

    mov r15d, [rsp + 16]        ; px
.tx_loop:
    cmp r15d, [rsp + 20]
    jge .tnext_y

    mov eax, r15d
    sub eax, [rsp + 40]
    test dword [rsp + 48], 1    ; no_repeat?
    jz .tx_mod
    test eax, eax
    js .tnext_x
    cmp eax, [rsp + 32]
    jge .tnext_x
    jmp .tx_got_sx
.tx_mod:
    cdq
    idiv dword [rsp + 32]
    test edx, edx
    jns .tx_mod_ok
    add edx, [rsp + 32]
.tx_mod_ok:
    mov eax, edx
.tx_got_sx:
    mov esi, [r14 + rax * 4]
    mov ecx, esi
    shr ecx, 24
    test ecx, ecx
    jz .tnext_x
    cmp ecx, 255
    je .topaque

    ; Alpha blend onto [r13 + r15 * 4]
    mov ebx, 255
    sub ebx, ecx
    movsxd rdx, r15d
    mov edi, [r13 + rdx * 4]

    mov eax, esi
    and eax, 0xFF
    imul eax, ecx
    mov r8d, edi
    and r8d, 0xFF
    imul r8d, ebx
    add eax, r8d
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    mov r9d, eax

    mov eax, esi
    shr eax, 8
    and eax, 0xFF
    imul eax, ecx
    mov r8d, edi
    shr r8d, 8
    and r8d, 0xFF
    imul r8d, ebx
    add eax, r8d
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    shl eax, 8
    or r9d, eax

    mov eax, esi
    shr eax, 16
    and eax, 0xFF
    imul eax, ecx
    mov r8d, edi
    shr r8d, 16
    and r8d, 0xFF
    imul r8d, ebx
    add eax, r8d
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    shl eax, 16
    or r9d, eax
    or r9d, 0xFF000000
    mov [r13 + rdx * 4], r9d
    jmp .tnext_x

.topaque:
    movsxd rdx, r15d
    mov [r13 + rdx * 4], esi

.tnext_x:
    inc r15d
    jmp .tx_loop

.tnext_y:
    inc r12d
    jmp .ty_loop

.tdone:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ============================================================================
; Phase 7 (v0.7.0) Modern CSS4 Paint Primitives
; ============================================================================

; ----------------------------------------------------------------------------
; Internal: _fb_sin_cos_q14(edi=angle_deg) -> eax=sin_q14, edx=cos_q14
; Exact Q14 fixed-point (-16384..+16384) sin and cos for any integer degree.
; ----------------------------------------------------------------------------
_fb_sin_cos_q14:
    mov eax, edi
    cdq
    mov ecx, 360
    idiv ecx                    ; edx = angle % 360 (-359..359)
    test edx, edx
    jns .pos
    add edx, 360
.pos:
    lea r8, [rel fb_sin_q14]
    cmp edx, 90
    ja .q2
    ; Quadrant 1: 0..90 -> sin = tbl[a], cos = tbl[90-a]
    movzx eax, word [r8 + rdx * 2]
    mov ecx, 90
    sub ecx, edx
    movzx edx, word [r8 + rcx * 2]
    ret
.q2:
    cmp edx, 180
    ja .q3
    ; Quadrant 2: 91..180 -> sin = tbl[180-a], cos = -tbl[a-90]
    mov ecx, 180
    sub ecx, edx
    movzx eax, word [r8 + rcx * 2]
    sub edx, 90
    movzx edx, word [r8 + rdx * 2]
    neg edx
    ret
.q3:
    cmp edx, 270
    ja .q4
    ; Quadrant 3: 181..270 -> sin = -tbl[a-180], cos = -tbl[270-a]
    mov ecx, edx
    sub ecx, 180
    movzx eax, word [r8 + rcx * 2]
    neg eax
    mov ecx, 270
    sub ecx, edx
    movzx edx, word [r8 + rcx * 2]
    neg edx
    ret
.q4:
    ; Quadrant 4: 271..359 -> sin = -tbl[360-a], cos = tbl[a-270]
    mov ecx, 360
    sub ecx, edx
    movzx eax, word [r8 + rcx * 2]
    neg eax
    sub edx, 270
    movzx edx, word [r8 + rdx * 2]
    ret

; ----------------------------------------------------------------------------
; Internal: _fb_round_inset(edi=ly, esi=h, edx=r) -> eax (horizontal inset dx)
; Computes circular corner chord inset for local row ly in [0..h-1].
; ----------------------------------------------------------------------------
_fb_round_inset:
    test edx, edx
    jle .zero
    mov ecx, edi
    cmp ecx, edx
    jl .in_corner
    mov ecx, esi
    dec ecx
    sub ecx, edi                ; h - 1 - ly
    cmp ecx, edx
    jge .zero
    test ecx, ecx
    js .zero
.in_corner:
    lea eax, [edx + edx]        ; two_r = 2*r
    mov edi, eax
    imul edi, edi               ; 4*r^2
    lea ecx, [ecx + ecx + 1]    ; 2*i + 1
    mov edx, eax
    sub edx, ecx                ; dy = 2*r - (2*i + 1)
    imul edx, edx               ; dy^2
    sub edi, edx                ; 4*r^2 - dy^2
    test edi, edi
    jle .full_r
    cvtsi2sd xmm0, edi
    sqrtsd xmm0, xmm0
    cvttsd2si ecx, xmm0         ; s = isqrt(4*r^2 - dy^2)
    sub eax, ecx                ; 2*r - s
    shr eax, 1                  ; dx
    ret
.full_r:
    shr eax, 1
    ret
.zero:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; fb_fill_linear_gradient(rdi=fb, esi=x, edx=y, ecx=w, r8d=h, r9d=col1,
;                         [rsp+8]=col2, [rsp+16]=angle_deg, [rsp+24]=radius)
; Smooth 2-stop CSS linear-gradient supporting 0/90/180/270 and arbitrary
; angles via Q14 sin/cos, rounded-corner clipping, active clip rect, and
; true ARGB alpha interpolation & blending.
; ----------------------------------------------------------------------------
fb_fill_linear_gradient:
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_now
    test ecx, ecx
    jle .ret_now
    test r8d, r8d
    jle .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120                ; 6 pushes + ret = 56; + 120 = 176 (16-byte aligned)

    ; Args via rbp:
    ; [rbp+16] = col2, [rbp+24] = angle_deg, [rbp+32] = radius
    ; Locals on stack:
    ; [rsp+0]  = fb_ptr
    ; [rsp+8]  = bx (i32)
    ; [rsp+12] = by (i32)
    ; [rsp+16] = bw (i32)
    ; [rsp+20] = bh (i32)
    ; [rsp+24] = radius (clamped i32)
    ; [rsp+28] = cx0 (i32)
    ; [rsp+32] = cy0 (i32)
    ; [rsp+36] = cx1 (i32)
    ; [rsp+40] = cy1 (i32)
    ; [rsp+44] = y_start (i32)
    ; [rsp+48] = y_end (i32)
    ; [rsp+56] = ux (double)
    ; [rsp+64] = uy (double)
    ; [rsp+72] = inv_L (double = 1.0 / L)
    ; [rsp+80] = bx_c (double)
    ; [rsp+88] = by_c (double)
    ; [rsp+96] = dt_dx_fp (i64, 16.16 fixed point)
    mov [rsp + 0], rdi
    mov [rsp + 8], esi
    mov [rsp + 12], edx
    mov [rsp + 16], ecx
    mov [rsp + 20], r8d

    ; Clamp radius to [0 .. min(w/2, h/2, 64)]
    mov eax, [rbp + 32]
    test eax, eax
    jns .r_nonneg
    xor eax, eax
.r_nonneg:
    mov r10d, ecx
    shr r10d, 1
    cmp eax, r10d
    cmovg eax, r10d
    mov r10d, r8d
    shr r10d, 1
    cmp eax, r10d
    cmovg eax, r10d
    cmp eax, 64
    jle .r_ok
    mov eax, 64
.r_ok:
    mov [rsp + 24], eax

    ; Effective clip rect
    call _fb_get_clip           ; eax=cx0, edx=cy0, r10d=cx1, r11d=cy1
    cmp eax, r10d
    jge .done
    cmp edx, r11d
    jge .done
    mov [rsp + 28], eax
    mov [rsp + 32], edx
    mov [rsp + 36], r10d
    mov [rsp + 40], r11d

    ; Quick X reject
    mov ecx, [rsp + 8]
    cmp ecx, r10d
    jge .done
    add ecx, [rsp + 16]
    cmp ecx, eax
    jle .done

    ; Clipped Y span [y_start .. y_end)
    mov ecx, [rsp + 12]         ; by
    cmp ecx, edx
    cmovl ecx, edx
    mov r8d, [rsp + 12]
    add r8d, [rsp + 20]         ; by + bh
    cmp r8d, r11d
    cmovg r8d, r11d
    cmp ecx, r8d
    jge .done
    mov [rsp + 44], ecx         ; y_start
    mov [rsp + 48], r8d         ; y_end

    ; Compute gradient direction (ux, uy) = (sin(a), -cos(a)) in Q14 -> double
    mov edi, [rbp + 24]         ; angle_deg
    call _fb_sin_cos_q14        ; eax = sin_q14, edx = cos_q14
    neg edx                     ; uy = -cos_q14
    cvtsi2sd xmm0, eax          ; ux
    cvtsi2sd xmm1, edx          ; uy
    movsd [rsp + 56], xmm0
    movsd [rsp + 64], xmm1

    ; Gradient line length L = |ux| * bw + |uy| * bh
    mov ecx, eax
    test ecx, ecx
    jns .ux_abs
    neg ecx
.ux_abs:
    mov r8d, edx
    test r8d, r8d
    jns .uy_abs
    neg r8d
.uy_abs:
    cvtsi2sd xmm2, ecx
    cvtsi2sd xmm3, dword [rsp + 16]
    mulsd xmm2, xmm3            ; |ux| * bw
    cvtsi2sd xmm3, r8d
    cvtsi2sd xmm4, dword [rsp + 20]
    mulsd xmm3, xmm4            ; |uy| * bh
    addsd xmm2, xmm3            ; L
    movsd xmm4, [rel fb_dbl_one]
    maxsd xmm2, xmm4
    divsd xmm4, xmm2            ; inv_L = 1.0 / L
    movsd [rsp + 72], xmm4

    ; Box center (bx_c, by_c)
    cvtsi2sd xmm2, dword [rsp + 8]
    cvtsi2sd xmm3, dword [rsp + 16]
    mulsd xmm3, [rel fb_dbl_half]
    addsd xmm2, xmm3
    movsd [rsp + 80], xmm2      ; bx_c
    cvtsi2sd xmm2, dword [rsp + 12]
    cvtsi2sd xmm3, dword [rsp + 20]
    mulsd xmm3, [rel fb_dbl_half]
    addsd xmm2, xmm3
    movsd [rsp + 88], xmm2      ; by_c

    ; dt_dx_fp = (int64)(ux * inv_L * 65536.0)
    mulsd xmm0, xmm4
    mulsd xmm0, [rel fb_dbl_65536]
    cvttsd2si rax, xmm0
    mov [rsp + 96], rax

    ; Preload SSE2 color interpolation & blend constants (xmm6, xmm10..xmm14)
    pxor xmm6, xmm6
    movd xmm10, r9d
    punpcklbw xmm10, xmm6       ; col1 [B1, G1, R1, A1]
    mov eax, [rbp + 16]
    movd xmm11, eax
    punpcklbw xmm11, xmm6       ; col2 [B2, G2, R2, A2]
    mov eax, 256
    movd xmm12, eax
    pshuflw xmm12, xmm12, 0     ; [256, 256, 256, 256]
    mov eax, 128
    movd xmm13, eax
    pshuflw xmm13, xmm13, 0     ; [128, 128, 128, 128]
    mov eax, 255
    movd xmm14, eax
    pshuflw xmm14, xmm14, 0     ; [255, 255, 255, 255]

    mov r12d, [rsp + 44]        ; py = y_start
.row_loop:
    cmp r12d, [rsp + 48]
    jge .done

    ; Rounded corner inset for ly = py - by
    mov edi, r12d
    sub edi, [rsp + 12]
    mov esi, [rsp + 20]
    mov edx, [rsp + 24]
    call _fb_round_inset        ; eax = dx

    mov r14d, [rsp + 8]         ; bx
    add r14d, eax               ; bx + dx
    cmp r14d, [rsp + 28]        ; max with cx0
    cmovl r14d, [rsp + 28]

    mov r15d, [rsp + 8]
    add r15d, [rsp + 16]
    sub r15d, eax               ; bx + bw - dx
    cmp r15d, [rsp + 36]        ; min with cx1
    cmovg r15d, [rsp + 36]

    cmp r14d, r15d
    jge .next_row

    ; dst_row = fb_pixels + py * stride
    mov rbx, [rsp + 0]
    movsxd rdx, dword [rbx + FB_STRIDE]
    movsxd r13, r12d
    imul r13, rdx
    add r13, [rbx + FB_PIXELS]

    ; Starting t_fp at (rx0, py):
    ; t = 0.5 + ((rx0 + 0.5 - bx_c)*ux + (py + 0.5 - by_c)*uy) * inv_L
    cvtsi2sd xmm0, r14d
    addsd xmm0, [rel fb_dbl_half]
    subsd xmm0, [rsp + 80]
    mulsd xmm0, [rsp + 56]
    cvtsi2sd xmm1, r12d
    addsd xmm1, [rel fb_dbl_half]
    subsd xmm1, [rsp + 88]
    mulsd xmm1, [rsp + 64]
    addsd xmm0, xmm1
    mulsd xmm0, [rsp + 72]
    addsd xmm0, [rel fb_dbl_half]
    mulsd xmm0, [rel fb_dbl_65536]
    cvttsd2si r8, xmm0          ; r8 = t_cur (16.16 fixed point)
    mov r9, [rsp + 96]          ; r9 = dt_dx_fp

    movsxd rbx, r14d            ; px
    movsxd r10, r15d            ; rx1
.px_loop:
    cmp rbx, r10
    jge .next_row

    ; t256 = clamp(t_cur >> 8, 0, 256)
    mov rax, r8
    sar rax, 8
    test rax, rax
    jns .t_hi
    xor eax, eax
.t_hi:
    cmp eax, 256
    jle .t_ok
    mov eax, 256
.t_ok:
    ; SSE2 ARGB lerp: (col1*(256-t) + col2*t) >> 8
    movd xmm0, eax
    pshuflw xmm0, xmm0, 0
    movdqa xmm1, xmm12
    psubw xmm1, xmm0
    pmullw xmm0, xmm11
    pmullw xmm1, xmm10
    paddw xmm0, xmm1
    psrlw xmm0, 8
    packuswb xmm0, xmm6
    movd ecx, xmm0              ; interpolated ARGB
    mov edx, ecx
    shr edx, 24                 ; alpha (0..255)
    test edx, edx
    jz .px_next
    cmp edx, 255
    je .px_store

    ; Alpha blend interpolated color onto [r13 + rbx * 4]
    movd xmm0, ecx
    punpcklbw xmm0, xmm6
    movd xmm1, [r13 + rbx * 4]
    punpcklbw xmm1, xmm6
    movd xmm2, edx
    pshuflw xmm2, xmm2, 0
    movdqa xmm3, xmm14
    psubw xmm3, xmm2
    pmullw xmm0, xmm2
    pmullw xmm1, xmm3
    paddw xmm0, xmm1
    paddw xmm0, xmm13
    movdqa xmm2, xmm0
    psrlw xmm2, 8
    paddw xmm0, xmm2
    psrlw xmm0, 8
    packuswb xmm0, xmm6
    movd ecx, xmm0
    or ecx, 0xFF000000

.px_store:
    mov [r13 + rbx * 4], ecx
.px_next:
    add r8, r9
    inc rbx
    jmp .px_loop

.next_row:
    inc r12d
    jmp .row_loop

.done:
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ----------------------------------------------------------------------------
; fb_fill_radial_gradient(rdi=fb, esi=x, edx=y, ecx=w, r8d=h, r9d=col1,
;                         [rsp+8]=col2, [rsp+16]=radius)
; Smooth elliptical radial gradient from center (col1) to edge (col2) with
; rounded-corner clipping, active clip rect, and full ARGB alpha blending.
; ----------------------------------------------------------------------------
fb_fill_radial_gradient:
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_now
    test ecx, ecx
    jle .ret_now
    test r8d, r8d
    jle .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120                ; 6 pushes + ret = 56; + 120 = 176 (16-byte aligned)

    ; Args via rbp: [rbp+16] = col2, [rbp+24] = radius
    ; Locals:
    ; [rsp+0]  = fb_ptr
    ; [rsp+8]  = bx, [rsp+12] = by, [rsp+16] = bw, [rsp+20] = bh
    ; [rsp+24] = radius (clamped)
    ; [rsp+28] = cx0, [rsp+32] = cy0, [rsp+36] = cx1, [rsp+40] = cy1
    ; [rsp+44] = y_start, [rsp+48] = y_end
    ; [rsp+56] = bx_c (double), [rsp+64] = by_c (double)
    ; [rsp+72] = inv_rx (double), [rsp+80] = inv_ry (double)
    mov [rsp + 0], rdi
    mov [rsp + 8], esi
    mov [rsp + 12], edx
    mov [rsp + 16], ecx
    mov [rsp + 20], r8d

    mov eax, [rbp + 24]
    test eax, eax
    jns .r_nonneg
    xor eax, eax
.r_nonneg:
    mov r10d, ecx
    shr r10d, 1
    cmp eax, r10d
    cmovg eax, r10d
    mov r10d, r8d
    shr r10d, 1
    cmp eax, r10d
    cmovg eax, r10d
    cmp eax, 64
    jle .r_ok
    mov eax, 64
.r_ok:
    mov [rsp + 24], eax

    call _fb_get_clip
    cmp eax, r10d
    jge .done
    cmp edx, r11d
    jge .done
    mov [rsp + 28], eax
    mov [rsp + 32], edx
    mov [rsp + 36], r10d
    mov [rsp + 40], r11d

    mov ecx, [rsp + 8]
    cmp ecx, r10d
    jge .done
    add ecx, [rsp + 16]
    cmp ecx, eax
    jle .done

    mov ecx, [rsp + 12]
    cmp ecx, edx
    cmovl ecx, edx
    mov r8d, [rsp + 12]
    add r8d, [rsp + 20]
    cmp r8d, r11d
    cmovg r8d, r11d
    cmp ecx, r8d
    jge .done
    mov [rsp + 44], ecx
    mov [rsp + 48], r8d

    ; Center and inverse semi-axes
    cvtsi2sd xmm0, dword [rsp + 8]
    cvtsi2sd xmm1, dword [rsp + 16]
    movsd xmm2, xmm1
    mulsd xmm2, [rel fb_dbl_half]
    addsd xmm0, xmm2
    movsd [rsp + 56], xmm0      ; bx_c
    movsd xmm3, [rel fb_dbl_one]
    addsd xmm3, xmm3            ; 2.0
    divsd xmm3, xmm1            ; inv_rx = 2.0 / bw
    movsd [rsp + 72], xmm3

    cvtsi2sd xmm0, dword [rsp + 12]
    cvtsi2sd xmm1, dword [rsp + 20]
    movsd xmm2, xmm1
    mulsd xmm2, [rel fb_dbl_half]
    addsd xmm0, xmm2
    movsd [rsp + 64], xmm0      ; by_c
    movsd xmm3, [rel fb_dbl_one]
    addsd xmm3, xmm3            ; 2.0
    divsd xmm3, xmm1            ; inv_ry = 2.0 / bh
    movsd [rsp + 80], xmm3

    ; Preload SSE2 color interpolation & blend constants
    pxor xmm6, xmm6
    movd xmm10, r9d
    punpcklbw xmm10, xmm6       ; col1
    mov eax, [rbp + 16]
    movd xmm11, eax
    punpcklbw xmm11, xmm6       ; col2
    mov eax, 256
    movd xmm12, eax
    pshuflw xmm12, xmm12, 0
    mov eax, 128
    movd xmm13, eax
    pshuflw xmm13, xmm13, 0
    mov eax, 255
    movd xmm14, eax
    pshuflw xmm14, xmm14, 0
    movsd xmm15, [rel fb_dbl_256]

    mov r12d, [rsp + 44]        ; py
.row_loop:
    cmp r12d, [rsp + 48]
    jge .done

    mov edi, r12d
    sub edi, [rsp + 12]
    mov esi, [rsp + 20]
    mov edx, [rsp + 24]
    call _fb_round_inset

    mov r14d, [rsp + 8]
    add r14d, eax
    cmp r14d, [rsp + 28]
    cmovl r14d, [rsp + 28]

    mov r15d, [rsp + 8]
    add r15d, [rsp + 16]
    sub r15d, eax
    cmp r15d, [rsp + 36]
    cmovg r15d, [rsp + 36]

    cmp r14d, r15d
    jge .next_row

    mov rbx, [rsp + 0]
    movsxd rdx, dword [rbx + FB_STRIDE]
    movsxd r13, r12d
    imul r13, rdx
    add r13, [rbx + FB_PIXELS]

    ; ny2 = ((py + 0.5 - by_c) * inv_ry)^2  (in xmm8)
    cvtsi2sd xmm8, r12d
    addsd xmm8, [rel fb_dbl_half]
    subsd xmm8, [rsp + 64]
    mulsd xmm8, [rsp + 80]
    mulsd xmm8, xmm8

    ; nx = (rx0 + 0.5 - bx_c) * inv_rx  (in xmm7), inv_rx in xmm9
    cvtsi2sd xmm7, r14d
    addsd xmm7, [rel fb_dbl_half]
    subsd xmm7, [rsp + 56]
    movsd xmm9, [rsp + 72]
    mulsd xmm7, xmm9

    movsxd rbx, r14d            ; px
    movsxd r10, r15d            ; rx1
.px_loop:
    cmp rbx, r10
    jge .next_row

    ; dist = sqrt(nx*nx + ny2)
    movsd xmm4, xmm7
    mulsd xmm4, xmm4
    addsd xmm4, xmm8
    sqrtsd xmm4, xmm4
    minsd xmm4, [rel fb_dbl_one]
    mulsd xmm4, xmm15           ; dist * 256.0
    addsd xmm4, [rel fb_dbl_half]
    cvttsd2si eax, xmm4
    test eax, eax
    jns .t_hi
    xor eax, eax
.t_hi:
    cmp eax, 256
    jle .t_ok
    mov eax, 256
.t_ok:
    movd xmm0, eax
    pshuflw xmm0, xmm0, 0
    movdqa xmm1, xmm12
    psubw xmm1, xmm0
    pmullw xmm0, xmm11
    pmullw xmm1, xmm10
    paddw xmm0, xmm1
    psrlw xmm0, 8
    packuswb xmm0, xmm6
    movd ecx, xmm0
    mov edx, ecx
    shr edx, 24
    test edx, edx
    jz .px_next
    cmp edx, 255
    je .px_store

    movd xmm0, ecx
    punpcklbw xmm0, xmm6
    movd xmm1, [r13 + rbx * 4]
    punpcklbw xmm1, xmm6
    movd xmm2, edx
    pshuflw xmm2, xmm2, 0
    movdqa xmm3, xmm14
    psubw xmm3, xmm2
    pmullw xmm0, xmm2
    pmullw xmm1, xmm3
    paddw xmm0, xmm1
    paddw xmm0, xmm13
    movdqa xmm2, xmm0
    psrlw xmm2, 8
    paddw xmm0, xmm2
    psrlw xmm0, 8
    packuswb xmm0, xmm6
    movd ecx, xmm0
    or ecx, 0xFF000000

.px_store:
    mov [r13 + rbx * 4], ecx
.px_next:
    addsd xmm7, xmm9
    inc rbx
    jmp .px_loop

.next_row:
    inc r12d
    jmp .row_loop

.done:
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ----------------------------------------------------------------------------
; Internal: _fb_fill_rounded_rect_excl(rdi=fb, esi=rx, edx=ry, ecx=rw, r8d=rh,
;   r9d=col, [rsp+8]=r, [rsp+16]=ex, [rsp+24]=ey, [rsp+32]=ew, [rsp+40]=eh, [rsp+48]=er)
; Paints rounded rect [rx,ry,rw,rh] (radius r) EXCEPT pixels inside the
; rounded exclusion box [ex,ey,ew,eh] (radius er). Used for both exterior
; CSS box-shadow (clips interior border-box) and inset CSS box-shadow rings!
; ----------------------------------------------------------------------------
_fb_fill_rounded_rect_excl:
    test ecx, ecx
    jle .excl_ret
    test r8d, r8d
    jle .excl_ret
    test r9d, 0xFF000000
    jz .excl_ret

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; 6 pushes + ret = 56; + 72 = 128 (16-byte aligned)

    ; [rbp+16]=r, [rbp+24]=ex, [rbp+32]=ey, [rbp+40]=ew, [rbp+48]=eh, [rbp+56]=er
    mov [rsp + 0], rdi          ; fb
    mov [rsp + 8], esi          ; rx
    mov [rsp + 12], edx         ; ry
    mov [rsp + 16], ecx         ; rw
    mov [rsp + 20], r8d         ; rh
    mov [rsp + 24], r9d         ; col

    ; Clamp outer r to min(rw/2, rh/2)
    mov eax, [rbp + 16]
    test eax, eax
    jns .or_nn
    xor eax, eax
.or_nn:
    mov ebx, ecx
    shr ebx, 1
    cmp eax, ebx
    cmovg eax, ebx
    mov ebx, r8d
    shr ebx, 1
    cmp eax, ebx
    cmovg eax, ebx
    mov [rsp + 28], eax         ; outer_r

    ; Clamp inner er to min(ew/2, eh/2) if ew>0 && eh>0
    mov eax, [rbp + 56]
    test eax, eax
    jns .ir_nn
    xor eax, eax
.ir_nn:
    mov ebx, [rbp + 40]         ; ew
    test ebx, ebx
    jle .ir_zero
    shr ebx, 1
    cmp eax, ebx
    cmovg eax, ebx
    mov ebx, [rbp + 48]         ; eh
    test ebx, ebx
    jle .ir_zero
    shr ebx, 1
    cmp eax, ebx
    cmovg eax, ebx
    jmp .ir_set
.ir_zero:
    xor eax, eax
.ir_set:
    mov [rsp + 32], eax         ; inner_r

    ; Active vertical clip bounds to avoid scanning off-screen rows
    mov rdi, [rsp + 0]
    call _fb_get_clip           ; eax=cx0, edx=cy0, r10d=cx1, r11d=cy1
    cmp eax, r10d
    jge .excl_done
    cmp edx, r11d
    jge .excl_done

    mov r12d, [rsp + 12]        ; py_start = max(ry, cy0)
    cmp r12d, edx
    cmovl r12d, edx
    mov r13d, [rsp + 12]
    add r13d, [rsp + 20]        ; py_end = min(ry + rh, cy1)
    cmp r13d, r11d
    cmovg r13d, r11d

.excl_row:
    cmp r12d, r13d
    jge .excl_done

    ; Outer span [r14d, r15d)
    mov edi, r12d
    sub edi, [rsp + 12]         ; ly = py - ry
    mov esi, [rsp + 20]         ; rh
    mov edx, [rsp + 28]         ; outer_r
    call _fb_round_inset        ; eax = dx
    mov r14d, [rsp + 8]
    add r14d, eax               ; ox0 = rx + dx
    mov r15d, [rsp + 8]
    add r15d, [rsp + 16]
    sub r15d, eax               ; ox1 = rx + rw - dx
    cmp r14d, r15d
    jge .excl_next

    ; Check if py falls inside exclusion box [ey, ey + eh) with ew > 0 && eh > 0
    mov eax, [rbp + 40]         ; ew
    test eax, eax
    jle .excl_full_span
    mov ecx, [rbp + 48]         ; eh
    test ecx, ecx
    jle .excl_full_span
    mov edx, [rbp + 32]         ; ey
    cmp r12d, edx
    jl .excl_full_span
    add edx, ecx
    cmp r12d, edx
    jge .excl_full_span

    ; Compute inner exclusion span [ebx, ecx)
    mov edi, r12d
    sub edi, [rbp + 32]         ; py - ey
    mov esi, [rbp + 48]         ; eh
    mov edx, [rsp + 32]         ; inner_r
    call _fb_round_inset        ; eax = idx
    mov ebx, [rbp + 24]
    add ebx, eax                ; ix0 = ex + idx
    mov ecx, [rbp + 24]
    add ecx, [rbp + 40]
    sub ecx, eax                ; ix1 = ex + ew - idx
    cmp ebx, ecx
    jge .excl_full_span

    ; Save ix1 in [rsp+36]
    mov [rsp + 36], ecx

    ; Left segment: [ox0, min(ox1, ix0))
    mov ecx, r15d
    cmp ecx, ebx
    cmovg ecx, ebx
    sub ecx, r14d
    test ecx, ecx
    jle .excl_right_seg
    mov rdi, [rsp + 0]
    mov esi, r14d
    mov edx, r12d
    mov r8d, 1
    mov r9d, [rsp + 24]
    call fb_fill_rect

.excl_right_seg:
    ; Right segment: [max(ox0, ix1), ox1)
    mov esi, [rsp + 36]         ; ix1
    cmp esi, r14d
    cmovl esi, r14d
    mov ecx, r15d
    sub ecx, esi
    test ecx, ecx
    jle .excl_next
    mov rdi, [rsp + 0]
    mov edx, r12d
    mov r8d, 1
    mov r9d, [rsp + 24]
    call fb_fill_rect
    jmp .excl_next

.excl_full_span:
    mov rdi, [rsp + 0]
    mov esi, r14d
    mov edx, r12d
    mov ecx, r15d
    sub ecx, r14d
    mov r8d, 1
    mov r9d, [rsp + 24]
    call fb_fill_rect

.excl_next:
    inc r12d
    jmp .excl_row

.excl_done:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.excl_ret:
    ret

; ----------------------------------------------------------------------------
; fb_draw_box_shadow(rdi=fb, esi=x, edx=y, ecx=w, r8d=h, r9d=sx,
;                    [rsp+8]=sy, [rsp+16]=blur, [rsp+24]=spread,
;                    [rsp+32]=col, [rsp+40]=radius_and_flags)
; radius_and_flags: bits 0..15 = radius, bit 16 = inset flag (1=inset, 0=exterior).
; Exterior shadows clip the element's interior border-box cleanly (CSS Backgrounds 3).
; Inset shadows paint crisp inner rings or soft inner halos inside the border-box.
; Blurred shadows use 8 smooth Gaussian-attenuated rings.
; ----------------------------------------------------------------------------
fb_draw_box_shadow:
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88                 ; 6 pushes + ret = 56; + 88 = 144 (16-byte aligned)

    ; Args via rbp:
    ; [rbp+16] = sy, [rbp+24] = blur, [rbp+32] = spread, [rbp+40] = col, [rbp+48] = radius_flags
    mov eax, [rbp + 40]         ; col
    mov r10d, eax
    shr r10d, 24                ; base_alpha
    test r10d, r10d
    jz .done

    ; Save original element border-box [x, y, w, h, orig_r]
    mov [rsp + 0], rdi          ; fb
    mov [rsp + 32], esi         ; orig_x
    mov [rsp + 36], edx         ; orig_y
    mov [rsp + 40], ecx         ; orig_w
    mov [rsp + 44], r8d         ; orig_h
    mov [rsp + 12], r10d        ; base_alpha
    and eax, 0x00FFFFFF
    mov [rsp + 16], eax         ; rgb_mask

    mov eax, [rbp + 48]         ; radius_flags
    mov edx, eax
    and edx, 0xFFFF
    mov [rsp + 48], edx         ; orig_r
    test eax, 0x10000           ; inset flag?
    jnz .inset_shadow

    ; --- Exterior CSS box-shadow ---
    mov r11d, [rbp + 32]        ; spread (signed)
    mov r12d, [rsp + 32]
    add r12d, r9d
    sub r12d, r11d              ; bx = x + sx - spread
    mov r13d, [rsp + 36]
    add r13d, [rbp + 16]
    sub r13d, r11d              ; by = y + sy - spread
    mov r14d, [rsp + 40]
    lea r14d, [r14d + r11d * 2] ; bw = w + 2*spread
    mov r15d, [rsp + 44]
    lea r15d, [r15d + r11d * 2] ; bh = h + 2*spread
    test r14d, r14d
    jle .done
    test r15d, r15d
    jle .done

    ; br = max(0, orig_r + spread)
    mov ecx, [rsp + 48]
    add ecx, r11d
    test ecx, ecx
    jns .br_ok
    xor ecx, ecx
.br_ok:
    mov [rsp + 8], ecx          ; br

    ; Clamp blur to [0..64]
    mov eax, [rbp + 24]
    test eax, eax
    jle .crisp_shadow
    cmp eax, 64
    jle .blur_ok
    mov eax, 64
.blur_ok:
    mov [rsp + 20], eax         ; blur (1..64)

    ; 8 concentric Gaussian-attenuated rings (outermost k=0 .. innermost k=7)
    xor ebx, ebx                ; k = 0..7
.ring_loop:
    cmp ebx, 8
    jge .done

    ; exp = (blur * (7 - k)) >> 3
    mov eax, 7
    sub eax, ebx
    imul eax, [rsp + 20]
    shr eax, 3                  ; exp
    mov [rsp + 24], eax

    ; layer_a = (base_alpha * weight[k] + 128) >> 8
    lea rdx, [rel fb_shadow_weights]
    movzx ecx, byte [rdx + rbx]
    imul ecx, [rsp + 12]
    add ecx, 128
    shr ecx, 8
    test ecx, ecx
    jnz .la_nz
    mov ecx, 1
.la_nz:
    cmp ecx, 255
    jle .la_ok
    mov ecx, 255
.la_ok:
    shl ecx, 24
    or ecx, [rsp + 16]          ; layer_col

    mov eax, [rsp + 24]         ; exp
    mov r9d, ecx                ; col
    mov rdi, [rsp + 0]          ; fb
    mov esi, r12d
    sub esi, eax                ; bx - exp
    mov edx, r13d
    sub edx, eax                ; by - exp
    lea ecx, [r14d + eax * 2]   ; bw + 2*exp
    lea r8d, [r15d + eax * 2]   ; bh + 2*exp
    mov r10d, [rsp + 8]
    add r10d, eax               ; br + exp

    sub rsp, 48
    mov [rsp + 0], r10d         ; r
    mov eax, [rsp + 48 + 32]    ; orig_x
    mov [rsp + 8], eax
    mov eax, [rsp + 48 + 36]    ; orig_y
    mov [rsp + 16], eax
    mov eax, [rsp + 48 + 40]    ; orig_w
    mov [rsp + 24], eax
    mov eax, [rsp + 48 + 44]    ; orig_h
    mov [rsp + 32], eax
    mov eax, [rsp + 48 + 48]    ; orig_r
    mov [rsp + 40], eax
    call _fb_fill_rounded_rect_excl
    add rsp, 48

    inc ebx
    jmp .ring_loop

.crisp_shadow:
    mov rdi, [rsp + 0]
    mov esi, r12d
    mov edx, r13d
    mov ecx, r14d
    mov r8d, r15d
    mov r9d, [rbp + 40]         ; full col
    sub rsp, 48
    mov eax, [rsp + 48 + 8]     ; br
    mov [rsp + 0], eax
    mov eax, [rsp + 48 + 32]    ; orig_x
    mov [rsp + 8], eax
    mov eax, [rsp + 48 + 36]    ; orig_y
    mov [rsp + 16], eax
    mov eax, [rsp + 48 + 40]    ; orig_w
    mov [rsp + 24], eax
    mov eax, [rsp + 48 + 44]    ; orig_h
    mov [rsp + 32], eax
    mov eax, [rsp + 48 + 48]    ; orig_r
    mov [rsp + 40], eax
    call _fb_fill_rounded_rect_excl
    add rsp, 48
    jmp .done

    ; --- Inset CSS box-shadow (paints ONLY inside [orig_x, orig_y, orig_w, orig_h)) ---
.inset_shadow:
    mov r11d, [rbp + 32]        ; spread (signed)
    mov eax, [rbp + 16]         ; sy
    ; Compute inner cutout:
    ; in_l = max(0, spread + sx), in_r = max(0, spread - sx)
    ; in_t = max(0, spread + sy), in_b = max(0, spread - sy)
    mov r12d, r11d
    add r12d, r9d               ; spread + sx
    test r12d, r12d
    jns .il_ok
    xor r12d, r12d
.il_ok:
    mov r13d, r11d
    sub r13d, r9d               ; spread - sx
    test r13d, r13d
    jns .ir_ok
    xor r13d, r13d
.ir_ok:
    mov r14d, r11d
    add r14d, eax               ; spread + sy
    test r14d, r14d
    jns .it_ok
    xor r14d, r14d
.it_ok:
    mov r15d, r11d
    sub r15d, eax               ; spread - sy
    test r15d, r15d
    jns .ib_ok
    xor r15d, r15d
.ib_ok:
    ; Base inner cutout rect [ex, ey, ew, eh]
    mov eax, [rsp + 32]
    add eax, r12d               ; ex = orig_x + in_l
    mov [rsp + 52], eax
    mov eax, [rsp + 36]
    add eax, r14d               ; ey = orig_y + in_t
    mov [rsp + 56], eax
    mov eax, [rsp + 40]
    sub eax, r12d
    sub eax, r13d               ; ew = orig_w - in_l - in_r
    mov [rsp + 60], eax
    mov eax, [rsp + 44]
    sub eax, r14d
    sub eax, r15d               ; eh = orig_h - in_t - in_b
    mov [rsp + 64], eax
    mov eax, [rsp + 48]
    sub eax, r11d
    test eax, eax
    jns .inr_ok
    xor eax, eax
.inr_ok:
    mov [rsp + 68], eax         ; inner_r

    ; Clamp blur to [0..32]
    mov eax, [rbp + 24]
    test eax, eax
    jle .inset_crisp
    cmp eax, 32
    jle .ib_blur_ok
    mov eax, 32
.ib_blur_ok:
    mov [rsp + 20], eax
    xor ebx, ebx                ; k = 0..5 (6 soft inner rings)
.inset_ring:
    cmp ebx, 6
    jge .done
    mov eax, 5
    sub eax, ebx
    imul eax, [rsp + 20]
    shr eax, 3                  ; exp = (blur * (5 - k)) >> 3
    mov [rsp + 24], eax
    lea rdx, [rel fb_shadow_weights]
    movzx ecx, byte [rdx + rbx]
    imul ecx, [rsp + 12]
    add ecx, 128
    shr ecx, 8
    test ecx, ecx
    jnz .ila_nz
    mov ecx, 1
.ila_nz:
    cmp ecx, 255
    jle .ila_ok
    mov ecx, 255
.ila_ok:
    shl ecx, 24
    or ecx, [rsp + 16]          ; layer_col

    mov eax, [rsp + 24]         ; exp
    mov rdi, [rsp + 0]
    mov esi, [rsp + 32]
    mov edx, [rsp + 36]
    mov ecx, [rsp + 40]
    mov r8d, [rsp + 44]
    mov r9d, ecx                ; wait - ecx was orig_w, restore layer_col!
    mov r9d, [rsp + 16]
    ; recompute layer_col cleanly into r9d
    lea r10, [rel fb_shadow_weights]
    movzx r11d, byte [r10 + rbx]
    imul r11d, [rsp + 12]
    add r11d, 128
    shr r11d, 8
    test r11d, r11d
    jnz .ila2_nz
    mov r11d, 1
.ila2_nz:
    cmp r11d, 255
    jle .ila2_ok
    mov r11d, 255
.ila2_ok:
    shl r11d, 24
    or r9d, r11d

    sub rsp, 48
    mov r10d, [rsp + 48 + 48]   ; orig_r
    mov [rsp + 0], r10d
    mov r10d, [rsp + 48 + 52]
    add r10d, eax               ; ex + exp
    mov [rsp + 8], r10d
    mov r10d, [rsp + 48 + 56]
    add r10d, eax               ; ey + exp
    mov [rsp + 16], r10d
    mov r10d, [rsp + 48 + 60]
    sub r10d, eax
    sub r10d, eax               ; ew - 2*exp
    mov [rsp + 24], r10d
    mov r10d, [rsp + 48 + 64]
    sub r10d, eax
    sub r10d, eax               ; eh - 2*exp
    mov [rsp + 32], r10d
    mov r10d, [rsp + 48 + 68]
    sub r10d, eax
    test r10d, r10d
    jns .ir2_ok
    xor r10d, r10d
.ir2_ok:
    mov [rsp + 40], r10d
    call _fb_fill_rounded_rect_excl
    add rsp, 48
    inc ebx
    jmp .inset_ring

.inset_crisp:
    mov rdi, [rsp + 0]
    mov esi, [rsp + 32]
    mov edx, [rsp + 36]
    mov ecx, [rsp + 40]
    mov r8d, [rsp + 44]
    mov r9d, [rbp + 40]         ; full col
    sub rsp, 48
    mov eax, [rsp + 48 + 48]    ; orig_r
    mov [rsp + 0], eax
    mov eax, [rsp + 48 + 52]    ; ex
    mov [rsp + 8], eax
    mov eax, [rsp + 48 + 56]    ; ey
    mov [rsp + 16], eax
    mov eax, [rsp + 48 + 60]    ; ew
    mov [rsp + 24], eax
    mov eax, [rsp + 48 + 64]    ; eh
    mov [rsp + 32], eax
    mov eax, [rsp + 48 + 68]    ; inner_r
    mov [rsp + 40], eax
    call _fb_fill_rounded_rect_excl
    add rsp, 48

.done:
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ----------------------------------------------------------------------------
; fb_measure_text_styled(rdi=str, rsi=len, edx=px_size, ecx=style_flags) -> eax
; Measures UTF-8 text width with Bold/Mono/Uppercase/BiDi accurately!
; style_flags: bit0=bold, bit1=mono, bit2=italic, bit3=uppercase,
;              bit4=underline, bit5=strike
; ----------------------------------------------------------------------------
fb_measure_text_styled:
    test rdi, rdi
    jz .ret_zero
    test rsi, rsi
    jle .ret_zero

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; 6 pushes + ret = 56; + 40 = 96 (16-byte aligned)

    mov r12, rdi                ; str
    mov r13, rsi                ; len
    mov r14d, edx               ; px_size
    mov r15d, ecx               ; style_flags
    test r14d, r14d
    jg .px_pos
    mov r14d, 15
.px_pos:
    call ttf_is_active
    test eax, eax
    jz .bitmap_measure

    ; Set TrueType style (bits 0..2: Bold, Mono, Italic; bit 6 -> bit 3: Serif)
    mov edi, r15d
    and edi, 7
    mov eax, r15d
    and eax, 0x40
    shr eax, 3
    or edi, eax
    mov eax, r15d
    and eax, 0xF00              ; web font family id -> style bits 4..7
    shr eax, 4
    or edi, eax
    call ttf_set_style

    ; Check if synthetic bold (+1px/glyph) needed: (bold && !mono && !has_bold_font)
    xor ebx, ebx                ; synth_bold = 0
    test r15d, 1
    jz .sb_ok
    test r15d, 2
    jnz .sb_ok
    call ttf_has_bold_font
    test eax, eax
    jnz .sb_ok
    mov ebx, 1
.sb_ok:
    mov [rsp + 0], ebx          ; synth_bold

    ; Fast scan for BiDi bytes (>= 0xD6)
    xor ecx, ecx
    xor eax, eax
.scan_bd:
    cmp rcx, r13
    jae .scan_done
    cmp byte [r12 + rcx], 0xD6
    jae .has_bd
    inc rcx
    jmp .scan_bd
.has_bd:
    mov eax, 1
.scan_done:
    test eax, eax
    jnz .bidi_measure

    ; ASCII/Latin path
    xor ebx, ebx                ; total_w = 0
.asc_loop:
    test r13, r13
    jle .ttf_done
    mov rdi, r12
    mov rsi, r13
    call utf8_decode_next
    test edx, edx
    jle .ttf_done
    add r12, rdx
    sub r13, rdx
    test r15d, 8                ; uppercase?
    jz .asc_no_up
    cmp eax, 'a'
    jb .asc_no_up
    cmp eax, 'z'
    ja .asc_no_up
    sub eax, 32
.asc_no_up:
    mov edi, eax
    mov esi, r14d
    call ttf_measure_char
    add ebx, eax
    add ebx, [rsp + 0]          ; +synth_bold
    jmp .asc_loop

.bidi_measure:
    sub rsp, 2048               ; 512 u32 cps (keeps 16-byte align!)
    mov rdi, r12
    mov rsi, r13
    mov rdx, rsp
    mov ecx, 512
    call ttf_shape_bidi         ; eax = num_cps
    mov r12d, eax
    xor r13d, r13d              ; i = 0
    xor ebx, ebx                ; total_w = 0
.bd_loop:
    cmp r13d, r12d
    jge .bd_done
    mov eax, [rsp + r13 * 4]
    test r15d, 8
    jz .bd_no_up
    cmp eax, 'a'
    jb .bd_no_up
    cmp eax, 'z'
    ja .bd_no_up
    sub eax, 32
.bd_no_up:
    mov edi, eax
    mov esi, r14d
    call ttf_measure_char
    add ebx, eax
    add ebx, [rsp + 2048 + 0]   ; +synth_bold
    inc r13d
    jmp .bd_loop
.bd_done:
    add rsp, 2048

.ttf_done:
    xor edi, edi
    call ttf_set_style
    mov eax, ebx
    jmp .epilogue

.bitmap_measure:
    ; Map style_flags to legacy LFLAG_*
    xor edx, edx
    test r15d, 1
    jz .bm_nob
    or edx, LFLAG_BOLD
.bm_nob:
    test r15d, 2
    jz .bm_nom
    or edx, LFLAG_MONO
.bm_nom:
    cmp r14d, 22
    jl .bm_nos
    or edx, LFLAG_SCALE2
.bm_nos:
    mov rdi, r12
    mov rsi, r13
    call font_measure_text

.epilogue:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.ret_zero:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; fb_draw_text_styled(rdi=fb, esi=x, edx=y, rcx=str, r8=len, r9d=color,
;                     [rsp+8]=px_size, [rsp+16]=style_flags) -> eax (total_adv)
; Renders UTF-8 text with Bold/Mono/Italic/Uppercase/Underline/Strikethrough
; + BiDi/Arabic shaping + active clip rect, resetting ttf_set_style(0) on exit.
; style_flags: bit0=bold, bit1=mono, bit2=italic, bit3=uppercase,
;              bit4=underline, bit5=strike
; ----------------------------------------------------------------------------
fb_draw_text_styled:
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_zero
    test rcx, rcx
    jz .ret_zero
    test r8, r8
    jle .ret_zero

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; 6 pushes + ret = 56; + 56 = 112 (16-byte aligned)

    ; Args via rbp: [rbp+16] = px_size, [rbp+24] = style_flags
    ; Locals:
    ; [rsp+0]  = fb
    ; [rsp+8]  = start_x
    ; [rsp+12] = cur_x
    ; [rsp+16] = y
    ; [rsp+20] = color
    ; [rsp+24] = px_size
    ; [rsp+28] = style_flags
    ; [rsp+32] = synth_bold (0 or 1)
    ; [rsp+36] = total_adv
    mov [rsp + 0], rdi
    mov [rsp + 8], esi
    mov [rsp + 12], esi
    mov [rsp + 16], edx
    mov [rsp + 20], r9d
    mov eax, [rbp + 16]
    test eax, eax
    jg .px_ok
    mov eax, 15
.px_ok:
    mov [rsp + 24], eax
    mov eax, [rbp + 24]
    mov [rsp + 28], eax
    mov dword [rsp + 36], 0

    mov r12, rcx                ; str
    mov r13, r8                 ; len

    call ttf_is_active
    test eax, eax
    jz .bitmap_styled

    ; Activate requested TrueType style (bits 0..2: Bold, Mono, Italic; bit 6 -> bit 3: Serif)
    mov edi, [rsp + 28]
    and edi, 7
    mov eax, [rsp + 28]
    and eax, 0x40
    shr eax, 3
    or edi, eax
    mov eax, [rsp + 28]
    and eax, 0xF00              ; web font family id -> style bits 4..7
    shr eax, 4
    or edi, eax
    call ttf_set_style

    ; Determine whether synthetic bold fallback is needed
    xor eax, eax
    test dword [rsp + 28], 1
    jz .sb_set
    test dword [rsp + 28], 2
    jnz .sb_set
    call ttf_has_bold_font
    test eax, eax
    jnz .sb_zero
    mov eax, 1
    jmp .sb_set
.sb_zero:
    xor eax, eax
.sb_set:
    mov [rsp + 32], eax

    ; Fast scan for any byte >= 0xD6 (BiDi / Arabic / Hebrew)
    xor ecx, ecx
.scan_bd:
    cmp rcx, r13
    jae .ascii_path
    cmp byte [r12 + rcx], 0xD6
    jae .bidi_path
    inc rcx
    jmp .scan_bd

.ascii_path:
    xor ebx, ebx                ; total_adv = 0
.asc_loop:
    test r13, r13
    jle .ttf_finish
    mov rdi, r12
    mov rsi, r13
    call utf8_decode_next
    test edx, edx
    jle .ttf_finish
    add r12, rdx
    sub r13, rdx
    test dword [rsp + 28], 8    ; uppercase?
    jz .asc_no_up
    cmp eax, 'a'
    jb .asc_no_up
    cmp eax, 'z'
    ja .asc_no_up
    sub eax, 32
.asc_no_up:
    mov r14d, eax               ; cp
    mov rdi, [rsp + 0]
    mov esi, [rsp + 12]
    mov edx, [rsp + 16]
    mov ecx, r14d
    mov r8d, [rsp + 24]
    mov r9d, [rsp + 20]
    call ttf_draw_char
    mov r15d, eax               ; adv
    cmp dword [rsp + 32], 0
    je .asc_adv
    mov rdi, [rsp + 0]
    mov esi, [rsp + 12]
    inc esi
    mov edx, [rsp + 16]
    mov ecx, r14d
    mov r8d, [rsp + 24]
    mov r9d, [rsp + 20]
    call ttf_draw_char
    inc r15d
.asc_adv:
    add [rsp + 12], r15d
    add ebx, r15d
    jmp .asc_loop

.bidi_path:
    sub rsp, 2048               ; 512 u32 cps (keeps 16-byte align!)
    mov rdi, r12
    mov rsi, r13
    mov rdx, rsp
    mov ecx, 512
    call ttf_shape_bidi         ; eax = num_cps
    mov r12d, eax
    xor r13d, r13d              ; i = 0
    xor ebx, ebx                ; total_adv = 0
.bd_loop:
    cmp r13d, r12d
    jge .bd_done
    mov eax, [rsp + r13 * 4]
    test dword [rsp + 2048 + 28], 8
    jz .bd_no_up
    cmp eax, 'a'
    jb .bd_no_up
    cmp eax, 'z'
    ja .bd_no_up
    sub eax, 32
.bd_no_up:
    mov r14d, eax
    mov rdi, [rsp + 2048 + 0]
    mov esi, [rsp + 2048 + 12]
    mov edx, [rsp + 2048 + 16]
    mov ecx, r14d
    mov r8d, [rsp + 2048 + 24]
    mov r9d, [rsp + 2048 + 20]
    call ttf_draw_char
    mov r15d, eax
    cmp dword [rsp + 2048 + 32], 0
    je .bd_adv
    mov rdi, [rsp + 2048 + 0]
    mov esi, [rsp + 2048 + 12]
    inc esi
    mov edx, [rsp + 2048 + 16]
    mov ecx, r14d
    mov r8d, [rsp + 2048 + 24]
    mov r9d, [rsp + 2048 + 20]
    call ttf_draw_char
    inc r15d
.bd_adv:
    add [rsp + 2048 + 12], r15d
    add ebx, r15d
    inc r13d
    jmp .bd_loop
.bd_done:
    add rsp, 2048

.ttf_finish:
    mov [rsp + 36], ebx
    ; Always reset style to 0 before returning
    xor edi, edi
    call ttf_set_style
    jmp .decorations

.bitmap_styled:
    ; Map style_flags -> LFLAG_*
    xor r14d, r14d
    test dword [rsp + 28], 1
    jz .bs_nob
    or r14d, LFLAG_BOLD
.bs_nob:
    test dword [rsp + 28], 2
    jz .bs_nom
    or r14d, LFLAG_MONO
.bs_nom:
    cmp dword [rsp + 24], 22
    jl .bs_nos
    or r14d, LFLAG_SCALE2
.bs_nos:
    xor ebx, ebx
.bm_loop:
    test r13, r13
    jle .bm_done
    mov rdi, r12
    mov rsi, r13
    call utf8_decode_next
    test edx, edx
    jle .bm_done
    add r12, rdx
    sub r13, rdx
    test dword [rsp + 28], 8
    jz .bm_no_up
    cmp eax, 'a'
    jb .bm_no_up
    cmp eax, 'z'
    ja .bm_no_up
    sub eax, 32
.bm_no_up:
    cmp eax, 0xFF
    jbe .bm_cp_ok
    mov eax, '?'
.bm_cp_ok:
    mov rdi, [rsp + 0]
    mov esi, [rsp + 12]
    mov edx, [rsp + 16]
    mov ecx, eax
    mov r8d, [rsp + 20]
    mov r9d, r14d
    call fb_draw_char
    add [rsp + 12], eax
    add ebx, eax
    jmp .bm_loop
.bm_done:
    mov [rsp + 36], ebx

.decorations:
    mov ebx, [rsp + 36]         ; total_adv
    test ebx, ebx
    jle .done

    ; Line thickness: 2px for px_size >= 24, else 1px
    mov r14d, 1
    cmp dword [rsp + 24], 24
    jl .th_ok
    mov r14d, 2
.th_ok:
    ; Underline (bit 4 = 16)
    test dword [rsp + 28], 16
    jz .chk_strike
    mov rdi, [rsp + 0]
    mov esi, [rsp + 8]          ; start_x
    mov edx, [rsp + 16]         ; y
    add edx, [rsp + 24]         ; y + px_size
    dec edx                     ; baseline + ~2px
    mov ecx, ebx                ; total_adv
    mov r8d, r14d               ; thickness
    mov r9d, [rsp + 20]         ; color
    call fb_fill_rect

.chk_strike:
    ; Strikethrough (bit 5 = 32)
    test dword [rsp + 28], 32
    jz .done
    mov eax, [rsp + 24]
    imul eax, 55
    cdq
    mov ecx, 100
    idiv ecx                    ; px_size * 55 / 100
    mov edx, [rsp + 16]
    add edx, eax
    mov rdi, [rsp + 0]
    mov esi, [rsp + 8]
    mov ecx, ebx
    mov r8d, r14d
    mov r9d, [rsp + 20]
    call fb_fill_rect

.done:
    mov eax, [rsp + 36]
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.ret_zero:
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; fb_draw_rounded_rect_outline(rdi=fb_ptr, rsi=x, rdx=y, rcx=w, r8=h,
;                              r9=color_argb, [rsp+8]=radius, [rsp+16]=thickness)
; Crisp circular rounded-rectangle border with full clip & alpha blending.
; Matches fb_fill_rounded_rect_r's exact circle chord geometry.
; ----------------------------------------------------------------------------
fb_draw_rounded_rect_outline:
    mov r10d, [rsp + 8]         ; radius
    mov r11d, [rsp + 16]        ; thickness
    test ecx, ecx
    jle .drro_ret
    test r8d, r8d
    jle .drro_ret
    cmp r11d, 1
    jge .drro_t_ok
    mov r11d, 1
.drro_t_ok:
    cmp r11d, 15
    jle .drro_t_cap
    mov r11d, 15
.drro_t_cap:
    ; Clamp radius to min(w/2, h/2, 127)
    mov eax, ecx
    shr eax, 1
    cmp r10d, eax
    cmovg r10d, eax
    mov eax, r8d
    shr eax, 1
    cmp r10d, eax
    cmovg r10d, eax
    cmp r10d, 127
    jle .drro_r_cap
    mov r10d, 127
.drro_r_cap:
    cmp r10d, 1
    jle fb_draw_rect_outline

    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 56                 ; 6 pushes + ret + 56 = 112 (16-byte aligned!)

    ; [rsp+0]  = r
    ; [rsp+4]  = t (thickness)
    ; [rsp+8]  = two_r
    ; [rsp+12] = four_r2
    ; [rsp+16] = ri = max(0, r - t)
    ; [rsp+20] = two_ri
    ; [rsp+24] = four_ri2
    ; [rsp+28] = i
    ; [rsp+32] = out_dx
    ; [rsp+36] = in_dx
    mov rbx, rdi                ; fb
    mov r12d, esi               ; x
    mov r13d, edx               ; y
    mov r14d, ecx               ; w
    mov r15d, r8d               ; h
    mov ebp, r9d                ; color
    mov [rsp + 0], r10d         ; r
    mov [rsp + 4], r11d         ; t
    lea eax, [r10d + r10d]
    mov [rsp + 8], eax          ; 2*r
    imul eax, eax
    mov [rsp + 12], eax         ; 4*r^2
    mov eax, r10d
    sub eax, r11d
    test eax, eax
    jns .drro_ri_ok
    xor eax, eax
.drro_ri_ok:
    mov [rsp + 16], eax         ; ri
    add eax, eax
    mov [rsp + 20], eax         ; 2*ri
    imul eax, eax
    mov [rsp + 24], eax         ; 4*ri^2
    mov dword [rsp + 28], 0     ; i = 0

.drro_loop:
    mov eax, [rsp + 28]
    cmp eax, [rsp + 0]
    jge .drro_sides

    ; out_dx = (2*r - isqrt(4*r^2 - (2*r - 2*i - 1)^2)) >> 1
    mov edx, [rsp + 8]
    lea ecx, [eax + eax + 1]
    sub edx, ecx
    imul edx, edx
    mov ecx, [rsp + 12]
    sub ecx, edx
    cvtsi2sd xmm0, ecx
    sqrtsd xmm0, xmm0
    cvttsd2si ecx, xmm0
    mov edx, [rsp + 8]
    sub edx, ecx
    shr edx, 1
    mov [rsp + 32], edx         ; out_dx

    ; If i < t: draw full horizontal top & bottom span [x + out_dx .. x + w - out_dx)
    cmp eax, [rsp + 4]
    jge .drro_arc
    lea ecx, [edx + edx]
    mov eax, r14d
    sub eax, ecx                ; span_w
    jle .drro_next
    push rax
    mov rdi, rbx
    lea esi, [r12d + edx]
    mov edx, r13d
    add edx, [rsp + 28 + 8]
    mov ecx, eax
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect
    pop rax
    mov edx, [rsp + 32]
    mov rdi, rbx
    lea esi, [r12d + edx]
    lea edx, [r13d + r15d - 1]
    sub edx, [rsp + 28]
    mov ecx, eax
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect
    jmp .drro_next

.drro_arc:
    ; Compute inner_dx for row j = i - t on inner circle of radius ri
    mov eax, [rsp + 28]
    sub eax, [rsp + 4]          ; j = i - t
    mov ecx, [rsp + 16]         ; ri
    test ecx, ecx
    jle .drro_in_flat
    cmp eax, ecx
    jge .drro_in_flat
    mov edx, [rsp + 20]         ; 2*ri
    lea ecx, [eax + eax + 1]
    sub edx, ecx
    imul edx, edx
    mov ecx, [rsp + 24]         ; 4*ri^2
    sub ecx, edx
    cvtsi2sd xmm0, ecx
    sqrtsd xmm0, xmm0
    cvttsd2si ecx, xmm0
    mov edx, [rsp + 20]
    sub edx, ecx
    shr edx, 1
    add edx, [rsp + 4]          ; in_dx = t + inner_chord_dx
    jmp .drro_in_ok
.drro_in_flat:
    mov edx, [rsp + 4]          ; in_dx = t
.drro_in_ok:
    ; Ensure at least t pixels wide (seg_w = max(t, in_dx - out_dx))
    mov eax, edx
    sub eax, [rsp + 32]
    cmp eax, [rsp + 4]
    jge .drro_sw_ok
    mov eax, [rsp + 4]
.drro_sw_ok:
    ; Clamp seg_w so left & right don't overlap past center
    mov ecx, r14d
    shr ecx, 1
    sub ecx, [rsp + 32]
    cmp eax, ecx
    jle .drro_sw_c
    mov eax, ecx
.drro_sw_c:
    test eax, eax
    jle .drro_next
    mov [rsp + 36], eax         ; seg_w

    ; Top-left arc pixel(s)
    mov rdi, rbx
    mov esi, r12d
    add esi, [rsp + 32]
    mov edx, r13d
    add edx, [rsp + 28]
    mov ecx, eax
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect

    ; Top-right arc pixel(s)
    mov rdi, rbx
    mov esi, r12d
    add esi, r14d
    sub esi, [rsp + 32]
    sub esi, [rsp + 36]
    mov edx, r13d
    add edx, [rsp + 28]
    mov ecx, [rsp + 36]
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect

    ; Bottom-left arc pixel(s)
    mov rdi, rbx
    mov esi, r12d
    add esi, [rsp + 32]
    lea edx, [r13d + r15d - 1]
    sub edx, [rsp + 28]
    mov ecx, [rsp + 36]
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect

    ; Bottom-right arc pixel(s)
    mov rdi, rbx
    mov esi, r12d
    add esi, r14d
    sub esi, [rsp + 32]
    sub esi, [rsp + 36]
    lea edx, [r13d + r15d - 1]
    sub edx, [rsp + 28]
    mov ecx, [rsp + 36]
    mov r8d, 1
    mov r9d, ebp
    call fb_fill_rect

.drro_next:
    inc dword [rsp + 28]
    jmp .drro_loop

.drro_sides:
    ; Left & right vertical straight edges between y+r and y+h-r
    mov eax, [rsp + 8]          ; 2*r
    mov r8d, r15d
    sub r8d, eax                ; mid_h = h - 2*r
    jle .drro_done
    push r8
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    add edx, [rsp + 0 + 8]
    mov ecx, [rsp + 4 + 8]      ; t
    mov r9d, ebp
    call fb_fill_rect
    pop r8
    mov rdi, rbx
    mov esi, r12d
    add esi, r14d
    sub esi, [rsp + 4]          ; x + w - t
    mov edx, r13d
    add edx, [rsp + 0]
    mov ecx, [rsp + 4]          ; t
    mov r9d, ebp
    call fb_fill_rect

.drro_done:
    add rsp, 56
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.drro_ret:
    ret

; ----------------------------------------------------------------------------
; fb_blit_image_scaled_r(rdi=fb_ptr, rsi=dst_x, rdx=dst_y, rcx=dst_w, r8=dst_h,
;                        r9=src_pixels, [rsp+8]=src_w, [rsp+16]=src_h, [rsp+24]=radius)
; Scaled image blit with anti-aliased SDF rounded-corner / circular clipping!
; ----------------------------------------------------------------------------
fb_blit_image_scaled_r:
    mov eax, [rsp + 24]         ; radius
    test eax, eax
    jle fb_blit_image_scaled
    mov r10d, [rsp + 8]         ; src_w
    mov r11d, [rsp + 16]        ; src_h
    cmp qword [rdi + FB_PIXELS], 0
    je .bir_ret
    test r9, r9
    jz .bir_ret
    test ecx, ecx
    jle .bir_ret
    test r8d, r8d
    jle .bir_ret
    test r10d, r10d
    jle .bir_ret
    test r11d, r11d
    jle .bir_ret

    ; Clamp radius to min(dst_w/2, dst_h/2, 127)
    push rdx
    mov edx, ecx
    shr edx, 1
    cmp eax, edx
    cmovg eax, edx
    mov edx, r8d
    shr edx, 1
    cmp eax, edx
    cmovg eax, edx
    pop rdx
    cmp eax, 127
    jle .bir_r_ok
    mov eax, 127
.bir_r_ok:
    test eax, eax
    jle fb_blit_image_scaled

    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 72                 ; 6 pushes + ret + 72 = 128 (16-byte aligned!)

    ; [rsp+0]  = fb_ptr
    ; [rsp+8]  = src_pixels
    ; [rsp+16] = dst_x
    ; [rsp+20] = dst_y
    ; [rsp+24] = dst_w
    ; [rsp+28] = dst_h
    ; [rsp+32] = src_w
    ; [rsp+36] = src_h
    ; [rsp+40] = eff_x0
    ; [rsp+44] = eff_x1
    ; [rsp+48] = eff_y0
    ; [rsp+52] = eff_y1
    ; [rsp+56] = radius (i32)
    ; [rsp+64] = r_dbl (f64)
    mov [rsp + 0], rdi
    mov [rsp + 8], r9
    mov [rsp + 16], esi
    mov [rsp + 20], edx
    mov [rsp + 24], ecx
    mov [rsp + 28], r8d
    mov [rsp + 32], r10d
    mov [rsp + 36], r11d
    mov [rsp + 56], eax
    cvtsi2sd xmm0, eax
    movsd [rsp + 64], xmm0

    call _fb_get_clip
    cmp eax, r10d
    jge .bir_done
    cmp edx, r11d
    jge .bir_done
    mov [rsp + 40], eax
    mov [rsp + 44], r10d
    mov [rsp + 48], edx
    mov [rsp + 52], r11d

    xor r12d, r12d              ; dy = 0
.bir_yloop:
    cmp r12d, [rsp + 28]
    jge .bir_done
    mov eax, [rsp + 20]
    add eax, r12d               ; py
    cmp eax, [rsp + 48]
    jl .bir_next_y
    cmp eax, [rsp + 52]
    jge .bir_done

    mov rbx, [rsp + 0]
    movsxd rdx, dword [rbx + FB_STRIDE]
    movsxd r13, eax
    imul r13, rdx
    add r13, [rbx + FB_PIXELS]  ; dst_row

    mov eax, r12d
    imul eax, [rsp + 36]
    xor edx, edx
    div dword [rsp + 28]
    mov ecx, [rsp + 32]
    imul rax, rcx
    shl rax, 2
    add rax, [rsp + 8]
    mov r14, rax                ; src_row

    xor r15d, r15d              ; dx = 0
.bir_xloop:
    cmp r15d, [rsp + 24]
    jge .bir_next_y
    mov ebx, [rsp + 16]
    add ebx, r15d               ; px
    cmp ebx, [rsp + 40]
    jl .bir_next_x
    cmp ebx, [rsp + 44]
    jge .bir_next_y

    ; Compute SDF corner coverage (255 = inside, 0 = outside, 1..254 = AA edge)
    mov eax, [rsp + 56]         ; r
    mov r8d, 255                ; cov = 255
    ; Check vertical corner zone: dy < r or dy >= dst_h - r
    xor edx, edx                ; fy_mode (0=none, 1=top, 2=bot)
    cmp r12d, eax
    jl .bir_cy_top
    mov ecx, [rsp + 28]
    sub ecx, eax
    cmp r12d, ecx
    jl .bir_cov_ready           ; middle vertical band -> inside!
    ; bottom corner: cy = dst_h - r, fy = (dy + 0.5) - (dst_h - r)
    mov edx, r12d
    sub edx, ecx
    cvtsi2sd xmm1, edx
    addsd xmm1, [rel fb_dbl_half]
    jmp .bir_chk_cx
.bir_cy_top:
    ; top corner: cy = r, fy = r - (dy + 0.5)
    mov edx, eax
    sub edx, r12d
    cvtsi2sd xmm1, edx
    subsd xmm1, [rel fb_dbl_half]
.bir_chk_cx:
    ; Check horizontal corner zone: dx < r or dx >= dst_w - r
    cmp r15d, eax
    jl .bir_cx_left
    mov ecx, [rsp + 24]
    sub ecx, eax
    cmp r15d, ecx
    jl .bir_cov_ready           ; middle horizontal band -> inside!
    mov edx, r15d
    sub edx, ecx
    cvtsi2sd xmm0, edx
    addsd xmm0, [rel fb_dbl_half]
    jmp .bir_sdf
.bir_cx_left:
    mov edx, eax
    sub edx, r15d
    cvtsi2sd xmm0, edx
    subsd xmm0, [rel fb_dbl_half]
.bir_sdf:
    ; d = sqrt(fx*fx + fy*fy); cov_f = r - d + 0.5
    mulsd xmm0, xmm0
    mulsd xmm1, xmm1
    addsd xmm0, xmm1
    sqrtsd xmm0, xmm0
    movsd xmm2, [rsp + 64]      ; r
    subsd xmm2, xmm0
    addsd xmm2, [rel fb_dbl_half]
    xorpd xmm3, xmm3
    ucomisd xmm2, xmm3
    jbe .bir_next_x             ; completely outside corner circle!
    ucomisd xmm2, [rel fb_dbl_one]
    jae .bir_cov_ready          ; completely inside!
    mulsd xmm2, [rel fb_dbl_256]
    cvttsd2si r8d, xmm2
    cmp r8d, 255
    jle .bir_cov_min
    mov r8d, 255
.bir_cov_min:
    test r8d, r8d
    jle .bir_next_x

.bir_cov_ready:
    ; Sample source pixel: sx = (dx * src_w) / dst_w
    mov eax, r15d
    imul eax, [rsp + 32]
    xor edx, edx
    div dword [rsp + 24]
    mov esi, [r14 + rax * 4]
    mov ecx, esi
    shr ecx, 24                 ; src_a
    test ecx, ecx
    jz .bir_next_x
    cmp r8d, 255
    je .bir_a_ok
    imul ecx, r8d
    add ecx, 127
    mov eax, ecx
    shr eax, 8
    lea ecx, [ecx + eax + 1]
    shr ecx, 8                  ; eff_a = (src_a * cov) / 255
    test ecx, ecx
    jz .bir_next_x
.bir_a_ok:
    cmp ecx, 255
    je .bir_opaque

    ; Alpha blend src (esi) with eff_a (ecx) over dst_row[ebx]
    mov ebp, 255
    sub ebp, ecx
    movsxd rbx, ebx
    mov edi, [r13 + rbx * 4]

    mov eax, esi
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    mov r9d, eax

    mov eax, esi
    shr eax, 8
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    shr edx, 8
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    shl eax, 8
    or r9d, eax

    mov eax, esi
    shr eax, 16
    and eax, 0xFF
    imul eax, ecx
    mov edx, edi
    shr edx, 16
    and edx, 0xFF
    imul edx, ebp
    add eax, edx
    add eax, 127
    mov r8d, eax
    shr r8d, 8
    lea eax, [eax + r8d + 1]
    shr eax, 8
    shl eax, 16
    or r9d, eax
    or r9d, 0xFF000000
    mov [r13 + rbx * 4], r9d
    jmp .bir_next_x

.bir_opaque:
    movsxd rbx, ebx
    mov [r13 + rbx * 4], esi

.bir_next_x:
    inc r15d
    jmp .bir_xloop

.bir_next_y:
    inc r12d
    jmp .bir_yloop

.bir_done:
    add rsp, 72
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.bir_ret:
    ret

; ----------------------------------------------------------------------------
; fb_draw_slant_line(rdi=fb_ptr, rsi=x, rdx=y, rcx=h, r8=slant_dx, r9=color_argb)
; Draws a crisp 1px anti-aliased slanted "/" line from (x+slant_dx, y) to (x, y+h-1).
; ----------------------------------------------------------------------------
fb_draw_slant_line:
    test ecx, ecx
    jle .sl_ret
    cmp qword [rdi + FB_PIXELS], 0
    je .sl_ret
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rbp
    sub rsp, 24                 ; 6 pushes + ret + 24 = 80 (16-byte aligned!)

    mov rbx, rdi                ; fb
    mov r12d, esi               ; x_bot (leftmost at bottom)
    mov r13d, edx               ; y_top
    mov r14d, ecx               ; h
    mov r15d, r8d               ; slant_dx (e.g. 3)
    mov ebp, r9d                ; color_argb
    mov eax, r9d
    shr eax, 24
    mov [rsp + 0], eax          ; base_alpha
    mov eax, r14d
    dec eax
    cmp eax, 1
    jge .sl_den_ok
    mov eax, 1
.sl_den_ok:
    mov [rsp + 4], eax          ; denom = max(1, h - 1)
    mov dword [rsp + 8], 0      ; i = 0

.sl_loop:
    mov eax, [rsp + 8]
    cmp eax, r14d
    jge .sl_done
    ; x_fp = ((h - 1 - i) * slant_dx * 256) / denom
    mov ecx, [rsp + 4]
    sub ecx, eax
    test ecx, ecx
    jns .sl_c_ok
    xor ecx, ecx
.sl_c_ok:
    imul ecx, r15d
    shl ecx, 8
    mov eax, ecx
    xor edx, edx
    div dword [rsp + 4]         ; eax = x_fp (8.8 fixed)
    mov ecx, eax
    shr ecx, 8                  ; ix
    and eax, 0xFF               ; frac (0..255)
    mov [rsp + 12], ecx         ; save ix
    mov [rsp + 16], eax         ; save frac

    ; Left pixel at (x_bot + ix, y_top + i) with alpha = base_a * (255 - frac) / 255
    mov edx, 255
    sub edx, eax
    imul edx, [rsp + 0]
    shr edx, 8
    test edx, edx
    jz .sl_p2
    shl edx, 24
    mov r9d, ebp
    and r9d, 0x00FFFFFF
    or r9d, edx
    mov rdi, rbx
    mov esi, r12d
    add esi, [rsp + 12]
    mov edx, r13d
    add edx, [rsp + 8]
    mov ecx, 1
    mov r8d, 1
    call fb_fill_rect

.sl_p2:
    ; Right pixel at (x_bot + ix + 1, y_top + i) with alpha = base_a * frac / 255
    mov edx, [rsp + 16]
    imul edx, [rsp + 0]
    shr edx, 8
    test edx, edx
    jz .sl_next
    shl edx, 24
    mov r9d, ebp
    and r9d, 0x00FFFFFF
    or r9d, edx
    mov rdi, rbx
    mov esi, r12d
    add esi, [rsp + 12]
    inc esi
    mov edx, r13d
    add edx, [rsp + 8]
    mov ecx, 1
    mov r8d, 1
    call fb_fill_rect

.sl_next:
    inc dword [rsp + 8]
    jmp .sl_loop

.sl_done:
    add rsp, 24
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.sl_ret:
    ret

