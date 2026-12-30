; src/render/woff.asm - Pure x86-64 WOFF 1.0 Web Font Decoder & @font-face Loader
; Parses WOFF 1.0 headers + table directories, inflates zlib-compressed SFNT
; tables via inflate_zlib, rebuilds a valid big-endian SFNT (.ttf) buffer, and
; loads it directly into ttf.asm via ttf_load_memory. Also accepts raw .ttf.
; Zero C, zero libc, zero external libraries.

%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern inflate_zlib
extern ttf_load_memory, g_ttf_load_slot

%define WOFF_MAGIC_LE       0x46464F77      ; 'wOFF' in little-endian memory
%define TTF_MAGIC_LE        0x00000100      ; 0x00010000 big-endian TrueType
%define TTF_TRUE_LE         0x65757274      ; 'true' in little-endian memory
%define WOFF_HDR_SIZE       44
%define WOFF_DIR_SIZE       20
%define WOFF_MAX_TABLES     256
%define WOFF_MAX_SFNT_SIZE  (32 * 1024 * 1024)

section .bss
align 8
g_woff_active_buf:  resq 16               ; one persistent SFNT buffer per font slot
g_woff_active_cap:  resq 16

section .text

global woff_load

; ============================================================================
; woff_load(rdi=data_ptr, rsi=data_len) -> rax = 1 ok, 0 err
; Accepts WOFF 1.0 ('wOFF') or raw TrueType (0x00010000 / 'true') web fonts.
; ============================================================================
woff_load:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; 6 pushes + ret + 72 = 128 (16-byte aligned!)

    ; Locals:
    ; [rsp + 0]  = sfnt_buf (qword)
    ; [rsp + 8]  = sfnt_alloc_size (qword)
    ; [rsp + 16] = num_tables (dword)
    ; [rsp + 20] = total_sfnt_size (dword)
    ; [rsp + 24] = dst_off (qword)
    ; [rsp + 32] = out_len (qword)
    ; [rsp + 40] = orig_len (qword)
    ; [rsp + 48] = comp_len (qword)
    ; [rsp + 56] = src_off (qword)

    mov rbx, rdi                ; data_ptr
    mov r12, rsi                ; data_len
    mov qword [rsp + 0], 0
    mov qword [rsp + 8], 0

    test rbx, rbx
    jz .fail
    cmp r12, 64
    jb .fail
    cmp r12, WOFF_MAX_SFNT_SIZE
    ja .fail

    mov eax, [rbx]              ; magic (little-endian load of first 4 bytes)
    cmp eax, WOFF_MAGIC_LE
    je .decode_woff

    ; Check raw TrueType (.ttf): 0x00010000 BE or 'true'
    cmp eax, TTF_MAGIC_LE
    je .load_raw_ttf
    cmp eax, TTF_TRUE_LE
    je .load_raw_ttf
    jmp .fail

    ; ------------------------------------------------------------------------
    ; Raw .ttf path: copy into persistent mmap buffer and load via ttf_load_memory
    ; ------------------------------------------------------------------------
.load_raw_ttf:
    mov rax, r12
    add rax, 4095
    and rax, ~4095
    mov [rsp + 8], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rsp + 0], rax

    mov rdi, rax
    mov rsi, rbx
    mov rdx, r12
    call mem_copy

    mov rdi, [rsp + 0]
    mov rsi, r12
    call ttf_load_memory
    test rax, rax
    jz .fail_free
    jmp .commit_buf

    ; ------------------------------------------------------------------------
    ; WOFF 1.0 path: parse 44-byte header + table directory, inflate tables
    ; ------------------------------------------------------------------------
.decode_woff:
    ; numTables at +12 (u16 BE)
    movzx r13d, word [rbx + 12]
    rol r13w, 8
    test r13d, r13d
    jz .fail
    cmp r13d, WOFF_MAX_TABLES
    ja .fail
    mov [rsp + 16], r13d

    ; Verify directory fits in input buffer: 44 + numTables * 20 <= data_len
    imul rax, r13, WOFF_DIR_SIZE
    add rax, WOFF_HDR_SIZE
    cmp rax, r12
    ja .fail

    ; totalSfntSize at +16 (u32 BE)
    mov eax, [rbx + 16]
    bswap eax
    mov ecx, r13d
    shl ecx, 4
    add ecx, 12                 ; min SFNT header + directory size
    cmp eax, ecx
    jb .fail
    cmp eax, WOFF_MAX_SFNT_SIZE
    ja .fail
    mov [rsp + 20], eax

    ; Allocate page-aligned SFNT buffer with +4096 safety padding
    mov edx, eax
    add rdx, 8191
    and rdx, ~4095
    mov [rsp + 8], rdx
    mov rdi, rdx
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rsp + 0], rax
    mov r14, rax                ; sfnt_buf

    ; Zero SFNT header + directory area
    mov rdi, r14
    mov esi, r13d
    shl esi, 4
    add esi, 12
    call mem_zero

    ; Write 12-byte SFNT Offset Table (big-endian)
    mov eax, [rbx + 4]          ; flavor (already big-endian in WOFF header)
    mov [r14 + 0], eax

    mov eax, r13d
    rol ax, 8
    mov [r14 + 4], ax           ; numTables (BE)

    ; Compute entrySelector = floor(log2(numTables)), searchRange = (1<<entrySelector)*16
    bsr ecx, r13d               ; entrySelector (numTables >= 1)
    mov eax, 1
    shl eax, cl
    shl eax, 4                  ; searchRange
    mov edx, r13d
    shl edx, 4
    sub edx, eax                ; rangeShift = numTables*16 - searchRange

    rol ax, 8
    mov [r14 + 6], ax           ; searchRange (BE)
    mov eax, ecx
    rol ax, 8
    mov [r14 + 8], ax           ; entrySelector (BE)
    mov eax, edx
    rol ax, 8
    mov [r14 + 10], ax          ; rangeShift (BE)

    ; Data payload begins immediately after SFNT table directory
    mov eax, r13d
    shl eax, 4
    add eax, 12
    mov [rsp + 24], rax         ; dst_off

    ; Loop over WOFF table directory entries i = 0 .. numTables-1
    xor r15d, r15d              ; i = 0
