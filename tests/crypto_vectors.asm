; tests/crypto_vectors.asm - Pure-ASM RFC Cryptography Vector Verification Harness
; Links directly against Assemblium's tls13.o, cdp.o, inflate.o, sys.o, mem.o, util.o.
; Outputs hex results to stdout for verification against official RFC vectors.

%include "syscall.inc"

extern sys_write_all, sys_exit, u64_to_hex, print_cstr
extern sha256_oneshot, hmac_sha256, hkdf_extract, hkdf_expand
extern sha384_oneshot, hpack_huffman_decode
extern x25519_scalarmult, x25519_base
extern chacha20_block, poly1305_mac, aead_chacha20_poly1305_encrypt, aead_chacha20_poly1305_decrypt
extern sha1_oneshot, base64_encode
extern crc32_compute, adler32_compute
extern aes128_gcm_encrypt, aes128_gcm_decrypt, quic_derive_initial_secrets
extern sha3_256, sha3_512, shake128, shake256
extern mlkem768_keygen, mlkem768_encaps, mlkem768_decaps

section .rodata
hex_tbl:    db "0123456789abcdef"

lbl_sha256_abc: db "SHA256_ABC=", 0
lbl_sha256_emp: db "SHA256_EMPTY=", 0
lbl_sha1_abc:   db "SHA1_ABC=", 0
lbl_ws_acc:     db "WS_ACCEPT=", 0
lbl_hmac1:      db "HMAC_TC1=", 0
lbl_hkdf_prk:   db "HKDF_PRK=", 0
lbl_hkdf_okm:   db "HKDF_OKM=", 0
lbl_x25519_1:   db "X25519_V1=", 0
lbl_x25519_dh:  db "X25519_DH=", 0
lbl_cc_blk:     db "CHACHA20_BLK=", 0
lbl_poly:       db "POLY1305=", 0
lbl_aead_ct:    db "AEAD_CT=", 0
lbl_aead_tag:   db "AEAD_TAG=", 0
lbl_aead_dec:   db "AEAD_DEC_OK=", 0
lbl_aead_bad:   db "AEAD_TAMPER_REJ=", 0
lbl_crc32:      db "CRC32_123456789=", 0
lbl_adler32:    db "ADLER32_WIKI=", 0
lbl_sha384_abc: db "SHA384_ABC=", 0
lbl_hpack_huff: db "HPACK_HUFF=", 0
lbl_gcm_ct:     db "AES_GCM_CT=", 0
lbl_gcm_tag:    db "AES_GCM_TAG=", 0
lbl_gcm_dec:    db "AES_GCM_DEC_OK=", 0
lbl_gcm_bad:    db "AES_GCM_TAMPER_REJ=", 0
lbl_q_ckey:     db "QUIC_CKEY=", 0
lbl_q_civ:      db "QUIC_CIV=", 0
lbl_q_chp:      db "QUIC_CHP=", 0
lbl_q_skey:     db "QUIC_SKEY=", 0
lbl_q_siv:      db "QUIC_SIV=", 0
lbl_q_shp:      db "QUIC_SHP=", 0
lbl_sha3_256:   db "SHA3_256_ABC=", 0
lbl_sha3_512:   db "SHA3_512_ABC=", 0
lbl_shake128:   db "SHAKE128_ABC=", 0
lbl_shake256:   db "SHAKE256_ABC=", 0
lbl_mlkem_hek:  db "MLKEM_HEK=", 0
lbl_mlkem_hct:  db "MLKEM_HCT=", 0
lbl_mlkem_ss:   db "MLKEM_SS=", 0
lbl_mlkem_dec:  db "MLKEM_DEC_OK=", 0
lbl_mlkem_rej:  db "MLKEM_REJ=", 0
vec_hpack_huff: db 0xf1,0xe3,0xc2,0xe5,0xf2,0x3a,0x6b,0xa0,0xab,0x90,0xf4,0xff

; NIST SP 800-38D AES-128-GCM Test Case 4 (60B PT + 20B AAD)
gcm_key:        db 0xfe,0xff,0xe9,0x92,0x86,0x65,0x73,0x1c,0x6d,0x6a,0x8f,0x94,0x67,0x30,0x83,0x08
gcm_iv:         db 0xca,0xfe,0xba,0xbe,0xfa,0xce,0xdb,0xad,0xde,0xca,0xf8,0x88
gcm_aad:        db 0xfe,0xed,0xfa,0xce,0xde,0xad,0xbe,0xef,0xfe,0xed,0xfa,0xce,0xde,0xad,0xbe,0xef
                db 0xab,0xad,0xda,0xd2
