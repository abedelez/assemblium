; src/net/h2.asm - Pure x86-64 Assembly HTTP/2 Multiplexing (RFC 7540) + HPACK (RFC 7541)
; Zero libc, zero external libraries. System V AMD64 ABI.

%include "syscall.inc"
%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern str_eq_ci, str_find_substr_ci, u64_to_dec, dec_to_i64
extern inflate_gzip, inflate_zlib, inflate_raw
extern brotli_decompress
extern g_form_ctype, g_form_ctype_len
extern tls_write, tls_read

; ============================================================================
; Constants & Internal Layouts
; ============================================================================
%define H2_SCRATCH_SIZE         131072      ; 128 KB scratch for h2_fetch_multi
%define H2_FRAME_BUF_OFF        0           ; 64 KB: frame payload / tx build
%define H2_HDR_BLK_OFF          65536       ; 32 KB: HEADERS + CONTINUATION accum
%define H2_NAME_BUF_OFF         98304       ; 16 KB: decoded HPACK header name
%define H2_VAL_BUF_OFF          114688      ; 16 KB: decoded HPACK header value
%define H2_FRAME_BUF_CAP        65536
%define H2_HDR_BLK_CAP          32768
%define H2_KV_BUF_CAP           16384

%define H2_DYNTAB_ALLOC         65536       ; 64 KB HPACK dynamic table arena
%define H2_DYNTAB_MAX_RFC       4096        ; Default RFC 7540 SETTINGS_HEADER_TABLE_SIZE
; Layout inside H2CONN_DYNTAB_PTR (64 KB):
;   +0..+3:    dword head_idx (0..255, index of newest entry)
;   +4..+7:    dword pool_pos (current bump offset in string pool)
;   +16..+4111: 256 descriptors (16 bytes each):
;              +0: dword data_off (offset from pool base)
;              +4: word  name_len
;              +6: word  val_len
;              +8: dword rfc_size (name_len + val_len + 32)
;              +12: dword pad
;   +4112..+61455: 57344-byte string pool (56 KB)
;   +61456..+65535: 4080-byte temp compaction buffer (live data <= 4096-32 = 4064B)
%define DT_HEAD                 0
%define DT_POOL_POS             4
%define DT_DESCS                16
%define DT_POOL                 4112
%define DT_POOL_LIMIT           57344       ; 56 KB active pool before compaction
%define DT_COMPACT_TMP          61456       ; 4080 bytes scratch for compaction

%define DT_ENT_OFF              0
%define DT_ENT_NLEN             4
%define DT_ENT_VLEN             6
%define DT_ENT_RFCSZ            8
%define DT_ENT_SIZE             16

%define H2_BODY_INIT_CAP        65536       ; 64 KB initial per-stream body buffer
%define H2_BODY_MAX_CAP         (32 * 1024 * 1024)
%define H2_MAX_STREAMS          32

; Per-stream state array entry (16 bytes)
%define ST_ENC                  0           ; dword: 0=none, 1=gzip, 2=deflate
%define ST_RX_UNACKED           4           ; dword: un-acked DATA bytes
%define ST_GOT_HDRS             8           ; dword: 1 if HEADERS received
%define ST_PAD                  12          ; dword
%define ST_SIZE                 16

; ============================================================================
; Read-only data: RFC 7541 Huffman Table, Static Table, HTTP/2 Wire Constants
; ============================================================================
section .rodata

; RFC 7541 Appendix B canonical Huffman symbol counts for bit lengths 0..30
; (excluding EOS at length 30; EOS is the 4th code of length 30 = 0x3fffffff)
hpack_huff_count:
    db 0, 0, 0, 0, 0, 10, 26, 32, 6, 0, 5, 3, 2, 6, 2, 3
    db 0, 0, 0, 3, 8, 13, 26, 29, 12, 4, 15, 19, 29, 0, 3

; RFC 7541 Appendix B symbols 0..255 sorted canonically by (bitlen, symbol)
hpack_huff_syms:
    db 0x30, 0x31, 0x32, 0x61, 0x63, 0x65, 0x69, 0x6f, 0x73, 0x74, 0x20, 0x25, 0x2d, 0x2e, 0x2f, 0x33
    db 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3d, 0x41, 0x5f, 0x62, 0x64, 0x66, 0x67, 0x68, 0x6c, 0x6d
    db 0x6e, 0x70, 0x72, 0x75, 0x3a, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x4b, 0x4c
    db 0x4d, 0x4e, 0x4f, 0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57, 0x59, 0x6a, 0x6b, 0x71, 0x76
    db 0x77, 0x78, 0x79, 0x7a, 0x26, 0x2a, 0x2c, 0x3b, 0x58, 0x5a, 0x21, 0x22, 0x28, 0x29, 0x3f, 0x27
    db 0x2b, 0x7c, 0x23, 0x3e, 0x00, 0x24, 0x40, 0x5b, 0x5d, 0x7e, 0x5e, 0x7d, 0x3c, 0x60, 0x7b, 0x5c
    db 0xc3, 0xd0, 0x80, 0x82, 0x83, 0xa2, 0xb8, 0xc2, 0xe0, 0xe2, 0x99, 0xa1, 0xa7, 0xac, 0xb0, 0xb1
    db 0xb3, 0xd1, 0xd8, 0xd9, 0xe3, 0xe5, 0xe6, 0x81, 0x84, 0x85, 0x86, 0x88, 0x92, 0x9a, 0x9c, 0xa0
    db 0xa3, 0xa4, 0xa9, 0xaa, 0xad, 0xb2, 0xb5, 0xb9, 0xba, 0xbb, 0xbd, 0xbe, 0xc4, 0xc6, 0xe4, 0xe8
    db 0xe9, 0x01, 0x87, 0x89, 0x8a, 0x8b, 0x8c, 0x8d, 0x8f, 0x93, 0x95, 0x96, 0x97, 0x98, 0x9b, 0x9d
    db 0x9e, 0xa5, 0xa6, 0xa8, 0xae, 0xaf, 0xb4, 0xb6, 0xb7, 0xbc, 0xbf, 0xc5, 0xe7, 0xef, 0x09, 0x8e
    db 0x90, 0x91, 0x94, 0x9f, 0xab, 0xce, 0xd7, 0xe1, 0xec, 0xed, 0xc7, 0xcf, 0xea, 0xeb, 0xc0, 0xc1
    db 0xc8, 0xc9, 0xca, 0xcd, 0xd2, 0xd5, 0xda, 0xdb, 0xee, 0xf0, 0xf2, 0xf3, 0xff, 0xcb, 0xcc, 0xd3
    db 0xd4, 0xd6, 0xdd, 0xde, 0xdf, 0xf1, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8, 0xfa, 0xfb, 0xfc, 0xfd, 0xfe
    db 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x0b, 0x0c, 0x0e, 0x0f, 0x10, 0x11, 0x12, 0x13, 0x14
    db 0x15, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f, 0x7f, 0xdc, 0xf9, 0x0a, 0x0d, 0x16

; RFC 7541 Appendix A Static Table (indices 1..61)
%macro ST_ENT 3
%1:
    %strlen _nl %2
    %strlen _vl %3
    db _nl, %2, _vl, %3
%endmacro

hpack_st_data:
    ST_ENT st_1,  ":authority", ""
    ST_ENT st_2,  ":method", "GET"
    ST_ENT st_3,  ":method", "POST"
    ST_ENT st_4,  ":path", "/"
    ST_ENT st_5,  ":path", "/index.html"
    ST_ENT st_6,  ":scheme", "http"
    ST_ENT st_7,  ":scheme", "https"
    ST_ENT st_8,  ":status", "200"
    ST_ENT st_9,  ":status", "204"
    ST_ENT st_10, ":status", "206"
    ST_ENT st_11, ":status", "304"
    ST_ENT st_12, ":status", "400"
    ST_ENT st_13, ":status", "404"
    ST_ENT st_14, ":status", "500"
    ST_ENT st_15, "accept-charset", ""
    ST_ENT st_16, "accept-encoding", "gzip, deflate"
    ST_ENT st_17, "accept-language", ""
    ST_ENT st_18, "accept-ranges", ""
    ST_ENT st_19, "accept", ""
    ST_ENT st_20, "access-control-allow-origin", ""
    ST_ENT st_21, "age", ""
    ST_ENT st_22, "allow", ""
    ST_ENT st_23, "authorization", ""
    ST_ENT st_24, "cache-control", ""
    ST_ENT st_25, "content-disposition", ""
    ST_ENT st_26, "content-encoding", ""
    ST_ENT st_27, "content-language", ""
    ST_ENT st_28, "content-length", ""
    ST_ENT st_29, "content-location", ""
    ST_ENT st_30, "content-range", ""
    ST_ENT st_31, "content-type", ""
    ST_ENT st_32, "cookie", ""
    ST_ENT st_33, "date", ""
    ST_ENT st_34, "etag", ""
    ST_ENT st_35, "expect", ""
    ST_ENT st_36, "expires", ""
    ST_ENT st_37, "from", ""
    ST_ENT st_38, "host", ""
    ST_ENT st_39, "if-match", ""
    ST_ENT st_40, "if-modified-since", ""
    ST_ENT st_41, "if-none-match", ""
    ST_ENT st_42, "if-range", ""
    ST_ENT st_43, "if-unmodified-since", ""
    ST_ENT st_44, "last-modified", ""
    ST_ENT st_45, "link", ""
    ST_ENT st_46, "location", ""
    ST_ENT st_47, "max-forwards", ""
    ST_ENT st_48, "proxy-authenticate", ""
    ST_ENT st_49, "proxy-authorization", ""
    ST_ENT st_50, "range", ""
    ST_ENT st_51, "referer", ""
    ST_ENT st_52, "refresh", ""
    ST_ENT st_53, "retry-after", ""
    ST_ENT st_54, "server", ""
    ST_ENT st_55, "set-cookie", ""
    ST_ENT st_56, "strict-transport-security", ""
    ST_ENT st_57, "transfer-encoding", ""
    ST_ENT st_58, "user-agent", ""
    ST_ENT st_59, "vary", ""
    ST_ENT st_60, "via", ""
    ST_ENT st_61, "www-authenticate", ""

