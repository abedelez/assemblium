; src/render/svg.asm - Pure x86-64 SVG Vector Graphics Renderer
; Supports standalone <img src="*.svg"> (svg_decode_xml) and inline DOM <svg>
; (svg_render_dom_node): viewBox + preserveAspectRatio, full 2D affine transforms
; (translate/scale/rotate/matrix/skewX/skewY), <g> inheritance, <defs>/<symbol>
; + <use href="#id">, <rect rx ry>, <circle>, <ellipse>, <line>, <polyline>,
; <polygon>, complete <path d="M/m/L/l/H/h/V/v/C/c/S/s/Q/q/T/t/A/a/Z/z">,
; nonzero & evenodd fill rules, <text>, currentColor inheritance, CSS sizing,
; hex/rgb/rgba/named colors, and anti-aliased rasterizer.
; Zero C, zero libc, zero external libraries.

%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_zero, mem_copy
extern str_eq_ci, str_casecmp
extern ttf_is_active, ttf_draw_char
extern fb_draw_text
extern css_get_ext

%define SVG_MAX_W           800
%define SVG_MAX_H           600
%define SVG_MAX_DEPTH       16
%define SVG_MAX_ATTRS       32
%define SVG_MAX_EDGES       4096
%define SVG_MAX_SEGS        4096
%define SVG_MAX_ISECTS      256
%define SVG_MAX_USE_DEPTH   4
%define SVG_MAX_ELEMS       2048
%define SVG_MAX_PATH_ITERS  4096
%define SVG_SCRATCH_SIZE    (320 * 1024)

; Scratch layout (320 KB)
%define SSCR_EDGES          0               ; 4096 * 32 = 131072 B (x0,y0,x1,y1 doubles)
%define SSCR_EDIR           131072          ; 4096 B (i8 dir)
%define SSCR_SEGS           135168          ; 4096 * 32 = 131072 B (stroke segments)
%define SSCR_ISECT_X        266240          ; 256 * 8 = 2048 B
%define SSCR_ISECT_DIR      268288          ; 256 * 4 = 1024 B
%define SSCR_COV            270336          ; 800 * 8 = 6400 B (double cov[800])

; SVG State Stack entry (128 bytes, shift by 7)
%define SST_A               0       ; double (m00)
%define SST_B               8       ; double (m10)
%define SST_C               16      ; double (m01)
%define SST_D               24      ; double (m11)
%define SST_E               32      ; double (tx)
%define SST_F               40      ; double (ty)
%define SST_STROKE_W        48      ; double
%define SST_OPACITY         56      ; double
%define SST_FILL_OP         64      ; double
%define SST_STROKE_OP       72      ; double
%define SST_FILL_COL        80      ; dword (0xAARRGGBB)
%define SST_STROKE_COL      84      ; dword (0xAARRGGBB)
%define SST_CUR_COLOR       88      ; dword (0xAARRGGBB)
%define SST_FONT_SIZE       92      ; dword (default 15)
%define SST_HAS_FILL        96      ; byte
%define SST_HAS_STROKE      97      ; byte
%define SST_FILL_RULE       98      ; byte (0=nonzero, 1=evenodd)
%define SST_FILL_IS_CC      99      ; byte (1 if fill="currentColor")
%define SST_STROKE_IS_CC    100     ; byte (1 if stroke="currentColor")
%define SST_SIZE            128

; XML attribute pair (32 bytes)
%define XA_NPTR             0
%define XA_NLEN             8
%define XA_VPTR             16
%define XA_VLEN             24
%define XA_SIZE             32

section .rodata
align 8
svg_d0:         dq 0.0
svg_d1:         dq 1.0
svg_dneg1:      dq -1.0
svg_dhalf:      dq 0.5
svg_dquarter:   dq 0.25
svg_d255:       dq 255.0
svg_d10:        dq 10.0
svg_d01:        dq 0.1
svg_d16:        dq 16.0
svg_d8:         dq 8.0
svg_d300:       dq 300.0
svg_d150:       dq 150.0
svg_d2:         dq 2.0
svg_d3:         dq 3.0
svg_dinv8:      dq 0.125
svg_dinv12:     dq 0.08333333333333333
svg_d64:        dq 64.0
svg_d640:       dq 640.0
svg_d800:       dq 800.0
svg_d600:       dq 600.0
svg_d360:       dq 360.0
svg_d1e9:       dq 1000000000.0
svg_d1e15:      dq 1000000000000000.0
svg_deps:       dq 0.000001
svg_deps18:     dq 0.000000000000000001
svg_ddeg2rad:   dq 0.01745329251994329577
svg_d2pi:       dq 6.28318530717958647692
svg_dpi8:       dq 0.39269908169872415481
svg_dpt2px:     dq 1.33333333333333333333
svg_din2px:     dq 96.0
svg_dcm2px:     dq 37.79527559055118110236
svg_dmm2px:     dq 3.77952755905511811024
align 16
svg_sign_mask:  dq 0x7FFFFFFFFFFFFFFF, 0x7FFFFFFFFFFFFFFF
svg_neg_mask:   dq 0x8000000000000000, 0x8000000000000000
svg_sub_y:      dq 0.125, 0.375, 0.625, 0.875

; Unit circle (cos, sin) for 32 vertices (step = 2*pi/32)
svg_cos32:
    dq  1.0000000000,  0.9807852804,  0.9238795325,  0.8314696123
    dq  0.7071067812,  0.5555702330,  0.3826834324,  0.1950903220
    dq  0.0000000000, -0.1950903220, -0.3826834324, -0.5555702330
    dq -0.7071067812, -0.8314696123, -0.9238795325, -0.9807852804
    dq -1.0000000000, -0.9807852804, -0.9238795325, -0.8314696123
    dq -0.7071067812, -0.5555702330, -0.3826834324, -0.1950903220
    dq  0.0000000000,  0.1950903220,  0.3826834324,  0.5555702330
    dq  0.7071067812,  0.8314696123,  0.9238795325,  0.9807852804
svg_sin32:
    dq  0.0000000000,  0.1950903220,  0.3826834324,  0.5555702330
    dq  0.7071067812,  0.8314696123,  0.9238795325,  0.9807852804
    dq  1.0000000000,  0.9807852804,  0.9238795325,  0.8314696123
    dq  0.7071067812,  0.5555702330,  0.3826834324,  0.1950903220
    dq  0.0000000000, -0.1950903220, -0.3826834324, -0.5555702330
    dq -0.7071067812, -0.8314696123, -0.9238795325, -0.9807852804
    dq -1.0000000000, -0.9807852804, -0.9238795325, -0.8314696123
    dq -0.7071067812, -0.5555702330, -0.3826834324, -0.1950903220

; Tag names
st_svg:             db "svg"
st_g:               db "g"
st_a:               db "a"
st_rect:            db "rect"
st_circle:          db "circle"
st_ellipse:         db "ellipse"
st_line:            db "line"
st_polyline:        db "polyline"
st_polygon:         db "polygon"
st_path:            db "path"
st_text:            db "text"
st_use:             db "use"
st_defs:            db "defs"
st_style:           db "style"
st_clippath:        db "clipPath"
st_mask:            db "mask"
st_symbol:          db "symbol"
st_title:           db "title"
st_desc:            db "desc"
st_metadata:        db "metadata"
st_lingrad:         db "linearGradient"
st_radgrad:         db "radialGradient"
st_filter:          db "filter"
st_pattern:         db "pattern"
st_script:          db "script"
st_marker:          db "marker"

; Attribute names
sa_width:           db "width"
sa_height:          db "height"
sa_viewbox:         db "viewBox"
sa_par:             db "preserveAspectRatio"
sa_color:           db "color"
sa_fill:            db "fill"
sa_fill_rule:       db "fill-rule"
sa_stroke:          db "stroke"
sa_stroke_w:        db "stroke-width"
sa_opacity:         db "opacity"
sa_fill_op:         db "fill-opacity"
sa_stroke_op:       db "stroke-opacity"
sa_transform:       db "transform"
sa_style:           db "style"
sa_id:              db "id"
sa_href:            db "href"
sa_xlink_href:      db "xlink:href"
sa_x:               db "x"
sa_y:               db "y"
sa_rx:              db "rx"
sa_ry:              db "ry"
sa_cx:              db "cx"
sa_cy:              db "cy"
sa_r:               db "r"
sa_x1:              db "x1"
sa_y1:              db "y1"
sa_x2:              db "x2"
sa_y2:              db "y2"
sa_points:          db "points"
sa_d:               db "d"
sa_font_size:       db "font-size"

; Keyword values
sv_none:            db "none"
sv_transparent:     db "transparent"
sv_currentcolor:    db "currentColor"
sv_evenodd:         db "evenodd"
sv_nonzero:         db "nonzero"
sv_rgb:             db "rgb("
sv_rgba:            db "rgba("
sv_translate:       db "translate("
sv_translatex:      db "translateX("
sv_translatey:      db "translateY("
sv_scale:           db "scale("
sv_scalex:          db "scaleX("
sv_scaley:          db "scaleY("
sv_rotate:          db "rotate("
sv_matrix:          db "matrix("
sv_skewx:           db "skewX("
sv_skewy:           db "skewY("

; Unit suffixes
su_px:              db "px"
su_em:              db "em"
su_rem:             db "rem"
su_pt:              db "pt"
su_pc:              db "pc"
su_in:              db "in"
su_cm:              db "cm"
su_mm:              db "mm"

; Named SVG colors
sc_black:           db "black"
sc_white:           db "white"
sc_red:             db "red"
sc_green:           db "green"
sc_blue:            db "blue"
sc_yellow:          db "yellow"
sc_cyan:            db "cyan"
sc_aqua:            db "aqua"
sc_magenta:         db "magenta"
sc_fuchsia:         db "fuchsia"
sc_orange:          db "orange"
sc_purple:          db "purple"
sc_gray:            db "gray"
sc_grey:            db "grey"
sc_pink:            db "pink"
sc_gold:            db "gold"
sc_navy:            db "navy"
sc_teal:            db "teal"
sc_lime:            db "lime"
sc_silver:          db "silver"
sc_maroon:          db "maroon"
sc_olive:           db "olive"
sc_indigo:          db "indigo"
sc_coral:           db "coral"
sc_crimson:         db "crimson"
sc_steelblue:       db "steelblue"
sc_dodgerblue:      db "dodgerblue"
sc_tomato:          db "tomato"
sc_forestgreen:     db "forestgreen"
sc_lightgray:       db "lightgray"
sc_lightgrey:       db "lightgrey"
sc_darkgray:        db "darkgray"
sc_darkgrey:        db "darkgrey"
sc_dimgray:         db "dimgray"
sc_dimgrey:         db "dimgrey"
sc_brown:           db "brown"
sc_violet:          db "violet"
sc_skyblue:         db "skyblue"
sc_royalblue:       db "royalblue"
sc_slategray:       db "slategray"
sc_rebeccapurple:   db "rebeccapurple"
sc_darkblue:        db "darkblue"
sc_darkgreen:       db "darkgreen"
sc_darkred:         db "darkred"
sc_lightblue:       db "lightblue"
sc_lightgreen:      db "lightgreen"
sc_whitesmoke:      db "whitesmoke"

align 8
svg_named_colors:
    dq sc_black
    dd 0xFF000000, 5
    dq sc_white
    dd 0xFFFFFFFF, 5
    dq sc_red
    dd 0xFFFF0000, 3
    dq sc_green
    dd 0xFF008000, 5
    dq sc_blue
    dd 0xFF0000FF, 4
    dq sc_yellow
    dd 0xFFFFFF00, 6
    dq sc_cyan
    dd 0xFF00FFFF, 4
    dq sc_aqua
    dd 0xFF00FFFF, 4
    dq sc_magenta
    dd 0xFFFF00FF, 7
    dq sc_fuchsia
    dd 0xFFFF00FF, 7
    dq sc_orange
    dd 0xFFFFA500, 6
    dq sc_purple
    dd 0xFF800080, 6
    dq sc_gray
    dd 0xFF808080, 4
    dq sc_grey
    dd 0xFF808080, 4
    dq sc_pink
    dd 0xFFFFC0CB, 4
    dq sc_gold
    dd 0xFFFFD700, 4
    dq sc_navy
    dd 0xFF000080, 4
    dq sc_teal
    dd 0xFF008080, 4
    dq sc_lime
    dd 0xFF00FF00, 4
    dq sc_silver
    dd 0xFFC0C0C0, 6
    dq sc_maroon
    dd 0xFF800000, 6
    dq sc_olive
    dd 0xFF808000, 5
    dq sc_indigo
    dd 0xFF4B0082, 6
    dq sc_coral
    dd 0xFFFF7F50, 5
    dq sc_crimson
    dd 0xFFDC143C, 7
    dq sc_steelblue
    dd 0xFF4682B4, 9
    dq sc_dodgerblue
    dd 0xFF1E90FF, 10
    dq sc_tomato
    dd 0xFFFF6347, 6
    dq sc_forestgreen
    dd 0xFF228B22, 11
    dq sc_lightgray
    dd 0xFFD3D3D3, 9
    dq sc_lightgrey
    dd 0xFFD3D3D3, 9
    dq sc_darkgray
    dd 0xFFA9A9A9, 8
    dq sc_darkgrey
    dd 0xFFA9A9A9, 8
    dq sc_dimgray
    dd 0xFF696969, 7
    dq sc_dimgrey
    dd 0xFF696969, 7
    dq sc_brown
    dd 0xFFA52A2A, 5
    dq sc_violet
    dd 0xFFEE82EE, 6
    dq sc_skyblue
    dd 0xFF87CEEB, 7
    dq sc_royalblue
    dd 0xFF4169E1, 9
    dq sc_slategray
    dd 0xFF708090, 9
    dq sc_rebeccapurple
    dd 0xFF663399, 13
    dq sc_darkblue
    dd 0xFF00008B, 8
    dq sc_darkgreen
    dd 0xFF006400, 9
    dq sc_darkred
    dd 0xFF8B0000, 7
    dq sc_lightblue
    dd 0xFFADD8E6, 9
    dq sc_lightgreen
    dd 0xFF90EE90, 10
    dq sc_whitesmoke
    dd 0xFFF5F5F5, 10
%define SVG_NAMED_COUNT 47

; Skip-tag table: (ptr, len) pairs (16 bytes each)
align 8
svg_skip_tags:
    dq st_defs,     4
    dq st_style,    5
    dq st_clippath, 8
    dq st_mask,     4
    dq st_symbol,   6
    dq st_title,    5
    dq st_desc,     4
    dq st_metadata, 8
    dq st_lingrad,  14
    dq st_radgrad,  14
    dq st_filter,   6
    dq st_pattern,  7
    dq st_script,   6
    dq st_marker,   6
%define SVG_SKIP_TAG_COUNT 14

section .bss
align 8
g_svg_pixels:       resq 1
g_svg_scratch:      resq 1
g_svg_cur_doc:      resq 1
g_svg_xml_ptr:      resq 1
g_svg_xml_len:      resq 1
g_svg_em_px:        resq 1
g_svg_w:            resd 1
g_svg_h:            resd 1
g_svg_root_has_vb:  resd 1
g_svg_edge_cnt:     resd 1
g_svg_seg_cnt:      resd 1
g_svg_sp:           resd 1
g_svg_skip_dep:     resd 1
g_svg_use_dep:      resd 1
g_svg_elem_budget:  resd 1
g_svg_init_cc:      resd 1
g_svg_css_w:        resd 1
g_svg_css_h:        resd 1
g_svg_css_h_auto:   resd 1
g_svg_attr_cnt:     resd 1
alignb 16
g_svg_stack:        resb (SVG_MAX_DEPTH * SST_SIZE)
g_svg_attrs:        resb (SVG_MAX_ATTRS * XA_SIZE)

section .text

global svg_decode_xml, svg_render_dom_node

; ============================================================================
; Internal: _svg_deg_to_rad(xmm0=deg) -> xmm0=rad in (-2*pi, 2*pi)
; NaN/Inf-safe angle reduction modulo 360 degrees.
; ============================================================================
_svg_deg_to_rad:
    ucomisd xmm0, xmm0
    jp .zero
    movapd xmm1, xmm0
    andpd xmm1, [rel svg_sign_mask]
    ucomisd xmm1, [rel svg_d1e9]
    ja .zero
    movapd xmm1, xmm0
    divsd xmm1, [rel svg_d360]
    cvttsd2si rax, xmm1
    cvtsi2sd xmm1, rax
    mulsd xmm1, [rel svg_d360]
    subsd xmm0, xmm1
    mulsd xmm0, [rel svg_ddeg2rad]
    ret
.zero:
    xorpd xmm0, xmm0
    ret

; ============================================================================
; Internal: _svg_sincos(xmm0=radians) -> xmm0=sin, xmm1=cos
; Hardware x87 fsincos with NaN/range safety.
; ============================================================================
_svg_sincos:
    ucomisd xmm0, xmm0
    jp .zero
    movapd xmm1, xmm0
    andpd xmm1, [rel svg_sign_mask]
    ucomisd xmm1, [rel svg_d1e9]
    ja .zero
    sub rsp, 24
    movsd [rsp], xmm0
    fld qword [rsp]
    fsincos
    fstp qword [rsp + 8]        ; cos (ST0)
    fstp qword [rsp]            ; sin (ST1)
    movsd xmm0, [rsp]
    movsd xmm1, [rsp + 8]
    add rsp, 24
    ret
.zero:
    xorpd xmm0, xmm0
    movsd xmm1, [rel svg_d1]
    ret

; ============================================================================
; Internal: _svg_atan2(xmm0=y, xmm1=x) -> xmm0=atan2(y, x)
; Hardware x87 fpatan.
; ============================================================================
_svg_atan2:
    ucomisd xmm0, xmm0
    jp .zero
    ucomisd xmm1, xmm1
    jp .zero
    sub rsp, 24
    movsd [rsp], xmm0           ; y
    movsd [rsp + 8], xmm1       ; x
    fld qword [rsp]             ; ST0 = y
    fld qword [rsp + 8]         ; ST0 = x, ST1 = y
    fpatan                      ; ST0 = atan2(y, x)
    fstp qword [rsp]
    movsd xmm0, [rsp]
    add rsp, 24
    ret
.zero:
    xorpd xmm0, xmm0
    ret

; ============================================================================
; Internal: _svg_parse_double(rdi=ptr, rsi=len, rdx=out_consumed_ptr) -> xmm0
; Tight SVG number tokenizer: handles optional ws/comma, leading dot (.5),
; consecutive decimals (.5.25 -> 0.5, 0.25), sign-delimited numbers (10-5),
; scientific notation (1e-5), and safe overflow clamping to [-1e9, 1e9].
; Returns consumed bytes in *rdx (0 if no number found).
; ============================================================================
_svg_parse_double:
    xorpd xmm0, xmm0
    xor r8, r8                  ; pos = 0
.skip:
    cmp r8, rsi
    jae .no_num
    movzx eax, byte [rdi + r8]
    cmp al, ' '
    jbe .s_inc
    cmp al, ','
    je .s_inc
    jmp .chk_sign
.s_inc:
    inc r8
    jmp .skip

.chk_sign:
    xor r9d, r9d                ; neg = 0
    cmp al, '-'
    jne .chk_plus
    mov r9d, 1
    inc r8
    jmp .digits
.chk_plus:
    cmp al, '+'
    jne .digits
    inc r8

.digits:
    xor r10d, r10d              ; got_digit = 0
    movsd xmm1, [rel svg_d10]
    movsd xmm4, [rel svg_d1e15]
.int_loop:
    cmp r8, rsi
    jae .finish
    movzx eax, byte [rdi + r8]
    sub eax, '0'
    cmp eax, 9
    ja .chk_dot
    ucomisd xmm0, xmm4
    jae .int_skip_mul
    mulsd xmm0, xmm1
    cvtsi2sd xmm2, eax
    addsd xmm0, xmm2
.int_skip_mul:
    mov r10d, 1
    inc r8
    jmp .int_loop

.chk_dot:
    cmp byte [rdi + r8], '.'
    jne .chk_exp
    inc r8
    movsd xmm3, [rel svg_d01]   ; scale = 0.1
    xor ecx, ecx                ; frac_digits = 0
.frac_loop:
    cmp r8, rsi
    jae .finish
    movzx eax, byte [rdi + r8]
    sub eax, '0'
    cmp eax, 9
    ja .chk_exp
    cmp ecx, 18
    jae .frac_skip
    cvtsi2sd xmm2, eax
    mulsd xmm2, xmm3
    addsd xmm0, xmm2
    mulsd xmm3, [rel svg_d01]
    inc ecx
.frac_skip:
    mov r10d, 1
    inc r8
    jmp .frac_loop

.chk_exp:
    test r10d, r10d
    jz .no_num
    cmp r8, rsi
    jae .finish
    movzx eax, byte [rdi + r8]
    cmp al, 'e'
    je .try_exp
    cmp al, 'E'
    jne .finish
.try_exp:
    ; Only consume e/E if followed by [+-]?[0-9]
    mov r11, r8                 ; save pos before 'e'
    inc r8
    xor ecx, ecx                ; exp_neg = 0 (stored in bit 31)
    cmp r8, rsi
    jae .exp_revert
    movzx eax, byte [rdi + r8]
    cmp al, '-'
    jne .ep_p
    mov ecx, 1
    inc r8
    jmp .ep_chk_dig
.ep_p:
    cmp al, '+'
    jne .ep_chk_dig
    inc r8
.ep_chk_dig:
    cmp r8, rsi
    jae .exp_revert
    movzx eax, byte [rdi + r8]
    sub eax, '0'
    cmp eax, 9
    ja .exp_revert
    ; Valid exponent digits follow
    push rcx                    ; save exp_neg
    xor ecx, ecx                ; exp_val = 0
.ep_loop:
    cmp r8, rsi
    jae .ep_apply
    movzx eax, byte [rdi + r8]
    sub eax, '0'
    cmp eax, 9
    ja .ep_apply
    cmp ecx, 100
    jge .ep_skip
    imul ecx, 10
    add ecx, eax
.ep_skip:
    inc r8
    jmp .ep_loop
.ep_apply:
    pop r11                     ; r11 = exp_neg
    test ecx, ecx
    jz .finish
    test r11d, r11d
    jnz .ep_div
    cmp ecx, 20
    jle .ep_mul
    movsd xmm0, [rel svg_d1e9]
    jmp .finish
.ep_mul:
    mulsd xmm0, [rel svg_d10]
    dec ecx
    jnz .ep_mul
    jmp .finish
.ep_div:
    cmp ecx, 30
    jle .ep_div_loop
    xorpd xmm0, xmm0
    jmp .finish
.ep_div_loop:
    mulsd xmm0, [rel svg_d01]
    dec ecx
    jnz .ep_div_loop
    jmp .finish
.exp_revert:
    mov r8, r11

.finish:
    test r10d, r10d
    jz .no_num
    ; Clamp magnitude to 1e9 for safe int/bbox math
    minsd xmm0, [rel svg_d1e9]
    test r9d, r9d
    jz .ret_ok
    xorpd xmm2, xmm2
    subsd xmm2, xmm0
    movapd xmm0, xmm2
.ret_ok:
    test rdx, rdx
    jz .ret_now
    mov [rdx], r8
.ret_now:
    ret
.no_num:
    xorpd xmm0, xmm0
    test rdx, rdx
    jz .ret_now
    mov qword [rdx], 0
    ret

; ============================================================================
; Internal: _svg_parse_arc_flag(rdi=ptr, rsi=len, rdx=out_consumed_ptr) -> eax
; Parses a single SVG arc boolean flag ('0' or '1') after optional ws/commas.
; Handles compact flags with no separator (e.g., "015" -> 0, 1, then 5).
; Returns 0 or 1 on success, -1 on failure.
; ============================================================================
_svg_parse_arc_flag:
    xor r8, r8
.skip:
    cmp r8, rsi
    jae .fail
    movzx eax, byte [rdi + r8]
    cmp al, ' '
    jbe .inc
    cmp al, ','
    je .inc
    cmp al, '0'
    je .got0
    cmp al, '1'
    je .got1
    jmp .fail
.inc:
    inc r8
    jmp .skip
.got0:
    inc r8
    test rdx, rdx
    jz .r0
    mov [rdx], r8
.r0:
    xor eax, eax
    ret
.got1:
    inc r8
    test rdx, rdx
    jz .r1
    mov [rdx], r8
.r1:
    mov eax, 1
    ret
.fail:
    test rdx, rdx
    jz .rf
    mov qword [rdx], 0
.rf:
    mov eax, -1
    ret

