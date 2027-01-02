; src/net/h3.asm - Pure x86-64 Assembly HTTP/3 (RFC 9114) + QPACK (RFC 9204) Client
; Runs over real QUIC v1 (src/net/quic.asm) with RFC 7541/9204 Huffman decoding,
; gzip/deflate decompression, redirect Location capture, and Cookie jar integration.
; Zero libc, zero external libraries. System V AMD64 ABI.

%include "syscall.inc"
%include "abi.inc"

extern sys_now_us
extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero
extern str_len, str_eq_ci, str_find_substr_ci, u64_to_dec, dec_to_i64, url_parse
extern dns_resolve
extern g_form_ctype, g_form_ctype_len
extern inflate_gzip, inflate_zlib, inflate_raw
extern brotli_decompress
extern hpack_huffman_decode
extern quic_varint_encode, quic_varint_decode
extern quic_connect, quic_stream_send, quic_stream_recv
extern quic_is_cert_verified, quic_is_pq, quic_get_hs_us, quic_close
extern http_cookie_set, http_cookie_get

%define H3_INIT_CAP     (256 * 1024)
%define H3_MAX_CAP      (32 * 1024 * 1024)
%define H3_KV_CAP       4096

; Decoded header classification tags
%define HTAG_NONE       0
%define HTAG_STATUS     1
%define HTAG_LOCATION   2
%define HTAG_CTYPE      3
%define HTAG_CE         4
%define HTAG_SETCOOKIE  5

section .rodata

; HTTP/3 unidirectional control stream init:
;   Stream type 0x00 (Control) + Frame type 0x04 (SETTINGS) + Length 0x00 (empty)
h3_ctrl_stream_blob:
    db 0x00, 0x04, 0x00
H3_CTRL_STREAM_LEN equ $ - h3_ctrl_stream_blob

; Pre-encoded QPACK static request headers (Literal Field Line With Name Reference, T=1):
;   user-agent (95 = 15+80):      0x5F, 0x50, len=119 (<127)
;   accept (29 = 15+14):          0x5F, 0x0E, len=49, "text/html,text/css,image/png,image/jpeg,*/*;q=0.8"
;   accept-encoding (31 = 15+16): 0x5F, 0x10, len=8,  "br, gzip"
;   accept-language (72 = 15+57): 0x5F, 0x39, len=14, "en-US,en;q=0.9"
h3_qpack_static_req:
    db 0x5F, 0x50, (h3_ua_end - h3_ua_str)
h3_ua_str:
    db "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36 Assemblium/0.11.0"
h3_ua_end:
    db 0x5F, 0x0E, 49, "text/html,text/css,image/png,image/jpeg,*/*;q=0.8"
    db 0x5F, 0x10, 8,  "br, gzip"
    db 0x5F, 0x39, 14, "en-US,en;q=0.9"
H3_QPACK_STATIC_REQ_LEN equ $ - h3_qpack_static_req

; Header name literals for literal-name matching
h3_name_status:     db ":status"
h3_name_location:   db "location"
h3_name_ctype:      db "content-type"
h3_name_ce:         db "content-encoding"
h3_name_setcookie:  db "set-cookie"
h3_tok_br:          db "br"
h3_tok_gzip:        db "gzip"
h3_tok_deflate:     db "deflate"

; RFC 9204 Appendix A static table values for response-relevant indices
qst_100: db "100"
qst_103: db "103"
qst_200: db "200"
qst_204: db "204"
qst_206: db "206"
qst_302: db "302"
qst_304: db "304"
qst_400: db "400"
qst_403: db "403"
qst_404: db "404"
qst_421: db "421"
qst_425: db "425"
qst_500: db "500"
qst_503: db "503"
qst_br:  db "br"
qst_gz:  db "gzip"
qst_ct44: db "application/dns-message"
qst_ct45: db "application/javascript"
qst_ct46: db "application/json"
qst_ct47: db "application/x-www-form-urlencoded"
qst_ct48: db "image/gif"
qst_ct49: db "image/jpeg"
qst_ct50: db "image/png"
qst_ct51: db "text/css"
qst_ct52: db "text/html; charset=utf-8"
qst_ct53: db "text/plain"
qst_ct54: db "text/plain;charset=utf-8"

; Compact lookup table for relevant QPACK static indices:
; Entry (8 bytes): db index, db htag, db val_len, db 0, dd (val_ptr - qst_base)
qst_base:
%macro QST_ROW 4
    db %1, %2, %3, 0
    dd (%4 - qst_base)
%endmacro

