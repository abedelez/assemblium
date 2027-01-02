; src/render/a11y.asm - Compact Accessibility Ref Tree & Set-of-Mark Visual Grounding
; Assemblium v0.11.0 - 100% Pure x86-64 NASM Assembly (Zero C, Zero libc)

%include "abi.inc"

extern dom_get_attr, dom_get_text_content
extern str_eq_ci, str_len, u64_to_dec, i64_to_dec
extern fb_fill_rect, fb_draw_rect_outline, fb_draw_text_bold

%define A11Y_MAX_REFS       512

; A11yRef entry (32 bytes exact, shift by 5)
%define AREF_ID             0       ; dword (1..N)
%define AREF_NODE_IDX       4       ; dword
%define AREF_ROLE_ID        8       ; dword (AROLE_*)
%define AREF_X              12      ; dword
%define AREF_Y              16      ; dword
%define AREF_W              20      ; dword
%define AREF_H              24      ; dword
%define AREF_FLAGS          28      ; dword (AFLAG_*)
%define AREF_SIZE           32

%define AROLE_LINK          0
%define AROLE_BUTTON        1
%define AROLE_TEXTBOX       2
%define AROLE_CHECKBOX      3
%define AROLE_RADIO         4
%define AROLE_COMBOBOX      5
%define AROLE_TAB           6
%define AROLE_MENUITEM      7
%define AROLE_COUNT         8

%define AFLAG_CHECKED       0x01
%define AFLAG_DISABLED      0x02
%define AFLAG_FOCUSED       0x04
%define AFLAG_HAS_VAL       0x08

section .rodata

; Fixed 12-byte-stride role names (zero relocations across ELF64/Win64/Mach-O64)
a11y_role_names:
    db "link",      0, 0, 0, 0, 0, 0, 0, 0  ; 0: AROLE_LINK
    db "button",    0, 0, 0, 0, 0, 0        ; 1: AROLE_BUTTON
    db "textbox",   0, 0, 0, 0, 0           ; 2: AROLE_TEXTBOX
    db "checkbox",  0, 0, 0, 0              ; 3: AROLE_CHECKBOX
    db "radio",     0, 0, 0, 0, 0, 0, 0     ; 4: AROLE_RADIO
    db "combobox",  0, 0, 0, 0              ; 5: AROLE_COMBOBOX
    db "tab",       0, 0, 0, 0, 0, 0, 0, 0, 0 ; 6: AROLE_TAB
    db "menuitem",  0, 0, 0, 0              ; 7: AROLE_MENUITEM

a11y_hex_lc:        db "0123456789abcdef"

; Attribute names
k_href:             db "href"
k_type:             db "type"
k_role:             db "role"
k_tabindex:         db "tabindex"
k_checked:          db "checked"
k_disabled:         db "disabled"
; Packed length-prefixed accessible-name attribute priority table
a11y_name_attrs:
    db 10, "aria-label"
    db 11, "placeholder"
    db 5,  "title"
    db 3,  "alt"
    db 0
k_value:            db "value"

; Packed length-prefixed ARIA role table: (len, role_id, bytes...) terminated by 0
a11y_aria_tbl:
    db 6, AROLE_BUTTON,   "button"
    db 4, AROLE_LINK,     "link"
    db 7, AROLE_TEXTBOX,  "textbox"
    db 9, AROLE_TEXTBOX,  "searchbox"
    db 8, AROLE_CHECKBOX, "checkbox"
    db 5, AROLE_RADIO,    "radio"
    db 8, AROLE_COMBOBOX, "combobox"
    db 3, AROLE_TAB,      "tab"
    db 8, AROLE_MENUITEM, "menuitem"
    db 0

; Packed length-prefixed <input type=...> table: (len, role_id_or_FF_skip, bytes...)
a11y_itype_tbl:
    db 6, 0xFF,           "hidden"
    db 8, AROLE_CHECKBOX, "checkbox"
    db 5, AROLE_RADIO,    "radio"
    db 6, AROLE_BUTTON,   "submit"
    db 6, AROLE_BUTTON,   "button"
    db 5, AROLE_BUTTON,   "reset"
    db 0
v_neg1:             db "-1"

; Text format fragments
t_val_pre:          db ' value="'
t_checked:          db " checked"
t_disabled:         db " disabled"

; CDP JSON fragments
j_ax_open:          db '{"nodes":[', 0
j_ax_n1:            db '{"nodeId":"', 0
j_ax_n2:            db '","backendDOMNodeId":', 0
j_ax_n3:            db ',"role":{"type":"role","value":"', 0
j_ax_n4:            db '"},"name":{"type":"computedString","value":"', 0
j_ax_n5:            db '"}}', 0
j_ax_close:         db ']}', 0

section .bss
alignb 8
g_a11y_doc:         resq 1
g_a11y_count:       resd 1
g_som_placed_cnt:   resd 1
alignb 16
g_a11y_refs:        resb (A11Y_MAX_REFS * AREF_SIZE)
g_som_placed:       resb (A11Y_MAX_REFS * 16)       ; placed pill rects (x,y,w,h) for collision avoidance

section .text

global a11y_build, a11y_format_text, a11y_format_cdp_json
global a11y_lookup_ref, a11y_paint_som

; ============================================================================
; Internal Buffer Append Helpers
; ============================================================================

; a11y_put_bytes(rdi=dst, rsi=pos, rdx=cap, rcx=src, r8=len) -> rax=new_pos
a11y_put_bytes:
    cmp rsi, rdx
    jae .done
    mov rax, rdx
    sub rax, rsi
    cmp r8, rax
    jbe .cp
    mov r8, rax
.cp:
    lea r10, [rdi + rsi]
    xor r9, r9
.lp:
    cmp r9, r8
    jae .fin
    mov al, [rcx + r9]
    mov [r10 + r9], al
    inc r9
    jmp .lp
.fin:
    lea rax, [rsi + r8]
    ret
.done:
    mov rax, rsi
    ret

; a11y_put_cstr(rdi=dst, rsi=pos, rdx=cap, rcx=cstr) -> rax=new_pos
a11y_put_cstr:
    push rdi
    push rsi
    push rdx
    push rcx
    sub rsp, 8
    mov rdi, rcx
    call str_len
    mov r8, rax
    add rsp, 8
    pop rcx
    pop rdx
    pop rsi
    pop rdi
    jmp a11y_put_bytes