; ============================================================================
; Internal: _svg_parse_length(rdi=ptr, rsi=len, xmm0=em_px) -> xmm0 (px or 0.0)
; Parses SVG/CSS length with px/em/rem/pt/pc/in/cm/mm; returns 0.0 for '%' or err.
; ============================================================================
_svg_parse_length:
    push rbx
    push r12
    push r13
    sub rsp, 32
    movsd [rsp + 16], xmm0      ; em_px
    mov r12, rdi
    mov r13, rsi
    lea rdx, [rsp]
    call _svg_parse_double
    mov rbx, [rsp]
    test rbx, rbx
    jz .zero
    ucomisd xmm0, [rel svg_d0]
    jbe .zero
    movsd [rsp + 8], xmm0       ; val

    ; Skip whitespace before unit suffix
.ws:
    cmp rbx, r13
    jae .ret_val
    cmp byte [r12 + rbx], ' '
    ja .chk_unit
    inc rbx
    jmp .ws

.chk_unit:
    mov rax, r13
    sub rax, rbx
    cmp byte [r12 + rbx], '%'
    je .zero

    cmp rax, 3
    jb .u2
    lea rdi, [r12 + rbx]
    lea rsi, [rel su_rem]
    mov edx, 3
    call str_casecmp
    test rax, rax
    jz .do_rem
    mov rax, r13
    sub rax, rbx
.u2:
    cmp rax, 2
    jb .ret_val
    lea rdi, [r12 + rbx]
    lea rsi, [rel su_em]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .do_em
    lea rdi, [r12 + rbx]
    lea rsi, [rel su_pt]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .do_pt
    lea rdi, [r12 + rbx]
    lea rsi, [rel su_pc]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .do_rem
    lea rdi, [r12 + rbx]
    lea rsi, [rel su_in]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .do_in
    lea rdi, [r12 + rbx]
    lea rsi, [rel su_cm]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .do_cm
    lea rdi, [r12 + rbx]
    lea rsi, [rel su_mm]
    mov edx, 2
    call str_casecmp
    test rax, rax
    jz .do_mm
    jmp .ret_val

.do_em:
    movsd xmm0, [rsp + 8]
    mulsd xmm0, [rsp + 16]
    jmp .done
.do_rem:
    movsd xmm0, [rsp + 8]
    mulsd xmm0, [rel svg_d16]
    jmp .done
.do_pt:
    movsd xmm0, [rsp + 8]
    mulsd xmm0, [rel svg_dpt2px]
    jmp .done
.do_in:
    movsd xmm0, [rsp + 8]
    mulsd xmm0, [rel svg_din2px]
    jmp .done
.do_cm:
    movsd xmm0, [rsp + 8]
    mulsd xmm0, [rel svg_dcm2px]
    jmp .done
.do_mm:
    movsd xmm0, [rsp + 8]
    mulsd xmm0, [rel svg_dmm2px]
    jmp .done
.ret_val:
    movsd xmm0, [rsp + 8]
    jmp .done
.zero:
    xorpd xmm0, xmm0
.done:
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_hex_nib(al) -> eax (0..15 or -1)
; ============================================================================
_svg_hex_nib:
    cmp al, '0'
    jb .bad
    cmp al, '9'
    jbe .d
    cmp al, 'a'
    jb .u
    cmp al, 'f'
    ja .bad
    movzx eax, al
    sub eax, 'a' - 10
    ret
.u:
    cmp al, 'A'
    jb .bad
    cmp al, 'F'
    ja .bad
    movzx eax, al
    sub eax, 'A' - 10
    ret
.d:
    movzx eax, al
    sub eax, '0'
    ret
.bad:
    mov eax, -1
    ret

; ============================================================================
; Internal: _svg_parse_color(rdi=ptr, rsi=len, rdx=out_argb) -> eax
;   Returns: 1=concrete color, 2=none/transparent, 3=currentColor, 0=fail
; ============================================================================
_svg_parse_color:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov rbx, rdx

    ; Trim whitespace
.tl:
    test rsi, rsi
    jz .fail
    cmp byte [rdi], ' '
    ja .tr
    inc rdi
    dec rsi
    jmp .tl
.tr:
    test rsi, rsi
    jz .fail
    cmp byte [rdi + rsi - 1], ' '
    ja .trimmed
    dec rsi
    jmp .tr
.trimmed:
    mov r12, rdi
    mov r13, rsi

    ; Check "none" / "transparent" / "currentColor"
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sv_none]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .ret_none
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sv_transparent]
    mov ecx, 11
    call str_eq_ci
    test eax, eax
    jnz .ret_none
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sv_currentcolor]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .ret_cc

    cmp byte [r12], '#'
    je .hex

    ; Check rgb( or rgba(
    cmp r13, 6
    jb .named
    mov rdi, r12
    lea rsi, [rel sv_rgb]
    mov edx, 4
    call str_casecmp
    test rax, rax
    jz .do_rgb
    mov rdi, r12
    lea rsi, [rel sv_rgba]
    mov edx, 5
    call str_casecmp
    test rax, rax
    jz .do_rgba
    jmp .named

.hex:
    cmp r13, 4
    je .hex3
    cmp r13, 5
    je .hex4
    cmp r13, 7
    je .hex6
    cmp r13, 9
    je .hex8
    jmp .fail

.hex3:
    mov al, [r12 + 1]
    call _svg_hex_nib
    test eax, eax
    js .fail
    imul r14d, eax, 17
    mov al, [r12 + 2]
    call _svg_hex_nib
    test eax, eax
    js .fail
    imul r15d, eax, 17
    mov al, [r12 + 3]
    call _svg_hex_nib
    test eax, eax
    js .fail
    imul eax, 17
    shl r14d, 16
    shl r15d, 8
    or eax, r14d
    or eax, r15d
    or eax, 0xFF000000
    jmp .ok

.hex4:
    mov al, [r12 + 4]
    call _svg_hex_nib
    test eax, eax
    js .fail
    imul ecx, eax, 17
    test ecx, ecx
    jz .ret_none
    shl ecx, 24
    mov [rsp + 16], ecx
    mov al, [r12 + 1]
    call _svg_hex_nib
    test eax, eax
    js .fail
    imul r14d, eax, 17
    mov al, [r12 + 2]
    call _svg_hex_nib
    test eax, eax
    js .fail
    imul r15d, eax, 17
    mov al, [r12 + 3]
    call _svg_hex_nib
    test eax, eax
    js .fail
    imul eax, 17
    shl r14d, 16
    shl r15d, 8
    or eax, r14d
    or eax, r15d
    or eax, [rsp + 16]
    jmp .ok

.hex6:
    xor ecx, ecx
    xor r14d, r14d
.h6:
    cmp ecx, 6
    jae .h6_ok
    mov al, [r12 + rcx + 1]
    call _svg_hex_nib
    test eax, eax
    js .fail
    shl r14d, 4
    or r14d, eax
    inc ecx
    jmp .h6
.h6_ok:
    mov eax, r14d
    or eax, 0xFF000000
    jmp .ok

.hex8:
    xor ecx, ecx
    xor r14d, r14d
.h8:
    cmp ecx, 8
    jae .h8_ok
    mov al, [r12 + rcx + 1]
    call _svg_hex_nib
    test eax, eax
    js .fail
    shl r14d, 4
    or r14d, eax
    inc ecx
    jmp .h8
.h8_ok:
    ; r14d = RRGGBBAA -> convert to AARRGGBB
    mov eax, r14d
    and eax, 0xFF
    test eax, eax
    jz .ret_none
    shl eax, 24
    shr r14d, 8
    or eax, r14d
    jmp .ok

.do_rgb:
    mov r14, 4
    mov dword [rsp + 16], 255   ; alpha = 255
    jmp .rgb_go
.do_rgba:
    mov r14, 5
    mov dword [rsp + 16], 255
.rgb_go:
    xor r15d, r15d
.rgb_loop:
    cmp r15d, 3
    jae .rgb_opt_a
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    lea rdx, [rsp + 24]
    call _svg_parse_double
    mov rax, [rsp + 24]
    test rax, rax
    jz .fail
    add r14, rax
    cvttsd2si eax, xmm0
    test eax, eax
    jns .rc_hi
    xor eax, eax
.rc_hi:
    cmp eax, 255
    jle .rc_st
    mov eax, 255
.rc_st:
    mov [rsp + r15 * 4], eax
    inc r15d
    jmp .rgb_loop

.rgb_opt_a:
    ; Skip optional '/' separator (CSS Color 4 rgb(r g b / a))
.rgb_sep:
    cmp r14, r13
    jae .rgb_pack
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .rs_inc
    cmp al, ','
    je .rs_inc
    cmp al, '/'
    je .rs_inc
    jmp .rgb_a_parse
.rs_inc:
    inc r14
    jmp .rgb_sep
.rgb_a_parse:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    lea rdx, [rsp + 24]
    call _svg_parse_double
    cmp qword [rsp + 24], 0
    je .rgb_pack
    maxsd xmm0, [rel svg_d0]
    minsd xmm0, [rel svg_d1]
    mulsd xmm0, [rel svg_d255]
    addsd xmm0, [rel svg_dhalf]
    cvttsd2si eax, xmm0
    test eax, eax
    jle .ret_none
    cmp eax, 255
    jle .ra_ok
    mov eax, 255
.ra_ok:
    mov [rsp + 16], eax

.rgb_pack:
    mov eax, [rsp + 16]
    shl eax, 24
    mov ecx, [rsp]
    shl ecx, 16
    or eax, ecx
    mov ecx, [rsp + 4]
    shl ecx, 8
    or eax, ecx
    or eax, [rsp + 8]
    jmp .ok

.named:
    xor r14d, r14d
    lea r15, [rel svg_named_colors]
.nloop:
    cmp r14d, SVG_NAMED_COUNT
    jae .fail
    mov rax, r14
    shl rax, 4
    mov ecx, [r15 + rax + 12]
    cmp rcx, r13
    jne .nnext
    mov rdi, r12
    mov rsi, [r15 + rax]
    mov rdx, r13
    call str_casecmp
    test rax, rax
    jz .nhit
.nnext:
    inc r14d
    jmp .nloop
.nhit:
    mov rax, r14
    shl rax, 4
    mov eax, [r15 + rax + 8]
    jmp .ok

.ok:
    test rbx, rbx
    jz .ok1
    mov [rbx], eax
.ok1:
    mov eax, 1
    jmp .ret
.ret_none:
    mov eax, 2
    jmp .ret
.ret_cc:
    mov eax, 3
    jmp .ret
.fail:
    xor eax, eax
.ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_blend_pixel(edi=x, esi=y, edx=rgb_argb, ecx=alpha_0_255)
; Porter-Duff source-over alpha blend onto g_svg_pixels[y*w + x].
; ============================================================================
_svg_blend_pixel:
    test edi, edi
    js .done
    cmp edi, [rel g_svg_w]
    jge .done
    test esi, esi
    js .done
    cmp esi, [rel g_svg_h]
    jge .done
    test ecx, ecx
    jle .done
    cmp ecx, 255
    jle .a_ok
    mov ecx, 255
.a_ok:
    mov eax, esi
    imul eax, [rel g_svg_w]
    add eax, edi
    mov r8, [rel g_svg_pixels]
    lea r8, [r8 + rax * 4]

    cmp ecx, 255
    jne .blend
    or edx, 0xFF000000
    mov [r8], edx
    ret

.blend:
    mov r9d, [r8]               ; dst BGRA
    mov r10d, r9d
    shr r10d, 24                ; dst_a
    test r10d, r10d
    jnz .blend_over
    ; Destination is fully transparent: store straight RGBA with alpha=ecx
    mov eax, edx
    and eax, 0x00FFFFFF
    shl ecx, 24
    or eax, ecx
    mov [r8], eax
    ret

.blend_over:
    mov r11d, 255
    sub r11d, ecx               ; inv_a = 255 - sa

    ; Blue
    mov eax, edx
    and eax, 0xFF
    imul eax, ecx
    mov edi, r9d
    and edi, 0xFF
    imul edi, r11d
    add eax, edi
    add eax, 127
    mov esi, eax
    shr esi, 8
    lea eax, [eax + esi + 1]
    shr eax, 8
    mov esi, eax

    ; Green
    mov eax, edx
    shr eax, 8
    and eax, 0xFF
    imul eax, ecx
    mov edi, r9d
    shr edi, 8
    and edi, 0xFF
    imul edi, r11d
    add eax, edi
    add eax, 127
    mov edi, eax
    shr edi, 8
    lea eax, [eax + edi + 1]
    shr eax, 8
    shl eax, 8
    or esi, eax

    ; Red
    mov eax, edx
    shr eax, 16
    and eax, 0xFF
    imul eax, ecx
    mov edi, r9d
    shr edi, 16
    and edi, 0xFF
    imul edi, r11d
    add eax, edi
    add eax, 127
    mov edi, eax
    shr edi, 8
    lea eax, [eax + edi + 1]
    shr eax, 8
    shl eax, 16
    or esi, eax

    ; Alpha
    mov eax, r10d
    imul eax, r11d
    add eax, 127
    mov edi, eax
    shr edi, 8
    lea eax, [eax + edi + 1]
    shr eax, 8
    add eax, ecx
    cmp eax, 255
    jle .oa_ok
    mov eax, 255
.oa_ok:
    shl eax, 24
    or esi, eax
    mov [r8], esi
.done:
    ret

; ============================================================================
; Internal: _svg_cur_state() -> rax = &g_svg_stack[g_svg_sp]
; ============================================================================
_svg_cur_state:
    mov eax, [rel g_svg_sp]
    shl rax, 7                  ; * 128 (SST_SIZE)
    lea rcx, [rel g_svg_stack]
    add rax, rcx
    ret

; ============================================================================
; Internal: _svg_push_state() / _svg_pop_state()
; ============================================================================
_svg_push_state:
    mov eax, [rel g_svg_sp]
    lea ecx, [eax + 1]
    cmp ecx, SVG_MAX_DEPTH
    jge .done
    shl rax, 7
    lea rdx, [rel g_svg_stack]
    lea rsi, [rdx + rax]
    lea rdi, [rsi + SST_SIZE]
    mov edx, SST_SIZE
    push rcx
    call mem_copy
    pop rcx
    mov [rel g_svg_sp], ecx
.done:
    ret

_svg_pop_state:
    mov eax, [rel g_svg_sp]
    test eax, eax
    jle .done
    dec eax
    mov [rel g_svg_sp], eax
.done:
    ret

; ============================================================================
; Internal: _svg_mul_matrix(xmm0=ta, xmm1=tb, xmm2=tc, xmm3=td, xmm4=te, xmm5=tf)
; Post-multiplies current state's 2D affine matrix M = M * T.
;   a' = a*ta + c*tb    c' = a*tc + c*td    e' = a*te + c*tf + e
;   b' = b*ta + d*tb    d' = b*tc + d*td    f' = b*te + d*tf + f
; ============================================================================
_svg_mul_matrix:
    call _svg_cur_state
    movsd xmm6, [rax + SST_A]
    movsd xmm7, [rax + SST_B]
    movsd xmm8, [rax + SST_C]
    movsd xmm9, [rax + SST_D]

    ; a' = a*ta + c*tb
    movapd xmm10, xmm6
    mulsd xmm10, xmm0
    movapd xmm11, xmm8
    mulsd xmm11, xmm1
    addsd xmm10, xmm11
    movsd [rax + SST_A], xmm10

    ; b' = b*ta + d*tb
    movapd xmm10, xmm7
    mulsd xmm10, xmm0
    movapd xmm11, xmm9
    mulsd xmm11, xmm1
    addsd xmm10, xmm11
    movsd [rax + SST_B], xmm10

    ; c' = a*tc + c*td
    movapd xmm10, xmm6
    mulsd xmm10, xmm2
    movapd xmm11, xmm8
    mulsd xmm11, xmm3
    addsd xmm10, xmm11
    movsd [rax + SST_C], xmm10

    ; d' = b*tc + d*td
    movapd xmm10, xmm7
    mulsd xmm10, xmm2
    movapd xmm11, xmm9
    mulsd xmm11, xmm3
    addsd xmm10, xmm11
    movsd [rax + SST_D], xmm10

    ; e' = a*te + c*tf + e
    movapd xmm10, xmm6
    mulsd xmm10, xmm4
    movapd xmm11, xmm8
    mulsd xmm11, xmm5
    addsd xmm10, xmm11
    addsd xmm10, [rax + SST_E]
    movsd [rax + SST_E], xmm10

    ; f' = b*te + d*tf + f
    movapd xmm10, xmm7
    mulsd xmm10, xmm4
    movapd xmm11, xmm9
    mulsd xmm11, xmm5
    addsd xmm10, xmm11
    addsd xmm10, [rax + SST_F]
    movsd [rax + SST_F], xmm10
    ret

; ============================================================================
; Internal: _svg_xform_pt(xmm0=x, xmm1=y) -> xmm0=tx, xmm1=ty
; Applies active state's 2D affine matrix (a,b,c,d,e,f).
; ============================================================================
_svg_xform_pt:
    call _svg_cur_state
    movapd xmm2, xmm0
    mulsd xmm2, [rax + SST_A]
    movapd xmm3, xmm1
    mulsd xmm3, [rax + SST_C]
    addsd xmm2, xmm3
    addsd xmm2, [rax + SST_E]

    mulsd xmm0, [rax + SST_B]
    mulsd xmm1, [rax + SST_D]
    addsd xmm1, xmm0
    addsd xmm1, [rax + SST_F]
    movapd xmm0, xmm2
    ret

; ============================================================================
; Internal: _svg_add_seg(xmm0=x0, xmm1=y0, xmm2=x1, xmm3=y1)
; Transforms endpoints via active 2D affine matrix and appends to both fill
; edge list (if non-horizontal) and stroke segment list. Rejects NaN coords.
; ============================================================================
_svg_add_seg:
    call _svg_cur_state
    ; Transform (x0, y0) -> (xmm4, xmm5)
    movapd xmm4, xmm0
    mulsd xmm4, [rax + SST_A]
    movapd xmm6, xmm1
    mulsd xmm6, [rax + SST_C]
    addsd xmm4, xmm6
    addsd xmm4, [rax + SST_E]

    movapd xmm5, xmm0
    mulsd xmm5, [rax + SST_B]
    movapd xmm6, xmm1
    mulsd xmm6, [rax + SST_D]
    addsd xmm5, xmm6
    addsd xmm5, [rax + SST_F]

    ; Transform (x1, y1) -> (xmm6, xmm7)
    movapd xmm6, xmm2
    mulsd xmm6, [rax + SST_A]
    movapd xmm7, xmm3
    mulsd xmm7, [rax + SST_C]
    addsd xmm6, xmm7
    addsd xmm6, [rax + SST_E]

    mulsd xmm2, [rax + SST_B]
    mulsd xmm3, [rax + SST_D]
    addsd xmm2, xmm3
    addsd xmm2, [rax + SST_F]

    movapd xmm0, xmm4
    movapd xmm1, xmm5
    movapd xmm3, xmm2
    movapd xmm2, xmm6

    ; Reject NaN coordinates
    ucomisd xmm0, xmm0
    jp .done
    ucomisd xmm1, xmm1
    jp .done
    ucomisd xmm2, xmm2
    jp .done
    ucomisd xmm3, xmm3
    jp .done

    mov r8, [rel g_svg_scratch]
    ; Append to stroke segments list
    mov eax, [rel g_svg_seg_cnt]
    cmp eax, SVG_MAX_SEGS
    jae .chk_fill_edge
    movsxd rdx, eax
    shl rdx, 5
    lea r9, [r8 + SSCR_SEGS + rdx]
    movsd [r9], xmm0
    movsd [r9 + 8], xmm1
    movsd [r9 + 16], xmm2
    movsd [r9 + 24], xmm3
    inc eax
    mov [rel g_svg_seg_cnt], eax

.chk_fill_edge:
    ucomisd xmm1, xmm3
    je .done
    mov eax, [rel g_svg_edge_cnt]
    cmp eax, SVG_MAX_EDGES
    jae .done
    mov cl, 1
    ucomisd xmm3, xmm1
    ja .store_edge
    mov cl, -1
    movapd xmm4, xmm0
    movapd xmm0, xmm2
    movapd xmm2, xmm4
    movapd xmm4, xmm1
    movapd xmm1, xmm3
    movapd xmm3, xmm4
.store_edge:
    movsxd rdx, eax
    mov [r8 + SSCR_EDIR + rdx], cl
    shl rdx, 5
    lea r9, [r8 + SSCR_EDGES + rdx]
    movsd [r9], xmm0
    movsd [r9 + 8], xmm1
    movsd [r9 + 16], xmm2
    movsd [r9 + 24], xmm3
    inc eax
    mov [rel g_svg_edge_cnt], eax
.done:
    ret

; ============================================================================
; Internal: _svg_fill_edges()
; Scanline-rasterizes collected SSCR_EDGES with 4x vertical supersampling
; + analytic horizontal AA using active state's fill color, opacity, and
; fill-rule (nonzero or evenodd).
; ============================================================================
_svg_fill_edges:
    call _svg_cur_state
    cmp byte [rax + SST_HAS_FILL], 0
    je .ret_now
    cmp dword [rel g_svg_edge_cnt], 0
    je .ret_now

    ; Resolve effective fill color (currentColor if SST_FILL_IS_CC)
    mov ecx, [rax + SST_FILL_COL]
    cmp byte [rax + SST_FILL_IS_CC], 0
    je .fc_ok
    mov ecx, [rax + SST_CUR_COLOR]
.fc_ok:
    mov edx, ecx
    shr edx, 24
    test edx, edx
    jz .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; 6 pushes + ret + 72 = 128 (16-byte aligned)

    mov r12d, [rel g_svg_edge_cnt]
    mov rbx, [rel g_svg_scratch]
    mov [rbp - 48], ecx         ; fill_col
    movzx r8d, byte [rax + SST_FILL_RULE]
    mov [rbp - 72], r8d         ; fill_rule (0=nonzero, 1=evenodd)

    cvtsi2sd xmm0, edx          ; col_alpha (0..255)
    mulsd xmm0, [rax + SST_OPACITY]
    mulsd xmm0, [rax + SST_FILL_OP]
    movsd [rbp - 56], xmm0      ; alpha_scale = opacity * fill_op * col_a

    ; Find min_y / max_y across edges to avoid scanning empty rows
    mov r14d, [rel g_svg_h]     ; y_min = h
    xor r15d, r15d              ; y_max = 0
    xor ecx, ecx
    lea r9, [rbx + SSCR_EDGES]
.bb_y:
    cmp ecx, r12d
    jae .bb_y_done
    movsd xmm0, [r9 + 8]
    maxsd xmm0, [rel svg_dneg1]
    minsd xmm0, [rel svg_d600]
    cvttsd2si eax, xmm0
    dec eax
    cmp eax, r14d
    jge .bby1
    mov r14d, eax
.bby1:
    movsd xmm0, [r9 + 24]
    maxsd xmm0, [rel svg_dneg1]
    minsd xmm0, [rel svg_d600]
    cvttsd2si eax, xmm0
    add eax, 2
    cmp eax, r15d
    jle .bby2
    mov r15d, eax
.bby2:
    add r9, 32
    inc ecx
    jmp .bb_y
.bb_y_done:
    test r14d, r14d
    jns .ym0
    xor r14d, r14d
.ym0:
    cmp r15d, [rel g_svg_h]
    jle .ym1
    mov r15d, [rel g_svg_h]
.ym1:
    mov [rbp - 60], r14d        ; cur_y
    mov [rbp - 64], r15d        ; y_end

.row_loop:
    mov eax, [rbp - 60]
    cmp eax, [rbp - 64]
    jge .done

    ; Clear coverage row [0..w-1]
    xorpd xmm0, xmm0
    mov ecx, [rel g_svg_w]
    lea r9, [rbx + SSCR_COV]
.clr_cov:
    movsd [r9], xmm0
    add r9, 8
    dec ecx
    jnz .clr_cov

    ; 4 vertical subsamples
    mov dword [rbp - 68], 0
.sub_loop:
    mov eax, [rbp - 68]
    cmp eax, 4
    jge .emit_row

    cvtsi2sd xmm8, dword [rbp - 60]
    lea rdx, [rel svg_sub_y]
    addsd xmm8, [rdx + rax * 8]

    xor r13d, r13d              ; isect_cnt
    xor ecx, ecx
    lea r9, [rbx + SSCR_EDGES]
    lea r10, [rbx + SSCR_EDIR]
.escan:
    cmp ecx, r12d
    jae .esort
    movsd xmm1, [r9 + 8]
    ucomisd xmm8, xmm1
    jb .enext
    movsd xmm3, [r9 + 24]
    ucomisd xmm8, xmm3
    jae .enext
    cmp r13d, SVG_MAX_ISECTS
    jae .esort

    movsd xmm0, [r9]
    movsd xmm2, [r9 + 16]
    subsd xmm2, xmm0
    movsd xmm4, xmm8
    subsd xmm4, xmm1
    subsd xmm3, xmm1
    mulsd xmm2, xmm4
    divsd xmm2, xmm3
    addsd xmm0, xmm2
    movsd [rbx + SSCR_ISECT_X + r13 * 8], xmm0
    movsx eax, byte [r10 + rcx]
    mov [rbx + SSCR_ISECT_DIR + r13 * 4], eax
    inc r13d
.enext:
    add r9, 32
    inc ecx
    jmp .escan

.esort:
    cmp r13d, 2
    jl .next_sub
    mov ecx, 1
.io:
    cmp ecx, r13d
    jae .spans
    movsd xmm0, [rbx + SSCR_ISECT_X + rcx * 8]
    mov edx, [rbx + SSCR_ISECT_DIR + rcx * 4]
    movsxd rax, ecx
    dec rax
.ii:
    test rax, rax
    js .ip
    movsd xmm1, [rbx + SSCR_ISECT_X + rax * 8]
    ucomisd xmm1, xmm0
    jbe .ip
    movsd [rbx + SSCR_ISECT_X + rax * 8 + 8], xmm1
    mov r8d, [rbx + SSCR_ISECT_DIR + rax * 4]
    mov [rbx + SSCR_ISECT_DIR + rax * 4 + 4], r8d
    dec rax
    jmp .ii
.ip:
    movsd [rbx + SSCR_ISECT_X + rax * 8 + 8], xmm0
    mov [rbx + SSCR_ISECT_DIR + rax * 4 + 4], edx
    inc ecx
    jmp .io

.spans:
    xor r14d, r14d              ; winding
    xor ecx, ecx
    mov r15d, [rel g_svg_w]
    cvtsi2sd xmm9, r15d
    xorpd xmm10, xmm10
    movsd xmm11, [rel svg_dquarter]
.sloop:
    lea eax, [ecx + 1]
    cmp eax, r13d
    jae .next_sub
    add r14d, [rbx + SSCR_ISECT_DIR + rcx * 4]
    cmp dword [rbp - 72], 0
    je .chk_nz
    test r14d, 1                ; evenodd parity
    jz .snext
    jmp .do_span
.chk_nz:
    test r14d, r14d             ; nonzero winding
    jz .snext
.do_span:
    movsd xmm0, [rbx + SSCR_ISECT_X + rcx * 8]
    movsd xmm1, [rbx + SSCR_ISECT_X + rcx * 8 + 8]
    maxsd xmm0, xmm10
    minsd xmm0, xmm9
    maxsd xmm1, xmm10
    minsd xmm1, xmm9
    ucomisd xmm1, xmm0
    jbe .snext
    cvttsd2si r8d, xmm0
    cvttsd2si r9d, xmm1
    cmp r8d, r15d
    jge .snext
    cmp r8d, r9d
    jne .smulti
    movsd xmm2, xmm1
    subsd xmm2, xmm0
    mulsd xmm2, xmm11
    addsd xmm2, [rbx + SSCR_COV + r8 * 8]
    movsd [rbx + SSCR_COV + r8 * 8], xmm2
    jmp .snext
.smulti:
    lea eax, [r8d + 1]
    cvtsi2sd xmm2, eax
    subsd xmm2, xmm0
    mulsd xmm2, xmm11
    addsd xmm2, [rbx + SSCR_COV + r8 * 8]
    movsd [rbx + SSCR_COV + r8 * 8], xmm2
    mov r10d, r9d
    cmp r10d, r15d
    jle .smid
    mov r10d, r15d
.smid:
    cmp eax, r10d
    jge .sr
    movsd xmm2, [rbx + SSCR_COV + rax * 8]
    addsd xmm2, xmm11
    movsd [rbx + SSCR_COV + rax * 8], xmm2
    inc eax
    jmp .smid
.sr:
    cmp r9d, r15d
    jge .snext
    cvtsi2sd xmm2, r9d
    movsd xmm3, xmm1
    subsd xmm3, xmm2
    mulsd xmm3, xmm11
    addsd xmm3, [rbx + SSCR_COV + r9 * 8]
    movsd [rbx + SSCR_COV + r9 * 8], xmm3
.snext:
    inc ecx
    jmp .sloop

.next_sub:
    inc dword [rbp - 68]
    jmp .sub_loop

.emit_row:
    xor r14d, r14d              ; x = 0..w-1
    mov r15d, [rel g_svg_w]
.px_loop:
    cmp r14d, r15d
    jge .next_row
    movsd xmm0, [rbx + SSCR_COV + r14 * 8]
    ucomisd xmm0, [rel svg_d0]
    jbe .px_next
    mulsd xmm0, [rbp - 56]      ; cov * alpha_scale
    addsd xmm0, [rel svg_dhalf]
    cvttsd2si ecx, xmm0
    test ecx, ecx
    jle .px_next
    mov edi, r14d
    mov esi, [rbp - 60]
    mov edx, [rbp - 48]
    call _svg_blend_pixel
.px_next:
    inc r14d
    jmp .px_loop

.next_row:
    inc dword [rbp - 60]
    jmp .row_loop

.done:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ============================================================================
; Internal: _svg_stroke_segs()
; Draws anti-aliased thick capsules for all segments in SSCR_SEGS.
; Computes accurate matrix column-norm scale under rotation/scale.
; ============================================================================
_svg_stroke_segs:
    call _svg_cur_state
    cmp byte [rax + SST_HAS_STROKE], 0
    je .ret_now
    cmp dword [rel g_svg_seg_cnt], 0
    je .ret_now
    movsd xmm0, [rax + SST_STROKE_W]
    ucomisd xmm0, [rel svg_d0]
    jbe .ret_now

    ; Resolve stroke color (currentColor if SST_STROKE_IS_CC)
    mov ecx, [rax + SST_STROKE_COL]
    cmp byte [rax + SST_STROKE_IS_CC], 0
    je .sc_ok
    mov ecx, [rax + SST_CUR_COLOR]
.sc_ok:
    mov edx, ecx
    shr edx, 24
    test edx, edx
    jz .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 104                ; 6 pushes + ret + 104 = 160 (16-byte aligned)

    mov [rbp - 48], ecx         ; stroke_col

    ; Matrix scale = 0.5 * (sqrt(a^2 + b^2) + sqrt(c^2 + d^2))
    movsd xmm1, [rax + SST_A]
    mulsd xmm1, xmm1
    movsd xmm2, [rax + SST_B]
    mulsd xmm2, xmm2
    addsd xmm1, xmm2
    sqrtsd xmm1, xmm1

    movsd xmm2, [rax + SST_C]
    mulsd xmm2, xmm2
    movsd xmm3, [rax + SST_D]
    mulsd xmm3, xmm3
    addsd xmm2, xmm3
    sqrtsd xmm2, xmm2

    addsd xmm1, xmm2
    mulsd xmm1, [rel svg_dhalf] ; avg_scale
    mulsd xmm0, xmm1
    mulsd xmm0, [rel svg_dhalf] ; half_w = stroke_w * avg_scale * 0.5
    maxsd xmm0, [rel svg_dquarter]
    minsd xmm0, [rel svg_d64]   ; cap radius at 64px for fuzz safety
    movsd [rbp - 56], xmm0      ; radius (half_w)

    cvtsi2sd xmm1, edx          ; col_a
    mulsd xmm1, [rax + SST_OPACITY]
    mulsd xmm1, [rax + SST_STROKE_OP]
    movsd [rbp - 64], xmm1      ; alpha_scale

    mov rbx, [rel g_svg_scratch]
    xor r12d, r12d              ; seg_idx
.seg_loop:
    cmp r12d, [rel g_svg_seg_cnt]
    jge .done

    mov rax, r12
    shl rax, 5
    lea r9, [rbx + SSCR_SEGS + rax]
    movsd xmm0, [r9]            ; x0
    movsd xmm1, [r9 + 8]        ; y0
    movsd xmm2, [r9 + 16]       ; x1
    movsd xmm3, [r9 + 24]       ; y1
    movsd [rbp - 72], xmm0
    movsd [rbp - 80], xmm1
    movsd xmm4, xmm2
    subsd xmm4, xmm0
    movsd xmm5, xmm3
    subsd xmm5, xmm1
    movsd [rbp - 88], xmm4      ; dx
    movsd [rbp - 96], xmm5      ; dy
    movsd xmm6, xmm4
    mulsd xmm6, xmm4
    movsd xmm7, xmm5
    mulsd xmm7, xmm5
    addsd xmm6, xmm7            ; len2
    movsd [rbp - 104], xmm6

    ; Bounding box [bx0..bx1] x [by0..by1], clamped safely before int cast
    movsd xmm6, xmm0
    minsd xmm6, xmm2
    subsd xmm6, [rbp - 56]
    subsd xmm6, [rel svg_d1]
    maxsd xmm6, [rel svg_dneg1]
    minsd xmm6, [rel svg_d800]
    cvttsd2si r13d, xmm6        ; bx0

    movsd xmm6, xmm0
    maxsd xmm6, xmm2
    addsd xmm6, [rbp - 56]
    addsd xmm6, [rel svg_d2]
    maxsd xmm6, [rel svg_dneg1]
    minsd xmm6, [rel svg_d800]
    cvttsd2si r14d, xmm6        ; bx1

    movsd xmm6, xmm1
    minsd xmm6, xmm3
    subsd xmm6, [rbp - 56]
    subsd xmm6, [rel svg_d1]
    maxsd xmm6, [rel svg_dneg1]
    minsd xmm6, [rel svg_d600]
    cvttsd2si r15d, xmm6        ; by0

    movsd xmm6, xmm1
    maxsd xmm6, xmm3
    addsd xmm6, [rbp - 56]
    addsd xmm6, [rel svg_d2]
    maxsd xmm6, [rel svg_dneg1]
    minsd xmm6, [rel svg_d600]
    cvttsd2si ecx, xmm6         ; by1

    test r13d, r13d
    jns .bx0_ok
    xor r13d, r13d
.bx0_ok:
    cmp r14d, [rel g_svg_w]
    jle .bx1_ok
    mov r14d, [rel g_svg_w]
.bx1_ok:
    test r15d, r15d
    jns .by0_ok
    xor r15d, r15d
.by0_ok:
    cmp ecx, [rel g_svg_h]
    jle .by1_ok
    mov ecx, [rel g_svg_h]
.by1_ok:
    mov [rbp - 112], r13d       ; bx0
    mov [rbp - 116], r14d       ; bx1
    mov [rbp - 120], ecx        ; by1

.py_loop:
    cmp r15d, [rbp - 120]
    jge .seg_next
    mov r13d, [rbp - 112]
.px_loop:
    cmp r13d, [rbp - 116]
    jge .py_next

    cvtsi2sd xmm0, r13d
    addsd xmm0, [rel svg_dhalf]
    subsd xmm0, [rbp - 72]      ; vx
    cvtsi2sd xmm1, r15d
    addsd xmm1, [rel svg_dhalf]
    subsd xmm1, [rbp - 80]      ; vy

    xorpd xmm2, xmm2            ; t = 0
    movsd xmm3, [rbp - 104]     ; len2
    ucomisd xmm3, [rel svg_d0]
    jbe .got_t
    movsd xmm2, xmm0
    mulsd xmm2, [rbp - 88]
    movsd xmm4, xmm1
    mulsd xmm4, [rbp - 96]
    addsd xmm2, xmm4
    divsd xmm2, xmm3
    maxsd xmm2, [rel svg_d0]
    minsd xmm2, [rel svg_d1]
.got_t:
    movsd xmm4, xmm2
    mulsd xmm4, [rbp - 88]
    subsd xmm0, xmm4
    movsd xmm5, xmm2
    mulsd xmm5, [rbp - 96]
    subsd xmm1, xmm5
    mulsd xmm0, xmm0
    mulsd xmm1, xmm1
    addsd xmm0, xmm1
    sqrtsd xmm0, xmm0           ; dist

    movsd xmm1, [rbp - 56]
    addsd xmm1, [rel svg_dhalf]
    subsd xmm1, xmm0
    ucomisd xmm1, [rel svg_d0]
    jbe .px_next
    minsd xmm1, [rel svg_d1]
    mulsd xmm1, [rbp - 64]
    addsd xmm1, [rel svg_dhalf]
    cvttsd2si ecx, xmm1
    test ecx, ecx
    jle .px_next
    mov edi, r13d
    mov esi, r15d
    mov edx, [rbp - 48]
    call _svg_blend_pixel

.px_next:
    inc r13d
    jmp .px_loop
.py_next:
    inc r15d
    jmp .py_loop

.seg_next:
    inc r12d
    jmp .seg_loop

.done:
    add rsp, 104
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ============================================================================
; Internal: _svg_is_skip_tag(rdi=tag_ptr, rsi=tag_len) -> eax (1 if skip, 0 no)
; ============================================================================
_svg_is_skip_tag:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    xor ebx, ebx
    lea r14, [rel svg_skip_tags]
.loop:
    cmp ebx, SVG_SKIP_TAG_COUNT
    jae .no
    mov rax, rbx
    shl rax, 4
    mov rcx, [r14 + rax + 8]
    cmp rcx, r13
    jne .next
    mov rdi, r12
    mov rsi, r13
    mov rdx, [r14 + rax]
    call str_eq_ci
    test eax, eax
    jnz .yes
.next:
    inc ebx
    jmp .loop
.yes:
    mov eax, 1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.no:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_find_attr(rdi=name_ptr, esi=name_len, rdx=out_vp, rcx=out_vl) -> eax (1/0)
; ============================================================================
_svg_find_attr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13d, esi
    mov r14, rdx
    mov r15, rcx
    xor ebx, ebx
.loop:
    cmp ebx, [rel g_svg_attr_cnt]
    jae .miss
    mov rax, rbx
    shl rax, 5
    lea r8, [rel g_svg_attrs]
    add r8, rax
    push r8
    mov rdi, [r8 + XA_NPTR]
    mov rsi, [r8 + XA_NLEN]
    mov rdx, r12
    mov ecx, r13d
    call str_eq_ci
    pop r8
    test eax, eax
    jnz .hit
    inc ebx
    jmp .loop
.hit:
    test r14, r14
    jz .hl
    mov rax, [r8 + XA_VPTR]
    mov [r14], rax
.hl:
    test r15, r15
    jz .hret
    mov rax, [r8 + XA_VLEN]
    mov [r15], rax
.hret:
    mov eax, 1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.miss:
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_attr_double(rdi=name, esi=nlen, xmm0=default) -> xmm0
; ============================================================================
_svg_attr_double:
    sub rsp, 40
    movsd [rsp + 24], xmm0
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call _svg_find_attr
    test eax, eax
    jz .def
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rsp + 16]
    call _svg_parse_double
    cmp qword [rsp + 16], 0
    je .def
    add rsp, 40
    ret
.def:
    movsd xmm0, [rsp + 24]
    add rsp, 40
    ret

; ============================================================================
; Internal: _svg_apply_transform(rdi=str, rsi=len)
; Parses translate/translateX/translateY/scale/scaleX/scaleY/rotate/matrix/
; skewX/skewY chains into current state's 2D affine matrix.
; ============================================================================
_svg_apply_transform:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 88                 ; 4 pushes + ret + 88 = 128 (16-byte aligned)
    ; [rsp]=cons, [rsp+8..55]=v0..v5, [rsp+56]=sin, [rsp+64]=cos
    mov r12, rdi
    mov r13, rsi
    xor r14, r14                ; pos

.loop:
    cmp r14, r13
    jae .done
    mov rax, r13
    sub rax, r14

    ; Check "translate(" (10)
    cmp rax, 10
    jb .chk_tx
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_translate]
    mov edx, 10
    call str_casecmp
    test rax, rax
    jnz .chk_tx
    add r14, 10
    call .tr_rd
    jz .skip_rp
    movsd [rsp + 8], xmm0       ; tx
    xorpd xmm0, xmm0
    movsd [rsp + 16], xmm0      ; ty = 0
    call .tr_rd
    jz .do_tr
    movsd [rsp + 16], xmm0
