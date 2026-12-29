; src/render/woff2.asm - Pure x86-64 W3C WOFF2 Web Font Decoder
; Parses 48-byte 'wOF2' header + compact table directory (63 known tags + custom),
; decompresses single Brotli stream via brotli_decompress, reconstructs transformed
; glyf + loca tables (255UInt16, signed triplet coordinates, simple + composite
; glyphs, bounding boxes) and optional transformed hmtx tables, builds a valid
; big-endian SFNT (.ttf) buffer, and loads it via ttf_load_memory.
; Zero C, zero libc, zero external libraries. System V AMD64 ABI.

%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern brotli_decompress
extern ttf_load_memory, g_ttf_load_slot

%define WOFF2_MAGIC_LE      0x32464F77      ; 'wOF2' in little-endian memory
%define WOFF2_HDR_SIZE      48
%define WOFF2_MAX_TABLES    256
%define WOFF2_MAX_SFNT      (32 * 1024 * 1024)
%define WOFF2_MAX_POINTS    16384
%define WOFF2_MAX_CONTOURS  4096

; Directory entry layout (32 bytes each, up to 256 entries = 8192 bytes)
%define W2D_TAG             0       ; dword (4-byte ASCII tag in memory order)
%define W2D_FLAGS           4       ; dword (bit0..5=idx, bit6..7=xver, bit8=is_xform)
%define W2D_ORIG_LEN        8       ; dword
%define W2D_XFORM_LEN       12      ; dword (payload size in Brotli stream)
%define W2D_SRC_OFF         16      ; qword (offset in decompressed stream)
%define W2D_SFNT_OFF        24      ; dword (offset in output SFNT buffer)
%define W2D_SFNT_LEN        28      ; dword (final length in output SFNT buffer)
%define W2D_SIZE            32

; Scratch workspace offsets (total 512 KB + dynamic glyph arrays)
%define W2S_DIR             0                   ; 256 * 32 = 8,192 B
%define W2S_ENDPTS          8192                ; 4096 * 2 = 8,192 B
%define W2S_ONCURVE         16384               ; 16384 * 1 = 16,384 B
%define W2S_DX              32768               ; 16384 * 4 = 65,536 B (i32)
%define W2S_DY              98304               ; 16384 * 4 = 65,536 B (i32)
%define W2S_FIXED_SIZE      163840              ; 160 KB fixed scratch

section .rodata

; W3C WOFF2 Section 5 Table 1: 63 Known SFNT Table Tags (4 bytes each = 252 bytes)
woff2_known_tags:
    db "cmap", "head", "hhea", "hmtx", "maxp", "name", "OS/2", "post"
    db "cvt ", "fpgm", "glyf", "loca", "prep", "CFF ", "VORG", "EBDT"
    db "EBLC", "gasp", "hdmx", "kern", "LTSH", "PCLT", "VDMX", "vhea"
    db "vmtx", "BASE", "GDEF", "GPOS", "GSUB", "EBSC", "JSTF", "MATH"
    db "CBDT", "CBLC", "COLR", "CPAL", "SVG ", "sbix", "acnt", "avar"
    db "bdat", "bloc", "bsln", "cvar", "fdsc", "feat", "fmtx", "fvar"
    db "gvar", "hsty", "just", "lcar", "mort", "morx", "opbd", "prop"
    db "trak", "Zapf", "Silf", "Glat", "Gloc", "Feat", "Sill"

section .bss
align 8
g_woff2_active_buf: resq 16              ; one persistent SFNT buffer per font slot
g_woff2_active_cap: resq 16

section .text

global woff2_load

; ----------------------------------------------------------------------------
; Internal: w2_read_u128(rdi=cur_ptr_ptr, rsi=end_ptr, rdx=val_out) -> rax (0 ok, -1 err)
; W3C WOFF2 Section 2.5.2 UIntBase128 decoder.
; ----------------------------------------------------------------------------
w2_read_u128:
    mov r8, [rdi]                   ; p
    xor eax, eax                    ; accum = 0
    xor ecx, ecx                    ; byte count 0..4
.lp:
    cmp r8, rsi
    jae .err
    movzx r9d, byte [r8]
    inc r8
    ; Leading 0x80 is invalid
    test ecx, ecx
    jnz .chk_ovf
    cmp r9d, 0x80
    je .err
.chk_ovf:
    ; If top 7 bits of accum are non-zero, shifting left by 7 overflows u32
    test eax, 0xFE000000
    jnz .err
    shl eax, 7
    mov r10d, r9d
    and r10d, 0x7F
    or eax, r10d
    test r9d, 0x80
    jz .ok
    inc ecx
    cmp ecx, 5
    jb .lp
.err:
    mov rax, -1
    ret
.ok:
    mov [rdi], r8
    mov [rdx], eax
    xor eax, eax
    ret

; ----------------------------------------------------------------------------
; Internal: w2_read_255u16(rdi=cur_ptr_ptr, rsi=end_ptr, rdx=val_out) -> rax (0 ok, -1 err)
; W3C WOFF2 Section 2.5.1 255UInt16 decoder.
; ----------------------------------------------------------------------------
w2_read_255u16:
    mov r8, [rdi]
    cmp r8, rsi
    jae .err
    movzx eax, byte [r8]
    inc r8
    cmp eax, 253
    je .word_code
    cmp eax, 255
    je .one_more_1
    cmp eax, 254
    je .one_more_2
    mov [rdi], r8
    mov [rdx], eax
    xor eax, eax
    ret
.word_code:
    lea r9, [r8 + 2]
    cmp r9, rsi
    ja .err
    movzx eax, word [r8]
    rol ax, 8
    mov [rdi], r9
    mov [rdx], eax
    xor eax, eax
    ret
.one_more_1:
    cmp r8, rsi
    jae .err
    movzx eax, byte [r8]
    inc r8
    add eax, 253
    mov [rdi], r8
    mov [rdx], eax
    xor eax, eax
    ret
.one_more_2:
    cmp r8, rsi
    jae .err
    movzx eax, byte [r8]
    inc r8
    add eax, 506
    mov [rdi], r8
    mov [rdx], eax
    xor eax, eax
    ret
.err:
    mov rax, -1
    ret