gcm_pt:         db 0xd9,0x31,0x32,0x25,0xf8,0x84,0x06,0xe5,0xa5,0x59,0x09,0xc5,0xaf,0xf5,0x26,0x9a
                db 0x86,0xa7,0xa9,0x53,0x15,0x34,0xf7,0xda,0x2e,0x4c,0x30,0x3d,0x8a,0x31,0x8a,0x72
                db 0x1c,0x3c,0x0c,0x95,0x95,0x68,0x09,0x53,0x2f,0xcf,0x0e,0x24,0x49,0xa6,0xb5,0x25
                db 0xb1,0x6a,0xed,0xf5,0xaa,0x0d,0xe6,0x57,0xba,0x63,0x7b,0x39

; RFC 9001 Appendix A.1 QUIC v1 DCID
quic_dcid:      db 0x83,0x94,0xc8,0xf0,0x3e,0x51,0x57,0x08
str_nl:         db 10, 0
str_one:        db "1", 10, 0
str_zero:       db "0", 10, 0

vec_abc:        db "abc"
vec_123456789:  db "123456789"
vec_wiki:       db "Wikipedia"
vec_ws_cat:     db "dGhlIHNhbXBsZSBub25jZQ==258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

; RFC 4231 Test Case 1
hmac1_key:      times 20 db 0x0b
hmac1_data:     db "Hi There"

; RFC 5869 Test Case 1
hkdf1_ikm:      times 22 db 0x0b
hkdf1_salt:     db 0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c
hkdf1_info:     db 0xf0,0xf1,0xf2,0xf3,0xf4,0xf5,0xf6,0xf7,0xf8,0xf9

; RFC 7748 Section 5.2 Vector 1
x25519_s1:      db 0xa5,0x46,0xe3,0x6b,0xf0,0x52,0x7c,0x9d,0x3b,0x16,0x15,0x4b,0x82,0x46,0x5e,0xdd
                db 0x62,0x14,0x4c,0x0a,0xc1,0xfc,0x5a,0x18,0x50,0x6a,0x22,0x44,0xba,0x44,0x9a,0xc4
x25519_u1:      db 0xe6,0xdb,0x68,0x67,0x58,0x30,0x30,0xdb,0x35,0x94,0xc1,0xa4,0x24,0xb1,0x5f,0x7c
                db 0x72,0x66,0x24,0xec,0x26,0xb3,0x35,0x3b,0x10,0xa9,0x03,0xa6,0xd0,0xab,0x1c,0x4c

; RFC 7748 Section 6.1 Alice & Bob private keys
x25519_alice:   db 0x77,0x07,0x6d,0x0a,0x73,0x18,0xa5,0x7d,0x3c,0x16,0xc1,0x72,0x51,0xb2,0x66,0x45
                db 0xdf,0x4c,0x2f,0x87,0xeb,0xc0,0x99,0x2a,0xb1,0x77,0xfb,0xa5,0x1d,0xb9,0x2c,0x2a
x25519_bob:     db 0x5d,0xab,0x08,0x7e,0x62,0x4a,0x8a,0x4b,0x79,0xe1,0x7f,0x8b,0x83,0x80,0x0e,0xe6
                db 0x6f,0x3b,0xb1,0x29,0x26,0x18,0xb6,0xfd,0x1c,0x2f,0x8b,0x27,0xff,0x88,0xe0,0xeb

; RFC 8439 Section 2.3.2 ChaCha20 block
cc_key:         db 0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f
                db 0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e,0x1f
cc_nonce:       db 0x00,0x00,0x00,0x09,0x00,0x00,0x00,0x4a,0x00,0x00,0x00,0x00

; RFC 8439 Section 2.5.2 Poly1305
poly_key:       db 0x85,0xd6,0xbe,0x78,0x57,0x55,0x6d,0x33,0x7f,0x44,0x52,0xfe,0x42,0xd5,0x06,0xa8
                db 0x01,0x03,0x80,0x8a,0xfb,0x0d,0xb2,0xfd,0x4a,0xbf,0xf6,0xaf,0x41,0x49,0xf5,0x1b
poly_msg:       db "Cryptographic Forum Research Group"

; RFC 8439 Section 2.8.2 AEAD
aead_key:       db 0x80,0x81,0x82,0x83,0x84,0x85,0x86,0x87,0x88,0x89,0x8a,0x8b,0x8c,0x8d,0x8e,0x8f
                db 0x90,0x91,0x92,0x93,0x94,0x95,0x96,0x97,0x98,0x99,0x9a,0x9b,0x9c,0x9d,0x9e,0x9f
