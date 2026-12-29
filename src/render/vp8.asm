; src/render/vp8.asm - Pure x86-64 RFC 6386 VP8 Decoder, WebP Decoder & WebM Demuxer
; Complete keyframe VP8 decoder: boolean arithmetic range decoder, partition 0
; header + segmentation + dequant + token prob updates, 16x16 Y / 8x8 UV / 4x4
; B_PRED (all 10 modes), DCT/WHT token decoding, IWHT4x4, IDCT4x4, loop filter,
; SSE2 YUV420->BGRA conversion, RIFF/WebP container parser, and EBML/Matroska
; WebM <video> demuxer + multi-frame playback engine.
; Zero C, zero libc, zero libwebp, zero libvpx, zero external libraries.

%include "abi.inc"

extern mem_alloc_pages, mem_free_pages, mem_copy, mem_zero, mem_set, inflate_raw

; ============================================================================
; Constants & Limits
; ============================================================================
%define VP8_MAX_DIM             4096
%define VP8_CTX_SIZE            4096

; BoolDec struct (32 bytes)
%define BD_PTR                  0       ; qword
%define BD_END                  8       ; qword
%define BD_VALUE                16      ; dword
%define BD_RANGE                20      ; dword
%define BD_BITCNT               24      ; dword
%define BD_SIZE                 32

; Vp8Dec Context Layout (4096 bytes)
%define VP8_WIDTH               0       ; dword
%define VP8_HEIGHT              4       ; dword
%define VP8_MB_COLS             8       ; dword
%define VP8_MB_ROWS             12      ; dword
%define VP8_Y_STRIDE            16      ; dword
%define VP8_UV_STRIDE           20      ; dword
%define VP8_NUM_PARTS           24      ; dword
%define VP8_MB_NO_SKIP          28      ; dword
%define VP8_PROB_SKIP           32      ; dword
%define VP8_SEG_ENABLED         36      ; dword
%define VP8_SEG_UPDATE_MAP      40      ; dword
%define VP8_SEG_ABS             44      ; dword
%define VP8_FILTER_TYPE         48      ; dword
%define VP8_LF_LEVEL            52      ; dword
%define VP8_SHARPNESS           56      ; dword
%define VP8_LF_DELTA_EN         60      ; dword

%define VP8_Y_BASE              64      ; qword
%define VP8_Y_ALLOC             72      ; qword
%define VP8_Y_PIX               80      ; qword
%define VP8_U_BASE              88      ; qword
%define VP8_U_ALLOC             96      ; qword
%define VP8_U_PIX               104     ; qword
%define VP8_V_BASE              112     ; qword
%define VP8_V_ALLOC             120     ; qword
%define VP8_V_PIX               128     ; qword
%define VP8_ABOVE_BASE          136     ; qword
%define VP8_ABOVE_ALLOC         144     ; qword

%define VP8_SEG_PROBS           152     ; 4 bytes (3 probs + pad)
%define VP8_SEG_QUANT           156     ; 4 dwords (16 B)
%define VP8_SEG_LF              172     ; 4 dwords (16 B)
%define VP8_REF_LF_DELTA        188     ; 4 dwords (16 B)
%define VP8_MODE_LF_DELTA       204     ; 4 dwords (16 B)
; Per-segment dequant table: 4 segments * 6 dwords (24 B each = 96 B)
; Offsets within segment: +0=y1_dc, +4=y1_ac, +8=y2_dc, +12=y2_ac, +16=uv_dc, +20=uv_ac
%define VP8_DQUANT              220     ; 96 bytes (220..315)

%define VP8_PART0               320     ; BoolDec (32 B)
%define VP8_PARTS               352     ; BoolDec[8] (256 B: 352..607)

%define VP8_LEFT_BMODE          608     ; 4 bytes
%define VP8_LEFT_NZ_Y           612     ; 4 bytes
%define VP8_LEFT_NZ_Y2          616     ; 4 bytes
%define VP8_LEFT_NZ_U           620     ; 4 bytes
%define VP8_LEFT_NZ_V           624     ; 4 bytes
%define VP8_BMODES              628     ; 16 bytes
%define VP8_MB_TOPRIGHT         644     ; 4 bytes
%define VP8_CUR_SEG             648     ; dword
%define VP8_CUR_YMODE           652     ; dword
%define VP8_CUR_UVMODE          656     ; dword
%define VP8_CUR_SKIP            660     ; dword

%define VP8_Y2_COEFFS           672     ; 16 dwords (64 B)
%define VP8_BLK_COEFFS          736     ; 16 dwords (64 B)
%define VP8_ABOVE_BMODE_OFF     800     ; qword ptr
%define VP8_ABOVE_NZY_OFF       808     ; qword ptr
%define VP8_ABOVE_NZY2_OFF      816     ; qword ptr
%define VP8_ABOVE_NZU_OFF       824     ; qword ptr
%define VP8_ABOVE_NZV_OFF       832     ; qword ptr

%define VP8_COEFF_PROBS         1024    ; 1056 bytes [4][8][3][11]

; WebM Multi-Frame Video Slot Struct (64 bytes, up to 8 concurrent videos)
%define WEBM_MAX_VIDEOS         8
%define WEBM_MAX_FRAMES         32
%define WEBM_DEFAULT_DELAY_MS   80

%define WVID_ACTIVE             0       ; dword
%define WVID_IMG_SLOT           4       ; dword
%define WVID_WIDTH              8       ; dword
%define WVID_HEIGHT             12      ; dword
%define WVID_FRAME_CNT          16      ; dword
%define WVID_CUR_FRAME          20      ; dword
%define WVID_LAST_MS            24      ; qword
%define WVID_FRAMES_PTR         32      ; qword
%define WVID_ALLOC_SIZE         40      ; qword
%define WVID_FRAME_BYTES        48      ; qword
%define WVID_DELAY_MS           56      ; dword
%define WVID_SIZE               64

; Intra Prediction Mode IDs (RFC 6386 Section 11)
%define DC_PRED                 0
%define V_PRED                  1
%define H_PRED                  2
%define TM_PRED                 3
%define B_PRED                  4

%define B_DC_PRED               0
%define B_TM_PRED               1
%define B_VE_PRED               2
%define B_HE_PRED               3
%define B_LD_PRED               4
%define B_RD_PRED               5
%define B_VR_PRED               6
%define B_VL_PRED               7
%define B_HD_PRED               8
%define B_HU_PRED               9

section .bss
align 8
g_webm_videos:  resb (WEBM_MAX_VIDEOS * WVID_SIZE)
vp8_default_coeff_probs: resb 1056
vp8_coeff_update_probs:  resb 1056
VP8_COEFF_RAW_LEN        equ 2112
vp8_tables_inflated:     resb 1

section .rodata
align 16
; SSE2 YUV420->BGRA BT.601 studio swing constants (8x int16, scaled by 64 so products never overflow int16!)
yuv_c16:        times 8 dw 16
yuv_c32:        times 8 dw 32
yuv_c128:       times 8 dw 128
yuv_c75:        times 8 dw 75
yuv_c102:       times 8 dw 102
yuv_c_m25:      times 8 dw -25
yuv_c_m52:      times 8 dw -52
yuv_c129:       times 8 dw 129
yuv_alpha_ff:   times 4 dd 0xFF000000

; VP8 Trees (signed 8-bit: positive = even child index, <= 0 = -leaf_value)
vp8_segment_tree:
    db 2, 4, 0, -1, -2, -3

vp8_kf_ymode_tree:
    db -B_PRED, 2, 4, 6, -DC_PRED, -V_PRED, -H_PRED, -TM_PRED
vp8_kf_ymode_probs:
    db 145, 156, 163, 128

vp8_uv_mode_tree:
    db -DC_PRED, 2, -V_PRED, 4, -H_PRED, -TM_PRED
vp8_kf_uv_mode_probs:
    db 142, 114, 183

vp8_bmode_tree:
    db -B_DC_PRED, 2
    db -B_TM_PRED, 4
    db -B_VE_PRED, 6
    db 8, 12
    db -B_HE_PRED, 10
    db -B_RD_PRED, -B_VR_PRED
    db -B_LD_PRED, 14
    db -B_VL_PRED, 16
    db -B_HD_PRED, -B_HU_PRED

; Map 16x16 y_mode (DC=0, V=1, H=2, TM=3) -> 4x4 B_*_PRED for above/left context
vp8_ymode_to_bmode:
    db B_DC_PRED, B_VE_PRED, B_HE_PRED, B_TM_PRED

; Token scan order & coefficient bands (RFC 6386 Section 13.1 & 13.3)
vp8_zigzag:
    db 0, 1, 4, 8, 5, 2, 3, 6, 9, 12, 13, 10, 7, 11, 14, 15
vp8_coeff_bands:
    db 0, 1, 2, 3, 6, 4, 5, 6, 6, 6, 6, 6, 6, 6, 6, 7

; Extra-bit probability tables for token categories 1..6 (0-terminated)
vp8_pcat1:  db 159, 0
vp8_pcat2:  db 165, 145, 0
vp8_pcat3:  db 173, 148, 140, 0
vp8_pcat4:  db 176, 155, 140, 135, 0
vp8_pcat5:  db 180, 157, 141, 134, 130, 0
vp8_pcat6:  db 254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129, 0

vp8_dc_qlookup:
    dw 4, 5, 6, 7, 8, 9, 10, 10, 11, 12, 13, 14, 15, 16, 17, 17
    dw 18, 19, 20, 20, 21, 21, 22, 22, 23, 23, 24, 25, 25, 26, 27, 28
    dw 29, 30, 31, 32, 33, 34, 35, 36, 37, 37, 38, 39, 40, 41, 42, 43
    dw 44, 45, 46, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58
    dw 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74
    dw 75, 76, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89
    dw 91, 93, 95, 96, 98, 100, 101, 102, 104, 106, 108, 110, 112, 114, 116, 118
    dw 122, 124, 126, 128, 130, 132, 134, 136, 138, 140, 143, 145, 148, 151, 154, 157

vp8_ac_qlookup:
    dw 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19
    dw 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35
    dw 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51
    dw 52, 53, 54, 55, 56, 57, 58, 60, 62, 64, 66, 68, 70, 72, 74, 76
    dw 78, 80, 82, 84, 86, 88, 90, 92, 94, 96, 98, 100, 102, 104, 106, 108
    dw 110, 112, 114, 116, 119, 122, 125, 128, 131, 134, 137, 140, 143, 146, 149, 152
    dw 155, 158, 161, 164, 167, 170, 173, 177, 181, 185, 189, 193, 197, 201, 205, 209
    dw 213, 217, 221, 225, 229, 234, 239, 245, 249, 254, 259, 264, 269, 274, 279, 284

vp8_kf_bmode_probs:
    db 231, 120, 48, 89, 115, 113, 120, 152, 112
    db 152, 179, 64, 126, 170, 118, 46, 70, 95
    db 175, 69, 143, 80, 85, 82, 72, 155, 103
    db 56, 58, 10, 171, 218, 189, 17, 13, 152
    db 144, 71, 10, 38, 171, 213, 144, 34, 26
    db 114, 26, 17, 163, 44, 195, 21, 10, 173
    db 121, 24, 80, 195, 26, 62, 44, 64, 85
    db 170, 46, 55, 19, 136, 160, 33, 206, 71
    db 63, 20, 8, 114, 114, 208, 12, 9, 226
    db 81, 40, 11, 96, 182, 84, 29, 16, 36
    db 134, 183, 89, 137, 98, 101, 106, 165, 148
    db 72, 187, 100, 130, 157, 111, 32, 75, 80
    db 66, 102, 167, 99, 74, 62, 40, 234, 128
    db 41, 53, 9, 178, 241, 141, 26, 8, 107
    db 104, 79, 12, 27, 217, 255, 87, 17, 7
    db 74, 43, 26, 146, 73, 166, 49, 23, 157
    db 65, 38, 105, 160, 51, 52, 31, 115, 128
    db 87, 68, 71, 44, 114, 51, 15, 186, 23
    db 47, 41, 14, 110, 182, 183, 21, 17, 194
    db 66, 45, 25, 102, 197, 189, 23, 18, 22
    db 88, 88, 147, 150, 42, 46, 45, 196, 205
    db 43, 97, 183, 117, 85, 38, 35, 179, 61
    db 39, 53, 200, 87, 26, 21, 43, 232, 171
    db 56, 34, 51, 104, 114, 102, 29, 93, 77
    db 107, 54, 32, 26, 51, 1, 81, 43, 31
    db 39, 28, 85, 171, 58, 165, 90, 98, 64
    db 34, 22, 116, 206, 23, 34, 43, 166, 73
    db 68, 25, 106, 22, 64, 171, 36, 225, 114
    db 34, 19, 21, 102, 132, 188, 16, 76, 124
    db 62, 18, 78, 95, 85, 57, 50, 48, 51
    db 193, 101, 35, 159, 215, 111, 89, 46, 111
    db 60, 148, 31, 172, 219, 228, 21, 18, 111
    db 112, 113, 77, 85, 179, 255, 38, 120, 114
    db 40, 42, 1, 196, 245, 209, 10, 25, 109
    db 100, 80, 8, 43, 154, 1, 51, 26, 71
    db 88, 43, 29, 140, 166, 213, 37, 43, 154
    db 61, 63, 30, 155, 67, 45, 68, 1, 209
    db 142, 78, 78, 16, 255, 128, 34, 197, 171
    db 41, 40, 5, 102, 211, 183, 4, 1, 221
    db 51, 50, 17, 168, 209, 192, 23, 25, 82
    db 125, 98, 42, 88, 104, 85, 117, 175, 82
    db 95, 84, 53, 89, 128, 100, 113, 101, 45
    db 75, 79, 123, 47, 51, 128, 81, 171, 1
    db 57, 17, 5, 71, 102, 57, 53, 41, 49
    db 115, 21, 2, 10, 102, 255, 166, 23, 6
    db 38, 33, 13, 121, 57, 73, 26, 1, 85
    db 41, 10, 67, 138, 77, 110, 90, 47, 114
    db 101, 29, 16, 10, 85, 128, 101, 196, 26
    db 57, 18, 10, 102, 102, 213, 34, 20, 43
    db 117, 20, 15, 36, 163, 128, 68, 1, 26
    db 138, 31, 36, 171, 27, 166, 38, 44, 229
    db 67, 87, 58, 169, 82, 115, 26, 59, 179
    db 63, 59, 90, 180, 59, 166, 93, 73, 154
    db 40, 40, 21, 116, 143, 209, 34, 39, 175
    db 57, 46, 22, 24, 128, 1, 54, 17, 37
    db 47, 15, 16, 183, 34, 223, 49, 45, 183
    db 46, 17, 33, 183, 6, 98, 15, 32, 183
    db 65, 32, 73, 115, 28, 128, 23, 128, 205
    db 40, 3, 9, 115, 51, 192, 18, 6, 223
    db 87, 37, 9, 115, 59, 77, 64, 21, 47
    db 104, 55, 44, 218, 9, 54, 53, 130, 226
    db 64, 90, 70, 205, 40, 41, 23, 26, 57
    db 54, 57, 112, 184, 5, 41, 38, 166, 213
    db 30, 34, 26, 133, 152, 116, 10, 32, 134
    db 75, 32, 12, 51, 192, 255, 160, 43, 51
    db 39, 19, 53, 221, 26, 114, 32, 73, 255
    db 31, 9, 65, 234, 2, 15, 1, 118, 73
    db 88, 31, 35, 67, 102, 85, 55, 186, 85
    db 56, 21, 23, 111, 59, 205, 45, 37, 192
    db 55, 38, 70, 124, 73, 102, 1, 34, 98
    db 102, 61, 71, 37, 34, 53, 31, 243, 192
    db 69, 60, 71, 38, 73, 119, 28, 222, 37
    db 68, 45, 128, 34, 1, 47, 11, 245, 171
    db 62, 17, 19, 70, 146, 85, 55, 62, 70
    db 75, 15, 9, 9, 64, 255, 184, 119, 16
    db 37, 43, 37, 154, 100, 163, 85, 160, 1
    db 63, 9, 92, 136, 28, 64, 32, 201, 85
    db 86, 6, 28, 5, 64, 255, 25, 248, 1
    db 56, 8, 17, 132, 137, 255, 55, 116, 128
    db 58, 15, 20, 82, 135, 57, 26, 121, 40
    db 164, 50, 31, 137, 154, 133, 25, 35, 218
    db 51, 103, 44, 131, 131, 123, 31, 6, 158
    db 86, 40, 64, 135, 148, 224, 45, 183, 128
    db 22, 26, 17, 131, 240, 154, 14, 1, 209
    db 83, 12, 13, 54, 192, 255, 68, 47, 28
    db 45, 16, 21, 91, 64, 222, 7, 1, 197
    db 56, 21, 39, 155, 60, 138, 23, 102, 213
    db 85, 26, 85, 85, 128, 128, 32, 146, 171
    db 18, 11, 7, 63, 144, 171, 4, 4, 246
    db 35, 27, 10, 146, 174, 171, 12, 26, 128
    db 190, 80, 35, 99, 180, 80, 126, 54, 45
    db 85, 126, 47, 87, 176, 51, 41, 20, 32
    db 101, 75, 128, 139, 118, 146, 116, 128, 85
    db 56, 41, 15, 176, 236, 85, 37, 9, 62
    db 146, 36, 19, 30, 171, 255, 97, 27, 20
    db 71, 30, 17, 119, 118, 255, 17, 18, 138
    db 101, 38, 60, 138, 55, 70, 43, 26, 142
    db 138, 45, 61, 62, 219, 1, 81, 188, 64
    db 32, 41, 20, 117, 151, 142, 20, 21, 163
    db 112, 19, 12, 61, 195, 128, 48, 4, 24