; a11y_put_ch(rdi=dst, rsi=pos, rdx=cap, cl=ch) -> rax=new_pos
a11y_put_ch:
    cmp rsi, rdx
    jae .full
    mov [rdi + rsi], cl
    lea rax, [rsi + 1]
    ret
.full:
    mov rax, rsi
    ret

; a11y_put_i64(rdi=dst, rsi=pos, rdx=cap, rcx=val) -> rax=new_pos
a11y_put_i64:
    push rbx
    push r12
    push r13
    sub rsp, 32
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rcx
    mov rsi, rsp
    call i64_to_dec
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov rcx, rsp
    mov r8, rax
    call a11y_put_bytes
    add rsp, 32
    pop r13
    pop r12
    pop rbx
    ret

; a11y_put_json_esc(rdi=dst, rsi=pos, rdx=cap, rcx=src, r8=len) -> rax=new_pos
a11y_put_json_esc:
    test rcx, rcx
    jz .ret_pos
    test r8, r8
    jz .ret_pos
    push rbx
    lea r11, [rel a11y_hex_lc]
    xor r9, r9
.lp:
    cmp r9, r8
    jae .done
    movzx eax, byte [rcx + r9]
    cmp al, '"'
    je .esc2
    cmp al, '\'
    je .esc2
    cmp al, 10
    je .en
    cmp al, 13
    je .er
    cmp al, 9
    je .et
    cmp al, 0x20
    jb .ectrl
    cmp rsi, rdx
    jae .done
    mov [rdi + rsi], al
    inc rsi
    jmp .nxt
.en:
    mov al, 'n'
    jmp .esc2
.er:
    mov al, 'r'
    jmp .esc2
.et:
    mov al, 't'
.esc2:
    lea r10, [rsi + 2]
    cmp r10, rdx
    ja .done
    mov byte [rdi + rsi], '\'
    mov [rdi + rsi + 1], al
    add rsi, 2
    jmp .nxt
.ectrl:
    lea r10, [rsi + 6]
    cmp r10, rdx
    ja .done
    mov byte [rdi + rsi], '\'
    mov byte [rdi + rsi + 1], 'u'
    mov byte [rdi + rsi + 2], '0'
    mov byte [rdi + rsi + 3], '0'
    mov ebx, eax
    shr ebx, 4
    and ebx, 15
    mov bl, [r11 + rbx]
    mov [rdi + rsi + 4], bl
    and eax, 15
    mov al, [r11 + rax]
    mov [rdi + rsi + 5], al
    add rsi, 6
.nxt:
    inc r9
    jmp .lp
.done:
    pop rbx
.ret_pos:
    mov rax, rsi
    ret

; ============================================================================
; Internal: a11y_find_rect(rdi=layout_ptr, esi=node_idx, rdx=out_rect4)
; Finds bounding box (x,y,w,h) from LAY_HITS_PTR first, falling back to
; union of matching items in LAY_ITEMS_PTR. Writes 4 dwords to [rdx].
; ============================================================================
a11y_find_rect:
    mov dword [rdx + 0], 0
    mov dword [rdx + 4], 0
    mov dword [rdx + 8], 0
    mov dword [rdx + 12], 0
    test rdi, rdi
    jz .ret_early

    ; 1. Scan LAY_HITS_PTR for matching HIT_NODE_IDX with w>0 && h>0
    mov r8, [rdi + LAY_HITS_PTR]
    mov r9d, [rdi + LAY_HIT_COUNT]
    test r8, r8
    jz .scan_items
    xor ecx, ecx
.hit_lp:
    cmp ecx, r9d
    jae .scan_items
    mov rax, rcx
    shl rax, 5                  ; * HIT_SIZE (32)
    cmp [r8 + rax + HIT_NODE_IDX], esi
    jne .hit_nxt
    mov r10d, [r8 + rax + HIT_W]
    test r10d, r10d
    jle .hit_nxt
    mov r11d, [r8 + rax + HIT_H]
    test r11d, r11d
    jle .hit_nxt
    mov eax, [r8 + rax + HIT_X]
    mov [rdx + 0], eax
    mov rax, rcx
    shl rax, 5
    mov eax, [r8 + rax + HIT_Y]
    mov [rdx + 4], eax
    mov [rdx + 8], r10d
    mov [rdx + 12], r11d
    ret
.hit_nxt:
    inc ecx
    jmp .hit_lp

.scan_items:
    ; 2. Fallback: scan LAY_ITEMS_PTR for LITEM_NODE_IDX == node_idx (union rect)
    mov r8, [rdi + LAY_ITEMS_PTR]
    mov r9d, [rdi + LAY_ITEM_COUNT]
    test r8, r8
    jz .ret_early
    push rbx
    push r12
    push r13
    push r14
    push r15
    xor ebx, ebx                ; found = 0
    xor ecx, ecx                ; idx = 0
    ; r12d=min_x, r13d=min_y, r14d=max_x2, r15d=max_y2
.it_lp:
    cmp ecx, r9d
    jae .it_done
    mov rax, rcx
    shl rax, 6                  ; * LITEM_SIZE (64)
    cmp [r8 + rax + LITEM_NODE_IDX], esi
    jne .it_nxt
    mov r10d, [r8 + rax + LITEM_W]
    test r10d, r10d
    jle .it_nxt
    mov r11d, [r8 + rax + LITEM_H]
    test r11d, r11d
    jle .it_nxt
    push rcx
    mov ecx, [r8 + rax + LITEM_X]
    mov eax, [r8 + rax + LITEM_Y]
    add r10d, ecx               ; x2
    add r11d, eax               ; y2
    test ebx, ebx
    jnz .it_merge
    mov r12d, ecx
    mov r13d, eax
    mov r14d, r10d
    mov r15d, r11d
    mov ebx, 1
    pop rcx
    jmp .it_nxt
.it_merge:
    cmp ecx, r12d
    cmovl r12d, ecx
    cmp eax, r13d
    cmovl r13d, eax
    cmp r10d, r14d
    cmovg r14d, r10d
    cmp r11d, r15d
    cmovg r15d, r11d
    pop rcx
