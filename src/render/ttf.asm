; src/render/ttf.asm - Pure x86-64 TrueType (.ttf) Vector Font Rasterizer
; SFNT parser (head/maxp/cmap4/hhea/hmtx/loca/glyf simple+compound),
; quadratic Bezier flattener, 4x vertical supersampled AA scanline rasterizer,
; and 512-slot hash glyph cache. Zero FreeType, zero C, zero libc.

%include "syscall.inc"
%include "abi.inc"

extern sys_openat, sys_fstat, sys_mmap, sys_munmap, sys_close, sys_pread64, sys_getdents64
extern mem_alloc_pages, mem_zero

%define TTF_CACHE_SLOTS     1024
%define TTF_SLOT_SIZE       8192
%define TTF_SLOT_HDR        32
%define TTF_SLOT_MAX_PIX    (TTF_SLOT_SIZE - TTF_SLOT_HDR)
%define TTF_SCRATCH_SIZE    (384 * 1024)
%define TTF_MAX_CONTOURS    512
%define TTF_MAX_POINTS      4096
%define TTF_MAX_EDGES       4096
%define TTF_MAX_ISECTS      256
%define TTF_BEZIER_STEPS    8
%define TTF_MAX_FONTS       23
%define TF_SLOT_WEB0        7           ; web @font-face slots 7..22
%define TTF_WEB_SLOTS       16

; Named font slot indices
%define TF_SLOT_REG         0
%define TF_SLOT_BOLD        1
%define TF_SLOT_MONO        2
%define TF_SLOT_ARABIC      3
%define TF_SLOT_FB1         4
%define TF_SLOT_FB2         5
%define TF_SLOT_SERIF_BOLD  6

; Style flag bits for ttf_set_style
%define TTF_STYLE_BOLD      1
%define TTF_STYLE_MONO      2
%define TTF_STYLE_ITALIC    4
%define TTF_STYLE_SERIF     8

; TtfFont descriptor (128 bytes each, for primary + up to 2 fallback fonts)
%define TF_ACTIVE           0       ; dword
%define TF_UNITS_PER_EM     4       ; dword
%define TF_LOCA_FMT         8       ; dword
%define TF_NUM_GLYPHS       12      ; dword
%define TF_ASCENT           16      ; dword
%define TF_DESCENT          20      ; dword
%define TF_NUM_HMETRICS     24      ; dword
%define TF_CMAP4_SEGS       28      ; dword
%define TF_CMAP12_GROUPS    32      ; dword
%define TF_PAD              36      ; dword
%define TF_DATA             40      ; qword
%define TF_SIZE_BYTES       48      ; qword
%define TF_CMAP4_PTR        56      ; qword
%define TF_CMAP12_PTR       64      ; qword
%define TF_HMTX_PTR         72      ; qword
%define TF_HMTX_LEN         80      ; qword
%define TF_LOCA_PTR         88      ; qword
%define TF_LOCA_LEN         96      ; qword
%define TF_GLYF_PTR         104     ; qword
%define TF_GLYF_LEN         112     ; qword
%define TF_STRUCT_SIZE      128

; Cache slot header layout (32 bytes)
%define TSLOT_CP            0       ; dword (-1 = empty)
%define TSLOT_PX            4       ; dword
%define TSLOT_ADV           8       ; dword
%define TSLOT_XOFF          12      ; dword (signed)
%define TSLOT_YOFF          16      ; dword (signed)
%define TSLOT_W             20      ; dword
%define TSLOT_H             24      ; dword
%define TSLOT_ASCENT        28      ; dword (ascent_px from rasterizing font)
%define TSLOT_BITMAP        32      ; u8 alpha[w*h]

; Scratch buffer offsets (total 384 KB)
%define SCR_ENDPTS          0                   ; 512 * 2 = 1024 B
%define SCR_FLAGS           2048                ; 4096 * 1 = 4096 B
%define SCR_PTS_X           8192                ; 4096 * 8 = 32768 B (double)
%define SCR_PTS_Y           40960               ; 4096 * 8 = 32768 B (double)
%define SCR_RAW_X           73728               ; 4096 * 4 = 16384 B (i32)
%define SCR_RAW_Y           90112               ; 4096 * 4 = 16384 B (i32)
%define SCR_EDGES           114688              ; 4096 * 32 = 131072 B (4 doubles)
%define SCR_EDGE_DIR        245760              ; 4096 * 1 = 4096 B (i8: +1/-1)
%define SCR_ISECT_X         253952              ; 256 * 8 = 2048 B (double)
%define SCR_ISECT_DIR       256000              ; 256 * 4 = 1024 B (i32)
%define SCR_COV             258048              ; 128 * 8 = 1024 B (double)

; Transform struct (48 bytes): 6 doubles (m00, m01, m10, m11, tx, ty)
%define XF_M00              0
%define XF_M01              8
%define XF_M10              16
%define XF_M11              24
%define XF_TX               32
%define XF_TY               40
%define XF_SIZE             48

section .rodata
align 8
ttf_default_path:   db "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 0
ttf_bold_path:      db "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 0
ttf_bold_fb_path:   db "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf", 0
ttf_mono_path:      db "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 0
ttf_mono_fb_path:   db "/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf", 0
ttf_arabic_path:    db "/usr/share/fonts/truetype/noto/NotoNaskhArabic-Regular.ttf", 0
ttf_fallback1_path: db "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf", 0
ttf_fallback2_path: db "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", 0
ttf_serif_bold_path: db "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf", 0
ttf_serif_bold_fb:  db "/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf", 0
ttf_dbl_half:       dq 0.5
ttf_dbl_quarter:    dq 0.25
ttf_dbl_one:        dq 1.0
ttf_dbl_255:        dq 255.0
ttf_dbl_inv16384:   dq 0.00006103515625         ; 1.0 / 16384.0
ttf_dbl_inv8:       dq 0.125                    ; 1.0 / 8.0
ttf_dbl_eps:        dq 0.000001
ttf_sub_offsets:    dq 0.125, 0.375, 0.625, 0.875

; Font slot search order tables (terminated by -1)
ttf_order_reg:      db TF_SLOT_REG, TF_SLOT_ARABIC, TF_SLOT_FB1, TF_SLOT_FB2, -1
ttf_order_bold:     db TF_SLOT_BOLD, TF_SLOT_REG, TF_SLOT_ARABIC, TF_SLOT_FB1, TF_SLOT_FB2, -1
ttf_order_mono:     db TF_SLOT_MONO, TF_SLOT_REG, TF_SLOT_ARABIC, TF_SLOT_FB1, TF_SLOT_FB2, -1
ttf_order_serif:    db TF_SLOT_FB2, TF_SLOT_REG, TF_SLOT_ARABIC, TF_SLOT_FB1, -1
ttf_order_serif_b:  db TF_SLOT_SERIF_BOLD, TF_SLOT_FB2, TF_SLOT_BOLD, TF_SLOT_REG, TF_SLOT_ARABIC, TF_SLOT_FB1, -1

; Compact 42-entry Arabic Presentation Forms-B table for U+0621..U+064A
; Each entry: dw isolated, final, initial, medial (0 = form does not exist)
align 2
ttf_arabic_forms:
    dw 0xFE80, 0x0000, 0x0000, 0x0000   ; 0x0621 HAMZA (U)
    dw 0xFE81, 0xFE82, 0x0000, 0x0000   ; 0x0622 ALEF WITH MADDA ABOVE (R)
    dw 0xFE83, 0xFE84, 0x0000, 0x0000   ; 0x0623 ALEF WITH HAMZA ABOVE (R)
    dw 0xFE85, 0xFE86, 0x0000, 0x0000   ; 0x0624 WAW WITH HAMZA ABOVE (R)
    dw 0xFE87, 0xFE88, 0x0000, 0x0000   ; 0x0625 ALEF WITH HAMZA BELOW (R)
    dw 0xFE89, 0xFE8A, 0xFE8B, 0xFE8C   ; 0x0626 YEH WITH HAMZA ABOVE (D)
    dw 0xFE8D, 0xFE8E, 0x0000, 0x0000   ; 0x0627 ALEF (R)
    dw 0xFE8F, 0xFE90, 0xFE91, 0xFE92   ; 0x0628 BEH (D)
    dw 0xFE93, 0xFE94, 0x0000, 0x0000   ; 0x0629 TEH MARBUTA (R)
    dw 0xFE95, 0xFE96, 0xFE97, 0xFE98   ; 0x062A TEH (D)
    dw 0xFE99, 0xFE9A, 0xFE9B, 0xFE9C   ; 0x062B THEH (D)
    dw 0xFE9D, 0xFE9E, 0xFE9F, 0xFEA0   ; 0x062C JEEM (D)
    dw 0xFEA1, 0xFEA2, 0xFEA3, 0xFEA4   ; 0x062D HAH (D)
    dw 0xFEA5, 0xFEA6, 0xFEA7, 0xFEA8   ; 0x062E KHAH (D)
    dw 0xFEA9, 0xFEAA, 0x0000, 0x0000   ; 0x062F DAL (R)
    dw 0xFEAB, 0xFEAC, 0x0000, 0x0000   ; 0x0630 THAL (R)
    dw 0xFEAD, 0xFEAE, 0x0000, 0x0000   ; 0x0631 REH (R)
    dw 0xFEAF, 0xFEB0, 0x0000, 0x0000   ; 0x0632 ZAIN (R)
    dw 0xFEB1, 0xFEB2, 0xFEB3, 0xFEB4   ; 0x0633 SEEN (D)
    dw 0xFEB5, 0xFEB6, 0xFEB7, 0xFEB8   ; 0x0634 SHEEN (D)
    dw 0xFEB9, 0xFEBA, 0xFEBB, 0xFEBC   ; 0x0635 SAD (D)
    dw 0xFEBD, 0xFEBE, 0xFEBF, 0xFEC0   ; 0x0636 DAD (D)
    dw 0xFEC1, 0xFEC2, 0xFEC3, 0xFEC4   ; 0x0637 TAH (D)
    dw 0xFEC5, 0xFEC6, 0xFEC7, 0xFEC8   ; 0x0638 ZAH (D)
    dw 0xFEC9, 0xFECA, 0xFECB, 0xFECC   ; 0x0639 AIN (D)
    dw 0xFECD, 0xFECE, 0xFECF, 0xFED0   ; 0x063A GHAIN (D)
    dw 0x0000, 0x0000, 0x0000, 0x0000   ; 0x063B (unused)
    dw 0x0000, 0x0000, 0x0000, 0x0000   ; 0x063C (unused)
    dw 0x0000, 0x0000, 0x0000, 0x0000   ; 0x063D (unused)
    dw 0x0000, 0x0000, 0x0000, 0x0000   ; 0x063E (unused)
    dw 0x0000, 0x0000, 0x0000, 0x0000   ; 0x063F (unused)
    dw 0x0640, 0x0640, 0x0640, 0x0640   ; 0x0640 TATWEEL (D)
    dw 0xFED1, 0xFED2, 0xFED3, 0xFED4   ; 0x0641 FEH (D)
    dw 0xFED5, 0xFED6, 0xFED7, 0xFED8   ; 0x0642 QAF (D)
    dw 0xFED9, 0xFEDA, 0xFEDB, 0xFEDC   ; 0x0643 KAF (D)
    dw 0xFEDD, 0xFEDE, 0xFEDF, 0xFEE0   ; 0x0644 LAM (D)
    dw 0xFEE1, 0xFEE2, 0xFEE3, 0xFEE4   ; 0x0645 MEEM (D)
    dw 0xFEE5, 0xFEE6, 0xFEE7, 0xFEE8   ; 0x0646 NOON (D)
    dw 0xFEE9, 0xFEEA, 0xFEEB, 0xFEEC   ; 0x0647 HEH (D)
    dw 0xFEED, 0xFEEE, 0x0000, 0x0000   ; 0x0648 WAW (R)
    dw 0xFEEF, 0xFEF0, 0x0000, 0x0000   ; 0x0649 ALEF MAKSURA (R)
    dw 0xFEF1, 0xFEF2, 0xFEF3, 0xFEF4   ; 0x064A YEH (D)

; Persian letters outside U+0621..U+064A (Presentation Forms-A).
; Same entry layout: dw isolated, final, initial, medial.
; The index in this table is the index returned by _ttf_persian_index.
align 2
ttf_persian_forms:
    dw 0xFB56, 0xFB57, 0xFB58, 0xFB59   ; 0 0x067E PEH (D)
    dw 0xFB7A, 0xFB7B, 0xFB7C, 0xFB7D   ; 1 0x0686 TCHEH (D)
    dw 0xFB8A, 0xFB8B, 0x0000, 0x0000   ; 2 0x0698 JEH (R)
    dw 0xFB8E, 0xFB8F, 0xFB90, 0xFB91   ; 3 0x06A9 KEHEH (D)
    dw 0xFB92, 0xFB93, 0xFB94, 0xFB95   ; 4 0x06AF GAF (D)
    dw 0xFBFC, 0xFBFD, 0xFBFE, 0xFBFF   ; 5 0x06CC FARSI YEH (D)

section .bss
align 8
g_ttf_active:       resd 1
g_ttf_base_rtl:     resb 1          ; 1 = paragraph base direction is RTL (set by layout while drawing a text item)
g_ttf_units_per_em: resd 1
g_ttf_loca_fmt:     resd 1
g_ttf_num_glyphs:   resd 1
g_ttf_ascent:       resd 1
g_ttf_descent:      resd 1
g_ttf_num_hmetrics: resd 1
g_ttf_cmap4_segs:   resd 1
g_ttf_cmap12_groups: resd 1
g_ttf_font_cnt:     resd 1
g_ttf_style:        resd 1
g_ttf_load_slot:    resd 1                  ; slot that ttf_load_memory fills (0 = primary)
g_ttf_web_fam:      resb TTF_WEB_SLOTS      ; family id of each web slot
g_ttf_web_bold:     resb TTF_WEB_SLOTS      ; 1 if the face is bold
g_ttf_web_rcnt:     resd TTF_WEB_SLOTS      ; unicode-range pairs of each web slot (0 = all code points)
g_ttf_web_rptr:     resq TTF_WEB_SLOTS      ; the (lo, hi) dword pairs
g_ttf_clip_active:  resd 1
g_ttf_clip_x0:      resd 1
g_ttf_clip_y0:      resd 1
g_ttf_clip_x1:      resd 1
g_ttf_clip_y1:      resd 1

g_ttf_data:         resq 1
g_ttf_size:         resq 1
g_ttf_cmap4_ptr:    resq 1
g_ttf_cmap12_ptr:   resq 1
g_ttf_hmtx_ptr:     resq 1
g_ttf_hmtx_len:     resq 1
g_ttf_loca_ptr:     resq 1
g_ttf_loca_len:     resq 1
g_ttf_glyf_ptr:     resq 1
g_ttf_glyf_len:     resq 1
g_ttf_cache_ptr:    resq 1
g_ttf_scratch_ptr:  resq 1

align 8
g_ttf_fonts:        resb (TTF_MAX_FONTS * TF_STRUCT_SIZE)

g_ttf_cache_hits:   resq 1
g_ttf_cache_misses: resq 1

; Rasterizer working state (single-threaded main renderer)
g_ttf_edge_cnt:     resd 1
g_ttf_bbox_valid:   resd 1
g_ttf_min_x:        resq 1
g_ttf_max_x:        resq 1
g_ttf_min_y:        resq 1
g_ttf_max_y:        resq 1

section .text

global ttf_sys_family, ttf_stack_add, ttf_set_env, g_ttf_gen
global ttf_init, ttf_load_memory, ttf_is_active, ttf_get_cache_stats, ttf_set_load_slot, ttf_web_reset, g_ttf_load_slot
global ttf_set_style, ttf_get_style, ttf_has_bold_font, ttf_has_mono_font
global ttf_set_clip, ttf_clear_clip
global g_ttf_base_rtl, ttf_shape_bidi, ttf_measure_char, ttf_measure_text, ttf_draw_char, ttf_draw_text
global utf8_decode_next
global g_ttf_cache_hits, g_ttf_cache_misses

; ============================================================================
; utf8_decode_next(rdi=ptr, rsi=rem_len) -> eax=unicode_codepoint, edx=bytes_consumed
; Decodes 1/2/3/4-byte UTF-8 sequences cleanly; gracefully falls back to
; ISO-8859-1 / CP1252 single-byte mapping for legacy non-UTF-8 pages/strings.
; ============================================================================
utf8_decode_next:
    test rsi, rsi
    jle .empty
    movzx eax, byte [rdi]
    cmp eax, 0x80
    jb .ascii

    ; 2-byte UTF-8: 110xxxxx 10xxxxxx (lead byte 0xC2..0xDF)
    cmp eax, 0xC2
    jb .legacy_byte
    cmp eax, 0xDF
    ja .chk3
    cmp rsi, 2
    jb .legacy_byte
    movzx ecx, byte [rdi + 1]
    mov edx, ecx
    and edx, 0xC0
    cmp edx, 0x80
    jne .legacy_byte
    and eax, 0x1F
    shl eax, 6
    and ecx, 0x3F
    or eax, ecx
    mov edx, 2
    ret

.chk3:
    ; 3-byte UTF-8: 1110xxxx 10xxxxxx 10xxxxxx (lead byte 0xE0..0xEF)
    cmp eax, 0xEF
    ja .chk4
    cmp rsi, 3
    jb .legacy_byte
    movzx ecx, byte [rdi + 1]
    mov edx, ecx
    and edx, 0xC0
    cmp edx, 0x80
    jne .legacy_byte
    movzx r8d, byte [rdi + 2]
    mov edx, r8d
    and edx, 0xC0
    cmp edx, 0x80
    jne .legacy_byte
    and eax, 0x0F
    shl eax, 12
    and ecx, 0x3F
    shl ecx, 6
    and r8d, 0x3F
    or eax, ecx
    or eax, r8d
    ; Reject overlong (< 0x800) or UTF-16 surrogates (0xD800..0xDFFF)
    cmp eax, 0x800
    jb .legacy_byte
    cmp eax, 0xD800
    jb .ok3
    cmp eax, 0xDFFF
    jbe .legacy_byte
.ok3:
    mov edx, 3
    ret

.chk4:
    ; 4-byte UTF-8: 11110xxx 10xxxxxx 10xxxxxx 10xxxxxx (lead byte 0xF0..0xF4)
    cmp eax, 0xF4
    ja .legacy_byte
    cmp rsi, 4
    jb .legacy_byte
    movzx ecx, byte [rdi + 1]
    mov edx, ecx
    and edx, 0xC0
    cmp edx, 0x80
    jne .legacy_byte
    movzx r8d, byte [rdi + 2]
    mov edx, r8d
    and edx, 0xC0
    cmp edx, 0x80
    jne .legacy_byte
    movzx r9d, byte [rdi + 3]
    mov edx, r9d
    and edx, 0xC0
    cmp edx, 0x80
    jne .legacy_byte
    and eax, 0x07
    shl eax, 18
    and ecx, 0x3F
    shl ecx, 12
    and r8d, 0x3F
    shl r8d, 6
    and r9d, 0x3F
    or eax, ecx
    or eax, r8d
    or eax, r9d
    cmp eax, 0x10000
    jb .legacy_byte
    cmp eax, 0x10FFFF
    ja .legacy_byte
    mov edx, 4
    ret

.ascii:
    cmp eax, 0x20
    jae .ascii_ok
    mov eax, 0x20
.ascii_ok:
    mov edx, 1
    ret

.legacy_byte:
    movzx edi, byte [rdi]
    call _ttf_map_byte
    mov edx, 1
    ret

.empty:
    mov eax, 0x20
    xor edx, edx
    ret

; ============================================================================
; Internal helper: _ttf_map_byte(edi=raw_byte) -> eax=unicode_codepoint
; Maps internal Latin-1 / CP1252 DOM bytes to BMP Unicode codepoints.
; ============================================================================
_ttf_map_byte:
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

; ============================================================================
; Internal helper: _ttf_floor(xmm0=val) -> eax (int32 floor)
; ============================================================================
_ttf_floor:
    cvttsd2si eax, xmm0
    cvtsi2sd xmm1, eax
    ucomisd xmm1, xmm0
    jbe .ok
    dec eax
.ok:
    ret