; Raw-DEFLATE compressed vp8_default_coeff_probs + vp8_coeff_update_probs (2112 -> 896 B)
; Lazily inflated once into .bss by vp8_ensure_tables (shared with vp8_enc.asm).
vp8_coeff_probs_z:
    db 0xAD,0x93,0x4B,0x48,0x54,0x51,0x18,0xC7,0xB9,0xCB,0x16,0x41,0x41,0x94,0x8B,0x76
    db 0xBD,0x20,0x7A,0x2C,0x0A,0x5A,0xD5,0xAA,0x88,0x02,0xA3,0xA0,0x55,0x51,0x42,0x96
    db 0x41,0x54,0xB4,0x68,0x23,0x49,0x8C,0xBD,0x1F,0x48,0x14,0xD8,0x93,0x48,0xED,0x61
    db 0x4D,0xA5,0x66,0xF9,0x36,0x1F,0x69,0x63,0x33,0x26,0x66,0xE3,0x98,0x39,0x33,0xCD
    db 0x8C,0x0E,0x6A,0xD7,0xC9,0x79,0x39,0x8F,0xFB,0x38,0xE7,0xEB,0xDE,0x73,0xBC,0xE7
    db 0xDC,0xC5,0x0D,0x0B,0x3A,0xAB,0xDF,0xFD,0xF8,0x9E,0xFF,0xEF,0xBB,0x36,0xDB,0x1C
    db 0x0F,0x5D,0xC1,0x10,0xF6,0x12,0x7C,0x5F,0x9C,0x80,0x31,0x0F,0xE8,0x1F,0xC7,0xCE
    db 0x8E,0xA9,0x43,0x03,0x00,0x1A,0x0A,0x87,0xB2,0x10,0x19,0x25,0x58,0x77,0x71,0x1A
    db 0xFB,0x45,0xB8,0xAF,0xE1,0xAE,0x4B,0xAE,0x8C,0xE3,0x1D,0xF1,0x15,0x9A,0x24,0x48
    db 0x02,0xC9,0xD0,0x78,0x3B,0x03,0x91,0x20,0xC1,0xDC,0x93,0xC3,0x10,0x19,0x27,0x28
    db 0x1C,0x51,0x20,0x4E,0x1D,0xEC,0xD7,0xE3,0x6A,0x84,0xE6,0x5D,0x71,0xBA,0x3B,0x19
    db 0x06,0x5A,0xE2,0x33,0x86,0x14,0x75,0xE8,0x2F,0x93,0x61,0x9A,0x76,0x56,0x70,0x74
    db 0x02,0xDC,0x2F,0x69,0x86,0xBB,0x2A,0xC4,0xA8,0xC3,0x9B,0xCB,0x49,0x10,0x43,0x04
    db 0x77,0x17,0xBB,0xE1,0x03,0xAD,0x26,0x08,0x60,0x0C,0x94,0xE6,0x08,0x7C,0x4C,0xC7
    db 0xB2,0x5F,0x81,0xCE,0x96,0x8A,0xB2,0x9B,0x0F,0xB6,0x9C,0x5F,0xEB,0xF0,0xBF,0xAA
    db 0xF1,0x3D,0x54,0xFD,0xC2,0xD6,0xF5,0xB7,0xBE,0x94,0x56,0xFA,0x2B,0x20,0x60,0x13
    db 0x4A,0xE3,0xE0,0x0F,0x92,0x76,0x1A,0x4B,0x44,0xF4,0xC3,0x07,0x3D,0x1A,0xEE,0xC9
    db 0xAF,0x4B,0xD4,0xB4,0x49,0x2E,0xCD,0x2E,0x14,0x4F,0xA2,0xA1,0x8F,0x89,0x6E,0x0D
    db 0xF3,0x0B,0xBF,0xCA,0x4E,0x07,0xB8,0x34,0x87,0x25,0xFB,0x1F,0x27,0xEC,0x2D,0x99
    db 0xAF,0xBA,0xC3,0xA7,0x34,0x88,0xB4,0xE4,0x89,0xDA,0x38,0x4C,0xA4,0x48,0xB2,0x35
    db 0xE7,0x9C,0xA8,0xAF,0x83,0x8E,0x79,0x21,0xAA,0x78,0x07,0xE0,0xA9,0x86,0x07,0xAF
    db 0x84,0x94,0x91,0x36,0x62,0x5D,0x7C,0xB8,0x2A,0xD5,0x5C,0x4E,0xAA,0x09,0xF5,0x12
    db 0x4C,0x4E,0x91,0x0C,0x45,0x37,0xE2,0x30,0x26,0x12,0x5C,0x96,0x5B,0xA7,0x74,0xBA
    db 0xA1,0x4F,0x77,0x78,0xA8,0xE9,0x3B,0x41,0xC2,0x0A,0x4B,0xA6,0x20,0x34,0x46,0x70
    db 0x6D,0x7E,0xAB,0xD2,0xF5,0x1D,0x82,0x44,0x07,0x05,0x3C,0xB4,0x87,0x5E,0x21,0x0B
    db 0xB3,0x02,0x5C,0x15,0xDE,0x40,0x90,0x32,0x9A,0x97,0x55,0xFA,0xBF,0x40,0x87,0x86
    db 0xD5,0xF3,0x83,0xC9,0xCE,0x26,0xC9,0xA1,0x79,0xED,0x58,0xF8,0xD2,0x5F,0xFE,0x36
    db 0x52,0x09,0xA2,0x4D,0xC8,0xCB,0xA0,0xC1,0x06,0x12,0x19,0xDD,0x37,0x23,0xBB,0xE9
    db 0xB2,0x1E,0xE4,0x76,0x65,0x5B,0xBB,0xE8,0x14,0x39,0x51,0x65,0xC4,0x4B,0xDA,0x71
    db 0x6E,0xF0,0x42,0x77,0x33,0xC9,0xBB,0x6D,0x5D,0x5B,0xD4,0x39,0x02,0x61,0xDD,0xA1
    db 0x5D,0x31,0x0A,0x07,0x9E,0x4A,0x46,0x3B,0x25,0x45,0xAC,0x1D,0x61,0x01,0xC3,0xB6
    db 0xE5,0xE3,0x10,0xA1,0x5C,0xCA,0xF7,0x26,0x8C,0x32,0xCC,0x74,0x30,0x8C,0xF1,0x7D
    db 0x0A,0x97,0x54,0x23,0x83,0x67,0x8B,0x6C,0xE0,0xA6,0x03,0x60,0xFB,0xDB,0xE7,0xCA
    db 0xF1,0x4C,0x35,0xB7,0xFB,0xCA,0x62,0xD5,0x70,0x76,0x65,0xFD,0xE4,0x8B,0xC6,0x70
    db 0x15,0xB4,0xD8,0x36,0xAF,0xBB,0xE6,0xBD,0x53,0x1B,0xB3,0xC3,0xB0,0x4D,0x38,0x35
    db 0x2E,0xF7,0xB4,0x67,0x1E,0x69,0xC9,0x9F,0x9D,0x08,0xAB,0xEE,0x6F,0x50,0xA5,0x85
    db 0xAD,0xCA,0xAD,0x98,0x7C,0xF5,0x2E,0x55,0xAB,0xAF,0x7B,0xA3,0x2F,0xED,0xE8,0x91
    db 0x7C,0x1A,0x16,0xED,0x6C,0x4F,0x36,0x74,0xCA,0x7E,0x0D,0x73,0xB6,0x9F,0xF3,0xDE
    db 0xB7,0x27,0xEB,0x75,0x87,0xFA,0x90,0xE4,0x8D,0x91,0xB5,0x94,0xDE,0x1E,0x55,0x87
    db 0xFB,0x40,0x3F,0xE6,0xA5,0xC7,0xED,0x89,0x86,0x0F,0x38,0xA0,0x3B,0xEC,0x19,0x57
    db 0x3F,0xF7,0x92,0x5D,0x9C,0x29,0x18,0xC8,0xB4,0x76,0xC3,0x4F,0x0D,0x17,0xE5,0xDD
    db 0x4B,0x3E,0x79,0x0D,0xBD,0xFA,0x98,0x3F,0xB2,0x30,0xEC,0x21,0xFD,0x3E,0xAF,0x4E
    db 0xAB,0x53,0x7D,0x64,0xD2,0xF5,0xA7,0xBF,0x81,0x7B,0x90,0xEE,0xA2,0x30,0x82,0x06
    db 0x87,0x08,0x96,0xEC,0xF5,0xA8,0x4E,0x17,0xF9,0x21,0x57,0xEF,0x2E,0x8B,0x55,0x34
    db 0xD1,0x83,0xE1,0xA2,0xCE,0x70,0x9C,0x36,0xFD,0x22,0x73,0xBD,0x9A,0x34,0xC3,0x40
    db 0x5C,0x35,0x50,0x42,0x88,0x99,0x67,0x98,0x55,0xC4,0xD8,0x40,0x64,0x4A,0x91,0x66
    db 0xD6,0x28,0x62,0x88,0x81,0x21,0x64,0x19,0x2A,0x26,0xAB,0xE9,0xF1,0x30,0x05,0x5B
    db 0x66,0xC0,0xC8,0xF8,0x90,0xB9,0x1D,0xC3,0xDF,0xBF,0xEF,0x1C,0x43,0x6A,0x1C,0xCD
    db 0x06,0x8B,0x72,0x5C,0x46,0xB3,0xD5,0x79,0xB6,0x00,0xEF,0x61,0x1A,0x71,0xE6,0x53
    db 0x48,0xD6,0x95,0xB9,0x26,0x99,0x3F,0x38,0x30,0xB3,0x6A,0xDD,0xA5,0xB5,0xBE,0x66
    db 0x07,0x66,0x97,0x4D,0xC6,0x7F,0xD0,0xA1,0x59,0x61,0x81,0xA2,0x32,0x63,0x44,0x2A
    db 0x4A,0x12,0x19,0xB2,0xF2,0x26,0x23,0xA6,0xB5,0x20,0x2E,0x84,0x69,0x43,0xD8,0xB2
    db 0x34,0xB6,0x98,0xE7,0x0F,0x4D,0xFE,0x4B,0xEB,0xFF,0xF5,0x65,0x39,0xCA,0x58,0xC5
    db 0x6C,0xC5,0x12,0x13,0x98,0xFF,0x01,0x69,0x8E,0x2A,0xE6,0x07,0x8A,0x55,0x7E,0x19
    db 0x3C,0xCA,0x34,0xB3,0xC2,0x28,0xC5,0x11,0x71,0x51,0x35,0x55,0x59,0x5E,0x64,0xA9
    db 0x14,0x3F,0x13,0xC9,0x6C,0xC6,0x16,0x37,0x27,0xCF,0x35,0xB1,0xB5,0xD4,0xBF,0x01
vp8_coeff_probs_z_len equ $ - vp8_coeff_probs_z

section .text

global vp8_decode_frame, webp_decode, vp8_ensure_tables
global webm_decode, webm_tick_videos, webm_reset_videos
global vp8_bool_init, vp8_read_bool, vp8_read_lit, vp8_read_signed, vp8_read_tree

; ============================================================================
; Lazy Table Decompression (shared by VP8 decoder & VP8 encoder)
; vp8_ensure_tables() -> rax = &vp8_default_coeff_probs (+1056 = update_probs)
; ============================================================================
vp8_ensure_tables:
    cmp byte [rel vp8_tables_inflated], 0
    jne .ready
    push rdi
    push rsi
    push rdx
    push rcx
    push r8
    push r9
    push r10                    ; 7 pushes + ret = 64B (16-byte aligned)
    lea rdi, [rel vp8_coeff_probs_z]
    mov esi, vp8_coeff_probs_z_len
    lea rdx, [rel vp8_default_coeff_probs]
    mov ecx, VP8_COEFF_RAW_LEN
    xor r8d, r8d
    call inflate_raw
    mov byte [rel vp8_tables_inflated], 1
    pop r10
    pop r9
    pop r8
    pop rcx
    pop rdx
    pop rsi
    pop rdi
.ready:
    lea rax, [rel vp8_default_coeff_probs]
    ret

; ============================================================================
; Boolean Arithmetic Range Decoder (RFC 6386 Section 7.3)
; ============================================================================

; vp8_bool_init(rdi=bd, rsi=buf, rdx=len)
vp8_bool_init:
    mov [rdi + BD_PTR], rsi
    lea rax, [rsi + rdx]
    mov [rdi + BD_END], rax
    mov dword [rdi + BD_RANGE], 255
    mov dword [rdi + BD_BITCNT], 0
    xor eax, eax
    cmp rsi, [rdi + BD_END]
    jae .store
    movzx eax, byte [rsi]
    shl eax, 8
    inc rsi
    cmp rsi, [rdi + BD_END]
    jae .store
    movzx ecx, byte [rsi]
    or eax, ecx
    inc rsi
.store:
    mov [rdi + BD_PTR], rsi
    mov [rdi + BD_VALUE], eax
    ret

; vp8_read_bool(rdi=bd, esi=prob) -> eax (0 or 1)
vp8_read_bool:
    mov r8d, [rdi + BD_RANGE]
    lea eax, [r8d - 1]
    imul eax, esi
    shr eax, 8
    inc eax                     ; split = 1 + (((range - 1) * prob) >> 8)
    mov ecx, eax
    shl ecx, 8                  ; bigsplit = split << 8
    mov edx, [rdi + BD_VALUE]
    xor r9d, r9d                ; bit = 0
    cmp edx, ecx
    jb .is_zero
    mov r9d, 1                  ; bit = 1
    sub r8d, eax                ; range -= split
    sub edx, ecx                ; value -= bigsplit
    jmp .renorm
.is_zero:
    mov r8d, eax                ; range = split
.renorm:
    mov r10d, [rdi + BD_BITCNT]
.renorm_loop:
    cmp r8d, 128
    jae .done
    shl edx, 1
    shl r8d, 1
    inc r10d
    cmp r10d, 8
    jne .renorm_loop
    xor r10d, r10d
    mov r11, [rdi + BD_PTR]
    cmp r11, [rdi + BD_END]
    jae .renorm_loop
    movzx ecx, byte [r11]
    or edx, ecx
    inc r11
    mov [rdi + BD_PTR], r11
    jmp .renorm_loop
.done:
    mov [rdi + BD_RANGE], r8d
    mov [rdi + BD_VALUE], edx
    mov [rdi + BD_BITCNT], r10d
    mov eax, r9d
    ret

; vp8_read_lit(rdi=bd, esi=num_bits) -> eax (unsigned literal)
vp8_read_lit:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi
    xor r13d, r13d
.loop:
    test r12d, r12d
    jle .done
    mov rdi, rbx
    mov esi, 128
    call vp8_read_bool
    shl r13d, 1
    or r13d, eax
    dec r12d
    jmp .loop
.done:
    mov eax, r13d
    pop r13
    pop r12
    pop rbx
    ret

; vp8_read_signed(rdi=bd, esi=num_bits) -> eax (signed int32)
vp8_read_signed:
    push rbx
    push r12
    mov rbx, rdi
    call vp8_read_lit
    mov r12d, eax
    mov rdi, rbx
    mov esi, 128
    call vp8_read_bool
    test eax, eax
    jz .pos
    neg r12d
.pos:
    mov eax, r12d
    pop r12
    pop rbx
    ret

; vp8_read_tree(rdi=bd, rsi=tree_ptr, rdx=probs_ptr) -> eax (leaf symbol)
vp8_read_tree:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                ; bd
    mov r12, rsi                ; tree
    mov r13, rdx                ; probs
    xor r14d, r14d              ; i = 0
.loop:
    mov eax, r14d
    shr eax, 1
    movzx esi, byte [r13 + rax]
    mov rdi, rbx
    call vp8_read_bool
    add eax, r14d
    movsx r14d, byte [r12 + rax]
    test r14d, r14d
    jg .loop
    neg r14d
    mov eax, r14d
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Internal: vp8_read_cat(rdi=bd, rsi=pcat_ptr) -> eax (extra value)
vp8_read_cat:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    xor r13d, r13d
.loop:
    movzx esi, byte [r12]
    test esi, esi
    jz .done
    mov rdi, rbx
    call vp8_read_bool
    shl r13d, 1
    or r13d, eax
    inc r12
    jmp .loop
.done:
    mov eax, r13d
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Inverse 4x4 Walsh-Hadamard Transform (RFC 6386 Section 14.4)
; vp8_iwht4x4(rdi=in_i32_16, rsi=out_i32_16)
; ============================================================================
vp8_iwht4x4:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; tmp[16] (64 B) + align

    ; Column pass: c = 0..3
    xor ecx, ecx