align 4
qpack_st_table:
    QST_ROW 12, HTAG_LOCATION,  0,  qst_base
    QST_ROW 14, HTAG_SETCOOKIE, 0,  qst_base
    QST_ROW 24, HTAG_STATUS,    3,  qst_103
    QST_ROW 25, HTAG_STATUS,    3,  qst_200
    QST_ROW 26, HTAG_STATUS,    3,  qst_304
    QST_ROW 27, HTAG_STATUS,    3,  qst_404
    QST_ROW 28, HTAG_STATUS,    3,  qst_503
    QST_ROW 42, HTAG_CE,        2,  qst_br
    QST_ROW 43, HTAG_CE,        4,  qst_gz
    QST_ROW 44, HTAG_CTYPE,     23, qst_ct44
    QST_ROW 45, HTAG_CTYPE,     22, qst_ct45
    QST_ROW 46, HTAG_CTYPE,     16, qst_ct46
    QST_ROW 47, HTAG_CTYPE,     33, qst_ct47
    QST_ROW 48, HTAG_CTYPE,     9,  qst_ct48
    QST_ROW 49, HTAG_CTYPE,     10, qst_ct49
    QST_ROW 50, HTAG_CTYPE,     9,  qst_ct50
    QST_ROW 51, HTAG_CTYPE,     8,  qst_ct51
    QST_ROW 52, HTAG_CTYPE,     24, qst_ct52
    QST_ROW 53, HTAG_CTYPE,     10, qst_ct53
    QST_ROW 54, HTAG_CTYPE,     24, qst_ct54
    QST_ROW 63, HTAG_STATUS,    3,  qst_100
    QST_ROW 64, HTAG_STATUS,    3,  qst_204
    QST_ROW 65, HTAG_STATUS,    3,  qst_206
    QST_ROW 66, HTAG_STATUS,    3,  qst_302
    QST_ROW 67, HTAG_STATUS,    3,  qst_400
    QST_ROW 68, HTAG_STATUS,    3,  qst_403
    QST_ROW 69, HTAG_STATUS,    3,  qst_421
    QST_ROW 70, HTAG_STATUS,    3,  qst_425
    QST_ROW 71, HTAG_STATUS,    3,  qst_500
QPACK_ST_COUNT equ (($ - qpack_st_table) / 8)

section .text

global h3_fetch, qpack_decode_block

; ----------------------------------------------------------------------------
; Internal: qpack_encode_int(rdi=dst, esi=first_high, edx=prefix_bits, rcx=val) -> rax=new_dst
; ----------------------------------------------------------------------------
qpack_encode_int:
    mov r8, rcx
    mov ecx, edx
    mov eax, 1
    shl eax, cl
    dec eax
    cmp r8, rax
    jae .multi
    mov eax, r8d
    or  eax, esi
    mov [rdi], al
    inc rdi
    mov rax, rdi
    ret
.multi:
    or  esi, eax
    mov [rdi], sil
    inc rdi
    sub r8, rax
.lp:
    cmp r8, 128
    jb .last
    mov eax, r8d
    and eax, 0x7F
    or  eax, 0x80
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
; Internal: qpack_encode_str(rdi=dst, rsi=str, rdx=len) -> rax=new_dst
; Encodes raw QPACK string (H=0, 7-bit prefix length + bytes).
; ----------------------------------------------------------------------------
qpack_encode_str:
    push rbx
    push r12
    push r13
    mov r12, rsi
    mov r13, rdx
    xor esi, esi                ; H=0
    mov edx, 7
    mov rcx, r13
    call qpack_encode_int
    mov rbx, rax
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
; Internal: qpack_decode_int(rdi=ptr, rsi=end, edx=prefix_bits) -> rax=val (-1 err), rdx=new_ptr
; ----------------------------------------------------------------------------
qpack_decode_int:
    cmp rdi, rsi
    jae .err
    mov ecx, edx
    mov r8d, 1
    shl r8d, cl
    dec r8d
    movzx eax, byte [rdi]
    inc rdi
    and eax, r8d
    cmp eax, r8d
    jb .ok
    xor r9d, r9d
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
; Internal: qpack_decode_str_pfx(rdi=ptr, rsi=end, edx=prefix_bits, ecx=huff_bit_mask,
;                                r8=dst, r9=dst_cap) -> rax=dec_len (-1 err), rdx=new_ptr
; Decodes a QPACK string with arbitrary prefix width (7 for values, 3 for literal names).
; ----------------------------------------------------------------------------
qpack_decode_str_pfx:
    push rbx
    push r12
    push r13
    push r14
    push r15
    cmp rdi, rsi
    jae .err
    mov r12, rsi                ; end
    mov r13, r8                 ; dst
    mov r14, r9                 ; dst_cap
    movzx ebx, byte [rdi]
    and ebx, ecx                ; non-zero iff Huffman bit set
    call qpack_decode_int       ; rax=wire_len, rdx=data_start
    test rax, rax
    js .err
    mov r15, rdx
    lea rcx, [r15 + rax]        ; after_ptr
    cmp rcx, r12
    ja .err
    push rcx
    test ebx, ebx
    jnz .huff
    mov rbx, rax
    cmp rbx, r14
    jbe .raw_cp
    mov rbx, r14
.raw_cp:
    mov rdi, r13
    mov rsi, r15
    mov rdx, rbx
    call mem_copy
    mov rax, rbx
    pop rdx
    jmp .ret
.huff:
    mov rdi, r15
    mov rsi, rax
    mov rdx, r13
    mov rcx, r14
    call hpack_huffman_decode
    pop rdx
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
; Internal: qpack_static_lookup(rdi=idx) -> eax=htag, rdx=val_ptr, ecx=val_len
; ----------------------------------------------------------------------------
qpack_static_lookup:
    lea r8, [rel qpack_st_table]
    xor r9d, r9d
.lp:
    cmp r9d, QPACK_ST_COUNT
    jae .miss
    movzx eax, byte [r8 + r9*8 + 0]
    cmp rax, rdi
    je .hit
    inc r9d
    jmp .lp
.hit:
    movzx eax, byte [r8 + r9*8 + 1] ; htag
    movzx ecx, byte [r8 + r9*8 + 2] ; val_len
    movsxd rdx, dword [r8 + r9*8 + 4] ; signed rel offset from qst_base
    lea r10, [rel qst_base]
    add rdx, r10
    ret