.do_tr:
    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rel svg_d1]
    movsd xmm4, [rsp + 8]
    movsd xmm5, [rsp + 16]
    call _svg_mul_matrix
    jmp .skip_rp

.chk_tx:
    mov rax, r13
    sub rax, r14
    cmp rax, 11
    jb .chk_ty
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_translatex]
    mov edx, 11
    call str_casecmp
    test rax, rax
    jnz .chk_ty
    add r14, 11
    call .tr_rd
    jz .skip_rp
    movsd xmm4, xmm0
    xorpd xmm5, xmm5
    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rel svg_d1]
    call _svg_mul_matrix
    jmp .skip_rp

.chk_ty:
    mov rax, r13
    sub rax, r14
    cmp rax, 11
    jb .chk_sc
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_translatey]
    mov edx, 11
    call str_casecmp
    test rax, rax
    jnz .chk_sc
    add r14, 11
    call .tr_rd
    jz .skip_rp
    movapd xmm5, xmm0
    xorpd xmm4, xmm4
    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rel svg_d1]
    call _svg_mul_matrix
    jmp .skip_rp

.chk_sc:
    mov rax, r13
    sub rax, r14
    cmp rax, 6
    jb .chk_sx
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_scale]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .chk_sx
    add r14, 6
    call .tr_rd
    jz .skip_rp
    movsd [rsp + 8], xmm0       ; sx
    movsd [rsp + 16], xmm0      ; sy = sx
    call .tr_rd
    jz .do_sc
    movsd [rsp + 16], xmm0
.do_sc:
    movsd xmm0, [rsp + 8]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rsp + 16]
    xorpd xmm4, xmm4
    xorpd xmm5, xmm5
    call _svg_mul_matrix
    jmp .skip_rp

.chk_sx:
    mov rax, r13
    sub rax, r14
    cmp rax, 7
    jb .chk_sy
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_scalex]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .chk_sy
    add r14, 7
    call .tr_rd
    jz .skip_rp
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rel svg_d1]
    xorpd xmm4, xmm4
    xorpd xmm5, xmm5
    call _svg_mul_matrix
    jmp .skip_rp

.chk_sy:
    mov rax, r13
    sub rax, r14
    cmp rax, 7
    jb .chk_rot
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_scaley]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .chk_rot
    add r14, 7
    call .tr_rd
    jz .skip_rp
    movapd xmm3, xmm0
    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    xorpd xmm4, xmm4
    xorpd xmm5, xmm5
    call _svg_mul_matrix
    jmp .skip_rp

.chk_rot:
    mov rax, r13
    sub rax, r14
    cmp rax, 7
    jb .chk_mat
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_rotate]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .chk_mat
    add r14, 7
    call .tr_rd
    jz .skip_rp
    movsd [rsp + 8], xmm0       ; angle deg
    xorpd xmm0, xmm0
    movsd [rsp + 16], xmm0      ; cx = 0
    movsd [rsp + 24], xmm0      ; cy = 0
    call .tr_rd
    jz .do_rot
    movsd [rsp + 16], xmm0      ; cx
    call .tr_rd
    jz .do_rot
    movsd [rsp + 24], xmm0      ; cy
.do_rot:
    movsd xmm0, [rsp + 8]
    call _svg_deg_to_rad
    call _svg_sincos            ; xmm0=sin, xmm1=cos
    movsd [rsp + 56], xmm0      ; s
    movsd [rsp + 64], xmm1      ; c
    ; te = cx - c*cx + s*cy
    ; tf = cy - s*cx - c*cy
    movsd xmm4, [rsp + 16]      ; cx
    movsd xmm6, xmm1
    mulsd xmm6, xmm4            ; c*cx
    subsd xmm4, xmm6            ; cx - c*cx
    movsd xmm6, xmm0
    mulsd xmm6, [rsp + 24]      ; s*cy
    addsd xmm4, xmm6            ; te

    movsd xmm5, [rsp + 24]      ; cy
    movsd xmm6, xmm0
    mulsd xmm6, [rsp + 16]      ; s*cx
    subsd xmm5, xmm6            ; cy - s*cx
    movsd xmm6, xmm1
    mulsd xmm6, [rsp + 24]      ; c*cy
    subsd xmm5, xmm6            ; tf

    ; T = (c, s, -s, c, te, tf)
    movapd xmm1, xmm0           ; tb = s
    xorpd xmm2, xmm2
    subsd xmm2, xmm0            ; tc = -s
    movsd xmm0, [rsp + 64]      ; ta = c
    movapd xmm3, xmm0           ; td = c
    call _svg_mul_matrix
    jmp .skip_rp

.chk_mat:
    mov rax, r13
    sub rax, r14
    cmp rax, 7
    jb .chk_skx
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_matrix]
    mov edx, 7
    call str_casecmp
    test rax, rax
    jnz .chk_skx
    add r14, 7
    xor ebx, ebx
.mat_rd:
    cmp ebx, 6
    jae .do_mat
    call .tr_rd
    jz .skip_rp
    movsd [rsp + 8 + rbx * 8], xmm0
    inc ebx
    jmp .mat_rd
.do_mat:
    movsd xmm0, [rsp + 8]
    movsd xmm1, [rsp + 16]
    movsd xmm2, [rsp + 24]
    movsd xmm3, [rsp + 32]
    movsd xmm4, [rsp + 40]
    movsd xmm5, [rsp + 48]
    call _svg_mul_matrix
    jmp .skip_rp

.chk_skx:
    mov rax, r13
    sub rax, r14
    cmp rax, 6
    jb .chk_sky
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_skewx]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .chk_sky
    add r14, 6
    call .tr_rd
    jz .skip_rp
    call _svg_deg_to_rad
    call _svg_sincos            ; xmm0=sin, xmm1=cos
    movapd xmm2, xmm1
    andpd xmm2, [rel svg_sign_mask]
    ucomisd xmm2, [rel svg_deps]
    jbe .skip_rp
    divsd xmm0, xmm1            ; tan
    movapd xmm2, xmm0           ; tc = tan
    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    movsd xmm3, [rel svg_d1]
    xorpd xmm4, xmm4
    xorpd xmm5, xmm5
    call _svg_mul_matrix
    jmp .skip_rp

.chk_sky:
    mov rax, r13
    sub rax, r14
    cmp rax, 6
    jb .inc
    lea rdi, [r12 + r14]
    lea rsi, [rel sv_skewy]
    mov edx, 6
    call str_casecmp
    test rax, rax
    jnz .inc
    add r14, 6
    call .tr_rd
    jz .skip_rp
    call _svg_deg_to_rad
    call _svg_sincos
    movapd xmm2, xmm1
    andpd xmm2, [rel svg_sign_mask]
    ucomisd xmm2, [rel svg_deps]
    jbe .skip_rp
    divsd xmm0, xmm1
    movapd xmm1, xmm0           ; tb = tan
    movsd xmm0, [rel svg_d1]
    xorpd xmm2, xmm2
    movsd xmm3, [rel svg_d1]
    xorpd xmm4, xmm4
    xorpd xmm5, xmm5
    call _svg_mul_matrix
    jmp .skip_rp

.skip_rp:
    cmp r14, r13
    jae .done
    mov al, [r12 + r14]
    inc r14
    cmp al, ')'
    je .loop
    jmp .skip_rp

.inc:
    inc r14
    jmp .loop

; Local helper: read double from r12+r14, advance r14, ZF=1 on fail
.tr_rd:
    sub rsp, 24                 ; 16-byte align + local consumed slot at [rsp]
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    mov rdx, rsp
    call _svg_parse_double
    mov rax, [rsp]
    add rsp, 24
    add r14, rax
    test rax, rax
    ret

.done:
    add rsp, 88
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_apply_paint_prop(rdi=name, rsi=nlen, rdx=val, rcx=vlen)
; Applies a single presentation property (color, fill, fill-rule, stroke,
; stroke-width, opacity, fill-opacity, stroke-opacity, font-size, transform).
; ============================================================================
_svg_apply_paint_prop:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=col_out, [rsp+8]=consumed
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15, rcx
    call _svg_cur_state
    mov rbx, rax

    ; color
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_color]
    mov ecx, 5
    call str_eq_ci
    test eax, eax
    jnz .do_color

    ; fill
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_fill]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_fill

    ; fill-rule
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_fill_rule]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_frule

    ; stroke
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_stroke]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .do_stroke

    ; stroke-width
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_stroke_w]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_sw

    ; opacity
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_opacity]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .do_op

    ; fill-opacity
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_fill_op]
    mov ecx, 12
    call str_eq_ci
    test eax, eax
    jnz .do_fop

    ; stroke-opacity
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_stroke_op]
    mov ecx, 14
    call str_eq_ci
    test eax, eax
    jnz .do_sop

    ; font-size
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel sa_font_size]
    mov ecx, 9
    call str_eq_ci
    test eax, eax
    jnz .do_fs
    jmp .done

.do_color:
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    call _svg_parse_color
    cmp eax, 1
    jne .done
    mov eax, [rsp]
    mov [rbx + SST_CUR_COLOR], eax
    cmp byte [rbx + SST_FILL_IS_CC], 0
    je .dc_st
    mov [rbx + SST_FILL_COL], eax