; ============================================================================
; Internal helper: _ttf_ceil(xmm0=val) -> eax (int32 ceil)
; ============================================================================
_ttf_ceil:
    cvttsd2si eax, xmm0
    cvtsi2sd xmm1, eax
    ucomisd xmm1, xmm0
    jae .ok
    inc eax
.ok:
    ret

; ============================================================================
; ttf_is_active() -> eax (1 if loaded, 0 otherwise)
; ============================================================================
ttf_is_active:
    mov eax, [rel g_ttf_active]
    ret

; ============================================================================
; ttf_set_style(edi=style_flags)
; bit 0 (1) = Bold, bit 1 (2) = Monospace, bit 2 (4) = Italic, bit 3 (8) = Serif,
; bits 4..7 = web font family id (0 = none)
; ============================================================================
ttf_set_style:
    and edi, 0xFF
    mov [rel g_ttf_style], edi
    ret

; ============================================================================
; ttf_get_style() -> eax (active style_flags)
; ============================================================================
ttf_get_style:
    mov eax, [rel g_ttf_style]
    ret

; ============================================================================
; ttf_has_bold_font() -> eax (1 if dedicated Bold TTF slot loaded, 0 otherwise)
; ============================================================================
ttf_has_bold_font:
    lea rax, [rel g_ttf_fonts]
    mov eax, [rax + (TF_SLOT_BOLD * TF_STRUCT_SIZE) + TF_ACTIVE]
    ret

; ============================================================================
; ttf_has_mono_font() -> eax (1 if dedicated Mono TTF slot loaded, 0 otherwise)
; ============================================================================
ttf_has_mono_font:
    lea rax, [rel g_ttf_fonts]
    mov eax, [rax + (TF_SLOT_MONO * TF_STRUCT_SIZE) + TF_ACTIVE]
    ret

; ============================================================================
; ttf_set_clip(edi=x0, esi=y0, edx=x1, ecx=y1)
; Activates clip rect for TrueType glyph blitting.
; ============================================================================
ttf_set_clip:
    mov [rel g_ttf_clip_x0], edi
    mov [rel g_ttf_clip_y0], esi
    mov [rel g_ttf_clip_x1], edx
    mov [rel g_ttf_clip_y1], ecx
    mov dword [rel g_ttf_clip_active], 1
    ret

; ============================================================================
; ttf_clear_clip()
; Resets TrueType glyph clip rect to full framebuffer.
; ============================================================================
ttf_clear_clip:
    mov dword [rel g_ttf_clip_active], 0
    ret

; ============================================================================
; ttf_get_cache_stats(rdi=hits_out, rsi=misses_out)
; ============================================================================
ttf_get_cache_stats:
    test rdi, rdi
    jz .no_h
    mov rax, [rel g_ttf_cache_hits]
    mov [rdi], rax
.no_h:
    test rsi, rsi
    jz .done
    mov rax, [rel g_ttf_cache_misses]
    mov [rsi], rax
.done:
    ret

; ============================================================================
; Internal: _ttf_bind_font(rdi=font_ptr)
; Binds a TtfFont slot to the active rasterizer global table pointers.
; ============================================================================
_ttf_bind_font:
    mov eax, [rdi + TF_UNITS_PER_EM]
    mov [rel g_ttf_units_per_em], eax
    mov eax, [rdi + TF_LOCA_FMT]
    mov [rel g_ttf_loca_fmt], eax
    mov eax, [rdi + TF_NUM_GLYPHS]
    mov [rel g_ttf_num_glyphs], eax
    mov eax, [rdi + TF_ASCENT]
    mov [rel g_ttf_ascent], eax
    mov eax, [rdi + TF_DESCENT]
    mov [rel g_ttf_descent], eax
    mov eax, [rdi + TF_NUM_HMETRICS]
    mov [rel g_ttf_num_hmetrics], eax
    mov eax, [rdi + TF_CMAP4_SEGS]
    mov [rel g_ttf_cmap4_segs], eax
    mov eax, [rdi + TF_CMAP12_GROUPS]
    mov [rel g_ttf_cmap12_groups], eax
    mov rax, [rdi + TF_DATA]
    mov [rel g_ttf_data], rax
    mov rax, [rdi + TF_SIZE_BYTES]
    mov [rel g_ttf_size], rax
    mov rax, [rdi + TF_CMAP4_PTR]
    mov [rel g_ttf_cmap4_ptr], rax
    mov rax, [rdi + TF_CMAP12_PTR]
    mov [rel g_ttf_cmap12_ptr], rax
    mov rax, [rdi + TF_HMTX_PTR]
    mov [rel g_ttf_hmtx_ptr], rax
    mov rax, [rdi + TF_HMTX_LEN]
    mov [rel g_ttf_hmtx_len], rax
    mov rax, [rdi + TF_LOCA_PTR]
    mov [rel g_ttf_loca_ptr], rax
    mov rax, [rdi + TF_LOCA_LEN]
    mov [rel g_ttf_loca_len], rax
    mov rax, [rdi + TF_GLYF_PTR]
    mov [rel g_ttf_glyf_ptr], rax
    mov rax, [rdi + TF_GLYF_LEN]
    mov [rel g_ttf_glyf_len], rax
    ret

; ============================================================================
; Internal: _ttf_parse_sfnt_into(rdi=sfnt_ptr, rsi=sfnt_len, rdx=font_ptr) -> rax=1/0
; Parses head/maxp/cmap(format 4 + format 12)/hhea/hmtx/loca/glyf into font_ptr.
; ============================================================================
_ttf_parse_sfnt_into:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 152                ; 6 pushes + ret + 152 = 208 (16-byte aligned!)

    ; Locals on stack:
    ; [rsp + 0]   = head_ptr
    ; [rsp + 8]   = maxp_ptr
    ; [rsp + 16]  = cmap_ptr
    ; [rsp + 24]  = hhea_ptr
    ; [rsp + 32]  = cmap_len
    ; [rsp + 40]  = hmtx_ptr
    ; [rsp + 48]  = hmtx_len
    ; [rsp + 56]  = loca_ptr
    ; [rsp + 64]  = loca_len
    ; [rsp + 72]  = glyf_ptr
    ; [rsp + 80]  = glyf_len
    ; [rsp + 88]  = units_per_em (d) / loca_fmt (d)
    ; [rsp + 96]  = num_glyphs (d) / num_hmetrics (d)
    ; [rsp + 104] = ascent (d) / descent (d)
    ; [rsp + 112] = font_ptr (qword)
    ; [rsp + 120] = cmap12_ptr (qword)
    ; [rsp + 128] = cmap12_groups (d) / cmap4_segs (d)

    mov rbx, rdi                ; font_base
    mov r13, rsi                ; font_size
    mov [rsp + 112], rdx        ; font_ptr
    test rbx, rbx
    jz .fail
    test rdx, rdx
    jz .fail
    cmp r13, 64
    jb .fail
    cmp r13, (32 * 1024 * 1024)
    ja .fail

    ; Validate SFNT offset table: numTables at +4 (BE)
    movzx r14d, word [rbx + 4]
    rol r14w, 8
    test r14d, r14d
    jz .fail
    cmp r14d, 256
    ja .fail
    mov eax, r14d
    shl eax, 4
    add eax, 12
    cmp rax, r13
    ja .fail

    ; Clear local table pointers
    xor eax, eax
    mov [rsp + 0], rax
    mov [rsp + 8], rax
    mov [rsp + 16], rax
    mov [rsp + 24], rax
    mov [rsp + 32], rax
    mov [rsp + 40], rax
    mov [rsp + 48], rax
    mov [rsp + 56], rax
    mov [rsp + 64], rax
    mov [rsp + 72], rax
    mov [rsp + 80], rax
    mov [rsp + 120], rax
    mov [rsp + 128], rax

    ; Scan SFNT table directory
    xor ecx, ecx
.dir_loop:
    cmp ecx, r14d
    jae .dir_done
    mov eax, ecx
    shl eax, 4
    lea r8, [rbx + rax + 12]
    mov r9d, [r8]
    mov r10d, [r8 + 8]
    bswap r10d
    mov r11d, [r8 + 12]
    bswap r11d

    lea rax, [r10 + r11]
    cmp rax, r13
    ja .dir_next
    lea rdx, [rbx + r10]

    cmp r9d, 'head'
    je .t_head
    cmp r9d, 'maxp'
    je .t_maxp
    cmp r9d, 'cmap'
    je .t_cmap
    cmp r9d, 'hhea'
    je .t_hhea
    cmp r9d, 'hmtx'
    je .t_hmtx
    cmp r9d, 'loca'
    je .t_loca
    cmp r9d, 'glyf'
    je .t_glyf
    jmp .dir_next

.t_head:
    cmp r11d, 54
    jb .dir_next
    mov [rsp + 0], rdx
    jmp .dir_next
.t_maxp:
    cmp r11d, 6
    jb .dir_next
    mov [rsp + 8], rdx
    jmp .dir_next
.t_cmap:
    cmp r11d, 12
    jb .dir_next
    mov [rsp + 16], rdx
    mov [rsp + 32], r11
    jmp .dir_next
.t_hhea:
    cmp r11d, 36
    jb .dir_next
    mov [rsp + 24], rdx
    jmp .dir_next
.t_hmtx:
    mov [rsp + 40], rdx
    mov [rsp + 48], r11
    jmp .dir_next
.t_loca:
    mov [rsp + 56], rdx
    mov [rsp + 64], r11
    jmp .dir_next
.t_glyf:
    mov [rsp + 72], rdx
    mov [rsp + 80], r11
.dir_next:
    inc ecx
    jmp .dir_loop

.dir_done:
    cmp qword [rsp + 0], 0
    je .fail
    cmp qword [rsp + 8], 0
    je .fail
    cmp qword [rsp + 16], 0
    je .fail
    cmp qword [rsp + 24], 0
    je .fail
    cmp qword [rsp + 40], 0
    je .fail
    cmp qword [rsp + 56], 0
    je .fail
    cmp qword [rsp + 72], 0
    je .fail

    ; Parse head
    mov r8, [rsp + 0]
    movzx eax, word [r8 + 18]
    rol ax, 8
    test eax, eax
    jz .fail
    mov [rsp + 88], eax
    movzx eax, word [r8 + 50]
    rol ax, 8
    movsx eax, ax
    mov [rsp + 92], eax

    ; Parse maxp
    mov r8, [rsp + 8]
    movzx eax, word [r8 + 4]
    rol ax, 8
    test eax, eax
    jz .fail
    mov [rsp + 96], eax

    ; Parse hhea
    mov r8, [rsp + 24]
    movzx eax, word [r8 + 4]
    rol ax, 8
    movsx eax, ax
    mov [rsp + 104], eax
    movzx eax, word [r8 + 6]
    rol ax, 8
    movsx eax, ax
    mov [rsp + 108], eax
    movzx eax, word [r8 + 34]
    rol ax, 8
    test eax, eax
    jz .fail
    ; Validate hmtx table has at least numOfLongHorMetrics * 4 bytes (or clamp)
    mov rcx, [rsp + 48]         ; hmtx_len
    shr rcx, 2                  ; max valid hMetrics entries
    test rcx, rcx
    jz .fail
    cmp rax, rcx
    jbe .hm_ok
    mov eax, ecx
.hm_ok:
    mov [rsp + 100], eax

    ; Parse cmap: locate BOTH format 4 (BMP) AND format 12 (full Unicode) subtables!
    mov r8, [rsp + 16]          ; cmap_ptr
    mov r9, [rsp + 32]          ; cmap_len
    movzx r10d, word [r8 + 2]
    rol r10w, 8                 ; numSubtables
    xor ecx, ecx
    xor r15, r15                ; best format 4 subtable ptr
.cmap_loop:
    cmp ecx, r10d
    jae .cmap_done
    lea rax, [rcx * 8 + 12]
    cmp rax, r9
    ja .cmap_done
    lea rdx, [r8 + rcx * 8 + 4]
    movzx eax, word [rdx]
    rol ax, 8                   ; platformID
    movzx esi, word [rdx + 2]
    rol si, 8                   ; encodingID
    mov edi, [rdx + 4]
    bswap edi                   ; subtable offset
    lea r11, [rdi + 16]
    cmp r11, r9
    ja .cmap_next
    lea r11, [r8 + rdi]         ; subtable ptr
    movzx r12d, word [r11]
    rol r12w, 8                 ; format

    cmp r12d, 4
    je .cmap_f4
    cmp r12d, 12
    je .cmap_f12
    jmp .cmap_next

.cmap_f4:
    cmp eax, 3
    jne .cmap4_chk0
    cmp esi, 1
    jne .cmap_next
    mov r15, r11                ; preferred (3, 1)
    jmp .cmap_next
.cmap4_chk0:
    test eax, eax
    jnz .cmap_next
    test r15, r15
    jnz .cmap_next
    mov r15, r11
    jmp .cmap_next

.cmap_f12:
    ; Validate format 12: u32 numGroups at +12, 12 bytes per group starting at +16
    mov edx, [r11 + 12]
    bswap edx                   ; numGroups
    test edx, edx
    jz .cmap_next
    cmp edx, 131072
    ja .cmap_next
    imul r12, rdx, 12
    add r12, 16
    add r12, rdi
    cmp r12, r9
    ja .cmap_next
    ; Prefer platform 3 enc 10 or platform 0 enc 4, else first valid format 12
    cmp eax, 3
    jne .cmap12_chk0
    cmp esi, 10
    jne .cmap12_fb
    mov [rsp + 120], r11
    mov [rsp + 128], edx
    jmp .cmap_next
.cmap12_chk0:
    test eax, eax
    jnz .cmap_next
    cmp esi, 4
    jne .cmap12_fb
    cmp qword [rsp + 120], 0
    jne .cmap_next
    mov [rsp + 120], r11
    mov [rsp + 128], edx
    jmp .cmap_next
.cmap12_fb:
    cmp qword [rsp + 120], 0
    jne .cmap_next
    mov [rsp + 120], r11
    mov [rsp + 128], edx
.cmap_next:
    inc ecx
    jmp .cmap_loop

.cmap_done:
    xor r12d, r12d              ; cmap4_segs = 0
    test r15, r15
    jz .chk_any_cmap
    movzx r12d, word [r15 + 6]
    rol r12w, 8
    test r12d, 1
    jnz .bad_cmap4              ; segCountX2 must be even
    shr r12d, 1                 ; segCount
    test r12d, r12d
    jz .bad_cmap4
    ; Verify entire format 4 header + 4*segCount arrays fit inside cmap table
    mov rax, r15
    sub rax, [rsp + 16]         ; subtable offset inside cmap
    mov rcx, r12
    shl rcx, 3                  ; 8 * segCount
    add rax, rcx
    add rax, 16                 ; 14-byte header + 2-byte reservedPad
    cmp rax, [rsp + 32]         ; <= cmap_len?
    jbe .chk_any_cmap
.bad_cmap4:
    xor r12d, r12d
    xor r15, r15                ; invalid format 4
.chk_any_cmap:
    mov [rsp + 132], r12d
    mov rax, r15
    or rax, [rsp + 120]
    jz .fail                    ; need at least format 4 or format 12

    ; Commit parsed fields into font_ptr
    mov rdx, [rsp + 112]
    mov [rdx + TF_DATA], rbx
    mov [rdx + TF_SIZE_BYTES], r13
    mov [rdx + TF_CMAP4_PTR], r15
    mov eax, [rsp + 132]
    mov [rdx + TF_CMAP4_SEGS], eax
    mov rax, [rsp + 120]
    mov [rdx + TF_CMAP12_PTR], rax
    mov eax, [rsp + 128]
    mov [rdx + TF_CMAP12_GROUPS], eax
    mov rax, [rsp + 40]
    mov [rdx + TF_HMTX_PTR], rax
    mov rax, [rsp + 48]
    mov [rdx + TF_HMTX_LEN], rax
    mov rax, [rsp + 56]
    mov [rdx + TF_LOCA_PTR], rax
    mov rax, [rsp + 64]
    mov [rdx + TF_LOCA_LEN], rax
    mov rax, [rsp + 72]
    mov [rdx + TF_GLYF_PTR], rax
    mov rax, [rsp + 80]
    mov [rdx + TF_GLYF_LEN], rax
    mov eax, [rsp + 88]
    mov [rdx + TF_UNITS_PER_EM], eax
    mov eax, [rsp + 92]
    mov [rdx + TF_LOCA_FMT], eax
    mov eax, [rsp + 96]
    mov [rdx + TF_NUM_GLYPHS], eax
    mov eax, [rsp + 100]
    mov [rdx + TF_NUM_HMETRICS], eax
    mov eax, [rsp + 104]
    mov [rdx + TF_ASCENT], eax
    mov eax, [rsp + 108]
    mov [rdx + TF_DESCENT], eax
    mov dword [rdx + TF_ACTIVE], 1

    mov eax, 1
    jmp .epilogue
.fail:
    xor eax, eax
.epilogue:
    add rsp, 152
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _ttf_ensure_buffers() -> rax=1 ok, 0 fail
; Ensures 512-slot glyph cache & 384KB scratch buffer are allocated, clears cache.
; ============================================================================
_ttf_ensure_buffers:
    mov rax, [rel g_ttf_cache_ptr]
    test rax, rax
    jnz .clear_cache
    mov rdi, TTF_CACHE_SLOTS * TTF_SLOT_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rel g_ttf_cache_ptr], rax
.clear_cache:
    mov rdx, rax
    mov ecx, TTF_CACHE_SLOTS
.init_cache:
    mov dword [rdx + TSLOT_CP], -1
    add rdx, TTF_SLOT_SIZE
    dec ecx
    jnz .init_cache

    cmp qword [rel g_ttf_scratch_ptr], 0
    jne .ok
    mov rdi, TTF_SCRATCH_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rel g_ttf_scratch_ptr], rax
.ok:
    mov qword [rel g_ttf_cache_hits], 0
    mov qword [rel g_ttf_cache_misses], 0
    mov eax, 1
    ret
.fail:
    xor eax, eax
    ret

; ============================================================================
; ttf_load_memory(rdi=sfnt_ptr, rsi=sfnt_len) -> rax=1 if loaded, 0 on error
; Parses an in-memory SFNT (.ttf) buffer into primary slot 0 (preserving any
; loaded style/fallback fonts in slots 1..5) and clears the glyph cache.
; ============================================================================
ttf_load_memory:
    push rbx
    mov eax, [rel g_ttf_load_slot]
    imul eax, eax, TF_STRUCT_SIZE
    lea rbx, [rel g_ttf_fonts]
    add rbx, rax
    mov rdx, rbx
    call _ttf_parse_sfnt_into
    test eax, eax
    jz .fail
    call _ttf_ensure_buffers
    test eax, eax
    jz .fail
    mov rdi, rbx
    call _ttf_bind_font
    cmp dword [rel g_ttf_font_cnt], 1
    jae .cnt_ok
    mov dword [rel g_ttf_font_cnt], 1
.cnt_ok:
    mov dword [rel g_ttf_style], 0
    mov dword [rel g_ttf_active], 1
    mov eax, 1
    pop rbx
    ret
.fail:
    xor eax, eax
    pop rbx
    ret

; ============================================================================
; ttf_set_load_slot(edi=slot, esi=family id, edx=bold, rcx=unicode-range pairs, r8d=pair count)
; Selects the font slot that the next ttf_load_memory fills. For a web slot
; (TF_SLOT_WEB0..) it also records the family id, the weight and the unicode-range of the
; face (the range arguments are read only for a web slot).
; ============================================================================
ttf_set_load_slot:
    mov [rel g_ttf_load_slot], edi
    sub edi, TF_SLOT_WEB0
    jb .r
    cmp edi, TTF_WEB_SLOTS
    jae .r
    lea rax, [rel g_ttf_web_fam]
    mov [rax + rdi], sil
    lea rax, [rel g_ttf_web_bold]
    mov [rax + rdi], dl
    lea rax, [rel g_ttf_web_rcnt]
    mov [rax + rdi * 4], r8d
    lea rax, [rel g_ttf_web_rptr]
    mov [rax + rdi * 8], rcx
.r:
    ret