.miss:
    xor eax, eax
    xor edx, edx
    xor ecx, ecx
    ret

; ----------------------------------------------------------------------------
; Internal: qpack_classify_name(rdi=name, rsi=nlen) -> eax=HTAG_*
; ----------------------------------------------------------------------------
qpack_classify_name:
    push rbx
    push r12
    sub rsp, 8
    mov rbx, rdi
    mov r12, rsi

    cmp r12, 7
    jne .c_loc
    lea rdx, [rel h3_name_status]
    mov ecx, 7
    call str_eq_ci
    test rax, rax
    jz .none
    mov eax, HTAG_STATUS
    jmp .ret
.c_loc:
    cmp r12, 8
    jne .c_sc
    lea rdx, [rel h3_name_location]
    mov ecx, 8
    call str_eq_ci
    test rax, rax
    jz .none
    mov eax, HTAG_LOCATION
    jmp .ret
.c_sc:
    cmp r12, 10
    jne .c_ct
    lea rdx, [rel h3_name_setcookie]
    mov ecx, 10
    call str_eq_ci
    test rax, rax
    jz .none
    mov eax, HTAG_SETCOOKIE
    jmp .ret
.c_ct:
    cmp r12, 12
    jne .c_ce
    lea rdx, [rel h3_name_ctype]
    mov ecx, 12
    call str_eq_ci
    test rax, rax
    jz .none
    mov eax, HTAG_CTYPE
    jmp .ret
.c_ce:
    cmp r12, 16
    jne .none
    lea rdx, [rel h3_name_ce]
    mov ecx, 16
    call str_eq_ci
    test rax, rax
    jz .none
    mov eax, HTAG_CE
    jmp .ret
.none:
    xor eax, eax
.ret:
    add rsp, 8
    pop r12
    pop rbx
    ret

; ----------------------------------------------------------------------------
; Internal: h3_apply_header(rdi=resp, esi=htag, rdx=val, rcx=vlen, r8=ce_out_ptr, r9=url_struct)
; ----------------------------------------------------------------------------
h3_apply_header:
    test esi, esi
    jz .ret_fast
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 16                 ; [0]=tmp_num
    mov rbx, rdi                ; resp
    mov r12, rdx                ; val
    mov r13, rcx                ; vlen
    mov r14, r8                 ; ce_out_ptr
    mov r15, r9                 ; url_struct

    cmp esi, HTAG_STATUS
    je .do_status
    cmp esi, HTAG_LOCATION
    je .do_loc
    cmp esi, HTAG_CTYPE
    je .do_ctype
    cmp esi, HTAG_CE
    je .do_ce
    cmp esi, HTAG_SETCOOKIE
    je .do_setcookie
    jmp .done

.do_status:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rsp]
    call dec_to_i64
    mov eax, [rsp]
    mov [rbx + RESP_STATUS], eax
    jmp .done

.do_loc:
    mov rcx, r13
    cmp rcx, URL_MAX_LEN - 1
    jb .loc_ok
    mov rcx, URL_MAX_LEN - 1
.loc_ok:
    mov r13, rcx
    lea rdi, [rbx + RESP_FINAL_URL]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    mov byte [rbx + RESP_FINAL_URL + r13], 0
    mov [rbx + RESP_FINAL_URL_LEN], r13d
    jmp .done

.do_ctype:
    mov rcx, r13
    cmp rcx, CTYPE_MAX_LEN - 1
    jb .ct_ok
    mov rcx, CTYPE_MAX_LEN - 1
.ct_ok:
    mov r13, rcx
    lea rdi, [rbx + RESP_CTYPE]
    mov rsi, r12
    mov rdx, r13
    call mem_copy
    mov byte [rbx + RESP_CTYPE + r13], 0
    mov [rbx + RESP_CTYPE_LEN], r13d
    jmp .done

.do_ce:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel h3_tok_br]
    mov ecx, 2
    call str_find_substr_ci
    test rax, rax
    js .ce_gz
    mov dword [r14], 3
    jmp .done
.ce_gz:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel h3_tok_gzip]
    mov ecx, 4
    call str_find_substr_ci
    test rax, rax
    js .ce_def
    mov dword [r14], 1
    jmp .done
.ce_def:
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rel h3_tok_deflate]
    mov ecx, 7
    call str_find_substr_ci
    test rax, rax
    js .done
    mov dword [r14], 2
    jmp .done

.do_setcookie:
    lea rdi, [r15 + URL_HOST]
    mov esi, [r15 + URL_HOST_LEN]
    mov rdx, r12
    mov ecx, r13d
    call http_cookie_set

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
; Internal: qpack_decode_block(rdi=blk, rsi=blk_len, rdx=resp, rcx=ce_out_ptr,
;                              r8=url_struct, r9=kv_scratch_8k) -> rax (0 ok, -1 err)
; Decodes RFC 9204 QPACK field section (static table + literal with/without Huffman).
; ----------------------------------------------------------------------------
qpack_decode_block:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    ; [0]=end, [8]=resp, [16]=ce_out, [24]=url_struct, [32]=name_buf, [40]=val_buf, [48]=htag

    mov r12, rdi                ; cur
    lea rax, [rdi + rsi]
    mov [rsp + 0], rax          ; end
    mov [rsp + 8], rdx          ; resp
    mov [rsp + 16], rcx         ; ce_out
    mov [rsp + 24], r8          ; url_struct
    mov [rsp + 32], r9          ; name_buf (4 KB)
    lea rax, [r9 + H3_KV_CAP]
    mov [rsp + 40], rax         ; val_buf (4 KB)

    ; 1. Decode 2-varint prefix: Required Insert Count (8-bit) + Delta Base (7-bit)
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 8
    call qpack_decode_int
    test rax, rax
    js .err
    mov r12, rdx

    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 7
    call qpack_decode_int
    test rax, rax
    js .err
    mov r12, rdx

    ; 2. Decode field lines