.dc_st:
    cmp byte [rbx + SST_STROKE_IS_CC], 0
    je .done
    mov [rbx + SST_STROKE_COL], eax
    jmp .done

.do_fill:
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    call _svg_parse_color
    cmp eax, 2
    je .fill_none
    cmp eax, 3
    je .fill_cc
    cmp eax, 1
    jne .done
    mov eax, [rsp]
    mov [rbx + SST_FILL_COL], eax
    mov byte [rbx + SST_HAS_FILL], 1
    mov byte [rbx + SST_FILL_IS_CC], 0
    jmp .done
.fill_cc:
    mov eax, [rbx + SST_CUR_COLOR]
    mov [rbx + SST_FILL_COL], eax
    mov byte [rbx + SST_HAS_FILL], 1
    mov byte [rbx + SST_FILL_IS_CC], 1
    jmp .done
.fill_none:
    mov byte [rbx + SST_HAS_FILL], 0
    mov byte [rbx + SST_FILL_IS_CC], 0
    jmp .done

.do_frule:
    ; Trim whitespace from val
.fr_tl:
    test r15, r15
    jz .done
    cmp byte [r14], ' '
    ja .fr_tr
    inc r14
    dec r15
    jmp .fr_tl
.fr_tr:
    test r15, r15
    jz .done
    cmp byte [r14 + r15 - 1], ' '
    ja .fr_cmp
    dec r15
    jmp .fr_tr
.fr_cmp:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv_evenodd]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jz .fr_nz
    mov byte [rbx + SST_FILL_RULE], 1
    jmp .done
.fr_nz:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel sv_nonzero]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jz .done
    mov byte [rbx + SST_FILL_RULE], 0
    jmp .done

.do_stroke:
    mov rdi, r14
    mov rsi, r15
    mov rdx, rsp
    call _svg_parse_color
    cmp eax, 2
    je .stroke_none
    cmp eax, 3
    je .stroke_cc
    cmp eax, 1
    jne .done
    mov eax, [rsp]
    mov [rbx + SST_STROKE_COL], eax
    mov byte [rbx + SST_HAS_STROKE], 1
    mov byte [rbx + SST_STROKE_IS_CC], 0
    jmp .done
.stroke_cc:
    mov eax, [rbx + SST_CUR_COLOR]
    mov [rbx + SST_STROKE_COL], eax
    mov byte [rbx + SST_HAS_STROKE], 1
    mov byte [rbx + SST_STROKE_IS_CC], 1
    jmp .done
.stroke_none:
    mov byte [rbx + SST_HAS_STROKE], 0
    mov byte [rbx + SST_STROKE_IS_CC], 0
    jmp .done

.do_sw:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 8]
    call _svg_parse_double
    cmp qword [rsp + 8], 0
    je .done
    maxsd xmm0, [rel svg_d0]
    movsd [rbx + SST_STROKE_W], xmm0
    jmp .done

.do_op:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 8]
    call _svg_parse_double
    cmp qword [rsp + 8], 0
    je .done
    maxsd xmm0, [rel svg_d0]
    minsd xmm0, [rel svg_d1]
    mulsd xmm0, [rbx + SST_OPACITY]
    movsd [rbx + SST_OPACITY], xmm0
    jmp .done

.do_fop:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 8]
    call _svg_parse_double
    cmp qword [rsp + 8], 0
    je .done
    maxsd xmm0, [rel svg_d0]
    minsd xmm0, [rel svg_d1]
    movsd [rbx + SST_FILL_OP], xmm0
    jmp .done

.do_sop:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 8]
    call _svg_parse_double
    cmp qword [rsp + 8], 0
    je .done
    maxsd xmm0, [rel svg_d0]
    minsd xmm0, [rel svg_d1]
    movsd [rbx + SST_STROKE_OP], xmm0
    jmp .done

.do_fs:
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rsp + 8]
    call _svg_parse_double
    cmp qword [rsp + 8], 0
    je .done
    cvttsd2si eax, xmm0
    cmp eax, 8
    jge .fs_hi
    mov eax, 8
.fs_hi:
    cmp eax, 72
    jle .fs_st
    mov eax, 72
.fs_st:
    mov [rbx + SST_FONT_SIZE], eax

.done:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_apply_style_str(rdi=str, rsi=len)
; Parses semicolon-separated inline CSS style="fill:...;stroke:...;transform:..."
; ============================================================================
_svg_apply_style_str:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    xor r14, r14
.loop:
    cmp r14, r13
    jae .done
    cmp byte [r12 + r14], ' '
    jbe .inc
    cmp byte [r12 + r14], ';'
    je .inc
    mov r15, r14
.fc:
    cmp r14, r13
    jae .done
    mov al, [r12 + r14]
    cmp al, ':'
    je .got_c
    cmp al, ';'
    je .inc
    inc r14
    jmp .fc
.got_c:
    mov rbx, r14
    sub rbx, r15                ; prop_len
    inc r14
    mov r8, r14                 ; val_start
.fs:
    cmp r14, r13
    jae .got_v
    cmp byte [r12 + r14], ';'
    je .got_v
    inc r14
    jmp .fs
.got_v:
    mov rcx, r14
    sub rcx, r8                 ; val_len
    lea rax, [r12 + r15]
.tp:
    test rbx, rbx
    jz .loop
    cmp byte [rax + rbx - 1], ' '
    ja .tp_ok
    dec rbx
    jmp .tp
.tp_ok:
    ; Check if prop == "transform"
    push rax
    push rbx
    push r8
    push rcx
    mov rdi, rax
    mov rsi, rbx
    lea rdx, [rel sa_transform]
    mov ecx, 9
    call str_eq_ci
    mov r9d, eax
    pop rcx
    pop r8
    pop rbx
    pop rax
    test r9d, r9d
    jz .paint_prop
    lea rdi, [r12 + r8]
    mov rsi, rcx
    call _svg_apply_transform
    jmp .loop
.paint_prop:
    mov rdi, rax
    mov rsi, rbx
    lea rdx, [r12 + r8]
    call _svg_apply_paint_prop
    jmp .loop
.inc:
    inc r14
    jmp .loop
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_apply_common_attrs()
; Applies transform, presentation attributes, and inline style from g_svg_attrs.
; ============================================================================
_svg_apply_common_attrs:
    push rbx
    sub rsp, 24
    ; Check transform attribute
    lea rdi, [rel sa_transform]
    mov esi, 9
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call _svg_find_attr
    test eax, eax
    jz .attrs_loop_init
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call _svg_apply_transform

.attrs_loop_init:
    xor ebx, ebx
.aloop:
    cmp ebx, [rel g_svg_attr_cnt]
    jae .chk_style
    mov rax, rbx
    shl rax, 5
    lea r8, [rel g_svg_attrs]
    add r8, rax
    mov rdi, [r8 + XA_NPTR]
    mov rsi, [r8 + XA_NLEN]
    mov rdx, [r8 + XA_VPTR]
    mov rcx, [r8 + XA_VLEN]
    call _svg_apply_paint_prop
    inc ebx
    jmp .aloop

.chk_style:
    lea rdi, [rel sa_style]
    mov esi, 5
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call _svg_find_attr
    test eax, eax
    jz .done
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    call _svg_apply_style_str
.done:
    add rsp, 24
    pop rbx
    ret

; ============================================================================
; Internal: _svg_extract_style_dim(rdi=style_ptr, rsi=style_len, rdx=prop, ecx=plen) -> xmm0
; Extracts width/height CSS length from inline style="..." attribute (0.0 if none).
; ============================================================================
_svg_extract_style_dim:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32
    mov r12, rdi
    mov r13, rsi
    mov [rsp], rdx              ; prop_ptr
    mov [rsp + 8], ecx          ; prop_len
    xor r14, r14
.loop:
    cmp r14, r13
    jae .none
    cmp byte [r12 + r14], ' '
    jbe .inc
    cmp byte [r12 + r14], ';'
    je .inc
    mov r15, r14
.fc:
    cmp r14, r13
    jae .none
    mov al, [r12 + r14]
    cmp al, ':'
    je .got_c
    cmp al, ';'
    je .inc
    inc r14
    jmp .fc
.got_c:
    mov rbx, r14
    sub rbx, r15
    inc r14
    mov r8, r14
.fs:
    cmp r14, r13
    jae .got_v
    cmp byte [r12 + r14], ';'
    je .got_v
    inc r14
    jmp .fs
.got_v:
    mov r9, r14
    sub r9, r8                  ; val_len
    lea rax, [r12 + r15]
.tp:
    test rbx, rbx
    jz .loop
    cmp byte [rax + rbx - 1], ' '
    ja .tp_ok
    dec rbx
    jmp .tp
.tp_ok:
    mov [rsp + 16], r8
    mov [rsp + 24], r9
    mov rdi, rax
    mov rsi, rbx
    mov rdx, [rsp]
    mov ecx, [rsp + 8]
    call str_eq_ci
    test eax, eax
    jz .loop
    mov r8, [rsp + 16]
    lea rdi, [r12 + r8]
    mov rsi, [rsp + 24]
    movsd xmm0, [rel g_svg_em_px]
    call _svg_parse_length
    jmp .done
.inc:
    inc r14
    jmp .loop
.none:
    xorpd xmm0, xmm0
.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_draw_rect()
; Renders <rect x y width height rx ry> (symmetrical rounded or sharp).
; ============================================================================
_svg_draw_rect:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    sub rsp, 80                 ; 3 pushes + ret + 80 = 112 (16-byte aligned)
    ; [rbp-24]=x, [rbp-32]=y, [rbp-40]=w, [rbp-48]=h, [rbp-56]=rx, [rbp-64]=ry
    ; [rbp-72]=px, [rbp-80]=py, [rbp-88]=fx, [rbp-96]=fy
    lea rdi, [rel sa_x]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rbp - 24], xmm0
    lea rdi, [rel sa_y]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rbp - 32], xmm0
    lea rdi, [rel sa_width]
    mov esi, 5
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rbp - 40], xmm0
    lea rdi, [rel sa_height]
    mov esi, 6
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rbp - 48], xmm0

    ucomisd xmm0, [rel svg_d0]
    jbe .done
    movsd xmm0, [rbp - 40]
    ucomisd xmm0, [rel svg_d0]
    jbe .done

    ; Parse rx and ry with SVG default cross-fallback
    lea rdi, [rel sa_rx]
    mov esi, 2
    movsd xmm0, [rel svg_dneg1]
    call _svg_attr_double
    movsd [rbp - 56], xmm0
    lea rdi, [rel sa_ry]
    mov esi, 2
    movsd xmm0, [rel svg_dneg1]
    call _svg_attr_double
    movsd [rbp - 64], xmm0

    movsd xmm4, [rbp - 56]
    movsd xmm5, [rbp - 64]
    ucomisd xmm4, [rel svg_d0]
    jae .rx_ok
    ; rx omitted
    ucomisd xmm5, [rel svg_d0]
    jb .both_zero
    movapd xmm4, xmm5
    jmp .ry_ok
.rx_ok:
    ucomisd xmm5, [rel svg_d0]
    jae .ry_ok
    movapd xmm5, xmm4
    jmp .ry_ok
.both_zero:
    xorpd xmm4, xmm4
    xorpd xmm5, xmm5
.ry_ok:
    movsd [rbp - 56], xmm4
    movsd [rbp - 64], xmm5

    mov dword [rel g_svg_edge_cnt], 0
    mov dword [rel g_svg_seg_cnt], 0

    ucomisd xmm4, [rel svg_d0]
    jbe .sharp
    ucomisd xmm5, [rel svg_d0]
    ja .rounded

.sharp:
    movsd xmm0, [rbp - 24]
    movsd xmm1, [rbp - 32]
    movsd xmm2, xmm0
    addsd xmm2, [rbp - 40]
    movsd xmm3, xmm1
    call _svg_add_seg

    movsd xmm0, [rbp - 24]
    addsd xmm0, [rbp - 40]
    movsd xmm1, [rbp - 32]
    movsd xmm2, xmm0
    movsd xmm3, xmm1
    addsd xmm3, [rbp - 48]
    call _svg_add_seg

    movsd xmm0, [rbp - 24]
    addsd xmm0, [rbp - 40]
    movsd xmm1, [rbp - 32]
    addsd xmm1, [rbp - 48]
    movsd xmm2, [rbp - 24]
    movsd xmm3, xmm1
    call _svg_add_seg

    movsd xmm0, [rbp - 24]
    movsd xmm1, [rbp - 32]
    addsd xmm1, [rbp - 48]
    movsd xmm2, xmm0
    movsd xmm3, [rbp - 32]
    call _svg_add_seg
    jmp .raster

.rounded:
    ; Clamp rx <= w/2, ry <= h/2
    movsd xmm0, [rbp - 40]
    mulsd xmm0, [rel svg_dhalf]
    minsd xmm4, xmm0
    movsd [rbp - 56], xmm4
    movsd xmm0, [rbp - 48]
    mulsd xmm0, [rel svg_dhalf]
    minsd xmm5, xmm0
    movsd [rbp - 64], xmm5

    ; Emit 4 symmetric quarter-arcs (9 vertices each = 36 total), then close
    xor r12d, r12d              ; have_prev = 0
    xor ebx, ebx                ; q = 0..3 (BR, BL, TL, TR)
.q_loop:
    cmp ebx, 4
    jge .rr_close
    mov ecx, ebx
    shl ecx, 3                  ; start angle index = q * 8
    lea edx, [ecx + 8]          ; end angle index = q * 8 + 8 (inclusive)
.a_loop:
    cmp ecx, edx
    jg .q_next
    mov eax, ecx
    and eax, 31
    lea r8, [rel svg_cos32]
    lea r9, [rel svg_sin32]
    movsd xmm2, [r8 + rax * 8]
    mulsd xmm2, [rbp - 56]
    movsd xmm3, [r9 + rax * 8]
    mulsd xmm3, [rbp - 64]

    cmp ebx, 0
    je .c_br
    cmp ebx, 1
    je .c_bl
    cmp ebx, 2
    je .c_tl
    ; TR: (x + w - rx, y + ry)
    movsd xmm0, [rbp - 24]
    addsd xmm0, [rbp - 40]
    subsd xmm0, [rbp - 56]
    movsd xmm1, [rbp - 32]
    addsd xmm1, [rbp - 64]
    jmp .c_add
.c_br:
    movsd xmm0, [rbp - 24]
    addsd xmm0, [rbp - 40]
    subsd xmm0, [rbp - 56]
    movsd xmm1, [rbp - 32]
    addsd xmm1, [rbp - 48]
    subsd xmm1, [rbp - 64]
    jmp .c_add
.c_bl:
    movsd xmm0, [rbp - 24]
    addsd xmm0, [rbp - 56]
    movsd xmm1, [rbp - 32]
    addsd xmm1, [rbp - 48]
    subsd xmm1, [rbp - 64]
    jmp .c_add
.c_tl:
    movsd xmm0, [rbp - 24]
    addsd xmm0, [rbp - 56]
    movsd xmm1, [rbp - 32]
    addsd xmm1, [rbp - 64]
.c_add:
    addsd xmm2, xmm0
    addsd xmm3, xmm1
    test r12d, r12d
    jz .rr_first
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd [rbp - 72], xmm2
    movsd [rbp - 80], xmm3
    push rcx
    push rdx
    call _svg_add_seg
    pop rdx
    pop rcx
    jmp .a_next
.rr_first:
    movsd [rbp - 72], xmm2
    movsd [rbp - 80], xmm3
    movsd [rbp - 88], xmm2
    movsd [rbp - 96], xmm3
    mov r12d, 1
.a_next:
    inc ecx
    jmp .a_loop
.q_next:
    inc ebx
    jmp .q_loop

.rr_close:
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd xmm2, [rbp - 88]
    movsd xmm3, [rbp - 96]
    call _svg_add_seg

.raster:
    call _svg_fill_edges
    call _svg_stroke_segs
.done:
    add rsp, 80
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _svg_draw_ellipse_common(xmm0=cx, xmm1=cy, xmm2=rx, xmm3=ry)
; ============================================================================
_svg_draw_ellipse_common:
    ucomisd xmm2, [rel svg_d0]
    jbe .ret_now
    ucomisd xmm3, [rel svg_d0]
    jbe .ret_now
    push rbx
    sub rsp, 64
    movsd [rsp], xmm0
    movsd [rsp + 8], xmm1
    movsd [rsp + 16], xmm2
    movsd [rsp + 24], xmm3

    mov dword [rel g_svg_edge_cnt], 0
    mov dword [rel g_svg_seg_cnt], 0

    xor ebx, ebx
.el_loop:
    cmp ebx, 33
    jge .el_rast
    mov eax, ebx
    and eax, 31
    lea r8, [rel svg_cos32]
    lea r9, [rel svg_sin32]
    movsd xmm2, [r8 + rax * 8]
    mulsd xmm2, [rsp + 16]
    addsd xmm2, [rsp]
    movsd xmm3, [r9 + rax * 8]
    mulsd xmm3, [rsp + 24]
    addsd xmm3, [rsp + 8]
    test ebx, ebx
    jz .el_first
    movsd xmm0, [rsp + 32]
    movsd xmm1, [rsp + 40]
    movsd [rsp + 32], xmm2
    movsd [rsp + 40], xmm3
    call _svg_add_seg
    jmp .el_next
.el_first:
    movsd [rsp + 32], xmm2
    movsd [rsp + 40], xmm3
.el_next:
    inc ebx
    jmp .el_loop

.el_rast:
    call _svg_fill_edges
    call _svg_stroke_segs
    add rsp, 64
    pop rbx
.ret_now:
    ret

; ============================================================================
; Internal: _svg_draw_circle() / _svg_draw_ellipse() / _svg_draw_line()
; ============================================================================
_svg_draw_circle:
    sub rsp, 40
    lea rdi, [rel sa_cx]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp], xmm0
    lea rdi, [rel sa_cy]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp + 8], xmm0
    lea rdi, [rel sa_r]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movapd xmm2, xmm0
    movapd xmm3, xmm0
    movsd xmm0, [rsp]
    movsd xmm1, [rsp + 8]
    call _svg_draw_ellipse_common
    add rsp, 40
    ret

_svg_draw_ellipse:
    sub rsp, 40
    lea rdi, [rel sa_cx]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp], xmm0
    lea rdi, [rel sa_cy]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp + 8], xmm0
    lea rdi, [rel sa_rx]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp + 16], xmm0
    lea rdi, [rel sa_ry]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movapd xmm3, xmm0
    movsd xmm0, [rsp]
    movsd xmm1, [rsp + 8]
    movsd xmm2, [rsp + 16]
    call _svg_draw_ellipse_common
    add rsp, 40
    ret

_svg_draw_line:
    sub rsp, 40
    lea rdi, [rel sa_x1]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp], xmm0
    lea rdi, [rel sa_y1]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp + 8], xmm0
    lea rdi, [rel sa_x2]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp + 16], xmm0
    lea rdi, [rel sa_y2]
    mov esi, 2
    xorpd xmm0, xmm0
    call _svg_attr_double
    movapd xmm3, xmm0
    mov dword [rel g_svg_edge_cnt], 0
    mov dword [rel g_svg_seg_cnt], 0
    movsd xmm0, [rsp]
    movsd xmm1, [rsp + 8]
    movsd xmm2, [rsp + 16]
    call _svg_add_seg
    ; Inside <use>/<symbol> with CSS-styled stroke (e.g. Feather/Lucide icons), fall back to currentColor
    cmp dword [rel g_svg_use_dep], 0
    jle .dl_stroke
    call _svg_cur_state
    cmp byte [rax + SST_HAS_STROKE], 0
    jne .dl_stroke
    mov byte [rax + SST_HAS_STROKE], 1
    mov byte [rax + SST_STROKE_IS_CC], 1
    movsd xmm0, [rel svg_d2]
    movsd [rax + SST_STROKE_W], xmm0
.dl_stroke:
    call _svg_stroke_segs
    add rsp, 40
    ret

; ============================================================================
; Internal: _svg_draw_poly(edi=close_flag: 0=polyline, 1=polygon)
; ============================================================================
_svg_draw_poly:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    mov ebx, edi

    lea rdi, [rel sa_points]
    mov esi, 6
    lea rdx, [rsp]
    lea rcx, [rsp + 8]
    call _svg_find_attr
    test eax, eax
    jz .done

    mov r12, [rsp]
    mov r13, [rsp + 8]
    xor r14, r14
    xor r15d, r15d
    mov dword [rel g_svg_edge_cnt], 0
    mov dword [rel g_svg_seg_cnt], 0

.loop:
    cmp r15d, SVG_MAX_EDGES
    jge .finish
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    lea rdx, [rsp + 16]
    call _svg_parse_double
    cmp qword [rsp + 16], 0
    je .finish
    movsd [rsp + 56], xmm0
    add r14, [rsp + 16]

    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    lea rdx, [rsp + 16]
    call _svg_parse_double
    cmp qword [rsp + 16], 0
    je .finish
    add r14, [rsp + 16]
    movapd xmm3, xmm0
    movsd xmm2, [rsp + 56]

    test r15d, r15d
    jz .first_pt
    movsd xmm0, [rsp + 40]
    movsd xmm1, [rsp + 48]
    movsd [rsp + 40], xmm2
    movsd [rsp + 48], xmm3
    call _svg_add_seg
    inc r15d
    jmp .loop
.first_pt:
    movsd [rsp + 24], xmm2
    movsd [rsp + 32], xmm3
    movsd [rsp + 40], xmm2
    movsd [rsp + 48], xmm3
    inc r15d
    jmp .loop

.finish:
    cmp r15d, 2
    jl .done
    test ebx, ebx
    jz .rast
    movsd xmm0, [rsp + 40]
    movsd xmm1, [rsp + 48]
    movsd xmm2, [rsp + 24]
    movsd xmm3, [rsp + 32]
    call _svg_add_seg
.rast:
    test ebx, ebx
    jz .only_stroke
    call _svg_fill_edges
    jmp .do_stroke_poly
.only_stroke:
    cmp dword [rel g_svg_use_dep], 0
    jle .do_stroke_poly
    call _svg_cur_state
    cmp byte [rax + SST_HAS_STROKE], 0
    jne .do_stroke_poly
    mov byte [rax + SST_HAS_STROKE], 1
    mov byte [rax + SST_STROKE_IS_CC], 1
    movsd xmm0, [rel svg_d2]
    movsd [rax + SST_STROKE_W], xmm0
.do_stroke_poly:
    call _svg_stroke_segs
.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_flatten_quad(xmm0=x0,xmm1=y0,xmm2=cx,xmm3=cy,xmm4=x2,xmm5=y2)
; ============================================================================
_svg_flatten_quad:
    sub rsp, 88
    movsd [rsp], xmm0
    movsd [rsp + 8], xmm1
    movsd [rsp + 16], xmm2
    movsd [rsp + 24], xmm3
    movsd [rsp + 32], xmm4
    movsd [rsp + 40], xmm5
    movsd [rsp + 48], xmm0
    movsd [rsp + 56], xmm1
    mov dword [rsp + 64], 1
.ql:
    mov eax, [rsp + 64]
    cmp eax, 8
    jg .qd
    cvtsi2sd xmm6, eax
    mulsd xmm6, [rel svg_dinv8]
    movsd xmm7, [rel svg_d1]
    subsd xmm7, xmm6
    movsd xmm8, xmm7
    mulsd xmm8, xmm7
    movsd xmm9, xmm7
    mulsd xmm9, xmm6
    addsd xmm9, xmm9
    movsd xmm10, xmm6
    mulsd xmm10, xmm6

    movsd xmm2, [rsp]
    mulsd xmm2, xmm8
    movsd xmm0, [rsp + 16]
    mulsd xmm0, xmm9
    addsd xmm2, xmm0
    movsd xmm0, [rsp + 32]
    mulsd xmm0, xmm10
    addsd xmm2, xmm0

    movsd xmm3, [rsp + 8]
    mulsd xmm3, xmm8
    movsd xmm1, [rsp + 24]
    mulsd xmm1, xmm9
    addsd xmm3, xmm1
    movsd xmm1, [rsp + 40]
    mulsd xmm1, xmm10
    addsd xmm3, xmm1

    movsd [rsp + 72], xmm2
    movsd [rsp + 80], xmm3
    movsd xmm0, [rsp + 48]
    movsd xmm1, [rsp + 56]
    call _svg_add_seg
    movsd xmm2, [rsp + 72]
    movsd xmm3, [rsp + 80]
    movsd [rsp + 48], xmm2
    movsd [rsp + 56], xmm3
    inc dword [rsp + 64]
    jmp .ql
.qd:
    add rsp, 88
    ret