align 2
hpack_st_offs:
    dw st_1-hpack_st_data,  st_2-hpack_st_data,  st_3-hpack_st_data,  st_4-hpack_st_data
    dw st_5-hpack_st_data,  st_6-hpack_st_data,  st_7-hpack_st_data,  st_8-hpack_st_data
    dw st_9-hpack_st_data,  st_10-hpack_st_data, st_11-hpack_st_data, st_12-hpack_st_data
    dw st_13-hpack_st_data, st_14-hpack_st_data, st_15-hpack_st_data, st_16-hpack_st_data
    dw st_17-hpack_st_data, st_18-hpack_st_data, st_19-hpack_st_data, st_20-hpack_st_data
    dw st_21-hpack_st_data, st_22-hpack_st_data, st_23-hpack_st_data, st_24-hpack_st_data
    dw st_25-hpack_st_data, st_26-hpack_st_data, st_27-hpack_st_data, st_28-hpack_st_data
    dw st_29-hpack_st_data, st_30-hpack_st_data, st_31-hpack_st_data, st_32-hpack_st_data
    dw st_33-hpack_st_data, st_34-hpack_st_data, st_35-hpack_st_data, st_36-hpack_st_data
    dw st_37-hpack_st_data, st_38-hpack_st_data, st_39-hpack_st_data, st_40-hpack_st_data
    dw st_41-hpack_st_data, st_42-hpack_st_data, st_43-hpack_st_data, st_44-hpack_st_data
    dw st_45-hpack_st_data, st_46-hpack_st_data, st_47-hpack_st_data, st_48-hpack_st_data
    dw st_49-hpack_st_data, st_50-hpack_st_data, st_51-hpack_st_data, st_52-hpack_st_data
    dw st_53-hpack_st_data, st_54-hpack_st_data, st_55-hpack_st_data, st_56-hpack_st_data
    dw st_57-hpack_st_data, st_58-hpack_st_data, st_59-hpack_st_data, st_60-hpack_st_data
    dw st_61-hpack_st_data

; HTTP/2 Client Connection Preface (24B) + Initial SETTINGS (27B) + Conn WINDOW_UPDATE (13B) = 64B
h2_client_init_blob:
    db "PRI * HTTP/2.0", 13, 10, 13, 10, "SM", 13, 10, 13, 10
    ; SETTINGS frame: len=18, type=0x04, flags=0x00, stream=0
    db 0x00, 0x00, 0x12, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00
    db 0x00, 0x02, 0x00, 0x00, 0x00, 0x00       ; SETTINGS_ENABLE_PUSH = 0
    db 0x00, 0x04, 0x00, 0x40, 0x00, 0x00       ; SETTINGS_INITIAL_WINDOW_SIZE = 4 MB
    db 0x00, 0x06, 0x00, 0x01, 0x00, 0x00       ; SETTINGS_MAX_HEADER_LIST_SIZE = 65536
    ; WINDOW_UPDATE frame: len=4, type=0x08, flags=0x00, stream=0, inc=0x003F0000
    db 0x00, 0x00, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00
    db 0x00, 0x3F, 0x00, 0x00
h2_client_init_len equ $ - h2_client_init_blob

; Empty SETTINGS ACK frame (9 bytes)
h2_settings_ack:
    db 0x00, 0x00, 0x00, 0x04, 0x01, 0x00, 0x00, 0x00, 0x00

; Pre-encoded static request HPACK headers (literal without indexing, raw strings):
;   user-agent (58):      0x0F, 0x2B, len=119 (<127)
;   accept (19):          0x0F, 0x04, 49, "text/html,text/css,image/png,image/jpeg,*/*;q=0.8"
;   accept-encoding (16): 0x0F, 0x01, 8,  "br, gzip"
;   accept-language (17): 0x0F, 0x02, 14, "en-US,en;q=0.9"
h2_static_req_hdrs:
    db 0x0F, 0x2B, (h2_ua_end - h2_ua_str)
h2_ua_str:
    db "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36 Assemblium/0.11.0"
h2_ua_end:
    db 0x0F, 0x04, 49, "text/html,text/css,image/png,image/jpeg,*/*;q=0.8"
    db 0x0F, 0x01, 8,  "br, gzip"
    db 0x0F, 0x02, 14, "en-US,en;q=0.9"
h2_static_req_hdrs_len equ $ - h2_static_req_hdrs

; Pre-encoded POST content-type header: index 31 (0x0F, 0x10), len 33
h2_post_ctype_hdr:
    db 0x0F, 0x10, 33, "application/x-www-form-urlencoded"
h2_post_ctype_hdr_len equ $ - h2_post_ctype_hdr

; Response header matching strings
h2_hdr_status:      db ":status"
h2_hdr_location:    db "location"
h2_hdr_ctype:       db "content-type"
h2_hdr_ce:          db "content-encoding"
h2_tok_br:          db "br"
h2_tok_gzip:        db "gzip"
h2_tok_deflate:     db "deflate"

; ============================================================================
; Code Section
; ============================================================================
section .text

global hpack_huffman_decode, hpack_decode_block
global h2_init_conn, h2_close_conn
global h2_fetch_multi, h2_fetch_one

; ----------------------------------------------------------------------------
; hpack_huffman_decode(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap) -> rax
; RFC 7541 Appendix B canonical MSB-first Huffman decoder.
; Returns decoded length (>= 0) on success, or -1 on error (EOS / bad pad / overflow).
; ----------------------------------------------------------------------------
hpack_huffman_decode:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                ; src
    mov r13, rsi                ; src_len
    mov r14, rdx                ; dst
    mov r15, rcx                ; dst_cap

    xor r8, r8                  ; dst_pos = 0
    xor r9d, r9d                ; d = 0 (canonical code delta)
    xor r10d, r10d              ; sym_idx = 0
    xor r11d, r11d              ; bit_len = 0 (0..30)
    mov ebx, 1                  ; all_ones = 1 (tracks valid EOS padding)

    lea rdi, [rel hpack_huff_count]
    lea rsi, [rel hpack_huff_syms]

    xor rcx, rcx                ; src_pos = 0
.byte_loop:
    cmp rcx, r13
    jae .end_input
    movzx edx, byte [r12 + rcx] ; cur byte
    inc rcx
    mov dh, 8                   ; 8 bits in byte (MSB first)
.bit_loop:
    ; Extract MSB of dl into eax (0 or 1)
    shl dl, 1
    setc al
    movzx eax, al
    and ebx, eax                ; all_ones &= bit
    inc r11d                    ; bit_len++
    shl r9d, 1
    or r9d, eax                 ; d = (d << 1) | bit

    movzx eax, byte [rdi + r11] ; c = count[bit_len]
    cmp r9d, eax
    jb .emit_sym
    sub r9d, eax                ; d -= c
    add r10d, eax               ; sym_idx += c
    cmp r11d, 30
    jae .err                    ; EOS or invalid 30+ bit code
    dec dh
    jnz .bit_loop
    jmp .byte_loop

.emit_sym:
    cmp r8, r15
    jae .err                    ; destination overflow
    add r10d, r9d
    mov al, [rsi + r10]
    mov [r14 + r8], al
    inc r8
    ; Reset state for next symbol
    xor r9d, r9d
    xor r10d, r10d
    xor r11d, r11d
    mov ebx, 1
    dec dh
    jnz .bit_loop
    jmp .byte_loop

.end_input:
    ; Trailing padding must be 0..7 bits, all 1s
    test r11d, r11d
    jz .ok
    cmp r11d, 7
    ja .err
    test ebx, ebx
    jz .err
.ok:
    mov rax, r8
    jmp .ret
.err:
    mov rax, -1
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal: h2_tls_write_all(rdi=tls, rsi=buf, rdx=len) -> rax (0 ok, -1 err)
; ----------------------------------------------------------------------------
h2_tls_write_all:
    push rbx
    push r12
    push r13
    mov rbx, rdi                ; tls
    mov r12, rsi                ; buf
    mov r13, rdx                ; rem
.loop:
    test r13, r13
    jz .ok
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call tls_write
    test rax, rax
    jle .err
    add r12, rax
    sub r13, rax
    jmp .loop
.ok:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.err:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal: h2_tls_read_exact(rdi=tls, rsi=buf, rdx=len) -> rax (0 ok, -1 err)
; ----------------------------------------------------------------------------
h2_tls_read_exact:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
.loop:
    test r13, r13
    jz .ok
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call tls_read
    test rax, rax
    jle .err
    add r12, rax
    sub r13, rax
    jmp .loop
.ok:
    xor eax, eax
    pop r13
    pop r12
    pop rbx
    ret
.err:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal: h2_send_win_update(rdi=tls, esi=stream_id, edx=increment) -> rax
; ----------------------------------------------------------------------------
h2_send_win_update:
    sub rsp, 24                 ; 13-byte frame + align
    mov byte [rsp + 0], 0x00
    mov byte [rsp + 1], 0x00
    mov byte [rsp + 2], 0x04    ; len = 4
    mov byte [rsp + 3], 0x08    ; type = WINDOW_UPDATE
    mov byte [rsp + 4], 0x00    ; flags = 0
    bswap esi
    mov [rsp + 5], esi          ; stream_id (BE)
    and edx, 0x7FFFFFFF
    bswap edx
    mov [rsp + 9], edx          ; increment (31-bit BE)
    mov rsi, rsp
    mov edx, 13
    call h2_tls_write_all
    add rsp, 24
    ret

; ----------------------------------------------------------------------------
; Internal: hpack_encode_int(rdi=dst, esi=first_byte_high, edx=prefix_bits, rcx=val)
; -> rax = new_dst
; ----------------------------------------------------------------------------
hpack_encode_int:
    mov r8, rcx                 ; val
    mov ecx, edx
    mov eax, 1
    shl eax, cl
    dec eax                     ; mask = (1 << prefix_bits) - 1
    cmp r8, rax
    jae .multi
    mov eax, r8d
    or eax, esi
    mov [rdi], al
    inc rdi
    mov rax, rdi
    ret
.multi:
    or esi, eax
    mov [rdi], sil
    inc rdi
    sub r8, rax