; ============================================================================
; woff2_load(rdi=data_ptr, rsi=data_len) -> rax = 1 ok, 0 err
; ============================================================================
; Stack frame locals (rbp-relative; rbx..r15 saved at [rbp-8..rbp-40]):
%define W2_DATA_PTR         48      ; qword
%define W2_DATA_LEN         56      ; qword
%define W2_DECOMP_PTR       64      ; qword
%define W2_DECOMP_LEN       72      ; qword
%define W2_DECOMP_CAP       80      ; qword
%define W2_SFNT_PTR         88      ; qword
%define W2_SFNT_CAP         96      ; qword
%define W2_SFNT_POS         104     ; qword
%define W2_SCRATCH          112     ; qword
%define W2_SCRATCH_CAP      120     ; qword
%define W2_NUM_TABLES       124     ; dword
%define W2_FLAVOR           128     ; dword
%define W2_TOTAL_SFNT       132     ; dword
%define W2_COMP_SIZE        136     ; dword
%define W2_GLYF_IDX         140     ; dword (-1 if none)
%define W2_LOCA_IDX         144     ; dword (-1 if none)
%define W2_HMTX_IDX         148     ; dword (-1 if none)
%define W2_HEAD_IDX         152     ; dword (-1 if none)
%define W2_HHEA_IDX         156     ; dword (-1 if none)
%define W2_MAXP_IDX         160     ; dword (-1 if none)
%define W2_NUM_GLYPHS       164     ; dword
%define W2_INDEX_FMT        168     ; dword (0=short, 1=long)
%define W2_NUM_HMETRICS     172     ; dword
%define W2_LOCA_ARR         184     ; qword (u32[numGlyphs+1] inside scratch)
%define W2_XMIN_ARR         192     ; qword (i16[numGlyphs] inside scratch)
; Transformed glyf substream cursors & ends
%define W2_S_NCONTOUR       200     ; qword
%define W2_E_NCONTOUR       208     ; qword
%define W2_S_NPOINTS        216     ; qword
%define W2_E_NPOINTS        224     ; qword
%define W2_S_FLAG           232     ; qword
%define W2_E_FLAG           240     ; qword
%define W2_S_GLYPH          248     ; qword
%define W2_E_GLYPH          256     ; qword
%define W2_S_COMP           264     ; qword
%define W2_E_COMP           272     ; qword
%define W2_S_BBOX_BM        280     ; qword (bbox bitmap base)
%define W2_S_BBOX           288     ; qword (explicit bbox stream cursor)
%define W2_E_BBOX           296     ; qword
%define W2_S_INSTR          304     ; qword
%define W2_E_INSTR          312     ; qword
; Per-glyph temps
%define W2_CUR_PTR          320     ; qword
%define W2_TMP_U32          328     ; dword
%define W2_GLYF_START       336     ; qword (sfnt offset where glyf begins)
%define W2_GLYPH_IDX        344     ; dword
%define W2_NCONTOURS        348     ; dword
%define W2_TOTAL_PTS        352     ; dword
%define W2_INSTR_LEN        356     ; dword
%define W2_BBOX_XMIN        360     ; dword (signed)
%define W2_BBOX_YMIN        364     ; dword (signed)
%define W2_BBOX_XMAX        368     ; dword (signed)
%define W2_BBOX_YMAX        372     ; dword (signed)
%define W2_HAS_BBOX         376     ; dword
%define W2_COMP_HAS_INS     380     ; dword
%define W2_OPT_FLAGS        384     ; dword
%define W2_OVERLAP_BM       392     ; qword (optional v1 overlap bitmap)
%define W2_FRAME            376     ; 40 + 376 = 416 (divisible by 16)

woff2_load:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, W2_FRAME

    mov [rbp - W2_DATA_PTR], rdi
    mov [rbp - W2_DATA_LEN], rsi
    mov qword [rbp - W2_DECOMP_PTR], 0
    mov qword [rbp - W2_DECOMP_CAP], 0
    mov qword [rbp - W2_SFNT_PTR], 0
    mov qword [rbp - W2_SFNT_CAP], 0
    mov qword [rbp - W2_SCRATCH], 0
    mov qword [rbp - W2_SCRATCH_CAP], 0
    mov dword [rbp - W2_GLYF_IDX], -1
    mov dword [rbp - W2_LOCA_IDX], -1
    mov dword [rbp - W2_HMTX_IDX], -1
    mov dword [rbp - W2_HEAD_IDX], -1
    mov dword [rbp - W2_HHEA_IDX], -1
    mov dword [rbp - W2_MAXP_IDX], -1
    mov dword [rbp - W2_NUM_GLYPHS], 0
    mov dword [rbp - W2_INDEX_FMT], 0
    mov dword [rbp - W2_NUM_HMETRICS], 0

    ; 1. Validate 48-byte WOFF2 header
    test rdi, rdi
    jz .fail
    cmp rsi, WOFF2_HDR_SIZE
    jb .fail
    cmp rsi, WOFF2_MAX_SFNT
    ja .fail

    cmp dword [rdi + 0], WOFF2_MAGIC_LE
    jne .fail

    mov eax, [rdi + 4]              ; flavor (keep big-endian)
    mov [rbp - W2_FLAVOR], eax

    mov eax, [rdi + 8]
    bswap eax                       ; length
    cmp rax, rsi
    ja .fail
    cmp eax, WOFF2_HDR_SIZE
    jb .fail

    movzx eax, word [rdi + 12]
    rol ax, 8                       ; numTables
    test eax, eax
    jz .fail
    cmp eax, WOFF2_MAX_TABLES
    ja .fail
    mov [rbp - W2_NUM_TABLES], eax

    mov eax, [rdi + 16]
    bswap eax                       ; totalSfntSize
    cmp eax, WOFF2_MAX_SFNT
    ja .fail
    mov [rbp - W2_TOTAL_SFNT], eax

    mov eax, [rdi + 20]
    bswap eax                       ; totalCompressedSize
    test eax, eax
    jz .fail
    mov [rbp - W2_COMP_SIZE], eax

    ; Allocate initial scratch buffer (256 KB covers dir + points; grown if >16K glyphs)
    mov edi, 512 * 1024
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbp - W2_SCRATCH], rax
    mov qword [rbp - W2_SCRATCH_CAP], 512 * 1024

    ; 2. Parse WOFF2 Table Directory starting at offset 48
    mov rbx, [rbp - W2_DATA_PTR]
    lea rax, [rbx + WOFF2_HDR_SIZE]
    mov [rbp - W2_CUR_PTR], rax
    mov rsi, [rbp - W2_DATA_LEN]
    lea r12, [rbx + rsi]            ; data_end
    mov r13, [rbp - W2_SCRATCH]     ; dir base (W2S_DIR == 0)
    xor r14d, r14d                  ; table index i = 0
    xor r15, r15                    ; running decompressed stream offset

.dir_lp:
    cmp r14d, [rbp - W2_NUM_TABLES]
    jae .dir_done

    mov r8, [rbp - W2_CUR_PTR]
    cmp r8, r12
    jae .fail
    movzx eax, byte [r8]            ; flags byte
    inc r8
    mov [rbp - W2_CUR_PTR], r8

    mov ecx, eax
    and ecx, 0x3F                   ; tag_idx (0..63)
    mov edx, eax
    shr edx, 6                      ; xform_ver (0..3)

    cmp ecx, 63
    je .custom_tag
    lea r9, [rel woff2_known_tags]
    mov r9d, [r9 + rcx*4]           ; 4-byte ASCII tag
    jmp .got_tag
.custom_tag:
    lea r10, [r8 + 4]
    cmp r10, r12
    ja .fail
    mov r9d, [r8]
    mov [rbp - W2_CUR_PTR], r10
.got_tag:
    ; Store tag & flags in directory entry
    mov r10, r14
    shl r10, 5                      ; * W2D_SIZE (32)
    lea r10, [r13 + r10]
    mov [r10 + W2D_TAG], r9d

    ; Determine if table is transformed:
    ;   glyf/loca: transformed iff xform_ver == 0 (3 = untransformed)
    ;   all others: transformed iff xform_ver != 0 (0 = untransformed)
    xor r11d, r11d                  ; is_xform = 0
    cmp r9d, 'glyf'
    je .chk_gl_xform
    cmp r9d, 'loca'
    je .chk_gl_xform
    test edx, edx
    jz .set_dflags
    mov r11d, 0x100                 ; transformed
    jmp .set_dflags
.chk_gl_xform:
    cmp edx, 3
    je .set_dflags
    test edx, edx
    jnz .fail                       ; invalid xform_ver for glyf/loca
    mov r11d, 0x100                 ; transformed
.set_dflags:
    or eax, r11d
    mov [r10 + W2D_FLAGS], eax

    ; Record special table indices
    cmp r9d, 'glyf'
    jne .chk_t_loca
    mov [rbp - W2_GLYF_IDX], r14d
    jmp .read_lens