; ============================================================================
; Internal: _svg_flatten_cubic(rdi=pts_ptr: 8 doubles x0,y0,c1x,c1y,c2x,c2y,x3,y3)
; ============================================================================
_svg_flatten_cubic:
    push rbx
    sub rsp, 48
    mov rbx, rdi
    movsd xmm0, [rbx]
    movsd xmm1, [rbx + 8]
    movsd [rsp], xmm0
    movsd [rsp + 8], xmm1
    mov dword [rsp + 32], 1
.cl:
    mov eax, [rsp + 32]
    cmp eax, 12
    jg .cd
    cvtsi2sd xmm6, eax
    mulsd xmm6, [rel svg_dinv12]
    movsd xmm7, [rel svg_d1]
    subsd xmm7, xmm6
    movsd xmm8, xmm7
    mulsd xmm8, xmm7
    movsd xmm9, xmm8
    mulsd xmm8, xmm7
    mulsd xmm9, xmm6
    mulsd xmm9, [rel svg_d3]
    movsd xmm10, xmm6
    mulsd xmm10, xmm6
    movsd xmm11, xmm10
    mulsd xmm10, xmm7
    mulsd xmm10, [rel svg_d3]
    mulsd xmm11, xmm6

    movsd xmm2, [rbx]
    mulsd xmm2, xmm8
    movsd xmm0, [rbx + 16]
    mulsd xmm0, xmm9
    addsd xmm2, xmm0
    movsd xmm0, [rbx + 32]
    mulsd xmm0, xmm10
    addsd xmm2, xmm0
    movsd xmm0, [rbx + 48]
    mulsd xmm0, xmm11
    addsd xmm2, xmm0

    movsd xmm3, [rbx + 8]
    mulsd xmm3, xmm8
    movsd xmm1, [rbx + 24]
    mulsd xmm1, xmm9
    addsd xmm3, xmm1
    movsd xmm1, [rbx + 40]
    mulsd xmm1, xmm10
    addsd xmm3, xmm1
    movsd xmm1, [rbx + 56]
    mulsd xmm1, xmm11
    addsd xmm3, xmm1

    movsd [rsp + 16], xmm2
    movsd [rsp + 24], xmm3
    movsd xmm0, [rsp]
    movsd xmm1, [rsp + 8]
    call _svg_add_seg
    movsd xmm2, [rsp + 16]
    movsd xmm3, [rsp + 24]
    movsd [rsp], xmm2
    movsd [rsp + 8], xmm3
    inc dword [rsp + 32]
    jmp .cl
.cd:
    add rsp, 48
    pop rbx
    ret

; ============================================================================
; Internal: _svg_flatten_arc(rdi=arc_params_ptr)
; W3C SVG 1.1 Appendix F.6.5/F.6.6 Endpoint-to-Center Elliptical Arc conversion
; flattened into 4..16 polyline segments.
; arc_params layout (64 bytes):
;   [0]=x1, [8]=y1, [16]=rx, [24]=ry, [32]=phi_deg, [40]=x2, [48]=y2,
;   [56]=large_arc (dword), [60]=sweep (dword)
; ============================================================================
_svg_flatten_arc:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 200                ; 4 pushes + ret + 200 = 240 (16-byte aligned)
    mov rbx, rdi

    ; Local slots off rbp (starting at rbp-40 down to rbp-224):
    ; -40: rx, -48: ry, -56: sin_p, -64: cos_p
    ; -72: x1p, -80: y1p, -88: cxp, -96: cyp
    ; -104: cx, -112: cy, -120: theta1, -128: dtheta
    ; -136: ux, -144: uy, -152: vx, -160: vy
    ; -168: prev_x, -176: prev_y, -184: nx, -192: ny
    ; -200: inv_n (double)

    ; Check x1 == x2 && y1 == y2 -> zero-length arc
    movsd xmm0, [rbx]           ; x1
    movsd xmm1, [rbx + 8]       ; y1
    movsd xmm2, [rbx + 40]      ; x2
    movsd xmm3, [rbx + 48]      ; y2
    ucomisd xmm0, xmm2
    jne .not_same
    ucomisd xmm1, xmm3
    je .done
.not_same:

    ; rx = |rx|, ry = |ry|
    movsd xmm4, [rbx + 16]
    andpd xmm4, [rel svg_sign_mask]
    movsd xmm5, [rbx + 24]
    andpd xmm5, [rel svg_sign_mask]
    ucomisd xmm4, [rel svg_deps]
    jbe .straight
    ucomisd xmm5, [rel svg_deps]
    jbe .straight
    movsd [rbp - 40], xmm4      ; rx
    movsd [rbp - 48], xmm5      ; ry

    ; sin_p, cos_p = sincos(deg2rad(phi_deg))
    movsd xmm0, [rbx + 32]
    call _svg_deg_to_rad
    call _svg_sincos
    movsd [rbp - 56], xmm0      ; sin_p
    movsd [rbp - 64], xmm1      ; cos_p

    ; Step 1: dx2 = (x1 - x2)/2, dy2 = (y1 - y2)/2
    movsd xmm2, [rbx]
    subsd xmm2, [rbx + 40]
    mulsd xmm2, [rel svg_dhalf] ; dx2
    movsd xmm3, [rbx + 8]
    subsd xmm3, [rbx + 48]
    mulsd xmm3, [rel svg_dhalf] ; dy2

    ; x1p = cos_p*dx2 + sin_p*dy2
    movapd xmm4, xmm1
    mulsd xmm4, xmm2
    movapd xmm5, xmm0
    mulsd xmm5, xmm3
    addsd xmm4, xmm5
    movsd [rbp - 72], xmm4      ; x1p

    ; y1p = -sin_p*dx2 + cos_p*dy2
    mulsd xmm1, xmm3            ; cos_p*dy2
    mulsd xmm0, xmm2            ; sin_p*dx2
    subsd xmm1, xmm0
    movsd [rbp - 80], xmm1      ; y1p

    ; Step 2: Radius correction (F.6.6)
    movsd xmm6, [rbp - 40]      ; rx
    mulsd xmm6, xmm6            ; rx2
    movsd xmm7, [rbp - 48]      ; ry
    mulsd xmm7, xmm7            ; ry2
    movapd xmm8, xmm4
    mulsd xmm8, xmm8            ; x1p2
    movapd xmm9, xmm1
    mulsd xmm9, xmm9            ; y1p2

    movapd xmm10, xmm8
    divsd xmm10, xmm6
    movapd xmm11, xmm9
    divsd xmm11, xmm7
    addsd xmm10, xmm11          ; lambda
    ucomisd xmm10, [rel svg_d1]
    jbe .rad_ok
    sqrtsd xmm10, xmm10
    movsd xmm0, [rbp - 40]
    mulsd xmm0, xmm10
    movsd [rbp - 40], xmm0
    mulsd xmm0, xmm0
    movapd xmm6, xmm0           ; updated rx2
    movsd xmm0, [rbp - 48]
    mulsd xmm0, xmm10
    movsd [rbp - 48], xmm0
    mulsd xmm0, xmm0
    movapd xmm7, xmm0           ; updated ry2
.rad_ok:

    ; Step 3: Center (cxp, cyp)
    ; den = rx2*y1p2 + ry2*x1p2
    movapd xmm2, xmm6
    mulsd xmm2, xmm9            ; rx2*y1p2
    movapd xmm3, xmm7
    mulsd xmm3, xmm8            ; ry2*x1p2
    addsd xmm2, xmm3            ; den
    ; num = rx2*ry2 - den
    movapd xmm0, xmm6
    mulsd xmm0, xmm7
    subsd xmm0, xmm2            ; num
    maxsd xmm0, [rel svg_d0]
    xorpd xmm1, xmm1            ; coef = 0
    ucomisd xmm2, [rel svg_deps18]
    jbe .got_coef
    divsd xmm0, xmm2
    sqrtsd xmm1, xmm0           ; coef = sqrt(num/den)
.got_coef:
    mov eax, [rbx + 56]         ; large_arc
    cmp eax, [rbx + 60]         ; sweep
    jne .coef_sign_ok
    xorpd xmm0, xmm0
    subsd xmm0, xmm1
    movapd xmm1, xmm0           ; negate coef when fA == fS
.coef_sign_ok:
    ; cxp = coef * (rx * y1p / ry)
    movsd xmm0, [rbp - 40]
    mulsd xmm0, [rbp - 80]
    divsd xmm0, [rbp - 48]
    mulsd xmm0, xmm1
    movsd [rbp - 88], xmm0      ; cxp
    ; cyp = -coef * (ry * x1p / rx)
    movsd xmm2, [rbp - 48]
    mulsd xmm2, [rbp - 72]
    divsd xmm2, [rbp - 40]
    mulsd xmm2, xmm1
    xorpd xmm3, xmm3
    subsd xmm3, xmm2
    movsd [rbp - 96], xmm3      ; cyp

    ; Step 4: (cx, cy) = R(phi)*(cxp, cyp) + midpoint
    movsd xmm4, [rbx]
    addsd xmm4, [rbx + 40]
    mulsd xmm4, [rel svg_dhalf] ; mx
    movsd xmm5, [rbx + 8]
    addsd xmm5, [rbx + 48]
    mulsd xmm5, [rel svg_dhalf] ; my

    movsd xmm6, [rbp - 64]      ; cos_p
    mulsd xmm6, xmm0            ; cos_p * cxp
    movsd xmm7, [rbp - 56]      ; sin_p
    mulsd xmm7, xmm3            ; sin_p * cyp
    subsd xmm6, xmm7
    addsd xmm6, xmm4
    movsd [rbp - 104], xmm6     ; cx

    movsd xmm6, [rbp - 56]
    mulsd xmm6, xmm0            ; sin_p * cxp
    movsd xmm7, [rbp - 64]
    mulsd xmm7, xmm3            ; cos_p * cyp
    addsd xmm6, xmm7
    addsd xmm6, xmm5
    movsd [rbp - 112], xmm6     ; cy

    ; Step 5: Compute theta1 and dtheta using atan2(cross, dot)
    ; ux = (x1p - cxp) / rx, uy = (y1p - cyp) / ry
    movsd xmm0, [rbp - 72]
    subsd xmm0, [rbp - 88]
    divsd xmm0, [rbp - 40]
    movsd [rbp - 136], xmm0     ; ux
    movsd xmm1, [rbp - 80]
    subsd xmm1, [rbp - 96]
    divsd xmm1, [rbp - 48]
    movsd [rbp - 144], xmm1     ; uy

    ; vx = (-x1p - cxp) / rx, vy = (-y1p - cyp) / ry
    xorpd xmm2, xmm2
    subsd xmm2, [rbp - 72]
    subsd xmm2, [rbp - 88]
    divsd xmm2, [rbp - 40]
    movsd [rbp - 152], xmm2     ; vx
    xorpd xmm3, xmm3
    subsd xmm3, [rbp - 80]
    subsd xmm3, [rbp - 96]
    divsd xmm3, [rbp - 48]
    movsd [rbp - 160], xmm3     ; vy

    ; theta1 = atan2(uy, ux)
    movsd xmm0, [rbp - 144]
    movsd xmm1, [rbp - 136]
    call _svg_atan2
    movsd [rbp - 120], xmm0     ; theta1

    ; dtheta = atan2(ux*vy - uy*vx, ux*vx + uy*vy)
    movsd xmm0, [rbp - 136]
    mulsd xmm0, [rbp - 160]     ; ux*vy
    movsd xmm2, [rbp - 144]
    mulsd xmm2, [rbp - 152]     ; uy*vx
    subsd xmm0, xmm2            ; cross
    movsd xmm1, [rbp - 136]
    mulsd xmm1, [rbp - 152]     ; ux*vx
    movsd xmm2, [rbp - 144]
    mulsd xmm2, [rbp - 160]     ; uy*vy
    addsd xmm1, xmm2            ; dot
    call _svg_atan2

    ; Adjust dtheta sign according to sweep flag
    cmp dword [rbx + 60], 0
    jne .sw_pos
    ucomisd xmm0, [rel svg_d0]
    jbe .dth_ok
    subsd xmm0, [rel svg_d2pi]
    jmp .dth_ok
.sw_pos:
    ucomisd xmm0, [rel svg_d0]
    jae .dth_ok
    addsd xmm0, [rel svg_d2pi]
.dth_ok:
    movsd [rbp - 128], xmm0     ; dtheta

    ; Choose step count N = clamp(ceil(|dtheta| / (pi/8)), 4, 16)
    andpd xmm0, [rel svg_sign_mask]
    divsd xmm0, [rel svg_dpi8]
    cvttsd2si r12d, xmm0
    inc r12d
    cmp r12d, 4
    jge .n_hi
    mov r12d, 4
.n_hi:
    cmp r12d, 16
    jle .n_ok
    mov r12d, 16
.n_ok:
    movsd xmm0, [rel svg_d1]
    cvtsi2sd xmm1, r12d
    divsd xmm0, xmm1
    movsd [rbp - 200], xmm0     ; inv_n = 1.0 / N

    movsd xmm0, [rbx]
    movsd xmm1, [rbx + 8]
    movsd [rbp - 168], xmm0     ; prev_x = x1
    movsd [rbp - 176], xmm1     ; prev_y = y1
    mov r13d, 1                 ; i = 1..N

.arc_loop:
    cmp r13d, r12d
    jg .done
    cmp r13d, r12d
    jne .arc_mid
    ; Exact endpoint on final segment
    movsd xmm2, [rbx + 40]
    movsd xmm3, [rbx + 48]
    jmp .arc_emit
.arc_mid:
    cvtsi2sd xmm0, r13d
    mulsd xmm0, [rbp - 200]
    mulsd xmm0, [rbp - 128]
    addsd xmm0, [rbp - 120]     ; ang = theta1 + dtheta * (i / N)
    call _svg_sincos            ; xmm0=sa, xmm1=ca
    mulsd xmm1, [rbp - 40]      ; ex = rx * ca
    mulsd xmm0, [rbp - 48]      ; ey = ry * sa
    ; nx = cos_p*ex - sin_p*ey + cx
    movsd xmm2, [rbp - 64]
    mulsd xmm2, xmm1
    movsd xmm4, [rbp - 56]
    mulsd xmm4, xmm0
    subsd xmm2, xmm4
    addsd xmm2, [rbp - 104]
    ; ny = sin_p*ex + cos_p*ey + cy
    movsd xmm3, [rbp - 56]
    mulsd xmm3, xmm1
    movsd xmm4, [rbp - 64]
    mulsd xmm4, xmm0
    addsd xmm3, xmm4
    addsd xmm3, [rbp - 112]
.arc_emit:
    movsd [rbp - 184], xmm2
    movsd [rbp - 192], xmm3
    movsd xmm0, [rbp - 168]
    movsd xmm1, [rbp - 176]
    call _svg_add_seg
    movsd xmm2, [rbp - 184]
    movsd xmm3, [rbp - 192]
    movsd [rbp - 168], xmm2
    movsd [rbp - 176], xmm3
    inc r13d
    jmp .arc_loop

.straight:
    movsd xmm0, [rbx]
    movsd xmm1, [rbx + 8]
    movsd xmm2, [rbx + 40]
    movsd xmm3, [rbx + 48]
    call _svg_add_seg

.done:
    add rsp, 200
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _svg_draw_path()
; Complete SVG <path d="..."> parser & rasterizer:
;   M/m, L/l, H/h, V/v, C/c, S/s, Q/q, T/t, A/a, Z/z
; with smooth control point reflection, compact arc flags, and iteration cap.
; ============================================================================
_svg_draw_path:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 216                ; 6 pushes + ret + 216 = 272 (16-byte aligned)
    ; [rbp-48]=d_ptr, [rbp-56]=d_len, [rbp-64]=cons
    ; [rbp-72]=cur_x, [rbp-80]=cur_y, [rbp-88]=start_x, [rbp-96]=start_y
    ; [rbp-160..rbp-97] = scratch 64B (cubic pts[8] or arc params)
    ; [rbp-168]=last_c2x, [rbp-176]=last_c2y
    ; [rbp-184]=last_qx, [rbp-192]=last_qy
    ; [rbp-196]=prev_cmd (dword), [rbp-200]=iter_cnt (dword)

    lea rdi, [rel sa_d]
    mov esi, 1
    lea rdx, [rbp - 48]
    lea rcx, [rbp - 56]
    call _svg_find_attr
    test eax, eax
    jz .done

    mov r12, [rbp - 48]
    mov r13, [rbp - 56]
    xor r14, r14                ; pos
    xor r15d, r15d              ; active cmd = 0
    xorpd xmm0, xmm0
    movsd [rbp - 72], xmm0
    movsd [rbp - 80], xmm0
    movsd [rbp - 88], xmm0
    movsd [rbp - 96], xmm0
    movsd [rbp - 168], xmm0
    movsd [rbp - 176], xmm0
    movsd [rbp - 184], xmm0
    movsd [rbp - 192], xmm0
    mov dword [rbp - 196], 0
    mov dword [rbp - 200], 0
    mov dword [rel g_svg_edge_cnt], 0
    mov dword [rel g_svg_seg_cnt], 0

.ploop:
    mov eax, [rbp - 200]
    cmp eax, SVG_MAX_PATH_ITERS
    jge .prast
    inc eax
    mov [rbp - 200], eax

.pskip:
    cmp r14, r13
    jae .prast
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .ps_inc
    cmp al, ','
    je .ps_inc
    jmp .pchk
.ps_inc:
    inc r14
    jmp .pskip

.pchk:
    mov ecx, eax
    or ecx, 32
    cmp cl, 'a'
    jb .pdispatch
    cmp cl, 'z'
    ja .pdispatch
    mov r15d, eax               ; new cmd
    inc r14

.pdispatch:
    cmp r15d, 'M'
    je .cmd_M
    cmp r15d, 'm'
    je .cmd_m
    cmp r15d, 'L'
    je .cmd_L
    cmp r15d, 'l'
    je .cmd_l
    cmp r15d, 'H'
    je .cmd_H
    cmp r15d, 'h'
    je .cmd_h
    cmp r15d, 'V'
    je .cmd_V
    cmp r15d, 'v'
    je .cmd_v
    cmp r15d, 'C'
    je .cmd_C
    cmp r15d, 'c'
    je .cmd_c
    cmp r15d, 'S'
    je .cmd_S
    cmp r15d, 's'
    je .cmd_s
    cmp r15d, 'Q'
    je .cmd_Q
    cmp r15d, 'q'
    je .cmd_q
    cmp r15d, 'T'
    je .cmd_T
    cmp r15d, 't'
    je .cmd_t
    cmp r15d, 'A'
    je .cmd_A
    cmp r15d, 'a'
    je .cmd_a
    cmp r15d, 'Z'
    je .cmd_Z
    cmp r15d, 'z'
    je .cmd_Z
    inc r14
    jmp .ploop

.cmd_M:
    call .read_d
    jz .prast
    movsd [rbp - 72], xmm0
    movsd [rbp - 88], xmm0
    call .read_d
    jz .prast
    movsd [rbp - 80], xmm0
    movsd [rbp - 96], xmm0
    mov dword [rbp - 196], 'M'
    mov r15d, 'L'               ; subsequent pairs are implicit L
    jmp .ploop

.cmd_m:
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 72], xmm0
    movsd [rbp - 88], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movsd [rbp - 80], xmm0
    movsd [rbp - 96], xmm0
    mov dword [rbp - 196], 'm'
    mov r15d, 'l'
    jmp .ploop

.cmd_L:
    call .read_d
    jz .prast
    movsd [rbp - 160], xmm0
    call .read_d
    jz .prast
    movapd xmm3, xmm0
    movsd xmm2, [rbp - 160]
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd [rbp - 72], xmm2
    movsd [rbp - 80], xmm3
    mov dword [rbp - 196], 'L'
    call _svg_add_seg
    jmp .ploop

.cmd_l:
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 160], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movapd xmm3, xmm0
    movsd xmm2, [rbp - 160]
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd [rbp - 72], xmm2
    movsd [rbp - 80], xmm3
    mov dword [rbp - 196], 'l'
    call _svg_add_seg
    jmp .ploop

.cmd_H:
    call .read_d
    jz .prast
    movapd xmm2, xmm0
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movapd xmm3, xmm1
    movsd [rbp - 72], xmm2
    mov dword [rbp - 196], 'H'
    call _svg_add_seg
    jmp .ploop

.cmd_h:
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movapd xmm2, xmm0
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movapd xmm3, xmm1
    movsd [rbp - 72], xmm2
    mov dword [rbp - 196], 'h'
    call _svg_add_seg
    jmp .ploop

.cmd_V:
    call .read_d
    jz .prast
    movapd xmm3, xmm0
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movapd xmm2, xmm0
    movsd [rbp - 80], xmm3
    mov dword [rbp - 196], 'V'
    call _svg_add_seg
    jmp .ploop

.cmd_v:
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movapd xmm3, xmm0
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movapd xmm2, xmm0
    movsd [rbp - 80], xmm3
    mov dword [rbp - 196], 'v'
    call _svg_add_seg
    jmp .ploop

.cmd_Q:
    call .read_d
    jz .prast
    movsd [rbp - 160], xmm0
    movsd [rbp - 184], xmm0     ; last_qx
    call .read_d
    jz .prast
    movsd [rbp - 152], xmm0
    movsd [rbp - 192], xmm0     ; last_qy
    call .read_d
    jz .prast
    movsd [rbp - 144], xmm0
    call .read_d
    jz .prast
    movapd xmm5, xmm0
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd xmm2, [rbp - 160]
    movsd xmm3, [rbp - 152]
    movsd xmm4, [rbp - 144]
    movsd [rbp - 72], xmm4
    movsd [rbp - 80], xmm5
    mov dword [rbp - 196], 'Q'
    call _svg_flatten_quad
    jmp .ploop

.cmd_q:
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 160], xmm0
    movsd [rbp - 184], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movsd [rbp - 152], xmm0
    movsd [rbp - 192], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 144], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movapd xmm5, xmm0
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd xmm2, [rbp - 160]
    movsd xmm3, [rbp - 152]
    movsd xmm4, [rbp - 144]
    movsd [rbp - 72], xmm4
    movsd [rbp - 80], xmm5
    mov dword [rbp - 196], 'q'
    call _svg_flatten_quad
    jmp .ploop

.cmd_T:
    ; Reflect last quadratic control point if prev was Q/q/T/t
    mov eax, [rbp - 196]
    or eax, 32
    cmp al, 'q'
    je .t_refl
    cmp al, 't'
    je .t_refl
    movsd xmm2, [rbp - 72]
    movsd xmm3, [rbp - 80]
    jmp .t_got_c
.t_refl:
    movsd xmm2, [rbp - 72]
    addsd xmm2, xmm2
    subsd xmm2, [rbp - 184]
    movsd xmm3, [rbp - 80]
    addsd xmm3, xmm3
    subsd xmm3, [rbp - 192]
.t_got_c:
    movsd [rbp - 160], xmm2
    movsd [rbp - 152], xmm3
    movsd [rbp - 184], xmm2
    movsd [rbp - 192], xmm3
    call .read_d
    jz .prast
    movsd [rbp - 144], xmm0
    call .read_d
    jz .prast
    movapd xmm5, xmm0
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd xmm2, [rbp - 160]
    movsd xmm3, [rbp - 152]
    movsd xmm4, [rbp - 144]
    movsd [rbp - 72], xmm4
    movsd [rbp - 80], xmm5
    mov dword [rbp - 196], 'T'
    call _svg_flatten_quad
    jmp .ploop

.cmd_t:
    mov eax, [rbp - 196]
    or eax, 32
    cmp al, 'q'
    je .tr_refl
    cmp al, 't'
    je .tr_refl
    movsd xmm2, [rbp - 72]
    movsd xmm3, [rbp - 80]
    jmp .tr_got_c
.tr_refl:
    movsd xmm2, [rbp - 72]
    addsd xmm2, xmm2
    subsd xmm2, [rbp - 184]
    movsd xmm3, [rbp - 80]
    addsd xmm3, xmm3
    subsd xmm3, [rbp - 192]
.tr_got_c:
    movsd [rbp - 160], xmm2
    movsd [rbp - 152], xmm3
    movsd [rbp - 184], xmm2
    movsd [rbp - 192], xmm3
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 144], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movapd xmm5, xmm0
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd xmm2, [rbp - 160]
    movsd xmm3, [rbp - 152]
    movsd xmm4, [rbp - 144]
    movsd [rbp - 72], xmm4
    movsd [rbp - 80], xmm5
    mov dword [rbp - 196], 't'
    call _svg_flatten_quad
    jmp .ploop