.lp:
    cmp r8, 128
    jb .last
    mov eax, r8d
    and eax, 0x7F
    or eax, 0x80
    mov [rdi], al
    inc rdi
    shr r8, 7
    jmp .lp
.last:
    mov [rdi], r8b
    inc rdi
    mov rax, rdi
    ret

; ----------------------------------------------------------------------------
; Internal: hpack_encode_str(rdi=dst, rsi=str, rdx=len) -> rax = new_dst
; Encodes raw HPACK string (H=0, 7-bit prefix length + bytes).
; ----------------------------------------------------------------------------
hpack_encode_str:
    push rbx
    push r12
    push r13
    mov r12, rsi                ; str
    mov r13, rdx                ; len
    xor esi, esi                ; H=0
    mov edx, 7                  ; 7-bit prefix
    mov rcx, r13
    call hpack_encode_int
    mov rbx, rax                ; dst after len
    test r13, r13
    jz .done
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    add rbx, r13
.done:
    mov rax, rbx
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal: hpack_decode_int(rdi=ptr, rsi=end, edx=prefix_bits)
; -> rax = value (or -1 on error), rdx = new_ptr
; ----------------------------------------------------------------------------
hpack_decode_int:
    cmp rdi, rsi
    jae .err
    mov ecx, edx
    mov r8d, 1
    shl r8d, cl
    dec r8d                     ; mask = (1 << prefix_bits) - 1
    movzx eax, byte [rdi]
    inc rdi
    and eax, r8d
    cmp eax, r8d
    jb .ok
    xor r9d, r9d                ; shift = 0
.lp:
    cmp rdi, rsi
    jae .err
    cmp r9d, 28
    ja .err
    movzx r10d, byte [rdi]
    inc rdi
    mov r11d, r10d
    and r11d, 0x7F
    mov ecx, r9d
    shl r11, cl
    add rax, r11
    add r9d, 7
    test r10d, 0x80
    jnz .lp
.ok:
    mov rdx, rdi
    ret
.err:
    mov rax, -1
    mov rdx, rdi
    ret

; ----------------------------------------------------------------------------
; Internal: hpack_decode_str(rdi=ptr, rsi=end, rdx=dst, rcx=dst_cap)
; -> rax = decoded_len (or -1 on error), rdx = new_ptr
; ----------------------------------------------------------------------------
hpack_decode_str:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp rdi, rsi
    jae .err
    mov r12, rsi                ; end
    mov r13, rdx                ; dst
    mov r14, rcx                ; dst_cap
    movzx ebx, byte [rdi]
    shr ebx, 7                  ; ebx = H flag (0 or 1)
    mov edx, 7
    call hpack_decode_int       ; rax = wire len, rdx = data start
    test rax, rax
    js .err
    mov r15, rdx                ; data start
    lea rcx, [r15 + rax]        ; after_ptr
    cmp rcx, r12
    ja .err
    push rcx                    ; save after_ptr (stack aligned: 5 pushes + 1 push = 48B)
    test ebx, ebx
    jnz .huff
    ; Raw string literal (clamp copy to dst_cap if giant header)
    mov rbx, rax
    cmp rbx, r14
    jbe .raw_ok
    mov rbx, r14
.raw_ok:
    mov rdi, r13
    mov rsi, r15
    mov rdx, rbx
    call mem_copy
    mov rax, rbx
    pop rdx                     ; after_ptr
    jmp .ret
.huff:
    mov rdi, r15
    mov rsi, rax
    mov rdx, r13
    mov rcx, r14
    call hpack_huffman_decode
    pop rdx                     ; after_ptr
    jmp .ret
.err:
    mov rax, -1
    mov rdx, rdi
.ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal: hpack_dyntab_evict_to(rdi=h2_ptr, esi=target_max_bytes)
; Evicts oldest dynamic table entries until DYNTAB_LEN <= target_max_bytes.
; ----------------------------------------------------------------------------
hpack_dyntab_evict_to:
    mov r8, [rdi + H2CONN_DYNTAB_PTR]
    test r8, r8
    jz .done
    mov ecx, [rdi + H2CONN_DYNTAB_CNT]
    mov edx, [rdi + H2CONN_DYNTAB_LEN]
    mov r9d, [r8 + DT_HEAD]
.lp:
    test ecx, ecx
    jz .store
    cmp edx, esi
    jbe .store
    ; Oldest slot = (head - (cnt - 1)) & 255
    mov eax, r9d
    sub eax, ecx
    inc eax
    and eax, 255
    shl eax, 4                  ; * DT_ENT_SIZE (16)
    sub edx, [r8 + DT_DESCS + rax + DT_ENT_RFCSZ]
    dec ecx
    jmp .lp
.store:
    mov [rdi + H2CONN_DYNTAB_CNT], ecx
    mov [rdi + H2CONN_DYNTAB_LEN], edx
    test ecx, ecx
    jnz .done
    mov dword [r8 + DT_POOL_POS], 0
.done:
    ret

; ----------------------------------------------------------------------------
; Internal: hpack_dyntab_insert(rdi=h2_ptr, rsi=name, rdx=nlen, rcx=val, r8=vlen)
; Inserts (name, val) into HPACK dynamic table per RFC 7541 Section 4.4.
; ----------------------------------------------------------------------------
hpack_dyntab_insert:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16                 ; [0]=val, [8]=vlen

    mov rbx, rdi                ; h2
    mov r12, rsi                ; name
    mov r13, rdx                ; nlen
    mov [rsp + 0], rcx          ; val
    mov [rsp + 8], r8           ; vlen

    mov r14, [rbx + H2CONN_DYNTAB_PTR]
    test r14, r14
    jz .done

    ; rfc_size = nlen + vlen + 32
    lea r15, [r13 + r8 + 32]
    mov eax, [rbx + H2CONN_DYNTAB_CAP]
    cmp r15, rax
    jbe .fits
    ; Oversized entry empties dynamic table (RFC 7541 4.4)
    mov dword [rbx + H2CONN_DYNTAB_CNT], 0
    mov dword [rbx + H2CONN_DYNTAB_LEN], 0
    mov dword [r14 + DT_POOL_POS], 0
    jmp .done

.fits:
    ; Evict until DYNTAB_LEN + rfc_size <= DYNTAB_CAP
    mov esi, eax
    sub esi, r15d
    mov rdi, rbx
    call hpack_dyntab_evict_to

    ; Also cap entry count at 255
    cmp dword [rbx + H2CONN_DYNTAB_CNT], 255
    jb .chk_pool
    mov ecx, [rbx + H2CONN_DYNTAB_CNT]
    mov eax, [r14 + DT_HEAD]
    sub eax, ecx
    inc eax
    and eax, 255
    shl eax, 4
    mov edx, [r14 + DT_DESCS + rax + DT_ENT_RFCSZ]
    sub [rbx + H2CONN_DYNTAB_LEN], edx
    dec dword [rbx + H2CONN_DYNTAB_CNT]

.chk_pool:
    ; Check if string pool needs compaction
    mov eax, [r14 + DT_POOL_POS]
    mov rcx, [rsp + 8]          ; vlen
    lea rdx, [rax + r13]
    add rdx, rcx
    cmp rdx, DT_POOL_LIMIT
    jbe .pool_ready

    ; Compact live entries' strings (<= 4064 bytes total) through DT_COMPACT_TMP
    xor eax, eax                ; compact_off = 0
    mov ecx, [rbx + H2CONN_DYNTAB_CNT]
    xor edx, edx                ; k = 0..cnt-1
.cmp_lp:
    cmp edx, ecx
    jae .cmp_back
    mov r8d, [r14 + DT_HEAD]
    sub r8d, edx
    and r8d, 255
    shl r8d, 4
    lea r9, [r14 + DT_DESCS + r8]
    mov esi, [r9 + DT_ENT_OFF]
    movzx r10d, word [r9 + DT_ENT_NLEN]
    movzx r11d, word [r9 + DT_ENT_VLEN]
    add r10d, r11d              ; total bytes for entry
    mov [r9 + DT_ENT_OFF], eax  ; new offset
    push rax
    push rcx
    push rdx
    push r10
    lea rdi, [r14 + DT_COMPACT_TMP + rax]
    lea rsi, [r14 + DT_POOL + rsi]
    mov rdx, r10
    call mem_copy
    pop r10
    pop rdx
    pop rcx
    pop rax
    add eax, r10d
    inc edx
    jmp .cmp_lp
.cmp_back:
    sub rsp, 8
    push rax
    lea rdi, [r14 + DT_POOL]
    lea rsi, [r14 + DT_COMPACT_TMP]
    mov rdx, rax
    call mem_copy
    pop rax
    add rsp, 8
    mov [r14 + DT_POOL_POS], eax

.pool_ready:
    ; Advance head = (head + 1) & 255
    mov eax, [r14 + DT_HEAD]
    inc eax
    and eax, 255
    mov [r14 + DT_HEAD], eax

    ; Fill descriptor
    shl eax, 4
    lea r9, [r14 + DT_DESCS + rax]
    mov edx, [r14 + DT_POOL_POS]
    mov [r9 + DT_ENT_OFF], edx
    mov [r9 + DT_ENT_NLEN], r13w
    mov rax, [rsp + 8]
    mov [r9 + DT_ENT_VLEN], ax
    mov [r9 + DT_ENT_RFCSZ], r15d

    ; Copy name & value into string pool
    lea rdi, [r14 + DT_POOL + rdx]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    lea rdi, [rax + r13]
    mov rsi, [rsp + 0]          ; val
    mov rdx, [rsp + 8]          ; vlen
    call mem_copy

    mov rax, r13
    add rax, [rsp + 8]
    add [r14 + DT_POOL_POS], eax
    inc dword [rbx + H2CONN_DYNTAB_CNT]
    add [rbx + H2CONN_DYNTAB_LEN], r15d