.chk_t_loca:
    cmp r9d, 'loca'
    jne .chk_t_hmtx
    mov [rbp - W2_LOCA_IDX], r14d
    jmp .read_lens
.chk_t_hmtx:
    cmp r9d, 'hmtx'
    jne .chk_t_head
    mov [rbp - W2_HMTX_IDX], r14d
    jmp .read_lens
.chk_t_head:
    cmp r9d, 'head'
    jne .chk_t_hhea
    mov [rbp - W2_HEAD_IDX], r14d
    jmp .read_lens
.chk_t_hhea:
    cmp r9d, 'hhea'
    jne .chk_t_maxp
    mov [rbp - W2_HHEA_IDX], r14d
    jmp .read_lens
.chk_t_maxp:
    cmp r9d, 'maxp'
    jne .read_lens
    mov [rbp - W2_MAXP_IDX], r14d

.read_lens:
    ; Read origLength (UIntBase128)
    push r10
    lea rdi, [rbp - W2_CUR_PTR]
    mov rsi, r12
    lea rdx, [rbp - W2_TMP_U32]
    call w2_read_u128
    pop r10
    test rax, rax
    js .fail
    mov eax, [rbp - W2_TMP_U32]
    mov [r10 + W2D_ORIG_LEN], eax
    mov [r10 + W2D_XFORM_LEN], eax

    ; If transformed, read transformLength (UIntBase128)
    test dword [r10 + W2D_FLAGS], 0x100
    jz .set_src_off
    push r10
    lea rdi, [rbp - W2_CUR_PTR]
    mov rsi, r12
    lea rdx, [rbp - W2_TMP_U32]
    call w2_read_u128
    pop r10
    test rax, rax
    js .fail
    mov eax, [rbp - W2_TMP_U32]
    mov [r10 + W2D_XFORM_LEN], eax

.set_src_off:
    mov [r10 + W2D_SRC_OFF], r15
    mov eax, [r10 + W2D_XFORM_LEN]
    add r15, rax                    ; advance stream offset
    inc r14d
    jmp .dir_lp

.dir_done:
    ; 3. Decompress single Brotli stream starting at W2_CUR_PTR
    mov r8, [rbp - W2_CUR_PTR]
    mov ecx, [rbp - W2_COMP_SIZE]
    lea rax, [r8 + rcx]
    cmp rax, r12
    ja .fail

    mov rdi, r8
    mov rsi, rcx
    lea rdx, [rbp - W2_DECOMP_PTR]
    lea rcx, [rbp - W2_DECOMP_LEN]
    lea r8,  [rbp - W2_DECOMP_CAP]
    call brotli_decompress
    test rax, rax
    js .fail

    ; Verify decompressed stream covers all table payloads
    cmp r15, [rbp - W2_DECOMP_LEN]
    ja .fail

    ; Extract numGlyphs from maxp and numHMetrics from hhea if present
    mov r14, [rbp - W2_DECOMP_PTR]
    mov eax, [rbp - W2_MAXP_IDX]
    test eax, eax
    js .chk_hhea_meta
    shl eax, 5
    cmp dword [r13 + rax + W2D_XFORM_LEN], 6
    jb .chk_hhea_meta
    mov r8, [r13 + rax + W2D_SRC_OFF]
    movzx ecx, word [r14 + r8 + 4]
    rol cx, 8
    mov [rbp - W2_NUM_GLYPHS], ecx

.chk_hhea_meta:
    mov eax, [rbp - W2_HHEA_IDX]
    test eax, eax
    js .alloc_sfnt
    shl eax, 5
    cmp dword [r13 + rax + W2D_XFORM_LEN], 36
    jb .alloc_sfnt
    mov r8, [r13 + rax + W2D_SRC_OFF]
    movzx ecx, word [r14 + r8 + 34]
    rol cx, 8
    mov [rbp - W2_NUM_HMETRICS], ecx

.alloc_sfnt:
    ; Allocate generous SFNT output buffer: max(totalSfntSize * 2 + 65536, 256 KB), capped 32 MB
    mov eax, [rbp - W2_TOTAL_SFNT]
    shl rax, 1
    add rax, 65536
    cmp rax, 256 * 1024
    jae .sfnt_cap_hi
    mov eax, 256 * 1024
.sfnt_cap_hi:
    cmp rax, WOFF2_MAX_SFNT
    jbe .sfnt_cap_align
    mov eax, WOFF2_MAX_SFNT
.sfnt_cap_align:
    add rax, 4095
    and rax, ~4095
    mov [rbp - W2_SFNT_CAP], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbp - W2_SFNT_PTR], rax
    mov r15, rax                    ; sfnt_buf

    ; Write 12-byte SFNT Offset Table
    mov ecx, [rbp - W2_NUM_TABLES]
    mov edi, ecx
    shl edi, 4
    add edi, 12                     ; header + directory size
    mov [rbp - W2_SFNT_POS], rdi    ; first table data offset
    push rdi
    mov rdi, r15
    mov esi, [rbp - W2_SFNT_POS]
    call mem_zero
    pop rdi

    mov eax, [rbp - W2_FLAVOR]
    mov [r15 + 0], eax              ; flavor (BE)
    mov ecx, [rbp - W2_NUM_TABLES]
    mov eax, ecx
    rol ax, 8
    mov [r15 + 4], ax               ; numTables (BE)
    bsr edx, ecx                    ; entrySelector
    mov eax, 1
    push rcx
    mov ecx, edx
    shl eax, cl
    pop rcx
    shl eax, 4                      ; searchRange
    mov r8d, ecx
    shl r8d, 4
    sub r8d, eax                    ; rangeShift
    rol ax, 8
    mov [r15 + 6], ax
    mov eax, edx
    rol ax, 8
    mov [r15 + 8], ax
    mov eax, r8d
    rol ax, 8
    mov [r15 + 10], ax

    ; 4. Copy all UNTRANSFORMED tables into SFNT buffer first
    xor r12d, r12d                  ; i = 0
.copy_plain_lp:
    cmp r12d, [rbp - W2_NUM_TABLES]
    jae .reconstruct_glyf
    mov rax, r12
    shl rax, 5
    lea rbx, [r13 + rax]            ; W2D entry
    test dword [rbx + W2D_FLAGS], 0x100
    jnz .copy_plain_next            ; skip transformed tables for now

    mov eax, [rbx + W2D_ORIG_LEN]
    mov r8, [rbp - W2_SFNT_POS]
    lea r9, [r8 + rax + 4]
    cmp r9, [rbp - W2_SFNT_CAP]
    ja .fail

    mov [rbx + W2D_SFNT_OFF], r8d
    mov [rbx + W2D_SFNT_LEN], eax

    test eax, eax
    jz .copy_plain_pad
    lea rdi, [r15 + r8]
    mov rsi, [rbp - W2_DECOMP_PTR]
    add rsi, [rbx + W2D_SRC_OFF]
    mov edx, eax
    call mem_copy
.copy_plain_pad:
    mov rax, [rbp - W2_SFNT_POS]
    mov ecx, [rbx + W2D_ORIG_LEN]
    add rax, rcx
    add rax, 3
    and rax, ~3
    mov [rbp - W2_SFNT_POS], rax
.copy_plain_next:
    inc r12d
    jmp .copy_plain_lp

    ; ========================================================================
    ; 5. Reconstruct Transformed 'glyf' and 'loca' Tables (W3C WOFF2 Section 5.1)
    ; ========================================================================