.lp:
    cmp r12, [rsp + 0]
    jae .ok
    movzx eax, byte [r12]

    ; Case A: Indexed Field Line (1 T xxxxxx)
    test al, 0x80
    jz .chk_nameref
    mov r13d, eax
    and r13d, 0x40              ; T bit (1=static)
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 6
    call qpack_decode_int
    test rax, rax
    js .err
    mov r12, rdx
    test r13d, r13d
    jz .lp                      ; ignore dynamic ref (table cap is 0)
    mov rdi, rax
    call qpack_static_lookup    ; eax=htag, rdx=val_ptr, ecx=val_len
    test eax, eax
    jz .lp
    mov rdi, [rsp + 8]
    mov esi, eax
    ; rdx = val_ptr, rcx = val_len
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    call h3_apply_header
    jmp .lp

.chk_nameref:
    ; Case B: Literal Field Line With Name Reference (01 N T xxxx)
    test al, 0x40
    jz .chk_litname
    mov r13d, eax
    and r13d, 0x10              ; T bit (1=static)
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 4
    call qpack_decode_int
    test rax, rax
    js .err
    mov r12, rdx
    xor r14d, r14d              ; htag = 0
    test r13d, r13d
    jz .nr_val
    mov rdi, rax
    call qpack_static_lookup
    mov r14d, eax
.nr_val:
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 7
    mov ecx, 0x80
    mov r8, [rsp + 40]          ; val_buf
    mov r9d, H3_KV_CAP
    call qpack_decode_str_pfx
    test rax, rax
    js .err
    mov r12, rdx
    test r14d, r14d
    jz .lp
    mov rdi, [rsp + 8]
    mov esi, r14d
    mov rdx, [rsp + 40]
    mov rcx, rax
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    call h3_apply_header
    jmp .lp

.chk_litname:
    ; Case C: Literal Field Line With Literal Name (001 N H xxx)
    test al, 0x20
    jz .chk_postbase
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 3                  ; RFC 9204 4.5.6: 3-bit prefix!
    mov ecx, 0x08               ; H bit is bit 3!
    mov r8, [rsp + 32]          ; name_buf
    mov r9d, H3_KV_CAP
    call qpack_decode_str_pfx
    test rax, rax
    js .err
    mov r12, rdx
    mov rdi, [rsp + 32]
    mov rsi, rax
    call qpack_classify_name
    mov r14d, eax

    ; Decode value string (7-bit prefix, H=0x80)
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 7
    mov ecx, 0x80
    mov r8, [rsp + 40]          ; val_buf
    mov r9d, H3_KV_CAP
    call qpack_decode_str_pfx
    test rax, rax
    js .err
    mov r12, rdx
    test r14d, r14d
    jz .lp
    mov rdi, [rsp + 8]
    mov esi, r14d
    mov rdx, [rsp + 40]
    mov rcx, rax
    mov r8, [rsp + 16]
    mov r9, [rsp + 24]
    call h3_apply_header
    jmp .lp

.chk_postbase:
    ; Indexed Post-Base (0001xxxx) or Literal Post-Base Name Ref (0000Nxxx)
    test al, 0x10
    jz .pb_lit
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 4
    call qpack_decode_int
    test rax, rax
    js .err
    mov r12, rdx
    jmp .lp
.pb_lit:
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 3
    call qpack_decode_int
    test rax, rax
    js .err
    mov r12, rdx
    mov rdi, r12
    mov rsi, [rsp + 0]
    mov edx, 7
    mov ecx, 0x80
    mov r8, [rsp + 40]
    mov r9d, H3_KV_CAP
    call qpack_decode_str_pfx
    test rax, rax
    js .err
    mov r12, rdx
    jmp .lp

.ok:
    xor eax, eax
    jmp .ret
.err:
    mov rax, -1
.ret:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ----------------------------------------------------------------------------
; h3_fetch(rdi=url_ptr, esi=method, rdx=post_body, rcx=post_len, r8=resp_ptr, r9d=insecure_flag)
; -> rax = 0 ok, -1 err.
; ----------------------------------------------------------------------------
%define H3_START_US     48      ; qword
%define H3_URL_PTR      56      ; qword
%define H3_INSECURE     60      ; dword
%define H3_METHOD       64      ; dword
%define H3_POST_BODY    72      ; qword
%define H3_POST_LEN     80      ; qword
%define H3_RESP         88      ; qword
%define H3_QCONN        96      ; qword
%define H3_BUF_PTR      104     ; qword (growable stream 0 rx / body buf)
%define H3_BUF_CAP      112     ; qword
%define H3_BUF_LEN      120     ; qword
%define H3_SCRATCH      128     ; qword (16 KB mmap: [0..4095] req, [4096..12287] kv, [12288..14335] cookie)
%define H3_DEC_LEN      136     ; qword
%define H3_BODY_OUT_LEN 144     ; qword
%define H3_DNS_T0       152     ; qword
%define H3_IPV4         160     ; dword
%define H3_DNS_US       164     ; dword
%define H3_CONTENT_ENC  168     ; dword (0=none, 1=gzip, 2=deflate)
%define H3_FIN          172     ; dword
%define H3_URL_LEN      176     ; dword
%define H3_GOT_HDRS     180     ; dword
%define H3_VI_TMP       192     ; qword
%define H3_VI_TMP2      200     ; qword
%define H3_NUM_STR      240     ; 32 bytes
%define H3_URL_STRUCT   1328    ; 1088 bytes (URL_SIZE)
%define H3_FRAME        1288    ; 40 + 1288 = 1328 (divisible by 16)