.it_nxt:
    inc ecx
    jmp .it_lp

.it_done:
    test ebx, ebx
    jz .it_pop
    mov [rdx + 0], r12d
    mov [rdx + 4], r13d
    sub r14d, r12d
    sub r15d, r13d
    mov [rdx + 8], r14d
    mov [rdx + 12], r15d
.it_pop:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_early:
    ret

; ============================================================================
; Internal: a11y_classify_node(rdi=doc, esi=node_idx, rdx=out_flags_ptr) -> eax=role_id or -1
; ============================================================================
a11y_classify_node:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [0]=vp, [8]=vl, [16]=flags_ptr
    mov rbx, rdi                ; doc
    mov r12d, esi               ; node_idx
    mov [rsp + 16], rdx         ; out_flags_ptr
    mov dword [rdx], 0
    xor r15d, r15d              ; flags = 0

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r12d
    shl rcx, 7
    lea r13, [rax + rcx]        ; node_ptr

    cmp dword [r13 + NODE_TYPE], NODE_ELEMENT
    jne .not_interactive

    mov r14d, [r13 + NODE_TAG_ID]

    ; Check explicit ARIA role attribute first (if matches known interactive role)
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel k_role]
    mov ecx, 4
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .chk_tag
    cmp qword [rsp + 8], 0
    je .chk_tag

    ; Match ARIA role string via packed table
    lea rdi, [rel a11y_aria_tbl]
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    call a11y_match_tbl
    cmp eax, -2
    je .chk_tag
    jmp .got_role

.chk_tag:
    cmp r14d, TAG_A
    je .tag_a
    cmp r14d, TAG_BUTTON
    je .role_button
    cmp r14d, TAG_SUMMARY
    je .role_button
    cmp r14d, TAG_TEXTAREA
    je .role_textbox
    cmp r14d, TAG_SELECT
    je .role_combobox
    cmp r14d, TAG_INPUT
    je .tag_input
    jmp .chk_misc

.tag_a:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel k_href]
    mov ecx, 4
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .chk_misc
    cmp qword [rsp + 8], 0
    je .chk_misc
    mov eax, AROLE_LINK
    jmp .got_role

.tag_input:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel k_type]
    mov ecx, 4
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .role_textbox
    cmp qword [rsp + 8], 0
    je .role_textbox
    lea rdi, [rel a11y_itype_tbl]
    mov rsi, [rsp]
    mov rdx, [rsp + 8]
    call a11y_match_tbl
    cmp eax, -1
    je .not_interactive
    cmp eax, -2
    je .role_textbox
    jmp .got_role

.chk_misc:
    ; onclick / JS click handler
    test dword [r13 + NODE_FLAGS], NFLAG_HAS_CLICK
    jnz .role_button

    ; tabindex attribute (not "-1")
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel k_tabindex]
    mov ecx, 8
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .not_interactive
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    lea rdx, [rel v_neg1]
    mov ecx, 2
    call str_eq_ci
    test eax, eax
    jnz .not_interactive
    jmp .role_button

.role_button:
    mov eax, AROLE_BUTTON
    jmp .got_role
.role_textbox:
    mov eax, AROLE_TEXTBOX
    jmp .got_role
.role_combobox:
    mov eax, AROLE_COMBOBOX

.got_role:
    cmp eax, AROLE_TEXTBOX
    jne .collect_flags
    or r15d, AFLAG_HAS_VAL

.collect_flags:
    push rax                    ; save role_id
    sub rsp, 8
    ; checked attr
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel k_checked]
    mov ecx, 7
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    test eax, eax
    jz .chk_dis
    or r15d, AFLAG_CHECKED
.chk_dis:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel k_disabled]
    mov ecx, 8
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    test eax, eax
    jz .flags_done
    or r15d, AFLAG_DISABLED
.flags_done:
    add rsp, 8
    pop rax
    mov rdx, [rsp + 16]
    mov [rdx], r15d
    jmp .ret

.not_interactive:
    mov eax, -1
.ret:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; a11y_match_tbl(rdi=tbl, rsi=str, rdx=len) -> eax = role_id, -1 if 0xFF, -2 if no match
a11y_match_tbl:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
.lp:
    movzx ecx, byte [rbx]
    test ecx, ecx
    jz .none
    push rcx
    mov rdi, r12
    mov rsi, r13
    lea rdx, [rbx + 2]
    call str_eq_ci
    pop rcx
    test eax, eax
    jnz .hit
    lea rbx, [rbx + rcx + 2]
    jmp .lp
.hit:
    movsx eax, byte [rbx + 1]
    pop r13
    pop r12
    pop rbx
    ret
.none:
    mov eax, -2
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: a11y_walk(rdi=doc, rsi=layout, edx=node_idx, ecx=depth)
; Walks DOM in document order, populating g_a11y_refs[0..A11Y_MAX_REFS-1].
; ============================================================================
a11y_walk:
    cmp ecx, 256
    jae .ret_fast
    cmp dword [rel g_a11y_count], A11Y_MAX_REFS
    jae .ret_fast
    test edx, edx
    js .ret_fast
    cmp edx, [rdi + DOC_NODE_COUNT]
    jae .ret_fast

    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 32                 ; [0..15]=rect4, [16]=flags, [24]=depth
    mov rbx, rdi                ; doc
    mov r12, rsi                ; layout
    mov r13d, edx               ; node_idx
    mov [rsp + 24], rcx         ; depth

    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r13d
    shl rcx, 7
    lea r14, [rax + rcx]        ; node_ptr

    ; Skip hidden / display:none / non-visual metadata subtrees
    test dword [r14 + NODE_FLAGS], NFLAG_HIDDEN
    jnz .done
    cmp dword [r14 + NODE_TYPE], NODE_ELEMENT
    jne .chk_doc
    cmp byte [r14 + NODE_STYLE_DISPLAY], DISPLAY_NONE
    je .done
    mov eax, [r14 + NODE_TAG_ID]
    cmp eax, TAG_HEAD
    je .done
    cmp eax, TAG_STYLE
    je .done
    cmp eax, TAG_SCRIPT
    je .done
    cmp eax, TAG_TITLE
    je .done
    cmp eax, TAG_NOSCRIPT
    je .done
    cmp eax, TAG_TEMPLATE
    je .done

    ; Classify element
    mov rdi, rbx
    mov esi, r13d
    lea rdx, [rsp + 16]
    call a11y_classify_node
    test eax, eax
    js .walk_kids
    mov r15d, eax               ; role_id

    ; Lookup bounding rect
    mov rdi, r12
    mov esi, r13d
    mov rdx, rsp                ; rect4
    call a11y_find_rect

    ; When a rendered layout exists, filter hidden/zero-area/tiny/off-screen/duplicate boxes
    ; BEFORE assigning [eN] IDs so visible refs and Set-of-Mark labels are clean & sequential!
    test r12, r12
    jz .keep_ref
    cmp dword [r12 + LAY_ITEM_COUNT], 0
    jle .keep_ref
    mov eax, [rsp + 8]          ; w
    cmp eax, 8
    jl .walk_kids
    mov ecx, [rsp + 12]         ; h
    cmp ecx, 8
    jl .walk_kids
    mov edx, [rsp + 0]          ; x
    lea r8d, [edx + eax]        ; x + w
    test r8d, r8d
    jle .walk_kids
    mov r9d, [r12 + LAY_VIEWPORT_W]
    test r9d, r9d
    jle .chk_y_vis
    cmp edx, r9d
    jge .walk_kids