.reconstruct_glyf:
    mov eax, [rbp - W2_GLYF_IDX]
    test eax, eax
    js .reconstruct_hmtx
    shl eax, 5
    lea rbx, [r13 + rax]
    test dword [rbx + W2D_FLAGS], 0x100
    jz .reconstruct_hmtx            ; glyf was untransformed (already copied)

    mov r8, [rbp - W2_DECOMP_PTR]
    add r8, [rbx + W2D_SRC_OFF]     ; glyf xform header ptr
    mov r9d, [rbx + W2D_XFORM_LEN]
    cmp r9d, 36
    jb .fail
    lea r10, [r8 + r9]              ; glyf xform end

    ; Parse 36-byte transformed glyf header (BE)
    movzx eax, word [r8 + 0]
    rol ax, 8                       ; version (0 or 1)
    cmp eax, 1
    ja .fail
    movzx ecx, word [r8 + 2]
    rol cx, 8                       ; optionFlags
    mov [rbp - W2_OPT_FLAGS], ecx
    movzx eax, word [r8 + 4]
    rol ax, 8                       ; numGlyphs
    mov [rbp - W2_NUM_GLYPHS], eax
    movzx ecx, word [r8 + 6]
    rol cx, 8                       ; indexFormat (0 or 1)
    cmp ecx, 1
    ja .fail
    mov [rbp - W2_INDEX_FMT], ecx

    ; Ensure scratch has room for loca_offs ((numGlyphs+1)*4) + glyph_xmin (numGlyphs*2)
    mov eax, [rbp - W2_NUM_GLYPHS]
    inc eax
    imul rax, rax, 6
    add rax, W2S_FIXED_SIZE + 4096
    cmp rax, [rbp - W2_SCRATCH_CAP]
    jbe .setup_glyf_arrs
    add rax, 4095
    and rax, ~4095
    push rax
    mov rdi, rax
    call mem_alloc_pages
    pop rcx
    test rax, rax
    jz .fail
    push rax
    push rcx
    mov rdi, rax
    mov rsi, r13
    mov edx, W2S_FIXED_SIZE
    call mem_copy
    mov rdi, r13
    mov rsi, [rbp - W2_SCRATCH_CAP]
    call mem_free_pages
    pop rcx
    pop rax
    mov [rbp - W2_SCRATCH], rax
    mov [rbp - W2_SCRATCH_CAP], rcx
    mov r13, rax

.setup_glyf_arrs:
    lea rax, [r13 + W2S_FIXED_SIZE]
    mov [rbp - W2_LOCA_ARR], rax
    mov ecx, [rbp - W2_NUM_GLYPHS]
    inc ecx
    shl ecx, 2
    add rax, rcx
    mov [rbp - W2_XMIN_ARR], rax

    ; Compute the 7 substream pointers & ends from header[8..35]
    lea r11, [r8 + 36]              ; cursor

    ; Substream 0: nContourStream
    mov eax, [r8 + 8]
    bswap eax
    mov [rbp - W2_S_NCONTOUR], r11
    add r11, rax
    cmp r11, r10
    ja .fail
    mov [rbp - W2_E_NCONTOUR], r11

    ; Substream 1: nPointsStream
    mov eax, [r8 + 12]
    bswap eax
    mov [rbp - W2_S_NPOINTS], r11
    add r11, rax
    cmp r11, r10
    ja .fail
    mov [rbp - W2_E_NPOINTS], r11

    ; Substream 2: flagStream
    mov eax, [r8 + 16]
    bswap eax
    mov [rbp - W2_S_FLAG], r11
    add r11, rax
    cmp r11, r10
    ja .fail
    mov [rbp - W2_E_FLAG], r11

    ; Substream 3: glyphStream
    mov eax, [r8 + 20]
    bswap eax
    mov [rbp - W2_S_GLYPH], r11
    add r11, rax
    cmp r11, r10
    ja .fail
    mov [rbp - W2_E_GLYPH], r11

    ; Substream 4: compositeStream
    mov eax, [r8 + 24]
    bswap eax
    mov [rbp - W2_S_COMP], r11
    add r11, rax
    cmp r11, r10
    ja .fail
    mov [rbp - W2_E_COMP], r11

    ; Substream 5: bboxStream (starts with bboxBitmap of ((numGlyphs+31)>>5)*4 bytes)
    mov eax, [r8 + 28]
    bswap eax
    mov [rbp - W2_S_BBOX_BM], r11
    mov rcx, r11
    add rcx, rax
    cmp rcx, r10
    ja .fail
    mov [rbp - W2_E_BBOX], rcx
    mov edx, [rbp - W2_NUM_GLYPHS]
    add edx, 31
    shr edx, 5
    shl edx, 2                      ; bboxBitmapSize
    add r11, rdx
    cmp r11, rcx
    ja .fail
    mov [rbp - W2_S_BBOX], r11
    mov r11, rcx

    ; Substream 6: instructionStream
    mov eax, [r8 + 32]
    bswap eax
    mov [rbp - W2_S_INSTR], r11
    add r11, rax
    cmp r11, r10
    ja .fail
    mov [rbp - W2_E_INSTR], r11

    ; Optional overlapSimpleBitmap if optionFlags & 1
    mov qword [rbp - W2_OVERLAP_BM], 0
    test dword [rbp - W2_OPT_FLAGS], 1
    jz .glyf_loop_start
    mov [rbp - W2_OVERLAP_BM], r11

.glyf_loop_start:
    mov rax, [rbp - W2_SFNT_POS]
    mov [rbp - W2_GLYF_START], rax
    mov dword [rbp - W2_GLYPH_IDX], 0

.glyph_lp:
    mov r12d, [rbp - W2_GLYPH_IDX]
    cmp r12d, [rbp - W2_NUM_GLYPHS]
    jae .glyf_done

    ; Record loca[g] = sfnt_pos - glyf_start
    mov rax, [rbp - W2_SFNT_POS]
    sub rax, [rbp - W2_GLYF_START]
    mov r8, [rbp - W2_LOCA_ARR]
    mov [r8 + r12*4], eax

    ; Check bboxBitmap bit for glyph g (MSB-first within byte)
    mov r8, [rbp - W2_S_BBOX_BM]
    mov eax, r12d
    shr eax, 3
    movzx edx, byte [r8 + rax]
    mov ecx, 7
    mov eax, r12d
    and eax, 7
    sub ecx, eax
    shr edx, cl
    and edx, 1
    mov [rbp - W2_HAS_BBOX], edx

    ; Read nContours (signed i16 BE) from nContourStream
    mov r8, [rbp - W2_S_NCONTOUR]
    lea r9, [r8 + 2]
    cmp r9, [rbp - W2_E_NCONTOUR]
    ja .fail
    movzx eax, word [r8]
    rol ax, 8
    movsx eax, ax
    mov [rbp - W2_S_NCONTOUR], r9
    mov [rbp - W2_NCONTOURS], eax

    test eax, eax
    jz .glyph_empty
    js .glyph_composite

    ; ------------------------------------------------------------------------
    ; Simple Glyph (nContours > 0)
    ; ------------------------------------------------------------------------
    cmp eax, WOFF2_MAX_CONTOURS
    ja .fail

    ; Read nContours point counts via 255UInt16 from nPointsStream
    xor r14d, r14d                  ; c = 0
    xor ebx, ebx                    ; totalPoints = 0