; ============================================================================
; ttf_web_reset()
; Drops the web fonts of the previous page: the web slots become inactive and,
; if any was active, the glyph cache is cleared. Load target goes back to slot 0.
; ============================================================================
ttf_web_reset:
    push rbx
    push r12
    inc dword [rel g_ttf_gen]
    mov dword [rel g_ttf_load_slot], 0
    xor eax, eax                ; 1 if the glyph cache must go: a slot was active or stacks existed
    cmp dword [rel g_ttf_nstack], 0
    setne al
    mov dword [rel g_ttf_nstack], 0
    mov dword [rel g_sys_nfam], 0
    mov dword [rel g_sys_reg_n], 0
    lea rbx, [rel g_ttf_fonts + TF_SLOT_WEB0 * TF_STRUCT_SIZE]
    xor r12d, r12d              ; slot index
.lp:
    cmp dword [rbx + TF_ACTIVE], 0
    je .nx
    mov dword [rbx + TF_ACTIVE], 0
    mov eax, 1
    lea rcx, [rel g_ttf_web_sys]
    cmp byte [rcx + r12], 0
    je .nx
    mov byte [rcx + r12], 0     ; an installed font: unmap the file
    push rax
    mov rdi, [rbx + TF_DATA]
    mov rsi, [rbx + TF_SIZE_BYTES]
    call sys_munmap
    pop rax
.nx:
    add rbx, TF_STRUCT_SIZE
    inc r12d
    cmp r12d, TTF_WEB_SLOTS
    jb .lp
    test eax, eax
    jz .r
    cmp qword [rel g_ttf_cache_ptr], 0
    je .r
    sub rsp, 8
    call _ttf_ensure_buffers
    add rsp, 8
.r:
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _ttf_load_file_into(rdi=path_cstr, rsi=font_ptr) -> rax=1 ok, 0 fail
; ============================================================================
_ttf_load_file_into:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    sub rsp, 152                ; stat buf (144) + align

    mov rbx, rsi                ; font_ptr
    mov rsi, rdi                ; path
    mov edi, AT_FDCWD
    xor edx, edx                ; O_RDONLY
    xor ecx, ecx
    call sys_openat
    test rax, rax
    js .fail
    mov r12d, eax               ; fd

    mov edi, r12d
    mov rsi, rsp
    call sys_fstat
    test rax, rax
    js .fail_close

    mov r13, [rsp + STAT_ST_SIZE]
    cmp r13, 64
    jb .fail_close
    cmp r13, (32 * 1024 * 1024)
    ja .fail_close

    xor edi, edi
    mov rsi, r13
    mov edx, PROT_READ
    mov ecx, MAP_PRIVATE
    mov r8d, r12d
    xor r9d, r9d
    call sys_mmap
    push rax
    mov edi, r12d
    call sys_close
    pop rax
    cmp rax, -4096
    jae .fail

    mov rdi, rax
    mov rsi, r13
    mov rdx, rbx
    call _ttf_parse_sfnt_into
    jmp .epilogue

.fail_close:
    mov edi, r12d
    call sys_close
.fail:
    xor eax, eax
.epilogue:
    add rsp, 152
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; ttf_init(rdi=path_cstr_or_null) -> rax=1 if loaded, 0 if unavailable
; Loads primary Regular + Bold + Monospace + Arabic + Unicode fallback fonts
; into dedicated slots g_ttf_fonts[0..5]. Gracefully skips missing optional
; system fonts; returns 0 immediately if explicit user --font path fails!
; ============================================================================
ttf_init:
    push rbx
    push r12
    cmp dword [rel g_ttf_active], 0
    jne .ret_one

    mov r12, rdi                ; optional custom primary path
    lea rbx, [rel g_ttf_fonts]
    mov dword [rel g_ttf_font_cnt], 0
    mov dword [rel g_ttf_style], 0

    ; Slot 0 (Regular): user path if specified, else DejaVuSans.ttf
    mov rdi, r12
    test rdi, rdi
    jnz .have_p0
    lea rdi, [rel ttf_default_path]