.cmd_C:
    movsd xmm0, [rbp - 72]
    movsd [rbp - 160], xmm0
    movsd xmm0, [rbp - 80]
    movsd [rbp - 152], xmm0
    call .read_d
    jz .prast
    movsd [rbp - 144], xmm0
    call .read_d
    jz .prast
    movsd [rbp - 136], xmm0
    call .read_d
    jz .prast
    movsd [rbp - 128], xmm0
    movsd [rbp - 168], xmm0     ; last_c2x
    call .read_d
    jz .prast
    movsd [rbp - 120], xmm0
    movsd [rbp - 176], xmm0     ; last_c2y
    call .read_d
    jz .prast
    movsd [rbp - 112], xmm0
    movsd [rbp - 72], xmm0
    call .read_d
    jz .prast
    movsd [rbp - 104], xmm0
    movsd [rbp - 80], xmm0
    mov dword [rbp - 196], 'C'
    lea rdi, [rbp - 160]
    call _svg_flatten_cubic
    jmp .ploop

.cmd_c:
    movsd xmm0, [rbp - 72]
    movsd [rbp - 160], xmm0
    movsd xmm0, [rbp - 80]
    movsd [rbp - 152], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 144], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movsd [rbp - 136], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 128], xmm0
    movsd [rbp - 168], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movsd [rbp - 120], xmm0
    movsd [rbp - 176], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 112], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movsd [rbp - 104], xmm0
    movsd xmm0, [rbp - 112]
    movsd [rbp - 72], xmm0
    movsd xmm0, [rbp - 104]
    movsd [rbp - 80], xmm0
    mov dword [rbp - 196], 'c'
    lea rdi, [rbp - 160]
    call _svg_flatten_cubic
    jmp .ploop

.cmd_S:
    movsd xmm0, [rbp - 72]
    movsd [rbp - 160], xmm0
    movsd xmm1, [rbp - 80]
    movsd [rbp - 152], xmm1
    mov eax, [rbp - 196]
    or eax, 32
    cmp al, 'c'
    je .s_refl
    cmp al, 's'
    je .s_refl
    movsd [rbp - 144], xmm0
    movsd [rbp - 136], xmm1
    jmp .s_rd
.s_refl:
    addsd xmm0, xmm0
    subsd xmm0, [rbp - 168]
    movsd [rbp - 144], xmm0
    addsd xmm1, xmm1
    subsd xmm1, [rbp - 176]
    movsd [rbp - 136], xmm1
.s_rd:
    call .read_d
    jz .prast
    movsd [rbp - 128], xmm0
    movsd [rbp - 168], xmm0
    call .read_d
    jz .prast
    movsd [rbp - 120], xmm0
    movsd [rbp - 176], xmm0
    call .read_d
    jz .prast
    movsd [rbp - 112], xmm0
    movsd [rbp - 72], xmm0
    call .read_d
    jz .prast
    movsd [rbp - 104], xmm0
    movsd [rbp - 80], xmm0
    mov dword [rbp - 196], 'S'
    lea rdi, [rbp - 160]
    call _svg_flatten_cubic
    jmp .ploop

.cmd_s:
    movsd xmm0, [rbp - 72]
    movsd [rbp - 160], xmm0
    movsd xmm1, [rbp - 80]
    movsd [rbp - 152], xmm1
    mov eax, [rbp - 196]
    or eax, 32
    cmp al, 'c'
    je .sr_refl
    cmp al, 's'
    je .sr_refl
    movsd [rbp - 144], xmm0
    movsd [rbp - 136], xmm1
    jmp .sr_rd
.sr_refl:
    addsd xmm0, xmm0
    subsd xmm0, [rbp - 168]
    movsd [rbp - 144], xmm0
    addsd xmm1, xmm1
    subsd xmm1, [rbp - 176]
    movsd [rbp - 136], xmm1
.sr_rd:
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 128], xmm0
    movsd [rbp - 168], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movsd [rbp - 120], xmm0
    movsd [rbp - 176], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 112], xmm0
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movsd [rbp - 104], xmm0
    movsd xmm0, [rbp - 112]
    movsd [rbp - 72], xmm0
    movsd xmm0, [rbp - 104]
    movsd [rbp - 80], xmm0
    mov dword [rbp - 196], 's'
    lea rdi, [rbp - 160]
    call _svg_flatten_cubic
    jmp .ploop

.cmd_A:
    movsd xmm0, [rbp - 72]
    movsd [rbp - 160], xmm0     ; x1
    movsd xmm0, [rbp - 80]
    movsd [rbp - 152], xmm0     ; y1
    call .read_d
    jz .prast
    movsd [rbp - 144], xmm0     ; rx
    call .read_d
    jz .prast
    movsd [rbp - 136], xmm0     ; ry
    call .read_d
    jz .prast
    movsd [rbp - 128], xmm0     ; x_rot
    call .read_flag
    js .prast
    mov [rbp - 104], eax        ; large_arc
    call .read_flag
    js .prast
    mov [rbp - 100], eax        ; sweep
    call .read_d
    jz .prast
    movsd [rbp - 120], xmm0     ; x2
    call .read_d
    jz .prast
    movsd [rbp - 112], xmm0     ; y2
    movsd xmm0, [rbp - 120]
    movsd [rbp - 72], xmm0
    movsd xmm0, [rbp - 112]
    movsd [rbp - 80], xmm0
    mov dword [rbp - 196], 'A'
    lea rdi, [rbp - 160]
    call _svg_flatten_arc
    jmp .ploop

.cmd_a:
    movsd xmm0, [rbp - 72]
    movsd [rbp - 160], xmm0     ; x1
    movsd xmm0, [rbp - 80]
    movsd [rbp - 152], xmm0     ; y1
    call .read_d
    jz .prast
    movsd [rbp - 144], xmm0     ; rx
    call .read_d
    jz .prast
    movsd [rbp - 136], xmm0     ; ry
    call .read_d
    jz .prast
    movsd [rbp - 128], xmm0     ; x_rot
    call .read_flag
    js .prast
    mov [rbp - 104], eax        ; large_arc
    call .read_flag
    js .prast
    mov [rbp - 100], eax        ; sweep
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 72]
    movsd [rbp - 120], xmm0     ; x2
    call .read_d
    jz .prast
    addsd xmm0, [rbp - 80]
    movsd [rbp - 112], xmm0     ; y2
    movsd xmm0, [rbp - 120]
    movsd [rbp - 72], xmm0
    movsd xmm0, [rbp - 112]
    movsd [rbp - 80], xmm0
    mov dword [rbp - 196], 'a'
    lea rdi, [rbp - 160]
    call _svg_flatten_arc
    jmp .ploop

.cmd_Z:
    movsd xmm0, [rbp - 72]
    movsd xmm1, [rbp - 80]
    movsd xmm2, [rbp - 88]
    movsd xmm3, [rbp - 96]
    movsd [rbp - 72], xmm2
    movsd [rbp - 80], xmm3
    mov dword [rbp - 196], 'Z'
    call _svg_add_seg
    xor r15d, r15d
    jmp .ploop

; Local helper: reads double at r12+r14, advances r14, sets ZF=1 on EOF/fail
.read_d:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    lea rdx, [rbp - 64]
    call _svg_parse_double
    mov rax, [rbp - 64]
    add r14, rax
    test rax, rax
    ret

; Local helper: reads single arc flag at r12+r14, advances r14, sets SF=1 on fail
.read_flag:
    lea rdi, [r12 + r14]
    mov rsi, r13
    sub rsi, r14
    lea rdx, [rbp - 64]
    call _svg_parse_arc_flag
    add r14, [rbp - 64]
    test eax, eax
    ret

.prast:
    call _svg_fill_edges
    call _svg_stroke_segs
.done:
    add rsp, 216
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _svg_draw_text(rdi=txt_ptr, esi=txt_len)
; ============================================================================
_svg_draw_text:
    test rdi, rdi
    jz .ret_now
    test esi, esi
    jle .ret_now

    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    mov r12, rdi
    mov r13d, esi

    mov rax, [rel g_svg_pixels]
    mov [rsp + FB_PIXELS], rax
    mov qword [rsp + FB_ALLOC_SIZE], 0
    mov eax, [rel g_svg_w]
    mov [rsp + FB_WIDTH], eax
    shl eax, 2
    mov [rsp + FB_STRIDE], eax
    mov eax, [rel g_svg_h]
    mov [rsp + FB_HEIGHT], eax

    lea rdi, [rel sa_x]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp + 48], xmm0
    lea rdi, [rel sa_y]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movapd xmm1, xmm0
    movsd xmm0, [rsp + 48]
    call _svg_xform_pt
    cvttsd2si r14d, xmm0
    cvttsd2si r15d, xmm1

    call _svg_cur_state
    cmp byte [rax + SST_HAS_FILL], 0
    je .done
    mov ecx, [rax + SST_FILL_COL]
    cmp byte [rax + SST_FILL_IS_CC], 0
    je .tc_ok
    mov ecx, [rax + SST_CUR_COLOR]
.tc_ok:
    or ecx, 0xFF000000
    mov [rsp + 40], ecx
    mov eax, [rax + SST_FONT_SIZE]
    mov [rsp + 44], eax
    mov edx, eax
    imul edx, 3
    shr edx, 2
    sub r15d, edx

    call ttf_is_active
    test eax, eax
    jz .fb_fallback

    xor ebx, ebx
.ttf_loop:
    cmp ebx, r13d
    jge .done
    mov rdi, rsp
    mov esi, r14d
    mov edx, r15d
    movzx ecx, byte [r12 + rbx]
    mov r8d, [rsp + 44]
    mov r9d, [rsp + 40]
    call ttf_draw_char
    add r14d, eax
    inc ebx
    jmp .ttf_loop

.fb_fallback:
    mov rdi, rsp
    mov esi, r14d
    mov edx, r15d
    mov rcx, r12
    mov r8d, r13d
    mov r9d, [rsp + 40]
    sub rsp, 16
    mov qword [rsp], 0
    call fb_draw_text
    add rsp, 16

.done:
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_now:
    ret

; ============================================================================
; Internal: _svg_apply_viewbox_matrix(xmm0=vb_x, xmm1=vb_y, xmm2=vb_w, xmm3=vb_h,
;                                     xmm4=dst_w, xmm5=dst_h, edi=preserve_ar)
; Post-multiplies viewBox mapping onto current state.
; If preserve_ar != 0, applies SVG default xMidYMid meet; else stretches.
; ============================================================================
_svg_apply_viewbox_matrix:
    ucomisd xmm2, [rel svg_d0]
    jbe .ret_now
    ucomisd xmm3, [rel svg_d0]
    jbe .ret_now
    ucomisd xmm4, [rel svg_d0]
    jbe .ret_now
    ucomisd xmm5, [rel svg_d0]
    jbe .ret_now

    ; sx = dst_w / vb_w, sy = dst_h / vb_h
    movapd xmm6, xmm4
    divsd xmm6, xmm2            ; sx
    movapd xmm7, xmm5
    divsd xmm7, xmm3            ; sy

    test edi, edi
    jz .non_uniform
    ; Uniform xMidYMid meet: s = min(sx, sy)
    minsd xmm6, xmm7
    movapd xmm7, xmm6
    ; tx = (dst_w - vb_w * s) * 0.5 - vb_x * s
    movapd xmm8, xmm2
    mulsd xmm8, xmm6
    subsd xmm4, xmm8
    mulsd xmm4, [rel svg_dhalf]
    mulsd xmm0, xmm6
    subsd xmm4, xmm0            ; tx
    ; ty = (dst_h - vb_h * s) * 0.5 - vb_y * s
    movapd xmm8, xmm3
    mulsd xmm8, xmm7
    subsd xmm5, xmm8
    mulsd xmm5, [rel svg_dhalf]
    mulsd xmm1, xmm7
    subsd xmm5, xmm1            ; ty
    jmp .apply

.non_uniform:
    xorpd xmm4, xmm4
    subsd xmm4, xmm0
    mulsd xmm4, xmm6            ; tx = -vb_x * sx
    xorpd xmm5, xmm5
    subsd xmm5, xmm1
    mulsd xmm5, xmm7            ; ty = -vb_y * sy

.apply:
    movapd xmm0, xmm6           ; ta = sx
    xorpd xmm1, xmm1            ; tb = 0
    xorpd xmm2, xmm2            ; tc = 0
    movapd xmm3, xmm7           ; td = sy
    ; xmm4 = te, xmm5 = tf
    call _svg_mul_matrix
.ret_now:
    ret

; ============================================================================
; Internal: _svg_find_dom_id(rdi=doc_ptr, rsi=id_ptr, rdx=id_len) -> eax (idx or -1)
; Scans DOM document for an element with matching id="..." attribute.
; ============================================================================
_svg_find_dom_id:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                ; doc_ptr
    mov r12, rsi                ; id_ptr
    mov r13, rdx                ; id_len
    test r13, r13
    jle .miss

    mov r14d, [rbx + DOC_NODE_COUNT]
    cmp r14d, DOM_MAX_NODES
    jle .cnt_ok
    mov r14d, DOM_MAX_NODES
.cnt_ok:
    xor r15d, r15d              ; node_idx = 0
.nloop:
    cmp r15d, r14d
    jge .miss
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    lea r8, [rax + rcx]
    cmp dword [r8 + NODE_TYPE], NODE_ELEMENT
    jne .nnext
    mov eax, [r8 + NODE_FIRST_ATTR]
    mov r9, [rbx + DOC_ATTRS_PTR]
    mov r10d, [rbx + DOC_ATTR_COUNT]
.aloop:
    test eax, eax
    js .nnext
    cmp eax, r10d
    jge .nnext
    movsxd rcx, eax
    shl rcx, 5
    lea r11, [r9 + rcx]
    ; Quick check: attr name len == 2 && val len == id_len
    cmp dword [r11 + ATTR_NAME_LEN], 2
    jne .anext
    mov ecx, [r11 + ATTR_VAL_LEN]
    cmp rcx, r13
    jne .anext
    mov rdi, [r11 + ATTR_NAME_PTR]
    test rdi, rdi
    jz .anext
    movzx edx, byte [rdi]
    or edx, 32
    cmp dl, 'i'
    jne .anext
    movzx edx, byte [rdi + 1]
    or edx, 32
    cmp dl, 'd'
    jne .anext
    ; Exact byte match on id value
    mov rdi, [r11 + ATTR_VAL_PTR]
    test rdi, rdi
    jz .anext
    xor rcx, rcx
.vcmp:
    cmp rcx, r13
    jae .hit
    mov dl, [rdi + rcx]
    cmp dl, [r12 + rcx]
    jne .anext
    inc rcx
    jmp .vcmp
.anext:
    mov eax, [r11 + ATTR_NEXT]
    jmp .aloop
.nnext:
    inc r15d
    jmp .nloop
.hit:
    mov eax, r15d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.miss:
    mov eax, -1
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_find_xml_id(rdi=xml, rsi=len, rdx=id, rcx=id_len,
;                            r8=out_start, r9=out_end) -> eax (1 found, 0 no)
; Locates an XML element with id="..." and returns its full byte span.
; ============================================================================
_svg_find_xml_id:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; aligned
    ; [rbp-48]=id_ptr, [rbp-56]=id_len, [rbp-64]=out_s, [rbp-72]=out_e
    ; [rbp-80]=tag_start, [rbp-88]=self_close
    mov [rbp - 48], rdx
    mov [rbp - 56], rcx
    mov [rbp - 64], r8
    mov [rbp - 72], r9
    mov r12, rdi                ; xml
    mov r13, rsi                ; len
    xor r14, r14                ; pos

.scan:
    cmp r14, r13
    jae .miss
    cmp byte [r12 + r14], '<'
    je .lt
    inc r14
    jmp .scan

.lt:
    mov [rbp - 80], r14         ; tag_start
    inc r14
    cmp r14, r13
    jae .miss
    movzx eax, byte [r12 + r14]
    cmp al, '?'
    je .sk_gt
    cmp al, '/'
    je .sk_gt
    cmp al, '!'
    je .sk_cmt

    ; Skip tag name
.tn:
    cmp r14, r13
    jae .miss
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .attrs
    cmp al, '>'
    je .no_hit_gt
    cmp al, '/'
    je .attrs
    inc r14
    jmp .tn

.attrs:
    xor r15d, r15d              ; matched_id = 0
    mov qword [rbp - 88], 0     ; self_close = 0
.al:
    cmp r14, r13
    jae .miss
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .aws
    cmp al, '>'
    je .agt
    cmp al, '/'
    je .aslash

    mov rbx, r14                ; an_start
.an:
    cmp r14, r13
    jae .miss
    movzx eax, byte [r12 + r14]
    cmp al, '='
    je .an_e
    cmp al, ' '
    jbe .an_e
    cmp al, '>'
    je .an_e
    cmp al, '/'
    je .an_e
    inc r14
    jmp .an
.an_e:
    mov r8, r14
    sub r8, rbx                 ; an_len
.aw1:
    cmp r14, r13
    jae .miss
    cmp byte [r12 + r14], ' '
    ja .aeq
    inc r14
    jmp .aw1
.aeq:
    cmp byte [r12 + r14], '='
    jne .al
    inc r14
.aw2:
    cmp r14, r13
    jae .miss
    cmp byte [r12 + r14], ' '
    ja .av
    inc r14
    jmp .aw2
.av:
    movzx ecx, byte [r12 + r14]
    cmp cl, '"'
    je .aq
    cmp cl, "'"
    je .aq
    mov r9, r14
.auq:
    cmp r14, r13
    jae .av_chk
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .av_chk
    cmp al, '>'
    je .av_chk
    inc r14
    jmp .auq
.aq:
    inc r14
    mov r9, r14
.aqs:
    cmp r14, r13
    jae .av_chk
    cmp byte [r12 + r14], cl
    je .aqe
    inc r14
    jmp .aqs
.aqe:
    mov r10, r14
    sub r10, r9
    inc r14
    jmp .av_cmp
.av_chk:
    mov r10, r14
    sub r10, r9
.av_cmp:
    ; Check if attr name is "id" (len 2) and val == target id
    cmp r8, 2
    jne .al
    cmp r10, [rbp - 56]
    jne .al
    movzx eax, byte [r12 + rbx]
    or eax, 32
    cmp al, 'i'
    jne .al
    movzx eax, byte [r12 + rbx + 1]
    or eax, 32
    cmp al, 'd'
    jne .al
    mov rdi, [rbp - 48]
    lea rsi, [r12 + r9]
    xor rcx, rcx
.id_eq:
    cmp rcx, r10
    jae .id_hit
    mov al, [rsi + rcx]
    cmp al, [rdi + rcx]
    jne .al
    inc rcx
    jmp .id_eq
.id_hit:
    mov r15d, 1
    jmp .al

.aws:
    inc r14
    jmp .al
.aslash:
    inc r14
    cmp r14, r13
    jae .miss
    cmp byte [r12 + r14], '>'
    jne .al
    mov qword [rbp - 88], 1
    inc r14
    jmp .tag_end
.agt:
    inc r14
.tag_end:
    test r15d, r15d
    jz .scan
    ; Matched opening tag!
    cmp qword [rbp - 88], 0
    jne .found_slice

    ; Find matching closing tag by nesting depth
    mov ebx, 1                  ; depth = 1
.find_close:
    cmp r14, r13
    jae .found_slice
    cmp byte [r12 + r14], '<'
    je .fc_lt
    inc r14
    jmp .find_close
.fc_lt:
    inc r14
    cmp r14, r13
    jae .found_slice
    movzx eax, byte [r12 + r14]
    cmp al, '/'
    je .fc_close
    cmp al, '!'
    je .fc_skip
    cmp al, '?'
    je .fc_skip
    ; Scan nested opening tag respecting quotes to detect self-close
    xor ecx, ecx                ; quote = 0
    xor edx, edx                ; prev_slash = 0
.fc_open:
    cmp r14, r13
    jae .found_slice
    movzx eax, byte [r12 + r14]
    inc r14
    test ecx, ecx
    jnz .fc_inq
    cmp al, '"'
    je .fc_sq
    cmp al, "'"
    je .fc_sq
    cmp al, '>'
    je .fc_ogt
    cmp al, '/'
    sete dl
    jmp .fc_open
.fc_sq:
    mov ecx, eax
    xor edx, edx
    jmp .fc_open
.fc_inq:
    cmp eax, ecx
    jne .fc_open
    xor ecx, ecx
    jmp .fc_open
.fc_ogt:
    test edx, edx
    jnz .find_close             ; self-closing nested tag
    inc ebx
    jmp .find_close
.fc_close:
    cmp r14, r13
    jae .found_slice
    mov al, [r12 + r14]
    inc r14
    cmp al, '>'
    jne .fc_close
    dec ebx
    jz .found_slice
    jmp .find_close
.fc_skip:
    cmp r14, r13
    jae .found_slice
    mov al, [r12 + r14]
    inc r14
    cmp al, '>'
    jne .fc_skip
    jmp .find_close

.found_slice:
    mov rax, [rbp - 80]
    lea rcx, [r12 + rax]
    mov rdx, [rbp - 64]
    mov [rdx], rcx
    lea rcx, [r12 + r14]
    mov rdx, [rbp - 72]
    mov [rdx], rcx
    mov eax, 1
    jmp .ret

.no_hit_gt:
    inc r14
    jmp .scan
.sk_cmt:
    lea rax, [r14 + 3]
    cmp rax, r13
    jae .sk_gt
    cmp byte [r12 + r14 + 1], '-'
    jne .sk_gt
    cmp byte [r12 + r14 + 2], '-'
    jne .sk_gt
    add r14, 3
.cm_l:
    lea rax, [r14 + 2]
    cmp rax, r13
    jae .miss
    cmp byte [r12 + r14], '-'
    jne .cm_i
    cmp byte [r12 + r14 + 1], '-'
    jne .cm_i
    cmp byte [r12 + r14 + 2], '>'
    jne .cm_i
    add r14, 3
    jmp .scan
.cm_i:
    inc r14
    jmp .cm_l
.sk_gt:
    cmp r14, r13
    jae .miss
    mov al, [r12 + r14]
    inc r14
    cmp al, '>'
    je .scan
    jmp .sk_gt

.miss:
    xor eax, eax
.ret:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _svg_draw_use()
; Resolves <use href="#id" x="..." y="..." width="..." height="..."/>
; in either DOM mode (g_svg_cur_doc != 0) or XML mode (g_svg_xml_ptr != 0).
; ============================================================================
_svg_draw_use:
    cmp dword [rel g_svg_use_dep], SVG_MAX_USE_DEPTH
    jge .ret_now
    cmp dword [rel g_svg_elem_budget], 0
    jle .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 104                ; 6 pushes + ret + 104 = 160 (16-byte aligned)
    ; [rbp-48]=href_ptr, [rbp-56]=href_len
    ; [rbp-64]=ux, [rbp-72]=uy, [rbp-80]=uw, [rbp-88]=uh
    ; [rbp-96]=frag_s, [rbp-104]=frag_e
    ; [rbp-112]=vb_x, [rbp-120]=vb_y, [rbp-128]=vb_w, [rbp-136]=vb_h

    ; Find href or xlink:href
    lea rdi, [rel sa_href]
    mov esi, 4
    lea rdx, [rbp - 48]
    lea rcx, [rbp - 56]
    call _svg_find_attr
    test eax, eax
    jnz .got_href
    lea rdi, [rel sa_xlink_href]
    mov esi, 10
    lea rdx, [rbp - 48]
    lea rcx, [rbp - 56]
    call _svg_find_attr
    test eax, eax
    jz .done

.got_href:
    mov r12, [rbp - 48]
    mov r13, [rbp - 56]
.tl:
    test r13, r13
    jz .done
    cmp byte [r12], ' '
    ja .tr
    inc r12
    dec r13
    jmp .tl
.tr:
    test r13, r13
    jz .done
    cmp byte [r12 + r13 - 1], ' '
    ja .chk_hash
    dec r13
    jmp .tr
.chk_hash:
    cmp byte [r12], '#'
    jne .done
    inc r12
    dec r13
    test r13, r13
    jz .done

    ; Read <use> x, y, width, height before target attrs overwrite g_svg_attrs
    lea rdi, [rel sa_x]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rbp - 64], xmm0
    lea rdi, [rel sa_y]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rbp - 72], xmm0
    lea rdi, [rel sa_width]
    mov esi, 5
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rbp - 80], xmm0
    lea rdi, [rel sa_height]
    mov esi, 6
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rbp - 88], xmm0

    ; Apply translate(x, y) if non-zero
    movsd xmm4, [rbp - 64]
    movsd xmm5, [rbp - 72]
    ucomisd xmm4, [rel svg_d0]
    jne .do_tr
    ucomisd xmm5, [rel svg_d0]
    je .no_tr
.do_tr:
    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rel svg_d1]
    call _svg_mul_matrix