.npts_lp:
    cmp r14d, [rbp - W2_NCONTOURS]
    jae .npts_done
    lea rdi, [rbp - W2_S_NPOINTS]
    mov rsi, [rbp - W2_E_NPOINTS]
    lea rdx, [rbp - W2_TMP_U32]
    call w2_read_255u16
    test rax, rax
    js .fail
    add ebx, [rbp - W2_TMP_U32]
    cmp ebx, WOFF2_MAX_POINTS
    ja .fail
    lea eax, [ebx - 1]
    mov [r13 + W2S_ENDPTS + r14*2], ax
    inc r14d
    jmp .npts_lp
.npts_done:
    mov [rbp - W2_TOTAL_PTS], ebx

    ; Decode totalPoints triplet coordinates from flagStream + glyphStream
    xor r14d, r14d                  ; p = 0
    xor r10d, r10d                  ; cur_x = 0
    xor r11d, r11d                  ; cur_y = 0
    mov dword [rbp - W2_BBOX_XMIN], 0x7FFFFFFF
    mov dword [rbp - W2_BBOX_YMIN], 0x7FFFFFFF
    mov dword [rbp - W2_BBOX_XMAX], -0x7FFFFFFF
    mov dword [rbp - W2_BBOX_YMAX], -0x7FFFFFFF

.pt_lp:
    cmp r14d, ebx
    jae .pts_done

    mov r8, [rbp - W2_S_FLAG]
    cmp r8, [rbp - W2_E_FLAG]
    jae .fail
    movzx eax, byte [r8]
    inc r8
    mov [rbp - W2_S_FLAG], r8

    ; onCurve = !(flag >> 7)
    mov edx, eax
    shr edx, 7
    xor edx, 1
    mov [r13 + W2S_ONCURVE + r14], dl

    and eax, 0x7F                   ; flag 0..127
    mov r8, [rbp - W2_S_GLYPH]      ; in ptr
    mov r9, [rbp - W2_E_GLYPH]      ; in end

    cmp eax, 10
    jb .trip_0_9
    cmp eax, 20
    jb .trip_10_19
    cmp eax, 84
    jb .trip_20_83
    cmp eax, 120
    jb .trip_84_119
    cmp eax, 124
    jb .trip_120_123

    ; flag 124..127: 4 bytes
    lea rcx, [r8 + 4]
    cmp rcx, r9
    ja .fail
    mov [rbp - W2_S_GLYPH], rcx
    movzx ecx, byte [r8 + 0]
    shl ecx, 8
    movzx edx, byte [r8 + 1]
    or ecx, edx                     ; |dx|
    movzx edi, byte [r8 + 2]
    shl edi, 8
    movzx esi, byte [r8 + 3]
    or edi, esi                     ; |dy|
    jmp .trip_apply_signs

.trip_0_9:
    ; 1 byte: dx=0, |dy| = ((flag & 14) << 7) + b0
    lea rcx, [r8 + 1]
    cmp rcx, r9
    ja .fail
    mov [rbp - W2_S_GLYPH], rcx
    mov edi, eax
    and edi, 14
    shl edi, 7
    movzx esi, byte [r8]
    add edi, esi
    test eax, 1
    jnz .t09_pos
    neg edi
.t09_pos:
    xor ecx, ecx                    ; dx = 0
    jmp .trip_store

.trip_10_19:
    ; 1 byte: |dx| = (((flag - 10) & 14) << 7) + b0, dy=0
    lea rcx, [r8 + 1]
    cmp rcx, r9
    ja .fail
    mov [rbp - W2_S_GLYPH], rcx
    lea ecx, [eax - 10]
    and ecx, 14
    shl ecx, 7
    movzx edx, byte [r8]
    add ecx, edx
    test eax, 1
    jnz .t10_pos
    neg ecx
.t10_pos:
    xor edi, edi                    ; dy = 0
    jmp .trip_store

.trip_20_83:
    ; 1 byte: b0 = flag - 20, b1 = in[0]
    ; |dx| = 1 + (b0 & 0x30) + (b1 >> 4)
    ; |dy| = 1 + ((b0 & 0x0C) << 2) + (b1 & 0x0F)
    lea rcx, [r8 + 1]
    cmp rcx, r9
    ja .fail
    mov [rbp - W2_S_GLYPH], rcx
    lea edx, [eax - 20]             ; b0
    movzx esi, byte [r8]            ; b1
    mov ecx, edx
    and ecx, 0x30
    inc ecx
    mov edi, esi
    shr edi, 4
    add ecx, edi                    ; |dx|
    and edx, 0x0C
    shl edx, 2
    inc edx
    and esi, 0x0F
    lea edi, [edx + esi]            ; |dy|
    jmp .trip_apply_signs

.trip_84_119:
    ; 2 bytes: b0 = flag - 84
    ; |dx| = 1 + ((b0 / 12) << 8) + in[0]
    ; |dy| = 1 + (((b0 % 12) >> 2) << 8) + in[1]
    lea rcx, [r8 + 2]
    cmp rcx, r9
    ja .fail
    mov [rbp - W2_S_GLYPH], rcx
    push rax
    sub eax, 84                     ; b0 (0..35)
    xor edx, edx
    mov ecx, 12
    div ecx                         ; eax = b0 / 12 (0..2), edx = b0 % 12 (0..11)
    shl eax, 8
    inc eax
    movzx ecx, byte [r8 + 0]
    add ecx, eax                    ; |dx|
    shr edx, 2
    shl edx, 8
    inc edx
    movzx edi, byte [r8 + 1]
    add edi, edx                    ; |dy|
    pop rax
    jmp .trip_apply_signs

.trip_120_123:
    ; 3 bytes: b2 = in[1]
    ; |dx| = (in[0] << 4) + (b2 >> 4)
    ; |dy| = ((b2 & 0x0F) << 8) + in[2]
    lea rcx, [r8 + 3]
    cmp rcx, r9
    ja .fail
    mov [rbp - W2_S_GLYPH], rcx
    movzx ecx, byte [r8 + 0]
    shl ecx, 4
    movzx edx, byte [r8 + 1]        ; b2
    mov esi, edx
    shr esi, 4
    add ecx, esi                    ; |dx|
    and edx, 0x0F
    shl edx, 8
    movzx edi, byte [r8 + 2]
    add edi, edx                    ; |dy|

.trip_apply_signs:
    ; dx sign = (flag & 1), dy sign = ((flag >> 1) & 1)
    test eax, 1
    jnz .sgn_y
    neg ecx
.sgn_y:
    test eax, 2
    jnz .trip_store
    neg edi

.trip_store:
    mov [r13 + W2S_DX + r14*4], ecx
    mov [r13 + W2S_DY + r14*4], edi
    add r10d, ecx                   ; cur_x += dx
    add r11d, edi                   ; cur_y += dy

    ; Track bounding box
    cmp r10d, [rbp - W2_BBOX_XMIN]
    jge .chk_xmax
    mov [rbp - W2_BBOX_XMIN], r10d
.chk_xmax:
    cmp r10d, [rbp - W2_BBOX_XMAX]
    jle .chk_ymin
    mov [rbp - W2_BBOX_XMAX], r10d
.chk_ymin:
    cmp r11d, [rbp - W2_BBOX_YMIN]
    jge .chk_ymax
    mov [rbp - W2_BBOX_YMIN], r11d
.chk_ymax:
    cmp r11d, [rbp - W2_BBOX_YMAX]
    jle .pt_next
    mov [rbp - W2_BBOX_YMAX], r11d
.pt_next:
    inc r14d
    jmp .pt_lp