aead_nonce:     db 0x07,0x00,0x00,0x00,0x40,0x41,0x42,0x43,0x44,0x45,0x46,0x47
aead_aad:       db 0x50,0x51,0x52,0x53,0xc0,0xc1,0xc2,0xc3,0xc4,0xc5,0xc6,0xc7
aead_pt:        db "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
aead_pt_len     equ $ - aead_pt

section .bss
out_buf:        resb 256
out_buf2:       resb 256
tag_buf:        resb 32
hex_out:        resb 512
mlkem_seed:     resb 64
mlkem_m:        resb 32
mlkem_ek:       resb 1184
mlkem_dk:       resb 2400
mlkem_ct:       resb 1088
mlkem_ss1:      resb 32
mlkem_ss2:      resb 32

section .text
global _start, browser_navigate, browser_navigate_ex
browser_navigate:
browser_navigate_ex:
    xor eax, eax
    ret

; print_hex_line(rdi=label_cstr, rsi=bytes, rdx=len)
print_hex_line:
    push rbx
    push r12
    push r13
    mov r12, rsi
    mov r13, rdx
    mov rsi, rdi
    mov edi, STDOUT_FD
    call print_cstr
    lea rbx, [rel hex_out]
    lea r8, [rel hex_tbl]
    xor ecx, ecx
.loop:
    cmp rcx, r13
    jae .write
    movzx eax, byte [r12 + rcx]
    mov edx, eax
    shr edx, 4
    mov dl, [r8 + rdx]
    mov [rbx + rcx*2], dl
    and eax, 0xF
    mov al, [r8 + rax]
    mov [rbx + rcx*2 + 1], al
    inc rcx
    jmp .loop
.write:
    mov byte [rbx + r13*2], 10
    mov edi, STDOUT_FD
    mov rsi, rbx
    lea rdx, [r13*2 + 1]
    call sys_write_all
    pop r13
    pop r12
    pop rbx
    ret