.no_tr:

    inc dword [rel g_svg_use_dep]

    mov rbx, [rel g_svg_cur_doc]
    test rbx, rbx
    jz .xml_mode

    ; --- DOM mode <use> ---
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call _svg_find_dom_id
    test eax, eax
    js .use_end
    mov r14d, eax               ; target_idx

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    lea r15, [rax + rcx]        ; target DomNode*

    mov rdi, rbx
    mov esi, r14d
    call _svg_load_dom_attrs

    ; Check if target is <symbol>, <svg>, <g>, or <a>
    cmp dword [r15 + NODE_TAG_ID], TAG_SVG
    je .dom_sym
    cmp dword [r15 + NODE_TAG_ID], TAG_A
    je .dom_grp
    mov rdi, [r15 + NODE_TEXT_PTR]
    mov esi, [r15 + NODE_TEXT_LEN]
    test rdi, rdi
    jz .use_end
    test esi, esi
    jle .use_end

    mov r12, rdi
    mov r13d, esi
    lea rdx, [rel st_symbol]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .dom_sym

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_g]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .dom_grp

    ; Target is a leaf shape (<path>, <rect>, <circle>, etc.)
    mov rdi, r12
    mov rsi, r13
    xor rdx, rdx
    xor ecx, ecx
    call _svg_dispatch_elem
    jmp .use_end

.dom_sym:
    call _svg_push_state
    call _svg_apply_common_attrs
    ; If target <symbol> has viewBox, map it using <use width/height>, OR outer <svg> canvas
    ; ONLY when outer <svg> itself had no viewBox (avoids double-scaling viewBox on <svg> + <symbol>!)
    movsd xmm4, [rbp - 80]
    movsd xmm5, [rbp - 88]
    ucomisd xmm4, [rel svg_d0]
    ja .ds_w_ok
    cmp dword [rel g_svg_root_has_vb], 0
    jne .dom_sym_kids
    cvtsi2sd xmm4, dword [rel g_svg_w]
.ds_w_ok:
    ucomisd xmm5, [rel svg_d0]
    ja .ds_h_ok
    cmp dword [rel g_svg_root_has_vb], 0
    jne .dom_sym_kids
    cvtsi2sd xmm5, dword [rel g_svg_h]
.ds_h_ok:
    ucomisd xmm4, [rel svg_d0]
    jbe .dom_sym_kids
    ucomisd xmm5, [rel svg_d0]
    jbe .dom_sym_kids
    movsd [rbp - 80], xmm4
    movsd [rbp - 88], xmm5
    lea rdi, [rel sa_viewbox]
    mov esi, 7
    lea rdx, [rbp - 96]
    lea rcx, [rbp - 104]
    call _svg_find_attr
    test eax, eax
    jz .dom_sym_kids
    mov rdi, [rbp - 96]
    mov rsi, [rbp - 104]
    lea rdx, [rbp - 136]
    call _svg_parse_viewbox
    test eax, eax
    jz .dom_sym_kids
    movsd xmm0, [rbp - 136]
    movsd xmm1, [rbp - 128]
    movsd xmm2, [rbp - 120]
    movsd xmm3, [rbp - 112]
    movsd xmm4, [rbp - 80]
    movsd xmm5, [rbp - 88]
    mov edi, 1
    call _svg_apply_viewbox_matrix
.dom_sym_kids:
    mov r14d, [r15 + NODE_FIRST_CHILD]
.dsk_l:
    test r14d, r14d
    js .dom_pop
    mov rdi, rbx
    mov esi, r14d
    call _svg_walk_dom
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r14d
    shl rcx, 7
    mov r14d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .dsk_l

.dom_grp:
    call _svg_push_state
    call _svg_apply_common_attrs
    jmp .dom_sym_kids

.dom_pop:
    call _svg_pop_state
    jmp .use_end

    ; --- XML mode <use> ---
.xml_mode:
    mov rdi, [rel g_svg_xml_ptr]
    mov rsi, [rel g_svg_xml_len]
    test rdi, rdi
    jz .use_end
    mov rdx, r12
    mov rcx, r13
    lea r8, [rbp - 96]
    lea r9, [rbp - 104]
    call _svg_find_xml_id
    test eax, eax
    jz .use_end
    mov rdi, [rbp - 96]
    mov rsi, [rbp - 104]
    sub rsi, rdi
    test rsi, rsi
    jle .use_end
    movsd xmm0, [rbp - 80]
    movsd xmm1, [rbp - 88]
    call _svg_render_xml_fragment

.use_end:
    dec dword [rel g_svg_use_dep]
.done:
    add rsp, 104
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ============================================================================
; Internal: _svg_parse_viewbox(rdi=str, rsi=len, rdx=out_4doubles) -> eax (1/0)
; Parses 4 doubles (vx, vy, vw, vh) into [rdx..rdx+31]. Returns 1 if vw>0 & vh>0.
; ============================================================================
_svg_parse_viewbox:
    push rbx
    push r12
    push r13
    push r14
    sub rsp, 24                 ; [rsp]=cons
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    xor ebx, ebx

    xor ecx, ecx
.loop:
    cmp ecx, 4
    jae .chk
    push rcx
    lea rdi, [r12 + rbx]
    mov rsi, r13
    sub rsi, rbx
    lea rdx, [rsp + 8]          ; [rsp+8] after push rcx = original [rsp]
    call _svg_parse_double
    pop rcx
    mov rax, [rsp]
    test rax, rax
    jz .fail
    add rbx, rax
    movsd [r14 + rcx * 8], xmm0
    inc ecx
    jmp .loop
.chk:
    movsd xmm0, [r14 + 16]
    ucomisd xmm0, [rel svg_d0]
    jbe .fail
    movsd xmm0, [r14 + 24]
    ucomisd xmm0, [rel svg_d0]
    jbe .fail
    mov eax, 1
    jmp .ret
.fail:
    xor eax, eax
.ret:
    add rsp, 24
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _svg_setup_canvas(rdi=img_asset_ptr, esi=req_w, edx=req_h) -> eax
; Smart sizing: CSS CE_WIDTH/CE_HEIGHT -> inline style -> <svg width/height>
; (px/em/rem, ignoring %) -> req_w/req_h -> viewBox [8..640] -> 300x150.
; ============================================================================
_svg_setup_canvas:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 152                ; 4 pushes + ret + 152 = 192 (16-byte aligned)
    ; [rbp-40]=img_asset, [rbp-44]=req_w, [rbp-48]=req_h
    ; [rbp-56]=w_dbl, [rbp-64]=h_dbl
    ; [rbp-96..rbp-65]=vb (4 doubles: -96=vx, -88=vy, -80=vw, -72=vh)
    ; [rbp-104]=vp, [rbp-112]=vl, [rbp-116]=has_vb, [rbp-120]=preserve_ar
    mov [rbp - 40], rdi
    mov [rbp - 44], esi
    mov [rbp - 48], edx
    mov dword [rbp - 116], 0
    mov dword [rbp - 120], 1    ; preserveAspectRatio default = xMidYMid meet

    xorpd xmm0, xmm0
    movsd [rbp - 56], xmm0
    movsd [rbp - 64], xmm0
    movsd [rbp - 96], xmm0
    movsd [rbp - 88], xmm0
    movsd [rbp - 80], xmm0
    movsd [rbp - 72], xmm0

    ; Parse optional viewBox="vx vy vw vh"
    lea rdi, [rel sa_viewbox]
    mov esi, 7
    lea rdx, [rbp - 104]
    lea rcx, [rbp - 112]
    call _svg_find_attr
    test eax, eax
    jz .no_vb
    mov rdi, [rbp - 104]
    mov rsi, [rbp - 112]
    lea rdx, [rbp - 96]
    call _svg_parse_viewbox
    mov [rbp - 116], eax
.no_vb:
    mov eax, [rbp - 116]
    mov [rel g_svg_root_has_vb], eax

    ; Check preserveAspectRatio="none"
    lea rdi, [rel sa_par]
    mov esi, 19
    lea rdx, [rbp - 104]
    lea rcx, [rbp - 112]
    call _svg_find_attr
    test eax, eax
    jz .par_done
    mov rdi, [rbp - 104]
    mov rsi, [rbp - 112]
    lea rdx, [rel sv_none]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jz .par_done
    mov dword [rbp - 120], 0
.par_done:

    ; 1) CSS computed width/height (from css_get_ext in svg_render_dom_node)
    mov eax, [rel g_svg_css_w]
    test eax, eax
    jle .chk_css_h
    cvtsi2sd xmm0, eax
    movsd [rbp - 56], xmm0
.chk_css_h:
    mov eax, [rel g_svg_css_h]
    test eax, eax
    jle .chk_style_dim
    cvtsi2sd xmm0, eax
    movsd [rbp - 64], xmm0

.chk_style_dim:
    ; 2) Inline style="width:...; height:..." if CSS didn't supply them
    lea rdi, [rel sa_style]
    mov esi, 5
    lea rdx, [rbp - 104]
    lea rcx, [rbp - 112]
    call _svg_find_attr
    test eax, eax
    jz .chk_attr_dim
    movsd xmm0, [rbp - 56]
    ucomisd xmm0, [rel svg_d0]
    ja .st_chk_h
    mov rdi, [rbp - 104]
    mov rsi, [rbp - 112]
    lea rdx, [rel sa_width]
    mov ecx, 5
    call _svg_extract_style_dim
    movsd [rbp - 56], xmm0
.st_chk_h:
    movsd xmm0, [rbp - 64]
    ucomisd xmm0, [rel svg_d0]
    ja .chk_attr_dim
    mov rdi, [rbp - 104]
    mov rsi, [rbp - 112]
    lea rdx, [rel sa_height]
    mov ecx, 6
    call _svg_extract_style_dim
    movsd [rbp - 64], xmm0

.chk_attr_dim:
    ; 3) <svg width="..." height="..."> attributes (with px/em/rem, ignoring %)
    movsd xmm0, [rbp - 56]
    ucomisd xmm0, [rel svg_d0]
    ja .attr_chk_h
    lea rdi, [rel sa_width]
    mov esi, 5
    lea rdx, [rbp - 104]
    lea rcx, [rbp - 112]
    call _svg_find_attr
    test eax, eax
    jz .attr_chk_h
    mov rdi, [rbp - 104]
    mov rsi, [rbp - 112]
    movsd xmm0, [rel g_svg_em_px]
    call _svg_parse_length
    movsd [rbp - 56], xmm0
.attr_chk_h:
    cmp dword [rel g_svg_css_h_auto], 0
    jne .chk_req
    movsd xmm0, [rbp - 64]
    ucomisd xmm0, [rel svg_d0]
    ja .chk_req
    lea rdi, [rel sa_height]
    mov esi, 6
    lea rdx, [rbp - 104]
    lea rcx, [rbp - 112]
    call _svg_find_attr
    test eax, eax
    jz .chk_req
    mov rdi, [rbp - 104]
    mov rsi, [rbp - 112]
    movsd xmm0, [rel g_svg_em_px]
    call _svg_parse_length
    movsd [rbp - 64], xmm0

.chk_req:
    ; 4) Caller req_w / req_h fallback (svg_decode_xml)
    movsd xmm0, [rbp - 56]
    ucomisd xmm0, [rel svg_d0]
    ja .req_chk_h
    cmp dword [rbp - 44], 0
    jle .req_chk_h
    cvtsi2sd xmm0, dword [rbp - 44]
    movsd [rbp - 56], xmm0
.req_chk_h:
    movsd xmm0, [rbp - 64]
    ucomisd xmm0, [rel svg_d0]
    ja .chk_aspect
    cmp dword [rbp - 48], 0
    jle .chk_aspect
    cvtsi2sd xmm0, dword [rbp - 48]
    movsd [rbp - 64], xmm0

.chk_aspect:
    ; 5) Derive single missing dimension from viewBox aspect ratio, or use
    ;    intrinsic viewBox clamped to [8..640] preserving aspect ratio!
    movsd xmm0, [rbp - 56]
    movsd xmm1, [rbp - 64]
    xor eax, eax
    ucomisd xmm0, [rel svg_d0]
    seta al                     ; al = has_w
    xor edx, edx
    ucomisd xmm1, [rel svg_d0]
    seta dl                     ; dl = has_h

    test al, al
    jnz .have_w
    test dl, dl
    jnz .only_h

    ; Neither width nor height specified: use viewBox if present
    cmp dword [rbp - 116], 0
    je .def_300x150
    movsd xmm0, [rbp - 80]      ; vb_w
    movsd xmm1, [rbp - 72]      ; vb_h
    ; Clamp intrinsic viewBox fallback to [8..640] preserving aspect ratio
    movapd xmm2, xmm0
    maxsd xmm2, xmm1            ; max_dim
    ucomisd xmm2, [rel svg_d8]
    jae .vb_chk_hi
    ; Scale tiny viewBox (e.g. 0..1) up to 16px max dim
    movsd xmm3, [rel svg_d16]
    divsd xmm3, xmm2
    mulsd xmm0, xmm3
    mulsd xmm1, xmm3
.vb_chk_hi:
    movapd xmm2, xmm0
    maxsd xmm2, xmm1
    ucomisd xmm2, [rel svg_d640]
    jbe .dims_ready
    movsd xmm3, [rel svg_d640]
    divsd xmm3, xmm2
    mulsd xmm0, xmm3
    mulsd xmm1, xmm3
    jmp .dims_ready

.def_300x150:
    movsd xmm0, [rel svg_d300]
    movsd xmm1, [rel svg_d150]
    jmp .dims_ready

.have_w:
    test dl, dl
    jnz .dims_ready             ; both w and h specified
    ; Only w specified: derive h from viewBox or square/half
    cmp dword [rbp - 116], 0
    je .w_no_vb
    movapd xmm1, xmm0
    mulsd xmm1, [rbp - 72]
    divsd xmm1, [rbp - 80]
    jmp .dims_ready
.w_no_vb:
    movsd xmm1, [rel svg_d150]
    jmp .dims_ready

.only_h:
    ; Only h specified: derive w from viewBox or 300
    cmp dword [rbp - 116], 0
    je .h_no_vb
    movapd xmm0, xmm1
    mulsd xmm0, [rbp - 80]
    divsd xmm0, [rbp - 72]
    jmp .dims_ready
.h_no_vb:
    movsd xmm0, [rel svg_d300]

.dims_ready:
    ; Clamp final dimensions to SVG_MAX_W x SVG_MAX_H preserving aspect ratio
    ucomisd xmm0, [rel svg_d800]
    jbe .chk_maxh
    movsd xmm2, [rel svg_d800]
    divsd xmm2, xmm0
    mulsd xmm0, xmm2
    mulsd xmm1, xmm2
.chk_maxh:
    ucomisd xmm1, [rel svg_d600]
    jbe .dims_int
    movsd xmm2, [rel svg_d600]
    divsd xmm2, xmm1
    mulsd xmm0, xmm2
    mulsd xmm1, xmm2
.dims_int:
    addsd xmm0, [rel svg_dhalf]
    addsd xmm1, [rel svg_dhalf]
    cvttsd2si r12d, xmm0        ; final w
    cvttsd2si r13d, xmm1        ; final h
    cmp r12d, 1
    jge .wi_ok
    mov r12d, 1
.wi_ok:
    cmp r13d, 1
    jge .hi_ok
    mov r13d, 1
.hi_ok:
    cmp r12d, SVG_MAX_W
    jle .wi_ok2
    mov r12d, SVG_MAX_W
.wi_ok2:
    cmp r13d, SVG_MAX_H
    jle .hi_ok2
    mov r13d, SVG_MAX_H
.hi_ok2:
    mov [rel g_svg_w], r12d
    mov [rel g_svg_h], r13d

    ; Allocate scratch buffer once if not already allocated
    cmp qword [rel g_svg_scratch], 0
    jne .alloc_pix
    mov rdi, SVG_SCRATCH_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rel g_svg_scratch], rax

.alloc_pix:
    mov eax, r12d
    imul rax, r13
    shl rax, 2
    add rax, 4095
    and rax, ~4095
    mov rbx, rax
    mov rdi, rbx
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rel g_svg_pixels], rax

    mov r8, [rbp - 40]
    mov [r8 + IMG_PIXELS], rax
    mov [r8 + IMG_ALLOC_SIZE], rbx
    mov [r8 + IMG_WIDTH], r12d
    mov [r8 + IMG_HEIGHT], r13d
    mov dword [r8 + IMG_VALID], 1

    ; Initialize root SVG graphics state [0]
    mov dword [rel g_svg_sp], 0
    mov dword [rel g_svg_skip_dep], 0
    mov dword [rel g_svg_use_dep], 0
    mov dword [rel g_svg_elem_budget], SVG_MAX_ELEMS
    lea r9, [rel g_svg_stack]

    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    movsd [r9 + SST_A], xmm0
    movsd [r9 + SST_B], xmm1
    movsd [r9 + SST_C], xmm1
    movsd [r9 + SST_D], xmm0
    movsd [r9 + SST_E], xmm1
    movsd [r9 + SST_F], xmm1
    movsd [r9 + SST_STROKE_W], xmm0
    movsd [r9 + SST_OPACITY], xmm0
    movsd [r9 + SST_FILL_OP], xmm0
    movsd [r9 + SST_STROKE_OP], xmm0
    mov dword [r9 + SST_FILL_COL], 0xFF000000
    mov dword [r9 + SST_STROKE_COL], 0xFF000000
    mov eax, [rel g_svg_init_cc]
    mov [r9 + SST_CUR_COLOR], eax
    mov dword [r9 + SST_FONT_SIZE], 15
    mov byte [r9 + SST_HAS_FILL], 1
    mov byte [r9 + SST_HAS_STROKE], 0
    mov byte [r9 + SST_FILL_RULE], 0
    mov byte [r9 + SST_FILL_IS_CC], 0
    mov byte [r9 + SST_STROKE_IS_CC], 0

    ; Apply viewBox transform if present
    cmp dword [rbp - 116], 0
    je .apply_root_attrs
    movsd xmm0, [rbp - 96]      ; vb_x
    movsd xmm1, [rbp - 88]      ; vb_y
    movsd xmm2, [rbp - 80]      ; vb_w
    movsd xmm3, [rbp - 72]      ; vb_h
    cvtsi2sd xmm4, r12d         ; dst_w
    cvtsi2sd xmm5, r13d         ; dst_h
    mov edi, [rbp - 120]        ; preserve_ar
    call _svg_apply_viewbox_matrix

.apply_root_attrs:
    call _svg_apply_common_attrs

    xor eax, eax
    jmp .ret
.fail:
    mov rax, -1
.ret:
    add rsp, 152
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _svg_dispatch_elem(rdi=tag_ptr, rsi=tag_len, rdx=txt_ptr, ecx=txt_len)
; ============================================================================
_svg_dispatch_elem:
    cmp dword [rel g_svg_elem_budget], 0
    jle .ret_now
    dec dword [rel g_svg_elem_budget]

    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    mov r15d, ecx

    call _svg_push_state
    call _svg_apply_common_attrs

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_path]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_path

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_rect]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_rect

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_circle]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .do_circle

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_ellipse]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .do_ellipse

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_line]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_line

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_polyline]
    mov ecx, 8
    call str_eq_ci
    test eax, eax
    jnz .do_polyline

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_polygon]
    mov ecx, 7
    call str_eq_ci
    test eax, eax
    jnz .do_polygon

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_text]
    mov ecx, 4
    call str_eq_ci
    test eax, eax
    jnz .do_text

    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel st_use]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jnz .do_use
    jmp .done

.do_rect:
    call _svg_draw_rect
    jmp .done
.do_circle:
    call _svg_draw_circle
    jmp .done
.do_ellipse:
    call _svg_draw_ellipse
    jmp .done
.do_line:
    call _svg_draw_line
    jmp .done
.do_polyline:
    xor edi, edi
    call _svg_draw_poly
    jmp .done
.do_polygon:
    mov edi, 1
    call _svg_draw_poly
    jmp .done
.do_path:
    call _svg_draw_path
    jmp .done
.do_text:
    mov rdi, r14
    mov esi, r15d
    call _svg_draw_text
    jmp .done
.do_use:
    call _svg_draw_use

.done:
    call _svg_pop_state
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_now:
    ret

; ============================================================================
; Internal: _svg_parse_xml_attrs(r12=xml, r13=len, r14=pos_after_tagname)
;   -> returns updated pos in r14, self_close (0/1) in rax.
; Populates g_svg_attrs[] / g_svg_attr_cnt.
; ============================================================================
_svg_parse_xml_attrs:
    mov dword [rel g_svg_attr_cnt], 0
    xor r11d, r11d              ; self_close = 0
.attr_loop:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .a_ws
    cmp al, '>'
    je .a_gt
    cmp al, '/'
    je .a_slash

    mov r15, r14
.an_scan:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, '='
    je .an_end
    cmp al, ' '
    jbe .an_end
    cmp al, '>'
    je .an_end
    cmp al, '/'
    je .an_end
    inc r14
    jmp .an_scan
.an_end:
    mov rbx, r14
    sub rbx, r15
.av_ws1:
    cmp r14, r13
    jae .done
    cmp byte [r12 + r14], ' '
    ja .av_eq
    inc r14
    jmp .av_ws1
.av_eq:
    cmp byte [r12 + r14], '='
    jne .attr_loop
    inc r14
.av_ws2:
    cmp r14, r13
    jae .done
    cmp byte [r12 + r14], ' '
    ja .av_val
    inc r14
    jmp .av_ws2
.av_val:
    movzx ecx, byte [r12 + r14]
    cmp cl, '"'
    je .av_q
    cmp cl, "'"
    je .av_q
    mov r8, r14
.av_unq:
    cmp r14, r13
    jae .av_store
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .av_store
    cmp al, '>'
    je .av_store
    inc r14
    jmp .av_unq
.av_q:
    inc r14
    mov r8, r14
.av_qscan:
    cmp r14, r13
    jae .av_store
    cmp byte [r12 + r14], cl
    je .av_qend
    inc r14
    jmp .av_qscan
.av_qend:
    mov r9, r14
    sub r9, r8
    inc r14
    jmp .av_save
.av_store:
    mov r9, r14
    sub r9, r8
.av_save:
    mov eax, [rel g_svg_attr_cnt]
    cmp eax, SVG_MAX_ATTRS
    jae .attr_loop
    mov ecx, eax
    inc eax
    mov [rel g_svg_attr_cnt], eax
    shl rcx, 5
    lea rdx, [rel g_svg_attrs]
    add rdx, rcx
    lea rcx, [r12 + r15]
    mov [rdx + XA_NPTR], rcx
    mov [rdx + XA_NLEN], rbx
    lea rcx, [r12 + r8]
    mov [rdx + XA_VPTR], rcx
    mov [rdx + XA_VLEN], r9
    jmp .attr_loop

.a_ws:
    inc r14
    jmp .attr_loop
.a_slash:
    inc r14
    cmp r14, r13
    jae .done
    cmp byte [r12 + r14], '>'
    jne .attr_loop
    mov r11d, 1
    inc r14
    jmp .done
.a_gt:
    inc r14
.done:
    mov eax, r11d
    ret

; ============================================================================
; Internal: _svg_render_xml_fragment(rdi=frag_ptr, rsi=frag_len, xmm0=use_w, xmm1=use_h)
; Renders an XML element slice referenced by <use href="#id">.
; Preserves caller's g_svg_sp and g_svg_skip_dep safely.
; ============================================================================
_svg_render_xml_fragment:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 136                ; 6 pushes + ret + 136 = 192 (16-byte aligned)
    ; [rbp-48]=saved_sp, [rbp-52]=saved_skip, [rbp-56]=first_tag
    ; [rbp-64]=tag_ptr, [rbp-72]=tag_len, [rbp-80]=self_close
    ; [rbp-88]=use_w, [rbp-96]=use_h
    ; [rbp-128..rbp-97]=vb(4 doubles), [rbp-136]=vp, [rbp-144]=vl
    mov eax, [rel g_svg_sp]
    mov [rbp - 48], eax
    mov eax, [rel g_svg_skip_dep]
    mov [rbp - 52], eax
    mov dword [rel g_svg_skip_dep], 0
    mov dword [rbp - 56], 1     ; first_tag = 1
    movsd [rbp - 88], xmm0
    movsd [rbp - 96], xmm1

    mov r12, rdi
    mov r13, rsi
    xor r14, r14

.loop:
    cmp r14, r13
    jae .done
    cmp dword [rel g_svg_elem_budget], 0
    jle .done
    cmp byte [r12 + r14], '<'
    je .lt
    inc r14
    jmp .loop

.lt:
    inc r14
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, '?'
    je .sk_gt
    cmp al, '!'
    je .sk_cmt
    cmp al, '/'
    je .close

    mov r15, r14
.tn:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .tn_e
    cmp al, '>'
    je .tn_e
    cmp al, '/'
    je .tn_e
    inc r14
    jmp .tn
.tn_e:
    lea rax, [r12 + r15]
    mov [rbp - 64], rax
    mov rax, r14
    sub rax, r15
    mov [rbp - 72], rax

    call _svg_parse_xml_attrs
    mov [rbp - 80], rax         ; self_close

    cmp dword [rel g_svg_skip_dep], 0
    je .not_skip
    cmp qword [rbp - 80], 0
    jne .loop
    inc dword [rel g_svg_skip_dep]
    jmp .loop