.done:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal: hpack_lookup(rdi=h2_ptr, rsi=index, rdx=out_name_ptr, rcx=out_nlen_ptr,
;                        r8=out_val_ptr, r9=out_vlen_ptr) -> rax (0 ok, -1 err)
; Looks up 1-based HPACK index in static (1..61) or dynamic (62..) table.
; ----------------------------------------------------------------------------
hpack_lookup:
    test rsi, rsi
    jz .err
    cmp rsi, 61
    ja .dyn
    ; Static table lookup
    dec rsi
    lea rax, [rel hpack_st_offs]
    movzx eax, word [rax + rsi*2]
    lea r10, [rel hpack_st_data]
    add r10, rax
    movzx r11d, byte [r10]      ; nlen
    inc r10
    mov [rdx], r10              ; name_ptr
    mov [rcx], r11              ; nlen
    add r10, r11
    movzx r11d, byte [r10]      ; vlen
    inc r10
    test r8, r8
    jz .ok
    mov [r8], r10               ; val_ptr
    mov [r9], r11               ; vlen
.ok:
    xor eax, eax
    ret
.dyn:
    sub rsi, 62                 ; k = 0..cnt-1
    mov eax, [rdi + H2CONN_DYNTAB_CNT]
    cmp rsi, rax
    jae .err
    mov r10, [rdi + H2CONN_DYNTAB_PTR]
    test r10, r10
    jz .err
    mov eax, [r10 + DT_HEAD]
    sub eax, esi
    and eax, 255
    shl eax, 4
    lea r11, [r10 + DT_DESCS + rax]
    mov eax, [r11 + DT_ENT_OFF]
    lea rax, [r10 + DT_POOL + rax]
    mov [rdx], rax              ; name_ptr
    movzx r10d, word [r11 + DT_ENT_NLEN]
    mov [rcx], r10              ; nlen
    test r8, r8
    jz .ok
    add rax, r10
    mov [r8], rax               ; val_ptr
    movzx r10d, word [r11 + DT_ENT_VLEN]
    mov [r9], r10               ; vlen
    xor eax, eax
    ret
.err:
    mov rax, -1
    ret

; ----------------------------------------------------------------------------
; Internal: h2_apply_header(rdi=resp_or_null, rsi=st_ptr_or_null,
;                           rdx=name, rcx=nlen, r8=val, r9=vlen)
; Extracts :status, location, content-type, content-encoding into HttpResponse.
; ----------------------------------------------------------------------------
h2_apply_header:
    test rdi, rdi
    jz .ret_fast
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16                 ; [0]=tmp_num
    mov rbx, rdi                ; resp
    mov r12, rsi                ; st_ptr
    mov r13, rdx                ; name
    mov r14, rcx                ; nlen
    mov r15, r8                 ; val
    mov [rsp + 8], r9           ; vlen

    ; 1. ":status" (7)
    cmp r14, 7
    jne .chk_loc
    mov rdi, r13
    mov rsi, 7
    lea rdx, [rel h2_hdr_status]
    mov ecx, 7
    call str_eq_ci
    test rax, rax
    jz .done
    mov rdi, r15
    mov rsi, [rsp + 8]
    lea rdx, [rsp + 0]
    call dec_to_i64
    mov eax, [rsp + 0]
    mov [rbx + RESP_STATUS], eax
    jmp .done

.chk_loc:
    ; 2. "location" (8)
    cmp r14, 8
    jne .chk_ctype
    mov rdi, r13
    mov rsi, 8
    lea rdx, [rel h2_hdr_location]
    mov ecx, 8
    call str_eq_ci
    test rax, rax
    jz .done
    mov rcx, [rsp + 8]
    cmp rcx, URL_MAX_LEN - 1
    jb .loc_ok
    mov rcx, URL_MAX_LEN - 1
.loc_ok:
    mov r14, rcx
    lea rdi, [rbx + RESP_FINAL_URL]
    mov rsi, r15
    mov rdx, r14
    call mem_copy
    mov byte [rbx + RESP_FINAL_URL + r14], 0
    mov [rbx + RESP_FINAL_URL_LEN], r14d
    jmp .done

.chk_ctype:
    ; 3. "content-type" (12)
    cmp r14, 12
    jne .chk_ce
    mov rdi, r13
    mov rsi, 12
    lea rdx, [rel h2_hdr_ctype]
    mov ecx, 12
    call str_eq_ci
    test rax, rax
    jz .done
    mov rcx, [rsp + 8]
    cmp rcx, CTYPE_MAX_LEN - 1
    jb .ct_ok
    mov rcx, CTYPE_MAX_LEN - 1
.ct_ok:
    mov r14, rcx
    lea rdi, [rbx + RESP_CTYPE]
    mov rsi, r15
    mov rdx, r14
    call mem_copy
    mov byte [rbx + RESP_CTYPE + r14], 0
    mov [rbx + RESP_CTYPE_LEN], r14d
    jmp .done

.chk_ce:
    ; 4. "content-encoding" (16)
    cmp r14, 16
    jne .done
    mov rdi, r13
    mov rsi, 16
    lea rdx, [rel h2_hdr_ce]
    mov ecx, 16
    call str_eq_ci
    test rax, rax
    jz .done
    test r12, r12
    jz .done
    mov rdi, r15
    mov rsi, [rsp + 8]
    lea rdx, [rel h2_tok_br]
    mov ecx, 2
    call str_find_substr_ci
    test rax, rax
    js .chk_gzip
    mov dword [r12 + ST_ENC], 3
    jmp .done
.chk_gzip:
    mov rdi, r15
    mov rsi, [rsp + 8]
    lea rdx, [rel h2_tok_gzip]
    mov ecx, 4
    call str_find_substr_ci
    test rax, rax
    js .chk_deflate
    mov dword [r12 + ST_ENC], 1
    jmp .done
.chk_deflate:
    mov rdi, r15
    mov rsi, [rsp + 8]
    lea rdx, [rel h2_tok_deflate]
    mov ecx, 7
    call str_find_substr_ci
    test rax, rax
    js .done
    mov dword [r12 + ST_ENC], 2

.done:
    add rsp, 16
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_fast:
    ret

; ----------------------------------------------------------------------------
; Internal: hpack_decode_block(rdi=h2, rsi=blk, rdx=blk_len, rcx=scratch,
;                              r8=resp_or_null, r9=st_or_null) -> rax (0 ok, -1 err)
; Decodes a complete RFC 7541 header block, updating dynamic table & response.
; ----------------------------------------------------------------------------
%define HB_H2       0
%define HB_END      8
%define HB_SCRATCH  16
%define HB_RESP     24
%define HB_ST       32
%define HB_NPTR     40
%define HB_NLEN     48
%define HB_VPTR     56
%define HB_VLEN     64
%define HB_INDEXING 72
%define HB_FRAME    88

hpack_decode_block:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, HB_FRAME

    mov [rsp + HB_H2], rdi
    mov r12, rsi                ; cur ptr
    lea rax, [rsi + rdx]
    mov [rsp + HB_END], rax
    mov [rsp + HB_SCRATCH], rcx
    mov [rsp + HB_RESP], r8
    mov [rsp + HB_ST], r9

.loop:
    cmp r12, [rsp + HB_END]
    jae .ok
    movzx eax, byte [r12]

    ; Case 1: Indexed Header Field (1xxxxxxx)
    test eax, 0x80
    jz .chk_inc_idx
    mov rdi, r12
    mov rsi, [rsp + HB_END]
    mov edx, 7
    call hpack_decode_int
    test rax, rax
    jle .err                    ; index 0 or error
    mov r12, rdx
    mov rdi, [rsp + HB_H2]
    mov rsi, rax
    lea rdx, [rsp + HB_NPTR]
    lea rcx, [rsp + HB_NLEN]
    lea r8,  [rsp + HB_VPTR]
    lea r9,  [rsp + HB_VLEN]
    call hpack_lookup
    test rax, rax
    js .err
    mov rdi, [rsp + HB_RESP]
    mov rsi, [rsp + HB_ST]
    mov rdx, [rsp + HB_NPTR]
    mov rcx, [rsp + HB_NLEN]
    mov r8,  [rsp + HB_VPTR]
    mov r9,  [rsp + HB_VLEN]
    call h2_apply_header
    jmp .loop

.chk_inc_idx:
    ; Case 2: Literal with Incremental Indexing (01xxxxxx)
    test eax, 0x40
    jz .chk_size_upd
    mov dword [rsp + HB_INDEXING], 1
    mov edx, 6
    jmp .decode_literal

.chk_size_upd:
    ; Case 3: Dynamic Table Size Update (001xxxxx)
    test eax, 0x20
    jz .lit_no_idx
    mov rdi, r12
    mov rsi, [rsp + HB_END]
    mov edx, 5
    call hpack_decode_int
    test rax, rax
    js .err
    mov r12, rdx
    cmp rax, H2_DYNTAB_MAX_RFC
    jbe .sz_ok
    mov rax, H2_DYNTAB_MAX_RFC
.sz_ok:
    mov rdi, [rsp + HB_H2]
    mov [rdi + H2CONN_DYNTAB_CAP], eax
    mov esi, eax
    call hpack_dyntab_evict_to
    jmp .loop

.lit_no_idx:
    ; Case 4: Literal without Indexing (0000xxxx) / Never Indexed (0001xxxx)
    mov dword [rsp + HB_INDEXING], 0
    mov edx, 4

.decode_literal:
    mov rdi, r12
    mov rsi, [rsp + HB_END]
    call hpack_decode_int       ; rax = name index (0 if literal name), rdx = new_ptr
    test rax, rax
    js .err
    mov r12, rdx
    mov r13, [rsp + HB_SCRATCH]
    lea r14, [r13 + H2_NAME_BUF_OFF]    ; name_buf
    lea r15, [r13 + H2_VAL_BUF_OFF]     ; val_buf

    test rax, rax
    jz .lit_name
    ; Indexed name -> copy into name_buf (safe against dynamic table eviction!)
    mov rdi, [rsp + HB_H2]
    mov rsi, rax
    lea rdx, [rsp + HB_NPTR]
    lea rcx, [rsp + HB_NLEN]
    xor r8d, r8d
    xor r9d, r9d
    call hpack_lookup
    test rax, rax
    js .err
    mov rbx, [rsp + HB_NLEN]
    cmp rbx, H2_KV_BUF_CAP
    jbe .n_ok
    mov rbx, H2_KV_BUF_CAP