_start:
    and rsp, ~15

    ; 1. SHA-256("abc") and SHA-256("")
    lea rdi, [rel vec_abc]
    mov esi, 3
    lea rdx, [rel out_buf]
    call sha256_oneshot
    lea rdi, [rel lbl_sha256_abc]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    lea rdi, [rel vec_abc]
    xor esi, esi
    lea rdx, [rel out_buf]
    call sha256_oneshot
    lea rdi, [rel lbl_sha256_emp]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    ; 2. SHA-1("abc") + RFC 6455 WebSocket Accept Base64
    lea rdi, [rel vec_abc]
    mov esi, 3
    lea rdx, [rel out_buf]
    call sha1_oneshot
    lea rdi, [rel lbl_sha1_abc]
    lea rsi, [rel out_buf]
    mov edx, 20
    call print_hex_line

    lea rdi, [rel vec_ws_cat]
    mov esi, 60
    lea rdx, [rel out_buf]
    call sha1_oneshot
    lea rdi, [rel out_buf]
    mov esi, 20
    lea rdx, [rel out_buf2]
    mov ecx, 128
    call base64_encode
    push rax
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_ws_acc]
    call print_cstr
    pop rdx
    mov edi, STDOUT_FD
    lea rsi, [rel out_buf2]
    call sys_write_all
    mov edi, STDOUT_FD
    lea rsi, [rel str_nl]
    call print_cstr

    ; 3. HMAC-SHA256 RFC 4231 TC1
    lea rdi, [rel hmac1_key]
    mov esi, 20
    lea rdx, [rel hmac1_data]
    mov ecx, 8
    lea r8, [rel out_buf]
    call hmac_sha256
    lea rdi, [rel lbl_hmac1]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    ; 4. HKDF RFC 5869 TC1
    lea rdi, [rel hkdf1_salt]
    mov esi, 13
    lea rdx, [rel hkdf1_ikm]
    mov ecx, 22
    lea r8, [rel out_buf]
    call hkdf_extract
    lea rdi, [rel lbl_hkdf_prk]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    lea rdi, [rel out_buf]
    lea rsi, [rel hkdf1_info]
    mov edx, 10
    lea rcx, [rel out_buf2]
    mov r8d, 42
    call hkdf_expand
    lea rdi, [rel lbl_hkdf_okm]
    lea rsi, [rel out_buf2]
    mov edx, 42
    call print_hex_line

    ; 5. X25519 RFC 7748 Sec 5.2 V1 & Sec 6.1 DH
    lea rdi, [rel out_buf]
    lea rsi, [rel x25519_s1]
    lea rdx, [rel x25519_u1]
    call x25519_scalarmult
    lea rdi, [rel lbl_x25519_1]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    lea rdi, [rel out_buf]
    lea rsi, [rel x25519_bob]
    call x25519_base
    lea rdi, [rel out_buf2]
    lea rsi, [rel x25519_alice]
    lea rdx, [rel out_buf]
    call x25519_scalarmult
    lea rdi, [rel lbl_x25519_dh]
    lea rsi, [rel out_buf2]
    mov edx, 32
    call print_hex_line

    ; 6. ChaCha20 RFC 8439 Sec 2.3.2
    lea rdi, [rel cc_key]
    mov esi, 1
    lea rdx, [rel cc_nonce]
    lea rcx, [rel out_buf]
    call chacha20_block
    lea rdi, [rel lbl_cc_blk]
    lea rsi, [rel out_buf]
    mov edx, 64
    call print_hex_line

    ; 7. Poly1305 RFC 8439 Sec 2.5.2
    lea rdi, [rel poly_key]
    lea rsi, [rel poly_msg]
    mov edx, 34
    lea rcx, [rel out_buf]
    call poly1305_mac
    lea rdi, [rel lbl_poly]
    lea rsi, [rel out_buf]
    mov edx, 16
    call print_hex_line

    ; 8. AEAD_CHACHA20_POLY1305 RFC 8439 Sec 2.8.2
    sub rsp, 16
    lea rax, [rel out_buf]
    mov [rsp], rax
    lea rax, [rel tag_buf]
    mov [rsp + 8], rax
    lea rdi, [rel aead_key]
    lea rsi, [rel aead_nonce]
    lea rdx, [rel aead_aad]
    mov ecx, 12
    lea r8, [rel aead_pt]
    mov r9d, aead_pt_len
    call aead_chacha20_poly1305_encrypt
    add rsp, 16

    lea rdi, [rel lbl_aead_ct]
    lea rsi, [rel out_buf]
    mov edx, aead_pt_len
    call print_hex_line
    lea rdi, [rel lbl_aead_tag]
    lea rsi, [rel tag_buf]
    mov edx, 16
    call print_hex_line

    ; Decrypt + verify match
    sub rsp, 16
    lea rax, [rel tag_buf]
    mov [rsp], rax
    lea rax, [rel out_buf2]
    mov [rsp + 8], rax
    lea rdi, [rel aead_key]
    lea rsi, [rel aead_nonce]
    lea rdx, [rel aead_aad]
    mov ecx, 12
    lea r8, [rel out_buf]
    mov r9d, aead_pt_len
    call aead_chacha20_poly1305_decrypt
    add rsp, 16
    push rax
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_aead_dec]
    call print_cstr
    pop rax
    lea rsi, [rel str_one]
    test rax, rax
    jz .p_dec
    lea rsi, [rel str_zero]
.p_dec:
    mov edi, STDOUT_FD
    call print_cstr

    ; Tamper tag -> must return -1
    xor byte [rel tag_buf], 1
    sub rsp, 16
    lea rax, [rel tag_buf]
    mov [rsp], rax
    lea rax, [rel out_buf2]
    mov [rsp + 8], rax
    lea rdi, [rel aead_key]
    lea rsi, [rel aead_nonce]
    lea rdx, [rel aead_aad]
    mov ecx, 12
    lea r8, [rel out_buf]
    mov r9d, aead_pt_len
    call aead_chacha20_poly1305_decrypt
    add rsp, 16
    push rax
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_aead_bad]
    call print_cstr
    pop rax
    lea rsi, [rel str_one]
    test rax, rax
    js .p_bad
    lea rsi, [rel str_zero]