.pts_done:
    test ebx, ebx
    jnz .read_simple_ins
    mov dword [rbp - W2_BBOX_XMIN], 0
    mov dword [rbp - W2_BBOX_YMIN], 0
    mov dword [rbp - W2_BBOX_XMAX], 0
    mov dword [rbp - W2_BBOX_YMAX], 0

.read_simple_ins:
    ; Read instructionLength via 255UInt16 from glyphStream
    lea rdi, [rbp - W2_S_GLYPH]
    mov rsi, [rbp - W2_E_GLYPH]
    lea rdx, [rbp - W2_INSTR_LEN]
    call w2_read_255u16
    test rax, rax
    js .fail

    ; Validate instruction bytes available in instructionStream
    mov r8, [rbp - W2_S_INSTR]
    mov ecx, [rbp - W2_INSTR_LEN]
    lea r9, [r8 + rcx]
    cmp r9, [rbp - W2_E_INSTR]
    ja .fail

    ; If explicit bbox bit set, override computed bbox from bboxStream
    cmp dword [rbp - W2_HAS_BBOX], 0
    je .emit_simple_glyph
    mov r8, [rbp - W2_S_BBOX]
    lea r9, [r8 + 8]
    cmp r9, [rbp - W2_E_BBOX]
    ja .fail
    movzx eax, word [r8 + 0]
    rol ax, 8
    movsx eax, ax
    mov [rbp - W2_BBOX_XMIN], eax
    movzx eax, word [r8 + 2]
    rol ax, 8
    movsx eax, ax
    mov [rbp - W2_BBOX_YMIN], eax
    movzx eax, word [r8 + 4]
    rol ax, 8
    movsx eax, ax
    mov [rbp - W2_BBOX_XMAX], eax
    movzx eax, word [r8 + 6]
    rol ax, 8
    movsx eax, ax
    mov [rbp - W2_BBOX_YMAX], eax
    mov [rbp - W2_S_BBOX], r9

.emit_simple_glyph:
    ; Record xMin for potential hmtx reconstruction
    mov r8, [rbp - W2_XMIN_ARR]
    mov eax, [rbp - W2_BBOX_XMIN]
    mov [r8 + r12*2], ax

    ; Worst-case simple glyph byte size: 12 + nContours*2 + instrLen + totalPoints*5 + 4
    mov eax, [rbp - W2_NCONTOURS]
    shl eax, 1
    add eax, 16
    add eax, [rbp - W2_INSTR_LEN]
    imul ecx, ebx, 5
    add eax, ecx
    mov r8, [rbp - W2_SFNT_POS]
    lea r9, [r8 + rax]
    cmp r9, [rbp - W2_SFNT_CAP]
    ja .fail

    lea rdi, [r15 + r8]             ; write cursor inside sfnt_buf

    ; 10-byte glyph header (BE)
    mov eax, [rbp - W2_NCONTOURS]
    rol ax, 8
    mov [rdi + 0], ax
    mov eax, [rbp - W2_BBOX_XMIN]
    rol ax, 8
    mov [rdi + 2], ax
    mov eax, [rbp - W2_BBOX_YMIN]
    rol ax, 8
    mov [rdi + 4], ax
    mov eax, [rbp - W2_BBOX_XMAX]
    rol ax, 8
    mov [rdi + 6], ax
    mov eax, [rbp - W2_BBOX_YMAX]
    rol ax, 8
    mov [rdi + 8], ax
    add rdi, 10

    ; endPtsOfContours (BE u16)
    xor ecx, ecx
    mov edx, [rbp - W2_NCONTOURS]
.ep_lp:
    cmp ecx, edx
    jae .ep_done
    movzx eax, word [r13 + W2S_ENDPTS + rcx*2]
    rol ax, 8
    mov [rdi], ax
    add rdi, 2
    inc ecx
    jmp .ep_lp
.ep_done:

    ; instructionLength (BE u16) + instruction bytes
    mov ecx, [rbp - W2_INSTR_LEN]
    mov eax, ecx
    rol ax, 8
    mov [rdi], ax
    add rdi, 2
    test ecx, ecx
    jz .emit_flags
    push rdi
    mov rsi, [rbp - W2_S_INSTR]
    mov edx, ecx
    call mem_copy
    pop rdi
    mov ecx, [rbp - W2_INSTR_LEN]
    add rdi, rcx
    add [rbp - W2_S_INSTR], rcx

.emit_flags:
    ; Emit 1 TrueType flag byte per point (no RLE needed, 100% valid SFNT)
    xor ecx, ecx
.fl_lp:
    cmp ecx, ebx
    jae .emit_x
    movzx eax, byte [r13 + W2S_ONCURVE + rcx]
    ; X encoding
    mov edx, [r13 + W2S_DX + rcx*4]
    test edx, edx
    jz .fl_x0
    cmp edx, -255
    jl .fl_y
    cmp edx, 255
    jg .fl_y
    or eax, 0x02                    ; X_SHORT_VECTOR
    test edx, edx
    js .fl_y
    or eax, 0x10                    ; POSITIVE_X
    jmp .fl_y
.fl_x0:
    or eax, 0x10                    ; SAME_X (dx == 0)
.fl_y:
    mov edx, [r13 + W2S_DY + rcx*4]
    test edx, edx
    jz .fl_y0
    cmp edx, -255
    jl .fl_st
    cmp edx, 255
    jg .fl_st
    or eax, 0x04                    ; Y_SHORT_VECTOR
    test edx, edx
    js .fl_st
    or eax, 0x20                    ; POSITIVE_Y
    jmp .fl_st
.fl_y0:
    or eax, 0x20                    ; SAME_Y (dy == 0)
.fl_st:
    mov [rdi], al
    inc rdi
    inc ecx
    jmp .fl_lp

.emit_x:
    xor ecx, ecx
.ex_lp:
    cmp ecx, ebx
    jae .emit_y
    mov eax, [r13 + W2S_DX + rcx*4]
    test eax, eax
    jz .ex_next
    cmp eax, -255
    jl .ex_w
    cmp eax, 255
    jg .ex_w
    test eax, eax
    jns .ex_b
    neg eax
.ex_b:
    mov [rdi], al
    inc rdi
    jmp .ex_next
.ex_w:
    rol ax, 8
    mov [rdi], ax
    add rdi, 2
.ex_next:
    inc ecx
    jmp .ex_lp

.emit_y:
    xor ecx, ecx
.ey_lp:
    cmp ecx, ebx
    jae .finish_glyph
    mov eax, [r13 + W2S_DY + rcx*4]
    test eax, eax
    jz .ey_next
    cmp eax, -255
    jl .ey_w
    cmp eax, 255
    jg .ey_w
    test eax, eax
    jns .ey_b
    neg eax
.ey_b:
    mov [rdi], al
    inc rdi
    jmp .ey_next
.ey_w:
    rol ax, 8
    mov [rdi], ax
    add rdi, 2
.ey_next:
    inc ecx
    jmp .ey_lp

.finish_glyph:
    ; Pad glyph to 4-byte boundary & update W2_SFNT_POS
    sub rdi, r15
    mov rax, rdi
    add rax, 3
    and rax, ~3
.gpad_lp:
    cmp rdi, rax
    jae .gpad_done
    mov byte [r15 + rdi], 0
    inc rdi
    jmp .gpad_lp
.gpad_done:
    mov [rbp - W2_SFNT_POS], rax
    inc dword [rbp - W2_GLYPH_IDX]
    jmp .glyph_lp

    ; ------------------------------------------------------------------------
    ; Empty Glyph (nContours == 0)
    ; ------------------------------------------------------------------------