.col:
    cmp ecx, 4
    jae .row_init
    mov r8d,  [rdi + rcx*4]         ; ip[0]
    mov r9d,  [rdi + rcx*4 + 16]    ; ip[4]
    mov r10d, [rdi + rcx*4 + 32]    ; ip[8]
    mov r11d, [rdi + rcx*4 + 48]    ; ip[12]

    lea eax, [r8d + r11d]           ; a = ip[0] + ip[12]
    lea edx, [r9d + r10d]           ; b = ip[4] + ip[8]
    mov r12d, r9d
    sub r12d, r10d                  ; c = ip[4] - ip[8]
    mov r13d, r8d
    sub r13d, r11d                  ; d = ip[0] - ip[12]

    lea r14d, [eax + edx]           ; a + b
    mov [rsp + rcx*4], r14d
    lea r14d, [r12d + r13d]         ; c + d
    mov [rsp + rcx*4 + 16], r14d
    mov r14d, eax
    sub r14d, edx                   ; a - b
    mov [rsp + rcx*4 + 32], r14d
    mov r14d, r13d
    sub r14d, r12d                  ; d - c
    mov [rsp + rcx*4 + 48], r14d

    inc ecx
    jmp .col

.row_init:
    xor ecx, ecx
.row:
    cmp ecx, 4
    jae .done
    mov eax, ecx
    shl eax, 4                      ; row * 16 bytes
    mov r8d,  [rsp + rax]           ; t[0]
    mov r9d,  [rsp + rax + 4]       ; t[1]
    mov r10d, [rsp + rax + 8]       ; t[2]
    mov r11d, [rsp + rax + 12]      ; t[3]

    lea ebx,  [r8d + r11d]          ; a = t[0] + t[3]
    lea edx,  [r9d + r10d]          ; b = t[1] + t[2]
    mov r12d, r9d
    sub r12d, r10d                  ; c = t[1] - t[2]
    mov r13d, r8d
    sub r13d, r11d                  ; d = t[0] - t[3]

    lea r14d, [ebx + edx + 3]
    sar r14d, 3
    mov [rsi + rax], r14d

    lea r14d, [r12d + r13d + 3]
    sar r14d, 3
    mov [rsi + rax + 4], r14d

    mov r14d, ebx
    sub r14d, edx
    add r14d, 3
    sar r14d, 3
    mov [rsi + rax + 8], r14d

    mov r14d, r13d
    sub r14d, r12d
    add r14d, 3
    sar r14d, 3
    mov [rsi + rax + 12], r14d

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

; ============================================================================
; Inverse 4x4 DCT + Residual Add (RFC 6386 Section 14.3)
; vp8_idct4x4_add(rdi=coeffs_i32_16, rsi=dst_ptr, edx=stride)
; ============================================================================
vp8_idct4x4_add:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72                 ; tmp[16] (64 B) + align

    movsxd rbx, edx             ; stride

    ; Pass 1: columns c = 0..3
    xor ecx, ecx
.col:
    cmp ecx, 4
    jae .row_init
    mov r8d,  [rdi + rcx*4]         ; ip[0]
    mov r9d,  [rdi + rcx*4 + 16]    ; ip[4]
    mov r10d, [rdi + rcx*4 + 32]    ; ip[8]
    mov r11d, [rdi + rcx*4 + 48]    ; ip[12]

    lea r12d, [r8d + r10d]          ; a1 = ip[0] + ip[8]
    mov r13d, r8d
    sub r13d, r10d                  ; b1 = ip[0] - ip[8]

    ; t1 = (ip[4] * 35468) >> 16
    imul eax, r9d, 35468
    sar eax, 16
    ; t2 = ip[12] + ((ip[12] * 20091) >> 16)
    imul edx, r11d, 20091
    sar edx, 16
    add edx, r11d
    mov r14d, eax
    sub r14d, edx                   ; c1 = t1 - t2

    ; t1 = ip[4] + ((ip[4] * 20091) >> 16)
    imul eax, r9d, 20091
    sar eax, 16
    add eax, r9d
    ; t2 = (ip[12] * 35468) >> 16
    imul edx, r11d, 35468
    sar edx, 16
    lea r15d, [eax + edx]           ; d1 = t1 + t2

    lea eax, [r12d + r15d]
    mov [rsp + rcx*4], eax          ; tmp[0] = a1 + d1
    mov eax, r12d
    sub eax, r15d
    mov [rsp + rcx*4 + 48], eax     ; tmp[12] = a1 - d1
    lea eax, [r13d + r14d]
    mov [rsp + rcx*4 + 16], eax     ; tmp[4] = b1 + c1
    mov eax, r13d
    sub eax, r14d
    mov [rsp + rcx*4 + 32], eax     ; tmp[8] = b1 - c1

    inc ecx
    jmp .col

.row_init:
    xor ecx, ecx
.row:
    cmp ecx, 4
    jae .done
    mov eax, ecx
    shl eax, 4
    mov r8d,  [rsp + rax]           ; t[0]
    mov r9d,  [rsp + rax + 4]       ; t[1]
    mov r10d, [rsp + rax + 8]       ; t[2]
    mov r11d, [rsp + rax + 12]      ; t[3]

    lea r12d, [r8d + r10d]          ; a1
    mov r13d, r8d
    sub r13d, r10d                  ; b1

    imul eax, r9d, 35468
    sar eax, 16
    imul edx, r11d, 20091
    sar edx, 16
    add edx, r11d
    mov r14d, eax
    sub r14d, edx                   ; c1

    imul eax, r9d, 20091
    sar eax, 16
    add eax, r9d
    imul edx, r11d, 35468
    sar edx, 16
    lea r15d, [eax + edx]           ; d1

    ; Output 4 pixels with clamping [0..255]
    ; col 0: (a1 + d1 + 4) >> 3
    lea eax, [r12d + r15d + 4]
    sar eax, 3
    movzx edx, byte [rsi]
    add eax, edx
    test eax, eax
    jns .c0_hi
    xor eax, eax
.c0_hi:
    cmp eax, 255
    jle .c0_st
    mov eax, 255
.c0_st:
    mov [rsi], al

    ; col 1: (b1 + c1 + 4) >> 3
    lea eax, [r13d + r14d + 4]
    sar eax, 3
    movzx edx, byte [rsi + 1]
    add eax, edx
    test eax, eax
    jns .c1_hi
    xor eax, eax
.c1_hi:
    cmp eax, 255
    jle .c1_st
    mov eax, 255
.c1_st:
    mov [rsi + 1], al

    ; col 2: (b1 - c1 + 4) >> 3
    mov eax, r13d
    sub eax, r14d
    add eax, 4
    sar eax, 3
    movzx edx, byte [rsi + 2]
    add eax, edx
    test eax, eax
    jns .c2_hi
    xor eax, eax
.c2_hi:
    cmp eax, 255
    jle .c2_st
    mov eax, 255
.c2_st:
    mov [rsi + 2], al

    ; col 3: (a1 - d1 + 4) >> 3
    mov eax, r12d
    sub eax, r15d
    add eax, 4
    sar eax, 3
    movzx edx, byte [rsi + 3]
    add eax, edx
    test eax, eax
    jns .c3_hi
    xor eax, eax
.c3_hi:
    cmp eax, 255
    jle .c3_st
    mov eax, 255
.c3_st:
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

; ============================================================================
; DCT/WHT Block Token Decoder (RFC 6386 Section 13.2)
; vp8_decode_block(rdi=ctx, rsi=bd, edx=plane, ecx=first_coeff, r8d=init_ctx,
;                  r9d=dc_q, [rsp+8]=ac_q, [rsp+16]=out_i32_16) -> eax (has_nz)
; ============================================================================
vp8_decode_block:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56                 ; 6 pushes + ret + 56 = 112 (16-byte aligned!)

    ; [rbp + 16] = ac_q
    ; [rbp + 24] = out_i32_16
    ; Locals:
    ; [rsp + 0]  = plane_probs_base (ctx + VP8_COEFF_PROBS + plane * 264)
    ; [rsp + 8]  = out_ptr
    ; [rsp + 16] = dc_q (d)
    ; [rsp + 20] = ac_q (d)
    ; [rsp + 24] = skip_eob (d)
    ; [rsp + 28] = has_nz (d)
    ; [rsp + 32] = cur_probs (qword)

    mov rbx, rsi                ; bd
    imul eax, edx, 264          ; 8 * 3 * 11 = 264 bytes per plane
    lea rax, [rdi + VP8_COEFF_PROBS + rax]
    mov [rsp + 0], rax
    mov rax, [rbp + 24]
    mov [rsp + 8], rax
    mov [rsp + 16], r9d         ; dc_q
    mov eax, [rbp + 16]
    mov [rsp + 20], eax         ; ac_q
    mov dword [rsp + 24], 0     ; skip_eob = 0
    mov dword [rsp + 28], 0     ; has_nz = 0

    ; Zero out_i32_16 (64 bytes)
    mov r10, [rsp + 8]
    pxor xmm0, xmm0
    movdqu [r10], xmm0
    movdqu [r10 + 16], xmm0
    movdqu [r10 + 32], xmm0
    movdqu [r10 + 48], xmm0

    mov r12d, ecx               ; i = first_coeff (0 or 1)
    mov r13d, r8d               ; tok_ctx (0, 1, or 2)

.tok_loop:
    cmp r12d, 16
    jae .done

    ; probs = plane_probs_base + band[i]*33 + tok_ctx*11
    lea rax, [rel vp8_coeff_bands]
    movzx eax, byte [rax + r12]
    imul eax, 33
    imul ecx, r13d, 11
    add eax, ecx
    add rax, [rsp + 0]
    mov r14, rax                ; cur_probs
    mov [rsp + 32], r14

    ; EOB check unless previous token was ZERO
    cmp dword [rsp + 24], 0
    jne .chk_zero
    mov rdi, rbx
    movzx esi, byte [r14 + 0]
    call vp8_read_bool
    test eax, eax
    jz .done                    ; EOB!

.chk_zero:
    mov rdi, rbx
    movzx esi, byte [r14 + 1]
    call vp8_read_bool
    test eax, eax
    jnz .nonzero
    ; Token == DCT_0 (zero)
    xor r13d, r13d              ; tok_ctx = 0
    mov dword [rsp + 24], 1     ; skip_eob = 1
    inc r12d
    jmp .tok_loop

.nonzero:
    mov dword [rsp + 24], 0     ; skip_eob = 0
    mov dword [rsp + 28], 1     ; has_nz = 1

    ; Prob[2]: 0 -> 1, 1 -> >1
    mov rdi, rbx
    movzx esi, byte [r14 + 2]
    call vp8_read_bool
    test eax, eax
    jnz .gt1
    mov r15d, 1                 ; val = 1
    mov r13d, 1                 ; next_ctx = 1
    jmp .read_sign

.gt1:
    mov r13d, 2                 ; next_ctx = 2
    mov rdi, rbx
    movzx esi, byte [r14 + 3]
    call vp8_read_bool
    test eax, eax
    jnz .gt4

    ; 2..4
    mov rdi, rbx
    movzx esi, byte [r14 + 4]
    call vp8_read_bool
    test eax, eax
    jnz .is_3_4
    mov r15d, 2
    jmp .read_sign
.is_3_4:
    mov rdi, rbx
    movzx esi, byte [r14 + 5]
    call vp8_read_bool
    lea r15d, [eax + 3]
    jmp .read_sign

.gt4:
    mov rdi, rbx
    movzx esi, byte [r14 + 6]
    call vp8_read_bool
    test eax, eax
    jnz .gt10

    ; cat1 (5..6) or cat2 (7..10)
    mov rdi, rbx
    movzx esi, byte [r14 + 7]
    call vp8_read_bool
    test eax, eax
    jnz .cat2
    mov rdi, rbx
    lea rsi, [rel vp8_pcat1]
    call vp8_read_cat
    lea r15d, [eax + 5]
    jmp .read_sign
.cat2:
    mov rdi, rbx
    lea rsi, [rel vp8_pcat2]
    call vp8_read_cat
    lea r15d, [eax + 7]
    jmp .read_sign

.gt10:
    mov rdi, rbx
    movzx esi, byte [r14 + 8]
    call vp8_read_bool
    test eax, eax
    jnz .gt34

    ; cat3 (11..18) or cat4 (19..34)
    mov rdi, rbx
    movzx esi, byte [r14 + 9]
    call vp8_read_bool
    test eax, eax
    jnz .cat4
    mov rdi, rbx
    lea rsi, [rel vp8_pcat3]
    call vp8_read_cat
    lea r15d, [eax + 11]
    jmp .read_sign
.cat4:
    mov rdi, rbx
    lea rsi, [rel vp8_pcat4]
    call vp8_read_cat
    lea r15d, [eax + 19]
    jmp .read_sign

.gt34:
    ; cat5 (35..66) or cat6 (67..2048)
    mov rdi, rbx
    movzx esi, byte [r14 + 10]
    call vp8_read_bool
    test eax, eax
    jnz .cat6
    mov rdi, rbx
    lea rsi, [rel vp8_pcat5]
    call vp8_read_cat
    lea r15d, [eax + 35]
    jmp .read_sign
.cat6:
    mov rdi, rbx
    lea rsi, [rel vp8_pcat6]
    call vp8_read_cat
    lea r15d, [eax + 67]

.read_sign:
    mov rdi, rbx
    mov esi, 128
    call vp8_read_bool
    test eax, eax
    jz .dequant
    neg r15d

.dequant:
    mov eax, [rsp + 20]         ; ac_q
    test r12d, r12d
    jnz .mul_q
    mov eax, [rsp + 16]         ; dc_q
.mul_q:
    imul r15d, eax
    lea rax, [rel vp8_zigzag]
    movzx eax, byte [rax + r12]
    mov rcx, [rsp + 8]
    mov [rcx + rax*4], r15d

    inc r12d
    jmp .tok_loop

.done:
    mov eax, [rsp + 28]         ; has_nz
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; 16x16 Luma & 8x8 Chroma Intra Prediction (RFC 6386 Section 12.2 & 12.3)
; vp8_pred_nxn(rdi=dst, esi=stride, edx=mode, ecx=mb_x, r8d=mb_y, r9d=size(16|8))
; ============================================================================
vp8_pred_nxn:
    push rbx
    push r12
    push r13
    push r14
    push r15
    movsxd rbx, esi             ; stride
    mov r12d, r9d               ; N (16 or 8)

    cmp edx, DC_PRED
    je .m_dc
    cmp edx, V_PRED
    je .m_v
    cmp edx, H_PRED
    je .m_h
    ; TM_PRED (mode == 3)
    jmp .m_tm

.m_dc:
    xor eax, eax                ; sum = 0
    xor r10d, r10d              ; shift_add = 0
    mov r11d, 3                 ; shift = 3 (for N=8)
    cmp r12d, 16
    jne .dc_chk
    mov r11d, 4                 ; shift = 4 (for N=16)
.dc_chk:
    test r8d, r8d
    jnz .dc_has_top
    test ecx, ecx
    jnz .dc_left_only
    ; Neither top nor left -> 128
    mov eax, 128
    jmp .dc_fill

.dc_has_top:
    ; Sum above row
    mov r14, rdi
    sub r14, rbx
    xor r13d, r13d
.dc_tloop:
    cmp r13d, r12d
    jae .dc_top_done
    movzx r15d, byte [r14 + r13]
    add eax, r15d
    inc r13d
    jmp .dc_tloop
.dc_top_done:
    test ecx, ecx
    jz .dc_div                  ; top only
    inc r11d                    ; both top & left -> shift++

.dc_left_only:
    mov r14, rdi
    xor r13d, r13d
.dc_lloop:
    cmp r13d, r12d
    jae .dc_div
    movzx r15d, byte [r14 - 1]
    add eax, r15d
    add r14, rbx
    inc r13d
    jmp .dc_lloop

.dc_div:
    mov ecx, r11d
    mov edx, 1
    shl edx, cl
    shr edx, 1                  ; rounding = 1 << (shift - 1)
    add eax, edx
    shr eax, cl

.dc_fill:
    mov r14, rdi
    xor r13d, r13d
.dcf_r:
    cmp r13d, r12d
    jae .done
    xor r15d, r15d
.dcf_c:
    cmp r15d, r12d
    jae .dcf_rn
    mov [r14 + r15], al
    inc r15d
    jmp .dcf_c
.dcf_rn:
    add r14, rbx
    inc r13d
    jmp .dcf_r

.m_v:
    ; Copy row above into all N rows
    mov r14, rdi
    sub r14, rbx                ; above row ptr
    mov r15, rdi
    xor r13d, r13d
.v_r:
    cmp r13d, r12d
    jae .done
    cmp r12d, 16
    jne .v_8
    movdqu xmm0, [r14]
    movdqu [r15], xmm0
    jmp .v_rn
.v_8:
    mov rax, [r14]
    mov [r15], rax
.v_rn:
    add r15, rbx
    inc r13d
    jmp .v_r

.m_h:
    ; Replicate left pixel across each row
    mov r14, rdi
    xor r13d, r13d