.have_p0:
    lea rsi, [rbx + TF_SLOT_REG * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jnz .p0_ok
    ; If user explicitly passed --font <path> and it failed, fall back to embedded bitmap AA!
    test r12, r12
    jnz .fail
    ; If default DejaVuSans.ttf missing, try LiberationSans-Regular.ttf as Slot 0
    lea rdi, [rel ttf_fallback1_path]
    lea rsi, [rbx + TF_SLOT_REG * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jz .fail
.p0_ok:
    mov dword [rel g_ttf_font_cnt], 1

    ; Slot 1 (Bold): DejaVuSans-Bold.ttf -> fallback LiberationSans-Bold.ttf
    lea rdi, [rel ttf_bold_path]
    lea rsi, [rbx + TF_SLOT_BOLD * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jnz .bold_ok
    lea rdi, [rel ttf_bold_fb_path]
    lea rsi, [rbx + TF_SLOT_BOLD * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jz .load_mono
.bold_ok:
    inc dword [rel g_ttf_font_cnt]

.load_mono:
    ; Slot 2 (Monospace): DejaVuSansMono.ttf -> fallback LiberationMono-Regular.ttf
    lea rdi, [rel ttf_mono_path]
    lea rsi, [rbx + TF_SLOT_MONO * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jnz .mono_ok
    lea rdi, [rel ttf_mono_fb_path]
    lea rsi, [rbx + TF_SLOT_MONO * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jz .load_arabic
.mono_ok:
    inc dword [rel g_ttf_font_cnt]

.load_arabic:
    ; Slot 3 (Arabic fallback): NotoNaskhArabic-Regular.ttf
    lea rdi, [rel ttf_arabic_path]
    lea rsi, [rbx + TF_SLOT_ARABIC * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jz .load_fb1
    inc dword [rel g_ttf_font_cnt]

.load_fb1:
    ; Slot 4 (Unicode fallback 1): LiberationSans-Regular.ttf
    lea rdi, [rel ttf_fallback1_path]
    lea rsi, [rbx + TF_SLOT_FB1 * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jz .load_fb2
    inc dword [rel g_ttf_font_cnt]

.load_fb2:
    ; Slot 5 (Unicode fallback 2 / Serif Regular): DejaVuSerif.ttf
    lea rdi, [rel ttf_fallback2_path]
    lea rsi, [rbx + TF_SLOT_FB2 * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jz .load_serif_bold
    inc dword [rel g_ttf_font_cnt]

.load_serif_bold:
    ; Slot 6 (Serif Bold): DejaVuSerif-Bold.ttf -> fallback LiberationSerif-Bold.ttf
    lea rdi, [rel ttf_serif_bold_path]
    lea rsi, [rbx + TF_SLOT_SERIF_BOLD * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jnz .sb_ok
    lea rdi, [rel ttf_serif_bold_fb]
    lea rsi, [rbx + TF_SLOT_SERIF_BOLD * TF_STRUCT_SIZE]
    call _ttf_load_file_into
    test eax, eax
    jz .finalize
.sb_ok:
    inc dword [rel g_ttf_font_cnt]

.finalize:
    call _ttf_ensure_buffers
    test eax, eax
    jz .fail
    lea rdi, [rbx + TF_SLOT_REG * TF_STRUCT_SIZE]
    call _ttf_bind_font
    mov dword [rel g_ttf_active], 1

.ret_one:
    mov eax, 1
    pop r12
    pop rbx
    ret
.fail:
    xor eax, eax
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _ttf_find_glyph_in_font(rdi=font_ptr, esi=codepoint) -> eax=glyph_id
; Supports BOTH cmap format 12 (full Unicode U+0000..U+10FFFF, O(log N) binary
; search) AND cmap format 4 (BMP U+0000..U+FFFF). Returns 0 if missing.
; ============================================================================
_ttf_find_glyph_in_font:
    ; Try cmap format 12 first if available (covers full Unicode including BMP!)
    mov r8, [rdi + TF_CMAP12_PTR]
    test r8, r8
    jz .try_fmt4
    mov r9d, [rdi + TF_CMAP12_GROUPS]
    test r9d, r9d
    jz .try_fmt4

    ; Binary search groups[0..r9d-1] at r8 + 16 (each group = 12 bytes)
    lea r11, [r8 + 16]
    xor ecx, ecx                ; lo = 0
    lea edx, [r9d - 1]          ; hi = numGroups - 1
.f12_bs:
    cmp ecx, edx
    jg .f12_miss
    mov eax, ecx
    add eax, edx
    shr eax, 1                  ; mid
    imul r10, rax, 12
    mov r8d, [r11 + r10]
    bswap r8d                   ; startCharCode
    cmp esi, r8d
    jb .f12_go_left
    mov r9d, [r11 + r10 + 4]
    bswap r9d                   ; endCharCode
    cmp esi, r9d
    ja .f12_go_right
    ; Found group! glyph = startGlyphID + (cp - startCharCode)
    mov eax, [r11 + r10 + 8]
    bswap eax                   ; startGlyphID
    sub esi, r8d
    add eax, esi
    cmp eax, [rdi + TF_NUM_GLYPHS]
    jae .notdef
    ret
.f12_go_left:
    lea edx, [eax - 1]
    jmp .f12_bs
.f12_go_right:
    lea ecx, [eax + 1]
    jmp .f12_bs
.f12_miss:
    ; Fall through to format 4 in case cmap12 was sparse

.try_fmt4:
    cmp esi, 0xFFFF
    ja .notdef
    mov r8, [rdi + TF_CMAP4_PTR]
    test r8, r8
    jz .notdef
    mov r9d, [rdi + TF_CMAP4_SEGS]
    mov r10d, r9d
    shl r10d, 1                 ; segCountX2

    lea r11, [r8 + 14]          ; endCode[]
    xor ecx, ecx                ; i = 0
.seg_loop:
    cmp ecx, r9d
    jae .notdef
    movzx eax, word [r11 + rcx * 2]
    rol ax, 8                   ; endCode[i]
    cmp esi, eax
    jbe .found_seg
    inc ecx
    jmp .seg_loop

.found_seg:
    lea rdx, [r11 + r10 + 2]
    movzx eax, word [rdx + rcx * 2]
    rol ax, 8                   ; startCode[i]
    cmp esi, eax
    jb .notdef
    mov r9d, eax                ; save startCode[i]

    lea rdx, [rdx + r10]
    movzx r8d, word [rdx + rcx * 2]
    rol r8w, 8                  ; idDelta[i]

    lea rdx, [rdx + r10]
    lea r11, [rdx + rcx * 2]    ; &idRangeOffset[i]
    movzx eax, word [r11]
    rol ax, 8                   ; ro
    test eax, eax
    jnz .indirect

    lea eax, [esi + r8d]
    and eax, 0xFFFF
    cmp eax, [rdi + TF_NUM_GLYPHS]
    jae .notdef
    ret

.indirect:
    mov edx, esi
    sub edx, r9d
    lea r11, [r11 + rax]
    lea rax, [r11 + rdx * 2]
    ; Bounds-check indirect glyphIdArray read against SFNT buffer
    mov rcx, [rdi + TF_DATA]
    cmp rax, rcx
    jb .notdef
    add rcx, [rdi + TF_SIZE_BYTES]
    lea rdx, [rax + 2]
    cmp rdx, rcx
    ja .notdef
    movzx eax, word [rax]
    rol ax, 8
    test eax, eax
    jz .notdef
    add eax, r8d
    and eax, 0xFFFF
    cmp eax, [rdi + TF_NUM_GLYPHS]
    jae .notdef
    ret

.notdef:
    xor eax, eax
    ret

; ============================================================================
; Internal: _ttf_glyph_advance_px(edi=glyph_id, esi=px_size) -> eax=adv_px
; ============================================================================
_ttf_glyph_advance_px:
    mov r8, [rel g_ttf_hmtx_ptr]
    test r8, r8
    jz .zero
    mov ecx, [rel g_ttf_num_hmetrics]
    test ecx, ecx
    jz .zero
    cmp edi, ecx
    jb .idx_ok
    lea edi, [ecx - 1]
.idx_ok:
    mov eax, edi
    shl rax, 2
    add rax, 2
    cmp rax, [rel g_ttf_hmtx_len]
    ja .zero
    movzx eax, word [r8 + rdi * 4]
    rol ax, 8                   ; advanceWidth (font units)
    test eax, eax
    jz .zero
    imul eax, esi
    mov ecx, [rel g_ttf_units_per_em]
    test ecx, ecx
    jz .zero
    mov edx, ecx
    shr edx, 1
    add eax, edx                ; + unitsPerEm / 2 (round)
    xor edx, edx
    div ecx
    test eax, eax
    jnz .done
    mov eax, 1
.done:
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; Internal: _ttf_clamp_px(edi=px_size) -> eax (clamped to 10..72)
; ============================================================================
_ttf_clamp_px:
    mov eax, edi
    cmp eax, 10
    jge .hi
    mov eax, 10
.hi:
    cmp eax, 72
    jle .ok
    mov eax, 72
.ok:
    ret

; ============================================================================
; Internal: _ttf_emit_edge(xmm0=x0, xmm1=y0, xmm2=x1, xmm3=y1)
; Appends a non-horizontal edge (normalized so y0 < y1) to SCR_EDGES and
; updates g_ttf_min/max_x/y bounding box.
; ============================================================================
_ttf_emit_edge:
    ; Update bounding box for both endpoints regardless of horizontal
    cmp dword [rel g_ttf_bbox_valid], 0
    jne .bb_upd
    movsd [rel g_ttf_min_x], xmm0
    movsd [rel g_ttf_max_x], xmm0
    movsd [rel g_ttf_min_y], xmm1
    movsd [rel g_ttf_max_y], xmm1
    mov dword [rel g_ttf_bbox_valid], 1
.bb_upd:
    movsd xmm4, [rel g_ttf_min_x]
    minsd xmm4, xmm0
    minsd xmm4, xmm2
    movsd [rel g_ttf_min_x], xmm4
    movsd xmm4, [rel g_ttf_max_x]
    maxsd xmm4, xmm0
    maxsd xmm4, xmm2
    movsd [rel g_ttf_max_x], xmm4
    movsd xmm4, [rel g_ttf_min_y]
    minsd xmm4, xmm1
    minsd xmm4, xmm3
    movsd [rel g_ttf_min_y], xmm4
    movsd xmm4, [rel g_ttf_max_y]
    maxsd xmm4, xmm1
    maxsd xmm4, xmm3
    movsd [rel g_ttf_max_y], xmm4

    ; Skip near-horizontal segments (|y1 - y0| < eps)
    movsd xmm4, xmm3
    subsd xmm4, xmm1
    ; Check y0 == y1
    ucomisd xmm1, xmm3
    je .done

    mov eax, [rel g_ttf_edge_cnt]
    cmp eax, TTF_MAX_EDGES
    jae .done

    ; Normalize so y0 < y1, dir = +1 if original y1 > y0 else -1
    mov cl, 1
    ucomisd xmm3, xmm1
    ja .store
    mov cl, -1
    ; Swap (xmm0, xmm1) <-> (xmm2, xmm3)
    movapd xmm4, xmm0
    movapd xmm0, xmm2
    movapd xmm2, xmm4
    movapd xmm4, xmm1
    movapd xmm1, xmm3
    movapd xmm3, xmm4

.store:
    mov r8, [rel g_ttf_scratch_ptr]
    movsxd rdx, eax
    mov [r8 + SCR_EDGE_DIR + rdx], cl
    shl rdx, 5                  ; * 32
    lea r9, [r8 + SCR_EDGES + rdx]
    movsd [r9], xmm0
    movsd [r9 + 8], xmm1
    movsd [r9 + 16], xmm2
    movsd [r9 + 24], xmm3
    inc eax
    mov [rel g_ttf_edge_cnt], eax
.done:
    ret

; ============================================================================
; Internal: _ttf_flatten_quad(xmm0=x0, xmm1=y0, xmm2=cx, xmm3=cy, xmm4=x2, xmm5=y2)
; Flattens quadratic Bezier into TTF_BEZIER_STEPS (8) line segments.
; ============================================================================
_ttf_flatten_quad:
    sub rsp, 88                 ; save 6 doubles + prev_x, prev_y + step (aligned)
    movsd [rsp], xmm0           ; x0
    movsd [rsp + 8], xmm1       ; y0
    movsd [rsp + 16], xmm2      ; cx
    movsd [rsp + 24], xmm3      ; cy
    movsd [rsp + 32], xmm4      ; x2
    movsd [rsp + 40], xmm5      ; y2
    movsd [rsp + 48], xmm0      ; prev_x = x0
    movsd [rsp + 56], xmm1      ; prev_y = y0
    mov dword [rsp + 64], 1     ; step = 1..TTF_BEZIER_STEPS

.qloop:
    mov eax, [rsp + 64]
    cmp eax, TTF_BEZIER_STEPS
    jg .done

    ; t = step / 8.0, u = 1.0 - t
    cvtsi2sd xmm6, eax
    mulsd xmm6, [rel ttf_dbl_inv8]  ; t
    movsd xmm7, [rel ttf_dbl_one]
    subsd xmm7, xmm6                ; u = 1 - t

    ; B(t) = u*u*P0 + 2*u*t*C + t*t*P2
    movsd xmm8, xmm7
    mulsd xmm8, xmm7                ; u^2
    movsd xmm9, xmm7
    mulsd xmm9, xmm6
    addsd xmm9, xmm9                ; 2*u*t
    movsd xmm10, xmm6
    mulsd xmm10, xmm6               ; t^2

    ; nx = u^2*x0 + 2ut*cx + t^2*x2
    movsd xmm2, [rsp]
    mulsd xmm2, xmm8
    movsd xmm0, [rsp + 16]
    mulsd xmm0, xmm9
    addsd xmm2, xmm0
    movsd xmm0, [rsp + 32]
    mulsd xmm0, xmm10
    addsd xmm2, xmm0                ; nx

    ; ny = u^2*y0 + 2ut*cy + t^2*y2
    movsd xmm3, [rsp + 8]
    mulsd xmm3, xmm8
    movsd xmm1, [rsp + 24]
    mulsd xmm1, xmm9
    addsd xmm3, xmm1
    movsd xmm1, [rsp + 40]
    mulsd xmm1, xmm10
    addsd xmm3, xmm1                ; ny

    movsd [rsp + 72], xmm2          ; save nx
    movsd [rsp + 80], xmm3          ; save ny

    movsd xmm0, [rsp + 48]          ; prev_x
    movsd xmm1, [rsp + 56]          ; prev_y
    call _ttf_emit_edge

    movsd xmm2, [rsp + 72]
    movsd xmm3, [rsp + 80]
    movsd [rsp + 48], xmm2
    movsd [rsp + 56], xmm3

    inc dword [rsp + 64]
    jmp .qloop

.done:
    add rsp, 88
    ret

; ============================================================================
; Internal: _ttf_collect_glyph(edi=glyph_id, rsi=xform_ptr, edx=depth)
; Extracts simple or compound glyph contours, transforms points via xform_ptr,
; flattens quadratic Beziers, and appends edges to SCR_EDGES.
; ============================================================================
_ttf_collect_glyph:
    cmp edx, 4
    jge .ret_now
    cmp edi, [rel g_ttf_num_glyphs]
    jae .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 152                ; 6 pushes + ret + 152 = 208 (16-byte aligned!)

    ; Locals:
    ; [rbp - 48]  = xform_ptr
    ; [rbp - 52]  = depth
    ; [rbp - 56]  = num_contours
    ; [rbp - 60]  = num_points
    ; [rbp - 64]  = contour_idx
    ; [rbp - 68]  = c_start
    ; [rbp - 72]  = c_end
    ; [rbp - 76]  = has_off
    ; [rbp - 88]  = start_x (double)
    ; [rbp - 96]  = start_y (double)
    ; [rbp - 104] = cur_x (double)
    ; [rbp - 112] = cur_y (double)
    ; [rbp - 120] = ctrl_x (double)
    ; [rbp - 128] = ctrl_y (double)
    ; [rbp - 176] = child_xform (48 bytes: rbp-176 .. rbp-129)
    mov [rbp - 48], rsi
    mov [rbp - 52], edx

    ; Lookup glyph offset in loca
    mov r8, [rel g_ttf_loca_ptr]
    cmp dword [rel g_ttf_loca_fmt], 0
    jne .loca32
    ; 16-bit loca: offset = u16_be * 2
    lea eax, [edi + 1]
    shl eax, 1
    cmp rax, [rel g_ttf_loca_len]
    jae .done
    movzx r9d, word [r8 + rdi * 2]
    rol r9w, 8
    shl r9d, 1
    movzx r10d, word [r8 + rdi * 2 + 2]
    rol r10w, 8
    shl r10d, 1
    jmp .loca_ok
.loca32:
    lea eax, [edi + 1]
    shl eax, 2
    cmp rax, [rel g_ttf_loca_len]
    jae .done
    mov r9d, [r8 + rdi * 4]
    bswap r9d
    mov r10d, [r8 + rdi * 4 + 4]
    bswap r10d

.loca_ok:
    cmp r9d, r10d
    jae .done                   ; empty glyph (space etc.)
    mov rax, [rel g_ttf_glyf_len]
    cmp r10, rax
    ja .done
    mov r11d, r10d
    sub r11d, r9d               ; glyph_byte_len
    cmp r11d, 10
    jb .done

    mov r12, [rel g_ttf_glyf_ptr]
    add r12, r9                 ; glyph_ptr
    lea r13, [r12 + r11]        ; glyph_end

    movzx eax, word [r12]
    rol ax, 8
    movsx eax, ax               ; numberOfContours
    test eax, eax
    jz .done
    js .compound_glyph

    ; ========================================================================
    ; Simple Glyph (numberOfContours > 0)
    ; ========================================================================
    cmp eax, TTF_MAX_CONTOURS
    jg .done
    mov [rbp - 56], eax         ; num_contours
    mov rbx, [rel g_ttf_scratch_ptr]

    ; Read endPtsOfContours[0..num_contours-1]
    lea r14, [r12 + 10]         ; cursor
    mov ecx, eax
    shl ecx, 1
    lea rdx, [r14 + rcx + 2]
    cmp rdx, r13
    ja .done

    xor ecx, ecx
    xor r15d, r15d              ; last_end
.read_endpts:
    cmp ecx, [rbp - 56]
    jae .endpts_done
    movzx edx, word [r14]
    rol dx, 8
    cmp edx, TTF_MAX_POINTS
    jae .done
    test ecx, ecx
    jz .ep_ok
    cmp edx, r15d
    jb .done                    ; reject non-monotonic endPtsOfContours
.ep_ok:
    mov [rbx + SCR_ENDPTS + rcx * 2], dx
    mov r15d, edx
    add r14, 2
    inc ecx
    jmp .read_endpts
.endpts_done:
    inc r15d                    ; num_points = last_end + 1
    cmp r15d, TTF_MAX_POINTS
    jg .done
    mov [rbp - 60], r15d        ; num_points

    ; Skip instructions: instructionLength (u16 BE)
    movzx eax, word [r14]
    rol ax, 8
    add r14, 2
    add r14, rax
    cmp r14, r13
    ja .done

    ; Read flags[num_points] with REPEAT bit (0x08)
    xor ecx, ecx                ; pt_idx
.read_flags:
    cmp ecx, r15d
    jae .flags_done
    cmp r14, r13
    jae .done
    movzx eax, byte [r14]
    inc r14
    mov [rbx + SCR_FLAGS + rcx], al
    inc ecx
    test al, 0x08
    jz .read_flags
    cmp r14, r13
    jae .done
    movzx edx, byte [r14]       ; repeat count
    inc r14
.rep_flag:
    test edx, edx
    jz .read_flags
    cmp ecx, r15d
    jae .flags_done
    mov [rbx + SCR_FLAGS + rcx], al
    inc ecx
    dec edx
    jmp .rep_flag
.flags_done:

    ; Read xCoords (delta-encoded -> SCR_RAW_X)
    xor ecx, ecx
    xor r8d, r8d                ; cur_x = 0
.read_x:
    cmp ecx, r15d
    jae .x_done
    movzx eax, byte [rbx + SCR_FLAGS + rcx]
    test al, 0x02               ; X_SHORT_VECTOR
    jnz .x_short
    test al, 0x10               ; X_IS_SAME
    jnz .x_store
    ; Signed 16-bit BE delta
    lea rdx, [r14 + 2]
    cmp rdx, r13
    ja .done
    movzx edx, word [r14]
    rol dx, 8
    movsx edx, dx
    add r8d, edx
    add r14, 2
    jmp .x_store
.x_short:
    cmp r14, r13
    jae .done
    movzx edx, byte [r14]
    inc r14
    test al, 0x10               ; positive if set
    jnz .x_pos
    neg edx
.x_pos:
    add r8d, edx
.x_store:
    mov [rbx + SCR_RAW_X + rcx * 4], r8d
    inc ecx
    jmp .read_x
.x_done:

    ; Read yCoords (delta-encoded -> SCR_RAW_Y)
    xor ecx, ecx
    xor r8d, r8d                ; cur_y = 0
.read_y:
    cmp ecx, r15d
    jae .y_done
    movzx eax, byte [rbx + SCR_FLAGS + rcx]
    test al, 0x04               ; Y_SHORT_VECTOR
    jnz .y_short
    test al, 0x20               ; Y_IS_SAME
    jnz .y_store
    lea rdx, [r14 + 2]
    cmp rdx, r13
    ja .done
    movzx edx, word [r14]
    rol dx, 8
    movsx edx, dx
    add r8d, edx
    add r14, 2
    jmp .y_store
.y_short:
    cmp r14, r13
    jae .done
    movzx edx, byte [r14]
    inc r14
    test al, 0x20
    jnz .y_pos
    neg edx
.y_pos:
    add r8d, edx
.y_store:
    mov [rbx + SCR_RAW_Y + rcx * 4], r8d
    inc ecx
    jmp .read_y
.y_done:

    ; Transform all points (RAW_X, RAW_Y) via xform -> (SCR_PTS_X, SCR_PTS_Y)
    mov r9, [rbp - 48]          ; xform_ptr
    movsd xmm4, [r9 + XF_M00]
    movsd xmm5, [r9 + XF_M01]
    movsd xmm6, [r9 + XF_M10]
    movsd xmm7, [r9 + XF_M11]
    movsd xmm8, [r9 + XF_TX]
    movsd xmm9, [r9 + XF_TY]
    xor ecx, ecx
.xform_pts:
    cmp ecx, r15d
    jae .contours_init
    cvtsi2sd xmm0, dword [rbx + SCR_RAW_X + rcx * 4]
    cvtsi2sd xmm1, dword [rbx + SCR_RAW_Y + rcx * 4]
    movsd xmm2, xmm0
    mulsd xmm2, xmm4
    movsd xmm3, xmm1
    mulsd xmm3, xmm5
    addsd xmm2, xmm3
    addsd xmm2, xmm8
    movsd [rbx + SCR_PTS_X + rcx * 8], xmm2
    mulsd xmm0, xmm6
    mulsd xmm1, xmm7
    addsd xmm0, xmm1
    addsd xmm0, xmm9
    movsd [rbx + SCR_PTS_Y + rcx * 8], xmm0
    inc ecx
    jmp .xform_pts

    ; Walk each contour & flatten quadratic Beziers into edges
.contours_init:
    mov dword [rbp - 64], 0     ; contour_idx = 0
    mov dword [rbp - 68], 0     ; c_start = 0

.contour_loop:
    mov eax, [rbp - 64]
    cmp eax, [rbp - 56]
    jae .done
    movzx r12d, word [rbx + SCR_ENDPTS + rax * 2]  ; c_end
    mov r13d, [rbp - 68]        ; c_start
    mov [rbp - 72], r12d
    cmp r12d, r13d
    jle .next_contour           ; degenerate 1-point contour

    ; Determine starting on-curve point (start_x, start_y) and iteration [r14d .. r15d]
    movzx eax, byte [rbx + SCR_FLAGS + r13]
    test al, 1
    jnz .c_first_on

    movzx eax, byte [rbx + SCR_FLAGS + r12]
    test al, 1
    jnz .c_last_on

    ; Both first and last off-curve: start = midpoint(last, first), iterate r13..r12
    movsd xmm0, [rbx + SCR_PTS_X + r12 * 8]
    addsd xmm0, [rbx + SCR_PTS_X + r13 * 8]
    mulsd xmm0, [rel ttf_dbl_half]
    movsd xmm1, [rbx + SCR_PTS_Y + r12 * 8]
    addsd xmm1, [rbx + SCR_PTS_Y + r13 * 8]
    mulsd xmm1, [rel ttf_dbl_half]
    mov r14d, r13d              ; iter_i = c_start
    mov r15d, r12d              ; iter_end = c_end (inclusive)
    jmp .c_have_start

.c_first_on:
    movsd xmm0, [rbx + SCR_PTS_X + r13 * 8]
    movsd xmm1, [rbx + SCR_PTS_Y + r13 * 8]
    lea r14d, [r13d + 1]        ; iter_i = c_start + 1
    mov r15d, r12d              ; iter_end = c_end
    jmp .c_have_start

.c_last_on:
    movsd xmm0, [rbx + SCR_PTS_X + r12 * 8]
    movsd xmm1, [rbx + SCR_PTS_Y + r12 * 8]
    mov r14d, r13d              ; iter_i = c_start
    lea r15d, [r12d - 1]        ; iter_end = c_end - 1

.c_have_start:
    movsd [rbp - 88], xmm0      ; start_x
    movsd [rbp - 96], xmm1      ; start_y
    movsd [rbp - 104], xmm0     ; cur_x
    movsd [rbp - 112], xmm1     ; cur_y
    mov dword [rbp - 76], 0     ; has_off = 0

.pt_loop:
    cmp r14d, r15d
    jg .close_contour
    movsd xmm4, [rbx + SCR_PTS_X + r14 * 8]
    movsd xmm5, [rbx + SCR_PTS_Y + r14 * 8]
    movzx eax, byte [rbx + SCR_FLAGS + r14]
    test al, 1
    jz .pt_off

    ; On-curve point (xmm4, xmm5)
    cmp dword [rbp - 76], 0
    je .pt_on_line
    ; Flatten quad (cur, ctrl, pt)
    movsd xmm0, [rbp - 104]
    movsd xmm1, [rbp - 112]
    movsd xmm2, [rbp - 120]
    movsd xmm3, [rbp - 128]
    movsd [rbp - 104], xmm4
    movsd [rbp - 112], xmm5
    mov dword [rbp - 76], 0
    call _ttf_flatten_quad
    jmp .pt_next

.pt_on_line:
    movsd xmm0, [rbp - 104]
    movsd xmm1, [rbp - 112]
    movapd xmm2, xmm4
    movapd xmm3, xmm5
    movsd [rbp - 104], xmm4
    movsd [rbp - 112], xmm5
    call _ttf_emit_edge
    jmp .pt_next

.pt_off:
    ; Off-curve point (xmm4, xmm5)
    cmp dword [rbp - 76], 0
    je .pt_off_store
    ; Consecutive off-curve: implicit midpoint = (ctrl + pt) * 0.5
    movsd xmm2, [rbp - 120]
    movsd xmm3, [rbp - 128]
    movsd xmm6, xmm2
    addsd xmm6, xmm4
    mulsd xmm6, [rel ttf_dbl_half]  ; mid_x
    movsd xmm7, xmm3
    addsd xmm7, xmm5
    mulsd xmm7, [rel ttf_dbl_half]  ; mid_y
    ; Update ctrl = pt, emit quad (cur, old_ctrl, mid), cur = mid
    movsd [rbp - 120], xmm4
    movsd [rbp - 128], xmm5
    movsd xmm0, [rbp - 104]
    movsd xmm1, [rbp - 112]
    movsd [rbp - 104], xmm6
    movsd [rbp - 112], xmm7
    movapd xmm4, xmm6
    movapd xmm5, xmm7
    call _ttf_flatten_quad
    jmp .pt_next

.pt_off_store:
    movsd [rbp - 120], xmm4
    movsd [rbp - 128], xmm5
    mov dword [rbp - 76], 1

.pt_next:
    inc r14d
    jmp .pt_loop

.close_contour:
    movsd xmm4, [rbp - 88]      ; start_x
    movsd xmm5, [rbp - 96]      ; start_y
    cmp dword [rbp - 76], 0
    je .close_line
    movsd xmm0, [rbp - 104]
    movsd xmm1, [rbp - 112]
    movsd xmm2, [rbp - 120]
    movsd xmm3, [rbp - 128]
    call _ttf_flatten_quad
    jmp .next_contour
.close_line:
    movsd xmm0, [rbp - 104]
    movsd xmm1, [rbp - 112]
    movapd xmm2, xmm4
    movapd xmm3, xmm5
    call _ttf_emit_edge

.next_contour:
    mov eax, [rbp - 72]
    inc eax
    mov [rbp - 68], eax         ; c_start = c_end + 1
    inc dword [rbp - 64]
    jmp .contour_loop

    ; ========================================================================
    ; Compound Glyph (numberOfContours < 0)
    ; ========================================================================
.compound_glyph:
    lea r14, [r12 + 10]         ; cursor
.comp_loop:
    lea rax, [r14 + 4]
    cmp rax, r13
    ja .done
    movzx r15d, word [r14]
    rol r15w, 8                 ; comp flags
    movzx ebx, word [r14 + 2]
    rol bx, 8                   ; subGlyphId
    add r14, 4

    ; Parse args (arg1, arg2)
    xor eax, eax                ; dx = 0
    xor ecx, ecx                ; dy = 0
    test r15d, 0x0001           ; ARG_1_AND_2_ARE_WORDS
    jnz .comp_words
    lea rdx, [r14 + 2]
    cmp rdx, r13
    ja .done
    movsx eax, byte [r14]
    movsx ecx, byte [r14 + 1]
    add r14, 2
    jmp .comp_args_done
.comp_words:
    lea rdx, [r14 + 4]
    cmp rdx, r13
    ja .done
    movzx eax, word [r14]
    rol ax, 8
    movsx eax, ax
    movzx ecx, word [r14 + 2]
    rol cx, 8
    movsx ecx, cx
    add r14, 4
.comp_args_done:
    ; Only use dx/dy if ARGS_ARE_XY_VALUES (0x0002) is set
    test r15d, 0x0002
    jnz .comp_xy_ok
    xor eax, eax
    xor ecx, ecx
.comp_xy_ok:
    cvtsi2sd xmm4, eax          ; cdx
    cvtsi2sd xmm5, ecx          ; cdy

    ; Default 2x2 identity: c00=1, c01=0, c10=0, c11=1
    movsd xmm0, [rel ttf_dbl_one]
    xorpd xmm1, xmm1
    xorpd xmm2, xmm2
    movsd xmm3, [rel ttf_dbl_one]

    test r15d, 0x0008           ; WE_HAVE_A_SCALE
    jnz .comp_s1
    test r15d, 0x0040           ; WE_HAVE_AN_X_AND_Y_SCALE
    jnz .comp_s2
    test r15d, 0x0080           ; WE_HAVE_A_TWO_BY_TWO
    jnz .comp_s4
    jmp .comp_compose

.comp_s1:
    lea rdx, [r14 + 2]
    cmp rdx, r13
    ja .done
    movzx eax, word [r14]
    rol ax, 8
    movsx eax, ax
    add r14, 2
    cvtsi2sd xmm0, eax
    mulsd xmm0, [rel ttf_dbl_inv16384]
    movapd xmm3, xmm0
    jmp .comp_compose

.comp_s2:
    lea rdx, [r14 + 4]
    cmp rdx, r13
    ja .done
    movzx eax, word [r14]
    rol ax, 8
    movsx eax, ax
    cvtsi2sd xmm0, eax
    mulsd xmm0, [rel ttf_dbl_inv16384]
    movzx eax, word [r14 + 2]
    rol ax, 8
    movsx eax, ax
    cvtsi2sd xmm3, eax
    mulsd xmm3, [rel ttf_dbl_inv16384]
    add r14, 4
    jmp .comp_compose

.comp_s4:
    lea rdx, [r14 + 8]
    cmp rdx, r13
    ja .done
    movzx eax, word [r14]
    rol ax, 8
    movsx eax, ax
    cvtsi2sd xmm0, eax
    mulsd xmm0, [rel ttf_dbl_inv16384]
    movzx eax, word [r14 + 2]
    rol ax, 8
    movsx eax, ax
    cvtsi2sd xmm2, eax
    mulsd xmm2, [rel ttf_dbl_inv16384]
    movzx eax, word [r14 + 4]
    rol ax, 8
    movsx eax, ax
    cvtsi2sd xmm1, eax
    mulsd xmm1, [rel ttf_dbl_inv16384]
    movzx eax, word [r14 + 6]
    rol ax, 8
    movsx eax, ax
    cvtsi2sd xmm3, eax
    mulsd xmm3, [rel ttf_dbl_inv16384]
    add r14, 8

.comp_compose:
    ; Compose child_xform = parent_xform * comp_xform into [rbp - 176]
    mov r9, [rbp - 48]
    lea r8, [rbp - 176]
    ; n00 = p00*c00 + p01*c10
    movsd xmm6, [r9 + XF_M00]
    mulsd xmm6, xmm0
    movsd xmm7, [r9 + XF_M01]
    mulsd xmm7, xmm2
    addsd xmm6, xmm7
    movsd [r8 + XF_M00], xmm6
    ; n01 = p00*c01 + p01*c11
    movsd xmm6, [r9 + XF_M00]
    mulsd xmm6, xmm1
    movsd xmm7, [r9 + XF_M01]
    mulsd xmm7, xmm3
    addsd xmm6, xmm7
    movsd [r8 + XF_M01], xmm6
    ; n10 = p10*c00 + p11*c10
    movsd xmm6, [r9 + XF_M10]
    mulsd xmm6, xmm0
    movsd xmm7, [r9 + XF_M11]
    mulsd xmm7, xmm2
    addsd xmm6, xmm7
    movsd [r8 + XF_M10], xmm6
    ; n11 = p10*c01 + p11*c11
    movsd xmm6, [r9 + XF_M10]
    mulsd xmm6, xmm1
    movsd xmm7, [r9 + XF_M11]
    mulsd xmm7, xmm3
    addsd xmm6, xmm7
    movsd [r8 + XF_M11], xmm6
    ; ntx = p00*cdx + p01*cdy + ptx
    movsd xmm6, [r9 + XF_M00]
    mulsd xmm6, xmm4
    movsd xmm7, [r9 + XF_M01]
    mulsd xmm7, xmm5
    addsd xmm6, xmm7
    addsd xmm6, [r9 + XF_TX]
    movsd [r8 + XF_TX], xmm6
    ; nty = p10*cdx + p11*cdy + pty
    movsd xmm6, [r9 + XF_M10]
    mulsd xmm6, xmm4
    movsd xmm7, [r9 + XF_M11]
    mulsd xmm7, xmm5
    addsd xmm6, xmm7
    addsd xmm6, [r9 + XF_TY]
    movsd [r8 + XF_TY], xmm6

    ; Recurse into subGlyphId
    mov edi, ebx
    mov rsi, r8
    mov edx, [rbp - 52]
    inc edx
    call _ttf_collect_glyph

    test r15d, 0x0020           ; MORE_COMPONENTS
    jnz .comp_loop

.done:
    add rsp, 152
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ============================================================================
; Internal: _ttf_rasterize_slot(rdi=slot_ptr, esi=glyph_id, edx=px_size)
; Flattens glyph into edges and scanline-rasterizes with 4x vertical
; supersampling + analytic horizontal AA coverage into slot_ptr->TSLOT_BITMAP.
; ============================================================================
_ttf_rasterize_slot:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120                ; 6 pushes + ret + 120 = 176 (16-byte aligned!)

    ; Locals:
    ; [rbp - 48]  = slot_ptr
    ; [rbp - 52]  = glyph_id
    ; [rbp - 56]  = px_size
    ; [rbp - 60]  = w
    ; [rbp - 64]  = h
    ; [rbp - 68]  = cur_y
    ; [rbp - 72]  = sub_s (0..3)
    ; [rbp - 76]  = isect_cnt
    ; [rbp - 128] = root_xform (48 bytes: rbp-128 .. rbp-81)
    mov [rbp - 48], rdi
    mov [rbp - 52], esi
    mov [rbp - 56], edx

    ; Defensive guard: never divide by zero if unitsPerEm == 0
    cmp dword [rel g_ttf_units_per_em], 0
    je .done

    ; Compute advance width in pixels & ascent_px for baseline alignment
    mov edi, esi
    mov esi, edx
    call _ttf_glyph_advance_px
    mov r8, [rbp - 48]
    mov [r8 + TSLOT_ADV], eax
    mov eax, [rel g_ttf_ascent]
    imul eax, [rbp - 56]
    cdq
    idiv dword [rel g_ttf_units_per_em]
    mov [r8 + TSLOT_ASCENT], eax
    mov dword [r8 + TSLOT_XOFF], 0
    mov dword [r8 + TSLOT_YOFF], 0
    mov dword [r8 + TSLOT_W], 0
    mov dword [r8 + TSLOT_H], 0

    ; Setup root transform: m00 = scale, m11 = -scale (TrueType Y-UP -> Screen Y-DOWN)
    cvtsi2sd xmm0, dword [rbp - 56]
    cvtsi2sd xmm1, dword [rel g_ttf_units_per_em]
    divsd xmm0, xmm1            ; scale = px_size / unitsPerEm
    xorpd xmm2, xmm2
    movsd xmm3, xmm2
    subsd xmm3, xmm0            ; -scale

    lea r9, [rbp - 128]
    movsd [r9 + XF_M00], xmm0
    movsd [r9 + XF_M01], xmm2
    movsd [r9 + XF_M10], xmm2
    movsd [r9 + XF_M11], xmm3
    movsd [r9 + XF_TX], xmm2
    movsd [r9 + XF_TY], xmm2

    mov dword [rel g_ttf_edge_cnt], 0
    mov dword [rel g_ttf_bbox_valid], 0

    mov edi, [rbp - 52]
    mov rsi, r9
    xor edx, edx
    call _ttf_collect_glyph

    mov r12d, [rel g_ttf_edge_cnt]
    test r12d, r12d
    jz .done

    ; Compute integer bounding box [ix0..ix1) x [iy0..iy1)
    movsd xmm0, [rel g_ttf_min_x]
    call _ttf_floor
    mov r13d, eax               ; ix0
    movsd xmm0, [rel g_ttf_max_x]
    call _ttf_ceil
    mov r14d, eax               ; ix1
    movsd xmm0, [rel g_ttf_min_y]
    call _ttf_floor
    mov r15d, eax               ; iy0
    movsd xmm0, [rel g_ttf_max_y]
    call _ttf_ceil
    mov ebx, eax                ; iy1

    sub r14d, r13d              ; w = ix1 - ix0
    sub ebx, r15d               ; h = iy1 - iy0
    test r14d, r14d
    jle .done
    test ebx, ebx
    jle .done

    ; Clamp w, h to fit in cache slot (max 88x88)
    cmp r14d, 88
    jle .w_ok
    mov r14d, 88
.w_ok:
    cmp ebx, 88
    jle .h_ok
    mov ebx, 88
.h_ok:
    mov [rbp - 60], r14d        ; w
    mov [rbp - 64], ebx         ; h

    mov r8, [rbp - 48]
    mov [r8 + TSLOT_XOFF], r13d
    mov [r8 + TSLOT_YOFF], r15d
    mov [r8 + TSLOT_W], r14d
    mov [r8 + TSLOT_H], ebx

    ; Shift all edges by (-ix0, -iy0) so bitmap sits in [0..w] x [0..h]
    cvtsi2sd xmm6, r13d
    cvtsi2sd xmm7, r15d
    mov rbx, [rel g_ttf_scratch_ptr]
    lea r9, [rbx + SCR_EDGES]
    xor ecx, ecx
.shift_edges:
    cmp ecx, r12d
    jae .scan_init
    movsd xmm0, [r9]
    subsd xmm0, xmm6
    movsd [r9], xmm0
    movsd xmm0, [r9 + 8]
    subsd xmm0, xmm7
    movsd [r9 + 8], xmm0
    movsd xmm0, [r9 + 16]
    subsd xmm0, xmm6
    movsd [r9 + 16], xmm0
    movsd xmm0, [r9 + 24]
    subsd xmm0, xmm7
    movsd [r9 + 24], xmm0
    add r9, 32
    inc ecx
    jmp .shift_edges

    ; ========================================================================
    ; Scanline Rasterization (4x Vertical Supersampling + Analytic Horizontal AA)
    ; ========================================================================
.scan_init:
    mov dword [rbp - 68], 0     ; cur_y = 0

.row_loop:
    mov eax, [rbp - 68]
    cmp eax, [rbp - 64]         ; cur_y < h
    jge .done

    ; Clear coverage row SCR_COV[0..w-1]
    xorpd xmm0, xmm0
    mov ecx, [rbp - 60]
    lea r9, [rbx + SCR_COV]
.clr_cov:
    movsd [r9], xmm0
    add r9, 8
    dec ecx
    jnz .clr_cov

    ; 4 vertical subsamples s = 0..3
    mov dword [rbp - 72], 0
.sub_loop:
    mov eax, [rbp - 72]
    cmp eax, 4
    jge .emit_row

    ; sy = cur_y + ttf_sub_offsets[s]
    cvtsi2sd xmm8, dword [rbp - 68]
    lea rdx, [rel ttf_sub_offsets]
    addsd xmm8, [rdx + rax * 8] ; sy

    ; Collect all active edge intersections with y0 <= sy < y1
    xor r13d, r13d              ; isect_cnt = 0
    xor ecx, ecx                ; e = 0
    lea r9, [rbx + SCR_EDGES]
    lea r10, [rbx + SCR_EDGE_DIR]
.edge_scan:
    cmp ecx, r12d
    jae .sort_isects
    movsd xmm1, [r9 + 8]        ; y0
    ucomisd xmm8, xmm1
    jb .edge_next
    movsd xmm3, [r9 + 24]       ; y1
    ucomisd xmm8, xmm3
    jae .edge_next
    cmp r13d, TTF_MAX_ISECTS
    jae .sort_isects

    ; ix = x0 + (sy - y0) * (x1 - x0) / (y1 - y0)
    movsd xmm0, [r9]            ; x0
    movsd xmm2, [r9 + 16]       ; x1
    subsd xmm2, xmm0            ; dx
    movsd xmm4, xmm8
    subsd xmm4, xmm1            ; sy - y0
    subsd xmm3, xmm1            ; dy (strictly > 0)
    mulsd xmm2, xmm4
    divsd xmm2, xmm3
    addsd xmm0, xmm2            ; ix

    movsd [rbx + SCR_ISECT_X + r13 * 8], xmm0
    movsx eax, byte [r10 + rcx]
    mov [rbx + SCR_ISECT_DIR + r13 * 4], eax
    inc r13d

.edge_next:
    add r9, 32
    inc ecx
    jmp .edge_scan

    ; Insertion sort intersections by x ascending
.sort_isects:
    cmp r13d, 2
    jl .next_sub
    mov ecx, 1
.ins_outer:
    cmp ecx, r13d
    jae .fill_spans
    movsd xmm0, [rbx + SCR_ISECT_X + rcx * 8]
    mov edx, [rbx + SCR_ISECT_DIR + rcx * 4]
    movsxd rax, ecx
    dec rax
.ins_inner:
    test rax, rax
    js .ins_place
    movsd xmm1, [rbx + SCR_ISECT_X + rax * 8]
    ucomisd xmm1, xmm0
    jbe .ins_place
    movsd [rbx + SCR_ISECT_X + rax * 8 + 8], xmm1
    mov r8d, [rbx + SCR_ISECT_DIR + rax * 4]
    mov [rbx + SCR_ISECT_DIR + rax * 4 + 4], r8d
    dec rax
    jmp .ins_inner
.ins_place:
    movsd [rbx + SCR_ISECT_X + rax * 8 + 8], xmm0
    mov [rbx + SCR_ISECT_DIR + rax * 4 + 4], edx
    inc ecx
    jmp .ins_outer

    ; Walk sorted intersections with non-zero winding rule & analytic horizontal AA
.fill_spans:
    xor r14d, r14d              ; winding = 0
    xor ecx, ecx                ; i = 0
    mov r15d, [rbp - 60]        ; w
    cvtsi2sd xmm9, r15d         ; (double)w
    xorpd xmm10, xmm10          ; 0.0
    movsd xmm11, [rel ttf_dbl_quarter] ; 0.25

.span_loop:
    lea eax, [ecx + 1]
    cmp eax, r13d
    jae .next_sub
    add r14d, [rbx + SCR_ISECT_DIR + rcx * 4]
    test r14d, r14d
    jz .span_next

    ; Covered horizontal interval [xa, xb], clamped to [0, w]
    movsd xmm0, [rbx + SCR_ISECT_X + rcx * 8]     ; xa
    movsd xmm1, [rbx + SCR_ISECT_X + rcx * 8 + 8] ; xb
    maxsd xmm0, xmm10
    minsd xmm0, xmm9
    maxsd xmm1, xmm10
    minsd xmm1, xmm9
    ucomisd xmm1, xmm0
    jbe .span_next

    ; pxa = (int)xa, pxb = (int)xb
    cvttsd2si r8d, xmm0         ; pxa
    cvttsd2si r9d, xmm1         ; pxb
    cmp r8d, r15d
    jge .span_next
    cmp r8d, r9d
    jne .span_multi

    ; Entire interval inside single pixel pxa
    movsd xmm2, xmm1
    subsd xmm2, xmm0
    mulsd xmm2, xmm11
    addsd xmm2, [rbx + SCR_COV + r8 * 8]
    movsd [rbx + SCR_COV + r8 * 8], xmm2
    jmp .span_next

.span_multi:
    ; Left partial pixel pxa: cov += (pxa + 1 - xa) * 0.25
    lea eax, [r8d + 1]
    cvtsi2sd xmm2, eax
    subsd xmm2, xmm0
    mulsd xmm2, xmm11
    addsd xmm2, [rbx + SCR_COV + r8 * 8]
    movsd [rbx + SCR_COV + r8 * 8], xmm2

    ; Full interior pixels (pxa + 1 .. min(pxb, w) - 1)
    mov r10d, r9d
    cmp r10d, r15d
    jle .mid_loop
    mov r10d, r15d
.mid_loop:
    cmp eax, r10d
    jge .right_partial
    movsd xmm2, [rbx + SCR_COV + rax * 8]
    addsd xmm2, xmm11
    movsd [rbx + SCR_COV + rax * 8], xmm2
    inc eax
    jmp .mid_loop

.right_partial:
    cmp r9d, r15d
    jge .span_next
    cvtsi2sd xmm2, r9d
    movsd xmm3, xmm1
    subsd xmm3, xmm2            ; xb - pxb
    mulsd xmm3, xmm11
    addsd xmm3, [rbx + SCR_COV + r9 * 8]
    movsd [rbx + SCR_COV + r9 * 8], xmm3

.span_next:
    inc ecx
    jmp .span_loop

.next_sub:
    inc dword [rbp - 72]
    jmp .sub_loop

    ; Convert coverage row SCR_COV[0..w-1] -> u8 alpha[0..255] in slot bitmap
.emit_row:
    mov eax, [rbp - 68]
    imul eax, [rbp - 60]        ; row_off = cur_y * w
    mov r8, [rbp - 48]
    lea r8, [r8 + TSLOT_BITMAP + rax]
    xor ecx, ecx
    mov edx, [rbp - 60]
    movsd xmm5, [rel ttf_dbl_255]
    movsd xmm6, [rel ttf_dbl_half]
.conv_px:
    cmp ecx, edx
    jae .next_row
    movsd xmm0, [rbx + SCR_COV + rcx * 8]
    mulsd xmm0, xmm5
    addsd xmm0, xmm6
    cvttsd2si eax, xmm0
    test eax, eax
    jns .c_hi
    xor eax, eax
.c_hi:
    cmp eax, 255
    jle .c_st
    mov eax, 255
.c_st:
    mov [r8 + rcx], al
    inc ecx
    jmp .conv_px

.next_row:
    inc dword [rbp - 68]
    jmp .row_loop

.done:
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; Internal: _ttf_get_glyph_slot(edi=codepoint, esi=px_size) -> rax=slot_ptr
; Looks up (cp, px_size, style_flags) in hash cache; rasterizes on miss.
; Uses style-preferred font search order (Mono / Bold / Regular + Fallbacks).
; ============================================================================
_ttf_get_glyph_slot:
    push rbx
    push r12
    push r13

    mov r12d, edi               ; cp
    mov edi, esi
    call _ttf_clamp_px
    mov r13d, eax               ; clamped px_size

    ; Pack style_key into high 16 bits of cache key: key_px = (style << 16) | px_size
    mov edx, [rel g_ttf_style]
    and edx, 0xFF
    mov eax, edx
    shl eax, 16
    or eax, r13d                ; eax = key_px
    push rax                    ; [rsp] = key_px (16-byte aligned: 3+1 pushes = 4 -> wait check below!)

    ; Hash: ((cp * 2654435761) ^ (px_size * 40503) ^ (style * 97)) & (TTF_CACHE_SLOTS - 1)
    imul eax, r12d, 2654435761
    imul ecx, r13d, 40503
    xor eax, ecx
    imul edx, edx, 97
    xor eax, edx
    and eax, TTF_CACHE_SLOTS - 1

    shl rax, 13                 ; * 8192 (TTF_SLOT_SIZE)
    add rax, [rel g_ttf_cache_ptr]
    mov rbx, rax                ; slot_ptr

    mov ecx, [rsp]              ; key_px
    cmp [rbx + TSLOT_CP], r12d
    jne .miss
    cmp [rbx + TSLOT_PX], ecx
    jne .miss

    add rsp, 8
    inc qword [rel g_ttf_cache_hits]
    mov rax, rbx
    pop r13
    pop r12
    pop rbx
    ret

.miss:
    inc qword [rel g_ttf_cache_misses]
    ; Select style-preferred font slot search order table
    push r14
    push r15
    sub rsp, 8                  ; align stack: 3 + 1 + 2 pushes = 6 (even) + 8 = aligned!
    lea r14, [rel g_ttf_fonts]
    ; Font stack (style bits 4..7): the families of the font-family list that have a loaded
    ; face (web or installed). Each family is tried in list order; in a family the face with the
    ; wanted weight comes before the others, and a later @font-face before an earlier one. If
    ; no family has the glyph, the normal order below is used.
    mov eax, [rel g_ttf_style]
    shr eax, 4
    and eax, 15
    jz .no_web
    push 0                      ; [rsp + 24] index in the stack
    push 0                      ; [rsp + 16] family id
    push 0                      ; [rsp + 8]  candidate font ptr (any weight)
    push 0                      ; [rsp + 0]  candidate glyph id
.fam_lp:
    mov eax, [rel g_ttf_style]
    shr eax, 4
    and eax, 15
    lea rcx, [rel g_ttf_stacks]
    lea rcx, [rcx + rax * 8 - 8]
    mov rdx, [rsp + 24]
    movzx eax, byte [rcx + rdx]
    test eax, eax
    jz .web_none
    mov [rsp + 16], rax
    mov qword [rsp + 8], 0
    mov qword [rsp], 0
    mov r15d, TTF_WEB_SLOTS - 1 ; web slot index, last first
.web_lp:
    lea rcx, [rel g_ttf_web_fam]
    movzx edx, byte [rcx + r15]
    cmp rdx, [rsp + 16]
    jne .web_next
    lea eax, [r15 + TF_SLOT_WEB0]
    imul rdx, rax, TF_STRUCT_SIZE
    lea rdi, [r14 + rdx]
    cmp dword [rdi + TF_ACTIVE], 0
    je .web_next
    ; unicode-range: the face serves only the code points of its ranges (none = all)
    lea rcx, [rel g_ttf_web_rcnt]
    mov ecx, [rcx + r15 * 4]
    test ecx, ecx
    jz .in_range
    lea rdx, [rel g_ttf_web_rptr]
    mov rdx, [rdx + r15 * 8]
.rng_lp:
    cmp r12d, [rdx]
    jb .rng_nx
    cmp r12d, [rdx + 4]
    jbe .in_range
.rng_nx:
    add rdx, 8
    dec ecx
    jnz .rng_lp
    jmp .web_next
.in_range:
    mov esi, r12d
    push rdi
    sub rsp, 8
    call _ttf_find_glyph_in_font
    add rsp, 8
    pop rdi
    test eax, eax
    jz .web_next
    lea rcx, [rel g_ttf_web_bold]
    movzx edx, byte [rcx + r15]
    mov ecx, [rel g_ttf_style]
    and ecx, 1
    cmp edx, ecx
    je .web_exact
    cmp qword [rsp + 8], 0
    jne .web_next
    mov [rsp + 8], rdi
    mov [rsp], rax
.web_next:
    dec r15d
    jns .web_lp
    mov rdx, [rsp + 8]
    mov rax, [rsp]
    test rdx, rdx
    jnz .web_cand
    inc qword [rsp + 24]        ; no face of this family has the glyph: next family
    jmp .fam_lp
.web_cand:
    add rsp, 32
    jmp .fb_done
.web_none:
    add rsp, 32
    jmp .no_web
.web_exact:
    mov rdx, rdi
    add rsp, 32
    jmp .fb_done
.no_web:
    mov eax, [rel g_ttf_style]
    test eax, TTF_STYLE_MONO
    jnz .ord_mono
    test eax, TTF_STYLE_SERIF
    jnz .ord_serif_chk
    test eax, TTF_STYLE_BOLD
    jnz .ord_bold
    lea r15, [rel ttf_order_reg]
    jmp .ord_go
.ord_serif_chk:
    test eax, TTF_STYLE_BOLD
    jnz .ord_serif_bold
    lea r15, [rel ttf_order_serif]
    jmp .ord_go
.ord_serif_bold:
    lea r15, [rel ttf_order_serif_b]
    jmp .ord_go
.ord_mono:
    lea r15, [rel ttf_order_mono]
    jmp .ord_go
.ord_bold:
    lea r15, [rel ttf_order_bold]
.ord_go:
    xor ecx, ecx                ; table index
.fb_loop:
    movsx eax, byte [r15 + rcx]
    test eax, eax
    js .fb_miss
    imul rdx, rax, TF_STRUCT_SIZE
    lea rdi, [r14 + rdx]
    cmp dword [rdi + TF_ACTIVE], 0
    je .fb_next
    push rcx
    push rdi
    mov esi, r12d               ; codepoint
    call _ttf_find_glyph_in_font
    pop rdi
    pop rcx
    test eax, eax
    jnz .fb_hit
.fb_next:
    inc ecx
    jmp .fb_loop
.fb_miss:
    xor eax, eax                ; chosen glyph_id = 0 (.notdef)
    mov rdx, r14                ; chosen font_ptr = primary slot 0
    jmp .fb_done
.fb_hit:
    mov rdx, rdi                ; font_ptr that has this glyph!
.fb_done:
    push rax                    ; save glyph_id (sub rsp, 8 -> need 16-align before call!)
    sub rsp, 8
    mov rdi, rdx
    call _ttf_bind_font
    add rsp, 8
    pop rsi                     ; glyph_id
    mov rdi, rbx                ; slot_ptr
    mov edx, r13d               ; px_size
    call _ttf_rasterize_slot
    add rsp, 8
    pop r15
    pop r14

    pop rcx                     ; key_px = (style << 16) | px_size
    mov [rbx + TSLOT_CP], r12d
    mov [rbx + TSLOT_PX], ecx
    mov rax, rbx
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: _ttf_has_bidi_bytes(rdi=str, rsi=len) -> eax (1 if any byte >= 0xD6)
; Ultra-fast scan: pure ASCII / Latin-1 / European text returns 0 immediately.
; ============================================================================
_ttf_has_bidi_bytes:
    xor ecx, ecx
.lp:
    cmp rcx, rsi
    jae .no
    cmp byte [rdi + rcx], 0xD6
    jae .yes
    inc rcx
    jmp .lp
.yes:
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

; ============================================================================
; Internal: _ttf_persian_index(edi=cp) -> eax (index in ttf_persian_forms, or -1)
; Persian letters that are not in U+0621..U+064A. Changes only eax.
; ============================================================================
_ttf_persian_index:
    mov eax, 0
    cmp edi, 0x067E
    je .ret
    mov eax, 1
    cmp edi, 0x0686
    je .ret
    mov eax, 2
    cmp edi, 0x0698
    je .ret
    mov eax, 3
    cmp edi, 0x06A9
    je .ret
    mov eax, 4
    cmp edi, 0x06AF
    je .ret
    mov eax, 5
    cmp edi, 0x06CC
    je .ret
    mov eax, -1
.ret:
    ret

; ============================================================================
; Internal: _ttf_ar_join_class(edi=cp) -> eax
;   0 = non-joining, 1 = right-joining, 2 = dual-joining, 3 = transparent mark
; ============================================================================
_ttf_ar_join_class:
    cmp edi, 0x064B
    jb .chk_letter
    cmp edi, 0x065F
    jbe .trans
    cmp edi, 0x0670
    je .trans
.chk_letter:
    cmp edi, 0x0621
    jb .chk_persian
    cmp edi, 0x064A
    ja .chk_persian
    sub edi, 0x0621
    lea r8, [rel ttf_arabic_forms]
    cmp word [r8 + rdi * 8 + 4], 0
    jne .dual
    cmp word [r8 + rdi * 8 + 2], 0
    jne .right
.none:
    xor eax, eax
    ret
.chk_persian:
    call _ttf_persian_index     ; edi = cp (unchanged on this path)
    test eax, eax
    js .none
    lea r8, [rel ttf_persian_forms]
    cmp word [r8 + rax * 8 + 4], 0
    jne .dual
    cmp word [r8 + rax * 8 + 2], 0
    jne .right
    jmp .none
.right:
    mov eax, 1
    ret
.dual:
    mov eax, 2
    ret
.trans:
    mov eax, 3
    ret

; ============================================================================
; Internal: _ttf_is_rtl(edi=cp) -> eax (1 if Strong RTL, 0 otherwise)
; Covers Hebrew (U+0590..U+05FF), Arabic (U+0600..U+065F, U+066A..U+06FF),
; and Arabic Presentation Forms-A/B (U+FB50..U+FDFF, U+FE70..U+FEFF).
; ============================================================================
_ttf_is_rtl:
    cmp edi, 0x0590
    jb .no
    cmp edi, 0x065F
    jbe .yes
    cmp edi, 0x066A
    jb .no
    cmp edi, 0x06FF
    jbe .yes
    cmp edi, 0xFB50
    jb .no
    cmp edi, 0xFDFF
    jbe .yes
    cmp edi, 0xFE70
    jb .no
    cmp edi, 0xFEFF
    jbe .yes
.no:
    xor eax, eax
    ret
.yes:
    mov eax, 1
    ret

; ============================================================================
; Internal: _ttf_is_bidi_neutral(edi=cp) -> eax (1 if space/punctuation)
; ============================================================================
_ttf_is_bidi_neutral:
    cmp edi, 0x20
    jb .no
    cmp edi, 0x2F
    jbe .yes
    cmp edi, 0x3A
    jb .no
    cmp edi, 0x40
    jbe .yes
    cmp edi, 0x5B
    jb .no
    cmp edi, 0x60
    jbe .yes
    cmp edi, 0x7B
    jb .no
    cmp edi, 0x7E
    jbe .yes
    cmp edi, 0x00A0
    je .yes
.no:
    xor eax, eax
    ret
.yes:
    mov eax, 1
    ret

; ============================================================================
; Internal: _ttf_mirror_bracket(edi=cp) -> eax (mirrored bracket for RTL runs)
; ============================================================================
_ttf_mirror_bracket:
    mov eax, edi
    cmp edi, '('
    je .rp
    cmp edi, ')'
    je .lp
    cmp edi, '['
    je .rb
    cmp edi, ']'
    je .lb
    cmp edi, '{'
    je .rc
    cmp edi, '}'
    je .lc
    cmp edi, '<'
    je .gt
    cmp edi, '>'
    je .lt
    ret
.rp: mov eax, ')'
    ret
.lp: mov eax, '('
    ret
.rb: mov eax, ']'
    ret
.lb: mov eax, '['
    ret
.rc: mov eax, '}'
    ret
.lc: mov eax, '{'
    ret
.gt: mov eax, '>'
    ret
.lt: mov eax, '<'
    ret

; ============================================================================
; Internal: _ttf_rev_range(rsi=cps, ecx=lo, edx=hi)
; Reverses cps[lo..hi] in place and mirrors paired brackets. Clobbers eax, edi, ecx, edx, r8d.
; ============================================================================
_ttf_rev_range:
.lp:
    cmp ecx, edx
    jge .mid
    mov edi, [rsi + rcx * 4]
    call _ttf_mirror_bracket
    mov r8d, eax
    mov edi, [rsi + rdx * 4]
    call _ttf_mirror_bracket
    mov [rsi + rcx * 4], eax
    mov [rsi + rdx * 4], r8d
    inc ecx
    dec edx
    jmp .lp
.mid:
    jne .ret
    mov edi, [rsi + rcx * 4]
    call _ttf_mirror_bracket
    mov [rsi + rcx * 4], eax
.ret:
    ret

; ============================================================================
; Internal: _ttf_bidi_class(edi=cp) -> eax: 0 neutral, 1 strong LTR (letter), 2 number, 3 strong RTL
; Numbers: ASCII digits, U+0660..U+0669 and U+06F0..U+06F9.
; ============================================================================
_ttf_bidi_class:
    mov eax, edi
    sub eax, 0x30
    cmp eax, 9
    jbe .digit
    mov eax, edi
    sub eax, 0x0660
    cmp eax, 9
    jbe .digit
    mov eax, edi
    sub eax, 0x06F0
    cmp eax, 9
    jbe .digit
    cmp edi, 0x00AB
    je .neutral
    cmp edi, 0x00BB
    je .neutral
    lea eax, [rdi - 0x2000]
    cmp eax, 0x6F
    jbe .neutral                ; general punctuation (dashes, quotes, ZW chars)
    push rdi
    call _ttf_is_rtl
    pop rdi
    test eax, eax
    jnz .rtl
    push rdi
    call _ttf_is_bidi_neutral
    pop rdi
    test eax, eax
    jnz .neutral
    mov eax, 1
    ret
.digit:
    mov eax, 2
    ret
.rtl:
    mov eax, 3
    ret
.neutral:
    xor eax, eax
    ret

; ============================================================================
; ttf_shape_bidi(rdi=src_utf8, rsi=src_len, rdx=out_codepoints_u32, ecx=max_cps)
; -> eax = num_cps
; Pure-ASM Unicode BiDi + Arabic Contextual Shaper:
; - Fast path when all bytes < 0xD6 (ASCII/Latin/European: decode only, 0 BiDi)
; - Arabic contextual joining (U+0621..U+064A -> Presentation Forms-B;
;   Persian PEH/TCHEH/JEH/KEHEH/GAF/FARSI YEH -> Presentation Forms-A)
; - ZWNJ (U+200C) breaks joining and is removed; Persian digits stay LTR
; - 4 Lam+Alef ligatures (U+0644 + U+0622/0623/0625/0627 -> U+FEF5..U+FEFC)
; - Visual reversal of contiguous RTL runs (Arabic/Hebrew + sandwiched neutrals)
; ============================================================================
ttf_shape_bidi:
    test rdi, rdi
    jz .ret_zero_fast
    test rsi, rsi
    jle .ret_zero_fast
    test rdx, rdx
    jz .ret_zero_fast
    test ecx, ecx
    jle .ret_zero_fast

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; 6 pushes + ret = 56; + 24 = 80 (16-byte aligned)

    mov r12, rdi                ; src_utf8
    mov r13, rsi                ; src_len
    mov r14, rdx                ; out_cps
    mov r15d, ecx               ; max_cps

    ; Fast scan for any byte >= 0xD6
    call _ttf_has_bidi_bytes
    mov [rsp], eax              ; [rsp] = has_bidi

    ; Pass 1: Decode UTF-8 codepoints into out_cps[0..n-1]
    xor ebp, ebp                ; n = 0
.dec_loop:
    test r13, r13
    jle .dec_done
    cmp ebp, r15d
    jge .dec_done
    mov rdi, r12
    mov rsi, r13
    call utf8_decode_next       ; eax = cp, edx = consumed
    test edx, edx
    jle .dec_done
    mov [r14 + rbp * 4], eax
    inc ebp
    add r12, rdx
    sub r13, rdx
    jmp .dec_loop

.dec_done:
    cmp dword [rsp], 0
    je .done                    ; pure ASCII/Latin fast exit!
    test ebp, ebp
    jle .done

    ; Pass 2: Arabic contextual joining + Lam+Alef ligatures (in-place)
    xor r12d, r12d              ; read_i = 0
    xor r13d, r13d              ; write_i = 0
    xor ebx, ebx                ; prev_joins_left = 0

.ar_loop:
    cmp r12d, ebp
    jge .ar_done
    mov eax, [r14 + r12 * 4]    ; cp

    ; ZWNJ (U+200C): ends joining and is not drawn
    cmp eax, 0x200C
    jne .ar_chk_trans
    xor ebx, ebx
    inc r12d
    jmp .ar_loop

.ar_chk_trans:
    ; Transparent diacritics (U+064B..U+065F, U+0670) preserve prev_joins_left
    cmp eax, 0x064B
    jb .ar_chk_lam
    cmp eax, 0x065F
    jbe .ar_trans
    cmp eax, 0x0670
    jne .ar_chk_lam
.ar_trans:
    mov [r14 + r13 * 4], eax
    inc r13d
    inc r12d
    jmp .ar_loop

.ar_chk_lam:
    ; Check Lam (U+0644) + Alef (0x0622/0623/0625/0627) ligatures
    cmp eax, 0x0644
    jne .ar_chk_range
    lea edx, [r12d + 1]
    cmp edx, ebp
    jge .ar_chk_range
    mov ecx, [r14 + rdx * 4]
    mov r8d, 0xFEF5             ; Lam + Alef Madda
    cmp ecx, 0x0622
    je .ar_lig
    mov r8d, 0xFEF7             ; Lam + Alef Hamza Above
    cmp ecx, 0x0623
    je .ar_lig
    mov r8d, 0xFEF9             ; Lam + Alef Hamza Below
    cmp ecx, 0x0625
    je .ar_lig
    mov r8d, 0xFEFB             ; Lam + Alef
    cmp ecx, 0x0627
    jne .ar_chk_range
.ar_lig:
    test ebx, ebx
    jz .ar_lig_iso
    inc r8d                     ; final form (FEF6/FEF8/FEFA/FEFC)
.ar_lig_iso:
    mov [r14 + r13 * 4], r8d
    inc r13d
    xor ebx, ebx                ; Lam+Alef ends in Alef -> does not join left
    add r12d, 2
    jmp .ar_loop

.ar_chk_range:
    cmp eax, 0x0621
    jb .ar_chk_persian
    cmp eax, 0x064A
    ja .ar_chk_persian

    ; Lookup Presentation Forms-B entry for (cp - 0x0621)
    mov ecx, eax
    sub ecx, 0x0621
    lea r8, [rel ttf_arabic_forms]
    lea r8, [r8 + rcx * 8]
    jmp .ar_have_entry

.ar_chk_persian:
    ; Persian letters: PEH, TCHEH, JEH, KEHEH, GAF, FARSI YEH
    mov edi, eax
    call _ttf_persian_index
    test eax, eax
    jns .ar_persian_hit
    mov eax, edi
    jmp .ar_passthrough
.ar_persian_hit:
    lea r8, [rel ttf_persian_forms]
    lea r8, [r8 + rax * 8]

.ar_have_entry:
    movzx r9d, word [r8]        ; isolated
    test r9d, r9d
    jz .ar_passthrough          ; unused slot 0x063B..0x063F

    movzx r10d, word [r8 + 2]   ; final (non-zero => can join right)
    movzx r11d, word [r8 + 4]   ; initial (non-zero => can join left)
    movzx r15d, word [r8 + 6]   ; medial

    ; Look ahead past transparent marks for next char joining class
    xor edx, edx                ; next_joins_right = 0
    lea ecx, [r12d + 1]
.ar_lookahead:
    cmp ecx, ebp
    jge .ar_choose
    mov edi, [r14 + rcx * 4]
    call _ttf_ar_join_class     ; preserves r8..r11, r12..r15, rcx, rdx, rbx
    cmp eax, 3                  ; transparent mark?
    je .ar_la_next
    cmp eax, 1                  ; right-joining or dual-joining?
    jb .ar_choose
    mov edx, 1                  ; next_joins_right = 1
    jmp .ar_choose
.ar_la_next:
    inc ecx
    jmp .ar_lookahead

.ar_choose:
    ; jr = (ebx != 0) && (r10d != 0)
    ; jl = (edx != 0) && (r11d != 0)
    xor ecx, ecx                ; bit0 = jr, bit1 = jl
    test ebx, ebx
    jz .ar_no_jr
    test r10d, r10d
    jz .ar_no_jr
    or ecx, 1
.ar_no_jr:
    test edx, edx
    jz .ar_no_jl
    test r11d, r11d
    jz .ar_no_jl
    or ecx, 2
.ar_no_jl:
    mov eax, r9d                ; default: isolated
    cmp ecx, 3
    je .ar_use_med
    cmp ecx, 1
    je .ar_use_fin
    cmp ecx, 2
    je .ar_use_ini
    jmp .ar_emit
.ar_use_med:
    mov eax, r15d
    jmp .ar_emit
.ar_use_fin:
    mov eax, r10d
    jmp .ar_emit
.ar_use_ini:
    mov eax, r11d
.ar_emit:
    mov [r14 + r13 * 4], eax
    inc r13d
    ; Update prev_joins_left = (initial != 0)
    xor ebx, ebx
    test r11d, r11d
    setnz bl
    inc r12d
    jmp .ar_loop

.ar_passthrough:
    mov [r14 + r13 * 4], eax
    inc r13d
    xor ebx, ebx
    inc r12d
    jmp .ar_loop

.ar_done:
    mov ebp, r13d               ; updated codepoint count

    cmp byte [rel g_ttf_base_rtl], 0
    jne .base_rtl

    ; Pass 3: Visual reversal of contiguous RTL runs
    xor r12d, r12d              ; i = 0
.bidi_loop:
    cmp r12d, ebp
    jge .done
    mov edi, [r14 + r12 * 4]
    call _ttf_is_rtl
    test eax, eax
    jz .bidi_next

    ; Extend RTL run [r12d .. r13d] bridging neutrals followed by another RTL char
    mov r13d, r12d              ; run_end = run_start
    lea ebx, [r12d + 1]         ; j = run_start + 1
.bidi_ext:
    cmp ebx, ebp
    jge .bidi_rev
    mov edi, [r14 + rbx * 4]
    call _ttf_is_rtl
    test eax, eax
    jz .bidi_chk_neut
    mov r13d, ebx               ; extend run_end to this RTL char
    inc ebx
    jmp .bidi_ext
.bidi_chk_neut:
    mov edi, [r14 + rbx * 4]
    call _ttf_is_bidi_neutral
    test eax, eax
    jz .bidi_rev                ; LTR char terminates RTL run
    inc ebx
    jmp .bidi_ext

.bidi_rev:
    ; Reverse out_cps[r12d .. r13d] in-place and mirror paired brackets
    mov ecx, r12d               ; lo
    mov edx, r13d               ; hi
.rev_lp:
    cmp ecx, edx
    jge .rev_mid
    mov edi, [r14 + rcx * 4]
    call _ttf_mirror_bracket
    mov r8d, eax
    mov edi, [r14 + rdx * 4]
    call _ttf_mirror_bracket
    mov [r14 + rcx * 4], eax
    mov [r14 + rdx * 4], r8d
    inc ecx
    dec edx
    jmp .rev_lp
.rev_mid:
    cmp ecx, edx
    jne .rev_done
    mov edi, [r14 + rcx * 4]
    call _ttf_mirror_bracket
    mov [r14 + rcx * 4], eax
.rev_done:
    ; Numbers stay left-to-right: reverse each run of U+06F0..U+06F9 back
    mov ecx, r12d
.dg_scan:
    cmp ecx, r13d
    jg .dg_done
    mov eax, [r14 + rcx * 4]
    sub eax, 0x06F0
    cmp eax, 9
    ja .dg_next
    mov edx, ecx                ; start of the digit run
.dg_ext:
    lea r9d, [rcx + 1]
    cmp r9d, r13d
    jg .dg_rev
    mov eax, [r14 + r9 * 4]
    sub eax, 0x06F0
    cmp eax, 9
    ja .dg_rev
    mov ecx, r9d
    jmp .dg_ext
.dg_rev:
    mov r8d, ecx                ; end
    mov r10d, edx               ; start
.dg_swap:
    cmp r10d, r8d
    jge .dg_next
    mov eax, [r14 + r10 * 4]
    mov r11d, [r14 + r8 * 4]
    mov [r14 + r10 * 4], r11d
    mov [r14 + r8 * 4], eax
    inc r10d
    dec r8d
    jmp .dg_swap
.dg_next:
    inc ecx
    jmp .dg_scan
.dg_done:
    lea r12d, [r13d + 1]
    jmp .bidi_loop

.bidi_next:
    inc r12d
    jmp .bidi_loop

    ; Pass 3 for an RTL base direction (UAX #9, paragraph level 1).
    ; Step 1, in logical order: reverse each LTR run (letters, numbers) in place.
    ;   A run starts at a letter (class L) or a number (class D). Next chars join it when
    ;   they touch it, or when only neutrals lie between and the run so far ends in L
    ;   (rules W7, N1). A number that follows only numbers joins over one "," "." ":" "/"
    ;   (rule W4). An RTL char ends the run. Neutrals next to RTL text keep the base direction.
    ; Step 2: reverse the whole text. Chars of a run are reversed twice, so they keep
    ;   their reading order and only the run moves.
.base_rtl:
    test ebp, ebp
    jle .done
    xor r12d, r12d              ; i = 0
.br_scan:
    cmp r12d, ebp
    jge .br_flip
    mov edi, [r14 + r12 * 4]
    call _ttf_bidi_class
    cmp eax, 1
    je .br_start_l
    cmp eax, 2
    je .br_start_d
    inc r12d
    jmp .br_scan
.br_start_l:
    mov r9d, 1                  ; state: run so far ends in L
    jmp .br_run
.br_start_d:
    xor r9d, r9d                ; state: run so far is only numbers
.br_run:
    mov r13d, r12d              ; run_end = run_start
    lea ebx, [r12d + 1]         ; j
.br_ext:
    cmp ebx, ebp
    jge .br_rev
    mov edi, [r14 + rbx * 4]
    call _ttf_bidi_class
    test eax, eax
    jz .br_gap                  ; neutral: look further
    cmp eax, 3
    je .br_rev                  ; RTL char ends the run
    lea ecx, [r13d + 1]
    cmp ebx, ecx
    je .br_merge                ; touches the run
    test r9d, r9d
    jnz .br_merge               ; L, neutrals, then L or number
    cmp eax, 2
    jne .br_rev
    lea ecx, [r13d + 2]
    cmp ebx, ecx
    jne .br_rev
    mov edi, [r14 + r13 * 4 + 4]    ; the one neutral between two numbers
    cmp edi, ','
    je .br_merge
    cmp edi, '.'
    je .br_merge
    cmp edi, ':'
    je .br_merge
    cmp edi, '/'
    jne .br_rev
.br_merge:
    cmp eax, 1
    jne .br_m2
    mov r9d, 1                  ; an L char makes the run end in L
.br_m2:
    mov r13d, ebx
    inc ebx
    jmp .br_ext
.br_gap:
    inc ebx
    jmp .br_ext
.br_rev:
    mov rsi, r14
    mov ecx, r12d
    mov edx, r13d
    call _ttf_rev_range
    lea r12d, [r13d + 1]
    jmp .br_scan
.br_flip:
    mov rsi, r14
    xor ecx, ecx
    lea edx, [rbp - 1]
    call _ttf_rev_range
    jmp .done

.done:
    mov eax, ebp
    add rsp, 24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

.ret_zero_fast:
    xor eax, eax
    ret

; ============================================================================
; ttf_measure_char(edi=codepoint, esi=px_size) -> eax (advance width in px)
; ============================================================================
ttf_measure_char:
    cmp dword [rel g_ttf_active], 0
    je .inactive
    push rbx
    mov ebx, edi
    mov edi, esi
    call _ttf_clamp_px
    mov esi, eax
    mov edi, ebx
    call _ttf_get_glyph_slot
    mov eax, [rax + TSLOT_ADV]
    pop rbx
    ret
.inactive:
    mov eax, 8
    ret

; ============================================================================
; ttf_measure_text(rdi=str, esi=len, edx=px_size) -> eax (total width in px)
; Fast path when all bytes < 0xD6; shapes BiDi/Arabic when bytes >= 0xD6.
; ============================================================================
ttf_measure_text:
    xor eax, eax
    test rdi, rdi
    jz .ret_now
    test esi, esi
    jle .ret_now
    cmp dword [rel g_ttf_active], 0
    je .ret_now

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                ; str
    mov r13d, esi               ; rem_len
    mov edi, edx
    call _ttf_clamp_px
    mov r14d, eax               ; px_size
    xor ebx, ebx                ; total_w = 0

    ; Fast scan: if all bytes < 0xD6, skip BiDi completely
    mov rdi, r12
    movsxd rsi, r13d
    call _ttf_has_bidi_bytes
    test eax, eax
    jnz .bidi_measure

.loop:
    test r13d, r13d
    jle .done
    mov rdi, r12
    movsxd rsi, r13d
    call utf8_decode_next       ; eax = codepoint, edx = consumed
    test edx, edx
    jle .done
    add r12, rdx
    sub r13d, edx
    mov edi, eax
    mov esi, r14d
    call _ttf_get_glyph_slot
    add ebx, [rax + TSLOT_ADV]
    jmp .loop

.bidi_measure:
    sub rsp, 2056               ; 512 u32 cps (2048 B) + 8 align (6 pushes + 2056 = 2112, 16-aligned!)
    mov rdi, r12
    movsxd rsi, r13d
    mov rdx, rsp
    mov ecx, 512
    call ttf_shape_bidi         ; eax = num_cps
    mov r15d, eax
    xor r13d, r13d              ; i = 0
.bm_loop:
    cmp r13d, r15d
    jge .bm_done
    mov edi, [rsp + r13 * 4]
    mov esi, r14d
    call _ttf_get_glyph_slot
    add ebx, [rax + TSLOT_ADV]
    inc r13d
    jmp .bm_loop
.bm_done:
    add rsp, 2056

.done:
    mov eax, ebx
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_now:
    ret

; ============================================================================
; ttf_draw_char(rdi=fb, esi=x, edx=y, ecx=codepoint, r8d=px_size, r9d=color) -> eax (adv)
; Alpha-blends cached 8-bit AA glyph bitmap into fb at baseline (y + ascent_px).
; Honors active clip rect (ttf_set_clip) and semi-transparent ARGB color alpha.
; ============================================================================
ttf_draw_char:
    cmp dword [rel g_ttf_active], 0
    je .ret_zero
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_zero

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; 6 pushes + ret = 56; + 72 = 128 (16-byte aligned!)

    ; Stack layout:
    ; [rsp + 0]  = fb_ptr
    ; [rsp + 8]  = draw_x (i32)
    ; [rsp + 12] = draw_y (i32)
    ; [rsp + 16] = color (u32)
    ; [rsp + 20] = eff_x0 (i32)
    ; [rsp + 24] = eff_y0 (i32)
    ; [rsp + 28] = eff_x1 (i32)
    ; [rsp + 32] = eff_y1 (i32)
    ; [rsp + 36] = dst_x0 (i32)
    ; [rsp + 40] = dst_y0 (i32)
    ; [rsp + 44] = adv_px (i32)
    ; [rsp + 48] = col_alpha (u32: 1..255)
    ; [rsp + 52] = fg_opaque (u32)
    mov [rsp + 0], rdi
    mov [rsp + 8], esi
    mov [rsp + 12], edx
    mov [rsp + 16], r9d

    mov edi, r8d
    call _ttf_clamp_px
    mov r12d, eax               ; px_size

    ; Fetch (or rasterize) glyph slot
    mov edi, ecx                ; codepoint
    mov esi, r12d               ; px_size
    call _ttf_get_glyph_slot
    mov rbx, rax                ; slot_ptr

    mov eax, [rbx + TSLOT_ADV]
    mov [rsp + 44], eax         ; saved adv_px

    ; Check color alpha (if color == 0x00000000 transparent, skip drawing)
    mov eax, [rsp + 16]
    test eax, eax
    jz .done
    mov ecx, eax
    shr ecx, 24                 ; alpha byte
    test ecx, ecx
    jnz .have_alpha
    mov ecx, 255                ; defensive: non-zero 0x00RRGGBB treated as opaque
.have_alpha:
    mov [rsp + 48], ecx         ; col_alpha (1..255)
    or eax, 0xFF000000
    mov [rsp + 52], eax         ; fg_opaque

    mov r13d, [rbx + TSLOT_W]
    mov r14d, [rbx + TSLOT_H]
    test r13d, r13d
    jle .done
    test r14d, r14d
    jle .done

    ; dst_y0 = draw_y + slot->ascent_px + yoff
    mov eax, [rbx + TSLOT_ASCENT]
    add eax, [rsp + 12]
    add eax, [rbx + TSLOT_YOFF]
    mov [rsp + 40], eax         ; dst_y0

    ; dst_x0 = draw_x + xoff
    mov eax, [rsp + 8]
    add eax, [rbx + TSLOT_XOFF]
    mov [rsp + 36], eax         ; dst_x0

    ; Compute effective clip rect clamped to [0..FB_WIDTH, 0..FB_HEIGHT]
    mov r12, [rsp + 0]          ; fb_ptr
    xor eax, eax                ; eff_x0 = 0
    xor edx, edx                ; eff_y0 = 0
    mov r10d, [r12 + FB_WIDTH]  ; eff_x1 = FB_WIDTH
    mov r11d, [r12 + FB_HEIGHT] ; eff_y1 = FB_HEIGHT
    cmp dword [rel g_ttf_clip_active], 0
    je .clip_ready
    mov ecx, [rel g_ttf_clip_x0]
    cmp ecx, eax
    cmovg eax, ecx
    mov ecx, [rel g_ttf_clip_y0]
    cmp ecx, edx
    cmovg edx, ecx
    mov ecx, [rel g_ttf_clip_x1]
    cmp ecx, r10d
    cmovl r10d, ecx
    mov ecx, [rel g_ttf_clip_y1]
    cmp ecx, r11d
    cmovl r11d, ecx
.clip_ready:
    cmp eax, r10d
    jge .done
    cmp edx, r11d
    jge .done
    mov [rsp + 20], eax         ; eff_x0
    mov [rsp + 24], edx         ; eff_y0
    mov [rsp + 28], r10d        ; eff_x1
    mov [rsp + 32], r11d        ; eff_y1

    ; Quick visibility reject against effective clip rect
    mov ecx, [rsp + 36]
    cmp ecx, r10d
    jge .done
    add ecx, r13d
    cmp ecx, eax
    jle .done
    mov ecx, [rsp + 40]
    cmp ecx, r11d
    jge .done
    add ecx, r14d
    cmp ecx, edx
    jle .done

    ; Preload SSE2 8-bit alpha-blend constants
    mov eax, [rsp + 52]         ; fg_opaque
    pxor xmm6, xmm6
    movd xmm5, eax
    punpcklbw xmm5, xmm6        ; [fgB, fgG, fgR, fgA]
    mov eax, 127
    movd xmm7, eax
    pshuflw xmm7, xmm7, 0       ; [127, 127, 127, 127]
    mov eax, 255
    movd xmm8, eax
    pshuflw xmm8, xmm8, 0       ; [255, 255, 255, 255]
    mov eax, 1
    movd xmm9, eax
    pshuflw xmm9, xmm9, 0       ; [1, 1, 1, 1]

    lea r15, [rbx + TSLOT_BITMAP] ; src_row
    mov r8, [r12 + FB_PIXELS]
    movsxd r9, dword [r12 + FB_STRIDE]
    mov r10d, [rsp + 20]        ; eff_x0
    mov r11d, [rsp + 28]        ; eff_x1
    mov r12d, [rsp + 48]        ; col_alpha (1..255)
    mov ebx, [rsp + 52]         ; fg_opaque

    xor ecx, ecx                ; by = 0..h-1
.by_loop:
    cmp ecx, r14d
    jge .done
    mov edx, [rsp + 40]         ; dst_y0
    add edx, ecx                ; py = dst_y0 + by
    cmp edx, [rsp + 24]         ; py < eff_y0?
    jl .by_next
    cmp edx, [rsp + 32]         ; py >= eff_y1?
    jge .done

    movsxd rax, edx
    imul rax, r9
    add rax, r8                 ; dst_row = fb_pixels + py * stride

    xor esi, esi                ; bx = 0..w-1
.bx_loop:
    cmp esi, r13d
    jge .by_next
    movzx edi, byte [r15 + rsi] ; glyph alpha (0..255)
    test edi, edi
    jz .bx_next

    mov edx, [rsp + 36]         ; dst_x0
    add edx, esi                ; px = dst_x0 + bx
    cmp edx, r10d               ; px < eff_x0?
    jl .bx_next
    cmp edx, r11d               ; px >= eff_x1?
    jge .by_next

    cmp r12d, 255
    je .alpha_ready
    imul edi, r12d
    add edi, 128
    shr edi, 8
    test edi, edi
    jz .bx_next
.alpha_ready:
    cmp edi, 255
    je .px_opaque

    ; Exact 8-bit alpha blend: (fg*a + bg*(255-a) + 127) / 255
    movd xmm0, [rax + rdx * 4]
    punpcklbw xmm0, xmm6        ; bg
    movd xmm1, edi
    pshuflw xmm1, xmm1, 0       ; a
    movdqa xmm2, xmm8
    psubw xmm2, xmm1            ; 255 - a
    pmullw xmm0, xmm2           ; bg * (255 - a)
    pmullw xmm1, xmm5           ; fg * a
    paddw xmm0, xmm1
    paddw xmm0, xmm7            ; + 127
    movdqa xmm3, xmm0
    psrlw xmm3, 8
    paddw xmm0, xmm3
    paddw xmm0, xmm9            ; + 1
    psrlw xmm0, 8
    packuswb xmm0, xmm6
    movd edi, xmm0
    or edi, 0xFF000000
    mov [rax + rdx * 4], edi
    jmp .bx_next

.px_opaque:
    mov [rax + rdx * 4], ebx

.bx_next:
    inc esi
    jmp .bx_loop

.by_next:
    add r15, r13
    inc ecx
    jmp .by_loop

.done:
    mov eax, [rsp + 44]         ; adv_px
    add rsp, 72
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

; ============================================================================
; ttf_draw_text(rdi=fb, esi=x, edx=y, rcx=str, r8=len, r9d=px_size,
;               [rsp+8]=color) -> eax (total_adv_px)
; Draws UTF-8 text with TrueType; fast path when bytes < 0xD6, full BiDi +
; Arabic contextual shaping when bytes >= 0xD6.
; ============================================================================
ttf_draw_text:
    mov eax, [rsp + 8]          ; color (before pushes)
    test rcx, rcx
    jz .ret_zero
    test r8, r8
    jle .ret_zero
    cmp dword [rel g_ttf_active], 0
    je .ret_zero
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_zero

    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; 6 pushes + ret = 56; + 40 = 96 (16-byte aligned!)

    mov [rsp + 0], rdi          ; fb
    mov [rsp + 8], esi          ; cur_x
    mov [rsp + 12], edx         ; y
    mov [rsp + 16], r9d         ; px_size
    mov [rsp + 20], eax         ; color
    mov r12, rcx                ; str
    mov r13, r8                 ; len
    xor ebx, ebx                ; total_adv = 0

    mov rdi, r12
    mov rsi, r13
    call _ttf_has_bidi_bytes
    test eax, eax
    jnz .bidi_draw

.ascii_loop:
    test r13, r13
    jle .done
    mov rdi, r12
    mov rsi, r13
    call utf8_decode_next
    test edx, edx
    jle .done
    add r12, rdx
    sub r13, rdx
    mov rdi, [rsp + 0]
    mov esi, [rsp + 8]
    mov edx, [rsp + 12]
    mov ecx, eax
    mov r8d, [rsp + 16]
    mov r9d, [rsp + 20]
    call ttf_draw_char
    add [rsp + 8], eax
    add ebx, eax
    jmp .ascii_loop

.bidi_draw:
    sub rsp, 2048               ; 512 u32 codepoints (keeps 16-byte alignment!)
    mov rdi, r12
    mov rsi, r13
    mov rdx, rsp
    mov ecx, 512
    call ttf_shape_bidi         ; eax = num_cps
    mov r14d, eax
    xor r15d, r15d              ; i = 0
.bd_loop:
    cmp r15d, r14d
    jge .bd_done
    mov rdi, [rsp + 2048 + 0]
    mov esi, [rsp + 2048 + 8]
    mov edx, [rsp + 2048 + 12]
    mov ecx, [rsp + r15 * 4]
    mov r8d, [rsp + 2048 + 16]
    mov r9d, [rsp + 2048 + 20]
    call ttf_draw_char
    add [rsp + 2048 + 8], eax
    add ebx, eax
    inc r15d
    jmp .bd_loop
.bd_done:
    add rsp, 2048

.done:
    mov eax, ebx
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

; ============================================================================
; Installed (system) fonts by family name
;
; ttf_sys_family looks a CSS family name up in an index of the installed TrueType (glyf)
; fonts and loads the regular and the bold face into free web slots, so that an installed
; font works like a web font whose source is a local file. The index is built on the first
; lookup: /usr/share/fonts, $HOME/.local/share/fonts and $HOME/.fonts are scanned
; recursively for .ttf/.otf files with glyf outlines; the name table gives the family names
; (nameID 1 and 16, ASCII only) and OS/2 the weight. Not covered: CFF (OTTO) fonts,
; collections (.ttc), compressed or web fonts on disk, non-ASCII family names, and the weight
; axis of variable fonts (the default instance is used).
; ============================================================================
%define TTF_SYS_IDX_MAX     16384
%define TTF_SYS_STRIDE      16              ; entry: hash, path offset, weight, flags (bit 0 italic)
%define TTF_SYS_POOL_BYTES  (1024 * 1024)   ; paths of the indexed files
%define TTF_SYS_BUF_BYTES   (65536 + 1024)  ; one name table + the table directory
%define TTF_SYS_FAM0        100             ; family id of the first installed family
%define TTF_SYS_REG         8               ; installed families loaded per page
%define TTF_SYS_NAMES       32              ; looked-up family names cached per page
%define TTF_SYS_DEPTH       10

; ttf_set_env(rdi=envp) - environment of the process (for $HOME)
ttf_set_env:
    mov [rel g_ttf_envp], rdi
    ret

; ----------------------------------------------------------------------------
; _ttf_hash_bytes(rdi=ptr, rsi=len) -> eax = hash of a family name (0 = empty)
; Same rules as css_hash_family: case-insensitive, white space collapsed, ends trimmed.
; Clobbers rcx, rdx, rdi, rsi.
; ----------------------------------------------------------------------------
_ttf_hash_bytes:
.skip:
    test rsi, rsi
    jz .empty
    movzx ecx, byte [rdi]
    cmp ecx, ' '
    je .adv
    cmp ecx, 9
    je .adv
    cmp ecx, 10
    je .adv
    cmp ecx, 13
    jne .go
.adv:
    inc rdi
    dec rsi
    jmp .skip
.go:
    mov eax, 0x811C9DC5
    xor edx, edx                ; pending space
.lp:
    test rsi, rsi
    jz .fin
    movzx ecx, byte [rdi]
    inc rdi
    dec rsi
    cmp ecx, ' '
    je .sp
    cmp ecx, 9
    je .sp
    cmp ecx, 10
    je .sp
    cmp ecx, 13
    je .sp
    test edx, edx
    jz .fold
    xor eax, ' '
    imul eax, eax, 16777619
    xor edx, edx
.fold:
    cmp ecx, 'A'
    jb .mix
    cmp ecx, 'Z'
    ja .mix
    or ecx, 0x20
.mix:
    xor eax, ecx
    imul eax, eax, 16777619
    jmp .lp
.sp:
    mov edx, 1
    jmp .lp
.fin:
    cmp eax, 0x811C9DC5
    jne .nz
.empty:
    xor eax, eax
    ret
.nz:
    test eax, eax
    jnz .ret
    mov eax, 1
.ret:
    ret

; ----------------------------------------------------------------------------
; _ttf_sys_add(edi=hash, esi=weight, edx=flags) - appends an index entry for the file whose
; path is in g_sys_path (the path is copied to the pool once per file).
; ----------------------------------------------------------------------------
_ttf_sys_add:
    mov eax, [rel g_sys_idx_n]
    cmp eax, TTF_SYS_IDX_MAX
    jae .r
    mov ecx, [rel g_sys_cur_off]
    cmp ecx, -1
    jne .have
    mov ecx, [rel g_sys_pool_n]
    mov r8d, [rel g_sys_pathlen]
    lea r9d, [rcx + r8 + 1]
    cmp r9d, TTF_SYS_POOL_BYTES
    ja .r
    mov [rel g_sys_cur_off], ecx
    mov [rel g_sys_pool_n], r9d
    push rsi
    push rdi
    mov rdi, [rel g_sys_pool_ptr]
    add rdi, rcx
    lea rsi, [rel g_sys_path]
    lea ecx, [r8 + 1]
    rep movsb
    pop rdi
    pop rsi
    mov eax, [rel g_sys_idx_n]
    mov ecx, [rel g_sys_cur_off]
.have:
    shl eax, 4
    add rax, [rel g_sys_idx_ptr]
    mov [rax], edi
    mov [rax + 4], ecx
    mov [rax + 8], esi
    mov [rax + 12], edx
    inc dword [rel g_sys_idx_n]
.r:
    ret

; ----------------------------------------------------------------------------
; _ttf_sys_index_file() - indexes the font file named by g_sys_path (NUL-terminated)
; ----------------------------------------------------------------------------
_ttf_sys_index_file:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 256                ; [0..63] OS/2, [64..191] name, [200] name off, [204] name len,
                                ; [208] OS/2 off, [212] OS/2 len, [216] has glyf, [220] record count,
                                ; [224] seen count, [228..259) seen hashes (6)
    mov r12, [rel g_sys_buf_ptr]
    test r12, r12
    jz .ret
    mov dword [rel g_sys_cur_off], -1
    mov edi, AT_FDCWD
    lea rsi, [rel g_sys_path]
    xor edx, edx
    xor ecx, ecx
    call sys_openat
    test rax, rax
    js .ret
    mov ebx, eax
    mov edi, ebx
    mov rsi, r12
    mov edx, 1024
    xor ecx, ecx
    call sys_pread64
    cmp rax, 12
    jl .close
    mov r15, rax                ; bytes of the table directory read
    mov eax, [r12]
    cmp eax, 0x00000100         ; 00 01 00 00: TrueType outlines
    je .ver
    cmp eax, 0x65757274         ; 'true'
    jne .close
.ver:
    movzx ecx, word [r12 + 4]
    rol cx, 8                   ; numTables
    lea rax, [r15 - 12]
    shr rax, 4
    cmp ecx, eax
    cmova ecx, eax
    xor eax, eax
    mov [rsp + 200], rax
    mov [rsp + 208], rax
    mov [rsp + 216], rax
    mov [rsp + 224], rax
    lea rsi, [r12 + 12]
.tl:
    test ecx, ecx
    jz .tl_done
    mov eax, [rsi]
    cmp eax, 0x656D616E         ; 'name'
    jne .t_os2
    mov edx, [rsi + 8]
    bswap edx
    mov [rsp + 200], edx
    mov edx, [rsi + 12]
    bswap edx
    mov [rsp + 204], edx
    jmp .tl_next
.t_os2:
    cmp eax, 0x322F534F         ; 'OS/2'
    jne .t_glyf
    mov edx, [rsi + 8]
    bswap edx
    mov [rsp + 208], edx
    mov edx, [rsi + 12]
    bswap edx
    mov [rsp + 212], edx
    jmp .tl_next
.t_glyf:
    cmp eax, 0x66796C67         ; 'glyf'
    jne .tl_next
    mov dword [rsp + 216], 1
.tl_next:
    add rsi, 16
    dec ecx
    jmp .tl
.tl_done:
    cmp dword [rsp + 216], 0
    je .close
    cmp dword [rsp + 212], 64
    jb .close
    cmp dword [rsp + 204], 18
    jb .close
    mov edi, ebx
    mov rsi, rsp
    mov edx, 64
    mov ecx, [rsp + 208]
    call sys_pread64
    cmp rax, 64
    jl .close
    movzx r13d, word [rsp + 4]
    rol r13w, 8                 ; usWeightClass
    movzx eax, word [rsp + 62]
    rol ax, 8                   ; fsSelection
    xor r14d, r14d
    test eax, 0x201             ; italic or oblique
    jz .upright
    mov r14d, 1
.upright:
    movzx eax, word [rsp + 6]
    rol ax, 8                   ; usWidthClass (5 = normal), kept in flags bits 8..
    shl eax, 8
    or r14d, eax
    lea eax, [r13 - 1]
    cmp eax, 999
    jbe .w_ok
    mov r13d, 400
.w_ok:
    mov edx, [rsp + 204]
    cmp edx, 65536
    jbe .nlen
    mov edx, 65536
.nlen:
    mov edi, ebx
    mov rsi, r12
    mov ecx, [rsp + 200]
    call sys_pread64
    cmp rax, 18
    jl .close
    mov [rsp + 204], eax        ; bytes of the name table read
    movzx eax, word [r12 + 2]
    rol ax, 8
    mov [rsp + 220], eax        ; record count
    movzx r8d, word [r12 + 4]
    rol r8w, 8                  ; offset of the strings
    lea r15, [r12 + 6]          ; record
.rec:
    cmp dword [rsp + 220], 0
    je .close
    dec dword [rsp + 220]
    mov rax, r15
    sub rax, r12
    add eax, 12
    cmp eax, [rsp + 204]
    ja .close
    movzx eax, word [r15 + 6]
    rol ax, 8                   ; nameID
    cmp eax, 1
    je .nid
    cmp eax, 16
    jne .rec_next
.nid:
    movzx r9d, word [r15]
    rol r9w, 8                  ; platform
    movzx r10d, word [r15 + 2]
    rol r10w, 8                 ; encoding
    movzx r11d, word [r15 + 8]
    rol r11w, 8                 ; length in bytes
    movzx eax, word [r15 + 10]
    rol ax, 8
    add eax, r8d                ; offset in the table
    lea edx, [rax + r11]
    cmp edx, [rsp + 204]
    ja .rec_next
    lea rsi, [r12 + rax]        ; string
    cmp r11d, 120
    ja .rec_next
    xor ecx, ecx
    cmp r9d, 3
    jne .mac
    cmp r10d, 1                 ; Windows, Unicode BMP: UTF-16BE
    jne .rec_next
    shr r11d, 1
.u16:
    cmp ecx, r11d
    jae .hash
    cmp byte [rsi + rcx * 2], 0
    jne .rec_next               ; not ASCII: not indexed
    mov al, [rsi + rcx * 2 + 1]
    cmp al, 0x80
    jae .rec_next
    mov [rsp + 64 + rcx], al
    inc ecx
    jmp .u16
.mac:
    cmp r9d, 1
    jne .rec_next
    test r10d, r10d             ; Macintosh, Roman: ASCII part only
    jnz .rec_next
.mcp:
    cmp ecx, r11d
    jae .hash
    mov al, [rsi + rcx]
    cmp al, 0x80
    jae .rec_next
    mov [rsp + 64 + rcx], al
    inc ecx
    jmp .mcp
.hash:
    lea rdi, [rsp + 64]
    mov esi, ecx
    push r8
    push r9
    call _ttf_hash_bytes
    pop r9
    pop r8
    test eax, eax
    jz .rec_next
    mov ecx, [rsp + 224]
    xor edx, edx
.seen:
    cmp edx, ecx
    jae .newname
    cmp [rsp + 228 + rdx * 4], eax
    je .rec_next                ; the file has this name already
    inc edx
    jmp .seen
.newname:
    cmp ecx, 6
    jae .rec_next
    mov [rsp + 228 + rcx * 4], eax
    inc dword [rsp + 224]
    mov edi, eax
    mov esi, r13d
    mov edx, r14d
    push r8
    call _ttf_sys_add
    pop r8
.rec_next:
    add r15, 12
    jmp .rec
.close:
    mov edi, ebx
    call sys_close
.ret:
    add rsp, 256
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; _ttf_sys_scan_dir(edi=depth) - indexes the font files below the directory in g_sys_path
; ----------------------------------------------------------------------------
_ttf_sys_scan_dir:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 2048
    mov r14d, edi
    mov r15d, [rel g_sys_pathlen]
    lea rsi, [rel g_sys_path]
    mov byte [rsi + r15], 0
    mov edi, AT_FDCWD
    mov edx, 0x10000            ; O_RDONLY | O_DIRECTORY
    xor ecx, ecx
    call sys_openat
    test rax, rax
    js .ret
    mov ebx, eax
.rd:
    mov edi, ebx
    mov rsi, rsp
    mov edx, 2048
    call sys_getdents64
    test rax, rax
    jle .close
    mov r12, rax
    xor r13d, r13d
.ent:
    cmp r13, r12
    jae .rd
    lea r8, [rsp + r13]
    cmp byte [r8 + 19], '.'     ; ".", ".." and hidden entries
    je .next
    lea r9, [r8 + 19]
    mov eax, r15d
    lea rdi, [rel g_sys_path]
    mov byte [rdi + rax], '/'
    inc eax
    xor ecx, ecx
.cp:
    cmp eax, 1000
    jae .restore
    mov dl, [r9 + rcx]
    mov [rdi + rax], dl
    test dl, dl
    jz .copied
    inc eax
    inc ecx
    jmp .cp
.copied:
    mov [rel g_sys_pathlen], eax
    cmp byte [r8 + 18], 4       ; DT_DIR
    jne .file
    cmp r14d, TTF_SYS_DEPTH
    jae .restore
    lea edi, [r14 + 1]
    call _ttf_sys_scan_dir
    jmp .restore
.file:
    cmp ecx, 5
    jb .restore
    mov edx, [r9 + rcx - 4]
    or edx, 0x20202020
    cmp edx, 0x6674742E         ; ".ttf"
    je .index
    cmp edx, 0x66746F2E         ; ".otf"
    jne .restore
.index:
    call _ttf_sys_index_file
.restore:
    mov [rel g_sys_pathlen], r15d
.next:
    movzx ecx, word [rsp + r13 + 16]
    add r13, rcx
    jmp .ent
.close:
    mov edi, ebx
    call sys_close
.ret:
    add rsp, 2048
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; _ttf_sys_scan_root(rdi=prefix, rsi=suffix or 0) - indexes the tree at prefix + suffix
_ttf_sys_scan_root:
    lea rdx, [rel g_sys_path]
    xor eax, eax
.p:
    mov cl, [rdi + rax]
    test cl, cl
    jz .p_done
    cmp eax, 800
    jae .r
    mov [rdx + rax], cl
    inc eax
    jmp .p
.p_done:
    test rsi, rsi
    jz .set
    xor ecx, ecx
.s:
    mov r8b, [rsi + rcx]
    test r8b, r8b
    jz .set
    mov [rdx + rax], r8b
    inc eax
    inc ecx
    jmp .s
.set:
    mov [rel g_sys_pathlen], eax
    xor edi, edi
    sub rsp, 8
    call _ttf_sys_scan_dir
    add rsp, 8
.r:
    ret

; _ttf_sys_scan_all() - builds the index once
_ttf_sys_scan_all:
    push rbx
    mov dword [rel g_sys_scanned], 1
    mov rdi, TTF_SYS_IDX_MAX * TTF_SYS_STRIDE + TTF_SYS_POOL_BYTES + TTF_SYS_BUF_BYTES
    call mem_alloc_pages
    test rax, rax
    jz .out
    mov [rel g_sys_idx_ptr], rax
    lea rdx, [rax + TTF_SYS_IDX_MAX * TTF_SYS_STRIDE]
    mov [rel g_sys_pool_ptr], rdx
    add rdx, TTF_SYS_POOL_BYTES
    mov [rel g_sys_buf_ptr], rdx
    lea rdi, [rel ttf_sys_root0]
    xor esi, esi
    call _ttf_sys_scan_root
    mov rbx, [rel g_ttf_envp]
    test rbx, rbx
    jz .out
.env:
    mov rsi, [rbx]
    test rsi, rsi
    jz .out
    add rbx, 8
    cmp dword [rsi], 0x454D4F48 ; "HOME"
    jne .env
    cmp byte [rsi + 4], '='
    jne .env
    lea rdi, [rsi + 5]
    lea rsi, [rel ttf_sys_home1]
    call _ttf_sys_scan_root
    mov rsi, [rbx - 8]
    lea rdi, [rsi + 5]
    lea rsi, [rel ttf_sys_home2]
    call _ttf_sys_scan_root
.out:
    pop rbx
    ret

; ----------------------------------------------------------------------------
; _ttf_sys_slot_load(rdi=index entry, esi=family id) -> eax = 1 if the face is loaded
; ----------------------------------------------------------------------------
_ttf_sys_slot_load:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13d, esi
    xor ebx, ebx
.f:
    cmp ebx, TTF_WEB_SLOTS
    jae .no
    lea eax, [rbx + TF_SLOT_WEB0]
    imul rax, rax, TF_STRUCT_SIZE
    lea rsi, [rel g_ttf_fonts]
    add rsi, rax
    cmp dword [rsi + TF_ACTIVE], 0
    je .got
    inc ebx
    jmp .f
.got:
    mov rdi, [rel g_sys_pool_ptr]
    mov eax, [r12 + 4]
    add rdi, rax
    call _ttf_load_file_into
    test eax, eax
    jz .no
    lea rax, [rel g_ttf_web_fam]
    mov [rax + rbx], r13b
    xor ecx, ecx
    cmp dword [r12 + 8], 600
    setae cl
    lea rax, [rel g_ttf_web_bold]
    mov [rax + rbx], cl
    lea rax, [rel g_ttf_web_rcnt]
    mov dword [rax + rbx * 4], 0
    lea rax, [rel g_ttf_web_sys]
    mov byte [rax + rbx], 1
    mov eax, 1
    jmp .r
.no:
    xor eax, eax
.r:
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; _ttf_sys_load(edi=family name hash) -> eax = family id of the installed family (0 = none)
; Loads the face nearest to weight 400 and the one nearest to 700 (upright faces only).
; ----------------------------------------------------------------------------
_ttf_sys_load:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [0] regular entry, [8] bold entry, [16] regular key, [20] bold key
    mov r12d, edi
    cmp dword [rel g_sys_scanned], 0
    jne .scanned
    call _ttf_sys_scan_all
.scanned:
    mov r13, [rel g_sys_idx_ptr]
    test r13, r13
    jz .none
    mov qword [rsp], 0
    mov qword [rsp + 8], 0
    mov dword [rsp + 16], -1
    mov dword [rsp + 20], -1
    mov ecx, [rel g_sys_idx_n]
    mov rsi, r13
.scan:
    test ecx, ecx
    jz .picked
    cmp [rsi], r12d
    jne .nx
    test dword [rsi + 12], 1
    jnz .nx                     ; italic
    mov eax, [rsi + 8]          ; weight
    movzx r9d, byte [rsi + 13]  ; width class: the nearest to normal (5) breaks ties
    sub r9d, 5
    jns .wd
    neg r9d
.wd:
    cmp r9d, 15
    jbe .wd2
    mov r9d, 15
.wd2:
    ; regular key: 400 -> 0, 500 -> 1, below 400 downwards, above 500 upwards
    cmp eax, 500
    jne .r1
    mov edx, 1
    jmp .r3
.r1:
    cmp eax, 400
    ja .r2
    mov edx, 400
    sub edx, eax
    jmp .r3
.r2:
    lea edx, [rax + 1000]
.r3:
    shl edx, 4
    or edx, r9d
    cmp edx, [rsp + 16]
    jae .bold
    mov [rsp + 16], edx
    mov [rsp], rsi
.bold:
    ; bold key: 700 and above upwards, then below 700 downwards
    cmp eax, 700
    jb .b1
    lea edx, [rax - 700]
    jmp .b2
.b1:
    mov edx, 1700
    sub edx, eax
.b2:
    shl edx, 4
    or edx, r9d
    cmp edx, [rsp + 20]
    jae .nx
    mov [rsp + 20], edx
    mov [rsp + 8], rsi
.nx:
    add rsi, TTF_SYS_STRIDE
    dec ecx
    jmp .scan
.picked:
    mov r14, [rsp]
    test r14, r14
    jz .none
    ; the same file already loaded under another name: reuse its family id
    mov ecx, [rel g_sys_reg_n]
    xor edx, edx
.reg:
    cmp edx, ecx
    jae .newfam
    lea rax, [rel g_sys_reg_off]
    mov eax, [rax + rdx * 4]
    cmp eax, [r14 + 4]
    je .reuse
    inc edx
    jmp .reg
.reuse:
    lea eax, [rdx + TTF_SYS_FAM0]
    jmp .out
.newfam:
    cmp ecx, TTF_SYS_REG
    jae .none
    lea r15d, [rcx + TTF_SYS_FAM0]
    mov rdi, r14
    mov esi, r15d
    call _ttf_sys_slot_load
    test eax, eax
    jz .none
    mov ecx, [rel g_sys_reg_n]
    lea rax, [rel g_sys_reg_off]
    mov edx, [r14 + 4]
    mov [rax + rcx * 4], edx
    inc dword [rel g_sys_reg_n]
    ; the bold face, if the family has a distinct one
    mov rdi, [rsp + 8]
    test rdi, rdi
    jz .done_fam
    cmp rdi, r14
    je .done_fam
    cmp dword [rdi + 8], 600
    jb .done_fam
    mov eax, [rdi + 4]
    cmp eax, [r14 + 4]
    je .done_fam
    mov esi, r15d
    call _ttf_sys_slot_load
.done_fam:
    mov eax, r15d
    jmp .out
.none:
    xor eax, eax
.out:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; _ttf_alias_find(edi=name hash) -> rax = candidate list of the alias group (0 = none),
; edx = 1 if the key is a generic family keyword
; ----------------------------------------------------------------------------
_ttf_alias_find:
    push rbx
    push r12
    push r13
    mov r12d, edi
    lea rbx, [rel ttf_alias_tab]
.grp:
    cmp byte [rbx], 0
    je .none
    xor r13d, r13d
    cmp byte [rbx], '*'
    jne .key
    mov r13d, 1
    inc rbx
.key:
    mov rdi, rbx
    xor esi, esi
.kl:
    cmp byte [rbx], 0
    je .kdone
    inc rbx
    inc esi
    jmp .kl
.kdone:
    inc rbx                     ; past the key
    call _ttf_hash_bytes
    cmp eax, r12d
    je .hit
.skip:
    cmp byte [rbx], 0
    je .skipped
.sk1:
    inc rbx
    cmp byte [rbx - 1], 0
    jne .sk1
    jmp .skip
.skipped:
    inc rbx
    jmp .grp
.hit:
    mov rax, rbx
    mov edx, r13d
    jmp .r
.none:
    xor eax, eax
    xor edx, edx
.r:
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; ttf_sys_family(rdi=name, rsi=len) -> eax = family id of the installed font (0 = none),
; edx = 1 if the name is a generic family keyword (the family list ends there)
; Loads the faces on the first use of a name. Names of one page are cached; the cache and the
; faces go away with ttf_web_reset.
; ----------------------------------------------------------------------------
ttf_sys_family:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call _ttf_hash_bytes
    test eax, eax
    jz .none
    mov r12d, eax
    mov ebx, [rel g_sys_nfam]
    xor ecx, ecx
.c:
    cmp ecx, ebx
    jae .miss
    lea rdx, [rel g_sys_fam_hash]
    cmp [rdx + rcx * 4], r12d
    je .chit
    inc ecx
    jmp .c
.chit:
    lea rdx, [rel g_sys_fam_id]
    mov eax, [rdx + rcx * 4]
    lea rdx, [rel g_sys_fam_gen]
    movzx edx, byte [rdx + rcx]
    jmp .out
.miss:
    mov edi, r12d
    call _ttf_alias_find
    mov r13, rax                ; candidate list or 0
    mov r14d, edx               ; generic keyword
    xor r15d, r15d
    test r14d, r14d
    jnz .cands
    mov edi, r12d
    call _ttf_sys_load          ; the family of that very name first
    mov r15d, eax
    test eax, eax
    jnz .store
.cands:
    test r13, r13
    jz .store
.cl:
    cmp byte [r13], 0
    je .store
    mov rdi, r13
    xor esi, esi
.cl1:
    cmp byte [r13], 0
    je .cl2
    inc r13
    inc esi
    jmp .cl1
.cl2:
    inc r13
    call _ttf_hash_bytes
    mov edi, eax
    call _ttf_sys_load
    test eax, eax
    jz .cl
    mov r15d, eax
.store:
    mov ecx, [rel g_sys_nfam]
    cmp ecx, TTF_SYS_NAMES
    jae .res
    lea rdx, [rel g_sys_fam_hash]
    mov [rdx + rcx * 4], r12d
    lea rdx, [rel g_sys_fam_id]
    mov [rdx + rcx * 4], r15d
    lea rdx, [rel g_sys_fam_gen]
    mov [rdx + rcx], r14b
    inc dword [rel g_sys_nfam]
.res:
    mov eax, r15d
    mov edx, r14d
    jmp .out
.none:
    xor eax, eax
    xor edx, edx
.out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; ttf_stack_add(rdi=family ids (bytes), esi=count) -> eax = stack id 1..15 (0 if full)
; A stack is the list of font families of one font-family value that name a loaded face; text
; with that stack id (style bits 4..7) takes each glyph from the first family that has it.
; ----------------------------------------------------------------------------
ttf_stack_add:
    cmp esi, 7
    jbe .n_ok
    mov esi, 7
.n_ok:
    xor eax, eax
    mov ecx, esi
.pk:
    test ecx, ecx
    jz .packed
    dec ecx
    shl rax, 8
    movzx edx, byte [rdi + rcx]
    or rax, rdx
    jmp .pk
.packed:
    mov ecx, [rel g_ttf_nstack]
    lea rdx, [rel g_ttf_stacks]
    xor r8d, r8d
.f:
    cmp r8d, ecx
    jae .new
    cmp [rdx + r8 * 8], rax
    je .found
    inc r8d
    jmp .f
.found:
    lea eax, [r8 + 1]
    ret
.new:
    cmp ecx, 15
    jae .full
    mov [rdx + rcx * 8], rax
    inc dword [rel g_ttf_nstack]
    lea eax, [rcx + 1]
    ret
.full:
    xor eax, eax
    ret

section .rodata
ttf_sys_root0:      db "/usr/share/fonts", 0
ttf_sys_home1:      db "/.local/share/fonts", 0
ttf_sys_home2:      db "/.fonts", 0
; Family aliases: key, candidates in order of preference, empty string ends a group. A key
; with * is a generic family keyword. Chrome on Linux maps these through fontconfig to the
; metric-compatible installed family; the candidates are found by name in the font index.
ttf_alias_tab:
    db "*sans-serif", 0, "Arimo", 0, "Liberation Sans", 0, 0
    db "*serif", 0, "Tinos", 0, "Liberation Serif", 0, 0
    db "*monospace", 0, "DejaVu Sans Mono", 0, "Liberation Mono", 0, "Cousine", 0, 0
    db "*system-ui", 0, "Noto Sans", 0, "DejaVu Sans", 0, 0
    db "arial", 0, "Arimo", 0, "Liberation Sans", 0, 0
    db "helvetica", 0, "Arimo", 0, "Liberation Sans", 0, 0
    db "times new roman", 0, "Tinos", 0, "Liberation Serif", 0, 0
    db "times", 0, "Tinos", 0, "Liberation Serif", 0, 0
    db "courier new", 0, "Cousine", 0, "Liberation Mono", 0, 0
    db "courier", 0, "Cousine", 0, "Liberation Mono", 0, 0
    db 0

section .bss
g_ttf_envp:         resq 1
g_ttf_nstack:       resd 1
g_ttf_gen:          resd 1                  ; counts ttf_web_reset: stack ids of an earlier page are stale
g_ttf_stacks:       resq 16                 ; stack id n: family ids at [n - 1], 0-terminated
g_ttf_web_sys:      resb TTF_WEB_SLOTS      ; 1 if the slot holds an installed font (mapped file)
g_sys_scanned:      resd 1
g_sys_idx_n:        resd 1
g_sys_pool_n:       resd 1
g_sys_pathlen:      resd 1
g_sys_cur_off:      resd 1
g_sys_nfam:         resd 1
g_sys_reg_n:        resd 1
g_sys_reg_off:      resd TTF_SYS_REG
g_sys_fam_hash:     resd TTF_SYS_NAMES
g_sys_fam_id:       resd TTF_SYS_NAMES
g_sys_fam_gen:      resb TTF_SYS_NAMES
g_sys_idx_ptr:      resq 1
g_sys_pool_ptr:     resq 1
g_sys_buf_ptr:      resq 1
g_sys_path:         resb 1024
section .text