.glyph_empty:
    cmp dword [rbp - W2_HAS_BBOX], 0
    jne .fail
    mov r8, [rbp - W2_XMIN_ARR]
    mov word [r8 + r12*2], 0
    inc dword [rbp - W2_GLYPH_IDX]
    jmp .glyph_lp

    ; ------------------------------------------------------------------------
    ; Composite Glyph (nContours == -1)
    ; ------------------------------------------------------------------------
.glyph_composite:
    cmp eax, -1
    jne .fail
    cmp dword [rbp - W2_HAS_BBOX], 1
    jne .fail

    ; Read explicit 8-byte bbox from bboxStream
    mov r8, [rbp - W2_S_BBOX]
    lea r9, [r8 + 8]
    cmp r9, [rbp - W2_E_BBOX]
    ja .fail
    mov [rbp - W2_S_BBOX], r9

    ; Record xMin for hmtx
    movzx eax, word [r8 + 0]
    rol ax, 8
    mov r10, [rbp - W2_XMIN_ARR]
    mov [r10 + r12*2], ax

    ; Check room for 10-byte header
    mov r10, [rbp - W2_SFNT_POS]
    lea rax, [r10 + 16]
    cmp rax, [rbp - W2_SFNT_CAP]
    ja .fail
    lea rdi, [r15 + r10]
    mov word [rdi + 0], 0xFFFF      ; nContours = -1 (BE)
    mov rax, [r8]                   ; copy 8-byte BE bbox directly!
    mov [rdi + 2], rax
    add rdi, 10

    mov dword [rbp - W2_COMP_HAS_INS], 0

.comp_lp:
    mov r8, [rbp - W2_S_COMP]
    lea r9, [r8 + 4]
    cmp r9, [rbp - W2_E_COMP]
    ja .fail
    movzx eax, word [r8 + 0]
    rol ax, 8                       ; component flags (host)

    ; Track WE_HAVE_INSTRUCTIONS (0x0100)
    test eax, 0x0100
    jz .comp_sz
    mov dword [rbp - W2_COMP_HAS_INS], 1

.comp_sz:
    ; Compute total component bytes: 4 (flags+gid) + args (2 or 4) + xform (0/2/4/8)
    mov ecx, 6                      ; 4 + 2 (byte args)
    test eax, 0x0001                ; ARG_1_AND_2_ARE_WORDS
    jz .comp_xf
    add ecx, 2                      ; 4 + 4
.comp_xf:
    test eax, 0x0008                ; WE_HAVE_A_SCALE
    jz .comp_xf2
    add ecx, 2
    jmp .comp_copy
.comp_xf2:
    test eax, 0x0040                ; WE_HAVE_AN_X_AND_Y_SCALE
    jz .comp_xf3
    add ecx, 4
    jmp .comp_copy
.comp_xf3:
    test eax, 0x0080                ; WE_HAVE_A_TWO_BY_TWO
    jz .comp_copy
    add ecx, 8

.comp_copy:
    lea r9, [r8 + rcx]
    cmp r9, [rbp - W2_E_COMP]
    ja .fail
    mov r10, rdi
    sub r10, r15
    add r10, rcx
    add r10, 4
    cmp r10, [rbp - W2_SFNT_CAP]
    ja .fail

    push rax
    push rcx
    push rdi
    mov rsi, r8
    mov edx, ecx
    call mem_copy
    pop rdi
    pop rcx
    pop rax
    add rdi, rcx
    add [rbp - W2_S_COMP], rcx

    test eax, 0x0020                ; MORE_COMPONENTS
    jnz .comp_lp

    ; Optional composite instructions
    cmp dword [rbp - W2_COMP_HAS_INS], 0
    je .finish_glyph

    push rdi
    lea rdi, [rbp - W2_S_GLYPH]
    mov rsi, [rbp - W2_E_GLYPH]
    lea rdx, [rbp - W2_INSTR_LEN]
    call w2_read_255u16
    pop rdi
    test rax, rax
    js .fail

    mov ecx, [rbp - W2_INSTR_LEN]
    mov r8, [rbp - W2_S_INSTR]
    lea r9, [r8 + rcx]
    cmp r9, [rbp - W2_E_INSTR]
    ja .fail

    mov r10, rdi
    sub r10, r15
    lea rax, [r10 + rcx + 8]
    cmp rax, [rbp - W2_SFNT_CAP]
    ja .fail

    mov eax, ecx
    rol ax, 8
    mov [rdi], ax
    add rdi, 2
    test ecx, ecx
    jz .finish_glyph
    push rdi
    push rcx
    mov rsi, r8
    mov edx, ecx
    call mem_copy
    pop rcx
    pop rdi
    add rdi, rcx
    add [rbp - W2_S_INSTR], rcx
    jmp .finish_glyph

.glyf_done:
    ; Finalize glyf table offset & length + final loca sentinel entry
    mov rax, [rbp - W2_SFNT_POS]
    mov r8, [rbp - W2_GLYF_START]
    sub rax, r8                     ; actual reconstructed glyf length
    mov r9, [rbp - W2_LOCA_ARR]
    mov ecx, [rbp - W2_NUM_GLYPHS]
    mov [r9 + rcx*4], eax

    mov edx, [rbp - W2_GLYF_IDX]
    shl edx, 5
    mov [r13 + rdx + W2D_SFNT_OFF], r8d
    mov [r13 + rdx + W2D_SFNT_LEN], eax

    ; If indexFormat==0 but reconstructed glyf > 131070 bytes, upgrade loca to 32-bit
    ; and patch head.indexToLocFormat (offset +50) to 1!
    cmp dword [rbp - W2_INDEX_FMT], 0
    jne .emit_loca
    cmp eax, 131070
    jbe .emit_loca
    mov dword [rbp - W2_INDEX_FMT], 1
    mov edx, [rbp - W2_HEAD_IDX]
    test edx, edx
    js .emit_loca
    shl edx, 5
    mov r8d, [r13 + rdx + W2D_SFNT_OFF]
    mov word [r15 + r8 + 50], 0x0100    ; big-endian 1

.emit_loca:
    mov edx, [rbp - W2_LOCA_IDX]
    test edx, edx
    js .reconstruct_hmtx
    shl edx, 5
    lea rbx, [r13 + rdx]

    mov r8, [rbp - W2_SFNT_POS]
    mov [rbx + W2D_SFNT_OFF], r8d
    mov ecx, [rbp - W2_NUM_GLYPHS]
    inc ecx                         ; numGlyphs + 1 entries

    cmp dword [rbp - W2_INDEX_FMT], 0
    jne .loca_long

    ; Short loca: (numGlyphs + 1) * 2 bytes (offset >> 1, BE u16)
    mov eax, ecx
    shl eax, 1
    mov [rbx + W2D_SFNT_LEN], eax
    lea r9, [r8 + rax + 4]
    cmp r9, [rbp - W2_SFNT_CAP]
    ja .fail
    lea rdi, [r15 + r8]
    mov rsi, [rbp - W2_LOCA_ARR]
    xor edx, edx
.ls_lp:
    cmp edx, ecx
    jae .loca_pad
    mov eax, [rsi + rdx*4]
    shr eax, 1
    rol ax, 8
    mov [rdi + rdx*2], ax
    inc edx
    jmp .ls_lp