.h_r:
    cmp r13d, r12d
    jae .done
    movzx eax, byte [r14 - 1]
    xor r15d, r15d
.h_c:
    cmp r15d, r12d
    jae .h_rn
    mov [r14 + r15], al
    inc r15d
    jmp .h_c
.h_rn:
    add r14, rbx
    inc r13d
    jmp .h_r

.m_tm:
    ; dst[r,c] = clamp(L[r] + A[c] - P, 0, 255)
    mov r14, rdi
    sub r14, rbx                ; above row A[0..N-1]
    movzx r10d, byte [r14 - 1]  ; P = A[-1]
    mov r15, rdi
    xor r13d, r13d              ; r = 0..N-1
.tm_r:
    cmp r13d, r12d
    jae .done
    movzx r11d, byte [r15 - 1]
    sub r11d, r10d              ; L[r] - P
    xor ecx, ecx
.tm_c:
    cmp ecx, r12d
    jae .tm_rn
    movzx eax, byte [r14 + rcx]
    add eax, r11d
    test eax, eax
    jns .tm_hi
    xor eax, eax
.tm_hi:
    cmp eax, 255
    jle .tm_st
    mov eax, 255
.tm_st:
    mov [r15 + rcx], al
    inc ecx
    jmp .tm_c
.tm_rn:
    add r15, rbx
    inc r13d
    jmp .tm_r

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; 4x4 Subblock Intra Prediction — All 10 B_PRED Modes (RFC 6386 Section 12.3)
; vp8_pred_4x4(rdi=dst, esi=stride, edx=bmode, rcx=topright4_ptr, r8d=bx)
; ============================================================================
%macro AVG2 3
    ; %1 = (byte[%2] + byte[%3] + 1) >> 1
    movzx %1, byte [%2]
    movzx r10d, byte [%3]
    add %1, r10d
    inc %1
    shr %1, 1
%endmacro

%macro AVG3 4
    ; %1 = (byte[%2] + 2*byte[%3] + byte[%4] + 2) >> 2
    movzx %1, byte [%3]
    shl %1, 1
    movzx r10d, byte [%2]
    add %1, r10d
    movzx r10d, byte [%4]
    add %1, r10d
    add %1, 2
    shr %1, 2
%endmacro

vp8_pred_4x4:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48
    ; Stack arrays:
    ; [rsp + 0..8]   = A[-1..7]  (so A[k] is at [rsp + 1 + k])
    ; [rsp + 16..20] = L[-1..3]  (so L[k] is at [rsp + 17 + k])
    ; [rsp + 24..32] = E[0..8]   (L[3],L[2],L[1],L[0],P,A[0],A[1],A[2],A[3])

    movsxd rbx, esi             ; stride
    mov r12, rdi                ; dst row 0
    lea r13, [r12 + rbx]        ; dst row 1
    lea r14, [r13 + rbx]        ; dst row 2
    lea r15, [r14 + rbx]        ; dst row 3

    ; Load A[-1..3] from row above
    mov r11, r12
    sub r11, rbx
    mov al, [r11 - 1]
    mov [rsp + 0], al           ; A[-1] = P
    mov [rsp + 16], al          ; L[-1] = P
    mov [rsp + 28], al          ; E[4]  = P
    mov eax, [r11]
    mov [rsp + 1], eax          ; A[0..3]
    mov [rsp + 29], eax         ; E[5..8] = A[0..3]

    ; Load A[4..7]: from topright4_ptr if bx == 3, else from r11 + 4
    cmp r8d, 3
    je .use_tr
    mov eax, [r11 + 4]
    jmp .st_tr
.use_tr:
    mov eax, [rcx]
.st_tr:
    mov [rsp + 5], eax          ; A[4..7]

    ; Load L[0..3] and E[0..3]
    mov al, [r12 - 1]
    mov [rsp + 17], al          ; L[0]
    mov [rsp + 27], al          ; E[3]
    mov al, [r13 - 1]
    mov [rsp + 18], al          ; L[1]
    mov [rsp + 26], al          ; E[2]
    mov al, [r14 - 1]
    mov [rsp + 19], al          ; L[2]
    mov [rsp + 25], al          ; E[1]
    mov al, [r15 - 1]
    mov [rsp + 20], al          ; L[3]
    mov [rsp + 24], al          ; E[0]

    cmp edx, B_DC_PRED
    je .b_dc
    cmp edx, B_TM_PRED
    je .b_tm
    cmp edx, B_VE_PRED
    je .b_ve
    cmp edx, B_HE_PRED
    je .b_he
    cmp edx, B_LD_PRED
    je .b_ld
    cmp edx, B_RD_PRED
    je .b_rd
    cmp edx, B_VR_PRED
    je .b_vr
    cmp edx, B_VL_PRED
    je .b_vl
    cmp edx, B_HD_PRED
    je .b_hd
    jmp .b_hu

.b_dc:
    mov eax, 4
    movzx ecx, byte [rsp + 1]
    add eax, ecx
    movzx ecx, byte [rsp + 2]
    add eax, ecx
    movzx ecx, byte [rsp + 3]
    add eax, ecx
    movzx ecx, byte [rsp + 4]
    add eax, ecx
    movzx ecx, byte [rsp + 17]
    add eax, ecx
    movzx ecx, byte [rsp + 18]
    add eax, ecx
    movzx ecx, byte [rsp + 19]
    add eax, ecx
    movzx ecx, byte [rsp + 20]
    add eax, ecx
    shr eax, 3
    imul eax, 0x01010101
    mov [r12], eax
    mov [r13], eax
    mov [r14], eax
    mov [r15], eax
    jmp .done

.b_tm:
    movzx r9d, byte [rsp + 0]   ; P
    xor ecx, ecx                ; row 0..3
.btm_r:
    cmp ecx, 4
    jae .done
    movzx r10d, byte [rsp + 17 + rcx]
    sub r10d, r9d               ; L[r] - P
    ; Select row ptr
    mov r11, r12
    cmp ecx, 1
    jne .btm_r2
    mov r11, r13
.btm_r2:
    cmp ecx, 2
    jne .btm_r3
    mov r11, r14
.btm_r3:
    cmp ecx, 3
    jne .btm_c0
    mov r11, r15
.btm_c0:
    xor edx, edx
.btm_c:
    cmp edx, 4
    jae .btm_rn
    movzx eax, byte [rsp + 1 + rdx]
    add eax, r10d
    test eax, eax
    jns .btm_hi
    xor eax, eax
.btm_hi:
    cmp eax, 255
    jle .btm_st
    mov eax, 255
.btm_st:
    mov [r11 + rdx], al
    inc edx
    jmp .btm_c
.btm_rn:
    inc ecx
    jmp .btm_r

.b_ve:
    AVG3 eax, rsp+0, rsp+1, rsp+2
    mov [r12+0], al
    mov [r13+0], al
    mov [r14+0], al
    mov [r15+0], al
    AVG3 eax, rsp+1, rsp+2, rsp+3
    mov [r12+1], al
    mov [r13+1], al
    mov [r14+1], al
    mov [r15+1], al
    AVG3 eax, rsp+2, rsp+3, rsp+4
    mov [r12+2], al
    mov [r13+2], al
    mov [r14+2], al
    mov [r15+2], al
    AVG3 eax, rsp+3, rsp+4, rsp+5
    mov [r12+3], al
    mov [r13+3], al
    mov [r14+3], al
    mov [r15+3], al
    jmp .done

.b_he:
    AVG3 eax, rsp+16, rsp+17, rsp+18
    imul eax, 0x01010101
    mov [r12], eax
    AVG3 eax, rsp+17, rsp+18, rsp+19
    imul eax, 0x01010101
    mov [r13], eax
    AVG3 eax, rsp+18, rsp+19, rsp+20
    imul eax, 0x01010101
    mov [r14], eax
    AVG3 eax, rsp+19, rsp+20, rsp+20
    imul eax, 0x01010101
    mov [r15], eax
    jmp .done

.b_ld:
    ; A[k] = rsp + 1 + k
    AVG3 eax, rsp+1, rsp+2, rsp+3
    mov [r12+0], al
    AVG3 eax, rsp+2, rsp+3, rsp+4
    mov [r12+1], al
    mov [r13+0], al
    AVG3 eax, rsp+3, rsp+4, rsp+5
    mov [r12+2], al
    mov [r13+1], al
    mov [r14+0], al
    AVG3 eax, rsp+4, rsp+5, rsp+6
    mov [r12+3], al
    mov [r13+2], al
    mov [r14+1], al
    mov [r15+0], al
    AVG3 eax, rsp+5, rsp+6, rsp+7
    mov [r13+3], al
    mov [r14+2], al
    mov [r15+1], al
    AVG3 eax, rsp+6, rsp+7, rsp+8
    mov [r14+3], al
    mov [r15+2], al
    AVG3 eax, rsp+7, rsp+8, rsp+8
    mov [r15+3], al
    jmp .done

.b_rd:
    ; E[k] = rsp + 24 + k
    AVG3 eax, rsp+24, rsp+25, rsp+26
    mov [r15+0], al
    AVG3 eax, rsp+25, rsp+26, rsp+27
    mov [r15+1], al
    mov [r14+0], al
    AVG3 eax, rsp+26, rsp+27, rsp+28
    mov [r15+2], al
    mov [r14+1], al
    mov [r13+0], al
    AVG3 eax, rsp+27, rsp+28, rsp+29
    mov [r15+3], al
    mov [r14+2], al
    mov [r13+1], al
    mov [r12+0], al
    AVG3 eax, rsp+28, rsp+29, rsp+30
    mov [r14+3], al
    mov [r13+2], al
    mov [r12+1], al
    AVG3 eax, rsp+29, rsp+30, rsp+31
    mov [r13+3], al
    mov [r12+2], al
    AVG3 eax, rsp+30, rsp+31, rsp+32
    mov [r12+3], al
    jmp .done

.b_vr:
    AVG3 eax, rsp+25, rsp+26, rsp+27
    mov [r15+0], al
    AVG3 eax, rsp+26, rsp+27, rsp+28
    mov [r14+0], al
    AVG3 eax, rsp+27, rsp+28, rsp+29
    mov [r15+1], al
    mov [r13+0], al
    AVG2 eax, rsp+28, rsp+29
    mov [r14+1], al
    mov [r12+0], al
    AVG3 eax, rsp+28, rsp+29, rsp+30
    mov [r15+2], al
    mov [r13+1], al
    AVG2 eax, rsp+29, rsp+30
    mov [r14+2], al
    mov [r12+1], al
    AVG3 eax, rsp+29, rsp+30, rsp+31
    mov [r15+3], al
    mov [r13+2], al
    AVG2 eax, rsp+30, rsp+31
    mov [r14+3], al
    mov [r12+2], al
    AVG3 eax, rsp+30, rsp+31, rsp+32
    mov [r13+3], al
    AVG2 eax, rsp+31, rsp+32
    mov [r12+3], al
    jmp .done

.b_vl:
    AVG2 eax, rsp+1, rsp+2
    mov [r12+0], al
    AVG3 eax, rsp+1, rsp+2, rsp+3
    mov [r13+0], al
    AVG2 eax, rsp+2, rsp+3
    mov [r14+0], al
    mov [r12+1], al
    AVG3 eax, rsp+2, rsp+3, rsp+4
    mov [r13+1], al
    mov [r15+0], al
    AVG2 eax, rsp+3, rsp+4
    mov [r14+1], al
    mov [r12+2], al
    AVG3 eax, rsp+3, rsp+4, rsp+5
    mov [r15+1], al
    mov [r13+2], al
    AVG2 eax, rsp+4, rsp+5
    mov [r14+2], al
    mov [r12+3], al
    AVG3 eax, rsp+4, rsp+5, rsp+6
    mov [r15+2], al
    mov [r13+3], al
    AVG3 eax, rsp+5, rsp+6, rsp+7
    mov [r14+3], al
    AVG3 eax, rsp+6, rsp+7, rsp+8
    mov [r15+3], al
    jmp .done

.b_hd:
    AVG2 eax, rsp+24, rsp+25
    mov [r15+0], al
    AVG3 eax, rsp+24, rsp+25, rsp+26
    mov [r15+1], al
    AVG2 eax, rsp+25, rsp+26
    mov [r14+0], al
    mov [r15+2], al
    AVG3 eax, rsp+25, rsp+26, rsp+27
    mov [r14+1], al
    mov [r15+3], al
    AVG2 eax, rsp+26, rsp+27
    mov [r14+2], al
    mov [r13+0], al
    AVG3 eax, rsp+26, rsp+27, rsp+28
    mov [r14+3], al
    mov [r13+1], al
    AVG2 eax, rsp+27, rsp+28
    mov [r13+2], al
    mov [r12+0], al
    AVG3 eax, rsp+27, rsp+28, rsp+29
    mov [r13+3], al
    mov [r12+1], al
    AVG3 eax, rsp+28, rsp+29, rsp+30
    mov [r12+2], al
    AVG3 eax, rsp+29, rsp+30, rsp+31
    mov [r12+3], al
    jmp .done

.b_hu:
    AVG2 eax, rsp+17, rsp+18
    mov [r12+0], al
    AVG3 eax, rsp+17, rsp+18, rsp+19
    mov [r12+1], al
    AVG2 eax, rsp+18, rsp+19
    mov [r12+2], al
    mov [r13+0], al
    AVG3 eax, rsp+18, rsp+19, rsp+20
    mov [r12+3], al
    mov [r13+1], al
    AVG2 eax, rsp+19, rsp+20
    mov [r13+2], al
    mov [r14+0], al
    AVG3 eax, rsp+19, rsp+20, rsp+20
    mov [r13+3], al
    mov [r14+1], al
    mov al, [rsp + 20]          ; L[3]
    mov [r14+2], al
    mov [r14+3], al
    mov [r15+0], al
    mov [r15+1], al
    mov [r15+2], al
    mov [r15+3], al

.done:
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Simple Deblocking Loop Filter (RFC 6386 Section 15.2)
; vp8_simple_filter_edge(rdi=ptr, esi=step, edx=limit)
; Filters 4 pixels: p1=ptr[-2*step], p0=ptr[-step], q0=ptr[0], q1=ptr[step]
; ============================================================================
vp8_simple_filter_edge:
    movsxd rsi, esi
    mov r8, rdi
    sub r8, rsi                 ; &p0
    mov r9, r8
    sub r9, rsi                 ; &p1
    lea r10, [rdi + rsi]        ; &q1

    movzx eax, byte [r8]        ; p0
    movzx ecx, byte [rdi]       ; q0
    mov r11d, eax
    sub r11d, ecx
    jns .abs0
    neg r11d
.abs0:
    shl r11d, 1                 ; 2 * |p0 - q0|

    push rax
    push rcx
    movzx eax, byte [r9]        ; p1
    movzx ecx, byte [r10]       ; q1
    sub eax, ecx
    jns .abs1
    neg eax
.abs1:
    shr eax, 1                  ; |p1 - q1| >> 1
    add r11d, eax
    pop rcx
    pop rax
    cmp r11d, edx               ; <= limit?
    jg .ret

    ; f = clamp_s8(3*(q0 - p0) + clamp_s8(p1 - q1))
    movzx r11d, byte [r9]       ; p1
    movzx edx, byte [r10]       ; q1
    sub r11d, edx
    cmp r11d, -128
    jge .c1_hi
    mov r11d, -128
.c1_hi:
    cmp r11d, 127
    jle .c1_ok
    mov r11d, 127
.c1_ok:
    mov edx, ecx
    sub edx, eax                ; q0 - p0
    imul edx, 3
    add edx, r11d
    cmp edx, -128
    jge .f_hi
    mov edx, -128
.f_hi:
    cmp edx, 127
    jle .f_ok
    mov edx, 127
.f_ok:
    ; f1 = clamp_s8(f + 4) >> 3, f2 = clamp_s8(f + 3) >> 3
    lea r11d, [edx + 4]
    cmp r11d, 127
    jle .f1_ok
    mov r11d, 127
.f1_ok:
    sar r11d, 3                 ; f1
    lea edx, [edx + 3]
    cmp edx, 127
    jle .f2_ok
    mov edx, 127
.f2_ok:
    sar edx, 3                  ; f2

    ; p0' = clamp255(p0 + f2), q0' = clamp255(q0 - f1)
    add eax, edx
    test eax, eax
    jns .p0_hi
    xor eax, eax
.p0_hi:
    cmp eax, 255
    jle .p0_st
    mov eax, 255
.p0_st:
    mov [r8], al

    sub ecx, r11d
    test ecx, ecx
    jns .q0_hi
    xor ecx, ecx
.q0_hi:
    cmp ecx, 255
    jle .q0_st
    mov ecx, 255
.q0_st:
    mov [rdi], cl
.ret:
    ret

; vp8_loop_filter(rdi=ctx)
vp8_loop_filter:
    mov eax, [rdi + VP8_LF_LEVEL]
    test eax, eax
    jle .ret_now
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 24                 ; [rsp]=blimit, [rsp+4]=mb_y, [rsp+8]=mb_x
    mov rbx, rdi

    ; blimit = 2*lvl + 4 (RFC 6386 Section 15.2 simple MB boundary threshold)
    lea eax, [eax*2 + 4]
    mov [rsp + 0], eax

    mov dword [rsp + 4], 0      ; mb_y = 0