.tbl_loop:
    cmp r15d, r13d
    jae .tbl_done

    imul rax, r15, WOFF_DIR_SIZE
    lea r8, [rbx + WOFF_HDR_SIZE + rax]     ; WoffTableEntry*

    mov r9d, [r8 + 0]           ; tag (4 bytes)
    mov eax, [r8 + 4]
    bswap eax
    mov [rsp + 56], rax         ; src_off
    mov ecx, [r8 + 8]
    bswap ecx
    mov [rsp + 48], rcx         ; comp_len
    mov edx, [r8 + 12]
    bswap edx
    mov [rsp + 40], rdx         ; orig_len
    mov r10d, [r8 + 16]         ; origChecksum (keep BE)

    ; Validate comp_len <= orig_len and src_off + comp_len <= data_len
    cmp rcx, rdx
    ja .fail_free
    lea r11, [rax + rcx]
    cmp r11, r12
    ja .fail_free

    ; Validate dst_off + orig_len fits in allocated SFNT buffer
    mov rax, [rsp + 24]         ; dst_off
    lea r11, [rax + rdx]
    cmp r11, [rsp + 8]
    ja .fail_free

    ; Write 16-byte SFNT table record at sfnt_buf + 12 + i*16
    mov r11, r15
    shl r11, 4
    lea r11, [r14 + 12 + r11]
    mov [r11 + 0], r9d          ; tag
    mov [r11 + 4], r10d         ; checkSum (BE)
    mov eax, [rsp + 24]
    bswap eax
    mov [r11 + 8], eax          ; offset (BE)
    mov eax, [rsp + 40]
    bswap eax
    mov [r11 + 12], eax         ; length (BE)

    ; Copy uncompressed table or inflate zlib-compressed table
    mov rcx, [rsp + 48]         ; comp_len
    mov rdx, [rsp + 40]         ; orig_len
    mov rdi, r14
    add rdi, [rsp + 24]         ; dst_ptr = sfnt_buf + dst_off
    mov rsi, rbx
    add rsi, [rsp + 56]         ; src_ptr = data_ptr + src_off

    cmp rcx, rdx
    je .tbl_copy

    ; Zlib-compressed table: inflate_zlib(src, comp_len, dst, orig_len, &out_len)
    mov qword [rsp + 32], 0
    mov rdi, rsi                ; src
    mov rsi, rcx                ; src_len
    mov rdx, r14
    add rdx, [rsp + 24]         ; dst
    mov rcx, [rsp + 40]         ; dst_cap = orig_len
    lea r8, [rsp + 32]          ; out_len_ptr
    call inflate_zlib
    test rax, rax
    jnz .fail_free
    mov rax, [rsp + 32]
    cmp rax, [rsp + 40]
    jne .fail_free
    jmp .tbl_advance

.tbl_copy:
    test rdx, rdx
    jz .tbl_advance
    call mem_copy

.tbl_advance:
    ; Pad table payload to 4-byte boundary (zero-filled)
    mov rax, [rsp + 24]
    add rax, [rsp + 40]
    mov rcx, rax
    add rcx, 3
    and rcx, ~3
.pad_loop:
    cmp rax, rcx
    jae .pad_done
    mov byte [r14 + rax], 0
    inc rax
    jmp .pad_loop
.pad_done:
    mov [rsp + 24], rcx
    inc r15d
    jmp .tbl_loop

.tbl_done:
    ; Load rebuilt SFNT buffer directly into ttf.asm
    mov rdi, r14
    mov rsi, [rsp + 24]
    call ttf_load_memory
    test rax, rax
    jz .fail_free

.commit_buf:
    ; Keep newly loaded SFNT buffer alive; free any previously loaded WOFF buffer
    mov edx, [rel g_ttf_load_slot]
    lea r8, [rel g_woff_active_buf]
    lea r9, [rel g_woff_active_cap]
    mov rdi, [r8 + rdx * 8]
    mov rsi, [r9 + rdx * 8]
    mov rax, [rsp + 0]
    mov rcx, [rsp + 8]
    mov [r8 + rdx * 8], rax
    mov [r9 + rdx * 8], rcx
    test rdi, rdi
    jz .ret_ok
    call mem_free_pages
.ret_ok:
    mov eax, 1
    jmp .epilogue

.fail_free:
    mov rdi, [rsp + 0]
    mov rsi, [rsp + 8]
    test rdi, rdi
    jz .fail
    call mem_free_pages
.fail:
    xor eax, eax
.epilogue:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