.loca_long:
    ; Long loca: (numGlyphs + 1) * 4 bytes (offset, BE u32)
    mov eax, ecx
    shl eax, 2
    mov [rbx + W2D_SFNT_LEN], eax
    lea r9, [r8 + rax + 4]
    cmp r9, [rbp - W2_SFNT_CAP]
    ja .fail
    lea rdi, [r15 + r8]
    mov rsi, [rbp - W2_LOCA_ARR]
    xor edx, edx
.ll_lp:
    cmp edx, ecx
    jae .loca_pad
    mov eax, [rsi + rdx*4]
    bswap eax
    mov [rdi + rdx*4], eax
    inc edx
    jmp .ll_lp

.loca_pad:
    mov rax, r8
    add eax, [rbx + W2D_SFNT_LEN]
    add rax, 3
    and rax, ~3
    mov [rbp - W2_SFNT_POS], rax

    ; ========================================================================
    ; 6. Reconstruct Optional Transformed 'hmtx' Table (W3C WOFF2 Section 5.4)
    ; ========================================================================
.reconstruct_hmtx:
    mov eax, [rbp - W2_HMTX_IDX]
    test eax, eax
    js .write_sfnt_dir
    shl eax, 5
    lea rbx, [r13 + rax]
    test dword [rbx + W2D_FLAGS], 0x100
    jz .write_sfnt_dir              ; hmtx was untransformed

    mov r8, [rbp - W2_DECOMP_PTR]
    add r8, [rbx + W2D_SRC_OFF]
    mov r9d, [rbx + W2D_XFORM_LEN]
    cmp r9d, 1
    jb .fail
    lea r10, [r8 + r9]              ; hmtx xform end

    movzx r11d, byte [r8]           ; flags: bit0=omit prop LSBs, bit1=omit mono LSBs
    inc r8
    mov ecx, [rbp - W2_NUM_HMETRICS]
    mov edx, [rbp - W2_NUM_GLYPHS]
    cmp ecx, edx
    ja .fail

    ; Output size = numHMetrics * 4 + (numGlyphs - numHMetrics) * 2
    mov eax, edx
    sub eax, ecx
    shl eax, 1
    mov esi, ecx
    shl esi, 2
    add eax, esi                    ; total hmtx bytes
    mov r12, [rbp - W2_SFNT_POS]
    lea r14, [r12 + rax + 4]
    cmp r14, [rbp - W2_SFNT_CAP]
    ja .fail

    mov [rbx + W2D_SFNT_OFF], r12d
    mov [rbx + W2D_SFNT_LEN], eax

    ; Advance widths pointer = r8 (numHMetrics * 2 bytes)
    mov r14, r8                     ; adv_ptr
    lea r8, [r8 + rcx*2]
    cmp r8, r10
    ja .fail

    ; Write proportional longHorMetric[0..numHMetrics-1]: (advWidth, lsb)
    lea rdi, [r15 + r12]
    xor esi, esi                    ; g = 0
.hm_prop_lp:
    cmp esi, ecx
    jae .hm_mono
    movzx eax, word [r14 + rsi*2]   ; advWidth (already BE)
    mov [rdi + 0], ax
    test r11d, 1
    jnz .hm_prop_xmin
    lea rax, [r8 + 2]
    cmp rax, r10
    ja .fail
    movzx eax, word [r8]            ; lsb (already BE)
    add r8, 2
    jmp .hm_prop_st
.hm_prop_xmin:
    mov rax, [rbp - W2_XMIN_ARR]
    movzx eax, word [rax + rsi*2]
    rol ax, 8                       ; host -> BE
.hm_prop_st:
    mov [rdi + 2], ax
    add rdi, 4
    inc esi
    jmp .hm_prop_lp

.hm_mono:
    ; Write trailing leftSideBearing[numHMetrics..numGlyphs-1]
.hm_mono_lp:
    cmp esi, edx
    jae .hm_done
    test r11d, 2
    jnz .hm_mono_xmin
    lea rax, [r8 + 2]
    cmp rax, r10
    ja .fail
    movzx eax, word [r8]
    add r8, 2
    jmp .hm_mono_st
.hm_mono_xmin:
    mov rax, [rbp - W2_XMIN_ARR]
    movzx eax, word [rax + rsi*2]
    rol ax, 8
.hm_mono_st:
    mov [rdi], ax
    add rdi, 2
    inc esi
    jmp .hm_mono_lp

.hm_done:
    mov rax, r12
    add eax, [rbx + W2D_SFNT_LEN]
    add rax, 3
    and rax, ~3
    mov [rbp - W2_SFNT_POS], rax

    ; ========================================================================
    ; 7. Populate SFNT Table Directory & Load via ttf_load_memory
    ; ========================================================================
.write_sfnt_dir:
    xor ecx, ecx
    mov edx, [rbp - W2_NUM_TABLES]
.sdir_lp:
    cmp ecx, edx
    jae .load_ttf
    mov rax, rcx
    shl rax, 5
    lea r8, [r13 + rax]             ; W2D entry
    mov rax, rcx
    shl rax, 4
    lea r9, [r15 + 12 + rax]        ; 16-byte SFNT table record
    mov eax, [r8 + W2D_TAG]
    mov [r9 + 0], eax
    mov dword [r9 + 4], 0           ; checkSum
    mov eax, [r8 + W2D_SFNT_OFF]
    bswap eax
    mov [r9 + 8], eax
    mov eax, [r8 + W2D_SFNT_LEN]
    bswap eax
    mov [r9 + 12], eax
    inc ecx
    jmp .sdir_lp

.load_ttf:
    ; Free Brotli decompressed stream and scratch buffer before loading TTF
    mov rdi, [rbp - W2_DECOMP_PTR]
    mov rsi, [rbp - W2_DECOMP_CAP]
    call mem_free_pages
    mov qword [rbp - W2_DECOMP_PTR], 0

    mov rdi, [rbp - W2_SCRATCH]
    mov rsi, [rbp - W2_SCRATCH_CAP]
    call mem_free_pages
    mov qword [rbp - W2_SCRATCH], 0

    mov rdi, r15
    mov rsi, [rbp - W2_SFNT_POS]
    call ttf_load_memory
    test rax, rax
    jz .fail

    ; Persist rebuilt SFNT buffer (free any previously loaded WOFF2 buffer)
    mov edx, [rel g_ttf_load_slot]
    lea r8, [rel g_woff2_active_buf]
    lea r9, [rel g_woff2_active_cap]
    mov rdi, [r8 + rdx * 8]
    mov rsi, [r9 + rdx * 8]
    mov rax, [rbp - W2_SFNT_PTR]
    mov rcx, [rbp - W2_SFNT_CAP]
    mov [r8 + rdx * 8], rax
    mov [r9 + rdx * 8], rcx
    test rdi, rdi
    jz .ret_ok
    call mem_free_pages
.ret_ok:
    mov eax, 1
    jmp .epilogue

.fail:
    mov rdi, [rbp - W2_DECOMP_PTR]
    mov rsi, [rbp - W2_DECOMP_CAP]
    test rdi, rdi
    jz .f_scr
    call mem_free_pages
.f_scr:
    mov rdi, [rbp - W2_SCRATCH]
    mov rsi, [rbp - W2_SCRATCH_CAP]
    test rdi, rdi
    jz .f_sfnt
    call mem_free_pages
.f_sfnt:
    mov rdi, [rbp - W2_SFNT_PTR]
    mov rsi, [rbp - W2_SFNT_CAP]
    test rdi, rdi
    jz .ret_err
    call mem_free_pages
.ret_err:
    xor eax, eax
.epilogue:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