.n_ok:
    mov rdi, r14
    mov rsi, [rsp + HB_NPTR]
    mov rdx, rbx
    call mem_copy
    mov [rsp + HB_NLEN], rbx
    jmp .dec_val

.lit_name:
    mov rdi, r12
    mov rsi, [rsp + HB_END]
    mov rdx, r14
    mov ecx, H2_KV_BUF_CAP
    call hpack_decode_str
    test rax, rax
    js .err
    mov [rsp + HB_NLEN], rax
    mov r12, rdx

.dec_val:
    mov rdi, r12
    mov rsi, [rsp + HB_END]
    mov rdx, r15
    mov ecx, H2_KV_BUF_CAP
    call hpack_decode_str
    test rax, rax
    js .err
    mov [rsp + HB_VLEN], rax
    mov r12, rdx

    ; Insert into dynamic table if Incremental Indexing
    cmp dword [rsp + HB_INDEXING], 0
    je .apply_lit
    mov rdi, [rsp + HB_H2]
    mov rsi, r14
    mov rdx, [rsp + HB_NLEN]
    mov rcx, r15
    mov r8,  [rsp + HB_VLEN]
    call hpack_dyntab_insert

.apply_lit:
    mov rdi, [rsp + HB_RESP]
    mov rsi, [rsp + HB_ST]
    mov rdx, r14
    mov rcx, [rsp + HB_NLEN]
    mov r8,  r15
    mov r9,  [rsp + HB_VLEN]
    call h2_apply_header
    jmp .loop

.ok:
    xor eax, eax
    jmp .ret
.err:
    mov rax, -1
.ret:
    add rsp, HB_FRAME
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; h2_init_conn(rdi=h2_ptr, rsi=tls_conn_ptr) -> rax (0 ok, -1 err)
; Initializes HTTP/2 connection, allocates 64 KB HPACK dynamic table, sends
; client connection preface + initial SETTINGS + connection WINDOW_UPDATE.
; ----------------------------------------------------------------------------
h2_init_conn:
    push rbx
    push r12
    sub rsp, 8                  ; 16-byte align
    test rdi, rdi
    jz .fail
    test rsi, rsi
    jz .fail
    mov rbx, rdi                ; h2_ptr
    mov r12, rsi                ; tls_conn_ptr

    ; Zero H2Conn (64 bytes)
    mov rdi, rbx
    mov esi, H2CONN_SIZE
    call mem_zero

    mov [rbx + H2CONN_TLS_PTR], r12
    mov dword [rbx + H2CONN_NEXT_STREAM], 1
    mov dword [rbx + H2CONN_PEER_WIN], 65535
    mov dword [rbx + H2CONN_LOCAL_WIN], 65535
    mov dword [rbx + H2CONN_MAX_FRAME], 16384
    mov dword [rbx + H2CONN_DYNTAB_CAP], H2_DYNTAB_MAX_RFC

    ; Allocate 64 KB dynamic table
    mov edi, H2_DYNTAB_ALLOC
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + H2CONN_DYNTAB_PTR], rax
    mov dword [rax + DT_HEAD], 0
    mov dword [rax + DT_POOL_POS], 0

    ; Send preface + SETTINGS + WINDOW_UPDATE in a single TLS record
    mov rdi, r12
    lea rsi, [rel h2_client_init_blob]
    mov edx, h2_client_init_len
    call h2_tls_write_all
    test rax, rax
    js .fail_free

    mov dword [rbx + H2CONN_ACTIVE], 1
    xor eax, eax
    jmp .ret

.fail_free:
    mov rdi, [rbx + H2CONN_DYNTAB_PTR]
    mov esi, H2_DYNTAB_ALLOC
    call mem_free_pages
    mov qword [rbx + H2CONN_DYNTAB_PTR], 0
.fail:
    mov rax, -1
.ret:
    add rsp, 8
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; h2_close_conn(rdi=h2_ptr)
; Frees HPACK dynamic table and marks HTTP/2 connection inactive.
; ----------------------------------------------------------------------------
h2_close_conn:
    test rdi, rdi
    jz .done
    push rbx
    mov rbx, rdi
    mov rdi, [rbx + H2CONN_DYNTAB_PTR]
    test rdi, rdi
    jz .clear
    mov esi, H2_DYNTAB_ALLOC
    call mem_free_pages
.clear:
    mov qword [rbx + H2CONN_DYNTAB_PTR], 0
    mov dword [rbx + H2CONN_ACTIVE], 0
    mov dword [rbx + H2CONN_DYNTAB_CNT], 0
    mov dword [rbx + H2CONN_DYNTAB_LEN], 0
    pop rbx
.done:
    ret

; ----------------------------------------------------------------------------
; Internal: h2_finalize_stream(rdi=h2, rsi=req, rdx=st_ptr)
; Decompresses gzip/deflate body if needed, NUL-terminates, populates telemetry.
; ----------------------------------------------------------------------------
h2_finalize_stream:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [0]=dec_len, [8]=dec_buf, [16]=dec_cap

    mov rbx, rdi                ; h2
    mov r12, rsi                ; req
    mov r13, rdx                ; st_ptr
    mov r14, [r12 + H2REQ_RESP_PTR]

    ; Decompress if Content-Encoding was br (3), gzip (1), or deflate (2)
    mov eax, [r13 + ST_ENC]
    test eax, eax
    jz .nul_term
    mov rcx, [r14 + RESP_BODY_LEN]
    test rcx, rcx
    jz .nul_term

    cmp eax, 3
    jne .dec_gz_def

    ; Brotli (Content-Encoding: br)
    mov rdi, [r14 + RESP_BODY_PTR]
    mov rsi, [r14 + RESP_BODY_LEN]
    lea rdx, [rsp + 8]          ; &dec_buf
    lea rcx, [rsp + 0]          ; &dec_len
    lea r8,  [rsp + 16]         ; &dec_cap
    call brotli_decompress
    test rax, rax
    js .nul_term
    mov rdi, [r14 + RESP_BODY_PTR]
    mov rsi, [r14 + RESP_BODY_CAP]
    call mem_free_pages
    mov rax, [rsp + 8]
    mov [r14 + RESP_BODY_PTR], rax
    mov rax, [rsp + 16]
    mov [r14 + RESP_BODY_CAP], rax
    mov rax, [rsp + 0]
    mov [r14 + RESP_BODY_LEN], rax
    mov dword [r14 + RESP_USED_BR], 1
    jmp .nul_term

.dec_gz_def:
    ; Estimate output buffer: max(body_len * 8, 512 KB), capped at 4 MB
    lea r15, [rcx * 8]
    cmp r15, 512 * 1024
    jae .cap_chk
    mov r15, 512 * 1024
.cap_chk:
    cmp r15, H2_BODY_MAX_CAP
    jbe .cap_align
    mov r15, H2_BODY_MAX_CAP
.cap_align:
    add r15, 4095
    and r15, ~4095

.dec_try:
    mov rdi, r15
    call mem_alloc_pages
    test rax, rax
    jz .nul_term
    mov [rsp + 8], rax          ; dec_buf
    mov r9, rax

    mov rdi, [r14 + RESP_BODY_PTR]
    mov rsi, [r14 + RESP_BODY_LEN]
    mov rdx, r9
    lea rcx, [r15 - 1]
    lea r8, [rsp + 0]           ; &dec_len
    cmp dword [r13 + ST_ENC], 1
    je .do_gzip
    call inflate_zlib
    test rax, rax
    jns .dec_ok
    mov rdi, [r14 + RESP_BODY_PTR]
    mov rsi, [r14 + RESP_BODY_LEN]
    mov rdx, [rsp + 8]
    lea rcx, [r15 - 1]
    lea r8, [rsp + 0]
    call inflate_raw
    test rax, rax
    jns .dec_ok
    jmp .dec_retry
.do_gzip:
    call inflate_gzip
    test rax, rax
    jns .dec_ok

.dec_retry:
    mov rdi, [rsp + 8]
    mov rsi, r15
    call mem_free_pages
    cmp r15, H2_BODY_MAX_CAP
    jae .nul_term
    mov r15, H2_BODY_MAX_CAP
    jmp .dec_try

.dec_ok:
    mov rdi, [r14 + RESP_BODY_PTR]
    mov rsi, [r14 + RESP_BODY_CAP]
    call mem_free_pages
    mov rax, [rsp + 8]
    mov [r14 + RESP_BODY_PTR], rax
    mov [r14 + RESP_BODY_CAP], r15
    mov rax, [rsp + 0]
    mov [r14 + RESP_BODY_LEN], rax

.nul_term:
    mov rax, [r14 + RESP_BODY_PTR]
    test rax, rax
    jz .chk_redir
    mov rcx, [r14 + RESP_BODY_LEN]
    cmp rcx, [r14 + RESP_BODY_CAP]
    jae .chk_redir
    mov byte [rax + rcx], 0

.chk_redir:
    ; Preserve Location in RESP_FINAL_URL only for redirect statuses (301/302/303/307/308)
    mov eax, [r14 + RESP_STATUS]
    cmp eax, 301
    je .set_meta
    cmp eax, 302
    je .set_meta
    cmp eax, 303
    je .set_meta
    cmp eax, 307
    je .set_meta
    cmp eax, 308
    je .set_meta
    mov dword [r14 + RESP_FINAL_URL_LEN], 0
    mov byte [r14 + RESP_FINAL_URL], 0

.set_meta:
    mov rcx, [rbx + H2CONN_TLS_PTR]
    mov dword [r14 + RESP_USED_TLS], 1
    mov dword [r14 + RESP_USED_H2], 1
    mov eax, [rcx + TLS_CERT_VERIFIED]
    mov [r14 + RESP_CERT_VERIFIED], eax
    mov eax, [rcx + TLS_HS_US]
    mov [r14 + RESP_TLS_US], eax
    mov dword [r12 + H2REQ_DONE], 1

    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal: h2_find_stream(rdi=reqs_arr, esi=req_count, edx=stream_id) -> rax=idx or -1
; Finds an unfinished stream matching stream_id.
; ----------------------------------------------------------------------------
h2_find_stream:
    xor ecx, ecx