.chk_y_vis:
    mov r8d, [rsp + 4]          ; y
    add r8d, ecx                ; y + h
    test r8d, r8d
    jle .walk_kids
    ; Deduplicate overlapping boxes (same x,y,w,h within 4px)
    mov r9d, [rel g_a11y_count]
    xor r10d, r10d
    lea r11, [rel g_a11y_refs]
.dup_lp:
    cmp r10d, r9d
    jae .keep_ref
    mov rax, r10
    shl rax, 5
    mov edx, [rsp + 0]
    sub edx, [r11 + rax + AREF_X]
    cmp edx, -4
    jl .dup_nxt
    cmp edx, 4
    jg .dup_nxt
    mov edx, [rsp + 4]
    sub edx, [r11 + rax + AREF_Y]
    cmp edx, -4
    jl .dup_nxt
    cmp edx, 4
    jg .dup_nxt
    mov edx, [rsp + 8]
    sub edx, [r11 + rax + AREF_W]
    cmp edx, -4
    jl .dup_nxt
    cmp edx, 4
    jg .dup_nxt
    mov edx, [rsp + 12]
    sub edx, [r11 + rax + AREF_H]
    cmp edx, -4
    jl .dup_nxt
    cmp edx, 4
    jg .dup_nxt
    jmp .walk_kids              ; duplicate overlapping rect
.dup_nxt:
    inc r10d
    jmp .dup_lp

.keep_ref:
    ; Append to g_a11y_refs
    mov ecx, [rel g_a11y_count]
    cmp ecx, A11Y_MAX_REFS
    jae .walk_kids
    lea rdx, [rel g_a11y_refs]
    mov rax, rcx
    shl rax, 5                  ; * AREF_SIZE (32)
    add rdx, rax
    lea eax, [ecx + 1]
    mov [rdx + AREF_ID], eax
    mov [rdx + AREF_NODE_IDX], r13d
    mov [rdx + AREF_ROLE_ID], r15d
    mov eax, [rsp + 0]
    mov [rdx + AREF_X], eax
    mov eax, [rsp + 4]
    mov [rdx + AREF_Y], eax
    mov eax, [rsp + 8]
    mov [rdx + AREF_W], eax
    mov eax, [rsp + 12]
    mov [rdx + AREF_H], eax
    mov eax, [rsp + 16]
    mov [rdx + AREF_FLAGS], eax
    inc dword [rel g_a11y_count]
    jmp .walk_kids

.chk_doc:
    cmp dword [r14 + NODE_TYPE], NODE_DOCUMENT
    jne .done

.walk_kids:
    mov r15d, [r14 + NODE_FIRST_CHILD]
.kid_lp:
    test r15d, r15d
    js .done
    cmp dword [rel g_a11y_count], A11Y_MAX_REFS
    jae .done
    mov rdi, rbx
    mov rsi, r12
    mov edx, r15d
    mov rcx, [rsp + 24]
    inc ecx
    call a11y_walk
    mov rax, [rbx + DOC_NODES_PTR]
    movsxd rcx, r15d
    shl rcx, 7
    mov r15d, [rax + rcx + NODE_NEXT_SIBLING]
    jmp .kid_lp

.done:
    add rsp, 32
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.ret_fast:
    ret

; ============================================================================
; a11y_build(rdi=doc_ptr, rsi=layout_ptr) -> eax=ref_count
; ============================================================================
a11y_build:
    mov dword [rel g_a11y_count], 0
    mov [rel g_a11y_doc], rdi
    test rdi, rdi
    jz .zero
    cmp qword [rdi + DOC_NODES_PTR], 0
    je .zero
    cmp dword [rdi + DOC_NODE_COUNT], 0
    je .zero

    mov edx, [rdi + DOC_BODY_NODE]
    test edx, edx
    jns .have_root
    xor edx, edx
.have_root:
    xor ecx, ecx
    call a11y_walk
    mov eax, [rel g_a11y_count]
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; Internal: a11y_collapse_str(rdi=src, rsi=src_len, rdx=dst, ecx=max_len) -> eax=out_len
; Collapses runs of ASCII whitespace into single spaces, trims ends, truncates cleanly.
; ============================================================================
a11y_collapse_str:
    xor eax, eax                ; out_len = 0
    test rdi, rdi
    jz .done
    test rsi, rsi
    jz .done
    test ecx, ecx
    jle .done
    xor r8, r8                  ; i = 0
    xor r9d, r9d                ; pending_space = 0
.lp:
    cmp r8, rsi
    jae .done
    movzx r10d, byte [rdi + r8]
    inc r8
    cmp r10b, ' '
    jbe .ws
    test r9d, r9d
    jz .emit
    cmp eax, ecx
    jae .done
    mov byte [rdx + rax], ' '
    inc eax
    xor r9d, r9d
.emit:
    cmp eax, ecx
    jae .done
    mov [rdx + rax], r10b
    inc eax
    jmp .lp