.p_bad:
    mov edi, STDOUT_FD
    call print_cstr

    ; 9. CRC-32("123456789") & Adler-32("Wikipedia")
    lea rdi, [rel vec_123456789]
    mov esi, 9
    call crc32_compute
    mov rdi, rax
    lea rsi, [rel out_buf]
    mov edx, 8
    call u64_to_hex
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_crc32]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel out_buf]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_nl]
    call print_cstr

    lea rdi, [rel vec_wiki]
    mov esi, 9
    call adler32_compute
    mov rdi, rax
    lea rsi, [rel out_buf]
    mov edx, 8
    call u64_to_hex
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_adler32]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel out_buf]
    call print_cstr
    mov edi, STDOUT_FD
    lea rsi, [rel str_nl]
    call print_cstr

    ; 10. SHA-384("abc") FIPS 180-4
    lea rdi, [rel vec_abc]
    mov esi, 3
    lea rdx, [rel out_buf]
    call sha384_oneshot
    lea rdi, [rel lbl_sha384_abc]
    lea rsi, [rel out_buf]
    mov edx, 48
    call print_hex_line

    ; 11. RFC 7541 Appendix C.4.1 HPACK Huffman ("www.example.com")
    lea rdi, [rel vec_hpack_huff]
    mov esi, 12
    lea rdx, [rel out_buf]
    mov ecx, 64
    call hpack_huffman_decode
    push rax
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_hpack_huff]
    call print_cstr
    pop rdx
    mov edi, STDOUT_FD
    lea rsi, [rel out_buf]
    call sys_write_all
    mov edi, STDOUT_FD
    lea rsi, [rel str_nl]
    call print_cstr

    ; 12. NIST AES-128-GCM TC4 (Hardware AES-NI + PCLMULQDQ)
    sub rsp, 16
    lea rax, [rel out_buf]
    mov [rsp], rax
    lea rax, [rel tag_buf]
    mov [rsp + 8], rax
    lea rdi, [rel gcm_key]
    lea rsi, [rel gcm_iv]
    lea rdx, [rel gcm_aad]
    mov ecx, 20
    lea r8, [rel gcm_pt]
    mov r9d, 60
    call aes128_gcm_encrypt
    add rsp, 16

    lea rdi, [rel lbl_gcm_ct]
    lea rsi, [rel out_buf]
    mov edx, 60
    call print_hex_line
    lea rdi, [rel lbl_gcm_tag]
    lea rsi, [rel tag_buf]
    mov edx, 16
    call print_hex_line

    sub rsp, 16
    lea rax, [rel out_buf2]
    mov [rsp], rax
    lea rax, [rel tag_buf]
    mov [rsp + 8], rax
    lea rdi, [rel gcm_key]
    lea rsi, [rel gcm_iv]
    lea rdx, [rel gcm_aad]
    mov ecx, 20
    lea r8, [rel out_buf]
    mov r9d, 60
    call aes128_gcm_decrypt
    add rsp, 16
    push rax
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_gcm_dec]
    call print_cstr
    pop rax
    lea rsi, [rel str_one]
    test rax, rax
    jz .p_gdec
    lea rsi, [rel str_zero]
.p_gdec:
    mov edi, STDOUT_FD
    call print_cstr

    xor byte [rel tag_buf], 1
    sub rsp, 16
    lea rax, [rel out_buf2]
    mov [rsp], rax
    lea rax, [rel tag_buf]
    mov [rsp + 8], rax
    lea rdi, [rel gcm_key]
    lea rsi, [rel gcm_iv]
    lea rdx, [rel gcm_aad]
    mov ecx, 20
    lea r8, [rel out_buf]
    mov r9d, 60
    call aes128_gcm_decrypt
    add rsp, 16
    push rax
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_gcm_bad]
    call print_cstr
    pop rax
    lea rsi, [rel str_one]
    test rax, rax
    js .p_gbad
    lea rsi, [rel str_zero]