.lp:
    cmp ecx, esi
    jae .not_found
    imul rax, rcx, H2REQ_SIZE
    cmp [rdi + rax + H2REQ_STREAM_ID], edx
    jne .next
    cmp dword [rdi + rax + H2REQ_DONE], 0
    jne .not_found
    mov rax, rcx
    ret
.next:
    inc ecx
    jmp .lp
.not_found:
    mov rax, -1
    ret

; ----------------------------------------------------------------------------
; h2_fetch_multi(rdi=h2_ptr, rsi=host_ptr, rdx=host_len, rcx=reqs_arr, r8=req_count) -> rax
; Concurrently sends req_count (1..32) HTTP/2 requests and demultiplexes all responses.
; Returns 0 if at least 1 stream succeeded, -1 on transport error.
; ----------------------------------------------------------------------------
%define FM_H2           48      ; qword
%define FM_TLS          56      ; qword
%define FM_HOST_PTR     64      ; qword
%define FM_HOST_LEN     72      ; qword
%define FM_REQS         80      ; qword
%define FM_SCRATCH      88      ; qword (128 KB mmap)
%define FM_COUNT        96      ; dword
%define FM_REMAINING    100     ; dword
%define FM_CONN_UNACKED 104     ; dword
%define FM_CONT_SID     108     ; dword
%define FM_CONT_END     112     ; dword
%define FM_CONT_LEN     116     ; dword
%define FM_FLEN         120     ; dword
%define FM_FTYPE        124     ; dword
%define FM_FFLAGS       128     ; dword
%define FM_FSID         132     ; dword
%define FM_HDR9         152     ; 16 bytes (9B frame header + ping buf)
%define FM_PING17       176     ; 24 bytes (17B PING ACK)
%define FM_NUM_STR      208     ; 32 bytes (decimal Content-Length)
%define FM_STREAMS      720     ; 32 * 16 = 512 bytes (per-stream state)
%define FM_FRAME        680     ; 40 + 680 = 720 (divisible by 16)

h2_fetch_multi:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, FM_FRAME

    mov qword [rbp - FM_SCRATCH], 0
    test rdi, rdi
    jz .fail
    cmp dword [rdi + H2CONN_ACTIVE], 1
    jne .fail
    test rcx, rcx
    jz .fail
    test r8, r8
    jz .fail
    cmp r8, H2_MAX_STREAMS
    ja .fail

    mov [rbp - FM_H2], rdi
    mov rax, [rdi + H2CONN_TLS_PTR]
    mov [rbp - FM_TLS], rax
    mov [rbp - FM_HOST_PTR], rsi
    mov [rbp - FM_HOST_LEN], rdx
    mov [rbp - FM_REQS], rcx
    mov [rbp - FM_COUNT], r8d
    mov [rbp - FM_REMAINING], r8d
    mov dword [rbp - FM_CONN_UNACKED], 0
    mov dword [rbp - FM_CONT_SID], 0
    mov dword [rbp - FM_CONT_END], 0
    mov dword [rbp - FM_CONT_LEN], 0

    ; Zero per-stream state array
    lea rdi, [rbp - FM_STREAMS]
    mov esi, H2_MAX_STREAMS * ST_SIZE
    call mem_zero

    ; Allocate 128 KB scratch buffer
    mov edi, H2_SCRATCH_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbp - FM_SCRATCH], rax

; ============================================================================
; Phase A: Send ALL req_count requests concurrently
; ============================================================================
    xor r12d, r12d              ; i = 0
.send_loop:
    cmp r12d, [rbp - FM_COUNT]
    jae .recv_loop

    imul r13, r12, H2REQ_SIZE
    add r13, [rbp - FM_REQS]    ; r13 = &reqs[i]
    mov r14, [r13 + H2REQ_RESP_PTR]

    ; Zero HttpResponse and allocate initial 64 KB body buffer
    mov rdi, r14
    mov esi, RESP_SIZE
    call mem_zero
    mov edi, H2_BODY_INIT_CAP
    call mem_alloc_pages
    test rax, rax
    jz .transport_err
    mov [r14 + RESP_BODY_PTR], rax
    mov qword [r14 + RESP_BODY_CAP], H2_BODY_INIT_CAP
    mov qword [r14 + RESP_BODY_LEN], 0
    mov qword [r14 + RESP_RAW_WIRE_LEN], 0

    ; Assign odd stream ID
    mov rbx, [rbp - FM_H2]
    mov r15d, [rbx + H2CONN_NEXT_STREAM]
    lea eax, [r15d + 2]
    mov [rbx + H2CONN_NEXT_STREAM], eax
    mov [r13 + H2REQ_STREAM_ID], r15d
    mov dword [r13 + H2REQ_DONE], 0

    ; Build HPACK header block starting at scratch + 9
    mov rbx, [rbp - FM_SCRATCH]
    lea rdi, [rbx + 9]

    ; 1. :method (0x82 GET / 0x83 POST)
    mov al, 0x82
    cmp dword [r13 + H2REQ_METHOD], HTTP_POST
    jne .emit_method
    mov al, 0x83
.emit_method:
    mov [rdi], al
    inc rdi

    ; 2. :scheme https (0x87)
    mov byte [rdi], 0x87
    inc rdi

    ; 3. :path (0x84 if "/" or empty, else literal idx 4 = 0x04 + str)
    mov rsi, [r13 + H2REQ_PATH_PTR]
    mov edx, [r13 + H2REQ_PATH_LEN]
    test edx, edx
    jz .path_root
    cmp edx, 1
    jne .path_lit
    cmp byte [rsi], '/'
    je .path_root
.path_lit:
    mov byte [rdi], 0x04
    inc rdi
    call hpack_encode_str
    mov rdi, rax
    jmp .emit_auth
.path_root:
    mov byte [rdi], 0x84
    inc rdi

.emit_auth:
    ; 4. :authority (literal idx 1 = 0x01 + host)
    mov byte [rdi], 0x01
    inc rdi
    mov rsi, [rbp - FM_HOST_PTR]
    mov rdx, [rbp - FM_HOST_LEN]
    call hpack_encode_str
    mov rdi, rax

    ; 5. Static headers (user-agent, accept, accept-encoding, accept-language)
    lea rsi, [rel h2_static_req_hdrs]
    mov edx, h2_static_req_hdrs_len
    call mem_copy
    lea rdi, [rax + h2_static_req_hdrs_len]

    ; 6. If POST: content-type + content-length
    cmp dword [r13 + H2REQ_METHOD], HTTP_POST
    jne .hdrs_ready
    mov rcx, [rel g_form_ctype_len]
    test rcx, rcx
    jnz .custom_ctype
    lea rsi, [rel h2_post_ctype_hdr]
    mov edx, h2_post_ctype_hdr_len
    call mem_copy
    lea rdi, [rax + h2_post_ctype_hdr_len]
    jmp .ctype_done
.custom_ctype:
    ; literal without indexing, name index 31 (content-type), raw string < 127 bytes
    mov byte [rdi], 0x0F
    mov byte [rdi + 1], 0x10
    mov [rdi + 2], cl
    add rdi, 3
    mov rsi, [rel g_form_ctype]
    mov rdx, rcx
    call mem_copy
    mov rdx, [rel g_form_ctype_len]
    lea rdi, [rax + rdx]
.ctype_done:

    ; content-length (index 28 -> 0x0F, 0x0D)
    mov byte [rdi], 0x0F
    mov byte [rdi + 1], 0x0D
    add rdi, 2
    sub rsp, 8
    push rdi
    mov rdi, [r13 + H2REQ_BODY_LEN]
    lea rsi, [rbp - FM_NUM_STR]
    call u64_to_dec
    pop rdi
    add rsp, 8
    lea rsi, [rbp - FM_NUM_STR]
    mov rdx, rax
    call hpack_encode_str
    mov rdi, rax

.hdrs_ready:
    ; Write 9-byte HEADERS frame header at rbx
    lea rcx, [rbx + 9]
    mov rax, rdi
    sub rax, rcx                ; payload_len
    mov [rbx + 2], al
    shr eax, 8
    mov [rbx + 1], al
    shr eax, 8
    mov [rbx + 0], al
    mov byte [rbx + 3], 0x01    ; type = HEADERS

    ; Flags: END_HEADERS (0x04) | END_STREAM (0x01 if GET or no POST body)
    mov al, 0x05                ; END_HEADERS | END_STREAM
    cmp dword [r13 + H2REQ_METHOD], HTTP_POST
    jne .set_hflags
    cmp qword [r13 + H2REQ_BODY_LEN], 0
    je .set_hflags
    cmp qword [r13 + H2REQ_BODY_PTR], 0
    je .set_hflags
    mov al, 0x04                ; END_HEADERS only (DATA follows)
.set_hflags:
    mov [rbx + 4], al

    mov eax, r15d
    bswap eax
    mov [rbx + 5], eax          ; stream_id (BE)

    ; Send HEADERS frame
    mov rdx, rdi
    sub rdx, rbx                ; total frame bytes (9 + payload_len)
    mov rdi, [rbp - FM_TLS]
    mov rsi, rbx
    call h2_tls_write_all
    test rax, rax
    js .transport_err

    ; Send POST body DATA frame(s) if any
    cmp dword [r13 + H2REQ_METHOD], HTTP_POST
    jne .next_send
    mov r14, [r13 + H2REQ_BODY_LEN]
    test r14, r14
    jz .next_send
    mov r11, [r13 + H2REQ_BODY_PTR]
    test r11, r11
    jz .next_send

.post_data_lp:
    mov rcx, r14
    mov rdx, [rbp - FM_H2]
    mov eax, [rdx + H2CONN_MAX_FRAME]
    cmp rcx, rax
    jbe .pd_sz_ok
    mov rcx, rax
.pd_sz_ok:
    ; Build 9-byte DATA header at FM_HDR9
    lea rdx, [rbp - FM_HDR9]
    mov eax, ecx
    mov [rdx + 2], al
    shr eax, 8
    mov [rdx + 1], al
    shr eax, 8
    mov [rdx + 0], al
    mov byte [rdx + 3], 0x00    ; type = DATA
    mov al, 0x00
    cmp rcx, r14
    jb .pd_flags
    mov al, 0x01                ; END_STREAM on last DATA chunk