.ws:
    test eax, eax
    jz .lp
    mov r9d, 1
    jmp .lp
.done:
    ret

; ============================================================================
; Internal: a11y_get_name(rdi=doc, esi=node_idx, rdx=out_buf, ecx=cap) -> eax=len
; Priority: aria-label -> placeholder -> title -> alt -> inner text -> value (buttons)
; ============================================================================
a11y_get_name:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 288                ; [0]=vp, [8]=vl, [16..271]=raw_text_buf(256)
    mov rbx, rdi                ; doc
    mov r12d, esi               ; node_idx
    mov r13, rdx                ; out_buf
    mov r14d, ecx               ; cap
    cmp r14d, 80
    jbe .cap_ok
    mov r14d, 80
.cap_ok:
    test rbx, rbx
    jz .empty

    ; 1..4. Check aria-label, placeholder, title, alt via packed table
    lea r15, [rel a11y_name_attrs]
.attr_lp:
    movzx ecx, byte [r15]
    test ecx, ecx
    jz .try_text
    push rcx
    sub rsp, 8
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [r15 + 1]
    lea r8, [rsp + 16]
    lea r9, [rsp + 24]
    call dom_get_attr
    add rsp, 8
    pop rcx
    test eax, eax
    jz .attr_nxt
    cmp qword [rsp + 8], 0
    jne .from_attr
.attr_nxt:
    lea r15, [r15 + rcx + 1]
    jmp .attr_lp

.try_text:
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rsp + 16]
    mov ecx, 255
    call dom_get_text_content
    test rax, rax
    jz .try_val
    lea rdi, [rsp + 16]
    mov rsi, rax
    mov rdx, r13
    mov ecx, r14d
    call a11y_collapse_str
    test eax, eax
    jnz .ret

.try_val:
    ; Fallback to value attr for <input type="submit" value="Go"> etc.
    mov rdi, rbx
    mov esi, r12d
    lea rdx, [rel k_value]
    mov ecx, 5
    lea r8, [rsp]
    lea r9, [rsp + 8]
    call dom_get_attr
    test eax, eax
    jz .empty
    cmp qword [rsp + 8], 0
    je .empty

.from_attr:
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    mov rdx, r13
    mov ecx, r14d
    call a11y_collapse_str
    jmp .ret

.empty:
    xor eax, eax
.ret:
    add rsp, 288
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ============================================================================
; Internal: a11y_get_value(rdi=doc, esi=node_idx, rdx=out_ptr_ptr, rcx=out_len_ptr) -> eax=1/0
; ============================================================================
a11y_get_value:
    push rbx
    push r12
    mov rbx, rdx
    mov r12, rcx
    mov qword [rbx], 0
    mov qword [r12], 0
    test rdi, rdi
    jz .no
    mov rax, [rdi + DOC_NODES_PTR]
    movsxd r8, esi
    shl r8, 7
    mov r9, [rax + r8 + NODE_INPUT_BUF]
    test r9, r9
    jz .from_attr
    mov r10d, [rax + r8 + NODE_INPUT_LEN]
    test r10d, r10d
    jle .from_attr
    mov [rbx], r9
    mov [r12], r10
    mov eax, 1
    pop r12
    pop rbx
    ret
.from_attr:
    lea rdx, [rel k_value]
    mov ecx, 5
    mov r8, rbx
    mov r9, r12
    call dom_get_attr
    test eax, eax
    jz .no
    cmp qword [r12], 0
    je .no
    mov eax, 1
    pop r12
    pop rbx
    ret
.no:
    xor eax, eax
    pop r12
    pop rbx
    ret

; ============================================================================
; a11y_format_text(rdi=out_buf, esi=cap) -> eax=bytes_written
; Emits lines: [e1] link "Sign in" (1120,18,74,32)\n
; ============================================================================
a11y_format_text:
    test rdi, rdi
    jz .zero
    test esi, esi
    jle .zero
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 128                ; [0..95]=name_buf, [96]=val_ptr, [104]=val_len, [112]=ref_ptr
    mov rbx, rdi                ; out_buf
    movsxd r12, esi             ; cap
    dec r12                     ; reserve NUL byte
    xor r13, r13                ; pos = 0
    xor r14d, r14d              ; idx = 0
    mov r15d, [rel g_a11y_count]

.lp:
    cmp r14d, r15d
    jae .done
    lea rax, [r13 + 32]
    cmp rax, r12
    jae .done

    lea rbp, [rel g_a11y_refs]
    mov rax, r14
    shl rax, 5
    add rbp, rax                ; ref_ptr
    mov [rsp + 112], rbp

    ; "[e" + ref_id + "] "
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov cl, '['
    call a11y_put_ch
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov cl, 'e'
    call a11y_put_ch
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov ecx, [rbp + AREF_ID]
    call a11y_put_i64
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov cl, ']'
    call a11y_put_ch
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov cl, ' '
    call a11y_put_ch
    mov r13, rax

    ; Role name
    mov eax, [rbp + AREF_ROLE_ID]
    cmp eax, AROLE_COUNT
    jb .role_ok
    mov eax, AROLE_BUTTON
.role_ok:
    imul eax, 12
    lea rcx, [rel a11y_role_names]
    add rcx, rax
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    call a11y_put_cstr
    mov r13, rax

    ; Accessible name: ' "' + name + '"'
    mov rdi, [rel g_a11y_doc]
    mov esi, [rbp + AREF_NODE_IDX]
    mov rdx, rsp                ; name_buf
    mov ecx, 80
    call a11y_get_name
    mov r8d, eax                ; name_len
    ; Replace embedded double quotes with single quotes for clean output
    xor ecx, ecx
.san_lp:
    cmp ecx, r8d
    jae .san_done
    cmp byte [rsp + rcx], '"'
    jne .san_nxt
    mov byte [rsp + rcx], "'"
.san_nxt:
    inc ecx
    jmp .san_lp