.row_loop:
    mov eax, [rsp + 4]
    cmp eax, [rbx + VP8_MB_ROWS]
    jae .done
    mov dword [rsp + 8], 0      ; mb_x = 0
.col_loop:
    mov eax, [rsp + 8]
    cmp eax, [rbx + VP8_MB_COLS]
    jae .row_next

    ; Compute Y MB base = y_pix + mb_y*16*y_stride + mb_x*16
    mov eax, [rsp + 4]
    shl eax, 4
    imul rax, [rbx + VP8_Y_STRIDE] ; note: zero-ext 32-bit
    ; Safer 32-bit stride mul:
    mov r12d, [rbx + VP8_Y_STRIDE]
    mov eax, [rsp + 4]
    shl eax, 4
    imul rax, r12
    mov ecx, [rsp + 8]
    shl ecx, 4
    add rax, rcx
    add rax, [rbx + VP8_Y_PIX]
    mov r13, rax                ; y_mb_ptr

    ; Left vertical MB edge (if mb_x > 0)
    cmp dword [rsp + 8], 0
    je .chk_top
    mov r14, r13
    xor r15d, r15d
.ve_loop:
    cmp r15d, 16
    jae .chk_top
    mov rdi, r14
    mov esi, 1
    mov edx, [rsp + 0]
    call vp8_simple_filter_edge
    add r14, r12
    inc r15d
    jmp .ve_loop

.chk_top:
    ; Top horizontal MB edge (if mb_y > 0)
    cmp dword [rsp + 4], 0
    je .col_next
    xor r15d, r15d
.he_loop:
    cmp r15d, 16
    jae .col_next
    lea rdi, [r13 + r15]
    mov esi, r12d
    mov edx, [rsp + 0]
    call vp8_simple_filter_edge
    inc r15d
    jmp .he_loop

.col_next:
    inc dword [rsp + 8]
    jmp .col_loop
.row_next:
    inc dword [rsp + 4]
    jmp .row_loop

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
; SSE2 YUV420 -> 32-bit BGRA Conversion
; vp8_yuv420_to_bgra(rdi=ctx, rsi=dst_bgra)
; Processes 4 pixels at a time with SSE2 (BT.601 studio swing) + scalar tail.
; ============================================================================
vp8_yuv420_to_bgra:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 40                 ; [rsp]=y_row, [rsp+8]=width, [rsp+12]=height
                                ; [rsp+16]=y_stride, [rsp+20]=uv_stride

    mov rbx, rdi                ; ctx
    mov r12, rsi                ; dst_bgra
    mov eax, [rbx + VP8_WIDTH]
    mov [rsp + 8], eax
    mov eax, [rbx + VP8_HEIGHT]
    mov [rsp + 12], eax
    mov eax, [rbx + VP8_Y_STRIDE]
    mov [rsp + 16], eax
    mov eax, [rbx + VP8_UV_STRIDE]
    mov [rsp + 20], eax

    ; Load SSE2 constants into xmm8..xmm15
    movdqa xmm8,  [rel yuv_c16]
    movdqa xmm9,  [rel yuv_c128]
    movdqa xmm10, [rel yuv_c75]
    movdqa xmm11, [rel yuv_c102]
    movdqa xmm12, [rel yuv_c_m25]
    movdqa xmm13, [rel yuv_c_m52]
    movdqa xmm14, [rel yuv_c129]
    movdqa xmm15, [rel yuv_alpha_ff]

    xor r13d, r13d              ; y = 0
.row_loop:
    cmp r13d, [rsp + 12]
    jae .done

    ; y_ptr = y_pix + y * y_stride
    mov eax, [rsp + 16]
    imul rax, r13
    add rax, [rbx + VP8_Y_PIX]
    mov r14, rax                ; y_ptr

    ; uv_off = (y >> 1) * uv_stride
    mov eax, r13d
    shr eax, 1
    mov ecx, [rsp + 20]
    imul rax, rcx
    mov r15, [rbx + VP8_U_PIX]
    add r15, rax                ; u_ptr
    mov r8,  [rbx + VP8_V_PIX]
    add r8,  rax                ; v_ptr

    xor ecx, ecx                ; x = 0
    mov r9d, [rsp + 8]          ; width

    ; SSE2 4-pixel loop
.sse_loop:
    lea eax, [ecx + 4]
    cmp eax, r9d
    ja .scalar_loop

    ; Load 4 Y bytes -> unpack to 4 int16 in low 64 bits of xmm0
    movd xmm0, [r14 + rcx]
    pxor xmm7, xmm7
    punpcklbw xmm0, xmm7        ; [Y0, Y1, Y2, Y3, 0, 0, 0, 0]
    psubw xmm0, xmm8            ; C = Y - 16
    pmullw xmm0, xmm10          ; 75*C
    paddsw xmm0, [rel yuv_c32]  ; 75*C + 32

    ; Load 2 U bytes (for 4 pixels: U0, U0, U1, U1) -> 4 int16 in xmm1
    mov edx, ecx
    shr edx, 1
    movzx eax, word [r15 + rdx]
    movd xmm1, eax
    punpcklbw xmm1, xmm1        ; [U0, U0, U1, U1, ...]
    punpcklbw xmm1, xmm7        ; int16[U0, U0, U1, U1, ...]
    psubw xmm1, xmm9            ; D = U - 128

    ; Load 2 V bytes (V0, V0, V1, V1) -> 4 int16 in xmm2
    movzx eax, word [r8 + rdx]
    movd xmm2, eax
    punpcklbw xmm2, xmm2
    punpcklbw xmm2, xmm7
    psubw xmm2, xmm9            ; E = V - 128

    ; R = clamp((75*C + 102*E + 32) >> 6)
    movdqa xmm3, xmm2
    pmullw xmm3, xmm11          ; 102*E
    paddsw xmm3, xmm0
    psraw xmm3, 6
    packuswb xmm3, xmm7         ; R0..R3 in low 32 bits

    ; G = clamp((75*C - 25*D - 52*E + 32) >> 6)
    movdqa xmm4, xmm1
    pmullw xmm4, xmm12          ; -25*D
    movdqa xmm5, xmm2
    pmullw xmm5, xmm13          ; -52*E
    paddsw xmm4, xmm5
    paddsw xmm4, xmm0
    psraw xmm4, 6
    packuswb xmm4, xmm7         ; G0..G3 in low 32 bits

    ; B = clamp((75*C + 129*D + 32) >> 6)
    movdqa xmm5, xmm1
    pmullw xmm5, xmm14          ; 129*D
    paddsw xmm5, xmm0
    psraw xmm5, 6
    packuswb xmm5, xmm7         ; B0..B3 in low 32 bits

    ; Interleave BGRA: [B0,G0,B1,G1,...] and [R0,0,R1,0,...] -> [B,G,R,FF]
    punpcklbw xmm5, xmm4        ; [B0,G0, B1,G1, B2,G2, B3,G3, ...]
    punpcklbw xmm3, xmm7        ; [R0,00, R1,00, R2,00, R3,00, ...]
    punpcklwd xmm5, xmm3        ; [B0,G0,R0,00, B1,G1,R1,00, ...]
    por xmm5, xmm15             ; set alpha = 0xFF
    movdqu [r12 + rcx*4], xmm5

    add ecx, 4
    jmp .sse_loop

.scalar_loop:
    cmp ecx, r9d
    jae .row_next
    movzx eax, byte [r14 + rcx]
    sub eax, 16
    imul eax, 298
    add eax, 128                ; base = 298*C + 128
    mov edx, ecx
    shr edx, 1
    movzx r10d, byte [r15 + rdx]
    sub r10d, 128               ; D
    movzx r11d, byte [r8 + rdx]
    sub r11d, 128               ; E

    ; R
    imul edx, r11d, 409
    add edx, eax
    sar edx, 8
    test edx, edx
    jns .sr_hi
    xor edx, edx
.sr_hi:
    cmp edx, 255
    jle .sr_ok
    mov edx, 255
.sr_ok:
    shl edx, 16
    or edx, 0xFF000000
    push rdx

    ; G
    imul edx, r10d, -100
    imul r11d, -208
    add edx, r11d
    add edx, eax
    sar edx, 8
    test edx, edx
    jns .sg_hi
    xor edx, edx
.sg_hi:
    cmp edx, 255
    jle .sg_ok
    mov edx, 255
.sg_ok:
    shl edx, 8
    pop r11
    or r11d, edx

    ; B
    imul edx, r10d, 516
    add edx, eax
    sar edx, 8
    test edx, edx
    jns .sb_hi
    xor edx, edx
.sb_hi:
    cmp edx, 255
    jle .sb_ok
    mov edx, 255
.sb_ok:
    or r11d, edx
    mov [r12 + rcx*4], r11d

    inc ecx
    jmp .scalar_loop

.row_next:
    mov eax, r9d
    shl eax, 2
    add r12, rax
    inc r13d
    jmp .row_loop

.done:
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: clamp_qidx(eax=idx) -> eax (0..127)
; ============================================================================
vp8_clamp_qidx:
    test eax, eax
    jns .hi
    xor eax, eax
    ret
.hi:
    cmp eax, 127
    jle .ok
    mov eax, 127
.ok:
    ret

; ============================================================================
; Core RFC 6386 VP8 Keyframe Decoder
; vp8_decode_frame(rdi=frame_ptr, rsi=frame_len, rdx=img_asset_ptr) -> rax (0 ok, -1 err)
; Allocates BGRA buffer into img_asset_ptr (or reuses pre-allocated IMG_PIXELS
; if IMG_VALID == 2 and dims match, used internally by webm_decode!).
; ============================================================================
vp8_decode_frame:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 120                ; 6 pushes + ret + 120 = 176 (16-byte aligned!)

    ; Locals:
    ; [rsp + 0]  = frame_ptr
    ; [rsp + 8]  = frame_len
    ; [rsp + 16] = img_asset_ptr
    ; [rsp + 24] = first_part_size (qword)
    ; [rsp + 32] = y_ac_qi (d), [rsp+36]=y_dc_d, [rsp+40]=y2_dc_d, [rsp+44]=y2_ac_d
    ; [rsp + 48] = uv_dc_d (d), [rsp+52]=uv_ac_d
    ; [rsp + 56] = mb_y (d), [rsp + 60] = mb_x (d)
    ; [rsp + 64] = cur_bd (qword)
    ; [rsp + 72] = cur_dq_ptr (qword)
    ; [rsp + 80] = out_pixels (qword)
    ; [rsp + 88] = out_alloc_size (qword)
    ; [rsp + 96] = y_mb_ptr (qword)
    ; [rsp + 104]= u_mb_ptr (qword)
    ; [rsp + 112]= v_mb_ptr (qword)

    mov [rsp + 0], rdi
    mov [rsp + 8], rsi
    mov [rsp + 16], rdx
    xor ebx, ebx                ; ctx = 0
    mov qword [rsp + 80], 0
    mov qword [rsp + 88], 0

    test rdi, rdi
    jz .fail
    test rdx, rdx
    jz .fail
    cmp rsi, 16
    jb .fail

    call vp8_ensure_tables

    ; 1. Uncompressed 3-byte frame tag
    movzx eax, byte [rdi + 0]
    movzx ecx, byte [rdi + 1]
    shl ecx, 8
    or eax, ecx
    movzx ecx, byte [rdi + 2]
    shl ecx, 16
    or eax, ecx

    test eax, 1                 ; frame_type == 0 (keyframe)?
    jnz .fail
    shr eax, 5                  ; first_part_size (19 bits)
    mov [rsp + 24], rax
    lea rcx, [rax + 10]
    cmp rcx, rsi
    ja .fail

    ; 2. Keyframe 3-byte start code 0x9D 0x01 0x2A
    cmp byte [rdi + 3], 0x9D
    jne .fail
    cmp byte [rdi + 4], 0x01
    jne .fail
    cmp byte [rdi + 5], 0x2A
    jne .fail

    ; 3. Dimensions (14-bit width & height)
    movzx r12d, word [rdi + 6]
    and r12d, 0x3FFF            ; width
    movzx r13d, word [rdi + 8]
    and r13d, 0x3FFF            ; height
    test r12d, r12d
    jz .fail
    test r13d, r13d
    jz .fail
    cmp r12d, VP8_MAX_DIM
    ja .fail
    cmp r13d, VP8_MAX_DIM
    ja .fail

    ; Allocate Vp8Dec context page (4096 B)
    mov rdi, VP8_CTX_SIZE
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov rbx, rax
    mov rdi, rbx
    mov esi, VP8_CTX_SIZE
    call mem_zero

    mov [rbx + VP8_WIDTH], r12d
    mov [rbx + VP8_HEIGHT], r13d
    lea eax, [r12d + 15]
    shr eax, 4
    mov [rbx + VP8_MB_COLS], eax
    lea ecx, [r13d + 15]
    shr ecx, 4
    mov [rbx + VP8_MB_ROWS], ecx

    ; Y stride = mb_cols*16 + 32, UV stride = mb_cols*8 + 16
    mov edx, eax
    shl edx, 4
    add edx, 32
    mov [rbx + VP8_Y_STRIDE], edx
    mov edx, eax
    shl edx, 3
    add edx, 16
    mov [rbx + VP8_UV_STRIDE], edx

    ; Initialize Partition 0 BoolDec
    lea rdi, [rbx + VP8_PART0]
    mov rsi, [rsp + 0]
    add rsi, 10
    mov rdx, [rsp + 24]
    call vp8_bool_init

    ; --- Partition 0 Keyframe Header (RFC 6386 Section 9) ---
    lea r12, [rbx + VP8_PART0]
    ; color_space (1b) + clamping_type (1b)
    mov rdi, r12
    mov esi, 2
    call vp8_read_lit

    ; Segmentation (Section 9.3)
    mov byte [rbx + VP8_SEG_PROBS + 0], 255
    mov byte [rbx + VP8_SEG_PROBS + 1], 255
    mov byte [rbx + VP8_SEG_PROBS + 2], 255
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    mov [rbx + VP8_SEG_ENABLED], eax
    test eax, eax
    jz .after_seg

    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    mov [rbx + VP8_SEG_UPDATE_MAP], eax
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    test eax, eax
    jz .seg_map_probs

    ; segment_feature_mode (0=delta, 1=abs)
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    mov [rbx + VP8_SEG_ABS], eax

    ; 4 quantizer feature values
    xor r13d, r13d
.sq_loop:
    cmp r13d, 4
    jae .slf_init
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    test eax, eax
    jz .sq_next
    mov rdi, r12
    mov esi, 7
    call vp8_read_signed
    mov [rbx + VP8_SEG_QUANT + r13*4], eax
.sq_next:
    inc r13d
    jmp .sq_loop

.slf_init:
    xor r13d, r13d
.slf_loop:
    cmp r13d, 4
    jae .seg_map_probs
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    test eax, eax
    jz .slf_next
    mov rdi, r12
    mov esi, 6
    call vp8_read_signed
    mov [rbx + VP8_SEG_LF + r13*4], eax
.slf_next:
    inc r13d
    jmp .slf_loop

.seg_map_probs:
    cmp dword [rbx + VP8_SEG_UPDATE_MAP], 0
    je .after_seg
    xor r13d, r13d
.smp_loop:
    cmp r13d, 3
    jae .after_seg
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    test eax, eax
    jz .smp_next
    mov rdi, r12
    mov esi, 8
    call vp8_read_lit
    mov [rbx + VP8_SEG_PROBS + r13], al
.smp_next:
    inc r13d
    jmp .smp_loop

.after_seg:
    ; Loop filter parameters (Section 9.4)
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    mov [rbx + VP8_FILTER_TYPE], eax
    mov rdi, r12
    mov esi, 6
    call vp8_read_lit
    mov [rbx + VP8_LF_LEVEL], eax
    mov rdi, r12
    mov esi, 3
    call vp8_read_lit
    mov [rbx + VP8_SHARPNESS], eax
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    mov [rbx + VP8_LF_DELTA_EN], eax
    test eax, eax
    jz .after_lf

    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    test eax, eax
    jz .after_lf
    xor r13d, r13d
.lfr_loop:
    cmp r13d, 4
    jae .lfm_init
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    test eax, eax
    jz .lfr_next
    mov rdi, r12
    mov esi, 6
    call vp8_read_signed
    mov [rbx + VP8_REF_LF_DELTA + r13*4], eax
.lfr_next:
    inc r13d
    jmp .lfr_loop
.lfm_init:
    xor r13d, r13d
.lfm_loop:
    cmp r13d, 4
    jae .after_lf
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    test eax, eax
    jz .lfm_next
    mov rdi, r12
    mov esi, 6
    call vp8_read_signed
    mov [rbx + VP8_MODE_LF_DELTA + r13*4], eax
.lfm_next:
    inc r13d
    jmp .lfm_loop