.pd_flags:
    mov [rdx + 4], al
    mov eax, r15d
    bswap eax
    mov [rdx + 5], eax

    push r11
    push rcx
    mov rdi, [rbp - FM_TLS]
    lea rsi, [rbp - FM_HDR9]
    mov edx, 9
    call h2_tls_write_all
    pop rcx
    pop r11
    test rax, rax
    js .transport_err

    push r11
    push rcx
    mov rdi, [rbp - FM_TLS]
    mov rsi, r11
    mov rdx, rcx
    call h2_tls_write_all
    pop rcx
    pop r11
    test rax, rax
    js .transport_err

    add r11, rcx
    sub r14, rcx
    jnz .post_data_lp

.next_send:
    inc r12d
    jmp .send_loop

; ============================================================================
; Phase B: Multiplexed Frame Receive Loop
; ============================================================================
.recv_loop:
    cmp dword [rbp - FM_REMAINING], 0
    jle .done_all

    ; Read 9-byte frame header
    mov rdi, [rbp - FM_TLS]
    lea rsi, [rbp - FM_HDR9]
    mov edx, 9
    call h2_tls_read_exact
    test rax, rax
    js .transport_err

    lea rdx, [rbp - FM_HDR9]
    movzx eax, byte [rdx + 0]
    shl eax, 16
    movzx ecx, byte [rdx + 1]
    shl ecx, 8
    or eax, ecx
    movzx ecx, byte [rdx + 2]
    or eax, ecx
    mov [rbp - FM_FLEN], eax    ; 24-bit payload length

    movzx ecx, byte [rdx + 3]
    mov [rbp - FM_FTYPE], ecx
    movzx ecx, byte [rdx + 4]
    mov [rbp - FM_FFLAGS], ecx

    mov ecx, [rdx + 5]
    bswap ecx
    and ecx, 0x7FFFFFFF
    mov [rbp - FM_FSID], ecx

    ; Guard frame payload size <= 64 KB
    cmp eax, H2_FRAME_BUF_CAP
    ja .transport_err
    test eax, eax
    jz .dispatch

    ; Read frame payload into scratch + H2_FRAME_BUF_OFF
    mov rdi, [rbp - FM_TLS]
    mov rsi, [rbp - FM_SCRATCH]
    mov edx, eax
    call h2_tls_read_exact
    test rax, rax
    js .transport_err

.dispatch:
    mov eax, [rbp - FM_FTYPE]
    cmp eax, 0x00
    je .on_data
    cmp eax, 0x01
    je .on_headers
    cmp eax, 0x09
    je .on_continuation
    cmp eax, 0x04
    je .on_settings
    cmp eax, 0x06
    je .on_ping
    cmp eax, 0x08
    je .on_win_update
    cmp eax, 0x03
    je .on_rst_stream
    cmp eax, 0x07
    je .on_goaway
    jmp .recv_loop              ; ignore PRIORITY, PUSH_PROMISE, unknown

; --- SETTINGS (0x04) ---
.on_settings:
    test dword [rbp - FM_FFLAGS], 0x01
    jnz .recv_loop              ; already an ACK
    ; Parse 6-byte (id, val) pairs
    mov r12, [rbp - FM_SCRATCH]
    mov r13d, [rbp - FM_FLEN]
    xor r14d, r14d
.set_lp:
    lea eax, [r14d + 6]
    cmp eax, r13d
    ja .send_set_ack
    movzx eax, word [r12 + r14]
    rol ax, 8                   ; setting id
    mov ecx, [r12 + r14 + 2]
    bswap ecx                   ; setting val
    mov rbx, [rbp - FM_H2]
    cmp eax, 4                  ; SETTINGS_INITIAL_WINDOW_SIZE
    jne .chk_s5
    mov [rbx + H2CONN_PEER_WIN], ecx
    jmp .set_next
.chk_s5:
    cmp eax, 5                  ; SETTINGS_MAX_FRAME_SIZE
    jne .set_next
    cmp ecx, 16384
    jb .set_next
    cmp ecx, H2_FRAME_BUF_CAP
    jbe .s5_ok
    mov ecx, H2_FRAME_BUF_CAP
.s5_ok:
    mov [rbx + H2CONN_MAX_FRAME], ecx
.set_next:
    add r14d, 6
    jmp .set_lp
.send_set_ack:
    mov rdi, [rbp - FM_TLS]
    lea rsi, [rel h2_settings_ack]
    mov edx, 9
    call h2_tls_write_all
    test rax, rax
    js .transport_err
    jmp .recv_loop

; --- PING (0x06) ---
.on_ping:
    test dword [rbp - FM_FFLAGS], 0x01
    jnz .recv_loop
    cmp dword [rbp - FM_FLEN], 8
    jne .recv_loop
    lea rdi, [rbp - FM_PING17]
    mov byte [rdi + 0], 0x00
    mov byte [rdi + 1], 0x00
    mov byte [rdi + 2], 0x08    ; len = 8
    mov byte [rdi + 3], 0x06    ; type = PING
    mov byte [rdi + 4], 0x01    ; flags = ACK
    mov dword [rdi + 5], 0
    mov rsi, [rbp - FM_SCRATCH]
    mov rax, [rsi]
    mov [rdi + 9], rax
    mov rsi, rdi
    mov rdi, [rbp - FM_TLS]
    mov edx, 17
    call h2_tls_write_all
    test rax, rax
    js .transport_err
    jmp .recv_loop

; --- WINDOW_UPDATE (0x08) ---
.on_win_update:
    cmp dword [rbp - FM_FSID], 0
    jne .recv_loop
    cmp dword [rbp - FM_FLEN], 4
    jne .recv_loop
    mov rsi, [rbp - FM_SCRATCH]
    mov eax, [rsi]
    bswap eax
    and eax, 0x7FFFFFFF
    mov rbx, [rbp - FM_H2]
    add [rbx + H2CONN_PEER_WIN], eax
    jmp .recv_loop

; --- RST_STREAM (0x03) ---
.on_rst_stream:
    mov rdi, [rbp - FM_REQS]
    mov esi, [rbp - FM_COUNT]
    mov edx, [rbp - FM_FSID]
    call h2_find_stream
    test rax, rax
    js .recv_loop
    imul rcx, rax, H2REQ_SIZE
    add rcx, [rbp - FM_REQS]
    mov dword [rcx + H2REQ_DONE], 1
    dec dword [rbp - FM_REMAINING]
    jmp .recv_loop

; --- GOAWAY (0x07) ---
.on_goaway:
    mov rbx, [rbp - FM_H2]
    mov dword [rbx + H2CONN_ACTIVE], 0
    ; Mark unfinished streams done and exit loop
    xor ecx, ecx
.ga_lp:
    cmp ecx, [rbp - FM_COUNT]
    jae .done_all
    imul rdx, rcx, H2REQ_SIZE
    add rdx, [rbp - FM_REQS]
    mov dword [rdx + H2REQ_DONE], 1
    inc ecx
    jmp .ga_lp

; --- HEADERS (0x01) ---
.on_headers:
    mov r12, [rbp - FM_SCRATCH] ; p = frame_buf
    mov r13d, [rbp - FM_FLEN]   ; plen = flen
    mov r14d, [rbp - FM_FFLAGS]
    xor r15d, r15d              ; pad_len = 0

    ; Strip PADDED (0x08)
    test r14d, 0x08
    jz .h_chk_prio
    cmp r13d, 1
    jb .recv_loop
    movzx r15d, byte [r12]
    inc r12
    dec r13d
.h_chk_prio:
    ; Strip PRIORITY (0x20)
    test r14d, 0x20
    jz .h_chk_pad
    cmp r13d, 5
    jb .recv_loop
    add r12, 5
    sub r13d, 5
.h_chk_pad:
    cmp r15d, r13d
    ja .recv_loop
    sub r13d, r15d              ; r12..r12+r13 = HPACK block fragment

    ; Check END_HEADERS (0x04)
    test r14d, 0x04
    jnz .decode_hdr_now

    ; Buffer fragment for upcoming CONTINUATION frame(s)
    mov eax, [rbp - FM_FSID]
    mov [rbp - FM_CONT_SID], eax
    mov eax, r14d
    and eax, 0x01
    mov [rbp - FM_CONT_END], eax
    cmp r13d, H2_HDR_BLK_CAP
    jbe .h_cp_ok
    mov r13d, H2_HDR_BLK_CAP
.h_cp_ok:
    mov [rbp - FM_CONT_LEN], r13d
    mov rdi, [rbp - FM_SCRATCH]
    add rdi, H2_HDR_BLK_OFF
    mov rsi, r12
    mov edx, r13d
    call mem_copy
    jmp .recv_loop

.decode_hdr_now:
    ; Find matching stream (may be -1; still decode HPACK to keep dynamic table synced!)
    mov rdi, [rbp - FM_REQS]
    mov esi, [rbp - FM_COUNT]
    mov edx, [rbp - FM_FSID]
    call h2_find_stream
    mov rbx, rax                ; stream idx or -1
    xor r8d, r8d                ; resp = NULL
    xor r9d, r9d                ; st = NULL
    test rbx, rbx
    js .h_do_dec
    imul rcx, rbx, H2REQ_SIZE
    add rcx, [rbp - FM_REQS]
    mov r8, [rcx + H2REQ_RESP_PTR]
    imul r9, rbx, ST_SIZE
    lea r9, [rbp - FM_STREAMS + r9]
    mov dword [r9 + ST_GOT_HDRS], 1
.h_do_dec:
    mov rdi, [rbp - FM_H2]
    mov rsi, r12
    mov edx, r13d
    mov rcx, [rbp - FM_SCRATCH]
    call hpack_decode_block
    test rax, rax
    js .transport_err

    ; If END_STREAM (0x01) set on valid stream, finalize it
    test rbx, rbx
    js .recv_loop
    test dword [rbp - FM_FFLAGS], 0x01
    jz .recv_loop
    mov rdi, [rbp - FM_H2]
    imul rsi, rbx, H2REQ_SIZE
    add rsi, [rbp - FM_REQS]
    imul rdx, rbx, ST_SIZE
    lea rdx, [rbp - FM_STREAMS + rdx]
    call h2_finalize_stream
    dec dword [rbp - FM_REMAINING]
    jmp .recv_loop