.p_gbad:
    mov edi, STDOUT_FD
    call print_cstr

    ; 13. RFC 9001 Appendix A.1 QUIC v1 Initial Secrets
    ; out_buf+0: c_key(16), +16: c_iv(12), +32: c_hp(16), +48: s_key(16), +64: s_iv(12), +80: s_hp(16)
    sub rsp, 16
    lea rax, [rel out_buf + 64]
    mov [rsp], rax
    lea rax, [rel out_buf + 80]
    mov [rsp + 8], rax
    lea rdi, [rel quic_dcid]
    mov esi, 8
    lea rdx, [rel out_buf]
    lea rcx, [rel out_buf + 16]
    lea r8, [rel out_buf + 32]
    lea r9, [rel out_buf + 48]
    call quic_derive_initial_secrets
    add rsp, 16

    lea rdi, [rel lbl_q_ckey]
    lea rsi, [rel out_buf]
    mov edx, 16
    call print_hex_line
    lea rdi, [rel lbl_q_civ]
    lea rsi, [rel out_buf + 16]
    mov edx, 12
    call print_hex_line
    lea rdi, [rel lbl_q_chp]
    lea rsi, [rel out_buf + 32]
    mov edx, 16
    call print_hex_line
    lea rdi, [rel lbl_q_skey]
    lea rsi, [rel out_buf + 48]
    mov edx, 16
    call print_hex_line
    lea rdi, [rel lbl_q_siv]
    lea rsi, [rel out_buf + 64]
    mov edx, 12
    call print_hex_line
    lea rdi, [rel lbl_q_shp]
    lea rsi, [rel out_buf + 80]
    mov edx, 16
    call print_hex_line

    ; 14. FIPS 202 SHA3-256, SHA3-512, SHAKE128, SHAKE256 ("abc")
    lea rdi, [rel vec_abc]
    mov esi, 3
    lea rdx, [rel out_buf]
    call sha3_256
    lea rdi, [rel lbl_sha3_256]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    lea rdi, [rel vec_abc]
    mov esi, 3
    lea rdx, [rel out_buf]
    call sha3_512
    lea rdi, [rel lbl_sha3_512]
    lea rsi, [rel out_buf]
    mov edx, 64
    call print_hex_line

    lea rdi, [rel vec_abc]
    mov esi, 3
    lea rdx, [rel out_buf]
    mov ecx, 32
    call shake128
    lea rdi, [rel lbl_shake128]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    lea rdi, [rel vec_abc]
    mov esi, 3
    lea rdx, [rel out_buf]
    mov ecx, 32
    call shake256
    lea rdi, [rel lbl_shake256]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    ; 15. NIST FIPS 203 ML-KEM-768 KAT (d=0..31, z=32..63, m=0..31)
    xor ecx, ecx
.init_seed:
    cmp ecx, 64
    jae .init_m
    lea rax, [rel mlkem_seed]
    mov [rax + rcx], cl
    inc ecx
    jmp .init_seed
.init_m:
    xor ecx, ecx
.im_loop:
    cmp ecx, 32
    jae .run_mlkem
    lea rax, [rel mlkem_m]
    mov [rax + rcx], cl
    inc ecx
    jmp .im_loop
.run_mlkem:
    lea rdi, [rel mlkem_seed]
    lea rsi, [rel mlkem_ek]
    lea rdx, [rel mlkem_dk]
    call mlkem768_keygen

    lea rdi, [rel mlkem_ek]
    mov esi, 1184
    lea rdx, [rel out_buf]
    call sha3_256
    lea rdi, [rel lbl_mlkem_hek]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    lea rdi, [rel mlkem_ek]
    lea rsi, [rel mlkem_m]
    lea rdx, [rel mlkem_ct]
    lea rcx, [rel mlkem_ss1]
    call mlkem768_encaps

    lea rdi, [rel mlkem_ct]
    mov esi, 1088
    lea rdx, [rel out_buf]
    call sha3_256
    lea rdi, [rel lbl_mlkem_hct]
    lea rsi, [rel out_buf]
    mov edx, 32
    call print_hex_line

    lea rdi, [rel lbl_mlkem_ss]
    lea rsi, [rel mlkem_ss1]
    mov edx, 32
    call print_hex_line

    lea rdi, [rel mlkem_dk]
    lea rsi, [rel mlkem_ct]
    lea rdx, [rel mlkem_ss2]
    call mlkem768_decaps

    ; Compare ss1 == ss2
    xor ecx, ecx
    xor edx, edx
.cmp_ss:
    cmp ecx, 32
    jae .cmp_ss_done
    lea r8, [rel mlkem_ss1]
    lea r9, [rel mlkem_ss2]
    mov al, [r8 + rcx]
    xor al, [r9 + rcx]
    or dl, al
    inc ecx
    jmp .cmp_ss
.cmp_ss_done:
    push rdx
    mov edi, STDOUT_FD
    lea rsi, [rel lbl_mlkem_dec]
    call print_cstr
    pop rdx
    lea rsi, [rel str_one]
    test edx, edx
    jz .p_mdec
    lea rsi, [rel str_zero]
.p_mdec:
    mov edi, STDOUT_FD
    call print_cstr

    ; Flip 1 bit of ciphertext -> implicit rejection
    xor byte [rel mlkem_ct], 1
    lea rdi, [rel mlkem_dk]
    lea rsi, [rel mlkem_ct]
    lea rdx, [rel mlkem_ss2]
    call mlkem768_decaps
    lea rdi, [rel lbl_mlkem_rej]
    lea rsi, [rel mlkem_ss2]
    mov edx, 32
    call print_hex_line

    xor edi, edi
    call sys_exit