.after_lf:
    ; Token partitions (Section 9.5)
    mov rdi, r12
    mov esi, 2
    call vp8_read_lit
    mov ecx, eax
    mov eax, 1
    shl eax, cl
    mov [rbx + VP8_NUM_PARTS], eax

    ; Initialize token partition BoolDecs
    mov r14, [rsp + 0]
    add r14, 10
    add r14, [rsp + 24]         ; start of token partition area
    mov r15, [rsp + 0]
    add r15, [rsp + 8]          ; frame end
    mov r13d, [rbx + VP8_NUM_PARTS]
    lea r8d, [r13d - 1]
    imul r8d, 3                 ; size table bytes = (num_parts - 1) * 3
    lea r9, [r14 + r8]          ; data_cursor after size table
    cmp r9, r15
    ja .fail

    xor ecx, ecx                ; p = 0 .. num_parts-1
.init_parts:
    cmp ecx, r13d
    jae .parts_done
    mov eax, ecx
    shl eax, 5                  ; * BD_SIZE (32)
    lea rdi, [rbx + VP8_PARTS + rax]
    mov rsi, r9
    lea edx, [r13d - 1]
    cmp ecx, edx
    je .last_part
    ; Read 3-byte LE partition size from r14 + ecx*3
    imul eax, ecx, 3
    movzx edx, byte [r14 + rax]
    movzx r10d, byte [r14 + rax + 1]
    shl r10d, 8
    or edx, r10d
    movzx r10d, byte [r14 + rax + 2]
    shl r10d, 16
    or edx, r10d
    lea rax, [r9 + rdx]
    cmp rax, r15
    ja .fail
    push rcx
    push r9
    push rdx
    call vp8_bool_init
    pop rdx
    pop r9
    pop rcx
    add r9, rdx
    inc ecx
    jmp .init_parts
.last_part:
    mov rdx, r15
    sub rdx, r9
    push rcx
    call vp8_bool_init
    pop rcx
    inc ecx
    jmp .init_parts
.parts_done:

    ; Dequantization indices (Section 9.6)
    mov rdi, r12
    mov esi, 7
    call vp8_read_lit
    mov [rsp + 32], eax         ; y_ac_qi

    xor r13d, r13d              ; 5 optional 4-bit signed deltas at [rsp+36..52]
.dq_deltas:
    cmp r13d, 5
    jae .build_dquant
    mov dword [rsp + 36 + r13*4], 0
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    test eax, eax
    jz .dq_dnext
    mov rdi, r12
    mov esi, 4
    call vp8_read_signed
    mov [rsp + 36 + r13*4], eax
.dq_dnext:
    inc r13d
    jmp .dq_deltas

.build_dquant:
    ; Populate VP8_DQUANT[0..3] (6 dwords each: y1_dc, y1_ac, y2_dc, y2_ac, uv_dc, uv_ac)
    xor r13d, r13d              ; seg = 0..3
.seg_dq_loop:
    cmp r13d, 4
    jae .after_dq
    mov r14d, [rsp + 32]        ; base qi = y_ac_qi
    cmp dword [rbx + VP8_SEG_ENABLED], 0
    je .sdq_base_ok
    cmp dword [rbx + VP8_SEG_ABS], 0
    je .sdq_delta
    mov r14d, [rbx + VP8_SEG_QUANT + r13*4]
    jmp .sdq_base_ok
.sdq_delta:
    add r14d, [rbx + VP8_SEG_QUANT + r13*4]
.sdq_base_ok:
    imul r15d, r13d, 24
    lea r15, [rbx + VP8_DQUANT + r15]

    ; y1_dc = dc_qlookup[clamp(qi + y_dc_d)]
    mov eax, r14d
    add eax, [rsp + 36]
    call vp8_clamp_qidx
    lea rcx, [rel vp8_dc_qlookup]
    movzx eax, word [rcx + rax*2]
    mov [r15 + 0], eax

    ; y1_ac = ac_qlookup[clamp(qi)]
    mov eax, r14d
    call vp8_clamp_qidx
    lea rcx, [rel vp8_ac_qlookup]
    movzx eax, word [rcx + rax*2]
    mov [r15 + 4], eax

    ; y2_dc = dc_qlookup[clamp(qi + y2_dc_d)] * 2
    mov eax, r14d
    add eax, [rsp + 40]
    call vp8_clamp_qidx
    lea rcx, [rel vp8_dc_qlookup]
    movzx eax, word [rcx + rax*2]
    shl eax, 1
    mov [r15 + 8], eax

    ; y2_ac = max(8, (ac_qlookup[clamp(qi + y2_ac_d)] * 155) / 100)
    mov eax, r14d
    add eax, [rsp + 44]
    call vp8_clamp_qidx
    lea rcx, [rel vp8_ac_qlookup]
    movzx eax, word [rcx + rax*2]
    imul eax, 155
    xor edx, edx
    mov ecx, 100
    div ecx
    cmp eax, 8
    jge .y2ac_ok
    mov eax, 8
.y2ac_ok:
    mov [r15 + 12], eax

    ; uv_dc = min(132, dc_qlookup[clamp(qi + uv_dc_d)])
    mov eax, r14d
    add eax, [rsp + 48]
    call vp8_clamp_qidx
    lea rcx, [rel vp8_dc_qlookup]
    movzx eax, word [rcx + rax*2]
    cmp eax, 132
    jle .uvdc_ok
    mov eax, 132
.uvdc_ok:
    mov [r15 + 16], eax

    ; uv_ac = ac_qlookup[clamp(qi + uv_ac_d)]
    mov eax, r14d
    add eax, [rsp + 52]
    call vp8_clamp_qidx
    lea rcx, [rel vp8_ac_qlookup]
    movzx eax, word [rcx + rax*2]
    mov [r15 + 20], eax

    inc r13d
    jmp .seg_dq_loop

.after_dq:
    ; refresh_entropy_probs (1 bit)
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit

    ; Token probability updates (Section 13.4): copy defaults then update 1056 entries
    lea rdi, [rbx + VP8_COEFF_PROBS]
    lea rsi, [rel vp8_default_coeff_probs]
    mov edx, 1056
    call mem_copy

    xor r13d, r13d
    lea r14, [rel vp8_coeff_update_probs]
.prob_upd_loop:
    cmp r13d, 1056
    jae .prob_upd_done
    mov rdi, r12
    movzx esi, byte [r14 + r13]
    call vp8_read_bool
    test eax, eax
    jz .prob_upd_next
    mov rdi, r12
    mov esi, 8
    call vp8_read_lit
    mov [rbx + VP8_COEFF_PROBS + r13], al
.prob_upd_next:
    inc r13d
    jmp .prob_upd_loop
.prob_upd_done:

    ; mb_no_skip_coeff (Section 9.10)
    mov rdi, r12
    mov esi, 1
    call vp8_read_lit
    mov [rbx + VP8_MB_NO_SKIP], eax
    test eax, eax
    jz .alloc_planes
    mov rdi, r12
    mov esi, 8
    call vp8_read_lit
    mov [rbx + VP8_PROB_SKIP], eax

    ; ------------------------------------------------------------------------
    ; Allocate Padded Y, U, V Planes + Above-Row Context Buffers
    ; ------------------------------------------------------------------------
.alloc_planes:
    ; Y plane: (mb_rows*16 + 2) * y_stride
    mov eax, [rbx + VP8_MB_ROWS]
    shl eax, 4
    add eax, 2
    mov ecx, [rbx + VP8_Y_STRIDE]
    imul rax, rcx
    add rax, 4095
    and rax, ~4095
    mov [rbx + VP8_Y_ALLOC], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + VP8_Y_BASE], rax
    mov ecx, [rbx + VP8_Y_STRIDE]
    lea rdx, [rax + rcx + 16]
    mov [rbx + VP8_Y_PIX], rdx

    ; Pre-fill Y top border row (-1) with 127, left border col (-1) with 129
    mov rdi, rax
    mov esi, 127
    mov edx, ecx
    call mem_set
    mov eax, [rbx + VP8_MB_ROWS]
    shl eax, 4
    mov rdi, [rbx + VP8_Y_PIX]
    movsxd rcx, dword [rbx + VP8_Y_STRIDE]
.y_lborder:
    mov byte [rdi - 1], 129
    add rdi, rcx
    dec eax
    jnz .y_lborder

    ; U & V planes: (mb_rows*8 + 2) * uv_stride
    mov eax, [rbx + VP8_MB_ROWS]
    shl eax, 3
    add eax, 2
    mov ecx, [rbx + VP8_UV_STRIDE]
    imul rax, rcx
    add rax, 4095
    and rax, ~4095
    mov [rbx + VP8_U_ALLOC], rax
    mov [rbx + VP8_V_ALLOC], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + VP8_U_BASE], rax
    mov ecx, [rbx + VP8_UV_STRIDE]
    lea rdx, [rax + rcx + 8]
    mov [rbx + VP8_U_PIX], rdx
    mov rdi, rax
    mov esi, 127
    mov edx, ecx
    call mem_set
    mov eax, [rbx + VP8_MB_ROWS]
    shl eax, 3
    mov rdi, [rbx + VP8_U_PIX]
    movsxd rcx, dword [rbx + VP8_UV_STRIDE]
.u_lborder:
    mov byte [rdi - 1], 129
    add rdi, rcx
    dec eax
    jnz .u_lborder

    mov rdi, [rbx + VP8_V_ALLOC]
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + VP8_V_BASE], rax
    mov ecx, [rbx + VP8_UV_STRIDE]
    lea rdx, [rax + rcx + 8]
    mov [rbx + VP8_V_PIX], rdx
    mov rdi, rax
    mov esi, 127
    mov edx, ecx
    call mem_set
    mov eax, [rbx + VP8_MB_ROWS]
    shl eax, 3
    mov rdi, [rbx + VP8_V_PIX]
    movsxd rcx, dword [rbx + VP8_UV_STRIDE]
.v_lborder:
    mov byte [rdi - 1], 129
    add rdi, rcx
    dec eax
    jnz .v_lborder

    ; Above-row context arrays: 13 * mb_cols bytes (bmode*4, nzy*4, nzy2*1, nzu*2, nzv*2)
    mov eax, [rbx + VP8_MB_COLS]
    imul rax, 16
    add rax, 4095
    and rax, ~4095
    mov [rbx + VP8_ABOVE_ALLOC], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rbx + VP8_ABOVE_BASE], rax
    mov rdi, rax
    mov rsi, [rbx + VP8_ABOVE_ALLOC]
    call mem_zero

    mov rcx, [rbx + VP8_ABOVE_BASE]
    mov edx, [rbx + VP8_MB_COLS]
    mov [rbx + VP8_ABOVE_BMODE_OFF], rcx
    lea rcx, [rcx + rdx*4]
    mov [rbx + VP8_ABOVE_NZY_OFF], rcx
    lea rcx, [rcx + rdx*4]
    mov [rbx + VP8_ABOVE_NZY2_OFF], rcx
    lea rcx, [rcx + rdx]
    mov [rbx + VP8_ABOVE_NZU_OFF], rcx
    lea rcx, [rcx + rdx*2]
    mov [rbx + VP8_ABOVE_NZV_OFF], rcx

    ; ------------------------------------------------------------------------
    ; Main Macroblock Reconstruction Loop (mb_y = 0..mb_rows-1, mb_x = 0..mb_cols-1)
    ; ------------------------------------------------------------------------
    mov dword [rsp + 56], 0     ; mb_y = 0
.mb_row_loop:
    mov eax, [rsp + 56]
    cmp eax, [rbx + VP8_MB_ROWS]
    jae .decode_done

    ; Reset left-column contexts at start of every macroblock row
    mov dword [rbx + VP8_LEFT_BMODE], 0
    mov dword [rbx + VP8_LEFT_NZ_Y], 0
    mov dword [rbx + VP8_LEFT_NZ_Y2], 0
    mov dword [rbx + VP8_LEFT_NZ_U], 0
    mov dword [rbx + VP8_LEFT_NZ_V], 0

    ; Select token partition BoolDec for this row: part = mb_y & (num_parts - 1)
    mov ecx, [rbx + VP8_NUM_PARTS]
    dec ecx
    and eax, ecx
    shl eax, 5                  ; * BD_SIZE (32)
    lea rax, [rbx + VP8_PARTS + rax]
    mov [rsp + 64], rax         ; cur_bd

    mov dword [rsp + 60], 0     ; mb_x = 0
.mb_col_loop:
    mov eax, [rsp + 60]
    cmp eax, [rbx + VP8_MB_COLS]
    jae .mb_row_next

    ; Compute y_mb_ptr, u_mb_ptr, v_mb_ptr
    mov ecx, [rbx + VP8_Y_STRIDE]
    mov eax, [rsp + 56]
    shl eax, 4
    imul rax, rcx
    mov edx, [rsp + 60]
    shl edx, 4
    add rax, rdx
    add rax, [rbx + VP8_Y_PIX]
    mov [rsp + 96], rax         ; y_mb_ptr

    ; Save MB top-right 4 pixels for B_PRED right-edge subblocks (3, 7, 11, 15)
    mov r8, rax
    sub r8, rcx                 ; above row of MB
    cmp dword [rsp + 56], 0
    je .tr_toprow
    mov edx, [rsp + 60]
    inc edx
    cmp edx, [rbx + VP8_MB_COLS]
    jae .tr_rightmost
    mov eax, [r8 + 16]
    mov [rbx + VP8_MB_TOPRIGHT], eax
    jmp .tr_done
.tr_toprow:
    mov dword [rbx + VP8_MB_TOPRIGHT], 0x7F7F7F7F
    jmp .tr_done
.tr_rightmost:
    movzx eax, byte [r8 + 15]
    imul eax, 0x01010101
    mov [rbx + VP8_MB_TOPRIGHT], eax
.tr_done:

    mov ecx, [rbx + VP8_UV_STRIDE]
    mov eax, [rsp + 56]
    shl eax, 3
    imul rax, rcx
    mov edx, [rsp + 60]
    shl edx, 3
    add rax, rdx
    mov r8, rax
    add r8, [rbx + VP8_U_PIX]
    mov [rsp + 104], r8         ; u_mb_ptr
    add rax, [rbx + VP8_V_PIX]
    mov [rsp + 112], rax        ; v_mb_ptr

    ; --- Decode MB Header from Partition 0 ---
    lea r12, [rbx + VP8_PART0]
    mov dword [rbx + VP8_CUR_SEG], 0
    cmp dword [rbx + VP8_SEG_ENABLED], 0
    je .mb_chk_skip
    cmp dword [rbx + VP8_SEG_UPDATE_MAP], 0
    je .mb_chk_skip
    mov rdi, r12
    lea rsi, [rel vp8_segment_tree]
    lea rdx, [rbx + VP8_SEG_PROBS]
    call vp8_read_tree
    mov [rbx + VP8_CUR_SEG], eax

.mb_chk_skip:
    imul eax, [rbx + VP8_CUR_SEG], 24
    lea rax, [rbx + VP8_DQUANT + rax]
    mov [rsp + 72], rax         ; cur_dq_ptr

    mov dword [rbx + VP8_CUR_SKIP], 0
    cmp dword [rbx + VP8_MB_NO_SKIP], 0
    je .mb_ymode
    mov rdi, r12
    mov esi, [rbx + VP8_PROB_SKIP]
    call vp8_read_bool
    mov [rbx + VP8_CUR_SKIP], eax

.mb_ymode:
    mov rdi, r12
    lea rsi, [rel vp8_kf_ymode_tree]
    lea rdx, [rel vp8_kf_ymode_probs]
    call vp8_read_tree
    mov [rbx + VP8_CUR_YMODE], eax

    cmp eax, B_PRED
    jne .mb_non_bpred

    ; Read 16 4x4 B_PRED modes using above & left bmode contexts
    xor r13d, r13d              ; by = 0..3
.bm_y:
    cmp r13d, 4
    jae .mb_uvmode
    xor r14d, r14d              ; bx = 0..3
.bm_x:
    cmp r14d, 4
    jae .bm_yn
    mov r8, [rbx + VP8_ABOVE_BMODE_OFF]
    mov eax, [rsp + 60]
    shl eax, 2
    add eax, r14d
    movzx r9d, byte [r8 + rax]          ; above_mode (0..9)
    movzx r10d, byte [rbx + VP8_LEFT_BMODE + r13] ; left_mode (0..9)
    imul r9d, 90
    imul r10d, 9
    add r9d, r10d
    lea rdx, [rel vp8_kf_bmode_probs]
    add rdx, r9
    mov rdi, r12
    lea rsi, [rel vp8_bmode_tree]
    call vp8_read_tree
    ; Store bmode & update above/left contexts
    mov ecx, r13d
    shl ecx, 2
    add ecx, r14d
    mov [rbx + VP8_BMODES + rcx], al
    mov r8, [rbx + VP8_ABOVE_BMODE_OFF]
    mov ecx, [rsp + 60]
    shl ecx, 2
    add ecx, r14d
    mov [r8 + rcx], al
    mov [rbx + VP8_LEFT_BMODE + r13], al
    inc r14d
    jmp .bm_x
.bm_yn:
    inc r13d
    jmp .bm_y

.mb_non_bpred:
    ; Map y_mode -> B_*_PRED for above/left bmode context
    lea rcx, [rel vp8_ymode_to_bmode]
    movzx eax, byte [rcx + rax]
    imul eax, 0x01010101
    mov r8, [rbx + VP8_ABOVE_BMODE_OFF]
    mov ecx, [rsp + 60]
    shl ecx, 2
    mov [r8 + rcx], eax
    mov [rbx + VP8_LEFT_BMODE], eax