.not_skip:
    ; If this is the root target tag and it's <symbol> or <svg>, treat as container!
    cmp dword [rbp - 56], 0
    je .normal_tag
    mov dword [rbp - 56], 0

    mov rdi, [rbp - 64]
    mov rsi, [rbp - 72]
    lea rdx, [rel st_symbol]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .root_sym

    mov rdi, [rbp - 64]
    mov rsi, [rbp - 72]
    lea rdx, [rel st_svg]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jz .normal_tag

.root_sym:
    cmp qword [rbp - 80], 0
    jne .done
    call _svg_push_state
    ; Optional viewBox mapping when <use width="..." height="..."> given
    movsd xmm0, [rbp - 88]
    ucomisd xmm0, [rel svg_d0]
    jbe .rs_attrs
    movsd xmm0, [rbp - 96]
    ucomisd xmm0, [rel svg_d0]
    jbe .rs_attrs
    lea rdi, [rel sa_viewbox]
    mov esi, 7
    lea rdx, [rbp - 136]
    lea rcx, [rbp - 144]
    call _svg_find_attr
    test eax, eax
    jz .rs_attrs
    mov rdi, [rbp - 136]
    mov rsi, [rbp - 144]
    lea rdx, [rbp - 128]
    call _svg_parse_viewbox
    test eax, eax
    jz .rs_attrs
    movsd xmm0, [rbp - 128]
    movsd xmm1, [rbp - 120]
    movsd xmm2, [rbp - 112]
    movsd xmm3, [rbp - 104]
    movsd xmm4, [rbp - 88]
    movsd xmm5, [rbp - 96]
    mov edi, 1
    call _svg_apply_viewbox_matrix
.rs_attrs:
    call _svg_apply_common_attrs
    jmp .loop

.normal_tag:
    mov rdi, [rbp - 64]
    mov rsi, [rbp - 72]
    call _svg_is_skip_tag
    test eax, eax
    jz .chk_grp
    cmp qword [rbp - 80], 0
    jne .loop
    mov dword [rel g_svg_skip_dep], 1
    jmp .loop

.chk_grp:
    mov rdi, [rbp - 64]
    mov rsi, [rbp - 72]
    lea rdx, [rel st_g]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .enter_grp
    mov rdi, [rbp - 64]
    mov rsi, [rbp - 72]
    lea rdx, [rel st_a]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jz .chk_txt
.enter_grp:
    cmp qword [rbp - 80], 0
    jne .loop
    call _svg_push_state
    call _svg_apply_common_attrs
    jmp .loop

.chk_txt:
    xor rdx, rdx
    xor ecx, ecx
    mov rdi, [rbp - 64]
    mov rsi, [rbp - 72]
    push rdx
    push rcx
    lea rdx, [rel st_text]
    mov ecx, 4
    call str_eq_ci
    pop rcx
    pop rdx
    test eax, eax
    jz .disp
    cmp qword [rbp - 80], 0
    jne .loop
    lea rdx, [r12 + r14]
    mov r8, r14
.ts:
    cmp r14, r13
    jae .te
    cmp byte [r12 + r14], '<'
    je .te
    inc r14
    jmp .ts
.te:
    mov rcx, r14
    sub rcx, r8
.disp:
    mov rdi, [rbp - 64]
    mov rsi, [rbp - 72]
    call _svg_dispatch_elem
    jmp .loop

.close:
    inc r14
    mov r15, r14
.cs:
    cmp r14, r13
    jae .done
    movzx eax, byte [r12 + r14]
    cmp al, '>'
    je .ce
    cmp al, ' '
    jbe .ce
    inc r14
    jmp .cs
.ce:
    mov rbx, r14
    sub rbx, r15
.cgt:
    cmp r14, r13
    jae .done
    cmp byte [r12 + r14], '>'
    je .cgot
    inc r14
    jmp .cgt
.cgot:
    inc r14
    cmp dword [rel g_svg_skip_dep], 0
    je .cpop
    dec dword [rel g_svg_skip_dep]
    jmp .loop
.cpop:
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel st_g]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .do_pop
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel st_a]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .do_pop
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel st_symbol]
    mov ecx, 6
    call str_eq_ci
    test eax, eax
    jnz .do_pop
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel st_svg]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jz .loop
.do_pop:
    mov eax, [rel g_svg_sp]
    cmp eax, [rbp - 48]
    jle .loop
    call _svg_pop_state
    jmp .loop

.sk_cmt:
    lea rax, [r14 + 3]
    cmp rax, r13
    jae .sk_gt
    cmp byte [r12 + r14 + 1], '-'
    jne .sk_gt
    cmp byte [r12 + r14 + 2], '-'
    jne .sk_gt
    add r14, 3
.cml:
    lea rax, [r14 + 2]
    cmp rax, r13
    jae .done
    cmp byte [r12 + r14], '-'
    jne .cmi
    cmp byte [r12 + r14 + 1], '-'
    jne .cmi
    cmp byte [r12 + r14 + 2], '>'
    jne .cmi
    add r14, 3
    jmp .loop
.cmi:
    inc r14
    jmp .cml
.sk_gt:
    cmp r14, r13
    jae .done
    mov al, [r12 + r14]
    inc r14
    cmp al, '>'
    je .loop
    jmp .sk_gt

.done:
    mov eax, [rbp - 48]
    mov [rel g_svg_sp], eax
    mov eax, [rbp - 52]
    mov [rel g_svg_skip_dep], eax
    add rsp, 136
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; svg_decode_xml(rdi=xml_ptr, rsi=xml_len, rdx=img_asset_ptr, ecx=req_w, r8d=req_h)
;   -> rax = 0 ok, -1 err
; Parses standalone SVG XML buffer and renders into img_asset_ptr.
; ============================================================================
svg_decode_xml:
    test rdi, rdi
    jz .err_early
    test rsi, rsi
    jle .err_early
    test rdx, rdx
    jz .err_early

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; aligned
    ; [rbp-48]=img_asset, [rbp-52]=req_w, [rbp-56]=req_h, [rbp-60]=inited
    ; [rbp-72]=tag_ptr, [rbp-80]=tag_len, [rbp-88]=self_close
    mov [rbp - 48], rdx
    mov [rbp - 52], ecx
    mov [rbp - 56], r8d
    mov dword [rbp - 60], 0
    mov dword [rel g_svg_skip_dep], 0
    mov qword [rel g_svg_cur_doc], 0
    mov [rel g_svg_xml_ptr], rdi
    mov [rel g_svg_xml_len], rsi
    mov dword [rel g_svg_init_cc], 0xFF000000
    mov dword [rel g_svg_css_w], 0
    mov dword [rel g_svg_css_h], 0
    mov dword [rel g_svg_css_h_auto], 0
    movsd xmm0, [rel svg_d16]
    movsd [rel g_svg_em_px], xmm0

    mov r12, rdi
    mov r13, rsi
    xor r14, r14

.xml_loop:
    cmp r14, r13
    jae .xml_done
    cmp byte [r12 + r14], '<'
    je .got_lt
    inc r14
    jmp .xml_loop

.got_lt:
    inc r14
    cmp r14, r13
    jae .xml_done
    movzx eax, byte [r12 + r14]
    cmp al, '?'
    je .skip_gt
    cmp al, '!'
    je .skip_comment
    cmp al, '/'
    je .handle_close

    mov r15, r14
.tn_scan:
    cmp r14, r13
    jae .xml_done
    movzx eax, byte [r12 + r14]
    cmp al, ' '
    jbe .tn_end
    cmp al, '>'
    je .tn_end
    cmp al, '/'
    je .tn_end
    inc r14
    jmp .tn_scan
.tn_end:
    lea rax, [r12 + r15]
    mov [rbp - 72], rax
    mov rax, r14
    sub rax, r15
    mov [rbp - 80], rax

    call _svg_parse_xml_attrs
    mov [rbp - 88], rax         ; self_close

.tag_ready:
    cmp dword [rel g_svg_skip_dep], 0
    je .chk_svg_root
    cmp qword [rbp - 88], 0
    jne .xml_loop
    inc dword [rel g_svg_skip_dep]
    jmp .xml_loop

.chk_svg_root:
    cmp dword [rbp - 60], 0
    jne .chk_inner_tags
    mov rdi, [rbp - 72]
    mov rsi, [rbp - 80]
    lea rdx, [rel st_svg]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jz .xml_loop
    mov rdi, [rbp - 48]
    mov esi, [rbp - 52]
    mov edx, [rbp - 56]
    call _svg_setup_canvas
    test eax, eax
    js .fail
    mov dword [rbp - 60], 1
    jmp .xml_loop

.chk_inner_tags:
    cmp dword [rel g_svg_elem_budget], 0
    jle .xml_done

    ; Skip non-rendering definitions/metadata containers
    mov rdi, [rbp - 72]
    mov rsi, [rbp - 80]
    call _svg_is_skip_tag
    test eax, eax
    jnz .enter_skip

    ; Container elements: <g>, <a>, nested <svg>
    mov rdi, [rbp - 72]
    mov rsi, [rbp - 80]
    lea rdx, [rel st_g]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .enter_grp

    mov rdi, [rbp - 72]
    mov rsi, [rbp - 80]
    lea rdx, [rel st_a]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .enter_grp

    mov rdi, [rbp - 72]
    mov rsi, [rbp - 80]
    lea rdx, [rel st_svg]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jz .chk_text_tag

    ; Nested <svg x="..." y="...">
    cmp qword [rbp - 88], 0
    jne .xml_loop
    call _svg_push_state
    lea rdi, [rel sa_x]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp], xmm0
    lea rdi, [rel sa_y]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movapd xmm5, xmm0
    movsd xmm4, [rsp]
    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rel svg_d1]
    call _svg_mul_matrix
    call _svg_apply_common_attrs
    jmp .xml_loop

.enter_grp:
    cmp qword [rbp - 88], 0
    jne .xml_loop
    call _svg_push_state
    call _svg_apply_common_attrs
    jmp .xml_loop

.enter_skip:
    cmp qword [rbp - 88], 0
    jne .xml_loop
    mov dword [rel g_svg_skip_dep], 1
    jmp .xml_loop

.chk_text_tag:
    xor rdx, rdx
    xor ecx, ecx
    mov rdi, [rbp - 72]
    mov rsi, [rbp - 80]
    push rdx
    push rcx
    lea rdx, [rel st_text]
    mov ecx, 4
    call str_eq_ci
    pop rcx
    pop rdx
    test eax, eax
    jz .disp_shape
    cmp qword [rbp - 88], 0
    jne .xml_loop
    lea rdx, [r12 + r14]
    mov r8, r14
.txt_scan:
    cmp r14, r13
    jae .txt_end
    cmp byte [r12 + r14], '<'
    je .txt_end
    inc r14
    jmp .txt_scan
.txt_end:
    mov rcx, r14
    sub rcx, r8

.disp_shape:
    mov rdi, [rbp - 72]
    mov rsi, [rbp - 80]
    call _svg_dispatch_elem
    jmp .xml_loop

.handle_close:
    inc r14
    mov r15, r14
.cl_scan:
    cmp r14, r13
    jae .xml_done
    movzx eax, byte [r12 + r14]
    cmp al, '>'
    je .cl_end
    cmp al, ' '
    jbe .cl_end
    inc r14
    jmp .cl_scan
.cl_end:
    mov rbx, r14
    sub rbx, r15
.cl_gt:
    cmp r14, r13
    jae .xml_done
    cmp byte [r12 + r14], '>'
    je .cl_got_gt
    inc r14
    jmp .cl_gt
.cl_got_gt:
    inc r14
    cmp dword [rel g_svg_skip_dep], 0
    je .cl_chk_grp
    dec dword [rel g_svg_skip_dep]
    jmp .xml_loop
.cl_chk_grp:
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel st_g]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .cl_pop
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel st_a]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .cl_pop
    lea rdi, [r12 + r15]
    mov rsi, rbx
    lea rdx, [rel st_svg]
    mov ecx, 3
    call str_eq_ci
    test eax, eax
    jz .xml_loop
.cl_pop:
    call _svg_pop_state
    jmp .xml_loop

.skip_comment:
    lea rax, [r14 + 3]
    cmp rax, r13
    jae .skip_gt
    cmp byte [r12 + r14 + 1], '-'
    jne .skip_gt
    cmp byte [r12 + r14 + 2], '-'
    jne .skip_gt
    add r14, 3
.cmt_loop:
    lea rax, [r14 + 2]
    cmp rax, r13
    jae .xml_done
    cmp byte [r12 + r14], '-'
    jne .cmt_inc
    cmp byte [r12 + r14 + 1], '-'
    jne .cmt_inc
    cmp byte [r12 + r14 + 2], '>'
    jne .cmt_inc
    add r14, 3
    jmp .xml_loop
.cmt_inc:
    inc r14
    jmp .cmt_loop

.skip_gt:
    cmp r14, r13
    jae .xml_done
    mov al, [r12 + r14]
    inc r14
    cmp al, '>'
    je .xml_loop
    jmp .skip_gt

.xml_done:
    cmp dword [rbp - 60], 0
    je .fail
    xor eax, eax
    jmp .ret
.fail:
    mov rax, -1
.ret:
    mov qword [rel g_svg_xml_ptr], 0
    mov qword [rel g_svg_xml_len], 0
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.err_early:
    mov rax, -1
    ret

; ============================================================================
; Internal: _svg_load_dom_attrs(rdi=doc_ptr, esi=node_idx)
; ============================================================================
_svg_load_dom_attrs:
    push rsi
    mov dword [rel g_svg_attr_cnt], 0
    mov r8, [rdi + DOC_NODES_PTR]
    movsxd rcx, esi
    shl rcx, 7
    mov eax, [r8 + rcx + NODE_FIRST_ATTR]
    mov r9, [rdi + DOC_ATTRS_PTR]
    mov r10d, [rdi + DOC_ATTR_COUNT]
.loop:
    test eax, eax
    js .done
    cmp eax, r10d
    jge .done
    mov edx, [rel g_svg_attr_cnt]
    cmp edx, SVG_MAX_ATTRS
    jae .done
    movsxd rcx, eax
    shl rcx, 5
    lea r11, [r9 + rcx]

    mov ecx, edx
    inc edx
    mov [rel g_svg_attr_cnt], edx
    shl rcx, 5
    lea rdx, [rel g_svg_attrs]
    add rdx, rcx
    mov rax, [r11 + ATTR_NAME_PTR]
    mov [rdx + XA_NPTR], rax
    mov eax, [r11 + ATTR_NAME_LEN]
    mov [rdx + XA_NLEN], rax
    mov rax, [r11 + ATTR_VAL_PTR]
    mov [rdx + XA_VPTR], rax
    mov eax, [r11 + ATTR_VAL_LEN]
    mov [rdx + XA_VLEN], rax

    mov eax, [r11 + ATTR_NEXT]
    jmp .loop
.done:
    ; Append fill/stroke/... from style rules after the attributes (rules beat presentation
    ; attributes; the style attribute is applied last and beats both).
    pop rsi
    push rdi
    mov edi, esi
    call css_get_ext
    pop rdi
    test rax, rax
    jz .sv_ret
    lea r8, [rax + CE_SVG_PROPS]
    lea r9, [rel svp_tab]
    xor r10d, r10d
.sv_loop:
    cmp r10d, 6
    jae .sv_ret
    movzx ecx, byte [r9]
    movzx eax, byte [r8]
    test eax, eax
    jz .sv_next
    mov edx, [rel g_svg_attr_cnt]
    cmp edx, SVG_MAX_ATTRS
    jae .sv_ret
    inc dword [rel g_svg_attr_cnt]
    shl rdx, 5
    lea r11, [rel g_svg_attrs]
    add r11, rdx
    lea rdx, [r9 + 1]
    mov [r11 + XA_NPTR], rdx
    mov [r11 + XA_NLEN], rcx
    lea rdx, [r8 + 1]
    mov [r11 + XA_VPTR], rdx
    mov [r11 + XA_VLEN], rax
.sv_next:
    lea r9, [r9 + rcx + 1]
    add r8, 24
    inc r10d
    jmp .sv_loop
.sv_ret:
    ret

svp_tab: db 4, "fill", 6, "stroke", 12, "stroke-width", 12, "fill-opacity", 14, "stroke-opacity", 9, "fill-rule"

; ============================================================================
; Internal: _svg_walk_dom(rdi=doc_ptr, esi=node_idx)
; Recursively renders DOM subtree under an inline <svg> element.
; ============================================================================
_svg_walk_dom:
    cmp dword [rel g_svg_elem_budget], 0
    jle .ret_now
    test esi, esi
    js .ret_now
    cmp esi, [rdi + DOC_NODE_COUNT]
    jge .ret_now

    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24
    mov rbx, rdi
    mov r12d, esi

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    lea r13, [rax + rcx]
    cmp dword [r13 + NODE_TYPE], NODE_ELEMENT
    jne .done

    ; Skip non-rendering HTML-known tags inside <svg>
    mov eax, [r13 + NODE_TAG_ID]
    cmp eax, TAG_STYLE
    je .done
    cmp eax, TAG_TITLE
    je .done
    cmp eax, TAG_SCRIPT
    je .done
    cmp eax, TAG_TEMPLATE
    je .done

    ; Container HTML-known tags: <a> or nested <svg>
    cmp eax, TAG_A
    je .known_grp
    cmp eax, TAG_SVG
    je .nested_svg

    mov r14, [r13 + NODE_TEXT_PTR]
    mov r15d, [r13 + NODE_TEXT_LEN]
    test r14, r14
    jz .walk_kids
    test r15d, r15d
    jle .walk_kids

    ; Skip <defs>, <clipPath>, <mask>, <symbol>, <title>, <desc>, etc.
    mov rdi, r14
    mov rsi, r15
    call _svg_is_skip_tag
    test eax, eax
    jnz .done

    ; Load attributes of this DOM node
    mov rdi, rbx
    mov esi, r12d
    call _svg_load_dom_attrs

    ; Check <g>
    mov rdi, r14
    mov rsi, r15
    lea rdx, [rel st_g]
    mov ecx, 1
    call str_eq_ci
    test eax, eax
    jnz .do_grp

    ; Leaf shape / <text> / <use>
    xor rdx, rdx
    xor ecx, ecx
    mov r8d, [r13 + NODE_FIRST_CHILD]
    test r8d, r8d
    js .disp
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd r9, r8d
    shl r9, 7
    cmp dword [rax + r9 + NODE_TYPE], NODE_TEXT
    jne .disp
    mov rdx, [rax + r9 + NODE_TEXT_PTR]
    mov ecx, [rax + r9 + NODE_TEXT_LEN]
.disp:
    mov rdi, r14
    mov rsi, r15
    call _svg_dispatch_elem
    jmp .done

.known_grp:
    mov rdi, rbx
    mov esi, r12d
    call _svg_load_dom_attrs
.do_grp:
    call _svg_push_state
    call _svg_apply_common_attrs
    jmp .grp_kids

.nested_svg:
    mov rdi, rbx
    mov esi, r12d
    call _svg_load_dom_attrs
    call _svg_push_state
    lea rdi, [rel sa_x]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movsd [rsp], xmm0
    lea rdi, [rel sa_y]
    mov esi, 1
    xorpd xmm0, xmm0
    call _svg_attr_double
    movapd xmm5, xmm0
    movsd xmm4, [rsp]
    movsd xmm0, [rel svg_d1]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rel svg_d1]
    call _svg_mul_matrix
    call _svg_apply_common_attrs

.grp_kids:
    mov r12d, [r13 + NODE_FIRST_CHILD]
.gk_loop:
    test r12d, r12d
    js .grp_pop
    mov rdi, rbx
    mov esi, r12d
    call _svg_walk_dom
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov r12d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .gk_loop
.grp_pop:
    call _svg_pop_state
    jmp .done

.walk_kids:
    mov r12d, [r13 + NODE_FIRST_CHILD]
.k_loop:
    test r12d, r12d
    js .done
    mov rdi, rbx
    mov esi, r12d
    call _svg_walk_dom
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov r12d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .k_loop

.done:
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_now:
    ret

; ============================================================================
; svg_render_dom_node(rdi=doc_ptr, esi=svg_node_idx, rdx=img_asset_ptr) -> rax (0 ok, -1 err)
; Renders an inline DOM <svg> subtree directly into img_asset_ptr:
;   1. Inherits real CSS foreground color (currentColor) via NODE_PARENT walk.
;   2. Queries css_get_ext(node_idx) for computed CSS width/height/font-size.
;   3. Falls back cleanly to <svg width/height> -> viewBox [8..640].
; ============================================================================
svg_render_dom_node:
    test rdi, rdi
    jz .err
    test esi, esi
    js .err
    cmp esi, [rdi + DOC_NODE_COUNT]
    jge .err
    test rdx, rdx
    jz .err

    push rbx
    push r12
    push r13
    mov rbx, rdi                ; doc_ptr
    mov r12d, esi               ; svg_node_idx
    mov r13, rdx                ; img_asset_ptr

    mov [rel g_svg_cur_doc], rbx
    mov qword [rel g_svg_xml_ptr], 0
    mov qword [rel g_svg_xml_len], 0

    ; 1. Walk NODE_PARENT chain for real inherited currentColor (default 0xFF1F2328)
    mov eax, 0xFF1F2328
    mov ecx, r12d
    mov edx, 128                ; max parent hops
    mov r8, [rbx + DOC_NODES_PTR]
    mov r9d, [rbx + DOC_NODE_COUNT]
.cc_walk:
    test edx, edx
    jz .cc_done
    test ecx, ecx
    js .cc_done
    cmp ecx, r9d
    jge .cc_done
    movsxd r10, ecx
    shl r10, 7
    lea r11, [r8 + r10]
    test byte [r11 + NODE_STYLE_FLAGS], SFLAG_HAS_FG
    jz .cc_next
    mov edi, [r11 + NODE_STYLE_FG]
    test edi, 0xFF000000
    jz .cc_next
    mov eax, edi
    jmp .cc_done
.cc_next:
    mov ecx, [r11 + NODE_PARENT]
    dec edx
    jmp .cc_walk
.cc_done:
    mov [rel g_svg_init_cc], eax

    ; 2. Query css_get_ext(node_idx) for computed CSS width/height/font-size
    mov dword [rel g_svg_css_w], 0
    mov dword [rel g_svg_css_h], 0
    mov dword [rel g_svg_css_h_auto], 0
    movsd xmm0, [rel svg_d16]
    movsd [rel g_svg_em_px], xmm0

    mov edi, r12d
    call css_get_ext
    test rax, rax
    jz .css_done
    mov ecx, [rax + CE_WIDTH]
    test ecx, ecx
    jg .css_w_clamp
    jns .css_h
    ; Percentage CSS width (e.g. width: 100%; max-width: 600px) -> honor CE_MAX_W!
    mov ecx, [rax + CE_MAX_W]
    test ecx, ecx
    jle .css_h
.css_w_clamp:
    mov edx, [rax + CE_MAX_W]
    test edx, edx
    jle .css_w_cap
    cmp ecx, edx
    jle .css_w_cap
    mov ecx, edx
.css_w_cap:
    cmp ecx, SVG_MAX_W
    jle .css_w_st
    mov ecx, SVG_MAX_W
.css_w_st:
    mov [rel g_svg_css_w], ecx
.css_h:
    mov ecx, [rax + CE_HEIGHT]
    test ecx, ecx
    jle .css_h_auto_chk
    mov [rel g_svg_css_h], ecx
    jmp .css_fs
.css_h_auto_chk:
    ; CSS explicit width (or pct+max-width) with height:auto -> derive height from viewBox
    cmp dword [rel g_svg_css_w], 0
    jle .css_fs
    mov dword [rel g_svg_css_h_auto], 1
.css_fs:
    mov ecx, [rax + CE_FONT_SIZE]
    cmp ecx, 8
    jl .css_done
    cmp ecx, 128
    jg .css_done
    cvtsi2sd xmm0, ecx
    movsd [rel g_svg_em_px], xmm0
.css_done:

    ; 3. Load <svg> attributes & set up canvas
    mov rdi, rbx
    mov esi, r12d
    call _svg_load_dom_attrs
    mov rdi, r13
    xor esi, esi
    xor edx, edx
    call _svg_setup_canvas
    test eax, eax
    js .fail

    ; 4. Render all DOM children
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov r12d, [rax + rcx + NODE_FIRST_CHILD]
.child_loop:
    test r12d, r12d
    js .ok
    mov rdi, rbx
    mov esi, r12d
    call _svg_walk_dom
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    mov r12d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .child_loop

.ok:
    mov qword [rel g_svg_cur_doc], 0
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    mov qword [rel g_svg_cur_doc], 0
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret
.err:
    mov rax, -1
    ret