h3_fetch:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, H3_FRAME

    mov qword [rbp - H3_QCONN], 0
    mov qword [rbp - H3_BUF_PTR], 0
    mov qword [rbp - H3_BUF_CAP], 0
    mov qword [rbp - H3_SCRATCH], 0
    mov dword [rbp - H3_CONTENT_ENC], 0
    mov dword [rbp - H3_GOT_HDRS], 0

    test rdi, rdi
    jz .fail
    test r8, r8
    jz .fail

    mov [rbp - H3_URL_PTR], rdi
    mov [rbp - H3_METHOD], esi
    mov [rbp - H3_POST_BODY], rdx
    mov [rbp - H3_POST_LEN], rcx
    mov [rbp - H3_RESP], r8
    mov [rbp - H3_INSECURE], r9d

    ; Zero HttpResponse
    mov rdi, r8
    mov esi, RESP_SIZE
    call mem_zero

    call sys_now_us
    mov [rbp - H3_START_US], rax

    ; Parse URL (supports NUL-terminated URL string OR pre-parsed Url*)
    mov r12, [rbp - H3_URL_PTR]
    cmp dword [r12], SCHEME_HTTPS
    jne .parse_cstr
    ; Pre-parsed Url*
    lea rdi, [rbp - H3_URL_STRUCT]
    mov rsi, r12
    mov edx, URL_SIZE
    call mem_copy
    mov dword [rbp - H3_URL_LEN], 0
    jmp .url_ok
.parse_cstr:
    mov rdi, r12
    call str_len
    test rax, rax
    jz .fail
    mov [rbp - H3_URL_LEN], eax
    mov rdi, r12
    mov rsi, rax
    lea rdx, [rbp - H3_URL_STRUCT]
    call url_parse
    test rax, rax
    js .fail
.url_ok:
    lea rbx, [rbp - H3_URL_STRUCT]
    cmp dword [rbx + URL_SCHEME], SCHEME_HTTPS
    jne .fail

    ; 1. DNS resolve (timed)
    call sys_now_us
    mov [rbp - H3_DNS_T0], rax
    lea rdi, [rbx + URL_HOST]
    mov esi, [rbx + URL_HOST_LEN]
    lea rdx, [rbp - H3_IPV4]
    call dns_resolve
    test rax, rax
    js .fail
    call sys_now_us
    sub rax, [rbp - H3_DNS_T0]
    mov [rbp - H3_DNS_US], eax

    ; 2. Connect QUIC v1 (UDP + TLS 1.3 + fail-closed X.509)
    mov edi, [rbp - H3_IPV4]
    mov esi, [rbx + URL_PORT]
    lea rdx, [rbx + URL_HOST]
    mov ecx, [rbp - H3_INSECURE]
    call quic_connect
    test rax, rax
    jz .fail
    mov [rbp - H3_QCONN], rax

    ; Allocate 16 KB scratch + 256 KB stream 0 receive buffer
    mov edi, 16384
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbp - H3_SCRATCH], rax

    mov edi, H3_INIT_CAP
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbp - H3_BUF_PTR], rax
    mov qword [rbp - H3_BUF_CAP], H3_INIT_CAP
    mov qword [rbp - H3_BUF_LEN], 0

    ; 3. Open HTTP/3 client control stream (stream 2, type 0x00, empty SETTINGS)
    mov rdi, [rbp - H3_QCONN]
    mov esi, 2
    lea rdx, [rel h3_ctrl_stream_blob]
    mov ecx, H3_CTRL_STREAM_LEN
    xor r8d, r8d                ; fin = 0 (control stream stays open)
    call quic_stream_send
    test rax, rax
    js .fail

    ; 4. Encode HTTP/3 HEADERS frame payload (QPACK) into scratch + 16
    mov r12, [rbp - H3_SCRATCH]
    lea r13, [r12 + 16]         ; QPACK start
    mov rdi, r13

    ; QPACK prefix: Required Insert Count = 0, Delta Base = 0
    mov word [rdi], 0x0000
    add rdi, 2

    ; :method (GET=0xD1, POST=0xD4)
    mov al, 0xD1
    cmp dword [rbp - H3_METHOD], HTTP_POST
    jne .m_emit
    mov al, 0xD4
.m_emit:
    mov [rdi], al
    inc rdi

    ; :scheme https (0xD7)
    mov byte [rdi], 0xD7
    inc rdi

    ; :path (0xC1 for "/", else 0x51 + literal)
    lea rsi, [rbx + URL_PATH]
    mov edx, [rbx + URL_PATH_LEN]
    test edx, edx
    jz .p_root
    cmp edx, 1
    jne .p_lit
    cmp byte [rsi], '/'
    je .p_root