.mb_uvmode:
    mov rdi, r12
    lea rsi, [rel vp8_uv_mode_tree]
    lea rdx, [rel vp8_kf_uv_mode_probs]
    call vp8_read_tree
    mov [rbx + VP8_CUR_UVMODE], eax

    ; --- Reconstruct Luma (Y) ---
    cmp dword [rbx + VP8_CUR_YMODE], B_PRED
    je .recon_y_bpred

    ; 16x16 Luma Intra Prediction
    mov rdi, [rsp + 96]
    mov esi, [rbx + VP8_Y_STRIDE]
    mov edx, [rbx + VP8_CUR_YMODE]
    mov ecx, [rsp + 60]
    mov r8d, [rsp + 56]
    mov r9d, 16
    call vp8_pred_nxn

    cmp dword [rbx + VP8_CUR_SKIP], 0
    jne .skip_y_16x16

    ; Decode Y2 block (plane 1, first_coeff=0) -> IWHT -> 16 DC values
    mov r8, [rbx + VP8_ABOVE_NZY2_OFF]
    mov eax, [rsp + 60]
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VP8_LEFT_NZ_Y2]
    add r8d, ecx                ; init_ctx (0..2)
    mov r15, [rsp + 72]         ; cur_dq_ptr
    lea rax, [rbx + VP8_BLK_COEFFS]
    push rax                    ; out_i32_16
    mov eax, [r15 + 12]         ; y2_ac
    push rax
    mov rdi, rbx
    mov rsi, [rsp + 64 + 16]    ; cur_bd
    mov edx, 1                  ; plane = 1 (Y2)
    xor ecx, ecx                ; first_coeff = 0
    mov r9d, [r15 + 8]          ; y2_dc
    call vp8_decode_block
    add rsp, 16
    mov r8, [rbx + VP8_ABOVE_NZY2_OFF]
    mov ecx, [rsp + 60]
    mov [r8 + rcx], al
    mov [rbx + VP8_LEFT_NZ_Y2], al

    test eax, eax
    jz .y2_zero
    lea rdi, [rbx + VP8_BLK_COEFFS]
    lea rsi, [rbx + VP8_Y2_COEFFS]
    call vp8_iwht4x4
    jmp .y1_after_y2
.y2_zero:
    lea rdi, [rbx + VP8_Y2_COEFFS]
    mov esi, 64
    call mem_zero

.y1_after_y2:
    ; Decode 16 Y1 subblocks (plane 0, first_coeff=1, DC from Y2_COEFFS)
    xor r13d, r13d              ; by = 0..3
.y1_row:
    cmp r13d, 4
    jae .recon_uv
    xor r14d, r14d              ; bx = 0..3
.y1_col:
    cmp r14d, 4
    jae .y1_rn
    mov r8, [rbx + VP8_ABOVE_NZY_OFF]
    mov eax, [rsp + 60]
    shl eax, 2
    add eax, r14d
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VP8_LEFT_NZ_Y + r13]
    add r8d, ecx
    mov r15, [rsp + 72]
    lea rax, [rbx + VP8_BLK_COEFFS]
    push rax
    mov eax, [r15 + 4]          ; y1_ac
    push rax
    mov rdi, rbx
    mov rsi, [rsp + 64 + 16]    ; cur_bd
    xor edx, edx                ; plane = 0 (Y after Y2)
    mov ecx, 1                  ; first_coeff = 1
    mov r9d, [r15 + 0]          ; y1_dc (unused for i>=1)
    call vp8_decode_block
    add rsp, 16

    mov r8, [rbx + VP8_ABOVE_NZY_OFF]
    mov ecx, [rsp + 60]
    shl ecx, 2
    add ecx, r14d
    mov [r8 + rcx], al
    mov [rbx + VP8_LEFT_NZ_Y + r13], al

    ; Insert DC from Y2_COEFFS[by*4 + bx]
    mov ecx, r13d
    shl ecx, 2
    add ecx, r14d
    mov edx, [rbx + VP8_Y2_COEFFS + rcx*4]
    mov [rbx + VP8_BLK_COEFFS], edx
    or eax, edx
    jz .y1_cn                   ; all 16 coeffs are 0 -> skip IDCT!

    ; Compute subblock dst ptr = y_mb_ptr + by*4*y_stride + bx*4
    mov ecx, [rbx + VP8_Y_STRIDE]
    mov eax, r13d
    shl eax, 2
    imul rax, rcx
    lea rsi, [rax + r14*4]
    add rsi, [rsp + 96]
    lea rdi, [rbx + VP8_BLK_COEFFS]
    mov edx, ecx
    call vp8_idct4x4_add
.y1_cn:
    inc r14d
    jmp .y1_col
.y1_rn:
    inc r13d
    jmp .y1_row

.skip_y_16x16:
    ; Zero Y and Y2 nz contexts (skip_coeff == 1)
    mov r8, [rbx + VP8_ABOVE_NZY2_OFF]
    mov ecx, [rsp + 60]
    mov byte [r8 + rcx], 0
    mov byte [rbx + VP8_LEFT_NZ_Y2], 0
    mov r8, [rbx + VP8_ABOVE_NZY_OFF]
    shl ecx, 2
    mov dword [r8 + rcx], 0
    mov dword [rbx + VP8_LEFT_NZ_Y], 0
    jmp .recon_uv

    ; --- 4x4 B_PRED Reconstruction (predict -> decode -> idct_add per subblock!) ---
.recon_y_bpred:
    xor r13d, r13d              ; by = 0..3
.bp_row:
    cmp r13d, 4
    jae .recon_uv
    xor r14d, r14d              ; bx = 0..3
.bp_col:
    cmp r14d, 4
    jae .bp_rn

    ; Subblock dst = y_mb_ptr + by*4*y_stride + bx*4
    mov ecx, [rbx + VP8_Y_STRIDE]
    mov eax, r13d
    shl eax, 2
    imul rax, rcx
    lea rdi, [rax + r14*4]
    add rdi, [rsp + 96]
    push rdi                    ; save subblock dst

    mov eax, r13d
    shl eax, 2
    add eax, r14d
    movzx edx, byte [rbx + VP8_BMODES + rax]
    mov esi, ecx
    lea rcx, [rbx + VP8_MB_TOPRIGHT]
    mov r8d, r14d
    call vp8_pred_4x4

    pop rsi                     ; subblock dst
    cmp dword [rbx + VP8_CUR_SKIP], 0
    jne .bp_skip_blk

    push rsi
    mov r8, [rbx + VP8_ABOVE_NZY_OFF]
    mov eax, [rsp + 60 + 8]
    shl eax, 2
    add eax, r14d
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VP8_LEFT_NZ_Y + r13]
    add r8d, ecx
    mov r15, [rsp + 72 + 8]
    lea rax, [rbx + VP8_BLK_COEFFS]
    push rax
    mov eax, [r15 + 4]          ; y1_ac
    push rax
    mov rdi, rbx
    mov rsi, [rsp + 64 + 24]    ; cur_bd
    mov edx, 3                  ; plane = 3 (Y without Y2)
    xor ecx, ecx                ; first_coeff = 0
    mov r9d, [r15 + 0]          ; y1_dc
    call vp8_decode_block
    add rsp, 16
    pop rsi                     ; subblock dst

    mov r8, [rbx + VP8_ABOVE_NZY_OFF]
    mov ecx, [rsp + 60]
    shl ecx, 2
    add ecx, r14d
    mov [r8 + rcx], al
    mov [rbx + VP8_LEFT_NZ_Y + r13], al

    test eax, eax
    jz .bp_cn
    lea rdi, [rbx + VP8_BLK_COEFFS]
    mov edx, [rbx + VP8_Y_STRIDE]
    call vp8_idct4x4_add
    jmp .bp_cn

.bp_skip_blk:
    mov r8, [rbx + VP8_ABOVE_NZY_OFF]
    mov ecx, [rsp + 60]
    shl ecx, 2
    add ecx, r14d
    mov byte [r8 + rcx], 0
    mov byte [rbx + VP8_LEFT_NZ_Y + r13], 0
.bp_cn:
    inc r14d
    jmp .bp_col
.bp_rn:
    inc r13d
    jmp .bp_row

    ; --- Reconstruct Chroma (U & V, 8x8 each) ---
.recon_uv:
    ; Predict U 8x8
    mov rdi, [rsp + 104]
    mov esi, [rbx + VP8_UV_STRIDE]
    mov edx, [rbx + VP8_CUR_UVMODE]
    mov ecx, [rsp + 60]
    mov r8d, [rsp + 56]
    mov r9d, 8
    call vp8_pred_nxn

    ; Predict V 8x8
    mov rdi, [rsp + 112]
    mov esi, [rbx + VP8_UV_STRIDE]
    mov edx, [rbx + VP8_CUR_UVMODE]
    mov ecx, [rsp + 60]
    mov r8d, [rsp + 56]
    mov r9d, 8
    call vp8_pred_nxn

    cmp dword [rbx + VP8_CUR_SKIP], 0
    jne .skip_uv

    ; Decode 4 U subblocks (plane 2, first_coeff=0)
    xor r13d, r13d              ; by = 0..1
.u_row:
    cmp r13d, 2
    jae .v_start
    xor r14d, r14d              ; bx = 0..1
.u_col:
    cmp r14d, 2
    jae .u_rn
    mov r8, [rbx + VP8_ABOVE_NZU_OFF]
    mov eax, [rsp + 60]
    shl eax, 1
    add eax, r14d
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VP8_LEFT_NZ_U + r13]
    add r8d, ecx
    mov r15, [rsp + 72]
    lea rax, [rbx + VP8_BLK_COEFFS]
    push rax
    mov eax, [r15 + 20]         ; uv_ac
    push rax
    mov rdi, rbx
    mov rsi, [rsp + 64 + 16]    ; cur_bd
    mov edx, 2                  ; plane = 2 (chroma)
    xor ecx, ecx                ; first_coeff = 0
    mov r9d, [r15 + 16]         ; uv_dc
    call vp8_decode_block
    add rsp, 16

    mov r8, [rbx + VP8_ABOVE_NZU_OFF]
    mov ecx, [rsp + 60]
    shl ecx, 1
    add ecx, r14d
    mov [r8 + rcx], al
    mov [rbx + VP8_LEFT_NZ_U + r13], al

    test eax, eax
    jz .u_cn
    mov ecx, [rbx + VP8_UV_STRIDE]
    mov eax, r13d
    shl eax, 2
    imul rax, rcx
    lea rsi, [rax + r14*4]
    add rsi, [rsp + 104]
    lea rdi, [rbx + VP8_BLK_COEFFS]
    mov edx, ecx
    call vp8_idct4x4_add
.u_cn:
    inc r14d
    jmp .u_col
.u_rn:
    inc r13d
    jmp .u_row

.v_start:
    xor r13d, r13d
.v_row:
    cmp r13d, 2
    jae .mb_col_next
    xor r14d, r14d
.v_col:
    cmp r14d, 2
    jae .v_rn
    mov r8, [rbx + VP8_ABOVE_NZV_OFF]
    mov eax, [rsp + 60]
    shl eax, 1
    add eax, r14d
    movzx r8d, byte [r8 + rax]
    movzx ecx, byte [rbx + VP8_LEFT_NZ_V + r13]
    add r8d, ecx
    mov r15, [rsp + 72]
    lea rax, [rbx + VP8_BLK_COEFFS]
    push rax
    mov eax, [r15 + 20]         ; uv_ac
    push rax
    mov rdi, rbx
    mov rsi, [rsp + 64 + 16]    ; cur_bd
    mov edx, 2                  ; plane = 2 (chroma)
    xor ecx, ecx                ; first_coeff = 0
    mov r9d, [r15 + 16]         ; uv_dc
    call vp8_decode_block
    add rsp, 16

    mov r8, [rbx + VP8_ABOVE_NZV_OFF]
    mov ecx, [rsp + 60]
    shl ecx, 1
    add ecx, r14d
    mov [r8 + rcx], al
    mov [rbx + VP8_LEFT_NZ_V + r13], al

    test eax, eax
    jz .v_cn
    mov ecx, [rbx + VP8_UV_STRIDE]
    mov eax, r13d
    shl eax, 2
    imul rax, rcx
    lea rsi, [rax + r14*4]
    add rsi, [rsp + 112]
    lea rdi, [rbx + VP8_BLK_COEFFS]
    mov edx, ecx
    call vp8_idct4x4_add
.v_cn:
    inc r14d
    jmp .v_col
.v_rn:
    inc r13d
    jmp .v_row

.skip_uv:
    mov ecx, [rsp + 60]
    shl ecx, 1
    mov r8, [rbx + VP8_ABOVE_NZU_OFF]
    mov word [r8 + rcx], 0
    mov word [rbx + VP8_LEFT_NZ_U], 0
    mov r8, [rbx + VP8_ABOVE_NZV_OFF]
    mov word [r8 + rcx], 0
    mov word [rbx + VP8_LEFT_NZ_V], 0

.mb_col_next:
    inc dword [rsp + 60]
    jmp .mb_col_loop
.mb_row_next:
    inc dword [rsp + 56]
    jmp .mb_row_loop

    ; ------------------------------------------------------------------------
    ; Loop Filter + YUV420 -> BGRA Output into img_asset_ptr
    ; ------------------------------------------------------------------------
.decode_done:
    mov rdi, rbx
    call vp8_loop_filter

    mov r12, [rsp + 16]         ; img_asset_ptr
    mov eax, [rbx + VP8_WIDTH]
    mov ecx, [rbx + VP8_HEIGHT]
    imul rax, rcx
    shl rax, 2                  ; width * height * 4
    add rax, 4095
    and rax, ~4095
    mov [rsp + 88], rax

    ; Check if caller provided a pre-allocated buffer (IMG_VALID == 2)
    cmp dword [r12 + IMG_VALID], 2
    jne .alloc_out
    mov rdx, [r12 + IMG_PIXELS]
    test rdx, rdx
    jz .alloc_out
    mov eax, [rbx + VP8_WIDTH]
    cmp eax, [r12 + IMG_WIDTH]
    jne .alloc_out
    mov eax, [rbx + VP8_HEIGHT]
    cmp eax, [r12 + IMG_HEIGHT]
    jne .alloc_out
    mov [rsp + 80], rdx
    jmp .do_yuv

.alloc_out:
    mov rdi, [rsp + 88]
    call mem_alloc_pages
    test rax, rax
    jz .fail
    mov [rsp + 80], rax
    mov [r12 + IMG_PIXELS], rax
    mov rax, [rsp + 88]
    mov [r12 + IMG_ALLOC_SIZE], rax
    mov eax, [rbx + VP8_WIDTH]
    mov [r12 + IMG_WIDTH], eax
    mov eax, [rbx + VP8_HEIGHT]
    mov [r12 + IMG_HEIGHT], eax
    mov dword [r12 + IMG_VALID], 1

.do_yuv:
    mov rdi, rbx
    mov rsi, [rsp + 80]
    call vp8_yuv420_to_bgra

    ; Free temporary decoder buffers
    xor r15d, r15d              ; return 0 (ok)
    jmp .cleanup

.fail:
    mov r15, -1

.cleanup:
    test rbx, rbx
    jz .epilogue
    mov rdi, [rbx + VP8_Y_BASE]
    mov rsi, [rbx + VP8_Y_ALLOC]
    test rdi, rdi
    jz .c_u
    call mem_free_pages
.c_u:
    mov rdi, [rbx + VP8_U_BASE]
    mov rsi, [rbx + VP8_U_ALLOC]
    test rdi, rdi
    jz .c_v
    call mem_free_pages
.c_v:
    mov rdi, [rbx + VP8_V_BASE]
    mov rsi, [rbx + VP8_V_ALLOC]
    test rdi, rdi
    jz .c_ab
    call mem_free_pages
.c_ab:
    mov rdi, [rbx + VP8_ABOVE_BASE]
    mov rsi, [rbx + VP8_ABOVE_ALLOC]
    test rdi, rdi
    jz .c_ctx
    call mem_free_pages
.c_ctx:
    mov rdi, rbx
    mov esi, VP8_CTX_SIZE
    call mem_free_pages

.epilogue:
    mov rax, r15
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

; ============================================================================
; WebP Image Decoder (RIFF....WEBPVP8 )
; webp_decode(rdi=data_ptr, rsi=data_len, rdx=img_asset_ptr) -> rax (0 ok, -1 err)
; Parses RIFF/WEBP container, cleanly skips VP8X/ICCP/EXIF/ALPH chunks,
; and invokes vp8_decode_frame on the VP8 bitstream chunk.
; ============================================================================
webp_decode:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi                ; data_ptr
    mov r12, rsi                ; data_len
    mov r13, rdx                ; img_asset_ptr

    test rbx, rbx
    jz .fail
    test r13, r13
    jz .fail
    cmp r12, 20
    jb .fail

    ; Verify 'RIFF' at +0 and 'WEBP' at +8
    cmp dword [rbx + 0], 'RIFF'
    jne .fail
    cmp dword [rbx + 8], 'WEBP'
    jne .fail

    mov r14, 12                 ; chunk cursor