.san_done:
    push r8
    sub rsp, 8
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov cl, ' '
    call a11y_put_ch
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov cl, '"'
    call a11y_put_ch
    add rsp, 8
    pop r8
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov rcx, rsp
    call a11y_put_bytes
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov cl, '"'
    call a11y_put_ch
    mov r13, rax

    ; Optional value="..." for textboxes
    test dword [rbp + AREF_FLAGS], AFLAG_HAS_VAL
    jz .chk_checked
    mov rdi, [rel g_a11y_doc]
    mov esi, [rbp + AREF_NODE_IDX]
    lea rdx, [rsp + 96]
    lea rcx, [rsp + 104]
    call a11y_get_value
    test eax, eax
    jz .chk_checked
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    lea rcx, [rel t_val_pre]
    mov r8d, 8
    call a11y_put_bytes
    mov r8, [rsp + 104]
    cmp r8, 64
    jbe .vlen_ok
    mov r8d, 64
.vlen_ok:
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov rcx, [rsp + 96]
    call a11y_put_bytes
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov cl, '"'
    call a11y_put_ch
    mov r13, rax

.chk_checked:
    test dword [rbp + AREF_FLAGS], AFLAG_CHECKED
    jz .chk_disabled
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    lea rcx, [rel t_checked]
    mov r8d, 8
    call a11y_put_bytes
    mov r13, rax

.chk_disabled:
    test dword [rbp + AREF_FLAGS], AFLAG_DISABLED
    jz .emit_rect
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    lea rcx, [rel t_disabled]
    mov r8d, 9
    call a11y_put_bytes
    mov r13, rax

.emit_rect:
    ; " (x,y,w,h)\n" via 4-iteration loop
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov cl, ' '
    call a11y_put_ch
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov cl, '('
    call a11y_put_ch
    mov r13, rax
    xor ecx, ecx
.rect_lp:
    push rcx
    sub rsp, 8
    test ecx, ecx
    jz .rect_num
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov cl, ','
    call a11y_put_ch
    mov r13, rax
    mov rcx, [rsp + 8]
.rect_num:
    movsxd rcx, dword [rbp + AREF_X + rcx*4]
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    call a11y_put_i64
    mov r13, rax
    add rsp, 8
    pop rcx
    inc ecx
    cmp ecx, 4
    jb .rect_lp
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov cl, ')'
    call a11y_put_ch
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov cl, 10
    call a11y_put_ch
    mov r13, rax

    inc r14d
    jmp .lp

.done:
    mov byte [rbx + r13], 0
    mov eax, r13d
    add rsp, 128
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; a11y_format_cdp_json(rdi=out_buf, esi=cap) -> eax=bytes_written
; Formats CDP Accessibility.getFullAXTree result JSON object: {"nodes":[...]}
; ============================================================================
a11y_format_cdp_json:
    test rdi, rdi
    jz .zero
    cmp esi, 16
    jl .zero
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 96                 ; [0..87]=name_buf
    mov rbx, rdi                ; out_buf
    movsxd r12, esi
    sub r12, 4                  ; reserve "]}\0"
    xor r13, r13                ; pos = 0

    mov rdi, rbx
    xor esi, esi
    mov rdx, r12
    lea rcx, [rel j_ax_open]
    call a11y_put_cstr
    mov r13, rax

    xor r14d, r14d
    mov r15d, [rel g_a11y_count]
.lp:
    cmp r14d, r15d
    jae .close
    lea rax, [r13 + 128]
    cmp rax, r12
    jae .close

    test r14d, r14d
    jz .no_comma
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov cl, ','
    call a11y_put_ch
    mov r13, rax