; --- CONTINUATION (0x09) ---
.on_continuation:
    mov r13d, [rbp - FM_FLEN]
    mov ecx, [rbp - FM_CONT_LEN]
    mov eax, H2_HDR_BLK_CAP
    sub eax, ecx
    cmp r13d, eax
    jbe .c_cp_ok
    mov r13d, eax
.c_cp_ok:
    mov rdi, [rbp - FM_SCRATCH]
    add rdi, H2_HDR_BLK_OFF
    add rdi, rcx
    mov rsi, [rbp - FM_SCRATCH]
    mov edx, r13d
    call mem_copy
    add [rbp - FM_CONT_LEN], r13d

    test dword [rbp - FM_FFLAGS], 0x04
    jz .recv_loop               ; more CONTINUATION frames follow

    ; Complete header block in H2_HDR_BLK_OFF[0..FM_CONT_LEN)
    mov rdi, [rbp - FM_REQS]
    mov esi, [rbp - FM_COUNT]
    mov edx, [rbp - FM_CONT_SID]
    call h2_find_stream
    mov rbx, rax
    xor r8d, r8d
    xor r9d, r9d
    test rbx, rbx
    js .c_do_dec
    imul rcx, rbx, H2REQ_SIZE
    add rcx, [rbp - FM_REQS]
    mov r8, [rcx + H2REQ_RESP_PTR]
    imul r9, rbx, ST_SIZE
    lea r9, [rbp - FM_STREAMS + r9]
    mov dword [r9 + ST_GOT_HDRS], 1
.c_do_dec:
    mov rdi, [rbp - FM_H2]
    mov rsi, [rbp - FM_SCRATCH]
    add rsi, H2_HDR_BLK_OFF
    mov edx, [rbp - FM_CONT_LEN]
    mov rcx, [rbp - FM_SCRATCH]
    call hpack_decode_block
    mov dword [rbp - FM_CONT_SID], 0
    mov dword [rbp - FM_CONT_LEN], 0
    test rax, rax
    js .transport_err

    test rbx, rbx
    js .recv_loop
    cmp dword [rbp - FM_CONT_END], 0
    je .recv_loop
    mov rdi, [rbp - FM_H2]
    imul rsi, rbx, H2REQ_SIZE
    add rsi, [rbp - FM_REQS]
    imul rdx, rbx, ST_SIZE
    lea rdx, [rbp - FM_STREAMS + rdx]
    call h2_finalize_stream
    dec dword [rbp - FM_REMAINING]
    jmp .recv_loop

; --- DATA (0x00) ---
.on_data:
    mov r12, [rbp - FM_SCRATCH] ; p
    mov r13d, [rbp - FM_FLEN]   ; dlen
    mov r14d, [rbp - FM_FFLAGS]
    mov r15d, r13d              ; full wire frame payload len for flow control

    ; Connection-level flow control window replenishment
    add [rbp - FM_CONN_UNACKED], r15d
    cmp dword [rbp - FM_CONN_UNACKED], 32768
    jb .d_strip_pad
    mov rdi, [rbp - FM_TLS]
    xor esi, esi                ; stream 0
    mov edx, [rbp - FM_CONN_UNACKED]
    mov dword [rbp - FM_CONN_UNACKED], 0
    call h2_send_win_update
    test rax, rax
    js .transport_err

.d_strip_pad:
    test r14d, 0x08
    jz .d_find_st
    cmp r13d, 1
    jb .recv_loop
    movzx eax, byte [r12]       ; pad_len
    inc r12
    dec r13d
    cmp eax, r13d
    ja .recv_loop
    sub r13d, eax               ; unpadded data len

.d_find_st:
    mov rdi, [rbp - FM_REQS]
    mov esi, [rbp - FM_COUNT]
    mov edx, [rbp - FM_FSID]
    call h2_find_stream
    test rax, rax
    js .recv_loop
    mov rbx, rax                ; stream index

    imul rcx, rbx, H2REQ_SIZE
    add rcx, [rbp - FM_REQS]    ; rcx = req
    mov r8, [rcx + H2REQ_RESP_PTR] ; r8 = resp

    test r13d, r13d
    jz .d_chk_end

    ; Grow body buffer if needed (up to 4 MB)
    mov r9, [r8 + RESP_BODY_LEN]
    lea r10, [r9 + r13 + 1]
    mov r11, [r8 + RESP_BODY_CAP]
    cmp r10, r11
    jbe .d_copy
    ; Double capacity until >= r10 or H2_BODY_MAX_CAP
.d_grow_calc:
    cmp r11, H2_BODY_MAX_CAP
    jae .d_clamp
    shl r11, 1
    cmp r11, H2_BODY_MAX_CAP
    jbe .d_grow_chk
    mov r11, H2_BODY_MAX_CAP
.d_grow_chk:
    cmp r11, r10
    jb .d_grow_calc

    sub rsp, 8
    push r8
    push r9
    push r11
    mov rdi, r11
    call mem_alloc_pages
    pop r11
    pop r9
    pop r8
    add rsp, 8
    test rax, rax
    jz .d_clamp
    push rax
    push r8
    push r9
    push r11
    mov rdi, rax
    mov rsi, [r8 + RESP_BODY_PTR]
    mov rdx, r9
    call mem_copy
    mov r8, [rsp + 16]
    mov rdi, [r8 + RESP_BODY_PTR]
    mov rsi, [r8 + RESP_BODY_CAP]
    call mem_free_pages
    pop r11
    pop r9
    pop r8
    pop rax
    mov [r8 + RESP_BODY_PTR], rax
    mov [r8 + RESP_BODY_CAP], r11
    jmp .d_copy

.d_clamp:
    ; Clamp append to remaining cap - 1
    mov rax, [r8 + RESP_BODY_CAP]
    sub rax, r9
    dec rax
    jle .d_flow
    cmp r13, rax
    cmova r13, rax

.d_copy:
    mov rdi, [r8 + RESP_BODY_PTR]
    add rdi, [r8 + RESP_BODY_LEN]
    mov rsi, r12
    mov edx, r13d
    mov r12, r8
    call mem_copy
    add [r12 + RESP_BODY_LEN], r13
    add [r12 + RESP_RAW_WIRE_LEN], r13

.d_flow:
    ; Per-stream WINDOW_UPDATE if not END_STREAM and >= 32 KB un-acked
    test r14d, 0x01
    jnz .d_chk_end
    imul rcx, rbx, ST_SIZE
    lea r9, [rbp - FM_STREAMS + rcx]
    add [r9 + ST_RX_UNACKED], r15d
    cmp dword [r9 + ST_RX_UNACKED], 32768
    jb .d_chk_end
    mov rdi, [rbp - FM_TLS]
    mov esi, [rbp - FM_FSID]
    mov edx, [r9 + ST_RX_UNACKED]
    mov dword [r9 + ST_RX_UNACKED], 0
    call h2_send_win_update
    test rax, rax
    js .transport_err

.d_chk_end:
    test r14d, 0x01
    jz .recv_loop
    mov rdi, [rbp - FM_H2]
    imul rsi, rbx, H2REQ_SIZE
    add rsi, [rbp - FM_REQS]
    imul rdx, rbx, ST_SIZE
    lea rdx, [rbp - FM_STREAMS + rdx]
    call h2_finalize_stream
    dec dword [rbp - FM_REMAINING]
    jmp .recv_loop

; ============================================================================
; Cleanup & Return
; ============================================================================
.transport_err:
    mov rbx, [rbp - FM_H2]
    mov dword [rbx + H2CONN_ACTIVE], 0

.done_all:
    ; Count completed valid streams; free buffers of any unfinished/failed streams
    xor r12d, r12d              ; i = 0
    xor r13d, r13d              ; ok_count = 0
.chk_res_lp:
    cmp r12d, [rbp - FM_COUNT]
    jae .free_scratch
    imul r14, r12, H2REQ_SIZE
    add r14, [rbp - FM_REQS]
    mov r15, [r14 + H2REQ_RESP_PTR]
    cmp dword [r14 + H2REQ_DONE], 1
    jne .free_one
    cmp dword [r15 + RESP_STATUS], 0
    je .free_one
    inc r13d
    jmp .chk_res_next
.free_one:
    mov rdi, [r15 + RESP_BODY_PTR]
    mov rsi, [r15 + RESP_BODY_CAP]
    test rdi, rdi
    jz .chk_res_next
    call mem_free_pages
    mov qword [r15 + RESP_BODY_PTR], 0
    mov qword [r15 + RESP_BODY_LEN], 0
    mov qword [r15 + RESP_BODY_CAP], 0
.chk_res_next:
    inc r12d
    jmp .chk_res_lp

.free_scratch:
    mov rdi, [rbp - FM_SCRATCH]
    test rdi, rdi
    jz .ret_chk
    mov esi, H2_SCRATCH_SIZE
    call mem_free_pages

.ret_chk:
    test r13d, r13d
    jz .fail
    xor eax, eax
    jmp .ret
.fail:
    mov rax, -1
.ret:
    lea rsp, [rbp - 40]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ----------------------------------------------------------------------------
; h2_fetch_one(rdi=h2_ptr, rsi=host_ptr, rdx=host_len, rcx=path_ptr, r8=path_len,
;              r9=out_resp_ptr) -> rax (0 ok, -1 err)
; Convenience wrapper around h2_fetch_multi for a single GET request.
; ----------------------------------------------------------------------------
h2_fetch_one:
    sub rsp, 56                 ; H2REQ_SIZE (48) + 8 align
    mov [rsp + H2REQ_PATH_PTR], rcx
    mov [rsp + H2REQ_PATH_LEN], r8d
    mov dword [rsp + H2REQ_METHOD], HTTP_GET
    mov qword [rsp + H2REQ_BODY_PTR], 0
    mov qword [rsp + H2REQ_BODY_LEN], 0
    mov [rsp + H2REQ_RESP_PTR], r9
    mov dword [rsp + H2REQ_STREAM_ID], 0
    mov dword [rsp + H2REQ_DONE], 0
    mov rcx, rsp
    mov r8d, 1
    call h2_fetch_multi
    add rsp, 56
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