.chunk_loop:
    lea rax, [r14 + 8]
    cmp rax, r12
    ja .fail

    mov eax, [rbx + r14]        ; fourcc
    mov ecx, [rbx + r14 + 4]    ; chunk_size (u32 LE)
    lea rdx, [r14 + 8]
    lea r8, [rdx + rcx]
    cmp r8, r12
    ja .fail

    cmp eax, 'VP8 '
    je .found_vp8

    ; Advance past chunk (+1 pad byte if chunk_size is odd)
    mov rax, rcx
    add rax, 1
    and rax, ~1
    add r14, 8
    add r14, rax
    jmp .chunk_loop

.found_vp8:
    lea rdi, [rbx + r14 + 8]
    mov rsi, rcx
    mov rdx, r13
    call vp8_decode_frame
    jmp .ret

.fail:
    mov rax, -1
.ret:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; WebM (EBML/Matroska) <video> Demuxer & Multi-Frame Player
; ============================================================================

; Internal: ebml_read_id(rdi=ptr, rsi=end) -> rax=id (0 err), rdx=bytes_read
ebml_read_id:
    cmp rdi, rsi
    jae .err
    movzx eax, byte [rdi]
    test eax, eax
    jz .err
    test al, 0x80
    jnz .len1
    test al, 0x40
    jnz .len2
    test al, 0x20
    jnz .len3
    test al, 0x10
    jnz .len4
    jmp .err
.len1:
    mov edx, 1
    ret
.len2:
    lea rcx, [rdi + 2]
    cmp rcx, rsi
    ja .err
    shl eax, 8
    movzx ecx, byte [rdi + 1]
    or eax, ecx
    mov edx, 2
    ret
.len3:
    lea rcx, [rdi + 3]
    cmp rcx, rsi
    ja .err
    shl eax, 16
    movzx ecx, byte [rdi + 1]
    shl ecx, 8
    or eax, ecx
    movzx ecx, byte [rdi + 2]
    or eax, ecx
    mov edx, 3
    ret
.len4:
    lea rcx, [rdi + 4]
    cmp rcx, rsi
    ja .err
    mov eax, [rdi]
    bswap eax
    mov edx, 4
    ret
.err:
    xor eax, eax
    xor edx, edx
    ret

; Internal: ebml_read_size(rdi=ptr, rsi=end) -> rax=size (-1 unknown/err), rdx=bytes_read
ebml_read_size:
    cmp rdi, rsi
    jae .err
    movzx ecx, byte [rdi]
    test ecx, ecx
    jz .err
    ; Find highest set bit (7..0) -> len = 8 - bit_pos
    bsr r8d, ecx                ; 0..7
    mov r9d, 8
    sub r9d, r8d                ; len = 1..8
    lea rax, [rdi + r9]
    cmp rax, rsi
    ja .err

    ; Mask off leading marker bit in first byte
    mov eax, 1
    mov ecx, r8d
    shl eax, cl
    dec eax                     ; mask = (1 << r8d) - 1
    movzx r10d, byte [rdi]
    and r10d, eax               ; val = first_byte & mask
    mov rax, r10

    ; Track all-1s mask to detect unknown/indefinite size
    mov r11d, 1
    mov ecx, r8d
    shl r11d, cl
    dec r11d
    mov r10, r11                ; all_ones

    mov ecx, 1
.sloop:
    cmp ecx, r9d
    jae .sdone
    shl rax, 8
    movzx edx, byte [rdi + rcx]
    or rax, rdx
    shl r10, 8
    or r10, 0xFF
    inc ecx
    jmp .sloop
.sdone:
    mov rdx, r9
    cmp rax, r10
    je .unknown
    ret
.unknown:
    mov rax, -2                 ; indefinite/unknown container size
    ret
.err:
    mov rax, -1
    xor edx, edx
    ret

; ============================================================================
; webm_reset_videos()
; Frees all multi-frame WebM playback buffers and resets video slots.
; ============================================================================
webm_reset_videos:
    push rbx
    push r12
    lea rbx, [rel g_webm_videos]
    xor r12d, r12d
.loop:
    cmp r12d, WEBM_MAX_VIDEOS
    jae .clear
    mov rdi, [rbx + WVID_FRAMES_PTR]
    mov rsi, [rbx + WVID_ALLOC_SIZE]
    test rdi, rdi
    jz .next
    call mem_free_pages
.next:
    add rbx, WVID_SIZE
    inc r12d
    jmp .loop
.clear:
    lea rdi, [rel g_webm_videos]
    mov esi, WEBM_MAX_VIDEOS * WVID_SIZE
    call mem_zero
    pop r12
    pop rbx
    ret

; ============================================================================
; webm_tick_videos(rdi=doc_ptr, rsi=now_ms) -> eax (1 if any frame stepped)
; Advances active WebM <video> elements at ~12.5-15 FPS in the GUI event loop.
; ============================================================================
webm_tick_videos:
    test rdi, rdi
    jz .ret0
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                ; doc_ptr
    mov r13, rsi                ; now_ms
    xor r14d, r14d              ; any_changed = 0
    lea rbx, [rel g_webm_videos]
    xor r15d, r15d

.loop:
    cmp r15d, WEBM_MAX_VIDEOS
    jae .done
    cmp dword [rbx + WVID_ACTIVE], 0
    je .next
    cmp dword [rbx + WVID_FRAME_CNT], 2
    jl .next

    mov rax, [rbx + WVID_LAST_MS]
    test rax, rax
    jnz .chk_elapsed
    mov [rbx + WVID_LAST_MS], r13
    jmp .next

.chk_elapsed:
    mov rcx, r13
    sub rcx, rax
    movsxd rdx, dword [rbx + WVID_DELAY_MS]
    cmp rdx, 16
    jge .d_ok
    mov edx, WEBM_DEFAULT_DELAY_MS
.d_ok:
    cmp rcx, rdx
    jl .next

    mov eax, [rbx + WVID_CUR_FRAME]
    inc eax
    cmp eax, [rbx + WVID_FRAME_CNT]
    jl .fr_ok
    xor eax, eax
.fr_ok:
    mov [rbx + WVID_CUR_FRAME], eax
    mov [rbx + WVID_LAST_MS], r13

    mov ecx, [rbx + WVID_IMG_SLOT]
    test ecx, ecx
    js .next
    cmp ecx, [r12 + DOC_IMAGE_COUNT]
    jge .next
    mov r8, [r12 + DOC_IMAGES_PTR]
    test r8, r8
    jz .next
    imul rcx, IMG_SIZE
    add r8, rcx
    cmp dword [r8 + IMG_VALID], 0
    je .next
    mov rdi, [r8 + IMG_PIXELS]
    test rdi, rdi
    jz .next
    mov ecx, [rbx + WVID_WIDTH]
    cmp ecx, [r8 + IMG_WIDTH]
    jne .next
    mov ecx, [rbx + WVID_HEIGHT]
    cmp ecx, [r8 + IMG_HEIGHT]
    jne .next

    mov rdx, [rbx + WVID_FRAME_BYTES]
    movsxd rsi, eax
    imul rsi, rdx
    add rsi, [rbx + WVID_FRAMES_PTR]
    call mem_copy
    mov r14d, 1

.next:
    add rbx, WVID_SIZE
    inc r15d
    jmp .loop

.done:
    mov eax, r14d
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ret0:
    xor eax, eax
    ret

; ============================================================================
; webm_decode(rdi=data_ptr, rsi=data_len, rdx=img_asset_ptr, ecx=img_slot_idx)
; -> rax = 0 ok, -1 err
; Demuxes EBML/Matroska WebM container, extracts VP8 keyframes from SimpleBlock
; (0xA3) / Block (0xA1), populates img_asset_ptr with frame 0, and registers
; multi-frame playback buffer (up to 32 frames) for webm_tick_videos.
; ============================================================================
webm_decode:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 136                ; 6 pushes + ret + 136 = 192 (16-byte aligned!)

    ; Locals:
    ; [rsp + 0]   = img_asset_ptr
    ; [rsp + 8]   = img_slot_idx (d)
    ; [rsp + 12]  = frame_cnt (d)
    ; [rsp + 16]  = width (d)
    ; [rsp + 20]  = height (d)
    ; [rsp + 24]  = frame_bytes (qword)
    ; [rsp + 32]  = frames_buf (qword)
    ; [rsp + 40]  = frames_alloc (qword)
    ; [rsp + 48]  = frame0_buf (qword)
    ; [rsp + 56]  = frame0_alloc (qword)
    ; [rsp + 64..111] = tmp ImageAsset (48 B)

    mov [rsp + 0], rdx
    mov [rsp + 8], ecx
    mov dword [rsp + 12], 0
    mov dword [rsp + 16], 0
    mov dword [rsp + 20], 0
    mov qword [rsp + 24], 0
    mov qword [rsp + 32], 0
    mov qword [rsp + 40], 0
    mov qword [rsp + 48], 0
    mov qword [rsp + 56], 0

    test rdi, rdi
    jz .fail
    test rdx, rdx
    jz .fail
    cmp rsi, 32
    jb .fail

    ; Verify EBML magic 0x1A45DFA3
    mov eax, [rdi]
    bswap eax
    cmp eax, 0x1A45DFA3
    jne .fail

    mov rbx, rdi                ; cur
    lea r12, [rdi + rsi]        ; end

    ; Iterative EBML element scanner:
    ; Descends into Segment (0x18538067), Cluster (0x1F43B675), BlockGroup (0xA0),
    ; decodes SimpleBlock (0xA3) & Block (0xA1), skips all other elements!
.ebml_loop:
    cmp rbx, r12
    jae .finish
    cmp dword [rsp + 12], WEBM_MAX_FRAMES
    jae .finish

    mov rdi, rbx
    mov rsi, r12
    call ebml_read_id
    test edx, edx
    jz .finish
    mov r13, rax                ; elem_id
    add rbx, rdx

    mov rdi, rbx
    mov rsi, r12
    call ebml_read_size
    test edx, edx
    jz .finish
    mov r14, rax                ; elem_size (-2 = unknown/indefinite)
    add rbx, rdx

    ; Master container elements we descend into directly:
    cmp r13, 0x18538067         ; Segment
    je .ebml_loop
    cmp r13, 0x1F43B675         ; Cluster
    je .ebml_loop
    cmp r13, 0xA0               ; BlockGroup
    je .ebml_loop

    ; Non-master: must have known finite size within [rbx, r12]
    cmp r14, 0
    jl .finish
    lea r15, [rbx + r14]        ; elem_end
    cmp r15, r12
    ja .finish

    cmp r13, 0xA3               ; SimpleBlock
    je .handle_block
    cmp r13, 0xA1               ; Block (inside BlockGroup)
    je .handle_block

    ; Skip EBML header, Info, Tracks, Cues, Timecode, etc.
    mov rbx, r15
    jmp .ebml_loop

.handle_block:
    ; Parse Matroska Block/SimpleBlock header:
    ; track_num (VINT), timecode (2B), flags (1B), then VP8 frame bytes
    mov rdi, rbx
    mov rsi, r15
    call ebml_read_size         ; track number VINT
    test edx, edx
    jz .blk_skip
    lea r8, [rbx + rdx + 3]     ; skip track_vint + 2B timecode + 1B flags
    cmp r8, r15
    jae .blk_skip
    mov r9, r15
    sub r9, r8                  ; payload_len
    cmp r9, 16
    jb .blk_skip

    ; Verify VP8 keyframe: (b0 & 1) == 0 and start code 0x9D 0x01 0x2A
    test byte [r8], 1
    jnz .blk_skip
    cmp byte [r8 + 3], 0x9D
    jne .blk_skip
    cmp byte [r8 + 4], 0x01
    jne .blk_skip
    cmp byte [r8 + 5], 0x2A
    jne .blk_skip

    ; Decode VP8 keyframe
    cmp dword [rsp + 12], 0
    jne .decode_subsequent

    ; Frame 0: decode into tmp ImageAsset to establish width/height
    lea rdi, [rsp + 64]
    mov esi, IMG_SIZE
    call mem_zero
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rsp + 64]
    call vp8_decode_frame
    test rax, rax
    jnz .blk_skip

    mov eax, [rsp + 64 + IMG_WIDTH]
    mov ecx, [rsp + 64 + IMG_HEIGHT]
    mov [rsp + 16], eax
    mov [rsp + 20], ecx
    mov rdx, [rsp + 64 + IMG_PIXELS]
    mov [rsp + 48], rdx         ; frame0_buf
    mov rdx, [rsp + 64 + IMG_ALLOC_SIZE]
    mov [rsp + 56], rdx         ; frame0_alloc

    imul rax, rcx
    shl rax, 2
    mov [rsp + 24], rax         ; frame_bytes

    ; Allocate multi-frame ring buffer (WEBM_MAX_FRAMES * frame_bytes)
    imul rax, WEBM_MAX_FRAMES
    add rax, 4095
    and rax, ~4095
    mov [rsp + 40], rax
    mov rdi, rax
    call mem_alloc_pages
    test rax, rax
    jz .f0_only
    mov [rsp + 32], rax
    ; Copy frame 0 into slot 0 of multi-frame buffer
    mov rdi, rax
    mov rsi, [rsp + 48]
    mov rdx, [rsp + 24]
    call mem_copy
.f0_only:
    mov dword [rsp + 12], 1
    jmp .blk_skip

.decode_subsequent:
    cmp qword [rsp + 32], 0
    je .blk_skip
    ; Target slice inside frames_buf
    mov eax, [rsp + 12]
    imul rax, [rsp + 24]
    add rax, [rsp + 32]
    mov [rsp + 64 + IMG_PIXELS], rax
    mov eax, [rsp + 16]
    mov [rsp + 64 + IMG_WIDTH], eax
    mov eax, [rsp + 20]
    mov [rsp + 64 + IMG_HEIGHT], eax
    mov dword [rsp + 64 + IMG_VALID], 2     ; reuse pre-allocated buffer!

    mov rdi, r8
    mov rsi, r9
    lea rdx, [rsp + 64]
    call vp8_decode_frame
    test rax, rax
    jnz .blk_skip
    inc dword [rsp + 12]

.blk_skip:
    mov rbx, r15
    jmp .ebml_loop

.finish:
    cmp dword [rsp + 12], 0
    je .fail

    ; Populate caller's img_asset_ptr with frame 0
    mov r8, [rsp + 0]
    mov rax, [rsp + 48]
    mov [r8 + IMG_PIXELS], rax
    mov rax, [rsp + 56]
    mov [r8 + IMG_ALLOC_SIZE], rax
    mov eax, [rsp + 16]
    mov [r8 + IMG_WIDTH], eax
    mov eax, [rsp + 20]
    mov [r8 + IMG_HEIGHT], eax
    mov dword [r8 + IMG_VALID], 1
    mov qword [rsp + 48], 0     ; ownership transferred

    ; Register video playback slot if >= 2 frames and img_slot_idx >= 0
    cmp dword [rsp + 12], 2
    jl .free_multi_ok
    cmp qword [rsp + 32], 0
    je .ok
    cmp dword [rsp + 8], 0
    jl .free_multi_ok

    lea rbx, [rel g_webm_videos]
    xor ecx, ecx
.find_slot:
    cmp ecx, WEBM_MAX_VIDEOS
    jae .free_multi_ok
    cmp dword [rbx + WVID_ACTIVE], 0
    je .got_slot
    add rbx, WVID_SIZE
    inc ecx
    jmp .find_slot

.got_slot:
    mov dword [rbx + WVID_ACTIVE], 1
    mov eax, [rsp + 8]
    mov [rbx + WVID_IMG_SLOT], eax
    mov eax, [rsp + 16]
    mov [rbx + WVID_WIDTH], eax
    mov eax, [rsp + 20]
    mov [rbx + WVID_HEIGHT], eax
    mov eax, [rsp + 12]
    mov [rbx + WVID_FRAME_CNT], eax
    mov dword [rbx + WVID_CUR_FRAME], 0
    mov qword [rbx + WVID_LAST_MS], 0
    mov rax, [rsp + 32]
    mov [rbx + WVID_FRAMES_PTR], rax
    mov rax, [rsp + 40]
    mov [rbx + WVID_ALLOC_SIZE], rax
    mov rax, [rsp + 24]
    mov [rbx + WVID_FRAME_BYTES], rax
    mov dword [rbx + WVID_DELAY_MS], WEBM_DEFAULT_DELAY_MS
    mov qword [rsp + 32], 0     ; ownership transferred
    jmp .ok

.free_multi_ok:
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    test rdi, rdi
    jz .ok
    call mem_free_pages
.ok:
    xor eax, eax
    jmp .epilogue

.fail:
    mov rdi, [rsp + 32]
    mov rsi, [rsp + 40]
    test rdi, rdi
    jz .f_f0
    call mem_free_pages
.f_f0:
    mov rdi, [rsp + 48]
    mov rsi, [rsp + 56]
    test rdi, rdi
    jz .ret_err
    call mem_free_pages
.ret_err:
    mov rax, -1

.epilogue:
    add rsp, 136
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