.no_comma:
    lea rbp, [rel g_a11y_refs]
    mov rax, r14
    shl rax, 5
    add rbp, rax

    ; {"nodeId":"<id>"
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    lea rcx, [rel j_ax_n1]
    call a11y_put_cstr
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    mov ecx, [rbp + AREF_ID]
    call a11y_put_i64

    ; ","backendDOMNodeId":<node_idx+1>
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    lea rcx, [rel j_ax_n2]
    call a11y_put_cstr
    mov ecx, [rbp + AREF_NODE_IDX]
    inc ecx
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    call a11y_put_i64

    ; ,"role":{"type":"role","value":"<role>"
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    lea rcx, [rel j_ax_n3]
    call a11y_put_cstr
    mov r13, rax

    mov eax, [rbp + AREF_ROLE_ID]
    cmp eax, AROLE_COUNT
    jb .r_ok
    mov eax, AROLE_BUTTON
.r_ok:
    imul eax, 12
    lea rcx, [rel a11y_role_names]
    add rcx, rax
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    call a11y_put_cstr

    ; "},"name":{"type":"computedString","value":"<escaped_name>"}}
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    lea rcx, [rel j_ax_n4]
    call a11y_put_cstr
    mov r13, rax

    mov rdi, [rel g_a11y_doc]
    mov esi, [rbp + AREF_NODE_IDX]
    mov rdx, rsp
    mov ecx, 80
    call a11y_get_name
    mov r8d, eax
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    mov rcx, rsp
    call a11y_put_json_esc
    mov rdi, rbx
    mov rsi, rax
    mov rdx, r12
    lea rcx, [rel j_ax_n5]
    call a11y_put_cstr
    mov r13, rax

    inc r14d
    jmp .lp

.close:
    add r12, 3                  ; allow "]}"
    mov rdi, rbx
    mov rsi, r13
    mov rdx, r12
    lea rcx, [rel j_ax_close]
    call a11y_put_cstr
    mov r13, rax
    mov byte [rbx + r13], 0
    mov eax, r13d
    add rsp, 96
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
.zero:
    xor eax, eax
    ret

; ============================================================================
; a11y_lookup_ref(edi=ref_num, rsi=out_node_idx_ptr, rdx=out_rect4_ptr) -> eax=1/0
; ============================================================================
a11y_lookup_ref:
    cmp edi, 1
    jl .not_found
    cmp edi, [rel g_a11y_count]
    jg .not_found
    dec edi
    mov eax, edi
    shl rax, 5
    lea rcx, [rel g_a11y_refs]
    add rcx, rax

    test rsi, rsi
    jz .chk_rect
    mov eax, [rcx + AREF_NODE_IDX]
    mov [rsi], eax
.chk_rect:
    test rdx, rdx
    jz .ok
    mov eax, [rcx + AREF_X]
    mov [rdx + 0], eax
    mov eax, [rcx + AREF_Y]
    mov [rdx + 4], eax
    mov eax, [rcx + AREF_W]
    mov [rdx + 8], eax
    mov eax, [rcx + AREF_H]
    mov [rdx + 12], eax
.ok:
    mov eax, 1
    ret
.not_found:
    xor eax, eax
    ret

; ============================================================================
; Internal: som_rect_overlaps(edi=ax, esi=ay, edx=aw, ecx=ah, r8d=bx, r9d=by, [rsp+8]=bw, [rsp+16]=bh)
; Helper: som_collides_placed(edi=px, esi=py, edx=pw, ecx=ph) -> eax=1 if collides with g_som_placed
; ============================================================================
som_collides_placed:
    push rbx
    mov r10d, [rel g_som_placed_cnt]
    lea r11, [rel g_som_placed]
    xor ebx, ebx
.lp:
    cmp ebx, r10d
    jae .no
    mov rax, rbx
    shl rax, 4
    ; Check AABB overlap with 2px padding:
    ; ax + aw + 2 <= bx || bx + bw + 2 <= ax || ay + ah + 2 <= by || by + bh + 2 <= ay
    mov r8d, [r11 + rax + 0]    ; bx
    lea r9d, [edi + edx + 2]
    cmp r9d, r8d
    jle .nxt
    add r8d, [r11 + rax + 8]    ; bx + bw
    add r8d, 2
    cmp r8d, edi
    jle .nxt
    mov r8d, [r11 + rax + 4]    ; by
    lea r9d, [esi + ecx + 2]
    cmp r9d, r8d
    jle .nxt
    add r8d, [r11 + rax + 12]   ; by + bh
    add r8d, 2
    cmp r8d, esi
    jle .nxt
    mov eax, 1
    pop rbx
    ret
.nxt:
    inc ebx
    jmp .lp
.no:
    xor eax, eax
    pop rbx
    ret

; som_collides_elems(edi=px, esi=py, edx=pw, ecx=ph, r8d=scroll_y) -> eax=1 if overlaps any visible ref interior
som_collides_elems:
    push rbx
    push r12
    mov r10d, [rel g_a11y_count]
    lea r11, [rel g_a11y_refs]
    xor ebx, ebx
.lp:
    cmp ebx, r10d
    jae .no
    mov rax, rbx
    shl rax, 5
    mov r9d, [r11 + rax + AREF_W]
    cmp r9d, 8
    jl .nxt
    mov r12d, [r11 + rax + AREF_H]
    cmp r12d, 8
    jl .nxt
    ; Element screen box (ex, ey, ew, eh)
    mov eax, [r11 + rax + AREF_X]
    ; ax + aw <= ex || ex + ew <= ax
    lea r9d, [edi + edx]
    cmp r9d, eax
    jle .nxt
    mov r9, rbx
    shl r9, 5
    add eax, [r11 + r9 + AREF_W]
    cmp eax, edi
    jle .nxt
    mov eax, [r11 + r9 + AREF_Y]
    sub eax, r8d                ; ey = doc_y - scroll_y
    lea r9d, [esi + ecx]
    cmp r9d, eax
    jle .nxt
    add eax, r12d               ; ey + eh
    cmp eax, esi
    jle .nxt
    mov eax, 1
    pop r12
    pop rbx
    ret
.nxt:
    inc ebx
    jmp .lp
.no:
    xor eax, eax
    pop r12
    pop rbx
    ret

; ============================================================================
; a11y_paint_som(rdi=fb_ptr, esi=scroll_y)
; Paints clean, non-overlapping Set-of-Mark numbered badges ([1], [2], ...)
; anchored outside element text (above-left / left / above-right / below / right)
; with viewport clamping and full badge/text collision avoidance.
; ============================================================================
a11y_paint_som:
    test rdi, rdi
    jz .ret_fast
    cmp qword [rdi + FB_PIXELS], 0
    je .ret_fast
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    ; Frame: 120 bytes (6 pushes + ret = 56; 56 + 120 = 176 -> 16-byte aligned)
    ; [0..23]=badge_str, [20]=badge_len, [24]=fb_w, [28]=fb_h, [32]=scroll_y
    ; [36]=elem_x, [40]=elem_y, [44]=elem_w, [48]=elem_h, [52]=pill_w, [56]=pill_h
    ; [64..111]=6 candidate (px, py) pairs (6 * 8 = 48 bytes)
    sub rsp, 120
    mov rbx, rdi                ; fb_ptr
    mov [rsp + 32], esi         ; scroll_y
    mov eax, [rbx + FB_WIDTH]
    mov [rsp + 24], eax
    mov eax, [rbx + FB_HEIGHT]
    mov [rsp + 28], eax
    mov dword [rel g_som_placed_cnt], 0

    xor r14d, r14d              ; idx = 0
    mov r15d, [rel g_a11y_count]
.lp:
    cmp r14d, r15d
    jae .done
    lea rbp, [rel g_a11y_refs]
    mov rax, r14
    shl rax, 5
    add rbp, rax

    mov r12d, [rbp + AREF_X]    ; x
    mov r13d, [rbp + AREF_Y]
    sub r13d, [rsp + 32]        ; y = doc_y - scroll_y
    mov ecx, [rbp + AREF_W]     ; w
    mov r8d, [rbp + AREF_H]     ; h
    cmp ecx, 8
    jl .nxt
    cmp r8d, 8
    jl .nxt

    ; Visibility check against framebuffer viewport
    lea eax, [r12d + ecx]
    test eax, eax
    jle .nxt
    cmp r12d, [rsp + 24]
    jge .nxt
    lea eax, [r13d + r8d]
    test eax, eax
    jle .nxt
    cmp r13d, [rsp + 28]
    jge .nxt

    mov [rsp + 36], r12d        ; elem_x
    mov [rsp + 40], r13d        ; elem_y
    mov [rsp + 44], ecx         ; elem_w
    mov [rsp + 48], r8d         ; elem_h

    ; 1. Draw crisp outline box around the interactive element
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    ; ecx = w, r8d = h
    mov r9d, 0xFFDC2626
    call fb_draw_rect_outline

    ; 2. Format "[N]" badge text into [rsp]
    mov byte [rsp], '['
    mov edi, [rbp + AREF_ID]
    lea rsi, [rsp + 1]
    call u64_to_dec
    mov byte [rsp + 1 + rax], ']'
    lea r8d, [eax + 2]          ; badge_len = digits + 2
    mov [rsp + 20], r8d

    ; Compact pill dimensions: pill_w = badge_len * 8 + 6, pill_h = 18
    mov ecx, r8d
    shl ecx, 3
    add ecx, 6
    mov [rsp + 52], ecx         ; pill_w
    mov dword [rsp + 56], 18    ; pill_h

    ; Build 6 outside-text anchor candidates (px, py) at [rsp + 64..111]:
    ; Priority: Above-left -> Below-left -> Above-right -> Below-right -> Left-outside -> Right-outside
    ; (Vertical anchors first so horizontally adjacent navbar links never get touched!)
    mov r12d, [rsp + 36]        ; ex
    mov r13d, [rsp + 40]        ; ey
    mov edx, [rsp + 44]         ; ew
    mov r8d, [rsp + 48]         ; eh
    mov r9d, [rsp + 52]         ; pw

    ; Cand 0: Above-left (ex, ey - 19)
    mov [rsp + 64], r12d
    lea eax, [r13d - 19]
    mov [rsp + 68], eax

    ; Cand 1: Below-left (ex, ey + eh + 2)
    mov [rsp + 72], r12d
    lea eax, [r13d + r8d + 2]
    mov [rsp + 76], eax

    ; Cand 2: Above-right (ex + ew - pw, ey - 19)
    lea eax, [r12d + edx]
    sub eax, r9d
    mov [rsp + 80], eax
    lea eax, [r13d - 19]
    mov [rsp + 84], eax

    ; Cand 3: Below-right (ex + ew - pw, ey + eh + 2)
    lea eax, [r12d + edx]
    sub eax, r9d
    mov [rsp + 88], eax
    lea eax, [r13d + r8d + 2]
    mov [rsp + 92], eax

    ; Cand 4: Left-outside (ex - pw - 2, ey + (eh - 18)/2)
    mov eax, r12d
    sub eax, r9d
    sub eax, 2
    mov [rsp + 96], eax
    mov eax, r8d
    sub eax, 18
    sar eax, 1
    add eax, r13d
    mov [rsp + 100], eax

    ; Cand 5: Right-outside (ex + ew + 2, ey + (eh - 18)/2)
    lea eax, [r12d + edx + 2]
    mov [rsp + 104], eax
    mov eax, r8d
    sub eax, 18
    sar eax, 1
    add eax, r13d
    mov [rsp + 108], eax

    ; Pass 0 (strict): inside viewport AND no pill overlap AND no element-text overlap
    ; Pass 1 (relaxed): inside viewport AND no pill overlap (still outside own element text!)
    xor ebp, ebp                ; pass = 0
.pass_lp:
    xor ecx, ecx                ; ci = 0..5
.cand_lp:
    cmp ecx, 6
    jae .next_pass
    mov edi, [rsp + 64 + rcx * 8]      ; px
    mov esi, [rsp + 68 + rcx * 8]      ; py
    ; Check viewport bounds [1 .. fb_w - pw - 1], [1 .. fb_h - 19]
    cmp edi, 1
    jl .cand_nxt
    cmp esi, 1
    jl .cand_nxt
    mov eax, edi
    add eax, [rsp + 52]
    cmp eax, [rsp + 24]
    jge .cand_nxt
    lea eax, [esi + 18]
    cmp eax, [rsp + 28]
    jge .cand_nxt

    push rcx
    push rdi
    push rsi
    sub rsp, 8
    mov edx, [rsp + 52 + 32]    ; pw
    mov ecx, 18                 ; ph
    call som_collides_placed
    test eax, eax
    jnz .cand_fail
    test ebp, ebp
    jnz .cand_ok
    mov edi, [rsp + 16]         ; px
    mov esi, [rsp + 8]          ; py
    mov edx, [rsp + 52 + 32]    ; pw
    mov ecx, 18                 ; ph
    mov r8d, [rsp + 32 + 32]    ; scroll_y
    call som_collides_elems
    test eax, eax
    jnz .cand_fail
.cand_ok:
    add rsp, 8
    pop r13                     ; py
    pop r12                     ; px
    pop rcx
    jmp .place_pill
.cand_fail:
    add rsp, 8
    pop rsi
    pop rdi
    pop rcx
.cand_nxt:
    inc ecx
    jmp .cand_lp

.next_pass:
    inc ebp
    cmp ebp, 2
    jb .pass_lp
    ; All outside positions collide with existing pills — skip stamping overlapping badge
    jmp .nxt

.place_pill:
    ; Record placed badge rect into g_som_placed
    mov eax, [rel g_som_placed_cnt]
    cmp eax, A11Y_MAX_REFS
    jae .draw_pill
    mov ecx, eax
    inc dword [rel g_som_placed_cnt]
    shl rcx, 4
    lea rdx, [rel g_som_placed]
    mov [rdx + rcx + 0], r12d
    mov [rdx + rcx + 4], r13d
    mov eax, [rsp + 52]
    mov [rdx + rcx + 8], eax
    mov dword [rdx + rcx + 12], 18

.draw_pill:
    ; 3. Draw high-contrast red pill (#FFDC2626) + crisp 1px white border
    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov ecx, [rsp + 52]         ; pill_w
    mov r8d, 18                 ; pill_h
    mov r9d, 0xFFDC2626
    call fb_fill_rect

    mov rdi, rbx
    mov esi, r12d
    mov edx, r13d
    mov ecx, [rsp + 52]         ; pill_w
    mov r8d, 18                 ; pill_h
    mov r9d, 0xFFFFFFFF
    call fb_draw_rect_outline

    ; 4. Draw crisp bold white label centered inside pill
    mov rdi, rbx
    lea esi, [r12d + 3]
    lea edx, [r13d + 1]
    mov rcx, rsp                ; badge_str
    mov r8d, [rsp + 20]         ; badge_len
    mov r9d, 0xFFFFFFFF
    call fb_draw_text_bold

.nxt:
    inc r14d
    jmp .lp

.done:
    add rsp, 120
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
.ret_fast:
    ret

%ifidn __OUTPUT_FORMAT__, elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