.p_lit:
    mov byte [rdi], 0x51
    inc rdi
    call qpack_encode_str
    mov rdi, rax
    jmp .emit_auth
.p_root:
    mov byte [rdi], 0xC1
    inc rdi

.emit_auth:
    ; :authority (0x50 + host)
    mov byte [rdi], 0x50
    inc rdi
    lea rsi, [rbx + URL_HOST]
    mov edx, [rbx + URL_HOST_LEN]
    call qpack_encode_str
    mov rdi, rax

    ; Static request headers (user-agent, accept, accept-encoding: gzip, accept-language)
    lea rsi, [rel h3_qpack_static_req]
    mov edx, H3_QPACK_STATIC_REQ_LEN
    call mem_copy
    lea rdi, [rax + H3_QPACK_STATIC_REQ_LEN]

    ; Optional Cookie header (static index 5 = 0x55) from cookie jar
    push rdi
    lea rdi, [rbx + URL_HOST]
    mov esi, [rbx + URL_HOST_LEN]
    lea rdx, [r12 + 12288]      ; cookie scratch (2 KB)
    mov ecx, 1024
    call http_cookie_get
    pop rdi
    test rax, rax
    jz .chk_post_hdrs
    mov byte [rdi], 0x55
    inc rdi
    lea rsi, [r12 + 12288]
    mov rdx, rax
    call qpack_encode_str
    mov rdi, rax

.chk_post_hdrs:
    cmp dword [rbp - H3_METHOD], HTTP_POST
    jne .wrap_hdrs
    ; content-type: application/x-www-form-urlencoded (static 47 = 0xEF)
    cmp qword [rel g_form_ctype_len], 0
    jne .h3_custom_ct
    mov byte [rdi], 0xEF
    inc rdi
    jmp .h3_ct_done
.h3_custom_ct:
    ; literal with static name reference: content-type = index 44 (4-bit prefix 15 + 29)
    mov byte [rdi], 0x5F
    mov byte [rdi + 1], 0x1D
    add rdi, 2
    mov rsi, [rel g_form_ctype]
    mov rdx, [rel g_form_ctype_len]
    call qpack_encode_str
    mov rdi, rax
.h3_ct_done:
    ; content-length (static 4 = 0x54)
    mov byte [rdi], 0x54
    inc rdi
    push rdi
    mov rdi, [rbp - H3_POST_LEN]
    lea rsi, [rbp - H3_NUM_STR]
    call u64_to_dec
    pop rdi
    lea rsi, [rbp - H3_NUM_STR]
    mov rdx, rax
    call qpack_encode_str
    mov rdi, rax

.wrap_hdrs:
    ; Compute QPACK length & prepend HTTP/3 HEADERS frame header (type=0x01, len=varint)
    mov r14, rdi
    sub r14, r13                ; qpack_len
    lea rdi, [r12 + 1]
    mov rsi, r14
    call quic_varint_encode     ; rax = 1, 2, or 4
    ; Move frame header directly before r13 (r13 - (1 + rax))
    lea r15, [r13 - 1]
    sub r15, rax                ; frame_start
    mov byte [r15], 0x01        ; HEADERS frame type
    lea rdi, [r15 + 1]
    mov rsi, r14
    push rax
    call quic_varint_encode
    pop rax
    lea rcx, [r14 + rax + 1]    ; total HEADERS frame bytes

    ; Send HEADERS frame on stream 0 (fin=1 if GET or empty POST)
    mov r8d, 1
    cmp dword [rbp - H3_METHOD], HTTP_POST
    jne .send_hdrs
    cmp qword [rbp - H3_POST_LEN], 0
    je .send_hdrs
    cmp qword [rbp - H3_POST_BODY], 0
    je .send_hdrs
    xor r8d, r8d                ; DATA follows
.send_hdrs:
    mov rdi, [rbp - H3_QCONN]
    xor esi, esi                ; stream 0
    mov rdx, r15
    push r8
    call quic_stream_send
    pop r8
    test rax, rax
    js .fail

    ; If POST with body: send HTTP/3 DATA frame header (type=0x00, len=post_len) + body with FIN=1
    test r8d, r8d
    jnz .recv_loop
    mov byte [r12], 0x00        ; DATA frame type
    lea rdi, [r12 + 1]
    mov rsi, [rbp - H3_POST_LEN]
    call quic_varint_encode
    lea rcx, [rax + 1]
    mov rdi, [rbp - H3_QCONN]
    xor esi, esi
    mov rdx, r12
    xor r8d, r8d
    call quic_stream_send
    test rax, rax
    js .fail

    mov rdi, [rbp - H3_QCONN]
    xor esi, esi
    mov rdx, [rbp - H3_POST_BODY]
    mov rcx, [rbp - H3_POST_LEN]
    mov r8d, 1                  ; fin = 1
    call quic_stream_send
    test rax, rax
    js .fail

    ; 5. Receive entire HTTP/3 stream 0 response until FIN
.recv_loop:
    mov r12, [rbp - H3_BUF_PTR]
    mov r13, [rbp - H3_BUF_CAP]
    mov r14, [rbp - H3_BUF_LEN]

    ; Grow buffer if < 32 KB free and cap < 4 MB
    mov rax, r13
    sub rax, r14
    cmp rax, 32768
    jae .do_recv
    cmp r13, H3_MAX_CAP
    jae .do_recv
    lea r15, [r13 * 2]
    cmp r15, H3_MAX_CAP
    jbe .grow_do
    mov r15, H3_MAX_CAP
.grow_do:
    mov rdi, r15
    call mem_alloc_pages
    test rax, rax
    jz .do_recv
    push rax
    mov rdi, rax
    mov rsi, r12
    mov rdx, r14
    call mem_copy
    mov rdi, r12
    mov rsi, r13
    call mem_free_pages
    pop rax
    mov r12, rax
    mov r13, r15
    mov [rbp - H3_BUF_PTR], r12
    mov [rbp - H3_BUF_CAP], r13

.do_recv:
    mov rcx, r13
    sub rcx, r14
    dec rcx                     ; reserve 1 byte for NUL
    jle .parse_h3
    mov dword [rbp - H3_FIN], 0
    mov rdi, [rbp - H3_QCONN]
    xor esi, esi                ; stream 0
    lea rdx, [r12 + r14]
    lea r8,  [rbp - H3_FIN]
    call quic_stream_recv
    test rax, rax
    js .fail
    add r14, rax
    mov [rbp - H3_BUF_LEN], r14
    cmp dword [rbp - H3_FIN], 0
    jne .parse_h3
    test rax, rax
    jz .parse_h3
    jmp .recv_loop

    ; 6. Parse HTTP/3 frames sequentially; compact DATA frames in-place to H3_BUF_PTR[0..]
.parse_h3:
    mov r12, [rbp - H3_BUF_PTR] ; dst (also base)
    mov r13, r12                ; cur parse ptr
    mov r14, r12
    add r14, [rbp - H3_BUF_LEN] ; end
    xor r15, r15                ; out_body_len = 0

.h3_fr_lp:
    cmp r13, r14
    jae .h3_fr_done
    ; Frame Type varint
    mov rdi, r13
    mov rsi, r14
    sub rsi, r13
    lea rdx, [rbp - H3_VI_TMP]
    call quic_varint_decode
    test rax, rax
    js .h3_fr_done
    add r13, rax

    ; Frame Length varint
    mov rdi, r13
    mov rsi, r14
    sub rsi, r13
    lea rdx, [rbp - H3_VI_TMP2]
    call quic_varint_decode
    test rax, rax
    js .h3_fr_done
    add r13, rax

    mov rcx, [rbp - H3_VI_TMP2] ; flen
    lea rax, [r13 + rcx]
    cmp rax, r14
    ja .h3_fr_done              ; truncated frame -> stop

    mov rax, [rbp - H3_VI_TMP]  ; ftype
    test rax, rax
    jz .h3_data
    cmp rax, 1
    je .h3_headers
    ; Ignore GREASE / unknown frame types
    add r13, rcx
    jmp .h3_fr_lp

.h3_headers:
    push rcx
    mov rdi, r13
    mov rsi, rcx
    mov rdx, [rbp - H3_RESP]
    lea rcx, [rbp - H3_CONTENT_ENC]
    lea r8,  [rbp - H3_URL_STRUCT]
    mov r9,  [rbp - H3_SCRATCH]
    add r9,  4096               ; 8 KB kv scratch
    call qpack_decode_block
    pop rcx
    add r13, rcx
    test rax, rax
    js .fail
    mov dword [rbp - H3_GOT_HDRS], 1
    jmp .h3_fr_lp

.h3_data:
    ; Copy DATA payload forward into [r12 + r15] (always dst <= src!)
    test rcx, rcx
    jz .h3_fr_lp
    push rcx
    lea rdi, [r12 + r15]
    mov rsi, r13
    mov rdx, rcx
    call mem_copy
    pop rcx
    add r15, rcx
    add r13, rcx
    jmp .h3_fr_lp

.h3_fr_done:
    cmp dword [rbp - H3_GOT_HDRS], 0
    je .fail
    mov [rbp - H3_BODY_OUT_LEN], r15
    mov rdx, [rbp - H3_RESP]
    mov [rdx + RESP_RAW_WIRE_LEN], r15

    ; 7. Optional br / gzip / deflate decompression
    mov eax, [rbp - H3_CONTENT_ENC]
    test eax, eax
    jz .finish
    test r15, r15
    jz .finish

    cmp eax, 3
    jne .dec_gz_def

    ; Brotli (Content-Encoding: br)
    mov rdi, [rbp - H3_BUF_PTR]
    mov rsi, [rbp - H3_BODY_OUT_LEN]
    lea rdx, [rbp - H3_VI_TMP]          ; out_ptr
    lea rcx, [rbp - H3_DEC_LEN]         ; out_len
    lea r8,  [rbp - H3_VI_TMP2]         ; out_cap
    call brotli_decompress
    test rax, rax
    js .fail
    mov rdi, [rbp - H3_BUF_PTR]
    mov rsi, [rbp - H3_BUF_CAP]
    call mem_free_pages
    mov rax, [rbp - H3_VI_TMP]
    mov [rbp - H3_BUF_PTR], rax
    mov rax, [rbp - H3_VI_TMP2]
    mov [rbp - H3_BUF_CAP], rax
    mov rax, [rbp - H3_DEC_LEN]
    mov [rbp - H3_BODY_OUT_LEN], rax
    mov rdx, [rbp - H3_RESP]
    mov dword [rdx + RESP_USED_BR], 1
    jmp .finish

.dec_gz_def:
    lea r14, [r15 * 8]
    cmp r14, 512 * 1024
    jae .dec_cap_chk
    mov r14, 512 * 1024
.dec_cap_chk:
    cmp r14, H3_MAX_CAP
    jbe .dec_round
    mov r14, H3_MAX_CAP
.dec_round:
    add r14, 4095
    and r14, ~4095

.dec_try:
    mov rdi, r14
    call mem_alloc_pages
    test rax, rax
    jz .finish
    mov r13, rax                ; dec_buf

    mov rdi, [rbp - H3_BUF_PTR]
    mov rsi, [rbp - H3_BODY_OUT_LEN]
    mov rdx, r13
    lea rcx, [r14 - 1]
    lea r8,  [rbp - H3_DEC_LEN]
    cmp dword [rbp - H3_CONTENT_ENC], 1
    je .do_gzip
    call inflate_zlib
    test rax, rax
    jns .dec_ok
    mov rdi, [rbp - H3_BUF_PTR]
    mov rsi, [rbp - H3_BODY_OUT_LEN]
    mov rdx, r13
    lea rcx, [r14 - 1]
    lea r8,  [rbp - H3_DEC_LEN]
    call inflate_raw
    test rax, rax
    jns .dec_ok
    jmp .dec_retry
.do_gzip:
    call inflate_gzip
    test rax, rax
    jns .dec_ok

.dec_retry:
    mov rdi, r13
    mov rsi, r14
    call mem_free_pages
    cmp r14, H3_MAX_CAP
    jae .finish
    mov r14, H3_MAX_CAP
    jmp .dec_try

.dec_ok:
    mov rdi, [rbp - H3_BUF_PTR]
    mov rsi, [rbp - H3_BUF_CAP]
    call mem_free_pages
    mov [rbp - H3_BUF_PTR], r13
    mov [rbp - H3_BUF_CAP], r14
    mov rax, [rbp - H3_DEC_LEN]
    mov [rbp - H3_BODY_OUT_LEN], rax

.finish:
    ; NUL-terminate body
    mov r12, [rbp - H3_BUF_PTR]
    mov r13, [rbp - H3_BODY_OUT_LEN]
    mov r14, [rbp - H3_BUF_CAP]
    cmp r13, r14
    jae .set_resp
    mov byte [r12 + r13], 0

.set_resp:
    mov r15, [rbp - H3_RESP]
    mov [r15 + RESP_BODY_PTR], r12
    mov [r15 + RESP_BODY_LEN], r13
    mov [r15 + RESP_BODY_CAP], r14
    mov qword [rbp - H3_BUF_PTR], 0     ; ownership transferred to resp

    mov dword [r15 + RESP_USED_TLS], 1
    mov dword [r15 + RESP_USED_H2], 0
    mov dword [r15 + RESP_USED_H3], 1

    mov rdi, [rbp - H3_QCONN]
    call quic_is_cert_verified
    mov [r15 + RESP_CERT_VERIFIED], eax

    mov rdi, [rbp - H3_QCONN]
    call quic_is_pq
    mov [r15 + RESP_USED_PQ], eax

    mov rdi, [rbp - H3_QCONN]
    call quic_get_hs_us
    mov [r15 + RESP_TLS_US], eax

    mov eax, [rbp - H3_DNS_US]
    mov [r15 + RESP_DNS_US], eax

    ; Preserve Location in RESP_FINAL_URL for redirect statuses; otherwise store fetched URL
    mov eax, [r15 + RESP_STATUS]
    cmp eax, 301
    je .keep_loc
    cmp eax, 302
    je .keep_loc
    cmp eax, 303
    je .keep_loc
    cmp eax, 307
    je .keep_loc
    cmp eax, 308
    je .keep_loc
    mov ecx, [rbp - H3_URL_LEN]
    test ecx, ecx
    jz .clr_loc
    cmp ecx, URL_MAX_LEN - 1
    jb .u_ok
    mov ecx, URL_MAX_LEN - 1
.u_ok:
    push rcx
    lea rdi, [r15 + RESP_FINAL_URL]
    mov rsi, [rbp - H3_URL_PTR]
    mov rdx, rcx
    call mem_copy
    pop rcx
    mov byte [r15 + RESP_FINAL_URL + rcx], 0
    mov [r15 + RESP_FINAL_URL_LEN], ecx
    jmp .keep_loc
.clr_loc:
    mov dword [r15 + RESP_FINAL_URL_LEN], 0
    mov byte [r15 + RESP_FINAL_URL], 0

.keep_loc:
    call sys_now_us
    sub rax, [rbp - H3_START_US]
    mov [r15 + RESP_ELAPSED_US], rax

    ; Cleanup scratch & QUIC connection
    mov rdi, [rbp - H3_SCRATCH]
    mov esi, 16384
    call mem_free_pages
    mov rdi, [rbp - H3_QCONN]
    call quic_close

    xor eax, eax
    jmp .ret

.fail:
    mov rdi, [rbp - H3_BUF_PTR]
    mov rsi, [rbp - H3_BUF_CAP]
    test rdi, rdi
    jz .f_scr
    call mem_free_pages
.f_scr:
    mov rdi, [rbp - H3_SCRATCH]
    test rdi, rdi
    jz .f_qc
    mov esi, 16384
    call mem_free_pages
.f_qc:
    mov rdi, [rbp - H3_QCONN]
    test rdi, rdi
    jz .f_ret
    call quic_close
.f_ret:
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

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
